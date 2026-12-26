import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'invest_store.dart';
import 'invest_text.dart';

/// 一個分頁：下拉更新、左右留白，並處理讀取中與讀取失敗。
///
/// [sections] 都讀到之後才用 [slivers] 畫內容。更新失敗時留著上次的內容，
/// 上面寫一行說明。
class InvestTabView extends StatelessWidget {
  const InvestTabView({
    super.key,
    required this.store,
    required this.sections,
    required this.slivers,
    this.top = const [],
    this.onRefresh,
  });

  final InvestStore store;
  final List<InvestSection<Object?>> sections;
  final List<Widget> Function(BuildContext context) slivers;

  /// 固定在內容上面、讀取中也看得到的東西。
  final List<Widget> top;

  /// 下拉更新時要做的事，沒給就重讀 [store]。
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final ready = sections.every((s) => s.data != null);
    final failed = sections.where((s) => s.error != null && !s.loading);
    return ApRefresh(
      onRefresh: onRefresh ?? store.refresh,
      child: CustomScrollView(
        key: PageStorageKey(key),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverList.list(children: top),
          if (ready) ...[
            if (failed.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: InvestNote(
                    trKey('uiAppTxRefreshFailed'),
                    icon: ApIcons.cloudOff,
                    action: trKey('uiAppRetry'),
                    onAction: () => store.retry(failed.toList()),
                  ),
                ),
              ),
            ...slivers(context),
          ] else if (failed.isNotEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: InvestErrorState(
                error: failed.first.error!,
                onRetry: () => store.retry(failed.toList()),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              sliver: SliverToBoxAdapter(child: _Skeleton()),
            ),
          SliverToBoxAdapter(
            child: SizedBox(height: ApScaffold.bottomPadding(context)),
          ),
        ],
      ),
    );
  }
}

class _Skeleton extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const ApSkeleton(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: ApBone(width: 220, height: 44),
        ),
      ),
      const SizedBox(height: 24),
      ApCard(padding: EdgeInsets.zero, child: ApSkeleton.rows(count: 6)),
    ],
  );
}

/// 很多列放在同一張卡片裡，捲到才建立。
class CardListSliver extends StatelessWidget {
  const CardListSliver({super.key, required this.count, required this.row});

  final int count;
  final Widget Function(int index) row;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(ApCorner.card);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: DecoratedSliver(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: radius,
          border: dark ? Border.all(color: p.line) : null,
          boxShadow: dark ? null : ApShadow.card,
        ),
        sliver: SliverList.builder(
          itemCount: count,
          itemBuilder: (context, index) => ClipRRect(
            // 第一列與最後一列的按壓底色跟著卡片的圓角。
            borderRadius: BorderRadius.vertical(
              top: index == 0 ? radius.topLeft : Radius.zero,
              bottom: index == count - 1 ? radius.bottomLeft : Radius.zero,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (index > 0)
                  Divider(height: 1, indent: 16, endIndent: 16, color: p.line),
                row(index),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 清單上面的標題，右邊可以放小按鈕。
class SectionHeading extends StatelessWidget {
  const SectionHeading(
    this.title, {
    super.key,
    this.count = '',
    this.trailing = const [],
    this.padding = const EdgeInsets.fromLTRB(20, 12, 12, 0),
  });

  final String title;

  /// 有幾檔、幾筆，寫在標題後面。
  final String count;
  final List<Widget> trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: ApLayout.touch),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  header: true,
                  child: Text.rich(
                    TextSpan(
                      text: title,
                      children: [
                        if (count.isNotEmpty)
                          TextSpan(
                            text: ' $count',
                            style: ApType.body.copyWith(
                              fontWeight: FontWeight.w500,
                              color: context.ap.text2,
                            ),
                          ),
                      ],
                    ),
                    style: ApType.section,
                  ),
                ),
                if (trailing.isNotEmpty) Wrap(children: trailing),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
