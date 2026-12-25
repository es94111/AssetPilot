/** 伺服器 `/api/changelog` 的內容，整理成版本資訊要顯示的樣子。種類、順序和 App 的 `release_notes.dart` 相同。 */

export type Changelog = {
  currentVersion?: string;
  localCurrentVersion?: string;
  latestVersion?: string;
  updateAvailable?: boolean;
  releases?: { version?: string; date?: string; title?: string; changes?: { tag?: string; text?: string }[] }[];
};

export type ChangeKind = 'notice' | 'added' | 'improved' | 'fixed' | 'security' | 'removed' | 'other';
export type Release = { version: string; date: string; title: string; fresh: boolean; groups: { kind: ChangeKind; items: string[] }[] };

const KINDS: readonly ChangeKind[] = ['notice', 'added', 'improved', 'fixed', 'security', 'removed', 'other'];
const KIND_OF: Record<string, ChangeKind> = {
  warning: 'notice', new: 'added', added: 'added', improved: 'improved', improvement: 'improved',
  fixed: 'fixed', fix: 'fixed', security: 'security', removed: 'removed',
};

/** 比較版號，例如 4.56.0。前面的比較新時大於 0。 */
export function compareVersions(a: string, b: string): number {
  const [left, right] = [a, b].map((version) => version.split('.').map((part) => Number.parseInt(part, 10) || 0));
  for (let i = 0; i < Math.max(left.length, right.length); i++) {
    const diff = (left[i] ?? 0) - (right[i] ?? 0);
    if (diff) return diff;
  }
  return 0;
}

/** 有些舊的紀錄夾著 Markdown 的反引號。 */
const plain = (text: unknown) => String(text ?? '').replaceAll('`', '');

export function readChangelog(data: Changelog): { current: string; latest: string; update: boolean; releases: Release[] } {
  const current = data.localCurrentVersion || data.currentVersion || '';
  const latest = data.latestVersion || data.currentVersion || '';
  const update = data.updateAvailable === true;
  const releases = (data.releases ?? []).map((release) => {
    const version = String(release.version ?? '');
    const changes = (release.changes ?? []).map((change) => ({ kind: KIND_OF[change.tag ?? ''] ?? 'other', text: plain(change.text) }));
    return {
      version, date: String(release.date ?? '').replaceAll('-', '/'), title: plain(release.title),
      fresh: update && compareVersions(version, current) > 0,
      groups: KINDS.map((kind) => ({ kind, items: changes.filter((change) => change.kind === kind).map((change) => change.text) })).filter((group) => group.items.length > 0),
    };
  });
  return { current, latest, update, releases: releases.sort((a, b) => compareVersions(b.version, a.version)) };
}
