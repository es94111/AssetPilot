import 'package:material_ui/material_ui.dart';

import '../../generated/legal_texts.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/settings_parts.dart';
import 'legal_screen.dart';
import 'open_link.dart';

/// 會連到哪些外部服務、什麼時候連、送出什麼。文字和網頁的 `app/api-credits` 同一份，
/// 沒有登入、沒有網路也看得到。
class CreditsScreen extends StatelessWidget {
  const CreditsScreen({super.key});

  static List<(String, String)> _uses() => [
    (
      trKey('publicApiCreditsPageUsageNotesFxTitle'),
      trKey('publicApiCreditsPageUsageNotesFxText'),
    ),
    (
      trKey('publicApiCreditsPageUsageNotesStockTitle'),
      trKey('publicApiCreditsPageUsageNotesStockText'),
    ),
    (
      trKey('publicApiCreditsPageUsageNotesAuditTitle'),
      trKey('publicApiCreditsPageUsageNotesAuditText'),
    ),
    (
      trKey('publicApiCreditsPageUsageNotesLoginTitle'),
      trKey('publicApiCreditsPageUsageNotesLoginText'),
    ),
    (
      trKey('publicApiCreditsPageUsageNotesBackupTitle'),
      trKey('publicApiCreditsPageUsageNotesBackupText'),
    ),
    (
      trKey('publicApiCreditsPageUsageNotesEmailTitle'),
      trKey('publicApiCreditsPageUsageNotesEmailText'),
    ),
    (
      trKey('publicApiCreditsPageUsageNotesReceiptTitle'),
      trKey('publicApiCreditsPageUsageNotesReceiptText'),
    ),
    (
      trKey('publicApiCreditsPageUsageNotesNotificationsTitle'),
      trKey('publicApiCreditsPageUsageNotesNotificationsText'),
    ),
  ];

  static List<(String, List<OutsideService>)> _kinds() => [
    for (final (id, name) in [
      ('data', trKey('publicApiCreditsPageServiceKindsData')),
      ('auth', trKey('publicApiCreditsPageServiceKindsAuth')),
      ('email', trKey('publicApiCreditsPageServiceKindsEmail')),
      ('push', trKey('publicApiCreditsPageServiceKindsPush')),
      ('backup', trKey('publicApiCreditsPageServiceKindsBackup')),
      ('protect', trKey('publicApiCreditsPageServiceKindsProtect')),
    ])
      (name, [...outsideServices.where((api) => api.category == id)]),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final quiet = ApType.body.copyWith(color: p.text2);
    final kinds = _kinds();
    final marked = outsideServices.where((api) => api.attribution != null);
    return ApScaffold(
      title: trKey('publicApiCreditsPageTitle'),
      body: SelectionArea(
        child: SettingsBody(
          first: [
            Text(
              trKey('publicApiCreditsPageDescription'),
              style: ApType.row.copyWith(
                color: p.text2,
                fontWeight: FontWeight.w400,
              ),
            ),
            Text(
              trKey('publicCommonLastUpdated', {
                'date': trKey('publicCommonDatesApiCredits'),
              }),
              style: ApType.sub.copyWith(color: p.text2),
            ),
            _Part(
              trKey('uiOutsideCreditsWhen'),
              trKey('publicApiCreditsPageTransparencyText'),
            ),
            ApCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, (title, text)) in _uses().indexed) ...[
                    if (index > 0) Divider(height: 25, color: p.line),
                    Text(title, style: ApType.section),
                    const SizedBox(height: 4),
                    Text(text, style: quiet),
                  ],
                ],
              ),
            ),
          ],
          second: [
            _Part(
              trKey('uiOutsideCreditsList'),
              trKey('uiOutsideCreditsCounts', {
                'total': outsideServices.length,
                'kinds': [
                  for (final (name, services) in kinds)
                    trKey('uiOutsideCreditsKind', {
                      'name': name,
                      'count': services.length,
                    }),
                ].join('、'),
                'marked': marked.length,
              }),
            ),
            for (final (name, services) in kinds)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                    child: Semantics(
                      header: true,
                      child: Text(
                        name,
                        style: quiet.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  ApCard.rows(
                    dividerInset: 16,
                    rows: [for (final api in services) _Service(api)],
                  ),
                ],
              ),
            Text(
              trKey('publicApiCreditsPageServiceSummary', {
                'total': outsideServices.length,
              }),
              style: quiet,
            ),
            SelectionContainer.disabled(
              child: LegalLinks([
                (href: '/privacy', label: trKey('publicCommonPrivacy')),
                (href: '/terms', label: trKey('publicCommonTerms')),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _Part extends StatelessWidget {
  const _Part(this.title, this.hint);

  final String title, hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: ApType.title.copyWith(fontSize: 20, height: 28 / 20),
          ),
        ),
        const SizedBox(height: 4),
        Text(hint, style: ApType.body.copyWith(color: context.ap.text2)),
      ],
    ),
  );
}

class _Service extends StatelessWidget {
  const _Service(this.api);

  final OutsideService api;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(api.name, style: ApType.section),
          const SizedBox(height: 2),
          Text(api.description, style: ApType.body.copyWith(color: p.text2)),
          if (api.attribution case final source?) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(ApIcons.info, size: 18, color: p.text2),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(source, style: ApType.body)),
              ],
            ),
          ],
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Transform.translate(
              offset: const Offset(-12, 0),
              child: Semantics(
                container: true,
                link: true,
                label: trKey('uiAppAboutSite', {'name': api.name}),
                excludeSemantics: true,
                onTap: () => openSite(context, api.url),
                child: ApButton.text(
                  label: trKey('publicApiCreditsPageOfficialSite'),
                  icon: ApIcons.externalLink,
                  onPressed: () => openSite(context, api.url),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
