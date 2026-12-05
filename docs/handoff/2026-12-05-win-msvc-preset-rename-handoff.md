# 交接：ThirdPartyBuild 预设加 `win_` 前缀（msvc_* → win_msvc_*）

日期：2026-12-05
用途：Origin 侧已把 4 个 MSVC preset 统一改名为 `win_msvc_{x64,x86}_{debug,release}`（Origin 提交 `59d2105`）。
Origin CI 按 preset 名下载 ThirdPartyBuild 的 Release 附件：

```
third_party_build-<preset>-<tag>.zip     # Windows
```

`preset` 现在会变成 `win_msvc_x64_debug` 等（Origin `.github/workflows/cmake-multi-cmake-presets.yml:76` 仍 pin `v1.3.0`）。
ThirdPartyBuild 仓库里的预设名、路由脚本、CI 矩阵、脚本与文档必须一起改名并发布新附件，否则 Origin 的 Windows MSVC job 会在下载/解压步骤 404，然后 configure 阶段因 `third_party/win_msvc_*` 为空退化成 FetchContent 或直接失败。

本仓库工作区当前应保持干净；下文所有行号基于 HEAD（`617b0fe`）附近，改之前先 `git status`/`git log` 核对。

---

## 1. 需要改的名字映射

| 旧 | 新 |
| --- | --- |
| `msvc_base`（hidden） | `win_msvc_base` |
| `msvc_x64_debug` | `win_msvc_x64_debug` |
| `msvc_x64_release` | `win_msvc_x64_release` |
| `msvc_x86_debug` | `win_msvc_x86_debug` |
| `msvc_x86_release` | `win_msvc_x86_release` |

派生 preset 名字跟着变：`*_build`。displayName 统一加 `Win ` 前缀（与 Origin 一致），例如 `Win MSVC x64 Debug Configure`。
`win_clang_msvc_*`、`win_clang_cl_*`、`win_clang_mingw_*`、`win_mingw_*`、Linux/macOS 预设**不动**。

---

## 2. 改动清单（逐文件）

### 2.1 `CMakePresets.json`

- `msvc_base`（约 :25）→ `win_msvc_base`；四个 `msvc_*` configure preset（:35/:47/:55/:67）改名，`inherits` 指向新基类。
- buildPresets（约 :273-293）：`msvc_x64_debug_build` 等 4 个名字与 `"configurePreset"` 字段都要改。
- displayName：`MSVC x64 Debug Configure` → `Win MSVC x64 Debug Configure`，buildPreset 同理（`Win MSVC x64 Debug Build`）。
- description 里的 `msvc_x64_*` 文案顺带更新。

### 2.2 `cmake/config/ThirdPartyBuildConfig.cmake`（消费方路由脚本，关键）

- `_third_party_build_preset_family()`：MSVC 分支 `set(_family "msvc_x86")` / `set(_family "msvc_x64")`（约 :89/:91）→ `win_msvc_x86` / `win_msvc_x64`。
- `_third_party_build_preset_msvc_abi()`：`if (family MATCHES "^msvc_")`（约 :135）→ `^win_msvc_`。
- 头部注释里 `MSVC→msvc_x64_*`、`MSVC ABI（msvc_* / ...）`（约 :30/:33）同步。
- 错误信息是拼变量输出的，不用手改；改完后 `msvc` 与 `win_msvc` 不能同时命中，避免 `^win_msvc_` 误吃别的族。
- 改完执行 `./script/refresh_config_file.sh` 刷新 `release/cmake/ThirdPartyBuildConfig.cmake`（Origin 本机 `third_party/` 是 `release/` 的目录联接，会自动看到新脚本）。

### 2.3 `.github/workflows/build-release.yml`

- 矩阵（约 :64-80）：4 个 `preset: msvc_*` → `win_msvc_*`，`compiler: msvc`、`arch` 保持不变。
- 注释（:64、:98-101、:107）里的 `msvc_*` / `msvc_x86_*` 文案更新。
- 其它地方（打包、标注、artifact 名 `third_party_build-package-${preset}`、Release 正文）用 preset 变量自动带新名，无需改；Release 正文“附件说明”里的 `<preset>` 占位符也不用改。

### 2.4 脚本默认值与 preset 数组

- `script/cmake_tools.sh`：帮助文本（约 :72-73）、默认 preset `cmake_preset="msvc_x64_debug"`（:183）、`preset_array`（:184）、`case` 分支 `msvc_x64_debug | msvc_x64_release)`（:214）与 `msvc_x86_debug | msvc_x86_release)`（:219）——`case` 里的 `env_param_file`/toolchain 逻辑不动。
- `script/package.sh`：`preset_array`（:83）。
- `script/update_release.sh`：`preset_array`（:33）。
- `.vscode/tasks.json`：只用了通用 `${input:packagePreset}` 和注释，检查一遍有没有写死 `msvc_*`（当前没有，确认即可）。

### 2.5 文档

- `README.md`：示例命令（:28-37）、`msvc_*` 相关段落（:60 `load_msvc_env.sh` 说明、:93 ABI 分叉、:134/136 CI 矩阵与 debug 包说明、:145-148、:182 表格、:272-277 路由示例），以及 :168 的包名示例 `ThirdPartyBuild-msvc_x64_release-v1.3.0.zip`（这个名字本来就和实际产物 `third_party_build-<preset>-<tag>.zip` 不一致，顺手改成实际格式）。
- `docs/usage.md`：预设表（:53/:511-515）、命令示例（:72-76、:100-111、:131）、路由说明（:289、:298、:305-308、:321、:338）、CI 说明（:444-468、:534-536）、脚本表（:614）。
- `CHANGELOG.md`：新增顶部条目记录改名（破坏性），**历史条目不改**。
- `docs/handoff/2026-11-29-rename-handoff.md`、`docs/lessons.md`：历史记录，**不改**。
- `cmake/preset_info.cmake:20` 的注释提到 `msvc_*`，只是说明"当成 MSVC 会和 msvc_* 安装目录撞车"，改文案即可，逻辑与名字无关。

### 2.6 不要动的

- `third_party` 消费方路径语义、`THIRD_PARTY_BUILD_*` 变量、`ThirdPartyBuildConfig.cmake` 的路由规则（只改族名字符串）。
- `win_clang_*`、`win_mingw_*`、`linux_*`、`darwin_*` 预设与相关 CI 项。

---

## 3. 发布与 Origin 联动（决定成败的一步）

Origin CI 下载地址是写死的：

```yaml
version="1.3.0"
base="https://github.com/LeeYoungCN/third-party-build/releases/download/v${version}"
archive="third_party_build-${preset}-v${version}.${ext}"
```

即 `third_party_build-win_msvc_x64_debug-v1.3.0.zip` 等 4 个附件必须存在，否则 Windows MSVC job 直接失败。

两个可选方案（推荐 A）：

**A. 发新版本（推荐）**
1. 改 `CMakeLists.txt` 版本（例如 `1.3.0` → `1.4.0`，改名属破坏性变更，minor 合理）。
2. 合入改名提交，push master 让 CI 验证构建（master push 只出 artifact，不发 Release）。
3. 打 tag `v1.4.0` 并 push → release job 发布 4 个 `third_party_build-win_msvc_*-v1.4.0.zip`（外加 `.sha256`/`.manifest.json`/`SHA256SUMS.txt`）。
4. 到 Origin 仓库把 `.github/workflows/cmake-multi-cmake-presets.yml:76` 的 `version="1.3.0"` 改成 `1.4.0`，单独提交（例如 `build(ci): 升级 ThirdPartyBuild 到 v1.4.0`）。
5. 两边都推完后，Origin Windows MSVC job 才能绿。

**B. 重发 v1.3.0（快，但改写已发布产物）**
- workflow 在 tag 上重跑时会先删同名 Release 再重建，所以重打（移动）`v1.3.0` tag 可以只换附件、Origin 侧无需改版本号。
- 风险：v1.3.0 已发布给外部使用者，重发会让同一 tag 的附件内容变化、破坏可复现性；只在“必须马上让 Origin CI 变绿、且确认没人依赖旧 v1.3.0”时用。

无论哪个方案：**先确认 Release 页面上 4 个 `win_msvc_*` 附件真实存在**，再动 Origin。

---

## 4. 本地验证（改完必做）

```bash
# 1) 预设与语法
cmake --list-presets=all | grep -E 'win_msvc|msvc_'
python -c "import json;json.load(open('CMakePresets.json',encoding='utf-8'))"
bash -n script/cmake_tools.sh script/package.sh script/update_release.sh
python -c "import yaml;yaml.safe_load(open('.github/workflows/build-release.yml',encoding='utf-8'))"

# 2) 全仓残留检查（应只剩 CHANGELOG / lessons / handoff / 本文件等历史内容）
grep -rn --exclude-dir=.git --exclude-dir=out --exclude-dir=release 'msvc_\(x64\|x86\)' .

# 3) 本机构建 + 安装 + 打包一个 MSVC 预设
export ARCHITECTURE=x64 && source ./script/load_msvc_env.sh
./script/cmake_tools.sh --preset win_msvc_x64_debug --configure --build --install
ls release/win_msvc_x64_debug            # 应有 cjson/ googletest/ sqlite3/
./script/package.sh --preset win_msvc_x64_debug --tag v1.4.0
ls out/pkg                              # third_party_build-win_msvc_x64_debug-v1.4.0.zip
```

`--clean=install` 等旧目录清理：改名后旧的 `release/msvc_*`、`out/build/msvc_*`、`out/external/msvc_*` 不会被自动识别，建议手动删除（可重建），否则本地 `release/` 会同时存在新旧两套目录，路由虽按新名选包，但排查时容易看错。

## 5. 消费方（Origin）联调验证

Origin 本机 `E:\code\origin\third_party` 是指向 `E:\code\third-party-build\release` 的目录联接，`release/` 里重建出 `win_msvc_*` 后 Origin 无需改动即可看到：

```bash
cd /e/code/origin
cmake --preset=win_msvc_x64_debug          # 日志应打印 -- ThirdPartyBuild: .../release/win_msvc_x64_debug
cmake --preset=win_msvc_x64_release        # 应为 .../release/win_msvc_x64_release
# 覆盖测试：THIRD_PARTY_BUILD_PRESET=win_msvc_x64_release + Debug 应被 MSVC ABI 护栏拒绝
```

CI 侧：ThirdPartyBuild push master 后看 4 个 `win_msvc_*` job 绿；打 tag 后核对 Release 附件名，再改 Origin 的版本号。

## 6. 回滚

- 代码回滚：`git revert <rename-commit>`（单提交、纯改名，回滚无损）。
- 已发布附件：若已发 v1.4.0 但有误，删除该 Release/tag 重新发；不要动 v1.3.0。
- Origin 侧只需把 pin 改回 `1.3.0` 即可回到旧组合。

## 7. 提交建议

一个提交完成全仓改名（不夹带其它改动），例如：

```
build(preset): MSVC 预设统一加 win_ 前缀

- CMakePresets.json：msvc_* → win_msvc_*（含基类、buildPreset、displayName）
- ThirdPartyBuildConfig.cmake 路由族名与 MSVC ABI 判断同步
- CI 矩阵、cmake_tools.sh/package.sh/update_release.sh、README/docs 同步
- 配套版本 bump 与 tag 单独提交/操作
```

版本 bump 单独提交：`chore(release): 1.4.0`，tag `v1.4.0`。
