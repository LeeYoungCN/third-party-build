# ThirdPartyBuildConfig.cmake —— 消费方接入脚本（只做路由，没有任何输入）
#
# 放到 `<third_party>/cmake/` 下，include 后直接用标准 find_package：
#
#   include("${PROJECT_SOURCE_DIR}/third_party/cmake/ThirdPartyBuildConfig.cmake")
#   find_package(GTest CONFIG REQUIRED)     # → GTest::gtest / GTest::gtest_main
#   find_package(cJSON CONFIG REQUIRED)     # → cjson
#   find_package(SQLite3 REQUIRED)          # → SQLite3::SQLite3（MODULE 模式，不加 CONFIG）
#
# 它按**消费方自己的**编译器与构建类型推断预设名（与 cmake/preset_info.cmake 同一份实现），
# 包目录就是 `<本文件>/../<preset>/{cjson,googletest,sqlite3}`，加进 CMAKE_PREFIX_PATH。
# 这个目录不存在就直接报错，唯一的例外是非 MSVC ABI 族（MinGW / Linux / macOS）：它们的发布物只有
# release，推断出 `*_debug` 而目录不在时会退回同族 `*_release`（只退一次，不枚举、不链式；本地自己
# 构建过 `*_debug` 则优先用它）。Release 压缩包解压到 `third_party/` 后天然就是这个布局：
#   <third_party>/cmake/ThirdPartyBuildConfig.cmake   → <third_party>/<preset>/{cjson,...}
#
# 例外：1.3.0 的压缩包（以及 `cp -a release/<preset> third_party/<preset>` 这种拷贝）把包内容
# 直接放在 `<preset>/` 下、脚本在 `<preset>/cmake/`，那时本文件的上一级目录本身就是包根，
# 直接用它、不推断预设：
#   <third_party>/<preset>/cmake/ThirdPartyBuildConfig.cmake → <third_party>/<preset>/{cjson,...}
#
# 路径完全由本文件所在位置决定，不读任何变量（包括消费方的 CMAKE_PRESET——它未必等于
# ThirdPartyBuild 的预设名，也可能与实际构建类型矛盾）。
#
# 输出变量：
#   ThirdPartyBuild_VERSION / THIRD_PARTY_BUILD_VERSION   third_party_build 版本（生成时填入）
#   THIRD_PARTY_BUILD_ROOT                                包目录
#   THIRD_PARTY_BUILD_PRESET                              预设名（包根布局下为空字符串）

include_guard(GLOBAL)

## 版本号（生成时替换，勿手改）##
# 唯一源是 CMakeLists.txt 的 set(THIRD_PARTY_BUILD_VERSION "x.y.z")，由
# script/refresh_config_file.sh 与 script/package.sh 在生成/打包时替换；
# 直接用源码目录里的这份 include 时占位符未替换，版本退回 "unknown"。
set(ThirdPartyBuild_VERSION "@THIRD_PARTY_BUILD_VERSION@")
if (ThirdPartyBuild_VERSION MATCHES "^@")
    set(ThirdPartyBuild_VERSION "unknown")
endif()
set(THIRD_PARTY_BUILD_VERSION "${ThirdPartyBuild_VERSION}")

########## 路由 ##########

# preset_info.cmake 与本文件同目录（`<third_party>/cmake/` 里就这两份）。
# 它会给 CMAKE_PRESET / ARCHITECTURE 赋值，放进函数里 include 即可把副作用关在局部。
function(_third_party_build_detect_preset out_var)
    set(_third_party_build_quiet TRUE)
    include("${CMAKE_CURRENT_LIST_DIR}/preset_info.cmake")
    set(${out_var} "${CMAKE_PRESET}" PARENT_SCOPE)
endfunction()

get_filename_component(_third_party_build_dir "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)

# 兼容 1.3.0 的布局：本文件的上一级目录里直接就有包（cjson/googletest/sqlite3，任一即可，
# 包被删过也照样认），说明这个目录本身就是包根（`<preset>/` 目录里放包内容的形态）。
# 此时不推断预设，直接用该目录。
if (EXISTS "${_third_party_build_dir}/cjson"
    OR EXISTS "${_third_party_build_dir}/googletest"
    OR EXISTS "${_third_party_build_dir}/sqlite3")
    set(THIRD_PARTY_BUILD_ROOT "${_third_party_build_dir}")
    set(THIRD_PARTY_BUILD_PRESET "")
else()
    # 1.4.0 起的布局只做一层路由：<本文件>/../<推断出的 preset> 就是包目录。
    _third_party_build_detect_preset(THIRD_PARTY_BUILD_PRESET)
    set(THIRD_PARTY_BUILD_ROOT "${_third_party_build_dir}/${THIRD_PARTY_BUILD_PRESET}")
    # 非 MSVC ABI 族（MinGW / Linux / macOS）发布物只有 release：本地没构建 *_debug 时退回同族
    # *_release。只退这一次，不枚举、不链式。MSVC ABI 族不退（/MDd 与 /MD 不能混用）。
    if (NOT IS_DIRECTORY "${THIRD_PARTY_BUILD_ROOT}"
        AND THIRD_PARTY_BUILD_PRESET MATCHES "_debug$"
        AND NOT THIRD_PARTY_BUILD_PRESET MATCHES "^(win_msvc_|win_clang_cl_|win_clang_msvc_)")
        string(REGEX REPLACE "_debug$" "_release" _third_party_build_release "${THIRD_PARTY_BUILD_PRESET}")
        if (IS_DIRECTORY "${_third_party_build_dir}/${_third_party_build_release}")
            message(STATUS "ThirdPartyBuild: ${THIRD_PARTY_BUILD_PRESET} not built, using ${_third_party_build_release}")
            set(THIRD_PARTY_BUILD_PRESET "${_third_party_build_release}")
            set(THIRD_PARTY_BUILD_ROOT "${_third_party_build_dir}/${THIRD_PARTY_BUILD_PRESET}")
        endif()
    endif()
    if (NOT IS_DIRECTORY "${THIRD_PARTY_BUILD_ROOT}")
        message(FATAL_ERROR
            "ThirdPartyBuild: 找不到包目录 ${THIRD_PARTY_BUILD_ROOT}\n"
            "按本机编译器与构建类型推断出的预设是 ${THIRD_PARTY_BUILD_PRESET}；"
            "请先构建该预设，或把 ${THIRD_PARTY_BUILD_PRESET}/ 目录放到 ${_third_party_build_dir}/ 下。"
            "若是 1.3.0 那种解压到 <preset>/ 的包，请把 cmake/ 与包目录放成同级。")
    endif()
endif()

# 包目录下三个包各占一层（{cjson,googletest,sqlite3}），逐个加进 CMAKE_PREFIX_PATH；
# 不存在的条目 find_package 会自己跳过，包缺失时的报错也由 find_package 给出。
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
