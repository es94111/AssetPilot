import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ui/ui.dart';
import 'entry/release_notes.dart';

export 'entry/release_notes.dart' show compareVersions;

/// 版本資訊：現在是哪一版、有沒有新的、去哪裡更新，以及每一版改了什麼。
class ChangelogScreen extends StatefulWidget {
  const ChangelogScreen({super.key});

  @override
  State<ChangelogScreen> createState() => _ChangelogScreenState();
}

class _ChangelogScreenState extends State<ChangelogScreen> {
  static const _page = 10;

  PackageInfo? _app;
  ReleaseNotes? _notes;
  bool _failed = false;
  bool _checking = false;
  int _shown = _page;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      await _fetch(refresh: false);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _fetch({required bool refresh}) async {
    final app = _app ?? await PackageInfo.fromPlatform();
    if (!mounted) return;
    setState(() => _app = app);
    final data = await ApiClient.instance.changelog(refresh: refresh);
    if (!mounted) return;
    setState(() => _notes = ReleaseNotes.from(app.version, data));
  }

  /// 重新檢查時留著原本的內容，查完說一聲結果。
  Future<void> _check() async {
    if (_checking) return;
    if (_notes == null) return _load();
    setState(() => _checking = true);
    try {
      await _fetch(refresh: true);
      if (!mounted) return;
      if (!_notes!.updateAvailable) {
        apToast(context, trKey('shellChangelogUpToDate'));
      }
    } catch (_) {
      if (!mounted) return;
      apToast(context, trKey('uiAppNewsCheckFailed'), kind: ApToastKind.error);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _openPlay() async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.https('play.google.com', '/store/apps/details', {
          'id': _app!.packageName,
        }),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // 下面會說明。
    }
    if (opened || !mounted) return;
    apToast(context, trKey('uiAppNewsPlayFailed'), kind: ApToastKind.error);
  }

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: trKey('shellVersionInfo'),
    actions: [
      ApIconButton(
        icon: ApIcons.refreshCw,
        label: trKey('mobileLegacyCheckAgain'),
        onPressed: _checking ? null : _check,
      ),
    ],
    body: LayoutBuilder(
      builder: (context, box) {
        final side = ((box.maxWidth - ApLayout.form) / 2).clamp(
          0.0,
          double.infinity,
        );
        return ApRefresh(
          onRefresh: _check,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              side + 16,
              4,
              side + 16,
              ApScaffold.bottomPadding(context),
            ),
            children: [if (_app != null) _versionCard(), ..._content()],
          ),
        );
      },
    ),
  );

  Widget _versionCard() {
    final p = context.ap;
    final notes = _notes;
    final update = notes != null && notes.updateAvailable;
    final apple = apIsApple(context);
    return ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            trKey('mobileDynamicCurrentVersion', {'version': _app!.version}),
            style: update
                ? ApType.sub.copyWith(color: p.text2)
                : ApType.section,
          ),
          if (update) ...[
            const SizedBox(height: 4),
            Text(
              trKey('mobileDynamicVersionAvailable', {'version': notes.latest}),
              style: ApType.section,
            ),
            const SizedBox(height: 8),
            Text(
              trKey(apple ? 'uiAppNewsUpdateApple' : 'uiAppNewsUpdatePlay'),
              style: ApType.body.copyWith(color: p.text2),
            ),
            if (!apple) ...[
              const SizedBox(height: 16),
              ApButton(
                label: trKey('uiAppNewsOpenPlay'),
                large: true,
                onPressed: _openPlay,
              ),
            ],
          ] else if (notes != null && notes.releases.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              trKey('shellChangelogUpToDate'),
              style: ApType.body.copyWith(color: p.text2),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _content() {
    final notes = _notes;
    if (notes == null) {
      return [
        const SizedBox(height: 16),
        if (_failed)
          ApErrorState(title: trKey('shellChangelogLoadFailed'), onRetry: _load)
        else
          ApCard(padding: EdgeInsets.zero, child: ApSkeleton.rows()),
      ];
    }
    if (notes.releases.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 32),
          child: Text(
            trKey('mobileLegacyNoReleaseNotesAvailable'),
            textAlign: TextAlign.center,
            style: ApType.body.copyWith(color: context.ap.text2),
          ),
        ),
      ];
    }
    bool fresh(Release r) => notes.updateAvailable && notes.isNew(r.version);
    final shown = notes.releases.take(_shown).toList();
    return [
      for (final (index, release) in shown.indexed) ...[
        if (index == 0 || fresh(shown[index - 1]) != fresh(release))
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 24, 4, 0),
            child: Semantics(
              header: true,
              child: Text(
                trKey(
                  fresh(release)
                      ? 'uiAppNewsFresh'
                      : notes.updateAvailable
                      ? 'uiAppNewsHad'
                      : 'shellChangelogRecentContent',
                ),
                style: ApType.sub.copyWith(
                  color: context.ap.text2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        ReleaseCard(release, key: ValueKey(release.version)),
      ],
      if (notes.releases.length > _shown) ...[
        const SizedBox(height: 16),
        ApButton.outline(
          label: trKey('uiAppNewsEarlier'),
          large: true,
          onPressed: () => setState(() => _shown += _page),
        ),
      ],
    ];
  }
}
