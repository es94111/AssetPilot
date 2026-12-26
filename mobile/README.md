# AssetPilot 行動版（Flutter）

AssetPilot 資產管理系統的 Android 與 iOS App，以 Flutter 撰寫，透過現有 REST API 與後端溝通。

## 功能

底部導覽是**首頁 / 交易 / ＋ / 投資 / 更多**。首頁、＋（記一筆）和更多固定，中間兩格可以換成交易、帳戶、投資、預算或報表；偏好依登入帳號保存在本機。其他功能都在「更多」。

| 模組 | 功能 | 端點 |
|------|------|------|
| 登入 | Passkey 與已啟用的 Google 登入 | `auth/me`、`auth/logout`、`auth/google`、`auth/passkey` |
| 首頁 | 月份切換與回到本月、本月結餘與每天花費、總資產與走勢、花在哪裡、最近交易、接下來 7 天、投資、目標；可以自己排 | `home`、`net-worth`、`user/settings/home` |
| 記帳 | 列表（全部/收入/支出）、新增/編輯/刪除、轉帳、照片附件、已綁定發票明細 | `transactions`、`transactions/transfer`、`transactions/[txId]/attachments`、`invoices/[id]` |
| 帳戶 | 列表 + 新增/編輯/刪除，多幣別、類型、排除總資產 | `accounts` |
| 分類 | 父子兩層、顏色、收入/支出，CRUD | `categories` |
| 預算 | 月度/分類預算進度條（四段配色）、新增/刪除 | `budgets` |
| 固定收支 | 週期性收支列表、啟用切換、新增/刪除 | `recurring` |
| 股票 | 持股總覽（市值/損益/報酬率）、交易、股利、已實現損益、投資績效（可匯出 CSV 與 Excel） | `stocks`、`stock-transactions`、`stock-dividends`、`stock-realized`、`stock-performance` |
| 股票設定 | 手續費/證交稅率、股票狀態管理（下市/恢復追蹤）、定期定額（新增/編輯/啟用/刪除） | `stock-settings`、`stock-recurring`、`stocks/batch-price` |
| 報表 | 自訂區間 + 收入/支出，走勢、分類、和前一段比較、換算幣別、匯出 CSV、整年熱力圖 | `reports`、`reports/export` |
| 設定 | 顯示名稱、主題（淺/深/系統）、幣別、定期報表通知、帳號安全、登出 | `account/settings/*` |
| 標籤 | 新增、改名、停用、刪除與每個標籤的收支 | `tags` |
| 發票 | 載具同步、逐張確認、綁定或記成新的一筆、依品項分類 | `invoices/*` |
| 對帳 | 匯入 CSV／OFX、比對、補記、標示、歷次結果 | `reconciliation/*` |
| 年度月表 | 今年存下多少、每月收支、每月資產與負債，只看個人帳本 | `reports?include=infoBoard` |
| 匯入匯出 | 五種資料匯入 CSV、匯出 CSV 或 Excel，個人資料包（沒有加密），管理員的整站備份與還原、自動備份 | `*/import`、`*/export`、`account/data-bundle`、`database/*` |
| 連接 | 公開 API 權杖、Webhook、AI 工具 | `user/*` |
| 管理員 | 和網頁後台相同的所有分區：註冊、使用者、登入與操作紀錄、憑證、金鑰、寄信、報表寄送、AI 辨識、推播、照片、股價、時間 | `admin/*` |

> 只有兩件事仍會打開瀏覽器：新增 Passkey，以及用復原碼救回帳號。Passkey 綁在網站的網域，要在網站放上兩個平台的關聯檔才能在 App 內完成。

## 專案結構

```text
lib/
├── main.dart                 # 入口：初始化 + 載入主題
├── app.dart                  # MaterialApp + 主題 + AuthGate + 底部導覽 shell
├── api_client.dart           # 後端 API client（單例，Cookie 管理，多數端點）
├── api/                      # 之後新增的端點，一個功能一個檔案；上傳下載在 transport.dart
├── models.dart               # 資料模型（User/Account/Txn/Category/Budget/Stock…）
├── format.dart               # 金額/顏色格式化
├── widgets.dart              # AsyncView / EmptyState / toast 共用元件
├── google_auth.dart          # Google SSO（系統瀏覽器 + App Link 回呼）
├── passkey_auth.dart         # Passkey 登入（網頁 WebAuthn + auth-ticket 回呼）
├── files/                    # 讀 CSV、Big5 等文字檔
├── offline/                  # 離線草稿、首頁暫存、連線狀態
├── platform/                 # 原生功能：挑檔與存檔、通知、小工具、深層連結
├── ui/                       # 共用元件與圖表（說明在 ui/README.md）
└── screens/                  # 各功能畫面，一個功能一個資料夾
```

介面與系統訊息統一使用繁體中文。

## 開發

```bash
cd mobile
flutter pub get
flutter run            # 連上模擬器或實機後執行
flutter analyze        # 靜態檢查
flutter test           # widget 測試
flutter build apk      # 打包 release APK
```

## 連線到後端

App 固定連線正式後台 `https://asset.shao.one`（`lib/api_client.dart` 的 `defaultBaseUrl`）。
App 端不提供使用者自行修改後端位址，避免 OAuth／CSRF 設定不一致。

## 後續可擴充

- 在 App 內新增 Passkey、用復原碼救回帳號（需要網站先放上 Android 與 iPhone 的關聯檔）
