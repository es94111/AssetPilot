import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../apple_auth.dart';
import '../brand.dart';
import '../google_auth.dart';
import '../passkey_auth.dart';
import '../platform/platform_info.dart';
import '../theme.dart';
import '../widgets.dart';
import '../widgets/turnstile_widget.dart';
import '../l10n.dart';

class LoginScreen extends StatefulWidget {
  /// 登入成功後呼叫，由 AuthGate 切換到主畫面。
  final VoidCallback onLoggedIn;
  const LoginScreen({super.key, required this.onLoggedIn});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  String? _error;

  // 後端設定（來自 /api/config）
  bool _configLoading = true;
  bool _turnstileEnabled = false;
  String? _siteKey;
  bool _googleEnabled = false;
  String? _googleClientId;
  bool _googleLoading = false;
  bool _passkeyLoading = false;
  bool _appleEnabled = false;
  String? _appleClientId;
  bool _appleLoading = false;

  // Turnstile 狀態
  String? _turnstileToken;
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
        _turnstileToken = null;
        _turnstileNonce++;
      });
    } catch (_) {
      // 取不到設定（舊後端或網路問題）→ 當作無 Turnstile、不顯示提供者按鈕。
      if (!mounted) return;
      setState(() {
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
    _turnstileNonce++;
  });

  bool _requireTurnstile() {
    if (!_turnstileEnabled || _turnstileToken != null) return true;
    setState(
      () => _error = trKey('mobileLegacyCompleteTheVerificationBelowFirst'),
    );
    return false;
  }

  Future<void> _googleSignIn() async {
    if (_googleClientId == null) return;
    if (!_requireTurnstile()) return;
    final turnstileToken = _turnstileToken;
    setState(() {
      _googleLoading = true;
      _error = null;
    });
    try {
      await GoogleAuth.signIn(
        clientId: _googleClientId!,
        baseUrl: ApiClient.instance.baseUrl,
        turnstileToken: turnstileToken,
      );
      if (mounted) widget.onLoggedIn();
    } on ApiException catch (e) {
      if (!mounted) return; // await 期間畫面可能已被 dispose，避免 setState 崩潰
      setState(() => _error = e.message);
      if (_turnstileEnabled) _resetTurnstile();
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = trKey('mobileDynamicProviderLoginFailed', {
          'provider': 'Google',
          'error': e,
        }),
      );
      if (_turnstileEnabled) _resetTurnstile();
    } finally {
      if (mounted) setState(() => _googleLoading = false);
    }
  }

  Future<void> _passkeySignIn() async {
    if (!_requireTurnstile()) return;
    final turnstileToken = _turnstileToken;
    setState(() {
      _passkeyLoading = true;
      _error = null;
    });
    try {
      await PasskeyAuth.signIn(
        baseUrl: ApiClient.instance.baseUrl,
        turnstileToken: turnstileToken,
      );
      if (mounted) widget.onLoggedIn();
    } on ApiException catch (e) {
      if (!mounted) return; // await 期間畫面可能已被 dispose，避免 setState 崩潰
      setState(() => _error = e.message);
      if (_turnstileEnabled) _resetTurnstile();
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = trKey('mobileDynamicProviderLoginFailed', {
          'provider': 'Passkey',
          'error': e,
        }),
      );
      if (_turnstileEnabled) _resetTurnstile();
    } finally {
      if (mounted) setState(() => _passkeyLoading = false);
    }
  }

  Future<void> _appleSignIn() async {
    if (_appleClientId == null) return;
    if (!_requireTurnstile()) return;
    final turnstileToken = _turnstileToken;
    setState(() {
      _appleLoading = true;
      _error = null;
    });
    try {
      await AppleAuth.signIn(
        clientId: _appleClientId!,
        baseUrl: ApiClient.instance.baseUrl,
        turnstileToken: turnstileToken,
      );
      if (mounted) widget.onLoggedIn();
    } on ApiException catch (e) {
      if (!mounted) return; // await 期間畫面可能已被 dispose，避免 setState 崩潰
      // 使用者主動取消時不顯示紅色錯誤框。
      if (!AppleAuth.isUserCancelled(e)) {
        setState(() => _error = e.message);
      }
      if (_turnstileEnabled) _resetTurnstile();
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = trKey('mobileDynamicProviderLoginFailed', {
          'provider': 'Apple',
          'error': e,
        }),
      );
      if (_turnstileEnabled) _resetTurnstile();
    } finally {
      if (mounted) setState(() => _appleLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final providerButton = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(vertical: 14),
      foregroundColor: scheme.onSurface,
    );
    return Scaffold(
      body: BrandBackdrop(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(ApSpace.lg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: LedgerCard(
                  borderRadius: ApRadius.rXl,
                  padding: const EdgeInsets.symmetric(
                    horizontal: ApSpace.lg,
                    vertical: ApSpace.xxl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: AssetPilotMark()),
                      const SizedBox(height: ApSpace.lg),
                      Text(
                        'AssetPilot',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: ApSpace.xs),
                      Text(
                        // 副標要對應實際的平台：iOS 版顯示「iOS 客戶端」，
                        // 直接沿用 Android 字串會讓 iOS 使用者誤以為裝錯版本。
                        PlatformInfo.isIOS
                            ? trKey('mobileLegacyPersonalFinanceIosApp')
                            : trKey('mobileLegacyPersonalFinanceAndroidApp'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: ApSpace.xl),
                      if (_turnstileEnabled && _siteKey != null) ...[
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final compact = constraints.maxWidth < 300;
                            return TurnstileWidget(
                              key: ValueKey((
                                _turnstileNonce,
                                compact,
                                scheme.brightness,
                              )),
                              siteKey: _siteKey!,
                              baseUrl: ApiClient.instance.baseUrl,
                              action: 'login',
                              compact: compact,
                              brightness: scheme.brightness,
                              onToken: (t) => setState(() {
                                _turnstileToken = t;
                                _error = null;
                              }),
                              onError: (_) =>
                                  setState(() => _turnstileToken = null),
                            );
                          },
                        ),
                        const SizedBox(height: ApSpace.lg),
                      ],
                      if (_error != null) ...[
                        Container(
                          padding: const EdgeInsets.all(ApSpace.md),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.errorContainer,
                            borderRadius: ApRadius.rMd,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline,
                                color: theme.colorScheme.onErrorContainer,
                                size: 20,
                              ),
                              const SizedBox(width: ApSpace.sm),
                              Expanded(
                                child: Text(
                                  _error!,
                                  style: TextStyle(
                                    color: theme.colorScheme.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: ApSpace.lg),
                      ],
                      // Apple 規範要求使用 Sign in with Apple 時，該按鈕在畫面上的
                      // 優先順序不得低於其他第三方登入按鈕，因此放在最上方。
                      if (_appleEnabled) ...[
                        OutlinedButton.icon(
                          onPressed: _appleLoading ? null : _appleSignIn,
                          style: providerButton,
                          icon: _appleLoading
                              ? const SizedBox(
                                  height: 18,
                                  width: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.apple_rounded),
                          label: Text(trKey('authAppleButton')),
                        ),
                        const SizedBox(height: ApSpace.md),
                      ],
                      FilledButton.icon(
                        onPressed: _passkeyLoading ? null : _passkeySignIn,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        icon: _passkeyLoading
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const ApIcon(ApIconName.shield, size: 20),
                        label: Text(trKey('authPasskeyButton')),
                      ),
                      if (_googleEnabled) ...[
                        const SizedBox(height: ApSpace.md),
                        OutlinedButton.icon(
                          onPressed: _googleLoading ? null : _googleSignIn,
                          style: providerButton,
                          icon: _googleLoading
                              ? const SizedBox(
                                  height: 18,
                                  width: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const ApIcon(ApIconName.google, size: 18),
                          label: Text(trKey('authGoogleButton')),
                        ),
                      ],
                      if (_configLoading)
                        const Padding(
                          padding: EdgeInsets.only(top: ApSpace.md),
                          child: Center(
                            child: SizedBox(
                              height: 16,
                              width: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
