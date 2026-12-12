#!/bin/bash
# ============================================
# 繁茂面板安装脚本
# 仓库：https://github.com/FMDX1121/lush_panel
# ============================================

set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; BOLD='\033[1m'; NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $*"; }
ok()   { echo -e "${GREEN}[ OK ]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
err()  { echo -e "${RED}[ERR ]${NC} $*"; }
hr()   { echo "--------------------------------------------"; }

# ============================================
# 仓库配置
# ============================================
GITHUB_REPO="${LUSH_REPO:-FMDX1121/lush_panel}"
GITHUB_BRANCH="${LUSH_BRANCH:-main}"
API_BASE="https://api.github.com/repos/${GITHUB_REPO}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TEMP_DIR="$SCRIPT_DIR/temp"

_INSTALL_SUCCESS=0
_exit_handler() {
    if [ "$_INSTALL_SUCCESS" = "1" ]; then
        [ -d "$TEMP_DIR" ] && rm -rf "$TEMP_DIR" && info "已清理临时目录"
    else
        [ -d "$TEMP_DIR" ] && warn "安装未完成，临时目录保留：$TEMP_DIR"
    fi
}
trap _exit_handler EXIT

mkdir -p "$TEMP_DIR"

# ============================================
# 辅助函数
# ============================================
_have() { command -v "$1" >/dev/null 2>&1; }

_install_hint() {
    local pkg="$1"
    echo ""
    echo "请根据你的发行版安装："
    echo "  Debian/Ubuntu:  sudo apt install $pkg"
    echo "  Alpine:         sudo apk add $pkg"
    echo "  Arch:           sudo pacman -S $pkg"
    echo "  CentOS/RHEL:    sudo yum install $pkg"
    echo "  Fedora:         sudo dnf install $pkg"
    echo ""
}

# 下载
_download() {
    local url="$1" out="$2"
    if _have curl; then
        curl -fL --retry 2 --connect-timeout 15 --max-time 600 "$url" -o "$out" 2>/dev/null
    elif _have wget; then
        wget -q --timeout=15 --tries=2 -O "$out" "$url"
    else
        return 1
    fi
}

_fetch_text() {
    if _have curl; then
        curl -fsSL --connect-timeout 15 --max-time 60 "$1" 2>/dev/null
    elif _have wget; then
        wget -q --timeout=15 -O - "$1"
    else
        return 1
    fi
}

# 解压（unzip 或 python zipfile）
_extract_zip() {
    local zip="$1" dest="$2"
    if _have unzip; then
        unzip -o "$zip" -d "$dest" >/dev/null
    elif [ -n "${PYTHON_BIN:-}" ] && "$PYTHON_BIN" -c 'import zipfile' >/dev/null 2>&1; then
        "$PYTHON_BIN" -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])" "$zip" "$dest"
    else
        return 1
    fi
}

# 列出 zip 内容（用于检查有无某文件）
_zip_list() {
    local zip="$1"
    if _have unzip; then
        unzip -l "$zip" 2>/dev/null
    elif [ -n "${PYTHON_BIN:-}" ] && "$PYTHON_BIN" -c 'import zipfile' >/dev/null 2>&1; then
        "$PYTHON_BIN" -c "import zipfile,sys; print('\n'.join(zipfile.ZipFile(sys.argv[1]).namelist()))" "$zip"
    else
        return 1
    fi
}

# ============================================
# 欢迎
# ============================================
hr
echo -e "${BOLD}欢迎使用繁茂面板安装程序${NC}"
hr

# ============================================
# 预检：基础工具
# ============================================
info "检查基础依赖..."

# 1) 下载工具
while ! _have curl && ! _have wget; do
    err "未检测到 curl 或 wget（下载安装包所必需）"
    _install_hint "curl"
    read -r -p "安装完成后输入 r 重新检测，或 q 退出安装：" _ans
    case "$_ans" in
        r|R) ;;
        *) err "用户退出"; exit 1 ;;
    esac
done
ok "下载工具：$( _have curl && echo curl || echo wget )"

# 2) 解压工具
_EXTRACT_OK=0
if _have unzip; then
    ok "解压工具：unzip"
    _EXTRACT_OK=1
elif _have python3 || _have python; then
    warn "unzip 未安装，将使用 Python zipfile 模块兜底"
    _EXTRACT_OK=1
else
    err "unzip 未安装，且无 Python 可用"
    _install_hint "unzip"
    read -r -p "安装完成后输入 r 重新检测，或 q 退出：" _ans
    case "$_ans" in
        r|R)
            if _have unzip || _have python3 || _have python; then
                ok "解压工具：$( _have unzip && echo unzip || echo python )"
                _EXTRACT_OK=1
            else
                err "依赖仍缺失"; exit 1
            fi
            ;;
        *) exit 1 ;;
    esac
fi

# 3) 校验工具（可选）
_HAS_SHA256=0
if _have sha256sum; then
    _HAS_SHA256=1
    ok "校验工具：sha256sum"
elif _have shasum; then
    _HAS_SHA256=2
    ok "校验工具：shasum"
else
    warn "无 sha256sum/shasum，将跳过完整性校验"
fi

echo ""

# ============================================
# EULA
# ============================================
EULA_URL="https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/EULA.txt"
EULA_TEXT="$(_fetch_text "$EULA_URL" || true)"

if [ -z "$EULA_TEXT" ]; then
    warn "无法从仓库拉取 EULA，使用内置默认版本"
    EULA_TEXT='我忘了EULA是什么，先检查一下你的网线是不是松了吧。'
fi

echo "请阅读最终用户许可协议（EULA）："
hr
echo "$EULA_TEXT"
hr
echo ""
read -r -p "是否同意上述 EULA？[y/N] " _eula_ans
case "$_eula_ans" in
    y|Y|yes|YES) ok "已同意 EULA" ;;
    *) err "未同意 EULA，安装终止。"; exit 1 ;;
esac
echo ""

# ============================================
# 根目录
# ============================================
DEFAULT_DIR="$HOME/Lushpanel"
read -r -p "请输入面板根目录 [默认: $DEFAULT_DIR] " _install_dir
_install_dir="${_install_dir:-$DEFAULT_DIR}"
_install_dir="${_install_dir/#\~/$HOME}"
mkdir -p "$_install_dir"
INSTALL_DIR="$(cd "$_install_dir" && pwd)"
ok "面板根目录：$INSTALL_DIR"
echo ""

# ============================================
# 环境检测
# ============================================
info "检测系统环境..."

UNAME_ARCH="$(uname -m)"
case "$UNAME_ARCH" in
    x86_64|amd64)  ARCH="x86_64" ;;
    aarch64|arm64) ARCH="aarch64" ;;
    *)             ARCH="$UNAME_ARCH"; warn "未识别的 CPU 架构：$UNAME_ARCH" ;;
esac
info "架构：$ARCH"

info "内核：$(uname -r)"

LIBC="unknown"; LIBC_VER=""
if ls /lib/ld-musl-* >/dev/null 2>&1; then
    LIBC="musl"
elif ldd --version 2>&1 | head -1 | grep -qi "glibc\|GNU libc\|GNU C Library"; then
    LIBC="gnu"
    LIBC_VER="$(ldd --version 2>&1 | head -1 | awk '{print $NF}')"
elif [ -e /lib/x86_64-linux-gnu/libc.so.6 ] || [ -e /lib64/libc.so.6 ] \
     || [ -e /lib/aarch64-linux-gnu/libc.so.6 ]; then
    LIBC="gnu"
fi
info "libc：$LIBC ${LIBC_VER:+（$LIBC_VER）}"

PYTHON_BIN=""
if _have python3; then
    PYTHON_BIN="$(command -v python3)"
elif _have python; then
    PYTHON_BIN="$(command -v python)"
fi

PY_TAG=""
if [ -n "$PYTHON_BIN" ]; then
    info "Python：$PYTHON_BIN（$("$PYTHON_BIN" --version 2>&1)）"
    PY_TAG="$("$PYTHON_BIN" -c 'import sys; print(f"cp{sys.version_info.major}{sys.version_info.minor}")' 2>/dev/null || echo "")"
    [ -n "$PY_TAG" ] && info "Python 标签：$PY_TAG"
fi

# 架构/libc 兜底
if [ "$LIBC" != "gnu" ] && [ "$LIBC" != "musl" ]; then
    warn "当前 libc（$LIBC）不在支持范围内"
    warn "请自行编译依赖。"
    _INSTALL_SUCCESS=1
    exit 0
fi
if [ "$ARCH" != "x86_64" ] && [ "$ARCH" != "aarch64" ]; then
    warn "当前架构（$ARCH）不在支持范围内"
    warn "请自行编译依赖。"
    _INSTALL_SUCCESS=1
    exit 0
fi

# 无 Python → 询问
if [ -z "$PYTHON_BIN" ]; then
    warn "未检测到 Python3"
    read -r -p "请输入 Python3 可执行文件路径（留空则跳过依赖安装）: " _py_input
    if [ -n "$_py_input" ] && [ -x "$_py_input" ]; then
        PYTHON_BIN="$_py_input"
        PY_TAG="$("$PYTHON_BIN" -c 'import sys; print(f"cp{sys.version_info.major}{sys.version_info.minor}")' 2>/dev/null || echo "")"
        ok "使用用户指定的 Python：$PYTHON_BIN（$PY_TAG）"
    else
        warn "未提供 Python，将跳过依赖安装"
    fi
fi
echo ""

# ============================================
# venv 能力检测
# ============================================
VENV_AVAILABLE=0
if [ -n "$PYTHON_BIN" ]; then
    while true; do
        if "$PYTHON_BIN" -c 'import venv, ensurepip' >/dev/null 2>&1; then
            VENV_AVAILABLE=1
            ok "Python 虚拟环境能力可用"
            break
        fi

        warn "Python 虚拟环境不可用（缺少 venv 或 ensurepip）"
        PY_VER_SHORT="$("$PYTHON_BIN" -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")' 2>/dev/null || echo "3")"
        echo ""
        echo "请根据你的发行版安装对应包："
        echo "  Debian/Ubuntu:  apt install python${PY_VER_SHORT}-venv"
        echo "  Alpine:         apk add python3 py3-pip"
        echo "  Arch:           pacman -S python"
        echo "  CentOS/RHEL:    yum install python3"
        echo "  Fedora:         dnf install python3"
        echo ""
        echo "如果发行版无此包，可尝试："
        echo "  $PYTHON_BIN -m ensurepip --upgrade"
        echo ""
        read -r -p "安装完成后输入 r 重新检测，或 s 跳过依赖安装（仅安装面板）：" _ans
        case "$_ans" in
            r|R) continue ;;
            s|S)
                warn "跳过依赖安装。面板会正常安装，但你需要自己准备 Python 依赖。"
                VENV_AVAILABLE=0
                break
                ;;
            *) exit 1 ;;
        esac
    done
fi
echo ""

# ============================================
# Release 列表
# ============================================
info "获取可用版本..."
RELEASES_JSON="$(_fetch_text "${API_BASE}/releases?per_page=20" || true)"

TAG=""; BASE_URL=""

if [ -n "$RELEASES_JSON" ] && [ -n "$PYTHON_BIN" ]; then
    TAGS="$("$PYTHON_BIN" -c '
import json, sys
try:
    data = json.loads(sys.stdin.read())
    for r in data:
        if r.get("draft") or r.get("prerelease"):
            continue
        print(r["tag_name"])
except Exception:
    pass
' <<< "$RELEASES_JSON" 2>/dev/null || true)"

    if [ -z "$TAGS" ]; then
        warn "无法获取 release 列表，使用 latest 直连"
    else
        TAG_COUNT=$(echo "$TAGS" | grep -c .)
        if [ "$TAG_COUNT" -eq 1 ]; then
            TAG="$(echo "$TAGS" | head -1)"
            ok "使用版本：$TAG"
        else
            echo ""
            echo "可用版本："
            i=0
            while IFS= read -r t; do
                i=$((i+1))
                if [ "$i" -eq 1 ]; then
                    echo "  $i) $t  (最新)"
                else
                    echo "  $i) $t"
                fi
            done <<< "$TAGS"
            echo ""
            read -r -p "请选择 [默认: 1] " _ver_idx
            _ver_idx="${_ver_idx:-1}"
            TAG="$(echo "$TAGS" | sed -n "${_ver_idx}p")"
            [ -z "$TAG" ] && { err "无效选择"; exit 1; }
            ok "使用版本：$TAG"
        fi
    fi
fi

if [ -n "$TAG" ]; then
    BASE_URL="https://github.com/${GITHUB_REPO}/releases/download/${TAG}"
else
    BASE_URL="https://github.com/${GITHUB_REPO}/releases/latest/download"
    TAG="latest"
    info "使用 latest 版本"
fi
echo ""

# ============================================
# 下载 panel.zip
# ============================================
PANEL_ZIP="$TEMP_DIR/panel.zip"
info "下载 panel.zip（$TAG）..."
if ! _download "$BASE_URL/panel.zip" "$PANEL_ZIP"; then
    err "panel.zip 下载失败"
    exit 1
fi
ok "panel.zip 下载完成（$(du -h "$PANEL_ZIP" | cut -f1)）"

# checksums（有就校验）
if [ "$_HAS_SHA256" != "0" ]; then
    if _download "$BASE_URL/checksums.txt" "$TEMP_DIR/checksums.txt" 2>/dev/null \
            && [ -s "$TEMP_DIR/checksums.txt" ]; then
        _sha_ok=0
        if [ "$_HAS_SHA256" = "1" ]; then
            ( cd "$TEMP_DIR" && sha256sum -c --ignore-missing checksums.txt >/dev/null 2>&1 ) && _sha_ok=1
        else
            ( cd "$TEMP_DIR" && shasum -a 256 -c --ignore-missing checksums.txt >/dev/null 2>&1 ) && _sha_ok=1
        fi
        if [ "$_sha_ok" = "1" ]; then
            ok "完整性校验通过"
        else
            warn "完整性校验失败（继续安装，请留意）"
        fi
    fi
fi

# ============================================
# 依赖安装
# ============================================
DEPS_READY=0

if [ "$VENV_AVAILABLE" != "1" ]; then
    warn "跳过依赖安装（venv 不可用）"
    if [ -n "$PYTHON_BIN" ]; then
        warn "面板安装后请手动安装依赖，参考：$INSTALL_DIR/requirements.txt"
    fi
else
    # 尝试离线依赖包
    OFFLINE_ATTEMPTED=0
    OFFLINE_ZIP=""
    WHEELS_DIR="$TEMP_DIR/wheels"
    REQ_TXT_LOCAL=""

    if [ -n "$PY_TAG" ]; then
        OFFLINE_ASSET="requirements-${PY_TAG}-${ARCH}-${LIBC}.zip"
        OFFLINE_ZIP="$TEMP_DIR/$OFFLINE_ASSET"
        info "检查离线依赖包：$OFFLINE_ASSET"

        if _download "$BASE_URL/$OFFLINE_ASSET" "$OFFLINE_ZIP"; then
            OFFLINE_ATTEMPTED=1
            ok "离线依赖包下载完成（$(du -h "$OFFLINE_ZIP" | cut -f1)）"

            # 校验
            if [ "$_HAS_SHA256" != "0" ] && [ -s "$TEMP_DIR/checksums.txt" ]; then
                _sha_ok=0
                if [ "$_HAS_SHA256" = "1" ]; then
                    ( cd "$TEMP_DIR" && sha256sum -c --ignore-missing checksums.txt >/dev/null 2>&1 ) && _sha_ok=1
                else
                    ( cd "$TEMP_DIR" && shasum -a 256 -c --ignore-missing checksums.txt >/dev/null 2>&1 ) && _sha_ok=1
                fi
                [ "$_sha_ok" != "1" ] && { warn "离线依赖包校验失败，改用 pip"; OFFLINE_ATTEMPTED=0; }
            fi

            if [ "$OFFLINE_ATTEMPTED" = "1" ]; then
                mkdir -p "$WHEELS_DIR"
                if ! _extract_zip "$OFFLINE_ZIP" "$WHEELS_DIR"; then
                    warn "离线包解压失败"
                    OFFLINE_ATTEMPTED=0
                else
                    find "$WHEELS_DIR" -mindepth 2 -name "*.whl" -exec mv -t "$WHEELS_DIR" {} + 2>/dev/null || true
                    if [ -f "$WHEELS_DIR/requirements.txt" ]; then
                        REQ_TXT_LOCAL="$WHEELS_DIR/requirements.txt"
                    else
                        warn "离线包内无 requirements.txt"
                        OFFLINE_ATTEMPTED=0
                    fi
                fi
            fi
        else
            info "未找到 ${PY_TAG} 离线依赖包，使用 pip 在线安装"
        fi
    fi

    # 走 pip 时取 requirements.txt
    if [ "$OFFLINE_ATTEMPTED" != "1" ]; then
        if _zip_list "$PANEL_ZIP" 2>/dev/null | grep -q "requirements.txt"; then
            _extract_zip "$PANEL_ZIP" "$TEMP_DIR" >/dev/null 2>&1 || true
            [ -f "$TEMP_DIR/requirements.txt" ] && REQ_TXT_LOCAL="$TEMP_DIR/requirements.txt"
        else
            REQ_RAW_URL="https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/requirements.txt"
            if _download "$REQ_RAW_URL" "$TEMP_DIR/requirements.txt"; then
                REQ_TXT_LOCAL="$TEMP_DIR/requirements.txt"
            fi
        fi
    fi

    if [ -n "$REQ_TXT_LOCAL" ] && [ -f "$REQ_TXT_LOCAL" ]; then
        hr
        echo -e "${BOLD}需要的依赖：${NC}"
        hr
        cat "$REQ_TXT_LOCAL"
        hr
        read -r -p "是否安装以上依赖？[Y/n] " _dep_ans
    else
        warn "无法获取 requirements.txt，跳过依赖安装"
        _dep_ans="n"
    fi

    case "$_dep_ans" in
        n|N|no|NO)
            warn "已跳过依赖安装"
            ;;
        *)
            info "创建虚拟环境：$INSTALL_DIR/venv"
            if ! "$PYTHON_BIN" -m venv "$INSTALL_DIR/venv"; then
                err "venv 创建失败（可能缺 ensurepip，请检查发行版 python3-venv 包）"
            else
                VENV_PY="$INSTALL_DIR/venv/bin/python3"
                [ -x "$VENV_PY" ] || VENV_PY="$INSTALL_DIR/venv/bin/python"
                if [ -x "$VENV_PY" ]; then
                    "$VENV_PY" -m pip install --upgrade pip >/dev/null 2>&1 || true
                    INSTALL_OK=0

                    if [ "$OFFLINE_ATTEMPTED" = "1" ]; then
                        info "离线安装依赖..."
                        if "$VENV_PY" -m pip install \
                                --no-index --find-links="$WHEELS_DIR" \
                                -r "$REQ_TXT_LOCAL"; then
                            INSTALL_OK=1
                            ok "离线依赖安装成功"
                        else
                            warn "离线安装失败，改用 pip 在线"
                        fi
                    fi

                    if [ "$INSTALL_OK" = "0" ] && [ -n "$REQ_TXT_LOCAL" ]; then
                        info "pip 在线安装依赖..."
                        if "$VENV_PY" -m pip install -r "$REQ_TXT_LOCAL"; then
                            INSTALL_OK=1
                            ok "pip 在线安装成功"
                        else
                            warn "pip 在线安装失败"
                        fi
                    fi

                    if [ "$INSTALL_OK" = "1" ]; then
                        DEPS_READY=1
                    else
                        warn "依赖安装失败，请手动完成"
                        if [ "$OFFLINE_ATTEMPTED" = "1" ]; then
                            mkdir -p "$INSTALL_DIR/wheels"
                            _extract_zip "$OFFLINE_ZIP" "$INSTALL_DIR/wheels" >/dev/null 2>&1 || true
                            find "$INSTALL_DIR/wheels" -mindepth 2 -name "*.whl" -exec mv -t "$INSTALL_DIR/wheels" {} + 2>/dev/null || true
                            cp "$REQ_TXT_LOCAL" "$INSTALL_DIR/wheels/requirements.txt" 2>/dev/null || true
                        fi
                    fi
                fi
            fi
            ;;
    esac
fi
echo ""

# ============================================
# 解压面板
# ============================================
info "解压面板到 $INSTALL_DIR..."
if ! _extract_zip "$PANEL_ZIP" "$INSTALL_DIR"; then
    err "panel.zip 解压失败"
    exit 1
fi
mkdir -p "$INSTALL_DIR/data"
ok "面板解压完成"

# 版本一致性
if [ -n "$TAG" ] && [ "$TAG" != "latest" ] && [ -f "$INSTALL_DIR/backend/about_config.py" ]; then
    CODE_VER="$(grep -o 'PANEL_VERSION *= *"[^"]*"' "$INSTALL_DIR/backend/about_config.py" 2>/dev/null \
               | sed 's/.*"\([^"]*\)".*/\1/' || true)"
    if [ -n "$CODE_VER" ] && [ "v$CODE_VER" != "$TAG" ] && [ "$CODE_VER" != "$TAG" ]; then
        warn "Release 标签（$TAG）与代码 PANEL_VERSION（$CODE_VER）不一致"
    fi
fi

# ============================================
# config.json
# ============================================
echo ""
info "配置面板端口..."
DEFAULT_MAIN_PORT=11243
DEFAULT_MEDIA_PORT=11244
DEFAULT_MEDIA_MODE="extra_port"

read -r -p "主端口 [默认: $DEFAULT_MAIN_PORT] " _main_port
_main_port="${_main_port:-$DEFAULT_MAIN_PORT}"

read -r -p "媒体模式 [extra_port/proxy，默认: $DEFAULT_MEDIA_MODE] " _media_mode
_media_mode="${_media_mode:-$DEFAULT_MEDIA_MODE}"
case "$_media_mode" in
    extra_port|proxy) ;;
    *) warn "无效模式，使用默认"; _media_mode="$DEFAULT_MEDIA_MODE" ;;
esac

MEDIA_PORT=""
if [ "$_media_mode" = "extra_port" ]; then
    read -r -p "媒体端口 [默认: $DEFAULT_MEDIA_PORT] " _media_port
    MEDIA_PORT="${_media_port:-$DEFAULT_MEDIA_PORT}"
fi

CONFIG_FILE="$INSTALL_DIR/data/config.json"
PY_CFG=""
[ -x "$INSTALL_DIR/venv/bin/python3" ] && PY_CFG="$INSTALL_DIR/venv/bin/python3"
[ -z "$PY_CFG" ] && [ -x "$INSTALL_DIR/venv/bin/python" ] && PY_CFG="$INSTALL_DIR/venv/bin/python"
[ -z "$PY_CFG" ] && [ -n "$PYTHON_BIN" ] && PY_CFG="$PYTHON_BIN"

if [ -n "$PY_CFG" ]; then
    "$PY_CFG" - "$CONFIG_FILE" "$_main_port" "$_media_mode" "$MEDIA_PORT" <<'PYEOF'
import json, os, sys
path, main_port, media_mode, media_port = sys.argv[1:5]
data = {}
if os.path.isfile(path):
    try:
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f) or {}
    except Exception:
        data = {}
data.setdefault("server", {})
data["server"]["main_port"] = int(main_port)
data["server"]["media_mode"] = media_mode
if media_port:
    data["server"]["media_port"] = int(media_port)
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, indent=2)
PYEOF
    ok "config.json 已更新"
else
    warn "无可用 Python，请手动编辑：$CONFIG_FILE"
fi

# ============================================
# 完成
# ============================================
_INSTALL_SUCCESS=1
echo ""
hr
echo -e "${BOLD}${GREEN}繁茂面板安装完成！${NC}"
hr
echo "面板根目录：$INSTALL_DIR"
echo "版本：      $TAG"
echo "主端口：    $_main_port"
echo "媒体模式：  $_media_mode"
[ -n "$MEDIA_PORT" ] && echo "媒体端口：  $MEDIA_PORT"
echo ""

if [ "$DEPS_READY" = "1" ]; then
    echo "启动命令："
    echo "  cd \"$INSTALL_DIR\" && ./init.sh"
elif [ "$VENV_AVAILABLE" != "1" ]; then
    echo "启动命令："
    echo "  cd \"$INSTALL_DIR\""
    echo "  # 依赖尚未安装，请手动完成后运行 ./init.sh"
    warn "依赖未安装（venv 不可用）"
else
    echo "启动命令："
    echo "  cd \"$INSTALL_DIR\" && ./init.sh"
    warn "依赖可能未完整安装，启动前请确认"
fi
hr