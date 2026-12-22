import assert from 'node:assert/strict';

// Indices into each input, independently checked against the current Node
// ordering. The generator only sees names and the suggestion request.
const examples = [
  { scenario: 'categories', input: ['餐飲', '交通', '日用品', '教育', '住宿', '健康'], order: [2, 1, 4, 5, 3, 0] },
  { scenario: 'variants', input: ['臺灣', '台湾', '台灣', '台北', '臺北'], order: [3, 1, 2, 4, 0] },
  { scenario: 'mixed-scripts', input: ['A', '中', 'a', '台', 'é', '銀行'], order: [1, 3, 5, 2, 0, 4] },
  { scenario: 'symbols', input: ['🙂', '🧾', '餐費', 'A', '1', '💳'], order: [5, 1, 0, 4, 2, 3] },
  { scenario: 'blank', input: ['餐飲', '', ' ', '未分類'], order: [1, 2, 3, 0] },
  { scenario: 'lexical-numbers', input: ['餐飲2', '餐飲10', '餐飲1', '餐飲02'], order: [3, 2, 1, 0] },
  { scenario: 'width', input: ['Ａ', 'A', '１２', '12', 'ａ', 'a'], order: [3, 2, 5, 4, 1, 0] },
  // Identical names use the ID tie-break. Canonically equivalent but distinct
  // spellings compare equal and must keep their original insertion order.
  { scenario: 'identical', input: ['交通', '餐飲', '餐飲', '交通'], order: [0, 3, 1, 2], ranked: [3, 0, 2, 1] },
  { scenario: 'composed-first', input: ['é', 'e\u0301', 'e'], order: [0, 1, 2] },
  { scenario: 'decomposed-first', input: ['e\u0301', 'é', 'e'], order: [0, 1, 2] },
  { scenario: 'top-three', input: ['餐飲', 'A', '飲料', '交通', '上班', '日用'], order: [4, 5, 3, 2, 0, 1], limit: 3 },
  { scenario: 'punctuation', input: ['餐飲 1', '餐飲-1', '餐飲_1', '餐飲1', '餐飲.1'], order: [0, 2, 1, 4, 3] },
];

export function collateInputs() {
  return examples.map(({ scenario, input, limit = input.length }) => {
    // Reverse IDs make an accidental secondary sort visible even for ties.
    const categories = input.map((name, i) => ({ id: String(input.length - i), name, parentId: 'p' }));
    const note = '午餐';
    const today = '2026-01-01';
    const history = categories.map(({ id }) => ({ categoryId: id, date: today, note }));
    const request = { note, type: 'expense', today, categories, history, limit };
    return { scenario, locale: 'zh-Hant', input, request };
  });
}

export function checkCollate(rows) {
  assert.equal(rows.length, 2000 + examples.length, 'collate case count');
  const inputs = collateInputs();
  for (const [i, { order, ranked = order }] of examples.entries()) {
    const { scenario, locale, input, request } = inputs[i];
    const { out, suggestion, ...fields } = rows[2000 + i];
    assert.deepEqual(fields, { scenario, locale, input }, scenario);
    assert.deepEqual(out, order.map((index) => input[index]), scenario);
    assert.deepEqual(suggestion.request, request, scenario);
    const expected = ranked.slice(0, request.limit).map((index) => request.categories[index].id);
    assert.deepEqual(suggestion.ids, expected, scenario);
  }
}
