import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../api/connect_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../connect/connect_list.dart';
import '../connect/connect_parts.dart';
import '../connect/connect_words.dart';
import '../connect/secret_dialog.dart';
import '../connect/secret_once.dart';
import '../settings_feed.dart';
import 'token_form.dart';
import 'token_screen.dart';
import 'token_scopes.dart';

/// API 權杖：有哪些、各自能做什麼、什麼時候到期。
class TokenSection extends StatefulWidget {
  const TokenSection({super.key, required this.feed});

  final Feed<List<ApiToken>> feed;

  @override
  State<TokenSection> createState() => _TokenSectionState();
}

class _TokenSectionState extends State<TokenSection>
    with AutomaticKeepAliveClientMixin {
  static final _api = ApiClient.instance;

  /// 捲到看不見時也留著，才記得有沒有上一次不確定的結果。
  @override
  bool get wantKeepAlive => true;

  final _once = SecretOnce<ApiToken>(
    list: () async => [
      for (final token in await _api.apiTokens())
        if (token.status == KeyStatus.active) token,
    ],
    idOf: (token) => token.id,
    same: (token, body) =>
        token.name == body['name'] && token.lastUsedAt == null,
    post: _api.createApiToken,
    delete: _api.revokeApiToken,
  );

  Future<void> _add() async {
    final secret = await Navigator.of(context).push(
      ApPageRoute<String>(
        fullscreenDialog: true,
        builder: (_) => TokenForm(once: _once, feed: widget.feed),
      ),
    );
    if (secret == null || !mounted) return;
    await showSecret(
      context,
      title: trKey('uiApiTokenOnce'),
      warning: trKey('uiApiTokenOnceHint'),
      label: trKey('uiApiTokenTitle'),
      value: secret,
    );
  }

  void _open(ApiToken token) => unawaited(
    Navigator.of(context).push(
      ApPageRoute<void>(
        builder: (_) =>
            TokenScreen(token: token, once: _once, feed: widget.feed),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: widget.feed,
      builder: (context, _) {
        final all = widget.feed.data ?? const <ApiToken>[];
        return ConnectList(
          feeds: [widget.feed],
          title: trKey('uiApiTokenTitle'),
          hint: trKey('uiApiTokenIntro'),
          empty: trKey('uiApiTokenEmpty'),
          rows: [
            for (final token in all)
              if (token.status == KeyStatus.active) _row(token),
          ],
          foot: [
            if (widget.feed.data != null) ...[
              ApButton.outline(
                label: trKey('uiApiTokenAdd'),
                icon: ApIcons.plus,
                onPressed: _add,
              ),
              PastKeys([
                for (final token in all)
                  if (token.status != KeyStatus.active) token,
              ]),
            ],
          ],
        );
      },
    );
  }

  Widget _row(ApiToken token) {
    final expiry = expiryWords(token.expiresAt);
    return ConnectRow(
      key: ValueKey('token-${token.id}'),
      icon: ApIcons.keyRound,
      title: token.name,
      details: [
        Text.rich(
          TextSpan(
            text: '${usedWords(token.lastUsedAt)}・',
            children: [
              TextSpan(
                text: expiry.text,
                style: expiry.soon
                    ? TextStyle(
                        color: context.ap.warn,
                        fontWeight: FontWeight.w600,
                      )
                    : null,
              ),
            ],
          ),
        ),
        // 權限很多時只看得到開頭，打開後全部都有。
        Text(
          optionNames(token.scopes, tokenScopes).join('、'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
      onTap: () => _open(token),
    );
  }
}
