# 更新日志

版本号写在 `CMakeLists.txt` 的 `set(THIRD_LIB_VERSION "x.y.z")`，发版时打同名 tag（`vx.y.z`）；
CI 会校验 tag 与版本号一致。

## [1.0.0] - 2026-11-28

首个正式版本：把「构建三方仓 → 打包 → 发布 → 消费方接入」整条链路固定下来。

### 新增

- `CMakePresets.json`：18 个预设（Windows 12 / Linux 4 / macOS 2），`binaryDir`=`out/build/<preset>`、
  `installDir`=`release/<preset>`；`<preset>_build` 一次完成 `all` + `install`。
- `script/cmake_tools.sh`：`--configure / --build / --install / --clean / --list`，读
  `out/build/<preset>/third_lib_build.conf`，`--clean` 默认只清构建目录。
- `cmake/config/third_lib.cmake`：消费方 `include()` 一行接入；按**消费方编译器 + 构建类型**自动挑预设
  （不要求消费方有 `CMAKE_PRESET`），`THIRD_LIB_PRESET` 可钉死；提供 `third_lib::cjson`、
  `GTest::gtest`/`third_lib::gtest` 等 imported target。
- `script/package.sh`：把 `release/<preset>` 打成 `out/pkg/third_lib-<preset>-v<版本>.zip|.tar.gz`
  （默认版本取 `THIRD_LIB_VERSION`）+ `.sha256`，包内附 `USAGE.md`。
- `.github/workflows/build-release.yml`：10 个预设矩阵（`win_clang_cl_{debug,release}`、
  `win_mingw_release`、`msvc_x64_{debug,release}`、`msvc_x86_{debug,release}`、
  `linux_gnu_release`、`linux_clang_release`、`darwin_clang_release`），
  推 `v*` tag 时发 GitHub Release，并把安装树回写到 `release/`。
- `script/load_msvc_env.sh`：用 `vswhere` 自动探测 VS/MSVC/Windows SDK，不再写死本机路径。
- 文档：`README.md`、`docs/usage.md`（使用与接入）、`docs/lessons.md`（踩坑记录）。

### 变更

- 目录结构对齐 origin：`cmake/toolchains/`、`cmake/preset_info.cmake`、
  `cmake/configure/{configure_summary,build_config.conf.in}`、`cmake/external_project/<repo>.cmake`。
- 第三方库：cJSON `v1.7.19`；googletest `v1.18.0`（`BUILD_GMOCK=OFF`，只装 gtest）。
- MSVC ABI 族（`msvc_*`、`win_clang_cl_*`、`win_clang_msvc_*`）保留 debug/release 双份，
  其余平台只出 release（Debug/Release ABI 相同，脚本自动退让）。
- 构建日志全部英文，预设选择只打印选中路径（`third_lib: <包目录>`）。

### 移除

- `mockcpp`、`utils`：origin 不再消费，相关外部工程、安装片段与 `release/*` 产物一并删除。
- `googletest.cmake` 安装片段：改用 googletest 自带的可重定位 `GTestConfig.cmake`。
