import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart' show Json, adminMs;
import 'admin_parts.dart';

final _stamp = RegExp(
  r'\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})',
);

/// 伺服器的執行摘要前後都有機器用的時間，去掉以後留下誰觸發的和結果。
String summaryBody(String summary) => summary
    .replaceFirst(RegExp('^${_stamp.pattern}\\s*'), '')
    .replaceAll(RegExp('（完成於 ${_stamp.pattern}）'), '')
    .trim();

/// 股價自動更新的開關與間隔，以及現在就更新一次。
class StocksSection extends StatefulWidget {
  const StocksSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<StocksSection> createState() => _StocksSectionState();
}

class _StocksSectionState extends State<StocksSection> {
  final _settings = SystemSettings();
  final _minutes = TextEditingController();

  /// 還沒存的修改。
  bool? _on;
  bool _typed = false;
  bool _wrong = false;

  @override
  void initState() {
    super.initState();
    _settings.feed.addListener(_fill);
    unawaited(_settings.feed.load());
  }

  @override
  void dispose() {
    _settings.dispose();
    _minutes.dispose();
    super.dispose();
  }

  /// 沒有動過的欄位跟著伺服器的內容。
  void _fill() {
    final now = _settings.feed.data;
    if (now == null || _typed) return;
    _minutes.text = '${now['stockAutoUpdateIntervalMin'] ?? 10}';
  }

  Future<void> _save() async {
    final minutes = int.tryParse(_minutes.text.trim());
    final wrong = minutes == null || minutes < 1 || minutes > 1440;
    setState(() => _wrong = wrong);
    if (wrong) return;
    final done = await _settings.save(context, {
      'stockAutoUpdateEnabled': ?_on,
      'stockAutoUpdateIntervalMin': minutes,
    });
    if (done && mounted) _reset();
  }

  void _reset() => setState(() {
    _on = null;
    _typed = false;
    _wrong = false;
    _settings.act.clear();
    _fill();
  });

  Future<void> _updateNow() async {
    await AdminJob.stocks.start(() async {
      final reply = await ApiClient.instance.adminRunStockPriceUpdate();
      int count(String key) => (reply[key] as num? ?? 0).toInt();
      if (reply['status'] == 'already_running') {
        return (kind: NoticeKind.warn, text: trKey('uiAdminStocksRunning'));
      }
      if (reply['status'] != 'completed') {
        final reason = '${reply['reason'] ?? ''}';
        return (
          kind: NoticeKind.bad,
          text: reason.isEmpty ? trKey('uiAdminStocksFailed') : reason,
        );
      }
      final total = reply['totalSymbols'] is num
          ? count('totalSymbols')
          : count('updatedSymbols');
      if (total == 0) {
        return (kind: NoticeKind.good, text: trKey('uiAdminStocksNothing'));
      }
      final failed = count('failed');
      final vars = {
        'updated': count('updatedSymbols'),
        'total': total,
        'rows': count('updatedRows'),
        'failed': failed,
      };
      return failed > 0
          ? (kind: NoticeKind.warn, text: trKey('uiAdminStocksPartly', vars))
          : (kind: NoticeKind.good, text: trKey('uiAdminStocksDone', vars));
    });
    if (mounted) unawaited(_settings.feed.load());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _settings.changes,
    builder: (context, _) => SectionPage(
      title: trKey('uiAdminSectionsStocks'),
      about: trKey('uiAdminAboutStocks'),
      canWrite: widget.canWrite,
      onRefresh: _settings.feed.load,
      dirty: _on != null || _typed,
      busy: _settings.act.busy,
      children: feedCards(_settings.feed, (data) => [_auto(data), _last(data)]),
    ),
  );

  Widget _auto(Json data) {
    final enabled = data['stockAutoUpdateEnabled'] == true;
    final busy = _settings.act.busy;
    return SettingGroup(
      title: trKey('uiAdminStocksTitle'),
      hint: trKey('uiAdminStocksHint'),
      foot: [
        if (!widget.canWrite)
          ValueList([
            (
              trKey('uiAdminStocksOn'),
              trKey(enabled ? 'uiAdminOn' : 'uiAdminOff'),
            ),
            (
              trKey('uiAdminStocksEvery'),
              trKey('uiAdminValueStocks', {
                'minutes': data['stockAutoUpdateIntervalMin'],
              }),
            ),
          ])
        else ...[
          CheckRow(
            title: trKey('uiAdminStocksOn'),
            hint: trKey('uiAdminStocksOnHint'),
            value: _on ?? enabled,
            onChanged: busy ? null : (on) => setState(() => _on = on),
          ),
          ApField(
            label:
                '${trKey('uiAdminStocksEvery')}（'
                '${trKey('uiAdminStocksMinutes')}）',
            controller: _minutes,
            enabled: !busy,
            helper: trKey('uiAdminStocksEveryHint'),
            error: _wrong ? trKey('uiAdminStocksWrong') : null,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {
              _typed = true;
              _wrong = false;
            }),
          ),
          SaveRow(
            act: _settings.act,
            dirty: _on != null || _typed,
            onSave: _save,
            onReset: _reset,
          ),
        ],
      ],
    );
  }

  Widget _last(Json data) {
    final at = adminMs(data['stockAutoUpdateLastRun']);
    final summary = summaryBody('${data['stockAutoUpdateLastSummary'] ?? ''}');
    return SettingGroup(
      title: trKey('uiAdminStocksLast'),
      hint: widget.canWrite ? trKey('uiAdminStocksNowHint') : null,
      foot: [
        ValueList([
          (
            trKey('uiAdminStocksLastAt'),
            at > 0 ? whenWords(at) : trKey('uiAdminStocksNever'),
          ),
          if (summary.isNotEmpty) (trKey('uiAdminStocksLastResult'), summary),
        ]),
        if (widget.canWrite)
          JobRow(
            job: AdminJob.stocks,
            working: trKey('uiAdminStocksWorking'),
            button: (running) => ApButton.outline(
              label: trKey('uiAdminStocksNow'),
              icon: ApIcons.refreshCw,
              busy: running,
              onPressed: _updateNow,
            ),
          ),
      ],
    );
  }
}
