import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../home/home_cards.dart';
import 'account_rules.dart';
import 'account_sections.dart';

/// 信用卡每期帳單：每一期刷了多少、還了多少。還款算回它清償的那一期。
class AccountCycles extends StatefulWidget {
  const AccountCycles({
    super.key,
    required this.account,
    required this.today,
    required this.cycles,
    required this.onRetry,
  });

  final Account account;
  final DateTime today;
  final AccountSection<List<StatementCycle>> cycles;
  final VoidCallback onRetry;

  @override
  State<AccountCycles> createState() => _AccountCyclesState();
}

class _AccountCyclesState extends State<AccountCycles> {
  /// 先看最近幾期，其他的按了才展開。
  static const _few = 4;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final section = widget.cycles;
    final cycles = section.data;
    final shown = _all ? cycles : cycles?.take(_few);
    final more = cycles != null && cycles.length > _few;
    return ApCard.rows(
      dividerInset: 16,
      header: ApCardHeader(title: trKey('uiAppAccCycles')),
      rows: [
        if (shown != null && shown.isNotEmpty) ...[
          for (final cycle in shown) _row(context, cycle),
          if (more)
            Semantics(
              expanded: _all,
              child: SizedBox(
                width: double.infinity,
                child: ApButton.text(
                  label: trKey(
                    _all ? 'uiAppAccCyclesLess' : 'uiAppAccCyclesMore',
                    {'count': cycles.length},
                  ),
                  icon: _all ? ApIcons.chevronUp : ApIcons.chevronDown,
                  onPressed: () => setState(() => _all = !_all),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: Text(
              trKey('uiAppAccCyclesHelp'),
              style: ApType.sub.copyWith(color: context.ap.text2),
            ),
          ),
        ] else if (section.failed)
          HomeSectionFailed(onRetry: widget.onRetry)
        else if (section.loading)
          ApSkeleton.rows(count: 2)
        else
          HomeEmptyLine(trKey('uiAppAccCyclesEmpty')),
      ],
    );
  }

  Widget _row(BuildContext context, StatementCycle cycle) {
    final currency = widget.account.currency;
    return ApRow(
      title: dateRange(cycle.start, cycle.end, widget.today),
      subtitle: cycle.current ? trKey('uiAppAccCycleNow') : null,
      amount: ApMoney(cycle.spending, currency: currency),
      note: Text(
        cycle.current
            ? trKey('uiAppAccNotYet')
            : trKey('uiAppAccPaid', {
                'amount': moneyWords(cycle.payment, currency),
              }),
      ),
    );
  }
}
