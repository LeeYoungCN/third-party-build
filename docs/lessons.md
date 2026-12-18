# 经验记录

> 命名说明：1.2.0 起工程名统一为 **ThirdPartyBuild**，变量族为 `THIRD_PARTY_BUILD_*`，接入脚本为
> `ThirdPartyBuildConfig.cmake`。2026-11-29 起仓库目录名与 GitHub 仓库名也已从 `third_lib`
> 改为 `third-party-build`（本地 `E:\code\third-party-build`，远端
> `https://github.com/LeeYoungCN/third-party-build.git`）。历史条目中已删除的
> 旧文件/旧 target/旧变量仍按当时的名字书写（`third_lib.cmake`、`third_lib::cjson` 等），
> 便于对照当时的报错与提交。

## 2026-12-19 MinGW 工具链从 mingw64 切换为 MSYS2 UCRT64

**现象**
- 本机与 CI 原来都用 MSYS2 的 `mingw64` 环境（MSVCRT），需要统一到 `ucrt64`（UCRT）。

**根因**
- MSYS2 的 `mingw64` 与 `ucrt64` 是两套不同 CRT 的 GCC 工具链（MSVCRT vs UCRT），
  混用编译产物会出现运行时库不一致；PATH / pacman 包名也必须整套切换，不能只换其中一个。
- 仅改 `load_mingw_env.sh` 并不会让本地 `cmake_tools.sh` 生效：它的 `win_mingw_*` /
  `win_clang_mingw_*` 分支此前没给 `env_param_file` 赋值，脚本从未 source 该环境脚本。

**修复/规避**
- `script/load_mingw_env.sh`：`MINGW_PATH` 改 `/D/ProgramFiles/msys2/ucrt64`。
- `script/cmake_tools.sh`：`win_mingw_*` / `win_clang_mingw_*` 分支设置
  `env_param_file="${SCRIPT_DIR}/load_mingw_env.sh"`，configure/build/ctest 前都会 source。
- `.github/workflows/build-release.yml`：MSYS2 安装包改为 `mingw-w64-ucrt-x86_64-{gcc,make}`，
  `GITHUB_PATH` 写 `C:\msys64\ucrt64\bin`；`win_mingw_release` 的消费端冒烟测试开启。
- 文档中的 MinGW 环境路径与包名同步（`README.md`、`docs/usage.md`、`docs/handoff/`）；
  参考 origin 项目 `21489fe build(ci): MinGW 工具链切换为 MSYS2 UCRT64`。

**验证方式**
- `bash -n script/load_mingw_env.sh`、`script/cmake_tools.sh`、`script/package.sh` 通过。
- 清掉 `out/external/<preset>` 与 `release/<preset>` 后，用 `cmake_tools.sh --configure --build --install`
  重建 `win_mingw_release`、`win_clang_mingw_debug`、`win_clang_mingw_release`；
  `objdump -p ...\libcjson.dll` 的依赖为 `api-ms-win-crt-*.dll`（不再是 `msvcrt.dll`）。
- `cmake_tools.sh -s win_mingw_release --ctest`：3/3 通过（含 `consumer_smoke`）。
- CI 的 workflow 需推送后验证。

**适用范围**
- Windows + MSYS2 MinGW-w64 GCC（`win_mingw_*` 与 `win_clang_mingw_*` 的 sysroot/运行时）；
  MSVC、Linux、macOS 不受影响。切换后旧的 `release/win_mingw_release` 等产物是 MSVCRT，需用 UCRT64 重建。
- Incremental 陷阱：只删 `out/build/<preset>` 不够，`out/external/<preset>` 的 ExternalProject
  缓存/步骤标记会带着旧工具链产物，切换工具链时必须连它一起删。

**关联**
- `script/load_mingw_env.sh`、`script/cmake_tools.sh`、`.github/workflows/build-release.yml`、`README.md`、
  `docs/usage.md`、`docs/handoff/2026-11-29-rename-handoff.md`、`CHANGELOG.md`。

## 2026-12-06 交付根改 release 维度：`CMAKE_INSTALL_PREFIX` 与 `EXTERNAL_INSTALL_DIR` 必须一起改

**现象**
- 需要“一次 `cmake --install` 就把 `release/` 写全”（`release/<preset>/` 包 + `release/cmake/` 接入脚本），
  但旧的 `CMAKE_INSTALL_PREFIX` 是 preset 维度（`release/<preset>`），接入脚本在 `release/cmake/` 不在 prefix 里，
  只能靠 `script/refresh_config_file.sh` 事后镜像，且该脚本是“每预设一份 cmake/”时代的遗留。

**根因**
- `CMAKE_INSTALL_PREFIX` 同时被当作“三方仓安装根”使用（`EXTERNAL_INSTALL_DIR = CMAKE_INSTALL_PREFIX`），
  两个语义被绑死，改 prefix 维度会连带把三方仓铺到共享根（`release/cjson`）。

**修复/规避**
- `CMAKE_INSTALL_PREFIX` 默认 `release/`（交付根），`EXTERNAL_INSTALL_DIR = ${CMAKE_INSTALL_PREFIX}/${CMAKE_PRESET}`。
- 每个仓库仍装到 `release/<preset>/<repo>`；顶层 `install()` 写两份接入脚本：
  内层 `DESTINATION ${CMAKE_PRESET}/cmake`（先 `configure_file` 替换版本占位符），外层 `DESTINATION cmake`。
- 旧构建树迁移：`_third_party_build_default_prefixes` 里同时列新旧默认值，靠 `FORCE` 覆盖 CMakeCache 里的旧 prefix。
- `CMakePresets.json` 的 `installDir` 同步改成 `${sourceDir}/release`，否则 preset 路径与脚本参数打架。

**验证方式**
- `./script/cmake_tools.sh --preset <p> --install` 后 `release/cmake/{ThirdPartyBuildConfig,preset_info}.cmake`
  与 `release/<p>/cmake/ThirdPartyBuildConfig.cmake` 同时存在，且内层版本已替换为该版本号。

**适用范围**
- 适用于“一个 prefix 下按预设分子目录 + 共享接入脚本”的交付布局；单预设、prefix 即交付目录的项目不适用。
- 关联：`CMakeLists.txt`、`CMakePresets.json`、`script/cmake_tools.sh`、`script/package.sh`，
  删除 `script/refresh_config_file.sh`。


**现象**
- 发 v1.4.0 时 CI 的 `Publish release` 失败，日志是
  `failed to run git: fatal: not a git repository (or any of the parent directories): .git`，
  `gh release create` 连试 3 次都在 1 秒内失败，Release 完全没建出来，下游 Origin 下载 404。
- 同一个 job 里 `Delete existing release for this tag` 看起来"成功"，但它用的是
  `if gh release view ... >/dev/null 2>&1; then`，同样报这个错只是被吞进 else 分支，
  于是"重发 tag 前先删旧 Release"实际上从来没执行过。

**根因**
- `gh` 在没给 `--repo` / 没给 `GH_REPO` 时，从工作目录的 git remote 推断仓库；`Publish release`
  job 只 `download-artifact`、没有 `actions/checkout`，目录不是 git 仓库，所有 gh 命令都在
  参数解析阶段就失败。
- 之前的本地验证用 stub `gh`（只 `printf` 模拟调用顺序），不模拟"从 remote 推断仓库"，
  所以没暴露这个问题。

**修复/规避**
- 给 `Delete existing release for this tag` 与 `Publish release` 两个 step 加
  `GH_REPO: ${{ github.repository }}`，所有 gh 子命令自动走这个仓库，不依赖 git 工作目录。
- 不 checkout 整个仓库来"修"（只为 gh 拉一遍源码没必要）；该 env 是 gh 官方支持的做法。
- 同类 job（artifact 汇总、发布、清理）只要不 checkout，都要显式给 `GH_REPO`。

**验证方式**
- 重推 tag 触发 run：`Publish release` 成功，`gh release view --json assets` 列出 31 个附件
  （10 个预设 × (包 + `.sha256` + `.manifest.json`) + `SHA256SUMS.txt`）；
  `https://api.github.com/repos/LeeYoungCN/third-party-build/releases/tags/v1.4.0` 返回 200。

**适用范围**
- 只适用于 GitHub Actions 里"下载 artifact 后发布/清理"这类不 checkout 的 job，
  以及任何 `GH_TOKEN` 已给但 `gh` 报 `not a git repository` 的场景。
- 与 Windows/PowerShell、本地开发无关；本地开发目录本来就是 git 仓库，不需要 `GH_REPO`。

**关联**
- 提交 `92aa505 ci(release): gh 命令改用 GH_REPO，不依赖 git remote`；
  上游失败 run #34/#36（`softprops/action-gh-release` 报 other side closed 只是 #34 的表象）。

## 2026-12-05 MSVC 编译无 BOM 的 UTF-8 中文注释源文件必须加 `/utf-8`

**现象**
- 新建的 `test/consumer/smoke_test.cpp`（UTF-8 无 BOM、带中文注释）用 MSVC（VS 18 Community / 14.52.37025）编译时，
  报错全落在不相关的行上且自相矛盾：`smoke_test.cpp(23): error C2065: “db”: 未声明的标识符`、`C2143`，
  而声明 `sqlite3 *db` 的那行本身不报错。

**根因**
- MSVC 遇到无 BOM 的源文件时按系统 ANSI 代码页（中文 Windows 是 GBK/936）解码。中文注释的 UTF-8 字节
  被当作 GBK 字符序列，行尾字节被识别成 GBK 前导字节，把换行符“吃掉”，下一行代码被并进注释：
  `sqlite3 *db = nullptr;` 整行消失，后续所有使用 `db` 的语句都报未声明。

**修复/规避**
- MSVC 加 `/utf-8`（等价 `/source-charset:utf-8 /execution-charset:utf-8`）：
  `if (MSVC) add_compile_options(/utf-8) endif()`；或把源文件存成 UTF-8 with BOM；或注释只用 ASCII。
  本仓 `test/consumer/CMakeLists.txt` 用第一种。

**验证方式**
- 加选项前构建失败（上述 C2065 系列）；加后同一目标配置/编译/链接/运行通过，输出 `sqlite3 3.54.1`，
  `ctest` 的 `smoke_test` 通过。

**适用范围**
- 只在 MSVC（cl.exe）下、且源文件是“UTF-8 无 BOM + 非 ASCII 字符”时触发；clang-cl 与 GCC/Clang 按 UTF-8 处理，不受影响。
- 关联：`test/consumer/CMakeLists.txt`，消费端冒烟测试。

## 2026-12-05 接入脚本改成零输入：包目录由脚本位置决定，预设名复用 preset_info 的同一份函数

**现象**
- `cmake/config/ThirdPartyBuildConfig.cmake` 为了“尽量挑到一个能用的包”，写了候选枚举 + 三级退让
  （同族任意 → 同构建类型任意 → 唯一候选），约 90 行；改一次预设名要同步好几处匹配，
  MSVC ABI 混用只能靠 `FATAL_ERROR` 事后拦。维护者反复要求“太繁琐了”，并明确：接入脚本**不应有输入**，
  也不该把 cjson/googletest/sqlite3 当成“必须齐全”的固定集合（包里按需删包是正常用法）。

**根因**
- 根目录、预设名、退让链都是“猜”出来的，输入越多分支越多；而消费方真正掌握的信息只有
  编译器 + 构建类型 + 脚本放在哪里。

**修复/规避**
- 包目录只由脚本位置决定，**只做一层路由**：`<third_party>/cmake/` → `<third_party>/<preset>`；
  该目录不存在直接 `FATAL_ERROR`（提示先构建该预设），不再回退到包根、不去相邻目录猜。
  判断**只看一个预设目录在不在**，不枚举包名 —— 包里删过包也照样能用。删掉 `THIRD_PARTY_BUILD_ROOT` /
  `CMAKE_THIRD_PARTY_PATH` / `THIRD_PARTY_BUILD_PRESET` 三个入口和整条候选链。
- 1.3.0 包布局的兼容分支**先加后删**（2026-12-06）：曾用“上一级目录里存在任一包目录”判定包根、
  命中就用该目录并清空预设名；后来确定接入脚本分两层、包内一律带内层脚本，这条兼容等于给
  “缺内层脚本的包”开后门，已整体移除，现在缺内层脚本直接 `FATAL_ERROR`。
- 预设名不再有第二份实现：`cmake/preset_info.cmake` 顶部改成 `third_party_build_preset_name(<out>)` 函数，
  文件尾部仍给本仓顶层构建用（推断 `CMAKE_PRESET` + `ARCHITECTURE`）。接入脚本把
  `include(preset_info.cmake)` 放进一个函数里，副作用（`CMAKE_PRESET`/`ARCHITECTURE`）被函数作用域关住，
  消费方工程看不到；`set(_third_party_build_quiet TRUE)` 只是让推断行别打印。
- 顺带统一命名：`Debug → _debug`，其余（`Release`/`RelWithDebInfo`/空/多配置首个）→ `_release` —— 发布目录
  只有这两种后缀，原来直接拼 `CMAKE_BUILD_TYPE` 会拼出不存在的目录。规则收敛在
  `cmake/preset_info.cmake` 一处（先算 `_family` 再拼 `_kind`），消费方与本仓共用。
- 非 MSVC ABI 族（`win_mingw_*`、`win_clang_mingw`、`linux_*`、`darwin_*`）发布物只有 release，
  但本地可能自己构建过 `*_debug`（`CMakePresets.json` 仍保留这些预设）。所以接入脚本在
  `<推断出的预设>_debug` 目录不存在时才退回同族 `_release`：**只退一次、不枚举、不链式**，
  判据 `NOT preset MATCHES "^(win_msvc_|win_clang_cl_|win_clang_msvc_)"`（MSVC ABI 不退，/MDd 与 /MD
  不能混用）。之前把非 MSVC 族在推断层直接定成 `_release` 的做法会让本地 debug 包永远选不到，已废弃。
- 库缺失不再由接入脚本检查：`<root>/{cjson,googletest,sqlite3}` 无条件进 `CMAKE_PREFIX_PATH`，
  不存在的条目 `find_package` 会跳过并报出找过的路径。
- 发布物从“一个文件”变成“一个目录”：`release/cmake/` 同时有 `ThirdPartyBuildConfig.cmake` 与
  `preset_info.cmake`，`script/refresh_config_file.sh` 用 `SHARED_CMAKE_FILES=(preset_info.cmake)` 镜像，
  `script/package.sh` 打包时把两份都注入 zip 顶层 `cmake/`（少了 `preset_info.cmake` 包就不可用，
  这是本轮最容易漏的点）；同时把预设目录放进包内 `<preset>/`，让“解压到 third_party/”正好满足
  `<third_party>/<preset>` 布局。

**验证方式**
- `cmake -S/-B` 冒烟（MSVC 环境 + `fake/win_msvc_x64_{debug,release}`）：Debug→`win_msvc_x64_debug`、
  Release→`win_msvc_x64_release`、`RelWithDebInfo`→`win_msvc_x64_release`（归一化生效）；
  目录不存在 → `FATAL_ERROR`，且只打印选中的包目录一行。
- 包目录缺内层脚本时 → `FATAL_ERROR`（1.4.0 起的包都由 install 写出内层，不再兼容“没有内层脚本的包根”）。
- 包是否存在的校验也删了：`<root>/{cjson,googletest,sqlite3}` 无条件进 `CMAKE_PREFIX_PATH`，
  不存在的条目 `find_package` 会跳过，包缺失时由它自己报出找过的路径（原先那个
  “下没有 cjson/googletest/sqlite3” 的 `FATAL_ERROR` 和 `THIRD_PARTY_BUILD_AVAILABLE_PACKAGES`
  都是多余的，已删除）。

**适用范围**
- 只影响消费方 include 接入脚本时的路由；不改变各预设目录内容、不改变 ABI 护栏本身。
- 下游若用 `-DTHIRD_PARTY_BUILD_ROOT=` / `-DTHIRD_PARTY_BUILD_PRESET=` 钉路径，升级后失效（改为换构建类型）。
- 本文下方 2026-11-29 的旧条目描述的“同族任意 / 唯一候选”退让已废弃，仅作历史记录。

## 2026-12-05 MSYS/Git Bash 会自动把 INCLUDE/LIB 转成 Windows 路径，环境脚本不必再拼 cygpath

**现象**
- `script/load_msvc_env.sh` 从 Origin 拷入精简版后，`INCLUDE`/`LIB` 直接是 `:` 分隔的 MSYS 路径
  （`/D/ProgramFiles/Microsoft Visual Studio/18/Community/VC/Tools/MSVC/.../include:/C/Program Files ...`），
  看起来 cl.exe 不可能认。

**根因**
- MSYS2/Git Bash 在 spawn 原生进程时，会按 `;` 分隔把“像路径列表”的环境变量（`PATH`、`INCLUDE`、
  `LIB` 等）转成 Windows 形式（`D:\...;C:\...`），所以只要在 MSYS shell 里 `export`，cl.exe 就能用；
  一旦 `export MSYS2_ENV_CONV_EXCL='*'` 关掉转换，同样的值立即 `C1083: 无法打开包括文件: “cstdio”`。
- 反过来，`cl /nologo`、`/Fo...` 这类 `/` 开头的参数也会被当路径转换（报 `warning D9024: 无法识别的
  源文件类型“D:/ProgramFiles/Git/nologo”`），脚本里调 cl 时选项用 `-` 前缀，或设 `MSYS2_ARG_CONV_EXCL`。

**修复/规避**
- 环境脚本用 POSIX 路径 + `:` 分隔即可，不需要 `cygpath -w` 拼接；代价是**只在 Git Bash/MSYS2 里成立**，
  cmd/PowerShell 里设同样值是错的（PowerShell 用 `script/load_msvc_env.ps1` 的 `vcvarsall.bat`）。
- 脚本开头保留 `uname -s` 判断（`MINGW*|MSYS*|CYGWIN*` 之外直接 `return 0`），
  否则在 Linux/macOS 上误 source 会把 `/D/...` 塞进 PATH/INCLUDE/LIB。

**验证方式**
- 临时 `.envprobe.sh`：`source script/load_msvc_env.sh` 后 `cl -nologo -EHsc -c probe.cpp`、
  `cl -nologo -EHsc probe.cpp -Feprobe_tmp.exe`、`./probe_tmp.exe` 三步 rc=0，输出 `probe-ok`
  （`#include <cstdio>` + `<windows.h>`，同时覆盖 INCLUDE 与 LIB）。
- 对照：同一脚本加 `export MSYS2_ENV_CONV_EXCL='*'` 后编译报 C1083。

**适用范围**
- 仅“在 Git Bash / MSYS2 里 source 的本地脚本”；不适用于 cmd/PowerShell 会话，也不影响 CI
  （Linux/macOS runner 不跑这段，Windows CI 用 clang-cl 自己找 MSVC）。
- 涉及的脚本：`script/load_msvc_env.sh`（:13-16 写死路径）、`script/load_mingw_env.sh`（只改 PATH）。

## 2026-11-29 跨平台 CI 三类坑：BSD sed 的 `\+`、MinGW 的 `lib` 前缀、`shell.c` 的 libm

**现象**
- v1.3.0 首次 tag 构建（run #28/#29）三个 job 失败，但报错都不指向真正的原因：
  - `darwin_clang_release`：`sqlite3 artifacts are missing but pin is 3.54.1`；
  - `win_mingw_release`：`sqlite3 shared library missing under release/win_mingw_release/sqlite3`；
  - `linux_clang_release`：Build 步骤 exit 2（clang 可用、gcc 的 `linux_gnu` 同轮通过）。

**根因**
- macOS 自带 BSD sed 不支持 BRE 里的 GNU 扩展 `\+`（当字面加号处理），
  `sed -n 's/...[[:space:]]\+...[[:space:]]\+\"\([^"]*\)\"...'` 匹配失败、版本变量为空；
  `script/package.sh` 的 `read_header_version()` 用同一写法，会让 manifest 写出 `"sqlite3": "unknown"`。
- CMake 在 MinGW 下给共享库加 `lib` 前缀，DLL 实际是 `bin/libsqlite3.dll`（导入库 `lib/libsqlite3.dll.a`），
  而 CI 的存在性检查只按 `sqlite3.dll` 找。
- `shell.c` 的 `.diskused`/`.series` 用到 `ceil()/floor()`，Linux 上必须显式链 libm；clang 保留 libm
  调用必挂，gcc 可能内联掉而侥幸通过——所以“同一个 job 的 gcc 过了”不能证明没问题。

**修复/规避**
- 跨平台脚本里的正则统一用 `sed -E`（ERE），不用 BRE 的 `\+` / `\{1,\}` 写法；
  改完用 `sed --posix` 复现 BSD 行为做验证。
- 检查跨平台产物名时按平台白名单列全（Windows: `sqlite3.dll` + `libsqlite3.dll`；MinGW 导入库
  `libsqlite3.dll.a`；Linux `libsqlite3.so*`；macOS `libsqlite3.dylib`）。
- 给 CLI 补链接：`if (UNIX AND NOT APPLE) target_link_libraries(sqlite3_shell PRIVATE m) endif()`
  （macOS 的 libm 在 libSystem 里、MinGW 走 msvcrt）。

**验证方式**
- `sed --posix -n '...\+...'` 输出空、`sed -E -n '...[[:space:]]+...'` 输出 `3.54.1`（本机 WSL 实测）。
- 本机 WSL（Ubuntu 24.04 + clang 22.1.6 / gcc 13.3）直接 configure/build `cmake/external_project/sqlite3`，
  修复前 clang 报 `undefined reference to 'ceil'`，修复后 `bin/sqlite3 --version` 输出 `3.54.1 ...`。
- MinGW 命名用本机已有产物佐证：`release/win_mingw_release/sqlite3/bin/libsqlite3.dll`。

**适用范围**
- 所有在 macOS/Linux 上跑同一份 bash 脚本的 CI；只跑 Windows MSVC 的流程不涉及 sed 差异。
- 产物名检查只在同时发布多个平台的包时需要；单一平台可以省掉白名单。
- libm 只对“链接 `shell.c` 这类用到数学函数的 CLI”成立；sqlite3 静态库/动态库本身不需要 `m`。

**关联**
- `.github/workflows/build-release.yml`（sqlite3 版本提取、共享库存在性检查）、
  `script/package.sh`（`read_header_version()`）、`cmake/external_project/sqlite3/CMakeLists.txt`
  （`sqlite3_shell` 链接 libm）。

## 2026-11-29 ExternalProject 的 build/prefix/stamp 必须同生共死，也别和本工程 build 混放

**现象**
- 中间产物散在仓库根的 `stamp/<preset>/<repo>`、`out/external_build/<preset>/<repo>`、
  `out/external_prefix/<preset>/<repo>` 三处，同一个库的状态要翻三个地方；想“清一下某个库重编”
  很容易只删了 build 树。

**根因**
- ExternalProject 的步骤完成与否只由 `STAMP_DIR` 里的标记决定，`BINARY_DIR`/`PREFIX` 只是被它引用。
  只删 build 树而留下 `<repo>-done` 标记，后续构建会认为步骤已完成，然后在空目录里构建并失败
  （或行为不可预期）；反之只删 stamp 会重跑 configure，但 PREFIX 里的旧脚本可能还引用老路径。
- 而本工程自己的 `out/build/<preset>` 和三方仓构建树的生命周期完全不同：改父
  `CMakeLists.txt`/`cmake/**` 就要重配本工程（秒级），但三方仓不该因此重编（分钟级）。
  把两者放进同一个会被 `--clean=build` 删除的目录，就是让“清自己的缓存”顺带毁掉三方仓状态。

**修复/规避**
- 三方仓按仓库收拢到 `out/external/<preset>/<repo>/{build,prefix,stamp}`（`EXTERNAL_ROOT_DIR`），
  “清某个库”= 删 `out/external/<preset>/<repo>`，三样一起没，不会出现 stamp 与 build 树不一致。
- 本工程构建目录仍是 `out/build/<preset>`，`--clean=build` 只清它；新增 `--clean=external`
  专门清三方仓状态，`--clean=all` 三者（本工程、三方仓、`release/<preset>`）一起清。
- `code/<repo>`（源码）刻意留在仓库根、不放进 `out/`：它可能是手改过的工作副本，不属于可随意
  删除的中间产物。
- **2026-12-06 更新**：步骤标记进一步并入 BINARY_DIR，路径变成
  `out/external/<preset>/<repo>/{build/.stamp,prefix}`——删 `build/` 就等于删进度，结构上杜绝
  “有 stamp 没 build”（三个 `external_project/*.cmake` 的 `*_STAMP_DIR` 指向 `${*_BUILD_DIR}/.stamp`）。

**验证方式**
- 改完在 `msvc_x64_debug` 上跑 `cmake_tools.sh --configure --build --install`，确认生成的是
  `out/external/msvc_x64_debug/{cjson,googletest,sqlite3}/{build,prefix,stamp}`，且旧的
  `stamp/`、`out/external_build/`、`out/external_prefix/` 不再被写入。
- `--clean=external --preset <p>` 后重新构建该预设能从头跑通（下载/配置/编译/安装各步骤重新出现）。

**适用范围**
- 所有用 `ExternalProject_Add` 的 superbuild；单一 CMake 工程（无 ExternalProject）不涉及。
- 不适用于把三方仓源码直接 `add_subdirectory`/`FetchContent` 进本工程构建树的做法——那种情况下
  三方仓本来就和本工程共用构建目录、共用清理语义。

**关联**
- `CMakeLists.txt`（`EXTERNAL_ROOT_DIR`）、`cmake/external_project/{cjson,googletest,sqlite3}.cmake`、
  `script/cmake_tools.sh`（`clean_env`）、`cmake/configure/configure_summary.cmake`、
  `README.md`/`docs/usage.md` 的目录表。

## 2026-11-29 包专属的 CMake 消费辅助跟着包发，不要塞进通用路由脚本

**现象**
- sqlite3 接入后，静态库的探测、`IMPORTED_LOCATION`、Linux 的 `dl`/`pthread` 都写在外层
  `cmake/config/ThirdPartyBuildConfig.cmake` 里，导出一个 `ThirdPartyBuild::sqlite3_static`。
  消费方一旦不 include 这个路由脚本（只想单独用 sqlite3、或自己拼 `CMAKE_PREFIX_PATH`），
  静态接入和 dll 路径信息就全都没有了；路由脚本也开始积累单库知识。

**根因**
- 路由脚本的职责只有“挑预设 + 把包目录加进 `CMAKE_PREFIX_PATH`”。库名、静态/动态变体、
  平台链接依赖都属于**包自己的知识**，放进通用脚本后既难复用，也和“每个包目录自成一体”的
  打包方式冲突（cJSON/googletest 本来就是自带 `lib/cmake/<Package>/`）。

**修复/规避**
- 在 sqlite3 驱动工程里生成并安装两个包配置：`<pkg>/lib/cmake/SQLite3/SQLite3Config.cmake`
  与 `<pkg>/lib/cmake/SQLite3Static/SQLite3StaticConfig.cmake`，前者用
  `IMPORTED_IMPLIB` + `IMPORTED_LOCATION` 同时给出导入库和 dll（CONFIG 模式下
  `$<TARGET_RUNTIME_DLLS>` 才可用），后者是 `STATIC IMPORTED` 并按平台补 `Threads::Threads`/
  `${CMAKE_DL_LIBS}`；版本用 `write_basic_package_version_file()`，版本号从 `sqlite3.h` 解析。
- 路由脚本删掉整段 sqlite3 静态库探测与 target 创建，只保留包清单与前缀追加；消费方直接
  `find_package(SQLite3 CONFIG REQUIRED)` / `find_package(SQLite3Static CONFIG REQUIRED)`。
- 不加 `CONFIG` 时 `find_package(SQLite3)` 仍走 CMake 自带的 `FindSQLite3` 模块（MODULE 优先），
  所以两种模式都要在文档里写清，别让消费方以为 CONFIG 是唯一用法。

**验证方式**
- 驱动工程 `cmake --install` 后确认 `lib/cmake/SQLite3/{SQLite3Config,SQLite3ConfigVersion}.cmake`
  与 `lib/cmake/SQLite3Static/*` 存在，`SQLite3ConfigVersion.cmake` 里 `PACKAGE_VERSION` 为 `3.54.1`。
- 临时消费方**不 include 路由脚本**、只把 `<preset>/sqlite3` 放进 `CMAKE_PREFIX_PATH`：
  `find_package(SQLite3Static CONFIG REQUIRED)` 链接成功且运行时不依赖 `sqlite3.dll`；
  `find_package(SQLite3 CONFIG REQUIRED)` 链接成功且 `IMPORTED_LOCATION` 指向 `bin/sqlite3.dll`。
- CI 的产物版本闸增加两个包配置文件的 existence 检查。

**适用范围**
- 任何“一个预设目录里同时提供多种变体/平台依赖”的包；cJSON 这类上游自带包配置的库不需要额外生成。
- 不适用于需要把消费方路由逻辑（编译器→预设匹配）放进包内的场景，那部分仍属于路由脚本。

**关联**
- `cmake/external_project/sqlite3/CMakeLists.txt`、`cmake/external_project/sqlite3/SQLite3Config.cmake.in`、
  `cmake/external_project/sqlite3/SQLite3StaticConfig.cmake.in`、`cmake/config/ThirdPartyBuildConfig.cmake`、
  `.github/workflows/build-release.yml`。

## 2026-11-29 `FindSQLite3` 按文件名选库：想让谁当默认，就把 `sqlite3` 这个名字给谁

**现象**
- 最初让静态库叫 `sqlite3`、导入库改名 `sqlite3_import`，`find_package(SQLite3)` 稳定拿到静态库；
  改需求为“动态默认”后，只把两个 target 的 `OUTPUT_NAME` 对调并不够——MSVC 上两个 target 会在
  同一目录里都产出 `Release/sqlite3.lib`，`install` 到 `lib/` 后互相覆盖，最终谁是导入库无法保证，
  而且链接仍会成功，只在运行期缺 dll（`0xc0000135`）。

**根因**
- CMake 自带的 `FindSQLite3` 是 MODULE 模式，只做
  `find_library(SQLite3_LIBRARY NAMES sqlite3 sqlite)`：它按**文件名**在 `CMAKE_PREFIX_PATH` 下
  找 `<prefix>/lib/lib{sqlite3,sqlite}.{lib,a,dll.a,dylib,so}`，完全不看库是静态还是导入库。
  因此“哪个变体叫 `sqlite3`，哪个就是默认”，而静态库的 `OUTPUT_NAME` 又必须换一个
  `find_library` 不会拼出来的名字，否则两者在同目录下同名。
- Unix 上文件名自带 `lib` 前缀，`OUTPUT_NAME` 不能写带 `lib` 的名字（`libsqlite3` → `liblibsqlite3.a`）；
  用 `sqlite3_static` 让各平台自然得到 `sqlite3_static.lib` / `libsqlite3_static.a`，不必分平台写分支。

**修复/规避**
- 驱动工程：动态库 `OUTPUT_NAME sqlite3`（MSVC 导入库 `sqlite3.lib`、MinGW `libsqlite3.dll.a`、
  Unix `libsqlite3.so`/`libsqlite3.dylib`）；静态库统一 `OUTPUT_NAME sqlite3_static`——
  所有平台一条规则：MSVC 得到 `sqlite3_static.lib`，Unix 自带前缀得到 `libsqlite3_static.a`。
  不要按平台分叉（`if(MSVC) libsqlite3 else() sqlite3_static`）：MSVC 上 `libsqlite3.lib` 的
  `lib` 前缀与 Windows 命名惯例不符，也让文档/CI 要多记一个名字。
- sqlite3 自己的 CMake 包配置跟着包一起安装（`lib/cmake/SQLite3/`、`lib/cmake/SQLite3Static/`），
  不再由仓库外层的路由脚本 `ThirdPartyBuildConfig.cmake` 探测静态库并导出 target：
  消费方不 include 路由脚本、只把 `<preset>/sqlite3` 加进 `CMAKE_PREFIX_PATH` 也能
  `find_package(SQLite3Static CONFIG REQUIRED)`。路由脚本保持“只挑预设 + 追加前缀”的单一职责。
- CI 加断言：MSVC/win_clang 预设上 `grep -aq "sqlite3.dll" lib/sqlite3.lib`——
  导入库是转发桩、含 dll 名；静态库是 .obj 集合、不含该字符串，被覆盖时立刻报错。
- 同一个 amalgamation 编静态/动态/CLI 时另有两个坑：`WINDOWS_EXPORT_ALL_SYMBOLS ON` 让 MSVC/MinGW
  都能导出（不必改官方 `SQLITE_API` 宏）；`install(TARGETS ... RUNTIME/LIBRARY/ARCHIVE DESTINATION)`
  必须分开写，否则 Windows 的 dll 会被装到 `lib/`。

**验证方式**
- MSVC（VS 2026 + CMake 4.3.0-rc1）编驱动工程：安装树为 `lib/sqlite3.lib`（67086B，导入库）、
  `lib/sqlite3_static.lib`（3336784B，静态）、`bin/sqlite3.dll`（1116672B）、`bin/sqlite3.exe`
  （1439744B，`--version` 输出 `3.54.1 ... (64-bit)`）。
- 临时消费方（VS 2026，`-DCMAKE_BUILD_TYPE=Release`）：`find_package(SQLite3)` 打印
  `Found SQLite3: .../sqlite3/lib/sqlite3.lib`；`app.exe` 10240B、`dumpbin /dependents` 含
  `sqlite3.dll`，`third_party_build_deploy_runtime_libraries()` 已把它拷到输出目录，运行输出
  `sqlite 3.54.1 open=0`；链 `SQLite3::SQLite3Static`（`find_package(SQLite3Static CONFIG)`）的
  `app_static.exe` 依赖里没有 `sqlite3.dll`，同样输出 `3.54.1`。

**适用范围**
- MODULE 模式的 `FindSQLite3`（CMake ≥ 3.14 才有该模块）与“同一目录同时放静态库和导入库”的布局；
  CONFIG 模式的包配置（`IMPORTED_IMPLIB`+`IMPORTED_LOCATION`）不需要这套改名。
- 命名规则跨平台统一为“加 `_static` 后缀”：MSVC 得 `sqlite3_static.lib`、其他平台得
  `libsqlite3_static.a`（不要照抄成 `libsqlite3.a`，会与共享库/libtool 命名纠缠）。

**关联**
- `cmake/external_project/sqlite3.cmake`、`cmake/external_project/sqlite3/CMakeLists.txt`、
  `cmake/config/ThirdPartyBuildConfig.cmake`、`.github/workflows/build-release.yml`；
  CHANGELOG `[1.3.0]`；上一轮“静态优先”的命名（`sqlite3_import`）已被本条取代。

## 2026-11-29 CMake 没有“安装目录版的 `$<TARGET_FILE_DIR>`”，MODULE 模式的 find_package 也不给 dll 路径

**现象**
- 想给 `ThirdPartyBuildConfig.cmake` 写一个“构建后拷 dll”和“安装时拷 dll”的辅助函数，
  希望两者都只传 target：构建侧 `$<TARGET_FILE_DIR:demo>` 能算出来，安装侧却写不出来——
  没有对应的 `$<TARGET_INSTALL_DIR>` 之类的生成表达式。
- 同时发现：`$<TARGET_RUNTIME_DLLS:demo>`、`install(TARGETS demo RUNTIME_DEPENDENCIES ...)`
  在本仓链 `SQLite3::SQLite3` 时什么也拷不到，vcpkg 的 applocal 也不起作用。

**根因**
- 构建目录是生成器算出来的，所以有生成表达式；安装位置是 `install(TARGETS ... RUNTIME DESTINATION ...)`
  **声明**的，CMake 不保存这个声明，也没有生成表达式能反查（`$<TARGET_RUNTIME_DLL_DIRS>` 是 3.29 才有，
  而且给的是构建目录）。
- `find_package(SQLite3)` 走 MODULE 模式，`FindSQLite3.cmake` 用 `find_library` 找到 `.lib` 后把它设成
  `IMPORTED_LOCATION`，**不知道 dll 的存在**；`IMPORTED_IMPLIB` 也没有。运行时库相关的链路
  （`TARGET_RUNTIME_DLLS`、`RUNTIME_DEPENDENCIES`、applocal）都要求 `IMPORTED_IMPLIB`+`IMPORTED_LOCATION`
  分别指向导入库和 dll，所以对 MODULE 模式的 target 全部失效。

**修复/规避**
- 部署函数签名接受 target（`third_party_build_deploy_runtime_libraries(<target> [<pkg>...])`），
  用 `add_custom_command(TARGET ... POST_BUILD COMMAND ${CMAKE_COMMAND} -E copy_if_different ...)`；
- 安装函数只能接受目标目录（`third_party_build_install_runtime_libraries(<dir> [<pkg>...])`），
  让调用方传 `${CMAKE_INSTALL_BINDIR}`，与 `install(TARGETS ... RUNTIME DESTINATION)` 保持同一约定；
- 部署文件按后缀白名单收集（Windows `bin/*.dll`、Linux `lib/*.so*`、macOS `lib/*.dylib`），
  不要 `file(GLOB <dir>/*)`：本仓 `<preset>/sqlite3/bin/` 里同时有 `sqlite3.exe`，
  `lib/` 里同时有 `.lib`/`.a`，通配会一起带走；
- 想要 `$<TARGET_RUNTIME_DLLS>` 那一套，前提是自造带 `IMPORTED_IMPLIB` + `IMPORTED_LOCATION` 的
  imported target（即自造包配置），纯 MODULE 路由做不到。

**验证方式**
- 临时消费方工程（`%TEMP%\tpb-smoke`）include 接入脚本后调用三个函数，MSVC 配置/构建/安装：
  构建输出目录出现 `cjson.dll`（POST_BUILD 的 `ThirdPartyBuild: copying runtime libraries`），
  `cmake --install --prefix <inst>` 后 `<inst>/bin/cjson.dll` 存在；
  `third_party_build_runtime_libraries(_libs)` 与 `(_libs cjson)` 分别返回全量与子集。

**适用范围**
- 本仓 `cmake/config/ThirdPartyBuildConfig.cmake` 的消费方接入路径；任何用 CMake 自带 MODULE 模式
  `FindSQLite3`（或类似不提供 dll 信息的 Find 模块）链接动态库的工程。
- 不适用于自造了 `IMPORTED_IMPLIB`/`IMPORTED_LOCATION` 的包配置（那种情况下标准部署机制可用）；
  也不改变静态链接场景（无运行期文件）。

**关联**
- `cmake/config/ThirdPartyBuildConfig.cmake` 的 `third_party_build_runtime_libraries` /
  `third_party_build_deploy_runtime_libraries` / `third_party_build_install_runtime_libraries`；
  `docs/usage.md` 的“运行期依赖与 dll 部署”；`README.md` 动态链接示例。

## 2026-11-29 别用 PowerShell 文本管道往返改仓库里的 UTF-8 中文文档

**现象**
- 为改 README 里两处 `sqlite3.dll` 路径，执行
  `(Get-Content README.md -Raw) -replace ... | Set-Content README.md -Encoding utf8`，
  命令本身退出码 0，但 `git diff` 里 **整篇 README 变乱码**（`浜х墿`、`锛?` 之类），
  且我的 `-replace` 一处都没匹配上（因为读出来的字符串已经是乱码，模式和文本对不上）。

**根因**
- 本机 `pwsh` 读无 BOM 的 UTF-8 文件时按本地 ANSI 代码页解码（中文 Windows 为 GBK/936），
  写回时又按 UTF-8 编码 → 每个汉字被二次编码，整文件被破坏；
  匹配失败是同一个原因（源字符串已是乱码），所以“替换没生效”本身就是个危险信号。
- 用 `read`/`edit`/`write` 工具走的是 UTF-8，不存在这个问题。

**修复/规避**
- 已经写坏时：`git checkout -- <file>` 还原（前提是坏文件里没有别的未提交改动），再用 `edit` 重做。
- 改中文文档一律用 `read` + `edit`（定点替换），不要用 `Get-Content -Raw | -replace | Set-Content`。
- 非要用 PowerShell 全文改，先 `[System.IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)`、
  写完再用 `-Encoding utf8NoBOM`（PS 7）或 `[System.IO.File]::WriteAllText($p, $t, (New-Object Text.UTF8Encoding $false))`，
  并在 `git diff` 里确认没有整篇变动。

**验证方式**
- `git diff --stat` 里 README 只有预期行数变化；再用
  `[System.IO.File]::ReadAllText($f)` 检查不含 `U+FFFD`（本次 6 个改动文件均 ok）。

**适用范围**
- 所有含中文/非 ASCII 的仓库文档与源码（本仓 README/usage/lessons/CHANGELOG 都是 UTF-8 无 BOM）。
- 纯 ASCII 文件不受影响；不影响 `edit` 工具与 git 本身。

**关联**
- 触发文件：`README.md`（已还原并重做）；同类风险文件：`docs/usage.md`、`docs/lessons.md`、`CHANGELOG.md`。

## 2026-11-29 同一个 amalgamation 要同时出静态库、动态库和命令行时的坑

**现象**
- 需求从「sqlite3 只出静态库」变成「静态 + 动态 + `sqlite3` 命令行」，三个产物装在同一个
  `<preset>/sqlite3/` 下；如果静态库和动态库的导入库都叫 `sqlite3.lib`，`find_package(SQLite3)`
  可能命中导入库，静态链接的消费方运行时报缺 `sqlite3.dll`。
- 没有 `sqlite3.c`、只有完整源码树的 `sqlite-src-<ver>` 时，驱动工程编不出东西（源码树要跑
  `tool/mksqlite3c.tcl` 生成 amalgamation，依赖 Tcl）。

**根因**
- CMake 自带 `FindSQLite3` 用 `find_library(NAMES sqlite3 sqlite)` 按**文件名**找库，不区分静态/动态；
  Windows 上静态库与导入库默认同名 `sqlite3.lib`，由目录顺序决定命中谁。
- MSVC 下 dll 默认不导出符号（需要 `__declspec(dllexport)` 或 .def）；官方 sqlite3.c 的导出宏
  `SQLITE_API` 默认是空，直接编 dll 会得到没有导出的空壳。
- `ExternalProject` 的 `INSTALL_COMMAND` 按 target 类型装到 `RUNTIME`(bin)/`LIBRARY`(lib)/`ARCHIVE`(lib)
  三个目录，Windows 的 dll 属于 RUNTIME，导入库属于 ARCHIVE，写错 DESTINATION 会让 dll 落进 lib 或丢失。

**修复/规避**
- 静态库 target 名与输出名保持 `sqlite3`；动态库用独立 target `sqlite3_shared`，并设
  `set_target_properties(... OUTPUT_NAME sqlite3 ARCHIVE_OUTPUT_NAME sqlite3_import)`，
  导入库因此叫 `sqlite3_import.lib`，`FindSQLite3` 只会命中静态库（静态优先，符合预期）。
- 动态库用 `WINDOWS_EXPORT_ALL_SYMBOLS ON` 让 CMake 从目标文件自动生成导出表，MSVC/MinGW 通用，
  比手写 `SQLITE_API=__declspec(dllexport)` 或 .def 简单，也不会污染头文件语义。
- 命令行 `sqlite3_shell` 链**静态库** `sqlite3`（不是 `sqlite3_shared`），这样 exe 不依赖 dll，
  可直接拷到别的机器验证；源码目录没 `shell.c` 时 `if (EXISTS ...)` 跳过并打 STATUS，不报错。
- 安装用一份 `install(TARGETS ${_sqlite3_install_targets} RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
  LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR} ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR})`，
  让 CMake 按 target 类型各归其位，不要在驱动工程里手写 `install(FILES ...dll)`。
- 完整源码树（`sqlite-src-*`）不能当 amalgamation 用：本仓判据仍是 `code/sqlite3/sqlite3.c`，
  要固定版本就拿官方 `sqlite-amalgamation-<code>.zip`（含 `shell.c`）。
- **后续变化（同日晚，动态优先）**：上面的 `ARCHIVE_OUTPUT_NAME sqlite3_import` 已被取代——
  现在改成动态库默认：动态导入库保持 `sqlite3`/`libsqlite3.dll.a`（让 `FindSQLite3` 命中动态库），
  静态库输出名统一加 `_static`（`sqlite3_static.lib`/`libsqlite3_static.a`），
  静态消费走包自带 `SQLite3Static` 包配置。命名规则见本文件「同一个 amalgamation…」之外的
  「`FindSQLite3` 按文件名选库」条目。

**补充坑：MSVC 下动态库与命令行并行链接会抢同名 PDB（`LNK1201`）**
- 现象：`--clean=all` 后重新构建，`Performing build step for 'sqlite3'` 阶段随机失败：
  `LINK : fatal error LNK1201: 写入程序数据库 ".../sqlite3/build/sqlite3.pdb" 时出错`，
  重跑有时又成功（并行调度顺序不同）。
- 根因：动态库 `sqlite3_shared` 和命令行 `sqlite3_shell` 都设了 `OUTPUT_NAME sqlite3`
  （产物 `bin/sqlite3.dll` 与 `bin/sqlite3.exe` 分属不同目录，不冲突），但 MSVC 默认把**链接 PDB**
  命名成 `<OUTPUT_NAME>.pdb`，两个 target 于是在同一构建目录里并行写同一个 `sqlite3.pdb`。
- 修复/规避：给两个 target 显式设置独立的 `PDB_NAME`（`sqlite3_shared` / `sqlite3_shell`），
  产物名不变；只改 `OUTPUT_NAME` 而不管 PDB 的写法在 MSVC 上不可靠。

**验证方式**
- MSVC Release 实测：`install/lib/sqlite3.lib`(3.3MB)、`install/lib/sqlite3_import.lib`(67KB)、
  `install/bin/sqlite3.dll`(1.1MB)、`install/bin/sqlite3.exe`(1.4MB)；`dumpbin /exports sqlite3.dll`
  能看到 `sqlite3_open/exec/close/libversion`；`sqlite3.exe --version` 输出 `3.54.1 ...`。
- 两个临时消费方工程：`find_package(SQLite3)` 的 `SQLite3_LIBRARY` 指向静态 `sqlite3.lib` 且 exe 脱离
  `sqlite3.dll` 能跑；显式链 `sqlite3_import.lib` + 拷 dll 后也能跑，二者都打印 `3.54.1`。

**适用范围**
- 适用于「上游只发 amalgamation/单文件源码、但要同时提供静态库、动态库与 CLI」的接入
  （sqlite3、zlib 类单文件库同理）；不适用于上游自带 CMake 工程且已提供 target 的库（cJSON/googletest）。
- `WINDOWS_EXPORT_ALL_SYMBOLS` 只解决导出，不解决 ABI：MSVC 的 `/MD` 与 `/MDd` 仍不能混，沿用本仓预设分族。
- macOS/Linux 未在本机实测（只验证了文件布局逻辑），首次 CI 跑通前视为待确认。

**关联**
- 提交：`feat: sqlite3 同时产出静态库、动态库与命令行`
- 文件：`cmake/external_project/sqlite3/CMakeLists.txt`、`docs/usage.md` FAQ 13、
  `.github/workflows/build-release.yml` 的产物版本闸。

## 2026-11-29 给没有 CMake 工程的上游（sqlite3 amalgamation）套 ExternalProject 的四个坑

**现象**
- 新增 sqlite3 时连续踩到四类问题：下载校验失败（`URL_HASH mismatch`）、解压后多一层目录、
  消费方 `find_package(SQLite3 CONFIG)` 找不到包、以及版本闸/manifest 拿不到版本。

**根因**
- sqlite.org 只发布 **SHA3-256**，CMake `file(DOWNLOAD)`/`ExternalProject` 的 `URL_HASH`
  只支持 MD5/SHA1/SHA256 → 必须自己算 SHA256 写进 `SQLITE3_URL_HASH`，换版本就得重算。
- amalgamation zip 解压出来是 `sqlite-amalgamation-<code>/` 单层目录，不是平铺的
  `sqlite3.c` → 驱动工程要用 `file(GLOB ... "${SQLITE3_SOURCE_DIR}/sqlite3.c"
  "${SQLITE3_SOURCE_DIR}/*/sqlite3.c")` 兼容两种布局；本地源码判据同理用 glob，不能用固定路径。
- sqlite3 上游**不发 CMake 包配置**，只有头文件 + 库。因此 `find_package(SQLite3)` 默认走
  MODULE 模式的 `FindSQLite3`（靠 `CMAKE_PREFIX_PATH` 找 `include/sqlite3.h` + `lib/`）；
  我们后来自己在驱动工程里生成 `lib/cmake/SQLite3/`（以及静态库的 `SQLite3Static`），
  加了 `CONFIG` 才用我们的包配置，不加 `CONFIG` 仍走模块 —— 二者行为不同，文档必须说清。
- 没有 `sqlite3ConfigVersion.cmake` 时 `package.sh` 的 `read_package_version()`（读 `<pkg>/lib/cmake/<X>/`）
  不适用，只能从 `sqlite3.h` 的 `#define SQLITE_VERSION` 取版本；CI 的两个版本闸同理。
- 头文件里的宏是**对齐格式**：`#define SQLITE_VERSION        "3.54.1"`（宏名与值之间有多个空格）。
  按 `#define SQLITE_VERSION "` 单空格写 `sed` 会一条都取不到 → 版本变成 `unknown`，
  `package.sh` 的 manifest 与 CI 闸静默失配。必须用 `[[:space:]]+` 匹配空白。
- 顺带：驱动工程里不能用 `break()` 写“找到即退出”的循环（CMake 3.17 才有，本仓
  `cmake_minimum_required(VERSION 3.14)`），改写成 `if (NOT <found> AND EXISTS ...)` 逐个尝试。

**修复/规避**
- `SQLITE3_URL_HASH` 用自算 SHA256 并在注释里同时记录官方 SHA3-256，便于交叉核对；
  离线或换版本时把 `sqlite3.c`/`sqlite3.h` 放进 `code/sqlite3/` 走本地源码分支，绕开下载校验。
- 驱动工程用 `file(GLOB)` 找 `sqlite3.c`/`sqlite3.h`/`sqlite3ext.h`（含一层子目录），
  CONFIGURE/BUILD/INSTALL 命令全部显式写（上游无 CMake 工程，ExternalProject 不会自动生成）。
- 消费方文档两条路都写清：`find_package(SQLite3 REQUIRED)`（CMake 自带模块，默认命中动态库）、
  `find_package(SQLite3 CONFIG REQUIRED)`（我们的包配置，target 带 import lib + dll 路径）与
  `find_package(SQLite3Static CONFIG REQUIRED)`（静态库）。
- 版本一律从 `sqlite3.h` 读：`read_header_version()`（`package.sh`）与 CI 的
  `sed -n 's/^#[[:space:]]*define[[:space:]]\+SQLITE_VERSION[[:space:]]\+\"\([^"]*\)\".*/\1/p'`，
  两者用同一个模式，改一处就要同步另一处。

**验证方式**
- 下载页 SHA3-256 与 zip 实算 SHA3 一致、SHA256 实算值与 `SQLITE3_URL_HASH` 一致（本次 3.54.1 已核对）。
- 本地用真实 3.54.1 amalgamation 跑通驱动工程：`cmake -S cmake/external_project/sqlite3 -B <tmp>
  -DSQLITE3_SOURCE_DIR=<解压目录>` → `cmake --build`（产出 `sqlite3.lib`）→ `cmake --install`
  （产出 `include/sqlite3.h`、`include/sqlite3ext.h`、`lib/sqlite3.lib`）。
- 再建一个临时消费方工程只写 `find_package(SQLite3 REQUIRED)` + `target_link_libraries(app PRIVATE
  SQLite3::SQLite3)`，确认 CMake 报 `Found SQLite3: ... (found version "3.54.1")` 且能跑出
  `sqlite3_libversion()`。
- 版本解析用 Git Bash 实测：`pin=3.54.1`、头文件 `actual=3.54.1`、`read_header_version=3.54.1` 一致。
- 未跑完整预设构建与 GitHub Actions（本机没有整套预设环境，CI 由 push tag 触发）。

**适用范围**
- 所有“上游无 CMake 工程、只发源码包”的库接入（amalgamation 型：sqlite3、zlib 的
  `zlib-<ver>.tar.gz` 类似但自带 CMake 除外）；版本闸/打包脚本改动同样适用。
- 不适用于上游自带 CMake 包配置的库（cJSON/googletest 那种 `find_package(X CONFIG)` 才正确）。

**关联**
- 提交：`feat: 接入 sqlite3 3.54.1 静态库，版本升到 1.3.0`（见工作区改动）；
- 文件：`cmake/external_project/sqlite3.cmake`、`cmake/external_project/sqlite3/CMakeLists.txt`、
  `script/package.sh`、`.github/workflows/build-release.yml`、`docs/usage.md` FAQ 11/12。

## 2026-11-29 DSH 受限沙箱在 `E:` 盘无法授予 workspace 权限，所有 shell 调用须走 `danger-full-access`

**现象**
- 在 `E:\code\third-party-build` 会话里执行任何 `pwsh`/shell 命令，都在启动阶段失败，
  命令根本没跑：
  `Error: sandbox-local: windows-acl workspace grant failed: Win32Error: SetNamedSecurityInfoW failed (Win32 5): grantWrite(E:\code\third-party-build)`。
- 换成 `danger-full-access` 重跑同一条命令即正常。

**根因**
- 受限沙箱（workspace-write）在会话启动时为 workspace 目录设置 ACL 写授权；
  该盘符/该目录上 `SetNamedSecurityInfoW` 返回 Win32 5（`ERROR_ACCESS_DENIED`），
  授权步骤失败导致后续所有命令被拒绝。属于 ACL 写权限问题，与命令内容、
  是否需要联网、是否 `git` 无关；会话权限模式本身没生效，所以看起来像“所有命令都坏了”。

**修复/规避**
- 本盘符（`E:`）下的会话：所有 `pwsh` 调用直接带
  `sandbox_permissions: "danger-full-access"` + 一句 `justification`，
  不要先试受限模式再重试，省一轮失败。
- 判断“是沙箱还是命令本身出错”的判据：报错里有没有 `sandbox-local:` /
  `windows-acl` / `grantWrite(<workspace>)`——有就是沙箱授权失败，命令没执行过，
  此时命令本身的写法对不对还不知道，不要求改命令。

**验证方式**
- 同一命令加 `danger-full-access` 后能返回真实输出（如 `git status -sb` 打印分支行）。
- 复核本次：`git status -sb`、`git ls-remote`、`Get-Item` 读联接属性、`Invoke-RestMethod`
  查 GitHub API 均在 `danger-full-access` 下一次性成功。

**适用范围**
- 本机 DSH 会话，workspace 位于 `E:` 盘（至少 `E:\code\third-party-build`、
  `E:\code\third_lib` 路径族）。`D:` 盘或其他机器未验证，写“待确认”。
- 不适用于沙箱已启动成功后的**策略性**拒绝（例如写入 workspace 外路径时的
  “file access denied”），那类仍按正常审批流程处理。

**关联**
- 交接文档 `docs/handoff/2026-11-29-rename-handoff.md` 第 4 节“沙箱”行；
- 本次复核：`git ls-remote` / GitHub Release API / `E:\code\origin\CMakeLists.txt` 实读。

## 2026-11-29 PowerShell 里没有 `mklink`：重建 `origin/third_party` 联接必须交给 cmd

**现象**
- 在 PowerShell 里执行 `mklink /J E:\code\origin\third_party E:\code\third-party-build\release`
  报 `mklink : 无法将“mklink”项识别为 cmdlet、函数、脚本文件或可运行程序的名称`
  （`CommandNotFoundException`），看起来像 PATH 或权限问题。

**根因**
- `mklink` 是 **cmd.exe 的内置命令**，不是独立可执行文件，PowerShell 只按 PATH
  查 `mklink.exe`，必然找不到。与管理员权限无关。

**修复/规避**
- 走 cmd：`cmd /c mklink /J <链接> <目标>`；
  或 PowerShell 原生：`New-Item -ItemType Junction -Path <链接> -Target <目标>`。
- 两个前置条件：目标目录（`release/`）必须已存在；链接名必须尚不存在，
  否则分别报“系统找不到指定的路径”/“当文件已存在时，无法创建该文件”。
- **删旧联接只能用 `rmdir <链接>`**（对 junction 只摘链接），
  不要用 `Remove-Item -Recurse` / `rm -rf`，那会删进目标真目录。

**验证方式**
- `Get-Item <链接> -Force | Select-Object Target,LinkType` 应显示
  `LinkType = Junction` 且 `Target` 为新路径、`Test-Path $_.Target` 为 `True`（排除断链）。

**适用范围**
- Windows + PowerShell 5.1/7，任何目录联接（junction）操作。
  符号链接 `/D` 才需要管理员或开发者模式；`/J` 不需要。
- 不适用于 Git Bash：Git Bash 里同样调不到 `mklink`，要写 `cmd //c 'mklink /J ...'`。

**关联**
- 交接文档 `docs/handoff/2026-11-29-rename-handoff.md` 第 2 节步骤 ③；
- 本次复核：`E:\code\origin\third_party` → `E:\code\third-party-build\release`
  已是有效 Junction（`targetExists: True`）。

## 2026-11-29 CMake 的 `string(REGEX)` 不按行匹配：改 `.pc` 时用 `"^key=.*$"` 会吃掉整个文件

**现象**
- 给 `<cjson>/lib/pkgconfig/libcjson.pc` 做“去绝对路径”改写后，文件从 10 行变成 1 行，
  只剩 `libdir=${pcfiledir}/..`，`Name/Version/Libs/Cflags` 全部消失，pkg-config 直接不可用。

**根因**
- 脚本里写的是 `string(REGEX REPLACE "^libdir=.*$" ...)`。CMake 的正则**不是按行**的：
  `^` / `$` 只匹配整个字符串的首尾，而 `.` 会匹配换行符，于是 `^libdir=.*$` 命中整段内容，
  整份文件被替换成一行。

**修复/规避**
- 行级替换要显式写出换行边界，并用 `[^\n]` 限制到行内：
  `string(REGEX REPLACE "(^|\n)libdir=[^\n]*" "\\1libdir=\${pcfiledir}/.." _content "${_content}")`。
- 替换串里的 `${pcfiledir}` / `${_IMPORT_PREFIX}` 必须用 `\$` 转义，否则本脚本先展开成空值。
- 幂等判据要查“两条关键行都已就位”，而不是“文件里出现过 `pcfiledir` 这个词”——
  半改坏的文件会因此被当成“已完成”跳过。

**验证方式**
- 改写后 `cat` 全文件确认结构完整（`grep -cE '^(libdir|includedir)=' = 2`，且 `Name:`/`Version:` 仍在）。
- `grep -rlE '([A-Za-z]:/|/home/|/Users/)' release/*/cjson/lib/pkgconfig/*.pc` 必须无输出。
- 把 cjson 目录复制到别处，用 `PKG_CONFIG_PATH=<新位置>/cjson/lib/pkgconfig pkg-config --variable=libdir libcjson`
  应返回新位置的 `lib`（本机无 pkg-config，改用“无绝对路径”作为等价判据）。

**适用范围**
- 所有用 `string(REGEX REPLACE ...)` 处理多行文本（`.pc`、导出 `.cmake`、`.conf`、脚本）的 CMake 代码。
- 不适用于单行字符串；也不改变 `file(READ)` 会保留换行符这一点。

**关联**
- 变更：`cmake/external_project/cjson_relocatable.cmake`（pkg-config 段）、`CHANGELOG.md`（1.2.0 修复）

## 2026-11-29 CMake 包配置能重定位，不等于 pkg-config 文件也能

**现象**
- `find_package(cJSON CONFIG)` 在搬家后正常，但 `pkg-config --cflags libcjson` 仍返回构建机路径
  （本地 `E:/code/third_lib/...`、CI 产物 `D:/a/third_lib/...`）。

**根因**
- cJSON 上游用 `CMAKE_INSTALL_FULL_LIBDIR` / `CMAKE_INSTALL_FULL_INCLUDEDIR` 生成 `.pc`，
  与它生成 `export(TARGETS)` 时同样写绝对路径；之前只修了 CMake 导出，没管 `.pc`。

**修复/规避**
- 在 `cjson_relocatable.cmake` 里一并把 `.pc` 的 `prefix` / `libdir` / `includedir` 改成
  `${pcfiledir}` 相对形式（`.pc` 位于 `<pkg>/lib/pkgconfig/`，故 `libdir=${pcfiledir}/..`）。

**验证方式**
- 见上一条（文件里无绝对路径、搬目录后解析结果随位置变化）。

**适用范围**
- 会同时生成 CMake 包配置与 `.pc` 的三方库；只生成其中一种的库按需处理。

**关联**
- 变更：`cmake/external_project/cjson_relocatable.cmake`

## 2026-11-29 分发物的版本要随产物走，但只保留一个源（`CMakeLists.txt`）

**现象**
- 只拿到 `third_party/<preset>` 或解压出的压缩包时，无法判断这批库是 ThirdPartyBuild 的哪个版本产出的；
  版本只写在仓库侧的 `CMakeLists.txt` / `README.md` / 打包产物里的 `out/pkg/*.manifest.json` 中。
- 反向尝试：把版本写进接入脚本，但接入脚本是**按预设共享**的同一份文件，一旦写死版本，
  升级版本就要同时改 `CMakeLists.txt` 与脚本，两处必然漂移。

**根因**
- “谁是唯一源”没定清：ThirdPartyBuild 自身版本（整仓唯一值）适合放进接入脚本；三方包版本
  （每预设不同）只能由各包自带 `<Pkg>ConfigVersion.cmake` 提供。二者混在一起才会打架。

**修复/规避**
- 接入脚本（现名 `cmake/config/ThirdPartyBuildConfig.cmake`）里写占位符 `set(ThirdPartyBuild_VERSION "@THIRD_PARTY_BUILD_VERSION@")`，
  由 `script/refresh_config_file.sh` 与 `script/package.sh` 在生成/打包时用 `sed` 从
  `CMakeLists.txt` 的 `set(THIRD_PARTY_BUILD_VERSION "x.y.z")` 替换；源码目录里没替换时回退 `unknown`。
- 同时给出 `THIRD_PARTY_BUILD_VERSION` 兼容别名；三方包版本不进脚本。
- 文件名按 CMake 包配置惯例取 `ThirdPartyBuildConfig.cmake`（不再叫 `third_lib.cmake`，与仓库同名有歧义；
  也不用 `third_lib_router.cmake` 这种实现导向的名字）。注意它**不参与 `find_package(ThirdPartyBuild)` 的搜索**，
  是显式 `include()` 的入口，所以不需要（也不该伪造）`ThirdPartyBuildConfigVersion.cmake`。

**验证方式**
- `./script/refresh_config_file.sh` 后 `release/cmake/ThirdPartyBuildConfig.cmake` 里是 `set(ThirdPartyBuild_VERSION "1.2.0")`。
- `cmake -P` 探针 `include(.../cmake/ThirdPartyBuildConfig.cmake)` 后 `message` 出 `ThirdPartyBuild_VERSION=1.2.0`。
- `./script/package.sh` 打的包解压后 `cmake/ThirdPartyBuildConfig.cmake` 里版本与包名一致。

**适用范围**
- 所有“仓库 == 分发单元、产物按预设/变体分目录”的预编译依赖仓库。
- 不适用于版本只在打包层维护、树内不需要自描述的场景（如纯源码子模块）。

**关联**
- 变更：`cmake/config/ThirdPartyBuildConfig.cmake`、`script/refresh_config_file.sh`、`script/package.sh`、
  `README.md`、`docs/usage.md`、`CHANGELOG.md`（1.2.0）

## 2026-11-29 预编译产物不进版本库：配方进 git，二进制进 Release

**现象**
- `release/` 里存着 13 个预设的编译产物（约 166MB），每次 CI 构建/发布都会改写大量二进制；
  `git diff` 无法审阅、合并冲突只能整目录取一边（rebase 时同一预设出现 20 个 add/add 冲突）。

**根因**
- 把“配方”（CMakeLists/Presets/脚本）和“产物”（`.lib/.a/.dll/.so`）放在同一个版本库里。
  git 对二进制只做“整文件替换 + 有限的 delta”，同一文件反复重建会让历史线性膨胀，且无法 review。

**修复/规避**
- `.gitignore` 加 `release`，`git rm -r --cached release`（磁盘保留），产物只从 GitHub Release
  附件（压缩包 + `.sha256` + `.manifest.json` + `SHA256SUMS.txt`）或本地构建获得。
- 删除 CI 的 `publish` 回写 job 与“安装树 artifact”步骤：master push 只验证能构建；
  tag 触发时统一发布到 Release（Release 前先删同名 Release，保证重发幂等）。
- `script/package.sh` 生成 manifest（各三方包版本 + `library_files` 逐文件 SHA256 + 归档 SHA256），
  CI 用 `Verify manifest against pins` 复核“实际打进包里的版本”，Release 附件再加汇总的 `SHA256SUMS.txt`。

**验证方式**
- `git ls-files release | wc -l` = 0；`git check-ignore -v release/<preset>` 命中 `.gitignore`。
- `./script/package.sh --preset msvc_x64_release` 产出 zip + `.sha256` + `.manifest.json`；
  `manifest.packages` 与 `GTEST_GIT_TAG`/`CJSON_GIT_TAG` 一致。
- workflow 用 pyyaml 解析：jobs 只有 `build` / `release`，矩阵 10 项。

**适用范围**
- 二进制为主的“预编译依赖”仓库；源码仓库不适用。
- 消费方需要能访问 Release 或本地构建；纯离线环境要先自行构建一次。

**关联**
- 变更：`.gitignore`、`.github/workflows/build-release.yml`、`script/package.sh`、
  `CMakeLists.txt`（1.2.0）、`README.md` / `docs/usage.md` / `CHANGELOG.md`

## 2026-11-29 判断“CMake 导出是否可重定位”必须扫全部 `<Pkg>*.cmake`

**现象**
- `cjson_relocatable.cmake` 第一版只改 `cjson.cmake` 的 `set(_IMPORT_PREFIX "<构建机路径>")`，
  检查脚本也只 `grep` 这一行，看起来“13 个预设全部可重定位”。
- 实际把包解压到别处后 `find_package(cJSON CONFIG)` 报：
  `The imported target "cjson" references the file "D:/a/ThirdPartyBuild/.../libcjson.dll.a" but this file does not exist.`

**根因**
- cJSON 的导出由 4 个文件组成：`cJSONConfig.cmake`（`CJSON_INCLUDE_DIRS`）、`cjson.cmake`
  （`_IMPORT_PREFIX` + `INTERFACE_INCLUDE_DIRECTORIES`）、`cjson-release.cmake`
  （`IMPORTED_IMPLIB_RELEASE`/`IMPORTED_LOCATION_RELEASE`/`_cmake_import_check_files_for_cjson`）、
  `cJSONConfigVersion.cmake`（无绝对路径）。只改一个文件当然不够。

**修复/规避**
- 改写脚本对目录内**所有** `*.cmake` 做：把所有引号内绝对路径替换成 `${_IMPORT_PREFIX}/...`，
  删掉已有推导行后按需补一次 4 级 `get_filename_component(_IMPORT_PREFIX ...)`，内容无变化则不写（幂等）。
- 检查手段也要“全量”：`grep -rn 'set(_IMPORT_PREFIX "' <pkg>/lib/cmake` 必须无输出，
  而不是只查一个文件。

**验证方式**
- 13 个预设就地重跑改写脚本后：`all exports relocatable`、无重复推导块；再跑一次输出
  `0 file(s) patched`（幂等）。
- 用打包出来的 zip 解压到全新目录，MSVC 消费方 `find_package(cJSON CONFIG REQUIRED)` 能配能编能跑。

**适用范围**
- 用 `install(EXPORT ...)` 且 `DESTINATION` 为绝对路径（`CMAKE_INSTALL_FULL_LIBDIR`）的上游项目；
  googletest 这类用相对 DESTINATION 的包本身就可重定位。

**关联**
- 变更：`cmake/external_project/cjson_relocatable.cmake`、`.github/workflows/build-release.yml`（可重定位检查）

## 2026-11-28 顶层没有 install 规则时，Makefile 生成器不会生成 `install` 目标

**现象**
- CI 的 macOS job（`darwin_clang_release`）在 `cmake --build --preset darwin_clang_release_build` 末尾报：

  ```
  [100%] Completed 'googletest'
  [100%] Built target googletest
  make: *** No rule to make target `install'.  Stop.
  Error: Process completed with exit code 2.
  ```

  产物其实是完整的（日志里 googletest 的 `Install the project...` 已经跑完），只死在外层 `install` 目标上。

**根因**
- 接入脚本收敛为唯一一份后，顶层 `CMakeLists.txt` 里唯一的 `install(FILES ...)` 被删除，顶层**再无任何 install 规则**。
- CMake 的 Makefile 系生成器（Unix Makefiles / MinGW Makefiles / NMake）只在存在 install 规则时才生成 `install` 目标；
  Ninja 生成器则总会生成（空跑也算成功）——所以 Windows（Ninja）job 通过，macOS/Linux（Makefiles）必失败。
- 最小复现（VS 环境、`-G "NMake Makefiles"`、`project(probe NONE)` 无 install 规则）：
  `NMAKE : fatal error U1073: don't know how to make 'install'`。

**修复/规避**
- build preset 的 `targets` 从 `["all","install"]` 改成 `["all"]`：三方库各自有 `ExternalProject` install step，
  已经在 `all` 里装到 `release/<preset>`，外层 `install` 是多余的。
- 保留可用性：`script/cmake_tools.sh --install`（`cmake --install`）没有规则时是成功的空操作，不会报错；
  以后真给顶层加 install 规则时，再把 `install` 加回 `targets`。

**验证方式**
- `cmake --list-presets=build` 正常；解析 `CMakePresets.json` 后所有 build preset 的 `targets` 只剩 `all`。
- 本机 Ninja 预设 `cmake --build --preset msvc_x64_release_build` 通过；Makefile 系由 CI（macOS/Linux job）复验。

**适用范围**
- 用 `cmake --build --preset` 批量跑多个 target 的构建；单独 `cmake --install` 不受影响。
- 仅顶层“没有 install 规则”时触发；有 install 规则（哪怕只是 `install(CODE ...)`）的工程不会遇到。

**关联**
- 变更：`CMakePresets.json`（`project_build_base.targets`）、`.github/workflows/build-release.yml`（step 名与注释）、
  `README.md` / `docs/usage.md`（入口说明）、`docs/lessons.md`（本条目 + 修正旧条目）

## 2026-11-28 ThirdPartyBuildConfig.cmake 只做路由，三方库一律走自带 find_package

**现象**
- 旧的 `cmake/config/ThirdPartyBuildConfig.cmake` 会给 cJSON / googletest 手工造 imported target
  （`third_lib::cjson`、`third_lib::gtest`），还用 `find_library` 自己拼 include/lib 路径，
  于是同一份“路径解析逻辑”要在脚本里和维护者脑子里各维护一遍；cJSON 又另有一份
  `cjson.cmake` 兼容片段做同目录转发，`release/<preset>/cmake/` 里因此要放两个文件。
- 而两个三方库本身都带 CMake 包配置：googletest 的 `GTestConfig.cmake` 可重定位，
  cJSON 有 `cJSONConfig.cmake`（但前缀写死，见下一条）。手造 target 属于重复实现。

**根因**
- 最初的接入脚本是为了绕过 `${CMAKE_THIRD_PARTY_PATH}/${CMAKE_PRESET}` 这种“路径要消费方自己拼”
  的老写法，顺带把 target 也包了；预设路由（按编译器 + 构建类型挑 `<root>/<preset>`）才是真正
  消费方缺的那块。路由一旦独立，target 层就没有存在价值。
- 多份 `ThirdPartyBuildConfig.cmake` 的来源不是手抄，而是 `install(FILES ...)` 的产物：每个预设
  `installDir=release/<preset>`，所以装出来各有一份；这也解释了为什么它们内容完全相同。

**修复/规避**
- `ThirdPartyBuildConfig.cmake` 只做两件事：挑预设目录、把 `<preset>/googletest`、`<preset>/cjson`
  `list(APPEND CMAKE_PREFIX_PATH ...)`。之后消费方写标准写法：
  `find_package(cJSON CONFIG)` → target `cjson`；`find_package(GTest CONFIG)` → `GTest::gtest(_main)`。
- 删掉 `third_lib_add_package()` / `third_lib_add_packages()` / `THIRD_LIB_AUTOLOAD` /
  `third_lib::*` target / `CJSON_*`、`GTEST_*` 兼容变量，以及 `cmake/config/cjson.cmake` 片段；
  预设目录的 `cmake/` 里曾有 `cjson.cmake` + `ThirdPartyBuildConfig.cmake` 两个文件。
- 后续（同一决策的延伸）：路由脚本与预设无关，**不再按预设复制**。仓库只维护一份
  `release/cmake/ThirdPartyBuildConfig.cmake`，`release/<preset>/cmake/` 整个删除；压缩包由
  `script/package.sh` 打包时把这份注入到顶层 `cmake/`，解压后依旧自足。
  代价：直接 vendored 单个预设目录时没有 `cmake/ThirdPartyBuildConfig.cmake`，要么把它拷进去，
  要么自己 `list(APPEND CMAKE_PREFIX_PATH "<preset>/googletest" "<preset>/cjson")`。
- 选预设的规则与 MSVC ABI 护栏保持原样（`_debug/_release` 只在 MSVC ABI 族强制、其余族允许退让）。

**验证**
- 消费方只写 `set(THIRD_PARTY_BUILD_ROOT ...)` + 两个 `find_package`，Debug 与 Release 两套预设都能
  configure/构建/运行（`ok cjson {"v":1}`、gtest 用例 PASSED）。
- `release/cmake/` 只有一份 `ThirdPartyBuildConfig.cmake`（11KB），13 个 `release/<preset>/cmake/` 已删除；
  `script/refresh_config_file.sh` 会 `Remove per-preset cmake dir`；
  `script/package.sh` 打的包里顶层有 `cmake/ThirdPartyBuildConfig.cmake` + `USAGE.md`。

**适用范围**
- 所有通过 `install(FILES ...)` 分发接入脚本、且依赖 `<root>/<preset>` 布局的场景。
- 不适用于需要“库文件不在标准 `lib/`、包配置缺失”的三方库：那种仍然只能手写路径。

**关联**
- 变更：`cmake/config/ThirdPartyBuildConfig.cmake`（纯路由）、删除 `cmake/config/cjson.cmake`、
  `README.md` / `docs/usage.md` / `CHANGELOG.md`（1.1.0）、origin `src/CMakeLists.txt`
  （改回 `find_package(GTest CONFIG QUIET)`）
- 相关经验：“cJSON 的 CMake 导出不可重定位”、“消费方不该被要求提供 CMAKE_PRESET”

## 2026-11-28 cJSON 的 CMake 导出不可重定位：安装后改写，升级版本无用

**现象**
- 把 `release/<preset>/cjson` 装到 `origin/third_party/<preset>/` 后，消费方
  `find_package(cJSON CONFIG)` 直接失败：
  `The imported target "cjson" references the file "D:/a/ThirdPartyBuild/release/msvc_x64_release/cjson/lib/cjson.lib" but this file does not exist.`
- `release/<preset>/cjson/lib/cmake/cJSON/cjson.cmake:50` 是
  `set(_IMPORT_PREFIX "D:/a/ThirdPartyBuild/.../cjson")`，`INTERFACE_INCLUDE_DIRECTORIES`、
  `IMPORTED_IMPLIB_*`、`IMPORTED_LOCATION_*`、`CJSON_INCLUDE_DIRS` 全是绝对路径。

**根因**
- cJSON 上游 `CMakeLists.txt` 用绝对路径做安装 DESTINATION：
  `install(EXPORT "${CJSON_LIB}" DESTINATION "${CMAKE_INSTALL_FULL_LIBDIR}/cmake/cJSON")`，
  并在 `install(TARGETS ... INCLUDES DESTINATION "${CMAKE_INSTALL_FULL_INCLUDEDIR}")`。
  CMake 只有在 DESTINATION 是相对路径时才按“文件自身位置”推前缀；绝对 DESTINATION 会把
  构建机路径原样写进导出文件。
- 升级版本没用：v1.7.15 与 v1.7.19 的这段 CMakeLists 完全一样（实测两版都写死）。
  googletest 则用相对 DESTINATION，`_IMPORT_PREFIX` 由 `get_filename_component` 推导，天然可重定位。

**修复/规避**
- 新增 `cmake/external_project/cjson_relocatable.cmake`（`cmake -P` 脚本），由
  `ExternalProject_Add_Step(... DEPENDEES install ...)` 在 cJSON 装完后调用：
  把 `set(_IMPORT_PREFIX "<绝对路径>")` 换成 4 级 `get_filename_component`，
  再把残留的 `"<旧前缀>/...` 换成 `"${_IMPORT_PREFIX}/...`。
- 脚本要处理“安装树已被搬到别处”的情况：旧前缀不一定等于当前 `CJSON_INSTALL_DIR`，
  所以先扫描同目录 `*.cmake` 找出文件里记录的旧前缀，再按它替换。
- 替换串里的 `${_IMPORT_PREFIX}` 必须写成 `\${_IMPORT_PREFIX}`，否则会被 `-P` 脚本先展开成空，
  生成 `IMPORTED_IMPLIB_RELEASE "/lib/cjson.lib"` 这种废文件。
- CI 的依赖版本闸增加检查：`release/<preset>/cjson/lib/cmake/cJSON/cjson.cmake` 里出现
  `set(_IMPORT_PREFIX "` 即判失败。

**验证**
- 对 13 个预设就地跑改写脚本：全部 `0 file(s) patched`（第二次起幂等）、
  `pinned=0`、`get_filename_component(_IMPORT_PREFIX` 出现 4 次。
- 消费方把包目录挪到 `out/reloc_test/` 后 `find_package(cJSON CONFIG REQUIRED)` 成功，
  可执行文件输出 `ok cjson v=1`；Debug 预设同样通过。
- 未跑真实 CI（本地改的是已安装产物，下次 tag 会由 CI 重新构建并复查）。

**适用范围**
- cJSON v1.7.15 / v1.7.19（上游未改用相对 DESTINATION 前都适用）；Windows MSVC/MinGW 与
  Linux/macOS 的导出文件结构相同，都走同一脚本。
- 不适用于已经可重定位的包（googletest），脚本按“有无绝对前缀”判断，不会误改。

**关联**
- 新增 `cmake/external_project/cjson_relocatable.cmake`；改 `cmake/external_project/cjson.cmake`
  （去 `install(FILES ... cjson.cmake)`，加 `ExternalProject_Add_Step`）；
  `.github/workflows/build-release.yml`（可重定位检查）
- 相关经验：“删除自研 cjson.cmake / googletest.cmake 片段前先看库自带包配置”

## 2026-11-28 CI 里 vcvars 的 arch 必须跟着 preset 走：x86 预设不能用 x64 环境

**现象**
- `build-release.yml` 里 `ilammy/msvc-dev-cmd` 固定写 `arch: x64`，而矩阵同时包含 `msvc_x86_debug` /
  `msvc_x86_release`。这两项会拿到 `Hostx64/x64` 的 `cl.exe` 与 x64 的 `INCLUDE`/`LIB`，产物要么直接
  报机器类型冲突（`LNK1112: module machine type 'x64' conflicts with target machine type 'x86'`），
  要么静默编出 x64 库却被贴上 `msvc_x86_release` 的包名发出去。

**根因**
- `CMakePresets.json` 里 `msvc_x86_debug` 写的是 `"architecture": { "value": "x86", "strategy": "external" }`。
  `strategy: external` 的含义是“架构由外部环境决定”，CMake 不会自己注入 `-m32`；Ninja 生成器也不加载
  `vcvars`。所以目标架构**只**由进程里 `cl.exe` 的版本（`Hostx64/x64` 还是 `Hostx64/x86`）和
  `INCLUDE`/`LIB` 决定，写死 `arch: x64` 就等于把 x86 预设按 x64 编。

**修复/规避**
- 矩阵给每个 `msvc_*` 项显式写 `arch`（`msvc_x64_*` → `x64`，`msvc_x86_*` → `x86`），
  step 用 `arch: ${{ matrix.arch || 'x64' }}`，漏写时退回 x64 而不是传空值。
- 本地等价开关是 `export ARCHITECTURE=x86` 后再 `source script/load_msvc_env.sh`。
- 判断某个预设是不是“架构外部决定”，看 `CMakePresets.json` 里该预设的 `architecture.strategy`。

**验证**
- `yaml.safe_load` 解析 workflow：矩阵 10 项，4 个 msvc 项的 `arch` 为 `x64/x64/x86/x86`，与 preset 名一致；
  build job 13 个 step 不变。
- 本地 `ARCHITECTURE=x86 source script/load_msvc_env.sh` 后 `cl` 输出 `Version 19.52.37029 for x86`。
- CI 侧真实效果待下次推 tag 确认（未跑 CI）。

**适用范围**
- 所有“用 Ninja + `architecture.strategy=external` 的 CMake preset，靠 vcvars/环境变量决定目标架构”的组合
  （Windows MSVC 与 clang-cl 同理）。不适用于 Visual Studio 生成器：那时架构由 `-A`/`CMAKE_GENERATOR_PLATFORM`
  显式给出，环境里 `HOST` 与 `TARGET` 可以不同。

**关联**
- 提交：`ci: vcvars 的 arch 由矩阵显式指定，修复 x86 预设按 x64 构建`
  （`.github/workflows/build-release.yml`、`README.md`、`docs/usage.md`、`CHANGELOG.md`）
- 相关经验：“CI 里不要 `source load_msvc_env.sh`”、“`load_msvc_env.sh` 里写 `readonly` …”

## 2026-11-28 重发同一个 tag：`action-gh-release` 不会删旧附件，必须先删 Release

**现象**
- 挪动 `v1.0.0` 后强推 tag 重跑 CI，GitHub Release 里同时存在新包和上一轮构建的旧包（同名文件被覆盖，
  旧版本号/旧预设的附件留下），下载者分不清哪个是当前代码的产物。

**根因**
- `softprops/action-gh-release` 的语义是“创建或更新”：按文件名上传/覆盖，**从不删除**未出现在本次 `files`
  列表里的历史附件。tag 被强推后，Release 仍复用它原来的附件集合。

**修复/规避**
- 在 `release` job 的上传步骤之前加一步（`GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}`）：
  `gh release view "${GITHUB_REF_NAME}" && gh release delete "${GITHUB_REF_NAME}" --yes`，
  没有 Release 时跳过。删 Release 不会删 tag，`action-gh-release` 随后会重新创建。
- 另外注意：`git tag -f` 只改本地，远端得 `git push -f origin <tag>`（或 `./script/git_oper.sh push <tag> -f`）。

**验证**
- 本地 `python -c "yaml.safe_load(...)"` 解析 workflow 通过（jobs: build/publish/release，
  release steps 4 个）；删出的 `run` 块 `bash -n` 通过。
- 真正的幂等性要等下次推 tag 才能确认（未跑 CI）。

**适用范围**
- 用 `action-gh-release`/`gh release upload` 发布、且可能强推 tag 重发的 workflow；不适用于一次性发布后永不重发的场景。

**关联**
- 提交：`ci: 发布前删除同名 Release，保证重发幂等`（`.github/workflows/build-release.yml`、`README.md`）

## 2026-11-28 macOS 的 BSD getopt 不认 `--long`：CI 里 `--preset` 被吞掉

**现象**
- tag 触发的 GitHub Actions（macOS job）在 `./script/package.sh --preset "darwin_clang_release" --tag "v1.0.0-..."` 处失败：
  `--preset is required. List all presets: --preset=list`，exit 1；同一个命令在 Windows（Git Bash）和 Linux runner 上正常。
- 更早一次同一处报 `bad interpreter: /usr/bin/bash`（那是 shebang 问题，见提交 `6c86141`），修完之后才暴露成参数解析问题。

**根因**
- `package.sh` 原来用 GNU getopt：`getopt -o s:t: --long preset:,tag:,help -n "$0" -- "$@"`。
- macOS 自带的是 BSD getopt：没有 `--long`，`--` 也不做 GNU 式重排。`--long` 及其后的 `preset:,tag:,help` 被当成位置参数，
  `--preset <值>` 没有进入 `arg_preset`，脚本于是判定“缺少 --preset”。

**修复/规避**
- 把 `main()` 里的 getopt + `eval set --` 换成手写循环 `parse_args()`：支持
  `-s <v>` / `--preset <v>` / `--preset=<v>` / `-t <v>` / `--tag <v>` / `--tag=<v>` / `-h` / `--help`，
  缺值报 `--preset needs a value.`，未知参数报 `Invalid param [..].`。
- 定位手法：`bash -x script/package.sh ...` 看 `arg_preset` 是否为空；或直接 `getopt --long a:,b: -- --a 1` 在目标平台试一下。
- 同类隐患：`script/cmake_tools.sh` 仍用 GNU getopt（还带可选参数 `::`），BSD getopt 完全不支持；当前只保证在 Linux/Windows(Git Bash) 用。

**验证方式**
- Windows/Git Bash 实测：`--help`、`-h`、`--preset=list`、`-s`（缺值 exit 1）、`--bogus`（exit 1）、
  `--preset X --tag Y`、`--preset=X --tag=Y`、`-s X -t Y`、不带 `--tag`（默认 `v1.0.0`）全部符合预期；
  `bash -n script/package.sh` 通过。macOS 侧由 CI 的 `darwin_clang_release` job 复验。

**适用范围**
- 所有在 macOS（或 BSD 用户态）上执行的 `script/package.sh`；Windows/Linux 行为不变。
- 不覆盖 `cmake_tools.sh`：它仍是 GNU getopt 专用，macOS 本地构建需先装 GNU getopt 或改用 `cmake --preset`。

## 2026-11-28 顶层漏 include `configure_summary.cmake`：configure 成功但没有 `third_party_build.conf`

**现象**
- `cmake --preset msvc_x64_release` 返回 0、输出只有编译器探测与 `-- Configuring done`，
  没有 `===== ThirdPartyBuild configure =====` 摘要；`out/build/<preset>/third_party_build.conf` 不存在。
- 表面无害，实际 `script/cmake_tools.sh` 的 `init_cmake_env()` 要 source 这个文件，
  后续 `--build/--install` 会因文件缺失而失败；CI 也拿不到 `ThirdPartyBuild_version` 等值。

**根因**
- 该 include 在多次改写 `CMakeLists.txt`（对齐 origin → 删 utils → 补 external_project 循环 → 加版本号）时被漏掉。
  CMake 不会因为“少 include 一个只打印/生成文件的脚本”而报错，所以 configure 永远“成功”。

**修复/规避**
- 在 `CMakeLists.txt` 的顶层块（`install(FILES ... ThirdPartyBuildConfig.cmake)` 之后、`foreach` 引入三方仓之前）加回：
  ```cmake
  if (THIRD_PARTY_BUILD_TOP_LEVEL)
      include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/configure/configure_summary.cmake)
  endif()
  ```
- 改 `CMakeLists.txt` 后，用“配置日志里有没有 `===== ThirdPartyBuild configure =====`”和
  “`out/build/<preset>/third_party_build.conf` 是否存在”两条件做最小自检（比只看 exit code 可靠）。

**验证方式**
- `cmake --preset msvc_x64_release`：日志出现 `-- THIRD_PARTY_BUILD_VERSION: 1.0.0`，
  `grep ThirdPartyBuild_version out/build/msvc_x64_release/third_party_build.conf` → `ThirdPartyBuild_version="1.0.0"`；
  `cmake --build out/build/msvc_x64_release --target help` 里能看到 `cjson`/`googletest` 的 ExternalProject 目标。

**适用范围**
- ThirdPartyBuild 的顶层 `CMakeLists.txt`（作为顶层工程构建时）；被 `add_subdirectory` 嵌入时不生成该文件属预期。

## 2026-11-28 ThirdPartyBuild 的 CMake 结构对齐 origin（重命名 + 组件裁剪）

**现象**
- `CMakeLists.txt` / `cmake/` 停留在旧 origin（LeetCode 时期）的结构：`toolchain_files/`、
  `get_cmake_preset.cmake`、`cmake_configure_info.cmake` + `cmake_configure.conf`，
  并且还带 `mockcpp`、`leetcode_test`、`--problem` 等已废弃内容。
- 一次半成品改动把 origin 的 `build_config.conf` 机制搬了过来，但漏建
  `build_config.conf.in`，脚本又还在 source `cmake_configure.conf`，配置阶段直接不可用。

**根因**
- ThirdPartyBuild 只在需要刷新三方库时才动，长期落后于 origin 的目录约定；两边机制同名不同物
  （`cmake_configure.conf` vs `build_config.conf`）后，一次只搬一半就会断。

**修复/规避**
- 目录与文件名按 origin 改名：`cmake/toolchain_files/` → `cmake/toolchains/`；
  `cmake/get_cmake_preset.cmake` → `cmake/preset_info.cmake`；
  `cmake/cmake_configure_info.cmake` → `cmake/configure/configure_summary.cmake`；
  `cmake/cmake_configure.conf.in` → `cmake/configure/build_config.conf.in`（生成
  `out/build/<preset>/third_party_build.conf`）。
- 删除 `mockcpp`（`cmake/external_project/mockcpp.cmake`、`cmake/config/mockcpp.cmake`）：
  origin 的源码与 `third_party/` 中都不再引用它。
- `googletest` 加 `-DBUILD_GMOCK=OFF`、tag 固定 `v1.18.0`，与 origin `cmake/fetch_gtest.cmake` 一致。
- `CMakePresets.json` 补齐 `win_clang_cl_debug/release`，18 个预设与 origin 的 `third_party/<preset>` 目录一一对应。
- 顶层不再设置全局 warning/优化 flags（见下一条），三方仓选项一律走各自的 `CMAKE_ARGS`。

**验证方式**
- `cmake --list-presets`（JSON 与预设继承关系合法）、`bash -n script/cmake_tools.sh`；
  `grep` 确认无 `toolchain_files`、`cmake_configure.conf`、`mockcpp` 残留。
- 在 Git Bash 下实跑 `./script/cmake_tools.sh --configure --preset win_mingw_debug` 通过
  （生成 `out/build/win_mingw_debug/third_party_build.conf`）；未执行真实构建（未下载/编译三方库）。

**适用范围**
- `E:\code\third_lib`（Windows/Linux/Darwin，CMake ≥ 3.14）。
- 不适用于 origin 本体；origin 用 `FetchContent`，不存在这里的 `ExternalProject` 路径变量。

**关联**
- 对齐说明与版本表见 `README.md`「与 origin 的对应关系」「第三方库版本」两节。

## 2026-11-28 ExternalProject 子构建不继承父工程的编译 flags

**现象**
- 旧 `CMakeLists.txt` 里写了 `-Wall -Wextra -Wconversion -pedantic`、`-g3 -O0`、`-O3`、
  `/MDd`，以及 `if (Clang AND WIN32) add_compile_options(--target=x86_64-pc-windows-msvc)`，
  但这些设置对产出的三方库**实际没有任何作用**。

**根因**
- ThirdPartyBuild 顶层工程没有任何 `add_library`/`add_executable`，所有编译都发生在
  `ExternalProject_Add` 拉起的**独立 CMake 子构建**里；子构建只接收 `CMAKE_ARGS` 和
  `CMAKE_TOOLCHAIN_FILE`，父进程的 `add_compile_options` / `CMAKE_*_FLAGS` 不会传过去。
  真正决定 `--target` 的是 `cmake/toolchains/*.cmake`。

**修复/规避**
- 顶层删掉这些"看起来生效、实际空转"的 flags；要影响某个三方仓就在
  `cmake/external_project/<repo>.cmake` 的 `CMAKE_ARGS` 里显式传参（例如 cJSON 的
  `-DENABLE_CUSTOM_COMPILER_FLAGS=OFF`）。

**适用范围**
- 所有用 `ExternalProject_Add` 聚合第三方库的工程；不适用于 `FetchContent`/`add_subdirectory`
  （后者与父工程共享编译设置，flags 会继承）。

## 2026-11-28 `--clean` 不带 `--preset` 时不要按空串拼路径

**现象**
- 旧脚本 `clean_env()` 用的是 `arg_preset`（用户原始输入）而不是解析后的 `cmake_preset`；
  直接执行 `./cmake_tools.sh --clean` 时 `arg_preset` 为空，`rm_dir "${BUILDCACHE_ROOT_DIR}/"`
  会把整个 `out/build/` 删掉。

**根因**
- `rm_dir` 对 `"out/build/"` 这种"目录前缀"是合法路径，`rm -rf` 不会报错。

**修复/规避**
- 删除/清理操作一律使用 `init_cmake_preset()` 解析后的 `cmake_preset`；新增类 `--clean` 的
  破坏性命令时，先确认目标路径非空且比根目录深。

**适用范围**
- `script/cmake_tools.sh` 及同类"按预设清理"的脚本。

## 2026-11-28 ExternalProject 本地源码分支必须写 `DOWNLOAD_COMMAND ""`

**现象**
- `cmake --preset win_mingw_debug` 报错退出，栈指向
  `cmake/external_project/cjson.cmake:21 (ExternalProject_Add)`，提示需要 HG_REPOSITORY /
  CVS_REPOSITORY 等下载方式之一。首次纯 configure 成功，再 configure 就失败。

**根因**
- `cjson.cmake` 用 `if (EXISTS ${CJSON_SRC_DIR})` 判断"本地源码"分支，分支里只有
  `SOURCE_DIR`、没有下载命令；而 CMake configure 阶段会**创建** `${EXTERNAL_CODE_DIR}/cjson`
  空目录，于是第二次 configure 走进本地分支，ExternalProject 找不到下载方式直接报错。
- 本地源码分支也缺少 `DOWNLOAD_COMMAND ""`（ExternalProject 要求显式声明"不下载"）。

**修复/规避**
- 判据改成源码文件存在：`if (EXISTS ${X_SRC_DIR}/CMakeLists.txt)`；
  cjson/googletest/utils 三个文件的本地分支都补 `DOWNLOAD_COMMAND ""`。

**验证方式**
- 删除 `code/` 后在 Git Bash 跑 `./script/cmake_tools.sh --configure --preset win_mingw_debug`，
  连续 configure 均 `CMake configuration success`。

**适用范围**
- 本工程 `cmake/external_project/*.cmake`；`FetchContent` 场景无此问题。

**关联**
- `cmake/external_project/{cjson,googletest,utils}.cmake`。

## 2026-11-28 shell 脚本 CRLF 会让 Git Bash source 直接失败

**现象**
- 在 Git Bash 里执行 `script/cmake_tools.sh` 报
  `/mnt/e/code/third_lib/script/common_func.sh: line 2: $'\r': command not found`，
  随后 `line 3: syntax error near unexpected token '$'{\r''`。

**根因**
- 本机 `core.autocrlf=true`，checkout 时把仓库里本为 LF 的脚本转成 CRLF；
  bash 把 `\r` 当作命令的一部分（`.editorconfig` 要求 `end_of_line = lf`）。

**修复/规避**
- 三个脚本转回 LF（UTF-8 无 BOM），并新增 `.gitattributes`：`* text=auto eol=lf`，
  让 checkout 不再按 `core.autocrlf` 转 CRLF。
- 新增/修改 `.sh` 后检查换行符：`file script/*.sh` 或统计 CRLF 数量。

**验证方式**
- `bash -n` 无报错且 `./script/cmake_tools.sh --list`、`--configure` 正常执行。

**适用范围**
- 所有 Windows 上 checkout、又在 Git Bash/MSYS 下执行的 shell 脚本。

**关联**
- `script/{common_func,load_msvc_env,refresh_config_file}.sh`、`.gitattributes`、`.editorconfig`。

## 2026-11-28 PATH 里的 `bash` 可能是 WSL，验证脚本要用 Git Bash

**现象**
- `bash script/cmake_tools.sh --configure --preset win_mingw_debug` 报
  `Preset: win_mingw_debug error!`；`bash -x` 显示 `uname -s` 得到 `Linux`，
  于是走了 Linux 预设表。

**根因**
- `Get-Command bash` 指向 `C:\windows\system32\bash.exe`（WSL），路径形如 `/mnt/e/...`，
  不是 Git Bash 的 `MINGW64_NT-*` + `/e/...`。

**修复/规避**
- 脚本的 OS 判定改为 `case "${os}" in MINGW* | MSYS* | CYGWIN*) os="Windows"`（与 origin 一致）；
  本机验证一律用 `D:/ProgramFiles/Git/bin/bash.exe`。

**验证方式**
- Git Bash 下 `--preset=list` 输出 12 个 Windows 预设，`--configure` 成功。

**适用范围**
- 本机（同时装了 WSL 与 Git Bash）；不影响纯 Linux 机器。

**关联**
- `script/cmake_tools.sh` 的 `init_cmake_preset()`。

## 2026-11-28 `--clean` 默认值不要删入库的交付目录

**现象**
- 执行 `./script/cmake_tools.sh --clean --preset win_mingw_debug` 后
  `release/win_mingw_debug/`（已提交进仓库的交付产物）被整目录删除，只能
  `git checkout HEAD -- release/win_mingw_debug` 找回。

**根因**
- 旧语义照搬 origin：`INSTALL_ROOT_DIR=release`、`--clean` 默认类型 `all` 会同时删
  build 与 install。origin 的 install 目录是 `out/install`（不入库），ThirdPartyBuild 的却是
  `release/<preset>`（入库、origin 的 `third_party/<preset>` 拷贝自它）。

**修复/规避**
- 默认清理类型改为 `build`；`install` / `all` 保留但会先打 warning，
  `--clean=list` 同步说明；README 快速开始补上三种用法。

**验证方式**
- `--clean --preset win_mingw_debug` 后 `release/win_mingw_debug` 仍存在；
  `--clean=install` 才删除。

**适用范围**
- `script/cmake_tools.sh`；凡是"构建产物目录 = 入库交付目录"的工程都要注意这一点。

**关联**
- `script/cmake_tools.sh` 的 `clean_env()`、`arg_clean_type` 默认值。

## 2026-11-28 MSVC 环境不要写死 VS 安装路径，用 `vswhere` 探测

**现象**
- `script/load_msvc_env.sh` 写死 `VS_PATH=/D/Program Files/Microsoft Visual Studio/2022/Professional`、
  `MSVC_VERSION=14.44.35207`、`WIN_KITS_10=/D/Windows Kits/10`。本机 VS 实际装在
  `/d/ProgramFiles/Microsoft Visual Studio/18/Community`（MSVC 14.52.37025），旧路径已不存在；
  换到 GitHub `windows-latest` 上同样必然失败。

**根因**
- 写死路径 + 版本号只能对上一台机器；VS 升级（2022 → 18）、装到 D 盘、Community/Professional 差异都会让它失效。
- 附带问题：`INCLUDE/LIB/LIBPATH` 是给 `cl.exe`（Windows 程序）读的，必须用 Windows 形式
  `D:\...;D:\...`；用 MSYS 冒号拼接会把 `/d/...` 这种路径喂给 MSVC，导致找不到头文件。

**修复/规避**
- 探测顺序：环境变量覆盖（`VS_PATH/MSVC_VERSION/WIN_KITS_10/WINSDK_VERSION`）→
  `vswhere.exe -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath` →
  兜底常见安装位置。
- 版本目录用 `ls -1 | sort -V | tail -1` 取最高（`10.0.9 < 10.0.10`，不能用字典序）。
- `PATH` 用 MSYS 冒号形式（bash 查命令用）；`INCLUDE/LIB/LIBPATH` 用 `cygpath -w` 转 Windows 路径后以 `;` 拼接。
- 非 Windows（`uname -s` 不是 MINGW/MSYS/CYGWIN）直接 `return 0`，不污染 Linux/macOS CI。

**验证方式**
- `source script/load_msvc_env.sh` 打印
  `VS_PATH=/d/ProgramFiles/Microsoft Visual Studio/18/Community MSVC_VERSION=14.52.37025 ...`；
  `cl` 解析到 `.../MSVC/14.52.37025/bin/Hostx64/x64/cl` 且 `cl` 输出版本号；
  `./script/cmake_tools.sh --preset msvc_x64_debug --configure` 成功。

**适用范围**
- Windows 构建入口脚本；Linux/macOS 不适用。`win_clang_msvc_*`/`win_clang_cl_*` 仍需**额外**的 clang（>=22），
  探测 MSVC 环境不能替代 LLVM 安装。

**关联**
- `script/load_msvc_env.sh`、`script/cmake_tools.sh` 的 `init_cmake_configure_param()`、
  `.github/workflows/build-release.yml`。

## 2026-11-28 打包脚本用 `cmake -E tar`，别依赖 `zip`/`7z` 是否存在

**现象**
- 要给 Release 产出压缩包时，Windows 的 Git Bash 不一定有 `zip`（`7z` 也常常没装），
  `zip -r` 直接 `command not found`。

**根因**
- 压缩工具的可用性取决于各人机器；但 CMake 是本工程的硬依赖，所有机器都一定有。

**修复/规避**
- `script/package.sh` 用 `cmake -E tar cf <file> --format=zip -- <entries>`（Windows）与
  `cmake -E tar czf <file> -- <entries>`（Linux/macOS）；归档条目从 `release/<preset>/` 逐项列出，
  不用 `.`，避免解压后多一层 `./`。
- 校验和优先 `sha256sum` → `shasum -a 256` → `cmake -E sha256sum`（不假设某个工具存在）。
- 归档只放非隐藏文件；生成前 `rm -f` 旧包（`rm_dir` 只删目录，删文件会静默跳过）。
- 另一个踩坑：`getopt` 里把 `--preset` 写成可选参数 `preset::` 时，`--preset foo`（空格分隔）
  解析不到值，只能 `--preset=foo`；**必选项要用 `preset:`**，脚本里再自己校验空值。

**验证方式**
- `./script/package.sh --preset win_mingw_debug --tag v0.0.0-test` 生成
  `out/pkg/ThirdPartyBuild-win_mingw_debug-v0.0.0-test.zip`（约 5.8M）+ `.sha256`；
  `cmake -E tar tf` 列出顶层为 `cjson/ cmake/ googletest/ utils/`。

**适用范围**
- 所有平台；Windows 上用 zip，Linux/macOS 用 tar.gz。归档内容约定是 `release/<preset>` 的原样内容。

**关联**
- `script/package.sh`、`.github/workflows/build-release.yml`。

## 2026-11-28 CI 直接用 CMakePresets，但 MSVC 预设必须先准备 `cl.exe` 环境

**现象**
- 一开始 CI 走 `./script/cmake_tools.sh --preset <p> --configure --build --install`；改成
  `cmake --preset <p>` + `cmake --build --preset <p>_build` 后，`msvc_*` 预设直接失败：
  ```
  cl.exe is not a full path and was not found in the PATH.
  ```

**根因**
- `Ninja` 生成器不会自己加载 vcvars；`cmake --preset` 只读 `CMakePresets.json`，不会帮你找 VS。
  CMake 的 compiler 探测只是把 `CMAKE_C_COMPILER=cl.exe` 交给 PATH 解析，PATH 里没有就是找不到。

**修复/规避**
- 构建入口用 preset（`cmake --preset` / `cmake --build --preset <p>_build`，安装前缀来自
  `installDir=release/<preset>`；`targets` 只列 `all`——见下方 2026-11-28 的修正条目），
  只在 MSVC 预设下多一步 `source script/load_msvc_env.sh`（`msvc_x86_*` 前先 `export ARCHITECTURE=x86`）。
- 注意 `set -u` 与 `load_msvc_env.sh` 冲突：脚本里读 `${VS_PATH}` 等未定义变量会直接退出，
  CI step 用 `set -eo pipefail`，不要加 `-u`。

**验证方式**
- 本机：`source script/load_msvc_env.sh && cmake --preset msvc_x64_debug` 成功，
  `CMakeCache.txt` 里 `CMAKE_INSTALL_PREFIX=E:/code/third_lib/release/msvc_x64_debug`；
  `ARCHITECTURE=x86` 时同样成功；`cmake --list-presets=build` 有 18 个 `<preset>_build`。

**适用范围**
- Windows + Ninja + MSVC 的 CI 与本地命令行；Linux/macOS 不需要这步。使用 `Visual Studio` 生成器
  （`-G "Visual Studio 17 2022"`）时 CMake 会自己处理，不存在这个问题。

**关联**
- `.github/workflows/build-release.yml` 的 "Configure / build / install by preset" 步骤、
  `script/load_msvc_env.sh`、`CMakePresets.json`。

## 2026-11-28 消费端 `ThirdPartyBuildConfig.cmake`：库文件后缀由**消费方编译器**决定

**现象**
- 用 MSVC 的消费方工程指向 MinGW 构建的包目录（`release/win_mingw_release`）时，
  `third_lib_add_packages()` 报
  `ThirdPartyBuild: cjson 库里没有可链接的库文件（.../win_mingw_release/cjson/lib）`，
  但该目录里确实有 `libcjson.dll.a`。

**根因**
- 脚本用 `find_library()` 找库，`CMAKE_FIND_LIBRARY_SUFFIXES` 来自**当前消费方工程**的编译器：
  MSVC 只找 `.lib`（`cjson.lib` / `libcjson.lib`），MinGW 才找 `.dll.a` / `.a`。
  包目录里是 `.dll.a`，所以 `.lib` 模式必然找不到——不是路径错，而是预设与工具链不匹配。

**修复/规避**
- 报错信息补上「库文件命名与编译器相关（MSVC 用 .lib，MinGW 用 .dll.a/.a），
  请确认 THIRD_PARTY_BUILD_PRESET=<preset> 与当前编译器/生成器匹配」，避免被误读成路径问题。
- 约定：`THIRD_PARTY_BUILD_PRESET`（或包目录名）必须与消费方的编译器/生成器一致；
  `CMakePresets.json` 的预设名已经把这个关系编码在名字里。

**验证方式**
- MSVC 消费方 + `release/msvc_x64_release`：configure / build / 运行全部通过
  （`[2/2] Linking CXX executable app.exe`，`app.exe` 输出 `ok 1`）。
- 同一消费方误指 `win_mingw_release` 时得到上面那条明确报错。

**适用范围**
- 所有「一份包目录给多个工具链用」的场景；MSVC ↔ MinGW ↔ clang-cl 的库文件后缀不同。
  同一平台上同名预设（如 `msvc_x64_release`）内部一致，不会触发这个问题。

**关联**
- `cmake/config/ThirdPartyBuildConfig.cmake` 的 `_third_lib_add_imported_library()` / `_third_lib_add_cjson()`；
  `README.md`「消费方一键接入」章节。

## 2026-11-28 `include()` 只能从真实存在的路径解析：多预设"自动下钻"的前提

**现象**
- 消费方写 `include("${THIRD_PARTY_BUILD_ROOT}/cmake/ThirdPartyBuildConfig.cmake")` 且 `THIRD_PARTY_BUILD_ROOT=release`（多预设父目录）时，
  CMake 直接报 `include could not find requested file: .../release/cmake/ThirdPartyBuildConfig.cmake`，
  脚本里的「按 `CMAKE_PRESET` 下钻」逻辑根本没机会执行。

**根因**
- `include(<file>)` 在解析前就要打开文件；父目录下没有 `cmake/ThirdPartyBuildConfig.cmake` 就到此为止，
  脚本内容不参与任何决策。下钻只能发生在「脚本已经被 include 进来」之后。

**修复/规避**
- 单预设用法（推荐、零配置）：把根目录指向**预设目录**——解压后的压缩包顶层、
  `third_party/<preset>`、`release/<preset>` 都是这种目录，顶层就有 `cmake/ThirdPartyBuildConfig.cmake`。
- 多预设用法：把 `ThirdPartyBuildConfig.cmake` 放到多预设父目录的 `cmake/` 下（例如 `<root>/cmake/ThirdPartyBuildConfig.cmake`），
  再 `include("${THIRD_PARTY_BUILD_ROOT}/cmake/ThirdPartyBuildConfig.cmake")`；脚本看到 `<root>/<preset>/cmake` 存在时会自动下钻。
  （注：下钻的判据后来改成按消费方编译器/构建类型推断，不再要求 `CMAKE_PRESET`，见下一节。）
- 根目录解析顺序固定为 `THIRD_PARTY_BUILD_ROOT` → `CMAKE_THIRD_PARTY_PATH` → 脚本自身位置的上一级，
  并且父目录名匹配 `_debug$|_release$` 时反推 `CMAKE_PRESET`。

**验证方式**
- 解压 `ThirdPartyBuild-win_mingw_debug-v0.0.0-test.zip` 到临时目录，`-DTHIRD_PARTY_BUILD_ROOT=<解压目录>`
  configure 后打印 `packages=cjson;googletest;utils`，`third_lib::cjson` / `third_lib::utils` / `GTest::gtest` 均存在。
- `-DTHIRD_PARTY_BUILD_ROOT=release -DCMAKE_PRESET=msvc_x64_release`（脚本从 `release/msvc_x64_release/cmake/` 加载）
  触发下钻并打印 `按 CMAKE_PRESET=msvc_x64_release 选择包目录`。

**适用范围**
- 所有用 `include()` 引入本脚本的消费方；对 `find_package()` 型用法不适用。

**关联**
- `cmake/config/ThirdPartyBuildConfig.cmake` 第 32-64 行的根目录解析；
  `script/package.sh`（压缩包顶层即预设目录内容）、`script/refresh_config_file.sh`。

## 2026-11-28 入库的 `release/<preset>/cmake/` 要用"镜像"同步，不是"只覆盖"

**现象**
- 新增 `cmake/config/ThirdPartyBuildConfig.cmake` 后，16 个 `release/<preset>/cmake/` 里都没有它；
  删除 `mockcpp` 后，这些目录里的 `mockcpp.cmake`（以及 `release/<preset>/mockcpp/` 二进制产物）仍留着，
  打包时会被一起带进发布包，消费方可能链到已废弃的 mockcpp。

**根因**
- 交付产物的 `cmake/` 片段是"安装时生成"的副本，源码里改了 `cmake/config/` 不会自动回流；
  旧脚本只做"从 `cmake/config` 拷过去"，不删除对端多余文件，天然会积累孤儿文件。

**修复/规避**
- `script/refresh_config_file.sh` 改成镜像语义：以 `cmake/config/*.cmake` 为准覆盖/新建，
  并删除目标目录里不在源清单中的 `*.cmake`（打印 `Remove stale [...]`）。
- 删除 `release/*/mockcpp/` 目录；`release/<preset>/cmake/` 现在固定为
  `cjson.cmake`、`googletest.cmake`、`ThirdPartyBuildConfig.cmake`、`utils.cmake` 四个文件。
- 用 `done < <(find ...)` 而不是 `find ... | while ...`：管道会把循环放进子 shell，
  里面 `return 1`/`exit 1` 不会让脚本失败。

**验证方式**
- 执行 `./script/refresh_config_file.sh` 后逐个目录检查：16 个目录均为 4 个文件，
  且 `ls -d release/*/mockcpp` 无结果。
- 重新打包 `win_mingw_debug`：`cmake -E tar tf` 顶层为 `cmake/ cjson/ googletest/ utils/`，
  `cmake/` 下含 `ThirdPartyBuildConfig.cmake`，共 93 个条目。

**适用范围**
- 只要 `release/<preset>` 继续入库，每次改 `cmake/config/` 后都要跑一次本脚本。
  新增预设时无需额外操作（`find` 自动覆盖 `release/*/cmake`）。

**关联**
- `script/refresh_config_file.sh`、`cmake/config/ThirdPartyBuildConfig.cmake`、
  `CMakeLists.txt` 里的 `install(FILES .../ThirdPartyBuildConfig.cmake DESTINATION ${EXTERNAL_CONFIG_INSTALL_DIR})`。

## 2026-11-28 `cmake -E tar` 只能归档当前目录下的真实路径

**现象**
- 想给发布包加一份仓库里的说明文档（`docs/usage.md`，进包后叫 `USAGE.md`），
  但 `cmake -E tar cf` 的条目必须是「当前工作目录下存在的路径」，
  直接写 `../docs/usage.md` 或仓库绝对路径会打不进包（或把相对路径 `/../..` 写进归档）。

**根因**
- `cmake -E tar` 是 libarchive 的薄封装：只按给定路径归档，不做拷贝；
  归档内路径名就是命令行里给的名字，跨目录引用会得到奇怪的前缀。

**修复/规避**
- `script/package.sh` 先在 `out/pkg/.stage/<package_name>/` 里做一份完整 staging：
  `cp -a release/<preset>/. <stage>/` + `cp docs/usage.md <stage>/USAGE.md`，
  再 `cd <stage> && cmake -E tar cf ... -- <条目>`；成功/失败都 `rm -rf <stage>`。
- 这样归档条目天然是相对路径（`cjson/`、`cmake/`、`USAGE.md`…），解压即得到预设根目录。
- 代价是多一次约 2–6MB 的本地拷贝，换来「仓库文档不进 `release/` 却随包发布」。

**验证方式**
- `./script/package.sh --preset win_mingw_debug --tag v0.0.0-doc` →
  `cmake -E tar tf` 顶层为 `USAGE.md cjson/ cmake/ googletest/ utils/`，共 94 条（比原来多 1 条），
  `out/pkg/` 下无 `.stage` 残留。

**适用范围**
- 所有用 `cmake -E tar` 打包、又需要附带仓库内文档/许可证文件的脚本；
  Linux tar/zip 命令本身支持 `-C`/`--add-file`，不受此限。

**关联**
- `script/package.sh` 的 `package_preset_dir()`；`docs/usage.md`。

## 2026-11-28 消费方不该被要求提供 `CMAKE_PRESET`：预设交给脚本自己推断

**现象**
- 第一版 `ThirdPartyBuildConfig.cmake` 要求消费方写
  `set(THIRD_PARTY_BUILD_ROOT "${PROJECT_SOURCE_DIR}/third_party/${CMAKE_PRESET}")`，
  或依赖消费方已定义 `CMAKE_PRESET` 才能从多预设父目录下钻。
- 用户反馈：要这个脚本的目的恰恰是**消除**消费方的 `CMAKE_PRESET`，"并不是每一个项目都有这个变量"。

**根因**
- `CMAKE_PRESET` 是本仓/origin 自己 `preset_info.cmake` 约定的变量，不是 CMake 内建变量；
  让通用接入脚本依赖它，等于把本仓的私有约定强加给所有消费方。
- 正确的信息来源是消费方本来就有的东西：`CMAKE_CXX_COMPILER_ID`、`MSVC`、
  `CMAKE_CXX_SIMULATE_ID`、`CMAKE_SIZEOF_VOID_P`、`CMAKE_BUILD_TYPE`。

**修复/规避**
- `cmake/config/ThirdPartyBuildConfig.cmake` 新增 `_ThirdPartyBuild_preset_family()`（MSVC→`msvc_x86/x64`、
  clang-cl→`win_clang_cl`、Clang+MSVC ABI→`win_clang_msvc`、Clang+MinGW ABI→`win_clang_mingw`、
  MinGW→`win_mingw`、macOS→`darwin_clang`、Linux Clang→`linux_clang`、其余→`linux_gnu`）
  和 `_ThirdPartyBuild_preset_kind()`（`CMAKE_BUILD_TYPE` 含 `debug` → `_debug`，否则 `_release`）。
- 多预设父目录的选择顺序：`THIRD_PARTY_BUILD_PRESET` 显式 → `族+类型` 精确命中 → 同族同类型 →
  同族任意 → 同类型任意 → 唯一候选 → `FATAL_ERROR`
  （错误信息里列出可用预设并提示用 `THIRD_PARTY_BUILD_PRESET`）。
- **不读消费方的 `CMAKE_PRESET`**（2026-11-28 修正）：origin 每套预设都会定义 `CMAKE_PRESET`，
  早先版本优先沿用它，导致推断逻辑实际从不执行、日志还写成"沿用消费方 CMAKE_PRESET"，
  看起来像消费方必须提供该变量；更糟的是 `-DCMAKE_PRESET=xxx_release` 配 `Debug` 时会
  直接挑中 release 包，绕过下面的 MSVC ABI 护栏。现在只按编译器/构建类型推断，钉死预设用 `THIRD_PARTY_BUILD_PRESET`。
- 多预设入口固定为 `<root>/cmake/ThirdPartyBuildConfig.cmake`（`include()` 要求文件真实存在），
  `script/refresh_config_file.sh` 额外生成 `release/cmake/ThirdPartyBuildConfig.cmake`。
- `refresh_config_file.sh` 里遍历预设目录的 `find` 必须是 `-mindepth 2 -maxdepth 2`：
  用 `-mindepth 1` 会把新生成的 `release/cmake/` 也当成预设的 `cmake/` 目录，
  往里塞 `cjson.cmake`/`googletest.cmake`/`utils.cmake` 这些指向 `<root>/cjson` 的错误片段。

**验证方式**
- `-DTHIRD_PARTY_BUILD_ROOT=E:/code/third_lib/release` + `CMAKE_BUILD_TYPE=Release`（MSVC）→
  `-- ThirdPartyBuild: <root>/msvc_x64_release`；改 `Debug` → `<root>/msvc_x64_debug`；
  `-DTHIRD_PARTY_BUILD_PRESET=msvc_x64_debug` → `<root>/msvc_x64_debug`。
- 单预设目录 `-DTHIRD_PARTY_BUILD_ROOT=<preset>` 仍直接使用，不打印选择行。
- 解压 `ThirdPartyBuild-msvc_x64_release-*.zip` 后当根目录：configure/build 通过，`app.exe` 输出
  `ok {"v":1}`（dll 需在 `PATH` 或可执行目录）。
- 写测试时注意：消费方 `CMakeLists.txt` 里若无条件 `set(THIRD_PARTY_BUILD_ROOT ...)`，
  会遮蔽命令行 `-DTHIRD_PARTY_BUILD_ROOT`（普通变量优先于 cache），测试应写
  `if (NOT THIRD_PARTY_BUILD_ROOT) set(...) endif()`。
- 2026-11-28 修正后的验证（`cmake -P` 脚本模式，不依赖真实编译器）：
  `MSVC=1 + CMAKE_BUILD_TYPE=Debug + CMAKE_PRESET=msvc_x64_release` → `-- ThirdPartyBuild: .../msvc_x64_debug`
  （护栏生效）；`MSVC=0 + GNU + Debug + CMAKE_PRESET=win_mingw_debug` → `-- ThirdPartyBuild: .../win_mingw_release`
  （退让，日志只给路径、不再解释原因）。origin 实配 `msvc_x64_debug` 也稳定输出该路径行。

**适用范围**
- 所有 `include()` 本接入脚本的消费方；`THIRD_PARTY_BUILD_PRESET` 可覆盖推断。
  脚本只挑同名预设、不切换编译器：MSVC 工程指向 `win_mingw_*` 仍会因 `.lib` / `.dll.a` 命名差异失败。

**关联**
- `cmake/config/ThirdPartyBuildConfig.cmake`（预设推断段落）、`script/refresh_config_file.sh`、
  `docs/usage.md` 第 4 节、`README.md`「消费方一键接入」。

## 2026-11-28 删 utils / 删 googletest.cmake 片段：先看三方库自带的 CMake 包配置能不能重定位

**现象**
- 需求：删掉 `utils`，并质疑 `cjson.cmake` / `googletest.cmake` 这两个自研片段是否还必要
  （既然两者都能 `find_package`）。
- 实测 GTest 生效：`list(APPEND CMAKE_PREFIX_PATH <prefix>/googletest)` + `find_package(GTest CONFIG)`
  → `GTest_FOUND=1`，`GTest::gtest LOCATION=E:/code/third_lib/release/msvc_x64_release/googletest/lib/gtest.lib`，
  消费方构建/运行通过。
- 实测 cJSON 失效：`find_package(cJSON CONFIG QUIET)` 直接报

  ```
  CMake Error at .../cjson/lib/cmake/cJSON/cjson.cmake:77 (message):
    The imported target "cjson" references the file
    "E:/Program/ThirdPartyBuild/release/msvc_x64_release/cjson/lib/cjson.lib"
    but this file does not exist.
  ```

**根因**
- GTest 的 `GTestTargets.cmake` 用 `get_filename_component(_IMPORT_PREFIX "${CMAKE_CURRENT_LIST_FILE}" PATH)`
  三级回推前缀，是**可重定位**的导出；cJSON（1.7.15 与升级后的 1.7.19 都一样）的 `cjson.cmake`
  把构建机绝对路径写死
  （每个预设 7 处 `E:/Program/ThirdPartyBuild/...`），一旦目录被拷到别处（origin 的 `third_party/<preset>`）就断。
- 判断标准不是"这个库有没有 `*Config.cmake`"，而是"它的导出是否用 `_IMPORT_PREFIX` 相对定位"。

**修复/规避**
- 删除 `cmake/config/googletest.cmake`，`cmake/external_project/googletest.cmake` 不再
  `install(... RENAME googletest.cmake)`；消费方统一走 `find_package(GTest CONFIG)`（接入脚本已封装）。
- 保留 `cmake/config/cjson.cmake`：它只设 `CJSON_PATH`/`CJSON_INC_PATH`/`CJSON_LIB_PATH`
  并由 `ThirdPartyBuildConfig.cmake` 用 `find_library` 建 imported target，天然可重定位。
- 彻底删除 utils：`cmake/external_project/utils.cmake`、`cmake/config/utils.cmake`、
  `THIRD_PARTY_BUILD_EXTERNAL_PROJECTS`、`third_lib::utils*` target、`UTILS_*` 变量、`release/*/utils`。
  `script/refresh_config_file.sh` 的镜像语义会自动 `Remove stale` 各预设里的旧片段。

**验证方式**
- `refresh_config_file.sh` 后 `release/<preset>/cmake/` 只剩 `cjson.cmake` + `ThirdPartyBuildConfig.cmake`，
  `release/cmake/` 只有 `ThirdPartyBuildConfig.cmake`。
- 消费方工程（`third_lib::cjson` + `GTest::gtest`）在 `-DTHIRD_PARTY_BUILD_ROOT=E:/code/third_lib/release`、
  `CMAKE_BUILD_TYPE=Release` 下配置/构建通过：`packages=cjson;googletest`，
  `demo2.exe` 输出 `ok {"v":1}`（dll 拷到 exe 目录或加 `PATH`），`demo2_test.exe` 1 test PASSED。

**适用范围**
- 本仓所有预设的安装树与打包产物；任何"预编译库搬到别处再 `find_package`"的场景都适用。
  若将来 cJSON 升级到可重定位导出，可以再删掉 `cjson.cmake` 片段。

**关联**
- `cmake/external_project/googletest.cmake`、`cmake/config/ThirdPartyBuildConfig.cmake`、`CMakeLists.txt`、
  `script/refresh_config_file.sh`、`docs/usage.md` 第 1/4 节、`README.md` 版本表。

## 2026-11-28 顶层漏掉 `external_project/*.cmake` 的 include 循环：configure 成功但 build 空转

**现象**
- `cmake --preset msvc_x64_release` 正常打印摘要、`Configuring done`；
- 但 `cmake --build out/build/msvc_x64_release --target cjson` 报
  `ninja: error: unknown target 'cjson', did you mean 'clean'?`，`--target all` 也不编译任何三方仓。

**根因**
- 重写顶层 `CMakeLists.txt` 时保留了 `set(THIRD_PARTY_BUILD_EXTERNAL_PROJECTS cjson googletest)`，
  却漏了真正去 `include()` 这些文件的循环；`THIRD_PARTY_BUILD_EXTERNAL_PROJECTS` 当时只用于打印摘要，
  于是 configure 完全正常、build 阶段一个 ExternalProject 目标都没有。
- 之所以长期没被发现：验证只做到 configure（`cmake --preset ... 2>&1 | grep Configuring done`），
  从未跑过 `--build`；`release/` 里的产物是历史提交，不依赖本仓当前能否构建。

**修复/规避**
- `CMakeLists.txt` 末尾补回：

  ```cmake
  foreach(ThirdPartyBuild_repo IN LISTS THIRD_PARTY_BUILD_EXTERNAL_PROJECTS)
      include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/external_project/${ThirdPartyBuild_repo}.cmake)
  endforeach()
  ```

- 校验手段：`cmake --build <build-dir> --target help | grep -E 'cjson|googletest'`，
  或直接 `--target <repo>` 看是否 unknown。改顶层 CMake 结构后**至少真跑一次 `--build`**。

**验证方式**
- 修复后 `out/upgrade.sh`（`msvc_x64_release` + 临时安装前缀 `out/verify/cjson-1.7.19`）：
  `[8/8] Completed 'cjson'`，安装出 `cjson/{bin/cjson.dll,include/cjson/cJSON.h,lib/cjson.lib}`，
  `CJSON_VERSION_PATCH 19`。

**适用范围**
- 本仓顶层 `CMakeLists.txt`；任何"声明了组件清单但用循环 include 展开"的 CMake 工程都适用。

**关联**
- `CMakeLists.txt` 末尾、`cmake/external_project/cjson.cmake`、`out/upgrade.sh`（一次性验证脚本，已删）。

## 2026-11-28 cJSON 升级版本不能修复导出绝对路径：`install(EXPORT ... DESTINATION 绝对路径)` 的坑

**现象**
- cJSON 自带的 `cjson/lib/cmake/cJSON/cjson.cmake` 把 `_IMPORT_PREFIX` 写成构建机绝对路径，
  拷到 `origin/third_party/<preset>` 或解压到别处后 `find_package(cJSON CONFIG)` 报
  `The imported target "cjson" references the file ".../cjson.lib" but this file does not exist.`。

**根因**
- 上游 `CMakeLists.txt` 写 `install(EXPORT "${CJSON_LIB}" DESTINATION "${CMAKE_INSTALL_FULL_LIBDIR}/cmake/cJSON")`，
  **绝对** DESTINATION 让 CMake 放弃"相对包位置"的生成方式，直接落绝对前缀；
  最小工程对照实测：绝对 DESTINATION → `set(_IMPORT_PREFIX "<构建机绝对路径>")`；
  相对 DESTINATION（`${CMAKE_INSTALL_LIBDIR}/cmake/rel`）→ `get_filename_component(_IMPORT_PREFIX "${CMAKE_CURRENT_LIST_FILE}" PATH)` ×4。
- 已核实 v1.7.19 / master 的 CMakeLists 与 v1.7.15 相同，**升级版本无效**；
  `INCLUDES DESTINATION ${CMAKE_INSTALL_FULL_INCLUDEDIR}` 还会把 `INTERFACE_INCLUDE_DIRECTORIES` 写死。

**修复/规避**
- 保留自研 `cmake/config/cjson.cmake`（只给头/库路径，由 `ThirdPartyBuildConfig.cmake` 用 `find_library` 建 target），
  或改为 `-DENABLE_TARGET_EXPORT=OFF` 后自建包配置；上游改相对 DESTINATION 才是根治（需 `PATCH_COMMAND`）。

**验证方式**
- `grep -n '_IMPORT_PREFIX' <prefix>/cjson/lib/cmake/cJSON/cjson.cmake`：出现绝对盘符即不可重定位。

**适用范围**
- 所有第三方库的"预编译产物搬到别处再 find_package"场景；不限于 cJSON。

**关联**
- `cmake/config/cjson.cmake`、`cmake/external_project/cjson.cmake`（`CJSON_GIT_TAG v1.7.19`）。

## 2026-11-28 `load_msvc_env.sh` 里写 `readonly` 会让同一 shell 二次 source 直接失败

**现象**
- 循环构建多个预设（同一 bash 进程里 `source script/load_msvc_env.sh` 多次）时第二次报
  `script/load_msvc_env.sh: line 111: FRAMEWORK_DIR: readonly variable`，脚本 `set -e` 下立即退出，
  后续预设一个都没建。

**根因**
- 脚本用 `readonly FRAMEWORK_DIR/PATH_ARRAY/INCLUDE_ARRAY/...` 声明变量；`readonly` 变量在
  同一 shell 里第二次赋值就是错误（且换架构时 x64 的 INCLUDE/LIB 会残留在 x86 前面）。

**修复/规避**
- 去掉 `readonly`；PATH 追加前做去重（`case ":${PATH}:" in *":${DIR}:"*) ;; esac`）；
  INCLUDE/LIB/LIBPATH 在重建前先摘掉上一次加进去的那段（`INCLUDE="${INCLUDE#"${MSVC_ENV_INCLUDE}"}"; INCLUDE="${INCLUDE#;}"`），
  这样 `x64` → `x86` 在同一 shell 里连续 source 也正确。
- 反例思路：不要靠"每个预设单独起一个 bash"绕过去，脚本本身应可重入。

**验证方式**
- 同一 shell 连续 `export ARCHITECTURE=x64; source ...; export ARCHITECTURE=x86; source ...`：
  `INCLUDE`/`LIB` 首段变成 x86 路径，`cl` 输出 `Version 19.52.37029 for x86`。

**适用范围**
- `script/load_msvc_env.sh`；凡是"被 source 的环境脚本"都适用：不要用 `readonly`/不可变声明，
  也不要在前面累加的变量上无限追加。

**关联**
- `script/load_msvc_env.sh`、`out/rebuild_cjson.sh`（一次性重建脚本，已删）。

## 2026-11-28 CI 里不要 `source load_msvc_env.sh`：换用 clang-cl 就不需要 vcvars

**现象**
- 第一版 workflow 对 `msvc_*` 预设执行 `export ARCHITECTURE=x64 && source ./script/load_msvc_env.sh`，
  再 `cmake --preset msvc_x64_debug`。本地能跑通，但把一台机器的 VS 探测逻辑塞进了 CI：
  MSYS 路径、`cygpath`、Windows SDK 目录都是本地约定，runner 升级 VS 后要跟着改。
- 对照 `E:\code\origin\.github\workflows\cmake-multi-cmake-presets.yml`：origin 的 CI **完全没有** MSVC
  环境准备，Windows 侧用 `win_clang_cl_*`（clang-cl）+ `win_mingw_*`（MSYS2），也没有 `msvc_*` 预设。

**根因**
- 需要 vcvars 的只有 **cl.exe + Ninja**：`CMAKE_C_COMPILER=cl.exe` 必须是 PATH 里的完整路径，
  而 Ninja 生成器不会像 Visual Studio 生成器那样自动加载 vcvars。
- **clang-cl 不需要**：它走注册表自行定位 MSVC 的 `INCLUDE`/`LIB`/`libpath`（origin CI 能跑就是证据）。
  所以 CI 的编译器选择决定"要不要 vcvars"，而不是 workflow 写得对不对。

**修复/规避**
- CI 矩阵改成 10 个预设：`win_clang_cl_{debug,release}`、`win_mingw_{debug,release}`、
  `linux_gnu_{debug,release}`、`linux_clang_{debug,release}`、`darwin_clang_{debug,release}`；
  删除所有 `source load_msvc_env.sh` 与 `msvc_*` job。
- Windows 上只管"把编译器装上"：
  - clang-cl：`choco upgrade llvm --version=22.1.8 --allow-downgrade -y --no-progress`，
    并断言 `clang-cl --version` 匹配 `clang version 22\.`（runner 自带 LLVM 20，VS 18 的 MSVC STL 14.52 会报 STL1000）；
  - MinGW：`C:\msys64\usr\bin\bash -lc "pacman -S --noconfirm mingw-w64-x86_64-gcc ... mingw-w64-x86_64-make"`，
    再把 `C:\msys64\mingw64\bin` 写入 `$env:GITHUB_PATH`。
    > 注（2026-12-19）：MinGW 已切换为 MSYS2 UCRT64，上述包名与路径仅作历史记录；
    > 最新命令（`mingw-w64-ucrt-x86_64-*`、`C:\msys64\ucrt64\bin`）见本文件顶部 2026-12-19 条目。
- `msvc_*`、`win_clang_msvc_*`、`win_clang_mingw_*` 留在本地构建（后两者的 preset 缓存了本机
  `D:/Programs/LLVM_msvc/bin/clang.exe`），`script/load_msvc_env.sh` 保留为**仅本地**脚本。

**验证方式**
- `bash -n script/*.sh`、YAML 解析；`grep -n 'load_msvc_env' .github/workflows/build-release.yml` 无命中。
- 本地：`source script/load_msvc_env.sh && cmake --preset msvc_x64_debug` 仍通过（本地链路未被破坏）。

**适用范围**
- GitHub Actions 托管 runner 上的 Windows 构建；Linux/macOS 与本机 MSVC 构建不受影响。
  限定 clang ≥ 22 + VS 18（MSVC STL 14.52）；更老的 clang 会触发 STL1000，与 vcvars 无关。

**关联**
- `.github/workflows/build-release.yml`、`CMakePresets.json`（`win_clang_cl_base` 只继承 `windows_base`，
  不依赖 `D:/Programs/LLVM_msvc`）、`script/load_msvc_env.sh`、`README.md`、`docs/usage.md`。
- 参考：`E:\code\origin\.github\workflows\cmake-multi-cmake-presets.yml`；上文「CI 直接用 CMakePresets，
  但 MSVC 预设必须先准备 `cl.exe` 环境」是本地链路的说明，CI 已改走 clang-cl。

## 2026-11-28 预编译三方库是否需要 debug/release 双份，取决于 ABI 是否分叉

**现象**
- 一开始 CI 给 10 个预设都出包（每个族 debug+release 各一份），构建时间是纯 release 的两倍，
  仓库里 `release/` 也堆了 16 个预设目录（debug 目录普遍比 release 大 3~4 倍）。

**根因 / 判据**
- 只有 **MSVC ABI** 的 Debug/Release 产物互不兼容：
  Debug 用 `/MDd` + `_ITERATOR_DEBUG_LEVEL=2`，Release 用 `/MD`，混用链接直接
  `LNK2038: mismatch detected for '_ITERATOR_DEBUG_LEVEL'/'RuntimeLibrary'`。
  属于这一族的是 `msvc_*`、`win_clang_cl_*`、`win_clang_msvc_*`（clang-cl 也走 MSVC STL/CRT）。
- **MinGW / Linux / macOS 不分叉**：CMake 的 `Debug` 只加 `-g`（`Release` 是 `-O3 -DNDEBUG`），
  libstdc++/libc++ 运行时是同一个，静态库/动态库命名也不带后辍差异，Release 包可以直接给
  Debug 消费方链接。
- 例外（需要小心，但不是默认行为）：消费方开 `_GLIBCXX_DEBUG`/`_GLIBCXX_ASSERTIONS`（debug 容器 ABI），
  或 MinGW 静态 CRT 选项不一致（`-static-libstdc++` 一边有一边没有）。

**修复/规避**
- CI 只对 MSVC ABI 族出双份：矩阵 6 项 = `win_clang_cl_{debug,release}` + `win_mingw_release`
  + `linux_gnu_release` + `linux_clang_release` + `darwin_clang_release`。
- `cmake/config/ThirdPartyBuildConfig.cmake` 增加 `_ThirdPartyBuild_preset_msvc_abi()`：
  MSVC ABI 族缺少与构建类型一致的包时 **FATAL_ERROR**（提示先构建该预设，或显式
  `THIRD_PARTY_BUILD_PRESET` 自行承担风险），非 MSVC ABI 族才允许"同族任意"退让；日志只打印选中的
  包目录（`ThirdPartyBuild: <path>`），报错文案全部英文（避免中文在不同代码页的 IDE/CI 日志里乱码）。
- 注意 `set(var "a" "b")` 会生成列表（打印时多一个 `;`），拼提示语要用 `string(CONCAT ...)`。

**验证方式**
- 只有 `win_mingw_release` 的临时根 + gcc + `-DCMAKE_BUILD_TYPE=Debug`：
  `-- ThirdPartyBuild: E:/code/third_lib/release/win_mingw_release`，链接运行成功。
- 只有 `msvc_x64_release` 的临时根 + cl.exe + Debug：按预期 FATAL_ERROR：
  `ThirdPartyBuild: msvc_x64 uses the MSVC ABI, Debug(/MDd) and Release(/MD) packages are not interchangeable…`
- 完整 `release/` + cl.exe：Debug → `ThirdPartyBuild: …/msvc_x64_debug`，Release → `ThirdPartyBuild: …/msvc_x64_release`。

**适用范围**
- 预编译三方库的分发策略（本项目 `release/<preset>` → 消费方 `third_party/<preset>`）。
  macOS/Linux 上若将来开启 sanitizer/debug STL，需重新评估"一份够"的结论。

**关联**
- `.github/workflows/build-release.yml`、`cmake/config/ThirdPartyBuildConfig.cmake`、`README.md`、`docs/usage.md`。

## 2026-11-28 想把 CI 产物回写进 `release/`：必须"单 job 汇总 + rsync --delete + [skip ci]"

**现象**
- 需求：流水线把构建产物直接落回仓库的 `release/<preset>`，让消费方永远拿到最新预编译包
  （"即使是推送的 master 也要回写"）。

**根因 / 判据**
- 难点不在"能不能提交"，而在四点：①6 个矩阵 job 各自 `git push` 同一分支必然互相打架（非快进）；
  ②bot 的提交若再触发 `push` 事件 → 无限循环；③`release/<preset>` 用"覆盖拷贝"会只增不减，
  上游删掉的文件永远留在仓库；④产物提交会把二进制写进历史，仓库体积快速膨胀（当前 `release/` 约 166MB，
  debug 目录是 release 的 3~4 倍）。

**修复/规避**
- 只让一个 **串行 `publish` job** 提交：`needs: build` → `actions/checkout@v4` 且 `ref: master`
  → `download-artifact pattern: ThirdPartyBuild-build-*`（build job 额外上传 `release/<preset>` 目录树，
  不要复用压缩包，否则 `USAGE.md` 会混进去）→ `rsync -a --delete staging/<artifact>/ release/<preset>/`
  → `git add -A release` + `git diff --cached --quiet` 无变化就退出 → 提交
  `ci: refresh release artifacts for <tag> [skip ci]` → `git pull --rebase origin master` 后 push，失败重试。
- 触发面收窄为 **只有 tag**（`if: startsWith(github.ref, 'refs/tags/')`）：历史增长最小，
  `release/` 与 tag 内容严格一致；master push 只做构建验证。若坚持 master 回写，至少保留
  "无变化不提交"这层兜底。
- artifact 不保留可执行位：本项目产物只有 `.lib/.a/.so/.dll/.h`，`.so` 只需读权限，不受影响。
- 删除不再生成的预设产物：非 MSVC ABI 的 `*_debug`（`win_mingw_debug`、`win_clang_mingw_debug`、
  `linux_gnu_debug`、`linux_clang_debug`、`darwin_clang_debug`）全部从 `release/` 移除
  （`git rm -r`，313 个文件 / 约 43MB），预设本身保留在 `CMakePresets.json` 供本地构建。

**验证方式**
- YAML 解析通过；`release/` 删除后 `ls release` 只剩 11 个预设目录 + `cmake/`；
- 消费方 Debug 构建（gcc + 只有 `win_mingw_release`）仍能按 ABI 退让选中 release 包（既有验证覆盖）。

**适用范围**
- 本项目 CI 的产物回写；任何"CI 产出二进制并提交回仓库"的场景都适用。
  若仓库改用 Release 附件/包管理器分发，应停止回写以控制历史体积。

**关联**
- `.github/workflows/build-release.yml`（`publish` job、两处 `upload-artifact`）、`README.md`、
  `docs/usage.md` 第 5 节。


