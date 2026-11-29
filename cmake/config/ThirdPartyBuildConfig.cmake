# ThirdPartyBuildConfig.cmake —— 消费方一键接入脚本（只做"路由"）
#
# 只有一份，放在多预设父目录（release/cmake/ 或 third_party/cmake/），打包时也会打进压缩包顶层。
# 它只做一件事：**根据消费方自己的编译器与构建类型，选出对应的预设目录，并把该目录下各包的
# CMake 包配置位置加进 CMAKE_PREFIX_PATH**。消费方因此不需要 CMAKE_PRESET，也不需要拼
# `third_party/<preset>/<name>/include` 之类的路径。
#
#   # 指到放多个预设的目录（也可以直接指某个预设目录 / 解压后的包根目录）
#   set(THIRD_PARTY_BUILD_ROOT "${PROJECT_SOURCE_DIR}/third_party")
#   include("${THIRD_PARTY_BUILD_ROOT}/cmake/ThirdPartyBuildConfig.cmake")
#
#   find_package(GTest CONFIG REQUIRED)        # → GTest::gtest / GTest::gtest_main
#   find_package(cJSON CONFIG REQUIRED)        # → cjson
#   find_package(SQLite3 REQUIRED)             # → SQLite3::SQLite3 / SQLite::SQLite3（MODULE 模式，不加 CONFIG）
#   target_link_libraries(test PRIVATE GTest::gtest GTest::gtest_main)
#   target_link_libraries(app  PRIVATE cjson SQLite3::SQLite3)
#
#   # sqlite3 默认解析到动态库；要静态链接改用本脚本导出的 imported target：
#   #   target_link_libraries(app PRIVATE ThirdPartyBuild::sqlite3_static)
#
#   # 链了动态库（cjson 全是 dll；sqlite3 默认也是动态库）就需要部署运行时文件：
#   third_party_build_deploy_runtime_libraries(app)      # 构建后把 dll 拷到 exe 同目录
#   third_party_build_install_runtime_libraries(bin)     # 安装时把 dll 装到 bin/
#
# 路由规则：
#   1. 定位包根目录：THIRD_PARTY_BUILD_ROOT → CMAKE_THIRD_PARTY_PATH → 本文件位置的上一级；
#   2. 根目录是多预设父目录（<root>/<preset>/，预设目录名以 _debug/_release 结尾）时，
#      按消费方的编译器与构建类型挑预设：
#      MSVC→msvc_x64_*、clang-cl→win_clang_cl_*、Clang+MSVC ABI→win_clang_msvc_*、
#      MinGW→win_mingw_*、Linux GNU→linux_gnu_*、Linux Clang→linux_clang_*、macOS→darwin_clang_*；
#      构建类型不匹配时：
#        - MSVC ABI（msvc_* / win_clang_cl_* / win_clang_msvc_*）不允许退让（/MDd 与 /MD 不兼容）；
#        - MinGW / Linux / macOS 的 Debug 与 Release ABI 相同（Debug 只多 -g），可以退让；
#   3. 把 <root>/googletest、<root>/cjson 与 <root>/sqlite3 加进 CMAKE_PREFIX_PATH，之后消费方用标准
#      find_package 即可（cJSON 的导出文件在构建阶段已被改写成可重定位，见
#      cmake/external_project/cjson_relocatable.cmake；sqlite3 不发 CMake 包配置，靠 CMake 自带的
#      FindSQLite3 在前缀路径下找 include/sqlite3.h 与 lib/，所以 find_package 不能带 CONFIG）。
#      sqlite3 的静态库输出名是 libsqlite3.lib / libsqlite3_static.a，不在 FindSQLite3 的
#      find_library(NAMES sqlite3 sqlite) 候选里，因此默认命中动态库（导入库 sqlite3.lib /
#      libsqlite3.dll.a / libsqlite3.so / libsqlite3.dylib）；要静态链接用本脚本导出的
#      ThirdPartyBuild::sqlite3_static。
#
# 可覆盖的输入变量：
#   THIRD_PARTY_BUILD_ROOT      包根目录（默认由本文件位置推断）
#   THIRD_PARTY_BUILD_PRESET    强制指定预设名（多预设目录下默认按编译器/构建类型推断）
#
# 输出变量：
#   ThirdPartyBuild_VERSION            third_party_build 的版本号（生成时从 CMakeLists.txt 的 THIRD_PARTY_BUILD_VERSION 填入）
#   THIRD_PARTY_BUILD_VERSION           同上（兼容写法）
#   THIRD_PARTY_BUILD_ROOT              选中的预设目录（多预设时已拼上预设名）
#   THIRD_PARTY_BUILD_PRESET            选中的预设名
#   THIRD_PARTY_BUILD_AVAILABLE_PACKAGES 该预设目录下实际存在的包：cjson / googletest / sqlite3

include_guard(GLOBAL)

## 版本号（生成时替换，勿手改）##
# 唯一源是 CMakeLists.txt 的 set(THIRD_PARTY_BUILD_VERSION "x.y.z")。
# script/refresh_config_file.sh 与 script/package.sh 在生成/打包时把占位符替换成实际值；
# 直接用源码目录里的这份 include 时占位符未替换，版本退回 "unknown"。
set(ThirdPartyBuild_VERSION "@THIRD_PARTY_BUILD_VERSION@")
if (ThirdPartyBuild_VERSION MATCHES "^@")
    set(ThirdPartyBuild_VERSION "unknown")
endif()
set(THIRD_PARTY_BUILD_VERSION "${ThirdPartyBuild_VERSION}")

########## 包清单 ##########
# 一个预设目录里可能出现的包，同时也是路由顺序。新增三方库时改这里
# （另外两处：CMakeLists.txt 的 THIRD_PARTY_BUILD_EXTERNAL_PROJECTS、
# cmake/external_project/<repo>.cmake）。
set(_third_party_build_package_names cjson googletest sqlite3)
string(REPLACE ";" "/" _third_party_build_package_names_display "${_third_party_build_package_names}")

# 该目录下是否存在任一已发布包。
function(_third_party_build_has_any_package root out_var)
    set(_found FALSE)
    foreach(_pkg IN LISTS _third_party_build_package_names)
        # 不用 break()：cmake_minimum_required 是 3.14，break() 3.17 才进语言。
        if (NOT _found AND EXISTS "${root}/${_pkg}")
            set(_found TRUE)
        endif()
    endforeach()
    set(${out_var} ${_found} PARENT_SCOPE)
endfunction()

########## 预设推断 ##########
# 按消费方的编译器/生成器猜预设族（与 CMakePresets.json 的命名保持一致）。
function(_third_party_build_preset_family out_var)
    if (WIN32)
        if (CMAKE_CXX_COMPILER_ID STREQUAL "MSVC")
            if (CMAKE_SIZEOF_VOID_P EQUAL 4)
                set(_family "msvc_x86")
            else()
                set(_family "msvc_x64")
            endif()
        elseif (MSVC)
            # clang-cl：MSVC 变量为真，但编译器 ID 是 Clang
            set(_family "win_clang_cl")
        elseif (CMAKE_CXX_COMPILER_ID MATCHES "Clang")
            if (CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC")
                set(_family "win_clang_msvc")
            else()
                set(_family "win_clang_mingw")
            endif()
        else()
            set(_family "win_mingw")
        endif()
    elseif (APPLE)
        set(_family "darwin_clang")
    elseif (CMAKE_CXX_COMPILER_ID MATCHES "Clang")
        set(_family "linux_clang")
    else()
        set(_family "linux_gnu")
    endif()
    set(${out_var} "${_family}" PARENT_SCOPE)
endfunction()

# 构建类型后缀：Debug→_debug，其余（Release/RelWithDebInfo/MinSizeRel/未知）→_release。
function(_third_party_build_preset_kind out_var)
    set(_type "${CMAKE_BUILD_TYPE}")
    if (NOT _type AND CMAKE_CONFIGURATION_TYPES)
        list(GET CMAKE_CONFIGURATION_TYPES 0 _type)
    endif()
    string(TOLOWER "${_type}" _type_lower)
    if (_type_lower MATCHES "debug")
        set(${out_var} "_debug" PARENT_SCOPE)
    else()
        set(${out_var} "_release" PARENT_SCOPE)
    endif()
endfunction()

# 该编译器族的 debug/release 产物是否 ABI 不兼容（不能互相顶替）。
#   MSVC ABI（cl.exe / clang-cl / clang+MSVC）：Debug 用 /MDd + _ITERATOR_DEBUG_LEVEL=2，
#   Release 用 /MD，混用时 MSVC 链接器直接报 LNK2038，因此必须用与构建类型一致的包；
#   MinGW / Linux / macOS：Debug 只多 -g（libstdc++ 运行时相同），ABI 不分叉，可以退让。
function(_third_party_build_preset_msvc_abi family out_var)
    set(_msvc_abi FALSE)
    if (family MATCHES "^msvc_"
            OR family STREQUAL "win_clang_cl"
            OR family STREQUAL "win_clang_msvc")
        set(_msvc_abi TRUE)
    endif()
    set(${out_var} ${_msvc_abi} PARENT_SCOPE)
endfunction()

########## 定位包根目录 ##########

if (THIRD_PARTY_BUILD_ROOT)
    get_filename_component(THIRD_PARTY_BUILD_ROOT "${THIRD_PARTY_BUILD_ROOT}" ABSOLUTE)
elseif (CMAKE_THIRD_PARTY_PATH)
    get_filename_component(THIRD_PARTY_BUILD_ROOT "${CMAKE_THIRD_PARTY_PATH}" ABSOLUTE)
else()
    get_filename_component(THIRD_PARTY_BUILD_ROOT "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
endif()

# 单预设目录（.../<preset>）：目录名就是预设名。
get_filename_component(_third_party_build_root_name "${THIRD_PARTY_BUILD_ROOT}" NAME)
if (NOT THIRD_PARTY_BUILD_PRESET AND _third_party_build_root_name MATCHES "_debug$|_release$")
    set(THIRD_PARTY_BUILD_PRESET "${_third_party_build_root_name}")
endif()

# 多预设父目录（.../third_party 或 release/）：本级没有包，子目录才是一个预设。
# 认预设子目录的判据是「目录名像预设 + 里面有任一已发布包（cjson/ googletest/ sqlite3/）」
# ——不要求有 cmake/，因为接入脚本只在父目录放一份，预设目录里没有 cmake/。
set(_third_party_build_preset_candidates "")
_third_party_build_has_any_package("${THIRD_PARTY_BUILD_ROOT}" _third_party_build_root_has_package)
if (NOT _third_party_build_root_has_package)
    file(GLOB _third_party_build_subdirs LIST_DIRECTORIES true "${THIRD_PARTY_BUILD_ROOT}/*")
    foreach(_third_party_build_subdir IN LISTS _third_party_build_subdirs)
        if (NOT IS_DIRECTORY "${_third_party_build_subdir}")
            continue()
        endif()
        get_filename_component(_third_party_build_subdir_name "${_third_party_build_subdir}" NAME)
        if (_third_party_build_subdir_name MATCHES "_debug$|_release$")
            _third_party_build_has_any_package("${_third_party_build_subdir}" _third_party_build_subdir_has_package)
            if (_third_party_build_subdir_has_package)
                list(APPEND _third_party_build_preset_candidates "${_third_party_build_subdir_name}")
            endif()
        endif()
    endforeach()
    list(REMOVE_DUPLICATES _third_party_build_preset_candidates)
endif()

if (_third_party_build_preset_candidates)
    set(_third_party_build_selected "")

    if (THIRD_PARTY_BUILD_PRESET)
        if (THIRD_PARTY_BUILD_PRESET IN_LIST _third_party_build_preset_candidates)
            set(_third_party_build_selected "${THIRD_PARTY_BUILD_PRESET}")
        else()
            message(FATAL_ERROR
                "ThirdPartyBuild: THIRD_PARTY_BUILD_PRESET=[${THIRD_PARTY_BUILD_PRESET}] not found under [${THIRD_PARTY_BUILD_ROOT}]. "
                "Available presets: ${_third_party_build_preset_candidates}")
        endif()
    else()
        # 只看消费方的编译器与构建类型，不读 CMAKE_PRESET：
        # 消费方的 CMAKE_PRESET 未必等于 third_party_build 的预设名，也可能与实际构建类型矛盾
        # （例如 -DCMAKE_PRESET=xxx_release 配 Debug），拿它选包会绕过 MSVC ABI 护栏。
        _third_party_build_preset_family(_third_party_build_family)
        _third_party_build_preset_kind(_third_party_build_kind)
        _third_party_build_preset_msvc_abi("${_third_party_build_family}" _third_party_build_family_msvc_abi)
        set(_third_party_build_wanted "${_third_party_build_family}${_third_party_build_kind}")

        if (_third_party_build_wanted IN_LIST _third_party_build_preset_candidates)
            set(_third_party_build_selected "${_third_party_build_wanted}")
        elseif (_third_party_build_family_msvc_abi)
            # MSVC ABI 的 Debug/Release 包不能互用，不允许跨构建类型退让。
            message(FATAL_ERROR
                "ThirdPartyBuild: ${_third_party_build_family} uses the MSVC ABI, Debug(/MDd) and Release(/MD) "
                "packages are not interchangeable. Need [${_third_party_build_wanted}], but "
                "[${THIRD_PARTY_BUILD_ROOT}] only has: ${_third_party_build_preset_candidates}.\n"
                "Build it first (cmake --preset ${_third_party_build_wanted}) or set "
                "THIRD_PARTY_BUILD_PRESET=<preset> explicitly and accept the mixing risk.")
        else()
            # 非 MSVC ABI：同族任意 → 同构建类型任意 → 唯一候选
            foreach(_third_party_build_candidate IN LISTS _third_party_build_preset_candidates)
                if (_third_party_build_candidate MATCHES "^${_third_party_build_family}_")
                    set(_third_party_build_selected "${_third_party_build_candidate}")
                    break()
                endif()
            endforeach()
            if (NOT _third_party_build_selected)
                foreach(_third_party_build_candidate IN LISTS _third_party_build_preset_candidates)
                    if (_third_party_build_candidate MATCHES "${_third_party_build_kind}$")
                        set(_third_party_build_selected "${_third_party_build_candidate}")
                        break()
                    endif()
                endforeach()
            endif()
            if (NOT _third_party_build_selected)
                list(LENGTH _third_party_build_preset_candidates _third_party_build_candidate_count)
                if (_third_party_build_candidate_count EQUAL 1)
                    set(_third_party_build_selected "${_third_party_build_preset_candidates}")
                endif()
            endif()
        endif()
    endif()

    if (NOT _third_party_build_selected)
        message(FATAL_ERROR
            "ThirdPartyBuild: cannot select a preset under [${THIRD_PARTY_BUILD_ROOT}] "
            "(detected ${_third_party_build_family}${_third_party_build_kind}). "
            "Available presets: ${_third_party_build_preset_candidates}. "
            "Set THIRD_PARTY_BUILD_PRESET=<preset> to choose explicitly.")
    endif()

    set(THIRD_PARTY_BUILD_PRESET "${_third_party_build_selected}")
    set(THIRD_PARTY_BUILD_ROOT "${THIRD_PARTY_BUILD_ROOT}/${THIRD_PARTY_BUILD_PRESET}")
endif()

_third_party_build_has_any_package("${THIRD_PARTY_BUILD_ROOT}" _third_party_build_selected_has_package)
if (NOT _third_party_build_selected_has_package)
    set(_third_party_build_hint "")
    if (NOT _third_party_build_preset_candidates)
        # 用 string(CONCAT) 拼接：set(var "a" "b") 会生成列表，打印时多带一个分号。
        string(CONCAT _third_party_build_hint
            " It also has no <preset> subdirectory (name ending in _debug/_release): "
            "build or unpack third_party_build there first, or point THIRD_PARTY_BUILD_ROOT at an existing preset directory.")
    endif()
    message(FATAL_ERROR
        "ThirdPartyBuild: [${THIRD_PARTY_BUILD_ROOT}] has no ${_third_party_build_package_names_display} package directory. "
        "Point THIRD_PARTY_BUILD_ROOT at the multi-preset parent (e.g. third_party), a preset directory, "
        "or an unpacked package root.${_third_party_build_hint}")
endif()

########## 路由：把包的 CMake 包配置位置交给消费方 ##########

# 兼容仍读这个变量名的旧消费方（选中的预设目录，而不是多预设父目录）。
set(CMAKE_THIRD_PARTY_PATH "${THIRD_PARTY_BUILD_ROOT}")

set(THIRD_PARTY_BUILD_AVAILABLE_PACKAGES "")
set(_third_party_build_prefix_paths "")

# 各包目录加进 CMAKE_PREFIX_PATH，之后消费方用标准 find_package 即可：
#   - googletest 自带可重定位的 GTestConfig.cmake → find_package(GTest CONFIG)；
#   - cJSON 的导出文件在构建阶段被改写成可重定位（见 cjson_relocatable.cmake）→ find_package(cJSON CONFIG)；
#   - sqlite3 上游不发 CMake 包配置，只能靠 CMake 自带的 MODULE 模式 FindSQLite3 在前缀路径下
#     找 include/sqlite3.h 与 lib/，所以 find_package(SQLite3) 不要加 CONFIG。
foreach(_third_party_build_pkg IN LISTS _third_party_build_package_names)
    if (EXISTS "${THIRD_PARTY_BUILD_ROOT}/${_third_party_build_pkg}")
        list(APPEND THIRD_PARTY_BUILD_AVAILABLE_PACKAGES ${_third_party_build_pkg})
        list(APPEND _third_party_build_prefix_paths "${THIRD_PARTY_BUILD_ROOT}/${_third_party_build_pkg}")
    endif()
endforeach()

if (_third_party_build_prefix_paths)
    list(APPEND CMAKE_PREFIX_PATH ${_third_party_build_prefix_paths})
    list(REMOVE_DUPLICATES CMAKE_PREFIX_PATH)
endif()

# sqlite3 的静态库不在 FindSQLite3 的按名搜索范围内（默认命中动态库），这里单独导出成
# imported target，供需要静态链接的消费方使用：
#   target_link_libraries(app PRIVATE ThirdPartyBuild::sqlite3_static)
set(THIRD_PARTY_BUILD_SQLITE3_STATIC_LIBRARY "")
if (EXISTS "${THIRD_PARTY_BUILD_ROOT}/sqlite3")
    foreach(_third_party_build_candidate
            "${THIRD_PARTY_BUILD_ROOT}/sqlite3/lib/libsqlite3.lib"
            "${THIRD_PARTY_BUILD_ROOT}/sqlite3/lib/libsqlite3_static.a")
        if (EXISTS "${_third_party_build_candidate}")
            set(THIRD_PARTY_BUILD_SQLITE3_STATIC_LIBRARY "${_third_party_build_candidate}")
        endif()
    endforeach()
endif()

if (THIRD_PARTY_BUILD_SQLITE3_STATIC_LIBRARY AND NOT TARGET ThirdPartyBuild::sqlite3_static)
    add_library(ThirdPartyBuild::sqlite3_static UNKNOWN IMPORTED)
    set_target_properties(ThirdPartyBuild::sqlite3_static PROPERTIES
        IMPORTED_LOCATION "${THIRD_PARTY_BUILD_SQLITE3_STATIC_LIBRARY}"
        INTERFACE_INCLUDE_DIRECTORIES "${THIRD_PARTY_BUILD_ROOT}/sqlite3/include")
    # 静态链接时 Linux/macOS 需要 dl 与 pthread；Windows 没有额外依赖。
    if (UNIX)
        find_package(Threads QUIET)
        if (TARGET Threads::Threads)
            set_property(TARGET ThirdPartyBuild::sqlite3_static APPEND PROPERTY
                INTERFACE_LINK_LIBRARIES Threads::Threads)
        endif()
        if (CMAKE_DL_LIBS)
            set_property(TARGET ThirdPartyBuild::sqlite3_static APPEND PROPERTY
                INTERFACE_LINK_LIBRARIES ${CMAKE_DL_LIBS})
        endif()
    endif()
endif()

message(STATUS "ThirdPartyBuild: ${THIRD_PARTY_BUILD_ROOT}")

########## 运行时库部署（dll / .so / .dylib）##########
#
# cjson 只产出动态库（cjson.dll / libcjson.so / libcjson.dylib），sqlite3 也同时产出动态库，
# 消费方若链的是动态库，运行时就必须能在 exe 旁边（Windows）或 rpath 上（Linux/macOS）找到它们。
# 下面这组函数把"哪些文件要部署"集中到接入脚本里，消费方不必自己拼 <preset>/<pkg>/bin 路径：
#
#   third_party_build_deploy_runtime_libraries(<target> [<pkg>...])    构建后拷贝（Windows 推荐）
#   third_party_build_install_runtime_libraries(<destination> [<pkg>...]) 安装时拷贝
#
# 不带 <pkg> 时部署当前预设下全部包；只想拷自己链的那些时显式点名，
# 例如 third_party_build_deploy_runtime_libraries(app cjson)。
# 只按后缀收集运行时产物（Windows 是 *.dll），不会把同目录的 sqlite3.exe（命令行）或
# sqlite3.lib / *.a（静态库、导入库）带进去。

# 收集运行时库文件列表，写进 out_var。可选参数包名限定范围。
function(third_party_build_runtime_libraries out_var)
    set(_packages "${_third_party_build_package_names}")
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
