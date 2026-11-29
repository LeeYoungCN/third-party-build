# 交接：仓库目录改名（third_lib → third-party-build）

日期：2026-11-29
用途：本会话的工作目录即将从 `E:\code\third_lib` 改名为 `E:\code\third-party-build`，
会话会断。本文档记录**迁移要做的动作**、**未完成事项**和**恢复工作的入口**。

---

## 1. 现状（迁移前）

| 项 | 值 |
| --- | --- |
| 分支 | `master`，工作区干净 |
| HEAD | `313f5ab docs: 去掉消费方专属描述，README/usage 按通用三方库分发重写` |
| 与远端 | `ahead 1`（`313f5ab` 未推送） |
| 远端地址 | `https://github.com/LeeYoungCN/third-party-build.git`（已改名） |
| tag | `v1.0.0`、`v1.1.0`；**`v1.2.0` 还没打** |
| 工程版本 | `CMakeLists.txt` 的 `THIRD_PARTY_BUILD_VERSION = "1.2.0"` |
| `release/` | 本地 13 个预设产物（**已 gitignore，不入库**） |

---

## 2. 迁移步骤（按顺序）

```bash
# ① 先清掉所有含旧绝对路径的中间产物（否则 CMakeCache/build.ninja 里全是旧路径）
cd /e/code/third_lib
rm -rf out code stamp

# ② 改名目录（Git Bash 里 mv，或资源管理器）
cd /e/code
mv third_lib third-party-build

# ③ 重建 origin 的 third_party 目录联接（旧联接指向已不存在的路径，会变成断链）
#    注意：删联接必须用 rmdir，不能 rm -rf / Remove-Item -Recurse（会删到真目录里）
cmd //c 'rmdir E:\code\origin\third_party'
cmd //c 'mklink /J E:\code\origin\third_party E:\code\third-party-build\release'
```

迁移后自检：

```bash
cd /e/code/third-party-build
git status -sb                 # 应干净、ahead 1
git remote -v                  # 应指向 third-party-build.git
cmake --preset msvc_x64_release  # 重新生成 out/（需先 source script/load_msvc_env.sh）
```

---

## 3. 未完成事项（迁移后继续做）

1. **推送 master**（远端已改名，本地 ahead 1）：
   ```bash
   git fetch origin && git push origin master
   ```
2. **发 v1.2.0**：
   ```bash
   git tag v1.2.0 && git push origin v1.2.0
   ```
   预期 CI：10 个预设矩阵 → Release 附件为 10 个包 + 各自 `.sha256`/`.manifest.json` + `SHA256SUMS.txt`，
   `Verify release assets` 打印 `packages: 10`。
3. **origin 侧接入路径待改**（未经明确许可不要动 origin 仓）：
   `E:\code\origin\CMakeLists.txt` 目前 include 的是旧名 `cmake/third_lib.cmake`，
   现应改为：
   ```cmake
   include("${CMAKE_THIRD_PARTY_PATH}/cmake/ThirdPartyBuildConfig.cmake")
   ```
   相关变量族：`THIRD_PARTY_BUILD_ROOT`、`THIRD_PARTY_BUILD_PRESET`（旧名不再兼容）。

---

## 4. 环境要点（这台机器）

| 项 | 位置 / 说明 |
| --- | --- |
| bash | `D:/ProgramFiles/Git/bin/bash.exe`（**不要用** PATH 里的 WSL bash，`uname -s` = Linux 会走错预设） |
| MSVC | VS 18 Community，MSVC 14.52.37025，Windows Kits 10.0.26100.0；`script/load_msvc_env.sh` 用 `vswhere` 自动探测，**先** `export ARCHITECTURE=x64\|x86` 再 `source` |
| clang | `D:/ProgramFiles/LLVM/bin`（22.1.8），`win_clang_*` 预设要求它在 PATH |
| MinGW | `D:/ProgramFiles/msys2/mingw64/bin`，`win_mingw_*` / `win_clang_mingw_*` 需要 |
| pyyaml | `C:\Users\a1175\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`；系统 `python` 无 yaml，且默认编码是 GBK（读 UTF-8 文件要 `encoding='utf-8'`） |
| 沙箱 | DSH 受限沙箱在此盘符建 workspace 失败（`SetNamedSecurityInfoW failed (Win32 5)`），所有 shell 调用需 `danger-full-access` |
| 坑 | PowerShell 传 `bash -c "...."` 时引号/反引号/`|` 会被吞：复杂命令写成 `.sh` 文件再执行 |

---

## 5. 工程速查

```bash
# 构建某个预设（MSVC 示例）
export ARCHITECTURE=x64 && source ./script/load_msvc_env.sh
cmake --preset msvc_x64_release
cmake --build --preset msvc_x64_release_build     # targets 只有 all，安装由 ExternalProject 完成

# 非 MSVC 示例
export PATH="/d/ProgramFiles/LLVM/bin:/d/ProgramFiles/msys2/mingw64/bin:$PATH"
cmake --preset win_mingw_release && cmake --build --preset win_mingw_release_build

# 打包（产物在 out/pkg/，带 .sha256 + .manifest.json）
./script/package.sh --preset msvc_x64_release

# 刷新唯一一份接入脚本到 release/cmake/
./script/refresh_config_file.sh
```

结构要点：
- `release/` **不进 git**；产物来源 = 本地构建 或 GitHub Release 压缩包。
- 接入脚本全仓只有一份 `cmake/config/ThirdPartyBuildConfig.cmake`（镜像到 `release/cmake/`），
  打包时注入到压缩包顶层 `cmake/`。它只做路由：挑预设 + 把 `googletest`/`cjson` 加进 `CMAKE_PREFIX_PATH`。
- 预设 18 个（`<平台>_<编译器>_{debug,release}`）；只有 MSVC ABI 族需要 debug/release 双份。
- 三方库版本 pin 在 `cmake/external_project/*.cmake` 的 `GTEST_GIT_TAG` / `CJSON_GIT_TAG`
  （当前 googletest `v1.18.0`、cJSON `v1.7.19`），CI 有版本闸 + manifest 复核。
- `code/<repo>/CMakeLists.txt` 存在时用本地源码，否则 git clone（离线调试用）。

---

## 6. 工作规则（沿用）

- **改完代码不提交**，在回复里给出建议 commit 信息；只有明确说“提交/推送”才执行。
- 不要 `git add -A`、不要 `reset`/`amend`/`checkout --`/`clean` 去改写已有提交或用户改动。
- **未经明确要求不要动 `E:\code\origin`**。
- 配置日志全部英文；预设选择只打印一行 `ThirdPartyBuild: <包目录>`。
- 经验记录写 `docs/lessons.md`（新条目在最上面，六段格式：现象/根因/修复/验证/适用范围/关联）。

---

## 7. 已知技术债（不阻塞发版）

- `script/cmake_tools.sh` 仍用 GNU getopt，macOS 的 BSD getopt 不认 `--long`
  （`script/package.sh` 已改成手写解析）。
- manifest 未记录 toolchain/compiler 信息；无 SBOM / attestation。
- `release/` 历史上曾入库，git 历史里仍有约 300MB 二进制（要 `filter-repo` + 强推才能清）。
- `v1.0.0` 的 Release 包不可用（早于执行位/shebang/BSD getopt 三个修复）。

---

## 8. 新会话怎么接着干

1. 让工作目录指向 `E:\code\third-party-build`。
2. 说一句：「先读 `docs/handoff/2026-11-29-rename-handoff.md`，按第 3 节继续」。
3. 剩下的事：`push master` → 打 `v1.2.0` tag → 看 CI 与 Release 附件 →（可选）改 origin 的 include 路径。
