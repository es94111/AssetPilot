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
  /// **'從消費通知建立草稿'**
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
  /// **'目前無法使用消費通知辨識。'**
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

  /// Web path: nav.reports
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'統計報表'**
  String get navReports;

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

  /// Web path: nav.admin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員'**
  String get navAdmin;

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

  /// Web path: shell.changelog.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀取版本資訊失敗'**
  String get shellChangelogLoadFailed;

  /// Web path: shell.changelog.upToDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已是最新版本'**
  String get shellChangelogUpToDate;

  /// Web path: shell.changelog.recentContent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近更新內容'**
  String get shellChangelogRecentContent;

  /// Web path: auth.loginButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入'**
  String get authLoginButton;

  /// Web path: auth.passkeyButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用 Passkey 登入'**
  String get authPasskeyButton;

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

  /// Web path: offlineDrafts.savedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已儲存為離線草稿 — 尚未入帳。稍後請前往「離線草稿」確認。'**
  String get offlineDraftsSavedHint;

  /// Web path: offlineDrafts.postedPhotoHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易已經記好，照片還沒上傳。連線後請到「離線草稿」補傳。'**
  String get offlineDraftsPostedPhotoHint;

  /// Web path: offlineDrafts.postedNoPhotoHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易已經記好，但照片沒有上傳，也沒辦法先存在手機。請到這筆交易重新加照片。'**
  String get offlineDraftsPostedNoPhotoHint;

  /// Web path: offlineDrafts.photoPending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'另有 {count} 張照片待補上傳'**
  String offlineDraftsPhotoPending(Object count);

  /// Web path: offlineDrafts.discardPostedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆交易已經在帳上，不會受影響。捨棄後，還沒上傳的照片不會補傳。'**
  String get offlineDraftsDiscardPostedHint;

  /// Web path: offlineDrafts.submitAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部送出'**
  String get offlineDraftsSubmitAll;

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

  /// Web path: auth.googleButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用 Google 登入'**
  String get authGoogleButton;

  /// Web path: auth.errors.loginFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入失敗'**
  String get authErrorsLoginFailed;

  /// Web path: auth.errors.googleStateFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法建立 Google 登入狀態'**
  String get authErrorsGoogleStateFailed;

  /// Web path: ui.settings.reload
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新讀取'**
  String get uiSettingsReload;

  /// Web path: ui.settings.notNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先不要'**
  String get uiSettingsNotNow;

  /// Web path: ui.settings.offline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在沒有網路，什麼都沒有改。連上後再試一次。'**
  String get uiSettingsOffline;

  /// Web path: ui.settings.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有改好。請重新讀取，看看現在的樣子再決定。'**
  String get uiSettingsUnsure;

  /// Web path: ui.settings.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有完成，什麼都沒有改。請過一會兒再試一次。'**
  String get uiSettingsFailed;

  /// Web path: ui.settings.unread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到'**
  String get uiSettingsUnread;

  /// Web path: ui.settings.showAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示全部 {count} 筆'**
  String uiSettingsShowAll(Object count);

  /// Web path: ui.settings.showLess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收起來'**
  String get uiSettingsShowLess;

  /// Web path: ui.settings.when
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{day} {time}'**
  String uiSettingsWhen(Object day, Object time);

  /// Web path: ui.settings.device.unknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'認不出來的裝置'**
  String get uiSettingsDeviceUnknown;

  /// Web path: ui.settings.safety.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在安不安全'**
  String get uiSettingsSafetyTitle;

  /// Web path: ui.settings.safety.good
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前安全'**
  String get uiSettingsSafetyGood;

  /// Web path: ui.settings.safety.goodHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {methods} 種方式可以登入，也有復原碼。弄丟一台裝置還是進得來。'**
  String uiSettingsSafetyGoodHint(Object methods);

  /// Web path: ui.settings.safety.single
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前安全，但只有一種登入方式'**
  String get uiSettingsSafetySingle;

  /// Web path: ui.settings.safety.singleHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'弄丟的話，要用復原碼救回帳號。多加一把 Passkey 會更方便。'**
  String get uiSettingsSafetySingleHint;

  /// Web path: ui.settings.safety.low
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原碼快用完了'**
  String get uiSettingsSafetyLow;

  /// Web path: ui.settings.safety.lowHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只剩 {count} 組。換一批新的，把舊的丟掉。'**
  String uiSettingsSafetyLowHint(Object count);

  /// Web path: ui.settings.safety.noCodes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還差一步：沒有復原碼'**
  String get uiSettingsSafetyNoCodes;

  /// Web path: ui.settings.safety.noCodesHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手機或 Passkey 弄丟時，要靠復原碼才救得回帳號。'**
  String get uiSettingsSafetyNoCodesHint;

  /// Web path: ui.settings.safety.risk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'弄丟就進不來了'**
  String get uiSettingsSafetyRisk;

  /// Web path: ui.settings.safety.riskHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只有一種登入方式，也沒有復原碼。現在就補一樣。'**
  String get uiSettingsSafetyRiskHint;

  /// Web path: ui.settings.safety.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登出後會進不來'**
  String get uiSettingsSafetyNone;

  /// Web path: ui.settings.safety.noneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個帳號還沒有登入方式。請先新增一把 Passkey，再登出或換裝置。'**
  String get uiSettingsSafetyNoneHint;

  /// Web path: ui.settings.safety.unknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫時沒辦法判斷'**
  String get uiSettingsSafetyUnknown;

  /// Web path: ui.settings.safety.unknownHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入方式或復原碼讀不到。你的帳號沒有改變。'**
  String get uiSettingsSafetyUnknownHint;

  /// Web path: ui.settings.safety.methods
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入方式'**
  String get uiSettingsSafetyMethods;

  /// Web path: ui.settings.safety.codes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原碼'**
  String get uiSettingsSafetyCodes;

  /// Web path: ui.settings.safety.devices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入中的裝置'**
  String get uiSettingsSafetyDevices;

  /// Web path: ui.settings.safety.methodCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 種'**
  String uiSettingsSafetyMethodCount(Object count);

  /// Web path: ui.settings.safety.codeCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剩 {count} 組'**
  String uiSettingsSafetyCodeCount(Object count);

  /// Web path: ui.settings.safety.deviceCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 台'**
  String uiSettingsSafetyDeviceCount(Object count);

  /// Web path: ui.settings.safety.zero
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有'**
  String get uiSettingsSafetyZero;

  /// Web path: ui.settings.safety.addPasskey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在新增 Passkey'**
  String get uiSettingsSafetyAddPasskey;

  /// Web path: ui.settings.safety.makeCodes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在產生復原碼'**
  String get uiSettingsSafetyMakeCodes;

  /// Web path: ui.settings.methods.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入方式'**
  String get uiSettingsMethodsTitle;

  /// Web path: ui.settings.methods.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用其中一種就能登入，這裡不用密碼。'**
  String get uiSettingsMethodsHint;

  /// Web path: ui.settings.methods.googleOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已綁定。要換成另一個 Google 帳號時，請先解除綁定。'**
  String get uiSettingsMethodsGoogleOn;

  /// Web path: ui.settings.methods.googleOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒綁定'**
  String get uiSettingsMethodsGoogleOff;

  /// Web path: ui.settings.methods.googleClosed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個網站沒有開放 Google 登入，目前不能綁定。'**
  String get uiSettingsMethodsGoogleClosed;

  /// Web path: ui.settings.methods.googleIdle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'以前綁定過，但這個網站現在沒有開放 Google 登入，不能用來登入。'**
  String get uiSettingsMethodsGoogleIdle;

  /// Web path: ui.settings.methods.googleUnread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到這個網站的登入設定。'**
  String get uiSettingsMethodsGoogleUnread;

  /// Web path: ui.settings.methods.link
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定 Google 帳號'**
  String get uiSettingsMethodsLink;

  /// Web path: ui.settings.methods.unlink
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除綁定'**
  String get uiSettingsMethodsUnlink;

  /// Web path: ui.settings.methods.linked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 帳號已綁定'**
  String get uiSettingsMethodsLinked;

  /// Web path: ui.settings.methods.linkFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有綁定成功，請再試一次。'**
  String get uiSettingsMethodsLinkFailed;

  /// Web path: ui.settings.methods.unlinkTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除綁定 Google？'**
  String get uiSettingsMethodsUnlinkTitle;

  /// Web path: ui.settings.methods.unlinkEffects.login
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後不能再用這個 Google 帳號登入'**
  String get uiSettingsMethodsUnlinkEffectsLogin;

  /// Web path: ui.settings.methods.unlinkEffects.keep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey、已登入的裝置和帳目都不會變'**
  String get uiSettingsMethodsUnlinkEffectsKeep;

  /// Web path: ui.settings.methods.unlinkEffects.again
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'隨時可以再綁定回來，或綁定另一個 Google 帳號'**
  String get uiSettingsMethodsUnlinkEffectsAgain;

  /// Web path: ui.settings.methods.unlinkBlocked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 是你唯一的登入方式，解除後就進不來了。請先新增一把 Passkey。'**
  String get uiSettingsMethodsUnlinkBlocked;

  /// Web path: ui.settings.methods.unlinked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已解除綁定 Google'**
  String get uiSettingsMethodsUnlinked;

  /// Web path: ui.settings.passkey.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有 Passkey'**
  String get uiSettingsPasskeyNone;

  /// Web path: ui.settings.passkey.noneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立後，用指紋、臉部或螢幕鎖就能登入。'**
  String get uiSettingsPasskeyNoneHint;

  /// Web path: ui.settings.passkey.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增 Passkey'**
  String get uiSettingsPasskeyAdd;

  /// Web path: ui.settings.passkey.made
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{day}建立'**
  String uiSettingsPasskeyMade(Object day);

  /// Web path: ui.settings.passkey.sheetHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 存在你的手機、電腦或密碼管理工具裡。'**
  String get uiSettingsPasskeySheetHint;

  /// Web path: ui.settings.passkey.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get uiSettingsPasskeyName;

  /// Web path: ui.settings.passkey.nameHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寫下是哪一台裝置，之後才認得出來。'**
  String get uiSettingsPasskeyNameHint;

  /// Web path: ui.settings.passkey.nameNeeded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請寫一個名稱。'**
  String get uiSettingsPasskeyNameNeeded;

  /// Web path: ui.settings.passkey.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好名稱'**
  String get uiSettingsPasskeySave;

  /// Web path: ui.settings.passkey.renamed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱改好了'**
  String get uiSettingsPasskeyRenamed;

  /// Web path: ui.settings.passkey.delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除'**
  String get uiSettingsPasskeyDelete;

  /// Web path: ui.settings.passkey.deleteTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除「{name}」？'**
  String uiSettingsPasskeyDeleteTitle(Object name);

  /// Web path: ui.settings.passkey.effectLogin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後不能再用它登入'**
  String get uiSettingsPasskeyEffectLogin;

  /// Web path: ui.settings.passkey.effectDevices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經登入的裝置不會被登出'**
  String get uiSettingsPasskeyEffectDevices;

  /// Web path: ui.settings.passkey.effectLocal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'裝置或密碼管理工具裡的那一份要自己刪'**
  String get uiSettingsPasskeyEffectLocal;

  /// Web path: ui.settings.passkey.lastBlocked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這是你唯一的登入方式，刪掉就進不來了。請先新增另一把 Passkey，或綁定 Google。'**
  String get uiSettingsPasskeyLastBlocked;

  /// Web path: ui.settings.passkey.deleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除「{name}」'**
  String uiSettingsPasskeyDeleted(Object name);

  /// Web path: ui.settings.passkey.unread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到 Passkey 清單'**
  String get uiSettingsPasskeyUnread;

  /// Web path: ui.settings.codes.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原碼'**
  String get uiSettingsCodesTitle;

  /// Web path: ui.settings.codes.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手機弄丟、Passkey 不見時，用一組復原碼就能救回帳號。每組只能用一次。'**
  String get uiSettingsCodesHint;

  /// Web path: ui.settings.codes.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有復原碼'**
  String get uiSettingsCodesNone;

  /// Web path: ui.settings.codes.left
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 組可以用'**
  String uiSettingsCodesLeft(Object count);

  /// Web path: ui.settings.codes.leftHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共 {total} 組，{day}產生'**
  String uiSettingsCodesLeftHint(Object total, Object day);

  /// Web path: ui.settings.codes.usedUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原碼都用完了'**
  String get uiSettingsCodesUsedUp;

  /// Web path: ui.settings.codes.make
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'產生復原碼'**
  String get uiSettingsCodesMake;

  /// Web path: ui.settings.codes.again
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換一批新的'**
  String get uiSettingsCodesAgain;

  /// Web path: ui.settings.codes.againTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換一批新的復原碼？'**
  String get uiSettingsCodesAgainTitle;

  /// Web path: ui.settings.codes.againOld
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在這 {count} 組會馬上失效，紙本和檔案都要換掉'**
  String uiSettingsCodesAgainOld(Object count);

  /// Web path: ui.settings.codes.againNew
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會給你 10 組新的，只顯示一次'**
  String get uiSettingsCodesAgainNew;

  /// Web path: ui.settings.codes.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應。新的可能已經產生，舊的也可能失效了，但這裡拿不到內容。請再產生一次，以最後看到的那一批為準。'**
  String get uiSettingsCodesUnsure;

  /// Web path: ui.settings.codes.showTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把復原碼存好'**
  String get uiSettingsCodesShowTitle;

  /// Web path: ui.settings.codes.showHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請立即妥善保存，這些復原碼只會顯示這一次。'**
  String get uiSettingsCodesShowHint;

  /// Web path: ui.settings.codes.where
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以印出來，或放進密碼管理工具。不要只存在這台裝置，也不要傳給別人。'**
  String get uiSettingsCodesWhere;

  /// Web path: ui.settings.codes.copy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'複製'**
  String get uiSettingsCodesCopy;

  /// Web path: ui.settings.codes.copied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已複製'**
  String get uiSettingsCodesCopied;

  /// Web path: ui.settings.codes.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我存好了'**
  String get uiSettingsCodesDone;

  /// Web path: ui.settings.codes.closeAnyway
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'抄好了，關掉'**
  String get uiSettingsCodesCloseAnyway;

  /// Web path: ui.settings.sessions.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入中的裝置'**
  String get uiSettingsSessionsTitle;

  /// Web path: ui.settings.sessions.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有不認得的，就把它登出。'**
  String get uiSettingsSessionsHint;

  /// Web path: ui.settings.sessions.here
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這台裝置'**
  String get uiSettingsSessionsHere;

  /// Web path: ui.settings.sessions.at
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{when} 登入'**
  String uiSettingsSessionsAt(Object when);

  /// Web path: ui.settings.sessions.ip
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'IP {ip}'**
  String uiSettingsSessionsIp(Object ip);

  /// Web path: ui.settings.sessions.end
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登出'**
  String get uiSettingsSessionsEnd;

  /// Web path: ui.settings.sessions.endName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登出 {name}'**
  String uiSettingsSessionsEndName(Object name);

  /// Web path: ui.settings.sessions.endTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登出這台裝置？'**
  String get uiSettingsSessionsEndTitle;

  /// Web path: ui.settings.sessions.effectNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'那台裝置馬上要重新登入才能用'**
  String get uiSettingsSessionsEffectNow;

  /// Web path: ui.settings.sessions.effectUnsent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'它如果有還沒上傳的帳，會留在那台裝置，重新登入同一個帳號後再送出'**
  String get uiSettingsSessionsEffectUnsent;

  /// Web path: ui.settings.sessions.effectMethod
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不是你的裝置時，也要刪掉不認得的 Passkey，它才進不來'**
  String get uiSettingsSessionsEffectMethod;

  /// Web path: ui.settings.sessions.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已登出「{name}」'**
  String uiSettingsSessionsDone(Object name);

  /// Web path: ui.settings.sessions.unread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到登入中的裝置'**
  String get uiSettingsSessionsUnread;

  /// Web path: ui.settings.sessions.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示全部 {count} 台'**
  String uiSettingsSessionsAll(Object count);

  /// Web path: ui.settings.logins.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入紀錄'**
  String get uiSettingsLoginsTitle;

  /// Web path: ui.settings.logins.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近 {count} 次成功的登入。'**
  String uiSettingsLoginsHint(Object count);

  /// Web path: ui.settings.logins.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有登入紀錄'**
  String get uiSettingsLoginsNone;

  /// Web path: ui.settings.logins.unread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到登入紀錄'**
  String get uiSettingsLoginsUnread;

  /// Web path: ui.settings.logins.admin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員身分'**
  String get uiSettingsLoginsAdmin;

  /// Web path: ui.settings.logins.local
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'內部網路'**
  String get uiSettingsLoginsLocal;

  /// Web path: ui.settings.logins.password
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'密碼'**
  String get uiSettingsLoginsPassword;

  /// Web path: ui.settings.logins.recovery
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原碼'**
  String get uiSettingsLoginsRecovery;

  /// Web path: ui.settings.logins.with
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用{method}'**
  String uiSettingsLoginsWith(Object method);

  /// Web path: ui.settings.profile.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'個人資料'**
  String get uiSettingsProfileTitle;

  /// Web path: ui.settings.profile.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示名稱'**
  String get uiSettingsProfileName;

  /// Web path: ui.settings.profile.nameHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共用帳本的成員會看到'**
  String get uiSettingsProfileNameHint;

  /// Web path: ui.settings.profile.nameSheet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改顯示名稱'**
  String get uiSettingsProfileNameSheet;

  /// Web path: ui.settings.profile.nameNeeded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請寫一個名稱。'**
  String get uiSettingsProfileNameNeeded;

  /// Web path: ui.settings.profile.nameSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱改好了'**
  String get uiSettingsProfileNameSaved;

  /// Web path: ui.settings.profile.email
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'電子郵件'**
  String get uiSettingsProfileEmail;

  /// Web path: ui.settings.profile.emailHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入和邀請都認這個信箱，不能改'**
  String get uiSettingsProfileEmailHint;

  /// Web path: ui.settings.profile.unset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有設定'**
  String get uiSettingsProfileUnset;

  /// Web path: ui.settings.profile.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好'**
  String get uiSettingsProfileSave;

  /// Web path: ui.settings.prefs.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳習慣'**
  String get uiSettingsPrefsTitle;

  /// Web path: ui.settings.prefs.timezone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時區'**
  String get uiSettingsPrefsTimezone;

  /// Web path: ui.settings.prefs.timezoneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'決定個人帳本的「今天」和每個月從哪裡算起'**
  String get uiSettingsPrefsTimezoneHint;

  /// Web path: ui.settings.prefs.timezoneSheet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改時區'**
  String get uiSettingsPrefsTimezoneSheet;

  /// Web path: ui.settings.prefs.timezoneBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'個人帳本的今天、本月和固定收支的日期，都照這個時區算。已經記的帳不會改日期。共用帳本有自己的時區，不受影響。'**
  String get uiSettingsPrefsTimezoneBody;

  /// Web path: ui.settings.prefs.timezoneHere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這台裝置在 {name}，'**
  String uiSettingsPrefsTimezoneHere(Object name);

  /// Web path: ui.settings.prefs.timezoneUse
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改成 {name}'**
  String uiSettingsPrefsTimezoneUse(Object name);

  /// Web path: ui.settings.prefs.timezoneSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時區改好了'**
  String get uiSettingsPrefsTimezoneSaved;

  /// Web path: ui.settings.prefs.timezoneNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}現在是 {time}'**
  String uiSettingsPrefsTimezoneNow(Object name, Object time);

  /// Web path: ui.settings.prefs.currency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預設幣別'**
  String get uiSettingsPrefsCurrency;

  /// Web path: ui.settings.prefs.currencyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增帳戶時先選這個'**
  String get uiSettingsPrefsCurrencyHint;

  /// Web path: ui.settings.prefs.currencySheet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改預設幣別'**
  String get uiSettingsPrefsCurrencySheet;

  /// Web path: ui.settings.prefs.currencyBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只是新增時先幫你選好，已經有的帳戶和交易不會換幣別。'**
  String get uiSettingsPrefsCurrencyBody;

  /// Web path: ui.settings.prefs.currencyBad
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請寫三個英文字母，例如 THB。'**
  String get uiSettingsPrefsCurrencyBad;

  /// Web path: ui.settings.prefs.currencySaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預設幣別改好了'**
  String get uiSettingsPrefsCurrencySaved;

  /// Web path: ui.settings.prefs.assist
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'智慧輔助'**
  String get uiSettingsPrefsAssist;

  /// Web path: ui.settings.prefs.assistHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳時建議分類，找出可能是固定收支的帳'**
  String get uiSettingsPrefsAssistHint;

  /// Web path: ui.settings.prefs.assistOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'智慧輔助已打開'**
  String get uiSettingsPrefsAssistOn;

  /// Web path: ui.settings.prefs.assistOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'智慧輔助已關閉'**
  String get uiSettingsPrefsAssistOff;

  /// Web path: ui.settings.data.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我的資料'**
  String get uiSettingsDataTitle;

  /// Web path: ui.settings.data.export
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出與備份'**
  String get uiSettingsDataExport;

  /// Web path: ui.settings.data.exportHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載交易，或把整份資料存成一個檔案'**
  String get uiSettingsDataExportHint;

  /// Web path: ui.settings.leave.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登出與刪除'**
  String get uiSettingsLeaveTitle;

  /// Web path: ui.settings.leave.signOutHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登出後，這台裝置要重新登入才能看帳。'**
  String get uiSettingsLeaveSignOutHint;

  /// Web path: ui.settings.leave.signOutRisk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你還沒有登入方式，登出後會進不來。請先新增一把 Passkey。'**
  String get uiSettingsLeaveSignOutRisk;

  /// Web path: ui.settings.leave.delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除我的帳號'**
  String get uiSettingsLeaveDelete;

  /// Web path: ui.settings.leave.deleteHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除帳號與個人帳本資料，完成後無法復原。'**
  String get uiSettingsLeaveDeleteHint;

  /// Web path: ui.settings.leave.deleteTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除我的帳號？'**
  String get uiSettingsLeaveDeleteTitle;

  /// Web path: ui.settings.leave.deleteBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號與個人帳本資料會刪除，完成後無法復原。請先匯出要保留的資料。'**
  String get uiSettingsLeaveDeleteBody;

  /// Web path: ui.settings.leave.effectBooks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'個人帳本的交易、帳戶、投資、發票與照片全部刪除'**
  String get uiSettingsLeaveEffectBooks;

  /// Web path: ui.settings.leave.effectShared
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你會離開共用的帳本，那些帳會留給其他成員'**
  String get uiSettingsLeaveEffectShared;

  /// Web path: ui.settings.leave.effectTools
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey、復原碼、通知、API 權杖和 AI 工具的連線全部失效'**
  String get uiSettingsLeaveEffectTools;

  /// Web path: ui.settings.leave.backup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先下載備份'**
  String get uiSettingsLeaveBackup;

  /// Web path: ui.settings.leave.confirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入 {email} 來確認'**
  String uiSettingsLeaveConfirm(Object email);

  /// Web path: ui.settings.leave.confirmHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入一樣的信箱，才能按刪除。'**
  String get uiSettingsLeaveConfirmHint;

  /// Web path: ui.settings.leave.forever
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'永久刪除帳號'**
  String get uiSettingsLeaveForever;

  /// Web path: ui.settings.notify.unread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到通知的狀態'**
  String get uiSettingsNotifyUnread;

  /// Web path: ui.settings.notify.kinds
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要通知哪些'**
  String get uiSettingsNotifyKinds;

  /// Web path: ui.settings.notify.kindsUnread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到通知的種類'**
  String get uiSettingsNotifyKindsUnread;

  /// Web path: ui.settings.notify.kindOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」會通知你'**
  String uiSettingsNotifyKindOn(Object name);

  /// Web path: ui.settings.notify.kindOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」不再通知'**
  String uiSettingsNotifyKindOff(Object name);

  /// Web path: ui.settings.notify.bill
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳單到期'**
  String get uiSettingsNotifyBill;

  /// Web path: ui.settings.notify.billHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡結帳日當天，這一期有刷卡才通知'**
  String get uiSettingsNotifyBillHint;

  /// Web path: ui.settings.notify.budget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算超標'**
  String get uiSettingsNotifyBudget;

  /// Web path: ui.settings.notify.budgetHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'花費超過預算時，每項預算每個月一次'**
  String get uiSettingsNotifyBudgetHint;

  /// Web path: ui.settings.notify.dividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利發放'**
  String get uiSettingsNotifyDividend;

  /// Web path: ui.settings.notify.dividendHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利發放日當天'**
  String get uiSettingsNotifyDividendHint;

  /// Web path: ui.settings.notify.devices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收通知的裝置'**
  String get uiSettingsNotifyDevices;

  /// Web path: ui.settings.notify.devicesHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換手機或不用的裝置，可以從這裡拿掉。'**
  String get uiSettingsNotifyDevicesHint;

  /// Web path: ui.settings.notify.devicesNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有裝置'**
  String get uiSettingsNotifyDevicesNone;

  /// Web path: ui.settings.notify.devicesNoneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'打開通知後，會出現在這裡，也可以傳一則測試。'**
  String get uiSettingsNotifyDevicesNoneHint;

  /// Web path: ui.settings.notify.devicesUnread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到收通知的裝置'**
  String get uiSettingsNotifyDevicesUnread;

  /// Web path: ui.settings.notify.since
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{when} 打開'**
  String uiSettingsNotifySince(Object when);

  /// Web path: ui.settings.notify.last
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次收到 {when}'**
  String uiSettingsNotifyLast(Object when);

  /// Web path: ui.settings.notify.never
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒收到過'**
  String get uiSettingsNotifyNever;

  /// Web path: ui.settings.notify.dead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'送不到，已經停了'**
  String get uiSettingsNotifyDead;

  /// Web path: ui.settings.notify.remove
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拿掉'**
  String get uiSettingsNotifyRemove;

  /// Web path: ui.settings.notify.removeName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拿掉 {name}'**
  String uiSettingsNotifyRemoveName(Object name);

  /// Web path: ui.settings.notify.removeTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拿掉這台裝置？'**
  String get uiSettingsNotifyRemoveTitle;

  /// Web path: ui.settings.notify.removeEffect
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'它不會再收到推播通知'**
  String get uiSettingsNotifyRemoveEffect;

  /// Web path: ui.settings.notify.removeKeep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'它不會被登出，帳目也不會變'**
  String get uiSettingsNotifyRemoveKeep;

  /// Web path: ui.settings.notify.removeAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'想再收到，要用那台裝置重新打開通知'**
  String get uiSettingsNotifyRemoveAgain;

  /// Web path: ui.settings.notify.removed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已拿掉「{name}」'**
  String uiSettingsNotifyRemoved(Object name);

  /// Web path: ui.settings.notify.test
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'傳送測試通知'**
  String get uiSettingsNotifyTest;

  /// Web path: ui.settings.notify.testSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'測試通知送到 {count} 台裝置了。沒看到的話，看看是不是開了勿擾模式。'**
  String uiSettingsNotifyTestSent(Object count);

  /// Web path: ui.settings.notify.testFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'測試通知送不出去：{reason}'**
  String uiSettingsNotifyTestFailed(Object reason);

  /// Web path: ui.settings.notify.testUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有送出去。看看裝置有沒有跳出通知。'**
  String get uiSettingsNotifyTestUnsure;

  /// Web path: ui.settings.home.you
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你和一起記帳的人'**
  String get uiSettingsHomeYou;

  /// Web path: ui.settings.home.accountHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入方式、復原碼、裝置、時區、登出'**
  String get uiSettingsHomeAccountHint;

  /// Web path: ui.settings.home.ledgersHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和誰一起記帳、每個人能做什麼'**
  String get uiSettingsHomeLedgersHint;

  /// Web path: ui.settings.home.safety.good
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'安全'**
  String get uiSettingsHomeSafetyGood;

  /// Web path: ui.settings.home.safety.single
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'安全'**
  String get uiSettingsHomeSafetySingle;

  /// Web path: ui.settings.home.safety.low
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原碼快用完'**
  String get uiSettingsHomeSafetyLow;

  /// Web path: ui.settings.home.safety.noCodes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有復原碼'**
  String get uiSettingsHomeSafetyNoCodes;

  /// Web path: ui.settings.home.safety.risk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需要處理'**
  String get uiSettingsHomeSafetyRisk;

  /// Web path: ui.settings.home.safety.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需要處理'**
  String get uiSettingsHomeSafetyNone;

  /// Web path: ui.settings.home.push.on
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已打開'**
  String get uiSettingsHomePushOn;

  /// Web path: ui.settings.home.push.off
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有打開'**
  String get uiSettingsHomePushOff;

  /// Web path: ui.settings.home.look
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'畫面'**
  String get uiSettingsHomeLook;

  /// Web path: ui.settings.home.lookHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'馬上生效，只影響這台裝置。'**
  String get uiSettingsHomeLookHint;

  /// Web path: ui.settings.home.books
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳'**
  String get uiSettingsHomeBooks;

  /// Web path: ui.settings.home.categoriesHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入和支出怎麼分'**
  String get uiSettingsHomeCategoriesHint;

  /// Web path: ui.settings.home.tagsHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'替交易加上自己的記號'**
  String get uiSettingsHomeTagsHint;

  /// Web path: ui.settings.home.transferHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載備份，或把別處的資料放進來'**
  String get uiSettingsHomeTransferHint;

  /// Web path: ui.settings.home.links
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和其他工具連線'**
  String get uiSettingsHomeLinks;

  /// Web path: ui.settings.home.aiHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讓 ChatGPT、Claude 查帳或記帳'**
  String get uiSettingsHomeAiHint;

  /// Web path: ui.settings.home.apiHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用自己的程式或捷徑記帳'**
  String get uiSettingsHomeApiHint;

  /// Web path: ui.settings.home.site
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'服務資訊'**
  String get uiSettingsHomeSite;

  /// Web path: ui.settings.home.adminHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用者、註冊、寄信與排程'**
  String get uiSettingsHomeAdminHint;

  /// Web path: ui.settings.home.account
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號與安全'**
  String get uiSettingsHomeAccount;

  /// Web path: ui.settings.home.ledgers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本與成員'**
  String get uiSettingsHomeLedgers;

  /// Web path: settings.account.passkeyTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 管理'**
  String get settingsAccountPasskeyTitle;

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

  /// Web path: settings.account.reauth.relogin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新登入'**
  String get settingsAccountReauthRelogin;

  /// Web path: settings.account.unknownDevice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未知裝置'**
  String get settingsAccountUnknownDevice;

  /// Web path: settings.account.noSessions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'尚無登入裝置紀錄'**
  String get settingsAccountNoSessions;

  /// Web path: settings.account.deleteTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除帳號'**
  String get settingsAccountDeleteTitle;

  /// Web path: dashboard.uncategorized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未分類'**
  String get dashboardUncategorized;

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

  /// Web path: public.common.lastUpdated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後更新日期：{date}'**
  String publicCommonLastUpdated(Object date);

  /// Web path: public.common.dates.apiCredits
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'2026 年 12 月 27 日'**
  String get publicCommonDatesApiCredits;

  /// Web path: ui.entry.place
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳目存在這個網站自己的資料庫，由管理員保管。'**
  String get uiEntryPlace;

  /// Web path: ui.entry.login.line
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入後繼續記帳'**
  String get uiEntryLoginLine;

  /// Web path: ui.entry.login.invite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入後就能打開共用帳本的邀請'**
  String get uiEntryLoginInvite;

  /// Web path: ui.entry.login.noGoogle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前可使用 Passkey 登入。'**
  String get uiEntryLoginNoGoogle;

  /// Web path: ui.entry.login.stuck
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登不進去？'**
  String get uiEntryLoginStuck;

  /// Web path: ui.entry.login.recoverTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用復原碼救回帳號'**
  String get uiEntryLoginRecoverTitle;

  /// Web path: ui.entry.login.recoverHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換了手機，或 Passkey 不見了。要有之前存好的復原碼。'**
  String get uiEntryLoginRecoverHint;

  /// Web path: ui.entry.login.passkeyTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'什麼是 Passkey'**
  String get uiEntryLoginPasskeyTitle;

  /// Web path: ui.entry.login.passkeyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用指紋、臉部或螢幕鎖登入，不用記密碼。只能在建立過的裝置，或有同步的裝置上使用。'**
  String get uiEntryLoginPasskeyHint;

  /// Web path: ui.entry.login.firstTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第一次來'**
  String get uiEntryLoginFirstTitle;

  /// Web path: ui.entry.login.firstOpen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'首次使用支援註冊的登入方式，就會幫你建立帳號。'**
  String get uiEntryLoginFirstOpen;

  /// Web path: ui.entry.login.firstList
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請管理員先加入你的信箱，再用相同信箱註冊。若使用 Apple 的「隱藏我的電子郵件」，請提供 Apple 為此服務產生的轉寄地址。'**
  String get uiEntryLoginFirstList;

  /// Web path: ui.entry.login.firstClosed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡目前不開放新帳號。已有帳號的話，請用原本的方式登入。'**
  String get uiEntryLoginFirstClosed;

  /// Web path: ui.entry.login.configTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入方式沒有全部載入'**
  String get uiEntryLoginConfigTitle;

  /// Web path: ui.entry.login.configHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請重新載入登入方式後再試一次。'**
  String get uiEntryLoginConfigHint;

  /// Web path: ui.entry.problem.network.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上網站'**
  String get uiEntryProblemNetworkTitle;

  /// Web path: ui.entry.problem.network.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檢查網路後再試一次。你的帳目都還在。'**
  String get uiEntryProblemNetworkHint;

  /// Web path: ui.entry.problem.server.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器暫時沒有回應'**
  String get uiEntryProblemServerTitle;

  /// Web path: ui.entry.problem.server.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你的帳目都還在，請過一會兒再試一次。'**
  String get uiEntryProblemServerHint;

  /// Web path: ui.entry.problem.tooMany.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'試太多次了'**
  String get uiEntryProblemTooManyTitle;

  /// Web path: ui.entry.problem.tooMany.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'為了安全先暫停一下，請 15 分鐘後再試。'**
  String get uiEntryProblemTooManyHint;

  /// Web path: ui.entry.problem.disabled.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個帳號被停用了'**
  String get uiEntryProblemDisabledTitle;

  /// Web path: ui.entry.problem.disabled.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'停用期間無法登入，帳目仍會保留。需要協助時，請查看網站的聯絡方式。'**
  String get uiEntryProblemDisabledHint;

  /// Web path: ui.entry.problem.setupUnfinished.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個網站還沒有設定好'**
  String get uiEntryProblemSetupUnfinishedTitle;

  /// Web path: ui.entry.problem.setupUnfinished.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請架設的人先完成首次設定。'**
  String get uiEntryProblemSetupUnfinishedHint;

  /// Web path: ui.entry.problem.human.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請先完成真人驗證'**
  String get uiEntryProblemHumanTitle;

  /// Web path: ui.entry.problem.human.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'勾選按鈕上方的方塊，再登入一次。'**
  String get uiEntryProblemHumanHint;

  /// Web path: ui.entry.problem.humanDown.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'真人驗證暫時不能用'**
  String get uiEntryProblemHumanDownTitle;

  /// Web path: ui.entry.problem.googleExpired.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入放太久了'**
  String get uiEntryProblemGoogleExpiredTitle;

  /// Web path: ui.entry.problem.googleExpired.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'視窗開太久，或同時開了兩個登入頁。再按一次就可以。'**
  String get uiEntryProblemGoogleExpiredHint;

  /// Web path: ui.entry.problem.googleRejected.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 沒有完成登入'**
  String get uiEntryProblemGoogleRejectedTitle;

  /// Web path: ui.entry.problem.googleRejected.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請再試一次，或改用先前設定的登入方式。'**
  String get uiEntryProblemGoogleRejectedHint;

  /// Web path: ui.entry.problem.googleSetup.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入還沒有設定好'**
  String get uiEntryProblemGoogleSetupTitle;

  /// Web path: ui.entry.problem.googleSetup.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請改用先前設定的登入方式。'**
  String get uiEntryProblemGoogleSetupHint;

  /// Web path: ui.entry.problem.googleUnverified.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 帳號的信箱還沒有驗證'**
  String get uiEntryProblemGoogleUnverifiedTitle;

  /// Web path: ui.entry.problem.googleUnverified.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先到 Google 完成信箱驗證，再回來登入。'**
  String get uiEntryProblemGoogleUnverifiedHint;

  /// Web path: ui.entry.problem.otherGoogle.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個信箱連結的是另一個 Google 帳號'**
  String get uiEntryProblemOtherGoogleTitle;

  /// Web path: ui.entry.problem.otherGoogle.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請換成原本的 Google 帳號，或用 Passkey 登入，再到帳號設定更換。'**
  String get uiEntryProblemOtherGoogleHint;

  /// Web path: ui.entry.problem.emailNotAllowed.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個信箱還不能註冊'**
  String get uiEntryProblemEmailNotAllowedTitle;

  /// Web path: ui.entry.problem.emailNotAllowed.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已有帳號的話，請用原本的方式登入。第一次註冊時，請使用管理員已允許的信箱。'**
  String get uiEntryProblemEmailNotAllowedHint;

  /// Web path: ui.entry.problem.registrationClosed.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡目前不開放新帳號'**
  String get uiEntryProblemRegistrationClosedTitle;

  /// Web path: ui.entry.problem.registrationClosed.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡只開放既有帳號登入。請使用原本的登入方式。'**
  String get uiEntryProblemRegistrationClosedHint;

  /// Web path: ui.entry.problem.google.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入沒有成功'**
  String get uiEntryProblemGoogleTitle;

  /// Web path: ui.entry.problem.google.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請再試一次，或改用先前設定的登入方式。'**
  String get uiEntryProblemGoogleHint;

  /// Web path: ui.entry.problem.passkeyCancelled.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 登入沒有完成'**
  String get uiEntryProblemPasskeyCancelledTitle;

  /// Web path: ui.entry.problem.passkeyExpired.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這次登入放太久了'**
  String get uiEntryProblemPasskeyExpiredTitle;

  /// Web path: ui.entry.problem.passkeyExpired.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再按一次就可以。'**
  String get uiEntryProblemPasskeyExpiredHint;

  /// Web path: ui.entry.problem.passkeyUnknown.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這把 Passkey 在這裡不能用'**
  String get uiEntryProblemPasskeyUnknownTitle;

  /// Web path: ui.entry.problem.passkeyUnknown.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'它可能已經被移除。請換另一把 Passkey，或用復原碼救回帳號。'**
  String get uiEntryProblemPasskeyUnknownHint;

  /// Web path: ui.entry.problem.passkeyRejected.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 沒有通過檢查'**
  String get uiEntryProblemPasskeyRejectedTitle;

  /// Web path: ui.entry.problem.passkeyRejected.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請再試一次。還是不行的話，換另一把 Passkey，或用復原碼救回帳號。'**
  String get uiEntryProblemPasskeyRejectedHint;

  /// Web path: ui.entry.problem.passkey.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 登入沒有成功'**
  String get uiEntryProblemPasskeyTitle;

  /// Web path: ui.entry.problem.passkey.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請再試一次。還是不行的話，用復原碼救回帳號。'**
  String get uiEntryProblemPasskeyHint;

  /// Web path: ui.app.entry.wait.google
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請在瀏覽器完成 Google 登入，完成後會回到這裡。'**
  String get uiAppEntryWaitGoogle;

  /// Web path: ui.app.entry.wait.passkey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請在瀏覽器完成確認，完成後會回到這裡。'**
  String get uiAppEntryWaitPasskey;

  /// Web path: ui.app.entry.wait.closed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'瀏覽器已經關掉的話，按「取消」再登入一次。'**
  String get uiAppEntryWaitClosed;

  /// Web path: ui.app.entry.lapsed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入已經失效，再登入一次就能繼續'**
  String get uiAppEntryLapsed;

  /// Web path: ui.app.entry.server.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'App 連到哪裡'**
  String get uiAppEntryServerTitle;

  /// Web path: ui.app.entry.server.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{host}。這是固定的，不能在 App 裡更改。'**
  String uiAppEntryServerHint(Object host);

  /// Web path: ui.app.entry.problem.browser.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'瀏覽器沒有打開'**
  String get uiAppEntryProblemBrowserTitle;

  /// Web path: ui.app.entry.problem.browser.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請確認手機裝了瀏覽器，例如 Chrome 或 Safari，再按一次。'**
  String get uiAppEntryProblemBrowserHint;

  /// Web path: ui.app.entry.problem.google.unfinished.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入沒有完成'**
  String get uiAppEntryProblemGoogleUnfinishedTitle;

  /// Web path: ui.app.entry.problem.google.unfinished.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可能是取消了，或等超過五分鐘。要登入就再按一次。'**
  String get uiAppEntryProblemGoogleUnfinishedHint;

  /// Web path: ui.app.entry.problem.passkey.unfinished.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可能是取消了，或等超過五分鐘。再按一次，或看下面的「登不進去？」。'**
  String get uiAppEntryProblemPasskeyUnfinishedHint;

  /// Web path: ui.app.entry.problem.human.down.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可能是網路擋住了。換個網路，或過一會兒再試。'**
  String get uiAppEntryProblemHumanDownHint;

  /// Web path: ui.app.entry.problem.origin.setup.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器還沒有開放 App 登入'**
  String get uiAppEntryProblemOriginSetupTitle;

  /// Web path: ui.app.entry.problem.origin.setup.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請先用瀏覽器開啟平常登入的網站。'**
  String get uiAppEntryProblemOriginSetupHint;

  /// Web path: ui.app.entry.problem.integrity.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個 App 沒有通過安全檢查'**
  String get uiAppEntryProblemIntegrityTitle;

  /// Web path: ui.app.entry.problem.integrity.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請從 Google Play 安裝官方的 AssetPilot 再試一次，或改用 Passkey。'**
  String get uiAppEntryProblemIntegrityHint;

  /// Web path: ui.app.entry.problem.apple.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Apple 登入沒有成功'**
  String get uiAppEntryProblemAppleTitle;

  /// Web path: ui.app.entry.problem.apple.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請再試一次，或改用先前設定的登入方式。'**
  String get uiAppEntryProblemAppleHint;

  /// Web path: ui.app.start.add.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記下今天的午餐'**
  String get uiAppStartAddTitle;

  /// Web path: ui.app.start.home.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月還能花多少？'**
  String get uiAppStartHomeTitle;

  /// Web path: public.home.tagline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'個人資產管理'**
  String get publicHomeTagline;

  /// Web path: public.apiCreditsPage.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 使用與授權'**
  String get publicApiCreditsPageTitle;

  /// Web path: public.apiCreditsPage.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡列出 AssetPilot 會用到的外部服務，以及什麼時候會用到。完整的資料用途與其他選用整合，請看隱私權政策。'**
  String get publicApiCreditsPageDescription;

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

  /// Web path: public.apiCreditsPage.serviceKinds.push
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手機通知'**
  String get publicApiCreditsPageServiceKindsPush;

  /// Web path: public.apiCreditsPage.serviceKinds.protect
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'安全與診斷'**
  String get publicApiCreditsPageServiceKindsProtect;

  /// Web path: public.apiCreditsPage.transparencyText
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不同功能會送出完成該功能所需的資料。以下說明各項傳輸的時機與範圍。'**
  String get publicApiCreditsPageTransparencyText;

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

  /// Web path: features.common.account
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶'**
  String get featuresCommonAccount;

  /// Web path: features.common.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get featuresCommonDate;

  /// Web path: features.common.note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備註'**
  String get featuresCommonNote;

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

  /// Web path: features.common.currency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別'**
  String get featuresCommonCurrency;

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

  /// Web path: features.common.excludeFromStats
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不計入統計'**
  String get featuresCommonExcludeFromStats;

  /// Web path: ui.categories.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增分類'**
  String get uiCategoriesAdd;

  /// Web path: ui.categories.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯分類'**
  String get uiCategoriesEdit;

  /// Web path: ui.categories.countHead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年用了幾筆'**
  String get uiCategoriesCountHead;

  /// Web path: ui.categories.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆'**
  String uiCategoriesCount(Object count);

  /// Web path: ui.categories.countNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'父分類的筆數包含底下的子分類。'**
  String get uiCategoriesCountNote;

  /// Web path: ui.categories.search
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋分類'**
  String get uiCategoriesSearch;

  /// Web path: ui.categories.searchNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到「{keyword}」'**
  String uiCategoriesSearchNone(Object keyword);

  /// Web path: ui.categories.searchClear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除搜尋'**
  String get uiCategoriesSearchClear;

  /// Web path: ui.categories.sort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'調整順序'**
  String get uiCategoriesSort;

  /// Web path: ui.categories.emptyExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有支出分類'**
  String get uiCategoriesEmptyExpense;

  /// Web path: ui.categories.emptyIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有收入分類'**
  String get uiCategoriesEmptyIncome;

  /// Web path: ui.categories.emptyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增之後，記帳時就能選。'**
  String get uiCategoriesEmptyHint;

  /// Web path: ui.categories.emptyViewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本的人新增之後，就會出現在這裡。'**
  String get uiCategoriesEmptyViewer;

  /// Web path: ui.categories.restore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加回預設分類'**
  String get uiCategoriesRestore;

  /// Web path: ui.categories.restored
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加回了 {count} 個分類'**
  String uiCategoriesRestored(Object count);

  /// Web path: ui.categories.restoredNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預設分類都在，沒有需要加回的。'**
  String get uiCategoriesRestoredNone;

  /// Web path: ui.categories.form.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get uiCategoriesFormName;

  /// Web path: ui.categories.form.needName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入名稱'**
  String get uiCategoriesFormNeedName;

  /// Web path: ui.categories.form.nameUsed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經有「{name}」了，換一個名稱'**
  String uiCategoriesFormNameUsed(Object name);

  /// Web path: ui.categories.form.iconHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'圖示會依名稱自動換'**
  String get uiCategoriesFormIconHint;

  /// Web path: ui.categories.form.parent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'放在哪裡'**
  String get uiCategoriesFormParent;

  /// Web path: ui.categories.form.top
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最上層'**
  String get uiCategoriesFormTop;

  /// Web path: ui.categories.form.under
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」底下'**
  String uiCategoriesFormUnder(Object name);

  /// Web path: ui.categories.form.parentHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只能分兩層。'**
  String get uiCategoriesFormParentHint;

  /// Web path: ui.categories.form.hasChildren
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'底下有子分類，不能再放到別的分類底下。'**
  String get uiCategoriesFormHasChildren;

  /// Web path: ui.categories.form.color
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顏色'**
  String get uiCategoriesFormColor;

  /// Web path: ui.categories.form.auto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動，依名稱'**
  String get uiCategoriesFormAuto;

  /// Web path: ui.categories.form.other
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'灰色'**
  String get uiCategoriesFormOther;

  /// Web path: ui.categories.form.custom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前的顏色'**
  String get uiCategoriesFormCustom;

  /// Web path: ui.categories.form.color1
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'橘色'**
  String get uiCategoriesFormColor1;

  /// Web path: ui.categories.form.color2
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'藍綠色'**
  String get uiCategoriesFormColor2;

  /// Web path: ui.categories.form.color3
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'莓紅色'**
  String get uiCategoriesFormColor3;

  /// Web path: ui.categories.form.color4
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'天藍色'**
  String get uiCategoriesFormColor4;

  /// Web path: ui.categories.form.color5
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'橄欖色'**
  String get uiCategoriesFormColor5;

  /// Web path: ui.categories.form.color6
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'紫色'**
  String get uiCategoriesFormColor6;

  /// Web path: ui.categories.form.color7
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'草綠色'**
  String get uiCategoriesFormColor7;

  /// Web path: ui.categories.form.color8
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'咖啡色'**
  String get uiCategoriesFormColor8;

  /// Web path: ui.categories.form.color9
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'深藍色'**
  String get uiCategoriesFormColor9;

  /// Web path: ui.categories.form.color10
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'淡紫色'**
  String get uiCategoriesFormColor10;

  /// Web path: ui.categories.form.used
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年 {year} 筆，全部 {total} 筆'**
  String uiCategoriesFormUsed(Object year, Object total);

  /// Web path: ui.categories.form.usedAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部 {total} 筆'**
  String uiCategoriesFormUsedAll(Object total);

  /// Web path: ui.categories.form.unused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有交易用到'**
  String get uiCategoriesFormUnused;

  /// Web path: ui.categories.form.see
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看這些交易'**
  String get uiCategoriesFormSee;

  /// Web path: ui.categories.form.addChild
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增子分類'**
  String get uiCategoriesFormAddChild;

  /// Web path: ui.categories.form.gone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個分類已經被刪掉了'**
  String get uiCategoriesFormGone;

  /// Web path: ui.categories.form.updated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已改好「{name}」'**
  String uiCategoriesFormUpdated(Object name);

  /// Web path: ui.categories.form.created
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已新增「{name}」'**
  String uiCategoriesFormCreated(Object name);

  /// Web path: ui.categories.arrange.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳選分類時，也照這個順序。'**
  String get uiCategoriesArrangeHint;

  /// Web path: ui.categories.arrange.which
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要排哪一層'**
  String get uiCategoriesArrangeWhich;

  /// Web path: ui.categories.arrange.top
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最上層的分類'**
  String get uiCategoriesArrangeTop;

  /// Web path: ui.categories.arrange.toTop
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把「{name}」移到最上面'**
  String uiCategoriesArrangeToTop(Object name);

  /// Web path: ui.categories.arrange.up
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把「{name}」往上移'**
  String uiCategoriesArrangeUp(Object name);

  /// Web path: ui.categories.arrange.down
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把「{name}」往下移'**
  String uiCategoriesArrangeDown(Object name);

  /// Web path: ui.categories.arrange.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'順序存好了'**
  String get uiCategoriesArrangeDone;

  /// Web path: ui.categories.arrange.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一層不到兩個分類，不用排。'**
  String get uiCategoriesArrangeNone;

  /// Web path: ui.categories.del.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除「{name}」？'**
  String uiCategoriesDelTitle(Object name);

  /// Web path: ui.categories.del.checking
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在看有沒有交易用到…'**
  String get uiCategoriesDelChecking;

  /// Web path: ui.categories.del.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到這個分類有幾筆交易，先不刪。'**
  String get uiCategoriesDelFailed;

  /// Web path: ui.categories.del.used
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 筆交易用到「{name}」，要先改到別的分類才能刪。只改分類，日期和金額都不變。'**
  String uiCategoriesDelUsed(Object count, Object name);

  /// Web path: ui.categories.del.usedChildren
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」和底下的子分類共有 {count} 筆交易，要先改到別的分類才能刪。只改分類，日期和金額都不變。'**
  String uiCategoriesDelUsedChildren(Object name, Object count);

  /// Web path: ui.categories.del.target
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改到哪個分類'**
  String get uiCategoriesDelTarget;

  /// Web path: ui.categories.del.needTarget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先選要改到哪個分類'**
  String get uiCategoriesDelNeedTarget;

  /// Web path: ui.categories.del.noTarget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有其他同類的分類可以改。先新增一個，再回來刪除。'**
  String get uiCategoriesDelNoTarget;

  /// Web path: ui.categories.del.moveAndDelete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改好並刪除'**
  String get uiCategoriesDelMoveAndDelete;

  /// Web path: ui.categories.del.moving
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已改 {done} 筆，還有 {left} 筆…'**
  String uiCategoriesDelMoving(Object done, Object left);

  /// Web path: ui.categories.del.children
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會一起刪除 {count} 個子分類：{names}'**
  String uiCategoriesDelChildren(Object count, Object names);

  /// Web path: ui.categories.del.noTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有交易用到它，記好的帳都不受影響。'**
  String get uiCategoriesDelNoTransactions;

  /// Web path: ui.categories.del.invoice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票品項如果選了它，會變成還沒分類。'**
  String get uiCategoriesDelInvoice;

  /// Web path: ui.categories.del.rules
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定收支「{names}」也用這個分類，刪掉後會停止自動記帳。請先換一個分類。'**
  String uiCategoriesDelRules(Object names);

  /// Web path: ui.categories.del.rulesLink
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去換分類'**
  String get uiCategoriesDelRulesLink;

  /// Web path: ui.categories.del.plans
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用到它的預算和存錢目標（{names}）會找不到分類，要重新選。'**
  String uiCategoriesDelPlans(Object names);

  /// Web path: ui.categories.del.budget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月的預算'**
  String get uiCategoriesDelBudget;

  /// Web path: ui.categories.del.partly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 筆不能從這裡改，分類還沒刪。請到交易頁修改後再試一次。'**
  String uiCategoriesDelPartly(Object count);

  /// Web path: ui.categories.del.conflict
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有交易剛被別人改過，分類還沒刪。已經改好的會留著，再試一次會接著改。'**
  String get uiCategoriesDelConflict;

  /// Web path: ui.categories.del.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定做到哪裡。再試一次會先核對，接著做完。'**
  String get uiCategoriesDelUnsure;

  /// Web path: ui.categories.del.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除「{name}」'**
  String uiCategoriesDelDone(Object name);

  /// Web path: ui.categories.headExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出分類'**
  String get uiCategoriesHeadExpense;

  /// Web path: ui.categories.headIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入分類'**
  String get uiCategoriesHeadIncome;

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

  /// Web path: features.recurring.fxFeeLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'海外手續費（TWD）'**
  String get featuresRecurringFxFeeLabel;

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

  /// Web path: ui.plan.day
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月 {day} 日'**
  String uiPlanDay(Object month, Object day);

  /// Web path: ui.plan.dayYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年 {month} 月 {day} 日'**
  String uiPlanDayYear(Object year, Object month, Object day);

  /// Web path: ui.plan.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好'**
  String get uiPlanSave;

  /// Web path: ui.plan.saveChanges
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好修改'**
  String get uiPlanSaveChanges;

  /// Web path: ui.plan.delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除'**
  String get uiPlanDelete;

  /// Web path: ui.plan.noUndo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除後不能復原。'**
  String get uiPlanNoUndo;

  /// Web path: ui.plan.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有存好。按「再試一次」會先核對，不會存成兩筆。'**
  String get uiPlanUnsure;

  /// Web path: ui.plan.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯'**
  String get uiPlanEdit;

  /// Web path: ui.budget.totalName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總預算'**
  String get uiBudgetTotalName;

  /// Web path: ui.budget.fixed.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定支出'**
  String get uiBudgetFixedTitle;

  /// Web path: ui.budget.fixed.share
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平均每月 {amount}，占總預算的 {percent}%'**
  String uiBudgetFixedShare(Object amount, Object percent);

  /// Web path: ui.budget.fixed.over
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平均每月 {amount}，比總預算多 {over}'**
  String uiBudgetFixedOver(Object amount, Object over);

  /// Web path: ui.budget.fixed.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平均每月 {amount}'**
  String uiBudgetFixedMonthly(Object amount);

  /// Web path: ui.budget.fixed.stopped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆固定支出停住了，不會自動記帳。'**
  String uiBudgetFixedStopped(Object count);

  /// Web path: ui.budget.fixed.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 筆，共 {amount}'**
  String uiBudgetFixedMore(Object count, Object amount);

  /// Web path: ui.budget.fixed.allPaid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月的都扣完了。'**
  String get uiBudgetFixedAllPaid;

  /// Web path: ui.goals.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有存錢目標'**
  String get uiGoalsEmpty;

  /// Web path: ui.goals.remaining
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還差 {amount}'**
  String uiGoalsRemaining(Object amount);

  /// Web path: ui.goals.finish
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month}存到'**
  String uiGoalsFinish(Object month);

  /// Web path: ui.goals.onTime
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和目標同一個月'**
  String get uiGoalsOnTime;

  /// Web path: ui.goals.paceSoon
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'滿兩週後估算'**
  String get uiGoalsPaceSoon;

  /// Web path: ui.goals.paceNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒開始存'**
  String get uiGoalsPaceNone;

  /// Web path: ui.goals.paceFar
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'50 年內存不到'**
  String get uiGoalsPaceFar;

  /// Web path: ui.goals.plan.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有貸款'**
  String get uiGoalsPlanEmpty;

  /// Web path: ui.goals.paceFlat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定目標後沒有變多'**
  String get uiGoalsPaceFlat;

  /// Web path: ui.recurring.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增固定收支'**
  String get uiRecurringAdd;

  /// Web path: ui.recurring.resume
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'恢復'**
  String get uiRecurringResume;

  /// Web path: ui.recurring.pause
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫停'**
  String get uiRecurringPause;

  /// Web path: ui.recurring.statsOut
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不計入統計'**
  String get uiRecurringStatsOut;

  /// Web path: ui.recurring.statsIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'計入統計'**
  String get uiRecurringStatsIn;

  /// Web path: ui.recurring.missedMany
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從 {date}起有 {count} 期還沒記。'**
  String uiRecurringMissedMany(Object date, Object count);

  /// Web path: ui.recurring.missedOne
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date}這一期還沒記。'**
  String uiRecurringMissedOne(Object date);

  /// Web path: ui.recurring.catchUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在補記'**
  String get uiRecurringCatchUp;

  /// Web path: ui.recurring.trouble
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆沒有自動記帳'**
  String uiRecurringTrouble(Object count);

  /// Web path: ui.recurring.soon
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接下來 7 天'**
  String get uiRecurringSoon;

  /// Web path: ui.recurring.caughtUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補記了 {count} 筆'**
  String uiRecurringCaughtUp(Object count);

  /// Web path: ui.recurring.nothing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有需要補記的'**
  String get uiRecurringNothing;

  /// Web path: ui.recurring.sum.excluded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 筆不計入統計，沒有算進來。'**
  String uiRecurringSumExcluded(Object count);

  /// Web path: ui.recurring.found.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可能是固定收支'**
  String get uiRecurringFoundTitle;

  /// Web path: ui.transfer.adminTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理服務備份'**
  String get uiTransferAdminTitle;

  /// Web path: ui.transfer.viewer.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你在這本帳本只能查看，所以不能匯入'**
  String get uiTransferViewerTitle;

  /// Web path: ui.transfer.viewer.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'仍然可以匯出。要匯入資料，請帳本的擁有者把你改成可以編輯。'**
  String get uiTransferViewerHint;

  /// Web path: ui.transfer.import.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把試算表或別的 App 的資料放進來'**
  String get uiTransferImportTitle;

  /// Web path: ui.transfer.import.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選好檔案後會先給你看會新增幾筆，按下「匯入」以前都不會改到帳。'**
  String get uiTransferImportHint;

  /// Web path: ui.transfer.import.choose
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇 CSV 檔案'**
  String get uiTransferImportChoose;

  /// Web path: ui.transfer.import.change
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換一個'**
  String get uiTransferImportChange;

  /// Web path: ui.transfer.import.another
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再匯入一個檔案'**
  String get uiTransferImportAnother;

  /// Web path: ui.transfer.import.fileHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'逗號、分號、Tab 分隔和 Big5 都認得。一次最多 10 MB、20,000 筆。'**
  String get uiTransferImportFileHint;

  /// Web path: ui.transfer.import.rows
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆資料'**
  String uiTransferImportRows(Object count);

  /// Web path: ui.transfer.import.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個檔案沒有可以匯入的資料。第一列要是欄位名稱，第二列開始才是內容。'**
  String get uiTransferImportEmpty;

  /// Web path: ui.transfer.import.unreadable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個檔案讀不到。確認檔案還在原本的位置，再選一次。'**
  String get uiTransferImportUnreadable;

  /// Web path: ui.transfer.import.columnsTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案可以有哪些欄位'**
  String get uiTransferImportColumnsTitle;

  /// Web path: ui.transfer.import.must
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'（必填）'**
  String get uiTransferImportMust;

  /// Web path: ui.transfer.import.columnsHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從這裡匯出的檔案可以直接匯入。欄位名稱不一樣也沒關係，選好檔案後可以自己對應。'**
  String get uiTransferImportColumnsHint;

  /// Web path: ui.transfer.import.kind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案裡是什麼資料'**
  String get uiTransferImportKind;

  /// Web path: ui.transfer.import.kindHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'依欄位名稱猜的，不對就改。'**
  String get uiTransferImportKindHint;

  /// Web path: ui.transfer.import.go
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入 {count} 筆'**
  String uiTransferImportGo(Object count);

  /// Web path: ui.transfer.import.goAnyway
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'仍然匯入'**
  String get uiTransferImportGoAnyway;

  /// Web path: ui.transfer.import.goPlain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入'**
  String get uiTransferImportGoPlain;

  /// Web path: ui.transfer.import.into
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會存進「{ledger}」。帳上已經有的會略過，不會改到原本的內容。'**
  String uiTransferImportInto(Object ledger);

  /// Web path: ui.transfer.import.intoShared
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會存進共用帳本「{ledger}」，其他成員也看得到。帳上已經有的會略過。'**
  String uiTransferImportIntoShared(Object ledger);

  /// Web path: ui.transfer.import.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到完整的回應，不確定有沒有寫入，伺服器可能還在處理。過幾分鐘再匯入同一個檔案，帳上已經有的會自動略過。'**
  String get uiTransferImportUnsure;

  /// Web path: ui.transfer.import.openQuote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {row} 列有引號沒有關起來，從那裡開始分不清楚哪裡是下一筆，所以還沒有匯入任何資料。用試算表打開檔案，重新另存成 CSV 再選一次。'**
  String uiTransferImportOpenQuote(Object row);

  /// Web path: ui.transfer.map.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'欄位對應'**
  String get uiTransferMapTitle;

  /// Web path: ui.transfer.map.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對應了 {count} 欄'**
  String uiTransferMapCount(Object count);

  /// Web path: ui.transfer.map.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每一格是這裡的欄位，選檔案裡的哪一欄要放進來。'**
  String get uiTransferMapHint;

  /// Web path: ui.transfer.map.example
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如：{text}'**
  String uiTransferMapExample(Object text);

  /// Web path: ui.transfer.map.pick
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇一欄'**
  String get uiTransferMapPick;

  /// Web path: ui.transfer.map.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不使用'**
  String get uiTransferMapNone;

  /// Web path: ui.transfer.map.allExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每一筆都是支出'**
  String get uiTransferMapAllExpense;

  /// Web path: ui.transfer.map.allIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每一筆都是收入'**
  String get uiTransferMapAllIncome;

  /// Web path: ui.transfer.map.missing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案裡找不到{names}，在「欄位對應」選一欄才能匯入。'**
  String uiTransferMapMissing(Object names);

  /// Web path: ui.transfer.map.renamed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案裡有同名的欄位，後面的加上了編號'**
  String get uiTransferMapRenamed;

  /// Web path: ui.transfer.map.renamedAs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」，例如：{text}'**
  String uiTransferMapRenamedAs(Object name, Object text);

  /// Web path: ui.transfer.preview.counting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在和帳上的比對…'**
  String get uiTransferPreviewCounting;

  /// Web path: ui.transfer.preview.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會新增 {count} 筆'**
  String uiTransferPreviewTitle(Object count);

  /// Web path: ui.transfer.preview.nothing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有新的可以匯入'**
  String get uiTransferPreviewNothing;

  /// Web path: ui.transfer.preview.skipped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'大約略過 {count} 筆，帳上已經有一樣的。'**
  String uiTransferPreviewSkipped(Object count);

  /// Web path: ui.transfer.preview.unknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上已經有的會在匯入時略過，結果會寫幾筆。'**
  String get uiTransferPreviewUnknown;

  /// Web path: ui.transfer.preview.accounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會自動建立 {count} 個帳戶：{names}'**
  String uiTransferPreviewAccounts(Object count, Object names);

  /// Web path: ui.transfer.preview.categories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會自動建立 {count} 個分類：{names}'**
  String uiTransferPreviewCategories(Object count, Object names);

  /// Web path: ui.transfer.preview.andMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **' 等 {count} 個'**
  String uiTransferPreviewAndMore(Object count);

  /// Web path: ui.transfer.preview.problems
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆有問題，不會匯入'**
  String uiTransferPreviewProblems(Object count);

  /// Web path: ui.transfer.preview.row
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {row} 列：{reason}'**
  String uiTransferPreviewRow(Object row, Object reason);

  /// Web path: ui.transfer.preview.moreRows
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 筆'**
  String uiTransferPreviewMoreRows(Object count);

  /// Web path: ui.transfer.preview.problemsHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以先回去改檔案，也可以先匯入其他的。匯入後能下載沒成功的那幾列。'**
  String get uiTransferPreviewProblemsHint;

  /// Web path: ui.transfer.preview.sample
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前幾筆長這樣'**
  String get uiTransferPreviewSample;

  /// Web path: ui.transfer.preview.short
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 列的格子比標題少，少的當成空白：第 {rows} 列'**
  String uiTransferPreviewShort(Object count, Object rows);

  /// Web path: ui.transfer.preview.unused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有用到、不會匯入的欄位：{names}'**
  String uiTransferPreviewUnused(Object names);

  /// Web path: ui.transfer.problem.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期看不懂，要像 2026/12/24'**
  String get uiTransferProblemDate;

  /// Web path: ui.transfer.problem.amount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額看不懂，要是大於 0 的數字'**
  String get uiTransferProblemAmount;

  /// Web path: ui.transfer.problem.type
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'類型看不懂，要是收入、支出、轉出或轉入（股票是買進或賣出）'**
  String get uiTransferProblemType;

  /// Web path: ui.transfer.problem.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱是空的'**
  String get uiTransferProblemName;

  /// Web path: ui.transfer.problem.symbol
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有股票代號'**
  String get uiTransferProblemSymbol;

  /// Web path: ui.transfer.problem.number
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'數字不對，或彼此不一致'**
  String get uiTransferProblemNumber;

  /// Web path: ui.transfer.problem.day
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結帳日要是 1 到 31'**
  String get uiTransferProblemDay;

  /// Web path: ui.transfer.problem.parent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到上層分類'**
  String get uiTransferProblemParent;

  /// Web path: ui.transfer.problem.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金股利和股票股利都是空的'**
  String get uiTransferProblemEmpty;

  /// Web path: ui.transfer.problem.extra
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'格子比標題多，可能是內容裡的逗號沒有加引號'**
  String get uiTransferProblemExtra;

  /// Web path: ui.transfer.progress.label
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入進度'**
  String get uiTransferProgressLabel;

  /// Web path: ui.transfer.progress.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在匯入 {count}／{total} 筆'**
  String uiTransferProgressCount(Object count, Object total);

  /// Web path: ui.transfer.progress.plain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在匯入 {total} 筆…'**
  String uiTransferProgressPlain(Object total);

  /// Web path: ui.transfer.progress.elsewhere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上一個匯入還在進行'**
  String get uiTransferProgressElsewhere;

  /// Web path: ui.transfer.progress.elsewhereHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'做完以後才能匯入下一個檔案。'**
  String get uiTransferProgressElsewhereHint;

  /// Web path: ui.transfer.progress.phase.parsing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在讀檔案'**
  String get uiTransferProgressPhaseParsing;

  /// Web path: ui.transfer.progress.phase.validating
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在檢查每一筆'**
  String get uiTransferProgressPhaseValidating;

  /// Web path: ui.transfer.progress.phase.auto_create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在建立帳戶和分類'**
  String get uiTransferProgressPhaseAuto_create;

  /// Web path: ui.transfer.progress.phase.writing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在存進帳本'**
  String get uiTransferProgressPhaseWriting;

  /// Web path: ui.transfer.progress.phase.pairing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在配對轉帳'**
  String get uiTransferProgressPhasePairing;

  /// Web path: ui.transfer.progress.phase.finalizing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'快好了'**
  String get uiTransferProgressPhaseFinalizing;

  /// Web path: ui.transfer.progress.phase.matching
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在比對發票'**
  String get uiTransferProgressPhaseMatching;

  /// Web path: ui.transfer.result.download
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載沒成功的 {count} 列'**
  String uiTransferResultDownload(Object count);

  /// Web path: ui.transfer.result.downloadHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後多一欄寫原因。改好後可以直接匯入這個檔案。'**
  String get uiTransferResultDownloadHint;

  /// Web path: ui.transfer.result.reasonColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'錯誤原因'**
  String get uiTransferResultReasonColumn;

  /// Web path: ui.transfer.result.failedName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒成功的'**
  String get uiTransferResultFailedName;

  /// Web path: ui.transfer.result.seeTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去看交易'**
  String get uiTransferResultSeeTransactions;

  /// Web path: ui.transfer.result.seeAccounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去看帳戶'**
  String get uiTransferResultSeeAccounts;

  /// Web path: ui.transfer.result.seeCategories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去看分類'**
  String get uiTransferResultSeeCategories;

  /// Web path: ui.transfer.result.seeStocks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去看持股'**
  String get uiTransferResultSeeStocks;

  /// Web path: ui.transfer.result.seeDividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去看股利'**
  String get uiTransferResultSeeDividends;

  /// Web path: ui.transfer.export.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拿去試算表看'**
  String get uiTransferExportTitle;

  /// Web path: ui.transfer.export.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出目前這本帳本的資料，用 Excel、Numbers 或 Google 試算表打開。'**
  String get uiTransferExportHint;

  /// Web path: ui.transfer.export.real
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出的檔案一律是真正的金額。畫面上隱藏金額時，檔案裡也不會隱藏，分享以前請先看一下。'**
  String get uiTransferExportReal;

  /// Web path: ui.transfer.export.hiddenNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你現在隱藏了金額，但匯出的檔案仍然是真正的金額。分享以前請先看一下。'**
  String get uiTransferExportHiddenNow;

  /// Web path: ui.transfer.export.everything
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從第一筆到現在'**
  String get uiTransferExportEverything;

  /// Web path: ui.transfer.export.inRange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只有上面選的期間'**
  String get uiTransferExportInRange;

  /// Web path: ui.transfer.export.noRange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部，不受期間影響'**
  String get uiTransferExportNoRange;

  /// Web path: ui.transfer.export.backwards
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束日要在起始日之後。'**
  String get uiTransferExportBackwards;

  /// Web path: ui.transfer.export.actionOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{action}：{name}'**
  String uiTransferExportActionOf(Object action, Object name);

  /// Web path: ui.transfer.export.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」沒有匯出。確認網路後再試一次。'**
  String uiTransferExportFailed(Object name);

  /// Web path: ui.transfer.bundle.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份我的資料'**
  String get uiTransferBundleTitle;

  /// Web path: ui.transfer.bundle.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載一份個人帳本資料和收據照片，或用備份檔補回資料。'**
  String get uiTransferBundleHint;

  /// Web path: ui.transfer.bundle.inside
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'裡面有交易、帳戶、分類、標籤、發票、預算、固定收支、匯率、股票，以及收據照片。'**
  String get uiTransferBundleInside;

  /// Web path: ui.transfer.bundle.outside
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這份備份不包含存錢目標、貸款、對帳紀錄、報表排程或共用帳本。'**
  String get uiTransferBundleOutside;

  /// Web path: ui.transfer.bundle.merge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補回時只加進缺少的，不會刪除或覆蓋你現在的資料。'**
  String get uiTransferBundleMerge;

  /// Web path: ui.transfer.bundle.download
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載我的資料'**
  String get uiTransferBundleDownload;

  /// Web path: ui.transfer.bundle.restore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從檔案補回'**
  String get uiTransferBundleRestore;

  /// Web path: ui.transfer.bundle.downloaded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載好了。檔案沒有加密，請收在安全的地方。'**
  String get uiTransferBundleDownloaded;

  /// Web path: ui.transfer.bundle.downloadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有下載成功。確認網路後再試一次。'**
  String get uiTransferBundleDownloadFailed;

  /// Web path: ui.transfer.bundle.packing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在打包，照片多的話要幾分鐘。先留在這一頁。'**
  String get uiTransferBundlePacking;

  /// Web path: ui.transfer.bundle.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到完整的回應，不確定有沒有補完。過幾分鐘再用同一個檔案補一次，已經有的會自動略過。'**
  String get uiTransferBundleUnsure;

  /// Web path: ui.transfer.bundle.noPhotos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 張照片暫時讀不到，沒有放進備份檔。請稍後再下載一次。'**
  String uiTransferBundleNoPhotos(Object count);

  /// Web path: ui.transfer.bundle.oversize
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份檔超過 200 MB，無法用它補回資料。'**
  String get uiTransferBundleOversize;

  /// Web path: ui.transfer.bundle.ask
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用這個檔案補回資料？'**
  String get uiTransferBundleAsk;

  /// Web path: ui.transfer.bundle.askHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」裡有、而你現在沒有的資料會加進個人帳本。現有的不會刪除或覆蓋，但加進來以後不能一次全部拿掉。'**
  String uiTransferBundleAskHint(Object name);

  /// Web path: ui.transfer.bundle.askYes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補回資料'**
  String get uiTransferBundleAskYes;

  /// Web path: ui.appTransfer.ledgerSwitched
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本換成「{ledger}」了，剛才選的檔案沒有匯入。要匯入到這一本，請再選一次。'**
  String uiAppTransferLedgerSwitched(Object ledger);

  /// Web path: ui.appTransfer.toLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入到「{ledger}」'**
  String uiAppTransferToLedger(Object ledger);

  /// Web path: ui.appTransfer.leave
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以離開這一頁，伺服器會繼續做完。之後回到這裡就看得到結果。'**
  String get uiAppTransferLeave;

  /// Web path: ui.appTransfer.notSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上伺服器，還沒有送出，什麼都沒有改。連上網路後再按一次就好。'**
  String get uiAppTransferNotSent;

  /// Web path: ui.appTransfer.checking
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，正在向伺服器查這次到底有沒有做完。先不要再送一次。'**
  String get uiAppTransferChecking;

  /// Web path: ui.appTransfer.checkAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再查一次'**
  String get uiAppTransferCheckAgain;

  /// Web path: ui.appTransfer.notReceived
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器沒有收到這次匯入，帳本沒有改到。再按一次匯入就好。'**
  String get uiAppTransferNotReceived;

  /// Web path: ui.appTransfer.fromLog
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'回應沒有收完整，這是伺服器記下的筆數。'**
  String get uiAppTransferFromLog;

  /// Web path: ui.appTransfer.fromLogErrors
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'想看是哪幾列、為什麼，再匯入同一個檔案就會列出來，帳上已經有的會自動略過。'**
  String get uiAppTransferFromLogErrors;

  /// Web path: ui.appTransfer.reading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在讀檔案…'**
  String get uiAppTransferReading;

  /// Web path: ui.appTransfer.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好了。'**
  String get uiAppTransferSaved;

  /// Web path: ui.appTransfer.notCsv
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這不是 CSV 檔案。Excel 的檔案請先另存成 CSV，再選一次。'**
  String get uiAppTransferNotCsv;

  /// Web path: ui.appTransfer.bundleNotZip
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這不是資料包。請選從「下載我的資料」存下來的 .zip 檔案。'**
  String get uiAppTransferBundleNotZip;

  /// Web path: ui.appTransfer.exported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出了「{name}」，檔案在你剛才選的位置。'**
  String uiAppTransferExported(Object name);

  /// Web path: ui.appTransfer.noLimit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不限'**
  String get uiAppTransferNoLimit;

  /// Web path: ui.appTransfer.clearDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除{name}'**
  String uiAppTransferClearDay(Object name);

  /// Web path: ui.appTransfer.onlyLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡匯出的是「{ledger}」。'**
  String uiAppTransferOnlyLedger(Object ledger);

  /// Web path: ui.appTransfer.ledgerBundle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整本帳本的資料和照片'**
  String get uiAppTransferLedgerBundle;

  /// Web path: ui.appTransfer.ledgerBundleHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把這本帳本的資料和照片裝成一個檔案。檔案沒有加密，請收在安全的地方。'**
  String get uiAppTransferLedgerBundleHint;

  /// Web path: ui.appTransfer.ledgerBundleGet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載整本帳本'**
  String get uiAppTransferLedgerBundleGet;

  /// Web path: ui.appTransfer.ledgerBundleNot
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有存錢目標、貸款、對帳紀錄和報表排程。'**
  String get uiAppTransferLedgerBundleNot;

  /// Web path: ui.appTransfer.bundleRestoring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在補回，照片多的話最久 30 分鐘。檔案傳完以前不要離開 App，否則會中斷。'**
  String get uiAppTransferBundleRestoring;

  /// Web path: ui.appTransfer.bundleSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經傳了 {done}／{total} MB'**
  String uiAppTransferBundleSent(Object done, Object total);

  /// Web path: ui.appTransfer.bundleArrived
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案傳好了，伺服器正在補回。'**
  String get uiAppTransferBundleArrived;

  /// Web path: ui.appTransfer.bundleGot
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經下載 {done} MB'**
  String uiAppTransferBundleGot(Object done);

  /// Web path: ui.transfer.bundle.cut
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案還沒傳完就斷線了，沒有補回任何資料。請連上較穩定的網路再試一次。'**
  String get uiTransferBundleCut;

  /// Web path: ui.transfer.bundle.tooLarge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案超過上傳限制。補回資料的檔案上限為 200 MB。'**
  String get uiTransferBundleTooLarge;

  /// Web path: ui.appTransfer.bundleNotDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這次沒有補完。再用同一個檔案補一次，已經有的會自動略過。'**
  String get uiAppTransferBundleNotDone;

  /// Web path: ui.appTransfer.bundleFromLog
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補好了：新增 {imported} 筆，略過 {skipped} 筆已經有的。'**
  String uiAppTransferBundleFromLog(Object imported, Object skipped);

  /// Web path: ui.transfer.bundle.photos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 張照片沒有補回。再用同一個檔案補一次；還是一樣的話，是檔案裡沒有這些照片。'**
  String uiTransferBundlePhotos(Object count);

  /// Web path: ui.transfer.database.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份整個網站'**
  String get uiTransferDatabaseTitle;

  /// Web path: ui.transfer.database.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'包含所有使用者、所有帳本。只有超級管理員可以操作。'**
  String get uiTransferDatabaseHint;

  /// Web path: ui.transfer.database.downloadTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載一份備份'**
  String get uiTransferDatabaseDownloadTitle;

  /// Web path: ui.transfer.database.downloadHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案用你設的密語加密，忘記密語就打不開。'**
  String get uiTransferDatabaseDownloadHint;

  /// Web path: ui.transfer.database.restoreTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用備份還原'**
  String get uiTransferDatabaseRestoreTitle;

  /// Web path: ui.transfer.database.restoreHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會用備份蓋掉現在的全部資料。可以用 .apb 或舊版的 .sql。'**
  String get uiTransferDatabaseRestoreHint;

  /// Web path: ui.transfer.database.choose
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇備份檔案'**
  String get uiTransferDatabaseChoose;

  /// Web path: ui.transfer.database.downloaded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份下載好了。把檔案和密語分開保管。'**
  String get uiTransferDatabaseDownloaded;

  /// Web path: ui.transfer.database.downloadOffline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網路中斷，沒有下載成功。連上網路後再試一次。'**
  String get uiTransferDatabaseDownloadOffline;

  /// Web path: ui.transfer.passphrase.download
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載整個網站的備份'**
  String get uiTransferPassphraseDownload;

  /// Web path: ui.transfer.passphrase.cloud
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳備份到 MEGA S4'**
  String get uiTransferPassphraseCloud;

  /// Web path: ui.transfer.passphrase.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先設一組密語來加密備份。以後還原要用同一組，忘記就打不開。'**
  String get uiTransferPassphraseHint;

  /// Web path: ui.transfer.passphrase.rule
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'至少 16 個字。和備份檔分開保管。'**
  String get uiTransferPassphraseRule;

  /// Web path: ui.transfer.passphrase.downloadGo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載備份'**
  String get uiTransferPassphraseDownloadGo;

  /// Web path: ui.transfer.passphrase.cloudGo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳備份'**
  String get uiTransferPassphraseCloudGo;

  /// Web path: ui.transfer.passphrase.downloadWorking
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在準備備份，資料多的話要幾分鐘。先留在這一頁。'**
  String get uiTransferPassphraseDownloadWorking;

  /// Web path: ui.transfer.passphrase.cloudWorking
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在上傳，資料多的話要幾分鐘。先留在這一頁。'**
  String get uiTransferPassphraseCloudWorking;

  /// Web path: ui.transfer.restore.word
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原'**
  String get uiTransferRestoreWord;

  /// Web path: ui.transfer.restore.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用備份蓋掉整個網站？'**
  String get uiTransferRestoreTitle;

  /// Web path: ui.transfer.restore.impact
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'所有使用者現在的帳、帳戶、設定都會換成備份當時的內容。備份之後新增或修改的都會不見。'**
  String get uiTransferRestoreImpact;

  /// Web path: ui.transfer.restore.file
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要用的備份：'**
  String get uiTransferRestoreFile;

  /// Web path: ui.transfer.restore.copy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始以前，伺服器會先用下面的密語把現在的資料另存一份副本。'**
  String get uiTransferRestoreCopy;

  /// Web path: ui.transfer.restore.others
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原期間所有人都不能使用，最久 30 分鐘。'**
  String get uiTransferRestoreOthers;

  /// Web path: ui.transfer.restore.after
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完成後要重新登入。中途失敗時，伺服器會自動換回現在的資料。'**
  String get uiTransferRestoreAfter;

  /// Web path: ui.transfer.restore.backupFirst
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先下載現在的備份'**
  String get uiTransferRestoreBackupFirst;

  /// Web path: ui.transfer.restore.oldPassphrase
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'當時備份用的那一組密語。'**
  String get uiTransferRestoreOldPassphrase;

  /// Web path: ui.transfer.restore.type
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入「{word}」才能繼續'**
  String uiTransferRestoreType(Object word);

  /// Web path: ui.transfer.restore.go
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原整個網站'**
  String get uiTransferRestoreGo;

  /// Web path: ui.transfer.restore.identity
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在確認是你本人…'**
  String get uiTransferRestoreIdentity;

  /// Web path: ui.transfer.restore.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原好了，請重新登入'**
  String get uiTransferRestoreDone;

  /// Web path: ui.transfer.restore.doneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網站現在是備份當時的內容。'**
  String get uiTransferRestoreDoneHint;

  /// Web path: ui.transfer.restore.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有還原成功'**
  String get uiTransferRestoreFailed;

  /// Web path: ui.transfer.mega.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把加密的整站備份放到雲端，主機壞掉時還找得回來。'**
  String get uiTransferMegaHint;

  /// Web path: ui.transfer.mega.unset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒設定'**
  String get uiTransferMegaUnset;

  /// Web path: ui.transfer.mega.missing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還少 {count} 項設定，補齊以後才能上傳。'**
  String uiTransferMegaMissing(Object count);

  /// Web path: ui.transfer.mega.upload
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳一份備份'**
  String get uiTransferMegaUpload;

  /// Web path: ui.transfer.mega.readOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只有超級管理員可以上傳或更改設定。'**
  String get uiTransferMegaReadOnly;

  /// Web path: ui.transfer.mega.keepKey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'留空就沿用原本的。'**
  String get uiTransferMegaKeepKey;

  /// Web path: ui.transfer.mega.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好設定，馬上生效。'**
  String get uiTransferMegaSaved;

  /// Web path: ui.transfer.mega.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有上傳完成。到 MEGA S4 看有沒有剛剛這個時間的檔案；沒有的話再上傳一次，多一份也不影響舊的。'**
  String get uiTransferMegaUnsure;

  /// Web path: ui.transfer.mega.saveUnknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有存好，現在也讀不到設定。連上網路後重新整理，看上面的設定和你填的一不一樣。'**
  String get uiTransferMegaSaveUnknown;

  /// Web path: ui.transfer.restic.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器自動定期備份整個網站，不必有人在旁邊。'**
  String get uiTransferResticHint;

  /// Web path: ui.transfer.restic.never
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒備份過'**
  String get uiTransferResticNever;

  /// Web path: ui.transfer.restic.running
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在備份，可以離開這一頁，伺服器會繼續做完。'**
  String get uiTransferResticRunning;

  /// Web path: ui.transfer.restic.queued
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經排進去，輪到就會開始。可以離開這一頁。'**
  String get uiTransferResticQueued;

  /// Web path: ui.transfer.restic.notReady
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'主機還沒有準備好備份的位置和密語，要先由管理主機的人設定。'**
  String get uiTransferResticNotReady;

  /// Web path: ui.transfer.restic.minimumHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超過天數的會刪除，但至少留這麼多份。'**
  String get uiTransferResticMinimumHint;

  /// Web path: ui.transfer.restic.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到備份狀態，每十秒會自動再試。'**
  String get uiTransferResticLoadFailed;

  /// Web path: ui.transfer.restic.stale
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新不到最新狀態，下面是上次讀到的。每十秒會自動再試。'**
  String get uiTransferResticStale;

  /// Web path: ui.transfer.restic.saveUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有存好。連上網路後重新整理，看看條件是不是你填的。'**
  String get uiTransferResticSaveUnsure;

  /// Web path: ui.transfer.restic.notSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器現在還是原本的條件，可能沒有存好。再存一次。'**
  String get uiTransferResticNotSaved;

  /// Web path: ui.transfer.restic.startUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有排進去。上面的狀態會自動更新，沒有變成「等待執行」或「備份中」再按一次。'**
  String get uiTransferResticStartUnsure;

  /// Web path: ui.appBackup.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原好了'**
  String get uiAppBackupDone;

  /// Web path: ui.appBackup.uploading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在上傳備份。傳完以前不要關掉 App，否則會取消。'**
  String get uiAppBackupUploading;

  /// Web path: ui.appBackup.handling
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份傳完了，伺服器正在還原，最久 30 分鐘。'**
  String get uiAppBackupHandling;

  /// Web path: ui.appBackup.stay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'送出以後讓 App 開著，不要切到別的 App，也不要關掉螢幕。'**
  String get uiAppBackupStay;

  /// Web path: ui.appBackup.got
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經收到 {size}。'**
  String uiAppBackupGot(Object size);

  /// Web path: ui.appBackup.sent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經傳了 {sent}，共 {total}。'**
  String uiAppBackupSent(Object sent, Object total);

  /// Web path: ui.appBackup.notKept
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你沒有選存放的位置，備份沒有留下來。要留一份就再下載一次。'**
  String get uiAppBackupNotKept;

  /// Web path: ui.appBackup.notABackup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收到的不是備份檔，所以沒有存下來。可能是公共 Wi-Fi 要先登入，連好以後再試一次。'**
  String get uiAppBackupNotABackup;

  /// Web path: ui.appBackup.notSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上伺服器，還沒有開始。連上網路後再試一次。'**
  String get uiAppBackupNotSent;

  /// Web path: ui.appBackup.sending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原還在進行，先不要再還原一次。'**
  String get uiAppBackupSending;

  /// Web path: ui.appBackup.checking
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到伺服器的回應，不確定有沒有還原完成。正在向伺服器查結果，先不要再還原一次。'**
  String get uiAppBackupChecking;

  /// Web path: ui.appBackup.paused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器現在暫停使用，可能還在還原。先不要再還原一次，有結果會寫在這裡。'**
  String get uiAppBackupPaused;

  /// Web path: ui.appBackup.unreachable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在連不上伺服器，查不到有沒有還原完成。先不要再還原一次，連上後會自動再查。'**
  String get uiAppBackupUnreachable;

  /// Web path: ui.appBackup.checkNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在查'**
  String get uiAppBackupCheckNow;

  /// Web path: ui.appBackup.noTrace
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器沒有這次還原的紀錄，現在也沒有在還原，可能沒有開始。先看看資料是不是備份當時的內容，再決定要不要重來。'**
  String get uiAppBackupNoTrace;

  /// Web path: ui.appBackup.undone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'中途失敗，已經換回還原前的資料。'**
  String get uiAppBackupUndone;

  /// Web path: ui.appBackup.stuck
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'中途失敗，也無法自動換回來。請管理主機的人用還原前的加密副本復原。'**
  String get uiAppBackupStuck;

  /// Web path: ui.transfer.restore.incomplete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份沒有傳完，所以沒有還原，資料沒有改變。連上比較穩的網路再試一次。一直這樣的話，可能是網站限制了上傳的大小，請問管理主機的人。'**
  String get uiTransferRestoreIncomplete;

  /// Web path: ui.appBackup.wrongPhrase
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'密語不對或檔案不完整，所以沒有還原，資料沒有改變。'**
  String get uiAppBackupWrongPhrase;

  /// Web path: ui.appBackup.refused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器沒有接受這次還原，資料沒有改變。'**
  String get uiAppBackupRefused;

  /// Web path: ui.appBackup.signedOut
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入失效了，可能是網站已經還原完成。重新登入後再打開備份的畫面看結果。'**
  String get uiAppBackupSignedOut;

  /// Web path: ui.appBackup.editRestic
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改備份條件'**
  String get uiAppBackupEditRestic;

  /// Web path: ui.appBackup.wrongDays
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填 1 到 3,650 的整數。'**
  String get uiAppBackupWrongDays;

  /// Web path: ui.appBackup.wrongLeast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填 8 到 10,000 的整數。'**
  String get uiAppBackupWrongLeast;

  /// Web path: ui.appBackup.megaUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有存好。伺服器現在的設定是：{now}。和你填的不同就再存一次。金鑰不會顯示，改過金鑰的話請再存一次。'**
  String uiAppBackupMegaUnsure(Object now);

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

  /// Web path: features.dataTransfer.messages.importComplete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 匯入完成'**
  String featuresDataTransferMessagesImportComplete(Object name);

  /// Web path: features.dataTransfer.messages.importNotWritten
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入沒有完成，資料都沒有寫入。請稍後再試一次。'**
  String get featuresDataTransferMessagesImportNotWritten;

  /// Web path: features.dataTransfer.messages.importTooLarge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案太大，資料都沒有寫入。一次最多 10 MB、20,000 筆，請拆成幾個檔案再匯入。'**
  String get featuresDataTransferMessagesImportTooLarge;

  /// Web path: features.dataTransfer.messages.restoreDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原完成'**
  String get featuresDataTransferMessagesRestoreDone;

  /// Web path: features.dataTransfer.messages.dbExportFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料庫備份失敗'**
  String get featuresDataTransferMessagesDbExportFailed;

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

  /// Web path: features.dataTransfer.messages.saveFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定儲存失敗'**
  String get featuresDataTransferMessagesSaveFailed;

  /// Web path: features.dataTransfer.restic.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Restic 定期備份'**
  String get featuresDataTransferResticTitle;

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

  /// Web path: features.dataTransfer.restic.errors.invalid_backup_recipient
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份公鑰無效，密鑰無法上鎖，所以這次沒有備份。請檢查 ASSETPILOT_BACKUP_RECIPIENT。'**
  String get featuresDataTransferResticErrorsInvalid_backup_recipient;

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

  /// Web path: features.dataTransfer.database.download
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載加密備份'**
  String get featuresDataTransferDatabaseDownload;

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

  /// Web path: features.dataTransfer.database.uploadTooLarge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份大小超過上限。SQL 上限為 200 MiB，部署的上傳限制可能更低。'**
  String get featuresDataTransferDatabaseUploadTooLarge;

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

  /// Web path: features.dataTransfer.mega.configure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定'**
  String get featuresDataTransferMegaConfigure;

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

  /// Web path: features.accounts.cardDisabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡已停用'**
  String get featuresAccountsCardDisabled;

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

  /// Web path: features.accounts.messages.currencyInvalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別格式錯誤（需為 3 碼英文字母）'**
  String get featuresAccountsMessagesCurrencyInvalid;

  /// Web path: ui.appAcc.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶'**
  String get uiAppAccTitle;

  /// Web path: ui.appAcc.readOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'唯讀'**
  String get uiAppAccReadOnly;

  /// Web path: ui.appAcc.pickOne
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選一個帳戶，這裡會顯示明細'**
  String get uiAppAccPickOne;

  /// Web path: ui.appAcc.total
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總資產'**
  String get uiAppAccTotal;

  /// Web path: ui.appAcc.invest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投資'**
  String get uiAppAccInvest;

  /// Web path: ui.appAcc.debt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'負債'**
  String get uiAppAccDebt;

  /// Web path: ui.appAcc.setRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定匯率'**
  String get uiAppAccSetRate;

  /// Web path: ui.appAcc.groupCash
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金與銀行'**
  String get uiAppAccGroupCash;

  /// Web path: ui.appAcc.groupCard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡'**
  String get uiAppAccGroupCard;

  /// Web path: ui.appAcc.groupSecurities
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'證券'**
  String get uiAppAccGroupSecurities;

  /// Web path: ui.appAcc.groupOther
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他'**
  String get uiAppAccGroupOther;

  /// Web path: ui.appAcc.groupDisabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已停用的信用卡'**
  String get uiAppAccGroupDisabled;

  /// Web path: ui.appAcc.owed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前欠款'**
  String get uiAppAccOwed;

  /// Web path: ui.appAcc.prepaid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多繳'**
  String get uiAppAccPrepaid;

  /// Web path: ui.appAcc.noDebt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有欠款'**
  String get uiAppAccNoDebt;

  /// Web path: ui.appAcc.balance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'餘額'**
  String get uiAppAccBalance;

  /// Web path: ui.appAcc.inTwd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'約當台幣'**
  String get uiAppAccInTwd;

  /// Web path: ui.appAcc.noRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有匯率'**
  String get uiAppAccNoRate;

  /// Web path: ui.appAcc.noRateLong
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有 {currency} 的匯率，所以這個帳戶沒有算進總資產。'**
  String uiAppAccNoRateLong(Object currency);

  /// Web path: ui.appAcc.closeToday
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今天 {date} 結帳'**
  String uiAppAccCloseToday(Object date);

  /// Web path: ui.appAcc.closeIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date} 結帳，還有 {days} 天'**
  String uiAppAccCloseIn(Object date, Object days);

  /// Web path: ui.appAcc.cycleSpent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一期刷了 {amount}'**
  String uiAppAccCycleSpent(Object amount);

  /// Web path: ui.appAcc.noClosing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有設定結帳日'**
  String get uiAppAccNoClosing;

  /// Web path: ui.appAcc.excluded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不計入總資產'**
  String get uiAppAccExcluded;

  /// Web path: ui.appAcc.included
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'計入總資產'**
  String get uiAppAccIncluded;

  /// Web path: ui.appAcc.rates
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率'**
  String get uiAppAccRates;

  /// Web path: ui.appAcc.ratesHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'外幣換成台幣用的'**
  String get uiAppAccRatesHint;

  /// Web path: ui.appAcc.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先加第一個帳戶'**
  String get uiAppAccEmpty;

  /// Web path: ui.appAcc.emptyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'錢包、銀行、信用卡都可以。加好就能看到總共有多少。'**
  String get uiAppAccEmptyHint;

  /// Web path: ui.appAcc.emptyViewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這本帳本還沒有帳戶'**
  String get uiAppAccEmptyViewer;

  /// Web path: ui.appAcc.noTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總資產暫時讀不到'**
  String get uiAppAccNoTotal;

  /// Web path: ui.appAcc.stale
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{reason}先顯示 {time} 的資料。'**
  String uiAppAccStale(Object reason, Object time);

  /// Web path: ui.appAcc.offline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有網路，你的資料都還在。'**
  String get uiAppAccOffline;

  /// Web path: ui.appAcc.serverDown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器暫時沒有回應，你的資料都還在。'**
  String get uiAppAccServerDown;

  /// Web path: ui.appAcc.forbidden
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你沒有權限看這本帳。'**
  String get uiAppAccForbidden;

  /// Web path: ui.appAcc.year
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近一年餘額'**
  String get uiAppAccYear;

  /// Web path: ui.appAcc.yearDebt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近一年欠款'**
  String get uiAppAccYearDebt;

  /// Web path: ui.appAcc.recent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近交易'**
  String get uiAppAccRecent;

  /// Web path: ui.appAcc.seeAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看全部'**
  String get uiAppAccSeeAll;

  /// Web path: ui.appAcc.noTx
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個帳戶還沒有交易'**
  String get uiAppAccNoTx;

  /// Web path: ui.appAcc.cycles
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每期帳單'**
  String get uiAppAccCycles;

  /// Web path: ui.appAcc.cycleNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一期'**
  String get uiAppAccCycleNow;

  /// Web path: ui.appAcc.paid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已還 {amount}'**
  String uiAppAccPaid(Object amount);

  /// Web path: ui.appAcc.cyclesMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看全部 {count} 期'**
  String uiAppAccCyclesMore(Object count);

  /// Web path: ui.appAcc.cyclesLess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只看最近幾期'**
  String get uiAppAccCyclesLess;

  /// Web path: ui.appAcc.cyclesHelp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結帳後下一期內還的錢，算回那一期帳單。'**
  String get uiAppAccCyclesHelp;

  /// Web path: ui.appAcc.cyclesEmpty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有帳單'**
  String get uiAppAccCyclesEmpty;

  /// Web path: ui.appAcc.setClosing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定結帳日'**
  String get uiAppAccSetClosing;

  /// Web path: ui.appAcc.setClosingHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定結帳日之後，這裡會寫哪天結帳、這一期刷了多少，也看得到每期帳單。'**
  String get uiAppAccSetClosingHint;

  /// Web path: ui.appAcc.cardsHere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從這裡扣款的信用卡'**
  String get uiAppAccCardsHere;

  /// Web path: ui.appAcc.repay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記錄還款'**
  String get uiAppAccRepay;

  /// Web path: ui.appAcc.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯帳戶'**
  String get uiAppAccEdit;

  /// Web path: ui.appAcc.gone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個帳戶已經不在這本帳裡了'**
  String get uiAppAccGone;

  /// Web path: ui.appAcc.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增帳戶'**
  String get uiAppAccAdd;

  /// Web path: ui.appAcc.editTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯帳戶'**
  String get uiAppAccEditTitle;

  /// Web path: ui.appAcc.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶名稱'**
  String get uiAppAccName;

  /// Web path: ui.appAcc.nameHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如 薪轉戶'**
  String get uiAppAccNameHint;

  /// Web path: ui.appAcc.type
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'類型'**
  String get uiAppAccType;

  /// Web path: ui.appAcc.currency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別'**
  String get uiAppAccCurrency;

  /// Web path: ui.appAcc.currencyLocked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經有交易，不能換幣別'**
  String get uiAppAccCurrencyLocked;

  /// Web path: ui.appAcc.opening
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期初餘額'**
  String get uiAppAccOpening;

  /// Web path: ui.appAcc.openingHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始記帳那天，帳戶裡有多少錢。'**
  String get uiAppAccOpeningHint;

  /// Web path: ui.appAcc.openingDebt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期初欠款'**
  String get uiAppAccOpeningDebt;

  /// Web path: ui.appAcc.openingDebtHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始記帳那天欠多少。已經繳清就留空，多繳的寫負數。'**
  String get uiAppAccOpeningDebtHint;

  /// Web path: ui.appAcc.include
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'計入總資產'**
  String get uiAppAccInclude;

  /// Web path: ui.appAcc.includeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'代管的錢或公款可以關掉'**
  String get uiAppAccIncludeHint;

  /// Web path: ui.appAcc.active
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用中'**
  String get uiAppAccActive;

  /// Web path: ui.appAcc.activeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'停用後不能記新的消費，舊的紀錄都還在'**
  String get uiAppAccActiveHint;

  /// Web path: ui.appAcc.inUse
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用中'**
  String get uiAppAccInUse;

  /// Web path: ui.appAcc.stopped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'停用中'**
  String get uiAppAccStopped;

  /// Web path: ui.appAcc.payFrom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'扣款帳戶'**
  String get uiAppAccPayFrom;

  /// Web path: ui.appAcc.payFromHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'卡費從哪個銀行帳戶扣，記錄還款時會用到'**
  String get uiAppAccPayFromHint;

  /// Web path: ui.appAcc.payFromNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有設定'**
  String get uiAppAccPayFromNone;

  /// Web path: ui.appAcc.closingDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結帳日'**
  String get uiAppAccClosingDay;

  /// Web path: ui.appAcc.closingDayN
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月 {day} 號'**
  String uiAppAccClosingDayN(Object day);

  /// Web path: ui.appAcc.closingDayExample
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如 5'**
  String get uiAppAccClosingDayExample;

  /// Web path: ui.appAcc.closingDayHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月幾號，1 到 31。那個月沒有這一天時算月底'**
  String get uiAppAccClosingDayHint;

  /// Web path: ui.appAcc.feeRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'海外手續費'**
  String get uiAppAccFeeRate;

  /// Web path: ui.appAcc.feeRateExample
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如 1.5'**
  String get uiAppAccFeeRateExample;

  /// Web path: ui.appAcc.feeRateHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刷外幣時加收的百分比'**
  String get uiAppAccFeeRateHint;

  /// Web path: ui.appAcc.needName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請寫帳戶名稱'**
  String get uiAppAccNeedName;

  /// Web path: ui.appAcc.badOpening
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請寫數字'**
  String get uiAppAccBadOpening;

  /// Web path: ui.appAcc.badOpeningWhole
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只能寫整數'**
  String get uiAppAccBadOpeningWhole;

  /// Web path: ui.appAcc.badOpeningCents
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最多到小數第二位'**
  String get uiAppAccBadOpeningCents;

  /// Web path: ui.appAcc.badClosing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請寫 1 到 31 的數字'**
  String get uiAppAccBadClosing;

  /// Web path: ui.appAcc.badFee
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請寫 0 到 100 的數字'**
  String get uiAppAccBadFee;

  /// Web path: ui.appAcc.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶存好了'**
  String get uiAppAccSaved;

  /// Web path: ui.appAcc.changed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改好了'**
  String get uiAppAccChanged;

  /// Web path: ui.appAcc.notSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有存到，可以再試一次。'**
  String get uiAppAccNotSaved;

  /// Web path: ui.appAcc.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有收到回應，不確定有沒有存到。'**
  String get uiAppAccUnsure;

  /// Web path: ui.appAcc.check
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認有沒有存到'**
  String get uiAppAccCheck;

  /// Web path: ui.appAcc.changedElsewhere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個帳戶剛才在別的地方改過，先看現在的內容再改一次。'**
  String get uiAppAccChangedElsewhere;

  /// Web path: ui.appAcc.conflictTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個帳戶剛才被改過'**
  String get uiAppAccConflictTitle;

  /// Web path: ui.appAcc.conflictHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先看現在的內容，再決定要留哪一個。'**
  String get uiAppAccConflictHint;

  /// Web path: ui.appAcc.leave
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改的內容還沒存，要離開嗎？'**
  String get uiAppAccLeave;

  /// Web path: ui.appAcc.leaveUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還不確定有沒有存到，要離開嗎？'**
  String get uiAppAccLeaveUnsure;

  /// Web path: ui.appAcc.leaveYes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'離開'**
  String get uiAppAccLeaveYes;

  /// Web path: ui.appAcc.leaveNo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'留在這裡'**
  String get uiAppAccLeaveNo;

  /// Web path: ui.appAcc.inUseTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」不能刪除'**
  String uiAppAccInUseTitle(Object name);

  /// Web path: ui.appAcc.inUseCard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 筆交易用到這張卡。不再使用時，可以把它停用。'**
  String uiAppAccInUseCard(Object count);

  /// Web path: ui.appAcc.inUseOther
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 筆交易用到這個帳戶。要先把那些交易刪掉或改到別的帳戶。'**
  String uiAppAccInUseOther(Object count);

  /// Web path: ui.appAcc.seeTx
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看交易'**
  String get uiAppAccSeeTx;

  /// Web path: ui.appAcc.deleteAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除「{name}」？'**
  String uiAppAccDeleteAsk(Object name);

  /// Web path: ui.appAcc.deleteBalance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'餘額 {amount}，沒有交易用到它。'**
  String uiAppAccDeleteBalance(Object amount);

  /// Web path: ui.appAcc.deleteCards
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{names} 會變成沒有設定扣款帳戶。'**
  String uiAppAccDeleteCards(Object names);

  /// Web path: ui.appAcc.deleteNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除後不能復原。'**
  String get uiAppAccDeleteNote;

  /// Web path: ui.appAcc.deleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除「{name}」'**
  String uiAppAccDeleted(Object name);

  /// Web path: ui.appAcc.curTWD
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'台幣 TWD'**
  String get uiAppAccCurTWD;

  /// Web path: ui.appAcc.curUSD
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'美元 USD'**
  String get uiAppAccCurUSD;

  /// Web path: ui.appAcc.curJPY
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日圓 JPY'**
  String get uiAppAccCurJPY;

  /// Web path: ui.appAcc.curEUR
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'歐元 EUR'**
  String get uiAppAccCurEUR;

  /// Web path: ui.appAcc.curCNY
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'人民幣 CNY'**
  String get uiAppAccCurCNY;

  /// Web path: ui.appAcc.curHKD
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'港幣 HKD'**
  String get uiAppAccCurHKD;

  /// Web path: ui.appAcc.curGBP
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'英鎊 GBP'**
  String get uiAppAccCurGBP;

  /// Web path: ui.appAcc.curAUD
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'澳幣 AUD'**
  String get uiAppAccCurAUD;

  /// Web path: ui.appAcc.thisTime
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這次還'**
  String get uiAppAccThisTime;

  /// Web path: ui.appAcc.thisTimeIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這次還（{currency}，整數）'**
  String uiAppAccThisTimeIn(Object currency);

  /// Web path: ui.appAcc.tooSmall
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'至少要 {amount}，每張卡才分得到'**
  String uiAppAccTooSmall(Object amount);

  /// Web path: ui.appAcc.payFromHere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從這裡扣'**
  String get uiAppAccPayFromHere;

  /// Web path: ui.appAcc.payFromAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從哪個帳戶扣'**
  String get uiAppAccPayFromAsk;

  /// Web path: ui.appAcc.payerNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在有'**
  String get uiAppAccPayerNow;

  /// Web path: ui.appAcc.payerLeft
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'扣完剩'**
  String get uiAppAccPayerLeft;

  /// Web path: ui.appAcc.payerShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'餘額不夠'**
  String get uiAppAccPayerShort;

  /// Web path: ui.appAcc.today
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今天 {date}'**
  String uiAppAccToday(Object date);

  /// Web path: ui.appAcc.repayDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款日期'**
  String get uiAppAccRepayDate;

  /// Web path: ui.appAcc.onlyRecord
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡只記帳，不會真的付款'**
  String get uiAppAccOnlyRecord;

  /// Web path: ui.appAcc.splitNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'都從{bank}扣款，依欠款比例分配'**
  String uiAppAccSplitNote(Object bank);

  /// Web path: ui.appAcc.willOwe
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還完還欠'**
  String get uiAppAccWillOwe;

  /// Web path: ui.appAcc.willPrepay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還完多繳'**
  String get uiAppAccWillPrepay;

  /// Web path: ui.appAcc.willClear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還清了'**
  String get uiAppAccWillClear;

  /// Web path: ui.appAcc.pays
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還 {amount}'**
  String uiAppAccPays(Object amount);

  /// Web path: ui.appAcc.paysBoth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還 {amount}，扣 {from}'**
  String uiAppAccPaysBoth(Object amount, Object from);

  /// Web path: ui.appAcc.linkThis
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定扣款帳戶'**
  String get uiAppAccLinkThis;

  /// Web path: ui.appAcc.allPaid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前沒有要還的卡'**
  String get uiAppAccAllPaid;

  /// Web path: ui.appAcc.allPaidHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有欠款的信用卡才會出現在這裡。'**
  String get uiAppAccAllPaidHint;

  /// Web path: ui.appAcc.repayUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有收到回應，不確定有沒有記到。先確認，才不會記成兩筆。'**
  String get uiAppAccRepayUnsure;

  /// Web path: ui.appAcc.repayCheck
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認有沒有記到'**
  String get uiAppAccRepayCheck;

  /// Web path: ui.appAcc.repayNotSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有記到，金額還留著，可以再試一次。'**
  String get uiAppAccRepayNotSaved;

  /// Web path: ui.appAcc.repayDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款記好了'**
  String get uiAppAccRepayDone;

  /// Web path: ui.appAcc.repayDoneFrom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date} 從「{name}」扣'**
  String uiAppAccRepayDoneFrom(Object date, Object name);

  /// Web path: ui.appAcc.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完成'**
  String get uiAppAccDone;

  /// Web path: ui.appAcc.ratesIntro
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'1 塊外幣換多少台幣。總資產和「約當台幣」都用這裡的數字。'**
  String get uiAppAccRatesIntro;

  /// Web path: ui.appAcc.ratesEmpty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有外幣匯率'**
  String get uiAppAccRatesEmpty;

  /// Web path: ui.appAcc.rateAdd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增匯率'**
  String get uiAppAccRateAdd;

  /// Web path: ui.appAcc.rateOne
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'1 {currency} 等於多少台幣'**
  String uiAppAccRateOne(Object currency);

  /// Web path: ui.appAcc.foreign
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'外幣'**
  String get uiAppAccForeign;

  /// Web path: ui.appAcc.rateCodeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'三個英文字母，例如 USD'**
  String get uiAppAccRateCodeHint;

  /// Web path: ui.appAcc.rateBadCode
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請寫三個英文字母，例如 USD'**
  String get uiAppAccRateBadCode;

  /// Web path: ui.appAcc.rateTaken
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個幣別已經有了'**
  String get uiAppAccRateTaken;

  /// Web path: ui.appAcc.rateTwd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'台幣固定是 1，不用設定'**
  String get uiAppAccRateTwd;

  /// Web path: ui.appAcc.rateBad
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請寫大於 0 的數字，例如 31.5'**
  String get uiAppAccRateBad;

  /// Web path: ui.appAcc.rateSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{currency} 匯率存好了'**
  String uiAppAccRateSaved(Object currency);

  /// Web path: ui.appAcc.rateDeleteAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除 {currency} 匯率？'**
  String uiAppAccRateDeleteAsk(Object currency);

  /// Web path: ui.appAcc.rateDeleteUsed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個幣別的帳戶會改用內建的匯率換算；沒有內建匯率的，就不算進總資產。'**
  String get uiAppAccRateDeleteUsed;

  /// Web path: ui.appAcc.rateDeleteNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後要用再新增就好。'**
  String get uiAppAccRateDeleteNote;

  /// Web path: ui.appAcc.rateDeleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除 {currency} 匯率'**
  String uiAppAccRateDeleted(Object currency);

  /// Web path: ui.appAcc.ratesAuto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動更新'**
  String get uiAppAccRatesAuto;

  /// Web path: ui.appAcc.ratesSync
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在更新'**
  String get uiAppAccRatesSync;

  /// Web path: ui.appAcc.ratesSynced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率更新好了'**
  String get uiAppAccRatesSynced;

  /// Web path: ui.appAcc.synced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新於 {time}'**
  String uiAppAccSynced(Object time);

  /// Web path: ui.appAcc.neverSynced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有自動更新過'**
  String get uiAppAccNeverSynced;

  /// Web path: ui.appAcc.rateBuiltIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用內建的匯率'**
  String get uiAppAccRateBuiltIn;

  /// Web path: ui.appAcc.which
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還哪一張'**
  String get uiAppAccWhich;

  /// Web path: ui.appAcc.together
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 張一起還'**
  String uiAppAccTogether(Object count);

  /// Web path: ui.appAcc.otherCard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換一張'**
  String get uiAppAccOtherCard;

  /// Web path: ui.appAcc.payerHas
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'餘額 {amount}'**
  String uiAppAccPayerHas(Object amount);

  /// Web path: ui.appAcc.payBill
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上一期還差 {amount}'**
  String uiAppAccPayBill(Object amount);

  /// Web path: ui.appAcc.thisTimeCur
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這次還（{currency}）'**
  String uiAppAccThisTimeCur(Object currency);

  /// Web path: ui.appAcc.repaySave
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好還款'**
  String get uiAppAccRepaySave;

  /// Web path: ui.appAcc.repayNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡還款'**
  String get uiAppAccRepayNote;

  /// Web path: ui.appAcc.debtChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'欠款剛才變了，所以先沒有存。請看一下新的數字，再按一次。'**
  String get uiAppAccDebtChanged;

  /// Web path: ui.appAcc.debtCleared
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這張卡剛才已經還清了，所以沒有再存一筆。'**
  String get uiAppAccDebtCleared;

  /// Web path: ui.appAcc.extraAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會多繳 {amount}，確定嗎？'**
  String uiAppAccExtraAsk(Object amount);

  /// Web path: ui.appAcc.extraNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超過目前欠款。多的會留在卡片裡，抵之後的消費。'**
  String get uiAppAccExtraNote;

  /// Web path: ui.appAcc.noPayer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到可以還這張卡的帳戶'**
  String get uiAppAccNoPayer;

  /// Web path: ui.appAcc.noPayerLink
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定這張卡從哪個銀行帳戶扣款，或新增 {currency} 帳戶。'**
  String uiAppAccNoPayerLink(Object currency);

  /// Web path: ui.appAcc.noPayerAdd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款要從帳戶扣。請先新增 {currency} 帳戶或銀行帳戶。'**
  String uiAppAccNoPayerAdd(Object currency);

  /// Web path: ui.appAcc.owedTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共欠'**
  String get uiAppAccOwedTotal;

  /// Web path: ui.appAcc.subtotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'小計'**
  String get uiAppAccSubtotal;

  /// Web path: ui.appAcc.trendMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上個月底多 {amount}'**
  String uiAppAccTrendMore(Object amount);

  /// Web path: ui.appAcc.trendLess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上個月底少 {amount}'**
  String uiAppAccTrendLess(Object amount);

  /// Web path: ui.appAcc.trendMoreDebt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上個月底多欠 {amount}'**
  String uiAppAccTrendMoreDebt(Object amount);

  /// Web path: ui.appAcc.trendLessDebt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上個月底少欠 {amount}'**
  String uiAppAccTrendLessDebt(Object amount);

  /// Web path: ui.appAcc.trendSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和上個月底一樣'**
  String get uiAppAccTrendSame;

  /// Web path: ui.appAcc.investHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票市值'**
  String get uiAppAccInvestHint;

  /// Web path: ui.appAcc.debtHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡欠款'**
  String get uiAppAccDebtHint;

  /// Web path: ui.appAcc.inside
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'含{list}'**
  String uiAppAccInside(Object list);

  /// Web path: ui.appAcc.inSecurities
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'證券帳戶 {amount}'**
  String uiAppAccInSecurities(Object amount);

  /// Web path: ui.appAcc.inOther
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他帳戶 {amount}'**
  String uiAppAccInOther(Object amount);

  /// Web path: ui.appAcc.inPrepaid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡多繳 {amount}'**
  String uiAppAccInPrepaid(Object amount);

  /// Web path: ui.appAcc.excludedNames
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不計入總資產：{names}'**
  String uiAppAccExcludedNames(Object names);

  /// Web path: ui.appAcc.excludedMany
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不計入總資產：{names} 等 {count} 個'**
  String uiAppAccExcludedMany(Object names, Object count);

  /// Web path: ui.appAcc.noRateShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有匯率，沒算進去'**
  String get uiAppAccNoRateShort;

  /// Web path: ui.appAcc.rateIs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'（1 {currency} = {rate}）'**
  String uiAppAccRateIs(Object currency, Object rate);

  /// Web path: ui.appAcc.closingUnset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定結帳日，就能看這一期刷了多少'**
  String get uiAppAccClosingUnset;

  /// Web path: ui.appAcc.closeInShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結帳日，還有 {days} 天'**
  String uiAppAccCloseInShort(Object days);

  /// Web path: ui.appAcc.closeTodayShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結帳日，就是今天'**
  String get uiAppAccCloseTodayShort;

  /// Web path: ui.appAcc.spent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一期刷了'**
  String get uiAppAccSpent;

  /// Web path: ui.appAcc.lastBill
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上一期帳單'**
  String get uiAppAccLastBill;

  /// Web path: ui.appAcc.noDue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'依你的記帳計算。繳款截止日和最低應繳請看銀行帳單。'**
  String get uiAppAccNoDue;

  /// Web path: ui.appAcc.notYet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒結帳'**
  String get uiAppAccNotYet;

  /// Web path: ui.appAcc.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 個'**
  String uiAppAccCount(Object count);

  /// Web path: ui.appAcc.repayShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款'**
  String get uiAppAccRepayShort;

  /// Web path: ui.appAcc.trendEmpty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一年都是 0，還沒有走勢'**
  String get uiAppAccTrendEmpty;

  /// Web path: ui.appAcc.trendShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下個月就能看到走勢'**
  String get uiAppAccTrendShort;

  /// Web path: ui.appAcc.settings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶資料'**
  String get uiAppAccSettings;

  /// Web path: ui.appAcc.reconcile
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳'**
  String get uiAppAccReconcile;

  /// Web path: ui.appAcc.reconcileHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用銀行明細核對，找出漏記的'**
  String get uiAppAccReconcileHint;

  /// Web path: ui.appAcc.reconcileViewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看這個帳戶的對帳結果'**
  String get uiAppAccReconcileViewer;

  /// Web path: ui.appAcc.delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除帳戶'**
  String get uiAppAccDelete;

  /// Web path: ui.appAcc.disable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'停用卡片'**
  String get uiAppAccDisable;

  /// Web path: ui.appAcc.enable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用卡片'**
  String get uiAppAccEnable;

  /// Web path: ui.appAcc.disabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已停用「{name}」，記帳時不會再出現'**
  String uiAppAccDisabled(Object name);

  /// Web path: ui.appAcc.enabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已啟用「{name}」'**
  String uiAppAccEnabled(Object name);

  /// Web path: ui.accounts.sort.label
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'排序：{name}'**
  String uiAccountsSortLabel(Object name);

  /// Web path: ui.accounts.sort.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每一組怎麼排'**
  String get uiAccountsSortTitle;

  /// Web path: ui.accounts.sort.manual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自己排'**
  String get uiAccountsSortManual;

  /// Web path: ui.accounts.sort.added
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'依種類'**
  String get uiAccountsSortAdded;

  /// Web path: ui.accounts.sort.balance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'餘額多到少'**
  String get uiAccountsSortBalance;

  /// Web path: ui.accounts.sort.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get uiAccountsSortName;

  /// Web path: ui.accounts.sort.arrange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'調整順序'**
  String get uiAccountsSortArrange;

  /// Web path: ui.accounts.sort.device
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同一組裡可以上下移動。順序存在這台裝置。'**
  String get uiAccountsSortDevice;

  /// Web path: ui.accounts.sort.top
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把「{name}」移到最上面'**
  String uiAccountsSortTop(Object name);

  /// Web path: ui.accounts.sort.up
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把「{name}」往上移'**
  String uiAccountsSortUp(Object name);

  /// Web path: ui.accounts.sort.down
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把「{name}」往下移'**
  String uiAccountsSortDown(Object name);

  /// Web path: ui.accounts.repay.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部 {amount}'**
  String uiAccountsRepayAll(Object amount);

  /// Web path: ui.accounts.rates.autoHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'打開帳戶頁時，超過半小時就更新一次。自己填的也會換成最新的。'**
  String get uiAccountsRatesAutoHint;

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

  /// Web path: features.transactions.batchLimit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每批最多 {count} 筆。可先處理這一批，或取消勾選後重選。'**
  String featuresTransactionsBatchLimit(Object count);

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

  /// Web path: features.transactions.photoCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片 {count}'**
  String featuresTransactionsPhotoCount(Object count);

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

  /// Web path: features.transactions.photos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片'**
  String get featuresTransactionsPhotos;

  /// Web path: features.transactions.takePhoto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拍照'**
  String get featuresTransactionsTakePhoto;

  /// Web path: features.transactions.remove
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除'**
  String get featuresTransactionsRemove;

  /// Web path: features.transactions.messages.photoUploadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片上傳失敗'**
  String get featuresTransactionsMessagesPhotoUploadFailed;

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

  /// Web path: ui.appTx.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易'**
  String get uiAppTxTitle;

  /// Web path: ui.appTx.detail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易明細'**
  String get uiAppTxDetail;

  /// Web path: ui.appTx.readOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'唯讀'**
  String get uiAppTxReadOnly;

  /// Web path: ui.appTx.search
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋'**
  String get uiAppTxSearch;

  /// Web path: ui.appTx.searchClose
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關閉搜尋'**
  String get uiAppTxSearchClose;

  /// Web path: ui.appTx.searchHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'店名、分類、帳戶或金額'**
  String get uiAppTxSearchHint;

  /// Web path: ui.appTx.drafts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'草稿'**
  String get uiAppTxDrafts;

  /// Web path: ui.appTx.draftsN
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'草稿，{count} 筆'**
  String uiAppTxDraftsN(Object count);

  /// Web path: ui.appTx.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月'**
  String uiAppTxMonth(Object month);

  /// Web path: ui.appTx.yearMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年 {month} 月'**
  String uiAppTxYearMonth(Object year, Object month);

  /// Web path: ui.appTx.year
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年'**
  String uiAppTxYear(Object year);

  /// Web path: ui.appTx.since
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date} 起'**
  String uiAppTxSince(Object date);

  /// Web path: ui.appTx.until
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到 {date}'**
  String uiAppTxUntil(Object date);

  /// Web path: ui.appTx.allTime
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部期間'**
  String get uiAppTxAllTime;

  /// Web path: ui.appTx.last3Months
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 3 個月'**
  String get uiAppTxLast3Months;

  /// Web path: ui.appTx.thisYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年'**
  String get uiAppTxThisYear;

  /// Web path: ui.appTx.pickMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇月份'**
  String get uiAppTxPickMonth;

  /// Web path: ui.appTx.previousYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前一年'**
  String get uiAppTxPreviousYear;

  /// Web path: ui.appTx.nextYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'後一年'**
  String get uiAppTxNextYear;

  /// Web path: ui.appTx.customDateHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要指定起訖日期，請到「更多」'**
  String get uiAppTxCustomDateHint;

  /// Web path: ui.appTx.customDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自訂日期'**
  String get uiAppTxCustomDate;

  /// Web path: ui.appTx.dateOrder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束日期要在開始日期之後'**
  String get uiAppTxDateOrder;

  /// Web path: ui.appTx.inactiveAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已停用'**
  String get uiAppTxInactiveAccount;

  /// Web path: ui.appTx.unknownAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到這個帳戶'**
  String get uiAppTxUnknownAccount;

  /// Web path: ui.appTx.tags
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤'**
  String get uiAppTxTags;

  /// Web path: ui.appTx.noTags
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有標籤'**
  String get uiAppTxNoTags;

  /// Web path: ui.appTx.noTagsHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到標籤頁新增，回來就能在這裡選。'**
  String get uiAppTxNoTagsHint;

  /// Web path: ui.appTx.tagsOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤都停用了'**
  String get uiAppTxTagsOff;

  /// Web path: ui.appTx.tagsOffHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到標籤頁打開或新增，回來就能在這裡選。'**
  String get uiAppTxTagsOffHint;

  /// Web path: ui.appTx.tagsFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤沒有讀到，再試一次'**
  String get uiAppTxTagsFailed;

  /// Web path: ui.appTx.tagPartly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}（部分）'**
  String uiAppTxTagPartly(Object name);

  /// Web path: ui.appTx.tagsChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤已更新'**
  String get uiAppTxTagsChanged;

  /// Web path: ui.appTx.stats
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'統計'**
  String get uiAppTxStats;

  /// Web path: ui.appTx.counted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'計入統計'**
  String get uiAppTxCounted;

  /// Web path: ui.appTx.statsOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只看計入統計的'**
  String get uiAppTxStatsOnly;

  /// Web path: ui.appTx.statsOnlyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不含轉帳和你設為不計入的交易'**
  String get uiAppTxStatsOnlyHint;

  /// Web path: ui.appTx.clearFilters
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除條件'**
  String get uiAppTxClearFilters;

  /// Web path: ui.appTx.net
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結餘'**
  String get uiAppTxNet;

  /// Web path: ui.appTx.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共 {count} 筆'**
  String uiAppTxCount(Object count);

  /// Web path: ui.appTx.loadingMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀取更多…'**
  String get uiAppTxLoadingMore;

  /// Web path: ui.appTx.moreFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'後面的交易沒有讀到'**
  String get uiAppTxMoreFailed;

  /// Web path: ui.appTx.refreshFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新失敗，先顯示剛才的資料'**
  String get uiAppTxRefreshFailed;

  /// Web path: ui.appTx.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有交易'**
  String get uiAppTxEmpty;

  /// Web path: ui.appTx.emptyMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month}還沒有交易'**
  String uiAppTxEmptyMonth(Object month);

  /// Web path: ui.appTx.noMatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到符合的交易'**
  String get uiAppTxNoMatch;

  /// Web path: ui.appTx.noMatchHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換個條件，或清除條件看全部。'**
  String get uiAppTxNoMatchHint;

  /// Web path: ui.appTx.noMatchKeyword
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有和「{keyword}」符合的店名、分類、帳戶、標籤或金額。'**
  String uiAppTxNoMatchKeyword(Object keyword);

  /// Web path: ui.appTx.noMatchIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date}沒有和「{keyword}」符合的交易。'**
  String uiAppTxNoMatchIn(Object date, Object keyword);

  /// Web path: ui.appTx.searchAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找全部期間'**
  String get uiAppTxSearchAll;

  /// Web path: ui.appTx.moreN
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更多（{count}）'**
  String uiAppTxMoreN(Object count);

  /// Web path: ui.appTx.exporting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在匯出'**
  String get uiAppTxExporting;

  /// Web path: ui.appTx.exportRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已讀取 {done} 筆，共 {total} 筆'**
  String uiAppTxExportRead(Object done, Object total);

  /// Web path: ui.appTx.exportMoved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'條件或帳本換了，這次沒有匯出'**
  String get uiAppTxExportMoved;

  /// Web path: ui.appTx.aiMade
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立了這筆'**
  String get uiAppTxAiMade;

  /// Web path: ui.appTx.aiNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改過備註'**
  String get uiAppTxAiNote;

  /// Web path: ui.appTx.pickOne
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選一筆交易，明細會顯示在這裡'**
  String get uiAppTxPickOne;

  /// Web path: ui.appTx.about
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'約'**
  String get uiAppTxAbout;

  /// Web path: ui.appTx.categoryShare
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本分類計入'**
  String get uiAppTxCategoryShare;

  /// Web path: ui.appTx.excludedShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不計入'**
  String get uiAppTxExcludedShort;

  /// Web path: ui.appTx.changeCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改分類'**
  String get uiAppTxChangeCategory;

  /// Web path: ui.appTx.changeDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改日期'**
  String get uiAppTxChangeDate;

  /// Web path: ui.appTx.pickCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇分類'**
  String get uiAppTxPickCategory;

  /// Web path: ui.appTx.wholeGroup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部{name}'**
  String uiAppTxWholeGroup(Object name);

  /// Web path: ui.appTx.noCategories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有可以選的分類'**
  String get uiAppTxNoCategories;

  /// Web path: ui.appTx.selected
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已選 {count} 筆'**
  String uiAppTxSelected(Object count);

  /// Web path: ui.appTx.total
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'合計'**
  String get uiAppTxTotal;

  /// Web path: ui.appTx.selectEnd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束多選'**
  String get uiAppTxSelectEnd;

  /// Web path: ui.appTx.willChange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會改 {count} 筆。'**
  String uiAppTxWillChange(Object count);

  /// Web path: ui.appTx.skipIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'略過 {count} 筆收入，分類不同，要分開改。'**
  String uiAppTxSkipIncome(Object count);

  /// Web path: ui.appTx.skipExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'略過 {count} 筆支出，分類不同，要分開改。'**
  String uiAppTxSkipExpense(Object count);

  /// Web path: ui.appTx.skipLinked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'略過 {count} 筆轉帳或手續費，它們不能改這一項。'**
  String uiAppTxSkipLinked(Object count);

  /// Web path: ui.appTx.skipFee
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'略過 {count} 筆手續費，它的日期跟著原本那筆。'**
  String uiAppTxSkipFee(Object count);

  /// Web path: ui.appTx.noCategoryHere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉帳和手續費沒有分類可以改'**
  String get uiAppTxNoCategoryHere;

  /// Web path: ui.appTx.noDateHere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費的日期跟著原本那筆，請改原本那筆'**
  String get uiAppTxNoDateHere;

  /// Web path: ui.appTx.noTagsHere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉帳和手續費不能加標籤'**
  String get uiAppTxNoTagsHere;

  /// Web path: ui.appTx.categoryChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類改成「{name}」了'**
  String uiAppTxCategoryChanged(Object name);

  /// Web path: ui.appTx.categoryChangedMany
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆的分類改成「{name}」了'**
  String uiAppTxCategoryChangedMany(Object count, Object name);

  /// Web path: ui.appTx.dateChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期改成 {date} 了'**
  String uiAppTxDateChanged(Object date);

  /// Web path: ui.appTx.moveTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把 {count} 筆改到 {date}？'**
  String uiAppTxMoveTitle(Object count, Object date);

  /// Web path: ui.appTx.moveTransfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉帳的兩邊會一起改。'**
  String get uiAppTxMoveTransfer;

  /// Web path: ui.appTx.outdated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆剛在別的地方改過，這次沒有存。已經換成最新的內容，請再改一次。'**
  String get uiAppTxOutdated;

  /// Web path: ui.appTx.offline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上伺服器，這次沒有存。確認網路後再試一次。'**
  String get uiAppTxOffline;

  /// Web path: ui.appTx.deleteOne
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除「{name}」？'**
  String uiAppTxDeleteOne(Object name);

  /// Web path: ui.appTx.deleteMany
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除 {count} 筆交易？'**
  String uiAppTxDeleteMany(Object count);

  /// Web path: ui.appTx.deletedMany
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除 {count} 筆'**
  String uiAppTxDeletedMany(Object count);

  /// Web path: ui.appTx.deleteTransfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉出和轉入兩邊會一起刪除，兩個帳戶的餘額都會變回來。'**
  String get uiAppTxDeleteTransfer;

  /// Web path: ui.appTx.deleteTogether
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會一起刪除：{items}。'**
  String uiAppTxDeleteTogether(Object items);

  /// Web path: ui.appTx.deleteInvoice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定的發票會留著，變回還沒綁定。'**
  String get uiAppTxDeleteInvoice;

  /// Web path: ui.appTx.deleteFee
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這是「{name}」的手續費，原本那筆 {amount} 也會一起刪除。'**
  String uiAppTxDeleteFee(Object name, Object amount);

  /// Web path: ui.appTx.deleteFeeUnknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這是手續費，原本那筆消費也會一起刪除。'**
  String get uiAppTxDeleteFeeUnknown;

  /// Web path: ui.appTx.deleteFinal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除後無法復原。'**
  String get uiAppTxDeleteFinal;

  /// Web path: ui.appTx.fees
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆手續費'**
  String uiAppTxFees(Object count);

  /// Web path: ui.appTx.originals
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆手續費原本的消費'**
  String uiAppTxOriginals(Object count);

  /// Web path: ui.appTx.photos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 張照片'**
  String uiAppTxPhotos(Object count);

  /// Web path: ui.appTx.countExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出 {count} 筆 {amount}'**
  String uiAppTxCountExpense(Object count, Object amount);

  /// Web path: ui.appTx.countIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入 {count} 筆 {amount}'**
  String uiAppTxCountIncome(Object count, Object amount);

  /// Web path: ui.appTx.countTransfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉帳 {count} 筆'**
  String uiAppTxCountTransfer(Object count);

  /// Web path: ui.appTx.gone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆已經不在帳上，可能剛被刪除。'**
  String get uiAppTxGone;

  /// Web path: ui.appTx.stale
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有讀到最新的內容，先顯示清單上的資料。'**
  String get uiAppTxStale;

  /// Web path: ui.appTx.from
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉出'**
  String get uiAppTxFrom;

  /// Web path: ui.appTx.to
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉入'**
  String get uiAppTxTo;

  /// Web path: ui.appTx.original
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原本那筆'**
  String get uiAppTxOriginal;

  /// Web path: ui.appTx.seeOriginal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看原本那筆'**
  String get uiAppTxSeeOriginal;

  /// Web path: ui.appTx.addTag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加標籤'**
  String get uiAppTxAddTag;

  /// Web path: ui.appTx.addNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加一句備註'**
  String get uiAppTxAddNote;

  /// Web path: ui.appTx.emptyNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'（沒有備註）'**
  String get uiAppTxEmptyNote;

  /// Web path: ui.appTx.transferHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉帳的金額和帳戶不能直接改。要改的話，請刪除後再記一筆。'**
  String get uiAppTxTransferHint;

  /// Web path: ui.appTx.rate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率'**
  String get uiAppTxRate;

  /// Web path: ui.appTx.inTwd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'約當台幣'**
  String get uiAppTxInTwd;

  /// Web path: ui.appTx.fee
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費'**
  String get uiAppTxFee;

  /// Web path: ui.appTx.withFee
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'含手續費'**
  String get uiAppTxWithFee;

  /// Web path: ui.appTx.itemCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 項'**
  String uiAppTxItemCount(Object count);

  /// Web path: ui.appTx.originalPrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原價'**
  String get uiAppTxOriginalPrice;

  /// Web path: ui.appTx.addPhoto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加照片'**
  String get uiAppTxAddPhoto;

  /// Web path: ui.appTx.photoN
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {n} 張照片'**
  String uiAppTxPhotoN(Object n);

  /// Web path: ui.appTx.photoAdded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片已上傳'**
  String get uiAppTxPhotoAdded;

  /// Web path: ui.appTx.photoFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片沒有傳上去，交易不受影響。確認網路後再試一次。'**
  String get uiAppTxPhotoFailed;

  /// Web path: ui.appTx.photoAccess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'打不開相機或相簿，請到手機設定允許 AssetPilot 使用。'**
  String get uiAppTxPhotoAccess;

  /// Web path: ui.appTx.photoDelete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這張照片'**
  String get uiAppTxPhotoDelete;

  /// Web path: ui.appTx.photoDeleteHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只會刪除照片，交易不受影響。刪除後無法復原。'**
  String get uiAppTxPhotoDeleteHint;

  /// Web path: ui.appTx.source
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'來源'**
  String get uiAppTxSource;

  /// Web path: ui.appTx.scheduled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'應付日 {date}'**
  String uiAppTxScheduled(Object date);

  /// Web path: ui.appTx.ai
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AI'**
  String get uiAppTxAi;

  /// Web path: ui.appTx.deleteThis
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這筆'**
  String get uiAppTxDeleteThis;

  /// Web path: ui.appTx.aiDeleteTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除 AI 記的「{name}」？'**
  String uiAppTxAiDeleteTitle(Object name);

  /// Web path: ui.appTx.aiDeleteHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆是 AI 工具記的。'**
  String get uiAppTxAiDeleteHint;

  /// Web path: ui.appTx.alreadyGone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆已經在別的地方刪掉了'**
  String get uiAppTxAlreadyGone;

  /// Web path: ui.appTx.someGone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有交易剛在別的地方刪掉了，這次沒有存。已經換成最新的內容。'**
  String get uiAppTxSomeGone;

  /// Web path: ui.appTx.notDeleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連線中斷，這筆沒有刪掉。請再試一次。'**
  String get uiAppTxNotDeleted;

  /// Web path: ui.appTx.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有收到回應，不確定有沒有存好。連上網路後會換成帳上的內容。'**
  String get uiAppTxUnsure;

  /// Web path: ui.appTx.feeUnread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費還沒有讀到，先不能編輯。確認網路後再試一次。'**
  String get uiAppTxFeeUnread;

  /// Web path: ui.appTx.noteRestored
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備註已還原'**
  String get uiAppTxNoteRestored;

  /// Web path: ui.appTx.repayment
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡還款'**
  String get uiAppTxRepayment;

  /// Web path: ui.appTx.createdAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記下的時間'**
  String get uiAppTxCreatedAt;

  /// Web path: ui.appTx.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯這筆'**
  String get uiAppTxEdit;

  /// Web path: ui.appTx.again
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再記一筆'**
  String get uiAppTxAgain;

  /// Web path: ui.appTx.draftWaiting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆還沒入帳'**
  String uiAppTxDraftWaiting(Object count);

  /// Web path: ui.appTx.draftWaitingHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認後才會計入帳目'**
  String get uiAppTxDraftWaitingHint;

  /// Web path: ui.appTx.draftAlsoPhotos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'另有 {count} 筆已入帳，只差照片'**
  String uiAppTxDraftAlsoPhotos(Object count);

  /// Web path: ui.appTx.draftPhotos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆只差照片'**
  String uiAppTxDraftPhotos(Object count);

  /// Web path: ui.appTx.draftPhotosHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易已經在帳上，不受影響'**
  String get uiAppTxDraftPhotosHint;

  /// Web path: ui.appTx.draftOfflineHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有網路時記下的'**
  String get uiAppTxDraftOfflineHint;

  /// Web path: ui.appTx.draftNoticeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從手機通知帶進來的'**
  String get uiAppTxDraftNoticeHint;

  /// Web path: ui.appTx.draftOnline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已連線，可以送出'**
  String get uiAppTxDraftOnline;

  /// Web path: ui.appTx.draftOffline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前沒有網路。草稿存在這支手機，連線後再送出。'**
  String get uiAppTxDraftOffline;

  /// Web path: ui.appTx.draftEmptyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有網路時記的帳，會先放在這裡。'**
  String get uiAppTxDraftEmptyHint;

  /// Web path: ui.appTx.draftNotPosted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等你送出（{count}）'**
  String uiAppTxDraftNotPosted(Object count);

  /// Web path: ui.appTx.draftNotPostedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒記到帳本。不會自己送出，要你按送出才會記。'**
  String get uiAppTxDraftNotPostedHint;

  /// Web path: ui.appDraft.refused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有送成功（{count}）'**
  String uiAppDraftRefused(Object count);

  /// Web path: ui.appDraft.refusedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有記到帳本。改好再送，或再試一次。'**
  String get uiAppDraftRefusedHint;

  /// Web path: ui.appDraft.fix
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改好再送'**
  String get uiAppDraftFix;

  /// Web path: ui.appDraft.change
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'修改'**
  String get uiAppDraftChange;

  /// Web path: ui.appDraft.last
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次沒送到：{reason}'**
  String uiAppDraftLast(Object reason);

  /// Web path: ui.appDraft.noServer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上伺服器，不確定有沒有送到。再送一次不會變成兩筆。'**
  String get uiAppDraftNoServer;

  /// Web path: ui.appDraft.busy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器暫時沒有回應，過一會兒再試一次。'**
  String get uiAppDraftBusy;

  /// Web path: ui.appDraft.photosFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片沒有傳上去。'**
  String get uiAppDraftPhotosFailed;

  /// Web path: ui.appDraft.photos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 張照片'**
  String uiAppDraftPhotos(Object count);

  /// Web path: ui.appDraft.photosToo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'附的 {count} 張照片也會一起刪掉。'**
  String uiAppDraftPhotosToo(Object count);

  /// Web path: ui.appDraft.savedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記下的時間'**
  String get uiAppDraftSavedAt;

  /// Web path: ui.appDraft.sendNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'將送出 {count} 筆，送出後才會記到帳本。'**
  String uiAppDraftSendNote(Object count);

  /// Web path: ui.appDraft.sendSkip
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有送成功的 {count} 筆不會一起送。'**
  String uiAppDraftSendSkip(Object count);

  /// Web path: ui.appDraft.left
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 筆沒有送出'**
  String uiAppDraftLeft(Object count);

  /// Web path: ui.appDraft.viewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你在這本帳本只能看，所以這些帳送不出去。要送出，請管理帳本的人改成可以編輯。'**
  String get uiAppDraftViewer;

  /// Web path: ui.appDraft.needsChoice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從別本帳本改記過來的。選好帳戶與分類才能送出。'**
  String get uiAppDraftNeedsChoice;

  /// Web path: ui.appDraft.hereNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一本沒有還沒送出的草稿。'**
  String get uiAppDraftHereNone;

  /// Web path: ui.appDraft.here
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}（目前使用）'**
  String uiAppDraftHere(Object name);

  /// Web path: ui.appDraft.place
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}（{count}）'**
  String uiAppDraftPlace(Object name, Object count);

  /// Web path: ui.appDraft.placeCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} {count} 筆'**
  String uiAppDraftPlaceCount(Object name, Object count);

  /// Web path: ui.appDraft.placeGone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}（已經不在）'**
  String uiAppDraftPlaceGone(Object name);

  /// Web path: ui.appDraft.someLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'別的共用帳本'**
  String get uiAppDraftSomeLedger;

  /// Web path: ui.appDraft.elsewhereHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要先切到這本帳本才能送出。'**
  String get uiAppDraftElsewhereHint;

  /// Web path: ui.appDraft.elsewhereViewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你在這本帳本只能看，所以這些帳送不出去。'**
  String get uiAppDraftElsewhereViewer;

  /// Web path: ui.appDraft.goneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這本帳本已經刪除，或你不再是成員，所以這些帳送不出去。可以改記到個人帳本，或刪除。'**
  String get uiAppDraftGoneHint;

  /// Web path: ui.appDraft.unsureHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還不知道這本帳本在不在，連上網路就會更新。'**
  String get uiAppDraftUnsureHint;

  /// Web path: ui.appDraft.switch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'切到這本帳本'**
  String get uiAppDraftSwitch;

  /// Web path: ui.appDraft.move
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改記到個人帳本'**
  String get uiAppDraftMove;

  /// Web path: ui.appDraft.moveAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部改記到個人帳本'**
  String get uiAppDraftMoveAll;

  /// Web path: ui.appDraft.moveTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把 {count} 筆改記到個人帳本？'**
  String uiAppDraftMoveTitle(Object count);

  /// Web path: ui.appDraft.moveBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額、日期、備註和照片會留著。帳戶與分類是原本那本的，要重新選好才能送出。'**
  String get uiAppDraftMoveBody;

  /// Web path: ui.appDraft.moved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆已改到個人帳本，選好帳戶與分類就能送出'**
  String uiAppDraftMoved(Object count);

  /// Web path: ui.appDraft.deleteAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部刪除'**
  String get uiAppDraftDeleteAll;

  /// Web path: ui.appDraft.deleteTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除「{name}」的 {count} 筆草稿？'**
  String uiAppDraftDeleteTitle(Object name, Object count);

  /// Web path: ui.appDraft.deletePosted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其中 {count} 筆已經記在那本帳本，只會捨棄還沒傳的照片。'**
  String uiAppDraftDeletePosted(Object count);

  /// Web path: ui.appDraft.deletedN
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除 {count} 筆，沒有記到帳本'**
  String uiAppDraftDeletedN(Object count);

  /// Web path: ui.appDraft.editTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'修改草稿'**
  String get uiAppDraftEditTitle;

  /// Web path: ui.appDraft.sendPhotosToo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 張照片會一起送出'**
  String uiAppDraftSendPhotosToo(Object count);

  /// Web path: ui.appDraft.keep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先存著'**
  String get uiAppDraftKeep;

  /// Web path: ui.appDraft.kept
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改好了，還沒記到帳本。連上網路後再按送出。'**
  String get uiAppDraftKept;

  /// Web path: ui.appDraft.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆上次可能已經送到，要連上網路才能確認。修改還沒存，連線後再按一次送出，不會變成兩筆。'**
  String get uiAppDraftUnsure;

  /// Web path: ui.appNotice.loading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在確認辨識服務有沒有開放…'**
  String get uiAppNoticeLoading;

  /// Web path: ui.appNotice.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到辨識服務的設定，現在不能開啟。已經開啟的還是可以關閉。'**
  String get uiAppNoticeLoadFailed;

  /// Web path: ui.appNotice.network
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上伺服器，沒有開啟成功。檢查網路後再試一次。'**
  String get uiAppNoticeNetwork;

  /// Web path: ui.appNotice.share
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會分享哪些內容'**
  String get uiAppNoticeShare;

  /// Web path: ui.appNotice.sources
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以接收的 App'**
  String get uiAppNoticeSources;

  /// Web path: ui.appNotice.emptyTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有要確認的通知'**
  String get uiAppNoticeEmptyTitle;

  /// Web path: ui.appNotice.intro
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不會自己記到帳本。看過內容，按確認入帳才會記。'**
  String get uiAppNoticeIntro;

  /// Web path: ui.appNotice.open
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看過再入帳'**
  String get uiAppNoticeOpen;

  /// Web path: ui.appNotice.fill
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補上資料'**
  String get uiAppNoticeFill;

  /// Web path: ui.appNotice.queuedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'辨識好以後，就能在這裡確認。往下拉可以再試一次。'**
  String get uiAppNoticeQueuedHint;

  /// Web path: ui.appTx.draftPosted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只差照片（{count}）'**
  String uiAppTxDraftPosted(Object count);

  /// Web path: ui.appTx.draftPostedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易已經在帳上，不會重複記。這裡只是把照片補傳上去。'**
  String get uiAppTxDraftPostedHint;

  /// Web path: ui.appTx.draftSend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'送出'**
  String get uiAppTxDraftSend;

  /// Web path: ui.appTx.draftSendPhotos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補傳照片'**
  String get uiAppTxDraftSendPhotos;

  /// Web path: ui.appTx.draftDiscard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'捨棄'**
  String get uiAppTxDraftDiscard;

  /// Web path: ui.appTx.draftDropPhotos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不補傳這些照片？'**
  String get uiAppTxDraftDropPhotos;

  /// Web path: ui.appPlan.notSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有網路，還沒有送出。連上後再試一次'**
  String get uiAppPlanNotSent;

  /// Web path: ui.appPlan.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有收到回應，還不確定有沒有存好。再按一次會先確認，不會存兩次'**
  String get uiAppPlanUnsure;

  /// Web path: ui.appPlan.offline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有網路'**
  String get uiAppPlanOffline;

  /// Web path: ui.appPlan.offlineBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連上網路後就看得到，你的資料都還在'**
  String get uiAppPlanOfflineBody;

  /// Web path: ui.appPlan.denied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有權限看這一頁'**
  String get uiAppPlanDenied;

  /// Web path: ui.appPlan.deniedBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請帳本的擁有者幫你開權限'**
  String get uiAppPlanDeniedBody;

  /// Web path: ui.appPlan.server
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器暫時沒有回應'**
  String get uiAppPlanServer;

  /// Web path: ui.appPlan.serverBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你的資料都還在，過一下再試一次'**
  String get uiAppPlanServerBody;

  /// Web path: ui.appPlan.leave
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要離開嗎？'**
  String get uiAppPlanLeave;

  /// Web path: ui.appPlan.leaveBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛才改的內容還沒有存'**
  String get uiAppPlanLeaveBody;

  /// Web path: ui.appPlan.leaveDo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不存，離開'**
  String get uiAppPlanLeaveDo;

  /// Web path: ui.appPlan.max
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最多 {amount}'**
  String uiAppPlanMax(Object amount);

  /// Web path: ui.appPlan.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月'**
  String uiAppPlanMonth(Object month);

  /// Web path: ui.appPlan.monthYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年 {month} 月'**
  String uiAppPlanMonthYear(Object year, Object month);

  /// Web path: ui.appPlan.day
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月 {day} 日'**
  String uiAppPlanDay(Object month, Object day);

  /// Web path: ui.appPlan.dayYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年 {month} 月 {day} 日'**
  String uiAppPlanDayYear(Object year, Object month, Object day);

  /// Web path: ui.appPlan.daysAgo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{days} 天前'**
  String uiAppPlanDaysAgo(Object days);

  /// Web path: ui.appPlan.gone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一筆已經在別的裝置刪掉了'**
  String get uiAppPlanGone;

  /// Web path: ui.appPlan.conflictForm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'別的裝置剛改過這一筆，選好要用哪一邊的再存'**
  String get uiAppPlanConflictForm;

  /// Web path: ui.appPlan.conflictTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'兩邊的內容不一樣'**
  String get uiAppPlanConflictTitle;

  /// Web path: ui.appPlan.theirs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'那邊剛存的'**
  String get uiAppPlanTheirs;

  /// Web path: ui.appPlan.mine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡填的'**
  String get uiAppPlanMine;

  /// Web path: ui.appPlan.useTheirs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改用那邊的'**
  String get uiAppPlanUseTheirs;

  /// Web path: ui.appPlan.saveMine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用這裡填的存'**
  String get uiAppPlanSaveMine;

  /// Web path: ui.appPlan.added
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已新增「{name}」'**
  String uiAppPlanAdded(Object name);

  /// Web path: ui.appPlan.updated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已改好「{name}」'**
  String uiAppPlanUpdated(Object name);

  /// Web path: ui.appPlan.deleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除「{name}」'**
  String uiAppPlanDeleted(Object name);

  /// Web path: ui.appPlan.missing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經刪除'**
  String get uiAppPlanMissing;

  /// Web path: ui.appPlan.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get uiAppPlanName;

  /// Web path: ui.appPlan.needName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先寫名稱'**
  String get uiAppPlanNeedName;

  /// Web path: ui.appPlan.setTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定總預算'**
  String get uiAppPlanSetTotal;

  /// Web path: ui.appPlan.overHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看下面哪些分類超出，再決定要不要調整'**
  String get uiAppPlanOverHint;

  /// Web path: ui.appPlan.spent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已花 {amount}'**
  String uiAppPlanSpent(Object amount);

  /// Web path: ui.appPlan.kept
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定支出先留 {amount}'**
  String uiAppPlanKept(Object amount);

  /// Web path: ui.appPlan.budgetOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算 {amount}'**
  String uiAppPlanBudgetOf(Object amount);

  /// Web path: ui.app.plan.totalOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總預算 {amount}'**
  String uiAppPlanTotalOf(Object amount);

  /// Web path: ui.appPlan.sum
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'各分類合計'**
  String get uiAppPlanSum;

  /// Web path: ui.appPlan.unknownCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除的分類'**
  String get uiAppPlanUnknownCategory;

  /// Web path: ui.appPlan.overBy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超出 {amount}'**
  String uiAppPlanOverBy(Object amount);

  /// Web path: ui.appPlan.left
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還剩 {amount}'**
  String uiAppPlanLeft(Object amount);

  /// Web path: ui.appPlan.leftPast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剩下 {amount}'**
  String uiAppPlanLeftPast(Object amount);

  /// Web path: ui.appPlan.ahead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照這個速度會超出 {amount}'**
  String uiAppPlanAhead(Object amount);

  /// Web path: ui.appPlan.short
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'扣完固定支出會超出 {amount}'**
  String uiAppPlanShort(Object amount);

  /// Web path: ui.appPlan.usedUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛好用完'**
  String get uiAppPlanUsedUp;

  /// Web path: ui.appPlan.enough
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照這個速度夠用'**
  String get uiAppPlanEnough;

  /// Web path: ui.appPlan.used
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用了 {percent}%'**
  String uiAppPlanUsed(Object percent);

  /// Web path: ui.appPlan.fixedGroup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定支出'**
  String get uiAppPlanFixedGroup;

  /// Web path: ui.appPlan.addCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增分類預算'**
  String get uiAppPlanAddCategory;

  /// Web path: ui.appPlan.pickCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選一個分類'**
  String get uiAppPlanPickCategory;

  /// Web path: ui.appPlan.fixedDue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已付 {paid} 筆，還有 {due} 筆'**
  String uiAppPlanFixedDue(Object paid, Object due);

  /// Web path: ui.appPlan.fixedNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {due} 筆沒扣'**
  String uiAppPlanFixedNone(Object due);

  /// Web path: ui.appPlan.fixedPaid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{paid} 筆都付完了'**
  String uiAppPlanFixedPaid(Object paid);

  /// Web path: ui.appPlan.spentOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{used}／{amount}'**
  String uiAppPlanSpentOf(Object used, Object amount);

  /// Web path: ui.appPlan.inside
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已算在{name}裡'**
  String uiAppPlanInside(Object name);

  /// Web path: ui.appPlan.adjust
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'調整預算'**
  String get uiAppPlanAdjust;

  /// Web path: ui.appPlan.others
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有設預算的分類'**
  String get uiAppPlanOthers;

  /// Web path: ui.appPlan.othersMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 個分類'**
  String uiAppPlanOthersMore(Object count);

  /// Web path: ui.appPlan.othersPartial
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不含已設預算的子分類'**
  String get uiAppPlanOthersPartial;

  /// Web path: ui.appPlan.setFor
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定{name}的預算'**
  String uiAppPlanSetFor(Object name);

  /// Web path: ui.appPlan.categories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'各分類的預算'**
  String get uiAppPlanCategories;

  /// Web path: ui.appPlan.adjustAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新設定 {month} 月的預算'**
  String uiAppPlanAdjustAll(Object month);

  /// Web path: ui.appPlan.noLines
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月只設了總預算'**
  String get uiAppPlanNoLines;

  /// Web path: ui.appPlan.onlyTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只設總預算就可以用。想知道錢花在哪裡，再分到各分類'**
  String get uiAppPlanOnlyTotal;

  /// Web path: ui.appPlan.addLines
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分到各分類'**
  String get uiAppPlanAddLines;

  /// Web path: ui.appPlan.adjustTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'調整總預算'**
  String get uiAppPlanAdjustTotal;

  /// Web path: ui.appPlan.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月還沒有預算'**
  String uiAppPlanEmpty(Object month);

  /// Web path: ui.appPlan.emptyBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照上個月花的帶入，再改幾個數字就好'**
  String get uiAppPlanEmptyBody;

  /// Web path: ui.appPlan.setUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定預算'**
  String get uiAppPlanSetUp;

  /// Web path: ui.appPlan.copy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沿用 {month} 月的預算（{count} 個）'**
  String uiAppPlanCopy(Object month, Object count);

  /// Web path: ui.appPlan.copyMissing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補上 {month} 月有、這裡還沒設的 {count} 個'**
  String uiAppPlanCopyMissing(Object month, Object count);

  /// Web path: ui.appPlan.hintEnough
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛好夠用'**
  String get uiAppPlanHintEnough;

  /// Web path: ui.appPlan.hintUsual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平常'**
  String get uiAppPlanHintUsual;

  /// Web path: ui.appPlan.hintLast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上個月花的'**
  String get uiAppPlanHintLast;

  /// Web path: ui.appPlan.hintLastBudget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上個月的預算'**
  String get uiAppPlanHintLastBudget;

  /// Web path: ui.appPlan.budgetTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月{name}'**
  String uiAppPlanBudgetTitle(Object month, Object name);

  /// Web path: ui.appPlan.budgetSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}的預算存好了，{amount}'**
  String uiAppPlanBudgetSaved(Object name, Object amount);

  /// Web path: ui.app.plan.totalSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總預算存好了，{amount}'**
  String uiAppPlanTotalSaved(Object amount);

  /// Web path: ui.appPlan.past
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 {count} 個月：{amounts}'**
  String uiAppPlanPast(Object count, Object amounts);

  /// Web path: ui.appPlan.deleteBudget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除 {month} 月{name}的預算 {amount}？'**
  String uiAppPlanDeleteBudget(Object month, Object name, Object amount);

  /// Web path: ui.appPlan.deleteBudgetBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只刪掉預算，記過的支出都會留著'**
  String get uiAppPlanDeleteBudgetBody;

  /// Web path: ui.appPlan.budgetDeleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除{name}的預算'**
  String uiAppPlanBudgetDeleted(Object name);

  /// Web path: ui.appPlan.copied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'複製好了，{count} 個'**
  String uiAppPlanCopied(Object count);

  /// Web path: ui.appPlan.restored
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經復原'**
  String get uiAppPlanRestored;

  /// Web path: ui.appPlan.changed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算剛在別的裝置改過，看過最新的再試一次'**
  String get uiAppPlanChanged;

  /// Web path: ui.appPlan.partial
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好 {done} 個，還有 {left} 個沒存。'**
  String uiAppPlanPartial(Object done, Object left);

  /// Web path: ui.appPlan.allSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月的預算存好了'**
  String uiAppPlanAllSaved(Object month);

  /// Web path: ui.appPlan.factBudget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算'**
  String get uiAppPlanFactBudget;

  /// Web path: ui.appPlan.factSpent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已花'**
  String get uiAppPlanFactSpent;

  /// Web path: ui.appPlan.factPercent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用了'**
  String get uiAppPlanFactPercent;

  /// Web path: ui.appPlan.factDue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒付的固定支出'**
  String get uiAppPlanFactDue;

  /// Web path: ui.appPlan.factPerDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {days} 天，平均一天'**
  String uiAppPlanFactPerDay(Object days);

  /// Web path: ui.appPlan.about
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'約 {amount}'**
  String uiAppPlanAbout(Object amount);

  /// Web path: ui.appPlan.factBefore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上月同期'**
  String get uiAppPlanFactBefore;

  /// Web path: ui.appPlan.factPrevious
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前一個月'**
  String get uiAppPlanFactPrevious;

  /// Web path: ui.appPlan.seeTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看這些支出'**
  String get uiAppPlanSeeTransactions;

  /// Web path: ui.appPlan.deleteThis
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這個預算'**
  String get uiAppPlanDeleteThis;

  /// Web path: ui.appPlan.setUpTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定 {month} 月預算'**
  String uiAppPlanSetUpTitle(Object month);

  /// Web path: ui.appPlan.next
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下一步'**
  String get uiAppPlanNext;

  /// Web path: ui.appPlan.stepAmounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'調整金額'**
  String get uiAppPlanStepAmounts;

  /// Web path: ui.appPlan.stepTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總預算多少'**
  String get uiAppPlanStepTotal;

  /// Web path: ui.appPlan.stepCheck
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認'**
  String get uiAppPlanStepCheck;

  /// Web path: ui.appPlan.goneShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除'**
  String get uiAppPlanGoneShort;

  /// Web path: ui.appPlan.scope
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要設哪些'**
  String get uiAppPlanScope;

  /// Web path: ui.appPlan.scopeTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只設總預算'**
  String get uiAppPlanScopeTotal;

  /// Web path: ui.appPlan.scopeTotalHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一個數字，管整個月'**
  String get uiAppPlanScopeTotalHint;

  /// Web path: ui.appPlan.scopeAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再分到各分類'**
  String get uiAppPlanScopeAll;

  /// Web path: ui.appPlan.scopeAllHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看得出錢花在哪裡'**
  String get uiAppPlanScopeAllHint;

  /// Web path: ui.appPlan.basis
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額從哪裡來'**
  String get uiAppPlanBasis;

  /// Web path: ui.appPlan.basisNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從現在的預算改'**
  String get uiAppPlanBasisNow;

  /// Web path: ui.appPlan.basisNowHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只改幾個數字'**
  String get uiAppPlanBasisNowHint;

  /// Web path: ui.appPlan.basisUsual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照平常花的'**
  String get uiAppPlanBasisUsual;

  /// Web path: ui.appPlan.basisUsualHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近三個月排在中間的數字，一次大筆不會影響'**
  String get uiAppPlanBasisUsualHint;

  /// Web path: ui.appPlan.basisLast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照上個月花的'**
  String get uiAppPlanBasisLast;

  /// Web path: ui.appPlan.basisLastHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上個月實際花了多少'**
  String get uiAppPlanBasisLastHint;

  /// Web path: ui.appPlan.basisAverage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照平均'**
  String get uiAppPlanBasisAverage;

  /// Web path: ui.appPlan.basisAverageHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近三個月平均一個月花的'**
  String get uiAppPlanBasisAverageHint;

  /// Web path: ui.appPlan.basisBlank
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自己填'**
  String get uiAppPlanBasisBlank;

  /// Web path: ui.appPlan.basisBlankHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從空白開始'**
  String get uiAppPlanBasisBlankHint;

  /// Web path: ui.appPlan.noHistory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前三個月沒有支出紀錄，所以沒有可以參考的金額'**
  String get uiAppPlanNoHistory;

  /// Web path: ui.appPlan.shortHistory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只有 {count} 個月的紀錄，先用這些算'**
  String uiAppPlanShortHistory(Object count);

  /// Web path: ui.appPlan.sumIs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'各分類合計 {amount}'**
  String uiAppPlanSumIs(Object amount);

  /// Web path: ui.appPlan.sumUnder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總預算還有 {amount} 沒分'**
  String uiAppPlanSumUnder(Object amount);

  /// Web path: ui.appPlan.sumOver
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比總預算多 {amount}'**
  String uiAppPlanSumOver(Object amount);

  /// Web path: ui.appPlan.sumSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛好等於總預算'**
  String get uiAppPlanSumSame;

  /// Web path: ui.appPlan.noSpend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近三個月沒有花費'**
  String get uiAppPlanNoSpend;

  /// Web path: ui.appPlan.notSet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不設'**
  String get uiAppPlanNotSet;

  /// Web path: ui.appPlan.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平均每月收入'**
  String get uiAppPlanIncome;

  /// Web path: ui.appPlan.canSave
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照這樣一個月可以存'**
  String get uiAppPlanCanSave;

  /// Web path: ui.appPlan.noChange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額都沒有變，不用再存'**
  String get uiAppPlanNoChange;

  /// Web path: ui.appPlan.changes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會改 {count} 個'**
  String uiAppPlanChanges(Object count);

  /// Web path: ui.appPlan.willDelete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會刪掉這個預算'**
  String get uiAppPlanWillDelete;

  /// Web path: ui.appPlan.new
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新設定'**
  String get uiAppPlanNew;

  /// Web path: ui.appPlan.from
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原本 {amount}'**
  String uiAppPlanFrom(Object amount);

  /// Web path: ui.appPlan.onlyThisMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只改 {month} 月，其他月份不受影響'**
  String uiAppPlanOnlyThisMonth(Object month);

  /// Web path: ui.appPlan.monthlyFixed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平均每月固定支出'**
  String get uiAppPlanMonthlyFixed;

  /// Web path: ui.appPlan.monthlyIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定收入平均每月 {amount}'**
  String uiAppPlanMonthlyIncome(Object amount);

  /// Web path: ui.appPlan.week
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接下來 7 天 {count} 筆，共 {amount}'**
  String uiAppPlanWeek(Object count, Object amount);

  /// Web path: ui.appPlan.weekNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接下來 7 天沒有要付的'**
  String get uiAppPlanWeekNone;

  /// Web path: ui.appPlan.items
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆'**
  String uiAppPlanItems(Object count);

  /// Web path: ui.appPlan.catchUpUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有補記好。看一下重新讀取後的清單，還沒記的可以再按一次，同一期不會記兩次。'**
  String get uiAppPlanCatchUpUnsure;

  /// Web path: ui.appPlan.catchUpLeft
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 筆固定收支補不了，通常是金額或匯率不對。打開檢查，存好後再補記一次。'**
  String uiAppPlanCatchUpLeft(Object count);

  /// Web path: ui.appPlan.withinWeek
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接下來 7 天'**
  String get uiAppPlanWithinWeek;

  /// Web path: ui.appPlan.later
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後'**
  String get uiAppPlanLater;

  /// Web path: ui.appPlan.paused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已暫停'**
  String get uiAppPlanPaused;

  /// Web path: ui.appPlan.pausedNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已暫停・不會自動記帳'**
  String get uiAppPlanPausedNote;

  /// Web path: ui.appPlan.pausedForm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在是暫停的，恢復以後才會照這些日期記'**
  String get uiAppPlanPausedForm;

  /// Web path: ui.appPlan.pause
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫停'**
  String get uiAppPlanPause;

  /// Web path: ui.appPlan.resume
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'恢復'**
  String get uiAppPlanResume;

  /// Web path: ui.appPlan.resumed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已恢復「{name}」，暫停期間的不會補記'**
  String uiAppPlanResumed(Object name);

  /// Web path: ui.appPlan.pausedDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已暫停「{name}」，不會再自動記帳'**
  String uiAppPlanPausedDone(Object name);

  /// Web path: ui.appPlan.fix
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去修正'**
  String get uiAppPlanFix;

  /// Web path: ui.appPlan.noCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原本的分類已經刪除，選一個新的才會繼續記。'**
  String get uiAppPlanNoCategory;

  /// Web path: ui.appPlan.noAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原本的帳戶已經刪除，選一個新的才會繼續記。'**
  String get uiAppPlanNoAccount;

  /// Web path: ui.appPlan.cardOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這張信用卡已經停用，換一個帳戶才會繼續記。'**
  String get uiAppPlanCardOff;

  /// Web path: ui.appPlan.cannotPost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類或帳戶不能用了，重新選過才會繼續記。'**
  String get uiAppPlanCannotPost;

  /// Web path: ui.appPlan.willCatchUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'修好後會從 {date}那一筆開始補記。'**
  String uiAppPlanWillCatchUp(Object date);

  /// Web path: ui.appPlan.enterAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入金額'**
  String get uiAppPlanEnterAmount;

  /// Web path: ui.appPlan.suggested
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可能是固定收支'**
  String get uiAppPlanSuggested;

  /// Web path: ui.appPlan.suggestionOld
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這則建議已經過期。再按一次，會存成你自己新增的固定收支'**
  String get uiAppPlanSuggestionOld;

  /// Web path: ui.appPlan.seen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'出現過 {count} 次'**
  String uiAppPlanSeen(Object count);

  /// Web path: ui.appPlan.onlyRecords
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡只管自動記帳。要停掉訂閱，還是要到原本的服務取消。'**
  String get uiAppPlanOnlyRecords;

  /// Web path: ui.appPlan.recurringEmpty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有固定收支'**
  String get uiAppPlanRecurringEmpty;

  /// Web path: ui.appPlan.recurringEmptyBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'房租、訂閱、薪水設一次，時間到就會自動記好'**
  String get uiAppPlanRecurringEmptyBody;

  /// Web path: ui.appPlan.deleteRecurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除「{name}」（{frequency} {amount}）？'**
  String uiAppPlanDeleteRecurring(Object name, Object frequency, Object amount);

  /// Web path: ui.appPlan.deleteRecurringBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後不會再自動記帳，已經記好的交易都會留著'**
  String get uiAppPlanDeleteRecurringBody;

  /// Web path: ui.appPlan.unnamed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有名稱'**
  String get uiAppPlanUnnamed;

  /// Web path: ui.appPlan.nameOptional
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱（選填）'**
  String get uiAppPlanNameOptional;

  /// Web path: ui.appPlan.nameHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如 Netflix、房租。沒寫會用分類的名稱'**
  String get uiAppPlanNameHint;

  /// Web path: ui.appPlan.aboutTwd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'約當台幣 {amount}'**
  String uiAppPlanAboutTwd(Object amount);

  /// Web path: ui.appPlan.inTwd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'約當台幣'**
  String get uiAppPlanInTwd;

  /// Web path: ui.appPlan.cardFee
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'海外手續費'**
  String get uiAppPlanCardFee;

  /// Web path: ui.appPlan.otherCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶是 {account}，這筆用 {currency} 記'**
  String uiAppPlanOtherCurrency(Object account, Object currency);

  /// Web path: ui.appPlan.excludeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會記到帳上，但不算進支出、收入和預算'**
  String get uiAppPlanExcludeHint;

  /// Web path: ui.appPlan.stats
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'統計'**
  String get uiAppPlanStats;

  /// Web path: ui.appPlan.lastPosted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次記帳'**
  String get uiAppPlanLastPosted;

  /// Web path: ui.appPlan.nextThree
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接下來三次'**
  String get uiAppPlanNextThree;

  /// Web path: ui.appPlan.monthEnd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有 {day} 日的月份，會記在最後一天'**
  String uiAppPlanMonthEnd(Object day);

  /// Web path: ui.appPlan.backfill
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'起始日期在過去，存好後會從 {date}起補記 {count} 筆'**
  String uiAppPlanBackfill(Object date, Object count);

  /// Web path: ui.appPlan.loans
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'貸款'**
  String get uiAppPlanLoans;

  /// Web path: ui.appPlan.addLoan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增貸款'**
  String get uiAppPlanAddLoan;

  /// Web path: ui.appPlan.addGoal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增目標'**
  String get uiAppPlanAddGoal;

  /// Web path: ui.appPlan.editLoan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯貸款'**
  String get uiAppPlanEditLoan;

  /// Web path: ui.appPlan.noGoals
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有目標。旅行、換車、緊急備用金都可以設'**
  String get uiAppPlanNoGoals;

  /// Web path: ui.appPlan.noLoans
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有貸款。填好本金和利率，就看得到什麼時候還清'**
  String get uiAppPlanNoLoans;

  /// Web path: ui.appPlan.goalsEmpty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有目標或貸款'**
  String get uiAppPlanGoalsEmpty;

  /// Web path: ui.appPlan.goalsEmptyBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設一個想存到的金額，這裡會算出每個月要存多少'**
  String get uiAppPlanGoalsEmptyBody;

  /// Web path: ui.appPlan.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已存'**
  String get uiAppPlanSaved;

  /// Web path: ui.appPlan.goalDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經存到了'**
  String get uiAppPlanGoalDone;

  /// Web path: ui.appPlan.goalUnlinked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒連結帳戶或分類，所以不知道存了多少'**
  String get uiAppPlanGoalUnlinked;

  /// Web path: ui.appPlan.goalMonthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月再存 {amount}，{date}就能達成'**
  String uiAppPlanGoalMonthly(Object amount, Object date);

  /// Web path: ui.appPlan.goalLastMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再存 {amount}，{date}就能達成'**
  String uiAppPlanGoalLastMonth(Object amount, Object date);

  /// Web path: ui.appPlan.goalPast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date}到期了，還差 {amount}'**
  String uiAppPlanGoalPast(Object date, Object amount);

  /// Web path: ui.appPlan.goalLate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照現在的速度會晚 {months} 個月'**
  String uiAppPlanGoalLate(Object months);

  /// Web path: ui.app.plan.paceLine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照現在的速度：{what}'**
  String uiAppPlanPaceLine(Object what);

  /// Web path: ui.appPlan.goalBehind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比平均進度少存 {amount}'**
  String uiAppPlanGoalBehind(Object amount);

  /// Web path: ui.appPlan.goalLeft
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還差'**
  String get uiAppPlanGoalLeft;

  /// Web path: ui.appPlan.goalOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已存 {saved}／{target}（{percent}%）'**
  String uiAppPlanGoalOf(Object saved, Object target, Object percent);

  /// Web path: ui.appPlan.goalName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標名稱'**
  String get uiAppPlanGoalName;

  /// Web path: ui.appPlan.goalNameHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如：日本旅行'**
  String get uiAppPlanGoalNameHint;

  /// Web path: ui.appPlan.goalAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標金額'**
  String get uiAppPlanGoalAmount;

  /// Web path: ui.appPlan.already
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個帳戶現在的餘額已經夠了'**
  String get uiAppPlanAlready;

  /// Web path: ui.appPlan.needMonthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還差 {left}，每個月大約要存 {amount}'**
  String uiAppPlanNeedMonthly(Object left, Object amount);

  /// Web path: ui.appPlan.link
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存在哪裡'**
  String get uiAppPlanLink;

  /// Web path: ui.appPlan.linkHow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'怎麼知道存了多少'**
  String get uiAppPlanLinkHow;

  /// Web path: ui.appPlan.linkAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看帳戶餘額'**
  String get uiAppPlanLinkAccount;

  /// Web path: ui.appPlan.linkCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看分類支出'**
  String get uiAppPlanLinkCategory;

  /// Web path: ui.appPlan.linkAccountHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶現在的餘額就是已經存的'**
  String get uiAppPlanLinkAccountHint;

  /// Web path: ui.appPlan.linkCategoryHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從設定目標那天起，記在這個分類的都算已經存的'**
  String get uiAppPlanLinkCategoryHint;

  /// Web path: ui.appPlan.linkNoneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只看得到目標金額和日期，不會自己更新進度'**
  String get uiAppPlanLinkNoneHint;

  /// Web path: ui.appPlan.pace
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前平均'**
  String get uiAppPlanPace;

  /// Web path: ui.appPlan.paceSoon
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再過兩週才看得出來'**
  String get uiAppPlanPaceSoon;

  /// Web path: ui.appPlan.perMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月 {amount}'**
  String uiAppPlanPerMonth(Object amount);

  /// Web path: ui.appPlan.atThisPace
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照現在的速度'**
  String get uiAppPlanAtThisPace;

  /// Web path: ui.appPlan.reach
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date}達成'**
  String uiAppPlanReach(Object date);

  /// Web path: ui.appPlan.never
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這樣還存不到'**
  String get uiAppPlanNever;

  /// Web path: ui.appPlan.deleteGoal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除目標「{name}」（{amount}）？'**
  String uiAppPlanDeleteGoal(Object name, Object amount);

  /// Web path: ui.appPlan.deleteGoalBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只刪掉目標，帳戶和記過的交易都不會變'**
  String get uiAppPlanDeleteGoalBody;

  /// Web path: ui.appPlan.trialTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'試算：每個月存'**
  String get uiAppPlanTrialTitle;

  /// Web path: ui.appPlan.trialNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只是試算，不會改變目標'**
  String get uiAppPlanTrialNote;

  /// Web path: ui.appPlan.onTime
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛好趕上'**
  String get uiAppPlanOnTime;

  /// Web path: ui.appPlan.earlier
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比目標早 {months} 個月'**
  String uiAppPlanEarlier(Object months);

  /// Web path: ui.appPlan.laterThan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比目標晚 {months} 個月'**
  String uiAppPlanLaterThan(Object months);

  /// Web path: ui.appPlan.less
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'減少 {amount}'**
  String uiAppPlanLess(Object amount);

  /// Web path: ui.appPlan.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'增加 {amount}'**
  String uiAppPlanMore(Object amount);

  /// Web path: ui.appPlan.loanName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'貸款名稱'**
  String get uiAppPlanLoanName;

  /// Web path: ui.appPlan.loanNameHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如：車貸'**
  String get uiAppPlanLoanNameHint;

  /// Web path: ui.appPlan.loanAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'借款金額'**
  String get uiAppPlanLoanAmount;

  /// Web path: ui.appPlan.loanRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'年利率'**
  String get uiAppPlanLoanRate;

  /// Web path: ui.appPlan.loanPeriods
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期數（月）'**
  String get uiAppPlanLoanPeriods;

  /// Web path: ui.appPlan.loanStart
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第一次繳款日'**
  String get uiAppPlanLoanStart;

  /// Web path: ui.appPlan.loanStartHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後每個月同一天繳'**
  String get uiAppPlanLoanStartHint;

  /// Web path: ui.appPlan.needRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填 0 到 100，沒有利息就填 0'**
  String get uiAppPlanNeedRate;

  /// Web path: ui.appPlan.needPeriods
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填 1 到 600'**
  String get uiAppPlanNeedPeriods;

  /// Web path: ui.appPlan.years
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{years} 年'**
  String uiAppPlanYears(Object years);

  /// Web path: ui.appPlan.yearsMonths
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{years} 年 {months} 個月'**
  String uiAppPlanYearsMonths(Object years, Object months);

  /// Web path: ui.appPlan.loanImpossible
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這樣算不出每月金額，請確認金額、利率和期數'**
  String get uiAppPlanLoanImpossible;

  /// Web path: ui.appPlan.loanInvalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這樣算不出每月金額，要調整金額、利率或期數'**
  String get uiAppPlanLoanInvalid;

  /// Web path: ui.appPlan.loanEstimate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'試算，實際以銀行為準'**
  String get uiAppPlanLoanEstimate;

  /// Web path: ui.appPlan.loanInterest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'利息總共'**
  String get uiAppPlanLoanInterest;

  /// Web path: ui.appPlan.loanInterestLeft
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒付的利息'**
  String get uiAppPlanLoanInterestLeft;

  /// Web path: ui.appPlan.loanNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照本金、利率和日期推算，沒有記錄實際的還款，以銀行為準'**
  String get uiAppPlanLoanNote;

  /// Web path: ui.appPlan.loanEnds
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預計 {date}還清'**
  String uiAppPlanLoanEnds(Object date);

  /// Web path: ui.appPlan.loanDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後一期的日期已經過了'**
  String get uiAppPlanLoanDone;

  /// Web path: ui.appPlan.loanElapsed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'依時程應已還 {elapsed}／{periods} 期'**
  String uiAppPlanLoanElapsed(Object elapsed, Object periods);

  /// Web path: ui.appPlan.loanLeft
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剩餘本金 {amount}'**
  String uiAppPlanLoanLeft(Object amount);

  /// Web path: ui.appPlan.loanNext
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下次 {date}（{away}）繳 {amount}'**
  String uiAppPlanLoanNext(Object date, Object away, Object amount);

  /// Web path: ui.appPlan.nextPayment
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下次繳款，{date}（{away}）'**
  String uiAppPlanNextPayment(Object date, Object away);

  /// Web path: ui.appPlan.deleteLoan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除貸款「{name}」（借款 {amount}）？'**
  String uiAppPlanDeleteLoan(Object name, Object amount);

  /// Web path: ui.appPlan.deleteLoanBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只刪掉這份試算，帳戶和記過的交易都不會變'**
  String get uiAppPlanDeleteLoanBody;

  /// Web path: ui.appPlan.faster
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'試算：每個月多還'**
  String get uiAppPlanFaster;

  /// Web path: ui.appPlan.fasterResult
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date}還清，早 {months} 個月，少付 {interest} 利息'**
  String uiAppPlanFasterResult(Object date, Object months, Object interest);

  /// Web path: ui.appPlan.fasterNoInterest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date}還清，早 {months} 個月'**
  String uiAppPlanFasterNoInterest(Object date, Object months);

  /// Web path: ui.appPlan.fasterNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多還這些還不會提早一個月'**
  String get uiAppPlanFasterNone;

  /// Web path: ui.appPlan.showPast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看前面 {count} 期'**
  String uiAppPlanShowPast(Object count);

  /// Web path: ui.appPlan.hidePast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收起前面 {count} 期'**
  String uiAppPlanHidePast(Object count);

  /// Web path: ui.appPlan.period
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {period} 期'**
  String uiAppPlanPeriod(Object period);

  /// Web path: ui.appPlan.periodNext
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下一次'**
  String get uiAppPlanPeriodNext;

  /// Web path: ui.appPlan.periodParts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本金 {principal}・利息 {interest}・剩 {balance}'**
  String uiAppPlanPeriodParts(
    Object principal,
    Object interest,
    Object balance,
  );

  /// Web path: ui.appPlan.deleteChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一筆剛在別的裝置改過，還沒有刪除。看過現在的內容再刪一次'**
  String get uiAppPlanDeleteChanged;

  /// Web path: ui.appMore.calendar
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'行事曆'**
  String get uiAppMoreCalendar;

  /// Web path: ui.appMore.reconcile
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳'**
  String get uiAppMoreReconcile;

  /// Web path: ui.appMore.settings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號與偏好'**
  String get uiAppMoreSettings;

  /// Web path: ui.appMore.hideHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額改成圓點，在外面看也放心'**
  String get uiAppMoreHideHint;

  /// Web path: ui.appMore.ledgerReadOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}，只能查看'**
  String uiAppMoreLedgerReadOnly(Object name);

  /// Web path: ui.appMore.logoutTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要登出嗎？'**
  String get uiAppMoreLogoutTitle;

  /// Web path: ui.appMore.logoutHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記好的帳都存在伺服器上，下次登入就看得到。'**
  String get uiAppMoreLogoutHint;

  /// Web path: ui.appNews.fresh
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新版本改了什麼'**
  String get uiAppNewsFresh;

  /// Web path: ui.appNews.had
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你的版本已經有的'**
  String get uiAppNewsHad;

  /// Web path: ui.appNews.updatePlay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請回到原本安裝 AssetPilot 的地方查看更新。剛推出的版本可能還沒出現在那裡。'**
  String get uiAppNewsUpdateSource;

  /// Web path: ui.appNews.checkFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在查不到有沒有新版本，請確認網路後再試一次。'**
  String get uiAppNewsCheckFailed;

  /// Web path: ui.appNews.serverOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只更新伺服器和網頁'**
  String get uiAppNewsServerOnly;

  /// Web path: ui.appNews.security
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'安全性'**
  String get uiAppNewsSecurity;

  /// Web path: ui.appNews.other
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他變更'**
  String get uiAppNewsOther;

  /// Web path: ui.appNews.showAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看全部 {count} 項'**
  String uiAppNewsShowAll(Object count);

  /// Web path: ui.appNews.earlier
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看更早的版本'**
  String get uiAppNewsEarlier;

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

  /// Web path: ui.appChart.today
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今天'**
  String get uiAppChartToday;

  /// Web path: ui.appChart.lastMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上月'**
  String get uiAppChartLastMonth;

  /// Web path: ui.appChart.monthName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月'**
  String uiAppChartMonthName(Object month);

  /// Web path: ui.appChart.monthSameDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月同日'**
  String uiAppChartMonthSameDay(Object month);

  /// Web path: ui.appChart.dayOfMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{day} 日'**
  String uiAppChartDayOfMonth(Object day);

  /// Web path: ui.appChart.budget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算 {amount}'**
  String uiAppChartBudget(Object amount);

  /// Web path: ui.appChart.lessThanLast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上月同期少花 {amount}'**
  String uiAppChartLessThanLast(Object amount);

  /// Web path: ui.appChart.moreThanLast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上月同期多花 {amount}'**
  String uiAppChartMoreThanLast(Object amount);

  /// Web path: ui.appChart.sameThanLast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和上月同期一樣'**
  String get uiAppChartSameThanLast;

  /// Web path: ui.appChart.lessThanPrevious
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比前一個月少花 {amount}'**
  String uiAppChartLessThanPrevious(Object amount);

  /// Web path: ui.appChart.moreThanPrevious
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比前一個月多花 {amount}'**
  String uiAppChartMoreThanPrevious(Object amount);

  /// Web path: ui.appChart.sameThanPrevious
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和前一個月一樣'**
  String get uiAppChartSameThanPrevious;

  /// Web path: ui.appChart.spent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已花'**
  String get uiAppChartSpent;

  /// Web path: ui.appChart.kept
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定支出先留'**
  String get uiAppChartKept;

  /// Web path: ui.appChart.canSpend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還能花'**
  String get uiAppChartCanSpend;

  /// Web path: ui.appChart.remaining
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剩下'**
  String get uiAppChartRemaining;

  /// Web path: ui.appChart.willExceed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預計超出'**
  String get uiAppChartWillExceed;

  /// Web path: ui.appChart.exceeded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超出預算'**
  String get uiAppChartExceeded;

  /// Web path: ui.appChart.cumulative
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'累計'**
  String get uiAppChartCumulative;

  /// Web path: ui.appChart.thatDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'當天'**
  String get uiAppChartThatDay;

  /// Web path: ui.appChart.lastMonthSameDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上月同日'**
  String get uiAppChartLastMonthSameDay;

  /// Web path: ui.appChart.routeSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月累計花了 {amount}'**
  String uiAppChartRouteSummary(Object amount);

  /// Web path: ui.appChart.routeSummaryPast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月累計花了 {amount}'**
  String uiAppChartRouteSummaryPast(Object month, Object amount);

  /// Web path: ui.appChart.hiddenNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額已隱藏'**
  String get uiAppChartHiddenNote;

  /// Web path: ui.appChart.showTable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看表格'**
  String get uiAppChartShowTable;

  /// Web path: ui.appChart.showChart
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看圖'**
  String get uiAppChartShowChart;

  /// Web path: ui.appChart.updating
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新中'**
  String get uiAppChartUpdating;

  /// Web path: ui.appChart.stale
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新失敗，先顯示上次的資料'**
  String get uiAppChartStale;

  /// Web path: ui.appChart.loading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀取中'**
  String get uiAppChartLoading;

  /// Web path: ui.appChart.noData
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間沒有資料'**
  String get uiAppChartNoData;

  /// Web path: ui.appChart.noSpending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間沒有支出'**
  String get uiAppChartNoSpending;

  /// Web path: ui.appChart.singleHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再多一筆紀錄，就能看走勢'**
  String get uiAppChartSingleHint;

  /// Web path: ui.appChart.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'圖表沒有讀到資料，你的紀錄沒有受影響'**
  String get uiAppChartFailed;

  /// Web path: ui.appChart.retry
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再試一次'**
  String get uiAppChartRetry;

  /// Web path: ui.appChart.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get uiAppChartDate;

  /// Web path: ui.appChart.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'月份'**
  String get uiAppChartMonth;

  /// Web path: ui.appChart.missing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有資料'**
  String get uiAppChartMissing;

  /// Web path: ui.appChart.others
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他 {count} 類'**
  String uiAppChartOthers(Object count);

  /// Web path: ui.appChart.allOne
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部都是{name}'**
  String uiAppChartAllOne(Object name);

  /// Web path: ui.appChart.share
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'占 {percent}'**
  String uiAppChartShare(Object percent);

  /// Web path: ui.appChart.buy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'買'**
  String get uiAppChartBuy;

  /// Web path: ui.appChart.sell
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣'**
  String get uiAppChartSell;

  /// Web path: ui.appChart.dividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'除息'**
  String get uiAppChartDividend;

  /// Web path: ui.appChart.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出'**
  String get uiAppChartExpense;

  /// Web path: ui.appChart.noneThatDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有花錢'**
  String get uiAppChartNoneThatDay;

  /// Web path: ui.appChart.notYet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒到'**
  String get uiAppChartNotYet;

  /// Web path: ui.appChart.lineSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}最新 {latest}，最高是 {high}，最低是 {low}'**
  String uiAppChartLineSummary(
    Object name,
    Object latest,
    Object high,
    Object low,
  );

  /// Web path: ui.appChart.barSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}最高是 {high}'**
  String uiAppChartBarSummary(Object name, Object high);

  /// Web path: ui.appChart.heatSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月有 {days} 天花錢，最多是 {date} 日的 {amount}'**
  String uiAppChartHeatSummary(
    Object month,
    Object days,
    Object date,
    Object amount,
  );

  /// Web path: features.stocks.settings.stockStatusTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票狀態管理'**
  String get featuresStocksSettingsStockStatusTitle;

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

  /// Mobile compatibility string: 已刪除
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除'**
  String get mobileLegacyDeleted;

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

  /// Mobile compatibility string: 主題
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'主題'**
  String get mobileLegacyTheme;

  /// Mobile compatibility string: 未命名 Passkey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未命名 Passkey'**
  String get mobileLegacyUnnamedPasskey;

  /// Mobile compatibility string: 未綁定
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未綁定'**
  String get mobileLegacyNotLinked;

  /// Mobile compatibility string: 目前沒有更新內容
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前沒有更新內容'**
  String get mobileLegacyNoReleaseNotesAvailable;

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

  /// Mobile compatibility string: 刪除交易
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除交易'**
  String get mobileLegacyDeleteTransaction;

  /// Mobile compatibility string: 刪除照片
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除照片'**
  String get mobileLegacyDeletePhoto;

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

  /// Mobile compatibility string: 每月最後一天
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月最後一天'**
  String get mobileLegacyLastDayOfEachMonth;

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

  /// Mobile compatibility string: 注意
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'注意'**
  String get mobileLegacyNotice;

  /// Mobile compatibility string: 股利同步完成
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利同步完成'**
  String get mobileLegacyDividendSyncCompleted;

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

  /// Mobile compatibility string: 起始日
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'起始日'**
  String get mobileLegacyStartDate;

  /// Mobile compatibility string: 帳號已刪除
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號已刪除'**
  String get mobileLegacyAccountDeleted;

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

  /// Mobile compatibility string: 清除日期
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除日期'**
  String get mobileLegacyClearDates;

  /// Mobile compatibility string: 備註（選填）
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備註（選填）'**
  String get mobileLegacyNoteOptional;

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

  /// Mobile compatibility string: 登入裝置
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入裝置'**
  String get mobileLegacySignedInDevices;

  /// Mobile compatibility string: 結束日
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束日'**
  String get mobileLegacyEndDate;

  /// Mobile compatibility string: 匯率須大於 0
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率須大於 0'**
  String get mobileLegacyExchangeRateMustBeGreaterThan0;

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

  /// Mobile compatibility string: 預算
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算'**
  String get mobileLegacyBudgets;

  /// Mobile compatibility string: 幣別設定
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別設定'**
  String get mobileLegacyCurrencySettings;

  /// Mobile compatibility string: 確定要刪除這張已上傳的照片嗎？此動作無法復原。
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定要刪除這張已上傳的照片嗎？此動作無法復原。'**
  String get mobileLegacyDeleteThisUploadedPhotoThisCannotBeUndone;

  /// Mobile compatibility string: 請選擇分類
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇分類'**
  String get mobileLegacySelectACategory;

  /// Mobile compatibility string: 請選擇帳戶
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇帳戶'**
  String get mobileLegacySelectAnAccount;

  /// Mobile compatibility string: 篩選交易
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'篩選交易'**
  String get mobileLegacyFilterTransactions;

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

  /// Mobile dynamic message: mobile.dynamic.dayOfMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{day} 號'**
  String mobileDynamicDayOfMonth(Object day);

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

  /// Mobile dynamic message: mobile.dynamic.providerLoginFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{provider} 登入失敗：{error}'**
  String mobileDynamicProviderLoginFailed(Object provider, Object error);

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

  /// Mobile dynamic message: mobile.dynamic.unknownHttpMethod
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'未知的 HTTP method: {method}'**
  String mobileDynamicUnknownHttpMethod(Object method);

  /// Mobile dynamic message: mobile.dynamic.deleteTransactionDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確定刪除這筆 {date} 的交易？此動作無法復原。'**
  String mobileDynamicDeleteTransactionDate(Object date);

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

  /// Web path: ui.ai.can.createShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增'**
  String get uiAiCanCreateShort;

  /// Web path: ui.ai.can.noteShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改備註'**
  String get uiAiCanNoteShort;

  /// Web path: ui.ai.how.steps
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要再連一個，怎麼做'**
  String get uiAiHowSteps;

  /// Web path: ui.ai.how.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連上 ChatGPT 或 Claude'**
  String get uiAiHowTitle;

  /// Web path: ui.ai.how.intro
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連好後，可以直接問它「這個月吃飯花了多少」。它會讀這裡的帳來回答。'**
  String get uiAiHowIntro;

  /// Web path: ui.ai.how.address
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連線位址'**
  String get uiAiHowAddress;

  /// Web path: ui.ai.how.step1
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'複製上面的連線位址。'**
  String get uiAiHowStep1;

  /// Web path: ui.ai.how.step2
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'打開 ChatGPT 或 Claude 的設定，找「連接器」（Connectors），選新增自訂的，把位址貼上。各家的名稱可能不同，有些方案沒有這個功能。'**
  String get uiAiHowStep2;

  /// Web path: ui.ai.how.readOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛連上時只能看，不能新增或修改。要多給權限，到下面點那個工具。30 天沒有用會自動失效，再連一次就好。'**
  String get uiAiHowReadOnly;

  /// Web path: ui.ai.list.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在連了哪些'**
  String get uiAiListTitle;

  /// Web path: ui.ai.list.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有連上任何工具'**
  String get uiAiListEmpty;

  /// Web path: ui.ai.list.emptyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照上面的步驟連好後，會出現在這裡。'**
  String get uiAiListEmptyHint;

  /// Web path: ui.ai.list.partFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有一部分沒有讀到，清單可能不完整。'**
  String get uiAiListPartFailed;

  /// Web path: ui.ai.list.personal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'個人憑證'**
  String get uiAiListPersonal;

  /// Web path: ui.ai.can.read
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只能看'**
  String get uiAiCanRead;

  /// Web path: ui.ai.can.create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以新增'**
  String get uiAiCanCreate;

  /// Web path: ui.ai.can.note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以改備註'**
  String get uiAiCanNote;

  /// Web path: ui.ai.can.readAnd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以看、{list}'**
  String uiAiCanReadAnd(Object list);

  /// Web path: ui.ai.sheet.can
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以做什麼'**
  String get uiAiSheetCan;

  /// Web path: ui.ai.sheet.read
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可用的查詢工具'**
  String get uiAiSheetRead;

  /// Web path: ui.ai.sheet.readWhat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寫入開關立即生效。修改期限或勾選下方的查詢工具後，請按儲存。不同工具可能查到相同資料。'**
  String get uiAiSheetReadWhat;

  /// Web path: ui.ai.sheet.createHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幫你記一筆交易或信用卡還款。只能新增，不能修改或刪除。'**
  String get uiAiSheetCreateHint;

  /// Web path: ui.ai.sheet.noteHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只能改交易的備註，金額、日期、分類都不能改。'**
  String get uiAiSheetNoteHint;

  /// Web path: ui.ai.sheet.never
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不管怎麼設定，它都不能刪除你的資料。'**
  String get uiAiSheetNever;

  /// Web path: ui.ai.sheet.since
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第一次連上'**
  String get uiAiSheetSince;

  /// Web path: ui.ai.cut.action
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'中斷'**
  String get uiAiCutAction;

  /// Web path: ui.ai.cut.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'中斷這個 AI 工具？'**
  String get uiAiCutTitle;

  /// Web path: ui.ai.cut.effect
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'它會立刻不能再讀你的資料。'**
  String get uiAiCutEffect;

  /// Web path: ui.ai.cut.again
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要再用，得從那個工具重新連線，再允許一次。'**
  String get uiAiCutAgain;

  /// Web path: ui.ai.cut.keep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'它之前幫你記的帳會留著，已經讀過的內容也收不回來。'**
  String get uiAiCutKeep;

  /// Web path: ui.ai.cut.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已中斷「{name}」'**
  String uiAiCutDone(Object name);

  /// Web path: ui.ai.pat.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'進階：個人憑證'**
  String get uiAiPatTitle;

  /// Web path: ui.ai.pat.intro
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有些工具不能用上面的方法登入，要自己貼一串憑證。多數人用不到。'**
  String get uiAiPatIntro;

  /// Web path: ui.ai.pat.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增憑證'**
  String get uiAiPatAdd;

  /// Web path: ui.ai.pat.create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立憑證'**
  String get uiAiPatCreate;

  /// Web path: ui.ai.pat.nameHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寫給哪個工具用的，之後才認得出來。'**
  String get uiAiPatNameHint;

  /// Web path: ui.ai.pat.once
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'憑證建好了，現在就複製'**
  String get uiAiPatOnce;

  /// Web path: ui.ai.pat.onceHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這串文字只會出現這一次，關掉後誰都看不到。拿到它的人就能看你的帳，不要貼給別人。'**
  String get uiAiPatOnceHint;

  /// Web path: ui.ai.pat.revokeTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷這組憑證？'**
  String get uiAiPatRevokeTitle;

  /// Web path: ui.ai.pat.revokeEffect
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用這組憑證的工具會立刻不能再讀你的資料。'**
  String get uiAiPatRevokeEffect;

  /// Web path: ui.ai.pat.revokeNoUndo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷後不能恢復，要用就得重新建立一組。'**
  String get uiAiPatRevokeNoUndo;

  /// Web path: ui.appAi.step3
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'它會打開 AssetPilot 的網頁請你登入。看清楚是哪個工具，按「允許連接」就連好了。'**
  String get uiAppAiStep3;

  /// Web path: ui.appAi.toolLedgers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢可存取帳本'**
  String get uiAppAiToolLedgers;

  /// Web path: ui.appAi.toolTransactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢交易明細'**
  String get uiAppAiToolTransactions;

  /// Web path: ui.appAi.toolSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'彙整收支'**
  String get uiAppAiToolSummary;

  /// Web path: ui.appAi.toolAccounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢帳戶'**
  String get uiAppAiToolAccounts;

  /// Web path: ui.appAi.toolCategories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢收支分類'**
  String get uiAppAiToolCategories;

  /// Web path: ui.appAi.toolBudgets
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢預算'**
  String get uiAppAiToolBudgets;

  /// Web path: ui.appAi.toolRecurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢固定收支'**
  String get uiAppAiToolRecurring;

  /// Web path: ui.appAi.toolHoldings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢股票持股'**
  String get uiAppAiToolHoldings;

  /// Web path: ui.appAi.toolTrades
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢股票交易'**
  String get uiAppAiToolTrades;

  /// Web path: ui.appAi.toolDividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢股票股利'**
  String get uiAppAiToolDividends;

  /// Web path: ui.appAi.toolStockPlans
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢股票定期定額'**
  String get uiAppAiToolStockPlans;

  /// Web path: ui.appAi.toolRealized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢股票已實現損益'**
  String get uiAppAiToolRealized;

  /// Web path: ui.appAi.toolRepayPreview
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡還款分配試算'**
  String get uiAppAiToolRepayPreview;

  /// Web path: ui.appAi.toolRepayments
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢信用卡還款紀錄'**
  String get uiAppAiToolRepayments;

  /// Web path: ui.appAi.toolTags
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢標籤'**
  String get uiAppAiToolTags;

  /// Web path: ui.appAi.toolGoals
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢目標'**
  String get uiAppAiToolGoals;

  /// Web path: ui.appAi.toolLoans
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢貸款'**
  String get uiAppAiToolLoans;

  /// Web path: admin.roleChange.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'調整使用者角色'**
  String get adminRoleChangeTitle;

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

  /// Web path: admin.userDelete.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除使用者'**
  String get adminUserDeleteTitle;

  /// Web path: admin.userDelete.lastAdmin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法刪除：這是系統最後一位管理員。'**
  String get adminUserDeleteLastAdmin;

  /// Web path: admin.userDelete.lastSuperAdmin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'無法刪除：這是系統最後一位超級管理員，刪除後將無人能執行變更操作。'**
  String get adminUserDeleteLastSuperAdmin;

  /// Web path: ui.admin.on
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開'**
  String get uiAdminOn;

  /// Web path: ui.admin.off
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關'**
  String get uiAdminOff;

  /// Web path: ui.admin.yes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'是'**
  String get uiAdminYes;

  /// Web path: ui.admin.no
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不是'**
  String get uiAdminNo;

  /// Web path: ui.admin.undo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'放棄修改'**
  String get uiAdminUndo;

  /// Web path: ui.admin.howTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'怎麼設定'**
  String get uiAdminHowTo;

  /// Web path: ui.admin.toTransfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到匯入匯出'**
  String get uiAdminToTransfer;

  /// Web path: ui.admin.readOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你是一般管理員，可以看全部的狀態，不能修改。要改的話，請找超級管理員。'**
  String get uiAdminReadOnly;

  /// Web path: ui.admin.readOnlyHere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你是一般管理員，這裡只能看。'**
  String get uiAdminReadOnlyHere;

  /// Web path: ui.admin.groups.people
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用者'**
  String get uiAdminGroupsPeople;

  /// Web path: ui.admin.groups.service
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'服務'**
  String get uiAdminGroupsService;

  /// Web path: ui.admin.groups.data
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料'**
  String get uiAdminGroupsData;

  /// Web path: ui.admin.groups.security
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'安全'**
  String get uiAdminGroupsSecurity;

  /// Web path: ui.admin.sections.users
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用者與權限'**
  String get uiAdminSectionsUsers;

  /// Web path: ui.admin.sections.signup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'註冊與登入'**
  String get uiAdminSectionsSignup;

  /// Web path: ui.admin.sections.logins
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入紀錄'**
  String get uiAdminSectionsLogins;

  /// Web path: ui.admin.sections.email
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄信'**
  String get uiAdminSectionsEmail;

  /// Web path: ui.admin.sections.push
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'推播'**
  String get uiAdminSectionsPush;

  /// Web path: ui.admin.sections.reports
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'報表寄送'**
  String get uiAdminSectionsReports;

  /// Web path: ui.admin.sections.stocks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股價更新'**
  String get uiAdminSectionsStocks;

  /// Web path: ui.admin.sections.ai
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'通知辨識'**
  String get uiAdminSectionsAi;

  /// Web path: ui.admin.sections.photos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片'**
  String get uiAdminSectionsPhotos;

  /// Web path: ui.admin.sections.backup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份'**
  String get uiAdminSectionsBackup;

  /// Web path: ui.admin.sections.audit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'操作紀錄'**
  String get uiAdminSectionsAudit;

  /// Web path: ui.admin.sections.keys
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金鑰輪替'**
  String get uiAdminSectionsKeys;

  /// Web path: ui.admin.sections.certs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網站憑證'**
  String get uiAdminSectionsCerts;

  /// Web path: ui.admin.sections.time
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器時間'**
  String get uiAdminSectionsTime;

  /// Web path: ui.admin.about.users
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'按一個人看明細、改角色或刪除。'**
  String get uiAdminAboutUsers;

  /// Web path: ui.admin.about.signup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'決定誰可以註冊，以及管理員可以從哪些網路位址進來。'**
  String get uiAdminAboutSignup;

  /// Web path: ui.admin.about.logins
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成功和失敗的登入都會記下來，保留 90 天。'**
  String get uiAdminAboutLogins;

  /// Web path: ui.admin.about.email
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'報表、帳本邀請和測試信都從這裡寄出。'**
  String get uiAdminAboutEmail;

  /// Web path: ui.admin.about.push
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讓瀏覽器和電腦跳出提醒通知。'**
  String get uiAdminAboutPush;

  /// Web path: ui.admin.about.reports
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'定期把收支報表寄到使用者的信箱。'**
  String get uiAdminAboutReports;

  /// Web path: ui.admin.about.stocks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'台股開盤時，定時更新所有人持股的現價。'**
  String get uiAdminAboutStocks;

  /// Web path: ui.admin.about.ai
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把 iPhone 收到的消費通知交給辨識服務，變成一筆待確認的草稿。'**
  String get uiAdminAboutAi;

  /// Web path: ui.admin.about.photos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳時附上的照片放在哪裡，以及怎麼保護。'**
  String get uiAdminAboutPhotos;

  /// Web path: ui.admin.about.backup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看上次備份是什麼時候、有沒有成功。'**
  String get uiAdminAboutBackup;

  /// Web path: ui.admin.about.audit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出、還原、改設定、改權限都會留下紀錄。'**
  String get uiAdminAboutAudit;

  /// Web path: ui.admin.about.keys
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入、API 金鑰和照片各用一把金鑰加密，可以定期換新的。'**
  String get uiAdminAboutKeys;

  /// Web path: ui.admin.about.certs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網站放在 Cloudflare 後面時才需要。'**
  String get uiAdminAboutCerts;

  /// Web path: ui.admin.about.time
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時鐘差太多，登入和 Passkey 可能會失敗。'**
  String get uiAdminAboutTime;

  /// Web path: ui.admin.act.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已存好'**
  String get uiAdminActSaved;

  /// Web path: ui.admin.act.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有做完。已經重新讀取，先看看現在的狀態，再決定要不要再按一次。'**
  String get uiAdminActUnsure;

  /// Web path: ui.admin.act.jobUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，伺服器可能還在做。過幾分鐘再看一次；還沒做完時再按，也不會同時做兩次。'**
  String get uiAdminActJobUnsure;

  /// Web path: ui.admin.confirm.type
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入「{word}」'**
  String uiAdminConfirmType(Object word);

  /// Web path: ui.admin.time.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不到 1 秒'**
  String get uiAdminTimeNone;

  /// Web path: ui.admin.time.seconds
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 秒'**
  String uiAdminTimeSeconds(Object count);

  /// Web path: ui.admin.time.minutes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 分鐘'**
  String uiAdminTimeMinutes(Object count);

  /// Web path: ui.admin.time.hours
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 小時'**
  String uiAdminTimeHours(Object count);

  /// Web path: ui.admin.time.days
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 天'**
  String uiAdminTimeDays(Object count);

  /// Web path: ui.admin.weekday.0
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'星期日'**
  String get uiAdminWeekday0;

  /// Web path: ui.admin.weekday.1
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'星期一'**
  String get uiAdminWeekday1;

  /// Web path: ui.admin.weekday.2
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'星期二'**
  String get uiAdminWeekday2;

  /// Web path: ui.admin.weekday.3
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'星期三'**
  String get uiAdminWeekday3;

  /// Web path: ui.admin.weekday.4
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'星期四'**
  String get uiAdminWeekday4;

  /// Web path: ui.admin.weekday.5
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'星期五'**
  String get uiAdminWeekday5;

  /// Web path: ui.admin.weekday.6
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'星期六'**
  String get uiAdminWeekday6;

  /// Web path: ui.admin.status.todo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 件事要處理'**
  String uiAdminStatusTodo(Object count);

  /// Web path: ui.admin.status.todoViewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 件事要注意'**
  String uiAdminStatusTodoViewer(Object count);

  /// Web path: ui.admin.status.checking
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在檢查…'**
  String get uiAdminStatusChecking;

  /// Web path: ui.admin.status.unknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還不能確定都正常'**
  String get uiAdminStatusUnknown;

  /// Web path: ui.admin.status.fine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'都正常'**
  String get uiAdminStatusFine;

  /// Web path: ui.admin.status.checkingHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間、備份、寄信、金鑰和登入'**
  String get uiAdminStatusCheckingHint;

  /// Web path: ui.admin.status.fineHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間、備份、寄信、金鑰和登入都沒有問題。{time} 檢查。'**
  String uiAdminStatusFineHint(Object time);

  /// Web path: ui.admin.status.checked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{time} 檢查'**
  String uiAdminStatusChecked(Object time);

  /// Web path: ui.admin.status.again
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新檢查'**
  String get uiAdminStatusAgain;

  /// Web path: ui.admin.status.offline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上網路，有 {count} 項沒有讀到。'**
  String uiAdminStatusOffline(Object count);

  /// Web path: ui.admin.status.partly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 項沒有讀到，按「重新檢查」再試一次。資料都還在。'**
  String uiAdminStatusPartly(Object count);

  /// Web path: ui.admin.status.noBackupView
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動備份的狀態只有超級管理員看得到。'**
  String get uiAdminStatusNoBackupView;

  /// Web path: ui.admin.todo.backupFailed.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動備份失敗'**
  String get uiAdminTodoBackupFailedTitle;

  /// Web path: ui.admin.todo.backupFailed.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{time} 那次沒有做完。看看原因，再備份一次。'**
  String uiAdminTodoBackupFailedHint(Object time);

  /// Web path: ui.admin.todo.backupStale.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動備份停了'**
  String get uiAdminTodoBackupStaleTitle;

  /// Web path: ui.admin.todo.backupStale.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次成功是 {time}，之後都沒有新的備份。'**
  String uiAdminTodoBackupStaleHint(Object time);

  /// Web path: ui.admin.todo.backupNone.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有備份過'**
  String get uiAdminTodoBackupNoneTitle;

  /// Web path: ui.admin.todo.backupNone.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經設定好位置，但沒有任何一次成功的備份。'**
  String get uiAdminTodoBackupNoneHint;

  /// Web path: ui.admin.todo.backupUnset.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有備份'**
  String get uiAdminTodoBackupUnsetTitle;

  /// Web path: ui.admin.todo.backupUnset.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'主機壞掉時，所有人的帳都救不回來。先下載一份，或設定自動備份。'**
  String get uiAdminTodoBackupUnsetHint;

  /// Web path: ui.admin.todo.backupOld.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{days} 天沒有備份了'**
  String uiAdminTodoBackupOldTitle(Object days);

  /// Web path: ui.admin.todo.backupOld.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次是 {time}。沒有開自動備份，要自己記得做。'**
  String uiAdminTodoBackupOldHint(Object time);

  /// Web path: ui.admin.todo.keysBroken.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到加密用的金鑰'**
  String get uiAdminTodoKeysBrokenTitle;

  /// Web path: ui.admin.todo.keysBroken.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入、API 金鑰或照片可能會打不開，要檢查主機上的設定。'**
  String get uiAdminTodoKeysBrokenHint;

  /// Web path: ui.admin.todo.keysFailed.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」的金鑰輪替出錯'**
  String uiAdminTodoKeysFailedTitle(Object name);

  /// Web path: ui.admin.todo.keysFailed.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'舊的金鑰還能用，資料沒有事。看看原因再繼續。'**
  String get uiAdminTodoKeysFailedHint;

  /// Web path: ui.admin.todo.keysPaused.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」的金鑰換到一半'**
  String uiAdminTodoKeysPausedTitle(Object name);

  /// Web path: ui.admin.todo.keysPaused.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經暫停。舊的金鑰還能用，記得回來按「恢復」。'**
  String get uiAdminTodoKeysPausedHint;

  /// Web path: ui.admin.todo.keysRunning.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在換「{name}」的金鑰'**
  String uiAdminTodoKeysRunningTitle(Object name);

  /// Web path: ui.admin.todo.keysRunning.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會自己做完，不用處理。'**
  String get uiAdminTodoKeysRunningHint;

  /// Web path: ui.admin.todo.certBroken.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網站憑證壞了'**
  String get uiAdminTodoCertBrokenTitle;

  /// Web path: ui.admin.todo.certBroken.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案讀不懂，要重新貼上一份。'**
  String get uiAdminTodoCertBrokenHint;

  /// Web path: ui.admin.todo.certExpired.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網站憑證 {date} 已經過期'**
  String uiAdminTodoCertExpiredTitle(Object date);

  /// Web path: ui.admin.todo.certExpired.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網站可能打不開，要換一份新的。'**
  String get uiAdminTodoCertExpiredHint;

  /// Web path: ui.admin.todo.certSoon.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網站憑證 {date} 到期'**
  String uiAdminTodoCertSoonTitle(Object date);

  /// Web path: ui.admin.todo.certSoon.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到期以前換一份新的，網站才不會打不開。'**
  String get uiAdminTodoCertSoonHint;

  /// Web path: ui.admin.todo.clockAhead.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器時間快了 {gap}'**
  String uiAdminTodoClockAheadTitle(Object gap);

  /// Web path: ui.admin.todo.clockAhead.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和這台裝置比的。用「和標準時間比對」確認是哪一邊不準。'**
  String get uiAdminTodoClockAheadHint;

  /// Web path: ui.admin.todo.clockBehind.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器時間慢了 {gap}'**
  String uiAdminTodoClockBehindTitle(Object gap);

  /// Web path: ui.admin.todo.clockBehind.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和這台裝置比的。用「和標準時間比對」確認是哪一邊不準。'**
  String get uiAdminTodoClockBehindHint;

  /// Web path: ui.admin.todo.clockOffset.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器時間不準，差 {gap}'**
  String uiAdminTodoClockOffsetTitle(Object gap);

  /// Web path: ui.admin.todo.clockOffset.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次和標準時間比對的結果。要到主機上校時。'**
  String get uiAdminTodoClockOffsetHint;

  /// Web path: ui.admin.todo.mailNeeded.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 份報表寄不出去'**
  String uiAdminTodoMailNeededTitle(Object count);

  /// Web path: ui.admin.todo.mailNeeded.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒設定寄信服務。'**
  String get uiAdminTodoMailNeededHint;

  /// Web path: ui.admin.todo.mailUnset.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒設定寄信'**
  String get uiAdminTodoMailUnsetTitle;

  /// Web path: ui.admin.todo.mailUnset.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本邀請和報表都寄不出去。'**
  String get uiAdminTodoMailUnsetHint;

  /// Web path: ui.admin.todo.reportsFailed.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 份報表上次沒有寄成功'**
  String uiAdminTodoReportsFailedTitle(Object count);

  /// Web path: ui.admin.todo.reportsFailed.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看看原因，再寄一次。'**
  String get uiAdminTodoReportsFailedHint;

  /// Web path: ui.admin.todo.pushUnset.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'推播不能用'**
  String get uiAdminTodoPushUnsetTitle;

  /// Web path: ui.admin.todo.pushUnset.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這台伺服器的推播金鑰和資料庫登記的不同，或還沒有金鑰。'**
  String get uiAdminTodoPushUnsetHint;

  /// Web path: ui.admin.todo.stocksFailed.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股價更新失敗'**
  String get uiAdminTodoStocksFailedTitle;

  /// Web path: ui.admin.todo.stocksFailed.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{time} 那次沒有更新，持股還是之前的價格。'**
  String uiAdminTodoStocksFailedHint(Object time);

  /// Web path: ui.admin.todo.loginsFailed.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'過去一天有 {count} 次登入失敗'**
  String uiAdminTodoLoginsFailedTitle(Object count);

  /// Web path: ui.admin.todo.loginsFailed.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最多的來源是 {ip}，{most} 次。看看是不是你認識的人。'**
  String uiAdminTodoLoginsFailedHint(Object ip, Object most);

  /// Web path: ui.admin.value.unread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有讀到'**
  String get uiAdminValueUnread;

  /// Web path: ui.admin.value.set
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已設定'**
  String get uiAdminValueSet;

  /// Web path: ui.admin.value.unset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒設定'**
  String get uiAdminValueUnset;

  /// Web path: ui.admin.value.off
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關'**
  String get uiAdminValueOff;

  /// Web path: ui.admin.value.users
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 位，{admins} 位管理員'**
  String uiAdminValueUsers(Object count, Object admins);

  /// Web path: ui.admin.value.signupOpen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'誰都可以'**
  String get uiAdminValueSignupOpen;

  /// Web path: ui.admin.value.signupList
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名單上 {count} 個'**
  String uiAdminValueSignupList(Object count);

  /// Web path: ui.admin.value.signupClosed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有開放'**
  String get uiAdminValueSignupClosed;

  /// Web path: ui.admin.value.logins
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一天內 {count} 次失敗'**
  String uiAdminValueLogins(Object count);

  /// Web path: ui.admin.value.loginsNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一天內沒有失敗'**
  String get uiAdminValueLoginsNone;

  /// Web path: ui.admin.value.pushOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以用'**
  String get uiAdminValuePushOn;

  /// Web path: ui.admin.value.pushOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不能用'**
  String get uiAdminValuePushOff;

  /// Web path: ui.admin.value.reports
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 份，{on} 份啟用'**
  String uiAdminValueReports(Object count, Object on);

  /// Web path: ui.admin.value.reportsNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有排程'**
  String get uiAdminValueReportsNone;

  /// Web path: ui.admin.value.stocks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每 {minutes} 分鐘'**
  String uiAdminValueStocks(Object minutes);

  /// Web path: ui.admin.value.aiOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開放中'**
  String get uiAdminValueAiOn;

  /// Web path: ui.admin.value.aiOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有開放'**
  String get uiAdminValueAiOff;

  /// Web path: ui.admin.value.photosHere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這台主機'**
  String get uiAdminValuePhotosHere;

  /// Web path: ui.admin.value.photosCloud
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'雲端'**
  String get uiAdminValuePhotosCloud;

  /// Web path: ui.admin.value.photosLocked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有加密'**
  String get uiAdminValuePhotosLocked;

  /// Web path: ui.admin.value.photosOpen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有加密'**
  String get uiAdminValuePhotosOpen;

  /// Web path: ui.admin.value.backupNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有備份過'**
  String get uiAdminValueBackupNone;

  /// Web path: ui.admin.value.backupManualNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有手動備份過'**
  String get uiAdminValueBackupManualNone;

  /// Web path: ui.admin.value.audit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'保留 {days} 天'**
  String uiAdminValueAudit(Object days);

  /// Web path: ui.admin.value.auditForever
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一直保留'**
  String get uiAdminValueAuditForever;

  /// Web path: ui.admin.value.keysOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有啟用'**
  String get uiAdminValueKeysOff;

  /// Web path: ui.admin.value.keysBroken
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到'**
  String get uiAdminValueKeysBroken;

  /// Web path: ui.admin.value.keysRunning
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在換'**
  String get uiAdminValueKeysRunning;

  /// Web path: ui.admin.value.keysAuto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 種自動換'**
  String uiAdminValueKeysAuto(Object count);

  /// Web path: ui.admin.value.keysManual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有自動換'**
  String get uiAdminValueKeysManual;

  /// Web path: ui.admin.value.certs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date} 到期'**
  String uiAdminValueCerts(Object date);

  /// Web path: ui.admin.value.certsNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有放'**
  String get uiAdminValueCertsNone;

  /// Web path: ui.admin.value.certsBroken
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不懂'**
  String get uiAdminValueCertsBroken;

  /// Web path: ui.admin.value.timeFine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和這台裝置一致'**
  String get uiAdminValueTimeFine;

  /// Web path: ui.admin.value.timeGap
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'差 {gap}'**
  String uiAdminValueTimeGap(Object gap);

  /// Web path: ui.admin.records.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再看 {count} 筆'**
  String uiAdminRecordsMore(Object count);

  /// Web path: ui.admin.records.recordsShown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看到 {shown} 筆，共 {total} 筆'**
  String uiAdminRecordsRecordsShown(Object shown, Object total);

  /// Web path: ui.admin.records.clear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除條件'**
  String get uiAdminRecordsClear;

  /// Web path: ui.admin.records.filters
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'篩選'**
  String get uiAdminRecordsFilters;

  /// Web path: ui.admin.records.filtersOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'篩選（{count}）'**
  String uiAdminRecordsFiltersOn(Object count);

  /// Web path: ui.admin.records.see
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看結果'**
  String get uiAdminRecordsSee;

  /// Web path: ui.admin.records.found
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆'**
  String uiAdminRecordsFound(Object count);

  /// Web path: ui.admin.records.from
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從哪一天'**
  String get uiAdminRecordsFrom;

  /// Web path: ui.admin.records.to
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到哪一天'**
  String get uiAdminRecordsTo;

  /// Web path: ui.admin.records.anyResult
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部結果'**
  String get uiAdminRecordsAnyResult;

  /// Web path: ui.admin.records.export
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出 CSV'**
  String get uiAdminRecordsExport;

  /// Web path: ui.admin.records.pickShown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選取看得到的 {count} 筆'**
  String uiAdminRecordsPickShown(Object count);

  /// Web path: ui.admin.records.picked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已選 {count} 筆'**
  String uiAdminRecordsPicked(Object count);

  /// Web path: ui.admin.records.unpick
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'取消選取'**
  String get uiAdminRecordsUnpick;

  /// Web path: ui.admin.role.user
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一般使用者'**
  String get uiAdminRoleUser;

  /// Web path: ui.admin.role.readonly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一般管理員'**
  String get uiAdminRoleReadonly;

  /// Web path: ui.admin.role.super
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超級管理員'**
  String get uiAdminRoleSuper;

  /// Web path: ui.admin.roleHint.user
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只能用自己的帳和受邀的共用帳本，進不來管理後台。'**
  String get uiAdminRoleHintUser;

  /// Web path: ui.admin.roleHint.readonly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'後台僅供查閱，包含服務狀態與活動紀錄。'**
  String get uiAdminRoleHintReadonly;

  /// Web path: ui.admin.roleHint.super
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'什麼都能改，包含還原整個資料庫和刪除使用者。'**
  String get uiAdminRoleHintSuper;

  /// Web path: ui.admin.users.search
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找信箱或名稱'**
  String get uiAdminUsersSearch;

  /// Web path: ui.admin.users.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部'**
  String get uiAdminUsersAll;

  /// Web path: ui.admin.users.admins
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員'**
  String get uiAdminUsersAdmins;

  /// Web path: ui.admin.users.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 位'**
  String uiAdminUsersCount(Object count);

  /// Web path: ui.admin.users.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到符合的人'**
  String get uiAdminUsersNone;

  /// Web path: ui.admin.users.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get uiAdminUsersName;

  /// Web path: ui.admin.users.noName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有填名稱'**
  String get uiAdminUsersNoName;

  /// Web path: ui.admin.users.role
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'角色'**
  String get uiAdminUsersRole;

  /// Web path: ui.admin.users.google
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 帳號'**
  String get uiAdminUsersGoogle;

  /// Web path: ui.admin.users.apple
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Apple 帳號'**
  String get uiAdminUsersApple;

  /// Web path: ui.admin.users.linked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已連結'**
  String get uiAdminUsersLinked;

  /// Web path: ui.admin.users.notLinked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有連結'**
  String get uiAdminUsersNotLinked;

  /// Web path: ui.admin.users.joined
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加入日期'**
  String get uiAdminUsersJoined;

  /// Web path: ui.admin.users.self
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這是你自己的帳號'**
  String get uiAdminUsersSelf;

  /// Web path: ui.admin.users.onlySuper
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這是唯一的超級管理員，不能降級或刪除。先把另一個人改成超級管理員，才能改這一位。'**
  String get uiAdminUsersOnlySuper;

  /// Web path: ui.admin.users.changeRole
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改角色'**
  String get uiAdminUsersChangeRole;

  /// Web path: ui.admin.users.to.user
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改成一般使用者'**
  String get uiAdminUsersToUser;

  /// Web path: ui.admin.users.to.readonly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改成一般管理員'**
  String get uiAdminUsersToReadonly;

  /// Web path: ui.admin.users.to.super
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改成超級管理員'**
  String get uiAdminUsersToSuper;

  /// Web path: ui.admin.users.remove
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這個使用者'**
  String get uiAdminUsersRemove;

  /// Web path: ui.admin.users.removeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連同這個人的全部資料一起刪除，不能復原。'**
  String get uiAdminUsersRemoveHint;

  /// Web path: ui.admin.users.removeAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這個使用者？'**
  String get uiAdminUsersRemoveAsk;

  /// Web path: ui.admin.users.roleAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從{from}改成{to}，馬上生效。'**
  String uiAdminUsersRoleAsk(Object from, Object to);

  /// Web path: ui.admin.users.raise
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'提高權限前要先確認是你本人。'**
  String get uiAdminUsersRaise;

  /// Web path: ui.admin.users.selfRole
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這是你自己的帳號，改了以後可能不能自己改回來。'**
  String get uiAdminUsersSelfRole;

  /// Web path: ui.admin.users.removeData
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶、交易、投資、照片和設定全部刪除。'**
  String get uiAdminUsersRemoveData;

  /// Web path: ui.admin.users.removeAccess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個人會馬上登出，API 金鑰與 AI 工具的連線也會失效。'**
  String get uiAdminUsersRemoveAccess;

  /// Web path: ui.admin.users.removeShared
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'他加入的共用帳本不受影響。他自己擁有的共用帳本要先移交，不然不能刪除。'**
  String get uiAdminUsersRemoveShared;

  /// Web path: ui.admin.users.selfRemove
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這是你自己的帳號，刪除後你會馬上登出。'**
  String get uiAdminUsersSelfRemove;

  /// Web path: ui.admin.users.typeEmail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入這個人的信箱'**
  String get uiAdminUsersTypeEmail;

  /// Web path: ui.admin.users.backupFirst
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'想留一份的話，先下載整站備份。'**
  String get uiAdminUsersBackupFirst;

  /// Web path: ui.admin.users.changed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已更新 {email} 的角色'**
  String uiAdminUsersChanged(Object email);

  /// Web path: ui.admin.users.removed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除 {email}'**
  String uiAdminUsersRemoved(Object email);

  /// Web path: ui.admin.signup.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'誰可以註冊'**
  String get uiAdminSignupTitle;

  /// Web path: ui.admin.signup.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經有帳號的人不受影響。'**
  String get uiAdminSignupHint;

  /// Web path: ui.admin.signup.now
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在'**
  String get uiAdminSignupNow;

  /// Web path: ui.admin.signup.nowOpen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'任何有 Google 帳號的人都能註冊。'**
  String get uiAdminSignupNowOpen;

  /// Web path: ui.admin.signup.nowList
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只有名單上的 {count} 個信箱或網域能註冊。'**
  String uiAdminSignupNowList(Object count);

  /// Web path: ui.admin.signup.nowClosed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有開放，誰都不能註冊。'**
  String get uiAdminSignupNowClosed;

  /// Web path: ui.admin.signup.open
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開放註冊'**
  String get uiAdminSignupOpen;

  /// Web path: ui.admin.signup.openHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有填名單時以名單為準，這個開關不會用到。'**
  String get uiAdminSignupOpenHint;

  /// Web path: ui.admin.signup.emails
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以註冊的信箱'**
  String get uiAdminSignupEmails;

  /// Web path: ui.admin.signup.emailsHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一行一個。整個網域寫 *@example.com。留空就是不限定名單。'**
  String get uiAdminSignupEmailsHint;

  /// Web path: ui.admin.signup.noList
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有名單'**
  String get uiAdminSignupNoList;

  /// Web path: ui.admin.signup.wrongEmails
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看不懂 {items}，改成 name@example.com 或 *@example.com。'**
  String uiAdminSignupWrongEmails(Object items);

  /// Web path: ui.admin.signup.ipTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員從哪裡進來'**
  String get uiAdminSignupIpTitle;

  /// Web path: ui.admin.signup.ipHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填了以後，只有這些網路位址打得開管理後台、下載和還原整站備份。'**
  String get uiAdminSignupIpHint;

  /// Web path: ui.admin.signup.ips
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'允許的網路位址'**
  String get uiAdminSignupIps;

  /// Web path: ui.admin.signup.ipsHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一行一個完整的位址，不支援網段。留空就是哪裡都可以。'**
  String get uiAdminSignupIpsHint;

  /// Web path: ui.admin.signup.noIps
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有限制'**
  String get uiAdminSignupNoIps;

  /// Web path: ui.admin.signup.yourIp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你上次以管理員登入的位址是 {ip}（{time}）。'**
  String uiAdminSignupYourIp(Object ip, Object time);

  /// Web path: ui.admin.signup.wrongIps
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看不懂 {items}，要寫完整的位址，例如 203.0.113.5。'**
  String uiAdminSignupWrongIps(Object items);

  /// Web path: ui.admin.signup.lockTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好後，你可能進不來'**
  String get uiAdminSignupLockTitle;

  /// Web path: ui.admin.signup.lockHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只有下面這些位址打得開管理後台。'**
  String get uiAdminSignupLockHint;

  /// Web path: ui.admin.signup.lockAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'所有管理員都受限制，其他人記帳不受影響。'**
  String get uiAdminSignupLockAll;

  /// Web path: ui.admin.signup.lockYou
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名單裡沒有你上次登入的 {ip}。'**
  String uiAdminSignupLockYou(Object ip);

  /// Web path: ui.admin.signup.lockUnknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查不到你現在的位址，不能確定你在不在名單裡。'**
  String get uiAdminSignupLockUnknown;

  /// Web path: ui.admin.signup.lockFix
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'進不來的話，要直接改資料庫才能解除。'**
  String get uiAdminSignupLockFix;

  /// Web path: ui.admin.signup.lockGo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還是要存'**
  String get uiAdminSignupLockGo;

  /// Web path: ui.admin.logins.everyone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'所有人'**
  String get uiAdminLoginsEveryone;

  /// Web path: ui.admin.logins.mine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我自己'**
  String get uiAdminLoginsMine;

  /// Web path: ui.admin.logins.time
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間'**
  String get uiAdminLoginsTime;

  /// Web path: ui.admin.logins.person
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'誰'**
  String get uiAdminLoginsPerson;

  /// Web path: ui.admin.logins.how
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'方式'**
  String get uiAdminLoginsHow;

  /// Web path: ui.admin.logins.ip
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網路位址'**
  String get uiAdminLoginsIp;

  /// Web path: ui.admin.logins.place
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'國家'**
  String get uiAdminLoginsPlace;

  /// Web path: ui.admin.logins.device
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'裝置'**
  String get uiAdminLoginsDevice;

  /// Web path: ui.admin.logins.agent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'瀏覽器資訊'**
  String get uiAdminLoginsAgent;

  /// Web path: ui.admin.logins.result
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結果'**
  String get uiAdminLoginsResult;

  /// Web path: ui.admin.logins.ok
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成功'**
  String get uiAdminLoginsOk;

  /// Web path: ui.admin.logins.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'失敗'**
  String get uiAdminLoginsFailed;

  /// Web path: ui.admin.logins.onlyFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只看失敗'**
  String get uiAdminLoginsOnlyFailed;

  /// Web path: ui.admin.logins.nobody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有對應的帳號'**
  String get uiAdminLoginsNobody;

  /// Web path: ui.admin.logins.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有符合的登入紀錄'**
  String get uiAdminLoginsNone;

  /// Web path: ui.admin.logins.limit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只列出最近 {count} 筆。'**
  String uiAdminLoginsLimit(Object count);

  /// Web path: ui.admin.logins.method.password
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'密碼（已停用）'**
  String get uiAdminLoginsMethodPassword;

  /// Web path: ui.admin.logins.method.apple
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Apple'**
  String get uiAdminLoginsMethodApple;

  /// Web path: ui.admin.logins.method.recovery
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原碼'**
  String get uiAdminLoginsMethodRecovery;

  /// Web path: ui.admin.logins.method.other
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他'**
  String get uiAdminLoginsMethodOther;

  /// Web path: ui.admin.logins.reason.account_disabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號已停用'**
  String get uiAdminLoginsReasonAccountDisabled;

  /// Web path: ui.admin.logins.reason.credential_not_found
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有登記過這把 Passkey'**
  String get uiAdminLoginsReasonCredentialNotFound;

  /// Web path: ui.admin.logins.reason.verification_failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Passkey 沒有通過'**
  String get uiAdminLoginsReasonVerificationFailed;

  /// Web path: ui.admin.logins.reason.turnstile_failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有通過真人驗證'**
  String get uiAdminLoginsReasonTurnstileFailed;

  /// Web path: ui.admin.logins.reason.email_unverified
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信箱沒有驗證過'**
  String get uiAdminLoginsReasonEmailUnverified;

  /// Web path: ui.admin.logins.reason.google_account_mismatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信箱綁定的是另一個 Google 帳號'**
  String get uiAdminLoginsReasonGoogleAccountMismatch;

  /// Web path: ui.admin.logins.reason.account_mismatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認身分時用的 Apple 帳號不同'**
  String get uiAdminLoginsReasonAccountMismatch;

  /// Web path: ui.admin.logins.reason.apple_duplicate_link
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個 Apple 帳號已有另一筆綁定'**
  String get uiAdminLoginsReasonAppleDuplicateLink;

  /// Web path: ui.admin.logins.reason.apple_email_unverified
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Apple 未提供已驗證的信箱'**
  String get uiAdminLoginsReasonAppleEmailUnverified;

  /// Web path: ui.admin.logins.reason.apple_explicit_link_required
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個信箱已有帳號，請先在帳號設定綁定 Apple'**
  String get uiAdminLoginsReasonAppleExplicitLinkRequired;

  /// Web path: ui.admin.logins.reason.other_account
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認身分時選了別的 Google 帳號'**
  String get uiAdminLoginsReasonOtherAccount;

  /// Web path: ui.admin.logins.reason.integrity
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'App 沒有通過檢查'**
  String get uiAdminLoginsReasonIntegrity;

  /// Web path: ui.admin.logins.reason.binding_mismatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不是同一個瀏覽器送回來的'**
  String get uiAdminLoginsReasonBindingMismatch;

  /// Web path: ui.admin.logins.reason.invalid_redirect_uri
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Google 登入的網址沒有設定'**
  String get uiAdminLoginsReasonInvalidRedirectUri;

  /// Web path: ui.admin.logins.reason.email_already_registered
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信箱已經註冊過'**
  String get uiAdminLoginsReasonEmailAlreadyRegistered;

  /// Web path: ui.admin.logins.reason.invalid_identity_token
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Apple 沒有通過驗證'**
  String get uiAdminLoginsReasonInvalidIdentityToken;

  /// Web path: ui.admin.logins.reason.unknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有記下原因'**
  String get uiAdminLoginsReasonUnknown;

  /// Web path: ui.admin.logins.deleteOne
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這筆紀錄'**
  String get uiAdminLoginsDeleteOne;

  /// Web path: ui.admin.logins.deleteAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除 {count} 筆登入紀錄？'**
  String uiAdminLoginsDeleteAsk(Object count);

  /// Web path: ui.admin.logins.deleteGo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除 {count} 筆'**
  String uiAdminLoginsDeleteGo(Object count);

  /// Web path: ui.admin.logins.deleteTrace
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'操作紀錄會留下是誰刪的、刪了幾筆。'**
  String get uiAdminLoginsDeleteTrace;

  /// Web path: ui.admin.logins.deleteKeep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只刪紀錄，不會把人登出。'**
  String get uiAdminLoginsDeleteKeep;

  /// Web path: ui.admin.logins.deleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除 {count} 筆登入紀錄'**
  String uiAdminLoginsDeleted(Object count);

  /// Web path: ui.admin.email.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用什麼寄信'**
  String get uiAdminEmailTitle;

  /// Web path: ui.admin.email.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先用主要的，寄不出去才換備援。'**
  String get uiAdminEmailHint;

  /// Web path: ui.admin.email.unset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒設定寄信服務。報表、帳本邀請和測試信都寄不出去。'**
  String get uiAdminEmailUnset;

  /// Web path: ui.admin.email.primary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'主要'**
  String get uiAdminEmailPrimary;

  /// Web path: ui.admin.email.fallback
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備援'**
  String get uiAdminEmailFallback;

  /// Web path: ui.admin.email.noFallback
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'主要的壞掉時就寄不出去'**
  String get uiAdminEmailNoFallback;

  /// Web path: ui.admin.email.test
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄一封測試信給我'**
  String get uiAdminEmailTest;

  /// Web path: ui.admin.email.testHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄到你自己的信箱。'**
  String get uiAdminEmailTestHint;

  /// Web path: ui.admin.email.sending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在寄，最多可能要幾分鐘。'**
  String get uiAdminEmailSending;

  /// Web path: ui.admin.email.sent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經寄到 {to}，用的是 {provider}。沒看到的話，找一下垃圾信。'**
  String uiAdminEmailSent(Object to, Object provider);

  /// Web path: ui.admin.email.howTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在主機的環境變數選好主要與備援（填 smtp 或 resend），再填那一種服務的帳號，然後重新啟動伺服器。'**
  String get uiAdminEmailHowTo;

  /// Web path: ui.admin.push.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'瀏覽器推播'**
  String get uiAdminPushTitle;

  /// Web path: ui.admin.push.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每個人要收哪些通知，在自己的「通知」設定裡選。'**
  String get uiAdminPushHint;

  /// Web path: ui.admin.push.broken
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'推播不能用。這台伺服器的金鑰和資料庫登記的不同，或還沒有金鑰。'**
  String get uiAdminPushBroken;

  /// Web path: ui.admin.push.key
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'推播金鑰'**
  String get uiAdminPushKey;

  /// Web path: ui.admin.push.noKey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不能用'**
  String get uiAdminPushNoKey;

  /// Web path: ui.admin.push.keyNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換掉金鑰，所有人都要重新打開通知。'**
  String get uiAdminPushKeyNote;

  /// Web path: ui.admin.push.howTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'通常第一次啟動時會自動產生。同時執行好幾台伺服器時，每一台都要填相同的兩把金鑰。'**
  String get uiAdminPushHowTo;

  /// Web path: ui.admin.reports.list
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄送排程'**
  String get uiAdminReportsList;

  /// Web path: ui.admin.reports.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增報表寄送'**
  String get uiAdminReportsAdd;

  /// Web path: ui.admin.reports.addHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從下一次到的時間開始寄。'**
  String get uiAdminReportsAddHint;

  /// Web path: ui.admin.reports.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有寄送排程'**
  String get uiAdminReportsNone;

  /// Web path: ui.admin.reports.noneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增之後，會定期把收支報表寄到那個人的信箱。'**
  String get uiAdminReportsNoneHint;

  /// Web path: ui.admin.reports.noMail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒設定寄信服務，到時間也寄不出去。'**
  String get uiAdminReportsNoMail;

  /// Web path: ui.admin.reports.to
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄給誰'**
  String get uiAdminReportsTo;

  /// Web path: ui.admin.reports.state
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'狀態'**
  String get uiAdminReportsState;

  /// Web path: ui.admin.reports.on
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用中'**
  String get uiAdminReportsOn;

  /// Web path: ui.admin.reports.paused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已暫停'**
  String get uiAdminReportsPaused;

  /// Web path: ui.admin.reports.oldChannel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要改用 Email'**
  String get uiAdminReportsOldChannel;

  /// Web path: ui.admin.reports.lastAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次寄送'**
  String get uiAdminReportsLastAt;

  /// Web path: ui.admin.reports.lastResult
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次結果'**
  String get uiAdminReportsLastResult;

  /// Web path: ui.admin.reports.lastFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次沒有寄成功'**
  String get uiAdminReportsLastFailed;

  /// Web path: ui.admin.reports.neverSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒寄過'**
  String get uiAdminReportsNeverSent;

  /// Web path: ui.admin.reports.gone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經刪除的使用者'**
  String get uiAdminReportsGone;

  /// Web path: ui.admin.reports.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每天 {time}'**
  String uiAdminReportsDaily(Object time);

  /// Web path: ui.admin.reports.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每{day} {time}'**
  String uiAdminReportsWeekly(Object day, Object time);

  /// Web path: ui.admin.reports.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月 {day} 日 {time}'**
  String uiAdminReportsMonthly(Object day, Object time);

  /// Web path: ui.admin.reports.monthEnd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月最後一天 {time}'**
  String uiAdminReportsMonthEnd(Object time);

  /// Web path: ui.admin.reports.often
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多久一次'**
  String get uiAdminReportsOften;

  /// Web path: ui.admin.reports.freq.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每天'**
  String get uiAdminReportsFreqDaily;

  /// Web path: ui.admin.reports.freq.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每週'**
  String get uiAdminReportsFreqWeekly;

  /// Web path: ui.admin.reports.freq.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月'**
  String get uiAdminReportsFreqMonthly;

  /// Web path: ui.admin.reports.weekday
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'星期幾'**
  String get uiAdminReportsWeekday;

  /// Web path: ui.admin.reports.day
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'哪一天'**
  String get uiAdminReportsDay;

  /// Web path: ui.admin.reports.dayOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{day} 日'**
  String uiAdminReportsDayOf(Object day);

  /// Web path: ui.admin.reports.lastDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後一天'**
  String get uiAdminReportsLastDay;

  /// Web path: ui.admin.reports.time
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幾點'**
  String get uiAdminReportsTime;

  /// Web path: ui.admin.reports.preview
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{when} 寄出。'**
  String uiAdminReportsPreview(Object when);

  /// Web path: ui.admin.reports.twin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經有一份一模一樣的（{when}），不用再新增。'**
  String uiAdminReportsTwin(Object when);

  /// Web path: ui.admin.reports.zoneNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間是收件人自己設定的時區。'**
  String get uiAdminReportsZoneNote;

  /// Web path: ui.admin.reports.monthlyNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'月報一個月只會寄一次，按「馬上寄」也算。時間是收件人自己設定的時區。'**
  String get uiAdminReportsMonthlyNote;

  /// Web path: ui.admin.reports.added
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已新增報表寄送'**
  String get uiAdminReportsAdded;

  /// Web path: ui.admin.reports.nowPaused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已暫停寄送'**
  String get uiAdminReportsNowPaused;

  /// Web path: ui.admin.reports.nowOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已恢復寄送'**
  String get uiAdminReportsNowOn;

  /// Web path: ui.admin.reports.nowEmail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已改用 Email，按「恢復」就會開始寄'**
  String get uiAdminReportsNowEmail;

  /// Web path: ui.admin.reports.useEmail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改用 Email'**
  String get uiAdminReportsUseEmail;

  /// Web path: ui.admin.reports.sendNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'馬上寄'**
  String get uiAdminReportsSendNow;

  /// Web path: ui.admin.reports.deleteAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這份報表寄送？'**
  String get uiAdminReportsDeleteAsk;

  /// Web path: ui.admin.reports.deleteStop
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後不會再寄給這個人。'**
  String get uiAdminReportsDeleteStop;

  /// Web path: ui.admin.reports.deleteKeep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳目和已經寄出的信不受影響。'**
  String get uiAdminReportsDeleteKeep;

  /// Web path: ui.admin.reports.deleteGo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除'**
  String get uiAdminReportsDeleteGo;

  /// Web path: ui.admin.reports.deleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除報表寄送'**
  String get uiAdminReportsDeleted;

  /// Web path: ui.admin.reports.result.sent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已寄給 {email}：{detail}'**
  String uiAdminReportsResultSent(Object email, Object detail);

  /// Web path: ui.admin.reports.result.partly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只寄成功一部分：{detail}'**
  String uiAdminReportsResultPartly(Object detail);

  /// Web path: ui.admin.reports.result.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有寄成功：{detail}'**
  String uiAdminReportsResultFailed(Object detail);

  /// Web path: ui.admin.reports.result.sending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一份正在寄，等一下再看結果。'**
  String get uiAdminReportsResultSending;

  /// Web path: ui.admin.reports.result.missing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這份排程已經不在了。'**
  String get uiAdminReportsResultMissing;

  /// Web path: ui.admin.reports.result.disabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這份排程已經暫停。'**
  String get uiAdminReportsResultDisabled;

  /// Web path: ui.admin.reports.result.skipped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這次沒有寄：{detail}'**
  String uiAdminReportsResultSkipped(Object detail);

  /// Web path: ui.admin.stocks.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動更新'**
  String get uiAdminStocksTitle;

  /// Web path: ui.admin.stocks.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'台股開盤時（台北時間週一到週五 9 點到 14 點）更新所有人的持股現價。'**
  String get uiAdminStocksHint;

  /// Web path: ui.admin.stocks.on
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動更新股價'**
  String get uiAdminStocksOn;

  /// Web path: ui.admin.stocks.onHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關掉後，現價只會在有人手動更新時改變。'**
  String get uiAdminStocksOnHint;

  /// Web path: ui.admin.stocks.every
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多久更新一次'**
  String get uiAdminStocksEvery;

  /// Web path: ui.admin.stocks.everyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'1 到 1440 分鐘。'**
  String get uiAdminStocksEveryHint;

  /// Web path: ui.admin.stocks.minutes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分鐘'**
  String get uiAdminStocksMinutes;

  /// Web path: ui.admin.stocks.wrong
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填 1 到 1440 的整數。'**
  String get uiAdminStocksWrong;

  /// Web path: ui.admin.stocks.last
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次更新'**
  String get uiAdminStocksLast;

  /// Web path: ui.admin.stocks.nowHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不管現在有沒有開盤，馬上更新所有人的持股。'**
  String get uiAdminStocksNowHint;

  /// Web path: ui.admin.stocks.lastAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間'**
  String get uiAdminStocksLastAt;

  /// Web path: ui.admin.stocks.lastResult
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結果'**
  String get uiAdminStocksLastResult;

  /// Web path: ui.admin.stocks.never
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒更新過'**
  String get uiAdminStocksNever;

  /// Web path: ui.admin.stocks.now
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在更新'**
  String get uiAdminStocksNow;

  /// Web path: ui.admin.stocks.working
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在更新，可以先離開這一頁。'**
  String get uiAdminStocksWorking;

  /// Web path: ui.admin.stocks.running
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經有一次更新在進行，等它做完。'**
  String get uiAdminStocksRunning;

  /// Web path: ui.admin.stocks.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有更新成功，持股還是之前的價格。'**
  String get uiAdminStocksFailed;

  /// Web path: ui.admin.stocks.nothing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有人有持股，不用更新。'**
  String get uiAdminStocksNothing;

  /// Web path: ui.admin.stocks.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新了 {updated} 檔，共 {rows} 筆持股。'**
  String uiAdminStocksDone(Object updated, Object rows);

  /// Web path: ui.admin.stocks.partly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{total} 檔裡更新了 {updated} 檔，{failed} 檔沒有抓到，維持之前的價格。'**
  String uiAdminStocksPartly(Object total, Object updated, Object failed);

  /// Web path: ui.admin.ai.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'辨識服務'**
  String get uiAdminAiTitle;

  /// Web path: ui.admin.ai.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用和 OpenAI 相容的服務。只會送出篩選過、遮掉卡號的通知文字。'**
  String get uiAdminAiHint;

  /// Web path: ui.admin.ai.open
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開放 iPhone 使用'**
  String get uiAdminAiOpen;

  /// Web path: ui.admin.ai.openHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每個人還要自己同意才會開始用。'**
  String get uiAdminAiOpenHint;

  /// Web path: ui.admin.ai.endpoint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'服務網址'**
  String get uiAdminAiEndpoint;

  /// Web path: ui.admin.ai.endpointHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要用 https 開頭的公開網址。換網址時，金鑰要重新輸入。'**
  String get uiAdminAiEndpointHint;

  /// Web path: ui.admin.ai.model
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'模型名稱'**
  String get uiAdminAiModel;

  /// Web path: ui.admin.ai.key
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 金鑰'**
  String get uiAdminAiKey;

  /// Web path: ui.admin.ai.keySet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已設定，不會顯示內容。留空就繼續用現在的。'**
  String get uiAdminAiKeySet;

  /// Web path: ui.admin.ai.keyUnset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒設定。'**
  String get uiAdminAiKeyUnset;

  /// Web path: ui.admin.ai.removeKey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除現在的金鑰'**
  String get uiAdminAiRemoveKey;

  /// Web path: ui.admin.ai.removeKeyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好後就不能辨識，也會停止開放。'**
  String get uiAdminAiRemoveKeyHint;

  /// Web path: ui.admin.ai.cannotStore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這台伺服器還不能保存金鑰，要先在主機上設定。'**
  String get uiAdminAiCannotStore;

  /// Web path: ui.admin.ai.conflict
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛剛有人先改過了，還沒有存。看看下面現在的內容；要用你的內容蓋過去，就再存一次。'**
  String get uiAdminAiConflict;

  /// Web path: ui.admin.ai.theirs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在存的內容'**
  String get uiAdminAiTheirs;

  /// Web path: ui.admin.ai.test
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'測試連線'**
  String get uiAdminAiTest;

  /// Web path: ui.admin.ai.testHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'測試會送出一則假的消費通知，用的是已經存好的設定。'**
  String get uiAdminAiTestHint;

  /// Web path: ui.admin.ai.tested
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連線成功，範例通知辨識正確。'**
  String get uiAdminAiTested;

  /// Web path: ui.admin.ai.howTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在主機的環境變數設定一組加密用的金鑰，重新啟動後就能在這裡保存 API 金鑰。'**
  String get uiAdminAiHowTo;

  /// Web path: ui.admin.photos.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新照片放哪裡'**
  String get uiAdminPhotosTitle;

  /// Web path: ui.admin.photos.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只影響之後上傳的照片，已經有的留在原本的地方。'**
  String get uiAdminPhotosHint;

  /// Web path: ui.admin.photos.place
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存放位置'**
  String get uiAdminPhotosPlace;

  /// Web path: ui.admin.photos.placeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'套用到所有人。'**
  String get uiAdminPhotosPlaceHint;

  /// Web path: ui.admin.photos.default
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預設（這台主機）'**
  String get uiAdminPhotosDefault;

  /// Web path: ui.admin.photos.here
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這台主機'**
  String get uiAdminPhotosHere;

  /// Web path: ui.admin.photos.cloud
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'S3 雲端'**
  String get uiAdminPhotosCloud;

  /// Web path: ui.admin.photos.noCloud
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒設定 S3 的位置，照片會先存在這台主機。'**
  String get uiAdminPhotosNoCloud;

  /// Web path: ui.admin.photos.max
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一張最大'**
  String get uiAdminPhotosMax;

  /// Web path: ui.admin.photos.maxHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'留空是 10 MiB。'**
  String get uiAdminPhotosMaxHint;

  /// Web path: ui.admin.photos.defaultMax
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'10 MiB（預設）'**
  String get uiAdminPhotosDefaultMax;

  /// Web path: ui.admin.photos.wrongMax
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填大於 0 的數字。'**
  String get uiAdminPhotosWrongMax;

  /// Web path: ui.admin.photos.lock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片加密'**
  String get uiAdminPhotosLock;

  /// Web path: ui.admin.photos.lockHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加密之後，就算檔案被拿走也打不開。'**
  String get uiAdminPhotosLockHint;

  /// Web path: ui.admin.photos.lockKey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片金鑰'**
  String get uiAdminPhotosLockKey;

  /// Web path: ui.admin.photos.lockNew
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新上傳的照片會自動加密。'**
  String get uiAdminPhotosLockNew;

  /// Web path: ui.admin.photos.lockNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片沒有加密。'**
  String get uiAdminPhotosLockNone;

  /// Web path: ui.admin.photos.encrypt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加密以前的照片'**
  String get uiAdminPhotosEncrypt;

  /// Web path: ui.admin.photos.encryptHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把還沒加密的照片都加密，已經加密的會跳過。'**
  String get uiAdminPhotosEncryptHint;

  /// Web path: ui.admin.photos.working
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在處理，可能要幾分鐘。離開這一頁也會繼續做完。'**
  String get uiAdminPhotosWorking;

  /// Web path: ui.admin.photos.encryptAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加密以前的照片？'**
  String get uiAdminPhotosEncryptAsk;

  /// Web path: ui.admin.photos.encryptWhat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'主機和雲端上還沒加密的照片都會加密。'**
  String get uiAdminPhotosEncryptWhat;

  /// Web path: ui.admin.photos.overwrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'直接蓋掉原本的檔案，不能再變回沒有加密。'**
  String get uiAdminPhotosOverwrite;

  /// Web path: ui.admin.photos.keepKey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片金鑰要另外收好。弄丟的話，所有照片都打不開。'**
  String get uiAdminPhotosKeepKey;

  /// Web path: ui.admin.photos.leave
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'處理期間不能備份或還原資料庫。'**
  String get uiAdminPhotosLeave;

  /// Web path: ui.admin.photos.encryptDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看了 {scanned} 張，加密了 {encrypted} 張，{already} 張本來就有加密。'**
  String uiAdminPhotosEncryptDone(
    Object scanned,
    Object encrypted,
    Object already,
  );

  /// Web path: ui.admin.photos.encryptPartly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看了 {scanned} 張，加密了 {encrypted} 張，{already} 張本來就有加密，{failed} 張沒有成功。沒成功的還是原本的樣子。'**
  String uiAdminPhotosEncryptPartly(
    Object scanned,
    Object encrypted,
    Object already,
    Object failed,
  );

  /// Web path: ui.admin.photos.howTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用下面的指令產生一組金鑰，填進主機的環境變數，再重新啟動。金鑰要另外備份，弄丟就打不開照片。'**
  String get uiAdminPhotosHowTo;

  /// Web path: ui.admin.photos.compressTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'壓縮雲端上的照片'**
  String get uiAdminPhotosCompressTitle;

  /// Web path: ui.admin.photos.compressHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把以前的大照片縮小，節省雲端空間。縮小後不能變回原本的清晰度。'**
  String get uiAdminPhotosCompressHint;

  /// Web path: ui.admin.photos.compress
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'壓縮照片'**
  String get uiAdminPhotosCompress;

  /// Web path: ui.admin.photos.compressAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'壓縮雲端上的照片？'**
  String get uiAdminPhotosCompressAsk;

  /// Web path: ui.admin.photos.compressWhat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最長的一邊縮到 1,600 點，再重新存成 JPEG。'**
  String get uiAdminPhotosCompressWhat;

  /// Web path: ui.admin.photos.compressLoss
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'直接蓋掉原本的檔案，不能復原。'**
  String get uiAdminPhotosCompressLoss;

  /// Web path: ui.admin.photos.compressAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'所有人放在雲端、還沒壓縮過的照片都會處理。'**
  String get uiAdminPhotosCompressAll;

  /// Web path: ui.admin.photos.compressDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看了 {scanned} 張，壓縮了 {done} 張，略過 {skipped} 張，省下 {size}。'**
  String uiAdminPhotosCompressDone(
    Object scanned,
    Object done,
    Object skipped,
    Object size,
  );

  /// Web path: ui.admin.photos.compressPartly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看了 {scanned} 張，壓縮了 {done} 張，略過 {skipped} 張，{failed} 張沒有成功，省下 {size}。'**
  String uiAdminPhotosCompressPartly(
    Object scanned,
    Object done,
    Object skipped,
    Object failed,
    Object size,
  );

  /// Web path: ui.admin.backup.auto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動備份'**
  String get uiAdminBackupAuto;

  /// Web path: ui.admin.backup.autoHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用 Restic 定時把資料庫和照片加密，存到 MEGA S4。'**
  String get uiAdminBackupAutoHint;

  /// Web path: ui.admin.backup.autoHidden
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動備份的狀態只有超級管理員看得到。'**
  String get uiAdminBackupAutoHidden;

  /// Web path: ui.admin.backup.autoOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已設定，但沒有打開'**
  String get uiAdminBackupAutoOff;

  /// Web path: ui.admin.backup.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{time} 那次備份失敗。'**
  String uiAdminBackupFailed(Object time);

  /// Web path: ui.admin.backup.state
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在'**
  String get uiAdminBackupState;

  /// Web path: ui.admin.backup.every
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每 {hours} 小時一次'**
  String uiAdminBackupEvery(Object hours);

  /// Web path: ui.admin.backup.keep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'保留'**
  String get uiAdminBackupKeep;

  /// Web path: ui.admin.backup.keepValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{days} 天，至少 {count} 份'**
  String uiAdminBackupKeepValue(Object days, Object count);

  /// Web path: ui.admin.backup.secrets
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份裡的密鑰'**
  String get uiAdminBackupSecrets;

  /// Web path: ui.admin.backup.sealed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後的備份會上鎖，要用離線保存的私鑰才打得開'**
  String get uiAdminBackupSealed;

  /// Web path: ui.admin.backup.unsealed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不會另外上鎖，知道備份密語就看得到'**
  String get uiAdminBackupUnsealed;

  /// Web path: ui.admin.backup.manual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自己下載或上傳'**
  String get uiAdminBackupManual;

  /// Web path: ui.admin.backup.manualHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把整個資料庫加密成一個檔案，自己收好，或上傳到 MEGA S4。'**
  String get uiAdminBackupManualHint;

  /// Web path: ui.admin.backup.lastManual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近一次'**
  String get uiAdminBackupLastManual;

  /// Web path: ui.admin.backup.neverManual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有紀錄'**
  String get uiAdminBackupNeverManual;

  /// Web path: ui.admin.backup.byMega
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳到 MEGA S4'**
  String get uiAdminBackupByMega;

  /// Web path: ui.admin.backup.byDownload
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載'**
  String get uiAdminBackupByDownload;

  /// Web path: ui.admin.audit.who
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'誰'**
  String get uiAdminAuditWho;

  /// Web path: ui.admin.audit.kind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'哪一類'**
  String get uiAdminAuditKind;

  /// Web path: ui.admin.audit.anyKind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部動作'**
  String get uiAdminAuditAnyKind;

  /// Web path: ui.admin.audit.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有符合的操作紀錄'**
  String get uiAdminAuditNone;

  /// Web path: ui.admin.audit.gone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經刪除的使用者'**
  String get uiAdminAuditGone;

  /// Web path: ui.admin.audit.system
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'系統'**
  String get uiAdminAuditSystem;

  /// Web path: ui.admin.audit.pages
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換頁'**
  String get uiAdminAuditPages;

  /// Web path: ui.admin.audit.newer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比較新的'**
  String get uiAdminAuditNewer;

  /// Web path: ui.admin.audit.older
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比較舊的'**
  String get uiAdminAuditOlder;

  /// Web path: ui.admin.audit.page
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {page} 頁，共 {pages} 頁'**
  String uiAdminAuditPage(Object page, Object pages);

  /// Web path: ui.admin.audit.exportAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出全部 {count} 筆'**
  String uiAdminAuditExportAll(Object count);

  /// Web path: ui.admin.audit.exportSome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出符合的 {count} 筆'**
  String uiAdminAuditExportSome(Object count);

  /// Web path: ui.admin.audit.exported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已下載操作紀錄'**
  String get uiAdminAuditExported;

  /// Web path: ui.admin.audit.groups.people
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳號與權限'**
  String get uiAdminAuditGroupsPeople;

  /// Web path: ui.admin.audit.groups.settings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定'**
  String get uiAdminAuditGroupsSettings;

  /// Web path: ui.admin.audit.groups.backup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份與還原'**
  String get uiAdminAuditGroupsBackup;

  /// Web path: ui.admin.audit.groups.security
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金鑰與憑證'**
  String get uiAdminAuditGroupsSecurity;

  /// Web path: ui.admin.audit.groups.purge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除紀錄'**
  String get uiAdminAuditGroupsPurge;

  /// Web path: ui.admin.audit.keep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'保留多久'**
  String get uiAdminAuditKeep;

  /// Web path: ui.admin.audit.keepHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超過時間的紀錄每天會自動清掉。'**
  String get uiAdminAuditKeepHint;

  /// Web path: ui.admin.audit.keepFor
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'保留時間'**
  String get uiAdminAuditKeepFor;

  /// Web path: ui.admin.audit.days
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{days} 天'**
  String uiAdminAuditDays(Object days);

  /// Web path: ui.admin.audit.forever
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一直保留'**
  String get uiAdminAuditForever;

  /// Web path: ui.admin.audit.purge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除過期的紀錄'**
  String get uiAdminAuditPurge;

  /// Web path: ui.admin.audit.purgeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不等每天的自動清理，現在就刪掉超過 {days} 天的。'**
  String uiAdminAuditPurgeHint(Object days);

  /// Web path: ui.admin.audit.purgeForever
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定成一直保留，沒有過期的紀錄可以清除。'**
  String get uiAdminAuditPurgeForever;

  /// Web path: ui.admin.audit.purgeUnsaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先把保留時間存好，才能清除。'**
  String get uiAdminAuditPurgeUnsaved;

  /// Web path: ui.admin.audit.purgeAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除過期的操作紀錄？'**
  String get uiAdminAuditPurgeAsk;

  /// Web path: ui.admin.audit.purgeWhat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪掉超過 {days} 天的操作紀錄。'**
  String uiAdminAuditPurgeWhat(Object days);

  /// Web path: ui.admin.audit.purgeSafe
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'保留時間以內的不會動到。'**
  String get uiAdminAuditPurgeSafe;

  /// Web path: ui.admin.audit.purgeTrace
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這次清除也會留下一筆紀錄。'**
  String get uiAdminAuditPurgeTrace;

  /// Web path: ui.admin.audit.purged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除 {count} 筆 {time} 以前的紀錄。'**
  String uiAdminAuditPurged(Object count, Object time);

  /// Web path: ui.admin.audit.purgedNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除 {count} 筆。'**
  String uiAdminAuditPurgedNone(Object count);

  /// Web path: ui.admin.audit.purgeChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'保留時間剛剛改成「{keep}」，所以還沒有清除。先關掉，看過新的保留時間再決定。'**
  String uiAdminAuditPurgeChanged(Object keep);

  /// Web path: ui.admin.audit.results.success
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成功'**
  String get uiAdminAuditResultsSuccess;

  /// Web path: ui.admin.audit.results.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'失敗'**
  String get uiAdminAuditResultsFailed;

  /// Web path: ui.admin.audit.results.rolled_back
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'失敗，已復原'**
  String get uiAdminAuditResultsRolledBack;

  /// Web path: ui.admin.audit.results.failure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'失敗'**
  String get uiAdminAuditResultsFailure;

  /// Web path: ui.admin.audit.results.cancelled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已取消'**
  String get uiAdminAuditResultsCancelled;

  /// Web path: ui.admin.audit.roles.user
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一般使用者'**
  String get uiAdminAuditRolesUser;

  /// Web path: ui.admin.audit.roles.readonly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一般管理員'**
  String get uiAdminAuditRolesReadonly;

  /// Web path: ui.admin.audit.roles.super
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超級管理員'**
  String get uiAdminAuditRolesSuper;

  /// Web path: ui.admin.audit.roles.super_admin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超級管理員'**
  String get uiAdminAuditRolesSuperAdmin;

  /// Web path: ui.admin.audit.roles.admin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員'**
  String get uiAdminAuditRolesAdmin;

  /// Web path: ui.admin.audit.roles.system
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'系統'**
  String get uiAdminAuditRolesSystem;

  /// Web path: ui.admin.audit.fields.publicRegistration
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開放註冊'**
  String get uiAdminAuditFieldsPublicRegistration;

  /// Web path: ui.admin.audit.fields.allowedRegistrationEmails
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'註冊名單'**
  String get uiAdminAuditFieldsAllowedRegistrationEmails;

  /// Web path: ui.admin.audit.fields.adminIpAllowlist
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員位址'**
  String get uiAdminAuditFieldsAdminIpAllowlist;

  /// Web path: ui.admin.audit.fields.routeAuditMode
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'稽核模式'**
  String get uiAdminAuditFieldsRouteAuditMode;

  /// Web path: ui.admin.audit.fields.transactionPhotoStorage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片位置'**
  String get uiAdminAuditFieldsTransactionPhotoStorage;

  /// Web path: ui.admin.audit.fields.transactionPhotoMaxBytes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片大小'**
  String get uiAdminAuditFieldsTransactionPhotoMaxBytes;

  /// Web path: ui.admin.audit.fields.stockAutoUpdateEnabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股價自動更新'**
  String get uiAdminAuditFieldsStockAutoUpdateEnabled;

  /// Web path: ui.admin.audit.fields.stockAutoUpdateIntervalMin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股價更新間隔'**
  String get uiAdminAuditFieldsStockAutoUpdateIntervalMin;

  /// Web path: ui.admin.audit.fields.expectedInstanceCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'副本數'**
  String get uiAdminAuditFieldsExpectedInstanceCount;

  /// Web path: ui.admin.audit.fields.backupConfirmation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份確認'**
  String get uiAdminAuditFieldsBackupConfirmation;

  /// Web path: ui.admin.audit.fields.scheduleSettings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輪替排程'**
  String get uiAdminAuditFieldsScheduleSettings;

  /// Web path: ui.admin.audit.fields.resumed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'恢復'**
  String get uiAdminAuditFieldsResumed;

  /// Web path: ui.admin.audit.fields.paused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫停'**
  String get uiAdminAuditFieldsPaused;

  /// Web path: ui.admin.audit.meta.target_email
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對象'**
  String get uiAdminAuditMetaTargetEmail;

  /// Web path: ui.admin.audit.meta.target_user_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對象編號'**
  String get uiAdminAuditMetaTargetUserId;

  /// Web path: ui.admin.audit.meta.was_admin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原本是管理員'**
  String get uiAdminAuditMetaWasAdmin;

  /// Web path: ui.admin.audit.meta.is_admin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在是管理員'**
  String get uiAdminAuditMetaIsAdmin;

  /// Web path: ui.admin.audit.meta.old_role
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原本的角色'**
  String get uiAdminAuditMetaOldRole;

  /// Web path: ui.admin.audit.meta.new_role
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新的角色'**
  String get uiAdminAuditMetaNewRole;

  /// Web path: ui.admin.audit.meta.changed_fields
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改了'**
  String get uiAdminAuditMetaChangedFields;

  /// Web path: ui.admin.audit.meta.setting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定'**
  String get uiAdminAuditMetaSetting;

  /// Web path: ui.admin.audit.meta.cert_type
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'憑證種類'**
  String get uiAdminAuditMetaCertType;

  /// Web path: ui.admin.audit.meta.deleted_count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除筆數'**
  String get uiAdminAuditMetaDeletedCount;

  /// Web path: ui.admin.audit.meta.requested_count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選了幾筆'**
  String get uiAdminAuditMetaRequestedCount;

  /// Web path: ui.admin.audit.meta.scope
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'範圍'**
  String get uiAdminAuditMetaScope;

  /// Web path: ui.admin.audit.meta.log_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'紀錄編號'**
  String get uiAdminAuditMetaLogId;

  /// Web path: ui.admin.audit.meta.self
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改自己的'**
  String get uiAdminAuditMetaSelf;

  /// Web path: ui.admin.audit.meta.filename
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔名'**
  String get uiAdminAuditMetaFilename;

  /// Web path: ui.admin.audit.meta.format
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'格式'**
  String get uiAdminAuditMetaFormat;

  /// Web path: ui.admin.audit.meta.rows
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'筆數'**
  String get uiAdminAuditMetaRows;

  /// Web path: ui.admin.audit.meta.imported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入'**
  String get uiAdminAuditMetaImported;

  /// Web path: ui.admin.audit.meta.skipped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'略過'**
  String get uiAdminAuditMetaSkipped;

  /// Web path: ui.admin.audit.meta.errors
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'失敗'**
  String get uiAdminAuditMetaErrors;

  /// Web path: ui.admin.audit.meta.warnings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'提醒'**
  String get uiAdminAuditMetaWarnings;

  /// Web path: ui.admin.audit.meta.byte_size
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'位元組'**
  String get uiAdminAuditMetaByteSize;

  /// Web path: ui.admin.audit.meta.transaction_summary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易'**
  String get uiAdminAuditMetaTransactionSummary;

  /// Web path: ui.admin.audit.meta.mcp_credential_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連線編號'**
  String get uiAdminAuditMetaMcpCredentialId;

  /// Web path: ui.admin.audit.meta.mcp_credential_name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連線名稱'**
  String get uiAdminAuditMetaMcpCredentialName;

  /// Web path: ui.admin.audit.meta.retention_days
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'保留天數'**
  String get uiAdminAuditMetaRetentionDays;

  /// Web path: ui.admin.audit.meta.cutoff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪到'**
  String get uiAdminAuditMetaCutoff;

  /// Web path: ui.admin.audit.meta.failure_reason
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原因'**
  String get uiAdminAuditMetaFailureReason;

  /// Web path: ui.admin.audit.meta.failure_stage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'停在'**
  String get uiAdminAuditMetaFailureStage;

  /// Web path: ui.admin.audit.meta.before_restore_path
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原前的副本'**
  String get uiAdminAuditMetaBeforeRestorePath;

  /// Web path: ui.admin.audit.meta.bucket
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲存空間'**
  String get uiAdminAuditMetaBucket;

  /// Web path: ui.admin.audit.meta.object_key
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案'**
  String get uiAdminAuditMetaObjectKey;

  /// Web path: ui.admin.audit.meta.endpoint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'位置'**
  String get uiAdminAuditMetaEndpoint;

  /// Web path: ui.admin.audit.meta.region
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'地區'**
  String get uiAdminAuditMetaRegion;

  /// Web path: ui.admin.audit.meta.storage
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存放'**
  String get uiAdminAuditMetaStorage;

  /// Web path: ui.admin.audit.meta.purpose
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用途'**
  String get uiAdminAuditMetaPurpose;

  /// Web path: ui.admin.audit.meta.rotation_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輪替編號'**
  String get uiAdminAuditMetaRotationId;

  /// Web path: ui.admin.audit.meta.error_code
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'錯誤代碼'**
  String get uiAdminAuditMetaErrorCode;

  /// Web path: ui.admin.audit.meta.enabled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用'**
  String get uiAdminAuditMetaEnabled;

  /// Web path: ui.admin.audit.meta.interval_hours
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每幾小時'**
  String get uiAdminAuditMetaIntervalHours;

  /// Web path: ui.admin.audit.meta.minimum_snapshots
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最少份數'**
  String get uiAdminAuditMetaMinimumSnapshots;

  /// Web path: ui.admin.audit.meta.date_from
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從'**
  String get uiAdminAuditMetaDateFrom;

  /// Web path: ui.admin.audit.meta.date_to
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到'**
  String get uiAdminAuditMetaDateTo;

  /// Web path: ui.admin.audit.meta.api_token_name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 金鑰'**
  String get uiAdminAuditMetaApiTokenName;

  /// Web path: ui.admin.audit.meta.api_token_scopes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'權限'**
  String get uiAdminAuditMetaApiTokenScopes;

  /// Web path: ui.admin.audit.meta.webhook_url
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網址'**
  String get uiAdminAuditMetaWebhookUrl;

  /// Web path: ui.admin.audit.meta.webhook_events
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'事件'**
  String get uiAdminAuditMetaWebhookEvents;

  /// Web path: ui.admin.audit.meta.provider
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'服務'**
  String get uiAdminAuditMetaProvider;

  /// Web path: ui.admin.audit.meta.status
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'狀態'**
  String get uiAdminAuditMetaStatus;

  /// Web path: ui.admin.audit.meta.source
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'來源'**
  String get uiAdminAuditMetaSource;

  /// Web path: ui.admin.audit.meta.path
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'頁面'**
  String get uiAdminAuditMetaPath;

  /// Web path: ui.admin.audit.meta.recovery_code_count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原碼數'**
  String get uiAdminAuditMetaRecoveryCodeCount;

  /// Web path: ui.admin.audit.meta.removed_passkey_count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除的 Passkey'**
  String get uiAdminAuditMetaRemovedPasskeyCount;

  /// Web path: ui.admin.audit.meta.revoked_session_count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登出的裝置'**
  String get uiAdminAuditMetaRevokedSessionCount;

  /// Web path: ui.admin.audit.meta.revoked_api_token_count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷的 API 金鑰'**
  String get uiAdminAuditMetaRevokedApiTokenCount;

  /// Web path: ui.admin.audit.meta.revoked_ai_connection_count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'中斷的 AI 工具'**
  String get uiAdminAuditMetaRevokedAiConnectionCount;

  /// Web path: ui.admin.audit.meta.unlinked_google
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除 Google'**
  String get uiAdminAuditMetaUnlinkedGoogle;

  /// Web path: ui.admin.audit.meta.unlinked_apple
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除 Apple'**
  String get uiAdminAuditMetaUnlinkedApple;

  /// Web path: ui.admin.audit.meta.disabled_webhook_count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'停用的 Webhook'**
  String get uiAdminAuditMetaDisabledWebhookCount;

  /// Web path: ui.admin.audit.meta.removed_push_subscription_count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除的推播'**
  String get uiAdminAuditMetaRemovedPushSubscriptionCount;

  /// Web path: ui.admin.audit.meta.ledger_name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本'**
  String get uiAdminAuditMetaLedgerName;

  /// Web path: ui.admin.audit.meta.ledger_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本編號'**
  String get uiAdminAuditMetaLedgerId;

  /// Web path: ui.admin.audit.meta.transaction_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易編號'**
  String get uiAdminAuditMetaTransactionId;

  /// Web path: ui.admin.audit.meta.linked_transaction_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'另一邊的交易編號'**
  String get uiAdminAuditMetaLinkedTransactionId;

  /// Web path: ui.admin.audit.meta.attachment_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片編號'**
  String get uiAdminAuditMetaAttachmentId;

  /// Web path: ui.admin.audit.meta.mime_type
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案種類'**
  String get uiAdminAuditMetaMimeType;

  /// Web path: ui.admin.audit.meta.repayment_summary_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還款編號'**
  String get uiAdminAuditMetaRepaymentSummaryId;

  /// Web path: ui.admin.audit.meta.api_token_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 金鑰編號'**
  String get uiAdminAuditMetaApiTokenId;

  /// Web path: ui.admin.audit.meta.webhook_subscription_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Webhook 編號'**
  String get uiAdminAuditMetaWebhookSubscriptionId;

  /// Web path: ui.admin.audit.meta.webhook_delivery_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'通知編號'**
  String get uiAdminAuditMetaWebhookDeliveryId;

  /// Web path: ui.admin.audit.meta.webhook_event_type
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'通知的事件'**
  String get uiAdminAuditMetaWebhookEventType;

  /// Web path: ui.admin.audit.meta.webhook_status
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'通知結果'**
  String get uiAdminAuditMetaWebhookStatus;

  /// Web path: ui.admin.audit.meta.reconciliation_session_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳編號'**
  String get uiAdminAuditMetaReconciliationSessionId;

  /// Web path: ui.admin.audit.meta.reconciliation_profile_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳設定編號'**
  String get uiAdminAuditMetaReconciliationProfileId;

  /// Web path: ui.admin.audit.meta.source_format
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案格式'**
  String get uiAdminAuditMetaSourceFormat;

  /// Web path: ui.admin.audit.meta.source_kind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳單種類'**
  String get uiAdminAuditMetaSourceKind;

  /// Web path: ui.admin.audit.meta.statement_total
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳單筆數'**
  String get uiAdminAuditMetaStatementTotal;

  /// Web path: ui.admin.audit.meta.ledger_total
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上筆數'**
  String get uiAdminAuditMetaLedgerTotal;

  /// Web path: ui.admin.audit.meta.matched
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對上的筆數'**
  String get uiAdminAuditMetaMatched;

  /// Web path: ui.admin.audit.meta.ledger_only
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只在帳上'**
  String get uiAdminAuditMetaLedgerOnly;

  /// Web path: ui.admin.audit.meta.statement_only
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只在對帳單'**
  String get uiAdminAuditMetaStatementOnly;

  /// Web path: ui.admin.audit.meta.amount_mismatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額不同'**
  String get uiAdminAuditMetaAmountMismatch;

  /// Web path: ui.admin.audit.meta.reason
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原因代碼'**
  String get uiAdminAuditMetaReason;

  /// Web path: ui.admin.audit.meta.fields
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改了哪些欄位'**
  String get uiAdminAuditMetaFields;

  /// Web path: ui.admin.audit.meta.run_id
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份編號'**
  String get uiAdminAuditMetaRunId;

  /// Web path: ui.admin.audit.meta.backup_path
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份檔位置'**
  String get uiAdminAuditMetaBackupPath;

  /// Web path: ui.admin.audit.meta.unknown_columns
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看不懂的欄位'**
  String get uiAdminAuditMetaUnknownColumns;

  /// Web path: ui.admin.audit.meta.filter_params
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'篩選條件'**
  String get uiAdminAuditMetaFilterParams;

  /// Web path: ui.admin.audit.meta.normalized_path
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整理後的頁面'**
  String get uiAdminAuditMetaNormalizedPath;

  /// Web path: ui.admin.audit.meta.next
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要去的頁面'**
  String get uiAdminAuditMetaNext;

  /// Web path: ui.admin.audit.meta.raw_url
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原本的網址'**
  String get uiAdminAuditMetaRawUrl;

  /// Web path: ui.admin.audit.meta.pattern
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'符合的規則'**
  String get uiAdminAuditMetaPattern;

  /// Web path: ui.admin.audit.actions.export_accounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出帳戶'**
  String get uiAdminAuditActionsExportAccounts;

  /// Web path: ui.admin.audit.actions.import_accounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入帳戶'**
  String get uiAdminAuditActionsImportAccounts;

  /// Web path: ui.admin.audit.actions.export_categories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出分類'**
  String get uiAdminAuditActionsExportCategories;

  /// Web path: ui.admin.audit.actions.import_categories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入分類'**
  String get uiAdminAuditActionsImportCategories;

  /// Web path: ui.admin.audit.actions.export_transactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出交易'**
  String get uiAdminAuditActionsExportTransactions;

  /// Web path: ui.admin.audit.actions.import_transactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入交易'**
  String get uiAdminAuditActionsImportTransactions;

  /// Web path: ui.admin.audit.actions.export_reports
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出報表'**
  String get uiAdminAuditActionsExportReports;

  /// Web path: ui.admin.audit.actions.export_stock_transactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出股票交易'**
  String get uiAdminAuditActionsExportStockTransactions;

  /// Web path: ui.admin.audit.actions.import_stock_transactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入股票交易'**
  String get uiAdminAuditActionsImportStockTransactions;

  /// Web path: ui.admin.audit.actions.export_stock_dividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出股利'**
  String get uiAdminAuditActionsExportStockDividends;

  /// Web path: ui.admin.audit.actions.import_stock_dividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入股利'**
  String get uiAdminAuditActionsImportStockDividends;

  /// Web path: ui.admin.audit.actions.export_stock_performance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出投資績效'**
  String get uiAdminAuditActionsExportStockPerformance;

  /// Web path: ui.admin.audit.actions.export_data_bundle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載個人完整備份'**
  String get uiAdminAuditActionsExportDataBundle;

  /// Web path: ui.admin.audit.actions.restore_data_bundle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原個人完整備份'**
  String get uiAdminAuditActionsRestoreDataBundle;

  /// Web path: ui.admin.audit.actions.download_backup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下載整站備份'**
  String get uiAdminAuditActionsDownloadBackup;

  /// Web path: ui.admin.audit.actions.restore_backup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原整站備份'**
  String get uiAdminAuditActionsRestoreBackup;

  /// Web path: ui.admin.audit.actions.restore_failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還原整站備份失敗'**
  String get uiAdminAuditActionsRestoreFailed;

  /// Web path: ui.admin.audit.actions.mega_s4_backup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳備份到 MEGA S4'**
  String get uiAdminAuditActionsMegaS4Backup;

  /// Web path: ui.admin.audit.actions.mega_s4_config_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改雲端備份位置'**
  String get uiAdminAuditActionsMegaS4ConfigUpdate;

  /// Web path: ui.admin.audit.actions.restic_backup_requested
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始自動備份'**
  String get uiAdminAuditActionsResticBackupRequested;

  /// Web path: ui.admin.audit.actions.restic_backup_settings_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改自動備份條件'**
  String get uiAdminAuditActionsResticBackupSettingsUpdate;

  /// Web path: ui.admin.audit.actions.user_timezone_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改時區'**
  String get uiAdminAuditActionsUserTimezoneUpdate;

  /// Web path: ui.admin.audit.actions.admin_user_create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增使用者'**
  String get uiAdminAuditActionsAdminUserCreate;

  /// Web path: ui.admin.audit.actions.admin_user_role_change
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改使用者角色'**
  String get uiAdminAuditActionsAdminUserRoleChange;

  /// Web path: ui.admin.audit.actions.admin_user_delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除使用者'**
  String get uiAdminAuditActionsAdminUserDelete;

  /// Web path: ui.admin.audit.actions.admin_user_password_reset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重設密碼'**
  String get uiAdminAuditActionsAdminUserPasswordReset;

  /// Web path: ui.admin.audit.actions.admin_system_settings_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改系統設定'**
  String get uiAdminAuditActionsAdminSystemSettingsUpdate;

  /// Web path: ui.admin.audit.actions.admin_notification_ai_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改通知辨識設定'**
  String get uiAdminAuditActionsAdminNotificationAiUpdate;

  /// Web path: ui.admin.audit.actions.admin_audit_purge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除操作紀錄'**
  String get uiAdminAuditActionsAdminAuditPurge;

  /// Web path: ui.admin.audit.actions.admin_audit_retention_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改紀錄保留時間'**
  String get uiAdminAuditActionsAdminAuditRetentionUpdate;

  /// Web path: ui.admin.audit.actions.admin_login_audit_delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除登入紀錄'**
  String get uiAdminAuditActionsAdminLoginAuditDelete;

  /// Web path: ui.admin.audit.actions.admin_login_audit_batch_delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除多筆登入紀錄'**
  String get uiAdminAuditActionsAdminLoginAuditBatchDelete;

  /// Web path: ui.admin.audit.actions.admin_cert_deploy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新網站憑證'**
  String get uiAdminAuditActionsAdminCertDeploy;

  /// Web path: ui.admin.audit.actions.admin_cert_delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除網站憑證'**
  String get uiAdminAuditActionsAdminCertDelete;

  /// Web path: ui.admin.audit.actions.admin_server_time_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除校時結果'**
  String get uiAdminAuditActionsAdminServerTimeUpdate;

  /// Web path: ui.admin.audit.actions.admin_keyring_rotation_settings_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改金鑰輪替設定'**
  String get uiAdminAuditActionsAdminKeyringRotationSettingsUpdate;

  /// Web path: ui.admin.audit.actions.admin_keyring_rotation_pause
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫停金鑰輪替'**
  String get uiAdminAuditActionsAdminKeyringRotationPause;

  /// Web path: ui.admin.audit.actions.admin_keyring_rotation_resume
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'恢復金鑰輪替'**
  String get uiAdminAuditActionsAdminKeyringRotationResume;

  /// Web path: ui.admin.audit.actions.keyring_rotation_completed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金鑰輪替完成'**
  String get uiAdminAuditActionsKeyringRotationCompleted;

  /// Web path: ui.admin.audit.actions.keyring_rotation_paused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金鑰輪替停止'**
  String get uiAdminAuditActionsKeyringRotationPaused;

  /// Web path: ui.admin.audit.actions.compress_transaction_photos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'壓縮照片'**
  String get uiAdminAuditActionsCompressTransactionPhotos;

  /// Web path: ui.admin.audit.actions.encrypt_transaction_photos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加密照片'**
  String get uiAdminAuditActionsEncryptTransactionPhotos;

  /// Web path: ui.admin.audit.actions.upload_transaction_photo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳照片'**
  String get uiAdminAuditActionsUploadTransactionPhoto;

  /// Web path: ui.admin.audit.actions.delete_transaction_photo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除照片'**
  String get uiAdminAuditActionsDeleteTransactionPhoto;

  /// Web path: ui.admin.audit.actions.receipt_ocr
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'辨識收據'**
  String get uiAdminAuditActionsReceiptOcr;

  /// Web path: ui.admin.audit.actions.account_self_delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除自己的帳號'**
  String get uiAdminAuditActionsAccountSelfDelete;

  /// Web path: ui.admin.audit.actions.account_password_change
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改密碼'**
  String get uiAdminAuditActionsAccountPasswordChange;

  /// Web path: ui.admin.audit.actions.recovery_session_start
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始用復原碼'**
  String get uiAdminAuditActionsRecoverySessionStart;

  /// Web path: ui.admin.audit.actions.recovery_complete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用復原碼救回帳號'**
  String get uiAdminAuditActionsRecoveryComplete;

  /// Web path: ui.admin.audit.actions.api_token_create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增 API 金鑰'**
  String get uiAdminAuditActionsApiTokenCreate;

  /// Web path: ui.admin.audit.actions.api_token_revoke
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷 API 金鑰'**
  String get uiAdminAuditActionsApiTokenRevoke;

  /// Web path: ui.admin.audit.actions.webhook_subscription_create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增 Webhook'**
  String get uiAdminAuditActionsWebhookSubscriptionCreate;

  /// Web path: ui.admin.audit.actions.webhook_subscription_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改 Webhook'**
  String get uiAdminAuditActionsWebhookSubscriptionUpdate;

  /// Web path: ui.admin.audit.actions.webhook_subscription_delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除 Webhook'**
  String get uiAdminAuditActionsWebhookSubscriptionDelete;

  /// Web path: ui.admin.audit.actions.mcp_query
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AI 工具查詢資料'**
  String get uiAdminAuditActionsMcpQuery;

  /// Web path: ui.admin.audit.actions.mcp_create_transaction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AI 工具記一筆'**
  String get uiAdminAuditActionsMcpCreateTransaction;

  /// Web path: ui.admin.audit.actions.mcp_update_transaction_note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AI 工具改備註'**
  String get uiAdminAuditActionsMcpUpdateTransactionNote;

  /// Web path: ui.admin.audit.actions.mcp_create_credit_card_repayment
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AI 工具記還款'**
  String get uiAdminAuditActionsMcpCreateCreditCardRepayment;

  /// Web path: ui.admin.audit.actions.restore_ai_created_transaction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原 AI 記的交易'**
  String get uiAdminAuditActionsRestoreAiCreatedTransaction;

  /// Web path: ui.admin.audit.actions.restore_ai_modified_note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原 AI 改的備註'**
  String get uiAdminAuditActionsRestoreAiModifiedNote;

  /// Web path: ui.admin.audit.actions.import_reconciliation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入對帳檔'**
  String get uiAdminAuditActionsImportReconciliation;

  /// Web path: ui.admin.audit.actions.delete_reconciliation_profile
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除對帳設定'**
  String get uiAdminAuditActionsDeleteReconciliationProfile;

  /// Web path: ui.admin.audit.actions.recurring_generated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定收支入帳'**
  String get uiAdminAuditActionsRecurringGenerated;

  /// Web path: ui.admin.audit.actions.stock_recurring_generated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'定期定額入帳'**
  String get uiAdminAuditActionsStockRecurringGenerated;

  /// Web path: ui.admin.audit.actions.denied_read_only
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'唯讀被拒絕'**
  String get uiAdminAuditActionsDeniedReadOnly;

  /// Web path: ui.admin.audit.actions.invitation_accepted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接受帳本邀請'**
  String get uiAdminAuditActionsInvitationAccepted;

  /// Web path: ui.admin.audit.actions.invitation_revoked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收回帳本邀請'**
  String get uiAdminAuditActionsInvitationRevoked;

  /// Web path: ui.admin.audit.actions.ledger_created
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立共用帳本'**
  String get uiAdminAuditActionsLedgerCreated;

  /// Web path: ui.admin.audit.actions.ledger_ownership_transferred
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移交帳本'**
  String get uiAdminAuditActionsLedgerOwnershipTransferred;

  /// Web path: ui.admin.audit.actions.api_token_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改 API 金鑰'**
  String get uiAdminAuditActionsApiTokenUpdate;

  /// Web path: ui.admin.audit.actions.mcp_connection_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改 AI 工具連線'**
  String get uiAdminAuditActionsMcpConnectionUpdate;

  /// Web path: ui.admin.audit.actions.mcp_credential_update
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改 AI 工具憑證'**
  String get uiAdminAuditActionsMcpCredentialUpdate;

  /// Web path: ui.admin.audit.actions.recovery_codes_generate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'產生復原碼'**
  String get uiAdminAuditActionsRecoveryCodesGenerate;

  /// Web path: ui.admin.audit.actions.recovery_codes_regenerate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換一批復原碼'**
  String get uiAdminAuditActionsRecoveryCodesRegenerate;

  /// Web path: ui.admin.audit.actions.setup_challenge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始首次設定'**
  String get uiAdminAuditActionsSetupChallenge;

  /// Web path: ui.admin.audit.actions.setup_complete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完成首次設定'**
  String get uiAdminAuditActionsSetupComplete;

  /// Web path: ui.admin.audit.actions.ledger_delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除共用帳本'**
  String get uiAdminAuditActionsLedgerDelete;

  /// Web path: ui.admin.keys.now
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'三把金鑰'**
  String get uiAdminKeysNow;

  /// Web path: ui.admin.keys.nowHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換金鑰不會把人登出，也不會改到帳目。舊的金鑰會留著，以前的備份才打得開。'**
  String get uiAdminKeysNowHint;

  /// Web path: ui.admin.keys.off
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這台伺服器還沒啟用金鑰輪替，現在用的是固定的金鑰。功能都正常，只是不能自動換。'**
  String get uiAdminKeysOff;

  /// Web path: ui.admin.keys.howTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要先備份，再照說明文件的順序設定，順序錯了會讀不到資料。文件在 docs/key-rotation-runbooks.md。'**
  String get uiAdminKeysHowTo;

  /// Web path: ui.admin.keys.purpose.jwt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'登入'**
  String get uiAdminKeysPurposeJwt;

  /// Web path: ui.admin.keys.purpose.api-token
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 金鑰與 Webhook'**
  String get uiAdminKeysPurposeApiToken;

  /// Web path: ui.admin.keys.purpose.photo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片'**
  String get uiAdminKeysPurposePhoto;

  /// Web path: ui.admin.keys.about.jwt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'證明這個人已經登入。'**
  String get uiAdminKeysAboutJwt;

  /// Web path: ui.admin.keys.about.api-token
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'保護每個人建立的 API 金鑰與 Webhook。'**
  String get uiAdminKeysAboutApiToken;

  /// Web path: ui.admin.keys.about.photo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'保護每張照片的加密金鑰。'**
  String get uiAdminKeysAboutPhoto;

  /// Web path: ui.admin.keys.plan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每 {days} 天自動換，下次是 {date}'**
  String uiAdminKeysPlan(Object days, Object date);

  /// Web path: ui.admin.keys.planPaused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每 {days} 天自動換，已暫停'**
  String uiAdminKeysPlanPaused(Object days);

  /// Web path: ui.admin.keys.noPlan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有自動換'**
  String get uiAdminKeysNoPlan;

  /// Web path: ui.admin.keys.current
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在用的是 {kid}，{date} 建立'**
  String uiAdminKeysCurrent(Object kid, Object date);

  /// Web path: ui.admin.keys.noKey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有金鑰'**
  String get uiAdminKeysNoKey;

  /// Web path: ui.admin.keys.steps
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」輪替的進度'**
  String uiAdminKeysSteps(Object name);

  /// Web path: ui.admin.keys.stepDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'，已完成'**
  String get uiAdminKeysStepDone;

  /// Web path: ui.admin.keys.step.made
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備好新金鑰'**
  String get uiAdminKeysStepMade;

  /// Web path: ui.admin.keys.step.checked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認讀得到'**
  String get uiAdminKeysStepChecked;

  /// Web path: ui.admin.keys.step.reencrypt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換上並重新加密'**
  String get uiAdminKeysStepReencrypt;

  /// Web path: ui.admin.keys.step.finish
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完成'**
  String get uiAdminKeysStepFinish;

  /// Web path: ui.admin.keys.waiting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等每一台伺服器確認讀得到新金鑰，{ready}/{expected} 台好了。全部通過以前，用的還是舊金鑰。'**
  String uiAdminKeysWaiting(Object ready, Object expected);

  /// Web path: ui.admin.keys.working
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經重新加密 {count} 筆，會自己做完。'**
  String uiAdminKeysWorking(Object count);

  /// Web path: ui.admin.keys.stopped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'停在這一步，已經重新加密 {count} 筆。{time} 之後沒有再動。'**
  String uiAdminKeysStopped(Object count, Object time);

  /// Web path: ui.admin.keys.stoppedEarly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'停在這一步，還沒有換，用的還是舊金鑰。'**
  String get uiAdminKeysStoppedEarly;

  /// Web path: ui.admin.keys.readyFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 台讀不到。'**
  String uiAdminKeysReadyFailed(Object count);

  /// Web path: ui.admin.keys.resumed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」已恢復'**
  String uiAdminKeysResumed(Object name);

  /// Web path: ui.admin.keys.pausedDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」已暫停'**
  String uiAdminKeysPausedDone(Object name);

  /// Web path: ui.admin.keys.pauseAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫停「{name}」的輪替？'**
  String uiAdminKeysPauseAsk(Object name);

  /// Web path: ui.admin.keys.pauseHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'隨時可以再恢復。'**
  String get uiAdminKeysPauseHint;

  /// Web path: ui.admin.keys.pauseBatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在處理的這一批會做完，然後停在這一步。'**
  String get uiAdminKeysPauseBatch;

  /// Web path: ui.admin.keys.pausePlan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間到了也不會開始，等你按「恢復」。'**
  String get uiAdminKeysPausePlan;

  /// Web path: ui.admin.keys.pauseSafe
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫停期間，新舊金鑰都讀得到，登入和資料不受影響。'**
  String get uiAdminKeysPauseSafe;

  /// Web path: ui.admin.keys.replicas
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'執行中的伺服器'**
  String get uiAdminKeysReplicas;

  /// Web path: ui.admin.keys.replicasHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同時執行好幾台時，要每一台都讀得到新金鑰才會換。'**
  String get uiAdminKeysReplicasHint;

  /// Web path: ui.admin.keys.online
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在線'**
  String get uiAdminKeysOnline;

  /// Web path: ui.admin.keys.onlineOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{online} 台，應該有 {expected} 台'**
  String uiAdminKeysOnlineOf(Object online, Object expected);

  /// Web path: ui.admin.keys.few
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只看到 {online} 台，設定是 {expected} 台。到齊以前不會換金鑰。'**
  String uiAdminKeysFew(Object online, Object expected);

  /// Web path: ui.admin.keys.replica
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器 {id}'**
  String uiAdminKeysReplica(Object id);

  /// Web path: ui.admin.keys.ready
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正常'**
  String get uiAdminKeysReady;

  /// Web path: ui.admin.keys.notReady
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到金鑰'**
  String get uiAdminKeysNotReady;

  /// Web path: ui.admin.keys.lost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有回應'**
  String get uiAdminKeysLost;

  /// Web path: ui.admin.keys.seen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{time} 回報'**
  String uiAdminKeysSeen(Object time);

  /// Web path: ui.admin.keys.backup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備份確認'**
  String get uiAdminKeysBackup;

  /// Web path: ui.admin.keys.backupDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理員 {time} 確認過備份可以用'**
  String uiAdminKeysBackupDone(Object time);

  /// Web path: ui.admin.keys.backupNot
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有人確認過'**
  String get uiAdminKeysBackupNot;

  /// Web path: ui.admin.keys.settings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動輪替設定'**
  String get uiAdminKeysSettings;

  /// Web path: ui.admin.keys.settingsHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間到了會自己開始，做完再排下一次。'**
  String get uiAdminKeysSettingsHint;

  /// Web path: ui.admin.keys.settingsOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'啟用金鑰輪替以後，才能在這裡設定。'**
  String get uiAdminKeysSettingsOff;

  /// Web path: ui.admin.keys.auto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動換「{name}」'**
  String uiAdminKeysAuto(Object name);

  /// Web path: ui.admin.keys.days
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」多久換一次'**
  String uiAdminKeysDays(Object name);

  /// Web path: ui.admin.keys.day
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'天'**
  String get uiAdminKeysDay;

  /// Web path: ui.admin.keys.wrongDays
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填 1 到 3650 的整數。'**
  String get uiAdminKeysWrongDays;

  /// Web path: ui.admin.keys.expected
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'應該有幾台伺服器'**
  String get uiAdminKeysExpected;

  /// Web path: ui.admin.keys.expectedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會處理使用者請求的都要算。沒有到齊就不會換。'**
  String get uiAdminKeysExpectedHint;

  /// Web path: ui.admin.keys.wrongInstances
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填 1 到 100 的整數。'**
  String get uiAdminKeysWrongInstances;

  /// Web path: ui.admin.keys.confirmBackup
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我確認資料庫備份已經設定好，而且試過可以還原'**
  String get uiAdminKeysConfirmBackup;

  /// Web path: ui.admin.keys.confirmBackupHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'系統不會替你檢查外面的備份。換金鑰途中出事時，只能靠備份救回來。'**
  String get uiAdminKeysConfirmBackupHint;

  /// Web path: ui.admin.keys.openAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'打開自動輪替？'**
  String get uiAdminKeysOpenAsk;

  /// Web path: ui.admin.keys.openHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間到了會自己開始，不會再問一次。'**
  String get uiAdminKeysOpenHint;

  /// Web path: ui.admin.keys.openGo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'打開'**
  String get uiAdminKeysOpenGo;

  /// Web path: ui.admin.keys.openItem
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}：每 {days} 天'**
  String uiAdminKeysOpenItem(Object name, Object days);

  /// Web path: ui.admin.keys.openWait
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每一台伺服器都讀得到新金鑰以後才會換。'**
  String get uiAdminKeysOpenWait;

  /// Web path: ui.admin.keys.openRewrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換上之後，會分批把舊資料用新金鑰重新加密。中途可以暫停。'**
  String get uiAdminKeysOpenRewrite;

  /// Web path: ui.admin.keys.openKeep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'舊的金鑰會留著，以前的備份才打得開。'**
  String get uiAdminKeysOpenKeep;

  /// Web path: ui.admin.keys.codes.other
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有做完，代碼 {code}。'**
  String uiAdminKeysCodesOther(Object code);

  /// Web path: ui.admin.keys.codes.KEYRING_CONFIGURATION_FAILED
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金鑰的設定有問題，檢查主機上的金鑰設定。'**
  String get uiAdminKeysCodesKEYRINGCONFIGURATIONFAILED;

  /// Web path: ui.admin.keys.codes.KEYRING_CHECK_FAILED
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檢查金鑰時出錯，可能是資料庫暫時沒有回應。'**
  String get uiAdminKeysCodesKEYRINGCHECKFAILED;

  /// Web path: ui.admin.keys.codes.KEYRING_DISABLED
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金鑰輪替還沒啟用，不能打開自動輪替。'**
  String get uiAdminKeysCodesKEYRINGDISABLED;

  /// Web path: ui.admin.keys.codes.BACKUP_NOT_CONFIRMED
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先勾選確認備份，才能打開自動輪替。'**
  String get uiAdminKeysCodesBACKUPNOTCONFIRMED;

  /// Web path: ui.admin.keys.codes.ACTIVE_KEY_MISSING
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有可以用的金鑰，不能開始換。'**
  String get uiAdminKeysCodesACTIVEKEYMISSING;

  /// Web path: ui.admin.keys.codes.SCHEDULE_NOT_FOUND
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有這個排程，先把設定存好。'**
  String get uiAdminKeysCodesSCHEDULENOTFOUND;

  /// Web path: ui.admin.keys.codes.INVALID_INSTANCE_COUNT
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器台數要是 1 到 100。'**
  String get uiAdminKeysCodesINVALIDINSTANCECOUNT;

  /// Web path: ui.admin.keys.codes.INVALID_ROTATION_SETTINGS
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定的內容不對，重新整理後再試。'**
  String get uiAdminKeysCodesINVALIDROTATIONSETTINGS;

  /// Web path: ui.admin.keys.codes.ROTATION_BUSY
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'另一台伺服器正在處理，等一下再試。'**
  String get uiAdminKeysCodesROTATIONBUSY;

  /// Web path: ui.admin.keys.codes.ROTATION_IN_PROGRESS
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上一次還沒換完。'**
  String get uiAdminKeysCodesROTATIONINPROGRESS;

  /// Web path: ui.admin.keys.codes.ROTATION_BATCH_FAILED
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新加密到一半出錯。已經做完的不受影響，按「恢復」會接著做。'**
  String get uiAdminKeysCodesROTATIONBATCHFAILED;

  /// Web path: ui.admin.keys.codes.ROTATION_RUN_FAILED
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這次沒有開始成功，會自己再試。'**
  String get uiAdminKeysCodesROTATIONRUNFAILED;

  /// Web path: ui.admin.keys.codes.RETRY_LIMIT_EXCEEDED
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'試了好幾次都沒有成功，已經停下來。查出原因後按「恢復」。'**
  String get uiAdminKeysCodesRETRYLIMITEXCEEDED;

  /// Web path: ui.admin.keys.codes.REPLICA_READINESS_FAILED
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有伺服器讀不到新金鑰，所以沒有換。檢查那一台的金鑰設定。'**
  String get uiAdminKeysCodesREPLICAREADINESSFAILED;

  /// Web path: ui.admin.keys.codes.REPLICA_READINESS_INCOMPLETE
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器沒有到齊，所以沒有換。確認台數設定對不對。'**
  String get uiAdminKeysCodesREPLICAREADINESSINCOMPLETE;

  /// Web path: ui.admin.keys.codes.PENDING_KEY_SELF_TEST_FAILED
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新金鑰沒有通過測試，所以沒有換。'**
  String get uiAdminKeysCodesPENDINGKEYSELFTESTFAILED;

  /// Web path: ui.admin.keys.codes.NODE_STILL_RUNNING
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有舊版的伺服器在執行，全部更新後才能換。'**
  String get uiAdminKeysCodesNODESTILLRUNNING;

  /// Web path: ui.admin.keys.codes.DATABASE_UNAVAILABLE
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料庫暫時沒有回應。'**
  String get uiAdminKeysCodesDATABASEUNAVAILABLE;

  /// Web path: ui.admin.certs.site
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網站憑證與私鑰'**
  String get uiAdminCertsSite;

  /// Web path: ui.admin.certs.siteHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讓 Cloudflare 到這台主機的連線也加密。'**
  String get uiAdminCertsSiteHint;

  /// Web path: ui.admin.certs.cert
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'憑證'**
  String get uiAdminCertsCert;

  /// Web path: ui.admin.certs.key
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'私鑰'**
  String get uiAdminCertsKey;

  /// Web path: ui.admin.certs.keyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只送出這一次，之後不會顯示。只換憑證時留空，會和現在的私鑰核對。'**
  String get uiAdminCertsKeyHint;

  /// Web path: ui.admin.certs.ca
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Cloudflare 的根憑證'**
  String get uiAdminCertsCa;

  /// Web path: ui.admin.certs.caHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用來確認連進來的真的是 Cloudflare。'**
  String get uiAdminCertsCaHint;

  /// Web path: ui.admin.certs.range
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{from} 到 {to}'**
  String uiAdminCertsRange(Object from, Object to);

  /// Web path: ui.admin.certs.paste
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'貼上新的憑證或私鑰'**
  String get uiAdminCertsPaste;

  /// Web path: ui.admin.certs.pasteCa
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'貼上根憑證'**
  String get uiAdminCertsPasteCa;

  /// Web path: ui.admin.certs.deploy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換上'**
  String get uiAdminCertsDeploy;

  /// Web path: ui.admin.certs.deployed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經換上新的憑證。'**
  String get uiAdminCertsDeployed;

  /// Web path: ui.admin.certs.caDeployed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經換上新的根憑證。'**
  String get uiAdminCertsCaDeployed;

  /// Web path: ui.admin.certs.restart
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新啟動伺服器後才會生效。'**
  String get uiAdminCertsRestart;

  /// Web path: ui.admin.certs.removeCert
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除憑證'**
  String get uiAdminCertsRemoveCert;

  /// Web path: ui.admin.certs.removeKey
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除私鑰'**
  String get uiAdminCertsRemoveKey;

  /// Web path: ui.admin.certs.removeCa
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除根憑證'**
  String get uiAdminCertsRemoveCa;

  /// Web path: ui.admin.certs.removeCertHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只刪憑證，私鑰留著。'**
  String get uiAdminCertsRemoveCertHint;

  /// Web path: ui.admin.certs.removeKeyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只刪私鑰。沒有另外留一份的話，拿不回來。'**
  String get uiAdminCertsRemoveKeyHint;

  /// Web path: ui.admin.certs.removeCaHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只刪根憑證，網站憑證和私鑰留著。'**
  String get uiAdminCertsRemoveCaHint;

  /// Web path: ui.admin.certs.noKeyBack
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡不能把私鑰顯示或下載出來，刪除後不能復原。'**
  String get uiAdminCertsNoKeyBack;

  /// Web path: ui.admin.certs.canPaste
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手上有原本的檔案，就可以再貼回來。'**
  String get uiAdminCertsCanPaste;

  /// Web path: ui.admin.certs.word
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除私鑰'**
  String get uiAdminCertsWord;

  /// Web path: ui.admin.certs.others
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他的檔案不受影響。'**
  String get uiAdminCertsOthers;

  /// Web path: ui.admin.certs.ask.cert
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除網站憑證？'**
  String get uiAdminCertsAskCert;

  /// Web path: ui.admin.certs.ask.key
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除私鑰？'**
  String get uiAdminCertsAskKey;

  /// Web path: ui.admin.certs.ask.ca
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除根憑證？'**
  String get uiAdminCertsAskCa;

  /// Web path: ui.admin.certs.effect.cert
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新啟動後，Cloudflare 可能連不到這個網站。'**
  String get uiAdminCertsEffectCert;

  /// Web path: ui.admin.certs.effect.key
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新啟動後，網站可能打不開，要換上新的憑證和私鑰才會恢復。'**
  String get uiAdminCertsEffectKey;

  /// Web path: ui.admin.certs.effect.ca
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重新啟動後，不會再確認連進來的是不是 Cloudflare。'**
  String get uiAdminCertsEffectCa;

  /// Web path: ui.admin.certs.gone.cert
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除網站憑證，私鑰還在。'**
  String get uiAdminCertsGoneCert;

  /// Web path: ui.admin.certs.gone.key
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除私鑰，憑證還在。'**
  String get uiAdminCertsGoneKey;

  /// Web path: ui.admin.certs.gone.ca
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除根憑證。'**
  String get uiAdminCertsGoneCa;

  /// Web path: ui.admin.clock.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時鐘'**
  String get uiAdminClockTitle;

  /// Web path: ui.admin.clock.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和標準時間比對只會量出差多少，不會改主機的時鐘，也不會動到帳目。'**
  String get uiAdminClockHint;

  /// Web path: ui.admin.clock.off
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器和這台裝置差 {gap}。先和標準時間比對，看是哪一邊不準。'**
  String uiAdminClockOff(Object gap);

  /// Web path: ui.admin.clock.offset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次比對時，伺服器的時鐘不準，要到主機上校時。'**
  String get uiAdminClockOffset;

  /// Web path: ui.admin.clock.now
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器時間'**
  String get uiAdminClockNow;

  /// Web path: ui.admin.clock.device
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和這台裝置比'**
  String get uiAdminClockDevice;

  /// Web path: ui.admin.clock.ahead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器快 {gap}'**
  String uiAdminClockAhead(Object gap);

  /// Web path: ui.admin.clock.behind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器慢 {gap}'**
  String uiAdminClockBehind(Object gap);

  /// Web path: ui.admin.clock.standard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和標準時間比'**
  String get uiAdminClockStandard;

  /// Web path: ui.admin.clock.never
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒比過，或沒有誤差'**
  String get uiAdminClockNever;

  /// Web path: ui.admin.clock.exact
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'差不到 1 秒'**
  String get uiAdminClockExact;

  /// Web path: ui.admin.clock.slow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器慢 {gap}'**
  String uiAdminClockSlow(Object gap);

  /// Web path: ui.admin.clock.fast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器快 {gap}'**
  String uiAdminClockFast(Object gap);

  /// Web path: ui.admin.clock.zone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'主機的時區'**
  String get uiAdminClockZone;

  /// Web path: ui.admin.clock.up
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經執行'**
  String get uiAdminClockUp;

  /// Web path: ui.admin.clock.compare
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和標準時間比對'**
  String get uiAdminClockCompare;

  /// Web path: ui.admin.clock.clear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除比對結果'**
  String get uiAdminClockClear;

  /// Web path: ui.admin.clock.cleared
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已清除比對結果'**
  String get uiAdminClockCleared;

  /// Web path: ui.admin.clock.result
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'問過 {host}：{result}。'**
  String uiAdminClockResult(Object host, Object result);

  /// Web path: ui.admin.clock.fix
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時鐘不準怎麼辦'**
  String get uiAdminClockFix;

  /// Web path: ui.admin.clock.howTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到主機上打開自動校時。Linux 執行 timedatectl set-ntp true，Windows 在「日期和時間」打開自動設定時間。容器用的是主機的時鐘，不用另外設定。'**
  String get uiAdminClockHowTo;

  /// Web path: ui.outside.credits.counts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共 {total} 項：{kinds}。其中 {marked} 項需要標示來源。'**
  String uiOutsideCreditsCounts(Object total, Object kinds, Object marked);

  /// Web path: ui.outside.credits.kind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} {count}'**
  String uiOutsideCreditsKind(Object name, Object count);

  /// Web path: ui.outside.credits.when
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'什麼時候會送出什麼'**
  String get uiOutsideCreditsWhen;

  /// Web path: ui.outside.credits.list
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部的服務'**
  String get uiOutsideCreditsList;

  /// Web path: ui.appAbout.site
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 的官方網站（打開瀏覽器）'**
  String uiAppAboutSite(Object name);

  /// Web path: ui.appAbout.mailCopied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手機沒有可以寄信的 App，已經複製 {mail}'**
  String uiAppAboutMailCopied(Object mail);

  /// Web path: ui.shell.nav.home
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'首頁'**
  String get uiShellNavHome;

  /// Web path: ui.shell.nav.transactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易'**
  String get uiShellNavTransactions;

  /// Web path: ui.shell.nav.accounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶'**
  String get uiShellNavAccounts;

  /// Web path: ui.shell.nav.invest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投資'**
  String get uiShellNavInvest;

  /// Web path: ui.shell.nav.planning
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'規劃'**
  String get uiShellNavPlanning;

  /// Web path: ui.shell.nav.analysis
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分析'**
  String get uiShellNavAnalysis;

  /// Web path: ui.shell.nav.settings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定'**
  String get uiShellNavSettings;

  /// Web path: ui.shell.tabs.list
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'明細'**
  String get uiShellTabsList;

  /// Web path: ui.shell.tabs.holdings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'持股'**
  String get uiShellTabsHoldings;

  /// Web path: ui.shell.tabs.trades
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易'**
  String get uiShellTabsTrades;

  /// Web path: ui.shell.tabs.dividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利'**
  String get uiShellTabsDividends;

  /// Web path: ui.shell.tabs.realized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'損益'**
  String get uiShellTabsRealized;

  /// Web path: ui.shell.tabs.performance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'績效'**
  String get uiShellTabsPerformance;

  /// Web path: ui.shell.tabs.plans
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'定期定額'**
  String get uiShellTabsPlans;

  /// Web path: ui.shell.tabs.budget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算'**
  String get uiShellTabsBudget;

  /// Web path: ui.shell.tabs.goals
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標與貸款'**
  String get uiShellTabsGoals;

  /// Web path: ui.shell.tabs.recurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定收支'**
  String get uiShellTabsRecurring;

  /// Web path: ui.shell.tabs.reports
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'報表'**
  String get uiShellTabsReports;

  /// Web path: ui.shell.tabs.yearly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'年度月表'**
  String get uiShellTabsYearly;

  /// Web path: ui.shell.tabs.ledgers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本與成員'**
  String get uiShellTabsLedgers;

  /// Web path: ui.shell.tabs.categories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類'**
  String get uiShellTabsCategories;

  /// Web path: ui.shell.tabs.tags
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤'**
  String get uiShellTabsTags;

  /// Web path: ui.shell.tabs.ai
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AI 工具'**
  String get uiShellTabsAi;

  /// Web path: ui.shell.tabs.api
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 與 Webhook'**
  String get uiShellTabsApi;

  /// Web path: ui.shell.tabs.transfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入匯出'**
  String get uiShellTabsTransfer;

  /// Web path: ui.shell.tabs.admin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理後台'**
  String get uiShellTabsAdmin;

  /// Web path: ui.shell.readOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'唯讀'**
  String get uiShellReadOnly;

  /// Web path: ui.shell.toPersonal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換到個人帳本'**
  String get uiShellToPersonal;

  /// Web path: ui.shell.theme.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'外觀'**
  String get uiShellThemeTitle;

  /// Web path: ui.shell.theme.light
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'淺色'**
  String get uiShellThemeLight;

  /// Web path: ui.shell.theme.dark
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'深色'**
  String get uiShellThemeDark;

  /// Web path: ui.shell.theme.system
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'跟隨系統'**
  String get uiShellThemeSystem;

  /// Web path: ui.shell.month.label
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年 {month} 月'**
  String uiShellMonthLabel(Object year, Object month);

  /// Web path: ui.shell.month.current
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'回到本月'**
  String get uiShellMonthCurrent;

  /// Web path: ui.shell.todo.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有要處理的事'**
  String get uiShellTodoEmpty;

  /// Web path: ui.shell.todo.invoices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 張發票待確認'**
  String uiShellTodoInvoices(Object count);

  /// Web path: ui.shell.todo.recurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆固定收支需要處理'**
  String uiShellTodoRecurring(Object count);

  /// Web path: ui.shell.todo.shortfall
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date} 帳戶餘額可能不夠'**
  String uiShellTodoShortfall(Object date);

  /// Web path: ui.shell.unsent.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這些只存在這台裝置，還沒有記到帳本。'**
  String get uiShellUnsentDescription;

  /// Web path: ui.shell.unsent.noReason
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器沒有說明原因。'**
  String get uiShellUnsentNoReason;

  /// Web path: ui.shell.unsent.trying
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在送出…'**
  String get uiShellUnsentTrying;

  /// Web path: ui.shell.unsent.retryAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部再試一次'**
  String get uiShellUnsentRetryAll;

  /// Web path: ui.shell.unsent.deleteTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這一筆？'**
  String get uiShellUnsentDeleteTitle;

  /// Web path: ui.shell.unsent.deleteBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'它只存在這台裝置，刪除後不能復原。'**
  String get uiShellUnsentDeleteBody;

  /// Web path: ui.shell.unsent.deleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除，沒有記到帳本'**
  String get uiShellUnsentDeleted;

  /// Web path: ui.shell.more.about
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關於'**
  String get uiShellMoreAbout;

  /// Web path: ui.shell.more.credits
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料來源與授權'**
  String get uiShellMoreCredits;

  /// Web path: ui.shell.more.privacy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'隱私權政策'**
  String get uiShellMorePrivacy;

  /// Web path: ui.shell.more.terms
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'服務條款'**
  String get uiShellMoreTerms;

  /// Web path: features.calendar.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'行事曆'**
  String get featuresCalendarTitle;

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

  /// Web path: features.calendar.dividendCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆股利'**
  String featuresCalendarDividendCount(Object count);

  /// Web path: features.calendar.dividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利'**
  String get featuresCalendarDividend;

  /// Web path: ui.calendar.this.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月'**
  String get uiCalendarThisMonth;

  /// Web path: ui.calendar.this.week
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本週'**
  String get uiCalendarThisWeek;

  /// Web path: ui.calendar.previous.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上個月'**
  String get uiCalendarPreviousMonth;

  /// Web path: ui.calendar.previous.week
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上一週'**
  String get uiCalendarPreviousWeek;

  /// Web path: ui.calendar.next.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下個月'**
  String get uiCalendarNextMonth;

  /// Web path: ui.calendar.next.week
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下一週'**
  String get uiCalendarNextWeek;

  /// Web path: ui.calendar.spent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'花了'**
  String get uiCalendarSpent;

  /// Web path: ui.calendar.earned
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'，收入'**
  String get uiCalendarEarned;

  /// Web path: ui.calendar.nothing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}還沒有收支'**
  String uiCalendarNothing(Object name);

  /// Web path: ui.calendar.planned
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'，預計'**
  String get uiCalendarPlanned;

  /// Web path: ui.calendar.foreign
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'（外幣 {count} 筆另計）'**
  String uiCalendarForeign(Object count);

  /// Web path: ui.calendar.aheadExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接下來還有 {count} 筆支出'**
  String uiCalendarAheadExpense(Object count);

  /// Web path: ui.calendar.aheadIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 筆收入'**
  String uiCalendarAheadIncome(Object count);

  /// Web path: ui.calendar.futureExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經排了 {count} 筆支出'**
  String uiCalendarFutureExpense(Object count);

  /// Web path: ui.calendar.futureIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆收入'**
  String uiCalendarFutureIncome(Object count);

  /// Web path: ui.calendar.nothingAhead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有排好的收支'**
  String get uiCalendarNothingAhead;

  /// Web path: ui.calendar.due
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆固定收支到期了，還沒入帳'**
  String uiCalendarDue(Object count);

  /// Web path: ui.calendar.plannedCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預計 {count} 筆固定收支'**
  String uiCalendarPlannedCount(Object count);

  /// Web path: ui.calendar.dueCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆固定收支還沒入帳'**
  String uiCalendarDueCount(Object count);

  /// Web path: ui.calendar.noEvents
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有項目'**
  String get uiCalendarNoEvents;

  /// Web path: ui.calendar.andMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等 {count} 筆'**
  String uiCalendarAndMore(Object count);

  /// Web path: ui.calendar.legendPlanned
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定收支（預計）'**
  String get uiCalendarLegendPlanned;

  /// Web path: ui.calendar.plannedTag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預計'**
  String get uiCalendarPlannedTag;

  /// Web path: ui.calendar.dueTag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒入帳'**
  String get uiCalendarDueTag;

  /// Web path: ui.calendar.addHere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記在這天'**
  String get uiCalendarAddHere;

  /// Web path: ui.calendar.seeDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看這天的交易'**
  String get uiCalendarSeeDay;

  /// Web path: ui.calendar.shares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 股'**
  String uiCalendarShares(Object count);

  /// Web path: ui.calendar.transferIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉入'**
  String get uiCalendarTransferIn;

  /// Web path: ui.calendar.transferOut
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉出'**
  String get uiCalendarTransferOut;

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

  /// Web path: settings.apiIntegration.scope.planningRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢預算、目標與貸款'**
  String get settingsApiIntegrationScopePlanningRead;

  /// Web path: settings.apiIntegration.scope.planningWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增、修改與刪除預算、目標與貸款'**
  String get settingsApiIntegrationScopePlanningWrite;

  /// Web path: settings.apiIntegration.scope.activityRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢轉帳、信用卡還款、帳戶活動與標籤統計'**
  String get settingsApiIntegrationScopeActivityRead;

  /// Web path: settings.apiIntegration.scope.activityWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'維護轉帳、交易、信用卡還款與分類排序'**
  String get settingsApiIntegrationScopeActivityWrite;

  /// Web path: settings.apiIntegration.scope.recurringWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'維護與切換固定收支'**
  String get settingsApiIntegrationScopeRecurringWrite;

  /// Web path: settings.apiIntegration.scope.investmentsRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢持股、買賣、股利、績效與定期定額'**
  String get settingsApiIntegrationScopeInvestmentsRead;

  /// Web path: settings.apiIntegration.scope.investmentsWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'維護股票、交易、股利、費率與定期定額（可連動現金）'**
  String get settingsApiIntegrationScopeInvestmentsWrite;

  /// Web path: settings.apiIntegration.scope.reportsRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢首頁、資產淨值、綜合報表與行事曆'**
  String get settingsApiIntegrationScopeReportsRead;

  /// Web path: settings.apiIntegration.scope.ratesRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢帳本匯率'**
  String get settingsApiIntegrationScopeRatesRead;

  /// Web path: settings.apiIntegration.scope.ratesWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'修改及刪除單一幣別匯率'**
  String get settingsApiIntegrationScopeRatesWrite;

  /// Web path: settings.apiIntegration.scope.reconciliationRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查詢銀行對帳紀錄與格式'**
  String get settingsApiIntegrationScopeReconciliationRead;

  /// Web path: settings.apiIntegration.scope.reconciliationWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入對帳單、管理對帳格式'**
  String get settingsApiIntegrationScopeReconciliationWrite;

  /// Web path: settings.apiIntegration.scope.batchWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'批次修改、刪除與匯入（需搭配各領域權限）'**
  String get settingsApiIntegrationScopeBatchWrite;

  /// Web path: settings.apiIntegration.scope.filesRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀取交易照片與附件'**
  String get settingsApiIntegrationScopeFilesRead;

  /// Web path: settings.apiIntegration.scope.filesWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上傳或刪除交易附件'**
  String get settingsApiIntegrationScopeFilesWrite;

  /// Web path: settings.apiIntegration.scope.exportRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出帳本檔案（需搭配各領域權限）'**
  String get settingsApiIntegrationScopeExportRead;

  /// Web path: settings.apiIntegration.scope.receiptsRecognize
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'送收據影像給已設定的辨識服務（可能產生費用）'**
  String get settingsApiIntegrationScopeReceiptsRecognize;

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

  /// Web path: ui.ledgers.list
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我的帳本'**
  String get uiLedgersList;

  /// Web path: ui.ledgers.active
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在用這本'**
  String get uiLedgersActive;

  /// Web path: ui.ledgers.people
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 個人'**
  String uiLedgersPeople(Object count);

  /// Web path: ui.ledgers.onlyYou
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只有你'**
  String get uiLedgersOnlyYou;

  /// Web path: ui.ledgers.create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立共用帳本'**
  String get uiLedgersCreate;

  /// Web path: ui.ledgers.createHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會先放好常用分類和「現金」帳戶。你個人帳本裡的帳不會搬過去。'**
  String get uiLedgersCreateHint;

  /// Web path: ui.ledgers.createName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本名稱'**
  String get uiLedgersCreateName;

  /// Web path: ui.ledgers.createNeeded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請寫一個名稱。'**
  String get uiLedgersCreateNeeded;

  /// Web path: ui.ledgers.createButton
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立帳本'**
  String get uiLedgersCreateButton;

  /// Web path: ui.ledgers.createUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有建立。清單裡有它就是好了，沒有再按一次。'**
  String get uiLedgersCreateUnsure;

  /// Web path: ui.ledgers.use
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改用這本記帳'**
  String get uiLedgersUse;

  /// Web path: ui.ledgers.role.owner
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'擁有者'**
  String get uiLedgersRoleOwner;

  /// Web path: ui.ledgers.role.editor
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可編輯'**
  String get uiLedgersRoleEditor;

  /// Web path: ui.ledgers.role.viewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只能看'**
  String get uiLedgersRoleViewer;

  /// Web path: ui.ledgers.you.owner
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你是擁有者：可以記帳、修改，也能邀請和移除成員。'**
  String get uiLedgersYouOwner;

  /// Web path: ui.ledgers.you.editor
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你可以記帳和修改，不能邀請或移除成員。'**
  String get uiLedgersYouEditor;

  /// Web path: ui.ledgers.you.viewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你只能看，不能新增或修改。'**
  String get uiLedgersYouViewer;

  /// Web path: ui.ledgers.does.owner
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以記帳、修改、管理成員'**
  String get uiLedgersDoesOwner;

  /// Web path: ui.ledgers.does.editor
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以記帳和修改'**
  String get uiLedgersDoesEditor;

  /// Web path: ui.ledgers.does.viewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只能看，不能改'**
  String get uiLedgersDoesViewer;

  /// Web path: ui.ledgers.personalBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'個人帳本不能和別人共用。想和家人一起記帳，建立一本共用帳本，再邀請對方。'**
  String get uiLedgersPersonalBody;

  /// Web path: ui.ledgers.members
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成員'**
  String get uiLedgersMembers;

  /// Web path: ui.ledgers.membersUnread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到成員'**
  String get uiLedgersMembersUnread;

  /// Web path: ui.ledgers.invite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請成員'**
  String get uiLedgersInvite;

  /// Web path: ui.ledgers.inviteBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方會收到一封信。用這個信箱登入 AssetPilot，也會直接看到邀請。七天內有效。'**
  String get uiLedgersInviteBody;

  /// Web path: ui.ledgers.inviteEmail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方的電子郵件'**
  String get uiLedgersInviteEmail;

  /// Web path: ui.ledgers.inviteNeeded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請寫對方的信箱，例如 name@example.com。'**
  String get uiLedgersInviteNeeded;

  /// Web path: ui.ledgers.inviteRole
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方能做什麼'**
  String get uiLedgersInviteRole;

  /// Web path: ui.ledgers.inviteSend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄出邀請'**
  String get uiLedgersInviteSend;

  /// Web path: ui.ledgers.inviteSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請寄給 {email} 了'**
  String uiLedgersInviteSent(Object email);

  /// Web path: ui.ledgers.inviteUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有邀請成功。「等對方加入」裡有這個信箱，就是好了。'**
  String get uiLedgersInviteUnsure;

  /// Web path: ui.ledgers.inviteMailDown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請信寄不出去，對方沒有收到。可能是這個網站還沒有設定寄信，請找管理員。'**
  String get uiLedgersInviteMailDown;

  /// Web path: ui.ledgers.canSee
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加入後，對方看得到這本帳全部的內容，包含以前記的。'**
  String get uiLedgersCanSee;

  /// Web path: ui.ledgers.pending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等對方加入'**
  String get uiLedgersPending;

  /// Web path: ui.ledgers.pendingHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'過期、對方沒有加入的，會在這裡留 30 天。'**
  String get uiLedgersPendingHint;

  /// Web path: ui.ledgers.pendingNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有等待中的邀請'**
  String get uiLedgersPendingNone;

  /// Web path: ui.ledgers.pendingUnread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到邀請'**
  String get uiLedgersPendingUnread;

  /// Web path: ui.ledgers.expires
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{role}・{when} 到期'**
  String uiLedgersExpires(Object role, Object when);

  /// Web path: ui.ledgers.revoke
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收回'**
  String get uiLedgersRevoke;

  /// Web path: ui.ledgers.revokeName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收回給 {email} 的邀請'**
  String uiLedgersRevokeName(Object email);

  /// Web path: ui.ledgers.revokeTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收回這個邀請？'**
  String get uiLedgersRevokeTitle;

  /// Web path: ui.ledgers.revokeEffect
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信裡的連結馬上失效，對方不能用它加入'**
  String get uiLedgersRevokeEffect;

  /// Web path: ui.ledgers.revokeAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'想再邀請，重新寄一次就好'**
  String get uiLedgersRevokeAgain;

  /// Web path: ui.ledgers.revoked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請收回了'**
  String get uiLedgersRevoked;

  /// Web path: ui.ledgers.saveRole
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好權限'**
  String get uiLedgersSaveRole;

  /// Web path: ui.ledgers.roleSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」改成{role}了'**
  String uiLedgersRoleSaved(Object name, Object role);

  /// Web path: ui.ledgers.hand
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把帳本交給這個人'**
  String get uiLedgersHand;

  /// Web path: ui.ledgers.handTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把帳本交給「{name}」？'**
  String uiLedgersHandTitle(Object name);

  /// Web path: ui.ledgers.handThem
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方會變成擁有者，可以邀請和移除成員，包含你'**
  String get uiLedgersHandThem;

  /// Web path: ui.ledgers.handYou
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你會變成「可編輯」，只有對方能再交還給你'**
  String get uiLedgersHandYou;

  /// Web path: ui.ledgers.handKeep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳目不會變'**
  String get uiLedgersHandKeep;

  /// Web path: ui.ledgers.handAction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交給這個人'**
  String get uiLedgersHandAction;

  /// Web path: ui.ledgers.handed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」現在是擁有者'**
  String uiLedgersHanded(Object name);

  /// Web path: ui.ledgers.remove
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除'**
  String get uiLedgersRemove;

  /// Web path: ui.ledgers.removeTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除「{name}」？'**
  String uiLedgersRemoveTitle(Object name);

  /// Web path: ui.ledgers.removeNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方馬上看不到這本帳'**
  String get uiLedgersRemoveNow;

  /// Web path: ui.ledgers.removeKeep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方記過的帳會留在這本帳裡，不會消失'**
  String get uiLedgersRemoveKeep;

  /// Web path: ui.ledgers.removeAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'想再加入，要重新邀請'**
  String get uiLedgersRemoveAgain;

  /// Web path: ui.ledgers.removed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已移除「{name}」'**
  String uiLedgersRemoved(Object name);

  /// Web path: ui.ledgers.leaveTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'離開這本帳'**
  String get uiLedgersLeaveTitle;

  /// Web path: ui.ledgers.leaveHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你記過的帳會留給其他成員。'**
  String get uiLedgersLeaveHint;

  /// Web path: ui.ledgers.leave
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'離開帳本'**
  String get uiLedgersLeave;

  /// Web path: ui.ledgers.leaveAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'離開「{name}」？'**
  String uiLedgersLeaveAsk(Object name);

  /// Web path: ui.ledgers.leaveNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你馬上看不到這本帳，也不能再記帳'**
  String get uiLedgersLeaveNow;

  /// Web path: ui.ledgers.leaveKeep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你記過的帳會留在裡面，其他成員照樣看得到'**
  String get uiLedgersLeaveKeep;

  /// Web path: ui.ledgers.leaveAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'想再加入，要由擁有者重新邀請'**
  String get uiLedgersLeaveAgain;

  /// Web path: ui.ledgers.leaveBack
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接下來會換回你的個人帳本'**
  String get uiLedgersLeaveBack;

  /// Web path: ui.ledgers.left
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你離開「{name}」了'**
  String uiLedgersLeft(Object name);

  /// Web path: ui.ledgers.log
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'操作紀錄'**
  String get uiLedgersLog;

  /// Web path: ui.ledgers.logHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近 {count} 筆，只有擁有者看得到。'**
  String uiLedgersLogHint(Object count);

  /// Web path: ui.ledgers.logNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有紀錄'**
  String get uiLedgersLogNone;

  /// Web path: ui.ledgers.logUnread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到操作紀錄'**
  String get uiLedgersLogUnread;

  /// Web path: ui.ledgers.logFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有成功'**
  String get uiLedgersLogFailed;

  /// Web path: ui.ledgers.logDenied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有權限，已擋下'**
  String get uiLedgersLogDenied;

  /// Web path: ui.ledgers.logSomeone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一位成員'**
  String get uiLedgersLogSomeone;

  /// Web path: ui.ledgers.act.created
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立了帳本'**
  String get uiLedgersActCreated;

  /// Web path: ui.ledgers.act.invited
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請 {email}（{role}）'**
  String uiLedgersActInvited(Object email, Object role);

  /// Web path: ui.ledgers.act.roleChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把「{name}」改成{role}'**
  String uiLedgersActRoleChanged(Object name, Object role);

  /// Web path: ui.ledgers.act.removed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除「{name}」'**
  String uiLedgersActRemoved(Object name);

  /// Web path: ui.ledgers.act.left
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'離開帳本'**
  String get uiLedgersActLeft;

  /// Web path: ui.ledgers.act.handed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把帳本交給「{name}」'**
  String uiLedgersActHanded(Object name);

  /// Web path: ui.ledgers.act.revoked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收回一個邀請'**
  String get uiLedgersActRevoked;

  /// Web path: ui.ledgers.act.accepted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接受邀請，加入帳本'**
  String get uiLedgersActAccepted;

  /// Web path: ui.ledgers.act.recurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動記下固定收支'**
  String get uiLedgersActRecurring;

  /// Web path: ui.ledgers.act.stockRecurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動記下定期定額'**
  String get uiLedgersActStockRecurring;

  /// Web path: ui.ledgers.act.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增{what}'**
  String uiLedgersActAdd(Object what);

  /// Web path: ui.ledgers.act.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'修改{what}'**
  String uiLedgersActEdit(Object what);

  /// Web path: ui.ledgers.act.delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除{what}'**
  String uiLedgersActDelete(Object what);

  /// Web path: ui.ledgers.act.tool
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用 AI 工具改了{what}'**
  String uiLedgersActTool(Object what);

  /// Web path: ui.ledgers.what.transactions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易'**
  String get uiLedgersWhatTransactions;

  /// Web path: ui.ledgers.what.accounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶'**
  String get uiLedgersWhatAccounts;

  /// Web path: ui.ledgers.what.categories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類'**
  String get uiLedgersWhatCategories;

  /// Web path: ui.ledgers.what.tags
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤'**
  String get uiLedgersWhatTags;

  /// Web path: ui.ledgers.what.budgets
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預算'**
  String get uiLedgersWhatBudgets;

  /// Web path: ui.ledgers.what.goals
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標'**
  String get uiLedgersWhatGoals;

  /// Web path: ui.ledgers.what.recurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定收支'**
  String get uiLedgersWhatRecurring;

  /// Web path: ui.ledgers.what.stocks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票'**
  String get uiLedgersWhatStocks;

  /// Web path: ui.ledgers.what.other
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料'**
  String get uiLedgersWhatOther;

  /// Web path: ui.ledgers.join.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有人邀請你一起記帳'**
  String get uiLedgersJoinTitle;

  /// Web path: ui.ledgers.join.body
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加入後，你看得到那本帳的內容。你的個人帳本還是只有你看得到。'**
  String get uiLedgersJoinBody;

  /// Web path: ui.ledgers.join.accept
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加入帳本'**
  String get uiLedgersJoinAccept;

  /// Web path: ui.ledgers.join.goneTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個邀請不能用了'**
  String get uiLedgersJoinGoneTitle;

  /// Web path: ui.ledgers.join.gone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可能已經過期、被收回，或是用過了。請對方再寄一次邀請。'**
  String get uiLedgersJoinGone;

  /// Web path: ui.ledgers.join.wrongTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這封邀請是寄給別的信箱'**
  String get uiLedgersJoinWrongTitle;

  /// Web path: ui.ledgers.join.wrong
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請寄給 {to}，你現在用 {email} 登入。換成那個信箱登入，邀請會自己出現。'**
  String uiLedgersJoinWrong(Object to, Object email);

  /// Web path: ui.ledgers.join.alreadyTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你已經在這本帳裡'**
  String get uiLedgersJoinAlreadyTitle;

  /// Web path: ui.ledgers.join.already
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不用再加入，直接打開就能用。'**
  String get uiLedgersJoinAlready;

  /// Web path: ui.ledgers.join.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有加入。再按一次就好，不會重複加入。'**
  String get uiLedgersJoinUnsure;

  /// Web path: ui.ledgers.join.close
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'知道了'**
  String get uiLedgersJoinClose;

  /// Web path: ui.ledgers.useView
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改看這本'**
  String get uiLedgersUseView;

  /// Web path: ui.ledgers.handHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你會變成「可編輯」，由對方管理成員。'**
  String get uiLedgersHandHint;

  /// Web path: ui.ledgers.leaveHintView
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'離開後就看不到這本帳了。'**
  String get uiLedgersLeaveHintView;

  /// Web path: ui.ledgers.leaveNowView
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你馬上看不到這本帳'**
  String get uiLedgersLeaveNowView;

  /// Web path: ui.ledgers.leaveUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定離開了沒有。清單裡沒有這本帳了，就是已經離開。'**
  String get uiLedgersLeaveUnsure;

  /// Web path: ledger.personal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'個人帳本'**
  String get ledgerPersonal;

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

  /// Web path: ledger.switchTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'切換帳本'**
  String get ledgerSwitchTitle;

  /// Web path: ledger.readOnlyNotice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'此帳本為唯讀，你只能檢視資料。'**
  String get ledgerReadOnlyNotice;

  /// Web path: ledger.noLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到可存取的帳本。'**
  String get ledgerNoLedger;

  /// Web path: ui.reconcile.viewer.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你在這本帳本只能查看'**
  String get uiReconcileViewerTitle;

  /// Web path: ui.reconcile.viewer.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'以前的對帳結果都可以打開看。要對新的一期，請帳本的擁有者匯入明細。'**
  String get uiReconcileViewerHint;

  /// Web path: ui.reconcile.import.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對一份新的明細'**
  String get uiReconcileImportTitle;

  /// Web path: ui.reconcile.import.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從網路銀行下載明細，選好檔案和帳戶，就會列出帳上和銀行差在哪裡。'**
  String get uiReconcileImportHint;

  /// Web path: ui.reconcile.import.file
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'銀行明細檔案'**
  String get uiReconcileImportFile;

  /// Web path: ui.reconcile.import.choose
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇檔案'**
  String get uiReconcileImportChoose;

  /// Web path: ui.reconcile.import.change
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換一個'**
  String get uiReconcileImportChange;

  /// Web path: ui.reconcile.import.account
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'是哪個帳戶的明細'**
  String get uiReconcileImportAccount;

  /// Web path: ui.reconcile.import.allAccounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部帳戶一起比'**
  String get uiReconcileImportAllAccounts;

  /// Web path: ui.reconcile.import.allHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他帳戶的交易也會列成差異，只有一個檔案包含所有帳戶時才適合。'**
  String get uiReconcileImportAllHint;

  /// Web path: ui.reconcile.import.foreignHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'外幣帳戶會用換算後的台幣金額比對，明細寫的是外幣時會對不上。'**
  String get uiReconcileImportForeignHint;

  /// Web path: ui.reconcile.import.accountsFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶清單讀不到，所以還不能開始比對。'**
  String get uiReconcileImportAccountsFailed;

  /// Web path: ui.reconcile.import.needFile
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先選擇銀行明細檔案。'**
  String get uiReconcileImportNeedFile;

  /// Web path: ui.reconcile.import.needAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇這份明細是哪個帳戶的。'**
  String get uiReconcileImportNeedAccount;

  /// Web path: ui.reconcile.import.tooLarge
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個檔案超過 10 MB。下載短一點的期間再試一次。'**
  String get uiReconcileImportTooLarge;

  /// Web path: ui.reconcile.import.tooMany
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這份明細有 {count} 筆，一次最多比對 {max} 筆。回網路銀行分段下載，例如一次下載一個月，再分次比對。'**
  String uiReconcileImportTooMany(Object count, Object max);

  /// Web path: ui.reconcile.import.tooBig
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這份明細送出時有 {size} MB，一次最多 {max} MB。中文在送出時會比原本的檔案大。回網路銀行分段下載，例如一次下載一個月，再分次比對。'**
  String uiReconcileImportTooBig(Object size, Object max);

  /// Web path: ui.reconcile.import.unreadable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個檔案讀不到。確認檔案還在原本的位置，再選一次。'**
  String get uiReconcileImportUnreadable;

  /// Web path: ui.reconcile.import.emptyFile
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個檔案是空的。回網路銀行重新下載一次。'**
  String get uiReconcileImportEmptyFile;

  /// Web path: ui.reconcile.import.ofx
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這種檔案的格式是固定的，不必設定欄位。'**
  String get uiReconcileImportOfx;

  /// Web path: ui.reconcile.import.compare
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始比對'**
  String get uiReconcileImportCompare;

  /// Web path: ui.reconcile.import.working
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在比對…可以離開這一頁，結果會留在下面的歷次對帳。'**
  String get uiReconcileImportWorking;

  /// Web path: ui.reconcile.import.safe
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只會比對，不會改動你的帳。'**
  String get uiReconcileImportSafe;

  /// Web path: ui.reconcile.import.offline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在沒有網路，還沒有送出。連上網路後再試一次。'**
  String get uiReconcileImportOffline;

  /// Web path: ui.reconcile.import.noReply
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有比對完成。你的帳沒有改動，先看下面的歷次對帳，沒有這一份再試一次。'**
  String get uiReconcileImportNoReply;

  /// Web path: ui.reconcile.import.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比對沒有完成，你的帳沒有改動。過一會兒再試一次。'**
  String get uiReconcileImportFailed;

  /// Web path: ui.reconcile.preview.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀到 {count} 筆'**
  String uiReconcilePreviewTitle(Object count);

  /// Web path: ui.reconcile.preview.summary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{range}，存入 {income} 筆、支出 {expense} 筆。前幾筆長這樣：'**
  String uiReconcilePreviewSummary(Object range, Object income, Object expense);

  /// Web path: ui.reconcile.preview.check
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期、加減號或金額不對時，打開下面的「檔案格式」調整。'**
  String get uiReconcilePreviewCheck;

  /// Web path: ui.reconcile.preview.noneTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用這個格式讀不到任何一筆'**
  String get uiReconcilePreviewNoneTitle;

  /// Web path: ui.reconcile.preview.noneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檢查下面的日期欄和金額欄有沒有選對。'**
  String get uiReconcilePreviewNoneHint;

  /// Web path: ui.reconcile.preview.badTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 列看不懂'**
  String uiReconcilePreviewBadTitle(Object count);

  /// Web path: ui.reconcile.preview.badHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多半是最後的合計或說明。確認它們不是交易，才選擇略過。'**
  String get uiReconcilePreviewBadHint;

  /// Web path: ui.reconcile.preview.badDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {line} 列沒有日期：'**
  String uiReconcilePreviewBadDate(Object line);

  /// Web path: ui.reconcile.preview.badAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {line} 列沒有金額：'**
  String uiReconcilePreviewBadAmount(Object line);

  /// Web path: ui.reconcile.preview.badMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 列'**
  String uiReconcilePreviewBadMore(Object count);

  /// Web path: ui.reconcile.preview.skipBad
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'略過這 {count} 列，其他的照樣比對'**
  String uiReconcilePreviewSkipBad(Object count);

  /// Web path: ui.reconcile.preview.openQuote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {line} 列有引號沒有關起來，從那裡開始分不清楚哪裡是下一筆。用試算表打開檔案，重新另存成 CSV 再選一次。'**
  String uiReconcilePreviewOpenQuote(Object line);

  /// Web path: ui.reconcile.preview.badExtra
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {line} 列的格子比標題多：'**
  String uiReconcilePreviewBadExtra(Object line);

  /// Web path: ui.reconcile.format.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案格式'**
  String get uiReconcileFormatTitle;

  /// Web path: ui.reconcile.format.using
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用了「{name}」'**
  String uiReconcileFormatUsing(Object name);

  /// Web path: ui.reconcile.format.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好的格式'**
  String get uiReconcileFormatSaved;

  /// Web path: ui.reconcile.format.template
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'常用格式'**
  String get uiReconcileFormatTemplate;

  /// Web path: ui.reconcile.format.column.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期欄'**
  String get uiReconcileFormatColumnDate;

  /// Web path: ui.reconcile.format.column.description
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'說明欄'**
  String get uiReconcileFormatColumnDescription;

  /// Web path: ui.reconcile.format.column.amount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額欄'**
  String get uiReconcileFormatColumnAmount;

  /// Web path: ui.reconcile.format.column.debit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出金額欄'**
  String get uiReconcileFormatColumnDebit;

  /// Web path: ui.reconcile.format.column.credit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存入金額欄'**
  String get uiReconcileFormatColumnCredit;

  /// Web path: ui.reconcile.format.column.fitid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易識別碼欄'**
  String get uiReconcileFormatColumnFitid;

  /// Web path: ui.reconcile.format.noColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有'**
  String get uiReconcileFormatNoColumn;

  /// Web path: ui.reconcile.format.nth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {number} 欄'**
  String uiReconcileFormatNth(Object number);

  /// Web path: ui.reconcile.format.amountHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額只有一欄就選「金額欄」。支出和存入分成兩欄時，選後面兩個。'**
  String get uiReconcileFormatAmountHint;

  /// Web path: ui.reconcile.format.sign
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額欄的正負'**
  String get uiReconcileFormatSign;

  /// Web path: ui.reconcile.format.signBank
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'負的是支出（銀行帳戶）'**
  String get uiReconcileFormatSignBank;

  /// Web path: ui.reconcile.format.signCard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正的是消費（信用卡）'**
  String get uiReconcileFormatSignCard;

  /// Web path: ui.reconcile.format.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期寫法'**
  String get uiReconcileFormatDate;

  /// Web path: ui.reconcile.format.dateAuto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動判斷'**
  String get uiReconcileFormatDateAuto;

  /// Web path: ui.reconcile.format.delimiter
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分隔符號'**
  String get uiReconcileFormatDelimiter;

  /// Web path: ui.reconcile.format.delimiters.comma
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'逗號（,）'**
  String get uiReconcileFormatDelimitersComma;

  /// Web path: ui.reconcile.format.delimiters.semicolon
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分號（;）'**
  String get uiReconcileFormatDelimitersSemicolon;

  /// Web path: ui.reconcile.format.delimiters.tab
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Tab'**
  String get uiReconcileFormatDelimitersTab;

  /// Web path: ui.reconcile.format.skip
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標題前面有幾列說明'**
  String get uiReconcileFormatSkip;

  /// Web path: ui.reconcile.format.header
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案裡有一列是欄位名稱'**
  String get uiReconcileFormatHeader;

  /// Web path: ui.reconcile.format.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把這個格式存起來'**
  String get uiReconcileFormatName;

  /// Web path: ui.reconcile.format.nameHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如「台新信用卡」。下次選到相同格式的檔案會自動使用，同名的會被取代。'**
  String get uiReconcileFormatNameHint;

  /// Web path: ui.reconcile.format.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好格式'**
  String get uiReconcileFormatSave;

  /// Web path: ui.reconcile.format.savedAs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好格式「{name}」'**
  String uiReconcileFormatSavedAs(Object name);

  /// Web path: ui.reconcile.format.delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這個格式'**
  String get uiReconcileFormatDelete;

  /// Web path: ui.reconcile.format.deleteAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除格式「{name}」？'**
  String uiReconcileFormatDeleteAsk(Object name);

  /// Web path: ui.reconcile.format.deleteHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'以前的對帳結果不受影響。下次遇到這種檔案會改成自動判斷。'**
  String get uiReconcileFormatDeleteHint;

  /// Web path: ui.reconcile.format.deleteYes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除'**
  String get uiReconcileFormatDeleteYes;

  /// Web path: ui.reconcile.format.deleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除格式「{name}」'**
  String uiReconcileFormatDeleted(Object name);

  /// Web path: ui.reconcile.format.needName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先幫這個格式取個名字。'**
  String get uiReconcileFormatNeedName;

  /// Web path: ui.reconcile.format.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網路中斷，不確定有沒有存好。看一下「存好的格式」，沒有的話再試一次。'**
  String get uiReconcileFormatUnsure;

  /// Web path: ui.reconcile.format.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好的格式讀不到，仍然可以自己選欄位。'**
  String get uiReconcileFormatLoadFailed;

  /// Web path: ui.reconcile.format.missingDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還不知道哪一欄是日期，請選一欄。'**
  String get uiReconcileFormatMissingDate;

  /// Web path: ui.reconcile.format.missingAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還不知道哪一欄是金額，請選一欄。'**
  String get uiReconcileFormatMissingAmount;

  /// Web path: ui.reconcile.format.conflictingAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「金額欄」和「支出、存入金額欄」只能選一種。'**
  String get uiReconcileFormatConflictingAmount;

  /// Web path: ui.reconcile.format.missingColumn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個檔案沒有「{name}」這一欄，請重新選擇。'**
  String uiReconcileFormatMissingColumn(Object name);

  /// Web path: ui.reconcile.history.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'歷次對帳'**
  String get uiReconcileHistoryTitle;

  /// Web path: ui.reconcile.history.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有對過帳'**
  String get uiReconcileHistoryEmpty;

  /// Web path: ui.reconcile.history.emptyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對過的每一次都會留在這裡，可以重新打開。'**
  String get uiReconcileHistoryEmptyHint;

  /// Web path: ui.reconcile.history.noName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有檔名'**
  String get uiReconcileHistoryNoName;

  /// Web path: ui.reconcile.history.when
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{time} 比對'**
  String uiReconcileHistoryWhen(Object time);

  /// Web path: ui.reconcile.history.period
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'明細 {range}'**
  String uiReconcileHistoryPeriod(Object range);

  /// Web path: ui.reconcile.history.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆差異'**
  String uiReconcileHistoryCount(Object count);

  /// Web path: ui.reconcile.history.same
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完全一致'**
  String get uiReconcileHistorySame;

  /// Web path: ui.reconcile.history.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已完成'**
  String get uiReconcileHistoryDone;

  /// Web path: ui.reconcile.result.gone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到這次對帳，可能在別的帳本，或已經刪除。'**
  String get uiReconcileResultGone;

  /// Web path: ui.reconcile.result.same
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上和銀行完全一致'**
  String get uiReconcileResultSame;

  /// Web path: ui.reconcile.result.less
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上比銀行少 {amount} 元'**
  String uiReconcileResultLess(Object amount);

  /// Web path: ui.reconcile.result.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上比銀行多 {amount} 元'**
  String uiReconcileResultMore(Object amount);

  /// Web path: ui.reconcile.result.evenBut
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總數一樣，但有 {count} 筆對不起來'**
  String uiReconcileResultEvenBut(Object count);

  /// Web path: ui.reconcile.result.settled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對好了，帳上和銀行一樣'**
  String get uiReconcileResultSettled;

  /// Web path: ui.reconcile.result.known
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其中 {count} 筆你看過，標示沒問題。'**
  String uiReconcileResultKnown(Object count);

  /// Web path: ui.reconcile.result.progress
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'處理了 {handled}／{total} 筆'**
  String uiReconcileResultProgress(Object handled, Object total);

  /// Web path: ui.reconcile.result.finish
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完成對帳'**
  String get uiReconcileResultFinish;

  /// Web path: ui.reconcile.result.finished
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一期對完了'**
  String get uiReconcileResultFinished;

  /// Web path: ui.reconcile.result.finishedToast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完成對帳'**
  String get uiReconcileResultFinishedToast;

  /// Web path: ui.reconcile.result.device
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'處理到哪裡只記在這台裝置。補記或改過帳以後，重新匯入同一份明細可以再核對一次。'**
  String get uiReconcileResultDevice;

  /// Web path: ui.reconcile.result.matched
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對上了 {count} 筆'**
  String uiReconcileResultMatched(Object count);

  /// Web path: ui.reconcile.result.matchedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'明細有 {statement} 筆，帳上同一段期間有 {ledger} 筆。對上的不必再看。'**
  String uiReconcileResultMatchedHint(Object statement, Object ledger);

  /// Web path: ui.reconcile.result.skippedTypes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'明細裡不是收支的紀錄沒有比對：{detail}'**
  String uiReconcileResultSkippedTypes(Object detail);

  /// Web path: ui.reconcile.result.outside
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'明細期間以外的 {count} 筆，不算差異'**
  String uiReconcileResultOutside(Object count);

  /// Web path: ui.reconcile.result.outsideHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比對時會前後多看幾天，找晚入帳的交易。這幾筆的日期不在明細裡，所以對不到。'**
  String get uiReconcileResultOutsideHint;

  /// Web path: ui.reconcile.group.statement_only
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'銀行有、帳上沒有（{count}）'**
  String uiReconcileGroupStatement_only(Object count);

  /// Web path: ui.reconcile.group.statement_only_hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多半是忘了記。確認後補記一筆。'**
  String get uiReconcileGroupStatement_only_hint;

  /// Web path: ui.reconcile.group.ledger_only
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上有、銀行沒有（{count}）'**
  String uiReconcileGroupLedger_only(Object count);

  /// Web path: ui.reconcile.group.ledger_only_hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可能還沒入帳、記了兩次，或選錯帳戶。'**
  String get uiReconcileGroupLedger_only_hint;

  /// Web path: ui.reconcile.group.amount_mismatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額不一樣（{count}）'**
  String uiReconcileGroupAmount_mismatch(Object count);

  /// Web path: ui.reconcile.group.amount_mismatch_hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同一天、同方向，看起來是同一筆，但金額不同。'**
  String get uiReconcileGroupAmount_mismatch_hint;

  /// Web path: ui.reconcile.group.none_hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這邊沒有差異。'**
  String get uiReconcileGroupNone_hint;

  /// Web path: ui.reconcile.item.noText
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有說明'**
  String get uiReconcileItemNoText;

  /// Web path: ui.reconcile.item.line
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'明細第 {line} 列'**
  String uiReconcileItemLine(Object line);

  /// Web path: ui.reconcile.item.inLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上寫「{text}」'**
  String uiReconcileItemInLedger(Object text);

  /// Web path: ui.reconcile.item.bank
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'銀行'**
  String get uiReconcileItemBank;

  /// Web path: ui.reconcile.item.ledger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上'**
  String get uiReconcileItemLedger;

  /// Web path: ui.reconcile.item.off
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'差額'**
  String get uiReconcileItemOff;

  /// Web path: ui.reconcile.item.offLess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上少 {amount}'**
  String uiReconcileItemOffLess(Object amount);

  /// Web path: ui.reconcile.item.offMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上多 {amount}'**
  String uiReconcileItemOffMore(Object amount);

  /// Web path: ui.reconcile.item.likely
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額剛好等於差額，先看這一筆'**
  String get uiReconcileItemLikely;

  /// Web path: ui.reconcile.item.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補記這一筆'**
  String get uiReconcileItemAdd;

  /// Web path: ui.reconcile.item.addOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補記這一筆：{name}'**
  String uiReconcileItemAddOf(Object name);

  /// Web path: ui.reconcile.item.open
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看這一筆'**
  String get uiReconcileItemOpen;

  /// Web path: ui.reconcile.item.openOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看這一筆：{name}'**
  String uiReconcileItemOpenOf(Object name);

  /// Web path: ui.reconcile.item.fix
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去改這一筆'**
  String get uiReconcileItemFix;

  /// Web path: ui.reconcile.item.fixOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去改這一筆：{name}'**
  String uiReconcileItemFixOf(Object name);

  /// Web path: ui.reconcile.item.mark
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標示沒問題'**
  String get uiReconcileItemMark;

  /// Web path: ui.reconcile.item.markOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標示沒問題：{name}'**
  String uiReconcileItemMarkOf(Object name);

  /// Web path: ui.reconcile.item.unmark
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'取消標示'**
  String get uiReconcileItemUnmark;

  /// Web path: ui.reconcile.item.unmarkOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'取消標示：{name}'**
  String uiReconcileItemUnmarkOf(Object name);

  /// Web path: ui.reconcile.item.added
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已補記'**
  String get uiReconcileItemAdded;

  /// Web path: ui.reconcile.item.bookedOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上記的是 {amount}，和銀行差 {off}，重新匯入時還是會列出來。'**
  String uiReconcileItemBookedOff(Object amount, Object off);

  /// Web path: ui.reconcile.item.bookedForeign
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上記的是 {amount}。對帳用換算後的台幣比，重新匯入時還是會列出來。'**
  String uiReconcileItemBookedForeign(Object amount);

  /// Web path: ui.reconcile.item.fixed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳上已經改好'**
  String get uiReconcileItemFixed;

  /// Web path: ui.reconcile.item.known
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看過，沒問題'**
  String get uiReconcileItemKnown;

  /// Web path: ui.reconcile.item.shown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先列出 {count} 筆，共 {total} 筆'**
  String uiReconcileItemShown(Object count, Object total);

  /// Web path: ui.reconcile.item.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再看 50 筆'**
  String get uiReconcileItemMore;

  /// Web path: ui.reconcile.add.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補記一筆支出'**
  String get uiReconcileAddExpense;

  /// Web path: ui.reconcile.add.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補記一筆收入'**
  String get uiReconcileAddIncome;

  /// Web path: ui.reconcile.add.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額照銀行明細，存好後會加進帳上。'**
  String get uiReconcileAddHint;

  /// Web path: ui.reconcile.add.currency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆錢的幣別'**
  String get uiReconcileAddCurrency;

  /// Web path: ui.reconcile.add.pickCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇'**
  String get uiReconcileAddPickCurrency;

  /// Web path: ui.reconcile.add.currencyUnknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從明細看不出是哪一種錢，請照銀行的明細選。'**
  String get uiReconcileAddCurrencyUnknown;

  /// Web path: ui.reconcile.add.needCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先選這筆錢的幣別。'**
  String get uiReconcileAddNeedCurrency;

  /// Web path: ui.reconcile.add.needRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填匯率，要大於 0。'**
  String get uiReconcileAddNeedRate;

  /// Web path: ui.reconcile.add.foreign
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳用換算後的台幣比，這一筆記好以後重新匯入，還是會列出來。'**
  String get uiReconcileAddForeign;

  /// Web path: ui.reconcile.add.rounded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'台幣帳只記整數，這一筆會記成 {amount}，和銀行差 {off}。'**
  String uiReconcileAddRounded(Object amount, Object off);

  /// Web path: ui.reconcile.add.tooSmall
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'台幣帳只記整數，這一筆不到 0.5 元，記不進去。可以關掉以後按「標示沒問題」。'**
  String get uiReconcileAddTooSmall;

  /// Web path: ui.reconcile.add.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get uiReconcileAddDate;

  /// Web path: ui.reconcile.add.note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備註'**
  String get uiReconcileAddNote;

  /// Web path: ui.reconcile.add.category
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類'**
  String get uiReconcileAddCategory;

  /// Web path: ui.reconcile.add.noCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先不分類'**
  String get uiReconcileAddNoCategory;

  /// Web path: ui.reconcile.add.account
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶'**
  String get uiReconcileAddAccount;

  /// Web path: ui.reconcile.add.noAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先不選帳戶'**
  String get uiReconcileAddNoAccount;

  /// Web path: ui.reconcile.add.accountHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有選帳戶的話，下次對這個帳戶時還是對不到。'**
  String get uiReconcileAddAccountHint;

  /// Web path: ui.reconcile.add.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好'**
  String get uiReconcileAddSave;

  /// Web path: ui.reconcile.add.otherLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你已經換到另一本帳本。換回原本的帳本再存。'**
  String get uiReconcileAddOtherLedger;

  /// Web path: ui.reconcile.add.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網路中斷，不確定有沒有存好。再按一次「存好」，不會記成兩筆。'**
  String get uiReconcileAddUnsure;

  /// Web path: ui.reconcile.add.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補記「{name}」{amount}'**
  String uiReconcileAddDone(Object name, Object amount);

  /// Web path: ui.reconcile.add.undone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已復原，這一筆還沒補記'**
  String get uiReconcileAddUndone;

  /// Web path: ui.appReconcile.fileHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'CSV、TXT、OFX、QFX 都可以，最大 10 MB。'**
  String get uiAppReconcileFileHint;

  /// Web path: ui.appReconcile.garbled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 個字讀不出來，會顯示成 �。說明看不懂時，請回網路銀行重新下載，或用試算表另存成 CSV（UTF-8）再選一次。'**
  String uiAppReconcileGarbled(Object count);

  /// Web path: ui.appReconcile.result
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對帳結果'**
  String get uiAppReconcileResult;

  /// Web path: ui.appReconcile.addPending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次沒收到回應，不確定有沒有記好。再按一次「補記這一筆」就會確認，不會記成兩筆。'**
  String get uiAppReconcileAddPending;

  /// Web path: ui.reconcile.add.exists
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一筆之前已經補記過，沒有再記一次，帳上的內容也沒有改。'**
  String get uiReconcileAddExists;

  /// Web path: features.reconciliation.messages.rowError
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {line} 列：{reason}'**
  String featuresReconciliationMessagesRowError(Object line, Object reason);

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

  /// Web path: ui.reports.view.heatmap
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'熱力圖'**
  String get uiReportsViewHeatmap;

  /// Web path: ui.reports.period.label
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期間'**
  String get uiReportsPeriodLabel;

  /// Web path: ui.reports.period.thisMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月'**
  String get uiReportsPeriodThisMonth;

  /// Web path: ui.reports.period.lastMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上月'**
  String get uiReportsPeriodLastMonth;

  /// Web path: ui.reports.period.last3
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 3 個月'**
  String get uiReportsPeriodLast3;

  /// Web path: ui.reports.period.last6
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 6 個月'**
  String get uiReportsPeriodLast6;

  /// Web path: ui.reports.period.thisYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年'**
  String get uiReportsPeriodThisYear;

  /// Web path: ui.reports.period.custom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自訂'**
  String get uiReportsPeriodCustom;

  /// Web path: ui.reports.previous
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看前一段期間'**
  String get uiReportsPrevious;

  /// Web path: ui.reports.next
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看後一段期間'**
  String get uiReportsNext;

  /// Web path: ui.reports.when.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月'**
  String uiReportsWhenMonth(Object month);

  /// Web path: ui.reports.when.monthOfYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年 {month} 月'**
  String uiReportsWhenMonthOfYear(Object year, Object month);

  /// Web path: ui.reports.when.last3
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 3 個月'**
  String get uiReportsWhenLast3;

  /// Web path: ui.reports.when.last6
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 6 個月'**
  String get uiReportsWhenLast6;

  /// Web path: ui.reports.when.thisYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年'**
  String get uiReportsWhenThisYear;

  /// Web path: ui.reports.when.year
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年'**
  String uiReportsWhenYear(Object year);

  /// Web path: ui.reports.when.day
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month}/{day}'**
  String uiReportsWhenDay(Object month, Object day);

  /// Web path: ui.reports.when.dayOfYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year}/{month}/{day}'**
  String uiReportsWhenDayOfYear(Object year, Object month, Object day);

  /// Web path: ui.reports.than.lastMonthSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上月同期'**
  String get uiReportsThanLastMonthSame;

  /// Web path: ui.reports.than.lastMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上個月'**
  String get uiReportsThanLastMonth;

  /// Web path: ui.reports.than.monthSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月同期'**
  String uiReportsThanMonthSame(Object month);

  /// Web path: ui.reports.than.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月'**
  String uiReportsThanMonth(Object month);

  /// Web path: ui.reports.than.lastYearSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去年同期'**
  String get uiReportsThanLastYearSame;

  /// Web path: ui.reports.than.yearSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年同期'**
  String uiReportsThanYearSame(Object year);

  /// Web path: ui.reports.than.year
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年'**
  String uiReportsThanYear(Object year);

  /// Web path: ui.reports.than.months
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前 {count} 個月'**
  String uiReportsThanMonths(Object count);

  /// Web path: ui.reports.than.monthsSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前 {count} 個月同期'**
  String uiReportsThanMonthsSame(Object count);

  /// Web path: ui.reports.than.days
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前 {count} 天'**
  String uiReportsThanDays(Object count);

  /// Web path: ui.reports.total.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{when}花了'**
  String uiReportsTotalExpense(Object when);

  /// Web path: ui.reports.total.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{when}收入'**
  String uiReportsTotalIncome(Object when);

  /// Web path: ui.reports.change.expenseMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比{than}多花 {amount}'**
  String uiReportsChangeExpenseMore(Object than, Object amount);

  /// Web path: ui.reports.change.expenseLess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比{than}少花 {amount}'**
  String uiReportsChangeExpenseLess(Object than, Object amount);

  /// Web path: ui.reports.change.incomeMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比{than}多收 {amount}'**
  String uiReportsChangeIncomeMore(Object than, Object amount);

  /// Web path: ui.reports.change.incomeLess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比{than}少收 {amount}'**
  String uiReportsChangeIncomeLess(Object than, Object amount);

  /// Web path: ui.reports.change.same
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和{than}一樣'**
  String uiReportsChangeSame(Object than);

  /// Web path: ui.reports.mainly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'，主要是{name}'**
  String uiReportsMainly(Object name);

  /// Web path: ui.reports.nothingBefore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前一段期間沒有紀錄，還不能比較'**
  String get uiReportsNothingBefore;

  /// Web path: ui.reports.basis
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用 {now} 和 {before} 比'**
  String uiReportsBasis(Object now, Object before);

  /// Web path: ui.reports.none.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間沒有支出'**
  String get uiReportsNoneExpense;

  /// Web path: ui.reports.none.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間沒有收入'**
  String get uiReportsNoneIncome;

  /// Web path: ui.reports.noneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換一段期間看看，或記下第一筆。'**
  String get uiReportsNoneHint;

  /// Web path: ui.reports.average.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平均每天花'**
  String get uiReportsAverageExpense;

  /// Web path: ui.reports.average.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平均每天'**
  String get uiReportsAverageIncome;

  /// Web path: ui.reports.days.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有花錢的日子'**
  String get uiReportsDaysExpense;

  /// Web path: ui.reports.days.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有收入的日子'**
  String get uiReportsDaysIncome;

  /// Web path: ui.reports.dayCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 天'**
  String uiReportsDayCount(Object count);

  /// Web path: ui.reports.trend.expenseDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每天花多少'**
  String get uiReportsTrendExpenseDay;

  /// Web path: ui.reports.trend.expenseMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月花多少'**
  String get uiReportsTrendExpenseMonth;

  /// Web path: ui.reports.trend.incomeDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每天收入多少'**
  String get uiReportsTrendIncomeDay;

  /// Web path: ui.reports.trend.incomeMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月收入多少'**
  String get uiReportsTrendIncomeMonth;

  /// Web path: ui.reports.grain.day
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每日'**
  String get uiReportsGrainDay;

  /// Web path: ui.reports.grain.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月'**
  String get uiReportsGrainMonth;

  /// Web path: ui.reports.most
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最多的是'**
  String get uiReportsMost;

  /// Web path: ui.reports.seeMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看這個月'**
  String get uiReportsSeeMonth;

  /// Web path: ui.reports.oneMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間只有一個月。選長一點，才看得出每月的變化。'**
  String get uiReportsOneMonth;

  /// Web path: ui.reports.seeLonger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看近 6 個月'**
  String get uiReportsSeeLonger;

  /// Web path: ui.reports.incomeTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'錢從哪裡來'**
  String get uiReportsIncomeTitle;

  /// Web path: ui.reports.direct
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只記在{name}的'**
  String uiReportsDirect(Object name);

  /// Web path: ui.reports.seeAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看{name}的全部交易'**
  String uiReportsSeeAll(Object name);

  /// Web path: ui.reports.new
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{than}沒有'**
  String uiReportsNew(Object than);

  /// Web path: ui.reports.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多 {amount}'**
  String uiReportsMore(Object amount);

  /// Web path: ui.reports.less
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'少 {amount}'**
  String uiReportsLess(Object amount);

  /// Web path: ui.reports.movesTitle.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和{than}比，差在哪裡'**
  String uiReportsMovesTitleExpense(Object than);

  /// Web path: ui.reports.movesTitle.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和{than}比，差在哪裡'**
  String uiReportsMovesTitleIncome(Object than);

  /// Web path: ui.reports.currencyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額用帳本的匯率換算，只影響這一頁。'**
  String get uiReportsCurrencyHint;

  /// Web path: ui.reports.inCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'以 {currency} 計算。'**
  String uiReportsInCurrency(Object currency);

  /// Web path: ui.reports.schedule
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'定期寄送報表'**
  String get uiReportsSchedule;

  /// Web path: ui.reports.noRate.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有 {currency} 的匯率'**
  String uiReportsNoRateTitle(Object currency);

  /// Web path: ui.reports.noRate.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你的資料都還在，只是算不出這種幣別的金額。到帳戶頁設定匯率，或先用台幣看。'**
  String get uiReportsNoRateHint;

  /// Web path: ui.reports.noRate.viewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你的資料都還在，只是算不出這種幣別的金額。先用台幣看，或請帳本的擁有者設定匯率。'**
  String get uiReportsNoRateViewer;

  /// Web path: ui.reports.noRate.useTwd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用台幣看'**
  String get uiReportsNoRateUseTwd;

  /// Web path: ui.reports.noRate.setRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去設定匯率'**
  String get uiReportsNoRateSetRate;

  /// Web path: ui.reports.heatmap.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每天花多少'**
  String get uiReportsHeatmapExpense;

  /// Web path: ui.reports.heatmap.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每天收入多少'**
  String get uiReportsHeatmapIncome;

  /// Web path: ui.appReports.customHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自己選開始和結束的日子'**
  String get uiAppReportsCustomHint;

  /// Web path: ui.appReports.customDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看這段期間'**
  String get uiAppReportsCustomDone;

  /// Web path: ui.appReports.tapMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'點一個月看金額，再點一次看明細'**
  String get uiAppReportsTapMonth;

  /// Web path: ui.appReports.noneRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換一段期間看看。'**
  String get uiAppReportsNoneRead;

  /// Web path: ui.appReports.scheduleHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每天、每週或每月寄到你的信箱'**
  String get uiAppReportsScheduleHint;

  /// Web path: ui.app.reports.heatmap
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'熱力圖'**
  String get uiAppReportsHeatmap;

  /// Web path: ui.app.reports.heatmapHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用深淺看一整年哪幾天花得多、哪幾天有收入'**
  String get uiAppReportsHeatmapHint;

  /// Web path: ui.appReports.board
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'年度月表'**
  String get uiAppReportsBoard;

  /// Web path: ui.appReports.boardHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年每個月的收支、資產與負債'**
  String get uiAppReportsBoardHint;

  /// Web path: ui.appSend.to
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄到 {email}'**
  String uiAppSendTo(Object email);

  /// Web path: ui.appSend.toYou
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄到你登入用的信箱'**
  String get uiAppSendToYou;

  /// Web path: ui.appSend.private
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這些設定只有你和網站管理員看得到，帳本的其他成員看不到，也不會收到信。'**
  String get uiAppSendPrivate;

  /// Web path: ui.appSend.when
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間到了就會寄出，不用打開 App。'**
  String get uiAppSendWhen;

  /// Web path: ui.appSend.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增寄送'**
  String get uiAppSendAdd;

  /// Web path: ui.appSend.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'修改寄送'**
  String get uiAppSendEdit;

  /// Web path: ui.appSend.change
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'修改'**
  String get uiAppSendChange;

  /// Web path: ui.appSend.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有定期寄送'**
  String get uiAppSendEmpty;

  /// Web path: ui.appSend.emptyBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選一個開始，之後都可以改。'**
  String get uiAppSendEmptyBody;

  /// Web path: ui.appSend.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每天 {time}'**
  String uiAppSendDaily(Object time);

  /// Web path: ui.appSend.weekly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每{weekday} {time}'**
  String uiAppSendWeekly(Object weekday, Object time);

  /// Web path: ui.appSend.monthly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月 {day} 日 {time}'**
  String uiAppSendMonthly(Object day, Object time);

  /// Web path: ui.appSend.monthEnd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月最後一天 {time}'**
  String uiAppSendMonthEnd(Object time);

  /// Web path: ui.appSend.dailyWhat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄前一天的收支'**
  String get uiAppSendDailyWhat;

  /// Web path: ui.appSend.weeklyWhat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄前 7 天的收支，和再前 7 天比'**
  String get uiAppSendWeeklyWhat;

  /// Web path: ui.appSend.monthlyWhat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄上個月的收支，和再前一個月比'**
  String get uiAppSendMonthlyWhat;

  /// Web path: ui.appSend.howOften
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多久寄一次'**
  String get uiAppSendHowOften;

  /// Web path: ui.appSend.ledger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'哪一本帳'**
  String get uiAppSendLedger;

  /// Web path: ui.appSend.ledgerLost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這本帳你現在只能查看或已經離開，選另一本才能寄'**
  String get uiAppSendLedgerLost;

  /// Web path: ui.appSend.day
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'哪一天'**
  String get uiAppSendDay;

  /// Web path: ui.appSend.time
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幾點'**
  String get uiAppSendTime;

  /// Web path: ui.appSend.timeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照你帳號設定的時區'**
  String get uiAppSendTimeHint;

  /// Web path: ui.appSend.on
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開啟寄送'**
  String get uiAppSendOn;

  /// Web path: ui.appSend.onHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關掉後設定會留著，但不會寄'**
  String get uiAppSendOnHint;

  /// Web path: ui.appSend.stateOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會寄'**
  String get uiAppSendStateOn;

  /// Web path: ui.appSend.stateOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先不寄'**
  String get uiAppSendStateOff;

  /// Web path: ui.appSend.last
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次寄出 {time}'**
  String uiAppSendLast(Object time);

  /// Web path: ui.appSend.never
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒寄過'**
  String get uiAppSendNever;

  /// Web path: ui.appSend.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次沒有寄成：{reason}'**
  String uiAppSendFailed(Object reason);

  /// Web path: ui.appSend.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好了，{when} 寄出'**
  String uiAppSendSaved(Object when);

  /// Web path: ui.appSend.savedOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好了，目前不會寄'**
  String get uiAppSendSavedOff;

  /// Web path: ui.appSend.turnedOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開啟了，{when} 寄出'**
  String uiAppSendTurnedOn(Object when);

  /// Web path: ui.appSend.turnedOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關掉了，不會再寄'**
  String get uiAppSendTurnedOff;

  /// Web path: ui.appSend.notChanged
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有改成功，再試一次'**
  String get uiAppSendNotChanged;

  /// Web path: ui.appSend.delete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除「{when}」的寄送？'**
  String uiAppSendDelete(Object when);

  /// Web path: ui.appSend.deleteBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後不會再寄，帳目不會變'**
  String get uiAppSendDeleteBody;

  /// Web path: ui.appSend.deleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除了，不會再寄'**
  String get uiAppSendDeleted;

  /// Web path: ui.appSend.test
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄一封測試信'**
  String get uiAppSendTest;

  /// Web path: ui.appSend.testTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在寄一封到 {email}？'**
  String uiAppSendTestTo(Object email);

  /// Web path: ui.appSend.testToYou
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在寄一封到你的信箱？'**
  String get uiAppSendTestToYou;

  /// Web path: ui.appSend.testBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'內容和平常寄的一樣。寄出後，今天不會再自動寄。'**
  String get uiAppSendTestBody;

  /// Web path: ui.appSend.testMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'內容和平常寄的一樣。這一封就算這個月的月報，這個月不會再寄。'**
  String get uiAppSendTestMonth;

  /// Web path: ui.appSend.testGo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄出'**
  String get uiAppSendTestGo;

  /// Web path: ui.appSend.testDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄出了。沒看到的話，找一下垃圾信匣'**
  String get uiAppSendTestDone;

  /// Web path: ui.appSend.testBusy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在寄，過一下再看信箱'**
  String get uiAppSendTestBusy;

  /// Web path: ui.appSend.testFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有寄出：{reason}'**
  String uiAppSendTestFailed(Object reason);

  /// Web path: ui.appSend.testNoMail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個網站還沒有設定寄信服務'**
  String get uiAppSendTestNoMail;

  /// Web path: ui.appSend.testUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有收到回應，不確定有沒有寄出。先看信箱，再決定要不要重寄'**
  String get uiAppSendTestUnsure;

  /// Web path: ui.appSend.testAdmin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'想先看看信的樣子，可以請網站管理員寄一封測試信。'**
  String get uiAppSendTestAdmin;

  /// Web path: ui.appSettings.devices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 台裝置登入中'**
  String uiAppSettingsDevices(Object count);

  /// Web path: ui.appSettings.mailHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到了時間，把收支報表寄到你的信箱'**
  String get uiAppSettingsMailHint;

  /// Web path: ui.appSettings.mailNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有寄送'**
  String get uiAppSettingsMailNone;

  /// Web path: ui.appSettings.mailCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 份寄送中'**
  String uiAppSettingsMailCount(Object count);

  /// Web path: ui.app.settings.push
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手機通知'**
  String get uiAppSettingsPush;

  /// Web path: ui.app.settings.pushHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳單、預算和股利有消息時，通知這支手機'**
  String get uiAppSettingsPushHint;

  /// Web path: ui.app.push.phone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這支手機'**
  String get uiAppPushPhone;

  /// Web path: ui.app.push.switch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在這支手機通知我'**
  String get uiAppPushSwitch;

  /// Web path: ui.app.push.switchHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳單、預算、股利和共用帳本有消息時會跳出來，不會寫出金額。'**
  String get uiAppPushSwitchHint;

  /// Web path: ui.app.push.notAsked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有按「允許」，所以沒有打開。'**
  String get uiAppPushNotAsked;

  /// Web path: ui.app.push.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有打開：{reason}'**
  String uiAppPushFailed(Object reason);

  /// Web path: ui.app.push.turnedOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這支手機會通知你'**
  String get uiAppPushTurnedOn;

  /// Web path: ui.app.push.turnedOff
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這支手機不再通知'**
  String get uiAppPushTurnedOff;

  /// Web path: ui.app.push.testSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'傳出去了，看看有沒有跳出來'**
  String get uiAppPushTestSent;

  /// Web path: ui.app.push.testUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有傳出去。看看手機有沒有跳出通知。'**
  String get uiAppPushTestUnsure;

  /// Web path: ui.app.push.closed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前無法在這支手機開啟推播。你仍可在 App 內查看提醒。'**
  String get uiAppPushClosed;

  /// Web path: ui.app.push.closedShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫時無法使用'**
  String get uiAppPushClosedShort;

  /// Web path: ui.app.push.blocked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手機擋住了 AssetPilot 的通知。到系統設定打開「允許通知」，再回到這裡。'**
  String get uiAppPushBlocked;

  /// Web path: ui.app.push.blockedShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'被手機擋住'**
  String get uiAppPushBlockedShort;

  /// Web path: ui.app.push.openSettings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'打開系統設定'**
  String get uiAppPushOpenSettings;

  /// Web path: ui.app.push.ledgerStuck
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有換到「{name}」，所以沒有打開通知的頁面'**
  String uiAppPushLedgerStuck(Object name);

  /// Web path: ui.app.push.kindsHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和網頁版共用，每一台打開通知的裝置都會收到。'**
  String get uiAppPushKindsHint;

  /// Web path: ui.app.push.phoneName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'AssetPilot App（{system}）'**
  String uiAppPushPhoneName(Object system);

  /// Web path: ui.app.push.removeAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'想再收到，打開「在這支手機通知我」就好'**
  String get uiAppPushRemoveAgain;

  /// Web path: ui.app.push.otherPhones
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'別支手機的 App 不會列在這裡。不想讓它收到通知，到「帳號與安全」把那支手機登出。'**
  String get uiAppPushOtherPhones;

  /// Web path: ui.app.push.webClosed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前無法開啟瀏覽器通知。'**
  String get uiAppPushWebClosed;

  /// Web path: ui.app.push.testWeb
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'傳送測試通知到瀏覽器'**
  String get uiAppPushTestWeb;

  /// Web path: ui.app.push.testWebHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'測試通知只會傳到上面的瀏覽器，不會傳到手機 App。'**
  String get uiAppPushTestWebHint;

  /// Web path: ui.app.push.testNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有裝置收得到通知，可能已經被拿掉了。先打開通知，再試一次。'**
  String get uiAppPushTestNone;

  /// Web path: ui.appSettings.captureHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把刷卡通知變成等你確認的草稿'**
  String get uiAppSettingsCaptureHint;

  /// Web path: ui.appSettings.widget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'桌面小工具隱藏金額'**
  String get uiAppSettingsWidget;

  /// Web path: ui.appSettings.widgetHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和 App 裡的隱藏金額分開設定'**
  String get uiAppSettingsWidgetHint;

  /// Web path: ui.appSettings.versionHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在是哪一版、更新了什麼'**
  String get uiAppSettingsVersionHint;

  /// Web path: ui.appSettings.reauth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'為了安全，要先確認是你本人。請重新登入，五分鐘內回到這裡再做一次。這次什麼都還沒有改。'**
  String get uiAppSettingsReauth;

  /// Web path: ui.appConfirm.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先確認是你本人'**
  String get uiAppConfirmTitle;

  /// Web path: ui.appCodes.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存成檔案'**
  String get uiAppCodesSave;

  /// Web path: ui.appCodes.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已存成檔案'**
  String get uiAppCodesSaved;

  /// Web path: ui.appCodes.copyFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有複製成功，請改存成檔案，或自己抄下來。'**
  String get uiAppCodesCopyFailed;

  /// Web path: ui.appCodes.wait
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒複製也沒存成檔案。關掉後就看不到了，已經抄下來了嗎？'**
  String get uiAppCodesWait;

  /// Web path: ui.appLinkGoogle.why
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定後可以用這個 Google 帳號登入。會打開 Google 的頁面，選好帳號後回到這裡。'**
  String get uiAppLinkGoogleWhy;

  /// Web path: ui.appLinkGoogle.go
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇 Google 帳號'**
  String get uiAppLinkGoogleGo;

  /// Web path: ui.appLinkGoogle.wait
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請在瀏覽器選好 Google 帳號，完成後會回到這裡。瀏覽器已經關掉的話，按「取消」再選一次。'**
  String get uiAppLinkGoogleWait;

  /// Web path: ui.appConfirm.why
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這件事很重要，要先確認是你本人。會打開瀏覽器，請登入同一個帳號，完成後回到這裡繼續。這一頁的內容都會留著。'**
  String get uiAppConfirmWhy;

  /// Web path: ui.appConfirm.google
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用 Google 確認'**
  String get uiAppConfirmGoogle;

  /// Web path: ui.appConfirm.waitClosed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'瀏覽器已經關掉的話，按「取消」再確認一次。'**
  String get uiAppConfirmWaitClosed;

  /// Web path: ui.appConfirm.otherTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛才登入的是另一個帳號'**
  String get uiAppConfirmOtherTitle;

  /// Web path: ui.appConfirm.otherHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'App 裡還是原本的帳號，什麼都沒有改。請改用 {email} 這個帳號再確認一次。'**
  String uiAppConfirmOtherHint(Object email);

  /// Web path: ui.appConfirm.passkeyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可能是取消了，或等超過五分鐘。什麼都沒有改，再確認一次就可以。'**
  String get uiAppConfirmPasskeyHint;

  /// Web path: ui.appConfirm.unread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還不能確認身分'**
  String get uiAppConfirmUnread;

  /// Web path: ui.appSettings.openWeb
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'打開瀏覽器'**
  String get uiAppSettingsOpenWeb;

  /// Web path: ui.appSettings.passkeyWeb
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這件事要在瀏覽器裡做，會先離開 App。登入後按「新增 Passkey」，再用指紋、臉部或螢幕鎖確認。做完回到 App 就看得到。'**
  String get uiAppSettingsPasskeyWeb;

  /// Web path: ui.appSettings.codesUnread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到復原碼的狀態'**
  String get uiAppSettingsCodesUnread;

  /// Web path: ui.appSettings.countries
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'TW=台灣,JP=日本,US=美國,CN=中國,HK=香港,MO=澳門,KR=南韓,SG=新加坡,MY=馬來西亞,TH=泰國,VN=越南,PH=菲律賓,ID=印尼,IN=印度,AU=澳洲,NZ=紐西蘭,CA=加拿大,GB=英國,DE=德國,FR=法國,NL=荷蘭,IE=愛爾蘭,CH=瑞士,AT=奧地利,BE=比利時,IT=義大利,ES=西班牙,PT=葡萄牙,SE=瑞典,NO=挪威,FI=芬蘭,DK=丹麥,PL=波蘭,CZ=捷克,TR=土耳其,AE=阿拉伯聯合大公國,BR=巴西,MX=墨西哥,RU=俄羅斯,UA=烏克蘭,IL=以色列,ZA=南非'**
  String get uiAppSettingsCountries;

  /// Web path: ui.appSettings.zoneSearch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋時區，例如日本或 Tokyo'**
  String get uiAppSettingsZoneSearch;

  /// Web path: ui.appSettings.pinnedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選幣別時排在最前面'**
  String get uiAppSettingsPinnedHint;

  /// Web path: ui.appSettings.pinnedBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選好的會排在幣別清單最前面。台幣一定會在裡面。'**
  String get uiAppSettingsPinnedBody;

  /// Web path: ui.appSettings.pinnedSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'常用幣別改好了'**
  String get uiAppSettingsPinnedSaved;

  /// Web path: ui.appSettings.owns
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你是「{names}」的擁有者。要先把它交給其他成員，或刪除這本帳，才能刪除帳號。'**
  String uiAppSettingsOwns(Object names);

  /// Web path: ui.appSettings.ownsGo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去看帳本'**
  String get uiAppSettingsOwnsGo;

  /// Web path: ui.appSettings.deleteUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定刪除了沒有。關掉 App 再打開，要你重新登入的話，就是已經刪除。'**
  String get uiAppSettingsDeleteUnsure;

  /// Web path: ui.appSettings.ledgersHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'按「切換」馬上換過去。點一本可以看有誰、能做什麼。'**
  String get uiAppSettingsLedgersHint;

  /// Web path: ui.appSettings.switch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'切換'**
  String get uiAppSettingsSwitch;

  /// Web path: ui.appSettings.switchTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'切換到「{name}」'**
  String uiAppSettingsSwitchTo(Object name);

  /// Web path: ui.appSettings.nowUsing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在用「{name}」記帳'**
  String uiAppSettingsNowUsing(Object name);

  /// Web path: ui.appSettings.nowViewing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在看的是「{name}」，你只能看，不能修改'**
  String uiAppSettingsNowViewing(Object name);

  /// Web path: ui.appSettings.memberMe
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}（你）'**
  String uiAppSettingsMemberMe(Object name);

  /// Web path: ui.appSettings.ledgerNameHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如「我們家」。之後可以再改。'**
  String get uiAppSettingsLedgerNameHint;

  /// Web path: ui.appSettings.ledgerCreated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{name}」建立好了，現在用這本記帳'**
  String uiAppSettingsLedgerCreated(Object name);

  /// Web path: ui.appSettings.rename
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改名'**
  String get uiAppSettingsRename;

  /// Web path: ui.appSettings.renameHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每一位成員看到的名稱都會一起改。'**
  String get uiAppSettingsRenameHint;

  /// Web path: ui.appSettings.renamed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已改名為「{name}」'**
  String uiAppSettingsRenamed(Object name);

  /// Web path: ui.appSettings.logRenamed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改了帳本名稱'**
  String get uiAppSettingsLogRenamed;

  /// Web path: ui.appSettings.ledgerTooOld
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個網站的伺服器版本比較舊，還不能改名或刪除帳本。請管理員更新伺服器後再試，帳本沒有改變。'**
  String get uiAppSettingsLedgerTooOld;

  /// Web path: ui.appSettings.ledgerEnd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這本帳'**
  String get uiAppSettingsLedgerEnd;

  /// Web path: ui.appSettings.ledgerEndOthers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有其他成員，現在不能刪除，也不能離開。想離開的話，點一位成員，選「把帳本交給這個人」。想刪除的話，要先移除其他成員。'**
  String get uiAppSettingsLedgerEndOthers;

  /// Web path: ui.appSettings.ledgerEndAlone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只剩你一個人，可以刪除。裡面的帳會全部永久刪除，不能復原。'**
  String get uiAppSettingsLedgerEndAlone;

  /// Web path: ui.appSettings.ledgerDelete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除帳本'**
  String get uiAppSettingsLedgerDelete;

  /// Web path: ui.appSettings.ledgerDeleteAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除「{name}」？'**
  String uiAppSettingsLedgerDeleteAsk(Object name);

  /// Web path: ui.appSettings.ledgerDeleteCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆交易，連同帳戶、分類、投資和照片，全部永久刪除'**
  String uiAppSettingsLedgerDeleteCount(Object count);

  /// Web path: ui.appSettings.ledgerDeleteAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到有幾筆交易。所有交易、帳戶、分類、投資和照片都會永久刪除'**
  String get uiAppSettingsLedgerDeleteAll;

  /// Web path: ui.appSettings.ledgerDeleteForever
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除後不能復原，等待中的邀請也會一起取消'**
  String get uiAppSettingsLedgerDeleteForever;

  /// Web path: ui.appSettings.ledgerExport
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先匯出一份'**
  String get uiAppSettingsLedgerExport;

  /// Web path: ui.appSettings.ledgerDeleteType
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入帳本名稱「{name}」'**
  String uiAppSettingsLedgerDeleteType(Object name);

  /// Web path: ui.appSettings.ledgerDeleteTypeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入一樣的名稱，才能按刪除。'**
  String get uiAppSettingsLedgerDeleteTypeHint;

  /// Web path: ui.appSettings.ledgerDeleteUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定刪除了沒有。清單裡沒有這本帳了，就是已經刪除。'**
  String get uiAppSettingsLedgerDeleteUnsure;

  /// Web path: ui.appSettings.ledgerDeleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除「{name}」'**
  String uiAppSettingsLedgerDeleted(Object name);

  /// Web path: ui.appSettings.ledgerHasMembers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這本帳還有其他成員，還沒有刪除。請先移除他們，或把帳本交給別人。'**
  String get uiAppSettingsLedgerHasMembers;

  /// Web path: ui.appAdmin.mailAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寄一封測試信？'**
  String get uiAppAdminMailAsk;

  /// Web path: ui.appAdmin.mailWhat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'內容只有兩句話，說明寄信設定正確，沒有任何帳目。'**
  String get uiAppAdminMailWhat;

  /// Web path: ui.appAdmin.phoneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Android 和 iPhone App 跳出來的通知。'**
  String get uiAppAdminPhoneHint;

  /// Web path: ui.appAdmin.phoneTry
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到「手機通知」試一則'**
  String get uiAppAdminPhoneTry;

  /// Web path: ui.appAdmin.phoneHowTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在主機的環境變數填好金鑰，再重新啟動伺服器。FCM 開頭的給 Android 用，APNS 開頭的給 iPhone 用，可以只設定一種。'**
  String get uiAppAdminPhoneHowTo;

  /// Web path: ui.appAdmin.reportAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在就寄一次？'**
  String get uiAppAdminReportAsk;

  /// Web path: ui.appAdmin.reportUsers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到使用者名單，要先讀到才能新增。'**
  String get uiAppAdminReportUsers;

  /// Web path: ui.appAdmin.reportEarlier
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛才那一份（{when}）其實已經新增好了，在清單裡。還要再加這一份的話，再按一次。'**
  String uiAppAdminReportEarlier(Object when);

  /// Web path: ui.appAdmin.aiNeed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一欄要填。'**
  String get uiAppAdminAiNeed;

  /// Web path: ui.appAdmin.aiTestUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有連上。測試不會改到設定，可以再測一次。'**
  String get uiAppAdminAiTestUnsure;

  /// Web path: ui.appAdmin.loginsExported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已下載登入紀錄'**
  String get uiAppAdminLoginsExported;

  /// Web path: ui.appAdmin.exportFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案沒有下載完，什麼都沒有存下來。確認網路正常後再試一次。'**
  String get uiAppAdminExportFailed;

  /// Web path: ui.appAdmin.certsReplaceAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換掉現在放的檔案？'**
  String get uiAppAdminCertsReplaceAsk;

  /// Web path: ui.appAdmin.certsReplaceOld
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原本的會被蓋掉，這裡拿不回來。先確認手上另外留了一份。'**
  String get uiAppAdminCertsReplaceOld;

  /// Web path: ui.appAdmin.certsReplaceCheck
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'格式不對，或憑證和私鑰不相配，就不會換。'**
  String get uiAppAdminCertsReplaceCheck;

  /// Web path: ui.appAdmin.certsMasked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'貼上後只看得到圓點。'**
  String get uiAppAdminCertsMasked;

  /// Web path: ui.board.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年到現在存下'**
  String uiBoardSaved(Object year);

  /// Web path: ui.board.overspent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年到現在多花了'**
  String uiBoardOverspent(Object year);

  /// Web path: ui.board.rate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存下收入的 {rate}'**
  String uiBoardRate(Object rate);

  /// Web path: ui.board.incomeWithDividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入（含現金股利）'**
  String get uiBoardIncomeWithDividends;

  /// Web path: ui.board.dividendNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入含現金股利。報表和首頁的收入只算記帳的，不含股利。'**
  String get uiBoardDividendNote;

  /// Web path: ui.board.spentMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出比收入多'**
  String get uiBoardSpentMore;

  /// Web path: ui.board.noIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年還沒有收入的紀錄'**
  String get uiBoardNoIncome;

  /// Web path: ui.board.personal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只看你自己的個人帳本，切換帳本也不會變。'**
  String get uiBoardPersonal;

  /// Web path: ui.board.chart
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月的收入與支出'**
  String get uiBoardChart;

  /// Web path: ui.board.flow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月收支'**
  String get uiBoardFlow;

  /// Web path: ui.board.flowLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年每月收支'**
  String uiBoardFlowLabel(Object year);

  /// Web path: ui.board.savingRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'儲蓄率'**
  String get uiBoardSavingRate;

  /// Web path: ui.board.stock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月資產與負債'**
  String get uiBoardStock;

  /// Web path: ui.board.stockNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每個月底的金額，最近一個月是現在。'**
  String get uiBoardStockNote;

  /// Web path: ui.board.stockLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年每月資產與負債'**
  String uiBoardStockLabel(Object year);

  /// Web path: ui.board.yearChange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年增減'**
  String get uiBoardYearChange;

  /// Web path: ui.board.yearRatio
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'增減比例'**
  String get uiBoardYearRatio;

  /// Web path: ui.board.asset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資產，還沒扣欠款'**
  String get uiBoardAsset;

  /// Web path: ui.board.debt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'負債'**
  String get uiBoardDebt;

  /// Web path: ui.board.otherAccounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'證券與其他帳戶'**
  String get uiBoardOtherAccounts;

  /// Web path: ui.board.growth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總資產月成長'**
  String get uiBoardGrowth;

  /// Web path: ui.board.expand
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部展開'**
  String get uiBoardExpand;

  /// Web path: ui.board.collapse
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部收合'**
  String get uiBoardCollapse;

  /// Web path: ui.board.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年還沒有紀錄'**
  String get uiBoardEmpty;

  /// Web path: ui.board.emptyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記了收支或新增帳戶，就會看到每個月的變化。'**
  String get uiBoardEmptyHint;

  /// Web path: ui.board.pricesPending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'＊正在查月底的收盤價，{months}先用現在的股價算，查好會自動更新。'**
  String uiBoardPricesPending(Object months);

  /// Web path: ui.board.pricesMissing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'＊{months}有股票沒有月底的收盤價，用現在的股價算。'**
  String uiBoardPricesMissing(Object months);

  /// Web path: ui.chart.showTable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看表格'**
  String get uiChartShowTable;

  /// Web path: ui.chart.showChart
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看圖'**
  String get uiChartShowChart;

  /// Web path: ui.chart.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間沒有資料'**
  String get uiChartEmpty;

  /// Web path: ui.chart.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get uiChartDate;

  /// Web path: ui.chart.item
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'項目'**
  String get uiChartItem;

  /// Web path: ui.chart.amount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額'**
  String get uiChartAmount;

  /// Web path: ui.chart.share
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'占比'**
  String get uiChartShare;

  /// Web path: ui.chart.total
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'合計'**
  String get uiChartTotal;

  /// Web path: ui.chart.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入'**
  String get uiChartIncome;

  /// Web path: ui.chart.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出'**
  String get uiChartExpense;

  /// Web path: ui.chart.net
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結餘'**
  String get uiChartNet;

  /// Web path: ui.chart.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month}月'**
  String uiChartMonth(Object month);

  /// Web path: ui.chart.heatSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有花錢的日子 {count} 天，合計 {total}。最多的是 {day}，{most}'**
  String uiChartHeatSummary(
    Object count,
    Object total,
    Object day,
    Object most,
  );

  /// Web path: ui.chart.spentDays
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 天有花錢'**
  String uiChartSpentDays(Object count);

  /// Web path: ui.chart.noSpend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有花錢'**
  String get uiChartNoSpend;

  /// Web path: ui.chart.noSpendYet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有支出'**
  String get uiChartNoSpendYet;

  /// Web path: ui.chart.notYet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒到'**
  String get uiChartNotYet;

  /// Web path: ui.chart.less
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'少'**
  String get uiChartLess;

  /// Web path: ui.chart.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多'**
  String get uiChartMore;

  /// Web path: ui.chart.noIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有收入'**
  String get uiChartNoIncome;

  /// Web path: ui.chart.noIncomeYet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有收入'**
  String get uiChartNoIncomeYet;

  /// Web path: ui.chart.incomeDays
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 天有收入'**
  String uiChartIncomeDays(Object count);

  /// Web path: ui.chart.heatIncomeSummary
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有收入的日子 {count} 天，合計 {total}。最多的是 {day}，{most}'**
  String uiChartHeatIncomeSummary(
    Object count,
    Object total,
    Object day,
    Object most,
  );

  /// Web path: ui.chart.now
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間'**
  String get uiChartNow;

  /// Web path: ui.chart.change
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'增減'**
  String get uiChartChange;

  /// Web path: ui.route.monthLeft
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月還能花'**
  String uiRouteMonthLeft(Object month);

  /// Web path: ui.route.perDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平均每天約 {amount}，還有 {days} 天'**
  String uiRoutePerDay(Object amount, Object days);

  /// Web path: ui.route.daysLeft
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {days} 天'**
  String uiRouteDaysLeft(Object days);

  /// Web path: ui.route.overTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月超出'**
  String get uiRouteOverTitle;

  /// Web path: ui.route.willOverTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月預計超出'**
  String get uiRouteWillOverTitle;

  /// Web path: ui.route.whichCategories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看是哪些分類'**
  String get uiRouteWhichCategories;

  /// Web path: ui.route.balance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月結餘'**
  String get uiRouteBalance;

  /// Web path: ui.route.monthBalance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月結餘'**
  String uiRouteMonthBalance(Object month);

  /// Web path: ui.route.setBudget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定預算，就能看到還能花多少'**
  String get uiRouteSetBudget;

  /// Web path: ui.route.firstEntry
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記下第一筆，就會看到這個月的狀況'**
  String get uiRouteFirstEntry;

  /// Web path: ui.route.noEntry
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月還沒有紀錄'**
  String get uiRouteNoEntry;

  /// Web path: ui.route.soFar
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到今天為止的收入減支出'**
  String get uiRouteSoFar;

  /// Web path: ui.route.pastPlain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整個月的收入減支出'**
  String get uiRoutePastPlain;

  /// Web path: ui.route.pastUnder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比預算少花 {amount}'**
  String uiRoutePastUnder(Object amount);

  /// Web path: ui.route.pastOver
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比預算多花 {amount}'**
  String uiRoutePastOver(Object amount);

  /// Web path: ui.route.canSpendShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還能花'**
  String get uiRouteCanSpendShort;

  /// Web path: ui.route.spent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已花'**
  String get uiRouteSpent;

  /// Web path: ui.route.fixed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定支出先留'**
  String get uiRouteFixed;

  /// Web path: ui.route.table
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月每天的累計花費'**
  String uiRouteTable(Object month);

  /// Web path: ui.home.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'首頁'**
  String get uiHomeTitle;

  /// Web path: ui.home.uncategorized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有分類'**
  String get uiHomeUncategorized;

  /// Web path: ui.home.allHidden
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'模組都關掉了，按下面的「編輯首頁」打開'**
  String get uiHomeAllHidden;

  /// Web path: ui.home.updated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新於 {time}'**
  String uiHomeUpdated(Object time);

  /// Web path: ui.home.recent.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部交易'**
  String get uiHomeRecentAll;

  /// Web path: ui.home.recent.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月還沒有交易'**
  String get uiHomeRecentEmpty;

  /// Web path: ui.home.recent.emptyPast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月沒有交易'**
  String get uiHomeRecentEmptyPast;

  /// Web path: ui.home.spending.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'花在哪裡'**
  String get uiHomeSpendingTitle;

  /// Web path: ui.home.spending.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記了支出就會出現分類'**
  String get uiHomeSpendingEmpty;

  /// Web path: ui.home.spending.emptyIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記了收入就會出現分類'**
  String get uiHomeSpendingEmptyIncome;

  /// Web path: ui.home.spending.expenseMoreSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上月同期多花 {amount}'**
  String uiHomeSpendingExpenseMoreSame(Object amount);

  /// Web path: ui.home.spending.expenseLessSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上月同期少花 {amount}'**
  String uiHomeSpendingExpenseLessSame(Object amount);

  /// Web path: ui.home.spending.expenseMoreLast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上個月多花 {amount}'**
  String uiHomeSpendingExpenseMoreLast(Object amount);

  /// Web path: ui.home.spending.expenseLessLast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上個月少花 {amount}'**
  String uiHomeSpendingExpenseLessLast(Object amount);

  /// Web path: ui.home.spending.incomeMoreSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上月同期多收 {amount}'**
  String uiHomeSpendingIncomeMoreSame(Object amount);

  /// Web path: ui.home.spending.incomeLessSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上月同期少收 {amount}'**
  String uiHomeSpendingIncomeLessSame(Object amount);

  /// Web path: ui.home.spending.incomeMoreLast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上個月多收 {amount}'**
  String uiHomeSpendingIncomeMoreLast(Object amount);

  /// Web path: ui.home.spending.incomeLessLast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上個月少收 {amount}'**
  String uiHomeSpendingIncomeLessLast(Object amount);

  /// Web path: ui.home.spending.equalSame
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和上月同期一樣'**
  String get uiHomeSpendingEqualSame;

  /// Web path: ui.home.spending.equalLast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和上個月一樣'**
  String get uiHomeSpendingEqualLast;

  /// Web path: ui.home.spending.versus
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和上月比'**
  String get uiHomeSpendingVersus;

  /// Web path: ui.home.spending.new
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上月沒有'**
  String get uiHomeSpendingNew;

  /// Web path: ui.home.spending.same
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'相同'**
  String get uiHomeSpendingSame;

  /// Web path: ui.home.netWorth.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總資產'**
  String get uiHomeNetWorthTitle;

  /// Web path: ui.home.netWorth.stocks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投資'**
  String get uiHomeNetWorthStocks;

  /// Web path: ui.home.netWorth.debt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡欠款'**
  String get uiHomeNetWorthDebt;

  /// Web path: ui.home.netWorth.trendFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'走勢暫時讀不到'**
  String get uiHomeNetWorthTrendFailed;

  /// Web path: ui.home.netWorth.firstMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下個月就能看到和上月底的差別'**
  String get uiHomeNetWorthFirstMonth;

  /// Web path: ui.home.netWorth.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加入帳戶，就能看到總共有多少'**
  String get uiHomeNetWorthEmpty;

  /// Web path: ui.home.netWorth.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增帳戶'**
  String get uiHomeNetWorthAdd;

  /// Web path: ui.home.netWorth.unpriced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不含 {count} 檔沒有價格的股票'**
  String uiHomeNetWorthUnpriced(Object count);

  /// Web path: ui.home.netWorth.noRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不含 {currencies}，還沒有匯率'**
  String uiHomeNetWorthNoRate(Object currencies);

  /// Web path: ui.home.balance.net
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月結餘'**
  String get uiHomeBalanceNet;

  /// Web path: ui.home.balance.income
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月收入'**
  String get uiHomeBalanceIncome;

  /// Web path: ui.home.balance.expense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月支出'**
  String get uiHomeBalanceExpense;

  /// Web path: ui.home.balance.incomePast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入'**
  String get uiHomeBalanceIncomePast;

  /// Web path: ui.home.balance.expensePast
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出'**
  String get uiHomeBalanceExpensePast;

  /// Web path: ui.home.upcoming.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接下來 7 天'**
  String get uiHomeUpcomingTitle;

  /// Web path: ui.home.upcoming.link
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定收支'**
  String get uiHomeUpcomingLink;

  /// Web path: ui.home.upcoming.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆'**
  String uiHomeUpcomingCount(Object count);

  /// Web path: ui.home.upcoming.out
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要付 {amount}'**
  String uiHomeUpcomingOut(Object amount);

  /// Web path: ui.home.upcoming.in
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會收到 {amount}'**
  String uiHomeUpcomingIn(Object amount);

  /// Web path: ui.home.upcoming.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 筆'**
  String uiHomeUpcomingMore(Object count);

  /// Web path: ui.home.upcoming.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接下來 7 天沒有要付的錢'**
  String get uiHomeUpcomingEmpty;

  /// Web path: ui.home.heatmap.calendar
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'行事曆'**
  String get uiHomeHeatmapCalendar;

  /// Web path: ui.home.heatmap.open
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看這天'**
  String get uiHomeHeatmapOpen;

  /// Web path: ui.home.invest.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加入持股，就能看到市值和損益'**
  String get uiHomeInvestEmpty;

  /// Web path: ui.home.invest.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增持股'**
  String get uiHomeInvestAdd;

  /// Web path: ui.home.goals.link
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部目標'**
  String get uiHomeGoalsLink;

  /// Web path: ui.home.goals.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'訂一個目標，看每天存到哪裡'**
  String get uiHomeGoalsEmpty;

  /// Web path: ui.home.goals.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增目標'**
  String get uiHomeGoalsAdd;

  /// Web path: ui.home.goals.left
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還差 {amount}'**
  String uiHomeGoalsLeft(Object amount);

  /// Web path: ui.home.goals.days
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {days} 天'**
  String uiHomeGoalsDays(Object days);

  /// Web path: ui.home.goals.behind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'進度少 {amount}'**
  String uiHomeGoalsBehind(Object amount);

  /// Web path: ui.home.goals.overdue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已過 {date}'**
  String uiHomeGoalsOverdue(Object date);

  /// Web path: ui.home.goals.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已達成'**
  String get uiHomeGoalsDone;

  /// Web path: ui.home.goals.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 個目標'**
  String uiHomeGoalsMore(Object count);

  /// Web path: ui.home.todo.look
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看帳戶'**
  String get uiHomeTodoLook;

  /// Web path: ui.home.todo.fix
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去處理'**
  String get uiHomeTodoFix;

  /// Web path: ui.home.todo.confirm
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去確認'**
  String get uiHomeTodoConfirm;

  /// Web path: ui.home.todo.sort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'去分類'**
  String get uiHomeTodoSort;

  /// Web path: ui.home.todo.uncategorized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆沒有分類'**
  String uiHomeTodoUncategorized(Object count);

  /// Web path: ui.home.todo.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 件'**
  String uiHomeTodoMore(Object count);

  /// Web path: ui.home.stale.offline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上網路，這是 {time} 的內容'**
  String uiHomeStaleOffline(Object time);

  /// Web path: ui.home.stale.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫時讀不到最新的資料，這是 {time} 的內容'**
  String uiHomeStaleFailed(Object time);

  /// Web path: ui.home.welcome.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先記一筆今天花的錢'**
  String get uiHomeWelcomeTitle;

  /// Web path: ui.home.welcome.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之前用別的方式記帳，也可以把檔案匯入。'**
  String get uiHomeWelcomeHint;

  /// Web path: ui.home.welcome.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記第一筆'**
  String get uiHomeWelcomeAdd;

  /// Web path: ui.home.welcome.import
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入以前的紀錄'**
  String get uiHomeWelcomeImport;

  /// Web path: ui.home.welcome.viewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這本帳還沒有紀錄'**
  String get uiHomeWelcomeViewer;

  /// Web path: ui.home.preset.daily
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每天記帳'**
  String get uiHomePresetDaily;

  /// Web path: ui.home.preset.assets
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看資產'**
  String get uiHomePresetAssets;

  /// Web path: ui.home.preset.simple
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'簡單'**
  String get uiHomePresetSimple;

  /// Web path: ui.home.edit.top
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把{name}移到最上面'**
  String uiHomeEditTop(Object name);

  /// Web path: ui.home.edit.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'首頁已更新'**
  String get uiHomeEditSaved;

  /// Web path: ui.home.edit.undone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已復原'**
  String get uiHomeEditUndone;

  /// Web path: ui.home.edit.suggestInvest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你有持股，打開就能看到市值和損益'**
  String get uiHomeEditSuggestInvest;

  /// Web path: features.goals.savingsTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存錢目標'**
  String get featuresGoalsSavingsTitle;

  /// Web path: features.goals.editGoal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯目標'**
  String get featuresGoalsEditGoal;

  /// Web path: features.goals.newGoal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增存錢目標'**
  String get featuresGoalsNewGoal;

  /// Web path: features.goals.targetDateLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標日期'**
  String get featuresGoalsTargetDateLabel;

  /// Web path: features.goals.rateLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'年利率（%）'**
  String get featuresGoalsRateLabel;

  /// Web path: features.goals.linkNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不綁定'**
  String get featuresGoalsLinkNone;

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

  /// Web path: features.goals.remainingBalance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剩餘本金'**
  String get featuresGoalsRemainingBalance;

  /// Web path: features.goals.finalDue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後一期'**
  String get featuresGoalsFinalDue;

  /// Web path: features.goals.scheduleTitleFallback
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'攤還表'**
  String get featuresGoalsScheduleTitleFallback;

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

  /// Web path: features.transactions.scanningReceipt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'辨識中…'**
  String get featuresTransactionsScanningReceipt;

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

  /// Web path: ui.tx.export
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出'**
  String get uiTxExport;

  /// Web path: ui.tx.exportHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把目前篩選的結果存成 CSV 檔'**
  String get uiTxExportHint;

  /// Web path: ui.tx.exportChanging
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛才一直有人在改帳，檔案可能會少幾筆，所以沒有匯出。等一下再試一次。'**
  String get uiTxExportChanging;

  /// Web path: ui.tx.select
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選取'**
  String get uiTxSelect;

  /// Web path: ui.tx.chosenCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'指定的分類'**
  String get uiTxChosenCategory;

  /// Web path: ui.tx.type.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部'**
  String get uiTxTypeAll;

  /// Web path: ui.tx.sortLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'排序'**
  String get uiTxSortLabel;

  /// Web path: ui.tx.sort.date_desc
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期由新到舊'**
  String get uiTxSortDate_desc;

  /// Web path: ui.tx.sort.date_asc
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期由舊到新'**
  String get uiTxSortDate_asc;

  /// Web path: ui.tx.sort.amount_desc
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額由大到小'**
  String get uiTxSortAmount_desc;

  /// Web path: ui.tx.sort.amount_asc
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額由小到大'**
  String get uiTxSortAmount_asc;

  /// Web path: ui.tx.tagModeLabel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤的條件'**
  String get uiTxTagModeLabel;

  /// Web path: ui.tx.tagAny
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有其中一個'**
  String get uiTxTagAny;

  /// Web path: ui.tx.tagAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每個都有'**
  String get uiTxTagAll;

  /// Web path: ui.tx.tagJoinAny
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **' 或 '**
  String get uiTxTagJoinAny;

  /// Web path: ui.tx.tagJoinAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **' 和 '**
  String get uiTxTagJoinAll;

  /// Web path: ui.tx.preset.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'本月'**
  String get uiTxPresetMonth;

  /// Web path: ui.tx.preset.lastMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上月'**
  String get uiTxPresetLastMonth;

  /// Web path: ui.tx.from
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從哪一天'**
  String get uiTxFrom;

  /// Web path: ui.tx.to
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到哪一天'**
  String get uiTxTo;

  /// Web path: ui.tx.reversed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束日期要在開始日期之後'**
  String get uiTxReversed;

  /// Web path: ui.tx.noConnection
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上伺服器，請確認網路後再試一次。'**
  String get uiTxNoConnection;

  /// Web path: ui.tx.del.body
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪掉後救不回來。'**
  String get uiTxDelBody;

  /// Web path: ui.tx.invoice.issued
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date} 開立'**
  String uiTxInvoiceIssued(Object date);

  /// Web path: ui.tx.invoice.sameCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和交易相同'**
  String get uiTxInvoiceSameCategory;

  /// Web path: ui.tx.invoice.netPaid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'實付'**
  String get uiTxInvoiceNetPaid;

  /// Web path: ui.tx.invoice.unbind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除綁定'**
  String get uiTxInvoiceUnbind;

  /// Web path: ui.tx.tagCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 個標籤'**
  String uiTxTagCount(Object count);

  /// Web path: ui.tx.seeMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看 {month} 月'**
  String uiTxSeeMonth(Object month);

  /// Web path: features.tags.stats.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'筆數'**
  String get featuresTagsStatsCount;

  /// Web path: ui.tags.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增標籤'**
  String get uiTagsAdd;

  /// Web path: ui.tags.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯標籤'**
  String get uiTagsEdit;

  /// Web path: ui.tags.intro
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一筆帳只能有一個分類，但可以貼很多個標籤，例如「家用」「旅行」。只有支出和收入能貼。'**
  String get uiTagsIntro;

  /// Web path: ui.tags.head
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤'**
  String get uiTagsHead;

  /// Web path: ui.tags.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆'**
  String uiTagsCount(Object count);

  /// Web path: ui.tags.unused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒用過'**
  String get uiTagsUnused;

  /// Web path: ui.tags.off
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已停用'**
  String get uiTagsOff;

  /// Web path: ui.tags.offHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳時選不到，以前貼的都還在。'**
  String get uiTagsOffHint;

  /// Web path: ui.tags.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有標籤'**
  String get uiTagsEmpty;

  /// Web path: ui.tags.emptyViewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本的人新增之後，就會出現在這裡。'**
  String get uiTagsEmptyViewer;

  /// Web path: ui.tags.search
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋標籤'**
  String get uiTagsSearch;

  /// Web path: ui.tags.searchNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到「{keyword}」'**
  String uiTagsSearchNone(Object keyword);

  /// Web path: ui.tags.form.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get uiTagsFormName;

  /// Web path: ui.tags.form.needName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入名稱'**
  String get uiTagsFormNeedName;

  /// Web path: ui.tags.form.tooLong
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最多 30 個字'**
  String get uiTagsFormTooLong;

  /// Web path: ui.tags.form.nameUsed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經有「{name}」了，換一個名稱'**
  String uiTagsFormNameUsed(Object name);

  /// Web path: ui.tags.form.used
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 筆交易貼了它'**
  String uiTagsFormUsed(Object count);

  /// Web path: ui.tags.form.active
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳時可以選'**
  String get uiTagsFormActive;

  /// Web path: ui.tags.form.activeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關掉後選不到，以前貼的都還在。'**
  String get uiTagsFormActiveHint;

  /// Web path: ui.tags.form.gone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個標籤已經被刪掉了'**
  String get uiTagsFormGone;

  /// Web path: ui.tags.del.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這個標籤？'**
  String get uiTagsDelTitle;

  /// Web path: ui.tags.del.used
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會從 {count} 筆交易拿掉這個標籤，交易本身不會刪除。'**
  String uiTagsDelUsed(Object count);

  /// Web path: ui.tags.del.unused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有交易用到它。'**
  String get uiTagsDelUnused;

  /// Web path: ui.tags.del.off
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只是不想再看到它的話，改成停用就好，以前貼的會留著。'**
  String get uiTagsDelOff;

  /// Web path: ui.tags.stats.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤花了多少'**
  String get uiTagsStatsTitle;

  /// Web path: ui.tags.stats.period
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期間'**
  String get uiTagsStatsPeriod;

  /// Web path: ui.tags.stats.year
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年'**
  String get uiTagsStatsYear;

  /// Web path: ui.tags.stats.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月'**
  String get uiTagsStatsMonth;

  /// Web path: ui.tags.stats.lastMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上個月'**
  String get uiTagsStatsLastMonth;

  /// Web path: ui.tags.stats.threeMonths
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近三個月'**
  String get uiTagsStatsThreeMonths;

  /// Web path: ui.tags.stats.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部'**
  String get uiTagsStatsAll;

  /// Web path: ui.tags.stats.custom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自己選日期'**
  String get uiTagsStatsCustom;

  /// Web path: ui.tags.stats.from
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從'**
  String get uiTagsStatsFrom;

  /// Web path: ui.tags.stats.to
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到'**
  String get uiTagsStatsTo;

  /// Web path: ui.tags.stats.badRange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束日期要在開始日期之後'**
  String get uiTagsStatsBadRange;

  /// Web path: ui.tags.stats.pick
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只看這些標籤'**
  String get uiTagsStatsPick;

  /// Web path: ui.tags.stats.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示全部 {count} 個'**
  String uiTagsStatsMore(Object count);

  /// Web path: ui.tags.stats.mode
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選了好幾個標籤時'**
  String get uiTagsStatsMode;

  /// Web path: ui.tags.stats.any
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有其中一個'**
  String get uiTagsStatsAny;

  /// Web path: ui.tags.stats.allOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部都有'**
  String get uiTagsStatsAllOf;

  /// Web path: ui.tags.stats.total
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'合計（同一筆只算一次）'**
  String get uiTagsStatsTotal;

  /// Web path: ui.tags.stats.perTag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每個標籤'**
  String get uiTagsStatsPerTag;

  /// Web path: ui.tags.stats.byMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每個月用在哪些分類'**
  String get uiTagsStatsByMonth;

  /// Web path: ui.tags.stats.monthTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年 {month} 月'**
  String uiTagsStatsMonthTitle(Object year, Object month);

  /// Web path: ui.tags.stats.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間沒有貼標籤的交易'**
  String get uiTagsStatsNone;

  /// Web path: ui.tags.stats.incomeToo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收入'**
  String get uiTagsStatsIncomeToo;

  /// Web path: ui.tags.stats.note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一筆交易貼了兩個標籤，兩個標籤都會算到，所以加起來可能比合計多。「不計入統計」的交易沒有算進來。'**
  String get uiTagsStatsNote;

  /// Web path: ui.tags.stats.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這次沒有讀到，畫面是剛才的內容。'**
  String get uiTagsStatsFailed;

  /// Web path: ui.appTags.delUnread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到這個標籤有幾筆交易，先不刪。'**
  String get uiAppTagsDelUnread;

  /// Web path: ui.appTags.delUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定刪除了沒有。再試一次會先核對。'**
  String get uiAppTagsDelUnsure;

  /// Web path: features.stocks.performance.filterMarket
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'市場'**
  String get featuresStocksPerformanceFilterMarket;

  /// Web path: ui.invest.realized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已賣出損益'**
  String get uiInvestRealized;

  /// Web path: ui.invest.marketValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'市值'**
  String get uiInvestMarketValue;

  /// Web path: ui.invest.record.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆'**
  String uiInvestRecordCount(Object count);

  /// Web path: ui.invest.record.dividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利'**
  String get uiInvestRecordDividend;

  /// Web path: ui.invest.record.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看全部 {count} 筆'**
  String uiInvestRecordAll(Object count);

  /// Web path: ui.invest.record.less
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收起'**
  String get uiInvestRecordLess;

  /// Web path: ui.invest.split.others
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他 {count} 檔'**
  String uiInvestSplitOthers(Object count);

  /// Web path: ui.invest.split.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分布'**
  String get uiInvestSplitTitle;

  /// Web path: ui.invest.split.stock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'個股'**
  String get uiInvestSplitStock;

  /// Web path: ui.invest.split.market
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'市場'**
  String get uiInvestSplitMarket;

  /// Web path: ui.invest.split.type
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'類型'**
  String get uiInvestSplitType;

  /// Web path: ui.invest.del.trade
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股數、成本和損益會重新計算。'**
  String get uiInvestDelTrade;

  /// Web path: ui.invest.save.forbidden
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你只能看這本帳本，不能修改。請擁有者調整權限。'**
  String get uiInvestSaveForbidden;

  /// Web path: ui.invest.list.stock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票'**
  String get uiInvestListStock;

  /// Web path: ui.invest.list.unknownStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已選的股票'**
  String get uiInvestListUnknownStock;

  /// Web path: ui.invest.list.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get uiInvestListDate;

  /// Web path: ui.invest.list.allDates
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部日期'**
  String get uiInvestListAllDates;

  /// Web path: ui.invest.list.year
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年'**
  String uiInvestListYear(Object year);

  /// Web path: ui.invest.list.since
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date} 以後'**
  String uiInvestListSince(Object date);

  /// Web path: ui.invest.list.until
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date} 以前'**
  String uiInvestListUntil(Object date);

  /// Web path: ui.invest.list.noMatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有符合的紀錄'**
  String get uiInvestListNoMatch;

  /// Web path: ui.invest.list.clear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除篩選'**
  String get uiInvestListClear;

  /// Web path: ui.invest.list.found
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'符合的一共 {count} 筆'**
  String uiInvestListFound(Object count);

  /// Web path: ui.invest.list.total
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一共 {count} 筆'**
  String uiInvestListTotal(Object count);

  /// Web path: ui.invest.list.export
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出 CSV'**
  String get uiInvestListExport;

  /// Web path: ui.invest.list.exported
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出好了'**
  String get uiInvestListExported;

  /// Web path: ui.invest.list.exportFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫時不能匯出，等一下再試一次。紀錄都還在。'**
  String get uiInvestListExportFailed;

  /// Web path: ui.invest.list.exportOffline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上網路，沒有匯出'**
  String get uiInvestListExportOffline;

  /// Web path: ui.invest.trades.cost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'費用與稅'**
  String get uiInvestTradesCost;

  /// Web path: ui.invest.trades.pickNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選要刪除的紀錄'**
  String get uiInvestTradesPickNone;

  /// Web path: ui.invest.trades.pickAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選取全部 {count} 筆'**
  String uiInvestTradesPickAll(Object count);

  /// Web path: ui.invest.trades.picked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已選 {count} 筆'**
  String uiInvestTradesPicked(Object count);

  /// Web path: ui.invest.trades.stop
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'取消選取'**
  String get uiInvestTradesStop;

  /// Web path: ui.invest.trades.deleteTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這 {count} 筆買賣？'**
  String uiInvestTradesDeleteTitle(Object count);

  /// Web path: ui.invest.trades.allOrNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有一筆不能刪時，全部都不會刪。'**
  String get uiInvestTradesAllOrNone;

  /// Web path: ui.invest.trades.changed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有幾筆剛才在別的地方改過，所以都沒有刪。請關掉後看過再決定。'**
  String get uiInvestTradesChanged;

  /// Web path: ui.invest.trades.deleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除 {count} 筆買賣'**
  String uiInvestTradesDeleted(Object count);

  /// Web path: ui.invest.div.emptyNoStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先加入股票，才能記股利。'**
  String get uiInvestDivEmptyNoStock;

  /// Web path: ui.invest.div.toHoldings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到持股加入股票'**
  String get uiInvestDivToHoldings;

  /// Web path: ui.invest.sold.thisYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年'**
  String get uiInvestSoldThisYear;

  /// Web path: ui.invest.sold.count
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出'**
  String get uiInvestSoldCount;

  /// Web path: ui.invest.perf.period.1m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'1月'**
  String get uiInvestPerfPeriod1m;

  /// Web path: ui.invest.perf.period.3m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'3月'**
  String get uiInvestPerfPeriod3m;

  /// Web path: ui.invest.perf.period.6m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'6月'**
  String get uiInvestPerfPeriod6m;

  /// Web path: ui.invest.perf.period.ytd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年'**
  String get uiInvestPerfPeriodYtd;

  /// Web path: ui.invest.perf.period.1y
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'1年'**
  String get uiInvestPerfPeriod1y;

  /// Web path: ui.invest.perf.period.3y
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'3年'**
  String get uiInvestPerfPeriod3y;

  /// Web path: ui.invest.perf.long.1m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 1 個月'**
  String get uiInvestPerfLong1m;

  /// Web path: ui.invest.perf.long.3m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 3 個月'**
  String get uiInvestPerfLong3m;

  /// Web path: ui.invest.perf.long.6m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 6 個月'**
  String get uiInvestPerfLong6m;

  /// Web path: ui.invest.perf.long.ytd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年到現在'**
  String get uiInvestPerfLongYtd;

  /// Web path: ui.invest.perf.long.1y
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 1 年'**
  String get uiInvestPerfLong1y;

  /// Web path: ui.invest.perf.long.3y
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 3 年'**
  String get uiInvestPerfLong3y;

  /// Web path: ui.invest.perf.custom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自訂'**
  String get uiInvestPerfCustom;

  /// Web path: ui.invest.perf.customTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自訂期間'**
  String get uiInvestPerfCustomTitle;

  /// Web path: ui.invest.perf.customHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一次最多看 3 年'**
  String get uiInvestPerfCustomHint;

  /// Web path: ui.invest.perf.apply
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看這段期間'**
  String get uiInvestPerfApply;

  /// Web path: ui.invest.perf.error.reversed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束要在開始之後'**
  String get uiInvestPerfErrorReversed;

  /// Web path: ui.invest.perf.error.long
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一次最多看 3 年，請縮短一點'**
  String get uiInvestPerfErrorLong;

  /// Web path: ui.invest.perf.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比 {symbol} 多賺'**
  String uiInvestPerfMore(Object symbol);

  /// Web path: ui.invest.perf.less
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比 {symbol} 少賺'**
  String uiInvestPerfLess(Object symbol);

  /// Web path: ui.invest.perf.points
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{points} 個百分點'**
  String uiInvestPerfPoints(Object points);

  /// Web path: ui.invest.perf.same
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'和 {symbol} 差不多'**
  String uiInvestPerfSame(Object symbol);

  /// Web path: ui.invest.perf.earned
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總共賺了'**
  String get uiInvestPerfEarned;

  /// Web path: ui.invest.perf.lost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總共賠了'**
  String get uiInvestPerfLost;

  /// Web path: ui.invest.perf.unknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料還不夠，算不出這段期間的績效'**
  String get uiInvestPerfUnknown;

  /// Web path: ui.invest.perf.compare
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你 {mine}，{symbol} {theirs}'**
  String uiInvestPerfCompare(Object mine, Object symbol, Object theirs);

  /// Web path: ui.invest.perf.benchmarkFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫時查不到 {symbol} 的股價，所以沒有比較。'**
  String uiInvestPerfBenchmarkFailed(Object symbol);

  /// Web path: ui.invest.perf.benchmarkMissing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間沒有 {symbol} 的股價，所以沒有比較。'**
  String uiInvestPerfBenchmarkMissing(Object symbol);

  /// Web path: ui.invest.perf.rates
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'報酬率'**
  String get uiInvestPerfRates;

  /// Web path: ui.invest.perf.twr
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選股成績'**
  String get uiInvestPerfTwr;

  /// Web path: ui.invest.perf.twrHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'時間加權報酬率：不管你什麼時候加碼、加了多少，只看選的股票漲多少。和大盤比就是用這個。'**
  String get uiInvestPerfTwrHint;

  /// Web path: ui.invest.perf.incomplete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'少了幾天的收盤價，只算得出一部分'**
  String get uiInvestPerfIncomplete;

  /// Web path: ui.invest.perf.xirr
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我的錢每年平均賺'**
  String get uiInvestPerfXirr;

  /// Web path: ui.invest.perf.xirrHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'年化報酬率（XIRR）：把每次投入的時間和金額都算進去，換成一年賺幾 %。期間不到一年時會放大，看看就好。'**
  String get uiInvestPerfXirrHint;

  /// Web path: ui.invest.perf.xirrMissing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間的買賣算不出來'**
  String get uiInvestPerfXirrMissing;

  /// Web path: ui.invest.perf.benchmark
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'大盤 {symbol}'**
  String uiInvestPerfBenchmark(Object symbol);

  /// Web path: ui.invest.perf.benchmarkHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同一段期間拿著不動的漲跌。只算股價，沒有加股利，也沒有扣手續費。'**
  String get uiInvestPerfBenchmarkHint;

  /// Web path: ui.invest.perf.trend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'市值和投入的錢'**
  String get uiInvestPerfTrend;

  /// Web path: ui.invest.perf.trendHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投入的錢從開始那天的市值算起，兩條線的差距就是這段期間的賺賠。'**
  String get uiInvestPerfTrendHint;

  /// Web path: ui.invest.perf.paidIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投入的錢'**
  String get uiInvestPerfPaidIn;

  /// Web path: ui.invest.perf.noTrend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間還沒有足夠的資料'**
  String get uiInvestPerfNoTrend;

  /// Web path: ui.invest.perf.breakdown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間賺賠'**
  String get uiInvestPerfBreakdown;

  /// Web path: ui.invest.perf.about
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'約當 {currency}'**
  String uiInvestPerfAbout(Object currency);

  /// Web path: ui.invest.perf.noFx
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有 {currency} 的匯率，沒有換算'**
  String uiInvestPerfNoFx(Object currency);

  /// Web path: ui.invest.perf.bookChange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳面損益的變化'**
  String get uiInvestPerfBookChange;

  /// Web path: ui.invest.perf.dividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利'**
  String get uiInvestPerfDividends;

  /// Web path: ui.invest.perf.feesIncluded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經扣掉手續費與稅'**
  String get uiInvestPerfFeesIncluded;

  /// Web path: ui.invest.perf.startValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始時的市值'**
  String get uiInvestPerfStartValue;

  /// Web path: ui.invest.perf.putIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'買進投入'**
  String get uiInvestPerfPutIn;

  /// Web path: ui.invest.perf.tookOut
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出與股利拿回'**
  String get uiInvestPerfTookOut;

  /// Web path: ui.invest.perf.netFlow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'淨投入'**
  String get uiInvestPerfNetFlow;

  /// Web path: ui.invest.perf.endValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結束時的市值'**
  String get uiInvestPerfEndValue;

  /// Web path: ui.invest.perf.flows
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'錢的進出'**
  String get uiInvestPerfFlows;

  /// Web path: ui.invest.perf.noFlows
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間沒有買賣或股利'**
  String get uiInvestPerfNoFlows;

  /// Web path: ui.invest.perf.in
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投入'**
  String get uiInvestPerfIn;

  /// Web path: ui.invest.perf.out
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拿回'**
  String get uiInvestPerfOut;

  /// Web path: ui.invest.perf.missing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有些日子缺收盤價，選股成績和那幾天的市值可能不準。'**
  String get uiInvestPerfMissing;

  /// Web path: ui.invest.perf.missingMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等 {count} 筆'**
  String uiInvestPerfMissingMore(Object count);

  /// Web path: ui.invest.perf.convert
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換算成'**
  String get uiInvestPerfConvert;

  /// Web path: ui.invest.perf.convertHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只換算賺賠的合計，匯出的檔案也會一起換算'**
  String get uiInvestPerfConvertHint;

  /// Web path: ui.invest.perf.noConvert
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不換算'**
  String get uiInvestPerfNoConvert;

  /// Web path: ui.invest.perf.exportXlsx
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯出 Excel'**
  String get uiInvestPerfExportXlsx;

  /// Web path: ui.invest.perf.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有股票可以看績效'**
  String get uiInvestPerfEmpty;

  /// Web path: ui.invest.perf.emptyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記下買進之後，就能和大盤比一比。'**
  String get uiInvestPerfEmptyHint;

  /// Web path: ui.invest.form.unread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到'**
  String get uiInvestFormUnread;

  /// Web path: ui.app.stock.noData
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有資料'**
  String get uiAppStockNoData;

  /// Web path: ui.app.stock.totalValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總市值'**
  String get uiAppStockTotalValue;

  /// Web path: ui.app.stock.dayPending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在查今天的漲跌…'**
  String get uiAppStockDayPending;

  /// Web path: ui.app.stock.noDayChange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今天的漲跌還沒有資料'**
  String get uiAppStockNoDayChange;

  /// Web path: ui.app.stock.dayPartial
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'少了 {count} 檔的漲跌，還沒有資料'**
  String uiAppStockDayPartial(Object count);

  /// Web path: ui.app.stock.unpricedNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不含 {count} 檔沒有股價的股票'**
  String uiAppStockUnpricedNote(Object count);

  /// Web path: ui.app.stock.dividendNoRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有 {currency} 的匯率，這些股利沒有算進去'**
  String uiAppStockDividendNoRate(Object currency);

  /// Web path: ui.app.stock.missingRateNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不含 {count} 檔沒有匯率的股票'**
  String uiAppStockMissingRateNote(Object count);

  /// Web path: ui.app.stock.totalReturn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總報酬（含股利）'**
  String get uiAppStockTotalReturn;

  /// Web path: ui.app.stock.totalReturnParts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳面、已賣出、股利加總'**
  String get uiAppStockTotalReturnParts;

  /// Web path: ui.app.stock.totalReturnSum
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上面三項相加'**
  String get uiAppStockTotalReturnSum;

  /// Web path: ui.app.stock.profit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳面損益'**
  String get uiAppStockProfit;

  /// Web path: ui.app.stock.profitHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒賣。如果現在全賣，扣掉手續費和稅，大約賺賠多少'**
  String get uiAppStockProfitHint;

  /// Web path: ui.app.stock.realized
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已賣出損益'**
  String get uiAppStockRealized;

  /// Web path: ui.app.stock.realizedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經賣掉、確定的賺賠'**
  String get uiAppStockRealizedHint;

  /// Web path: ui.app.stock.realizedIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年已賣出損益'**
  String uiAppStockRealizedIn(Object year);

  /// Web path: ui.app.stock.realizedUnknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有已賣出損益，所以先不算總報酬'**
  String get uiAppStockRealizedUnknown;

  /// Web path: ui.app.stock.dividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已領股利'**
  String get uiAppStockDividend;

  /// Web path: ui.app.stock.dividendHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經入帳的現金股利'**
  String get uiAppStockDividendHint;

  /// Web path: ui.app.stock.shares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 股'**
  String uiAppStockShares(Object count);

  /// Web path: ui.app.stock.shareUnit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股'**
  String get uiAppStockShareUnit;

  /// Web path: ui.app.stock.shareCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股數'**
  String get uiAppStockShareCount;

  /// Web path: ui.app.stock.delisted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已下市'**
  String get uiAppStockDelisted;

  /// Web path: ui.app.stock.stalePrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date}的價格'**
  String uiAppStockStalePrice(Object date);

  /// Web path: ui.app.stock.noPrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有股價'**
  String get uiAppStockNoPrice;

  /// Web path: ui.app.stock.noPriceHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有股價，算不出市值和損益。可以按「更新股價」再查一次。'**
  String get uiAppStockNoPriceHint;

  /// Web path: ui.app.stock.noPriceDelisted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經下市，沒有股價，算不出市值和損益。'**
  String get uiAppStockNoPriceDelisted;

  /// Web path: ui.app.stock.noPriceReadOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有股價，算不出市值和損益。'**
  String get uiAppStockNoPriceReadOnly;

  /// Web path: ui.app.stock.noRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有匯率'**
  String get uiAppStockNoRate;

  /// Web path: ui.app.stock.noDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有漲跌資料'**
  String get uiAppStockNoDay;

  /// Web path: ui.app.stock.neverHeld
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有買賣'**
  String get uiAppStockNeverHeld;

  /// Web path: ui.app.stock.sortTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'排序'**
  String get uiAppStockSortTitle;

  /// Web path: ui.app.stock.sortAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{order}，再按一次反過來'**
  String uiAppStockSortAgain(Object order);

  /// Web path: ui.app.stock.sortIs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'排序：{name}，{order}'**
  String uiAppStockSortIs(Object name, Object order);

  /// Web path: ui.app.stock.seePrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換看現價'**
  String get uiAppStockSeePrice;

  /// Web path: ui.app.stock.seeProfit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換看損益'**
  String get uiAppStockSeeProfit;

  /// Web path: ui.app.stock.marketValue
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'市值'**
  String get uiAppStockMarketValue;

  /// Web path: ui.app.stock.returnRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'報酬率'**
  String get uiAppStockReturnRate;

  /// Web path: ui.app.stock.dayChange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今天漲跌'**
  String get uiAppStockDayChange;

  /// Web path: ui.app.stock.symbol
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票代號'**
  String get uiAppStockSymbol;

  /// Web path: ui.app.stock.symbolOrName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票代號或名稱'**
  String get uiAppStockSymbolOrName;

  /// Web path: ui.app.stock.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記下買進，就能看到市值和損益'**
  String get uiAppStockEmpty;

  /// Web path: ui.app.stock.emptyHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先加入一檔股票，再記買進。'**
  String get uiAppStockEmptyHint;

  /// Web path: ui.app.stock.emptyReadOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這本帳本還沒有股票。'**
  String get uiAppStockEmptyReadOnly;

  /// Web path: ui.app.stock.addStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加入股票'**
  String get uiAppStockAddStock;

  /// Web path: ui.app.stock.addStockHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有買，先放進清單'**
  String get uiAppStockAddStockHint;

  /// Web path: ui.app.stock.addTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要記什麼'**
  String get uiAppStockAddTitle;

  /// Web path: ui.app.stock.addedStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已加入 {name}'**
  String uiAppStockAddedStock(Object name);

  /// Web path: ui.app.stock.savedStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已改好 {name}'**
  String uiAppStockSavedStock(Object name);

  /// Web path: ui.app.stock.editStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改名稱與類型'**
  String get uiAppStockEditStock;

  /// Web path: ui.app.stock.noMatch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有符合的股票'**
  String get uiAppStockNoMatch;

  /// Web path: ui.app.stock.noMatchHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到「{query}」。可以試試代號或名稱的一部分。'**
  String uiAppStockNoMatchHint(Object query);

  /// Web path: ui.app.stock.holdings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'持股'**
  String get uiAppStockHoldings;

  /// Web path: ui.app.stock.trades
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易'**
  String get uiAppStockTrades;

  /// Web path: ui.app.stock.dividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利'**
  String get uiAppStockDividends;

  /// Web path: ui.app.stock.profitTab
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'損益'**
  String get uiAppStockProfitTab;

  /// Web path: ui.app.stock.plans
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'定期定額'**
  String get uiAppStockPlans;

  /// Web path: ui.app.stock.soldOut
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前沒有持股 {count} 檔'**
  String uiAppStockSoldOut(Object count);

  /// Web path: ui.app.stock.hide
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收起'**
  String get uiAppStockHide;

  /// Web path: ui.app.stock.show
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'展開'**
  String get uiAppStockShow;

  /// Web path: ui.app.stock.hideSold
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收起沒有持股的股票'**
  String get uiAppStockHideSold;

  /// Web path: ui.app.stock.showSold
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'展開沒有持股的股票'**
  String get uiAppStockShowSold;

  /// Web path: ui.app.stock.updatePrices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新股價'**
  String get uiAppStockUpdatePrices;

  /// Web path: ui.app.stock.updatingPrices
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新中'**
  String get uiAppStockUpdatingPrices;

  /// Web path: ui.app.stock.pricesUpdated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 檔股價更新好了'**
  String uiAppStockPricesUpdated(Object count);

  /// Web path: ui.app.stock.pricesPartly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新了 {count} 檔。查不到的保留原本的價格：{names}'**
  String uiAppStockPricesPartly(Object count, Object names);

  /// Web path: ui.app.stock.pricesFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫時查不到股價，保留原本的價格，等一下再試一次'**
  String get uiAppStockPricesFailed;

  /// Web path: ui.app.stock.nothingToUpdate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有需要更新的股票，已下市的不會查'**
  String get uiAppStockNothingToUpdate;

  /// Web path: ui.app.stock.settings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票設定'**
  String get uiAppStockSettings;

  /// Web path: ui.app.stock.settingsHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'漲跌顏色、手續費、稅率、下市'**
  String get uiAppStockSettingsHint;

  /// Web path: ui.app.stock.search
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋股票名稱或代號'**
  String get uiAppStockSearch;

  /// Web path: ui.app.stock.searchClose
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關閉搜尋'**
  String get uiAppStockSearchClose;

  /// Web path: ui.app.stock.readOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'唯讀'**
  String get uiAppStockReadOnly;

  /// Web path: ui.app.stock.myProfit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我的帳面損益'**
  String get uiAppStockMyProfit;

  /// Web path: ui.app.stock.priceIs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現價 {price}'**
  String uiAppStockPriceIs(Object price);

  /// Web path: ui.app.stock.upSpoken
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上漲 {amount}'**
  String uiAppStockUpSpoken(Object amount);

  /// Web path: ui.app.stock.downSpoken
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下跌 {amount}'**
  String uiAppStockDownSpoken(Object amount);

  /// Web path: ui.app.stock.avgCost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平均成本'**
  String get uiAppStockAvgCost;

  /// Web path: ui.app.stock.shareOfAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'占全部股票'**
  String get uiAppStockShareOfAll;

  /// Web path: ui.app.stock.sellNet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在賣出，大約拿回'**
  String get uiAppStockSellNet;

  /// Web path: ui.app.stock.dividendRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'含股利報酬率'**
  String get uiAppStockDividendRate;

  /// Web path: ui.app.stock.chart
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股價走勢'**
  String get uiAppStockChart;

  /// Web path: ui.app.stock.myCost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我的成本'**
  String get uiAppStockMyCost;

  /// Web path: ui.app.stock.chartTwOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'走勢圖目前只有台股。'**
  String get uiAppStockChartTwOnly;

  /// Web path: ui.app.stock.chartFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫時讀不到股價走勢'**
  String get uiAppStockChartFailed;

  /// Web path: ui.app.stock.chartEmpty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間沒有股價'**
  String get uiAppStockChartEmpty;

  /// Web path: ui.app.stock.range
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期間'**
  String get uiAppStockRange;

  /// Web path: ui.app.stock.span1m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 1 個月'**
  String get uiAppStockSpan1m;

  /// Web path: ui.app.stock.span3m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 3 個月'**
  String get uiAppStockSpan3m;

  /// Web path: ui.app.stock.span6m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 6 個月'**
  String get uiAppStockSpan6m;

  /// Web path: ui.app.stock.span1y
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近 1 年'**
  String get uiAppStockSpan1y;

  /// Web path: ui.app.stock.spanAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這段期間'**
  String get uiAppStockSpanAll;

  /// Web path: ui.app.stock.range1m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'1月'**
  String get uiAppStockRange1m;

  /// Web path: ui.app.stock.range3m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'3月'**
  String get uiAppStockRange3m;

  /// Web path: ui.app.stock.range6m
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'6月'**
  String get uiAppStockRange6m;

  /// Web path: ui.app.stock.rangeYtd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今年'**
  String get uiAppStockRangeYtd;

  /// Web path: ui.app.stock.range1y
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'1年'**
  String get uiAppStockRange1y;

  /// Web path: ui.app.stock.rangeAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部'**
  String get uiAppStockRangeAll;

  /// Web path: ui.app.stock.rangeUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{range}漲了 {percent}'**
  String uiAppStockRangeUp(Object range, Object percent);

  /// Web path: ui.app.stock.rangeDown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{range}跌了 {percent}'**
  String uiAppStockRangeDown(Object range, Object percent);

  /// Web path: ui.app.stock.rangeFlat
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{range}持平'**
  String uiAppStockRangeFlat(Object range);

  /// Web path: ui.app.stock.stockGone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這檔股票已經不在清單裡'**
  String get uiAppStockStockGone;

  /// Web path: ui.app.stock.stockGoneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可能在別的地方刪掉了。'**
  String get uiAppStockStockGoneHint;

  /// Web path: ui.app.stock.stockMenu
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 的更多動作'**
  String uiAppStockStockMenu(Object name);

  /// Web path: ui.app.stock.recordBuy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記買進'**
  String get uiAppStockRecordBuy;

  /// Web path: ui.app.stock.recordSell
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記賣出'**
  String get uiAppStockRecordSell;

  /// Web path: ui.app.stock.recordDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記股利'**
  String get uiAppStockRecordDividend;

  /// Web path: ui.app.stock.records
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'紀錄'**
  String get uiAppStockRecords;

  /// Web path: ui.app.stock.noRecords
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有買賣或股利紀錄'**
  String get uiAppStockNoRecords;

  /// Web path: ui.app.stock.recordsFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到買賣和股利紀錄'**
  String get uiAppStockRecordsFailed;

  /// Web path: ui.app.stock.countRecords
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆'**
  String uiAppStockCountRecords(Object count);

  /// Web path: ui.app.stock.boughtShares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'買進 {count} 股'**
  String uiAppStockBoughtShares(Object count);

  /// Web path: ui.app.stock.soldShares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出 {count} 股'**
  String uiAppStockSoldShares(Object count);

  /// Web path: ui.app.stock.dayTrade
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現股當沖'**
  String get uiAppStockDayTrade;

  /// Web path: ui.app.stock.dayTradeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同一天、同一個帳戶先買再賣，交易稅減半'**
  String get uiAppStockDayTradeHint;

  /// Web path: ui.app.stock.fromDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股利產生'**
  String get uiAppStockFromDividend;

  /// Web path: ui.app.stock.fromDividendHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一筆是股利產生的，請從股利紀錄修改。'**
  String get uiAppStockFromDividendHint;

  /// Web path: ui.app.stock.free
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'配股'**
  String get uiAppStockFree;

  /// Web path: ui.app.stock.cashDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金股利'**
  String get uiAppStockCashDividend;

  /// Web path: ui.app.stock.plusShares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'配股 {count} 股'**
  String uiAppStockPlusShares(Object count);

  /// Web path: ui.app.stock.reinvested
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再投入買 {count} 股'**
  String uiAppStockReinvested(Object count);

  /// Web path: ui.app.stock.waiting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等入帳'**
  String get uiAppStockWaiting;

  /// Web path: ui.app.stock.buy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'買進'**
  String get uiAppStockBuy;

  /// Web path: ui.app.stock.sell
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出'**
  String get uiAppStockSell;

  /// Web path: ui.app.stock.inCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{what}（{currency}）'**
  String uiAppStockInCurrency(Object what, Object currency);

  /// Web path: ui.app.stock.priceEach
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每股價格'**
  String get uiAppStockPriceEach;

  /// Web path: ui.app.stock.pickStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選一檔股票'**
  String get uiAppStockPickStock;

  /// Web path: ui.app.stock.sellAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部賣出'**
  String get uiAppStockSellAll;

  /// Web path: ui.app.stock.oneLot
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'1 張（1,000 股）'**
  String get uiAppStockOneLot;

  /// Web path: ui.app.stock.closeOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用{date}的價格 {price}'**
  String uiAppStockCloseOn(Object date, Object price);

  /// Web path: ui.app.stock.usePrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用現價 {price}'**
  String uiAppStockUsePrice(Object price);

  /// Web path: ui.app.stock.fee
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費'**
  String get uiAppStockFee;

  /// Web path: ui.app.stock.tax
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易稅'**
  String get uiAppStockTax;

  /// Web path: ui.app.stock.auto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動'**
  String get uiAppStockAuto;

  /// Web path: ui.app.stock.autoLater
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動計算'**
  String get uiAppStockAutoLater;

  /// Web path: ui.app.stock.backToAuto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改回自動'**
  String get uiAppStockBackToAuto;

  /// Web path: ui.app.stock.oldAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'原本的帳戶（已停用或刪除）'**
  String get uiAppStockOldAccount;

  /// Web path: ui.app.stock.amountIs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'成交 {amount}'**
  String uiAppStockAmountIs(Object amount);

  /// Web path: ui.app.stock.feeIs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費 {amount}'**
  String uiAppStockFeeIs(Object amount);

  /// Web path: ui.app.stock.taxIs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'稅 {amount}'**
  String uiAppStockTaxIs(Object amount);

  /// Web path: ui.app.stock.youPay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要付'**
  String get uiAppStockYouPay;

  /// Web path: ui.app.stock.youGet
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會拿回'**
  String get uiAppStockYouGet;

  /// Web path: ui.app.stock.aboutOutcome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'大約賺賠'**
  String get uiAppStockAboutOutcome;

  /// Web path: ui.app.stock.needStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選一檔股票'**
  String get uiAppStockNeedStock;

  /// Web path: ui.app.stock.needShares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入大於 0 的股數'**
  String get uiAppStockNeedShares;

  /// Web path: ui.app.stock.needPrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入大於 0 的價格'**
  String get uiAppStockNeedPrice;

  /// Web path: ui.app.stock.feeInvalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費要是 0 以上的數字'**
  String get uiAppStockFeeInvalid;

  /// Web path: ui.app.stock.taxInvalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易稅要是 0 以上的數字'**
  String get uiAppStockTaxInvalid;

  /// Web path: ui.app.stock.tooMany
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超過持股，這天最多可以賣 {count} 股'**
  String uiAppStockTooMany(Object count);

  /// Web path: ui.app.stock.loadingRecords
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還在讀取之前的紀錄，讀到就會存'**
  String get uiAppStockLoadingRecords;

  /// Web path: ui.app.stock.recordsNeeded
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到帳戶或之前的紀錄，要先讀到才能存。內容都留著，等一下再按一次。'**
  String get uiAppStockRecordsNeeded;

  /// Web path: ui.app.stock.formLoadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到帳戶或之前的紀錄，要先讀到才能存。'**
  String get uiAppStockFormLoadFailed;

  /// Web path: ui.app.stock.savedBuy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已記 {name} 買進 {count} 股'**
  String uiAppStockSavedBuy(Object name, Object count);

  /// Web path: ui.app.stock.savedSell
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已記 {name} 賣出 {count} 股'**
  String uiAppStockSavedSell(Object name, Object count);

  /// Web path: ui.app.stock.savedEdit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已改好 {name}'**
  String uiAppStockSavedEdit(Object name);

  /// Web path: ui.app.stock.savedDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已記 {name} 股利'**
  String uiAppStockSavedDividend(Object name);

  /// Web path: ui.app.stock.deleteBuy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這筆買進？'**
  String get uiAppStockDeleteBuy;

  /// Web path: ui.app.stock.deleteSell
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這筆賣出？'**
  String get uiAppStockDeleteSell;

  /// Web path: ui.app.stock.deleteTradeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}，{date}，{count} 股，每股 {price}。股數、成本和損益會重新計算。'**
  String uiAppStockDeleteTradeHint(
    Object name,
    Object date,
    Object count,
    Object price,
  );

  /// Web path: ui.app.stock.batchOffline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上網路，還沒有刪。選取都留著，連線後再按一次。'**
  String get uiAppStockBatchOffline;

  /// Web path: ui.app.stock.batchNotSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器暫時沒有回應，還沒有刪。選取都留著，等一下再試一次。'**
  String get uiAppStockBatchNotSent;

  /// Web path: ui.app.stock.batchUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有收到回應，還不確定有沒有刪掉。請再按一次，會先查清楚，重複按結果也一樣。'**
  String get uiAppStockBatchUnsure;

  /// Web path: ui.app.stock.batchStill
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有收到回應。剛查過，還有 {count} 筆在帳上。選取都留著，請再按一次。'**
  String uiAppStockBatchStill(Object count);

  /// Web path: ui.app.stock.batchLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這些是另一本帳本的紀錄，請先換回那本帳本再刪。'**
  String get uiAppStockBatchLedger;

  /// Web path: ui.app.stock.batchShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}：選了 {count} 筆買進，刪掉後 {date} 的股數會不夠賣。'**
  String uiAppStockBatchShort(Object name, Object count, Object date);

  /// Web path: ui.app.stock.batchDayTrade
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}：{date} 有現股當沖賣出，選到的 {count} 筆買進要留著。'**
  String uiAppStockBatchDayTrade(Object name, Object date, Object count);

  /// Web path: ui.app.stock.batchOthers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 檔也一樣。'**
  String uiAppStockBatchOthers(Object count);

  /// Web path: ui.app.stock.batchKept
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部都沒有刪，選取都留著。'**
  String get uiAppStockBatchKept;

  /// Web path: ui.app.stock.saveUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經送出，但還不確定有沒有存好。先不要重新輸入，連線後按「查一下有沒有存好」，不會變成兩筆。'**
  String get uiAppStockSaveUnsure;

  /// Web path: ui.app.stock.saveAbsent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛才那次沒有存到。內容都留著，再按一次就會重新送出。'**
  String get uiAppStockSaveAbsent;

  /// Web path: ui.app.stock.saveOffline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上網路，還沒有存。內容都留著，連線後再按一次。'**
  String get uiAppStockSaveOffline;

  /// Web path: ui.app.stock.saveNotSent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器暫時沒有回應，還沒有存。內容都留著，等一下再試一次。'**
  String get uiAppStockSaveNotSent;

  /// Web path: ui.app.stock.changeUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還不確定有沒有改好。請再按一次，重複按結果也一樣。'**
  String get uiAppStockChangeUnsure;

  /// Web path: ui.app.stock.changedElsewhere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆剛才在別的地方改過，所以沒有存。請關掉後重新打開再改。'**
  String get uiAppStockChangedElsewhere;

  /// Web path: ui.app.stock.gone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆已經在別的地方刪掉了，沒有存到。'**
  String get uiAppStockGone;

  /// Web path: ui.app.stock.checkAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查一下有沒有存好'**
  String get uiAppStockCheckAgain;

  /// Web path: ui.app.stock.leaveUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還不確定有沒有存好，要先離開嗎？'**
  String get uiAppStockLeaveUnsure;

  /// Web path: ui.app.stock.leaveUnsureHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'離開後請到紀錄看看，沒有的話再記一次。'**
  String get uiAppStockLeaveUnsureHint;

  /// Web path: ui.app.stock.leave
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先離開'**
  String get uiAppStockLeave;

  /// Web path: ui.app.stock.cashTotalHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填實際入帳的金額'**
  String get uiAppStockCashTotalHint;

  /// Web path: ui.app.stock.giftShares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'配股'**
  String get uiAppStockGiftShares;

  /// Web path: ui.app.stock.heldThen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這天有 {count} 股'**
  String uiAppStockHeldThen(Object count);

  /// Web path: ui.app.stock.perShare
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平均每股 {amount} 元'**
  String uiAppStockPerShare(Object amount);

  /// Web path: ui.app.stock.perShareIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平均每股 {amount}'**
  String uiAppStockPerShareIn(Object amount);

  /// Web path: ui.app.stock.paidOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get uiAppStockPaidOn;

  /// Web path: ui.app.stock.paidInto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'入款帳戶'**
  String get uiAppStockPaidInto;

  /// Web path: ui.app.stock.notFilled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒填'**
  String get uiAppStockNotFilled;

  /// Web path: ui.app.stock.needDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金股利和配股至少填一個'**
  String get uiAppStockNeedDividend;

  /// Web path: ui.app.stock.needPaidInto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選股利入帳的帳戶'**
  String get uiAppStockNeedPaidInto;

  /// Web path: ui.app.stock.needReinvest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填再買進的股數和價格，金額不能超過現金股利'**
  String get uiAppStockNeedReinvest;

  /// Web path: ui.app.stock.reinvest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用股利再買進'**
  String get uiAppStockReinvest;

  /// Web path: ui.app.stock.reinvestHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'會自動加一筆買進'**
  String get uiAppStockReinvestHint;

  /// Web path: ui.app.stock.reinvestShares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'買進股數'**
  String get uiAppStockReinvestShares;

  /// Web path: ui.app.stock.reinvestPrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'買進價格'**
  String get uiAppStockReinvestPrice;

  /// Web path: ui.app.stock.editDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯股利'**
  String get uiAppStockEditDividend;

  /// Web path: ui.app.stock.deleteDividend
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這筆股利？'**
  String get uiAppStockDeleteDividend;

  /// Web path: ui.app.stock.deleteDividendHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}，{date}，{amount}。入帳帳戶的餘額會扣回這筆股利。'**
  String uiAppStockDeleteDividendHint(Object name, Object date, Object amount);

  /// Web path: ui.app.stock.deleteDividendGiftHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}，{date}，{amount}。這筆股利產生的買進也會一起刪掉，股數會變少。'**
  String uiAppStockDeleteDividendGiftHint(
    Object name,
    Object date,
    Object amount,
  );

  /// Web path: ui.app.stock.needSymbol
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入股票代號'**
  String get uiAppStockNeedSymbol;

  /// Web path: ui.app.stock.twSymbolWrong
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'台股代號是 1 到 8 個數字或英文字母'**
  String get uiAppStockTwSymbolWrong;

  /// Web path: ui.app.stock.usSymbolWrong
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'美股代號是英文字母開頭，例如 AAPL'**
  String get uiAppStockUsSymbolWrong;

  /// Web path: ui.app.stock.symbolMissing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查不到這個代號，請確認有沒有打錯。名稱可以自己填。'**
  String get uiAppStockSymbolMissing;

  /// Web path: ui.app.stock.stockType
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'類型'**
  String get uiAppStockStockType;

  /// Web path: ui.app.stock.stockTypeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出時的交易稅率不同'**
  String get uiAppStockStockTypeHint;

  /// Web path: ui.app.stock.stockTypeEditHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改類型後，沒有自己填過的交易稅會重新計算。'**
  String get uiAppStockStockTypeEditHint;

  /// Web path: ui.app.stock.markDelisted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標示為已下市'**
  String get uiAppStockMarkDelisted;

  /// Web path: ui.app.stock.delistHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後不會再查股價'**
  String get uiAppStockDelistHint;

  /// Web path: ui.app.stock.relist
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'取消已下市'**
  String get uiAppStockRelist;

  /// Web path: ui.app.stock.delistedDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 標示為已下市，之後不會再查股價'**
  String uiAppStockDelistedDone(Object name);

  /// Web path: ui.app.stock.relistedDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 取消已下市，之後會再查股價'**
  String uiAppStockRelistedDone(Object name);

  /// Web path: ui.app.stock.deleteStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這檔股票'**
  String get uiAppStockDeleteStock;

  /// Web path: ui.app.stock.deleteStockTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除 {name}？'**
  String uiAppStockDeleteStockTitle(Object name);

  /// Web path: ui.app.stock.deleteStockHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{trades} 筆買賣、{dividends} 筆股利和它的定期定額會一起刪掉，不能復原。'**
  String uiAppStockDeleteStockHint(Object trades, Object dividends);

  /// Web path: ui.app.stock.deleteStockAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'所有買賣、股利和它的定期定額會一起刪掉，不能復原。'**
  String get uiAppStockDeleteStockAll;

  /// Web path: ui.app.stock.addPlan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增定期定額'**
  String get uiAppStockAddPlan;

  /// Web path: ui.app.stock.editPlan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯定期定額'**
  String get uiAppStockEditPlan;

  /// Web path: ui.app.stock.planAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每次扣款'**
  String get uiAppStockPlanAmount;

  /// Web path: ui.app.stock.needPlanAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'輸入每次要扣的金額'**
  String get uiAppStockNeedPlanAmount;

  /// Web path: ui.app.stock.startsOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從哪天開始'**
  String get uiAppStockStartsOn;

  /// Web path: ui.app.stock.paidFrom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從哪個帳戶扣'**
  String get uiAppStockPaidFrom;

  /// Web path: ui.app.stock.everyDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每天'**
  String get uiAppStockEveryDay;

  /// Web path: ui.app.stock.everyWeek
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每{day}'**
  String uiAppStockEveryWeek(Object day);

  /// Web path: ui.app.stock.everyMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每月 {day} 日'**
  String uiAppStockEveryMonth(Object day);

  /// Web path: ui.app.stock.everyYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每年 {date}'**
  String uiAppStockEveryYear(Object date);

  /// Web path: ui.app.stock.weekday1
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'週一'**
  String get uiAppStockWeekday1;

  /// Web path: ui.app.stock.weekday2
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'週二'**
  String get uiAppStockWeekday2;

  /// Web path: ui.app.stock.weekday3
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'週三'**
  String get uiAppStockWeekday3;

  /// Web path: ui.app.stock.weekday4
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'週四'**
  String get uiAppStockWeekday4;

  /// Web path: ui.app.stock.weekday5
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'週五'**
  String get uiAppStockWeekday5;

  /// Web path: ui.app.stock.weekday6
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'週六'**
  String get uiAppStockWeekday6;

  /// Web path: ui.app.stock.weekday7
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'週日'**
  String get uiAppStockWeekday7;

  /// Web path: ui.app.stock.eachTime
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每次 {amount}'**
  String uiAppStockEachTime(Object amount);

  /// Web path: ui.app.stock.nextOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下次 {date}'**
  String uiAppStockNextOn(Object date);

  /// Web path: ui.app.stock.nextSoon
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等收盤價出來就會記下買進'**
  String get uiAppStockNextSoon;

  /// Web path: ui.app.stock.aboutShares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照現價大約買 {count} 股'**
  String uiAppStockAboutShares(Object count);

  /// Web path: ui.app.stock.planTooSmall
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現價 {price}，這個金額買不到 1 股，那次就不會買。'**
  String uiAppStockPlanTooSmall(Object price);

  /// Web path: ui.app.stock.willCatchUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始日在今天以前，會一次補記 {count} 次買進。'**
  String uiAppStockWillCatchUp(Object count);

  /// Web path: ui.app.stock.savedPlan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已存好 {name} 的定期定額'**
  String uiAppStockSavedPlan(Object name);

  /// Web path: ui.app.stock.deletePlan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這個定期定額？'**
  String get uiAppStockDeletePlan;

  /// Web path: ui.app.stock.deletePlanHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}，每次 {amount}。已經買進的紀錄會留著，之後不再買。'**
  String uiAppStockDeletePlanHint(Object name, Object amount);

  /// Web path: ui.app.stock.plansActive
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用中'**
  String get uiAppStockPlansActive;

  /// Web path: ui.app.stock.plansPaused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已暫停'**
  String get uiAppStockPlansPaused;

  /// Web path: ui.app.stock.paused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已暫停'**
  String get uiAppStockPaused;

  /// Web path: ui.app.stock.pausedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'恢復後從下一次開始買，暫停期間的不會補買。'**
  String get uiAppStockPausedHint;

  /// Web path: ui.app.stock.planSwitch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 定期定額'**
  String uiAppStockPlanSwitch(Object name);

  /// Web path: ui.app.stock.planPaused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已暫停 {name} 的定期定額'**
  String uiAppStockPlanPaused(Object name);

  /// Web path: ui.app.stock.planResumed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已恢復 {name} 的定期定額'**
  String uiAppStockPlanResumed(Object name);

  /// Web path: ui.app.stock.noPlans
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定時間買進，會自動幫你記下來'**
  String get uiAppStockNoPlans;

  /// Web path: ui.app.stock.noPlansHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定金額和日期，到了那天就照收盤價記一筆買進。'**
  String get uiAppStockNoPlansHint;

  /// Web path: ui.app.stock.noPlansNoStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先加入一檔股票，再設定定期定額。'**
  String get uiAppStockNoPlansNoStock;

  /// Web path: ui.app.stock.noPlansReadOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這本帳本還沒有定期定額。'**
  String get uiAppStockNoPlansReadOnly;

  /// Web path: ui.app.stock.next30Days
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接下來 30 天會扣'**
  String get uiAppStockNext30Days;

  /// Web path: ui.app.stock.nothingComing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有要扣的'**
  String get uiAppStockNothingComing;

  /// Web path: ui.app.stock.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部'**
  String get uiAppStockAll;

  /// Web path: ui.app.stock.allStocks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部股票'**
  String get uiAppStockAllStocks;

  /// Web path: ui.app.stock.noTrades
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有買賣紀錄'**
  String get uiAppStockNoTrades;

  /// Web path: ui.app.stock.noTradesHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記下第一筆買進，就會列在這裡。'**
  String get uiAppStockNoTradesHint;

  /// Web path: ui.app.stock.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month}月'**
  String uiAppStockMonth(Object month);

  /// Web path: ui.app.stock.yearMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年 {month} 月'**
  String uiAppStockYearMonth(Object year, Object month);

  /// Web path: ui.app.stock.year
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年'**
  String uiAppStockYear(Object year);

  /// Web path: ui.app.stock.earlierYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前一年'**
  String get uiAppStockEarlierYear;

  /// Web path: ui.app.stock.laterYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'後一年'**
  String get uiAppStockLaterYear;

  /// Web path: ui.app.stock.noDividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有股利紀錄'**
  String get uiAppStockNoDividends;

  /// Web path: ui.app.stock.noDividendsHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以自己記，或自動查持有期間發過的股利。'**
  String get uiAppStockNoDividendsHint;

  /// Web path: ui.app.stock.noDividendsReadOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這本帳本還沒有股利紀錄。'**
  String get uiAppStockNoDividendsReadOnly;

  /// Web path: ui.app.stock.noDividendYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年還沒有股利'**
  String uiAppStockNoDividendYear(Object year);

  /// Web path: ui.app.stock.receivedIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年已領'**
  String uiAppStockReceivedIn(Object year);

  /// Web path: ui.app.stock.stillComing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預計還會領 '**
  String get uiAppStockStillComing;

  /// Web path: ui.app.stock.received
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已領'**
  String get uiAppStockReceived;

  /// Web path: ui.app.stock.estimated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預估'**
  String get uiAppStockEstimated;

  /// Web path: ui.app.stock.estimatedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'預估是照去年同一個月每股發的金額，乘上現在的股數。不是公司公告的。'**
  String get uiAppStockEstimatedHint;

  /// Web path: ui.app.stock.byMonth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每個月'**
  String get uiAppStockByMonth;

  /// Web path: ui.app.stock.syncDividends
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動查股利'**
  String get uiAppStockSyncDividends;

  /// Web path: ui.app.stock.syncing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在查股利'**
  String get uiAppStockSyncing;

  /// Web path: ui.app.stock.syncHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照你持有的期間，把發過的股利補進來'**
  String get uiAppStockSyncHint;

  /// Web path: ui.app.stock.syncingHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要幾分鐘，可以先看別頁'**
  String get uiAppStockSyncingHint;

  /// Web path: ui.app.stock.synced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'補了 {count} 筆股利'**
  String uiAppStockSynced(Object count);

  /// Web path: ui.app.stock.syncedNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有要補的股利'**
  String get uiAppStockSyncedNone;

  /// Web path: ui.app.stock.syncUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒收到結果，伺服器可能還在查。過幾分鐘往下拉更新看看。'**
  String get uiAppStockSyncUnsure;

  /// Web path: ui.app.stock.reviewCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 筆要你確認'**
  String uiAppStockReviewCount(Object count);

  /// Web path: ui.app.stock.reviewHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自動查的時候沒有記下來'**
  String get uiAppStockReviewHint;

  /// Web path: ui.app.stock.reviewTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要確認的股利'**
  String get uiAppStockReviewTitle;

  /// Web path: ui.app.stock.noSales
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有賣出紀錄'**
  String get uiAppStockNoSales;

  /// Web path: ui.app.stock.noSalesHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出股票後，賺賠會列在這裡。'**
  String get uiAppStockNoSalesHint;

  /// Web path: ui.app.stock.byStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'依個股'**
  String get uiAppStockByStock;

  /// Web path: ui.app.stock.byYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'依年份'**
  String get uiAppStockByYear;

  /// Web path: ui.app.stock.bySale
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每一筆'**
  String get uiAppStockBySale;

  /// Web path: ui.app.stock.allYears
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部年份'**
  String get uiAppStockAllYears;

  /// Web path: ui.app.stock.soldTimes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出 {count} 次'**
  String uiAppStockSoldTimes(Object count);

  /// Web path: ui.app.stock.feeTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費'**
  String get uiAppStockFeeTitle;

  /// Web path: ui.app.stock.taxTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'賣出的交易稅'**
  String get uiAppStockTaxTitle;

  /// Web path: ui.app.stock.feeRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費率'**
  String get uiAppStockFeeRate;

  /// Web path: ui.app.stock.feeDiscount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'折扣'**
  String get uiAppStockFeeDiscount;

  /// Web path: ui.app.stock.feeMinLot
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整股最低'**
  String get uiAppStockFeeMinLot;

  /// Web path: ui.app.stock.feeMinOdd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'零股最低'**
  String get uiAppStockFeeMinOdd;

  /// Web path: ui.app.stock.taxStock
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'股票'**
  String get uiAppStockTaxStock;

  /// Web path: ui.app.stock.taxEtf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'ETF'**
  String get uiAppStockTaxEtf;

  /// Web path: ui.app.stock.taxWarrant
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'權證'**
  String get uiAppStockTaxWarrant;

  /// Web path: ui.app.stock.taxMin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最低'**
  String get uiAppStockTaxMin;

  /// Web path: ui.app.stock.zheUnit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'折'**
  String get uiAppStockZheUnit;

  /// Web path: ui.app.stock.yuanUnit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'元'**
  String get uiAppStockYuanUnit;

  /// Web path: ui.app.stock.feeExample
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例如成交 100,000 元：手續費 {fee} 元，賣出股票再加交易稅 {tax} 元。'**
  String uiAppStockFeeExample(Object fee, Object tax);

  /// Web path: ui.app.stock.settingPositive
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要大於 0，最多 {most}'**
  String uiAppStockSettingPositive(Object most);

  /// Web path: ui.app.stock.settingRange
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要是 0 到 {most}'**
  String uiAppStockSettingRange(Object most);

  /// Web path: ui.app.stock.settingWhole
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要是 0 到 {most} 的整數'**
  String uiAppStockSettingWhole(Object most);

  /// Web path: ui.app.stock.settingsSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已存好股票設定'**
  String get uiAppStockSettingsSaved;

  /// Web path: ui.app.stock.dayPartialUnknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有股票的漲跌還沒有資料，沒有算進去'**
  String get uiAppStockDayPartialUnknown;

  /// Web path: ui.app.stock.dayGain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{day}賺賠'**
  String uiAppStockDayGain(Object day);

  /// Web path: ui.app.stock.dividendUnknown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有外幣股利還沒有匯率，所以先不算總報酬'**
  String get uiAppStockDividendUnknown;

  /// Web path: ui.app.stock.noRateHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有 {currency} 的匯率，所以沒有算進總市值和總報酬。'**
  String uiAppStockNoRateHint(Object currency);

  /// Web path: ui.app.stock.falling
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'由大到小'**
  String get uiAppStockFalling;

  /// Web path: ui.app.stock.rising
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'由小到大'**
  String get uiAppStockRising;

  /// Web path: ui.app.stock.firstBuy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記第一筆買進'**
  String get uiAppStockFirstBuy;

  /// Web path: ui.app.stock.addOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只加入股票'**
  String get uiAppStockAddOnly;

  /// Web path: ui.app.stock.notHeld
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前沒有持股'**
  String get uiAppStockNotHeld;

  /// Web path: ui.app.stock.stockCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 檔'**
  String uiAppStockStockCount(Object count);

  /// Web path: ui.app.stock.pricesNone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'查不到股價，都保留原本的價格：{names}'**
  String uiAppStockPricesNone(Object names);

  /// Web path: ui.app.stock.pricesOffline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上網路，股價沒有更新'**
  String get uiAppStockPricesOffline;

  /// Web path: ui.app.stock.andMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等 {count} 檔'**
  String uiAppStockAndMore(Object count);

  /// Web path: ui.app.stock.costAll
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總成本'**
  String get uiAppStockCostAll;

  /// Web path: ui.app.stock.profitRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳面報酬率'**
  String get uiAppStockProfitRate;

  /// Web path: ui.app.stock.aboutTwd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'約當台幣'**
  String get uiAppStockAboutTwd;

  /// Web path: ui.app.stock.price
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現價'**
  String get uiAppStockPrice;

  /// Web path: ui.app.stock.us
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'美股'**
  String get uiAppStockUs;

  /// Web path: ui.app.stock.dividendMonths
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{months}配息'**
  String uiAppStockDividendMonths(Object months);

  /// Web path: ui.app.stock.netFee
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已扣手續費'**
  String get uiAppStockNetFee;

  /// Web path: ui.app.stock.netTax
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'、稅'**
  String get uiAppStockNetTax;

  /// Web path: ui.app.stock.eachPrice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每股 {price}'**
  String uiAppStockEachPrice(Object price);

  /// Web path: ui.app.stock.allRecords
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看全部 {count} 筆'**
  String uiAppStockAllRecords(Object count);

  /// Web path: ui.app.stock.canSell
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最多可以賣 {count} 股'**
  String uiAppStockCanSell(Object count);

  /// Web path: ui.app.stock.canSellLater
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後還有賣出，這天最多可以賣 {count} 股'**
  String uiAppStockCanSellLater(Object count);

  /// Web path: ui.app.stock.nothingToSell
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這天沒有持股可以賣'**
  String get uiAppStockNothingToSell;

  /// Web path: ui.app.stock.afterShares
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後持有 {count} 股'**
  String uiAppStockAfterShares(Object count);

  /// Web path: ui.app.stock.statusHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已下市的不會再查股價'**
  String get uiAppStockStatusHint;

  /// Web path: offlineDrafts.logoutWarning.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'仍有未送出的草稿'**
  String get offlineDraftsLogoutWarningTitle;

  /// Web path: offlineDrafts.logoutWarning.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你有 {count} 筆草稿尚未入帳。登出後草稿會保留在這台裝置，以同一個帳號登入時可以再次找到；它們不會自動入帳。'**
  String offlineDraftsLogoutWarningHint(Object count);

  /// Web path: ux.bookkeeping
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記帳'**
  String get uxBookkeeping;

  /// Web path: ux.reportOptions
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'報表選項'**
  String get uxReportOptions;

  /// Web path: ui.app.invest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投資'**
  String get uiAppInvest;

  /// Web path: ui.app.reports
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'報表'**
  String get uiAppReports;

  /// Web path: ui.app.navigation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'主要導覽'**
  String get uiAppNavigation;

  /// Web path: ui.app.addHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'長按可選支出、收入或轉帳'**
  String get uiAppAddHint;

  /// Web path: ui.app.addReadOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這本帳本是唯讀，不能記帳。可以切換到其他帳本，或請擁有者開放編輯。'**
  String get uiAppAddReadOnly;

  /// Web path: ui.app.ledgerShared
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共用帳本'**
  String get uiAppLedgerShared;

  /// Web path: ui.app.ledgerNow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前帳本：{name}'**
  String uiAppLedgerNow(Object name);

  /// Web path: ui.app.addToLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記到{name}'**
  String uiAppAddToLedger(Object name);

  /// Web path: ui.app.editNavTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇底部的兩格'**
  String get uiAppEditNavTitle;

  /// Web path: ui.app.editNavHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'首頁、記一筆和更多的位置固定。沒選的項目都在「更多」裡。'**
  String get uiAppEditNavHint;

  /// Web path: ui.app.navLeft
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'左邊'**
  String get uiAppNavLeft;

  /// Web path: ui.app.navRight
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'右邊'**
  String get uiAppNavRight;

  /// Web path: ui.app.navSwap
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'左右對調'**
  String get uiAppNavSwap;

  /// Web path: ui.app.hideAmounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'隱藏金額'**
  String get uiAppHideAmounts;

  /// Web path: ui.app.showAmounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示金額'**
  String get uiAppShowAmounts;

  /// Web path: ui.app.amountHidden
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額已隱藏'**
  String get uiAppAmountHidden;

  /// Web path: ui.app.up
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上漲 {amount}'**
  String uiAppUp(Object amount);

  /// Web path: ui.app.down
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下跌 {amount}'**
  String uiAppDown(Object amount);

  /// Web path: ui.app.undo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'復原'**
  String get uiAppUndo;

  /// Web path: ui.app.retry
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再試一次'**
  String get uiAppRetry;

  /// Web path: ui.app.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完成'**
  String get uiAppDone;

  /// Web path: ui.app.yesterday
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'昨天'**
  String get uiAppYesterday;

  /// Web path: ui.app.weekdays
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'週一,週二,週三,週四,週五,週六,週日'**
  String get uiAppWeekdays;

  /// Web path: ui.app.pickDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇日期'**
  String get uiAppPickDate;

  /// Web path: ui.app.loading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀取中'**
  String get uiAppLoading;

  /// Web path: ui.app.removeFilter
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除「{name}」'**
  String uiAppRemoveFilter(Object name);

  /// Web path: ui.app.errorTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫時讀不到資料'**
  String get uiAppErrorTitle;

  /// Web path: ui.app.errorBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你的資料沒有受影響。確認網路後再試一次。'**
  String get uiAppErrorBody;

  /// Web path: ui.app.progressUsed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已用 {used}%'**
  String uiAppProgressUsed(Object used);

  /// Web path: ui.app.progressKept
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'固定支出先留 {kept}%'**
  String uiAppProgressKept(Object kept);

  /// Web path: ui.app.progressOver
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'超出 {over}%'**
  String uiAppProgressOver(Object over);

  /// Web path: ui.app.gainColor
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'漲跌顏色'**
  String get uiAppGainColor;

  /// Web path: ui.app.gainRed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'紅漲綠跌'**
  String get uiAppGainRed;

  /// Web path: ui.app.gainGreen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綠漲紅跌'**
  String get uiAppGainGreen;

  /// Web path: ui.app.choose
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選擇'**
  String get uiAppChoose;

  /// Web path: ui.add.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好'**
  String get uiAddSave;

  /// Web path: ui.add.saveEdit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好修改'**
  String get uiAddSaveEdit;

  /// Web path: ui.add.editExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯支出'**
  String get uiAddEditExpense;

  /// Web path: ui.add.editIncome
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯收入'**
  String get uiAddEditIncome;

  /// Web path: ui.add.editTransfer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯轉帳'**
  String get uiAddEditTransfer;

  /// Web path: ui.add.amountIs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額 {amount} {currency}'**
  String uiAddAmountIs(Object amount, Object currency);

  /// Web path: ui.add.needAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先輸入金額'**
  String get uiAddNeedAmount;

  /// Web path: ui.add.notPositive
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額要大於 0'**
  String get uiAddNotPositive;

  /// Web path: ui.add.divideByZero
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不能除以 0'**
  String get uiAddDivideByZero;

  /// Web path: ui.add.tooBig
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額超過上限'**
  String get uiAddTooBig;

  /// Web path: ui.add.nowCommon
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個時間常用'**
  String get uiAddNowCommon;

  /// Web path: ui.add.common
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'常用分類'**
  String get uiAddCommon;

  /// Web path: ui.add.allCategories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部分類'**
  String get uiAddAllCategories;

  /// Web path: ui.add.needCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選一個分類'**
  String get uiAddNeedCategory;

  /// Web path: ui.add.noCategories
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有可以選的子分類。到「更多」的「分類管理」新增後就能記帳。'**
  String get uiAddNoCategories;

  /// Web path: ui.add.noChildren
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個分類底下還沒有子分類'**
  String get uiAddNoChildren;

  /// Web path: ui.add.searchCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋分類或店名'**
  String get uiAddSearchCategory;

  /// Web path: ui.add.categoryNotFound
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有符合的分類'**
  String get uiAddCategoryNotFound;

  /// Web path: ui.add.usedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記過「{shop}」'**
  String uiAddUsedAt(Object shop);

  /// Web path: ui.add.pickAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇帳戶'**
  String get uiAddPickAccount;

  /// Web path: ui.add.pickDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選日期'**
  String get uiAddPickDate;

  /// Web path: ui.add.note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'店名或備註'**
  String get uiAddNote;

  /// Web path: ui.add.tags
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標籤'**
  String get uiAddTags;

  /// Web path: ui.add.photos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片'**
  String get uiAddPhotos;

  /// Web path: ui.add.photoCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'照片 {count}'**
  String uiAddPhotoCount(Object count);

  /// Web path: ui.add.scan
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'掃收據'**
  String get uiAddScan;

  /// Web path: ui.add.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更多'**
  String get uiAddMore;

  /// Web path: ui.add.excludeHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不算進收支、預算和報表，帳戶餘額仍會變動'**
  String get uiAddExcludeHint;

  /// Web path: ui.add.searchTag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋或新增標籤'**
  String get uiAddSearchTag;

  /// Web path: ui.add.createTag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增「{name}」'**
  String uiAddCreateTag(Object name);

  /// Web path: ui.add.noTags
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有標籤，輸入名稱就能新增'**
  String get uiAddNoTags;

  /// Web path: ui.add.tagsFull
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'一筆最多 {count} 個標籤'**
  String uiAddTagsFull(Object count);

  /// Web path: ui.add.morePhotos
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再加照片'**
  String get uiAddMorePhotos;

  /// Web path: ui.add.viewPhoto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看大圖'**
  String get uiAddViewPhoto;

  /// Web path: ui.add.removePhoto
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'移除照片'**
  String get uiAddRemovePhoto;

  /// Web path: ui.add.photoDenied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有相機或相簿的權限。到手機的設定開啟後再試一次。'**
  String get uiAddPhotoDenied;

  /// Web path: ui.add.photosLost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次選的照片已經不在手機的暫存區，請重新加入。'**
  String get uiAddPhotosLost;

  /// Web path: ui.add.photosRejected
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易已經記好，但照片沒有上傳：{reason}'**
  String uiAddPhotosRejected(Object reason);

  /// Web path: ui.add.aboutTwd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'約 NT\${amount}'**
  String uiAddAboutTwd(Object amount);

  /// Web path: ui.add.systemRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用系統匯率'**
  String get uiAddSystemRate;

  /// Web path: ui.add.rate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率 {rate}'**
  String uiAddRate(Object rate);

  /// Web path: ui.add.rateManual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自訂匯率 {rate}'**
  String uiAddRateManual(Object rate);

  /// Web path: ui.add.feeRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費 {rate}%'**
  String uiAddFeeRate(Object rate);

  /// Web path: ui.add.feeManual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費 {amount}'**
  String uiAddFeeManual(Object amount);

  /// Web path: ui.add.rateTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯率與手續費'**
  String get uiAddRateTitle;

  /// Web path: ui.add.feeInvalid
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'手續費要是 0 以上的數字'**
  String get uiAddFeeInvalid;

  /// Web path: ui.add.searchCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋或輸入三個字母的代碼'**
  String get uiAddSearchCurrency;

  /// Web path: ui.add.useCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用 {currency}'**
  String uiAddUseCurrency(Object currency);

  /// Web path: ui.add.currencyFollowed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'幣別跟著帳戶改成 {currency} 了'**
  String uiAddCurrencyFollowed(Object currency);

  /// Web path: ui.add.currencyBack
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改回 {currency}'**
  String uiAddCurrencyBack(Object currency);

  /// Web path: ui.add.from
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉出'**
  String get uiAddFrom;

  /// Web path: ui.add.to
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉入'**
  String get uiAddTo;

  /// Web path: ui.add.swap
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉出和轉入對調'**
  String get uiAddSwap;

  /// Web path: ui.add.needFrom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇轉出帳戶'**
  String get uiAddNeedFrom;

  /// Web path: ui.add.needTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇轉入帳戶'**
  String get uiAddNeedTo;

  /// Web path: ui.add.crossCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'兩個帳戶的幣別不同，請分開記一筆支出和一筆收入'**
  String get uiAddCrossCurrency;

  /// Web path: ui.add.after
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉出後 {name} 剩下'**
  String uiAddAfter(Object name);

  /// Web path: ui.add.transferLocked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要換帳戶，請刪掉這筆轉帳後重新記。'**
  String get uiAddTransferLocked;

  /// Web path: ui.add.transferNoExtras
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'轉帳不能加標籤和照片，剛才選的不會存進去。'**
  String get uiAddTransferNoExtras;

  /// Web path: ui.add.continuous
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連續記帳'**
  String get uiAddContinuous;

  /// Web path: ui.add.continuousOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連續記帳中'**
  String get uiAddContinuousOn;

  /// Web path: ui.add.tally
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已記 {count} 筆'**
  String uiAddTally(Object count);

  /// Web path: ui.add.tallyDrafts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'草稿 {count} 筆'**
  String uiAddTallyDrafts(Object count);

  /// Web path: ui.add.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已記 {item}'**
  String uiAddSaved(Object item);

  /// Web path: ui.add.edited
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已改好 {item}'**
  String uiAddEdited(Object item);

  /// Web path: ui.add.todayTotal
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今天共 {amount}'**
  String uiAddTodayTotal(Object amount);

  /// Web path: ui.add.undone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已復原 {item}'**
  String uiAddUndone(Object item);

  /// Web path: ui.add.undoGone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一筆已經不在帳上了'**
  String get uiAddUndoGone;

  /// Web path: ui.add.undoOtherLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經換到別的帳本，沒有復原。切回原本的帳本後再刪除這一筆。'**
  String get uiAddUndoOtherLedger;

  /// Web path: ui.add.undoFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有復原成功，這一筆可能還在帳上。請到交易清單確認。'**
  String get uiAddUndoFailed;

  /// Web path: ui.add.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次可能已經記好，目前無法確認。內容都留著，連線後再按一次「存好」，不會變成兩筆。'**
  String get uiAddUnsure;

  /// Web path: ui.add.last
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次還沒存：{item}'**
  String uiAddLast(Object item);

  /// Web path: ui.add.resume
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接續'**
  String get uiAddResume;

  /// Web path: ui.add.offline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上伺服器，還不確定有沒有存到。內容都留著，連線後再按一次就好。'**
  String get uiAddOffline;

  /// Web path: ui.add.serverBusy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器暫時沒有回應。內容都留著，等一下再試一次。'**
  String get uiAddServerBusy;

  /// Web path: ui.add.refused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器沒有接受這次的內容。請檢查金額、分類與帳戶，再試一次。'**
  String get uiAddRefused;

  /// Web path: ui.add.oddReply
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收到的回應不對，可能是公共 Wi-Fi 要先登入。內容都留著，連上網路後再按一次，不會變成兩筆。'**
  String get uiAddOddReply;

  /// Web path: ui.add.scanFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有辨識成功，請自己輸入金額。'**
  String get uiAddScanFailed;

  /// Web path: ui.add.otherLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你已經換到別的帳本，這一筆記在原本的帳本。'**
  String get uiAddOtherLedger;

  /// Web path: ui.add.editGone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆已經在別的地方刪掉了，沒有存到。'**
  String get uiAddEditGone;

  /// Web path: ui.add.conflictTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這筆剛才在別的地方改過'**
  String get uiAddConflictTitle;

  /// Web path: ui.add.conflictHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先看現在的內容，再決定要留哪一個。'**
  String get uiAddConflictHint;

  /// Web path: ui.add.conflictLatest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在的內容'**
  String get uiAddConflictLatest;

  /// Web path: ui.add.conflictMine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你改的'**
  String get uiAddConflictMine;

  /// Web path: ui.add.conflictUseLatest
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改用現在的內容'**
  String get uiAddConflictUseLatest;

  /// Web path: ui.add.conflictUseMine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存我改的'**
  String get uiAddConflictUseMine;

  /// Web path: ui.add.discardTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'放棄這次的修改？'**
  String get uiAddDiscardTitle;

  /// Web path: ui.add.discard
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'放棄修改'**
  String get uiAddDiscard;

  /// Web path: ui.add.keepEditing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'繼續編輯'**
  String get uiAddKeepEditing;

  /// Web path: ui.add.keyAdd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加'**
  String get uiAddKeyAdd;

  /// Web path: ui.add.keySubtract
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'減'**
  String get uiAddKeySubtract;

  /// Web path: ui.add.keyMultiply
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'乘以'**
  String get uiAddKeyMultiply;

  /// Web path: ui.add.keyDivide
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'除以'**
  String get uiAddKeyDivide;

  /// Web path: ui.add.keyPoint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'小數點'**
  String get uiAddKeyPoint;

  /// Web path: ui.add.keyDelete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除一個數字，長按全部清除'**
  String get uiAddKeyDelete;

  /// Web path: ui.add.keyDoubleZero
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'兩個零'**
  String get uiAddKeyDoubleZero;

  /// Web path: ui.add.suggested
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建議'**
  String get uiAddSuggested;

  /// Web path: ui.add.stillLoading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'資料還在讀取，等一下再按一次。'**
  String get uiAddStillLoading;

  /// Web path: ui.add.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到帳戶和分類，現在還不能存。已經打的內容會留著。'**
  String get uiAddLoadFailed;

  /// Web path: ui.add.otherCurrency
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'其他幣別'**
  String get uiAddOtherCurrency;

  /// Web path: ui.add.currencyCode
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'三個字母的幣別代碼'**
  String get uiAddCurrencyCode;

  /// Web path: ui.add.noAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不指定帳戶'**
  String get uiAddNoAccount;

  /// Web path: ui.appHome.readOnly
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'唯讀'**
  String get uiAppHomeReadOnly;

  /// Web path: ui.appHome.search
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋交易'**
  String get uiAppHomeSearch;

  /// Web path: ui.appHome.todo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'待處理'**
  String get uiAppHomeTodo;

  /// Web path: ui.appHome.todoCount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'待處理，{count} 件'**
  String uiAppHomeTodoCount(Object count);

  /// Web path: ui.appHome.netWorth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總資產'**
  String get uiAppHomeNetWorth;

  /// Web path: ui.appHome.unpriced
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 檔股票沒有股價，沒算進去'**
  String uiAppHomeUnpriced(Object count);

  /// Web path: ui.appHome.noRate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{codes} 沒有匯率，沒算進去'**
  String uiAppHomeNoRate(Object codes);

  /// Web path: ui.appHome.recent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近交易'**
  String get uiAppHomeRecent;

  /// Web path: ui.appHome.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部'**
  String get uiAppHomeAll;

  /// Web path: ui.appHome.spending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'花在哪裡'**
  String get uiAppHomeSpending;

  /// Web path: ui.appHome.total
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共 {amount}'**
  String uiAppHomeTotal(Object amount);

  /// Web path: ui.appHome.rowMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多 {amount}'**
  String uiAppHomeRowMore(Object amount);

  /// Web path: ui.appHome.rowLess
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'少 {amount}'**
  String uiAppHomeRowLess(Object amount);

  /// Web path: ui.appHome.upcoming
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接下來 {days} 天'**
  String uiAppHomeUpcoming(Object days);

  /// Web path: ui.appHome.inDays
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{days} 天後'**
  String uiAppHomeInDays(Object days);

  /// Web path: ui.appHome.tomorrow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'明天'**
  String get uiAppHomeTomorrow;

  /// Web path: ui.appHome.cash
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現金與銀行'**
  String get uiAppHomeCash;

  /// Web path: ui.appHome.stocks
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'投資'**
  String get uiAppHomeStocks;

  /// Web path: ui.appHome.debt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信用卡欠款'**
  String get uiAppHomeDebt;

  /// Web path: ui.appHome.vsMonthEnd
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'比上月底'**
  String get uiAppHomeVsMonthEnd;

  /// Web path: ui.appHome.worthMissing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有些月份缺股價或匯率，沒有畫出來'**
  String get uiAppHomeWorthMissing;

  /// Web path: ui.appHome.accounts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶'**
  String get uiAppHomeAccounts;

  /// Web path: ui.appHome.heatmap
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每日消費'**
  String get uiAppHomeHeatmap;

  /// Web path: ui.appHome.heatmapHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'點一天看金額，再點一次看明細'**
  String get uiAppHomeHeatmapHint;

  /// Web path: ui.appHome.bookProfit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳面損益'**
  String get uiAppHomeBookProfit;

  /// Web path: ui.appHome.holdings
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'持股'**
  String get uiAppHomeHoldings;

  /// Web path: ui.appHome.goals
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目標'**
  String get uiAppHomeGoals;

  /// Web path: ui.appHome.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一塊暫時讀不到'**
  String get uiAppHomeFailed;

  /// Web path: ui.appHome.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯首頁'**
  String get uiAppHomeEdit;

  /// Web path: ui.appHome.editHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'大數字、小卡和待處理固定在最上面。按住左邊的點可以拉動，也可以按上下鍵換順序。'**
  String get uiAppHomeEditHint;

  /// Web path: ui.appHome.editReset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'恢復預設'**
  String get uiAppHomeEditReset;

  /// Web path: ui.appHome.editUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}往上移'**
  String uiAppHomeEditUp(Object name);

  /// Web path: ui.appHome.editDown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name}往下移'**
  String uiAppHomeEditDown(Object name);

  /// Web path: ui.appHome.editShow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'顯示{name}'**
  String uiAppHomeEditShow(Object name);

  /// Web path: ui.appHome.editDrag
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拉動{name}'**
  String uiAppHomeEditDrag(Object name);

  /// Web path: ui.appHome.editSavedHere
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先存在這台裝置，連上網路後會同步'**
  String get uiAppHomeEditSavedHere;

  /// Web path: ui.appHome.stale
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新失敗，先顯示 {time} 的資料'**
  String uiAppHomeStale(Object time);

  /// Web path: ui.appHome.offline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有網路，先顯示 {time} 的資料'**
  String uiAppHomeOffline(Object time);

  /// Web path: ui.appHome.waiting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新中，先顯示 {time} 的資料'**
  String uiAppHomeWaiting(Object time);

  /// Web path: ui.appHome.firstFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到首頁，你的紀錄沒有受影響'**
  String get uiAppHomeFirstFailed;

  /// Web path: ui.app.old.server.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這裡還讀不到'**
  String get uiAppOldServerTitle;

  /// Web path: ui.app.old.server.body
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器還是舊的版本，要等它更新才看得到這裡。你的資料都還在，請稍後再試，或請管理員更新。'**
  String get uiAppOldServerBody;

  /// Web path: ui.app.old.server.act
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器還是舊的版本，還不能這樣做，什麼都沒有改變。請稍後再試，或請管理員更新。'**
  String get uiAppOldServerAct;

  /// Web path: ui.appFile.unreadable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到這個檔案，請重新選一次。'**
  String get uiAppFileUnreadable;

  /// Web path: ui.appFile.noRoom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案放不進這支手機，可能是空間不夠。清出一些空間後再試一次。'**
  String get uiAppFileNoRoom;

  /// Web path: ui.appFile.notSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'檔案沒有存好。可能是空間不夠，或那個位置不能存。請換個位置再試一次。'**
  String get uiAppFileNotSaved;

  /// Web path: ui.appFile.noScreen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這支手機打不開選檔案的畫面。'**
  String get uiAppFileNoScreen;

  /// Web path: ui.app.old.server.home
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器還是舊的版本，所以讀不到首頁。請稍後再試，或請管理員更新。記帳和其他頁面照常能用。'**
  String get uiAppOldServerHome;

  /// Web path: ui.app.old.server.stale
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器還是舊的版本，這是 {time} 的內容。請稍後再試，或請管理員更新。'**
  String uiAppOldServerStale(Object time);

  /// Web path: ui.app.old.server.total
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器還是舊的版本，暫時算不出總資產。帳戶和記帳照常能用。'**
  String get uiAppOldServerTotal;

  /// Web path: ui.appHome.firstOffline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有網路，連上後會自動更新'**
  String get uiAppHomeFirstOffline;

  /// Web path: ui.appHome.calc
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月怎麼算的'**
  String uiAppHomeCalc(Object month);

  /// Web path: ui.appHome.calcOpen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看怎麼算的'**
  String get uiAppHomeCalcOpen;

  /// Web path: ui.appHome.calcBudget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總預算'**
  String get uiAppHomeCalcBudget;

  /// Web path: ui.appHome.balance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'結餘'**
  String get uiAppHomeBalance;

  /// Web path: ui.appHome.month
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月'**
  String uiAppHomeMonth(Object month);

  /// Web path: ui.appHome.worthYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'近一年'**
  String get uiAppHomeWorthYear;

  /// Web path: ui.appHome.manageLedgers
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'管理帳本'**
  String get uiAppHomeManageLedgers;

  /// Web path: ux.editPrimaryNavigation
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯常用導覽'**
  String get uxEditPrimaryNavigation;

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

  /// Web path: ui.api.who
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一頁是給會寫程式、或在用自動化工具的人。只想記帳的話用不到，不用設定。'**
  String get uiApiWho;

  /// Web path: ui.api.copy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'複製'**
  String get uiApiCopy;

  /// Web path: ui.api.copied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已複製'**
  String get uiApiCopied;

  /// Web path: ui.api.keptMyself
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我已經自己存好了'**
  String get uiApiKeptMyself;

  /// Web path: ui.api.keptClose
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好了，關閉'**
  String get uiApiKeptClose;

  /// Web path: ui.api.lost
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，所以看不到這次的內容。再試一次會先把剛才可能建好的那一個作廢，再給你新的。'**
  String get uiApiLost;

  /// Web path: ui.api.name
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'名稱'**
  String get uiApiName;

  /// Web path: ui.api.needName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入名稱'**
  String get uiApiNeedName;

  /// Web path: ui.api.created
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立'**
  String get uiApiCreated;

  /// Web path: ui.api.lastUsed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後使用'**
  String get uiApiLastUsed;

  /// Web path: ui.api.neverUsed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒用過'**
  String get uiApiNeverUsed;

  /// Web path: ui.api.expires
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'到期'**
  String get uiApiExpires;

  /// Web path: ui.api.noExpiry
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不會到期'**
  String get uiApiNoExpiry;

  /// Web path: ui.api.lastUsedAt
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最後使用 {time}'**
  String uiApiLastUsedAt(Object time);

  /// Web path: ui.api.expiresOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date} 到期'**
  String uiApiExpiresOn(Object date);

  /// Web path: ui.api.expiresSoon
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{days} 天後到期'**
  String uiApiExpiresSoon(Object days);

  /// Web path: ui.api.expiresToday
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今天到期'**
  String get uiApiExpiresToday;

  /// Web path: ui.api.expiredOn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{date} 已到期'**
  String uiApiExpiredOn(Object date);

  /// Web path: ui.api.period
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以用多久'**
  String get uiApiPeriod;

  /// Web path: ui.api.days30
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'30 天'**
  String get uiApiDays30;

  /// Web path: ui.api.days90
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'90 天'**
  String get uiApiDays90;

  /// Web path: ui.api.days365
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'1 年'**
  String get uiApiDays365;

  /// Web path: ui.api.custom
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自己選日期'**
  String get uiApiCustom;

  /// Web path: ui.api.until
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用到哪一天'**
  String get uiApiUntil;

  /// Web path: ui.api.needDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請選今天以後的日期'**
  String get uiApiNeedDate;

  /// Web path: ui.api.past
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經不能用的（{count}）'**
  String uiApiPast(Object count);

  /// Web path: ui.api.revoked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已撤銷'**
  String get uiApiRevoked;

  /// Web path: ui.api.revoke
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷'**
  String get uiApiRevoke;

  /// Web path: ui.api.token.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'API 權杖'**
  String get uiApiTokenTitle;

  /// Web path: ui.api.token.intro
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'像一把鑰匙，讓你自己的程式讀寫記帳資料。每把只給需要的權限。'**
  String get uiApiTokenIntro;

  /// Web path: ui.api.token.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增權杖'**
  String get uiApiTokenAdd;

  /// Web path: ui.api.token.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有權杖'**
  String get uiApiTokenEmpty;

  /// Web path: ui.api.token.nameHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'寫給誰用的，之後才認得出來，例如「家裡的自動化」。'**
  String get uiApiTokenNameHint;

  /// Web path: ui.api.token.canRead
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以看'**
  String get uiApiTokenCanRead;

  /// Web path: ui.api.token.canWrite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以改'**
  String get uiApiTokenCanWrite;

  /// Web path: ui.api.token.needScope
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'至少勾一個'**
  String get uiApiTokenNeedScope;

  /// Web path: ui.api.token.create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立權杖'**
  String get uiApiTokenCreate;

  /// Web path: ui.api.token.once
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'權杖建好了，現在就複製'**
  String get uiApiTokenOnce;

  /// Web path: ui.api.token.onceHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這串文字只會出現這一次，關掉後誰都看不到。拿到它的人就能讀寫你勾選的資料，不要貼給別人。'**
  String get uiApiTokenOnceHint;

  /// Web path: ui.api.token.scopes
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可以做什麼'**
  String get uiApiTokenScopes;

  /// Web path: ui.api.token.starts
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開頭'**
  String get uiApiTokenStarts;

  /// Web path: ui.api.token.revokeTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷這個權杖？'**
  String get uiApiTokenRevokeTitle;

  /// Web path: ui.api.token.revokeEffect
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用這個權杖的程式會立刻連不上。'**
  String get uiApiTokenRevokeEffect;

  /// Web path: ui.api.token.revokeKeep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經記好的帳都不受影響。'**
  String get uiApiTokenRevokeKeep;

  /// Web path: ui.api.token.revokeNoUndo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'撤銷後不能恢復，要用就得重新建立一個。'**
  String get uiApiTokenRevokeNoUndo;

  /// Web path: ui.api.token.revokeDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已撤銷「{name}」'**
  String uiApiTokenRevokeDone(Object name);

  /// Web path: ui.api.hook.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Webhook'**
  String get uiApiHookTitle;

  /// Web path: ui.api.hook.intro
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'交易有變動時，主動通知你的程式。'**
  String get uiApiHookIntro;

  /// Web path: ui.api.hook.add
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增 Webhook'**
  String get uiApiHookAdd;

  /// Web path: ui.api.hook.edit
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'編輯 Webhook'**
  String get uiApiHookEdit;

  /// Web path: ui.api.hook.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有 Webhook'**
  String get uiApiHookEmpty;

  /// Web path: ui.api.hook.url
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'通知到哪個網址'**
  String get uiApiHookUrl;

  /// Web path: ui.api.hook.urlHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要用 https:// 開頭，而且從網路上連得到，不能是家裡或公司內部的網址。'**
  String get uiApiHookUrlHint;

  /// Web path: ui.api.hook.needUrl
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請輸入網址'**
  String get uiApiHookNeedUrl;

  /// Web path: ui.api.hook.badUrl
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網址要用 https:// 開頭'**
  String get uiApiHookBadUrl;

  /// Web path: ui.api.hook.events
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'什麼時候通知'**
  String get uiApiHookEvents;

  /// Web path: ui.api.hook.needEvent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'至少勾一個'**
  String get uiApiHookNeedEvent;

  /// Web path: ui.api.hook.created
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新增交易時'**
  String get uiApiHookCreated;

  /// Web path: ui.api.hook.updated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'修改交易時'**
  String get uiApiHookUpdated;

  /// Web path: ui.api.hook.deleted
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除交易時'**
  String get uiApiHookDeleted;

  /// Web path: ui.api.hook.create
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'建立 Webhook'**
  String get uiApiHookCreate;

  /// Web path: ui.api.hook.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已改好'**
  String get uiApiHookSaved;

  /// Web path: ui.api.hook.once
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'Webhook 建好了，現在就複製密鑰'**
  String get uiApiHookOnce;

  /// Web path: ui.api.hook.onceHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'密鑰只會出現這一次。你的程式用它確認通知真的是 AssetPilot 送的。'**
  String get uiApiHookOnceHint;

  /// Web path: ui.api.hook.secret
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'簽章密鑰'**
  String get uiApiHookSecret;

  /// Web path: ui.api.hook.how
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'怎麼確認是 AssetPilot 送的'**
  String get uiApiHookHow;

  /// Web path: ui.api.hook.how1
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每次通知都帶這個標頭：'**
  String get uiApiHookHow1;

  /// Web path: ui.api.hook.how2
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把 t 的數字、一個半形句點、收到的原始內容接起來，用密鑰算 HMAC-SHA256，結果要和 v1 相同。'**
  String get uiApiHookHow2;

  /// Web path: ui.api.hook.how3
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'t 和現在差超過 5 分鐘就不要收，避免有人重送舊的通知。'**
  String get uiApiHookHow3;

  /// Web path: ui.api.hook.ok
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次送到 {time}'**
  String uiApiHookOk(Object time);

  /// Web path: ui.api.hook.bad
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上次沒送到 {time}'**
  String uiApiHookBad(Object time);

  /// Web path: ui.api.hook.never
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒送過'**
  String get uiApiHookNever;

  /// Web path: ui.api.hook.off
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已停用'**
  String get uiApiHookOff;

  /// Web path: ui.api.hook.on
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'送出通知'**
  String get uiApiHookOn;

  /// Web path: ui.api.hook.onHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'關掉後不再送，排隊中的也會取消。'**
  String get uiApiHookOnHint;

  /// Web path: ui.api.hook.recent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最近送出的'**
  String get uiApiHookRecent;

  /// Web path: ui.api.hook.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有送過。交易有變動時就會出現在這裡。'**
  String get uiApiHookNone;

  /// Web path: ui.api.hook.retry
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒送到會自動再試，最多 5 次，不用自己重送。'**
  String get uiApiHookRetry;

  /// Web path: ui.api.hook.sent
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'送到了'**
  String get uiApiHookSent;

  /// Web path: ui.api.hook.waiting
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等一下再試'**
  String get uiApiHookWaiting;

  /// Web path: ui.api.hook.queued
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等著送出'**
  String get uiApiHookQueued;

  /// Web path: ui.api.hook.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒送到'**
  String get uiApiHookFailed;

  /// Web path: ui.api.hook.tries
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'試了 {count} 次'**
  String uiApiHookTries(Object count);

  /// Web path: ui.api.hook.why.redirect
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方把網址轉到別的地方。請直接填最後的網址。'**
  String get uiApiHookWhyRedirect;

  /// Web path: ui.api.hook.why.refused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方拒絕，可能是需要登入或沒有權限（{code}）。'**
  String uiApiHookWhyRefused(Object code);

  /// Web path: ui.api.hook.why.missing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方說沒有這個網址（{code}）。請檢查網址。'**
  String uiApiHookWhyMissing(Object code);

  /// Web path: ui.api.hook.why.rejected
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方不接受這個通知（{code}）。'**
  String uiApiHookWhyRejected(Object code);

  /// Web path: ui.api.hook.why.broken
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方的伺服器出錯（{code}）。'**
  String uiApiHookWhyBroken(Object code);

  /// Web path: ui.api.hook.why.slow
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方太久沒有回應。'**
  String get uiApiHookWhySlow;

  /// Web path: ui.api.hook.why.host
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到這個網址的主機。請檢查網址。'**
  String get uiApiHookWhyHost;

  /// Web path: ui.api.hook.why.private
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網址指向內部網路，為了安全不會送出。'**
  String get uiApiHookWhyPrivate;

  /// Web path: ui.api.hook.why.secret
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'密鑰讀不出來了。請刪除這個 Webhook，再重新建立。'**
  String get uiApiHookWhySecret;

  /// Web path: ui.api.hook.why.stopped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個 Webhook 停用了，所以沒有送。'**
  String get uiApiHookWhyStopped;

  /// Web path: ui.api.hook.why.certificate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方網站的安全憑證有問題。'**
  String get uiApiHookWhyCertificate;

  /// Web path: ui.api.hook.why.unreachable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上對方的伺服器。'**
  String get uiApiHookWhyUnreachable;

  /// Web path: ui.api.hook.delTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'刪除這個 Webhook？'**
  String get uiApiHookDelTitle;

  /// Web path: ui.api.hook.delEffect
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後有交易變動，不會再通知這個網址。'**
  String get uiApiHookDelEffect;

  /// Web path: ui.api.hook.delLog
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'送出的紀錄也會一起刪除，不能復原。'**
  String get uiApiHookDelLog;

  /// Web path: ui.api.hook.delDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已刪除 Webhook'**
  String get uiApiHookDelDone;

  /// Web path: ui.appApi.copyFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有複製到。請長按上面的文字，選起來自己複製。'**
  String get uiAppApiCopyFailed;

  /// Web path: ui.appApi.secretCopyFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有複製到。再按一次，還是不行就自己抄下來。'**
  String get uiAppApiSecretCopyFailed;

  /// Web path: features.invoices.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票'**
  String get featuresInvoicesTitle;

  /// Web path: ui.invoices.period
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年 {from}–{to} 月'**
  String uiInvoicesPeriod(Object year, Object from, Object to);

  /// Web path: ui.invoices.offline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在沒有網路，還沒有送出。連上網路後再試一次。'**
  String get uiInvoicesOffline;

  /// Web path: ui.invoices.serverFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器暫時沒有回應，還沒有改。請稍後再試一次。'**
  String get uiInvoicesServerFailed;

  /// Web path: ui.invoices.notSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認過了，剛才那次沒有存進去。請再試一次。'**
  String get uiInvoicesNotSaved;

  /// Web path: ui.invoices.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有存好。連上網路後再試一次，不會重複。'**
  String get uiInvoicesUnsure;

  /// Web path: ui.invoices.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有發票'**
  String get uiInvoicesNone;

  /// Web path: ui.invoices.allDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票都對好了'**
  String get uiInvoicesAllDone;

  /// Web path: ui.invoices.skippedOf
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'另外 {count} 張放在「不處理」，不算在待確認裡。'**
  String uiInvoicesSkippedOf(Object count);

  /// Web path: ui.invoices.start
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'開始確認'**
  String get uiInvoicesStart;

  /// Web path: ui.invoices.stale
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫時讀不到最新的發票，下面是之前讀到的內容。'**
  String get uiInvoicesStale;

  /// Web path: ui.invoices.tab.todo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'待確認'**
  String get uiInvoicesTabTodo;

  /// Web path: ui.invoices.tab.linked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已綁定'**
  String get uiInvoicesTabLinked;

  /// Web path: ui.invoices.tab.skipped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不處理'**
  String get uiInvoicesTabSkipped;

  /// Web path: ui.invoices.tab.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部'**
  String get uiInvoicesTabAll;

  /// Web path: ui.invoices.search
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋店名、號碼、金額'**
  String get uiInvoicesSearch;

  /// Web path: ui.invoices.periodFilter
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'期別'**
  String get uiInvoicesPeriodFilter;

  /// Web path: ui.invoices.everyPeriod
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'所有期別'**
  String get uiInvoicesEveryPeriod;

  /// Web path: ui.invoices.found
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找到 {count} 張'**
  String uiInvoicesFound(Object count);

  /// Web path: ui.invoices.searching
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在讀取更早的發票…目前找到 {count} 張'**
  String uiInvoicesSearching(Object count);

  /// Web path: ui.invoices.shown
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已顯示 {count} 張，共 {total} 張'**
  String uiInvoicesShown(Object count, Object total);

  /// Web path: ui.invoices.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再看 50 張'**
  String get uiInvoicesMore;

  /// Web path: ui.invoices.status.linked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已綁定支出'**
  String get uiInvoicesStatusLinked;

  /// Web path: ui.invoices.status.covered
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整張用禮券付清'**
  String get uiInvoicesStatusCovered;

  /// Web path: ui.invoices.status.skipped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你選了不處理'**
  String get uiInvoicesStatusSkipped;

  /// Web path: ui.invoices.status.zero
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總額 0 元，不用綁定'**
  String get uiInvoicesStatusZero;

  /// Web path: ui.invoices.status.no_match
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到同一天、同金額的支出'**
  String get uiInvoicesStatusNo_match;

  /// Web path: ui.invoices.status.multiple_matches
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同一天有好幾筆同金額，要你選'**
  String get uiInvoicesStatusMultiple_matches;

  /// Web path: ui.invoices.status.released
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除過綁定，要你選'**
  String get uiInvoicesStatusReleased;

  /// Web path: ui.invoices.status.pending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'等你確認是哪一筆'**
  String get uiInvoicesStatusPending;

  /// Web path: ui.invoices.empty.todo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'都確認完了'**
  String get uiInvoicesEmptyTodo;

  /// Web path: ui.invoices.empty.todoHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拿到新發票時，對不上的會出現在這裡。'**
  String get uiInvoicesEmptyTodoHint;

  /// Web path: ui.invoices.empty.linked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有綁定的發票'**
  String get uiInvoicesEmptyLinked;

  /// Web path: ui.invoices.empty.linkedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票綁到支出後，會列在這裡。'**
  String get uiInvoicesEmptyLinkedHint;

  /// Web path: ui.invoices.empty.skipped
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有不處理的發票'**
  String get uiInvoicesEmptySkipped;

  /// Web path: ui.invoices.empty.skippedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選了不處理的發票會放在這裡，隨時可以找回來。'**
  String get uiInvoicesEmptySkippedHint;

  /// Web path: ui.invoices.empty.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有發票'**
  String get uiInvoicesEmptyAll;

  /// Web path: ui.invoices.empty.allHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新發票後會列在這裡。'**
  String get uiInvoicesEmptyAllHint;

  /// Web path: ui.invoices.empty.nothing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有發票'**
  String get uiInvoicesEmptyNothing;

  /// Web path: ui.invoices.empty.nothingHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選一期，按「更新發票」就會拿到。'**
  String get uiInvoicesEmptyNothingHint;

  /// Web path: ui.invoices.empty.filtered
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有符合的發票'**
  String get uiInvoicesEmptyFiltered;

  /// Web path: ui.invoices.empty.clear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除搜尋與期別'**
  String get uiInvoicesEmptyClear;

  /// Web path: ui.invoices.shared.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票只在個人帳本'**
  String get uiInvoicesSharedTitle;

  /// Web path: ui.invoices.shared.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'電子發票是你個人的，共用帳本的成員看不到。切換到個人帳本就能處理。'**
  String get uiInvoicesSharedHint;

  /// Web path: ui.invoices.shared.switch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'切換到個人帳本'**
  String get uiInvoicesSharedSwitch;

  /// Web path: ui.invoices.sync.period
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'要更新哪一期'**
  String get uiInvoicesSyncPeriod;

  /// Web path: ui.invoices.sync.start
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更新發票'**
  String get uiInvoicesSyncStart;

  /// Web path: ui.invoices.sync.busy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在向發票存摺拿資料，可能要一兩分鐘。離開這一頁也會繼續做完。'**
  String get uiInvoicesSyncBusy;

  /// Web path: ui.invoices.sync.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{period}多了 {count} 張發票'**
  String uiInvoicesSyncDone(Object period, Object count);

  /// Web path: ui.invoices.sync.nothing
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{period}沒有新的發票'**
  String uiInvoicesSyncNothing(Object period);

  /// Web path: ui.invoices.sync.matched
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有 {count} 張自動綁到同一天、同金額的支出。'**
  String uiInvoicesSyncMatched(Object count);

  /// Web path: ui.invoices.sync.running
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在更新中'**
  String get uiInvoicesSyncRunning;

  /// Web path: ui.invoices.sync.runningHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'另一個分頁或裝置已經開始更新。等一下再回來看清單。'**
  String get uiInvoicesSyncRunningHint;

  /// Web path: ui.invoices.sync.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有更新完'**
  String get uiInvoicesSyncUnsure;

  /// Web path: ui.invoices.sync.unsureHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'伺服器可能還在做。過一兩分鐘再看清單，或再更新一次，不會重複。'**
  String get uiInvoicesSyncUnsureHint;

  /// Web path: ui.invoices.sync.failed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{period}的發票沒有更新'**
  String uiInvoicesSyncFailed(Object period);

  /// Web path: ui.invoices.settings.open
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票設定'**
  String get uiInvoicesSettingsOpen;

  /// Web path: ui.invoices.settings.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票設定'**
  String get uiInvoicesSettingsTitle;

  /// Web path: ui.invoices.settings.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好設定'**
  String get uiInvoicesSettingsSave;

  /// Web path: ui.invoices.settings.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票設定已存好'**
  String get uiInvoicesSettingsSaved;

  /// Web path: ui.invoices.settings.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到發票存摺的連線狀態，暫時不能更新發票。'**
  String get uiInvoicesSettingsLoadFailed;

  /// Web path: ui.invoices.settings.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有存好。連上網路後再存一次。'**
  String get uiInvoicesSettingsUnsure;

  /// Web path: ui.invoices.settings.serverTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這台伺服器還不能連發票存摺'**
  String get uiInvoicesSettingsServerTitle;

  /// Web path: ui.invoices.settings.serverHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'需要管理員先在伺服器設定加密金鑰。已經有的發票仍然可以綁定。'**
  String get uiInvoicesSettingsServerHint;

  /// Web path: ui.invoices.settings.connectTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有連上發票存摺'**
  String get uiInvoicesSettingsConnectTitle;

  /// Web path: ui.invoices.settings.connectHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連上之後，載具裡的發票會自動拿來和支出配對。'**
  String get uiInvoicesSettingsConnectHint;

  /// Web path: ui.invoices.settings.connect
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'設定連線'**
  String get uiInvoicesSettingsConnect;

  /// Web path: ui.invoices.settings.token
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票存摺唯讀金鑰'**
  String get uiInvoicesSettingsToken;

  /// Web path: ui.invoices.settings.tokenSaved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經存好了'**
  String get uiInvoicesSettingsTokenSaved;

  /// Web path: ui.invoices.settings.tokenPlaceholder
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'inv_…'**
  String get uiInvoicesSettingsTokenPlaceholder;

  /// Web path: ui.invoices.settings.tokenHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'在發票存摺 App 建立。只能讀取發票，不能改你的資料。'**
  String get uiInvoicesSettingsTokenHint;

  /// Web path: ui.invoices.settings.tokenKeep
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'留白就沿用原本的金鑰。'**
  String get uiInvoicesSettingsTokenKeep;

  /// Web path: ui.invoices.settings.method
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'新發票的品項金額怎麼算'**
  String get uiInvoicesSettingsMethod;

  /// Web path: ui.invoices.settings.proportionalHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有折抵時，依品項價格的比例分到每一項。'**
  String get uiInvoicesSettingsProportionalHint;

  /// Web path: ui.invoices.settings.manualHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每一項實付多少，由你自己填。'**
  String get uiInvoicesSettingsManualHint;

  /// Web path: ui.invoices.settings.disconnect
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除連線'**
  String get uiInvoicesSettingsDisconnect;

  /// Web path: ui.invoices.settings.disconnectAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'解除發票存摺的連線？'**
  String get uiInvoicesSettingsDisconnectAsk;

  /// Web path: ui.invoices.settings.disconnectHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'之後不會再拿到新發票。已經拿到的發票和綁定都會留著。想再連上時，要重新貼一次金鑰。'**
  String get uiInvoicesSettingsDisconnectHint;

  /// Web path: ui.invoices.settings.disconnected
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已解除連線，原本的發票都還在'**
  String get uiInvoicesSettingsDisconnected;

  /// Web path: ui.invoices.panel.decide
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認發票'**
  String get uiInvoicesPanelDecide;

  /// Web path: ui.invoices.panel.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'發票明細'**
  String get uiInvoicesPanelTitle;

  /// Web path: ui.invoices.position
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第 {at} 張，共 {of} 張待確認'**
  String uiInvoicesPosition(Object at, Object of);

  /// Web path: ui.invoices.gone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這張發票已經不在了'**
  String get uiInvoicesGone;

  /// Web path: ui.invoices.goneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'可能在別的裝置刪掉了。關上後再看一次清單。'**
  String get uiInvoicesGoneHint;

  /// Web path: ui.invoices.loadFailed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'讀不到這張發票'**
  String get uiInvoicesLoadFailed;

  /// Web path: ui.invoices.noNote
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有寫備註'**
  String get uiInvoicesNoNote;

  /// Web path: ui.invoices.linkedTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁到這筆支出'**
  String get uiInvoicesLinkedTo;

  /// Web path: ui.invoices.openExpense
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看這筆支出'**
  String get uiInvoicesOpenExpense;

  /// Web path: ui.invoices.match.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'是哪一筆支出？'**
  String get uiInvoicesMatchTitle;

  /// Web path: ui.invoices.match.best
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'最可能是這一筆'**
  String get uiInvoicesMatchBest;

  /// Web path: ui.invoices.match.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'前 3 天到後 7 天都沒有像的支出。可能還沒記，可以記成新的一筆。'**
  String get uiInvoicesMatchNone;

  /// Web path: ui.invoices.match.bind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁到這一筆'**
  String get uiInvoicesMatchBind;

  /// Web path: ui.invoices.match.bindShort
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁定'**
  String get uiInvoicesMatchBindShort;

  /// Web path: ui.invoices.match.bindTo
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁到「{name}」'**
  String uiInvoicesMatchBindTo(Object name);

  /// Web path: ui.invoices.match.other
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'都不是，用日期找'**
  String get uiInvoicesMatchOther;

  /// Web path: ui.invoices.match.find
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用日期找別的支出'**
  String get uiInvoicesMatchFind;

  /// Web path: ui.invoices.match.looking
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在找…'**
  String get uiInvoicesMatchLooking;

  /// Web path: ui.invoices.why.sameDay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'同一天'**
  String get uiInvoicesWhySameDay;

  /// Web path: ui.invoices.why.later
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'晚 {count} 天記帳'**
  String uiInvoicesWhyLater(Object count);

  /// Web path: ui.invoices.why.earlier
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'早 {count} 天記帳'**
  String uiInvoicesWhyEarlier(Object count);

  /// Web path: ui.invoices.why.sameAmount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'金額一樣'**
  String get uiInvoicesWhySameAmount;

  /// Web path: ui.invoices.why.less
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'少 {amount}，可能用了折抵'**
  String uiInvoicesWhyLess(Object amount);

  /// Web path: ui.invoices.why.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'多 {amount}'**
  String uiInvoicesWhyMore(Object amount);

  /// Web path: ui.invoices.why.sameShop
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'店名相同'**
  String get uiInvoicesWhySameShop;

  /// Web path: ui.invoices.bound
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{shop}的發票已綁到 {date} 的 {amount}'**
  String uiInvoicesBound(Object shop, Object date, Object amount);

  /// Web path: ui.invoices.undone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已復原，{shop}的發票回到待確認'**
  String uiInvoicesUndone(Object shop);

  /// Web path: ui.invoices.reboundUndone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已復原，{shop}的發票綁回原本的支出'**
  String uiInvoicesReboundUndone(Object shop);

  /// Web path: ui.invoices.undoUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有復原。請看這張發票現在的狀態。'**
  String get uiInvoicesUndoUnsure;

  /// Web path: ui.invoices.unbound
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{shop}的發票已解除綁定，支出還在'**
  String uiInvoicesUnbound(Object shop);

  /// Web path: ui.invoices.move.open
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改綁別筆'**
  String get uiInvoicesMoveOpen;

  /// Web path: ui.invoices.move.cancel
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不改了'**
  String get uiInvoicesMoveCancel;

  /// Web path: ui.invoices.skip.button
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'不處理'**
  String get uiInvoicesSkipButton;

  /// Web path: ui.invoices.skip.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{shop}的發票移到「不處理」'**
  String uiInvoicesSkipDone(Object shop);

  /// Web path: ui.invoices.skip.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你選了不處理'**
  String get uiInvoicesSkipTitle;

  /// Web path: ui.invoices.skip.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有記帳，也沒有刪掉發票。之後改變主意，隨時可以放回待確認。'**
  String get uiInvoicesSkipHint;

  /// Web path: ui.invoices.skip.back
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'放回待確認'**
  String get uiInvoicesSkipBack;

  /// Web path: ui.invoices.skip.undone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{shop}的發票放回待確認了'**
  String uiInvoicesSkipUndone(Object shop);

  /// Web path: ui.invoices.covered.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整張用禮券付清'**
  String get uiInvoicesCoveredTitle;

  /// Web path: ui.invoices.covered.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有實際付錢，所以不用綁定支出。要改的話，打開下面的「付款與品項分類」。'**
  String get uiInvoicesCoveredHint;

  /// Web path: ui.invoices.zero.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總額是 0 元'**
  String get uiInvoicesZeroTitle;

  /// Web path: ui.invoices.zero.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有付錢，不用綁定支出。'**
  String get uiInvoicesZeroHint;

  /// Web path: ui.invoices.record.open
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記成新的一筆'**
  String get uiInvoicesRecordOpen;

  /// Web path: ui.invoices.record.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記成新的一筆支出'**
  String get uiInvoicesRecordTitle;

  /// Web path: ui.invoices.record.hint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記好之後會自動綁上這張發票。'**
  String get uiInvoicesRecordHint;

  /// Web path: ui.invoices.record.filled
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類和帳戶照你上次在這家店的紀錄填好了，記好之後會自動綁上這張發票。'**
  String get uiInvoicesRecordFilled;

  /// Web path: ui.invoices.record.amount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'實付金額'**
  String get uiInvoicesRecordAmount;

  /// Web path: ui.invoices.record.amountHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用了折抵就改成真正付的錢。'**
  String get uiInvoicesRecordAmountHint;

  /// Web path: ui.invoices.record.amountWrong
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請填大於 0 的整數金額'**
  String get uiInvoicesRecordAmountWrong;

  /// Web path: ui.invoices.record.date
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'日期'**
  String get uiInvoicesRecordDate;

  /// Web path: ui.invoices.record.note
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'備註'**
  String get uiInvoicesRecordNote;

  /// Web path: ui.invoices.record.category
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'分類'**
  String get uiInvoicesRecordCategory;

  /// Web path: ui.invoices.record.noCategory
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先不分類'**
  String get uiInvoicesRecordNoCategory;

  /// Web path: ui.invoices.record.account
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳戶'**
  String get uiInvoicesRecordAccount;

  /// Web path: ui.invoices.record.noAccount
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先不選帳戶'**
  String get uiInvoicesRecordNoAccount;

  /// Web path: ui.invoices.record.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好並綁定'**
  String get uiInvoicesRecordSave;

  /// Web path: ui.invoices.record.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已記好 {name} {amount}，也綁上發票了'**
  String uiInvoicesRecordDone(Object name, Object amount);

  /// Web path: ui.invoices.record.undone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已復原，剛記的那一筆刪掉了'**
  String get uiInvoicesRecordUndone;

  /// Web path: ui.invoices.record.unsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有記好。內容都留著，連上網路後再按一次「存好並綁定」，不會記成兩筆。'**
  String get uiInvoicesRecordUnsure;

  /// Web path: ui.invoices.record.otherLedger
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已經換到別的帳本，沒有記。請切回個人帳本再試一次。'**
  String get uiInvoicesRecordOtherLedger;

  /// Web path: ui.invoices.record.notBound
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這一筆已經記好了，只是還沒綁上發票。{reason}'**
  String uiInvoicesRecordNotBound(Object reason);

  /// Web path: ui.invoices.record.bindAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再綁一次'**
  String get uiInvoicesRecordBindAgain;

  /// Web path: ui.invoices.pay.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'付款與品項分類'**
  String get uiInvoicesPayTitle;

  /// Web path: ui.invoices.pay.pending
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有金額要確認'**
  String get uiInvoicesPayPending;

  /// Web path: ui.invoices.pay.unallocated
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒分到品項：'**
  String get uiInvoicesPayUnallocated;

  /// Web path: ui.invoices.pay.voucherHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用禮券或點數折掉的錢，沒有就留白。'**
  String get uiInvoicesPayVoucherHint;

  /// Web path: ui.invoices.pay.covered
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'整張都用禮券付清'**
  String get uiInvoicesPayCovered;

  /// Web path: ui.invoices.pay.coveredHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有實際付錢，不用綁定支出。每台裝置都看得到。'**
  String get uiInvoicesPayCoveredHint;

  /// Web path: ui.invoices.pay.proportional
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'依價格比例分'**
  String get uiInvoicesPayProportional;

  /// Web path: ui.invoices.pay.manual
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'自己填'**
  String get uiInvoicesPayManual;

  /// Web path: ui.invoices.pay.bindFirst
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'綁到支出、知道實際付了多少之後，才能填每一項的金額。'**
  String get uiInvoicesPayBindFirst;

  /// Web path: ui.invoices.pay.sum
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已填'**
  String get uiInvoicesPaySum;

  /// Web path: ui.invoices.pay.wholeVoucher
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'禮券折抵請填整數金額'**
  String get uiInvoicesPayWholeVoucher;

  /// Web path: ui.invoices.pay.mustAddUp
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每個品項都要填整數金額，加起來要等於實際付的錢'**
  String get uiInvoicesPayMustAddUp;

  /// Web path: ui.invoices.pay.save
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'存好修改'**
  String get uiInvoicesPaySave;

  /// Web path: ui.invoices.pay.saved
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'付款與品項分類已存好'**
  String get uiInvoicesPaySaved;

  /// Web path: features.invoices.unknownSeller
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'店家未提供'**
  String get featuresInvoicesUnknownSeller;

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

  /// Web path: features.invoices.transactionDate
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'支出日期'**
  String get featuresInvoicesTransactionDate;

  /// Web path: features.invoices.noExpenses
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這天沒有可綁定的支出'**
  String get featuresInvoicesNoExpenses;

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
  /// **'你的資料都還在，可能是伺服器暫時沒有回應。'**
  String get asyncStateFailedHint;

  /// Web path: asyncState.offlineTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'連不上網路'**
  String get asyncStateOfflineTitle;

  /// Web path: asyncState.offlineHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你的資料都還在。確認網路連線後再試一次。'**
  String get asyncStateOfflineHint;

  /// Web path: asyncState.forbiddenTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有權限'**
  String get asyncStateForbiddenTitle;

  /// Web path: ui.core.today
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今天'**
  String get uiCoreToday;

  /// Web path: ui.core.yesterday
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'昨天'**
  String get uiCoreYesterday;

  /// Web path: ui.core.optional
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選填'**
  String get uiCoreOptional;

  /// Web path: ui.core.errorHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你的資料都還在，可能是網路或伺服器暫時沒有回應。'**
  String get uiCoreErrorHint;

  /// Web path: ui.guide.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'更多教學'**
  String get uiGuideMore;

  /// Web path: ui.guide.replay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'重播動畫'**
  String get uiGuideReplay;

  /// Web path: ui.guide.play
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'播放示範'**
  String get uiGuidePlay;

  /// Web path: ui.guide.previous
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上一步'**
  String get uiGuidePrevious;

  /// Web path: ui.guide.back
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'回到入門教學'**
  String get uiGuideBack;

  /// Web path: ui.guide.example
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'示範資料，不會寫入帳本'**
  String get uiGuideExample;

  /// Web path: ui.guide.practice
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'試記午餐'**
  String get uiGuidePractice;

  /// Web path: ui.guide.done
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已試記'**
  String get uiGuideDone;

  /// Web path: ui.guide.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'使用教學'**
  String get uiGuideTitle;

  /// Web path: ui.guide.search
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'搜尋教學'**
  String get uiGuideSearch;

  /// Web path: ui.guide.all
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'全部'**
  String get uiGuideAll;

  /// Web path: ui.guide.complete
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'標為已學'**
  String get uiGuideComplete;

  /// Web path: ui.guide.completed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已學完'**
  String get uiGuideCompleted;

  /// Web path: ui.guide.empty
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'找不到相關教學，試試其他關鍵字。'**
  String get uiGuideEmpty;

  /// Web path: ui.guide.progress
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已學'**
  String get uiGuideProgress;

  /// Web path: ui.guide.nextLesson
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'下一課'**
  String get uiGuideNextLesson;

  /// Web path: ui.guide.prevLesson
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'上一課'**
  String get uiGuidePrevLesson;

  /// Web path: ui.guide.topics
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'教學目錄'**
  String get uiGuideTopics;

  /// Web path: ui.guide.web
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網頁'**
  String get uiGuideWeb;

  /// Web path: ui.guide.app
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'App'**
  String get uiGuideApp;

  /// Web path: ui.guide.result
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'確認結果'**
  String get uiGuideResult;

  /// Web path: ui.guide.reset
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'取消已學'**
  String get uiGuideReset;

  /// Web path: ui.guide.clearSearch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'清除搜尋'**
  String get uiGuideClearSearch;

  /// Web path: ui.guide.progressUnavailable
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'目前無法保存教學進度，請稍後再試。'**
  String get uiGuideProgressUnavailable;

  /// Web path: ui.ledgers.join.from
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 邀請你一起記「{ledger}」'**
  String uiLedgersJoinFrom(Object name, Object ledger);

  /// Web path: ui.ledgers.join.canEditor
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加入後，你可以記帳和修改。'**
  String get uiLedgersJoinCanEditor;

  /// Web path: ui.ledgers.join.canViewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'加入後，你只能看，不能新增或修改。'**
  String get uiLedgersJoinCanViewer;

  /// Web path: ui.ledgers.join.seen
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'帳本裡的人會看到你的名字和信箱。你的個人帳本還是只有你看得到。'**
  String get uiLedgersJoinSeen;

  /// Web path: ui.ledgers.join.until
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{when} 到期'**
  String uiLedgersJoinUntil(Object when);

  /// Web path: ui.ledgers.join.soon
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'快到期了，{when} 之後就不能用。'**
  String uiLedgersJoinSoon(Object when);

  /// Web path: ui.ledgers.join.later
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'晚點再說'**
  String get uiLedgersJoinLater;

  /// Web path: ui.ledgers.join.laterDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請還留著，在「待處理」裡找得到'**
  String get uiLedgersJoinLaterDone;

  /// Web path: ui.ledgers.join.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 個邀請'**
  String uiLedgersJoinMore(Object count);

  /// Web path: ui.ledgers.join.look
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看邀請'**
  String get uiLedgersJoinLook;

  /// Web path: ui.ledgers.join.reading
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'正在讀取邀請…'**
  String get uiLedgersJoinReading;

  /// Web path: ui.ledgers.join.unread
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在讀不到這個邀請。'**
  String get uiLedgersJoinUnread;

  /// Web path: ui.ledgers.join.decline
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拒絕'**
  String get uiLedgersJoinDecline;

  /// Web path: ui.ledgers.join.declineName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拒絕「{ledger}」的邀請'**
  String uiLedgersJoinDeclineName(Object ledger);

  /// Web path: ui.ledgers.join.declineTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拒絕這個邀請？'**
  String get uiLedgersJoinDeclineTitle;

  /// Web path: ui.ledgers.join.declineGone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請會從你這裡消失，也不會再提醒'**
  String get uiLedgersJoinDeclineGone;

  /// Web path: ui.ledgers.join.declineTold
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方會看到你選擇不加入'**
  String get uiLedgersJoinDeclineTold;

  /// Web path: ui.ledgers.join.declineAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'改變主意的話，請對方再邀請一次'**
  String get uiLedgersJoinDeclineAgain;

  /// Web path: ui.ledgers.join.declineAction
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'拒絕邀請'**
  String get uiLedgersJoinDeclineAction;

  /// Web path: ui.ledgers.join.declined
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'已拒絕「{ledger}」的邀請'**
  String uiLedgersJoinDeclined(Object ledger);

  /// Web path: ui.ledgers.join.declineUnsure
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒收到回應，不確定有沒有拒絕。邀請還在的話，再按一次就好。'**
  String get uiLedgersJoinDeclineUnsure;

  /// Web path: ui.ledgers.join.wrongAsk
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'想用現在這個帳號加入，就把信箱傳給對方，請對方改邀請這個信箱。'**
  String get uiLedgersJoinWrongAsk;

  /// Web path: ui.ledgers.join.relay
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你用 Apple 的「隱藏我的電子郵件」登入，所以信箱和邀請上的不一樣。'**
  String get uiLedgersJoinRelay;

  /// Web path: ui.ledgers.join.switch
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'換帳號登入'**
  String get uiLedgersJoinSwitch;

  /// Web path: ui.ledgers.join.copyMine
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'複製我的信箱'**
  String get uiLedgersJoinCopyMine;

  /// Web path: ui.ledgers.join.expiredTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個邀請過期了'**
  String get uiLedgersJoinExpiredTitle;

  /// Web path: ui.ledgers.join.expired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{when} 到期的。想加入「{ledger}」，請 {name} 再邀請一次。'**
  String uiLedgersJoinExpired(Object when, Object ledger, Object name);

  /// Web path: ui.ledgers.join.revokedTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個邀請收回了'**
  String get uiLedgersJoinRevokedTitle;

  /// Web path: ui.ledgers.join.revoked
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'想加入「{ledger}」的話，先問問 {name}。'**
  String uiLedgersJoinRevoked(Object ledger, Object name);

  /// Web path: ui.ledgers.join.brokenTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個連結不完整'**
  String get uiLedgersJoinBrokenTitle;

  /// Web path: ui.ledgers.join.broken
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'網址可能被切斷了。不用找連結，用收到邀請的信箱登入，邀請會自己出現。'**
  String get uiLedgersJoinBroken;

  /// Web path: ui.ledgers.join.open
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'打開這本帳'**
  String get uiLedgersJoinOpen;

  /// Web path: ui.ledgers.join.noneTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個信箱沒有等待中的邀請'**
  String get uiLedgersJoinNoneTitle;

  /// Web path: ui.ledgers.join.none
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你現在用 {email} 登入。邀請可能寄到你的另一個信箱，或已經過期、被收回。'**
  String uiLedgersJoinNone(Object email);

  /// Web path: ui.ledgers.welcome.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你加入「{ledger}」了'**
  String uiLedgersWelcomeTitle(Object ledger);

  /// Web path: ui.ledgers.welcome.editor
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在記的帳會放進這本，大家都看得到。要記自己的，從左上角換回個人帳本。'**
  String get uiLedgersWelcomeEditor;

  /// Web path: ui.ledgers.welcome.viewer
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你看得到這本帳全部的內容，不能新增或修改。要記自己的，從左上角換回個人帳本。'**
  String get uiLedgersWelcomeViewer;

  /// Web path: ui.ledgers.welcome.members
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看有誰'**
  String get uiLedgersWelcomeMembers;

  /// Web path: ui.ledgers.inviteTooSoon
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'今天已經寄給這個信箱好幾次了，明天再寄。急的話，把文字複製起來自己傳。'**
  String get uiLedgersInviteTooSoon;

  /// Web path: ui.ledgers.sentTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請好了，跟對方說一聲'**
  String get uiLedgersSentTitle;

  /// Web path: ui.ledgers.sentBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'信寄到 {email} 了。對方用這個信箱登入就看得到邀請，不一定要點信。'**
  String uiLedgersSentBody(Object email);

  /// Web path: ui.ledgers.sentNoMail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請建立好了，但信沒有寄出去。對方用 {email} 登入還是看得到，請把下面的文字傳給對方。'**
  String uiLedgersSentNoMail(Object email);

  /// Web path: ui.ledgers.share.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再提醒對方一次'**
  String get uiLedgersShareTitle;

  /// Web path: ui.ledgers.share.body
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'對方用 {email} 登入，就會看到邀請。'**
  String uiLedgersShareBody(Object email);

  /// Web path: ui.ledgers.share.label
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'傳給對方的文字'**
  String get uiLedgersShareLabel;

  /// Web path: ui.ledgers.share.text
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'我在 AssetPilot 邀請你一起記「{ledger}」。用 {email} 登入，就會看到邀請：\n{url}'**
  String uiLedgersShareText(Object ledger, Object email, Object url);

  /// Web path: ui.ledgers.share.line
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用 LINE 傳'**
  String get uiLedgersShareLine;

  /// Web path: ui.ledgers.share.copy
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'複製文字'**
  String get uiLedgersShareCopy;

  /// Web path: ui.ledgers.share.copied
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'複製好了，貼給對方就可以'**
  String get uiLedgersShareCopied;

  /// Web path: ui.ledgers.share.more
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'用別的方式傳'**
  String get uiLedgersShareMore;

  /// Web path: ui.ledgers.share.mail
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再寄一次信'**
  String get uiLedgersShareMail;

  /// Web path: ui.ledgers.share.safe
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'只有用這個信箱登入的人能加入，轉傳出去也不會讓別人進來。'**
  String get uiLedgersShareSafe;

  /// Web path: ui.ledgers.remind
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再提醒'**
  String get uiLedgersRemind;

  /// Web path: ui.ledgers.remindName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再提醒 {email}'**
  String uiLedgersRemindName(Object email);

  /// Web path: ui.ledgers.inviteExpired
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{role}・{when} 過期了'**
  String uiLedgersInviteExpired(Object role, Object when);

  /// Web path: ui.ledgers.inviteRefused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{role}・對方選擇不加入'**
  String uiLedgersInviteRefused(Object role);

  /// Web path: ui.ledgers.inviteAgain
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再邀請一次'**
  String get uiLedgersInviteAgain;

  /// Web path: ui.ledgers.inviteAgainName
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再邀請一次：{email}'**
  String uiLedgersInviteAgainName(Object email);

  /// Web path: ui.ledgers.memberJoined
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{name} 加入「{ledger}」了'**
  String uiLedgersMemberJoined(Object name, Object ledger);

  /// Web path: ui.entry.login.inviteAs
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請用 {email} 登入，才能加入。'**
  String uiEntryLoginInviteAs(Object email);

  /// Web path: ui.entry.login.inviteAny
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'請用收到邀請的那個信箱登入。'**
  String get uiEntryLoginInviteAny;

  /// Web path: ui.entry.login.inviteFirst
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'第一次來，登入就會建立帳號。用 Apple 登入時，不要選「隱藏我的電子郵件」，信箱才對得上。'**
  String get uiEntryLoginInviteFirst;

  /// Web path: ui.entry.login.inviteNotAllowed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請還留著。把這個畫面傳給邀請你的人，請網站管理員開放你的信箱，再登入一次就能加入。'**
  String get uiEntryLoginInviteNotAllowed;

  /// Web path: ui.settings.notify.shared
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'共用帳本'**
  String get uiSettingsNotifyShared;

  /// Web path: ui.settings.notify.sharedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有人邀請你，或有人加入你的共用帳本時'**
  String get uiSettingsNotifySharedHint;

  /// Web path: ui.ledgers.join.unverifiedTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有帳本邀請，先確認信箱是你的'**
  String get uiLedgersJoinUnverifiedTitle;

  /// Web path: ui.ledgers.join.unverified
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'邀請信寄到你登入用的信箱了，點信裡的連結，就看得到是誰、哪一本帳。找不到信的話，用同一個信箱的 Google 或 Apple 再登入一次。'**
  String get uiLedgersJoinUnverified;

  /// Web path: ui.ledgers.join.refusedTitle
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你拒絕過這個邀請'**
  String get uiLedgersJoinRefusedTitle;

  /// Web path: ui.ledgers.join.refused
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'想加入「{ledger}」的話，請 {name} 再邀請一次。'**
  String uiLedgersJoinRefused(Object ledger, Object name);

  /// Web path: ui.ledgers.join.noneIn
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'你已經加入「{ledger}」了，直接打開就能用。'**
  String uiLedgersJoinNoneIn(Object ledger);

  /// Web path: ui.ledgers.act.declined
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'選擇不加入帳本'**
  String get uiLedgersActDeclined;

  /// Web path: ui.shell.todo.invites
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{count} 個帳本邀請還沒回覆'**
  String uiShellTodoInvites(Object count);

  /// Web path: ui.shell.todo.inviteHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒回覆，{when} 到期'**
  String uiShellTodoInviteHint(Object when);

  /// Web path: ui.home.todo.invite
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'「{ledger}」的邀請還沒回覆'**
  String uiHomeTodoInvite(Object ledger);

  /// Web path: ui.app.ledgers.otherMailbox
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'剛才用的信箱和這個帳號的不同，還看不到邀請。請改點信裡的連結。'**
  String get uiAppLedgersOtherMailbox;

  /// Web path: ui.guide.pause
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'暫停示範'**
  String get uiGuidePause;

  /// Web path: ui.admin.signup.invitedAdmin
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例外：收到超級管理員寄的帳本邀請，也能建立帳號。'**
  String get uiAdminSignupInvitedAdmin;

  /// Web path: ui.admin.signup.invitedMember
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'例外：收到帳本邀請的人，也能建立帳號。'**
  String get uiAdminSignupInvitedMember;

  /// Web path: ui.start.body
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'打金額、點分類、按「存好」。記錯了可以馬上復原。'**
  String get uiStartBody;

  /// Web path: ui.start.title
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'把首頁準備好'**
  String get uiStartTitle;

  /// Web path: ui.start.why
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再填兩個數字，首頁就能告訴你還能花多少、總共有多少。'**
  String get uiStartWhy;

  /// Web path: ui.start.left
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還有 {count} 件'**
  String uiStartLeft(Object count);

  /// Web path: ui.start.next
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'接著做下面幾件'**
  String get uiStartNext;

  /// Web path: ui.start.record
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記下第一筆'**
  String get uiStartRecord;

  /// Web path: ui.start.budget
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月想花多少？'**
  String get uiStartBudget;

  /// Web path: ui.start.budgetHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'先抓一個大概，隨時能改。'**
  String get uiStartBudgetHint;

  /// Web path: ui.start.budgetBoth
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'這個月快結束了，會連下個月一起設好。'**
  String get uiStartBudgetBoth;

  /// Web path: ui.start.budgetDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月還能花 {amount}'**
  String uiStartBudgetDone(Object month, Object amount);

  /// Web path: ui.start.balance
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'現在有多少錢？'**
  String get uiStartBalance;

  /// Web path: ui.start.balanceHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填上現在的金額，總資產才會對。'**
  String get uiStartBalanceHint;

  /// Web path: ui.start.balanceMore
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'再加一個銀行帳戶'**
  String get uiStartBalanceMore;

  /// Web path: ui.start.balanceDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'總資產 {amount}'**
  String uiStartBalanceDone(Object amount);

  /// Web path: ui.start.recurring
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'每個月固定要付什麼？'**
  String get uiStartRecurring;

  /// Web path: ui.start.recurringHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'房租、電話費、訂閱設一次，時間到就自動記好。'**
  String get uiStartRecurringHint;

  /// Web path: ui.start.finished
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'完成'**
  String get uiStartFinished;

  /// Web path: ui.start.hide
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收起來'**
  String get uiStartHide;

  /// Web path: ui.start.hidden
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'收起來了'**
  String get uiStartHidden;

  /// Web path: ui.start.notKept
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'沒有收好，下次打開還會看到。'**
  String get uiStartNotKept;

  /// Web path: ui.start.allDone
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'首頁準備好了'**
  String get uiStartAllDone;

  /// Web path: ui.start.allDoneHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'平常按＋記帳就好，其他功能用到再看。'**
  String get uiStartAllDoneHint;

  /// Web path: ui.start.ok
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'知道了'**
  String get uiStartOk;

  /// Web path: ui.start.back
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'好久不見，上次記到 {date}'**
  String uiStartBack(Object date);

  /// Web path: ui.start.backBody
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'從今天接著記就好，中間的不用補。'**
  String get uiStartBackBody;

  /// Web path: ui.start.today
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記今天的'**
  String get uiStartToday;

  /// Web path: ui.start.missed
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'匯入漏掉的紀錄'**
  String get uiStartMissed;

  /// Web path: ui.start.last
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'看上次的紀錄'**
  String get uiStartLast;

  /// Web path: ui.start.day
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{month} 月 {day} 日'**
  String uiStartDay(Object month, Object day);

  /// Web path: ui.start.dayOfYear
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'{year} 年 {month} 月 {day} 日'**
  String uiStartDayOfYear(Object year, Object month, Object day);

  /// Web path: ui.home.welcome.shared
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'還沒有人記帳'**
  String get uiHomeWelcomeShared;

  /// Web path: ui.home.welcome.sharedHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'記下第一筆，大家都看得到。'**
  String get uiHomeWelcomeSharedHint;

  /// Web path: ui.home.welcome.viewerHint
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'有人記帳以後，這裡就會出現。'**
  String get uiHomeWelcomeViewerHint;

  /// Web path: ui.appStart.fill
  ///
  /// In zh_Hant_TW, this message translates to:
  /// **'填金額'**
  String get uiAppStartFill;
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
