import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/admin_security_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/confirm_dialog.dart';
import '../settings/settings_act.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import '../settings/settings_words.dart';
import 'admin_attention.dart' show Json, adminMs, adminPurposes, purposeWords;
import 'admin_parts.dart';
import 'key_plan.dart';
import 'key_words.dart';
import 'security_parts.dart';

/// 自動輪替的設定。第一次打開某一種之前，要確認備份，也要再看一次會發生什麼。
class KeySettings extends StatefulWidget {
  const KeySettings({
    super.key,
    required this.status,
    required this.draft,
    required this.act,
  });

  final Feed<Json> status;

  /// 還沒存的修改放在頁面上，離開前才知道要不要問。
  final ValueNotifier<KeyDraft> draft;
  final Act act;

  @override
  State<KeySettings> createState() => _KeySettingsState();
}

class _KeySettingsState extends State<KeySettings> {
  final _days = {
    for (final purpose in adminPurposes) purpose: TextEditingController(),
  };
  final _instances = TextEditingController();

  /// 按過「存好修改」才寫出哪裡不對。
  bool _checked = false;

  KeyDraft get _draft => widget.draft.value;
  KeyForm get _form => KeyForm(widget.status.data!, _draft);

  @override
  void initState() {
    super.initState();
    _fill();
    widget.status.addListener(_fill);
    widget.draft.addListener(_fill);
  }

  @override
  void dispose() {
    widget.status.removeListener(_fill);
    widget.draft.removeListener(_fill);
    _instances.dispose();
    for (final field in _days.values) {
      field.dispose();
    }
    super.dispose();
  }

  /// 沒有動過的欄位跟著伺服器的內容。
  void _fill() {
    final form = _form;
    void put(TextEditingController field, String text) {
      if (field.text != text) field.text = text;
    }

    put(_instances, form.instances);
    for (final purpose in adminPurposes) {
      put(_days[purpose]!, form.plans[purpose]!.days);
    }
  }

  void _set(KeyDraft next) {
    widget.act.clear();
    widget.draft.value = next;
  }

  void _reset() {
    setState(() => _checked = false);
    _set(const KeyDraft());
  }

  Future<void> _send(Json body) async {
    final status = await explainKeys(
      () => withIdentity(context, () => ApiClient.instance.adminSaveKeys(body)),
    );
    widget.status.put(status);
  }

  Future<void> _save() async {
    final form = _form;
    setState(() => _checked = true);
    if (form.wrong || form.needsBackup) return;
    final opening = form.newlyOn, body = form.body;
    widget.act.clear();
    final bool done;
    if (opening.isEmpty) {
      done = await widget.act.run(
        () => _send(body),
        unsure: trKey('uiAdminActUnsure'),
        onUnsure: widget.status.load,
      );
    } else {
      // 失敗的原因寫在視窗裡，所以直接在裡面送出。
      done = await askAndRun(
        context,
        Confirmation(
          title: trKey('uiAdminKeysOpenAsk'),
          name: [
            for (final purpose in opening)
              trKey('uiAdminKeysOpenItem', {
                'name': purposeWords(purpose),
                'days': form.plans[purpose]!.days.trim(),
              }),
          ].join('\n'),
          detail: trKey('uiAdminKeysOpenHint'),
          effects: [
            trKey('uiAdminKeysOpenWait'),
            trKey('uiAdminKeysOpenRewrite'),
            trKey('uiAdminKeysOpenKeep'),
          ],
          action: trKey('uiAdminKeysOpenGo'),
          danger: false,
          run: () => _send(body),
          unsure: trKey('uiAdminActUnsure'),
          onUnsure: widget.status.load,
        ),
      );
    }
    if (!done || !mounted) return;
    _reset();
    apHaptic(ApHaptic.saved);
    apToast(context, trKey('uiAdminActSaved'));
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.status.data!;
    final busy = widget.act.busy;
    final form = _form;
    final backup = adminMs(data['backupConfirmedAt']);
    return SettingGroup(
      title: trKey('uiAdminKeysSettings'),
      hint: trKey('uiAdminKeysSettingsHint'),
      foot: data['keyringEnabled'] != true
          ? [
              SettingNotice(
                trKey('uiAdminKeysSettingsOff'),
                kind: NoticeKind.info,
              ),
            ]
          : [
              for (final purpose in adminPurposes) ...[
                _plan(form, purpose, busy),
                Divider(height: 1, color: context.ap.line),
              ],
              ApField(
                label: trKey('uiAdminKeysExpected'),
                controller: _instances,
                enabled: !busy,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                helper: trKey('uiAdminKeysExpectedHint'),
                error: _checked && form.wrongInstances
                    ? trKey('uiAdminKeysWrongInstances')
                    : null,
                onChanged: (text) => _set(_draft.edit(instances: text)),
              ),
              if (backup > 0)
                SettingNotice(
                  trKey('uiAdminKeysBackupDone', {'time': whenWords(backup)}),
                  kind: NoticeKind.good,
                )
              else
                CheckRow(
                  title: trKey('uiAdminKeysConfirmBackup'),
                  hint: trKey('uiAdminKeysConfirmBackupHint'),
                  value: form.backup,
                  onChanged: busy
                      ? null
                      : (on) => _set(_draft.edit(backup: on)),
                ),
              if (_checked && form.needsBackup)
                SettingNotice(
                  trKey('uiAdminKeysCodesBACKUPNOTCONFIRMED'),
                  live: true,
                ),
              SaveRow(
                act: widget.act,
                dirty: !_draft.isEmpty,
                onSave: _save,
                onReset: _reset,
              ),
            ],
    );
  }

  Widget _plan(KeyForm form, String purpose, bool busy) {
    final name = {'name': purposeWords(purpose)};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: InkWell(
            onTap: busy
                ? null
                : () => _set(
                    _draft.plan(
                      purpose,
                      enabled: !form.plans[purpose]!.enabled,
                    ),
                  ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: ApLayout.touch),
              child: Row(
                children: [
                  Transform.translate(
                    // 勾選框自己有留白，往左移才和上下的字對齊。
                    offset: const Offset(-12, 0),
                    child: Checkbox.adaptive(
                      value: form.plans[purpose]!.enabled,
                      activeColor: context.ap.accent,
                      checkColor: context.ap.onAccent,
                      onChanged: busy
                          ? null
                          : (on) => _set(
                              _draft.plan(purpose, enabled: on ?? false),
                            ),
                    ),
                  ),
                  Expanded(
                    child: Transform.translate(
                      offset: const Offset(-8, 0),
                      child: Text(
                        trKey('uiAdminKeysAuto', name),
                        style: ApType.row,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ApField(
          label: trKey('uiAdminKeysDays', name),
          controller: _days[purpose],
          enabled: !busy,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          suffix: Padding(
            padding: const EdgeInsetsDirectional.only(end: 14),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                trKey('uiAdminKeysDay'),
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
            ),
          ),
          error: _checked && form.wrongDays(purpose)
              ? trKey('uiAdminKeysWrongDays')
              : null,
          onChanged: (text) => _set(_draft.plan(purpose, days: text)),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}
