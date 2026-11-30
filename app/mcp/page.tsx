import type { Metadata } from 'next';
import { LegalDocument, type LegalDocumentContent } from '@/components/public/LegalDocument';

export const metadata: Metadata = {
  title: 'MCP 與 OAuth — AssetPilot',
  description: 'AssetPilot MCP 端點、OAuth 探索、客戶端註冊與個別憑證權限。',
};

const content: LegalDocumentContent = {
  title: 'AssetPilot MCP / OAuth',
  subtitle: '供 ChatGPT、Codex 與其他 MCP 客戶端使用的連線與授權說明。',
  icon: 'plug',
  heroClass: 'bg-gradient-to-br from-indigo-700 via-violet-700 to-slate-900',
  tocTitle: '連線文件',
  updatedLabel: '更新日期：2026 年 11 月 30 日 · MCP Authorization 2025-11-25',
  links: [
    { href: '/', icon: 'house', label: '首頁' },
    { href: '/settings/mcp', icon: 'settings', label: '登入後管理 MCP' },
    { href: '/privacy', icon: 'shield-check', label: '隱私權政策' },
  ],
  sections: [
    {
      icon: 'link',
      title: '連線設定',
      blocks: [
        { type: 'p', text: 'MCP 的 Streamable HTTP 端點為本站的 /api/mcp。所有 MCP 請求都必須使用 Authorization: Bearer 存取權杖。' },
        {
          type: 'ul',
          items: [
            'OAuth scope：mcp:read',
            '新連線及新建權杖預設為唯讀。查詢預設使用個人帳本，也可選擇使用者有權存取的共享帳本。',
            '可為個別 OAuth 連線或個人存取權杖開啟「允許建立」，授權新增交易與信用卡還款，仍須符合帳本角色權限。',
            '「允許更新備註」可獨立開啟，授權修改既有交易的備註。MCP 工具無刪除功能。',
            '舊有 AssetPilot MCP PAT 仍可供一般 MCP client 使用；OpenAI plugin 使用 OAuth 2.1',
          ],
        },
      ],
    },
    {
      icon: 'compass',
      title: 'OAuth 探索',
      blocks: [
        {
          type: 'ul',
          items: [
            'Protected Resource Metadata：/.well-known/oauth-protected-resource/api/mcp',
            'Authorization Server Metadata：/.well-known/oauth-authorization-server',
            'Dynamic Client Registration：/api/oauth/register',
            'Authorization endpoint：/oauth/authorize',
            'Token endpoint：/api/oauth/token',
            'Revocation endpoint：/api/oauth/revoke',
          ],
        },
        { type: 'note', text: '未登入或權杖無效時，MCP endpoint 會回傳 HTTP 401 與 WWW-Authenticate，並指向 Protected Resource Metadata；AI 工具通常會自動重新授權。若授權被撤銷或 refresh token 過期，請重新登入 AssetPilot，再回到 AI 工具重新連線。正常登出 AssetPilot 不會撤銷既有 MCP OAuth 授權。' },
      ],
    },
    {
      icon: 'id-card',
      title: '客戶端註冊',
      blocks: [
        { type: 'p', text: 'Authorization Server 同時宣告 Client ID Metadata Documents（CIMD）與 Dynamic Client Registration（DCR）。OpenAI host 可優先使用 CIMD，或在 plugin builder 選用 DCR。' },
        {
          type: 'ul',
          items: [
            'CIMD 與 DCR 支援 private_key_jwt（RS256/JWKS）；public none 與 DCR 的 client_secret_basic / client_secret_post 也相容',
            'Authorization flow：Authorization Code + PKCE S256',
            'CIMD client_id 必須是公開 HTTPS metadata document URL',
            'DCR 與 CIMD 都必須提供精確的 redirect URI；ChatGPT callback URI 由 plugin 管理頁或 client metadata 提供',
            'CIMD 的 private_key_jwt 會以 client metadata 提供的 JWKS 驗證；需要 client secret 的 client 請使用 DCR。',
          ],
        },
      ],
    },
    {
      icon: 'lock',
      title: '安全限制',
      blocks: [
        {
          type: 'ul',
          items: [
            'authorization 與 token request 必須攜帶完全一致的 resource，指向 /api/mcp',
            'Access token 會驗證有效期、撤銷狀態、scope、resource audience 與使用者狀態',
            'Authorization code 為短效、單次使用，並綁定 client、redirect URI、resource 與 PKCE challenge',
            'Refresh token 每次使用都會輪替；重播舊 token 會撤銷同一 token family',
          ],
        },
        { type: 'warning', text: '只有在你信任 MCP client 與授權頁顯示的 redirect host 時才應同意連線。' },
      ],
    },
  ],
};

export default function McpServiceDocumentationPage() {
  return <LegalDocument content={content} />;
}
