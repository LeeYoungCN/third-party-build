#!/usr/bin/env bash
# 为 Git Bash / MSYS2 导入 UCRT64（MinGW-w64 GCC）运行时目录。
# 测试进程启动时需要 libstdc++-6.dll / libgcc_s_seh-1.dll / libwinpthread-1.dll，
# 缺目录时进程返回 127 / 0xC0000135。
MINGW_PATH="/D/ProgramFiles/msys2/ucrt64"

########## PATH ##########
PATH="${MINGW_PATH}/bin:${PATH}"
export PATH
