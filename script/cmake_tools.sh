#!/usr/bin/env bash
# 三方库构建脚本：按 preset 配置 → 构建（ExternalProject 下载/编译）→ 安装到 release/（交付根）。
# 约定：预设名与 CMakePresets.json 一致；工具链/编译参数不在脚本里重复维护，
# 而是由 configure 生成的 <build>/third_party_build.conf 回填。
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

readonly BUILDCACHE_ROOT_DIR="${ROOT_DIR}/out/build"
readonly EXTERNAL_ROOT_DIR="${ROOT_DIR}/out/external"
readonly INSTALL_ROOT_DIR="${ROOT_DIR}/release"
readonly TOOLCHAIN_FILE_DIR="${ROOT_DIR}/cmake/toolchains"
readonly BUILD_CONFIG_NAME="third_party_build.conf"

arg_enable_clean=1
# release/<preset> 是交付产物目录（消费方会整目录拷走或打包分发），
# 默认只清构建缓存；要重新生成交付目录必须显式 --clean=install 或 --clean=all。
arg_clean_type="build"

arg_enable_configure=1
arg_preset=""

arg_enable_build=1
arg_target="all"

arg_enable_install=1
arg_install_prefix=""

arg_enable_ctest=1
arg_ctest_case="all"

arg_enable_list_param=1

preset_array=("")

cmake_source_dir="${ROOT_DIR}"
cmake_binary_dir=""
cmake_install_prefix=""
cmake_build_type=""
cmake_toolchain_file=""
cmake_generator=""
cmake_preset=""
cmake_build_target=""
cmake_configure_param_cfg=""
ARCHITECTURE="x64"
env_param_file=""

g_is_init_param=1

function print_help() {
    echo "$(basename "$0") [options]"
    echo "Options:"
    echo "    -c, --clean[=<clean-type>]         Clean build cache. Default clean build."
    echo "                                       Types: build(default), external, install, all"
    echo "                                       WARN: external/all 会删除 out/external/<preset>"
    echo "                                             三方仓 build（含 .stamp）/prefix，需重新下载编译；"
    echo "                                             install/all 会删除 release/<preset> 交付目录"
    echo ""
    echo "    -s, --preset[=<preset-name>]       CMake configure preset."
    echo "                                       List all presets: --preset=list"
    echo "                                       Windows: win_msvc_x64_debug(default), win_msvc_x64_release,"
    echo "                                                win_msvc_x86_debug, win_msvc_x86_release,"
    echo "                                                win_clang_cl_debug, win_clang_cl_release,"
    echo "                                                win_clang_msvc_debug, win_clang_msvc_release,"
    echo "                                                win_clang_mingw_debug, win_clang_mingw_release,"
    echo "                                                win_mingw_debug, win_mingw_release"
    echo "                                       Linux:   linux_clang_debug(default), linux_clang_release,"
    echo "                                                linux_gnu_debug, linux_gnu_release"
    echo "                                       Darwin:  darwin_clang_debug(default), darwin_clang_release"
    echo ""
    echo "        --configure                    Run CMake configure by preset."
    echo ""
    echo "        --build[=<target-name>]        Run CMake build. Default build all targets."
    echo "                                       Build all targets:    --build(default) or --build=all"
    echo "                                       List all target name: --build=list"
    echo ""
    echo "        --install[=<prefix>]           Run CMake install. Default install all."
    echo "                                       Install prefix: --install=<dir>"
    echo "                                       Default prefix: release"
    echo ""
    echo "        --ctest[=<ctest-case>]         Rerun ctest case TEST_ALL:    --ctest or --ctest=all"
    echo "                                       Run target ctest case:        --ctest=<ctest-case>"
    echo "                                       Run last failed ctest case:   --ctest=rerun"
    echo "                                       List all gtest case:          --ctest=list"
    echo "        --list                         List cmake configure param."
    echo ""
    echo "        --help                         Get help info."
}

function clean_env() {
    # 用解析后的 cmake_preset：未显式给 --preset 时清当前平台默认预设，
    # 而不是把整个 out/build、release 目录删掉。
    local build_dir="${BUILDCACHE_ROOT_DIR}/${cmake_preset}"
    local external_dir="${EXTERNAL_ROOT_DIR}/${cmake_preset}"
    local install_dir="${INSTALL_ROOT_DIR}/${cmake_preset}"

    case "${arg_clean_type}" in
    all)
        rm_dir "${build_dir}"
        # 三方仓的 build（含 .stamp）/prefix 必须一起删。
        print_log "Remove external project state [${external_dir}] (三方仓 build（含 .stamp）/prefix), 需要重新下载编译。" warning
        rm_dir "${external_dir}"
        print_log "Remove install dir [${install_dir}] (交付产物), 需要重新构建并 install。" warning
        rm_dir "${install_dir}"
        ;;
    build)
        rm_dir "${build_dir}"
        ;;
    external)
        print_log "Remove external project state [${external_dir}] (三方仓 build（含 .stamp）/prefix), 需要重新下载编译。" warning
        rm_dir "${external_dir}"
        ;;
    install)
        print_log "Remove install dir [${install_dir}] (交付产物), 需要重新构建并 install。" warning
        rm_dir "${install_dir}"
        ;;
    list)
        echo "build(default), external, install, all"
        ;;
    *)
        print_log "Invalid clean type: [${arg_clean_type}]" error
        exit 1
        ;;
    esac
}

function list_cmake_configure_param_in_dir() {
    local RED='\033[0;31m'
    local GREEN='\033[32m'
    local BLUE='\033[34m'
    local NC='\033[0m'

    local build_dir="${1}"
    local configure_param_cfg="${build_dir}/${BUILD_CONFIG_NAME}"
    if [ ! -e "${configure_param_cfg}" ]; then
        print_log "${configure_param_cfg} not exist." error
        return 1
    fi
    echo "----- ${build_dir} -----"
    while IFS= read -r line; do
        [ -z "${line}" ] && continue
        case "${line}" in
        \#*) continue ;;
        esac
        local key="${line%%=*}"
        local val="${line#*=}"
        local white_space="                              "
        echo -e "${BLUE}${key}:${white_space:${#key}}${val}${NC}"
    done <"${configure_param_cfg}"
}

function list_cmake_configure_param() {
    if [ -n "${arg_preset}" ] && [ "${arg_preset}" != "all" ]; then
        list_cmake_configure_param_in_dir "${cmake_binary_dir}"
    else
        find "${BUILDCACHE_ROOT_DIR}" -mindepth 1 -maxdepth 1 -type d -not -name '.*' -print0 2>/dev/null |
            while IFS= read -r -d '' dir; do
                list_cmake_configure_param_in_dir "${dir}"
            done
    fi
}

function init_cmake_preset() {
    # Git Bash(MSYS)/MinGW/Cygwin 的 uname 是 MINGW64_NT-*、MSYS_NT-*、CYGWIN_NT-*，
    # 统一按 Windows 处理；WSL 的 uname 是 Linux，按 Linux 处理。
    os=$(uname -s)
    case "${os}" in
    MINGW* | MSYS* | CYGWIN*)
        os="Windows"
        ;;
    esac

    case ${os} in
    Windows)
        cmake_preset="win_msvc_x64_debug"
        preset_array=("win_msvc_x64_debug" "win_msvc_x64_release" "win_msvc_x86_debug" "win_msvc_x86_release"
            "win_clang_cl_debug" "win_clang_cl_release"
            "win_clang_msvc_debug" "win_clang_msvc_release"
            "win_clang_mingw_debug" "win_clang_mingw_release"
            "win_mingw_debug" "win_mingw_release")
        ;;
    Linux)
        cmake_preset="linux_clang_debug"
        preset_array=("linux_gnu_debug" "linux_gnu_release" "linux_clang_debug" "linux_clang_release")
        ;;
    Darwin)
        cmake_preset="darwin_clang_debug"
        preset_array=("darwin_clang_debug" "darwin_clang_release")
        ;;
    *)
        print_log "os: ${os} error!" error
        exit 1
        ;;
    esac

    if [ -n "${arg_preset}" ] && [ "${arg_preset}" != "all" ]; then
        cmake_preset="${arg_preset}"
    fi
    cmake_binary_dir="${BUILDCACHE_ROOT_DIR}/${cmake_preset}"
    external_build_dir="${EXTERNAL_ROOT_DIR}/${cmake_preset}"
}

function init_cmake_configure_param() {
    case "${os}" in
    Windows)
        case "${cmake_preset}" in
        win_msvc_x64_debug | win_msvc_x64_release)
            cmake_toolchain_file="${TOOLCHAIN_FILE_DIR}/win_msvc.cmake"
            cmake_generator="Ninja"
            env_param_file="${SCRIPT_DIR}/load_msvc_env.sh"
            ;;
        win_msvc_x86_debug | win_msvc_x86_release)
            cmake_toolchain_file="${TOOLCHAIN_FILE_DIR}/win_msvc.cmake"
            cmake_generator="Ninja"
            ARCHITECTURE="x86"
            env_param_file="${SCRIPT_DIR}/load_msvc_env.sh"
            ;;
        win_clang_cl_debug | win_clang_cl_release)
            cmake_toolchain_file="${TOOLCHAIN_FILE_DIR}/win_clang_cl.cmake"
            cmake_generator="Ninja"
            ;;
        win_clang_msvc_debug | win_clang_msvc_release)
            cmake_toolchain_file="${TOOLCHAIN_FILE_DIR}/win_clang_msvc.cmake"
            cmake_generator="Ninja"
            ;;
        win_clang_mingw_debug | win_clang_mingw_release)
            cmake_toolchain_file="${TOOLCHAIN_FILE_DIR}/win_clang_mingw.cmake"
            cmake_generator="MinGW Makefiles"
            env_param_file="${SCRIPT_DIR}/load_mingw_env.sh"
            ;;
        win_mingw_debug | win_mingw_release)
            cmake_toolchain_file="${TOOLCHAIN_FILE_DIR}/win_mingw.cmake"
            cmake_generator="MinGW Makefiles"
            env_param_file="${SCRIPT_DIR}/load_mingw_env.sh"
            ;;
        *)
            print_log "Preset: ${cmake_preset} error!" error
            exit 1
            ;;
        esac
        ;;
    Linux)
        case "${cmake_preset}" in
        linux_gnu_debug | linux_gnu_release)
            cmake_toolchain_file="${TOOLCHAIN_FILE_DIR}/linux_gnu.cmake"
            cmake_generator="Unix Makefiles"
            ;;
        linux_clang_debug | linux_clang_release)
            cmake_toolchain_file="${TOOLCHAIN_FILE_DIR}/linux_clang.cmake"
            cmake_generator="Unix Makefiles"
            ;;
        *)
            print_log "Preset: ${cmake_preset} error!" error
            exit 1
            ;;
        esac
        ;;
    Darwin)
        cmake_toolchain_file="${TOOLCHAIN_FILE_DIR}/darwin_clang.cmake"
        cmake_generator="Unix Makefiles"
        ;;
    *)
        print_log "os: ${os} error!"
        exit 1
        ;;
    esac

    case "${cmake_preset}" in
    *_debug) cmake_build_type="Debug" ;;
    *_release) cmake_build_type="Release" ;;
    *)
        print_log "Preset: ${cmake_preset} error!" error
        exit 1
        ;;
    esac

    if [ -z "${arg_install_prefix}" ]; then
        # 交付根是 release/：install 写出 release/<preset>/（包）与 release/cmake/（接入脚本）。
        cmake_install_prefix="${INSTALL_ROOT_DIR}"
    else
        cmake_install_prefix="${arg_install_prefix}"
    fi

    if [ -n "${env_param_file}" ]; then
        # shellcheck disable=SC1090
        source "${env_param_file}"
    fi
    g_is_init_param=0
    print_log "Init CMake configure param success." info
}

function init_cmake_env() {
    if [ ${g_is_init_param} -eq 0 ]; then
        return 0
    fi

    if [ ! -d "${cmake_binary_dir}" ]; then
        print_log "[${cmake_preset}] CMake not configure." error
        exit 1
    fi
    cmake_configure_param_cfg="${cmake_binary_dir}/${BUILD_CONFIG_NAME}"

    if [ -e "${cmake_configure_param_cfg}" ]; then
        # shellcheck disable=SC1090
        source "${cmake_configure_param_cfg}"
        g_is_init_param=0
    else
        print_log "${cmake_configure_param_cfg} not exist." error
        exit 1
    fi
    if [ -n "${env_param_file}" ]; then
        # shellcheck disable=SC1090
        source "${env_param_file}"
    fi
}

function cmake_configure() {
    # 清本仓 build 树，避免增量 configure 带着上一次结论掩盖报错。
    rm_dir "${cmake_binary_dir}"
    # 清三方库步骤标记：让 ExternalProject 重走 configure/install（对象文件复用、不重编），
    # 安装前缀等配置变化也能生效。
    rm -rf "${external_build_dir}"/*/build/.stamp

    init_cmake_configure_param

    if cmake \
        -S "${cmake_source_dir}" \
        -B "${cmake_binary_dir}" \
        -G "${cmake_generator}" \
        -DCMAKE_TOOLCHAIN_FILE="${cmake_toolchain_file}" \
        -DCMAKE_BUILD_TYPE="${cmake_build_type}" \
        -DCMAKE_INSTALL_PREFIX="${cmake_install_prefix}" \
        -DCMAKE_PRESET="${cmake_preset}" \
        -DTHIRD_PARTY_BUILD_ENABLE_CONSUMER_TEST="ON" \
        -DENV_PARAM_FILE="${env_param_file}"; then
        print_log "[${cmake_preset}] CMake configuration success." info
    else
        print_log "[${cmake_preset}] CMake configuration failed." error
        exit 1
    fi
}

function cmake_build() {
    init_cmake_env
    rm_dir "${external_install_dir}"

    readonly cmake_build_target="${arg_target}"
    case "${cmake_build_target}" in
    list)
        cmake --build "${cmake_binary_dir}" --target "help"
        ;;
    *)
        if cmake --build "${cmake_binary_dir}" --target "${cmake_build_target}" -j4; then
            print_log "[${cmake_preset}] CMake build success." info
        else
            print_log "[${cmake_preset}] CMake build failed." error
            exit 1
        fi
        ;;
    esac
}

function cmake_install() {
    init_cmake_env

    rm_dir "${cmake_install_prefix}/cmake"

    if cmake --install "${cmake_binary_dir}"; then
        print_log "[${cmake_preset}] installed to [${cmake_install_prefix}]" info
    else
        print_log "[${cmake_preset}] install to [${cmake_install_prefix}] failed." error
        exit 1
    fi
}

function run_ctest() {
    init_cmake_env

    # 与 CMakePresets.json 的 testPresets 对齐：同时输出文本日志和 JUnit 报告
    local output_dir="${TESTING_ROOT_DIR}/${cmake_preset}_ctest"
    local ctest_output_args=("--output-log" "${output_dir}/Test_ALL.log")
    if ctest --help 2>/dev/null | grep -q -- '--output-junit'; then
        ctest_output_args+=("--output-junit" "${output_dir}/Test_ALL.xml")
    fi

    case "${arg_ctest_case}" in
    list)
        ctest --test-dir "${cmake_binary_dir}" -N
        ;;
    rerun)
        create_dir "${output_dir}"
        if ctest --rerun-failed --output-on-failure --no-tests=error --test-dir "${cmake_binary_dir}" "${ctest_output_args[@]}"; then
            print_log "[${cmake_preset}] ctest --rerun-failed success." info
        else
            print_log "[${cmake_preset}] ctest --rerun-failed failed." error
            exit 1
        fi
        ;;
    all)
        create_dir "${output_dir}"
        if ctest --output-on-failure --no-tests=error --test-dir "${cmake_binary_dir}" "${ctest_output_args[@]}"; then
            print_log "[${cmake_preset}] ctest all success." info
        else
            print_log "[${cmake_preset}] ctest all failed." error
            exit 1
        fi
        ;;
    *)
        create_dir "${output_dir}"
        if ctest --output-on-failure --no-tests=error --test-dir "${cmake_binary_dir}" -R "${arg_ctest_case}" "${ctest_output_args[@]}"; then
            print_log "[${cmake_preset}] ctest run test case [${arg_ctest_case}] success." info
        else
            print_log "[${cmake_preset}] ctest run test case [${arg_ctest_case}] failed." info
            exit 1
        fi
        ;;
    esac
}

function main() {
    if ! ARGS=$(
        getopt -o c::s: \
            --long clean::,install::,preset:,configure,build::,ctest::,help,list \
            -n "$0" -- "$@"
    ); then
        print_log "getopt failed." error
        exit 1
    fi

    eval set -- "$ARGS"

    while true; do
        case "$1" in
        -c | --clean)
            arg_enable_clean=0
            if [ -n "${2}" ]; then
                arg_clean_type="${2}"
            fi
            shift 2
            ;;
        -s | --preset)
            arg_preset="${2}"
            shift 2
            ;;
        --configure)
            arg_enable_configure=0
            shift 1
            ;;
        --build)
            arg_enable_build=0
            if [ -n "${2}" ]; then
                arg_target="${2}"
            fi
            shift 2
            ;;
        --install)
            arg_enable_install=0
            if [ -n "${2}" ]; then
                arg_install_prefix="${2}"
            fi
            shift 2
            ;;
        --ctest)
            arg_enable_ctest=0
            if [ -n "${2}" ]; then
                arg_ctest_case="${2}"
            fi
            shift 2
            ;;
        --list)
            arg_enable_list_param=0
            shift 1
            ;;
        --help)
            print_help
            exit 0
            ;;
        --)
            shift 1
            break
            ;;
        *)
            print_log "Invalid getopt param [${1}]." error
            exit 1
            ;;
        esac
    done

    readonly arg_enable_clean
    readonly arg_clean_type
    readonly arg_enable_configure
    readonly arg_preset
    readonly arg_enable_build
    readonly arg_target
    readonly arg_enable_install
    readonly arg_enable_ctest

    init_cmake_preset

    if [ "${arg_preset}" == "list" ]; then
        echo "${preset_array[@]}"
        exit 0
    fi

    if [ ${arg_enable_clean} -eq 0 ]; then
        clean_env
        exit 0
    fi

    if [ ${arg_enable_list_param} -eq 0 ]; then
        list_cmake_configure_param
    fi

    if [ ${arg_enable_configure} -eq 0 ]; then
        cmake_configure
    fi

    if [ ${arg_enable_build} -eq 0 ]; then
        cmake_build
    fi

    if [ ${arg_enable_install} -eq 0 ]; then
        cmake_install
    fi

    if [ ${arg_enable_ctest} -eq 0 ]; then
        run_ctest
    fi
}

main "$@"
