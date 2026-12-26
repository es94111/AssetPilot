import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import 'home_actions.dart';
import 'home_cards.dart';
import 'home_data.dart';

/// 接下來 7 天要付和會進來的錢。和選的月份無關。
class HomeUpcomingCard extends StatelessWidget {
  const HomeUpcomingCard({
    super.key,
    required this.upcoming,
    required this.hidden,
    required this.actions,
  });

  /// 最多列幾筆，其他的只寫還有幾筆。
  static const _shown = 3;

  final HomeUpcoming upcoming;
  final bool hidden;
  final HomeActions actions;

  String _money(num v) => hidden ? hiddenAmount : formatMoney(v);

  @override
  Widget build(BuildContext context) {
    final quiet = ApType.sub.copyWith(color: context.ap.text2);
    final header = ApCardHeader(
      padding: homeHeaderPadding,
      title: trKey('uiAppHomeUpcoming', {'days': upcoming.days}),
      link: trKey('uiHomeUpcomingLink'),
      onLink: actions.openRecurring,
    );
    final items = upcoming.items;
    if (items.isEmpty) {
      return ApCard.rows(
        header: header,
        rows: [HomeEmptyLine(trKey('uiHomeUpcomingEmpty'))],
      );
    }
    return ApTicketStack(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(
              [
                trKey('uiHomeUpcomingCount', {'count': items.length}),
                if (upcoming.expense > 0)
                  trKey('uiHomeUpcomingOut', {
                    'amount': _money(upcoming.expense),
                  }),
                if (upcoming.income > 0)
                  trKey('uiHomeUpcomingIn', {
                    'amount': _money(upcoming.income),
                  }),
              ].join('，'),
              style: quiet,
            ),
          ),
        ],
      ),
      tickets: [
        for (final item in items.take(_shown))
          ApTicket(
            date: item.date,
            title: item.title,
            subtitle: [
              switch (item.daysAway) {
                0 => trKey('featuresCalendarToday'),
                1 => trKey('uiAppHomeTomorrow'),
                final days => trKey('uiAppHomeInDays', {'days': days}),
              },
              if (item.account.isNotEmpty) item.account,
            ].join(' · '),
            amount: ApMoney.flow(
              item.amount,
              item.income ? ApFlow.income : ApFlow.expense,
            ),
            onTap: actions.openRecurring,
          ),
      ],
      footer: items.length <= _shown
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Text(
                trKey('uiHomeUpcomingMore', {'count': items.length - _shown}),
                style: quiet,
              ),
            ),
    );
  }
}
