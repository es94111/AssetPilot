/** 俯視的小飛機，金色翅膀和標誌上那對一樣。畫在 48×48 的格子裡，中心 (24,24)，機頭朝右。 */
export function Plane() {
  const shade = 'color-mix(in srgb, var(--plane-wing), var(--plane-line) 14%)';
  return (
    <g stroke="var(--plane-line)" strokeWidth="2.2" strokeLinejoin="round" strokeLinecap="round">
      <path d="M10.6 21.8 6.8 14.6H3.6L5.6 24 3.6 33.4H6.8L10.6 26.2Z" fill="var(--plane-wing)" />
      <path d="M30 21.2 18.8 4.2H13.8L18.4 21.2Z" fill="var(--plane-wing)" />
      <path d="M30 26.8 18.8 43.8H13.8L18.4 26.8Z" fill={shade} />
      <path d="M4.4 24C4.4 21.7 6.2 20.3 8.8 20.3H33.2C39.8 20.3 45.2 22.1 45.2 24S39.8 27.7 33.2 27.7H8.8C6.2 27.7 4.4 26.3 4.4 24Z" fill="var(--plane-body)" />
      <path d="M36.2 21.7C37.6 23 37.6 25 36.2 26.3" fill="none" strokeWidth="1.9" />
      <path d="M13 24H29" strokeWidth="1.4" strokeDasharray="0.1 4" opacity=".6" fill="none" />
    </g>
  );
}
