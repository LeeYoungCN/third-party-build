#!/usr/bin/env bash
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

# 错误统一走 stderr：这样 `./update_release.sh 1>/dev/null` 只剩错误信息。
function log_error() {
    print_log "${1}" error >&2
}

os=$(uname -s)
case "${os}" in
MINGW* | MSYS* | CYGWIN*)
    os="Windows"
    ;;
esac

case ${os} in
Windows)
    preset_array=("win_msvc_x64_debug" "win_msvc_x64_release" "win_msvc_x86_debug" "win_msvc_x86_release"
        "win_clang_cl_debug" "win_clang_cl_release"
        "win_clang_msvc_debug" "win_clang_msvc_release"
        "win_clang_mingw_debug" "win_clang_mingw_release"
        "win_mingw_debug" "win_mingw_release")
    ;;
Linux)
    preset_array=("linux_gnu_debug" "linux_gnu_release" "linux_clang_debug" "linux_clang_release")
    ;;
Darwin)
    preset_array=("darwin_clang_debug" "darwin_clang_release")
    ;;
*)
    log_error "Unsupported platform: ${os}."
    exit 1
    ;;
esac

for PRESET in "${preset_array[@]}"; do
    print_log "Update [${PRESET}]: configure + build + install." info
    rm_dir "${ROOT_DIR}/release/${PRESET}"
    "${SCRIPT_DIR}/cmake_tools.sh" --preset="${PRESET}" --configure --build --install > out/update.log || exit 1
    print_log "Done [${PRESET}]." info
done

print_log "All ${#preset_array[@]} preset(s) updated." info
