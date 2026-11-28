#!/usr/bin/env bash
# 打包 release/<preset> 为可分发的压缩包（zip / tar.gz）+ SHA256 校验文件，
# 供 GitHub Release 附件、CI artifact 或手工分发使用。
#
# 归档内容 = release/<preset>/ 下的全部文件（cjson/、googletest/）
#              + release/cmake/third_lib.cmake（接入脚本，仓库里只有一份）
#              + docs/usage.md（作为压缩包顶层的 USAGE.md），
# 解压到 origin 的 third_party/<preset>/ 即可使用，例如：
#   unzip third_lib-win_mingw_debug-v1.1.0.zip -d third_party/win_mingw_debug
#
# 用法：
#   ./package.sh --preset <preset> [--tag <tag>]
#   ./package.sh --preset win_mingw_debug --tag v1.1.0
SCRIPT_DIR="$(
    cd "$(dirname "$0")" || exit 1
    pwd
)"
ROOT_DIR="$(
    cd "${SCRIPT_DIR}/.." || exit 1
    pwd
)"

readonly SCRIPT_DIR
readonly ROOT_DIR

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/common_func.sh"

cd "${ROOT_DIR}" || exit 1

readonly INSTALL_ROOT_DIR="${ROOT_DIR}/release"
readonly PACKAGE_ROOT_DIR="${ROOT_DIR}/out/pkg"

arg_preset=""
arg_tag=""

# 从 CMakeLists.txt 读工程版本（set(THIRD_LIB_VERSION "1.0.0")），读不到返回空。
function read_third_lib_version() {
    sed -n 's/^set(THIRD_LIB_VERSION "\([^"]*\)".*/\1/p' "${ROOT_DIR}/CMakeLists.txt" | head -1
}

function print_help() {
    echo "$(basename "$0") [options]"
    echo "Options:"
    echo "    -s, --preset=<preset-name>         Package release/<preset-name>. Required."
    echo "                                       List all presets of this platform: --preset=list"
    echo ""
    echo "    -t, --tag=<tag>                    Tag used in archive name, default: v<THIRD_LIB_VERSION>"
    echo "                                       from CMakeLists.txt (yyyyMMdd if unavailable)."
    echo "                                       Example: v1.0.0 -> third_lib-win_mingw_debug-v1.0.0.zip"
    echo ""
    echo "        --help                         Get help info."
    echo ""
    echo "Output:"
    echo "    out/pkg/third_lib-<preset>-<tag>.zip      (Windows)"
    echo "    out/pkg/third_lib-<preset>-<tag>.tar.gz   (Linux / macOS)"
    echo "    out/pkg/third_lib-<preset>-<tag>.<ext>.sha256"
    echo ""
    echo "Archive content: release/<preset>/* + cmake/third_lib.cmake + USAGE.md (docs/usage.md)"
}

function init_package_preset() {
    os=$(uname -s)
    case "${os}" in
    MINGW* | MSYS* | CYGWIN*) os="Windows" ;;
    Linux) os="Linux" ;;
    Darwin) os="Darwin" ;;
    *)
        print_log "os: ${os} error!" error
        exit 1
        ;;
    esac

    case ${os} in
    Windows)
        preset_array=("msvc_x64_debug" "msvc_x64_release" "msvc_x86_debug" "msvc_x86_release"
            "win_clang_cl_debug" "win_clang_cl_release"
            "win_clang_msvc_debug" "win_clang_msvc_release"
            "win_clang_mingw_debug" "win_clang_mingw_release"
            "win_mingw_debug" "win_mingw_release")
        package_ext="zip"
        ;;
    Linux)
        preset_array=("linux_gnu_debug" "linux_gnu_release" "linux_clang_debug" "linux_clang_release")
        package_ext="tar.gz"
        ;;
    Darwin)
        preset_array=("darwin_clang_debug" "darwin_clang_release")
        package_ext="tar.gz"
        ;;
    esac

    if [ "${arg_preset}" == "list" ]; then
        echo "${preset_array[@]}"
        exit 0
    fi

    if [ -z "${arg_preset}" ]; then
        print_log "--preset is required. List all presets: --preset=list" error
        exit 1
    fi

    local matched=1
    for preset in "${preset_array[@]}"; do
        if [ "${preset}" == "${arg_preset}" ]; then
            matched=0
            break
        fi
    done
    if [ ${matched} -ne 0 ]; then
        print_log "Preset: [${arg_preset}] is not a ${os} preset. List all presets: --preset=list" error
        exit 1
    fi

    package_preset="${arg_preset}"
    package_tag="${arg_tag}"
    if [ -z "${package_tag}" ]; then
        # 默认用 CMakeLists.txt 里的工程版本（带 v 前缀，与 git tag 一致）；
        # 读不到时退回日期，保证仍能出包。
        package_version="$(read_third_lib_version)"
        if [ -n "${package_version}" ]; then
            package_tag="v${package_version}"
        else
            package_tag="$(date "+%Y%m%d")"
        fi
    fi
    package_name="third_lib-${package_preset}-${package_tag}"
    package_file="${PACKAGE_ROOT_DIR}/${package_name}.${package_ext}"
}

function write_sha256() {
    local file="${1}"
    local sha256_file="${file}.sha256"
    local hash=""

    if command -v sha256sum >/dev/null 2>&1; then
        hash="$(sha256sum "${file}" | awk '{print $1}')"
    elif command -v shasum >/dev/null 2>&1; then
        hash="$(shasum -a 256 "${file}" | awk '{print $1}')"
    else
        # CMake 3.19+ 自带：不依赖外部哈希工具（Windows 上 Git for Windows 没装 sha256sum 时兜底）
        hash="$(cmake -E sha256sum "${file}" | awk '{print $1}')"
    fi

    if [ -z "${hash}" ]; then
        print_log "Generate sha256 for [${file}] failed." error
        exit 1
    fi
    printf '%s  %s\n' "${hash}" "$(basename "${file}")" >"${sha256_file}"
    print_log "SHA256: ${sha256_file}" info
}

function package_preset_dir() {
    local preset_dir="${INSTALL_ROOT_DIR}/${package_preset}"
    if [ ! -d "${preset_dir}" ]; then
        print_log "[${preset_dir}] not exist. Run: cmake_tools.sh --preset ${package_preset} --configure --build --install" error
        exit 1
    fi
    if [ ! -d "${preset_dir}/cjson" ] && [ ! -d "${preset_dir}/googletest" ]; then
        print_log "[${preset_dir}] has no package dir (cjson/googletest), package content is incomplete." error
        exit 1
    fi

    rm -f "${package_file}" "${package_file}.sha256"
    mkdir -p "${PACKAGE_ROOT_DIR}"

    # 归档目录：先拷一份到临时目录，这样能把仓库里的文档也放进压缩包顶层
    # （cmake -E tar 只能归档当前目录下的真实路径，加不了外部文件）。
    local stage_dir="${PACKAGE_ROOT_DIR}/.stage/${package_name}"
    rm -rf "${stage_dir}"
    mkdir -p "${stage_dir}"
    if ! cp -a "${preset_dir}/." "${stage_dir}/"; then
        print_log "Copy [${preset_dir}] to [${stage_dir}] failed." error
        rm -rf "${stage_dir}"
        exit 1
    fi

    # 接入脚本：仓库里只维护一份（release/cmake/third_lib.cmake），打包时注入，
    # 让解压后的目录仍然可以直接 include("${THIRD_LIB_ROOT}/cmake/third_lib.cmake")。
    local access_script="${INSTALL_ROOT_DIR}/cmake/third_lib.cmake"
    if [ -f "${access_script}" ]; then
        if ! mkdir -p "${stage_dir}/cmake" || ! cp "${access_script}" "${stage_dir}/cmake/third_lib.cmake"; then
            print_log "Copy [${access_script}] to [${stage_dir}/cmake] failed." error
            rm -rf "${stage_dir}"
            exit 1
        fi
    else
        print_log "[${access_script}] not exist. Run: ./script/refresh_config_file.sh" warning
    fi

    local doc_file="${ROOT_DIR}/docs/usage.md"
    if [ -f "${doc_file}" ]; then
        if ! cp "${doc_file}" "${stage_dir}/USAGE.md"; then
            print_log "Copy [${doc_file}] to [${stage_dir}/USAGE.md] failed." error
            rm -rf "${stage_dir}"
            exit 1
        fi
    else
        print_log "[${doc_file}] not exist, package without usage doc." warning
    fi

    # 归档内条目：临时目录下所有非隐藏文件（cjson/ googletest/ cmake/ USAGE.md）
    local entries=()
    local entry
    for entry in "${stage_dir}"/*; do
        if [ -e "${entry}" ]; then
            entries+=("$(basename "${entry}")")
        fi
    done
    if [ ${#entries[@]} -eq 0 ]; then
        print_log "[${stage_dir}] is empty." error
        rm -rf "${stage_dir}"
        exit 1
    fi

    print_log "Packing [${preset_dir}] -> [${package_file}]" info
    local pack_result=0
    if [ "${package_ext}" == "zip" ]; then
        # cmake -E tar 在到处都有（Git Bash / CI 上不保证有 zip 与 7z）
        (
            cd "${stage_dir}" || exit 1
            cmake -E tar "cf" "${package_file}" --format=zip -- "${entries[@]}"
        ) || pack_result=1
    else
        (
            cd "${stage_dir}" || exit 1
            cmake -E tar "czf" "${package_file}" -- "${entries[@]}"
        ) || pack_result=1
    fi
    rm -rf "${stage_dir}"

    if [ ${pack_result} -ne 0 ]; then
        print_log "Package [${package_file}] failed." error
        exit 1
    fi

    write_sha256 "${package_file}"
    print_log "[${package_preset}] Package success: ${package_file} ($(du -h "${package_file}" | awk '{print $1}'))" info
}

# 手写参数解析：不依赖 GNU getopt（macOS 自带 BSD getopt 不支持 --long）。
function parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
        -s | --preset)
            if [ -z "$2" ]; then
                print_log "--preset needs a value." error
                exit 1
            fi
            arg_preset="$2"
            shift 2
            ;;
        --preset=*)
            arg_preset="${1#*=}"
            shift 1
            ;;
        -t | --tag)
            if [ -z "$2" ]; then
                print_log "--tag needs a value." error
                exit 1
            fi
            arg_tag="$2"
            shift 2
            ;;
        --tag=*)
            arg_tag="${1#*=}"
            shift 1
            ;;
        -h | --help)
            print_help
            exit 0
            ;;
        *)
            print_log "Invalid param [$1]." error
            exit 1
            ;;
        esac
    done
}

function main() {
    parse_args "$@"

    readonly arg_preset
    readonly arg_tag

    init_package_preset
    package_preset_dir
}

main "$@"
