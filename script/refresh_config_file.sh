#!/usr/bin/env bash
# 把 cmake/config/*.cmake 同步到交付目录，供消费方 include。
#
# 只维护"一份"接入脚本：release/cmake/ThirdPartyBuildConfig.cmake。
#   - 消费方 set(THIRD_PARTY_BUILD_ROOT <third_party>) 后 include("${THIRD_PARTY_BUILD_ROOT}/cmake/ThirdPartyBuildConfig.cmake")，
#     由脚本按消费方编译器 + 构建类型挑 <third_party>/<preset>；
#   - release/<preset>/cmake/ 不再生成（每预设的包配置由各库自带，不再是 third_party_build 的职责）；
#     压缩包里那份由 script/package.sh 打包时注入，保证解压后自足。
# 第三方库没重新构建时，也能把接入脚本刷新到位。
SCRIPT_DIR="$(
    cd "$(dirname "$0")" || exit 1
    pwd
)"

ROOT_DIR="$(
    cd "${SCRIPT_DIR}/.." || exit 1
    pwd
)"

CONFIG_FILE_DIR="${ROOT_DIR}/cmake/config"

INSTALL_ROOT_DIR="${ROOT_DIR}/release"

# shellcheck disable=SC1091
source "${SCRIPT_DIR}/common_func.sh"

# 从 CMakeLists.txt 读 THIRD_PARTY_BUILD_VERSION（唯一源），用于替换接入脚本里的版本占位符
function read_third_party_build_version() {
    sed -n 's/^set(THIRD_PARTY_BUILD_VERSION "\([^"]*\)".*/\1/p' "${ROOT_DIR}/CMakeLists.txt" | head -1
}

function refresh_config_file() {
    if [ ! -d "${CONFIG_FILE_DIR}" ]; then
        print_log "Config dir [${CONFIG_FILE_DIR}] not exist." error
        return 1
    fi

    if [ ! -d "${INSTALL_ROOT_DIR}" ]; then
        print_log "Install root dir [${INSTALL_ROOT_DIR}] not exist." error
        return 1
    fi

    local third_party_build_version
    third_party_build_version="$(read_third_party_build_version)"
    if [ -z "${third_party_build_version}" ]; then
        print_log "Read THIRD_PARTY_BUILD_VERSION from [${ROOT_DIR}/CMakeLists.txt] failed." error
        return 1
    fi

    local multi_preset_dir="${INSTALL_ROOT_DIR}/cmake"
    mkdir -p "${multi_preset_dir}" || {
        print_log "Create [${multi_preset_dir}] failed." error
        return 1
    }

    # 镜像：cmake/config 里有的 *.cmake 覆盖/新建，多余的删除
    local config_file
    local config_file_list=()
    for config_file in "${CONFIG_FILE_DIR}"/*.cmake; do
        [ -e "${config_file}" ] || continue
        config_file_list+=("$(basename "${config_file}")")
    done

    local updated=0
    local config_file_name
    for config_file_name in "${config_file_list[@]}"; do
        if ! sed "s|@THIRD_PARTY_BUILD_VERSION@|${third_party_build_version}|g" \
            "${CONFIG_FILE_DIR}/${config_file_name}" >"${multi_preset_dir}/${config_file_name}"; then
            print_log "Copy [${config_file_name}] to [${multi_preset_dir}] failed." error
            return 1
        fi
        updated=$((updated + 1))
    done

    local installed
    for installed in "${multi_preset_dir}"/*.cmake; do
        [ -e "${installed}" ] || continue
        local installed_name
        installed_name="$(basename "${installed}")"
        local keep=1
        for config_file_name in "${config_file_list[@]}"; do
            if [ "${config_file_name}" == "${installed_name}" ]; then
                keep=0
                break
            fi
        done
        if [ ${keep} -ne 0 ]; then
            rm -f "${installed}"
            print_log "Remove stale [${installed}]" warning
        fi
    done

    print_log "Refresh [${multi_preset_dir}] success, ${updated} file(s), third_party_build ${third_party_build_version}." info

    # 旧的"每预设一份接入脚本"：删掉，避免两份逻辑并存（预设目录只该有各库自带的包配置）
    local preset_dir
    while IFS= read -r -d '' preset_dir; do
        rm -rf "${preset_dir}"
        print_log "Remove per-preset cmake dir [${preset_dir}]" warning
    done < <(find "${INSTALL_ROOT_DIR}" -mindepth 2 -maxdepth 2 -type d -name 'cmake' -print0)
}

refresh_config_file
