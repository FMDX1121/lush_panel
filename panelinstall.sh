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
# 下载工具
# ============================================
_download() {
    local url="$1" out="$2"
    if command -v curl >/dev/null 2>&1; then
        curl -fL --retry 2 --connect-timeout 15 --max-time 600 "$url" -o "$out" 2>/dev/null
    elif command -v wget >/dev/null 2>&1; then
        wget -q --timeout=15 --tries=2 -O "$out" "$url"
    else
        return 1
    fi
}

_fetch_text() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --connect-timeout 15 --max-time 60 "$1" 2>/dev/null
    elif command -v wget >/dev/null 2>&1; then
        wget -q --timeout=15 -O - "$1"
    else
        return 1
    fi
}

# ============================================
# 1. 欢迎
# ============================================
hr
echo -e "${BOLD}欢迎使用繁茂面板(Lush Panel)！该项目是一个集成了社区平台的一站式Minecraft服务器管理工具，它具有丰富的功能和强大的可拓展性，将为您的服务器管理以及玩家社区建设带来极大的便利。${NC}"
hr

# ============================================
# 2. EULA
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
# 3. 根目录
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
# 4. 环境检测
# ============================================
info "正在检测系统环境..."

UNAME_ARCH="$(uname -m)"
case "$UNAME_ARCH" in
    x86_64|amd64)  ARCH="x86_64" ;;
    aarch64|arm64) ARCH="aarch64" ;;
    *)             ARCH="$UNAME_ARCH"; warn "未识别的 CPU 架构：$UNAME_ARCH" ;;
esac
info "架构：$ARCH"

KERNEL="$(uname -r)"
info "内核：$KERNEL"

LIBC="unknown"; LIBC_VER=""
if ls /lib/ld-musl-* >/dev/null 2>&1; then
    LIBC="musl"
elif ldd --version 2>&1 | head -1 | grep -qi "glibc\|GNU libc\|GNU C Library"; then
    LIBC="gnu"
    LIBC_VER="$(ldd --version 2>&1 | head -1 | awk '{print $NF}')"
elif [ -e /lib/x86_64-linux-gnu/libc.so.6 ] || [ -e /lib64/libc.so.6 ] \
     || [ -e /lib/aarch64-linux-gnu/libc.so.6 ]; then
    LIBC="gnu"
else
    warn "无法识别 libc"
fi
info "libc：$LIBC ${LIBC_VER:+（$LIBC_VER）}"

PYTHON_BIN=""
if command -v python3 >/dev/null 2>&1; then
    PYTHON_BIN="$(command -v python3)"
    info "Python：$PYTHON_BIN（$("$PYTHON_BIN" --version 2>&1)）"
elif command -v python >/dev/null 2>&1; then
    PYTHON_BIN="$(command -v python)"
    info "Python：$PYTHON_BIN（$("$PYTHON_BIN" --version 2>&1)）"
fi

PY_TAG=""
if [ -n "$PYTHON_BIN" ]; then
    PY_TAG="$("$PYTHON_BIN" -c 'import sys; print(f"cp{sys.version_info.major}{sys.version_info.minor}")' 2>/dev/null || echo "")"
    [ -n "$PY_TAG" ] && info "Python 标签：$PY_TAG"
fi

if [ "$LIBC" != "gnu" ] && [ "$LIBC" != "musl" ]; then
    warn "当前 libc（$LIBC）不在支持范围内。"
    warn "将解压 requirements.txt 供你自行编译。"
    if [ -n "$PYTHON_BIN" ]; then
        "$PYTHON_BIN" -m pip download --only-binary=:all: \
            --python-version "${PY_TAG#cp}" --platform any \
            -d "$INSTALL_DIR/wheels" -r <(echo "") 2>/dev/null || true
    fi
    echo "请手动在 $INSTALL_DIR 创建 requirements.txt 并编译依赖。"
    _INSTALL_SUCCESS=1
    exit 0
fi

if [ "$ARCH" != "x86_64" ] && [ "$ARCH" != "aarch64" ]; then
    warn "当前架构（$ARCH）不在支持范围内。"
    warn "将解压 requirements.txt 供你自行编译。"
    _INSTALL_SUCCESS=1
    exit 0
fi

if [ -z "$PYTHON_BIN" ]; then
    warn "未检测到 Python3。"
    read -r -p "请输入 Python3 可执行文件路径（留空则跳过依赖安装）: " _py_input
    if [ -n "$_py_input" ] && [ -x "$_py_input" ]; then
        PYTHON_BIN="$_py_input"
        PY_TAG="$("$PYTHON_BIN" -c 'import sys; print(f"cp{sys.version_info.major}{sys.version_info.minor}")' 2>/dev/null || echo "")"
        ok "使用用户指定的 Python：$PYTHON_BIN（$PY_TAG）"
    else
        warn "未提供 Python 路径，跳过自动安装依赖。"
        PYTHON_BIN=""
        PY_TAG=""
    fi
fi
echo ""

# ============================================
# 5. 拉 release 列表 & 版本选择
# ============================================
info "获取可用版本..."
RELEASES_JSON="$(_fetch_text "${API_BASE}/releases?per_page=20" || true)"

TAG=""
BASE_URL=""

if [ -n "$RELEASES_JSON" ] && [ -n "$PYTHON_BIN" ]; then
    # 用 Python 解析 tag 列表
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
        warn "无法从 GitHub API 获取 release，使用 latest 直连"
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
# 6. 下载面板本体
# ============================================
PANEL_ZIP="$TEMP_DIR/panel.zip"
info "下载 panel.zip（$TAG）..."
if ! _download "$BASE_URL/panel.zip" "$PANEL_ZIP"; then
    err "panel.zip 下载失败"
    exit 1
fi
ok "panel.zip 下载完成（$(du -h "$PANEL_ZIP" | cut -f1)）"

# 可选 checksums
if _download "$BASE_URL/checksums.txt" "$TEMP_DIR/checksums.txt" 2>/dev/null \
        && [ -s "$TEMP_DIR/checksums.txt" ]; then
    if ( cd "$TEMP_DIR" && sha256sum -c --ignore-missing checksums.txt >/dev/null 2>&1 ); then
        ok "完整性校验通过"
    else
        warn "完整性校验失败（继续安装，请留意）"
    fi
fi

# ============================================
# 7. 准备 requirements（依赖安装方案选择）
# ============================================
DEPS_READY=0        # 1 = 依赖已装好
SKIP_DEPS=0         # 1 = 用户选择跳过
REQ_TXT_LOCAL=""    # 本地 requirements.txt 路径

if [ -z "$PYTHON_BIN" ]; then
    warn "无 Python，跳过全部依赖安装"
    SKIP_DEPS=1
fi

if [ "$SKIP_DEPS" = "0" ]; then
    # ---------- 方案 A：尝试离线依赖包 ----------
    OFFLINE_ATTEMPTED=0
    if [ -n "$PY_TAG" ]; then
        OFFLINE_ASSET="requirements-${PY_TAG}-${ARCH}-${LIBC}.zip"
        OFFLINE_ZIP="$TEMP_DIR/$OFFLINE_ASSET"

        info "检查离线依赖包：$OFFLINE_ASSET"
        if _download "$BASE_URL/$OFFLINE_ASSET" "$OFFLINE_ZIP"; then
            OFFLINE_ATTEMPTED=1
            ok "离线依赖包下载完成（$(du -h "$OFFLINE_ZIP" | cut -f1)）"

            # 校验（如果 checksums 里有）
            if [ -s "$TEMP_DIR/checksums.txt" ]; then
                if ( cd "$TEMP_DIR" && sha256sum -c --ignore-missing checksums.txt >/dev/null 2>&1 ); then
                    : # 通过
                else
                    warn "离线依赖包校验失败，将改用 pip 在线安装"
                    OFFLINE_ATTEMPTED=0
                fi
            fi

            if [ "$OFFLINE_ATTEMPTED" = "1" ]; then
                WHEELS_DIR="$TEMP_DIR/wheels"
                mkdir -p "$WHEELS_DIR"
                unzip -o "$OFFLINE_ZIP" -d "$WHEELS_DIR" >/dev/null
                find "$WHEELS_DIR" -mindepth 2 -name "*.whl" -exec mv -t "$WHEELS_DIR" {} + 2>/dev/null || true

                if [ -f "$WHEELS_DIR/requirements.txt" ]; then
                    REQ_TXT_LOCAL="$WHEELS_DIR/requirements.txt"
                else
                    warn "离线包内无 requirements.txt，改用 pip 在线安装"
                    OFFLINE_ATTEMPTED=0
                fi
            fi
        else
            info "该版本无 ${PY_TAG} 的离线依赖包，将使用 pip 在线安装"
        fi
    fi

    # ---------- 确认是否安装依赖 ----------
    if [ "$OFFLINE_ATTEMPTED" = "1" ]; then
        hr
        echo -e "${BOLD}离线依赖清单：${NC}"
        hr
        cat "$REQ_TXT_LOCAL"
        hr
        read -r -p "是否安装以上依赖？[Y/n] " _dep_ans
    else
        # 走 pip 路径：先拿 requirements.txt
        # 从 panel.zip 里取（panel.zip 里有 requirements.txt 吗？没有的话用 pip 自取）
        # 这里简化：panel.zip 里如果带了 requirements.txt 就用，否则提示
        if unzip -l "$PANEL_ZIP" 2>/dev/null | grep -q "requirements.txt"; then
            unzip -o "$PANEL_ZIP" "requirements.txt" -d "$TEMP_DIR" >/dev/null 2>&1
            REQ_TXT_LOCAL="$TEMP_DIR/requirements.txt"
        else
            # 从仓库 raw 拉
            REQ_RAW_URL="https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/requirements.txt"
            if _download "$REQ_RAW_URL" "$TEMP_DIR/requirements.txt"; then
                REQ_TXT_LOCAL="$TEMP_DIR/requirements.txt"
            fi
        fi

        if [ -n "$REQ_TXT_LOCAL" ] && [ -f "$REQ_TXT_LOCAL" ]; then
            hr
            echo -e "${BOLD}将通过 pip 在线安装以下依赖：${NC}"
            hr
            cat "$REQ_TXT_LOCAL"
            hr
            read -r -p "是否安装以上依赖？[Y/n] " _dep_ans
        else
            warn "无法获取 requirements.txt，跳过依赖安装"
            _dep_ans="n"
        fi
    fi

    case "$_dep_ans" in
        n|N|no|NO)
            SKIP_DEPS=1
            warn "已跳过依赖安装，请稍后手动完成"
            ;;
    esac

    # ---------- 执行安装 ----------
    if [ "$SKIP_DEPS" = "0" ]; then
        info "创建虚拟环境：$INSTALL_DIR/venv"
        if ! "$PYTHON_BIN" -m venv "$INSTALL_DIR/venv"; then
            err "venv 创建失败"
            SKIP_DEPS=1
        fi
    fi

    if [ "$SKIP_DEPS" = "0" ]; then
        VENV_PY="$INSTALL_DIR/venv/bin/python3"
        [ -x "$VENV_PY" ] || VENV_PY="$INSTALL_DIR/venv/bin/python"
        if [ ! -x "$VENV_PY" ]; then
            err "venv 中无 Python 可执行文件"
        else
            "$VENV_PY" -m pip install --upgrade pip >/dev/null 2>&1 || true

            INSTALL_OK=0

            # 方案 A：离线
            if [ "$OFFLINE_ATTEMPTED" = "1" ]; then
                info "使用离线包安装依赖..."
                if "$VENV_PY" -m pip install \
                        --no-index --find-links="$WHEELS_DIR" \
                        -r "$REQ_TXT_LOCAL"; then
                    INSTALL_OK=1
                    ok "离线依赖安装成功"
                else
                    warn "离线依赖安装失败，改用 pip 在线安装"
                fi
            fi

            # 方案 B：pip 在线
            if [ "$INSTALL_OK" = "0" ] && [ -n "$REQ_TXT_LOCAL" ]; then
                info "使用 pip 在线安装依赖..."
                PIP_EXTRA=()
                [ -n "${PIP_INDEX_URL:-}" ] && PIP_EXTRA=(-i "$PIP_INDEX_URL")
                if "$VENV_PY" -m pip install "${PIP_EXTRA[@]}" -r "$REQ_TXT_LOCAL"; then
                    INSTALL_OK=1
                    ok "pip 在线安装成功"
                else
                    warn "pip 在线安装失败"
                fi
            fi

            # 方案 C：解压 wheels 到 ./wheels/，让用户手动
            if [ "$INSTALL_OK" = "0" ]; then
                warn "依赖安装失败，将解压 wheels 到 $INSTALL_DIR/wheels/ 供手动安装"
                if [ -n "${OFFLINE_ZIP:-}" ] && [ -f "$OFFLINE_ZIP" ]; then
                    mkdir -p "$INSTALL_DIR/wheels"
                    unzip -o "$OFFLINE_ZIP" -d "$INSTALL_DIR/wheels" >/dev/null 2>&1
                    find "$INSTALL_DIR/wheels" -mindepth 2 -name "*.whl" -exec mv -t "$INSTALL_DIR/wheels" {} + 2>/dev/null || true
                    cp "$REQ_TXT_LOCAL" "$INSTALL_DIR/wheels/requirements.txt" 2>/dev/null || true
                    echo "  → 手动安装：$INSTALL_DIR/venv/bin/pip install --no-index --find-links=$INSTALL_DIR/wheels -r $INSTALL_DIR/wheels/requirements.txt"
                fi
                DEPS_READY=0
            else
                DEPS_READY=1
            fi
        fi
    fi
fi

echo ""

# ============================================
# 8. 解压面板
# ============================================
info "解压面板到 $INSTALL_DIR..."
unzip -o "$PANEL_ZIP" -d "$INSTALL_DIR" >/dev/null
mkdir -p "$INSTALL_DIR/data"
ok "面板解压完成"

# ============================================
# 9. 版本一致性提示（可选）
# ============================================
if [ -n "$TAG" ] && [ "$TAG" != "latest" ]; then
    CODE_VER=""
    if [ -f "$INSTALL_DIR/backend/about_config.py" ]; then
        CODE_VER="$(grep -o 'PANEL_VERSION *= *"[^"]*"' "$INSTALL_DIR/backend/about_config.py" 2>/dev/null \
                   | sed 's/.*"\([^"]*\)".*/\1/' || true)"
    fi
    if [ -n "$CODE_VER" ] && [ "v$CODE_VER" != "$TAG" ] && [ "$CODE_VER" != "$TAG" ]; then
        warn "Release 标签（$TAG）与代码 PANEL_VERSION（$CODE_VER）不一致"
    fi
fi

# ============================================
# 10. 编辑 config.json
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
if [ -x "$INSTALL_DIR/venv/bin/python3" ]; then
    PY_CFG="$INSTALL_DIR/venv/bin/python3"
elif [ -x "$INSTALL_DIR/venv/bin/python" ]; then
    PY_CFG="$INSTALL_DIR/venv/bin/python"
elif [ -n "$PYTHON_BIN" ]; then
    PY_CFG="$PYTHON_BIN"
else
    PY_CFG=""
fi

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
# 11. 完成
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

if [ "$DEPS_READY" = "1" ] || [ -d "$INSTALL_DIR/venv" ]; then
    echo "启动命令："
    echo "  cd \"$INSTALL_DIR\" && ./init.sh"
else
    echo "启动命令（依赖未安装）："
    echo "  cd \"$INSTALL_DIR\""
    if [ -d "$INSTALL_DIR/wheels" ]; then
        echo "  # 先手动完成依赖安装（见上方提示）"
    fi
    echo "  ./init.sh"
    warn "依赖尚未完成，请参考上方输出手动安装后再启动。"
fi
hr