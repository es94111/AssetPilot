'use client';

import { ChevronDown, ChevronRight } from 'lucide-react';
import Link from 'next/link';
import { useMemo, useState } from 'react';
import { rankSegments, Segments } from '@/components/charts';
import { Card, CardHeader } from '@/components/ui/Card';
import { Collapse } from '@/components/ui/Collapse';
import { Money } from '@/components/ui/Money';
import { categoryColor, categoryStyle } from '@/lib/categoryStyle';
import { childHref, groupHref } from './links';
import { categoryMoves, groupCategories, insideOf, isVague, type Group } from './model';
import { reasonOf, type View } from './useReport';
import { after, useReportWords } from './words';

const percent = (share: number) => `${(share * 100).toFixed(share < 0.0995 ? 1 : 0)}%`;
type Words = ReturnType<typeof useReportWords>;
interface Shared { view: View; total: number; words: Words; /** 比較期的金額。null：沒有得比。 */ before: Map<string, number> | null; than: string; /** 結論說的是哪一類。 */ reason: string | null }

/** 花在哪裡：前五名加其他。點一列看子分類，再點看對應的交易。 */
export function Categories({ view, today }: { view: View; today: string }) {
  const { query, data, aligned } = view;
  const { kind, currency } = query;
  const words = useReportWords(currency, today);
  const { t, hidden } = words;
  const [open, setOpen] = useState<ReadonlySet<string>>(new Set());
  const toggle = (id: string) => setOpen((old) => { const next = new Set(old); if (!next.delete(id)) next.add(id); return next; });
  const { groups, segments, items } = useMemo(() => {
    const groups = groupCategories(data.categoryBreakdown);
    const items = groups.map((group) => ({ id: group.id, name: group.name || t('ui.home.uncategorized'), amount: group.total, color: categoryColor(categoryStyle({ name: group.name, color: group.color, kind }).tone) }));
    return { groups: new Map(groups.map((group) => [group.id, group])), segments: rankSegments(items), items };
  }, [data, kind, t]);
  const before = useMemo(() => {
    // 本期有先記到未來的收支時，這一列寫的是整段的金額，和同期相減會不準，不寫。
    const moves = data.comparison && aligned === data ? categoryMoves(data.categoryBreakdown, data.comparison) : null;
    return moves && new Map<string, number>(moves.map((move) => [move.id, move.before]));
  }, [data, aligned]);
  const total = items.reduce((sum, item) => sum + item.amount, 0);
  const shared: Shared = { view, total, words, before, than: data.comparison ? words.than(query, data.comparison) : '', reason: reasonOf(view) };
  // 展開「其他 3 類」時，裡面那個也叫「其他」的一起展開，不用再按一次。
  const toggleOther = (merged: Group[]) => setOpen((old) => (old.has('other') ? new Set([...old].filter((id) => id !== 'other')) : new Set([...old, 'other', ...merged.filter(({ name }) => isVague(name)).map(({ id }) => id)])));
  return (
    <Card aria-labelledby="rp-categories" className="desktop:px-6">
      <CardHeader id="rp-categories" title={t(kind === 'expense' ? 'ui.home.spending.title' : 'ui.reports.incomeTitle')} />
      <Segments items={items} currency={currency} list={false} hidden={hidden} name={t(`ui.reports.chart.${kind}`)} emptyText={t(`ui.reports.none.${kind}`)} onPick={(segment) => (segment.merged.length ? toggleOther(segment.merged.map(({ id }) => groups.get(id)!)) : toggle(segment.id))} />
      {segments.length > 0 && (
        <ul className="rp-rows">
          {segments.map((segment) => {
            if (!segment.merged.length) return <GroupRow key={segment.id} group={groups.get(segment.id)!} color={segment.color} open={open} onToggle={toggle} {...shared} />;
            const merged = segment.merged.map(({ id }) => groups.get(id)!), shown = open.has('other');
            return (
              <li key="other">
                <button type="button" className="rp-row" aria-expanded={shown} onClick={() => toggleOther(merged)}>
                  <Body name={t('ui.chart.other', { count: merged.length })} detail={insideOf(merged, shared.reason).join('、')} amount={segment.amount} color={segment.color} was={before && merged.reduce((sum, { id }) => sum + (before.get(id) ?? 0), 0)} {...shared} />
                  <ChevronDown aria-hidden="true" data-open={shown || undefined} />
                </button>
                <Collapse open={shown}><ul className="rp-children">{merged.map((group) => <GroupRow key={group.id} group={group} open={open} onToggle={toggle} {...shared} />)}</ul></Collapse>
              </li>
            );
          })}
        </ul>
      )}
    </Card>
  );
}

function GroupRow({ group, color, open, onToggle, ...shared }: Shared & { group: Group; color?: string; open: ReadonlySet<string>; onToggle: (id: string) => void }) {
  const { view: { query }, words: { t }, before } = shared;
  const { kind, currency } = query;
  const only = group.children.length === 1 ? group.children[0] : null;
  const name = group.name || t('ui.home.uncategorized');
  const body = <Body name={name} detail={only ? (only.direct ? undefined : only.name) : isVague(group.name) ? insideOf([group], shared.reason).join('、') : undefined} amount={group.total} color={color} was={before && (before.get(group.id) ?? 0)} {...shared} />;
  // 只有一個子分類時展開也是同一個數字，直接看交易。
  if (only) return <li><Link href={childHref(kind, query, group, only)} className="rp-row">{body}<ChevronRight aria-hidden="true" /></Link></li>;
  const shown = open.has(group.id);
  return (
    <li>
      <button type="button" className="rp-row" aria-expanded={shown} onClick={() => onToggle(group.id)}>{body}<ChevronDown aria-hidden="true" data-open={shown || undefined} /></button>
      <Collapse open={shown}>
        <ul className="rp-children">
          {group.children.map((child) => (
            <li key={child.id ?? 'direct'}>
              <Link href={childHref(kind, query, group, child)} className="rp-row rp-child">
                <span className="rp-row-name">{child.direct ? t('ui.reports.direct', { name }) : child.name}</span>
                <Money value={child.total} currency={currency} className="type-amount-row" /><ChevronRight aria-hidden="true" />
              </Link>
            </li>
          ))}
          <li><Link href={groupHref(kind, query, group)} className="rp-link rp-all">{t('ui.reports.seeAll', { name })}<ChevronRight aria-hidden="true" /></Link></li>
        </ul>
      </Collapse>
    </li>
  );
}

function Body({ name, detail, amount, color, was, view, total, words: { t, say }, than }: Shared & { name: string; detail?: string; amount: number; color?: string; /** 比較期是多少。 */ was: number | null }) {
  const change = was === null ? null : amount - was;
  return (
    <>
      {color && <i aria-hidden="true" className="rp-dot" style={{ background: color }} />}
      <span className="rp-row-body">
        <span className="rp-row-name">{name}{detail && <small>{detail}</small>}</span>
        <Money value={amount} currency={view.query.currency} className="type-amount-row" />
        <span className="rp-row-note">
          <span>{percent(amount / total)}</span>
          {change !== null && (
            <span><span className="sr-only">{t('ui.reports.versus', { than: after(than) })} </span>
              {was === 0 ? t('ui.reports.new', { than }) : change === 0 ? t('ui.home.spending.same') : t(change > 0 ? 'ui.reports.more' : 'ui.reports.less', { amount: say(Math.abs(change)) })}
            </span>
          )}
        </span>
      </span>
    </>
  );
}
