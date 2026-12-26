import 'package:material_ui/material_ui.dart';

import '../../../api/connect_api.dart';
import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../../accounts/account_saver.dart' show readFailure;
import '../settings_feed.dart';
import '../settings_parts.dart';
import 'connect_parts.dart';
import 'connect_words.dart';

/// 一張清單：讀取中、讀不到、沒有資料、重讀失敗時留著剛才的內容。
///
/// 內容可能來自好幾個 [feeds]，全部有結果以後才顯示。
class ConnectList extends StatelessWidget {
  const ConnectList({
    super.key,
    required this.feeds,
    required this.title,
    this.hint,
    required this.empty,
    this.emptyHint,
    required this.rows,
    this.foot = const [],
  });

  final List<Feed<Object?>> feeds;
  final String title;
  final String? hint;
  final String empty;
  final String? emptyHint;
  final List<Widget> rows;
  final List<Widget> foot;

  @override
  Widget build(BuildContext context) {
    final waiting = feeds.any((feed) => feed.waiting);
    final failed = [
      for (final feed in feeds)
        if (feed.error != null) feed,
    ];
    final missing = failed.any((feed) => feed.data == null);
    void retry() => loadAll(failed);
    final none = ApType.body.copyWith(color: context.ap.text2);
    return SettingGroup(
      title: title,
      hint: hint,
      dividerInset: 68,
      rows: waiting ? const [] : rows,
      foot: [
        if (waiting)
          const SettingBones(count: 2)
        else if (failed.isNotEmpty)
          UnreadNotice(
            !missing
                ? trKey('uiTagsStatsFailed')
                : rows.isEmpty
                ? readFailure(failed.firstWhere((f) => f.data == null).error)
                : trKey('uiAiListPartFailed'),
            onRetry: retry,
          )
        else if (rows.isEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(empty, style: ApType.row),
              if (emptyHint != null) Text(emptyHint!, style: none),
            ],
          ),
        ...foot,
      ],
    );
  }
}

/// 已經撤銷或到期的，平常收起來。
class PastKeys extends StatelessWidget {
  const PastKeys(this.items, {super.key});

  final List<AccessKey> items;

  @override
  Widget build(BuildContext context) => items.isEmpty
      ? const SizedBox.shrink()
      : Fold(
          title: trKey('uiApiPast', {'count': items.length}),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in items)
                MergeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: ApType.body.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          pastWords(item),
                          style: ApType.sub.copyWith(color: context.ap.text2),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
}
