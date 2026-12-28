'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Row } from '@/components/ui/Row';
import { appleAuthorizeURL } from '@/lib/appleWebLogin';
import { withStepUp } from '@/lib/reauthClient';
import { StepUpError } from './Reauth';
import { useAct } from './shared/act';
import type { Confirmation } from './shared/Confirm';

function appleAccountAction(url: string) {
  return withStepUp(proof => fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(proof),
  }));
}

export default function AppleLinkSettings({ linked, webEnabled, globallyEnabled, onlyMethod, onChange, onConfirm }: {
  linked: boolean;
  webEnabled: boolean;
  globallyEnabled: boolean;
  onlyMethod: boolean;
  onChange: () => void;
  onConfirm: (item: Confirmation) => void;
}) {
  const { t } = useT();
  const { busy, error, run } = useAct(onChange);
  const [unlinked, setUnlinked] = useState(false);
  const active = linked && !unlinked;
  const link = () => run(async () => {
    const result = await appleAccountAction('/api/account/link-apple/start');
    window.location.assign(appleAuthorizeURL(result.url));
  });
  const unlink = () => onConfirm({
    title: t('ui.settings.methods.unlinkAppleTitle'),
    action: t('ui.settings.methods.unlink'),
    danger: true,
    effects: [t('ui.settings.methods.unlinkAppleEffect')],
    blocked: onlyMethod ? t('ui.settings.methods.unlinkAppleBlocked') : undefined,
    run: () => appleAccountAction('/api/account/unlink-apple'),
    done: t('ui.settings.methods.appleUnlinked'),
    onDone: () => { setUnlinked(true); onChange(); },
    onUnsure: onChange,
    focusAfter: 'sign-in-methods',
  });

  if (!active && !webEnabled) return null;
  return (
    <li>
      <Row title="Apple" detail={t(active ? webEnabled ? 'ui.settings.methods.appleOn' : globallyEnabled ? 'ui.settings.methods.appleNative' : 'ui.settings.methods.appleIdle' : 'ui.settings.methods.appleOff')}
        amount={active
          ? <Button type="button" variant="outline" size="sm" onClick={unlink}>{t('ui.settings.methods.unlink')}</Button>
          : <Button type="button" variant="outline" size="sm" loading={busy} onClick={link}>{t('ui.settings.methods.linkApple')}</Button>}
      />
      {error && <div className="px-(--pad) pb-3"><StepUpError flush error={error} /></div>}
    </li>
  );
}
