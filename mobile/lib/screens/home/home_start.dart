import '../../models.dart';

/// 首頁最上面的引導卡，`GET /api/home` 的 `start`。一次最多一張，要放哪一張由伺服器
/// 決定，規則在 `server/internal/dashboard/start.go`。
///
/// 這裡的判斷和網頁的 `components/features/home/start/model.ts` 相同。
enum StartKind { start, list, done, back }

/// 第一筆記好以後的三件事，照這個順序帶。
enum StartStep { budget, balance, recurring }

class HomeStart {
  const HomeStart(
    this.kind, {
    this.name = '',
    this.lastDate,
    this.done = const {},
  });

  /// 沒有、或不認得的卡片都是 null。
  static HomeStart? tryParse(Object? json) {
    if (json is! Map) return null;
    final kind = StartKind.values.asNameMap()[json['card']];
    final lastDate = DateTime.tryParse('${json['lastDate']}');
    if (kind == null || kind == StartKind.back && lastDate == null) return null;
    final steps = json['steps'];
    return HomeStart(
      kind,
      name: json['name'] is String ? json['name'] as String : '',
      lastDate: lastDate,
      done: {
        if (steps is Map)
          for (final step in StartStep.values)
            if (steps[step.name] == true) step,
      },
    );
  }

  final StartKind kind;

  /// 收起來時送給伺服器的名稱。[StartKind.start] 不能收起來，是空的。
  final String name;

  /// [StartKind.back] 才有：最後一筆在哪一天。
  final DateTime? lastDate;

  /// 做完的事。第一件是記第一筆，出現清單時一定做了，所以不在裡面。
  final Set<StartStep> done;

  /// 已經做完幾件，含第一筆。
  int get count => 1 + done.length;

  /// 分辨是不是同一張、同一個進度。
  String get version => '${kind.name} $name ${done.map((s) => s.name).join()}';
}

/// 記下「現在有多少錢」填過了，送給 `PUT /api/user/settings/start` 的名稱。
const balanceFilled = 'balance';

/// 小圖演哪一段，名稱是 `shared/guide/cards.json` 的鍵。
const recordedFilm = 'recorded';

/// 剛做完的那一件要演哪一段。一次做完好幾件時只演最後一件，不是剛做的就是 null。
String? justDone(HomeStart? before, HomeStart now) {
  if (before == null ||
      now.kind != StartKind.list && now.kind != StartKind.done) {
    return null;
  }
  if (before.kind == StartKind.start) {
    return now.kind == StartKind.list ? recordedFilm : null;
  }
  return now.done.difference(before.done).lastOrNull?.name;
}

/// 沒有剛做完的事時，圖停在哪一段的最後。
String restingFilm(HomeStart start) => start.kind == StartKind.list
    ? start.done.lastOrNull?.name ?? recordedFilm
    : start.kind.name;

/// 排好的動畫檔名。起步清單可以不照順序做，所以每件事都有「做以前已經完成幾件」的版本。
String filmAsset(String film, HomeStart start) =>
    StartStep.values.asNameMap().containsKey(film)
    ? 'card-$film-${start.count - 1}'
    : 'card-$film';

/// 預算存哪幾個月。預算不會自己延續，月底只剩五天時連下個月一起設，不然隔天就不見了。
List<DateTime> budgetMonths(DateTime month, int daysLeft) => [
  DateTime(month.year, month.month),
  if (daysLeft <= 5) DateTime(month.year, month.month + 1),
];

/// 「現在有多少錢」填的是哪一個帳戶：台幣的現金，沒有就用第一個銀行或電子錢包。
Account? pocketOf(Iterable<Account> accounts) {
  final usable = accounts.where(
    (a) =>
        a.isActive &&
        a.currency == 'TWD' &&
        const {'cash', 'bank', 'virtual_wallet'}.contains(a.category),
  );
  return usable.where((a) => a.category == 'cash').firstOrNull ??
      usable.firstOrNull;
}

/// 填的是現在的金額，存的是開始記帳以前的：把記過的收支扣回去。
int openingBalance(Account account, num now) =>
    (now - (account.balance - account.initialBalance)).round();
