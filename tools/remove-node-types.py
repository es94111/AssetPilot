"""網頁只需要型別的匯入改由 types/api.ts 提供。可以重複執行。"""
import pathlib, re
GONE = 'dashboardHelpers|webLoginConfig|calendarEvents|fullMoonInfoBoard|invoiceCore|invoiceStore|csvReconciliationParser|reportCurrencyRate|reconciliationMatch'
for root in ('app', 'components', 'hooks', 'lib'):
    for path in pathlib.Path(root).rglob('*.ts*'):
        name = path.as_posix()
        if name.startswith('app/api/') or (root == 'lib' and name != 'lib/reconciliationUi.ts'):
            continue
        source = path.read_text(encoding='utf8')
        found = re.findall(r"^import type \{([^}]*)\} from ['\"](?:@/lib|\.)/(?:%s)['\"];\n" % GONE, source, flags=re.M)
        if not found:
            continue
        names = sorted({n.strip() for group in found for n in group.split(',') if n.strip()})
        text, count = re.subn(r"^import type \{[^}]*\} from ['\"](?:@/lib|\.)/(?:%s)['\"];\n" % GONE, '\0', source, flags=re.M)
        target = '../types/api' if root == 'lib' else '@/types/api'
        text = text.replace('\0', f"import type {{ {', '.join(names)} }} from '{target}';\n", 1).replace('\0', '')
        path.write_text(text, encoding='utf8', newline='\n')
        print(name)
