import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../api/connect_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../connect/connect_list.dart';
import '../connect/connect_parts.dart';
import '../connect/copy_field.dart';
import '../connect/secret_dialog.dart';
import '../connect/secret_once.dart';
import '../settings_feed.dart';
import 'webhook_form.dart';
import 'webhook_screen.dart';
import 'webhook_words.dart';

/// Webhook：通知到哪些網址，最近有沒有送到。
class WebhookSection extends StatefulWidget {
  const WebhookSection({super.key, required this.feed});

  final Feed<List<Webhook>> feed;

  @override
  State<WebhookSection> createState() => _WebhookSectionState();
}

class _WebhookSectionState extends State<WebhookSection>
    with AutomaticKeepAliveClientMixin {
  static final _api = ApiClient.instance;

  /// 捲到看不見時也留著，才記得有沒有上一次不確定的結果。
  @override
  bool get wantKeepAlive => true;

  final _once = SecretOnce<Webhook>(
    list: _api.webhooks,
    idOf: (hook) => hook.id,
    same: (hook, body) => sameHookUrl('${body['url']}', hook.url),
    post: _api.createWebhook,
    delete: _api.deleteWebhook,
  );

  Future<void> _add() async {
    final secret = await Navigator.of(context).push(
      ApPageRoute<String>(
        fullscreenDialog: true,
        builder: (_) => WebhookForm(once: _once, feed: widget.feed),
      ),
    );
    if (secret == null || !mounted) return;
    await showSecret(
      context,
      title: trKey('uiApiHookOnce'),
      warning: trKey('uiApiHookOnceHint'),
      label: trKey('uiApiHookSecret'),
      value: secret,
      extra: const _HowToCheck(),
    );
  }

  void _open(Webhook hook) => unawaited(
    Navigator.of(context).push(
      ApPageRoute<void>(
        builder: (_) =>
            WebhookScreen(hook: hook, once: _once, feed: widget.feed),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: widget.feed,
      builder: (context, _) => ConnectList(
        feeds: [widget.feed],
        title: trKey('uiApiHookTitle'),
        hint: trKey('uiApiHookIntro'),
        empty: trKey('uiApiHookEmpty'),
        rows: [
          for (final hook in widget.feed.data ?? const <Webhook>[]) _row(hook),
        ],
        foot: [
          if (widget.feed.data != null)
            ApButton.outline(
              label: trKey('uiApiHookAdd'),
              icon: ApIcons.plus,
              onPressed: _add,
            ),
          const _HowToCheck(),
        ],
      ),
    );
  }

  Widget _row(Webhook hook) {
    final p = context.ap;
    return ConnectRow(
      key: ValueKey('hook-${hook.id}'),
      icon: ApIcons.webhook,
      title: hook.shortUrl,
      quiet: !hook.active,
      details: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hook.failing) ...[
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(ApIcons.circleAlert, size: 16, color: p.danger),
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (!hook.active)
                      TextSpan(text: '${trKey('uiApiHookOff')}・'),
                    TextSpan(
                      text: hookStatus(hook),
                      style: hook.failing
                          ? TextStyle(
                              color: p.danger,
                              fontWeight: FontWeight.w600,
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
      onTap: () => _open(hook),
    );
  }
}

/// 收到通知的程式怎麼確認來源。標頭的格式固定，不翻譯。
class _HowToCheck extends StatelessWidget {
  const _HowToCheck();

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final style = ApType.body.copyWith(color: p.text2);
    return Fold(
      title: trKey('uiApiHookHow'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(trKey('uiApiHookHow1'), style: style),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: p.surface2,
              borderRadius: BorderRadius.circular(ApCorner.control),
            ),
            child: SelectableText(
              'X-AssetPilot-Signature: t=<unix 秒>,v1=<HMAC-SHA256 hex>',
              style: codeStyle(context),
            ),
          ),
          Text(trKey('uiApiHookHow2'), style: style),
          Text(trKey('uiApiHookHow3'), style: style),
        ],
      ),
    );
  }
}
