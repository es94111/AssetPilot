// Package objectstore 存取 S3 相容的物件儲存，對應 lib/s3Storage.ts 與 lib/megaS4.ts。
//
// 端點可以由管理員填寫，所以每次建立連線都會先查出網域的所有位址，全部通過檢查才直接
// 連到其中一個。檢查和連線用的是同一次查詢結果，網域之後改指向內網也沒有用。
//
// 其他套件的測試不能連外網。把 core.Deps.HTTP 的 Transport 換成實作 Simulator 的替身，
// 就會由替身回應請求，也不查網域。
package objectstore
