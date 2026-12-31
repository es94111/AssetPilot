import '../../l10n.dart';
import '../../ui/money_format.dart';
import 'home_data.dart';

/// 大數字下面那句話按下去要去哪裡。
enum HomeNoteLink { categories, budget }

/// 首頁最上面的大數字與下一行。規則和網頁的 `SkyHero.tsx` 相同。
class HomeHeadline {
  const HomeHeadline(this.label, this.value, this.note, [this.link]);

  final String label;
  final num value;
  final List<({String text, bool strong})> note;
  final HomeNoteLink? link;
}

HomeHeadline homeHeadline(
  HomeData d, {
  bool hidden = false,
  bool readOnly = false,
}) {
  String money(num v) => hidden ? hiddenAmount : formatMoney(v);
  final month = d.month.month;
  final budget = d.budget;

  if (!d.current) {
    // 過去的月份已經結束，只看收支，不再說還能花多少。
    final over = budget == null ? 0 : d.expense - budget.total;
    return HomeHeadline(
      trKey('uiRouteMonthBalance', {'month': month}),
      d.net,
      budget == null
          ? _note('uiRoutePastPlain')
          : over > 0
          ? _note('uiRoutePastOver', {'amount': money(over)})
          : _note('uiRoutePastUnder', {'amount': money(-over)}),
    );
  }

  if (budget == null) {
    if (d.empty) {
      return HomeHeadline(
        trKey('uiRouteBalance'),
        d.net,
        // 檢視者不能記帳，也不能設定預算，不要叫他去做。記過帳的人也不必再說「第一筆」。
        _note(readOnly || d.started ? 'uiRouteNoEntry' : 'uiRouteFirstEntry'),
      );
    }
    return HomeHeadline(
      trKey('uiRouteBalance'),
      d.net,
      _note(readOnly ? 'uiRouteSoFar' : 'uiRouteSetBudget'),
      readOnly ? null : HomeNoteLink.budget,
    );
  }

  // 已經超出：只看花掉的，固定支出還沒扣，不算進去。
  if (d.expense > budget.total) {
    return HomeHeadline(
      trKey('uiRouteOverTitle'),
      d.expense - budget.total,
      _note('uiRouteWhichCategories'),
      HomeNoteLink.categories,
    );
  }
  if (budget.left < 0) {
    return HomeHeadline(
      trKey('uiRouteWillOverTitle'),
      -budget.left,
      _note('uiRouteWhichCategories'),
      HomeNoteLink.categories,
    );
  }
  return HomeHeadline(
    trKey('uiRouteMonthLeft', {'month': month}),
    budget.left,
    budget.perDay == null
        ? _note('uiRouteDaysLeft', {'days': d.daysLeft})
        : _note('uiRoutePerDay', {
            'amount': money(budget.perDay!),
            'days': d.daysLeft,
          }),
  );
}

/// 句子裡的數字要粗一點，所以拆成一段一段。
List<({String text, bool strong})> _note(
  String key, [
  Map<String, Object> values = const {},
]) {
  const mark = '\u0001';
  final text = trKey(key, {
    for (final MapEntry(:key, :value) in values.entries)
      key: '$mark$value$mark',
  });
  return [
    for (final (index, part) in text.split(mark).indexed)
      if (part.isNotEmpty) (text: part, strong: index.isOdd),
  ];
}
