'use client';

import { useCallback, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Sheet } from '@/components/ui/Sheet';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { apiGet } from '@/lib/clientApi';
import type { NavIcon } from './navIcons';
import { readChangelog, type ChangeKind, type Release } from './releaseNotes';

const PAGE = 10;
/** 一版超過 MOST 項才收，收起來時留 FEW 項，不會按了只多一項。 */
const MOST = 6, FEW = 4;
const KIND_LABEL: Record<ChangeKind, string> = {
  notice: 'mobileLegacy.notice', added: 'common.add', improved: 'mobileLegacy.improved', fixed: 'mobileLegacy.fixed',
  security: 'ui.appNews.security', removed: 'features.transactions.remove', other: 'ui.appNews.other',
};

/** 版本資訊：現在是哪一版、有沒有新的，以及每一版改了什麼。說法和 App 的同一頁相同。 */
export default function VersionInfoButton({ icon: Icon }: { icon: NavIcon }) {
  const { t } = useT();
  const [open, setOpen] = useState(false);
  const [notes, setNotes] = useState<ReturnType<typeof readChangelog> | null>(null);
  const [error, setError] = useState<unknown>(null);
  const [shown, setShown] = useState(PAGE);

  const load = useCallback(() => {
    setError(null);
    apiGet('/api/changelog').then((data) => setNotes(readChangelog(data)), setError);
  }, []);
  const show = () => {
    setOpen(true);
    if (!notes) load();
  };

  const releases = notes?.releases.slice(0, shown) ?? [];
  return (
    <>
      <button type="button" onClick={show} className="more-item">
        <Icon size={20} strokeWidth={1.75} aria-hidden="true" /><span>{t('shell.versionInfo')}</span>
      </button>
      <Sheet open={open} onOpenChange={setOpen} title={t('shell.versionInfo')}>
        {error ? <ErrorState error={error} title={t('shell.changelog.loadFailed')} onRetry={load} /> : !notes ? (
          <Loading className="grid gap-3"><Skeleton className="h-20 rounded-card" /><Skeleton className="h-40 rounded-card" /></Loading>
        ) : (
          <div className="grid gap-5">
            <div className="rounded-card bg-surface2 px-4 py-3">
              <p className={notes.update ? 'type-sub text-text2' : 'type-section'}>{t('mobile.dynamic.currentVersion', { version: notes.current })}</p>
              {notes.update ? (
                <>
                  <p className="type-section mt-0.5">{t('mobile.dynamic.versionAvailable', { version: notes.latest })}</p>
                  <p className="type-body mt-1 text-text2">{t('ui.shell.news.updateHint')}</p>
                </>
              ) : <p className="type-body mt-0.5 text-text2">{t('shell.changelog.upToDate')}</p>}
            </div>
            {releases.map((release, index) => (
              <section key={release.version} className="grid gap-3">
                {(index === 0 || releases[index - 1].fresh !== release.fresh) && (
                  <h3 className="type-sub font-semibold text-text2">
                    {t(release.fresh ? 'ui.appNews.fresh' : notes.update ? 'ui.appNews.had' : 'shell.changelog.recentContent')}
                  </h3>
                )}
                <ReleaseCard release={release} />
              </section>
            ))}
            {notes.releases.length > shown && <Button type="button" variant="outline" onClick={() => setShown(shown + PAGE)}>{t('ui.appNews.earlier')}</Button>}
          </div>
        )}
      </Sheet>
    </>
  );
}

function ReleaseCard({ release }: { release: Release }) {
  const { t } = useT();
  const [open, setOpen] = useState(false);
  const count = release.groups.reduce((sum, group) => sum + group.items.length, 0);
  const folded = !open && count > MOST;
  let left = folded ? FEW : count;
  return (
    <article className="rounded-card border border-line px-4 py-3">
      <h4 className="type-section text-balance">{release.title || `v${release.version}`}</h4>
      <p className="type-sub mt-0.5 text-text2">{[release.title && `v${release.version}`, release.date].filter(Boolean).join(' · ')}</p>
      {release.groups.map(({ kind, items }) => {
        const visible = items.slice(0, Math.max(0, left));
        left -= visible.length;
        return visible.length > 0 && (
          <div key={kind} className="mt-3">
            <h5 className="type-sub font-semibold text-text2">{t(KIND_LABEL[kind])}</h5>
            <ul className="type-body mt-1 grid list-disc gap-1 ps-5 marker:text-text3">
              {visible.map((text) => <li key={text}>{text}</li>)}
            </ul>
          </div>
        );
      })}
      {folded && <Button type="button" variant="ghost" size="sm" className="mt-2 -ms-3" onClick={() => setOpen(true)}>{t('ui.appNews.showAll', { count })}</Button>}
    </article>
  );
}
