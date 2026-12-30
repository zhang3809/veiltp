# VeilTP (Veil Tunnel Protocol)

一套從零實作、**無需域名（IP 直連）**、具備 **TLS 1.3 流量偽裝** 與 **主動探測透明回落（Active-Probe Fallback）** 的輕量級加密代理協議，附帶 Linux VPS 單文件一鍵部署腳本。

---

## 協議設計亮點

1. **無需域名，VPS IP 直連**：
   - 握手封包在線路上為 **100% 合法結構的 TLS 1.3 `ClientHello` / `ServerHello`**（包含真實 SNI 擴展、X25519 `key_share`、標準 Cipher Suites）。
   - 將經金鑰遮罩的時間戳放入 `ClientRandom`、將 `HMAC-SHA256` 認證標籤嵌入 32-byte `legacy_session_id`，對旁路流量分析（DPI）呈現完全均勻隨機位元組，無明文特徵。
2. **抗主動探測（類似 REALITY / ShadowTLS 透明回落）**：
   - 若探測器、掃描器或瀏覽器直接訪問 `https://<你的VPS_IP>:443`，因無法通過 PSK HMAC 或防重放快取（`ReplayCache`）驗證，服務端會**零修改地將原始 TCP 位元組透明轉發給真實偽裝網站**（預設 `www.microsoft.com:443`），探測者看到的是微軟官方真實 TLS 握手與憑證。
3. **前向安全（PFS）+ 抗長度指紋**：
   - 每次連線動態生成臨時 **X25519** 金鑰對，透過 **HKDF-SHA256** 派生雙向獨立的 **AES-256-GCM** 會話金鑰與單調遞增 Nonce。
   - 所有傳輸數據封裝於標準 TLS `0x17 0x03 0x03` (`Application Data`) 記錄層內，並對小封包自動注入 `0~64 Bytes` 隨機填充（Random Padding）以消除封包長度指紋。
4. **零外部依賴 + 單端口雙協議客戶端**：
   - 純 Go 標準庫實作（`go.mod` 零第三方套件），任何 VPS 1 秒極速編譯。
   - 本地客戶端在同一個端口（預設 `127.0.0.1:10808`）**自動識別 SOCKS5（含遠端 DNS 解析防洩漏）與 HTTP/HTTPS 代理**。

---

## 一鍵安裝部署（VPS 服務端）

### 方式一：單文件離線自解壓一鍵安裝（推薦，無需先上傳 GitHub）

只需將專案中的 [`oneclick-install.sh`](file:///home/antigravity/veiltp/oneclick-install.sh) 複製到你的 Linux VPS（支援 Ubuntu / Debian / CentOS / Rocky / Alpine），執行：

```bash
sudo bash oneclick-install.sh
```

若想全自動免互動安裝（或自訂端口與偽裝域名）：

```bash
sudo VEILTP_PORT=443 VEILTP_SNI=www.microsoft.com bash oneclick-install.sh -y
```

> 也可以直接在 VPS 執行以下一行指令全自動安裝：
> ```bash
> curl -fsSL https://raw.githubusercontent.com/zhang3809/veiltp/release/oneclick-install.sh | sudo bash -s -- -y
> ```

安裝完成後會自動：
- 編譯並啟動 `systemd` 背景服務（開機自啟、崩潰自動重啟）
- 自動開啟 Linux **TCP BBR** 擁塞控制加速並放行防火牆端口
- 自動在 VPS 的 `/etc/veiltp/clients/` 目錄下**交叉編譯好 Windows (`.exe`)、macOS (Apple Silicon / Intel)、Linux 客戶端**
- 輸出一鍵連線連結 `veil://<PSK>@<VPS_IP>:443?sni=www.microsoft.com&pad=64#...`

### VPS 日常管理指令 (`veiltp-ctl`)

```bash
veiltp-ctl info        # 查看連線資訊與 veil:// 一鍵連線字串
veiltp-ctl status      # 查看服務運行狀態
veiltp-ctl logs        # 查看即時日誌
veiltp-ctl rekey       # 一鍵更換全新 256-bit 金鑰並重啟
veiltp-ctl restart     # 重啟服務
veiltp-ctl uninstall   # 完整解除安裝並清理所有檔案
```

---

## 本地電腦連線方式（客戶端）

### 1. 從你的 VPS 直接下載預編譯好的客戶端

一鍵腳本已在你的 VPS 上預先編譯好各系統客戶端，在你的本地電腦打開終端機（Windows PowerShell 或 macOS/Linux Terminal）用 `scp` 下載即可：

- **Windows (PowerShell)**:
  ```powershell
  scp root@<你的VPS_IP>:/etc/veiltp/clients/veiltp-windows-amd64.exe .\veiltp.exe
  .\veiltp.exe client -u "veil://你的連線字串" -listen 127.0.0.1:10808
  ```

- **macOS (Apple Silicon M1/M2/M3/M4)**:
  ```bash
  scp root@<你的VPS_IP>:/etc/veiltp/clients/veiltp-macos-apple-silicon ./veiltp
  chmod +x ./veiltp
  ./veiltp client -u "veil://你的連線字串" -listen 127.0.0.1:10808
  ```

- **Linux**:
  ```bash
  scp root@<你的VPS_IP>:/etc/veiltp/clients/veiltp-linux-amd64 ./veiltp
  chmod +x ./veiltp
  ./veiltp client -u "veil://你的連線字串" -listen 127.0.0.1:10808
  ```

### 2. 設定系統或瀏覽器代理

客戶端啟動後，`127.0.0.1:10808` **同時支援 SOCKS5 與 HTTP/HTTPS 代理**：
- **Windows / macOS 系統代理**：將 HTTP / HTTPS 或 SOCKS 代理設為 `127.0.0.1`，端口 `10808`。
- **瀏覽器擴充功能（SwitchyOmega / ZeroOmega）**：協議選 `SOCKS5`（推薦，自動由 VPS 解析 DNS）或 `HTTP`，伺服器 `127.0.0.1`，端口 `10808`。
- **終端機測試**：
  ```bash
  curl -x socks5h://127.0.0.1:10808 https://api.ipify.org
  ```
