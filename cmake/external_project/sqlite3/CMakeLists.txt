# SQLite amalgamation 的构建驱动（属于本仓库，不是上游源码）。
#
# 为什么需要这个文件：SQLite 上游不提供 CMake 工程，外部只发布 pre-built amalgamation
# （sqlite3.c + sqlite3.h + sqlite3ext.h）。cmake/external_project/sqlite3.cmake 在解压/确认
# 源码之后，用
#   cmake -S <本目录> -B <build> -DSQLITE3_SOURCE_DIR=<amalgamation 目录>
# 调它，由这里负责用同一份 sqlite3.c 编出静态库、动态库和 sqlite3 命令行并安装。
#
# 产物（<install>/sqlite3）：
#   include/sqlite3.h、include/sqlite3ext.h
#   lib/sqlite3.lib|libsqlite3.dll.a|libsqlite3.so|libsqlite3.dylib  动态库导入库/共享库
#   bin/sqlite3.dll                       Windows 动态库（Linux/macOS 为 lib/libsqlite3.so*、lib/libsqlite3.dylib）
#   lib/libsqlite3.lib|libsqlite3_static.a  静态库（刻意让出 sqlite3 这个名字，默认不命中）
#   bin/sqlite3[.exe]                     命令行（静态链接，不依赖 dll）
# 消费方式：根目录接入脚本已把 <pkg> 加进 CMAKE_PREFIX_PATH，消费方直接
#   find_package(SQLite3 REQUIRED)      # CMake 自带 FindSQLite3（MODULE 模式），默认命中动态库
#   target_link_libraries(app PRIVATE SQLite3::SQLite3)   # CMake < 4.3 用 SQLite::SQLite3
# 要静态链接时用接入脚本导出的 ThirdPartyBuild::sqlite3_static。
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
# 输出名刻意避开 sqlite3：FindSQLite3 用 find_library(NAMES sqlite3 sqlite) 按文件名找库，
# 默认应该命中动态库（导入库），静态库要带一个只有接入脚本才知道的名字。
#   MSVC：静态 libsqlite3.lib（导入库仍叫 sqlite3.lib，find_library 不会搜 libsqlite3.lib）；
#   其他平台：文件名自带 lib 前缀，故用 sqlite3_static → libsqlite3_static.a，
#             也不会被 find_library(sqlite3) 命中。
if (MSVC)
    set(_sqlite3_static_output_name "libsqlite3")
else()
    set(_sqlite3_static_output_name "sqlite3_static")
endif()
set_target_properties(sqlite3 PROPERTIES
    POSITION_INDEPENDENT_CODE ON
    OUTPUT_NAME ${_sqlite3_static_output_name})

# 动态库：同一份 sqlite3.c 再编一遍。Windows 上用 WINDOWS_EXPORT_ALL_SYMBOLS 让 CMake 生成 .def
# 导出全部符号（等价于官方 Makefile.msc 的 SQLITE_API=__declspec(dllexport)，但不用改宏），
# MinGW/MSVC 都适用；Linux/macOS 不需要额外处理。
add_library(sqlite3_shared SHARED "${_sqlite3_c_file}")
target_include_directories(sqlite3_shared PUBLIC
    $<BUILD_INTERFACE:${_sqlite3_src_dir}>
    $<INSTALL_INTERFACE:include>)
target_compile_definitions(sqlite3_shared PRIVATE
    SQLITE_THREADSAFE=1
    SQLITE_DQS=0)
set_target_properties(sqlite3_shared PROPERTIES
    OUTPUT_NAME sqlite3
    # 导入库保持默认名 sqlite3.lib（MSVC）/ libsqlite3.dll.a（MinGW），
    # 这样 find_package(SQLite3) 默认命中动态库（动态优先的既定选择）；
    # 静态库已改名为 libsqlite3.lib / libsqlite3_static.a，不会与之冲突。
    WINDOWS_EXPORT_ALL_SYMBOLS ON)

# 命令行：官方 amalgamation 自带 shell.c，直接和静态库链成独立可执行文件（不依赖 dll）。
set(_sqlite3_install_targets sqlite3 sqlite3_shared)
if (EXISTS "${_sqlite3_src_dir}/shell.c")
    add_executable(sqlite3_shell "${_sqlite3_src_dir}/shell.c")
    target_link_libraries(sqlite3_shell PRIVATE sqlite3)
    set_target_properties(sqlite3_shell PROPERTIES OUTPUT_NAME sqlite3)
    list(APPEND _sqlite3_install_targets sqlite3_shell)
else()
    message(STATUS "sqlite3: shell.c not found, skip building the sqlite3 CLI.")
endif()

# Linux 上 sqlite3 用到 dlopen 与 pthread（加载扩展 / 串行化模式），静态库与可执行文件都要带上。
if (UNIX)
    find_package(Threads REQUIRED)
    target_link_libraries(sqlite3 INTERFACE ${CMAKE_DL_LIBS} Threads::Threads)
    target_link_libraries(sqlite3_shared PRIVATE ${CMAKE_DL_LIBS} Threads::Threads)
    if (TARGET sqlite3_shell)
        target_link_libraries(sqlite3_shell PRIVATE ${CMAKE_DL_LIBS} Threads::Threads)
    endif()
endif()

include(GNUInstallDirs)

# 布局：
#   lib/sqlite3.lib（MSVC 导入库）|libsqlite3.dll.a（MinGW）|libsqlite3.so*（ELF）|libsqlite3.dylib（Mach-O）
#   bin/sqlite3.dll（Windows 动态库，按 target 类型自动落到 RUNTIME）
#   lib/libsqlite3.lib（MSVC 静态库）|lib/libsqlite3_static.a（其他平台静态库）
#   bin/sqlite3(.exe)（命令行）
install(TARGETS ${_sqlite3_install_targets}
    RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
    LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}
    ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR})

# sqlite3ext.h 是加载扩展（sqlite3_load_extension）时写虚表用的头文件，官方包里一起发布，
# 不存在时跳过，避免因上游打包差异导致 install 阶段失败。
set(_sqlite3_headers "${_sqlite3_h_file}")
if (EXISTS "${_sqlite3_src_dir}/sqlite3ext.h")
    list(APPEND _sqlite3_headers "${_sqlite3_src_dir}/sqlite3ext.h")
endif()
install(FILES ${_sqlite3_headers} DESTINATION ${CMAKE_INSTALL_INCLUDEDIR})
