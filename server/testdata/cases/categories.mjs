// 標籤名稱、儲存格與統計彙整。
import { int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const tags = await lib('transactionTagRules');
const words = ['旅遊', '聚餐', 'Work', 'ＷＯＲＫ', 'work', 'ΟΔΥΣΣΕΥΣ', 'Σ', 'İstanbul', 'ﬁn', '①', 'ｶﾞ', 'é', 'e\u0301', '🎉', 'x'.repeat(30), 'y'.repeat(31), '字'.repeat(30),
  '🎉'.repeat(15), '🎉'.repeat(16), '㍿', 'null', '0', 'a|b', 'a｜b', '"q"', '[a', 'b]', 'ẞ', 'ǅ', 'ſ'];
const gaps = ['', ' ', '  ', '\t', '\n', '\u3000', '\u00a0', '\ufeff', '\u0085', '\u200b', '\u2009'];
const name = () => pick(gaps) + series(int(0, 3), () => pick(words) + pick(gaps)).join('');
const separators = ['|', ',', '、', ';', '；', '，', ' | ', '||'];
const values = () => pick([name(), name(), name(), int(-3, 3), 1.5, 1e21, null, true, [name(), 1], { a: 1 }]);
const cell = () => pick([
  () => series(int(0, 25), name).join(pick(separators)),
  () => JSON.stringify(series(int(0, 25), values)),
  () => ' ' + JSON.stringify(series(int(0, 3), name)) + '\n',
  () => '[' + name() + pick(separators) + name(),
  () => pick(['', '[]', ' [] ', '[ ]', '[', '[]]', '{"a":1}', '[null]', '["a"] x']),
])();
const inputs = [null, 1, true, [], {}, 'ALL', 'all', 'Any', ' all', 'aLL', '', 'ＡＬＬ'];
save('tag-rules', series(4000, (i) => {
  const text = name();
  const raw = rnd() < 0.05 ? pick(inputs) : text;
  const valid = tags.validateTagName(raw);
  const source = cell();
  const ids = pick([() => series(int(0, 6), () => pick(['a', ' a ', 'b', 'c\n', '', '  ', 1, null, true, ['a']])), () => pick(inputs)])();
  const names = series(int(0, 4), () => pick(words));
  const mode = String(pick(inputs) ?? '');
  const color = pick(['#abcdef', '#ABCDEF', '#12345', '#1234567', 'abcdef', '#abcdeg', '#abcdef\n', '', null, 123456, ['#abcdef']]);
  return {
    text, key: tags.tagNameKey(text), raw, name: valid.ok ? valid.name : '', error: valid.ok ? '' : valid.error,
    source, cell: tags.parseTagCell(source), ids, unique: tags.dedupeIds(ids), names, joined: tags.formatTagCell(names),
    mode, parsed: tags.parseTagMode(mode), color, colorOK: tags.isValidTagColor(color),
  };
}));

// 識別碼和正式資料相同，是 32 個小寫十六進位字元。
const hex = () => series(32, () => pick([...'0123456789abcdef'])).join('');
save('tag-stats', series(2000, () => {
  const [tagIds, categoryIds] = [series(int(1, 5), hex), [null, ...series(int(0, 4), hex)]];
  const links = [];
  for (let n = int(0, 12); n > 0; n--) {
    const tx = { txId: hex(), type: pick(['income', 'expense', 'expense', 'transfer']), amount: pick([0, 0.1, 0.2, 33.335, 100, 1234.56, int(1, 99999) / 100]),
      month: pick(['2025-12', '2026-01', '2026-02', '2026-10']), categoryId: pick(categoryIds) };
    for (const tagId of tagIds) if (rnd() < 0.5) links.push({ ...tx, tagId });
  }
  for (let i = links.length - 1; i > 0; i--) if (rnd() < 0.5) [links[i], links[i - 1]] = [links[i - 1], links[i]];
  const selected = tagIds.filter(() => rnd() < 0.4);
  if (rnd() < 0.05) selected.push(hex());
  const mode = pick(['any', 'all']);
  return { links, selected, mode, out: tags.aggregateTagStats(links, selected, mode) };
}));
