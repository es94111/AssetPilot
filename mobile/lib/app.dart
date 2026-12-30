import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'home_preferences.dart';
import 'generated/l10n/app_localizations.dart';
import 'offline/connectivity_service.dart';
import 'offline/offline_draft_service.dart';
import 'offline/offline_draft_store.dart';
import 'platform/deep_link_service.dart';
import 'platform/notification_capture.dart';
import 'platform/push_service.dart';
import 'screens/dashboard_screen.dart';
import 'screens/accounts_screen.dart';
import 'screens/budgets_screen.dart';
import 'screens/ledger_screen.dart';
import 'screens/ledger_title.dart';
import 'screens/login_screen.dart';
import 'screens/more_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/settings/phone_notifications_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/stocks_screen.dart';
import 'screens/transaction_form_screen.dart';
import 'screens/transactions_screen.dart';
import 'l10n.dart';
import 'ledger_clock.dart';
import 'ledger_invites.dart';
import 'ledger_pages.dart';
import 'theme.dart';
import 'ui/feedback.dart';
import 'ui/nav_bar.dart';
import 'ui/nav_editor.dart';
import 'ui/page_transitions.dart';
import 'ui/platform.dart';
import 'ui/preferences.dart';
import 'ui/scaffold.dart';
import 'ui/shell.dart';

/// 全域主題模式（system / light / dark），可在設定頁切換並持久化。
final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.system);

const _kThemeKey = 'themeMode';

Future<void> loadThemeMode() async {
  final p = await SharedPreferences.getInstance();
  switch (p.getString(_kThemeKey)) {
    case 'light':
      themeMode.value = ThemeMode.light;
      break;
    case 'dark':
      themeMode.value = ThemeMode.dark;
      break;
    default:
      themeMode.value = ThemeMode.system;
  }
}

Future<void> setThemeMode(ThemeMode mode) async {
  themeMode.value = mode;
  final p = await SharedPreferences.getInstance();
  await p.setString(_kThemeKey, mode.name);
}

class AssetPilotApp extends StatefulWidget {
  const AssetPilotApp({super.key});

  @override
  State<AssetPilotApp> createState() => _AssetPilotAppState();
}

class _AssetPilotAppState extends State<AssetPilotApp>
    with WidgetsBindingObserver {
  final Listenable _appearance = Listenable.merge([themeMode, gainColor]);
  final _openPages = OpenPages();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    amountsHidden.addListener(_rebuildEverything);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    amountsHidden.removeListener(_rebuildEverything);
    super.dispose();
  }

  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  /// 還沒改版的頁面直接呼叫 `twd()` 等函式，不會知道隱藏金額變了，所以整棵重建。
  void _rebuildEverything() {
    void visit(Element element) {
      element.markNeedsBuild();
      element.visitChildren(visit);
    }

    if (mounted) (context as Element).visitChildren(visit);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _appearance,
      builder: (context, _) => MaterialApp(
        title: 'AssetPilot',
        debugShowCheckedModeBanner: false,
        locale: appLocale,
        supportedLocales: [appLocale],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        themeMode: themeMode.value,
        // 監控畫面切換的效能：為每次導覽建立 Sentry 交易，量測畫面顯示耗時與
        // 卡頓／凍結畫格（slow/frozen frames），用於發現效能下降。
        navigatorObservers: [SentryNavigatorObserver(), _openPages],
        theme: buildAssetPilotTheme(Brightness.light, gain: gainColor.value),
        darkTheme: buildAssetPilotTheme(Brightness.dark, gain: gainColor.value),
        builder: (context, child) {
          // iOS 的「減少動態效果」和 Android 的停用動畫旗標分開。
          // 在 Navigator 上層整合，路由、面板與圖表都能跟著系統切換。
          final media = MediaQuery.of(context);
          final reduce = View.of(context)
              .platformDispatcher
              .accessibilityFeatures
              .reduceMotion;
          final content = AnnotatedRegion<SystemUiOverlayStyle>(
            value: apSystemOverlayStyle(Theme.of(context).brightness),
            child: MediaQuery(
              data: reduce ? media.copyWith(disableAnimations: true) : media,
              child: child!,
            ),
          );
          if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
            return content;
          }
          // 留白輕點交給 App 處理，欄位、按鈕與捲動保留各自的手勢。
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            excludeFromSemantics: true,
            supportedDevices: const {PointerDeviceKind.touch},
            onTap: () {
              final focus = FocusManager.instance.primaryFocus;
              if (focus != null && focus is! FocusScopeNode) {
                focus.unfocus();
              }
            },
            child: content,
          );
        },
        home: RootGate(),
        // 系統或深層連結可能推送 App 未註冊的路由（例如背景啟動時 OS 傳來的
        // route information）。本 App 採純 home 導覽、未設定具名路由，若不提供
        // onUnknownRoute，Flutter 框架在 release 模式（assert 被移除）會對
        // widget.onUnknownRoute 做 null check 而崩潰
        // （ASSETPILOT-APP-2: Null check operator used on a null value）。
        // 這裡統一導回主畫面，安全忽略未知路由。
        onUnknownRoute: (settings) => ApPageRoute(
          builder: (_) => RootGate(),
          settings: RouteSettings(name: '/'),
        ),
      ),
    );
  }
}

/// 啟動閘道：先播放品牌入場動畫，播放完後才切到依登入狀態的 [AuthGate]。
class RootGate extends StatefulWidget {
  const RootGate({super.key});

  @override
  State<RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<RootGate> {
  bool _showSplash = true;

  @override
  Widget build(BuildContext context) => ApFadeAway(
    // 沒登入時，登入頁的第一格就長得和啟動畫面一樣，自己把標誌讓上去。
    fades: _showSplash && ApiClient.instance.isLoggedIn,
    child: _showSplash
        ? SplashScreen(
            onDone: () {
              if (mounted) setState(() => _showSplash = false);
            },
          )
        : const AuthGate(),
  );
}

/// 依登入狀態切換登入頁／主畫面。
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late bool _loggedIn = ApiClient.instance.authState.value;

  @override
  void initState() {
    super.initState();
    ApiClient.instance.authState.addListener(_handleAuthChange);
    // 深層連結監聽必須在「未登入」狀態就開始，否則 Widget 或 Siri 在
    // 登入前喚醒 App 時連結會被丟掉（計畫書 5.4 節的冷啟動接續要求）。
    // 連結會由 DeepLinkService 暫存，等 HomeShell 建立後再取走。
    unawaited(DeepLinkService.instance.start());
  }

  @override
  void dispose() {
    ApiClient.instance.authState.removeListener(_handleAuthChange);
    super.dispose();
  }

  void _handleAuthChange() {
    final loggedIn = ApiClient.instance.authState.value;
    if (mounted) setState(() => _loggedIn = loggedIn);
    if (!loggedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
      });
    }
  }

  @override
  Widget build(BuildContext context) => ApFadeAway(
    // 登入頁淡掉露出首頁。登出相反：帳目馬上收掉，不留在畫面上慢慢淡掉。
    fades: !_loggedIn,
    child: _loggedIn
        ? HomeShell(onLoggedOut: () {})
        : LoginScreen(onLoggedIn: () {}),
  );
}

/// 登入後的主畫面：帳本、深層連結、離線草稿，以及導覽外框 [ApShell]。
class HomeShell extends StatefulWidget {
  final VoidCallback onLoggedOut;
  const HomeShell({super.key, required this.onLoggedOut});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  /// 目前的分頁，[apSectionIds] 其中一個。
  String _section = 'home';
  final _preferenceStore = const HomePreferenceStore();
  String _preferenceUserId = '';
  bool _guideIsAdmin = false;
  MobileNavigationPreference _navigation =
      MobileNavigationPreference.defaults();

  /// 帳本切換時遞增，讓 IndexedStack 內的分頁全部重建（不保留舊帳本快取）。
  int _homeEpoch = 0;

  /// 上一次的待送草稿數，以及是誰的哪一本帳。
  Timer? _dayTimer;
  final Map<String, GlobalKey<NavigatorState>> _sectionNavigators = {
    for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
  };
  final DeepLinkService _deepLinks = DeepLinkService.instance;
  final _invites = LedgerInvites.instance;
  StreamSubscription<Uri>? _linkSubscription;
  Timer? _notificationRetryTimer;

  /// 連結一個一個處理，後按的一定在後面。
  Future<void> _linkQueue = Future.value();

  /// 每個連結打開的記帳或邀請畫面。
  final Map<Uri, Route<Object?>> _forms = {};

  /// 通知打開的頁面。
  Route<Object?>? _noticeRoute;

  /// 正在因為通知換回個人帳本。
  bool _switchingForNotice = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ApiClient.instance.activeLedgerReadOnlyChanges.addListener(
      _updateLedgerPermissions,
    );
    ApiClient.instance.activeLedgerChanges.addListener(_onLedgerSwitched);
    _invites.entered.addListener(_onLedgerEntered);
    ConnectivityService.instance.isOnline.addListener(_onConnectivity);
    unawaited(_restoreActiveLedger());
    unawaited(LedgerClock.restore());
    _watchNextDay();
    ConnectivityService.instance.isOnline.addListener(
      _scheduleNotificationRetry,
    );
    NotificationCapturePlatform.snapshot.addListener(
      _scheduleNotificationRetry,
    );
    unawaited(NotificationCapturePlatform.initialize());
    _linkSubscription = _deepLinks.links.listen(_queueLink);
    // 離線草稿需要知道目前連線狀態，以及草稿所屬的使用者／帳本。
    unawaited(ConnectivityService.instance.start());
    unawaited(_bindOfflineDrafts());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_handleInitialLink());
    });
  }

  Future<void> _restoreNavigationPreference(
    String userId, {
    bool isAdmin = false,
  }) async {
    final navigation = await _preferenceStore.loadNavigation(userId: userId);
    if (mounted) {
      setState(() {
        _preferenceUserId = userId;
        _guideIsAdmin = isAdmin;
        _navigation = navigation;
      });
    }
  }

  Future<void> _editNavigationPreference() async {
    if (_preferenceUserId.trim().isEmpty) return;
    final navigation = await apEditNavigation(context, _navigation);
    if (navigation == null) return;
    await _preferenceStore.saveNavigation(
      navigation,
      userId: _preferenceUserId,
    );
    // 留在原本的分頁（通常是「更多」），只換底部的格子。
    if (mounted) setState(() => _navigation = navigation);
  }

  Widget _destinationPage(String id) => switch (id) {
    'home' => DashboardScreen(
      key: ValueKey('dashboard-$_homeEpoch'),
      preferenceUserId: _preferenceUserId,
      onLedgerChanged: _canSwitchLedger,
    ),
    'transactions' => TransactionsScreen(
      key: ValueKey('transactions-$_homeEpoch'),
      onLedgerChanged: _canSwitchLedger,
    ),
    'stocks' => StocksScreen(key: ValueKey('stocks-$_homeEpoch')),
    'budget' => BudgetsScreen(key: ValueKey('budget-$_homeEpoch')),
    'accounts' => AccountsScreen(key: ValueKey('accounts-$_homeEpoch')),
    'reports' => ReportsScreen(key: ValueKey('reports-$_homeEpoch')),
    _ => MoreScreen(
      key: ValueKey('more-$_homeEpoch'),
      onLoggedOut: widget.onLoggedOut,
      onLedgerChanged: _canSwitchLedger,
      pinnedDestinationIds: ApShell.visibleIds(
        context,
        _navigation.destinationIds,
      ),
      onEditNavigation: _editNavigationPreference,
      onNavigate: _openDestinationFromMore,
      guideUserId: _preferenceUserId,
      guideIsAdmin: _guideIsAdmin,
    ),
  };

  void _openDestinationFromMore(String id) {
    final visible = ApShell.visibleIds(context, _navigation.destinationIds);
    if (visible.contains(id)) return setState(() => _section = id);
    _sectionNavigators['more']!.currentState?.push<void>(
      ApPageRoute(builder: (_) => _destinationPage(id)),
    );
  }

  Future<void> _restoreActiveLedger() async {
    final api = ApiClient.instance;
    // 個人帳本也要讀：有第二本帳的人，每個分頁左上都寫著現在是哪一本。
    final savedId = api.activeLedgerId;
    try {
      final ledgers = await api.ledgers();
      if (!mounted) return;
      await api.resetMissingActiveLedger(savedId, ledgers);
    } catch (_) {
      // 離線無法確認權限時，保留目前帳本選取。
    }
  }

  /// 把離線草稿服務綁定到目前使用者與帳本，避免跨帳號／跨帳本混用草稿。
  Future<void> _bindOfflineDrafts() async {
    try {
      final me = await ApiClient.instance.me();
      if (!mounted || !ApiClient.instance.isLoggedIn) return;
      final userId = '${me['id'] ?? ''}';
      if (userId.isNotEmpty) {
        await _restoreNavigationPreference(
          userId,
          isAdmin: me['isAdmin'] == true,
        );
      }
      unawaited(PushService.instance.sync(userId));
      await OfflineDraftService.instance.bind(
        userId: userId,
        ledgerId: ApiClient.instance.activeLedgerId,
      );
      if (mounted && ApiClient.instance.isLoggedIn) {
        await NotificationCapturePlatform.bindOwner(userId);
      }
    } catch (_) {
      if (ApiClient.instance.isLoggedIn) {
        final rememberedUserId = await OfflineDraftStore.readRememberedUserId();
        if (rememberedUserId != null) {
          await _restoreNavigationPreference(rememberedUserId);
        }
        await OfflineDraftService.instance.restoreRememberedBinding(
          ledgerId: ApiClient.instance.activeLedgerId,
        );
      } else {
        await OfflineDraftStore.clearRememberedUserId();
      }
    } finally {
      if (mounted && ApiClient.instance.isLoggedIn) {
        unawaited(NotificationCapturePlatform.retry());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _scheduleNotificationRetry();
    if (state == AppLifecycleState.resumed) {
      unawaited(ApTransparency.refresh());
      unawaited(_invites.refresh());
      _watchNextDay(); // 放到隔天才回來，首頁與清單會跟著換
    }
    if (state == AppLifecycleState.paused) _invites.dropSeenJoins();
    if (state == AppLifecycleState.resumed && ApiClient.instance.isLoggedIn) {
      unawaited(NotificationCapturePlatform.retry());
    }
  }

  void _onConnectivity() {
    if (ConnectivityService.instance.online) {
      unawaited(_invites.refresh(force: true));
    }
  }

  void _scheduleNotificationRetry() {
    _notificationRetryTimer?.cancel();
    final nextRetry = NotificationCapturePlatform.snapshot.value.nextRetryAt;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (nextRetry == null ||
        !ApiClient.instance.isLoggedIn ||
        !ConnectivityService.instance.online ||
        lifecycle != AppLifecycleState.resumed) {
      return;
    }
    final remaining = nextRetry.difference(DateTime.now());
    const minimumDelay = Duration(seconds: 1);
    _notificationRetryTimer = Timer(
      remaining < minimumDelay ? minimumDelay : remaining,
      () {
        if (mounted &&
            ApiClient.instance.isLoggedIn &&
            ConnectivityService.instance.online &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          unawaited(NotificationCapturePlatform.retry());
        }
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dayTimer?.cancel();
    ApiClient.instance.activeLedgerChanges.removeListener(_onLedgerSwitched);
    _invites.entered.removeListener(_onLedgerEntered);
    ConnectivityService.instance.isOnline.removeListener(_onConnectivity);
    ApiClient.instance.activeLedgerReadOnlyChanges.removeListener(
      _updateLedgerPermissions,
    );
    ConnectivityService.instance.isOnline.removeListener(
      _scheduleNotificationRetry,
    );
    NotificationCapturePlatform.snapshot.removeListener(
      _scheduleNotificationRetry,
    );
    _notificationRetryTimer?.cancel();
    _linkSubscription?.cancel();
    super.dispose();
  }

  Future<void> _handleInitialLink() async {
    try {
      // 冷啟動時系統可能帶來一個連結（App 尚未執行就被喚醒）。
      // 若它是在登入前抵達的，會由 [DeepLinkService] 暫存，
      // 這裡取回來處理。
      final uri = await _deepLinks.initialLink() ?? _deepLinks.takePending();
      if (uri != null) _queueLink(uri);
    } catch (_) {}
  }

  void _queueLink(Uri uri) {
    // 這個連結已被接手，不要留在 DeepLinkService 的待處理佇列，
    // 否則登出再登入時會被重複開啟。
    _deepLinks.consume(uri);
    _linkQueue = _linkQueue
        .then((_) => _handleIncomingLink(uri))
        .catchError((_) {});
  }

  /// 只等到頁面打開，不等它關掉，所以頁面開著時還是可以打開下一個連結。
  Future<void> _handleIncomingLink(Uri uri) async {
    if (!mounted) return;
    if (uri.host == 'notification') return _openNotification(uri);
    // 同一個連結的畫面還開著，裡面可能已經填了東西，回到那一張，不另外開空白的。
    // 邀請按過「晚點再說」就不在那一頁上了，再點一次連結要重新打開。
    final invite = _isLedgerInviteLink(uri);
    if (_forms[uri] case final form?
        when form.isActive && (!invite || _deepLinks.isInviteOpen(uri))) {
      return OpenPages.of(context)?.reveal(form);
    }
    if (invite) {
      _deepLinks.inviteOpened(uri);
      final closed = _pushForm<void>(
        uri,
        KeepOpen(
          child: LedgerScreen(
            invitationToken: uri.queryParameters['token'],
            invited: uri.path == '/invites',
            onInvitationClosed: () => _deepLinks.inviteClosed(uri),
          ),
        ),
      );
      unawaited(
        closed.then((_) {
          // 登入過期或換帳號時這一頁也會關掉，那時邀請要留到下次登入。
          if (!mounted || !ApiClient.instance.isLoggedIn) return;
          _deepLinks.inviteClosed(uri);
        }),
      );
      return;
    }
    if (!_isNewTransactionLink(uri)) return;

    // 唯讀帳本不得經由捷徑／Widget 交接開啟記帳表單（計畫書 4.1／5.4）。
    // 冷啟動後唯讀旗標尚未載入，連線時先向伺服器重新確認一次角色；
    // 離線時沿用已知旗標，且逾時即放行，避免拖慢離線草稿流程。
    final readOnly = ConnectivityService.instance.online
        ? await ApiClient.instance.refreshLedgerRole().timeout(
            const Duration(seconds: 4),
            onTimeout: () => ApiClient.instance.activeLedgerReadOnly,
          )
        : ApiClient.instance.activeLedgerReadOnly;
    if (!mounted) return;
    if (readOnly) {
      apToast(context, trKey('ledgerReadOnlyNotice'), kind: ApToastKind.plain);
      return;
    }
    final closed = _pushForm<bool>(
      uri,
      TransactionFormScreen(
        initialType: _linkTransactionType(uri),
        initialCategoryShortcut: uri.queryParameters['category'],
        initialAmount: uri.queryParameters['amount'],
        initialAccount: uri.queryParameters['account'],
        initialCategory: uri.queryParameters['category'],
      ),
    );
    unawaited(
      closed.then((changed) {
        if (changed != true || !mounted) return;
        _backToSectionRoot('home');
        setState(() => _section = 'home');
      }),
    );
  }

  /// 打開連結的畫面，回傳它關掉時的結果。
  Future<T?> _pushForm<T>(Uri uri, Widget page) {
    final route = ApPageRoute<T>(fullscreenDialog: true, builder: (_) => page);
    _forms
      ..removeWhere((_, form) => !form.isActive)
      ..[uri] = route;
    return Navigator.of(context).push<T>(route);
  }

  /// 點了手機通知。頁面疊在現在的畫面上，正在填的記帳不會不見。
  /// 最上面已經是上一則通知打開的頁面時換掉它：不會越疊越多，資料也是新的。
  Future<void> _openNotification(Uri uri) async {
    final target = uri.pathSegments.firstOrNull;
    // 首頁不用換：打開 App 就好。不認得的也一樣。
    if (target == 'home' || !PushService.targets.contains(target)) return;
    // 通知設定和共用帳本的消息，和現在用哪本帳無關。
    if (!const {'ledgers', 'notifications'}.contains(target) &&
        !await _usePersonalLedger()) {
      return;
    }
    if (!mounted) return;
    final page = switch (target) {
      'dividends' => const StocksScreen(tab: StocksTab.dividends),
      // 列的是每一本帳，加入其中一本時不會跟著舊帳本的頁面關掉。
      'ledgers' => const KeepOpen(
        child: LedgerScreen(onLedgerChanged: _canSwitchLedger),
      ),
      'notifications' => const PhoneNotificationsScreen(),
      _ => _destinationPage(target!),
    };
    final replace = _noticeRoute?.isCurrent ?? false;
    final route = ApPageRoute<void>(builder: (_) => page);
    _noticeRoute = route;
    final navigator = Navigator.of(context);
    unawaited(
      replace
          ? navigator.pushReplacement<void, void>(route)
          : navigator.push<void>(route),
    );
  }

  /// 其他通知說的都是個人帳本的事，在看別本帳時先換回來並說一聲。
  /// 沒換成就不打開，免得看到另一本帳的數字。
  Future<bool> _usePersonalLedger() async {
    final api = ApiClient.instance;
    if (api.isPersonalLedger) return true;
    final name = {'name': trKey('ledgerPersonal')};
    final login = api.loginCount, signedIn = api.isLoggedIn;
    try {
      _switchingForNotice = true;
      await api.setActiveLedgerId('');
    } catch (_) {
      if (mounted) {
        apToast(
          context,
          trKey('uiAppPushLedgerStuck', name),
          kind: ApToastKind.error,
        );
      }
      return false;
    } finally {
      _switchingForNotice = false;
    }
    if (!mounted || login != api.loginCount || signedIn != api.isLoggedIn) {
      return false; // 換到一半登出了
    }
    apToast(context, trKey('uiAppSettingsNowUsing', name));
    return true;
  }

  /// 深層連結帶入的收支類型。Siri 捷徑會帶 `type=expense|income`；
  /// 未帶或帶入無法辨識的值時回到預設的支出。
  String _linkTransactionType(Uri uri) {
    final type = uri.queryParameters['type'];
    if (type == 'income' || type == 'expense') return type!;
    return 'expense';
  }

  bool _isNewTransactionLink(Uri uri) =>
      uri.scheme == 'assetpilot' &&
      uri.host == 'transaction' &&
      uri.path == '/new';

  /// 共享帳本的邀請。`/invite?token=…` 是信裡的那一份，`/invites` 是擁有者自己傳的，
  /// 沒有權杖。https 網址進來時就換成這兩種寫法了，見 `platform/invite_link.dart`。
  bool _isLedgerInviteLink(Uri uri) =>
      uri.scheme == 'assetpilot' &&
      uri.host == 'ledger' &&
      switch (uri.path) {
        '/invite' => (uri.queryParameters['token'] ?? '').isNotEmpty,
        '/invites' => true,
        _ => false,
      };

  void _backToSectionRoot(String section) {
    _sectionNavigators[section]?.currentState?.popUntil(
      (route) => route.isFirst,
    );
  }

  /// 帳本不管在哪一頁換的，都從這裡更新，不必靠每個入口自己通知。
  /// 正在看的那一頁留著（換帳本的畫面就在上面），其他分頁回到最上層。
  void _onLedgerSwitched() {
    if (_invites.entering) return; // 接著由 _onLedgerEntered 處理
    _invites.closeWelcome();
    if (!_switchingForNotice) return _reloadAll(keepDestination: _section);
    if (!mounted) return;
    _closeOldPages();
    _reload();
  }

  /// 加入了一本帳：回到它的首頁，那裡才看得到帳。填到一半的表單留著，蓋在首頁上面。
  void _onLedgerEntered() {
    if (!mounted) return;
    _closeOldPages();
    _section = 'home';
    _reload();
  }

  /// 點通知或加入帳本時，可能正開著任何一頁。舊帳本的都關掉，不然按刪除或再記一筆，
  /// 會改到另一本。填到一半的留著，存的時候還是記到原本那本。
  void _closeOldPages() {
    final panel = OpenPages.of(context)?.closeOld() ?? false;
    for (final MapEntry(key: id, value: section)
        in _sectionNavigators.entries) {
      if (panel && id == _section) continue;
      section.currentState?.popUntil(
        (route) => route.isFirst || keepsOpen(route),
      );
    }
  }

  /// 有給它，畫面才會出現換帳本的入口。更新由 [_onLedgerSwitched] 負責。
  static void _canSwitchLedger() {}

  /// 清除舊帳本的子頁與快取，並把離線草稿服務繫結到新帳本。
  void _reloadAll({String? keepDestination}) {
    if (!mounted) return;
    for (final section in _sectionNavigators.keys) {
      if (section != keepDestination) _backToSectionRoot(section);
    }
    _reload();
  }

  void _reload() {
    setState(() => _homeEpoch += 1);
    unawaited(LedgerClock.restore());
    unawaited(
      OfflineDraftService.instance.bindLedger(
        ApiClient.instance.activeLedgerId,
      ),
    );
  }

  void _updateLedgerPermissions() {
    if (mounted) setState(() {});
  }

  /// 導覽上的＋。[type] 是長按選的類型，短按是 null。
  Future<void> _addTransaction(ApAddType? type) async {
    if (ApiClient.instance.activeLedgerReadOnly) {
      apToast(context, trKey('uiAppAddReadOnly'), kind: ApToastKind.plain);
      return;
    }
    await Navigator.of(context).push<bool>(
      ApPageRoute(
        fullscreenDialog: true,
        builder: (_) => TransactionFormScreen(
          initialType: (type ?? ApAddType.expense).name,
        ),
      ),
    );
  }

  /// 更新帳本的今天，並在下一次換日時再來。時差可能中途才學到，最多隔一小時。
  void _watchNextDay() {
    LedgerClock.tick();
    _dayTimer?.cancel();
    final wait = LedgerClock.untilTomorrow;
    const longest = Duration(hours: 1);
    _dayTimer = Timer(wait < longest ? wait : longest, _watchNextDay);
  }

  @override
  Widget build(BuildContext context) {
    return ApRootTitle(
      wrap: (title) => LedgerTitle(child: title),
      child: ApShell(
        selected: _section,
        epoch: _homeEpoch,
        pinned: _navigation.destinationIds,
        navigators: _sectionNavigators,
        pageBuilder: _destinationPage,
        onSelected: (id) {
          setState(() => _section = id);
          if (id != 'home') {
            _invites
              ..closeWelcome()
              ..dropSeenJoins();
          }
          unawaited(_invites.refresh());
        },
        onAdd: _addTransaction,
      ),
    );
  }
}
