cmake_minimum_required(VERSION 3.14)

# 三方库构建工程：用 ExternalProject 下载/构建 cjson、googletest、sqlite3，
# 安装到 release/，供任意 CMake 工程以预编译方式消费。
# release/ 是交付根：release/<preset>/ 是单个预设的包，release/cmake/ 是消费方接入脚本。
# 目录约定：
#   cmake/preset_info.cmake               推断/规范化 CMAKE_PRESET
#   cmake/configure/configure_summary.cmake  生成 <build>/third_party_build.conf 并打印摘要
#   cmake/toolchains/                     各平台工具链文件
#   cmake/external_project/               每个三方仓一个文件

# 工程版本：发版时改这里。打 tag 时 CI 会校验 tag（v1.4.0）与它一致；
# script/package.sh 的默认包名版本也取自这里。
set(THIRD_PARTY_BUILD_VERSION "1.4.0")

project(ThirdPartyBuild VERSION ${THIRD_PARTY_BUILD_VERSION} LANGUAGES C CXX)

# 被 add_subdirectory/FetchContent 嵌入时，CMAKE_SOURCE_DIR 指向父项目；
# 只有作为顶层工程构建时才写全局设置。
if (CMAKE_SOURCE_DIR STREQUAL PROJECT_SOURCE_DIR)
    set(THIRD_PARTY_BUILD_TOP_LEVEL TRUE)
else()
    set(THIRD_PARTY_BUILD_TOP_LEVEL FALSE)
endif()

set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(CMAKE_VERBOSE_MAKEFILE OFF)

# 本工程自身没有编译目标（所有源文件都在 ExternalProject 子构建里），
# 所以这里不设全局 warning/优化 flags：父工程的 flags 不会被子构建继承，
# 需要额外选项时在 cmake/external_project/<repo>.cmake 的 CMAKE_ARGS 里按仓库传。

# 仅兜底手工调用（不起作用的情况更多）：preset 的 <p>_debug/_release 都显式给了
# CMAKE_BUILD_TYPE，script/cmake_tools.sh 也按预设后缀传 -DCMAKE_BUILD_TYPE，
# 所以正常流程走不到这里。放在 preset_info 之前是必须的：推断预设名要用它拼后缀。
if (NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Debug CACHE STRING "Default CMAKE_BUILD_TYPE Debug" FORCE)
endif()

# 产出 CMAKE_PRESET（推断或沿用外层给的值）与 ARCHITECTURE（写进 third_party_build.conf）。
# preset / 脚本都会显式传 CMAKE_PRESET，推断分支同样只是“兜底手工调用”；
# 但这一步不能省：CMAKE_PRESET 是 stamp/external_*/release 目录名的唯一来源。
include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/preset_info.cmake)

# 三方仓清单：同时也是 include 顺序（构建依赖顺序）。
set(THIRD_PARTY_BUILD_EXTERNAL_PROJECTS cjson googletest sqlite3)

# ExternalProject 用到的几个目录（都由 CMAKE_PRESET 隔离，互不干扰）：
#
# 生命周期分两类，不要混：
#   - out/build/<preset>          本工程自己的构建目录（改父 CMakeLists/cmake/** 就重建，秒级）；
#   - out/external/<preset>/...   三方仓的 build/prefix（只有改 GIT_TAG/CMAKE_ARGS
#                                 或删 build 树才重建，分钟级）——两者同生共死。
#
#   EXTERNAL_ROOT_DIR   三方仓中间状态的总根 out/external/<preset>/，每个仓库一个子目录：
#                         <repo>/build/   BINARY_DIR：该仓库自己的 CMake 构建树，含步骤标记
#                                         .stamp/（ExternalProject 靠它判断哪一步已完成；
#                                         标记放在 build 树里，删 build 即删进度，不会有残局）
#                         <repo>/prefix/  ExternalProject PREFIX：下载/配置/构建脚本与临时文件
#                       "删掉某个库的全部状态" = 删 out/external/<preset>/<repo>。
#   EXTERNAL_CODE_DIR   三方仓的源码目录 code/<repo>（在仓库根，故意不放进 out/：
#                       里面可能是你手改过的源码，不是可随意删除的中间产物）。
#                       - 存在 code/<repo>/CMakeLists.txt 时用这份本地源码，不再 git clone；
#                       - 不存在时才按 external_project/<repo>.cmake 里的 GIT_REPOSITORY 克隆到该位置；
#                       - sqlite3 例外：上游没有 CMake 工程，判据是 code/sqlite3/sqlite3.c，
#                         不存在时下载官方 amalgamation 压缩包（见 sqlite3.cmake）；
#                       - 已 gitignore，删掉即可回到"从 git 重新拉取"。
#   EXTERNAL_CACHE_DIR  可重新生成产物的总根 out/（整个目录 gitignore）：
#                       out/build/<preset>（本工程构建目录）、out/pkg（打包输出）、
#                       以及下面的 out/external/<preset>。
#
# 安装目录不在这里：每个仓库装到 EXTERNAL_INSTALL_DIR（即 release/<preset>/<repo>），
# 那是交付物，和中间产物严格分开。
set(EXTERNAL_CACHE_DIR         ${PROJECT_SOURCE_DIR}/out)
set(EXTERNAL_CODE_DIR          ${PROJECT_SOURCE_DIR}/code)
set(EXTERNAL_ROOT_DIR          ${EXTERNAL_CACHE_DIR}/external/${CMAKE_PRESET})

if (THIRD_PARTY_BUILD_TOP_LEVEL)
    # 交付根是 release/：install 一次就写出"解压后的 third_party/"——
    #   release/<preset>/  单个预设的包（含 cmake/ThirdPartyBuildConfig.cmake 内层脚本）
    #   release/cmake/     消费方接入脚本（外层 ThirdPartyBuildConfig.cmake + preset_info.cmake）
    # CMakePresets.json 的 installDir 也指向这里。
    set(_third_party_build_default_prefixes
        "C:/Program Files (x86)/${PROJECT_NAME}"
        "C:/Program Files/${PROJECT_NAME}"
        "/usr/local"
        # 1.4.1 及之前的默认值（prefix 曾是 preset 维度），列进来好让旧构建树自动迁移。
        "${PROJECT_SOURCE_DIR}/release/${CMAKE_PRESET}")
    if (NOT CMAKE_INSTALL_PREFIX OR CMAKE_INSTALL_PREFIX IN_LIST _third_party_build_default_prefixes)
        set(CMAKE_INSTALL_PREFIX "${PROJECT_SOURCE_DIR}/release"
            CACHE PATH "Default CMAKE_INSTALL_PREFIX release" FORCE)
    endif()
    # 每个三方仓的安装根：<prefix>/<preset>/<repo>，即 release/<preset>/<repo>（交付物，入库）。
    set(EXTERNAL_INSTALL_DIR "${CMAKE_INSTALL_PREFIX}/${CMAKE_PRESET}")
else()
    # 被嵌入时沿用父工程的安装前缀，保持原有语义。
    set(EXTERNAL_INSTALL_DIR ${CMAKE_INSTALL_PREFIX})
endif()

if (THIRD_PARTY_BUILD_TOP_LEVEL)
    # 生成 <build>/third_party_build.conf 并打印 configure 摘要（版本、路径、编译器、flags）。
    include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/configure/configure_summary.cmake)
endif()

# 三方仓清单 = include 顺序 = 构建顺序；每个文件用 ExternalProject_Add 定义同名 target。
# 少了这一段，configure 会“成功”但 build 阶段没有任何三方仓目标。
foreach(third_party_build_repo IN LISTS THIRD_PARTY_BUILD_EXTERNAL_PROJECTS)
    include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/external_project/${third_party_build_repo}.cmake)
endforeach()

# 消费方接入脚本：与库一起由 `cmake --install` 写出（前缀是 release/）。
#   内层 ${CMAKE_PRESET}/cmake/ThirdPartyBuildConfig.cmake  随单个预设的包交付
#   外层 cmake/{ThirdPartyBuildConfig.cmake,preset_info.cmake}  每个消费方目录一份
# 内层带 @THIRD_PARTY_BUILD_VERSION@ 占位符，安装前先用 configure_file 替换。
if (THIRD_PARTY_BUILD_TOP_LEVEL)
    set(_third_party_build_access_stage "${CMAKE_BINARY_DIR}/access/preset")
    configure_file(
        "${CMAKE_CURRENT_SOURCE_DIR}/cmake/config/preset/ThirdPartyBuildConfig.cmake"
        "${_third_party_build_access_stage}/ThirdPartyBuildConfig.cmake"
        @ONLY)
    install(FILES "${_third_party_build_access_stage}/ThirdPartyBuildConfig.cmake"
        DESTINATION "${CMAKE_PRESET}/cmake")
    install(FILES
            "${CMAKE_CURRENT_SOURCE_DIR}/cmake/config/ThirdPartyBuildConfig.cmake"
            "${CMAKE_CURRENT_SOURCE_DIR}/cmake/preset_info.cmake"
        DESTINATION "cmake")
endif()

