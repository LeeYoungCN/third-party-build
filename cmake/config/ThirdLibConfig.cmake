# ThirdLibConfig.cmake —— 消费方一键接入脚本（只做"路由"）
#
# 只有一份，放在多预设父目录（release/cmake/ 或 third_party/cmake/），打包时也会打进压缩包顶层。
# 它只做一件事：**根据消费方自己的编译器与构建类型，选出对应的预设目录，并把该目录下各包的
# CMake 包配置位置加进 CMAKE_PREFIX_PATH**。消费方因此不需要 CMAKE_PRESET，也不需要拼
# `third_party/<preset>/<name>/include` 之类的路径。
#
#   # 指到放多个预设的目录（也可以直接指某个预设目录 / 解压后的包根目录）
#   set(THIRD_LIB_ROOT "${PROJECT_SOURCE_DIR}/third_party")
#   include("${THIRD_LIB_ROOT}/cmake/ThirdLibConfig.cmake")
#
#   find_package(GTest CONFIG REQUIRED)        # → GTest::gtest / GTest::gtest_main
#   find_package(cJSON CONFIG REQUIRED)        # → cjson
#   target_link_libraries(test PRIVATE GTest::gtest GTest::gtest_main)
#   target_link_libraries(app  PRIVATE cjson)
#
# 路由规则：
#   1. 定位包根目录：THIRD_LIB_ROOT → CMAKE_THIRD_PARTY_PATH → 本文件位置的上一级；
#   2. 根目录是多预设父目录（<root>/<preset>/，预设目录名以 _debug/_release 结尾）时，
#      按消费方的编译器与构建类型挑预设：
#      MSVC→msvc_x64_*、clang-cl→win_clang_cl_*、Clang+MSVC ABI→win_clang_msvc_*、
#      MinGW→win_mingw_*、Linux GNU→linux_gnu_*、Linux Clang→linux_clang_*、macOS→darwin_clang_*；
#      构建类型不匹配时：
#        - MSVC ABI（msvc_* / win_clang_cl_* / win_clang_msvc_*）不允许退让（/MDd 与 /MD 不兼容）；
#        - MinGW / Linux / macOS 的 Debug 与 Release ABI 相同（Debug 只多 -g），可以退让；
#   3. 把 <root>/googletest 与 <root>/cjson 加进 CMAKE_PREFIX_PATH，之后消费方用标准
#      find_package 即可（cJSON 的导出文件在构建阶段已被改写成可重定位，见
#      cmake/external_project/cjson_relocatable.cmake）。
#
# 可覆盖的输入变量：
#   THIRD_LIB_ROOT      包根目录（默认由本文件位置推断）
#   THIRD_LIB_PRESET    强制指定预设名（多预设目录下默认按编译器/构建类型推断）
#
# 输出变量：
#   ThirdLib_VERSION            third_lib 的版本号（生成时从 CMakeLists.txt 的 THIRD_LIB_VERSION 填入）
#   THIRD_LIB_VERSION           同上（兼容写法）
#   THIRD_LIB_ROOT              选中的预设目录（多预设时已拼上预设名）
#   THIRD_LIB_PRESET            选中的预设名
#   THIRD_LIB_AVAILABLE_PACKAGES 该预设目录下实际存在的包：cjson / googletest

include_guard(GLOBAL)

## 版本号（生成时替换，勿手改）##
# 唯一源是 CMakeLists.txt 的 set(THIRD_LIB_VERSION "x.y.z")。
# script/refresh_config_file.sh 与 script/package.sh 在生成/打包时把占位符替换成实际值；
# 直接用源码目录里的这份 include 时占位符未替换，版本退回 "unknown"。
set(ThirdLib_VERSION "@THIRD_LIB_VERSION@")
if (ThirdLib_VERSION MATCHES "^@")
    set(ThirdLib_VERSION "unknown")
endif()
set(THIRD_LIB_VERSION "${ThirdLib_VERSION}")

########## 预设推断 ##########
# 按消费方的编译器/生成器猜预设族（与 CMakePresets.json 的命名保持一致）。
function(_third_lib_preset_family out_var)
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
function(_third_lib_preset_kind out_var)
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
function(_third_lib_preset_msvc_abi family out_var)
    set(_msvc_abi FALSE)
    if (family MATCHES "^msvc_"
            OR family STREQUAL "win_clang_cl"
            OR family STREQUAL "win_clang_msvc")
        set(_msvc_abi TRUE)
    endif()
    set(${out_var} ${_msvc_abi} PARENT_SCOPE)
endfunction()

########## 定位包根目录 ##########

if (THIRD_LIB_ROOT)
    get_filename_component(THIRD_LIB_ROOT "${THIRD_LIB_ROOT}" ABSOLUTE)
elseif (CMAKE_THIRD_PARTY_PATH)
    get_filename_component(THIRD_LIB_ROOT "${CMAKE_THIRD_PARTY_PATH}" ABSOLUTE)
else()
    get_filename_component(THIRD_LIB_ROOT "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
endif()

# 单预设目录（.../<preset>）：目录名就是预设名。
get_filename_component(_third_lib_root_name "${THIRD_LIB_ROOT}" NAME)
if (NOT THIRD_LIB_PRESET AND _third_lib_root_name MATCHES "_debug$|_release$")
    set(THIRD_LIB_PRESET "${_third_lib_root_name}")
endif()

# 多预设父目录（.../third_party 或 release/）：本级没有包，子目录才是一个预设。
# 认预设子目录的判据是「目录名像预设 + 里面有 cjson/ 或 googletest/」——不要求有 cmake/，
# 因为接入脚本只在父目录放一份，预设目录里没有 cmake/。
set(_third_lib_preset_candidates "")
if (NOT EXISTS "${THIRD_LIB_ROOT}/cjson" AND NOT EXISTS "${THIRD_LIB_ROOT}/googletest")
    file(GLOB _third_lib_subdirs LIST_DIRECTORIES true "${THIRD_LIB_ROOT}/*")
    foreach(_third_lib_subdir IN LISTS _third_lib_subdirs)
        if (NOT IS_DIRECTORY "${_third_lib_subdir}")
            continue()
        endif()
        get_filename_component(_third_lib_subdir_name "${_third_lib_subdir}" NAME)
        if (_third_lib_subdir_name MATCHES "_debug$|_release$"
            AND (EXISTS "${_third_lib_subdir}/cjson"
                 OR EXISTS "${_third_lib_subdir}/googletest"))
            list(APPEND _third_lib_preset_candidates "${_third_lib_subdir_name}")
        endif()
    endforeach()
    list(REMOVE_DUPLICATES _third_lib_preset_candidates)
endif()

if (_third_lib_preset_candidates)
    set(_third_lib_selected "")

    if (THIRD_LIB_PRESET)
        if (THIRD_LIB_PRESET IN_LIST _third_lib_preset_candidates)
            set(_third_lib_selected "${THIRD_LIB_PRESET}")
        else()
            message(FATAL_ERROR
                "third_lib: THIRD_LIB_PRESET=[${THIRD_LIB_PRESET}] not found under [${THIRD_LIB_ROOT}]. "
                "Available presets: ${_third_lib_preset_candidates}")
        endif()
    else()
        # 只看消费方的编译器与构建类型，不读 CMAKE_PRESET：
        # 消费方的 CMAKE_PRESET 未必等于 third_lib 的预设名，也可能与实际构建类型矛盾
        # （例如 -DCMAKE_PRESET=xxx_release 配 Debug），拿它选包会绕过 MSVC ABI 护栏。
        _third_lib_preset_family(_third_lib_family)
        _third_lib_preset_kind(_third_lib_kind)
        _third_lib_preset_msvc_abi("${_third_lib_family}" _third_lib_family_msvc_abi)
        set(_third_lib_wanted "${_third_lib_family}${_third_lib_kind}")

        if (_third_lib_wanted IN_LIST _third_lib_preset_candidates)
            set(_third_lib_selected "${_third_lib_wanted}")
        elseif (_third_lib_family_msvc_abi)
            # MSVC ABI 的 Debug/Release 包不能互用，不允许跨构建类型退让。
            message(FATAL_ERROR
                "third_lib: ${_third_lib_family} uses the MSVC ABI, Debug(/MDd) and Release(/MD) "
                "packages are not interchangeable. Need [${_third_lib_wanted}], but "
                "[${THIRD_LIB_ROOT}] only has: ${_third_lib_preset_candidates}.\n"
                "Build it first (cmake --preset ${_third_lib_wanted}) or set "
                "THIRD_LIB_PRESET=<preset> explicitly and accept the mixing risk.")
        else()
            # 非 MSVC ABI：同族任意 → 同构建类型任意 → 唯一候选
            foreach(_third_lib_candidate IN LISTS _third_lib_preset_candidates)
                if (_third_lib_candidate MATCHES "^${_third_lib_family}_")
                    set(_third_lib_selected "${_third_lib_candidate}")
                    break()
                endif()
            endforeach()
            if (NOT _third_lib_selected)
                foreach(_third_lib_candidate IN LISTS _third_lib_preset_candidates)
                    if (_third_lib_candidate MATCHES "${_third_lib_kind}$")
                        set(_third_lib_selected "${_third_lib_candidate}")
                        break()
                    endif()
                endforeach()
            endif()
            if (NOT _third_lib_selected)
                list(LENGTH _third_lib_preset_candidates _third_lib_candidate_count)
                if (_third_lib_candidate_count EQUAL 1)
                    set(_third_lib_selected "${_third_lib_preset_candidates}")
                endif()
            endif()
        endif()
    endif()

    if (NOT _third_lib_selected)
        message(FATAL_ERROR
            "third_lib: cannot select a preset under [${THIRD_LIB_ROOT}] "
            "(detected ${_third_lib_family}${_third_lib_kind}). "
            "Available presets: ${_third_lib_preset_candidates}. "
            "Set THIRD_LIB_PRESET=<preset> to choose explicitly.")
    endif()

    set(THIRD_LIB_PRESET "${_third_lib_selected}")
    set(THIRD_LIB_ROOT "${THIRD_LIB_ROOT}/${THIRD_LIB_PRESET}")
endif()

if (NOT EXISTS "${THIRD_LIB_ROOT}/googletest"
    AND NOT EXISTS "${THIRD_LIB_ROOT}/cjson")
    set(_third_lib_hint "")
    if (NOT _third_lib_preset_candidates)
        # 用 string(CONCAT) 拼接：set(var "a" "b") 会生成列表，打印时多带一个分号。
        string(CONCAT _third_lib_hint
            " It also has no <preset> subdirectory (name ending in _debug/_release): "
            "build or unpack third_lib there first, or point THIRD_LIB_ROOT at an existing preset directory.")
    endif()
    message(FATAL_ERROR
        "third_lib: [${THIRD_LIB_ROOT}] has no googletest/ or cjson/ package directory. "
        "Point THIRD_LIB_ROOT at the multi-preset parent (e.g. third_party), a preset directory, "
        "or an unpacked package root.${_third_lib_hint}")
endif()

########## 路由：把包的 CMake 包配置位置交给消费方 ##########

# 兼容仍读这个变量名的旧消费方（选中的预设目录，而不是多预设父目录）。
set(CMAKE_THIRD_PARTY_PATH "${THIRD_LIB_ROOT}")

set(THIRD_LIB_AVAILABLE_PACKAGES "")
set(_third_lib_prefix_paths "")

# googletest 自带可重定位的 GTestConfig.cmake，直接把包目录交给 find_package(GTest CONFIG)。
if (EXISTS "${THIRD_LIB_ROOT}/googletest")
    list(APPEND THIRD_LIB_AVAILABLE_PACKAGES googletest)
    list(APPEND _third_lib_prefix_paths "${THIRD_LIB_ROOT}/googletest")
endif()

# cJSON 的导出文件在构建阶段就被改写成可重定位（见 cjson_relocatable.cmake），这里只需加前缀路径。
if (EXISTS "${THIRD_LIB_ROOT}/cjson")
    list(APPEND THIRD_LIB_AVAILABLE_PACKAGES cjson)
    list(APPEND _third_lib_prefix_paths "${THIRD_LIB_ROOT}/cjson")
endif()

if (_third_lib_prefix_paths)
    list(APPEND CMAKE_PREFIX_PATH ${_third_lib_prefix_paths})
    list(REMOVE_DUPLICATES CMAKE_PREFIX_PATH)
endif()

message(STATUS "third_lib: ${THIRD_LIB_ROOT}")
