import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/charts/charts.dart';
import '../../ui/charts/sky_painter.dart';
import '../../ui/ui.dart';
import 'entry_sky.dart';

/// 使用教學的三張說明。圖是縮小的實際畫面，報讀時略過，文字已經說完了。
List<({Widget picture, String title, String body})> startCards() => [
  (
    picture: const _AddPicture(),
    title: trKey('uiAppStartAddTitle'),
    body: trKey('uiAppStartAddBody'),
  ),
  (
    picture: const _HomePicture(),
    title: trKey('uiAppStartHomeTitle'),
    body: trKey('uiAppStartHomeBody'),
  ),
  (
    picture: const _MorePicture(),
    title: trKey('uiAppStartMoreTitle'),
    body: trKey('uiAppStartMoreBody'),
  ),
];

/// 一張說明：圖、標題、一兩句話。
///
/// 手機橫放或字放很大時不放圖，把位置留給字；還是放不下就能捲動。
class StartCard extends StatelessWidget {
  const StartCard({
    super.key,
    required this.picture,
    required this.title,
    required this.body,
  });

  final Widget picture;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (box.maxHeight >= 340 &&
                MediaQuery.textScalerOf(context).scale(16) < 24) ...[
              ExcludeSemantics(
                child: MediaQuery.withNoTextScaling(
                  child: IgnorePointer(
                    child: SizedBox(width: 288, height: 208, child: picture),
                  ),
                ),
              ),
              const SizedBox(height: 32),
            ],
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: MergeSemantics(
                child: Column(
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: ApType.title,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      body,
                      textAlign: TextAlign.center,
                      style: ApType.row.copyWith(
                        color: context.ap.text2,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    ),
  );
}

class _AddPicture extends StatelessWidget {
  const _AddPicture();

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 8,
          child: ApCard(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 44),
            child: Column(
              children: [
                Text(
                  r'NT$ 85',
                  style: ApType.amountLarge.copyWith(color: p.text),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final (index, name) in const [
                      '早餐',
                      '飲料',
                      '捷運',
                      '日用品',
                    ].indexed)
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          // 第一個是選到的樣子。
                          border: Border.all(
                            width: 2,
                            color: p.accent.withValues(
                              alpha: index == 0 ? 1 : 0,
                            ),
                          ),
                        ),
                        child: ApCategoryBadge(name: name),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Positioned(
          bottom: 0,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: p.accent,
              shape: BoxShape.circle,
              border: Border.all(color: p.bg, width: 4),
            ),
            child: Icon(ApIcons.plus, size: 26, color: p.onAccent),
          ),
        ),
      ],
    );
  }
}

class _HomePicture extends StatelessWidget {
  const _HomePicture();

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final sky = apSkyFor(12, Theme.of(context).brightness);
    return ClipRRect(
      borderRadius: BorderRadius.circular(ApCorner.card),
      child: ApSkyScope(
        sky: sky,
        child: CustomPaint(
          painter: ApSkyPainter(
            sky: sky,
            ground: p.bg,
            clouds: const [(x: .86, y: .14, reach: 48)],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trKey('uiRouteBalance'),
                      style: ApType.body.copyWith(color: sky.text2),
                    ),
                    Text(
                      r'NT$ 7,264',
                      maxLines: 1,
                      style: ApType.amountLarge.copyWith(color: sky.text),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              const EntryFlight(height: 40),
              const SizedBox(height: 56),
            ],
          ),
        ),
      ),
    );
  }
}

class _MorePicture extends StatelessWidget {
  const _MorePicture();

  @override
  Widget build(BuildContext context) => Center(
    child: ApCard.rows(
      rows: [
        for (final (icon, key) in [
          (ApIcons.wallet, 'uiShellNavAccounts'),
          (ApIcons.piggyBank, 'uiShellTabsBudget'),
          (ApIcons.chartLine, 'uiShellNavInvest'),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                ApIconBadge(icon: icon),
                const SizedBox(width: 12),
                Text(trKey(key), style: ApType.row),
              ],
            ),
          ),
      ],
    ),
  );
}
