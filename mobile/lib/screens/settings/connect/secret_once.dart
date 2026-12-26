import '../../../l10n.dart';
import '../../../offline/connectivity_service.dart';
import '../../add/plain_error.dart';
import '../../plan/plan_save.dart' show planUncertain;
import '../../plan/plan_source.dart' show planOffline;
import '../settings_act.dart';

/// 建立只顯示一次的權杖或密鑰。
///
/// 沒收到回應時，伺服器可能已經建好，但內容再也看不到。所以再試一次會先把那一個
/// 刪掉再重新建立，不會留下沒有人拿到、卻一直有效的權杖。離開表單再打開也算同一次，
/// 由頁面保管這個物件。
class SecretOnce<T> {
  SecretOnce({
    required this.list,
    required this.idOf,
    required this.same,
    required this.post,
    required this.delete,
  });

  /// 還有效的那幾筆。
  final Future<List<T>> Function() list;
  final String Function(T row) idOf;

  /// 剛才建立的是不是這一筆。
  final bool Function(T row, Map<String, Object?> body) same;
  final Future<String> Function(Map<String, Object?> body) post;
  final Future<void> Function(String id) delete;

  /// 送出以前就有的，絕對不能刪。
  Set<String> _known = const {};

  /// 送出過、但不知道結果的內容。
  final _lost = <Map<String, Object?>>[];

  /// 回傳只顯示一次的內容。
  Future<String> create(Map<String, Object?> body) async {
    try {
      var rows = await list();
      if (_lost.isNotEmpty) {
        final stale = [
          for (final row in rows)
            if (!_known.contains(idOf(row)) &&
                _lost.any((sent) => same(row, sent)))
              idOf(row),
        ];
        for (final id in stale) {
          await goneIsDone(() => delete(id));
        }
        rows = [
          for (final row in rows)
            if (!stale.contains(idOf(row))) row,
        ];
        _lost.clear();
      }
      _known = {for (final row in rows) idOf(row)};
    } catch (error) {
      if (!planUncertain(error)) rethrow;
      throw AddRefusal(
        trKey(
          _lost.isNotEmpty
              ? 'uiApiLost'
              // 送出以前就讀不到，確定沒有建立。
              : planOffline(error)
              ? 'uiSettingsOffline'
              : 'uiAddServerBusy',
        ),
      );
    }
    final offline = !ConnectivityService.instance.online;
    try {
      return await post(body);
    } catch (error) {
      if (!planUncertain(error)) rethrow;
      _lost.add(body);
      throw AddRefusal(
        trKey(
          offline && planOffline(error) ? 'uiSettingsOffline' : 'uiApiLost',
        ),
      );
    }
  }
}
