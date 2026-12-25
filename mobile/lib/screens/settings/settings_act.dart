import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../offline/connectivity_service.dart';
import '../add/plain_error.dart';
import '../plan/plan_save.dart' show planUncertain;
import '../plan/plan_source.dart' show planOffline;

/// 沒有做成的原因。[signInAgain] 時要先重新登入，確認是本人。
class ActProblem {
  const ActProblem(this.text, {this.signInAgain = false});

  final String text;
  final bool signInAgain;
}

/// 按一下就做的事：做的時候擋住重複按，失敗時分清楚是「沒有改」還是「不確定有沒有改」。
class Act extends ChangeNotifier {
  bool busy = false;
  ActProblem? problem;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void clear() {
    if (problem == null) return;
    problem = null;
    notifyListeners();
  }

  /// 做成了才回傳 true。[unsure] 是沒收到回應時說的話，這時會先呼叫 [onUnsure]，
  /// 讓畫面重讀現在的樣子。
  Future<bool> run(
    Future<void> Function() work, {
    String? unsure,
    VoidCallback? onUnsure,
  }) async {
    if (busy) return false;
    final offline = !ConnectivityService.instance.online;
    busy = true;
    problem = null;
    if (!_disposed) notifyListeners();
    try {
      await work();
      return true;
    } catch (error) {
      if (planUncertain(error) && !offline) onUnsure?.call();
      problem = actProblem(error, unsure: unsure, offline: offline);
      return false;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }
}

/// [offline] 是送出以前就沒有網路，確定什麼都沒改。
ActProblem actProblem(Object error, {String? unsure, bool offline = false}) {
  if (error is ApiException && error.reauthRequired) {
    return ActProblem(trKey('uiAppSettingsReauth'), signInAgain: true);
  }
  if (planUncertain(error)) {
    return ActProblem(
      offline && planOffline(error)
          ? trKey('uiSettingsOffline')
          : unsure ?? trKey('uiSettingsUnsure'),
    );
  }
  return ActProblem(plainError(error));
}

/// 已經不在的當成刪好了。
Future<void> goneIsDone(Future<void> Function() delete) async {
  try {
    await delete();
  } on ApiException catch (error) {
    if (error.statusCode != 404 || error.serverOld) rethrow;
  }
}
