include(ProcessorCount)
ProcessorCount(CPU_CORES)

if(CPU_CORES EQUAL 0)
    set(CPU_CORES 1)
endif()

# 生成 <build>/third_party_build.conf；script/cmake_tools.sh 的 init_cmake_env()
# 会 source 它回填构建参数。键名用 `cmake_*` 风格，便于 shell 侧统一处理。
set(BUILD_CONFIG_FILE ${CMAKE_BINARY_DIR}/third_party_build.conf)
set(BUILD_CONFIG_SRC  ${CMAKE_CURRENT_LIST_DIR}/build_config.conf.in)

# 直接 cmake -S/-B 手工配置时没有 -DENV_PARAM_FILE，给个空默认值，
# 免得多余的 shell 变量在脚本里被清空。
if (NOT DEFINED ENV_PARAM_FILE)
    set(ENV_PARAM_FILE "")
endif()

configure_file(
    "${BUILD_CONFIG_SRC}"
    "${BUILD_CONFIG_FILE}"
)

function(third_party_build_summary_print key value)
    string(LENGTH "${key}" _key_len)
    math(EXPR _padding "40 - ${_key_len}")
    if (_padding LESS 1)
        set(_padding 1)
    endif()
    string(REPEAT " " ${_padding} _spaces)
    message(STATUS "${key}:${_spaces}${value}")
endfunction()

message(STATUS "===== ThirdPartyBuild configure =====")

# 工程版本
third_party_build_summary_print(THIRD_PARTY_BUILD_VERSION     "${THIRD_PARTY_BUILD_VERSION}")

# 构建配置
third_party_build_summary_print(CMAKE_PRESET          "${CMAKE_PRESET}")
third_party_build_summary_print(CMAKE_BUILD_TYPE      "${CMAKE_BUILD_TYPE}")
third_party_build_summary_print(CMAKE_GENERATOR       "${CMAKE_GENERATOR}")
third_party_build_summary_print(CMAKE_TOOLCHAIN_FILE  "${CMAKE_TOOLCHAIN_FILE}")
third_party_build_summary_print(ENV_PARAM_FILE        "${ENV_PARAM_FILE}")
third_party_build_summary_print(BUILD_CONFIG_FILE     "${BUILD_CONFIG_FILE}")

# 三方仓
third_party_build_summary_print(THIRD_PARTY_BUILD_EXTERNAL_PROJECTS "${THIRD_PARTY_BUILD_EXTERNAL_PROJECTS}")

# 路径
third_party_build_summary_print(PROJECT_SOURCE_DIR    "${PROJECT_SOURCE_DIR}")
third_party_build_summary_print(CMAKE_BINARY_DIR      "${CMAKE_BINARY_DIR}")
third_party_build_summary_print(CMAKE_INSTALL_PREFIX  "${CMAKE_INSTALL_PREFIX}")
third_party_build_summary_print(EXTERNAL_CODE_DIR     "${EXTERNAL_CODE_DIR}")
third_party_build_summary_print(EXTERNAL_ROOT_DIR     "${EXTERNAL_ROOT_DIR}")
third_party_build_summary_print(EXTERNAL_INSTALL_DIR  "${EXTERNAL_INSTALL_DIR}")

# 平台
third_party_build_summary_print(CMAKE_SYSTEM_NAME     "${CMAKE_SYSTEM_NAME}")
third_party_build_summary_print(CMAKE_SYSTEM_PROCESSOR "${CMAKE_SYSTEM_PROCESSOR}")
third_party_build_summary_print(CMAKE_SIZEOF_VOID_P   "${CMAKE_SIZEOF_VOID_P}")
third_party_build_summary_print(CPU_CORES             "${CPU_CORES}")
third_party_build_summary_print(CMAKE_VERSION         "${CMAKE_VERSION}")

# 编译器
third_party_build_summary_print(CMAKE_C_COMPILER      "${CMAKE_C_COMPILER}")
third_party_build_summary_print(CMAKE_C_COMPILER_ID   "${CMAKE_C_COMPILER_ID}")
third_party_build_summary_print(CMAKE_C_COMPILER_VERSION "${CMAKE_C_COMPILER_VERSION}")
third_party_build_summary_print(CMAKE_C_COMPILER_FRONTEND_VARIANT "${CMAKE_C_COMPILER_FRONTEND_VARIANT}")
third_party_build_summary_print(CMAKE_CXX_COMPILER    "${CMAKE_CXX_COMPILER}")
third_party_build_summary_print(CMAKE_CXX_COMPILER_ID "${CMAKE_CXX_COMPILER_ID}")
third_party_build_summary_print(CMAKE_CXX_COMPILER_VERSION "${CMAKE_CXX_COMPILER_VERSION}")
third_party_build_summary_print(CMAKE_CXX_COMPILER_FRONTEND_VARIANT "${CMAKE_CXX_COMPILER_FRONTEND_VARIANT}")

# 编译/链接选项
third_party_build_summary_print(CMAKE_C_FLAGS         "${CMAKE_C_FLAGS}")
third_party_build_summary_print(CMAKE_C_FLAGS_DEBUG   "${CMAKE_C_FLAGS_DEBUG}")
third_party_build_summary_print(CMAKE_C_FLAGS_RELEASE "${CMAKE_C_FLAGS_RELEASE}")
third_party_build_summary_print(CMAKE_CXX_FLAGS       "${CMAKE_CXX_FLAGS}")
third_party_build_summary_print(CMAKE_CXX_FLAGS_DEBUG "${CMAKE_CXX_FLAGS_DEBUG}")
third_party_build_summary_print(CMAKE_CXX_FLAGS_RELEASE "${CMAKE_CXX_FLAGS_RELEASE}")
third_party_build_summary_print(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS}")
