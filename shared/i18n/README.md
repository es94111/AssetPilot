# 共用繁體中文翻譯

Web 與 Flutter 共用 `app_zh_Hant_TW.arb` 的固定訊息鍵。顯示語系與原生標籤由
`locales.json` 定義。更動兩者後，執行 `npm run i18n:generate`。

產出包括 Web 字典與語系設定、Flutter 的訊息及 `gen-l10n` 資源，以及 Android 的語系宣告。
Flutter 需要額外的 `zh` 基礎資源，內容與繁體中文來源相同。請修改來源並重新生成。
