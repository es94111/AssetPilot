import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../api/connect_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ledger_pages.dart';
import '../../../ui/ui.dart';
import '../connect/connect_list.dart';
import '../connect/connect_parts.dart';
import '../connect/connect_words.dart';
import '../connect/copy_field.dart';
import '../connect/secret_dialog.dart';
import '../connect/secret_once.dart';
import '../settings_feed.dart';
import '../settings_parts.dart';
import 'ai_link_screen.dart';
import 'credential_form.dart';

/// AI 工具：先說怎麼連，再看連了哪些、各自能做什麼。
class AiToolsScreen extends StatefulWidget {
  const AiToolsScreen({super.key});

  @override
  State<AiToolsScreen> createState() => _AiToolsScreenState();
}

class _AiToolsScreenState extends State<AiToolsScreen>
    with WidgetsBindingObserver {
  static final _api = ApiClient.instance;

  final _connections = Feed(_api.aiConnections);
  final _credentials = Feed(_api.aiCredentials);
  final _once = SecretOnce<AiCredential>(
    list: () async => [
      for (final item in await _api.aiCredentials())
        if (item.status == KeyStatus.active) item,
    ],
    idOf: (item) => item.id,
    same: (item, body) => item.name == body['name'] && item.lastUsedAt == null,
    post: _api.createAiCredential,
    delete: _api.revokeAiCredential,
  );

  String get _address => '${_api.baseUrl}/api/mcp';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connections.dispose();
    _credentials.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll([_connections, _credentials]);

  /// 在 ChatGPT 或 Claude 連好後切回來，清單要看得到。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _add() async {
    final secret = await Navigator.of(context).push(
      ApPageRoute<String>(
        fullscreenDialog: true,
        builder: (_) => CredentialForm(once: _once, feed: _credentials),
      ),
    );
    if (secret == null || !mounted) return;
    await showSecret(
      context,
      title: trKey('uiAiPatOnce'),
      warning: trKey('uiAiPatOnceHint'),
      label: trKey('uiAiListPersonal'),
      value: secret,
      extra: CopyField(label: trKey('uiAiHowAddress'), value: _address),
    );
  }

  void _open(AiLink link) => unawaited(
    Navigator.of(context).push(
      ApPageRoute<void>(
        builder: (_) => AiLinkScreen(
          link: link,
          connections: _connections,
          credentials: _credentials,
        ),
      ),
    ),
  );

  // 連線屬於本人，換帳本時不用關掉。
  @override
  Widget build(BuildContext context) => KeepOpen(
    child: ApScaffold(
      title: trKey('uiShellTabsAi'),
      body: ListenableBuilder(
        listenable: Listenable.merge([_connections, _credentials]),
        builder: (context, _) {
          final links = aiLinks(
            _connections.data ?? const [],
            _credentials.data ?? const [],
          );
          return SettingsBody(
            onRefresh: _load,
            first: [_how(links.isNotEmpty)],
            second: [_list(links), _advanced()],
          );
        },
      ),
    ),
  );

  /// 已經連過的人多半是來看連了哪些，步驟收起來，清單才不會被推到很下面。
  Widget _how(bool linked) => SettingGroup(
    title: trKey('uiAiHowTitle'),
    hint: trKey('uiAiHowIntro'),
    foot: [
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: CopyField(label: trKey('uiAiHowAddress'), value: _address),
      ),
      if (linked)
        Fold(title: trKey('uiAiHowSteps'), child: const _Steps())
      else
        const _Steps(),
    ],
  );

  String _can(AiLink link) {
    final extra = [
      if (link.allowCreate) trKey('uiAiCanCreateShort'),
      if (link.allowUpdateNote) trKey('uiAiCanNoteShort'),
    ].join('、');
    if (link.readTools case final tools?) {
      return [
        '${trKey('uiAiSheetRead')} ${tools.length}',
        if (extra.isNotEmpty) extra,
      ].join('・');
    }
    return extra.isEmpty
        ? trKey('uiAiCanRead')
        : trKey('uiAiCanReadAnd', {'list': extra});
  }

  Widget _list(List<AiLink> links) => ConnectList(
    feeds: [_connections, _credentials],
    title: trKey('uiAiListTitle'),
    empty: trKey('uiAiListEmpty'),
    emptyHint: trKey('uiAiListEmptyHint'),
    rows: [
      for (final link in links)
        ConnectRow(
          key: ValueKey('link-${link.oauth}-${link.id}'),
          icon: link.oauth ? ApIcons.bot : ApIcons.keyRound,
          title: link.name,
          details: [
            Text(_can(link)),
            Text(
              [
                if (!link.oauth) trKey('uiAiListPersonal'),
                usedWords(link.lastUsedAt),
              ].join('・'),
            ),
          ],
          onTap: () => _open(link),
        ),
    ],
  );

  Widget _advanced() => ApCard(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Fold(
      title: trKey('uiAiPatTitle'),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            trKey('uiAiPatIntro'),
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
          const SizedBox(height: 12),
          ApButton.outline(
            label: trKey('uiAiPatAdd'),
            icon: ApIcons.plus,
            onPressed: _add,
          ),
          PastKeys([
            for (final item in _credentials.data ?? const <AiCredential>[])
              if (item.status != KeyStatus.active) item,
          ]),
        ],
      ),
    ),
  );
}

class _Steps extends StatelessWidget {
  const _Steps();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, step) in [
        trKey('uiAiHowStep1'),
        trKey('uiAiHowStep2'),
        trKey('uiAppAiStep3'),
      ].indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${index + 1}.', style: ApType.body),
                const SizedBox(width: 8),
                Expanded(child: Text(step, style: ApType.body)),
              ],
            ),
          ),
        ),
      const SizedBox(height: 4),
      Text(
        trKey('uiAiHowReadOnly'),
        style: ApType.body.copyWith(color: context.ap.text2),
      ),
    ],
  );
}
