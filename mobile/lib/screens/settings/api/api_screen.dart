import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../api/connect_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ledger_pages.dart';
import '../../../ui/ui.dart';
import '../settings_feed.dart';
import '../settings_parts.dart';
import 'token_section.dart';
import 'webhook_section.dart';

/// API 權杖與 Webhook。給寫程式的人用，一打開就先說清楚。
class ApiIntegrationScreen extends StatefulWidget {
  const ApiIntegrationScreen({super.key});

  @override
  State<ApiIntegrationScreen> createState() => _ApiIntegrationScreenState();
}

class _ApiIntegrationScreenState extends State<ApiIntegrationScreen> {
  final _tokens = Feed(ApiClient.instance.apiTokens);
  final _hooks = Feed(ApiClient.instance.webhooks);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _tokens.dispose();
    _hooks.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll([_tokens, _hooks]);

  // 權杖和 Webhook 屬於本人，換帳本時不用關掉。
  @override
  Widget build(BuildContext context) => KeepOpen(
    child: ApScaffold(
      title: trKey('uiShellTabsApi'),
      body: SettingsBody(
        onRefresh: _load,
        first: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              trKey('uiApiWho'),
              style: ApType.body.copyWith(color: context.ap.text2),
            ),
          ),
          TokenSection(feed: _tokens),
        ],
        second: [WebhookSection(feed: _hooks)],
      ),
    ),
  );
}
