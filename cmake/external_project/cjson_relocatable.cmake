# cjson_relocatable.cmake —— 把 cJSON 安装出来的 CMake 包配置改成"可重定位"
#
# 由 cmake/external_project/cjson.cmake 在 cJSON 的 install 之后调用：
#   cmake -DCJSON_INSTALL_DIR=<prefix>/cjson -P cjson_relocatable.cmake
#
# 为什么需要这一步
#   cJSON 上游（v1.7.15 与 v1.7.19 都一样）把导出规则写成
#     install(EXPORT "${CJSON_LIB}" DESTINATION "${CMAKE_INSTALL_FULL_LIBDIR}/cmake/cJSON")
#     install(TARGETS ... INCLUDES DESTINATION "${CMAKE_INSTALL_FULL_INCLUDEDIR}")
#   DESTINATION 是绝对路径时，CMake 不会换算相对前缀，而是把构建机的绝对路径直接写进导出
#   文件（cjson.cmake 的 `set(_IMPORT_PREFIX "<构建机路径>")`、cjson-release.cmake 的
#   IMPORTED_IMPLIB/LOCATION、cJSONConfig.cmake 的 CJSON_INCLUDE_DIRS）。于是把安装树挪到
#   别的机器/别的目录后，find_package(cJSON CONFIG) 会报：
#     The imported target "cjson" references the file "...\cjson.lib" but this file does not exist.
#   升级 cJSON 版本没有用（1.7.19 仍然如此），只能安装后改写。
#
# 导出文件都在 <cjson>/lib/cmake/cJSON/ 下，所以"文件所在目录往上 4 级"就是 <cjson>：
#   .../cjson/lib/cmake/cJSON/cjson.cmake → lib/cmake/cJSON → lib/cmake → lib → <cjson>
#
# 改写是幂等的：文件里既没有绝对前缀、也不再引用旧前缀时直接跳过。
#
# 除了 CMake 包配置，还会改写 <cjson>/lib/pkgconfig/*.pc 里的 prefix/libdir/includedir，
# 改成基于 ${pcfiledir} 的相对路径（pkg-config 接入的消费方也不会拿到构建机路径）。

if (NOT CJSON_INSTALL_DIR)
    message(FATAL_ERROR "cjson_relocatable: -DCJSON_INSTALL_DIR=<prefix>/cjson is required")
endif()

set(_cjson_dir "${CJSON_INSTALL_DIR}")
set(_cjson_config_dir "${_cjson_dir}/lib/cmake/cJSON")

if (NOT IS_DIRECTORY "${_cjson_config_dir}")
    message(STATUS "cjson_relocatable: [${_cjson_config_dir}] not found, skip")
    return()
endif()

# 注意：这里要写进文件里的是字面量 ${CMAKE_CURRENT_LIST_FILE}，所以在 CMake 字符串里
# 用 \$ 转义，避免本脚本先把它们展开成自己的路径。
set(_cjson_prefix_block
"get_filename_component(_IMPORT_PREFIX \"\${CMAKE_CURRENT_LIST_FILE}\" PATH)
get_filename_component(_IMPORT_PREFIX \"\${_IMPORT_PREFIX}\" PATH)
get_filename_component(_IMPORT_PREFIX \"\${_IMPORT_PREFIX}\" PATH)
get_filename_component(_IMPORT_PREFIX \"\${_IMPORT_PREFIX}\" PATH)")

file(GLOB _cjson_config_files "${_cjson_config_dir}/*.cmake")
set(_cjson_patched_count 0)

# 先把导出里记录的旧前缀找出来：被安装到别处（换机器、换目录）之后，这些文件里写的是
# 当时构建机的绝对路径，不一定是当前的 CJSON_INSTALL_DIR。
set(_cjson_old_prefix "")
foreach(_cjson_config_file IN LISTS _cjson_config_files)
    file(READ "${_cjson_config_file}" _content)
    if (_content MATCHES "set\\(_IMPORT_PREFIX \"([^\"]+)\"\\)")
        set(_cjson_old_prefix "${CMAKE_MATCH_1}")
        break()
    endif()
endforeach()

foreach(_cjson_config_file IN LISTS _cjson_config_files)
    file(READ "${_cjson_config_file}" _content)

    # 是否还残留绝对前缀：set 行里写了非空绝对路径，或者引用了旧前缀。
    set(_needs_patch FALSE)
    if (_content MATCHES "set\\(_IMPORT_PREFIX \"[^\"]+\"\\)")
        set(_needs_patch TRUE)
    elseif (_cjson_old_prefix AND _content MATCHES "\"${_cjson_old_prefix}/")
        set(_needs_patch TRUE)
    elseif (_content MATCHES "\"${_cjson_dir}/")
        set(_needs_patch TRUE)
    endif()

    if (NOT _needs_patch)
        message(STATUS "cjson_relocatable: [${_cjson_config_file}] already relocatable, skip")
        continue()
    endif()

    # 1) 绝对前缀统一改成 ${_IMPORT_PREFIX}/...（先做普通替换，避免把 set 行一起卷进去）。
    #    注意：替换串里的 ${_IMPORT_PREFIX} 必须是字面量，用 \$ 转义，否则会被本脚本先展开成空值。
    if (_cjson_old_prefix)
        string(REPLACE "\"${_cjson_old_prefix}/" "\"\${_IMPORT_PREFIX}/" _content "${_content}")
        string(REPLACE "\"${_cjson_old_prefix}\"" "\"\${_IMPORT_PREFIX}\"" _content "${_content}")
    endif()
    string(REPLACE "\"${_cjson_dir}/" "\"\${_IMPORT_PREFIX}/" _content "${_content}")

    # 2) cjson.cmake 里的 `set(_IMPORT_PREFIX "<绝对路径>")` → 按文件自身位置推导。
    string(REGEX REPLACE
        "set\\(_IMPORT_PREFIX \"[^\"]+\"\\)"
        "${_cjson_prefix_block}"
        _content "${_content}")

    # 3) 用到 ${_IMPORT_PREFIX} 但自己没定义的（cjson-release.cmake / cJSONConfig.cmake）
    #    在文件开头补上推导；cJSONConfig.cmake 尤其重要，它在 include cjson.cmake 之前
    #    就用 ${_IMPORT_PREFIX} 拼 CJSON_INCLUDE_DIRS。
    if (NOT _content MATCHES "get_filename_component\\(_IMPORT_PREFIX")
        set(_content "${_cjson_prefix_block}\n${_content}")
    endif()

    file(WRITE "${_cjson_config_file}" "${_content}")
    math(EXPR _cjson_patched_count "${_cjson_patched_count} + 1")
    message(STATUS "cjson_relocatable: patched [${_cjson_config_file}]")
endforeach()

message(STATUS "cjson_relocatable: ${_cjson_patched_count} file(s) patched under [${_cjson_config_dir}]")

# ---------------------------------------------------------------------------
# pkg-config 文件同样写死了构建机绝对路径（上游 CMakeLists 用 CMAKE_INSTALL_FULL_LIBDIR /
# FULL_INCLUDEDIR 生成 libcjson.pc），换成另一台机器/目录后 pkg-config 拿到的仍是旧路径。
# 这里改成基于 ${pcfiledir} 的相对写法：<cjson>/lib/pkgconfig/libcjson.pc
#   prefix      = ${pcfiledir}/../..
#   libdir      = ${pcfiledir}/..
#   includedir  = ${pcfiledir}/../../include
#
# 注意：CMake 的 REGEX 不是按行匹配的，`.` 会跨行，所以锚点必须写成 "(^|\n)key=[^\n]*"，
#       否则 "^libdir=.*$" 会把整个文件吃掉，只剩一行。
# 幂等：libdir 与 includedir 都已经是 ${pcfiledir} 形式时跳过。
set(_cjson_pc_dir "${_cjson_dir}/lib/pkgconfig")
if (IS_DIRECTORY "${_cjson_pc_dir}")
    file(GLOB _cjson_pc_files "${_cjson_pc_dir}/*.pc")
    set(_cjson_pc_patched 0)
    foreach(_cjson_pc_file IN LISTS _cjson_pc_files)
        file(READ "${_cjson_pc_file}" _pc_content)
        if (_pc_content MATCHES "(^|\n)libdir=\\$\\{pcfiledir\\}/" AND _pc_content MATCHES "(^|\n)includedir=\\$\\{pcfiledir\\}/")
            message(STATUS "cjson_relocatable: [${_cjson_pc_file}] already relocatable, skip")
            continue()
        endif()

        # ${pcfiledir} 要作为字面量写进 .pc，故用 \$ 转义。
        string(REGEX REPLACE "(^|\n)prefix=[^\n]*" "\\1prefix=\${pcfiledir}/../.." _pc_content "${_pc_content}")
        string(REGEX REPLACE "(^|\n)libdir=[^\n]*" "\\1libdir=\${pcfiledir}/.." _pc_content "${_pc_content}")
        string(REGEX REPLACE "(^|\n)includedir=[^\n]*" "\\1includedir=\${pcfiledir}/../../include" _pc_content "${_pc_content}")
        file(WRITE "${_cjson_pc_file}" "${_pc_content}")
        math(EXPR _cjson_pc_patched "${_cjson_pc_patched} + 1")
        message(STATUS "cjson_relocatable: patched [${_cjson_pc_file}]")
    endforeach()
    message(STATUS "cjson_relocatable: ${_cjson_pc_patched} pkg-config file(s) patched under [${_cjson_pc_dir}]")
endif()
