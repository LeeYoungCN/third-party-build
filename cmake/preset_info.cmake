# 预设名推断：唯一实现。
#
#   third_party_build_preset_name(<out_var>)   # 例：win_msvc_x64_release
#
# 规则：按构建类型取 _debug/_release（`CMAKE_BUILD_TYPE` 含 debug → `_debug`，否则 `_release`）；
# 非 MSVC ABI 族的发布物只有 release，`*_debug` 目录缺失时由消费方接入脚本退回同族 `_release`。
# 只读 CMAKE_*，不发 message、不写调用方变量；未知编译器/系统直接 FATAL_ERROR。
# 本仓顶层构建（CMakeLists.txt）与消费方接入脚本（cmake/config/ThirdPartyBuildConfig.cmake）
# 共用这一个函数，预设命名规则变化只改这里。
function(third_party_build_preset_name out_var)
    if (CMAKE_SIZEOF_VOID_P EQUAL 8)
        set(_arch "x64")
    else()
        set(_arch "x86")
    endif()

    # 发布目录只有 _debug / _release 两种后缀，Debug 以外一律归到 _release；
    # 多配置生成器没有 CMAKE_BUILD_TYPE，取 CMAKE_CONFIGURATION_TYPES 的第一个。
    set(_type "${CMAKE_BUILD_TYPE}")
    if (NOT _type AND CMAKE_CONFIGURATION_TYPES)
        list(GET CMAKE_CONFIGURATION_TYPES 0 _type)
    endif()
    string(TOLOWER "${_type}" _type)
    if (_type MATCHES "debug")
        set(_kind "_debug")
    else()
        set(_kind "_release")
    endif()

    # Clang 的 target 可能来自 CMAKE_<LANG>_COMPILER_TARGET，也可能被塞进
    # CMAKE_C_FLAGS，两种都兼容。
    set(_clang_target "${CMAKE_C_COMPILER_TARGET}")
    if (NOT _clang_target AND CMAKE_C_FLAGS MATCHES "--target=([^ ]+)")
        set(_clang_target "${CMAKE_MATCH_1}")
    endif()

    if (CMAKE_SYSTEM_NAME STREQUAL "Windows")
        if (MSVC AND CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
            # clang-cl：MSVC 变量为真，但编译器是 Clang，必须先判掉。
            set(_family "win_clang_cl")
        elseif (MSVC)
            set(_family "win_msvc_${_arch}")
        elseif (CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
            if (_clang_target MATCHES "mingw")
                set(_family "win_clang_mingw")
            elseif (_clang_target MATCHES "windows-msvc")
                set(_family "win_clang_msvc")
            else()
                message(FATAL_ERROR
                    "ThirdPartyBuild: 无法推断预设名，未知的 Clang target（'${_clang_target}'）。")
            endif()
        elseif (MINGW)
            set(_family "win_mingw")
        else()
            message(FATAL_ERROR
                "ThirdPartyBuild: 无法推断预设名，Windows 上未知的编译器"
                "（'${CMAKE_CXX_COMPILER_ID}'）。")
        endif()
    elseif (CMAKE_SYSTEM_NAME STREQUAL "Linux")
        if (CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
            set(_family "linux_gnu")
        elseif (CMAKE_CXX_COMPILER_ID MATCHES "Clang")
            set(_family "linux_clang")
        else()
            message(FATAL_ERROR
                "ThirdPartyBuild: 无法推断预设名，Linux 上未知的编译器"
                "（'${CMAKE_CXX_COMPILER_ID}'）。")
        endif()
    elseif (CMAKE_SYSTEM_NAME STREQUAL "Darwin")
        if (CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
            set(_family "darwin_gnu")
        elseif (CMAKE_CXX_COMPILER_ID MATCHES "(Apple)?Clang")
            set(_family "darwin_clang")
        else()
            message(FATAL_ERROR
                "ThirdPartyBuild: 无法推断预设名，macOS 上未知的编译器"
                "（'${CMAKE_CXX_COMPILER_ID}'）。")
        endif()
    else()
        message(FATAL_ERROR
            "ThirdPartyBuild: 无法推断预设名，未知系统（'${CMAKE_SYSTEM_NAME}'）。")
    endif()

    # MSVC ABI 族 Debug 用 /MDd、Release 用 /MD，不能混用；其余族（MinGW / Linux / macOS）Debug
    # 只多 -g、ABI 相同。两类都按构建类型取名；其余族的发布物只有 release，缺失时的退回由消费方
    # 接入脚本负责（只退一次，见 cmake/config/ThirdPartyBuildConfig.cmake）。
    set(_preset "${_family}${_kind}")

    string(TOLOWER "${_preset}" _preset)
    set(${out_var} "${_preset}" PARENT_SCOPE)
endfunction()

# 顶层构建用：没有显式 CMAKE_PRESET 时推断一个（用 cmake --preset 时预设名由
# CMakePresets.json 注入，这里不会覆盖）；ARCHITECTURE 写进 third_party_build.conf。
if (NOT CMAKE_PRESET)
    third_party_build_preset_name(CMAKE_PRESET)
    # 接入脚本把本文件放在函数作用域里 include，并先置 _third_party_build_quiet，
    # 以免在消费方工程里打印本仓内部变量名。
    if (NOT _third_party_build_quiet)
        message(STATUS "Inferred CMAKE_PRESET: ${CMAKE_PRESET}")
    endif()
endif()

if (CMAKE_SIZEOF_VOID_P EQUAL 8)
    set(ARCHITECTURE "x64")
else()
    set(ARCHITECTURE "x86")
endif()
