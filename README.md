# ThirdPartyBuild

通用的三方库预编译/分发工程：用 `ExternalProject` 按预设克隆、编译、安装第三方库
（当前是 `cjson`、`googletest` 与 `sqlite3`），产物装到 `release/<preset>`，供**任意** CMake 工程消费 ——
消费方要么 `include(<root>/cmake/ThirdPartyBuildConfig.cmake)` 让脚本按自己的编译器/构建类型挑预设，
要么直接把 `CMAKE_PREFIX_PATH` 指向 `release/<preset>/<pkg>` 后 `find_package`。

与具体消费方无关；本机常见用法是把 `release/` 目录联接成某个工程的 `third_party/`
（例如 `mklink /J third_party E:\code\third-party-build\release`），但这只是消费方式之一。

**当前版本：v1.6.0**（`CMakeLists.txt` 里的 `set(THIRD_PARTY_BUILD_VERSION "1.6.0")`）。
发版就打同名 tag（`v1.6.0`）：CI 会校验 tag 与这个版本号一致，不一致直接失败。

> `release/` 是**构建产物，不进 git**（`.gitignore` 已忽略）。产物来源只有两个：
> 本地构建，或从 GitHub Release 下载压缩包（附 `.sha256` / `.manifest.json` / `SHA256SUMS.txt`）。

## 快速开始

在 **Git Bash / MSYS2** 终端里执行（脚本是 bash）。注意：Windows 上 PATH 里的 `bash.exe`
可能指向 WSL，而 WSL 的 `uname -s` 是 `Linux`、路径是 `/mnt/e/...`，会被脚本当成 Linux 预设；
请显式使用 Git Bash，例如 `D:/ProgramFiles/Git/bin/bash.exe script/cmake_tools.sh ...`。

```bash
# 查看可用预设
./script/cmake_tools.sh --preset=list

# 配置 + 构建 + 安装（示例：MSVC x64 Debug）
./script/cmake_tools.sh --preset win_msvc_x64_debug --configure --build --install

# 也可以分步执行
./script/cmake_tools.sh --preset win_msvc_x64_debug --configure
./script/cmake_tools.sh --preset win_msvc_x64_debug --build
./script/cmake_tools.sh --preset win_msvc_x64_debug --install

# 跑消费端冒烟测试（先 build + install）
./script/cmake_tools.sh --preset win_msvc_x64_debug --ctest

# 清理：默认只清 out/build/<preset>；install/all 才会删 release/<preset>（本地构建产物，可重新生成）
./script/cmake_tools.sh --preset win_msvc_x64_debug --clean
./script/cmake_tools.sh --preset win_msvc_x64_debug --clean=install
```

产物：`release/` 是交付根，`cmake --install` 一次写全——`release/<preset>/{cjson,googletest,sqlite3}/{include,lib,bin}`（sqlite3 同时出静态库、动态库和 `sqlite3` 命令行，见下）加上 `release/<preset>/cmake/` 的内层接入脚本、`release/cmake/` 的外层接入脚本。
`./script/cmake_tools.sh --list` 可以回看某次配置生成的全部参数。

本工程自身没有编译目标，所有编译都发生在 `ExternalProject` 子构建里，
因此 **父工程的编译/告警 flags 不会被子构建继承**；需要给某个三方仓加选项时，
改 `cmake/external_project/<repo>.cmake` 里的 `CMAKE_ARGS`。

## 目录结构

| 路径 | 作用 |
| --- | --- |
| `CMakeLists.txt` | 顶层：预设推断、`EXTERNAL_*` 路径、三方仓清单与 include 顺序 |
| `cmake/preset_info.cmake` | 由编译器/系统推断 `CMAKE_PRESET`（目录/产物命名唯一来源） |
| `cmake/configure/configure_summary.cmake` | 生成 `out/build/<preset>/third_party_build.conf` 并打印配置摘要 |
| `cmake/configure/build_config.conf.in` | 上面生成文件的模板；被 `script/cmake_tools.sh` source 回填参数 |
| `cmake/toolchains/*.cmake` | 8 个平台工具链（`<os>_<compiler>.cmake`） |
| `cmake/external_project/*.cmake` | 每个三方仓一个文件：源码目录判断、URL/tag、`CMAKE_ARGS`；cJSON 还多一步 install 后的 `cjson_relocatable.cmake` 改写（上游导出写死构建机路径）；sqlite3 上游没有 CMake 工程，用官方 amalgamation + 仓库内的驱动 `cmake/external_project/sqlite3/CMakeLists.txt`（静态库 + 动态库 + `sqlite3` 命令行） |
| `cmake/config/ThirdPartyBuildConfig.cmake` | 接入脚本的外层：只做路由（挑预设 → 定位 `release/<preset>/` → include 内层），与预设无关；`install` 写进 `release/cmake/` |
| `cmake/config/preset/ThirdPartyBuildConfig.cmake` | 接入脚本的内层模板：版本号、`CMAKE_PREFIX_PATH`、运行时部署函数；`install` 时按版本替换占位符，写进 `release/<preset>/cmake/` |
| `script/cmake_tools.sh` | 配置/构建/安装/清理入口 |
| `script/package.sh` | 把 `release/<preset>` 打成 `out/pkg/*.zip`（Windows）或 `*.tar.gz`（Linux/macOS）+ `.sha256` + `.manifest.json`，打包时注入 `cmake/ThirdPartyBuildConfig.cmake` 与 `USAGE.md` |
| `script/load_msvc_env.sh` | **仅本地（Git Bash/MSYS2）**：只导出 `cl.exe` + Ninja 需要的 `PATH/INCLUDE/LIB`，VS/MSVC/SDK 三处版本写在文件头（换机器改这三行；CI 用 clang-cl，不需要） |
| `script/load_msvc_env.ps1` | **仅本地（PowerShell）**：`vswhere` 定位 VS 后执行 `vcvarsall.bat`，把完整 VS 环境导入当前会话；需要 MSBuild / vcpkg / C++/WinRT 时用它替代上面的 `.sh`（点源执行：`. .\script\load_msvc_env.ps1 [-Architecture x86]`） |
| `script/load_mingw_env.sh` | **仅本地**：把 `msys2/ucrt64/bin` 放到 PATH 最前面，给 `win_mingw_*` / `win_clang_mingw_*` 的测试进程提供 `libstdc++-6.dll` 等运行时（缺目录会以 127 / `0xC0000135` 退出） |
| `script/git_oper.sh` | git 操作封装：`pull [<branch>]` / `push <分支\|tag> [-f]` / `fetch [--tags]` / `list`；只有网络类错误自动重试，`non-fast-forward`、冲突、tag 已存在等需要人处理的错误立即退出 |
| `.github/workflows/build-release.yml` | CI：10 个预设矩阵构建、打包；推 tag 时发 Release（包 + `.sha256` + manifest + `SHA256SUMS.txt`），**不回写仓库** |
| `test/consumer/` | 消费端冒烟测试工程（**独立 CMake 工程，不参与本仓构建**）：对 `release/cmake/` 做 `find_package` + 编译 + 链接 + 运行（gtest 写测试），并验证安装后 exe 能找到 dll；`ctest --preset <configurePreset>_ctest` 驱动，如 `win_msvc_x64_debug_ctest` |
| `release/<preset>/` | **产物层**（**不进 git**）：交付产物 `cjson/`、`googletest/`、`sqlite3/` + 内层接入脚本 `cmake/`，可整目录拷给消费方或打包；origin 的 junction 与 CI 都指这里 |
| `release/cmake/` | **产物层**（**不进 git**）：外层接入脚本 `ThirdPartyBuildConfig.cmake` + `preset_info.cmake`，消费方整目录拷成 `third_party/cmake/`；由 `cmake --install` 写出 |
| `out/build/<preset>/` | **缓存层**（**不进 git**）：本工程自己的构建目录（CMakeCache/生成器文件/`third_party_build.conf`） |
| `out/external/<preset>/<repo>/{build,prefix}/` | **缓存层**（**不进 git**）：三方仓的中间状态（BINARY_DIR、ExternalProject PREFIX）；步骤标记在 `build/.stamp/`，删 `build/` 即删进度，`build/` 与 `prefix/` 一起删即可 |
| `out/pkg/` | **缓存层**（**不进 git**）：`script/package.sh` 的打包输出 |
| `code/<repo>/` | **源码输入层**（**不进 git**）：优先用本地源码，否则 clone；sqlite3 是解压后的 amalgamation。里面可能有你手改过的源码，删了要重新下载，不要当缓存随手删 |
| `docs/usage.md` | 使用说明：构建/刷新、消费方接入、打包发布、常见问题（同时作为压缩包里的 `USAGE.md`） |
| `docs/lessons.md` | 踩坑与经验记录（改脚本/CMake 前值得扫一眼） |
| `CHANGELOG.md` | 版本变更记录，与 `CMakeLists.txt` 的 `THIRD_PARTY_BUILD_VERSION` 对应 |

## 设计要点

- **产物即产品**：每个三方仓一个 `cmake/external_project/<repo>.cmake`，负责定位源码
  （优先 `code/<repo>`，否则 git clone）、传各自的 `CMAKE_ARGS`、装到 `release/<preset>/<repo>`。
- **消费方不需要 `ExternalProject`**：它们直接 `find_package` 预编译产物；是否同时保留
  “源码内联构建”（`FetchContent`/submodule）由消费方自己决定，与本仓无关。
- **一预设一前缀**：`release/<preset>/{cjson,googletest,sqlite3}` 各自可独立消费——
  三个包都自带 `<Pkg>Config.cmake`（sqlite3 还有静态库的 `SQLite3Static`），
  预设目录可单独拷走 / 解压即用。
- **三层目录，删除代价完全不同**：
  - `out/` **缓存层**：随时可删。`out/build/<preset>/` 是本工程构建目录，改父
    `CMakeLists.txt`/`cmake/**` 就得重配（秒级）；`out/external/<preset>/<repo>/` 是三方仓的
    build/prefix（步骤标记在 `build/.stamp/`），删了要重新 configure + 编译（分钟级，有本地源码时
    不重新下载）；`out/pkg/` 是打包输出。`--clean=build` 只清本工程，`--clean=external` 清某个预设的三方仓状态。
  - `release/` **产物层**：可重建，但别顺手删——`release/<preset>/<repo>` 是交付物，对外是路径契约：
    origin 的 `third_party` junction 指向它、`script/package.sh` 从这里打包、CI 从这里取产物，
    `release/cmake/` 还是消费方接入脚本的唯一一份。只有 `--clean=install` / `--clean=all`
    会删 `release/<preset>`（带 warning），`release/cmake/` 是共享的、跟着预设一起写、不单独删。
  - `code/<repo>/` **源码输入层**：可能是你手改过的工作副本，删了要重新 clone/解压（网络差时很痛），
    不属于缓存；因此故意留在仓库根、不放进 `out/`。
- **ABI 只在 MSVC 族分叉**：`win_msvc_*`、`win_clang_cl_*`、`win_clang_msvc_*` 的 Debug(`/MDd`)
  与 Release(`/MD`) 包不能互换，其余族 Debug 只多 `-g`。
- **只发布 `gtest`**（`BUILD_GMOCK=OFF`）：`gmock` 需要额外依赖，且当前没有消费方。
- **18 个预设**：`<平台>_<编译器>_{debug,release}`，见「预设」表。
- 历史变更见 `CHANGELOG.md`，踩坑记录见 `docs/lessons.md`。

## 打包与发布

单个预设打包（产物不进 git，`out/` 已在 `.gitignore` 里）：

```bash
./script/package.sh --preset win_mingw_debug
# 默认版本取 CMakeLists.txt 的 THIRD_PARTY_BUILD_VERSION -> v1.6.0
# -> out/pkg/ThirdPartyBuild-win_mingw_debug-v1.6.0.zip
# -> out/pkg/ThirdPartyBuild-win_mingw_debug-v1.6.0.zip.sha256
# -> out/pkg/ThirdPartyBuild-win_mingw_debug-v1.6.0.manifest.json（包版本 + 库文件逐项 SHA256）

./script/package.sh --preset win_mingw_debug --tag v1.6.0-rc1   # 显式覆盖包名里的版本
```

压缩包顶层是 `<preset>/`（`release/<preset>/` 的全部内容：`cjson/`、`googletest/`、`sqlite3/`）、
`cmake/`（接入脚本 + 预设推断）与 `USAGE.md`（即 `docs/usage.md`），解压到消费方的 `third_party/` 即可：

```bash
unzip ThirdPartyBuild-win_mingw_debug-v1.6.0.zip -d ../my_project/third_party
sha256sum -c ThirdPartyBuild-win_mingw_debug-v1.6.0.zip.sha256   # 校验
```

解压后是 `<third_party>/<preset>/{cjson,googletest,sqlite3}` + `<third_party>/cmake/`，正好是接入脚本
要求的布局，直接 `include("${PROJECT_SOURCE_DIR}/third_party/cmake/ThirdPartyBuildConfig.cmake")`。

`cmake -E tar` 负责压缩，所以 Windows 上不依赖 `zip`/`7z` 是否安装。

### GitHub Actions

`.github/workflows/build-release.yml`：

结构：矩阵 + 装编译器 + `cmake --preset` 构建 + 打包。

- **入口**：只用 `CMakePresets.json` —— `cmake --preset <p>` + `cmake --build --preset <p>_build`
  （`<p>_build` 只构建 `all`；三方仓在自己的 ExternalProject 步骤装到 `release/<p>`，
  接入脚本由 `cmake --install` 写出，所以 Makefile 生成器上没有 `install` 目标），不调用 `script/cmake_tools.sh`。
- **触发**：推 `v*` tag 时构建全部预设并发布 Release；push/PR 到 `master` 和手动 `workflow_dispatch` 只上传 artifacts。
- **CI 预设**（10 个）：`win_clang_cl_debug`、`win_clang_cl_release`、`win_mingw_release`、
  `win_msvc_x64_debug`、`win_msvc_x64_release`、`win_msvc_x86_debug`、`win_msvc_x86_release`、
  `linux_gnu_release`、`linux_clang_release`、`darwin_clang_release`。
- **为什么只有 MSVC ABI 出 debug 包**：`win_msvc_*` / `win_clang_cl_*` / `win_clang_msvc_*` 在 Debug 下用
  `/MDd` + `_ITERATOR_DEBUG_LEVEL=2`、Release 用 `/MD`，混用必然 LNK2038，必须双份；MinGW / Linux / macOS
  的 Debug 只多 `-g`（libstdc++ 运行时相同），ABI 不分叉，所以只出 release。接入脚本按消费方编译器与
  构建类型推断预设名；非 MSVC ABI 族推断出 `*_debug` 但目录不存在时，退回同族 `*_release`（只退一次，
  本地自己构建过 `*_debug` 则优先用那个）。
- **编译器准备**（仅 CI 步骤，跟 preset 无关）：
  - clang-cl：`choco upgrade llvm --version=22.1.8` 并校验 `clang version 22.x`
    （VS 18 的 MSVC STL 14.52 要求 Clang 22+，runner 自带的 LLVM 20 会报 STL1000）；
  - MinGW：用 MSYS2 `pacman` 装 `mingw-w64-ucrt-x86_64-{gcc,make}`，把 `C:\msys64\ucrt64\bin` 加入 PATH。
- **不需要 MSVC 环境**：clang-cl 会自己定位 MSVC 的 `INCLUDE/LIB`（走注册表），所以 CI 里没有
  `vcvars`，也不 `source script/load_msvc_env.sh`（那个脚本只服务本地的 `win_msvc_*` 预设）。
- **不进 CI**：`win_msvc_{x64,x86}_{debug,release}`（cl.exe + Ninja 必须先导入 vcvars）、
  `win_clang_msvc_*` 与 `win_clang_mingw_*`（依赖本机 clang/clang++ 与 MinGW sysroot），
  这三族仍在本地用 `script/load_msvc_env.sh` + `cmake --preset` 构建，产物同样用 `package.sh` 打包。
  其中 `win_clang_*` 预设要求 `clang.exe` / `clang++.exe` **在 PATH 里**（toolchain 文件只写文件名，
  不再缓存写死的安装路径）；MinGW 目标的预设还要求 `ucrt64\bin`（gcc 与 sysroot）在 PATH 里：
  ```bash
  export PATH="/d/ProgramFiles/LLVM/bin:/d/ProgramFiles/msys2/ucrt64/bin:$PATH"
  cmake --preset win_clang_msvc_release && cmake --build --preset win_clang_msvc_release_build
  ```

发布流程：

```bash
# 1. 先把 CMakeLists.txt 里的 THIRD_PARTY_BUILD_VERSION 改成要发的版本
#    并同步更新 CHANGELOG.md
# 2. 打同名 tag 并推送
git tag v1.6.0
git push origin v1.6.0     # 触发 workflow，完成后 Release 附件里是 10 个包
                           # + 各自 .sha256 + .manifest.json，外加汇总的 SHA256SUMS.txt
```

CI 第一步会校验 `tag` 与 `THIRD_PARTY_BUILD_VERSION` 一致（`v1.6.0` ↔ `1.6.0`），不一致直接失败，
避免打错版本号；包名里的版本与 tag 完全相同（`third_party_build-win_msvc_x64_release-v1.6.0.zip`）。
打包后还有一道 `Verify manifest against pins`：直接复核压缩包里 manifest 记录的各包版本与
`GTEST_GIT_TAG`/`CJSON_GIT_TAG`/`SQLITE3_VERSION` 一致。

**Release 是幂等的**：`release` job 上传前会先 `gh release delete <tag> --yes` 删掉同名 Release
（tag 本身保留）。所以挪 tag 后重推，得到的 Release 只包含本次构建的附件，不会残留旧文件。

**产物不回写仓库**：`release/` 已 gitignore，CI 没有 `publish` job。master push 只验证能构建
并上传 artifact；tag 触发时只发 Release。这样二进制不会进入 git 历史。

### 预设与产物覆盖

| 预设 | 是否由 CI 产出 | 说明 |
| --- | --- | --- |
| `win_msvc_x64_debug`、`win_msvc_x64_release`、`win_msvc_x86_debug`、`win_msvc_x86_release` | 是 | `msvc` 编译器族（`ilammy/msvc-dev-cmd` 导入 vcvars，`arch` 跟着 preset 走） |
| `win_clang_cl_debug`、`win_clang_cl_release` | 是 | clang-cl（≥22，CI 里 `choco` 装 LLVM 22） |
| `win_mingw_release`、`linux_gnu_release`、`linux_clang_release`、`darwin_clang_release` | 是 | 各平台 release |
| `win_clang_msvc_{debug,release}`、`win_clang_mingw_{debug,release}`、`win_mingw_debug`、其余 `*_debug` | 否 | 本地构建（`win_clang_*` 需要 PATH 里有 clang/clang++ 与 MinGW sysroot；后者非 MSVC ABI，不需要 debug 包） |

非 MSVC ABI 的 debug 预设（`win_mingw_debug`、`win_clang_mingw_debug`、`linux_gnu_debug`、
`linux_clang_debug`、`darwin_clang_debug`）**不再生成、也不再分发**：这些平台 Debug/Release ABI 相同，
接入脚本推断出 `*_debug` 但目录不存在时会退回同族 `*_release`（只退一次），所以消费方用 Debug 构建
不受影响；本地自己构建过 `*_debug` 则优先用它。预设本身仍保留在 `CMakePresets.json` 里。

## 第三方库版本

| 仓库 | 地址 | 版本/分支 |
| --- | --- | --- |
| cJSON | https://github.com/DaveGamble/cJSON.git | `v1.7.19` |
| googletest | https://github.com/google/googletest.git | `v1.18.0`（仅 gtest，`BUILD_GMOCK=OFF`） |
| sqlite3 | https://www.sqlite.org/2026/sqlite-amalgamation-3540100.zip | `3.54.1`（官方 amalgamation；**静态库 + 动态库 + 命令行**，SHA256 钉死在 `sqlite3.cmake`） |

> `utils` 与 `mockcpp` 已移除：本仓只需要维护**有人消费**的库，二者已无消费方。
>
> cJSON 目前也没有消费方，但它体积小（每个预设约 200KB）、用途广，
> 保留备用：消费方需要时 `find_package(cJSON CONFIG REQUIRED)` 即可接入，无需再补 `external_project`。

`code/<repo>/CMakeLists.txt` 存在时直接使用该本地源码目录，不存在时才 `git clone`
（便于离线/内网改源码调试）。sqlite3 例外：上游没有 CMake 工程，判据是 `code/sqlite3/sqlite3.c`
（可以是解压后的 amalgamation 包，也可以只放 `sqlite3.c`/`sqlite3.h`），没有时下载上面那个 zip。

### sqlite3 的三个产物

`<preset>/sqlite3/` 下同时产出静态库、动态库和命令行。**默认走动态库**（和 cJSON 一致，符合“预编译分发包”的语义）：
导入库保持 `sqlite3` 这个名字，静态库统一加 `_static` 后缀，保证 `find_package(SQLite3)` 命中动态库。

| 文件 | 是什么 | 用途 |
| --- | --- | --- |
| `lib/sqlite3.lib`（MSVC）/ `lib/libsqlite3.dll.a`（MinGW）/ `lib/libsqlite3.so*`、`lib/libsqlite3.dylib` | 动态库的导入库/共享库 | `find_package(SQLite3)` 默认命中它 |
| `bin/sqlite3.dll`（MSVC/MinGW）/ `lib/libsqlite3.so*`、`lib/libsqlite3.dylib` | 动态库本体 | 运行期需要随 exe 分发（Windows）或用 rpath 找到 |
| `lib/sqlite3_static.lib`（MSVC）/ `lib/libsqlite3_static.a`（MinGW、Linux、macOS） | 静态库 | 要静态链接时用 `find_package(SQLite3Static CONFIG)` → `SQLite3::SQLite3Static` |
| `bin/sqlite3` / `bin/sqlite3.exe` | SQLite 命令行 | 手工查询 `.db`、验证产物；静态链接，不依赖 dll；没有 `shell.c` 时跳过构建 |
| `include/sqlite3.h`、`include/sqlite3ext.h` | 头文件 | 静态/动态共用 |
| `lib/cmake/SQLite3/`、`lib/cmake/SQLite3Static/` | 本包自带的 CMake 包配置 | 把 `<preset>/sqlite3` 加进 `CMAKE_PREFIX_PATH` 后直接 `find_package`，不依赖接入脚本 |

- **默认动态**：sqlite3 包自带 `lib/cmake/SQLite3/`，把 `<preset>/sqlite3` 加进 `CMAKE_PREFIX_PATH`
  （或直接 include 仓库的 `ThirdPartyBuildConfig.cmake`）后：
  ```cmake
  find_package(SQLite3 CONFIG REQUIRED)      # 不带 CONFIG 则走 CMake 自带 FindSQLite3
  target_link_libraries(${PROJECT_NAME} PRIVATE SQLite3::SQLite3)
  third_party_build_deploy_runtime_libraries(${PROJECT_NAME} sqlite3)   # 构建后拷 dll
  ```
- **要静态**：sqlite3 包另有 `lib/cmake/SQLite3Static/`，不依赖接入脚本，单独 `find_package` 即可用：
  ```cmake
  find_package(SQLite3Static CONFIG REQUIRED)
  target_link_libraries(${PROJECT_NAME} PRIVATE SQLite3::SQLite3Static)
  ```
- **命令行**：`<preset>/sqlite3/bin/sqlite3 --version` 应输出 `3.54.1 ...`；打包时 `bin/` 和 `lib/`
  都会进压缩包与 manifest，运行期不需要额外安装。

## 消费方一键接入 `cmake/ThirdPartyBuildConfig.cmake`

`ThirdPartyBuildConfig.cmake` 分两层，都**不读任何输入**：

- **外层**（`<third_party>/cmake/ThirdPartyBuildConfig.cmake`）只做路由：按消费方自己的编译器与构建类型推断预设名
  （与 `cmake/preset_info.cmake` 是同一份实现），定位 `<third_party>/<preset>/`，然后 include 该预设目录下的内层脚本。
  包目录位置完全由**脚本自己所在的位置**决定，消费方不需要设根目录变量，也不需要 `CMAKE_PRESET`。
- **内层**（`<third_party>/<preset>/cmake/ThirdPartyBuildConfig.cmake`）只处理这个预设的包：版本号、把
  `googletest`/`cjson`/`sqlite3` 加进 `CMAKE_PREFIX_PATH`、注册运行时部署函数。它不依赖外层，单独取走也能用。

```cmake
# 把本仓 release/cmake/ 整个目录拷成 <consumer>/third_party/cmake/，然后：
include("${PROJECT_SOURCE_DIR}/third_party/cmake/ThirdPartyBuildConfig.cmake")

find_package(cJSON CONFIG REQUIRED)        # → cjson
find_package(GTest CONFIG REQUIRED)        # → GTest::gtest / GTest::gtest_main
find_package(SQLite3 CONFIG REQUIRED)      # → SQLite3::SQLite3（动态，带 dll 路径；不加 CONFIG 则走 FindSQLite3）

target_link_libraries(${PROJECT_NAME} PRIVATE cjson SQLite3::SQLite3)
target_link_libraries(${PROJECT_NAME}_test PRIVATE GTest::gtest GTest::gtest_main)
```

可用的 target：

| target | 来源 | 说明 |
| --- | --- | --- |
| `cjson` | `cjson/lib/cmake/cJSON/` | cJSON 上游导出；构建时已被改写为可重定位，`IMPORTED_IMPLIB`/`IMPORTED_LOCATION` 都按自身位置推导 |
| `GTest::gtest` / `GTest::gtest_main` | `googletest/lib/cmake/GTest/` | googletest 自带 `GTestConfig.cmake`，本身可重定位 |
| `SQLite3::SQLite3` | `sqlite3/lib/cmake/SQLite3/`（本仓生成） | `find_package(SQLite3 CONFIG)`：动态库默认，target 同时带 `IMPORTED_IMPLIB` 与 dll 路径；`SQLite::SQLite3` 作为旧名转发 |
| `SQLite3::SQLite3Static` | `sqlite3/lib/cmake/SQLite3Static/`（本仓生成） | `find_package(SQLite3Static CONFIG)`：静态库，Linux/macOS 自动带 `dl`/`pthread` |
| 不带 `CONFIG` 时 | CMake 自带 `FindSQLite3` | 旧用法仍可用：MODULE 模式在前缀路径下找 `include/sqlite3.h` + `lib/`，默认命中动态库的导入库 |

行为细节：

- **外层只做一层路由**：`<third_party>/cmake/ThirdPartyBuildConfig.cmake` → `<third_party>/<preset>/`；
  目录不存在直接 `FATAL_ERROR`（提示先构建该预设）。不回退、不去相邻目录猜、不枚举包名（包里删掉某个包不影响定位）。
  预置目录里没有内层脚本时同样 `FATAL_ERROR`（1.4.0 起的包都带）。
- **预设名**：与 ThirdPartyBuild 自己构建时同名（MSVC x64 → `win_msvc_x64_*`、clang-cl → `win_clang_cl_*`、
  `win_clang_msvc_*`、MinGW → `win_mingw_*`、Linux GCC → `linux_gnu_*`、macOS → `darwin_clang_*`…）；
  `CMAKE_BUILD_TYPE` 含 `debug` 取 `_debug`，其余（`Release` / `RelWithDebInfo` / 多配置生成器）一律 `_release`。
- 选中后只打印一行包目录：`ThirdPartyBuild: E:/code/third-party-build/release/win_msvc_x64_release`。
  **脚本不读消费方的 `CMAKE_PRESET`**：它未必等于 ThirdPartyBuild 的预设名，也可能与实际构建类型矛盾
  （例如 `-DCMAKE_PRESET=xxx_release` 配 Debug），拿它选包会绕过 MSVC ABI 护栏。
- 接入目录分成两处、`cmake --install` 一次写出：外层 `release/cmake/`（`ThirdPartyBuildConfig.cmake` 路由 +
  `preset_info.cmake` 预设名推断的唯一实现，本仓顶层构建也 include 它）、内层 `release/<preset>/cmake/`（随包交付）。
  GitHub Release 压缩包顶层的 `cmake/` 由 `script/package.sh` 打包时注入——压缩包解压到 `third_party/` 后直接
  `include("third_party/cmake/ThirdPartyBuildConfig.cmake")` 即可。
- 只想 vendored 单个预设目录时：把 `<preset>/cmake/ThirdPartyBuildConfig.cmake` 放到它自己的 `cmake/` 下直接 include，
  或者干脆自己 `list(APPEND CMAKE_PREFIX_PATH "<preset>/googletest" "<preset>/cjson" "<preset>/sqlite3")` 后 `find_package`。
- 脚本输出变量：`ThirdPartyBuild_VERSION`（ThirdPartyBuild 自身版本，`THIRD_PARTY_BUILD_VERSION` 同值）、`THIRD_PARTY_BUILD_ROOT`
  （包目录）、`THIRD_PARTY_BUILD_PRESET`（推断出的预设名）。
  脚本把 `<root>/{cjson,googletest,sqlite3}` 无条件加进 `CMAKE_PREFIX_PATH`（不存在的条目 find_package 会跳过），
  所以包缺失的报错来自 `find_package` 自己（含它找过的路径）。
  版本号在生成时从 `CMakeLists.txt` 的 `THIRD_PARTY_BUILD_VERSION` 填入（占位符 `@THIRD_PARTY_BUILD_VERSION@`），
  消费方可以据此做版本闸：`if (ThirdPartyBuild_VERSION VERSION_LESS "1.3") message(FATAL_ERROR ...) endif()`；
  三方包自身版本仍以各包自带 `<Pkg>ConfigVersion.cmake` 为准（sqlite3 例外：没有 `ConfigVersion.cmake`，
  版本只能读 `include/sqlite3.h` 的 `SQLITE_VERSION`）。

- **运行时库部署**：脚本额外提供 `third_party_build_deploy_runtime_libraries(<target> [<pkg>...])`
  （构建后把 dll 拷到 exe 目录）与 `third_party_build_install_runtime_libraries(<dir> [<pkg>...])`
  （安装时拷到指定目录）。不带包名 = 当前预设全部包的 dll；只按后缀收集，不会带进
  `sqlite3.exe`/`.lib`/`.a`。Windows 上链了 cJSON（只有 dll）时基本必用第一行。

### 消费方顶层接入示例

把这段放进消费方工程的顶层 `CMakeLists.txt`（在 `add_subdirectory` 之前）：

```cmake
set(THIRD_PARTY_BUILD_DIR "${PROJECT_SOURCE_DIR}/third_party")
if (EXISTS "${THIRD_PARTY_BUILD_DIR}/cmake/ThirdPartyBuildConfig.cmake")
    include("${THIRD_PARTY_BUILD_DIR}/cmake/ThirdPartyBuildConfig.cmake")
endif()
```

子目录里只需要 `find_package(GTest CONFIG QUIET)`，找不到再走自己的 `FetchContent` 兜底
（三方库目录未准备时自动退化，不会硬失败）。

