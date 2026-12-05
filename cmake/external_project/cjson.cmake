include(ExternalProject)

set(CJSON_NAME cjson)
set(CJSON_ROOT_DIR      ${EXTERNAL_ROOT_DIR}/${CJSON_NAME})
set(CJSON_PREFIX_DIR    ${CJSON_ROOT_DIR}/prefix)
set(CJSON_SRC_DIR       ${EXTERNAL_CODE_DIR}/${CJSON_NAME})
set(CJSON_BUILD_DIR     ${CJSON_ROOT_DIR}/build)
set(CJSON_INSTALL_DIR   ${EXTERNAL_INSTALL_DIR}/${CJSON_NAME})
# 步骤标记放在 BINARY_DIR 下：删 build 树就等于删了进度，不会留下"有 stamp 没 build"的残局。
set(CJSON_STAMP_DIR     ${CJSON_BUILD_DIR}/.stamp)

set(CJSON_GIT_URL "https://github.com/DaveGamble/cJSON.git")
set(CJSON_GIT_TAG "v1.7.19")

# 本地源码目录（code/<repo>）里有 CMakeLists.txt 时直接用它；否则 git clone。
# 注意：ExternalProject 要求必须给出下载方式，本地分支必须写 DOWNLOAD_COMMAND ""
# （configure 阶段可能留下空目录，所以判据用 CMakeLists.txt 而不是目录本身）。
if (EXISTS ${CJSON_SRC_DIR}/CMakeLists.txt)
    ExternalProject_Add(
        ${CJSON_NAME}

        DOWNLOAD_COMMAND ""

        PREFIX      ${CJSON_PREFIX_DIR}
        SOURCE_DIR  ${CJSON_SRC_DIR}
        BINARY_DIR  ${CJSON_BUILD_DIR}
        STAMP_DIR   ${CJSON_STAMP_DIR}

        CMAKE_ARGS
            -DCMAKE_INSTALL_PREFIX=${CJSON_INSTALL_DIR}
            -DCMAKE_GENERATOR=${CMAKE_GENERATOR}
            -DCMAKE_BUILD_TYPE=${CMAKE_BUILD_TYPE}
            -DCMAKE_TOOLCHAIN_FILE=${CMAKE_TOOLCHAIN_FILE}
            -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
            -DCMAKE_POLICY_VERSION_MINIMUM=3.10
            -DENABLE_CJSON_TEST=OFF
            -DENABLE_CUSTOM_COMPILER_FLAGS=OFF
    )
else()
    ExternalProject_Add(
        ${CJSON_NAME}

        GIT_REPOSITORY  ${CJSON_GIT_URL}
        GIT_TAG         ${CJSON_GIT_TAG}

        PREFIX          ${CJSON_PREFIX_DIR}
        SOURCE_DIR      ${CJSON_SRC_DIR}
        BINARY_DIR      ${CJSON_BUILD_DIR}
        STAMP_DIR       ${CJSON_STAMP_DIR}

        CMAKE_ARGS
            -DCMAKE_INSTALL_PREFIX=${CJSON_INSTALL_DIR}
            -DCMAKE_GENERATOR=${CMAKE_GENERATOR}
            -DCMAKE_BUILD_TYPE=${CMAKE_BUILD_TYPE}
            -DCMAKE_TOOLCHAIN_FILE=${CMAKE_TOOLCHAIN_FILE}
            -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
            -DCMAKE_POLICY_VERSION_MINIMUM=3.10
            -DENABLE_CJSON_TEST=OFF
            -DENABLE_CUSTOM_COMPILER_FLAGS=OFF

        UPDATE_COMMAND ""
    )
endif()

# cJSON 上游把 install(EXPORT ...) 的 DESTINATION 写成绝对路径（CMAKE_INSTALL_FULL_LIBDIR/
# FULL_INCLUDEDIR），导出的 CMake 包配置会把构建机路径写死，换目录后 find_package(cJSON CONFIG)
# 直接失败。install 之后改写一次，让它变成按自身位置推导（幂等，详见 cjson_relocatable.cmake）。
ExternalProject_Add_Step(${CJSON_NAME} cjson_relocatable_config
    DEPENDEES install
    COMMENT "Patching cJSON CMake package config to be relocatable"
    COMMAND ${CMAKE_COMMAND}
            -DCJSON_INSTALL_DIR=${CJSON_INSTALL_DIR}
            -P ${CMAKE_CURRENT_LIST_DIR}/cjson_relocatable.cmake
    VERBATIM
)
