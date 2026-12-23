import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('zh'),
    Locale.fromSubtags(
      languageCode: 'zh',
      countryCode: 'TW',
      scriptCode: 'Hant',
    ),
  ];

  /// Web path: notificationCapture.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手機通知自動記帳'**
  String get notificationCaptureTitle;

  /// Web path: notificationCapture.enable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接收消費通知'**
  String get notificationCaptureEnable;

  /// Web path: notificationCapture.enableHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'由捷徑接收所選 App 的通知，在這支 iPhone 建立待確認草稿。'**
  String get notificationCaptureEnableHint;

  /// Web path: notificationCapture.unavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員尚未開放辨識服務。'**
  String get notificationCaptureUnavailable;

  /// Web path: notificationCapture.service
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'辨識服務'**
  String get notificationCaptureService;

  /// Web path: notificationCapture.consentTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'允許分享消費通知？'**
  String get notificationCaptureConsentTitle;

  /// Web path: notificationCapture.consentBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你選取的 App 送出消費通知時，AssetPilot 會篩選並遮蔽卡號、帳號等資料，再將來源、標題、副標題、內文、時間與帳號設定的時區送到 {service} 的 {model} 模型辨識。辨識內容依該服務的資料政策處理。草稿存在這支 iPhone，你可以隨時在這裡關閉。'**
  String notificationCaptureConsentBody(String service, String model);

  /// Web path: notificationCapture.agree
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同意並啟用'**
  String get notificationCaptureAgree;

  /// Web path: notificationCapture.recent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近一次接收'**
  String get notificationCaptureRecent;

  /// Web path: notificationCapture.noRecent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒收到通知。'**
  String get notificationCaptureNoRecent;

  /// Web path: notificationCapture.setup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定 iPhone 捷徑'**
  String get notificationCaptureSetup;

  /// Web path: notificationCapture.stepTrigger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'1. 在捷徑新增「收到通知」自動化，選取要接收的銀行或支付 App。需要多組自動化時，可複製捷徑再更換來源。'**
  String get notificationCaptureStepTrigger;

  /// Web path: notificationCapture.stepAction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'2. 加入 AssetPilot 的「從通知建立記帳草稿」動作。'**
  String get notificationCaptureStepAction;

  /// Web path: notificationCapture.stepInput
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'3. 從通知輸入選擇變數，將 App 名稱、標題、副標題、內文和可取得的日期帶入對應欄位。'**
  String get notificationCaptureStepInput;

  /// Web path: notificationCapture.stepRun
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'4. 開啟自動執行與「允許在鎖定時執行」。收到第一則真實消費通知後，回來查看最近一次接收狀態。'**
  String get notificationCaptureStepRun;

  /// Web path: notificationCapture.openShortcuts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開啟捷徑'**
  String get notificationCaptureOpenShortcuts;

  /// Web path: notificationCapture.shortcutsError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法開啟捷徑。請確認 iPhone 已安裝捷徑 App。'**
  String get notificationCaptureShortcutsError;

  /// Web path: notificationCapture.banks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'銀行'**
  String get notificationCaptureBanks;

  /// Web path: notificationCapture.payments
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'行動支付'**
  String get notificationCapturePayments;

  /// Web path: notificationCapture.noIosSource
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'iPhone 無直接付款通知來源。發卡銀行的通知仍可透過銀行 App 接收。'**
  String get notificationCaptureNoIosSource;

  /// Web path: notificationCapture.verified
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已通過實機驗證'**
  String get notificationCaptureVerified;

  /// Web path: notificationCapture.unverified
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等待實機驗證'**
  String get notificationCaptureUnverified;

  /// Web path: notificationCapture.drafts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'通知草稿'**
  String get notificationCaptureDrafts;

  /// Web path: notificationCapture.emptyDrafts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有通知草稿。成功辨識的消費通知會出現在這裡。'**
  String get notificationCaptureEmptyDrafts;

  /// Web path: notificationCapture.draftReady
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'待確認'**
  String get notificationCaptureDraftReady;

  /// Web path: notificationCapture.queued
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等待辨識'**
  String get notificationCaptureQueued;

  /// Web path: notificationCapture.review
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需補資料'**
  String get notificationCaptureReview;

  /// Web path: notificationCapture.ignored
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已略過這則通知。'**
  String get notificationCaptureIgnored;

  /// Web path: notificationCapture.unknownSource
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'來源未對應。請檢查捷徑傳入的 App 名稱。'**
  String get notificationCaptureUnknownSource;

  /// Web path: notificationCapture.emptyInput
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這則通知沒有可用的內文。請檢查捷徑的變數設定與通知預覽。'**
  String get notificationCaptureEmptyInput;

  /// Web path: notificationCapture.duplicate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已接收過這則通知。'**
  String get notificationCaptureDuplicate;

  /// Web path: notificationCapture.full
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'草稿空間已滿。請先處理幾筆草稿。'**
  String get notificationCaptureFull;

  /// Web path: notificationCapture.expired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等待辨識的通知已逾期，可以手動補上草稿資料。'**
  String get notificationCaptureExpired;

  /// Web path: notificationCapture.retry
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已暫存。下次開啟 App 或執行捷徑時會再嘗試辨識。'**
  String get notificationCaptureRetry;

  /// Web path: notificationCapture.consentChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'辨識服務已變更。請重新查看並同意後啟用。'**
  String get notificationCaptureConsentChanged;

  /// Web path: notificationCapture.sessionExpired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請在 AssetPilot 重新啟用通知接收。'**
  String get notificationCaptureSessionExpired;

  /// Web path: notificationCapture.compare
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可能是同一筆消費，請與其他來源的草稿比對。'**
  String get notificationCaptureCompare;

  /// Web path: notificationCapture.discard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'捨棄通知草稿'**
  String get notificationCaptureDiscard;

  /// Web path: notificationCapture.discardHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆草稿會從這支 iPhone 移除。'**
  String get notificationCaptureDiscardHint;

  /// Web path: notificationCapture.personalLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請在個人帳本確認通知草稿。'**
  String get notificationCapturePersonalLedger;

  /// Web path: notificationCapture.pickLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇個人帳本'**
  String get notificationCapturePickLedger;

  /// Web path: notificationCapture.storageError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這支 iPhone 暫時無法更新通知草稿。請稍後重試。'**
  String get notificationCaptureStorageError;

  /// Web path: notificationCapture.chooseDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇交易日期'**
  String get notificationCaptureChooseDate;

  /// Web path: notificationCapture.reviewTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認通知草稿'**
  String get notificationCaptureReviewTitle;

  /// Web path: notificationCapture.saveDraft
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存草稿修改'**
  String get notificationCaptureSaveDraft;

  /// Web path: notificationCapture.confirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認入帳'**
  String get notificationCaptureConfirm;

  /// Web path: notificationCapture.confirmLater
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'草稿已保留。連線恢復後可再次確認入帳。'**
  String get notificationCaptureConfirmLater;

  /// Web path: notificationCapture.postedCleanup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易已入帳。草稿移除失敗，可以回到清單後捨棄。'**
  String get notificationCapturePostedCleanup;

  /// Web path: common.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存'**
  String get commonSave;

  /// Web path: common.cancel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'取消'**
  String get commonCancel;

  /// Web path: common.delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除'**
  String get commonDelete;

  /// Web path: common.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯'**
  String get commonEdit;

  /// Web path: common.confirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認'**
  String get commonConfirm;

  /// Web path: common.close
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關閉'**
  String get commonClose;

  /// Web path: common.loading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入中…'**
  String get commonLoading;

  /// Web path: common.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增'**
  String get commonAdd;

  /// Web path: common.back
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'返回'**
  String get commonBack;

  /// Web path: common.search
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋'**
  String get commonSearch;

  /// Web path: common.language
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'語言'**
  String get commonLanguage;

  /// Web path: common.clear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除'**
  String get commonClear;

  /// Web path: common.saving
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存中...'**
  String get commonSaving;

  /// Web path: common.confirmDelete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認刪除'**
  String get commonConfirmDelete;

  /// Web path: common.previousPage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上一頁'**
  String get commonPreviousPage;

  /// Web path: common.nextPage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下一頁'**
  String get commonNextPage;

  /// Web path: common.totalRecords
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共 {count} 筆'**
  String commonTotalRecords(Object count);

  /// Web path: common.perPage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每頁'**
  String get commonPerPage;

  /// Web path: common.recordsUnit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆'**
  String commonRecordsUnit(Object count);

  /// Web path: common.noData
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無資料'**
  String get commonNoData;

  /// Web path: nav.sections.finance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'財務管理'**
  String get navSectionsFinance;

  /// Web path: nav.sections.stocks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票投資'**
  String get navSectionsStocks;

  /// Web path: nav.sections.system
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'系統設定'**
  String get navSectionsSystem;

  /// Web path: nav.dashboard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儀表板'**
  String get navDashboard;

  /// Web path: nav.transactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易記錄'**
  String get navTransactions;

  /// Web path: nav.reports
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'統計報表'**
  String get navReports;

  /// Web path: nav.budget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算管理'**
  String get navBudget;

  /// Web path: nav.infoBoard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資訊版'**
  String get navInfoBoard;

  /// Web path: nav.accounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶管理'**
  String get navAccounts;

  /// Web path: nav.categories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類管理'**
  String get navCategories;

  /// Web path: nav.recurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定收支'**
  String get navRecurring;

  /// Web path: nav.stocksPortfolio
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'持股總覽'**
  String get navStocksPortfolio;

  /// Web path: nav.stocksTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票交易紀錄'**
  String get navStocksTransactions;

  /// Web path: nav.stocksDividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利紀錄'**
  String get navStocksDividends;

  /// Web path: nav.stocksRealized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'實現損益'**
  String get navStocksRealized;

  /// Web path: nav.stocksSettings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票設定'**
  String get navStocksSettings;

  /// Web path: nav.exportImport
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料匯出匯入'**
  String get navExportImport;

  /// Web path: nav.account
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號設定'**
  String get navAccount;

  /// Web path: nav.apiCredits
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 授權'**
  String get navApiCredits;

  /// Web path: nav.admin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員'**
  String get navAdmin;

  /// Web path: nav.titleStocks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'持股總覽'**
  String get navTitleStocks;

  /// Web path: nav.titleStockTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票交易紀錄'**
  String get navTitleStockTransactions;

  /// Web path: nav.titleStockDividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票股利紀錄'**
  String get navTitleStockDividends;

  /// Web path: nav.titleStockRealized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票實現損益'**
  String get navTitleStockRealized;

  /// Web path: nav.titleStockSettings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票交易設定'**
  String get navTitleStockSettings;

  /// Web path: nav.titleApiCredits
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 使用與授權'**
  String get navTitleApiCredits;

  /// Web path: shell.fallbackUser
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用者'**
  String get shellFallbackUser;

  /// Web path: shell.logout
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登出'**
  String get shellLogout;

  /// Web path: shell.versionInfo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'版本資訊'**
  String get shellVersionInfo;

  /// Web path: shell.openMenu
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開啟選單'**
  String get shellOpenMenu;

  /// Web path: shell.skipToContent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'跳至主要內容'**
  String get shellSkipToContent;

  /// Web path: shell.theme.light
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'亮色'**
  String get shellThemeLight;

  /// Web path: shell.theme.system
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'系統'**
  String get shellThemeSystem;

  /// Web path: shell.theme.dark
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暗色'**
  String get shellThemeDark;

  /// Web path: shell.changelog.loading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在讀取版本資訊...'**
  String get shellChangelogLoading;

  /// Web path: shell.changelog.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀取版本資訊失敗'**
  String get shellChangelogLoadFailed;

  /// Web path: shell.changelog.unknownVersion
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未知'**
  String get shellChangelogUnknownVersion;

  /// Web path: shell.changelog.currentVersion
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前版本'**
  String get shellChangelogCurrentVersion;

  /// Web path: shell.changelog.updatableVersion
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可更新版本'**
  String get shellChangelogUpdatableVersion;

  /// Web path: shell.changelog.upToDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已是最新版本'**
  String get shellChangelogUpToDate;

  /// Web path: shell.changelog.updatableContent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可更新內容'**
  String get shellChangelogUpdatableContent;

  /// Web path: shell.changelog.recentContent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近更新內容'**
  String get shellChangelogRecentContent;

  /// Web path: auth.loginTab
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入'**
  String get authLoginTab;

  /// Web path: auth.registerTab
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'註冊'**
  String get authRegisterTab;

  /// Web path: auth.subtitleLogin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'歡迎回來，請登入您的帳號'**
  String get authSubtitleLogin;

  /// Web path: auth.subtitleRegister
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立您的帳號，開始記帳'**
  String get authSubtitleRegister;

  /// Web path: auth.emailLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'電子信箱'**
  String get authEmailLabel;

  /// Web path: auth.passwordLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'密碼'**
  String get authPasswordLabel;

  /// Web path: auth.passwordPlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入密碼'**
  String get authPasswordPlaceholder;

  /// Web path: auth.displayNameLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示名稱'**
  String get authDisplayNameLabel;

  /// Web path: auth.displayNamePlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'您的暱稱'**
  String get authDisplayNamePlaceholder;

  /// Web path: auth.registerPasswordPlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'至少 8 位，含大小寫英文與數字'**
  String get authRegisterPasswordPlaceholder;

  /// Web path: auth.togglePassword
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'切換密碼顯示'**
  String get authTogglePassword;

  /// Web path: auth.turnstileAria
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Cloudflare Turnstile 真人驗證'**
  String get authTurnstileAria;

  /// Web path: auth.loginButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入'**
  String get authLoginButton;

  /// Web path: auth.loggingIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入中…'**
  String get authLoggingIn;

  /// Web path: auth.passkeyButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用 Passkey 登入'**
  String get authPasskeyButton;

  /// Web path: auth.appleButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用 Apple 登入'**
  String get authAppleButton;

  /// Web path: offlineDrafts.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'離線草稿'**
  String get offlineDraftsTitle;

  /// Web path: offlineDrafts.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前沒有離線草稿。'**
  String get offlineDraftsEmpty;

  /// Web path: offlineDrafts.online
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已連線'**
  String get offlineDraftsOnline;

  /// Web path: offlineDrafts.offline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'離線中'**
  String get offlineDraftsOffline;

  /// Web path: offlineDrafts.notPostedYet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未入帳'**
  String get offlineDraftsNotPostedYet;

  /// Web path: offlineDrafts.savedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已儲存為離線草稿 — 尚未入帳。稍後請前往「離線草稿」確認。'**
  String get offlineDraftsSavedHint;

  /// Web path: offlineDrafts.savedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存於 {time}'**
  String offlineDraftsSavedAt(Object time);

  /// Web path: offlineDrafts.photoPending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'另有 {count} 張照片待補上傳'**
  String offlineDraftsPhotoPending(Object count);

  /// Web path: offlineDrafts.submit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'送出'**
  String get offlineDraftsSubmit;

  /// Web path: offlineDrafts.discardTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'捨棄這筆草稿？'**
  String get offlineDraftsDiscardTitle;

  /// Web path: offlineDrafts.discardHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'捨棄後無法復原，且不會計入任何帳目。'**
  String get offlineDraftsDiscardHint;

  /// Web path: offlineDrafts.pendingHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 筆草稿等待確認。草稿不會自動入帳，請確認後再送出。'**
  String offlineDraftsPendingHint(Object count);

  /// Web path: offlineDrafts.submitAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部送出'**
  String get offlineDraftsSubmitAll;

  /// Web path: offlineDrafts.submitAllHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'將送出 {count} 筆草稿。送出後才會計入帳目。'**
  String offlineDraftsSubmitAllHint(Object count);

  /// Web path: offlineDrafts.confirmSubmitAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認送出全部草稿？'**
  String get offlineDraftsConfirmSubmitAll;

  /// Web path: offlineDrafts.synced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已入帳'**
  String get offlineDraftsSynced;

  /// Web path: offlineDrafts.syncedCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已入帳 {count} 筆'**
  String offlineDraftsSyncedCount(Object count);

  /// Web path: offlineDrafts.failedCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆送出失敗，請手動處理'**
  String offlineDraftsFailedCount(Object count);

  /// Web path: auth.passkeyVerifying
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 驗證中…'**
  String get authPasskeyVerifying;

  /// Web path: auth.googleButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用 Google 登入'**
  String get authGoogleButton;

  /// Web path: auth.googleVerifying
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 驗證中…'**
  String get authGoogleVerifying;

  /// Web path: auth.registerSubmit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'立即註冊'**
  String get authRegisterSubmit;

  /// Web path: auth.registering
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'註冊中…'**
  String get authRegistering;

  /// Web path: auth.errors.turnstileRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請先完成真人驗證'**
  String get authErrorsTurnstileRequired;

  /// Web path: auth.errors.loginFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入失敗'**
  String get authErrorsLoginFailed;

  /// Web path: auth.errors.registerFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'註冊失敗'**
  String get authErrorsRegisterFailed;

  /// Web path: auth.errors.googleNotConfigured
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入尚未設定完成'**
  String get authErrorsGoogleNotConfigured;

  /// Web path: auth.errors.googleComponentNotLoaded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入元件尚未載入'**
  String get authErrorsGoogleComponentNotLoaded;

  /// Web path: auth.errors.googleStateFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法建立 Google 登入狀態'**
  String get authErrorsGoogleStateFailed;

  /// Web path: auth.errors.googleNoCode
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未收到 Google 授權碼'**
  String get authErrorsGoogleNoCode;

  /// Web path: auth.errors.googleFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入失敗'**
  String get authErrorsGoogleFailed;

  /// Web path: auth.errors.googleCancelled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入已取消'**
  String get authErrorsGoogleCancelled;

  /// Web path: auth.errors.passkeyUnsupported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此瀏覽器不支援 Passkey'**
  String get authErrorsPasskeyUnsupported;

  /// Web path: auth.errors.passkeyChallengeFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法建立 Passkey 登入挑戰'**
  String get authErrorsPasskeyChallengeFailed;

  /// Web path: auth.errors.passkeyFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 登入失敗'**
  String get authErrorsPasskeyFailed;

  /// Web path: settings.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定'**
  String get settingsTitle;

  /// Web path: settings.language.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'語言'**
  String get settingsLanguageTitle;

  /// Web path: settings.language.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇介面與通知（Email）使用的語言。'**
  String get settingsLanguageDescription;

  /// Web path: settings.language.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'語言偏好已更新'**
  String get settingsLanguageSaved;

  /// Web path: settings.account.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號設定'**
  String get settingsAccountTitle;

  /// Web path: settings.account.profileInfo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號資訊'**
  String get settingsAccountProfileInfo;

  /// Web path: settings.account.email
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'電子郵件'**
  String get settingsAccountEmail;

  /// Web path: settings.account.displayName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示名稱'**
  String get settingsAccountDisplayName;

  /// Web path: settings.account.editDisplayName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'修改顯示名稱'**
  String get settingsAccountEditDisplayName;

  /// Web path: settings.account.updateName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新名稱'**
  String get settingsAccountUpdateName;

  /// Web path: settings.account.saving
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存中...'**
  String get settingsAccountSaving;

  /// Web path: settings.account.setLocalPassword
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定本機密碼'**
  String get settingsAccountSetLocalPassword;

  /// Web path: settings.account.changePassword
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'修改密碼'**
  String get settingsAccountChangePassword;

  /// Web path: settings.account.oauthOnlyPasswordHelp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前帳號僅支援第三方登入。設定本機密碼後，即可使用電子信箱與密碼登入。'**
  String get settingsAccountOauthOnlyPasswordHelp;

  /// Web path: settings.account.currentPassword
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前密碼'**
  String get settingsAccountCurrentPassword;

  /// Web path: settings.account.newPassword
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新密碼'**
  String get settingsAccountNewPassword;

  /// Web path: settings.account.confirmNewPassword
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認新密碼'**
  String get settingsAccountConfirmNewPassword;

  /// Web path: settings.account.passwordPlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'至少8碼，含大小寫英文、數字、特殊符號'**
  String get settingsAccountPasswordPlaceholder;

  /// Web path: settings.account.updating
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新中...'**
  String get settingsAccountUpdating;

  /// Web path: settings.account.setPassword
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定密碼'**
  String get settingsAccountSetPassword;

  /// Web path: settings.account.updatePassword
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新密碼'**
  String get settingsAccountUpdatePassword;

  /// Web path: settings.account.themeTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示主題'**
  String get settingsAccountThemeTitle;

  /// Web path: settings.account.theme.system
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'跟隨系統'**
  String get settingsAccountThemeSystem;

  /// Web path: settings.account.theme.light
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'淺色模式'**
  String get settingsAccountThemeLight;

  /// Web path: settings.account.theme.dark
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'深色模式'**
  String get settingsAccountThemeDark;

  /// Web path: settings.account.defaultCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預設貨幣'**
  String get settingsAccountDefaultCurrency;

  /// Web path: settings.account.currencyCode
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別代碼'**
  String get settingsAccountCurrencyCode;

  /// Web path: settings.account.updateDefaultCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新預設貨幣'**
  String get settingsAccountUpdateDefaultCurrency;

  /// Web path: settings.account.passkeyTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 管理'**
  String get settingsAccountPasskeyTitle;

  /// Web path: settings.account.noPasskeys
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未註冊任何 Passkey'**
  String get settingsAccountNoPasskeys;

  /// Web path: settings.account.addPasskey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'+ 新增 Passkey'**
  String get settingsAccountAddPasskey;

  /// Web path: settings.account.reauth.passkeyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'為了安全，新增登入方式之前，請先用現有的 Passkey 確認是你本人。'**
  String get settingsAccountReauthPasskeyHint;

  /// Web path: settings.account.reauth.confirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用 Passkey 確認'**
  String get settingsAccountReauthConfirm;

  /// Web path: settings.account.reauth.confirmed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已確認是你本人，請在五分鐘內按下面的按鈕繼續。'**
  String get settingsAccountReauthConfirmed;

  /// Web path: settings.account.reauth.createPasskey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立新的 Passkey'**
  String get settingsAccountReauthCreatePasskey;

  /// Web path: settings.account.reauth.loginHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'為了安全，請重新登入，五分鐘內再操作一次。登入後會回到這裡。'**
  String get settingsAccountReauthLoginHint;

  /// Web path: settings.account.reauth.relogin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新登入'**
  String get settingsAccountReauthRelogin;

  /// Web path: settings.account.reauth.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有完成確認，請再試一次，或改用重新登入。'**
  String get settingsAccountReauthFailed;

  /// Web path: settings.account.googleTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 綁定'**
  String get settingsAccountGoogleTitle;

  /// Web path: settings.account.statusPrefix
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前狀態：'**
  String get settingsAccountStatusPrefix;

  /// Web path: settings.account.linkedGoogle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已綁定 Google 帳號'**
  String get settingsAccountLinkedGoogle;

  /// Web path: settings.account.notLinkedGoogle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未綁定 Google 帳號'**
  String get settingsAccountNotLinkedGoogle;

  /// Web path: settings.account.googleSwitchHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要換成另一個 Google 帳號時，請先解除綁定。解除前要有 Passkey，才能繼續登入。'**
  String get settingsAccountGoogleSwitchHint;

  /// Web path: settings.account.googleUnavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個網站還沒有設定 Google 登入，目前無法綁定。'**
  String get settingsAccountGoogleUnavailable;

  /// Web path: settings.account.linkGoogle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定 Google 帳號'**
  String get settingsAccountLinkGoogle;

  /// Web path: settings.account.unlink
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除綁定'**
  String get settingsAccountUnlink;

  /// Web path: settings.account.sessionsTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前登入裝置'**
  String get settingsAccountSessionsTitle;

  /// Web path: settings.account.refresh
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新整理'**
  String get settingsAccountRefresh;

  /// Web path: settings.account.deviceName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'裝置名稱'**
  String get settingsAccountDeviceName;

  /// Web path: settings.account.loginTime
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入時間'**
  String get settingsAccountLoginTime;

  /// Web path: settings.account.loginIp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入 IP'**
  String get settingsAccountLoginIp;

  /// Web path: settings.account.actions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'操作'**
  String get settingsAccountActions;

  /// Web path: settings.account.unknownDevice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未知裝置'**
  String get settingsAccountUnknownDevice;

  /// Web path: settings.account.currentDeviceSuffix
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'（目前裝置）'**
  String get settingsAccountCurrentDeviceSuffix;

  /// Web path: settings.account.signOut
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登出'**
  String get settingsAccountSignOut;

  /// Web path: settings.account.noSessions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無登入裝置紀錄'**
  String get settingsAccountNoSessions;

  /// Web path: settings.account.auditTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入稽核紀錄'**
  String get settingsAccountAuditTitle;

  /// Web path: settings.account.country
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'國家'**
  String get settingsAccountCountry;

  /// Web path: settings.account.method
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'方式'**
  String get settingsAccountMethod;

  /// Web path: settings.account.device
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'裝置'**
  String get settingsAccountDevice;

  /// Web path: settings.account.adminLogin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員登入'**
  String get settingsAccountAdminLogin;

  /// Web path: settings.account.yes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'是'**
  String get settingsAccountYes;

  /// Web path: settings.account.no
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'否'**
  String get settingsAccountNo;

  /// Web path: settings.account.deleteTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除帳號'**
  String get settingsAccountDeleteTitle;

  /// Web path: settings.account.deleteDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除帳號後，您的交易、帳戶、股票、Passkey 與設定資料都會永久移除，且無法復原。'**
  String get settingsAccountDeleteDescription;

  /// Web path: settings.account.deleteButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除我的帳號'**
  String get settingsAccountDeleteButton;

  /// Web path: settings.account.deleteModalTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認刪除帳號'**
  String get settingsAccountDeleteModalTitle;

  /// Web path: settings.account.deleteModalWarning
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此操作將永久刪除您的帳號與所有資料（交易、帳戶、股票、Passkey 與設定），且無法復原。'**
  String get settingsAccountDeleteModalWarning;

  /// Web path: settings.account.deletePasswordLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入密碼以確認刪除'**
  String get settingsAccountDeletePasswordLabel;

  /// Web path: settings.account.deleteEmailLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入您的帳號電子信箱「{email}」以確認刪除'**
  String settingsAccountDeleteEmailLabel(Object email);

  /// Web path: settings.account.deleting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除中…'**
  String get settingsAccountDeleting;

  /// Web path: settings.account.deletePermanently
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'永久刪除帳號'**
  String get settingsAccountDeletePermanently;

  /// Web path: settings.account.messages.currentPasswordRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入目前密碼'**
  String get settingsAccountMessagesCurrentPasswordRequired;

  /// Web path: settings.account.messages.newPasswordRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入新密碼'**
  String get settingsAccountMessagesNewPasswordRequired;

  /// Web path: settings.account.messages.passwordTooShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新密碼長度至少 8 字元'**
  String get settingsAccountMessagesPasswordTooShort;

  /// Web path: settings.account.messages.passwordComplexity
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新密碼需包含大寫字母、小寫字母、數字與特殊符號'**
  String get settingsAccountMessagesPasswordComplexity;

  /// Web path: settings.account.messages.confirmPasswordMismatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'兩次輸入的新密碼不一致'**
  String get settingsAccountMessagesConfirmPasswordMismatch;

  /// Web path: settings.account.messages.localPasswordSet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'密碼已設定，現在可使用密碼登入'**
  String get settingsAccountMessagesLocalPasswordSet;

  /// Web path: settings.account.messages.passwordUpdated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'密碼已更新'**
  String get settingsAccountMessagesPasswordUpdated;

  /// Web path: settings.account.messages.passwordUpdateFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新密碼失敗'**
  String get settingsAccountMessagesPasswordUpdateFailed;

  /// Web path: settings.account.messages.displayNameRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示名稱不可空白'**
  String get settingsAccountMessagesDisplayNameRequired;

  /// Web path: settings.account.messages.displayNameUpdated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示名稱已更新'**
  String get settingsAccountMessagesDisplayNameUpdated;

  /// Web path: settings.account.messages.updateFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新失敗'**
  String get settingsAccountMessagesUpdateFailed;

  /// Web path: settings.account.messages.deletePasskeyConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除此 Passkey 嗎？'**
  String get settingsAccountMessagesDeletePasskeyConfirm;

  /// Web path: settings.account.messages.currencyInvalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別格式需為 3 碼英文字母'**
  String get settingsAccountMessagesCurrencyInvalid;

  /// Web path: settings.account.messages.currencyUpdated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預設貨幣已更新'**
  String get settingsAccountMessagesCurrencyUpdated;

  /// Web path: settings.account.messages.currencyUpdateFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新預設貨幣失敗'**
  String get settingsAccountMessagesCurrencyUpdateFailed;

  /// Web path: settings.account.messages.sessionLoggedOut
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已登出該裝置'**
  String get settingsAccountMessagesSessionLoggedOut;

  /// Web path: settings.account.messages.sessionLogoutFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登出裝置失敗'**
  String get settingsAccountMessagesSessionLogoutFailed;

  /// Web path: settings.account.messages.passkeyUnsupported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此瀏覽器不支援 Passkey'**
  String get settingsAccountMessagesPasskeyUnsupported;

  /// Web path: settings.account.messages.androidDevice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Android 裝置'**
  String get settingsAccountMessagesAndroidDevice;

  /// Web path: settings.account.messages.computerDevice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'電腦'**
  String get settingsAccountMessagesComputerDevice;

  /// Web path: settings.account.messages.passkeyRegisterFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 註冊失敗'**
  String get settingsAccountMessagesPasskeyRegisterFailed;

  /// Web path: settings.account.messages.googleLinked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 帳號已綁定'**
  String get settingsAccountMessagesGoogleLinked;

  /// Web path: settings.account.messages.googleLinkFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 綁定失敗'**
  String get settingsAccountMessagesGoogleLinkFailed;

  /// Web path: settings.account.messages.googleUnlinked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 帳號已解除綁定'**
  String get settingsAccountMessagesGoogleUnlinked;

  /// Web path: settings.account.messages.googleUnlinkFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 解除綁定失敗'**
  String get settingsAccountMessagesGoogleUnlinkFailed;

  /// Web path: settings.account.messages.deletePasswordRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入密碼以確認刪除'**
  String get settingsAccountMessagesDeletePasswordRequired;

  /// Web path: settings.account.messages.deleteEmailMismatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入正確的帳號電子信箱以確認刪除'**
  String get settingsAccountMessagesDeleteEmailMismatch;

  /// Web path: settings.account.messages.deleteFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除帳號失敗'**
  String get settingsAccountMessagesDeleteFailed;

  /// Web path: dashboard.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儀表板'**
  String get dashboardTitle;

  /// Web path: dashboard.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 的收支摘要、分類分布與最近交易。'**
  String dashboardSubtitle(Object month);

  /// Web path: dashboard.uncategorized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未分類'**
  String get dashboardUncategorized;

  /// Web path: dashboard.kpi.totalIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總收入'**
  String get dashboardKpiTotalIncome;

  /// Web path: dashboard.kpi.totalExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總支出'**
  String get dashboardKpiTotalExpense;

  /// Web path: dashboard.kpi.net
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'淨額'**
  String get dashboardKpiNet;

  /// Web path: dashboard.kpi.todayExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今日支出'**
  String get dashboardKpiTodayExpense;

  /// Web path: dashboard.kpi.bankAccounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'銀行帳戶'**
  String get dashboardKpiBankAccounts;

  /// Web path: dashboard.kpi.stockMarketValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票總市值'**
  String get dashboardKpiStockMarketValue;

  /// Web path: dashboard.overview.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月收支概覽'**
  String get dashboardOverviewTitle;

  /// Web path: dashboard.overview.balance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月結餘'**
  String get dashboardOverviewBalance;

  /// Web path: dashboard.overview.deficit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月赤字'**
  String get dashboardOverviewDeficit;

  /// Web path: dashboard.overview.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入'**
  String get dashboardOverviewIncome;

  /// Web path: dashboard.overview.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出'**
  String get dashboardOverviewExpense;

  /// Web path: dashboard.overview.net
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'淨額'**
  String get dashboardOverviewNet;

  /// Web path: dashboard.ratio.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收支比例'**
  String get dashboardRatioTitle;

  /// Web path: dashboard.ratio.incomeShare
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入佔比'**
  String get dashboardRatioIncomeShare;

  /// Web path: dashboard.ratio.expenseShare
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出佔比'**
  String get dashboardRatioExpenseShare;

  /// Web path: dashboard.sections.expenseCategories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出分類'**
  String get dashboardSectionsExpenseCategories;

  /// Web path: dashboard.sections.incomeCategories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入分類'**
  String get dashboardSectionsIncomeCategories;

  /// Web path: dashboard.sections.recentTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近交易'**
  String get dashboardSectionsRecentTransactions;

  /// Web path: dashboard.sections.recentCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近 {count} 筆'**
  String dashboardSectionsRecentCount(Object count);

  /// Web path: dashboard.empty.noExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月尚無支出資料'**
  String get dashboardEmptyNoExpense;

  /// Web path: dashboard.empty.noIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月尚無收入資料'**
  String get dashboardEmptyNoIncome;

  /// Web path: dashboard.empty.noTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月尚無交易資料'**
  String get dashboardEmptyNoTransactions;

  /// Web path: dashboard.table.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get dashboardTableDate;

  /// Web path: dashboard.table.category
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類'**
  String get dashboardTableCategory;

  /// Web path: dashboard.table.note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備註'**
  String get dashboardTableNote;

  /// Web path: dashboard.table.amount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額'**
  String get dashboardTableAmount;

  /// Web path: dashboard.filters.previousMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上一月'**
  String get dashboardFiltersPreviousMonth;

  /// Web path: dashboard.filters.nextMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下一月'**
  String get dashboardFiltersNextMonth;

  /// Web path: dashboard.filters.currentMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月'**
  String get dashboardFiltersCurrentMonth;

  /// Web path: public.common.backHome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'返回首頁'**
  String get publicCommonBackHome;

  /// Web path: public.common.privacy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'隱私權政策'**
  String get publicCommonPrivacy;

  /// Web path: public.common.terms
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'服務條款'**
  String get publicCommonTerms;

  /// Web path: public.common.apiCredits
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 使用與授權'**
  String get publicCommonApiCredits;

  /// Web path: public.common.lastUpdated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後更新日期：{date}'**
  String publicCommonLastUpdated(Object date);

  /// Web path: public.common.metadataTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AssetPilot - 個人財務指揮中心'**
  String get publicCommonMetadataTitle;

  /// Web path: public.common.metadataDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自架、加密的個人財務管理工具，整合記帳、預算、台股投資與報表分析。'**
  String get publicCommonMetadataDescription;

  /// Web path: public.common.dates.apiCredits
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'2026 年 12 月 24 日'**
  String get publicCommonDatesApiCredits;

  /// Web path: public.common.dates.privacy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'2026 年 12 月 24 日'**
  String get publicCommonDatesPrivacy;

  /// Web path: public.common.dates.terms
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'2026 年 12 月 24 日'**
  String get publicCommonDatesTerms;

  /// Web path: public.home.tagline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'個人資產管理'**
  String get publicHomeTagline;

  /// Web path: public.home.login
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'立即登入'**
  String get publicHomeLogin;

  /// Web path: public.home.badge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自架部署 · AGPL v3 開源'**
  String get publicHomeBadge;

  /// Web path: public.home.headline1
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'錢花在哪裡，'**
  String get publicHomeHeadline1;

  /// Web path: public.home.headline2
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'翻開就知道。'**
  String get publicHomeHeadline2;

  /// Web path: public.home.leadBefore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把日常收支、每月預算和持股放進同一本帳。'**
  String get publicHomeLeadBefore;

  /// Web path: public.home.leadStrong
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料保存在自己的伺服器'**
  String get publicHomeLeadStrong;

  /// Web path: public.home.leadAfter
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'，需要時也能匯出。'**
  String get publicHomeLeadAfter;

  /// Web path: public.home.startUsing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始使用'**
  String get publicHomeStartUsing;

  /// Web path: public.home.createFirst
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看自架步驟'**
  String get publicHomeCreateFirst;

  /// Web path: public.home.chips.openSource
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開源 AGPL v3'**
  String get publicHomeChipsOpenSource;

  /// Web path: public.home.chips.encrypted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支援照片與備份加密'**
  String get publicHomeChipsEncrypted;

  /// Web path: public.home.chips.noCloudLock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不綁外部雲端'**
  String get publicHomeChipsNoCloudLock;

  /// Web path: public.home.chips.docker
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Docker Compose 部署'**
  String get publicHomeChipsDocker;

  /// Web path: public.home.chips.openapi
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'OpenAPI 3.2'**
  String get publicHomeChipsOpenapi;

  /// Web path: public.home.stats.modules.value
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'6+'**
  String get publicHomeStatsModulesValue;

  /// Web path: public.home.stats.modules.label
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'核心模組'**
  String get publicHomeStatsModulesLabel;

  /// Web path: public.home.stats.modules.sublabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳、股票、報表、治理'**
  String get publicHomeStatsModulesSublabel;

  /// Web path: public.home.stats.encryption.value
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AES-256-GCM'**
  String get publicHomeStatsEncryptionValue;

  /// Web path: public.home.stats.encryption.label
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加密範圍'**
  String get publicHomeStatsEncryptionLabel;

  /// Web path: public.home.stats.encryption.sublabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加密備份、搬遷檔與選用的照片加密'**
  String get publicHomeStatsEncryptionSublabel;

  /// Web path: public.home.stats.stockSource.value
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'TWSE／TPEx'**
  String get publicHomeStatsStockSourceValue;

  /// Web path: public.home.stats.stockSource.label
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'臺股資料來源'**
  String get publicHomeStatsStockSourceLabel;

  /// Web path: public.home.stats.stockSource.sublabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上市櫃股價與除權息資料'**
  String get publicHomeStatsStockSourceSublabel;

  /// Web path: public.home.stats.precision.value
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'FIFO'**
  String get publicHomeStatsPrecisionValue;

  /// Web path: public.home.stats.precision.label
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'精度計算'**
  String get publicHomeStatsPrecisionLabel;

  /// Web path: public.home.stats.precision.sublabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'decimal.js 逐筆損益'**
  String get publicHomeStatsPrecisionSublabel;

  /// Web path: public.home.preLoginNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整理收支、追蹤投資，也能自行備份和搬移資料。'**
  String get publicHomePreLoginNote;

  /// Web path: public.home.whyLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AssetPilot 功能概要'**
  String get publicHomeWhyLabel;

  /// Web path: public.home.whyTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這本帳能做什麼？'**
  String get publicHomeWhyTitle;

  /// Web path: public.home.whyDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從一筆午餐費到整個月的預算，選一項看看怎麼記。'**
  String get publicHomeWhyDescription;

  /// Web path: public.home.pillars.finance.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收支與預算管理'**
  String get publicHomePillarsFinanceTitle;

  /// Web path: public.home.pillars.finance.tag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳核心'**
  String get publicHomePillarsFinanceTag;

  /// Web path: public.home.pillars.finance.items.one
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多帳戶餘額追蹤與跨帳戶轉帳'**
  String get publicHomePillarsFinanceItemsOne;

  /// Web path: public.home.pillars.finance.items.two
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'月度與分類預算進度條控管'**
  String get publicHomePillarsFinanceItemsTwo;

  /// Web path: public.home.pillars.finance.items.three
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定收支自動產生交易'**
  String get publicHomePillarsFinanceItemsThree;

  /// Web path: public.home.pillars.finance.items.four
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'批次調整分類、日期與刪除'**
  String get publicHomePillarsFinanceItemsFour;

  /// Web path: public.home.pillars.stocks.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'台股投資追蹤'**
  String get publicHomePillarsStocksTitle;

  /// Web path: public.home.pillars.stocks.tag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票模組'**
  String get publicHomePillarsStocksTag;

  /// Web path: public.home.pillars.stocks.items.one
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢上市櫃股價及除權息資料'**
  String get publicHomePillarsStocksItemsOne;

  /// Web path: public.home.pillars.stocks.items.two
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'FIFO 全精度實現損益計算'**
  String get publicHomePillarsStocksItemsTwo;

  /// Web path: public.home.pillars.stocks.items.three
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利紀錄與帳戶入款追蹤'**
  String get publicHomePillarsStocksItemsThree;

  /// Web path: public.home.pillars.stocks.items.four
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'定期定額與下市標記管理'**
  String get publicHomePillarsStocksItemsFour;

  /// Web path: public.home.pillars.security.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入、備份與資料管理'**
  String get publicHomePillarsSecurityTitle;

  /// Web path: public.home.pillars.security.tag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'治理能力'**
  String get publicHomePillarsSecurityTag;

  /// Web path: public.home.pillars.security.items.one
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'提供加密備份及搬遷，照片加密可由部署者啟用'**
  String get publicHomePillarsSecurityItemsOne;

  /// Web path: public.home.pillars.security.items.two
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 與 Google 登入'**
  String get publicHomePillarsSecurityItemsTwo;

  /// Web path: public.home.pillars.security.items.three
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出匯入、備份還原與稽核日誌'**
  String get publicHomePillarsSecurityItemsThree;

  /// Web path: public.home.pillars.security.items.four
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請求速率限制、內容安全政策與匯出防護'**
  String get publicHomePillarsSecurityItemsFour;

  /// Web path: public.home.pillars.selfHosted.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在自己的伺服器架設'**
  String get publicHomePillarsSelfHostedTitle;

  /// Web path: public.home.pillars.selfHosted.tag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自架部署'**
  String get publicHomePillarsSelfHostedTag;

  /// Web path: public.home.pillars.selfHosted.items.one
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用 Docker Compose 啟動 PostgreSQL 與應用服務'**
  String get publicHomePillarsSelfHostedItemsOne;

  /// Web path: public.home.pillars.selfHosted.items.two
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支援 amd64 與 arm64'**
  String get publicHomePillarsSelfHostedItemsTwo;

  /// Web path: public.home.pillars.selfHosted.items.three
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'OpenAPI 3.2 契約文件'**
  String get publicHomePillarsSelfHostedItemsThree;

  /// Web path: public.home.pillars.selfHosted.items.four
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支援自有網域與 HTTPS 反向代理'**
  String get publicHomePillarsSelfHostedItemsFour;

  /// Web path: public.home.quickStartTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在自己的伺服器部署'**
  String get publicHomeQuickStartTitle;

  /// Web path: public.home.quickStartDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Docker Compose 會啟動 AssetPilot 和 PostgreSQL。設定實際 HTTPS 網址與反向代理後，從日誌取得一次性初始化憑證，再前往該網址的 /setup 建立管理員 Passkey。'**
  String get publicHomeQuickStartDescription;

  /// Web path: public.home.techTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'技術規格與資料來源'**
  String get publicHomeTechTitle;

  /// Web path: public.home.techDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清楚列出主要技術、外部資料來源與授權資訊，讓使用者在開始使用前就能掌握服務如何運作。'**
  String get publicHomeTechDescription;

  /// Web path: public.home.footer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AssetPilot 採用 GNU AGPL v3 授權。'**
  String get publicHomeFooter;

  /// Web path: public.apiCreditsPage.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 使用與授權'**
  String get publicApiCreditsPageTitle;

  /// Web path: public.apiCreditsPage.metadataTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 使用與授權 — AssetPilot'**
  String get publicApiCreditsPageMetadataTitle;

  /// Web path: public.apiCreditsPage.badge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'外部 API 透明揭露'**
  String get publicApiCreditsPageBadge;

  /// Web path: public.apiCreditsPage.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡列出主要的外部資料來源、登入服務、寄信通道與備份服務。完整的資料用途與其他選用整合請參閱隱私權政策。'**
  String get publicApiCreditsPageDescription;

  /// Web path: public.apiCreditsPage.stats.externalServices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'外部服務'**
  String get publicApiCreditsPageStatsExternalServices;

  /// Web path: public.apiCreditsPage.stats.attributionRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需標示來源'**
  String get publicApiCreditsPageStatsAttributionRequired;

  /// Web path: public.apiCreditsPage.serviceKinds.data
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料查詢'**
  String get publicApiCreditsPageServiceKindsData;

  /// Web path: public.apiCreditsPage.serviceKinds.auth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'身份驗證'**
  String get publicApiCreditsPageServiceKindsAuth;

  /// Web path: public.apiCreditsPage.serviceKinds.email
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Email 通道'**
  String get publicApiCreditsPageServiceKindsEmail;

  /// Web path: public.apiCreditsPage.serviceKinds.backup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'雲端備份'**
  String get publicApiCreditsPageServiceKindsBackup;

  /// Web path: public.apiCreditsPage.transparencyTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料透明度'**
  String get publicApiCreditsPageTransparencyTitle;

  /// Web path: public.apiCreditsPage.transparencyText
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不同功能會送出完成該功能所需的資料。以下說明各項傳輸的時機與範圍。'**
  String get publicApiCreditsPageTransparencyText;

  /// Web path: public.apiCreditsPage.minNecessary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最小必要資料原則'**
  String get publicApiCreditsPageMinNecessary;

  /// Web path: public.apiCreditsPage.usageNotes.fx.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率同步'**
  String get publicApiCreditsPageUsageNotesFxTitle;

  /// Web path: public.apiCreditsPage.usageNotes.fx.text
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只查詢公開匯率資料，不會送出個人財務明細。'**
  String get publicApiCreditsPageUsageNotesFxText;

  /// Web path: public.apiCreditsPage.usageNotes.stock.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票資料'**
  String get publicApiCreditsPageUsageNotesStockTitle;

  /// Web path: public.apiCreditsPage.usageNotes.stock.text
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'僅帶股票代號與市場資料，不包含帳戶、持股成本或交易紀錄。'**
  String get publicApiCreditsPageUsageNotesStockText;

  /// Web path: public.apiCreditsPage.usageNotes.audit.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入稽核'**
  String get publicApiCreditsPageUsageNotesAuditTitle;

  /// Web path: public.apiCreditsPage.usageNotes.audit.text
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入稽核可能將來源 IP 送至 IPinfo 查詢國家或地區。'**
  String get publicApiCreditsPageUsageNotesAuditText;

  /// Web path: public.apiCreditsPage.usageNotes.login.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第三方登入'**
  String get publicApiCreditsPageUsageNotesLoginTitle;

  /// Web path: public.apiCreditsPage.usageNotes.login.text
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入或綁定帳號時會與 Google 交換驗證資料。'**
  String get publicApiCreditsPageUsageNotesLoginText;

  /// Web path: public.apiCreditsPage.usageNotes.backup.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'雲端備份'**
  String get publicApiCreditsPageUsageNotesBackupTitle;

  /// Web path: public.apiCreditsPage.usageNotes.backup.text
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員使用備份上傳功能時，MEGA S4 會收到已加密的 .apb 備份。'**
  String get publicApiCreditsPageUsageNotesBackupText;

  /// Web path: public.apiCreditsPage.serviceListTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'外部服務清單'**
  String get publicApiCreditsPageServiceListTitle;

  /// Web path: public.apiCreditsPage.serviceSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此清單共 {total} 項。服務方案與授權條款請查閱各官方網站。'**
  String publicApiCreditsPageServiceSummary(Object total);

  /// Web path: public.apiCreditsPage.officialSite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'官方網站'**
  String get publicApiCreditsPageOfficialSite;

  /// Web path: public.appCallback.returningTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在返回 AssetPilot App...'**
  String get publicAppCallbackReturningTitle;

  /// Web path: public.appCallback.returningBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'如果沒有自動返回，請確認已安裝最新版 AssetPilot App。'**
  String get publicAppCallbackReturningBody;

  /// Web path: public.appCallback.passkeyTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AssetPilot Passkey 登入'**
  String get publicAppCallbackPasskeyTitle;

  /// Web path: public.appCallback.passkeyStarting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在啟動 Passkey 登入...'**
  String get publicAppCallbackPasskeyStarting;

  /// Web path: public.appCallback.passkeyUnsupported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此瀏覽器不支援 Passkey'**
  String get publicAppCallbackPasskeyUnsupported;

  /// Web path: public.appCallback.passkeyChallengeFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法建立 Passkey 登入挑戰'**
  String get publicAppCallbackPasskeyChallengeFailed;

  /// Web path: public.appCallback.passkeyVerify
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請完成裝置上的 Passkey 驗證...'**
  String get publicAppCallbackPasskeyVerify;

  /// Web path: public.appCallback.passkeyLoginFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 登入失敗'**
  String get publicAppCallbackPasskeyLoginFailed;

  /// Web path: public.appCallback.returningApp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在返回 App...'**
  String get publicAppCallbackReturningApp;

  /// Web path: public.appCallback.appTicketFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法建立 App 登入憑證'**
  String get publicAppCallbackAppTicketFailed;

  /// Web path: features.common.actions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'操作'**
  String get featuresCommonActions;

  /// Web path: features.common.account
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶'**
  String get featuresCommonAccount;

  /// Web path: features.common.amount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額'**
  String get featuresCommonAmount;

  /// Web path: features.common.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get featuresCommonDate;

  /// Web path: features.common.endDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束'**
  String get featuresCommonEndDate;

  /// Web path: features.common.note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備註'**
  String get featuresCommonNote;

  /// Web path: features.common.startDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'起始'**
  String get featuresCommonStartDate;

  /// Web path: features.common.status
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'狀態'**
  String get featuresCommonStatus;

  /// Web path: features.common.stock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票'**
  String get featuresCommonStock;

  /// Web path: features.common.type
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'類型'**
  String get featuresCommonType;

  /// Web path: features.common.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get featuresCommonName;

  /// Web path: features.common.currency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別'**
  String get featuresCommonCurrency;

  /// Web path: features.common.exchangeRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率'**
  String get featuresCommonExchangeRate;

  /// Web path: features.common.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入'**
  String get featuresCommonIncome;

  /// Web path: features.common.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出'**
  String get featuresCommonExpense;

  /// Web path: features.common.uncategorized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未分類'**
  String get featuresCommonUncategorized;

  /// Web path: features.common.unspecified
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未指定'**
  String get featuresCommonUnspecified;

  /// Web path: features.common.autoCalculate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動計算'**
  String get featuresCommonAutoCalculate;

  /// Web path: features.common.excludeFromStats
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不計入統計'**
  String get featuresCommonExcludeFromStats;

  /// Web path: features.common.topLevelCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'— 頂層分類 —'**
  String get featuresCommonTopLevelCategory;

  /// Web path: features.common.notRecorded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'—'**
  String get featuresCommonNotRecorded;

  /// Web path: features.categories.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類管理'**
  String get featuresCategoriesTitle;

  /// Web path: features.categories.expenseTab
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出分類'**
  String get featuresCategoriesExpenseTab;

  /// Web path: features.categories.incomeTab
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入分類'**
  String get featuresCategoriesIncomeTab;

  /// Web path: features.categories.addCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增分類'**
  String get featuresCategoriesAddCategory;

  /// Web path: features.categories.editCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯分類'**
  String get featuresCategoriesEditCategory;

  /// Web path: features.categories.newCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增分類'**
  String get featuresCategoriesNewCategory;

  /// Web path: features.categories.nameLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱 *'**
  String get featuresCategoriesNameLabel;

  /// Web path: features.categories.typeLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'類型'**
  String get featuresCategoriesTypeLabel;

  /// Web path: features.categories.parentLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'父分類'**
  String get featuresCategoriesParentLabel;

  /// Web path: features.categories.colorLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顏色'**
  String get featuresCategoriesColorLabel;

  /// Web path: features.categories.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出'**
  String get featuresCategoriesExpense;

  /// Web path: features.categories.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入'**
  String get featuresCategoriesIncome;

  /// Web path: features.categories.deleteMessage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除此分類嗎？其子分類也將一併刪除。'**
  String get featuresCategoriesDeleteMessage;

  /// Web path: features.categories.messages.nameRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入分類名稱'**
  String get featuresCategoriesMessagesNameRequired;

  /// Web path: features.categories.messages.deleteFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除失敗'**
  String get featuresCategoriesMessagesDeleteFailed;

  /// Web path: features.budget.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算管理'**
  String get featuresBudgetTitle;

  /// Web path: features.budget.monthLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年 {month} 月'**
  String featuresBudgetMonthLabel(Object year, Object month);

  /// Web path: features.budget.totalBudget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月總預算'**
  String get featuresBudgetTotalBudget;

  /// Web path: features.budget.spent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已使用'**
  String get featuresBudgetSpent;

  /// Web path: features.budget.addBudget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增預算'**
  String get featuresBudgetAddBudget;

  /// Web path: features.budget.editBudget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯預算'**
  String get featuresBudgetEditBudget;

  /// Web path: features.budget.newBudget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增預算'**
  String get featuresBudgetNewBudget;

  /// Web path: features.budget.categoryLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類（留空為總預算）'**
  String get featuresBudgetCategoryLabel;

  /// Web path: features.budget.totalBudgetOption
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'— 總預算 —'**
  String get featuresBudgetTotalBudgetOption;

  /// Web path: features.budget.amountLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算金額 *'**
  String get featuresBudgetAmountLabel;

  /// Web path: features.budget.totalBudgetName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'（總預算）'**
  String get featuresBudgetTotalBudgetName;

  /// Web path: features.budget.overBudget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超出預算'**
  String get featuresBudgetOverBudget;

  /// Web path: features.budget.deleteMessage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除此預算設定嗎？'**
  String get featuresBudgetDeleteMessage;

  /// Web path: features.budget.messages.amountRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入有效預算金額'**
  String get featuresBudgetMessagesAmountRequired;

  /// Web path: features.reports.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'統計報表'**
  String get featuresReportsTitle;

  /// Web path: features.reports.tabs.category
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類統計'**
  String get featuresReportsTabsCategory;

  /// Web path: features.reports.tabs.trend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'趨勢分析'**
  String get featuresReportsTabsTrend;

  /// Web path: features.reports.tabs.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每日消費'**
  String get featuresReportsTabsDaily;

  /// Web path: features.reports.tabs.heatmap
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收支熱力圖'**
  String get featuresReportsTabsHeatmap;

  /// Web path: features.reports.periods.thisMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月'**
  String get featuresReportsPeriodsThisMonth;

  /// Web path: features.reports.periods.lastMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上月'**
  String get featuresReportsPeriodsLastMonth;

  /// Web path: features.reports.periods.last3
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近3個月'**
  String get featuresReportsPeriodsLast3;

  /// Web path: features.reports.periods.last6
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近6個月'**
  String get featuresReportsPeriodsLast6;

  /// Web path: features.reports.periods.thisYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年'**
  String get featuresReportsPeriodsThisYear;

  /// Web path: features.reports.periods.custom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自訂'**
  String get featuresReportsPeriodsCustom;

  /// Web path: features.reports.periodLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期間'**
  String get featuresReportsPeriodLabel;

  /// Web path: features.reports.start
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始'**
  String get featuresReportsStart;

  /// Web path: features.reports.end
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束'**
  String get featuresReportsEnd;

  /// Web path: features.reports.currentTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本期合計'**
  String get featuresReportsCurrentTotal;

  /// Web path: features.reports.comparedPrevious
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'相較前期'**
  String get featuresReportsComparedPrevious;

  /// Web path: features.reports.previousNoData
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{delta}，前期無資料'**
  String featuresReportsPreviousNoData(Object delta);

  /// Web path: features.reports.compareWithRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{delta} ({rate}%)'**
  String featuresReportsCompareWithRate(Object delta, Object rate);

  /// Web path: features.reports.detailTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{type}明細'**
  String featuresReportsDetailTitle(Object type);

  /// Web path: features.reports.total
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'合計：{amount}'**
  String featuresReportsTotal(Object amount);

  /// Web path: features.reports.selectedCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已選取分類：'**
  String get featuresReportsSelectedCategory;

  /// Web path: features.reports.selectedCategoryAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'，金額 {amount}'**
  String featuresReportsSelectedCategoryAmount(Object amount);

  /// Web path: features.reports.viewTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看對應交易'**
  String get featuresReportsViewTransactions;

  /// Web path: features.recurring.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定收支'**
  String get featuresRecurringTitle;

  /// Web path: features.recurring.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增固定收支'**
  String get featuresRecurringAdd;

  /// Web path: features.recurring.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯固定收支'**
  String get featuresRecurringEdit;

  /// Web path: features.recurring.create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增固定收支'**
  String get featuresRecurringCreate;

  /// Web path: features.recurring.amountLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額 *'**
  String get featuresRecurringAmountLabel;

  /// Web path: features.recurring.fxFeeLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'海外手續費（TWD）'**
  String get featuresRecurringFxFeeLabel;

  /// Web path: features.recurring.fxFeePlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'留空則由系統依卡片費率自動計算'**
  String get featuresRecurringFxFeePlaceholder;

  /// Web path: features.recurring.fxFeeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'卡片海外手續費率 {rate}%{suggestion}'**
  String featuresRecurringFxFeeHint(Object rate, Object suggestion);

  /// Web path: features.recurring.fxFeeSuggestion
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'，建議值 NT\$ {amount}'**
  String featuresRecurringFxFeeSuggestion(Object amount);

  /// Web path: features.recurring.latestRateLoading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢最新匯率中...'**
  String get featuresRecurringLatestRateLoading;

  /// Web path: features.recurring.category
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類'**
  String get featuresRecurringCategory;

  /// Web path: features.recurring.frequency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'頻率'**
  String get featuresRecurringFrequency;

  /// Web path: features.recurring.startDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'起始日期'**
  String get featuresRecurringStartDate;

  /// Web path: features.recurring.nextRun
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下次執行：{date}'**
  String featuresRecurringNextRun(Object date);

  /// Web path: features.recurring.categoryLine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類：{name}'**
  String featuresRecurringCategoryLine(Object name);

  /// Web path: features.recurring.accountLine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶：{name}'**
  String featuresRecurringAccountLine(Object name);

  /// Web path: features.recurring.fxFeeLine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'海外手續費：NT\$ {amount}'**
  String featuresRecurringFxFeeLine(Object amount);

  /// Web path: features.recurring.deleteMessage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除此固定收支設定嗎？'**
  String get featuresRecurringDeleteMessage;

  /// Web path: features.recurring.creatingTransfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立中...'**
  String get featuresRecurringCreatingTransfer;

  /// Web path: features.recurring.confirmTransfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認轉帳'**
  String get featuresRecurringConfirmTransfer;

  /// Web path: features.recurring.frequencyLabels.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每日'**
  String get featuresRecurringFrequencyLabelsDaily;

  /// Web path: features.recurring.frequencyLabels.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每週'**
  String get featuresRecurringFrequencyLabelsWeekly;

  /// Web path: features.recurring.frequencyLabels.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月'**
  String get featuresRecurringFrequencyLabelsMonthly;

  /// Web path: features.recurring.frequencyLabels.yearly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每年'**
  String get featuresRecurringFrequencyLabelsYearly;

  /// Web path: features.recurring.messages.amountRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入有效金額'**
  String get featuresRecurringMessagesAmountRequired;

  /// Web path: features.dataTransfer.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料匯出匯入'**
  String get featuresDataTransferTitle;

  /// Web path: features.dataTransfer.exportStartDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出起始日'**
  String get featuresDataTransferExportStartDate;

  /// Web path: features.dataTransfer.exportEndDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出結束日'**
  String get featuresDataTransferExportEndDate;

  /// Web path: features.dataTransfer.csvColumns
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支援 CSV 匯出與匯入。欄位：{columns}'**
  String featuresDataTransferCsvColumns(Object columns);

  /// Web path: features.dataTransfer.exportCsv
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出 CSV'**
  String get featuresDataTransferExportCsv;

  /// Web path: features.dataTransfer.exportFormat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出格式'**
  String get featuresDataTransferExportFormat;

  /// Web path: features.dataTransfer.exportFormatCsv
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'CSV（.csv）'**
  String get featuresDataTransferExportFormatCsv;

  /// Web path: features.dataTransfer.exportFormatXlsx
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Excel（.xlsx）'**
  String get featuresDataTransferExportFormatXlsx;

  /// Web path: features.dataTransfer.exportXlsx
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出 Excel'**
  String get featuresDataTransferExportXlsx;

  /// Web path: features.dataTransfer.exporting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出中...'**
  String get featuresDataTransferExporting;

  /// Web path: features.dataTransfer.chooseCsv
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇 CSV 匯入'**
  String get featuresDataTransferChooseCsv;

  /// Web path: features.dataTransfer.importing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入中...'**
  String get featuresDataTransferImporting;

  /// Web path: features.dataTransfer.imported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入成功：{count} 筆'**
  String featuresDataTransferImported(Object count);

  /// Web path: features.dataTransfer.skipped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'略過（帳本已經有）：{count} 筆'**
  String featuresDataTransferSkipped(Object count);

  /// Web path: features.dataTransfer.errorCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'錯誤：{count} 筆'**
  String featuresDataTransferErrorCount(Object count);

  /// Web path: features.dataTransfer.createdCategories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動建立分類：{items}'**
  String featuresDataTransferCreatedCategories(Object items);

  /// Web path: features.dataTransfer.createdAccounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動建立帳戶：{items}'**
  String featuresDataTransferCreatedAccounts(Object items);

  /// Web path: features.dataTransfer.warning
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'警告'**
  String get featuresDataTransferWarning;

  /// Web path: features.dataTransfer.error
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'錯誤'**
  String get featuresDataTransferError;

  /// Web path: features.dataTransfer.rowIssue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {row} 列：{reason}'**
  String featuresDataTransferRowIssue(Object row, Object reason);

  /// Web path: features.dataTransfer.moreIssues
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 筆，全部顯示'**
  String featuresDataTransferMoreIssues(Object count);

  /// Web path: features.dataTransfer.fewerIssues
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只顯示前 {count} 筆'**
  String featuresDataTransferFewerIssues(Object count);

  /// Web path: features.dataTransfer.modules.accounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶'**
  String get featuresDataTransferModulesAccounts;

  /// Web path: features.dataTransfer.modules.transactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易記錄'**
  String get featuresDataTransferModulesTransactions;

  /// Web path: features.dataTransfer.modules.categories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類'**
  String get featuresDataTransferModulesCategories;

  /// Web path: features.dataTransfer.modules.stockTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票交易'**
  String get featuresDataTransferModulesStockTransactions;

  /// Web path: features.dataTransfer.modules.stockDividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利紀錄'**
  String get featuresDataTransferModulesStockDividends;

  /// Web path: features.dataTransfer.messages.exportSuccess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出成功'**
  String get featuresDataTransferMessagesExportSuccess;

  /// Web path: features.dataTransfer.messages.exportFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出失敗'**
  String get featuresDataTransferMessagesExportFailed;

  /// Web path: features.dataTransfer.messages.emptyCsv
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'CSV 沒有可匯入資料'**
  String get featuresDataTransferMessagesEmptyCsv;

  /// Web path: features.dataTransfer.messages.importComplete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 匯入完成'**
  String featuresDataTransferMessagesImportComplete(Object name);

  /// Web path: features.dataTransfer.messages.importFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入失敗'**
  String get featuresDataTransferMessagesImportFailed;

  /// Web path: features.dataTransfer.messages.importNotWritten
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入沒有完成，資料都沒有寫入。請稍後再試一次，仍然失敗時請聯絡管理員。'**
  String get featuresDataTransferMessagesImportNotWritten;

  /// Web path: features.dataTransfer.messages.importTooLarge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案太大，資料都沒有寫入。一次最多 10 MB、20,000 筆，請拆成幾個檔案再匯入。'**
  String get featuresDataTransferMessagesImportTooLarge;

  /// Web path: features.dataTransfer.messages.importOffline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上伺服器，不確定有沒有寫入。請確認網路後再匯入同一個檔案，帳本已經有的會自動略過。'**
  String get featuresDataTransferMessagesImportOffline;

  /// Web path: features.dataTransfer.messages.bundleExportDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完整備份下載完成'**
  String get featuresDataTransferMessagesBundleExportDone;

  /// Web path: features.dataTransfer.messages.bundleExportFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完整備份下載失敗'**
  String get featuresDataTransferMessagesBundleExportFailed;

  /// Web path: features.dataTransfer.messages.restoreDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原完成'**
  String get featuresDataTransferMessagesRestoreDone;

  /// Web path: features.dataTransfer.messages.bundleRestoreFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份還原失敗'**
  String get featuresDataTransferMessagesBundleRestoreFailed;

  /// Web path: features.dataTransfer.messages.dbExportDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料庫備份下載完成'**
  String get featuresDataTransferMessagesDbExportDone;

  /// Web path: features.dataTransfer.messages.dbExportFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料庫備份失敗'**
  String get featuresDataTransferMessagesDbExportFailed;

  /// Web path: features.dataTransfer.messages.dbRestoreDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料庫還原成功，請重新登入。'**
  String get featuresDataTransferMessagesDbRestoreDone;

  /// Web path: features.dataTransfer.messages.dbRestoreFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料庫還原失敗'**
  String get featuresDataTransferMessagesDbRestoreFailed;

  /// Web path: features.dataTransfer.messages.uploadedTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已上傳至 {bucket}/{key}'**
  String featuresDataTransferMessagesUploadedTo(Object bucket, Object key);

  /// Web path: features.dataTransfer.messages.megaBackupFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'MEGA S4 備份失敗'**
  String get featuresDataTransferMessagesMegaBackupFailed;

  /// Web path: features.dataTransfer.messages.requireOneField
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請至少填寫一個欄位'**
  String get featuresDataTransferMessagesRequireOneField;

  /// Web path: features.dataTransfer.messages.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定已儲存'**
  String get featuresDataTransferMessagesSaved;

  /// Web path: features.dataTransfer.messages.saveFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定儲存失敗'**
  String get featuresDataTransferMessagesSaveFailed;

  /// Web path: features.dataTransfer.bundle.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完整資料備份（含圖片）'**
  String get featuresDataTransferBundleTitle;

  /// Web path: features.dataTransfer.bundle.description1
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一鍵打包下載你個人的記帳資料（交易、帳戶、分類、標籤、發票、預算、固定收支、匯率、股票，以及交易憑證圖片）為單一 ZIP。不包含儲蓄目標、還款計畫、對帳紀錄與報表排程，需要時請管理員備份整個資料庫。'**
  String get featuresDataTransferBundleDescription1;

  /// Web path: features.dataTransfer.bundle.description2
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳同一份 ZIP 即可還原。'**
  String get featuresDataTransferBundleDescription2;

  /// Web path: features.dataTransfer.bundle.restorePrefix
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原採'**
  String get featuresDataTransferBundleRestorePrefix;

  /// Web path: features.dataTransfer.bundle.mergeMode
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'合併方式'**
  String get featuresDataTransferBundleMergeMode;

  /// Web path: features.dataTransfer.bundle.restoreMiddle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'：已存在的資料會自動略過，只補回缺少的；'**
  String get featuresDataTransferBundleRestoreMiddle;

  /// Web path: features.dataTransfer.bundle.noOverwrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不會刪除或覆蓋你現有的資料'**
  String get featuresDataTransferBundleNoOverwrite;

  /// Web path: features.dataTransfer.bundle.download
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載完整備份'**
  String get featuresDataTransferBundleDownload;

  /// Web path: features.dataTransfer.bundle.downloading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'打包下載中...'**
  String get featuresDataTransferBundleDownloading;

  /// Web path: features.dataTransfer.bundle.restore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳備份還原'**
  String get featuresDataTransferBundleRestore;

  /// Web path: features.dataTransfer.bundle.restoring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原中...'**
  String get featuresDataTransferBundleRestoring;

  /// Web path: features.dataTransfer.restic.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Restic 定期備份'**
  String get featuresDataTransferResticTitle;

  /// Web path: features.dataTransfer.restic.configurationNeeded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請在部署環境設定 MEGA S4 專用備份庫與 Restic 密語。'**
  String get featuresDataTransferResticConfigurationNeeded;

  /// Web path: features.dataTransfer.restic.lastResult
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次執行'**
  String get featuresDataTransferResticLastResult;

  /// Web path: features.dataTransfer.restic.lastSuccess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近成功快照'**
  String get featuresDataTransferResticLastSuccess;

  /// Web path: features.dataTransfer.restic.nextRun
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下次執行（臺北時間）'**
  String get featuresDataTransferResticNextRun;

  /// Web path: features.dataTransfer.restic.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'—'**
  String get featuresDataTransferResticNone;

  /// Web path: features.dataTransfer.restic.status.queued
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等待執行'**
  String get featuresDataTransferResticStatusQueued;

  /// Web path: features.dataTransfer.restic.status.running
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份中'**
  String get featuresDataTransferResticStatusRunning;

  /// Web path: features.dataTransfer.restic.status.success
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成功'**
  String get featuresDataTransferResticStatusSuccess;

  /// Web path: features.dataTransfer.restic.status.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'失敗'**
  String get featuresDataTransferResticStatusFailed;

  /// Web path: features.dataTransfer.restic.enabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用自動備份'**
  String get featuresDataTransferResticEnabled;

  /// Web path: features.dataTransfer.restic.interval
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份頻率（臺北時間）'**
  String get featuresDataTransferResticInterval;

  /// Web path: features.dataTransfer.restic.hours
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每 {count} 小時'**
  String featuresDataTransferResticHours(Object count);

  /// Web path: features.dataTransfer.restic.retention
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'保留天數'**
  String get featuresDataTransferResticRetention;

  /// Web path: features.dataTransfer.restic.minimum
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最低保留份數'**
  String get featuresDataTransferResticMinimum;

  /// Web path: features.dataTransfer.restic.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存備份條件'**
  String get featuresDataTransferResticSave;

  /// Web path: features.dataTransfer.restic.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已儲存備份條件。'**
  String get featuresDataTransferResticSaved;

  /// Web path: features.dataTransfer.restic.start
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'立即備份'**
  String get featuresDataTransferResticStart;

  /// Web path: features.dataTransfer.restic.enqueued
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已排入備份。'**
  String get featuresDataTransferResticEnqueued;

  /// Web path: features.dataTransfer.restic.knownGaps
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近成功的快照有 {count} 筆已知歷史缺件，詳情已寫入備份清單。'**
  String featuresDataTransferResticKnownGaps(Object count);

  /// Web path: features.dataTransfer.restic.maintenanceFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'快照已備份，清理或檢查備份庫時發生錯誤。'**
  String get featuresDataTransferResticMaintenanceFailed;

  /// Web path: features.dataTransfer.restic.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法取得 Restic 備份狀態。'**
  String get featuresDataTransferResticLoadFailed;

  /// Web path: features.dataTransfer.restic.loading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在載入備份狀態…'**
  String get featuresDataTransferResticLoading;

  /// Web path: features.dataTransfer.restic.requestFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份操作失敗，請查看容器日誌。'**
  String get featuresDataTransferResticRequestFailed;

  /// Web path: features.dataTransfer.restic.errors.database_connection_failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法使用 PostgreSQL 維護連線，請確認 DIRECT_URL 可連線並使用一般連線或 Session pooler。'**
  String get featuresDataTransferResticErrorsDatabase_connection_failed;

  /// Web path: features.dataTransfer.restic.errors.database_export_failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料庫匯出失敗，請檢查維護連線及匯出權限。'**
  String get featuresDataTransferResticErrorsDatabase_export_failed;

  /// Web path: features.dataTransfer.restic.errors.app_data_read_failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法完整讀取應用資料目錄。'**
  String get featuresDataTransferResticErrorsApp_data_read_failed;

  /// Web path: features.dataTransfer.restic.errors.attachment_missing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新發現的附件原檔缺失，這次快照未列為成功。'**
  String get featuresDataTransferResticErrorsAttachment_missing;

  /// Web path: features.dataTransfer.restic.errors.attachment_read_failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法讀取附件原檔，請檢查照片儲存設定。'**
  String get featuresDataTransferResticErrorsAttachment_read_failed;

  /// Web path: features.dataTransfer.restic.errors.attachment_size_changed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'附件大小與資料庫紀錄不符，請確認來源檔案是否在備份期間變更。'**
  String get featuresDataTransferResticErrorsAttachment_size_changed;

  /// Web path: features.dataTransfer.restic.errors.attachment_decryption_failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新發現的照片無法解密，請檢查應用金鑰。'**
  String get featuresDataTransferResticErrorsAttachment_decryption_failed;

  /// Web path: features.dataTransfer.restic.errors.invalid_known_gaps
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已知歷史缺件的部署設定格式錯誤。'**
  String get featuresDataTransferResticErrorsInvalid_known_gaps;

  /// Web path: features.dataTransfer.restic.errors.repository_unavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法完成 MEGA S4 備份庫操作。'**
  String get featuresDataTransferResticErrorsRepository_unavailable;

  /// Web path: features.dataTransfer.restic.errors.repository_locked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份庫正被其他工作鎖定。'**
  String get featuresDataTransferResticErrorsRepository_locked;

  /// Web path: features.dataTransfer.restic.errors.repository_credentials_invalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份庫密語不正確。'**
  String get featuresDataTransferResticErrorsRepository_credentials_invalid;

  /// Web path: features.dataTransfer.restic.errors.repository_not_initialized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'MEGA S4 的 Restic 備份庫尚未初始化。'**
  String get featuresDataTransferResticErrorsRepository_not_initialized;

  /// Web path: features.dataTransfer.restic.errors.restic_unavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'執行環境缺少 Restic。'**
  String get featuresDataTransferResticErrorsRestic_unavailable;

  /// Web path: features.dataTransfer.restic.errors.snapshot_incomplete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Restic 建立的快照不完整。'**
  String get featuresDataTransferResticErrorsSnapshot_incomplete;

  /// Web path: features.dataTransfer.restic.errors.snapshot_verification_failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'MEGA S4 上的快照或清單驗證失敗。'**
  String get featuresDataTransferResticErrorsSnapshot_verification_failed;

  /// Web path: features.dataTransfer.restic.errors.restore_in_progress
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料庫正在還原，請等還原完成後再備份。'**
  String get featuresDataTransferResticErrorsRestore_in_progress;

  /// Web path: features.dataTransfer.database.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料庫加密備份／還原'**
  String get featuresDataTransferDatabaseTitle;

  /// Web path: features.dataTransfer.database.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整庫備份會輸出為加密的 .apb 檔。還原支援 .apb 和舊版 AssetPilot .sql。'**
  String get featuresDataTransferDatabaseDescription;

  /// Web path: features.dataTransfer.database.signInAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'為了安全，下載、還原資料庫或更換雲端備份位置以前，要先重新登入。登入後會回到這裡。'**
  String get featuresDataTransferDatabaseSignInAgain;

  /// Web path: features.dataTransfer.database.download
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載加密備份'**
  String get featuresDataTransferDatabaseDownload;

  /// Web path: features.dataTransfer.database.downloading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載中...'**
  String get featuresDataTransferDatabaseDownloading;

  /// Web path: features.dataTransfer.database.restore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇備份還原'**
  String get featuresDataTransferDatabaseRestore;

  /// Web path: features.dataTransfer.database.restoring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原中...'**
  String get featuresDataTransferDatabaseRestoring;

  /// Web path: features.dataTransfer.database.passphraseLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份密語'**
  String get featuresDataTransferDatabasePassphraseLabel;

  /// Web path: features.dataTransfer.database.passphraseConfirmation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再次輸入密語'**
  String get featuresDataTransferDatabasePassphraseConfirmation;

  /// Web path: features.dataTransfer.database.passphraseHelp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請使用至少 16 個字元且不超過 1 KiB 的密語。還原時需要原密語，請與備份檔分開保管。'**
  String get featuresDataTransferDatabasePassphraseHelp;

  /// Web path: features.dataTransfer.database.passphraseMismatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'兩次輸入的密語不一致。'**
  String get featuresDataTransferDatabasePassphraseMismatch;

  /// Web path: features.dataTransfer.database.restoreHelp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原會取代目前的資料庫。'**
  String get featuresDataTransferDatabaseRestoreHelp;

  /// Web path: features.dataTransfer.database.legacyPassphraseHelp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請設定一組新密語，保護還原前建立的回復副本。'**
  String get featuresDataTransferDatabaseLegacyPassphraseHelp;

  /// Web path: features.dataTransfer.database.invalidBackup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇完整且支援的 AssetPilot .apb 或 .sql 備份檔。'**
  String get featuresDataTransferDatabaseInvalidBackup;

  /// Web path: features.dataTransfer.database.decryptFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法解密備份。請確認密語及檔案是否完整。'**
  String get featuresDataTransferDatabaseDecryptFailed;

  /// Web path: features.dataTransfer.database.uploadIncomplete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份未完整上傳。請確認檔案及部署的上傳大小限制。'**
  String get featuresDataTransferDatabaseUploadIncomplete;

  /// Web path: features.dataTransfer.database.restoreInProgress
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已有資料庫還原正在執行，請稍後再試。'**
  String get featuresDataTransferDatabaseRestoreInProgress;

  /// Web path: features.dataTransfer.database.uploadTooLarge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份大小超過上限。SQL 上限為 200 MiB，部署的上傳限制可能更低。'**
  String get featuresDataTransferDatabaseUploadTooLarge;

  /// Web path: features.dataTransfer.database.databaseTooLarge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前資料庫超過可備份的 SQL 大小或陳述式數量上限。'**
  String get featuresDataTransferDatabaseDatabaseTooLarge;

  /// Web path: features.dataTransfer.database.databaseResultTooLarge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料庫回傳的資料超過讀取緩衝區。請核對 POSTGRES_SYNC_RESULT_BUFFER_BYTES。'**
  String get featuresDataTransferDatabaseDatabaseResultTooLarge;

  /// Web path: features.dataTransfer.database.tooManyStatements
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份超過 50 萬條 SQL 陳述式的上限。'**
  String get featuresDataTransferDatabaseTooManyStatements;

  /// Web path: features.dataTransfer.database.snapshotFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法建立還原前的加密副本。請檢查備份目錄的權限及可用空間。'**
  String get featuresDataTransferDatabaseSnapshotFailed;

  /// Web path: features.dataTransfer.database.rolledBack
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原失敗，資料庫已回復至還原前的狀態。'**
  String get featuresDataTransferDatabaseRolledBack;

  /// Web path: features.dataTransfer.database.rollbackFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法自動回復。請用還原前的加密副本復原。'**
  String get featuresDataTransferDatabaseRollbackFailed;

  /// Web path: features.dataTransfer.database.snapshotLocation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原前的加密副本位於 {path}。'**
  String featuresDataTransferDatabaseSnapshotLocation(Object path);

  /// Web path: features.dataTransfer.mega.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'MEGA S4 雲端備份'**
  String get featuresDataTransferMegaTitle;

  /// Web path: features.dataTransfer.mega.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'將加密的 PostgreSQL 備份上傳至已設定的 MEGA S4 bucket。'**
  String get featuresDataTransferMegaDescription;

  /// Web path: features.dataTransfer.mega.state
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'狀態：'**
  String get featuresDataTransferMegaState;

  /// Web path: features.dataTransfer.mega.configured
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已設定'**
  String get featuresDataTransferMegaConfigured;

  /// Web path: features.dataTransfer.mega.notConfigured
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未完整設定'**
  String get featuresDataTransferMegaNotConfigured;

  /// Web path: features.dataTransfer.mega.bucket
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Bucket：'**
  String get featuresDataTransferMegaBucket;

  /// Web path: features.dataTransfer.mega.missing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'缺少環境變數：{items}'**
  String featuresDataTransferMegaMissing(Object items);

  /// Web path: features.dataTransfer.mega.upload
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳加密備份至 MEGA S4'**
  String get featuresDataTransferMegaUpload;

  /// Web path: features.dataTransfer.mega.uploading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳中...'**
  String get featuresDataTransferMegaUploading;

  /// Web path: features.dataTransfer.mega.configure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定'**
  String get featuresDataTransferMegaConfigure;

  /// Web path: features.dataTransfer.mega.cancelConfigure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'取消設定'**
  String get featuresDataTransferMegaCancelConfigure;

  /// Web path: features.dataTransfer.mega.formHelp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定寫入伺服器持久化設定檔，立即生效。金鑰欄位請重新輸入，不會預填。'**
  String get featuresDataTransferMegaFormHelp;

  /// Web path: features.dataTransfer.mega.bucketName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Bucket 名稱'**
  String get featuresDataTransferMegaBucketName;

  /// Web path: features.dataTransfer.mega.prefix
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Prefix（選填）'**
  String get featuresDataTransferMegaPrefix;

  /// Web path: features.dataTransfer.mega.endpoint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Endpoint（選填，留空自動推算）'**
  String get featuresDataTransferMegaEndpoint;

  /// Web path: features.dataTransfer.mega.saveSettings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存設定'**
  String get featuresDataTransferMegaSaveSettings;

  /// Web path: features.accounts.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶管理'**
  String get featuresAccountsTitle;

  /// Web path: features.accounts.typeLabels.securities
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'證券帳戶'**
  String get featuresAccountsTypeLabelsSecurities;

  /// Web path: features.accounts.typeLabels.bank
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'銀行帳戶'**
  String get featuresAccountsTypeLabelsBank;

  /// Web path: features.accounts.typeLabels.credit_card
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡'**
  String get featuresAccountsTypeLabelsCredit_card;

  /// Web path: features.accounts.typeLabels.cash
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金'**
  String get featuresAccountsTypeLabelsCash;

  /// Web path: features.accounts.typeLabels.virtual_wallet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'電子錢包'**
  String get featuresAccountsTypeLabelsVirtual_wallet;

  /// Web path: features.accounts.typeLabels.other
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他'**
  String get featuresAccountsTypeLabelsOther;

  /// Web path: features.accounts.totalAssets
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總資產'**
  String get featuresAccountsTotalAssets;

  /// Web path: features.accounts.creditOutstanding
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡待還總額'**
  String get featuresAccountsCreditOutstanding;

  /// Web path: features.accounts.addAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增帳戶'**
  String get featuresAccountsAddAccount;

  /// Web path: features.accounts.editAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯帳戶'**
  String get featuresAccountsEditAccount;

  /// Web path: features.accounts.newAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增帳戶'**
  String get featuresAccountsNewAccount;

  /// Web path: features.accounts.accountName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶名稱 *'**
  String get featuresAccountsAccountName;

  /// Web path: features.accounts.initialBalance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'初始餘額'**
  String get featuresAccountsInitialBalance;

  /// Web path: features.accounts.initialBalanceEdit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'初始餘額 / 目前設定'**
  String get featuresAccountsInitialBalanceEdit;

  /// Web path: features.accounts.linkedBank
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'所屬銀行'**
  String get featuresAccountsLinkedBank;

  /// Web path: features.accounts.ungrouped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不分組'**
  String get featuresAccountsUngrouped;

  /// Web path: features.accounts.overseasFeeRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'海外手續費率（%）'**
  String get featuresAccountsOverseasFeeRate;

  /// Web path: features.accounts.statementClosingDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結帳日（每月幾號，1~31）'**
  String get featuresAccountsStatementClosingDay;

  /// Web path: features.accounts.statementClosingDayPlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如 15，留空則不統計本期消費'**
  String get featuresAccountsStatementClosingDayPlaceholder;

  /// Web path: features.accounts.cardActive
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡啟用'**
  String get featuresAccountsCardActive;

  /// Web path: features.accounts.cardActiveHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用後才能記錄此卡的新消費'**
  String get featuresAccountsCardActiveHint;

  /// Web path: features.accounts.cardDisabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡已停用'**
  String get featuresAccountsCardDisabled;

  /// Web path: features.accounts.enableCard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用卡片'**
  String get featuresAccountsEnableCard;

  /// Web path: features.accounts.disableCard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'停用卡片'**
  String get featuresAccountsDisableCard;

  /// Web path: features.accounts.excludeFromTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不計入總資產'**
  String get featuresAccountsExcludeFromTotal;

  /// Web path: features.accounts.otherAccounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他帳戶'**
  String get featuresAccountsOtherAccounts;

  /// Web path: features.accounts.convertedTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'折算總額：{amount}'**
  String featuresAccountsConvertedTotal(Object amount);

  /// Web path: features.accounts.linkedBankLine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關聯銀行：{name}'**
  String featuresAccountsLinkedBankLine(Object name);

  /// Web path: features.accounts.overseasFeeRateLine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'海外手續費率：{rate}%'**
  String featuresAccountsOverseasFeeRateLine(Object rate);

  /// Web path: features.accounts.closingDayLine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月結帳日：{day} 號'**
  String featuresAccountsClosingDayLine(Object day);

  /// Web path: features.accounts.cycleSpending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本期消費：{amount}'**
  String featuresAccountsCycleSpending(Object amount);

  /// Web path: features.accounts.lastCycleBill
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上期帳單：'**
  String get featuresAccountsLastCycleBill;

  /// Web path: features.accounts.billSpending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'消費 {amount}'**
  String featuresAccountsBillSpending(Object amount);

  /// Web path: features.accounts.billPaid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已繳 {amount}'**
  String featuresAccountsBillPaid(Object amount);

  /// Web path: features.accounts.viewCycles
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看每期明細 ›'**
  String get featuresAccountsViewCycles;

  /// Web path: features.accounts.repayment.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡還款'**
  String get featuresAccountsRepaymentTitle;

  /// Web path: features.accounts.repayment.paymentAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'付款帳戶'**
  String get featuresAccountsRepaymentPaymentAccount;

  /// Web path: features.accounts.repayment.paymentDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款日期'**
  String get featuresAccountsRepaymentPaymentDate;

  /// Web path: features.accounts.repayment.noLinkedCards
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此付款帳戶目前沒有可還款的信用卡；請確認卡片已設定關聯銀行，且關聯的正是此付款帳戶'**
  String get featuresAccountsRepaymentNoLinkedCards;

  /// Web path: features.accounts.repayment.currentBalance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前餘額：{amount}'**
  String featuresAccountsRepaymentCurrentBalance(Object amount);

  /// Web path: features.accounts.repayment.repaymentAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款金額'**
  String get featuresAccountsRepaymentRepaymentAmount;

  /// Web path: features.accounts.repayment.confirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認還款'**
  String get featuresAccountsRepaymentConfirm;

  /// Web path: features.accounts.repayment.totalAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款總金額'**
  String get featuresAccountsRepaymentTotalAmount;

  /// Web path: features.accounts.repayment.totalAmountHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'以付款帳戶幣別輸入整數，系統依各卡欠款等比例分配'**
  String get featuresAccountsRepaymentTotalAmountHint;

  /// Web path: features.accounts.repayment.totalDebt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'應繳總額：{amount}'**
  String featuresAccountsRepaymentTotalDebt(Object amount);

  /// Web path: features.accounts.repayment.allocationPreviewTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分配預覽'**
  String get featuresAccountsRepaymentAllocationPreviewTitle;

  /// Web path: features.accounts.repayment.colCard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'卡片'**
  String get featuresAccountsRepaymentColCard;

  /// Web path: features.accounts.repayment.colAllocated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分配金額'**
  String get featuresAccountsRepaymentColAllocated;

  /// Web path: features.accounts.repayment.colBalanceAfter
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款後餘額'**
  String get featuresAccountsRepaymentColBalanceAfter;

  /// Web path: features.accounts.repayment.prepaidBadge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預繳'**
  String get featuresAccountsRepaymentPrepaidBadge;

  /// Web path: features.accounts.repayment.prepaidAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預繳 {amount}'**
  String featuresAccountsRepaymentPrepaidAmount(Object amount);

  /// Web path: features.accounts.repayment.resultTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款完成'**
  String get featuresAccountsRepaymentResultTitle;

  /// Web path: features.accounts.repayment.resultDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完成'**
  String get featuresAccountsRepaymentResultDone;

  /// Web path: features.accounts.deleteMessage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除此帳戶嗎？'**
  String get featuresAccountsDeleteMessage;

  /// Web path: features.accounts.cycles.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每期帳單明細'**
  String get featuresAccountsCyclesTitle;

  /// Web path: features.accounts.cycles.closingDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}　每月結帳日 {day} 號'**
  String featuresAccountsCyclesClosingDay(Object name, Object day);

  /// Web path: features.accounts.cycles.help
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「繳款」已對應回它所清償的帳單（結帳後下一期繳清的金額算回該期帳單）。'**
  String get featuresAccountsCyclesHelp;

  /// Web path: features.accounts.cycles.period
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期間'**
  String get featuresAccountsCyclesPeriod;

  /// Web path: features.accounts.cycles.spending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'消費'**
  String get featuresAccountsCyclesSpending;

  /// Web path: features.accounts.cycles.payment
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'實際繳款'**
  String get featuresAccountsCyclesPayment;

  /// Web path: features.accounts.cycles.current
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本期'**
  String get featuresAccountsCyclesCurrent;

  /// Web path: features.accounts.fx.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率管理'**
  String get featuresAccountsFxTitle;

  /// Web path: features.accounts.fx.autoUpdate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動更新匯率'**
  String get featuresAccountsFxAutoUpdate;

  /// Web path: features.accounts.fx.syncNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'立即同步'**
  String get featuresAccountsFxSyncNow;

  /// Web path: features.accounts.fx.syncing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同步中...'**
  String get featuresAccountsFxSyncing;

  /// Web path: features.accounts.fx.lastSynced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次同步：{date}'**
  String featuresAccountsFxLastSynced(Object date);

  /// Web path: features.accounts.fx.currency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別'**
  String get featuresAccountsFxCurrency;

  /// Web path: features.accounts.fx.unitToTwd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'1 單位 = TWD'**
  String get featuresAccountsFxUnitToTwd;

  /// Web path: features.accounts.fx.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未設定任何外幣匯率'**
  String get featuresAccountsFxEmpty;

  /// Web path: features.accounts.fx.currencyLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別（如 USD）'**
  String get featuresAccountsFxCurrencyLabel;

  /// Web path: features.accounts.fx.rateToTwd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對 TWD 匯率'**
  String get featuresAccountsFxRateToTwd;

  /// Web path: features.accounts.fx.addOrUpdate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增 / 更新'**
  String get featuresAccountsFxAddOrUpdate;

  /// Web path: features.accounts.messages.nameRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入帳戶名稱'**
  String get featuresAccountsMessagesNameRequired;

  /// Web path: features.accounts.messages.repaymentAccountRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇付款帳戶'**
  String get featuresAccountsMessagesRepaymentAccountRequired;

  /// Web path: features.accounts.messages.repaymentAmountRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請至少輸入一張信用卡的還款金額'**
  String get featuresAccountsMessagesRepaymentAmountRequired;

  /// Web path: features.accounts.messages.repaymentTotalAmountInvalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款總金額須為大於 0 的整數'**
  String get featuresAccountsMessagesRepaymentTotalAmountInvalid;

  /// Web path: features.accounts.messages.repaymentTotalAmountTooSmall
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額過小，至少需 {min} 才能讓每張卡都分配到'**
  String featuresAccountsMessagesRepaymentTotalAmountTooSmall(Object min);

  /// Web path: features.accounts.messages.currencyInvalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別格式錯誤（需為 3 碼英文字母）'**
  String get featuresAccountsMessagesCurrencyInvalid;

  /// Web path: features.accounts.messages.rateInvalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入有效匯率'**
  String get featuresAccountsMessagesRateInvalid;

  /// Web path: features.accounts.messages.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已儲存'**
  String get featuresAccountsMessagesSaved;

  /// Web path: features.accounts.messages.saveFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存失敗'**
  String get featuresAccountsMessagesSaveFailed;

  /// Web path: features.accounts.messages.deleteFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除失敗'**
  String get featuresAccountsMessagesDeleteFailed;

  /// Web path: features.accounts.messages.ratesUpdated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率已更新'**
  String get featuresAccountsMessagesRatesUpdated;

  /// Web path: features.accounts.messages.syncFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同步失敗'**
  String get featuresAccountsMessagesSyncFailed;

  /// Web path: features.accounts.messages.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入失敗'**
  String get featuresAccountsMessagesLoadFailed;

  /// Web path: features.transactions.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易記錄'**
  String get featuresTransactionsTitle;

  /// Web path: features.transactions.searchPlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋備註...'**
  String get featuresTransactionsSearchPlaceholder;

  /// Web path: features.transactions.allTypes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'所有類型'**
  String get featuresTransactionsAllTypes;

  /// Web path: features.transactions.allAccounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'所有帳戶'**
  String get featuresTransactionsAllAccounts;

  /// Web path: features.transactions.allCategories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'所有分類'**
  String get featuresTransactionsAllCategories;

  /// Web path: features.transactions.transfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉帳'**
  String get featuresTransactionsTransfer;

  /// Web path: features.transactions.future
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未來交易'**
  String get featuresTransactionsFuture;

  /// Web path: features.transactions.excludeTransfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'排除轉帳'**
  String get featuresTransactionsExcludeTransfer;

  /// Web path: features.transactions.parentAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}（全部）'**
  String featuresTransactionsParentAll(Object name);

  /// Web path: features.transactions.startDateTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始日期'**
  String get featuresTransactionsStartDateTitle;

  /// Web path: features.transactions.endDateTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束日期'**
  String get featuresTransactionsEndDateTitle;

  /// Web path: features.transactions.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增交易'**
  String get featuresTransactionsAdd;

  /// Web path: features.transactions.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯交易'**
  String get featuresTransactionsEdit;

  /// Web path: features.transactions.create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增交易'**
  String get featuresTransactionsCreate;

  /// Web path: features.transactions.accountTransfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶轉帳'**
  String get featuresTransactionsAccountTransfer;

  /// Web path: features.transactions.batchCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'批次改分類'**
  String get featuresTransactionsBatchCategory;

  /// Web path: features.transactions.batchDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'批次改日期'**
  String get featuresTransactionsBatchDate;

  /// Web path: features.transactions.deleteSelected
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除選取 ({count})'**
  String featuresTransactionsDeleteSelected(Object count);

  /// Web path: features.transactions.batchLimit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每批最多 {count} 筆。可先處理這一批，或取消勾選後重選。'**
  String featuresTransactionsBatchLimit(Object count);

  /// Web path: features.transactions.pageIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'當頁收入'**
  String get featuresTransactionsPageIncome;

  /// Web path: features.transactions.pageExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'當頁支出'**
  String get featuresTransactionsPageExpense;

  /// Web path: features.transactions.pageReportExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'當頁分類支出'**
  String get featuresTransactionsPageReportExpense;

  /// Web path: features.transactions.reportCategoryAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本分類計入 {amount}'**
  String featuresTransactionsReportCategoryAmount(Object amount);

  /// Web path: features.transactions.pageTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'當頁合計'**
  String get featuresTransactionsPageTotal;

  /// Web path: features.transactions.pageSummaryAria
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'當頁交易統計'**
  String get featuresTransactionsPageSummaryAria;

  /// Web path: features.transactions.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無符合條件的交易記錄'**
  String get featuresTransactionsEmpty;

  /// Web path: features.transactions.source
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'來源：{name}'**
  String featuresTransactionsSource(Object name);

  /// Web path: features.transactions.fxFee
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'國外刷卡手續費'**
  String get featuresTransactionsFxFee;

  /// Web path: features.transactions.aiCreated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AI 建立'**
  String get featuresTransactionsAiCreated;

  /// Web path: features.transactions.noteAiModified
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備註經 AI 修改'**
  String get featuresTransactionsNoteAiModified;

  /// Web path: features.transactions.restoreCreated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原建立'**
  String get featuresTransactionsRestoreCreated;

  /// Web path: features.transactions.restoreNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原備註'**
  String get featuresTransactionsRestoreNote;

  /// Web path: features.transactions.viewRepaymentAllocation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檢視還款分配'**
  String get featuresTransactionsViewRepaymentAllocation;

  /// Web path: features.transactions.repaymentSummaryTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款分配摘要'**
  String get featuresTransactionsRepaymentSummaryTitle;

  /// Web path: features.transactions.repaymentSummaryTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入總金額'**
  String get featuresTransactionsRepaymentSummaryTotal;

  /// Web path: features.transactions.repaymentSummaryStale
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此摘要已與現況不符'**
  String get featuresTransactionsRepaymentSummaryStale;

  /// Web path: features.transactions.repaymentSummaryStatusIntact
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一致'**
  String get featuresTransactionsRepaymentSummaryStatusIntact;

  /// Web path: features.transactions.repaymentSummaryStatusModified
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已修改'**
  String get featuresTransactionsRepaymentSummaryStatusModified;

  /// Web path: features.transactions.repaymentSummaryStatusDeleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除'**
  String get featuresTransactionsRepaymentSummaryStatusDeleted;

  /// Web path: features.transactions.restoreCreatedTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原 AI 建立的交易'**
  String get featuresTransactionsRestoreCreatedTitle;

  /// Web path: features.transactions.restoreCreatedMessage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原後這筆交易（含連動的轉帳或手續費交易）將被移除，且無法復原。確定要還原嗎？'**
  String get featuresTransactionsRestoreCreatedMessage;

  /// Web path: features.transactions.restoreNoteTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原備註'**
  String get featuresTransactionsRestoreNoteTitle;

  /// Web path: features.transactions.restoreNoteConfirmMessage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原後備註將復原為 AI 修改前的內容，且無法復原。確定要還原嗎？'**
  String get featuresTransactionsRestoreNoteConfirmMessage;

  /// Web path: features.transactions.restoreNoteCurrentLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前備註'**
  String get featuresTransactionsRestoreNoteCurrentLabel;

  /// Web path: features.transactions.restoreNotePreviewLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原後備註'**
  String get featuresTransactionsRestoreNotePreviewLabel;

  /// Web path: features.transactions.photoOne
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片 1'**
  String get featuresTransactionsPhotoOne;

  /// Web path: features.transactions.photoCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片 {count}'**
  String featuresTransactionsPhotoCount(Object count);

  /// Web path: features.transactions.dateRequiredLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期 *'**
  String get featuresTransactionsDateRequiredLabel;

  /// Web path: features.transactions.amountRequiredLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額 *'**
  String get featuresTransactionsAmountRequiredLabel;

  /// Web path: features.transactions.fxRateLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率（1 {currency} = ? TWD）'**
  String featuresTransactionsFxRateLabel(Object currency);

  /// Web path: features.transactions.fxRatePlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'留空則使用系統匯率'**
  String get featuresTransactionsFxRatePlaceholder;

  /// Web path: features.transactions.latestRateLoading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢最新匯率中...'**
  String get featuresTransactionsLatestRateLoading;

  /// Web path: features.transactions.fxFeePlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'留空則由系統依卡片費率自動計算'**
  String get featuresTransactionsFxFeePlaceholder;

  /// Web path: features.transactions.fxFeeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'卡片海外手續費率 {rate}%{suggestion}'**
  String featuresTransactionsFxFeeHint(Object rate, Object suggestion);

  /// Web path: features.transactions.fxFeeSuggestion
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'，建議值 NT\$ {amount}'**
  String featuresTransactionsFxFeeSuggestion(Object amount);

  /// Web path: features.transactions.photos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片'**
  String get featuresTransactionsPhotos;

  /// Web path: features.transactions.loadingPhotos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入照片中...'**
  String get featuresTransactionsLoadingPhotos;

  /// Web path: features.transactions.takePhoto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拍照'**
  String get featuresTransactionsTakePhoto;

  /// Web path: features.transactions.chooseImage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇圖片'**
  String get featuresTransactionsChooseImage;

  /// Web path: features.transactions.photoHelp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手機可直接拍照或從相簿選圖。最多 5 張，每張上限 {maxMb} MB。'**
  String featuresTransactionsPhotoHelp(Object maxMb);

  /// Web path: features.transactions.newPhotos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增照片 {count}'**
  String featuresTransactionsNewPhotos(Object count);

  /// Web path: features.transactions.remove
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除'**
  String get featuresTransactionsRemove;

  /// Web path: features.transactions.choosePhoto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇照片'**
  String get featuresTransactionsChoosePhoto;

  /// Web path: features.transactions.transferOut
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉出帳戶 *'**
  String get featuresTransactionsTransferOut;

  /// Web path: features.transactions.transferIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉入帳戶 *'**
  String get featuresTransactionsTransferIn;

  /// Web path: features.transactions.selectPlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇'**
  String get featuresTransactionsSelectPlaceholder;

  /// Web path: features.transactions.creating
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立中...'**
  String get featuresTransactionsCreating;

  /// Web path: features.transactions.confirmTransfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認轉帳'**
  String get featuresTransactionsConfirmTransfer;

  /// Web path: features.transactions.batchCategoryTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'批次變更分類'**
  String get featuresTransactionsBatchCategoryTitle;

  /// Web path: features.transactions.batchDateTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'批次變更日期'**
  String get featuresTransactionsBatchDateTitle;

  /// Web path: features.transactions.newCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新分類'**
  String get featuresTransactionsNewCategory;

  /// Web path: features.transactions.newDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新日期'**
  String get featuresTransactionsNewDate;

  /// Web path: features.transactions.applyTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'套用到 {count} 筆'**
  String featuresTransactionsApplyTo(Object count);

  /// Web path: features.transactions.deleteMessage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除這筆交易記錄嗎？此操作無法復原。'**
  String get featuresTransactionsDeleteMessage;

  /// Web path: features.transactions.batchDeleteConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除選取的 {count} 筆交易嗎？'**
  String featuresTransactionsBatchDeleteConfirm(Object count);

  /// Web path: features.transactions.updatedWithWarning
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易已更新，但{message}'**
  String featuresTransactionsUpdatedWithWarning(Object message);

  /// Web path: features.transactions.createdWithWarning
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易已建立，但{message}'**
  String featuresTransactionsCreatedWithWarning(Object message);

  /// Web path: features.transactions.messages.editTransferBlocked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉帳交易請改用刪除後重建'**
  String get featuresTransactionsMessagesEditTransferBlocked;

  /// Web path: features.transactions.messages.editFxFeeBlocked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'國外刷卡手續費為自動產生，請編輯對應的國外交易（修改後手續費會自動同步）'**
  String get featuresTransactionsMessagesEditFxFeeBlocked;

  /// Web path: features.transactions.messages.photoUploadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片上傳失敗'**
  String get featuresTransactionsMessagesPhotoUploadFailed;

  /// Web path: features.transactions.messages.dateRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇日期'**
  String get featuresTransactionsMessagesDateRequired;

  /// Web path: features.transactions.messages.amountRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入有效金額'**
  String get featuresTransactionsMessagesAmountRequired;

  /// Web path: features.transactions.messages.transferAccountsRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇轉出與轉入帳戶'**
  String get featuresTransactionsMessagesTransferAccountsRequired;

  /// Web path: features.transactions.messages.transferSameAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉出與轉入帳戶不可相同'**
  String get featuresTransactionsMessagesTransferSameAccount;

  /// Web path: features.transactions.typeLabels.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入'**
  String get featuresTransactionsTypeLabelsIncome;

  /// Web path: features.transactions.typeLabels.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出'**
  String get featuresTransactionsTypeLabelsExpense;

  /// Web path: features.transactions.typeLabels.transfer_in
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉入'**
  String get featuresTransactionsTypeLabelsTransfer_in;

  /// Web path: features.transactions.typeLabels.transfer_out
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉出'**
  String get featuresTransactionsTypeLabelsTransfer_out;

  /// Web path: features.stocks.tabs.portfolio
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'持股總覽'**
  String get featuresStocksTabsPortfolio;

  /// Web path: features.stocks.tabs.transactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易紀錄'**
  String get featuresStocksTabsTransactions;

  /// Web path: features.stocks.tabs.dividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利紀錄'**
  String get featuresStocksTabsDividends;

  /// Web path: features.stocks.tabs.realized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'實現損益'**
  String get featuresStocksTabsRealized;

  /// Web path: features.stocks.tabs.settings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易設定'**
  String get featuresStocksTabsSettings;

  /// Web path: features.stocks.common.stockLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票'**
  String get featuresStocksCommonStockLabel;

  /// Web path: features.stocks.common.market
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'市場'**
  String get featuresStocksCommonMarket;

  /// Web path: features.stocks.common.marketTaiwan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'台股'**
  String get featuresStocksCommonMarketTaiwan;

  /// Web path: features.stocks.common.marketUs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'美股'**
  String get featuresStocksCommonMarketUs;

  /// Web path: features.stocks.common.stockRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票 *'**
  String get featuresStocksCommonStockRequired;

  /// Web path: features.stocks.common.stockType.stock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票'**
  String get featuresStocksCommonStockTypeStock;

  /// Web path: features.stocks.common.stockType.etf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'ETF'**
  String get featuresStocksCommonStockTypeEtf;

  /// Web path: features.stocks.common.stockType.warrant
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'權證'**
  String get featuresStocksCommonStockTypeWarrant;

  /// Web path: features.stocks.common.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get featuresStocksCommonDate;

  /// Web path: features.stocks.common.shares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股數'**
  String get featuresStocksCommonShares;

  /// Web path: features.stocks.common.price
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'價格'**
  String get featuresStocksCommonPrice;

  /// Web path: features.stocks.common.total
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'合計'**
  String get featuresStocksCommonTotal;

  /// Web path: features.stocks.common.returnRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'報酬率'**
  String get featuresStocksCommonReturnRate;

  /// Web path: features.stocks.common.overallReturnRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整體報酬率'**
  String get featuresStocksCommonOverallReturnRate;

  /// Web path: features.stocks.common.estimatedPL
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預估損益'**
  String get featuresStocksCommonEstimatedPL;

  /// Web path: features.stocks.common.realizedPL
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'實現損益'**
  String get featuresStocksCommonRealizedPL;

  /// Web path: features.stocks.common.totalRealizedPL
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總實現損益'**
  String get featuresStocksCommonTotalRealizedPL;

  /// Web path: features.stocks.common.yearRealizedPL
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年實現損益'**
  String get featuresStocksCommonYearRealizedPL;

  /// Web path: features.stocks.common.realizedCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已實現筆數'**
  String get featuresStocksCommonRealizedCount;

  /// Web path: features.stocks.common.recordsCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆'**
  String featuresStocksCommonRecordsCount(Object count);

  /// Web path: features.stocks.common.sellAverage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出均價'**
  String get featuresStocksCommonSellAverage;

  /// Web path: features.stocks.common.costAverage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成本均價'**
  String get featuresStocksCommonCostAverage;

  /// Web path: features.stocks.common.feeAndTax
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費+稅'**
  String get featuresStocksCommonFeeAndTax;

  /// Web path: features.stocks.common.cashDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金股利'**
  String get featuresStocksCommonCashDividend;

  /// Web path: features.stocks.common.stockDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票股利'**
  String get featuresStocksCommonStockDividend;

  /// Web path: features.stocks.common.stockSymbol
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票代碼 *'**
  String get featuresStocksCommonStockSymbol;

  /// Web path: features.stocks.common.stockName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票名稱'**
  String get featuresStocksCommonStockName;

  /// Web path: features.stocks.common.searching
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢中...'**
  String get featuresStocksCommonSearching;

  /// Web path: features.stocks.common.cancelAccounting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'— 不入帳（純股票股利）—'**
  String get featuresStocksCommonCancelAccounting;

  /// Web path: features.stocks.common.autoCalculate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動計算'**
  String get featuresStocksCommonAutoCalculate;

  /// Web path: features.stocks.common.buy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'買進'**
  String get featuresStocksCommonBuy;

  /// Web path: features.stocks.common.sell
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出'**
  String get featuresStocksCommonSell;

  /// Web path: features.stocks.portfolio.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'持股總覽'**
  String get featuresStocksPortfolioTitle;

  /// Web path: features.stocks.portfolio.totalMarketValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票總市值'**
  String get featuresStocksPortfolioTotalMarketValue;

  /// Web path: features.stocks.portfolio.totalCost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總投入成本'**
  String get featuresStocksPortfolioTotalCost;

  /// Web path: features.stocks.portfolio.totalDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'累計股利'**
  String get featuresStocksPortfolioTotalDividend;

  /// Web path: features.stocks.portfolio.addStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增股票'**
  String get featuresStocksPortfolioAddStock;

  /// Web path: features.stocks.portfolio.editStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯股票'**
  String get featuresStocksPortfolioEditStock;

  /// Web path: features.stocks.portfolio.newStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增股票'**
  String get featuresStocksPortfolioNewStock;

  /// Web path: features.stocks.portfolio.updatePrices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新股價'**
  String get featuresStocksPortfolioUpdatePrices;

  /// Web path: features.stocks.portfolio.batchUpdate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'批次自動更新'**
  String get featuresStocksPortfolioBatchUpdate;

  /// Web path: features.stocks.portfolio.updating
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新中...'**
  String get featuresStocksPortfolioUpdating;

  /// Web path: features.stocks.portfolio.priceModalDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'台股由 TWSE 查詢，美股由 Yahoo Finance 查詢；查價失敗時不會覆蓋原有價格。'**
  String get featuresStocksPortfolioPriceModalDescription;

  /// Web path: features.stocks.portfolio.priceResult
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新完成：{updated} 支成功。'**
  String featuresStocksPortfolioPriceResult(Object updated);

  /// Web path: features.stocks.portfolio.priceResultWithFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新完成：{updated} 支成功，{failed} 支失敗。'**
  String featuresStocksPortfolioPriceResultWithFailed(
    Object updated,
    Object failed,
  );

  /// Web path: features.stocks.portfolio.browserQuoteUnavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'瀏覽器端無法取得台灣證交所行情資料'**
  String get featuresStocksPortfolioBrowserQuoteUnavailable;

  /// Web path: features.stocks.portfolio.heldShares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'持有股數'**
  String get featuresStocksPortfolioHeldShares;

  /// Web path: features.stocks.portfolio.shareUnit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 股'**
  String featuresStocksPortfolioShareUnit(Object count);

  /// Web path: features.stocks.portfolio.currentPrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前股價'**
  String get featuresStocksPortfolioCurrentPrice;

  /// Web path: features.stocks.portfolio.historyChart
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'歷史 K 線'**
  String get featuresStocksPortfolioHistoryChart;

  /// Web path: features.stocks.portfolio.intervalDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日'**
  String get featuresStocksPortfolioIntervalDay;

  /// Web path: features.stocks.portfolio.intervalWeek
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'週'**
  String get featuresStocksPortfolioIntervalWeek;

  /// Web path: features.stocks.portfolio.intervalMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'月'**
  String get featuresStocksPortfolioIntervalMonth;

  /// Web path: features.stocks.portfolio.chartInterval
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'K 線週期'**
  String get featuresStocksPortfolioChartInterval;

  /// Web path: features.stocks.portfolio.chartLoading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入歷史股價中...'**
  String get featuresStocksPortfolioChartLoading;

  /// Web path: features.stocks.portfolio.chartNoData
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此期間沒有歷史股價資料'**
  String get featuresStocksPortfolioChartNoData;

  /// Web path: features.stocks.portfolio.chartUnavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'歷史股價暫時無法取得，請稍後再試。'**
  String get featuresStocksPortfolioChartUnavailable;

  /// Web path: features.stocks.portfolio.chartOpen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開盤'**
  String get featuresStocksPortfolioChartOpen;

  /// Web path: features.stocks.portfolio.chartHigh
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最高'**
  String get featuresStocksPortfolioChartHigh;

  /// Web path: features.stocks.portfolio.chartLow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最低'**
  String get featuresStocksPortfolioChartLow;

  /// Web path: features.stocks.portfolio.chartClose
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收盤'**
  String get featuresStocksPortfolioChartClose;

  /// Web path: features.stocks.portfolio.chartBuy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'買進'**
  String get featuresStocksPortfolioChartBuy;

  /// Web path: features.stocks.portfolio.chartSell
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出'**
  String get featuresStocksPortfolioChartSell;

  /// Web path: features.stocks.portfolio.chartRising
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收漲'**
  String get featuresStocksPortfolioChartRising;

  /// Web path: features.stocks.portfolio.chartFalling
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收跌'**
  String get featuresStocksPortfolioChartFalling;

  /// Web path: features.stocks.portfolio.marketValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'市值'**
  String get featuresStocksPortfolioMarketValue;

  /// Web path: features.stocks.portfolio.dividendMonths
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'配息月份：{months}'**
  String featuresStocksPortfolioDividendMonths(Object months);

  /// Web path: features.stocks.portfolio.dividendMonthsEmpty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無配息紀錄'**
  String get featuresStocksPortfolioDividendMonthsEmpty;

  /// Web path: features.stocks.portfolio.messages.symbolRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入股票代碼'**
  String get featuresStocksPortfolioMessagesSymbolRequired;

  /// Web path: features.stocks.transactions.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票交易紀錄'**
  String get featuresStocksTransactionsTitle;

  /// Web path: features.stocks.transactions.addTransaction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增交易'**
  String get featuresStocksTransactionsAddTransaction;

  /// Web path: features.stocks.transactions.editTransaction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯交易'**
  String get featuresStocksTransactionsEditTransaction;

  /// Web path: features.stocks.transactions.newTransaction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增交易'**
  String get featuresStocksTransactionsNewTransaction;

  /// Web path: features.stocks.transactions.typeLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'類型'**
  String get featuresStocksTransactionsTypeLabel;

  /// Web path: features.stocks.transactions.dateLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期 *'**
  String get featuresStocksTransactionsDateLabel;

  /// Web path: features.stocks.transactions.sharesLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股數 *'**
  String get featuresStocksTransactionsSharesLabel;

  /// Web path: features.stocks.transactions.priceLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'單價 *'**
  String get featuresStocksTransactionsPriceLabel;

  /// Web path: features.stocks.transactions.feeLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費'**
  String get featuresStocksTransactionsFeeLabel;

  /// Web path: features.stocks.transactions.taxLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易稅'**
  String get featuresStocksTransactionsTaxLabel;

  /// Web path: features.stocks.transactions.deleteMessage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除此交易記錄嗎？'**
  String get featuresStocksTransactionsDeleteMessage;

  /// Web path: features.stocks.transactions.messages.stockRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇股票'**
  String get featuresStocksTransactionsMessagesStockRequired;

  /// Web path: features.stocks.transactions.messages.sharesRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入有效股數'**
  String get featuresStocksTransactionsMessagesSharesRequired;

  /// Web path: features.stocks.transactions.messages.priceRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入有效價格'**
  String get featuresStocksTransactionsMessagesPriceRequired;

  /// Web path: features.stocks.transactions.dayTradeLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現股當沖（稅率減半）'**
  String get featuresStocksTransactionsDayTradeLabel;

  /// Web path: features.stocks.transactions.dayTradeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同一帳戶同日現款買進與現券賣出同種類同數量，賣出證交稅依證交稅條例第 2 條之 2 以 0.15% 計算。'**
  String get featuresStocksTransactionsDayTradeHint;

  /// Web path: features.stocks.transactions.dayTradeBadge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'當沖'**
  String get featuresStocksTransactionsDayTradeBadge;

  /// Web path: features.stocks.dividends.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利紀錄'**
  String get featuresStocksDividendsTitle;

  /// Web path: features.stocks.dividends.addDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增股利'**
  String get featuresStocksDividendsAddDividend;

  /// Web path: features.stocks.dividends.editDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯股利'**
  String get featuresStocksDividendsEditDividend;

  /// Web path: features.stocks.dividends.newDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增股利'**
  String get featuresStocksDividendsNewDividend;

  /// Web path: features.stocks.dividends.syncExDividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同步除權息'**
  String get featuresStocksDividendsSyncExDividends;

  /// Web path: features.stocks.dividends.syncDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'依照您的持股紀錄，自動同步台股 TWSE 與美股 Yahoo Finance 的現金股利資料。'**
  String get featuresStocksDividendsSyncDescription;

  /// Web path: features.stocks.dividends.syncStart
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始同步'**
  String get featuresStocksDividendsSyncStart;

  /// Web path: features.stocks.dividends.syncing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同步中...'**
  String get featuresStocksDividendsSyncing;

  /// Web path: features.stocks.dividends.syncResult
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增 {synced} 筆，跳過 {skipped} 筆。'**
  String featuresStocksDividendsSyncResult(Object synced, Object skipped);

  /// Web path: features.stocks.dividends.syncResultWithFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增 {synced} 筆，跳過 {skipped} 筆，其中 {failed} 筆需要確認。'**
  String featuresStocksDividendsSyncResultWithFailed(
    Object synced,
    Object skipped,
    Object failed,
  );

  /// Web path: features.stocks.dividends.syncIssuesTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需要確認的項目'**
  String get featuresStocksDividendsSyncIssuesTitle;

  /// Web path: features.stocks.dividends.syncIssuesExpand
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示全部 {count} 項'**
  String featuresStocksDividendsSyncIssuesExpand(Object count);

  /// Web path: features.stocks.dividends.syncIssuesCollapse
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收合'**
  String get featuresStocksDividendsSyncIssuesCollapse;

  /// Web path: features.stocks.dividends.cashDividendLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金股利 (NT\$)'**
  String get featuresStocksDividendsCashDividendLabel;

  /// Web path: features.stocks.dividends.stockDividendLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票股利 (股)'**
  String get featuresStocksDividendsStockDividendLabel;

  /// Web path: features.stocks.dividends.depositAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'入款帳戶'**
  String get featuresStocksDividendsDepositAccount;

  /// Web path: features.stocks.dividends.deleteMessage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除此股利記錄嗎？'**
  String get featuresStocksDividendsDeleteMessage;

  /// Web path: features.stocks.dividends.messages.stockRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇股票'**
  String get featuresStocksDividendsMessagesStockRequired;

  /// Web path: features.stocks.dividends.messages.dividendRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入現金股利或股票股利'**
  String get featuresStocksDividendsMessagesDividendRequired;

  /// Web path: features.stocks.dividends.reinvestLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利再投資（DRIP）'**
  String get featuresStocksDividendsReinvestLabel;

  /// Web path: features.stocks.dividends.reinvestHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'以現金股利再買入同一標的，系統會自動產生一筆買進紀錄並計入 FIFO 成本基礎。'**
  String get featuresStocksDividendsReinvestHint;

  /// Web path: features.stocks.dividends.reinvestSharesLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再投資股數'**
  String get featuresStocksDividendsReinvestSharesLabel;

  /// Web path: features.stocks.dividends.reinvestPriceLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再投資每股價格'**
  String get featuresStocksDividendsReinvestPriceLabel;

  /// Web path: features.stocks.dividends.reinvestBadge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再投資'**
  String get featuresStocksDividendsReinvestBadge;

  /// Web path: features.stocks.realized.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'實現損益'**
  String get featuresStocksRealizedTitle;

  /// Web path: features.stocks.settings.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易設定'**
  String get featuresStocksSettingsTitle;

  /// Web path: features.stocks.settings.feeTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費 / 交易稅設定'**
  String get featuresStocksSettingsFeeTitle;

  /// Web path: features.stocks.settings.feeRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費率'**
  String get featuresStocksSettingsFeeRate;

  /// Web path: features.stocks.settings.feeDiscount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'折扣 (0~1)'**
  String get featuresStocksSettingsFeeDiscount;

  /// Web path: features.stocks.settings.feeMinLot
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最低手續費（整股）'**
  String get featuresStocksSettingsFeeMinLot;

  /// Web path: features.stocks.settings.feeMinOdd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最低手續費（零股）'**
  String get featuresStocksSettingsFeeMinOdd;

  /// Web path: features.stocks.settings.sellTaxRateStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出稅率（股票）'**
  String get featuresStocksSettingsSellTaxRateStock;

  /// Web path: features.stocks.settings.sellTaxRateEtf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出稅率（ETF）'**
  String get featuresStocksSettingsSellTaxRateEtf;

  /// Web path: features.stocks.settings.sellTaxRateWarrant
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出稅率（權證）'**
  String get featuresStocksSettingsSellTaxRateWarrant;

  /// Web path: features.stocks.settings.sellTaxMin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最低交易稅'**
  String get featuresStocksSettingsSellTaxMin;

  /// Web path: features.stocks.settings.saveSettings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存設定'**
  String get featuresStocksSettingsSaveSettings;

  /// Web path: features.stocks.settings.stockStatusTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票狀態管理'**
  String get featuresStocksSettingsStockStatusTitle;

  /// Web path: features.stocks.settings.currentPrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前價格'**
  String get featuresStocksSettingsCurrentPrice;

  /// Web path: features.stocks.settings.normalTracking
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正常追蹤'**
  String get featuresStocksSettingsNormalTracking;

  /// Web path: features.stocks.settings.delisted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已下市'**
  String get featuresStocksSettingsDelisted;

  /// Web path: features.stocks.settings.restoreTracking
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'恢復追蹤'**
  String get featuresStocksSettingsRestoreTracking;

  /// Web path: features.stocks.settings.markDelisted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標記下市'**
  String get featuresStocksSettingsMarkDelisted;

  /// Web path: features.stocks.settings.recurringTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票定期定額'**
  String get featuresStocksSettingsRecurringTitle;

  /// Web path: features.stocks.settings.addRecurringShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增'**
  String get featuresStocksSettingsAddRecurringShort;

  /// Web path: features.stocks.settings.editRecurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯定期定額'**
  String get featuresStocksSettingsEditRecurring;

  /// Web path: features.stocks.settings.newRecurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增定期定額'**
  String get featuresStocksSettingsNewRecurring;

  /// Web path: features.stocks.settings.recurringAmountLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額 (NT\$) *'**
  String get featuresStocksSettingsRecurringAmountLabel;

  /// Web path: features.stocks.settings.frequency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'頻率'**
  String get featuresStocksSettingsFrequency;

  /// Web path: features.stocks.settings.startDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'起始日期'**
  String get featuresStocksSettingsStartDate;

  /// Web path: features.stocks.settings.lastGenerated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次產生'**
  String get featuresStocksSettingsLastGenerated;

  /// Web path: features.stocks.settings.lastBought
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次買進'**
  String get featuresStocksSettingsLastBought;

  /// Web path: features.stocks.settings.stopReasons.account
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'扣款帳戶已經刪除，所以沒有買進。請編輯這個計畫，重新選擇帳戶。'**
  String get featuresStocksSettingsStopReasonsAccount;

  /// Web path: features.stocks.settings.stopReasons.waiting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'停在 {date} 這一期，還沒有取得股價：可能是連假還沒開市，或暫時連不上資料來源。會自動再試，不用重新設定。'**
  String featuresStocksSettingsStopReasonsWaiting(Object date);

  /// Web path: features.stocks.settings.stopReasons.amount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從 {date} 這一期起沒有買進：每期金額不夠買一股。請提高金額。'**
  String featuresStocksSettingsStopReasonsAmount(Object date);

  /// Web path: features.stocks.settings.stopReasons.skipped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date} 這一期沒有買進：當天這檔股票沒有成交（例如停牌），或計畫那時是暫停的。不會補買。'**
  String featuresStocksSettingsStopReasonsSkipped(Object date);

  /// Web path: features.stocks.settings.stopReasons.noPrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從 {date} 這一期起連續幾期都沒有買進：這檔股票可能停牌、下市或代號有誤，或計畫那時是暫停的。恢復交易後會自動繼續；不想繼續請按暫停。'**
  String featuresStocksSettingsStopReasonsNoPrice(Object date);

  /// Web path: features.stocks.settings.active
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用中'**
  String get featuresStocksSettingsActive;

  /// Web path: features.stocks.settings.inactive
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已停用'**
  String get featuresStocksSettingsInactive;

  /// Web path: features.stocks.settings.deleteRecurringConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除此定期定額設定嗎？'**
  String get featuresStocksSettingsDeleteRecurringConfirm;

  /// Web path: features.stocks.settings.frequencyLabels.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每日'**
  String get featuresStocksSettingsFrequencyLabelsDaily;

  /// Web path: features.stocks.settings.frequencyLabels.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每週'**
  String get featuresStocksSettingsFrequencyLabelsWeekly;

  /// Web path: features.stocks.settings.frequencyLabels.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月'**
  String get featuresStocksSettingsFrequencyLabelsMonthly;

  /// Web path: features.stocks.settings.frequencyLabels.yearly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每年'**
  String get featuresStocksSettingsFrequencyLabelsYearly;

  /// Web path: features.stocks.settings.messages.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定已儲存'**
  String get featuresStocksSettingsMessagesSaved;

  /// Web path: features.stocks.settings.messages.saveFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存失敗：{message}'**
  String featuresStocksSettingsMessagesSaveFailed(Object message);

  /// Web path: features.stocks.settings.messages.stockRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇股票'**
  String get featuresStocksSettingsMessagesStockRequired;

  /// Web path: features.stocks.settings.messages.amountRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入有效金額'**
  String get featuresStocksSettingsMessagesAmountRequired;

  /// Web path: features.stocks.settings.messages.stockStatusUpdated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{symbol} 已{status}'**
  String featuresStocksSettingsMessagesStockStatusUpdated(
    Object symbol,
    Object status,
  );

  /// Web path: features.stocks.settings.messages.restoredStatus
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'恢復為正常追蹤'**
  String get featuresStocksSettingsMessagesRestoredStatus;

  /// Web path: features.stocks.settings.messages.delistedStatus
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標記為下市'**
  String get featuresStocksSettingsMessagesDelistedStatus;

  /// Web path: features.stocks.settings.messages.delistedUpdateFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新下市狀態失敗'**
  String get featuresStocksSettingsMessagesDelistedUpdateFailed;

  /// Web path: notifications.brand
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AssetPilot'**
  String get notificationsBrand;

  /// Web path: notifications.reportType.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每日收支報表'**
  String get notificationsReportTypeDaily;

  /// Web path: notifications.reportType.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每週收支報表'**
  String get notificationsReportTypeWeekly;

  /// Web path: notifications.reportType.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月收支報表'**
  String get notificationsReportTypeMonthly;

  /// Web path: notifications.subject.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每日收支報表｜{date}（週{weekday}）'**
  String notificationsSubjectDaily(Object date, Object weekday);

  /// Web path: notifications.subject.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每週收支報表｜{start} ~ {end}'**
  String notificationsSubjectWeekly(Object start, Object end);

  /// Web path: notifications.subject.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月收支報表｜{month}'**
  String notificationsSubjectMonthly(Object month);

  /// Web path: notifications.headerTitle.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}，{date}（週{weekday}）的收支'**
  String notificationsHeaderTitleDaily(
    Object name,
    Object date,
    Object weekday,
  );

  /// Web path: notifications.headerTitle.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}，{start} ~ {end} 的收支'**
  String notificationsHeaderTitleWeekly(Object name, Object start, Object end);

  /// Web path: notifications.headerTitle.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}，{month} 月的收支'**
  String notificationsHeaderTitleMonthly(Object name, Object month);

  /// Web path: notifications.headerMeta.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'📅 報表日 {date}　·　寄送日 {sendDate}'**
  String notificationsHeaderMetaDaily(Object date, Object sendDate);

  /// Web path: notifications.headerMeta.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'📅 報表區間 {start} ~ {end}　·　寄送日 {sendDate}'**
  String notificationsHeaderMetaWeekly(
    Object start,
    Object end,
    Object sendDate,
  );

  /// Web path: notifications.headerMeta.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'📅 報表月 {month}　·　寄送日 {sendDate}'**
  String notificationsHeaderMetaMonthly(Object month, Object sendDate);

  /// Web path: notifications.banner.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'統計昨日（{date} 週{weekday}）整日收支，今日（{sendDate}）寄出'**
  String notificationsBannerDaily(Object date, Object weekday, Object sendDate);

  /// Web path: notifications.banner.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'統計過去 7 日（{start} ~ {end}，共 7 天）收支，今日（{sendDate}）寄出'**
  String notificationsBannerWeekly(Object start, Object end, Object sendDate);

  /// Web path: notifications.banner.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'統計上月（{month}，{start} ~ {end}）整月收支，本月（{sendDate}）寄出'**
  String notificationsBannerMonthly(
    Object month,
    Object start,
    Object end,
    Object sendDate,
  );

  /// Web path: notifications.lead.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'昨日'**
  String get notificationsLeadDaily;

  /// Web path: notifications.lead.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本週'**
  String get notificationsLeadWeekly;

  /// Web path: notifications.lead.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上月'**
  String get notificationsLeadMonthly;

  /// Web path: notifications.kpi.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{lead}收入'**
  String notificationsKpiIncome(Object lead);

  /// Web path: notifications.kpi.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{lead}支出'**
  String notificationsKpiExpense(Object lead);

  /// Web path: notifications.kpi.net
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{lead}淨額'**
  String notificationsKpiNet(Object lead);

  /// Web path: notifications.compareLabel.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對比前日'**
  String get notificationsCompareLabelDaily;

  /// Web path: notifications.compareLabel.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對比上週'**
  String get notificationsCompareLabelWeekly;

  /// Web path: notifications.compareLabel.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對比上月'**
  String get notificationsCompareLabelMonthly;

  /// Web path: notifications.periodLabel.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'昨日（{date}）'**
  String notificationsPeriodLabelDaily(Object date);

  /// Web path: notifications.periodLabel.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'過去 7 日（{start} ~ {end}）'**
  String notificationsPeriodLabelWeekly(Object start, Object end);

  /// Web path: notifications.periodLabel.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上月（{month}）'**
  String notificationsPeriodLabelMonthly(Object month);

  /// Web path: notifications.sections.balance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶餘額'**
  String get notificationsSectionsBalance;

  /// Web path: notifications.sections.topCategories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月支出 Top 5'**
  String get notificationsSectionsTopCategories;

  /// Web path: notifications.sections.topCategoriesMonthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月支出 Top 5'**
  String notificationsSectionsTopCategoriesMonthly(Object month);

  /// Web path: notifications.sections.dailyDetail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每日明細'**
  String get notificationsSectionsDailyDetail;

  /// Web path: notifications.sections.monthlyAccrual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月累計（{month}）'**
  String notificationsSectionsMonthlyAccrual(Object month);

  /// Web path: notifications.sections.stock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票投資'**
  String get notificationsSectionsStock;

  /// Web path: notifications.sections.recentDaily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'昨日交易'**
  String get notificationsSectionsRecentDaily;

  /// Web path: notifications.sections.recentWeekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本週交易'**
  String get notificationsSectionsRecentWeekly;

  /// Web path: notifications.sections.recentMonthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上月交易'**
  String get notificationsSectionsRecentMonthly;

  /// Web path: notifications.labels.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入'**
  String get notificationsLabelsIncome;

  /// Web path: notifications.labels.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出'**
  String get notificationsLabelsExpense;

  /// Web path: notifications.labels.net
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'淨額'**
  String get notificationsLabelsNet;

  /// Web path: notifications.labels.cost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總成本'**
  String get notificationsLabelsCost;

  /// Web path: notifications.labels.marketValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'市值'**
  String get notificationsLabelsMarketValue;

  /// Web path: notifications.labels.unrealizedPL
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未實現損益'**
  String get notificationsLabelsUnrealizedPL;

  /// Web path: notifications.labels.returnRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'報酬率'**
  String get notificationsLabelsReturnRate;

  /// Web path: notifications.labels.uncategorized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未分類'**
  String get notificationsLabelsUncategorized;

  /// Web path: notifications.table.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get notificationsTableDate;

  /// Web path: notifications.empty.noAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無帳戶'**
  String get notificationsEmptyNoAccount;

  /// Web path: notifications.empty.noExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無支出紀錄'**
  String get notificationsEmptyNoExpense;

  /// Web path: notifications.empty.noTx
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{label}沒有交易'**
  String notificationsEmptyNoTx(Object label);

  /// Web path: notifications.stockInline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票投資：市值 {marketValue}，未實現損益 {pl}'**
  String notificationsStockInline(Object marketValue, Object pl);

  /// Web path: notifications.cta.viewFullReport
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看完整報表'**
  String get notificationsCtaViewFullReport;

  /// Web path: notifications.reminder.altText
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記錄支出提醒'**
  String get notificationsReminderAltText;

  /// Web path: notifications.reminder.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記得記錄今天的支出'**
  String get notificationsReminderTitle;

  /// Web path: notifications.reminder.body
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}，花 10 秒把今天的支出補上，月底比較不會漏帳。'**
  String notificationsReminderBody(Object name);

  /// Web path: notifications.reminder.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'按下新增支出後，直接輸入：金額 備註 日期（日期可省略）'**
  String get notificationsReminderHint;

  /// Web path: notifications.reminder.fallbackName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你'**
  String get notificationsReminderFallbackName;

  /// Web path: notifications.reminder.addExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增支出'**
  String get notificationsReminderAddExpense;

  /// Web path: notifications.reminder.viewToday
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看今天紀錄'**
  String get notificationsReminderViewToday;

  /// Web path: notifications.fallbackUser
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用者'**
  String get notificationsFallbackUser;

  /// Mobile compatibility string: ・不計入總資產
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'・不計入總資產'**
  String get mobileLegacyMessagebde18a20;

  /// Mobile compatibility string: （無，作為父分類）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'（無，作為父分類）'**
  String get mobileLegacyNoneCreateAsParent;

  /// Mobile compatibility string: 「首頁」依月份顯示收入、支出、淨額與支出分類圓餅圖，左右切換月份，一眼看懂錢花到哪裡。
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「首頁」依月份顯示收入、支出、淨額與支出分類圓餅圖，左右切換月份，一眼看懂錢花到哪裡。'**
  String get mobileLegacyHomeShowsMonthlyIncomeExpensesNetCashFlow;

  /// Mobile compatibility string: 「繳款」已對應回它所清償的帳單（結帳後下一期繳清的金額算回該期）。
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「繳款」已對應回它所清償的帳單（結帳後下一期繳清的金額算回該期）。'**
  String get mobileLegacyPaymentsAreAssignedToTheStatementTheySettle;

  /// Mobile compatibility string: 0＝不還
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'0＝不還'**
  String get mobileLegacy0NoPayment;

  /// Mobile compatibility string: 一
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一'**
  String get mobileLegacyMon;

  /// Mobile compatibility string: 一般股票
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一般股票'**
  String get mobileLegacyStock;

  /// Mobile compatibility string: 一般股票（%）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一般股票（%）'**
  String get mobileLegacyStocks;

  /// Mobile compatibility string: 二
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'二'**
  String get mobileLegacyTue;

  /// Mobile compatibility string: 入款帳戶（含現金股利時必填）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'入款帳戶（含現金股利時必填）'**
  String get mobileLegacyDepositAccountRequiredForCashDividends;

  /// Mobile compatibility string: 三
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'三'**
  String get mobileLegacyWed;

  /// Mobile compatibility string: 上期帳單
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上期帳單 '**
  String get mobileLegacyPreviousStatement;

  /// Mobile compatibility string: 下一步
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下一步'**
  String get mobileLegacyNext;

  /// Mobile compatibility string: 下市
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下市'**
  String get mobileLegacyDelisted;

  /// Mobile compatibility string: 子分類
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'子分類'**
  String get mobileLegacySubcategory;

  /// Mobile compatibility string: 已刪除
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除'**
  String get mobileLegacyDeleted;

  /// Mobile compatibility string: 已更新
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已更新'**
  String get mobileLegacyUpdated;

  /// Mobile compatibility string: 已綁定
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已綁定'**
  String get mobileLegacyLinked;

  /// Mobile compatibility string: 已解除綁定
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已解除綁定'**
  String get mobileLegacyUnlinked;

  /// Mobile compatibility string: 已實現損益合計
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已實現損益合計'**
  String get mobileLegacyTotalRealizedPL;

  /// Mobile compatibility string: 五
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'五'**
  String get mobileLegacyFri;

  /// Mobile compatibility string: 公定 0.1%
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'公定 0.1%'**
  String get mobileLegacyStandardRate01;

  /// Mobile compatibility string: 公定 0.3%
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'公定 0.3%'**
  String get mobileLegacyStandardRate03;

  /// Mobile compatibility string: 六
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'六'**
  String get mobileLegacySat;

  /// Mobile compatibility string: 分類名稱
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類名稱'**
  String get mobileLegacyCategoryName;

  /// Mobile compatibility string: 手續費（選填）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費（選填）'**
  String get mobileLegacyFeeOptional;

  /// Mobile compatibility string: 手續費／證交稅留空則由後端自動計算
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費／證交稅留空則由後端自動計算'**
  String get mobileLegacyLeaveFeeAndTaxBlankToCalculateThem;

  /// Mobile compatibility string: 手續費率（%）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費率（%）'**
  String get mobileLegacyCommissionRate;

  /// Mobile compatibility string: 日
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日'**
  String get mobileLegacyDay;

  /// Mobile compatibility string: 月度總預算
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'月度總預算'**
  String get mobileLegacyMonthlyBudget;

  /// Mobile compatibility string: 父分類（不選＝建立父分類）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'父分類（不選＝建立父分類）'**
  String get mobileLegacyParentCategoryNoneCreatesAParent;

  /// Mobile compatibility string: 主題
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'主題'**
  String get mobileLegacyTheme;

  /// Mobile compatibility string: 四
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'四'**
  String get mobileLegacyThu;

  /// Mobile compatibility string: 未命名 Passkey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未命名 Passkey'**
  String get mobileLegacyUnnamedPasskey;

  /// Mobile compatibility string: 未知分類
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未知分類'**
  String get mobileLegacyUnknownCategory;

  /// Mobile compatibility string: 未綁定
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未綁定'**
  String get mobileLegacyNotLinked;

  /// Mobile compatibility string: 本月尚無交易
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月尚無交易'**
  String get mobileLegacyNoTransactionsThisMonth;

  /// Mobile compatibility string: 本月尚無預算
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月尚無預算'**
  String get mobileLegacyNoBudgetThisMonth;

  /// Mobile compatibility string: 本月淨額
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月淨額'**
  String get mobileLegacyNetThisMonth;

  /// Mobile compatibility string: 正整數
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正整數'**
  String get mobileLegacyPositiveWholeNumber;

  /// Mobile compatibility string: 永久刪除
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'永久刪除'**
  String get mobileLegacyDeletePermanently;

  /// Mobile compatibility string: 永久刪除帳號與所有資料，無法復原
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'永久刪除帳號與所有資料，無法復原'**
  String get mobileLegacyPermanentlyDeleteYourAccountAndAllData;

  /// Mobile compatibility string: 目前沒有更新內容
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前沒有更新內容'**
  String get mobileLegacyNoReleaseNotesAvailable;

  /// Mobile compatibility string: 目前裝置
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前裝置'**
  String get mobileLegacyCurrentDevice;

  /// Mobile compatibility string: 交易
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易'**
  String get mobileLegacyTransactions;

  /// Mobile compatibility string: 全部
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部'**
  String get mobileLegacyAll;

  /// Mobile compatibility string: 全部分類
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部分類'**
  String get mobileLegacyAllCategories;

  /// Mobile compatibility string: 全部帳戶
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部帳戶'**
  String get mobileLegacyAllAccounts;

  /// Mobile compatibility string: 各卡還款金額（以卡片幣別計）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'各卡還款金額（以卡片幣別計）'**
  String get mobileLegacyPaymentAmountForEachCardInCardCurrency;

  /// Mobile compatibility string: 同步股利
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同步股利'**
  String get mobileLegacySyncDividends;

  /// Mobile compatibility string: 名稱（選填，留空自動帶入）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱（選填，留空自動帶入）'**
  String get mobileLegacyNameOptionalFilledAutomatically;

  /// Mobile compatibility string: 在「股票」分頁輸入股票代號（例如 2330）即可追蹤即時股價、未實現與已實現損益，系統還會自動同步除權息。
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在「股票」分頁輸入股票代號（例如 2330）即可追蹤即時股價、未實現與已實現損益，系統還會自動同步除權息。'**
  String get mobileLegacyAddATickerSuchAs2330OnThe;

  /// Mobile compatibility string: 在底部「記帳」分頁點右下角的「＋」即可新增收入或支出，支援多幣別與帳戶轉帳。交易往左滑可刪除、點一下可編輯。
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在底部「記帳」分頁點右下角的「＋」即可新增收入或支出，支援多幣別與帳戶轉帳。交易往左滑可刪除、點一下可編輯。'**
  String get mobileLegacyTapOnTheTransactionsTabToAddIncome;

  /// Mobile compatibility string: 此區間無資料
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此區間無資料'**
  String get mobileLegacyNoDataForThisPeriod;

  /// Mobile compatibility string: 此操作將永久刪除您的帳號與所有資料（交易、帳戶、股票與設定），且無法復原。
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此操作將永久刪除您的帳號與所有資料（交易、帳戶、股票與設定），且無法復原。'**
  String get mobileLegacyThisPermanentlyDeletesYourAccountAndAllData;

  /// Mobile compatibility string: 自訂定期收支報表寄送時間
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自訂定期收支報表寄送時間'**
  String get mobileLegacyCustomizeScheduledCashFlowReports;

  /// Mobile compatibility string: 自動
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動'**
  String get mobileLegacyAutomatic;

  /// Mobile compatibility string: 至少 8 字元
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'至少 8 字元'**
  String get mobileLegacyAtLeast8Characters;

  /// Mobile compatibility string: 至少 8 字元，含大小寫、數字與特殊符號
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'至少 8 字元，含大小寫、數字與特殊符號'**
  String get mobileLegacyAtLeast8CharactersWithUppercaseLowercaseNumbers;

  /// Mobile compatibility string: 你的個人資產管家——記帳、預算、台股投資與統計報表，一個 App 全部搞定。花一分鐘快速認識主要功能。
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你的個人資產管家——記帳、預算、台股投資與統計報表，一個 App 全部搞定。花一分鐘快速認識主要功能。'**
  String
  get mobileLegacyYourPersonalFinanceCompanionForTransactionsBudgetsTaiwan;

  /// Mobile compatibility string: 刪除 Passkey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除 Passkey'**
  String get mobileLegacyDeletePasskey;

  /// Mobile compatibility string: 刪除分類
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除分類'**
  String get mobileLegacyDeleteCategory;

  /// Mobile compatibility string: 刪除交易
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除交易'**
  String get mobileLegacyDeleteTransaction;

  /// Mobile compatibility string: 刪除股利
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除股利'**
  String get mobileLegacyDeleteDividend;

  /// Mobile compatibility string: 刪除股票
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除股票'**
  String get mobileLegacyDeleteStock;

  /// Mobile compatibility string: 刪除帳戶
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除帳戶'**
  String get mobileLegacyDeleteAccount;

  /// Mobile compatibility string: 刪除排程
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除排程'**
  String get mobileLegacyDeleteSchedule;

  /// Mobile compatibility string: 刪除照片
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除照片'**
  String get mobileLegacyDeletePhoto;

  /// Mobile compatibility string: 含現金股利時，入款帳戶為必填
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'含現金股利時，入款帳戶為必填'**
  String get mobileLegacyADepositAccountIsRequiredForCashDividends;

  /// Mobile compatibility string: 找不到符合篩選的交易
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到符合篩選的交易'**
  String get mobileLegacyNoTransactionsMatchTheseFilters;

  /// Mobile compatibility string: 折讓（0~1）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'折讓（0~1）'**
  String get mobileLegacyDiscount01;

  /// Mobile compatibility string: 改進
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改進'**
  String get mobileLegacyImproved;

  /// Mobile compatibility string: 更多
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更多'**
  String get mobileLegacyMore;

  /// Mobile compatibility string: 更新
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新'**
  String get mobileLegacyUpdatedd9db02d0;

  /// Mobile compatibility string: 每月最後一天
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月最後一天'**
  String get mobileLegacyLastDayOfEachMonth;

  /// Mobile compatibility string: 沒有可更新的股價
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有可更新的股價'**
  String get mobileLegacyNoPricesToUpdate;

  /// Mobile compatibility string: 沒有新的股利可同步
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有新的股利可同步'**
  String get mobileLegacyNoNewDividendsToSync;

  /// Mobile compatibility string: 使用者登出，已清除本機登入
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用者登出，已清除本機登入'**
  String get mobileLegacySignedOutAndClearedTheLocalSession;

  /// Mobile compatibility string: 使用教學
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用教學'**
  String get mobileLegacyGettingStarted;

  /// Mobile compatibility string: 例：0.6 代表 6 折
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例：0.6 代表 6 折'**
  String get mobileLegacyExample06MeansA40Discount;

  /// Mobile compatibility string: 例：1.5 代表 1.5%，外幣刷卡時自動計算手續費
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例：1.5 代表 1.5%，外幣刷卡時自動計算手續費'**
  String get mobileLegacyExample15Means15FeesAre;

  /// Mobile compatibility string: 到「更多」設定每月預算、查看統計報表、管理帳戶與分類，還能設定固定收支與報表通知。準備好了，開始記錄吧！
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到「更多」設定每月預算、查看統計報表、管理帳戶與分類，還能設定固定收支與報表通知。準備好了，開始記錄吧！'**
  String get mobileLegacyUseMoreToSetMonthlyBudgetsViewReports;

  /// Mobile compatibility string: 券商公定 0.1425%
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'券商公定 0.1425%'**
  String get mobileLegacyStandardBrokerageRate01425;

  /// Mobile compatibility string: 尚未寄送
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未寄送'**
  String get mobileLegacyNotSentYet;

  /// Mobile compatibility string: 尚無已實現損益
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無已實現損益'**
  String get mobileLegacyNoRealizedReturns;

  /// Mobile compatibility string: 尚無分類
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無分類'**
  String get mobileLegacyNoCategoriesYet;

  /// Mobile compatibility string: 尚無交易，點右下角記一筆
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無交易，點右下角記一筆'**
  String get mobileLegacyNoTransactionsYetTapAddTransactionToBegin;

  /// Mobile compatibility string: 尚無固定收支
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無固定收支'**
  String get mobileLegacyNoRecurringTransactions;

  /// Mobile compatibility string: 尚無股利紀錄
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無股利紀錄'**
  String get mobileLegacyNoDividendRecords;

  /// Mobile compatibility string: 尚無股票交易
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無股票交易'**
  String get mobileLegacyNoStockTransactions;

  /// Mobile compatibility string: 尚無持股
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無持股'**
  String get mobileLegacyNoHoldingsYet;

  /// Mobile compatibility string: 尚無排程，點右下角新增\n可設定每日／每週／每月定時收到收支報表
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無排程，點右下角新增\\n可設定每日／每週／每月定時收到收支報表'**
  String get mobileLegacyN;

  /// Mobile compatibility string: 尚無登入紀錄
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無登入紀錄'**
  String get mobileLegacyNoSignInHistory;

  /// Mobile compatibility string: 於瀏覽器完成註冊（需裝置生物辨識）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'於瀏覽器完成註冊（需裝置生物辨識）'**
  String
  get mobileLegacyCompleteRegistrationInTheBrowserDeviceBiometricsRequired;

  /// Mobile compatibility string: 注意
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'注意'**
  String get mobileLegacyNotice;

  /// Mobile compatibility string: 股利
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利'**
  String get mobileLegacyDividends;

  /// Mobile compatibility string: 股利同步完成
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利同步完成'**
  String get mobileLegacyDividendSyncCompleted;

  /// Mobile compatibility string: 股票代號（如 2330）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票代號（如 2330）'**
  String get mobileLegacyTickerEG2330;

  /// Mobile compatibility string: 股票市值
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票市值'**
  String get mobileLegacyStockMarketValue;

  /// Mobile compatibility string: 持股
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'持股'**
  String get mobileLegacyHoldings;

  /// Mobile compatibility string: 星期
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'星期'**
  String get mobileLegacyDayOfWeek;

  /// Mobile compatibility string: 查看目前版本與更新內容
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看目前版本與更新內容'**
  String get mobileLegacyViewTheCurrentVersionAndReleaseNotes;

  /// Mobile compatibility string: 重新命名
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新命名'**
  String get mobileLegacyRename;

  /// Mobile compatibility string: 重新檢查
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新檢查'**
  String get mobileLegacyCheckAgain;

  /// Mobile compatibility string: 重試
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重試'**
  String get mobileLegacyRetry;

  /// Mobile compatibility string: 首頁
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'首頁'**
  String get mobileLegacyHome;

  /// Mobile compatibility string: 修正
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'修正'**
  String get mobileLegacyFixed;

  /// Mobile compatibility string: 套用
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'套用'**
  String get mobileLegacyApply;

  /// Mobile compatibility string: 時間
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間'**
  String get mobileLegacyTime;

  /// Mobile compatibility string: 海外手續費 TWD（選填）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'海外手續費 TWD（選填）'**
  String get mobileLegacyForeignTransactionFeeInTwdOptional;

  /// Mobile compatibility string: 記一筆
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記一筆'**
  String get mobileLegacyAddTransaction;

  /// Mobile compatibility string: 記帳
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳'**
  String get mobileLegacyTransactions8084a8ea;

  /// Mobile compatibility string: 起始日
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'起始日'**
  String get mobileLegacyStartDate;

  /// Mobile compatibility string: 追蹤台股投資
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'追蹤台股投資'**
  String get mobileLegacyTrackTaiwanStocks;

  /// Mobile compatibility string: 配股股數（選填）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'配股股數（選填）'**
  String get mobileLegacyStockDividendSharesOptional;

  /// Mobile compatibility string: 國外刷卡手續費由原交易自動產生，請編輯對應的國外交易
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'國外刷卡手續費由原交易自動產生，請編輯對應的國外交易'**
  String get mobileLegacyForeignCardFeesAreGeneratedAutomaticallyEditThe;

  /// Mobile compatibility string: 密碼長度至少 8 字元
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'密碼長度至少 8 字元'**
  String get mobileLegacyPasswordMustBeAtLeast8Characters;

  /// Mobile compatibility string: 帳戶名稱
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶名稱'**
  String get mobileLegacyAccountName;

  /// Mobile compatibility string: 帳號已刪除
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號已刪除'**
  String get mobileLegacyAccountDeleted;

  /// Mobile compatibility string: 帳號安全
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號安全'**
  String get mobileLegacyAccountSecurity;

  /// Mobile compatibility string: 帳號綁定
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號綁定'**
  String get mobileLegacyLinkedAccounts;

  /// Mobile compatibility string: 常用幣別
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'常用幣別'**
  String get mobileLegacyFrequentlyUsedCurrencies;

  /// Mobile compatibility string: 從相簿選擇
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從相簿選擇'**
  String get mobileLegacyChooseFromGallery;

  /// Mobile compatibility string: 啟用
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用'**
  String get mobileLegacyEnabled;

  /// Mobile compatibility string: 深色
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'深色'**
  String get mobileLegacyDark;

  /// Mobile compatibility string: 淺色
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'淺色'**
  String get mobileLegacyLight;

  /// Mobile compatibility string: 清除日期
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除日期'**
  String get mobileLegacyClearDates;

  /// Mobile compatibility string: 清除篩選
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除篩選'**
  String get mobileLegacyClearFilters;

  /// Mobile compatibility string: 現金股利（總額，選填）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金股利（總額，選填）'**
  String get mobileLegacyCashDividendTotalOptional;

  /// Mobile compatibility string: 現金股利與配股至少填一項
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金股利與配股至少填一項'**
  String get mobileLegacyEnterACashOrStockDividend;

  /// Mobile compatibility string: 設定後帳戶卡片會顯示本期帳單消費，留空則不統計
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定後帳戶卡片會顯示本期帳單消費，留空則不統計'**
  String get mobileLegacyWhenSetTheAccountCardShowsSpendingFor;

  /// Mobile compatibility string: 備註（選填）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備註（選填）'**
  String get mobileLegacyNoteOptional;

  /// Mobile compatibility string: 備註關鍵字
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備註關鍵字'**
  String get mobileLegacyNoteKeyword;

  /// Mobile compatibility string: 最低證交稅
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最低證交稅'**
  String get mobileLegacyMinimumTransactionTax;

  /// Mobile compatibility string: 單筆交易最多上傳 5 張照片
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'單筆交易最多上傳 5 張照片'**
  String get mobileLegacyUpTo5PhotosPerTransaction;

  /// Mobile compatibility string: 報表通知
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'報表通知'**
  String get mobileLegacyReportNotifications;

  /// Mobile compatibility string: 掌握收支全貌
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'掌握收支全貌'**
  String get mobileLegacySeeYourCompleteCashFlow;

  /// Mobile compatibility string: 無法開啟瀏覽器
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法開啟瀏覽器'**
  String get mobileLegacyUnableToOpenBrowser;

  /// Mobile compatibility string: 無法開啟瀏覽器進行 Google 登入
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法開啟瀏覽器進行 Google 登入'**
  String get mobileLegacyUnableToOpenTheBrowserForGoogleSign;

  /// Mobile compatibility string: 無法開啟瀏覽器進行 Passkey 登入
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法開啟瀏覽器進行 Passkey 登入'**
  String get mobileLegacyUnableToOpenTheBrowserForPasskeySign;

  /// Mobile compatibility string: 登入已過期，請重新登入
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入已過期，請重新登入'**
  String get mobileLegacyYourSessionExpiredSignInAgain;

  /// Mobile compatibility string: 登入回應未包含認證 Cookie，請確認後端設定
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入回應未包含認證 Cookie，請確認後端設定'**
  String get mobileLegacyTheSignInResponseDidNotIncludeAn;

  /// Mobile compatibility string: 登入成功
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入成功'**
  String get mobileLegacySignedIn;

  /// Mobile compatibility string: 登入紀錄
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入紀錄'**
  String get mobileLegacySignInHistory;

  /// Mobile compatibility string: 登入裝置
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入裝置'**
  String get mobileLegacySignedInDevices;

  /// Mobile compatibility string: 登入請求連線失敗
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入請求連線失敗'**
  String get mobileLegacySignInRequestConnectionFailed;

  /// Mobile compatibility string: 結束日
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束日'**
  String get mobileLegacyEndDate;

  /// Mobile compatibility string: 註冊回應未包含認證 Cookie，請確認後端設定
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'註冊回應未包含認證 Cookie，請確認後端設定'**
  String get mobileLegacyTheSignUpResponseDidNotIncludeAn;

  /// Mobile compatibility string: 註冊並登入
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'註冊並登入'**
  String get mobileLegacySignUpAndSignIn;

  /// Mobile compatibility string: 買
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'買'**
  String get mobileLegacyBuy;

  /// Mobile compatibility string: 週期
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'週期'**
  String get mobileLegacyFrequency;

  /// Mobile compatibility string: 匯率須大於 0
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率須大於 0'**
  String get mobileLegacyExchangeRateMustBeGreaterThan0;

  /// Mobile compatibility string: 損益
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'損益'**
  String get mobileLegacyReturns;

  /// Mobile compatibility string: 新增 Passkey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增 Passkey'**
  String get mobileLegacyAddPasskey;

  /// Mobile compatibility string: 新增股票交易
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增股票交易'**
  String get mobileLegacyAddStockTransaction;

  /// Mobile compatibility string: 新增排程
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增排程'**
  String get mobileLegacyAddSchedule;

  /// Mobile compatibility string: 新增報表排程
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增報表排程'**
  String get mobileLegacyAddReportSchedule;

  /// Mobile compatibility string: 新增照片（選填）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增照片（選填）'**
  String get mobileLegacyAddPhotosOptional;

  /// Mobile compatibility string: 照片載入失敗
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片載入失敗'**
  String get mobileLegacyFailedToLoadPhoto;

  /// Mobile compatibility string: 綁定
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定'**
  String get mobileLegacyLink;

  /// Mobile compatibility string: 綁定需於瀏覽器完成授權；解除綁定前請確認仍可用其他方式登入。
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定需於瀏覽器完成授權；解除綁定前請確認仍可用其他方式登入。'**
  String get mobileLegacyLinkingIsCompletedInTheBrowserBeforeUnlinking;

  /// Mobile compatibility string: 解除
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除'**
  String get mobileLegacyUnlink;

  /// Mobile compatibility string: 資產管理 · 安卓客戶端
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資產管理 · 安卓客戶端'**
  String get mobileLegacyPersonalFinanceAndroidApp;

  /// Mobile compatibility string: 資產管理 · iOS 客戶端
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資產管理 · iOS 客戶端'**
  String get mobileLegacyPersonalFinanceIosApp;

  /// Mobile compatibility string: 跳過
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'跳過'**
  String get mobileLegacySkip;

  /// Mobile compatibility string: 零股最低手續費
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'零股最低手續費'**
  String get mobileLegacyMinimumOddLotCommission;

  /// Mobile compatibility string: 電子郵件或密碼錯誤
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'電子郵件或密碼錯誤'**
  String get mobileLegacyIncorrectEmailOrPassword;

  /// Mobile compatibility string: 預設幣別
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預設幣別'**
  String get mobileLegacyDefaultCurrency;

  /// Mobile compatibility string: 預設幣別與常用幣別
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預設幣別與常用幣別'**
  String get mobileLegacyDefaultAndFrequentlyUsedCurrencies;

  /// Mobile compatibility string: 預算
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算'**
  String get mobileLegacyBudgets;

  /// Mobile compatibility string: 預算、報表與更多
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算、報表與更多'**
  String get mobileLegacyBudgetsReportsAndMore;

  /// Mobile compatibility string: 預算金額
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算金額'**
  String get mobileLegacyBudgetAmount;

  /// Mobile compatibility string: 幣別設定
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別設定'**
  String get mobileLegacyCurrencySettings;

  /// Mobile compatibility string: 銀行
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'銀行'**
  String get mobileLegacyBank;

  /// Mobile compatibility string: 銀行餘額
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'銀行餘額'**
  String get mobileLegacyBankBalance;

  /// Mobile compatibility string: 需至少一張信用卡與一個非信用卡帳戶才能還款
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需至少一張信用卡與一個非信用卡帳戶才能還款'**
  String get mobileLegacyACreditCardAndANonCreditCard;

  /// Mobile compatibility string: 需含大小寫、數字與特殊符號
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需含大小寫、數字與特殊符號'**
  String get mobileLegacyIncludeUppercaseLowercaseNumbersAndSymbols;

  /// Mobile compatibility string: 需含大寫、小寫、數字與特殊符號
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需含大寫、小寫、數字與特殊符號'**
  String get mobileLegacyIncludeUppercaseLowercaseNumbersAndSymbols21fb52f3;

  /// Mobile compatibility string: 確定刪除此報表通知排程？
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定刪除此報表通知排程？'**
  String get mobileLegacyDeleteThisReportNotificationSchedule;

  /// Mobile compatibility string: 確定要刪除這張已上傳的照片嗎？此動作無法復原。
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除這張已上傳的照片嗎？此動作無法復原。'**
  String get mobileLegacyDeleteThisUploadedPhotoThisCannotBeUndone;

  /// Mobile compatibility string: 編輯股票交易
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯股票交易'**
  String get mobileLegacyEditStockTransaction;

  /// Mobile compatibility string: 編輯報表排程
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯報表排程'**
  String get mobileLegacyEditReportSchedule;

  /// Mobile compatibility string: 請先完成下方的真人驗證
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請先完成下方的真人驗證'**
  String get mobileLegacyCompleteTheVerificationBelowFirst;

  /// Mobile compatibility string: 請先到「持股」分頁新增股票
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請先到「持股」分頁新增股票'**
  String get mobileLegacyAddAStockOnTheHoldingsTabFirst;

  /// Mobile compatibility string: 請先選擇父分類
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請先選擇父分類'**
  String get mobileLegacySelectAParentCategoryFirst;

  /// Mobile compatibility string: 請至少填一張卡的還款金額
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請至少填一張卡的還款金額'**
  String get mobileLegacyEnterAPaymentForAtLeastOneCard;

  /// Mobile compatibility string: 請至少選擇一種通知方式
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請至少選擇一種通知方式'**
  String get mobileLegacySelectAtLeastOneNotificationMethod;

  /// Mobile compatibility string: 請輸入 ≥ 0 的數字
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入 ≥ 0 的數字'**
  String get mobileLegacyEnterANumberGreaterThanOrEqualTo;

  /// Mobile compatibility string: 請輸入 1~31
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入 1~31'**
  String get mobileLegacyEnterAValueFrom1To31;

  /// Mobile compatibility string: 請輸入大於 0 的金額
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入大於 0 的金額'**
  String get mobileLegacyEnterAnAmountGreaterThan0;

  /// Mobile compatibility string: 請輸入代號
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入代號'**
  String get mobileLegacyEnterATicker;

  /// Mobile compatibility string: 請輸入正整數
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入正整數'**
  String get mobileLegacyEnterAPositiveWholeNumber;

  /// Mobile compatibility string: 請輸入名稱
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入名稱'**
  String get mobileLegacyEnterAName;

  /// Mobile compatibility string: 請輸入有效的電子郵件
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入有效的電子郵件'**
  String get mobileLegacyEnterAValidEmailAddress;

  /// Mobile compatibility string: 請輸入密碼以確認
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入密碼以確認'**
  String get mobileLegacyEnterYourPasswordToConfirm;

  /// Mobile compatibility string: 請輸入帳號電子信箱以確認
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入帳號電子信箱以確認'**
  String get mobileLegacyEnterTheAccountEmailToConfirm;

  /// Mobile compatibility string: 請輸入顯示名稱
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入顯示名稱'**
  String get mobileLegacyEnterADisplayName;

  /// Mobile compatibility string: 請選擇子分類
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇子分類'**
  String get mobileLegacySelectASubcategory;

  /// Mobile compatibility string: 請選擇分類
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇分類'**
  String get mobileLegacySelectACategory;

  /// Mobile compatibility string: 請選擇父分類
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇父分類'**
  String get mobileLegacySelectAParentCategory;

  /// Mobile compatibility string: 請選擇帳戶
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇帳戶'**
  String get mobileLegacySelectAnAccount;

  /// Mobile compatibility string: 請選擇轉入帳戶
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇轉入帳戶'**
  String get mobileLegacySelectADestinationAccount;

  /// Mobile compatibility string: 賣
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣'**
  String get mobileLegacySell;

  /// Mobile compatibility string: 整股最低手續費
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整股最低手續費'**
  String get mobileLegacyMinimumBoardLotCommission;

  /// Mobile compatibility string: 篩選
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'篩選'**
  String get mobileLegacyFilter;

  /// Mobile compatibility string: 篩選交易
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'篩選交易'**
  String get mobileLegacyFilterTransactions;

  /// Mobile compatibility string: 選擇主題
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇主題'**
  String get mobileLegacyChooseTheme;

  /// Mobile compatibility string: 隨手記一筆
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'隨手記一筆'**
  String get mobileLegacyLogTransactionsInSeconds;

  /// Mobile compatibility string: 總市值
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總市值'**
  String get mobileLegacyMarketValue;

  /// Mobile compatibility string: 總資產（換算 TWD）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總資產（換算 TWD）'**
  String get mobileLegacyTotalAssetsInTwd;

  /// Mobile compatibility string: 還沒有帳號？註冊
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有帳號？註冊'**
  String get mobileLegacyDonTHaveAnAccountSignUp;

  /// Mobile compatibility string: 還款已記錄
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款已記錄'**
  String get mobileLegacyPaymentRecorded;

  /// Mobile compatibility string: 轉入帳戶
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉入帳戶'**
  String get mobileLegacyToAccount;

  /// Mobile compatibility string: 轉出帳戶
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉出帳戶'**
  String get mobileLegacyFromAccount;

  /// Mobile compatibility string: 轉出與轉入不可相同
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉出與轉入不可相同'**
  String get mobileLegacyTheSourceAndDestinationAccountsMustDiffer;

  /// Mobile compatibility string: 轉帳請於網頁版編輯
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉帳請於網頁版編輯'**
  String get mobileLegacyEditTransfersInTheWebApp;

  /// Mobile compatibility string: 證交稅（賣出）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'證交稅（賣出）'**
  String get mobileLegacyTransactionTaxSell;

  /// Mobile compatibility string: 證交稅（選填）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'證交稅（選填）'**
  String get mobileLegacyTransactionTaxOptional;

  /// Mobile compatibility string: 類型（影響證交稅率）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'類型（影響證交稅率）'**
  String get mobileLegacyTypeAffectsTransactionTax;

  /// Mobile compatibility string: 權證（%）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'權證（%）'**
  String get mobileLegacyWarrants;

  /// Mobile compatibility string: 歡迎使用 AssetPilot
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'歡迎使用 AssetPilot'**
  String get mobileLegacyWelcomeToAssetpilot;

  /// Mobile compatibility string: 變更後其他裝置將被登出。
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'變更後其他裝置將被登出。'**
  String get mobileLegacyOtherDevicesWillBeSignedOutAfterThis;

  /// Mobile compatibility string: 驗證 Sentry 設定（測試用）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'驗證 Sentry 設定（測試用）'**
  String get mobileLegacyTestSentryConfiguration;

  /// Mobile compatibility string: API 回應 401，工作階段已過期並清除本機登入
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 回應 401，工作階段已過期並清除本機登入'**
  String get mobileLegacyApiReturned401TheExpiredLocalSessionWas;

  /// Mobile compatibility string: API 請求失敗
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 請求失敗'**
  String get mobileLegacyApiRequestFailed;

  /// Mobile compatibility string: API 請求連線失敗
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 請求連線失敗'**
  String get mobileLegacyApiRequestConnectionFailed;

  /// Mobile compatibility string: App 登入回應未包含認證 Cookie
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'App 登入回應未包含認證 Cookie'**
  String get mobileLegacyTheAppSignInResponseDidNotInclude;

  /// Mobile compatibility string: Email 通知
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Email 通知'**
  String get mobileLegacyEmailNotifications;

  /// Mobile compatibility string: Google 登入回應未包含認證 Cookie
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入回應未包含認證 Cookie'**
  String get mobileLegacyTheGoogleSignInResponseDidNotInclude;

  /// Mobile compatibility string: Google 登入狀態不符，請重試
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入狀態不符，請重試'**
  String get mobileLegacyGoogleSignInStateMismatchTryAgain;

  /// Mobile compatibility string: Google 登入逾時或已取消
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入逾時或已取消'**
  String get mobileLegacyGoogleSignInTimedOutOrWasCancelled;

  /// Mobile compatibility string: Passkey 登入逾時或已取消
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 登入逾時或已取消'**
  String get mobileLegacyPasskeySignInTimedOutOrWasCancelled;

  /// Mobile compatibility string: TWD 一律包含。勾選的幣別會出現在交易/固定收支的幣別清單前段。
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'TWD 一律包含。勾選的幣別會出現在交易/固定收支的幣別清單前段。'**
  String get mobileLegacyTwdIsAlwaysIncludedSelectedCurrenciesAppearFirst;

  /// Mobile dynamic message: mobile.dynamic.dayOfMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{day} 號'**
  String mobileDynamicDayOfMonth(Object day);

  /// Mobile dynamic message: mobile.dynamic.lastSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次寄送 {value}'**
  String mobileDynamicLastSent(Object value);

  /// Mobile dynamic message: mobile.dynamic.currentVersion
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前版本 v{version}'**
  String mobileDynamicCurrentVersion(Object version);

  /// Mobile dynamic message: mobile.dynamic.versionAvailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有新版本 v{version} 可更新'**
  String mobileDynamicVersionAvailable(Object version);

  /// Mobile dynamic message: mobile.dynamic.monthlyOnDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月 {day} 號'**
  String mobileDynamicMonthlyOnDay(Object day);

  /// Mobile dynamic message: mobile.dynamic.everyWeekday
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每週{weekday}'**
  String mobileDynamicEveryWeekday(Object weekday);

  /// Mobile dynamic message: mobile.dynamic.weekday
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'星期{weekday}'**
  String mobileDynamicWeekday(Object weekday);

  /// Mobile dynamic message: mobile.dynamic.createdAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立於 {value}'**
  String mobileDynamicCreatedAt(Object value);

  /// Mobile dynamic message: mobile.dynamic.failedToLoad
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入失敗：{value}'**
  String mobileDynamicFailedToLoad(Object value);

  /// Mobile dynamic message: mobile.dynamic.unexpectedError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發生未預期的錯誤：{value}'**
  String mobileDynamicUnexpectedError(Object value);

  /// Mobile dynamic message: mobile.dynamic.providerLoginFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{provider} 登入失敗：{error}'**
  String mobileDynamicProviderLoginFailed(Object provider, Object error);

  /// Mobile dynamic message: mobile.dynamic.failedUpdatePrices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新股價失敗：{value}'**
  String mobileDynamicFailedUpdatePrices(Object value);

  /// Mobile dynamic message: mobile.dynamic.failedSyncDividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同步股利失敗：{value}'**
  String mobileDynamicFailedSyncDividends(Object value);

  /// Mobile dynamic message: mobile.dynamic.photoUploadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片上傳失敗：{value}'**
  String mobileDynamicPhotoUploadFailed(Object value);

  /// Mobile dynamic message: mobile.dynamic.requestFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請求失敗（HTTP {code}）'**
  String mobileDynamicRequestFailed(Object code);

  /// Mobile dynamic message: mobile.dynamic.loginHttpFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入失敗（HTTP {code}）'**
  String mobileDynamicLoginHttpFailed(Object code);

  /// Mobile dynamic message: mobile.dynamic.backendConnectFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法連線到後端（{target}）：{error}'**
  String mobileDynamicBackendConnectFailed(Object target, Object error);

  /// Mobile dynamic message: mobile.dynamic.confirmDeleteNamed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定刪除「{name}」？'**
  String mobileDynamicConfirmDeleteNamed(Object name);

  /// Mobile dynamic message: mobile.dynamic.unlinkProvider
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除 {provider} 綁定'**
  String mobileDynamicUnlinkProvider(Object provider);

  /// Mobile dynamic message: mobile.dynamic.confirmUnlinkProvider
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定解除與 {provider} 的綁定？'**
  String mobileDynamicConfirmUnlinkProvider(Object provider);

  /// Mobile dynamic message: mobile.dynamic.providerBinding
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{provider} 綁定'**
  String mobileDynamicProviderBinding(Object provider);

  /// Mobile dynamic message: mobile.dynamic.allForName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}（全部）'**
  String mobileDynamicAllForName(Object name);

  /// Mobile dynamic message: mobile.dynamic.unknownHttpMethod
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未知的 HTTP method: {method}'**
  String mobileDynamicUnknownHttpMethod(Object method);

  /// Mobile dynamic message: mobile.dynamic.deleteAccountName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定刪除「{name}」？相關交易可能一併受影響。'**
  String mobileDynamicDeleteAccountName(Object name);

  /// Mobile dynamic message: mobile.dynamic.currentSpending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本期消費 {amount}{range}'**
  String mobileDynamicCurrentSpending(Object amount, Object range);

  /// Mobile dynamic message: mobile.dynamic.spentAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'消費 {amount}'**
  String mobileDynamicSpentAmount(Object amount);

  /// Mobile dynamic message: mobile.dynamic.paidAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已繳 {amount}'**
  String mobileDynamicPaidAmount(Object amount);

  /// Mobile dynamic message: mobile.dynamic.statementCloses
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}　每月結帳日 {day} 號'**
  String mobileDynamicStatementCloses(Object name, Object day);

  /// Mobile dynamic message: mobile.dynamic.addBudgetForMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增預算（{month}）'**
  String mobileDynamicAddBudgetForMonth(Object month);

  /// Mobile dynamic message: mobile.dynamic.recurringSubtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{frequency}・{account}・自 {startDate}'**
  String mobileDynamicRecurringSubtitle(
    Object frequency,
    Object account,
    Object startDate,
  );

  /// Mobile dynamic message: mobile.dynamic.reportTotalExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總支出：{total}'**
  String mobileDynamicReportTotalExpense(Object total);

  /// Mobile dynamic message: mobile.dynamic.reportTotalIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總收入：{total}'**
  String mobileDynamicReportTotalIncome(Object total);

  /// Mobile dynamic message: mobile.dynamic.deleteTransactionDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定刪除這筆 {date} 的交易？此動作無法復原。'**
  String mobileDynamicDeleteTransactionDate(Object date);

  /// Mobile dynamic message: mobile.dynamic.deleteTransactionCompact
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定刪除這筆{date}的交易？'**
  String mobileDynamicDeleteTransactionCompact(Object date);

  /// Mobile dynamic message: mobile.dynamic.exchangeRateForCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率（1 {currency} = ? TWD）'**
  String mobileDynamicExchangeRateForCurrency(Object currency);

  /// Mobile dynamic message: mobile.dynamic.cardRateAutoFee
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此卡費率 {rate}%，留空將自動計算'**
  String mobileDynamicCardRateAutoFee(Object rate);

  /// Mobile dynamic message: mobile.dynamic.uploadedPhotosCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已上傳照片（{count}）'**
  String mobileDynamicUploadedPhotosCount(Object count);

  /// Mobile dynamic message: mobile.dynamic.addPhotosCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增照片（{count}/5）'**
  String mobileDynamicAddPhotosCount(Object count);

  /// Mobile dynamic message: mobile.dynamic.stockPricesUpdated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已更新 {count} 檔股價'**
  String mobileDynamicStockPricesUpdated(Object count);

  /// Mobile dynamic message: mobile.dynamic.stockPricesUpdatedWithFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已更新 {count} 檔股價，{failed} 檔查詢失敗'**
  String mobileDynamicStockPricesUpdatedWithFailed(Object count, Object failed);

  /// Mobile dynamic message: mobile.dynamic.deleteStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定刪除「{symbol} {name}」？其所有交易與股利紀錄將一併刪除，無法復原。'**
  String mobileDynamicDeleteStock(Object symbol, Object name);

  /// Mobile dynamic message: mobile.dynamic.stockHoldingSubtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{shares} 股・均價 {avgCost}・現價 {currentPrice}'**
  String mobileDynamicStockHoldingSubtitle(
    Object shares,
    Object avgCost,
    Object currentPrice,
  );

  /// Mobile dynamic message: mobile.dynamic.stockTransactionSubtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date}・{shares} 股 @ {price}'**
  String mobileDynamicStockTransactionSubtitle(
    Object date,
    Object shares,
    Object price,
  );

  /// Mobile dynamic message: mobile.dynamic.deleteDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定刪除 {symbol} 於 {date} 的股利紀錄？'**
  String mobileDynamicDeleteDividend(Object symbol, Object date);

  /// Mobile dynamic message: mobile.dynamic.dividendsSynced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已同步 {count} 筆股利'**
  String mobileDynamicDividendsSynced(Object count);

  /// Mobile dynamic message: mobile.dynamic.dividendsSyncedWithSkipped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已同步 {count} 筆股利，略過 {skipped} 筆'**
  String mobileDynamicDividendsSyncedWithSkipped(Object count, Object skipped);

  /// Mobile dynamic message: mobile.dynamic.cashDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金 {amount}'**
  String mobileDynamicCashDividend(Object amount);

  /// Mobile dynamic message: mobile.dynamic.stockDividendShares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'配股 {shares} 股'**
  String mobileDynamicStockDividendShares(Object shares);

  /// Mobile dynamic message: mobile.dynamic.realizedTransactionSubtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date}・賣 {shares} 股'**
  String mobileDynamicRealizedTransactionSubtitle(Object date, Object shares);

  /// Web path: dashboard.dataStatus.queriedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料查詢時間 {time}'**
  String dashboardDataStatusQueriedAt(Object time);

  /// Web path: dashboard.attention.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'待處理'**
  String get dashboardAttentionTitle;

  /// Web path: dashboard.attention.allClear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前沒有需要處理的事項'**
  String get dashboardAttentionAllClear;

  /// Web path: dashboard.attention.recurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆固定收支需要檢查'**
  String dashboardAttentionRecurring(Object count);

  /// Web path: dashboard.attention.uncategorized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆未分類交易 · {amount}'**
  String dashboardAttentionUncategorized(Object count, Object amount);

  /// Web path: dashboard.attention.unpriced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 檔持倉尚無價格'**
  String dashboardAttentionUnpriced(Object count);

  /// Web path: dashboard.drivers.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月 Top 3 驅動因素'**
  String get dashboardDriversTitle;

  /// Web path: dashboard.drivers.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 金額最高的收入與支出項目'**
  String dashboardDriversSubtitle(Object month);

  /// Web path: dashboard.drivers.share
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'占此類型 {share}%'**
  String dashboardDriversShare(Object share);

  /// Web path: dashboard.personalize.trigger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯首頁'**
  String get dashboardPersonalizeTrigger;

  /// Web path: dashboard.personalize.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自訂首頁'**
  String get dashboardPersonalizeTitle;

  /// Web path: dashboard.personalize.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇要顯示的模組，並依你的使用順序排列。'**
  String get dashboardPersonalizeDescription;

  /// Web path: dashboard.personalize.modules.assets
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資產概覽'**
  String get dashboardPersonalizeModulesAssets;

  /// Web path: dashboard.personalize.modules.attention
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需要處理'**
  String get dashboardPersonalizeModulesAttention;

  /// Web path: dashboard.personalize.modules.whyChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金流為何變動'**
  String get dashboardPersonalizeModulesWhyChanged;

  /// Web path: dashboard.personalize.modules.summary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月收支總覽'**
  String get dashboardPersonalizeModulesSummary;

  /// Web path: dashboard.personalize.modules.heatmap
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每日消費'**
  String get dashboardPersonalizeModulesHeatmap;

  /// Web path: dashboard.personalize.modules.recent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近期交易'**
  String get dashboardPersonalizeModulesRecent;

  /// Web path: dashboard.personalize.modules.spending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出分類'**
  String get dashboardPersonalizeModulesSpending;

  /// Web path: dashboard.personalize.modules.portfolioHealth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投資組合健檢'**
  String get dashboardPersonalizeModulesPortfolioHealth;

  /// Web path: dashboard.personalize.modules.incomeRecent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入與近期交易'**
  String get dashboardPersonalizeModulesIncomeRecent;

  /// Web path: dashboard.personalize.moveUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'將「{module}」上移'**
  String dashboardPersonalizeMoveUp(Object module);

  /// Web path: dashboard.personalize.moveDown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'將「{module}」下移'**
  String dashboardPersonalizeMoveDown(Object module);

  /// Web path: dashboard.personalize.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'首頁配置已儲存'**
  String get dashboardPersonalizeSaved;

  /// Web path: dashboard.personalize.saveError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法儲存首頁配置'**
  String get dashboardPersonalizeSaveError;

  /// Web path: dashboard.personalize.reset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重設'**
  String get dashboardPersonalizeReset;

  /// Web path: dashboard.personalize.apply
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'套用'**
  String get dashboardPersonalizeApply;

  /// Web path: dashboard.comparison.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金流為何變動'**
  String get dashboardComparisonTitle;

  /// Web path: dashboard.comparison.mtd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{currentStart}～{currentEnd}，對比 {previousStart}～{previousEnd}'**
  String dashboardComparisonMtd(
    Object currentStart,
    Object currentEnd,
    Object previousStart,
    Object previousEnd,
  );

  /// Web path: dashboard.comparison.full
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完整月份，對比 {previousStart}～{previousEnd}'**
  String dashboardComparisonFull(Object previousStart, Object previousEnd);

  /// Web path: dashboard.comparison.unavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月份沒有可比較的上一期間。'**
  String get dashboardComparisonUnavailable;

  /// Web path: dashboard.comparison.noChanges
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已記錄的現金流與可比期間相同。'**
  String get dashboardComparisonNoChanges;

  /// Web path: dashboard.comparison.previousNet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上期淨現金流'**
  String get dashboardComparisonPreviousNet;

  /// Web path: dashboard.comparison.netChange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'淨現金流變動'**
  String get dashboardComparisonNetChange;

  /// Web path: dashboard.comparison.newThisPeriod
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本期新增'**
  String get dashboardComparisonNewThisPeriod;

  /// Web path: dashboard.comparison.increased
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額增加'**
  String get dashboardComparisonIncreased;

  /// Web path: dashboard.comparison.decreased
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額減少'**
  String get dashboardComparisonDecreased;

  /// Web path: dashboard.portfolioHealth.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投資成本基礎健檢'**
  String get dashboardPortfolioHealthTitle;

  /// Web path: dashboard.portfolioHealth.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前市值與 FIFO 剩餘成本比較'**
  String get dashboardPortfolioHealthSubtitle;

  /// Web path: dashboard.portfolioHealth.noHoldings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增持股後即可查看成本基礎洞察。'**
  String get dashboardPortfolioHealthNoHoldings;

  /// Web path: dashboard.portfolioHealth.missingPrices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需要目前價格才能提供這項比較。'**
  String get dashboardPortfolioHealthMissingPrices;

  /// Web path: dashboard.portfolioHealth.mixedCurrencies
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'持股包含多種幣別，暫不提供合併百分比。'**
  String get dashboardPortfolioHealthMixedCurrencies;

  /// Web path: dashboard.portfolioHealth.marketValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已有價格的市值'**
  String get dashboardPortfolioHealthMarketValue;

  /// Web path: dashboard.portfolioHealth.cost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已有價格持股成本'**
  String get dashboardPortfolioHealthCost;

  /// Web path: dashboard.portfolioHealth.unrealizedGross
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未實現毛損益'**
  String get dashboardPortfolioHealthUnrealizedGross;

  /// Web path: dashboard.portfolioHealth.largestHolding
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最大持股：{name} · 佔已有價格市值 {share}%'**
  String dashboardPortfolioHealthLargestHolding(Object name, Object share);

  /// Web path: dashboard.portfolioHealth.disclaimer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡比較目前價格與已記錄的 FIFO 成本，不是市場指數基準或時間加權績效。'**
  String get dashboardPortfolioHealthDisclaimer;

  /// Web path: dashboard.portfolioHealth.coverage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'價格涵蓋：{total} 檔持股中有 {priced} 檔'**
  String dashboardPortfolioHealthCoverage(Object priced, Object total);

  /// Web path: dashboard.personalize.modules.cashOutlook
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'排程現金展望'**
  String get dashboardPersonalizeModulesCashOutlook;

  /// Web path: dashboard.personalize.modules.savingsScenario
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲蓄情境'**
  String get dashboardPersonalizeModulesSavingsScenario;

  /// Web path: dashboard.cashOutlook.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未來 30 天・排程現金'**
  String get dashboardCashOutlookTitle;

  /// Web path: dashboard.cashOutlook.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'依已確認的固定收支估算'**
  String get dashboardCashOutlookSubtitle;

  /// Web path: dashboard.cashOutlook.window
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{start}～{end}・排程估算'**
  String dashboardCashOutlookWindow(Object start, Object end);

  /// Web path: dashboard.cashOutlook.invalidDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法計算估算期間。'**
  String get dashboardCashOutlookInvalidDate;

  /// Web path: dashboard.cashOutlook.noBankAccounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請先新增並納入銀行帳戶，才能估算排程現金。'**
  String get dashboardCashOutlookNoBankAccounts;

  /// Web path: dashboard.cashOutlook.noSchedules
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立固定收入或支出後，即可查看即將發生的排程現金。'**
  String get dashboardCashOutlookNoSchedules;

  /// Web path: dashboard.cashOutlook.noCoveredSchedules
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請檢查固定收支，並連結至已納入的銀行帳戶。'**
  String get dashboardCashOutlookNoCoveredSchedules;

  /// Web path: dashboard.cashOutlook.startingBalance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'截至今日的銀行餘額'**
  String get dashboardCashOutlookStartingBalance;

  /// Web path: dashboard.cashOutlook.scheduledNet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'排程淨變動'**
  String get dashboardCashOutlookScheduledNet;

  /// Web path: dashboard.cashOutlook.closingBalance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'30 天後估算現金'**
  String get dashboardCashOutlookClosingBalance;

  /// Web path: dashboard.cashOutlook.lowestBalance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最低估算現金'**
  String get dashboardCashOutlookLowestBalance;

  /// Web path: dashboard.cashOutlook.flowSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆排程・收入 {income}・支出 {expense}'**
  String dashboardCashOutlookFlowSummary(
    Object count,
    Object income,
    Object expense,
  );

  /// Web path: dashboard.cashOutlook.shortfallTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'合併估算現金可能低於零'**
  String get dashboardCashOutlookShortfallTitle;

  /// Web path: dashboard.cashOutlook.shortfallBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'約在 {date}，估算可能低於零 {amount}。採取行動前請先檢查日期與金額。'**
  String dashboardCashOutlookShortfallBody(Object date, Object amount);

  /// Web path: dashboard.cashOutlook.upcoming
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'即將發生的排程'**
  String get dashboardCashOutlookUpcoming;

  /// Web path: dashboard.cashOutlook.showing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示 {shown}／{total} 筆'**
  String dashboardCashOutlookShowing(Object shown, Object total);

  /// Web path: dashboard.cashOutlook.noUpcoming
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個 30 天期間內沒有排程項目。'**
  String get dashboardCashOutlookNoUpcoming;

  /// Web path: dashboard.cashOutlook.coverage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已涵蓋 {included}／{total} 筆固定收支；請檢查其餘 {uncovered} 筆。'**
  String dashboardCashOutlookCoverage(
    Object included,
    Object total,
    Object uncovered,
  );

  /// Web path: dashboard.cashOutlook.disclaimer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'估算合併所有已納入銀行帳戶，採用截至今日的餘額與已確認連結固定收支。它不會顯示單一帳戶可能透支，也不會改變實際餘額；到期交易會在服務下次處理時建立。TWD 估算一致使用目前匯率。'**
  String get dashboardCashOutlookDisclaimer;

  /// Web path: dashboard.cashOutlook.attentionShortfall
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'約在 {date}，排程現金可能短缺 {amount}'**
  String dashboardCashOutlookAttentionShortfall(Object amount, Object date);

  /// Web path: dashboard.scenario.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲蓄情境試算'**
  String get dashboardScenarioTitle;

  /// Web path: dashboard.scenario.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'試算一項每月調整的累積影響'**
  String get dashboardScenarioSubtitle;

  /// Web path: dashboard.scenario.monthlyAdjustment
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月儲蓄調整（TWD）'**
  String get dashboardScenarioMonthlyAdjustment;

  /// Web path: dashboard.scenario.decrease
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月調整減少 500'**
  String get dashboardScenarioDecrease;

  /// Web path: dashboard.scenario.increase
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月調整增加 500'**
  String get dashboardScenarioIncrease;

  /// Web path: dashboard.scenario.horizon
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'試算期間'**
  String get dashboardScenarioHorizon;

  /// Web path: dashboard.scenario.months
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 個月'**
  String dashboardScenarioMonths(Object count);

  /// Web path: dashboard.scenario.difference
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'累積差額'**
  String get dashboardScenarioDifference;

  /// Web path: dashboard.scenario.summary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月調整 {monthly}，持續 {months} 個月，累積差額為 {difference}。'**
  String dashboardScenarioSummary(
    Object monthly,
    Object months,
    Object difference,
  );

  /// Web path: dashboard.scenario.disclaimer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'簡易情境：每月調整 × 月數。不包含利息、市場報酬、通膨與稅務，也不保證未來結果。'**
  String get dashboardScenarioDisclaimer;

  /// Web path: nav.mcp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'MCP 連線'**
  String get navMcp;

  /// Web path: nav.mcpConnections
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已連接 AI 工具'**
  String get navMcpConnections;

  /// Web path: settings.mcp.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'MCP 連線設定'**
  String get settingsMcpTitle;

  /// Web path: settings.mcp.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'透過 OAuth 連接支援 MCP 的 AI 工具，或為需要手動憑證的 client 建立個人化存取權杖。'**
  String get settingsMcpDescription;

  /// Web path: settings.mcp.oauthTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用 OAuth 連線'**
  String get settingsMcpOauthTitle;

  /// Web path: settings.mcp.oauthDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在支援 MCP OAuth 的 AI 工具中輸入下方連線位址，AssetPilot 會開啟安全的登入與授權頁，不需手動建立權杖。'**
  String get settingsMcpOauthDescription;

  /// Web path: settings.mcp.createNew
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立新憑證'**
  String get settingsMcpCreateNew;

  /// Web path: settings.mcp.nameLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get settingsMcpNameLabel;

  /// Web path: settings.mcp.namePlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如：我的 ChatGPT'**
  String get settingsMcpNamePlaceholder;

  /// Web path: settings.mcp.expiresAtLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到期時間（選填）'**
  String get settingsMcpExpiresAtLabel;

  /// Web path: settings.mcp.createButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立憑證'**
  String get settingsMcpCreateButton;

  /// Web path: settings.mcp.creating
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立中…'**
  String get settingsMcpCreating;

  /// Web path: settings.mcp.createFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立憑證失敗'**
  String get settingsMcpCreateFailed;

  /// Web path: settings.mcp.nameRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入名稱'**
  String get settingsMcpNameRequired;

  /// Web path: settings.mcp.nameTooLong
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱不可超過 100 字元'**
  String get settingsMcpNameTooLong;

  /// Web path: settings.mcp.listTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我的 MCP 憑證'**
  String get settingsMcpListTitle;

  /// Web path: settings.mcp.refresh
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新整理'**
  String get settingsMcpRefresh;

  /// Web path: settings.mcp.noCredentials
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未建立任何憑證'**
  String get settingsMcpNoCredentials;

  /// Web path: settings.mcp.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入憑證清單失敗'**
  String get settingsMcpLoadFailed;

  /// Web path: settings.mcp.colName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get settingsMcpColName;

  /// Web path: settings.mcp.colCreatedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立時間'**
  String get settingsMcpColCreatedAt;

  /// Web path: settings.mcp.colLastUsedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後使用時間'**
  String get settingsMcpColLastUsedAt;

  /// Web path: settings.mcp.colStatus
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'狀態'**
  String get settingsMcpColStatus;

  /// Web path: settings.mcp.colActions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'操作'**
  String get settingsMcpColActions;

  /// Web path: settings.mcp.neverUsed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未使用'**
  String get settingsMcpNeverUsed;

  /// Web path: settings.mcp.status.active
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用中'**
  String get settingsMcpStatusActive;

  /// Web path: settings.mcp.status.expired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已過期'**
  String get settingsMcpStatusExpired;

  /// Web path: settings.mcp.status.revoked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已撤銷'**
  String get settingsMcpStatusRevoked;

  /// Web path: settings.mcp.revokeButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷'**
  String get settingsMcpRevokeButton;

  /// Web path: settings.mcp.revokeConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要撤銷這組憑證嗎？撤銷後所有使用此憑證的查詢將立即被拒絕。'**
  String get settingsMcpRevokeConfirm;

  /// Web path: settings.mcp.revokeFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷憑證失敗'**
  String get settingsMcpRevokeFailed;

  /// Web path: settings.mcp.tokenModalTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'MCP 存取權杖'**
  String get settingsMcpTokenModalTitle;

  /// Web path: settings.mcp.tokenWarning
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此權杖僅顯示這一次，請立即複製並妥善保存；關閉後將無法再次查看明文。'**
  String get settingsMcpTokenWarning;

  /// Web path: settings.mcp.tokenLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存取權杖'**
  String get settingsMcpTokenLabel;

  /// Web path: settings.mcp.connectionUrlLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'MCP 連線位址'**
  String get settingsMcpConnectionUrlLabel;

  /// Web path: settings.mcp.copyButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'複製'**
  String get settingsMcpCopyButton;

  /// Web path: settings.mcp.copied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已複製！'**
  String get settingsMcpCopied;

  /// Web path: settings.mcp.closeConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我已複製，關閉視窗'**
  String get settingsMcpCloseConfirm;

  /// Web path: settings.mcpConnections.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已連接 AI 工具'**
  String get settingsMcpConnectionsTitle;

  /// Web path: settings.mcpConnections.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理透過 MCP OAuth 連接的 AI 工具，是否允許代替你新增交易紀錄。'**
  String get settingsMcpConnectionsDescription;

  /// Web path: settings.mcpConnections.listTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已連接 AI 工具'**
  String get settingsMcpConnectionsListTitle;

  /// Web path: settings.mcpConnections.refresh
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新整理'**
  String get settingsMcpConnectionsRefresh;

  /// Web path: settings.mcpConnections.colClientName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AI 工具'**
  String get settingsMcpConnectionsColClientName;

  /// Web path: settings.mcpConnections.colFirstConnectedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'首次連接時間'**
  String get settingsMcpConnectionsColFirstConnectedAt;

  /// Web path: settings.mcpConnections.colLastUsedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後使用時間'**
  String get settingsMcpConnectionsColLastUsedAt;

  /// Web path: settings.mcpConnections.colAllowCreate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'允許新增資料'**
  String get settingsMcpConnectionsColAllowCreate;

  /// Web path: settings.mcpConnections.allowCreateLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'允許新增資料'**
  String get settingsMcpConnectionsAllowCreateLabel;

  /// Web path: settings.mcpConnections.noConnections
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未連接任何 AI 工具'**
  String get settingsMcpConnectionsNoConnections;

  /// Web path: settings.mcpConnections.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入已連接工具清單失敗'**
  String get settingsMcpConnectionsLoadFailed;

  /// Web path: settings.mcpConnections.updateFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新新增資料權限失敗'**
  String get settingsMcpConnectionsUpdateFailed;

  /// Web path: settings.mcpConnections.colAllowUpdateNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'允許更新備註'**
  String get settingsMcpConnectionsColAllowUpdateNote;

  /// Web path: settings.mcpConnections.allowUpdateNoteLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'允許更新備註'**
  String get settingsMcpConnectionsAllowUpdateNoteLabel;

  /// Web path: settings.mcpConnections.allowUpdateNoteUpdateFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新備註權限更新失敗'**
  String get settingsMcpConnectionsAllowUpdateNoteUpdateFailed;

  /// Web path: settings.mcp.colAllowCreate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'允許新增資料'**
  String get settingsMcpColAllowCreate;

  /// Web path: settings.mcp.allowCreateLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'允許新增資料'**
  String get settingsMcpAllowCreateLabel;

  /// Web path: settings.mcp.allowCreateUpdateFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新新增資料權限失敗'**
  String get settingsMcpAllowCreateUpdateFailed;

  /// Web path: settings.mcp.colAllowUpdateNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'允許更新備註'**
  String get settingsMcpColAllowUpdateNote;

  /// Web path: settings.mcp.allowUpdateNoteLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'允許更新備註'**
  String get settingsMcpAllowUpdateNoteLabel;

  /// Web path: settings.mcp.allowUpdateNoteUpdateFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新備註權限更新失敗'**
  String get settingsMcpAllowUpdateNoteUpdateFailed;

  /// Web path: admin.adminSystemSettingsTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'系統設定'**
  String get adminSystemSettingsTitle;

  /// Web path: admin.readOnlyNotice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你目前只能檢視管理設定。變更設定須使用超級管理員帳號。'**
  String get adminReadOnlyNotice;

  /// Web path: admin.adminUsersTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用者管理'**
  String get adminUsersTitle;

  /// Web path: admin.adminLoginAuditTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入稽核'**
  String get adminLoginAuditTitle;

  /// Web path: admin.adminPublicRegistration
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開放註冊'**
  String get adminPublicRegistration;

  /// Web path: admin.adminAllowedRegistrationEmails
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'允許註冊的 Email（每行一個）'**
  String get adminAllowedRegistrationEmails;

  /// Web path: admin.adminAdminIpAllowlist
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員 IP 白名單（每行一個）'**
  String get adminAdminIpAllowlist;

  /// Web path: admin.adminRouteAuditMode
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'稽核模式'**
  String get adminRouteAuditMode;

  /// Web path: admin.adminRouteAuditSecurity
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'安全'**
  String get adminRouteAuditSecurity;

  /// Web path: admin.adminRouteAuditExtended
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完整'**
  String get adminRouteAuditExtended;

  /// Web path: admin.adminRouteAuditMinimal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'精簡'**
  String get adminRouteAuditMinimal;

  /// Web path: admin.adminTransactionPhotoStorage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易照片儲存'**
  String get adminTransactionPhotoStorage;

  /// Web path: admin.adminPhotoStorageDefault
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預設'**
  String get adminPhotoStorageDefault;

  /// Web path: admin.adminPhotoStorageLocal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本機'**
  String get adminPhotoStorageLocal;

  /// Web path: admin.adminPhotoStorageS3
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'S3'**
  String get adminPhotoStorageS3;

  /// Web path: admin.adminTransactionPhotoMaxMb
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易照片上限（MB）'**
  String get adminTransactionPhotoMaxMb;

  /// Web path: admin.adminStockAutoUpdateEnabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股價自動更新'**
  String get adminStockAutoUpdateEnabled;

  /// Web path: admin.adminStockAutoUpdateIntervalMin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新間隔（分鐘）'**
  String get adminStockAutoUpdateIntervalMin;

  /// Web path: admin.adminSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已儲存'**
  String get adminSaved;

  /// Web path: admin.adminOperationsTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'維運動作'**
  String get adminOperationsTitle;

  /// Web path: admin.adminRunStockUpdate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'立即更新股價'**
  String get adminRunStockUpdate;

  /// Web path: admin.adminCompressPhotos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'壓縮照片'**
  String get adminCompressPhotos;

  /// Web path: admin.adminEncryptPhotos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加密照片'**
  String get adminEncryptPhotos;

  /// Web path: admin.adminServerTime
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器時間'**
  String get adminServerTime;

  /// Web path: admin.adminNtpSync
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'NTP 同步'**
  String get adminNtpSync;

  /// Web path: admin.adminStockUpdateResult
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新完成：{updated} 筆'**
  String adminStockUpdateResult(Object updated);

  /// Web path: admin.adminPhotoCompressResult
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'壓縮完成：{recompressed} 張'**
  String adminPhotoCompressResult(Object recompressed);

  /// Web path: admin.adminPhotoEncryptResult
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加密完成：{encrypted} 張'**
  String adminPhotoEncryptResult(Object encrypted);

  /// Web path: admin.adminNtpSynced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已同步，偏移 {offset} ms'**
  String adminNtpSynced(Object offset);

  /// Web path: admin.adminAddUser
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增使用者'**
  String get adminAddUser;

  /// Web path: admin.adminUserCreated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已建立使用者'**
  String get adminUserCreated;

  /// Web path: admin.adminResetPassword
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重設密碼'**
  String get adminResetPassword;

  /// Web path: admin.adminPasswordReset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'密碼已重設'**
  String get adminPasswordReset;

  /// Web path: admin.adminRoleChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已更新權限'**
  String get adminRoleChanged;

  /// Web path: admin.adminDeleteUser
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除使用者'**
  String get adminDeleteUser;

  /// Web path: admin.adminDeleteUserConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除「{email}」嗎？'**
  String adminDeleteUserConfirm(Object email);

  /// Web path: admin.adminUserDeleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除使用者'**
  String get adminUserDeleted;

  /// Web path: admin.adminNoUsers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無使用者'**
  String get adminNoUsers;

  /// Web path: admin.adminRemoveAdmin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'取消管理員'**
  String get adminRemoveAdmin;

  /// Web path: admin.adminMakeAdmin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設為管理員'**
  String get adminMakeAdmin;

  /// Web path: admin.roleChange.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'調整使用者角色'**
  String get adminRoleChangeTitle;

  /// Web path: admin.roleChange.question
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定將「{email}」設為{role}？'**
  String adminRoleChangeQuestion(Object email, Object role);

  /// Web path: admin.roleChange.user
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一般使用者'**
  String get adminRoleChangeUser;

  /// Web path: admin.roleChange.readonly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一般管理員'**
  String get adminRoleChangeReadonly;

  /// Web path: admin.roleChange.super
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超級管理員'**
  String get adminRoleChangeSuper;

  /// Web path: admin.roleChange.lastAdmin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法撤銷：這是系統最後一位管理員。'**
  String get adminRoleChangeLastAdmin;

  /// Web path: admin.roleChange.lastSuperAdmin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法降級：這是系統最後一位超級管理員，降級後將無人能執行變更操作。'**
  String get adminRoleChangeLastSuperAdmin;

  /// Web path: admin.adminPasswordTooShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'密碼至少 8 個字元'**
  String get adminPasswordTooShort;

  /// Web path: admin.adminNoLoginAudit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無登入紀錄'**
  String get adminNoLoginAudit;

  /// Web path: admin.adminLoginSuccess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成功'**
  String get adminLoginSuccess;

  /// Web path: admin.adminLoginFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'失敗'**
  String get adminLoginFailed;

  /// Web path: admin.adminScreenSubtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'系統設定與使用者管理'**
  String get adminScreenSubtitle;

  /// Web path: shell.closeMenu
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關閉選單'**
  String get shellCloseMenu;

  /// Web path: shell.mainNav
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'主導覽列'**
  String get shellMainNav;

  /// Web path: shell.collapseSidebar
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收合側邊欄'**
  String get shellCollapseSidebar;

  /// Web path: shell.expandSidebar
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'展開側邊欄'**
  String get shellExpandSidebar;

  /// Web path: features.offline.queued
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已離線儲存，恢復連線後會自動同步'**
  String get featuresOfflineOfflineQueued;

  /// Web path: features.offline.notice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前離線中，新增的交易會先存在本機'**
  String get featuresOfflineOfflineNotice;

  /// Web path: features.offline.pendingSync
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'待同步 {count} 筆交易'**
  String featuresOfflinePendingSync(Object count);

  /// Web path: features.offline.syncFailedToast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 筆交易同步失敗，請選擇重試或捨棄'**
  String featuresOfflineSyncFailedToast(Object count);

  /// Web path: features.offline.itemFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同步失敗：{message}'**
  String featuresOfflineItemFailed(Object message);

  /// Web path: features.offline.retry
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重試'**
  String get featuresOfflineRetry;

  /// Web path: features.offline.discard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'捨棄'**
  String get featuresOfflineDiscard;

  /// Web path: features.offline.pageTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前離線'**
  String get featuresOfflinePageTitle;

  /// Web path: features.offline.pageBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請在網路恢復後再開啟其他頁面。如果交易畫面已開啟，可先儲存支援離線的交易，瀏覽器會在恢復連線後同步。'**
  String get featuresOfflinePageBody;

  /// Web path: features.offline.pageAction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連線後返回交易記錄'**
  String get featuresOfflinePageAction;

  /// Web path: features.pwa.installTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'安裝 AssetPilot'**
  String get featuresPwaInstallTitle;

  /// Web path: features.pwa.installHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'安裝到主畫面，像 App 一樣開啟並支援離線記帳'**
  String get featuresPwaInstallHint;

  /// Web path: features.pwa.installAction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'安裝'**
  String get featuresPwaInstallAction;

  /// Web path: features.offline.listUnavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前離線，無法載入交易清單；離線新增的交易會在恢復連線後自動同步。'**
  String get featuresOfflineListUnavailable;

  /// Web path: features.offline.saveFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法在此瀏覽器儲存離線資料（可能為隱私模式或儲存空間已滿），請檢查網路後重試。'**
  String get featuresOfflineSaveFailed;

  /// Web path: features.offline.queuedPhotosSkipped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已離線儲存；已選 {count} 張照片不會上傳，恢復連線後可再補上'**
  String featuresOfflineQueuedPhotosSkipped(Object count);

  /// Web path: nav.calendar
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'行事曆'**
  String get navCalendar;

  /// Web path: features.calendar.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'行事曆'**
  String get featuresCalendarTitle;

  /// Web path: features.calendar.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看交易、股利日期與固定收支排程'**
  String get featuresCalendarSubtitle;

  /// Web path: features.calendar.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'月'**
  String get featuresCalendarMonth;

  /// Web path: features.calendar.week
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'週'**
  String get featuresCalendarWeek;

  /// Web path: features.calendar.today
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今天'**
  String get featuresCalendarToday;

  /// Web path: features.calendar.viewMode
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'行事曆檢視模式'**
  String get featuresCalendarViewMode;

  /// Web path: features.calendar.previous
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上一個期間'**
  String get featuresCalendarPrevious;

  /// Web path: features.calendar.next
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下一個期間'**
  String get featuresCalendarNext;

  /// Web path: features.calendar.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'行事曆資料載入失敗，請稍後重試。'**
  String get featuresCalendarLoadFailed;

  /// Web path: features.calendar.eventCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共 {count} 個項目'**
  String featuresCalendarEventCount(Object count);

  /// Web path: features.calendar.noEvents
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'當天沒有項目'**
  String get featuresCalendarNoEvents;

  /// Web path: features.calendar.addTransaction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增當日交易'**
  String get featuresCalendarAddTransaction;

  /// Web path: features.calendar.transactionCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆交易'**
  String featuresCalendarTransactionCount(Object count);

  /// Web path: features.calendar.dividendCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆股利'**
  String featuresCalendarDividendCount(Object count);

  /// Web path: features.calendar.recurringCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆排程'**
  String featuresCalendarRecurringCount(Object count);

  /// Web path: features.calendar.incomeAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入 {amount}'**
  String featuresCalendarIncomeAmount(Object amount);

  /// Web path: features.calendar.expenseAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出 {amount}'**
  String featuresCalendarExpenseAmount(Object amount);

  /// Web path: features.calendar.transaction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易'**
  String get featuresCalendarTransaction;

  /// Web path: features.calendar.dividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利'**
  String get featuresCalendarDividend;

  /// Web path: features.calendar.readOnlySchedule
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定收支（唯讀）'**
  String get featuresCalendarReadOnlySchedule;

  /// Web path: features.calendar.recurringIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預計收入'**
  String get featuresCalendarRecurringIncome;

  /// Web path: features.calendar.recurringExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預計支出'**
  String get featuresCalendarRecurringExpense;

  /// Web path: features.calendar.shares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股'**
  String get featuresCalendarShares;

  /// Web path: features.calendar.eventTypes.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入'**
  String get featuresCalendarEventTypesIncome;

  /// Web path: features.calendar.eventTypes.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出'**
  String get featuresCalendarEventTypesExpense;

  /// Web path: features.calendar.eventTypes.transfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉帳'**
  String get featuresCalendarEventTypesTransfer;

  /// Web path: nav.apiIntegration
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 整合'**
  String get navApiIntegration;

  /// Web path: common.refresh
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新整理'**
  String get commonRefresh;

  /// Web path: common.copy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'複製'**
  String get commonCopy;

  /// Web path: common.copied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已複製！'**
  String get commonCopied;

  /// Web path: settings.apiIntegration.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 整合設定'**
  String get settingsApiIntegrationTitle;

  /// Web path: settings.apiIntegration.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立 API Token 供第三方服務呼叫 REST API，並透過 Webhook 訂閱交易異動事件。'**
  String get settingsApiIntegrationDescription;

  /// Web path: settings.apiIntegration.tokenTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API Token'**
  String get settingsApiIntegrationTokenTitle;

  /// Web path: settings.apiIntegration.tokenDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'權杖可設定權限範圍，明文僅顯示一次，請在建立後立即妥善保存。每個帳號最多 20 組啟用中的權杖。'**
  String get settingsApiIntegrationTokenDescription;

  /// Web path: settings.apiIntegration.tokenCreateTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立新 Token'**
  String get settingsApiIntegrationTokenCreateTitle;

  /// Web path: settings.apiIntegration.tokenNameLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get settingsApiIntegrationTokenNameLabel;

  /// Web path: settings.apiIntegration.tokenNamePlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如：個人自動化腳本'**
  String get settingsApiIntegrationTokenNamePlaceholder;

  /// Web path: settings.apiIntegration.tokenExpiresAtLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到期時間（未填預設 90 天）'**
  String get settingsApiIntegrationTokenExpiresAtLabel;

  /// Web path: settings.apiIntegration.tokenScopesLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'權限範圍'**
  String get settingsApiIntegrationTokenScopesLabel;

  /// Web path: settings.apiIntegration.tokenCreateButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立 Token'**
  String get settingsApiIntegrationTokenCreateButton;

  /// Web path: settings.apiIntegration.tokenCreating
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立中…'**
  String get settingsApiIntegrationTokenCreating;

  /// Web path: settings.apiIntegration.tokenListTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我的 API Token'**
  String get settingsApiIntegrationTokenListTitle;

  /// Web path: settings.apiIntegration.tokenNoItems
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未建立任何 API Token'**
  String get settingsApiIntegrationTokenNoItems;

  /// Web path: settings.apiIntegration.tokenStatusActive
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用中'**
  String get settingsApiIntegrationTokenStatusActive;

  /// Web path: settings.apiIntegration.tokenStatusExpired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已過期'**
  String get settingsApiIntegrationTokenStatusExpired;

  /// Web path: settings.apiIntegration.tokenStatusRevoked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已撤銷'**
  String get settingsApiIntegrationTokenStatusRevoked;

  /// Web path: settings.apiIntegration.tokenRevokeButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷'**
  String get settingsApiIntegrationTokenRevokeButton;

  /// Web path: settings.apiIntegration.tokenRevokeConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要撤銷這個 API Token 嗎？撤銷後使用此權杖的呼叫將立即被拒絕。'**
  String get settingsApiIntegrationTokenRevokeConfirm;

  /// Web path: settings.apiIntegration.tokenRevoked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API Token 已撤銷'**
  String get settingsApiIntegrationTokenRevoked;

  /// Web path: settings.apiIntegration.tokenModalTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API Token 已建立'**
  String get settingsApiIntegrationTokenModalTitle;

  /// Web path: settings.apiIntegration.tokenModalWarning
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此權杖僅顯示這一次，請立即複製並妥善保存；關閉後將無法再次查看明文。'**
  String get settingsApiIntegrationTokenModalWarning;

  /// Web path: settings.apiIntegration.tokenNameRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入名稱'**
  String get settingsApiIntegrationTokenNameRequired;

  /// Web path: settings.apiIntegration.tokenScopeRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請至少勾選一個權限範圍'**
  String get settingsApiIntegrationTokenScopeRequired;

  /// Web path: settings.apiIntegration.colName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get settingsApiIntegrationColName;

  /// Web path: settings.apiIntegration.colPrefix
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'權杖前綴'**
  String get settingsApiIntegrationColPrefix;

  /// Web path: settings.apiIntegration.colScopes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'權限範圍'**
  String get settingsApiIntegrationColScopes;

  /// Web path: settings.apiIntegration.colStatus
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'狀態'**
  String get settingsApiIntegrationColStatus;

  /// Web path: settings.apiIntegration.colCreatedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立時間'**
  String get settingsApiIntegrationColCreatedAt;

  /// Web path: settings.apiIntegration.colLastUsedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後使用時間'**
  String get settingsApiIntegrationColLastUsedAt;

  /// Web path: settings.apiIntegration.colExpiresAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到期時間'**
  String get settingsApiIntegrationColExpiresAt;

  /// Web path: settings.apiIntegration.colActions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'操作'**
  String get settingsApiIntegrationColActions;

  /// Web path: settings.apiIntegration.neverUsed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未使用'**
  String get settingsApiIntegrationNeverUsed;

  /// Web path: settings.apiIntegration.neverExpires
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'永不過期'**
  String get settingsApiIntegrationNeverExpires;

  /// Web path: settings.apiIntegration.scope.transactionsRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀取交易'**
  String get settingsApiIntegrationScopeTransactionsRead;

  /// Web path: settings.apiIntegration.scope.transactionsWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增交易'**
  String get settingsApiIntegrationScopeTransactionsWrite;

  /// Web path: settings.apiIntegration.scope.accountsRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀取帳戶'**
  String get settingsApiIntegrationScopeAccountsRead;

  /// Web path: settings.apiIntegration.scope.accountsWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增帳戶'**
  String get settingsApiIntegrationScopeAccountsWrite;

  /// Web path: settings.apiIntegration.scope.categoriesRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀取分類'**
  String get settingsApiIntegrationScopeCategoriesRead;

  /// Web path: settings.apiIntegration.scope.categoriesWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理分類'**
  String get settingsApiIntegrationScopeCategoriesWrite;

  /// Web path: settings.apiIntegration.scope.webhooksManage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理 Webhook'**
  String get settingsApiIntegrationScopeWebhooksManage;

  /// Web path: settings.apiIntegration.webhookTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Webhook 訂閱'**
  String get settingsApiIntegrationWebhookTitle;

  /// Web path: settings.apiIntegration.webhookDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'訂閱交易異動事件；目標網址必須為公開 HTTPS，且不得指向本機或內部網路。'**
  String get settingsApiIntegrationWebhookDescription;

  /// Web path: settings.apiIntegration.webhookCreateTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立新訂閱'**
  String get settingsApiIntegrationWebhookCreateTitle;

  /// Web path: settings.apiIntegration.webhookUrlLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標網址'**
  String get settingsApiIntegrationWebhookUrlLabel;

  /// Web path: settings.apiIntegration.webhookUrlPlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如：https://example.com/hooks/assetpilot'**
  String get settingsApiIntegrationWebhookUrlPlaceholder;

  /// Web path: settings.apiIntegration.webhookEventsLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'事件類型'**
  String get settingsApiIntegrationWebhookEventsLabel;

  /// Web path: settings.apiIntegration.webhookActiveLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用此訂閱'**
  String get settingsApiIntegrationWebhookActiveLabel;

  /// Web path: settings.apiIntegration.webhookCreateButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立訂閱'**
  String get settingsApiIntegrationWebhookCreateButton;

  /// Web path: settings.apiIntegration.webhookSaveButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存變更'**
  String get settingsApiIntegrationWebhookSaveButton;

  /// Web path: settings.apiIntegration.webhookCancelEdit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'取消編輯'**
  String get settingsApiIntegrationWebhookCancelEdit;

  /// Web path: settings.apiIntegration.webhookListTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我的 Webhook 訂閱'**
  String get settingsApiIntegrationWebhookListTitle;

  /// Web path: settings.apiIntegration.webhookNoItems
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未建立任何 Webhook 訂閱'**
  String get settingsApiIntegrationWebhookNoItems;

  /// Web path: settings.apiIntegration.colUrl
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標網址'**
  String get settingsApiIntegrationColUrl;

  /// Web path: settings.apiIntegration.colEvents
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'事件類型'**
  String get settingsApiIntegrationColEvents;

  /// Web path: settings.apiIntegration.colEnabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'狀態'**
  String get settingsApiIntegrationColEnabled;

  /// Web path: settings.apiIntegration.colLastSuccess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次成功'**
  String get settingsApiIntegrationColLastSuccess;

  /// Web path: settings.apiIntegration.colLastFailure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次失敗'**
  String get settingsApiIntegrationColLastFailure;

  /// Web path: settings.apiIntegration.webhookEnabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用中'**
  String get settingsApiIntegrationWebhookEnabled;

  /// Web path: settings.apiIntegration.webhookDisabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已停用'**
  String get settingsApiIntegrationWebhookDisabled;

  /// Web path: settings.apiIntegration.webhookEditButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯'**
  String get settingsApiIntegrationWebhookEditButton;

  /// Web path: settings.apiIntegration.webhookDeleteButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除'**
  String get settingsApiIntegrationWebhookDeleteButton;

  /// Web path: settings.apiIntegration.webhookDeleteConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除這個 Webhook 訂閱嗎？相關投遞紀錄也會一併刪除，且無法復原。'**
  String get settingsApiIntegrationWebhookDeleteConfirm;

  /// Web path: settings.apiIntegration.webhookSecretModalTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Webhook 簽章密鑰'**
  String get settingsApiIntegrationWebhookSecretModalTitle;

  /// Web path: settings.apiIntegration.webhookSecretModalWarning
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此簽章密鑰僅顯示這一次，請立即複製並妥善保存；關閉後將無法再次取回。'**
  String get settingsApiIntegrationWebhookSecretModalWarning;

  /// Web path: settings.apiIntegration.webhookSignatureHeaderLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'簽章標頭格式'**
  String get settingsApiIntegrationWebhookSignatureHeaderLabel;

  /// Web path: settings.apiIntegration.webhookSignatureHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'簽章內容為時間戳、半角句點與原始請求內容的 HMAC-SHA256；請比對時間戳（容忍 5 分鐘）以抵抗重放攻擊。'**
  String get settingsApiIntegrationWebhookSignatureHint;

  /// Web path: settings.apiIntegration.deliveryTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投遞紀錄'**
  String get settingsApiIntegrationDeliveryTitle;

  /// Web path: settings.apiIntegration.deliveryDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看最近的 Webhook 投遞結果與失敗原因。'**
  String get settingsApiIntegrationDeliveryDescription;

  /// Web path: settings.apiIntegration.deliveryFilterLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'篩選訂閱'**
  String get settingsApiIntegrationDeliveryFilterLabel;

  /// Web path: settings.apiIntegration.deliveryAllSubscriptions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部訂閱'**
  String get settingsApiIntegrationDeliveryAllSubscriptions;

  /// Web path: settings.apiIntegration.deliveryNoItems
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無投遞紀錄'**
  String get settingsApiIntegrationDeliveryNoItems;

  /// Web path: settings.apiIntegration.deliveryStatusPending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'待投遞'**
  String get settingsApiIntegrationDeliveryStatusPending;

  /// Web path: settings.apiIntegration.deliveryStatusSuccess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成功'**
  String get settingsApiIntegrationDeliveryStatusSuccess;

  /// Web path: settings.apiIntegration.deliveryStatusFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'失敗'**
  String get settingsApiIntegrationDeliveryStatusFailed;

  /// Web path: settings.apiIntegration.colEventType
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'事件類型'**
  String get settingsApiIntegrationColEventType;

  /// Web path: settings.apiIntegration.colAttempts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'嘗試次數'**
  String get settingsApiIntegrationColAttempts;

  /// Web path: settings.apiIntegration.colStatusCode
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'狀態碼'**
  String get settingsApiIntegrationColStatusCode;

  /// Web path: settings.apiIntegration.colDeliveredAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投遞時間'**
  String get settingsApiIntegrationColDeliveredAt;

  /// Web path: settings.apiIntegration.colError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'錯誤訊息'**
  String get settingsApiIntegrationColError;

  /// Web path: settings.apiIntegration.event.created
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易新增'**
  String get settingsApiIntegrationEventCreated;

  /// Web path: settings.apiIntegration.event.updated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易修改'**
  String get settingsApiIntegrationEventUpdated;

  /// Web path: settings.apiIntegration.event.deleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易刪除'**
  String get settingsApiIntegrationEventDeleted;

  /// Web path: settings.apiIntegration.loadTokensFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入 API Token 失敗'**
  String get settingsApiIntegrationLoadTokensFailed;

  /// Web path: settings.apiIntegration.loadWebhooksFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入 Webhook 訂閱失敗'**
  String get settingsApiIntegrationLoadWebhooksFailed;

  /// Web path: settings.apiIntegration.loadDeliveriesFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入投遞紀錄失敗'**
  String get settingsApiIntegrationLoadDeliveriesFailed;

  /// Web path: settings.apiIntegration.createTokenFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立 API Token 失敗'**
  String get settingsApiIntegrationCreateTokenFailed;

  /// Web path: settings.apiIntegration.revokeTokenFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷 API Token 失敗'**
  String get settingsApiIntegrationRevokeTokenFailed;

  /// Web path: settings.apiIntegration.createWebhookFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立 Webhook 訂閱失敗'**
  String get settingsApiIntegrationCreateWebhookFailed;

  /// Web path: settings.apiIntegration.updateWebhookFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新 Webhook 訂閱失敗'**
  String get settingsApiIntegrationUpdateWebhookFailed;

  /// Web path: settings.apiIntegration.deleteWebhookFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除 Webhook 訂閱失敗'**
  String get settingsApiIntegrationDeleteWebhookFailed;

  /// Web path: settings.apiIntegration.urlRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入目標網址'**
  String get settingsApiIntegrationUrlRequired;

  /// Web path: settings.apiIntegration.eventRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請至少勾選一個事件類型'**
  String get settingsApiIntegrationEventRequired;

  /// Web path: settings.apiIntegration.closeConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我已複製，關閉視窗'**
  String get settingsApiIntegrationCloseConfirm;

  /// Web path: settings.apiIntegration.copyFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'複製失敗（此環境可能不允許自動複製），請手動選取上方內容複製'**
  String get settingsApiIntegrationCopyFailed;

  /// Web path: nav.ledgers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共享帳本'**
  String get navLedgers;

  /// Web path: ledger.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本共享管理'**
  String get ledgerTitle;

  /// Web path: ledger.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立空白共享帳本、邀請成員並管理存取權限。'**
  String get ledgerDescription;

  /// Web path: ledger.activeLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前帳本'**
  String get ledgerActiveLedger;

  /// Web path: ledger.personal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'個人帳本'**
  String get ledgerPersonal;

  /// Web path: ledger.manage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理帳本'**
  String get ledgerManage;

  /// Web path: ledger.loadError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法載入帳本。'**
  String get ledgerLoadError;

  /// Web path: ledger.create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立空白共享帳本'**
  String get ledgerCreate;

  /// Web path: ledger.createName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本名稱'**
  String get ledgerCreateName;

  /// Web path: ledger.createButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立帳本'**
  String get ledgerCreateButton;

  /// Web path: ledger.created
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共享帳本已建立。'**
  String get ledgerCreated;

  /// Web path: ledger.createError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法建立帳本。'**
  String get ledgerCreateError;

  /// Web path: ledger.invited
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請信已寄出。'**
  String get ledgerInvited;

  /// Web path: ledger.inviteAccepted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已接受帳本邀請。'**
  String get ledgerInviteAccepted;

  /// Web path: ledger.error
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法完成此操作。'**
  String get ledgerError;

  /// Web path: ledger.removeConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要將此成員移出帳本嗎？'**
  String get ledgerRemoveConfirm;

  /// Web path: ledger.transferConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定將帳本擁有權移交給此成員？你將改為編輯者。'**
  String get ledgerTransferConfirm;

  /// Web path: ledger.ownerTransferred
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本擁有權已移交。'**
  String get ledgerOwnerTransferred;

  /// Web path: ledger.leaveConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定離開此帳本？離開後將立即失去存取權。'**
  String get ledgerLeaveConfirm;

  /// Web path: ledger.left
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你已離開帳本。'**
  String get ledgerLeft;

  /// Web path: ledger.inviteInstructions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你收到共享帳本邀請。請使用收到邀請的電子郵件帳號登入。'**
  String get ledgerInviteInstructions;

  /// Web path: ledger.acceptInvite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接受邀請'**
  String get ledgerAcceptInvite;

  /// Web path: ledger.emptySharedNotice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共享帳本不會自動複製個人資料。選取此帳本時新增的投資資料會對其成員可見。'**
  String get ledgerEmptySharedNotice;

  /// Web path: ledger.members
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成員'**
  String get ledgerMembers;

  /// Web path: ledger.leave
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'離開帳本'**
  String get ledgerLeave;

  /// Web path: ledger.inviteEmail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成員電子郵件'**
  String get ledgerInviteEmail;

  /// Web path: ledger.role
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存取權限'**
  String get ledgerRole;

  /// Web path: ledger.owner
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'擁有者'**
  String get ledgerOwner;

  /// Web path: ledger.editor
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯者'**
  String get ledgerEditor;

  /// Web path: ledger.viewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檢視者（唯讀）'**
  String get ledgerViewer;

  /// Web path: ledger.sendInvite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄送邀請'**
  String get ledgerSendInvite;

  /// Web path: ledger.personalOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這是你的私人帳本。建立共享帳本後即可邀請成員。'**
  String get ledgerPersonalOnly;

  /// Web path: ledger.noMembers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到成員。'**
  String get ledgerNoMembers;

  /// Web path: ledger.changeRole
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'變更角色'**
  String get ledgerChangeRole;

  /// Web path: ledger.transferOwner
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移交擁有權'**
  String get ledgerTransferOwner;

  /// Web path: ledger.remove
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除'**
  String get ledgerRemove;

  /// Web path: ledger.pendingInvitations
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'待處理邀請'**
  String get ledgerPendingInvitations;

  /// Web path: ledger.noInvitations
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前沒有待處理邀請。'**
  String get ledgerNoInvitations;

  /// Web path: ledger.invitationExpires
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到期日'**
  String get ledgerInvitationExpires;

  /// Web path: ledger.revoke
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷邀請'**
  String get ledgerRevoke;

  /// Web path: ledger.audit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近期活動'**
  String get ledgerAudit;

  /// Web path: ledger.noAudit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無活動紀錄。'**
  String get ledgerNoAudit;

  /// Web path: ledger.lastOwnerNotice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'擁有者離開帳本或刪除帳號前，必須先移交擁有權。'**
  String get ledgerLastOwnerNotice;

  /// Web path: ledger.switchTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'切換帳本'**
  String get ledgerSwitchTitle;

  /// Web path: ledger.switchHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'切換後的新增與查詢都會套用到這個帳本。'**
  String get ledgerSwitchHint;

  /// Web path: ledger.current
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前帳本'**
  String get ledgerCurrent;

  /// Web path: ledger.roleLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我的角色'**
  String get ledgerRoleLabel;

  /// Web path: ledger.readOnlyNotice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此帳本為唯讀，你只能檢視資料。'**
  String get ledgerReadOnlyNotice;

  /// Web path: ledger.switchFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法切換帳本，請稍後再試。'**
  String get ledgerSwitchFailed;

  /// Web path: ledger.noLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到可存取的帳本。'**
  String get ledgerNoLedger;

  /// Web path: nav.reconciliation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'銀行對帳匯入'**
  String get navReconciliation;

  /// Web path: features.reconciliation.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'銀行／券商對帳匯入'**
  String get featuresReconciliationTitle;

  /// Web path: features.reconciliation.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入 OFX 或 CSV 對帳檔，與帳本交易比對並列出三類差異：帳本有對帳單無、對帳單有帳本無、金額不符。'**
  String get featuresReconciliationSubtitle;

  /// Web path: features.reconciliation.import.section
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入對帳檔'**
  String get featuresReconciliationImportSection;

  /// Web path: features.reconciliation.import.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支援 OFX 1.x／2.x 與銀行、券商 CSV；匯入為整批原子化，任何一列解析失敗即整批取消。'**
  String get featuresReconciliationImportHint;

  /// Web path: features.reconciliation.import.file
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳檔'**
  String get featuresReconciliationImportFile;

  /// Web path: features.reconciliation.import.fileFormats
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可接受 .ofx、.qfx、.csv、.txt'**
  String get featuresReconciliationImportFileFormats;

  /// Web path: features.reconciliation.import.account
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'限定帳戶'**
  String get featuresReconciliationImportAccount;

  /// Web path: features.reconciliation.import.allAccounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部帳戶'**
  String get featuresReconciliationImportAllAccounts;

  /// Web path: features.reconciliation.import.submit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始匯入並比對'**
  String get featuresReconciliationImportSubmit;

  /// Web path: features.reconciliation.import.running
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入中…'**
  String get featuresReconciliationImportRunning;

  /// Web path: features.reconciliation.import.atomicNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整批原子化：失敗會全部回滾，不會留下半套資料。'**
  String get featuresReconciliationImportAtomicNote;

  /// Web path: features.reconciliation.profile.section
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'CSV 欄位對應'**
  String get featuresReconciliationProfileSection;

  /// Web path: features.reconciliation.profile.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已儲存的對應設定'**
  String get featuresReconciliationProfileSaved;

  /// Web path: features.reconciliation.profile.useDraft
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用下方設定（不儲存）'**
  String get featuresReconciliationProfileUseDraft;

  /// Web path: features.reconciliation.profile.template
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'常用樣板'**
  String get featuresReconciliationProfileTemplate;

  /// Web path: features.reconciliation.profile.chooseTemplate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇樣板…'**
  String get featuresReconciliationProfileChooseTemplate;

  /// Web path: features.reconciliation.profile.amountSign
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額正負號語意'**
  String get featuresReconciliationProfileAmountSign;

  /// Web path: features.reconciliation.profile.amountSignSigned
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'負值為支出（銀行對帳單）'**
  String get featuresReconciliationProfileAmountSignSigned;

  /// Web path: features.reconciliation.profile.amountSignCreditCard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正值為消費（信用卡帳單）'**
  String get featuresReconciliationProfileAmountSignCreditCard;

  /// Web path: features.reconciliation.profile.dateFormat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期格式'**
  String get featuresReconciliationProfileDateFormat;

  /// Web path: features.reconciliation.profile.dateFormatAuto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動判定'**
  String get featuresReconciliationProfileDateFormatAuto;

  /// Web path: features.reconciliation.profile.delimiter
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分隔符號'**
  String get featuresReconciliationProfileDelimiter;

  /// Web path: features.reconciliation.profile.delimiterComma
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'逗號（,）'**
  String get featuresReconciliationProfileDelimiterComma;

  /// Web path: features.reconciliation.profile.delimiterSemicolon
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分號（;）'**
  String get featuresReconciliationProfileDelimiterSemicolon;

  /// Web path: features.reconciliation.profile.delimiterTab
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Tab'**
  String get featuresReconciliationProfileDelimiterTab;

  /// Web path: features.reconciliation.profile.skipRows
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'略過前導列數'**
  String get featuresReconciliationProfileSkipRows;

  /// Web path: features.reconciliation.profile.hasHeader
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第一列為標題列'**
  String get featuresReconciliationProfileHasHeader;

  /// Web path: features.reconciliation.profile.dateColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期欄位名稱'**
  String get featuresReconciliationProfileDateColumn;

  /// Web path: features.reconciliation.profile.amountColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額欄位名稱'**
  String get featuresReconciliationProfileAmountColumn;

  /// Web path: features.reconciliation.profile.descriptionColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'摘要欄位名稱'**
  String get featuresReconciliationProfileDescriptionColumn;

  /// Web path: features.reconciliation.profile.debitColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'借方金額欄位名稱'**
  String get featuresReconciliationProfileDebitColumn;

  /// Web path: features.reconciliation.profile.creditColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'貸方金額欄位名稱'**
  String get featuresReconciliationProfileCreditColumn;

  /// Web path: features.reconciliation.profile.fitidColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易識別碼欄位名稱（選填）'**
  String get featuresReconciliationProfileFitidColumn;

  /// Web path: features.reconciliation.profile.columnHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額可填單一「金額」欄，或改用「借方／貸方」兩個欄位（二選一）。欄位名稱需與 CSV 標題完全一致。'**
  String get featuresReconciliationProfileColumnHint;

  /// Web path: features.reconciliation.profile.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定名稱'**
  String get featuresReconciliationProfileName;

  /// Web path: features.reconciliation.profile.namePlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如：某銀行信用卡帳單'**
  String get featuresReconciliationProfileNamePlaceholder;

  /// Web path: features.reconciliation.profile.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存此對應'**
  String get featuresReconciliationProfileSave;

  /// Web path: features.reconciliation.profile.delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除此對應'**
  String get featuresReconciliationProfileDelete;

  /// Web path: features.reconciliation.result.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳結果摘要'**
  String get featuresReconciliationResultTitle;

  /// Web path: features.reconciliation.result.filename
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案'**
  String get featuresReconciliationResultFilename;

  /// Web path: features.reconciliation.result.period
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳期間'**
  String get featuresReconciliationResultPeriod;

  /// Web path: features.reconciliation.result.matched
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'配對情形'**
  String get featuresReconciliationResultMatched;

  /// Web path: features.reconciliation.result.matchedValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成功配對 {matched} 筆（對帳單 {statement} 筆、帳本 {ledger} 筆）'**
  String featuresReconciliationResultMatchedValue(
    Object ledger,
    Object matched,
    Object statement,
  );

  /// Web path: features.reconciliation.result.skipped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'略過的交易型別：{detail}'**
  String featuresReconciliationResultSkipped(Object detail);

  /// Web path: features.reconciliation.diff.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'差異明細'**
  String get featuresReconciliationDiffTitle;

  /// Web path: features.reconciliation.diff.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有差異：帳本與對帳單完全一致。'**
  String get featuresReconciliationDiffEmpty;

  /// Web path: features.reconciliation.diff.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆'**
  String featuresReconciliationDiffCount(Object count);

  /// Web path: features.reconciliation.diff.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此類別沒有差異。'**
  String get featuresReconciliationDiffNone;

  /// Web path: features.reconciliation.diff.columns.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get featuresReconciliationDiffColumnsDate;

  /// Web path: features.reconciliation.diff.columns.ledger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本金額'**
  String get featuresReconciliationDiffColumnsLedger;

  /// Web path: features.reconciliation.diff.columns.statement
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳單金額'**
  String get featuresReconciliationDiffColumnsStatement;

  /// Web path: features.reconciliation.diff.columns.difference
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'差額'**
  String get featuresReconciliationDiffColumnsDifference;

  /// Web path: features.reconciliation.diff.columns.reference
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'來源'**
  String get featuresReconciliationDiffColumnsReference;

  /// Web path: features.reconciliation.diff.statementLine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳單第 {line} 列'**
  String featuresReconciliationDiffStatementLine(Object line);

  /// Web path: features.reconciliation.diff.ledgerRecord
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本紀錄'**
  String get featuresReconciliationDiffLedgerRecord;

  /// Web path: features.reconciliation.diff.ledgerOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本有、對帳單無'**
  String get featuresReconciliationDiffLedgerOnly;

  /// Web path: features.reconciliation.diff.statementOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳單有、帳本無'**
  String get featuresReconciliationDiffStatementOnly;

  /// Web path: features.reconciliation.diff.amountMismatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額不符'**
  String get featuresReconciliationDiffAmountMismatch;

  /// Web path: features.reconciliation.source.bank
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'銀行'**
  String get featuresReconciliationSourceBank;

  /// Web path: features.reconciliation.source.creditCard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡'**
  String get featuresReconciliationSourceCreditCard;

  /// Web path: features.reconciliation.source.investment
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'券商'**
  String get featuresReconciliationSourceInvestment;

  /// Web path: features.reconciliation.history.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳歷史'**
  String get featuresReconciliationHistoryTitle;

  /// Web path: features.reconciliation.history.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無對帳紀錄。'**
  String get featuresReconciliationHistoryEmpty;

  /// Web path: features.reconciliation.history.columns.time
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間'**
  String get featuresReconciliationHistoryColumnsTime;

  /// Web path: features.reconciliation.history.columns.source
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'來源'**
  String get featuresReconciliationHistoryColumnsSource;

  /// Web path: features.reconciliation.history.columns.period
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期間'**
  String get featuresReconciliationHistoryColumnsPeriod;

  /// Web path: features.reconciliation.history.columns.counts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'差異筆數'**
  String get featuresReconciliationHistoryColumnsCounts;

  /// Web path: features.reconciliation.history.columns.actions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'操作'**
  String get featuresReconciliationHistoryColumnsActions;

  /// Web path: features.reconciliation.history.countsValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額不符 {mismatch}、對帳單獨有 {statementOnly}、帳本獨有 {ledgerOnly}'**
  String featuresReconciliationHistoryCountsValue(
    Object ledgerOnly,
    Object mismatch,
    Object statementOnly,
  );

  /// Web path: features.reconciliation.history.view
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看差異'**
  String get featuresReconciliationHistoryView;

  /// Web path: features.reconciliation.history.viewing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檢視中'**
  String get featuresReconciliationHistoryViewing;

  /// Web path: features.reconciliation.messages.importDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已匯入並完成比對：{filename}'**
  String featuresReconciliationMessagesImportDone(Object filename);

  /// Web path: features.reconciliation.messages.importFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入失敗，未寫入任何資料。'**
  String get featuresReconciliationMessagesImportFailed;

  /// Web path: features.reconciliation.messages.rowError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {line} 列：{reason}'**
  String featuresReconciliationMessagesRowError(Object line, Object reason);

  /// Web path: features.reconciliation.messages.chooseFile
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請先選擇對帳檔。'**
  String get featuresReconciliationMessagesChooseFile;

  /// Web path: features.reconciliation.messages.missingDateColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請設定日期欄位名稱。'**
  String get featuresReconciliationMessagesMissingDateColumn;

  /// Web path: features.reconciliation.messages.missingAmountColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請設定金額欄位，或借方／貸方欄位。'**
  String get featuresReconciliationMessagesMissingAmountColumn;

  /// Web path: features.reconciliation.messages.conflictingAmountColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額欄與借方／貸方欄只能二選一。'**
  String get featuresReconciliationMessagesConflictingAmountColumn;

  /// Web path: features.reconciliation.messages.profileNameRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入對應設定的名稱。'**
  String get featuresReconciliationMessagesProfileNameRequired;

  /// Web path: features.reconciliation.messages.profileSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已儲存對應設定：{name}'**
  String featuresReconciliationMessagesProfileSaved(Object name);

  /// Web path: features.reconciliation.messages.profileSaveFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存對應設定失敗。'**
  String get featuresReconciliationMessagesProfileSaveFailed;

  /// Web path: features.reconciliation.messages.profileDeleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除對應設定。'**
  String get featuresReconciliationMessagesProfileDeleted;

  /// Web path: features.reconciliation.messages.profileDeleteFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除對應設定失敗。'**
  String get featuresReconciliationMessagesProfileDeleteFailed;

  /// Web path: features.reconciliation.messages.sessionLoadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀取對帳結果失敗。'**
  String get featuresReconciliationMessagesSessionLoadFailed;

  /// Web path: features.reconciliation.templates.signedAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'單一金額欄（負值為支出）'**
  String get featuresReconciliationTemplatesSignedAmount;

  /// Web path: features.reconciliation.templates.debitCredit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'借方／貸方兩欄'**
  String get featuresReconciliationTemplatesDebitCredit;

  /// Web path: features.reconciliation.templates.creditCard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡帳單（正值為消費）'**
  String get featuresReconciliationTemplatesCreditCard;

  /// Web path: features.reports.baseCurrencyLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'基準幣別'**
  String get featuresReportsBaseCurrencyLabel;

  /// Web path: features.reports.rateSource
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率來源：{source}（{time}）'**
  String featuresReportsRateSource(Object source, Object time);

  /// Web path: features.reports.rateSourceIdentity
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'基準幣別為 TWD，無須換算'**
  String get featuresReportsRateSourceIdentity;

  /// Web path: features.reports.rateSourceManual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手動輸入匯率'**
  String get featuresReportsRateSourceManual;

  /// Web path: features.reports.rateSourceApi
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全球即時匯率 API（沿用既有快取）'**
  String get featuresReportsRateSourceApi;

  /// Web path: features.reports.rateSourceDefault
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'系統預設匯率（尚未設定該幣別）'**
  String get featuresReportsRateSourceDefault;

  /// Web path: features.reports.exportCsv
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出 CSV'**
  String get featuresReportsExportCsv;

  /// Web path: features.reports.exporting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出中...'**
  String get featuresReportsExporting;

  /// Web path: features.reports.rateTimestampUnavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未提供時間戳（系統預設匯率）'**
  String get featuresReportsRateTimestampUnavailable;

  /// Web path: features.reports.heatmap.rangeLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示範圍'**
  String get featuresReportsHeatmapRangeLabel;

  /// Web path: features.reports.heatmap.rollingYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近一年'**
  String get featuresReportsHeatmapRollingYear;

  /// Web path: features.reports.heatmap.yearOption
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年'**
  String featuresReportsHeatmapYearOption(Object year);

  /// Web path: features.reports.heatmap.expenseTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'消費熱力圖'**
  String get featuresReportsHeatmapExpenseTitle;

  /// Web path: features.reports.heatmap.incomeTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入熱力圖'**
  String get featuresReportsHeatmapIncomeTitle;

  /// Web path: features.reports.heatmap.summary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{days} 天有紀錄，合計 {total}'**
  String featuresReportsHeatmapSummary(Object days, Object total);

  /// Web path: features.reports.heatmap.maxDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'單日最高 {amount}（{date}）'**
  String featuresReportsHeatmapMaxDay(Object amount, Object date);

  /// Web path: features.reports.heatmap.less
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'少'**
  String get featuresReportsHeatmapLess;

  /// Web path: features.reports.heatmap.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多'**
  String get featuresReportsHeatmapMore;

  /// Web path: features.reports.heatmap.noRecord
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有紀錄'**
  String get featuresReportsHeatmapNoRecord;

  /// Web path: features.reports.heatmap.cellLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date}：{amount}'**
  String featuresReportsHeatmapCellLabel(Object date, Object amount);

  /// Web path: features.reports.heatmap.cellActionLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date}：{amount}，{action}'**
  String featuresReportsHeatmapCellActionLabel(
    Object date,
    Object amount,
    Object action,
  );

  /// Web path: features.reports.heatmap.chartLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{title}，{from} 至 {to}'**
  String featuresReportsHeatmapChartLabel(Object title, Object from, Object to);

  /// Web path: features.reports.heatmap.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顏色越濃代表當天金額越高。點有顏色的格子可查看當天交易（觸控螢幕先點一下看金額，再點一下開啟），也可以用方向鍵選日期、按 Enter 開啟。'**
  String get featuresReportsHeatmapHint;

  /// Web path: features.reports.heatmap.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'熱力圖載入失敗，請稍後再試。'**
  String get featuresReportsHeatmapLoadFailed;

  /// Web path: nav.goals
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標儲蓄'**
  String get navGoals;

  /// Web path: features.goals.savingsTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲蓄目標'**
  String get featuresGoalsSavingsTitle;

  /// Web path: features.goals.repaymentTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款計畫'**
  String get featuresGoalsRepaymentTitle;

  /// Web path: features.goals.addGoal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增目標'**
  String get featuresGoalsAddGoal;

  /// Web path: features.goals.addPlan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增還款計畫'**
  String get featuresGoalsAddPlan;

  /// Web path: features.goals.editGoal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯目標'**
  String get featuresGoalsEditGoal;

  /// Web path: features.goals.deleteGoal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除目標'**
  String get featuresGoalsDeleteGoal;

  /// Web path: features.goals.editPlan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯還款計畫'**
  String get featuresGoalsEditPlan;

  /// Web path: features.goals.deletePlan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除還款計畫'**
  String get featuresGoalsDeletePlan;

  /// Web path: features.goals.newGoal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增儲蓄目標'**
  String get featuresGoalsNewGoal;

  /// Web path: features.goals.newPlan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增還款計畫'**
  String get featuresGoalsNewPlan;

  /// Web path: features.goals.noGoals
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未建立儲蓄目標'**
  String get featuresGoalsNoGoals;

  /// Web path: features.goals.noPlans
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未建立還款計畫'**
  String get featuresGoalsNoPlans;

  /// Web path: features.goals.goalNameLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標名稱 *'**
  String get featuresGoalsGoalNameLabel;

  /// Web path: features.goals.planNameLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'計畫名稱 *'**
  String get featuresGoalsPlanNameLabel;

  /// Web path: features.goals.targetAmountLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標金額 *'**
  String get featuresGoalsTargetAmountLabel;

  /// Web path: features.goals.targetDateInputLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標日期 *'**
  String get featuresGoalsTargetDateInputLabel;

  /// Web path: features.goals.targetDateLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標日期'**
  String get featuresGoalsTargetDateLabel;

  /// Web path: features.goals.principalLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本金 *'**
  String get featuresGoalsPrincipalLabel;

  /// Web path: features.goals.rateLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'年利率（%）'**
  String get featuresGoalsRateLabel;

  /// Web path: features.goals.periodsLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期數（月）*'**
  String get featuresGoalsPeriodsLabel;

  /// Web path: features.goals.startDateLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'首次應繳日 *'**
  String get featuresGoalsStartDateLabel;

  /// Web path: features.goals.linkTypeLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定來源'**
  String get featuresGoalsLinkTypeLabel;

  /// Web path: features.goals.linkNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不綁定'**
  String get featuresGoalsLinkNone;

  /// Web path: features.goals.linkAccountOption
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定帳戶餘額'**
  String get featuresGoalsLinkAccountOption;

  /// Web path: features.goals.linkCategoryOption
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定分類支出'**
  String get featuresGoalsLinkCategoryOption;

  /// Web path: features.goals.linkAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶：{name}'**
  String featuresGoalsLinkAccount(Object name);

  /// Web path: features.goals.linkCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類：{name}'**
  String featuresGoalsLinkCategory(Object name);

  /// Web path: features.goals.accountLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶'**
  String get featuresGoalsAccountLabel;

  /// Web path: features.goals.categoryLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類'**
  String get featuresGoalsCategoryLabel;

  /// Web path: features.goals.selectPlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇'**
  String get featuresGoalsSelectPlaceholder;

  /// Web path: features.goals.progressLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 進度'**
  String featuresGoalsProgressLabel(Object name);

  /// Web path: features.goals.planProgressLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 還款進度'**
  String featuresGoalsPlanProgressLabel(Object name);

  /// Web path: features.goals.progressSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已存 {percent}%（尚缺 {remaining}）'**
  String featuresGoalsProgressSummary(Object percent, Object remaining);

  /// Web path: features.goals.planProgressSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時程已到期 {elapsed}／{total} 期'**
  String featuresGoalsPlanProgressSummary(Object elapsed, Object total);

  /// Web path: features.goals.badgeAchieved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已達成'**
  String get featuresGoalsBadgeAchieved;

  /// Web path: features.goals.badgeBehind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'進度落後'**
  String get featuresGoalsBadgeBehind;

  /// Web path: features.goals.badgeOverdue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已逾期'**
  String get featuresGoalsBadgeOverdue;

  /// Web path: features.goals.badgeOnTrack
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'進度正常'**
  String get featuresGoalsBadgeOnTrack;

  /// Web path: features.goals.badgeRepaid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期程結束'**
  String get featuresGoalsBadgeRepaid;

  /// Web path: features.goals.projectedDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預估達成日：{date}'**
  String featuresGoalsProjectedDate(Object date);

  /// Web path: features.goals.projectedUnavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需有存款進度'**
  String get featuresGoalsProjectedUnavailable;

  /// Web path: features.goals.requiredDaily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每日需存 {amount}'**
  String featuresGoalsRequiredDaily(Object amount);

  /// Web path: features.goals.planTerms
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本金 {principal} · 年利率 {rate}% · {periods} 期'**
  String featuresGoalsPlanTerms(Object principal, Object rate, Object periods);

  /// Web path: features.goals.monthlyPayment
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月應繳'**
  String get featuresGoalsMonthlyPayment;

  /// Web path: features.goals.totalPayment
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款總額'**
  String get featuresGoalsTotalPayment;

  /// Web path: features.goals.totalInterest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'利息總額 {amount}'**
  String featuresGoalsTotalInterest(Object amount);

  /// Web path: features.goals.remainingBalance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剩餘本金'**
  String get featuresGoalsRemainingBalance;

  /// Web path: features.goals.nextDue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下期 {date} · {amount}'**
  String featuresGoalsNextDue(Object date, Object amount);

  /// Web path: features.goals.finalDue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後一期'**
  String get featuresGoalsFinalDue;

  /// Web path: features.goals.viewSchedule
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看攤還表'**
  String get featuresGoalsViewSchedule;

  /// Web path: features.goals.scheduleTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 攤還表'**
  String featuresGoalsScheduleTitle(Object name);

  /// Web path: features.goals.scheduleTitleFallback
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'攤還表'**
  String get featuresGoalsScheduleTitleFallback;

  /// Web path: features.goals.scheduleCaption
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 各期還款明細'**
  String featuresGoalsScheduleCaption(Object name);

  /// Web path: features.goals.tablePeriod
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期數'**
  String get featuresGoalsTablePeriod;

  /// Web path: features.goals.tableDueDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'應繳月'**
  String get featuresGoalsTableDueDate;

  /// Web path: features.goals.tablePayment
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'應繳金額'**
  String get featuresGoalsTablePayment;

  /// Web path: features.goals.tablePrincipal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本金'**
  String get featuresGoalsTablePrincipal;

  /// Web path: features.goals.tableInterest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'利息'**
  String get featuresGoalsTableInterest;

  /// Web path: features.goals.tableBalance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剩餘本金'**
  String get featuresGoalsTableBalance;

  /// Web path: features.goals.previewTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'攤還試算'**
  String get featuresGoalsPreviewTitle;

  /// Web path: features.goals.saveError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存失敗，請稍後再試'**
  String get featuresGoalsSaveError;

  /// Web path: features.goals.deleteGoalConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定刪除「{name}」？'**
  String featuresGoalsDeleteGoalConfirm(Object name);

  /// Web path: features.goals.deletePlanConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定刪除「{name}」？'**
  String featuresGoalsDeletePlanConfirm(Object name);

  /// Web path: dashboard.goalReminders.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標進度提醒'**
  String get dashboardGoalRemindersTitle;

  /// Web path: dashboard.goalReminders.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'進度落後的儲蓄目標會在此提醒'**
  String get dashboardGoalRemindersSubtitle;

  /// Web path: dashboard.goalReminders.allOnTrack
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'所有儲蓄目標進度正常'**
  String get dashboardGoalRemindersAllOnTrack;

  /// Web path: dashboard.goalReminders.behind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已存 {percent}%，尚缺 {amount}，剩 {days} 天'**
  String dashboardGoalRemindersBehind(
    Object percent,
    Object amount,
    Object days,
  );

  /// Web path: dashboard.goalReminders.overdue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已存 {percent}%，尚缺 {amount}，已過目標日 {date}'**
  String dashboardGoalRemindersOverdue(
    Object percent,
    Object amount,
    Object date,
  );

  /// Web path: dashboard.goalReminders.manage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理目標儲蓄'**
  String get dashboardGoalRemindersManage;

  /// Web path: dashboard.personalize.modules.goalReminders
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標進度提醒'**
  String get dashboardPersonalizeModulesGoalReminders;

  /// Web path: features.goals.planProgressNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期數依首次應繳日推算；此計畫尚未記錄實際還款。'**
  String get featuresGoalsPlanProgressNote;

  /// Web path: features.goals.scheduleInvalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'計畫需調整'**
  String get featuresGoalsScheduleInvalid;

  /// Web path: features.goals.scheduleInvalidShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'計畫需調整'**
  String get featuresGoalsScheduleInvalidShort;

  /// Web path: settings.notifications.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'推播通知'**
  String get settingsNotificationsTitle;

  /// Web path: settings.notifications.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開啟後，符合條件的事件會即時推播到已訂閱的裝置。此設定不影響 Email 報表通知。'**
  String get settingsNotificationsDescription;

  /// Web path: settings.notifications.unsupported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此瀏覽器不支援推播通知（需支援 Service Worker 與 Push API）。'**
  String get settingsNotificationsUnsupported;

  /// Web path: settings.notifications.disabledOnServer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器尚未啟用 Web Push（缺少 VAPID 金鑰設定）。'**
  String get settingsNotificationsDisabledOnServer;

  /// Web path: settings.notifications.permissionDenied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'瀏覽器已封鎖通知權限，請在瀏覽器設定中允許本站通知後再試。'**
  String get settingsNotificationsPermissionDenied;

  /// Web path: settings.notifications.subscribe
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在此裝置啟用推播'**
  String get settingsNotificationsSubscribe;

  /// Web path: settings.notifications.subscribing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用中…'**
  String get settingsNotificationsSubscribing;

  /// Web path: settings.notifications.subscribed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此裝置已訂閱推播通知。'**
  String get settingsNotificationsSubscribed;

  /// Web path: settings.notifications.subscribeSuccess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已在此裝置啟用推播通知。'**
  String get settingsNotificationsSubscribeSuccess;

  /// Web path: settings.notifications.subscribeFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用推播失敗：{error}'**
  String settingsNotificationsSubscribeFailed(Object error);

  /// Web path: settings.notifications.unsubscribe
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除此裝置訂閱'**
  String get settingsNotificationsUnsubscribe;

  /// Web path: settings.notifications.unsubscribeSuccess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已解除此裝置的推播訂閱。'**
  String get settingsNotificationsUnsubscribeSuccess;

  /// Web path: settings.notifications.unsubscribeFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除訂閱失敗：{error}'**
  String settingsNotificationsUnsubscribeFailed(Object error);

  /// Web path: settings.notifications.categoriesTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'通知類型'**
  String get settingsNotificationsCategoriesTitle;

  /// Web path: settings.notifications.billDue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳單到期'**
  String get settingsNotificationsBillDue;

  /// Web path: settings.notifications.billDueHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡每月結帳日當天，若當期有新消費就提醒。'**
  String get settingsNotificationsBillDueHint;

  /// Web path: settings.notifications.budgetExceeded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算超標'**
  String get settingsNotificationsBudgetExceeded;

  /// Web path: settings.notifications.budgetExceededHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'當月某項預算的已用金額超過預算時提醒（每項預算每月一次）。'**
  String get settingsNotificationsBudgetExceededHint;

  /// Web path: settings.notifications.dividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利發放'**
  String get settingsNotificationsDividend;

  /// Web path: settings.notifications.dividendHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利紀錄的發放日當天提醒。'**
  String get settingsNotificationsDividendHint;

  /// Web path: settings.notifications.devicesTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已訂閱裝置'**
  String get settingsNotificationsDevicesTitle;

  /// Web path: settings.notifications.noDevices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無訂閱裝置。'**
  String get settingsNotificationsNoDevices;

  /// Web path: settings.notifications.deviceUnknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未知裝置'**
  String get settingsNotificationsDeviceUnknown;

  /// Web path: settings.notifications.deviceSubscribedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'訂閱於 {date}'**
  String settingsNotificationsDeviceSubscribedAt(Object date);

  /// Web path: settings.notifications.deviceDisabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已停用（多次發送失敗，請重新訂閱）'**
  String get settingsNotificationsDeviceDisabled;

  /// Web path: settings.notifications.removeDevice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除'**
  String get settingsNotificationsRemoveDevice;

  /// Web path: settings.notifications.deviceRemoved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除訂閱裝置。'**
  String get settingsNotificationsDeviceRemoved;

  /// Web path: settings.notifications.deviceRemoveFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除裝置失敗：{error}'**
  String settingsNotificationsDeviceRemoveFailed(Object error);

  /// Web path: settings.notifications.testTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'測試通知'**
  String get settingsNotificationsTestTitle;

  /// Web path: settings.notifications.testButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'傳送測試通知'**
  String get settingsNotificationsTestButton;

  /// Web path: settings.notifications.testSending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'傳送中…'**
  String get settingsNotificationsTestSending;

  /// Web path: settings.notifications.testSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'測試通知已送出（成功 {delivered} 個裝置）。'**
  String settingsNotificationsTestSent(Object delivered);

  /// Web path: settings.notifications.testNoDevice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請先在此裝置啟用推播，再傳送測試通知。'**
  String get settingsNotificationsTestNoDevice;

  /// Web path: settings.notifications.testFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'測試通知發送失敗：{error}'**
  String settingsNotificationsTestFailed(Object error);

  /// Web path: notifications.push.billDue.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳單到期提醒'**
  String get notificationsPushBillDueTitle;

  /// Web path: notifications.push.billDue.body
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有帳單到期，開啟 AssetPilot 查看詳情。'**
  String get notificationsPushBillDueBody;

  /// Web path: notifications.push.budgetExceeded.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算超標提醒'**
  String get notificationsPushBudgetExceededTitle;

  /// Web path: notifications.push.budgetExceeded.body
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有預算超標，開啟 AssetPilot 查看詳情。'**
  String get notificationsPushBudgetExceededBody;

  /// Web path: notifications.push.dividend.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利發放提醒'**
  String get notificationsPushDividendTitle;

  /// Web path: notifications.push.dividend.body
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有股利發放，開啟 AssetPilot 查看詳情。'**
  String get notificationsPushDividendBody;

  /// Web path: notifications.push.test.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'測試推播通知'**
  String get notificationsPushTestTitle;

  /// Web path: notifications.push.test.body
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'如果你看到這則通知，代表此裝置的推播設定正確。'**
  String get notificationsPushTestBody;

  /// Web path: nav.notifications
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'通知設定'**
  String get navNotifications;

  /// Web path: notifications.push.generic.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AssetPilot 通知'**
  String get notificationsPushGenericTitle;

  /// Web path: notifications.push.generic.body
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有一則通知，開啟 AssetPilot 查看詳情。'**
  String get notificationsPushGenericBody;

  /// Web path: features.stocks.transactions.accountLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易帳戶'**
  String get featuresStocksTransactionsAccountLabel;

  /// Web path: features.stocks.transactions.accountUnspecified
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未指定'**
  String get featuresStocksTransactionsAccountUnspecified;

  /// Web path: features.smartAssist.loading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在產生分類建議…'**
  String get featuresSmartAssistLoading;

  /// Web path: features.smartAssist.suggestionTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類建議'**
  String get featuresSmartAssistSuggestionTitle;

  /// Web path: features.smartAssist.hideSuggestions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'隱藏建議'**
  String get featuresSmartAssistHideSuggestions;

  /// Web path: features.smartAssist.suggestionNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建議僅為提示，不會自動套用；請確認後再選擇分類。'**
  String get featuresSmartAssistSuggestionNote;

  /// Web path: features.smartAssist.confidenceHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信心度 {percent}%（依據 {count} 筆歷史交易）'**
  String featuresSmartAssistConfidenceHint(Object percent, Object count);

  /// Web path: features.smartAssist.recurringTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'疑似固定收支'**
  String get featuresSmartAssistRecurringTitle;

  /// Web path: features.smartAssist.recurringHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'系統偵測到下列重複交易，可能適合設為固定收支。按下按鈕只會帶入表單，仍需你確認儲存。'**
  String get featuresSmartAssistRecurringHint;

  /// Web path: features.smartAssist.recurringDetail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類：{category} · 帳戶：{account} · 共 {count} 筆 · 最近一筆 {lastDate}'**
  String featuresSmartAssistRecurringDetail(
    Object category,
    Object account,
    Object count,
    Object lastDate,
  );

  /// Web path: features.smartAssist.confidenceLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信心度 {percent}%'**
  String featuresSmartAssistConfidenceLabel(Object percent);

  /// Web path: features.smartAssist.dismiss
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不再提示'**
  String get featuresSmartAssistDismiss;

  /// Web path: features.smartAssist.createRecurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設為固定收支'**
  String get featuresSmartAssistCreateRecurring;

  /// Web path: features.smartAssist.disabledNotice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'智慧輔助已關閉。你可以在「設定 › 帳號」重新開啟分類建議與固定收支偵測。'**
  String get featuresSmartAssistDisabledNotice;

  /// Web path: settings.account.smartAssistTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'智慧輔助'**
  String get settingsAccountSmartAssistTitle;

  /// Web path: settings.account.smartAssistDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增交易時顯示分類建議，並在固定收支頁提示疑似週期性的交易。建議僅為提示，需你確認後才會寫入。'**
  String get settingsAccountSmartAssistDescription;

  /// Web path: settings.account.smartAssistEnable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用分類建議與固定收支偵測'**
  String get settingsAccountSmartAssistEnable;

  /// Web path: features.smartAssist.fxRateRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入有效匯率後再儲存。'**
  String get featuresSmartAssistFxRateRequired;

  /// Web path: features.transactions.scanReceipt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'辨識收據'**
  String get featuresTransactionsScanReceipt;

  /// Web path: features.transactions.scanningReceipt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'辨識中…'**
  String get featuresTransactionsScanningReceipt;

  /// Web path: features.transactions.ocrHelp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳收據影像後自動辨識金額、日期與店家，結果僅為草稿，確認後才會儲存。'**
  String get featuresTransactionsOcrHelp;

  /// Web path: features.transactions.ocrApplied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已帶入辨識結果，請確認後儲存'**
  String get featuresTransactionsOcrApplied;

  /// Web path: features.transactions.ocrNoFields
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未能辨識出欄位，請手動輸入'**
  String get featuresTransactionsOcrNoFields;

  /// Web path: features.transactions.ocrUnavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此站台未啟用收據辨識，請手動輸入'**
  String get featuresTransactionsOcrUnavailable;

  /// Web path: features.transactions.ocrFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'辨識失敗，請手動輸入（{message}）'**
  String featuresTransactionsOcrFailed(Object message);

  /// Web path: auth.recoveryLink
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法使用 Passkey？改用復原碼'**
  String get authRecoveryLink;

  /// Web path: auth.recovery.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號復原'**
  String get authRecoveryTitle;

  /// Web path: auth.recovery.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入電子郵件與復原碼，驗證後綁定新的 Passkey。'**
  String get authRecoverySubtitle;

  /// Web path: auth.recovery.email
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'電子郵件'**
  String get authRecoveryEmail;

  /// Web path: auth.recovery.code
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原碼'**
  String get authRecoveryCode;

  /// Web path: auth.recovery.verify
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'驗證復原碼'**
  String get authRecoveryVerify;

  /// Web path: auth.recovery.verifying
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'驗證中…'**
  String get authRecoveryVerifying;

  /// Web path: auth.recovery.registerTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定新的 Passkey'**
  String get authRecoveryRegisterTitle;

  /// Web path: auth.recovery.registerHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完成後會登出所有裝置、解除 Google 連結，並停用 API Token、AI 工具連線、Webhook 與推播通知，需要時可以重新設定。復原碼在新 Passkey 註冊成功後才會失效。'**
  String get authRecoveryRegisterHint;

  /// Web path: auth.recovery.deviceName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'裝置名稱'**
  String get authRecoveryDeviceName;

  /// Web path: auth.recovery.removeOthers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同時移除其他（可能遺失裝置上的）Passkey'**
  String get authRecoveryRemoveOthers;

  /// Web path: auth.recovery.register
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'註冊 Passkey 並完成復原'**
  String get authRecoveryRegister;

  /// Web path: auth.recovery.registering
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'處理中…'**
  String get authRecoveryRegistering;

  /// Web path: auth.recovery.invalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號或復原碼不正確'**
  String get authRecoveryInvalid;

  /// Web path: auth.recovery.tryLater
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前無法驗證，請稍後再試'**
  String get authRecoveryTryLater;

  /// Web path: auth.recovery.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原失敗，請重新開始'**
  String get authRecoveryFailed;

  /// Web path: auth.recovery.completeFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原失敗，請重新開始，也可以先試試用剛建立的 Passkey 登入。'**
  String get authRecoveryCompleteFailed;

  /// Web path: auth.recovery.unsupported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此瀏覽器不支援 Passkey'**
  String get authRecoveryUnsupported;

  /// Web path: auth.recovery.back
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'返回登入'**
  String get authRecoveryBack;

  /// Web path: auth.recovery.doneTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原完成'**
  String get authRecoveryDoneTitle;

  /// Web path: auth.recovery.revokedTokens
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已撤銷 {tokens} 個 API Token'**
  String authRecoveryRevokedTokens(Object tokens);

  /// Web path: auth.recovery.revokedConnections
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已撤銷 {connections} 個 AI 工具連線'**
  String authRecoveryRevokedConnections(Object connections);

  /// Web path: auth.recovery.revokedBoth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已撤銷 {tokens} 個 API Token、{connections} 個 AI 工具連線'**
  String authRecoveryRevokedBoth(Object tokens, Object connections);

  /// Web path: auth.recovery.unlinkedGoogle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已解除 Google 連結。用相同信箱的 Google 帳號登入就會自動連回。'**
  String get authRecoveryUnlinkedGoogle;

  /// Web path: auth.recovery.googleOtherEmail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 信箱和帳號信箱不同時，請到帳號設定重新綁定。'**
  String get authRecoveryGoogleOtherEmail;

  /// Web path: auth.recovery.disabledWebhooks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已停用 {webhooks} 個 Webhook，請確認網址後再開啟。'**
  String authRecoveryDisabledWebhooks(Object webhooks);

  /// Web path: auth.recovery.removedPushes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已關閉 {pushes} 個裝置的推播通知，需要時請重新開啟。'**
  String authRecoveryRemovedPushes(Object pushes);

  /// Web path: auth.recovery.adminCheck
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你是超級管理員，請檢查備份目的地、AI 服務網址與其他管理員。'**
  String get authRecoveryAdminCheck;

  /// Web path: auth.recovery.goHome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前往首頁'**
  String get authRecoveryGoHome;

  /// Web path: auth.recovery.recreate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新建立'**
  String get authRecoveryRecreate;

  /// Web path: auth.recovery.openSettings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前往設定'**
  String get authRecoveryOpenSettings;

  /// Web path: settings.account.recovery.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號復原碼'**
  String get settingsAccountRecoveryTitle;

  /// Web path: settings.account.recovery.desc
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'當所有 Passkey 遺失時，可用復原碼重新綁定新的 Passkey。每組碼僅能使用一次。'**
  String get settingsAccountRecoveryDesc;

  /// Web path: settings.account.recovery.notGenerated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚未產生復原碼'**
  String get settingsAccountRecoveryNotGenerated;

  /// Web path: settings.account.recovery.remaining
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剩餘 {count} 組可用'**
  String settingsAccountRecoveryRemaining(Object count);

  /// Web path: settings.account.recovery.generate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'產生復原碼'**
  String get settingsAccountRecoveryGenerate;

  /// Web path: settings.account.recovery.regenerate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新產生'**
  String get settingsAccountRecoveryRegenerate;

  /// Web path: settings.account.recovery.confirmRegenerate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新產生後，舊的復原碼會立即失效。確定繼續？'**
  String get settingsAccountRecoveryConfirmRegenerate;

  /// Web path: settings.account.recovery.shownOnce
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請立即妥善保存，這些復原碼只會顯示這一次。'**
  String get settingsAccountRecoveryShownOnce;

  /// Web path: settings.account.recovery.copy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'複製'**
  String get settingsAccountRecoveryCopy;

  /// Web path: settings.account.recovery.download
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載'**
  String get settingsAccountRecoveryDownload;

  /// Web path: settings.account.recovery.copied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已複製'**
  String get settingsAccountRecoveryCopied;

  /// Web path: settings.account.recovery.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我已保存'**
  String get settingsAccountRecoveryDone;

  /// Web path: settings.account.recovery.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'操作失敗，請重試'**
  String get settingsAccountRecoveryFailed;

  /// Web path: setup.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'初始化 AssetPilot'**
  String get setupTitle;

  /// Web path: setup.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立第一位管理員並註冊 Passkey。請輸入啟動日誌中顯示的一次性初始化憑證。'**
  String get setupSubtitle;

  /// Web path: setup.token
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'初始化憑證'**
  String get setupToken;

  /// Web path: setup.email
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員 Email'**
  String get setupEmail;

  /// Web path: setup.displayName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示名稱'**
  String get setupDisplayName;

  /// Web path: setup.deviceName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 裝置名稱（選填）'**
  String get setupDeviceName;

  /// Web path: setup.backupReminder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完成後請至設定頁新增備用 Passkey 或復原碼，避免遺失裝置後無法登入。'**
  String get setupBackupReminder;

  /// Web path: setup.submit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立管理員並註冊 Passkey'**
  String get setupSubmit;

  /// Web path: setup.submitting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'初始化中…'**
  String get setupSubmitting;

  /// Web path: setup.invalidToken
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'初始化憑證不正確或已失效'**
  String get setupInvalidToken;

  /// Web path: setup.tooMany
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'嘗試次數過多，請稍後再試'**
  String get setupTooMany;

  /// Web path: setup.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'初始化失敗，請重試'**
  String get setupFailed;

  /// Web path: setup.unsupported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此瀏覽器或裝置不支援 Passkey'**
  String get setupUnsupported;

  /// Web path: setup.closed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'系統已完成初始化'**
  String get setupClosed;

  /// Web path: setup.backToLogin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'返回登入'**
  String get setupBackToLogin;

  /// Web path: nav.tags
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤管理'**
  String get navTags;

  /// Web path: features.tags.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤管理'**
  String get featuresTagsTitle;

  /// Web path: features.tags.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'為收入與支出交易加上多個標籤，跨分類篩選與統計'**
  String get featuresTagsSubtitle;

  /// Web path: features.tags.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增標籤'**
  String get featuresTagsAdd;

  /// Web path: features.tags.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯標籤'**
  String get featuresTagsEdit;

  /// Web path: features.tags.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤名稱'**
  String get featuresTagsName;

  /// Web path: features.tags.color
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顏色'**
  String get featuresTagsColor;

  /// Web path: features.tags.usage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用 {count} 筆'**
  String featuresTagsUsage(Object count);

  /// Web path: features.tags.disabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已停用'**
  String get featuresTagsDisabled;

  /// Web path: features.tags.disable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'停用'**
  String get featuresTagsDisable;

  /// Web path: features.tags.enable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用'**
  String get featuresTagsEnable;

  /// Web path: features.tags.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無標籤'**
  String get featuresTagsEmpty;

  /// Web path: features.tags.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存'**
  String get featuresTagsSave;

  /// Web path: features.tags.nameRequired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入標籤名稱'**
  String get featuresTagsNameRequired;

  /// Web path: features.tags.deleteTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除標籤'**
  String get featuresTagsDeleteTitle;

  /// Web path: features.tags.deleteConfirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除「{name}」只會移除 {count} 筆交易上的標籤，不會刪除任何交易。'**
  String featuresTagsDeleteConfirm(Object name, Object count);

  /// Web path: features.tags.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入標籤失敗'**
  String get featuresTagsLoadFailed;

  /// Web path: features.tags.v1Note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'v1 僅支援收入與支出交易；轉帳、信用卡還款與股利不支援標籤。'**
  String get featuresTagsV1Note;

  /// Web path: features.tags.picker
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤'**
  String get featuresTagsPicker;

  /// Web path: features.tags.pickerEmpty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無可用標籤，請先至標籤管理建立'**
  String get featuresTagsPickerEmpty;

  /// Web path: features.tags.filterLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤篩選'**
  String get featuresTagsFilterLabel;

  /// Web path: features.tags.modeAny
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'符合任一（Any）'**
  String get featuresTagsModeAny;

  /// Web path: features.tags.modeAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同時符合（All）'**
  String get featuresTagsModeAll;

  /// Web path: features.tags.filterSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤條件：{tags}（{mode}），共 {count} 筆'**
  String featuresTagsFilterSummary(Object tags, Object mode, Object count);

  /// Web path: features.tags.batchAdd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加標籤'**
  String get featuresTagsBatchAdd;

  /// Web path: features.tags.batchRemove
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除標籤'**
  String get featuresTagsBatchRemove;

  /// Web path: features.tags.batchTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'批次標籤'**
  String get featuresTagsBatchTitle;

  /// Web path: features.tags.batchApply
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'套用'**
  String get featuresTagsBatchApply;

  /// Web path: features.tags.batchResult
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已更新 {changed} 筆，略過 {skipped} 筆（不支援的交易類型）'**
  String featuresTagsBatchResult(Object changed, Object skipped);

  /// Web path: features.tags.stats.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤統計'**
  String get featuresTagsStatsTitle;

  /// Web path: features.tags.stats.dateFrom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'起始日期'**
  String get featuresTagsStatsDateFrom;

  /// Web path: features.tags.stats.dateTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束日期'**
  String get featuresTagsStatsDateTo;

  /// Web path: features.tags.stats.run
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢'**
  String get featuresTagsStatsRun;

  /// Web path: features.tags.stats.perTag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'各標籤小計'**
  String get featuresTagsStatsPerTag;

  /// Web path: features.tags.stats.combined
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去重合計'**
  String get featuresTagsStatsCombined;

  /// Web path: features.tags.stats.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'筆數'**
  String get featuresTagsStatsCount;

  /// Web path: features.tags.stats.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出'**
  String get featuresTagsStatsExpense;

  /// Web path: features.tags.stats.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入'**
  String get featuresTagsStatsIncome;

  /// Web path: features.tags.stats.cross
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'月份 × 分類'**
  String get featuresTagsStatsCross;

  /// Web path: features.tags.stats.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'月份'**
  String get featuresTagsStatsMonth;

  /// Web path: features.tags.stats.category
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類'**
  String get featuresTagsStatsCategory;

  /// Web path: features.tags.stats.note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'各標籤小計中，同一筆交易會在它的每個標籤各計一次；去重合計以交易為單位只計一次，因此不等於各標籤小計相加。已排除「不計入統計」的交易。'**
  String get featuresTagsStatsNote;

  /// Web path: features.stocks.tabs.performance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'績效分析'**
  String get featuresStocksTabsPerformance;

  /// Web path: features.stocks.performance.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投資組合績效分析'**
  String get featuresStocksPerformanceTitle;

  /// Web path: features.stocks.performance.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'依時間加權 (TWR)、金額加權 (XIRR) 與大盤基準計算投資表現，並提供五因子收益歸因分析。'**
  String get featuresStocksPerformanceSubtitle;

  /// Web path: features.stocks.performance.exportCsv
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出 CSV'**
  String get featuresStocksPerformanceExportCsv;

  /// Web path: features.stocks.performance.exportXlsx
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出 Excel'**
  String get featuresStocksPerformanceExportXlsx;

  /// Web path: features.stocks.performance.filterMarket
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'市場'**
  String get featuresStocksPerformanceFilterMarket;

  /// Web path: features.stocks.performance.filterFrom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'起始日期'**
  String get featuresStocksPerformanceFilterFrom;

  /// Web path: features.stocks.performance.filterTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束日期'**
  String get featuresStocksPerformanceFilterTo;

  /// Web path: features.stocks.performance.filterBaseCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'基準幣別'**
  String get featuresStocksPerformanceFilterBaseCurrency;

  /// Web path: features.stocks.performance.query
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢績效'**
  String get featuresStocksPerformanceQuery;

  /// Web path: features.stocks.performance.preset1m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 1 個月'**
  String get featuresStocksPerformancePreset1m;

  /// Web path: features.stocks.performance.preset3m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 3 個月'**
  String get featuresStocksPerformancePreset3m;

  /// Web path: features.stocks.performance.preset6m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 6 個月'**
  String get featuresStocksPerformancePreset6m;

  /// Web path: features.stocks.performance.preset1y
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 1 年'**
  String get featuresStocksPerformancePreset1y;

  /// Web path: features.stocks.performance.presetYtd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年以來 (YTD)'**
  String get featuresStocksPerformancePresetYtd;

  /// Web path: features.stocks.performance.preset3y
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 3 年'**
  String get featuresStocksPerformancePreset3y;

  /// Web path: features.stocks.performance.missingPriceWarning
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'部分持股缺乏歷史收盤價，TWR 及部分時點可能以近似估值計算。'**
  String get featuresStocksPerformanceMissingPriceWarning;

  /// Web path: features.stocks.performance.xirr
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'年化內部報酬率 (XIRR)'**
  String get featuresStocksPerformanceXirr;

  /// Web path: features.stocks.performance.xirrUnavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法收斂或無現金流'**
  String get featuresStocksPerformanceXirrUnavailable;

  /// Web path: features.stocks.performance.xirrDesc
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額加權報酬率，反映考量資金進出時點與金額後的實質年化複利回報。'**
  String get featuresStocksPerformanceXirrDesc;

  /// Web path: features.stocks.performance.twr
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間加權報酬率 (TWR)'**
  String get featuresStocksPerformanceTwr;

  /// Web path: features.stocks.performance.twrIncomplete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'缺少部分收盤價'**
  String get featuresStocksPerformanceTwrIncomplete;

  /// Web path: features.stocks.performance.twrDesc
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'消除資金進出規模影響，客觀評估投資組合資產配置與選股決策能力。'**
  String get featuresStocksPerformanceTwrDesc;

  /// Web path: features.stocks.performance.benchmark
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'大盤基準報酬 ({symbol})'**
  String featuresStocksPerformanceBenchmark(Object symbol);

  /// Web path: features.stocks.performance.excessReturn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超額報酬 (Alpha)'**
  String get featuresStocksPerformanceExcessReturn;

  /// Web path: features.stocks.performance.totalGain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'區間總收益'**
  String get featuresStocksPerformanceTotalGain;

  /// Web path: features.stocks.performance.netFlow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'淨注入資金'**
  String get featuresStocksPerformanceNetFlow;

  /// Web path: features.stocks.performance.attributionTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收益歸因分析（五因子）'**
  String get featuresStocksPerformanceAttributionTitle;

  /// Web path: features.stocks.performance.attributionDesc
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期末資產 = 期初資產 + 淨注入資金 + 總收益（已實現 + 未實現變動 + 股利 - 手續費與稅）'**
  String get featuresStocksPerformanceAttributionDesc;

  /// Web path: features.stocks.performance.realizedPl
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已實現損益'**
  String get featuresStocksPerformanceRealizedPl;

  /// Web path: features.stocks.performance.unrealizedChange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未實現損益變動'**
  String get featuresStocksPerformanceUnrealizedChange;

  /// Web path: features.stocks.performance.dividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利收入'**
  String get featuresStocksPerformanceDividends;

  /// Web path: features.stocks.performance.feesAndTaxes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費與交易稅'**
  String get featuresStocksPerformanceFeesAndTaxes;

  /// Web path: features.stocks.performance.startValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期初資產市值'**
  String get featuresStocksPerformanceStartValue;

  /// Web path: features.stocks.performance.contributions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資金轉入／買入投入'**
  String get featuresStocksPerformanceContributions;

  /// Web path: features.stocks.performance.withdrawals
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資金轉出／賣出取回'**
  String get featuresStocksPerformanceWithdrawals;

  /// Web path: features.stocks.performance.endValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期末資產市值'**
  String get featuresStocksPerformanceEndValue;

  /// Web path: features.stocks.performance.trendTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資產市值與累計淨投入走勢'**
  String get featuresStocksPerformanceTrendTitle;

  /// Web path: features.stocks.performance.trendMarketValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資產總市值'**
  String get featuresStocksPerformanceTrendMarketValue;

  /// Web path: features.stocks.performance.trendNetContributions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'累計淨投入資金'**
  String get featuresStocksPerformanceTrendNetContributions;

  /// Web path: features.stocks.performance.trendNoData
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此區間尚無足夠走勢資料'**
  String get featuresStocksPerformanceTrendNoData;

  /// Web path: features.stocks.performance.flowsTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金流與進出紀錄'**
  String get featuresStocksPerformanceFlowsTitle;

  /// Web path: features.stocks.performance.flowDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get featuresStocksPerformanceFlowDate;

  /// Web path: features.stocks.performance.flowKind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'類別'**
  String get featuresStocksPerformanceFlowKind;

  /// Web path: features.stocks.performance.flowSymbol
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標的'**
  String get featuresStocksPerformanceFlowSymbol;

  /// Web path: features.stocks.performance.flowDirection
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'方向'**
  String get featuresStocksPerformanceFlowDirection;

  /// Web path: features.stocks.performance.flowAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額'**
  String get featuresStocksPerformanceFlowAmount;

  /// Web path: features.stocks.performance.flowIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投入 (+)'**
  String get featuresStocksPerformanceFlowIn;

  /// Web path: features.stocks.performance.flowOut
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'取回 (-)'**
  String get featuresStocksPerformanceFlowOut;

  /// Web path: features.stocks.performance.flowsEmpty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此區間內無資金進出與交易紀錄'**
  String get featuresStocksPerformanceFlowsEmpty;

  /// Web path: offlineDrafts.logoutWarning.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'仍有未送出的草稿'**
  String get offlineDraftsLogoutWarningTitle;

  /// Web path: offlineDrafts.logoutWarning.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你有 {count} 筆草稿尚未入帳。登出後草稿會保留在本機，以同一個帳號登入時可以再次找到；它們不會自動入帳。'**
  String offlineDraftsLogoutWarningHint(Object count);

  /// Web path: settings.widgetHideAmounts.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Widget 隱藏金額'**
  String get settingsWidgetHideAmountsTitle;

  /// Web path: settings.widgetHideAmounts.subtitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'桌面 Widget 預設不顯示金額，避免財務資訊外洩'**
  String get settingsWidgetHideAmountsSubtitle;

  /// Web path: ux.bookkeeping
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳'**
  String get uxBookkeeping;

  /// Web path: ux.ledgerTools
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳務管理'**
  String get uxLedgerTools;

  /// Web path: ux.budgetsAndReports
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算與報表'**
  String get uxBudgetsAndReports;

  /// Web path: ux.settingsAndHelp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定與說明'**
  String get uxSettingsAndHelp;

  /// Web path: ux.preferences
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'個人偏好'**
  String get uxPreferences;

  /// Web path: ux.security
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號與安全'**
  String get uxSecurity;

  /// Web path: ux.notificationsAndIntegrations
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'通知與整合'**
  String get uxNotificationsAndIntegrations;

  /// Web path: ux.dataAndAdmin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料與管理'**
  String get uxDataAndAdmin;

  /// Web path: ux.transactionDetails
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易細節'**
  String get uxTransactionDetails;

  /// Web path: ux.includedInStats
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'僅顯示計入統計的交易'**
  String get uxIncludedInStats;

  /// Web path: ux.advancedOptions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'進階選項'**
  String get uxAdvancedOptions;

  /// Web path: ux.drafts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'待處理草稿'**
  String get uxDrafts;

  /// Web path: ux.stockTools
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票工具'**
  String get uxStockTools;

  /// Web path: ux.stockView
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票頁面'**
  String get uxStockView;

  /// Web path: ux.reportOptions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'報表選項'**
  String get uxReportOptions;

  /// Web path: ux.viewReports
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看報表'**
  String get uxViewReports;

  /// Web path: ux.viewAllTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看全部交易'**
  String get uxViewAllTransactions;

  /// Web path: ux.dashboardDetails
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'財務分析'**
  String get uxDashboardDetails;

  /// Web path: ux.editPrimaryNavigation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯常用導覽'**
  String get uxEditPrimaryNavigation;

  /// Web path: ux.editPrimaryNavigationDescription
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選出四個常用目的地並調整順序；其他目的地保留在「更多」。'**
  String get uxEditPrimaryNavigationDescription;

  /// Web path: ux.primaryNavigationSelected
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'常用項目：{count} / 4'**
  String uxPrimaryNavigationSelected(Object count);

  /// Web path: ux.primaryNavigationShown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示 {name}'**
  String uxPrimaryNavigationShown(Object name);

  /// Web path: ux.primaryNavigationMoveUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 上移'**
  String uxPrimaryNavigationMoveUp(Object name);

  /// Web path: ux.primaryNavigationMoveDown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 下移'**
  String uxPrimaryNavigationMoveDown(Object name);

  /// Web path: ux.primaryNavigationAvailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更多目的地'**
  String get uxPrimaryNavigationAvailable;

  /// Web path: ux.primaryNavigationAdd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加入 {name}'**
  String uxPrimaryNavigationAdd(Object name);

  /// Web path: ux.primaryNavigationLimitError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'常用導覽最多四個，請先移除一項。'**
  String get uxPrimaryNavigationLimitError;

  /// Web path: ux.primaryNavigationMinimumError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請至少保留一個常用目的地。'**
  String get uxPrimaryNavigationMinimumError;

  /// Web path: dashboard.categoryTransactionsAriaLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{category}，{amount}{share}，查看該分類交易'**
  String dashboardCategoryTransactionsAriaLabel(
    Object category,
    Object amount,
    Object share,
  );

  /// Web path: ux.primaryDestinations
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他常用目的地'**
  String get uxPrimaryDestinations;

  /// Web path: ux.emptyLedgerHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'點「記一筆」新增第一筆收支。'**
  String get uxEmptyLedgerHint;

  /// Web path: ux.export
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出'**
  String get uxExport;

  /// Web path: public.home.quickStartDocs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完整部署步驟'**
  String get publicHomeQuickStartDocs;

  /// Web path: public.apiCreditsPage.usageNotes.email.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'電子郵件'**
  String get publicApiCreditsPageUsageNotesEmailTitle;

  /// Web path: public.apiCreditsPage.usageNotes.email.text
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄送報表、邀請或測試信時，SMTP 或 Resend 會收到收件地址與信件內容。報表可能含啟用的財務摘要及明細。'**
  String get publicApiCreditsPageUsageNotesEmailText;

  /// Web path: public.apiCreditsPage.usageNotes.receipt.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收據辨識'**
  String get publicApiCreditsPageUsageNotesReceiptTitle;

  /// Web path: public.apiCreditsPage.usageNotes.receipt.text
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'由使用者啟動辨識時，伺服器會將所選收據影像送給已設定的 OCR 服務。'**
  String get publicApiCreditsPageUsageNotesReceiptText;

  /// Web path: public.apiCreditsPage.usageNotes.notifications.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手機通知辨識'**
  String get publicApiCreditsPageUsageNotesNotificationsTitle;

  /// Web path: public.apiCreditsPage.usageNotes.notifications.text
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用 iPhone 通知辨識並執行捷徑時，系統會將經篩選及遮蔽識別資料的通知文字、時間及時區送至已同意的辨識服務。'**
  String get publicApiCreditsPageUsageNotesNotificationsText;

  /// Web path: public.home.featuresLink
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'探索功能'**
  String get publicHomeFeaturesLink;

  /// Web path: public.home.preview.cash
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收支'**
  String get publicHomePreviewCash;

  /// Web path: public.home.preview.switchPage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'切換示範帳頁'**
  String get publicHomePreviewSwitchPage;

  /// Web path: public.home.preview.sample
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'示範帳本'**
  String get publicHomePreviewSample;

  /// Web path: public.home.preview.foodRemaining
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'餐飲預算剩餘'**
  String get publicHomePreviewFoodRemaining;

  /// Web path: public.home.preview.foodBudget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'餐飲預算'**
  String get publicHomePreviewFoodBudget;

  /// Web path: ux.periodBalance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本期結餘'**
  String get uxPeriodBalance;

  /// Web path: ux.periodSurplus
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月收入多於支出，留下的餘裕也值得好好安排。'**
  String get uxPeriodSurplus;

  /// Web path: ux.periodDeficit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月支出比收入多，先看清每筆支出，不用急著責怪自己。'**
  String get uxPeriodDeficit;

  /// Web path: ux.periodEven
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入和支出剛好相抵，帳目已經更清楚一些。'**
  String get uxPeriodEven;

  /// Web path: ux.periodEmpty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月還沒有計入統計的收支，開始記錄後就能慢慢看見日常節奏。'**
  String get uxPeriodEmpty;

  /// Web path: ux.viewTransactionDetails
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看交易明細'**
  String get uxViewTransactionDetails;

  /// Web path: ux.transactionDetailTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易明細'**
  String get uxTransactionDetailTitle;

  /// Web path: ux.closeTransactionDetails
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關閉交易明細'**
  String get uxCloseTransactionDetails;

  /// Web path: ux.findTool
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋功能'**
  String get uxFindTool;

  /// Web path: ux.noToolMatches
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到符合的功能，換個關鍵字試試。'**
  String get uxNoToolMatches;

  /// Web path: ux.toolMatches
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找到 {count} 個功能'**
  String uxToolMatches(Object count);

  /// Web path: ux.transactionLoadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易記錄載入失敗，請再試一次。'**
  String get uxTransactionLoadFailed;

  /// Web path: nav.invoices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票'**
  String get navInvoices;

  /// Web path: settings.apiIntegration.scope.invoicesRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀取發票'**
  String get settingsApiIntegrationScopeInvoicesRead;

  /// Web path: settings.apiIntegration.scope.invoicesWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定發票與編輯品項'**
  String get settingsApiIntegrationScopeInvoicesWrite;

  /// Web path: settings.apiIntegration.scope.invoicesSync
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同步發票'**
  String get settingsApiIntegrationScopeInvoicesSync;

  /// Web path: settings.apiIntegration.scope.invoicesSettingsWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理發票存摺連線與預設分攤'**
  String get settingsApiIntegrationScopeInvoicesSettingsWrite;

  /// Web path: features.invoices.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票'**
  String get featuresInvoicesTitle;

  /// Web path: features.invoices.electronicInvoice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'電子發票'**
  String get featuresInvoicesElectronicInvoice;

  /// Web path: features.invoices.unlinkedCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 張未綁定'**
  String featuresInvoicesUnlinkedCount(Object count);

  /// Web path: features.invoices.connection
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票存摺連線'**
  String get featuresInvoicesConnection;

  /// Web path: features.invoices.serverSetup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需要管理員設定伺服器的金鑰加密設定。'**
  String get featuresInvoicesServerSetup;

  /// Web path: features.invoices.defaultMethod
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新發票的預設分攤方式'**
  String get featuresInvoicesDefaultMethod;

  /// Web path: features.invoices.proportional
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'按比例分攤'**
  String get featuresInvoicesProportional;

  /// Web path: features.invoices.manual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手動填寫'**
  String get featuresInvoicesManual;

  /// Web path: features.invoices.providerToken
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票存摺唯讀金鑰'**
  String get featuresInvoicesProviderToken;

  /// Web path: features.invoices.tokenSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已儲存金鑰'**
  String get featuresInvoicesTokenSaved;

  /// Web path: features.invoices.tokenPlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在發票存摺 App 建立'**
  String get featuresInvoicesTokenPlaceholder;

  /// Web path: features.invoices.saveSettings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存設定'**
  String get featuresInvoicesSaveSettings;

  /// Web path: features.invoices.disconnect
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除連線'**
  String get featuresInvoicesDisconnect;

  /// Web path: features.invoices.syncTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同步發票'**
  String get featuresInvoicesSyncTitle;

  /// Web path: features.invoices.period
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'民國期別'**
  String get featuresInvoicesPeriod;

  /// Web path: features.invoices.periodPlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'留白同步當期，例如 11512'**
  String get featuresInvoicesPeriodPlaceholder;

  /// Web path: features.invoices.sync
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同步'**
  String get featuresInvoicesSync;

  /// Web path: features.invoices.synced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入 {imported} 張，綁定 {matched} 張。'**
  String featuresInvoicesSynced(Object imported, Object matched);

  /// Web path: features.invoices.list
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票清單'**
  String get featuresInvoicesList;

  /// Web path: features.invoices.filter
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'按綁定狀態篩選'**
  String get featuresInvoicesFilter;

  /// Web path: features.invoices.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部'**
  String get featuresInvoicesAll;

  /// Web path: features.invoices.unlinked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未綁定'**
  String get featuresInvoicesUnlinked;

  /// Web path: features.invoices.linked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已綁定'**
  String get featuresInvoicesLinked;

  /// Web path: features.invoices.no_match
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有同日同額支出'**
  String get featuresInvoicesNoMatch;

  /// Web path: features.invoices.multiple_matches
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有多筆候選，待選擇'**
  String get featuresInvoicesMultipleMatches;

  /// Web path: features.invoices.released
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已解除綁定'**
  String get featuresInvoicesReleased;

  /// Web path: features.invoices.fully_covered
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已全額使用禮券，實付為零'**
  String get featuresInvoicesFullyCovered;

  /// Web path: features.invoices.pending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'待確認配對'**
  String get featuresInvoicesPending;

  /// Web path: features.invoices.personalOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'切換到個人帳本即可使用發票功能。'**
  String get featuresInvoicesPersonalOnly;

  /// Web path: features.invoices.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個分頁目前沒有發票。'**
  String get featuresInvoicesEmpty;

  /// Web path: features.invoices.emptyUnlinked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前沒有未綁定的發票。'**
  String get featuresInvoicesEmptyUnlinked;

  /// Web path: features.invoices.unknownSeller
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'店家未提供'**
  String get featuresInvoicesUnknownSeller;

  /// Web path: features.invoices.pagination
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票清單分頁'**
  String get featuresInvoicesPagination;

  /// Web path: features.invoices.previous
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上一頁'**
  String get featuresInvoicesPrevious;

  /// Web path: features.invoices.next
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下一頁'**
  String get featuresInvoicesNext;

  /// Web path: features.invoices.loading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'載入中'**
  String get featuresInvoicesLoading;

  /// Web path: features.invoices.detailTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票明細'**
  String get featuresInvoicesDetailTitle;

  /// Web path: features.invoices.openDetail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查看發票 {number}（{seller}）明細'**
  String featuresInvoicesOpenDetail(Object number, Object seller);

  /// Web path: features.invoices.detailUnavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前無法載入發票明細。'**
  String get featuresInvoicesDetailUnavailable;

  /// Web path: features.invoices.bindingChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這張發票的綁定已變更。'**
  String get featuresInvoicesBindingChanged;

  /// Web path: features.invoices.refreshingTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在更新交易記錄…'**
  String get featuresInvoicesRefreshingTransactions;

  /// Web path: features.invoices.transactionsRefreshFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前無法更新交易記錄。'**
  String get featuresInvoicesTransactionsRefreshFailed;

  /// Web path: features.invoices.issueDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開立日期 {date}'**
  String featuresInvoicesIssueDate(Object date);

  /// Web path: features.invoices.closeDetail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關閉發票明細'**
  String get featuresInvoicesCloseDetail;

  /// Web path: features.invoices.invoiceTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票總額'**
  String get featuresInvoicesInvoiceTotal;

  /// Web path: features.invoices.paidAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳實付'**
  String get featuresInvoicesPaidAmount;

  /// Web path: features.invoices.voucherAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'禮券折抵'**
  String get featuresInvoicesVoucherAmount;

  /// Web path: features.invoices.markFullyVoucherCovered
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全額以禮券折抵'**
  String get featuresInvoicesMarkFullyVoucherCovered;

  /// Web path: features.invoices.matchTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出配對'**
  String get featuresInvoicesMatchTitle;

  /// Web path: features.invoices.transactionDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出日期'**
  String get featuresInvoicesTransactionDate;

  /// Web path: features.invoices.transaction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳支出'**
  String get featuresInvoicesTransaction;

  /// Web path: features.invoices.chooseExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇支出'**
  String get featuresInvoicesChooseExpense;

  /// Web path: features.invoices.noExpenses
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這天沒有可綁定的支出'**
  String get featuresInvoicesNoExpenses;

  /// Web path: features.invoices.bindExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定支出'**
  String get featuresInvoicesBindExpense;

  /// Web path: features.invoices.unbindExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除綁定'**
  String get featuresInvoicesUnbindExpense;

  /// Web path: features.invoices.allocation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'品項分攤'**
  String get featuresInvoicesAllocation;

  /// Web path: features.invoices.allocationMethod
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這張發票的分攤方式'**
  String get featuresInvoicesAllocationMethod;

  /// Web path: features.invoices.noItems
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'店家未提供品項明細，支出按原交易分類計入。'**
  String get featuresInvoicesNoItems;

  /// Web path: features.invoices.pendingAllocation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請確認各品項實付，完成前以原交易分類計入。'**
  String get featuresInvoicesPendingAllocation;

  /// Web path: features.invoices.useTransactionCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沿用原交易分類'**
  String get featuresInvoicesUseTransactionCategory;

  /// Web path: features.invoices.itemsTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'品項明細'**
  String get featuresInvoicesItemsTitle;

  /// Web path: features.invoices.itemQuantity
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'數量 {quantity}'**
  String featuresInvoicesItemQuantity(Object quantity);

  /// Web path: features.invoices.itemUnitPrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'單價 {amount}'**
  String featuresInvoicesItemUnitPrice(Object amount);

  /// Web path: features.invoices.itemSubtotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原小計 {amount}'**
  String featuresInvoicesItemSubtotal(Object amount);

  /// Web path: features.invoices.unknownSubtotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'小計未提供'**
  String get featuresInvoicesUnknownSubtotal;

  /// Web path: features.invoices.itemAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'實付 {amount}'**
  String featuresInvoicesItemAmount(Object amount);

  /// Web path: features.invoices.itemAmountInput
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 實付金額'**
  String featuresInvoicesItemAmountInput(Object name);

  /// Web path: features.invoices.itemCategoryInput
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 支出分類'**
  String featuresInvoicesItemCategoryInput(Object name);

  /// Web path: features.invoices.amountProgress
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已分攤 {amount} ／ 實付 {total}'**
  String featuresInvoicesAmountProgress(Object amount, Object total);

  /// Web path: features.invoices.unallocatedAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {amount} 尚未分攤，這筆支出暫按原交易分類計入。'**
  String featuresInvoicesUnallocatedAmount(Object amount);

  /// Web path: features.invoices.saveAllocation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存分攤'**
  String get featuresInvoicesSaveAllocation;

  /// Web path: features.invoices.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已儲存'**
  String get featuresInvoicesSaved;

  /// Web path: asyncState.failedTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫時無法載入'**
  String get asyncStateFailedTitle;

  /// Web path: asyncState.failedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請確認網路連線後重試。'**
  String get asyncStateFailedHint;

  /// Web path: asyncState.expiredTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入已過期'**
  String get asyncStateExpiredTitle;

  /// Web path: asyncState.expiredHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在前往登入頁。若沒有自動跳轉，請按下方按鈕。'**
  String get asyncStateExpiredHint;

  /// Web path: asyncState.goToLogin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前往登入'**
  String get asyncStateGoToLogin;

  /// Web path: asyncState.forbiddenTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有權限'**
  String get asyncStateForbiddenTitle;

  /// Web path: asyncState.forbiddenHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個帳號無法查看此頁內容。'**
  String get asyncStateForbiddenHint;

  /// Web path: asyncState.backHome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'回到首頁'**
  String get asyncStateBackHome;

  /// Web path: asyncState.retry
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重試'**
  String get asyncStateRetry;

  /// Web path: asyncState.identityFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法確認登入身分，離線記帳暫停同步。'**
  String get asyncStateIdentityFailed;

  /// Web path: asyncState.ledgersFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法載入帳本清單，目前不能新增或修改資料。'**
  String get asyncStateLedgersFailed;

  /// Web path: auth.configFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法載入登入設定，部分登入方式可能沒有顯示。'**
  String get authConfigFailed;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+script+country codes are specified.
  switch (locale.toString()) {
    case 'zh_Hant_TW':
      return AppLocalizationsZhHantTw();
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
