import { ChevronDown, Info, TriangleAlert } from 'lucide-react';
import Link from 'next/link';
import type { ReactNode } from 'react';
import { EntryPage, EntrySky } from '@/components/public/EntrySky';
import { getTranslator } from '@/lib/i18n/getDictionary';

export type LegalBlock =
  | { type: 'p'; text: string }
  | { type: 'h3'; text: string }
  | { type: 'ul'; items: string[] }
  | { type: 'note' | 'warning'; text: string };

export interface LegalSection {
  title: string;
  blocks: LegalBlock[];
}

export interface LegalDocumentContent {
  title: string;
  subtitle: string;
  tocTitle: string;
  updatedLabel: string;
  sections: LegalSection[];
  links: { href: string; label: string }[];
}

/** 條款、隱私、MCP 說明這類長文章：上面一條天空，左邊目錄、右邊內文，手機的目錄收起來。 */
export function LegalDocument({ content }: { content: LegalDocumentContent }) {
  const t = getTranslator();
  const contents = (
    <ol className="type-body list-decimal ps-6 text-text2 marker:text-text3">
      {content.sections.map((section, index) => (
        <li key={section.title}><a href={`#s${index + 1}`} className="inline-flex min-h-11 items-center underline-offset-4 hover:text-text hover:underline tablet:min-h-9">{section.title}</a></li>
      ))}
    </ol>
  );
  return (
    <EntryPage>
      <header className="entry-air entry-band">
        <EntrySky />
        <div className="mx-auto max-w-content px-4 pt-2 tablet:px-8">
          <Link href="/" className="type-row inline-flex min-h-11 items-center gap-2.5 font-semibold" aria-label={`AssetPilot ${t('public.common.backHome')}`}>
            <img src="/logo.svg" alt="" width="32" height="32" className="size-8" />
            AssetPilot
          </Link>
          <h1 className="entry-heading mt-8">{content.title}</h1>
          <p className="type-row mt-2 max-w-[38em] text-pretty text-sky-text2">{content.subtitle}</p>
          <p className="type-sub mt-2 text-sky-text2">{content.updatedLabel}</p>
        </div>
      </header>

      <div className="mx-auto grid w-full max-w-content gap-x-12 px-4 pt-4 pb-16 tablet:px-8 desktop:grid-cols-[16rem_minmax(0,1fr)]">
        <nav aria-label={content.tocTitle} className="min-w-0">
          <details className="group/toc rounded-card bg-surface px-4 shadow-card dark:border dark:border-line desktop:hidden forced-colors:border">
            <summary className="type-row flex min-h-12 cursor-pointer list-none items-center justify-between rounded-card font-semibold [&::-webkit-details-marker]:hidden">
              {content.tocTitle}<ChevronDown aria-hidden="true" className="size-5 text-text2 transition-transform duration-[var(--m-expand)] group-open/toc:rotate-180" />
            </summary>
            <div className="border-t border-line py-2">{contents}</div>
          </details>
          <div className="sticky top-6 hidden max-h-[calc(100dvh-3rem)] overflow-y-auto pt-6 desktop:block">
            <p className="type-section mb-1">{content.tocTitle}</p>
            {contents}
          </div>
        </nav>
        <main className="max-w-[42rem] min-w-0">
          {content.sections.map((section, index) => (
            <section key={section.title} id={`s${index + 1}`} aria-labelledby={`s${index + 1}-title`} className="scroll-mt-4 border-line pt-8 not-first:mt-8 not-first:border-t desktop:first:pt-6">
              <h2 id={`s${index + 1}-title`} className="text-xl leading-8 font-bold">{index + 1}. {section.title}</h2>
              {section.blocks.map((block, at) => <Block key={at} block={block} />)}
            </section>
          ))}
          <nav aria-label={t('ui.entry.home.footerNav')} className="type-body mt-12 flex flex-wrap gap-x-6 border-t border-line pt-3">
            {content.links.map((link) => <Link key={link.href} href={link.href} className="inline-flex min-h-11 items-center font-semibold text-accent-text underline-offset-4 hover:underline">{link.label}</Link>)}
          </nav>
        </main>
      </div>
    </EntryPage>
  );
}

/** 長文章的行距比一般介面大。 */
const TEXT = 'text-base leading-7 text-text2 wrap-anywhere';

function Block({ block }: { block: LegalBlock }): ReactNode {
  switch (block.type) {
    case 'h3': return <h3 className="type-section mt-5">{block.text}</h3>;
    case 'ul': return <ul className={`mt-2 list-disc space-y-1.5 ps-5 ${TEXT}`}>{block.items.map((item) => <li key={item}>{item}</li>)}</ul>;
    case 'note':
    case 'warning': {
      const warning = block.type === 'warning', Icon = warning ? TriangleAlert : Info;
      return (
        <p className={`mt-4 flex gap-3 rounded-control px-4 py-3 text-base leading-7 text-text forced-colors:border ${warning ? 'bg-warn-soft' : 'bg-surface2'}`}>
          <Icon aria-hidden="true" className={`mt-1 size-5 shrink-0 ${warning ? 'text-warn' : 'text-text2'}`} />
          <span className="min-w-0">{block.text}</span>
        </p>
      );
    }
    default: return <p className={`mt-3 ${TEXT}`}>{block.text}</p>;
  }
}
