include_guard(GLOBAL)

################################################################################
# ThirdPartyBuild 接入脚本——内层（预设包）
#
# install 到 <preset>/cmake/ThirdPartyBuildConfig.cmake，随包目录一起交付。
# 只处理"这个预设的包怎么用"：版本号、CMAKE_PREFIX_PATH、运行时库部署函数。
# 不需要知道预设是怎么推断出来的（那是外层的事）。
################################################################################

## 版本号（生成时替换，勿手改）##
# 唯一源是 CMakeLists.txt 的 set(THIRD_PARTY_BUILD_VERSION "x.y.z")，安装/打包时替换；
# 直接用源码目录里的这份 include 时占位符未替换，版本退回 "unknown"。
set(ThirdPartyBuild_VERSION "@THIRD_PARTY_BUILD_VERSION@")
if (ThirdPartyBuild_VERSION MATCHES "^@")
    set(ThirdPartyBuild_VERSION "unknown")
endif()
set(THIRD_PARTY_BUILD_VERSION "${ThirdPartyBuild_VERSION}")

get_filename_component(THIRD_PARTY_BUILD_ROOT "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
get_filename_component(THIRD_PARTY_BUILD_PRESET "${THIRD_PARTY_BUILD_ROOT}" NAME)

list(APPEND CMAKE_PREFIX_PATH
    "${THIRD_PARTY_BUILD_ROOT}/cjson"
    "${THIRD_PARTY_BUILD_ROOT}/googletest"
    "${THIRD_PARTY_BUILD_ROOT}/sqlite3")
message(STATUS "ThirdPartyBuild: ${THIRD_PARTY_BUILD_ROOT}")

########## 运行时库部署（dll / .so / .dylib）##########
#
# cjson 只产出动态库（cjson.dll / libcjson.so / libcjson.dylib），sqlite3 也同时产出动态库，
# 消费方若链的是动态库，运行时就必须能在 exe 旁边（Windows）或 rpath 上（Linux/macOS）找到它们：
#
#   third_party_build_deploy_runtime_libraries(<target> [<pkg>...])       构建后拷贝（Windows 推荐）
#   third_party_build_install_runtime_libraries(<destination> [<pkg>...]) 安装时拷贝
#
# 不带 <pkg> 时部署当前预设下全部包；只想拷自己链的那些时显式点名，
# 例如 third_party_build_deploy_runtime_libraries(app cjson)。
# 只按后缀收集运行时产物（Windows 是 *.dll），不会把同目录的 sqlite3.exe（命令行）或
# sqlite3.lib / *.a（静态库、导入库）带进去。

# 收集运行时库文件列表，写进 out_var。可选参数包名限定范围。
function(third_party_build_runtime_libraries out_var)
    set(_packages cjson googletest sqlite3)
    if (ARGC GREATER 1)
        set(_packages "${ARGN}")
    endif()

    set(_libs "")
    foreach(_pkg IN LISTS _packages)
        if (NOT EXISTS "${THIRD_PARTY_BUILD_ROOT}/${_pkg}")
            message(WARNING
                "ThirdPartyBuild: package [${_pkg}] is not present under [${THIRD_PARTY_BUILD_ROOT}], skipped.")
            continue()
        endif()

        if (WIN32)
            file(GLOB _pkg_libs "${THIRD_PARTY_BUILD_ROOT}/${_pkg}/bin/*.dll")
        elseif (APPLE)
            file(GLOB _pkg_libs "${THIRD_PARTY_BUILD_ROOT}/${_pkg}/lib/*.dylib")
        else()
            file(GLOB _pkg_libs "${THIRD_PARTY_BUILD_ROOT}/${_pkg}/lib/*.so*")
        endif()
        list(APPEND _libs ${_pkg_libs})
    endforeach()

    if (_libs)
        list(REMOVE_DUPLICATES _libs)
    endif()
    set(${out_var} "${_libs}" PARENT_SCOPE)
endfunction()

# 构建后把运行时库拷到 target 的输出目录（等价于 app-local 部署）。
# 只能传本轮 add_executable()/add_library() 建的普通 target，不能传 imported target。
function(third_party_build_deploy_runtime_libraries target)
    if (NOT TARGET ${target})
        message(FATAL_ERROR
            "third_party_build_deploy_runtime_libraries(): [${target}] is not a target. "
            "Pass a target created in this directory (imported targets are not supported).")
    endif()

    third_party_build_runtime_libraries(_libs ${ARGN})
    if (NOT _libs)
        return()
    endif()

    add_custom_command(TARGET ${target}
        POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            ${_libs}
            $<TARGET_FILE_DIR:${target}>
        COMMAND_EXPAND_LISTS
        VERBATIM
        COMMENT "ThirdPartyBuild: copying runtime libraries"
    )
endfunction()

# 安装时把运行时库装到 destination（通常是 ${CMAKE_INSTALL_BINDIR}，与 exe 同目录）。
# CMake 没有"安装目录版的 $<TARGET_FILE_DIR>"，所以目标目录由调用方给出。
function(third_party_build_install_runtime_libraries destination)
    third_party_build_runtime_libraries(_libs ${ARGN})
    if (NOT _libs)
        return()
    endif()

    install(FILES ${_libs} DESTINATION "${destination}")
endfunction()
