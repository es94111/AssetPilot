'use client';

import { useState, useEffect, useCallback } from 'react';
import { apiGet, apiPost, apiDelete, apiPatch } from '@/lib/clientApi';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/Input';
import Modal from '@/components/ui/Modal';
import { useT } from '@/components/i18n/I18nProvider';
import { localeTag } from '@/lib/i18n/localeTag';
import { KeyRound, Link2, Plug, RefreshCw } from 'lucide-react';
import {
  KawaiiEmptyState,
  KawaiiLockHeartIcon,
  KawaiiSparkleIcon,
} from '@/components/icons/KawaiiIcons';

interface McpCredential {
  id: string;
  name: string;
  status: 'active' | 'expired' | 'revoked';
  allowCreate: boolean;
  allowUpdateNote: boolean;
  createdAt: string;
  lastUsedAt: string | null;
  expiresAt: string | null;
}

function statusBadgeClass(status: McpCredential['status']): string {
  if (status === 'active') return 'bg-[var(--income-bg)] text-[var(--income)]';
  if (status === 'expired') return 'bg-[var(--warning-bg)] text-[var(--today-text)]';
  return 'bg-[var(--surface-subtle)] text-[var(--text-secondary)]';
}

export default function McpSettingsClient() {
  const { locale, t } = useT();
  const dateLocale = localeTag(locale);
  const ta = (key: string, vars?: Record<string, string | number>) => t(`settings.mcp.${key}`, vars);

  const [credentials, setCredentials] = useState<McpCredential[]>([]);
  const [loading, setLoading] = useState(true);
  const [listMsg, setListMsg] = useState('');

  const [name, setName] = useState('');
  const [expiresAt, setExpiresAt] = useState('');
  const [creating, setCreating] = useState(false);
  const [createError, setCreateError] = useState('');

  const [newToken, setNewToken] = useState('');
  const [copied, setCopied] = useState(false);
  const [oauthCopied, setOauthCopied] = useState(false);
  const [connectionUrl, setConnectionUrl] = useState('/api/mcp');

  useEffect(() => {
    setConnectionUrl(`${window.location.origin}/api/mcp`);
  }, []);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const res = await apiGet('/api/user/mcp-credentials');
      setCredentials(res.credentials || []);
    } catch (e: any) {
      setListMsg(e.message || ta('loadFailed'));
    }
    setLoading(false);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => { load(); }, [load]);

  async function handleCreate(e: React.FormEvent) {
    e.preventDefault();
    setCreateError('');
    const trimmed = name.trim();
    if (!trimmed) { setCreateError(ta('nameRequired')); return; }
    if (trimmed.length > 100) { setCreateError(ta('nameTooLong')); return; }

    setCreating(true);
    try {
      const body: { name: string; expiresAt?: string } = { name: trimmed };
      if (expiresAt) body.expiresAt = new Date(expiresAt).toISOString();
      const res = await apiPost('/api/user/mcp-credentials', body);
      setNewToken(res.token);
      setCopied(false);
      setName('');
      setExpiresAt('');
      await load();
    } catch (e: any) {
      setCreateError(e.message || ta('createFailed'));
    }
    setCreating(false);
  }

  async function handleCopy() {
    try {
      await navigator.clipboard.writeText(newToken);
      setCopied(true);
    } catch (_) {
      setCopied(true);
    }
  }

  async function handleOAuthCopy() {
    try {
      await navigator.clipboard.writeText(connectionUrl);
    } finally {
      setOauthCopied(true);
    }
  }

  async function handleRevoke(id: string) {
    if (!confirm(ta('revokeConfirm'))) return;
    setListMsg('');
    try {
      await apiDelete(`/api/user/mcp-credentials/${encodeURIComponent(id)}`);
      setCredentials((prev) => prev.map((c) => (c.id === id ? { ...c, status: 'revoked' } : c)));
    } catch (e: any) {
      setListMsg(e.message || ta('revokeFailed'));
    }
  }

  async function handleAllowCreateChange(id: string, next: boolean) {
    setListMsg('');
    try {
      const res = await apiPatch(`/api/user/mcp-credentials/${encodeURIComponent(id)}`, { allowCreate: next });
      setCredentials((prev) => prev.map((c) => (c.id === id ? { ...c, allowCreate: res.credential.allowCreate } : c)));
    } catch (e: any) {
      setListMsg(e.message || ta('allowCreateUpdateFailed'));
    }
  }

  async function handleAllowUpdateNoteChange(id: string, next: boolean) {
    setListMsg('');
    try {
      const res = await apiPatch(`/api/user/mcp-credentials/${encodeURIComponent(id)}`, { allowUpdateNote: next });
      setCredentials((prev) => prev.map((c) => (c.id === id ? { ...c, allowUpdateNote: res.credential.allowUpdateNote } : c)));
    } catch (e: any) {
      setListMsg(e.message || ta('allowUpdateNoteUpdateFailed'));
    }
  }

  return (
    <div className="space-y-6">
      <div className="flex items-start gap-3">
        <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-[var(--primary-light-bg)] text-[var(--primary)] shadow-sm">
          <Plug size={22} aria-hidden="true" />
        </span>
        <div>
          <h2 className="text-2xl font-bold tracking-tight text-[var(--text)]">{ta('title')}</h2>
          <p className="text-sm text-[var(--text-secondary)]">{ta('description')}</p>
        </div>
      </div>

      <div className="kawaii-sticker p-6">
        <h3 className="flex items-center gap-2 text-lg font-semibold mb-2 text-[var(--text)]">
          <Link2 size={18} className="text-[var(--primary)]" aria-hidden="true" />
          {ta('oauthTitle')}
        </h3>
        <p className="text-sm text-[var(--text-secondary)] mb-4">{ta('oauthDescription')}</p>
        <div className="flex flex-col gap-3 sm:flex-row sm:items-center">
          <code className="min-w-0 flex-1 p-3 bg-[var(--surface-subtle)] border border-[var(--border)] rounded-xl text-xs break-all text-[var(--text)]">
            {connectionUrl}
          </code>
          <Button onClick={handleOAuthCopy} variant="outline">
            {oauthCopied ? ta('copied') : ta('copyButton')}
          </Button>
        </div>
      </div>

      <div className="kawaii-sticker p-6">
        <h3 className="flex items-center gap-2 text-lg font-semibold mb-4 text-[var(--text)]">
          <KawaiiLockHeartIcon size={18} aria-hidden="true" />
          {ta('createNew')}
        </h3>
        <form onSubmit={handleCreate} className="space-y-4 max-w-md">
          <Input label={ta('nameLabel')} value={name} onChange={(e) => setName(e.target.value)} placeholder={ta('namePlaceholder')} maxLength={100} />
          <Input label={ta('expiresAtLabel')} type="datetime-local" value={expiresAt} onChange={(e) => setExpiresAt(e.target.value)} />
          {createError && <div className="text-[var(--danger)] text-sm">{createError}</div>}
          <Button type="submit" disabled={creating}>{creating ? ta('creating') : ta('createButton')}</Button>
        </form>
      </div>

      <div className="kawaii-sticker p-6">
        <div className="flex items-center justify-between mb-4">
          <h3 className="flex items-center gap-2 text-lg font-semibold text-[var(--text)]">
            <KeyRound size={18} className="text-[var(--primary)]" aria-hidden="true" />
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
        ) : credentials.length === 0 ? (
          <div className="empty-state py-6">
            <KawaiiEmptyState variant="bento" size={88} aria-hidden="true" />
            <p className="empty-state-title">{ta('noCredentials')}</p>
            <p className="empty-state-hint flex items-center gap-1">
              <KawaiiSparkleIcon size={14} aria-hidden="true" />
              <span>{ta('oauthTitle')}</span>
            </p>
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="min-w-full text-sm">
              <thead>
                <tr className="border-b text-slate-500">
                  <th className="text-left py-2 pr-4">{ta('colName')}</th>
                  <th className="text-left py-2 pr-4">{ta('colCreatedAt')}</th>
                  <th className="text-left py-2 pr-4">{ta('colLastUsedAt')}</th>
                  <th className="text-left py-2 pr-4">{ta('colStatus')}</th>
                  <th className="text-left py-2 pr-4">{ta('colAllowCreate')}</th>
                  <th className="text-left py-2 pr-4">{ta('colAllowUpdateNote')}</th>
                  <th className="text-left py-2">{ta('colActions')}</th>
                </tr>
              </thead>
              <tbody>
                {credentials.map((c) => (
                  <tr key={c.id} className="border-b last:border-0">
                    <td className="py-3 pr-4 font-medium">{c.name}</td>
                    <td className="py-3 pr-4">{new Date(c.createdAt).toLocaleString(dateLocale)}</td>
                    <td className="py-3 pr-4">{c.lastUsedAt ? new Date(c.lastUsedAt).toLocaleString(dateLocale) : ta('neverUsed')}</td>
                    <td className="py-3 pr-4">
                      <span className={`px-2 py-1 rounded-full text-xs font-medium ${statusBadgeClass(c.status)}`}>
                        {ta(`status.${c.status}`)}
                      </span>
                    </td>
                    <td className="py-3 pr-4">
                      {c.status === 'active' && (
                        <input
                          type="checkbox"
                          checked={c.allowCreate}
                          onChange={(e) => handleAllowCreateChange(c.id, e.target.checked)}
                          aria-label={ta('allowCreateLabel')}
                          className="w-4 h-4"
                        />
                      )}
                    </td>
                    <td className="py-3 pr-4">
                      {c.status === 'active' && (
                        <input
                          type="checkbox"
                          checked={c.allowUpdateNote}
                          onChange={(e) => handleAllowUpdateNoteChange(c.id, e.target.checked)}
                          aria-label={ta('allowUpdateNoteLabel')}
                          className="w-4 h-4"
                        />
                      )}
                    </td>
                    <td className="py-3">
                      {c.status === 'active' && (
                        <Button variant="outline" onClick={() => handleRevoke(c.id)} className="text-red-500 hover:text-red-700">
                          {ta('revokeButton')}
                        </Button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      <Modal open={!!newToken} onClose={() => { if (copied) setNewToken(''); }} title={ta('tokenModalTitle')}>
        <div className="space-y-4">
          <p className="text-sm text-amber-600">{ta('tokenWarning')}</p>
          <div>
            <label className="block text-sm font-medium text-slate-600 mb-1">{ta('tokenLabel')}</label>
            <code className="block p-3 bg-slate-100 dark:bg-slate-800 rounded-md text-xs break-all">{newToken}</code>
          </div>
          <div>
            <label className="block text-sm font-medium text-slate-600 mb-1">{ta('connectionUrlLabel')}</label>
            <code className="block p-3 bg-slate-100 dark:bg-slate-800 rounded-md text-xs break-all">{connectionUrl}</code>
          </div>
          <Button onClick={handleCopy} variant="outline">{copied ? ta('copied') : ta('copyButton')}</Button>
          <div className="flex justify-end pt-2">
            <Button onClick={() => setNewToken('')} disabled={!copied}>{ta('closeConfirm')}</Button>
          </div>
        </div>
      </Modal>
    </div>
  );
}
