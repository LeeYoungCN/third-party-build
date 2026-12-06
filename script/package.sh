#!/usr/bin/env bash
# 打包 release/<preset> 为可分发的压缩包（zip / tar.gz）+ SHA256 校验文件 + manifest，
# 供 GitHub Release 附件、CI artifact 或手工分发使用。
#
# 归档内容 = release/<preset>/ 下的全部文件（含内层 cmake/ThirdPartyBuildConfig.cmake），放在压缩包里的 <preset>/ 目录下
#              + 外层接入脚本（ThirdPartyBuildConfig.cmake + preset_info.cmake，从源码树注入）
#              + docs/usage.md（作为压缩包顶层的 USAGE.md），
# 解压到消费方的 third_party/ 即可使用（包内布局与接入脚本要求的一致：
# third_party/<preset>/ + third_party/cmake/），例如：
#   unzip third_party_build-win_mingw_debug-v1.5.0.zip -d ../my_project/third_party
#
# 产物（out/pkg/）：
#   third_party_build-<preset>-<tag>.zip|tar.gz      压缩包
#   third_party_build-<preset>-<tag>.<ext>.sha256    压缩包的 SHA256
#   third_party_build-<preset>-<tag>.manifest.json   本包清单：各三方包版本 + 库文件逐项 SHA256
#                                            + 归档 SHA256（CI 用它复核 pin 版本）
#
# 用法：
#   ./package.sh --preset <preset> [--tag <tag>]
#   ./package.sh --preset win_mingw_debug --tag v1.5.0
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

# 从 CMakeLists.txt 读工程版本（set(THIRD_PARTY_BUILD_VERSION "1.0.0")），读不到返回空。
function read_third_party_build_version() {
    sed -n 's/^set(THIRD_PARTY_BUILD_VERSION "\([^"]*\)".*/\1/p' "${ROOT_DIR}/CMakeLists.txt" | head -1
}

function print_help() {
    echo "$(basename "$0") [options]"
    echo "Options:"
    echo "    -s, --preset=<preset-name>         Package release/<preset-name>. Required."
    echo "                                       List all presets of this platform: --preset=list"
    echo ""
    echo "    -t, --tag=<tag>                    Tag used in archive name, default: v<THIRD_PARTY_BUILD_VERSION>"
    echo "                                       from CMakeLists.txt (yyyyMMdd if unavailable)."
    echo "                                       Example: v1.5.0 -> third_party_build-win_mingw_debug-v1.5.0.zip"
    echo ""
    echo "        --help                         Get help info."
    echo ""
    echo "Output:"
    echo "    out/pkg/third_party_build-<preset>-<tag>.zip      (Windows)"
    echo "    out/pkg/third_party_build-<preset>-<tag>.tar.gz   (Linux / macOS)"
    echo "    out/pkg/third_party_build-<preset>-<tag>.<ext>.sha256"
    echo "    out/pkg/third_party_build-<preset>-<tag>.manifest.json  (package versions + per-file SHA256)"
    echo ""
    echo "Archive content: <preset>/* (from release/<preset>) + cmake/ (access scripts) + USAGE.md (docs/usage.md)"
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
        preset_array=("win_msvc_x64_debug" "win_msvc_x64_release" "win_msvc_x86_debug" "win_msvc_x86_release"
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
        package_version="$(read_third_party_build_version)"
        if [ -n "${package_version}" ]; then
            package_tag="v${package_version}"
        else
            package_tag="$(date "+%Y%m%d")"
        fi
    fi
    package_name="third_party_build-${package_preset}-${package_tag}"
    package_file="${PACKAGE_ROOT_DIR}/${package_name}.${package_ext}"
}

function hash_file() {
    local file="${1}"
    local hash=""

    if command -v sha256sum >/dev/null 2>&1; then
        hash="$(sha256sum "${file}" | awk '{print $1}')"
    elif command -v shasum >/dev/null 2>&1; then
        hash="$(shasum -a 256 "${file}" | awk '{print $1}')"
    else
        # CMake 3.19+ 自带：不依赖外部哈希工具（Windows 上 Git for Windows 没装 sha256sum 时兜底）
        hash="$(cmake -E sha256sum "${file}" | awk '{print $1}')"
    fi

    printf '%s' "${hash}"
}

function write_sha256() {
    local file="${1}"
    local sha256_file="${file}.sha256"
    local hash=""

    hash="$(hash_file "${file}")"
    if [ -z "${hash}" ]; then
        print_log "Generate sha256 for [${file}] failed." error
        exit 1
    fi
    printf '%s  %s\n' "${hash}" "$(basename "${file}")" >"${sha256_file}"
    print_log "SHA256: ${sha256_file}" info
}

# 读 <pkg>/lib/cmake/.../<Xxx>ConfigVersion.cmake 里的 PACKAGE_VERSION；读不到返回 unknown。
function read_package_version() {
    local version_file="${1}"
    local version=""

    if [ -n "${version_file}" ] && [ -f "${version_file}" ]; then
        version="$(sed -n 's/^set(PACKAGE_VERSION "\([^"]*\)".*/\1/p' "${version_file}" | head -1)"
    fi
    if [ -z "${version}" ]; then
        version="unknown"
    fi
    printf '%s' "${version}"
}

# 读 <pkg>/include/<header> 里的版本宏，例如 sqlite3.h 的 `#define SQLITE_VERSION        "3.54.1"`。
# 注意宏名与值之间是对齐用的多个空格，不能用 `#define <MACRO> "` 这种单空格模式；
# 用 -E（而不是 BRE 的 \+）：macOS 自带 BSD sed 不认 BRE 里的 `\+`。
# 读取失败返回 unknown。
function read_header_version() {
    local header_file="${1}"
    local macro="${2}"
    local version=""

    if [ -n "${header_file}" ] && [ -f "${header_file}" ] && [ -n "${macro}" ]; then
        version="$(sed -E -n "s/^#[[:space:]]*define[[:space:]]+${macro}[[:space:]]+\"([^\"]*)\".*/\1/p" "${header_file}" | head -1)"
    fi
    if [ -z "${version}" ]; then
        version="unknown"
    fi
    printf '%s' "${version}"
}

# 生成 <包名>.manifest.json：消费方/CI 不必解压就能核对包内容与版本。
# 结构固定、字段扁平，CI 里可以直接 grep 校验（"googletest": "1.18.0"）。
function write_manifest() {
    local preset_dir="${1}"
    local archive_file="${2}"
    local manifest_file="${PACKAGE_ROOT_DIR}/${package_name}.manifest.json"
    local third_party_build_version=""
    local git_commit=""
    local cjson_version=""
    local gtest_version=""
    local sqlite3_version=""
    local archive_size=""
    local archive_hash=""
    local library_files=""
    local path=""
    local hash=""

    third_party_build_version="$(read_third_party_build_version)"
    git_commit="$(git -C "${ROOT_DIR}" rev-parse --short HEAD 2>/dev/null || echo unknown)"
    cjson_version="$(read_package_version "${preset_dir}/cjson/lib/cmake/cJSON/cJSONConfigVersion.cmake")"
    gtest_version="$(read_package_version "${preset_dir}/googletest/lib/cmake/GTest/GTestConfigVersion.cmake")"
    # sqlite3 没有 CMake 包配置，版本只能从头文件里的 SQLITE_VERSION 取。
    sqlite3_version="$(read_header_version "${preset_dir}/sqlite3/include/sqlite3.h" SQLITE_VERSION)"
    archive_size="$(wc -c <"${archive_file}" | tr -d ' ')"
    archive_hash="$(hash_file "${archive_file}")"

    # 逐文件 SHA256：只列各包 lib/ 与 bin/ 下的二进制（头文件不含 ABI，不必逐项记录）
    library_files=""
    while IFS= read -r path; do
        [ -z "${path}" ] && continue
        hash="$(hash_file "${preset_dir}/${path}")"
        if [ -n "${library_files}" ]; then
            library_files="${library_files},"
        fi
        library_files="${library_files}
    { \"path\": \"${path}\", \"sha256\": \"${hash}\" }"
    done <<EOF
$(cd "${preset_dir}" && find . -type f \( -path "*/lib/*" -o -path "*/bin/*" \) | sed 's|^\./||' | LC_ALL=C sort)
EOF

    cat >"${manifest_file}" <<EOF
{
  "schema": 1,
  "name": "${package_name}",
  "preset": "${package_preset}",
  "tag": "${package_tag}",
  "third_party_build_version": "${third_party_build_version}",
  "generated_at": "$(date -u "+%Y-%m-%dT%H:%M:%SZ")",
  "git_commit": "${git_commit}",
  "packages": {
    "cjson": "${cjson_version}",
    "googletest": "${gtest_version}",
    "sqlite3": "${sqlite3_version}"
  },
  "archive": {
    "file": "$(basename "${archive_file}")",
    "size": ${archive_size},
    "sha256": "${archive_hash}"
  },
  "library_files": [${library_files}
  ]
}
EOF

    if [ ! -s "${manifest_file}" ]; then
        print_log "Generate manifest [${manifest_file}] failed." error
        exit 1
    fi
    print_log "Manifest: ${manifest_file}" info
}

function package_preset_dir() {
    local preset_dir="${INSTALL_ROOT_DIR}/${package_preset}"
    if [ ! -d "${preset_dir}" ]; then
        print_log "[${preset_dir}] not exist. Run: cmake_tools.sh --preset ${package_preset} --configure --build --install" error
        exit 1
    fi
    if [ ! -d "${preset_dir}/cjson" ] && [ ! -d "${preset_dir}/googletest" ] && [ ! -d "${preset_dir}/sqlite3" ]; then
        print_log "[${preset_dir}] has no package dir (cjson/googletest/sqlite3), package content is incomplete." error
        exit 1
    fi

    rm -f "${package_file}" "${package_file}.sha256" "${PACKAGE_ROOT_DIR}/${package_name}.manifest.json"
    mkdir -p "${PACKAGE_ROOT_DIR}"

    # 归档目录：先拷一份到临时目录，这样能把仓库里的文档也放进压缩包顶层
    # （cmake -E tar 只能归档当前目录下的真实路径，加不了外部文件）。
    # 预设目录整体放进 <preset>/ 子目录，和接入脚本要求的 <third_party>/<preset>/ 布局对齐。
    local stage_dir="${PACKAGE_ROOT_DIR}/.stage/${package_name}"
    rm -rf "${stage_dir}"
    mkdir -p "${stage_dir}/${package_preset}"
    if ! cp -a "${preset_dir}/." "${stage_dir}/${package_preset}/"; then
        print_log "Copy [${preset_dir}] to [${stage_dir}/${package_preset}] failed." error
        rm -rf "${stage_dir}"
        exit 1
    fi

    # 接入目录：外层路由 + 预设推断（cmake/preset_info.cmake）注入到压缩包顶层 cmake/，
    # 解压到 third_party/ 后 `include("third_party/cmake/ThirdPartyBuildConfig.cmake")` 即可用。
    # 这两份与预设无关，直接取源码树（install 写进 release/cmake/ 的是同一份内容）。
    local access_script="${ROOT_DIR}/cmake/config/ThirdPartyBuildConfig.cmake"
    local preset_info_script="${ROOT_DIR}/cmake/preset_info.cmake"
    # 内层脚本由 install 写进 release/<preset>/cmake/，随包目录一起进压缩包；缺了说明没 install。
    if [ ! -f "${preset_dir}/cmake/ThirdPartyBuildConfig.cmake" ]; then
        print_log "[${preset_dir}/cmake/ThirdPartyBuildConfig.cmake] not exist; run 'cmake --install' first. Package without preset access script." warning
    fi
    if [ -f "${access_script}" ] && [ -f "${preset_info_script}" ]; then
        # 注入时把版本占位符替换成 CMakeLists.txt 里的实际值（唯一源），保证包里带正确版本
        local access_version
        access_version="$(read_third_party_build_version)"
        if ! mkdir -p "${stage_dir}/cmake" ||
            ! sed "s|@THIRD_PARTY_BUILD_VERSION@|${access_version}|g" "${access_script}" >"${stage_dir}/cmake/ThirdPartyBuildConfig.cmake" ||
            ! sed "s|@THIRD_PARTY_BUILD_VERSION@|${access_version}|g" "${preset_info_script}" >"${stage_dir}/cmake/preset_info.cmake"; then
            print_log "Copy [${access_script}] / [${preset_info_script}] to [${stage_dir}/cmake] failed." error
            rm -rf "${stage_dir}"
            exit 1
        fi
    else
        print_log "[${access_script}] or [${preset_info_script}] not exist. Package without access script." warning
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

    # 归档内条目：临时目录下的顶层条目（<preset>/ cmake/ USAGE.md）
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
    write_manifest "${preset_dir}" "${package_file}"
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
