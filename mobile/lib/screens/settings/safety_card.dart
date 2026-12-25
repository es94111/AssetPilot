import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'account_safety.dart';
import 'settings_feed.dart';
import 'settings_parts.dart';

/// 帳號頁最上面：現在安不安全，少了什麼就直接給按鈕。讀不到時說不知道，不猜。
class SafetyCard extends StatelessWidget {
  const SafetyCard({
    super.key,
    required this.feeds,
    required this.onAddPasskey,
    required this.onMakeCodes,
  });

  final AccountFeeds feeds;
  final VoidCallback onAddPasskey, onMakeCodes;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final safety = feeds.safety;
    if (safety == null && !feeds.safetyFailed) {
      return const ApCard(child: SettingBones(count: 2));
    }
    final methods = feeds.methods ?? 0;
    final codes = feeds.codes.data?.remaining;
    final devices = feeds.sessions.data?.length;
    final (title, hint) = switch (safety) {
      Safety.good => (
        trKey('uiSettingsSafetyGood'),
        trKey('uiSettingsSafetyGoodHint', {'methods': methods}),
      ),
      Safety.single => (
        trKey('uiSettingsSafetySingle'),
        trKey('uiSettingsSafetySingleHint'),
      ),
      Safety.low => (
        trKey('uiSettingsSafetyLow'),
        trKey('uiSettingsSafetyLowHint', {'count': codes}),
      ),
      Safety.noCodes => (
        trKey('uiSettingsSafetyNoCodes'),
        trKey('uiSettingsSafetyNoCodesHint'),
      ),
      Safety.risk => (
        trKey('uiSettingsSafetyRisk'),
        trKey('uiSettingsSafetyRiskHint'),
      ),
      Safety.none => (
        trKey('uiSettingsSafetyNone'),
        trKey('uiSettingsSafetyNoneHint'),
      ),
      null => (
        trKey('uiSettingsSafetyUnknown'),
        trKey('uiSettingsSafetyUnknownHint'),
      ),
    };
    final fine = safety?.fine ?? false;
    String amount(int? value, String Function(int) words) => value == null
        ? trKey('uiSettingsUnread')
        : value == 0
        ? trKey('uiSettingsSafetyZero')
        : words(value);
    final passkey = safety?.needsPasskey ?? false;
    final code = safety?.needsCodes ?? false;
    return ApCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: fine ? p.accentSoft : p.warnSoft,
                  borderRadius: BorderRadius.circular(ApCorner.control),
                ),
                child: Icon(
                  safety == null
                      ? ApIcons.shieldQuestionMark
                      : fine
                      ? ApIcons.shieldCheck
                      : ApIcons.shieldAlert,
                  size: 24,
                  color: fine ? p.accentText : p.warn,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trKey('uiSettingsSafetyTitle'),
                        style: ApType.sub.copyWith(color: p.text2),
                      ),
                      Semantics(
                        header: true,
                        child: Text(title, style: ApType.title),
                      ),
                      const SizedBox(height: 2),
                      Text(hint, style: ApType.body.copyWith(color: p.text2)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (safety == null || passkey || code)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                spacing: 8,
                children: [
                  if (safety == null)
                    ApButton.outline(
                      label: trKey('uiAppRetry'),
                      onPressed: () => loadAll(feeds.safetyFeeds),
                    ),
                  if (code)
                    ApButton(
                      label: trKey('uiSettingsSafetyMakeCodes'),
                      onPressed: onMakeCodes,
                    ),
                  if (passkey && !code)
                    ApButton(
                      label: trKey('uiSettingsSafetyAddPasskey'),
                      onPressed: onAddPasskey,
                    ),
                  if (passkey && code)
                    ApButton.outline(
                      label: trKey('uiSettingsSafetyAddPasskey'),
                      onPressed: onAddPasskey,
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: p.line),
          ),
          _Facts([
            (
              trKey('uiSettingsSafetyMethods'),
              amount(
                feeds.methods,
                (n) => trKey('uiSettingsSafetyMethodCount', {'count': n}),
              ),
            ),
            (
              trKey('uiSettingsSafetyCodes'),
              amount(
                codes,
                (n) => trKey('uiSettingsSafetyCodeCount', {'count': n}),
              ),
            ),
            (
              trKey('uiSettingsSafetyDevices'),
              amount(
                devices,
                (n) => trKey('uiSettingsSafetyDeviceCount', {'count': n}),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

/// 三個並排的小數字，字放很大時改成一行一個。
class _Facts extends StatelessWidget {
  const _Facts(this.items);

  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final wide = bigText(context);
    final facts = [
      for (final (label, value) in items)
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: ApType.sub.copyWith(color: p.text2)),
              Text(
                value,
                style: ApType.row.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
    ];
    return wide
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: facts,
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [for (final fact in facts) Expanded(child: fact)],
          );
  }
}
