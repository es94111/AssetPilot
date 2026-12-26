import 'dart:async';

import '../../api/insight_api.dart';
import '../../l10n.dart';
import '../plan/plan_source.dart';
import 'board_model.dart';

/// 伺服器給的帳戶種類，對應帳戶頁的說法。兩頁才會叫同一個名字。
String boardGroupName(String group) => switch (group) {
  '銀行' => trKey('featuresAccountsTypeLabelsBank'),
  '現金' => trKey('featuresAccountsTypeLabelsCash'),
  '虛擬錢包' => trKey('featuresAccountsTypeLabelsVirtual_wallet'),
  '信用卡' => trKey('featuresAccountsTypeLabelsCredit_card'),
  '帳戶' => trKey('uiBoardOtherAccounts'),
  '投資' => trKey('uiHomeNetWorthStocks'),
  _ => group,
};

class BoardSource extends PlanSource<Board> {
  /// 伺服器還在查月底的收盤價時，每次隔幾秒再讀，和網頁的 `usePendingReload.ts`
  /// 相同。
  static const _waits = [3, 4, 6, 8, 10, 15, 15, 15, 20, 20, 20];
  Timer? _timer;
  int _tries = 0;
  bool _closed = false;

  /// 還在等收盤價。等太久就不再等。
  bool get asking => (data?.pricesPending ?? false) && _tries < _waits.length;

  @override
  Future<Board> fetch() async =>
      Board.fromJson(await api.infoBoard(), nameOf: boardGroupName);

  /// 這次沒讀到也要再試，說好會自動更新就要做到。
  @override
  Future<void> load() async {
    await super.load();
    _timer?.cancel();
    if (_closed) return;
    if (data?.pricesPending != true) {
      _tries = 0;
    } else if (_tries < _waits.length) {
      _timer = Timer(Duration(seconds: _waits[_tries]), () {
        _tries++;
        unawaited(load());
      });
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    super.dispose();
  }
}
