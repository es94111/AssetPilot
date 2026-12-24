// 用官方 Node 用戶端連到 Go 的 MCP 端點，走一遍 AI 工具實際的流程，讓 internal/mcpserver 的測試確認能連線。
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';

const [url, token] = process.argv.slice(2);
if (new URL(url).hostname !== '127.0.0.1') throw new Error('只能連到本機的測試伺服器');
const client = new Client({ name: 'assetpilot-test', version: '1.0.0' });
const transport = new StreamableHTTPClientTransport(new URL(url), { requestInit: { headers: { Authorization: 'Bearer ' + token } } });
await client.connect(transport);
const { tools } = await client.listTools();
const created = await client.callTool({ name: 'create_transaction', arguments: { type: 'income', amount: 5, accountId: 'bank' } });
await client.ping();
console.log(JSON.stringify({ server: client.getServerVersion(), capabilities: client.getServerCapabilities(), version: transport.protocolVersion, tools: tools.map((t) => t.name), created }));
await client.close();
