import McpSettingsClient from './McpSettingsClient';

/** 舊網址「已連接 AI 工具」。內容已經併進 AI 工具那一頁，打開時直接到清單。 */
export default function McpConnectionsClient() {
  return <McpSettingsClient showLinks />;
}
