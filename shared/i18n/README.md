# 共用繁體中文翻譯

Web 與 Flutter 共用 `app_zh_Hant_TW.arb` 的固定訊息鍵。顯示語系與原生標籤由
`locales.json` 定義。更動兩者後，執行 `npm run i18n:generate`。

產出包括 Web 字典與語系設定、Flutter 的訊息及 `gen-l10n` 資源，以及 Android 的語系宣告。
Flutter 需要額外的 `zh` 基礎資源，內容與繁體中文來源相同。請修改來源並重新生成。

## 只給一邊用的文字

`tools/i18n-usage.mjs` 會從程式找出每一條是誰在用：

- 只有一邊在用的標上 `"x-only": "web"` 或 `"x-only": "app"`，另一邊不會帶著它，下載的檔案比較小。
- 兩邊都沒有人用的會刪掉。

`npm run i18n:generate` 會先執行它，不用自己改標記。`npm run check:i18n` 發現標記不對或有沒人用的文字時會失敗。
用變數拼出來的鍵只認得開頭，所以開頭要夠長，例如 `ui.transfer.modules.${key}`。App 的鍵請寫完整。
