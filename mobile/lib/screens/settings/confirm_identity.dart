import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/login_api.dart';
import '../../api_client.dart';
import '../../apple_auth.dart';
import '../../brand.dart' show ApIconName;
import '../../google_auth.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../passkey_auth.dart';
import '../../ui/ui.dart';
import '../../widgets/turnstile_widget.dart';
import '../add/plain_error.dart';
import '../entry/login_problem.dart';
import '../entry/problem_note.dart';
import '../entry/provider_button.dart';

/// 做危險的事之前先確認是本人：五分鐘內登入過就直接通過，否則請他用可用的登入方式再確認一次。
///
/// 通過才回傳 true。取消、失敗或登入成別人都是 false，原因由這裡自己說明。
/// 要在送出以前呼叫，填好的內容留在原本的頁面上。測試時換掉 [confirmIdentity]。
Future<bool> Function(BuildContext context) confirmIdentity = askIdentity;

/// 用 Google 或 Apple 再登入一次，證明信箱是本人的。不用先登出，反悔時什麼都沒有變。
///
/// Passkey 只證明是同一個人，不能證明信箱，所以不列。這個帳號沒有綁其他登入方式時是
/// null，要請他登出，改用那個信箱登入。
Future<bool?> Function(BuildContext context) confirmMailbox = askMailbox;

/// 正在確認的那個畫面。畫面已經不在就不算。
BuildContext? _asking;

Future<bool> askIdentity(BuildContext context) async =>
    await _ask(context, mailbox: false) ?? false;

Future<bool?> askMailbox(BuildContext context) => _ask(context, mailbox: true);

Future<bool?> _ask(BuildContext context, {required bool mailbox}) async {
  if (_asking?.mounted ?? false) return false; // 連按兩下只開一個
  _asking = context;
  try {
    final (:way, :error) = await _tryRead(mailbox: mailbox);
    if (error == null) {
      if (way == null) return true;
      if (mailbox && !way.provesMailbox) return null;
    }
    if (!context.mounted) return false;
    return await apShowSheet<bool>(
          context,
          title: trKey('uiAppConfirmTitle'),
          builder: (_) => _Confirm(way: way, error: error, mailbox: mailbox),
        ) ??
        false;
  } finally {
    _asking = null;
  }
}

/// 怎麼確認：是誰、能不能用 Passkey 和 Google、要不要真人驗證。
class _Way {
  const _Way(this.user, this._config, {required this.passkey});

  final AppUser user;
  final Map<String, dynamic> _config;
  final bool passkey;

  /// 可以用 Google 時的用戶端代號。
  String? get google => user.googleLinked && _config['googleCodeFlow'] == true
      ? _config['googleClientId'] as String?
      : null;

  String? get apple {
    final id = _config['appleClientId'];
    return AppleAuth.isSupported &&
            user.appleLinked &&
            _config['appleEnabled'] == true &&
            id is String &&
            id.isNotEmpty
        ? id
        : null;
  }

  /// 有沒有能證明信箱的方式。
  bool get provesMailbox => google != null || apple != null;

  bool get appleWebOnly =>
      user.appleLinked && _config['appleWebEnabled'] == true && apple == null;

  String? get siteKey => _config['turnstileEnabled'] == true
      ? _config['turnstileSiteKey'] as String?
      : null;
}

/// null 是不用再確認。比較舊的伺服器不會說，照樣送出，由那個端點自己檢查。
/// [mailbox] 是要證明信箱，剛登入過也不算。
Future<_Way?> _read({required bool mailbox}) async {
  final api = ApiClient.instance;
  final need = mailbox ? 'login' : await api.neededProof();
  if (need != 'passkey' && need != 'login') return null;
  final (me, config) = await (api.me(), api.config()).wait;
  return _Way(AppUser.fromJson(me), config, passkey: need == 'passkey');
}

Future<({_Way? way, Object? error})> _tryRead({required bool mailbox}) async {
  try {
    return (way: await _read(mailbox: mailbox), error: null);
  } on ParallelWaitError<Object?, (AsyncError?, AsyncError?)> catch (e) {
    return (way: null, error: (e.errors.$1 ?? e.errors.$2)!.error);
  } catch (e) {
    return (way: null, error: e);
  }
}

class _Confirm extends StatefulWidget {
  const _Confirm({
    required this.way,
    required this.error,
    required this.mailbox,
  });

  final _Way? way;
  final bool mailbox;

  /// 連怎麼確認都沒有讀到的原因。
  final Object? error;

  @override
  State<_Confirm> createState() => _ConfirmState();
}

class _ConfirmState extends State<_Confirm> {
  late _Way? _way = widget.way;
  late Object? _unread = widget.error;
  bool _reading = false;

  /// 沒有完成的原因：標題與下一步。
  (String, String)? _problem;
  LoginTrouble? _waitingFor;
  Completer<void>? _cancelled;

  String? _turnstileToken;
  bool _turnstileBlocked = false;
  int _turnstileNonce = 0;

  @override
  void dispose() {
    // 往下拉關掉也是取消，之後才回來的登入會被撤銷。
    _cancelled?.complete();
    super.dispose();
  }

  Future<void> _retry() async {
    setState(() => _reading = true);
    final (:way, :error) = await _tryRead(mailbox: widget.mailbox);
    if (!mounted) return;
    if (error == null && way == null) return apClose(context, true);
    if (widget.mailbox && way != null && !way.provesMailbox) {
      return apClose(context, false);
    }
    setState(() {
      _reading = false;
      _way = way;
      _unread = error;
    });
  }

  void _resetTurnstile() {
    _turnstileToken = null;
    _turnstileBlocked = false;
    _turnstileNonce++;
  }

  void _cancel() => setState(() {
    _cancelled?.complete();
    _cancelled = null;
    _waitingFor = null;
    _resetTurnstile();
  });

  Future<void> _go(
    LoginTrouble how,
    Future<void> Function(LoginRenewal renewal, Future<void> cancelled) start,
  ) async {
    final way = _way!;
    if (way.siteKey != null && _turnstileToken == null) {
      final missing = _turnstileBlocked
          ? LoginTrouble.humanDown
          : LoginTrouble.human;
      return setState(() => _problem = (missing.title, missing.hint));
    }
    final renewal = ApiClient.instance.renewal(way.user.id);
    if (renewal == null) return apClose(context, false); // 已經登出了
    _cancelled?.complete(); // 換一種方式，前一種就不等了
    final cancelled = _cancelled = Completer<void>();
    setState(() {
      _waitingFor = how;
      _problem = null;
    });
    Object? error;
    try {
      await start(renewal, cancelled.future);
    } catch (e) {
      error = e;
    }
    if (!mounted || cancelled.isCompleted) return;
    if (error == null) return apClose(context, true);
    setState(() {
      _cancelled = null;
      _waitingFor = null;
      _problem = how == LoginTrouble.apple && AppleAuth.isUserCancelled(error!)
          ? null
          : _explain(error!, how);
      _resetTurnstile();
    });
  }

  (String, String) _explain(Object error, LoginTrouble how) {
    final other = (
      trKey('uiAppConfirmOtherTitle'),
      trKey('uiAppConfirmOtherHint', {'email': _way!.user.email}),
    );
    if (error is OtherAccount) return other;
    final problem = LoginProblem.from(error, how);
    return switch (problem.trouble) {
      // 選到沒有在這裡開過帳號的 Google。
      LoginTrouble.emailNotAllowed || LoginTrouble.registrationClosed => other,
      LoginTrouble.passkeyUnfinished => (
        problem.title,
        trKey('uiAppConfirmPasskeyHint'),
      ),
      _ => (problem.title, problem.hint),
    };
  }

  void _passkey() => _go(
    LoginTrouble.passkey,
    (renewal, cancelled) => PasskeyAuth.signIn(
      baseUrl: ApiClient.instance.baseUrl,
      turnstileToken: _turnstileToken,
      cancelled: cancelled,
      renewal: renewal,
    ),
  );

  void _apple() => _go(
    LoginTrouble.apple,
    (renewal, cancelled) => AppleAuth.signIn(
      clientId: _way!.apple!,
      baseUrl: ApiClient.instance.baseUrl,
      turnstileToken: _turnstileToken,
      cancelled: cancelled,
      renewal: renewal,
    ),
  );

  void _google() => _go(
    LoginTrouble.google,
    (renewal, cancelled) => GoogleAuth.signIn(
      clientId: _way!.google!,
      baseUrl: ApiClient.instance.baseUrl,
      turnstileToken: _turnstileToken,
      cancelled: cancelled,
      renewal: renewal,
      email: _way!.user.email,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final quiet = ApType.body.copyWith(color: context.ap.text2);
    final way = _way;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(trKey('uiAppConfirmWhy'), style: ApType.row),
          if (way == null)
            ProblemNote(
              title: trKey('uiAppConfirmUnread'),
              hint: plainError(_unread!),
              action: ApButton.outline(
                label: trKey('uiAppRetry'),
                busy: _reading,
                onPressed: _retry,
              ),
            )
          else ...[
            Text(way.user.email, style: quiet),
            if (way.siteKey case final key?) _turnstile(context, key),
            if (_problem case (final title, final hint))
              ProblemNote(title: title, hint: hint),
            if (way.appleWebOnly && way.google == null && !way.passkey)
              ProblemNote(
                title: trKey('uiAppConfirmUnread'),
                hint: '請到網頁版使用 Apple 登入，再完成這項操作。',
              ),
            if (way.apple != null)
              AppleSignInButton(
                onPressed: _apple,
                busy: _waitingFor == LoginTrouble.apple,
              ),
            if (way.passkey ||
                (!way.appleWebOnly && way.apple == null && way.google == null))
              ApButton(
                label: trKey('settingsAccountReauthConfirm'),
                large: true,
                busy: _waitingFor == LoginTrouble.passkey,
                onPressed: _passkey,
              ),
            if (way.google != null)
              ProviderButton(
                label: trKey('uiAppConfirmGoogle'),
                brand: ApIconName.google,
                busy: _waitingFor == LoginTrouble.google,
                onPressed: _google,
              ),
            if (_waitingFor != null && _waitingFor != LoginTrouble.apple) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  '${trKey('uiAppEntryWaitPasskey')}\n'
                  '${trKey('uiAppConfirmWaitClosed')}',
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
        ],
      ),
    );
  }

  Widget _turnstile(BuildContext context, String siteKey) {
    final compact = MediaQuery.sizeOf(context).width - 32 < 300;
    final brightness = Theme.of(context).brightness;
    return TurnstileWidget(
      key: ValueKey((_turnstileNonce, compact, brightness)),
      siteKey: siteKey,
      baseUrl: ApiClient.instance.baseUrl,
      compact: compact,
      brightness: brightness,
      onToken: (token) => setState(() {
        _turnstileToken = token;
        _turnstileBlocked = false;
        if (_problem?.$1 == LoginTrouble.human.title ||
            _problem?.$1 == LoginTrouble.humanDown.title) {
          _problem = null;
        }
      }),
      onError: (reason) => setState(() {
        _turnstileToken = null;
        _turnstileBlocked = reason == 'error';
      }),
    );
  }
}
