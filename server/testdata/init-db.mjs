// 在 DATABASE_URL 指定的拋棄式資料庫執行現行 Node 的 initDB()，由 cmd/schema 呼叫。
// 必須是檔案：用 node -e 執行時，資料庫的工作執行緒會讓程式停住。
import { getDB, initDB } from '../../lib/db.ts';

await initDB();
await getDB().close();
