# bookstack-baremetal-to-docker
# BookStack 從裸機遷移備份至 Docker 容器環境

本專案提供自動化腳本，協助將原生安裝（Bare-metal）的 BookStack 資料與資料庫，透過 SSH 同步備份至 Docker 容器環境，同時支援初次遷移與日常定時備援。

> **⚠️ 映像檔說明**：本專案腳本與目錄結構專為 **LinuxServer.io 維護的 BookStack 映像檔（`lscr.io/linuxserver/bookstack`）** 設計，不適用於其他非標準目錄結構之映像檔。

---

## 📋 前置需求
* **Docker 主機**：已經建立好 BookStack（**必須使用 LinuxServer.io 映像檔**）和 MariaDB 容器。
* **SSH 免密碼登入**：Docker 主機對舊的 BookStack 伺服器執行 SSH 免密碼設定（`ssh-copy-id`）。
* **BookStack 版本**：建議新舊環境的 BookStack 版本保持一致，避免資料庫結構衝突。

---

## 📂 目錄路徑對照表（Docker vs 裸機原生環境）

由於 LinuxServer.io 映像檔將設定與資料集中掛載於容器內的 `/config` 目錄（對應至宿主機的 Docker Volume 路徑，如 `/var/lib/docker/volumes/bookstack`），以下列出新舊環境的檔案路徑對應關係供參考：

| LinuxServer.io 容器路徑（`/config/...`） | 裸機原生安裝路徑（`/var/www/html/bookstack/...`） | 說明 |
| :--- | :--- | :--- |
| `/config/www/.env` | `.env` | 環境變數與 `APP_KEY` 設定檔 |
| `/config/log/bookstack/laravel.log` | `storage/logs/laravel.log` | 系統運作與錯誤日誌 |
| `/config/backups/` | `storage/backups/` | 系統內建備份存放目錄 |
| `/config/www/files/` | `storage/uploads/files/` | 頁面附件檔案 |
| `/config/www/images/` | `storage/uploads/images/` | 頁面內文圖片 |
| `/config/www/themes/` | `themes/` | 自訂佈景主題目錄 |
| `/config/www/uploads/` | `public/uploads/` | 公開上傳檔案（如網站 Logo、頭像） |

---

## 🚀 遷移與備份步驟

### 1. 下載腳本並賦予執行權限
將 `sync_bookstack.sh` 下載至 Docker 主機（建議放置於 `/root/` 或專屬腳本目錄），並賦予執行權限：
```bash
chmod +x /root/sync_bookstack.sh
```

### 2. 修改腳本中的伺服器設定
編輯 `sync_bookstack.sh`，依照你的實際環境修改以下變數：
```bash
# === Source Configuration (Old Server 10.0.0.3) ===
SRC_HOST="root@10.0.0.3"
SRC_DIR="/var/www/html/bookstack"
SRC_DB_USER="bookstackuser"
SRC_DB_PASS="bookstackpass"
SRC_DB_NAME="bookstackdb"
OLD_URL="https://example.com"

# === Destination Configuration (New Docker Host) ===
DEST_DIR="/var/lib/docker/volumes/bookstack"
BK_CONTAINER="bookstack"
DB_CONTAINER="mariadb"
DEST_DB_HOST="192.168.0.245:3306"
DEST_DB_USER="bookstackuser"
DEST_DB_PASS="bookstackpass"
DEST_DB_NAME="bookstackdb"
NEW_URL="http://192.168.0"
```

### 3. 設定 `.env` 環境變數同步（初次遷移 vs 日常備份）
* **若是從零開始初次遷移**：請將腳本中以下 `.env` 同步與替換的**註解（`#`）移除**，以便將舊主機的 `APP_KEY` 與設定帶入新環境並自動替換資料庫連線資訊。
* **若已完成初次遷移（後續日常定時備份）**：請**保留這些註解（或重新加上 `#`）**，後續同步時便不需重複覆蓋 `.env`，避免影響新環境的設定。

```bash
# rsync -avz --chown="\$TARGET_UID:\(TARGET_GID" "\)SRC_HOST:\(SRC_DIR/.env" "\)DEST_DIR/www/.env"
# sed -i "s|^APP_URL=.*|APP_URL=\(NEW_URL\vert{}" "\)DEST_DIR/www/.env"
# sed -i "s|^DB_HOST=.*|DB_HOST=\(DEST_DB_HOST\vert{}" "\)DEST_DIR/www/.env"
# sed -i "s|^DB_DATABASE=.*|DB_DATABASE=\(DEST_DB_NAME\vert{}" "\)DEST_DIR/www/.env"
# sed -i "s|^DB_USERNAME=.*|DB_USERNAME=\(DEST_DB_USER\vert{}" "\)DEST_DIR/www/.env"
# sed -i "s|^DB_PASSWORD=.*|DB_PASSWORD=\(DEST_DB_PASS\vert{}" "\)DEST_DIR/www/.env"
# chown "\$TARGET_UID:\(TARGET_GID" "\)DEST_DIR/www/.env"
```

### 4. 手動執行測試
執行腳本確認資料與資料庫皆能正常匯入 Docker 容器，且網頁可正常開啟：
```bash
/root/sync_bookstack.sh
```

---

## ⏰ 設定 Crontab 每天自動備份

確認手動執行無誤（且已將步驟 3 的 `.env` 區塊重新註解）後，可透過 `crontab` 設定每天定時自動同步。

1. **開啟排程編輯器**：
   ```bash
   crontab -e
   ```

2. **加入排程指令**（以下範例設定為**每天凌晨 03:00** 自動執行一次，並將執行紀錄寫入 log 檔方便日後排查）：
   ```cron
   0 3 * * * /root/sync_bookstack.sh >> /var/log/sync_bookstack.log 2>&1
   ```
   *(註：請將 `/root/sync_bookstack.sh` 替換為你實際存放腳本的絕對路徑)*
