# 更新日志

版本号写在 `CMakeLists.txt` 的 `set(THIRD_PARTY_BUILD_VERSION "x.y.z")`，发版时打同名 tag（`vx.y.z`）；
CI 会校验 tag 与版本号一致。

> 命名说明：1.2.0 起工程名统一为 **ThirdPartyBuild**，变量族为 `THIRD_PARTY_BUILD_*`，接入脚本为
> `ThirdPartyBuildConfig.cmake`。2026-11-29 起仓库目录名与 GitHub 仓库名已从 `third_lib` 改为
> `third-party-build`。本文件历史条目中已删除的旧文件/旧 target/旧变量仍按当时的名字书写
> （`third_lib.cmake`、`third_lib::cjson` 等）。

## [1.6.0] - 2026-12-19

### 变更

- MinGW 工具链切换为 MSYS2 UCRT64：`script/load_mingw_env.sh` 改指 `/D/ProgramFiles/msys2/ucrt64`；
  CI 安装 `mingw-w64-ucrt-x86_64-{gcc,make}`，PATH 改用 `C:\msys64\ucrt64\bin`。
  UCRT64 与旧的 mingw64 工具链 CRT（UCRT vs MSVCRT）不兼容，已有的 `release/win_mingw_release` 产物需用
  UCRT64 重新构建。
- `script/cmake_tools.sh` 的 `win_mingw_*` / `win_clang_mingw_*` 分支加载 `load_mingw_env.sh`，
  修复本地构建/测试未把 `ucrt64/bin` 加入 PATH 的问题。
- CI 的 `win_mingw_release` 开启消费端冒烟测试（UCRT64 运行时目录已写入 `GITHUB_PATH`）。

## [1.5.0] - 2026-12-06

### 变更

- 交付根从 `release/<preset>` 改为 `release/`：`CMAKE_INSTALL_PREFIX` 默认值是 `release`，
  每个三方仓仍装到 `release/<preset>/<repo>`（`EXTERNAL_INSTALL_DIR = <prefix>/<preset>`），
  `CMakePresets.json` 的 `installDir` 同步；旧构建树里的旧默认值会被自动覆盖。
- 接入脚本拆成两层：外层 `cmake/config/ThirdPartyBuildConfig.cmake` 只负责路由（推断预设 → 定位
  `release/<preset>/` → include 内层），内层模板 `cmake/config/preset/ThirdPartyBuildConfig.cmake`
  负责版本号、`CMAKE_PREFIX_PATH` 与运行时部署函数。`cmake --install` 一次写出
  `release/cmake/`（外层 + `preset_info.cmake`）与 `release/<preset>/cmake/`（内层，版本已替换）。
- 外层不再兼容 1.3.0 的“包根”布局（那时没有内层脚本）：现在包目录里缺
  `cmake/ThirdPartyBuildConfig.cmake` 直接报错，提示用 install 生成的或 Release 下载的 `<preset>/` 目录。
- 删除 `script/refresh_config_file.sh`（旧“每预设一份 cmake/”时代的遗留）：接入脚本改由
  `cmake --install` 产出，`script/package.sh` 打外层两份时直接取源码树。
- `script/cmake_tools.sh` 的 `--install` 传 `-DCMAKE_INSTALL_PREFIX=release`；`--clean=install/all`
  仍只删 `release/<preset>`，`release/cmake/` 是共享的、不单独删。
- `README.md`、`docs/usage.md` 的目录结构、安装前缀、接入说明同步。
- 新增 `test/consumer/` 消费端冒烟测试（独立 CMake 工程，gtest 写用例）：验证交付目录能被
  `find_package`、头文件/导入库能链接、运行时 dll 能部署、安装后的 exe 在无关 CWD 下能跑；
  `CMakePresets.json` 为每个 configure preset 新增 `<configurePreset>_ctest` test preset，
  用 `ctest --preset <configurePreset>_ctest` 驱动（如 `win_msvc_x64_debug_ctest`）。
  选项 `THIRD_PARTY_BUILD_ENABLE_CONSUMER_TEST` 默认 `OFF`，由 `CMakePresets.json` 的
  `project_base` 设为 `ON`（`cmake --preset` 日常开发与 CI 都走 preset）。
- CI 在 `cmake --install` 之后增加消费端冒烟测试步骤（`smoke: true` 的矩阵项），
  MinGW 项因 runner 上没有 MSYS2 运行时 dll 暂不开启。

### 升级注意

- 消费方要把接入脚本**整目录**拷成 `third_party/cmake/`（`ThirdPartyBuildConfig.cmake` + `preset_info.cmake`），
  只拷外层一个文件会 `FATAL_ERROR`。
- 1.3.0 的“包根”布局（`third_party/` 下直接是 `cjson/`、`googletest/`、`sqlite3/`）不再支持，需要改用
  `third_party/<preset>/` 的包目录。
- `cmake --install` 的默认前缀从 `release/<preset>` 改为 `release`，脚本里写死旧前缀的地方要跟着改。

## [1.4.0] - 2026-12-06

**破坏性变更**：4 个 MSVC 预设统一加 `win_` 前缀（`msvc_*` → `win_msvc_*`），与 Origin 侧的预设名对齐。
Origin 按 preset 名下载 `third_party_build-<preset>-<tag>.zip`，因此本版 Release 附件名、
`release/<preset>` 目录名、路由脚本选中的包路径都随之变化。

### 变更

- 预设：`msvc_base` → `win_msvc_base`，`msvc_{x64,x86}_{debug,release}` →
  `win_msvc_{x64,x86}_{debug,release}`，buildPreset 同步为 `win_msvc_*_build`；displayName 加 `Win ` 前缀。
  `win_clang_*`、`win_mingw_*`、`linux_*`、`darwin_*` 不变。
- `cmake/config/ThirdPartyBuildConfig.cmake`：MSVC 族名改为 `win_msvc_x64` / `win_msvc_x86`，
  MSVC ABI 判断改为 `^win_msvc_`（`release/cmake/` 下的副本由 `script/refresh_config_file.sh` 重新生成）。
- `cmake/preset_info.cmake`：无 `CMAKE_PRESET` 时推断出的预设名同步为 `win_msvc_*`，保证与
  `CMakePresets.json` 和 `release/<preset>` 目录名一致；构建类型归一为 `_debug`/`_release`。
  非 MSVC ABI 族（`win_mingw_*`、`win_clang_mingw`、`linux_*`、`darwin_*`）的发布物只有 release，
  接入脚本在 `*_debug` 目录不存在时退回同族 `*_release`（只退一次，MSVC ABI 族不退）。
- CI 矩阵（4 个 MSVC 项）、`script/cmake_tools.sh` 的默认预设/preset 数组/`case` 分支、
  `script/package.sh`、`script/update_release.sh` 的 preset 数组同步。
- `README.md`、`docs/usage.md` 的示例、预设表、路由说明同步；包名示例改为实际的
  `third_party_build-<preset>-<tag>.zip` 格式。
- 脚本：`script/load_msvc_env.sh` 精简为只导出 `PATH/INCLUDE/LIB`（写死本机 VS/MSVC/SDK 版本，
  不再跑 `vswhere`）；新增 `script/load_msvc_env.ps1`（`vswhere` + `vcvarsall.bat`，仅本地 PowerShell）
  与 `script/load_mingw_env.sh`（把 `msys2/mingw64/bin` 加到 PATH）。
- `cmake/config/ThirdPartyBuildConfig.cmake` 重写为纯路由（341 → 129 行，其中 ~85 行是原有的运行时
  部署函数，路由本身约 25 行）：
  - **不读任何输入，只做一层路由**：`<third_party>/cmake/` → `<third_party>/<preset>`；该目录不存在
    直接 `FATAL_ERROR`，没有回退、不去相邻目录猜；不再支持 `THIRD_PARTY_BUILD_ROOT` /
    `CMAKE_THIRD_PARTY_PATH` / `THIRD_PARTY_BUILD_PRESET` 覆盖，也没有候选枚举；判断只看一个预设目录
    在不在，不枚举包名（包里删掉某个包不影响）；
  - **兼容 1.3.0 的包布局**：脚本上一级目录里直接就有任一包目录（`cjson/`、`googletest/`、`sqlite3/`）时，
    认定该目录就是包根，不推断预设、直接使用（`THIRD_PARTY_BUILD_PRESET` 为空）——老压缩包解压到
    `<preset>/` 的姿势仍然可用；
  - 预设名推断复用 `cmake/preset_info.cmake` 的同一份实现（`third_party_build_preset_name()` 函数，
    本仓构建与消费方共用），并统一 `Debug → _debug`、其余 → `_release`；
  - 三个包的 `<root>/{cjson,googletest,sqlite3}` 无条件加进 `CMAKE_PREFIX_PATH`，不逐个 `EXISTS`
    校验，也不维护 `THIRD_PARTY_BUILD_AVAILABLE_PACKAGES`、不在空目录时提前 `FATAL_ERROR`
    （包缺失的报错由 `find_package` 给出，并列出它找过的路径）；
  - 部署函数 `third_party_build_deploy_runtime_libraries()` /
    `third_party_build_install_runtime_libraries()` 行为不变。
- **压缩包布局变化**：`script/package.sh` 现在把预设目录放到包内 `<preset>/` 下，与接入脚本要求一致；
  压缩包顶层是 `<preset>/` + `cmake/` + `USAGE.md`，解压到消费方 `third_party/` 即可直接 include，
  不再解压到 `third_party/<preset>/`。
- 接入目录变成两份文件：`release/cmake/ThirdPartyBuildConfig.cmake` + `release/cmake/preset_info.cmake`
  （`script/refresh_config_file.sh` 生成，`script/package.sh` 打包时一并注入 zip 顶层 `cmake/`）。
  消费方改成整目录拷成 `third_party/cmake/` 后 `include`，不再需要设根目录变量。

### 升级注意

- 下游（Origin）需把 pin 的 ThirdPartyBuild 版本升到 `v1.4.0`，并改用 `win_msvc_*` 预设名；
  旧的 `release/msvc_*`、`out/build/msvc_*`、`out/external/msvc_*` 目录不会被自动识别，可手动删除。
- 同一 preset 目录名在 Debug/Release 之间仍不可互换（MSVC ABI 护栏不变）。
- 消费方接入方式变化：不再支持 `-DTHIRD_PARTY_BUILD_ROOT=` / `-DTHIRD_PARTY_BUILD_PRESET=` /
  `CMAKE_THIRD_PARTY_PATH`。旧写法 `set(THIRD_PARTY_BUILD_ROOT ...)` + include 仍能用，但那个变量只是
  用来拼 include 路径，脚本自己不看它；要换包就换构建类型。

## [1.3.0] - 2026-11-29

新增 sqlite3（静态库 + 动态库 + 命令行），并保持预编译产物 + manifest 的发布方式不变。

### 新增

- **sqlite3 `3.54.1`**：上游没有 CMake 工程、没有语义化 tag，因此取官方
  amalgamation（`sqlite-amalgamation-3540100.zip`），由仓库内驱动工程
  `cmake/external_project/sqlite3/CMakeLists.txt` 一次编出三样产物：
  - 动态库 `sqlite3_shared` → Windows `bin/sqlite3.dll` + 导入库 `lib/sqlite3.lib`，
    MinGW `lib/libsqlite3.dll.a`，Linux `lib/libsqlite3.so*`，macOS `lib/libsqlite3.dylib`
    （MSVC/MinGW 通用 `WINDOWS_EXPORT_ALL_SYMBOLS`，不用官方 `SQLITE_API` 宏）；
  - 静态库 `sqlite3` → `lib/sqlite3_static.lib`（MinGW/Linux/macOS 为 `lib/libsqlite3_static.a`）；
  - 命令行 `sqlite3_shell` → `bin/sqlite3[.exe]`，静态链接，源码目录没有 `shell.c` 时跳过。
  导入库保持 `sqlite3` 这个名字，静态库统一加 `_static` 后缀，让 CMake 自带 `FindSQLite3` 的
  `find_library(NAMES sqlite3 sqlite)` 默认命中动态库（与 cJSON 一致的“动态默认”）。
  下载包用 `SQLITE3_URL_HASH` 钉死 SHA256
  （`0a9c8e34352dad46006aa82836d5383bff9dc6bc9ce5a60553c05aa30e6ad1f9`；sqlite.org 只发布
  SHA3-256，而 CMake `URL_HASH` 不支持 SHA3，所以这个值是自己算的）。编译选项只固定
  `SQLITE_THREADSAFE=1`、`SQLITE_DQS=0`，不开任何 `SQLITE_OMIT_*`/`SQLITE_ENABLE_*`。
- 接入方式：sqlite3 包自带两个 CMake 包配置，装在 `lib/cmake/SQLite3/` 与 `lib/cmake/SQLite3Static/`，
  把 `<preset>/sqlite3` 加进 `CMAKE_PREFIX_PATH` 后即可用（不需要 include 外层路由脚本）：
  `find_package(SQLite3 CONFIG REQUIRED)` → `SQLite3::SQLite3`（动态，target 带
  `IMPORTED_IMPLIB` + dll 路径，`$<TARGET_RUNTIME_DLLS>` 可用）；
  `find_package(SQLite3Static CONFIG REQUIRED)` → `SQLite3::SQLite3Static`（静态，Linux/macOS
  自动带 `dl`/`pthread`）。不加 `CONFIG` 时仍走 CMake 自带的 `FindSQLite3`，默认命中动态库。
  路由脚本 `ThirdPartyBuildConfig.cmake` 只负责挑预设和追加 `CMAKE_PREFIX_PATH`，不再导出
  `ThirdPartyBuild::sqlite3_static`（sqlite3 专属逻辑全部留在 sqlite3 包里）。
- 本地源码例外：sqlite3 的分支判据是 `code/sqlite3/sqlite3.c`（解压后的 amalgamation），
  不是 `<repo>/CMakeLists.txt`；存在时离线编译，不下载。
- `script/package.sh`：manifest 的 `packages` 增加 `sqlite3`，版本从
  `sqlite3/include/sqlite3.h` 的 `#define SQLITE_VERSION` 读取；完整性检查把 `sqlite3/` 加入必需目录。
  `bin/` 与 `lib/` 下的 dll/exe/导入库由现有 `library_files` 逻辑自动进 manifest，无需另改。
- CI：`Verify pinned dependency versions` 增加 sqlite3 的 pin 与产物头文件版本比对，并确认
  `bin/sqlite3[.exe]`、动态库、静态库（`sqlite3_static.lib`/`libsqlite3_static.a`）、两个包配置
  （`lib/cmake/SQLite3/`、`lib/cmake/SQLite3Static/` 下的 `*Config.cmake` 与 `*ConfigVersion.cmake`）存在，
  `sqlite3 --version` 与 pin 一致；MSVC 预设额外用 `grep -aq "sqlite3.dll" lib/sqlite3.lib`
  确认 `lib/sqlite3.lib` 仍是导入库（静态库命名策略失效时立刻失败）；
  `Verify manifest against pins` 增加 sqlite3 版本核对；Release 正文的升级注意补 sqlite3 一条。
- `ThirdPartyBuildConfig.cmake` 新增运行时库部署辅助函数：
  `third_party_build_deploy_runtime_libraries(<target> [<pkg>...])`（构建后把 dll 拷到 target 输出目录）与
  `third_party_build_install_runtime_libraries(<destination> [<pkg>...])`（安装时拷到指定目录）。
  不带包名 = 当前预设下全部包；只按后缀收集（`*.dll` / `*.so*` / `*.dylib`），不会把同目录的
  `sqlite3.exe`（命令行）、`sqlite3.lib`、`*.a` 带进去。链 cJSON（只有动态库）的消费方现在一行即可完成
  app-local 部署，不必自己拼 `<preset>/<pkg>/bin` 路径。

### 变更

- `ThirdPartyBuildConfig.cmake` 里的包清单抽成 `_third_party_build_package_names`
  （`cjson googletest sqlite3`），预设候选判据、缺包报错文案、`CMAKE_PREFIX_PATH` 追加统一由它推导，
  后续再加库只需改这一处与 `CMakeLists.txt` 的 `THIRD_PARTY_BUILD_EXTERNAL_PROJECTS`。
- **中间产物目录收拢（破坏性，仅影响本地构建缓存）**：三方仓的 build/prefix/stamp 从
  `stamp/<preset>/<repo>`、`out/external_build/<preset>/<repo>`、`out/external_prefix/<preset>/<repo>`
  统一成 `out/external/<preset>/<repo>/{build,prefix,stamp}`，按仓库收拢；本工程自己的构建目录仍是
  `out/build/<preset>`，两者不混。旧目录可以直接删掉（都是可再生成的中间状态），首次配置会按新路径重建。
  `script/cmake_tools.sh` 的清理档位新增 `--clean=external`（删某个预设的三方仓状态），
  `--clean=all` 现在也会删 `out/external/<preset>`。
- 版本号 `1.2.0` → `1.3.0`。

### 修复

- 跨平台 CI 的三处失败（v1.3.0 首次 tag 构建暴露）：
  - macOS 自带 BSD sed 不认 BRE 里的 `\+`（GNU 扩展），sqlite3 版本提取结果为空。`Verify pinned
    dependency versions` 与 `script/package.sh` 的 `read_header_version()` 都改用 `sed -E`
    （ERE 的 `[[:space:]]+`），否则 macOS 上 manifest 还会写出 `"sqlite3": "unknown"`。
  - MinGW 的 CMake 给 DLL 加 `lib` 前缀，实际产物是 `bin/libsqlite3.dll`；共享库存在性检查补上
    这个文件名（导入库 `lib/libsqlite3.dll.a` 的检查原本就是对的）。
  - Linux 上 `shell.c` 用到 `ceil()`/`floor()`，需要 libm：`sqlite3_shell` 在非 Apple 的 UNIX 上
    补链 `m`（macOS 的 libm 在 libSystem 里、MinGW 走 msvcrt，都不需要）。
- MSVC 下并行构建 sqlite3 时偶发 `LNK1201: 写入程序数据库 sqlite3.pdb 时出错`：动态库与命令行
  都叫 `sqlite3`（产物 `bin/sqlite3.dll` / `bin/sqlite3.exe`），CMake 默认把链接 PDB 也命名成
  `<OUTPUT_NAME>.pdb`，两个 target 在同一构建目录里抢同名 pdb。现在给它们显式设置
  `PDB_NAME sqlite3_shared` / `PDB_NAME sqlite3_shell`，产物名不变。

### 升级注意

- 新版本包内多一个 `sqlite3/` 目录（动态库（默认）+ 静态库 + 命令行）；只用 googletest/cJSON 的消费方不受影响，
  `ThirdPartyBuildConfig.cmake` 会把三个目录都加进 `CMAKE_PREFIX_PATH`。
- 需要 sqlite3 时把 `<preset>/sqlite3` 加进 `CMAKE_PREFIX_PATH`（或照旧 include 接入脚本），
  `find_package(SQLite3 CONFIG REQUIRED)` 拿动态库、`find_package(SQLite3Static CONFIG REQUIRED)`
  拿静态库；**默认动态链接**，记得用 `third_party_build_deploy_runtime_libraries()` 把 `sqlite3.dll`
  部署到 exe 旁边。旧的 `ThirdPartyBuild::sqlite3_static` 已移除。

## [1.2.0] - 2026-11-29

按业界做法收敛“出包 + 消费”两层：预编译产物不再进版本库，打包附带可校验的 manifest 与校验和。

### 变更（含破坏性）

- **工程名统一为 `ThirdPartyBuild`**：`project(ThirdParty)` → `project(ThirdPartyBuild)`，摘要横幅
  `===== ThirdPartyBuild configure =====`，变量族 `THIRD_LIB_*` → `THIRD_PARTY_BUILD_*`
  （`THIRD_PARTY_BUILD_ROOT` / `_PRESET` / `_VERSION` / `_EXTERNAL_PROJECTS` /
  `_AVAILABLE_PACKAGES` / `_TOP_LEVEL`），内部函数前缀 `_third_lib_*` → `_third_party_build_*`，
  构建配置文件名 `third_lib_build.conf` → `third_party_build.conf`，产物包名
  `third_lib-<preset>-<tag>` → `third_party_build-<preset>-<tag>`，CI artifact
  `third_lib-package-<preset>` → `third_party_build-package-<preset>`。**不保留旧变量兼容**：
  消费方若用 `THIRD_LIB_ROOT`，需改成 `THIRD_PARTY_BUILD_ROOT`（旧值会被忽略，脚本按默认路径找不到预设）。
  仓库目录名与 GitHub 仓库名暂不改。
- **`release/` 迁出版本库**：`.gitignore` 忽略整个 `release/`，CI 的 `publish` job 与
  “回写 release/”机制整体删除（连同上安装树的 artifact）。产物只从 Release 附件
  （压缩包 + `.sha256` + `.manifest.json` + `SHA256SUMS.txt`）或本地构建获得。
- `script/package.sh`：接入脚本来源优先 `release/cmake/ThirdPartyBuildConfig.cmake`，缺失时回退
  `cmake/config/ThirdPartyBuildConfig.cmake`（CI 上不跑 refresh 也能打出自足的包）。
- **接入脚本改名**：`third_lib.cmake` → **`ThirdPartyBuildConfig.cmake`**（按 CMake 包配置文件的命名惯例
  取名；它只负责挑预设 + 把包目录塞进 `CMAKE_PREFIX_PATH`，叫 `third_lib.cmake` 与仓库同名、有歧义）。
  不保留旧名字的兼容文件，消费方需要把 `include("${THIRD_LIB_ROOT}/cmake/third_lib.cmake")` 改成
  `include("${THIRD_PARTY_BUILD_ROOT}/cmake/ThirdPartyBuildConfig.cmake")`（变量名同时改名，见第一条）。

### 新增

- 接入脚本暴露 ThirdPartyBuild 自身版本：`ThirdPartyBuild_VERSION`（同时给出兼容写法 `THIRD_PARTY_BUILD_VERSION`）。
  版本号在**生成时**由 `script/refresh_config_file.sh` / `script/package.sh` 从 `CMakeLists.txt` 的
  `THIRD_PARTY_BUILD_VERSION` 替换进 `@THIRD_PARTY_BUILD_VERSION@` 占位符，唯一源仍是 `CMakeLists.txt`，不手改脚本。
  消费方可以据此做版本闸：`if (ThirdPartyBuild_VERSION VERSION_LESS "1.2") message(FATAL_ERROR ...) endif()`。
  三方包自身版本仍由各包自带的 `<Pkg>ConfigVersion.cmake` 提供，不在接入脚本里重复。

- `script/package.sh` 生成 `out/pkg/<包名>.manifest.json`：`ThirdPartyBuild_version`、`git_commit`、
  各三方包版本（读 `<Pkg>ConfigVersion.cmake`）、`archive.sha256`、`library_files` 逐文件 SHA256。
- CI：`Verify manifest against pins` 复核压缩包里实际的包版本与 `GTEST_GIT_TAG`/`CJSON_GIT_TAG`
  一致；Release 附件增加汇总的 `SHA256SUMS.txt`，并新增 `Verify release assets` 闸
  （每个压缩包必须带同名 `.sha256` 与 `.manifest.json`，且 `dist/` 下每个文件都要出现在 `SHA256SUMS.txt` 里）。
- CI 的 `Upload to GitHub Release` 增加手写正文：升级注意（改名、接入方式、产物不再进 git）与附件说明
  （自动生成的 commit 列表在正文之后）。

### 修复

- `cmake/external_project/cjson_relocatable.cmake` 之前只改写 `cjson.cmake`，漏掉
  `cjson-release.cmake`（`IMPORTED_IMPLIB`/`IMPORTED_LOCATION`/`_cmake_import_check_files_for_cjson`）
  与 `cJSONConfig.cmake`（`CJSON_INCLUDE_DIRS`）里的绝对路径，换目录后 `find_package(cJSON CONFIG)`
  仍会指向构建机路径；现在扫全部 `*.cmake`，并把重复的 `_IMPORT_PREFIX` 推导块合并成一个（幂等）。
- 同一脚本现在还改写 `<cjson>/lib/pkgconfig/libcjson.pc`：`libdir` / `includedir` 改成
  `${pcfiledir}` 相对路径，pkg-config 接入方也不会拿到构建机路径（此前 CI 产物里写的是
  `D:/a/third_lib/...`，本地是 `E:/code/...`）。
  注意这里踩过一个坑：CMake 的 `string(REGEX)` **不按行匹配**，`. ` 会跨行，`"^libdir=.*$"` 会把整个
  文件替换成一行；正确写法是 `"(^|\n)libdir=[^\n]*"`。
- `release/` 下 11 个预设里的 gmock 残留（`include/gmock/**`、`gmock.lib`、`gmock_main.lib`、
  `gmock*.pc`，各 20 个文件）已清理；googletest 自 1.18.0 起统一 `BUILD_GMOCK=OFF`，不再生成。
- `win_clang_*` 预设不再写死 `D:/Programs/LLVM_msvc/bin/clang*.exe`（该路径多数机器不存在），
  改为使用 `PATH` 里的 `clang.exe` / `clang++.exe`（与 toolchain 文件里的写法一致）。
- `release/` 里 `win_clang_msvc_debug`、`win_clang_msvc_release`、`win_clang_mingw_release` 三个预设
  重建到 googletest 1.18.0 / cJSON 1.7.19（此前仍是 1.12.1 / 1.7.15）。

## [1.1.0] - 2026-11-28

`ThirdPartyBuildConfig.cmake` 收敛为**纯路由**：只挑预设、只把各包的 CMake 包配置目录加进
`CMAKE_PREFIX_PATH`；消费方一律用标准 `find_package`，不再有自研 imported target。

### 变更

- `cmake/config/ThirdPartyBuildConfig.cmake`：删除 `third_lib_add_package()` / `third_lib_add_packages()` /
  `THIRD_LIB_AUTOLOAD`，删除 `third_lib::cjson`、`third_lib::gtest(_main)` 与 `CJSON_*`/`GTEST_*`
  兼容变量；保留预设路由（含 MSVC ABI 护栏）与 `ThirdPartyBuild: <path>` 一行日志，新增把
  `<preset>/googletest`、`<preset>/cjson` 追加进 `CMAKE_PREFIX_PATH`。
- 消费方改用 `find_package(cJSON CONFIG)` → `cjson`、`find_package(GTest CONFIG)` →
  `GTest::gtest` / `GTest::gtest_main`（两个库自带包配置）。
- 删除 `cmake/config/cjson.cmake` 兼容片段；消费端接入脚本只保留一份
  `release/cmake/ThirdPartyBuildConfig.cmake`，`release/<preset>/cmake/` 整个不再生成（打包时由
  `script/package.sh` 注入到压缩包顶层），`script/refresh_config_file.sh` 只维护这一份并清理旧副本。

### 新增

- `cmake/external_project/cjson_relocatable.cmake`：cJSON 的 `install()` 之后改写
  `cjson.cmake` / `cjson-release.cmake` / `cJSONConfig.cmake`，把上游写死的绝对
  `_IMPORT_PREFIX` 换成按文件自身位置推导，安装树可整体搬到 `third_party/` 下正常
  `find_package(cJSON CONFIG)`（幂等，重复安装安全）。
- CI 的依赖版本闸增加可重定位检查：导出文件里出现 `set(_IMPORT_PREFIX "` 直接失败。

### 移除

- `third_lib::*` target 与 `CJSON_*` / `GTEST_*` 兼容变量（升级时按上面改 `find_package`）。

## [1.0.0] - 2026-11-28

首个正式版本：把「构建三方仓 → 打包 → 发布 → 消费方接入」整条链路固定下来。

### 新增

- `CMakePresets.json`：18 个预设（Windows 12 / Linux 4 / macOS 2），`binaryDir`=`out/build/<preset>`、
  `installDir`=`release/<preset>`；`<preset>_build` 一次完成 `all` + `install`。
- `script/cmake_tools.sh`：`--configure / --build / --install / --clean / --list`，读
  `out/build/<preset>/third_party_build.conf`，`--clean` 默认只清构建目录。
- `cmake/config/ThirdPartyBuildConfig.cmake`：消费方 `include()` 一行接入；按**消费方编译器 + 构建类型**自动挑预设
  （不要求消费方有 `CMAKE_PRESET`），`THIRD_PARTY_BUILD_PRESET` 可钉死；提供 `third_lib::cjson`、
  `GTest::gtest`/`third_lib::gtest` 等 imported target。
- `script/package.sh`：把 `release/<preset>` 打成 `out/pkg/ThirdPartyBuild-<preset>-v<版本>.zip|.tar.gz`
  （默认版本取 `THIRD_PARTY_BUILD_VERSION`）+ `.sha256`，包内附 `USAGE.md`。
- `.github/workflows/build-release.yml`：10 个预设矩阵（`win_clang_cl_{debug,release}`、
  `win_mingw_release`、`msvc_x64_{debug,release}`、`msvc_x86_{debug,release}`、
  `linux_gnu_release`、`linux_clang_release`、`darwin_clang_release`），
  推 `v*` tag 时发 GitHub Release，并把安装树回写到 `release/`。
- `script/load_msvc_env.sh`：用 `vswhere` 自动探测 VS/MSVC/Windows SDK，不再写死本机路径。
- 文档：`README.md`、`docs/usage.md`（使用与接入）、`docs/lessons.md`（踩坑记录）。

### 变更

- 目录结构调整：`cmake/toolchains/`、`cmake/preset_info.cmake`、
  `cmake/configure/{configure_summary,build_config.conf.in}`、`cmake/external_project/<repo>.cmake`。
- 第三方库：cJSON `v1.7.19`；googletest `v1.18.0`（`BUILD_GMOCK=OFF`，只装 gtest）。
- MSVC ABI 族（`msvc_*`、`win_clang_cl_*`、`win_clang_msvc_*`）保留 debug/release 双份，
  其余平台只出 release（Debug/Release ABI 相同，脚本自动退让）。
- 构建日志全部英文，预设选择只打印选中路径（`ThirdPartyBuild: <包目录>`）。

### 移除

- `mockcpp`、`utils`：已无消费方，相关外部工程、安装片段与 `release/*` 产物一并删除。
- `googletest.cmake` 安装片段：改用 googletest 自带的可重定位 `GTestConfig.cmake`。
