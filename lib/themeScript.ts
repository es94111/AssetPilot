export const lightFrameColor = '#b83d5d';
export const darkFrameColor = '#191416';
export const frameColorId = 'assetpilot-theme-color';

export const themeInitScript = `
(() => {
  let theme = 'system';
  try { theme = localStorage.getItem('theme') || theme; } catch {}
  const isDark = theme === 'dark'
    || (theme === 'system' && matchMedia('(prefers-color-scheme: dark)').matches);
  const root = document.documentElement;
  root.classList.toggle('dark-mode', isDark);
  root.style.colorScheme = isDark ? 'dark' : 'light';
  const color = isDark ? '${darkFrameColor}' : '${lightFrameColor}';
  document.getElementById('${frameColorId}')?.setAttribute('content', color);
})();`;
