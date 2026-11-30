# Web 字型來源

Nunito 與 Quicksand 採用 Google Fonts 原始庫的正體可變字重 TrueType 檔，固定在提交 `5026800714d07231937d92eb4cceabf06e05d74e`。使用 FontTools 4.69.1 的 `woff2.compress(input, output, transform_tables=set())` 轉成 WOFF2，保留完整字元覆蓋、字形、字距與可變字重表，讓 Web 與 Docker 建置可直接載入本機字型。

- [Nunito 原始檔](https://github.com/google/fonts/tree/5026800714d07231937d92eb4cceabf06e05d74e/ofl/nunito) · [SIL Open Font License](../../public/fonts/Nunito-OFL.txt)
- [Quicksand 原始檔](https://github.com/google/fonts/tree/5026800714d07231937d92eb4cceabf06e05d74e/ofl/quicksand) · [SIL Open Font License](../../public/fonts/Quicksand-OFL.txt)
