'use client';

import { useState, useEffect, useCallback } from 'react';
import { apiGet, apiPatch } from '@/lib/clientApi';
import { Button } from '@/components/ui/button';
import { useT } from '@/components/i18n/I18nProvider';
import { localeTag } from '@/lib/i18n/localeTag';
import { Link2, Plug, RefreshCw } from 'lucide-react';
import { KawaiiEmptyState } from '@/components/icons/KawaiiIcons';

interface McpOAuthConnection {
  clientId: string;
  clientName: string;
  allowCreate: boolean;
  allowUpdateNote: boolean;
  firstConnectedAt: string;
  lastUsedAt: string;
}

export default function McpConnectionsClient() {
  const { locale, t } = useT();
  const dateLocale = localeTag(locale);
  const ta = (key: string, vars?: Record<string, string | number>) => t(`settings.mcpConnections.${key}`, vars);

  const [connections, setConnections] = useState<McpOAuthConnection[]>([]);
  const [loading, setLoading] = useState(true);
  const [listMsg, setListMsg] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const res = await apiGet('/api/user/mcp-oauth-connections');
      setConnections(res.connections || []);
    } catch (e: any) {
      setListMsg(e.message || ta('loadFailed'));
    }
    setLoading(false);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => { load(); }, [load]);

  async function handleAllowCreateChange(clientId: string, next: boolean) {
    setListMsg('');
    try {
      const res = await apiPatch(`/api/user/mcp-oauth-connections/${encodeURIComponent(clientId)}`, { allowCreate: next });
      setConnections((prev) => prev.map((c) => (c.clientId === clientId ? { ...c, allowCreate: res.connection.allowCreate } : c)));
    } catch (e: any) {
      setListMsg(e.message || ta('updateFailed'));
    }
  }

  async function handleAllowUpdateNoteChange(clientId: string, next: boolean) {
    setListMsg('');
    try {
      const res = await apiPatch(`/api/user/mcp-oauth-connections/${encodeURIComponent(clientId)}`, { allowUpdateNote: next });
      setConnections((prev) => prev.map((c) => (c.clientId === clientId ? { ...c, allowUpdateNote: res.connection.allowUpdateNote } : c)));
    } catch (e: any) {
      setListMsg(e.message || ta('allowUpdateNoteUpdateFailed'));
    }
  }

  return (
    <div className="space-y-6">
      <div className="flex items-start gap-3">
        <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-[var(--primary-light-bg)] text-[var(--primary)] shadow-sm">
          <Link2 size={22} aria-hidden="true" />
        </span>
        <div>
          <h2 className="text-2xl font-bold tracking-tight text-[var(--text)]">{ta('title')}</h2>
          <p className="text-sm text-[var(--text-secondary)]">{ta('description')}</p>
        </div>
      </div>

      <div className="kawaii-sticker p-6">
        <div className="flex items-center justify-between mb-4">
          <h3 className="flex items-center gap-2 text-lg font-semibold text-[var(--text)]">
            <Plug size={18} className="text-[var(--primary)]" aria-hidden="true" />
            {ta('listTitle')}
          </h3>
          <Button variant="outline" onClick={load} className="gap-1.5">
            <RefreshCw size={14} aria-hidden="true" />
            {ta('refresh')}
          </Button>
        </div>
        {listMsg && <p className="text-sm text-[var(--danger)] mb-3">{listMsg}</p>}
        {loading ? (
          <p className="text-[var(--text-secondary)]">{t('common.loading')}</p>
        ) : connections.length === 0 ? (
          <div className="empty-state py-6">
            <KawaiiEmptyState variant="cat" size={88} aria-hidden="true" />
            <p className="empty-state-title">{ta('noConnections')}</p>
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="min-w-full text-sm">
              <thead>
                <tr className="border-b text-slate-500">
                  <th className="text-left py-2 pr-4">{ta('colClientName')}</th>
                  <th className="text-left py-2 pr-4">{ta('colFirstConnectedAt')}</th>
                  <th className="text-left py-2 pr-4">{ta('colLastUsedAt')}</th>
                  <th className="text-left py-2 pr-4">{ta('colAllowCreate')}</th>
                  <th className="text-left py-2">{ta('colAllowUpdateNote')}</th>
                </tr>
              </thead>
              <tbody>
                {connections.map((c) => (
                  <tr key={c.clientId} className="border-b last:border-0">
                    <td className="py-3 pr-4 font-medium">{c.clientName}</td>
                    <td className="py-3 pr-4">{new Date(c.firstConnectedAt).toLocaleString(dateLocale)}</td>
                    <td className="py-3 pr-4">{new Date(c.lastUsedAt).toLocaleString(dateLocale)}</td>
                    <td className="py-3 pr-4">
                      <input
                        type="checkbox"
                        checked={c.allowCreate}
                        onChange={(e) => handleAllowCreateChange(c.clientId, e.target.checked)}
                        aria-label={ta('allowCreateLabel')}
                        className="w-4 h-4"
                      />
                    </td>
                    <td className="py-3">
                      <input
                        type="checkbox"
                        checked={c.allowUpdateNote}
                        onChange={(e) => handleAllowUpdateNoteChange(c.clientId, e.target.checked)}
                        aria-label={ta('allowUpdateNoteLabel')}
                        className="w-4 h-4"
                      />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
}
