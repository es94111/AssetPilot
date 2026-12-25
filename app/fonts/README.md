# Web 字型來源

Barlow 用在英文、數字、標點與貨幣符號，中文接在後面用 Noto Sans TC。四個字重（400、500、600、700）來自 Google Fonts 的正體 TrueType 檔（Version 1.408）。重新產生時執行 `uv run --no-project --with 'fonttools[woff]==4.69.1' python tools/subset-barlow.py /path/to/Barlow`。指令對原檔做三件事：

- 只留英數、標點與貨幣符號，每個檔案約 19 KB。
- 數字預設就等寬，金額上下對得齊。需要不等寬時寫 `font-variant-numeric: proportional-nums`。
- Barlow 沒有 `₩`，用它自己的 W 加兩條橫線補上。

Barlow 的授權沒有保留字型名稱，修改後可以沿用原名。原檔的 SHA-256：

| 檔案 | SHA-256 |
| --- | --- |
| Barlow-Regular.ttf | `95aa02c7c43096e0dd44d787ba6216864a67157e402adab59b35572e0c1577ea` |
| Barlow-Medium.ttf | `f8906f762cb73dca441da034bc363b2d8e2e68bc10d5c05e58717646c20cc4b4` |
| Barlow-SemiBold.ttf | `86577cb32f8abe3673db53ca0f4221e6856751a4f6730c867e00f720f8bb1fc5` |
| Barlow-Bold.ttf | `84e6a4d61e7c3e21f3c50ea6a4f7e5303a3467864c038be6ea3759bab8d547f9` |

- [Barlow 原始檔](https://github.com/google/fonts/tree/main/ofl/barlow) · [SIL Open Font License](../../public/fonts/Barlow-OFL.txt)

Noto Sans TC 使用 Google Fonts 提交 `3be1884c48c3e45b52ecc725676a08f87776373e` 的原始可變字重檔。重新產生時執行 `uv run --no-project --with 'fonttools[woff]==4.69.1' python tools/subset-noto-sans-tc.py /path/to/NotoSansTC.ttf`，會產生：

- `NotoSansTC-UI.woff2`：網頁會顯示的字（註解裡的不算），一定會載入。新增介面文字後要重新產生。
- `tc/*.woff2` 與 `noto-sans-tc-more.css`：其餘常用字每 120 字一包，店名、備註用到時瀏覽器才下載。
- `mobile/assets/fonts/NotoSansTC.ttf`：App 用的可變字重檔，包含上面全部的字。

常用字表在 `tools/common-hanzi.txt`（6,337 字），由 Big5 常用字與 [googlefonts/nam-files](https://github.com/googlefonts/nam-files)（Apache-2.0）的字頻排序組成。更罕用的字由裝置字型補足。

- [Noto Sans TC 原始檔](https://github.com/google/fonts/tree/3be1884c48c3e45b52ecc725676a08f87776373e/ofl/notosanstc) · [SIL Open Font License](../../public/fonts/NotoSansTC-OFL.txt)
