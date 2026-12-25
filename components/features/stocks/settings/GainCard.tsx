'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Card, CardHeader } from '@/components/ui/Card';
import { Change } from '@/components/ui/Change';
import { Segmented } from '@/components/ui/Segmented';
import { useGainColor, type GainColor } from '@/lib/displayPreferences';

/** 紅漲綠跌，或綠漲紅跌。按了馬上換，只記在這台裝置，檢視者也能換。 */
export function GainCard() {
  const { t } = useT();
  const [gain, setGain] = useGainColor();
  return (
    <Card aria-labelledby="gain-title">
      <CardHeader id="gain-title" title={t('ui.invest.set.gain')} level={3} />
      <div className="flex flex-wrap items-center gap-x-5 gap-y-3">
        <Segmented<GainColor> label={t('ui.invest.set.gain')} value={gain} onChange={setGain} options={[{ value: 'red', label: t('ui.invest.set.redUp') }, { value: 'green', label: t('ui.invest.set.greenUp') }]} />
        <span className="type-row inline-flex gap-4 font-semibold"><Change percent={1.2} /><Change percent={-1.2} /></span>
      </div>
      <p className="type-sub mt-3 text-text2">{t('ui.invest.set.gainHint')}</p>
    </Card>
  );
}
