import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/admin_service_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart' show AddRefusal;
import '../settings/settings_act.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import 'admin_attention.dart' show Json;
import 'admin_parts.dart';
import 'service_parts.dart';

/// 通知記帳的辨識服務：網址、模型、金鑰與開放與否。金鑰只看得到有沒有設定。
class AiSection extends StatefulWidget {
  const AiSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<AiSection> createState() => _AiSectionState();
}

class _AiSectionState extends State<AiSection> {
  final _api = ApiClient.instance;
  late final _saved = Feed(_api.adminNotificationAi);
  final _act = Act();
  final _endpoint = TextEditingController();
  final _model = TextEditingController();
  final _key = TextEditingController();

  /// 還沒存的修改。
  bool? _open;
  bool _endpointTyped = false, _modelTyped = false, _removeKey = false;

  /// 按過存好，才說哪一欄沒有填。
  bool _checked = false;

  /// 存的時候別人先改過了：現在的內容，等使用者決定要不要蓋過去。
  Json? _theirs;
  bool _testing = false, _tested = false;

  @override
  void initState() {
    super.initState();
    _saved.addListener(_fill);
    unawaited(_saved.load());
  }

  @override
  void dispose() {
    _saved.dispose();
    _act.dispose();
    _endpoint.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  /// 沒有動過的欄位跟著伺服器的內容。
  void _fill() {
    final now = _saved.data;
    if (now == null) return;
    if (!_endpointTyped) _endpoint.text = '${now['endpoint'] ?? ''}';
    if (!_modelTyped) _model.text = '${now['model'] ?? ''}';
  }

  bool get _dirty =>
      _open != null ||
      _endpointTyped ||
      _modelTyped ||
      _removeKey ||
      _key.text.isNotEmpty;

  void _edit(VoidCallback change) {
    _act.clear();
    setState(() {
      _tested = false;
      change();
    });
  }

  void _reset() => _edit(() {
    _open = null;
    _endpointTyped = _modelTyped = _removeKey = _checked = false;
    _theirs = null;
    _key.clear();
    _fill();
  });

  Future<void> _save() async {
    final endpoint = _endpoint.text.trim(), model = _model.text.trim();
    setState(() => _checked = true);
    if (endpoint.isEmpty || model.isEmpty) return;
    FocusScope.of(context).unfocus();
    final key = _key.text.trim();
    final done = await _act.run(
      () async {
        final data = _saved.data!;
        try {
          final reply = await _api.adminSaveNotificationAi({
            'endpoint': endpoint,
            'model': model,
            'enabled': _open ?? data['enabled'] == true,
            // 伺服器用它認出別人先改過了，不會用舊的內容蓋掉。
            'version': data['version'],
            if (_removeKey)
              'apiKey': null
            else if (key.isNotEmpty)
              'apiKey': key,
          });
          _saved.put({...data, ...reply});
        } on ApiException catch (error) {
          if (error.statusCode != 409) rethrow;
          // 這一次確定沒有存，讀不到現在的內容時也一樣。
          final latest = await _api.adminNotificationAi().then<Json?>(
            (now) => now,
            onError: (_) => null,
          );
          if (latest == null) throw AddRefusal(error.message);
          _theirs = latest;
          _saved.put(latest);
          throw AddRefusal(trKey('uiAdminAiConflict'));
        }
      },
      unsure: trKey('uiAdminActUnsure'),
      onUnsure: _saved.load,
    );
    if (!done || !mounted) return;
    _reset();
    apHaptic(ApHaptic.saved);
    apToast(context, trKey('uiAdminActSaved'));
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _tested = false;
    });
    final done = await _act.run(() async {
      try {
        await _api.adminTestNotificationAi();
      } catch (error) {
        // 別人剛改過設定，畫面上的不是最新的。
        if (error is ApiException && error.statusCode == 409) {
          unawaited(_saved.load());
        }
        final reason = serverReason(error);
        throw reason == null ? error : AddRefusal(reason);
      }
    }, unsure: trKey('uiAppAdminAiTestUnsure'));
    if (!mounted) return;
    setState(() {
      _testing = false;
      _tested = done;
    });
  }

  static List<(String, String)> _facts(Json data) {
    String text(String key) {
      final value = '${data[key] ?? ''}';
      return value.isEmpty ? trKey('uiAdminValueUnset') : value;
    }

    return [
      (
        trKey('uiAdminAiOpen'),
        trKey(
          data['enabled'] == true ? 'uiAdminValueAiOn' : 'uiAdminValueAiOff',
        ),
      ),
      (trKey('uiAdminAiEndpoint'), text('endpoint')),
      (trKey('uiAdminAiModel'), text('model')),
      (
        trKey('uiAdminAiKey'),
        trKey(
          data['hasApiKey'] == true ? 'uiAdminValueSet' : 'uiAdminValueUnset',
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_saved, _act, _key]),
    builder: (context, _) => SectionPage(
      title: trKey('uiAdminSectionsAi'),
      about: trKey('uiAdminAboutAi'),
      canWrite: widget.canWrite,
      onRefresh: _saved.load,
      dirty: _dirty,
      busy: _act.busy && !_testing,
      children: feedCards(
        _saved,
        (data) => [
          SettingGroup(
            title: trKey('uiAdminAiTitle'),
            hint: trKey('uiAdminAiHint'),
            foot: widget.canWrite ? _form(data) : [ValueList(_facts(data))],
          ),
        ],
      ),
    ),
  );

  List<Widget> _form(Json data) {
    final busy = _act.busy;
    final hasKey = data['hasApiKey'] == true;
    final canStore = data['canStoreKey'] == true;
    String? missing(TextEditingController field) =>
        _checked && field.text.trim().isEmpty
        ? trKey('uiAppAdminAiNeed')
        : null;
    return [
      if (!canStore) SettingNotice(trKey('uiAdminAiCannotStore')),
      CheckRow(
        title: trKey('uiAdminAiOpen'),
        hint: trKey('uiAdminAiOpenHint'),
        value: _open ?? data['enabled'] == true,
        onChanged: busy || _removeKey ? null : (on) => _edit(() => _open = on),
      ),
      ApField(
        label: trKey('uiAdminAiEndpoint'),
        controller: _endpoint,
        enabled: !busy,
        helper: trKey('uiAdminAiEndpointHint'),
        error: missing(_endpoint),
        keyboardType: TextInputType.url,
        onChanged: (_) => _edit(() => _endpointTyped = true),
      ),
      ApField(
        label: trKey('uiAdminAiModel'),
        controller: _model,
        enabled: !busy,
        error: missing(_model),
        // 模型名稱有斜線和點，這種鍵盤不會自動改字。
        keyboardType: TextInputType.url,
        onChanged: (_) => _edit(() => _modelTyped = true),
      ),
      ApField(
        label: trKey('uiAdminAiKey'),
        controller: _key,
        enabled: !busy && canStore && !_removeKey,
        obscureText: true,
        helper: trKey(hasKey ? 'uiAdminAiKeySet' : 'uiAdminAiKeyUnset'),
        onChanged: (_) => _edit(() {}),
      ),
      if (hasKey)
        CheckRow(
          title: trKey('uiAdminAiRemoveKey'),
          hint: trKey('uiAdminAiRemoveKeyHint'),
          value: _removeKey,
          onChanged: busy
              ? null
              : (on) => _edit(() {
                  _removeKey = on;
                  _open = on ? false : null;
                  _key.clear();
                }),
        ),
      if (_theirs case final theirs?) ...[
        // 說明寫「看看下面」，要排在內容前面。
        if (_act.problem case final problem?) ProblemNotice(problem),
        Text(trKey('uiAdminAiTheirs'), style: ApType.row),
        ValueList(_facts(theirs)),
      ],
      SaveRow(
        act: _act,
        dirty: _dirty,
        mine: _theirs == null || _act.problem == null,
        onSave: _save,
        onReset: _reset,
      ),
      if (!_dirty) ...[
        if (_act.problem case final problem?) ProblemNotice(problem),
        if (_tested)
          SettingNotice(
            trKey('uiAdminAiTested'),
            kind: NoticeKind.good,
            live: true,
          ),
        if (hasKey && canStore) ...[
          ApButton.outline(
            label: trKey('uiAdminAiTest'),
            icon: ApIcons.plugZap,
            busy: _testing,
            onPressed: busy ? null : _test,
          ),
          Text(
            trKey('uiAdminAiTestHint'),
            style: ApType.sub.copyWith(color: context.ap.text2),
          ),
        ],
      ],
      HowTo(
        trKey('uiAdminAiHowTo'),
        names: const ['NOTIFICATION_AI_SETTINGS_KEY'],
      ),
    ];
  }
}
