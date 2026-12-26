import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../api/invoices_api.dart';
import '../../l10n.dart';
import '../../ledger_clock.dart';
import '../../ui/ui.dart';
import '../plan/plan_save.dart' show planUncertain;
import '../settings/settings_parts.dart'
    show NoticeKind, SettingNotice, UnreadNotice, bigText;
import '../transactions/tx_filter.dart' show txToday;
import 'invoice_match.dart';
import 'invoice_words.dart';
import 'invoices_store.dart';

/// 可以直接選的期別：兩年。更早的用搜尋找。
const invoicePeriods = 12;

typedef _Outcome = ({NoticeKind kind, String title, String text});

/// 向發票存摺拿新發票。伺服器一次拿一期，拿的期間離開也會做完。
class SyncCard extends StatefulWidget {
  const SyncCard({super.key, required this.store, required this.onSettings});

  final InvoicesStore store;
  final VoidCallback onSettings;

  @override
  State<SyncCard> createState() => _SyncCardState();
}

class _SyncCardState extends State<SyncCard> {
  final _periods = recentPeriods(LedgerDate.ymd(txToday()), invoicePeriods);
  late String _period = _periods.first;
  bool _busy = false;
  _Outcome? _outcome;

  Future<void> _sync() async {
    final store = widget.store;
    final period = _period;
    final name = periodName(period);
    setState(() {
      _busy = true;
      _outcome = null;
    });
    _Outcome outcome;
    try {
      final reply = await sendChange(
        () => store.run(() => ApiClient.instance.syncInvoices(period)),
      );
      final imported = reply['imported'] as int;
      final matched = reply['matched'] as int? ?? 0;
      outcome = (
        kind: NoticeKind.good,
        title: imported > 0
            ? trKey('uiInvoicesSyncDone', {'period': name, 'count': imported})
            : trKey('uiInvoicesSyncNothing', {'period': name}),
        text: matched > 0
            ? trKey('uiInvoicesSyncMatched', {'count': matched})
            : '',
      );
    } catch (error) {
      outcome = error is ApiException && error.code == 'InvoiceSyncInProgress'
          ? (
              kind: NoticeKind.info,
              title: trKey('uiInvoicesSyncRunning'),
              text: trKey('uiInvoicesSyncRunningHint'),
            )
          : planUncertain(error)
          ? (
              kind: NoticeKind.warn,
              title: trKey('uiInvoicesSyncUnsure'),
              text: trKey('uiInvoicesSyncUnsureHint'),
            )
          : (
              kind: NoticeKind.bad,
              title: trKey('uiInvoicesSyncFailed', {'period': name}),
              text: invoiceReason(error),
            );
      // 沒做完也可能已經拿到幾張，金鑰也可能剛失效。
      if (mounted) {
        unawaited(store.unlinked.reload());
        unawaited(store.loadSettings());
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _outcome = outcome;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final settings = store.settings;
    if (settings == null) {
      return store.settingsFailed
          ? UnreadNotice(
              trKey('uiInvoicesSettingsLoadFailed'),
              onRetry: store.loadSettings,
            )
          : const ApSkeleton(
              child: ApBone(height: 48, radius: ApCorner.control),
            );
    }
    if (!settings.configured) {
      return SettingNotice(
        trKey('uiInvoicesSettingsServerHint'),
        title: trKey('uiInvoicesSettingsServerTitle'),
        kind: NoticeKind.info,
      );
    }
    if (!settings.connected) {
      return SettingNotice(
        trKey('uiInvoicesSettingsConnectHint'),
        title: trKey('uiInvoicesSettingsConnectTitle'),
        kind: NoticeKind.info,
        action: ApButton.outline(
          label: trKey('uiInvoicesSettingsConnect'),
          onPressed: widget.onSettings,
        ),
      );
    }
    final outcome = _outcome;
    final select = ApSelect<String>(
      label: trKey('uiInvoicesSyncPeriod'),
      options: [
        for (final period in _periods) ApOption(period, periodName(period)),
      ],
      value: _period,
      onChanged: _busy ? null : (period) => setState(() => _period = period),
    );
    final start = ApButton.outline(
      label: trKey('uiInvoicesSyncStart'),
      icon: ApIcons.refreshCw,
      busy: _busy,
      onPressed: _sync,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ApCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (bigText(context)) ...[
                select,
                start,
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 8,
                  children: [
                    Expanded(child: select),
                    start,
                  ],
                ),
              if (_busy)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    trKey('uiInvoicesSyncBusy'),
                    style: ApType.sub.copyWith(color: context.ap.text2),
                  ),
                ),
            ],
          ),
        ),
        if (outcome != null) ...[
          const SizedBox(height: 12),
          SettingNotice(
            outcome.text,
            title: outcome.title,
            kind: outcome.kind,
            live: true,
          ),
        ],
      ],
    );
  }
}
