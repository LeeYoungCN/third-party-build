cmake_minimum_required(VERSION 3.14)

# 三方库构建工程：用 ExternalProject 下载/构建 cjson、googletest，
# 安装到 release/<preset>；origin 项目把该目录整体拷到 third_party/<preset> 使用。
# 目录约定与 origin 保持一致：
#   cmake/preset_info.cmake               推断/规范化 CMAKE_PRESET
#   cmake/configure/configure_summary.cmake  生成 <build>/third_lib_build.conf 并打印摘要
#   cmake/toolchains/                     各平台工具链文件
#   cmake/external_project/               每个三方仓一个文件

# 工程版本：发版时改这里。打 tag 时 CI 会校验 tag（v1.0.0）与它一致；
# script/package.sh 的默认包名版本也取自这里。
set(THIRD_LIB_VERSION "1.0.0")

project(ThirdParty VERSION ${THIRD_LIB_VERSION} LANGUAGES C CXX)

# 被 add_subdirectory/FetchContent 嵌入时，CMAKE_SOURCE_DIR 指向父项目；
# 只有作为顶层工程构建时才写全局设置。
if (CMAKE_SOURCE_DIR STREQUAL PROJECT_SOURCE_DIR)
    set(THIRD_LIB_TOP_LEVEL TRUE)
else()
    set(THIRD_LIB_TOP_LEVEL FALSE)
endif()

set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(CMAKE_VERBOSE_MAKEFILE OFF)

# 本工程自身没有编译目标（所有源文件都在 ExternalProject 子构建里），
# 所以这里不设全局 warning/优化 flags：父工程的 flags 不会被子构建继承，
# 需要额外选项时在 cmake/external_project/<repo>.cmake 的 CMAKE_ARGS 里按仓库传。

if (NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Debug CACHE STRING "Default CMAKE_BUILD_TYPE Debug" FORCE)
endif()

include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/preset_info.cmake)

# 三方仓清单：同时也是 include 顺序（构建依赖顺序）。
set(THIRD_LIB_EXTERNAL_PROJECTS cjson googletest)

set(EXTERNAL_CODE_DIR          ${PROJECT_SOURCE_DIR}/code)
set(EXTERNAL_STAMP_DIR         ${PROJECT_SOURCE_DIR}/stamp/${CMAKE_PRESET})
set(EXTERNAL_CACHE_DIR         ${PROJECT_SOURCE_DIR}/out)
set(EXTERNAL_PREFIX_DIR        ${EXTERNAL_CACHE_DIR}/external_prefix/${CMAKE_PRESET})
set(EXTERNAL_BUILD_DIR         ${EXTERNAL_CACHE_DIR}/external_build/${CMAKE_PRESET})
set(EXTERNAL_CONFIG_SOURCE_DIR ${PROJECT_SOURCE_DIR}/cmake/config)

if (THIRD_LIB_TOP_LEVEL)
    # 交付路径固定为 release/<preset>（CMakePresets.json 的 installDir 也指向这里）：
    # origin 的 third_party/<preset> 就是这个目录的拷贝。
    set(_third_lib_default_prefixes
        "C:/Program Files (x86)/${PROJECT_NAME}"
        "C:/Program Files/${PROJECT_NAME}"
        "/usr/local")
    if (NOT CMAKE_INSTALL_PREFIX OR CMAKE_INSTALL_PREFIX IN_LIST _third_lib_default_prefixes)
        set(CMAKE_INSTALL_PREFIX "${PROJECT_SOURCE_DIR}/release/${CMAKE_PRESET}"
            CACHE PATH "Default CMAKE_INSTALL_PREFIX release/${CMAKE_PRESET}" FORCE)
    endif()
endif()

set(EXTERNAL_INSTALL_DIR        ${CMAKE_INSTALL_PREFIX})
set(EXTERNAL_CONFIG_INSTALL_DIR ${EXTERNAL_INSTALL_DIR}/cmake)

if (THIRD_LIB_TOP_LEVEL)
    # 消费端一键接入脚本：和 <name>.cmake 片段一起安装到 <prefix>/cmake/，
    # 随 release/<preset> 入库、随压缩包发布（消费方 include 后不再自己拼路径）。
    install(FILES ${CMAKE_CURRENT_SOURCE_DIR}/cmake/config/third_lib.cmake
            DESTINATION ${EXTERNAL_CONFIG_INSTALL_DIR})
endif()

if (THIRD_LIB_TOP_LEVEL)
    # 生成 <build>/third_lib_build.conf 并打印 configure 摘要（版本、路径、编译器、flags）。
    include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/configure/configure_summary.cmake)
endif()

# 三方仓清单 = include 顺序 = 构建顺序；每个文件用 ExternalProject_Add 定义同名 target。
# 少了这一段，configure 会“成功”但 build 阶段没有任何三方仓目标。
foreach(third_lib_repo IN LISTS THIRD_LIB_EXTERNAL_PROJECTS)
    include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/external_project/${third_lib_repo}.cmake)
endforeach()

