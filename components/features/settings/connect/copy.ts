/**
 * 複製文字，真的成功才回傳 true。自己架站、用區網 http 打開時沒有 navigator.clipboard，改用舊的方法。
 * 權杖只顯示一次，說成「已複製」卻沒有複製到，就永遠拿不回來了。
 */
export async function copyText(text: string, field?: HTMLTextAreaElement | HTMLInputElement | null): Promise<boolean> {
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    if (!field) return false;
    field.focus();
    field.select();
    try {
      return document.execCommand('copy');
    } catch {
      return false;
    }
  }
}
