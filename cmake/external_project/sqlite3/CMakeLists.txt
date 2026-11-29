# SQLite amalgamation 的构建驱动（属于本仓库，不是上游源码）。
#
# 为什么需要这个文件：SQLite 上游不提供 CMake 工程，外部只发布 pre-built amalgamation
# （sqlite3.c + sqlite3.h + sqlite3ext.h）。cmake/external_project/sqlite3.cmake 在解压/确认
# 源码之后，用
#   cmake -S <本目录> -B <build> -DSQLITE3_SOURCE_DIR=<amalgamation 目录>
# 调它，由这里负责把一个 sqlite3.c 编译成静态库并安装。
#
# 产物（<install>/sqlite3）：include/sqlite3.h、include/sqlite3ext.h、lib/sqlite3.lib|libsqlite3.a
# 消费方式：根目录接入脚本已把 <pkg> 加进 CMAKE_PREFIX_PATH，消费方直接
#   find_package(SQLite3 REQUIRED)      # CMake 自带 FindSQLite3（MODULE 模式）
#   target_link_libraries(app PRIVATE SQLite3::SQLite3)   # CMake < 4.3 用 SQLite::SQLite3
cmake_minimum_required(VERSION 3.14)

project(sqlite3 C)

if (NOT SQLITE3_SOURCE_DIR)
    message(FATAL_ERROR "sqlite3: SQLITE3_SOURCE_DIR is required (path to the amalgamation sources).")
endif()

# 手工传 -DSQLITE3_SOURCE_DIR=C:\... 时路径里是反斜杠，直接进 install(FILES ...) 会让生成的
# cmake_install.cmake 出现非法转义（如 `\U`），所以统一先转成 CMake 风格的正斜杠。
file(TO_CMAKE_PATH "${SQLITE3_SOURCE_DIR}" SQLITE3_SOURCE_DIR)

# 官方 zip 解压后是 sqlite-amalgamation-<code>/ 单层目录，这里对"多一层目录"和"文件平铺"两种
# 布局都接受（ExternalProject 不会替我们剥掉这一层）。
file(GLOB _sqlite3_c_files
    "${SQLITE3_SOURCE_DIR}/sqlite3.c"
    "${SQLITE3_SOURCE_DIR}/*/sqlite3.c")
file(GLOB _sqlite3_h_files
    "${SQLITE3_SOURCE_DIR}/sqlite3.h"
    "${SQLITE3_SOURCE_DIR}/*/sqlite3.h")
if (NOT _sqlite3_c_files OR NOT _sqlite3_h_files)
    message(FATAL_ERROR "sqlite3: sqlite3.c / sqlite3.h not found under [${SQLITE3_SOURCE_DIR}].")
endif()
list(GET _sqlite3_c_files 0 _sqlite3_c_file)
list(GET _sqlite3_h_files 0 _sqlite3_h_file)
get_filename_component(_sqlite3_src_dir "${_sqlite3_c_file}" DIRECTORY)

add_library(sqlite3 STATIC "${_sqlite3_c_file}")
add_library(SQLite::SQLite3 ALIAS sqlite3)

target_include_directories(sqlite3 PUBLIC
    $<BUILD_INTERFACE:${_sqlite3_src_dir}>
    $<INSTALL_INTERFACE:include>)

# 只钉住两个会改变行为/ABI 的编译选项，其余保持 SQLite 默认值，尽量贴近"官方 amalgamation
# 直接编进应用"的语义：
#   SQLITE_THREADSAFE=1 串行化模式（默认值，显式写出是为了产物可复现）；
#   SQLITE_DQS=0        禁用双引号字符串字面量，避免踩 SQL 标准兼容性坑（3.29 起的推荐值）。
# 不开任何 SQLITE_OMIT_* / SQLITE_ENABLE_*：这些会改变可用 API 和文件行为，应由消费方
# 明确要求后再加，否则"包里的 SQLite"和"消费方预期的 SQLite"会悄悄不一致。
target_compile_definitions(sqlite3 PRIVATE
    SQLITE_THREADSAFE=1
    SQLITE_DQS=0)

# 静态库要能被链进共享库/可执行文件，Linux/macOS 上必须带 PIC。
set_target_properties(sqlite3 PROPERTIES
    POSITION_INDEPENDENT_CODE ON
    OUTPUT_NAME sqlite3)

include(GNUInstallDirs)

install(TARGETS sqlite3
    ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR})

# sqlite3ext.h 是加载扩展（sqlite3_load_extension）时写虚表用的头文件，官方包里一起发布，
# 不存在时跳过，避免因上游打包差异导致 install 阶段失败。
set(_sqlite3_headers "${_sqlite3_h_file}")
if (EXISTS "${_sqlite3_src_dir}/sqlite3ext.h")
    list(APPEND _sqlite3_headers "${_sqlite3_src_dir}/sqlite3ext.h")
endif()
install(FILES ${_sqlite3_headers} DESTINATION ${CMAKE_INSTALL_INCLUDEDIR})
