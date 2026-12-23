// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get notificationCaptureTitle => '手機通知自動記帳';

  @override
  String get notificationCaptureEnable => '接收消費通知';

  @override
  String get notificationCaptureEnableHint =>
      '由捷徑接收所選 App 的通知，在這支 iPhone 建立待確認草稿。';

  @override
  String get notificationCaptureUnavailable => '管理員尚未開放辨識服務。';

  @override
  String get notificationCaptureService => '辨識服務';

  @override
  String get notificationCaptureConsentTitle => '允許分享消費通知？';

  @override
  String notificationCaptureConsentBody(String service, String model) {
    return '你選取的 App 送出消費通知時，AssetPilot 會篩選並遮蔽卡號、帳號等資料，再將來源、標題、副標題、內文、時間與帳號設定的時區送到 $service 的 $model 模型辨識。辨識內容依該服務的資料政策處理。草稿存在這支 iPhone，你可以隨時在這裡關閉。';
  }

  @override
  String get notificationCaptureAgree => '同意並啟用';

  @override
  String get notificationCaptureRecent => '最近一次接收';

  @override
  String get notificationCaptureNoRecent => '還沒收到通知。';

  @override
  String get notificationCaptureSetup => '設定 iPhone 捷徑';

  @override
  String get notificationCaptureStepTrigger =>
      '1. 在捷徑新增「收到通知」自動化，選取要接收的銀行或支付 App。需要多組自動化時，可複製捷徑再更換來源。';

  @override
  String get notificationCaptureStepAction =>
      '2. 加入 AssetPilot 的「從通知建立記帳草稿」動作。';

  @override
  String get notificationCaptureStepInput =>
      '3. 從通知輸入選擇變數，將 App 名稱、標題、副標題、內文和可取得的日期帶入對應欄位。';

  @override
  String get notificationCaptureStepRun =>
      '4. 開啟自動執行與「允許在鎖定時執行」。收到第一則真實消費通知後，回來查看最近一次接收狀態。';

  @override
  String get notificationCaptureOpenShortcuts => '開啟捷徑';

  @override
  String get notificationCaptureShortcutsError =>
      '無法開啟捷徑。請確認 iPhone 已安裝捷徑 App。';

  @override
  String get notificationCaptureBanks => '銀行';

  @override
  String get notificationCapturePayments => '行動支付';

  @override
  String get notificationCaptureNoIosSource =>
      'iPhone 無直接付款通知來源。發卡銀行的通知仍可透過銀行 App 接收。';

  @override
  String get notificationCaptureVerified => '已通過實機驗證';

  @override
  String get notificationCaptureUnverified => '等待實機驗證';

  @override
  String get notificationCaptureDrafts => '通知草稿';

  @override
  String get notificationCaptureEmptyDrafts => '還沒有通知草稿。成功辨識的消費通知會出現在這裡。';

  @override
  String get notificationCaptureDraftReady => '待確認';

  @override
  String get notificationCaptureQueued => '等待辨識';

  @override
  String get notificationCaptureReview => '需補資料';

  @override
  String get notificationCaptureIgnored => '已略過這則通知。';

  @override
  String get notificationCaptureUnknownSource => '來源未對應。請檢查捷徑傳入的 App 名稱。';

  @override
  String get notificationCaptureEmptyInput => '這則通知沒有可用的內文。請檢查捷徑的變數設定與通知預覽。';

  @override
  String get notificationCaptureDuplicate => '已接收過這則通知。';

  @override
  String get notificationCaptureFull => '草稿空間已滿。請先處理幾筆草稿。';

  @override
  String get notificationCaptureExpired => '等待辨識的通知已逾期，可以手動補上草稿資料。';

  @override
  String get notificationCaptureRetry => '已暫存。下次開啟 App 或執行捷徑時會再嘗試辨識。';

  @override
  String get notificationCaptureConsentChanged => '辨識服務已變更。請重新查看並同意後啟用。';

  @override
  String get notificationCaptureSessionExpired => '請在 AssetPilot 重新啟用通知接收。';

  @override
  String get notificationCaptureCompare => '可能是同一筆消費，請與其他來源的草稿比對。';

  @override
  String get notificationCaptureDiscard => '捨棄通知草稿';

  @override
  String get notificationCaptureDiscardHint => '這筆草稿會從這支 iPhone 移除。';

  @override
  String get notificationCapturePersonalLedger => '請在個人帳本確認通知草稿。';

  @override
  String get notificationCapturePickLedger => '選擇個人帳本';

  @override
  String get notificationCaptureStorageError => '這支 iPhone 暫時無法更新通知草稿。請稍後重試。';

  @override
  String get notificationCaptureChooseDate => '選擇交易日期';

  @override
  String get notificationCaptureReviewTitle => '確認通知草稿';

  @override
  String get notificationCaptureSaveDraft => '儲存草稿修改';

  @override
  String get notificationCaptureConfirm => '確認入帳';

  @override
  String get notificationCaptureConfirmLater => '草稿已保留。連線恢復後可再次確認入帳。';

  @override
  String get notificationCapturePostedCleanup => '交易已入帳。草稿移除失敗，可以回到清單後捨棄。';

  @override
  String get commonSave => '儲存';

  @override
  String get commonCancel => '取消';

  @override
  String get commonDelete => '刪除';

  @override
  String get commonEdit => '編輯';

  @override
  String get commonConfirm => '確認';

  @override
  String get commonClose => '關閉';

  @override
  String get commonLoading => '載入中…';

  @override
  String get commonAdd => '新增';

  @override
  String get commonBack => '返回';

  @override
  String get commonSearch => '搜尋';

  @override
  String get commonLanguage => '語言';

  @override
  String get commonClear => '清除';

  @override
  String get commonSaving => '儲存中...';

  @override
  String get commonConfirmDelete => '確認刪除';

  @override
  String get commonPreviousPage => '上一頁';

  @override
  String get commonNextPage => '下一頁';

  @override
  String commonTotalRecords(Object count) {
    return '共 $count 筆';
  }

  @override
  String get commonPerPage => '每頁';

  @override
  String commonRecordsUnit(Object count) {
    return '$count 筆';
  }

  @override
  String get commonNoData => '尚無資料';

  @override
  String get navSectionsFinance => '財務管理';

  @override
  String get navSectionsStocks => '股票投資';

  @override
  String get navSectionsSystem => '系統設定';

  @override
  String get navDashboard => '儀表板';

  @override
  String get navTransactions => '交易記錄';

  @override
  String get navReports => '統計報表';

  @override
  String get navBudget => '預算管理';

  @override
  String get navInfoBoard => '資訊版';

  @override
  String get navAccounts => '帳戶管理';

  @override
  String get navCategories => '分類管理';

  @override
  String get navRecurring => '固定收支';

  @override
  String get navStocksPortfolio => '持股總覽';

  @override
  String get navStocksTransactions => '股票交易紀錄';

  @override
  String get navStocksDividends => '股利紀錄';

  @override
  String get navStocksRealized => '實現損益';

  @override
  String get navStocksSettings => '股票設定';

  @override
  String get navExportImport => '資料匯出匯入';

  @override
  String get navAccount => '帳號設定';

  @override
  String get navApiCredits => 'API 授權';

  @override
  String get navAdmin => '管理員';

  @override
  String get navTitleStocks => '持股總覽';

  @override
  String get navTitleStockTransactions => '股票交易紀錄';

  @override
  String get navTitleStockDividends => '股票股利紀錄';

  @override
  String get navTitleStockRealized => '股票實現損益';

  @override
  String get navTitleStockSettings => '股票交易設定';

  @override
  String get navTitleApiCredits => 'API 使用與授權';

  @override
  String get shellFallbackUser => '使用者';

  @override
  String get shellLogout => '登出';

  @override
  String get shellVersionInfo => '版本資訊';

  @override
  String get shellOpenMenu => '開啟選單';

  @override
  String get shellSkipToContent => '跳至主要內容';

  @override
  String get shellThemeLight => '亮色';

  @override
  String get shellThemeSystem => '系統';

  @override
  String get shellThemeDark => '暗色';

  @override
  String get shellChangelogLoading => '正在讀取版本資訊...';

  @override
  String get shellChangelogLoadFailed => '讀取版本資訊失敗';

  @override
  String get shellChangelogUnknownVersion => '未知';

  @override
  String get shellChangelogCurrentVersion => '目前版本';

  @override
  String get shellChangelogUpdatableVersion => '可更新版本';

  @override
  String get shellChangelogUpToDate => '已是最新版本';

  @override
  String get shellChangelogUpdatableContent => '可更新內容';

  @override
  String get shellChangelogRecentContent => '最近更新內容';

  @override
  String get authLoginTab => '登入';

  @override
  String get authRegisterTab => '註冊';

  @override
  String get authSubtitleLogin => '歡迎回來，請登入您的帳號';

  @override
  String get authSubtitleRegister => '建立您的帳號，開始記帳';

  @override
  String get authEmailLabel => '電子信箱';

  @override
  String get authPasswordLabel => '密碼';

  @override
  String get authPasswordPlaceholder => '請輸入密碼';

  @override
  String get authDisplayNameLabel => '顯示名稱';

  @override
  String get authDisplayNamePlaceholder => '您的暱稱';

  @override
  String get authRegisterPasswordPlaceholder => '至少 8 位，含大小寫英文與數字';

  @override
  String get authTogglePassword => '切換密碼顯示';

  @override
  String get authTurnstileAria => 'Cloudflare Turnstile 真人驗證';

  @override
  String get authLoginButton => '登入';

  @override
  String get authLoggingIn => '登入中…';

  @override
  String get authPasskeyButton => '使用 Passkey 登入';

  @override
  String get authAppleButton => '使用 Apple 登入';

  @override
  String get offlineDraftsTitle => '離線草稿';

  @override
  String get offlineDraftsEmpty => '目前沒有離線草稿。';

  @override
  String get offlineDraftsOnline => '已連線';

  @override
  String get offlineDraftsOffline => '離線中';

  @override
  String get offlineDraftsNotPostedYet => '尚未入帳';

  @override
  String get offlineDraftsSavedHint => '已儲存為離線草稿 — 尚未入帳。稍後請前往「離線草稿」確認。';

  @override
  String offlineDraftsSavedAt(Object time) {
    return '儲存於 $time';
  }

  @override
  String offlineDraftsPhotoPending(Object count) {
    return '另有 $count 張照片待補上傳';
  }

  @override
  String get offlineDraftsSubmit => '送出';

  @override
  String get offlineDraftsDiscardTitle => '捨棄這筆草稿？';

  @override
  String get offlineDraftsDiscardHint => '捨棄後無法復原，且不會計入任何帳目。';

  @override
  String offlineDraftsPendingHint(Object count) {
    return '有 $count 筆草稿等待確認。草稿不會自動入帳，請確認後再送出。';
  }

  @override
  String get offlineDraftsSubmitAll => '全部送出';

  @override
  String offlineDraftsSubmitAllHint(Object count) {
    return '將送出 $count 筆草稿。送出後才會計入帳目。';
  }

  @override
  String get offlineDraftsConfirmSubmitAll => '確認送出全部草稿？';

  @override
  String get offlineDraftsSynced => '已入帳';

  @override
  String offlineDraftsSyncedCount(Object count) {
    return '已入帳 $count 筆';
  }

  @override
  String offlineDraftsFailedCount(Object count) {
    return '$count 筆送出失敗，請手動處理';
  }

  @override
  String get authPasskeyVerifying => 'Passkey 驗證中…';

  @override
  String get authGoogleButton => '使用 Google 登入';

  @override
  String get authGoogleVerifying => 'Google 驗證中…';

  @override
  String get authRegisterSubmit => '立即註冊';

  @override
  String get authRegistering => '註冊中…';

  @override
  String get authErrorsTurnstileRequired => '請先完成真人驗證';

  @override
  String get authErrorsLoginFailed => '登入失敗';

  @override
  String get authErrorsRegisterFailed => '註冊失敗';

  @override
  String get authErrorsGoogleNotConfigured => 'Google 登入尚未設定完成';

  @override
  String get authErrorsGoogleComponentNotLoaded => 'Google 登入元件尚未載入';

  @override
  String get authErrorsGoogleStateFailed => '無法建立 Google 登入狀態';

  @override
  String get authErrorsGoogleNoCode => '未收到 Google 授權碼';

  @override
  String get authErrorsGoogleFailed => 'Google 登入失敗';

  @override
  String get authErrorsGoogleCancelled => 'Google 登入已取消';

  @override
  String get authErrorsPasskeyUnsupported => '此瀏覽器不支援 Passkey';

  @override
  String get authErrorsPasskeyChallengeFailed => '無法建立 Passkey 登入挑戰';

  @override
  String get authErrorsPasskeyFailed => 'Passkey 登入失敗';

  @override
  String get settingsTitle => '設定';

  @override
  String get settingsLanguageTitle => '語言';

  @override
  String get settingsLanguageDescription => '選擇介面與通知（Email）使用的語言。';

  @override
  String get settingsLanguageSaved => '語言偏好已更新';

  @override
  String get settingsAccountTitle => '帳號設定';

  @override
  String get settingsAccountProfileInfo => '帳號資訊';

  @override
  String get settingsAccountEmail => '電子郵件';

  @override
  String get settingsAccountDisplayName => '顯示名稱';

  @override
  String get settingsAccountEditDisplayName => '修改顯示名稱';

  @override
  String get settingsAccountUpdateName => '更新名稱';

  @override
  String get settingsAccountSaving => '儲存中...';

  @override
  String get settingsAccountSetLocalPassword => '設定本機密碼';

  @override
  String get settingsAccountChangePassword => '修改密碼';

  @override
  String get settingsAccountOauthOnlyPasswordHelp =>
      '目前帳號僅支援第三方登入。設定本機密碼後，即可使用電子信箱與密碼登入。';

  @override
  String get settingsAccountCurrentPassword => '目前密碼';

  @override
  String get settingsAccountNewPassword => '新密碼';

  @override
  String get settingsAccountConfirmNewPassword => '確認新密碼';

  @override
  String get settingsAccountPasswordPlaceholder => '至少8碼，含大小寫英文、數字、特殊符號';

  @override
  String get settingsAccountUpdating => '更新中...';

  @override
  String get settingsAccountSetPassword => '設定密碼';

  @override
  String get settingsAccountUpdatePassword => '更新密碼';

  @override
  String get settingsAccountThemeTitle => '顯示主題';

  @override
  String get settingsAccountThemeSystem => '跟隨系統';

  @override
  String get settingsAccountThemeLight => '淺色模式';

  @override
  String get settingsAccountThemeDark => '深色模式';

  @override
  String get settingsAccountDefaultCurrency => '預設貨幣';

  @override
  String get settingsAccountCurrencyCode => '幣別代碼';

  @override
  String get settingsAccountUpdateDefaultCurrency => '更新預設貨幣';

  @override
  String get settingsAccountPasskeyTitle => 'Passkey 管理';

  @override
  String get settingsAccountNoPasskeys => '尚未註冊任何 Passkey';

  @override
  String get settingsAccountAddPasskey => '+ 新增 Passkey';

  @override
  String get settingsAccountReauthPasskeyHint =>
      '為了安全，新增登入方式之前，請先用現有的 Passkey 確認是你本人。';

  @override
  String get settingsAccountReauthConfirm => '用 Passkey 確認';

  @override
  String get settingsAccountReauthConfirmed => '已確認是你本人，請在五分鐘內按下面的按鈕繼續。';

  @override
  String get settingsAccountReauthCreatePasskey => '建立新的 Passkey';

  @override
  String get settingsAccountReauthLoginHint => '為了安全，請重新登入，五分鐘內再操作一次。登入後會回到這裡。';

  @override
  String get settingsAccountReauthRelogin => '重新登入';

  @override
  String get settingsAccountReauthFailed => '沒有完成確認，請再試一次，或改用重新登入。';

  @override
  String get settingsAccountGoogleTitle => 'Google 綁定';

  @override
  String get settingsAccountStatusPrefix => '目前狀態：';

  @override
  String get settingsAccountLinkedGoogle => '已綁定 Google 帳號';

  @override
  String get settingsAccountNotLinkedGoogle => '尚未綁定 Google 帳號';

  @override
  String get settingsAccountGoogleSwitchHint =>
      '要換成另一個 Google 帳號時，請先解除綁定。解除前要有 Passkey，才能繼續登入。';

  @override
  String get settingsAccountGoogleUnavailable => '這個網站還沒有設定 Google 登入，目前無法綁定。';

  @override
  String get settingsAccountLinkGoogle => '綁定 Google 帳號';

  @override
  String get settingsAccountUnlink => '解除綁定';

  @override
  String get settingsAccountSessionsTitle => '目前登入裝置';

  @override
  String get settingsAccountRefresh => '重新整理';

  @override
  String get settingsAccountDeviceName => '裝置名稱';

  @override
  String get settingsAccountLoginTime => '登入時間';

  @override
  String get settingsAccountLoginIp => '登入 IP';

  @override
  String get settingsAccountActions => '操作';

  @override
  String get settingsAccountUnknownDevice => '未知裝置';

  @override
  String get settingsAccountCurrentDeviceSuffix => '（目前裝置）';

  @override
  String get settingsAccountSignOut => '登出';

  @override
  String get settingsAccountNoSessions => '尚無登入裝置紀錄';

  @override
  String get settingsAccountAuditTitle => '登入稽核紀錄';

  @override
  String get settingsAccountCountry => '國家';

  @override
  String get settingsAccountMethod => '方式';

  @override
  String get settingsAccountDevice => '裝置';

  @override
  String get settingsAccountAdminLogin => '管理員登入';

  @override
  String get settingsAccountYes => '是';

  @override
  String get settingsAccountNo => '否';

  @override
  String get settingsAccountDeleteTitle => '刪除帳號';

  @override
  String get settingsAccountDeleteDescription =>
      '刪除帳號後，您的交易、帳戶、股票、Passkey 與設定資料都會永久移除，且無法復原。';

  @override
  String get settingsAccountDeleteButton => '刪除我的帳號';

  @override
  String get settingsAccountDeleteModalTitle => '確認刪除帳號';

  @override
  String get settingsAccountDeleteModalWarning =>
      '此操作將永久刪除您的帳號與所有資料（交易、帳戶、股票、Passkey 與設定），且無法復原。';

  @override
  String get settingsAccountDeletePasswordLabel => '請輸入密碼以確認刪除';

  @override
  String settingsAccountDeleteEmailLabel(Object email) {
    return '請輸入您的帳號電子信箱「$email」以確認刪除';
  }

  @override
  String get settingsAccountDeleting => '刪除中…';

  @override
  String get settingsAccountDeletePermanently => '永久刪除帳號';

  @override
  String get settingsAccountMessagesCurrentPasswordRequired => '請輸入目前密碼';

  @override
  String get settingsAccountMessagesNewPasswordRequired => '請輸入新密碼';

  @override
  String get settingsAccountMessagesPasswordTooShort => '新密碼長度至少 8 字元';

  @override
  String get settingsAccountMessagesPasswordComplexity =>
      '新密碼需包含大寫字母、小寫字母、數字與特殊符號';

  @override
  String get settingsAccountMessagesConfirmPasswordMismatch => '兩次輸入的新密碼不一致';

  @override
  String get settingsAccountMessagesLocalPasswordSet => '密碼已設定，現在可使用密碼登入';

  @override
  String get settingsAccountMessagesPasswordUpdated => '密碼已更新';

  @override
  String get settingsAccountMessagesPasswordUpdateFailed => '更新密碼失敗';

  @override
  String get settingsAccountMessagesDisplayNameRequired => '顯示名稱不可空白';

  @override
  String get settingsAccountMessagesDisplayNameUpdated => '顯示名稱已更新';

  @override
  String get settingsAccountMessagesUpdateFailed => '更新失敗';

  @override
  String get settingsAccountMessagesDeletePasskeyConfirm => '確定要刪除此 Passkey 嗎？';

  @override
  String get settingsAccountMessagesCurrencyInvalid => '幣別格式需為 3 碼英文字母';

  @override
  String get settingsAccountMessagesCurrencyUpdated => '預設貨幣已更新';

  @override
  String get settingsAccountMessagesCurrencyUpdateFailed => '更新預設貨幣失敗';

  @override
  String get settingsAccountMessagesSessionLoggedOut => '已登出該裝置';

  @override
  String get settingsAccountMessagesSessionLogoutFailed => '登出裝置失敗';

  @override
  String get settingsAccountMessagesPasskeyUnsupported => '此瀏覽器不支援 Passkey';

  @override
  String get settingsAccountMessagesAndroidDevice => 'Android 裝置';

  @override
  String get settingsAccountMessagesComputerDevice => '電腦';

  @override
  String get settingsAccountMessagesPasskeyRegisterFailed => 'Passkey 註冊失敗';

  @override
  String get settingsAccountMessagesGoogleLinked => 'Google 帳號已綁定';

  @override
  String get settingsAccountMessagesGoogleLinkFailed => 'Google 綁定失敗';

  @override
  String get settingsAccountMessagesGoogleUnlinked => 'Google 帳號已解除綁定';

  @override
  String get settingsAccountMessagesGoogleUnlinkFailed => 'Google 解除綁定失敗';

  @override
  String get settingsAccountMessagesDeletePasswordRequired => '請輸入密碼以確認刪除';

  @override
  String get settingsAccountMessagesDeleteEmailMismatch => '請輸入正確的帳號電子信箱以確認刪除';

  @override
  String get settingsAccountMessagesDeleteFailed => '刪除帳號失敗';

  @override
  String get dashboardTitle => '儀表板';

  @override
  String dashboardSubtitle(Object month) {
    return '$month 的收支摘要、分類分布與最近交易。';
  }

  @override
  String get dashboardUncategorized => '未分類';

  @override
  String get dashboardKpiTotalIncome => '總收入';

  @override
  String get dashboardKpiTotalExpense => '總支出';

  @override
  String get dashboardKpiNet => '淨額';

  @override
  String get dashboardKpiTodayExpense => '今日支出';

  @override
  String get dashboardKpiBankAccounts => '銀行帳戶';

  @override
  String get dashboardKpiStockMarketValue => '股票總市值';

  @override
  String get dashboardOverviewTitle => '本月收支概覽';

  @override
  String get dashboardOverviewBalance => '本月結餘';

  @override
  String get dashboardOverviewDeficit => '本月赤字';

  @override
  String get dashboardOverviewIncome => '收入';

  @override
  String get dashboardOverviewExpense => '支出';

  @override
  String get dashboardOverviewNet => '淨額';

  @override
  String get dashboardRatioTitle => '收支比例';

  @override
  String get dashboardRatioIncomeShare => '收入佔比';

  @override
  String get dashboardRatioExpenseShare => '支出佔比';

  @override
  String get dashboardSectionsExpenseCategories => '支出分類';

  @override
  String get dashboardSectionsIncomeCategories => '收入分類';

  @override
  String get dashboardSectionsRecentTransactions => '最近交易';

  @override
  String dashboardSectionsRecentCount(Object count) {
    return '最近 $count 筆';
  }

  @override
  String get dashboardEmptyNoExpense => '本月尚無支出資料';

  @override
  String get dashboardEmptyNoIncome => '本月尚無收入資料';

  @override
  String get dashboardEmptyNoTransactions => '本月尚無交易資料';

  @override
  String get dashboardTableDate => '日期';

  @override
  String get dashboardTableCategory => '分類';

  @override
  String get dashboardTableNote => '備註';

  @override
  String get dashboardTableAmount => '金額';

  @override
  String get dashboardFiltersPreviousMonth => '上一月';

  @override
  String get dashboardFiltersNextMonth => '下一月';

  @override
  String get dashboardFiltersCurrentMonth => '本月';

  @override
  String get publicCommonBackHome => '返回首頁';

  @override
  String get publicCommonPrivacy => '隱私權政策';

  @override
  String get publicCommonTerms => '服務條款';

  @override
  String get publicCommonApiCredits => 'API 使用與授權';

  @override
  String publicCommonLastUpdated(Object date) {
    return '最後更新日期：$date';
  }

  @override
  String get publicCommonMetadataTitle => 'AssetPilot - 個人財務指揮中心';

  @override
  String get publicCommonMetadataDescription =>
      '自架、加密的個人財務管理工具，整合記帳、預算、台股投資與報表分析。';

  @override
  String get publicCommonDatesApiCredits => '2026 年 12 月 24 日';

  @override
  String get publicCommonDatesPrivacy => '2026 年 12 月 24 日';

  @override
  String get publicCommonDatesTerms => '2026 年 12 月 24 日';

  @override
  String get publicHomeTagline => '個人資產管理';

  @override
  String get publicHomeLogin => '立即登入';

  @override
  String get publicHomeBadge => '自架部署 · AGPL v3 開源';

  @override
  String get publicHomeHeadline1 => '錢花在哪裡，';

  @override
  String get publicHomeHeadline2 => '翻開就知道。';

  @override
  String get publicHomeLeadBefore => '把日常收支、每月預算和持股放進同一本帳。';

  @override
  String get publicHomeLeadStrong => '資料保存在自己的伺服器';

  @override
  String get publicHomeLeadAfter => '，需要時也能匯出。';

  @override
  String get publicHomeStartUsing => '開始使用';

  @override
  String get publicHomeCreateFirst => '查看自架步驟';

  @override
  String get publicHomeChipsOpenSource => '開源 AGPL v3';

  @override
  String get publicHomeChipsEncrypted => '支援照片與備份加密';

  @override
  String get publicHomeChipsNoCloudLock => '不綁外部雲端';

  @override
  String get publicHomeChipsDocker => 'Docker Compose 部署';

  @override
  String get publicHomeChipsOpenapi => 'OpenAPI 3.2';

  @override
  String get publicHomeStatsModulesValue => '6+';

  @override
  String get publicHomeStatsModulesLabel => '核心模組';

  @override
  String get publicHomeStatsModulesSublabel => '記帳、股票、報表、治理';

  @override
  String get publicHomeStatsEncryptionValue => 'AES-256-GCM';

  @override
  String get publicHomeStatsEncryptionLabel => '加密範圍';

  @override
  String get publicHomeStatsEncryptionSublabel => '加密備份、搬遷檔與選用的照片加密';

  @override
  String get publicHomeStatsStockSourceValue => 'TWSE／TPEx';

  @override
  String get publicHomeStatsStockSourceLabel => '臺股資料來源';

  @override
  String get publicHomeStatsStockSourceSublabel => '上市櫃股價與除權息資料';

  @override
  String get publicHomeStatsPrecisionValue => 'FIFO';

  @override
  String get publicHomeStatsPrecisionLabel => '精度計算';

  @override
  String get publicHomeStatsPrecisionSublabel => 'decimal.js 逐筆損益';

  @override
  String get publicHomePreLoginNote => '整理收支、追蹤投資，也能自行備份和搬移資料。';

  @override
  String get publicHomeWhyLabel => 'AssetPilot 功能概要';

  @override
  String get publicHomeWhyTitle => '這本帳能做什麼？';

  @override
  String get publicHomeWhyDescription => '從一筆午餐費到整個月的預算，選一項看看怎麼記。';

  @override
  String get publicHomePillarsFinanceTitle => '收支與預算管理';

  @override
  String get publicHomePillarsFinanceTag => '記帳核心';

  @override
  String get publicHomePillarsFinanceItemsOne => '多帳戶餘額追蹤與跨帳戶轉帳';

  @override
  String get publicHomePillarsFinanceItemsTwo => '月度與分類預算進度條控管';

  @override
  String get publicHomePillarsFinanceItemsThree => '固定收支自動產生交易';

  @override
  String get publicHomePillarsFinanceItemsFour => '批次調整分類、日期與刪除';

  @override
  String get publicHomePillarsStocksTitle => '台股投資追蹤';

  @override
  String get publicHomePillarsStocksTag => '股票模組';

  @override
  String get publicHomePillarsStocksItemsOne => '查詢上市櫃股價及除權息資料';

  @override
  String get publicHomePillarsStocksItemsTwo => 'FIFO 全精度實現損益計算';

  @override
  String get publicHomePillarsStocksItemsThree => '股利紀錄與帳戶入款追蹤';

  @override
  String get publicHomePillarsStocksItemsFour => '定期定額與下市標記管理';

  @override
  String get publicHomePillarsSecurityTitle => '登入、備份與資料管理';

  @override
  String get publicHomePillarsSecurityTag => '治理能力';

  @override
  String get publicHomePillarsSecurityItemsOne => '提供加密備份及搬遷，照片加密可由部署者啟用';

  @override
  String get publicHomePillarsSecurityItemsTwo => 'Passkey 與 Google 登入';

  @override
  String get publicHomePillarsSecurityItemsThree => '匯出匯入、備份還原與稽核日誌';

  @override
  String get publicHomePillarsSecurityItemsFour => '請求速率限制、內容安全政策與匯出防護';

  @override
  String get publicHomePillarsSelfHostedTitle => '在自己的伺服器架設';

  @override
  String get publicHomePillarsSelfHostedTag => '自架部署';

  @override
  String get publicHomePillarsSelfHostedItemsOne =>
      '使用 Docker Compose 啟動 PostgreSQL 與應用服務';

  @override
  String get publicHomePillarsSelfHostedItemsTwo => '支援 amd64 與 arm64';

  @override
  String get publicHomePillarsSelfHostedItemsThree => 'OpenAPI 3.2 契約文件';

  @override
  String get publicHomePillarsSelfHostedItemsFour => '支援自有網域與 HTTPS 反向代理';

  @override
  String get publicHomeQuickStartTitle => '在自己的伺服器部署';

  @override
  String get publicHomeQuickStartDescription =>
      'Docker Compose 會啟動 AssetPilot 和 PostgreSQL。設定實際 HTTPS 網址與反向代理後，從日誌取得一次性初始化憑證，再前往該網址的 /setup 建立管理員 Passkey。';

  @override
  String get publicHomeTechTitle => '技術規格與資料來源';

  @override
  String get publicHomeTechDescription =>
      '清楚列出主要技術、外部資料來源與授權資訊，讓使用者在開始使用前就能掌握服務如何運作。';

  @override
  String get publicHomeFooter => 'AssetPilot 採用 GNU AGPL v3 授權。';

  @override
  String get publicApiCreditsPageTitle => 'API 使用與授權';

  @override
  String get publicApiCreditsPageMetadataTitle => 'API 使用與授權 — AssetPilot';

  @override
  String get publicApiCreditsPageBadge => '外部 API 透明揭露';

  @override
  String get publicApiCreditsPageDescription =>
      '這裡列出主要的外部資料來源、登入服務、寄信通道與備份服務。完整的資料用途與其他選用整合請參閱隱私權政策。';

  @override
  String get publicApiCreditsPageStatsExternalServices => '外部服務';

  @override
  String get publicApiCreditsPageStatsAttributionRequired => '需標示來源';

  @override
  String get publicApiCreditsPageServiceKindsData => '資料查詢';

  @override
  String get publicApiCreditsPageServiceKindsAuth => '身份驗證';

  @override
  String get publicApiCreditsPageServiceKindsEmail => 'Email 通道';

  @override
  String get publicApiCreditsPageServiceKindsBackup => '雲端備份';

  @override
  String get publicApiCreditsPageTransparencyTitle => '資料透明度';

  @override
  String get publicApiCreditsPageTransparencyText =>
      '不同功能會送出完成該功能所需的資料。以下說明各項傳輸的時機與範圍。';

  @override
  String get publicApiCreditsPageMinNecessary => '最小必要資料原則';

  @override
  String get publicApiCreditsPageUsageNotesFxTitle => '匯率同步';

  @override
  String get publicApiCreditsPageUsageNotesFxText => '只查詢公開匯率資料，不會送出個人財務明細。';

  @override
  String get publicApiCreditsPageUsageNotesStockTitle => '股票資料';

  @override
  String get publicApiCreditsPageUsageNotesStockText =>
      '僅帶股票代號與市場資料，不包含帳戶、持股成本或交易紀錄。';

  @override
  String get publicApiCreditsPageUsageNotesAuditTitle => '登入稽核';

  @override
  String get publicApiCreditsPageUsageNotesAuditText =>
      '登入稽核可能將來源 IP 送至 IPinfo 查詢國家或地區。';

  @override
  String get publicApiCreditsPageUsageNotesLoginTitle => '第三方登入';

  @override
  String get publicApiCreditsPageUsageNotesLoginText =>
      '登入或綁定帳號時會與 Google 交換驗證資料。';

  @override
  String get publicApiCreditsPageUsageNotesBackupTitle => '雲端備份';

  @override
  String get publicApiCreditsPageUsageNotesBackupText =>
      '管理員使用備份上傳功能時，MEGA S4 會收到已加密的 .apb 備份。';

  @override
  String get publicApiCreditsPageServiceListTitle => '外部服務清單';

  @override
  String publicApiCreditsPageServiceSummary(Object total) {
    return '此清單共 $total 項。服務方案與授權條款請查閱各官方網站。';
  }

  @override
  String get publicApiCreditsPageOfficialSite => '官方網站';

  @override
  String get publicAppCallbackReturningTitle => '正在返回 AssetPilot App...';

  @override
  String get publicAppCallbackReturningBody =>
      '如果沒有自動返回，請確認已安裝最新版 AssetPilot App。';

  @override
  String get publicAppCallbackPasskeyTitle => 'AssetPilot Passkey 登入';

  @override
  String get publicAppCallbackPasskeyStarting => '正在啟動 Passkey 登入...';

  @override
  String get publicAppCallbackPasskeyUnsupported => '此瀏覽器不支援 Passkey';

  @override
  String get publicAppCallbackPasskeyChallengeFailed => '無法建立 Passkey 登入挑戰';

  @override
  String get publicAppCallbackPasskeyVerify => '請完成裝置上的 Passkey 驗證...';

  @override
  String get publicAppCallbackPasskeyLoginFailed => 'Passkey 登入失敗';

  @override
  String get publicAppCallbackReturningApp => '正在返回 App...';

  @override
  String get publicAppCallbackAppTicketFailed => '無法建立 App 登入憑證';

  @override
  String get featuresCommonActions => '操作';

  @override
  String get featuresCommonAccount => '帳戶';

  @override
  String get featuresCommonAmount => '金額';

  @override
  String get featuresCommonDate => '日期';

  @override
  String get featuresCommonEndDate => '結束';

  @override
  String get featuresCommonNote => '備註';

  @override
  String get featuresCommonStartDate => '起始';

  @override
  String get featuresCommonStatus => '狀態';

  @override
  String get featuresCommonStock => '股票';

  @override
  String get featuresCommonType => '類型';

  @override
  String get featuresCommonName => '名稱';

  @override
  String get featuresCommonCurrency => '幣別';

  @override
  String get featuresCommonExchangeRate => '匯率';

  @override
  String get featuresCommonIncome => '收入';

  @override
  String get featuresCommonExpense => '支出';

  @override
  String get featuresCommonUncategorized => '未分類';

  @override
  String get featuresCommonUnspecified => '未指定';

  @override
  String get featuresCommonAutoCalculate => '自動計算';

  @override
  String get featuresCommonExcludeFromStats => '不計入統計';

  @override
  String get featuresCommonTopLevelCategory => '— 頂層分類 —';

  @override
  String get featuresCommonNotRecorded => '—';

  @override
  String get featuresCategoriesTitle => '分類管理';

  @override
  String get featuresCategoriesExpenseTab => '支出分類';

  @override
  String get featuresCategoriesIncomeTab => '收入分類';

  @override
  String get featuresCategoriesAddCategory => '新增分類';

  @override
  String get featuresCategoriesEditCategory => '編輯分類';

  @override
  String get featuresCategoriesNewCategory => '新增分類';

  @override
  String get featuresCategoriesNameLabel => '名稱 *';

  @override
  String get featuresCategoriesTypeLabel => '類型';

  @override
  String get featuresCategoriesParentLabel => '父分類';

  @override
  String get featuresCategoriesColorLabel => '顏色';

  @override
  String get featuresCategoriesExpense => '支出';

  @override
  String get featuresCategoriesIncome => '收入';

  @override
  String get featuresCategoriesDeleteMessage => '確定要刪除此分類嗎？其子分類也將一併刪除。';

  @override
  String get featuresCategoriesMessagesNameRequired => '請輸入分類名稱';

  @override
  String get featuresCategoriesMessagesDeleteFailed => '刪除失敗';

  @override
  String get featuresBudgetTitle => '預算管理';

  @override
  String featuresBudgetMonthLabel(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String get featuresBudgetTotalBudget => '本月總預算';

  @override
  String get featuresBudgetSpent => '已使用';

  @override
  String get featuresBudgetAddBudget => '新增預算';

  @override
  String get featuresBudgetEditBudget => '編輯預算';

  @override
  String get featuresBudgetNewBudget => '新增預算';

  @override
  String get featuresBudgetCategoryLabel => '分類（留空為總預算）';

  @override
  String get featuresBudgetTotalBudgetOption => '— 總預算 —';

  @override
  String get featuresBudgetAmountLabel => '預算金額 *';

  @override
  String get featuresBudgetTotalBudgetName => '（總預算）';

  @override
  String get featuresBudgetOverBudget => '超出預算';

  @override
  String get featuresBudgetDeleteMessage => '確定要刪除此預算設定嗎？';

  @override
  String get featuresBudgetMessagesAmountRequired => '請輸入有效預算金額';

  @override
  String get featuresReportsTitle => '統計報表';

  @override
  String get featuresReportsTabsCategory => '分類統計';

  @override
  String get featuresReportsTabsTrend => '趨勢分析';

  @override
  String get featuresReportsTabsDaily => '每日消費';

  @override
  String get featuresReportsTabsHeatmap => '收支熱力圖';

  @override
  String get featuresReportsPeriodsThisMonth => '本月';

  @override
  String get featuresReportsPeriodsLastMonth => '上月';

  @override
  String get featuresReportsPeriodsLast3 => '近3個月';

  @override
  String get featuresReportsPeriodsLast6 => '近6個月';

  @override
  String get featuresReportsPeriodsThisYear => '今年';

  @override
  String get featuresReportsPeriodsCustom => '自訂';

  @override
  String get featuresReportsPeriodLabel => '期間';

  @override
  String get featuresReportsStart => '開始';

  @override
  String get featuresReportsEnd => '結束';

  @override
  String get featuresReportsCurrentTotal => '本期合計';

  @override
  String get featuresReportsComparedPrevious => '相較前期';

  @override
  String featuresReportsPreviousNoData(Object delta) {
    return '$delta，前期無資料';
  }

  @override
  String featuresReportsCompareWithRate(Object delta, Object rate) {
    return '$delta ($rate%)';
  }

  @override
  String featuresReportsDetailTitle(Object type) {
    return '$type明細';
  }

  @override
  String featuresReportsTotal(Object amount) {
    return '合計：$amount';
  }

  @override
  String get featuresReportsSelectedCategory => '已選取分類：';

  @override
  String featuresReportsSelectedCategoryAmount(Object amount) {
    return '，金額 $amount';
  }

  @override
  String get featuresReportsViewTransactions => '查看對應交易';

  @override
  String get featuresRecurringTitle => '固定收支';

  @override
  String get featuresRecurringAdd => '新增固定收支';

  @override
  String get featuresRecurringEdit => '編輯固定收支';

  @override
  String get featuresRecurringCreate => '新增固定收支';

  @override
  String get featuresRecurringAmountLabel => '金額 *';

  @override
  String get featuresRecurringFxFeeLabel => '海外手續費（TWD）';

  @override
  String get featuresRecurringFxFeePlaceholder => '留空則由系統依卡片費率自動計算';

  @override
  String featuresRecurringFxFeeHint(Object rate, Object suggestion) {
    return '卡片海外手續費率 $rate%$suggestion';
  }

  @override
  String featuresRecurringFxFeeSuggestion(Object amount) {
    return '，建議值 NT\$ $amount';
  }

  @override
  String get featuresRecurringLatestRateLoading => '查詢最新匯率中...';

  @override
  String get featuresRecurringCategory => '分類';

  @override
  String get featuresRecurringFrequency => '頻率';

  @override
  String get featuresRecurringStartDate => '起始日期';

  @override
  String featuresRecurringNextRun(Object date) {
    return '下次執行：$date';
  }

  @override
  String featuresRecurringCategoryLine(Object name) {
    return '分類：$name';
  }

  @override
  String featuresRecurringAccountLine(Object name) {
    return '帳戶：$name';
  }

  @override
  String featuresRecurringFxFeeLine(Object amount) {
    return '海外手續費：NT\$ $amount';
  }

  @override
  String get featuresRecurringDeleteMessage => '確定要刪除此固定收支設定嗎？';

  @override
  String get featuresRecurringCreatingTransfer => '建立中...';

  @override
  String get featuresRecurringConfirmTransfer => '確認轉帳';

  @override
  String get featuresRecurringFrequencyLabelsDaily => '每日';

  @override
  String get featuresRecurringFrequencyLabelsWeekly => '每週';

  @override
  String get featuresRecurringFrequencyLabelsMonthly => '每月';

  @override
  String get featuresRecurringFrequencyLabelsYearly => '每年';

  @override
  String get featuresRecurringMessagesAmountRequired => '請輸入有效金額';

  @override
  String get featuresDataTransferTitle => '資料匯出匯入';

  @override
  String get featuresDataTransferExportStartDate => '匯出起始日';

  @override
  String get featuresDataTransferExportEndDate => '匯出結束日';

  @override
  String featuresDataTransferCsvColumns(Object columns) {
    return '支援 CSV 匯出與匯入。欄位：$columns';
  }

  @override
  String get featuresDataTransferExportCsv => '匯出 CSV';

  @override
  String get featuresDataTransferExportFormat => '匯出格式';

  @override
  String get featuresDataTransferExportFormatCsv => 'CSV（.csv）';

  @override
  String get featuresDataTransferExportFormatXlsx => 'Excel（.xlsx）';

  @override
  String get featuresDataTransferExportXlsx => '匯出 Excel';

  @override
  String get featuresDataTransferExporting => '匯出中...';

  @override
  String get featuresDataTransferChooseCsv => '選擇 CSV 匯入';

  @override
  String get featuresDataTransferImporting => '匯入中...';

  @override
  String featuresDataTransferImported(Object count) {
    return '匯入成功：$count 筆';
  }

  @override
  String featuresDataTransferSkipped(Object count) {
    return '略過（帳本已經有）：$count 筆';
  }

  @override
  String featuresDataTransferErrorCount(Object count) {
    return '錯誤：$count 筆';
  }

  @override
  String featuresDataTransferCreatedCategories(Object items) {
    return '自動建立分類：$items';
  }

  @override
  String featuresDataTransferCreatedAccounts(Object items) {
    return '自動建立帳戶：$items';
  }

  @override
  String get featuresDataTransferWarning => '警告';

  @override
  String get featuresDataTransferError => '錯誤';

  @override
  String featuresDataTransferRowIssue(Object row, Object reason) {
    return '第 $row 列：$reason';
  }

  @override
  String featuresDataTransferMoreIssues(Object count) {
    return '還有 $count 筆，全部顯示';
  }

  @override
  String featuresDataTransferFewerIssues(Object count) {
    return '只顯示前 $count 筆';
  }

  @override
  String get featuresDataTransferModulesAccounts => '帳戶';

  @override
  String get featuresDataTransferModulesTransactions => '交易記錄';

  @override
  String get featuresDataTransferModulesCategories => '分類';

  @override
  String get featuresDataTransferModulesStockTransactions => '股票交易';

  @override
  String get featuresDataTransferModulesStockDividends => '股利紀錄';

  @override
  String get featuresDataTransferMessagesExportSuccess => '匯出成功';

  @override
  String get featuresDataTransferMessagesExportFailed => '匯出失敗';

  @override
  String get featuresDataTransferMessagesEmptyCsv => 'CSV 沒有可匯入資料';

  @override
  String featuresDataTransferMessagesImportComplete(Object name) {
    return '$name 匯入完成';
  }

  @override
  String get featuresDataTransferMessagesImportFailed => '匯入失敗';

  @override
  String get featuresDataTransferMessagesImportNotWritten =>
      '匯入沒有完成，資料都沒有寫入。請稍後再試一次，仍然失敗時請聯絡管理員。';

  @override
  String get featuresDataTransferMessagesImportTooLarge =>
      '檔案太大，資料都沒有寫入。一次最多 10 MB、20,000 筆，請拆成幾個檔案再匯入。';

  @override
  String get featuresDataTransferMessagesImportOffline =>
      '連不上伺服器，不確定有沒有寫入。請確認網路後再匯入同一個檔案，帳本已經有的會自動略過。';

  @override
  String get featuresDataTransferMessagesBundleExportDone => '完整備份下載完成';

  @override
  String get featuresDataTransferMessagesBundleExportFailed => '完整備份下載失敗';

  @override
  String get featuresDataTransferMessagesRestoreDone => '還原完成';

  @override
  String get featuresDataTransferMessagesBundleRestoreFailed => '備份還原失敗';

  @override
  String get featuresDataTransferMessagesDbExportDone => '資料庫備份下載完成';

  @override
  String get featuresDataTransferMessagesDbExportFailed => '資料庫備份失敗';

  @override
  String get featuresDataTransferMessagesDbRestoreDone => '資料庫還原成功，請重新登入。';

  @override
  String get featuresDataTransferMessagesDbRestoreFailed => '資料庫還原失敗';

  @override
  String featuresDataTransferMessagesUploadedTo(Object bucket, Object key) {
    return '已上傳至 $bucket/$key';
  }

  @override
  String get featuresDataTransferMessagesMegaBackupFailed => 'MEGA S4 備份失敗';

  @override
  String get featuresDataTransferMessagesRequireOneField => '請至少填寫一個欄位';

  @override
  String get featuresDataTransferMessagesSaved => '設定已儲存';

  @override
  String get featuresDataTransferMessagesSaveFailed => '設定儲存失敗';

  @override
  String get featuresDataTransferBundleTitle => '完整資料備份（含圖片）';

  @override
  String get featuresDataTransferBundleDescription1 =>
      '一鍵打包下載你個人的記帳資料（交易、帳戶、分類、標籤、發票、預算、固定收支、匯率、股票，以及交易憑證圖片）為單一 ZIP。不包含儲蓄目標、還款計畫、對帳紀錄與報表排程，需要時請管理員備份整個資料庫。';

  @override
  String get featuresDataTransferBundleDescription2 => '上傳同一份 ZIP 即可還原。';

  @override
  String get featuresDataTransferBundleRestorePrefix => '還原採';

  @override
  String get featuresDataTransferBundleMergeMode => '合併方式';

  @override
  String get featuresDataTransferBundleRestoreMiddle => '：已存在的資料會自動略過，只補回缺少的；';

  @override
  String get featuresDataTransferBundleNoOverwrite => '不會刪除或覆蓋你現有的資料';

  @override
  String get featuresDataTransferBundleDownload => '下載完整備份';

  @override
  String get featuresDataTransferBundleDownloading => '打包下載中...';

  @override
  String get featuresDataTransferBundleRestore => '上傳備份還原';

  @override
  String get featuresDataTransferBundleRestoring => '還原中...';

  @override
  String get featuresDataTransferResticTitle => 'Restic 定期備份';

  @override
  String get featuresDataTransferResticConfigurationNeeded =>
      '請在部署環境設定 MEGA S4 專用備份庫與 Restic 密語。';

  @override
  String get featuresDataTransferResticLastResult => '上次執行';

  @override
  String get featuresDataTransferResticLastSuccess => '最近成功快照';

  @override
  String get featuresDataTransferResticNextRun => '下次執行（臺北時間）';

  @override
  String get featuresDataTransferResticNone => '—';

  @override
  String get featuresDataTransferResticStatusQueued => '等待執行';

  @override
  String get featuresDataTransferResticStatusRunning => '備份中';

  @override
  String get featuresDataTransferResticStatusSuccess => '成功';

  @override
  String get featuresDataTransferResticStatusFailed => '失敗';

  @override
  String get featuresDataTransferResticEnabled => '啟用自動備份';

  @override
  String get featuresDataTransferResticInterval => '備份頻率（臺北時間）';

  @override
  String featuresDataTransferResticHours(Object count) {
    return '每 $count 小時';
  }

  @override
  String get featuresDataTransferResticRetention => '保留天數';

  @override
  String get featuresDataTransferResticMinimum => '最低保留份數';

  @override
  String get featuresDataTransferResticSave => '儲存備份條件';

  @override
  String get featuresDataTransferResticSaved => '已儲存備份條件。';

  @override
  String get featuresDataTransferResticStart => '立即備份';

  @override
  String get featuresDataTransferResticEnqueued => '已排入備份。';

  @override
  String featuresDataTransferResticKnownGaps(Object count) {
    return '最近成功的快照有 $count 筆已知歷史缺件，詳情已寫入備份清單。';
  }

  @override
  String get featuresDataTransferResticMaintenanceFailed =>
      '快照已備份，清理或檢查備份庫時發生錯誤。';

  @override
  String get featuresDataTransferResticLoadFailed => '無法取得 Restic 備份狀態。';

  @override
  String get featuresDataTransferResticLoading => '正在載入備份狀態…';

  @override
  String get featuresDataTransferResticRequestFailed => '備份操作失敗，請查看容器日誌。';

  @override
  String get featuresDataTransferResticErrorsDatabase_connection_failed =>
      '無法使用 PostgreSQL 維護連線，請確認 DIRECT_URL 可連線並使用一般連線或 Session pooler。';

  @override
  String get featuresDataTransferResticErrorsDatabase_export_failed =>
      '資料庫匯出失敗，請檢查維護連線及匯出權限。';

  @override
  String get featuresDataTransferResticErrorsApp_data_read_failed =>
      '無法完整讀取應用資料目錄。';

  @override
  String get featuresDataTransferResticErrorsAttachment_missing =>
      '新發現的附件原檔缺失，這次快照未列為成功。';

  @override
  String get featuresDataTransferResticErrorsAttachment_read_failed =>
      '無法讀取附件原檔，請檢查照片儲存設定。';

  @override
  String get featuresDataTransferResticErrorsAttachment_size_changed =>
      '附件大小與資料庫紀錄不符，請確認來源檔案是否在備份期間變更。';

  @override
  String get featuresDataTransferResticErrorsAttachment_decryption_failed =>
      '新發現的照片無法解密，請檢查應用金鑰。';

  @override
  String get featuresDataTransferResticErrorsInvalid_known_gaps =>
      '已知歷史缺件的部署設定格式錯誤。';

  @override
  String get featuresDataTransferResticErrorsRepository_unavailable =>
      '無法完成 MEGA S4 備份庫操作。';

  @override
  String get featuresDataTransferResticErrorsRepository_locked =>
      '備份庫正被其他工作鎖定。';

  @override
  String get featuresDataTransferResticErrorsRepository_credentials_invalid =>
      '備份庫密語不正確。';

  @override
  String get featuresDataTransferResticErrorsRepository_not_initialized =>
      'MEGA S4 的 Restic 備份庫尚未初始化。';

  @override
  String get featuresDataTransferResticErrorsRestic_unavailable =>
      '執行環境缺少 Restic。';

  @override
  String get featuresDataTransferResticErrorsSnapshot_incomplete =>
      'Restic 建立的快照不完整。';

  @override
  String get featuresDataTransferResticErrorsSnapshot_verification_failed =>
      'MEGA S4 上的快照或清單驗證失敗。';

  @override
  String get featuresDataTransferResticErrorsRestore_in_progress =>
      '資料庫正在還原，請等還原完成後再備份。';

  @override
  String get featuresDataTransferDatabaseTitle => '資料庫加密備份／還原';

  @override
  String get featuresDataTransferDatabaseDescription =>
      '整庫備份會輸出為加密的 .apb 檔。還原支援 .apb 和舊版 AssetPilot .sql。';

  @override
  String get featuresDataTransferDatabaseSignInAgain =>
      '為了安全，下載、還原資料庫或更換雲端備份位置以前，要先重新登入。登入後會回到這裡。';

  @override
  String get featuresDataTransferDatabaseDownload => '下載加密備份';

  @override
  String get featuresDataTransferDatabaseDownloading => '下載中...';

  @override
  String get featuresDataTransferDatabaseRestore => '選擇備份還原';

  @override
  String get featuresDataTransferDatabaseRestoring => '還原中...';

  @override
  String get featuresDataTransferDatabasePassphraseLabel => '備份密語';

  @override
  String get featuresDataTransferDatabasePassphraseConfirmation => '再次輸入密語';

  @override
  String get featuresDataTransferDatabasePassphraseHelp =>
      '請使用至少 16 個字元且不超過 1 KiB 的密語。還原時需要原密語，請與備份檔分開保管。';

  @override
  String get featuresDataTransferDatabasePassphraseMismatch => '兩次輸入的密語不一致。';

  @override
  String get featuresDataTransferDatabaseRestoreHelp => '還原會取代目前的資料庫。';

  @override
  String get featuresDataTransferDatabaseLegacyPassphraseHelp =>
      '請設定一組新密語，保護還原前建立的回復副本。';

  @override
  String get featuresDataTransferDatabaseInvalidBackup =>
      '請選擇完整且支援的 AssetPilot .apb 或 .sql 備份檔。';

  @override
  String get featuresDataTransferDatabaseDecryptFailed =>
      '無法解密備份。請確認密語及檔案是否完整。';

  @override
  String get featuresDataTransferDatabaseUploadIncomplete =>
      '備份未完整上傳。請確認檔案及部署的上傳大小限制。';

  @override
  String get featuresDataTransferDatabaseRestoreInProgress =>
      '已有資料庫還原正在執行，請稍後再試。';

  @override
  String get featuresDataTransferDatabaseUploadTooLarge =>
      '備份大小超過上限。SQL 上限為 200 MiB，部署的上傳限制可能更低。';

  @override
  String get featuresDataTransferDatabaseDatabaseTooLarge =>
      '目前資料庫超過可備份的 SQL 大小或陳述式數量上限。';

  @override
  String get featuresDataTransferDatabaseDatabaseResultTooLarge =>
      '資料庫回傳的資料超過讀取緩衝區。請核對 POSTGRES_SYNC_RESULT_BUFFER_BYTES。';

  @override
  String get featuresDataTransferDatabaseTooManyStatements =>
      '備份超過 50 萬條 SQL 陳述式的上限。';

  @override
  String get featuresDataTransferDatabaseSnapshotFailed =>
      '無法建立還原前的加密副本。請檢查備份目錄的權限及可用空間。';

  @override
  String get featuresDataTransferDatabaseRolledBack => '還原失敗，資料庫已回復至還原前的狀態。';

  @override
  String get featuresDataTransferDatabaseRollbackFailed =>
      '無法自動回復。請用還原前的加密副本復原。';

  @override
  String featuresDataTransferDatabaseSnapshotLocation(Object path) {
    return '還原前的加密副本位於 $path。';
  }

  @override
  String get featuresDataTransferMegaTitle => 'MEGA S4 雲端備份';

  @override
  String get featuresDataTransferMegaDescription =>
      '將加密的 PostgreSQL 備份上傳至已設定的 MEGA S4 bucket。';

  @override
  String get featuresDataTransferMegaState => '狀態：';

  @override
  String get featuresDataTransferMegaConfigured => '已設定';

  @override
  String get featuresDataTransferMegaNotConfigured => '尚未完整設定';

  @override
  String get featuresDataTransferMegaBucket => 'Bucket：';

  @override
  String featuresDataTransferMegaMissing(Object items) {
    return '缺少環境變數：$items';
  }

  @override
  String get featuresDataTransferMegaUpload => '上傳加密備份至 MEGA S4';

  @override
  String get featuresDataTransferMegaUploading => '上傳中...';

  @override
  String get featuresDataTransferMegaConfigure => '設定';

  @override
  String get featuresDataTransferMegaCancelConfigure => '取消設定';

  @override
  String get featuresDataTransferMegaFormHelp =>
      '設定寫入伺服器持久化設定檔，立即生效。金鑰欄位請重新輸入，不會預填。';

  @override
  String get featuresDataTransferMegaBucketName => 'Bucket 名稱';

  @override
  String get featuresDataTransferMegaPrefix => 'Prefix（選填）';

  @override
  String get featuresDataTransferMegaEndpoint => 'Endpoint（選填，留空自動推算）';

  @override
  String get featuresDataTransferMegaSaveSettings => '儲存設定';

  @override
  String get featuresAccountsTitle => '帳戶管理';

  @override
  String get featuresAccountsTypeLabelsSecurities => '證券帳戶';

  @override
  String get featuresAccountsTypeLabelsBank => '銀行帳戶';

  @override
  String get featuresAccountsTypeLabelsCredit_card => '信用卡';

  @override
  String get featuresAccountsTypeLabelsCash => '現金';

  @override
  String get featuresAccountsTypeLabelsVirtual_wallet => '電子錢包';

  @override
  String get featuresAccountsTypeLabelsOther => '其他';

  @override
  String get featuresAccountsTotalAssets => '總資產';

  @override
  String get featuresAccountsCreditOutstanding => '信用卡待還總額';

  @override
  String get featuresAccountsAddAccount => '新增帳戶';

  @override
  String get featuresAccountsEditAccount => '編輯帳戶';

  @override
  String get featuresAccountsNewAccount => '新增帳戶';

  @override
  String get featuresAccountsAccountName => '帳戶名稱 *';

  @override
  String get featuresAccountsInitialBalance => '初始餘額';

  @override
  String get featuresAccountsInitialBalanceEdit => '初始餘額 / 目前設定';

  @override
  String get featuresAccountsLinkedBank => '所屬銀行';

  @override
  String get featuresAccountsUngrouped => '不分組';

  @override
  String get featuresAccountsOverseasFeeRate => '海外手續費率（%）';

  @override
  String get featuresAccountsStatementClosingDay => '結帳日（每月幾號，1~31）';

  @override
  String get featuresAccountsStatementClosingDayPlaceholder =>
      '例如 15，留空則不統計本期消費';

  @override
  String get featuresAccountsCardActive => '信用卡啟用';

  @override
  String get featuresAccountsCardActiveHint => '啟用後才能記錄此卡的新消費';

  @override
  String get featuresAccountsCardDisabled => '信用卡已停用';

  @override
  String get featuresAccountsEnableCard => '啟用卡片';

  @override
  String get featuresAccountsDisableCard => '停用卡片';

  @override
  String get featuresAccountsExcludeFromTotal => '不計入總資產';

  @override
  String get featuresAccountsOtherAccounts => '其他帳戶';

  @override
  String featuresAccountsConvertedTotal(Object amount) {
    return '折算總額：$amount';
  }

  @override
  String featuresAccountsLinkedBankLine(Object name) {
    return '關聯銀行：$name';
  }

  @override
  String featuresAccountsOverseasFeeRateLine(Object rate) {
    return '海外手續費率：$rate%';
  }

  @override
  String featuresAccountsClosingDayLine(Object day) {
    return '每月結帳日：$day 號';
  }

  @override
  String featuresAccountsCycleSpending(Object amount) {
    return '本期消費：$amount';
  }

  @override
  String get featuresAccountsLastCycleBill => '上期帳單：';

  @override
  String featuresAccountsBillSpending(Object amount) {
    return '消費 $amount';
  }

  @override
  String featuresAccountsBillPaid(Object amount) {
    return '已繳 $amount';
  }

  @override
  String get featuresAccountsViewCycles => '查看每期明細 ›';

  @override
  String get featuresAccountsRepaymentTitle => '信用卡還款';

  @override
  String get featuresAccountsRepaymentPaymentAccount => '付款帳戶';

  @override
  String get featuresAccountsRepaymentPaymentDate => '還款日期';

  @override
  String get featuresAccountsRepaymentNoLinkedCards =>
      '此付款帳戶目前沒有可還款的信用卡；請確認卡片已設定關聯銀行，且關聯的正是此付款帳戶';

  @override
  String featuresAccountsRepaymentCurrentBalance(Object amount) {
    return '目前餘額：$amount';
  }

  @override
  String get featuresAccountsRepaymentRepaymentAmount => '還款金額';

  @override
  String get featuresAccountsRepaymentConfirm => '確認還款';

  @override
  String get featuresAccountsRepaymentTotalAmount => '還款總金額';

  @override
  String get featuresAccountsRepaymentTotalAmountHint =>
      '以付款帳戶幣別輸入整數，系統依各卡欠款等比例分配';

  @override
  String featuresAccountsRepaymentTotalDebt(Object amount) {
    return '應繳總額：$amount';
  }

  @override
  String get featuresAccountsRepaymentAllocationPreviewTitle => '分配預覽';

  @override
  String get featuresAccountsRepaymentColCard => '卡片';

  @override
  String get featuresAccountsRepaymentColAllocated => '分配金額';

  @override
  String get featuresAccountsRepaymentColBalanceAfter => '還款後餘額';

  @override
  String get featuresAccountsRepaymentPrepaidBadge => '預繳';

  @override
  String featuresAccountsRepaymentPrepaidAmount(Object amount) {
    return '預繳 $amount';
  }

  @override
  String get featuresAccountsRepaymentResultTitle => '還款完成';

  @override
  String get featuresAccountsRepaymentResultDone => '完成';

  @override
  String get featuresAccountsDeleteMessage => '確定要刪除此帳戶嗎？';

  @override
  String get featuresAccountsCyclesTitle => '每期帳單明細';

  @override
  String featuresAccountsCyclesClosingDay(Object name, Object day) {
    return '$name　每月結帳日 $day 號';
  }

  @override
  String get featuresAccountsCyclesHelp =>
      '「繳款」已對應回它所清償的帳單（結帳後下一期繳清的金額算回該期帳單）。';

  @override
  String get featuresAccountsCyclesPeriod => '期間';

  @override
  String get featuresAccountsCyclesSpending => '消費';

  @override
  String get featuresAccountsCyclesPayment => '實際繳款';

  @override
  String get featuresAccountsCyclesCurrent => '本期';

  @override
  String get featuresAccountsFxTitle => '匯率管理';

  @override
  String get featuresAccountsFxAutoUpdate => '自動更新匯率';

  @override
  String get featuresAccountsFxSyncNow => '立即同步';

  @override
  String get featuresAccountsFxSyncing => '同步中...';

  @override
  String featuresAccountsFxLastSynced(Object date) {
    return '上次同步：$date';
  }

  @override
  String get featuresAccountsFxCurrency => '幣別';

  @override
  String get featuresAccountsFxUnitToTwd => '1 單位 = TWD';

  @override
  String get featuresAccountsFxEmpty => '尚未設定任何外幣匯率';

  @override
  String get featuresAccountsFxCurrencyLabel => '幣別（如 USD）';

  @override
  String get featuresAccountsFxRateToTwd => '對 TWD 匯率';

  @override
  String get featuresAccountsFxAddOrUpdate => '新增 / 更新';

  @override
  String get featuresAccountsMessagesNameRequired => '請輸入帳戶名稱';

  @override
  String get featuresAccountsMessagesRepaymentAccountRequired => '請選擇付款帳戶';

  @override
  String get featuresAccountsMessagesRepaymentAmountRequired =>
      '請至少輸入一張信用卡的還款金額';

  @override
  String get featuresAccountsMessagesRepaymentTotalAmountInvalid =>
      '還款總金額須為大於 0 的整數';

  @override
  String featuresAccountsMessagesRepaymentTotalAmountTooSmall(Object min) {
    return '金額過小，至少需 $min 才能讓每張卡都分配到';
  }

  @override
  String get featuresAccountsMessagesCurrencyInvalid => '幣別格式錯誤（需為 3 碼英文字母）';

  @override
  String get featuresAccountsMessagesRateInvalid => '請輸入有效匯率';

  @override
  String get featuresAccountsMessagesSaved => '已儲存';

  @override
  String get featuresAccountsMessagesSaveFailed => '儲存失敗';

  @override
  String get featuresAccountsMessagesDeleteFailed => '刪除失敗';

  @override
  String get featuresAccountsMessagesRatesUpdated => '匯率已更新';

  @override
  String get featuresAccountsMessagesSyncFailed => '同步失敗';

  @override
  String get featuresAccountsMessagesLoadFailed => '載入失敗';

  @override
  String get featuresTransactionsTitle => '交易記錄';

  @override
  String get featuresTransactionsSearchPlaceholder => '搜尋備註...';

  @override
  String get featuresTransactionsAllTypes => '所有類型';

  @override
  String get featuresTransactionsAllAccounts => '所有帳戶';

  @override
  String get featuresTransactionsAllCategories => '所有分類';

  @override
  String get featuresTransactionsTransfer => '轉帳';

  @override
  String get featuresTransactionsFuture => '未來交易';

  @override
  String get featuresTransactionsExcludeTransfer => '排除轉帳';

  @override
  String featuresTransactionsParentAll(Object name) {
    return '$name（全部）';
  }

  @override
  String get featuresTransactionsStartDateTitle => '開始日期';

  @override
  String get featuresTransactionsEndDateTitle => '結束日期';

  @override
  String get featuresTransactionsAdd => '新增交易';

  @override
  String get featuresTransactionsEdit => '編輯交易';

  @override
  String get featuresTransactionsCreate => '新增交易';

  @override
  String get featuresTransactionsAccountTransfer => '帳戶轉帳';

  @override
  String get featuresTransactionsBatchCategory => '批次改分類';

  @override
  String get featuresTransactionsBatchDate => '批次改日期';

  @override
  String featuresTransactionsDeleteSelected(Object count) {
    return '刪除選取 ($count)';
  }

  @override
  String featuresTransactionsBatchLimit(Object count) {
    return '每批最多 $count 筆。可先處理這一批，或取消勾選後重選。';
  }

  @override
  String get featuresTransactionsPageIncome => '當頁收入';

  @override
  String get featuresTransactionsPageExpense => '當頁支出';

  @override
  String get featuresTransactionsPageReportExpense => '當頁分類支出';

  @override
  String featuresTransactionsReportCategoryAmount(Object amount) {
    return '本分類計入 $amount';
  }

  @override
  String get featuresTransactionsPageTotal => '當頁合計';

  @override
  String get featuresTransactionsPageSummaryAria => '當頁交易統計';

  @override
  String get featuresTransactionsEmpty => '尚無符合條件的交易記錄';

  @override
  String featuresTransactionsSource(Object name) {
    return '來源：$name';
  }

  @override
  String get featuresTransactionsFxFee => '國外刷卡手續費';

  @override
  String get featuresTransactionsAiCreated => 'AI 建立';

  @override
  String get featuresTransactionsNoteAiModified => '備註經 AI 修改';

  @override
  String get featuresTransactionsRestoreCreated => '還原建立';

  @override
  String get featuresTransactionsRestoreNote => '還原備註';

  @override
  String get featuresTransactionsViewRepaymentAllocation => '檢視還款分配';

  @override
  String get featuresTransactionsRepaymentSummaryTitle => '還款分配摘要';

  @override
  String get featuresTransactionsRepaymentSummaryTotal => '輸入總金額';

  @override
  String get featuresTransactionsRepaymentSummaryStale => '此摘要已與現況不符';

  @override
  String get featuresTransactionsRepaymentSummaryStatusIntact => '一致';

  @override
  String get featuresTransactionsRepaymentSummaryStatusModified => '已修改';

  @override
  String get featuresTransactionsRepaymentSummaryStatusDeleted => '已刪除';

  @override
  String get featuresTransactionsRestoreCreatedTitle => '還原 AI 建立的交易';

  @override
  String get featuresTransactionsRestoreCreatedMessage =>
      '還原後這筆交易（含連動的轉帳或手續費交易）將被移除，且無法復原。確定要還原嗎？';

  @override
  String get featuresTransactionsRestoreNoteTitle => '還原備註';

  @override
  String get featuresTransactionsRestoreNoteConfirmMessage =>
      '還原後備註將復原為 AI 修改前的內容，且無法復原。確定要還原嗎？';

  @override
  String get featuresTransactionsRestoreNoteCurrentLabel => '目前備註';

  @override
  String get featuresTransactionsRestoreNotePreviewLabel => '還原後備註';

  @override
  String get featuresTransactionsPhotoOne => '照片 1';

  @override
  String featuresTransactionsPhotoCount(Object count) {
    return '照片 $count';
  }

  @override
  String get featuresTransactionsDateRequiredLabel => '日期 *';

  @override
  String get featuresTransactionsAmountRequiredLabel => '金額 *';

  @override
  String featuresTransactionsFxRateLabel(Object currency) {
    return '匯率（1 $currency = ? TWD）';
  }

  @override
  String get featuresTransactionsFxRatePlaceholder => '留空則使用系統匯率';

  @override
  String get featuresTransactionsLatestRateLoading => '查詢最新匯率中...';

  @override
  String get featuresTransactionsFxFeePlaceholder => '留空則由系統依卡片費率自動計算';

  @override
  String featuresTransactionsFxFeeHint(Object rate, Object suggestion) {
    return '卡片海外手續費率 $rate%$suggestion';
  }

  @override
  String featuresTransactionsFxFeeSuggestion(Object amount) {
    return '，建議值 NT\$ $amount';
  }

  @override
  String get featuresTransactionsPhotos => '照片';

  @override
  String get featuresTransactionsLoadingPhotos => '載入照片中...';

  @override
  String get featuresTransactionsTakePhoto => '拍照';

  @override
  String get featuresTransactionsChooseImage => '選擇圖片';

  @override
  String featuresTransactionsPhotoHelp(Object maxMb) {
    return '手機可直接拍照或從相簿選圖。最多 5 張，每張上限 $maxMb MB。';
  }

  @override
  String featuresTransactionsNewPhotos(Object count) {
    return '新增照片 $count';
  }

  @override
  String get featuresTransactionsRemove => '移除';

  @override
  String get featuresTransactionsChoosePhoto => '選擇照片';

  @override
  String get featuresTransactionsTransferOut => '轉出帳戶 *';

  @override
  String get featuresTransactionsTransferIn => '轉入帳戶 *';

  @override
  String get featuresTransactionsSelectPlaceholder => '請選擇';

  @override
  String get featuresTransactionsCreating => '建立中...';

  @override
  String get featuresTransactionsConfirmTransfer => '確認轉帳';

  @override
  String get featuresTransactionsBatchCategoryTitle => '批次變更分類';

  @override
  String get featuresTransactionsBatchDateTitle => '批次變更日期';

  @override
  String get featuresTransactionsNewCategory => '新分類';

  @override
  String get featuresTransactionsNewDate => '新日期';

  @override
  String featuresTransactionsApplyTo(Object count) {
    return '套用到 $count 筆';
  }

  @override
  String get featuresTransactionsDeleteMessage => '確定要刪除這筆交易記錄嗎？此操作無法復原。';

  @override
  String featuresTransactionsBatchDeleteConfirm(Object count) {
    return '確定要刪除選取的 $count 筆交易嗎？';
  }

  @override
  String featuresTransactionsUpdatedWithWarning(Object message) {
    return '交易已更新，但$message';
  }

  @override
  String featuresTransactionsCreatedWithWarning(Object message) {
    return '交易已建立，但$message';
  }

  @override
  String get featuresTransactionsMessagesEditTransferBlocked => '轉帳交易請改用刪除後重建';

  @override
  String get featuresTransactionsMessagesEditFxFeeBlocked =>
      '國外刷卡手續費為自動產生，請編輯對應的國外交易（修改後手續費會自動同步）';

  @override
  String get featuresTransactionsMessagesPhotoUploadFailed => '照片上傳失敗';

  @override
  String get featuresTransactionsMessagesDateRequired => '請選擇日期';

  @override
  String get featuresTransactionsMessagesAmountRequired => '請輸入有效金額';

  @override
  String get featuresTransactionsMessagesTransferAccountsRequired =>
      '請選擇轉出與轉入帳戶';

  @override
  String get featuresTransactionsMessagesTransferSameAccount => '轉出與轉入帳戶不可相同';

  @override
  String get featuresTransactionsTypeLabelsIncome => '收入';

  @override
  String get featuresTransactionsTypeLabelsExpense => '支出';

  @override
  String get featuresTransactionsTypeLabelsTransfer_in => '轉入';

  @override
  String get featuresTransactionsTypeLabelsTransfer_out => '轉出';

  @override
  String get featuresStocksTabsPortfolio => '持股總覽';

  @override
  String get featuresStocksTabsTransactions => '交易紀錄';

  @override
  String get featuresStocksTabsDividends => '股利紀錄';

  @override
  String get featuresStocksTabsRealized => '實現損益';

  @override
  String get featuresStocksTabsSettings => '交易設定';

  @override
  String get featuresStocksCommonStockLabel => '股票';

  @override
  String get featuresStocksCommonMarket => '市場';

  @override
  String get featuresStocksCommonMarketTaiwan => '台股';

  @override
  String get featuresStocksCommonMarketUs => '美股';

  @override
  String get featuresStocksCommonStockRequired => '股票 *';

  @override
  String get featuresStocksCommonStockTypeStock => '股票';

  @override
  String get featuresStocksCommonStockTypeEtf => 'ETF';

  @override
  String get featuresStocksCommonStockTypeWarrant => '權證';

  @override
  String get featuresStocksCommonDate => '日期';

  @override
  String get featuresStocksCommonShares => '股數';

  @override
  String get featuresStocksCommonPrice => '價格';

  @override
  String get featuresStocksCommonTotal => '合計';

  @override
  String get featuresStocksCommonReturnRate => '報酬率';

  @override
  String get featuresStocksCommonOverallReturnRate => '整體報酬率';

  @override
  String get featuresStocksCommonEstimatedPL => '預估損益';

  @override
  String get featuresStocksCommonRealizedPL => '實現損益';

  @override
  String get featuresStocksCommonTotalRealizedPL => '總實現損益';

  @override
  String get featuresStocksCommonYearRealizedPL => '今年實現損益';

  @override
  String get featuresStocksCommonRealizedCount => '已實現筆數';

  @override
  String featuresStocksCommonRecordsCount(Object count) {
    return '$count 筆';
  }

  @override
  String get featuresStocksCommonSellAverage => '賣出均價';

  @override
  String get featuresStocksCommonCostAverage => '成本均價';

  @override
  String get featuresStocksCommonFeeAndTax => '手續費+稅';

  @override
  String get featuresStocksCommonCashDividend => '現金股利';

  @override
  String get featuresStocksCommonStockDividend => '股票股利';

  @override
  String get featuresStocksCommonStockSymbol => '股票代碼 *';

  @override
  String get featuresStocksCommonStockName => '股票名稱';

  @override
  String get featuresStocksCommonSearching => '查詢中...';

  @override
  String get featuresStocksCommonCancelAccounting => '— 不入帳（純股票股利）—';

  @override
  String get featuresStocksCommonAutoCalculate => '自動計算';

  @override
  String get featuresStocksCommonBuy => '買進';

  @override
  String get featuresStocksCommonSell => '賣出';

  @override
  String get featuresStocksPortfolioTitle => '持股總覽';

  @override
  String get featuresStocksPortfolioTotalMarketValue => '股票總市值';

  @override
  String get featuresStocksPortfolioTotalCost => '總投入成本';

  @override
  String get featuresStocksPortfolioTotalDividend => '累計股利';

  @override
  String get featuresStocksPortfolioAddStock => '新增股票';

  @override
  String get featuresStocksPortfolioEditStock => '編輯股票';

  @override
  String get featuresStocksPortfolioNewStock => '新增股票';

  @override
  String get featuresStocksPortfolioUpdatePrices => '更新股價';

  @override
  String get featuresStocksPortfolioBatchUpdate => '批次自動更新';

  @override
  String get featuresStocksPortfolioUpdating => '更新中...';

  @override
  String get featuresStocksPortfolioPriceModalDescription =>
      '台股由 TWSE 查詢，美股由 Yahoo Finance 查詢；查價失敗時不會覆蓋原有價格。';

  @override
  String featuresStocksPortfolioPriceResult(Object updated) {
    return '更新完成：$updated 支成功。';
  }

  @override
  String featuresStocksPortfolioPriceResultWithFailed(
    Object updated,
    Object failed,
  ) {
    return '更新完成：$updated 支成功，$failed 支失敗。';
  }

  @override
  String get featuresStocksPortfolioBrowserQuoteUnavailable =>
      '瀏覽器端無法取得台灣證交所行情資料';

  @override
  String get featuresStocksPortfolioHeldShares => '持有股數';

  @override
  String featuresStocksPortfolioShareUnit(Object count) {
    return '$count 股';
  }

  @override
  String get featuresStocksPortfolioCurrentPrice => '目前股價';

  @override
  String get featuresStocksPortfolioHistoryChart => '歷史 K 線';

  @override
  String get featuresStocksPortfolioIntervalDay => '日';

  @override
  String get featuresStocksPortfolioIntervalWeek => '週';

  @override
  String get featuresStocksPortfolioIntervalMonth => '月';

  @override
  String get featuresStocksPortfolioChartInterval => 'K 線週期';

  @override
  String get featuresStocksPortfolioChartLoading => '載入歷史股價中...';

  @override
  String get featuresStocksPortfolioChartNoData => '此期間沒有歷史股價資料';

  @override
  String get featuresStocksPortfolioChartUnavailable => '歷史股價暫時無法取得，請稍後再試。';

  @override
  String get featuresStocksPortfolioChartOpen => '開盤';

  @override
  String get featuresStocksPortfolioChartHigh => '最高';

  @override
  String get featuresStocksPortfolioChartLow => '最低';

  @override
  String get featuresStocksPortfolioChartClose => '收盤';

  @override
  String get featuresStocksPortfolioChartBuy => '買進';

  @override
  String get featuresStocksPortfolioChartSell => '賣出';

  @override
  String get featuresStocksPortfolioChartRising => '收漲';

  @override
  String get featuresStocksPortfolioChartFalling => '收跌';

  @override
  String get featuresStocksPortfolioMarketValue => '市值';

  @override
  String featuresStocksPortfolioDividendMonths(Object months) {
    return '配息月份：$months';
  }

  @override
  String get featuresStocksPortfolioDividendMonthsEmpty => '尚無配息紀錄';

  @override
  String get featuresStocksPortfolioMessagesSymbolRequired => '請輸入股票代碼';

  @override
  String get featuresStocksTransactionsTitle => '股票交易紀錄';

  @override
  String get featuresStocksTransactionsAddTransaction => '新增交易';

  @override
  String get featuresStocksTransactionsEditTransaction => '編輯交易';

  @override
  String get featuresStocksTransactionsNewTransaction => '新增交易';

  @override
  String get featuresStocksTransactionsTypeLabel => '類型';

  @override
  String get featuresStocksTransactionsDateLabel => '日期 *';

  @override
  String get featuresStocksTransactionsSharesLabel => '股數 *';

  @override
  String get featuresStocksTransactionsPriceLabel => '單價 *';

  @override
  String get featuresStocksTransactionsFeeLabel => '手續費';

  @override
  String get featuresStocksTransactionsTaxLabel => '交易稅';

  @override
  String get featuresStocksTransactionsDeleteMessage => '確定要刪除此交易記錄嗎？';

  @override
  String get featuresStocksTransactionsMessagesStockRequired => '請選擇股票';

  @override
  String get featuresStocksTransactionsMessagesSharesRequired => '請輸入有效股數';

  @override
  String get featuresStocksTransactionsMessagesPriceRequired => '請輸入有效價格';

  @override
  String get featuresStocksTransactionsDayTradeLabel => '現股當沖（稅率減半）';

  @override
  String get featuresStocksTransactionsDayTradeHint =>
      '同一帳戶同日現款買進與現券賣出同種類同數量，賣出證交稅依證交稅條例第 2 條之 2 以 0.15% 計算。';

  @override
  String get featuresStocksTransactionsDayTradeBadge => '當沖';

  @override
  String get featuresStocksDividendsTitle => '股利紀錄';

  @override
  String get featuresStocksDividendsAddDividend => '新增股利';

  @override
  String get featuresStocksDividendsEditDividend => '編輯股利';

  @override
  String get featuresStocksDividendsNewDividend => '新增股利';

  @override
  String get featuresStocksDividendsSyncExDividends => '同步除權息';

  @override
  String get featuresStocksDividendsSyncDescription =>
      '依照您的持股紀錄，自動同步台股 TWSE 與美股 Yahoo Finance 的現金股利資料。';

  @override
  String get featuresStocksDividendsSyncStart => '開始同步';

  @override
  String get featuresStocksDividendsSyncing => '同步中...';

  @override
  String featuresStocksDividendsSyncResult(Object synced, Object skipped) {
    return '新增 $synced 筆，跳過 $skipped 筆。';
  }

  @override
  String featuresStocksDividendsSyncResultWithFailed(
    Object synced,
    Object skipped,
    Object failed,
  ) {
    return '新增 $synced 筆，跳過 $skipped 筆，其中 $failed 筆需要確認。';
  }

  @override
  String get featuresStocksDividendsSyncIssuesTitle => '需要確認的項目';

  @override
  String featuresStocksDividendsSyncIssuesExpand(Object count) {
    return '顯示全部 $count 項';
  }

  @override
  String get featuresStocksDividendsSyncIssuesCollapse => '收合';

  @override
  String get featuresStocksDividendsCashDividendLabel => '現金股利 (NT\$)';

  @override
  String get featuresStocksDividendsStockDividendLabel => '股票股利 (股)';

  @override
  String get featuresStocksDividendsDepositAccount => '入款帳戶';

  @override
  String get featuresStocksDividendsDeleteMessage => '確定要刪除此股利記錄嗎？';

  @override
  String get featuresStocksDividendsMessagesStockRequired => '請選擇股票';

  @override
  String get featuresStocksDividendsMessagesDividendRequired => '請輸入現金股利或股票股利';

  @override
  String get featuresStocksDividendsReinvestLabel => '股利再投資（DRIP）';

  @override
  String get featuresStocksDividendsReinvestHint =>
      '以現金股利再買入同一標的，系統會自動產生一筆買進紀錄並計入 FIFO 成本基礎。';

  @override
  String get featuresStocksDividendsReinvestSharesLabel => '再投資股數';

  @override
  String get featuresStocksDividendsReinvestPriceLabel => '再投資每股價格';

  @override
  String get featuresStocksDividendsReinvestBadge => '再投資';

  @override
  String get featuresStocksRealizedTitle => '實現損益';

  @override
  String get featuresStocksSettingsTitle => '交易設定';

  @override
  String get featuresStocksSettingsFeeTitle => '手續費 / 交易稅設定';

  @override
  String get featuresStocksSettingsFeeRate => '手續費率';

  @override
  String get featuresStocksSettingsFeeDiscount => '折扣 (0~1)';

  @override
  String get featuresStocksSettingsFeeMinLot => '最低手續費（整股）';

  @override
  String get featuresStocksSettingsFeeMinOdd => '最低手續費（零股）';

  @override
  String get featuresStocksSettingsSellTaxRateStock => '賣出稅率（股票）';

  @override
  String get featuresStocksSettingsSellTaxRateEtf => '賣出稅率（ETF）';

  @override
  String get featuresStocksSettingsSellTaxRateWarrant => '賣出稅率（權證）';

  @override
  String get featuresStocksSettingsSellTaxMin => '最低交易稅';

  @override
  String get featuresStocksSettingsSaveSettings => '儲存設定';

  @override
  String get featuresStocksSettingsStockStatusTitle => '股票狀態管理';

  @override
  String get featuresStocksSettingsCurrentPrice => '目前價格';

  @override
  String get featuresStocksSettingsNormalTracking => '正常追蹤';

  @override
  String get featuresStocksSettingsDelisted => '已下市';

  @override
  String get featuresStocksSettingsRestoreTracking => '恢復追蹤';

  @override
  String get featuresStocksSettingsMarkDelisted => '標記下市';

  @override
  String get featuresStocksSettingsRecurringTitle => '股票定期定額';

  @override
  String get featuresStocksSettingsAddRecurringShort => '新增';

  @override
  String get featuresStocksSettingsEditRecurring => '編輯定期定額';

  @override
  String get featuresStocksSettingsNewRecurring => '新增定期定額';

  @override
  String get featuresStocksSettingsRecurringAmountLabel => '金額 (NT\$) *';

  @override
  String get featuresStocksSettingsFrequency => '頻率';

  @override
  String get featuresStocksSettingsStartDate => '起始日期';

  @override
  String get featuresStocksSettingsLastGenerated => '上次產生';

  @override
  String get featuresStocksSettingsLastBought => '上次買進';

  @override
  String get featuresStocksSettingsStopReasonsAccount =>
      '扣款帳戶已經刪除，所以沒有買進。請編輯這個計畫，重新選擇帳戶。';

  @override
  String featuresStocksSettingsStopReasonsWaiting(Object date) {
    return '停在 $date 這一期，還沒有取得股價：可能是連假還沒開市，或暫時連不上資料來源。會自動再試，不用重新設定。';
  }

  @override
  String featuresStocksSettingsStopReasonsAmount(Object date) {
    return '從 $date 這一期起沒有買進：每期金額不夠買一股。請提高金額。';
  }

  @override
  String featuresStocksSettingsStopReasonsSkipped(Object date) {
    return '$date 這一期沒有買進：當天這檔股票沒有成交（例如停牌），或計畫那時是暫停的。不會補買。';
  }

  @override
  String featuresStocksSettingsStopReasonsNoPrice(Object date) {
    return '從 $date 這一期起連續幾期都沒有買進：這檔股票可能停牌、下市或代號有誤，或計畫那時是暫停的。恢復交易後會自動繼續；不想繼續請按暫停。';
  }

  @override
  String get featuresStocksSettingsActive => '啟用中';

  @override
  String get featuresStocksSettingsInactive => '已停用';

  @override
  String get featuresStocksSettingsDeleteRecurringConfirm => '確定要刪除此定期定額設定嗎？';

  @override
  String get featuresStocksSettingsFrequencyLabelsDaily => '每日';

  @override
  String get featuresStocksSettingsFrequencyLabelsWeekly => '每週';

  @override
  String get featuresStocksSettingsFrequencyLabelsMonthly => '每月';

  @override
  String get featuresStocksSettingsFrequencyLabelsYearly => '每年';

  @override
  String get featuresStocksSettingsMessagesSaved => '設定已儲存';

  @override
  String featuresStocksSettingsMessagesSaveFailed(Object message) {
    return '儲存失敗：$message';
  }

  @override
  String get featuresStocksSettingsMessagesStockRequired => '請選擇股票';

  @override
  String get featuresStocksSettingsMessagesAmountRequired => '請輸入有效金額';

  @override
  String featuresStocksSettingsMessagesStockStatusUpdated(
    Object symbol,
    Object status,
  ) {
    return '$symbol 已$status';
  }

  @override
  String get featuresStocksSettingsMessagesRestoredStatus => '恢復為正常追蹤';

  @override
  String get featuresStocksSettingsMessagesDelistedStatus => '標記為下市';

  @override
  String get featuresStocksSettingsMessagesDelistedUpdateFailed => '更新下市狀態失敗';

  @override
  String get notificationsBrand => 'AssetPilot';

  @override
  String get notificationsReportTypeDaily => '每日收支報表';

  @override
  String get notificationsReportTypeWeekly => '每週收支報表';

  @override
  String get notificationsReportTypeMonthly => '每月收支報表';

  @override
  String notificationsSubjectDaily(Object date, Object weekday) {
    return '每日收支報表｜$date（週$weekday）';
  }

  @override
  String notificationsSubjectWeekly(Object start, Object end) {
    return '每週收支報表｜$start ~ $end';
  }

  @override
  String notificationsSubjectMonthly(Object month) {
    return '每月收支報表｜$month';
  }

  @override
  String notificationsHeaderTitleDaily(
    Object name,
    Object date,
    Object weekday,
  ) {
    return '$name，$date（週$weekday）的收支';
  }

  @override
  String notificationsHeaderTitleWeekly(Object name, Object start, Object end) {
    return '$name，$start ~ $end 的收支';
  }

  @override
  String notificationsHeaderTitleMonthly(Object name, Object month) {
    return '$name，$month 月的收支';
  }

  @override
  String notificationsHeaderMetaDaily(Object date, Object sendDate) {
    return '📅 報表日 $date　·　寄送日 $sendDate';
  }

  @override
  String notificationsHeaderMetaWeekly(
    Object start,
    Object end,
    Object sendDate,
  ) {
    return '📅 報表區間 $start ~ $end　·　寄送日 $sendDate';
  }

  @override
  String notificationsHeaderMetaMonthly(Object month, Object sendDate) {
    return '📅 報表月 $month　·　寄送日 $sendDate';
  }

  @override
  String notificationsBannerDaily(
    Object date,
    Object weekday,
    Object sendDate,
  ) {
    return '統計昨日（$date 週$weekday）整日收支，今日（$sendDate）寄出';
  }

  @override
  String notificationsBannerWeekly(Object start, Object end, Object sendDate) {
    return '統計過去 7 日（$start ~ $end，共 7 天）收支，今日（$sendDate）寄出';
  }

  @override
  String notificationsBannerMonthly(
    Object month,
    Object start,
    Object end,
    Object sendDate,
  ) {
    return '統計上月（$month，$start ~ $end）整月收支，本月（$sendDate）寄出';
  }

  @override
  String get notificationsLeadDaily => '昨日';

  @override
  String get notificationsLeadWeekly => '本週';

  @override
  String get notificationsLeadMonthly => '上月';

  @override
  String notificationsKpiIncome(Object lead) {
    return '$lead收入';
  }

  @override
  String notificationsKpiExpense(Object lead) {
    return '$lead支出';
  }

  @override
  String notificationsKpiNet(Object lead) {
    return '$lead淨額';
  }

  @override
  String get notificationsCompareLabelDaily => '對比前日';

  @override
  String get notificationsCompareLabelWeekly => '對比上週';

  @override
  String get notificationsCompareLabelMonthly => '對比上月';

  @override
  String notificationsPeriodLabelDaily(Object date) {
    return '昨日（$date）';
  }

  @override
  String notificationsPeriodLabelWeekly(Object start, Object end) {
    return '過去 7 日（$start ~ $end）';
  }

  @override
  String notificationsPeriodLabelMonthly(Object month) {
    return '上月（$month）';
  }

  @override
  String get notificationsSectionsBalance => '帳戶餘額';

  @override
  String get notificationsSectionsTopCategories => '本月支出 Top 5';

  @override
  String notificationsSectionsTopCategoriesMonthly(Object month) {
    return '$month 月支出 Top 5';
  }

  @override
  String get notificationsSectionsDailyDetail => '每日明細';

  @override
  String notificationsSectionsMonthlyAccrual(Object month) {
    return '本月累計（$month）';
  }

  @override
  String get notificationsSectionsStock => '股票投資';

  @override
  String get notificationsSectionsRecentDaily => '昨日交易';

  @override
  String get notificationsSectionsRecentWeekly => '本週交易';

  @override
  String get notificationsSectionsRecentMonthly => '上月交易';

  @override
  String get notificationsLabelsIncome => '收入';

  @override
  String get notificationsLabelsExpense => '支出';

  @override
  String get notificationsLabelsNet => '淨額';

  @override
  String get notificationsLabelsCost => '總成本';

  @override
  String get notificationsLabelsMarketValue => '市值';

  @override
  String get notificationsLabelsUnrealizedPL => '未實現損益';

  @override
  String get notificationsLabelsReturnRate => '報酬率';

  @override
  String get notificationsLabelsUncategorized => '未分類';

  @override
  String get notificationsTableDate => '日期';

  @override
  String get notificationsEmptyNoAccount => '尚無帳戶';

  @override
  String get notificationsEmptyNoExpense => '尚無支出紀錄';

  @override
  String notificationsEmptyNoTx(Object label) {
    return '$label沒有交易';
  }

  @override
  String notificationsStockInline(Object marketValue, Object pl) {
    return '股票投資：市值 $marketValue，未實現損益 $pl';
  }

  @override
  String get notificationsCtaViewFullReport => '查看完整報表';

  @override
  String get notificationsReminderAltText => '記錄支出提醒';

  @override
  String get notificationsReminderTitle => '記得記錄今天的支出';

  @override
  String notificationsReminderBody(Object name) {
    return '$name，花 10 秒把今天的支出補上，月底比較不會漏帳。';
  }

  @override
  String get notificationsReminderHint => '按下新增支出後，直接輸入：金額 備註 日期（日期可省略）';

  @override
  String get notificationsReminderFallbackName => '你';

  @override
  String get notificationsReminderAddExpense => '新增支出';

  @override
  String get notificationsReminderViewToday => '查看今天紀錄';

  @override
  String get notificationsFallbackUser => '使用者';

  @override
  String get mobileLegacyMessagebde18a20 => '・不計入總資產';

  @override
  String get mobileLegacyNoneCreateAsParent => '（無，作為父分類）';

  @override
  String get mobileLegacyHomeShowsMonthlyIncomeExpensesNetCashFlow =>
      '「首頁」依月份顯示收入、支出、淨額與支出分類圓餅圖，左右切換月份，一眼看懂錢花到哪裡。';

  @override
  String get mobileLegacyPaymentsAreAssignedToTheStatementTheySettle =>
      '「繳款」已對應回它所清償的帳單（結帳後下一期繳清的金額算回該期）。';

  @override
  String get mobileLegacy0NoPayment => '0＝不還';

  @override
  String get mobileLegacyMon => '一';

  @override
  String get mobileLegacyStock => '一般股票';

  @override
  String get mobileLegacyStocks => '一般股票（%）';

  @override
  String get mobileLegacyTue => '二';

  @override
  String get mobileLegacyDepositAccountRequiredForCashDividends =>
      '入款帳戶（含現金股利時必填）';

  @override
  String get mobileLegacyWed => '三';

  @override
  String get mobileLegacyPreviousStatement => '上期帳單 ';

  @override
  String get mobileLegacyNext => '下一步';

  @override
  String get mobileLegacyDelisted => '下市';

  @override
  String get mobileLegacySubcategory => '子分類';

  @override
  String get mobileLegacyDeleted => '已刪除';

  @override
  String get mobileLegacyUpdated => '已更新';

  @override
  String get mobileLegacyLinked => '已綁定';

  @override
  String get mobileLegacyUnlinked => '已解除綁定';

  @override
  String get mobileLegacyTotalRealizedPL => '已實現損益合計';

  @override
  String get mobileLegacyFri => '五';

  @override
  String get mobileLegacyStandardRate01 => '公定 0.1%';

  @override
  String get mobileLegacyStandardRate03 => '公定 0.3%';

  @override
  String get mobileLegacySat => '六';

  @override
  String get mobileLegacyCategoryName => '分類名稱';

  @override
  String get mobileLegacyFeeOptional => '手續費（選填）';

  @override
  String get mobileLegacyLeaveFeeAndTaxBlankToCalculateThem =>
      '手續費／證交稅留空則由後端自動計算';

  @override
  String get mobileLegacyCommissionRate => '手續費率（%）';

  @override
  String get mobileLegacyDay => '日';

  @override
  String get mobileLegacyMonthlyBudget => '月度總預算';

  @override
  String get mobileLegacyParentCategoryNoneCreatesAParent => '父分類（不選＝建立父分類）';

  @override
  String get mobileLegacyTheme => '主題';

  @override
  String get mobileLegacyThu => '四';

  @override
  String get mobileLegacyUnnamedPasskey => '未命名 Passkey';

  @override
  String get mobileLegacyUnknownCategory => '未知分類';

  @override
  String get mobileLegacyNotLinked => '未綁定';

  @override
  String get mobileLegacyNoTransactionsThisMonth => '本月尚無交易';

  @override
  String get mobileLegacyNoBudgetThisMonth => '本月尚無預算';

  @override
  String get mobileLegacyNetThisMonth => '本月淨額';

  @override
  String get mobileLegacyPositiveWholeNumber => '正整數';

  @override
  String get mobileLegacyDeletePermanently => '永久刪除';

  @override
  String get mobileLegacyPermanentlyDeleteYourAccountAndAllData =>
      '永久刪除帳號與所有資料，無法復原';

  @override
  String get mobileLegacyNoReleaseNotesAvailable => '目前沒有更新內容';

  @override
  String get mobileLegacyCurrentDevice => '目前裝置';

  @override
  String get mobileLegacyTransactions => '交易';

  @override
  String get mobileLegacyAll => '全部';

  @override
  String get mobileLegacyAllCategories => '全部分類';

  @override
  String get mobileLegacyAllAccounts => '全部帳戶';

  @override
  String get mobileLegacyPaymentAmountForEachCardInCardCurrency =>
      '各卡還款金額（以卡片幣別計）';

  @override
  String get mobileLegacySyncDividends => '同步股利';

  @override
  String get mobileLegacyNameOptionalFilledAutomatically => '名稱（選填，留空自動帶入）';

  @override
  String get mobileLegacyAddATickerSuchAs2330OnThe =>
      '在「股票」分頁輸入股票代號（例如 2330）即可追蹤即時股價、未實現與已實現損益，系統還會自動同步除權息。';

  @override
  String get mobileLegacyTapOnTheTransactionsTabToAddIncome =>
      '在底部「記帳」分頁點右下角的「＋」即可新增收入或支出，支援多幣別與帳戶轉帳。交易往左滑可刪除、點一下可編輯。';

  @override
  String get mobileLegacyNoDataForThisPeriod => '此區間無資料';

  @override
  String get mobileLegacyThisPermanentlyDeletesYourAccountAndAllData =>
      '此操作將永久刪除您的帳號與所有資料（交易、帳戶、股票與設定），且無法復原。';

  @override
  String get mobileLegacyCustomizeScheduledCashFlowReports => '自訂定期收支報表寄送時間';

  @override
  String get mobileLegacyAutomatic => '自動';

  @override
  String get mobileLegacyAtLeast8Characters => '至少 8 字元';

  @override
  String get mobileLegacyAtLeast8CharactersWithUppercaseLowercaseNumbers =>
      '至少 8 字元，含大小寫、數字與特殊符號';

  @override
  String
  get mobileLegacyYourPersonalFinanceCompanionForTransactionsBudgetsTaiwan =>
      '你的個人資產管家——記帳、預算、台股投資與統計報表，一個 App 全部搞定。花一分鐘快速認識主要功能。';

  @override
  String get mobileLegacyDeletePasskey => '刪除 Passkey';

  @override
  String get mobileLegacyDeleteCategory => '刪除分類';

  @override
  String get mobileLegacyDeleteTransaction => '刪除交易';

  @override
  String get mobileLegacyDeleteDividend => '刪除股利';

  @override
  String get mobileLegacyDeleteStock => '刪除股票';

  @override
  String get mobileLegacyDeleteAccount => '刪除帳戶';

  @override
  String get mobileLegacyDeleteSchedule => '刪除排程';

  @override
  String get mobileLegacyDeletePhoto => '刪除照片';

  @override
  String get mobileLegacyADepositAccountIsRequiredForCashDividends =>
      '含現金股利時，入款帳戶為必填';

  @override
  String get mobileLegacyNoTransactionsMatchTheseFilters => '找不到符合篩選的交易';

  @override
  String get mobileLegacyDiscount01 => '折讓（0~1）';

  @override
  String get mobileLegacyImproved => '改進';

  @override
  String get mobileLegacyMore => '更多';

  @override
  String get mobileLegacyUpdatedd9db02d0 => '更新';

  @override
  String get mobileLegacyLastDayOfEachMonth => '每月最後一天';

  @override
  String get mobileLegacyNoPricesToUpdate => '沒有可更新的股價';

  @override
  String get mobileLegacyNoNewDividendsToSync => '沒有新的股利可同步';

  @override
  String get mobileLegacySignedOutAndClearedTheLocalSession => '使用者登出，已清除本機登入';

  @override
  String get mobileLegacyGettingStarted => '使用教學';

  @override
  String get mobileLegacyExample06MeansA40Discount => '例：0.6 代表 6 折';

  @override
  String get mobileLegacyExample15Means15FeesAre =>
      '例：1.5 代表 1.5%，外幣刷卡時自動計算手續費';

  @override
  String get mobileLegacyUseMoreToSetMonthlyBudgetsViewReports =>
      '到「更多」設定每月預算、查看統計報表、管理帳戶與分類，還能設定固定收支與報表通知。準備好了，開始記錄吧！';

  @override
  String get mobileLegacyStandardBrokerageRate01425 => '券商公定 0.1425%';

  @override
  String get mobileLegacyNotSentYet => '尚未寄送';

  @override
  String get mobileLegacyNoRealizedReturns => '尚無已實現損益';

  @override
  String get mobileLegacyNoCategoriesYet => '尚無分類';

  @override
  String get mobileLegacyNoTransactionsYetTapAddTransactionToBegin =>
      '尚無交易，點右下角記一筆';

  @override
  String get mobileLegacyNoRecurringTransactions => '尚無固定收支';

  @override
  String get mobileLegacyNoDividendRecords => '尚無股利紀錄';

  @override
  String get mobileLegacyNoStockTransactions => '尚無股票交易';

  @override
  String get mobileLegacyNoHoldingsYet => '尚無持股';

  @override
  String get mobileLegacyN => '尚無排程，點右下角新增\\n可設定每日／每週／每月定時收到收支報表';

  @override
  String get mobileLegacyNoSignInHistory => '尚無登入紀錄';

  @override
  String
  get mobileLegacyCompleteRegistrationInTheBrowserDeviceBiometricsRequired =>
      '於瀏覽器完成註冊（需裝置生物辨識）';

  @override
  String get mobileLegacyNotice => '注意';

  @override
  String get mobileLegacyDividends => '股利';

  @override
  String get mobileLegacyDividendSyncCompleted => '股利同步完成';

  @override
  String get mobileLegacyTickerEG2330 => '股票代號（如 2330）';

  @override
  String get mobileLegacyStockMarketValue => '股票市值';

  @override
  String get mobileLegacyHoldings => '持股';

  @override
  String get mobileLegacyDayOfWeek => '星期';

  @override
  String get mobileLegacyViewTheCurrentVersionAndReleaseNotes => '查看目前版本與更新內容';

  @override
  String get mobileLegacyRename => '重新命名';

  @override
  String get mobileLegacyCheckAgain => '重新檢查';

  @override
  String get mobileLegacyRetry => '重試';

  @override
  String get mobileLegacyHome => '首頁';

  @override
  String get mobileLegacyFixed => '修正';

  @override
  String get mobileLegacyApply => '套用';

  @override
  String get mobileLegacyTime => '時間';

  @override
  String get mobileLegacyForeignTransactionFeeInTwdOptional => '海外手續費 TWD（選填）';

  @override
  String get mobileLegacyAddTransaction => '記一筆';

  @override
  String get mobileLegacyTransactions8084a8ea => '記帳';

  @override
  String get mobileLegacyStartDate => '起始日';

  @override
  String get mobileLegacyTrackTaiwanStocks => '追蹤台股投資';

  @override
  String get mobileLegacyStockDividendSharesOptional => '配股股數（選填）';

  @override
  String get mobileLegacyForeignCardFeesAreGeneratedAutomaticallyEditThe =>
      '國外刷卡手續費由原交易自動產生，請編輯對應的國外交易';

  @override
  String get mobileLegacyPasswordMustBeAtLeast8Characters => '密碼長度至少 8 字元';

  @override
  String get mobileLegacyAccountName => '帳戶名稱';

  @override
  String get mobileLegacyAccountDeleted => '帳號已刪除';

  @override
  String get mobileLegacyAccountSecurity => '帳號安全';

  @override
  String get mobileLegacyLinkedAccounts => '帳號綁定';

  @override
  String get mobileLegacyFrequentlyUsedCurrencies => '常用幣別';

  @override
  String get mobileLegacyChooseFromGallery => '從相簿選擇';

  @override
  String get mobileLegacyEnabled => '啟用';

  @override
  String get mobileLegacyDark => '深色';

  @override
  String get mobileLegacyLight => '淺色';

  @override
  String get mobileLegacyClearDates => '清除日期';

  @override
  String get mobileLegacyClearFilters => '清除篩選';

  @override
  String get mobileLegacyCashDividendTotalOptional => '現金股利（總額，選填）';

  @override
  String get mobileLegacyEnterACashOrStockDividend => '現金股利與配股至少填一項';

  @override
  String get mobileLegacyWhenSetTheAccountCardShowsSpendingFor =>
      '設定後帳戶卡片會顯示本期帳單消費，留空則不統計';

  @override
  String get mobileLegacyNoteOptional => '備註（選填）';

  @override
  String get mobileLegacyNoteKeyword => '備註關鍵字';

  @override
  String get mobileLegacyMinimumTransactionTax => '最低證交稅';

  @override
  String get mobileLegacyUpTo5PhotosPerTransaction => '單筆交易最多上傳 5 張照片';

  @override
  String get mobileLegacyReportNotifications => '報表通知';

  @override
  String get mobileLegacySeeYourCompleteCashFlow => '掌握收支全貌';

  @override
  String get mobileLegacyUnableToOpenBrowser => '無法開啟瀏覽器';

  @override
  String get mobileLegacyUnableToOpenTheBrowserForGoogleSign =>
      '無法開啟瀏覽器進行 Google 登入';

  @override
  String get mobileLegacyUnableToOpenTheBrowserForPasskeySign =>
      '無法開啟瀏覽器進行 Passkey 登入';

  @override
  String get mobileLegacyYourSessionExpiredSignInAgain => '登入已過期，請重新登入';

  @override
  String get mobileLegacyTheSignInResponseDidNotIncludeAn =>
      '登入回應未包含認證 Cookie，請確認後端設定';

  @override
  String get mobileLegacySignedIn => '登入成功';

  @override
  String get mobileLegacySignInHistory => '登入紀錄';

  @override
  String get mobileLegacySignedInDevices => '登入裝置';

  @override
  String get mobileLegacySignInRequestConnectionFailed => '登入請求連線失敗';

  @override
  String get mobileLegacyEndDate => '結束日';

  @override
  String get mobileLegacyTheSignUpResponseDidNotIncludeAn =>
      '註冊回應未包含認證 Cookie，請確認後端設定';

  @override
  String get mobileLegacySignUpAndSignIn => '註冊並登入';

  @override
  String get mobileLegacyBuy => '買';

  @override
  String get mobileLegacyFrequency => '週期';

  @override
  String get mobileLegacyExchangeRateMustBeGreaterThan0 => '匯率須大於 0';

  @override
  String get mobileLegacyReturns => '損益';

  @override
  String get mobileLegacyAddPasskey => '新增 Passkey';

  @override
  String get mobileLegacyAddStockTransaction => '新增股票交易';

  @override
  String get mobileLegacyAddSchedule => '新增排程';

  @override
  String get mobileLegacyAddReportSchedule => '新增報表排程';

  @override
  String get mobileLegacyAddPhotosOptional => '新增照片（選填）';

  @override
  String get mobileLegacyFailedToLoadPhoto => '照片載入失敗';

  @override
  String get mobileLegacyLink => '綁定';

  @override
  String get mobileLegacyLinkingIsCompletedInTheBrowserBeforeUnlinking =>
      '綁定需於瀏覽器完成授權；解除綁定前請確認仍可用其他方式登入。';

  @override
  String get mobileLegacyUnlink => '解除';

  @override
  String get mobileLegacyPersonalFinanceAndroidApp => '資產管理 · 安卓客戶端';

  @override
  String get mobileLegacyPersonalFinanceIosApp => '資產管理 · iOS 客戶端';

  @override
  String get mobileLegacySkip => '跳過';

  @override
  String get mobileLegacyMinimumOddLotCommission => '零股最低手續費';

  @override
  String get mobileLegacyIncorrectEmailOrPassword => '電子郵件或密碼錯誤';

  @override
  String get mobileLegacyDefaultCurrency => '預設幣別';

  @override
  String get mobileLegacyDefaultAndFrequentlyUsedCurrencies => '預設幣別與常用幣別';

  @override
  String get mobileLegacyBudgets => '預算';

  @override
  String get mobileLegacyBudgetsReportsAndMore => '預算、報表與更多';

  @override
  String get mobileLegacyBudgetAmount => '預算金額';

  @override
  String get mobileLegacyCurrencySettings => '幣別設定';

  @override
  String get mobileLegacyBank => '銀行';

  @override
  String get mobileLegacyBankBalance => '銀行餘額';

  @override
  String get mobileLegacyACreditCardAndANonCreditCard =>
      '需至少一張信用卡與一個非信用卡帳戶才能還款';

  @override
  String get mobileLegacyIncludeUppercaseLowercaseNumbersAndSymbols =>
      '需含大小寫、數字與特殊符號';

  @override
  String get mobileLegacyIncludeUppercaseLowercaseNumbersAndSymbols21fb52f3 =>
      '需含大寫、小寫、數字與特殊符號';

  @override
  String get mobileLegacyDeleteThisReportNotificationSchedule => '確定刪除此報表通知排程？';

  @override
  String get mobileLegacyDeleteThisUploadedPhotoThisCannotBeUndone =>
      '確定要刪除這張已上傳的照片嗎？此動作無法復原。';

  @override
  String get mobileLegacyEditStockTransaction => '編輯股票交易';

  @override
  String get mobileLegacyEditReportSchedule => '編輯報表排程';

  @override
  String get mobileLegacyCompleteTheVerificationBelowFirst => '請先完成下方的真人驗證';

  @override
  String get mobileLegacyAddAStockOnTheHoldingsTabFirst => '請先到「持股」分頁新增股票';

  @override
  String get mobileLegacySelectAParentCategoryFirst => '請先選擇父分類';

  @override
  String get mobileLegacyEnterAPaymentForAtLeastOneCard => '請至少填一張卡的還款金額';

  @override
  String get mobileLegacySelectAtLeastOneNotificationMethod => '請至少選擇一種通知方式';

  @override
  String get mobileLegacyEnterANumberGreaterThanOrEqualTo => '請輸入 ≥ 0 的數字';

  @override
  String get mobileLegacyEnterAValueFrom1To31 => '請輸入 1~31';

  @override
  String get mobileLegacyEnterAnAmountGreaterThan0 => '請輸入大於 0 的金額';

  @override
  String get mobileLegacyEnterATicker => '請輸入代號';

  @override
  String get mobileLegacyEnterAPositiveWholeNumber => '請輸入正整數';

  @override
  String get mobileLegacyEnterAName => '請輸入名稱';

  @override
  String get mobileLegacyEnterAValidEmailAddress => '請輸入有效的電子郵件';

  @override
  String get mobileLegacyEnterYourPasswordToConfirm => '請輸入密碼以確認';

  @override
  String get mobileLegacyEnterTheAccountEmailToConfirm => '請輸入帳號電子信箱以確認';

  @override
  String get mobileLegacyEnterADisplayName => '請輸入顯示名稱';

  @override
  String get mobileLegacySelectASubcategory => '請選擇子分類';

  @override
  String get mobileLegacySelectACategory => '請選擇分類';

  @override
  String get mobileLegacySelectAParentCategory => '請選擇父分類';

  @override
  String get mobileLegacySelectAnAccount => '請選擇帳戶';

  @override
  String get mobileLegacySelectADestinationAccount => '請選擇轉入帳戶';

  @override
  String get mobileLegacySell => '賣';

  @override
  String get mobileLegacyMinimumBoardLotCommission => '整股最低手續費';

  @override
  String get mobileLegacyFilter => '篩選';

  @override
  String get mobileLegacyFilterTransactions => '篩選交易';

  @override
  String get mobileLegacyChooseTheme => '選擇主題';

  @override
  String get mobileLegacyLogTransactionsInSeconds => '隨手記一筆';

  @override
  String get mobileLegacyMarketValue => '總市值';

  @override
  String get mobileLegacyTotalAssetsInTwd => '總資產（換算 TWD）';

  @override
  String get mobileLegacyDonTHaveAnAccountSignUp => '還沒有帳號？註冊';

  @override
  String get mobileLegacyPaymentRecorded => '還款已記錄';

  @override
  String get mobileLegacyToAccount => '轉入帳戶';

  @override
  String get mobileLegacyFromAccount => '轉出帳戶';

  @override
  String get mobileLegacyTheSourceAndDestinationAccountsMustDiffer =>
      '轉出與轉入不可相同';

  @override
  String get mobileLegacyEditTransfersInTheWebApp => '轉帳請於網頁版編輯';

  @override
  String get mobileLegacyTransactionTaxSell => '證交稅（賣出）';

  @override
  String get mobileLegacyTransactionTaxOptional => '證交稅（選填）';

  @override
  String get mobileLegacyTypeAffectsTransactionTax => '類型（影響證交稅率）';

  @override
  String get mobileLegacyWarrants => '權證（%）';

  @override
  String get mobileLegacyWelcomeToAssetpilot => '歡迎使用 AssetPilot';

  @override
  String get mobileLegacyOtherDevicesWillBeSignedOutAfterThis => '變更後其他裝置將被登出。';

  @override
  String get mobileLegacyTestSentryConfiguration => '驗證 Sentry 設定（測試用）';

  @override
  String get mobileLegacyApiReturned401TheExpiredLocalSessionWas =>
      'API 回應 401，工作階段已過期並清除本機登入';

  @override
  String get mobileLegacyApiRequestFailed => 'API 請求失敗';

  @override
  String get mobileLegacyApiRequestConnectionFailed => 'API 請求連線失敗';

  @override
  String get mobileLegacyTheAppSignInResponseDidNotInclude =>
      'App 登入回應未包含認證 Cookie';

  @override
  String get mobileLegacyEmailNotifications => 'Email 通知';

  @override
  String get mobileLegacyTheGoogleSignInResponseDidNotInclude =>
      'Google 登入回應未包含認證 Cookie';

  @override
  String get mobileLegacyGoogleSignInStateMismatchTryAgain =>
      'Google 登入狀態不符，請重試';

  @override
  String get mobileLegacyGoogleSignInTimedOutOrWasCancelled =>
      'Google 登入逾時或已取消';

  @override
  String get mobileLegacyPasskeySignInTimedOutOrWasCancelled =>
      'Passkey 登入逾時或已取消';

  @override
  String get mobileLegacyTwdIsAlwaysIncludedSelectedCurrenciesAppearFirst =>
      'TWD 一律包含。勾選的幣別會出現在交易/固定收支的幣別清單前段。';

  @override
  String mobileDynamicDayOfMonth(Object day) {
    return '$day 號';
  }

  @override
  String mobileDynamicLastSent(Object value) {
    return '上次寄送 $value';
  }

  @override
  String mobileDynamicCurrentVersion(Object version) {
    return '目前版本 v$version';
  }

  @override
  String mobileDynamicVersionAvailable(Object version) {
    return '有新版本 v$version 可更新';
  }

  @override
  String mobileDynamicMonthlyOnDay(Object day) {
    return '每月 $day 號';
  }

  @override
  String mobileDynamicEveryWeekday(Object weekday) {
    return '每週$weekday';
  }

  @override
  String mobileDynamicWeekday(Object weekday) {
    return '星期$weekday';
  }

  @override
  String mobileDynamicCreatedAt(Object value) {
    return '建立於 $value';
  }

  @override
  String mobileDynamicFailedToLoad(Object value) {
    return '載入失敗：$value';
  }

  @override
  String mobileDynamicUnexpectedError(Object value) {
    return '發生未預期的錯誤：$value';
  }

  @override
  String mobileDynamicProviderLoginFailed(Object provider, Object error) {
    return '$provider 登入失敗：$error';
  }

  @override
  String mobileDynamicFailedUpdatePrices(Object value) {
    return '更新股價失敗：$value';
  }

  @override
  String mobileDynamicFailedSyncDividends(Object value) {
    return '同步股利失敗：$value';
  }

  @override
  String mobileDynamicPhotoUploadFailed(Object value) {
    return '照片上傳失敗：$value';
  }

  @override
  String mobileDynamicRequestFailed(Object code) {
    return '請求失敗（HTTP $code）';
  }

  @override
  String mobileDynamicLoginHttpFailed(Object code) {
    return '登入失敗（HTTP $code）';
  }

  @override
  String mobileDynamicBackendConnectFailed(Object target, Object error) {
    return '無法連線到後端（$target）：$error';
  }

  @override
  String mobileDynamicConfirmDeleteNamed(Object name) {
    return '確定刪除「$name」？';
  }

  @override
  String mobileDynamicUnlinkProvider(Object provider) {
    return '解除 $provider 綁定';
  }

  @override
  String mobileDynamicConfirmUnlinkProvider(Object provider) {
    return '確定解除與 $provider 的綁定？';
  }

  @override
  String mobileDynamicProviderBinding(Object provider) {
    return '$provider 綁定';
  }

  @override
  String mobileDynamicAllForName(Object name) {
    return '$name（全部）';
  }

  @override
  String mobileDynamicUnknownHttpMethod(Object method) {
    return '未知的 HTTP method: $method';
  }

  @override
  String mobileDynamicDeleteAccountName(Object name) {
    return '確定刪除「$name」？相關交易可能一併受影響。';
  }

  @override
  String mobileDynamicCurrentSpending(Object amount, Object range) {
    return '本期消費 $amount$range';
  }

  @override
  String mobileDynamicSpentAmount(Object amount) {
    return '消費 $amount';
  }

  @override
  String mobileDynamicPaidAmount(Object amount) {
    return '已繳 $amount';
  }

  @override
  String mobileDynamicStatementCloses(Object name, Object day) {
    return '$name　每月結帳日 $day 號';
  }

  @override
  String mobileDynamicAddBudgetForMonth(Object month) {
    return '新增預算（$month）';
  }

  @override
  String mobileDynamicRecurringSubtitle(
    Object frequency,
    Object account,
    Object startDate,
  ) {
    return '$frequency・$account・自 $startDate';
  }

  @override
  String mobileDynamicReportTotalExpense(Object total) {
    return '總支出：$total';
  }

  @override
  String mobileDynamicReportTotalIncome(Object total) {
    return '總收入：$total';
  }

  @override
  String mobileDynamicDeleteTransactionDate(Object date) {
    return '確定刪除這筆 $date 的交易？此動作無法復原。';
  }

  @override
  String mobileDynamicDeleteTransactionCompact(Object date) {
    return '確定刪除這筆$date的交易？';
  }

  @override
  String mobileDynamicExchangeRateForCurrency(Object currency) {
    return '匯率（1 $currency = ? TWD）';
  }

  @override
  String mobileDynamicCardRateAutoFee(Object rate) {
    return '此卡費率 $rate%，留空將自動計算';
  }

  @override
  String mobileDynamicUploadedPhotosCount(Object count) {
    return '已上傳照片（$count）';
  }

  @override
  String mobileDynamicAddPhotosCount(Object count) {
    return '新增照片（$count/5）';
  }

  @override
  String mobileDynamicStockPricesUpdated(Object count) {
    return '已更新 $count 檔股價';
  }

  @override
  String mobileDynamicStockPricesUpdatedWithFailed(
    Object count,
    Object failed,
  ) {
    return '已更新 $count 檔股價，$failed 檔查詢失敗';
  }

  @override
  String mobileDynamicDeleteStock(Object symbol, Object name) {
    return '確定刪除「$symbol $name」？其所有交易與股利紀錄將一併刪除，無法復原。';
  }

  @override
  String mobileDynamicStockHoldingSubtitle(
    Object shares,
    Object avgCost,
    Object currentPrice,
  ) {
    return '$shares 股・均價 $avgCost・現價 $currentPrice';
  }

  @override
  String mobileDynamicStockTransactionSubtitle(
    Object date,
    Object shares,
    Object price,
  ) {
    return '$date・$shares 股 @ $price';
  }

  @override
  String mobileDynamicDeleteDividend(Object symbol, Object date) {
    return '確定刪除 $symbol 於 $date 的股利紀錄？';
  }

  @override
  String mobileDynamicDividendsSynced(Object count) {
    return '已同步 $count 筆股利';
  }

  @override
  String mobileDynamicDividendsSyncedWithSkipped(Object count, Object skipped) {
    return '已同步 $count 筆股利，略過 $skipped 筆';
  }

  @override
  String mobileDynamicCashDividend(Object amount) {
    return '現金 $amount';
  }

  @override
  String mobileDynamicStockDividendShares(Object shares) {
    return '配股 $shares 股';
  }

  @override
  String mobileDynamicRealizedTransactionSubtitle(Object date, Object shares) {
    return '$date・賣 $shares 股';
  }

  @override
  String dashboardDataStatusQueriedAt(Object time) {
    return '資料查詢時間 $time';
  }

  @override
  String get dashboardAttentionTitle => '待處理';

  @override
  String get dashboardAttentionAllClear => '目前沒有需要處理的事項';

  @override
  String dashboardAttentionRecurring(Object count) {
    return '$count 筆固定收支需要檢查';
  }

  @override
  String dashboardAttentionUncategorized(Object count, Object amount) {
    return '$count 筆未分類交易 · $amount';
  }

  @override
  String dashboardAttentionUnpriced(Object count) {
    return '$count 檔持倉尚無價格';
  }

  @override
  String get dashboardDriversTitle => '本月 Top 3 驅動因素';

  @override
  String dashboardDriversSubtitle(Object month) {
    return '$month 金額最高的收入與支出項目';
  }

  @override
  String dashboardDriversShare(Object share) {
    return '占此類型 $share%';
  }

  @override
  String get dashboardPersonalizeTrigger => '編輯首頁';

  @override
  String get dashboardPersonalizeTitle => '自訂首頁';

  @override
  String get dashboardPersonalizeDescription => '選擇要顯示的模組，並依你的使用順序排列。';

  @override
  String get dashboardPersonalizeModulesAssets => '資產概覽';

  @override
  String get dashboardPersonalizeModulesAttention => '需要處理';

  @override
  String get dashboardPersonalizeModulesWhyChanged => '現金流為何變動';

  @override
  String get dashboardPersonalizeModulesSummary => '每月收支總覽';

  @override
  String get dashboardPersonalizeModulesHeatmap => '每日消費';

  @override
  String get dashboardPersonalizeModulesRecent => '近期交易';

  @override
  String get dashboardPersonalizeModulesSpending => '支出分類';

  @override
  String get dashboardPersonalizeModulesPortfolioHealth => '投資組合健檢';

  @override
  String get dashboardPersonalizeModulesIncomeRecent => '收入與近期交易';

  @override
  String dashboardPersonalizeMoveUp(Object module) {
    return '將「$module」上移';
  }

  @override
  String dashboardPersonalizeMoveDown(Object module) {
    return '將「$module」下移';
  }

  @override
  String get dashboardPersonalizeSaved => '首頁配置已儲存';

  @override
  String get dashboardPersonalizeSaveError => '無法儲存首頁配置';

  @override
  String get dashboardPersonalizeReset => '重設';

  @override
  String get dashboardPersonalizeApply => '套用';

  @override
  String get dashboardComparisonTitle => '現金流為何變動';

  @override
  String dashboardComparisonMtd(
    Object currentStart,
    Object currentEnd,
    Object previousStart,
    Object previousEnd,
  ) {
    return '$currentStart～$currentEnd，對比 $previousStart～$previousEnd';
  }

  @override
  String dashboardComparisonFull(Object previousStart, Object previousEnd) {
    return '完整月份，對比 $previousStart～$previousEnd';
  }

  @override
  String get dashboardComparisonUnavailable => '這個月份沒有可比較的上一期間。';

  @override
  String get dashboardComparisonNoChanges => '已記錄的現金流與可比期間相同。';

  @override
  String get dashboardComparisonPreviousNet => '上期淨現金流';

  @override
  String get dashboardComparisonNetChange => '淨現金流變動';

  @override
  String get dashboardComparisonNewThisPeriod => '本期新增';

  @override
  String get dashboardComparisonIncreased => '金額增加';

  @override
  String get dashboardComparisonDecreased => '金額減少';

  @override
  String get dashboardPortfolioHealthTitle => '投資成本基礎健檢';

  @override
  String get dashboardPortfolioHealthSubtitle => '目前市值與 FIFO 剩餘成本比較';

  @override
  String get dashboardPortfolioHealthNoHoldings => '新增持股後即可查看成本基礎洞察。';

  @override
  String get dashboardPortfolioHealthMissingPrices => '需要目前價格才能提供這項比較。';

  @override
  String get dashboardPortfolioHealthMixedCurrencies => '持股包含多種幣別，暫不提供合併百分比。';

  @override
  String get dashboardPortfolioHealthMarketValue => '已有價格的市值';

  @override
  String get dashboardPortfolioHealthCost => '已有價格持股成本';

  @override
  String get dashboardPortfolioHealthUnrealizedGross => '未實現毛損益';

  @override
  String dashboardPortfolioHealthLargestHolding(Object name, Object share) {
    return '最大持股：$name · 佔已有價格市值 $share%';
  }

  @override
  String get dashboardPortfolioHealthDisclaimer =>
      '這裡比較目前價格與已記錄的 FIFO 成本，不是市場指數基準或時間加權績效。';

  @override
  String dashboardPortfolioHealthCoverage(Object priced, Object total) {
    return '價格涵蓋：$total 檔持股中有 $priced 檔';
  }

  @override
  String get dashboardPersonalizeModulesCashOutlook => '排程現金展望';

  @override
  String get dashboardPersonalizeModulesSavingsScenario => '儲蓄情境';

  @override
  String get dashboardCashOutlookTitle => '未來 30 天・排程現金';

  @override
  String get dashboardCashOutlookSubtitle => '依已確認的固定收支估算';

  @override
  String dashboardCashOutlookWindow(Object start, Object end) {
    return '$start～$end・排程估算';
  }

  @override
  String get dashboardCashOutlookInvalidDate => '無法計算估算期間。';

  @override
  String get dashboardCashOutlookNoBankAccounts => '請先新增並納入銀行帳戶，才能估算排程現金。';

  @override
  String get dashboardCashOutlookNoSchedules => '建立固定收入或支出後，即可查看即將發生的排程現金。';

  @override
  String get dashboardCashOutlookNoCoveredSchedules => '請檢查固定收支，並連結至已納入的銀行帳戶。';

  @override
  String get dashboardCashOutlookStartingBalance => '截至今日的銀行餘額';

  @override
  String get dashboardCashOutlookScheduledNet => '排程淨變動';

  @override
  String get dashboardCashOutlookClosingBalance => '30 天後估算現金';

  @override
  String get dashboardCashOutlookLowestBalance => '最低估算現金';

  @override
  String dashboardCashOutlookFlowSummary(
    Object count,
    Object income,
    Object expense,
  ) {
    return '$count 筆排程・收入 $income・支出 $expense';
  }

  @override
  String get dashboardCashOutlookShortfallTitle => '合併估算現金可能低於零';

  @override
  String dashboardCashOutlookShortfallBody(Object date, Object amount) {
    return '約在 $date，估算可能低於零 $amount。採取行動前請先檢查日期與金額。';
  }

  @override
  String get dashboardCashOutlookUpcoming => '即將發生的排程';

  @override
  String dashboardCashOutlookShowing(Object shown, Object total) {
    return '顯示 $shown／$total 筆';
  }

  @override
  String get dashboardCashOutlookNoUpcoming => '這個 30 天期間內沒有排程項目。';

  @override
  String dashboardCashOutlookCoverage(
    Object included,
    Object total,
    Object uncovered,
  ) {
    return '已涵蓋 $included／$total 筆固定收支；請檢查其餘 $uncovered 筆。';
  }

  @override
  String get dashboardCashOutlookDisclaimer =>
      '估算合併所有已納入銀行帳戶，採用截至今日的餘額與已確認連結固定收支。它不會顯示單一帳戶可能透支，也不會改變實際餘額；到期交易會在服務下次處理時建立。TWD 估算一致使用目前匯率。';

  @override
  String dashboardCashOutlookAttentionShortfall(Object amount, Object date) {
    return '約在 $date，排程現金可能短缺 $amount';
  }

  @override
  String get dashboardScenarioTitle => '儲蓄情境試算';

  @override
  String get dashboardScenarioSubtitle => '試算一項每月調整的累積影響';

  @override
  String get dashboardScenarioMonthlyAdjustment => '每月儲蓄調整（TWD）';

  @override
  String get dashboardScenarioDecrease => '每月調整減少 500';

  @override
  String get dashboardScenarioIncrease => '每月調整增加 500';

  @override
  String get dashboardScenarioHorizon => '試算期間';

  @override
  String dashboardScenarioMonths(Object count) {
    return '$count 個月';
  }

  @override
  String get dashboardScenarioDifference => '累積差額';

  @override
  String dashboardScenarioSummary(
    Object monthly,
    Object months,
    Object difference,
  ) {
    return '每月調整 $monthly，持續 $months 個月，累積差額為 $difference。';
  }

  @override
  String get dashboardScenarioDisclaimer =>
      '簡易情境：每月調整 × 月數。不包含利息、市場報酬、通膨與稅務，也不保證未來結果。';

  @override
  String get navMcp => 'MCP 連線';

  @override
  String get navMcpConnections => '已連接 AI 工具';

  @override
  String get settingsMcpTitle => 'MCP 連線設定';

  @override
  String get settingsMcpDescription =>
      '透過 OAuth 連接支援 MCP 的 AI 工具，或為需要手動憑證的 client 建立個人化存取權杖。';

  @override
  String get settingsMcpOauthTitle => '使用 OAuth 連線';

  @override
  String get settingsMcpOauthDescription =>
      '在支援 MCP OAuth 的 AI 工具中輸入下方連線位址，AssetPilot 會開啟安全的登入與授權頁，不需手動建立權杖。';

  @override
  String get settingsMcpCreateNew => '建立新憑證';

  @override
  String get settingsMcpNameLabel => '名稱';

  @override
  String get settingsMcpNamePlaceholder => '例如：我的 ChatGPT';

  @override
  String get settingsMcpExpiresAtLabel => '到期時間（選填）';

  @override
  String get settingsMcpCreateButton => '建立憑證';

  @override
  String get settingsMcpCreating => '建立中…';

  @override
  String get settingsMcpCreateFailed => '建立憑證失敗';

  @override
  String get settingsMcpNameRequired => '請輸入名稱';

  @override
  String get settingsMcpNameTooLong => '名稱不可超過 100 字元';

  @override
  String get settingsMcpListTitle => '我的 MCP 憑證';

  @override
  String get settingsMcpRefresh => '重新整理';

  @override
  String get settingsMcpNoCredentials => '尚未建立任何憑證';

  @override
  String get settingsMcpLoadFailed => '載入憑證清單失敗';

  @override
  String get settingsMcpColName => '名稱';

  @override
  String get settingsMcpColCreatedAt => '建立時間';

  @override
  String get settingsMcpColLastUsedAt => '最後使用時間';

  @override
  String get settingsMcpColStatus => '狀態';

  @override
  String get settingsMcpColActions => '操作';

  @override
  String get settingsMcpNeverUsed => '尚未使用';

  @override
  String get settingsMcpStatusActive => '啟用中';

  @override
  String get settingsMcpStatusExpired => '已過期';

  @override
  String get settingsMcpStatusRevoked => '已撤銷';

  @override
  String get settingsMcpRevokeButton => '撤銷';

  @override
  String get settingsMcpRevokeConfirm => '確定要撤銷這組憑證嗎？撤銷後所有使用此憑證的查詢將立即被拒絕。';

  @override
  String get settingsMcpRevokeFailed => '撤銷憑證失敗';

  @override
  String get settingsMcpTokenModalTitle => 'MCP 存取權杖';

  @override
  String get settingsMcpTokenWarning => '此權杖僅顯示這一次，請立即複製並妥善保存；關閉後將無法再次查看明文。';

  @override
  String get settingsMcpTokenLabel => '存取權杖';

  @override
  String get settingsMcpConnectionUrlLabel => 'MCP 連線位址';

  @override
  String get settingsMcpCopyButton => '複製';

  @override
  String get settingsMcpCopied => '已複製！';

  @override
  String get settingsMcpCloseConfirm => '我已複製，關閉視窗';

  @override
  String get settingsMcpConnectionsTitle => '已連接 AI 工具';

  @override
  String get settingsMcpConnectionsDescription =>
      '管理透過 MCP OAuth 連接的 AI 工具，是否允許代替你新增交易紀錄。';

  @override
  String get settingsMcpConnectionsListTitle => '已連接 AI 工具';

  @override
  String get settingsMcpConnectionsRefresh => '重新整理';

  @override
  String get settingsMcpConnectionsColClientName => 'AI 工具';

  @override
  String get settingsMcpConnectionsColFirstConnectedAt => '首次連接時間';

  @override
  String get settingsMcpConnectionsColLastUsedAt => '最後使用時間';

  @override
  String get settingsMcpConnectionsColAllowCreate => '允許新增資料';

  @override
  String get settingsMcpConnectionsAllowCreateLabel => '允許新增資料';

  @override
  String get settingsMcpConnectionsNoConnections => '尚未連接任何 AI 工具';

  @override
  String get settingsMcpConnectionsLoadFailed => '載入已連接工具清單失敗';

  @override
  String get settingsMcpConnectionsUpdateFailed => '更新新增資料權限失敗';

  @override
  String get settingsMcpConnectionsColAllowUpdateNote => '允許更新備註';

  @override
  String get settingsMcpConnectionsAllowUpdateNoteLabel => '允許更新備註';

  @override
  String get settingsMcpConnectionsAllowUpdateNoteUpdateFailed => '更新備註權限更新失敗';

  @override
  String get settingsMcpColAllowCreate => '允許新增資料';

  @override
  String get settingsMcpAllowCreateLabel => '允許新增資料';

  @override
  String get settingsMcpAllowCreateUpdateFailed => '更新新增資料權限失敗';

  @override
  String get settingsMcpColAllowUpdateNote => '允許更新備註';

  @override
  String get settingsMcpAllowUpdateNoteLabel => '允許更新備註';

  @override
  String get settingsMcpAllowUpdateNoteUpdateFailed => '更新備註權限更新失敗';

  @override
  String get adminSystemSettingsTitle => '系統設定';

  @override
  String get adminReadOnlyNotice => '你目前只能檢視管理設定。變更設定須使用超級管理員帳號。';

  @override
  String get adminUsersTitle => '使用者管理';

  @override
  String get adminLoginAuditTitle => '登入稽核';

  @override
  String get adminPublicRegistration => '開放註冊';

  @override
  String get adminAllowedRegistrationEmails => '允許註冊的 Email（每行一個）';

  @override
  String get adminAdminIpAllowlist => '管理員 IP 白名單（每行一個）';

  @override
  String get adminRouteAuditMode => '稽核模式';

  @override
  String get adminRouteAuditSecurity => '安全';

  @override
  String get adminRouteAuditExtended => '完整';

  @override
  String get adminRouteAuditMinimal => '精簡';

  @override
  String get adminTransactionPhotoStorage => '交易照片儲存';

  @override
  String get adminPhotoStorageDefault => '預設';

  @override
  String get adminPhotoStorageLocal => '本機';

  @override
  String get adminPhotoStorageS3 => 'S3';

  @override
  String get adminTransactionPhotoMaxMb => '交易照片上限（MB）';

  @override
  String get adminStockAutoUpdateEnabled => '股價自動更新';

  @override
  String get adminStockAutoUpdateIntervalMin => '更新間隔（分鐘）';

  @override
  String get adminSaved => '已儲存';

  @override
  String get adminOperationsTitle => '維運動作';

  @override
  String get adminRunStockUpdate => '立即更新股價';

  @override
  String get adminCompressPhotos => '壓縮照片';

  @override
  String get adminEncryptPhotos => '加密照片';

  @override
  String get adminServerTime => '伺服器時間';

  @override
  String get adminNtpSync => 'NTP 同步';

  @override
  String adminStockUpdateResult(Object updated) {
    return '更新完成：$updated 筆';
  }

  @override
  String adminPhotoCompressResult(Object recompressed) {
    return '壓縮完成：$recompressed 張';
  }

  @override
  String adminPhotoEncryptResult(Object encrypted) {
    return '加密完成：$encrypted 張';
  }

  @override
  String adminNtpSynced(Object offset) {
    return '已同步，偏移 $offset ms';
  }

  @override
  String get adminAddUser => '新增使用者';

  @override
  String get adminUserCreated => '已建立使用者';

  @override
  String get adminResetPassword => '重設密碼';

  @override
  String get adminPasswordReset => '密碼已重設';

  @override
  String get adminRoleChanged => '已更新權限';

  @override
  String get adminDeleteUser => '刪除使用者';

  @override
  String adminDeleteUserConfirm(Object email) {
    return '確定要刪除「$email」嗎？';
  }

  @override
  String get adminUserDeleted => '已刪除使用者';

  @override
  String get adminNoUsers => '尚無使用者';

  @override
  String get adminRemoveAdmin => '取消管理員';

  @override
  String get adminMakeAdmin => '設為管理員';

  @override
  String get adminRoleChangeTitle => '調整使用者角色';

  @override
  String adminRoleChangeQuestion(Object email, Object role) {
    return '確定將「$email」設為$role？';
  }

  @override
  String get adminRoleChangeUser => '一般使用者';

  @override
  String get adminRoleChangeReadonly => '一般管理員';

  @override
  String get adminRoleChangeSuper => '超級管理員';

  @override
  String get adminRoleChangeLastAdmin => '無法撤銷：這是系統最後一位管理員。';

  @override
  String get adminRoleChangeLastSuperAdmin =>
      '無法降級：這是系統最後一位超級管理員，降級後將無人能執行變更操作。';

  @override
  String get adminPasswordTooShort => '密碼至少 8 個字元';

  @override
  String get adminNoLoginAudit => '尚無登入紀錄';

  @override
  String get adminLoginSuccess => '成功';

  @override
  String get adminLoginFailed => '失敗';

  @override
  String get adminScreenSubtitle => '系統設定與使用者管理';

  @override
  String get shellCloseMenu => '關閉選單';

  @override
  String get shellMainNav => '主導覽列';

  @override
  String get shellCollapseSidebar => '收合側邊欄';

  @override
  String get shellExpandSidebar => '展開側邊欄';

  @override
  String get featuresOfflineOfflineQueued => '已離線儲存，恢復連線後會自動同步';

  @override
  String get featuresOfflineOfflineNotice => '目前離線中，新增的交易會先存在本機';

  @override
  String featuresOfflinePendingSync(Object count) {
    return '待同步 $count 筆交易';
  }

  @override
  String featuresOfflineSyncFailedToast(Object count) {
    return '有 $count 筆交易同步失敗，請選擇重試或捨棄';
  }

  @override
  String featuresOfflineItemFailed(Object message) {
    return '同步失敗：$message';
  }

  @override
  String get featuresOfflineRetry => '重試';

  @override
  String get featuresOfflineDiscard => '捨棄';

  @override
  String get featuresOfflinePageTitle => '目前離線';

  @override
  String get featuresOfflinePageBody =>
      '請在網路恢復後再開啟其他頁面。如果交易畫面已開啟，可先儲存支援離線的交易，瀏覽器會在恢復連線後同步。';

  @override
  String get featuresOfflinePageAction => '連線後返回交易記錄';

  @override
  String get featuresPwaInstallTitle => '安裝 AssetPilot';

  @override
  String get featuresPwaInstallHint => '安裝到主畫面，像 App 一樣開啟並支援離線記帳';

  @override
  String get featuresPwaInstallAction => '安裝';

  @override
  String get featuresOfflineListUnavailable =>
      '目前離線，無法載入交易清單；離線新增的交易會在恢復連線後自動同步。';

  @override
  String get featuresOfflineSaveFailed =>
      '無法在此瀏覽器儲存離線資料（可能為隱私模式或儲存空間已滿），請檢查網路後重試。';

  @override
  String featuresOfflineQueuedPhotosSkipped(Object count) {
    return '已離線儲存；已選 $count 張照片不會上傳，恢復連線後可再補上';
  }

  @override
  String get navCalendar => '行事曆';

  @override
  String get featuresCalendarTitle => '行事曆';

  @override
  String get featuresCalendarSubtitle => '查看交易、股利日期與固定收支排程';

  @override
  String get featuresCalendarMonth => '月';

  @override
  String get featuresCalendarWeek => '週';

  @override
  String get featuresCalendarToday => '今天';

  @override
  String get featuresCalendarViewMode => '行事曆檢視模式';

  @override
  String get featuresCalendarPrevious => '上一個期間';

  @override
  String get featuresCalendarNext => '下一個期間';

  @override
  String get featuresCalendarLoadFailed => '行事曆資料載入失敗，請稍後重試。';

  @override
  String featuresCalendarEventCount(Object count) {
    return '共 $count 個項目';
  }

  @override
  String get featuresCalendarNoEvents => '當天沒有項目';

  @override
  String get featuresCalendarAddTransaction => '新增當日交易';

  @override
  String featuresCalendarTransactionCount(Object count) {
    return '$count 筆交易';
  }

  @override
  String featuresCalendarDividendCount(Object count) {
    return '$count 筆股利';
  }

  @override
  String featuresCalendarRecurringCount(Object count) {
    return '$count 筆排程';
  }

  @override
  String featuresCalendarIncomeAmount(Object amount) {
    return '收入 $amount';
  }

  @override
  String featuresCalendarExpenseAmount(Object amount) {
    return '支出 $amount';
  }

  @override
  String get featuresCalendarTransaction => '交易';

  @override
  String get featuresCalendarDividend => '股利';

  @override
  String get featuresCalendarReadOnlySchedule => '固定收支（唯讀）';

  @override
  String get featuresCalendarRecurringIncome => '預計收入';

  @override
  String get featuresCalendarRecurringExpense => '預計支出';

  @override
  String get featuresCalendarShares => '股';

  @override
  String get featuresCalendarEventTypesIncome => '收入';

  @override
  String get featuresCalendarEventTypesExpense => '支出';

  @override
  String get featuresCalendarEventTypesTransfer => '轉帳';

  @override
  String get navApiIntegration => 'API 整合';

  @override
  String get commonRefresh => '重新整理';

  @override
  String get commonCopy => '複製';

  @override
  String get commonCopied => '已複製！';

  @override
  String get settingsApiIntegrationTitle => 'API 整合設定';

  @override
  String get settingsApiIntegrationDescription =>
      '建立 API Token 供第三方服務呼叫 REST API，並透過 Webhook 訂閱交易異動事件。';

  @override
  String get settingsApiIntegrationTokenTitle => 'API Token';

  @override
  String get settingsApiIntegrationTokenDescription =>
      '權杖可設定權限範圍，明文僅顯示一次，請在建立後立即妥善保存。每個帳號最多 20 組啟用中的權杖。';

  @override
  String get settingsApiIntegrationTokenCreateTitle => '建立新 Token';

  @override
  String get settingsApiIntegrationTokenNameLabel => '名稱';

  @override
  String get settingsApiIntegrationTokenNamePlaceholder => '例如：個人自動化腳本';

  @override
  String get settingsApiIntegrationTokenExpiresAtLabel => '到期時間（未填預設 90 天）';

  @override
  String get settingsApiIntegrationTokenScopesLabel => '權限範圍';

  @override
  String get settingsApiIntegrationTokenCreateButton => '建立 Token';

  @override
  String get settingsApiIntegrationTokenCreating => '建立中…';

  @override
  String get settingsApiIntegrationTokenListTitle => '我的 API Token';

  @override
  String get settingsApiIntegrationTokenNoItems => '尚未建立任何 API Token';

  @override
  String get settingsApiIntegrationTokenStatusActive => '啟用中';

  @override
  String get settingsApiIntegrationTokenStatusExpired => '已過期';

  @override
  String get settingsApiIntegrationTokenStatusRevoked => '已撤銷';

  @override
  String get settingsApiIntegrationTokenRevokeButton => '撤銷';

  @override
  String get settingsApiIntegrationTokenRevokeConfirm =>
      '確定要撤銷這個 API Token 嗎？撤銷後使用此權杖的呼叫將立即被拒絕。';

  @override
  String get settingsApiIntegrationTokenRevoked => 'API Token 已撤銷';

  @override
  String get settingsApiIntegrationTokenModalTitle => 'API Token 已建立';

  @override
  String get settingsApiIntegrationTokenModalWarning =>
      '此權杖僅顯示這一次，請立即複製並妥善保存；關閉後將無法再次查看明文。';

  @override
  String get settingsApiIntegrationTokenNameRequired => '請輸入名稱';

  @override
  String get settingsApiIntegrationTokenScopeRequired => '請至少勾選一個權限範圍';

  @override
  String get settingsApiIntegrationColName => '名稱';

  @override
  String get settingsApiIntegrationColPrefix => '權杖前綴';

  @override
  String get settingsApiIntegrationColScopes => '權限範圍';

  @override
  String get settingsApiIntegrationColStatus => '狀態';

  @override
  String get settingsApiIntegrationColCreatedAt => '建立時間';

  @override
  String get settingsApiIntegrationColLastUsedAt => '最後使用時間';

  @override
  String get settingsApiIntegrationColExpiresAt => '到期時間';

  @override
  String get settingsApiIntegrationColActions => '操作';

  @override
  String get settingsApiIntegrationNeverUsed => '尚未使用';

  @override
  String get settingsApiIntegrationNeverExpires => '永不過期';

  @override
  String get settingsApiIntegrationScopeTransactionsRead => '讀取交易';

  @override
  String get settingsApiIntegrationScopeTransactionsWrite => '新增交易';

  @override
  String get settingsApiIntegrationScopeAccountsRead => '讀取帳戶';

  @override
  String get settingsApiIntegrationScopeAccountsWrite => '新增帳戶';

  @override
  String get settingsApiIntegrationScopeCategoriesRead => '讀取分類';

  @override
  String get settingsApiIntegrationScopeCategoriesWrite => '管理分類';

  @override
  String get settingsApiIntegrationScopeWebhooksManage => '管理 Webhook';

  @override
  String get settingsApiIntegrationWebhookTitle => 'Webhook 訂閱';

  @override
  String get settingsApiIntegrationWebhookDescription =>
      '訂閱交易異動事件；目標網址必須為公開 HTTPS，且不得指向本機或內部網路。';

  @override
  String get settingsApiIntegrationWebhookCreateTitle => '建立新訂閱';

  @override
  String get settingsApiIntegrationWebhookUrlLabel => '目標網址';

  @override
  String get settingsApiIntegrationWebhookUrlPlaceholder =>
      '例如：https://example.com/hooks/assetpilot';

  @override
  String get settingsApiIntegrationWebhookEventsLabel => '事件類型';

  @override
  String get settingsApiIntegrationWebhookActiveLabel => '啟用此訂閱';

  @override
  String get settingsApiIntegrationWebhookCreateButton => '建立訂閱';

  @override
  String get settingsApiIntegrationWebhookSaveButton => '儲存變更';

  @override
  String get settingsApiIntegrationWebhookCancelEdit => '取消編輯';

  @override
  String get settingsApiIntegrationWebhookListTitle => '我的 Webhook 訂閱';

  @override
  String get settingsApiIntegrationWebhookNoItems => '尚未建立任何 Webhook 訂閱';

  @override
  String get settingsApiIntegrationColUrl => '目標網址';

  @override
  String get settingsApiIntegrationColEvents => '事件類型';

  @override
  String get settingsApiIntegrationColEnabled => '狀態';

  @override
  String get settingsApiIntegrationColLastSuccess => '上次成功';

  @override
  String get settingsApiIntegrationColLastFailure => '上次失敗';

  @override
  String get settingsApiIntegrationWebhookEnabled => '啟用中';

  @override
  String get settingsApiIntegrationWebhookDisabled => '已停用';

  @override
  String get settingsApiIntegrationWebhookEditButton => '編輯';

  @override
  String get settingsApiIntegrationWebhookDeleteButton => '刪除';

  @override
  String get settingsApiIntegrationWebhookDeleteConfirm =>
      '確定要刪除這個 Webhook 訂閱嗎？相關投遞紀錄也會一併刪除，且無法復原。';

  @override
  String get settingsApiIntegrationWebhookSecretModalTitle => 'Webhook 簽章密鑰';

  @override
  String get settingsApiIntegrationWebhookSecretModalWarning =>
      '此簽章密鑰僅顯示這一次，請立即複製並妥善保存；關閉後將無法再次取回。';

  @override
  String get settingsApiIntegrationWebhookSignatureHeaderLabel => '簽章標頭格式';

  @override
  String get settingsApiIntegrationWebhookSignatureHint =>
      '簽章內容為時間戳、半角句點與原始請求內容的 HMAC-SHA256；請比對時間戳（容忍 5 分鐘）以抵抗重放攻擊。';

  @override
  String get settingsApiIntegrationDeliveryTitle => '投遞紀錄';

  @override
  String get settingsApiIntegrationDeliveryDescription =>
      '查看最近的 Webhook 投遞結果與失敗原因。';

  @override
  String get settingsApiIntegrationDeliveryFilterLabel => '篩選訂閱';

  @override
  String get settingsApiIntegrationDeliveryAllSubscriptions => '全部訂閱';

  @override
  String get settingsApiIntegrationDeliveryNoItems => '尚無投遞紀錄';

  @override
  String get settingsApiIntegrationDeliveryStatusPending => '待投遞';

  @override
  String get settingsApiIntegrationDeliveryStatusSuccess => '成功';

  @override
  String get settingsApiIntegrationDeliveryStatusFailed => '失敗';

  @override
  String get settingsApiIntegrationColEventType => '事件類型';

  @override
  String get settingsApiIntegrationColAttempts => '嘗試次數';

  @override
  String get settingsApiIntegrationColStatusCode => '狀態碼';

  @override
  String get settingsApiIntegrationColDeliveredAt => '投遞時間';

  @override
  String get settingsApiIntegrationColError => '錯誤訊息';

  @override
  String get settingsApiIntegrationEventCreated => '交易新增';

  @override
  String get settingsApiIntegrationEventUpdated => '交易修改';

  @override
  String get settingsApiIntegrationEventDeleted => '交易刪除';

  @override
  String get settingsApiIntegrationLoadTokensFailed => '載入 API Token 失敗';

  @override
  String get settingsApiIntegrationLoadWebhooksFailed => '載入 Webhook 訂閱失敗';

  @override
  String get settingsApiIntegrationLoadDeliveriesFailed => '載入投遞紀錄失敗';

  @override
  String get settingsApiIntegrationCreateTokenFailed => '建立 API Token 失敗';

  @override
  String get settingsApiIntegrationRevokeTokenFailed => '撤銷 API Token 失敗';

  @override
  String get settingsApiIntegrationCreateWebhookFailed => '建立 Webhook 訂閱失敗';

  @override
  String get settingsApiIntegrationUpdateWebhookFailed => '更新 Webhook 訂閱失敗';

  @override
  String get settingsApiIntegrationDeleteWebhookFailed => '刪除 Webhook 訂閱失敗';

  @override
  String get settingsApiIntegrationUrlRequired => '請輸入目標網址';

  @override
  String get settingsApiIntegrationEventRequired => '請至少勾選一個事件類型';

  @override
  String get settingsApiIntegrationCloseConfirm => '我已複製，關閉視窗';

  @override
  String get settingsApiIntegrationCopyFailed =>
      '複製失敗（此環境可能不允許自動複製），請手動選取上方內容複製';

  @override
  String get navLedgers => '共享帳本';

  @override
  String get ledgerTitle => '帳本共享管理';

  @override
  String get ledgerDescription => '建立空白共享帳本、邀請成員並管理存取權限。';

  @override
  String get ledgerActiveLedger => '目前帳本';

  @override
  String get ledgerPersonal => '個人帳本';

  @override
  String get ledgerManage => '管理帳本';

  @override
  String get ledgerLoadError => '無法載入帳本。';

  @override
  String get ledgerCreate => '建立空白共享帳本';

  @override
  String get ledgerCreateName => '帳本名稱';

  @override
  String get ledgerCreateButton => '建立帳本';

  @override
  String get ledgerCreated => '共享帳本已建立。';

  @override
  String get ledgerCreateError => '無法建立帳本。';

  @override
  String get ledgerInvited => '邀請信已寄出。';

  @override
  String get ledgerInviteAccepted => '已接受帳本邀請。';

  @override
  String get ledgerError => '無法完成此操作。';

  @override
  String get ledgerRemoveConfirm => '確定要將此成員移出帳本嗎？';

  @override
  String get ledgerTransferConfirm => '確定將帳本擁有權移交給此成員？你將改為編輯者。';

  @override
  String get ledgerOwnerTransferred => '帳本擁有權已移交。';

  @override
  String get ledgerLeaveConfirm => '確定離開此帳本？離開後將立即失去存取權。';

  @override
  String get ledgerLeft => '你已離開帳本。';

  @override
  String get ledgerInviteInstructions => '你收到共享帳本邀請。請使用收到邀請的電子郵件帳號登入。';

  @override
  String get ledgerAcceptInvite => '接受邀請';

  @override
  String get ledgerEmptySharedNotice => '共享帳本不會自動複製個人資料。選取此帳本時新增的投資資料會對其成員可見。';

  @override
  String get ledgerMembers => '成員';

  @override
  String get ledgerLeave => '離開帳本';

  @override
  String get ledgerInviteEmail => '成員電子郵件';

  @override
  String get ledgerRole => '存取權限';

  @override
  String get ledgerOwner => '擁有者';

  @override
  String get ledgerEditor => '編輯者';

  @override
  String get ledgerViewer => '檢視者（唯讀）';

  @override
  String get ledgerSendInvite => '寄送邀請';

  @override
  String get ledgerPersonalOnly => '這是你的私人帳本。建立共享帳本後即可邀請成員。';

  @override
  String get ledgerNoMembers => '找不到成員。';

  @override
  String get ledgerChangeRole => '變更角色';

  @override
  String get ledgerTransferOwner => '移交擁有權';

  @override
  String get ledgerRemove => '移除';

  @override
  String get ledgerPendingInvitations => '待處理邀請';

  @override
  String get ledgerNoInvitations => '目前沒有待處理邀請。';

  @override
  String get ledgerInvitationExpires => '到期日';

  @override
  String get ledgerRevoke => '撤銷邀請';

  @override
  String get ledgerAudit => '近期活動';

  @override
  String get ledgerNoAudit => '尚無活動紀錄。';

  @override
  String get ledgerLastOwnerNotice => '擁有者離開帳本或刪除帳號前，必須先移交擁有權。';

  @override
  String get ledgerSwitchTitle => '切換帳本';

  @override
  String get ledgerSwitchHint => '切換後的新增與查詢都會套用到這個帳本。';

  @override
  String get ledgerCurrent => '目前帳本';

  @override
  String get ledgerRoleLabel => '我的角色';

  @override
  String get ledgerReadOnlyNotice => '此帳本為唯讀，你只能檢視資料。';

  @override
  String get ledgerSwitchFailed => '無法切換帳本，請稍後再試。';

  @override
  String get ledgerNoLedger => '找不到可存取的帳本。';

  @override
  String get navReconciliation => '銀行對帳匯入';

  @override
  String get featuresReconciliationTitle => '銀行／券商對帳匯入';

  @override
  String get featuresReconciliationSubtitle =>
      '匯入 OFX 或 CSV 對帳檔，與帳本交易比對並列出三類差異：帳本有對帳單無、對帳單有帳本無、金額不符。';

  @override
  String get featuresReconciliationImportSection => '匯入對帳檔';

  @override
  String get featuresReconciliationImportHint =>
      '支援 OFX 1.x／2.x 與銀行、券商 CSV；匯入為整批原子化，任何一列解析失敗即整批取消。';

  @override
  String get featuresReconciliationImportFile => '對帳檔';

  @override
  String get featuresReconciliationImportFileFormats =>
      '可接受 .ofx、.qfx、.csv、.txt';

  @override
  String get featuresReconciliationImportAccount => '限定帳戶';

  @override
  String get featuresReconciliationImportAllAccounts => '全部帳戶';

  @override
  String get featuresReconciliationImportSubmit => '開始匯入並比對';

  @override
  String get featuresReconciliationImportRunning => '匯入中…';

  @override
  String get featuresReconciliationImportAtomicNote =>
      '整批原子化：失敗會全部回滾，不會留下半套資料。';

  @override
  String get featuresReconciliationProfileSection => 'CSV 欄位對應';

  @override
  String get featuresReconciliationProfileSaved => '已儲存的對應設定';

  @override
  String get featuresReconciliationProfileUseDraft => '使用下方設定（不儲存）';

  @override
  String get featuresReconciliationProfileTemplate => '常用樣板';

  @override
  String get featuresReconciliationProfileChooseTemplate => '選擇樣板…';

  @override
  String get featuresReconciliationProfileAmountSign => '金額正負號語意';

  @override
  String get featuresReconciliationProfileAmountSignSigned => '負值為支出（銀行對帳單）';

  @override
  String get featuresReconciliationProfileAmountSignCreditCard =>
      '正值為消費（信用卡帳單）';

  @override
  String get featuresReconciliationProfileDateFormat => '日期格式';

  @override
  String get featuresReconciliationProfileDateFormatAuto => '自動判定';

  @override
  String get featuresReconciliationProfileDelimiter => '分隔符號';

  @override
  String get featuresReconciliationProfileDelimiterComma => '逗號（,）';

  @override
  String get featuresReconciliationProfileDelimiterSemicolon => '分號（;）';

  @override
  String get featuresReconciliationProfileDelimiterTab => 'Tab';

  @override
  String get featuresReconciliationProfileSkipRows => '略過前導列數';

  @override
  String get featuresReconciliationProfileHasHeader => '第一列為標題列';

  @override
  String get featuresReconciliationProfileDateColumn => '日期欄位名稱';

  @override
  String get featuresReconciliationProfileAmountColumn => '金額欄位名稱';

  @override
  String get featuresReconciliationProfileDescriptionColumn => '摘要欄位名稱';

  @override
  String get featuresReconciliationProfileDebitColumn => '借方金額欄位名稱';

  @override
  String get featuresReconciliationProfileCreditColumn => '貸方金額欄位名稱';

  @override
  String get featuresReconciliationProfileFitidColumn => '交易識別碼欄位名稱（選填）';

  @override
  String get featuresReconciliationProfileColumnHint =>
      '金額可填單一「金額」欄，或改用「借方／貸方」兩個欄位（二選一）。欄位名稱需與 CSV 標題完全一致。';

  @override
  String get featuresReconciliationProfileName => '設定名稱';

  @override
  String get featuresReconciliationProfileNamePlaceholder => '例如：某銀行信用卡帳單';

  @override
  String get featuresReconciliationProfileSave => '儲存此對應';

  @override
  String get featuresReconciliationProfileDelete => '刪除此對應';

  @override
  String get featuresReconciliationResultTitle => '對帳結果摘要';

  @override
  String get featuresReconciliationResultFilename => '檔案';

  @override
  String get featuresReconciliationResultPeriod => '對帳期間';

  @override
  String get featuresReconciliationResultMatched => '配對情形';

  @override
  String featuresReconciliationResultMatchedValue(
    Object ledger,
    Object matched,
    Object statement,
  ) {
    return '成功配對 $matched 筆（對帳單 $statement 筆、帳本 $ledger 筆）';
  }

  @override
  String featuresReconciliationResultSkipped(Object detail) {
    return '略過的交易型別：$detail';
  }

  @override
  String get featuresReconciliationDiffTitle => '差異明細';

  @override
  String get featuresReconciliationDiffEmpty => '沒有差異：帳本與對帳單完全一致。';

  @override
  String featuresReconciliationDiffCount(Object count) {
    return '$count 筆';
  }

  @override
  String get featuresReconciliationDiffNone => '此類別沒有差異。';

  @override
  String get featuresReconciliationDiffColumnsDate => '日期';

  @override
  String get featuresReconciliationDiffColumnsLedger => '帳本金額';

  @override
  String get featuresReconciliationDiffColumnsStatement => '對帳單金額';

  @override
  String get featuresReconciliationDiffColumnsDifference => '差額';

  @override
  String get featuresReconciliationDiffColumnsReference => '來源';

  @override
  String featuresReconciliationDiffStatementLine(Object line) {
    return '對帳單第 $line 列';
  }

  @override
  String get featuresReconciliationDiffLedgerRecord => '帳本紀錄';

  @override
  String get featuresReconciliationDiffLedgerOnly => '帳本有、對帳單無';

  @override
  String get featuresReconciliationDiffStatementOnly => '對帳單有、帳本無';

  @override
  String get featuresReconciliationDiffAmountMismatch => '金額不符';

  @override
  String get featuresReconciliationSourceBank => '銀行';

  @override
  String get featuresReconciliationSourceCreditCard => '信用卡';

  @override
  String get featuresReconciliationSourceInvestment => '券商';

  @override
  String get featuresReconciliationHistoryTitle => '對帳歷史';

  @override
  String get featuresReconciliationHistoryEmpty => '尚無對帳紀錄。';

  @override
  String get featuresReconciliationHistoryColumnsTime => '時間';

  @override
  String get featuresReconciliationHistoryColumnsSource => '來源';

  @override
  String get featuresReconciliationHistoryColumnsPeriod => '期間';

  @override
  String get featuresReconciliationHistoryColumnsCounts => '差異筆數';

  @override
  String get featuresReconciliationHistoryColumnsActions => '操作';

  @override
  String featuresReconciliationHistoryCountsValue(
    Object ledgerOnly,
    Object mismatch,
    Object statementOnly,
  ) {
    return '金額不符 $mismatch、對帳單獨有 $statementOnly、帳本獨有 $ledgerOnly';
  }

  @override
  String get featuresReconciliationHistoryView => '查看差異';

  @override
  String get featuresReconciliationHistoryViewing => '檢視中';

  @override
  String featuresReconciliationMessagesImportDone(Object filename) {
    return '已匯入並完成比對：$filename';
  }

  @override
  String get featuresReconciliationMessagesImportFailed => '匯入失敗，未寫入任何資料。';

  @override
  String featuresReconciliationMessagesRowError(Object line, Object reason) {
    return '第 $line 列：$reason';
  }

  @override
  String get featuresReconciliationMessagesChooseFile => '請先選擇對帳檔。';

  @override
  String get featuresReconciliationMessagesMissingDateColumn => '請設定日期欄位名稱。';

  @override
  String get featuresReconciliationMessagesMissingAmountColumn =>
      '請設定金額欄位，或借方／貸方欄位。';

  @override
  String get featuresReconciliationMessagesConflictingAmountColumn =>
      '金額欄與借方／貸方欄只能二選一。';

  @override
  String get featuresReconciliationMessagesProfileNameRequired => '請輸入對應設定的名稱。';

  @override
  String featuresReconciliationMessagesProfileSaved(Object name) {
    return '已儲存對應設定：$name';
  }

  @override
  String get featuresReconciliationMessagesProfileSaveFailed => '儲存對應設定失敗。';

  @override
  String get featuresReconciliationMessagesProfileDeleted => '已刪除對應設定。';

  @override
  String get featuresReconciliationMessagesProfileDeleteFailed => '刪除對應設定失敗。';

  @override
  String get featuresReconciliationMessagesSessionLoadFailed => '讀取對帳結果失敗。';

  @override
  String get featuresReconciliationTemplatesSignedAmount => '單一金額欄（負值為支出）';

  @override
  String get featuresReconciliationTemplatesDebitCredit => '借方／貸方兩欄';

  @override
  String get featuresReconciliationTemplatesCreditCard => '信用卡帳單（正值為消費）';

  @override
  String get featuresReportsBaseCurrencyLabel => '基準幣別';

  @override
  String featuresReportsRateSource(Object source, Object time) {
    return '匯率來源：$source（$time）';
  }

  @override
  String get featuresReportsRateSourceIdentity => '基準幣別為 TWD，無須換算';

  @override
  String get featuresReportsRateSourceManual => '手動輸入匯率';

  @override
  String get featuresReportsRateSourceApi => '全球即時匯率 API（沿用既有快取）';

  @override
  String get featuresReportsRateSourceDefault => '系統預設匯率（尚未設定該幣別）';

  @override
  String get featuresReportsExportCsv => '匯出 CSV';

  @override
  String get featuresReportsExporting => '匯出中...';

  @override
  String get featuresReportsRateTimestampUnavailable => '未提供時間戳（系統預設匯率）';

  @override
  String get featuresReportsHeatmapRangeLabel => '顯示範圍';

  @override
  String get featuresReportsHeatmapRollingYear => '最近一年';

  @override
  String featuresReportsHeatmapYearOption(Object year) {
    return '$year 年';
  }

  @override
  String get featuresReportsHeatmapExpenseTitle => '消費熱力圖';

  @override
  String get featuresReportsHeatmapIncomeTitle => '收入熱力圖';

  @override
  String featuresReportsHeatmapSummary(Object days, Object total) {
    return '$days 天有紀錄，合計 $total';
  }

  @override
  String featuresReportsHeatmapMaxDay(Object amount, Object date) {
    return '單日最高 $amount（$date）';
  }

  @override
  String get featuresReportsHeatmapLess => '少';

  @override
  String get featuresReportsHeatmapMore => '多';

  @override
  String get featuresReportsHeatmapNoRecord => '沒有紀錄';

  @override
  String featuresReportsHeatmapCellLabel(Object date, Object amount) {
    return '$date：$amount';
  }

  @override
  String featuresReportsHeatmapCellActionLabel(
    Object date,
    Object amount,
    Object action,
  ) {
    return '$date：$amount，$action';
  }

  @override
  String featuresReportsHeatmapChartLabel(
    Object title,
    Object from,
    Object to,
  ) {
    return '$title，$from 至 $to';
  }

  @override
  String get featuresReportsHeatmapHint =>
      '顏色越濃代表當天金額越高。點有顏色的格子可查看當天交易（觸控螢幕先點一下看金額，再點一下開啟），也可以用方向鍵選日期、按 Enter 開啟。';

  @override
  String get featuresReportsHeatmapLoadFailed => '熱力圖載入失敗，請稍後再試。';

  @override
  String get navGoals => '目標儲蓄';

  @override
  String get featuresGoalsSavingsTitle => '儲蓄目標';

  @override
  String get featuresGoalsRepaymentTitle => '還款計畫';

  @override
  String get featuresGoalsAddGoal => '新增目標';

  @override
  String get featuresGoalsAddPlan => '新增還款計畫';

  @override
  String get featuresGoalsEditGoal => '編輯目標';

  @override
  String get featuresGoalsDeleteGoal => '刪除目標';

  @override
  String get featuresGoalsEditPlan => '編輯還款計畫';

  @override
  String get featuresGoalsDeletePlan => '刪除還款計畫';

  @override
  String get featuresGoalsNewGoal => '新增儲蓄目標';

  @override
  String get featuresGoalsNewPlan => '新增還款計畫';

  @override
  String get featuresGoalsNoGoals => '尚未建立儲蓄目標';

  @override
  String get featuresGoalsNoPlans => '尚未建立還款計畫';

  @override
  String get featuresGoalsGoalNameLabel => '目標名稱 *';

  @override
  String get featuresGoalsPlanNameLabel => '計畫名稱 *';

  @override
  String get featuresGoalsTargetAmountLabel => '目標金額 *';

  @override
  String get featuresGoalsTargetDateInputLabel => '目標日期 *';

  @override
  String get featuresGoalsTargetDateLabel => '目標日期';

  @override
  String get featuresGoalsPrincipalLabel => '本金 *';

  @override
  String get featuresGoalsRateLabel => '年利率（%）';

  @override
  String get featuresGoalsPeriodsLabel => '期數（月）*';

  @override
  String get featuresGoalsStartDateLabel => '首次應繳日 *';

  @override
  String get featuresGoalsLinkTypeLabel => '綁定來源';

  @override
  String get featuresGoalsLinkNone => '不綁定';

  @override
  String get featuresGoalsLinkAccountOption => '綁定帳戶餘額';

  @override
  String get featuresGoalsLinkCategoryOption => '綁定分類支出';

  @override
  String featuresGoalsLinkAccount(Object name) {
    return '帳戶：$name';
  }

  @override
  String featuresGoalsLinkCategory(Object name) {
    return '分類：$name';
  }

  @override
  String get featuresGoalsAccountLabel => '帳戶';

  @override
  String get featuresGoalsCategoryLabel => '分類';

  @override
  String get featuresGoalsSelectPlaceholder => '請選擇';

  @override
  String featuresGoalsProgressLabel(Object name) {
    return '$name 進度';
  }

  @override
  String featuresGoalsPlanProgressLabel(Object name) {
    return '$name 還款進度';
  }

  @override
  String featuresGoalsProgressSummary(Object percent, Object remaining) {
    return '已存 $percent%（尚缺 $remaining）';
  }

  @override
  String featuresGoalsPlanProgressSummary(Object elapsed, Object total) {
    return '時程已到期 $elapsed／$total 期';
  }

  @override
  String get featuresGoalsBadgeAchieved => '已達成';

  @override
  String get featuresGoalsBadgeBehind => '進度落後';

  @override
  String get featuresGoalsBadgeOverdue => '已逾期';

  @override
  String get featuresGoalsBadgeOnTrack => '進度正常';

  @override
  String get featuresGoalsBadgeRepaid => '期程結束';

  @override
  String featuresGoalsProjectedDate(Object date) {
    return '預估達成日：$date';
  }

  @override
  String get featuresGoalsProjectedUnavailable => '需有存款進度';

  @override
  String featuresGoalsRequiredDaily(Object amount) {
    return '每日需存 $amount';
  }

  @override
  String featuresGoalsPlanTerms(Object principal, Object rate, Object periods) {
    return '本金 $principal · 年利率 $rate% · $periods 期';
  }

  @override
  String get featuresGoalsMonthlyPayment => '每月應繳';

  @override
  String get featuresGoalsTotalPayment => '還款總額';

  @override
  String featuresGoalsTotalInterest(Object amount) {
    return '利息總額 $amount';
  }

  @override
  String get featuresGoalsRemainingBalance => '剩餘本金';

  @override
  String featuresGoalsNextDue(Object date, Object amount) {
    return '下期 $date · $amount';
  }

  @override
  String get featuresGoalsFinalDue => '最後一期';

  @override
  String get featuresGoalsViewSchedule => '查看攤還表';

  @override
  String featuresGoalsScheduleTitle(Object name) {
    return '$name 攤還表';
  }

  @override
  String get featuresGoalsScheduleTitleFallback => '攤還表';

  @override
  String featuresGoalsScheduleCaption(Object name) {
    return '$name 各期還款明細';
  }

  @override
  String get featuresGoalsTablePeriod => '期數';

  @override
  String get featuresGoalsTableDueDate => '應繳月';

  @override
  String get featuresGoalsTablePayment => '應繳金額';

  @override
  String get featuresGoalsTablePrincipal => '本金';

  @override
  String get featuresGoalsTableInterest => '利息';

  @override
  String get featuresGoalsTableBalance => '剩餘本金';

  @override
  String get featuresGoalsPreviewTitle => '攤還試算';

  @override
  String get featuresGoalsSaveError => '儲存失敗，請稍後再試';

  @override
  String featuresGoalsDeleteGoalConfirm(Object name) {
    return '確定刪除「$name」？';
  }

  @override
  String featuresGoalsDeletePlanConfirm(Object name) {
    return '確定刪除「$name」？';
  }

  @override
  String get dashboardGoalRemindersTitle => '目標進度提醒';

  @override
  String get dashboardGoalRemindersSubtitle => '進度落後的儲蓄目標會在此提醒';

  @override
  String get dashboardGoalRemindersAllOnTrack => '所有儲蓄目標進度正常';

  @override
  String dashboardGoalRemindersBehind(
    Object percent,
    Object amount,
    Object days,
  ) {
    return '已存 $percent%，尚缺 $amount，剩 $days 天';
  }

  @override
  String dashboardGoalRemindersOverdue(
    Object percent,
    Object amount,
    Object date,
  ) {
    return '已存 $percent%，尚缺 $amount，已過目標日 $date';
  }

  @override
  String get dashboardGoalRemindersManage => '管理目標儲蓄';

  @override
  String get dashboardPersonalizeModulesGoalReminders => '目標進度提醒';

  @override
  String get featuresGoalsPlanProgressNote => '期數依首次應繳日推算；此計畫尚未記錄實際還款。';

  @override
  String get featuresGoalsScheduleInvalid => '計畫需調整';

  @override
  String get featuresGoalsScheduleInvalidShort => '計畫需調整';

  @override
  String get settingsNotificationsTitle => '推播通知';

  @override
  String get settingsNotificationsDescription =>
      '開啟後，符合條件的事件會即時推播到已訂閱的裝置。此設定不影響 Email 報表通知。';

  @override
  String get settingsNotificationsUnsupported =>
      '此瀏覽器不支援推播通知（需支援 Service Worker 與 Push API）。';

  @override
  String get settingsNotificationsDisabledOnServer =>
      '伺服器尚未啟用 Web Push（缺少 VAPID 金鑰設定）。';

  @override
  String get settingsNotificationsPermissionDenied =>
      '瀏覽器已封鎖通知權限，請在瀏覽器設定中允許本站通知後再試。';

  @override
  String get settingsNotificationsSubscribe => '在此裝置啟用推播';

  @override
  String get settingsNotificationsSubscribing => '啟用中…';

  @override
  String get settingsNotificationsSubscribed => '此裝置已訂閱推播通知。';

  @override
  String get settingsNotificationsSubscribeSuccess => '已在此裝置啟用推播通知。';

  @override
  String settingsNotificationsSubscribeFailed(Object error) {
    return '啟用推播失敗：$error';
  }

  @override
  String get settingsNotificationsUnsubscribe => '解除此裝置訂閱';

  @override
  String get settingsNotificationsUnsubscribeSuccess => '已解除此裝置的推播訂閱。';

  @override
  String settingsNotificationsUnsubscribeFailed(Object error) {
    return '解除訂閱失敗：$error';
  }

  @override
  String get settingsNotificationsCategoriesTitle => '通知類型';

  @override
  String get settingsNotificationsBillDue => '帳單到期';

  @override
  String get settingsNotificationsBillDueHint => '信用卡每月結帳日當天，若當期有新消費就提醒。';

  @override
  String get settingsNotificationsBudgetExceeded => '預算超標';

  @override
  String get settingsNotificationsBudgetExceededHint =>
      '當月某項預算的已用金額超過預算時提醒（每項預算每月一次）。';

  @override
  String get settingsNotificationsDividend => '股利發放';

  @override
  String get settingsNotificationsDividendHint => '股利紀錄的發放日當天提醒。';

  @override
  String get settingsNotificationsDevicesTitle => '已訂閱裝置';

  @override
  String get settingsNotificationsNoDevices => '尚無訂閱裝置。';

  @override
  String get settingsNotificationsDeviceUnknown => '未知裝置';

  @override
  String settingsNotificationsDeviceSubscribedAt(Object date) {
    return '訂閱於 $date';
  }

  @override
  String get settingsNotificationsDeviceDisabled => '已停用（多次發送失敗，請重新訂閱）';

  @override
  String get settingsNotificationsRemoveDevice => '刪除';

  @override
  String get settingsNotificationsDeviceRemoved => '已刪除訂閱裝置。';

  @override
  String settingsNotificationsDeviceRemoveFailed(Object error) {
    return '刪除裝置失敗：$error';
  }

  @override
  String get settingsNotificationsTestTitle => '測試通知';

  @override
  String get settingsNotificationsTestButton => '傳送測試通知';

  @override
  String get settingsNotificationsTestSending => '傳送中…';

  @override
  String settingsNotificationsTestSent(Object delivered) {
    return '測試通知已送出（成功 $delivered 個裝置）。';
  }

  @override
  String get settingsNotificationsTestNoDevice => '請先在此裝置啟用推播，再傳送測試通知。';

  @override
  String settingsNotificationsTestFailed(Object error) {
    return '測試通知發送失敗：$error';
  }

  @override
  String get notificationsPushBillDueTitle => '帳單到期提醒';

  @override
  String get notificationsPushBillDueBody => '有帳單到期，開啟 AssetPilot 查看詳情。';

  @override
  String get notificationsPushBudgetExceededTitle => '預算超標提醒';

  @override
  String get notificationsPushBudgetExceededBody => '有預算超標，開啟 AssetPilot 查看詳情。';

  @override
  String get notificationsPushDividendTitle => '股利發放提醒';

  @override
  String get notificationsPushDividendBody => '有股利發放，開啟 AssetPilot 查看詳情。';

  @override
  String get notificationsPushTestTitle => '測試推播通知';

  @override
  String get notificationsPushTestBody => '如果你看到這則通知，代表此裝置的推播設定正確。';

  @override
  String get navNotifications => '通知設定';

  @override
  String get notificationsPushGenericTitle => 'AssetPilot 通知';

  @override
  String get notificationsPushGenericBody => '有一則通知，開啟 AssetPilot 查看詳情。';

  @override
  String get featuresStocksTransactionsAccountLabel => '交易帳戶';

  @override
  String get featuresStocksTransactionsAccountUnspecified => '未指定';

  @override
  String get featuresSmartAssistLoading => '正在產生分類建議…';

  @override
  String get featuresSmartAssistSuggestionTitle => '分類建議';

  @override
  String get featuresSmartAssistHideSuggestions => '隱藏建議';

  @override
  String get featuresSmartAssistSuggestionNote => '建議僅為提示，不會自動套用；請確認後再選擇分類。';

  @override
  String featuresSmartAssistConfidenceHint(Object percent, Object count) {
    return '信心度 $percent%（依據 $count 筆歷史交易）';
  }

  @override
  String get featuresSmartAssistRecurringTitle => '疑似固定收支';

  @override
  String get featuresSmartAssistRecurringHint =>
      '系統偵測到下列重複交易，可能適合設為固定收支。按下按鈕只會帶入表單，仍需你確認儲存。';

  @override
  String featuresSmartAssistRecurringDetail(
    Object category,
    Object account,
    Object count,
    Object lastDate,
  ) {
    return '分類：$category · 帳戶：$account · 共 $count 筆 · 最近一筆 $lastDate';
  }

  @override
  String featuresSmartAssistConfidenceLabel(Object percent) {
    return '信心度 $percent%';
  }

  @override
  String get featuresSmartAssistDismiss => '不再提示';

  @override
  String get featuresSmartAssistCreateRecurring => '設為固定收支';

  @override
  String get featuresSmartAssistDisabledNotice =>
      '智慧輔助已關閉。你可以在「設定 › 帳號」重新開啟分類建議與固定收支偵測。';

  @override
  String get settingsAccountSmartAssistTitle => '智慧輔助';

  @override
  String get settingsAccountSmartAssistDescription =>
      '新增交易時顯示分類建議，並在固定收支頁提示疑似週期性的交易。建議僅為提示，需你確認後才會寫入。';

  @override
  String get settingsAccountSmartAssistEnable => '啟用分類建議與固定收支偵測';

  @override
  String get featuresSmartAssistFxRateRequired => '請輸入有效匯率後再儲存。';

  @override
  String get featuresTransactionsScanReceipt => '辨識收據';

  @override
  String get featuresTransactionsScanningReceipt => '辨識中…';

  @override
  String get featuresTransactionsOcrHelp =>
      '上傳收據影像後自動辨識金額、日期與店家，結果僅為草稿，確認後才會儲存。';

  @override
  String get featuresTransactionsOcrApplied => '已帶入辨識結果，請確認後儲存';

  @override
  String get featuresTransactionsOcrNoFields => '未能辨識出欄位，請手動輸入';

  @override
  String get featuresTransactionsOcrUnavailable => '此站台未啟用收據辨識，請手動輸入';

  @override
  String featuresTransactionsOcrFailed(Object message) {
    return '辨識失敗，請手動輸入（$message）';
  }

  @override
  String get authRecoveryLink => '無法使用 Passkey？改用復原碼';

  @override
  String get authRecoveryTitle => '帳號復原';

  @override
  String get authRecoverySubtitle => '輸入電子郵件與復原碼，驗證後綁定新的 Passkey。';

  @override
  String get authRecoveryEmail => '電子郵件';

  @override
  String get authRecoveryCode => '復原碼';

  @override
  String get authRecoveryVerify => '驗證復原碼';

  @override
  String get authRecoveryVerifying => '驗證中…';

  @override
  String get authRecoveryRegisterTitle => '綁定新的 Passkey';

  @override
  String get authRecoveryRegisterHint =>
      '完成後會登出所有裝置、解除 Google 連結，並停用 API Token、AI 工具連線、Webhook 與推播通知，需要時可以重新設定。復原碼在新 Passkey 註冊成功後才會失效。';

  @override
  String get authRecoveryDeviceName => '裝置名稱';

  @override
  String get authRecoveryRemoveOthers => '同時移除其他（可能遺失裝置上的）Passkey';

  @override
  String get authRecoveryRegister => '註冊 Passkey 並完成復原';

  @override
  String get authRecoveryRegistering => '處理中…';

  @override
  String get authRecoveryInvalid => '帳號或復原碼不正確';

  @override
  String get authRecoveryTryLater => '目前無法驗證，請稍後再試';

  @override
  String get authRecoveryFailed => '復原失敗，請重新開始';

  @override
  String get authRecoveryCompleteFailed => '復原失敗，請重新開始，也可以先試試用剛建立的 Passkey 登入。';

  @override
  String get authRecoveryUnsupported => '此瀏覽器不支援 Passkey';

  @override
  String get authRecoveryBack => '返回登入';

  @override
  String get authRecoveryDoneTitle => '復原完成';

  @override
  String authRecoveryRevokedTokens(Object tokens) {
    return '已撤銷 $tokens 個 API Token';
  }

  @override
  String authRecoveryRevokedConnections(Object connections) {
    return '已撤銷 $connections 個 AI 工具連線';
  }

  @override
  String authRecoveryRevokedBoth(Object tokens, Object connections) {
    return '已撤銷 $tokens 個 API Token、$connections 個 AI 工具連線';
  }

  @override
  String get authRecoveryUnlinkedGoogle =>
      '已解除 Google 連結。用相同信箱的 Google 帳號登入就會自動連回。';

  @override
  String get authRecoveryGoogleOtherEmail => 'Google 信箱和帳號信箱不同時，請到帳號設定重新綁定。';

  @override
  String authRecoveryDisabledWebhooks(Object webhooks) {
    return '已停用 $webhooks 個 Webhook，請確認網址後再開啟。';
  }

  @override
  String authRecoveryRemovedPushes(Object pushes) {
    return '已關閉 $pushes 個裝置的推播通知，需要時請重新開啟。';
  }

  @override
  String get authRecoveryAdminCheck => '你是超級管理員，請檢查備份目的地、AI 服務網址與其他管理員。';

  @override
  String get authRecoveryGoHome => '前往首頁';

  @override
  String get authRecoveryRecreate => '重新建立';

  @override
  String get authRecoveryOpenSettings => '前往設定';

  @override
  String get settingsAccountRecoveryTitle => '帳號復原碼';

  @override
  String get settingsAccountRecoveryDesc =>
      '當所有 Passkey 遺失時，可用復原碼重新綁定新的 Passkey。每組碼僅能使用一次。';

  @override
  String get settingsAccountRecoveryNotGenerated => '尚未產生復原碼';

  @override
  String settingsAccountRecoveryRemaining(Object count) {
    return '剩餘 $count 組可用';
  }

  @override
  String get settingsAccountRecoveryGenerate => '產生復原碼';

  @override
  String get settingsAccountRecoveryRegenerate => '重新產生';

  @override
  String get settingsAccountRecoveryConfirmRegenerate =>
      '重新產生後，舊的復原碼會立即失效。確定繼續？';

  @override
  String get settingsAccountRecoveryShownOnce => '請立即妥善保存，這些復原碼只會顯示這一次。';

  @override
  String get settingsAccountRecoveryCopy => '複製';

  @override
  String get settingsAccountRecoveryDownload => '下載';

  @override
  String get settingsAccountRecoveryCopied => '已複製';

  @override
  String get settingsAccountRecoveryDone => '我已保存';

  @override
  String get settingsAccountRecoveryFailed => '操作失敗，請重試';

  @override
  String get setupTitle => '初始化 AssetPilot';

  @override
  String get setupSubtitle => '建立第一位管理員並註冊 Passkey。請輸入啟動日誌中顯示的一次性初始化憑證。';

  @override
  String get setupToken => '初始化憑證';

  @override
  String get setupEmail => '管理員 Email';

  @override
  String get setupDisplayName => '顯示名稱';

  @override
  String get setupDeviceName => 'Passkey 裝置名稱（選填）';

  @override
  String get setupBackupReminder => '完成後請至設定頁新增備用 Passkey 或復原碼，避免遺失裝置後無法登入。';

  @override
  String get setupSubmit => '建立管理員並註冊 Passkey';

  @override
  String get setupSubmitting => '初始化中…';

  @override
  String get setupInvalidToken => '初始化憑證不正確或已失效';

  @override
  String get setupTooMany => '嘗試次數過多，請稍後再試';

  @override
  String get setupFailed => '初始化失敗，請重試';

  @override
  String get setupUnsupported => '此瀏覽器或裝置不支援 Passkey';

  @override
  String get setupClosed => '系統已完成初始化';

  @override
  String get setupBackToLogin => '返回登入';

  @override
  String get navTags => '標籤管理';

  @override
  String get featuresTagsTitle => '標籤管理';

  @override
  String get featuresTagsSubtitle => '為收入與支出交易加上多個標籤，跨分類篩選與統計';

  @override
  String get featuresTagsAdd => '新增標籤';

  @override
  String get featuresTagsEdit => '編輯標籤';

  @override
  String get featuresTagsName => '標籤名稱';

  @override
  String get featuresTagsColor => '顏色';

  @override
  String featuresTagsUsage(Object count) {
    return '使用 $count 筆';
  }

  @override
  String get featuresTagsDisabled => '已停用';

  @override
  String get featuresTagsDisable => '停用';

  @override
  String get featuresTagsEnable => '啟用';

  @override
  String get featuresTagsEmpty => '尚無標籤';

  @override
  String get featuresTagsSave => '儲存';

  @override
  String get featuresTagsNameRequired => '請輸入標籤名稱';

  @override
  String get featuresTagsDeleteTitle => '刪除標籤';

  @override
  String featuresTagsDeleteConfirm(Object name, Object count) {
    return '刪除「$name」只會移除 $count 筆交易上的標籤，不會刪除任何交易。';
  }

  @override
  String get featuresTagsLoadFailed => '載入標籤失敗';

  @override
  String get featuresTagsV1Note => 'v1 僅支援收入與支出交易；轉帳、信用卡還款與股利不支援標籤。';

  @override
  String get featuresTagsPicker => '標籤';

  @override
  String get featuresTagsPickerEmpty => '尚無可用標籤，請先至標籤管理建立';

  @override
  String get featuresTagsFilterLabel => '標籤篩選';

  @override
  String get featuresTagsModeAny => '符合任一（Any）';

  @override
  String get featuresTagsModeAll => '同時符合（All）';

  @override
  String featuresTagsFilterSummary(Object tags, Object mode, Object count) {
    return '標籤條件：$tags（$mode），共 $count 筆';
  }

  @override
  String get featuresTagsBatchAdd => '加標籤';

  @override
  String get featuresTagsBatchRemove => '移除標籤';

  @override
  String get featuresTagsBatchTitle => '批次標籤';

  @override
  String get featuresTagsBatchApply => '套用';

  @override
  String featuresTagsBatchResult(Object changed, Object skipped) {
    return '已更新 $changed 筆，略過 $skipped 筆（不支援的交易類型）';
  }

  @override
  String get featuresTagsStatsTitle => '標籤統計';

  @override
  String get featuresTagsStatsDateFrom => '起始日期';

  @override
  String get featuresTagsStatsDateTo => '結束日期';

  @override
  String get featuresTagsStatsRun => '查詢';

  @override
  String get featuresTagsStatsPerTag => '各標籤小計';

  @override
  String get featuresTagsStatsCombined => '去重合計';

  @override
  String get featuresTagsStatsCount => '筆數';

  @override
  String get featuresTagsStatsExpense => '支出';

  @override
  String get featuresTagsStatsIncome => '收入';

  @override
  String get featuresTagsStatsCross => '月份 × 分類';

  @override
  String get featuresTagsStatsMonth => '月份';

  @override
  String get featuresTagsStatsCategory => '分類';

  @override
  String get featuresTagsStatsNote =>
      '各標籤小計中，同一筆交易會在它的每個標籤各計一次；去重合計以交易為單位只計一次，因此不等於各標籤小計相加。已排除「不計入統計」的交易。';

  @override
  String get featuresStocksTabsPerformance => '績效分析';

  @override
  String get featuresStocksPerformanceTitle => '投資組合績效分析';

  @override
  String get featuresStocksPerformanceSubtitle =>
      '依時間加權 (TWR)、金額加權 (XIRR) 與大盤基準計算投資表現，並提供五因子收益歸因分析。';

  @override
  String get featuresStocksPerformanceExportCsv => '匯出 CSV';

  @override
  String get featuresStocksPerformanceExportXlsx => '匯出 Excel';

  @override
  String get featuresStocksPerformanceFilterMarket => '市場';

  @override
  String get featuresStocksPerformanceFilterFrom => '起始日期';

  @override
  String get featuresStocksPerformanceFilterTo => '結束日期';

  @override
  String get featuresStocksPerformanceFilterBaseCurrency => '基準幣別';

  @override
  String get featuresStocksPerformanceQuery => '查詢績效';

  @override
  String get featuresStocksPerformancePreset1m => '近 1 個月';

  @override
  String get featuresStocksPerformancePreset3m => '近 3 個月';

  @override
  String get featuresStocksPerformancePreset6m => '近 6 個月';

  @override
  String get featuresStocksPerformancePreset1y => '近 1 年';

  @override
  String get featuresStocksPerformancePresetYtd => '今年以來 (YTD)';

  @override
  String get featuresStocksPerformancePreset3y => '近 3 年';

  @override
  String get featuresStocksPerformanceMissingPriceWarning =>
      '部分持股缺乏歷史收盤價，TWR 及部分時點可能以近似估值計算。';

  @override
  String get featuresStocksPerformanceXirr => '年化內部報酬率 (XIRR)';

  @override
  String get featuresStocksPerformanceXirrUnavailable => '無法收斂或無現金流';

  @override
  String get featuresStocksPerformanceXirrDesc =>
      '金額加權報酬率，反映考量資金進出時點與金額後的實質年化複利回報。';

  @override
  String get featuresStocksPerformanceTwr => '時間加權報酬率 (TWR)';

  @override
  String get featuresStocksPerformanceTwrIncomplete => '缺少部分收盤價';

  @override
  String get featuresStocksPerformanceTwrDesc =>
      '消除資金進出規模影響，客觀評估投資組合資產配置與選股決策能力。';

  @override
  String featuresStocksPerformanceBenchmark(Object symbol) {
    return '大盤基準報酬 ($symbol)';
  }

  @override
  String get featuresStocksPerformanceExcessReturn => '超額報酬 (Alpha)';

  @override
  String get featuresStocksPerformanceTotalGain => '區間總收益';

  @override
  String get featuresStocksPerformanceNetFlow => '淨注入資金';

  @override
  String get featuresStocksPerformanceAttributionTitle => '收益歸因分析（五因子）';

  @override
  String get featuresStocksPerformanceAttributionDesc =>
      '期末資產 = 期初資產 + 淨注入資金 + 總收益（已實現 + 未實現變動 + 股利 - 手續費與稅）';

  @override
  String get featuresStocksPerformanceRealizedPl => '已實現損益';

  @override
  String get featuresStocksPerformanceUnrealizedChange => '未實現損益變動';

  @override
  String get featuresStocksPerformanceDividends => '股利收入';

  @override
  String get featuresStocksPerformanceFeesAndTaxes => '手續費與交易稅';

  @override
  String get featuresStocksPerformanceStartValue => '期初資產市值';

  @override
  String get featuresStocksPerformanceContributions => '資金轉入／買入投入';

  @override
  String get featuresStocksPerformanceWithdrawals => '資金轉出／賣出取回';

  @override
  String get featuresStocksPerformanceEndValue => '期末資產市值';

  @override
  String get featuresStocksPerformanceTrendTitle => '資產市值與累計淨投入走勢';

  @override
  String get featuresStocksPerformanceTrendMarketValue => '資產總市值';

  @override
  String get featuresStocksPerformanceTrendNetContributions => '累計淨投入資金';

  @override
  String get featuresStocksPerformanceTrendNoData => '此區間尚無足夠走勢資料';

  @override
  String get featuresStocksPerformanceFlowsTitle => '現金流與進出紀錄';

  @override
  String get featuresStocksPerformanceFlowDate => '日期';

  @override
  String get featuresStocksPerformanceFlowKind => '類別';

  @override
  String get featuresStocksPerformanceFlowSymbol => '標的';

  @override
  String get featuresStocksPerformanceFlowDirection => '方向';

  @override
  String get featuresStocksPerformanceFlowAmount => '金額';

  @override
  String get featuresStocksPerformanceFlowIn => '投入 (+)';

  @override
  String get featuresStocksPerformanceFlowOut => '取回 (-)';

  @override
  String get featuresStocksPerformanceFlowsEmpty => '此區間內無資金進出與交易紀錄';

  @override
  String get offlineDraftsLogoutWarningTitle => '仍有未送出的草稿';

  @override
  String offlineDraftsLogoutWarningHint(Object count) {
    return '你有 $count 筆草稿尚未入帳。登出後草稿會保留在本機，以同一個帳號登入時可以再次找到；它們不會自動入帳。';
  }

  @override
  String get settingsWidgetHideAmountsTitle => 'Widget 隱藏金額';

  @override
  String get settingsWidgetHideAmountsSubtitle => '桌面 Widget 預設不顯示金額，避免財務資訊外洩';

  @override
  String get uxBookkeeping => '記帳';

  @override
  String get uxLedgerTools => '帳務管理';

  @override
  String get uxBudgetsAndReports => '預算與報表';

  @override
  String get uxSettingsAndHelp => '設定與說明';

  @override
  String get uxPreferences => '個人偏好';

  @override
  String get uxSecurity => '帳號與安全';

  @override
  String get uxNotificationsAndIntegrations => '通知與整合';

  @override
  String get uxDataAndAdmin => '資料與管理';

  @override
  String get uxTransactionDetails => '交易細節';

  @override
  String get uxIncludedInStats => '僅顯示計入統計的交易';

  @override
  String get uxAdvancedOptions => '進階選項';

  @override
  String get uxDrafts => '待處理草稿';

  @override
  String get uxStockTools => '股票工具';

  @override
  String get uxStockView => '股票頁面';

  @override
  String get uxReportOptions => '報表選項';

  @override
  String get uxViewReports => '查看報表';

  @override
  String get uxViewAllTransactions => '查看全部交易';

  @override
  String get uxDashboardDetails => '財務分析';

  @override
  String get uxEditPrimaryNavigation => '編輯常用導覽';

  @override
  String get uxEditPrimaryNavigationDescription =>
      '選出四個常用目的地並調整順序；其他目的地保留在「更多」。';

  @override
  String uxPrimaryNavigationSelected(Object count) {
    return '常用項目：$count / 4';
  }

  @override
  String uxPrimaryNavigationShown(Object name) {
    return '顯示 $name';
  }

  @override
  String uxPrimaryNavigationMoveUp(Object name) {
    return '$name 上移';
  }

  @override
  String uxPrimaryNavigationMoveDown(Object name) {
    return '$name 下移';
  }

  @override
  String get uxPrimaryNavigationAvailable => '更多目的地';

  @override
  String uxPrimaryNavigationAdd(Object name) {
    return '加入 $name';
  }

  @override
  String get uxPrimaryNavigationLimitError => '常用導覽最多四個，請先移除一項。';

  @override
  String get uxPrimaryNavigationMinimumError => '請至少保留一個常用目的地。';

  @override
  String dashboardCategoryTransactionsAriaLabel(
    Object category,
    Object amount,
    Object share,
  ) {
    return '$category，$amount$share，查看該分類交易';
  }

  @override
  String get uxPrimaryDestinations => '其他常用目的地';

  @override
  String get uxEmptyLedgerHint => '點「記一筆」新增第一筆收支。';

  @override
  String get uxExport => '匯出';

  @override
  String get publicHomeQuickStartDocs => '完整部署步驟';

  @override
  String get publicApiCreditsPageUsageNotesEmailTitle => '電子郵件';

  @override
  String get publicApiCreditsPageUsageNotesEmailText =>
      '寄送報表、邀請或測試信時，SMTP 或 Resend 會收到收件地址與信件內容。報表可能含啟用的財務摘要及明細。';

  @override
  String get publicApiCreditsPageUsageNotesReceiptTitle => '收據辨識';

  @override
  String get publicApiCreditsPageUsageNotesReceiptText =>
      '由使用者啟動辨識時，伺服器會將所選收據影像送給已設定的 OCR 服務。';

  @override
  String get publicApiCreditsPageUsageNotesNotificationsTitle => '手機通知辨識';

  @override
  String get publicApiCreditsPageUsageNotesNotificationsText =>
      '啟用 iPhone 通知辨識並執行捷徑時，系統會將經篩選及遮蔽識別資料的通知文字、時間及時區送至已同意的辨識服務。';

  @override
  String get publicHomeFeaturesLink => '探索功能';

  @override
  String get publicHomePreviewCash => '收支';

  @override
  String get publicHomePreviewSwitchPage => '切換示範帳頁';

  @override
  String get publicHomePreviewSample => '示範帳本';

  @override
  String get publicHomePreviewFoodRemaining => '餐飲預算剩餘';

  @override
  String get publicHomePreviewFoodBudget => '餐飲預算';

  @override
  String get uxPeriodBalance => '本期結餘';

  @override
  String get uxPeriodSurplus => '這個月收入多於支出，留下的餘裕也值得好好安排。';

  @override
  String get uxPeriodDeficit => '這個月支出比收入多，先看清每筆支出，不用急著責怪自己。';

  @override
  String get uxPeriodEven => '收入和支出剛好相抵，帳目已經更清楚一些。';

  @override
  String get uxPeriodEmpty => '這個月還沒有計入統計的收支，開始記錄後就能慢慢看見日常節奏。';

  @override
  String get uxViewTransactionDetails => '查看交易明細';

  @override
  String get uxTransactionDetailTitle => '交易明細';

  @override
  String get uxCloseTransactionDetails => '關閉交易明細';

  @override
  String get uxFindTool => '搜尋功能';

  @override
  String get uxNoToolMatches => '找不到符合的功能，換個關鍵字試試。';

  @override
  String uxToolMatches(Object count) {
    return '找到 $count 個功能';
  }

  @override
  String get uxTransactionLoadFailed => '交易記錄載入失敗，請再試一次。';

  @override
  String get navInvoices => '發票';

  @override
  String get settingsApiIntegrationScopeInvoicesRead => '讀取發票';

  @override
  String get settingsApiIntegrationScopeInvoicesWrite => '綁定發票與編輯品項';

  @override
  String get settingsApiIntegrationScopeInvoicesSync => '同步發票';

  @override
  String get settingsApiIntegrationScopeInvoicesSettingsWrite =>
      '管理發票存摺連線與預設分攤';

  @override
  String get featuresInvoicesTitle => '發票';

  @override
  String get featuresInvoicesElectronicInvoice => '電子發票';

  @override
  String featuresInvoicesUnlinkedCount(Object count) {
    return '$count 張未綁定';
  }

  @override
  String get featuresInvoicesConnection => '發票存摺連線';

  @override
  String get featuresInvoicesServerSetup => '需要管理員設定伺服器的金鑰加密設定。';

  @override
  String get featuresInvoicesDefaultMethod => '新發票的預設分攤方式';

  @override
  String get featuresInvoicesProportional => '按比例分攤';

  @override
  String get featuresInvoicesManual => '手動填寫';

  @override
  String get featuresInvoicesProviderToken => '發票存摺唯讀金鑰';

  @override
  String get featuresInvoicesTokenSaved => '已儲存金鑰';

  @override
  String get featuresInvoicesTokenPlaceholder => '在發票存摺 App 建立';

  @override
  String get featuresInvoicesSaveSettings => '儲存設定';

  @override
  String get featuresInvoicesDisconnect => '解除連線';

  @override
  String get featuresInvoicesSyncTitle => '同步發票';

  @override
  String get featuresInvoicesPeriod => '民國期別';

  @override
  String get featuresInvoicesPeriodPlaceholder => '留白同步當期，例如 11512';

  @override
  String get featuresInvoicesSync => '同步';

  @override
  String featuresInvoicesSynced(Object imported, Object matched) {
    return '匯入 $imported 張，綁定 $matched 張。';
  }

  @override
  String get featuresInvoicesList => '發票清單';

  @override
  String get featuresInvoicesFilter => '按綁定狀態篩選';

  @override
  String get featuresInvoicesAll => '全部';

  @override
  String get featuresInvoicesUnlinked => '未綁定';

  @override
  String get featuresInvoicesLinked => '已綁定';

  @override
  String get featuresInvoicesNoMatch => '沒有同日同額支出';

  @override
  String get featuresInvoicesMultipleMatches => '有多筆候選，待選擇';

  @override
  String get featuresInvoicesReleased => '已解除綁定';

  @override
  String get featuresInvoicesFullyCovered => '已全額使用禮券，實付為零';

  @override
  String get featuresInvoicesPending => '待確認配對';

  @override
  String get featuresInvoicesPersonalOnly => '切換到個人帳本即可使用發票功能。';

  @override
  String get featuresInvoicesEmpty => '這個分頁目前沒有發票。';

  @override
  String get featuresInvoicesEmptyUnlinked => '目前沒有未綁定的發票。';

  @override
  String get featuresInvoicesUnknownSeller => '店家未提供';

  @override
  String get featuresInvoicesPagination => '發票清單分頁';

  @override
  String get featuresInvoicesPrevious => '上一頁';

  @override
  String get featuresInvoicesNext => '下一頁';

  @override
  String get featuresInvoicesLoading => '載入中';

  @override
  String get featuresInvoicesDetailTitle => '發票明細';

  @override
  String featuresInvoicesOpenDetail(Object number, Object seller) {
    return '查看發票 $number（$seller）明細';
  }

  @override
  String get featuresInvoicesDetailUnavailable => '目前無法載入發票明細。';

  @override
  String get featuresInvoicesBindingChanged => '這張發票的綁定已變更。';

  @override
  String get featuresInvoicesRefreshingTransactions => '正在更新交易記錄…';

  @override
  String get featuresInvoicesTransactionsRefreshFailed => '目前無法更新交易記錄。';

  @override
  String featuresInvoicesIssueDate(Object date) {
    return '開立日期 $date';
  }

  @override
  String get featuresInvoicesCloseDetail => '關閉發票明細';

  @override
  String get featuresInvoicesInvoiceTotal => '發票總額';

  @override
  String get featuresInvoicesPaidAmount => '記帳實付';

  @override
  String get featuresInvoicesVoucherAmount => '禮券折抵';

  @override
  String get featuresInvoicesMarkFullyVoucherCovered => '全額以禮券折抵';

  @override
  String get featuresInvoicesMatchTitle => '支出配對';

  @override
  String get featuresInvoicesTransactionDate => '支出日期';

  @override
  String get featuresInvoicesTransaction => '記帳支出';

  @override
  String get featuresInvoicesChooseExpense => '選擇支出';

  @override
  String get featuresInvoicesNoExpenses => '這天沒有可綁定的支出';

  @override
  String get featuresInvoicesBindExpense => '綁定支出';

  @override
  String get featuresInvoicesUnbindExpense => '解除綁定';

  @override
  String get featuresInvoicesAllocation => '品項分攤';

  @override
  String get featuresInvoicesAllocationMethod => '這張發票的分攤方式';

  @override
  String get featuresInvoicesNoItems => '店家未提供品項明細，支出按原交易分類計入。';

  @override
  String get featuresInvoicesPendingAllocation => '請確認各品項實付，完成前以原交易分類計入。';

  @override
  String get featuresInvoicesUseTransactionCategory => '沿用原交易分類';

  @override
  String get featuresInvoicesItemsTitle => '品項明細';

  @override
  String featuresInvoicesItemQuantity(Object quantity) {
    return '數量 $quantity';
  }

  @override
  String featuresInvoicesItemUnitPrice(Object amount) {
    return '單價 $amount';
  }

  @override
  String featuresInvoicesItemSubtotal(Object amount) {
    return '原小計 $amount';
  }

  @override
  String get featuresInvoicesUnknownSubtotal => '小計未提供';

  @override
  String featuresInvoicesItemAmount(Object amount) {
    return '實付 $amount';
  }

  @override
  String featuresInvoicesItemAmountInput(Object name) {
    return '$name 實付金額';
  }

  @override
  String featuresInvoicesItemCategoryInput(Object name) {
    return '$name 支出分類';
  }

  @override
  String featuresInvoicesAmountProgress(Object amount, Object total) {
    return '已分攤 $amount ／ 實付 $total';
  }

  @override
  String featuresInvoicesUnallocatedAmount(Object amount) {
    return '有 $amount 尚未分攤，這筆支出暫按原交易分類計入。';
  }

  @override
  String get featuresInvoicesSaveAllocation => '儲存分攤';

  @override
  String get featuresInvoicesSaved => '已儲存';

  @override
  String get asyncStateFailedTitle => '暫時無法載入';

  @override
  String get asyncStateFailedHint => '請確認網路連線後重試。';

  @override
  String get asyncStateExpiredTitle => '登入已過期';

  @override
  String get asyncStateExpiredHint => '正在前往登入頁。若沒有自動跳轉，請按下方按鈕。';

  @override
  String get asyncStateGoToLogin => '前往登入';

  @override
  String get asyncStateForbiddenTitle => '沒有權限';

  @override
  String get asyncStateForbiddenHint => '這個帳號無法查看此頁內容。';

  @override
  String get asyncStateBackHome => '回到首頁';

  @override
  String get asyncStateRetry => '重試';

  @override
  String get asyncStateIdentityFailed => '無法確認登入身分，離線記帳暫停同步。';

  @override
  String get asyncStateLedgersFailed => '無法載入帳本清單，目前不能新增或修改資料。';

  @override
  String get authConfigFailed => '無法載入登入設定，部分登入方式可能沒有顯示。';
}

/// The translations for Chinese, as used in Taiwan, using the Han script (`zh_Hant_TW`).
class AppLocalizationsZhHantTw extends AppLocalizationsZh {
  AppLocalizationsZhHantTw() : super('zh_Hant_TW');

  @override
  String get notificationCaptureTitle => '手機通知自動記帳';

  @override
  String get notificationCaptureEnable => '接收消費通知';

  @override
  String get notificationCaptureEnableHint =>
      '由捷徑接收所選 App 的通知，在這支 iPhone 建立待確認草稿。';

  @override
  String get notificationCaptureUnavailable => '管理員尚未開放辨識服務。';

  @override
  String get notificationCaptureService => '辨識服務';

  @override
  String get notificationCaptureConsentTitle => '允許分享消費通知？';

  @override
  String notificationCaptureConsentBody(String service, String model) {
    return '你選取的 App 送出消費通知時，AssetPilot 會篩選並遮蔽卡號、帳號等資料，再將來源、標題、副標題、內文、時間與帳號設定的時區送到 $service 的 $model 模型辨識。辨識內容依該服務的資料政策處理。草稿存在這支 iPhone，你可以隨時在這裡關閉。';
  }

  @override
  String get notificationCaptureAgree => '同意並啟用';

  @override
  String get notificationCaptureRecent => '最近一次接收';

  @override
  String get notificationCaptureNoRecent => '還沒收到通知。';

  @override
  String get notificationCaptureSetup => '設定 iPhone 捷徑';

  @override
  String get notificationCaptureStepTrigger =>
      '1. 在捷徑新增「收到通知」自動化，選取要接收的銀行或支付 App。需要多組自動化時，可複製捷徑再更換來源。';

  @override
  String get notificationCaptureStepAction =>
      '2. 加入 AssetPilot 的「從通知建立記帳草稿」動作。';

  @override
  String get notificationCaptureStepInput =>
      '3. 從通知輸入選擇變數，將 App 名稱、標題、副標題、內文和可取得的日期帶入對應欄位。';

  @override
  String get notificationCaptureStepRun =>
      '4. 開啟自動執行與「允許在鎖定時執行」。收到第一則真實消費通知後，回來查看最近一次接收狀態。';

  @override
  String get notificationCaptureOpenShortcuts => '開啟捷徑';

  @override
  String get notificationCaptureShortcutsError =>
      '無法開啟捷徑。請確認 iPhone 已安裝捷徑 App。';

  @override
  String get notificationCaptureBanks => '銀行';

  @override
  String get notificationCapturePayments => '行動支付';

  @override
  String get notificationCaptureNoIosSource =>
      'iPhone 無直接付款通知來源。發卡銀行的通知仍可透過銀行 App 接收。';

  @override
  String get notificationCaptureVerified => '已通過實機驗證';

  @override
  String get notificationCaptureUnverified => '等待實機驗證';

  @override
  String get notificationCaptureDrafts => '通知草稿';

  @override
  String get notificationCaptureEmptyDrafts => '還沒有通知草稿。成功辨識的消費通知會出現在這裡。';

  @override
  String get notificationCaptureDraftReady => '待確認';

  @override
  String get notificationCaptureQueued => '等待辨識';

  @override
  String get notificationCaptureReview => '需補資料';

  @override
  String get notificationCaptureIgnored => '已略過這則通知。';

  @override
  String get notificationCaptureUnknownSource => '來源未對應。請檢查捷徑傳入的 App 名稱。';

  @override
  String get notificationCaptureEmptyInput => '這則通知沒有可用的內文。請檢查捷徑的變數設定與通知預覽。';

  @override
  String get notificationCaptureDuplicate => '已接收過這則通知。';

  @override
  String get notificationCaptureFull => '草稿空間已滿。請先處理幾筆草稿。';

  @override
  String get notificationCaptureExpired => '等待辨識的通知已逾期，可以手動補上草稿資料。';

  @override
  String get notificationCaptureRetry => '已暫存。下次開啟 App 或執行捷徑時會再嘗試辨識。';

  @override
  String get notificationCaptureConsentChanged => '辨識服務已變更。請重新查看並同意後啟用。';

  @override
  String get notificationCaptureSessionExpired => '請在 AssetPilot 重新啟用通知接收。';

  @override
  String get notificationCaptureCompare => '可能是同一筆消費，請與其他來源的草稿比對。';

  @override
  String get notificationCaptureDiscard => '捨棄通知草稿';

  @override
  String get notificationCaptureDiscardHint => '這筆草稿會從這支 iPhone 移除。';

  @override
  String get notificationCapturePersonalLedger => '請在個人帳本確認通知草稿。';

  @override
  String get notificationCapturePickLedger => '選擇個人帳本';

  @override
  String get notificationCaptureStorageError => '這支 iPhone 暫時無法更新通知草稿。請稍後重試。';

  @override
  String get notificationCaptureChooseDate => '選擇交易日期';

  @override
  String get notificationCaptureReviewTitle => '確認通知草稿';

  @override
  String get notificationCaptureSaveDraft => '儲存草稿修改';

  @override
  String get notificationCaptureConfirm => '確認入帳';

  @override
  String get notificationCaptureConfirmLater => '草稿已保留。連線恢復後可再次確認入帳。';

  @override
  String get notificationCapturePostedCleanup => '交易已入帳。草稿移除失敗，可以回到清單後捨棄。';

  @override
  String get commonSave => '儲存';

  @override
  String get commonCancel => '取消';

  @override
  String get commonDelete => '刪除';

  @override
  String get commonEdit => '編輯';

  @override
  String get commonConfirm => '確認';

  @override
  String get commonClose => '關閉';

  @override
  String get commonLoading => '載入中…';

  @override
  String get commonAdd => '新增';

  @override
  String get commonBack => '返回';

  @override
  String get commonSearch => '搜尋';

  @override
  String get commonLanguage => '語言';

  @override
  String get commonClear => '清除';

  @override
  String get commonSaving => '儲存中...';

  @override
  String get commonConfirmDelete => '確認刪除';

  @override
  String get commonPreviousPage => '上一頁';

  @override
  String get commonNextPage => '下一頁';

  @override
  String commonTotalRecords(Object count) {
    return '共 $count 筆';
  }

  @override
  String get commonPerPage => '每頁';

  @override
  String commonRecordsUnit(Object count) {
    return '$count 筆';
  }

  @override
  String get commonNoData => '尚無資料';

  @override
  String get navSectionsFinance => '財務管理';

  @override
  String get navSectionsStocks => '股票投資';

  @override
  String get navSectionsSystem => '系統設定';

  @override
  String get navDashboard => '儀表板';

  @override
  String get navTransactions => '交易記錄';

  @override
  String get navReports => '統計報表';

  @override
  String get navBudget => '預算管理';

  @override
  String get navInfoBoard => '資訊版';

  @override
  String get navAccounts => '帳戶管理';

  @override
  String get navCategories => '分類管理';

  @override
  String get navRecurring => '固定收支';

  @override
  String get navStocksPortfolio => '持股總覽';

  @override
  String get navStocksTransactions => '股票交易紀錄';

  @override
  String get navStocksDividends => '股利紀錄';

  @override
  String get navStocksRealized => '實現損益';

  @override
  String get navStocksSettings => '股票設定';

  @override
  String get navExportImport => '資料匯出匯入';

  @override
  String get navAccount => '帳號設定';

  @override
  String get navApiCredits => 'API 授權';

  @override
  String get navAdmin => '管理員';

  @override
  String get navTitleStocks => '持股總覽';

  @override
  String get navTitleStockTransactions => '股票交易紀錄';

  @override
  String get navTitleStockDividends => '股票股利紀錄';

  @override
  String get navTitleStockRealized => '股票實現損益';

  @override
  String get navTitleStockSettings => '股票交易設定';

  @override
  String get navTitleApiCredits => 'API 使用與授權';

  @override
  String get shellFallbackUser => '使用者';

  @override
  String get shellLogout => '登出';

  @override
  String get shellVersionInfo => '版本資訊';

  @override
  String get shellOpenMenu => '開啟選單';

  @override
  String get shellSkipToContent => '跳至主要內容';

  @override
  String get shellThemeLight => '亮色';

  @override
  String get shellThemeSystem => '系統';

  @override
  String get shellThemeDark => '暗色';

  @override
  String get shellChangelogLoading => '正在讀取版本資訊...';

  @override
  String get shellChangelogLoadFailed => '讀取版本資訊失敗';

  @override
  String get shellChangelogUnknownVersion => '未知';

  @override
  String get shellChangelogCurrentVersion => '目前版本';

  @override
  String get shellChangelogUpdatableVersion => '可更新版本';

  @override
  String get shellChangelogUpToDate => '已是最新版本';

  @override
  String get shellChangelogUpdatableContent => '可更新內容';

  @override
  String get shellChangelogRecentContent => '最近更新內容';

  @override
  String get authLoginTab => '登入';

  @override
  String get authRegisterTab => '註冊';

  @override
  String get authSubtitleLogin => '歡迎回來，請登入您的帳號';

  @override
  String get authSubtitleRegister => '建立您的帳號，開始記帳';

  @override
  String get authEmailLabel => '電子信箱';

  @override
  String get authPasswordLabel => '密碼';

  @override
  String get authPasswordPlaceholder => '請輸入密碼';

  @override
  String get authDisplayNameLabel => '顯示名稱';

  @override
  String get authDisplayNamePlaceholder => '您的暱稱';

  @override
  String get authRegisterPasswordPlaceholder => '至少 8 位，含大小寫英文與數字';

  @override
  String get authTogglePassword => '切換密碼顯示';

  @override
  String get authTurnstileAria => 'Cloudflare Turnstile 真人驗證';

  @override
  String get authLoginButton => '登入';

  @override
  String get authLoggingIn => '登入中…';

  @override
  String get authPasskeyButton => '使用 Passkey 登入';

  @override
  String get authAppleButton => '使用 Apple 登入';

  @override
  String get offlineDraftsTitle => '離線草稿';

  @override
  String get offlineDraftsEmpty => '目前沒有離線草稿。';

  @override
  String get offlineDraftsOnline => '已連線';

  @override
  String get offlineDraftsOffline => '離線中';

  @override
  String get offlineDraftsNotPostedYet => '尚未入帳';

  @override
  String get offlineDraftsSavedHint => '已儲存為離線草稿 — 尚未入帳。稍後請前往「離線草稿」確認。';

  @override
  String offlineDraftsSavedAt(Object time) {
    return '儲存於 $time';
  }

  @override
  String offlineDraftsPhotoPending(Object count) {
    return '另有 $count 張照片待補上傳';
  }

  @override
  String get offlineDraftsSubmit => '送出';

  @override
  String get offlineDraftsDiscardTitle => '捨棄這筆草稿？';

  @override
  String get offlineDraftsDiscardHint => '捨棄後無法復原，且不會計入任何帳目。';

  @override
  String offlineDraftsPendingHint(Object count) {
    return '有 $count 筆草稿等待確認。草稿不會自動入帳，請確認後再送出。';
  }

  @override
  String get offlineDraftsSubmitAll => '全部送出';

  @override
  String offlineDraftsSubmitAllHint(Object count) {
    return '將送出 $count 筆草稿。送出後才會計入帳目。';
  }

  @override
  String get offlineDraftsConfirmSubmitAll => '確認送出全部草稿？';

  @override
  String get offlineDraftsSynced => '已入帳';

  @override
  String offlineDraftsSyncedCount(Object count) {
    return '已入帳 $count 筆';
  }

  @override
  String offlineDraftsFailedCount(Object count) {
    return '$count 筆送出失敗，請手動處理';
  }

  @override
  String get authPasskeyVerifying => 'Passkey 驗證中…';

  @override
  String get authGoogleButton => '使用 Google 登入';

  @override
  String get authGoogleVerifying => 'Google 驗證中…';

  @override
  String get authRegisterSubmit => '立即註冊';

  @override
  String get authRegistering => '註冊中…';

  @override
  String get authErrorsTurnstileRequired => '請先完成真人驗證';

  @override
  String get authErrorsLoginFailed => '登入失敗';

  @override
  String get authErrorsRegisterFailed => '註冊失敗';

  @override
  String get authErrorsGoogleNotConfigured => 'Google 登入尚未設定完成';

  @override
  String get authErrorsGoogleComponentNotLoaded => 'Google 登入元件尚未載入';

  @override
  String get authErrorsGoogleStateFailed => '無法建立 Google 登入狀態';

  @override
  String get authErrorsGoogleNoCode => '未收到 Google 授權碼';

  @override
  String get authErrorsGoogleFailed => 'Google 登入失敗';

  @override
  String get authErrorsGoogleCancelled => 'Google 登入已取消';

  @override
  String get authErrorsPasskeyUnsupported => '此瀏覽器不支援 Passkey';

  @override
  String get authErrorsPasskeyChallengeFailed => '無法建立 Passkey 登入挑戰';

  @override
  String get authErrorsPasskeyFailed => 'Passkey 登入失敗';

  @override
  String get settingsTitle => '設定';

  @override
  String get settingsLanguageTitle => '語言';

  @override
  String get settingsLanguageDescription => '選擇介面與通知（Email）使用的語言。';

  @override
  String get settingsLanguageSaved => '語言偏好已更新';

  @override
  String get settingsAccountTitle => '帳號設定';

  @override
  String get settingsAccountProfileInfo => '帳號資訊';

  @override
  String get settingsAccountEmail => '電子郵件';

  @override
  String get settingsAccountDisplayName => '顯示名稱';

  @override
  String get settingsAccountEditDisplayName => '修改顯示名稱';

  @override
  String get settingsAccountUpdateName => '更新名稱';

  @override
  String get settingsAccountSaving => '儲存中...';

  @override
  String get settingsAccountSetLocalPassword => '設定本機密碼';

  @override
  String get settingsAccountChangePassword => '修改密碼';

  @override
  String get settingsAccountOauthOnlyPasswordHelp =>
      '目前帳號僅支援第三方登入。設定本機密碼後，即可使用電子信箱與密碼登入。';

  @override
  String get settingsAccountCurrentPassword => '目前密碼';

  @override
  String get settingsAccountNewPassword => '新密碼';

  @override
  String get settingsAccountConfirmNewPassword => '確認新密碼';

  @override
  String get settingsAccountPasswordPlaceholder => '至少8碼，含大小寫英文、數字、特殊符號';

  @override
  String get settingsAccountUpdating => '更新中...';

  @override
  String get settingsAccountSetPassword => '設定密碼';

  @override
  String get settingsAccountUpdatePassword => '更新密碼';

  @override
  String get settingsAccountThemeTitle => '顯示主題';

  @override
  String get settingsAccountThemeSystem => '跟隨系統';

  @override
  String get settingsAccountThemeLight => '淺色模式';

  @override
  String get settingsAccountThemeDark => '深色模式';

  @override
  String get settingsAccountDefaultCurrency => '預設貨幣';

  @override
  String get settingsAccountCurrencyCode => '幣別代碼';

  @override
  String get settingsAccountUpdateDefaultCurrency => '更新預設貨幣';

  @override
  String get settingsAccountPasskeyTitle => 'Passkey 管理';

  @override
  String get settingsAccountNoPasskeys => '尚未註冊任何 Passkey';

  @override
  String get settingsAccountAddPasskey => '+ 新增 Passkey';

  @override
  String get settingsAccountReauthPasskeyHint =>
      '為了安全，新增登入方式之前，請先用現有的 Passkey 確認是你本人。';

  @override
  String get settingsAccountReauthConfirm => '用 Passkey 確認';

  @override
  String get settingsAccountReauthConfirmed => '已確認是你本人，請在五分鐘內按下面的按鈕繼續。';

  @override
  String get settingsAccountReauthCreatePasskey => '建立新的 Passkey';

  @override
  String get settingsAccountReauthLoginHint => '為了安全，請重新登入，五分鐘內再操作一次。登入後會回到這裡。';

  @override
  String get settingsAccountReauthRelogin => '重新登入';

  @override
  String get settingsAccountReauthFailed => '沒有完成確認，請再試一次，或改用重新登入。';

  @override
  String get settingsAccountGoogleTitle => 'Google 綁定';

  @override
  String get settingsAccountStatusPrefix => '目前狀態：';

  @override
  String get settingsAccountLinkedGoogle => '已綁定 Google 帳號';

  @override
  String get settingsAccountNotLinkedGoogle => '尚未綁定 Google 帳號';

  @override
  String get settingsAccountGoogleSwitchHint =>
      '要換成另一個 Google 帳號時，請先解除綁定。解除前要有 Passkey，才能繼續登入。';

  @override
  String get settingsAccountGoogleUnavailable => '這個網站還沒有設定 Google 登入，目前無法綁定。';

  @override
  String get settingsAccountLinkGoogle => '綁定 Google 帳號';

  @override
  String get settingsAccountUnlink => '解除綁定';

  @override
  String get settingsAccountSessionsTitle => '目前登入裝置';

  @override
  String get settingsAccountRefresh => '重新整理';

  @override
  String get settingsAccountDeviceName => '裝置名稱';

  @override
  String get settingsAccountLoginTime => '登入時間';

  @override
  String get settingsAccountLoginIp => '登入 IP';

  @override
  String get settingsAccountActions => '操作';

  @override
  String get settingsAccountUnknownDevice => '未知裝置';

  @override
  String get settingsAccountCurrentDeviceSuffix => '（目前裝置）';

  @override
  String get settingsAccountSignOut => '登出';

  @override
  String get settingsAccountNoSessions => '尚無登入裝置紀錄';

  @override
  String get settingsAccountAuditTitle => '登入稽核紀錄';

  @override
  String get settingsAccountCountry => '國家';

  @override
  String get settingsAccountMethod => '方式';

  @override
  String get settingsAccountDevice => '裝置';

  @override
  String get settingsAccountAdminLogin => '管理員登入';

  @override
  String get settingsAccountYes => '是';

  @override
  String get settingsAccountNo => '否';

  @override
  String get settingsAccountDeleteTitle => '刪除帳號';

  @override
  String get settingsAccountDeleteDescription =>
      '刪除帳號後，您的交易、帳戶、股票、Passkey 與設定資料都會永久移除，且無法復原。';

  @override
  String get settingsAccountDeleteButton => '刪除我的帳號';

  @override
  String get settingsAccountDeleteModalTitle => '確認刪除帳號';

  @override
  String get settingsAccountDeleteModalWarning =>
      '此操作將永久刪除您的帳號與所有資料（交易、帳戶、股票、Passkey 與設定），且無法復原。';

  @override
  String get settingsAccountDeletePasswordLabel => '請輸入密碼以確認刪除';

  @override
  String settingsAccountDeleteEmailLabel(Object email) {
    return '請輸入您的帳號電子信箱「$email」以確認刪除';
  }

  @override
  String get settingsAccountDeleting => '刪除中…';

  @override
  String get settingsAccountDeletePermanently => '永久刪除帳號';

  @override
  String get settingsAccountMessagesCurrentPasswordRequired => '請輸入目前密碼';

  @override
  String get settingsAccountMessagesNewPasswordRequired => '請輸入新密碼';

  @override
  String get settingsAccountMessagesPasswordTooShort => '新密碼長度至少 8 字元';

  @override
  String get settingsAccountMessagesPasswordComplexity =>
      '新密碼需包含大寫字母、小寫字母、數字與特殊符號';

  @override
  String get settingsAccountMessagesConfirmPasswordMismatch => '兩次輸入的新密碼不一致';

  @override
  String get settingsAccountMessagesLocalPasswordSet => '密碼已設定，現在可使用密碼登入';

  @override
  String get settingsAccountMessagesPasswordUpdated => '密碼已更新';

  @override
  String get settingsAccountMessagesPasswordUpdateFailed => '更新密碼失敗';

  @override
  String get settingsAccountMessagesDisplayNameRequired => '顯示名稱不可空白';

  @override
  String get settingsAccountMessagesDisplayNameUpdated => '顯示名稱已更新';

  @override
  String get settingsAccountMessagesUpdateFailed => '更新失敗';

  @override
  String get settingsAccountMessagesDeletePasskeyConfirm => '確定要刪除此 Passkey 嗎？';

  @override
  String get settingsAccountMessagesCurrencyInvalid => '幣別格式需為 3 碼英文字母';

  @override
  String get settingsAccountMessagesCurrencyUpdated => '預設貨幣已更新';

  @override
  String get settingsAccountMessagesCurrencyUpdateFailed => '更新預設貨幣失敗';

  @override
  String get settingsAccountMessagesSessionLoggedOut => '已登出該裝置';

  @override
  String get settingsAccountMessagesSessionLogoutFailed => '登出裝置失敗';

  @override
  String get settingsAccountMessagesPasskeyUnsupported => '此瀏覽器不支援 Passkey';

  @override
  String get settingsAccountMessagesAndroidDevice => 'Android 裝置';

  @override
  String get settingsAccountMessagesComputerDevice => '電腦';

  @override
  String get settingsAccountMessagesPasskeyRegisterFailed => 'Passkey 註冊失敗';

  @override
  String get settingsAccountMessagesGoogleLinked => 'Google 帳號已綁定';

  @override
  String get settingsAccountMessagesGoogleLinkFailed => 'Google 綁定失敗';

  @override
  String get settingsAccountMessagesGoogleUnlinked => 'Google 帳號已解除綁定';

  @override
  String get settingsAccountMessagesGoogleUnlinkFailed => 'Google 解除綁定失敗';

  @override
  String get settingsAccountMessagesDeletePasswordRequired => '請輸入密碼以確認刪除';

  @override
  String get settingsAccountMessagesDeleteEmailMismatch => '請輸入正確的帳號電子信箱以確認刪除';

  @override
  String get settingsAccountMessagesDeleteFailed => '刪除帳號失敗';

  @override
  String get dashboardTitle => '儀表板';

  @override
  String dashboardSubtitle(Object month) {
    return '$month 的收支摘要、分類分布與最近交易。';
  }

  @override
  String get dashboardUncategorized => '未分類';

  @override
  String get dashboardKpiTotalIncome => '總收入';

  @override
  String get dashboardKpiTotalExpense => '總支出';

  @override
  String get dashboardKpiNet => '淨額';

  @override
  String get dashboardKpiTodayExpense => '今日支出';

  @override
  String get dashboardKpiBankAccounts => '銀行帳戶';

  @override
  String get dashboardKpiStockMarketValue => '股票總市值';

  @override
  String get dashboardOverviewTitle => '本月收支概覽';

  @override
  String get dashboardOverviewBalance => '本月結餘';

  @override
  String get dashboardOverviewDeficit => '本月赤字';

  @override
  String get dashboardOverviewIncome => '收入';

  @override
  String get dashboardOverviewExpense => '支出';

  @override
  String get dashboardOverviewNet => '淨額';

  @override
  String get dashboardRatioTitle => '收支比例';

  @override
  String get dashboardRatioIncomeShare => '收入佔比';

  @override
  String get dashboardRatioExpenseShare => '支出佔比';

  @override
  String get dashboardSectionsExpenseCategories => '支出分類';

  @override
  String get dashboardSectionsIncomeCategories => '收入分類';

  @override
  String get dashboardSectionsRecentTransactions => '最近交易';

  @override
  String dashboardSectionsRecentCount(Object count) {
    return '最近 $count 筆';
  }

  @override
  String get dashboardEmptyNoExpense => '本月尚無支出資料';

  @override
  String get dashboardEmptyNoIncome => '本月尚無收入資料';

  @override
  String get dashboardEmptyNoTransactions => '本月尚無交易資料';

  @override
  String get dashboardTableDate => '日期';

  @override
  String get dashboardTableCategory => '分類';

  @override
  String get dashboardTableNote => '備註';

  @override
  String get dashboardTableAmount => '金額';

  @override
  String get dashboardFiltersPreviousMonth => '上一月';

  @override
  String get dashboardFiltersNextMonth => '下一月';

  @override
  String get dashboardFiltersCurrentMonth => '本月';

  @override
  String get publicCommonBackHome => '返回首頁';

  @override
  String get publicCommonPrivacy => '隱私權政策';

  @override
  String get publicCommonTerms => '服務條款';

  @override
  String get publicCommonApiCredits => 'API 使用與授權';

  @override
  String publicCommonLastUpdated(Object date) {
    return '最後更新日期：$date';
  }

  @override
  String get publicCommonMetadataTitle => 'AssetPilot - 個人財務指揮中心';

  @override
  String get publicCommonMetadataDescription =>
      '自架、加密的個人財務管理工具，整合記帳、預算、台股投資與報表分析。';

  @override
  String get publicCommonDatesApiCredits => '2026 年 12 月 24 日';

  @override
  String get publicCommonDatesPrivacy => '2026 年 12 月 24 日';

  @override
  String get publicCommonDatesTerms => '2026 年 12 月 24 日';

  @override
  String get publicHomeTagline => '個人資產管理';

  @override
  String get publicHomeLogin => '立即登入';

  @override
  String get publicHomeBadge => '自架部署 · AGPL v3 開源';

  @override
  String get publicHomeHeadline1 => '錢花在哪裡，';

  @override
  String get publicHomeHeadline2 => '翻開就知道。';

  @override
  String get publicHomeLeadBefore => '把日常收支、每月預算和持股放進同一本帳。';

  @override
  String get publicHomeLeadStrong => '資料保存在自己的伺服器';

  @override
  String get publicHomeLeadAfter => '，需要時也能匯出。';

  @override
  String get publicHomeStartUsing => '開始使用';

  @override
  String get publicHomeCreateFirst => '查看自架步驟';

  @override
  String get publicHomeChipsOpenSource => '開源 AGPL v3';

  @override
  String get publicHomeChipsEncrypted => '支援照片與備份加密';

  @override
  String get publicHomeChipsNoCloudLock => '不綁外部雲端';

  @override
  String get publicHomeChipsDocker => 'Docker Compose 部署';

  @override
  String get publicHomeChipsOpenapi => 'OpenAPI 3.2';

  @override
  String get publicHomeStatsModulesValue => '6+';

  @override
  String get publicHomeStatsModulesLabel => '核心模組';

  @override
  String get publicHomeStatsModulesSublabel => '記帳、股票、報表、治理';

  @override
  String get publicHomeStatsEncryptionValue => 'AES-256-GCM';

  @override
  String get publicHomeStatsEncryptionLabel => '加密範圍';

  @override
  String get publicHomeStatsEncryptionSublabel => '加密備份、搬遷檔與選用的照片加密';

  @override
  String get publicHomeStatsStockSourceValue => 'TWSE／TPEx';

  @override
  String get publicHomeStatsStockSourceLabel => '臺股資料來源';

  @override
  String get publicHomeStatsStockSourceSublabel => '上市櫃股價與除權息資料';

  @override
  String get publicHomeStatsPrecisionValue => 'FIFO';

  @override
  String get publicHomeStatsPrecisionLabel => '精度計算';

  @override
  String get publicHomeStatsPrecisionSublabel => 'decimal.js 逐筆損益';

  @override
  String get publicHomePreLoginNote => '整理收支、追蹤投資，也能自行備份和搬移資料。';

  @override
  String get publicHomeWhyLabel => 'AssetPilot 功能概要';

  @override
  String get publicHomeWhyTitle => '這本帳能做什麼？';

  @override
  String get publicHomeWhyDescription => '從一筆午餐費到整個月的預算，選一項看看怎麼記。';

  @override
  String get publicHomePillarsFinanceTitle => '收支與預算管理';

  @override
  String get publicHomePillarsFinanceTag => '記帳核心';

  @override
  String get publicHomePillarsFinanceItemsOne => '多帳戶餘額追蹤與跨帳戶轉帳';

  @override
  String get publicHomePillarsFinanceItemsTwo => '月度與分類預算進度條控管';

  @override
  String get publicHomePillarsFinanceItemsThree => '固定收支自動產生交易';

  @override
  String get publicHomePillarsFinanceItemsFour => '批次調整分類、日期與刪除';

  @override
  String get publicHomePillarsStocksTitle => '台股投資追蹤';

  @override
  String get publicHomePillarsStocksTag => '股票模組';

  @override
  String get publicHomePillarsStocksItemsOne => '查詢上市櫃股價及除權息資料';

  @override
  String get publicHomePillarsStocksItemsTwo => 'FIFO 全精度實現損益計算';

  @override
  String get publicHomePillarsStocksItemsThree => '股利紀錄與帳戶入款追蹤';

  @override
  String get publicHomePillarsStocksItemsFour => '定期定額與下市標記管理';

  @override
  String get publicHomePillarsSecurityTitle => '登入、備份與資料管理';

  @override
  String get publicHomePillarsSecurityTag => '治理能力';

  @override
  String get publicHomePillarsSecurityItemsOne => '提供加密備份及搬遷，照片加密可由部署者啟用';

  @override
  String get publicHomePillarsSecurityItemsTwo => 'Passkey 與 Google 登入';

  @override
  String get publicHomePillarsSecurityItemsThree => '匯出匯入、備份還原與稽核日誌';

  @override
  String get publicHomePillarsSecurityItemsFour => '請求速率限制、內容安全政策與匯出防護';

  @override
  String get publicHomePillarsSelfHostedTitle => '在自己的伺服器架設';

  @override
  String get publicHomePillarsSelfHostedTag => '自架部署';

  @override
  String get publicHomePillarsSelfHostedItemsOne =>
      '使用 Docker Compose 啟動 PostgreSQL 與應用服務';

  @override
  String get publicHomePillarsSelfHostedItemsTwo => '支援 amd64 與 arm64';

  @override
  String get publicHomePillarsSelfHostedItemsThree => 'OpenAPI 3.2 契約文件';

  @override
  String get publicHomePillarsSelfHostedItemsFour => '支援自有網域與 HTTPS 反向代理';

  @override
  String get publicHomeQuickStartTitle => '在自己的伺服器部署';

  @override
  String get publicHomeQuickStartDescription =>
      'Docker Compose 會啟動 AssetPilot 和 PostgreSQL。設定實際 HTTPS 網址與反向代理後，從日誌取得一次性初始化憑證，再前往該網址的 /setup 建立管理員 Passkey。';

  @override
  String get publicHomeTechTitle => '技術規格與資料來源';

  @override
  String get publicHomeTechDescription =>
      '清楚列出主要技術、外部資料來源與授權資訊，讓使用者在開始使用前就能掌握服務如何運作。';

  @override
  String get publicHomeFooter => 'AssetPilot 採用 GNU AGPL v3 授權。';

  @override
  String get publicApiCreditsPageTitle => 'API 使用與授權';

  @override
  String get publicApiCreditsPageMetadataTitle => 'API 使用與授權 — AssetPilot';

  @override
  String get publicApiCreditsPageBadge => '外部 API 透明揭露';

  @override
  String get publicApiCreditsPageDescription =>
      '這裡列出主要的外部資料來源、登入服務、寄信通道與備份服務。完整的資料用途與其他選用整合請參閱隱私權政策。';

  @override
  String get publicApiCreditsPageStatsExternalServices => '外部服務';

  @override
  String get publicApiCreditsPageStatsAttributionRequired => '需標示來源';

  @override
  String get publicApiCreditsPageServiceKindsData => '資料查詢';

  @override
  String get publicApiCreditsPageServiceKindsAuth => '身份驗證';

  @override
  String get publicApiCreditsPageServiceKindsEmail => 'Email 通道';

  @override
  String get publicApiCreditsPageServiceKindsBackup => '雲端備份';

  @override
  String get publicApiCreditsPageTransparencyTitle => '資料透明度';

  @override
  String get publicApiCreditsPageTransparencyText =>
      '不同功能會送出完成該功能所需的資料。以下說明各項傳輸的時機與範圍。';

  @override
  String get publicApiCreditsPageMinNecessary => '最小必要資料原則';

  @override
  String get publicApiCreditsPageUsageNotesFxTitle => '匯率同步';

  @override
  String get publicApiCreditsPageUsageNotesFxText => '只查詢公開匯率資料，不會送出個人財務明細。';

  @override
  String get publicApiCreditsPageUsageNotesStockTitle => '股票資料';

  @override
  String get publicApiCreditsPageUsageNotesStockText =>
      '僅帶股票代號與市場資料，不包含帳戶、持股成本或交易紀錄。';

  @override
  String get publicApiCreditsPageUsageNotesAuditTitle => '登入稽核';

  @override
  String get publicApiCreditsPageUsageNotesAuditText =>
      '登入稽核可能將來源 IP 送至 IPinfo 查詢國家或地區。';

  @override
  String get publicApiCreditsPageUsageNotesLoginTitle => '第三方登入';

  @override
  String get publicApiCreditsPageUsageNotesLoginText =>
      '登入或綁定帳號時會與 Google 交換驗證資料。';

  @override
  String get publicApiCreditsPageUsageNotesBackupTitle => '雲端備份';

  @override
  String get publicApiCreditsPageUsageNotesBackupText =>
      '管理員使用備份上傳功能時，MEGA S4 會收到已加密的 .apb 備份。';

  @override
  String get publicApiCreditsPageServiceListTitle => '外部服務清單';

  @override
  String publicApiCreditsPageServiceSummary(Object total) {
    return '此清單共 $total 項。服務方案與授權條款請查閱各官方網站。';
  }

  @override
  String get publicApiCreditsPageOfficialSite => '官方網站';

  @override
  String get publicAppCallbackReturningTitle => '正在返回 AssetPilot App...';

  @override
  String get publicAppCallbackReturningBody =>
      '如果沒有自動返回，請確認已安裝最新版 AssetPilot App。';

  @override
  String get publicAppCallbackPasskeyTitle => 'AssetPilot Passkey 登入';

  @override
  String get publicAppCallbackPasskeyStarting => '正在啟動 Passkey 登入...';

  @override
  String get publicAppCallbackPasskeyUnsupported => '此瀏覽器不支援 Passkey';

  @override
  String get publicAppCallbackPasskeyChallengeFailed => '無法建立 Passkey 登入挑戰';

  @override
  String get publicAppCallbackPasskeyVerify => '請完成裝置上的 Passkey 驗證...';

  @override
  String get publicAppCallbackPasskeyLoginFailed => 'Passkey 登入失敗';

  @override
  String get publicAppCallbackReturningApp => '正在返回 App...';

  @override
  String get publicAppCallbackAppTicketFailed => '無法建立 App 登入憑證';

  @override
  String get featuresCommonActions => '操作';

  @override
  String get featuresCommonAccount => '帳戶';

  @override
  String get featuresCommonAmount => '金額';

  @override
  String get featuresCommonDate => '日期';

  @override
  String get featuresCommonEndDate => '結束';

  @override
  String get featuresCommonNote => '備註';

  @override
  String get featuresCommonStartDate => '起始';

  @override
  String get featuresCommonStatus => '狀態';

  @override
  String get featuresCommonStock => '股票';

  @override
  String get featuresCommonType => '類型';

  @override
  String get featuresCommonName => '名稱';

  @override
  String get featuresCommonCurrency => '幣別';

  @override
  String get featuresCommonExchangeRate => '匯率';

  @override
  String get featuresCommonIncome => '收入';

  @override
  String get featuresCommonExpense => '支出';

  @override
  String get featuresCommonUncategorized => '未分類';

  @override
  String get featuresCommonUnspecified => '未指定';

  @override
  String get featuresCommonAutoCalculate => '自動計算';

  @override
  String get featuresCommonExcludeFromStats => '不計入統計';

  @override
  String get featuresCommonTopLevelCategory => '— 頂層分類 —';

  @override
  String get featuresCommonNotRecorded => '—';

  @override
  String get featuresCategoriesTitle => '分類管理';

  @override
  String get featuresCategoriesExpenseTab => '支出分類';

  @override
  String get featuresCategoriesIncomeTab => '收入分類';

  @override
  String get featuresCategoriesAddCategory => '新增分類';

  @override
  String get featuresCategoriesEditCategory => '編輯分類';

  @override
  String get featuresCategoriesNewCategory => '新增分類';

  @override
  String get featuresCategoriesNameLabel => '名稱 *';

  @override
  String get featuresCategoriesTypeLabel => '類型';

  @override
  String get featuresCategoriesParentLabel => '父分類';

  @override
  String get featuresCategoriesColorLabel => '顏色';

  @override
  String get featuresCategoriesExpense => '支出';

  @override
  String get featuresCategoriesIncome => '收入';

  @override
  String get featuresCategoriesDeleteMessage => '確定要刪除此分類嗎？其子分類也將一併刪除。';

  @override
  String get featuresCategoriesMessagesNameRequired => '請輸入分類名稱';

  @override
  String get featuresCategoriesMessagesDeleteFailed => '刪除失敗';

  @override
  String get featuresBudgetTitle => '預算管理';

  @override
  String featuresBudgetMonthLabel(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String get featuresBudgetTotalBudget => '本月總預算';

  @override
  String get featuresBudgetSpent => '已使用';

  @override
  String get featuresBudgetAddBudget => '新增預算';

  @override
  String get featuresBudgetEditBudget => '編輯預算';

  @override
  String get featuresBudgetNewBudget => '新增預算';

  @override
  String get featuresBudgetCategoryLabel => '分類（留空為總預算）';

  @override
  String get featuresBudgetTotalBudgetOption => '— 總預算 —';

  @override
  String get featuresBudgetAmountLabel => '預算金額 *';

  @override
  String get featuresBudgetTotalBudgetName => '（總預算）';

  @override
  String get featuresBudgetOverBudget => '超出預算';

  @override
  String get featuresBudgetDeleteMessage => '確定要刪除此預算設定嗎？';

  @override
  String get featuresBudgetMessagesAmountRequired => '請輸入有效預算金額';

  @override
  String get featuresReportsTitle => '統計報表';

  @override
  String get featuresReportsTabsCategory => '分類統計';

  @override
  String get featuresReportsTabsTrend => '趨勢分析';

  @override
  String get featuresReportsTabsDaily => '每日消費';

  @override
  String get featuresReportsTabsHeatmap => '收支熱力圖';

  @override
  String get featuresReportsPeriodsThisMonth => '本月';

  @override
  String get featuresReportsPeriodsLastMonth => '上月';

  @override
  String get featuresReportsPeriodsLast3 => '近3個月';

  @override
  String get featuresReportsPeriodsLast6 => '近6個月';

  @override
  String get featuresReportsPeriodsThisYear => '今年';

  @override
  String get featuresReportsPeriodsCustom => '自訂';

  @override
  String get featuresReportsPeriodLabel => '期間';

  @override
  String get featuresReportsStart => '開始';

  @override
  String get featuresReportsEnd => '結束';

  @override
  String get featuresReportsCurrentTotal => '本期合計';

  @override
  String get featuresReportsComparedPrevious => '相較前期';

  @override
  String featuresReportsPreviousNoData(Object delta) {
    return '$delta，前期無資料';
  }

  @override
  String featuresReportsCompareWithRate(Object delta, Object rate) {
    return '$delta ($rate%)';
  }

  @override
  String featuresReportsDetailTitle(Object type) {
    return '$type明細';
  }

  @override
  String featuresReportsTotal(Object amount) {
    return '合計：$amount';
  }

  @override
  String get featuresReportsSelectedCategory => '已選取分類：';

  @override
  String featuresReportsSelectedCategoryAmount(Object amount) {
    return '，金額 $amount';
  }

  @override
  String get featuresReportsViewTransactions => '查看對應交易';

  @override
  String get featuresRecurringTitle => '固定收支';

  @override
  String get featuresRecurringAdd => '新增固定收支';

  @override
  String get featuresRecurringEdit => '編輯固定收支';

  @override
  String get featuresRecurringCreate => '新增固定收支';

  @override
  String get featuresRecurringAmountLabel => '金額 *';

  @override
  String get featuresRecurringFxFeeLabel => '海外手續費（TWD）';

  @override
  String get featuresRecurringFxFeePlaceholder => '留空則由系統依卡片費率自動計算';

  @override
  String featuresRecurringFxFeeHint(Object rate, Object suggestion) {
    return '卡片海外手續費率 $rate%$suggestion';
  }

  @override
  String featuresRecurringFxFeeSuggestion(Object amount) {
    return '，建議值 NT\$ $amount';
  }

  @override
  String get featuresRecurringLatestRateLoading => '查詢最新匯率中...';

  @override
  String get featuresRecurringCategory => '分類';

  @override
  String get featuresRecurringFrequency => '頻率';

  @override
  String get featuresRecurringStartDate => '起始日期';

  @override
  String featuresRecurringNextRun(Object date) {
    return '下次執行：$date';
  }

  @override
  String featuresRecurringCategoryLine(Object name) {
    return '分類：$name';
  }

  @override
  String featuresRecurringAccountLine(Object name) {
    return '帳戶：$name';
  }

  @override
  String featuresRecurringFxFeeLine(Object amount) {
    return '海外手續費：NT\$ $amount';
  }

  @override
  String get featuresRecurringDeleteMessage => '確定要刪除此固定收支設定嗎？';

  @override
  String get featuresRecurringCreatingTransfer => '建立中...';

  @override
  String get featuresRecurringConfirmTransfer => '確認轉帳';

  @override
  String get featuresRecurringFrequencyLabelsDaily => '每日';

  @override
  String get featuresRecurringFrequencyLabelsWeekly => '每週';

  @override
  String get featuresRecurringFrequencyLabelsMonthly => '每月';

  @override
  String get featuresRecurringFrequencyLabelsYearly => '每年';

  @override
  String get featuresRecurringMessagesAmountRequired => '請輸入有效金額';

  @override
  String get featuresDataTransferTitle => '資料匯出匯入';

  @override
  String get featuresDataTransferExportStartDate => '匯出起始日';

  @override
  String get featuresDataTransferExportEndDate => '匯出結束日';

  @override
  String featuresDataTransferCsvColumns(Object columns) {
    return '支援 CSV 匯出與匯入。欄位：$columns';
  }

  @override
  String get featuresDataTransferExportCsv => '匯出 CSV';

  @override
  String get featuresDataTransferExportFormat => '匯出格式';

  @override
  String get featuresDataTransferExportFormatCsv => 'CSV（.csv）';

  @override
  String get featuresDataTransferExportFormatXlsx => 'Excel（.xlsx）';

  @override
  String get featuresDataTransferExportXlsx => '匯出 Excel';

  @override
  String get featuresDataTransferExporting => '匯出中...';

  @override
  String get featuresDataTransferChooseCsv => '選擇 CSV 匯入';

  @override
  String get featuresDataTransferImporting => '匯入中...';

  @override
  String featuresDataTransferImported(Object count) {
    return '匯入成功：$count 筆';
  }

  @override
  String featuresDataTransferSkipped(Object count) {
    return '略過（帳本已經有）：$count 筆';
  }

  @override
  String featuresDataTransferErrorCount(Object count) {
    return '錯誤：$count 筆';
  }

  @override
  String featuresDataTransferCreatedCategories(Object items) {
    return '自動建立分類：$items';
  }

  @override
  String featuresDataTransferCreatedAccounts(Object items) {
    return '自動建立帳戶：$items';
  }

  @override
  String get featuresDataTransferWarning => '警告';

  @override
  String get featuresDataTransferError => '錯誤';

  @override
  String featuresDataTransferRowIssue(Object row, Object reason) {
    return '第 $row 列：$reason';
  }

  @override
  String featuresDataTransferMoreIssues(Object count) {
    return '還有 $count 筆，全部顯示';
  }

  @override
  String featuresDataTransferFewerIssues(Object count) {
    return '只顯示前 $count 筆';
  }

  @override
  String get featuresDataTransferModulesAccounts => '帳戶';

  @override
  String get featuresDataTransferModulesTransactions => '交易記錄';

  @override
  String get featuresDataTransferModulesCategories => '分類';

  @override
  String get featuresDataTransferModulesStockTransactions => '股票交易';

  @override
  String get featuresDataTransferModulesStockDividends => '股利紀錄';

  @override
  String get featuresDataTransferMessagesExportSuccess => '匯出成功';

  @override
  String get featuresDataTransferMessagesExportFailed => '匯出失敗';

  @override
  String get featuresDataTransferMessagesEmptyCsv => 'CSV 沒有可匯入資料';

  @override
  String featuresDataTransferMessagesImportComplete(Object name) {
    return '$name 匯入完成';
  }

  @override
  String get featuresDataTransferMessagesImportFailed => '匯入失敗';

  @override
  String get featuresDataTransferMessagesImportNotWritten =>
      '匯入沒有完成，資料都沒有寫入。請稍後再試一次，仍然失敗時請聯絡管理員。';

  @override
  String get featuresDataTransferMessagesImportTooLarge =>
      '檔案太大，資料都沒有寫入。一次最多 10 MB、20,000 筆，請拆成幾個檔案再匯入。';

  @override
  String get featuresDataTransferMessagesImportOffline =>
      '連不上伺服器，不確定有沒有寫入。請確認網路後再匯入同一個檔案，帳本已經有的會自動略過。';

  @override
  String get featuresDataTransferMessagesBundleExportDone => '完整備份下載完成';

  @override
  String get featuresDataTransferMessagesBundleExportFailed => '完整備份下載失敗';

  @override
  String get featuresDataTransferMessagesRestoreDone => '還原完成';

  @override
  String get featuresDataTransferMessagesBundleRestoreFailed => '備份還原失敗';

  @override
  String get featuresDataTransferMessagesDbExportDone => '資料庫備份下載完成';

  @override
  String get featuresDataTransferMessagesDbExportFailed => '資料庫備份失敗';

  @override
  String get featuresDataTransferMessagesDbRestoreDone => '資料庫還原成功，請重新登入。';

  @override
  String get featuresDataTransferMessagesDbRestoreFailed => '資料庫還原失敗';

  @override
  String featuresDataTransferMessagesUploadedTo(Object bucket, Object key) {
    return '已上傳至 $bucket/$key';
  }

  @override
  String get featuresDataTransferMessagesMegaBackupFailed => 'MEGA S4 備份失敗';

  @override
  String get featuresDataTransferMessagesRequireOneField => '請至少填寫一個欄位';

  @override
  String get featuresDataTransferMessagesSaved => '設定已儲存';

  @override
  String get featuresDataTransferMessagesSaveFailed => '設定儲存失敗';

  @override
  String get featuresDataTransferBundleTitle => '完整資料備份（含圖片）';

  @override
  String get featuresDataTransferBundleDescription1 =>
      '一鍵打包下載你個人的記帳資料（交易、帳戶、分類、標籤、發票、預算、固定收支、匯率、股票，以及交易憑證圖片）為單一 ZIP。不包含儲蓄目標、還款計畫、對帳紀錄與報表排程，需要時請管理員備份整個資料庫。';

  @override
  String get featuresDataTransferBundleDescription2 => '上傳同一份 ZIP 即可還原。';

  @override
  String get featuresDataTransferBundleRestorePrefix => '還原採';

  @override
  String get featuresDataTransferBundleMergeMode => '合併方式';

  @override
  String get featuresDataTransferBundleRestoreMiddle => '：已存在的資料會自動略過，只補回缺少的；';

  @override
  String get featuresDataTransferBundleNoOverwrite => '不會刪除或覆蓋你現有的資料';

  @override
  String get featuresDataTransferBundleDownload => '下載完整備份';

  @override
  String get featuresDataTransferBundleDownloading => '打包下載中...';

  @override
  String get featuresDataTransferBundleRestore => '上傳備份還原';

  @override
  String get featuresDataTransferBundleRestoring => '還原中...';

  @override
  String get featuresDataTransferResticTitle => 'Restic 定期備份';

  @override
  String get featuresDataTransferResticConfigurationNeeded =>
      '請在部署環境設定 MEGA S4 專用備份庫與 Restic 密語。';

  @override
  String get featuresDataTransferResticLastResult => '上次執行';

  @override
  String get featuresDataTransferResticLastSuccess => '最近成功快照';

  @override
  String get featuresDataTransferResticNextRun => '下次執行（臺北時間）';

  @override
  String get featuresDataTransferResticNone => '—';

  @override
  String get featuresDataTransferResticStatusQueued => '等待執行';

  @override
  String get featuresDataTransferResticStatusRunning => '備份中';

  @override
  String get featuresDataTransferResticStatusSuccess => '成功';

  @override
  String get featuresDataTransferResticStatusFailed => '失敗';

  @override
  String get featuresDataTransferResticEnabled => '啟用自動備份';

  @override
  String get featuresDataTransferResticInterval => '備份頻率（臺北時間）';

  @override
  String featuresDataTransferResticHours(Object count) {
    return '每 $count 小時';
  }

  @override
  String get featuresDataTransferResticRetention => '保留天數';

  @override
  String get featuresDataTransferResticMinimum => '最低保留份數';

  @override
  String get featuresDataTransferResticSave => '儲存備份條件';

  @override
  String get featuresDataTransferResticSaved => '已儲存備份條件。';

  @override
  String get featuresDataTransferResticStart => '立即備份';

  @override
  String get featuresDataTransferResticEnqueued => '已排入備份。';

  @override
  String featuresDataTransferResticKnownGaps(Object count) {
    return '最近成功的快照有 $count 筆已知歷史缺件，詳情已寫入備份清單。';
  }

  @override
  String get featuresDataTransferResticMaintenanceFailed =>
      '快照已備份，清理或檢查備份庫時發生錯誤。';

  @override
  String get featuresDataTransferResticLoadFailed => '無法取得 Restic 備份狀態。';

  @override
  String get featuresDataTransferResticLoading => '正在載入備份狀態…';

  @override
  String get featuresDataTransferResticRequestFailed => '備份操作失敗，請查看容器日誌。';

  @override
  String get featuresDataTransferResticErrorsDatabase_connection_failed =>
      '無法使用 PostgreSQL 維護連線，請確認 DIRECT_URL 可連線並使用一般連線或 Session pooler。';

  @override
  String get featuresDataTransferResticErrorsDatabase_export_failed =>
      '資料庫匯出失敗，請檢查維護連線及匯出權限。';

  @override
  String get featuresDataTransferResticErrorsApp_data_read_failed =>
      '無法完整讀取應用資料目錄。';

  @override
  String get featuresDataTransferResticErrorsAttachment_missing =>
      '新發現的附件原檔缺失，這次快照未列為成功。';

  @override
  String get featuresDataTransferResticErrorsAttachment_read_failed =>
      '無法讀取附件原檔，請檢查照片儲存設定。';

  @override
  String get featuresDataTransferResticErrorsAttachment_size_changed =>
      '附件大小與資料庫紀錄不符，請確認來源檔案是否在備份期間變更。';

  @override
  String get featuresDataTransferResticErrorsAttachment_decryption_failed =>
      '新發現的照片無法解密，請檢查應用金鑰。';

  @override
  String get featuresDataTransferResticErrorsInvalid_known_gaps =>
      '已知歷史缺件的部署設定格式錯誤。';

  @override
  String get featuresDataTransferResticErrorsRepository_unavailable =>
      '無法完成 MEGA S4 備份庫操作。';

  @override
  String get featuresDataTransferResticErrorsRepository_locked =>
      '備份庫正被其他工作鎖定。';

  @override
  String get featuresDataTransferResticErrorsRepository_credentials_invalid =>
      '備份庫密語不正確。';

  @override
  String get featuresDataTransferResticErrorsRepository_not_initialized =>
      'MEGA S4 的 Restic 備份庫尚未初始化。';

  @override
  String get featuresDataTransferResticErrorsRestic_unavailable =>
      '執行環境缺少 Restic。';

  @override
  String get featuresDataTransferResticErrorsSnapshot_incomplete =>
      'Restic 建立的快照不完整。';

  @override
  String get featuresDataTransferResticErrorsSnapshot_verification_failed =>
      'MEGA S4 上的快照或清單驗證失敗。';

  @override
  String get featuresDataTransferResticErrorsRestore_in_progress =>
      '資料庫正在還原，請等還原完成後再備份。';

  @override
  String get featuresDataTransferDatabaseTitle => '資料庫加密備份／還原';

  @override
  String get featuresDataTransferDatabaseDescription =>
      '整庫備份會輸出為加密的 .apb 檔。還原支援 .apb 和舊版 AssetPilot .sql。';

  @override
  String get featuresDataTransferDatabaseSignInAgain =>
      '為了安全，下載、還原資料庫或更換雲端備份位置以前，要先重新登入。登入後會回到這裡。';

  @override
  String get featuresDataTransferDatabaseDownload => '下載加密備份';

  @override
  String get featuresDataTransferDatabaseDownloading => '下載中...';

  @override
  String get featuresDataTransferDatabaseRestore => '選擇備份還原';

  @override
  String get featuresDataTransferDatabaseRestoring => '還原中...';

  @override
  String get featuresDataTransferDatabasePassphraseLabel => '備份密語';

  @override
  String get featuresDataTransferDatabasePassphraseConfirmation => '再次輸入密語';

  @override
  String get featuresDataTransferDatabasePassphraseHelp =>
      '請使用至少 16 個字元且不超過 1 KiB 的密語。還原時需要原密語，請與備份檔分開保管。';

  @override
  String get featuresDataTransferDatabasePassphraseMismatch => '兩次輸入的密語不一致。';

  @override
  String get featuresDataTransferDatabaseRestoreHelp => '還原會取代目前的資料庫。';

  @override
  String get featuresDataTransferDatabaseLegacyPassphraseHelp =>
      '請設定一組新密語，保護還原前建立的回復副本。';

  @override
  String get featuresDataTransferDatabaseInvalidBackup =>
      '請選擇完整且支援的 AssetPilot .apb 或 .sql 備份檔。';

  @override
  String get featuresDataTransferDatabaseDecryptFailed =>
      '無法解密備份。請確認密語及檔案是否完整。';

  @override
  String get featuresDataTransferDatabaseUploadIncomplete =>
      '備份未完整上傳。請確認檔案及部署的上傳大小限制。';

  @override
  String get featuresDataTransferDatabaseRestoreInProgress =>
      '已有資料庫還原正在執行，請稍後再試。';

  @override
  String get featuresDataTransferDatabaseUploadTooLarge =>
      '備份大小超過上限。SQL 上限為 200 MiB，部署的上傳限制可能更低。';

  @override
  String get featuresDataTransferDatabaseDatabaseTooLarge =>
      '目前資料庫超過可備份的 SQL 大小或陳述式數量上限。';

  @override
  String get featuresDataTransferDatabaseDatabaseResultTooLarge =>
      '資料庫回傳的資料超過讀取緩衝區。請核對 POSTGRES_SYNC_RESULT_BUFFER_BYTES。';

  @override
  String get featuresDataTransferDatabaseTooManyStatements =>
      '備份超過 50 萬條 SQL 陳述式的上限。';

  @override
  String get featuresDataTransferDatabaseSnapshotFailed =>
      '無法建立還原前的加密副本。請檢查備份目錄的權限及可用空間。';

  @override
  String get featuresDataTransferDatabaseRolledBack => '還原失敗，資料庫已回復至還原前的狀態。';

  @override
  String get featuresDataTransferDatabaseRollbackFailed =>
      '無法自動回復。請用還原前的加密副本復原。';

  @override
  String featuresDataTransferDatabaseSnapshotLocation(Object path) {
    return '還原前的加密副本位於 $path。';
  }

  @override
  String get featuresDataTransferMegaTitle => 'MEGA S4 雲端備份';

  @override
  String get featuresDataTransferMegaDescription =>
      '將加密的 PostgreSQL 備份上傳至已設定的 MEGA S4 bucket。';

  @override
  String get featuresDataTransferMegaState => '狀態：';

  @override
  String get featuresDataTransferMegaConfigured => '已設定';

  @override
  String get featuresDataTransferMegaNotConfigured => '尚未完整設定';

  @override
  String get featuresDataTransferMegaBucket => 'Bucket：';

  @override
  String featuresDataTransferMegaMissing(Object items) {
    return '缺少環境變數：$items';
  }

  @override
  String get featuresDataTransferMegaUpload => '上傳加密備份至 MEGA S4';

  @override
  String get featuresDataTransferMegaUploading => '上傳中...';

  @override
  String get featuresDataTransferMegaConfigure => '設定';

  @override
  String get featuresDataTransferMegaCancelConfigure => '取消設定';

  @override
  String get featuresDataTransferMegaFormHelp =>
      '設定寫入伺服器持久化設定檔，立即生效。金鑰欄位請重新輸入，不會預填。';

  @override
  String get featuresDataTransferMegaBucketName => 'Bucket 名稱';

  @override
  String get featuresDataTransferMegaPrefix => 'Prefix（選填）';

  @override
  String get featuresDataTransferMegaEndpoint => 'Endpoint（選填，留空自動推算）';

  @override
  String get featuresDataTransferMegaSaveSettings => '儲存設定';

  @override
  String get featuresAccountsTitle => '帳戶管理';

  @override
  String get featuresAccountsTypeLabelsSecurities => '證券帳戶';

  @override
  String get featuresAccountsTypeLabelsBank => '銀行帳戶';

  @override
  String get featuresAccountsTypeLabelsCredit_card => '信用卡';

  @override
  String get featuresAccountsTypeLabelsCash => '現金';

  @override
  String get featuresAccountsTypeLabelsVirtual_wallet => '電子錢包';

  @override
  String get featuresAccountsTypeLabelsOther => '其他';

  @override
  String get featuresAccountsTotalAssets => '總資產';

  @override
  String get featuresAccountsCreditOutstanding => '信用卡待還總額';

  @override
  String get featuresAccountsAddAccount => '新增帳戶';

  @override
  String get featuresAccountsEditAccount => '編輯帳戶';

  @override
  String get featuresAccountsNewAccount => '新增帳戶';

  @override
  String get featuresAccountsAccountName => '帳戶名稱 *';

  @override
  String get featuresAccountsInitialBalance => '初始餘額';

  @override
  String get featuresAccountsInitialBalanceEdit => '初始餘額 / 目前設定';

  @override
  String get featuresAccountsLinkedBank => '所屬銀行';

  @override
  String get featuresAccountsUngrouped => '不分組';

  @override
  String get featuresAccountsOverseasFeeRate => '海外手續費率（%）';

  @override
  String get featuresAccountsStatementClosingDay => '結帳日（每月幾號，1~31）';

  @override
  String get featuresAccountsStatementClosingDayPlaceholder =>
      '例如 15，留空則不統計本期消費';

  @override
  String get featuresAccountsCardActive => '信用卡啟用';

  @override
  String get featuresAccountsCardActiveHint => '啟用後才能記錄此卡的新消費';

  @override
  String get featuresAccountsCardDisabled => '信用卡已停用';

  @override
  String get featuresAccountsEnableCard => '啟用卡片';

  @override
  String get featuresAccountsDisableCard => '停用卡片';

  @override
  String get featuresAccountsExcludeFromTotal => '不計入總資產';

  @override
  String get featuresAccountsOtherAccounts => '其他帳戶';

  @override
  String featuresAccountsConvertedTotal(Object amount) {
    return '折算總額：$amount';
  }

  @override
  String featuresAccountsLinkedBankLine(Object name) {
    return '關聯銀行：$name';
  }

  @override
  String featuresAccountsOverseasFeeRateLine(Object rate) {
    return '海外手續費率：$rate%';
  }

  @override
  String featuresAccountsClosingDayLine(Object day) {
    return '每月結帳日：$day 號';
  }

  @override
  String featuresAccountsCycleSpending(Object amount) {
    return '本期消費：$amount';
  }

  @override
  String get featuresAccountsLastCycleBill => '上期帳單：';

  @override
  String featuresAccountsBillSpending(Object amount) {
    return '消費 $amount';
  }

  @override
  String featuresAccountsBillPaid(Object amount) {
    return '已繳 $amount';
  }

  @override
  String get featuresAccountsViewCycles => '查看每期明細 ›';

  @override
  String get featuresAccountsRepaymentTitle => '信用卡還款';

  @override
  String get featuresAccountsRepaymentPaymentAccount => '付款帳戶';

  @override
  String get featuresAccountsRepaymentPaymentDate => '還款日期';

  @override
  String get featuresAccountsRepaymentNoLinkedCards =>
      '此付款帳戶目前沒有可還款的信用卡；請確認卡片已設定關聯銀行，且關聯的正是此付款帳戶';

  @override
  String featuresAccountsRepaymentCurrentBalance(Object amount) {
    return '目前餘額：$amount';
  }

  @override
  String get featuresAccountsRepaymentRepaymentAmount => '還款金額';

  @override
  String get featuresAccountsRepaymentConfirm => '確認還款';

  @override
  String get featuresAccountsRepaymentTotalAmount => '還款總金額';

  @override
  String get featuresAccountsRepaymentTotalAmountHint =>
      '以付款帳戶幣別輸入整數，系統依各卡欠款等比例分配';

  @override
  String featuresAccountsRepaymentTotalDebt(Object amount) {
    return '應繳總額：$amount';
  }

  @override
  String get featuresAccountsRepaymentAllocationPreviewTitle => '分配預覽';

  @override
  String get featuresAccountsRepaymentColCard => '卡片';

  @override
  String get featuresAccountsRepaymentColAllocated => '分配金額';

  @override
  String get featuresAccountsRepaymentColBalanceAfter => '還款後餘額';

  @override
  String get featuresAccountsRepaymentPrepaidBadge => '預繳';

  @override
  String featuresAccountsRepaymentPrepaidAmount(Object amount) {
    return '預繳 $amount';
  }

  @override
  String get featuresAccountsRepaymentResultTitle => '還款完成';

  @override
  String get featuresAccountsRepaymentResultDone => '完成';

  @override
  String get featuresAccountsDeleteMessage => '確定要刪除此帳戶嗎？';

  @override
  String get featuresAccountsCyclesTitle => '每期帳單明細';

  @override
  String featuresAccountsCyclesClosingDay(Object name, Object day) {
    return '$name　每月結帳日 $day 號';
  }

  @override
  String get featuresAccountsCyclesHelp =>
      '「繳款」已對應回它所清償的帳單（結帳後下一期繳清的金額算回該期帳單）。';

  @override
  String get featuresAccountsCyclesPeriod => '期間';

  @override
  String get featuresAccountsCyclesSpending => '消費';

  @override
  String get featuresAccountsCyclesPayment => '實際繳款';

  @override
  String get featuresAccountsCyclesCurrent => '本期';

  @override
  String get featuresAccountsFxTitle => '匯率管理';

  @override
  String get featuresAccountsFxAutoUpdate => '自動更新匯率';

  @override
  String get featuresAccountsFxSyncNow => '立即同步';

  @override
  String get featuresAccountsFxSyncing => '同步中...';

  @override
  String featuresAccountsFxLastSynced(Object date) {
    return '上次同步：$date';
  }

  @override
  String get featuresAccountsFxCurrency => '幣別';

  @override
  String get featuresAccountsFxUnitToTwd => '1 單位 = TWD';

  @override
  String get featuresAccountsFxEmpty => '尚未設定任何外幣匯率';

  @override
  String get featuresAccountsFxCurrencyLabel => '幣別（如 USD）';

  @override
  String get featuresAccountsFxRateToTwd => '對 TWD 匯率';

  @override
  String get featuresAccountsFxAddOrUpdate => '新增 / 更新';

  @override
  String get featuresAccountsMessagesNameRequired => '請輸入帳戶名稱';

  @override
  String get featuresAccountsMessagesRepaymentAccountRequired => '請選擇付款帳戶';

  @override
  String get featuresAccountsMessagesRepaymentAmountRequired =>
      '請至少輸入一張信用卡的還款金額';

  @override
  String get featuresAccountsMessagesRepaymentTotalAmountInvalid =>
      '還款總金額須為大於 0 的整數';

  @override
  String featuresAccountsMessagesRepaymentTotalAmountTooSmall(Object min) {
    return '金額過小，至少需 $min 才能讓每張卡都分配到';
  }

  @override
  String get featuresAccountsMessagesCurrencyInvalid => '幣別格式錯誤（需為 3 碼英文字母）';

  @override
  String get featuresAccountsMessagesRateInvalid => '請輸入有效匯率';

  @override
  String get featuresAccountsMessagesSaved => '已儲存';

  @override
  String get featuresAccountsMessagesSaveFailed => '儲存失敗';

  @override
  String get featuresAccountsMessagesDeleteFailed => '刪除失敗';

  @override
  String get featuresAccountsMessagesRatesUpdated => '匯率已更新';

  @override
  String get featuresAccountsMessagesSyncFailed => '同步失敗';

  @override
  String get featuresAccountsMessagesLoadFailed => '載入失敗';

  @override
  String get featuresTransactionsTitle => '交易記錄';

  @override
  String get featuresTransactionsSearchPlaceholder => '搜尋備註...';

  @override
  String get featuresTransactionsAllTypes => '所有類型';

  @override
  String get featuresTransactionsAllAccounts => '所有帳戶';

  @override
  String get featuresTransactionsAllCategories => '所有分類';

  @override
  String get featuresTransactionsTransfer => '轉帳';

  @override
  String get featuresTransactionsFuture => '未來交易';

  @override
  String get featuresTransactionsExcludeTransfer => '排除轉帳';

  @override
  String featuresTransactionsParentAll(Object name) {
    return '$name（全部）';
  }

  @override
  String get featuresTransactionsStartDateTitle => '開始日期';

  @override
  String get featuresTransactionsEndDateTitle => '結束日期';

  @override
  String get featuresTransactionsAdd => '新增交易';

  @override
  String get featuresTransactionsEdit => '編輯交易';

  @override
  String get featuresTransactionsCreate => '新增交易';

  @override
  String get featuresTransactionsAccountTransfer => '帳戶轉帳';

  @override
  String get featuresTransactionsBatchCategory => '批次改分類';

  @override
  String get featuresTransactionsBatchDate => '批次改日期';

  @override
  String featuresTransactionsDeleteSelected(Object count) {
    return '刪除選取 ($count)';
  }

  @override
  String featuresTransactionsBatchLimit(Object count) {
    return '每批最多 $count 筆。可先處理這一批，或取消勾選後重選。';
  }

  @override
  String get featuresTransactionsPageIncome => '當頁收入';

  @override
  String get featuresTransactionsPageExpense => '當頁支出';

  @override
  String get featuresTransactionsPageReportExpense => '當頁分類支出';

  @override
  String featuresTransactionsReportCategoryAmount(Object amount) {
    return '本分類計入 $amount';
  }

  @override
  String get featuresTransactionsPageTotal => '當頁合計';

  @override
  String get featuresTransactionsPageSummaryAria => '當頁交易統計';

  @override
  String get featuresTransactionsEmpty => '尚無符合條件的交易記錄';

  @override
  String featuresTransactionsSource(Object name) {
    return '來源：$name';
  }

  @override
  String get featuresTransactionsFxFee => '國外刷卡手續費';

  @override
  String get featuresTransactionsAiCreated => 'AI 建立';

  @override
  String get featuresTransactionsNoteAiModified => '備註經 AI 修改';

  @override
  String get featuresTransactionsRestoreCreated => '還原建立';

  @override
  String get featuresTransactionsRestoreNote => '還原備註';

  @override
  String get featuresTransactionsViewRepaymentAllocation => '檢視還款分配';

  @override
  String get featuresTransactionsRepaymentSummaryTitle => '還款分配摘要';

  @override
  String get featuresTransactionsRepaymentSummaryTotal => '輸入總金額';

  @override
  String get featuresTransactionsRepaymentSummaryStale => '此摘要已與現況不符';

  @override
  String get featuresTransactionsRepaymentSummaryStatusIntact => '一致';

  @override
  String get featuresTransactionsRepaymentSummaryStatusModified => '已修改';

  @override
  String get featuresTransactionsRepaymentSummaryStatusDeleted => '已刪除';

  @override
  String get featuresTransactionsRestoreCreatedTitle => '還原 AI 建立的交易';

  @override
  String get featuresTransactionsRestoreCreatedMessage =>
      '還原後這筆交易（含連動的轉帳或手續費交易）將被移除，且無法復原。確定要還原嗎？';

  @override
  String get featuresTransactionsRestoreNoteTitle => '還原備註';

  @override
  String get featuresTransactionsRestoreNoteConfirmMessage =>
      '還原後備註將復原為 AI 修改前的內容，且無法復原。確定要還原嗎？';

  @override
  String get featuresTransactionsRestoreNoteCurrentLabel => '目前備註';

  @override
  String get featuresTransactionsRestoreNotePreviewLabel => '還原後備註';

  @override
  String get featuresTransactionsPhotoOne => '照片 1';

  @override
  String featuresTransactionsPhotoCount(Object count) {
    return '照片 $count';
  }

  @override
  String get featuresTransactionsDateRequiredLabel => '日期 *';

  @override
  String get featuresTransactionsAmountRequiredLabel => '金額 *';

  @override
  String featuresTransactionsFxRateLabel(Object currency) {
    return '匯率（1 $currency = ? TWD）';
  }

  @override
  String get featuresTransactionsFxRatePlaceholder => '留空則使用系統匯率';

  @override
  String get featuresTransactionsLatestRateLoading => '查詢最新匯率中...';

  @override
  String get featuresTransactionsFxFeePlaceholder => '留空則由系統依卡片費率自動計算';

  @override
  String featuresTransactionsFxFeeHint(Object rate, Object suggestion) {
    return '卡片海外手續費率 $rate%$suggestion';
  }

  @override
  String featuresTransactionsFxFeeSuggestion(Object amount) {
    return '，建議值 NT\$ $amount';
  }

  @override
  String get featuresTransactionsPhotos => '照片';

  @override
  String get featuresTransactionsLoadingPhotos => '載入照片中...';

  @override
  String get featuresTransactionsTakePhoto => '拍照';

  @override
  String get featuresTransactionsChooseImage => '選擇圖片';

  @override
  String featuresTransactionsPhotoHelp(Object maxMb) {
    return '手機可直接拍照或從相簿選圖。最多 5 張，每張上限 $maxMb MB。';
  }

  @override
  String featuresTransactionsNewPhotos(Object count) {
    return '新增照片 $count';
  }

  @override
  String get featuresTransactionsRemove => '移除';

  @override
  String get featuresTransactionsChoosePhoto => '選擇照片';

  @override
  String get featuresTransactionsTransferOut => '轉出帳戶 *';

  @override
  String get featuresTransactionsTransferIn => '轉入帳戶 *';

  @override
  String get featuresTransactionsSelectPlaceholder => '請選擇';

  @override
  String get featuresTransactionsCreating => '建立中...';

  @override
  String get featuresTransactionsConfirmTransfer => '確認轉帳';

  @override
  String get featuresTransactionsBatchCategoryTitle => '批次變更分類';

  @override
  String get featuresTransactionsBatchDateTitle => '批次變更日期';

  @override
  String get featuresTransactionsNewCategory => '新分類';

  @override
  String get featuresTransactionsNewDate => '新日期';

  @override
  String featuresTransactionsApplyTo(Object count) {
    return '套用到 $count 筆';
  }

  @override
  String get featuresTransactionsDeleteMessage => '確定要刪除這筆交易記錄嗎？此操作無法復原。';

  @override
  String featuresTransactionsBatchDeleteConfirm(Object count) {
    return '確定要刪除選取的 $count 筆交易嗎？';
  }

  @override
  String featuresTransactionsUpdatedWithWarning(Object message) {
    return '交易已更新，但$message';
  }

  @override
  String featuresTransactionsCreatedWithWarning(Object message) {
    return '交易已建立，但$message';
  }

  @override
  String get featuresTransactionsMessagesEditTransferBlocked => '轉帳交易請改用刪除後重建';

  @override
  String get featuresTransactionsMessagesEditFxFeeBlocked =>
      '國外刷卡手續費為自動產生，請編輯對應的國外交易（修改後手續費會自動同步）';

  @override
  String get featuresTransactionsMessagesPhotoUploadFailed => '照片上傳失敗';

  @override
  String get featuresTransactionsMessagesDateRequired => '請選擇日期';

  @override
  String get featuresTransactionsMessagesAmountRequired => '請輸入有效金額';

  @override
  String get featuresTransactionsMessagesTransferAccountsRequired =>
      '請選擇轉出與轉入帳戶';

  @override
  String get featuresTransactionsMessagesTransferSameAccount => '轉出與轉入帳戶不可相同';

  @override
  String get featuresTransactionsTypeLabelsIncome => '收入';

  @override
  String get featuresTransactionsTypeLabelsExpense => '支出';

  @override
  String get featuresTransactionsTypeLabelsTransfer_in => '轉入';

  @override
  String get featuresTransactionsTypeLabelsTransfer_out => '轉出';

  @override
  String get featuresStocksTabsPortfolio => '持股總覽';

  @override
  String get featuresStocksTabsTransactions => '交易紀錄';

  @override
  String get featuresStocksTabsDividends => '股利紀錄';

  @override
  String get featuresStocksTabsRealized => '實現損益';

  @override
  String get featuresStocksTabsSettings => '交易設定';

  @override
  String get featuresStocksCommonStockLabel => '股票';

  @override
  String get featuresStocksCommonMarket => '市場';

  @override
  String get featuresStocksCommonMarketTaiwan => '台股';

  @override
  String get featuresStocksCommonMarketUs => '美股';

  @override
  String get featuresStocksCommonStockRequired => '股票 *';

  @override
  String get featuresStocksCommonStockTypeStock => '股票';

  @override
  String get featuresStocksCommonStockTypeEtf => 'ETF';

  @override
  String get featuresStocksCommonStockTypeWarrant => '權證';

  @override
  String get featuresStocksCommonDate => '日期';

  @override
  String get featuresStocksCommonShares => '股數';

  @override
  String get featuresStocksCommonPrice => '價格';

  @override
  String get featuresStocksCommonTotal => '合計';

  @override
  String get featuresStocksCommonReturnRate => '報酬率';

  @override
  String get featuresStocksCommonOverallReturnRate => '整體報酬率';

  @override
  String get featuresStocksCommonEstimatedPL => '預估損益';

  @override
  String get featuresStocksCommonRealizedPL => '實現損益';

  @override
  String get featuresStocksCommonTotalRealizedPL => '總實現損益';

  @override
  String get featuresStocksCommonYearRealizedPL => '今年實現損益';

  @override
  String get featuresStocksCommonRealizedCount => '已實現筆數';

  @override
  String featuresStocksCommonRecordsCount(Object count) {
    return '$count 筆';
  }

  @override
  String get featuresStocksCommonSellAverage => '賣出均價';

  @override
  String get featuresStocksCommonCostAverage => '成本均價';

  @override
  String get featuresStocksCommonFeeAndTax => '手續費+稅';

  @override
  String get featuresStocksCommonCashDividend => '現金股利';

  @override
  String get featuresStocksCommonStockDividend => '股票股利';

  @override
  String get featuresStocksCommonStockSymbol => '股票代碼 *';

  @override
  String get featuresStocksCommonStockName => '股票名稱';

  @override
  String get featuresStocksCommonSearching => '查詢中...';

  @override
  String get featuresStocksCommonCancelAccounting => '— 不入帳（純股票股利）—';

  @override
  String get featuresStocksCommonAutoCalculate => '自動計算';

  @override
  String get featuresStocksCommonBuy => '買進';

  @override
  String get featuresStocksCommonSell => '賣出';

  @override
  String get featuresStocksPortfolioTitle => '持股總覽';

  @override
  String get featuresStocksPortfolioTotalMarketValue => '股票總市值';

  @override
  String get featuresStocksPortfolioTotalCost => '總投入成本';

  @override
  String get featuresStocksPortfolioTotalDividend => '累計股利';

  @override
  String get featuresStocksPortfolioAddStock => '新增股票';

  @override
  String get featuresStocksPortfolioEditStock => '編輯股票';

  @override
  String get featuresStocksPortfolioNewStock => '新增股票';

  @override
  String get featuresStocksPortfolioUpdatePrices => '更新股價';

  @override
  String get featuresStocksPortfolioBatchUpdate => '批次自動更新';

  @override
  String get featuresStocksPortfolioUpdating => '更新中...';

  @override
  String get featuresStocksPortfolioPriceModalDescription =>
      '台股由 TWSE 查詢，美股由 Yahoo Finance 查詢；查價失敗時不會覆蓋原有價格。';

  @override
  String featuresStocksPortfolioPriceResult(Object updated) {
    return '更新完成：$updated 支成功。';
  }

  @override
  String featuresStocksPortfolioPriceResultWithFailed(
    Object updated,
    Object failed,
  ) {
    return '更新完成：$updated 支成功，$failed 支失敗。';
  }

  @override
  String get featuresStocksPortfolioBrowserQuoteUnavailable =>
      '瀏覽器端無法取得台灣證交所行情資料';

  @override
  String get featuresStocksPortfolioHeldShares => '持有股數';

  @override
  String featuresStocksPortfolioShareUnit(Object count) {
    return '$count 股';
  }

  @override
  String get featuresStocksPortfolioCurrentPrice => '目前股價';

  @override
  String get featuresStocksPortfolioHistoryChart => '歷史 K 線';

  @override
  String get featuresStocksPortfolioIntervalDay => '日';

  @override
  String get featuresStocksPortfolioIntervalWeek => '週';

  @override
  String get featuresStocksPortfolioIntervalMonth => '月';

  @override
  String get featuresStocksPortfolioChartInterval => 'K 線週期';

  @override
  String get featuresStocksPortfolioChartLoading => '載入歷史股價中...';

  @override
  String get featuresStocksPortfolioChartNoData => '此期間沒有歷史股價資料';

  @override
  String get featuresStocksPortfolioChartUnavailable => '歷史股價暫時無法取得，請稍後再試。';

  @override
  String get featuresStocksPortfolioChartOpen => '開盤';

  @override
  String get featuresStocksPortfolioChartHigh => '最高';

  @override
  String get featuresStocksPortfolioChartLow => '最低';

  @override
  String get featuresStocksPortfolioChartClose => '收盤';

  @override
  String get featuresStocksPortfolioChartBuy => '買進';

  @override
  String get featuresStocksPortfolioChartSell => '賣出';

  @override
  String get featuresStocksPortfolioChartRising => '收漲';

  @override
  String get featuresStocksPortfolioChartFalling => '收跌';

  @override
  String get featuresStocksPortfolioMarketValue => '市值';

  @override
  String featuresStocksPortfolioDividendMonths(Object months) {
    return '配息月份：$months';
  }

  @override
  String get featuresStocksPortfolioDividendMonthsEmpty => '尚無配息紀錄';

  @override
  String get featuresStocksPortfolioMessagesSymbolRequired => '請輸入股票代碼';

  @override
  String get featuresStocksTransactionsTitle => '股票交易紀錄';

  @override
  String get featuresStocksTransactionsAddTransaction => '新增交易';

  @override
  String get featuresStocksTransactionsEditTransaction => '編輯交易';

  @override
  String get featuresStocksTransactionsNewTransaction => '新增交易';

  @override
  String get featuresStocksTransactionsTypeLabel => '類型';

  @override
  String get featuresStocksTransactionsDateLabel => '日期 *';

  @override
  String get featuresStocksTransactionsSharesLabel => '股數 *';

  @override
  String get featuresStocksTransactionsPriceLabel => '單價 *';

  @override
  String get featuresStocksTransactionsFeeLabel => '手續費';

  @override
  String get featuresStocksTransactionsTaxLabel => '交易稅';

  @override
  String get featuresStocksTransactionsDeleteMessage => '確定要刪除此交易記錄嗎？';

  @override
  String get featuresStocksTransactionsMessagesStockRequired => '請選擇股票';

  @override
  String get featuresStocksTransactionsMessagesSharesRequired => '請輸入有效股數';

  @override
  String get featuresStocksTransactionsMessagesPriceRequired => '請輸入有效價格';

  @override
  String get featuresStocksTransactionsDayTradeLabel => '現股當沖（稅率減半）';

  @override
  String get featuresStocksTransactionsDayTradeHint =>
      '同一帳戶同日現款買進與現券賣出同種類同數量，賣出證交稅依證交稅條例第 2 條之 2 以 0.15% 計算。';

  @override
  String get featuresStocksTransactionsDayTradeBadge => '當沖';

  @override
  String get featuresStocksDividendsTitle => '股利紀錄';

  @override
  String get featuresStocksDividendsAddDividend => '新增股利';

  @override
  String get featuresStocksDividendsEditDividend => '編輯股利';

  @override
  String get featuresStocksDividendsNewDividend => '新增股利';

  @override
  String get featuresStocksDividendsSyncExDividends => '同步除權息';

  @override
  String get featuresStocksDividendsSyncDescription =>
      '依照您的持股紀錄，自動同步台股 TWSE 與美股 Yahoo Finance 的現金股利資料。';

  @override
  String get featuresStocksDividendsSyncStart => '開始同步';

  @override
  String get featuresStocksDividendsSyncing => '同步中...';

  @override
  String featuresStocksDividendsSyncResult(Object synced, Object skipped) {
    return '新增 $synced 筆，跳過 $skipped 筆。';
  }

  @override
  String featuresStocksDividendsSyncResultWithFailed(
    Object synced,
    Object skipped,
    Object failed,
  ) {
    return '新增 $synced 筆，跳過 $skipped 筆，其中 $failed 筆需要確認。';
  }

  @override
  String get featuresStocksDividendsSyncIssuesTitle => '需要確認的項目';

  @override
  String featuresStocksDividendsSyncIssuesExpand(Object count) {
    return '顯示全部 $count 項';
  }

  @override
  String get featuresStocksDividendsSyncIssuesCollapse => '收合';

  @override
  String get featuresStocksDividendsCashDividendLabel => '現金股利 (NT\$)';

  @override
  String get featuresStocksDividendsStockDividendLabel => '股票股利 (股)';

  @override
  String get featuresStocksDividendsDepositAccount => '入款帳戶';

  @override
  String get featuresStocksDividendsDeleteMessage => '確定要刪除此股利記錄嗎？';

  @override
  String get featuresStocksDividendsMessagesStockRequired => '請選擇股票';

  @override
  String get featuresStocksDividendsMessagesDividendRequired => '請輸入現金股利或股票股利';

  @override
  String get featuresStocksDividendsReinvestLabel => '股利再投資（DRIP）';

  @override
  String get featuresStocksDividendsReinvestHint =>
      '以現金股利再買入同一標的，系統會自動產生一筆買進紀錄並計入 FIFO 成本基礎。';

  @override
  String get featuresStocksDividendsReinvestSharesLabel => '再投資股數';

  @override
  String get featuresStocksDividendsReinvestPriceLabel => '再投資每股價格';

  @override
  String get featuresStocksDividendsReinvestBadge => '再投資';

  @override
  String get featuresStocksRealizedTitle => '實現損益';

  @override
  String get featuresStocksSettingsTitle => '交易設定';

  @override
  String get featuresStocksSettingsFeeTitle => '手續費 / 交易稅設定';

  @override
  String get featuresStocksSettingsFeeRate => '手續費率';

  @override
  String get featuresStocksSettingsFeeDiscount => '折扣 (0~1)';

  @override
  String get featuresStocksSettingsFeeMinLot => '最低手續費（整股）';

  @override
  String get featuresStocksSettingsFeeMinOdd => '最低手續費（零股）';

  @override
  String get featuresStocksSettingsSellTaxRateStock => '賣出稅率（股票）';

  @override
  String get featuresStocksSettingsSellTaxRateEtf => '賣出稅率（ETF）';

  @override
  String get featuresStocksSettingsSellTaxRateWarrant => '賣出稅率（權證）';

  @override
  String get featuresStocksSettingsSellTaxMin => '最低交易稅';

  @override
  String get featuresStocksSettingsSaveSettings => '儲存設定';

  @override
  String get featuresStocksSettingsStockStatusTitle => '股票狀態管理';

  @override
  String get featuresStocksSettingsCurrentPrice => '目前價格';

  @override
  String get featuresStocksSettingsNormalTracking => '正常追蹤';

  @override
  String get featuresStocksSettingsDelisted => '已下市';

  @override
  String get featuresStocksSettingsRestoreTracking => '恢復追蹤';

  @override
  String get featuresStocksSettingsMarkDelisted => '標記下市';

  @override
  String get featuresStocksSettingsRecurringTitle => '股票定期定額';

  @override
  String get featuresStocksSettingsAddRecurringShort => '新增';

  @override
  String get featuresStocksSettingsEditRecurring => '編輯定期定額';

  @override
  String get featuresStocksSettingsNewRecurring => '新增定期定額';

  @override
  String get featuresStocksSettingsRecurringAmountLabel => '金額 (NT\$) *';

  @override
  String get featuresStocksSettingsFrequency => '頻率';

  @override
  String get featuresStocksSettingsStartDate => '起始日期';

  @override
  String get featuresStocksSettingsLastGenerated => '上次產生';

  @override
  String get featuresStocksSettingsLastBought => '上次買進';

  @override
  String get featuresStocksSettingsStopReasonsAccount =>
      '扣款帳戶已經刪除，所以沒有買進。請編輯這個計畫，重新選擇帳戶。';

  @override
  String featuresStocksSettingsStopReasonsWaiting(Object date) {
    return '停在 $date 這一期，還沒有取得股價：可能是連假還沒開市，或暫時連不上資料來源。會自動再試，不用重新設定。';
  }

  @override
  String featuresStocksSettingsStopReasonsAmount(Object date) {
    return '從 $date 這一期起沒有買進：每期金額不夠買一股。請提高金額。';
  }

  @override
  String featuresStocksSettingsStopReasonsSkipped(Object date) {
    return '$date 這一期沒有買進：當天這檔股票沒有成交（例如停牌），或計畫那時是暫停的。不會補買。';
  }

  @override
  String featuresStocksSettingsStopReasonsNoPrice(Object date) {
    return '從 $date 這一期起連續幾期都沒有買進：這檔股票可能停牌、下市或代號有誤，或計畫那時是暫停的。恢復交易後會自動繼續；不想繼續請按暫停。';
  }

  @override
  String get featuresStocksSettingsActive => '啟用中';

  @override
  String get featuresStocksSettingsInactive => '已停用';

  @override
  String get featuresStocksSettingsDeleteRecurringConfirm => '確定要刪除此定期定額設定嗎？';

  @override
  String get featuresStocksSettingsFrequencyLabelsDaily => '每日';

  @override
  String get featuresStocksSettingsFrequencyLabelsWeekly => '每週';

  @override
  String get featuresStocksSettingsFrequencyLabelsMonthly => '每月';

  @override
  String get featuresStocksSettingsFrequencyLabelsYearly => '每年';

  @override
  String get featuresStocksSettingsMessagesSaved => '設定已儲存';

  @override
  String featuresStocksSettingsMessagesSaveFailed(Object message) {
    return '儲存失敗：$message';
  }

  @override
  String get featuresStocksSettingsMessagesStockRequired => '請選擇股票';

  @override
  String get featuresStocksSettingsMessagesAmountRequired => '請輸入有效金額';

  @override
  String featuresStocksSettingsMessagesStockStatusUpdated(
    Object symbol,
    Object status,
  ) {
    return '$symbol 已$status';
  }

  @override
  String get featuresStocksSettingsMessagesRestoredStatus => '恢復為正常追蹤';

  @override
  String get featuresStocksSettingsMessagesDelistedStatus => '標記為下市';

  @override
  String get featuresStocksSettingsMessagesDelistedUpdateFailed => '更新下市狀態失敗';

  @override
  String get notificationsBrand => 'AssetPilot';

  @override
  String get notificationsReportTypeDaily => '每日收支報表';

  @override
  String get notificationsReportTypeWeekly => '每週收支報表';

  @override
  String get notificationsReportTypeMonthly => '每月收支報表';

  @override
  String notificationsSubjectDaily(Object date, Object weekday) {
    return '每日收支報表｜$date（週$weekday）';
  }

  @override
  String notificationsSubjectWeekly(Object start, Object end) {
    return '每週收支報表｜$start ~ $end';
  }

  @override
  String notificationsSubjectMonthly(Object month) {
    return '每月收支報表｜$month';
  }

  @override
  String notificationsHeaderTitleDaily(
    Object name,
    Object date,
    Object weekday,
  ) {
    return '$name，$date（週$weekday）的收支';
  }

  @override
  String notificationsHeaderTitleWeekly(Object name, Object start, Object end) {
    return '$name，$start ~ $end 的收支';
  }

  @override
  String notificationsHeaderTitleMonthly(Object name, Object month) {
    return '$name，$month 月的收支';
  }

  @override
  String notificationsHeaderMetaDaily(Object date, Object sendDate) {
    return '📅 報表日 $date　·　寄送日 $sendDate';
  }

  @override
  String notificationsHeaderMetaWeekly(
    Object start,
    Object end,
    Object sendDate,
  ) {
    return '📅 報表區間 $start ~ $end　·　寄送日 $sendDate';
  }

  @override
  String notificationsHeaderMetaMonthly(Object month, Object sendDate) {
    return '📅 報表月 $month　·　寄送日 $sendDate';
  }

  @override
  String notificationsBannerDaily(
    Object date,
    Object weekday,
    Object sendDate,
  ) {
    return '統計昨日（$date 週$weekday）整日收支，今日（$sendDate）寄出';
  }

  @override
  String notificationsBannerWeekly(Object start, Object end, Object sendDate) {
    return '統計過去 7 日（$start ~ $end，共 7 天）收支，今日（$sendDate）寄出';
  }

  @override
  String notificationsBannerMonthly(
    Object month,
    Object start,
    Object end,
    Object sendDate,
  ) {
    return '統計上月（$month，$start ~ $end）整月收支，本月（$sendDate）寄出';
  }

  @override
  String get notificationsLeadDaily => '昨日';

  @override
  String get notificationsLeadWeekly => '本週';

  @override
  String get notificationsLeadMonthly => '上月';

  @override
  String notificationsKpiIncome(Object lead) {
    return '$lead收入';
  }

  @override
  String notificationsKpiExpense(Object lead) {
    return '$lead支出';
  }

  @override
  String notificationsKpiNet(Object lead) {
    return '$lead淨額';
  }

  @override
  String get notificationsCompareLabelDaily => '對比前日';

  @override
  String get notificationsCompareLabelWeekly => '對比上週';

  @override
  String get notificationsCompareLabelMonthly => '對比上月';

  @override
  String notificationsPeriodLabelDaily(Object date) {
    return '昨日（$date）';
  }

  @override
  String notificationsPeriodLabelWeekly(Object start, Object end) {
    return '過去 7 日（$start ~ $end）';
  }

  @override
  String notificationsPeriodLabelMonthly(Object month) {
    return '上月（$month）';
  }

  @override
  String get notificationsSectionsBalance => '帳戶餘額';

  @override
  String get notificationsSectionsTopCategories => '本月支出 Top 5';

  @override
  String notificationsSectionsTopCategoriesMonthly(Object month) {
    return '$month 月支出 Top 5';
  }

  @override
  String get notificationsSectionsDailyDetail => '每日明細';

  @override
  String notificationsSectionsMonthlyAccrual(Object month) {
    return '本月累計（$month）';
  }

  @override
  String get notificationsSectionsStock => '股票投資';

  @override
  String get notificationsSectionsRecentDaily => '昨日交易';

  @override
  String get notificationsSectionsRecentWeekly => '本週交易';

  @override
  String get notificationsSectionsRecentMonthly => '上月交易';

  @override
  String get notificationsLabelsIncome => '收入';

  @override
  String get notificationsLabelsExpense => '支出';

  @override
  String get notificationsLabelsNet => '淨額';

  @override
  String get notificationsLabelsCost => '總成本';

  @override
  String get notificationsLabelsMarketValue => '市值';

  @override
  String get notificationsLabelsUnrealizedPL => '未實現損益';

  @override
  String get notificationsLabelsReturnRate => '報酬率';

  @override
  String get notificationsLabelsUncategorized => '未分類';

  @override
  String get notificationsTableDate => '日期';

  @override
  String get notificationsEmptyNoAccount => '尚無帳戶';

  @override
  String get notificationsEmptyNoExpense => '尚無支出紀錄';

  @override
  String notificationsEmptyNoTx(Object label) {
    return '$label沒有交易';
  }

  @override
  String notificationsStockInline(Object marketValue, Object pl) {
    return '股票投資：市值 $marketValue，未實現損益 $pl';
  }

  @override
  String get notificationsCtaViewFullReport => '查看完整報表';

  @override
  String get notificationsReminderAltText => '記錄支出提醒';

  @override
  String get notificationsReminderTitle => '記得記錄今天的支出';

  @override
  String notificationsReminderBody(Object name) {
    return '$name，花 10 秒把今天的支出補上，月底比較不會漏帳。';
  }

  @override
  String get notificationsReminderHint => '按下新增支出後，直接輸入：金額 備註 日期（日期可省略）';

  @override
  String get notificationsReminderFallbackName => '你';

  @override
  String get notificationsReminderAddExpense => '新增支出';

  @override
  String get notificationsReminderViewToday => '查看今天紀錄';

  @override
  String get notificationsFallbackUser => '使用者';

  @override
  String get mobileLegacyMessagebde18a20 => '・不計入總資產';

  @override
  String get mobileLegacyNoneCreateAsParent => '（無，作為父分類）';

  @override
  String get mobileLegacyHomeShowsMonthlyIncomeExpensesNetCashFlow =>
      '「首頁」依月份顯示收入、支出、淨額與支出分類圓餅圖，左右切換月份，一眼看懂錢花到哪裡。';

  @override
  String get mobileLegacyPaymentsAreAssignedToTheStatementTheySettle =>
      '「繳款」已對應回它所清償的帳單（結帳後下一期繳清的金額算回該期）。';

  @override
  String get mobileLegacy0NoPayment => '0＝不還';

  @override
  String get mobileLegacyMon => '一';

  @override
  String get mobileLegacyStock => '一般股票';

  @override
  String get mobileLegacyStocks => '一般股票（%）';

  @override
  String get mobileLegacyTue => '二';

  @override
  String get mobileLegacyDepositAccountRequiredForCashDividends =>
      '入款帳戶（含現金股利時必填）';

  @override
  String get mobileLegacyWed => '三';

  @override
  String get mobileLegacyPreviousStatement => '上期帳單 ';

  @override
  String get mobileLegacyNext => '下一步';

  @override
  String get mobileLegacyDelisted => '下市';

  @override
  String get mobileLegacySubcategory => '子分類';

  @override
  String get mobileLegacyDeleted => '已刪除';

  @override
  String get mobileLegacyUpdated => '已更新';

  @override
  String get mobileLegacyLinked => '已綁定';

  @override
  String get mobileLegacyUnlinked => '已解除綁定';

  @override
  String get mobileLegacyTotalRealizedPL => '已實現損益合計';

  @override
  String get mobileLegacyFri => '五';

  @override
  String get mobileLegacyStandardRate01 => '公定 0.1%';

  @override
  String get mobileLegacyStandardRate03 => '公定 0.3%';

  @override
  String get mobileLegacySat => '六';

  @override
  String get mobileLegacyCategoryName => '分類名稱';

  @override
  String get mobileLegacyFeeOptional => '手續費（選填）';

  @override
  String get mobileLegacyLeaveFeeAndTaxBlankToCalculateThem =>
      '手續費／證交稅留空則由後端自動計算';

  @override
  String get mobileLegacyCommissionRate => '手續費率（%）';

  @override
  String get mobileLegacyDay => '日';

  @override
  String get mobileLegacyMonthlyBudget => '月度總預算';

  @override
  String get mobileLegacyParentCategoryNoneCreatesAParent => '父分類（不選＝建立父分類）';

  @override
  String get mobileLegacyTheme => '主題';

  @override
  String get mobileLegacyThu => '四';

  @override
  String get mobileLegacyUnnamedPasskey => '未命名 Passkey';

  @override
  String get mobileLegacyUnknownCategory => '未知分類';

  @override
  String get mobileLegacyNotLinked => '未綁定';

  @override
  String get mobileLegacyNoTransactionsThisMonth => '本月尚無交易';

  @override
  String get mobileLegacyNoBudgetThisMonth => '本月尚無預算';

  @override
  String get mobileLegacyNetThisMonth => '本月淨額';

  @override
  String get mobileLegacyPositiveWholeNumber => '正整數';

  @override
  String get mobileLegacyDeletePermanently => '永久刪除';

  @override
  String get mobileLegacyPermanentlyDeleteYourAccountAndAllData =>
      '永久刪除帳號與所有資料，無法復原';

  @override
  String get mobileLegacyNoReleaseNotesAvailable => '目前沒有更新內容';

  @override
  String get mobileLegacyCurrentDevice => '目前裝置';

  @override
  String get mobileLegacyTransactions => '交易';

  @override
  String get mobileLegacyAll => '全部';

  @override
  String get mobileLegacyAllCategories => '全部分類';

  @override
  String get mobileLegacyAllAccounts => '全部帳戶';

  @override
  String get mobileLegacyPaymentAmountForEachCardInCardCurrency =>
      '各卡還款金額（以卡片幣別計）';

  @override
  String get mobileLegacySyncDividends => '同步股利';

  @override
  String get mobileLegacyNameOptionalFilledAutomatically => '名稱（選填，留空自動帶入）';

  @override
  String get mobileLegacyAddATickerSuchAs2330OnThe =>
      '在「股票」分頁輸入股票代號（例如 2330）即可追蹤即時股價、未實現與已實現損益，系統還會自動同步除權息。';

  @override
  String get mobileLegacyTapOnTheTransactionsTabToAddIncome =>
      '在底部「記帳」分頁點右下角的「＋」即可新增收入或支出，支援多幣別與帳戶轉帳。交易往左滑可刪除、點一下可編輯。';

  @override
  String get mobileLegacyNoDataForThisPeriod => '此區間無資料';

  @override
  String get mobileLegacyThisPermanentlyDeletesYourAccountAndAllData =>
      '此操作將永久刪除您的帳號與所有資料（交易、帳戶、股票與設定），且無法復原。';

  @override
  String get mobileLegacyCustomizeScheduledCashFlowReports => '自訂定期收支報表寄送時間';

  @override
  String get mobileLegacyAutomatic => '自動';

  @override
  String get mobileLegacyAtLeast8Characters => '至少 8 字元';

  @override
  String get mobileLegacyAtLeast8CharactersWithUppercaseLowercaseNumbers =>
      '至少 8 字元，含大小寫、數字與特殊符號';

  @override
  String
  get mobileLegacyYourPersonalFinanceCompanionForTransactionsBudgetsTaiwan =>
      '你的個人資產管家——記帳、預算、台股投資與統計報表，一個 App 全部搞定。花一分鐘快速認識主要功能。';

  @override
  String get mobileLegacyDeletePasskey => '刪除 Passkey';

  @override
  String get mobileLegacyDeleteCategory => '刪除分類';

  @override
  String get mobileLegacyDeleteTransaction => '刪除交易';

  @override
  String get mobileLegacyDeleteDividend => '刪除股利';

  @override
  String get mobileLegacyDeleteStock => '刪除股票';

  @override
  String get mobileLegacyDeleteAccount => '刪除帳戶';

  @override
  String get mobileLegacyDeleteSchedule => '刪除排程';

  @override
  String get mobileLegacyDeletePhoto => '刪除照片';

  @override
  String get mobileLegacyADepositAccountIsRequiredForCashDividends =>
      '含現金股利時，入款帳戶為必填';

  @override
  String get mobileLegacyNoTransactionsMatchTheseFilters => '找不到符合篩選的交易';

  @override
  String get mobileLegacyDiscount01 => '折讓（0~1）';

  @override
  String get mobileLegacyImproved => '改進';

  @override
  String get mobileLegacyMore => '更多';

  @override
  String get mobileLegacyUpdatedd9db02d0 => '更新';

  @override
  String get mobileLegacyLastDayOfEachMonth => '每月最後一天';

  @override
  String get mobileLegacyNoPricesToUpdate => '沒有可更新的股價';

  @override
  String get mobileLegacyNoNewDividendsToSync => '沒有新的股利可同步';

  @override
  String get mobileLegacySignedOutAndClearedTheLocalSession => '使用者登出，已清除本機登入';

  @override
  String get mobileLegacyGettingStarted => '使用教學';

  @override
  String get mobileLegacyExample06MeansA40Discount => '例：0.6 代表 6 折';

  @override
  String get mobileLegacyExample15Means15FeesAre =>
      '例：1.5 代表 1.5%，外幣刷卡時自動計算手續費';

  @override
  String get mobileLegacyUseMoreToSetMonthlyBudgetsViewReports =>
      '到「更多」設定每月預算、查看統計報表、管理帳戶與分類，還能設定固定收支與報表通知。準備好了，開始記錄吧！';

  @override
  String get mobileLegacyStandardBrokerageRate01425 => '券商公定 0.1425%';

  @override
  String get mobileLegacyNotSentYet => '尚未寄送';

  @override
  String get mobileLegacyNoRealizedReturns => '尚無已實現損益';

  @override
  String get mobileLegacyNoCategoriesYet => '尚無分類';

  @override
  String get mobileLegacyNoTransactionsYetTapAddTransactionToBegin =>
      '尚無交易，點右下角記一筆';

  @override
  String get mobileLegacyNoRecurringTransactions => '尚無固定收支';

  @override
  String get mobileLegacyNoDividendRecords => '尚無股利紀錄';

  @override
  String get mobileLegacyNoStockTransactions => '尚無股票交易';

  @override
  String get mobileLegacyNoHoldingsYet => '尚無持股';

  @override
  String get mobileLegacyN => '尚無排程，點右下角新增\\n可設定每日／每週／每月定時收到收支報表';

  @override
  String get mobileLegacyNoSignInHistory => '尚無登入紀錄';

  @override
  String
  get mobileLegacyCompleteRegistrationInTheBrowserDeviceBiometricsRequired =>
      '於瀏覽器完成註冊（需裝置生物辨識）';

  @override
  String get mobileLegacyNotice => '注意';

  @override
  String get mobileLegacyDividends => '股利';

  @override
  String get mobileLegacyDividendSyncCompleted => '股利同步完成';

  @override
  String get mobileLegacyTickerEG2330 => '股票代號（如 2330）';

  @override
  String get mobileLegacyStockMarketValue => '股票市值';

  @override
  String get mobileLegacyHoldings => '持股';

  @override
  String get mobileLegacyDayOfWeek => '星期';

  @override
  String get mobileLegacyViewTheCurrentVersionAndReleaseNotes => '查看目前版本與更新內容';

  @override
  String get mobileLegacyRename => '重新命名';

  @override
  String get mobileLegacyCheckAgain => '重新檢查';

  @override
  String get mobileLegacyRetry => '重試';

  @override
  String get mobileLegacyHome => '首頁';

  @override
  String get mobileLegacyFixed => '修正';

  @override
  String get mobileLegacyApply => '套用';

  @override
  String get mobileLegacyTime => '時間';

  @override
  String get mobileLegacyForeignTransactionFeeInTwdOptional => '海外手續費 TWD（選填）';

  @override
  String get mobileLegacyAddTransaction => '記一筆';

  @override
  String get mobileLegacyTransactions8084a8ea => '記帳';

  @override
  String get mobileLegacyStartDate => '起始日';

  @override
  String get mobileLegacyTrackTaiwanStocks => '追蹤台股投資';

  @override
  String get mobileLegacyStockDividendSharesOptional => '配股股數（選填）';

  @override
  String get mobileLegacyForeignCardFeesAreGeneratedAutomaticallyEditThe =>
      '國外刷卡手續費由原交易自動產生，請編輯對應的國外交易';

  @override
  String get mobileLegacyPasswordMustBeAtLeast8Characters => '密碼長度至少 8 字元';

  @override
  String get mobileLegacyAccountName => '帳戶名稱';

  @override
  String get mobileLegacyAccountDeleted => '帳號已刪除';

  @override
  String get mobileLegacyAccountSecurity => '帳號安全';

  @override
  String get mobileLegacyLinkedAccounts => '帳號綁定';

  @override
  String get mobileLegacyFrequentlyUsedCurrencies => '常用幣別';

  @override
  String get mobileLegacyChooseFromGallery => '從相簿選擇';

  @override
  String get mobileLegacyEnabled => '啟用';

  @override
  String get mobileLegacyDark => '深色';

  @override
  String get mobileLegacyLight => '淺色';

  @override
  String get mobileLegacyClearDates => '清除日期';

  @override
  String get mobileLegacyClearFilters => '清除篩選';

  @override
  String get mobileLegacyCashDividendTotalOptional => '現金股利（總額，選填）';

  @override
  String get mobileLegacyEnterACashOrStockDividend => '現金股利與配股至少填一項';

  @override
  String get mobileLegacyWhenSetTheAccountCardShowsSpendingFor =>
      '設定後帳戶卡片會顯示本期帳單消費，留空則不統計';

  @override
  String get mobileLegacyNoteOptional => '備註（選填）';

  @override
  String get mobileLegacyNoteKeyword => '備註關鍵字';

  @override
  String get mobileLegacyMinimumTransactionTax => '最低證交稅';

  @override
  String get mobileLegacyUpTo5PhotosPerTransaction => '單筆交易最多上傳 5 張照片';

  @override
  String get mobileLegacyReportNotifications => '報表通知';

  @override
  String get mobileLegacySeeYourCompleteCashFlow => '掌握收支全貌';

  @override
  String get mobileLegacyUnableToOpenBrowser => '無法開啟瀏覽器';

  @override
  String get mobileLegacyUnableToOpenTheBrowserForGoogleSign =>
      '無法開啟瀏覽器進行 Google 登入';

  @override
  String get mobileLegacyUnableToOpenTheBrowserForPasskeySign =>
      '無法開啟瀏覽器進行 Passkey 登入';

  @override
  String get mobileLegacyYourSessionExpiredSignInAgain => '登入已過期，請重新登入';

  @override
  String get mobileLegacyTheSignInResponseDidNotIncludeAn =>
      '登入回應未包含認證 Cookie，請確認後端設定';

  @override
  String get mobileLegacySignedIn => '登入成功';

  @override
  String get mobileLegacySignInHistory => '登入紀錄';

  @override
  String get mobileLegacySignedInDevices => '登入裝置';

  @override
  String get mobileLegacySignInRequestConnectionFailed => '登入請求連線失敗';

  @override
  String get mobileLegacyEndDate => '結束日';

  @override
  String get mobileLegacyTheSignUpResponseDidNotIncludeAn =>
      '註冊回應未包含認證 Cookie，請確認後端設定';

  @override
  String get mobileLegacySignUpAndSignIn => '註冊並登入';

  @override
  String get mobileLegacyBuy => '買';

  @override
  String get mobileLegacyFrequency => '週期';

  @override
  String get mobileLegacyExchangeRateMustBeGreaterThan0 => '匯率須大於 0';

  @override
  String get mobileLegacyReturns => '損益';

  @override
  String get mobileLegacyAddPasskey => '新增 Passkey';

  @override
  String get mobileLegacyAddStockTransaction => '新增股票交易';

  @override
  String get mobileLegacyAddSchedule => '新增排程';

  @override
  String get mobileLegacyAddReportSchedule => '新增報表排程';

  @override
  String get mobileLegacyAddPhotosOptional => '新增照片（選填）';

  @override
  String get mobileLegacyFailedToLoadPhoto => '照片載入失敗';

  @override
  String get mobileLegacyLink => '綁定';

  @override
  String get mobileLegacyLinkingIsCompletedInTheBrowserBeforeUnlinking =>
      '綁定需於瀏覽器完成授權；解除綁定前請確認仍可用其他方式登入。';

  @override
  String get mobileLegacyUnlink => '解除';

  @override
  String get mobileLegacyPersonalFinanceAndroidApp => '資產管理 · 安卓客戶端';

  @override
  String get mobileLegacyPersonalFinanceIosApp => '資產管理 · iOS 客戶端';

  @override
  String get mobileLegacySkip => '跳過';

  @override
  String get mobileLegacyMinimumOddLotCommission => '零股最低手續費';

  @override
  String get mobileLegacyIncorrectEmailOrPassword => '電子郵件或密碼錯誤';

  @override
  String get mobileLegacyDefaultCurrency => '預設幣別';

  @override
  String get mobileLegacyDefaultAndFrequentlyUsedCurrencies => '預設幣別與常用幣別';

  @override
  String get mobileLegacyBudgets => '預算';

  @override
  String get mobileLegacyBudgetsReportsAndMore => '預算、報表與更多';

  @override
  String get mobileLegacyBudgetAmount => '預算金額';

  @override
  String get mobileLegacyCurrencySettings => '幣別設定';

  @override
  String get mobileLegacyBank => '銀行';

  @override
  String get mobileLegacyBankBalance => '銀行餘額';

  @override
  String get mobileLegacyACreditCardAndANonCreditCard =>
      '需至少一張信用卡與一個非信用卡帳戶才能還款';

  @override
  String get mobileLegacyIncludeUppercaseLowercaseNumbersAndSymbols =>
      '需含大小寫、數字與特殊符號';

  @override
  String get mobileLegacyIncludeUppercaseLowercaseNumbersAndSymbols21fb52f3 =>
      '需含大寫、小寫、數字與特殊符號';

  @override
  String get mobileLegacyDeleteThisReportNotificationSchedule => '確定刪除此報表通知排程？';

  @override
  String get mobileLegacyDeleteThisUploadedPhotoThisCannotBeUndone =>
      '確定要刪除這張已上傳的照片嗎？此動作無法復原。';

  @override
  String get mobileLegacyEditStockTransaction => '編輯股票交易';

  @override
  String get mobileLegacyEditReportSchedule => '編輯報表排程';

  @override
  String get mobileLegacyCompleteTheVerificationBelowFirst => '請先完成下方的真人驗證';

  @override
  String get mobileLegacyAddAStockOnTheHoldingsTabFirst => '請先到「持股」分頁新增股票';

  @override
  String get mobileLegacySelectAParentCategoryFirst => '請先選擇父分類';

  @override
  String get mobileLegacyEnterAPaymentForAtLeastOneCard => '請至少填一張卡的還款金額';

  @override
  String get mobileLegacySelectAtLeastOneNotificationMethod => '請至少選擇一種通知方式';

  @override
  String get mobileLegacyEnterANumberGreaterThanOrEqualTo => '請輸入 ≥ 0 的數字';

  @override
  String get mobileLegacyEnterAValueFrom1To31 => '請輸入 1~31';

  @override
  String get mobileLegacyEnterAnAmountGreaterThan0 => '請輸入大於 0 的金額';

  @override
  String get mobileLegacyEnterATicker => '請輸入代號';

  @override
  String get mobileLegacyEnterAPositiveWholeNumber => '請輸入正整數';

  @override
  String get mobileLegacyEnterAName => '請輸入名稱';

  @override
  String get mobileLegacyEnterAValidEmailAddress => '請輸入有效的電子郵件';

  @override
  String get mobileLegacyEnterYourPasswordToConfirm => '請輸入密碼以確認';

  @override
  String get mobileLegacyEnterTheAccountEmailToConfirm => '請輸入帳號電子信箱以確認';

  @override
  String get mobileLegacyEnterADisplayName => '請輸入顯示名稱';

  @override
  String get mobileLegacySelectASubcategory => '請選擇子分類';

  @override
  String get mobileLegacySelectACategory => '請選擇分類';

  @override
  String get mobileLegacySelectAParentCategory => '請選擇父分類';

  @override
  String get mobileLegacySelectAnAccount => '請選擇帳戶';

  @override
  String get mobileLegacySelectADestinationAccount => '請選擇轉入帳戶';

  @override
  String get mobileLegacySell => '賣';

  @override
  String get mobileLegacyMinimumBoardLotCommission => '整股最低手續費';

  @override
  String get mobileLegacyFilter => '篩選';

  @override
  String get mobileLegacyFilterTransactions => '篩選交易';

  @override
  String get mobileLegacyChooseTheme => '選擇主題';

  @override
  String get mobileLegacyLogTransactionsInSeconds => '隨手記一筆';

  @override
  String get mobileLegacyMarketValue => '總市值';

  @override
  String get mobileLegacyTotalAssetsInTwd => '總資產（換算 TWD）';

  @override
  String get mobileLegacyDonTHaveAnAccountSignUp => '還沒有帳號？註冊';

  @override
  String get mobileLegacyPaymentRecorded => '還款已記錄';

  @override
  String get mobileLegacyToAccount => '轉入帳戶';

  @override
  String get mobileLegacyFromAccount => '轉出帳戶';

  @override
  String get mobileLegacyTheSourceAndDestinationAccountsMustDiffer =>
      '轉出與轉入不可相同';

  @override
  String get mobileLegacyEditTransfersInTheWebApp => '轉帳請於網頁版編輯';

  @override
  String get mobileLegacyTransactionTaxSell => '證交稅（賣出）';

  @override
  String get mobileLegacyTransactionTaxOptional => '證交稅（選填）';

  @override
  String get mobileLegacyTypeAffectsTransactionTax => '類型（影響證交稅率）';

  @override
  String get mobileLegacyWarrants => '權證（%）';

  @override
  String get mobileLegacyWelcomeToAssetpilot => '歡迎使用 AssetPilot';

  @override
  String get mobileLegacyOtherDevicesWillBeSignedOutAfterThis => '變更後其他裝置將被登出。';

  @override
  String get mobileLegacyTestSentryConfiguration => '驗證 Sentry 設定（測試用）';

  @override
  String get mobileLegacyApiReturned401TheExpiredLocalSessionWas =>
      'API 回應 401，工作階段已過期並清除本機登入';

  @override
  String get mobileLegacyApiRequestFailed => 'API 請求失敗';

  @override
  String get mobileLegacyApiRequestConnectionFailed => 'API 請求連線失敗';

  @override
  String get mobileLegacyTheAppSignInResponseDidNotInclude =>
      'App 登入回應未包含認證 Cookie';

  @override
  String get mobileLegacyEmailNotifications => 'Email 通知';

  @override
  String get mobileLegacyTheGoogleSignInResponseDidNotInclude =>
      'Google 登入回應未包含認證 Cookie';

  @override
  String get mobileLegacyGoogleSignInStateMismatchTryAgain =>
      'Google 登入狀態不符，請重試';

  @override
  String get mobileLegacyGoogleSignInTimedOutOrWasCancelled =>
      'Google 登入逾時或已取消';

  @override
  String get mobileLegacyPasskeySignInTimedOutOrWasCancelled =>
      'Passkey 登入逾時或已取消';

  @override
  String get mobileLegacyTwdIsAlwaysIncludedSelectedCurrenciesAppearFirst =>
      'TWD 一律包含。勾選的幣別會出現在交易/固定收支的幣別清單前段。';

  @override
  String mobileDynamicDayOfMonth(Object day) {
    return '$day 號';
  }

  @override
  String mobileDynamicLastSent(Object value) {
    return '上次寄送 $value';
  }

  @override
  String mobileDynamicCurrentVersion(Object version) {
    return '目前版本 v$version';
  }

  @override
  String mobileDynamicVersionAvailable(Object version) {
    return '有新版本 v$version 可更新';
  }

  @override
  String mobileDynamicMonthlyOnDay(Object day) {
    return '每月 $day 號';
  }

  @override
  String mobileDynamicEveryWeekday(Object weekday) {
    return '每週$weekday';
  }

  @override
  String mobileDynamicWeekday(Object weekday) {
    return '星期$weekday';
  }

  @override
  String mobileDynamicCreatedAt(Object value) {
    return '建立於 $value';
  }

  @override
  String mobileDynamicFailedToLoad(Object value) {
    return '載入失敗：$value';
  }

  @override
  String mobileDynamicUnexpectedError(Object value) {
    return '發生未預期的錯誤：$value';
  }

  @override
  String mobileDynamicProviderLoginFailed(Object provider, Object error) {
    return '$provider 登入失敗：$error';
  }

  @override
  String mobileDynamicFailedUpdatePrices(Object value) {
    return '更新股價失敗：$value';
  }

  @override
  String mobileDynamicFailedSyncDividends(Object value) {
    return '同步股利失敗：$value';
  }

  @override
  String mobileDynamicPhotoUploadFailed(Object value) {
    return '照片上傳失敗：$value';
  }

  @override
  String mobileDynamicRequestFailed(Object code) {
    return '請求失敗（HTTP $code）';
  }

  @override
  String mobileDynamicLoginHttpFailed(Object code) {
    return '登入失敗（HTTP $code）';
  }

  @override
  String mobileDynamicBackendConnectFailed(Object target, Object error) {
    return '無法連線到後端（$target）：$error';
  }

  @override
  String mobileDynamicConfirmDeleteNamed(Object name) {
    return '確定刪除「$name」？';
  }

  @override
  String mobileDynamicUnlinkProvider(Object provider) {
    return '解除 $provider 綁定';
  }

  @override
  String mobileDynamicConfirmUnlinkProvider(Object provider) {
    return '確定解除與 $provider 的綁定？';
  }

  @override
  String mobileDynamicProviderBinding(Object provider) {
    return '$provider 綁定';
  }

  @override
  String mobileDynamicAllForName(Object name) {
    return '$name（全部）';
  }

  @override
  String mobileDynamicUnknownHttpMethod(Object method) {
    return '未知的 HTTP method: $method';
  }

  @override
  String mobileDynamicDeleteAccountName(Object name) {
    return '確定刪除「$name」？相關交易可能一併受影響。';
  }

  @override
  String mobileDynamicCurrentSpending(Object amount, Object range) {
    return '本期消費 $amount$range';
  }

  @override
  String mobileDynamicSpentAmount(Object amount) {
    return '消費 $amount';
  }

  @override
  String mobileDynamicPaidAmount(Object amount) {
    return '已繳 $amount';
  }

  @override
  String mobileDynamicStatementCloses(Object name, Object day) {
    return '$name　每月結帳日 $day 號';
  }

  @override
  String mobileDynamicAddBudgetForMonth(Object month) {
    return '新增預算（$month）';
  }

  @override
  String mobileDynamicRecurringSubtitle(
    Object frequency,
    Object account,
    Object startDate,
  ) {
    return '$frequency・$account・自 $startDate';
  }

  @override
  String mobileDynamicReportTotalExpense(Object total) {
    return '總支出：$total';
  }

  @override
  String mobileDynamicReportTotalIncome(Object total) {
    return '總收入：$total';
  }

  @override
  String mobileDynamicDeleteTransactionDate(Object date) {
    return '確定刪除這筆 $date 的交易？此動作無法復原。';
  }

  @override
  String mobileDynamicDeleteTransactionCompact(Object date) {
    return '確定刪除這筆$date的交易？';
  }

  @override
  String mobileDynamicExchangeRateForCurrency(Object currency) {
    return '匯率（1 $currency = ? TWD）';
  }

  @override
  String mobileDynamicCardRateAutoFee(Object rate) {
    return '此卡費率 $rate%，留空將自動計算';
  }

  @override
  String mobileDynamicUploadedPhotosCount(Object count) {
    return '已上傳照片（$count）';
  }

  @override
  String mobileDynamicAddPhotosCount(Object count) {
    return '新增照片（$count/5）';
  }

  @override
  String mobileDynamicStockPricesUpdated(Object count) {
    return '已更新 $count 檔股價';
  }

  @override
  String mobileDynamicStockPricesUpdatedWithFailed(
    Object count,
    Object failed,
  ) {
    return '已更新 $count 檔股價，$failed 檔查詢失敗';
  }

  @override
  String mobileDynamicDeleteStock(Object symbol, Object name) {
    return '確定刪除「$symbol $name」？其所有交易與股利紀錄將一併刪除，無法復原。';
  }

  @override
  String mobileDynamicStockHoldingSubtitle(
    Object shares,
    Object avgCost,
    Object currentPrice,
  ) {
    return '$shares 股・均價 $avgCost・現價 $currentPrice';
  }

  @override
  String mobileDynamicStockTransactionSubtitle(
    Object date,
    Object shares,
    Object price,
  ) {
    return '$date・$shares 股 @ $price';
  }

  @override
  String mobileDynamicDeleteDividend(Object symbol, Object date) {
    return '確定刪除 $symbol 於 $date 的股利紀錄？';
  }

  @override
  String mobileDynamicDividendsSynced(Object count) {
    return '已同步 $count 筆股利';
  }

  @override
  String mobileDynamicDividendsSyncedWithSkipped(Object count, Object skipped) {
    return '已同步 $count 筆股利，略過 $skipped 筆';
  }

  @override
  String mobileDynamicCashDividend(Object amount) {
    return '現金 $amount';
  }

  @override
  String mobileDynamicStockDividendShares(Object shares) {
    return '配股 $shares 股';
  }

  @override
  String mobileDynamicRealizedTransactionSubtitle(Object date, Object shares) {
    return '$date・賣 $shares 股';
  }

  @override
  String dashboardDataStatusQueriedAt(Object time) {
    return '資料查詢時間 $time';
  }

  @override
  String get dashboardAttentionTitle => '待處理';

  @override
  String get dashboardAttentionAllClear => '目前沒有需要處理的事項';

  @override
  String dashboardAttentionRecurring(Object count) {
    return '$count 筆固定收支需要檢查';
  }

  @override
  String dashboardAttentionUncategorized(Object count, Object amount) {
    return '$count 筆未分類交易 · $amount';
  }

  @override
  String dashboardAttentionUnpriced(Object count) {
    return '$count 檔持倉尚無價格';
  }

  @override
  String get dashboardDriversTitle => '本月 Top 3 驅動因素';

  @override
  String dashboardDriversSubtitle(Object month) {
    return '$month 金額最高的收入與支出項目';
  }

  @override
  String dashboardDriversShare(Object share) {
    return '占此類型 $share%';
  }

  @override
  String get dashboardPersonalizeTrigger => '編輯首頁';

  @override
  String get dashboardPersonalizeTitle => '自訂首頁';

  @override
  String get dashboardPersonalizeDescription => '選擇要顯示的模組，並依你的使用順序排列。';

  @override
  String get dashboardPersonalizeModulesAssets => '資產概覽';

  @override
  String get dashboardPersonalizeModulesAttention => '需要處理';

  @override
  String get dashboardPersonalizeModulesWhyChanged => '現金流為何變動';

  @override
  String get dashboardPersonalizeModulesSummary => '每月收支總覽';

  @override
  String get dashboardPersonalizeModulesHeatmap => '每日消費';

  @override
  String get dashboardPersonalizeModulesRecent => '近期交易';

  @override
  String get dashboardPersonalizeModulesSpending => '支出分類';

  @override
  String get dashboardPersonalizeModulesPortfolioHealth => '投資組合健檢';

  @override
  String get dashboardPersonalizeModulesIncomeRecent => '收入與近期交易';

  @override
  String dashboardPersonalizeMoveUp(Object module) {
    return '將「$module」上移';
  }

  @override
  String dashboardPersonalizeMoveDown(Object module) {
    return '將「$module」下移';
  }

  @override
  String get dashboardPersonalizeSaved => '首頁配置已儲存';

  @override
  String get dashboardPersonalizeSaveError => '無法儲存首頁配置';

  @override
  String get dashboardPersonalizeReset => '重設';

  @override
  String get dashboardPersonalizeApply => '套用';

  @override
  String get dashboardComparisonTitle => '現金流為何變動';

  @override
  String dashboardComparisonMtd(
    Object currentStart,
    Object currentEnd,
    Object previousStart,
    Object previousEnd,
  ) {
    return '$currentStart～$currentEnd，對比 $previousStart～$previousEnd';
  }

  @override
  String dashboardComparisonFull(Object previousStart, Object previousEnd) {
    return '完整月份，對比 $previousStart～$previousEnd';
  }

  @override
  String get dashboardComparisonUnavailable => '這個月份沒有可比較的上一期間。';

  @override
  String get dashboardComparisonNoChanges => '已記錄的現金流與可比期間相同。';

  @override
  String get dashboardComparisonPreviousNet => '上期淨現金流';

  @override
  String get dashboardComparisonNetChange => '淨現金流變動';

  @override
  String get dashboardComparisonNewThisPeriod => '本期新增';

  @override
  String get dashboardComparisonIncreased => '金額增加';

  @override
  String get dashboardComparisonDecreased => '金額減少';

  @override
  String get dashboardPortfolioHealthTitle => '投資成本基礎健檢';

  @override
  String get dashboardPortfolioHealthSubtitle => '目前市值與 FIFO 剩餘成本比較';

  @override
  String get dashboardPortfolioHealthNoHoldings => '新增持股後即可查看成本基礎洞察。';

  @override
  String get dashboardPortfolioHealthMissingPrices => '需要目前價格才能提供這項比較。';

  @override
  String get dashboardPortfolioHealthMixedCurrencies => '持股包含多種幣別，暫不提供合併百分比。';

  @override
  String get dashboardPortfolioHealthMarketValue => '已有價格的市值';

  @override
  String get dashboardPortfolioHealthCost => '已有價格持股成本';

  @override
  String get dashboardPortfolioHealthUnrealizedGross => '未實現毛損益';

  @override
  String dashboardPortfolioHealthLargestHolding(Object name, Object share) {
    return '最大持股：$name · 佔已有價格市值 $share%';
  }

  @override
  String get dashboardPortfolioHealthDisclaimer =>
      '這裡比較目前價格與已記錄的 FIFO 成本，不是市場指數基準或時間加權績效。';

  @override
  String dashboardPortfolioHealthCoverage(Object priced, Object total) {
    return '價格涵蓋：$total 檔持股中有 $priced 檔';
  }

  @override
  String get dashboardPersonalizeModulesCashOutlook => '排程現金展望';

  @override
  String get dashboardPersonalizeModulesSavingsScenario => '儲蓄情境';

  @override
  String get dashboardCashOutlookTitle => '未來 30 天・排程現金';

  @override
  String get dashboardCashOutlookSubtitle => '依已確認的固定收支估算';

  @override
  String dashboardCashOutlookWindow(Object start, Object end) {
    return '$start～$end・排程估算';
  }

  @override
  String get dashboardCashOutlookInvalidDate => '無法計算估算期間。';

  @override
  String get dashboardCashOutlookNoBankAccounts => '請先新增並納入銀行帳戶，才能估算排程現金。';

  @override
  String get dashboardCashOutlookNoSchedules => '建立固定收入或支出後，即可查看即將發生的排程現金。';

  @override
  String get dashboardCashOutlookNoCoveredSchedules => '請檢查固定收支，並連結至已納入的銀行帳戶。';

  @override
  String get dashboardCashOutlookStartingBalance => '截至今日的銀行餘額';

  @override
  String get dashboardCashOutlookScheduledNet => '排程淨變動';

  @override
  String get dashboardCashOutlookClosingBalance => '30 天後估算現金';

  @override
  String get dashboardCashOutlookLowestBalance => '最低估算現金';

  @override
  String dashboardCashOutlookFlowSummary(
    Object count,
    Object income,
    Object expense,
  ) {
    return '$count 筆排程・收入 $income・支出 $expense';
  }

  @override
  String get dashboardCashOutlookShortfallTitle => '合併估算現金可能低於零';

  @override
  String dashboardCashOutlookShortfallBody(Object date, Object amount) {
    return '約在 $date，估算可能低於零 $amount。採取行動前請先檢查日期與金額。';
  }

  @override
  String get dashboardCashOutlookUpcoming => '即將發生的排程';

  @override
  String dashboardCashOutlookShowing(Object shown, Object total) {
    return '顯示 $shown／$total 筆';
  }

  @override
  String get dashboardCashOutlookNoUpcoming => '這個 30 天期間內沒有排程項目。';

  @override
  String dashboardCashOutlookCoverage(
    Object included,
    Object total,
    Object uncovered,
  ) {
    return '已涵蓋 $included／$total 筆固定收支；請檢查其餘 $uncovered 筆。';
  }

  @override
  String get dashboardCashOutlookDisclaimer =>
      '估算合併所有已納入銀行帳戶，採用截至今日的餘額與已確認連結固定收支。它不會顯示單一帳戶可能透支，也不會改變實際餘額；到期交易會在服務下次處理時建立。TWD 估算一致使用目前匯率。';

  @override
  String dashboardCashOutlookAttentionShortfall(Object amount, Object date) {
    return '約在 $date，排程現金可能短缺 $amount';
  }

  @override
  String get dashboardScenarioTitle => '儲蓄情境試算';

  @override
  String get dashboardScenarioSubtitle => '試算一項每月調整的累積影響';

  @override
  String get dashboardScenarioMonthlyAdjustment => '每月儲蓄調整（TWD）';

  @override
  String get dashboardScenarioDecrease => '每月調整減少 500';

  @override
  String get dashboardScenarioIncrease => '每月調整增加 500';

  @override
  String get dashboardScenarioHorizon => '試算期間';

  @override
  String dashboardScenarioMonths(Object count) {
    return '$count 個月';
  }

  @override
  String get dashboardScenarioDifference => '累積差額';

  @override
  String dashboardScenarioSummary(
    Object monthly,
    Object months,
    Object difference,
  ) {
    return '每月調整 $monthly，持續 $months 個月，累積差額為 $difference。';
  }

  @override
  String get dashboardScenarioDisclaimer =>
      '簡易情境：每月調整 × 月數。不包含利息、市場報酬、通膨與稅務，也不保證未來結果。';

  @override
  String get navMcp => 'MCP 連線';

  @override
  String get navMcpConnections => '已連接 AI 工具';

  @override
  String get settingsMcpTitle => 'MCP 連線設定';

  @override
  String get settingsMcpDescription =>
      '透過 OAuth 連接支援 MCP 的 AI 工具，或為需要手動憑證的 client 建立個人化存取權杖。';

  @override
  String get settingsMcpOauthTitle => '使用 OAuth 連線';

  @override
  String get settingsMcpOauthDescription =>
      '在支援 MCP OAuth 的 AI 工具中輸入下方連線位址，AssetPilot 會開啟安全的登入與授權頁，不需手動建立權杖。';

  @override
  String get settingsMcpCreateNew => '建立新憑證';

  @override
  String get settingsMcpNameLabel => '名稱';

  @override
  String get settingsMcpNamePlaceholder => '例如：我的 ChatGPT';

  @override
  String get settingsMcpExpiresAtLabel => '到期時間（選填）';

  @override
  String get settingsMcpCreateButton => '建立憑證';

  @override
  String get settingsMcpCreating => '建立中…';

  @override
  String get settingsMcpCreateFailed => '建立憑證失敗';

  @override
  String get settingsMcpNameRequired => '請輸入名稱';

  @override
  String get settingsMcpNameTooLong => '名稱不可超過 100 字元';

  @override
  String get settingsMcpListTitle => '我的 MCP 憑證';

  @override
  String get settingsMcpRefresh => '重新整理';

  @override
  String get settingsMcpNoCredentials => '尚未建立任何憑證';

  @override
  String get settingsMcpLoadFailed => '載入憑證清單失敗';

  @override
  String get settingsMcpColName => '名稱';

  @override
  String get settingsMcpColCreatedAt => '建立時間';

  @override
  String get settingsMcpColLastUsedAt => '最後使用時間';

  @override
  String get settingsMcpColStatus => '狀態';

  @override
  String get settingsMcpColActions => '操作';

  @override
  String get settingsMcpNeverUsed => '尚未使用';

  @override
  String get settingsMcpStatusActive => '啟用中';

  @override
  String get settingsMcpStatusExpired => '已過期';

  @override
  String get settingsMcpStatusRevoked => '已撤銷';

  @override
  String get settingsMcpRevokeButton => '撤銷';

  @override
  String get settingsMcpRevokeConfirm => '確定要撤銷這組憑證嗎？撤銷後所有使用此憑證的查詢將立即被拒絕。';

  @override
  String get settingsMcpRevokeFailed => '撤銷憑證失敗';

  @override
  String get settingsMcpTokenModalTitle => 'MCP 存取權杖';

  @override
  String get settingsMcpTokenWarning => '此權杖僅顯示這一次，請立即複製並妥善保存；關閉後將無法再次查看明文。';

  @override
  String get settingsMcpTokenLabel => '存取權杖';

  @override
  String get settingsMcpConnectionUrlLabel => 'MCP 連線位址';

  @override
  String get settingsMcpCopyButton => '複製';

  @override
  String get settingsMcpCopied => '已複製！';

  @override
  String get settingsMcpCloseConfirm => '我已複製，關閉視窗';

  @override
  String get settingsMcpConnectionsTitle => '已連接 AI 工具';

  @override
  String get settingsMcpConnectionsDescription =>
      '管理透過 MCP OAuth 連接的 AI 工具，是否允許代替你新增交易紀錄。';

  @override
  String get settingsMcpConnectionsListTitle => '已連接 AI 工具';

  @override
  String get settingsMcpConnectionsRefresh => '重新整理';

  @override
  String get settingsMcpConnectionsColClientName => 'AI 工具';

  @override
  String get settingsMcpConnectionsColFirstConnectedAt => '首次連接時間';

  @override
  String get settingsMcpConnectionsColLastUsedAt => '最後使用時間';

  @override
  String get settingsMcpConnectionsColAllowCreate => '允許新增資料';

  @override
  String get settingsMcpConnectionsAllowCreateLabel => '允許新增資料';

  @override
  String get settingsMcpConnectionsNoConnections => '尚未連接任何 AI 工具';

  @override
  String get settingsMcpConnectionsLoadFailed => '載入已連接工具清單失敗';

  @override
  String get settingsMcpConnectionsUpdateFailed => '更新新增資料權限失敗';

  @override
  String get settingsMcpConnectionsColAllowUpdateNote => '允許更新備註';

  @override
  String get settingsMcpConnectionsAllowUpdateNoteLabel => '允許更新備註';

  @override
  String get settingsMcpConnectionsAllowUpdateNoteUpdateFailed => '更新備註權限更新失敗';

  @override
  String get settingsMcpColAllowCreate => '允許新增資料';

  @override
  String get settingsMcpAllowCreateLabel => '允許新增資料';

  @override
  String get settingsMcpAllowCreateUpdateFailed => '更新新增資料權限失敗';

  @override
  String get settingsMcpColAllowUpdateNote => '允許更新備註';

  @override
  String get settingsMcpAllowUpdateNoteLabel => '允許更新備註';

  @override
  String get settingsMcpAllowUpdateNoteUpdateFailed => '更新備註權限更新失敗';

  @override
  String get adminSystemSettingsTitle => '系統設定';

  @override
  String get adminReadOnlyNotice => '你目前只能檢視管理設定。變更設定須使用超級管理員帳號。';

  @override
  String get adminUsersTitle => '使用者管理';

  @override
  String get adminLoginAuditTitle => '登入稽核';

  @override
  String get adminPublicRegistration => '開放註冊';

  @override
  String get adminAllowedRegistrationEmails => '允許註冊的 Email（每行一個）';

  @override
  String get adminAdminIpAllowlist => '管理員 IP 白名單（每行一個）';

  @override
  String get adminRouteAuditMode => '稽核模式';

  @override
  String get adminRouteAuditSecurity => '安全';

  @override
  String get adminRouteAuditExtended => '完整';

  @override
  String get adminRouteAuditMinimal => '精簡';

  @override
  String get adminTransactionPhotoStorage => '交易照片儲存';

  @override
  String get adminPhotoStorageDefault => '預設';

  @override
  String get adminPhotoStorageLocal => '本機';

  @override
  String get adminPhotoStorageS3 => 'S3';

  @override
  String get adminTransactionPhotoMaxMb => '交易照片上限（MB）';

  @override
  String get adminStockAutoUpdateEnabled => '股價自動更新';

  @override
  String get adminStockAutoUpdateIntervalMin => '更新間隔（分鐘）';

  @override
  String get adminSaved => '已儲存';

  @override
  String get adminOperationsTitle => '維運動作';

  @override
  String get adminRunStockUpdate => '立即更新股價';

  @override
  String get adminCompressPhotos => '壓縮照片';

  @override
  String get adminEncryptPhotos => '加密照片';

  @override
  String get adminServerTime => '伺服器時間';

  @override
  String get adminNtpSync => 'NTP 同步';

  @override
  String adminStockUpdateResult(Object updated) {
    return '更新完成：$updated 筆';
  }

  @override
  String adminPhotoCompressResult(Object recompressed) {
    return '壓縮完成：$recompressed 張';
  }

  @override
  String adminPhotoEncryptResult(Object encrypted) {
    return '加密完成：$encrypted 張';
  }

  @override
  String adminNtpSynced(Object offset) {
    return '已同步，偏移 $offset ms';
  }

  @override
  String get adminAddUser => '新增使用者';

  @override
  String get adminUserCreated => '已建立使用者';

  @override
  String get adminResetPassword => '重設密碼';

  @override
  String get adminPasswordReset => '密碼已重設';

  @override
  String get adminRoleChanged => '已更新權限';

  @override
  String get adminDeleteUser => '刪除使用者';

  @override
  String adminDeleteUserConfirm(Object email) {
    return '確定要刪除「$email」嗎？';
  }

  @override
  String get adminUserDeleted => '已刪除使用者';

  @override
  String get adminNoUsers => '尚無使用者';

  @override
  String get adminRemoveAdmin => '取消管理員';

  @override
  String get adminMakeAdmin => '設為管理員';

  @override
  String get adminRoleChangeTitle => '調整使用者角色';

  @override
  String adminRoleChangeQuestion(Object email, Object role) {
    return '確定將「$email」設為$role？';
  }

  @override
  String get adminRoleChangeUser => '一般使用者';

  @override
  String get adminRoleChangeReadonly => '一般管理員';

  @override
  String get adminRoleChangeSuper => '超級管理員';

  @override
  String get adminRoleChangeLastAdmin => '無法撤銷：這是系統最後一位管理員。';

  @override
  String get adminRoleChangeLastSuperAdmin =>
      '無法降級：這是系統最後一位超級管理員，降級後將無人能執行變更操作。';

  @override
  String get adminPasswordTooShort => '密碼至少 8 個字元';

  @override
  String get adminNoLoginAudit => '尚無登入紀錄';

  @override
  String get adminLoginSuccess => '成功';

  @override
  String get adminLoginFailed => '失敗';

  @override
  String get adminScreenSubtitle => '系統設定與使用者管理';

  @override
  String get shellCloseMenu => '關閉選單';

  @override
  String get shellMainNav => '主導覽列';

  @override
  String get shellCollapseSidebar => '收合側邊欄';

  @override
  String get shellExpandSidebar => '展開側邊欄';

  @override
  String get featuresOfflineOfflineQueued => '已離線儲存，恢復連線後會自動同步';

  @override
  String get featuresOfflineOfflineNotice => '目前離線中，新增的交易會先存在本機';

  @override
  String featuresOfflinePendingSync(Object count) {
    return '待同步 $count 筆交易';
  }

  @override
  String featuresOfflineSyncFailedToast(Object count) {
    return '有 $count 筆交易同步失敗，請選擇重試或捨棄';
  }

  @override
  String featuresOfflineItemFailed(Object message) {
    return '同步失敗：$message';
  }

  @override
  String get featuresOfflineRetry => '重試';

  @override
  String get featuresOfflineDiscard => '捨棄';

  @override
  String get featuresOfflinePageTitle => '目前離線';

  @override
  String get featuresOfflinePageBody =>
      '請在網路恢復後再開啟其他頁面。如果交易畫面已開啟，可先儲存支援離線的交易，瀏覽器會在恢復連線後同步。';

  @override
  String get featuresOfflinePageAction => '連線後返回交易記錄';

  @override
  String get featuresPwaInstallTitle => '安裝 AssetPilot';

  @override
  String get featuresPwaInstallHint => '安裝到主畫面，像 App 一樣開啟並支援離線記帳';

  @override
  String get featuresPwaInstallAction => '安裝';

  @override
  String get featuresOfflineListUnavailable =>
      '目前離線，無法載入交易清單；離線新增的交易會在恢復連線後自動同步。';

  @override
  String get featuresOfflineSaveFailed =>
      '無法在此瀏覽器儲存離線資料（可能為隱私模式或儲存空間已滿），請檢查網路後重試。';

  @override
  String featuresOfflineQueuedPhotosSkipped(Object count) {
    return '已離線儲存；已選 $count 張照片不會上傳，恢復連線後可再補上';
  }

  @override
  String get navCalendar => '行事曆';

  @override
  String get featuresCalendarTitle => '行事曆';

  @override
  String get featuresCalendarSubtitle => '查看交易、股利日期與固定收支排程';

  @override
  String get featuresCalendarMonth => '月';

  @override
  String get featuresCalendarWeek => '週';

  @override
  String get featuresCalendarToday => '今天';

  @override
  String get featuresCalendarViewMode => '行事曆檢視模式';

  @override
  String get featuresCalendarPrevious => '上一個期間';

  @override
  String get featuresCalendarNext => '下一個期間';

  @override
  String get featuresCalendarLoadFailed => '行事曆資料載入失敗，請稍後重試。';

  @override
  String featuresCalendarEventCount(Object count) {
    return '共 $count 個項目';
  }

  @override
  String get featuresCalendarNoEvents => '當天沒有項目';

  @override
  String get featuresCalendarAddTransaction => '新增當日交易';

  @override
  String featuresCalendarTransactionCount(Object count) {
    return '$count 筆交易';
  }

  @override
  String featuresCalendarDividendCount(Object count) {
    return '$count 筆股利';
  }

  @override
  String featuresCalendarRecurringCount(Object count) {
    return '$count 筆排程';
  }

  @override
  String featuresCalendarIncomeAmount(Object amount) {
    return '收入 $amount';
  }

  @override
  String featuresCalendarExpenseAmount(Object amount) {
    return '支出 $amount';
  }

  @override
  String get featuresCalendarTransaction => '交易';

  @override
  String get featuresCalendarDividend => '股利';

  @override
  String get featuresCalendarReadOnlySchedule => '固定收支（唯讀）';

  @override
  String get featuresCalendarRecurringIncome => '預計收入';

  @override
  String get featuresCalendarRecurringExpense => '預計支出';

  @override
  String get featuresCalendarShares => '股';

  @override
  String get featuresCalendarEventTypesIncome => '收入';

  @override
  String get featuresCalendarEventTypesExpense => '支出';

  @override
  String get featuresCalendarEventTypesTransfer => '轉帳';

  @override
  String get navApiIntegration => 'API 整合';

  @override
  String get commonRefresh => '重新整理';

  @override
  String get commonCopy => '複製';

  @override
  String get commonCopied => '已複製！';

  @override
  String get settingsApiIntegrationTitle => 'API 整合設定';

  @override
  String get settingsApiIntegrationDescription =>
      '建立 API Token 供第三方服務呼叫 REST API，並透過 Webhook 訂閱交易異動事件。';

  @override
  String get settingsApiIntegrationTokenTitle => 'API Token';

  @override
  String get settingsApiIntegrationTokenDescription =>
      '權杖可設定權限範圍，明文僅顯示一次，請在建立後立即妥善保存。每個帳號最多 20 組啟用中的權杖。';

  @override
  String get settingsApiIntegrationTokenCreateTitle => '建立新 Token';

  @override
  String get settingsApiIntegrationTokenNameLabel => '名稱';

  @override
  String get settingsApiIntegrationTokenNamePlaceholder => '例如：個人自動化腳本';

  @override
  String get settingsApiIntegrationTokenExpiresAtLabel => '到期時間（未填預設 90 天）';

  @override
  String get settingsApiIntegrationTokenScopesLabel => '權限範圍';

  @override
  String get settingsApiIntegrationTokenCreateButton => '建立 Token';

  @override
  String get settingsApiIntegrationTokenCreating => '建立中…';

  @override
  String get settingsApiIntegrationTokenListTitle => '我的 API Token';

  @override
  String get settingsApiIntegrationTokenNoItems => '尚未建立任何 API Token';

  @override
  String get settingsApiIntegrationTokenStatusActive => '啟用中';

  @override
  String get settingsApiIntegrationTokenStatusExpired => '已過期';

  @override
  String get settingsApiIntegrationTokenStatusRevoked => '已撤銷';

  @override
  String get settingsApiIntegrationTokenRevokeButton => '撤銷';

  @override
  String get settingsApiIntegrationTokenRevokeConfirm =>
      '確定要撤銷這個 API Token 嗎？撤銷後使用此權杖的呼叫將立即被拒絕。';

  @override
  String get settingsApiIntegrationTokenRevoked => 'API Token 已撤銷';

  @override
  String get settingsApiIntegrationTokenModalTitle => 'API Token 已建立';

  @override
  String get settingsApiIntegrationTokenModalWarning =>
      '此權杖僅顯示這一次，請立即複製並妥善保存；關閉後將無法再次查看明文。';

  @override
  String get settingsApiIntegrationTokenNameRequired => '請輸入名稱';

  @override
  String get settingsApiIntegrationTokenScopeRequired => '請至少勾選一個權限範圍';

  @override
  String get settingsApiIntegrationColName => '名稱';

  @override
  String get settingsApiIntegrationColPrefix => '權杖前綴';

  @override
  String get settingsApiIntegrationColScopes => '權限範圍';

  @override
  String get settingsApiIntegrationColStatus => '狀態';

  @override
  String get settingsApiIntegrationColCreatedAt => '建立時間';

  @override
  String get settingsApiIntegrationColLastUsedAt => '最後使用時間';

  @override
  String get settingsApiIntegrationColExpiresAt => '到期時間';

  @override
  String get settingsApiIntegrationColActions => '操作';

  @override
  String get settingsApiIntegrationNeverUsed => '尚未使用';

  @override
  String get settingsApiIntegrationNeverExpires => '永不過期';

  @override
  String get settingsApiIntegrationScopeTransactionsRead => '讀取交易';

  @override
  String get settingsApiIntegrationScopeTransactionsWrite => '新增交易';

  @override
  String get settingsApiIntegrationScopeAccountsRead => '讀取帳戶';

  @override
  String get settingsApiIntegrationScopeAccountsWrite => '新增帳戶';

  @override
  String get settingsApiIntegrationScopeCategoriesRead => '讀取分類';

  @override
  String get settingsApiIntegrationScopeCategoriesWrite => '管理分類';

  @override
  String get settingsApiIntegrationScopeWebhooksManage => '管理 Webhook';

  @override
  String get settingsApiIntegrationWebhookTitle => 'Webhook 訂閱';

  @override
  String get settingsApiIntegrationWebhookDescription =>
      '訂閱交易異動事件；目標網址必須為公開 HTTPS，且不得指向本機或內部網路。';

  @override
  String get settingsApiIntegrationWebhookCreateTitle => '建立新訂閱';

  @override
  String get settingsApiIntegrationWebhookUrlLabel => '目標網址';

  @override
  String get settingsApiIntegrationWebhookUrlPlaceholder =>
      '例如：https://example.com/hooks/assetpilot';

  @override
  String get settingsApiIntegrationWebhookEventsLabel => '事件類型';

  @override
  String get settingsApiIntegrationWebhookActiveLabel => '啟用此訂閱';

  @override
  String get settingsApiIntegrationWebhookCreateButton => '建立訂閱';

  @override
  String get settingsApiIntegrationWebhookSaveButton => '儲存變更';

  @override
  String get settingsApiIntegrationWebhookCancelEdit => '取消編輯';

  @override
  String get settingsApiIntegrationWebhookListTitle => '我的 Webhook 訂閱';

  @override
  String get settingsApiIntegrationWebhookNoItems => '尚未建立任何 Webhook 訂閱';

  @override
  String get settingsApiIntegrationColUrl => '目標網址';

  @override
  String get settingsApiIntegrationColEvents => '事件類型';

  @override
  String get settingsApiIntegrationColEnabled => '狀態';

  @override
  String get settingsApiIntegrationColLastSuccess => '上次成功';

  @override
  String get settingsApiIntegrationColLastFailure => '上次失敗';

  @override
  String get settingsApiIntegrationWebhookEnabled => '啟用中';

  @override
  String get settingsApiIntegrationWebhookDisabled => '已停用';

  @override
  String get settingsApiIntegrationWebhookEditButton => '編輯';

  @override
  String get settingsApiIntegrationWebhookDeleteButton => '刪除';

  @override
  String get settingsApiIntegrationWebhookDeleteConfirm =>
      '確定要刪除這個 Webhook 訂閱嗎？相關投遞紀錄也會一併刪除，且無法復原。';

  @override
  String get settingsApiIntegrationWebhookSecretModalTitle => 'Webhook 簽章密鑰';

  @override
  String get settingsApiIntegrationWebhookSecretModalWarning =>
      '此簽章密鑰僅顯示這一次，請立即複製並妥善保存；關閉後將無法再次取回。';

  @override
  String get settingsApiIntegrationWebhookSignatureHeaderLabel => '簽章標頭格式';

  @override
  String get settingsApiIntegrationWebhookSignatureHint =>
      '簽章內容為時間戳、半角句點與原始請求內容的 HMAC-SHA256；請比對時間戳（容忍 5 分鐘）以抵抗重放攻擊。';

  @override
  String get settingsApiIntegrationDeliveryTitle => '投遞紀錄';

  @override
  String get settingsApiIntegrationDeliveryDescription =>
      '查看最近的 Webhook 投遞結果與失敗原因。';

  @override
  String get settingsApiIntegrationDeliveryFilterLabel => '篩選訂閱';

  @override
  String get settingsApiIntegrationDeliveryAllSubscriptions => '全部訂閱';

  @override
  String get settingsApiIntegrationDeliveryNoItems => '尚無投遞紀錄';

  @override
  String get settingsApiIntegrationDeliveryStatusPending => '待投遞';

  @override
  String get settingsApiIntegrationDeliveryStatusSuccess => '成功';

  @override
  String get settingsApiIntegrationDeliveryStatusFailed => '失敗';

  @override
  String get settingsApiIntegrationColEventType => '事件類型';

  @override
  String get settingsApiIntegrationColAttempts => '嘗試次數';

  @override
  String get settingsApiIntegrationColStatusCode => '狀態碼';

  @override
  String get settingsApiIntegrationColDeliveredAt => '投遞時間';

  @override
  String get settingsApiIntegrationColError => '錯誤訊息';

  @override
  String get settingsApiIntegrationEventCreated => '交易新增';

  @override
  String get settingsApiIntegrationEventUpdated => '交易修改';

  @override
  String get settingsApiIntegrationEventDeleted => '交易刪除';

  @override
  String get settingsApiIntegrationLoadTokensFailed => '載入 API Token 失敗';

  @override
  String get settingsApiIntegrationLoadWebhooksFailed => '載入 Webhook 訂閱失敗';

  @override
  String get settingsApiIntegrationLoadDeliveriesFailed => '載入投遞紀錄失敗';

  @override
  String get settingsApiIntegrationCreateTokenFailed => '建立 API Token 失敗';

  @override
  String get settingsApiIntegrationRevokeTokenFailed => '撤銷 API Token 失敗';

  @override
  String get settingsApiIntegrationCreateWebhookFailed => '建立 Webhook 訂閱失敗';

  @override
  String get settingsApiIntegrationUpdateWebhookFailed => '更新 Webhook 訂閱失敗';

  @override
  String get settingsApiIntegrationDeleteWebhookFailed => '刪除 Webhook 訂閱失敗';

  @override
  String get settingsApiIntegrationUrlRequired => '請輸入目標網址';

  @override
  String get settingsApiIntegrationEventRequired => '請至少勾選一個事件類型';

  @override
  String get settingsApiIntegrationCloseConfirm => '我已複製，關閉視窗';

  @override
  String get settingsApiIntegrationCopyFailed =>
      '複製失敗（此環境可能不允許自動複製），請手動選取上方內容複製';

  @override
  String get navLedgers => '共享帳本';

  @override
  String get ledgerTitle => '帳本共享管理';

  @override
  String get ledgerDescription => '建立空白共享帳本、邀請成員並管理存取權限。';

  @override
  String get ledgerActiveLedger => '目前帳本';

  @override
  String get ledgerPersonal => '個人帳本';

  @override
  String get ledgerManage => '管理帳本';

  @override
  String get ledgerLoadError => '無法載入帳本。';

  @override
  String get ledgerCreate => '建立空白共享帳本';

  @override
  String get ledgerCreateName => '帳本名稱';

  @override
  String get ledgerCreateButton => '建立帳本';

  @override
  String get ledgerCreated => '共享帳本已建立。';

  @override
  String get ledgerCreateError => '無法建立帳本。';

  @override
  String get ledgerInvited => '邀請信已寄出。';

  @override
  String get ledgerInviteAccepted => '已接受帳本邀請。';

  @override
  String get ledgerError => '無法完成此操作。';

  @override
  String get ledgerRemoveConfirm => '確定要將此成員移出帳本嗎？';

  @override
  String get ledgerTransferConfirm => '確定將帳本擁有權移交給此成員？你將改為編輯者。';

  @override
  String get ledgerOwnerTransferred => '帳本擁有權已移交。';

  @override
  String get ledgerLeaveConfirm => '確定離開此帳本？離開後將立即失去存取權。';

  @override
  String get ledgerLeft => '你已離開帳本。';

  @override
  String get ledgerInviteInstructions => '你收到共享帳本邀請。請使用收到邀請的電子郵件帳號登入。';

  @override
  String get ledgerAcceptInvite => '接受邀請';

  @override
  String get ledgerEmptySharedNotice => '共享帳本不會自動複製個人資料。選取此帳本時新增的投資資料會對其成員可見。';

  @override
  String get ledgerMembers => '成員';

  @override
  String get ledgerLeave => '離開帳本';

  @override
  String get ledgerInviteEmail => '成員電子郵件';

  @override
  String get ledgerRole => '存取權限';

  @override
  String get ledgerOwner => '擁有者';

  @override
  String get ledgerEditor => '編輯者';

  @override
  String get ledgerViewer => '檢視者（唯讀）';

  @override
  String get ledgerSendInvite => '寄送邀請';

  @override
  String get ledgerPersonalOnly => '這是你的私人帳本。建立共享帳本後即可邀請成員。';

  @override
  String get ledgerNoMembers => '找不到成員。';

  @override
  String get ledgerChangeRole => '變更角色';

  @override
  String get ledgerTransferOwner => '移交擁有權';

  @override
  String get ledgerRemove => '移除';

  @override
  String get ledgerPendingInvitations => '待處理邀請';

  @override
  String get ledgerNoInvitations => '目前沒有待處理邀請。';

  @override
  String get ledgerInvitationExpires => '到期日';

  @override
  String get ledgerRevoke => '撤銷邀請';

  @override
  String get ledgerAudit => '近期活動';

  @override
  String get ledgerNoAudit => '尚無活動紀錄。';

  @override
  String get ledgerLastOwnerNotice => '擁有者離開帳本或刪除帳號前，必須先移交擁有權。';

  @override
  String get ledgerSwitchTitle => '切換帳本';

  @override
  String get ledgerSwitchHint => '切換後的新增與查詢都會套用到這個帳本。';

  @override
  String get ledgerCurrent => '目前帳本';

  @override
  String get ledgerRoleLabel => '我的角色';

  @override
  String get ledgerReadOnlyNotice => '此帳本為唯讀，你只能檢視資料。';

  @override
  String get ledgerSwitchFailed => '無法切換帳本，請稍後再試。';

  @override
  String get ledgerNoLedger => '找不到可存取的帳本。';

  @override
  String get navReconciliation => '銀行對帳匯入';

  @override
  String get featuresReconciliationTitle => '銀行／券商對帳匯入';

  @override
  String get featuresReconciliationSubtitle =>
      '匯入 OFX 或 CSV 對帳檔，與帳本交易比對並列出三類差異：帳本有對帳單無、對帳單有帳本無、金額不符。';

  @override
  String get featuresReconciliationImportSection => '匯入對帳檔';

  @override
  String get featuresReconciliationImportHint =>
      '支援 OFX 1.x／2.x 與銀行、券商 CSV；匯入為整批原子化，任何一列解析失敗即整批取消。';

  @override
  String get featuresReconciliationImportFile => '對帳檔';

  @override
  String get featuresReconciliationImportFileFormats =>
      '可接受 .ofx、.qfx、.csv、.txt';

  @override
  String get featuresReconciliationImportAccount => '限定帳戶';

  @override
  String get featuresReconciliationImportAllAccounts => '全部帳戶';

  @override
  String get featuresReconciliationImportSubmit => '開始匯入並比對';

  @override
  String get featuresReconciliationImportRunning => '匯入中…';

  @override
  String get featuresReconciliationImportAtomicNote =>
      '整批原子化：失敗會全部回滾，不會留下半套資料。';

  @override
  String get featuresReconciliationProfileSection => 'CSV 欄位對應';

  @override
  String get featuresReconciliationProfileSaved => '已儲存的對應設定';

  @override
  String get featuresReconciliationProfileUseDraft => '使用下方設定（不儲存）';

  @override
  String get featuresReconciliationProfileTemplate => '常用樣板';

  @override
  String get featuresReconciliationProfileChooseTemplate => '選擇樣板…';

  @override
  String get featuresReconciliationProfileAmountSign => '金額正負號語意';

  @override
  String get featuresReconciliationProfileAmountSignSigned => '負值為支出（銀行對帳單）';

  @override
  String get featuresReconciliationProfileAmountSignCreditCard =>
      '正值為消費（信用卡帳單）';

  @override
  String get featuresReconciliationProfileDateFormat => '日期格式';

  @override
  String get featuresReconciliationProfileDateFormatAuto => '自動判定';

  @override
  String get featuresReconciliationProfileDelimiter => '分隔符號';

  @override
  String get featuresReconciliationProfileDelimiterComma => '逗號（,）';

  @override
  String get featuresReconciliationProfileDelimiterSemicolon => '分號（;）';

  @override
  String get featuresReconciliationProfileDelimiterTab => 'Tab';

  @override
  String get featuresReconciliationProfileSkipRows => '略過前導列數';

  @override
  String get featuresReconciliationProfileHasHeader => '第一列為標題列';

  @override
  String get featuresReconciliationProfileDateColumn => '日期欄位名稱';

  @override
  String get featuresReconciliationProfileAmountColumn => '金額欄位名稱';

  @override
  String get featuresReconciliationProfileDescriptionColumn => '摘要欄位名稱';

  @override
  String get featuresReconciliationProfileDebitColumn => '借方金額欄位名稱';

  @override
  String get featuresReconciliationProfileCreditColumn => '貸方金額欄位名稱';

  @override
  String get featuresReconciliationProfileFitidColumn => '交易識別碼欄位名稱（選填）';

  @override
  String get featuresReconciliationProfileColumnHint =>
      '金額可填單一「金額」欄，或改用「借方／貸方」兩個欄位（二選一）。欄位名稱需與 CSV 標題完全一致。';

  @override
  String get featuresReconciliationProfileName => '設定名稱';

  @override
  String get featuresReconciliationProfileNamePlaceholder => '例如：某銀行信用卡帳單';

  @override
  String get featuresReconciliationProfileSave => '儲存此對應';

  @override
  String get featuresReconciliationProfileDelete => '刪除此對應';

  @override
  String get featuresReconciliationResultTitle => '對帳結果摘要';

  @override
  String get featuresReconciliationResultFilename => '檔案';

  @override
  String get featuresReconciliationResultPeriod => '對帳期間';

  @override
  String get featuresReconciliationResultMatched => '配對情形';

  @override
  String featuresReconciliationResultMatchedValue(
    Object ledger,
    Object matched,
    Object statement,
  ) {
    return '成功配對 $matched 筆（對帳單 $statement 筆、帳本 $ledger 筆）';
  }

  @override
  String featuresReconciliationResultSkipped(Object detail) {
    return '略過的交易型別：$detail';
  }

  @override
  String get featuresReconciliationDiffTitle => '差異明細';

  @override
  String get featuresReconciliationDiffEmpty => '沒有差異：帳本與對帳單完全一致。';

  @override
  String featuresReconciliationDiffCount(Object count) {
    return '$count 筆';
  }

  @override
  String get featuresReconciliationDiffNone => '此類別沒有差異。';

  @override
  String get featuresReconciliationDiffColumnsDate => '日期';

  @override
  String get featuresReconciliationDiffColumnsLedger => '帳本金額';

  @override
  String get featuresReconciliationDiffColumnsStatement => '對帳單金額';

  @override
  String get featuresReconciliationDiffColumnsDifference => '差額';

  @override
  String get featuresReconciliationDiffColumnsReference => '來源';

  @override
  String featuresReconciliationDiffStatementLine(Object line) {
    return '對帳單第 $line 列';
  }

  @override
  String get featuresReconciliationDiffLedgerRecord => '帳本紀錄';

  @override
  String get featuresReconciliationDiffLedgerOnly => '帳本有、對帳單無';

  @override
  String get featuresReconciliationDiffStatementOnly => '對帳單有、帳本無';

  @override
  String get featuresReconciliationDiffAmountMismatch => '金額不符';

  @override
  String get featuresReconciliationSourceBank => '銀行';

  @override
  String get featuresReconciliationSourceCreditCard => '信用卡';

  @override
  String get featuresReconciliationSourceInvestment => '券商';

  @override
  String get featuresReconciliationHistoryTitle => '對帳歷史';

  @override
  String get featuresReconciliationHistoryEmpty => '尚無對帳紀錄。';

  @override
  String get featuresReconciliationHistoryColumnsTime => '時間';

  @override
  String get featuresReconciliationHistoryColumnsSource => '來源';

  @override
  String get featuresReconciliationHistoryColumnsPeriod => '期間';

  @override
  String get featuresReconciliationHistoryColumnsCounts => '差異筆數';

  @override
  String get featuresReconciliationHistoryColumnsActions => '操作';

  @override
  String featuresReconciliationHistoryCountsValue(
    Object ledgerOnly,
    Object mismatch,
    Object statementOnly,
  ) {
    return '金額不符 $mismatch、對帳單獨有 $statementOnly、帳本獨有 $ledgerOnly';
  }

  @override
  String get featuresReconciliationHistoryView => '查看差異';

  @override
  String get featuresReconciliationHistoryViewing => '檢視中';

  @override
  String featuresReconciliationMessagesImportDone(Object filename) {
    return '已匯入並完成比對：$filename';
  }

  @override
  String get featuresReconciliationMessagesImportFailed => '匯入失敗，未寫入任何資料。';

  @override
  String featuresReconciliationMessagesRowError(Object line, Object reason) {
    return '第 $line 列：$reason';
  }

  @override
  String get featuresReconciliationMessagesChooseFile => '請先選擇對帳檔。';

  @override
  String get featuresReconciliationMessagesMissingDateColumn => '請設定日期欄位名稱。';

  @override
  String get featuresReconciliationMessagesMissingAmountColumn =>
      '請設定金額欄位，或借方／貸方欄位。';

  @override
  String get featuresReconciliationMessagesConflictingAmountColumn =>
      '金額欄與借方／貸方欄只能二選一。';

  @override
  String get featuresReconciliationMessagesProfileNameRequired => '請輸入對應設定的名稱。';

  @override
  String featuresReconciliationMessagesProfileSaved(Object name) {
    return '已儲存對應設定：$name';
  }

  @override
  String get featuresReconciliationMessagesProfileSaveFailed => '儲存對應設定失敗。';

  @override
  String get featuresReconciliationMessagesProfileDeleted => '已刪除對應設定。';

  @override
  String get featuresReconciliationMessagesProfileDeleteFailed => '刪除對應設定失敗。';

  @override
  String get featuresReconciliationMessagesSessionLoadFailed => '讀取對帳結果失敗。';

  @override
  String get featuresReconciliationTemplatesSignedAmount => '單一金額欄（負值為支出）';

  @override
  String get featuresReconciliationTemplatesDebitCredit => '借方／貸方兩欄';

  @override
  String get featuresReconciliationTemplatesCreditCard => '信用卡帳單（正值為消費）';

  @override
  String get featuresReportsBaseCurrencyLabel => '基準幣別';

  @override
  String featuresReportsRateSource(Object source, Object time) {
    return '匯率來源：$source（$time）';
  }

  @override
  String get featuresReportsRateSourceIdentity => '基準幣別為 TWD，無須換算';

  @override
  String get featuresReportsRateSourceManual => '手動輸入匯率';

  @override
  String get featuresReportsRateSourceApi => '全球即時匯率 API（沿用既有快取）';

  @override
  String get featuresReportsRateSourceDefault => '系統預設匯率（尚未設定該幣別）';

  @override
  String get featuresReportsExportCsv => '匯出 CSV';

  @override
  String get featuresReportsExporting => '匯出中...';

  @override
  String get featuresReportsRateTimestampUnavailable => '未提供時間戳（系統預設匯率）';

  @override
  String get featuresReportsHeatmapRangeLabel => '顯示範圍';

  @override
  String get featuresReportsHeatmapRollingYear => '最近一年';

  @override
  String featuresReportsHeatmapYearOption(Object year) {
    return '$year 年';
  }

  @override
  String get featuresReportsHeatmapExpenseTitle => '消費熱力圖';

  @override
  String get featuresReportsHeatmapIncomeTitle => '收入熱力圖';

  @override
  String featuresReportsHeatmapSummary(Object days, Object total) {
    return '$days 天有紀錄，合計 $total';
  }

  @override
  String featuresReportsHeatmapMaxDay(Object amount, Object date) {
    return '單日最高 $amount（$date）';
  }

  @override
  String get featuresReportsHeatmapLess => '少';

  @override
  String get featuresReportsHeatmapMore => '多';

  @override
  String get featuresReportsHeatmapNoRecord => '沒有紀錄';

  @override
  String featuresReportsHeatmapCellLabel(Object date, Object amount) {
    return '$date：$amount';
  }

  @override
  String featuresReportsHeatmapCellActionLabel(
    Object date,
    Object amount,
    Object action,
  ) {
    return '$date：$amount，$action';
  }

  @override
  String featuresReportsHeatmapChartLabel(
    Object title,
    Object from,
    Object to,
  ) {
    return '$title，$from 至 $to';
  }

  @override
  String get featuresReportsHeatmapHint =>
      '顏色越濃代表當天金額越高。點有顏色的格子可查看當天交易（觸控螢幕先點一下看金額，再點一下開啟），也可以用方向鍵選日期、按 Enter 開啟。';

  @override
  String get featuresReportsHeatmapLoadFailed => '熱力圖載入失敗，請稍後再試。';

  @override
  String get navGoals => '目標儲蓄';

  @override
  String get featuresGoalsSavingsTitle => '儲蓄目標';

  @override
  String get featuresGoalsRepaymentTitle => '還款計畫';

  @override
  String get featuresGoalsAddGoal => '新增目標';

  @override
  String get featuresGoalsAddPlan => '新增還款計畫';

  @override
  String get featuresGoalsEditGoal => '編輯目標';

  @override
  String get featuresGoalsDeleteGoal => '刪除目標';

  @override
  String get featuresGoalsEditPlan => '編輯還款計畫';

  @override
  String get featuresGoalsDeletePlan => '刪除還款計畫';

  @override
  String get featuresGoalsNewGoal => '新增儲蓄目標';

  @override
  String get featuresGoalsNewPlan => '新增還款計畫';

  @override
  String get featuresGoalsNoGoals => '尚未建立儲蓄目標';

  @override
  String get featuresGoalsNoPlans => '尚未建立還款計畫';

  @override
  String get featuresGoalsGoalNameLabel => '目標名稱 *';

  @override
  String get featuresGoalsPlanNameLabel => '計畫名稱 *';

  @override
  String get featuresGoalsTargetAmountLabel => '目標金額 *';

  @override
  String get featuresGoalsTargetDateInputLabel => '目標日期 *';

  @override
  String get featuresGoalsTargetDateLabel => '目標日期';

  @override
  String get featuresGoalsPrincipalLabel => '本金 *';

  @override
  String get featuresGoalsRateLabel => '年利率（%）';

  @override
  String get featuresGoalsPeriodsLabel => '期數（月）*';

  @override
  String get featuresGoalsStartDateLabel => '首次應繳日 *';

  @override
  String get featuresGoalsLinkTypeLabel => '綁定來源';

  @override
  String get featuresGoalsLinkNone => '不綁定';

  @override
  String get featuresGoalsLinkAccountOption => '綁定帳戶餘額';

  @override
  String get featuresGoalsLinkCategoryOption => '綁定分類支出';

  @override
  String featuresGoalsLinkAccount(Object name) {
    return '帳戶：$name';
  }

  @override
  String featuresGoalsLinkCategory(Object name) {
    return '分類：$name';
  }

  @override
  String get featuresGoalsAccountLabel => '帳戶';

  @override
  String get featuresGoalsCategoryLabel => '分類';

  @override
  String get featuresGoalsSelectPlaceholder => '請選擇';

  @override
  String featuresGoalsProgressLabel(Object name) {
    return '$name 進度';
  }

  @override
  String featuresGoalsPlanProgressLabel(Object name) {
    return '$name 還款進度';
  }

  @override
  String featuresGoalsProgressSummary(Object percent, Object remaining) {
    return '已存 $percent%（尚缺 $remaining）';
  }

  @override
  String featuresGoalsPlanProgressSummary(Object elapsed, Object total) {
    return '時程已到期 $elapsed／$total 期';
  }

  @override
  String get featuresGoalsBadgeAchieved => '已達成';

  @override
  String get featuresGoalsBadgeBehind => '進度落後';

  @override
  String get featuresGoalsBadgeOverdue => '已逾期';

  @override
  String get featuresGoalsBadgeOnTrack => '進度正常';

  @override
  String get featuresGoalsBadgeRepaid => '期程結束';

  @override
  String featuresGoalsProjectedDate(Object date) {
    return '預估達成日：$date';
  }

  @override
  String get featuresGoalsProjectedUnavailable => '需有存款進度';

  @override
  String featuresGoalsRequiredDaily(Object amount) {
    return '每日需存 $amount';
  }

  @override
  String featuresGoalsPlanTerms(Object principal, Object rate, Object periods) {
    return '本金 $principal · 年利率 $rate% · $periods 期';
  }

  @override
  String get featuresGoalsMonthlyPayment => '每月應繳';

  @override
  String get featuresGoalsTotalPayment => '還款總額';

  @override
  String featuresGoalsTotalInterest(Object amount) {
    return '利息總額 $amount';
  }

  @override
  String get featuresGoalsRemainingBalance => '剩餘本金';

  @override
  String featuresGoalsNextDue(Object date, Object amount) {
    return '下期 $date · $amount';
  }

  @override
  String get featuresGoalsFinalDue => '最後一期';

  @override
  String get featuresGoalsViewSchedule => '查看攤還表';

  @override
  String featuresGoalsScheduleTitle(Object name) {
    return '$name 攤還表';
  }

  @override
  String get featuresGoalsScheduleTitleFallback => '攤還表';

  @override
  String featuresGoalsScheduleCaption(Object name) {
    return '$name 各期還款明細';
  }

  @override
  String get featuresGoalsTablePeriod => '期數';

  @override
  String get featuresGoalsTableDueDate => '應繳月';

  @override
  String get featuresGoalsTablePayment => '應繳金額';

  @override
  String get featuresGoalsTablePrincipal => '本金';

  @override
  String get featuresGoalsTableInterest => '利息';

  @override
  String get featuresGoalsTableBalance => '剩餘本金';

  @override
  String get featuresGoalsPreviewTitle => '攤還試算';

  @override
  String get featuresGoalsSaveError => '儲存失敗，請稍後再試';

  @override
  String featuresGoalsDeleteGoalConfirm(Object name) {
    return '確定刪除「$name」？';
  }

  @override
  String featuresGoalsDeletePlanConfirm(Object name) {
    return '確定刪除「$name」？';
  }

  @override
  String get dashboardGoalRemindersTitle => '目標進度提醒';

  @override
  String get dashboardGoalRemindersSubtitle => '進度落後的儲蓄目標會在此提醒';

  @override
  String get dashboardGoalRemindersAllOnTrack => '所有儲蓄目標進度正常';

  @override
  String dashboardGoalRemindersBehind(
    Object percent,
    Object amount,
    Object days,
  ) {
    return '已存 $percent%，尚缺 $amount，剩 $days 天';
  }

  @override
  String dashboardGoalRemindersOverdue(
    Object percent,
    Object amount,
    Object date,
  ) {
    return '已存 $percent%，尚缺 $amount，已過目標日 $date';
  }

  @override
  String get dashboardGoalRemindersManage => '管理目標儲蓄';

  @override
  String get dashboardPersonalizeModulesGoalReminders => '目標進度提醒';

  @override
  String get featuresGoalsPlanProgressNote => '期數依首次應繳日推算；此計畫尚未記錄實際還款。';

  @override
  String get featuresGoalsScheduleInvalid => '計畫需調整';

  @override
  String get featuresGoalsScheduleInvalidShort => '計畫需調整';

  @override
  String get settingsNotificationsTitle => '推播通知';

  @override
  String get settingsNotificationsDescription =>
      '開啟後，符合條件的事件會即時推播到已訂閱的裝置。此設定不影響 Email 報表通知。';

  @override
  String get settingsNotificationsUnsupported =>
      '此瀏覽器不支援推播通知（需支援 Service Worker 與 Push API）。';

  @override
  String get settingsNotificationsDisabledOnServer =>
      '伺服器尚未啟用 Web Push（缺少 VAPID 金鑰設定）。';

  @override
  String get settingsNotificationsPermissionDenied =>
      '瀏覽器已封鎖通知權限，請在瀏覽器設定中允許本站通知後再試。';

  @override
  String get settingsNotificationsSubscribe => '在此裝置啟用推播';

  @override
  String get settingsNotificationsSubscribing => '啟用中…';

  @override
  String get settingsNotificationsSubscribed => '此裝置已訂閱推播通知。';

  @override
  String get settingsNotificationsSubscribeSuccess => '已在此裝置啟用推播通知。';

  @override
  String settingsNotificationsSubscribeFailed(Object error) {
    return '啟用推播失敗：$error';
  }

  @override
  String get settingsNotificationsUnsubscribe => '解除此裝置訂閱';

  @override
  String get settingsNotificationsUnsubscribeSuccess => '已解除此裝置的推播訂閱。';

  @override
  String settingsNotificationsUnsubscribeFailed(Object error) {
    return '解除訂閱失敗：$error';
  }

  @override
  String get settingsNotificationsCategoriesTitle => '通知類型';

  @override
  String get settingsNotificationsBillDue => '帳單到期';

  @override
  String get settingsNotificationsBillDueHint => '信用卡每月結帳日當天，若當期有新消費就提醒。';

  @override
  String get settingsNotificationsBudgetExceeded => '預算超標';

  @override
  String get settingsNotificationsBudgetExceededHint =>
      '當月某項預算的已用金額超過預算時提醒（每項預算每月一次）。';

  @override
  String get settingsNotificationsDividend => '股利發放';

  @override
  String get settingsNotificationsDividendHint => '股利紀錄的發放日當天提醒。';

  @override
  String get settingsNotificationsDevicesTitle => '已訂閱裝置';

  @override
  String get settingsNotificationsNoDevices => '尚無訂閱裝置。';

  @override
  String get settingsNotificationsDeviceUnknown => '未知裝置';

  @override
  String settingsNotificationsDeviceSubscribedAt(Object date) {
    return '訂閱於 $date';
  }

  @override
  String get settingsNotificationsDeviceDisabled => '已停用（多次發送失敗，請重新訂閱）';

  @override
  String get settingsNotificationsRemoveDevice => '刪除';

  @override
  String get settingsNotificationsDeviceRemoved => '已刪除訂閱裝置。';

  @override
  String settingsNotificationsDeviceRemoveFailed(Object error) {
    return '刪除裝置失敗：$error';
  }

  @override
  String get settingsNotificationsTestTitle => '測試通知';

  @override
  String get settingsNotificationsTestButton => '傳送測試通知';

  @override
  String get settingsNotificationsTestSending => '傳送中…';

  @override
  String settingsNotificationsTestSent(Object delivered) {
    return '測試通知已送出（成功 $delivered 個裝置）。';
  }

  @override
  String get settingsNotificationsTestNoDevice => '請先在此裝置啟用推播，再傳送測試通知。';

  @override
  String settingsNotificationsTestFailed(Object error) {
    return '測試通知發送失敗：$error';
  }

  @override
  String get notificationsPushBillDueTitle => '帳單到期提醒';

  @override
  String get notificationsPushBillDueBody => '有帳單到期，開啟 AssetPilot 查看詳情。';

  @override
  String get notificationsPushBudgetExceededTitle => '預算超標提醒';

  @override
  String get notificationsPushBudgetExceededBody => '有預算超標，開啟 AssetPilot 查看詳情。';

  @override
  String get notificationsPushDividendTitle => '股利發放提醒';

  @override
  String get notificationsPushDividendBody => '有股利發放，開啟 AssetPilot 查看詳情。';

  @override
  String get notificationsPushTestTitle => '測試推播通知';

  @override
  String get notificationsPushTestBody => '如果你看到這則通知，代表此裝置的推播設定正確。';

  @override
  String get navNotifications => '通知設定';

  @override
  String get notificationsPushGenericTitle => 'AssetPilot 通知';

  @override
  String get notificationsPushGenericBody => '有一則通知，開啟 AssetPilot 查看詳情。';

  @override
  String get featuresStocksTransactionsAccountLabel => '交易帳戶';

  @override
  String get featuresStocksTransactionsAccountUnspecified => '未指定';

  @override
  String get featuresSmartAssistLoading => '正在產生分類建議…';

  @override
  String get featuresSmartAssistSuggestionTitle => '分類建議';

  @override
  String get featuresSmartAssistHideSuggestions => '隱藏建議';

  @override
  String get featuresSmartAssistSuggestionNote => '建議僅為提示，不會自動套用；請確認後再選擇分類。';

  @override
  String featuresSmartAssistConfidenceHint(Object percent, Object count) {
    return '信心度 $percent%（依據 $count 筆歷史交易）';
  }

  @override
  String get featuresSmartAssistRecurringTitle => '疑似固定收支';

  @override
  String get featuresSmartAssistRecurringHint =>
      '系統偵測到下列重複交易，可能適合設為固定收支。按下按鈕只會帶入表單，仍需你確認儲存。';

  @override
  String featuresSmartAssistRecurringDetail(
    Object category,
    Object account,
    Object count,
    Object lastDate,
  ) {
    return '分類：$category · 帳戶：$account · 共 $count 筆 · 最近一筆 $lastDate';
  }

  @override
  String featuresSmartAssistConfidenceLabel(Object percent) {
    return '信心度 $percent%';
  }

  @override
  String get featuresSmartAssistDismiss => '不再提示';

  @override
  String get featuresSmartAssistCreateRecurring => '設為固定收支';

  @override
  String get featuresSmartAssistDisabledNotice =>
      '智慧輔助已關閉。你可以在「設定 › 帳號」重新開啟分類建議與固定收支偵測。';

  @override
  String get settingsAccountSmartAssistTitle => '智慧輔助';

  @override
  String get settingsAccountSmartAssistDescription =>
      '新增交易時顯示分類建議，並在固定收支頁提示疑似週期性的交易。建議僅為提示，需你確認後才會寫入。';

  @override
  String get settingsAccountSmartAssistEnable => '啟用分類建議與固定收支偵測';

  @override
  String get featuresSmartAssistFxRateRequired => '請輸入有效匯率後再儲存。';

  @override
  String get featuresTransactionsScanReceipt => '辨識收據';

  @override
  String get featuresTransactionsScanningReceipt => '辨識中…';

  @override
  String get featuresTransactionsOcrHelp =>
      '上傳收據影像後自動辨識金額、日期與店家，結果僅為草稿，確認後才會儲存。';

  @override
  String get featuresTransactionsOcrApplied => '已帶入辨識結果，請確認後儲存';

  @override
  String get featuresTransactionsOcrNoFields => '未能辨識出欄位，請手動輸入';

  @override
  String get featuresTransactionsOcrUnavailable => '此站台未啟用收據辨識，請手動輸入';

  @override
  String featuresTransactionsOcrFailed(Object message) {
    return '辨識失敗，請手動輸入（$message）';
  }

  @override
  String get authRecoveryLink => '無法使用 Passkey？改用復原碼';

  @override
  String get authRecoveryTitle => '帳號復原';

  @override
  String get authRecoverySubtitle => '輸入電子郵件與復原碼，驗證後綁定新的 Passkey。';

  @override
  String get authRecoveryEmail => '電子郵件';

  @override
  String get authRecoveryCode => '復原碼';

  @override
  String get authRecoveryVerify => '驗證復原碼';

  @override
  String get authRecoveryVerifying => '驗證中…';

  @override
  String get authRecoveryRegisterTitle => '綁定新的 Passkey';

  @override
  String get authRecoveryRegisterHint =>
      '完成後會登出所有裝置、解除 Google 連結，並停用 API Token、AI 工具連線、Webhook 與推播通知，需要時可以重新設定。復原碼在新 Passkey 註冊成功後才會失效。';

  @override
  String get authRecoveryDeviceName => '裝置名稱';

  @override
  String get authRecoveryRemoveOthers => '同時移除其他（可能遺失裝置上的）Passkey';

  @override
  String get authRecoveryRegister => '註冊 Passkey 並完成復原';

  @override
  String get authRecoveryRegistering => '處理中…';

  @override
  String get authRecoveryInvalid => '帳號或復原碼不正確';

  @override
  String get authRecoveryTryLater => '目前無法驗證，請稍後再試';

  @override
  String get authRecoveryFailed => '復原失敗，請重新開始';

  @override
  String get authRecoveryCompleteFailed => '復原失敗，請重新開始，也可以先試試用剛建立的 Passkey 登入。';

  @override
  String get authRecoveryUnsupported => '此瀏覽器不支援 Passkey';

  @override
  String get authRecoveryBack => '返回登入';

  @override
  String get authRecoveryDoneTitle => '復原完成';

  @override
  String authRecoveryRevokedTokens(Object tokens) {
    return '已撤銷 $tokens 個 API Token';
  }

  @override
  String authRecoveryRevokedConnections(Object connections) {
    return '已撤銷 $connections 個 AI 工具連線';
  }

  @override
  String authRecoveryRevokedBoth(Object tokens, Object connections) {
    return '已撤銷 $tokens 個 API Token、$connections 個 AI 工具連線';
  }

  @override
  String get authRecoveryUnlinkedGoogle =>
      '已解除 Google 連結。用相同信箱的 Google 帳號登入就會自動連回。';

  @override
  String get authRecoveryGoogleOtherEmail => 'Google 信箱和帳號信箱不同時，請到帳號設定重新綁定。';

  @override
  String authRecoveryDisabledWebhooks(Object webhooks) {
    return '已停用 $webhooks 個 Webhook，請確認網址後再開啟。';
  }

  @override
  String authRecoveryRemovedPushes(Object pushes) {
    return '已關閉 $pushes 個裝置的推播通知，需要時請重新開啟。';
  }

  @override
  String get authRecoveryAdminCheck => '你是超級管理員，請檢查備份目的地、AI 服務網址與其他管理員。';

  @override
  String get authRecoveryGoHome => '前往首頁';

  @override
  String get authRecoveryRecreate => '重新建立';

  @override
  String get authRecoveryOpenSettings => '前往設定';

  @override
  String get settingsAccountRecoveryTitle => '帳號復原碼';

  @override
  String get settingsAccountRecoveryDesc =>
      '當所有 Passkey 遺失時，可用復原碼重新綁定新的 Passkey。每組碼僅能使用一次。';

  @override
  String get settingsAccountRecoveryNotGenerated => '尚未產生復原碼';

  @override
  String settingsAccountRecoveryRemaining(Object count) {
    return '剩餘 $count 組可用';
  }

  @override
  String get settingsAccountRecoveryGenerate => '產生復原碼';

  @override
  String get settingsAccountRecoveryRegenerate => '重新產生';

  @override
  String get settingsAccountRecoveryConfirmRegenerate =>
      '重新產生後，舊的復原碼會立即失效。確定繼續？';

  @override
  String get settingsAccountRecoveryShownOnce => '請立即妥善保存，這些復原碼只會顯示這一次。';

  @override
  String get settingsAccountRecoveryCopy => '複製';

  @override
  String get settingsAccountRecoveryDownload => '下載';

  @override
  String get settingsAccountRecoveryCopied => '已複製';

  @override
  String get settingsAccountRecoveryDone => '我已保存';

  @override
  String get settingsAccountRecoveryFailed => '操作失敗，請重試';

  @override
  String get setupTitle => '初始化 AssetPilot';

  @override
  String get setupSubtitle => '建立第一位管理員並註冊 Passkey。請輸入啟動日誌中顯示的一次性初始化憑證。';

  @override
  String get setupToken => '初始化憑證';

  @override
  String get setupEmail => '管理員 Email';

  @override
  String get setupDisplayName => '顯示名稱';

  @override
  String get setupDeviceName => 'Passkey 裝置名稱（選填）';

  @override
  String get setupBackupReminder => '完成後請至設定頁新增備用 Passkey 或復原碼，避免遺失裝置後無法登入。';

  @override
  String get setupSubmit => '建立管理員並註冊 Passkey';

  @override
  String get setupSubmitting => '初始化中…';

  @override
  String get setupInvalidToken => '初始化憑證不正確或已失效';

  @override
  String get setupTooMany => '嘗試次數過多，請稍後再試';

  @override
  String get setupFailed => '初始化失敗，請重試';

  @override
  String get setupUnsupported => '此瀏覽器或裝置不支援 Passkey';

  @override
  String get setupClosed => '系統已完成初始化';

  @override
  String get setupBackToLogin => '返回登入';

  @override
  String get navTags => '標籤管理';

  @override
  String get featuresTagsTitle => '標籤管理';

  @override
  String get featuresTagsSubtitle => '為收入與支出交易加上多個標籤，跨分類篩選與統計';

  @override
  String get featuresTagsAdd => '新增標籤';

  @override
  String get featuresTagsEdit => '編輯標籤';

  @override
  String get featuresTagsName => '標籤名稱';

  @override
  String get featuresTagsColor => '顏色';

  @override
  String featuresTagsUsage(Object count) {
    return '使用 $count 筆';
  }

  @override
  String get featuresTagsDisabled => '已停用';

  @override
  String get featuresTagsDisable => '停用';

  @override
  String get featuresTagsEnable => '啟用';

  @override
  String get featuresTagsEmpty => '尚無標籤';

  @override
  String get featuresTagsSave => '儲存';

  @override
  String get featuresTagsNameRequired => '請輸入標籤名稱';

  @override
  String get featuresTagsDeleteTitle => '刪除標籤';

  @override
  String featuresTagsDeleteConfirm(Object name, Object count) {
    return '刪除「$name」只會移除 $count 筆交易上的標籤，不會刪除任何交易。';
  }

  @override
  String get featuresTagsLoadFailed => '載入標籤失敗';

  @override
  String get featuresTagsV1Note => 'v1 僅支援收入與支出交易；轉帳、信用卡還款與股利不支援標籤。';

  @override
  String get featuresTagsPicker => '標籤';

  @override
  String get featuresTagsPickerEmpty => '尚無可用標籤，請先至標籤管理建立';

  @override
  String get featuresTagsFilterLabel => '標籤篩選';

  @override
  String get featuresTagsModeAny => '符合任一（Any）';

  @override
  String get featuresTagsModeAll => '同時符合（All）';

  @override
  String featuresTagsFilterSummary(Object tags, Object mode, Object count) {
    return '標籤條件：$tags（$mode），共 $count 筆';
  }

  @override
  String get featuresTagsBatchAdd => '加標籤';

  @override
  String get featuresTagsBatchRemove => '移除標籤';

  @override
  String get featuresTagsBatchTitle => '批次標籤';

  @override
  String get featuresTagsBatchApply => '套用';

  @override
  String featuresTagsBatchResult(Object changed, Object skipped) {
    return '已更新 $changed 筆，略過 $skipped 筆（不支援的交易類型）';
  }

  @override
  String get featuresTagsStatsTitle => '標籤統計';

  @override
  String get featuresTagsStatsDateFrom => '起始日期';

  @override
  String get featuresTagsStatsDateTo => '結束日期';

  @override
  String get featuresTagsStatsRun => '查詢';

  @override
  String get featuresTagsStatsPerTag => '各標籤小計';

  @override
  String get featuresTagsStatsCombined => '去重合計';

  @override
  String get featuresTagsStatsCount => '筆數';

  @override
  String get featuresTagsStatsExpense => '支出';

  @override
  String get featuresTagsStatsIncome => '收入';

  @override
  String get featuresTagsStatsCross => '月份 × 分類';

  @override
  String get featuresTagsStatsMonth => '月份';

  @override
  String get featuresTagsStatsCategory => '分類';

  @override
  String get featuresTagsStatsNote =>
      '各標籤小計中，同一筆交易會在它的每個標籤各計一次；去重合計以交易為單位只計一次，因此不等於各標籤小計相加。已排除「不計入統計」的交易。';

  @override
  String get featuresStocksTabsPerformance => '績效分析';

  @override
  String get featuresStocksPerformanceTitle => '投資組合績效分析';

  @override
  String get featuresStocksPerformanceSubtitle =>
      '依時間加權 (TWR)、金額加權 (XIRR) 與大盤基準計算投資表現，並提供五因子收益歸因分析。';

  @override
  String get featuresStocksPerformanceExportCsv => '匯出 CSV';

  @override
  String get featuresStocksPerformanceExportXlsx => '匯出 Excel';

  @override
  String get featuresStocksPerformanceFilterMarket => '市場';

  @override
  String get featuresStocksPerformanceFilterFrom => '起始日期';

  @override
  String get featuresStocksPerformanceFilterTo => '結束日期';

  @override
  String get featuresStocksPerformanceFilterBaseCurrency => '基準幣別';

  @override
  String get featuresStocksPerformanceQuery => '查詢績效';

  @override
  String get featuresStocksPerformancePreset1m => '近 1 個月';

  @override
  String get featuresStocksPerformancePreset3m => '近 3 個月';

  @override
  String get featuresStocksPerformancePreset6m => '近 6 個月';

  @override
  String get featuresStocksPerformancePreset1y => '近 1 年';

  @override
  String get featuresStocksPerformancePresetYtd => '今年以來 (YTD)';

  @override
  String get featuresStocksPerformancePreset3y => '近 3 年';

  @override
  String get featuresStocksPerformanceMissingPriceWarning =>
      '部分持股缺乏歷史收盤價，TWR 及部分時點可能以近似估值計算。';

  @override
  String get featuresStocksPerformanceXirr => '年化內部報酬率 (XIRR)';

  @override
  String get featuresStocksPerformanceXirrUnavailable => '無法收斂或無現金流';

  @override
  String get featuresStocksPerformanceXirrDesc =>
      '金額加權報酬率，反映考量資金進出時點與金額後的實質年化複利回報。';

  @override
  String get featuresStocksPerformanceTwr => '時間加權報酬率 (TWR)';

  @override
  String get featuresStocksPerformanceTwrIncomplete => '缺少部分收盤價';

  @override
  String get featuresStocksPerformanceTwrDesc =>
      '消除資金進出規模影響，客觀評估投資組合資產配置與選股決策能力。';

  @override
  String featuresStocksPerformanceBenchmark(Object symbol) {
    return '大盤基準報酬 ($symbol)';
  }

  @override
  String get featuresStocksPerformanceExcessReturn => '超額報酬 (Alpha)';

  @override
  String get featuresStocksPerformanceTotalGain => '區間總收益';

  @override
  String get featuresStocksPerformanceNetFlow => '淨注入資金';

  @override
  String get featuresStocksPerformanceAttributionTitle => '收益歸因分析（五因子）';

  @override
  String get featuresStocksPerformanceAttributionDesc =>
      '期末資產 = 期初資產 + 淨注入資金 + 總收益（已實現 + 未實現變動 + 股利 - 手續費與稅）';

  @override
  String get featuresStocksPerformanceRealizedPl => '已實現損益';

  @override
  String get featuresStocksPerformanceUnrealizedChange => '未實現損益變動';

  @override
  String get featuresStocksPerformanceDividends => '股利收入';

  @override
  String get featuresStocksPerformanceFeesAndTaxes => '手續費與交易稅';

  @override
  String get featuresStocksPerformanceStartValue => '期初資產市值';

  @override
  String get featuresStocksPerformanceContributions => '資金轉入／買入投入';

  @override
  String get featuresStocksPerformanceWithdrawals => '資金轉出／賣出取回';

  @override
  String get featuresStocksPerformanceEndValue => '期末資產市值';

  @override
  String get featuresStocksPerformanceTrendTitle => '資產市值與累計淨投入走勢';

  @override
  String get featuresStocksPerformanceTrendMarketValue => '資產總市值';

  @override
  String get featuresStocksPerformanceTrendNetContributions => '累計淨投入資金';

  @override
  String get featuresStocksPerformanceTrendNoData => '此區間尚無足夠走勢資料';

  @override
  String get featuresStocksPerformanceFlowsTitle => '現金流與進出紀錄';

  @override
  String get featuresStocksPerformanceFlowDate => '日期';

  @override
  String get featuresStocksPerformanceFlowKind => '類別';

  @override
  String get featuresStocksPerformanceFlowSymbol => '標的';

  @override
  String get featuresStocksPerformanceFlowDirection => '方向';

  @override
  String get featuresStocksPerformanceFlowAmount => '金額';

  @override
  String get featuresStocksPerformanceFlowIn => '投入 (+)';

  @override
  String get featuresStocksPerformanceFlowOut => '取回 (-)';

  @override
  String get featuresStocksPerformanceFlowsEmpty => '此區間內無資金進出與交易紀錄';

  @override
  String get offlineDraftsLogoutWarningTitle => '仍有未送出的草稿';

  @override
  String offlineDraftsLogoutWarningHint(Object count) {
    return '你有 $count 筆草稿尚未入帳。登出後草稿會保留在本機，以同一個帳號登入時可以再次找到；它們不會自動入帳。';
  }

  @override
  String get settingsWidgetHideAmountsTitle => 'Widget 隱藏金額';

  @override
  String get settingsWidgetHideAmountsSubtitle => '桌面 Widget 預設不顯示金額，避免財務資訊外洩';

  @override
  String get uxBookkeeping => '記帳';

  @override
  String get uxLedgerTools => '帳務管理';

  @override
  String get uxBudgetsAndReports => '預算與報表';

  @override
  String get uxSettingsAndHelp => '設定與說明';

  @override
  String get uxPreferences => '個人偏好';

  @override
  String get uxSecurity => '帳號與安全';

  @override
  String get uxNotificationsAndIntegrations => '通知與整合';

  @override
  String get uxDataAndAdmin => '資料與管理';

  @override
  String get uxTransactionDetails => '交易細節';

  @override
  String get uxIncludedInStats => '僅顯示計入統計的交易';

  @override
  String get uxAdvancedOptions => '進階選項';

  @override
  String get uxDrafts => '待處理草稿';

  @override
  String get uxStockTools => '股票工具';

  @override
  String get uxStockView => '股票頁面';

  @override
  String get uxReportOptions => '報表選項';

  @override
  String get uxViewReports => '查看報表';

  @override
  String get uxViewAllTransactions => '查看全部交易';

  @override
  String get uxDashboardDetails => '財務分析';

  @override
  String get uxEditPrimaryNavigation => '編輯常用導覽';

  @override
  String get uxEditPrimaryNavigationDescription =>
      '選出四個常用目的地並調整順序；其他目的地保留在「更多」。';

  @override
  String uxPrimaryNavigationSelected(Object count) {
    return '常用項目：$count / 4';
  }

  @override
  String uxPrimaryNavigationShown(Object name) {
    return '顯示 $name';
  }

  @override
  String uxPrimaryNavigationMoveUp(Object name) {
    return '$name 上移';
  }

  @override
  String uxPrimaryNavigationMoveDown(Object name) {
    return '$name 下移';
  }

  @override
  String get uxPrimaryNavigationAvailable => '更多目的地';

  @override
  String uxPrimaryNavigationAdd(Object name) {
    return '加入 $name';
  }

  @override
  String get uxPrimaryNavigationLimitError => '常用導覽最多四個，請先移除一項。';

  @override
  String get uxPrimaryNavigationMinimumError => '請至少保留一個常用目的地。';

  @override
  String dashboardCategoryTransactionsAriaLabel(
    Object category,
    Object amount,
    Object share,
  ) {
    return '$category，$amount$share，查看該分類交易';
  }

  @override
  String get uxPrimaryDestinations => '其他常用目的地';

  @override
  String get uxEmptyLedgerHint => '點「記一筆」新增第一筆收支。';

  @override
  String get uxExport => '匯出';

  @override
  String get publicHomeQuickStartDocs => '完整部署步驟';

  @override
  String get publicApiCreditsPageUsageNotesEmailTitle => '電子郵件';

  @override
  String get publicApiCreditsPageUsageNotesEmailText =>
      '寄送報表、邀請或測試信時，SMTP 或 Resend 會收到收件地址與信件內容。報表可能含啟用的財務摘要及明細。';

  @override
  String get publicApiCreditsPageUsageNotesReceiptTitle => '收據辨識';

  @override
  String get publicApiCreditsPageUsageNotesReceiptText =>
      '由使用者啟動辨識時，伺服器會將所選收據影像送給已設定的 OCR 服務。';

  @override
  String get publicApiCreditsPageUsageNotesNotificationsTitle => '手機通知辨識';

  @override
  String get publicApiCreditsPageUsageNotesNotificationsText =>
      '啟用 iPhone 通知辨識並執行捷徑時，系統會將經篩選及遮蔽識別資料的通知文字、時間及時區送至已同意的辨識服務。';

  @override
  String get publicHomeFeaturesLink => '探索功能';

  @override
  String get publicHomePreviewCash => '收支';

  @override
  String get publicHomePreviewSwitchPage => '切換示範帳頁';

  @override
  String get publicHomePreviewSample => '示範帳本';

  @override
  String get publicHomePreviewFoodRemaining => '餐飲預算剩餘';

  @override
  String get publicHomePreviewFoodBudget => '餐飲預算';

  @override
  String get uxPeriodBalance => '本期結餘';

  @override
  String get uxPeriodSurplus => '這個月收入多於支出，留下的餘裕也值得好好安排。';

  @override
  String get uxPeriodDeficit => '這個月支出比收入多，先看清每筆支出，不用急著責怪自己。';

  @override
  String get uxPeriodEven => '收入和支出剛好相抵，帳目已經更清楚一些。';

  @override
  String get uxPeriodEmpty => '這個月還沒有計入統計的收支，開始記錄後就能慢慢看見日常節奏。';

  @override
  String get uxViewTransactionDetails => '查看交易明細';

  @override
  String get uxTransactionDetailTitle => '交易明細';

  @override
  String get uxCloseTransactionDetails => '關閉交易明細';

  @override
  String get uxFindTool => '搜尋功能';

  @override
  String get uxNoToolMatches => '找不到符合的功能，換個關鍵字試試。';

  @override
  String uxToolMatches(Object count) {
    return '找到 $count 個功能';
  }

  @override
  String get uxTransactionLoadFailed => '交易記錄載入失敗，請再試一次。';

  @override
  String get navInvoices => '發票';

  @override
  String get settingsApiIntegrationScopeInvoicesRead => '讀取發票';

  @override
  String get settingsApiIntegrationScopeInvoicesWrite => '綁定發票與編輯品項';

  @override
  String get settingsApiIntegrationScopeInvoicesSync => '同步發票';

  @override
  String get settingsApiIntegrationScopeInvoicesSettingsWrite =>
      '管理發票存摺連線與預設分攤';

  @override
  String get featuresInvoicesTitle => '發票';

  @override
  String get featuresInvoicesElectronicInvoice => '電子發票';

  @override
  String featuresInvoicesUnlinkedCount(Object count) {
    return '$count 張未綁定';
  }

  @override
  String get featuresInvoicesConnection => '發票存摺連線';

  @override
  String get featuresInvoicesServerSetup => '需要管理員設定伺服器的金鑰加密設定。';

  @override
  String get featuresInvoicesDefaultMethod => '新發票的預設分攤方式';

  @override
  String get featuresInvoicesProportional => '按比例分攤';

  @override
  String get featuresInvoicesManual => '手動填寫';

  @override
  String get featuresInvoicesProviderToken => '發票存摺唯讀金鑰';

  @override
  String get featuresInvoicesTokenSaved => '已儲存金鑰';

  @override
  String get featuresInvoicesTokenPlaceholder => '在發票存摺 App 建立';

  @override
  String get featuresInvoicesSaveSettings => '儲存設定';

  @override
  String get featuresInvoicesDisconnect => '解除連線';

  @override
  String get featuresInvoicesSyncTitle => '同步發票';

  @override
  String get featuresInvoicesPeriod => '民國期別';

  @override
  String get featuresInvoicesPeriodPlaceholder => '留白同步當期，例如 11512';

  @override
  String get featuresInvoicesSync => '同步';

  @override
  String featuresInvoicesSynced(Object imported, Object matched) {
    return '匯入 $imported 張，綁定 $matched 張。';
  }

  @override
  String get featuresInvoicesList => '發票清單';

  @override
  String get featuresInvoicesFilter => '按綁定狀態篩選';

  @override
  String get featuresInvoicesAll => '全部';

  @override
  String get featuresInvoicesUnlinked => '未綁定';

  @override
  String get featuresInvoicesLinked => '已綁定';

  @override
  String get featuresInvoicesNoMatch => '沒有同日同額支出';

  @override
  String get featuresInvoicesMultipleMatches => '有多筆候選，待選擇';

  @override
  String get featuresInvoicesReleased => '已解除綁定';

  @override
  String get featuresInvoicesFullyCovered => '已全額使用禮券，實付為零';

  @override
  String get featuresInvoicesPending => '待確認配對';

  @override
  String get featuresInvoicesPersonalOnly => '切換到個人帳本即可使用發票功能。';

  @override
  String get featuresInvoicesEmpty => '這個分頁目前沒有發票。';

  @override
  String get featuresInvoicesEmptyUnlinked => '目前沒有未綁定的發票。';

  @override
  String get featuresInvoicesUnknownSeller => '店家未提供';

  @override
  String get featuresInvoicesPagination => '發票清單分頁';

  @override
  String get featuresInvoicesPrevious => '上一頁';

  @override
  String get featuresInvoicesNext => '下一頁';

  @override
  String get featuresInvoicesLoading => '載入中';

  @override
  String get featuresInvoicesDetailTitle => '發票明細';

  @override
  String featuresInvoicesOpenDetail(Object number, Object seller) {
    return '查看發票 $number（$seller）明細';
  }

  @override
  String get featuresInvoicesDetailUnavailable => '目前無法載入發票明細。';

  @override
  String get featuresInvoicesBindingChanged => '這張發票的綁定已變更。';

  @override
  String get featuresInvoicesRefreshingTransactions => '正在更新交易記錄…';

  @override
  String get featuresInvoicesTransactionsRefreshFailed => '目前無法更新交易記錄。';

  @override
  String featuresInvoicesIssueDate(Object date) {
    return '開立日期 $date';
  }

  @override
  String get featuresInvoicesCloseDetail => '關閉發票明細';

  @override
  String get featuresInvoicesInvoiceTotal => '發票總額';

  @override
  String get featuresInvoicesPaidAmount => '記帳實付';

  @override
  String get featuresInvoicesVoucherAmount => '禮券折抵';

  @override
  String get featuresInvoicesMarkFullyVoucherCovered => '全額以禮券折抵';

  @override
  String get featuresInvoicesMatchTitle => '支出配對';

  @override
  String get featuresInvoicesTransactionDate => '支出日期';

  @override
  String get featuresInvoicesTransaction => '記帳支出';

  @override
  String get featuresInvoicesChooseExpense => '選擇支出';

  @override
  String get featuresInvoicesNoExpenses => '這天沒有可綁定的支出';

  @override
  String get featuresInvoicesBindExpense => '綁定支出';

  @override
  String get featuresInvoicesUnbindExpense => '解除綁定';

  @override
  String get featuresInvoicesAllocation => '品項分攤';

  @override
  String get featuresInvoicesAllocationMethod => '這張發票的分攤方式';

  @override
  String get featuresInvoicesNoItems => '店家未提供品項明細，支出按原交易分類計入。';

  @override
  String get featuresInvoicesPendingAllocation => '請確認各品項實付，完成前以原交易分類計入。';

  @override
  String get featuresInvoicesUseTransactionCategory => '沿用原交易分類';

  @override
  String get featuresInvoicesItemsTitle => '品項明細';

  @override
  String featuresInvoicesItemQuantity(Object quantity) {
    return '數量 $quantity';
  }

  @override
  String featuresInvoicesItemUnitPrice(Object amount) {
    return '單價 $amount';
  }

  @override
  String featuresInvoicesItemSubtotal(Object amount) {
    return '原小計 $amount';
  }

  @override
  String get featuresInvoicesUnknownSubtotal => '小計未提供';

  @override
  String featuresInvoicesItemAmount(Object amount) {
    return '實付 $amount';
  }

  @override
  String featuresInvoicesItemAmountInput(Object name) {
    return '$name 實付金額';
  }

  @override
  String featuresInvoicesItemCategoryInput(Object name) {
    return '$name 支出分類';
  }

  @override
  String featuresInvoicesAmountProgress(Object amount, Object total) {
    return '已分攤 $amount ／ 實付 $total';
  }

  @override
  String featuresInvoicesUnallocatedAmount(Object amount) {
    return '有 $amount 尚未分攤，這筆支出暫按原交易分類計入。';
  }

  @override
  String get featuresInvoicesSaveAllocation => '儲存分攤';

  @override
  String get featuresInvoicesSaved => '已儲存';

  @override
  String get asyncStateFailedTitle => '暫時無法載入';

  @override
  String get asyncStateFailedHint => '請確認網路連線後重試。';

  @override
  String get asyncStateExpiredTitle => '登入已過期';

  @override
  String get asyncStateExpiredHint => '正在前往登入頁。若沒有自動跳轉，請按下方按鈕。';

  @override
  String get asyncStateGoToLogin => '前往登入';

  @override
  String get asyncStateForbiddenTitle => '沒有權限';

  @override
  String get asyncStateForbiddenHint => '這個帳號無法查看此頁內容。';

  @override
  String get asyncStateBackHome => '回到首頁';

  @override
  String get asyncStateRetry => '重試';

  @override
  String get asyncStateIdentityFailed => '無法確認登入身分，離線記帳暫停同步。';

  @override
  String get asyncStateLedgersFailed => '無法載入帳本清單，目前不能新增或修改資料。';

  @override
  String get authConfigFailed => '無法載入登入設定，部分登入方式可能沒有顯示。';
}
