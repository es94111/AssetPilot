"""頁面不再檢查登入（由 Go 在送出檔案前處理），改成一般的靜態頁面。可以重複執行。"""
import pathlib, re
for path in pathlib.Path('app').rglob('page.tsx'):
    if path.as_posix().startswith(('app/api/', 'app/oauth/')):
        continue
    source = path.read_text(encoding='utf8')
    text = re.sub(r"^import \{[^}]*\} from ['\"](?:@|(?:\.\./)+)/?lib/(?:serverAuth|auth)['\"];\n", '', source, flags=re.M)
    text = re.sub(r"^\s*await require(?:Server|LedgerSettings)Auth\([^)]*\);\n(?:[ \t]*\n)?", '', text, flags=re.M)
    text = re.sub(r"^export const dynamic = 'force-dynamic';\n\n?", '', text, flags=re.M)
    if path.as_posix() == 'app/page.tsx':
        text = text.replace('  const session = await getSession();\n', '').replace('  if (session) redirect("/dashboard");\n', '').replace('import { redirect } from "next/navigation";\n', '')
    if path.as_posix() == 'app/settings/ledgers/page.tsx':
        text = re.sub(r'^interface PageProps \{.*?^\}\n\n|^type PageProps = \{.*?^\};\n\n', '', text, flags=re.M | re.S)
        text = text.replace('({ searchParams }: PageProps)', '()')
    if 'await ' not in text:
        text = text.replace('export default async function', 'export default function')
    if text != source:
        path.write_text(text, encoding='utf8', newline='\n')
        print(path.as_posix())
