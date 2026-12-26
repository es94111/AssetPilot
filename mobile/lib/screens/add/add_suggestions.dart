import 'dart:async';

import '../../api/add_api.dart';
import '../../api_client.dart';
import 'add_form.dart';

/// 打店名或備註時，問以前這樣寫的都記在哪個分類。只是排到前面的提示，使用者按了才算數。
///
/// 規則和網頁的 `useSuggestions.ts` 相同：兩個字以上、停下來才問，問不到就不顯示。
class AddSuggestions {
  AddSuggestions(this.form) {
    form.addListener(_follow);
  }

  final AddForm form;

  static const _pause = Duration(milliseconds: 250);
  static const _most = 3;

  Timer? _timer;

  /// 換了內容就加一，比較慢的舊回應不能蓋掉新的。
  int _turn = 0;
  String _type = '', _text = '';

  /// 備註的面板還開著時，正在打的字；關掉之後是 null，看 [form] 的備註。
  String? _typing;

  void typing(String? text) {
    _typing = text;
    _follow();
  }

  void _follow() {
    final note = (_typing ?? form.note).trim();
    final text = form.isTransfer || note.length < 2 ? '' : note;
    final type = form.type;
    if (text == _text && type == _type) return;
    // 舊的建議是另一種類型的，不能留到新的回來。只是多打幾個字時留著，才不會一直閃。
    final stale = text.isEmpty || type != _type;
    _type = type;
    _text = text;
    _timer?.cancel();
    final turn = ++_turn;
    if (stale) form.setSuggested(const []);
    if (text.isNotEmpty) _timer = Timer(_pause, () => _ask(turn, type, text));
  }

  Future<void> _ask(int turn, String type, String text) async {
    var ids = const <String>[];
    try {
      ids = await form.pin.run(
        () => ApiClient.instance.categorySuggestions(type: type, note: text),
      );
    } catch (_) {
      // 只是提示，沒有就照平常的順序。
    }
    if (turn == _turn) form.setSuggested(ids.take(_most).toList());
  }

  void close() {
    _timer?.cancel();
    _turn++;
  }
}
