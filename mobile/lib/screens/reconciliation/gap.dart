import '../../models.dart';

enum DiffKind {
  /// 看起來是同一筆，但金額不同。
  mismatch,

  /// 銀行有、帳上沒有。
  statementOnly,

  /// 帳上有、銀行沒有。
  ledgerOnly,
}

/// 帳上和銀行不一樣的一筆。
class DiffItem {
  const DiffItem({
    required this.id,
    required this.kind,
    required this.date,
    this.income = false,
    this.ledgerId = '',
    this.line = 0,
    this.ledgerAmount = 0,
    this.statementAmount = 0,
    this.ledgerText = '',
    this.statementText = '',
  });

  factory DiffItem.fromJson(Map<String, dynamic> json) {
    num number(String key) => json[key] is num ? json[key] as num : 0;
    String text(String key) => '${json[key] ?? ''}'.trim();
    return DiffItem(
      id: text('id'),
      kind: switch (json['kind']) {
        'ledger_only' => DiffKind.ledgerOnly,
        'statement_only' => DiffKind.statementOnly,
        _ => DiffKind.mismatch,
      },
      date: text('date'),
      income: json['direction'] == 'credit',
      ledgerId: text('ledgerId'),
      line: number('statementLine').toInt(),
      ledgerAmount: number('ledgerAmount'),
      statementAmount: number('statementAmount'),
      ledgerText: text('ledgerDescription'),
      statementText: text('statementDescription'),
    );
  }

  final String id;
  final DiffKind kind;
  final String date;

  /// 進來的錢。
  final bool income;

  /// 帳上那一筆的識別碼，銀行才有的那種是空字串。
  final String ledgerId;

  /// 伺服器說的明細第幾列。
  final int line;
  final num ledgerAmount, statementAmount;
  final String ledgerText, statementText;

  num _signed(num amount) => income ? amount : -amount;

  /// 這一筆讓帳上比銀行多了多少。負的是少。
  num get effect => switch (kind) {
    DiffKind.ledgerOnly => _signed(ledgerAmount),
    DiffKind.statementOnly => -_signed(statementAmount),
    DiffKind.mismatch => _signed(ledgerAmount) - _signed(statementAmount),
  };
}

/// 一次對帳。
class ReconcileSession {
  ReconcileSession.fromJson(Map<String, dynamic> json)
    : id = '${json['id'] ?? ''}',
      accountId = '${json['accountId'] ?? ''}',
      filename = '${json['filename'] ?? ''}',
      currency = '${json['currency'] ?? 'TWD'}',
      from = '${json['periodStart'] ?? ''}',
      to = '${json['periodEnd'] ?? ''}',
      statementTotal = _int(json['statementTotal']),
      ledgerTotal = _int(json['ledgerTotal']),
      matched = _int(json['matchedCount']),
      differences = switch (json['counts']) {
        final Map counts => counts.values.fold(0, (sum, n) => sum + _int(n)),
        _ => 0,
      },
      createdAt = _int(json['createdAt']),
      skipped = {
        if (json['skippedTypes'] case final Map types)
          for (final MapEntry(:key, :value) in types.entries)
            '$key': _int(value),
      };

  static int _int(Object? value) => value is num ? value.toInt() : 0;

  final String id;

  /// 空字串是全部帳戶一起比。
  final String accountId;
  final String filename;

  /// 明細寫的幣別。CSV 沒有這一欄，伺服器一律寫台幣。
  final String currency;

  /// 明細的期間，伺服器看不出來時是空字串。
  final String from, to;
  final int statementTotal, ledgerTotal, matched, differences;
  final int createdAt;

  /// 明細裡不是收支、沒有拿來比對的紀錄：種類與筆數。
  final Map<String, int> skipped;
}

/// [added] 已經補記。[fixed] 帳上那一筆已經改好或刪掉。[known] 看過了，沒問題。
enum DiffMark { added, fixed, known }

typedef Marks = Map<String, DiffMark>;

/// 補記以後帳上真正的幣別與金額。
typedef Booked = ({String currency, num amount});

int _cents(num value) => (value * 100).round();

/// 補記的那一筆讓帳上比銀行多了多少。台幣只記整數，所以可能差幾角。
/// 外幣和台幣不能相減，不算。
num leftover(DiffItem item, Booked? booked) => booked?.currency == 'TWD'
    ? (_cents(item._signed(booked!.amount)) -
              _cents(item._signed(item.statementAmount))) /
          100
    : 0;

/// 伺服器配對時前後多看幾天，所以帳上會多出明細期間以外的交易。它們本來就不會在
/// 這份明細裡，不能算成差異。
({List<DiffItem> inside, List<DiffItem> outside}) splitByPeriod(
  List<DiffItem> items,
  String from,
  String to,
) {
  bool out(DiffItem item) =>
      item.kind == DiffKind.ledgerOnly &&
      from.isNotEmpty &&
      to.isNotEmpty &&
      (item.date.compareTo(from) < 0 || item.date.compareTo(to) > 0);
  return (
    inside: [
      for (final item in items)
        if (!out(item)) item,
    ],
    outside: items.where(out).toList(),
  );
}

/// [gap] 是帳上比銀行多多少，負的是少。改好的不算，補記的只算取整數差的那一點。
/// [known] 是其中幾筆標示過沒問題。
typedef GapSummary = ({num gap, int known, int handled, int total});

GapSummary summarize(
  List<DiffItem> items,
  Marks marks, [
  Map<String, Booked> booked = const {},
]) {
  var gap = 0, known = 0, handled = 0;
  for (final item in items) {
    final mark = marks[item.id];
    if (mark != null) handled++;
    if (mark == DiffMark.known) known++;
    // 用分來加，小數才不會有誤差。
    gap += switch (mark) {
      DiffMark.fixed => 0,
      DiffMark.added => _cents(leftover(item, booked[item.id])),
      _ => _cents(item.effect),
    };
  }
  return (gap: gap / 100, known: known, handled: handled, total: items.length);
}

/// 日期由新到舊，同一天金額大的在前面。處理過的留在原位，按了標示以後才不會跳走。
List<DiffItem> inOrder(List<DiffItem> items) => [...items]
  ..sort((a, b) {
    final byDate = b.date.compareTo(a.date);
    return byDate != 0 ? byDate : b.effect.abs().compareTo(a.effect.abs());
  });

/// 去改過的那一筆，現在帳上的樣子還算不算差異。[tx] 是 null 表示已經刪掉。
bool isFixed(DiffItem item, Txn? tx, ReconcileSession session) {
  if (tx == null) return item.kind == DiffKind.ledgerOnly;
  if (item.kind == DiffKind.mismatch) {
    return _cents(tx.amount) == _cents(item.statementAmount);
  }
  return session.accountId.isNotEmpty && tx.accountId != session.accountId ||
      session.from.isNotEmpty && tx.date.compareTo(session.from) < 0 ||
      session.to.isNotEmpty && tx.date.compareTo(session.to) > 0;
}

/// 金額剛好等於整個差額的那一筆，多半就是答案。只有一筆時才說。
String? culprit(
  List<DiffItem> items,
  Marks marks, [
  Map<String, Booked> booked = const {},
]) {
  final gap = _cents(summarize(items, marks, booked).gap);
  if (gap == 0) return null;
  final open = [
    for (final item in items)
      if (marks[item.id] == null) item,
  ];
  final same = open.where((item) => _cents(item.effect) == gap).toList();
  return same.length == 1 && open.length > 1 ? same.first.id : null;
}
