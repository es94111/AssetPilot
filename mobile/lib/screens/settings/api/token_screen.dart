import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../api/connect_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ledger_pages.dart';
import '../../../ui/ui.dart';
import '../../plan/plan_widgets.dart' show PlanFact;
import '../confirm_dialog.dart';
import '../connect/connect_parts.dart';
import '../connect/connect_words.dart';
import '../connect/copy_field.dart';
import '../connect/secret_once.dart';
import '../settings_act.dart';
import '../settings_feed.dart';
import '../settings_parts.dart';
import 'token_form.dart';
import 'token_scopes.dart';

/// 一個權杖：什麼時候用過、什麼時候到期、可以做什麼，也在這裡修改或撤銷。
class TokenScreen extends StatefulWidget {
  const TokenScreen({
    super.key,
    required this.token,
    required this.once,
    required this.feed,
  });

  final ApiToken token;
  final SecretOnce<ApiToken> once;
  final Feed<List<ApiToken>> feed;

  @override
  State<TokenScreen> createState() => _TokenScreenState();
}

class _TokenScreenState extends State<TokenScreen>
    with FollowsFeed<TokenScreen, ApiToken> {
  @override
  List<Feed<Object?>> get feeds => [widget.feed];

  @override
  ApiToken? find() => widget.feed.data
      ?.where(
        (token) =>
            token.id == widget.token.id && token.status == KeyStatus.active,
      )
      .firstOrNull;

  @override
  void initState() {
    item = widget.token;
    super.initState();
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push(
      ApPageRoute<String>(
        fullscreenDialog: true,
        builder: (_) =>
            TokenForm(token: item, once: widget.once, feed: widget.feed),
      ),
    );
    if (saved != null && mounted) apToast(context, trKey('uiApiHookSaved'));
  }

  Future<void> _revoke() async {
    final ApiToken(:id, :name, :lastUsedAt) = item;
    final done = await askAndRun(
      context,
      Confirmation(
        title: trKey('uiApiTokenRevokeTitle'),
        name: name,
        detail: usedWords(lastUsedAt),
        effects: [
          trKey('uiApiTokenRevokeEffect'),
          trKey('uiApiTokenRevokeKeep'),
          trKey('uiApiTokenRevokeNoUndo'),
        ],
        action: trKey('uiApiRevoke'),
        run: () => goneIsDone(() => ApiClient.instance.revokeApiToken(id)),
        onUnsure: widget.feed.load,
      ),
    );
    if (!done || !mounted) return;
    apToast(context, trKey('uiApiTokenRevokeDone', {'name': name}));
    apClose(context);
    unawaited(widget.feed.load());
  }

  @override
  Widget build(BuildContext context) {
    final token = item;
    final expiry = expiryWords(token.expiresAt);
    return KeepOpen(
      child: ApScaffold(
        title: trKey('uiApiTokenTitle'),
        body: SettingsBody(
          onRefresh: widget.feed.load,
          first: [
            SettingGroup(
              title: token.name,
              foot: [
                Column(
                  children: [
                    PlanFact(
                      trKey('uiApiLastUsed'),
                      Text(switch (token.lastUsedAt) {
                        final at? => connectWhen(at),
                        null => trKey('uiApiNeverUsed'),
                      }),
                    ),
                    PlanFact(
                      trKey('uiApiExpires'),
                      Text(
                        expiry.soon
                            ? '${connectDay(token.expiresAt!)}（${expiry.text}）'
                            : token.expiresAt == null
                            ? expiry.text
                            : connectDay(token.expiresAt!),
                        style: expiry.soon
                            ? TextStyle(color: context.ap.warn)
                            : null,
                      ),
                    ),
                    PlanFact(
                      trKey('uiApiCreated'),
                      Text(connectWhen(token.createdAt)),
                    ),
                    PlanFact(
                      trKey('uiApiTokenStarts'),
                      Text('${token.prefix}…', style: codeStyle(context)),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    ApButton.outline(
                      label: trKey('commonEdit'),
                      onPressed: _edit,
                    ),
                    ApButton.danger(
                      label: trKey('uiApiRevoke'),
                      onPressed: _revoke,
                    ),
                  ],
                ),
              ],
            ),
          ],
          second: [
            SettingGroup(
              title: trKey('uiApiTokenScopes'),
              foot: [EffectList(optionNames(token.scopes, tokenScopes))],
            ),
          ],
        ),
      ),
    );
  }
}
