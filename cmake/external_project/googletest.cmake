include(ExternalProject)

set(GTEST_NAME googletest)

set(GTEST_PREFIX_DIR    ${EXTERNAL_PREFIX_DIR}/${GTEST_NAME})
set(GTEST_SRC_DIR       ${EXTERNAL_CODE_DIR}/${GTEST_NAME})
set(GTEST_BUILD_DIR     ${EXTERNAL_BUILD_DIR}/${GTEST_NAME})
set(GTEST_INSTALL_DIR   ${EXTERNAL_INSTALL_DIR}/${GTEST_NAME})
set(GTEST_STAMP_DIR     ${EXTERNAL_STAMP_DIR}/${GTEST_NAME})

set(GTEST_GIT_URL "https://github.com/google/googletest.git")
set(GTEST_GIT_TAG "v1.18.0")

# 与 origin 的 cmake/fetch_gtest.cmake 保持一致：只构建/安装 gtest，不构建 gmock。
# 安装产物：<prefix>/googletest/lib/gtest{,_main}.lib|.a

set(GTEST_CONFIG_FILE ${EXTERNAL_CONFIG_SOURCE_DIR}/${GTEST_NAME}.cmake)
set(GTEST_INSTALL_FILE ${GTEST_NAME}.cmake)
install(FILES ${GTEST_CONFIG_FILE}
        DESTINATION ${EXTERNAL_CONFIG_INSTALL_DIR}
        RENAME ${GTEST_INSTALL_FILE})

# 本地源码目录（code/<repo>）里有 CMakeLists.txt 时直接用它；否则 git clone。
# 注意：ExternalProject 要求必须给出下载方式，本地分支必须写 DOWNLOAD_COMMAND ""
# （configure 阶段可能留下空目录，所以判据用 CMakeLists.txt 而不是目录本身）。
if (EXISTS ${GTEST_SRC_DIR}/CMakeLists.txt)
    ExternalProject_Add(
        ${GTEST_NAME}

        DOWNLOAD_COMMAND ""

        PREFIX      ${GTEST_PREFIX_DIR}
        SOURCE_DIR  ${GTEST_SRC_DIR}
        BINARY_DIR  ${GTEST_BUILD_DIR}
        STAMP_DIR   ${GTEST_STAMP_DIR}

        CMAKE_ARGS
            -DCMAKE_INSTALL_PREFIX=${GTEST_INSTALL_DIR}
            -DCMAKE_GENERATOR=${CMAKE_GENERATOR}
            -DCMAKE_BUILD_TYPE=${CMAKE_BUILD_TYPE}
            -DCMAKE_TOOLCHAIN_FILE=${CMAKE_TOOLCHAIN_FILE}
            -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
            -DCMAKE_POLICY_VERSION_MINIMUM=3.10
            -Dgtest_force_shared_crt=ON
            -DBUILD_GMOCK=OFF
    )
else()
    ExternalProject_Add(
        ${GTEST_NAME}

        GIT_REPOSITORY  ${GTEST_GIT_URL}
        GIT_TAG         ${GTEST_GIT_TAG}

        PREFIX          ${GTEST_PREFIX_DIR}
        SOURCE_DIR      ${GTEST_SRC_DIR}
        BINARY_DIR      ${GTEST_BUILD_DIR}
        STAMP_DIR       ${GTEST_STAMP_DIR}

        CMAKE_ARGS
            -DCMAKE_INSTALL_PREFIX=${GTEST_INSTALL_DIR}
            -DCMAKE_GENERATOR=${CMAKE_GENERATOR}
            -DCMAKE_BUILD_TYPE=${CMAKE_BUILD_TYPE}
            -DCMAKE_TOOLCHAIN_FILE=${CMAKE_TOOLCHAIN_FILE}
            -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
            -DCMAKE_POLICY_VERSION_MINIMUM=3.10
            -Dgtest_force_shared_crt=ON
            -DBUILD_GMOCK=OFF

        UPDATE_COMMAND ""
    )
endif()
