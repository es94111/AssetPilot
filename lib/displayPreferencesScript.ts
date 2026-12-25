// 和 displayPreferences.ts 分開：layout 在建置時就要拿到這段文字，不能放在 'use client' 的檔案裡。
export const HIDE_KEY = 'assetpilot.hide-amounts';
export const GAIN_KEY = 'assetpilot.gain-color';

/** 放在 <head>，早於第一次畫面執行，隱藏金額時才不會閃出數字。 */
export const displayPreferencesInitScript = `
(() => {
  const root = document.documentElement;
  try {
    if (localStorage.getItem('${HIDE_KEY}') === '1') root.dataset.amounts = 'hidden';
    if (localStorage.getItem('${GAIN_KEY}') === 'green') root.dataset.gain = 'green';
  } catch {}
})();`;
