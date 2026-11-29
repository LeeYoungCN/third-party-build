# ThirdPartyBuild

为 [`origin`](https://github.com/LeeYoungCN/origin) 项目构建、刷新第三方库的 CMake 工程：
用 `ExternalProject` 克隆/编译 `cjson`、`googletest`，安装到 `release/<preset>`；
把该目录整体拷到 origin 的 `third_party/<preset>`（或做成目录联接）即可被 origin 使用。

**当前版本：v1.2.0**（`CMakeLists.txt` 里的 `set(THIRD_PARTY_BUILD_VERSION "1.2.0")`）。
发版就打同名 tag（`v1.2.0`）：CI 会校验 tag 与这个版本号一致，不一致直接失败。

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
./script/cmake_tools.sh --preset msvc_x64_debug --configure --build --install

# 也可以分步执行
./script/cmake_tools.sh --preset msvc_x64_debug --configure
./script/cmake_tools.sh --preset msvc_x64_debug --build
./script/cmake_tools.sh --preset msvc_x64_debug --install

# 清理：默认只清 out/build/<preset>；install/all 才会删 release/<preset>（本地构建产物，可重新生成）
./script/cmake_tools.sh --preset msvc_x64_debug --clean
./script/cmake_tools.sh --preset msvc_x64_debug --clean=install
```

产物：`release/<preset>/{cjson,googletest}/{include,lib,bin}`；消费端接入脚本只有一份 `release/cmake/ThirdPartyBuildConfig.cmake`。
`./script/cmake_tools.sh --list` 可以回看某次配置生成的全部参数。

本工程自身没有编译目标，所有编译都发生在 `ExternalProject` 子构建里，
因此 **父工程的编译/告警 flags 不会被子构建继承**；需要给某个三方仓加选项时，
改 `cmake/external_project/<repo>.cmake` 里的 `CMAKE_ARGS`。

## 目录结构

| 路径 | 作用 |
| --- | --- |
| `CMakeLists.txt` | 顶层：预设推断、`EXTERNAL_*` 路径、三方仓清单与 include 顺序 |
| `cmake/preset_info.cmake` | 由编译器/系统推断 `CMAKE_PRESET`（与 origin 的 `preset_info.cmake` 相同） |
| `cmake/configure/configure_summary.cmake` | 生成 `out/build/<preset>/third_party_build.conf` 并打印配置摘要 |
| `cmake/configure/build_config.conf.in` | 上面生成文件的模板；被 `script/cmake_tools.sh` source 回填参数 |
| `cmake/toolchains/*.cmake` | 各平台工具链（与 origin `cmake/toolchains/` 一致） |
| `cmake/external_project/*.cmake` | 每个三方仓一个文件：源码目录判断、URL/tag、`CMAKE_ARGS`；cJSON 还多一步 install 后的 `cjson_relocatable.cmake` 改写（上游导出写死构建机路径） |
| `cmake/config/*.cmake` | 消费端接入脚本的源，只有 `ThirdPartyBuildConfig.cmake`（纯路由：挑预设 + 把 `googletest`/`cjson` 的包配置目录加进 `CMAKE_PREFIX_PATH`），由 `script/refresh_config_file.sh` 同步到 `release/cmake/` |
| `script/cmake_tools.sh` | 配置/构建/安装/清理入口 |
| `script/package.sh` | 把 `release/<preset>` 打成 `out/pkg/*.zip`（Windows）或 `*.tar.gz`（Linux/macOS）+ `.sha256` + `.manifest.json`，打包时注入 `cmake/ThirdPartyBuildConfig.cmake` 与 `USAGE.md` |
| `script/load_msvc_env.sh` | **仅本地**：用 `vswhere` 自动探测 VS，导出 `cl.exe` 需要的 `PATH/INCLUDE/LIB/LIBPATH`（CI 用 clang-cl，不需要） |
| `script/git_oper.sh` | git 操作封装：`pull [<branch>]` / `push <分支\|tag> [-f]` / `fetch [--tags]` / `list`；只有网络类错误自动重试，`non-fast-forward`、冲突、tag 已存在等需要人处理的错误立即退出 |
| `.github/workflows/build-release.yml` | CI：10 个预设矩阵构建、打包；推 tag 时发 Release（包 + `.sha256` + manifest + `SHA256SUMS.txt`），**不回写仓库** |
| `script/refresh_config_file.sh` | 把 `cmake/config/*.cmake` 镜像到本地的 `release/cmake/`（并删除过期片段） |
| `release/<preset>/` | 本地构建产物（**不进 git**）：只有 `cjson/`、`googletest/` |
| `docs/usage.md` | 使用说明：构建/刷新、消费方接入、打包发布、常见问题（同时作为压缩包里的 `USAGE.md`） |
| `docs/lessons.md` | 踩坑与经验记录（改脚本/CMake 前值得扫一眼） |
| `CHANGELOG.md` | 版本变更记录，与 `CMakeLists.txt` 的 `THIRD_PARTY_BUILD_VERSION` 对应 |

## 与 origin 的对应关系（2026-11-28 对照结果）

| ThirdPartyBuild | origin | 说明 |
| --- | --- | --- |
| `cmake/preset_info.cmake` | `cmake/preset_info.cmake` | 同名同内容 |
| `cmake/configure/configure_summary.cmake` | `cmake/configure/configure_summary.cmake` | 本工程写 `third_party_build.conf`，origin 写 `origin_build.conf` |
| `cmake/configure/build_config.conf.in` | `cmake/configure/build_config.conf.in` | 键名沿用 `cmake_*` 风格 |
| `cmake/toolchains/` | `cmake/toolchains/` | 8 个工具链一一对应 |
| `cmake/external_project/*.cmake` | —（origin 用 `FetchContent`） | ThirdPartyBuild 独有：负责下载与安装 |
| `release/<preset>` | `third_party/<preset>` | origin 侧是拷贝，不是引用 |

与旧版相比的变化：`toolchain_files/` → `toolchains/`、`get_cmake_preset.cmake` → `preset_info.cmake`、
`cmake_configure_info.cmake` + `cmake_configure.conf.in` → `configure/configure_summary.cmake` +
`configure/build_config.conf.in`；删除 `mockcpp`（origin 已不再使用）；`googletest` 关闭 `gmock`
（与 origin 的 `fetch_gtest.cmake` 一致）；新增 `win_clang_cl_*` 预设，使 18 个预设与 origin 的
`third_party/` 目录一一对齐。

## 打包与发布

单个预设打包（产物不进 git，`out/` 已在 `.gitignore` 里）：

```bash
./script/package.sh --preset win_mingw_debug
# 默认版本取 CMakeLists.txt 的 THIRD_PARTY_BUILD_VERSION -> v1.2.0
# -> out/pkg/ThirdPartyBuild-win_mingw_debug-v1.2.0.zip
# -> out/pkg/ThirdPartyBuild-win_mingw_debug-v1.2.0.zip.sha256
# -> out/pkg/ThirdPartyBuild-win_mingw_debug-v1.2.0.manifest.json（包版本 + 库文件逐项 SHA256）

./script/package.sh --preset win_mingw_debug --tag v1.2.0-rc1   # 显式覆盖包名里的版本
```

压缩包内是 `release/<preset>/` 的全部内容（`cjson/`、`googletest/`、`cmake/`）
外加一份 `USAGE.md`（即 `docs/usage.md` 使用说明），解压到消费方的 `third_party/<preset>` 即可：

```bash
unzip ThirdPartyBuild-win_mingw_debug-v1.2.0.zip -d origin/third_party/win_mingw_debug
sha256sum -c ThirdPartyBuild-win_mingw_debug-v1.2.0.zip.sha256   # 校验
```

`cmake -E tar` 负责压缩，所以 Windows 上不依赖 `zip`/`7z` 是否安装。

### GitHub Actions

`.github/workflows/build-release.yml`：

结构参考 origin 的 `.github/workflows/cmake-multi-cmake-presets.yml`（矩阵 + 装编译器 + preset 构建 + 打包）：

- **入口**：只用 `CMakePresets.json` —— `cmake --preset <p>` + `cmake --build --preset <p>_build`
  （`<p>_build` 只构建 `all`；安装由各三方仓自己的 ExternalProject 步骤装到 `release/<p>`，
  顶层没有 install 规则，所以 Makefile 生成器上没有 `install` 目标），不调用 `script/cmake_tools.sh`。
- **触发**：推 `v*` tag 时构建全部预设并发布 Release；push/PR 到 `master` 和手动 `workflow_dispatch` 只上传 artifacts。
- **CI 预设**（10 个）：`win_clang_cl_debug`、`win_clang_cl_release`、`win_mingw_release`、
  `msvc_x64_debug`、`msvc_x64_release`、`msvc_x86_debug`、`msvc_x86_release`、
  `linux_gnu_release`、`linux_clang_release`、`darwin_clang_release`。
- **为什么只有 MSVC ABI 出 debug 包**：`msvc_*` / `win_clang_cl_*` / `win_clang_msvc_*` 在 Debug 下用
  `/MDd` + `_ITERATOR_DEBUG_LEVEL=2`、Release 用 `/MD`，混用必然 LNK2038，必须双份；MinGW / Linux / macOS
  的 Debug 只多 `-g`（libstdc++ 运行时相同），ABI 不分叉，所以只出 release。消费方用 Debug 构建时
  `ThirdPartyBuildConfig.cmake` 会自动退让到同族 `_release` 包（配置日志只打印选中的包目录）。
- **编译器准备**（仅 CI 步骤，跟 preset 无关）：
  - clang-cl：`choco upgrade llvm --version=22.1.8` 并校验 `clang version 22.x`
    （VS 18 的 MSVC STL 14.52 要求 Clang 22+，runner 自带的 LLVM 20 会报 STL1000）；
  - MinGW：用 MSYS2 `pacman` 装 `mingw-w64-x86_64-{gcc,make}`，把 `C:\msys64\mingw64\bin` 加入 PATH。
- **不需要 MSVC 环境**：clang-cl 会自己定位 MSVC 的 `INCLUDE/LIB`（走注册表），所以 CI 里没有
  `vcvars`，也不 `source script/load_msvc_env.sh`（那个脚本只服务本地的 `msvc_*` 预设）。
- **不进 CI**：`msvc_x64|x86_{debug,release}`（cl.exe + Ninja 必须先导入 vcvars）、
  `win_clang_msvc_*` 与 `win_clang_mingw_*`（依赖本机 clang/clang++ 与 MinGW sysroot），
  这三族仍在本地用 `script/load_msvc_env.sh` + `cmake --preset` 构建，产物同样用 `package.sh` 打包。
  其中 `win_clang_*` 预设要求 `clang.exe` / `clang++.exe` **在 PATH 里**（toolchain 文件只写文件名，
  不再缓存写死的安装路径）；MinGW 目标的预设还要求 `mingw64\bin`（gcc 与 sysroot）在 PATH 里：
  ```bash
  export PATH="/d/ProgramFiles/LLVM/bin:/d/ProgramFiles/msys2/mingw64/bin:$PATH"
  cmake --preset win_clang_msvc_release && cmake --build --preset win_clang_msvc_release_build
  ```

发布流程：

```bash
# 1. 先把 CMakeLists.txt 里的 THIRD_PARTY_BUILD_VERSION 改成要发的版本
#    并同步更新 CHANGELOG.md
# 2. 打同名 tag 并推送
git tag v1.2.0
git push origin v1.2.0     # 触发 workflow，完成后 Release 附件里是 10 个包
                           # + 各自 .sha256 + .manifest.json，外加汇总的 SHA256SUMS.txt
```

CI 第一步会校验 `tag` 与 `THIRD_PARTY_BUILD_VERSION` 一致（`v1.2.0` ↔ `1.2.0`），不一致直接失败，
避免打错版本号；包名里的版本与 tag 完全相同（`ThirdPartyBuild-msvc_x64_release-v1.2.0.zip`）。
打包后还有一道 `Verify manifest against pins`：直接复核压缩包里 manifest 记录的各包版本与
`GTEST_GIT_TAG`/`CJSON_GIT_TAG` 一致。

**Release 是幂等的**：`release` job 上传前会先 `gh release delete <tag> --yes` 删掉同名 Release
（tag 本身保留）。所以挪 tag 后重推，得到的 Release 只包含本次构建的附件，不会残留旧文件。

**产物不回写仓库**：`release/` 已 gitignore，CI 没有 `publish` job。master push 只验证能构建
并上传 artifact；tag 触发时只发 Release。这样二进制不会进入 git 历史。

### 预设与产物覆盖

| 预设 | 是否由 CI 产出 | 说明 |
| --- | --- | --- |
| `msvc_x64_debug`、`msvc_x64_release`、`msvc_x86_debug`、`msvc_x86_release` | 是 | `msvc` 编译器族（`ilammy/msvc-dev-cmd` 导入 vcvars，`arch` 跟着 preset 走） |
| `win_clang_cl_debug`、`win_clang_cl_release` | 是 | clang-cl（≥22，CI 里 `choco` 装 LLVM 22） |
| `win_mingw_release`、`linux_gnu_release`、`linux_clang_release`、`darwin_clang_release` | 是 | 各平台 release |
| `win_clang_msvc_{debug,release}`、`win_clang_mingw_{debug,release}`、`win_mingw_debug`、其余 `*_debug` | 否 | 本地构建（`win_clang_*` 需要 PATH 里有 clang/clang++ 与 MinGW sysroot；后者非 MSVC ABI，不需要 debug 包） |

非 MSVC ABI 的 debug 预设（`win_mingw_debug`、`win_clang_mingw_debug`、`linux_gnu_debug`、
`linux_clang_debug`、`darwin_clang_debug`）**不再生成、也不再分发**：这些平台 Debug/Release ABI 相同，
消费方用 Debug 构建时 `ThirdPartyBuildConfig.cmake` 会自动退让到同族 `_release` 包。预设本身仍保留在
`CMakePresets.json` 里，需要时可在本地构建。

## 第三方库版本

| 仓库 | 地址 | 版本/分支 |
| --- | --- | --- |
| cJSON | https://github.com/DaveGamble/cJSON.git | `v1.7.19` |
| googletest | https://github.com/google/googletest.git | `v1.18.0`（仅 gtest，`BUILD_GMOCK=OFF`） |

> `utils` 与 `mockcpp` 已移除：origin 不再使用它们（origin 只从 `third_party/<preset>/googletest` 取 gtest）。
>
> cJSON 目前也没有消费方（origin 源码里没有引用），但它体积小（每个预设约 200KB）、用途广，
> 保留备用：消费方需要时 `find_package(cJSON CONFIG REQUIRED)` 即可接入，无需再补 `external_project`。

`code/<repo>/CMakeLists.txt` 存在时直接使用该本地源码目录，不存在时才 `git clone`
（便于离线/内网改源码调试）。

## 消费方一键接入 `cmake/ThirdPartyBuildConfig.cmake`

`ThirdPartyBuildConfig.cmake` **只做路由**：根据消费方自己的编译器与构建类型挑出预设目录，把
`<preset>/googletest`、`<preset>/cjson` 加进 `CMAKE_PREFIX_PATH`。之后消费方用标准
`find_package`，既不写 `${CMAKE_THIRD_PARTY_PATH}/${CMAKE_PRESET}`，也不需要 `CMAKE_PRESET`
（不是每个项目都有这个变量）。

```cmake
# 只指向“放多个预设的目录”（origin 里是 third_party/，本仓是 release/）
set(THIRD_PARTY_BUILD_ROOT "${PROJECT_SOURCE_DIR}/third_party")
include("${THIRD_PARTY_BUILD_ROOT}/cmake/ThirdPartyBuildConfig.cmake")

find_package(cJSON CONFIG REQUIRED)        # → cjson
find_package(GTest CONFIG REQUIRED)        # → GTest::gtest / GTest::gtest_main

target_link_libraries(${PROJECT_NAME} PRIVATE cjson)
target_link_libraries(${PROJECT_NAME}_test PRIVATE GTest::gtest GTest::gtest_main)
```

可用的 target（全部来自三方库**自带**的 CMake 包配置）：

| target | 来源 | 说明 |
| --- | --- | --- |
| `cjson` | `cjson/lib/cmake/cJSON/` | cJSON 上游导出；构建时已被改写为可重定位，`IMPORTED_IMPLIB`/`IMPORTED_LOCATION` 都按自身位置推导 |
| `GTest::gtest` / `GTest::gtest_main` | `googletest/lib/cmake/GTest/` | googletest 自带 `GTestConfig.cmake`，本身可重定位 |

行为细节：

- **包根目录解析顺序**：显式 `THIRD_PARTY_BUILD_ROOT` → 已定义的 `CMAKE_THIRD_PARTY_PATH` → 本文件所在目录的上一级。
- **单预设目录**（目录名就是预设名，如解压后的包根目录、把脚本拷进 `cmake/` 的
  `third_party/msvc_x64_release`）：直接用，不做推断。
- **多预设父目录**（`third_party/`、`release/`）：自动挑预设，顺序 = `THIRD_PARTY_BUILD_PRESET` 显式指定 →
  按消费方编译器/构建类型推断（MSVC x64 → `msvc_x64_*`、clang-cl → `win_clang_cl_*`、
  MinGW → `win_mingw_*`、Linux GCC → `linux_gnu_*`…，`CMAKE_BUILD_TYPE` 含 `debug` 取 `_debug`）
  → 同族/同类型退让 → 唯一候选；都不行则报错并列出可用预设。
  选中后只打印一行包目录：`ThirdPartyBuild: E:/code/third_lib/release/msvc_x64_release`。
  **脚本不读消费方的 `CMAKE_PRESET`**：它未必等于 ThirdPartyBuild 的预设名，也可能与实际构建类型矛盾
  （例如 `-DCMAKE_PRESET=xxx_release` 配 Debug），拿它选包会绕过 MSVC ABI 护栏；
  需要钉死预设时用 `THIRD_PARTY_BUILD_PRESET`。
- 多预设父目录要求 `<root>/cmake/ThirdPartyBuildConfig.cmake` 存在：本仓只维护一份
  `release/cmake/ThirdPartyBuildConfig.cmake`（`script/refresh_config_file.sh` 生成），同步到 origin 时
  拷成 `third_party/cmake/ThirdPartyBuildConfig.cmake`。它不按预设复制——脚本内容与预设无关。
- 解压 GitHub Release 压缩包后，压缩包顶层就有 `cmake/ThirdPartyBuildConfig.cmake`（打包时注入），
  直接 `-DTHIRD_PARTY_BUILD_ROOT=<解压目录>` 或 `set(THIRD_PARTY_BUILD_ROOT ...)` 即可零配置接入。
- 只想 vendored 单个预设目录时，该目录里没有接入脚本：要么把 `release/cmake/ThirdPartyBuildConfig.cmake`
  一起拷进它的 `cmake/`，要么直接
  `list(APPEND CMAKE_PREFIX_PATH "<preset>/googletest" "<preset>/cjson")` 后 `find_package`。
- 脚本输出变量：`ThirdPartyBuild_VERSION`（ThirdPartyBuild 自身版本，`THIRD_PARTY_BUILD_VERSION` 同值）、`THIRD_PARTY_BUILD_ROOT`
  （选中的预设目录）、`THIRD_PARTY_BUILD_PRESET`、`THIRD_PARTY_BUILD_AVAILABLE_PACKAGES`。
  版本号在生成时从 `CMakeLists.txt` 的 `THIRD_PARTY_BUILD_VERSION` 填入（占位符 `@THIRD_PARTY_BUILD_VERSION@`），
  消费方可以据此做版本闸：`if (ThirdPartyBuild_VERSION VERSION_LESS "1.2") message(FATAL_ERROR ...) endif()`；
  三方包自身版本仍以各包自带 `<Pkg>ConfigVersion.cmake` 为准。

### origin 侧消费方式

origin 的 `CMakeLists.txt` 里是

```cmake
if (NOT CMAKE_THIRD_PARTY_PATH)
    set(CMAKE_THIRD_PARTY_PATH "${PROJECT_SOURCE_DIR}/third_party" CACHE PATH "Default CMAKE_THIRD_PARTY_PATH third_party")
endif()
if (EXISTS "${CMAKE_THIRD_PARTY_PATH}/cmake/ThirdPartyBuildConfig.cmake")
    include("${CMAKE_THIRD_PARTY_PATH}/cmake/ThirdPartyBuildConfig.cmake")
endif()
```

`src/CMakeLists.txt` 只需要 `find_package(GTest CONFIG QUIET)`，找不到才走 `FetchContent`
（`third_party/` 未准备时自动退化）。

