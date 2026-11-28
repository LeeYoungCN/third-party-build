# third_lib.cmake —— 消费方一键接入脚本
#
# 随 release/<preset>/cmake/ 一起发布（也打进 GitHub Release 压缩包），
# 消费方（如 origin）不再需要自己拼 `third_party/<preset>/<name>/include` 之类的路径：
#
#   include(${CMAKE_THIRD_PARTY_PATH}/cmake/third_lib.cmake)
#
#   third_lib_add_packages()                  # 自动加载包根目录下存在的全部包
#   # 或按需加载
#   third_lib_add_package(cjson)
#   third_lib_add_package(utils)
#   third_lib_add_package(googletest)
#
#   target_link_libraries(app PRIVATE third_lib::cjson third_lib::utils_static)
#   target_link_libraries(test PRIVATE GTest::gtest GTest::gtest_main)
#
# 脚本做的事：
#   1. 从自身位置推断包根目录（.../<preset>/cmake/third_lib.cmake -> .../<preset>），
#      如果传入的是"多预设总目录"，按 CMAKE_PRESET 自动下钻到 <root>/<preset>；
#   2. 设置 legacy 变量（CJSON_PATH/CJSON_INC_PATH/... 、GTEST_* 、UTILS_*），
#      与旧的 <name>.cmake 片段保持兼容；
#   3. 建立 imported target：third_lib::cjson、third_lib::utils_static / utils_shared /
#      utils（prefer shared），googletest 走原生 find_package(GTest)，失败时兜底建 GTest::gtest。
#
# 可覆盖的输入变量：
#   THIRD_LIB_ROOT      包根目录（默认由本文件位置推断）
#   CMAKE_PRESET        预设名（默认从目录名 <preset> 推断；origin 已定义）
#   THIRD_LIB_AUTOLOAD  ON 时 include 即加载全部包（默认 OFF，按需 add_package）

include_guard(GLOBAL)

########## 定位包根目录 ##########

if (THIRD_LIB_ROOT)
    get_filename_component(THIRD_LIB_ROOT "${THIRD_LIB_ROOT}" ABSOLUTE)
elseif (CMAKE_THIRD_PARTY_PATH)
    get_filename_component(THIRD_LIB_ROOT "${CMAKE_THIRD_PARTY_PATH}" ABSOLUTE)
else()
    get_filename_component(THIRD_LIB_ROOT "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
endif()

# 目录名本身就是预设名时（release/<preset>/cmake 或 third_party/<preset>/cmake），顺手补上 CMAKE_PRESET。
if (NOT CMAKE_PRESET)
    get_filename_component(_third_lib_root_name "${THIRD_LIB_ROOT}" NAME)
    if (_third_lib_root_name MATCHES "_debug$|_release$")
        set(CMAKE_PRESET "${_third_lib_root_name}")
    endif()
endif()

# 传进来的是多预设总目录（.../third_party 而不是 .../third_party/<preset>）时自动下钻。
if (CMAKE_PRESET AND NOT EXISTS "${THIRD_LIB_ROOT}/cmake" AND EXISTS "${THIRD_LIB_ROOT}/${CMAKE_PRESET}/cmake")
    set(THIRD_LIB_ROOT "${THIRD_LIB_ROOT}/${CMAKE_PRESET}")
    message(STATUS "third_lib: 按 CMAKE_PRESET=${CMAKE_PRESET} 选择包目录 ${THIRD_LIB_ROOT}")
endif()

# 兼容旧 shim 会读的变量名（后面的 legacy 变量也基于它）。
set(CMAKE_THIRD_PARTY_PATH "${THIRD_LIB_ROOT}")
set(THIRD_LIB_PRESET "${CMAKE_PRESET}")

if (NOT EXISTS "${THIRD_LIB_ROOT}/cmake")
    set(_third_lib_hint "")
    if (CMAKE_PRESET AND EXISTS "${THIRD_LIB_ROOT}/${CMAKE_PRESET}/cmake")
        # include 路径已经落在父目录上，这里没法再改 include 解析，只能给出准确提示。
        set(_third_lib_hint
            " [${THIRD_LIB_ROOT}] 看起来是存放多个预设的父目录，请指向具体预设："
            " ${THIRD_LIB_ROOT}/${CMAKE_PRESET}/cmake/third_lib.cmake")
    endif()
    message(FATAL_ERROR
        "third_lib: [${THIRD_LIB_ROOT}] 不是有效的包目录（缺少 cmake/ 子目录）。"
        "请把 THIRD_LIB_ROOT 指向 third_party/<preset> 这类预设目录，或解压完整压缩包。"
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
