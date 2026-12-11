// @ts-nocheck
import { NextResponse } from 'next/server';
import { requireAdmin } from '../../../../lib/apiHelpers';
import { getDB, queryOne, queryAll, saveDB } from '../../../../lib/db';
import { uid } from '../../../../lib/loginHelpers';
import { parseLegacyReportScheduleUpdate } from '../../../../lib/adminSafeUpdates';

const SCHEDULE_FREQ_VALUES = ['off', 'daily', 'weekly', 'monthly'];
const REPORT_SCHEDULE_MAX_TARGETS = 50;

function parseUserIdList(raw) {
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed)) return parsed.map(String).filter(Boolean);
  } catch (_) {}
  return [];
}

function getReportSchedule() {
  const row = queryOne(
    'SELECT report_schedule_freq, report_schedule_hour, report_schedule_weekday, report_schedule_day_of_month, report_schedule_last_run, report_schedule_last_summary, report_schedule_user_ids FROM system_settings WHERE id = 1'
  );
  const safe = (v, min, max, fallback) => {
    const n = Number(v);
    if (!Number.isFinite(n)) return fallback;
    return Math.min(max, Math.max(min, n));
  };
  return {
    freq: SCHEDULE_FREQ_VALUES.includes(row?.report_schedule_freq) ? row.report_schedule_freq : 'off',
    hour: safe(row?.report_schedule_hour, 0, 23, 9),
    weekday: safe(row?.report_schedule_weekday, 0, 6, 1),
    dayOfMonth: safe(row?.report_schedule_day_of_month, 1, 28, 1),
    lastRun: Number(row?.report_schedule_last_run) || 0,
    lastSummary: row?.report_schedule_last_summary || '',
    userIds: parseUserIdList(row?.report_schedule_user_ids),
  };
}

export async function GET(request) {
  const auth = await requireAdmin(request);
  if (auth instanceof NextResponse) return auth;

  const s = getReportSchedule();
  return NextResponse.json({
    deprecated: true,
    freq: s.freq,
    hour: s.hour,
    weekday: s.weekday,
    dayOfMonth: s.dayOfMonth,
    userIds: s.userIds,
    lastRun: s.lastRun,
    lastRunText: s.lastRun ? new Date(s.lastRun).toISOString() : '',
    lastSummary: s.lastSummary,
  });
}

export async function PUT(request) {
  const auth = await requireAdmin(request);
  if (auth instanceof NextResponse) return auth;

  let body;
  try { body = await request.json(); } catch { body = null; }

  // 部分更新：省略欄位保留 system_settings 現值，提供值嚴格驗證（不 clamp 靜默修正）。
  // userIds 省略時保留現有清單且不得停用任何人；只有明確提供 userIds 陣列時，
  // 才做完整目標清單同步（包含停用未列出者）。
  const current = getReportSchedule();
  const parsed = parseLegacyReportScheduleUpdate(body, current, REPORT_SCHEDULE_MAX_TARGETS);
  if (!parsed.ok) {
    return NextResponse.json({ error: parsed.error }, { status: 400 });
  }
  const { freq, hour, weekday, dayOfMonth } = parsed.next;
  const validIds = parsed.userIdsProvided
    ? parsed.next.userIds.filter(id => !!queryOne('SELECT id FROM users WHERE id = ?', [id]))
    : parsed.next.userIds;

  const db = getDB();
  db.run(
    'UPDATE system_settings SET report_schedule_freq = ?, report_schedule_hour = ?, report_schedule_weekday = ?, report_schedule_day_of_month = ?, report_schedule_user_ids = ?, updated_at = ?, updated_by = ? WHERE id = 1',
    [freq, hour, weekday, dayOfMonth, JSON.stringify(validIds), Date.now(), auth.userId]
  );

  if (freq !== 'off' && parsed.userIdsProvided) {
    const nowMs = Date.now();
    for (const uid_ of validIds) {
      const existing = queryOne('SELECT id, notify_email FROM report_schedules WHERE user_id = ? AND freq = ? ORDER BY notify_email DESC, id LIMIT 1', [uid_, freq]);
      if (existing) {
        if (existing.notify_email === 0) continue;
        db.run(
          'UPDATE report_schedules SET hour = ?, weekday = ?, day_of_month = ?, enabled = 1, updated_at = ? WHERE id = ?',
          [hour, weekday, dayOfMonth, nowMs, existing.id]
        );
      } else {
        const id = `rs_${nowMs}_${uid().slice(0, 8)}`;
        db.run(
          'INSERT INTO report_schedules (id, user_id, freq, hour, weekday, day_of_month, enabled, last_run, last_summary, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, 1, 0, ?, ?, ?)',
          [id, uid_, freq, hour, weekday, dayOfMonth, '', nowMs, nowMs]
        );
      }
    }
    const allRows = queryAll('SELECT id, user_id FROM report_schedules WHERE freq = ?', [freq]);
    for (const r of allRows) {
      if (!validIds.includes(r.user_id)) {
        db.run('UPDATE report_schedules SET enabled = 0, updated_at = ? WHERE id = ?', [Date.now(), r.id]);
      }
    }
  } else if (freq !== 'off') {
    // 未明確提供 userIds：只把時間欄位同步到現有清單使用者既有的同頻率排程，
    // 不新增、不啟用、也不停用任何人的排程。
    const nowMs = Date.now();
    for (const uid_ of validIds) {
      db.run(
        'UPDATE report_schedules SET hour = ?, weekday = ?, day_of_month = ?, updated_at = ? WHERE user_id = ? AND freq = ?',
        [hour, weekday, dayOfMonth, nowMs, uid_, freq]
      );
    }
  }

  saveDB();
  return NextResponse.json({ success: true, freq, hour, weekday, dayOfMonth, userIds: validIds });
}
