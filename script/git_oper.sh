#!/usr/bin/env bash
# Git 常用操作封装：pull / push 带错误分类的自动重试。
#
# 与旧版的区别：
#   1. push 必须能指定要推的分支或 tag（默认推当前分支），不再无脑 `git push -f`；
#   2. 默认**不**强推，只有显式 --force 才加 --force；
#   3. 重试只针对网络类失败；像 non-fast-forward / 冲突这类需要人处理的错误立即退出，
#      避免像旧版那样在冲突时无限刷 “将在 5 秒后重试”。
#
# 用法：
#   ./script/git_oper.sh pull  [<branch>] [--remote <name>] [--branch <name>] [--no-retry]
#   ./script/git_oper.sh push  [<branch|tag>] [<remote>] [-f|--force] [--dry-run] [--no-retry]
#   ./script/git_oper.sh fetch [--tags] [--remote <name>] [--no-retry]
#   ./script/git_oper.sh list
#
# 例子：
#   ./script/git_oper.sh push master              # 推本地 master 到 origin/master
#   ./script/git_oper.sh push v1.0.0              # 推本地 tag v1.0.0
#   ./script/git_oper.sh push v1.0.0 -f           # = git push -f origin v1.0.0（tag 改指后重推）
#   ./script/git_oper.sh push v1.0.0 origin -f    # 同上，远端写成位置参数
#   ./script/git_oper.sh fetch --tags             # 把远端 tag 同步到本地
#   ./script/git_oper.sh pull master              # 拉远端 master 并 rebase
#   ./script/git_oper.sh push master --dry-run    # 只打印将执行的命令
#
SCRIPT_DIR="$(
    cd "$(dirname "$0")" || exit 1
    pwd
)"
ROOT_DIR="$(
    cd "${SCRIPT_DIR}/.." || exit 1
    pwd
)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/common_func.sh"

cd "${ROOT_DIR}" || exit 1

# 重试间隔(秒)，可用环境变量覆盖
RETRY_DELAY="${GIT_OPER_RETRY_DELAY:-5}"

# ---------- 参数解析 ----------

function print_help() {
    cat <<'EOF'
Usage:
  script/git_oper.sh pull  [<branch>] [--remote <name>] [--branch <name>] [--no-retry]
  script/git_oper.sh push  [<branch|tag>] [<remote>] [-f|--force] [--dry-run] [--no-retry]
  script/git_oper.sh fetch [--tags] [--remote <name>] [--no-retry]
  script/git_oper.sh list

Commands:
  pull    git pull --rebase（网络类错误自动重试）；只接受分支名，tag 用 fetch/push
  push    推送指定分支或 tag；不带 ref 时推当前分支
  fetch   git fetch；加 --tags 会把远端 tag 同步到本地（--force 覆盖被改写的 tag）
  list    列出本地分支与 tag

Options:
  -r, --remote <name>  远端名，默认 origin（push 也可作为第二个位置参数给出）
  --branch <name>  pull 的远端分支，默认当前分支的上游
  -f, --force      push 时加 --force（等价 git push -f origin <ref>；只用于 tag 改指等场景）
  --tags           fetch 时同步 tag
  --dry-run        只打印将要执行的命令，不真正执行
  --no-retry       只执行一次，不自动重试
  -h, --help       显示本帮助

Examples:
  script/git_oper.sh push v1.0.0 -f          = git push -f origin v1.0.0
  script/git_oper.sh push v1.0.0 origin -f   = git push -f origin v1.0.0
  script/git_oper.sh push master             = git push origin master
  script/git_oper.sh fetch --tags            = git fetch --tags --force origin

Environment:
  GIT_OPER_RETRY_DELAY  重试间隔秒数，默认 5
EOF
}

function invalid_param() {
    print_log "Invalid param [$1]. Try: script/git_oper.sh --help" error
    exit 1
}

# 网络/服务端瞬时故障才值得重试；其余（rejected、冲突、鉴权失败）重试也没用
function is_transient_error() {
    local output="$1"
    if printf '%s' "${output}" | grep -Eqi \
        'could not resolve host|could not read from remote repository|connection (reset|refused|timed out)|failed to connect|rpc failed|early eof|remote end hung up|unable to access|ssl|tls|proxy|timed out|temporary failure|5[0-9]{2} (bad gateway|service unavailable|gateway time-?out)'; then
        return 0
    fi
    return 1
}

# 给需要人工处理的失败补一句下一步该干嘛
function print_failure_hint() {
    local output="$1"
    if printf '%s' "${output}" | grep -Eqi 'already exists|tag already exists'; then
        print_log "远端已有同名 tag：确认要覆盖就 ./script/git_oper.sh push <tag> -f；否则改 CMakeLists.txt 的版本号打新 tag。只想看远端 tag 现状用 ./script/git_oper.sh fetch --tags。" error
    elif printf '%s' "${output}" | grep -Eqi 'non-fast-forward|fetch first|\[rejected\]'; then
        print_log "远端有新提交：先执行 ./script/git_oper.sh pull，确认后再推；确实要覆盖远端，加 -f/--force。" error
    elif printf '%s' "${output}" | grep -Eqi 'unmerged|conflict|rebase in progress|rebase-merge|rebase-apply'; then
        print_log "当前处于冲突/rebase 中途：先按 git status 的提示解决，或 git rebase --abort 放弃，再重新推送。" error
    elif printf '%s' "${output}" | grep -Eqi 'authentication failed|permission denied|403|401|invalid username or password'; then
        print_log "鉴权失败：检查 git credential / token 是否有效。" error
    elif printf '%s' "${output}" | grep -Eqi 'protected branch|gh006|required status'; then
        print_log "分支保护拒绝推送：走 PR，或先在仓库设置里放宽保护规则。" error
    fi
}

# ---------- push ----------

# 把用户输入解析成 refs/... 全名。结果写进 PUSH_REF_TYPE / PUSH_REF_NAME
# （不通过 stdout 回传，因为 print_log 也写 stdout，捕获会混进日志）
PUSH_REF_TYPE=""
PUSH_REF_NAME=""

function resolve_push_ref() {
    local ref="$1"

    if [ -z "${ref}" ]; then
        ref="$(git symbolic-ref --quiet --short HEAD 2>/dev/null)"
        if [ -z "${ref}" ]; then
            print_log "HEAD 处于 detached 状态，请显式指定分支或 tag：push <branch|tag>" error
            return 1
        fi
        print_log "未指定 ref，使用当前分支 [${ref}]" info
    fi

    if git show-ref --verify --quiet "refs/tags/${ref}"; then
        PUSH_REF_TYPE="tag"
        PUSH_REF_NAME="${ref}"
        return 0
    fi
    if git show-ref --verify --quiet "refs/heads/${ref}"; then
        PUSH_REF_TYPE="branch"
        PUSH_REF_NAME="${ref}"
        return 0
    fi

    print_log "本地没有名为 [${ref}] 的分支或 tag。可用的有：" error
    git for-each-ref --format='  %(refname:short)  (%(objecttype))' refs/heads refs/tags | sed -n '1,20p'
    return 1
}

function git_push() {
    local ref="$1"
    local remote="$2"
    local force="$3"
    local dry_run="$4"
    local retry="$5"

    local type name
    resolve_push_ref "${ref}" || exit 1
    type="${PUSH_REF_TYPE}"
    name="${PUSH_REF_NAME}"

    local -a cmd=(git push "${remote}")
    if [ "${force}" = "yes" ]; then
        cmd+=(--force)
    fi
    if [ "${type}" = "tag" ]; then
        cmd+=("refs/tags/${name}:refs/tags/${name}")
    else
        cmd+=("refs/heads/${name}:refs/heads/${name}")
    fi

    if [ "${dry_run}" = "yes" ]; then
        print_log "dry-run: $(printf '%q ' "${cmd[@]}")" info
        return 0
    fi

    print_log "push ${type} [${name}] -> ${remote}" info
    while true; do
        local output
        output="$("${cmd[@]}" 2>&1)"
        local code=$?
        [ -n "${output}" ] && printf '%s\n' "${output}"

        if [ ${code} -eq 0 ]; then
            print_log "push ${type} [${name}] 成功" info
            return 0
        fi

        print_log "push ${type} [${name}] 失败，退出码: ${code}" error
        print_failure_hint "${output}"

        if [ "${retry}" != "yes" ] || ! is_transient_error "${output}"; then
            return ${code}
        fi
        print_log "网络类失败，将在 ${RETRY_DELAY} 秒后重试（Ctrl+C 终止）..." info
        sleep "${RETRY_DELAY}"
    done
}

# ---------- pull ----------

function git_pull() {
    local remote="$1"
    local branch="$2"
    local retry="$3"

    local -a cmd=(git pull --rebase)
    if [ -n "${remote}" ]; then
        cmd+=("${remote}")
    fi
    if [ -n "${branch}" ]; then
        cmd+=("${branch}")
    fi

    print_log "pull: $(printf '%q ' "${cmd[@]}")" info
    while true; do
        local output
        output="$("${cmd[@]}" 2>&1)"
        local code=$?
        [ -n "${output}" ] && printf '%s\n' "${output}"

        if [ ${code} -eq 0 ]; then
            print_log "pull 成功" info
            return 0
        fi

        print_log "pull 失败，退出码: ${code}" error
        print_failure_hint "${output}"

        if [ "${retry}" != "yes" ] || ! is_transient_error "${output}"; then
            return ${code}
        fi
        print_log "网络类失败，将在 ${RETRY_DELAY} 秒后重试（Ctrl+C 终止）..." info
        sleep "${RETRY_DELAY}"
    done
}

# ---------- fetch ----------

function git_fetch() {
    local remote="$1"
    local tags="$2"
    local retry="$3"

    local -a cmd=(git fetch)
    if [ "${tags}" = "yes" ]; then
        # --force 才能覆盖远端被改写的 tag（拉取不会改本地 tag，安全）
        cmd+=(--tags --force)
    fi
    cmd+=("${remote}")

    print_log "fetch: $(printf '%q ' "${cmd[@]}")" info
    while true; do
        local output
        output="$("${cmd[@]}" 2>&1)"
        local code=$?
        [ -n "${output}" ] && printf '%s\n' "${output}"

        if [ ${code} -eq 0 ]; then
            print_log "fetch 成功" info
            return 0
        fi

        print_log "fetch 失败，退出码: ${code}" error
        print_failure_hint "${output}"

        if [ "${retry}" != "yes" ] || ! is_transient_error "${output}"; then
            return ${code}
        fi
        print_log "网络类失败，将在 ${RETRY_DELAY} 秒后重试（Ctrl+C 终止）..." info
        sleep "${RETRY_DELAY}"
    done
}

# ---------- list ----------

function git_list() {
    local current
    current="$(git symbolic-ref --quiet --short HEAD 2>/dev/null)"

    print_log "本地分支：" info
    git for-each-ref --format='  %(refname:short) %(HEAD)' refs/heads | sed 's/ *$//'
    if [ -n "${current}" ]; then
        print_log "当前分支: ${current}" info
    else
        print_log "当前处于 detached HEAD: $(git rev-parse --short HEAD 2>/dev/null)" error
    fi

    print_log "本地 tag（按版本排序）：" info
    git for-each-ref --sort=-creatordate --format='  %(refname:short)  -> %(objectname:short)' refs/tags | sed -n '1,20p'
}

# ---------- 入口 ----------

if [ $# -eq 0 ]; then
    print_help
    exit 1
fi

command="$1"
shift

case "${command}" in
pull)
    arg_remote=""
    arg_branch=""
    arg_retry="yes"
    while [ $# -gt 0 ]; do
        case "$1" in
        --remote)
            [ $# -ge 2 ] || invalid_param "--remote needs a value"
            arg_remote="$2"
            shift 2
            ;;
        --remote=*) arg_remote="${1#*=}"; shift ;;
        --branch)
            [ $# -ge 2 ] || invalid_param "--branch needs a value"
            arg_branch="$2"
            shift 2
            ;;
        --branch=*) arg_branch="${1#*=}"; shift ;;
        --no-retry) arg_retry="no"; shift ;;
        -h | --help) print_help; exit 0 ;;
        --tags)
            print_log "--tags 是 fetch 的选项：./script/git_oper.sh fetch --tags（同步远端 tag）" error
            exit 1
            ;;
        -*)
            invalid_param "$1"
            ;;
        *)
            if [ -n "${arg_branch}" ]; then
                invalid_param "$1 (pull 只接受一个远端分支名)"
            fi
            case "$1" in
            fetch | push | list | pull)
                print_log "[$1] 是子命令，不能作为 pull 的参数。同步 tag 用：./script/git_oper.sh fetch --tags；推代码用：./script/git_oper.sh push <branch|tag>" error
                exit 1
                ;;
            esac
            if git show-ref --verify --quiet "refs/tags/$1"; then
                print_log "[$1] 是 tag，pull 不会更新 tag。要同步远端 tag 用 ./script/git_oper.sh fetch --tags；要覆盖远端 tag 用 ./script/git_oper.sh push $1 -f。" error
                exit 1
            fi
            arg_branch="$1"
            shift
            ;;
        esac
    done
    git_pull "${arg_remote}" "${arg_branch}" "${arg_retry}"
    ;;
push)
    arg_ref=""
    arg_ref_set="no"
    arg_remote="origin"
    arg_force="no"
    arg_dry_run="no"
    arg_retry="yes"
    while [ $# -gt 0 ]; do
        case "$1" in
        -r | --remote)
            [ $# -ge 2 ] || invalid_param "--remote needs a value"
            arg_remote="$2"
            shift 2
            ;;
        --remote=*) arg_remote="${1#*=}"; shift ;;
        -f | --force) arg_force="yes"; shift ;;
        --dry-run) arg_dry_run="yes"; shift ;;
        --no-retry) arg_retry="no"; shift ;;
        -h | --help) print_help; exit 0 ;;
        -*)
            invalid_param "$1"
            ;;
        *)
            if [ "${arg_ref_set}" = "no" ]; then
                arg_ref="$1"
                arg_ref_set="yes"
            elif git remote 2>/dev/null | grep -qx "$1"; then
                # 兼容 `git push -f origin v1.0.0` 的书写顺序：第二个位置参数当远端名
                arg_remote="$1"
            else
                invalid_param "$1 (一次只能推一个分支或 tag；第二个位置参数只能是远端名)"
            fi
            shift
            ;;
        esac
    done
    git_push "${arg_ref}" "${arg_remote}" "${arg_force}" "${arg_dry_run}" "${arg_retry}"
    ;;
list)
    git_list
    ;;
fetch)
    arg_remote="origin"
    arg_tags="no"
    arg_retry="yes"
    while [ $# -gt 0 ]; do
        case "$1" in
        -r | --remote)
            [ $# -ge 2 ] || invalid_param "--remote needs a value"
            arg_remote="$2"
            shift 2
            ;;
        --remote=*) arg_remote="${1#*=}"; shift ;;
        --tags) arg_tags="yes"; shift ;;
        --no-retry) arg_retry="no"; shift ;;
        -h | --help) print_help; exit 0 ;;
        *) invalid_param "$1" ;;
        esac
    done
    git_fetch "${arg_remote}" "${arg_tags}" "${arg_retry}"
    ;;
-h | --help | help)
    print_help
    ;;
*)
    print_log "Input invalid! command=[${command}]" error
    print_help
    exit 1
    ;;
esac
