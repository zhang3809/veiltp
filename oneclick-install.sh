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
