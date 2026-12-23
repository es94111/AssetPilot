// 只載入模擬服務並保持執行，由 internal/station 的測試啟動。
import './offline.mjs';

setInterval(() => {}, 1000);
console.log('ready');
