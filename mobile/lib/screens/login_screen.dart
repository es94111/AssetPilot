import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../apple_auth.dart';
import '../brand.dart';
import '../google_auth.dart';
import '../l10n.dart';
import '../passkey_auth.dart';
import '../platform/platform_info.dart';
import '../ui/charts/charts.dart';
import '../ui/ui.dart';
import '../widgets/turnstile_widget.dart';
import 'entry/entry_sky.dart';
import 'entry/first_run.dart';
import 'entry/login_help.dart';
import 'entry/login_invite.dart';
import 'entry/login_problem.dart';
import 'entry/problem_note.dart';
import 'entry/provider_button.dart';
import 'about/legal_screen.dart';

/// 登入。天空跟著時段變，第三方登入方式依伺服器設定顯示。

class LoginScreen extends StatefulWidget {
  /// 登入成功後呼叫，由 AuthGate 切換到主畫面。
  final VoidCallback onLoggedIn;
  const LoginScreen({super.key, required this.onLoggedIn});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  LoginProblem? _problem;

  // 後端設定（來自 /api/config）
  bool _configLoading = true;
  bool _configFailed = false;
  LoginFirstTime? _signUp;
  bool _turnstileEnabled = false;
  String? _siteKey;
  bool _googleEnabled = false;
  String? _googleClientId;
  bool _appleEnabled = false;
  String? _appleClientId;

  /// 等著登入以後打開的帳本邀請。
  final _invite = LoginInvite();

  /// 第一次來的人能不能自己建立帳號。受邀的信箱另外問過，以它為準。
  LoginFirstTime? get _firstTime => switch ((_invite.canRegister, _signUp)) {
    (true, _?) when _googleEnabled || _appleEnabled => LoginFirstTime.open,
    (false, LoginFirstTime.open) => LoginFirstTime.list,
    _ => _signUp,
  };

  /// 為什麼要登入。這一頁打開之後就不變，按了登入也不會換掉。
  final _line = trKey(
    ApiClient.instance.sessionLapsed ? 'uiAppEntryLapsed' : 'uiEntryLoginLine',
  );

  /// 正在等哪一種登入，用它看不出原因時的說法代表。
  LoginTrouble? _waitingFor;
  Completer<void>? _cancelled;

  // Turnstile 狀態
  String? _turnstileToken;
  bool _turnstileBlocked = false; // 驗證沒有載入，不是使用者沒勾
  int _turnstileNonce = 0; // 改變即強制重建 widget（重新取得 token）

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    setState(() => _configLoading = true);
    try {
      final cfg = await ApiClient.instance.config();
      if (!mounted) return;
      setState(() {
        _turnstileEnabled =
            cfg['turnstileEnabled'] == true &&
            (cfg['turnstileSiteKey'] is String);
        _siteKey = cfg['turnstileSiteKey'] as String?;
        _googleEnabled =
            cfg['googleCodeFlow'] == true && (cfg['googleClientId'] is String);
        _googleClientId = cfg['googleClientId'] as String?;
        _appleEnabled =
            AppleAuth.isSupported &&
            cfg['appleEnabled'] == true &&
            (cfg['appleClientId'] is String) &&
            (cfg['appleClientId'] as String).isNotEmpty;
        _appleClientId = cfg['appleClientId'] as String?;
        _configFailed = false;
        // 有名單時只收名單上的人，開放註冊也一樣。
        _signUp =
            !(_googleEnabled || _appleEnabled) ||
                cfg['oauthRegistrationEnabled'] == false
            ? LoginFirstTime.closed
            : cfg['publicRegistration'] == true &&
                  cfg['allowlistEnabled'] != true
            ? LoginFirstTime.open
            : LoginFirstTime.list;
        _turnstileToken = null;
        _turnstileNonce++;
      });
    } catch (_) {
      // 取不到設定（舊後端或網路問題）→ 當作無 Turnstile、不顯示提供者按鈕，
      // 並說出來，讓使用者可以再載入一次。
      if (!mounted) return;
      setState(() {
        _configFailed = true;
        _signUp = null;
        _turnstileEnabled = false;
        _googleEnabled = false;
        _appleEnabled = false;
      });
    } finally {
      if (mounted) setState(() => _configLoading = false);
    }
  }

  void _resetTurnstile() => setState(() {
    _turnstileToken = null;
    _turnstileBlocked = false;
    _turnstileNonce++;
  });

  bool _requireTurnstile() {
    if (!_turnstileEnabled || _turnstileToken != null) return true;
    setState(
      () => _problem = LoginProblem(
        _turnstileBlocked ? LoginTrouble.humanDown : LoginTrouble.human,
      ),
    );
    return false;
  }

  /// 瀏覽器被關掉時 App 不會知道，要能自己取消，不必等五分鐘。
  void _cancelSignIn() {
    _cancelled?.complete();
    _cancelled = null;
    setState(() => _waitingFor = null);
    if (_turnstileEnabled) _resetTurnstile();
  }

  /// [way] 是看不出失敗原因時的說法。
  Future<void> _signIn(
    LoginTrouble way,
    Future<void> Function(String? turnstileToken, Future<void> cancelled) start,
  ) async {
    if (!_requireTurnstile()) return;
    _cancelled?.complete(); // 換一種方式登入，前一種就不等了
    final cancelled = _cancelled = Completer<void>();
    // 登入成功時這一頁就不在了，先記下導覽，才能打開使用教學。
    final navigator = Navigator.of(context);
    setState(() {
      _waitingFor = way;
      _problem = null;
    });
    Object? error;
    try {
      await start(_turnstileToken, cancelled.future);
      if (mounted) widget.onLoggedIn();
      unawaited(offerFirstRun(navigator));
    } catch (e) {
      error = e;
    }
    // 已經取消或換了一種方式，這一次的結果不再影響畫面。
    if (!mounted || cancelled.isCompleted) return;
    _cancelled = null;
    setState(() {
      _waitingFor = null;
      // Apple 的視窗是使用者自己關掉的話，不用說明。
      if (error != null &&
          !(way == LoginTrouble.apple && AppleAuth.isUserCancelled(error))) {
        _problem = LoginProblem.from(error, way);
      }
    });
    if (error != null && _turnstileEnabled) _resetTurnstile();
  }

  void _googleSignIn() => _signIn(
    LoginTrouble.google,
    (turnstileToken, cancelled) => GoogleAuth.signIn(
      clientId: _googleClientId!,
      baseUrl: ApiClient.instance.baseUrl,
      turnstileToken: turnstileToken,
      cancelled: cancelled,
    ),
  );

  void _passkeySignIn() => _signIn(
    LoginTrouble.passkey,
    (turnstileToken, cancelled) => PasskeyAuth.signIn(
      baseUrl: ApiClient.instance.baseUrl,
      turnstileToken: turnstileToken,
      cancelled: cancelled,
    ),
  );

  void _appleSignIn() => _signIn(
    LoginTrouble.apple,
    (turnstileToken, cancelled) => AppleAuth.signIn(
      clientId: _appleClientId!,
      baseUrl: ApiClient.instance.baseUrl,
      turnstileToken: turnstileToken,
      cancelled: cancelled,
    ),
  );

  @override
  void dispose() {
    _cancelled?.complete();
    _invite.dispose();
    super.dispose();
  }

  /// 名單外的人收到邀請時，下一步不一樣：邀請還在，要請網站的管理員開放。
  ProblemNote _explain(LoginProblem problem) =>
      _invite.waiting && problem.trouble == LoginTrouble.emailNotAllowed
      ? ProblemNote(
          title: problem.title,
          hint: trKey('uiEntryLoginInviteNotAllowed'),
        )
      : ProblemNote.login(problem);

  @override
  Widget build(BuildContext context) => EntryPage(
    footer: const _Unfold(child: _Footer()),
    child: ListenableBuilder(
      listenable: _invite,
      builder: (context, _) {
        final sky = ApSkyScope.of(context);
        final quiet = ApType.body.copyWith(color: sky.text2);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: EntryMark()),
            const SizedBox(height: 16),
            Semantics(
              header: true,
              child: Text(
                'AssetPilot',
                textAlign: TextAlign.center,
                style: ApType.title.copyWith(color: sky.text),
              ),
            ),
            const SizedBox(height: 4),
            if (_invite.waiting) ...[
              Text(
                trKey('uiEntryLoginInvite'),
                textAlign: TextAlign.center,
                style: ApType.row.copyWith(color: sky.text),
              ),
              const SizedBox(height: 2),
              Semantics(
                liveRegion: true,
                child: Text(
                  _invite.emailHint.isEmpty
                      ? trKey('uiEntryLoginInviteAny')
                      : trKey('uiEntryLoginInviteAs', {
                          'email': _invite.emailHint,
                        }),
                  textAlign: TextAlign.center,
                  style: quiet,
                ),
              ),
            ] else
              Text(
                _line,
                textAlign: TextAlign.center,
                style: ApType.row.copyWith(color: sky.text2),
              ),
            _Unfold(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 28),
                  if (_turnstileEnabled && _siteKey != null) ...[
                    _turnstile(context),
                    const SizedBox(height: 12),
                  ],
                  if (_problem case final problem?) ...[
                    _explain(problem),
                    const SizedBox(height: 12),
                  ],
                  // Apple 規範要求使用 Sign in with Apple 時，該按鈕在畫面上的
                  // 優先順序不得低於其他第三方登入按鈕，因此放在最上方。
                  if (_appleEnabled) ...[
                    AppleSignInButton(
                      busy: _waitingFor == LoginTrouble.apple,
                      onPressed: _appleSignIn,
                    ),
                    const SizedBox(height: 12),
                  ],
                  ApButton(
                    label: trKey('authPasskeyButton'),
                    // 字放很大時，留給字，才不會只剩一個字掉到下一行。
                    icon: MediaQuery.textScalerOf(context).scale(17) > 28
                        ? null
                        : ApIcons.fingerprintPattern,
                    large: true,
                    busy: _waitingFor == LoginTrouble.passkey,
                    onPressed: _passkeySignIn,
                  ),
                  if (_googleEnabled) ...[
                    const SizedBox(height: 12),
                    ProviderButton(
                      label: trKey('authGoogleButton'),
                      brand: ApIconName.google,
                      busy: _waitingFor == LoginTrouble.google,
                      onPressed: _googleSignIn,
                    ),
                  ] else if (_configLoading) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      label: trKey('commonLoading'),
                      child: Container(
                        height: 56,
                        decoration: BoxDecoration(
                          color: context.ap.surface.withValues(alpha: .4),
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ],
                  if (_waitingFor case final LoginTrouble way
                      when way != LoginTrouble.apple) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        '${trKey(way == LoginTrouble.google ? 'uiAppEntryWaitGoogle' : 'uiAppEntryWaitPasskey')}\n'
                        '${trKey('uiAppEntryWaitClosed')}',
                        textAlign: TextAlign.center,
                        style: quiet,
                      ),
                    ),
                    Center(
                      child: TextButton(
                        onPressed: _cancelSignIn,
                        style: TextButton.styleFrom(
                          foregroundColor: sky.text,
                          minimumSize: const Size(88, ApLayout.touch),
                        ),
                        child: Text(
                          trKey('commonCancel'),
                          style: ApType.row.copyWith(
                            color: sky.text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (_configFailed && !_configLoading) ...[
                    const SizedBox(height: 12),
                    ProblemNote(
                      title: trKey('uiEntryLoginConfigTitle'),
                      hint: trKey('uiEntryLoginConfigHint'),
                      action: ApButton.outline(
                        label: trKey('uiAppRetry'),
                        onPressed: _loadConfig,
                      ),
                    ),
                  ] else if (!_configLoading &&
                      !_googleEnabled &&
                      !_appleEnabled) ...[
                    const SizedBox(height: 12),
                    Text(
                      trKey('uiEntryLoginNoGoogle'),
                      textAlign: TextAlign.center,
                      style: quiet,
                    ),
                  ],
                  if (_invite.waiting && _firstTime == LoginFirstTime.open) ...[
                    const SizedBox(height: 12),
                    Text(
                      trKey('uiEntryLoginInviteFirst'),
                      textAlign: TextAlign.center,
                      style: ApType.sub.copyWith(color: sky.text2),
                    ),
                  ],
                  const SizedBox(height: 8),
                  LoginHelp(
                    firstTime: _firstTime,
                    host: Uri.parse(ApiClient.instance.baseUrl).host,
                    // iOS 版沿用 Android 的說法，會讓人以為裝錯版本。
                    edition: PlatformInfo.isIOS
                        ? trKey('mobileLegacyPersonalFinanceIosApp')
                        : trKey('mobileLegacyPersonalFinanceAndroidApp'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _turnstile(BuildContext context) {
    // 欄位兩邊各留 20，太窄時改用直的那一種。
    final compact = MediaQuery.sizeOf(context).width - 40 < 300;
    final brightness = Theme.of(context).brightness;
    return TurnstileWidget(
      key: ValueKey((_turnstileNonce, compact, brightness)),
      siteKey: _siteKey!,
      baseUrl: ApiClient.instance.baseUrl,
      action: 'login',
      compact: compact,
      brightness: brightness,
      onToken: (token) => setState(() {
        _turnstileToken = token;
        _turnstileBlocked = false;
        // 登入失敗後驗證會自動重來，那時不能把失敗的原因收掉。
        if (const [
          LoginTrouble.human,
          LoginTrouble.humanDown,
        ].contains(_problem?.trouble)) {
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

/// 天空下面：帳目放在哪裡，以及條款。
class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
    child: Column(
      children: [
        Text(
          trKey('uiEntryPlace'),
          textAlign: TextAlign.center,
          style: ApType.sub.copyWith(color: context.ap.text2),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            ApButton.text(
              label: trKey('uiShellMorePrivacy'),
              onPressed: () => Navigator.of(context).push(
                ApPageRoute<void>(
                  builder: (_) => const LegalScreen(LegalDocument.privacy),
                ),
              ),
            ),
            ApButton.text(
              label: trKey('uiShellMoreTerms'),
              onPressed: () => Navigator.of(context).push(
                ApPageRoute<void>(
                  builder: (_) => const LegalScreen(LegalDocument.terms),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// 剛打開時從 0 長到原本的高度。第一格和啟動畫面一模一樣，接著標誌往上讓開、
/// 登入方式出現，不會整頁跳一下。
class _Unfold extends StatelessWidget {
  const _Unfold({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : ApTime.chart,
    curve: ApTime.ease,
    builder: (_, open, child) => ClipRect(
      // 長完就不裁，鍵盤焦點的外框才畫得完整。
      clipBehavior: open < 1 ? Clip.hardEdge : Clip.none,
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: open,
        child: Opacity(opacity: open, child: child),
      ),
    ),
    child: child,
  );
}
