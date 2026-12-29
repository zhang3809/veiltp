#!/usr/bin/env bash
set -euo pipefail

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
