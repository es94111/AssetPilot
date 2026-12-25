/**
 * 畫面第一次出現以前就決定天空的時段，不會先閃一下白天。登入以前沒有帳本時區，用裝置的時間。
 * 放在天空元素裡的第一個位置執行，授權頁（server/internal/web/pages/authorize.html）有一份相同的。
 * 時間要和 tokens.json 一樣，tests/lib/entrySky.test.ts 會檢查。
 */
export const entrySkyScript = "(()=>{const d=new Date,h=d.getHours()+d.getMinutes()/60;document.currentScript.parentElement.dataset.sky=document.documentElement.classList.contains('dark-mode')||h<5||h>=18.5?'night':h<8?'dawn':h<16.5?'day':'dusk'})()";
