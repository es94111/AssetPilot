import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/settings_act.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart';
import 'admin_parts.dart';

/// 伺服器的時鐘準不準。這裡只能量出差多少，要改時鐘得到主機上設定。
class TimeSection extends StatefulWidget {
  const TimeSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<TimeSection> createState() => _TimeSectionState();
}

class _TimeSectionState extends State<TimeSection> {
  final _time = Feed<Json>(ApiClient.instance.adminServerTime);
  final _sync = Act(), _clear = Act();
  ({num offset, String host})? _checked;

  @override
  void initState() {
    super.initState();
    unawaited(_time.load());
  }

  @override
  void dispose() {
    _time.dispose();
    _sync.dispose();
    _clear.dispose();
    super.dispose();
  }

  Future<void> _compare() async {
    setState(() => _checked = null);
    final done = await _sync.run(() async {
      final reply = await ApiClient.instance.adminNtpSync();
      _checked = (
        offset: reply['offsetMs'] as num? ?? 0,
        host: '${reply['host'] ?? ''}',
      );
    }, onUnsure: _time.load);
    if (done && mounted) unawaited(_time.load());
  }

  Future<void> _reset() async {
    final done = await _clear.run(
      ApiClient.instance.adminResetTimeOffset,
      onUnsure: _time.load,
    );
    if (!done || !mounted) return;
    setState(() => _checked = null);
    apToast(context, trKey('uiAdminClockCleared'));
    unawaited(_time.load());
  }

  String _drift(num ms) => ms.abs() < 1000
      ? trKey('uiAdminClockExact')
      : ms > 0
      ? trKey('uiAdminClockSlow', {'gap': spanWords(ms)})
      : trKey('uiAdminClockFast', {'gap': spanWords(ms)});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_time, _sync, _clear]),
    builder: (context, _) => SectionPage(
      title: trKey('uiAdminSectionsTime'),
      about: trKey('uiAdminAboutTime'),
      canWrite: widget.canWrite,
      onRefresh: _time.load,
      children: feedCards(_time, (data) => [_clock(data)]),
    ),
  );

  Widget _clock(Json data) {
    final asked = _time.askedAt!.millisecondsSinceEpoch;
    final saved = _time.savedAt!.millisecondsSinceEpoch;
    final now = adminMs(data['realNow']);
    final gap = now - (asked + saved) / 2, slack = (saved - asked) / 2;
    final offset = data['offsetMs'] as num? ?? 0;
    final off = gap.abs() - slack > clockLimit;
    final zone = '${data['timezone'] ?? ''}';
    return SettingGroup(
      title: trKey('uiAdminClockTitle'),
      hint: trKey('uiAdminClockHint'),
      foot: [
        if (off)
          SettingNotice(trKey('uiAdminClockOff', {'gap': spanWords(gap)}))
        else if (offset.abs() >= offsetLimit)
          SettingNotice(trKey('uiAdminClockOffset')),
        ValueList([
          (trKey('uiAdminClockNow'), exactWords(now)),
          (
            trKey('uiAdminClockDevice'),
            gap.abs() - slack < 1000
                ? trKey('uiAdminValueTimeFine')
                : gap > 0
                ? trKey('uiAdminClockAhead', {'gap': spanWords(gap)})
                : trKey('uiAdminClockBehind', {'gap': spanWords(gap)}),
          ),
          (
            trKey('uiAdminClockStandard'),
            offset == 0 ? trKey('uiAdminClockNever') : _drift(offset),
          ),
          (trKey('uiAdminClockZone'), zone.isEmpty ? 'UTC' : zone),
          (
            trKey('uiAdminClockUp'),
            spanWords((data['uptimeSeconds'] as num? ?? 0) * 1000),
          ),
        ]),
        if (widget.canWrite)
          Wrap(
            spacing: 8,
            children: [
              ApButton.outline(
                label: trKey('uiAdminClockCompare'),
                icon: ApIcons.refreshCw,
                busy: _sync.busy,
                onPressed: _clear.busy ? null : _compare,
              ),
              if (offset != 0)
                ApButton.text(
                  label: trKey('uiAdminClockClear'),
                  busy: _clear.busy,
                  onPressed: _sync.busy ? null : _reset,
                ),
            ],
          ),
        if (_checked case final checked?)
          SettingNotice(
            trKey('uiAdminClockResult', {
              'host': checked.host,
              'result': _drift(checked.offset),
            }),
            kind: checked.offset.abs() >= offsetLimit
                ? NoticeKind.warn
                : NoticeKind.good,
            live: true,
          ),
        if (_sync.problem ?? _clear.problem case final problem?)
          ProblemNotice(problem),
        if (widget.canWrite) ...[
          Text(
            trKey('uiAdminClockFix'),
            style: ApType.body.copyWith(fontWeight: FontWeight.w600),
          ),
          Text(
            trKey('uiAdminClockHowTo'),
            style: ApType.sub.copyWith(color: context.ap.text2),
          ),
        ],
      ],
    );
  }
}
