import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../api_client.dart';
import '../../platform/deep_link_service.dart';
import '../../platform/invite_link.dart' show isInviteToken;

/// 有帳本邀請在等著登入以後打開：還沒登入就點了連結，或是登入錯帳號、正要換一個。
///
/// 登入頁用它說要用哪個信箱登入。誰邀請、哪一本不說：那是別人自己取的名稱，
/// 不能出現在還沒登入的頁面上。
class LoginInvite extends ChangeNotifier {
  LoginInvite() {
    _pending.addListener(_look);
    _look();
  }

  final _pending = DeepLinkService.instance.pending;
  Uri? _link;
  bool _disposed = false;

  bool get waiting => _link != null;

  /// 受邀的信箱，遮住了一部分。不知道時是空字串。
  String emailHint = '';

  /// 受邀的信箱能不能自己建立帳號。不知道時是 null。
  bool? canRegister;

  @override
  void dispose() {
    _disposed = true;
    _pending.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final link = _pending.value;
    // 登入成功時主畫面會把它取走，這一頁正在淡掉，說明不用跟著收掉。
    if (link == null || link.host != 'ledger' || link == _link) return;
    _link = link;
    emailHint = '';
    canRegister = null;
    notifyListeners();
    final token = link.queryParameters['token'] ?? '';
    if (isInviteToken(token)) unawaited(_ask(link, token));
  }

  Future<void> _ask(Uri link, String token) async {
    try {
      final reply = await ApiClient.instance.previewLedgerInvitation(token);
      if (_disposed || link != _link) return;
      emailHint = '${reply['emailHint'] ?? ''}';
      canRegister = reply['canRegister'] as bool?;
      notifyListeners();
    } catch (_) {
      // 只是說不出是哪個信箱，登入以後會說清楚。
    }
  }
}
