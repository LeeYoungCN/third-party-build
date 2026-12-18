# ThirdPartyBuild 使用说明

ThirdPartyBuild 是一个**通用的预编译第三方库分发仓库**（不绑定任何消费方）：
用 `ExternalProject` 按预设克隆/编译 `cjson`、`googletest`、`sqlite3`，把结果安装到 `release/<preset>/`；
任何 CMake 工程拿到这个目录即可直接 `find_package` 链接，不需要自己下载或编译三方库。
任何 CMake 工程都可以把 `release/` 拷进自己的 `third_party/`（或做成目录联接）来消费，
见「4. 消费方接入」。

本文覆盖四件事：**构建/刷新** → **同步给消费方** → **消费方接入** → **打包发布**，
最后是常见问题与版本升级。

> 环境要求：CMake ≥ 3.14、Git；脚本是 bash，Windows 上请用 **Git Bash / MSYS2**（见「常见问题 1」）。

---

## 1. 产物长什么样

每个预设对应一个完整、自洽的安装树，接入脚本只有一份、放在多预设根目录下：

```
release/
├── <preset>/
│   ├── cjson/
│   │   ├── bin/cjson.dll               # Windows（Linux/macOS 为 libcjson.so*）
│   │   ├── include/cjson/cJSON.h
│   │   └── lib/cjson.lib               # MinGW 为 libcjson.dll.a
│   ├── googletest/
│   │   ├── include/gtest/...
│   │   └── lib/gtest.lib, gtest_main.lib, lib/cmake/GTest/GTestConfig.cmake
│   └── sqlite3/                        # 动态库（默认）+ 静态库 + 命令行
│       ├── include/sqlite3.h, sqlite3ext.h
│       ├── lib/sqlite3.lib             # 动态库导入库（MSVC）；MinGW 为 libsqlite3.dll.a，
│       │                               # Linux/macOS 直接是 lib/libsqlite3.so*、lib/libsqlite3.dylib
│       ├── bin/sqlite3.dll             # 动态库本体（Windows）；Linux/macOS 落在 lib/
│       ├── lib/sqlite3_static.lib      # 静态库（加 _static 后缀）；MinGW/Linux/macOS 为 libsqlite3_static.a
│       ├── bin/sqlite3.exe             # SQLite 命令行（静态链接）
│       └── lib/cmake/SQLite3/, SQLite3Static/   # 本包自带的 CMake 包配置（不依赖接入脚本）
└── cmake/
    ├── ThirdPartyBuildConfig.cmake                 # 消费方入口（见第 4 节）：只做路由
    │                                   # 按消费方编译器/构建类型挑预设，把三个包配置目录加进 CMAKE_PREFIX_PATH
    └── preset_info.cmake               # 预设名推断的唯一实现，被上面那份 include
```

`release/` 是**本地构建产物，不进 git**（`.gitignore` 已忽略整个 `release/`），它同时是交付根：
`release/<preset>/` 是单个预设的包（含内层接入脚本），`release/cmake/` 是消费方接入脚本（外层路由 + `preset_info.cmake`），
两者都由一次 `cmake --install` 写出。GitHub Release 的压缩包内容就是 `<preset>/` + 注入的顶层 `cmake/` 与 `USAGE.md`（即本文）。
接入脚本的源码在 `cmake/config/`：外层 `ThirdPartyBuildConfig.cmake` 与 `preset_info.cmake` 与预设无关，
内层模板 `cmake/config/preset/ThirdPartyBuildConfig.cmake` 在 install 时按版本替换占位符写进 `release/<preset>/cmake/`。

可用的 18 个预设（`release/` 里有什么取决于你本地构建了哪些 / 从 Release 下了哪个包，见第 5 节末的表）：

| 平台 | 预设 | CI 产物 | 说明 |
| --- | --- | --- | --- |
| Windows | `win_msvc_x64_{debug,release}`、`win_msvc_x86_{debug,release}` | debug + release | MSVC 工具链（`cl.exe`） |
| Windows | `win_clang_cl_{debug,release}` | 有 | `clang-cl.exe`；要求 clang ≥ 22（MSVC STL 14.52 会产生 STL1000 告警） |
| Windows | `win_clang_msvc_{debug,release}` | 无（本地） | `clang.exe --target=x86_64-pc-windows-msvc` |
| Windows | `win_clang_mingw_{debug,release}` | 仅 release | `clang.exe --target=x86_64-w64-mingw32` |
| Windows | `win_mingw_{debug,release}` | 仅 release | MinGW gcc |
| Linux | `linux_gnu_{debug,release}`、`linux_clang_{debug,release}` | 仅 release | gcc / clang |
| macOS | `darwin_clang_{debug,release}` | 仅 release | Apple clang |

预设名自带编译器与构建类型，`CMAKE_PRESET` 由 `cmake/preset_info.cmake` 推断或直接指定。
**预设必须与消费方编译器匹配**（MSVC 的包不能给 MinGW 工程用，见「常见问题 7」）。

---

## 2. 构建 / 刷新三方库

### 方式 A：直接用 CMakePresets（推荐，CI 也是这条路）

```bash
# MSVC 预设：Ninja 不会自己加载 vcvars，先准备 cl.exe 环境（x86 预设也要先 export）
export ARCHITECTURE=x64                 # win_msvc_x86_* 时改成 x86
source ./script/load_msvc_env.sh

cmake --preset win_msvc_x64_debug           # 配置
cmake --build --preset win_msvc_x64_debug_build   # 构建（targets 只有 all；三方仓在自己的 ExternalProject 步骤里装到 release/<preset>）
```

- 安装前缀由 preset 的 `installDir` 决定，固定为 `release/`（交付根），无需手动传 `-DCMAKE_INSTALL_PREFIX`；
  每个三方仓装到 `release/<preset>/<repo>`，接入脚本装到 `release/<preset>/cmake/` 与 `release/cmake/`。
- `cmake --install` 负责写接入脚本（内层 + 外层）；库里已经没有第三方 install 步骤以外的产物。
  `build preset` 只列 `all`：Makefile 生成器（macOS/Linux）在没有 install 规则时不会生成 `install` 目标。
- 生成物按“删除代价”分三层（都在 `.gitignore` 里），不要混着删：
  - **缓存层 `out/`**：随时可删，删了只损失时间。
    - `out/build/<preset>`：本工程自己的构建目录，改父 `CMakeLists.txt`/`cmake/**` 就要重配；
    - `out/external/<preset>/<repo>/{build,prefix}`：三方仓的 BINARY_DIR 与 PREFIX，步骤标记在
      `build/.stamp/`（删 `build/` 即删进度，不留残局）；删了要重新 configure + 编译（有本地源码时
      不重新下载）。`build/` 与 `prefix/` 一起删即可；
    - `out/pkg`：打包输出。
  - **产物层 `release/`**：可重建，但别顺手删。它是交付物、也是对外路径契约：
    origin 的 `third_party` junction 指向它，`script/package.sh` 和 CI 都从这里取产物，
    `release/cmake/` 是消费方接入脚本的唯一一份。只有 `--clean=install/all` 会删 `release/<preset>`（带 warning），
    `release/cmake/` 跟着预设一起写、不单独删。
  - **源码输入层 `code/<repo>/`**：本地源码/手改过的工作副本，删了要重新 clone 或解压，
    网络差时很痛，所以故意放在仓库根、不放进 `out/`。
- 只要构建某个三方库：`cmake --build --preset <p>_build --target cjson`（target 名即仓库名）。

### 方式 B：用脚本

```bash
./script/cmake_tools.sh --preset=list                          # 列出本平台预设
./script/cmake_tools.sh --preset win_msvc_x64_debug --configure --build --install
./script/cmake_tools.sh --preset win_msvc_x64_debug --configure    # 只配置（打印摘要）
./script/cmake_tools.sh --preset win_msvc_x64_debug --list         # 回看本次配置生成的全部参数
./script/cmake_tools.sh --preset win_msvc_x64_debug --ctest        # 跑消费端冒烟测试（= --ctest=all）
./script/cmake_tools.sh --preset win_msvc_x64_debug --install=<dir>  # 装到指定前缀（默认 release）

# 清理（默认只删本工程构建目录，不动三方仓状态和 release/<preset>）
./script/cmake_tools.sh --preset win_msvc_x64_debug --clean              # = --clean=build
./script/cmake_tools.sh --preset win_msvc_x64_debug --clean=external     # 删 out/external/<preset>（三方仓 build（含 .stamp）/prefix，需重新下载编译）
./script/cmake_tools.sh --preset win_msvc_x64_debug --clean=install      # 会删 release/<preset>（本地产物，可重建）
./script/cmake_tools.sh --preset win_msvc_x64_debug --clean=all          # 以上全删
```

各阶段只清自己的产物，空窗是精细控制的代价：

- `--configure`：清 `out/build/<preset>`（避免增量 configure 掩盖报错）与三方库的
  `out/external/<preset>/*/build/.stamp`（让 ExternalProject 重走 configure/install，对象文件复用、不重编；
  安装前缀等配置变化也会生效）。
- `--build`：清 `release/<preset>/`（三个库是 build 阶段 install 步骤的产出，重装后目录不留旧文件）。
- `--install`：清 `release/<preset>/cmake/` 与 `release/cmake/`（两份接入脚本由本次 install 重写）。
- `--ctest`：不清理；`all`/`rerun`/`<case>` 都带 `--no-tests=error`，没有注册测试会直接失败。

脚本内部会调用 `source script/load_msvc_env.sh` 准备 MSVC 环境，所以 MSVC 预设不需要额外 export。
配置摘要会打印并落到 `out/build/<preset>/third_party_build.conf`（键均为 `cmake_*` / `external_*` 风格）。

### 用本地源码覆盖仓库（离线 / 改三方库代码调试）

`cmake/external_project/<repo>.cmake` 里判据是：

```cmake
if (EXISTS ${<REPO>_SRC_DIR}/CMakeLists.txt)
    # 使用本地源码，不下载
    DOWNLOAD_COMMAND ""
else()
    # GIT_REPOSITORY + GIT_TAG 克隆
endif()
```

把仓库源码放到 `code/<repo>/`（`cjson`、`googletest`）即可就地编译，例如：

```bash
git clone https://github.com/google/googletest.git code/googletest
./script/cmake_tools.sh --preset win_msvc_x64_debug --configure --build --install
```

sqlite3 是例外：上游没有 CMake 工程，判据是 `code/sqlite3/sqlite3.c`（解压后的 amalgamation 包，
或只放 `sqlite3.c`/`sqlite3.h`），没有时才下载官方 `sqlite-amalgamation-*.zip`。

`code/` 已 gitignore；删除该目录后下次配置就回到"从 git 克隆"。

### 改三方库版本

版本全部集中在 `cmake/external_project/<repo>.cmake` 的 `GIT_TAG`：

| 仓库 | 当前版本 | 文件 |
| --- | --- | --- |
| cJSON | `v1.7.19` | `cmake/external_project/cjson.cmake` |
| googletest | `v1.18.0`（`BUILD_GMOCK=OFF`，只装 gtest） | `cmake/external_project/googletest.cmake` |
| sqlite3 | `3.54.1`（amalgamation `3540100`；静态库 + 动态库 + 命令行） | `cmake/external_project/sqlite3.cmake` |

sqlite3 上游没有语义化 tag，版本写在 `SQLITE3_VERSION`，下载文件名由
`SQLITE3_AMALGAMATION_CODE`（3.54.1 → 3540100）决定，改版本时两者要同步；
`SQLITE3_URL_HASH` 是**自己算的 SHA256**（sqlite.org 只发布 SHA3-256，而 `URL_HASH` 不支持 SHA3），
换包后必须重算，否则下载阶段直接校验失败。

三个产物由 `cmake/external_project/sqlite3/CMakeLists.txt` 一次编出，不需要改 `CMakeLists.txt`：
导入库保持 `sqlite3`（MSVC）/ `libsqlite3.dll.a`（MinGW）/ `libsqlite3.so*`、`libsqlite3.dylib`，
所以 `FindSQLite3` 的 `find_library(NAMES sqlite3 sqlite)` 默认命中**动态库**；
静态库统一加后缀 `sqlite3_static.lib`（MSVC）/ `libsqlite3_static.a`（其他平台），和动态库一起装着，
但只有 `SQLite3Static` 包配置认识它；有 `shell.c` 时额外编 `bin/sqlite3` 命令行，没有则跳过。

驱动工程还会生成两个**只属于 sqlite3 的** CMake 包配置，安装到
`<pkg>/lib/cmake/SQLite3/` 与 `<pkg>/lib/cmake/SQLite3Static/`（版本从 `sqlite3.h`
的 `SQLITE_VERSION` 读取）。它们跟着包一起进压缩包，和接入脚本无关：消费方不 include
`ThirdPartyBuildConfig.cmake`、只把 `<preset>/sqlite3` 放进 `CMAKE_PREFIX_PATH` 也能用：

```cmake
find_package(SQLite3 CONFIG REQUIRED)        # → SQLite3::SQLite3（动态，带 IMPORTED_IMPLIB + dll 路径）
find_package(SQLite3Static CONFIG REQUIRED)  # → SQLite3::SQLite3Static（静态）
```

仓库外层的 `ThirdPartyBuildConfig.cmake` 只负责挑预设、追加 `CMAKE_PREFIX_PATH`，不掺和
sqlite3 的库名、静态库探测这类包内知识。

改完重新 `--configure --build --install` 该预设，然后按第 3、5 节刷新/打包。

> 父工程不设任何全局告警/优化 flags：本工程没有自己的编译目标，flags 不会被 `ExternalProject`
> 子构建继承。要给某个仓库加选项，写进它自己的 `CMAKE_ARGS`。

---

## 3. 同步给消费方

`release/` 分两块，都由 `cmake --install` 写出：`release/<preset>/`（包，含内层接入脚本）
与 `release/cmake/`（外层 `ThirdPartyBuildConfig.cmake` + `preset_info.cmake`）。
只改了 `cmake/config/**` 或 `cmake/preset_info.cmake` 时，重新 `--configure --build --install` 该预设即可，没有额外的“刷新接入脚本”步骤。

同步到消费方有两种方式（下面用 `../my_project/third_party/` 表示消费方的三方库目录）：

```bash
# 方式 1：本地构建后直接拷（release/ 不进 git，但目录结构一致）
rm -rf ../my_project/third_party/<preset>
cp -a release/<preset> ../my_project/third_party/<preset>
# 接入目录：整个 cmake/ 一起拷（里面有路由脚本 + 预设推断实现）
mkdir -p ../my_project/third_party/cmake
cp -a release/cmake/. ../my_project/third_party/cmake/

# 方式 2：从 GitHub Release 下载压缩包（顶层就是 <preset>/ + cmake/ + USAGE.md）
unzip ThirdPartyBuild-<preset>-v1.6.0.zip -d ../my_project/third_party
```

---

## 4. 消费方接入：`cmake/ThirdPartyBuildConfig.cmake`

接入脚本是给消费方用的入口，分成两处：外层 `release/cmake/`、内层随包在 `release/<preset>/cmake/`
（压缩包里由 `script/package.sh` 注入到顶层 `cmake/`，内层在 `<preset>/cmake/`）。一次 `include` 之后，
**该用哪个预设**、包配置目录在哪都由脚本自动判断，消费方不再手写 `*_PATH` /
`*_INC_PATH` / `*_LIB_PATH`，也**不需要** `CMAKE_PRESET`（不是每个项目都有这个变量）。

### 最小示例

```cmake
cmake_minimum_required(VERSION 3.14)
project(demo LANGUAGES C CXX)

# 把 release/cmake/ 整个目录拷成 <consumer>/third_party/cmake/（压缩包解压后已经就位）。
include("${PROJECT_SOURCE_DIR}/third_party/cmake/ThirdPartyBuildConfig.cmake")

find_package(cJSON CONFIG REQUIRED)        # → cjson
find_package(GTest CONFIG REQUIRED)        # → GTest::gtest / GTest::gtest_main
find_package(SQLite3 CONFIG REQUIRED)      # → SQLite3::SQLite3（动态，带 dll 路径；不加 CONFIG 则走 FindSQLite3）

add_executable(demo main.cpp)
target_link_libraries(demo PRIVATE cjson SQLite3::SQLite3)

add_executable(demo_test test.cpp)
target_link_libraries(demo_test PRIVATE GTest::gtest GTest::gtest_main)
```

> `ThirdPartyBuildConfig.cmake` 分两层：外层只挑出预设目录并 include 内层；内层把 `<preset>/googletest`、`<preset>/cjson`
> 与 `<preset>/sqlite3` 加进 `CMAKE_PREFIX_PATH`（并注册运行时部署函数）。之后的 `find_package` 用的都是各库**自带**的
> CMake 包配置（googletest/cJSON/sqlite3 都有 `lib/cmake/...`）；sqlite3 不加 `CONFIG` 时仍可走
> CMake 自带的 MODULE 模式 `FindSQLite3`，但拿不到 dll 路径。
>
> 前提：外层脚本必须在 `cmake/ThirdPartyBuildConfig.cmake` 这个位置。1.4.0 起的包是 `<third_party>/cmake/`
> （外层 + `preset_info.cmake`）与 `<third_party>/<preset>/cmake/`（内层）两级，外层只认这种布局。
> 本仓 `release/cmake/` 与 `release/<preset>/cmake/` 都由 `cmake --install` 写出；同步给消费方时把
> `release/cmake/` 整个拷成 `third_party/cmake/`。压缩包顶层也带着同一个目录（打包时注入）。

### 可用的 target

| target | 来源 | 说明 |
| --- | --- | --- |
| `cjson` | `cjson/lib/cmake/cJSON/` | cJSON 上游导出；构建阶段已改写为可重定位（`IMPORTED_IMPLIB`/`IMPORTED_LOCATION` 按自身位置推导） |
| `GTest::gtest` / `GTest::gtest_main` | `googletest/lib/cmake/GTest/` | googletest 自带 `GTestConfig.cmake`，本身可重定位 |
| `SQLite3::SQLite3`（CMake ≥ 4.3）/ `SQLite::SQLite3` | 不加 `CONFIG`：CMake 自带 `FindSQLite3`；加 `CONFIG`：sqlite3 包自带的 `lib/cmake/SQLite3/` | 默认命中**动态库**（导入库 `sqlite3.lib` / `libsqlite3.dll.a` / `libsqlite3.so`）；只有 CONFIG 模式才带 `IMPORTED_IMPLIB` + `IMPORTED_LOCATION(dll)`，标准 dll 部署机制才生效；`SQLite::SQLite3` 在 CMake 4.3 起 deprecated |
| `SQLite3::SQLite3Static` | sqlite3 包自带的 `lib/cmake/SQLite3Static/`（`find_package(SQLite3Static CONFIG REQUIRED)`） | 静态库 `lib/sqlite3_static.lib`（MSVC）/ `lib/libsqlite3_static.a`（其他平台），静态链接后不依赖 dll；Linux/macOS 自动带 `dl`/`pthread` |

链动态库时要部署运行时文件，静态库只多一行：

```cmake
# 默认动态：链接 + 把 dll 拷到 exe 旁边
find_package(SQLite3 CONFIG REQUIRED)
target_link_libraries(demo PRIVATE SQLite3::SQLite3)
third_party_build_deploy_runtime_libraries(demo sqlite3)

# 要静态：换包名与 target（Linux/macOS 上包配置已带好 dl/pthread）
find_package(SQLite3Static CONFIG REQUIRED)
target_link_libraries(demo PRIVATE SQLite3::SQLite3Static)
```

```bash
# 命令行（手工查库/验证产物）
<preset>/sqlite3/bin/sqlite3 --version
<preset>/sqlite3/bin/sqlite3 my.db "select sqlite_version();"
```

include 目录、Windows 上的 import lib 与 dll 都由包配置设置好，不需要额外 `include_directories()` / `link_directories()`。

### 包目录与预设怎么定位

接入脚本**不读任何输入**，包目录完全由它自己所在的位置决定：只做一层路由 ——
`<third_party>/cmake/` → `<third_party>/<preset>/{cjson,googletest,sqlite3}`，`<preset>` 由消费方自己的
编译器与构建类型推断（见下表）。压缩包解压到 `third_party/` 后就是这个布局。

推断出的预设目录不存在时直接 `FATAL_ERROR`（提示先构建该预设，或把 `<preset>/` 放到 `third_party/` 下），
**不做回退**、不去相邻目录猜；判断只看那一个预设目录在不在，**不枚举包名**（包里删掉某个包不影响定位，
`find_package` 找不到时自然报错）。包目录里缺内层 `cmake/ThirdPartyBuildConfig.cmake` 时同样 `FATAL_ERROR`。

> 脚本**不读**消费方的 `CMAKE_PRESET`：它未必等于 ThirdPartyBuild 的预设名，也可能与实际构建类型
> 矛盾（如 `-DCMAKE_PRESET=win_msvc_x64_release` 配 Debug），拿它选包会绕过 MSVC ABI 护栏。

推断表（消费方的编译器/构建类型 → ThirdPartyBuild 预设）：

| 消费方 | 推断出的 preset |
| --- | --- |
| MSVC + 64 位 | `win_msvc_x64_<debug\|release>` |
| MSVC + 32 位 | `win_msvc_x86_<debug\|release>` |
| clang-cl（`MSVC` 为真但编译器 ID 是 Clang） | `win_clang_cl_*` |
| Clang 目标 MSVC ABI | `win_clang_msvc_*` |
| Clang 目标 MinGW ABI | `win_clang_mingw_*` |
| 其他 Windows 编译器（gcc） | `win_mingw_*` |
| macOS Clang | `darwin_clang_*` |
| Linux Clang | `linux_clang_*` |
| Linux GCC | `linux_gnu_*` |

构建类型后缀：`CMAKE_BUILD_TYPE` 含 `debug` → `_debug`，否则（含空值、`Release`、`RelWithDebInfo`、
`MinSizeRel`、多配置生成器的首个配置）→ `_release`。

非 MSVC ABI 族（`win_mingw_*`、`win_clang_mingw`、`linux_*`、`darwin_*`）的发布物只有 release：
推断出 `*_debug` 但该目录不存在时，脚本**退回同族 `*_release`** 并打印一行
`ThirdPartyBuild: <debug> not built, using <release>`（只退一次，不链式）。所以 Linux/macOS 上用
Debug 构建可以直接接入；本地自己构建了 `win_mingw_debug/` 这类目录时，会优先用它。

选中后只打印一行包目录路径，便于排查：

```text
-- ThirdPartyBuild: E:/code/third-party-build/release/win_msvc_x64_release
```

其他说明：

- 脚本只写输出变量（`THIRD_PARTY_BUILD_ROOT` / `THIRD_PARTY_BUILD_PRESET`），不改也不读消费方的变量；
  它把 `<root>/{cjson,googletest,sqlite3}` 无条件加进 `CMAKE_PREFIX_PATH`（不存在的条目 `find_package` 自己会跳过）。
- 接入目录分两处：外层 `release/cmake/`（`ThirdPartyBuildConfig.cmake` 路由 + `preset_info.cmake` 预设名推断的唯一实现，
  本仓顶层构建也 include 它）、内层 `release/<preset>/cmake/`（随包交付）。同步给消费方时把 `release/cmake/` 整个拷成 `third_party/cmake/`。
- 脚本暴露 ThirdPartyBuild 自身版本 `ThirdPartyBuild_VERSION`（`THIRD_PARTY_BUILD_VERSION` 同值），生成时从
  `CMakeLists.txt` 的 `THIRD_PARTY_BUILD_VERSION` 填入。需要版本闸时：
  ```cmake
  if (ThirdPartyBuild_VERSION VERSION_LESS "1.3")
      message(FATAL_ERROR "需要 ThirdPartyBuild >= 1.3，当前 ${ThirdPartyBuild_VERSION}")
  endif()
  ```
  三方包（googletest/cJSON）的版本仍以各自 `<Pkg>ConfigVersion.cmake` 为准，脚本不重复记录；
  sqlite3 没有 `ConfigVersion.cmake`，版本只能读 `sqlite3/include/sqlite3.h` 的 `SQLITE_VERSION`。
- 注意：脚本选的是“同名预设”，**不会**替消费方切换编译器；用 MSVC 配置却指向 `win_mingw_release`
  时，`.dll.a` 与 `.lib` 的命名差异会让 `find_package` 找不到库。
- 只想 vendored **单个**预设目录（例如只拷 `release/win_msvc_x64_release/` 过去）时，它自己的
  `cmake/ThirdPartyBuildConfig.cmake`（内层，install 时已写入）直接 include 就能用；或者不用接入脚本：
  ```cmake
  list(APPEND CMAKE_PREFIX_PATH "${PRESET_DIR}/googletest" "${PRESET_DIR}/cjson" "${PRESET_DIR}/sqlite3")
  ```

### 验证接入（消费端冒烟测试）

`test/consumer/` 是一个独立 CMake 工程，模拟消费方：include 外层接入脚本、`find_package` 三个库、
用 gtest 写两个用例（cjson 解析、sqlite3 内存库查询），并验证运行时 dll 部署与安装后运行。
它不参与本仓构建，两种跑法：

```bash
# 1. 手工跑（先有 release/<preset>/ 与 release/cmake/）
./script/cmake_tools.sh --preset win_msvc_x64_debug --build --install
cmake -S test/consumer -B out/smoke/consumer -G Ninja \
      -DTPB_ACCESS_DIR="$PWD/release/cmake" -DCMAKE_BUILD_TYPE=Debug
cmake --build out/smoke/consumer -j
ctest --test-dir out/smoke/consumer --output-on-failure

# 2. 由本仓 ctest 驱动（ctest --build-and-test，自动先 install 再配消费端）
./script/cmake_tools.sh --preset win_msvc_x64_debug --build
ctest --preset win_msvc_x64_debug_ctest
```

ctest preset 命名是 `<configurePreset>_ctest`（`cmake --list-presets` 可查），日志与 JUnit
输出在 `out/Testing/<preset>/` 下。只要构建过本预设就能跑，每次运行会先 `cmake --install`
刷新 `release/`。用脚本跑等价写法是 `./script/cmake_tools.sh --preset <p> --ctest`
（另有 `--ctest=rerun`、`--ctest=<用例名>`、`--ctest=list`）。

覆盖的内容：交付目录定位、头文件、导入库链接、运行时 dll 拷贝、安装后 exe 在无关 CWD 下启动、
gtest 框架本身可用。测试注册由 `CMakePresets.json` 的 `project_base` 打开（
`THIRD_PARTY_BUILD_ENABLE_CONSUMER_TEST=ON`，`CMakeLists.txt` 里默认值是 `OFF`）；
不走 preset、自己 `cmake -S . -B ...` 时需要显式加 `-DTHIRD_PARTY_BUILD_ENABLE_CONSUMER_TEST=ON`。
只多三条 ctest（install fixture / clean fixture / `consumer_smoke`），不影响构建产物。

### 消费方顶层接入示例

典型做法：顶层 `CMakeLists.txt` include 接入脚本，子目录只做 `find_package`，拿不到才用自己的
`FetchContent` 兜底：

```cmake
# <consumer>/CMakeLists.txt（顶层）
set(THIRD_PARTY_BUILD_DIR "${PROJECT_SOURCE_DIR}/third_party")
if (EXISTS "${THIRD_PARTY_BUILD_DIR}/cmake/ThirdPartyBuildConfig.cmake")
    include("${THIRD_PARTY_BUILD_DIR}/cmake/ThirdPartyBuildConfig.cmake")
endif()
```

```cmake
# <consumer>/src/CMakeLists.txt
find_package(GTest CONFIG QUIET)
if (NOT TARGET GTest::gtest)
    include(${PROJECT_SOURCE_DIR}/cmake/fetch_gtest.cmake)
endif()
```

`third_party/cmake/` 由同步步骤整目录带过去，脚本按消费方自己的编译器与构建类型挑
`third_party/<preset>`，消费方不需要设任何根目录变量，也不需要 `CMAKE_PRESET`。

### 运行期依赖与 dll 部署

接入脚本带两个部署辅助函数，省得消费方自己拼 `<preset>/<pkg>/bin` 路径：

```cmake
# 构建后把 dll 拷到 target 输出目录（Windows 上链了动态库就必须做）
third_party_build_deploy_runtime_libraries(demo)

# 安装时把 dll 装到指定目录（通常传 ${CMAKE_INSTALL_BINDIR}，与 exe 同目录）
third_party_build_install_runtime_libraries(${CMAKE_INSTALL_BINDIR})
```

规则：

- 不带包名 → 部署当前预设下**全部**包的运行时库（Windows 上是 `cjson.dll`、`sqlite3.dll`）；
  只想拷自己链的那些时显式点名：`third_party_build_deploy_runtime_libraries(demo cjson)`；
- 只按后缀收集（Windows `<pkg>/bin/*.dll`、Linux `<pkg>/lib/*.so*`、macOS `<pkg>/lib/*.dylib`），
  不会把同目录的 `sqlite3.exe`（命令行）、`sqlite3.lib`、`*.a` 带进去；
- `deploy` 只能传本目录 `add_executable()` / `add_library()` 建的普通 target，
  imported target（如 `SQLite3::SQLite3`）会直接报错；
- `install` 的目标目录必须由调用方给：CMake 没有"安装目录版的 `$<TARGET_FILE_DIR>`"。

各库情况：

- `cjson` 只有动态库 → 链了就要部署 `cjson.dll`（`IMPORTED_LOCATION` 只解决链接，不解决运行）；
- `sqlite3` 默认按**动态库**接入 → 也要部署 `sqlite3.dll`；改用 `SQLite3Static` 包（`SQLite3::SQLite3Static`）
  静态链接后就没有运行期文件要拷；
- `googletest` 只有静态库。

Linux/macOS 一般不用拷 `.so` / `.dylib`，而是构建期写 rpath：

```cmake
set_target_properties(demo PROPERTIES
    INSTALL_RPATH "$ORIGIN"          # macOS 用 "@loader_path"
    BUILD_WITH_INSTALL_RPATH TRUE)
```

---

## 5. 打包与发布

### 单预设打包

```bash
./script/package.sh --preset win_mingw_debug
# 默认版本取 CMakeLists.txt 的 THIRD_PARTY_BUILD_VERSION（当前 1.6.0）：
# -> out/pkg/ThirdPartyBuild-win_mingw_debug-v1.6.0.zip
# -> out/pkg/ThirdPartyBuild-win_mingw_debug-v1.6.0.zip.sha256
# -> out/pkg/ThirdPartyBuild-win_mingw_debug-v1.6.0.manifest.json

./script/package.sh --preset win_mingw_debug --tag v1.6.0-rc1   # 显式覆盖
```

Linux / macOS 生成 `.tar.gz`。压缩包内容 = 顶层 `<preset>/`（`release/<preset>/` 全部文件）
+ `cmake/`（路由脚本与 `preset_info.cmake`，版本号已按 `CMakeLists.txt` 填入）+ 本文（`USAGE.md`），
解压到 `third_party/` 即可直接使用：

```bash
unzip ThirdPartyBuild-win_mingw_debug-v1.6.0.zip -d ../my_project/third_party
sha256sum -c ThirdPartyBuild-win_mingw_debug-v1.6.0.zip.sha256
# manifest: 各三方包版本 + archive SHA256 + lib/bin 逐文件 SHA256
```

`cmake -E tar` 负责压缩，Windows 上不依赖 `zip` / `7z`。

### GitHub Actions

`.github/workflows/build-release.yml`：

结构：矩阵 → 装编译器 → preset 构建 → install 接入脚本 → 消费端冒烟测试（`ctest --preset <p>_ctest`）→ 打包 → artifact → release。

- **入口**：直接用 `CMakePresets.json`（`cmake --preset <p>` + `cmake --build --preset <p>_build`），
  不调用 `cmake_tools.sh`，也不需要 `load_msvc_env.sh`；
- **触发**：push / PR 到 `master` 只构建；推送 `v*` tag → 构建全部并创建 GitHub Release；`workflow_dispatch` 手动触发；
- **CI 预设（10 个）**：`win_clang_cl_debug`、`win_clang_cl_release`、`win_mingw_release`、
  `win_msvc_x64_debug`、`win_msvc_x64_release`、`win_msvc_x86_debug`、`win_msvc_x86_release`、
  `linux_gnu_release`、`linux_clang_release`、`darwin_clang_release`；
- **为什么只有 MSVC ABI 出 debug 包**：`win_msvc_*` / `win_clang_cl_*` / `win_clang_msvc_*` 的 Debug 用
  `/MDd` + `_ITERATOR_DEBUG_LEVEL=2`、Release 用 `/MD`，混用会 LNK2038，所以必须双份；
  MinGW / Linux / macOS 的 Debug 只多 `-g`（libstdc++ 运行时相同），ABI 不分叉，只出 release 即可；
  消费方在这些平台上用 Debug 构建时接入脚本会推断出 `*_debug`，需要自己先构建该预设；
- **编译器准备（只有 CI 需要）**：
  - clang-cl：`choco upgrade llvm --version=22.1.8` 并校验 `clang version 22.x`
    （VS 18 的 MSVC STL 14.52 要求 Clang 22+，runner 自带的 LLVM 20 会报 STL1000）；
  - MinGW：MSYS2 `pacman` 装 `mingw-w64-ucrt-x86_64-{gcc,make}`，`C:\msys64\ucrt64\bin` 加入 PATH；
  - MSVC：`ilammy/msvc-dev-cmd@v1` 导入 vcvars（`arch: x64`），把 `INCLUDE/LIB/PATH`
    写进 `GITHUB_ENV`，后面的 `cmake --preset win_msvc_x64_*` 才能找到 `cl.exe`；
- **clang-cl 为什么不需要 vcvars**：它会自己按 registry 找 MSVC 的 `INCLUDE/LIB`；
  `win_msvc_*`（cl.exe + Ninja）不行，必须显式导入；
- **消费端冒烟测试**：`Install access scripts` 之后跑 `ctest --preset <preset>_ctest`，用
  `test/consumer/` 对 `release/` 里的交付物做 `find_package` + 链接 + 运行；`win_mingw_release`
  也开启（UCRT64 运行时目录 `C:\msys64\ucrt64\bin` 已加入 `GITHUB_PATH`）；
- **不进 CI**：`win_clang_msvc_*`、`win_clang_mingw_*`
  （要求 PATH 里有 `clang.exe` / `clang++`，MinGW 目标还要求 `ucrt64\bin` 提供 gcc 与 sysroot），
  本地用 `load_msvc_env.sh` + `cmake --preset` 构建后 `package.sh` 打包：

  ```bash
  export PATH="/d/ProgramFiles/LLVM/bin:/d/ProgramFiles/msys2/ucrt64/bin:$PATH"
  cmake --preset win_clang_msvc_release
  cmake --build --preset win_clang_msvc_release_build
  ```
- **产物版本闸**：每个构建 job 在 install 后校验 `GTestConfigVersion.cmake` /
  `cJSONConfigVersion.cmake` 的 `PACKAGE_VERSION` 与 `cmake/external_project/*.cmake` 的 pin 一致，
  sqlite3 则比对 `sqlite3/include/sqlite3.h` 里的 `SQLITE_VERSION` 与 `SQLITE3_VERSION`；
  同一道闸还会确认 `sqlite3/bin/sqlite3`、动态库和静态库（`sqlite3_static.lib`/`libsqlite3_static.a`）、
  以及包配置（`lib/cmake/SQLite3/SQLite3Config.cmake`、`lib/cmake/SQLite3Static/SQLite3StaticConfig.cmake`）
  真的产出了，执行 `sqlite3 --version` 与 pin 比对，并在 MSVC 预设上用
  `grep -aq "sqlite3.dll" lib/sqlite3.lib` 确认真正的导入库没被静态库顶掉；
  打包后再跑 `Verify manifest against pins`，直接复核 manifest 里记录的版本，
  不一致直接失败（避免打出带着旧版本的包）。

发布：

```bash
# 先改 CMakeLists.txt 的 THIRD_PARTY_BUILD_VERSION，更新 CHANGELOG.md，再打同名 tag
git tag v1.6.0
git push origin v1.6.0     # 完成后 Release 附件是 10 个包
                           # + 各自 .sha256 与 .manifest.json，外加汇总的 SHA256SUMS.txt
```

用 `script/git_oper.sh` 代替手写 git（网络抖动时自动重试，遇到需要人处理的错误立即停）：

```bash
./script/git_oper.sh push master            # 推本地 master
./script/git_oper.sh push v1.6.0            # 推 tag（远端已有同名 tag 会失败）
./script/git_oper.sh push v1.6.0 -f         # = git push -f origin v1.6.0，tag 改指后重推
./script/git_oper.sh fetch --tags           # 把远端 tag 同步到本地（含被改写的）
./script/git_oper.sh pull master            # 拉远端 master 并 rebase
./script/git_oper.sh list                   # 看本地分支/tag
```

CI 会校验 `tag` 与 `THIRD_PARTY_BUILD_VERSION` 一致（`v1.6.0` ↔ `1.6.0`），不一致直接失败；
包名与 tag 完全一致：`ThirdPartyBuild-<preset>-v1.6.0.zip`。

**产物不回写仓库**：`release/` 已 gitignore，CI 没有 `publish` job。master push 只验证能构建
并上传 artifact；推 tag 只发 Release（包 + `.sha256` + `.manifest.json` + `SHA256SUMS.txt`）。
这样二进制不会进入 git 历史，`release/` 也不再产生 add/add 冲突。

`release/` 里有哪些预设取决于你本地构建了什么、或从 Release 下了哪个包：

| 预设 | 是否由 CI 产出 | 说明 |
| --- | --- | --- |
| `win_msvc_x64_{debug,release}` | 是 | CI 导入 vcvars（`arch` 跟着 preset 走）；也可本地 `load_msvc_env.sh` + `cmake --preset` |
| `win_msvc_x86_{debug,release}` | 是 | 同上（x86 需要 `ARCHITECTURE=x86` / `arch: x86`） |
| `win_clang_cl_{debug,release}` | 是 | CI 里 `choco` 装 LLVM 22，clang-cl 自带 MSVC 环境定位 |
| `win_mingw_release`、`linux_gnu_release`、`linux_clang_release`、`darwin_clang_release` | 是 | 各平台 release |
| `win_clang_msvc_{debug,release}`、`win_clang_mingw_{debug,release}`、`win_mingw_debug`、其余 `*_debug` | 否 | 本地构建（前两者 preset 缓存了本机 clang 路径；后者非 MSVC ABI 不需要 debug 包） |

非 MSVC ABI 的 `*_debug`（`win_mingw_debug`、`win_clang_mingw_debug`、`linux_gnu_debug`、
`linux_clang_debug`、`darwin_clang_debug`）不再生成也不再分发；这些族 Debug 只多 `-g`、ABI 与 Release
相同，接入脚本在 `*_debug` 目录不存在时退回同族 `*_release`（只退一次，见第 4 节），所以消费方在这些
平台上用 Debug 构建不受影响；本地自己构建过 `*_debug` 则优先用它。预设仍留在 `CMakePresets.json`，
需要时可以本地构建。

---

## 6. 常见问题

**1）`bash: uname` 结果是 `Linux`，预设全部报错**
Windows 上 PATH 里的 `bash.exe` 可能是 WSL（`C:\windows\system32\bash.exe`，路径显示成 `/mnt/e/...`）。
显式用 Git Bash：

```bash
D:/ProgramFiles/Git/bin/bash.exe script/cmake_tools.sh --preset win_mingw_debug --configure
```

**2）`cl.exe is not a full path and was not found in the PATH`**
Ninja 生成器不会加载 vcvars（只影响 `win_msvc_*` 预设；CI 用 clang-cl，它会自己定位 MSVC，不存在这个问题）。
先 `export ARCHITECTURE=x64`（或 `x86`）再 `source ./script/load_msvc_env.sh`。
该脚本只导出 `PATH/INCLUDE/LIB`，`VS_PATH`、`MSVC_VERSION`、`WIN_KITS_10`、`WINSDK_VERSION`
是文件头写死的本机值（VS 18 Community / 14.52.37025 / 10.0.26100.0），换机器改这四行。
需要 vcvars 的完整环境（MSBuild、vcpkg、C++/WinRT）时，改在 PowerShell 里点源
`script/load_msvc_env.ps1`（它用 `vswhere` 探测 + `vcvarsall.bat`）。

**3）`$'\r': command not found` / `syntax error near unexpected token`**
脚本被 CRLF 化了。仓库已加 `.gitattributes`（`* text=auto eol=lf`）；本地若仍触发，
用 `dos2unix script/*.sh` 或 `git config core.autocrlf false` 后重新 checkout。

**4）`--clean` 把 `release/<preset>` 删了**
`release/<preset>` 是本地构建产物（不进 git）。`--clean` 默认只删 `out/build/<preset>`；
`--clean=external` 删 `out/external/<preset>`（三方仓 build（含 .stamp）/prefix，删了要重新下载编译）；
`--clean=install` / `--clean=all` 会删 `release/<preset>`，脚本会先打印 warning。误删后重新构建该预设，
或从 GitHub Release 下载对应压缩包解压。

**5）`ExternalProject_Add` 报需要 `HG_REPOSITORY`/`CVS_REPOSITORY` 之一**
本地源码分支（`if (EXISTS ${X_SRC_DIR}/CMakeLists.txt)`）必须带 `DOWNLOAD_COMMAND ""`，
否则 CMake 认为你没给下载方式。仓库已修正，若自行改动注意保留。

**6）第一次配置创建了空的 `code/<repo>/` 后行为异常**
判据是 `code/<repo>/CMakeLists.txt` 是否存在，不是目录是否存在（sqlite3 例外：判据是
`code/sqlite3/sqlite3.c`，因为上游没有 CMake 工程）。

**7）`ThirdPartyBuild: cjson 库里没有可链接的库文件`**
多半是**预设与消费方编译器不匹配**：找库用的后缀由消费方编译器决定
（MSVC 找 `.lib`，MinGW 找 `.dll.a`/`.a`）。用与消费方一致的预设重新构建，或把 `third_party/` 换成配套的那套包。

**8）`GTest::gtest` 找不到 / 需要 gmock**
本仓库只安装 gtest（`BUILD_GMOCK=OFF`：gmock 需要额外依赖，且当前没有消费方），
需要 gmock 的工程请在自己的构建里加。旧版 `release/*` 里可能残留 `gmock*.lib`，属历史产物。

**9）`include` 报 could not find requested file**
`include()` 只能解析真实存在的路径。外层接入目录是 `release/cmake/`（路由 + `preset_info.cmake`），同步给消费方后是
`third_party/cmake/`；`include("<dir>/cmake/ThirdPartyBuildConfig.cmake")` 里的 `<dir>` 就是
**包目录的父级**（如 `third_party/`、`release/`），脚本据此去找 `<dir>/<preset>/` 并 include 其中的内层脚本。
详见第 4 节「包目录与预设怎么定位」。

**10）预设选错了 / 想固定某个预设**
脚本按消费方编译器与构建类型推断，没有覆盖开关：要用哪套包，就让构建类型与那套包一致
（例如只想用 `win_msvc_x64_release`，就用 Release 构建）。消费方的 `CMAKE_PRESET` 不参与选择
（它的命名与构建类型未必和 ThirdPartyBuild 一致）。

**11）`find_package(SQLite3 CONFIG)` 找不到 / 报 could not find a package configuration file**
先确认包是不是本仓库新构建的（`lib/cmake/SQLite3/SQLite3Config.cmake` 存在；旧包没有这个文件，
只能走 CMake 自带的 `FindSQLite3`，去掉 `CONFIG` 即可）。另外 `find_package` 要在 include 接入脚本
或手动把 `<preset>/sqlite3` 加进 `CMAKE_PREFIX_PATH` 之后。CMake 4.3 起新 target 名是
`SQLite3::SQLite3`，`SQLite::SQLite3` 仍存在但标记 deprecated。

**12）sqlite3 下载失败：`URL_HASH mismatch`**
`sqlite3.cmake` 里的 `SQLITE3_URL_HASH` 是对官方 amalgamation 自己算的 SHA256
（sqlite.org 只发布 SHA3-256）。改了 `SQLITE3_VERSION` 或 `SQLITE3_AMALGAMATION_CODE` 后必须重算，
否则一律在这里失败；离线环境可把 `sqlite3.c`/`sqlite3.h` 放进 `code/sqlite3/` 走本地源码分支。

**13）sqlite3 的 dll 和命令行在哪 / 为什么链出来是动态的**
`<preset>/sqlite3/` 同时产出三样：动态库 `bin/sqlite3.dll` + 导入库 `lib/sqlite3.lib`
（MSVC；MinGW 为 `lib/libsqlite3.dll.a`，Linux/macOS 为 `lib/libsqlite3.so*`、`lib/libsqlite3.dylib`）、
静态库 `lib/sqlite3_static.lib`（MSVC；其他平台为 `lib/libsqlite3_static.a`）、命令行 `bin/sqlite3.exe`。
`find_package(SQLite3)` 走 `find_library(NAMES sqlite3 sqlite)`，按名字只会命中导入库，
所以默认行为是动态链接，记得用 `third_party_build_deploy_runtime_libraries` 部署 dll；要静态就用
`find_package(SQLite3Static CONFIG REQUIRED)` + `SQLite3::SQLite3Static`（见第 4 节）。
这两个包配置装在 `<preset>/sqlite3/lib/cmake/` 下，只把 `<preset>/sqlite3` 加进
`CMAKE_PREFIX_PATH` 就能用，不依赖接入脚本。命令行可直接 `<preset>/sqlite3/bin/sqlite3 --version`
验证版本；没有 `shell.c` 的源码目录会跳过命令行构建。

---

## 7. 目录与文档索引

| 路径 | 作用 |
| --- | --- |
| `CMakeLists.txt` | 预设推断、`EXTERNAL_*` 路径、三方仓清单与 include 顺序 |
| `CMakePresets.json` | 18 个预设 + `<preset>_build` 构建预设（targets 只有 `all`；install 由各三方仓的 ExternalProject 步骤完成，接入脚本由 `cmake --install` 写出） |
| `cmake/preset_info.cmake` | 预设名推断的唯一实现：本仓构建 include 它推断 `CMAKE_PRESET`，消费方接入脚本也 include 它（目录/产物命名唯一来源） |
| `cmake/configure/configure_summary.cmake` | 生成 `out/build/<preset>/third_party_build.conf` 并打印摘要 |
| `cmake/toolchains/*.cmake` | 8 个平台工具链（`<os>_<compiler>.cmake`） |
| `cmake/external_project/*.cmake` | 每个三方仓一个文件：本地源码判断、URL/tag、`CMAKE_ARGS`；sqlite3 另带驱动目录 `cmake/external_project/sqlite3/CMakeLists.txt` |
| `cmake/config/ThirdPartyBuildConfig.cmake` | 接入脚本的外层（只路由），连同 `cmake/preset_info.cmake` 由 `cmake --install` 写进 `release/cmake/` |
| `cmake/config/preset/ThirdPartyBuildConfig.cmake` | 接入脚本的内层模板（版本、`CMAKE_PREFIX_PATH`、部署函数），install 时替换版本写进 `release/<preset>/cmake/` |
| `script/cmake_tools.sh` | 配置/构建/安装/清理入口 |
| `script/package.sh` | 打 `out/pkg/*.zip` / `*.tar.gz` + `.sha256` + `.manifest.json`（打包时注入 `cmake/` 外层两份与 `USAGE.md`，内层随 `<preset>/` 一起进包） |
| `script/load_msvc_env.sh` | **仅本地（Git Bash/MSYS2）**：只导出 `cl.exe` + Ninja 需要的 `PATH/INCLUDE/LIB`；VS/MSVC/SDK 版本写在文件头（CI 用 clang-cl，不需要） |
| `script/load_msvc_env.ps1` | **仅本地（PowerShell）**：`vswhere` + `vcvarsall.bat` 导入完整 VS 环境（点源执行，可选 `-Architecture x86`） |
| `script/load_mingw_env.sh` | **仅本地**：把 `msys2/ucrt64/bin` 加到 PATH 最前，供 `win_mingw_*` / `win_clang_mingw_*` 的测试进程加载 DLL |
| `script/git_oper.sh` | git 操作封装：`pull [<branch>]` / `push <分支\|tag> [-f]` / `fetch [--tags]` / `list`；仅网络类错误自动重试 |
| `release/<preset>/` | **产物层**（**不进 git**）：交付产物 `cjson/`、`googletest/`、`sqlite3/` + 内层接入脚本 `cmake/`；origin junction、打包、CI 都指这里 |
| `out/build/<preset>/` | **缓存层**（**不进 git**）：本工程自己的构建目录 |
| `out/external/<preset>/<repo>/{build,prefix}/` | **缓存层**（**不进 git**）：三方仓中间状态，步骤标记在 `build/.stamp/`；`--clean=external` 就是删这个目录 |
| `out/pkg/` | **缓存层**（**不进 git**）：打包输出 |
| `code/<repo>/` | **源码输入层**（**不进 git**）：本地源码优先，否则 clone；sqlite3 是解压后的 amalgamation；删了要重新下载 |
| `release/cmake/` | 外层接入目录（`ThirdPartyBuildConfig.cmake` + `preset_info.cmake`，`cmake --install` 写出）：消费方整目录拷成 `third_party/cmake/` 后直接 include |
| `docs/lessons.md` | 踩坑与经验记录 |
| `README.md` | 项目概览、目录结构与接入说明 |
