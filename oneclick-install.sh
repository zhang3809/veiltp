#!/usr/bin/env bash
set -euo pipefail

# Self-contained embedded VeilTP source archive (tar.gz base64)
extract_embedded_source() {
  local dest="$1"
  mkdir -p "$dest"
  base64 -d <<'__VEILTP_PAYLOAD_EOF__' | tar -C "$dest" -xzf -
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
__VEILTP_PAYLOAD_EOF__
}


# ==============================================================================
# VeilTP One-Click VPS Installer & Manager
# Supports: Ubuntu / Debian / CentOS / Rocky / AlmaLinux / Fedora / Alpine
# Features:
#   - Domainless IP-direct TLS 1.3 camouflaged encrypted proxy
#   - Active-probe transparent relay fallback (anti-probing)
#   - Auto Go toolchain installation (zero third-party Go dependencies)
#   - Cross-compiles Windows / macOS / Linux client binaries ready for download
#   - Configures systemd service, firewall rules, TCP BBR, and veiltp-ctl
# ==============================================================================

GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

info()  { echo -e "${CYAN}[INFO]${NC} $*"; }
ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
fatal() { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  fatal "請使用 root 權限執行此腳本 (例如: sudo bash $0)"
fi

VEILTP_PORT="${VEILTP_PORT:-443}"
VEILTP_SNI="${VEILTP_SNI:-www.microsoft.com}"
VEILTP_PAD="${VEILTP_PAD:-64}"
VEILTP_ENABLE_BBR="${VEILTP_ENABLE_BBR:-1}"
INSTALL_BIN="/usr/local/bin/veiltp"
CTL_BIN="/usr/local/bin/veiltp-ctl"
CONF_DIR="/etc/veiltp"
CLIENT_OUT_DIR="${CONF_DIR}/clients"
ENV_FILE="${CONF_DIR}/veiltp.env"

# Interactive customization when running in an interactive terminal (unless -y passed)
NON_INTERACTIVE=0
for arg in "$@"; do
  [[ "$arg" == "-y" || "$arg" == "--yes" ]] && NON_INTERACTIVE=1
done

if [[ "$NON_INTERACTIVE" -eq 0 && -t 0 ]]; then
  echo -e "${CYAN}======================================================${NC}"
  echo -e "${CYAN}       VeilTP 無域名抗探測加密協議 - 一鍵安裝程式       ${NC}"
  echo -e "${CYAN}======================================================${NC}"
  read -r -p "請輸入監聽端口 [預設 ${VEILTP_PORT}]: " input_port || true
  [[ -n "${input_port:-}" ]] && VEILTP_PORT="$input_port"
  read -r -p "請輸入偽裝目標域名 (無需擁有該域名) [預設 ${VEILTP_SNI}]: " input_sni || true
  [[ -n "${input_sni:-}" ]] && VEILTP_SNI="$input_sni"
fi

# Validate port
if ! [[ "$VEILTP_PORT" =~ ^[0-9]+$ ]] || (( VEILTP_PORT < 1 || VEILTP_PORT > 65535 )); then
  fatal "無效的端口號: ${VEILTP_PORT}"
fi

# Detect CPU architecture
UNAME_M="$(uname -m)"
case "$UNAME_M" in
  x86_64|amd64) GO_ARCH="amd64" ;;
  aarch64|arm64) GO_ARCH="arm64" ;;
  *) fatal "不支援的 CPU 架構: ${UNAME_M}" ;;
esac

# Ensure basic utilities (curl, tar, ca-certificates)
install_base_deps() {
  if command -v curl >/dev/null 2>&1 && command -v tar >/dev/null 2>&1; then
    return
  fi
  info "正在安裝基礎依賴套件 (curl, tar, ca-certificates)..."
  if command -v apt-get >/dev/null 2>&1; then
     DEBIAN_FRONTEND=noninteractive apt-get update -qq
     DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl tar ca-certificates
  elif command -v dnf >/dev/null 2>&1; then
    dnf install -y -q curl tar ca-certificates
  elif command -v yum >/dev/null 2>&1; then
    yum install -y -q curl tar ca-certificates
  elif command -v apk >/dev/null 2>&1; then
    apk add --no-cache curl tar ca-certificates
  fi
}

# Ensure Go >= 1.22 is available
ensure_go() {
  export PATH="/usr/local/go/bin:${PATH}"
  if command -v go >/dev/null 2>&1; then
    local ver
    ver="$(go version | awk '{print $3}' | sed 's/^go//')"
    local major minor
    major="$(echo "$ver" | cut -d. -f1)"
    minor="$(echo "$ver" | cut -d. -f2)"
    if [[ "$major" -gt 1 ]] || { [[ "$major" -eq 1 ]] && [[ "$minor" -ge 22 ]]; }; then
      ok "偵測到 Go 環境: go${ver}"
      return
    fi
  fi

  local go_ver="1.23.6"
  local tarball="go${go_ver}.linux-${GO_ARCH}.tar.gz"
  info "正在下載並安裝官方 Go ${go_ver} (${GO_ARCH})..."
  curl -fsSL "https://go.dev/dl/${tarball}" -o "/tmp/${tarball}"
  rm -rf /usr/local/go
  tar -C /usr/local -xzf "/tmp/${tarball}"
  rm -f "/tmp/${tarball}"
  export PATH="/usr/local/go/bin:${PATH}"
  ok "Go 安裝完成: $(go version)"
}

# Prepare source directory (uses local repo or embedded payload function if bundled)
SRC_TMP="$(mktemp -d /tmp/veiltp-src.XXXXXX)"
cleanup() { rm -rf "$SRC_TMP"; }
trap cleanup EXIT

prepare_source() {
  if declare -F extract_embedded_source >/dev/null 2>&1; then
    info "正在解開內嵌協議原始碼..."
    extract_embedded_source "$SRC_TMP"
  else
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [[ ! -f "${SCRIPT_DIR}/go.mod" ]]; then
      fatal "找不到原始碼 go.mod，請在專案目錄執行或使用單文件版 oneclick-install.sh"
    fi
    cp -R "${SCRIPT_DIR}/." "$SRC_TMP/"
  fi
}

build_binaries() {
  info "正在編譯 VeilTP 核心程式 (零外部依賴)..."
  (
    cd "$SRC_TMP"
    CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o "$INSTALL_BIN" ./cmd/veiltp
    chmod 0755 "$INSTALL_BIN"

    mkdir -p "$CLIENT_OUT_DIR"
    info "正在交叉編譯多平台客戶端至 ${CLIENT_OUT_DIR} ..."
    CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -trimpath -ldflags="-s -w" \
      -o "${CLIENT_OUT_DIR}/veiltp-windows-amd64.exe" ./cmd/veiltp
    CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -trimpath -ldflags="-s -w" \
      -o "${CLIENT_OUT_DIR}/veiltp-macos-apple-silicon" ./cmd/veiltp
    CGO_ENABLED=0 GOOS=darwin GOARCH=amd64 go build -trimpath -ldflags="-s -w" \
      -o "${CLIENT_OUT_DIR}/veiltp-macos-intel" ./cmd/veiltp
    CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags="-s -w" \
      -o "${CLIENT_OUT_DIR}/veiltp-linux-amd64" ./cmd/veiltp
    chmod 0755 "${CLIENT_OUT_DIR}"/veiltp-*
  )
  ok "服務端與全平台客戶端編譯完成！"
}

detect_public_ip() {
  local ip=""
  for url in "https://api.ipify.org" "https://ipv4.icanhazip.com" "https://ifconfig.me/ip"; do
    ip="$(curl -4 -fsSL --max-time 4 "$url" 2>/dev/null | tr -d '[:space:]' || true)"
    if [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      echo "$ip"
      return
    fi
  done
  hostname -I 2>/dev/null | awk '{print $1}' || echo "YOUR_VPS_IP"
}

enable_bbr() {
  if [[ "$VEILTP_ENABLE_BBR" != "1" ]]; then
    return
  fi
  if sysctl net.ipv4.tcp_available_congestion_control 2>/dev/null | grep -qw bbr; then
    if ! sysctl net.ipv4.tcp_congestion_control 2>/dev/null | grep -qw bbr; then
      info "正在啟用 Linux TCP BBR 擁塞控制加速..."
      cat >/etc/sysctl.d/99-veiltp-bbr.conf <<'EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
      sysctl --system >/dev/null 2>&1 || true
    fi
    ok "TCP BBR 已啟用"
  fi
}

configure_firewall() {
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
    info "正在放行 UFW 防火牆端口 ${VEILTP_PORT}/tcp..."
    ufw allow "${VEILTP_PORT}/tcp" >/dev/null 2>&1 || true
  elif command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
    info "正在放行 firewalld 防火牆端口 ${VEILTP_PORT}/tcp..."
    firewall-cmd --permanent --add-port="${VEILTP_PORT}/tcp" >/dev/null 2>&1 || true
    firewall-cmd --reload >/dev/null 2>&1 || true
  fi
}

setup_config_and_service() {
  mkdir -p "$CONF_DIR"
  chmod 0700 "$CONF_DIR"

  local psk="${VEILTP_PSK:-}"
  if [[ -z "$psk" && -f "$ENV_FILE" ]]; then
    # Reuse existing PSK across upgrades unless overridden
    psk="$(grep '^VEILTP_PSK=' "$ENV_FILE" | cut -d= -f2- || true)"
  fi
  if [[ -z "$psk" ]]; then
    psk="$("$INSTALL_BIN" keygen)"
  fi

  local pub_ip
  pub_ip="$(detect_public_ip)"
  local fallback="${VEILTP_SNI}:443"
  local uri
  uri="$("$INSTALL_BIN" uri -server "${pub_ip}:${VEILTP_PORT}" -psk "$psk" -sni "$VEILTP_SNI" -pad "$VEILTP_PAD" -tag "VeilTP-${pub_ip}")"

  cat >"$ENV_FILE" <<EOF
VEILTP_PORT=${VEILTP_PORT}
VEILTP_PSK=${psk}
VEILTP_SNI=${VEILTP_SNI}
VEILTP_FALLBACK=${fallback}
VEILTP_PAD=${VEILTP_PAD}
VEILTP_PUBLIC_IP=${pub_ip}
VEILTP_URI='${uri}'
EOF
  chmod 0600 "$ENV_FILE"

  if command -v systemctl >/dev/null 2>&1; then
    cat >/etc/systemd/system/veiltp.service <<EOF
[Unit]
Description=VeilTP Camouflaged Encrypted Proxy Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
EnvironmentFile=${ENV_FILE}
ExecStart=${INSTALL_BIN} server -listen :\${VEILTP_PORT} -psk \${VEILTP_PSK} -fallback \${VEILTP_FALLBACK} -pad \${VEILTP_PAD}
Restart=always
RestartSec=3
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable --now veiltp.service
    ok "systemd 服務 veiltp.service 已啟動並設為開機自啟"
  else
    warn "未偵測到 systemd，請手動在背景啟動: ${INSTALL_BIN} server -listen :${VEILTP_PORT} -psk ${psk} -fallback ${fallback}"
  fi
}

install_ctl() {
  cat >"$CTL_BIN" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
ENV_FILE="/etc/veiltp/veiltp.env"
[[ -f "$ENV_FILE" ]] && source "$ENV_FILE"

case "${1:-info}" in
  info|link)
    echo "======================================================"
    echo " VeilTP 節點連線資訊"
    echo "======================================================"
    echo " 伺服器位址 : ${VEILTP_PUBLIC_IP:-UNKNOWN}:${VEILTP_PORT:-443}"
    echo " 偽裝域名   : ${VEILTP_SNI:-www.microsoft.com}"
    echo " 預共享金鑰 : ${VEILTP_PSK:-}"
    echo " 隨機填充   : 0~${VEILTP_PAD:-64} Bytes"
    echo "------------------------------------------------------"
    echo " 一鍵連線 URI:"
    echo " ${VEILTP_URI:-}"
    echo "------------------------------------------------------"
    echo " 客戶端啟動指令 (本地自動開啟 SOCKS5 + HTTP 代理於 127.0.0.1:10808):"
    echo " ./veiltp client -u \"${VEILTP_URI:-}\" -listen 127.0.0.1:10808"
    echo "------------------------------------------------------"
    echo " 已預編譯好的客戶端二進位檔位置 (可用 scp 下載回本地電腦):"
    echo "   Windows (64-bit)    : /etc/veiltp/clients/veiltp-windows-amd64.exe"
    echo "   macOS Apple Silicon : /etc/veiltp/clients/veiltp-macos-apple-silicon"
    echo "   macOS Intel         : /etc/veiltp/clients/veiltp-macos-intel"
    echo "   Linux (x86_64)      : /etc/veiltp/clients/veiltp-linux-amd64"
    echo "======================================================"
    ;;
  status)
    systemctl status veiltp.service --no-pager
    ;;
  logs)
    journalctl -u veiltp.service -n 50 -f
    ;;
  restart)
    systemctl restart veiltp.service
    echo "VeilTP 已重啟。"
    ;;
  rekey)
    NEW_PSK="$(/usr/local/bin/veiltp keygen)"
    NEW_URI="$(/usr/local/bin/veiltp uri -server "${VEILTP_PUBLIC_IP}:${VEILTP_PORT}" -psk "$NEW_PSK" -sni "$VEILTP_SNI" -pad "$VEILTP_PAD" -tag "VeilTP-${VEILTP_PUBLIC_IP}")"
    sed -i "s|^VEILTP_PSK=.*|VEILTP_PSK=${NEW_PSK}|" "$ENV_FILE"
    sed -i "s|^VEILTP_URI=.*|VEILTP_URI='${NEW_URI}'|" "$ENV_FILE"
    systemctl restart veiltp.service
    echo "已更換新金鑰並重啟服務！"
    "$0" info
    ;;
  uninstall)
    systemctl disable --now veiltp.service 2>/dev/null || true
    rm -f /etc/systemd/system/veiltp.service
    systemctl daemon-reload 2>/dev/null || true
    rm -rf /etc/veiltp /usr/local/bin/veiltp /usr/local/bin/veiltp-ctl /etc/sysctl.d/99-veiltp-bbr.conf
    echo "VeilTP 已完整解除安裝。"
    ;;
  *)
    echo "用法: veiltp-ctl {info|status|logs|restart|rekey|uninstall}"
    exit 1
    ;;
esac
EOF
  chmod 0755 "$CTL_BIN"
}

install_base_deps
ensure_go
prepare_source
build_binaries
enable_bbr
configure_firewall
setup_config_and_service
install_ctl

echo ""
ok "VeilTP 安裝與啟動成功！隨時可輸入 'veiltp-ctl info' 查看連線資訊。"
"$CTL_BIN" info
