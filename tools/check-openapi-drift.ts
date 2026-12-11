#!/usr/bin/env node
// tools/check-openapi-drift.ts — OpenAPI 文件與程式操作防漂移檢查（CI gate）
//
// 比對兩邊的操作清單，任一邊多出或缺少都讓檢查失敗：
//   程式：app/api/**/route.ts（及 route.js/mts/mjs）匯出的 HTTP method
//         （export async function GET、export const POST = ...、
//           export { handler as DELETE } from ... 等形式）
//   文件：asset_openapi.yaml 的 paths 下每個 path + method
//
// 路徑參數以「位置」對應：程式的 [txId] 與文件的 {txId} 視為同一參數；
// 若位置相同但名稱不一致（例如程式 [txId]、文件 {id}）仍視為漂移並報錯，
// 避免文件參數名與程式脫節。catch-all（[...slug]、[[...slug]]）對應 {slug}；
// route group（(group)）與平行路由（@slot）不進 URL，掃描時略過；
// 以底線開頭的資料夾（_private）不是路由，整棵略過。
//
// 另外檢查：每個文件操作都有 operationId 且不重複、所有內部 $ref
// 以 JSON Pointer 解析（含 #/components/schemas/Ledger/properties/id
// 這類深層子 schema），指向不存在的路徑即失敗。
//
// 本工具不引入 YAML 相依套件：以 asset_openapi.yaml 現行的區塊式排版
// （paths 下 2 空格 path、4 空格 method、6 空格 operationId）逐行解析；
// 遇到 flow-style（{ get: ... }）等不支援的寫法會明確報錯，不會默默放行。
//
// 執行：node tools/check-openapi-drift.ts
// npm 入口：npm run check:openapi
// 接線（不改 workflow）：
//   - check:i18n 指令鏈尾端執行本檢查：本機 npm test 與 i18n-check.yml
//     的 PR CI（app/**、package.json 變更時觸發）快速回饋。
//   - build 指令鏈在 next build 前執行本檢查：trivy.yml 對所有 PR
//     （無 paths 篩選）建置 Docker image 時會跑到，只改
//     asset_openapi.yaml 的 PR 也被擋下；漂移同時擋下 image 建置。
// 選項：--root <dir>（預設 repo 根目錄）、--api-dir <dir>、--openapi <file>

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const METHODS = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'OPTIONS'];
const METHOD_SET = new Set(METHODS);
const ROUTE_FILE_RE = /^route\.(?:ts|js|mts|mjs)$/;

interface Operation {
  method: string;
  /** 顯示用路徑，參數保留名稱，例如 /api/transactions/{txId} */
  path: string;
  /** 參數名，依在路徑中出現的順序 */
  params: string[];
  /** 比對鍵：參數名抹除、只留位置，例如 GET /api/transactions/{} */
  key: string;
  /** 來源說明（程式檔案或文件行號） */
  source: string;
  operationId?: string;
}

interface CheckResult {
  errors: string[];
  warnings: string[];
  codeCount: number;
  docCount: number;
  refCount: number;
}

function operationKey(method: string, displayPath: string): string {
  return `${method} ${displayPath.replace(/\{[^}]*\}/g, '{}')}`;
}

function paramsOf(displayPath: string): string[] {
  return [...displayPath.matchAll(/\{([^}]*)\}/g)].map((m) => m[1]);
}

function makeOperation(
  method: string,
  displayPath: string,
  source: string,
  operationId?: string,
): Operation {
  return {
    method,
    path: displayPath,
    params: paramsOf(displayPath),
    key: operationKey(method, displayPath),
    source,
    operationId,
  };
}

// ── 程式端：從 route 檔原始碼擷取匯出的 method ──────────────────

/**
 * 抹除註解、字串/模板字面值與 regex 字面值內容（保留換行與長度），
 * 避免註解或字串裡出現的 "export async function GET" 之類文字被誤判
 * 為真的匯出，也避免 regex 裡的引號（如 /'/g）誤開字串狀態。
 * regex 與除法的區分用前一個有效 token 的啟發式判斷（運算子/關鍵字
 * 之後的 / 視為 regex 起點，識別字/數字/右括號之後視為除法）。
 */
const REGEX_ALLOWED_AFTER_WORD = new Set([
  'return', 'typeof', 'case', 'in', 'of', 'new', 'delete', 'void',
  'instanceof', 'yield', 'await', 'else', 'do',
]);

function stripCommentsAndStrings(source: string): string {
  const out = source.split('');
  const blank = (i: number): void => {
    if (out[i] !== '\n') out[i] = ' ';
  };
  type Frame =
    | { kind: 'code'; braceDepth: number; fromTemplate: boolean }
    | { kind: 'template' };
  const stack: Frame[] = [{ kind: 'code', braceDepth: 0, fromTemplate: false }];
  let lastSignificant = '';
  let i = 0;

  const regexAllowedHere = (): boolean => {
    if (lastSignificant === '') return true;
    if (/^[A-Za-z_$][\w$]*$/.test(lastSignificant)) {
      return REGEX_ALLOWED_AFTER_WORD.has(lastSignificant);
    }
    if (/^[\w$]$/.test(lastSignificant)) return false; // 數字結尾
    return ![')', ']', '}', '"', "'", '`'].includes(lastSignificant);
  };

  while (i < source.length) {
    const frame = stack[stack.length - 1];
    const ch = source[i];
    const next = source[i + 1] ?? '';

    if (frame.kind === 'template') {
      if (ch === '\\') {
        blank(i++);
        if (i < source.length) blank(i++);
      } else if (ch === '`') {
        blank(i++);
        stack.pop();
        lastSignificant = '`';
      } else if (ch === '$' && next === '{') {
        blank(i++);
        blank(i++);
        stack.push({ kind: 'code', braceDepth: 0, fromTemplate: true });
        lastSignificant = '(';
      } else {
        blank(i++);
      }
      continue;
    }

    if (ch === '/' && next === '/') {
      while (i < source.length && source[i] !== '\n') blank(i++);
    } else if (ch === '/' && next === '*') {
      blank(i++);
      blank(i++);
      while (i < source.length && !(source[i] === '*' && source[i + 1] === '/')) blank(i++);
      if (i < source.length) {
        blank(i++);
        blank(i++);
      }
    } else if (ch === "'" || ch === '"') {
      const quote = ch;
      blank(i++);
      while (i < source.length && source[i] !== quote && source[i] !== '\n') {
        if (source[i] === '\\') {
          blank(i++);
          if (i < source.length) blank(i++);
        } else {
          blank(i++);
        }
      }
      if (i < source.length && source[i] === quote) blank(i++);
      lastSignificant = quote;
    } else if (ch === '`') {
      blank(i++);
      stack.push({ kind: 'template' });
    } else if (ch === '/' && regexAllowedHere()) {
      // 嘗試以 regex 字面值消費；同行找不到結尾 / 就當除法放行。
      let j = i + 1;
      let inClass = false;
      let closed = false;
      while (j < source.length && source[j] !== '\n') {
        const c = source[j];
        if (c === '\\') j += 2;
        else if (c === '[') { inClass = true; j++; }
        else if (c === ']') { inClass = false; j++; }
        else if (c === '/' && !inClass) { closed = true; j++; break; }
        else j++;
      }
      if (closed) {
        while (j < source.length && /[a-z]/.test(source[j])) j++;
        while (i < j) blank(i++);
        lastSignificant = '"'; // regex 是值，後面的 / 為除法
      } else {
        lastSignificant = '/';
        i++;
      }
    } else if (ch === '{') {
      frame.braceDepth++;
      lastSignificant = '{';
      i++;
    } else if (ch === '}') {
      if (frame.braceDepth === 0 && frame.fromTemplate) {
        blank(i++);
        stack.pop();
      } else {
        frame.braceDepth = Math.max(0, frame.braceDepth - 1);
        lastSignificant = '}';
        i++;
      }
    } else {
      if (/[A-Za-z_$]/.test(ch)) {
        let word = '';
        while (i < source.length && /[\w$]/.test(source[i])) word += source[i++];
        lastSignificant = word;
      } else if (/\s/.test(ch)) {
        i++;
      } else {
        lastSignificant = ch;
        i++;
      }
    }
  }
  return out.join('');
}

/** 解析 export { ... } 清單，回傳實際匯出的名稱（as 之後的名稱）。 */
function exportedNames(listText: string): string[] {
  const names: string[] = [];
  for (const rawEntry of listText.split(',')) {
    const entry = rawEntry.trim();
    if (!entry || entry.startsWith('type ')) continue;
    const asMatch = entry.match(/^[A-Za-z_$][\w$]*\s+as\s+([A-Za-z_$][\w$]*)$/);
    if (asMatch) {
      names.push(asMatch[1]);
    } else if (/^[A-Za-z_$][\w$]*$/.test(entry)) {
      names.push(entry);
    }
  }
  return names;
}

/** 從 route 檔原始碼擷取匯出的 HTTP method 清單（去重、依 METHODS 順序）。 */
function extractRouteMethods(source: string): string[] {
  const code = stripCommentsAndStrings(source);
  const found = new Set<string>();
  const methodAlt = METHODS.join('|');

  // export async function GET / export function GET
  for (const m of code.matchAll(
    new RegExp(`\\bexport\\s+(?:async\\s+)?function\\s*\\*?\\s*(${methodAlt})\\b`, 'g'),
  )) {
    found.add(m[1]);
  }
  // export const GET = ...，含型別標註、多 declarator
  // （export const GET = h, POST = h;）與解構匯出
  // （export const { GET, POST: createThing } = handlers）。
  // 逐字掃描該宣告敘述，以括號深度 0 的逗號切分每個 declarator，
  // 避免 initializer 內的逗號（函式呼叫、物件）被誤判。
  for (const m of code.matchAll(/\bexport\s+(?:const|let|var)\s+/g)) {
    const segments: string[] = [];
    let segment = '';
    let depth = 0;
    let i = (m.index ?? 0) + m[0].length;
    for (; i < code.length; i++) {
      const ch = code[i];
      if (ch === '(' || ch === '[' || ch === '{') depth++;
      else if (ch === ')' || ch === ']' || ch === '}') depth = Math.max(0, depth - 1);
      else if (depth === 0 && ch === ',') {
        segments.push(segment);
        segment = '';
        continue;
      } else if (depth === 0 && ch === ';') {
        break;
      } else if (
        depth === 0 &&
        ch === '\n' &&
        /^\s*(?:export|import)\b/.test(code.slice(i + 1, i + 40)) &&
        segment.includes('=')
      ) {
        break; // 無分號（ASI）時，下一行 export/import 視為新敘述
      }
      segment += ch;
    }
    segments.push(segment);

    for (const rawSegment of segments) {
      const declarator = rawSegment.trim();
      if (declarator.startsWith('{')) {
        // 解構匯出的名稱是冒號後的別名；無冒號時即屬性名本身。
        const close = declarator.indexOf('}');
        const listText = close >= 0 ? declarator.slice(1, close) : declarator.slice(1);
        for (const rawEntry of listText.split(',')) {
          const entry = rawEntry.trim();
          if (!entry) continue;
          const colon = entry.match(/^[A-Za-z_$][\w$]*\s*:\s*([A-Za-z_$][\w$]*)$/);
          const name = colon ? colon[1] : entry;
          if (METHOD_SET.has(name)) found.add(name);
        }
      } else {
        const named = declarator.match(
          new RegExp(`^(${methodAlt})\\b\\s*(?::[^=]*)?(?:=(?!=)|$)`),
        );
        if (named) found.add(named[1]);
      }
    }
  }
  // export { handler as GET, POST }（含 from '...' 的 re-export）
  for (const m of code.matchAll(/\bexport\s*\{([^}]*)\}/g)) {
    for (const name of exportedNames(m[1])) {
      if (METHOD_SET.has(name)) found.add(name);
    }
  }
  return METHODS.filter((method) => found.has(method));
}

/** route 資料夾相對路徑片段 → URL 路徑與參數名。 */
function routeDirToPath(segments: string[]): string {
  const parts: string[] = [];
  for (const segment of segments) {
    if (segment.startsWith('(') || segment.startsWith('@')) continue; // route group / 平行路由不進 URL
    const catchAll = segment.match(/^\[\[?\.\.\.([^\]]+)\]\]?$/);
    const dynamic = segment.match(/^\[([^\]]+)\]$/);
    if (catchAll) parts.push(`{${catchAll[1]}}`);
    else if (dynamic) parts.push(`{${dynamic[1]}}`);
    else parts.push(segment);
  }
  return parts.length > 0 ? `/api/${parts.join('/')}` : '/api';
}

/** 遞迴掃描 app/api 下所有 route 檔，回傳程式端操作清單。 */
function scanCodeOperations(apiDir: string, root: string): Operation[] {
  const operations: Operation[] = [];
  const walk = (dir: string, segments: string[]): void => {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      if (entry.isDirectory()) {
        if (entry.name.startsWith('_') || entry.name === 'node_modules') continue;
        walk(path.join(dir, entry.name), [...segments, entry.name]);
      } else if (entry.isFile() && ROUTE_FILE_RE.test(entry.name)) {
        const file = path.join(dir, entry.name);
        const displayPath = routeDirToPath(segments);
        const source = path.relative(root, file);
        for (const method of extractRouteMethods(fs.readFileSync(file, 'utf8'))) {
          operations.push(makeOperation(method, displayPath, source));
        }
      }
    }
  };
  walk(apiDir, []);
  return operations;
}

// ── 文件端：逐行解析 asset_openapi.yaml ─────────────────────────

interface ParsedOpenApi {
  operations: Operation[];
  /** 文件中實際存在的 mapping key 路徑（JSON.stringify(segments)），
   *  供 JSON Pointer 參照解析，例如 ["components","schemas","Ledger","properties","id"] */
  definedRefs: Set<string>;
  /** 所有 $ref 出現處（值與行號） */
  refs: Array<{ ref: string; line: number }>;
  /** 解析過程發現的格式問題 */
  errors: string[];
}

/**
 * 移除 YAML 註解（整行或行尾）：# 須在引號外、且位於行首或空白之後
 * 才算註解起點，避免誤刪引號字串內的 #。
 */
function stripYamlComment(line: string): string {
  let quote: string | null = null;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (quote === "'") {
      if (ch === "'" && line[i + 1] === "'") i++; // YAML 單引號跳脫
      else if (ch === "'") quote = null;
    } else if (quote === '"') {
      if (ch === '\\') i++;
      else if (ch === '"') quote = null;
    } else if (ch === "'" || ch === '"') {
      quote = ch;
    } else if (ch === '#' && (i === 0 || /\s/.test(line[i - 1]))) {
      return line.slice(0, i).replace(/\s+$/, '');
    }
  }
  return line;
}

function parseOpenApi(text: string): ParsedOpenApi {
  const operations: Operation[] = [];
  const definedRefs = new Set<string>();
  const refs: Array<{ ref: string; line: number }> = [];
  const errors: string[] = [];

  const lines = text.split(/\r?\n/);
  let section: string | null = null;
  let currentPath: string | null = null;
  let currentOp: Operation | null = null;
  const seenPaths = new Set<string>();
  let sawPathsSection = false;
  // block scalar（description: | 之類）內容不是結構：記錄其 key 的縮排，
  // 後續縮排更深的行整段略過（含其中的 $ref 字樣）。
  let blockScalarIndent: number | null = null;
  const keyStack: Array<{
    indent: number;
    key: string;
    isSeqItem?: boolean;
    nextIndex?: number;
  }> = [];
  let rootNextIndex = 0;

  lines.forEach((rawLine, index) => {
    const lineNo = index + 1;
    const indent = rawLine.match(/^ */)?.[0].length ?? 0;
    if (blockScalarIndent !== null) {
      if (rawLine.trim() === '' || indent > blockScalarIndent) return;
      blockScalarIndent = null;
    }
    const line = stripYamlComment(rawLine);
    if (line.trim() === '') return;
    if (/:\s*[|>][+-]?\d*\s*$/.test(line) || /^\s*-\s*[|>][+-]?\d*\s*$/.test(line)) {
      blockScalarIndent = indent;
    }

    for (const m of line.matchAll(/['"]?\$ref['"]?\s*:\s*['"]?([^'"\s,}]+)['"]?/g)) {
      refs.push({ ref: m[1], line: lineNo });
    }

    // 以縮排維護路徑堆疊，索引所有可被 JSON Pointer 參照的目標：
    // mapping key（含 #/components/schemas/Ledger/properties/id 這類
    // 深層子 schema）與 sequence 項目數字索引（如 .../oneOf/0）。
    // flow-style（{ type: object }）內的子 key 不索引。
    let rest = line.slice(indent);
    let restIndent = indent;
    // sequence 項目（可巢狀 - - ...）：逐層推入數字索引 frame。
    for (;;) {
      const item = rest.match(/^(\s*)-(\s+|$)/);
      if (!item) break;
      const dashIndent = restIndent + item[1].length;
      while (
        keyStack.length > 0 &&
        keyStack[keyStack.length - 1].indent > dashIndent
      ) {
        keyStack.pop();
      }
      const top = keyStack[keyStack.length - 1];
      if (top && top.indent === dashIndent && top.isSeqItem) {
        keyStack.pop(); // 前一個同層項目
      }
      const parent = keyStack[keyStack.length - 1];
      const index = parent ? (parent.nextIndex ?? 0) : rootNextIndex;
      if (parent) parent.nextIndex = index + 1;
      else rootNextIndex = index + 1;
      keyStack.push({ indent: dashIndent, key: String(index), isSeqItem: true });
      definedRefs.add(JSON.stringify(keyStack.map((entry) => entry.key)));
      restIndent = dashIndent + 1 + item[2].length;
      rest = rest.slice(item[1].length + 1 + item[2].length);
      if (rest.trim() === '') break;
    }
    const keyLine = rest.match(
      /^(?:'([^']+)'|"([^"]+)"|([^:\s][^:]*?)):(?:\s|$)/,
    );
    if (keyLine) {
      const keyIndent = restIndent;
      const key = (keyLine[1] ?? keyLine[2] ?? keyLine[3]).trim();
      while (
        keyStack.length > 0 &&
        keyStack[keyStack.length - 1].indent >= keyIndent
      ) {
        keyStack.pop();
      }
      keyStack.push({ indent: keyIndent, key });
      definedRefs.add(JSON.stringify(keyStack.map((entry) => entry.key)));
    }

    const topLevel = line.match(/^['"]?([A-Za-z][\w-]*)['"]?:\s*$/);
    if (topLevel) {
      section = topLevel[1];
      currentPath = null;
      currentOp = null;
      if (section === 'paths') sawPathsSection = true;
      return;
    }


    if (section !== 'paths') return;

    const pathLine = line.match(/^ {2}['"]?(\/[^'"\s:]*)['"]?:\s*$/);
    if (pathLine) {
      currentPath = pathLine[1];
      currentOp = null;
      if (seenPaths.has(currentPath)) {
        errors.push(
          `文件路徑重複定義：${currentPath}（asset_openapi.yaml 第 ${lineNo} 行）。修法：合併成單一 path 條目。`,
        );
      }
      seenPaths.add(currentPath);
      return;
    }
    const inlinePath = line.match(/^ {2}['"]?(\/[^'"\s:]*)['"]?:\s*\S/);
    if (inlinePath) {
      errors.push(
        `文件路徑 ${inlinePath[1]} 使用不支援的 flow-style 寫法（第 ${lineNo} 行）。修法：改成區塊式排版（path 一行、method 縮排 4 空格），本檢查才能解析。`,
      );
      currentPath = null;
      currentOp = null;
      return;
    }

    const methodLine = line.match(/^ {4}['"]?(get|post|put|patch|delete|head|options)['"]?:\s*$/);
    if (methodLine) {
      if (!currentPath) {
        errors.push(`文件 method ${methodLine[1]} 未掛在任何 path 下（第 ${lineNo} 行）。`);
        currentOp = null;
        return;
      }
      currentOp = makeOperation(
        methodLine[1].toUpperCase(),
        currentPath,
        `asset_openapi.yaml 第 ${lineNo} 行`,
      );
      operations.push(currentOp);
      return;
    }
    const inlineMethod = line.match(/^ {4}['"]?(get|post|put|patch|delete|head|options)['"]?:\s*\S/);
    if (inlineMethod && currentPath) {
      errors.push(
        `文件操作 ${inlineMethod[1].toUpperCase()} ${currentPath} 使用不支援的 flow-style 寫法（第 ${lineNo} 行）。修法：改成區塊式排版（method 一行、operationId 縮排 6 空格）。`,
      );
      currentOp = null;
      return;
    }

    // path 層級的其他鍵（parameters: 等）或 paths 層級的非 path 鍵：
    // 離開目前操作，後續 operationId 不得再掛到前一個操作上。
    if (/^ {4}\S/.test(line)) {
      currentOp = null;
      return;
    }
    if (/^ {2}\S/.test(line)) {
      currentPath = null;
      currentOp = null;
      return;
    }

    const operationIdLine = line.match(/^ {6}['"]?operationId['"]?:\s*['"]?([A-Za-z0-9_.-]+)['"]?\s*$/);
    if (operationIdLine && currentOp) {
      if (currentOp.operationId) {
        errors.push(
          `文件操作 operationId 重複宣告：${currentOp.method} ${currentOp.path}（第 ${lineNo} 行）。修法：每個操作只保留一個 operationId。`,
        );
      }
      currentOp.operationId = operationIdLine[1];
    }
  });

  if (!sawPathsSection) {
    errors.push('asset_openapi.yaml 找不到 paths 區段，無法比對。修法：確認文件結構完整。');
  }
  return { operations, definedRefs, refs, errors };
}

// ── 比對 ────────────────────────────────────────────────────────

function indexByKey(
  operations: Operation[],
  sideLabel: string,
  errors: string[],
): Map<string, Operation> {
  const map = new Map<string, Operation>();
  for (const op of operations) {
    const existing = map.get(op.key);
    if (existing) {
      errors.push(
        `${sideLabel}操作重複：${op.method} ${op.path}（${op.source}）與 ${existing.method} ${existing.path}（${existing.source}）在參數正規化後相同。修法：移除其中一邊的重複定義。`,
      );
    } else {
      map.set(op.key, op);
    }
  }
  return map;
}

function compareOperations(codeOps: Operation[], parsed: ParsedOpenApi): string[] {
  const errors: string[] = [...parsed.errors];
  const codeByKey = indexByKey(codeOps, '程式', errors);
  const docByKey = indexByKey(parsed.operations, '文件', errors);

  for (const op of codeOps) {
    const doc = docByKey.get(op.key);
    if (!doc) {
      errors.push(
        `缺文件操作：${op.method} ${op.path}（程式：${op.source}）未寫入 asset_openapi.yaml。修法：在 paths 下新增 ${op.path} 的 ${op.method.toLowerCase()} 條目（含 operationId）。`,
      );
    } else if (op.params.join(',') !== doc.params.join(',')) {
      errors.push(
        `路徑參數名不一致：${op.method} 程式為 ${op.path}（${op.source}），文件為 ${doc.path}（${doc.source}）。修法：統一參數名（以程式的 [參數名] 為準，同步修改文件 path 與 parameters）。`,
      );
    }
  }
  for (const op of parsed.operations) {
    if (!codeByKey.has(op.key)) {
      errors.push(
        `文件多出不存在的操作：${op.method} ${op.path}（${op.source}）在程式中找不到對應 route。修法：確認端點是否已移除或改名，同步刪除或修正文件條目。`,
      );
    }
  }

  const operationIds = new Map<string, Operation>();
  for (const op of parsed.operations) {
    if (!op.operationId) {
      errors.push(
        `文件操作缺 operationId：${op.method} ${op.path}（${op.source}）。修法：補上唯一的 operationId（camelCase）。`,
      );
    } else {
      const existing = operationIds.get(op.operationId);
      if (existing) {
        errors.push(
          `operationId 重複：${op.operationId} 同時用於 ${existing.method} ${existing.path} 與 ${op.method} ${op.path}。修法：改成各自唯一的 operationId。`,
        );
      } else {
        operationIds.set(op.operationId, op);
      }
    }
  }

  for (const { ref, line } of parsed.refs) {
    if (ref === '#') continue; // 參照整份文件
    if (ref.startsWith('#/')) {
      const segments = ref
        .slice(2)
        .split('/')
        .map((segment) => {
          let decoded = segment;
          try {
            decoded = decodeURIComponent(segment);
          } catch {
            // 非法 percent-encoding：保留原文，比對不到即報錯
          }
          return decoded.replace(/~1/g, '/').replace(/~0/g, '~');
        });
      if (!parsed.definedRefs.has(JSON.stringify(segments))) {
      errors.push(
        `$ref 無法解析：${ref}（asset_openapi.yaml 第 ${line} 行）指向不存在的定義。修法：補上對應定義，或修正參照路徑。`,
        );
      }
    }
  }
  return errors;
}

interface CheckOptions {
  root?: string;
  apiDir?: string;
  openapiPath?: string;
}

function runCheck(options: CheckOptions = {}): CheckResult {
  const root = options.root ?? path.join(__dirname, '..');
  const apiDir = options.apiDir ?? path.join(root, 'app', 'api');
  const openapiPath = options.openapiPath ?? path.join(root, 'asset_openapi.yaml');
  const errors: string[] = [];
  const warnings: string[] = [];

  if (!fs.existsSync(apiDir)) {
    errors.push(`找不到程式路由目錄：${apiDir}。修法：確認在 repo 根目錄執行，或以 --api-dir 指定。`);
  }
  if (!fs.existsSync(openapiPath)) {
    errors.push(`找不到 OpenAPI 文件：${openapiPath}。修法：確認 asset_openapi.yaml 存在，或以 --openapi 指定。`);
  }
  if (errors.length > 0) {
    return { errors, warnings, codeCount: 0, docCount: 0, refCount: 0 };
  }

  const codeOps = scanCodeOperations(apiDir, root);
  const parsed = parseOpenApi(fs.readFileSync(openapiPath, 'utf8'));
  errors.push(...compareOperations(codeOps, parsed));
  for (const { ref, line } of parsed.refs) {
    if (!ref.startsWith('#/')) {
      warnings.push(`外部 $ref 未驗證：${ref}（asset_openapi.yaml 第 ${line} 行）。`);
    }
  }
  return {
    errors,
    warnings,
    codeCount: codeOps.length,
    docCount: parsed.operations.length,
    refCount: parsed.refs.length,
  };
}

// ── CLI ─────────────────────────────────────────────────────────

function main(argv: string[]): number {
  const options: CheckOptions = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--root' || arg === '--api-dir' || arg === '--openapi') {
      const value = argv[++i];
      if (!value) {
        console.error(`✗ ${arg} 缺少參數值。用法：node tools/check-openapi-drift.ts [--root <dir>] [--api-dir <dir>] [--openapi <file>]`);
        return 1;
      }
      if (arg === '--root') options.root = path.resolve(value);
      else if (arg === '--api-dir') options.apiDir = path.resolve(value);
      else options.openapiPath = path.resolve(value);
    } else {
      console.error(`✗ 未知參數：${arg}。用法：node tools/check-openapi-drift.ts [--root <dir>] [--api-dir <dir>] [--openapi <file>]`);
      return 1;
    }
  }

  console.log('=== OpenAPI 文件防漂移檢查（程式 app/api ↔ asset_openapi.yaml）===\n');
  const result = runCheck(options);
  for (const warning of result.warnings) console.log(`  ⚠ ${warning}`);
  if (result.errors.length > 0) {
    console.error(`✗ 發現 ${result.errors.length} 項漂移（程式 ${result.codeCount} 個操作、文件 ${result.docCount} 個操作）：\n`);
    for (const error of result.errors) console.error(`  - ${error}`);
    console.error('\n修法原則：新增/移除/改名端點時，同步更新 asset_openapi.yaml，再重跑 npm run check:openapi。');
    return 1;
  }
  console.log(
    `  ✓ 程式與文件操作一致：程式 ${result.codeCount} 個、文件 ${result.docCount} 個，缺 0、多出 0。`,
  );
  console.log(
    `  ✓ operationId 皆存在且唯一；$ref 共 ${result.refCount} 條皆可解析。`,
  );
  return 0;
}

if (require.main === module) {
  process.exit(main(process.argv.slice(2)));
}

module.exports = {
  METHODS,
  extractRouteMethods,
  routeDirToPath,
  scanCodeOperations,
  parseOpenApi,
  compareOperations,
  runCheck,
};
