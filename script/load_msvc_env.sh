#!/usr/bin/env bash
# 载入 MSVC 编译环境：cl.exe（以及依赖 cl.exe 的 clang-cl 驱动）需要的
# PATH / INCLUDE / LIB / LIBPATH。被 script/cmake_tools.sh 在 msvc_* 预设下 source，
# 也可以单独 source 后手动执行 cmake。
#
# 查找顺序：
#   1. 环境变量覆盖：VS_PATH、MSVC_VERSION、WIN_KITS_10、WINSDK_VERSION
#      （Windows 形式 "D:\Program Files\..." 或 MSYS/Git Bash 形式 "/d/..." 都可以）
#   2. vswhere.exe 自动定位 VS 安装目录，再取 VC/Tools/MSVC 与 Windows Kits 的
#      最高版本（GitHub Actions windows-latest 走这条）
#   3. 都找不到时回退到本机默认安装路径（兜底，换机器请用 1 或 2）

# 非 Windows（Linux/macOS 或无 uname 的极简环境）直接跳过，避免污染 PATH。
case "$(uname -s 2>/dev/null)" in
MINGW* | MSYS* | CYGWIN*) ;;
*) return 0 2>/dev/null || exit 0 ;;
esac

if [ -z "${ARCHITECTURE}" ]; then
    ARCHITECTURE="x64"
fi

if [ "${ARCHITECTURE}" != "x64" ] && [ "${ARCHITECTURE}" != "x86" ]; then
    ARCHITECTURE="x64"
fi

export Platform="${ARCHITECTURE}"

# Windows 路径 -> MSYS 路径（"D:\a\b" -> "/d/a/b"）；没有 cygpath 时原样返回。
function msvc_env_msys_path() {
    local path="${1}"
    if command -v cygpath >/dev/null 2>&1; then
        cygpath -u "${path}"
    else
        printf '%s' "${path}"
    fi
}

# 取目录下版本号最大的子目录名（sort -V：10.0.9 < 10.0.10）。
function msvc_env_latest_dir() {
    local base="${1}"
    [ -d "${base}" ] || return 1
    ls -1 "${base}" 2>/dev/null | sort -V | tail -1
}

########## 探测 VS ##########

VSWHERE_EXE=""
for candidate in \
    "${VSWHERE:-}" \
    "/c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe" \
    "/d/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe"; do
    if [ -n "${candidate}" ] && [ -f "${candidate}" ]; then
        VSWHERE_EXE="${candidate}"
        break
    fi
done

if [ -z "${VS_PATH}" ] && [ -n "${VSWHERE_EXE}" ]; then
    VS_PATH="$(
        "${VSWHERE_EXE}" -latest -products '*' \
            -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 \
            -property installationPath 2>/dev/null | tr -d '\r' | head -1
    )"
    if [ -n "${VS_PATH}" ]; then
        VS_PATH="$(msvc_env_msys_path "${VS_PATH}")"
    fi
fi

if [ -z "${VS_PATH}" ]; then
    # 兜底：本机默认安装位置
    for candidate in \
        "/c/Program Files/Microsoft Visual Studio/2022/Professional" \
        "/c/Program Files/Microsoft Visual Studio/2022/Community" \
        "/c/Program Files/Microsoft Visual Studio/2022/Enterprise" \
        "/d/Program Files/Microsoft Visual Studio/2022/Professional"; do
        if [ -d "${candidate}" ]; then
            VS_PATH="${candidate}"
            break
        fi
    done
fi

if [ -z "${MSVC_VERSION}" ]; then
    MSVC_VERSION="$(msvc_env_latest_dir "${VS_PATH}/VC/Tools/MSVC")"
fi

if [ -z "${WIN_KITS_10}" ]; then
    if [ -n "${WINDOWSSDKDIR}" ]; then
        WIN_KITS_10="$(msvc_env_msys_path "${WINDOWSSDKDIR}")"
    elif [ -d "/c/Program Files (x86)/Windows Kits/10" ]; then
        WIN_KITS_10="/c/Program Files (x86)/Windows Kits/10"
    else
        WIN_KITS_10="/d/Windows Kits/10"
    fi
fi

if [ -z "${WINSDK_VERSION}" ]; then
    WINSDK_VERSION="$(msvc_env_latest_dir "${WIN_KITS_10}/Include")"
fi

if [ -z "${VS_PATH}" ] || [ -z "${MSVC_VERSION}" ] || [ -z "${WIN_KITS_10}" ] || [ -z "${WINSDK_VERSION}" ]; then
    echo "[load_msvc_env] 无法定位 VS/Windows Kits：VS_PATH=[${VS_PATH}] MSVC_VERSION=[${MSVC_VERSION}] WIN_KITS_10=[${WIN_KITS_10}] WINSDK_VERSION=[${WINSDK_VERSION}]" >&2
    echo "[load_msvc_env] 请安装 Visual Studio 的 \"使用 C++ 的桌面开发\"，或用 VS_PATH/MSVC_VERSION/WIN_KITS_10/WINSDK_VERSION 显式指定。" >&2
    return 1 2>/dev/null || exit 1
fi

echo "[load_msvc_env] VS_PATH=${VS_PATH} MSVC_VERSION=${MSVC_VERSION} WIN_KITS_10=${WIN_KITS_10} WINSDK_VERSION=${WINSDK_VERSION} Platform=${Platform}"

if [ "${ARCHITECTURE}" == "x64" ]; then
    FRAMEWORK_DIR="/c/Windows/Microsoft.NET/Framework64/v4.0.30319"
else
    FRAMEWORK_DIR="/c/Windows/Microsoft.NET/Framework/v4.0.30319"
fi

########## PATH ##########

PATH_ARRAY=(
    "${VS_PATH}/Common7/IDE/"
    "${VS_PATH}/Common7/IDE/CommonExtensions/Microsoft/CMake/Ninja"
    "${VS_PATH}/Common7/IDE/CommonExtensions/Microsoft/TeamFoundation/Team Explorer"
    "${VS_PATH}/Common7/IDE/CommonExtensions/Microsoft/TestWindow"
    "${VS_PATH}/Common7/IDE/VC/Linux/bin/ConnectionManagerExe"
    "${VS_PATH}/Common7/IDE/VC/VCPackages"
    "${VS_PATH}/Common7/Tools/"
    "${VS_PATH}/MSBuild/Current/Bin/amd64"
    "${VS_PATH}/MSBuild/Current/bin/Roslyn"
    "${VS_PATH}/Team Tools/DiagnosticsHub/Collector"
    "${VS_PATH}/VC/vcpkg"
    "${FRAMEWORK_DIR}"
    "${VS_PATH}/VC/Tools/MSVC/${MSVC_VERSION}/bin/Host${ARCHITECTURE}/${ARCHITECTURE}"
    "${WIN_KITS_10}/bin/${WINSDK_VERSION}/${ARCHITECTURE}"
    "${WIN_KITS_10}/bin/${ARCHITECTURE}"
)

for ELEMENT in "${PATH_ARRAY[@]}"; do
    if [ -d "${ELEMENT}" ]; then
        # 允许在同一 shell 里重复 source（换预设/换架构），已在 PATH 里的不重复追加。
        case ":${PATH}:" in
            *":${ELEMENT}:"*) ;;
            *) export PATH="${ELEMENT}:${PATH}" ;;
        esac
    fi
done

# 把 MSYS 目录列表拼成 Windows 的 ';' 分隔形式（cl.exe 只认 Windows 路径）。
function msvc_env_join_win_paths() {
    local out=""
    local dir
    for dir in "$@"; do
        [ -d "${dir}" ] || continue
        if command -v cygpath >/dev/null 2>&1; then
            dir="$(cygpath -w "${dir}")"
        fi
        out="${out:+${out};}${dir}"
    done
    printf '%s' "${out}"
}

########## INCLUDE ##########

INCLUDE_ARRAY=(
    "${VS_PATH}/VC/Tools/MSVC/${MSVC_VERSION}/include"
    "${VS_PATH}/VC/Tools/MSVC/${MSVC_VERSION}/ATLMFC/include"
    "${VS_PATH}/VC/Auxiliary/VS/include"
    "${WIN_KITS_10}/include/${WINSDK_VERSION}/ucrt"
    "${WIN_KITS_10}/include/${WINSDK_VERSION}/um"
    "${WIN_KITS_10}/include/${WINSDK_VERSION}/shared"
    "${WIN_KITS_10}/include/${WINSDK_VERSION}/winrt"
    "${WIN_KITS_10}/include/${WINSDK_VERSION}/cppwinrt"
)

# 重复 source 时先摘掉上一次加进去的那一段，避免 x64 的目录残留在 x86 配置前面。
if [ -n "${MSVC_ENV_INCLUDE}" ] && [ -n "${INCLUDE}" ]; then
    INCLUDE="${INCLUDE#"${MSVC_ENV_INCLUDE}"}"
    INCLUDE="${INCLUDE#;}"
fi

MSVC_ENV_INCLUDE="$(msvc_env_join_win_paths "${INCLUDE_ARRAY[@]}")"
if [ -n "${MSVC_ENV_INCLUDE}" ]; then
    export INCLUDE="${MSVC_ENV_INCLUDE}${INCLUDE:+;${INCLUDE}}"
fi

########## LIB ##########

LIB_ARRAY=(
    "${VS_PATH}/VC/Tools/MSVC/${MSVC_VERSION}/ATLMFC/lib/${ARCHITECTURE}"
    "${VS_PATH}/VC/Tools/MSVC/${MSVC_VERSION}/lib/${ARCHITECTURE}"
    "${WIN_KITS_10}/lib/${WINSDK_VERSION}/ucrt/${ARCHITECTURE}"
    "${WIN_KITS_10}/lib/${WINSDK_VERSION}/um/${ARCHITECTURE}"
)

if [ -n "${MSVC_ENV_LIB}" ] && [ -n "${LIB}" ]; then
    LIB="${LIB#"${MSVC_ENV_LIB}"}"
    LIB="${LIB#;}"
fi

MSVC_ENV_LIB="$(msvc_env_join_win_paths "${LIB_ARRAY[@]}")"
if [ -n "${MSVC_ENV_LIB}" ]; then
    export LIB="${MSVC_ENV_LIB}${LIB:+;${LIB}}"
fi

########## LIBPATH ##########

LIBPATH_ARRAY=(
    "${VS_PATH}/VC/Tools/MSVC/${MSVC_VERSION}/lib/x86/store/references"
    "${WIN_KITS_10}/References/${WINSDK_VERSION}"
    "${WIN_KITS_10}/UnionMetadata/${WINSDK_VERSION}"
    "${FRAMEWORK_DIR}"
    "${VS_PATH}/VC/Tools/MSVC/${MSVC_VERSION}/ATLMFC/lib/${ARCHITECTURE}"
    "${VS_PATH}/VC/Tools/MSVC/${MSVC_VERSION}/lib/${ARCHITECTURE}"
)

if [ -n "${MSVC_ENV_LIBPATH}" ] && [ -n "${LIBPATH}" ]; then
    LIBPATH="${LIBPATH#"${MSVC_ENV_LIBPATH}"}"
    LIBPATH="${LIBPATH#;}"
fi

MSVC_ENV_LIBPATH="$(msvc_env_join_win_paths "${LIBPATH_ARRAY[@]}")"
if [ -n "${MSVC_ENV_LIBPATH}" ]; then
    export LIBPATH="${MSVC_ENV_LIBPATH}${LIBPATH:+;${LIBPATH}}"
fi
