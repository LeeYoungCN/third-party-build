cmake_minimum_required(VERSION 3.14)
project(third_party_build_consumer LANGUAGES C CXX)

# 消费方工程：不含任何三方库源码，全部依赖来自 TPB_ACCESS_DIR 指向的交付目录。
# TPB_ACCESS_DIR 是外层接入脚本所在目录（本仓的 release/cmake/，或压缩包解压后的
# third_party/cmake/），由它按消费方的编译器推断预设并 include <preset>/cmake/ 里的内层脚本。
#
# 单独跑：
#   cmake -S test/consumer -B out/smoke/consumer -G Ninja -DTPB_ACCESS_DIR=<repo>/release/cmake
#   cmake --build out/smoke/consumer -j
#   ctest --test-dir out/smoke/consumer --output-on-failure
if (NOT TPB_ACCESS_DIR)
    message(FATAL_ERROR
        "TPB_ACCESS_DIR 必须指向包含 ThirdPartyBuildConfig.cmake 的目录，例如 <repo>/release/cmake")
endif()
include("${TPB_ACCESS_DIR}/ThirdPartyBuildConfig.cmake")

find_package(cJSON CONFIG REQUIRED)
find_package(GTest CONFIG REQUIRED)
find_package(SQLite3 CONFIG REQUIRED)

if (MSVC)
    # 源文件带中文注释（UTF-8 无 BOM），MSVC 默认按系统 ANSI 代码页解析，
    # 中文注释行尾的字节可能被当作续行/吞掉下一行，导致莫名其妙的语法错误。
    add_compile_options(/utf-8)
endif()

set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")

# 一个可执行文件覆盖三个库：gtest 既是测试框架也是被测目标之一。
add_executable(smoke_test smoke_test.cpp)
target_link_libraries(smoke_test PRIVATE cjson SQLite3::SQLite3 GTest::gtest_main)

enable_testing()
add_test(NAME smoke_test COMMAND smoke_test)

# 构建期：把 cjson/sqlite3 的 dll 拷到 exe 旁边（验证运行时部署函数）。
third_party_build_deploy_runtime_libraries(smoke_test)

# 安装期：验证安装后 exe 在任意 CWD 下都能跑（不靠 release/ 目录或 PATH）。
include(GNUInstallDirs)
install(TARGETS smoke_test RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
third_party_build_install_runtime_libraries(${CMAKE_INSTALL_BINDIR} cjson sqlite3)
