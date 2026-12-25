export const PROGRAM_READY = 'assetpilot:ready';

/**
 * 網頁先看得到，程式晚一點才接手。這段時間裡選的、打的、按的，程式都不知道，接手後還會把欄位蓋回原本的值。
 * 這裡先記下來，等程式接手（layout 送出 PROGRAM_READY）再補送一次。放在 <head>，早於畫面出現。
 *
 * React 接手一個元素時，會在上面加 `__reactProps$…` 屬性，用它分辨。連結不用補，瀏覽器自己會換頁。
 * 伺服器直接產生的頁面（AI 工具的授權頁）也有這段程式，但沒有 React。它的表單寫明了 action，要交給瀏覽器送出。
 */
export const earlyInputScript = `
(() => {
  const LIMIT = 10000;
  const early = new Map();
  let pressed = null, ready = false, timer = 0;
  const propsOf = (el) => { for (const key in el) if (key.startsWith('__reactProps$')) return el[key]; };
  const isBox = (el) => el.type === 'checkbox' || el.type === 'radio';
  const send = (el, value) => {
    const props = propsOf(el);
    if (isBox(el)) {
      if (props.checked === undefined || props.checked === value) return;
      el.checked = !value;
      el.click();
      return;
    }
    if (props.value === undefined || String(props.value ?? '') === value) return;
    const caret = el === document.activeElement && el.tagName !== 'SELECT' && el.selectionStart !== null ? [el.selectionStart, el.selectionEnd] : null;
    el.value = value + ' '; // React 只在值和它記得的不同時才通知
    Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el), 'value').set.call(el, value);
    el.dispatchEvent(new Event(el.tagName === 'SELECT' ? 'change' : 'input', { bubbles: true }));
    if (caret) el.setSelectionRange(caret[0], caret[1]);
  };
  const step = () => {
    timer = 0;
    for (const [el, value] of early) {
      if (!el.isConnected) early.delete(el);
      else if (propsOf(el)) { early.delete(el); send(el, value); }
    }
    if (pressed && (!pressed.el.isConnected || performance.now() - pressed.at > LIMIT)) pressed = null;
    if (pressed && propsOf(pressed.el)) { const { el } = pressed; pressed = null; el.click(); }
    wait();
  };
  const wait = () => { if (ready && !timer && (early.size || pressed)) timer = setTimeout(step, 50); };
  const onValue = ({ target: el }) => {
    if (!(el instanceof HTMLInputElement && el.type !== 'file' || el instanceof HTMLSelectElement || el instanceof HTMLTextAreaElement)) return;
    if (propsOf(el)) early.delete(el);
    else { early.set(el, isBox(el) ? el.checked : el.value); wait(); }
  };
  addEventListener('input', onValue, true);
  addEventListener('change', onValue, true);
  addEventListener('click', (event) => {
    const el = event.target instanceof Element ? event.target.closest('button,[role="button"]:not([href])') : null;
    if (!el || el.disabled || el.form?.hasAttribute('action')) return;
    if (propsOf(el)) { pressed = null; return; }
    event.preventDefault(); // 表單的送出鈕，瀏覽器會把欄位放進網址
    pressed = { el, at: performance.now() };
    wait();
  }, true);
  addEventListener('${PROGRAM_READY}', () => { ready = true; queueMicrotask(step); }); // 馬上補，不讓別的操作插進來
})();`;
