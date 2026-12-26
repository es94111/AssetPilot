import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/login_api.dart';
import '../../api_client.dart';
import '../../brand.dart' show ApIconName;
import '../../google_auth.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart';
import '../entry/login_problem.dart';
import '../entry/provider_button.dart';
import '../plan/plan_save.dart' show planUncertain;
import '../plan/plan_source.dart' show planOffline;
import 'confirm_identity.dart';
import 'settings_notice.dart';

/// 在 App 裡綁定 Google：開 Google 的授權頁，回來後由伺服器核對是同一個人的同一個登入。
///
/// 綁好才回傳 true。[onUnsure] 在沒收到回應時呼叫，讓畫面重讀現在有沒有綁定。
Future<bool> linkGoogle(
  BuildContext context, {
  required VoidCallback onUnsure,
}) async =>
    await apShowSheet<bool>(
      context,
      title: trKey('uiSettingsMethodsLink'),
      builder: (_) => _LinkGoogle(onUnsure: onUnsure),
    ) ??
    false;

class _LinkGoogle extends StatefulWidget {
  const _LinkGoogle({required this.onUnsure});

  final VoidCallback onUnsure;

  @override
  State<_LinkGoogle> createState() => _LinkGoogleState();
}

class _LinkGoogleState extends State<_LinkGoogle> {
  Completer<void>? _cancelled;
  String? _problem;

  bool get _busy => _cancelled != null;

  @override
  void dispose() {
    _cancelled?.complete();
    super.dispose();
  }

  void _cancel() => setState(() {
    _cancelled?.complete();
    _cancelled = null;
  });

  Future<void> _go() async {
    final cancelled = Completer<void>();
    setState(() {
      _cancelled = cancelled;
      _problem = null;
    });
    final api = ApiClient.instance;
    String? problem;
    var started = false, linked = false;
    try {
      var link = await api.googleLinkState();
      if (link.proof == 'passkey' || link.proof == 'login') {
        if (!mounted) return;
        if (!await confirmIdentity(context)) {
          if (mounted && !cancelled.isCompleted) _cancel();
          return;
        }
        // 確認身分會換成新的登入，state 要重新拿。
        link = await api.googleLinkState();
      }
      final config = await api.config();
      if (cancelled.isCompleted) return;
      started = true;
      await GoogleAuth.link(
        clientId: '${config['googleClientId'] ?? ''}',
        baseUrl: api.baseUrl,
        state: link.state,
        cancelled: cancelled.future,
      );
      linked = true;
    } catch (error) {
      problem = _explain(error, started: started);
    }
    if (!mounted || cancelled.isCompleted) {
      // 授權碼送出以後才取消，伺服器已經綁好了，要重讀現在的樣子。
      if (linked) widget.onUnsure();
      return;
    }
    if (linked) return apClose(context, true);
    setState(() {
      _cancelled = null;
      _problem = problem;
    });
  }

  String _explain(Object error, {required bool started}) {
    final trouble = LoginProblem.from(error, LoginTrouble.google).trouble;
    // 還沒打開 Google 就讀不到，確定什麼都沒有改。
    if (!started && planUncertain(error)) {
      return trKey(
        planOffline(error) ? 'uiSettingsOffline' : 'uiAddServerBusy',
      );
    }
    if (trouble == LoginTrouble.browser) {
      return '${trouble.title}。${trouble.hint}';
    }
    // 送出授權碼以後沒收到回應，可能已經綁好了。
    if (trouble == LoginTrouble.network || trouble == LoginTrouble.server) {
      widget.onUnsure();
      return trKey('uiSettingsUnsure');
    }
    return error is ApiException && error.statusCode >= 400
        ? plainError(error)
        : trKey('uiSettingsMethodsLinkFailed');
  }

  @override
  Widget build(BuildContext context) {
    final quiet = ApType.body.copyWith(color: context.ap.text2);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(trKey('uiAppLinkGoogleWhy'), style: ApType.row),
          if (_problem != null)
            SettingNotice(_problem!, kind: NoticeKind.bad, live: true),
          ProviderButton(
            label: trKey('uiAppLinkGoogleGo'),
            brand: ApIconName.google,
            busy: _busy,
            onPressed: _go,
          ),
          if (_busy) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                trKey('uiAppLinkGoogleWait'),
                textAlign: TextAlign.center,
                style: quiet,
              ),
            ),
            Center(
              child: ApButton.text(
                label: trKey('commonCancel'),
                onPressed: _cancel,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
