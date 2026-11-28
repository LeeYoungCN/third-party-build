# third_lib

为 [`origin`](file:///E:/code/origin) 项目构建、刷新第三方库的 CMake 工程：
用 `ExternalProject` 克隆/编译 `cjson`、`googletest`，安装到 `release/<preset>`；
把该目录整体拷到 origin 的 `third_party/<preset>` 即可被 origin 使用。

**当前版本：v1.0.0**（`CMakeLists.txt` 里的 `set(THIRD_LIB_VERSION "1.0.0")`）。
发版就打同名 tag（`v1.0.0`）：CI 会校验 tag 与这个版本号一致，不一致直接失败。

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

# 清理：默认只清 out/build/<preset>；install/all 才会删 release/<preset>（入库的交付产物）
./script/cmake_tools.sh --preset msvc_x64_debug --clean
./script/cmake_tools.sh --preset msvc_x64_debug --clean=install
```

产物：`release/<preset>/{cjson,googletest}/{include,lib,bin}` + `release/<preset>/cmake/*.cmake`。
`./script/cmake_tools.sh --list` 可以回看某次配置生成的全部参数。

本工程自身没有编译目标，所有编译都发生在 `ExternalProject` 子构建里，
因此 **父工程的编译/告警 flags 不会被子构建继承**；需要给某个三方仓加选项时，
改 `cmake/external_project/<repo>.cmake` 里的 `CMAKE_ARGS`。

## 目录结构

| 路径 | 作用 |
| --- | --- |
| `CMakeLists.txt` | 顶层：预设推断、`EXTERNAL_*` 路径、三方仓清单与 include 顺序 |
| `cmake/preset_info.cmake` | 由编译器/系统推断 `CMAKE_PRESET`（与 origin 的 `preset_info.cmake` 相同） |
| `cmake/configure/configure_summary.cmake` | 生成 `out/build/<preset>/third_lib_build.conf` 并打印配置摘要 |
| `cmake/configure/build_config.conf.in` | 上面生成文件的模板；被 `script/cmake_tools.sh` source 回填参数 |
| `cmake/toolchains/*.cmake` | 各平台工具链（与 origin `cmake/toolchains/` 一致） |
| `cmake/external_project/*.cmake` | 每个三方仓一个文件：源码目录判断、URL/tag、`CMAKE_ARGS` |
| `cmake/config/*.cmake` | 安装到 `release/<preset>/cmake/` 的消费端配置：`third_lib.cmake`（一键接入）+ `cjson.cmake` 兼容片段（转发到 `third_lib.cmake`，googletest 直接用自带的 `GTestConfig.cmake`） |
| `script/cmake_tools.sh` | 配置/构建/安装/清理入口 |
| `script/package.sh` | 把 `release/<preset>` 打成 `out/pkg/*.zip`（Windows）或 `*.tar.gz`（Linux/macOS）+ `.sha256` |
| `script/load_msvc_env.sh` | **仅本地**：用 `vswhere` 自动探测 VS，导出 `cl.exe` 需要的 `PATH/INCLUDE/LIB/LIBPATH`（CI 用 clang-cl，不需要） |
| `script/git_oper.sh` | git 操作封装：`pull [<branch>]` / `push <分支\|tag> [-f]` / `fetch [--tags]` / `list`；只有网络类错误自动重试，`non-fast-forward`、冲突、tag 已存在等需要人处理的错误立即退出 |
| `.github/workflows/build-release.yml` | CI：10 个预设矩阵构建、打包；推 tag 时发 Release 并把安装树回写 `release/` |
| `script/refresh_config_file.sh` | 把 `cmake/config/*.cmake` 镜像到已生成的 `release/*/cmake/`（并删除过期片段） |
| `release/<preset>/` | 交付产物（入库），origin 的 `third_party/<preset>` 拷贝自这里 |
| `docs/usage.md` | 使用说明：构建/刷新、消费方接入、打包发布、常见问题（同时作为压缩包里的 `USAGE.md`） |
| `docs/lessons.md` | 踩坑与经验记录（改脚本/CMake 前值得扫一眼） |
| `CHANGELOG.md` | 版本变更记录，与 `CMakeLists.txt` 的 `THIRD_LIB_VERSION` 对应 |

## 与 origin 的对应关系（2026-11-28 对照结果）

| third_lib | origin | 说明 |
| --- | --- | --- |
| `cmake/preset_info.cmake` | `cmake/preset_info.cmake` | 同名同内容 |
| `cmake/configure/configure_summary.cmake` | `cmake/configure/configure_summary.cmake` | 本工程写 `third_lib_build.conf`，origin 写 `origin_build.conf` |
| `cmake/configure/build_config.conf.in` | `cmake/configure/build_config.conf.in` | 键名沿用 `cmake_*` 风格 |
| `cmake/toolchains/` | `cmake/toolchains/` | 8 个工具链一一对应 |
| `cmake/external_project/*.cmake` | —（origin 用 `FetchContent`） | third_lib 独有：负责下载与安装 |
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
# 默认版本取 CMakeLists.txt 的 THIRD_LIB_VERSION -> v1.0.0
# -> out/pkg/third_lib-win_mingw_debug-v1.0.0.zip
# -> out/pkg/third_lib-win_mingw_debug-v1.0.0.zip.sha256

./script/package.sh --preset win_mingw_debug --tag v1.0.0-rc1   # 显式覆盖包名里的版本
```

压缩包内是 `release/<preset>/` 的全部内容（`cjson/`、`googletest/`、`cmake/`）
外加一份 `USAGE.md`（即 `docs/usage.md` 使用说明），解压到消费方的 `third_party/<preset>` 即可：

```bash
unzip third_lib-win_mingw_debug-v1.0.0.zip -d origin/third_party/win_mingw_debug
sha256sum -c third_lib-win_mingw_debug-v1.0.0.zip.sha256   # 校验
```

`cmake -E tar` 负责压缩，所以 Windows 上不依赖 `zip`/`7z` 是否安装。

### GitHub Actions

`.github/workflows/build-release.yml`：

结构参考 origin 的 `.github/workflows/cmake-multi-cmake-presets.yml`（矩阵 + 装编译器 + preset 构建 + 打包）：

- **入口**：只用 `CMakePresets.json` —— `cmake --preset <p>` + `cmake --build --preset <p>_build`
  （`<p>_build` 的 targets 含 `all` 与 `install`，安装前缀由 preset 的 `installDir` 决定），
  不调用 `script/cmake_tools.sh`。
- **触发**：推 `v*` tag 时构建全部预设并发布 Release；push/PR 到 `master` 和手动 `workflow_dispatch` 只上传 artifacts。
- **CI 预设**（10 个）：`win_clang_cl_debug`、`win_clang_cl_release`、`win_mingw_release`、
  `msvc_x64_debug`、`msvc_x64_release`、`msvc_x86_debug`、`msvc_x86_release`、
  `linux_gnu_release`、`linux_clang_release`、`darwin_clang_release`。
- **为什么只有 MSVC ABI 出 debug 包**：`msvc_*` / `win_clang_cl_*` / `win_clang_msvc_*` 在 Debug 下用
  `/MDd` + `_ITERATOR_DEBUG_LEVEL=2`、Release 用 `/MD`，混用必然 LNK2038，必须双份；MinGW / Linux / macOS
  的 Debug 只多 `-g`（libstdc++ 运行时相同），ABI 不分叉，所以只出 release。消费方用 Debug 构建时
  `third_lib.cmake` 会自动退让到同族 `_release` 包（配置日志只打印选中的包目录）。
- **编译器准备**（仅 CI 步骤，跟 preset 无关）：
  - clang-cl：`choco upgrade llvm --version=22.1.8` 并校验 `clang version 22.x`
    （VS 18 的 MSVC STL 14.52 要求 Clang 22+，runner 自带的 LLVM 20 会报 STL1000）；
  - MinGW：用 MSYS2 `pacman` 装 `mingw-w64-x86_64-{gcc,make}`，把 `C:\msys64\mingw64\bin` 加入 PATH。
- **不需要 MSVC 环境**：clang-cl 会自己定位 MSVC 的 `INCLUDE/LIB`（走注册表），所以 CI 里没有
  `vcvars`，也不 `source script/load_msvc_env.sh`（那个脚本只服务本地的 `msvc_*` 预设）。
- **不进 CI**：`msvc_x64|x86_{debug,release}`（cl.exe + Ninja 必须先导入 vcvars）、
  `win_clang_msvc_*` 与 `win_clang_mingw_*`（preset 里缓存了本机 `D:/Programs/LLVM_msvc/bin/clang.exe`），
  这三族仍在本地用 `script/load_msvc_env.sh` + `cmake --preset` 构建，产物同样用 `package.sh` 打包。

发布流程：

```bash
# 1. 先把 CMakeLists.txt 里的 THIRD_LIB_VERSION 改成要发的版本
#    并同步更新 CHANGELOG.md
# 2. 打同名 tag 并推送
git tag v1.0.0
git push origin v1.0.0     # 触发 workflow，完成后 Release 附件里是 10 个包 + 对应 .sha256
```

CI 第一步会校验 `tag` 与 `THIRD_LIB_VERSION` 一致（`v1.0.0` ↔ `1.0.0`），不一致直接失败，
避免打错版本号；包名里的版本与 tag 完全相同（`third_lib-msvc_x64_release-v1.0.0.zip`）。

**Release 是幂等的**：`release` job 上传前会先 `gh release delete <tag> --yes` 删掉同名 Release
（tag 本身保留）。所以挪 tag 后重推，得到的 Release 只包含本次构建的附件，不会残留旧文件。

**推 tag 时回写 `release/`**：`publish` job 把 10 个 job 的安装树下载下来，`rsync -a --delete`
同步到 master 的 `release/<preset>/`，然后提交 `ci: refresh release artifacts for <tag> [skip ci]`
（内容没变就跳过提交，`[skip ci]` 防止再触发一轮构建）。所以仓库里的 `release/` 始终等于最近一个
tag 的 CI 产物；**master push 只验证能构建，不回写**（避免二进制产物把仓库历史撑大）。

> 如果 `master` 开了分支保护，需要在规则里允许 GitHub Actions（`github-actions[bot]`）绕过，
> 否则 `publish` job 的 push 会被拒绝（构建与 Release 附件不受影响）。

### release/ 里现在有哪些预设

| 预设 | 有无入库产物 | 来源 |
| --- | --- | --- |
| `msvc_x64_debug`、`msvc_x64_release`、`msvc_x86_debug`、`msvc_x86_release` | 有 | 本地 `load_msvc_env.sh` + `cmake --preset` 构建后提交 |
| `win_clang_msvc_debug`、`win_clang_msvc_release` | 有 | 同上（Clang + MSVC ABI 目标） |
| `win_mingw_release`、`win_clang_mingw_release`、`linux_gnu_release`、`linux_clang_release`、`darwin_clang_release` | 有 | 本地构建；CI 也会在 tag 时刷新 |
| `win_clang_cl_debug`、`win_clang_cl_release` | 有 | CI 生成（clang-cl 自己定位 MSVC），推 tag 时刷新 |

非 MSVC ABI 的 debug 预设（`win_mingw_debug`、`win_clang_mingw_debug`、`linux_gnu_debug`、
`linux_clang_debug`、`darwin_clang_debug`）**不再生成、也不再入库**：这些平台 Debug/Release ABI 相同，
消费方用 Debug 构建时 `third_lib.cmake` 会自动退让到同族 `_release` 包。预设本身仍保留在
`CMakePresets.json` 里，需要时可在本地构建。

## 第三方库版本

| 仓库 | 地址 | 版本/分支 |
| --- | --- | --- |
| cJSON | https://github.com/DaveGamble/cJSON.git | `v1.7.19` |
| googletest | https://github.com/google/googletest.git | `v1.18.0`（仅 gtest，`BUILD_GMOCK=OFF`） |

> `utils` 与 `mockcpp` 已移除：origin 不再使用它们（origin 只从 `third_party/<preset>/googletest` 取 gtest）。
>
> cJSON 目前也没有消费方（origin 源码里没有引用），但它体积小（每个预设约 200KB）、用途广，
> 保留备用：消费方需要时 `third_lib_add_package(cjson)` 即可接入，无需再补 `external_project` 与 shim。

`code/<repo>/CMakeLists.txt` 存在时直接使用该本地源码目录，不存在时才 `git clone`
（便于离线/内网改源码调试）。

## 消费方一键接入 `cmake/third_lib.cmake`

每个 `release/<preset>/cmake/third_lib.cmake`（同时也是压缩包顶层的 `cmake/third_lib.cmake`）
是给消费方用的入口：一次 `include`，自动识别包目录、**自动选预设**、自动加载存在的包、建好 imported target，
消费方不再手写 `*_PATH` / `*_INC_PATH` / `*_LIB_PATH`，也不用 `CMAKE_PRESET`（不是每个项目都有这个变量）。

```cmake
# 只指向“放多个预设的目录”（origin 里是 third_party/，本仓是 release/）
set(THIRD_LIB_ROOT "${PROJECT_SOURCE_DIR}/third_party")
include("${THIRD_LIB_ROOT}/cmake/third_lib.cmake")

third_lib_add_packages()                 # 自动加载该目录下存在的全部包
# 或按需加载：third_lib_add_package(cjson) / (googletest)

target_link_libraries(${PROJECT_NAME} PRIVATE third_lib::cjson)
target_link_libraries(${PROJECT_NAME}_test PRIVATE GTest::gtest GTest::gtest_main)
```

可用的 target：

| target | 来源 | 说明 |
| --- | --- | --- |
| `third_lib::cjson` | `cjson/lib` + `cjson/bin` | Windows 下按 `SHARED IMPORTED` 设置 `IMPORTED_IMPLIB` + `IMPORTED_LOCATION`（.dll） |
| `GTest::gtest` / `GTest::gtest_main` | `googletest` | 优先用 googletest 自带的 `GTestConfig.cmake`；没有则手工建 target 并保持同名，消费方写法不变 |
| `third_lib::gtest` / `third_lib::gtest_main` | 同上 | `GTest::*` 的别名，方便统一前缀 |

行为细节：

- **包根目录解析顺序**：显式 `THIRD_LIB_ROOT` → 已定义的 `CMAKE_THIRD_PARTY_PATH` → 本文件所在目录的上一级。
- **单预设目录**（`third_party/msvc_x64_release` 这类，目录名是预设名）：直接用。
- **多预设父目录**（`third_party/`、`release/`）：自动挑预设，顺序 = `THIRD_LIB_PRESET` 显式指定 →
  按消费方编译器/构建类型推断（MSVC x64 → `msvc_x64_*`、clang-cl → `win_clang_cl_*`、
  MinGW → `win_mingw_*`、Linux GCC → `linux_gnu_*`…，`CMAKE_BUILD_TYPE` 含 `debug` 取 `_debug`）
  → 同族/同类型退让 → 唯一候选；都不行则报错并列出可用预设。
  选中后只打印一行包目录：`third_lib: E:/code/third_lib/release/msvc_x64_release`。
  **脚本不读消费方的 `CMAKE_PRESET`**：它未必等于 third_lib 的预设名，也可能与实际构建类型矛盾
  （例如 `-DCMAKE_PRESET=xxx_release` 配 Debug），拿它选包会绕过 MSVC ABI 护栏；
  需要钉死预设时用 `THIRD_LIB_PRESET`。
- 多预设父目录要求 `<root>/cmake/third_lib.cmake` 存在：本仓由 `script/refresh_config_file.sh`
  生成 `release/cmake/third_lib.cmake`；同步到 origin 时拷成 `third_party/cmake/third_lib.cmake`。
- 解压 GitHub Release 压缩包后，压缩包顶层就有 `cmake/third_lib.cmake`，
  直接 `-DTHIRD_LIB_ROOT=<解压目录>` 或 `set(THIRD_LIB_ROOT ...)` 即可零配置接入。
- 还有 `THIRD_LIB_AUTOLOAD=ON`：include 时立即加载全部包（等价于省略 `third_lib_add_packages()`）。
- 兼容旧变量：脚本仍会设置 `CJSON_*`、`GTEST_*`，老的 `include(cjson.cmake)` 写法继续可用。

### origin 侧消费方式

origin 的 `src/CMakeLists.txt` 只从 `third_party/<preset>/googletest` 取 gtest
（`CMAKE_PREFIX_PATH` + `find_package(GTest QUIET)`，找不到才走 `FetchContent`）。
`third_party/<preset>/cmake/*.cmake` 保留作兼容；想省掉路径拼装时，可以按上面的方式直接
`include("${CMAKE_THIRD_PARTY_PATH}/cmake/third_lib.cmake")` 再 `third_lib_add_packages()`
（把 `THIRD_LIB_ROOT` 指向 `third_party` 则连 `<preset>` 都不用写）。
