/**
 * 複製文字，真的成功才回傳 true。自己架站、用區網 http 打開時沒有 navigator.clipboard，改用舊的方法。
 * 權杖只顯示一次，說成「已複製」卻沒有複製到，就永遠拿不回來了。
 * 畫面上有放這段文字的欄位就給 field，失敗時會先選起來；沒有就借一個看不見的來用。
 */
export async function copyText(text: string, field?: HTMLTextAreaElement | HTMLInputElement | null): Promise<boolean> {
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    if (field) return copyFrom(field);
    const before = document.activeElement as HTMLElement | null;
    const spare = Object.assign(document.createElement('textarea'), { value: text, readOnly: true });
    spare.className = 'sr-only';
    document.body.append(spare);
    try {
      return copyFrom(spare);
    } finally {
      spare.remove();
      before?.focus({ preventScroll: true });
    }
  }
}

function copyFrom(field: HTMLTextAreaElement | HTMLInputElement) {
  field.focus();
  field.select();
  try {
    return document.execCommand('copy');
  } catch {
    return false;
  }
}
