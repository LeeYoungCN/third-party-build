#!/usr/bin/bash
# 把 cmake/config/*.cmake 同步到已生成的 release/<preset>/cmake/ 里。
#
# 语义：以 cmake/config 为准做"镜像"——
#   - cmake/config 里有的文件 -> 覆盖/新建到每个 release/<preset>/cmake/；
#   - release/<preset>/cmake/ 里多余的 *.cmake（例如已删除的 mockcpp.cmake）-> 删除。
# 这样第三方库没重新构建时，也能把消费端配置（含 third_lib.cmake 一键接入脚本）刷新到位。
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

function refresh_config_file() {
    if [ ! -d "${CONFIG_FILE_DIR}" ]; then
        print_log "Config dir [${CONFIG_FILE_DIR}] not exist." error
        return 1
    fi

    local config_file
    local config_file_name
    local config_file_list=()

    for config_file in "${CONFIG_FILE_DIR}"/*.cmake; do
        [ -e "${config_file}" ] || continue
        config_file_list+=("$(basename "${config_file}")")
    done

    local dir
    while IFS= read -r -d '' dir; do
        local updated=0

        for config_file_name in "${config_file_list[@]}"; do
            if ! cp "${CONFIG_FILE_DIR}/${config_file_name}" "${dir}/${config_file_name}"; then
                print_log "Copy [${config_file_name}] to [${dir}] failed." error
                return 1
            fi
            updated=$((updated + 1))
        done

        # 删除 cmake/config 里已经不存在的片段（例如被裁掉的 mockcpp.cmake）
        local installed
        for installed in "${dir}"/*.cmake; do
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

        print_log "Refresh [${dir}] success, ${updated} file(s)." info
    done < <(find "${INSTALL_ROOT_DIR}" -mindepth 1 -maxdepth 2 -type d -name 'cmake' -print0)

}

refresh_config_file
