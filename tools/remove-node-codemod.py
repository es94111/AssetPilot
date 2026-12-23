"""把 Go 測試裡直接執行 Node 的寫法改成 noderef.Command。可以重複執行。"""
import pathlib, re, subprocess, sys

MODULE = '"github.com/es94111/AssetPilot/server/internal/noderef"'
START = re.compile(
    r'exec\.CommandContext\((?P<ctx>ctx|t\.Context\(\)),\s*"node",\s*'
    r'(?P<list>append\(\[\]string\{)?"--experimental-transform-types",\s*"--import",\s*"(?:\./|\.\./\.\./\.\./)tests/setup/register\.mjs",\s*'
    r'"(?:server|\.\./\.\.)/testdata/(?P<script>[\w./-]+)"')
PLAIN = re.compile(r'exec\.CommandContext\((?P<ctx>ctx|t\.Context\(\)), "node", "(?:server|\.\./\.\.)/testdata/(?P<script>[\w./-]+\.(?:mjs|cjs))"')
DIR = re.compile(r'\n[ \t]*cmd\.Dir = (?:"\.\./\.\./\.\.(?:/\.\.)?"|filepath\.Join\("\.\.", "\.\.", "\.\."\))[^\n]*')

for path in pathlib.Path('server').rglob('*_test.go'):
    source = path.read_text(encoding='utf8')
    def first(m):
        head = f'noderef.Command(t, {m["ctx"]}, "{m["script"]}"'
        return head + ', append([]string{' * bool(m['list'])
    text = START.sub(first, source)
    text = PLAIN.sub(lambda m: f'noderef.Command(t, {m["ctx"]}, "{m["script"]}"', text)
    if text == source:
        continue
    text = DIR.sub('', text)
    # append([]string{, args...} 這種寫法，拿掉開頭多出來的逗號或整個 append。
    text = text.replace('append([]string{}, args...)...', 'args...').replace('append([]string{, ', 'append([]string{')
    if MODULE not in text:
        text = re.sub(r'\n\)', f'\n\t{MODULE}\n)', text, count=1)
    if not re.search(r'\bexec\.(?!CommandContext\(ctx, "node")', text.split('\n)', 1)[1]):
        text = text.replace('\t"os/exec"\n', '')
    if 'filepath.' not in text.split('\n)', 1)[1]:
        text = text.replace('\t"path/filepath"\n', '')
    path.write_text(text, encoding='utf8', newline='\n')
    print(path)
left = subprocess.run(['git', 'grep', '-nE', r'CommandContext\([^,]+, "node"|setup/register\.mjs', '--', 'server/*.go'], capture_output=True, text=True, encoding='utf8').stdout
print('還要手動處理：\n' + left if left else '全部改完')
