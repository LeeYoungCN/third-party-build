# third_lib 使用说明

third_lib 是给 [`origin`](https://github.com/LeeYoungCN/origin) 这类 C++ 工程准备**预编译第三方库**的仓库：
用 `ExternalProject` 克隆/编译 `cjson`、`googletest`，把结果安装到 `release/<preset>/`；
消费方（origin 或任何 CMake 工程）拿到这个目录即可直接链接，不需要自己下载或编译三方库。

本文覆盖四件事：**构建/刷新** → **同步给消费方** → **消费方接入** → **打包发布**，
最后是常见问题与版本升级。

> 环境要求：CMake ≥ 3.14、Git；脚本是 bash，Windows 上请用 **Git Bash / MSYS2**（见「常见问题 1」）。

---

## 1. 产物长什么样

每个预设对应一个完整、自洽的安装树：

```
release/<preset>/
├── cjson/
│   ├── bin/cjson.dll               # Windows（Linux/macOS 为 libcjson.so*）
│   ├── include/cjson/cJSON.h
│   └── lib/cjson.lib               # MinGW 为 libcjson.dll.a
├── googletest/
│   ├── include/gtest/...
│   └── lib/gtest.lib, gtest_main.lib, lib/cmake/GTest/GTestConfig.cmake
└── cmake/
    ├── third_lib.cmake             # 消费方"一键接入"入口（见第 4 节）
    └── cjson.cmake                 # 兼容片段：转发到 third_lib.cmake，只补 CJSON_* 旧变量
                                    # googletest 不装片段：用它自带的 lib/cmake/GTest/GTestConfig.cmake
```

`release/<preset>/` 是**入库的交付产物**，`origin` 的 `third_party/<preset>` 就是它的拷贝；
GitHub Release 的压缩包内容也是它（额外多一个 `USAGE.md`，即本文）。

可用的 18 个预设（`release/` 里目前只有一部分带预编译产物，见第 5 节末的表）：

| 平台 | 预设 | 入库产物 | 说明 |
| --- | --- | --- | --- |
| Windows | `msvc_x64_{debug,release}`、`msvc_x86_{debug,release}` | debug + release | MSVC 工具链（`cl.exe`） |
| Windows | `win_clang_cl_{debug,release}` | 有 | `clang-cl.exe`；要求 clang ≥ 22（MSVC STL 14.52 会产生 STL1000 告警） |
| Windows | `win_clang_msvc_{debug,release}` | debug + release | `clang.exe --target=x86_64-pc-windows-msvc` |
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
export ARCHITECTURE=x64                 # msvc_x86_* 时改成 x86
source ./script/load_msvc_env.sh

cmake --preset msvc_x64_debug           # 配置
cmake --build --preset msvc_x64_debug_build   # 构建 + 安装（targets 含 all、install）
```

- 安装前缀由 preset 的 `installDir` 决定，固定为 `release/<preset>`，无需手动传 `-DCMAKE_INSTALL_PREFIX`。
- 构建缓存、ExternalProject 工作目录都在 `out/`（已 gitignore）：
  `out/build/<preset>`、`out/external_build/<preset>`、`out/external_prefix/<preset>`、`out/pkg`。
- 只要构建某个三方库：`cmake --build --preset <p>_build --target cjson`（target 名即仓库名）。

### 方式 B：用脚本

```bash
./script/cmake_tools.sh --preset=list                          # 列出本平台预设
./script/cmake_tools.sh --preset msvc_x64_debug --configure --build --install
./script/cmake_tools.sh --preset msvc_x64_debug --configure    # 只配置（打印摘要）
./script/cmake_tools.sh --preset msvc_x64_debug --list         # 回看本次配置生成的全部参数

# 清理（默认只删构建目录，不动入库的 release/<preset>）
./script/cmake_tools.sh --preset msvc_x64_debug --clean              # = --clean=build
./script/cmake_tools.sh --preset msvc_x64_debug --clean=install      # 会删 release/<preset>（交付产物！）
./script/cmake_tools.sh --preset msvc_x64_debug --clean=all
```

脚本内部会调用 `source script/load_msvc_env.sh` 准备 MSVC 环境，所以 MSVC 预设不需要额外 export。
配置摘要会打印并落到 `out/build/<preset>/third_lib_build.conf`（键均为 `cmake_*` / `external_*` 风格）。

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
./script/cmake_tools.sh --preset msvc_x64_debug --configure --build --install
```

`code/` 已 gitignore；删除该目录后下次配置就回到"从 git 克隆"。

### 改三方库版本

版本全部集中在 `cmake/external_project/<repo>.cmake` 的 `GIT_TAG`：

| 仓库 | 当前版本 | 文件 |
| --- | --- | --- |
| cJSON | `v1.7.19` | `cmake/external_project/cjson.cmake` |
| googletest | `v1.18.0`（`BUILD_GMOCK=OFF`，只装 gtest） | `cmake/external_project/googletest.cmake` |

改完重新 `--configure --build --install` 该预设，然后按第 3、5 节刷新/打包。

> 父工程不设任何全局告警/优化 flags：本工程没有自己的编译目标，flags 不会被 `ExternalProject`
> 子构建继承。要给某个仓库加选项，写进它自己的 `CMAKE_ARGS`。

---

## 3. 同步给消费方

`release/<preset>/` 有两个来源：真实构建（第 2 节）和"配置片段刷新"。
只改了 `cmake/config/*.cmake`（例如更新接入脚本）而没有重新构建时，用镜像脚本同步：

```bash
./script/refresh_config_file.sh
```

它把 `cmake/config/*.cmake` 覆盖/新建到**每个** `release/<preset>/cmake/`，
并删除目标目录里已不在源清单中的 `*.cmake`（避免孤儿片段被打进发布包）；
同时生成多预设入口 `release/cmake/third_lib.cmake`（让消费方只写 `set(THIRD_LIB_ROOT <third_party>)` 即可）。

同步到 origin：

```bash
rm -rf ../origin/third_party/<preset>
cp -a release/<preset> ../origin/third_party/<preset>
# 多预设入口（脚本自己按编译器挑预设时用）
mkdir -p ../origin/third_party/cmake
cp -a release/cmake/third_lib.cmake ../origin/third_party/cmake/
```

---

## 4. 消费方接入：`cmake/third_lib.cmake`

每个预设的 `cmake/third_lib.cmake`（以及压缩包顶层的 `cmake/third_lib.cmake`、多预设入口
`release/cmake/third_lib.cmake`）是给消费方用的入口。一次 `include` 之后，路径、库名、
**该用哪个预设**都由脚本自动判断，消费方不再手写 `*_PATH` / `*_INC_PATH` / `*_LIB_PATH`，
也**不需要** `CMAKE_PRESET`（不是每个项目都有这个变量）。

### 最小示例

```cmake
cmake_minimum_required(VERSION 3.14)
project(demo LANGUAGES C CXX)

# 只指向“放多个预设的目录”（origin 里是 third_party/，本仓是 release/）。
# 也可以直接指向某个预设目录（如 third_party/msvc_x64_release）或解压后的包根目录。
set(THIRD_LIB_ROOT "${PROJECT_SOURCE_DIR}/third_party")
include("${THIRD_LIB_ROOT}/cmake/third_lib.cmake")

third_lib_add_packages()          # 自动加载该目录下存在的全部包
# 或者按需：third_lib_add_package(cjson) / (googletest)

add_executable(demo main.cpp)
target_link_libraries(demo PRIVATE third_lib::cjson)

add_executable(demo_test test.cpp)
target_link_libraries(demo_test PRIVATE GTest::gtest GTest::gtest_main)
```

> 前提：`${THIRD_LIB_ROOT}/cmake/third_lib.cmake` 必须存在。本仓 `release/cmake/third_lib.cmake`
> 就是多预设入口（由 `script/refresh_config_file.sh` 生成）；同步到 origin 时记得把 `release/cmake/`
> 也一起拷成 `third_party/cmake/`。

### 旧的单包写法（兼容）

老项目常写 `include("<预设目录>/cmake/cjson.cmake")`，然后自己拼 `CJSON_INC_PATH` /
`CJSON_LIB_PATH`。这个片段现在只是**转发**到同目录的 `third_lib.cmake`（路径解析、`CJSON_*`
变量、`third_lib::cjson` target 都只维护那一份），所以新旧写法可以混用：

```cmake
# 根目录 = 某个预设目录（不是多预设父目录）
include("${THIRD_LIB_ROOT}/cmake/cjson.cmake")

add_executable(app main.cpp)
target_include_directories(app PRIVATE ${CJSON_INC_PATH})
target_link_libraries(app PRIVATE third_lib::cjson)   # 或 ${CJSON_LIB_PATH}
```

> `cjson.cmake` 只存在于**预设目录**的 `cmake/` 下；多预设父目录（`third_party/`、`release/`）
> 的 `cmake/` 里只有 `third_lib.cmake`，那种根目录请用上面的新写法。


### 可用的 target

| target | 来源 | 说明 |
| --- | --- | --- |
| `third_lib::cjson` | `cjson/lib` + `cjson/bin` | Windows 下 `SHARED IMPORTED`：`IMPORTED_IMPLIB` 指向 `.lib`、`IMPORTED_LOCATION` 指向 `.dll` |
| `GTest::gtest` / `GTest::gtest_main` | `googletest` | 优先用 googletest 自带 `GTestConfig.cmake`（`find_package(GTest CONFIG)`）；缺失时手工建同名 target，消费方写法不变 |
| `third_lib::gtest` / `third_lib::gtest_main` | 同上 | `GTest::*` 的别名，便于统一前缀 |

include 目录、Windows 上的 import lib 与 dll 都由脚本设置好，不需要额外 `include_directories()` / `link_directories()`。

### 包根目录与预设怎么定位

包根目录按顺序：

1. 显式设置的 `THIRD_LIB_ROOT`；
2. 已定义的 `CMAKE_THIRD_PARTY_PATH`（origin 已有这个变量）；
3. 本脚本所在目录的上一级（即 `cmake/` 的父目录）。

拿到根目录后分两种情况：

- **单预设目录**（目录名形如 `*_debug` / `*_release`，如 `third_party/msvc_x64_release`）：
  目录名就是预设名，直接使用；
- **多预设父目录**（如 `third_party/`、`release/`）：按下面的顺序自动挑一个预设：

  1. 消费方显式设置 `THIRD_LIB_PRESET`；
  2. 按消费方**自己的**编译器与构建类型推断完整预设名并精确命中（见下表）；
  3. 同编译器族 + 同构建类型 → 同族任意 → 同构建类型任意 → 唯一候选；
  4. 都不行则 `FATAL_ERROR`，并列出可用预设、提示用 `THIRD_LIB_PRESET` 指定。

  > 脚本**不读**消费方的 `CMAKE_PRESET`：它未必等于 third_lib 的预设名，也可能与实际构建类型
  > 矛盾（如 `-DCMAKE_PRESET=msvc_x64_release` 配 Debug），拿它选包会绕过 MSVC ABI 护栏。
  > 想钉死预设请用 `THIRD_LIB_PRESET`。

推断表（消费方的编译器/构建类型 → third_lib 预设）：

| 消费方 | 推断出的 preset |
| --- | --- |
| MSVC + 64 位 | `msvc_x64_<debug\|release>` |
| MSVC + 32 位 | `msvc_x86_<debug\|release>` |
| clang-cl（`MSVC` 为真但编译器 ID 是 Clang） | `win_clang_cl_*` |
| Clang 目标 MSVC ABI | `win_clang_msvc_*` |
| Clang 目标 MinGW ABI | `win_clang_mingw_*` |
| 其他 Windows 编译器（gcc） | `win_mingw_*` |
| macOS Clang | `darwin_clang_*` |
| Linux Clang | `linux_clang_*` |
| Linux GCC | `linux_gnu_*` |

构建类型后缀：`CMAKE_BUILD_TYPE` 含 `debug` → `_debug`，否则（含空值、`Release`、
`RelWithDebInfo`、`MinSizeRel`、多配置生成器的首个配置）→ `_release`。

选中后只打印一行包目录路径，便于排查：

```text
-- third_lib: E:/code/third_lib/release/msvc_x64_release
```

其他开关：

- `THIRD_LIB_AUTOLOAD=ON` 时，include 即加载全部包（等价于省略 `third_lib_add_packages()`）；
- 脚本只写 `THIRD_LIB_PRESET`（选中结果），不改也不读消费方的 `CMAKE_PRESET`。
- 注意：脚本选的是"同名预设"，**不会**替消费方切换编译器；用 MSVC 配置却指向 `win_mingw_release`
  时，`.dll.a` 与 `.lib` 的命名差异会让 `find_library` 找不到（报错里会说明这一点）。

### origin 里的用法

origin 现状：`CMakeLists.txt` 里给 `CMAKE_THIRD_PARTY_PATH` 兜底为 `<src>/third_party`，
存在 `cmake/third_lib.cmake` 就 include；`src/CMakeLists.txt` 调 `third_lib_add_package(googletest)`
（拿不到时才 `find_package(GTest QUIET)`，最后才 `FetchContent`）：

```cmake
# origin/CMakeLists.txt（顶层）
if (NOT CMAKE_THIRD_PARTY_PATH)
    set(CMAKE_THIRD_PARTY_PATH "${PROJECT_SOURCE_DIR}/third_party" CACHE PATH "Default CMAKE_THIRD_PARTY_PATH third_party")
endif()
if (EXISTS "${CMAKE_THIRD_PARTY_PATH}/cmake/third_lib.cmake")
    include("${CMAKE_THIRD_PARTY_PATH}/cmake/third_lib.cmake")
endif()
```

```cmake
# origin/src/CMakeLists.txt
if (COMMAND third_lib_add_package)
    third_lib_add_package(googletest)
endif()
```

`third_party/` 是多预设父目录（`third_party/cmake/third_lib.cmake` 由同步步骤带过去），
脚本按 origin 的编译器与构建类型挑 `third_party/<preset>`，origin 不需要 `CMAKE_PRESET`。

### 运行期依赖

Windows 上 `cjson` 是 dll，`IMPORTED_LOCATION` 只解决链接；
运行时需要 dll 在可执行文件目录或 `PATH` 里：

```cmake
add_custom_command(TARGET demo POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
            $<TARGET_FILE:third_lib::cjson> $<TARGET_FILE_DIR:demo>)
```

---

## 5. 打包与发布

### 单预设打包

```bash
./script/package.sh --preset win_mingw_debug
# 默认版本取 CMakeLists.txt 的 THIRD_LIB_VERSION（当前 1.0.0）：
# -> out/pkg/third_lib-win_mingw_debug-v1.0.0.zip
# -> out/pkg/third_lib-win_mingw_debug-v1.0.0.zip.sha256

./script/package.sh --preset win_mingw_debug --tag v1.0.0-rc1   # 显式覆盖
```

Linux / macOS 生成 `.tar.gz`。压缩包内容 = `release/<preset>/` 全部文件 + 本文（`USAGE.md`），
解压到 `third_party/<preset>` 即可直接使用：

```bash
unzip third_lib-win_mingw_debug-v1.0.0.zip -d origin/third_party/win_mingw_debug
sha256sum -c third_lib-win_mingw_debug-v1.0.0.zip.sha256
```

`cmake -E tar` 负责压缩，Windows 上不依赖 `zip` / `7z`。

### GitHub Actions

`.github/workflows/build-release.yml`：

结构照 origin 的 `.github/workflows/cmake-multi-cmake-presets.yml`（矩阵 → 装编译器 → preset → 打包 → artifact → release）：

- **入口**：直接用 `CMakePresets.json`（`cmake --preset <p>` + `cmake --build --preset <p>_build`），
  不调用 `cmake_tools.sh`，也不需要 `load_msvc_env.sh`；
- **触发**：push / PR 到 `master` 只构建；推送 `v*` tag → 构建全部并创建 GitHub Release；`workflow_dispatch` 手动触发；
- **CI 预设（10 个）**：`win_clang_cl_debug`、`win_clang_cl_release`、`win_mingw_release`、
  `msvc_x64_debug`、`msvc_x64_release`、`msvc_x86_debug`、`msvc_x86_release`、
  `linux_gnu_release`、`linux_clang_release`、`darwin_clang_release`；
- **为什么只有 MSVC ABI 出 debug 包**：`msvc_*` / `win_clang_cl_*` / `win_clang_msvc_*` 的 Debug 用
  `/MDd` + `_ITERATOR_DEBUG_LEVEL=2`、Release 用 `/MD`，混用会 LNK2038，所以必须双份；
  MinGW / Linux / macOS 的 Debug 只多 `-g`（libstdc++ 运行时相同），ABI 不分叉，只出 release 即可，
  消费方用 Debug 构建时 `third_lib.cmake` 会自动退让到同族 `_release` 包；
- **编译器准备（只有 CI 需要）**：
  - clang-cl：`choco upgrade llvm --version=22.1.8` 并校验 `clang version 22.x`
    （VS 18 的 MSVC STL 14.52 要求 Clang 22+，runner 自带的 LLVM 20 会报 STL1000）；
  - MinGW：MSYS2 `pacman` 装 `mingw-w64-x86_64-{gcc,make}`，`C:\msys64\mingw64\bin` 加入 PATH；
  - MSVC：`ilammy/msvc-dev-cmd@v1` 导入 vcvars（`arch: x64`），把 `INCLUDE/LIB/PATH`
    写进 `GITHUB_ENV`，后面的 `cmake --preset msvc_x64_*` 才能找到 `cl.exe`；
- **clang-cl 为什么不需要 vcvars**：它会自己按 registry 找 MSVC 的 `INCLUDE/LIB`；
  `msvc_*`（cl.exe + Ninja）不行，必须显式导入；
- **不进 CI**：`msvc_x86_{debug,release}`、`win_clang_msvc_*`、`win_clang_mingw_*`
  （后两者 preset 里缓存了本机 `D:/Programs/LLVM_msvc/bin/clang.exe`），本地用
  `load_msvc_env.sh` + `cmake --preset` 构建后 `package.sh` 打包。
- **产物版本闸**：每个构建 job 在 install 后校验 `GTestConfigVersion.cmake` /
  `cJSONConfigVersion.cmake` 的 `PACKAGE_VERSION` 与 `cmake/external_project/*.cmake`
  的 pin 一致；不一致直接失败，避免旧产物被静默回写。改了 pin 之后要重新构建受影响的预设。

发布：

```bash
# 先改 CMakeLists.txt 的 THIRD_LIB_VERSION，更新 CHANGELOG.md，再打同名 tag
git tag v1.0.0
git push origin v1.0.0     # 完成后 Release 附件是 10 个包 + 各自 .sha256
```

用 `script/git_oper.sh` 代替手写 git（网络抖动时自动重试，遇到需要人处理的错误立即停）：

```bash
./script/git_oper.sh push master            # 推本地 master
./script/git_oper.sh push v1.0.0            # 推 tag（远端已有同名 tag 会失败）
./script/git_oper.sh push v1.0.0 -f         # = git push -f origin v1.0.0，tag 改指后重推
./script/git_oper.sh fetch --tags           # 把远端 tag 同步到本地（含被改写的）
./script/git_oper.sh pull master            # 拉远端 master 并 rebase
./script/git_oper.sh list                   # 看本地分支/tag
```

CI 会校验 `tag` 与 `THIRD_LIB_VERSION` 一致（`v1.0.0` ↔ `1.0.0`），不一致直接失败；
包名与 tag 完全一致：`third_lib-<preset>-v1.0.0.zip`。

**推 tag 会回写 `release/`**：`publish` job 下载 10 个 job 的安装树 artifact，
`rsync -a --delete` 到 master 的 `release/<preset>/`，提交 `ci: refresh release artifacts for <tag> [skip ci]`
（无变化则不提交；`[skip ci]` 防止再触发构建）。master push 只构建验证、不回写，
避免二进制产物反复刷新仓库历史。

`release/` 里现有的预设（可按需补）：

| 预设 | 入库产物 | 说明 |
| --- | --- | --- |
| `msvc_x64_{debug,release}` | 有 | CI 构建（tag 时刷新）；也可本地 `load_msvc_env.sh` + `cmake --preset` |
| `msvc_x86_{debug,release}` | 有 | CI 构建（`ARCHITECTURE=x86`）；也可本地构建 |
| `win_clang_msvc_{debug,release}` | 有 | 同上（Clang + MSVC ABI 目标），CI 不构建 |
| `win_mingw_release`、`win_clang_mingw_release`、`linux_gnu_release`、`linux_clang_release`、`darwin_clang_release` | 有 | 本地构建，tag 时 CI 会刷新 |
| `win_clang_cl_{debug,release}` | 有 | CI 生成（clang-cl 自带 MSVC 环境定位），tag 时刷新 |

非 MSVC ABI 的 `*_debug`（`win_mingw_debug`、`win_clang_mingw_debug`、`linux_gnu_debug`、
`linux_clang_debug`、`darwin_clang_debug`）不再生成也不再入库；消费方 Debug 构建会自动退让到
同族 `_release` 包（见第 4 节）。预设仍留在 `CMakePresets.json`，需要时可以本地构建。

---

## 6. 常见问题

**1）`bash: uname` 结果是 `Linux`，预设全部报错**
Windows 上 PATH 里的 `bash.exe` 可能是 WSL（`C:\windows\system32\bash.exe`，路径显示成 `/mnt/e/...`）。
显式用 Git Bash：

```bash
D:/ProgramFiles/Git/bin/bash.exe script/cmake_tools.sh --preset win_mingw_debug --configure
```

**2）`cl.exe is not a full path and was not found in the PATH`**
Ninja 生成器不会加载 vcvars（只影响 `msvc_*` 预设；CI 用 clang-cl，它会自己定位 MSVC，不存在这个问题）。
先 `export ARCHITECTURE=x64`（或 `x86`）再 `source ./script/load_msvc_env.sh`。
`load_msvc_env.sh` 用 `vswhere` 自动探测 VS，可用环境变量覆盖：
`VS_PATH`、`MSVC_VERSION`、`WIN_KITS_10`、`WINSDK_VERSION`。

**3）`$'\r': command not found` / `syntax error near unexpected token`**
脚本被 CRLF 化了。仓库已加 `.gitattributes`（`* text=auto eol=lf`）；本地若仍触发，
用 `dos2unix script/*.sh` 或 `git config core.autocrlf false` 后重新 checkout。

**4）`--clean` 把 `release/<preset>` 删了**
`release/<preset>` 是入库交付产物。`--clean` 默认只删 `out/build/<preset>`；
`--clean=install` / `--clean=all` 会删它，脚本会先打印 warning。误删后 `git checkout HEAD -- release/<preset>`。

**5）`ExternalProject_Add` 报需要 `HG_REPOSITORY`/`CVS_REPOSITORY` 之一**
本地源码分支（`if (EXISTS ${X_SRC_DIR}/CMakeLists.txt)`）必须带 `DOWNLOAD_COMMAND ""`，
否则 CMake 认为你没给下载方式。仓库已修正，若自行改动注意保留。

**6）第一次配置创建了空的 `code/<repo>/` 后行为异常**
判据是 `code/<repo>/CMakeLists.txt` 是否存在，不是目录是否存在。

**7）`third_lib: cjson 库里没有可链接的库文件`**
多半是**预设与消费方编译器不匹配**：找库用的后缀由消费方编译器决定
（MSVC 找 `.lib`，MinGW 找 `.dll.a`/`.a`）。用与消费方一致的预设重新构建，或改 `THIRD_LIB_ROOT`。

**8）`GTest::gtest` 找不到 / 需要 gmock**
本仓库只安装 gtest（`BUILD_GMOCK=OFF`，与 origin 的 `cmake/fetch_gtest.cmake` 一致），
需要 gmock 的工程请自行 `FetchContent`。旧版 `release/*` 里可能残留 `gmock*.lib`，属历史产物。

**9）`include` 报 could not find requested file**
`include()` 只能解析真实存在的路径。要么把 `THIRD_LIB_ROOT` 指向**预设目录**
（`third_party/<preset>`、解压后的包根目录、`release/<preset>`），要么指向多预设父目录但要保证
`<root>/cmake/third_lib.cmake` 存在（本仓为 `release/cmake/third_lib.cmake`，
同步到 origin 时是 `third_party/cmake/third_lib.cmake`）。详见第 4 节「包根目录与预设怎么定位」。

**10）预设选错了 / 想固定某个预设**
脚本按消费方编译器与构建类型推断；要覆盖就 `-DTHIRD_LIB_PRESET=<preset>`。
消费方的 `CMAKE_PRESET` 不参与选择（它的命名与构建类型未必和 third_lib 一致）。

---

## 7. 目录与文档索引

| 路径 | 作用 |
| --- | --- |
| `CMakeLists.txt` | 预设推断、`EXTERNAL_*` 路径、三方仓清单与 include 顺序 |
| `CMakePresets.json` | 18 个预设 + `<preset>_build` 构建预设（targets 含 `all`,`install`） |
| `cmake/preset_info.cmake` | 由编译器/系统推断 `CMAKE_PRESET`（与 origin 同名同内容） |
| `cmake/configure/configure_summary.cmake` | 生成 `out/build/<preset>/third_lib_build.conf` 并打印摘要 |
| `cmake/toolchains/*.cmake` | 8 个平台工具链（与 origin `cmake/toolchains/` 一致） |
| `cmake/external_project/*.cmake` | 每个三方仓一个文件：本地源码判断、URL/tag、`CMAKE_ARGS` |
| `cmake/config/*.cmake` | 安装到 `<prefix>/cmake/` 的消费端配置（含 `third_lib.cmake`） |
| `script/cmake_tools.sh` | 配置/构建/安装/清理入口 |
| `script/package.sh` | 打 `out/pkg/*.zip` / `*.tar.gz` + `.sha256` |
| `script/refresh_config_file.sh` | 把 `cmake/config/*.cmake` 镜像到 `release/*/cmake/`，并生成 `release/cmake/third_lib.cmake` |
| `script/load_msvc_env.sh` | **仅本地**：用 `vswhere` 探测 VS，导出 `cl.exe` 需要的环境变量（CI 用 clang-cl，不需要） |
| `script/git_oper.sh` | git 操作封装：`pull [<branch>]` / `push <分支\|tag> [-f]` / `fetch [--tags]` / `list`；仅网络类错误自动重试 |
| `release/<preset>/` | 交付产物（入库），含 `cmake/third_lib.cmake` |
| `release/cmake/` | 多预设入口：消费方 `set(THIRD_LIB_ROOT <third_party>)` 后直接 include |
| `docs/lessons.md` | 踩坑与经验记录 |
| `README.md` | 项目概览与与 origin 的对应关系 |
