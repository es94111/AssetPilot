import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../api/connect_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ledger_pages.dart';
import '../../../ui/ui.dart';
import '../../accounts/account_saver.dart' show readFailure;
import '../confirm_dialog.dart';
import '../connect/connect_parts.dart';
import '../connect/connect_words.dart';
import '../connect/copy_field.dart';
import '../connect/secret_once.dart';
import '../settings_act.dart';
import '../settings_feed.dart';
import '../settings_parts.dart';
import 'webhook_form.dart';
import 'webhook_words.dart';

/// 一個 Webhook：開關、通知什麼、最近送出的結果與沒送到的原因。
class WebhookScreen extends StatefulWidget {
  const WebhookScreen({
    super.key,
    required this.hook,
    required this.once,
    required this.feed,
  });

  final Webhook hook;
  final SecretOnce<Webhook> once;
  final Feed<List<Webhook>> feed;

  @override
  State<WebhookScreen> createState() => _WebhookScreenState();
}

class _WebhookScreenState extends State<WebhookScreen>
    with FollowsFeed<WebhookScreen, Webhook> {
  final _act = Act();
  late final _log = Feed(
    () => ApiClient.instance.webhookDeliveries(widget.hook.id),
  );

  /// 剛按下的開關，先照要變成的樣子顯示。
  bool? _wanted;
  bool _turning = false;

  @override
  List<Feed<Object?>> get feeds => [widget.feed];

  @override
  Webhook? find() =>
      widget.feed.data?.where((hook) => hook.id == widget.hook.id).firstOrNull;

  @override
  void initState() {
    item = widget.hook;
    super.initState();
    unawaited(_log.load());
  }

  @override
  void dispose() {
    _act.dispose();
    _log.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll([widget.feed, _log]);

  Future<void> _turn(bool active) async {
    setState(() {
      _wanted = active;
      _turning = true;
    });
    final done = await _act.run(
      () => ApiClient.instance.editWebhook(item.id, {'active': active}),
    );
    if (!mounted) return;
    // 關掉時，排隊中的也會取消，紀錄要一起重讀。
    await _load();
    if (!mounted) return;
    setState(() {
      _turning = false;
      // 改好了但重讀失敗時，清單還是舊的，留著選好的樣子。
      if (!done || widget.feed.error == null) _wanted = null;
    });
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push(
      ApPageRoute<String>(
        fullscreenDialog: true,
        builder: (_) =>
            WebhookForm(hook: item, once: widget.once, feed: widget.feed),
      ),
    );
    if (saved != null && mounted) apToast(context, trKey('uiApiHookSaved'));
  }

  Future<void> _delete() async {
    final hook = item;
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiApiHookDelTitle'),
        name: hook.shortUrl,
        detail: hookStatus(hook),
        effects: [trKey('uiApiHookDelEffect'), trKey('uiApiHookDelLog')],
        action: trKey('uiPlanDelete'),
        run: () => goneIsDone(() => ApiClient.instance.deleteWebhook(hook.id)),
        onUnsure: widget.feed.load,
      ),
    );
    if (!done || !mounted) return;
    apToast(context, trKey('uiApiHookDelDone'));
    apClose(context);
    unawaited(widget.feed.load());
  }

  @override
  Widget build(BuildContext context) => KeepOpen(
    child: ApScaffold(
      title: trKey('uiApiHookTitle'),
      body: ListenableBuilder(
        listenable: Listenable.merge([_act, _log]),
        builder: (context, _) => SettingsBody(
          onRefresh: _load,
          first: [_settings()],
          second: [_recent()],
        ),
      ),
    ),
  );

  Widget _settings() {
    final hook = item;
    return SettingGroup(
      title: hook.shortUrl,
      hint: optionNames(hook.events, hookEventNames).join('、'),
      rows: [
        ApSwitchRow(
          title: trKey('uiApiHookOn'),
          subtitle: trKey('uiApiHookOnHint'),
          value: _wanted ?? hook.active,
          onChanged: _turning ? null : _turn,
        ),
      ],
      foot: [
        if (_act.problem case final problem?) ProblemNotice(problem),
        Wrap(
          spacing: 8,
          children: [
            ApButton.outline(
              label: trKey('uiPlanEdit'),
              onPressed: _turning ? null : _edit,
            ),
            ApButton.danger(
              label: trKey('uiPlanDelete'),
              onPressed: _turning ? null : _delete,
            ),
          ],
        ),
      ],
    );
  }

  Widget _recent() {
    final rows = _log.data;
    final error = _log.error;
    final quiet = ApType.body.copyWith(color: context.ap.text2);
    final title = trKey('uiApiHookRecent');
    return SettingGroup(
      title: title,
      hint: rows == null || rows.isEmpty ? null : trKey('uiApiHookRetry'),
      action: ReloadButton(_log, title: title),
      rows: [for (final row in rows ?? const []) _DeliveryRow(row)],
      foot: [
        if (error != null)
          UnreadNotice(
            rows == null ? readFailure(error) : trKey('uiTagsStatsFailed'),
            onRetry: _log.load,
          )
        else if (rows == null)
          const SettingBones(count: 3)
        else if (rows.isEmpty)
          Text(trKey('uiApiHookNone'), style: quiet),
      ],
    );
  }
}

class _DeliveryRow extends StatelessWidget {
  const _DeliveryRow(this.row);

  final WebhookDelivery row;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final sent = row.status == DeliveryStatus.success;
    final wrong = !sent && (row.attempts > 0 || row.error.isNotEmpty);
    final (icon, color, word) = switch (row.status) {
      DeliveryStatus.success => (
        ApIcons.circleCheck,
        p.text2,
        trKey('uiApiHookSent'),
      ),
      DeliveryStatus.failed => (
        ApIcons.circleAlert,
        p.danger,
        trKey('uiApiHookFailed'),
      ),
      DeliveryStatus.pending when wrong => (
        ApIcons.clock,
        p.warn,
        trKey('uiApiHookWaiting'),
      ),
      DeliveryStatus.pending => (
        ApIcons.clock,
        p.text2,
        trKey('uiApiHookQueued'),
      ),
    };
    final code = row.statusCode == 0 ? '' : 'HTTP ${row.statusCode}';
    final facts = [
      ...optionNames([row.event], hookEventNames),
      if (row.attempts > 1) trKey('uiApiHookTries', {'count': row.attempts}),
      if (sent && code.isNotEmpty) code,
    ];
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      Text(
                        word,
                        style: ApType.body.copyWith(
                          fontWeight: FontWeight.w600,
                          color: row.status == DeliveryStatus.failed
                              ? p.danger
                              : p.text,
                        ),
                      ),
                      Text(
                        connectWhen(row.at),
                        style: ApType.sub.copyWith(color: p.text2),
                      ),
                    ],
                  ),
                  if (facts.isNotEmpty)
                    Text(
                      facts.join('・'),
                      style: ApType.sub.copyWith(color: p.text2),
                    ),
                  if (wrong)
                    Text(
                      trKey(hookReasonKey(row.statusCode, row.error), {
                        'code': code,
                      }),
                      style: ApType.body,
                    ),
                  // 寫程式的人需要原本的訊息才查得到問題。只有狀態碼的上面已經寫了。
                  if (wrong &&
                      row.error.isNotEmpty &&
                      !RegExp(r'^HTTP \d+$').hasMatch(row.error))
                    Text(
                      row.error,
                      style: codeStyle(
                        context,
                      ).copyWith(fontSize: ApType.sub.fontSize, color: p.text2),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
