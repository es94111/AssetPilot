import 'package:material_ui/material_ui.dart';

import '../../generated/legal_texts.dart';
import '../../platform/open_web.dart';
import '../../ui/ui.dart';
import 'credits_screen.dart';
import 'legal_text.dart';

enum LegalDocument { privacy, terms }

/// 目錄放得進左邊的寬度。
const _wide = 900.0;

/// 隱私權政策或服務條款。文字和網頁同一份，打包在 App 裡，沒有登入、沒有網路也看得到。
class LegalScreen extends StatefulWidget {
  const LegalScreen(this.document, {super.key});

  final LegalDocument document;

  @override
  State<LegalScreen> createState() => _LegalScreenState();
}

class _LegalScreenState extends State<LegalScreen> {
  late final LegalText _text = switch (widget.document) {
    LegalDocument.privacy => legalPrivacy,
    LegalDocument.terms => legalTerms,
  };
  late final _places = [for (final _ in _text.sections) GlobalKey()];
  bool _contentsOpen = false;

  void _jump(int index) {
    final place = _places[index].currentContext;
    if (place == null) return;
    Scrollable.ensureVisible(
      place,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : ApTime.expand,
    );
  }

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: _text.title,
    body: LayoutBuilder(
      builder: (context, box) {
        final wide =
            box.maxWidth >= _wide &&
            MediaQuery.textScalerOf(context).scale(16) < 22;
        final article = SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            ApScaffold.bottomPadding(context),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 672),
              child: SelectionArea(child: _article(context, contents: !wide)),
            ),
          ),
        );
        if (!wide) return article;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 280,
              child: SingleChildScrollView(
                primary: false,
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  0,
                  ApScaffold.bottomPadding(context),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Semantics(
                        header: true,
                        child: Text(_text.contents, style: ApType.section),
                      ),
                    ),
                    _contents(context),
                  ],
                ),
              ),
            ),
            Expanded(child: article),
          ],
        );
      },
    ),
  );

  Widget _article(BuildContext context, {required bool contents}) {
    final p = context.ap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _text.subtitle,
          style: ApType.row.copyWith(
            color: p.text2,
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(height: 8),
        Text(_text.updated, style: ApType.sub.copyWith(color: p.text2)),
        if (contents) ...[
          const SizedBox(height: 16),
          SelectionContainer.disabled(
            child: ApDisclosure(
              title: _text.contents,
              open: _contentsOpen,
              onChanged: (open) => setState(() => _contentsOpen = open),
              child: _contents(context),
            ),
          ),
        ],
        for (final (index, section) in _text.sections.indexed) ...[
          if (index > 0) ...[
            const SizedBox(height: 32),
            Divider(height: 1, color: p.line),
          ],
          Padding(
            key: _places[index],
            padding: const EdgeInsets.only(top: 28),
            child: Semantics(
              header: true,
              child: Text(
                '${index + 1}. ${section.title}',
                style: ApType.title.copyWith(fontSize: 20, height: 28 / 20),
              ),
            ),
          ),
          for (final block in section.blocks) LegalBlockView(block),
        ],
        const SizedBox(height: 40),
        Divider(height: 1, color: p.line),
        SelectionContainer.disabled(child: LegalLinks(_text.links)),
      ],
    );
  }

  Widget _contents(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, section) in _text.sections.indexed)
        MergeSemantics(
          child: Semantics(
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(ApCorner.control),
              onTap: () => _jump(index),
              child: Container(
                constraints: const BoxConstraints(minHeight: ApLayout.touch),
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Text(
                  '${index + 1}. ${section.title}',
                  style: ApType.body.copyWith(color: context.ap.text2),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// 最下面的連結。網頁的「返回首頁」在 App 是左上角的返回，不重複放。
class LegalLinks extends StatelessWidget {
  const LegalLinks(this.links, {super.key});

  final List<({String href, String label})> links;

  static Widget? _pageOf(String href) => switch (href) {
    '/privacy' => const LegalScreen(LegalDocument.privacy),
    '/terms' => const LegalScreen(LegalDocument.terms),
    '/api-credits' => const CreditsScreen(),
    _ => null,
  };

  @override
  Widget build(BuildContext context) => Transform.translate(
    // 按鈕左邊有留白，往左移才和上面的字對齊。
    offset: const Offset(-12, 0),
    child: Wrap(
      children: [
        for (final (:href, :label) in links)
          if (href == '/account-deletion')
            ApButton.text(label: label, onPressed: () => openWeb(context, href))
          else if (_pageOf(href) case final page?)
            ApButton.text(
              label: label,
              onPressed: () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => page)),
            ),
      ],
    ),
  );
}
