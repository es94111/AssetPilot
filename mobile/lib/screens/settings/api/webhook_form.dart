import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../api/connect_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../../plan/plan_widgets.dart' show PlanForm;
import '../connect/connect_parts.dart';
import '../connect/connect_words.dart';
import '../connect/secret_once.dart';
import '../settings_act.dart';
import '../settings_feed.dart';
import 'webhook_words.dart';

/// 新增 Webhook 時回傳只顯示一次的密鑰；修改 [hook] 時，存好回傳空字串。取消是 null。
class WebhookForm extends StatefulWidget {
  const WebhookForm({
    super.key,
    this.hook,
    required this.once,
    required this.feed,
  });

  final Webhook? hook;
  final SecretOnce<Webhook> once;
  final Feed<List<Webhook>> feed;

  @override
  State<WebhookForm> createState() => _WebhookFormState();
}

class _WebhookFormState extends State<WebhookForm> {
  final _act = Act();
  late final _url = TextEditingController(text: widget.hook?.url);
  late final _before = switch (widget.hook) {
    final hook? => knownOptions(hook.events, hookEvents),
    null => [for (final (event, _) in hookEvents) event],
  };
  late var _events = _before;
  String? _urlError, _eventError;

  @override
  void dispose() {
    _act.dispose();
    _url.dispose();
    super.dispose();
  }

  bool get _urlChanged => _url.text.trim() != (widget.hook?.url ?? '');
  bool get _eventsChanged => _events.join(' ') != _before.join(' ');

  bool _dirty() => _urlChanged || _eventsChanged;

  String? _wrongUrl(String url) {
    if (url.isEmpty) return trKey('uiApiHookNeedUrl');
    final uri = Uri.tryParse(url);
    return uri == null || uri.scheme != 'https' || uri.host.isEmpty
        ? trKey('uiApiHookBadUrl')
        : null;
  }

  Future<void> _save() async {
    if (_act.busy) return;
    final url = _url.text.trim();
    setState(() {
      _urlError = _wrongUrl(url);
      _eventError = _events.isEmpty ? trKey('uiApiHookNeedEvent') : null;
    });
    if (_urlError != null || _eventError != null) return;
    FocusScope.of(context).unfocus();
    final hook = widget.hook;
    var secret = '';
    final done = await _act.run(() async {
      if (hook == null) {
        secret = await widget.once.create({'url': url, 'events': _events});
        return;
      }
      // 只送改過的，才不會蓋掉別處剛改的。
      final patch = {
        if (_urlChanged) 'url': url,
        if (_eventsChanged) 'events': _events,
      };
      if (patch.isNotEmpty) {
        await ApiClient.instance.editWebhook(hook.id, patch);
      }
    }, unsure: trKey('uiPlanUnsure'));
    if (!mounted) return;
    unawaited(widget.feed.load());
    if (done) apClose(context, secret);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _act,
    builder: (context, _) {
      final fresh = widget.hook == null;
      final problem = _act.problem?.text;
      return PlanForm(
        title: trKey(fresh ? 'uiApiHookAdd' : 'uiApiHookEdit'),
        saveLabel: trKey(
          problem != null
              ? 'uiAppRetry'
              : fresh
              ? 'uiApiHookCreate'
              : 'uiPlanSaveChanges',
        ),
        onSave: _save,
        busy: _act.busy,
        dirty: _dirty,
        error: problem,
        children: [
          ApField(
            label: trKey('uiApiHookUrl'),
            controller: _url,
            hint: 'https://',
            helper: trKey('uiApiHookUrlHint'),
            error: _urlError,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            maxLines: null,
            inputFormatters: [
              FilteringTextInputFormatter.singleLineFormatter,
              LengthLimitingTextInputFormatter(2048),
            ],
            onChanged: (_) => setState(() => _urlError = null),
          ),
          Checks(
            label: trKey('uiApiHookEvents'),
            options: hookEvents,
            selected: _events,
            error: _eventError,
            onToggle: (event) => setState(() {
              _eventError = null;
              _events = toggleOption(_events, event, hookEvents);
            }),
          ),
        ],
      );
    },
  );
}
