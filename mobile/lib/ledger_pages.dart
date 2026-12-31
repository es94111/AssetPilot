import 'package:flutter/widgets.dart';

/// 換帳本時要留著的內容：表單會存回打開時的那本帳，或內容和帳本無關。
///
/// 放在頁面或面板裡就好。點通知要換回個人帳本時，沒有放這個的頁面會關掉
/// （見 [OpenPages.closeOld]），才不會拿著舊帳本的內容改到新的帳本。
class KeepOpen extends StatelessWidget {
  const KeepOpen({super.key, this.when, required this.child});

  /// 換帳本的那一刻才問，例如有沒有改過。沒給就是一直留著。
  final bool Function()? when;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// [route] 裡面有沒有要留著的內容。
bool keepsOpen(Route<dynamic> route) {
  var found = false;
  void visit(Element element) {
    if (found) return;
    // 最外面的那個決定，裡面的不用再看。
    if (element.widget case final KeepOpen content) {
      found = content.when?.call() ?? true;
    } else {
      element.visitChildren(visit);
    }
  }

  if (route is ModalRoute) route.subtreeContext?.visitChildElements(visit);
  return found;
}

/// 記得蓋在主畫面上的每一頁、面板和對話框，由下往上。
class OpenPages extends NavigatorObserver {
  /// 主畫面所在的導覽有掛上這個時才找得到。
  static OpenPages? of(BuildContext context) =>
      Navigator.of(context).widget.observers.whereType<OpenPages>().firstOrNull;

  final _routes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (at >= 0) _routes.removeAt(at);
    if (newRoute != null) {
      _routes.insert(at < 0 ? _routes.length : at, newRoute);
    }
  }

  /// 關掉屬於舊帳本的頁面。留著的頁面上面的面板和對話框是它的，一起留著。
  ///
  /// 回傳主畫面自己有沒有留著的面板。有的話，打開面板的那一頁也不能關。
  bool closeOld() {
    var under = false, panel = false;
    for (final (at, route) in [..._routes].indexed) {
      if (route.isFirst) continue;
      final popup = route is PopupRoute;
      final keep = popup && under || keepsOpen(route);
      if (keep && popup && at == 1) panel = true;
      if (!keep) navigator?.removeRoute(route);
      under = keep;
    }
    return panel;
  }

  /// [page] 和主畫面之間還有別的頁面，關掉它不會直接回到主畫面。
  bool hasBelow(Route<dynamic> page) => _routes.indexOf(page) > 1;

  /// 關掉蓋住 [page] 的頁面，讓它回到最上面，它自己的面板留著。
  /// 上面還有在填的東西時不動。
  void reveal(Route<dynamic> page) {
    final above = _routes.skip(_routes.indexOf(page) + 1).toList();
    final own = above.takeWhile((route) => route is PopupRoute).length;
    if (own == above.length || above.skip(own).any(keepsOpen)) return;
    final top = own == 0 ? page : above[own - 1];
    navigator?.popUntil((route) => route == top);
  }
}
