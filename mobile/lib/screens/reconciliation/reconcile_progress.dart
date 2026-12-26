import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../offline/offline_draft_core.dart' show isPersonalLedgerId;
import 'gap.dart';

/// 一次對帳處理到哪裡。伺服器只留比對結果，沒有「已處理」的欄位，所以記在這台手機。
class ReconcileProgress {
  const ReconcileProgress({
    this.marks = const {},
    this.done = false,
    this.lines = const [],
    this.visited = const {},
    this.booked = const {},
  });

  factory ReconcileProgress._fromJson(Object? json) {
    if (json is! Map) return const ReconcileProgress();
    final marks = json['marks'], visited = json['visited'];
    final booked = json['booked'];
    return ReconcileProgress(
      marks: {
        if (marks is Map)
          for (final MapEntry(:key, :value) in marks.entries)
            '$key': ?DiffMark.values.asNameMap()[value],
      },
      done: json['done'] == true,
      lines: _unpack(json['lines']),
      visited: {
        if (visited is List)
          for (final id in visited) '$id',
      },
      booked: {
        if (booked is Map)
          for (final MapEntry(:key, :value) in booked.entries)
            if (value case {
              'currency': final String currency,
              'amount': final num amount,
            })
              '$key': (currency: currency, amount: amount),
      },
    );
  }

  final Marks marks;
  final bool done;

  /// 匯入前整理過列數的檔案，伺服器的第幾列對應原檔的第幾列。
  final List<int> lines;

  /// 從這裡打開去改的交易，回來時檢查改好了沒有。
  final Set<String> visited;

  /// 補記的在帳上是多少錢。
  final Map<String, Booked> booked;

  /// 處理過的又有變動時，「對完了」就不算數。
  ReconcileProgress mark(String id, DiffMark? mark, [Booked? money]) => _copy(
    marks: {
      for (final MapEntry(:key, :value) in marks.entries)
        if (key != id) key: value,
      id: ?mark,
    },
    booked: {
      for (final MapEntry(:key, :value) in booked.entries)
        if (key != id) key: value,
      id: ?money,
    },
    done: false,
  );

  ReconcileProgress finish() => _copy(done: true);

  ReconcileProgress visit(String id) => _copy(visited: {...visited, id});

  ReconcileProgress withLines(List<int> lines) => _copy(lines: lines);

  ReconcileProgress _copy({
    Marks? marks,
    bool? done,
    List<int>? lines,
    Set<String>? visited,
    Map<String, Booked>? booked,
  }) => ReconcileProgress(
    marks: marks ?? this.marks,
    done: done ?? this.done,
    lines: lines ?? this.lines,
    visited: visited ?? this.visited,
    booked: booked ?? this.booked,
  );

  Map<String, dynamic> _toJson() => {
    'marks': {for (final entry in marks.entries) entry.key: entry.value.name},
    'done': done,
    'lines': _pack(lines),
    'visited': visited.toList(),
    'booked': {
      for (final MapEntry(:key, :value) in booked.entries)
        key: {'currency': value.currency, 'amount': value.amount},
    },
  };
}

/// 明細可能有兩萬列，幾乎都是連號，所以只記跳號的地方：第幾個、是多少。
/// 最後一個是總數。
List<int> _pack(List<int> lines) => [
  for (final (index, line) in lines.indexed)
    if (index == 0 || line != lines[index - 1] + 1) ...[index, line],
  if (lines.isNotEmpty) lines.length,
];

List<int> _unpack(Object? saved) {
  if (saved is! List || saved.length.isEven) return const [];
  final packed = saved.whereType<int>().toList();
  if (packed.length != saved.length) return const [];
  return [
    for (var at = 0; at + 2 < packed.length; at += 2)
      for (var index = packed[at]; index < packed[at + 2]; index++)
        packed[at + 1] + index - packed[at],
  ];
}

/// 每本帳各自一份，存在手機裡。
class ReconcileProgressStore {
  ReconcileProgressStore._();

  /// 比歷次對帳列得出來的多，再舊的就清掉。
  static const _keep = 60;

  /// 每存一次加一。打開中的結果要跟著換，例如離開再打開後才按「復原」。
  static final saves = ValueNotifier<int>(0);

  static String _keyOf(String ledgerId) =>
      'assetpilot.reconcile-progress:'
      '${isPersonalLedgerId(ledgerId) ? 'personal' : ledgerId}';

  static Map<String, dynamic> _all(SharedPreferences saved, String ledgerId) {
    try {
      final json = jsonDecode(saved.getString(_keyOf(ledgerId)) ?? '{}');
      return json is Map<String, dynamic> ? json : {};
    } catch (_) {
      return {};
    }
  }

  static Future<ReconcileProgress> read(String ledgerId, String id) async {
    try {
      final saved = await SharedPreferences.getInstance();
      return ReconcileProgress._fromJson(_all(saved, ledgerId)[id]);
    } catch (_) {
      return const ReconcileProgress();
    }
  }

  /// 對完的有哪幾次。
  static Future<Set<String>> finished(String ledgerId) async {
    try {
      final saved = await SharedPreferences.getInstance();
      return {
        for (final MapEntry(:key, :value) in _all(saved, ledgerId).entries)
          if (value is Map && value['done'] == true) key,
      };
    } catch (_) {
      return const {};
    }
  }

  static Future<void> update(
    String ledgerId,
    String id,
    ReconcileProgress Function(ReconcileProgress before) change,
  ) async {
    try {
      final saved = await SharedPreferences.getInstance();
      // 從這裡到寫入之間不能等待，兩個同時改的才不會互相蓋掉。
      final all = _all(saved, ledgerId);
      final next = change(ReconcileProgress._fromJson(all.remove(id)));
      final others = all.entries.skip(
        all.length < _keep ? 0 : all.length - _keep,
      );
      await saved.setString(
        _keyOf(ledgerId),
        jsonEncode({...Map.fromEntries(others), id: next._toJson()}),
      );
      saves.value++;
    } catch (_) {
      // 手機存不下來時，只在這次打開的畫面有效。
    }
  }
}
