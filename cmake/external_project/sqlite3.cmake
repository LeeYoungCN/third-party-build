include(ExternalProject)

set(SQLITE3_NAME sqlite3)

set(SQLITE3_ROOT_DIR      ${EXTERNAL_ROOT_DIR}/${SQLITE3_NAME})
set(SQLITE3_PREFIX_DIR    ${SQLITE3_ROOT_DIR}/prefix)
set(SQLITE3_SRC_DIR       ${EXTERNAL_CODE_DIR}/${SQLITE3_NAME})
set(SQLITE3_BUILD_DIR     ${SQLITE3_ROOT_DIR}/build)
set(SQLITE3_INSTALL_DIR   ${EXTERNAL_INSTALL_DIR}/${SQLITE3_NAME})
# 步骤标记放在 BINARY_DIR 下：删 build 树就等于删了进度，不会留下"有 stamp 没 build"的残局。
set(SQLITE3_STAMP_DIR     ${SQLITE3_BUILD_DIR}/.stamp)

# SQLite 和其它三方仓有两点不同，所以这一段和 cjson.cmake / googletest.cmake 不长得一样：
#   1. 上游没有 CMake 工程（源码树要靠 Tcl + autoconf 生成 amalgamation），所以固定用官方
#      预打包的 amalgamation（sqlite3.c + sqlite3.h），构建规则由仓库内的驱动 CMakeLists 提供：
#      cmake/external_project/sqlite3/CMakeLists.txt；
#   2. 上游没有语义化 tag，版本号只体现在文件名和 sqlite3.h 的 SQLITE_VERSION 里。版本编码规则
#      3.54.1 → 3 54 01 00 → 3540100，与下载页的 sqlite-amalgamation-<code>.zip 一一对应。
set(SQLITE3_VERSION "3.54.1")
set(SQLITE3_AMALGAMATION_CODE "3540100")
set(SQLITE3_URL "https://www.sqlite.org/2026/sqlite-amalgamation-${SQLITE3_AMALGAMATION_CODE}.zip")

# 注意：sqlite.org 只发布 SHA3-256，而 ExternalProject 的 URL_HASH 只认 MD5/SHA1/SHA256，
# 所以这里钉死的是针对同一个文件自己算出的 SHA256；官方 SHA3-256（下载页可对照）为
#   92281c86e2957f9b9305890f9ac04204caa7b677cc868dc326d942689df28e30
set(SQLITE3_URL_HASH "SHA256=0a9c8e34352dad46006aa82836d5383bff9dc6bc9ce5a60553c05aa30e6ad1f9")

# 驱动 CMakeLists 所在目录（本仓库内，不是下载下来的源码树）。
set(SQLITE3_DRIVER_DIR ${CMAKE_CURRENT_LIST_DIR}/sqlite3)

set(SQLITE3_CMAKE_ARGS
    -DCMAKE_INSTALL_PREFIX=${SQLITE3_INSTALL_DIR}
    -DCMAKE_GENERATOR=${CMAKE_GENERATOR}
    -DCMAKE_BUILD_TYPE=${CMAKE_BUILD_TYPE}
    -DCMAKE_TOOLCHAIN_FILE=${CMAKE_TOOLCHAIN_FILE}
    -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
    -DCMAKE_POLICY_VERSION_MINIMUM=3.10
    -DSQLITE3_SOURCE_DIR=${SQLITE3_SRC_DIR}
)

# CMP0135（URL 下载的解压时间戳）3.24 才有，这里按运行中的 CMake 版本决定是否带上该参数，
# 避免在更老的 CMake 上报 "unknown argument"。
set(SQLITE3_DOWNLOAD_ARGS
    URL     ${SQLITE3_URL}
    URL_HASH ${SQLITE3_URL_HASH}
)
if (NOT CMAKE_VERSION VERSION_LESS "3.24")
    # FALSE = 解压后打当前时间戳，避免 archive 内的时间戳（可能在未来）导致反复重编。
    list(APPEND SQLITE3_DOWNLOAD_ARGS DOWNLOAD_EXTRACT_TIMESTAMP FALSE)
endif()

# 上游源码没有 CMake 工程，所以不能用默认的 CONFIGURE_COMMAND（它会去 -S <源码目录> 找
# CMakeLists.txt）。这里显式指向仓库内的驱动目录，构建/安装也显式给出，等价于 ExternalProject
# 为其它仓库自动生成的命令。
set(SQLITE3_BUILD_COMMAND
    ${CMAKE_COMMAND} --build ${SQLITE3_BUILD_DIR} --config ${CMAKE_BUILD_TYPE})
set(SQLITE3_INSTALL_COMMAND
    ${CMAKE_COMMAND} --install ${SQLITE3_BUILD_DIR} --config ${CMAKE_BUILD_TYPE})

# 本地源码目录（code/sqlite3）：判据用 sqlite3.c 而不是 CMakeLists.txt（上游没有 CMake 工程），
# 兼容"直接解压 amalgamation 包"和"平铺两个文件"两种布局。
file(GLOB SQLITE3_LOCAL_SOURCES
    "${SQLITE3_SRC_DIR}/sqlite3.c"
    "${SQLITE3_SRC_DIR}/*/sqlite3.c")

if (SQLITE3_LOCAL_SOURCES)
    ExternalProject_Add(
        ${SQLITE3_NAME}

        DOWNLOAD_COMMAND ""

        PREFIX      ${SQLITE3_PREFIX_DIR}
        SOURCE_DIR  ${SQLITE3_SRC_DIR}
        BINARY_DIR  ${SQLITE3_BUILD_DIR}
        STAMP_DIR   ${SQLITE3_STAMP_DIR}

        CONFIGURE_COMMAND
            ${CMAKE_COMMAND} -S ${SQLITE3_DRIVER_DIR} -B ${SQLITE3_BUILD_DIR}
            ${SQLITE3_CMAKE_ARGS}
        BUILD_COMMAND   ${SQLITE3_BUILD_COMMAND}
        INSTALL_COMMAND ${SQLITE3_INSTALL_COMMAND}
        TEST_COMMAND    ""
    )
else()
    ExternalProject_Add(
        ${SQLITE3_NAME}

        ${SQLITE3_DOWNLOAD_ARGS}

        PREFIX      ${SQLITE3_PREFIX_DIR}
        SOURCE_DIR  ${SQLITE3_SRC_DIR}
        BINARY_DIR  ${SQLITE3_BUILD_DIR}
        STAMP_DIR   ${SQLITE3_STAMP_DIR}

        CONFIGURE_COMMAND
            ${CMAKE_COMMAND} -S ${SQLITE3_DRIVER_DIR} -B ${SQLITE3_BUILD_DIR}
            ${SQLITE3_CMAKE_ARGS}
        BUILD_COMMAND   ${SQLITE3_BUILD_COMMAND}
        INSTALL_COMMAND ${SQLITE3_INSTALL_COMMAND}
        UPDATE_COMMAND  ""
        TEST_COMMAND    ""
    )
endif()
