# Web 字型來源

Nunito 與 Quicksand 採用 Google Fonts 原始庫的正體可變字重 TrueType 檔，固定在提交 `5026800714d07231937d92eb4cceabf06e05d74e`。使用 FontTools 4.69.1 的 `woff2.compress(input, output, transform_tables=set())` 轉成 WOFF2，保留完整字元覆蓋、字形、字距與可變字重表，讓 Web 與 Docker 建置可直接載入本機字型。

- [Nunito 原始檔](https://github.com/google/fonts/tree/5026800714d07231937d92eb4cceabf06e05d74e/ofl/nunito) · [SIL Open Font License](../../public/fonts/Nunito-OFL.txt)
- [Quicksand 原始檔](https://github.com/google/fonts/tree/5026800714d07231937d92eb4cceabf06e05d74e/ofl/quicksand) · [SIL Open Font License](../../public/fonts/Quicksand-OFL.txt)

Noto Sans TC 使用 Google Fonts 提交 `3be1884c48c3e45b52ecc725676a08f87776373e` 的原始可變字重檔。重新產生時執行 `uv run --no-project --with 'fonttools[woff]==4.69.1' python tools/subset-noto-sans-tc.py /path/to/NotoSansTC.ttf`。指令保留程式與翻譯中的繁中字元，產生 Web 可變字重與 Flutter 的 400、500、700 字重。使用者自行輸入的罕用字由裝置字型補足。

- [Noto Sans TC 原始檔](https://github.com/google/fonts/tree/3be1884c48c3e45b52ecc725676a08f87776373e/ofl/notosanstc) · [SIL Open Font License](../../public/fonts/NotoSansTC-OFL.txt)
