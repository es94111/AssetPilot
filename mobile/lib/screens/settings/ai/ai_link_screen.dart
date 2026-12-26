import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../api/connect_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ledger_pages.dart';
import '../../../ui/ui.dart';
import '../../plan/plan_widgets.dart' show PlanFact, PlanForm;
import '../confirm_dialog.dart';
import '../connect/connect_parts.dart';
import '../connect/connect_words.dart';
import '../connect/expiry_field.dart';
import '../settings_act.dart';
import '../settings_feed.dart';
import '../settings_parts.dart';
import 'read_tools.dart';

/// 一個 AI 工具能做什麼。寫入的開關按了馬上生效，期限和查詢要按儲存。
class AiLinkScreen extends StatefulWidget {
  const AiLinkScreen({
    super.key,
    required this.link,
    required this.connections,
    required this.credentials,
  });

  final AiLink link;
  final Feed<List<AiLink>> connections;
  final Feed<List<AiCredential>> credentials;

  @override
  State<AiLinkScreen> createState() => _AiLinkScreenState();
}

class _AiLinkScreenState extends State<AiLinkScreen>
    with FollowsFeed<AiLinkScreen, AiLink> {
  /// 開關的失敗寫在開關下面，儲存的寫在儲存的按鈕上面。
  final _switch = Act(), _save = Act();

  /// 剛按下的開關，先照要變成的樣子顯示。
  final _wanted = <String, bool>{};
  bool _turning = false;

  /// 自己勾過的查詢。沒動過的照清單上的，別處剛改的才不會被蓋回去。
  final _picked = <String, bool>{};
  var _term = Term.start(Period.keep);

  /// 清單裡這一筆是從哪裡讀來的。
  late final Feed<Object?> _source = widget.link.oauth
      ? widget.connections
      : widget.credentials;

  @override
  List<Feed<Object?>> get feeds => [_source];

  @override
  AiLink? find() => aiLinks(
    widget.connections.data ?? const [],
    widget.credentials.data ?? const [],
  ).where(widget.link.same).firstOrNull;

  @override
  void initState() {
    item = widget.link;
    super.initState();
  }

  @override
  void dispose() {
    _switch.dispose();
    _save.dispose();
    super.dispose();
  }

  /// 沒有設定過就是全部都能用。
  static List<String> _toolsOf(AiLink link) => switch (link.readTools) {
    final tools? => knownOptions(tools, readTools),
    null => [for (final (tool, _) in readTools) tool],
  };

  List<String> get _tools {
    final now = _toolsOf(item);
    return [
      for (final (tool, _) in readTools)
        if (_picked[tool] ?? now.contains(tool)) tool,
    ];
  }

  bool get _toolsChanged => _tools.join(' ') != _toolsOf(item).join(' ');
  bool get _changed => _toolsChanged || _term.period != Period.keep;
  bool get _busy => _turning || _save.busy;

  Future<void> _turn(String permission, bool on) async {
    setState(() {
      _wanted[permission] = on;
      _turning = true;
    });
    final done = await _switch.run(
      () => ApiClient.instance.editAiLink(item, {permission: on}),
    );
    if (!mounted) return;
    await _source.load();
    if (!mounted) return;
    setState(() {
      _turning = false;
      // 改好了但重讀失敗時，清單還是舊的，留著選好的樣子。
      if (!done || _source.error == null) _wanted.remove(permission);
    });
  }

  Future<void> _store() async {
    if (_busy || !_term.valid) return;
    final done = await _save.run(
      () => ApiClient.instance.editAiLink(item, {
        if (_toolsChanged) 'readTools': _tools,
        if (_term.period != Period.keep) 'expiresAt': _term.expiresAt,
      }),
      unsure: trKey('uiPlanUnsure'),
    );
    if (!mounted) return;
    unawaited(_source.load());
    if (!done) return;
    apToast(context, trKey('uiApiHookSaved'));
    apClose(context);
  }

  Future<void> _cut() async {
    final link = item;
    final oauth = link.oauth;
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey(oauth ? 'uiAiCutTitle' : 'uiAiPatRevokeTitle'),
        name: link.name,
        detail: usedWords(link.lastUsedAt),
        effects: oauth
            ? [
                trKey('uiAiCutEffect'),
                trKey('uiAiCutAgain'),
                trKey('uiAiCutKeep'),
              ]
            : [
                trKey('uiAiPatRevokeEffect'),
                trKey('uiAiPatRevokeNoUndo'),
                trKey('uiAiCutKeep'),
              ],
        action: trKey(oauth ? 'uiAiCutAction' : 'uiApiRevoke'),
        run: () => goneIsDone(() => ApiClient.instance.cutAiLink(link)),
        onUnsure: _source.load,
      ),
    );
    if (!done || !mounted) return;
    apToast(
      context,
      trKey(oauth ? 'uiAiCutDone' : 'uiApiTokenRevokeDone', {
        'name': link.name,
      }),
    );
    apClose(context);
    unawaited(_source.load());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_switch, _save]),
    builder: (context, _) => PopScope(
      canPop: !_changed && !_busy,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || _busy) return;
        if (await PlanForm.leave(context) && context.mounted) apClose(context);
      },
      child: KeepOpen(
        child: ApScaffold(
          title: trKey('uiShellTabsAi'),
          bottom: _changed ? _bottom() : null,
          body: AbsorbPointer(
            absorbing: _save.busy,
            child: SettingsBody(
              onRefresh: _source.load,
              first: [_facts(), _writes()],
              second: [_reads()],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _bottom() => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: ApLayout.form - 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_save.problem case final problem?) ...[
            ProblemNotice(problem),
            const SizedBox(height: 12),
          ],
          ApButton(
            label: trKey(_save.problem == null ? 'commonSave' : 'uiAppRetry'),
            large: true,
            busy: _save.busy,
            onPressed: _turning || !_term.valid ? null : _store,
          ),
        ],
      ),
    ),
  );

  Widget _facts() => SettingGroup(
    title: item.name,
    hint: item.oauth ? null : trKey('uiAiListPersonal'),
    foot: [
      Column(
        children: [
          PlanFact(
            trKey('uiApiLastUsed'),
            Text(switch (item.lastUsedAt) {
              final at? => connectWhen(at),
              null => trKey('uiApiNeverUsed'),
            }),
          ),
          PlanFact(
            trKey(item.oauth ? 'uiAiSheetSince' : 'uiApiCreated'),
            Text(connectWhen(item.since)),
          ),
          PlanFact(
            trKey('uiApiExpires'),
            Text(switch (item.expiresAt) {
              final at? => connectDay(at),
              null => trKey('uiApiNoExpiry'),
            }),
          ),
        ],
      ),
      ApButton.danger(
        label: trKey(item.oauth ? 'uiAiCutAction' : 'uiApiRevoke'),
        onPressed: _busy ? null : _cut,
      ),
    ],
  );

  Widget _writes() => SettingGroup(
    title: trKey('uiAiSheetCan'),
    hint: trKey('uiAiSheetReadWhat'),
    rows: [
      ApSwitchRow(
        title: trKey('uiAiCanCreate'),
        subtitle: trKey('uiAiSheetCreateHint'),
        value: _wanted['allowCreate'] ?? item.allowCreate,
        onChanged: _busy ? null : (on) => _turn('allowCreate', on),
      ),
      ApSwitchRow(
        title: trKey('uiAiCanNote'),
        subtitle: trKey('uiAiSheetNoteHint'),
        value: _wanted['allowUpdateNote'] ?? item.allowUpdateNote,
        onChanged: _busy ? null : (on) => _turn('allowUpdateNote', on),
      ),
    ],
    foot: [
      if (_switch.problem case final problem?) ProblemNotice(problem),
      Text(
        trKey('uiAiSheetNever'),
        style: ApType.sub.copyWith(color: context.ap.text2),
      ),
    ],
  );

  Widget _reads() => ApCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 20,
      children: [
        ExpiryField(
          term: _term,
          now: switch (item.expiresAt) {
            final at? => trKey('uiApiExpiresOn', {'date': connectDay(at)}),
            null => trKey('uiApiNoExpiry'),
          },
          error: _term.valid ? null : trKey('uiApiNeedDate'),
          onChanged: (term) => setState(() => _term = term),
        ),
        Checks(
          label: trKey('uiAiSheetRead'),
          options: readTools,
          selected: _tools,
          onToggle: (tool) =>
              setState(() => _picked[tool] = !_tools.contains(tool)),
        ),
      ],
    ),
  );
}
