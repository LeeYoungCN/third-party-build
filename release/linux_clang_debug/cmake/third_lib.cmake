# third_lib.cmake —— 消费方一键接入脚本
#
# 随 release/<preset>/cmake/ 与 release/cmake/ 一起发布（也打进 GitHub Release 压缩包）。
# 消费方**不需要** CMAKE_PRESET，也不需要拼 `third_party/<preset>/<name>/include` 之类的路径：
#
#   # 指到放多个预设的目录（也可以直接指某个预设目录 / 解压后的包根目录）
#   set(THIRD_LIB_ROOT "${PROJECT_SOURCE_DIR}/third_party")
#   include("${THIRD_LIB_ROOT}/cmake/third_lib.cmake")
#
#   third_lib_add_packages()                  # 自动加载全部包
#   # 或按需加载
#   third_lib_add_package(cjson)
#   third_lib_add_package(utils)
#   third_lib_add_package(googletest)
#
#   target_link_libraries(app PRIVATE third_lib::cjson third_lib::utils_static)
#   target_link_libraries(test PRIVATE GTest::gtest GTest::gtest_main)
#
# 脚本做的事：
#   1. 定位包根目录：THIRD_LIB_ROOT → CMAKE_THIRD_PARTY_PATH → 本文件位置的上一级；
#   2. 如果根目录下是"多预设"（<root>/<preset>/cmake/），按消费方**自己的**编译器/构建类型
#      自动选择预设（MSVC→msvc_x64_*、clang-cl→win_clang_cl_*、MinGW→win_mingw_*、
#      Linux GNU→linux_gnu_*…），无需消费方定义 CMAKE_PRESET；
#   3. 设置 legacy 变量（CJSON_PATH/CJSON_INC_PATH/... 、GTEST_* 、UTILS_*），
#      与旧的 <name>.cmake 片段保持兼容；
#   4. 建立 imported target：third_lib::cjson、third_lib::utils_static / utils_shared /
#      utils（prefer shared），googletest 走原生 find_package(GTest)，失败时兜底建 GTest::gtest。
#
# 可覆盖的输入变量：
#   THIRD_LIB_ROOT      包根目录（默认由本文件位置推断）
#   THIRD_LIB_PRESET    强制指定预设名（多预设目录下默认自动推断）
#   THIRD_LIB_AUTOLOAD  ON 时 include 即加载全部包（默认 OFF，按需 add_package）

include_guard(GLOBAL)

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

# 多预设父目录（.../third_party 或 release/）：本级没有包，但子目录里有 <preset>/cmake/。
set(_third_lib_preset_candidates "")
if (NOT EXISTS "${THIRD_LIB_ROOT}/cjson" AND NOT EXISTS "${THIRD_LIB_ROOT}/googletest")
    file(GLOB _third_lib_subdirs LIST_DIRECTORIES true "${THIRD_LIB_ROOT}/*")
    foreach(_third_lib_subdir IN LISTS _third_lib_subdirs)
        if (NOT IS_DIRECTORY "${_third_lib_subdir}")
            continue()
        endif()
        get_filename_component(_third_lib_subdir_name "${_third_lib_subdir}" NAME)
        if (_third_lib_subdir_name MATCHES "_debug$|_release$"
            AND EXISTS "${_third_lib_subdir}/cmake")
            list(APPEND _third_lib_preset_candidates "${_third_lib_subdir_name}")
        endif()
    endforeach()
    list(REMOVE_DUPLICATES _third_lib_preset_candidates)
endif()

if (_third_lib_preset_candidates)
    set(_third_lib_selected "")
    set(_third_lib_reason "")

    if (THIRD_LIB_PRESET)
        if (THIRD_LIB_PRESET IN_LIST _third_lib_preset_candidates)
            set(_third_lib_selected "${THIRD_LIB_PRESET}")
            set(_third_lib_reason "THIRD_LIB_PRESET 指定")
        else()
            message(FATAL_ERROR
                "third_lib: THIRD_LIB_PRESET=[${THIRD_LIB_PRESET}] 不在 [${THIRD_LIB_ROOT}] 下。"
                "可用预设：${_third_lib_preset_candidates}")
        endif()
    else()
        # 消费方自己已经有 CMAKE_PRESET（例如 origin 的 preset_info.cmake）时优先沿用，只读不改。
        set(_third_lib_consumer_preset "")
        if (CMAKE_PRESET)
            if (CMAKE_PRESET IN_LIST _third_lib_preset_candidates)
                set(_third_lib_consumer_preset "${CMAKE_PRESET}")
            endif()
        endif()

        if (_third_lib_consumer_preset)
            set(_third_lib_selected "${_third_lib_consumer_preset}")
            set(_third_lib_reason "沿用消费方 CMAKE_PRESET")
        else()
        _third_lib_preset_family(_third_lib_family)
        _third_lib_preset_kind(_third_lib_kind)
        set(_third_lib_wanted "${_third_lib_family}${_third_lib_kind}")

        if (_third_lib_wanted IN_LIST _third_lib_preset_candidates)
            set(_third_lib_selected "${_third_lib_wanted}")
        else()
            # 退让顺序：同族同构建类型 → 同族任意 → 同构建类型任意 → 唯一候选
            foreach(_third_lib_candidate IN LISTS _third_lib_preset_candidates)
                if (_third_lib_candidate MATCHES "^${_third_lib_family}(_debug|_release)$")
                    string(REGEX REPLACE ".*(_debug|_release)$" "\\1" _third_lib_candidate_kind "${_third_lib_candidate}")
                    if (_third_lib_candidate_kind STREQUAL _third_lib_kind)
                        set(_third_lib_selected "${_third_lib_candidate}")
                        break()
                    endif()
                endif()
            endforeach()
            if (NOT _third_lib_selected)
                foreach(_third_lib_candidate IN LISTS _third_lib_preset_candidates)
                    if (_third_lib_candidate MATCHES "^${_third_lib_family}_")
                        set(_third_lib_selected "${_third_lib_candidate}")
                        break()
                    endif()
                endforeach()
            endif()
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

            if (_third_lib_selected)
                set(_third_lib_reason "按编译器/构建类型推断 ${_third_lib_wanted}")
            endif()
        endif()
    endif()

    if (NOT _third_lib_selected)
        message(FATAL_ERROR
            "third_lib: 无法在 [${THIRD_LIB_ROOT}] 下自动选择预设"
            "（识别为 ${_third_lib_family} + ${_third_lib_kind}）。"
            "可用预设：${_third_lib_preset_candidates}；"
            "可显式指定：set(THIRD_LIB_PRESET <preset>)")
    endif()

    set(THIRD_LIB_PRESET "${_third_lib_selected}")
    set(THIRD_LIB_ROOT "${THIRD_LIB_ROOT}/${THIRD_LIB_PRESET}")
    message(STATUS "third_lib: 选择预设 ${THIRD_LIB_PRESET}（${_third_lib_reason}）-> ${THIRD_LIB_ROOT}")
endif()

# 兼容旧 shim 会读的变量名（后面的 legacy 变量也基于它）。
set(CMAKE_THIRD_PARTY_PATH "${THIRD_LIB_ROOT}")

if (NOT EXISTS "${THIRD_LIB_ROOT}/cmake")
    set(_third_lib_hint "")
    if (NOT _third_lib_preset_candidates)
        set(_third_lib_hint
            " 目录下也没有 <preset>/cmake/ 子目录：请先把 third_lib 构建/解压到该位置，"
            "或让 THIRD_LIB_ROOT 指向已有的预设目录。")
    endif()
    message(FATAL_ERROR
        "third_lib: [${THIRD_LIB_ROOT}] 不是有效的包目录（缺少 cmake/ 子目录）。"
        "请把 THIRD_LIB_ROOT 指向多预设父目录（如 third_party），或某个预设目录 / 解压后的包根目录。"
        "${_third_lib_hint}")
endif()

########## 可用包与 legacy 变量 ##########

set(THIRD_LIB_AVAILABLE_PACKAGES "")
foreach(_third_lib_pkg cjson googletest utils)
    if (EXISTS "${THIRD_LIB_ROOT}/${_third_lib_pkg}")
        list(APPEND THIRD_LIB_AVAILABLE_PACKAGES "${_third_lib_pkg}")
    endif()
endforeach()
unset(_third_lib_pkg)

if (EXISTS "${THIRD_LIB_ROOT}/cjson")
    set(CJSON_PATH "${THIRD_LIB_ROOT}/cjson")
    set(CJSON_INC_PATH "${CJSON_PATH}/include")
    set(CJSON_LIB_PATH "${CJSON_PATH}/lib")
endif()

if (EXISTS "${THIRD_LIB_ROOT}/googletest")
    set(GTEST_PATH "${THIRD_LIB_ROOT}/googletest")
    set(GTEST_INC_PATH "${GTEST_PATH}/include")
    set(GTEST_LIB_PATH "${GTEST_PATH}/lib")
    set(GTEST_LIB_NAME gtest)
endif()

if (EXISTS "${THIRD_LIB_ROOT}/utils")
    set(UTILS_PATH "${THIRD_LIB_ROOT}/utils")
    set(UTILS_INC_PATH "${UTILS_PATH}/include")
    set(UTILS_LIB_PATH "${UTILS_PATH}/lib")
    set(UTILS_STATIC_LIB_NAME utils_static)
    set(UTILS_SHARED_LIB_NAME utils_shared)
endif()

message(STATUS "third_lib: root=${THIRD_LIB_ROOT} preset=${THIRD_LIB_PRESET} packages=${THIRD_LIB_AVAILABLE_PACKAGES}")

########## 内部工具 ##########

# 在 <pkg>/lib、<pkg>/bin 下找库文件（不落到系统路径）。
function(_third_lib_find_library out_var pkg_dir lib_name)
    find_library(_third_lib_lib
        NAMES "${lib_name}" "lib${lib_name}"
        PATHS "${pkg_dir}/lib" "${pkg_dir}/bin"
        NO_DEFAULT_PATH)
    if (NOT _third_lib_lib)
        set(${out_var} "" PARENT_SCOPE)
        return()
    endif()
    set(${out_var} "${_third_lib_lib}" PARENT_SCOPE)
endfunction()

# 在 <pkg>/bin 下找运行时（dll/dylib；Unix 的 .so 通常就在 lib 下）。
function(_third_lib_find_runtime out_var pkg_dir lib_name)
    file(GLOB _third_lib_runtime
        "${pkg_dir}/bin/${lib_name}.dll"
        "${pkg_dir}/bin/lib${lib_name}.dll"
        "${pkg_dir}/bin/lib${lib_name}.so"
        "${pkg_dir}/bin/lib${lib_name}.so.*"
        "${pkg_dir}/bin/lib${lib_name}.*.dylib")
    set(${out_var} "" PARENT_SCOPE)
    if (_third_lib_runtime)
        list(GET _third_lib_runtime 0 _third_lib_runtime_path)
        set(${out_var} "${_third_lib_runtime_path}" PARENT_SCOPE)
    endif()
endfunction()

# 建 imported target：Windows 上区分 import lib 与 .dll（有 dll 就用 SHARED）。
function(_third_lib_add_imported_library target pkg_dir lib_name)
    _third_lib_find_library(_third_lib_lib "${pkg_dir}" "${lib_name}")
    if (NOT _third_lib_lib)
        message(STATUS "third_lib: 跳过 [${lib_name}]（${pkg_dir}/lib 下没有）")
        return()
    endif()
    _third_lib_find_runtime(_third_lib_runtime "${pkg_dir}" "${lib_name}")

    if (WIN32 AND _third_lib_runtime)
        add_library(${target} SHARED IMPORTED)
        set_target_properties(${target} PROPERTIES
            IMPORTED_IMPLIB "${_third_lib_lib}"
            IMPORTED_LOCATION "${_third_lib_runtime}")
    else()
        # Unix 的 .so 与静态库都直接用完整路径链，CMake 都能处理。
        add_library(${target} UNKNOWN IMPORTED)
        set_target_properties(${target} PROPERTIES
            IMPORTED_LOCATION "${_third_lib_lib}")
    endif()
    set_target_properties(${target} PROPERTIES
        INTERFACE_INCLUDE_DIRECTORIES "${pkg_dir}/include")
endfunction()

########## 各包注册 ##########

function(_third_lib_add_cjson pkg_dir)
    if (TARGET third_lib::cjson)
        return()
    endif()
    _third_lib_add_imported_library(third_lib::cjson "${pkg_dir}" cjson)
    if (NOT TARGET third_lib::cjson)
        message(FATAL_ERROR "third_lib: cjson 库里没有可链接的库文件（${pkg_dir}/lib）。"
            "库文件命名与编译器相关（MSVC 用 .lib，MinGW 用 .dll.a/.a），"
            "请确认 THIRD_LIB_PRESET=${THIRD_LIB_PRESET} 与当前编译器/生成器匹配。")
    endif()
endfunction()

function(_third_lib_add_utils pkg_dir)
    if (TARGET third_lib::utils_static)
        return()
    endif()
    _third_lib_add_imported_library(third_lib::utils_static "${pkg_dir}" utils_static)
    _third_lib_add_imported_library(third_lib::utils_shared "${pkg_dir}" utils_shared)

    if (TARGET third_lib::utils_shared)
        add_library(third_lib::utils ALIAS third_lib::utils_shared)
    elseif (TARGET third_lib::utils_static)
        add_library(third_lib::utils ALIAS third_lib::utils_static)
    else()
        message(FATAL_ERROR "third_lib: utils 库里没有 utils_static / utils_shared（${pkg_dir}/lib）")
    endif()
endfunction()

function(_third_lib_add_googletest pkg_dir)
    if (TARGET GTest::gtest)
        if (NOT TARGET third_lib::gtest)
            add_library(third_lib::gtest ALIAS GTest::gtest)
        endif()
        return()
    endif()

    # 优先用 googletest 自己安装的 CMake 包配置（lib/cmake/GTest/GTestConfig.cmake）
    list(APPEND CMAKE_PREFIX_PATH "${pkg_dir}")
    find_package(GTest CONFIG QUIET)
    if (TARGET GTest::gtest)
        add_library(third_lib::gtest ALIAS GTest::gtest)
        return()
    endif()

    # 兜底：手工建 GTest::gtest / GTest::gtest_main，保持消费方写法不变。
    _third_lib_find_library(_third_lib_gtest_lib "${pkg_dir}" gtest)
    if (NOT _third_lib_gtest_lib)
        message(FATAL_ERROR "third_lib: googletest 目录里没有 gtest 库（${pkg_dir}/lib）。"
            "库文件命名与编译器相关（MSVC 用 .lib，MinGW 用 .dll.a/.a），"
            "请确认 THIRD_LIB_PRESET=${THIRD_LIB_PRESET} 与当前编译器/生成器匹配。")
    endif()

    add_library(third_lib::gtest UNKNOWN IMPORTED)
    set_target_properties(third_lib::gtest PROPERTIES
        IMPORTED_LOCATION "${_third_lib_gtest_lib}"
        INTERFACE_INCLUDE_DIRECTORIES "${pkg_dir}/include")
    add_library(GTest::gtest ALIAS third_lib::gtest)

    _third_lib_find_library(_third_lib_gtest_main_lib "${pkg_dir}" gtest_main)
    if (_third_lib_gtest_main_lib)
        add_library(third_lib::gtest_main UNKNOWN IMPORTED)
        set_target_properties(third_lib::gtest_main PROPERTIES
            IMPORTED_LOCATION "${_third_lib_gtest_main_lib}"
            INTERFACE_LINK_LIBRARIES third_lib::gtest)
        add_library(GTest::gtest_main ALIAS third_lib::gtest_main)
    endif()

    if (UNIX)
        find_package(Threads QUIET)
        if (TARGET Threads::Threads)
            set_property(TARGET third_lib::gtest APPEND PROPERTY
                INTERFACE_LINK_LIBRARIES Threads::Threads)
        endif()
    endif()
endfunction()

########## 对外接口 ##########

# third_lib_add_package(<name>)
function(third_lib_add_package name)
    if (NOT EXISTS "${THIRD_LIB_ROOT}/${name}")
        message(FATAL_ERROR
            "third_lib: 包 [${name}] 不存在：${THIRD_LIB_ROOT}/${name}。"
            "可用包：${THIRD_LIB_AVAILABLE_PACKAGES}")
    endif()

    if (name STREQUAL "cjson")
        _third_lib_add_cjson("${THIRD_LIB_ROOT}/cjson")
    elseif (name STREQUAL "utils")
        _third_lib_add_utils("${THIRD_LIB_ROOT}/utils")
    elseif (name STREQUAL "googletest")
        _third_lib_add_googletest("${THIRD_LIB_ROOT}/googletest")
    else()
        message(FATAL_ERROR "third_lib: 未知包 [${name}]，可用包：${THIRD_LIB_AVAILABLE_PACKAGES}")
    endif()
endfunction()

# third_lib_add_packages([<name>...])  不带参数 = 加载包目录下存在的全部包
function(third_lib_add_packages)
    set(_third_lib_names ${ARGN})
    if (NOT _third_lib_names)
        set(_third_lib_names ${THIRD_LIB_AVAILABLE_PACKAGES})
    endif()
    foreach(_third_lib_name IN LISTS _third_lib_names)
        third_lib_add_package("${_third_lib_name}")
    endforeach()
endfunction()

if (THIRD_LIB_AUTOLOAD)
    third_lib_add_packages()
endif()
