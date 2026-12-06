include_guard(GLOBAL)

################################################################################
# ThirdPartyBuild 接入脚本——外层（路由）
#
# 放在消费方的 <third_party>/cmake/ 下（本地是 release/cmake/，压缩包里是顶层 cmake/），
# 只负责三件事：
#   1. 用 preset_info.cmake 推断本机该用哪个预设（目录名的一部分）；
#   2. 定位包目录 <third_party>/<preset>/；
#   3. include 该预设目录下的内层脚本 <preset>/cmake/ThirdPartyBuildConfig.cmake，
#      由它负责 CMAKE_PREFIX_PATH 与运行时部署函数。
#
# 本文件与预设无关，任何预设共用一份；预设目录里那份是 install 产物。
################################################################################

# preset_info.cmake 与本文件同目录。它会给 CMAKE_PRESET / ARCHITECTURE 赋值，
# 放进函数里 include 即可把副作用关在局部。
function(_third_party_build_detect_preset out_var)
    set(_third_party_build_quiet TRUE)
    include("${CMAKE_CURRENT_LIST_DIR}/preset_info.cmake")
    set(${out_var} "${CMAKE_PRESET}" PARENT_SCOPE)
endfunction()

get_filename_component(_third_party_build_dir "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)

# <本文件>/../<推断出的 preset> 就是包目录，里面有一份内层脚本。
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
        "请先构建该预设（./script/cmake_tools.sh --preset ${THIRD_PARTY_BUILD_PRESET} --build --install），"
        "或把 ${THIRD_PARTY_BUILD_PRESET}/ 目录放到 ${_third_party_build_dir}/ 下。")
endif()

# 内层脚本：CMakeLists 安装时写进 release/<preset>/cmake/，打包时随 <preset>/ 一起进压缩包。
set(_third_party_build_inner "${THIRD_PARTY_BUILD_ROOT}/cmake/ThirdPartyBuildConfig.cmake")
if (NOT EXISTS "${_third_party_build_inner}")
    message(FATAL_ERROR
        "ThirdPartyBuild: ${THIRD_PARTY_BUILD_ROOT} 里没有 cmake/ThirdPartyBuildConfig.cmake。\n"
        "包目录要用 install 生成的（cmake --install <build>/<preset>），"
        "或是从 Release 下载的 <preset>/ 目录。")
endif()
include("${_third_party_build_inner}")
