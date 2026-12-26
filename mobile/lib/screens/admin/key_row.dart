import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../api/admin_security_api.dart';
import '../../api_client.dart';
import '../../format.dart' show intFmt;
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/confirm_dialog.dart';
import '../settings/settings_act.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart';
import 'admin_words.dart' show dateOnlyWords;
import 'key_plan.dart';
import 'key_words.dart';
import 'security_parts.dart';

/// 一種金鑰：多久換一次、現在用哪一把、正在換的時候停在哪一步，以及暫停與恢復。
class KeyRow extends StatefulWidget {
  const KeyRow({
    super.key,
    required this.purpose,
    required this.status,
    required this.canWrite,
  });

  final String purpose;
  final Feed<Json> status;
  final bool canWrite;

  @override
  State<KeyRow> createState() => _KeyRowState();
}

class _KeyRowState extends State<KeyRow> {
  final _act = Act();

  @override
  void dispose() {
    _act.dispose();
    super.dispose();
  }

  String get _name => purposeWords(widget.purpose);

  Future<void> _send({required bool pause}) async => widget.status.put(
    await explainKeys(
      () => withIdentity(
        context,
        () => ApiClient.instance.adminPauseKey(widget.purpose, pause: pause),
      ),
    ),
  );

  Future<void> _resume() async {
    final done = await _act.run(
      () => _send(pause: false),
      unsure: trKey('uiAdminActUnsure'),
      onUnsure: widget.status.load,
    );
    if (done && mounted) {
      apToast(context, trKey('uiAdminKeysResumed', {'name': _name}));
    }
  }

  Future<void> _pause(bool rotating) async {
    _act.clear();
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiAdminKeysPauseAsk', {'name': _name}),
        name: trKey('uiAdminKeysPauseHint'),
        effects: [
          rotating
              ? trKey('uiAdminKeysPauseBatch')
              : trKey('uiAdminKeysPausePlan'),
          trKey('uiAdminKeysPauseSafe'),
        ],
        action: trKey('uiRecurringPause'),
        danger: false,
        run: () => _send(pause: true),
        unsure: trKey('uiAdminActUnsure'),
        onUnsure: widget.status.load,
      ),
    );
    if (done && mounted) {
      apToast(context, trKey('uiAdminKeysPausedDone', {'name': _name}));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _act,
    builder: (context, _) => _content(context, widget.status.data!),
  );

  Widget _content(BuildContext context, Json data) {
    final p = context.ap;
    final schedule = keyRowOf(data['schedules'], widget.purpose);
    final active = adminRows(data['activeKeys'])
        .where(
          (key) =>
              key['purpose'] == widget.purpose && key['status'] == 'active',
        )
        .firstOrNull;
    final rotation = activeRotation(data, widget.purpose);
    final enabled = schedule?['enabled'] == true;
    final stopped =
        schedule?['paused'] == true || rotation?['status'] == 'paused';
    final code = [rotation?['lastErrorCode'], schedule?['lastErrorCode']]
        .map((code) => '${code ?? ''}')
        .where((code) => code.isNotEmpty && code != 'ADMIN_PAUSED')
        .firstOrNull;
    final failedAt = adminMs(schedule?['lastErrorAt']);
    final days = {
      'days': schedule?['intervalDays'],
      'date': dateOnlyWords(adminMs(schedule?['nextRunAt'])),
    };
    final button = trKey(stopped ? 'uiRecurringResume' : 'uiRecurringPause');
    final quiet = ApType.sub.copyWith(color: p.text2);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: _name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_name, style: ApType.row.copyWith(fontWeight: FontWeight.w600)),
          Text(keyAboutWords(widget.purpose), style: quiet),
          const SizedBox(height: 4),
          Text(
            !enabled
                ? trKey('uiAdminKeysNoPlan')
                : schedule?['paused'] == true
                ? trKey('uiAdminKeysPlanPaused', days)
                : trKey('uiAdminKeysPlan', days),
            style: ApType.body,
          ),
          Text(
            active == null
                ? trKey('uiAdminKeysNoKey')
                : trKey('uiAdminKeysCurrent', {
                    'kid': active['kid'],
                    'date': dateOnlyWords(adminMs(active['createdAt'])),
                  }),
            style: quiet,
          ),
          if (rotation != null) ...[
            const SizedBox(height: 12),
            ..._progress(data, rotation, stopped, code != null),
          ],
          if (code != null) ...[
            const SizedBox(height: 12),
            SettingNotice(
              failedAt == 0
                  ? keyCodeWords(code)
                  : '${keyCodeWords(code)}（${whenWords(failedAt)}）',
              kind: NoticeKind.bad,
            ),
          ],
          if (_act.problem case final problem?) ...[
            const SizedBox(height: 12),
            ProblemNotice(problem),
          ],
          if (widget.canWrite && (enabled || rotation != null)) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                container: true,
                button: true,
                label: '$button：$_name',
                excludeSemantics: true,
                onTap: _act.busy
                    ? null
                    : () => stopped ? _resume() : _pause(rotation != null),
                child: ApButton.outline(
                  label: button,
                  icon: stopped ? ApIcons.play : ApIcons.pause,
                  busy: _act.busy,
                  onPressed: () =>
                      stopped ? _resume() : _pause(rotation != null),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _progress(Json data, Json rotation, bool stopped, bool failed) {
    final ready = adminRows(data['readiness'])
        .where((item) => item['rotationId'] == rotation['id'])
        .firstOrNull;
    num of(Object? value) => value as num? ?? 0;
    // 伺服器只在等副本回報時才給檢查的結果，沒有給就是已經通過了。
    final at = keyStep(rotation, ready: ready == null);
    final failedCount = of(ready?['failedCount']);
    final vars = {
      'count': intFmt(of(rotation['reencrypted'])),
      'ready': of(ready?['readyCount']),
      'expected': math.max(
        ready == null
            ? of(data['expectedInstanceCount'])
            : of(ready['expectedCount']),
        of(ready?['observedCount']),
      ),
      'time': whenWords(adminMs(rotation['updatedAt'])),
    };
    final words = stopped
        ? at == 1
              ? trKey('uiAdminKeysStoppedEarly')
              : trKey('uiAdminKeysStopped', vars)
        : at == 1
        ? trKey('uiAdminKeysWaiting', vars)
        : trKey('uiAdminKeysWorking', vars);
    return [
      _Steps(name: _name, at: at, stuck: stopped || failed),
      const SizedBox(height: 8),
      Semantics(
        liveRegion: true,
        child: Text(
          [
            words,
            if (failedCount > 0)
              trKey('uiAdminKeysReadyFailed', {'count': failedCount}),
          ].join(' '),
          style: ApType.body.copyWith(color: context.ap.text2),
        ),
      ),
    ];
  }
}

/// 輪替的四步。做完的是深色，正在做的是紫色，停住的是琥珀色。
class _Steps extends StatelessWidget {
  const _Steps({required this.name, required this.at, required this.stuck});

  final String name;
  final int at;
  final bool stuck;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final steps = [
      for (final (index, label) in [
        trKey('uiAdminKeysStepMade'),
        trKey('uiAdminKeysStepChecked'),
        trKey('uiAdminKeysStepReencrypt'),
        trKey('uiAdminKeysStepFinish'),
      ].indexed)
        Semantics(
          container: true,
          selected: index == at,
          child: Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  width: 4,
                  color: index < at
                      ? p.text
                      : index > at
                      ? p.lineStrong
                      : stuck
                      ? p.warn
                      : p.accent,
                ),
              ),
            ),
            child: Text(
              label,
              semanticsLabel: index < at
                  ? '$label${trKey('uiAdminKeysStepDone')}'
                  : null,
              style: ApType.sub.copyWith(
                color: index == at ? p.text : p.text2,
                fontWeight: index == at ? FontWeight.w700 : null,
              ),
            ),
          ),
        ),
    ];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: trKey('uiAdminKeysSteps', {'name': name}),
      child: bigText(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: steps,
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [for (final step in steps) Expanded(child: step)],
            ),
    );
  }
}
