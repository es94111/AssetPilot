import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 比較版號（如 4.56.0），回傳 >0 / 0 / <0。
int compareVersions(String a, String b) {
  List<int> parse(String v) =>
      v.split('.').map((n) => int.tryParse(n) ?? 0).toList();
  final pa = parse(a), pb = parse(b);
  final len = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < len; i++) {
    final diff = (i < pa.length ? pa[i] : 0) - (i < pb.length ? pb[i] : 0);
    if (diff != 0) return diff;
  }
  return 0;
}

/// 這支 App 的版本，對上伺服器給的更新紀錄。
class ReleaseNotes {
  ReleaseNotes._(this.appVersion, this.latest, this.releases);

  factory ReleaseNotes.from(String appVersion, Map<String, dynamic> data) {
    final releases = [
      for (final row in (data['releases'] as List? ?? []).whereType<Map>())
        Release.fromJson(row.cast<String, dynamic>()),
    ]..sort((a, b) => compareVersions(b.version, a.version));
    final newest = releases.where((r) => !r.serverOnly).firstOrNull;
    return ReleaseNotes._(
      appVersion,
      newest?.version ??
          '${data['latestVersion'] ?? data['currentVersion'] ?? appVersion}',
      releases,
    );
  }

  final String appVersion;

  /// 最新的 App 版本。只更新伺服器的版本不算，那種沒有新的 App 可以裝。
  final String latest;

  /// 新的在前。
  final List<Release> releases;

  bool get updateAvailable => isNew(latest);
  bool isNew(String version) => compareVersions(version, appVersion) > 0;
}

/// 一次更新。
class Release {
  Release.fromJson(Map<String, dynamic> json)
    : version = '${json['version'] ?? ''}',
      date = '${json['date'] ?? ''}'.replaceAll('-', '/'),
      title = _plain(json['title']),
      serverOnly = json['serverOnly'] == true,
      changes = _sorted([
        for (final row in (json['changes'] as List? ?? []).whereType<Map>())
          (kind: _kindOf('${row['tag'] ?? ''}'), text: _plain(row['text'])),
      ]);

  final String version;
  final String date;
  final String title;

  /// 只更新了伺服器和網頁，沒有出新的 App。
  final bool serverOnly;
  final List<({ChangeKind kind, String text})> changes;

  /// 有些舊的紀錄夾著 Markdown 的反引號。
  static String _plain(Object? text) => '${text ?? ''}'.replaceAll('`', '');

  /// 同一種排在一起，種類的順序照 [ChangeKind]。
  static List<({ChangeKind kind, String text})> _sorted(
    List<({ChangeKind kind, String text})> all,
  ) => [
    for (final kind in ChangeKind.values) ...all.where((c) => c.kind == kind),
  ];

  static ChangeKind _kindOf(String tag) => switch (tag) {
    'warning' => ChangeKind.notice,
    'new' || 'added' => ChangeKind.added,
    'improved' || 'improvement' => ChangeKind.improved,
    'fixed' || 'fix' => ChangeKind.fixed,
    'security' => ChangeKind.security,
    'removed' => ChangeKind.removed,
    _ => ChangeKind.other,
  };
}

enum ChangeKind {
  notice('mobileLegacyNotice'),
  added('commonAdd'),
  improved('mobileLegacyImproved'),
  fixed('mobileLegacyFixed'),
  security('uiAppNewsSecurity'),
  removed('featuresTransactionsRemove'),
  other('uiAppNewsOther');

  const ChangeKind(this.key);

  final String key;
}

/// 一個版本改了什麼。項目多的先收起來。
class ReleaseCard extends StatefulWidget {
  const ReleaseCard(this.release, {super.key});

  final Release release;

  @override
  State<ReleaseCard> createState() => _ReleaseCardState();
}

class _ReleaseCardState extends State<ReleaseCard> {
  /// 超過 [_most] 項才收，收起來時留 [_few] 項，不會按了只多一項。
  static const _most = 6, _few = 4;
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final release = widget.release;
    final all = release.changes;
    final folded = !_open && all.length > _most;
    final shown = folded ? all.take(_few).toList() : all;
    return ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              release.title.isEmpty ? 'v${release.version}' : release.title,
              style: ApType.section,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            [
              if (release.title.isNotEmpty) 'v${release.version}',
              if (release.date.isNotEmpty) release.date,
              if (release.serverOnly) trKey('uiAppNewsServerOnly'),
            ].join(' · '),
            style: ApType.sub.copyWith(color: p.text2),
          ),
          for (final (index, change) in shown.indexed) ...[
            if (index == 0 || shown[index - 1].kind != change.kind)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  trKey(change.kind.key),
                  style: ApType.sub.copyWith(
                    color: p.text2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Text(
                      '・',
                      style: ApType.body.copyWith(color: p.text3),
                    ),
                  ),
                  Expanded(child: Text(change.text, style: ApType.body)),
                ],
              ),
            ),
          ],
          if (folded)
            Align(
              alignment: Alignment.centerLeft,
              child: ApButton.text(
                label: trKey('uiAppNewsShowAll', {'count': all.length}),
                onPressed: () => setState(() => _open = true),
              ),
            ),
        ],
      ),
    );
  }
}
