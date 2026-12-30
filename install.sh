#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# VeilTP + Mobile REALITY Dual-Engine One-Click VPS Installer
# Supports: Ubuntu / Debian / CentOS / Rocky / AlmaLinux / Fedora / Alpine
#
# Deploys:
#   1. Mobile & Universal App Engine (Port 443):
#      VLESS + XTLS-Vision + REALITY (Domainless IP-Direct, Active-Probe Proof)
#      -> 1-click import link (vless://) + Terminal QR Code for Android / iOS / PC
#         (v2rayNG, Karing, NekoBox, Sing-box, Shadowrocket, v2rayN, Clash Meta)
#   2. Custom VeilTP Engine (Port 8443):
#      Custom Go TLS 1.3 camouflaged tunnel + pre-built desktop clients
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

MOBILE_PORT="${MOBILE_PORT:-443}"
VEILTP_PORT="${VEILTP_PORT:-8443}"
VEILTP_SNI="${VEILTP_SNI:-www.microsoft.com}"
VEILTP_PAD="${VEILTP_PAD:-64}"
VEILTP_ENABLE_BBR="${VEILTP_ENABLE_BBR:-1}"

INSTALL_BIN="/usr/local/bin/veiltp"
XRAY_BIN="/usr/local/bin/xray"
XRAY_SHARE_DIR="/usr/local/share/xray"
CTL_BIN="/usr/local/bin/veiltp-ctl"
CONF_DIR="/etc/veiltp"
CLIENT_OUT_DIR="${CONF_DIR}/clients"
ENV_FILE="${CONF_DIR}/veiltp.env"
LINKS_FILE="${CONF_DIR}/links.sh"
XRAY_CONF="${CONF_DIR}/xray-reality.json"

NON_INTERACTIVE=0
for arg in "$@"; do
  [[ "$arg" == "-y" || "$arg" == "--yes" ]] && NON_INTERACTIVE=1
done

if [[ "$NON_INTERACTIVE" -eq 0 && -t 0 ]]; then
  echo -e "${CYAN}======================================================${NC}"
  echo -e "${CYAN}   VeilTP 手機/電腦雙引擎無域名一鍵安裝程式 (REALITY)   ${NC}"
  echo -e "${CYAN}======================================================${NC}"
  read -r -p "請輸入手機通用協議 (VLESS+REALITY) 端口 [預設 ${MOBILE_PORT}]: " input_mport || true
  [[ -n "${input_mport:-}" ]] && MOBILE_PORT="$input_mport"
  read -r -p "請輸入偽裝目標域名 (無需擁有該域名) [預設 ${VEILTP_SNI}]: " input_sni || true
  [[ -n "${input_sni:-}" ]] && VEILTP_SNI="$input_sni"
fi

if [[ "$MOBILE_PORT" == "$VEILTP_PORT" ]]; then
  VEILTP_PORT="8443"
  [[ "$MOBILE_PORT" == "8443" ]] && VEILTP_PORT="9443"
fi

UNAME_M="$(uname -m)"
case "$UNAME_M" in
  x86_64|amd64)
    GO_ARCH="amd64"
    XRAY_ARCH="64"
    ;;
  aarch64|arm64)
    GO_ARCH="arm64"
    XRAY_ARCH="arm64-v8a"
    ;;
  *)
    fatal "不支援的 CPU 架構: ${UNAME_M}"
    ;;
esac

install_base_deps() {
  info "正在檢查並安裝必要套件 (curl, tar, unzip, qrencode, ca-certificates)..."
  if command -v apt-get >/dev/null 2>&1; then
    DEBIAN_FRONTEND=noninteractive apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl tar unzip qrencode ca-certificates
  elif command -v dnf >/dev/null 2>&1; then
    dnf install -y -q curl tar unzip qrencode ca-certificates || dnf install -y -q curl tar unzip ca-certificates
  elif command -v yum >/dev/null 2>&1; then
    yum install -y -q curl tar unzip qrencode ca-certificates || yum install -y -q curl tar unzip ca-certificates
  elif command -v apk >/dev/null 2>&1; then
    apk add --no-cache curl tar unzip libqrencode-tools ca-certificates || apk add --no-cache curl tar unzip ca-certificates
  fi
}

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

install_xray_core() {
  if [[ -x "$XRAY_BIN" ]]; then
    ok "偵測到 Xray REALITY 引擎已安裝: $("$XRAY_BIN" version | head -n 1)"
    return
  fi
  local zip_name="Xray-linux-${XRAY_ARCH}.zip"
  local tmp_zip="/tmp/${zip_name}"
  local tmp_dir
  tmp_dir="$(mktemp -d /tmp/xray-dl.XXXXXX)"
  info "正在下載手機相容引擎 Xray-core (${zip_name})..."
  curl -fL --retry 3 "https://github.com/XTLS/Xray-core/releases/latest/download/${zip_name}" -o "$tmp_zip"
  unzip -qo "$tmp_zip" -d "$tmp_dir"
  install -m 0755 "${tmp_dir}/xray" "$XRAY_BIN"
  mkdir -p "$XRAY_SHARE_DIR"
  [[ -f "${tmp_dir}/geoip.dat" ]] && install -m 0644 "${tmp_dir}/geoip.dat" "${XRAY_SHARE_DIR}/geoip.dat"
  [[ -f "${tmp_dir}/geosite.dat" ]] && install -m 0644 "${tmp_dir}/geosite.dat" "${XRAY_SHARE_DIR}/geosite.dat"
  rm -rf "$tmp_zip" "$tmp_dir"
  ok "Xray REALITY 引擎安裝完成！"
}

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
  info "正在編譯 VeilTP 核心與金鑰生成器..."
  (
    cd "$SRC_TMP"
    CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o "$INSTALL_BIN" ./cmd/veiltp
    chmod 0755 "$INSTALL_BIN"

    mkdir -p "$CLIENT_OUT_DIR"
    CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -trimpath -ldflags="-s -w" \
      -o "${CLIENT_OUT_DIR}/veiltp-windows-amd64.exe" ./cmd/veiltp
    CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -trimpath -ldflags="-s -w" \
      -o "${CLIENT_OUT_DIR}/veiltp-macos-apple-silicon" ./cmd/veiltp
    CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags="-s -w" \
      -o "${CLIENT_OUT_DIR}/veiltp-linux-amd64" ./cmd/veiltp
    chmod 0755 "${CLIENT_OUT_DIR}"/veiltp-*
  )
  ok "核心編譯完成！"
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
      cat >/etc/sysctl.d/99-veiltp-bbr.conf <<'EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
      sysctl --system >/dev/null 2>&1 || true
    fi
    ok "TCP BBR 網路加速已啟用"
  fi
}

configure_firewall() {
  for p in "$MOBILE_PORT" "$VEILTP_PORT"; do
    if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
      ufw allow "${p}/tcp" >/dev/null 2>&1 || true
    elif command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
      firewall-cmd --permanent --add-port="${p}/tcp" >/dev/null 2>&1 || true
    fi
  done
  if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
    firewall-cmd --reload >/dev/null 2>&1 || true
  fi
}

write_xray_config() {
  local port="$1" uuid="$2" sni="$3" priv="$4" sid="$5"
  cat >"$XRAY_CONF" <<EOF
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "listen": "0.0.0.0",
      "port": ${port},
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "${uuid}",
            "flow": "xtls-rprx-vision"
          }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "${sni}:443",
          "xver": 0,
          "serverNames": [
            "${sni}"
          ],
          "privateKey": "${priv}",
          "shortIds": [
            "${sid}"
          ]
        }
      },
      "sniffing": {
        "enabled": true,
        "destOverride": [
          "http",
          "tls",
          "quic"
        ],
        "routeOnly": true
      }
    }
  ],
  "outbounds": [
    {
      "protocol": "freedom",
      "tag": "direct"
    },
    {
      "protocol": "blackhole",
      "tag": "block"
    }
  ]
}
EOF
  chmod 0600 "$XRAY_CONF"
  "$XRAY_BIN" run -test -config "$XRAY_CONF" >/dev/null
}

setup_config_and_services() {
  mkdir -p "$CONF_DIR"
  chmod 0700 "$CONF_DIR"

  # Stop previous services briefly so port 443 transition has zero bind conflict
  if command -v systemctl >/dev/null 2>&1; then
    systemctl stop veiltp.service 2>/dev/null || true
    systemctl stop veiltp-reality.service 2>/dev/null || true
  fi

  local psk="" r_uuid="" r_priv="" r_pub="" r_sid=""
  if [[ -f "$ENV_FILE" ]]; then
    psk="$(grep '^VEILTP_PSK=' "$ENV_FILE" | cut -d= -f2- | tr -d "'" || true)"
    r_uuid="$(grep '^REALITY_UUID=' "$ENV_FILE" | cut -d= -f2- | tr -d "'" || true)"
    r_priv="$(grep '^REALITY_PRIVATE_KEY=' "$ENV_FILE" | cut -d= -f2- | tr -d "'" || true)"
    r_pub="$(grep '^REALITY_PUBLIC_KEY=' "$ENV_FILE" | cut -d= -f2- | tr -d "'" || true)"
    r_sid="$(grep '^REALITY_SHORT_ID=' "$ENV_FILE" | cut -d= -f2- | tr -d "'" || true)"
  fi

  [[ -z "$psk" ]] && psk="$("$INSTALL_BIN" keygen)"

  if [[ -z "$r_uuid" || -z "$r_priv" || -z "$r_pub" || -z "$r_sid" ]]; then
    eval "$("$INSTALL_BIN" reality-keygen)"
    r_uuid="$REALITY_UUID"
    r_priv="$REALITY_PRIVATE_KEY"
    r_pub="$REALITY_PUBLIC_KEY"
    r_sid="$REALITY_SHORT_ID"
  fi

  local pub_ip
  pub_ip="$(detect_public_ip)"
  local fallback="${VEILTP_SNI}:443"

  write_xray_config "$MOBILE_PORT" "$r_uuid" "$VEILTP_SNI" "$r_priv" "$r_sid"

  local vless_uri="vless://${r_uuid}@${pub_ip}:${MOBILE_PORT}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=${VEILTP_SNI}&fp=chrome&pbk=${r_pub}&sid=${r_sid}&type=tcp&headerType=none#REALITY-${pub_ip}"
  local veil_uri
  veil_uri="$("$INSTALL_BIN" uri -server "${pub_ip}:${VEILTP_PORT}" -psk "$psk" -sni "$VEILTP_SNI" -pad "$VEILTP_PAD" -tag "VeilTP-${pub_ip}")"

  cat >"$ENV_FILE" <<EOF
MOBILE_PORT=${MOBILE_PORT}
VEILTP_PORT=${VEILTP_PORT}
VEILTP_PSK=${psk}
VEILTP_SNI=${VEILTP_SNI}
VEILTP_FALLBACK=${fallback}
VEILTP_PAD=${VEILTP_PAD}
VEILTP_PUBLIC_IP=${pub_ip}
REALITY_UUID=${r_uuid}
REALITY_PRIVATE_KEY=${r_priv}
REALITY_PUBLIC_KEY=${r_pub}
REALITY_SHORT_ID=${r_sid}
EOF
  chmod 0600 "$ENV_FILE"

  cat >"$LINKS_FILE" <<EOF
VLESS_URI='${vless_uri}'
VEILTP_URI='${veil_uri}'
EOF
  chmod 0600 "$LINKS_FILE"

  if command -v systemctl >/dev/null 2>&1; then
    cat >/etc/systemd/system/veiltp-reality.service <<EOF
[Unit]
Description=VeilTP Mobile Compatible VLESS-XTLS-REALITY Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
Environment="XRAY_LOCATION_ASSET=${XRAY_SHARE_DIR}"
ExecStart=${XRAY_BIN} run -config ${XRAY_CONF}
Restart=always
RestartSec=3
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF

    cat >/etc/systemd/system/veiltp.service <<EOF
[Unit]
Description=VeilTP Custom Camouflaged Proxy Server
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
    systemctl enable --now veiltp-reality.service
    systemctl enable --now veiltp.service
    ok "手機通用 REALITY 服務 (端口 ${MOBILE_PORT}) 與自定義 VeilTP 服務 (端口 ${VEILTP_PORT}) 皆已啟動！"
  fi
}

install_ctl() {
  cat >"$CTL_BIN" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
ENV_FILE="/etc/veiltp/veiltp.env"
LINKS_FILE="/etc/veiltp/links.sh"
[[ -f "$ENV_FILE" ]] && source "$ENV_FILE"
[[ -f "$LINKS_FILE" ]] && source "$LINKS_FILE"

case "${1:-info}" in
  info|link|qr)
    echo "======================================================"
    echo " 手機 / 電腦一鍵連線資訊 (VLESS + XTLS-Vision + REALITY)"
    echo " 支援 App: v2rayNG (安卓) / Karing / NekoBox / Shadowrocket / Sing-box"
    echo "======================================================"
    echo " 伺服器 IP  : ${VEILTP_PUBLIC_IP:-UNKNOWN}"
    echo " 端口       : ${MOBILE_PORT:-443}"
    echo " UUID       : ${REALITY_UUID:-}"
    echo " PublicKey  : ${REALITY_PUBLIC_KEY:-}"
    echo " ShortId    : ${REALITY_SHORT_ID:-}"
    echo " SNI 偽裝   : ${VEILTP_SNI:-www.microsoft.com}"
    echo "------------------------------------------------------"
    echo " 【請長按複製下方整行 vless:// 連結，打開 v2rayNG 點右上角 + 號 -> 從剪貼簿匯入】："
    echo ""
    echo "${VLESS_URI:-}"
    echo ""
    if command -v qrencode >/dev/null 2>&1 && [[ -n "${VLESS_URI:-}" ]]; then
      echo "------------------------------------------------------"
      echo " 手機掃描二維碼直接匯入："
      qrencode -t ANSIUTF8 "${VLESS_URI}"
    fi
    echo "------------------------------------------------------"
    echo " [備用] 自定義 VeilTP 桌面端協議 (端口 ${VEILTP_PORT:-8443}):"
    echo " ${VEILTP_URI:-}"
    echo "======================================================"
    ;;
  status)
    systemctl status veiltp-reality.service veiltp.service --no-pager
    ;;
  logs)
    journalctl -u veiltp-reality.service -u veiltp.service -n 50 -f
    ;;
  restart)
    systemctl restart veiltp-reality.service veiltp.service
    echo "所有代理服務已重啟。"
    ;;
  uninstall)
    systemctl disable --now veiltp-reality.service veiltp.service 2>/dev/null || true
    rm -f /etc/systemd/system/veiltp-reality.service /etc/systemd/system/veiltp.service
    systemctl daemon-reload 2>/dev/null || true
    rm -rf /etc/veiltp /usr/local/bin/veiltp /usr/local/bin/xray /usr/local/share/xray /usr/local/bin/veiltp-ctl /etc/sysctl.d/99-veiltp-bbr.conf
    echo "已完整解除安裝。"
    ;;
  *)
    echo "用法: veiltp-ctl {info|qr|status|logs|restart|uninstall}"
    exit 1
    ;;
esac
EOF
  chmod 0755 "$CTL_BIN"
}

install_base_deps
ensure_go
install_xray_core
prepare_source
build_binaries
enable_bbr
configure_firewall
setup_config_and_services
install_ctl

echo ""
ok "安裝與升級成功！隨時可輸入 'veiltp-ctl info' 查看連結與二維碼。"
"$CTL_BIN" info
