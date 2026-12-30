import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../platform/notification_capture.dart';
import '../ui/ui.dart';
import 'drafts/draft_info.dart';
import 'transactions/tx_filter.dart';
import 'transactions/tx_source.dart';

export 'drafts/notice_drafts_screen.dart';

/// 用 iPhone 捷徑把消費通知變成待確認的草稿：開關、同意、設定步驟與可用的 App。
///
/// 同意、授權與關閉的流程由 [_NotificationCaptureSettingsScreenState._change]
/// 負責，登入或使用者中途換掉時會收回剛拿到的授權。
class NotificationCaptureSettingsScreen extends StatefulWidget {
  final String ownerId;
  const NotificationCaptureSettingsScreen({super.key, required this.ownerId});

  @override
  State<NotificationCaptureSettingsScreen> createState() =>
      _NotificationCaptureSettingsScreenState();
}

class _NotificationCaptureSettingsScreenState
    extends State<NotificationCaptureSettingsScreen> {
  final _api = ApiClient.instance;
  late Future<Map<String, dynamic>> _configuration;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _configuration = _api.notificationCaptureConfiguration();
    NotificationCapturePlatform.refresh();
  }

  void _reload() => setState(() {
    _configuration = _api.notificationCaptureConfiguration();
  });

  Future<void> _change(bool enabled, Map<String, dynamic> configuration) async {
    if (_busy) return;
    if (enabled) {
      final agreed = await _askConsent(configuration);
      if (agreed != true || !mounted) return;
    }

    setState(() => _busy = true);
    final generation = NotificationCapturePlatform.sessionGeneration;
    var issued = false;
    try {
      if (enabled) {
        if (!_api.isLoggedIn ||
            NotificationCapturePlatform.snapshot.value.ownerId !=
                widget.ownerId) {
          throw StateError('capture_session_changed');
        }
        final grant = await _api.authorizeNotificationCapture(
          configuration['revision'] as String,
        );
        issued = true;
        if (generation != NotificationCapturePlatform.sessionGeneration) {
          throw StateError('capture_session_changed');
        }
        final active = await NotificationCapturePlatform.enable(
          ownerId: widget.ownerId,
          baseURL: _api.baseUrl,
          token: grant['token'] as String,
          revision: grant['revision'] as String,
          sources: configuration['sources'] as List,
        );
        if (!active) throw StateError('capture_session_changed');
      } else {
        await NotificationCapturePlatform.disable(widget.ownerId);
        // Local stop takes effect even if the device is offline.
        if (generation == NotificationCapturePlatform.sessionGeneration &&
            _api.isLoggedIn) {
          try {
            await _api.revokeNotificationCapture();
          } on ApiException catch (error) {
            if (error.statusCode != 0) rethrow;
          }
        }
      }
    } catch (error) {
      if (issued &&
          generation == NotificationCapturePlatform.sessionGeneration &&
          _api.isLoggedIn &&
          NotificationCapturePlatform.snapshot.value.ownerId ==
              widget.ownerId) {
        try {
          await _api.revokeNotificationCapture();
        } catch (_) {}
      }
      if (mounted) {
        apToast(context, _problem(error), kind: ApToastKind.error);
        _reload();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openShortcuts() async {
    if (!await NotificationCapturePlatform.openShortcuts() && mounted) {
      apToast(
        context,
        trKey('notificationCaptureShortcutsError'),
        kind: ApToastKind.error,
      );
    }
  }

  String _problem(Object error) => switch (error) {
    ApiException(statusCode: 0) => trKey('uiAppNoticeNetwork'),
    ApiException(:final message) => plainDraftReason(message),
    _ => trKey('notificationCaptureStorageError'),
  };

  String _consent(Map<String, dynamic> configuration) => trKey(
    'notificationCaptureConsentBody',
    {'service': configuration['origin'], 'model': configuration['model']},
  );

  /// 先看完會分享什麼、給誰，再決定要不要開啟。關掉面板等於不同意。
  Future<bool?> _askConsent(Map<String, dynamic> configuration) =>
      apShowSheet<bool>(
        context,
        title: trKey('notificationCaptureConsentTitle'),
        builder: (context) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_consent(configuration), style: ApType.body),
              const SizedBox(height: 20),
              ApButton(
                label: trKey('notificationCaptureAgree'),
                large: true,
                onPressed: () => Navigator.pop(context, true),
              ),
              const SizedBox(height: 4),
              ApButton.text(
                label: trKey('commonCancel'),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('notificationCaptureTitle'),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _configuration,
      builder: (context, response) => ValueListenableBuilder(
        valueListenable: NotificationCapturePlatform.snapshot,
        builder: (context, snapshot, _) => LayoutBuilder(
          builder: (context, box) {
            final side = ((box.maxWidth - ApLayout.form) / 2).clamp(
              0.0,
              double.infinity,
            );
            return ListView(
              padding: EdgeInsets.fromLTRB(
                side + 16,
                4,
                side + 16,
                ApScaffold.bottomPadding(context),
              ),
              children: _content(context, response, snapshot),
            );
          },
        ),
      ),
    ),
  );

  List<Widget> _content(
    BuildContext context,
    AsyncSnapshot<Map<String, dynamic>> response,
    NotificationCaptureSnapshot snapshot,
  ) {
    final configuration = response.data ?? const <String, dynamic>{};
    final available = configuration['available'] == true;
    final belongsToOwner = snapshot.ownerId == widget.ownerId;
    final active = belongsToOwner && snapshot.revision != null;
    final changed =
        active && available && snapshot.revision != configuration['revision'];
    final loading = response.connectionState == ConnectionState.waiting;
    final sources = (configuration['sources'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    return [
      ApCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ApSwitchRow(
              title: trKey('notificationCaptureEnable'),
              subtitle: trKey(
                changed
                    ? 'notificationCaptureConsentChanged'
                    : available
                    ? 'notificationCaptureEnableHint'
                    : loading
                    ? 'uiAppNoticeLoading'
                    : response.hasError
                    ? 'uiAppNoticeLoadFailed'
                    : 'notificationCaptureUnavailable',
              ),
              value: active && !changed,
              onChanged: !_busy && (available || active)
                  ? (value) => _change(value, configuration)
                  : null,
            ),
            if (_busy || loading)
              const LinearProgressIndicator(minHeight: 2)
            else if (response.hasError)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 16, 4),
                  child: ApButton.text(
                    label: trKey('uiAppRetry'),
                    icon: ApIcons.refreshCw,
                    onPressed: _reload,
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      ApCard.rows(
        dividerInset: 16,
        rows: [
          ApRow(
            title: trKey('notificationCaptureRecent'),
            subtitle: [
              if (snapshot.lastReceivedAt case final DateTime time
                  when belongsToOwner)
                txTimeLabel(time.toLocal(), txToday()),
              trKey(
                _captureStatusKey(belongsToOwner ? snapshot.lastStatus : null),
              ),
            ].join('\n'),
          ),
          if (available) ...[
            ApRow(
              title: trKey('notificationCaptureService'),
              subtitle: '${configuration['origin']}\n${configuration['model']}',
            ),
            _Fold(
              title: trKey('uiAppNoticeShare'),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Text(
                    _consent(configuration),
                    style: ApType.body.copyWith(color: context.ap.text2),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      _Heading(trKey('notificationCaptureSetup')),
      ApCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final step in [
              trKey('notificationCaptureStepTrigger'),
              trKey('notificationCaptureStepAction'),
              trKey('notificationCaptureStepInput'),
              trKey('notificationCaptureStepRun'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(step, style: ApType.body),
              ),
            ApButton.outline(
              label: trKey('notificationCaptureOpenShortcuts'),
              icon: ApIcons.externalLink,
              onPressed: _openShortcuts,
            ),
          ],
        ),
      ),
      if (sources.isNotEmpty) ...[
        _Heading(trKey('uiAppNoticeSources')),
        ApCard.rows(
          dividerInset: 16,
          rows: [
            for (final (group, name) in [
              ('payment', trKey('notificationCapturePayments')),
              ('bank', trKey('notificationCaptureBanks')),
            ])
              _Fold(
                title: name,
                children: [
                  for (final source in sources.where(
                    (row) => row['group'] == group,
                  ))
                    ApRow(
                      title: source['name'] as String,
                      subtitle: [
                        if ((source['appNames'] as List).isNotEmpty)
                          (source['appNames'] as List).join('、'),
                        trKey(switch (source['availability']) {
                          'unavailable' => 'notificationCaptureNoIosSource',
                          'verified' => 'notificationCaptureVerified',
                          _ => 'notificationCaptureUnverified',
                        }),
                      ].join('\n'),
                    ),
                ],
              ),
          ],
        ),
      ],
    ];
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Semantics(header: true, child: Text(text, style: ApType.section)),
  );
}

/// 點一下展開的一列，內容很長、平常不用看的放這裡。
class _Fold extends StatefulWidget {
  const _Fold({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        expanded: _open,
        child: ApRow(
          title: widget.title,
          trailing: Icon(
            _open ? ApIcons.chevronUp : ApIcons.chevronDown,
            size: 20,
            color: context.ap.text3,
          ),
          onTap: () => setState(() => _open = !_open),
        ),
      ),
      ApExpand(
        open: _open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: widget.children,
        ),
      ),
    ],
  );
}

String _captureStatusKey(String? status) => switch (status) {
  'queued' => 'notificationCaptureQueued',
  'ready' => 'notificationCaptureDraftReady',
  'review' => 'notificationCaptureReview',
  'ignored' => 'notificationCaptureIgnored',
  'source' => 'notificationCaptureUnknownSource',
  'empty' => 'notificationCaptureEmptyInput',
  'duplicate' => 'notificationCaptureDuplicate',
  'full' => 'notificationCaptureFull',
  'expired' => 'notificationCaptureExpired',
  'consent' => 'notificationCaptureConsentChanged',
  'session' => 'notificationCaptureSessionExpired',
  'retry' || 'limited' => 'notificationCaptureRetry',
  _ => 'notificationCaptureNoRecent',
};
