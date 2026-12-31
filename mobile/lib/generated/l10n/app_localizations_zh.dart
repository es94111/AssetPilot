// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get notificationCaptureTitle => '從消費通知建立草稿';

  @override
  String get notificationCaptureEnable => '接收消費通知';

  @override
  String get notificationCaptureEnableHint =>
      '由捷徑接收所選 App 的通知，在這支 iPhone 建立待確認草稿。';

  @override
  String get notificationCaptureUnavailable => '目前無法使用消費通知辨識。';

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
  String get commonClose => '關閉';

  @override
  String get commonLoading => '載入中…';

  @override
  String get commonAdd => '新增';

  @override
  String get commonClear => '清除';

  @override
  String get commonSaving => '儲存中...';

  @override
  String get navReports => '統計報表';

  @override
  String get navAccounts => '帳戶管理';

  @override
  String get navCategories => '分類管理';

  @override
  String get navRecurring => '固定收支';

  @override
  String get navAdmin => '管理員';

  @override
  String get shellLogout => '登出';

  @override
  String get shellVersionInfo => '版本資訊';

  @override
  String get shellChangelogLoadFailed => '讀取版本資訊失敗';

  @override
  String get shellChangelogUpToDate => '已是最新版本';

  @override
  String get shellChangelogRecentContent => '最近更新內容';

  @override
  String get authLoginButton => '登入';

  @override
  String get authPasskeyButton => '使用 Passkey 登入';

  @override
  String get offlineDraftsTitle => '離線草稿';

  @override
  String get offlineDraftsEmpty => '目前沒有離線草稿。';

  @override
  String get offlineDraftsSavedHint => '已儲存為離線草稿 — 尚未入帳。稍後請前往「離線草稿」確認。';

  @override
  String get offlineDraftsPostedPhotoHint => '交易已經記好，照片還沒上傳。連線後請到「離線草稿」補傳。';

  @override
  String get offlineDraftsPostedNoPhotoHint =>
      '交易已經記好，但照片沒有上傳，也沒辦法先存在手機。請到這筆交易重新加照片。';

  @override
  String offlineDraftsPhotoPending(Object count) {
    return '另有 $count 張照片待補上傳';
  }

  @override
  String get offlineDraftsDiscardPostedHint =>
      '這筆交易已經在帳上，不會受影響。捨棄後，還沒上傳的照片不會補傳。';

  @override
  String get offlineDraftsSubmitAll => '全部送出';

  @override
  String get offlineDraftsConfirmSubmitAll => '確認送出全部草稿？';

  @override
  String get offlineDraftsSynced => '已入帳';

  @override
  String offlineDraftsSyncedCount(Object count) {
    return '已入帳 $count 筆';
  }

  @override
  String get authGoogleButton => '使用 Google 登入';

  @override
  String get authErrorsLoginFailed => '登入失敗';

  @override
  String get authErrorsGoogleStateFailed => '無法建立 Google 登入狀態';

  @override
  String get uiSettingsReload => '重新讀取';

  @override
  String get uiSettingsNotNow => '先不要';

  @override
  String get uiSettingsOffline => '現在沒有網路，什麼都沒有改。連上後再試一次。';

  @override
  String get uiSettingsUnsure => '沒收到回應，不確定有沒有改好。請重新讀取，看看現在的樣子再決定。';

  @override
  String get uiSettingsFailed => '沒有完成，什麼都沒有改。請過一會兒再試一次。';

  @override
  String get uiSettingsUnread => '讀不到';

  @override
  String uiSettingsShowAll(Object count) {
    return '顯示全部 $count 筆';
  }

  @override
  String get uiSettingsShowLess => '收起來';

  @override
  String uiSettingsWhen(Object day, Object time) {
    return '$day $time';
  }

  @override
  String get uiSettingsDeviceUnknown => '認不出來的裝置';

  @override
  String get uiSettingsSafetyTitle => '現在安不安全';

  @override
  String get uiSettingsSafetyGood => '目前安全';

  @override
  String uiSettingsSafetyGoodHint(Object methods) {
    return '有 $methods 種方式可以登入，也有復原碼。弄丟一台裝置還是進得來。';
  }

  @override
  String get uiSettingsSafetySingle => '目前安全，但只有一種登入方式';

  @override
  String get uiSettingsSafetySingleHint => '弄丟的話，要用復原碼救回帳號。多加一把 Passkey 會更方便。';

  @override
  String get uiSettingsSafetyLow => '復原碼快用完了';

  @override
  String uiSettingsSafetyLowHint(Object count) {
    return '只剩 $count 組。換一批新的，把舊的丟掉。';
  }

  @override
  String get uiSettingsSafetyNoCodes => '還差一步：沒有復原碼';

  @override
  String get uiSettingsSafetyNoCodesHint => '手機或 Passkey 弄丟時，要靠復原碼才救得回帳號。';

  @override
  String get uiSettingsSafetyRisk => '弄丟就進不來了';

  @override
  String get uiSettingsSafetyRiskHint => '只有一種登入方式，也沒有復原碼。現在就補一樣。';

  @override
  String get uiSettingsSafetyNone => '登出後會進不來';

  @override
  String get uiSettingsSafetyNoneHint => '這個帳號還沒有登入方式。請先新增一把 Passkey，再登出或換裝置。';

  @override
  String get uiSettingsSafetyUnknown => '暫時沒辦法判斷';

  @override
  String get uiSettingsSafetyUnknownHint => '登入方式或復原碼讀不到。你的帳號沒有改變。';

  @override
  String get uiSettingsSafetyMethods => '登入方式';

  @override
  String get uiSettingsSafetyCodes => '復原碼';

  @override
  String get uiSettingsSafetyDevices => '登入中的裝置';

  @override
  String uiSettingsSafetyMethodCount(Object count) {
    return '$count 種';
  }

  @override
  String uiSettingsSafetyCodeCount(Object count) {
    return '剩 $count 組';
  }

  @override
  String uiSettingsSafetyDeviceCount(Object count) {
    return '$count 台';
  }

  @override
  String get uiSettingsSafetyZero => '沒有';

  @override
  String get uiSettingsSafetyAddPasskey => '現在新增 Passkey';

  @override
  String get uiSettingsSafetyMakeCodes => '現在產生復原碼';

  @override
  String get uiSettingsMethodsTitle => '登入方式';

  @override
  String get uiSettingsMethodsHint => '用其中一種就能登入，這裡不用密碼。';

  @override
  String get uiSettingsMethodsGoogleOn => '已綁定。要換成另一個 Google 帳號時，請先解除綁定。';

  @override
  String get uiSettingsMethodsGoogleOff => '還沒綁定';

  @override
  String get uiSettingsMethodsGoogleClosed => '這個網站沒有開放 Google 登入，目前不能綁定。';

  @override
  String get uiSettingsMethodsGoogleIdle =>
      '以前綁定過，但這個網站現在沒有開放 Google 登入，不能用來登入。';

  @override
  String get uiSettingsMethodsGoogleUnread => '讀不到這個網站的登入設定。';

  @override
  String get uiSettingsMethodsLink => '綁定 Google 帳號';

  @override
  String get uiSettingsMethodsUnlink => '解除綁定';

  @override
  String get uiSettingsMethodsLinked => 'Google 帳號已綁定';

  @override
  String get uiSettingsMethodsLinkFailed => '沒有綁定成功，請再試一次。';

  @override
  String get uiSettingsMethodsUnlinkTitle => '解除綁定 Google？';

  @override
  String get uiSettingsMethodsUnlinkEffectsLogin => '之後不能再用這個 Google 帳號登入';

  @override
  String get uiSettingsMethodsUnlinkEffectsKeep => 'Passkey、已登入的裝置和帳目都不會變';

  @override
  String get uiSettingsMethodsUnlinkEffectsAgain =>
      '隨時可以再綁定回來，或綁定另一個 Google 帳號';

  @override
  String get uiSettingsMethodsUnlinkBlocked =>
      'Google 是你唯一的登入方式，解除後就進不來了。請先新增一把 Passkey。';

  @override
  String get uiSettingsMethodsUnlinked => '已解除綁定 Google';

  @override
  String get uiSettingsPasskeyNone => '還沒有 Passkey';

  @override
  String get uiSettingsPasskeyNoneHint => '建立後，用指紋、臉部或螢幕鎖就能登入。';

  @override
  String get uiSettingsPasskeyAdd => '新增 Passkey';

  @override
  String uiSettingsPasskeyMade(Object day) {
    return '$day建立';
  }

  @override
  String get uiSettingsPasskeySheetHint => 'Passkey 存在你的手機、電腦或密碼管理工具裡。';

  @override
  String get uiSettingsPasskeyName => '名稱';

  @override
  String get uiSettingsPasskeyNameHint => '寫下是哪一台裝置，之後才認得出來。';

  @override
  String get uiSettingsPasskeyNameNeeded => '請寫一個名稱。';

  @override
  String get uiSettingsPasskeySave => '存好名稱';

  @override
  String get uiSettingsPasskeyRenamed => '名稱改好了';

  @override
  String get uiSettingsPasskeyDelete => '刪除';

  @override
  String uiSettingsPasskeyDeleteTitle(Object name) {
    return '刪除「$name」？';
  }

  @override
  String get uiSettingsPasskeyEffectLogin => '之後不能再用它登入';

  @override
  String get uiSettingsPasskeyEffectDevices => '已經登入的裝置不會被登出';

  @override
  String get uiSettingsPasskeyEffectLocal => '裝置或密碼管理工具裡的那一份要自己刪';

  @override
  String get uiSettingsPasskeyLastBlocked =>
      '這是你唯一的登入方式，刪掉就進不來了。請先新增另一把 Passkey，或綁定 Google。';

  @override
  String uiSettingsPasskeyDeleted(Object name) {
    return '已刪除「$name」';
  }

  @override
  String get uiSettingsPasskeyUnread => '讀不到 Passkey 清單';

  @override
  String get uiSettingsCodesTitle => '復原碼';

  @override
  String get uiSettingsCodesHint => '手機弄丟、Passkey 不見時，用一組復原碼就能救回帳號。每組只能用一次。';

  @override
  String get uiSettingsCodesNone => '還沒有復原碼';

  @override
  String uiSettingsCodesLeft(Object count) {
    return '還有 $count 組可以用';
  }

  @override
  String uiSettingsCodesLeftHint(Object total, Object day) {
    return '共 $total 組，$day產生';
  }

  @override
  String get uiSettingsCodesUsedUp => '復原碼都用完了';

  @override
  String get uiSettingsCodesMake => '產生復原碼';

  @override
  String get uiSettingsCodesAgain => '換一批新的';

  @override
  String get uiSettingsCodesAgainTitle => '換一批新的復原碼？';

  @override
  String uiSettingsCodesAgainOld(Object count) {
    return '現在這 $count 組會馬上失效，紙本和檔案都要換掉';
  }

  @override
  String get uiSettingsCodesAgainNew => '會給你 10 組新的，只顯示一次';

  @override
  String get uiSettingsCodesUnsure =>
      '沒收到回應。新的可能已經產生，舊的也可能失效了，但這裡拿不到內容。請再產生一次，以最後看到的那一批為準。';

  @override
  String get uiSettingsCodesShowTitle => '把復原碼存好';

  @override
  String get uiSettingsCodesShowHint => '請立即妥善保存，這些復原碼只會顯示這一次。';

  @override
  String get uiSettingsCodesWhere => '可以印出來，或放進密碼管理工具。不要只存在這台裝置，也不要傳給別人。';

  @override
  String get uiSettingsCodesCopy => '複製';

  @override
  String get uiSettingsCodesCopied => '已複製';

  @override
  String get uiSettingsCodesDone => '我存好了';

  @override
  String get uiSettingsCodesCloseAnyway => '抄好了，關掉';

  @override
  String get uiSettingsSessionsTitle => '登入中的裝置';

  @override
  String get uiSettingsSessionsHint => '有不認得的，就把它登出。';

  @override
  String get uiSettingsSessionsHere => '這台裝置';

  @override
  String uiSettingsSessionsAt(Object when) {
    return '$when 登入';
  }

  @override
  String uiSettingsSessionsIp(Object ip) {
    return 'IP $ip';
  }

  @override
  String get uiSettingsSessionsEnd => '登出';

  @override
  String uiSettingsSessionsEndName(Object name) {
    return '登出 $name';
  }

  @override
  String get uiSettingsSessionsEndTitle => '登出這台裝置？';

  @override
  String get uiSettingsSessionsEffectNow => '那台裝置馬上要重新登入才能用';

  @override
  String get uiSettingsSessionsEffectUnsent =>
      '它如果有還沒上傳的帳，會留在那台裝置，重新登入同一個帳號後再送出';

  @override
  String get uiSettingsSessionsEffectMethod => '不是你的裝置時，也要刪掉不認得的 Passkey，它才進不來';

  @override
  String uiSettingsSessionsDone(Object name) {
    return '已登出「$name」';
  }

  @override
  String get uiSettingsSessionsUnread => '讀不到登入中的裝置';

  @override
  String uiSettingsSessionsAll(Object count) {
    return '顯示全部 $count 台';
  }

  @override
  String get uiSettingsLoginsTitle => '登入紀錄';

  @override
  String uiSettingsLoginsHint(Object count) {
    return '最近 $count 次成功的登入。';
  }

  @override
  String get uiSettingsLoginsNone => '還沒有登入紀錄';

  @override
  String get uiSettingsLoginsUnread => '讀不到登入紀錄';

  @override
  String get uiSettingsLoginsAdmin => '管理員身分';

  @override
  String get uiSettingsLoginsLocal => '內部網路';

  @override
  String get uiSettingsLoginsPassword => '密碼';

  @override
  String get uiSettingsLoginsRecovery => '復原碼';

  @override
  String uiSettingsLoginsWith(Object method) {
    return '用$method';
  }

  @override
  String get uiSettingsProfileTitle => '個人資料';

  @override
  String get uiSettingsProfileName => '顯示名稱';

  @override
  String get uiSettingsProfileNameHint => '共用帳本的成員會看到';

  @override
  String get uiSettingsProfileNameSheet => '改顯示名稱';

  @override
  String get uiSettingsProfileNameNeeded => '請寫一個名稱。';

  @override
  String get uiSettingsProfileNameSaved => '名稱改好了';

  @override
  String get uiSettingsProfileEmail => '電子郵件';

  @override
  String get uiSettingsProfileEmailHint => '登入和邀請都認這個信箱，不能改';

  @override
  String get uiSettingsProfileUnset => '沒有設定';

  @override
  String get uiSettingsProfileSave => '存好';

  @override
  String get uiSettingsPrefsTitle => '記帳習慣';

  @override
  String get uiSettingsPrefsTimezone => '時區';

  @override
  String get uiSettingsPrefsTimezoneHint => '決定個人帳本的「今天」和每個月從哪裡算起';

  @override
  String get uiSettingsPrefsTimezoneSheet => '改時區';

  @override
  String get uiSettingsPrefsTimezoneBody =>
      '個人帳本的今天、本月和固定收支的日期，都照這個時區算。已經記的帳不會改日期。共用帳本有自己的時區，不受影響。';

  @override
  String uiSettingsPrefsTimezoneHere(Object name) {
    return '這台裝置在 $name，';
  }

  @override
  String uiSettingsPrefsTimezoneUse(Object name) {
    return '改成 $name';
  }

  @override
  String get uiSettingsPrefsTimezoneSaved => '時區改好了';

  @override
  String uiSettingsPrefsTimezoneNow(Object name, Object time) {
    return '$name現在是 $time';
  }

  @override
  String get uiSettingsPrefsCurrency => '預設幣別';

  @override
  String get uiSettingsPrefsCurrencyHint => '新增帳戶時先選這個';

  @override
  String get uiSettingsPrefsCurrencySheet => '改預設幣別';

  @override
  String get uiSettingsPrefsCurrencyBody => '只是新增時先幫你選好，已經有的帳戶和交易不會換幣別。';

  @override
  String get uiSettingsPrefsCurrencyBad => '請寫三個英文字母，例如 THB。';

  @override
  String get uiSettingsPrefsCurrencySaved => '預設幣別改好了';

  @override
  String get uiSettingsPrefsAssist => '智慧輔助';

  @override
  String get uiSettingsPrefsAssistHint => '記帳時建議分類，找出可能是固定收支的帳';

  @override
  String get uiSettingsPrefsAssistOn => '智慧輔助已打開';

  @override
  String get uiSettingsPrefsAssistOff => '智慧輔助已關閉';

  @override
  String get uiSettingsDataTitle => '我的資料';

  @override
  String get uiSettingsDataExport => '匯出與備份';

  @override
  String get uiSettingsDataExportHint => '下載交易，或把整份資料存成一個檔案';

  @override
  String get uiSettingsLeaveTitle => '登出與刪除';

  @override
  String get uiSettingsLeaveSignOutHint => '登出後，這台裝置要重新登入才能看帳。';

  @override
  String get uiSettingsLeaveSignOutRisk => '你還沒有登入方式，登出後會進不來。請先新增一把 Passkey。';

  @override
  String get uiSettingsLeaveDelete => '刪除我的帳號';

  @override
  String get uiSettingsLeaveDeleteHint => '刪除帳號與個人帳本資料，完成後無法復原。';

  @override
  String get uiSettingsLeaveDeleteTitle => '刪除我的帳號？';

  @override
  String get uiSettingsLeaveDeleteBody => '帳號與個人帳本資料會刪除，完成後無法復原。請先匯出要保留的資料。';

  @override
  String get uiSettingsLeaveEffectBooks => '個人帳本的交易、帳戶、投資、發票與照片全部刪除';

  @override
  String get uiSettingsLeaveEffectShared => '你會離開共用的帳本，那些帳會留給其他成員';

  @override
  String get uiSettingsLeaveEffectTools =>
      'Passkey、復原碼、通知、API 權杖和 AI 工具的連線全部失效';

  @override
  String get uiSettingsLeaveBackup => '先下載備份';

  @override
  String uiSettingsLeaveConfirm(Object email) {
    return '輸入 $email 來確認';
  }

  @override
  String get uiSettingsLeaveConfirmHint => '輸入一樣的信箱，才能按刪除。';

  @override
  String get uiSettingsLeaveForever => '永久刪除帳號';

  @override
  String get uiSettingsNotifyUnread => '讀不到通知的狀態';

  @override
  String get uiSettingsNotifyKinds => '要通知哪些';

  @override
  String get uiSettingsNotifyKindsUnread => '讀不到通知的種類';

  @override
  String uiSettingsNotifyKindOn(Object name) {
    return '「$name」會通知你';
  }

  @override
  String uiSettingsNotifyKindOff(Object name) {
    return '「$name」不再通知';
  }

  @override
  String get uiSettingsNotifyBill => '帳單到期';

  @override
  String get uiSettingsNotifyBillHint => '信用卡結帳日當天，這一期有刷卡才通知';

  @override
  String get uiSettingsNotifyBudget => '預算超標';

  @override
  String get uiSettingsNotifyBudgetHint => '花費超過預算時，每項預算每個月一次';

  @override
  String get uiSettingsNotifyDividend => '股利發放';

  @override
  String get uiSettingsNotifyDividendHint => '股利發放日當天';

  @override
  String get uiSettingsNotifyDevices => '收通知的裝置';

  @override
  String get uiSettingsNotifyDevicesHint => '換手機或不用的裝置，可以從這裡拿掉。';

  @override
  String get uiSettingsNotifyDevicesNone => '還沒有裝置';

  @override
  String get uiSettingsNotifyDevicesNoneHint => '打開通知後，會出現在這裡，也可以傳一則測試。';

  @override
  String get uiSettingsNotifyDevicesUnread => '讀不到收通知的裝置';

  @override
  String uiSettingsNotifySince(Object when) {
    return '$when 打開';
  }

  @override
  String uiSettingsNotifyLast(Object when) {
    return '上次收到 $when';
  }

  @override
  String get uiSettingsNotifyNever => '還沒收到過';

  @override
  String get uiSettingsNotifyDead => '送不到，已經停了';

  @override
  String get uiSettingsNotifyRemove => '拿掉';

  @override
  String uiSettingsNotifyRemoveName(Object name) {
    return '拿掉 $name';
  }

  @override
  String get uiSettingsNotifyRemoveTitle => '拿掉這台裝置？';

  @override
  String get uiSettingsNotifyRemoveEffect => '它不會再收到推播通知';

  @override
  String get uiSettingsNotifyRemoveKeep => '它不會被登出，帳目也不會變';

  @override
  String get uiSettingsNotifyRemoveAgain => '想再收到，要用那台裝置重新打開通知';

  @override
  String uiSettingsNotifyRemoved(Object name) {
    return '已拿掉「$name」';
  }

  @override
  String get uiSettingsNotifyTest => '傳送測試通知';

  @override
  String uiSettingsNotifyTestSent(Object count) {
    return '測試通知送到 $count 台裝置了。沒看到的話，看看是不是開了勿擾模式。';
  }

  @override
  String uiSettingsNotifyTestFailed(Object reason) {
    return '測試通知送不出去：$reason';
  }

  @override
  String get uiSettingsNotifyTestUnsure => '沒收到回應，不確定有沒有送出去。看看裝置有沒有跳出通知。';

  @override
  String get uiSettingsHomeYou => '你和一起記帳的人';

  @override
  String get uiSettingsHomeAccountHint => '登入方式、復原碼、裝置、時區、登出';

  @override
  String get uiSettingsHomeLedgersHint => '和誰一起記帳、每個人能做什麼';

  @override
  String get uiSettingsHomeSafetyGood => '安全';

  @override
  String get uiSettingsHomeSafetySingle => '安全';

  @override
  String get uiSettingsHomeSafetyLow => '復原碼快用完';

  @override
  String get uiSettingsHomeSafetyNoCodes => '沒有復原碼';

  @override
  String get uiSettingsHomeSafetyRisk => '需要處理';

  @override
  String get uiSettingsHomeSafetyNone => '需要處理';

  @override
  String get uiSettingsHomePushOn => '已打開';

  @override
  String get uiSettingsHomePushOff => '沒有打開';

  @override
  String get uiSettingsHomeLook => '畫面';

  @override
  String get uiSettingsHomeLookHint => '馬上生效，只影響這台裝置。';

  @override
  String get uiSettingsHomeBooks => '記帳';

  @override
  String get uiSettingsHomeCategoriesHint => '收入和支出怎麼分';

  @override
  String get uiSettingsHomeTagsHint => '替交易加上自己的記號';

  @override
  String get uiSettingsHomeTransferHint => '下載備份，或把別處的資料放進來';

  @override
  String get uiSettingsHomeLinks => '和其他工具連線';

  @override
  String get uiSettingsHomeAiHint => '讓 ChatGPT、Claude 查帳或記帳';

  @override
  String get uiSettingsHomeApiHint => '用自己的程式或捷徑記帳';

  @override
  String get uiSettingsHomeSite => '服務資訊';

  @override
  String get uiSettingsHomeAdminHint => '使用者、註冊、寄信與排程';

  @override
  String get uiSettingsHomeAccount => '帳號與安全';

  @override
  String get uiSettingsHomeLedgers => '帳本與成員';

  @override
  String get settingsAccountPasskeyTitle => 'Passkey 管理';

  @override
  String get settingsAccountReauthConfirm => '用 Passkey 確認';

  @override
  String get settingsAccountReauthConfirmed => '已確認是你本人，請在五分鐘內按下面的按鈕繼續。';

  @override
  String get settingsAccountReauthRelogin => '重新登入';

  @override
  String get settingsAccountUnknownDevice => '未知裝置';

  @override
  String get settingsAccountNoSessions => '尚無登入裝置紀錄';

  @override
  String get settingsAccountDeleteTitle => '刪除帳號';

  @override
  String get dashboardUncategorized => '未分類';

  @override
  String get dashboardOverviewIncome => '收入';

  @override
  String get dashboardOverviewExpense => '支出';

  @override
  String get dashboardTableDate => '日期';

  @override
  String get dashboardTableCategory => '分類';

  @override
  String get dashboardTableAmount => '金額';

  @override
  String get dashboardFiltersPreviousMonth => '上一月';

  @override
  String get dashboardFiltersNextMonth => '下一月';

  @override
  String get publicCommonPrivacy => '隱私權政策';

  @override
  String get publicCommonTerms => '服務條款';

  @override
  String publicCommonLastUpdated(Object date) {
    return '最後更新日期：$date';
  }

  @override
  String get publicCommonDatesApiCredits => '2026 年 12 月 27 日';

  @override
  String get uiEntryPlace => '帳目存在這個網站自己的資料庫，由管理員保管。';

  @override
  String get uiEntryLoginLine => '登入後繼續記帳';

  @override
  String get uiEntryLoginInvite => '登入後就能打開共用帳本的邀請';

  @override
  String get uiEntryLoginNoGoogle => '目前可使用 Passkey 登入。';

  @override
  String get uiEntryLoginStuck => '登不進去？';

  @override
  String get uiEntryLoginRecoverTitle => '用復原碼救回帳號';

  @override
  String get uiEntryLoginRecoverHint => '換了手機，或 Passkey 不見了。要有之前存好的復原碼。';

  @override
  String get uiEntryLoginPasskeyTitle => '什麼是 Passkey';

  @override
  String get uiEntryLoginPasskeyHint =>
      '用指紋、臉部或螢幕鎖登入，不用記密碼。只能在建立過的裝置，或有同步的裝置上使用。';

  @override
  String get uiEntryLoginFirstTitle => '第一次來';

  @override
  String get uiEntryLoginFirstOpen => '首次使用支援註冊的登入方式，就會幫你建立帳號。';

  @override
  String get uiEntryLoginFirstList =>
      '請管理員先加入你的信箱，再用相同信箱註冊。若使用 Apple 的「隱藏我的電子郵件」，請提供 Apple 為此服務產生的轉寄地址。';

  @override
  String get uiEntryLoginFirstClosed => '這裡目前不開放新帳號。已有帳號的話，請用原本的方式登入。';

  @override
  String get uiEntryLoginConfigTitle => '登入方式沒有全部載入';

  @override
  String get uiEntryLoginConfigHint => '請重新載入登入方式後再試一次。';

  @override
  String get uiEntryProblemNetworkTitle => '連不上網站';

  @override
  String get uiEntryProblemNetworkHint => '檢查網路後再試一次。你的帳目都還在。';

  @override
  String get uiEntryProblemServerTitle => '伺服器暫時沒有回應';

  @override
  String get uiEntryProblemServerHint => '你的帳目都還在，請過一會兒再試一次。';

  @override
  String get uiEntryProblemTooManyTitle => '試太多次了';

  @override
  String get uiEntryProblemTooManyHint => '為了安全先暫停一下，請 15 分鐘後再試。';

  @override
  String get uiEntryProblemDisabledTitle => '這個帳號被停用了';

  @override
  String get uiEntryProblemDisabledHint => '停用期間無法登入，帳目仍會保留。需要協助時，請查看網站的聯絡方式。';

  @override
  String get uiEntryProblemSetupUnfinishedTitle => '這個網站還沒有設定好';

  @override
  String get uiEntryProblemSetupUnfinishedHint => '請架設的人先完成首次設定。';

  @override
  String get uiEntryProblemHumanTitle => '請先完成真人驗證';

  @override
  String get uiEntryProblemHumanHint => '勾選按鈕上方的方塊，再登入一次。';

  @override
  String get uiEntryProblemHumanDownTitle => '真人驗證暫時不能用';

  @override
  String get uiEntryProblemGoogleExpiredTitle => 'Google 登入放太久了';

  @override
  String get uiEntryProblemGoogleExpiredHint => '視窗開太久，或同時開了兩個登入頁。再按一次就可以。';

  @override
  String get uiEntryProblemGoogleRejectedTitle => 'Google 沒有完成登入';

  @override
  String get uiEntryProblemGoogleRejectedHint => '請再試一次，或改用先前設定的登入方式。';

  @override
  String get uiEntryProblemGoogleSetupTitle => 'Google 登入還沒有設定好';

  @override
  String get uiEntryProblemGoogleSetupHint => '請改用先前設定的登入方式。';

  @override
  String get uiEntryProblemGoogleUnverifiedTitle => 'Google 帳號的信箱還沒有驗證';

  @override
  String get uiEntryProblemGoogleUnverifiedHint => '先到 Google 完成信箱驗證，再回來登入。';

  @override
  String get uiEntryProblemOtherGoogleTitle => '這個信箱連結的是另一個 Google 帳號';

  @override
  String get uiEntryProblemOtherGoogleHint =>
      '請換成原本的 Google 帳號，或用 Passkey 登入，再到帳號設定更換。';

  @override
  String get uiEntryProblemEmailNotAllowedTitle => '這個信箱還不能註冊';

  @override
  String get uiEntryProblemEmailNotAllowedHint =>
      '已有帳號的話，請用原本的方式登入。第一次註冊時，請使用管理員已允許的信箱。';

  @override
  String get uiEntryProblemRegistrationClosedTitle => '這裡目前不開放新帳號';

  @override
  String get uiEntryProblemRegistrationClosedHint => '這裡只開放既有帳號登入。請使用原本的登入方式。';

  @override
  String get uiEntryProblemGoogleTitle => 'Google 登入沒有成功';

  @override
  String get uiEntryProblemGoogleHint => '請再試一次，或改用先前設定的登入方式。';

  @override
  String get uiEntryProblemPasskeyCancelledTitle => 'Passkey 登入沒有完成';

  @override
  String get uiEntryProblemPasskeyExpiredTitle => '這次登入放太久了';

  @override
  String get uiEntryProblemPasskeyExpiredHint => '再按一次就可以。';

  @override
  String get uiEntryProblemPasskeyUnknownTitle => '這把 Passkey 在這裡不能用';

  @override
  String get uiEntryProblemPasskeyUnknownHint =>
      '它可能已經被移除。請換另一把 Passkey，或用復原碼救回帳號。';

  @override
  String get uiEntryProblemPasskeyRejectedTitle => 'Passkey 沒有通過檢查';

  @override
  String get uiEntryProblemPasskeyRejectedHint =>
      '請再試一次。還是不行的話，換另一把 Passkey，或用復原碼救回帳號。';

  @override
  String get uiEntryProblemPasskeyTitle => 'Passkey 登入沒有成功';

  @override
  String get uiEntryProblemPasskeyHint => '請再試一次。還是不行的話，用復原碼救回帳號。';

  @override
  String get uiAppEntryWaitGoogle => '請在瀏覽器完成 Google 登入，完成後會回到這裡。';

  @override
  String get uiAppEntryWaitPasskey => '請在瀏覽器完成確認，完成後會回到這裡。';

  @override
  String get uiAppEntryWaitClosed => '瀏覽器已經關掉的話，按「取消」再登入一次。';

  @override
  String get uiAppEntryLapsed => '登入已經失效，再登入一次就能繼續';

  @override
  String get uiAppEntryServerTitle => 'App 連到哪裡';

  @override
  String uiAppEntryServerHint(Object host) {
    return '$host。這是固定的，不能在 App 裡更改。';
  }

  @override
  String get uiAppEntryProblemBrowserTitle => '瀏覽器沒有打開';

  @override
  String get uiAppEntryProblemBrowserHint =>
      '請確認手機裝了瀏覽器，例如 Chrome 或 Safari，再按一次。';

  @override
  String get uiAppEntryProblemGoogleUnfinishedTitle => 'Google 登入沒有完成';

  @override
  String get uiAppEntryProblemGoogleUnfinishedHint =>
      '可能是取消了，或等超過五分鐘。要登入就再按一次。';

  @override
  String get uiAppEntryProblemPasskeyUnfinishedHint =>
      '可能是取消了，或等超過五分鐘。再按一次，或看下面的「登不進去？」。';

  @override
  String get uiAppEntryProblemHumanDownHint => '可能是網路擋住了。換個網路，或過一會兒再試。';

  @override
  String get uiAppEntryProblemOriginSetupTitle => '伺服器還沒有開放 App 登入';

  @override
  String get uiAppEntryProblemOriginSetupHint => '請先用瀏覽器開啟平常登入的網站。';

  @override
  String get uiAppEntryProblemIntegrityTitle => '這個 App 沒有通過安全檢查';

  @override
  String get uiAppEntryProblemIntegrityHint =>
      '請從 Google Play 安裝官方的 AssetPilot 再試一次，或改用 Passkey。';

  @override
  String get uiAppEntryProblemAppleTitle => 'Apple 登入沒有成功';

  @override
  String get uiAppEntryProblemAppleHint => '請再試一次，或改用先前設定的登入方式。';

  @override
  String get uiAppStartAddTitle => '記下今天的午餐';

  @override
  String get uiAppStartHomeTitle => '這個月還能花多少？';

  @override
  String get publicHomeTagline => '個人資產管理';

  @override
  String get publicApiCreditsPageTitle => 'API 使用與授權';

  @override
  String get publicApiCreditsPageDescription =>
      '這裡列出 AssetPilot 會用到的外部服務，以及什麼時候會用到。完整的資料用途與其他選用整合，請看隱私權政策。';

  @override
  String get publicApiCreditsPageServiceKindsData => '資料查詢';

  @override
  String get publicApiCreditsPageServiceKindsAuth => '身份驗證';

  @override
  String get publicApiCreditsPageServiceKindsEmail => 'Email 通道';

  @override
  String get publicApiCreditsPageServiceKindsBackup => '雲端備份';

  @override
  String get publicApiCreditsPageServiceKindsPush => '手機通知';

  @override
  String get publicApiCreditsPageServiceKindsProtect => '安全與診斷';

  @override
  String get publicApiCreditsPageTransparencyText =>
      '不同功能會送出完成該功能所需的資料。以下說明各項傳輸的時機與範圍。';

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
  String publicApiCreditsPageServiceSummary(Object total) {
    return '此清單共 $total 項。服務方案與授權條款請查閱各官方網站。';
  }

  @override
  String get publicApiCreditsPageOfficialSite => '官方網站';

  @override
  String get featuresCommonAccount => '帳戶';

  @override
  String get featuresCommonDate => '日期';

  @override
  String get featuresCommonNote => '備註';

  @override
  String get featuresCommonStock => '股票';

  @override
  String get featuresCommonType => '類型';

  @override
  String get featuresCommonCurrency => '幣別';

  @override
  String get featuresCommonIncome => '收入';

  @override
  String get featuresCommonExpense => '支出';

  @override
  String get featuresCommonExcludeFromStats => '不計入統計';

  @override
  String get uiCategoriesAdd => '新增分類';

  @override
  String get uiCategoriesEdit => '編輯分類';

  @override
  String get uiCategoriesCountHead => '今年用了幾筆';

  @override
  String uiCategoriesCount(Object count) {
    return '$count 筆';
  }

  @override
  String get uiCategoriesCountNote => '父分類的筆數包含底下的子分類。';

  @override
  String get uiCategoriesSearch => '搜尋分類';

  @override
  String uiCategoriesSearchNone(Object keyword) {
    return '找不到「$keyword」';
  }

  @override
  String get uiCategoriesSearchClear => '清除搜尋';

  @override
  String get uiCategoriesSort => '調整順序';

  @override
  String get uiCategoriesEmptyExpense => '還沒有支出分類';

  @override
  String get uiCategoriesEmptyIncome => '還沒有收入分類';

  @override
  String get uiCategoriesEmptyHint => '新增之後，記帳時就能選。';

  @override
  String get uiCategoriesEmptyViewer => '帳本的人新增之後，就會出現在這裡。';

  @override
  String get uiCategoriesRestore => '加回預設分類';

  @override
  String uiCategoriesRestored(Object count) {
    return '加回了 $count 個分類';
  }

  @override
  String get uiCategoriesRestoredNone => '預設分類都在，沒有需要加回的。';

  @override
  String get uiCategoriesFormName => '名稱';

  @override
  String get uiCategoriesFormNeedName => '請輸入名稱';

  @override
  String uiCategoriesFormNameUsed(Object name) {
    return '已經有「$name」了，換一個名稱';
  }

  @override
  String get uiCategoriesFormIconHint => '圖示會依名稱自動換';

  @override
  String get uiCategoriesFormParent => '放在哪裡';

  @override
  String get uiCategoriesFormTop => '最上層';

  @override
  String uiCategoriesFormUnder(Object name) {
    return '「$name」底下';
  }

  @override
  String get uiCategoriesFormParentHint => '只能分兩層。';

  @override
  String get uiCategoriesFormHasChildren => '底下有子分類，不能再放到別的分類底下。';

  @override
  String get uiCategoriesFormColor => '顏色';

  @override
  String get uiCategoriesFormAuto => '自動，依名稱';

  @override
  String get uiCategoriesFormOther => '灰色';

  @override
  String get uiCategoriesFormCustom => '目前的顏色';

  @override
  String get uiCategoriesFormColor1 => '橘色';

  @override
  String get uiCategoriesFormColor2 => '藍綠色';

  @override
  String get uiCategoriesFormColor3 => '莓紅色';

  @override
  String get uiCategoriesFormColor4 => '天藍色';

  @override
  String get uiCategoriesFormColor5 => '橄欖色';

  @override
  String get uiCategoriesFormColor6 => '紫色';

  @override
  String get uiCategoriesFormColor7 => '草綠色';

  @override
  String get uiCategoriesFormColor8 => '咖啡色';

  @override
  String get uiCategoriesFormColor9 => '深藍色';

  @override
  String get uiCategoriesFormColor10 => '淡紫色';

  @override
  String uiCategoriesFormUsed(Object year, Object total) {
    return '今年 $year 筆，全部 $total 筆';
  }

  @override
  String uiCategoriesFormUsedAll(Object total) {
    return '全部 $total 筆';
  }

  @override
  String get uiCategoriesFormUnused => '還沒有交易用到';

  @override
  String get uiCategoriesFormSee => '看這些交易';

  @override
  String get uiCategoriesFormAddChild => '新增子分類';

  @override
  String get uiCategoriesFormGone => '這個分類已經被刪掉了';

  @override
  String uiCategoriesFormUpdated(Object name) {
    return '已改好「$name」';
  }

  @override
  String uiCategoriesFormCreated(Object name) {
    return '已新增「$name」';
  }

  @override
  String get uiCategoriesArrangeHint => '記帳選分類時，也照這個順序。';

  @override
  String get uiCategoriesArrangeWhich => '要排哪一層';

  @override
  String get uiCategoriesArrangeTop => '最上層的分類';

  @override
  String uiCategoriesArrangeToTop(Object name) {
    return '把「$name」移到最上面';
  }

  @override
  String uiCategoriesArrangeUp(Object name) {
    return '把「$name」往上移';
  }

  @override
  String uiCategoriesArrangeDown(Object name) {
    return '把「$name」往下移';
  }

  @override
  String get uiCategoriesArrangeDone => '順序存好了';

  @override
  String get uiCategoriesArrangeNone => '這一層不到兩個分類，不用排。';

  @override
  String uiCategoriesDelTitle(Object name) {
    return '刪除「$name」？';
  }

  @override
  String get uiCategoriesDelChecking => '正在看有沒有交易用到…';

  @override
  String get uiCategoriesDelFailed => '讀不到這個分類有幾筆交易，先不刪。';

  @override
  String uiCategoriesDelUsed(Object count, Object name) {
    return '有 $count 筆交易用到「$name」，要先改到別的分類才能刪。只改分類，日期和金額都不變。';
  }

  @override
  String uiCategoriesDelUsedChildren(Object name, Object count) {
    return '「$name」和底下的子分類共有 $count 筆交易，要先改到別的分類才能刪。只改分類，日期和金額都不變。';
  }

  @override
  String get uiCategoriesDelTarget => '改到哪個分類';

  @override
  String get uiCategoriesDelNeedTarget => '先選要改到哪個分類';

  @override
  String get uiCategoriesDelNoTarget => '沒有其他同類的分類可以改。先新增一個，再回來刪除。';

  @override
  String get uiCategoriesDelMoveAndDelete => '改好並刪除';

  @override
  String uiCategoriesDelMoving(Object done, Object left) {
    return '已改 $done 筆，還有 $left 筆…';
  }

  @override
  String uiCategoriesDelChildren(Object count, Object names) {
    return '會一起刪除 $count 個子分類：$names';
  }

  @override
  String get uiCategoriesDelNoTransactions => '沒有交易用到它，記好的帳都不受影響。';

  @override
  String get uiCategoriesDelInvoice => '發票品項如果選了它，會變成還沒分類。';

  @override
  String uiCategoriesDelRules(Object names) {
    return '固定收支「$names」也用這個分類，刪掉後會停止自動記帳。請先換一個分類。';
  }

  @override
  String get uiCategoriesDelRulesLink => '去換分類';

  @override
  String uiCategoriesDelPlans(Object names) {
    return '用到它的預算和存錢目標（$names）會找不到分類，要重新選。';
  }

  @override
  String get uiCategoriesDelBudget => '這個月的預算';

  @override
  String uiCategoriesDelPartly(Object count) {
    return '還有 $count 筆不能從這裡改，分類還沒刪。請到交易頁修改後再試一次。';
  }

  @override
  String get uiCategoriesDelConflict => '有交易剛被別人改過，分類還沒刪。已經改好的會留著，再試一次會接著改。';

  @override
  String get uiCategoriesDelUnsure => '沒收到回應，不確定做到哪裡。再試一次會先核對，接著做完。';

  @override
  String uiCategoriesDelDone(Object name) {
    return '已刪除「$name」';
  }

  @override
  String get uiCategoriesHeadExpense => '支出分類';

  @override
  String get uiCategoriesHeadIncome => '收入分類';

  @override
  String get featuresRecurringAdd => '新增固定收支';

  @override
  String get featuresRecurringEdit => '編輯固定收支';

  @override
  String get featuresRecurringFxFeeLabel => '海外手續費（TWD）';

  @override
  String get featuresRecurringFrequency => '頻率';

  @override
  String get featuresRecurringStartDate => '起始日期';

  @override
  String get featuresRecurringFrequencyLabelsDaily => '每日';

  @override
  String get featuresRecurringFrequencyLabelsWeekly => '每週';

  @override
  String get featuresRecurringFrequencyLabelsMonthly => '每月';

  @override
  String get featuresRecurringFrequencyLabelsYearly => '每年';

  @override
  String uiPlanDay(Object month, Object day) {
    return '$month 月 $day 日';
  }

  @override
  String uiPlanDayYear(Object year, Object month, Object day) {
    return '$year 年 $month 月 $day 日';
  }

  @override
  String get uiPlanSave => '存好';

  @override
  String get uiPlanSaveChanges => '存好修改';

  @override
  String get uiPlanDelete => '刪除';

  @override
  String get uiPlanNoUndo => '刪除後不能復原。';

  @override
  String get uiPlanUnsure => '沒收到回應，不確定有沒有存好。按「再試一次」會先核對，不會存成兩筆。';

  @override
  String get uiPlanEdit => '編輯';

  @override
  String get uiBudgetTotalName => '總預算';

  @override
  String get uiBudgetFixedTitle => '固定支出';

  @override
  String uiBudgetFixedShare(Object amount, Object percent) {
    return '平均每月 $amount，占總預算的 $percent%';
  }

  @override
  String uiBudgetFixedOver(Object amount, Object over) {
    return '平均每月 $amount，比總預算多 $over';
  }

  @override
  String uiBudgetFixedMonthly(Object amount) {
    return '平均每月 $amount';
  }

  @override
  String uiBudgetFixedStopped(Object count) {
    return '$count 筆固定支出停住了，不會自動記帳。';
  }

  @override
  String uiBudgetFixedMore(Object count, Object amount) {
    return '還有 $count 筆，共 $amount';
  }

  @override
  String get uiBudgetFixedAllPaid => '這個月的都扣完了。';

  @override
  String get uiGoalsEmpty => '還沒有存錢目標';

  @override
  String uiGoalsRemaining(Object amount) {
    return '還差 $amount';
  }

  @override
  String uiGoalsFinish(Object month) {
    return '$month存到';
  }

  @override
  String get uiGoalsOnTime => '和目標同一個月';

  @override
  String get uiGoalsPaceSoon => '滿兩週後估算';

  @override
  String get uiGoalsPaceNone => '還沒開始存';

  @override
  String get uiGoalsPaceFar => '50 年內存不到';

  @override
  String get uiGoalsPlanEmpty => '還沒有貸款';

  @override
  String get uiGoalsPaceFlat => '設定目標後沒有變多';

  @override
  String get uiRecurringAdd => '新增固定收支';

  @override
  String get uiRecurringResume => '恢復';

  @override
  String get uiRecurringPause => '暫停';

  @override
  String get uiRecurringStatsOut => '不計入統計';

  @override
  String get uiRecurringStatsIn => '計入統計';

  @override
  String uiRecurringMissedMany(Object date, Object count) {
    return '從 $date起有 $count 期還沒記。';
  }

  @override
  String uiRecurringMissedOne(Object date) {
    return '$date這一期還沒記。';
  }

  @override
  String get uiRecurringCatchUp => '現在補記';

  @override
  String uiRecurringTrouble(Object count) {
    return '$count 筆沒有自動記帳';
  }

  @override
  String get uiRecurringSoon => '接下來 7 天';

  @override
  String uiRecurringCaughtUp(Object count) {
    return '補記了 $count 筆';
  }

  @override
  String get uiRecurringNothing => '沒有需要補記的';

  @override
  String uiRecurringSumExcluded(Object count) {
    return '有 $count 筆不計入統計，沒有算進來。';
  }

  @override
  String get uiRecurringFoundTitle => '可能是固定收支';

  @override
  String get uiTransferAdminTitle => '管理服務備份';

  @override
  String get uiTransferViewerTitle => '你在這本帳本只能查看，所以不能匯入';

  @override
  String get uiTransferViewerHint => '仍然可以匯出。要匯入資料，請帳本的擁有者把你改成可以編輯。';

  @override
  String get uiTransferImportTitle => '把試算表或別的 App 的資料放進來';

  @override
  String get uiTransferImportHint => '選好檔案後會先給你看會新增幾筆，按下「匯入」以前都不會改到帳。';

  @override
  String get uiTransferImportChoose => '選擇 CSV 檔案';

  @override
  String get uiTransferImportChange => '換一個';

  @override
  String get uiTransferImportAnother => '再匯入一個檔案';

  @override
  String get uiTransferImportFileHint =>
      '逗號、分號、Tab 分隔和 Big5 都認得。一次最多 10 MB、20,000 筆。';

  @override
  String uiTransferImportRows(Object count) {
    return '$count 筆資料';
  }

  @override
  String get uiTransferImportEmpty => '這個檔案沒有可以匯入的資料。第一列要是欄位名稱，第二列開始才是內容。';

  @override
  String get uiTransferImportUnreadable => '這個檔案讀不到。確認檔案還在原本的位置，再選一次。';

  @override
  String get uiTransferImportColumnsTitle => '檔案可以有哪些欄位';

  @override
  String get uiTransferImportMust => '（必填）';

  @override
  String get uiTransferImportColumnsHint =>
      '從這裡匯出的檔案可以直接匯入。欄位名稱不一樣也沒關係，選好檔案後可以自己對應。';

  @override
  String get uiTransferImportKind => '檔案裡是什麼資料';

  @override
  String get uiTransferImportKindHint => '依欄位名稱猜的，不對就改。';

  @override
  String uiTransferImportGo(Object count) {
    return '匯入 $count 筆';
  }

  @override
  String get uiTransferImportGoAnyway => '仍然匯入';

  @override
  String get uiTransferImportGoPlain => '匯入';

  @override
  String uiTransferImportInto(Object ledger) {
    return '會存進「$ledger」。帳上已經有的會略過，不會改到原本的內容。';
  }

  @override
  String uiTransferImportIntoShared(Object ledger) {
    return '會存進共用帳本「$ledger」，其他成員也看得到。帳上已經有的會略過。';
  }

  @override
  String get uiTransferImportUnsure =>
      '沒收到完整的回應，不確定有沒有寫入，伺服器可能還在處理。過幾分鐘再匯入同一個檔案，帳上已經有的會自動略過。';

  @override
  String uiTransferImportOpenQuote(Object row) {
    return '第 $row 列有引號沒有關起來，從那裡開始分不清楚哪裡是下一筆，所以還沒有匯入任何資料。用試算表打開檔案，重新另存成 CSV 再選一次。';
  }

  @override
  String get uiTransferMapTitle => '欄位對應';

  @override
  String uiTransferMapCount(Object count) {
    return '對應了 $count 欄';
  }

  @override
  String get uiTransferMapHint => '每一格是這裡的欄位，選檔案裡的哪一欄要放進來。';

  @override
  String uiTransferMapExample(Object text) {
    return '例如：$text';
  }

  @override
  String get uiTransferMapPick => '選擇一欄';

  @override
  String get uiTransferMapNone => '不使用';

  @override
  String get uiTransferMapAllExpense => '每一筆都是支出';

  @override
  String get uiTransferMapAllIncome => '每一筆都是收入';

  @override
  String uiTransferMapMissing(Object names) {
    return '檔案裡找不到$names，在「欄位對應」選一欄才能匯入。';
  }

  @override
  String get uiTransferMapRenamed => '檔案裡有同名的欄位，後面的加上了編號';

  @override
  String uiTransferMapRenamedAs(Object name, Object text) {
    return '「$name」，例如：$text';
  }

  @override
  String get uiTransferPreviewCounting => '正在和帳上的比對…';

  @override
  String uiTransferPreviewTitle(Object count) {
    return '會新增 $count 筆';
  }

  @override
  String get uiTransferPreviewNothing => '沒有新的可以匯入';

  @override
  String uiTransferPreviewSkipped(Object count) {
    return '大約略過 $count 筆，帳上已經有一樣的。';
  }

  @override
  String get uiTransferPreviewUnknown => '帳上已經有的會在匯入時略過，結果會寫幾筆。';

  @override
  String uiTransferPreviewAccounts(Object count, Object names) {
    return '會自動建立 $count 個帳戶：$names';
  }

  @override
  String uiTransferPreviewCategories(Object count, Object names) {
    return '會自動建立 $count 個分類：$names';
  }

  @override
  String uiTransferPreviewAndMore(Object count) {
    return ' 等 $count 個';
  }

  @override
  String uiTransferPreviewProblems(Object count) {
    return '$count 筆有問題，不會匯入';
  }

  @override
  String uiTransferPreviewRow(Object row, Object reason) {
    return '第 $row 列：$reason';
  }

  @override
  String uiTransferPreviewMoreRows(Object count) {
    return '還有 $count 筆';
  }

  @override
  String get uiTransferPreviewProblemsHint =>
      '可以先回去改檔案，也可以先匯入其他的。匯入後能下載沒成功的那幾列。';

  @override
  String get uiTransferPreviewSample => '前幾筆長這樣';

  @override
  String uiTransferPreviewShort(Object count, Object rows) {
    return '$count 列的格子比標題少，少的當成空白：第 $rows 列';
  }

  @override
  String uiTransferPreviewUnused(Object names) {
    return '沒有用到、不會匯入的欄位：$names';
  }

  @override
  String get uiTransferProblemDate => '日期看不懂，要像 2026/12/24';

  @override
  String get uiTransferProblemAmount => '金額看不懂，要是大於 0 的數字';

  @override
  String get uiTransferProblemType => '類型看不懂，要是收入、支出、轉出或轉入（股票是買進或賣出）';

  @override
  String get uiTransferProblemName => '名稱是空的';

  @override
  String get uiTransferProblemSymbol => '沒有股票代號';

  @override
  String get uiTransferProblemNumber => '數字不對，或彼此不一致';

  @override
  String get uiTransferProblemDay => '結帳日要是 1 到 31';

  @override
  String get uiTransferProblemParent => '找不到上層分類';

  @override
  String get uiTransferProblemEmpty => '現金股利和股票股利都是空的';

  @override
  String get uiTransferProblemExtra => '格子比標題多，可能是內容裡的逗號沒有加引號';

  @override
  String get uiTransferProgressLabel => '匯入進度';

  @override
  String uiTransferProgressCount(Object count, Object total) {
    return '正在匯入 $count／$total 筆';
  }

  @override
  String uiTransferProgressPlain(Object total) {
    return '正在匯入 $total 筆…';
  }

  @override
  String get uiTransferProgressElsewhere => '上一個匯入還在進行';

  @override
  String get uiTransferProgressElsewhereHint => '做完以後才能匯入下一個檔案。';

  @override
  String get uiTransferProgressPhaseParsing => '正在讀檔案';

  @override
  String get uiTransferProgressPhaseValidating => '正在檢查每一筆';

  @override
  String get uiTransferProgressPhaseAuto_create => '正在建立帳戶和分類';

  @override
  String get uiTransferProgressPhaseWriting => '正在存進帳本';

  @override
  String get uiTransferProgressPhasePairing => '正在配對轉帳';

  @override
  String get uiTransferProgressPhaseFinalizing => '快好了';

  @override
  String get uiTransferProgressPhaseMatching => '正在比對發票';

  @override
  String uiTransferResultDownload(Object count) {
    return '下載沒成功的 $count 列';
  }

  @override
  String get uiTransferResultDownloadHint => '最後多一欄寫原因。改好後可以直接匯入這個檔案。';

  @override
  String get uiTransferResultReasonColumn => '錯誤原因';

  @override
  String get uiTransferResultFailedName => '沒成功的';

  @override
  String get uiTransferResultSeeTransactions => '去看交易';

  @override
  String get uiTransferResultSeeAccounts => '去看帳戶';

  @override
  String get uiTransferResultSeeCategories => '去看分類';

  @override
  String get uiTransferResultSeeStocks => '去看持股';

  @override
  String get uiTransferResultSeeDividends => '去看股利';

  @override
  String get uiTransferExportTitle => '拿去試算表看';

  @override
  String get uiTransferExportHint =>
      '匯出目前這本帳本的資料，用 Excel、Numbers 或 Google 試算表打開。';

  @override
  String get uiTransferExportReal =>
      '匯出的檔案一律是真正的金額。畫面上隱藏金額時，檔案裡也不會隱藏，分享以前請先看一下。';

  @override
  String get uiTransferExportHiddenNow => '你現在隱藏了金額，但匯出的檔案仍然是真正的金額。分享以前請先看一下。';

  @override
  String get uiTransferExportEverything => '從第一筆到現在';

  @override
  String get uiTransferExportInRange => '只有上面選的期間';

  @override
  String get uiTransferExportNoRange => '全部，不受期間影響';

  @override
  String get uiTransferExportBackwards => '結束日要在起始日之後。';

  @override
  String uiTransferExportActionOf(Object action, Object name) {
    return '$action：$name';
  }

  @override
  String uiTransferExportFailed(Object name) {
    return '「$name」沒有匯出。確認網路後再試一次。';
  }

  @override
  String get uiTransferBundleTitle => '備份我的資料';

  @override
  String get uiTransferBundleHint => '下載一份個人帳本資料和收據照片，或用備份檔補回資料。';

  @override
  String get uiTransferBundleInside =>
      '裡面有交易、帳戶、分類、標籤、發票、預算、固定收支、匯率、股票，以及收據照片。';

  @override
  String get uiTransferBundleOutside => '這份備份不包含存錢目標、貸款、對帳紀錄、報表排程或共用帳本。';

  @override
  String get uiTransferBundleMerge => '補回時只加進缺少的，不會刪除或覆蓋你現在的資料。';

  @override
  String get uiTransferBundleDownload => '下載我的資料';

  @override
  String get uiTransferBundleRestore => '從檔案補回';

  @override
  String get uiTransferBundleDownloaded => '下載好了。檔案沒有加密，請收在安全的地方。';

  @override
  String get uiTransferBundleDownloadFailed => '沒有下載成功。確認網路後再試一次。';

  @override
  String get uiTransferBundlePacking => '正在打包，照片多的話要幾分鐘。先留在這一頁。';

  @override
  String get uiTransferBundleUnsure =>
      '沒收到完整的回應，不確定有沒有補完。過幾分鐘再用同一個檔案補一次，已經有的會自動略過。';

  @override
  String uiTransferBundleNoPhotos(Object count) {
    return '有 $count 張照片暫時讀不到，沒有放進備份檔。請稍後再下載一次。';
  }

  @override
  String get uiTransferBundleOversize => '備份檔超過 200 MB，無法用它補回資料。';

  @override
  String get uiTransferBundleAsk => '用這個檔案補回資料？';

  @override
  String uiTransferBundleAskHint(Object name) {
    return '「$name」裡有、而你現在沒有的資料會加進個人帳本。現有的不會刪除或覆蓋，但加進來以後不能一次全部拿掉。';
  }

  @override
  String get uiTransferBundleAskYes => '補回資料';

  @override
  String uiAppTransferLedgerSwitched(Object ledger) {
    return '帳本換成「$ledger」了，剛才選的檔案沒有匯入。要匯入到這一本，請再選一次。';
  }

  @override
  String uiAppTransferToLedger(Object ledger) {
    return '匯入到「$ledger」';
  }

  @override
  String get uiAppTransferLeave => '可以離開這一頁，伺服器會繼續做完。之後回到這裡就看得到結果。';

  @override
  String get uiAppTransferNotSent => '連不上伺服器，還沒有送出，什麼都沒有改。連上網路後再按一次就好。';

  @override
  String get uiAppTransferChecking => '沒收到回應，正在向伺服器查這次到底有沒有做完。先不要再送一次。';

  @override
  String get uiAppTransferCheckAgain => '再查一次';

  @override
  String get uiAppTransferNotReceived => '伺服器沒有收到這次匯入，帳本沒有改到。再按一次匯入就好。';

  @override
  String get uiAppTransferFromLog => '回應沒有收完整，這是伺服器記下的筆數。';

  @override
  String get uiAppTransferFromLogErrors =>
      '想看是哪幾列、為什麼，再匯入同一個檔案就會列出來，帳上已經有的會自動略過。';

  @override
  String get uiAppTransferReading => '正在讀檔案…';

  @override
  String get uiAppTransferSaved => '存好了。';

  @override
  String get uiAppTransferNotCsv => '這不是 CSV 檔案。Excel 的檔案請先另存成 CSV，再選一次。';

  @override
  String get uiAppTransferBundleNotZip => '這不是資料包。請選從「下載我的資料」存下來的 .zip 檔案。';

  @override
  String uiAppTransferExported(Object name) {
    return '匯出了「$name」，檔案在你剛才選的位置。';
  }

  @override
  String get uiAppTransferNoLimit => '不限';

  @override
  String uiAppTransferClearDay(Object name) {
    return '清除$name';
  }

  @override
  String uiAppTransferOnlyLedger(Object ledger) {
    return '這裡匯出的是「$ledger」。';
  }

  @override
  String get uiAppTransferLedgerBundle => '整本帳本的資料和照片';

  @override
  String get uiAppTransferLedgerBundleHint =>
      '把這本帳本的資料和照片裝成一個檔案。檔案沒有加密，請收在安全的地方。';

  @override
  String get uiAppTransferLedgerBundleGet => '下載整本帳本';

  @override
  String get uiAppTransferLedgerBundleNot => '沒有存錢目標、貸款、對帳紀錄和報表排程。';

  @override
  String get uiAppTransferBundleRestoring =>
      '正在補回，照片多的話最久 30 分鐘。檔案傳完以前不要離開 App，否則會中斷。';

  @override
  String uiAppTransferBundleSent(Object done, Object total) {
    return '已經傳了 $done／$total MB';
  }

  @override
  String get uiAppTransferBundleArrived => '檔案傳好了，伺服器正在補回。';

  @override
  String uiAppTransferBundleGot(Object done) {
    return '已經下載 $done MB';
  }

  @override
  String get uiTransferBundleCut => '檔案還沒傳完就斷線了，沒有補回任何資料。請連上較穩定的網路再試一次。';

  @override
  String get uiTransferBundleTooLarge => '檔案超過上傳限制。補回資料的檔案上限為 200 MB。';

  @override
  String get uiAppTransferBundleNotDone => '這次沒有補完。再用同一個檔案補一次，已經有的會自動略過。';

  @override
  String uiAppTransferBundleFromLog(Object imported, Object skipped) {
    return '補好了：新增 $imported 筆，略過 $skipped 筆已經有的。';
  }

  @override
  String uiTransferBundlePhotos(Object count) {
    return '有 $count 張照片沒有補回。再用同一個檔案補一次；還是一樣的話，是檔案裡沒有這些照片。';
  }

  @override
  String get uiTransferDatabaseTitle => '備份整個網站';

  @override
  String get uiTransferDatabaseHint => '包含所有使用者、所有帳本。只有超級管理員可以操作。';

  @override
  String get uiTransferDatabaseDownloadTitle => '下載一份備份';

  @override
  String get uiTransferDatabaseDownloadHint => '檔案用你設的密語加密，忘記密語就打不開。';

  @override
  String get uiTransferDatabaseRestoreTitle => '用備份還原';

  @override
  String get uiTransferDatabaseRestoreHint =>
      '會用備份蓋掉現在的全部資料。可以用 .apb 或舊版的 .sql。';

  @override
  String get uiTransferDatabaseChoose => '選擇備份檔案';

  @override
  String get uiTransferDatabaseDownloaded => '備份下載好了。把檔案和密語分開保管。';

  @override
  String get uiTransferDatabaseDownloadOffline => '網路中斷，沒有下載成功。連上網路後再試一次。';

  @override
  String get uiTransferPassphraseDownload => '下載整個網站的備份';

  @override
  String get uiTransferPassphraseCloud => '上傳備份到 MEGA S4';

  @override
  String get uiTransferPassphraseHint => '先設一組密語來加密備份。以後還原要用同一組，忘記就打不開。';

  @override
  String get uiTransferPassphraseRule => '至少 16 個字。和備份檔分開保管。';

  @override
  String get uiTransferPassphraseDownloadGo => '下載備份';

  @override
  String get uiTransferPassphraseCloudGo => '上傳備份';

  @override
  String get uiTransferPassphraseDownloadWorking => '正在準備備份，資料多的話要幾分鐘。先留在這一頁。';

  @override
  String get uiTransferPassphraseCloudWorking => '正在上傳，資料多的話要幾分鐘。先留在這一頁。';

  @override
  String get uiTransferRestoreWord => '還原';

  @override
  String get uiTransferRestoreTitle => '用備份蓋掉整個網站？';

  @override
  String get uiTransferRestoreImpact =>
      '所有使用者現在的帳、帳戶、設定都會換成備份當時的內容。備份之後新增或修改的都會不見。';

  @override
  String get uiTransferRestoreFile => '要用的備份：';

  @override
  String get uiTransferRestoreCopy => '開始以前，伺服器會先用下面的密語把現在的資料另存一份副本。';

  @override
  String get uiTransferRestoreOthers => '還原期間所有人都不能使用，最久 30 分鐘。';

  @override
  String get uiTransferRestoreAfter => '完成後要重新登入。中途失敗時，伺服器會自動換回現在的資料。';

  @override
  String get uiTransferRestoreBackupFirst => '先下載現在的備份';

  @override
  String get uiTransferRestoreOldPassphrase => '當時備份用的那一組密語。';

  @override
  String uiTransferRestoreType(Object word) {
    return '輸入「$word」才能繼續';
  }

  @override
  String get uiTransferRestoreGo => '還原整個網站';

  @override
  String get uiTransferRestoreIdentity => '正在確認是你本人…';

  @override
  String get uiTransferRestoreDone => '還原好了，請重新登入';

  @override
  String get uiTransferRestoreDoneHint => '網站現在是備份當時的內容。';

  @override
  String get uiTransferRestoreFailed => '沒有還原成功';

  @override
  String get uiTransferMegaHint => '把加密的整站備份放到雲端，主機壞掉時還找得回來。';

  @override
  String get uiTransferMegaUnset => '還沒設定';

  @override
  String uiTransferMegaMissing(Object count) {
    return '還少 $count 項設定，補齊以後才能上傳。';
  }

  @override
  String get uiTransferMegaUpload => '上傳一份備份';

  @override
  String get uiTransferMegaReadOnly => '只有超級管理員可以上傳或更改設定。';

  @override
  String get uiTransferMegaKeepKey => '留空就沿用原本的。';

  @override
  String get uiTransferMegaSaved => '存好設定，馬上生效。';

  @override
  String get uiTransferMegaUnsure =>
      '沒收到回應，不確定有沒有上傳完成。到 MEGA S4 看有沒有剛剛這個時間的檔案；沒有的話再上傳一次，多一份也不影響舊的。';

  @override
  String get uiTransferMegaSaveUnknown =>
      '沒收到回應，不確定有沒有存好，現在也讀不到設定。連上網路後重新整理，看上面的設定和你填的一不一樣。';

  @override
  String get uiTransferResticHint => '伺服器自動定期備份整個網站，不必有人在旁邊。';

  @override
  String get uiTransferResticNever => '還沒備份過';

  @override
  String get uiTransferResticRunning => '正在備份，可以離開這一頁，伺服器會繼續做完。';

  @override
  String get uiTransferResticQueued => '已經排進去，輪到就會開始。可以離開這一頁。';

  @override
  String get uiTransferResticNotReady => '主機還沒有準備好備份的位置和密語，要先由管理主機的人設定。';

  @override
  String get uiTransferResticMinimumHint => '超過天數的會刪除，但至少留這麼多份。';

  @override
  String get uiTransferResticLoadFailed => '讀不到備份狀態，每十秒會自動再試。';

  @override
  String get uiTransferResticStale => '更新不到最新狀態，下面是上次讀到的。每十秒會自動再試。';

  @override
  String get uiTransferResticSaveUnsure =>
      '沒收到回應，不確定有沒有存好。連上網路後重新整理，看看條件是不是你填的。';

  @override
  String get uiTransferResticNotSaved => '伺服器現在還是原本的條件，可能沒有存好。再存一次。';

  @override
  String get uiTransferResticStartUnsure =>
      '沒收到回應，不確定有沒有排進去。上面的狀態會自動更新，沒有變成「等待執行」或「備份中」再按一次。';

  @override
  String get uiAppBackupDone => '還原好了';

  @override
  String get uiAppBackupUploading => '正在上傳備份。傳完以前不要關掉 App，否則會取消。';

  @override
  String get uiAppBackupHandling => '備份傳完了，伺服器正在還原，最久 30 分鐘。';

  @override
  String get uiAppBackupStay => '送出以後讓 App 開著，不要切到別的 App，也不要關掉螢幕。';

  @override
  String uiAppBackupGot(Object size) {
    return '已經收到 $size。';
  }

  @override
  String uiAppBackupSent(Object sent, Object total) {
    return '已經傳了 $sent，共 $total。';
  }

  @override
  String get uiAppBackupNotKept => '你沒有選存放的位置，備份沒有留下來。要留一份就再下載一次。';

  @override
  String get uiAppBackupNotABackup =>
      '收到的不是備份檔，所以沒有存下來。可能是公共 Wi-Fi 要先登入，連好以後再試一次。';

  @override
  String get uiAppBackupNotSent => '連不上伺服器，還沒有開始。連上網路後再試一次。';

  @override
  String get uiAppBackupSending => '還原還在進行，先不要再還原一次。';

  @override
  String get uiAppBackupChecking => '沒收到伺服器的回應，不確定有沒有還原完成。正在向伺服器查結果，先不要再還原一次。';

  @override
  String get uiAppBackupPaused => '伺服器現在暫停使用，可能還在還原。先不要再還原一次，有結果會寫在這裡。';

  @override
  String get uiAppBackupUnreachable => '現在連不上伺服器，查不到有沒有還原完成。先不要再還原一次，連上後會自動再查。';

  @override
  String get uiAppBackupCheckNow => '現在查';

  @override
  String get uiAppBackupNoTrace =>
      '伺服器沒有這次還原的紀錄，現在也沒有在還原，可能沒有開始。先看看資料是不是備份當時的內容，再決定要不要重來。';

  @override
  String get uiAppBackupUndone => '中途失敗，已經換回還原前的資料。';

  @override
  String get uiAppBackupStuck => '中途失敗，也無法自動換回來。請管理主機的人用還原前的加密副本復原。';

  @override
  String get uiTransferRestoreIncomplete =>
      '備份沒有傳完，所以沒有還原，資料沒有改變。連上比較穩的網路再試一次。一直這樣的話，可能是網站限制了上傳的大小，請問管理主機的人。';

  @override
  String get uiAppBackupWrongPhrase => '密語不對或檔案不完整，所以沒有還原，資料沒有改變。';

  @override
  String get uiAppBackupRefused => '伺服器沒有接受這次還原，資料沒有改變。';

  @override
  String get uiAppBackupSignedOut => '登入失效了，可能是網站已經還原完成。重新登入後再打開備份的畫面看結果。';

  @override
  String get uiAppBackupEditRestic => '改備份條件';

  @override
  String get uiAppBackupWrongDays => '填 1 到 3,650 的整數。';

  @override
  String get uiAppBackupWrongLeast => '填 8 到 10,000 的整數。';

  @override
  String uiAppBackupMegaUnsure(Object now) {
    return '沒收到回應，不確定有沒有存好。伺服器現在的設定是：$now。和你填的不同就再存一次。金鑰不會顯示，改過金鑰的話請再存一次。';
  }

  @override
  String get featuresDataTransferExportStartDate => '匯出起始日';

  @override
  String get featuresDataTransferExportEndDate => '匯出結束日';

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
  String featuresDataTransferMessagesImportComplete(Object name) {
    return '$name 匯入完成';
  }

  @override
  String get featuresDataTransferMessagesImportNotWritten =>
      '匯入沒有完成，資料都沒有寫入。請稍後再試一次。';

  @override
  String get featuresDataTransferMessagesImportTooLarge =>
      '檔案太大，資料都沒有寫入。一次最多 10 MB、20,000 筆，請拆成幾個檔案再匯入。';

  @override
  String get featuresDataTransferMessagesRestoreDone => '還原完成';

  @override
  String get featuresDataTransferMessagesDbExportFailed => '資料庫備份失敗';

  @override
  String get featuresDataTransferMessagesDbRestoreFailed => '資料庫還原失敗';

  @override
  String featuresDataTransferMessagesUploadedTo(Object bucket, Object key) {
    return '已上傳至 $bucket/$key';
  }

  @override
  String get featuresDataTransferMessagesMegaBackupFailed => 'MEGA S4 備份失敗';

  @override
  String get featuresDataTransferMessagesSaveFailed => '設定儲存失敗';

  @override
  String get featuresDataTransferResticTitle => 'Restic 定期備份';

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
  String get featuresDataTransferResticErrorsInvalid_backup_recipient =>
      '備份公鑰無效，密鑰無法上鎖，所以這次沒有備份。請檢查 ASSETPILOT_BACKUP_RECIPIENT。';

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
  String get featuresDataTransferDatabaseDownload => '下載加密備份';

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
  String get featuresDataTransferDatabaseLegacyPassphraseHelp =>
      '請設定一組新密語，保護還原前建立的回復副本。';

  @override
  String get featuresDataTransferDatabaseInvalidBackup =>
      '請選擇完整且支援的 AssetPilot .apb 或 .sql 備份檔。';

  @override
  String get featuresDataTransferDatabaseUploadTooLarge =>
      '備份大小超過上限。SQL 上限為 200 MiB，部署的上傳限制可能更低。';

  @override
  String featuresDataTransferDatabaseSnapshotLocation(Object path) {
    return '還原前的加密副本位於 $path。';
  }

  @override
  String get featuresDataTransferMegaTitle => 'MEGA S4 雲端備份';

  @override
  String get featuresDataTransferMegaState => '狀態：';

  @override
  String get featuresDataTransferMegaConfigured => '已設定';

  @override
  String get featuresDataTransferMegaNotConfigured => '尚未完整設定';

  @override
  String get featuresDataTransferMegaBucket => 'Bucket：';

  @override
  String get featuresDataTransferMegaConfigure => '設定';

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
  String get featuresAccountsCardDisabled => '信用卡已停用';

  @override
  String get featuresAccountsRepaymentTitle => '信用卡還款';

  @override
  String get featuresAccountsRepaymentPaymentAccount => '付款帳戶';

  @override
  String get featuresAccountsMessagesCurrencyInvalid => '幣別格式錯誤（需為 3 碼英文字母）';

  @override
  String get uiAppAccTitle => '帳戶';

  @override
  String get uiAppAccReadOnly => '唯讀';

  @override
  String get uiAppAccPickOne => '選一個帳戶，這裡會顯示明細';

  @override
  String get uiAppAccTotal => '總資產';

  @override
  String get uiAppAccInvest => '投資';

  @override
  String get uiAppAccDebt => '負債';

  @override
  String get uiAppAccSetRate => '設定匯率';

  @override
  String get uiAppAccGroupCash => '現金與銀行';

  @override
  String get uiAppAccGroupCard => '信用卡';

  @override
  String get uiAppAccGroupSecurities => '證券';

  @override
  String get uiAppAccGroupOther => '其他';

  @override
  String get uiAppAccGroupDisabled => '已停用的信用卡';

  @override
  String get uiAppAccOwed => '目前欠款';

  @override
  String get uiAppAccPrepaid => '多繳';

  @override
  String get uiAppAccNoDebt => '沒有欠款';

  @override
  String get uiAppAccBalance => '餘額';

  @override
  String get uiAppAccInTwd => '約當台幣';

  @override
  String get uiAppAccNoRate => '沒有匯率';

  @override
  String uiAppAccNoRateLong(Object currency) {
    return '還沒有 $currency 的匯率，所以這個帳戶沒有算進總資產。';
  }

  @override
  String uiAppAccCloseToday(Object date) {
    return '今天 $date 結帳';
  }

  @override
  String uiAppAccCloseIn(Object date, Object days) {
    return '$date 結帳，還有 $days 天';
  }

  @override
  String uiAppAccCycleSpent(Object amount) {
    return '這一期刷了 $amount';
  }

  @override
  String get uiAppAccNoClosing => '沒有設定結帳日';

  @override
  String get uiAppAccExcluded => '不計入總資產';

  @override
  String get uiAppAccIncluded => '計入總資產';

  @override
  String get uiAppAccRates => '匯率';

  @override
  String get uiAppAccRatesHint => '外幣換成台幣用的';

  @override
  String get uiAppAccEmpty => '先加第一個帳戶';

  @override
  String get uiAppAccEmptyHint => '錢包、銀行、信用卡都可以。加好就能看到總共有多少。';

  @override
  String get uiAppAccEmptyViewer => '這本帳本還沒有帳戶';

  @override
  String get uiAppAccNoTotal => '總資產暫時讀不到';

  @override
  String uiAppAccStale(Object reason, Object time) {
    return '$reason先顯示 $time 的資料。';
  }

  @override
  String get uiAppAccOffline => '沒有網路，你的資料都還在。';

  @override
  String get uiAppAccServerDown => '伺服器暫時沒有回應，你的資料都還在。';

  @override
  String get uiAppAccForbidden => '你沒有權限看這本帳。';

  @override
  String get uiAppAccYear => '近一年餘額';

  @override
  String get uiAppAccYearDebt => '近一年欠款';

  @override
  String get uiAppAccRecent => '最近交易';

  @override
  String get uiAppAccSeeAll => '看全部';

  @override
  String get uiAppAccNoTx => '這個帳戶還沒有交易';

  @override
  String get uiAppAccCycles => '每期帳單';

  @override
  String get uiAppAccCycleNow => '這一期';

  @override
  String uiAppAccPaid(Object amount) {
    return '已還 $amount';
  }

  @override
  String uiAppAccCyclesMore(Object count) {
    return '看全部 $count 期';
  }

  @override
  String get uiAppAccCyclesLess => '只看最近幾期';

  @override
  String get uiAppAccCyclesHelp => '結帳後下一期內還的錢，算回那一期帳單。';

  @override
  String get uiAppAccCyclesEmpty => '還沒有帳單';

  @override
  String get uiAppAccSetClosing => '設定結帳日';

  @override
  String get uiAppAccSetClosingHint => '設定結帳日之後，這裡會寫哪天結帳、這一期刷了多少，也看得到每期帳單。';

  @override
  String get uiAppAccCardsHere => '從這裡扣款的信用卡';

  @override
  String get uiAppAccRepay => '記錄還款';

  @override
  String get uiAppAccEdit => '編輯帳戶';

  @override
  String get uiAppAccGone => '這個帳戶已經不在這本帳裡了';

  @override
  String get uiAppAccAdd => '新增帳戶';

  @override
  String get uiAppAccEditTitle => '編輯帳戶';

  @override
  String get uiAppAccName => '帳戶名稱';

  @override
  String get uiAppAccNameHint => '例如 薪轉戶';

  @override
  String get uiAppAccType => '類型';

  @override
  String get uiAppAccCurrency => '幣別';

  @override
  String get uiAppAccCurrencyLocked => '已經有交易，不能換幣別';

  @override
  String get uiAppAccOpening => '期初餘額';

  @override
  String get uiAppAccOpeningHint => '開始記帳那天，帳戶裡有多少錢。';

  @override
  String get uiAppAccOpeningDebt => '期初欠款';

  @override
  String get uiAppAccOpeningDebtHint => '開始記帳那天欠多少。已經繳清就留空，多繳的寫負數。';

  @override
  String get uiAppAccInclude => '計入總資產';

  @override
  String get uiAppAccIncludeHint => '代管的錢或公款可以關掉';

  @override
  String get uiAppAccActive => '使用中';

  @override
  String get uiAppAccActiveHint => '停用後不能記新的消費，舊的紀錄都還在';

  @override
  String get uiAppAccInUse => '使用中';

  @override
  String get uiAppAccStopped => '停用中';

  @override
  String get uiAppAccPayFrom => '扣款帳戶';

  @override
  String get uiAppAccPayFromHint => '卡費從哪個銀行帳戶扣，記錄還款時會用到';

  @override
  String get uiAppAccPayFromNone => '沒有設定';

  @override
  String get uiAppAccClosingDay => '結帳日';

  @override
  String uiAppAccClosingDayN(Object day) {
    return '每月 $day 號';
  }

  @override
  String get uiAppAccClosingDayExample => '例如 5';

  @override
  String get uiAppAccClosingDayHint => '每月幾號，1 到 31。那個月沒有這一天時算月底';

  @override
  String get uiAppAccFeeRate => '海外手續費';

  @override
  String get uiAppAccFeeRateExample => '例如 1.5';

  @override
  String get uiAppAccFeeRateHint => '刷外幣時加收的百分比';

  @override
  String get uiAppAccNeedName => '請寫帳戶名稱';

  @override
  String get uiAppAccBadOpening => '請寫數字';

  @override
  String get uiAppAccBadOpeningWhole => '只能寫整數';

  @override
  String get uiAppAccBadOpeningCents => '最多到小數第二位';

  @override
  String get uiAppAccBadClosing => '請寫 1 到 31 的數字';

  @override
  String get uiAppAccBadFee => '請寫 0 到 100 的數字';

  @override
  String get uiAppAccSaved => '帳戶存好了';

  @override
  String get uiAppAccChanged => '改好了';

  @override
  String get uiAppAccNotSaved => '沒有存到，可以再試一次。';

  @override
  String get uiAppAccUnsure => '沒有收到回應，不確定有沒有存到。';

  @override
  String get uiAppAccCheck => '確認有沒有存到';

  @override
  String get uiAppAccChangedElsewhere => '這個帳戶剛才在別的地方改過，先看現在的內容再改一次。';

  @override
  String get uiAppAccConflictTitle => '這個帳戶剛才被改過';

  @override
  String get uiAppAccConflictHint => '先看現在的內容，再決定要留哪一個。';

  @override
  String get uiAppAccLeave => '改的內容還沒存，要離開嗎？';

  @override
  String get uiAppAccLeaveUnsure => '還不確定有沒有存到，要離開嗎？';

  @override
  String get uiAppAccLeaveYes => '離開';

  @override
  String get uiAppAccLeaveNo => '留在這裡';

  @override
  String uiAppAccInUseTitle(Object name) {
    return '「$name」不能刪除';
  }

  @override
  String uiAppAccInUseCard(Object count) {
    return '還有 $count 筆交易用到這張卡。不再使用時，可以把它停用。';
  }

  @override
  String uiAppAccInUseOther(Object count) {
    return '還有 $count 筆交易用到這個帳戶。要先把那些交易刪掉或改到別的帳戶。';
  }

  @override
  String get uiAppAccSeeTx => '看交易';

  @override
  String uiAppAccDeleteAsk(Object name) {
    return '刪除「$name」？';
  }

  @override
  String uiAppAccDeleteBalance(Object amount) {
    return '餘額 $amount，沒有交易用到它。';
  }

  @override
  String uiAppAccDeleteCards(Object names) {
    return '$names 會變成沒有設定扣款帳戶。';
  }

  @override
  String get uiAppAccDeleteNote => '刪除後不能復原。';

  @override
  String uiAppAccDeleted(Object name) {
    return '已刪除「$name」';
  }

  @override
  String get uiAppAccCurTWD => '台幣 TWD';

  @override
  String get uiAppAccCurUSD => '美元 USD';

  @override
  String get uiAppAccCurJPY => '日圓 JPY';

  @override
  String get uiAppAccCurEUR => '歐元 EUR';

  @override
  String get uiAppAccCurCNY => '人民幣 CNY';

  @override
  String get uiAppAccCurHKD => '港幣 HKD';

  @override
  String get uiAppAccCurGBP => '英鎊 GBP';

  @override
  String get uiAppAccCurAUD => '澳幣 AUD';

  @override
  String get uiAppAccThisTime => '這次還';

  @override
  String uiAppAccThisTimeIn(Object currency) {
    return '這次還（$currency，整數）';
  }

  @override
  String uiAppAccTooSmall(Object amount) {
    return '至少要 $amount，每張卡才分得到';
  }

  @override
  String get uiAppAccPayFromHere => '從這裡扣';

  @override
  String get uiAppAccPayFromAsk => '從哪個帳戶扣';

  @override
  String get uiAppAccPayerNow => '現在有';

  @override
  String get uiAppAccPayerLeft => '扣完剩';

  @override
  String get uiAppAccPayerShort => '餘額不夠';

  @override
  String uiAppAccToday(Object date) {
    return '今天 $date';
  }

  @override
  String get uiAppAccRepayDate => '還款日期';

  @override
  String get uiAppAccOnlyRecord => '這裡只記帳，不會真的付款';

  @override
  String uiAppAccSplitNote(Object bank) {
    return '都從$bank扣款，依欠款比例分配';
  }

  @override
  String get uiAppAccWillOwe => '還完還欠';

  @override
  String get uiAppAccWillPrepay => '還完多繳';

  @override
  String get uiAppAccWillClear => '還清了';

  @override
  String uiAppAccPays(Object amount) {
    return '還 $amount';
  }

  @override
  String uiAppAccPaysBoth(Object amount, Object from) {
    return '還 $amount，扣 $from';
  }

  @override
  String get uiAppAccLinkThis => '設定扣款帳戶';

  @override
  String get uiAppAccAllPaid => '目前沒有要還的卡';

  @override
  String get uiAppAccAllPaidHint => '有欠款的信用卡才會出現在這裡。';

  @override
  String get uiAppAccRepayUnsure => '沒有收到回應，不確定有沒有記到。先確認，才不會記成兩筆。';

  @override
  String get uiAppAccRepayCheck => '確認有沒有記到';

  @override
  String get uiAppAccRepayNotSaved => '沒有記到，金額還留著，可以再試一次。';

  @override
  String get uiAppAccRepayDone => '還款記好了';

  @override
  String uiAppAccRepayDoneFrom(Object date, Object name) {
    return '$date 從「$name」扣';
  }

  @override
  String get uiAppAccDone => '完成';

  @override
  String get uiAppAccRatesIntro => '1 塊外幣換多少台幣。總資產和「約當台幣」都用這裡的數字。';

  @override
  String get uiAppAccRatesEmpty => '還沒有外幣匯率';

  @override
  String get uiAppAccRateAdd => '新增匯率';

  @override
  String uiAppAccRateOne(Object currency) {
    return '1 $currency 等於多少台幣';
  }

  @override
  String get uiAppAccForeign => '外幣';

  @override
  String get uiAppAccRateCodeHint => '三個英文字母，例如 USD';

  @override
  String get uiAppAccRateBadCode => '請寫三個英文字母，例如 USD';

  @override
  String get uiAppAccRateTaken => '這個幣別已經有了';

  @override
  String get uiAppAccRateTwd => '台幣固定是 1，不用設定';

  @override
  String get uiAppAccRateBad => '請寫大於 0 的數字，例如 31.5';

  @override
  String uiAppAccRateSaved(Object currency) {
    return '$currency 匯率存好了';
  }

  @override
  String uiAppAccRateDeleteAsk(Object currency) {
    return '刪除 $currency 匯率？';
  }

  @override
  String get uiAppAccRateDeleteUsed => '這個幣別的帳戶會改用內建的匯率換算；沒有內建匯率的，就不算進總資產。';

  @override
  String get uiAppAccRateDeleteNote => '之後要用再新增就好。';

  @override
  String uiAppAccRateDeleted(Object currency) {
    return '已刪除 $currency 匯率';
  }

  @override
  String get uiAppAccRatesAuto => '自動更新';

  @override
  String get uiAppAccRatesSync => '現在更新';

  @override
  String get uiAppAccRatesSynced => '匯率更新好了';

  @override
  String uiAppAccSynced(Object time) {
    return '更新於 $time';
  }

  @override
  String get uiAppAccNeverSynced => '還沒有自動更新過';

  @override
  String get uiAppAccRateBuiltIn => '用內建的匯率';

  @override
  String get uiAppAccWhich => '還哪一張';

  @override
  String uiAppAccTogether(Object count) {
    return '$count 張一起還';
  }

  @override
  String get uiAppAccOtherCard => '換一張';

  @override
  String uiAppAccPayerHas(Object amount) {
    return '餘額 $amount';
  }

  @override
  String uiAppAccPayBill(Object amount) {
    return '上一期還差 $amount';
  }

  @override
  String uiAppAccThisTimeCur(Object currency) {
    return '這次還（$currency）';
  }

  @override
  String get uiAppAccRepaySave => '存好還款';

  @override
  String get uiAppAccRepayNote => '信用卡還款';

  @override
  String get uiAppAccDebtChanged => '欠款剛才變了，所以先沒有存。請看一下新的數字，再按一次。';

  @override
  String get uiAppAccDebtCleared => '這張卡剛才已經還清了，所以沒有再存一筆。';

  @override
  String uiAppAccExtraAsk(Object amount) {
    return '會多繳 $amount，確定嗎？';
  }

  @override
  String get uiAppAccExtraNote => '超過目前欠款。多的會留在卡片裡，抵之後的消費。';

  @override
  String get uiAppAccNoPayer => '找不到可以還這張卡的帳戶';

  @override
  String uiAppAccNoPayerLink(Object currency) {
    return '設定這張卡從哪個銀行帳戶扣款，或新增 $currency 帳戶。';
  }

  @override
  String uiAppAccNoPayerAdd(Object currency) {
    return '還款要從帳戶扣。請先新增 $currency 帳戶或銀行帳戶。';
  }

  @override
  String get uiAppAccOwedTotal => '共欠';

  @override
  String get uiAppAccSubtotal => '小計';

  @override
  String uiAppAccTrendMore(Object amount) {
    return '比上個月底多 $amount';
  }

  @override
  String uiAppAccTrendLess(Object amount) {
    return '比上個月底少 $amount';
  }

  @override
  String uiAppAccTrendMoreDebt(Object amount) {
    return '比上個月底多欠 $amount';
  }

  @override
  String uiAppAccTrendLessDebt(Object amount) {
    return '比上個月底少欠 $amount';
  }

  @override
  String get uiAppAccTrendSame => '和上個月底一樣';

  @override
  String get uiAppAccInvestHint => '股票市值';

  @override
  String get uiAppAccDebtHint => '信用卡欠款';

  @override
  String uiAppAccInside(Object list) {
    return '含$list';
  }

  @override
  String uiAppAccInSecurities(Object amount) {
    return '證券帳戶 $amount';
  }

  @override
  String uiAppAccInOther(Object amount) {
    return '其他帳戶 $amount';
  }

  @override
  String uiAppAccInPrepaid(Object amount) {
    return '信用卡多繳 $amount';
  }

  @override
  String uiAppAccExcludedNames(Object names) {
    return '不計入總資產：$names';
  }

  @override
  String uiAppAccExcludedMany(Object names, Object count) {
    return '不計入總資產：$names 等 $count 個';
  }

  @override
  String get uiAppAccNoRateShort => '沒有匯率，沒算進去';

  @override
  String uiAppAccRateIs(Object currency, Object rate) {
    return '（1 $currency = $rate）';
  }

  @override
  String get uiAppAccClosingUnset => '設定結帳日，就能看這一期刷了多少';

  @override
  String uiAppAccCloseInShort(Object days) {
    return '結帳日，還有 $days 天';
  }

  @override
  String get uiAppAccCloseTodayShort => '結帳日，就是今天';

  @override
  String get uiAppAccSpent => '這一期刷了';

  @override
  String get uiAppAccLastBill => '上一期帳單';

  @override
  String get uiAppAccNoDue => '依你的記帳計算。繳款截止日和最低應繳請看銀行帳單。';

  @override
  String get uiAppAccNotYet => '還沒結帳';

  @override
  String uiAppAccCount(Object count) {
    return '$count 個';
  }

  @override
  String get uiAppAccRepayShort => '還款';

  @override
  String get uiAppAccTrendEmpty => '這一年都是 0，還沒有走勢';

  @override
  String get uiAppAccTrendShort => '下個月就能看到走勢';

  @override
  String get uiAppAccSettings => '帳戶資料';

  @override
  String get uiAppAccReconcile => '對帳';

  @override
  String get uiAppAccReconcileHint => '用銀行明細核對，找出漏記的';

  @override
  String get uiAppAccReconcileViewer => '看這個帳戶的對帳結果';

  @override
  String get uiAppAccDelete => '刪除帳戶';

  @override
  String get uiAppAccDisable => '停用卡片';

  @override
  String get uiAppAccEnable => '啟用卡片';

  @override
  String uiAppAccDisabled(Object name) {
    return '已停用「$name」，記帳時不會再出現';
  }

  @override
  String uiAppAccEnabled(Object name) {
    return '已啟用「$name」';
  }

  @override
  String uiAccountsSortLabel(Object name) {
    return '排序：$name';
  }

  @override
  String get uiAccountsSortTitle => '每一組怎麼排';

  @override
  String get uiAccountsSortManual => '自己排';

  @override
  String get uiAccountsSortAdded => '依種類';

  @override
  String get uiAccountsSortBalance => '餘額多到少';

  @override
  String get uiAccountsSortName => '名稱';

  @override
  String get uiAccountsSortArrange => '調整順序';

  @override
  String get uiAccountsSortDevice => '同一組裡可以上下移動。順序存在這台裝置。';

  @override
  String uiAccountsSortTop(Object name) {
    return '把「$name」移到最上面';
  }

  @override
  String uiAccountsSortUp(Object name) {
    return '把「$name」往上移';
  }

  @override
  String uiAccountsSortDown(Object name) {
    return '把「$name」往下移';
  }

  @override
  String uiAccountsRepayAll(Object amount) {
    return '全部 $amount';
  }

  @override
  String get uiAccountsRatesAutoHint => '打開帳戶頁時，超過半小時就更新一次。自己填的也會換成最新的。';

  @override
  String get featuresTransactionsAllAccounts => '所有帳戶';

  @override
  String get featuresTransactionsAllCategories => '所有分類';

  @override
  String get featuresTransactionsTransfer => '轉帳';

  @override
  String featuresTransactionsBatchLimit(Object count) {
    return '每批最多 $count 筆。可先處理這一批，或取消勾選後重選。';
  }

  @override
  String get featuresTransactionsFxFee => '國外刷卡手續費';

  @override
  String get featuresTransactionsAiCreated => 'AI 建立';

  @override
  String get featuresTransactionsNoteAiModified => '備註經 AI 修改';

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
  String get featuresTransactionsRestoreNoteTitle => '還原備註';

  @override
  String get featuresTransactionsRestoreNoteConfirmMessage =>
      '還原後備註將復原為 AI 修改前的內容，且無法復原。確定要還原嗎？';

  @override
  String get featuresTransactionsRestoreNoteCurrentLabel => '目前備註';

  @override
  String get featuresTransactionsRestoreNotePreviewLabel => '還原後備註';

  @override
  String featuresTransactionsPhotoCount(Object count) {
    return '照片 $count';
  }

  @override
  String featuresTransactionsFxRateLabel(Object currency) {
    return '匯率（1 $currency = ? TWD）';
  }

  @override
  String get featuresTransactionsFxRatePlaceholder => '留空則使用系統匯率';

  @override
  String get featuresTransactionsPhotos => '照片';

  @override
  String get featuresTransactionsTakePhoto => '拍照';

  @override
  String get featuresTransactionsRemove => '移除';

  @override
  String get featuresTransactionsMessagesPhotoUploadFailed => '照片上傳失敗';

  @override
  String get featuresTransactionsTypeLabelsIncome => '收入';

  @override
  String get featuresTransactionsTypeLabelsExpense => '支出';

  @override
  String get uiAppTxTitle => '交易';

  @override
  String get uiAppTxDetail => '交易明細';

  @override
  String get uiAppTxReadOnly => '唯讀';

  @override
  String get uiAppTxSearch => '搜尋';

  @override
  String get uiAppTxSearchClose => '關閉搜尋';

  @override
  String get uiAppTxSearchHint => '店名、分類、帳戶或金額';

  @override
  String get uiAppTxDrafts => '草稿';

  @override
  String uiAppTxDraftsN(Object count) {
    return '草稿，$count 筆';
  }

  @override
  String uiAppTxMonth(Object month) {
    return '$month 月';
  }

  @override
  String uiAppTxYearMonth(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String uiAppTxYear(Object year) {
    return '$year 年';
  }

  @override
  String uiAppTxSince(Object date) {
    return '$date 起';
  }

  @override
  String uiAppTxUntil(Object date) {
    return '到 $date';
  }

  @override
  String get uiAppTxAllTime => '全部期間';

  @override
  String get uiAppTxLast3Months => '近 3 個月';

  @override
  String get uiAppTxThisYear => '今年';

  @override
  String get uiAppTxPickMonth => '選擇月份';

  @override
  String get uiAppTxPreviousYear => '前一年';

  @override
  String get uiAppTxNextYear => '後一年';

  @override
  String get uiAppTxCustomDateHint => '要指定起訖日期，請到「更多」';

  @override
  String get uiAppTxCustomDate => '自訂日期';

  @override
  String get uiAppTxDateOrder => '結束日期要在開始日期之後';

  @override
  String get uiAppTxInactiveAccount => '已停用';

  @override
  String get uiAppTxUnknownAccount => '找不到這個帳戶';

  @override
  String get uiAppTxTags => '標籤';

  @override
  String get uiAppTxNoTags => '還沒有標籤';

  @override
  String get uiAppTxNoTagsHint => '到標籤頁新增，回來就能在這裡選。';

  @override
  String get uiAppTxTagsOff => '標籤都停用了';

  @override
  String get uiAppTxTagsOffHint => '到標籤頁打開或新增，回來就能在這裡選。';

  @override
  String get uiAppTxTagsFailed => '標籤沒有讀到，再試一次';

  @override
  String uiAppTxTagPartly(Object name) {
    return '$name（部分）';
  }

  @override
  String get uiAppTxTagsChanged => '標籤已更新';

  @override
  String get uiAppTxStats => '統計';

  @override
  String get uiAppTxCounted => '計入統計';

  @override
  String get uiAppTxStatsOnly => '只看計入統計的';

  @override
  String get uiAppTxStatsOnlyHint => '不含轉帳和你設為不計入的交易';

  @override
  String get uiAppTxClearFilters => '清除條件';

  @override
  String get uiAppTxNet => '結餘';

  @override
  String uiAppTxCount(Object count) {
    return '共 $count 筆';
  }

  @override
  String get uiAppTxLoadingMore => '讀取更多…';

  @override
  String get uiAppTxMoreFailed => '後面的交易沒有讀到';

  @override
  String get uiAppTxRefreshFailed => '更新失敗，先顯示剛才的資料';

  @override
  String get uiAppTxEmpty => '還沒有交易';

  @override
  String uiAppTxEmptyMonth(Object month) {
    return '$month還沒有交易';
  }

  @override
  String get uiAppTxNoMatch => '找不到符合的交易';

  @override
  String get uiAppTxNoMatchHint => '換個條件，或清除條件看全部。';

  @override
  String uiAppTxNoMatchKeyword(Object keyword) {
    return '沒有和「$keyword」符合的店名、分類、帳戶、標籤或金額。';
  }

  @override
  String uiAppTxNoMatchIn(Object date, Object keyword) {
    return '$date沒有和「$keyword」符合的交易。';
  }

  @override
  String get uiAppTxSearchAll => '找全部期間';

  @override
  String uiAppTxMoreN(Object count) {
    return '更多（$count）';
  }

  @override
  String get uiAppTxExporting => '正在匯出';

  @override
  String uiAppTxExportRead(Object done, Object total) {
    return '已讀取 $done 筆，共 $total 筆';
  }

  @override
  String get uiAppTxExportMoved => '條件或帳本換了，這次沒有匯出';

  @override
  String get uiAppTxAiMade => '建立了這筆';

  @override
  String get uiAppTxAiNote => '改過備註';

  @override
  String get uiAppTxPickOne => '選一筆交易，明細會顯示在這裡';

  @override
  String get uiAppTxAbout => '約';

  @override
  String get uiAppTxCategoryShare => '本分類計入';

  @override
  String get uiAppTxExcludedShort => '不計入';

  @override
  String get uiAppTxChangeCategory => '改分類';

  @override
  String get uiAppTxChangeDate => '改日期';

  @override
  String get uiAppTxPickCategory => '選擇分類';

  @override
  String uiAppTxWholeGroup(Object name) {
    return '全部$name';
  }

  @override
  String get uiAppTxNoCategories => '還沒有可以選的分類';

  @override
  String uiAppTxSelected(Object count) {
    return '已選 $count 筆';
  }

  @override
  String get uiAppTxTotal => '合計';

  @override
  String get uiAppTxSelectEnd => '結束多選';

  @override
  String uiAppTxWillChange(Object count) {
    return '會改 $count 筆。';
  }

  @override
  String uiAppTxSkipIncome(Object count) {
    return '略過 $count 筆收入，分類不同，要分開改。';
  }

  @override
  String uiAppTxSkipExpense(Object count) {
    return '略過 $count 筆支出，分類不同，要分開改。';
  }

  @override
  String uiAppTxSkipLinked(Object count) {
    return '略過 $count 筆轉帳或手續費，它們不能改這一項。';
  }

  @override
  String uiAppTxSkipFee(Object count) {
    return '略過 $count 筆手續費，它的日期跟著原本那筆。';
  }

  @override
  String get uiAppTxNoCategoryHere => '轉帳和手續費沒有分類可以改';

  @override
  String get uiAppTxNoDateHere => '手續費的日期跟著原本那筆，請改原本那筆';

  @override
  String get uiAppTxNoTagsHere => '轉帳和手續費不能加標籤';

  @override
  String uiAppTxCategoryChanged(Object name) {
    return '分類改成「$name」了';
  }

  @override
  String uiAppTxCategoryChangedMany(Object count, Object name) {
    return '$count 筆的分類改成「$name」了';
  }

  @override
  String uiAppTxDateChanged(Object date) {
    return '日期改成 $date 了';
  }

  @override
  String uiAppTxMoveTitle(Object count, Object date) {
    return '把 $count 筆改到 $date？';
  }

  @override
  String get uiAppTxMoveTransfer => '轉帳的兩邊會一起改。';

  @override
  String get uiAppTxOutdated => '這筆剛在別的地方改過，這次沒有存。已經換成最新的內容，請再改一次。';

  @override
  String get uiAppTxOffline => '連不上伺服器，這次沒有存。確認網路後再試一次。';

  @override
  String uiAppTxDeleteOne(Object name) {
    return '刪除「$name」？';
  }

  @override
  String uiAppTxDeleteMany(Object count) {
    return '刪除 $count 筆交易？';
  }

  @override
  String uiAppTxDeletedMany(Object count) {
    return '已刪除 $count 筆';
  }

  @override
  String get uiAppTxDeleteTransfer => '轉出和轉入兩邊會一起刪除，兩個帳戶的餘額都會變回來。';

  @override
  String uiAppTxDeleteTogether(Object items) {
    return '會一起刪除：$items。';
  }

  @override
  String get uiAppTxDeleteInvoice => '綁定的發票會留著，變回還沒綁定。';

  @override
  String uiAppTxDeleteFee(Object name, Object amount) {
    return '這是「$name」的手續費，原本那筆 $amount 也會一起刪除。';
  }

  @override
  String get uiAppTxDeleteFeeUnknown => '這是手續費，原本那筆消費也會一起刪除。';

  @override
  String get uiAppTxDeleteFinal => '刪除後無法復原。';

  @override
  String uiAppTxFees(Object count) {
    return '$count 筆手續費';
  }

  @override
  String uiAppTxOriginals(Object count) {
    return '$count 筆手續費原本的消費';
  }

  @override
  String uiAppTxPhotos(Object count) {
    return '$count 張照片';
  }

  @override
  String uiAppTxCountExpense(Object count, Object amount) {
    return '支出 $count 筆 $amount';
  }

  @override
  String uiAppTxCountIncome(Object count, Object amount) {
    return '收入 $count 筆 $amount';
  }

  @override
  String uiAppTxCountTransfer(Object count) {
    return '轉帳 $count 筆';
  }

  @override
  String get uiAppTxGone => '這筆已經不在帳上，可能剛被刪除。';

  @override
  String get uiAppTxStale => '沒有讀到最新的內容，先顯示清單上的資料。';

  @override
  String get uiAppTxFrom => '轉出';

  @override
  String get uiAppTxTo => '轉入';

  @override
  String get uiAppTxOriginal => '原本那筆';

  @override
  String get uiAppTxSeeOriginal => '看原本那筆';

  @override
  String get uiAppTxAddTag => '加標籤';

  @override
  String get uiAppTxAddNote => '加一句備註';

  @override
  String get uiAppTxEmptyNote => '（沒有備註）';

  @override
  String get uiAppTxTransferHint => '轉帳的金額和帳戶不能直接改。要改的話，請刪除後再記一筆。';

  @override
  String get uiAppTxRate => '匯率';

  @override
  String get uiAppTxInTwd => '約當台幣';

  @override
  String get uiAppTxFee => '手續費';

  @override
  String get uiAppTxWithFee => '含手續費';

  @override
  String uiAppTxItemCount(Object count) {
    return '$count 項';
  }

  @override
  String get uiAppTxOriginalPrice => '原價';

  @override
  String get uiAppTxAddPhoto => '加照片';

  @override
  String uiAppTxPhotoN(Object n) {
    return '第 $n 張照片';
  }

  @override
  String get uiAppTxPhotoAdded => '照片已上傳';

  @override
  String get uiAppTxPhotoFailed => '照片沒有傳上去，交易不受影響。確認網路後再試一次。';

  @override
  String get uiAppTxPhotoAccess => '打不開相機或相簿，請到手機設定允許 AssetPilot 使用。';

  @override
  String get uiAppTxPhotoDelete => '刪除這張照片';

  @override
  String get uiAppTxPhotoDeleteHint => '只會刪除照片，交易不受影響。刪除後無法復原。';

  @override
  String get uiAppTxSource => '來源';

  @override
  String uiAppTxScheduled(Object date) {
    return '應付日 $date';
  }

  @override
  String get uiAppTxAi => 'AI';

  @override
  String get uiAppTxDeleteThis => '刪除這筆';

  @override
  String uiAppTxAiDeleteTitle(Object name) {
    return '刪除 AI 記的「$name」？';
  }

  @override
  String get uiAppTxAiDeleteHint => '這筆是 AI 工具記的。';

  @override
  String get uiAppTxAlreadyGone => '這筆已經在別的地方刪掉了';

  @override
  String get uiAppTxSomeGone => '有交易剛在別的地方刪掉了，這次沒有存。已經換成最新的內容。';

  @override
  String get uiAppTxNotDeleted => '連線中斷，這筆沒有刪掉。請再試一次。';

  @override
  String get uiAppTxUnsure => '沒有收到回應，不確定有沒有存好。連上網路後會換成帳上的內容。';

  @override
  String get uiAppTxFeeUnread => '手續費還沒有讀到，先不能編輯。確認網路後再試一次。';

  @override
  String get uiAppTxNoteRestored => '備註已還原';

  @override
  String get uiAppTxRepayment => '信用卡還款';

  @override
  String get uiAppTxCreatedAt => '記下的時間';

  @override
  String get uiAppTxEdit => '編輯這筆';

  @override
  String get uiAppTxAgain => '再記一筆';

  @override
  String uiAppTxDraftWaiting(Object count) {
    return '$count 筆還沒入帳';
  }

  @override
  String get uiAppTxDraftWaitingHint => '確認後才會計入帳目';

  @override
  String uiAppTxDraftAlsoPhotos(Object count) {
    return '另有 $count 筆已入帳，只差照片';
  }

  @override
  String uiAppTxDraftPhotos(Object count) {
    return '$count 筆只差照片';
  }

  @override
  String get uiAppTxDraftPhotosHint => '交易已經在帳上，不受影響';

  @override
  String get uiAppTxDraftOfflineHint => '沒有網路時記下的';

  @override
  String get uiAppTxDraftNoticeHint => '從手機通知帶進來的';

  @override
  String get uiAppTxDraftOnline => '已連線，可以送出';

  @override
  String get uiAppTxDraftOffline => '目前沒有網路。草稿存在這支手機，連線後再送出。';

  @override
  String get uiAppTxDraftEmptyHint => '沒有網路時記的帳，會先放在這裡。';

  @override
  String uiAppTxDraftNotPosted(Object count) {
    return '等你送出（$count）';
  }

  @override
  String get uiAppTxDraftNotPostedHint => '還沒記到帳本。不會自己送出，要你按送出才會記。';

  @override
  String uiAppDraftRefused(Object count) {
    return '沒有送成功（$count）';
  }

  @override
  String get uiAppDraftRefusedHint => '沒有記到帳本。改好再送，或再試一次。';

  @override
  String get uiAppDraftFix => '改好再送';

  @override
  String get uiAppDraftChange => '修改';

  @override
  String uiAppDraftLast(Object reason) {
    return '上次沒送到：$reason';
  }

  @override
  String get uiAppDraftNoServer => '連不上伺服器，不確定有沒有送到。再送一次不會變成兩筆。';

  @override
  String get uiAppDraftBusy => '伺服器暫時沒有回應，過一會兒再試一次。';

  @override
  String get uiAppDraftPhotosFailed => '照片沒有傳上去。';

  @override
  String uiAppDraftPhotos(Object count) {
    return '$count 張照片';
  }

  @override
  String uiAppDraftPhotosToo(Object count) {
    return '附的 $count 張照片也會一起刪掉。';
  }

  @override
  String get uiAppDraftSavedAt => '記下的時間';

  @override
  String uiAppDraftSendNote(Object count) {
    return '將送出 $count 筆，送出後才會記到帳本。';
  }

  @override
  String uiAppDraftSendSkip(Object count) {
    return '沒有送成功的 $count 筆不會一起送。';
  }

  @override
  String uiAppDraftLeft(Object count) {
    return '還有 $count 筆沒有送出';
  }

  @override
  String get uiAppDraftViewer => '你在這本帳本只能看，所以這些帳送不出去。要送出，請管理帳本的人改成可以編輯。';

  @override
  String get uiAppDraftNeedsChoice => '從別本帳本改記過來的。選好帳戶與分類才能送出。';

  @override
  String get uiAppDraftHereNone => '這一本沒有還沒送出的草稿。';

  @override
  String uiAppDraftHere(Object name) {
    return '$name（目前使用）';
  }

  @override
  String uiAppDraftPlace(Object name, Object count) {
    return '$name（$count）';
  }

  @override
  String uiAppDraftPlaceCount(Object name, Object count) {
    return '$name $count 筆';
  }

  @override
  String uiAppDraftPlaceGone(Object name) {
    return '$name（已經不在）';
  }

  @override
  String get uiAppDraftSomeLedger => '別的共用帳本';

  @override
  String get uiAppDraftElsewhereHint => '要先切到這本帳本才能送出。';

  @override
  String get uiAppDraftElsewhereViewer => '你在這本帳本只能看，所以這些帳送不出去。';

  @override
  String get uiAppDraftGoneHint => '這本帳本已經刪除，或你不再是成員，所以這些帳送不出去。可以改記到個人帳本，或刪除。';

  @override
  String get uiAppDraftUnsureHint => '還不知道這本帳本在不在，連上網路就會更新。';

  @override
  String get uiAppDraftSwitch => '切到這本帳本';

  @override
  String get uiAppDraftMove => '改記到個人帳本';

  @override
  String get uiAppDraftMoveAll => '全部改記到個人帳本';

  @override
  String uiAppDraftMoveTitle(Object count) {
    return '把 $count 筆改記到個人帳本？';
  }

  @override
  String get uiAppDraftMoveBody => '金額、日期、備註和照片會留著。帳戶與分類是原本那本的，要重新選好才能送出。';

  @override
  String uiAppDraftMoved(Object count) {
    return '$count 筆已改到個人帳本，選好帳戶與分類就能送出';
  }

  @override
  String get uiAppDraftDeleteAll => '全部刪除';

  @override
  String uiAppDraftDeleteTitle(Object name, Object count) {
    return '刪除「$name」的 $count 筆草稿？';
  }

  @override
  String uiAppDraftDeletePosted(Object count) {
    return '其中 $count 筆已經記在那本帳本，只會捨棄還沒傳的照片。';
  }

  @override
  String uiAppDraftDeletedN(Object count) {
    return '已刪除 $count 筆，沒有記到帳本';
  }

  @override
  String get uiAppDraftEditTitle => '修改草稿';

  @override
  String uiAppDraftSendPhotosToo(Object count) {
    return '$count 張照片會一起送出';
  }

  @override
  String get uiAppDraftKeep => '先存著';

  @override
  String get uiAppDraftKept => '改好了，還沒記到帳本。連上網路後再按送出。';

  @override
  String get uiAppDraftUnsure => '這筆上次可能已經送到，要連上網路才能確認。修改還沒存，連線後再按一次送出，不會變成兩筆。';

  @override
  String get uiAppNoticeLoading => '正在確認辨識服務有沒有開放…';

  @override
  String get uiAppNoticeLoadFailed => '讀不到辨識服務的設定，現在不能開啟。已經開啟的還是可以關閉。';

  @override
  String get uiAppNoticeNetwork => '連不上伺服器，沒有開啟成功。檢查網路後再試一次。';

  @override
  String get uiAppNoticeShare => '會分享哪些內容';

  @override
  String get uiAppNoticeSources => '可以接收的 App';

  @override
  String get uiAppNoticeEmptyTitle => '沒有要確認的通知';

  @override
  String get uiAppNoticeIntro => '不會自己記到帳本。看過內容，按確認入帳才會記。';

  @override
  String get uiAppNoticeOpen => '看過再入帳';

  @override
  String get uiAppNoticeFill => '補上資料';

  @override
  String get uiAppNoticeQueuedHint => '辨識好以後，就能在這裡確認。往下拉可以再試一次。';

  @override
  String uiAppTxDraftPosted(Object count) {
    return '只差照片（$count）';
  }

  @override
  String get uiAppTxDraftPostedHint => '交易已經在帳上，不會重複記。這裡只是把照片補傳上去。';

  @override
  String get uiAppTxDraftSend => '送出';

  @override
  String get uiAppTxDraftSendPhotos => '補傳照片';

  @override
  String get uiAppTxDraftDiscard => '捨棄';

  @override
  String get uiAppTxDraftDropPhotos => '不補傳這些照片？';

  @override
  String get uiAppPlanNotSent => '沒有網路，還沒有送出。連上後再試一次';

  @override
  String get uiAppPlanUnsure => '沒有收到回應，還不確定有沒有存好。再按一次會先確認，不會存兩次';

  @override
  String get uiAppPlanOffline => '沒有網路';

  @override
  String get uiAppPlanOfflineBody => '連上網路後就看得到，你的資料都還在';

  @override
  String get uiAppPlanDenied => '沒有權限看這一頁';

  @override
  String get uiAppPlanDeniedBody => '請帳本的擁有者幫你開權限';

  @override
  String get uiAppPlanServer => '伺服器暫時沒有回應';

  @override
  String get uiAppPlanServerBody => '你的資料都還在，過一下再試一次';

  @override
  String get uiAppPlanLeave => '要離開嗎？';

  @override
  String get uiAppPlanLeaveBody => '剛才改的內容還沒有存';

  @override
  String get uiAppPlanLeaveDo => '不存，離開';

  @override
  String uiAppPlanMax(Object amount) {
    return '最多 $amount';
  }

  @override
  String uiAppPlanMonth(Object month) {
    return '$month 月';
  }

  @override
  String uiAppPlanMonthYear(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String uiAppPlanDay(Object month, Object day) {
    return '$month 月 $day 日';
  }

  @override
  String uiAppPlanDayYear(Object year, Object month, Object day) {
    return '$year 年 $month 月 $day 日';
  }

  @override
  String uiAppPlanDaysAgo(Object days) {
    return '$days 天前';
  }

  @override
  String get uiAppPlanGone => '這一筆已經在別的裝置刪掉了';

  @override
  String get uiAppPlanConflictForm => '別的裝置剛改過這一筆，選好要用哪一邊的再存';

  @override
  String get uiAppPlanConflictTitle => '兩邊的內容不一樣';

  @override
  String get uiAppPlanTheirs => '那邊剛存的';

  @override
  String get uiAppPlanMine => '這裡填的';

  @override
  String get uiAppPlanUseTheirs => '改用那邊的';

  @override
  String get uiAppPlanSaveMine => '用這裡填的存';

  @override
  String uiAppPlanAdded(Object name) {
    return '已新增「$name」';
  }

  @override
  String uiAppPlanUpdated(Object name) {
    return '已改好「$name」';
  }

  @override
  String uiAppPlanDeleted(Object name) {
    return '已刪除「$name」';
  }

  @override
  String get uiAppPlanMissing => '已經刪除';

  @override
  String get uiAppPlanName => '名稱';

  @override
  String get uiAppPlanNeedName => '先寫名稱';

  @override
  String get uiAppPlanSetTotal => '設定總預算';

  @override
  String get uiAppPlanOverHint => '看下面哪些分類超出，再決定要不要調整';

  @override
  String uiAppPlanSpent(Object amount) {
    return '已花 $amount';
  }

  @override
  String uiAppPlanKept(Object amount) {
    return '固定支出先留 $amount';
  }

  @override
  String uiAppPlanBudgetOf(Object amount) {
    return '預算 $amount';
  }

  @override
  String uiAppPlanTotalOf(Object amount) {
    return '總預算 $amount';
  }

  @override
  String get uiAppPlanSum => '各分類合計';

  @override
  String get uiAppPlanUnknownCategory => '已刪除的分類';

  @override
  String uiAppPlanOverBy(Object amount) {
    return '超出 $amount';
  }

  @override
  String uiAppPlanLeft(Object amount) {
    return '還剩 $amount';
  }

  @override
  String uiAppPlanLeftPast(Object amount) {
    return '剩下 $amount';
  }

  @override
  String uiAppPlanAhead(Object amount) {
    return '照這個速度會超出 $amount';
  }

  @override
  String uiAppPlanShort(Object amount) {
    return '扣完固定支出會超出 $amount';
  }

  @override
  String get uiAppPlanUsedUp => '剛好用完';

  @override
  String get uiAppPlanEnough => '照這個速度夠用';

  @override
  String uiAppPlanUsed(Object percent) {
    return '用了 $percent%';
  }

  @override
  String get uiAppPlanFixedGroup => '固定支出';

  @override
  String get uiAppPlanAddCategory => '新增分類預算';

  @override
  String get uiAppPlanPickCategory => '選一個分類';

  @override
  String uiAppPlanFixedDue(Object paid, Object due) {
    return '已付 $paid 筆，還有 $due 筆';
  }

  @override
  String uiAppPlanFixedNone(Object due) {
    return '還有 $due 筆沒扣';
  }

  @override
  String uiAppPlanFixedPaid(Object paid) {
    return '$paid 筆都付完了';
  }

  @override
  String uiAppPlanSpentOf(Object used, Object amount) {
    return '$used／$amount';
  }

  @override
  String uiAppPlanInside(Object name) {
    return '已算在$name裡';
  }

  @override
  String get uiAppPlanAdjust => '調整預算';

  @override
  String get uiAppPlanOthers => '沒有設預算的分類';

  @override
  String uiAppPlanOthersMore(Object count) {
    return '還有 $count 個分類';
  }

  @override
  String get uiAppPlanOthersPartial => '不含已設預算的子分類';

  @override
  String uiAppPlanSetFor(Object name) {
    return '設定$name的預算';
  }

  @override
  String get uiAppPlanCategories => '各分類的預算';

  @override
  String uiAppPlanAdjustAll(Object month) {
    return '重新設定 $month 月的預算';
  }

  @override
  String get uiAppPlanNoLines => '這個月只設了總預算';

  @override
  String get uiAppPlanOnlyTotal => '只設總預算就可以用。想知道錢花在哪裡，再分到各分類';

  @override
  String get uiAppPlanAddLines => '分到各分類';

  @override
  String get uiAppPlanAdjustTotal => '調整總預算';

  @override
  String uiAppPlanEmpty(Object month) {
    return '$month 月還沒有預算';
  }

  @override
  String get uiAppPlanEmptyBody => '照上個月花的帶入，再改幾個數字就好';

  @override
  String get uiAppPlanSetUp => '設定預算';

  @override
  String uiAppPlanCopy(Object month, Object count) {
    return '沿用 $month 月的預算（$count 個）';
  }

  @override
  String uiAppPlanCopyMissing(Object month, Object count) {
    return '補上 $month 月有、這裡還沒設的 $count 個';
  }

  @override
  String get uiAppPlanHintEnough => '剛好夠用';

  @override
  String get uiAppPlanHintUsual => '平常';

  @override
  String get uiAppPlanHintLast => '上個月花的';

  @override
  String get uiAppPlanHintLastBudget => '上個月的預算';

  @override
  String uiAppPlanBudgetTitle(Object month, Object name) {
    return '$month 月$name';
  }

  @override
  String uiAppPlanBudgetSaved(Object name, Object amount) {
    return '$name的預算存好了，$amount';
  }

  @override
  String uiAppPlanTotalSaved(Object amount) {
    return '總預算存好了，$amount';
  }

  @override
  String uiAppPlanPast(Object count, Object amounts) {
    return '近 $count 個月：$amounts';
  }

  @override
  String uiAppPlanDeleteBudget(Object month, Object name, Object amount) {
    return '刪除 $month 月$name的預算 $amount？';
  }

  @override
  String get uiAppPlanDeleteBudgetBody => '只刪掉預算，記過的支出都會留著';

  @override
  String uiAppPlanBudgetDeleted(Object name) {
    return '已刪除$name的預算';
  }

  @override
  String uiAppPlanCopied(Object count) {
    return '複製好了，$count 個';
  }

  @override
  String get uiAppPlanRestored => '已經復原';

  @override
  String get uiAppPlanChanged => '預算剛在別的裝置改過，看過最新的再試一次';

  @override
  String uiAppPlanPartial(Object done, Object left) {
    return '存好 $done 個，還有 $left 個沒存。';
  }

  @override
  String uiAppPlanAllSaved(Object month) {
    return '$month 月的預算存好了';
  }

  @override
  String get uiAppPlanFactBudget => '預算';

  @override
  String get uiAppPlanFactSpent => '已花';

  @override
  String get uiAppPlanFactPercent => '用了';

  @override
  String get uiAppPlanFactDue => '還沒付的固定支出';

  @override
  String uiAppPlanFactPerDay(Object days) {
    return '還有 $days 天，平均一天';
  }

  @override
  String uiAppPlanAbout(Object amount) {
    return '約 $amount';
  }

  @override
  String get uiAppPlanFactBefore => '上月同期';

  @override
  String get uiAppPlanFactPrevious => '前一個月';

  @override
  String get uiAppPlanSeeTransactions => '看這些支出';

  @override
  String get uiAppPlanDeleteThis => '刪除這個預算';

  @override
  String uiAppPlanSetUpTitle(Object month) {
    return '設定 $month 月預算';
  }

  @override
  String get uiAppPlanNext => '下一步';

  @override
  String get uiAppPlanStepAmounts => '調整金額';

  @override
  String get uiAppPlanStepTotal => '總預算多少';

  @override
  String get uiAppPlanStepCheck => '確認';

  @override
  String get uiAppPlanGoneShort => '已刪除';

  @override
  String get uiAppPlanScope => '要設哪些';

  @override
  String get uiAppPlanScopeTotal => '只設總預算';

  @override
  String get uiAppPlanScopeTotalHint => '一個數字，管整個月';

  @override
  String get uiAppPlanScopeAll => '再分到各分類';

  @override
  String get uiAppPlanScopeAllHint => '看得出錢花在哪裡';

  @override
  String get uiAppPlanBasis => '金額從哪裡來';

  @override
  String get uiAppPlanBasisNow => '從現在的預算改';

  @override
  String get uiAppPlanBasisNowHint => '只改幾個數字';

  @override
  String get uiAppPlanBasisUsual => '照平常花的';

  @override
  String get uiAppPlanBasisUsualHint => '近三個月排在中間的數字，一次大筆不會影響';

  @override
  String get uiAppPlanBasisLast => '照上個月花的';

  @override
  String get uiAppPlanBasisLastHint => '上個月實際花了多少';

  @override
  String get uiAppPlanBasisAverage => '照平均';

  @override
  String get uiAppPlanBasisAverageHint => '近三個月平均一個月花的';

  @override
  String get uiAppPlanBasisBlank => '自己填';

  @override
  String get uiAppPlanBasisBlankHint => '從空白開始';

  @override
  String get uiAppPlanNoHistory => '前三個月沒有支出紀錄，所以沒有可以參考的金額';

  @override
  String uiAppPlanShortHistory(Object count) {
    return '只有 $count 個月的紀錄，先用這些算';
  }

  @override
  String uiAppPlanSumIs(Object amount) {
    return '各分類合計 $amount';
  }

  @override
  String uiAppPlanSumUnder(Object amount) {
    return '總預算還有 $amount 沒分';
  }

  @override
  String uiAppPlanSumOver(Object amount) {
    return '比總預算多 $amount';
  }

  @override
  String get uiAppPlanSumSame => '剛好等於總預算';

  @override
  String get uiAppPlanNoSpend => '近三個月沒有花費';

  @override
  String get uiAppPlanNotSet => '不設';

  @override
  String get uiAppPlanIncome => '平均每月收入';

  @override
  String get uiAppPlanCanSave => '照這樣一個月可以存';

  @override
  String get uiAppPlanNoChange => '金額都沒有變，不用再存';

  @override
  String uiAppPlanChanges(Object count) {
    return '會改 $count 個';
  }

  @override
  String get uiAppPlanWillDelete => '會刪掉這個預算';

  @override
  String get uiAppPlanNew => '新設定';

  @override
  String uiAppPlanFrom(Object amount) {
    return '原本 $amount';
  }

  @override
  String uiAppPlanOnlyThisMonth(Object month) {
    return '只改 $month 月，其他月份不受影響';
  }

  @override
  String get uiAppPlanMonthlyFixed => '平均每月固定支出';

  @override
  String uiAppPlanMonthlyIncome(Object amount) {
    return '固定收入平均每月 $amount';
  }

  @override
  String uiAppPlanWeek(Object count, Object amount) {
    return '接下來 7 天 $count 筆，共 $amount';
  }

  @override
  String get uiAppPlanWeekNone => '接下來 7 天沒有要付的';

  @override
  String uiAppPlanItems(Object count) {
    return '$count 筆';
  }

  @override
  String get uiAppPlanCatchUpUnsure =>
      '沒收到回應，不確定有沒有補記好。看一下重新讀取後的清單，還沒記的可以再按一次，同一期不會記兩次。';

  @override
  String uiAppPlanCatchUpLeft(Object count) {
    return '有 $count 筆固定收支補不了，通常是金額或匯率不對。打開檢查，存好後再補記一次。';
  }

  @override
  String get uiAppPlanWithinWeek => '接下來 7 天';

  @override
  String get uiAppPlanLater => '之後';

  @override
  String get uiAppPlanPaused => '已暫停';

  @override
  String get uiAppPlanPausedNote => '已暫停・不會自動記帳';

  @override
  String get uiAppPlanPausedForm => '現在是暫停的，恢復以後才會照這些日期記';

  @override
  String get uiAppPlanPause => '暫停';

  @override
  String get uiAppPlanResume => '恢復';

  @override
  String uiAppPlanResumed(Object name) {
    return '已恢復「$name」，暫停期間的不會補記';
  }

  @override
  String uiAppPlanPausedDone(Object name) {
    return '已暫停「$name」，不會再自動記帳';
  }

  @override
  String get uiAppPlanFix => '去修正';

  @override
  String get uiAppPlanNoCategory => '原本的分類已經刪除，選一個新的才會繼續記。';

  @override
  String get uiAppPlanNoAccount => '原本的帳戶已經刪除，選一個新的才會繼續記。';

  @override
  String get uiAppPlanCardOff => '這張信用卡已經停用，換一個帳戶才會繼續記。';

  @override
  String get uiAppPlanCannotPost => '分類或帳戶不能用了，重新選過才會繼續記。';

  @override
  String uiAppPlanWillCatchUp(Object date) {
    return '修好後會從 $date那一筆開始補記。';
  }

  @override
  String get uiAppPlanEnterAmount => '輸入金額';

  @override
  String get uiAppPlanSuggested => '可能是固定收支';

  @override
  String get uiAppPlanSuggestionOld => '這則建議已經過期。再按一次，會存成你自己新增的固定收支';

  @override
  String uiAppPlanSeen(Object count) {
    return '出現過 $count 次';
  }

  @override
  String get uiAppPlanOnlyRecords => '這裡只管自動記帳。要停掉訂閱，還是要到原本的服務取消。';

  @override
  String get uiAppPlanRecurringEmpty => '還沒有固定收支';

  @override
  String get uiAppPlanRecurringEmptyBody => '房租、訂閱、薪水設一次，時間到就會自動記好';

  @override
  String uiAppPlanDeleteRecurring(
    Object name,
    Object frequency,
    Object amount,
  ) {
    return '刪除「$name」（$frequency $amount）？';
  }

  @override
  String get uiAppPlanDeleteRecurringBody => '之後不會再自動記帳，已經記好的交易都會留著';

  @override
  String get uiAppPlanUnnamed => '沒有名稱';

  @override
  String get uiAppPlanNameOptional => '名稱（選填）';

  @override
  String get uiAppPlanNameHint => '例如 Netflix、房租。沒寫會用分類的名稱';

  @override
  String uiAppPlanAboutTwd(Object amount) {
    return '約當台幣 $amount';
  }

  @override
  String get uiAppPlanInTwd => '約當台幣';

  @override
  String get uiAppPlanCardFee => '海外手續費';

  @override
  String uiAppPlanOtherCurrency(Object account, Object currency) {
    return '帳戶是 $account，這筆用 $currency 記';
  }

  @override
  String get uiAppPlanExcludeHint => '會記到帳上，但不算進支出、收入和預算';

  @override
  String get uiAppPlanStats => '統計';

  @override
  String get uiAppPlanLastPosted => '上次記帳';

  @override
  String get uiAppPlanNextThree => '接下來三次';

  @override
  String uiAppPlanMonthEnd(Object day) {
    return '沒有 $day 日的月份，會記在最後一天';
  }

  @override
  String uiAppPlanBackfill(Object date, Object count) {
    return '起始日期在過去，存好後會從 $date起補記 $count 筆';
  }

  @override
  String get uiAppPlanLoans => '貸款';

  @override
  String get uiAppPlanAddLoan => '新增貸款';

  @override
  String get uiAppPlanAddGoal => '新增目標';

  @override
  String get uiAppPlanEditLoan => '編輯貸款';

  @override
  String get uiAppPlanNoGoals => '還沒有目標。旅行、換車、緊急備用金都可以設';

  @override
  String get uiAppPlanNoLoans => '還沒有貸款。填好本金和利率，就看得到什麼時候還清';

  @override
  String get uiAppPlanGoalsEmpty => '還沒有目標或貸款';

  @override
  String get uiAppPlanGoalsEmptyBody => '設一個想存到的金額，這裡會算出每個月要存多少';

  @override
  String get uiAppPlanSaved => '已存';

  @override
  String get uiAppPlanGoalDone => '已經存到了';

  @override
  String get uiAppPlanGoalUnlinked => '還沒連結帳戶或分類，所以不知道存了多少';

  @override
  String uiAppPlanGoalMonthly(Object amount, Object date) {
    return '每月再存 $amount，$date就能達成';
  }

  @override
  String uiAppPlanGoalLastMonth(Object amount, Object date) {
    return '再存 $amount，$date就能達成';
  }

  @override
  String uiAppPlanGoalPast(Object date, Object amount) {
    return '$date到期了，還差 $amount';
  }

  @override
  String uiAppPlanGoalLate(Object months) {
    return '照現在的速度會晚 $months 個月';
  }

  @override
  String uiAppPlanPaceLine(Object what) {
    return '照現在的速度：$what';
  }

  @override
  String uiAppPlanGoalBehind(Object amount) {
    return '比平均進度少存 $amount';
  }

  @override
  String get uiAppPlanGoalLeft => '還差';

  @override
  String uiAppPlanGoalOf(Object saved, Object target, Object percent) {
    return '已存 $saved／$target（$percent%）';
  }

  @override
  String get uiAppPlanGoalName => '目標名稱';

  @override
  String get uiAppPlanGoalNameHint => '例如：日本旅行';

  @override
  String get uiAppPlanGoalAmount => '目標金額';

  @override
  String get uiAppPlanAlready => '這個帳戶現在的餘額已經夠了';

  @override
  String uiAppPlanNeedMonthly(Object left, Object amount) {
    return '還差 $left，每個月大約要存 $amount';
  }

  @override
  String get uiAppPlanLink => '存在哪裡';

  @override
  String get uiAppPlanLinkHow => '怎麼知道存了多少';

  @override
  String get uiAppPlanLinkAccount => '看帳戶餘額';

  @override
  String get uiAppPlanLinkCategory => '看分類支出';

  @override
  String get uiAppPlanLinkAccountHint => '帳戶現在的餘額就是已經存的';

  @override
  String get uiAppPlanLinkCategoryHint => '從設定目標那天起，記在這個分類的都算已經存的';

  @override
  String get uiAppPlanLinkNoneHint => '只看得到目標金額和日期，不會自己更新進度';

  @override
  String get uiAppPlanPace => '目前平均';

  @override
  String get uiAppPlanPaceSoon => '再過兩週才看得出來';

  @override
  String uiAppPlanPerMonth(Object amount) {
    return '每月 $amount';
  }

  @override
  String get uiAppPlanAtThisPace => '照現在的速度';

  @override
  String uiAppPlanReach(Object date) {
    return '$date達成';
  }

  @override
  String get uiAppPlanNever => '這樣還存不到';

  @override
  String uiAppPlanDeleteGoal(Object name, Object amount) {
    return '刪除目標「$name」（$amount）？';
  }

  @override
  String get uiAppPlanDeleteGoalBody => '只刪掉目標，帳戶和記過的交易都不會變';

  @override
  String get uiAppPlanTrialTitle => '試算：每個月存';

  @override
  String get uiAppPlanTrialNote => '只是試算，不會改變目標';

  @override
  String get uiAppPlanOnTime => '剛好趕上';

  @override
  String uiAppPlanEarlier(Object months) {
    return '比目標早 $months 個月';
  }

  @override
  String uiAppPlanLaterThan(Object months) {
    return '比目標晚 $months 個月';
  }

  @override
  String uiAppPlanLess(Object amount) {
    return '減少 $amount';
  }

  @override
  String uiAppPlanMore(Object amount) {
    return '增加 $amount';
  }

  @override
  String get uiAppPlanLoanName => '貸款名稱';

  @override
  String get uiAppPlanLoanNameHint => '例如：車貸';

  @override
  String get uiAppPlanLoanAmount => '借款金額';

  @override
  String get uiAppPlanLoanRate => '年利率';

  @override
  String get uiAppPlanLoanPeriods => '期數（月）';

  @override
  String get uiAppPlanLoanStart => '第一次繳款日';

  @override
  String get uiAppPlanLoanStartHint => '之後每個月同一天繳';

  @override
  String get uiAppPlanNeedRate => '填 0 到 100，沒有利息就填 0';

  @override
  String get uiAppPlanNeedPeriods => '填 1 到 600';

  @override
  String uiAppPlanYears(Object years) {
    return '$years 年';
  }

  @override
  String uiAppPlanYearsMonths(Object years, Object months) {
    return '$years 年 $months 個月';
  }

  @override
  String get uiAppPlanLoanImpossible => '這樣算不出每月金額，請確認金額、利率和期數';

  @override
  String get uiAppPlanLoanInvalid => '這樣算不出每月金額，要調整金額、利率或期數';

  @override
  String get uiAppPlanLoanEstimate => '試算，實際以銀行為準';

  @override
  String get uiAppPlanLoanInterest => '利息總共';

  @override
  String get uiAppPlanLoanInterestLeft => '還沒付的利息';

  @override
  String get uiAppPlanLoanNote => '照本金、利率和日期推算，沒有記錄實際的還款，以銀行為準';

  @override
  String uiAppPlanLoanEnds(Object date) {
    return '預計 $date還清';
  }

  @override
  String get uiAppPlanLoanDone => '最後一期的日期已經過了';

  @override
  String uiAppPlanLoanElapsed(Object elapsed, Object periods) {
    return '依時程應已還 $elapsed／$periods 期';
  }

  @override
  String uiAppPlanLoanLeft(Object amount) {
    return '剩餘本金 $amount';
  }

  @override
  String uiAppPlanLoanNext(Object date, Object away, Object amount) {
    return '下次 $date（$away）繳 $amount';
  }

  @override
  String uiAppPlanNextPayment(Object date, Object away) {
    return '下次繳款，$date（$away）';
  }

  @override
  String uiAppPlanDeleteLoan(Object name, Object amount) {
    return '刪除貸款「$name」（借款 $amount）？';
  }

  @override
  String get uiAppPlanDeleteLoanBody => '只刪掉這份試算，帳戶和記過的交易都不會變';

  @override
  String get uiAppPlanFaster => '試算：每個月多還';

  @override
  String uiAppPlanFasterResult(Object date, Object months, Object interest) {
    return '$date還清，早 $months 個月，少付 $interest 利息';
  }

  @override
  String uiAppPlanFasterNoInterest(Object date, Object months) {
    return '$date還清，早 $months 個月';
  }

  @override
  String get uiAppPlanFasterNone => '多還這些還不會提早一個月';

  @override
  String uiAppPlanShowPast(Object count) {
    return '看前面 $count 期';
  }

  @override
  String uiAppPlanHidePast(Object count) {
    return '收起前面 $count 期';
  }

  @override
  String uiAppPlanPeriod(Object period) {
    return '第 $period 期';
  }

  @override
  String get uiAppPlanPeriodNext => '下一次';

  @override
  String uiAppPlanPeriodParts(
    Object principal,
    Object interest,
    Object balance,
  ) {
    return '本金 $principal・利息 $interest・剩 $balance';
  }

  @override
  String get uiAppPlanDeleteChanged => '這一筆剛在別的裝置改過，還沒有刪除。看過現在的內容再刪一次';

  @override
  String get uiAppMoreCalendar => '行事曆';

  @override
  String get uiAppMoreReconcile => '對帳';

  @override
  String get uiAppMoreSettings => '帳號與偏好';

  @override
  String get uiAppMoreHideHint => '金額改成圓點，在外面看也放心';

  @override
  String uiAppMoreLedgerReadOnly(Object name) {
    return '$name，只能查看';
  }

  @override
  String get uiAppMoreLogoutTitle => '要登出嗎？';

  @override
  String get uiAppMoreLogoutHint => '記好的帳都存在伺服器上，下次登入就看得到。';

  @override
  String get uiAppNewsFresh => '新版本改了什麼';

  @override
  String get uiAppNewsHad => '你的版本已經有的';

  @override
  String get uiAppNewsUpdateSource =>
      '請回到原本安裝 AssetPilot 的地方查看更新。剛推出的版本可能還沒出現在那裡。';

  @override
  String get uiAppNewsCheckFailed => '現在查不到有沒有新版本，請確認網路後再試一次。';

  @override
  String get uiAppNewsServerOnly => '只更新伺服器和網頁';

  @override
  String get uiAppNewsSecurity => '安全性';

  @override
  String get uiAppNewsOther => '其他變更';

  @override
  String uiAppNewsShowAll(Object count) {
    return '看全部 $count 項';
  }

  @override
  String get uiAppNewsEarlier => '看更早的版本';

  @override
  String get featuresStocksCommonMarketTaiwan => '台股';

  @override
  String get featuresStocksCommonMarketUs => '美股';

  @override
  String get featuresStocksCommonStockTypeStock => '股票';

  @override
  String get featuresStocksCommonStockTypeEtf => 'ETF';

  @override
  String get featuresStocksCommonStockTypeWarrant => '權證';

  @override
  String get featuresStocksCommonStockName => '股票名稱';

  @override
  String get featuresStocksCommonSearching => '查詢中...';

  @override
  String get featuresStocksCommonBuy => '買進';

  @override
  String get featuresStocksCommonSell => '賣出';

  @override
  String get uiAppChartToday => '今天';

  @override
  String get uiAppChartLastMonth => '上月';

  @override
  String uiAppChartMonthName(Object month) {
    return '$month 月';
  }

  @override
  String uiAppChartMonthSameDay(Object month) {
    return '$month 月同日';
  }

  @override
  String uiAppChartDayOfMonth(Object day) {
    return '$day 日';
  }

  @override
  String uiAppChartBudget(Object amount) {
    return '預算 $amount';
  }

  @override
  String uiAppChartLessThanLast(Object amount) {
    return '比上月同期少花 $amount';
  }

  @override
  String uiAppChartMoreThanLast(Object amount) {
    return '比上月同期多花 $amount';
  }

  @override
  String get uiAppChartSameThanLast => '和上月同期一樣';

  @override
  String uiAppChartLessThanPrevious(Object amount) {
    return '比前一個月少花 $amount';
  }

  @override
  String uiAppChartMoreThanPrevious(Object amount) {
    return '比前一個月多花 $amount';
  }

  @override
  String get uiAppChartSameThanPrevious => '和前一個月一樣';

  @override
  String get uiAppChartSpent => '已花';

  @override
  String get uiAppChartKept => '固定支出先留';

  @override
  String get uiAppChartCanSpend => '還能花';

  @override
  String get uiAppChartRemaining => '剩下';

  @override
  String get uiAppChartWillExceed => '預計超出';

  @override
  String get uiAppChartExceeded => '超出預算';

  @override
  String get uiAppChartCumulative => '累計';

  @override
  String get uiAppChartThatDay => '當天';

  @override
  String get uiAppChartLastMonthSameDay => '上月同日';

  @override
  String uiAppChartRouteSummary(Object amount) {
    return '本月累計花了 $amount';
  }

  @override
  String uiAppChartRouteSummaryPast(Object month, Object amount) {
    return '$month 月累計花了 $amount';
  }

  @override
  String get uiAppChartHiddenNote => '金額已隱藏';

  @override
  String get uiAppChartShowTable => '看表格';

  @override
  String get uiAppChartShowChart => '看圖';

  @override
  String get uiAppChartUpdating => '更新中';

  @override
  String get uiAppChartStale => '更新失敗，先顯示上次的資料';

  @override
  String get uiAppChartLoading => '讀取中';

  @override
  String get uiAppChartNoData => '這段期間沒有資料';

  @override
  String get uiAppChartNoSpending => '這段期間沒有支出';

  @override
  String get uiAppChartSingleHint => '再多一筆紀錄，就能看走勢';

  @override
  String get uiAppChartFailed => '圖表沒有讀到資料，你的紀錄沒有受影響';

  @override
  String get uiAppChartRetry => '再試一次';

  @override
  String get uiAppChartDate => '日期';

  @override
  String get uiAppChartMonth => '月份';

  @override
  String get uiAppChartMissing => '沒有資料';

  @override
  String uiAppChartOthers(Object count) {
    return '其他 $count 類';
  }

  @override
  String uiAppChartAllOne(Object name) {
    return '全部都是$name';
  }

  @override
  String uiAppChartShare(Object percent) {
    return '占 $percent';
  }

  @override
  String get uiAppChartBuy => '買';

  @override
  String get uiAppChartSell => '賣';

  @override
  String get uiAppChartDividend => '除息';

  @override
  String get uiAppChartExpense => '支出';

  @override
  String get uiAppChartNoneThatDay => '沒有花錢';

  @override
  String get uiAppChartNotYet => '還沒到';

  @override
  String uiAppChartLineSummary(
    Object name,
    Object latest,
    Object high,
    Object low,
  ) {
    return '$name最新 $latest，最高是 $high，最低是 $low';
  }

  @override
  String uiAppChartBarSummary(Object name, Object high) {
    return '$name最高是 $high';
  }

  @override
  String uiAppChartHeatSummary(
    Object month,
    Object days,
    Object date,
    Object amount,
  ) {
    return '$month 月有 $days 天花錢，最多是 $date 日的 $amount';
  }

  @override
  String get featuresStocksSettingsStockStatusTitle => '股票狀態管理';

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
  String get featuresStocksSettingsFrequencyLabelsDaily => '每日';

  @override
  String get featuresStocksSettingsFrequencyLabelsWeekly => '每週';

  @override
  String get featuresStocksSettingsFrequencyLabelsMonthly => '每月';

  @override
  String get featuresStocksSettingsFrequencyLabelsYearly => '每年';

  @override
  String get mobileLegacyDeleted => '已刪除';

  @override
  String get mobileLegacyLinked => '已綁定';

  @override
  String get mobileLegacyUnlinked => '已解除綁定';

  @override
  String get mobileLegacyTheme => '主題';

  @override
  String get mobileLegacyUnnamedPasskey => '未命名 Passkey';

  @override
  String get mobileLegacyNotLinked => '未綁定';

  @override
  String get mobileLegacyNoReleaseNotesAvailable => '目前沒有更新內容';

  @override
  String get mobileLegacyTransactions => '交易';

  @override
  String get mobileLegacyAll => '全部';

  @override
  String get mobileLegacyDeleteTransaction => '刪除交易';

  @override
  String get mobileLegacyDeletePhoto => '刪除照片';

  @override
  String get mobileLegacyImproved => '改進';

  @override
  String get mobileLegacyMore => '更多';

  @override
  String get mobileLegacyLastDayOfEachMonth => '每月最後一天';

  @override
  String get mobileLegacySignedOutAndClearedTheLocalSession => '使用者登出，已清除本機登入';

  @override
  String get mobileLegacyGettingStarted => '使用教學';

  @override
  String get mobileLegacyNotice => '注意';

  @override
  String get mobileLegacyDividendSyncCompleted => '股利同步完成';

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
  String get mobileLegacyForeignTransactionFeeInTwdOptional => '海外手續費 TWD（選填）';

  @override
  String get mobileLegacyAddTransaction => '記一筆';

  @override
  String get mobileLegacyStartDate => '起始日';

  @override
  String get mobileLegacyAccountDeleted => '帳號已刪除';

  @override
  String get mobileLegacyLinkedAccounts => '帳號綁定';

  @override
  String get mobileLegacyFrequentlyUsedCurrencies => '常用幣別';

  @override
  String get mobileLegacyChooseFromGallery => '從相簿選擇';

  @override
  String get mobileLegacyClearDates => '清除日期';

  @override
  String get mobileLegacyNoteOptional => '備註（選填）';

  @override
  String get mobileLegacyUpTo5PhotosPerTransaction => '單筆交易最多上傳 5 張照片';

  @override
  String get mobileLegacyReportNotifications => '報表通知';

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
  String get mobileLegacySignedInDevices => '登入裝置';

  @override
  String get mobileLegacyEndDate => '結束日';

  @override
  String get mobileLegacyExchangeRateMustBeGreaterThan0 => '匯率須大於 0';

  @override
  String get mobileLegacyFailedToLoadPhoto => '照片載入失敗';

  @override
  String get mobileLegacyLink => '綁定';

  @override
  String get mobileLegacyPersonalFinanceAndroidApp => '資產管理 · 安卓客戶端';

  @override
  String get mobileLegacyPersonalFinanceIosApp => '資產管理 · iOS 客戶端';

  @override
  String get mobileLegacySkip => '跳過';

  @override
  String get mobileLegacyBudgets => '預算';

  @override
  String get mobileLegacyCurrencySettings => '幣別設定';

  @override
  String get mobileLegacyDeleteThisUploadedPhotoThisCannotBeUndone =>
      '確定要刪除這張已上傳的照片嗎？此動作無法復原。';

  @override
  String get mobileLegacySelectACategory => '請選擇分類';

  @override
  String get mobileLegacySelectAnAccount => '請選擇帳戶';

  @override
  String get mobileLegacyFilterTransactions => '篩選交易';

  @override
  String get mobileLegacyToAccount => '轉入帳戶';

  @override
  String get mobileLegacyFromAccount => '轉出帳戶';

  @override
  String get mobileLegacyTheSourceAndDestinationAccountsMustDiffer =>
      '轉出與轉入不可相同';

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
  String mobileDynamicDayOfMonth(Object day) {
    return '$day 號';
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
  String mobileDynamicProviderLoginFailed(Object provider, Object error) {
    return '$provider 登入失敗：$error';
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
  String mobileDynamicUnknownHttpMethod(Object method) {
    return '未知的 HTTP method: $method';
  }

  @override
  String mobileDynamicDeleteTransactionDate(Object date) {
    return '確定刪除這筆 $date 的交易？此動作無法復原。';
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
  String get uiAiCanCreateShort => '新增';

  @override
  String get uiAiCanNoteShort => '改備註';

  @override
  String get uiAiHowSteps => '要再連一個，怎麼做';

  @override
  String get uiAiHowTitle => '連上 ChatGPT 或 Claude';

  @override
  String get uiAiHowIntro => '連好後，可以直接問它「這個月吃飯花了多少」。它會讀這裡的帳來回答。';

  @override
  String get uiAiHowAddress => '連線位址';

  @override
  String get uiAiHowStep1 => '複製上面的連線位址。';

  @override
  String get uiAiHowStep2 =>
      '打開 ChatGPT 或 Claude 的設定，找「連接器」（Connectors），選新增自訂的，把位址貼上。各家的名稱可能不同，有些方案沒有這個功能。';

  @override
  String get uiAiHowReadOnly =>
      '剛連上時只能看，不能新增或修改。要多給權限，到下面點那個工具。30 天沒有用會自動失效，再連一次就好。';

  @override
  String get uiAiListTitle => '現在連了哪些';

  @override
  String get uiAiListEmpty => '還沒有連上任何工具';

  @override
  String get uiAiListEmptyHint => '照上面的步驟連好後，會出現在這裡。';

  @override
  String get uiAiListPartFailed => '有一部分沒有讀到，清單可能不完整。';

  @override
  String get uiAiListPersonal => '個人憑證';

  @override
  String get uiAiCanRead => '只能看';

  @override
  String get uiAiCanCreate => '可以新增';

  @override
  String get uiAiCanNote => '可以改備註';

  @override
  String uiAiCanReadAnd(Object list) {
    return '可以看、$list';
  }

  @override
  String get uiAiSheetCan => '可以做什麼';

  @override
  String get uiAiSheetRead => '可用的查詢工具';

  @override
  String get uiAiSheetReadWhat => '寫入開關立即生效。修改期限或勾選下方的查詢工具後，請按儲存。不同工具可能查到相同資料。';

  @override
  String get uiAiSheetCreateHint => '幫你記一筆交易或信用卡還款。只能新增，不能修改或刪除。';

  @override
  String get uiAiSheetNoteHint => '只能改交易的備註，金額、日期、分類都不能改。';

  @override
  String get uiAiSheetNever => '不管怎麼設定，它都不能刪除你的資料。';

  @override
  String get uiAiSheetSince => '第一次連上';

  @override
  String get uiAiCutAction => '中斷';

  @override
  String get uiAiCutTitle => '中斷這個 AI 工具？';

  @override
  String get uiAiCutEffect => '它會立刻不能再讀你的資料。';

  @override
  String get uiAiCutAgain => '要再用，得從那個工具重新連線，再允許一次。';

  @override
  String get uiAiCutKeep => '它之前幫你記的帳會留著，已經讀過的內容也收不回來。';

  @override
  String uiAiCutDone(Object name) {
    return '已中斷「$name」';
  }

  @override
  String get uiAiPatTitle => '進階：個人憑證';

  @override
  String get uiAiPatIntro => '有些工具不能用上面的方法登入，要自己貼一串憑證。多數人用不到。';

  @override
  String get uiAiPatAdd => '新增憑證';

  @override
  String get uiAiPatCreate => '建立憑證';

  @override
  String get uiAiPatNameHint => '寫給哪個工具用的，之後才認得出來。';

  @override
  String get uiAiPatOnce => '憑證建好了，現在就複製';

  @override
  String get uiAiPatOnceHint => '這串文字只會出現這一次，關掉後誰都看不到。拿到它的人就能看你的帳，不要貼給別人。';

  @override
  String get uiAiPatRevokeTitle => '撤銷這組憑證？';

  @override
  String get uiAiPatRevokeEffect => '用這組憑證的工具會立刻不能再讀你的資料。';

  @override
  String get uiAiPatRevokeNoUndo => '撤銷後不能恢復，要用就得重新建立一組。';

  @override
  String get uiAppAiStep3 => '它會打開 AssetPilot 的網頁請你登入。看清楚是哪個工具，按「允許連接」就連好了。';

  @override
  String get uiAppAiToolLedgers => '查詢可存取帳本';

  @override
  String get uiAppAiToolTransactions => '查詢交易明細';

  @override
  String get uiAppAiToolSummary => '彙整收支';

  @override
  String get uiAppAiToolAccounts => '查詢帳戶';

  @override
  String get uiAppAiToolCategories => '查詢收支分類';

  @override
  String get uiAppAiToolBudgets => '查詢預算';

  @override
  String get uiAppAiToolRecurring => '查詢固定收支';

  @override
  String get uiAppAiToolHoldings => '查詢股票持股';

  @override
  String get uiAppAiToolTrades => '查詢股票交易';

  @override
  String get uiAppAiToolDividends => '查詢股票股利';

  @override
  String get uiAppAiToolStockPlans => '查詢股票定期定額';

  @override
  String get uiAppAiToolRealized => '查詢股票已實現損益';

  @override
  String get uiAppAiToolRepayPreview => '信用卡還款分配試算';

  @override
  String get uiAppAiToolRepayments => '查詢信用卡還款紀錄';

  @override
  String get uiAppAiToolTags => '查詢標籤';

  @override
  String get uiAppAiToolGoals => '查詢目標';

  @override
  String get uiAppAiToolLoans => '查詢貸款';

  @override
  String get adminRoleChangeTitle => '調整使用者角色';

  @override
  String get adminRoleChangeLastAdmin => '無法撤銷：這是系統最後一位管理員。';

  @override
  String get adminRoleChangeLastSuperAdmin =>
      '無法降級：這是系統最後一位超級管理員，降級後將無人能執行變更操作。';

  @override
  String get adminUserDeleteTitle => '刪除使用者';

  @override
  String get adminUserDeleteLastAdmin => '無法刪除：這是系統最後一位管理員。';

  @override
  String get adminUserDeleteLastSuperAdmin =>
      '無法刪除：這是系統最後一位超級管理員，刪除後將無人能執行變更操作。';

  @override
  String get uiAdminOn => '開';

  @override
  String get uiAdminOff => '關';

  @override
  String get uiAdminYes => '是';

  @override
  String get uiAdminNo => '不是';

  @override
  String get uiAdminUndo => '放棄修改';

  @override
  String get uiAdminHowTo => '怎麼設定';

  @override
  String get uiAdminToTransfer => '到匯入匯出';

  @override
  String get uiAdminReadOnly => '你是一般管理員，可以看全部的狀態，不能修改。要改的話，請找超級管理員。';

  @override
  String get uiAdminReadOnlyHere => '你是一般管理員，這裡只能看。';

  @override
  String get uiAdminGroupsPeople => '使用者';

  @override
  String get uiAdminGroupsService => '服務';

  @override
  String get uiAdminGroupsData => '資料';

  @override
  String get uiAdminGroupsSecurity => '安全';

  @override
  String get uiAdminSectionsUsers => '使用者與權限';

  @override
  String get uiAdminSectionsSignup => '註冊與登入';

  @override
  String get uiAdminSectionsLogins => '登入紀錄';

  @override
  String get uiAdminSectionsEmail => '寄信';

  @override
  String get uiAdminSectionsPush => '推播';

  @override
  String get uiAdminSectionsReports => '報表寄送';

  @override
  String get uiAdminSectionsStocks => '股價更新';

  @override
  String get uiAdminSectionsAi => '通知辨識';

  @override
  String get uiAdminSectionsPhotos => '照片';

  @override
  String get uiAdminSectionsBackup => '備份';

  @override
  String get uiAdminSectionsAudit => '操作紀錄';

  @override
  String get uiAdminSectionsKeys => '金鑰輪替';

  @override
  String get uiAdminSectionsCerts => '網站憑證';

  @override
  String get uiAdminSectionsTime => '伺服器時間';

  @override
  String get uiAdminAboutUsers => '按一個人看明細、改角色或刪除。';

  @override
  String get uiAdminAboutSignup => '決定誰可以註冊，以及管理員可以從哪些網路位址進來。';

  @override
  String get uiAdminAboutLogins => '成功和失敗的登入都會記下來，保留 90 天。';

  @override
  String get uiAdminAboutEmail => '報表、帳本邀請和測試信都從這裡寄出。';

  @override
  String get uiAdminAboutPush => '讓瀏覽器和電腦跳出提醒通知。';

  @override
  String get uiAdminAboutReports => '定期把收支報表寄到使用者的信箱。';

  @override
  String get uiAdminAboutStocks => '台股開盤時，定時更新所有人持股的現價。';

  @override
  String get uiAdminAboutAi => '把 iPhone 收到的消費通知交給辨識服務，變成一筆待確認的草稿。';

  @override
  String get uiAdminAboutPhotos => '記帳時附上的照片放在哪裡，以及怎麼保護。';

  @override
  String get uiAdminAboutBackup => '看上次備份是什麼時候、有沒有成功。';

  @override
  String get uiAdminAboutAudit => '匯出、還原、改設定、改權限都會留下紀錄。';

  @override
  String get uiAdminAboutKeys => '登入、API 金鑰和照片各用一把金鑰加密，可以定期換新的。';

  @override
  String get uiAdminAboutCerts => '網站放在 Cloudflare 後面時才需要。';

  @override
  String get uiAdminAboutTime => '時鐘差太多，登入和 Passkey 可能會失敗。';

  @override
  String get uiAdminActSaved => '已存好';

  @override
  String get uiAdminActUnsure => '沒收到回應，不確定有沒有做完。已經重新讀取，先看看現在的狀態，再決定要不要再按一次。';

  @override
  String get uiAdminActJobUnsure => '沒收到回應，伺服器可能還在做。過幾分鐘再看一次；還沒做完時再按，也不會同時做兩次。';

  @override
  String uiAdminConfirmType(Object word) {
    return '輸入「$word」';
  }

  @override
  String get uiAdminTimeNone => '不到 1 秒';

  @override
  String uiAdminTimeSeconds(Object count) {
    return '$count 秒';
  }

  @override
  String uiAdminTimeMinutes(Object count) {
    return '$count 分鐘';
  }

  @override
  String uiAdminTimeHours(Object count) {
    return '$count 小時';
  }

  @override
  String uiAdminTimeDays(Object count) {
    return '$count 天';
  }

  @override
  String get uiAdminWeekday0 => '星期日';

  @override
  String get uiAdminWeekday1 => '星期一';

  @override
  String get uiAdminWeekday2 => '星期二';

  @override
  String get uiAdminWeekday3 => '星期三';

  @override
  String get uiAdminWeekday4 => '星期四';

  @override
  String get uiAdminWeekday5 => '星期五';

  @override
  String get uiAdminWeekday6 => '星期六';

  @override
  String uiAdminStatusTodo(Object count) {
    return '有 $count 件事要處理';
  }

  @override
  String uiAdminStatusTodoViewer(Object count) {
    return '有 $count 件事要注意';
  }

  @override
  String get uiAdminStatusChecking => '正在檢查…';

  @override
  String get uiAdminStatusUnknown => '還不能確定都正常';

  @override
  String get uiAdminStatusFine => '都正常';

  @override
  String get uiAdminStatusCheckingHint => '時間、備份、寄信、金鑰和登入';

  @override
  String uiAdminStatusFineHint(Object time) {
    return '時間、備份、寄信、金鑰和登入都沒有問題。$time 檢查。';
  }

  @override
  String uiAdminStatusChecked(Object time) {
    return '$time 檢查';
  }

  @override
  String get uiAdminStatusAgain => '重新檢查';

  @override
  String uiAdminStatusOffline(Object count) {
    return '連不上網路，有 $count 項沒有讀到。';
  }

  @override
  String uiAdminStatusPartly(Object count) {
    return '有 $count 項沒有讀到，按「重新檢查」再試一次。資料都還在。';
  }

  @override
  String get uiAdminStatusNoBackupView => '自動備份的狀態只有超級管理員看得到。';

  @override
  String get uiAdminTodoBackupFailedTitle => '自動備份失敗';

  @override
  String uiAdminTodoBackupFailedHint(Object time) {
    return '$time 那次沒有做完。看看原因，再備份一次。';
  }

  @override
  String get uiAdminTodoBackupStaleTitle => '自動備份停了';

  @override
  String uiAdminTodoBackupStaleHint(Object time) {
    return '上次成功是 $time，之後都沒有新的備份。';
  }

  @override
  String get uiAdminTodoBackupNoneTitle => '還沒有備份過';

  @override
  String get uiAdminTodoBackupNoneHint => '已經設定好位置，但沒有任何一次成功的備份。';

  @override
  String get uiAdminTodoBackupUnsetTitle => '還沒有備份';

  @override
  String get uiAdminTodoBackupUnsetHint => '主機壞掉時，所有人的帳都救不回來。先下載一份，或設定自動備份。';

  @override
  String uiAdminTodoBackupOldTitle(Object days) {
    return '$days 天沒有備份了';
  }

  @override
  String uiAdminTodoBackupOldHint(Object time) {
    return '上次是 $time。沒有開自動備份，要自己記得做。';
  }

  @override
  String get uiAdminTodoKeysBrokenTitle => '讀不到加密用的金鑰';

  @override
  String get uiAdminTodoKeysBrokenHint => '登入、API 金鑰或照片可能會打不開，要檢查主機上的設定。';

  @override
  String uiAdminTodoKeysFailedTitle(Object name) {
    return '「$name」的金鑰輪替出錯';
  }

  @override
  String get uiAdminTodoKeysFailedHint => '舊的金鑰還能用，資料沒有事。看看原因再繼續。';

  @override
  String uiAdminTodoKeysPausedTitle(Object name) {
    return '「$name」的金鑰換到一半';
  }

  @override
  String get uiAdminTodoKeysPausedHint => '已經暫停。舊的金鑰還能用，記得回來按「恢復」。';

  @override
  String uiAdminTodoKeysRunningTitle(Object name) {
    return '正在換「$name」的金鑰';
  }

  @override
  String get uiAdminTodoKeysRunningHint => '會自己做完，不用處理。';

  @override
  String get uiAdminTodoCertBrokenTitle => '網站憑證壞了';

  @override
  String get uiAdminTodoCertBrokenHint => '檔案讀不懂，要重新貼上一份。';

  @override
  String uiAdminTodoCertExpiredTitle(Object date) {
    return '網站憑證 $date 已經過期';
  }

  @override
  String get uiAdminTodoCertExpiredHint => '網站可能打不開，要換一份新的。';

  @override
  String uiAdminTodoCertSoonTitle(Object date) {
    return '網站憑證 $date 到期';
  }

  @override
  String get uiAdminTodoCertSoonHint => '到期以前換一份新的，網站才不會打不開。';

  @override
  String uiAdminTodoClockAheadTitle(Object gap) {
    return '伺服器時間快了 $gap';
  }

  @override
  String get uiAdminTodoClockAheadHint => '和這台裝置比的。用「和標準時間比對」確認是哪一邊不準。';

  @override
  String uiAdminTodoClockBehindTitle(Object gap) {
    return '伺服器時間慢了 $gap';
  }

  @override
  String get uiAdminTodoClockBehindHint => '和這台裝置比的。用「和標準時間比對」確認是哪一邊不準。';

  @override
  String uiAdminTodoClockOffsetTitle(Object gap) {
    return '伺服器時間不準，差 $gap';
  }

  @override
  String get uiAdminTodoClockOffsetHint => '上次和標準時間比對的結果。要到主機上校時。';

  @override
  String uiAdminTodoMailNeededTitle(Object count) {
    return '有 $count 份報表寄不出去';
  }

  @override
  String get uiAdminTodoMailNeededHint => '還沒設定寄信服務。';

  @override
  String get uiAdminTodoMailUnsetTitle => '還沒設定寄信';

  @override
  String get uiAdminTodoMailUnsetHint => '帳本邀請和報表都寄不出去。';

  @override
  String uiAdminTodoReportsFailedTitle(Object count) {
    return '$count 份報表上次沒有寄成功';
  }

  @override
  String get uiAdminTodoReportsFailedHint => '看看原因，再寄一次。';

  @override
  String get uiAdminTodoPushUnsetTitle => '推播不能用';

  @override
  String get uiAdminTodoPushUnsetHint => '這台伺服器的推播金鑰和資料庫登記的不同，或還沒有金鑰。';

  @override
  String get uiAdminTodoStocksFailedTitle => '股價更新失敗';

  @override
  String uiAdminTodoStocksFailedHint(Object time) {
    return '$time 那次沒有更新，持股還是之前的價格。';
  }

  @override
  String uiAdminTodoLoginsFailedTitle(Object count) {
    return '過去一天有 $count 次登入失敗';
  }

  @override
  String uiAdminTodoLoginsFailedHint(Object ip, Object most) {
    return '最多的來源是 $ip，$most 次。看看是不是你認識的人。';
  }

  @override
  String get uiAdminValueUnread => '沒有讀到';

  @override
  String get uiAdminValueSet => '已設定';

  @override
  String get uiAdminValueUnset => '還沒設定';

  @override
  String get uiAdminValueOff => '關';

  @override
  String uiAdminValueUsers(Object count, Object admins) {
    return '$count 位，$admins 位管理員';
  }

  @override
  String get uiAdminValueSignupOpen => '誰都可以';

  @override
  String uiAdminValueSignupList(Object count) {
    return '名單上 $count 個';
  }

  @override
  String get uiAdminValueSignupClosed => '沒有開放';

  @override
  String uiAdminValueLogins(Object count) {
    return '一天內 $count 次失敗';
  }

  @override
  String get uiAdminValueLoginsNone => '一天內沒有失敗';

  @override
  String get uiAdminValuePushOn => '可以用';

  @override
  String get uiAdminValuePushOff => '不能用';

  @override
  String uiAdminValueReports(Object count, Object on) {
    return '$count 份，$on 份啟用';
  }

  @override
  String get uiAdminValueReportsNone => '沒有排程';

  @override
  String uiAdminValueStocks(Object minutes) {
    return '每 $minutes 分鐘';
  }

  @override
  String get uiAdminValueAiOn => '開放中';

  @override
  String get uiAdminValueAiOff => '沒有開放';

  @override
  String get uiAdminValuePhotosHere => '這台主機';

  @override
  String get uiAdminValuePhotosCloud => '雲端';

  @override
  String get uiAdminValuePhotosLocked => '有加密';

  @override
  String get uiAdminValuePhotosOpen => '沒有加密';

  @override
  String get uiAdminValueBackupNone => '沒有備份過';

  @override
  String get uiAdminValueBackupManualNone => '沒有手動備份過';

  @override
  String uiAdminValueAudit(Object days) {
    return '保留 $days 天';
  }

  @override
  String get uiAdminValueAuditForever => '一直保留';

  @override
  String get uiAdminValueKeysOff => '沒有啟用';

  @override
  String get uiAdminValueKeysBroken => '讀不到';

  @override
  String get uiAdminValueKeysRunning => '正在換';

  @override
  String uiAdminValueKeysAuto(Object count) {
    return '$count 種自動換';
  }

  @override
  String get uiAdminValueKeysManual => '沒有自動換';

  @override
  String uiAdminValueCerts(Object date) {
    return '$date 到期';
  }

  @override
  String get uiAdminValueCertsNone => '沒有放';

  @override
  String get uiAdminValueCertsBroken => '讀不懂';

  @override
  String get uiAdminValueTimeFine => '和這台裝置一致';

  @override
  String uiAdminValueTimeGap(Object gap) {
    return '差 $gap';
  }

  @override
  String uiAdminRecordsMore(Object count) {
    return '再看 $count 筆';
  }

  @override
  String uiAdminRecordsRecordsShown(Object shown, Object total) {
    return '看到 $shown 筆，共 $total 筆';
  }

  @override
  String get uiAdminRecordsClear => '清除條件';

  @override
  String get uiAdminRecordsFilters => '篩選';

  @override
  String uiAdminRecordsFiltersOn(Object count) {
    return '篩選（$count）';
  }

  @override
  String get uiAdminRecordsSee => '看結果';

  @override
  String uiAdminRecordsFound(Object count) {
    return '$count 筆';
  }

  @override
  String get uiAdminRecordsFrom => '從哪一天';

  @override
  String get uiAdminRecordsTo => '到哪一天';

  @override
  String get uiAdminRecordsAnyResult => '全部結果';

  @override
  String get uiAdminRecordsExport => '匯出 CSV';

  @override
  String uiAdminRecordsPickShown(Object count) {
    return '選取看得到的 $count 筆';
  }

  @override
  String uiAdminRecordsPicked(Object count) {
    return '已選 $count 筆';
  }

  @override
  String get uiAdminRecordsUnpick => '取消選取';

  @override
  String get uiAdminRoleUser => '一般使用者';

  @override
  String get uiAdminRoleReadonly => '一般管理員';

  @override
  String get uiAdminRoleSuper => '超級管理員';

  @override
  String get uiAdminRoleHintUser => '只能用自己的帳和受邀的共用帳本，進不來管理後台。';

  @override
  String get uiAdminRoleHintReadonly => '後台僅供查閱，包含服務狀態與活動紀錄。';

  @override
  String get uiAdminRoleHintSuper => '什麼都能改，包含還原整個資料庫和刪除使用者。';

  @override
  String get uiAdminUsersSearch => '找信箱或名稱';

  @override
  String get uiAdminUsersAll => '全部';

  @override
  String get uiAdminUsersAdmins => '管理員';

  @override
  String uiAdminUsersCount(Object count) {
    return '$count 位';
  }

  @override
  String get uiAdminUsersNone => '找不到符合的人';

  @override
  String get uiAdminUsersName => '名稱';

  @override
  String get uiAdminUsersNoName => '沒有填名稱';

  @override
  String get uiAdminUsersRole => '角色';

  @override
  String get uiAdminUsersGoogle => 'Google 帳號';

  @override
  String get uiAdminUsersApple => 'Apple 帳號';

  @override
  String get uiAdminUsersLinked => '已連結';

  @override
  String get uiAdminUsersNotLinked => '沒有連結';

  @override
  String get uiAdminUsersJoined => '加入日期';

  @override
  String get uiAdminUsersSelf => '這是你自己的帳號';

  @override
  String get uiAdminUsersOnlySuper =>
      '這是唯一的超級管理員，不能降級或刪除。先把另一個人改成超級管理員，才能改這一位。';

  @override
  String get uiAdminUsersChangeRole => '改角色';

  @override
  String get uiAdminUsersToUser => '改成一般使用者';

  @override
  String get uiAdminUsersToReadonly => '改成一般管理員';

  @override
  String get uiAdminUsersToSuper => '改成超級管理員';

  @override
  String get uiAdminUsersRemove => '刪除這個使用者';

  @override
  String get uiAdminUsersRemoveHint => '連同這個人的全部資料一起刪除，不能復原。';

  @override
  String get uiAdminUsersRemoveAsk => '刪除這個使用者？';

  @override
  String uiAdminUsersRoleAsk(Object from, Object to) {
    return '從$from改成$to，馬上生效。';
  }

  @override
  String get uiAdminUsersRaise => '提高權限前要先確認是你本人。';

  @override
  String get uiAdminUsersSelfRole => '這是你自己的帳號，改了以後可能不能自己改回來。';

  @override
  String get uiAdminUsersRemoveData => '帳戶、交易、投資、照片和設定全部刪除。';

  @override
  String get uiAdminUsersRemoveAccess => '這個人會馬上登出，API 金鑰與 AI 工具的連線也會失效。';

  @override
  String get uiAdminUsersRemoveShared => '他加入的共用帳本不受影響。他自己擁有的共用帳本要先移交，不然不能刪除。';

  @override
  String get uiAdminUsersSelfRemove => '這是你自己的帳號，刪除後你會馬上登出。';

  @override
  String get uiAdminUsersTypeEmail => '輸入這個人的信箱';

  @override
  String get uiAdminUsersBackupFirst => '想留一份的話，先下載整站備份。';

  @override
  String uiAdminUsersChanged(Object email) {
    return '已更新 $email 的角色';
  }

  @override
  String uiAdminUsersRemoved(Object email) {
    return '已刪除 $email';
  }

  @override
  String get uiAdminSignupTitle => '誰可以註冊';

  @override
  String get uiAdminSignupHint => '已經有帳號的人不受影響。';

  @override
  String get uiAdminSignupNow => '現在';

  @override
  String get uiAdminSignupNowOpen => '任何有 Google 帳號的人都能註冊。';

  @override
  String uiAdminSignupNowList(Object count) {
    return '只有名單上的 $count 個信箱或網域能註冊。';
  }

  @override
  String get uiAdminSignupNowClosed => '沒有開放，誰都不能註冊。';

  @override
  String get uiAdminSignupOpen => '開放註冊';

  @override
  String get uiAdminSignupOpenHint => '有填名單時以名單為準，這個開關不會用到。';

  @override
  String get uiAdminSignupEmails => '可以註冊的信箱';

  @override
  String get uiAdminSignupEmailsHint => '一行一個。整個網域寫 *@example.com。留空就是不限定名單。';

  @override
  String get uiAdminSignupNoList => '沒有名單';

  @override
  String uiAdminSignupWrongEmails(Object items) {
    return '看不懂 $items，改成 name@example.com 或 *@example.com。';
  }

  @override
  String get uiAdminSignupIpTitle => '管理員從哪裡進來';

  @override
  String get uiAdminSignupIpHint => '填了以後，只有這些網路位址打得開管理後台、下載和還原整站備份。';

  @override
  String get uiAdminSignupIps => '允許的網路位址';

  @override
  String get uiAdminSignupIpsHint => '一行一個完整的位址，不支援網段。留空就是哪裡都可以。';

  @override
  String get uiAdminSignupNoIps => '沒有限制';

  @override
  String uiAdminSignupYourIp(Object ip, Object time) {
    return '你上次以管理員登入的位址是 $ip（$time）。';
  }

  @override
  String uiAdminSignupWrongIps(Object items) {
    return '看不懂 $items，要寫完整的位址，例如 203.0.113.5。';
  }

  @override
  String get uiAdminSignupLockTitle => '存好後，你可能進不來';

  @override
  String get uiAdminSignupLockHint => '只有下面這些位址打得開管理後台。';

  @override
  String get uiAdminSignupLockAll => '所有管理員都受限制，其他人記帳不受影響。';

  @override
  String uiAdminSignupLockYou(Object ip) {
    return '名單裡沒有你上次登入的 $ip。';
  }

  @override
  String get uiAdminSignupLockUnknown => '查不到你現在的位址，不能確定你在不在名單裡。';

  @override
  String get uiAdminSignupLockFix => '進不來的話，要直接改資料庫才能解除。';

  @override
  String get uiAdminSignupLockGo => '還是要存';

  @override
  String get uiAdminLoginsEveryone => '所有人';

  @override
  String get uiAdminLoginsMine => '我自己';

  @override
  String get uiAdminLoginsTime => '時間';

  @override
  String get uiAdminLoginsPerson => '誰';

  @override
  String get uiAdminLoginsHow => '方式';

  @override
  String get uiAdminLoginsIp => '網路位址';

  @override
  String get uiAdminLoginsPlace => '國家';

  @override
  String get uiAdminLoginsDevice => '裝置';

  @override
  String get uiAdminLoginsAgent => '瀏覽器資訊';

  @override
  String get uiAdminLoginsResult => '結果';

  @override
  String get uiAdminLoginsOk => '成功';

  @override
  String get uiAdminLoginsFailed => '失敗';

  @override
  String get uiAdminLoginsOnlyFailed => '只看失敗';

  @override
  String get uiAdminLoginsNobody => '沒有對應的帳號';

  @override
  String get uiAdminLoginsNone => '沒有符合的登入紀錄';

  @override
  String uiAdminLoginsLimit(Object count) {
    return '只列出最近 $count 筆。';
  }

  @override
  String get uiAdminLoginsMethodPassword => '密碼（已停用）';

  @override
  String get uiAdminLoginsMethodApple => 'Apple';

  @override
  String get uiAdminLoginsMethodRecovery => '復原碼';

  @override
  String get uiAdminLoginsMethodOther => '其他';

  @override
  String get uiAdminLoginsReasonAccountDisabled => '帳號已停用';

  @override
  String get uiAdminLoginsReasonCredentialNotFound => '沒有登記過這把 Passkey';

  @override
  String get uiAdminLoginsReasonVerificationFailed => 'Passkey 沒有通過';

  @override
  String get uiAdminLoginsReasonTurnstileFailed => '沒有通過真人驗證';

  @override
  String get uiAdminLoginsReasonEmailUnverified => '信箱沒有驗證過';

  @override
  String get uiAdminLoginsReasonGoogleAccountMismatch => '信箱綁定的是另一個 Google 帳號';

  @override
  String get uiAdminLoginsReasonAccountMismatch => '確認身分時用的 Apple 帳號不同';

  @override
  String get uiAdminLoginsReasonAppleDuplicateLink => '這個 Apple 帳號已有另一筆綁定';

  @override
  String get uiAdminLoginsReasonAppleEmailUnverified => 'Apple 未提供已驗證的信箱';

  @override
  String get uiAdminLoginsReasonAppleExplicitLinkRequired =>
      '這個信箱已有帳號，請先在帳號設定綁定 Apple';

  @override
  String get uiAdminLoginsReasonOtherAccount => '確認身分時選了別的 Google 帳號';

  @override
  String get uiAdminLoginsReasonIntegrity => 'App 沒有通過檢查';

  @override
  String get uiAdminLoginsReasonBindingMismatch => '不是同一個瀏覽器送回來的';

  @override
  String get uiAdminLoginsReasonInvalidRedirectUri => 'Google 登入的網址沒有設定';

  @override
  String get uiAdminLoginsReasonEmailAlreadyRegistered => '信箱已經註冊過';

  @override
  String get uiAdminLoginsReasonInvalidIdentityToken => 'Apple 沒有通過驗證';

  @override
  String get uiAdminLoginsReasonUnknown => '沒有記下原因';

  @override
  String get uiAdminLoginsDeleteOne => '刪除這筆紀錄';

  @override
  String uiAdminLoginsDeleteAsk(Object count) {
    return '刪除 $count 筆登入紀錄？';
  }

  @override
  String uiAdminLoginsDeleteGo(Object count) {
    return '刪除 $count 筆';
  }

  @override
  String get uiAdminLoginsDeleteTrace => '操作紀錄會留下是誰刪的、刪了幾筆。';

  @override
  String get uiAdminLoginsDeleteKeep => '只刪紀錄，不會把人登出。';

  @override
  String uiAdminLoginsDeleted(Object count) {
    return '已刪除 $count 筆登入紀錄';
  }

  @override
  String get uiAdminEmailTitle => '用什麼寄信';

  @override
  String get uiAdminEmailHint => '先用主要的，寄不出去才換備援。';

  @override
  String get uiAdminEmailUnset => '還沒設定寄信服務。報表、帳本邀請和測試信都寄不出去。';

  @override
  String get uiAdminEmailPrimary => '主要';

  @override
  String get uiAdminEmailFallback => '備援';

  @override
  String get uiAdminEmailNoFallback => '主要的壞掉時就寄不出去';

  @override
  String get uiAdminEmailTest => '寄一封測試信給我';

  @override
  String get uiAdminEmailTestHint => '寄到你自己的信箱。';

  @override
  String get uiAdminEmailSending => '正在寄，最多可能要幾分鐘。';

  @override
  String uiAdminEmailSent(Object to, Object provider) {
    return '已經寄到 $to，用的是 $provider。沒看到的話，找一下垃圾信。';
  }

  @override
  String get uiAdminEmailHowTo =>
      '在主機的環境變數選好主要與備援（填 smtp 或 resend），再填那一種服務的帳號，然後重新啟動伺服器。';

  @override
  String get uiAdminPushTitle => '瀏覽器推播';

  @override
  String get uiAdminPushHint => '每個人要收哪些通知，在自己的「通知」設定裡選。';

  @override
  String get uiAdminPushBroken => '推播不能用。這台伺服器的金鑰和資料庫登記的不同，或還沒有金鑰。';

  @override
  String get uiAdminPushKey => '推播金鑰';

  @override
  String get uiAdminPushNoKey => '不能用';

  @override
  String get uiAdminPushKeyNote => '換掉金鑰，所有人都要重新打開通知。';

  @override
  String get uiAdminPushHowTo => '通常第一次啟動時會自動產生。同時執行好幾台伺服器時，每一台都要填相同的兩把金鑰。';

  @override
  String get uiAdminReportsList => '寄送排程';

  @override
  String get uiAdminReportsAdd => '新增報表寄送';

  @override
  String get uiAdminReportsAddHint => '從下一次到的時間開始寄。';

  @override
  String get uiAdminReportsNone => '還沒有寄送排程';

  @override
  String get uiAdminReportsNoneHint => '新增之後，會定期把收支報表寄到那個人的信箱。';

  @override
  String get uiAdminReportsNoMail => '還沒設定寄信服務，到時間也寄不出去。';

  @override
  String get uiAdminReportsTo => '寄給誰';

  @override
  String get uiAdminReportsState => '狀態';

  @override
  String get uiAdminReportsOn => '啟用中';

  @override
  String get uiAdminReportsPaused => '已暫停';

  @override
  String get uiAdminReportsOldChannel => '要改用 Email';

  @override
  String get uiAdminReportsLastAt => '上次寄送';

  @override
  String get uiAdminReportsLastResult => '上次結果';

  @override
  String get uiAdminReportsLastFailed => '上次沒有寄成功';

  @override
  String get uiAdminReportsNeverSent => '還沒寄過';

  @override
  String get uiAdminReportsGone => '已經刪除的使用者';

  @override
  String uiAdminReportsDaily(Object time) {
    return '每天 $time';
  }

  @override
  String uiAdminReportsWeekly(Object day, Object time) {
    return '每$day $time';
  }

  @override
  String uiAdminReportsMonthly(Object day, Object time) {
    return '每月 $day 日 $time';
  }

  @override
  String uiAdminReportsMonthEnd(Object time) {
    return '每月最後一天 $time';
  }

  @override
  String get uiAdminReportsOften => '多久一次';

  @override
  String get uiAdminReportsFreqDaily => '每天';

  @override
  String get uiAdminReportsFreqWeekly => '每週';

  @override
  String get uiAdminReportsFreqMonthly => '每月';

  @override
  String get uiAdminReportsWeekday => '星期幾';

  @override
  String get uiAdminReportsDay => '哪一天';

  @override
  String uiAdminReportsDayOf(Object day) {
    return '$day 日';
  }

  @override
  String get uiAdminReportsLastDay => '最後一天';

  @override
  String get uiAdminReportsTime => '幾點';

  @override
  String uiAdminReportsPreview(Object when) {
    return '$when 寄出。';
  }

  @override
  String uiAdminReportsTwin(Object when) {
    return '已經有一份一模一樣的（$when），不用再新增。';
  }

  @override
  String get uiAdminReportsZoneNote => '時間是收件人自己設定的時區。';

  @override
  String get uiAdminReportsMonthlyNote => '月報一個月只會寄一次，按「馬上寄」也算。時間是收件人自己設定的時區。';

  @override
  String get uiAdminReportsAdded => '已新增報表寄送';

  @override
  String get uiAdminReportsNowPaused => '已暫停寄送';

  @override
  String get uiAdminReportsNowOn => '已恢復寄送';

  @override
  String get uiAdminReportsNowEmail => '已改用 Email，按「恢復」就會開始寄';

  @override
  String get uiAdminReportsUseEmail => '改用 Email';

  @override
  String get uiAdminReportsSendNow => '馬上寄';

  @override
  String get uiAdminReportsDeleteAsk => '刪除這份報表寄送？';

  @override
  String get uiAdminReportsDeleteStop => '之後不會再寄給這個人。';

  @override
  String get uiAdminReportsDeleteKeep => '帳目和已經寄出的信不受影響。';

  @override
  String get uiAdminReportsDeleteGo => '刪除';

  @override
  String get uiAdminReportsDeleted => '已刪除報表寄送';

  @override
  String uiAdminReportsResultSent(Object email, Object detail) {
    return '已寄給 $email：$detail';
  }

  @override
  String uiAdminReportsResultPartly(Object detail) {
    return '只寄成功一部分：$detail';
  }

  @override
  String uiAdminReportsResultFailed(Object detail) {
    return '沒有寄成功：$detail';
  }

  @override
  String get uiAdminReportsResultSending => '這一份正在寄，等一下再看結果。';

  @override
  String get uiAdminReportsResultMissing => '這份排程已經不在了。';

  @override
  String get uiAdminReportsResultDisabled => '這份排程已經暫停。';

  @override
  String uiAdminReportsResultSkipped(Object detail) {
    return '這次沒有寄：$detail';
  }

  @override
  String get uiAdminStocksTitle => '自動更新';

  @override
  String get uiAdminStocksHint => '台股開盤時（台北時間週一到週五 9 點到 14 點）更新所有人的持股現價。';

  @override
  String get uiAdminStocksOn => '自動更新股價';

  @override
  String get uiAdminStocksOnHint => '關掉後，現價只會在有人手動更新時改變。';

  @override
  String get uiAdminStocksEvery => '多久更新一次';

  @override
  String get uiAdminStocksEveryHint => '1 到 1440 分鐘。';

  @override
  String get uiAdminStocksMinutes => '分鐘';

  @override
  String get uiAdminStocksWrong => '填 1 到 1440 的整數。';

  @override
  String get uiAdminStocksLast => '上次更新';

  @override
  String get uiAdminStocksNowHint => '不管現在有沒有開盤，馬上更新所有人的持股。';

  @override
  String get uiAdminStocksLastAt => '時間';

  @override
  String get uiAdminStocksLastResult => '結果';

  @override
  String get uiAdminStocksNever => '還沒更新過';

  @override
  String get uiAdminStocksNow => '現在更新';

  @override
  String get uiAdminStocksWorking => '正在更新，可以先離開這一頁。';

  @override
  String get uiAdminStocksRunning => '已經有一次更新在進行，等它做完。';

  @override
  String get uiAdminStocksFailed => '沒有更新成功，持股還是之前的價格。';

  @override
  String get uiAdminStocksNothing => '沒有人有持股，不用更新。';

  @override
  String uiAdminStocksDone(Object updated, Object rows) {
    return '更新了 $updated 檔，共 $rows 筆持股。';
  }

  @override
  String uiAdminStocksPartly(Object total, Object updated, Object failed) {
    return '$total 檔裡更新了 $updated 檔，$failed 檔沒有抓到，維持之前的價格。';
  }

  @override
  String get uiAdminAiTitle => '辨識服務';

  @override
  String get uiAdminAiHint => '使用和 OpenAI 相容的服務。只會送出篩選過、遮掉卡號的通知文字。';

  @override
  String get uiAdminAiOpen => '開放 iPhone 使用';

  @override
  String get uiAdminAiOpenHint => '每個人還要自己同意才會開始用。';

  @override
  String get uiAdminAiEndpoint => '服務網址';

  @override
  String get uiAdminAiEndpointHint => '要用 https 開頭的公開網址。換網址時，金鑰要重新輸入。';

  @override
  String get uiAdminAiModel => '模型名稱';

  @override
  String get uiAdminAiKey => 'API 金鑰';

  @override
  String get uiAdminAiKeySet => '已設定，不會顯示內容。留空就繼續用現在的。';

  @override
  String get uiAdminAiKeyUnset => '還沒設定。';

  @override
  String get uiAdminAiRemoveKey => '移除現在的金鑰';

  @override
  String get uiAdminAiRemoveKeyHint => '存好後就不能辨識，也會停止開放。';

  @override
  String get uiAdminAiCannotStore => '這台伺服器還不能保存金鑰，要先在主機上設定。';

  @override
  String get uiAdminAiConflict => '剛剛有人先改過了，還沒有存。看看下面現在的內容；要用你的內容蓋過去，就再存一次。';

  @override
  String get uiAdminAiTheirs => '現在存的內容';

  @override
  String get uiAdminAiTest => '測試連線';

  @override
  String get uiAdminAiTestHint => '測試會送出一則假的消費通知，用的是已經存好的設定。';

  @override
  String get uiAdminAiTested => '連線成功，範例通知辨識正確。';

  @override
  String get uiAdminAiHowTo => '在主機的環境變數設定一組加密用的金鑰，重新啟動後就能在這裡保存 API 金鑰。';

  @override
  String get uiAdminPhotosTitle => '新照片放哪裡';

  @override
  String get uiAdminPhotosHint => '只影響之後上傳的照片，已經有的留在原本的地方。';

  @override
  String get uiAdminPhotosPlace => '存放位置';

  @override
  String get uiAdminPhotosPlaceHint => '套用到所有人。';

  @override
  String get uiAdminPhotosDefault => '預設（這台主機）';

  @override
  String get uiAdminPhotosHere => '這台主機';

  @override
  String get uiAdminPhotosCloud => 'S3 雲端';

  @override
  String get uiAdminPhotosNoCloud => '還沒設定 S3 的位置，照片會先存在這台主機。';

  @override
  String get uiAdminPhotosMax => '一張最大';

  @override
  String get uiAdminPhotosMaxHint => '留空是 10 MiB。';

  @override
  String get uiAdminPhotosDefaultMax => '10 MiB（預設）';

  @override
  String get uiAdminPhotosWrongMax => '填大於 0 的數字。';

  @override
  String get uiAdminPhotosLock => '照片加密';

  @override
  String get uiAdminPhotosLockHint => '加密之後，就算檔案被拿走也打不開。';

  @override
  String get uiAdminPhotosLockKey => '照片金鑰';

  @override
  String get uiAdminPhotosLockNew => '新上傳的照片會自動加密。';

  @override
  String get uiAdminPhotosLockNone => '照片沒有加密。';

  @override
  String get uiAdminPhotosEncrypt => '加密以前的照片';

  @override
  String get uiAdminPhotosEncryptHint => '把還沒加密的照片都加密，已經加密的會跳過。';

  @override
  String get uiAdminPhotosWorking => '正在處理，可能要幾分鐘。離開這一頁也會繼續做完。';

  @override
  String get uiAdminPhotosEncryptAsk => '加密以前的照片？';

  @override
  String get uiAdminPhotosEncryptWhat => '主機和雲端上還沒加密的照片都會加密。';

  @override
  String get uiAdminPhotosOverwrite => '直接蓋掉原本的檔案，不能再變回沒有加密。';

  @override
  String get uiAdminPhotosKeepKey => '照片金鑰要另外收好。弄丟的話，所有照片都打不開。';

  @override
  String get uiAdminPhotosLeave => '處理期間不能備份或還原資料庫。';

  @override
  String uiAdminPhotosEncryptDone(
    Object scanned,
    Object encrypted,
    Object already,
  ) {
    return '看了 $scanned 張，加密了 $encrypted 張，$already 張本來就有加密。';
  }

  @override
  String uiAdminPhotosEncryptPartly(
    Object scanned,
    Object encrypted,
    Object already,
    Object failed,
  ) {
    return '看了 $scanned 張，加密了 $encrypted 張，$already 張本來就有加密，$failed 張沒有成功。沒成功的還是原本的樣子。';
  }

  @override
  String get uiAdminPhotosHowTo =>
      '用下面的指令產生一組金鑰，填進主機的環境變數，再重新啟動。金鑰要另外備份，弄丟就打不開照片。';

  @override
  String get uiAdminPhotosCompressTitle => '壓縮雲端上的照片';

  @override
  String get uiAdminPhotosCompressHint => '把以前的大照片縮小，節省雲端空間。縮小後不能變回原本的清晰度。';

  @override
  String get uiAdminPhotosCompress => '壓縮照片';

  @override
  String get uiAdminPhotosCompressAsk => '壓縮雲端上的照片？';

  @override
  String get uiAdminPhotosCompressWhat => '最長的一邊縮到 1,600 點，再重新存成 JPEG。';

  @override
  String get uiAdminPhotosCompressLoss => '直接蓋掉原本的檔案，不能復原。';

  @override
  String get uiAdminPhotosCompressAll => '所有人放在雲端、還沒壓縮過的照片都會處理。';

  @override
  String uiAdminPhotosCompressDone(
    Object scanned,
    Object done,
    Object skipped,
    Object size,
  ) {
    return '看了 $scanned 張，壓縮了 $done 張，略過 $skipped 張，省下 $size。';
  }

  @override
  String uiAdminPhotosCompressPartly(
    Object scanned,
    Object done,
    Object skipped,
    Object failed,
    Object size,
  ) {
    return '看了 $scanned 張，壓縮了 $done 張，略過 $skipped 張，$failed 張沒有成功，省下 $size。';
  }

  @override
  String get uiAdminBackupAuto => '自動備份';

  @override
  String get uiAdminBackupAutoHint => '用 Restic 定時把資料庫和照片加密，存到 MEGA S4。';

  @override
  String get uiAdminBackupAutoHidden => '自動備份的狀態只有超級管理員看得到。';

  @override
  String get uiAdminBackupAutoOff => '已設定，但沒有打開';

  @override
  String uiAdminBackupFailed(Object time) {
    return '$time 那次備份失敗。';
  }

  @override
  String get uiAdminBackupState => '現在';

  @override
  String uiAdminBackupEvery(Object hours) {
    return '每 $hours 小時一次';
  }

  @override
  String get uiAdminBackupKeep => '保留';

  @override
  String uiAdminBackupKeepValue(Object days, Object count) {
    return '$days 天，至少 $count 份';
  }

  @override
  String get uiAdminBackupSecrets => '備份裡的密鑰';

  @override
  String get uiAdminBackupSealed => '之後的備份會上鎖，要用離線保存的私鑰才打得開';

  @override
  String get uiAdminBackupUnsealed => '不會另外上鎖，知道備份密語就看得到';

  @override
  String get uiAdminBackupManual => '自己下載或上傳';

  @override
  String get uiAdminBackupManualHint => '把整個資料庫加密成一個檔案，自己收好，或上傳到 MEGA S4。';

  @override
  String get uiAdminBackupLastManual => '最近一次';

  @override
  String get uiAdminBackupNeverManual => '沒有紀錄';

  @override
  String get uiAdminBackupByMega => '上傳到 MEGA S4';

  @override
  String get uiAdminBackupByDownload => '下載';

  @override
  String get uiAdminAuditWho => '誰';

  @override
  String get uiAdminAuditKind => '哪一類';

  @override
  String get uiAdminAuditAnyKind => '全部動作';

  @override
  String get uiAdminAuditNone => '沒有符合的操作紀錄';

  @override
  String get uiAdminAuditGone => '已經刪除的使用者';

  @override
  String get uiAdminAuditSystem => '系統';

  @override
  String get uiAdminAuditPages => '換頁';

  @override
  String get uiAdminAuditNewer => '比較新的';

  @override
  String get uiAdminAuditOlder => '比較舊的';

  @override
  String uiAdminAuditPage(Object page, Object pages) {
    return '第 $page 頁，共 $pages 頁';
  }

  @override
  String uiAdminAuditExportAll(Object count) {
    return '匯出全部 $count 筆';
  }

  @override
  String uiAdminAuditExportSome(Object count) {
    return '匯出符合的 $count 筆';
  }

  @override
  String get uiAdminAuditExported => '已下載操作紀錄';

  @override
  String get uiAdminAuditGroupsPeople => '帳號與權限';

  @override
  String get uiAdminAuditGroupsSettings => '設定';

  @override
  String get uiAdminAuditGroupsBackup => '備份與還原';

  @override
  String get uiAdminAuditGroupsSecurity => '金鑰與憑證';

  @override
  String get uiAdminAuditGroupsPurge => '刪除紀錄';

  @override
  String get uiAdminAuditKeep => '保留多久';

  @override
  String get uiAdminAuditKeepHint => '超過時間的紀錄每天會自動清掉。';

  @override
  String get uiAdminAuditKeepFor => '保留時間';

  @override
  String uiAdminAuditDays(Object days) {
    return '$days 天';
  }

  @override
  String get uiAdminAuditForever => '一直保留';

  @override
  String get uiAdminAuditPurge => '清除過期的紀錄';

  @override
  String uiAdminAuditPurgeHint(Object days) {
    return '不等每天的自動清理，現在就刪掉超過 $days 天的。';
  }

  @override
  String get uiAdminAuditPurgeForever => '設定成一直保留，沒有過期的紀錄可以清除。';

  @override
  String get uiAdminAuditPurgeUnsaved => '先把保留時間存好，才能清除。';

  @override
  String get uiAdminAuditPurgeAsk => '清除過期的操作紀錄？';

  @override
  String uiAdminAuditPurgeWhat(Object days) {
    return '刪掉超過 $days 天的操作紀錄。';
  }

  @override
  String get uiAdminAuditPurgeSafe => '保留時間以內的不會動到。';

  @override
  String get uiAdminAuditPurgeTrace => '這次清除也會留下一筆紀錄。';

  @override
  String uiAdminAuditPurged(Object count, Object time) {
    return '已刪除 $count 筆 $time 以前的紀錄。';
  }

  @override
  String uiAdminAuditPurgedNone(Object count) {
    return '已刪除 $count 筆。';
  }

  @override
  String uiAdminAuditPurgeChanged(Object keep) {
    return '保留時間剛剛改成「$keep」，所以還沒有清除。先關掉，看過新的保留時間再決定。';
  }

  @override
  String get uiAdminAuditResultsSuccess => '成功';

  @override
  String get uiAdminAuditResultsFailed => '失敗';

  @override
  String get uiAdminAuditResultsRolledBack => '失敗，已復原';

  @override
  String get uiAdminAuditResultsFailure => '失敗';

  @override
  String get uiAdminAuditResultsCancelled => '已取消';

  @override
  String get uiAdminAuditRolesUser => '一般使用者';

  @override
  String get uiAdminAuditRolesReadonly => '一般管理員';

  @override
  String get uiAdminAuditRolesSuper => '超級管理員';

  @override
  String get uiAdminAuditRolesSuperAdmin => '超級管理員';

  @override
  String get uiAdminAuditRolesAdmin => '管理員';

  @override
  String get uiAdminAuditRolesSystem => '系統';

  @override
  String get uiAdminAuditFieldsPublicRegistration => '開放註冊';

  @override
  String get uiAdminAuditFieldsAllowedRegistrationEmails => '註冊名單';

  @override
  String get uiAdminAuditFieldsAdminIpAllowlist => '管理員位址';

  @override
  String get uiAdminAuditFieldsRouteAuditMode => '稽核模式';

  @override
  String get uiAdminAuditFieldsTransactionPhotoStorage => '照片位置';

  @override
  String get uiAdminAuditFieldsTransactionPhotoMaxBytes => '照片大小';

  @override
  String get uiAdminAuditFieldsStockAutoUpdateEnabled => '股價自動更新';

  @override
  String get uiAdminAuditFieldsStockAutoUpdateIntervalMin => '股價更新間隔';

  @override
  String get uiAdminAuditFieldsExpectedInstanceCount => '副本數';

  @override
  String get uiAdminAuditFieldsBackupConfirmation => '備份確認';

  @override
  String get uiAdminAuditFieldsScheduleSettings => '輪替排程';

  @override
  String get uiAdminAuditFieldsResumed => '恢復';

  @override
  String get uiAdminAuditFieldsPaused => '暫停';

  @override
  String get uiAdminAuditMetaTargetEmail => '對象';

  @override
  String get uiAdminAuditMetaTargetUserId => '對象編號';

  @override
  String get uiAdminAuditMetaWasAdmin => '原本是管理員';

  @override
  String get uiAdminAuditMetaIsAdmin => '現在是管理員';

  @override
  String get uiAdminAuditMetaOldRole => '原本的角色';

  @override
  String get uiAdminAuditMetaNewRole => '新的角色';

  @override
  String get uiAdminAuditMetaChangedFields => '改了';

  @override
  String get uiAdminAuditMetaSetting => '設定';

  @override
  String get uiAdminAuditMetaCertType => '憑證種類';

  @override
  String get uiAdminAuditMetaDeletedCount => '刪除筆數';

  @override
  String get uiAdminAuditMetaRequestedCount => '選了幾筆';

  @override
  String get uiAdminAuditMetaScope => '範圍';

  @override
  String get uiAdminAuditMetaLogId => '紀錄編號';

  @override
  String get uiAdminAuditMetaSelf => '改自己的';

  @override
  String get uiAdminAuditMetaFilename => '檔名';

  @override
  String get uiAdminAuditMetaFormat => '格式';

  @override
  String get uiAdminAuditMetaRows => '筆數';

  @override
  String get uiAdminAuditMetaImported => '匯入';

  @override
  String get uiAdminAuditMetaSkipped => '略過';

  @override
  String get uiAdminAuditMetaErrors => '失敗';

  @override
  String get uiAdminAuditMetaWarnings => '提醒';

  @override
  String get uiAdminAuditMetaByteSize => '位元組';

  @override
  String get uiAdminAuditMetaTransactionSummary => '交易';

  @override
  String get uiAdminAuditMetaMcpCredentialId => '連線編號';

  @override
  String get uiAdminAuditMetaMcpCredentialName => '連線名稱';

  @override
  String get uiAdminAuditMetaRetentionDays => '保留天數';

  @override
  String get uiAdminAuditMetaCutoff => '刪到';

  @override
  String get uiAdminAuditMetaFailureReason => '原因';

  @override
  String get uiAdminAuditMetaFailureStage => '停在';

  @override
  String get uiAdminAuditMetaBeforeRestorePath => '還原前的副本';

  @override
  String get uiAdminAuditMetaBucket => '儲存空間';

  @override
  String get uiAdminAuditMetaObjectKey => '檔案';

  @override
  String get uiAdminAuditMetaEndpoint => '位置';

  @override
  String get uiAdminAuditMetaRegion => '地區';

  @override
  String get uiAdminAuditMetaStorage => '存放';

  @override
  String get uiAdminAuditMetaPurpose => '用途';

  @override
  String get uiAdminAuditMetaRotationId => '輪替編號';

  @override
  String get uiAdminAuditMetaErrorCode => '錯誤代碼';

  @override
  String get uiAdminAuditMetaEnabled => '啟用';

  @override
  String get uiAdminAuditMetaIntervalHours => '每幾小時';

  @override
  String get uiAdminAuditMetaMinimumSnapshots => '最少份數';

  @override
  String get uiAdminAuditMetaDateFrom => '從';

  @override
  String get uiAdminAuditMetaDateTo => '到';

  @override
  String get uiAdminAuditMetaApiTokenName => 'API 金鑰';

  @override
  String get uiAdminAuditMetaApiTokenScopes => '權限';

  @override
  String get uiAdminAuditMetaWebhookUrl => '網址';

  @override
  String get uiAdminAuditMetaWebhookEvents => '事件';

  @override
  String get uiAdminAuditMetaProvider => '服務';

  @override
  String get uiAdminAuditMetaStatus => '狀態';

  @override
  String get uiAdminAuditMetaSource => '來源';

  @override
  String get uiAdminAuditMetaPath => '頁面';

  @override
  String get uiAdminAuditMetaRecoveryCodeCount => '復原碼數';

  @override
  String get uiAdminAuditMetaRemovedPasskeyCount => '移除的 Passkey';

  @override
  String get uiAdminAuditMetaRevokedSessionCount => '登出的裝置';

  @override
  String get uiAdminAuditMetaRevokedApiTokenCount => '撤銷的 API 金鑰';

  @override
  String get uiAdminAuditMetaRevokedAiConnectionCount => '中斷的 AI 工具';

  @override
  String get uiAdminAuditMetaUnlinkedGoogle => '解除 Google';

  @override
  String get uiAdminAuditMetaUnlinkedApple => '解除 Apple';

  @override
  String get uiAdminAuditMetaDisabledWebhookCount => '停用的 Webhook';

  @override
  String get uiAdminAuditMetaRemovedPushSubscriptionCount => '移除的推播';

  @override
  String get uiAdminAuditMetaLedgerName => '帳本';

  @override
  String get uiAdminAuditMetaLedgerId => '帳本編號';

  @override
  String get uiAdminAuditMetaTransactionId => '交易編號';

  @override
  String get uiAdminAuditMetaLinkedTransactionId => '另一邊的交易編號';

  @override
  String get uiAdminAuditMetaAttachmentId => '照片編號';

  @override
  String get uiAdminAuditMetaMimeType => '檔案種類';

  @override
  String get uiAdminAuditMetaRepaymentSummaryId => '還款編號';

  @override
  String get uiAdminAuditMetaApiTokenId => 'API 金鑰編號';

  @override
  String get uiAdminAuditMetaWebhookSubscriptionId => 'Webhook 編號';

  @override
  String get uiAdminAuditMetaWebhookDeliveryId => '通知編號';

  @override
  String get uiAdminAuditMetaWebhookEventType => '通知的事件';

  @override
  String get uiAdminAuditMetaWebhookStatus => '通知結果';

  @override
  String get uiAdminAuditMetaReconciliationSessionId => '對帳編號';

  @override
  String get uiAdminAuditMetaReconciliationProfileId => '對帳設定編號';

  @override
  String get uiAdminAuditMetaSourceFormat => '檔案格式';

  @override
  String get uiAdminAuditMetaSourceKind => '對帳單種類';

  @override
  String get uiAdminAuditMetaStatementTotal => '對帳單筆數';

  @override
  String get uiAdminAuditMetaLedgerTotal => '帳上筆數';

  @override
  String get uiAdminAuditMetaMatched => '對上的筆數';

  @override
  String get uiAdminAuditMetaLedgerOnly => '只在帳上';

  @override
  String get uiAdminAuditMetaStatementOnly => '只在對帳單';

  @override
  String get uiAdminAuditMetaAmountMismatch => '金額不同';

  @override
  String get uiAdminAuditMetaReason => '原因代碼';

  @override
  String get uiAdminAuditMetaFields => '改了哪些欄位';

  @override
  String get uiAdminAuditMetaRunId => '備份編號';

  @override
  String get uiAdminAuditMetaBackupPath => '備份檔位置';

  @override
  String get uiAdminAuditMetaUnknownColumns => '看不懂的欄位';

  @override
  String get uiAdminAuditMetaFilterParams => '篩選條件';

  @override
  String get uiAdminAuditMetaNormalizedPath => '整理後的頁面';

  @override
  String get uiAdminAuditMetaNext => '要去的頁面';

  @override
  String get uiAdminAuditMetaRawUrl => '原本的網址';

  @override
  String get uiAdminAuditMetaPattern => '符合的規則';

  @override
  String get uiAdminAuditActionsExportAccounts => '匯出帳戶';

  @override
  String get uiAdminAuditActionsImportAccounts => '匯入帳戶';

  @override
  String get uiAdminAuditActionsExportCategories => '匯出分類';

  @override
  String get uiAdminAuditActionsImportCategories => '匯入分類';

  @override
  String get uiAdminAuditActionsExportTransactions => '匯出交易';

  @override
  String get uiAdminAuditActionsImportTransactions => '匯入交易';

  @override
  String get uiAdminAuditActionsExportReports => '匯出報表';

  @override
  String get uiAdminAuditActionsExportStockTransactions => '匯出股票交易';

  @override
  String get uiAdminAuditActionsImportStockTransactions => '匯入股票交易';

  @override
  String get uiAdminAuditActionsExportStockDividends => '匯出股利';

  @override
  String get uiAdminAuditActionsImportStockDividends => '匯入股利';

  @override
  String get uiAdminAuditActionsExportStockPerformance => '匯出投資績效';

  @override
  String get uiAdminAuditActionsExportDataBundle => '下載個人完整備份';

  @override
  String get uiAdminAuditActionsRestoreDataBundle => '還原個人完整備份';

  @override
  String get uiAdminAuditActionsDownloadBackup => '下載整站備份';

  @override
  String get uiAdminAuditActionsRestoreBackup => '還原整站備份';

  @override
  String get uiAdminAuditActionsRestoreFailed => '還原整站備份失敗';

  @override
  String get uiAdminAuditActionsMegaS4Backup => '上傳備份到 MEGA S4';

  @override
  String get uiAdminAuditActionsMegaS4ConfigUpdate => '改雲端備份位置';

  @override
  String get uiAdminAuditActionsResticBackupRequested => '開始自動備份';

  @override
  String get uiAdminAuditActionsResticBackupSettingsUpdate => '改自動備份條件';

  @override
  String get uiAdminAuditActionsUserTimezoneUpdate => '改時區';

  @override
  String get uiAdminAuditActionsAdminUserCreate => '新增使用者';

  @override
  String get uiAdminAuditActionsAdminUserRoleChange => '改使用者角色';

  @override
  String get uiAdminAuditActionsAdminUserDelete => '刪除使用者';

  @override
  String get uiAdminAuditActionsAdminUserPasswordReset => '重設密碼';

  @override
  String get uiAdminAuditActionsAdminSystemSettingsUpdate => '改系統設定';

  @override
  String get uiAdminAuditActionsAdminNotificationAiUpdate => '改通知辨識設定';

  @override
  String get uiAdminAuditActionsAdminAuditPurge => '清除操作紀錄';

  @override
  String get uiAdminAuditActionsAdminAuditRetentionUpdate => '改紀錄保留時間';

  @override
  String get uiAdminAuditActionsAdminLoginAuditDelete => '刪除登入紀錄';

  @override
  String get uiAdminAuditActionsAdminLoginAuditBatchDelete => '刪除多筆登入紀錄';

  @override
  String get uiAdminAuditActionsAdminCertDeploy => '更新網站憑證';

  @override
  String get uiAdminAuditActionsAdminCertDelete => '刪除網站憑證';

  @override
  String get uiAdminAuditActionsAdminServerTimeUpdate => '清除校時結果';

  @override
  String get uiAdminAuditActionsAdminKeyringRotationSettingsUpdate => '改金鑰輪替設定';

  @override
  String get uiAdminAuditActionsAdminKeyringRotationPause => '暫停金鑰輪替';

  @override
  String get uiAdminAuditActionsAdminKeyringRotationResume => '恢復金鑰輪替';

  @override
  String get uiAdminAuditActionsKeyringRotationCompleted => '金鑰輪替完成';

  @override
  String get uiAdminAuditActionsKeyringRotationPaused => '金鑰輪替停止';

  @override
  String get uiAdminAuditActionsCompressTransactionPhotos => '壓縮照片';

  @override
  String get uiAdminAuditActionsEncryptTransactionPhotos => '加密照片';

  @override
  String get uiAdminAuditActionsUploadTransactionPhoto => '上傳照片';

  @override
  String get uiAdminAuditActionsDeleteTransactionPhoto => '刪除照片';

  @override
  String get uiAdminAuditActionsReceiptOcr => '辨識收據';

  @override
  String get uiAdminAuditActionsAccountSelfDelete => '刪除自己的帳號';

  @override
  String get uiAdminAuditActionsAccountPasswordChange => '改密碼';

  @override
  String get uiAdminAuditActionsRecoverySessionStart => '開始用復原碼';

  @override
  String get uiAdminAuditActionsRecoveryComplete => '用復原碼救回帳號';

  @override
  String get uiAdminAuditActionsApiTokenCreate => '新增 API 金鑰';

  @override
  String get uiAdminAuditActionsApiTokenRevoke => '撤銷 API 金鑰';

  @override
  String get uiAdminAuditActionsWebhookSubscriptionCreate => '新增 Webhook';

  @override
  String get uiAdminAuditActionsWebhookSubscriptionUpdate => '改 Webhook';

  @override
  String get uiAdminAuditActionsWebhookSubscriptionDelete => '刪除 Webhook';

  @override
  String get uiAdminAuditActionsMcpQuery => 'AI 工具查詢資料';

  @override
  String get uiAdminAuditActionsMcpCreateTransaction => 'AI 工具記一筆';

  @override
  String get uiAdminAuditActionsMcpUpdateTransactionNote => 'AI 工具改備註';

  @override
  String get uiAdminAuditActionsMcpCreateCreditCardRepayment => 'AI 工具記還款';

  @override
  String get uiAdminAuditActionsRestoreAiCreatedTransaction => '復原 AI 記的交易';

  @override
  String get uiAdminAuditActionsRestoreAiModifiedNote => '復原 AI 改的備註';

  @override
  String get uiAdminAuditActionsImportReconciliation => '匯入對帳檔';

  @override
  String get uiAdminAuditActionsDeleteReconciliationProfile => '刪除對帳設定';

  @override
  String get uiAdminAuditActionsRecurringGenerated => '固定收支入帳';

  @override
  String get uiAdminAuditActionsStockRecurringGenerated => '定期定額入帳';

  @override
  String get uiAdminAuditActionsDeniedReadOnly => '唯讀被拒絕';

  @override
  String get uiAdminAuditActionsInvitationAccepted => '接受帳本邀請';

  @override
  String get uiAdminAuditActionsInvitationRevoked => '收回帳本邀請';

  @override
  String get uiAdminAuditActionsLedgerCreated => '建立共用帳本';

  @override
  String get uiAdminAuditActionsLedgerOwnershipTransferred => '移交帳本';

  @override
  String get uiAdminAuditActionsApiTokenUpdate => '改 API 金鑰';

  @override
  String get uiAdminAuditActionsMcpConnectionUpdate => '改 AI 工具連線';

  @override
  String get uiAdminAuditActionsMcpCredentialUpdate => '改 AI 工具憑證';

  @override
  String get uiAdminAuditActionsRecoveryCodesGenerate => '產生復原碼';

  @override
  String get uiAdminAuditActionsRecoveryCodesRegenerate => '換一批復原碼';

  @override
  String get uiAdminAuditActionsSetupChallenge => '開始首次設定';

  @override
  String get uiAdminAuditActionsSetupComplete => '完成首次設定';

  @override
  String get uiAdminAuditActionsLedgerDelete => '刪除共用帳本';

  @override
  String get uiAdminKeysNow => '三把金鑰';

  @override
  String get uiAdminKeysNowHint => '換金鑰不會把人登出，也不會改到帳目。舊的金鑰會留著，以前的備份才打得開。';

  @override
  String get uiAdminKeysOff => '這台伺服器還沒啟用金鑰輪替，現在用的是固定的金鑰。功能都正常，只是不能自動換。';

  @override
  String get uiAdminKeysHowTo =>
      '要先備份，再照說明文件的順序設定，順序錯了會讀不到資料。文件在 docs/key-rotation-runbooks.md。';

  @override
  String get uiAdminKeysPurposeJwt => '登入';

  @override
  String get uiAdminKeysPurposeApiToken => 'API 金鑰與 Webhook';

  @override
  String get uiAdminKeysPurposePhoto => '照片';

  @override
  String get uiAdminKeysAboutJwt => '證明這個人已經登入。';

  @override
  String get uiAdminKeysAboutApiToken => '保護每個人建立的 API 金鑰與 Webhook。';

  @override
  String get uiAdminKeysAboutPhoto => '保護每張照片的加密金鑰。';

  @override
  String uiAdminKeysPlan(Object days, Object date) {
    return '每 $days 天自動換，下次是 $date';
  }

  @override
  String uiAdminKeysPlanPaused(Object days) {
    return '每 $days 天自動換，已暫停';
  }

  @override
  String get uiAdminKeysNoPlan => '沒有自動換';

  @override
  String uiAdminKeysCurrent(Object kid, Object date) {
    return '現在用的是 $kid，$date 建立';
  }

  @override
  String get uiAdminKeysNoKey => '還沒有金鑰';

  @override
  String uiAdminKeysSteps(Object name) {
    return '「$name」輪替的進度';
  }

  @override
  String get uiAdminKeysStepDone => '，已完成';

  @override
  String get uiAdminKeysStepMade => '備好新金鑰';

  @override
  String get uiAdminKeysStepChecked => '確認讀得到';

  @override
  String get uiAdminKeysStepReencrypt => '換上並重新加密';

  @override
  String get uiAdminKeysStepFinish => '完成';

  @override
  String uiAdminKeysWaiting(Object ready, Object expected) {
    return '等每一台伺服器確認讀得到新金鑰，$ready/$expected 台好了。全部通過以前，用的還是舊金鑰。';
  }

  @override
  String uiAdminKeysWorking(Object count) {
    return '已經重新加密 $count 筆，會自己做完。';
  }

  @override
  String uiAdminKeysStopped(Object count, Object time) {
    return '停在這一步，已經重新加密 $count 筆。$time 之後沒有再動。';
  }

  @override
  String get uiAdminKeysStoppedEarly => '停在這一步，還沒有換，用的還是舊金鑰。';

  @override
  String uiAdminKeysReadyFailed(Object count) {
    return '$count 台讀不到。';
  }

  @override
  String uiAdminKeysResumed(Object name) {
    return '「$name」已恢復';
  }

  @override
  String uiAdminKeysPausedDone(Object name) {
    return '「$name」已暫停';
  }

  @override
  String uiAdminKeysPauseAsk(Object name) {
    return '暫停「$name」的輪替？';
  }

  @override
  String get uiAdminKeysPauseHint => '隨時可以再恢復。';

  @override
  String get uiAdminKeysPauseBatch => '正在處理的這一批會做完，然後停在這一步。';

  @override
  String get uiAdminKeysPausePlan => '時間到了也不會開始，等你按「恢復」。';

  @override
  String get uiAdminKeysPauseSafe => '暫停期間，新舊金鑰都讀得到，登入和資料不受影響。';

  @override
  String get uiAdminKeysReplicas => '執行中的伺服器';

  @override
  String get uiAdminKeysReplicasHint => '同時執行好幾台時，要每一台都讀得到新金鑰才會換。';

  @override
  String get uiAdminKeysOnline => '在線';

  @override
  String uiAdminKeysOnlineOf(Object online, Object expected) {
    return '$online 台，應該有 $expected 台';
  }

  @override
  String uiAdminKeysFew(Object online, Object expected) {
    return '只看到 $online 台，設定是 $expected 台。到齊以前不會換金鑰。';
  }

  @override
  String uiAdminKeysReplica(Object id) {
    return '伺服器 $id';
  }

  @override
  String get uiAdminKeysReady => '正常';

  @override
  String get uiAdminKeysNotReady => '讀不到金鑰';

  @override
  String get uiAdminKeysLost => '沒有回應';

  @override
  String uiAdminKeysSeen(Object time) {
    return '$time 回報';
  }

  @override
  String get uiAdminKeysBackup => '備份確認';

  @override
  String uiAdminKeysBackupDone(Object time) {
    return '管理員 $time 確認過備份可以用';
  }

  @override
  String get uiAdminKeysBackupNot => '還沒有人確認過';

  @override
  String get uiAdminKeysSettings => '自動輪替設定';

  @override
  String get uiAdminKeysSettingsHint => '時間到了會自己開始，做完再排下一次。';

  @override
  String get uiAdminKeysSettingsOff => '啟用金鑰輪替以後，才能在這裡設定。';

  @override
  String uiAdminKeysAuto(Object name) {
    return '自動換「$name」';
  }

  @override
  String uiAdminKeysDays(Object name) {
    return '「$name」多久換一次';
  }

  @override
  String get uiAdminKeysDay => '天';

  @override
  String get uiAdminKeysWrongDays => '填 1 到 3650 的整數。';

  @override
  String get uiAdminKeysExpected => '應該有幾台伺服器';

  @override
  String get uiAdminKeysExpectedHint => '會處理使用者請求的都要算。沒有到齊就不會換。';

  @override
  String get uiAdminKeysWrongInstances => '填 1 到 100 的整數。';

  @override
  String get uiAdminKeysConfirmBackup => '我確認資料庫備份已經設定好，而且試過可以還原';

  @override
  String get uiAdminKeysConfirmBackupHint => '系統不會替你檢查外面的備份。換金鑰途中出事時，只能靠備份救回來。';

  @override
  String get uiAdminKeysOpenAsk => '打開自動輪替？';

  @override
  String get uiAdminKeysOpenHint => '時間到了會自己開始，不會再問一次。';

  @override
  String get uiAdminKeysOpenGo => '打開';

  @override
  String uiAdminKeysOpenItem(Object name, Object days) {
    return '$name：每 $days 天';
  }

  @override
  String get uiAdminKeysOpenWait => '每一台伺服器都讀得到新金鑰以後才會換。';

  @override
  String get uiAdminKeysOpenRewrite => '換上之後，會分批把舊資料用新金鑰重新加密。中途可以暫停。';

  @override
  String get uiAdminKeysOpenKeep => '舊的金鑰會留著，以前的備份才打得開。';

  @override
  String uiAdminKeysCodesOther(Object code) {
    return '沒有做完，代碼 $code。';
  }

  @override
  String get uiAdminKeysCodesKEYRINGCONFIGURATIONFAILED =>
      '金鑰的設定有問題，檢查主機上的金鑰設定。';

  @override
  String get uiAdminKeysCodesKEYRINGCHECKFAILED => '檢查金鑰時出錯，可能是資料庫暫時沒有回應。';

  @override
  String get uiAdminKeysCodesKEYRINGDISABLED => '金鑰輪替還沒啟用，不能打開自動輪替。';

  @override
  String get uiAdminKeysCodesBACKUPNOTCONFIRMED => '先勾選確認備份，才能打開自動輪替。';

  @override
  String get uiAdminKeysCodesACTIVEKEYMISSING => '還沒有可以用的金鑰，不能開始換。';

  @override
  String get uiAdminKeysCodesSCHEDULENOTFOUND => '還沒有這個排程，先把設定存好。';

  @override
  String get uiAdminKeysCodesINVALIDINSTANCECOUNT => '伺服器台數要是 1 到 100。';

  @override
  String get uiAdminKeysCodesINVALIDROTATIONSETTINGS => '設定的內容不對，重新整理後再試。';

  @override
  String get uiAdminKeysCodesROTATIONBUSY => '另一台伺服器正在處理，等一下再試。';

  @override
  String get uiAdminKeysCodesROTATIONINPROGRESS => '上一次還沒換完。';

  @override
  String get uiAdminKeysCodesROTATIONBATCHFAILED =>
      '重新加密到一半出錯。已經做完的不受影響，按「恢復」會接著做。';

  @override
  String get uiAdminKeysCodesROTATIONRUNFAILED => '這次沒有開始成功，會自己再試。';

  @override
  String get uiAdminKeysCodesRETRYLIMITEXCEEDED =>
      '試了好幾次都沒有成功，已經停下來。查出原因後按「恢復」。';

  @override
  String get uiAdminKeysCodesREPLICAREADINESSFAILED =>
      '有伺服器讀不到新金鑰，所以沒有換。檢查那一台的金鑰設定。';

  @override
  String get uiAdminKeysCodesREPLICAREADINESSINCOMPLETE =>
      '伺服器沒有到齊，所以沒有換。確認台數設定對不對。';

  @override
  String get uiAdminKeysCodesPENDINGKEYSELFTESTFAILED => '新金鑰沒有通過測試，所以沒有換。';

  @override
  String get uiAdminKeysCodesNODESTILLRUNNING => '還有舊版的伺服器在執行，全部更新後才能換。';

  @override
  String get uiAdminKeysCodesDATABASEUNAVAILABLE => '資料庫暫時沒有回應。';

  @override
  String get uiAdminCertsSite => '網站憑證與私鑰';

  @override
  String get uiAdminCertsSiteHint => '讓 Cloudflare 到這台主機的連線也加密。';

  @override
  String get uiAdminCertsCert => '憑證';

  @override
  String get uiAdminCertsKey => '私鑰';

  @override
  String get uiAdminCertsKeyHint => '只送出這一次，之後不會顯示。只換憑證時留空，會和現在的私鑰核對。';

  @override
  String get uiAdminCertsCa => 'Cloudflare 的根憑證';

  @override
  String get uiAdminCertsCaHint => '用來確認連進來的真的是 Cloudflare。';

  @override
  String uiAdminCertsRange(Object from, Object to) {
    return '$from 到 $to';
  }

  @override
  String get uiAdminCertsPaste => '貼上新的憑證或私鑰';

  @override
  String get uiAdminCertsPasteCa => '貼上根憑證';

  @override
  String get uiAdminCertsDeploy => '換上';

  @override
  String get uiAdminCertsDeployed => '已經換上新的憑證。';

  @override
  String get uiAdminCertsCaDeployed => '已經換上新的根憑證。';

  @override
  String get uiAdminCertsRestart => '重新啟動伺服器後才會生效。';

  @override
  String get uiAdminCertsRemoveCert => '刪除憑證';

  @override
  String get uiAdminCertsRemoveKey => '刪除私鑰';

  @override
  String get uiAdminCertsRemoveCa => '刪除根憑證';

  @override
  String get uiAdminCertsRemoveCertHint => '只刪憑證，私鑰留著。';

  @override
  String get uiAdminCertsRemoveKeyHint => '只刪私鑰。沒有另外留一份的話，拿不回來。';

  @override
  String get uiAdminCertsRemoveCaHint => '只刪根憑證，網站憑證和私鑰留著。';

  @override
  String get uiAdminCertsNoKeyBack => '這裡不能把私鑰顯示或下載出來，刪除後不能復原。';

  @override
  String get uiAdminCertsCanPaste => '手上有原本的檔案，就可以再貼回來。';

  @override
  String get uiAdminCertsWord => '刪除私鑰';

  @override
  String get uiAdminCertsOthers => '其他的檔案不受影響。';

  @override
  String get uiAdminCertsAskCert => '刪除網站憑證？';

  @override
  String get uiAdminCertsAskKey => '刪除私鑰？';

  @override
  String get uiAdminCertsAskCa => '刪除根憑證？';

  @override
  String get uiAdminCertsEffectCert => '重新啟動後，Cloudflare 可能連不到這個網站。';

  @override
  String get uiAdminCertsEffectKey => '重新啟動後，網站可能打不開，要換上新的憑證和私鑰才會恢復。';

  @override
  String get uiAdminCertsEffectCa => '重新啟動後，不會再確認連進來的是不是 Cloudflare。';

  @override
  String get uiAdminCertsGoneCert => '已刪除網站憑證，私鑰還在。';

  @override
  String get uiAdminCertsGoneKey => '已刪除私鑰，憑證還在。';

  @override
  String get uiAdminCertsGoneCa => '已刪除根憑證。';

  @override
  String get uiAdminClockTitle => '時鐘';

  @override
  String get uiAdminClockHint => '和標準時間比對只會量出差多少，不會改主機的時鐘，也不會動到帳目。';

  @override
  String uiAdminClockOff(Object gap) {
    return '伺服器和這台裝置差 $gap。先和標準時間比對，看是哪一邊不準。';
  }

  @override
  String get uiAdminClockOffset => '上次比對時，伺服器的時鐘不準，要到主機上校時。';

  @override
  String get uiAdminClockNow => '伺服器時間';

  @override
  String get uiAdminClockDevice => '和這台裝置比';

  @override
  String uiAdminClockAhead(Object gap) {
    return '伺服器快 $gap';
  }

  @override
  String uiAdminClockBehind(Object gap) {
    return '伺服器慢 $gap';
  }

  @override
  String get uiAdminClockStandard => '和標準時間比';

  @override
  String get uiAdminClockNever => '還沒比過，或沒有誤差';

  @override
  String get uiAdminClockExact => '差不到 1 秒';

  @override
  String uiAdminClockSlow(Object gap) {
    return '伺服器慢 $gap';
  }

  @override
  String uiAdminClockFast(Object gap) {
    return '伺服器快 $gap';
  }

  @override
  String get uiAdminClockZone => '主機的時區';

  @override
  String get uiAdminClockUp => '已經執行';

  @override
  String get uiAdminClockCompare => '和標準時間比對';

  @override
  String get uiAdminClockClear => '清除比對結果';

  @override
  String get uiAdminClockCleared => '已清除比對結果';

  @override
  String uiAdminClockResult(Object host, Object result) {
    return '問過 $host：$result。';
  }

  @override
  String get uiAdminClockFix => '時鐘不準怎麼辦';

  @override
  String get uiAdminClockHowTo =>
      '到主機上打開自動校時。Linux 執行 timedatectl set-ntp true，Windows 在「日期和時間」打開自動設定時間。容器用的是主機的時鐘，不用另外設定。';

  @override
  String uiOutsideCreditsCounts(Object total, Object kinds, Object marked) {
    return '共 $total 項：$kinds。其中 $marked 項需要標示來源。';
  }

  @override
  String uiOutsideCreditsKind(Object name, Object count) {
    return '$name $count';
  }

  @override
  String get uiOutsideCreditsWhen => '什麼時候會送出什麼';

  @override
  String get uiOutsideCreditsList => '全部的服務';

  @override
  String uiAppAboutSite(Object name) {
    return '$name 的官方網站（打開瀏覽器）';
  }

  @override
  String uiAppAboutMailCopied(Object mail) {
    return '手機沒有可以寄信的 App，已經複製 $mail';
  }

  @override
  String get uiShellNavHome => '首頁';

  @override
  String get uiShellNavTransactions => '交易';

  @override
  String get uiShellNavAccounts => '帳戶';

  @override
  String get uiShellNavInvest => '投資';

  @override
  String get uiShellNavPlanning => '規劃';

  @override
  String get uiShellNavAnalysis => '分析';

  @override
  String get uiShellNavSettings => '設定';

  @override
  String get uiShellTabsList => '明細';

  @override
  String get uiShellTabsHoldings => '持股';

  @override
  String get uiShellTabsTrades => '交易';

  @override
  String get uiShellTabsDividends => '股利';

  @override
  String get uiShellTabsRealized => '損益';

  @override
  String get uiShellTabsPerformance => '績效';

  @override
  String get uiShellTabsPlans => '定期定額';

  @override
  String get uiShellTabsBudget => '預算';

  @override
  String get uiShellTabsGoals => '目標與貸款';

  @override
  String get uiShellTabsRecurring => '固定收支';

  @override
  String get uiShellTabsReports => '報表';

  @override
  String get uiShellTabsYearly => '年度月表';

  @override
  String get uiShellTabsLedgers => '帳本與成員';

  @override
  String get uiShellTabsCategories => '分類';

  @override
  String get uiShellTabsTags => '標籤';

  @override
  String get uiShellTabsAi => 'AI 工具';

  @override
  String get uiShellTabsApi => 'API 與 Webhook';

  @override
  String get uiShellTabsTransfer => '匯入匯出';

  @override
  String get uiShellTabsAdmin => '管理後台';

  @override
  String get uiShellReadOnly => '唯讀';

  @override
  String get uiShellToPersonal => '換到個人帳本';

  @override
  String get uiShellThemeTitle => '外觀';

  @override
  String get uiShellThemeLight => '淺色';

  @override
  String get uiShellThemeDark => '深色';

  @override
  String get uiShellThemeSystem => '跟隨系統';

  @override
  String uiShellMonthLabel(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String get uiShellMonthCurrent => '回到本月';

  @override
  String get uiShellTodoEmpty => '沒有要處理的事';

  @override
  String uiShellTodoInvoices(Object count) {
    return '$count 張發票待確認';
  }

  @override
  String uiShellTodoRecurring(Object count) {
    return '$count 筆固定收支需要處理';
  }

  @override
  String uiShellTodoShortfall(Object date) {
    return '$date 帳戶餘額可能不夠';
  }

  @override
  String get uiShellUnsentDescription => '這些只存在這台裝置，還沒有記到帳本。';

  @override
  String get uiShellUnsentNoReason => '伺服器沒有說明原因。';

  @override
  String get uiShellUnsentTrying => '正在送出…';

  @override
  String get uiShellUnsentRetryAll => '全部再試一次';

  @override
  String get uiShellUnsentDeleteTitle => '刪除這一筆？';

  @override
  String get uiShellUnsentDeleteBody => '它只存在這台裝置，刪除後不能復原。';

  @override
  String get uiShellUnsentDeleted => '已刪除，沒有記到帳本';

  @override
  String get uiShellMoreAbout => '關於';

  @override
  String get uiShellMoreCredits => '資料來源與授權';

  @override
  String get uiShellMorePrivacy => '隱私權政策';

  @override
  String get uiShellMoreTerms => '服務條款';

  @override
  String get featuresCalendarTitle => '行事曆';

  @override
  String get featuresCalendarMonth => '月';

  @override
  String get featuresCalendarWeek => '週';

  @override
  String get featuresCalendarToday => '今天';

  @override
  String get featuresCalendarViewMode => '行事曆檢視模式';

  @override
  String featuresCalendarDividendCount(Object count) {
    return '$count 筆股利';
  }

  @override
  String get featuresCalendarDividend => '股利';

  @override
  String get uiCalendarThisMonth => '本月';

  @override
  String get uiCalendarThisWeek => '本週';

  @override
  String get uiCalendarPreviousMonth => '上個月';

  @override
  String get uiCalendarPreviousWeek => '上一週';

  @override
  String get uiCalendarNextMonth => '下個月';

  @override
  String get uiCalendarNextWeek => '下一週';

  @override
  String get uiCalendarSpent => '花了';

  @override
  String get uiCalendarEarned => '，收入';

  @override
  String uiCalendarNothing(Object name) {
    return '$name還沒有收支';
  }

  @override
  String get uiCalendarPlanned => '，預計';

  @override
  String uiCalendarForeign(Object count) {
    return '（外幣 $count 筆另計）';
  }

  @override
  String uiCalendarAheadExpense(Object count) {
    return '接下來還有 $count 筆支出';
  }

  @override
  String uiCalendarAheadIncome(Object count) {
    return '還有 $count 筆收入';
  }

  @override
  String uiCalendarFutureExpense(Object count) {
    return '已經排了 $count 筆支出';
  }

  @override
  String uiCalendarFutureIncome(Object count) {
    return '$count 筆收入';
  }

  @override
  String get uiCalendarNothingAhead => '還沒有排好的收支';

  @override
  String uiCalendarDue(Object count) {
    return '$count 筆固定收支到期了，還沒入帳';
  }

  @override
  String uiCalendarPlannedCount(Object count) {
    return '預計 $count 筆固定收支';
  }

  @override
  String uiCalendarDueCount(Object count) {
    return '$count 筆固定收支還沒入帳';
  }

  @override
  String get uiCalendarNoEvents => '沒有項目';

  @override
  String uiCalendarAndMore(Object count) {
    return '等 $count 筆';
  }

  @override
  String get uiCalendarLegendPlanned => '固定收支（預計）';

  @override
  String get uiCalendarPlannedTag => '預計';

  @override
  String get uiCalendarDueTag => '還沒入帳';

  @override
  String get uiCalendarAddHere => '記在這天';

  @override
  String get uiCalendarSeeDay => '看這天的交易';

  @override
  String uiCalendarShares(Object count) {
    return '$count 股';
  }

  @override
  String get uiCalendarTransferIn => '轉入';

  @override
  String get uiCalendarTransferOut => '轉出';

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
  String get settingsApiIntegrationScopePlanningRead => '查詢預算、目標與貸款';

  @override
  String get settingsApiIntegrationScopePlanningWrite => '新增、修改與刪除預算、目標與貸款';

  @override
  String get settingsApiIntegrationScopeActivityRead => '查詢轉帳、信用卡還款、帳戶活動與標籤統計';

  @override
  String get settingsApiIntegrationScopeActivityWrite => '維護轉帳、交易、信用卡還款與分類排序';

  @override
  String get settingsApiIntegrationScopeRecurringWrite => '維護與切換固定收支';

  @override
  String get settingsApiIntegrationScopeInvestmentsRead => '查詢持股、買賣、股利、績效與定期定額';

  @override
  String get settingsApiIntegrationScopeInvestmentsWrite =>
      '維護股票、交易、股利、費率與定期定額（可連動現金）';

  @override
  String get settingsApiIntegrationScopeReportsRead => '查詢首頁、資產淨值、綜合報表與行事曆';

  @override
  String get settingsApiIntegrationScopeRatesRead => '查詢帳本匯率';

  @override
  String get settingsApiIntegrationScopeRatesWrite => '修改及刪除單一幣別匯率';

  @override
  String get settingsApiIntegrationScopeReconciliationRead => '查詢銀行對帳紀錄與格式';

  @override
  String get settingsApiIntegrationScopeReconciliationWrite => '匯入對帳單、管理對帳格式';

  @override
  String get settingsApiIntegrationScopeBatchWrite => '批次修改、刪除與匯入（需搭配各領域權限）';

  @override
  String get settingsApiIntegrationScopeFilesRead => '讀取交易照片與附件';

  @override
  String get settingsApiIntegrationScopeFilesWrite => '上傳或刪除交易附件';

  @override
  String get settingsApiIntegrationScopeExportRead => '匯出帳本檔案（需搭配各領域權限）';

  @override
  String get settingsApiIntegrationScopeReceiptsRecognize =>
      '送收據影像給已設定的辨識服務（可能產生費用）';

  @override
  String get settingsApiIntegrationEventCreated => '交易新增';

  @override
  String get settingsApiIntegrationEventUpdated => '交易修改';

  @override
  String get settingsApiIntegrationEventDeleted => '交易刪除';

  @override
  String get uiLedgersList => '我的帳本';

  @override
  String get uiLedgersActive => '現在用這本';

  @override
  String uiLedgersPeople(Object count) {
    return '$count 個人';
  }

  @override
  String get uiLedgersOnlyYou => '只有你';

  @override
  String get uiLedgersCreate => '建立共用帳本';

  @override
  String get uiLedgersCreateHint => '會先放好常用分類和「現金」帳戶。你個人帳本裡的帳不會搬過去。';

  @override
  String get uiLedgersCreateName => '帳本名稱';

  @override
  String get uiLedgersCreateNeeded => '請寫一個名稱。';

  @override
  String get uiLedgersCreateButton => '建立帳本';

  @override
  String get uiLedgersCreateUnsure => '沒收到回應，不確定有沒有建立。清單裡有它就是好了，沒有再按一次。';

  @override
  String get uiLedgersUse => '改用這本記帳';

  @override
  String get uiLedgersRoleOwner => '擁有者';

  @override
  String get uiLedgersRoleEditor => '可編輯';

  @override
  String get uiLedgersRoleViewer => '只能看';

  @override
  String get uiLedgersYouOwner => '你是擁有者：可以記帳、修改，也能邀請和移除成員。';

  @override
  String get uiLedgersYouEditor => '你可以記帳和修改，不能邀請或移除成員。';

  @override
  String get uiLedgersYouViewer => '你只能看，不能新增或修改。';

  @override
  String get uiLedgersDoesOwner => '可以記帳、修改、管理成員';

  @override
  String get uiLedgersDoesEditor => '可以記帳和修改';

  @override
  String get uiLedgersDoesViewer => '只能看，不能改';

  @override
  String get uiLedgersPersonalBody => '個人帳本不能和別人共用。想和家人一起記帳，建立一本共用帳本，再邀請對方。';

  @override
  String get uiLedgersMembers => '成員';

  @override
  String get uiLedgersMembersUnread => '讀不到成員';

  @override
  String get uiLedgersInvite => '邀請成員';

  @override
  String get uiLedgersInviteBody =>
      '對方會收到一封信。用這個信箱登入 AssetPilot，也會直接看到邀請。七天內有效。';

  @override
  String get uiLedgersInviteEmail => '對方的電子郵件';

  @override
  String get uiLedgersInviteNeeded => '請寫對方的信箱，例如 name@example.com。';

  @override
  String get uiLedgersInviteRole => '對方能做什麼';

  @override
  String get uiLedgersInviteSend => '寄出邀請';

  @override
  String uiLedgersInviteSent(Object email) {
    return '邀請寄給 $email 了';
  }

  @override
  String get uiLedgersInviteUnsure => '沒收到回應，不確定有沒有邀請成功。「等對方加入」裡有這個信箱，就是好了。';

  @override
  String get uiLedgersInviteMailDown => '邀請信寄不出去，對方沒有收到。可能是這個網站還沒有設定寄信，請找管理員。';

  @override
  String get uiLedgersCanSee => '加入後，對方看得到這本帳全部的內容，包含以前記的。';

  @override
  String get uiLedgersPending => '等對方加入';

  @override
  String get uiLedgersPendingHint => '過期、對方沒有加入的，會在這裡留 30 天。';

  @override
  String get uiLedgersPendingNone => '沒有等待中的邀請';

  @override
  String get uiLedgersPendingUnread => '讀不到邀請';

  @override
  String uiLedgersExpires(Object role, Object when) {
    return '$role・$when 到期';
  }

  @override
  String get uiLedgersRevoke => '收回';

  @override
  String uiLedgersRevokeName(Object email) {
    return '收回給 $email 的邀請';
  }

  @override
  String get uiLedgersRevokeTitle => '收回這個邀請？';

  @override
  String get uiLedgersRevokeEffect => '信裡的連結馬上失效，對方不能用它加入';

  @override
  String get uiLedgersRevokeAgain => '想再邀請，重新寄一次就好';

  @override
  String get uiLedgersRevoked => '邀請收回了';

  @override
  String get uiLedgersSaveRole => '存好權限';

  @override
  String uiLedgersRoleSaved(Object name, Object role) {
    return '「$name」改成$role了';
  }

  @override
  String get uiLedgersHand => '把帳本交給這個人';

  @override
  String uiLedgersHandTitle(Object name) {
    return '把帳本交給「$name」？';
  }

  @override
  String get uiLedgersHandThem => '對方會變成擁有者，可以邀請和移除成員，包含你';

  @override
  String get uiLedgersHandYou => '你會變成「可編輯」，只有對方能再交還給你';

  @override
  String get uiLedgersHandKeep => '帳目不會變';

  @override
  String get uiLedgersHandAction => '交給這個人';

  @override
  String uiLedgersHanded(Object name) {
    return '「$name」現在是擁有者';
  }

  @override
  String get uiLedgersRemove => '移除';

  @override
  String uiLedgersRemoveTitle(Object name) {
    return '移除「$name」？';
  }

  @override
  String get uiLedgersRemoveNow => '對方馬上看不到這本帳';

  @override
  String get uiLedgersRemoveKeep => '對方記過的帳會留在這本帳裡，不會消失';

  @override
  String get uiLedgersRemoveAgain => '想再加入，要重新邀請';

  @override
  String uiLedgersRemoved(Object name) {
    return '已移除「$name」';
  }

  @override
  String get uiLedgersLeaveTitle => '離開這本帳';

  @override
  String get uiLedgersLeaveHint => '你記過的帳會留給其他成員。';

  @override
  String get uiLedgersLeave => '離開帳本';

  @override
  String uiLedgersLeaveAsk(Object name) {
    return '離開「$name」？';
  }

  @override
  String get uiLedgersLeaveNow => '你馬上看不到這本帳，也不能再記帳';

  @override
  String get uiLedgersLeaveKeep => '你記過的帳會留在裡面，其他成員照樣看得到';

  @override
  String get uiLedgersLeaveAgain => '想再加入，要由擁有者重新邀請';

  @override
  String get uiLedgersLeaveBack => '接下來會換回你的個人帳本';

  @override
  String uiLedgersLeft(Object name) {
    return '你離開「$name」了';
  }

  @override
  String get uiLedgersLog => '操作紀錄';

  @override
  String uiLedgersLogHint(Object count) {
    return '最近 $count 筆，只有擁有者看得到。';
  }

  @override
  String get uiLedgersLogNone => '還沒有紀錄';

  @override
  String get uiLedgersLogUnread => '讀不到操作紀錄';

  @override
  String get uiLedgersLogFailed => '沒有成功';

  @override
  String get uiLedgersLogDenied => '沒有權限，已擋下';

  @override
  String get uiLedgersLogSomeone => '一位成員';

  @override
  String get uiLedgersActCreated => '建立了帳本';

  @override
  String uiLedgersActInvited(Object email, Object role) {
    return '邀請 $email（$role）';
  }

  @override
  String uiLedgersActRoleChanged(Object name, Object role) {
    return '把「$name」改成$role';
  }

  @override
  String uiLedgersActRemoved(Object name) {
    return '移除「$name」';
  }

  @override
  String get uiLedgersActLeft => '離開帳本';

  @override
  String uiLedgersActHanded(Object name) {
    return '把帳本交給「$name」';
  }

  @override
  String get uiLedgersActRevoked => '收回一個邀請';

  @override
  String get uiLedgersActAccepted => '接受邀請，加入帳本';

  @override
  String get uiLedgersActRecurring => '自動記下固定收支';

  @override
  String get uiLedgersActStockRecurring => '自動記下定期定額';

  @override
  String uiLedgersActAdd(Object what) {
    return '新增$what';
  }

  @override
  String uiLedgersActEdit(Object what) {
    return '修改$what';
  }

  @override
  String uiLedgersActDelete(Object what) {
    return '刪除$what';
  }

  @override
  String uiLedgersActTool(Object what) {
    return '用 AI 工具改了$what';
  }

  @override
  String get uiLedgersWhatTransactions => '交易';

  @override
  String get uiLedgersWhatAccounts => '帳戶';

  @override
  String get uiLedgersWhatCategories => '分類';

  @override
  String get uiLedgersWhatTags => '標籤';

  @override
  String get uiLedgersWhatBudgets => '預算';

  @override
  String get uiLedgersWhatGoals => '目標';

  @override
  String get uiLedgersWhatRecurring => '固定收支';

  @override
  String get uiLedgersWhatStocks => '股票';

  @override
  String get uiLedgersWhatOther => '資料';

  @override
  String get uiLedgersJoinTitle => '有人邀請你一起記帳';

  @override
  String get uiLedgersJoinBody => '加入後，你看得到那本帳的內容。你的個人帳本還是只有你看得到。';

  @override
  String get uiLedgersJoinAccept => '加入帳本';

  @override
  String get uiLedgersJoinGoneTitle => '這個邀請不能用了';

  @override
  String get uiLedgersJoinGone => '可能已經過期、被收回，或是用過了。請對方再寄一次邀請。';

  @override
  String get uiLedgersJoinWrongTitle => '這封邀請是寄給別的信箱';

  @override
  String uiLedgersJoinWrong(Object to, Object email) {
    return '邀請寄給 $to，你現在用 $email 登入。換成那個信箱登入，邀請會自己出現。';
  }

  @override
  String get uiLedgersJoinAlreadyTitle => '你已經在這本帳裡';

  @override
  String get uiLedgersJoinAlready => '不用再加入，直接打開就能用。';

  @override
  String get uiLedgersJoinUnsure => '沒收到回應，不確定有沒有加入。再按一次就好，不會重複加入。';

  @override
  String get uiLedgersJoinClose => '知道了';

  @override
  String get uiLedgersUseView => '改看這本';

  @override
  String get uiLedgersHandHint => '你會變成「可編輯」，由對方管理成員。';

  @override
  String get uiLedgersLeaveHintView => '離開後就看不到這本帳了。';

  @override
  String get uiLedgersLeaveNowView => '你馬上看不到這本帳';

  @override
  String get uiLedgersLeaveUnsure => '沒收到回應，不確定離開了沒有。清單裡沒有這本帳了，就是已經離開。';

  @override
  String get ledgerPersonal => '個人帳本';

  @override
  String get ledgerOwner => '擁有者';

  @override
  String get ledgerEditor => '編輯者';

  @override
  String get ledgerViewer => '檢視者（唯讀）';

  @override
  String get ledgerSwitchTitle => '切換帳本';

  @override
  String get ledgerReadOnlyNotice => '此帳本為唯讀，你只能檢視資料。';

  @override
  String get ledgerNoLedger => '找不到可存取的帳本。';

  @override
  String get uiReconcileViewerTitle => '你在這本帳本只能查看';

  @override
  String get uiReconcileViewerHint => '以前的對帳結果都可以打開看。要對新的一期，請帳本的擁有者匯入明細。';

  @override
  String get uiReconcileImportTitle => '對一份新的明細';

  @override
  String get uiReconcileImportHint => '從網路銀行下載明細，選好檔案和帳戶，就會列出帳上和銀行差在哪裡。';

  @override
  String get uiReconcileImportFile => '銀行明細檔案';

  @override
  String get uiReconcileImportChoose => '選擇檔案';

  @override
  String get uiReconcileImportChange => '換一個';

  @override
  String get uiReconcileImportAccount => '是哪個帳戶的明細';

  @override
  String get uiReconcileImportAllAccounts => '全部帳戶一起比';

  @override
  String get uiReconcileImportAllHint => '其他帳戶的交易也會列成差異，只有一個檔案包含所有帳戶時才適合。';

  @override
  String get uiReconcileImportForeignHint => '外幣帳戶會用換算後的台幣金額比對，明細寫的是外幣時會對不上。';

  @override
  String get uiReconcileImportAccountsFailed => '帳戶清單讀不到，所以還不能開始比對。';

  @override
  String get uiReconcileImportNeedFile => '先選擇銀行明細檔案。';

  @override
  String get uiReconcileImportNeedAccount => '選擇這份明細是哪個帳戶的。';

  @override
  String get uiReconcileImportTooLarge => '這個檔案超過 10 MB。下載短一點的期間再試一次。';

  @override
  String uiReconcileImportTooMany(Object count, Object max) {
    return '這份明細有 $count 筆，一次最多比對 $max 筆。回網路銀行分段下載，例如一次下載一個月，再分次比對。';
  }

  @override
  String uiReconcileImportTooBig(Object size, Object max) {
    return '這份明細送出時有 $size MB，一次最多 $max MB。中文在送出時會比原本的檔案大。回網路銀行分段下載，例如一次下載一個月，再分次比對。';
  }

  @override
  String get uiReconcileImportUnreadable => '這個檔案讀不到。確認檔案還在原本的位置，再選一次。';

  @override
  String get uiReconcileImportEmptyFile => '這個檔案是空的。回網路銀行重新下載一次。';

  @override
  String get uiReconcileImportOfx => '這種檔案的格式是固定的，不必設定欄位。';

  @override
  String get uiReconcileImportCompare => '開始比對';

  @override
  String get uiReconcileImportWorking => '正在比對…可以離開這一頁，結果會留在下面的歷次對帳。';

  @override
  String get uiReconcileImportSafe => '只會比對，不會改動你的帳。';

  @override
  String get uiReconcileImportOffline => '現在沒有網路，還沒有送出。連上網路後再試一次。';

  @override
  String get uiReconcileImportNoReply =>
      '沒收到回應，不確定有沒有比對完成。你的帳沒有改動，先看下面的歷次對帳，沒有這一份再試一次。';

  @override
  String get uiReconcileImportFailed => '比對沒有完成，你的帳沒有改動。過一會兒再試一次。';

  @override
  String uiReconcilePreviewTitle(Object count) {
    return '讀到 $count 筆';
  }

  @override
  String uiReconcilePreviewSummary(
    Object range,
    Object income,
    Object expense,
  ) {
    return '$range，存入 $income 筆、支出 $expense 筆。前幾筆長這樣：';
  }

  @override
  String get uiReconcilePreviewCheck => '日期、加減號或金額不對時，打開下面的「檔案格式」調整。';

  @override
  String get uiReconcilePreviewNoneTitle => '用這個格式讀不到任何一筆';

  @override
  String get uiReconcilePreviewNoneHint => '檢查下面的日期欄和金額欄有沒有選對。';

  @override
  String uiReconcilePreviewBadTitle(Object count) {
    return '有 $count 列看不懂';
  }

  @override
  String get uiReconcilePreviewBadHint => '多半是最後的合計或說明。確認它們不是交易，才選擇略過。';

  @override
  String uiReconcilePreviewBadDate(Object line) {
    return '第 $line 列沒有日期：';
  }

  @override
  String uiReconcilePreviewBadAmount(Object line) {
    return '第 $line 列沒有金額：';
  }

  @override
  String uiReconcilePreviewBadMore(Object count) {
    return '還有 $count 列';
  }

  @override
  String uiReconcilePreviewSkipBad(Object count) {
    return '略過這 $count 列，其他的照樣比對';
  }

  @override
  String uiReconcilePreviewOpenQuote(Object line) {
    return '第 $line 列有引號沒有關起來，從那裡開始分不清楚哪裡是下一筆。用試算表打開檔案，重新另存成 CSV 再選一次。';
  }

  @override
  String uiReconcilePreviewBadExtra(Object line) {
    return '第 $line 列的格子比標題多：';
  }

  @override
  String get uiReconcileFormatTitle => '檔案格式';

  @override
  String uiReconcileFormatUsing(Object name) {
    return '用了「$name」';
  }

  @override
  String get uiReconcileFormatSaved => '存好的格式';

  @override
  String get uiReconcileFormatTemplate => '常用格式';

  @override
  String get uiReconcileFormatColumnDate => '日期欄';

  @override
  String get uiReconcileFormatColumnDescription => '說明欄';

  @override
  String get uiReconcileFormatColumnAmount => '金額欄';

  @override
  String get uiReconcileFormatColumnDebit => '支出金額欄';

  @override
  String get uiReconcileFormatColumnCredit => '存入金額欄';

  @override
  String get uiReconcileFormatColumnFitid => '交易識別碼欄';

  @override
  String get uiReconcileFormatNoColumn => '沒有';

  @override
  String uiReconcileFormatNth(Object number) {
    return '第 $number 欄';
  }

  @override
  String get uiReconcileFormatAmountHint => '金額只有一欄就選「金額欄」。支出和存入分成兩欄時，選後面兩個。';

  @override
  String get uiReconcileFormatSign => '金額欄的正負';

  @override
  String get uiReconcileFormatSignBank => '負的是支出（銀行帳戶）';

  @override
  String get uiReconcileFormatSignCard => '正的是消費（信用卡）';

  @override
  String get uiReconcileFormatDate => '日期寫法';

  @override
  String get uiReconcileFormatDateAuto => '自動判斷';

  @override
  String get uiReconcileFormatDelimiter => '分隔符號';

  @override
  String get uiReconcileFormatDelimitersComma => '逗號（,）';

  @override
  String get uiReconcileFormatDelimitersSemicolon => '分號（;）';

  @override
  String get uiReconcileFormatDelimitersTab => 'Tab';

  @override
  String get uiReconcileFormatSkip => '標題前面有幾列說明';

  @override
  String get uiReconcileFormatHeader => '檔案裡有一列是欄位名稱';

  @override
  String get uiReconcileFormatName => '把這個格式存起來';

  @override
  String get uiReconcileFormatNameHint => '例如「台新信用卡」。下次選到相同格式的檔案會自動使用，同名的會被取代。';

  @override
  String get uiReconcileFormatSave => '存好格式';

  @override
  String uiReconcileFormatSavedAs(Object name) {
    return '存好格式「$name」';
  }

  @override
  String get uiReconcileFormatDelete => '刪除這個格式';

  @override
  String uiReconcileFormatDeleteAsk(Object name) {
    return '刪除格式「$name」？';
  }

  @override
  String get uiReconcileFormatDeleteHint => '以前的對帳結果不受影響。下次遇到這種檔案會改成自動判斷。';

  @override
  String get uiReconcileFormatDeleteYes => '刪除';

  @override
  String uiReconcileFormatDeleted(Object name) {
    return '已刪除格式「$name」';
  }

  @override
  String get uiReconcileFormatNeedName => '先幫這個格式取個名字。';

  @override
  String get uiReconcileFormatUnsure => '網路中斷，不確定有沒有存好。看一下「存好的格式」，沒有的話再試一次。';

  @override
  String get uiReconcileFormatLoadFailed => '存好的格式讀不到，仍然可以自己選欄位。';

  @override
  String get uiReconcileFormatMissingDate => '還不知道哪一欄是日期，請選一欄。';

  @override
  String get uiReconcileFormatMissingAmount => '還不知道哪一欄是金額，請選一欄。';

  @override
  String get uiReconcileFormatConflictingAmount => '「金額欄」和「支出、存入金額欄」只能選一種。';

  @override
  String uiReconcileFormatMissingColumn(Object name) {
    return '這個檔案沒有「$name」這一欄，請重新選擇。';
  }

  @override
  String get uiReconcileHistoryTitle => '歷次對帳';

  @override
  String get uiReconcileHistoryEmpty => '還沒有對過帳';

  @override
  String get uiReconcileHistoryEmptyHint => '對過的每一次都會留在這裡，可以重新打開。';

  @override
  String get uiReconcileHistoryNoName => '沒有檔名';

  @override
  String uiReconcileHistoryWhen(Object time) {
    return '$time 比對';
  }

  @override
  String uiReconcileHistoryPeriod(Object range) {
    return '明細 $range';
  }

  @override
  String uiReconcileHistoryCount(Object count) {
    return '$count 筆差異';
  }

  @override
  String get uiReconcileHistorySame => '完全一致';

  @override
  String get uiReconcileHistoryDone => '已完成';

  @override
  String get uiReconcileResultGone => '找不到這次對帳，可能在別的帳本，或已經刪除。';

  @override
  String get uiReconcileResultSame => '帳上和銀行完全一致';

  @override
  String uiReconcileResultLess(Object amount) {
    return '帳上比銀行少 $amount 元';
  }

  @override
  String uiReconcileResultMore(Object amount) {
    return '帳上比銀行多 $amount 元';
  }

  @override
  String uiReconcileResultEvenBut(Object count) {
    return '總數一樣，但有 $count 筆對不起來';
  }

  @override
  String get uiReconcileResultSettled => '對好了，帳上和銀行一樣';

  @override
  String uiReconcileResultKnown(Object count) {
    return '其中 $count 筆你看過，標示沒問題。';
  }

  @override
  String uiReconcileResultProgress(Object handled, Object total) {
    return '處理了 $handled／$total 筆';
  }

  @override
  String get uiReconcileResultFinish => '完成對帳';

  @override
  String get uiReconcileResultFinished => '這一期對完了';

  @override
  String get uiReconcileResultFinishedToast => '完成對帳';

  @override
  String get uiReconcileResultDevice =>
      '處理到哪裡只記在這台裝置。補記或改過帳以後，重新匯入同一份明細可以再核對一次。';

  @override
  String uiReconcileResultMatched(Object count) {
    return '對上了 $count 筆';
  }

  @override
  String uiReconcileResultMatchedHint(Object statement, Object ledger) {
    return '明細有 $statement 筆，帳上同一段期間有 $ledger 筆。對上的不必再看。';
  }

  @override
  String uiReconcileResultSkippedTypes(Object detail) {
    return '明細裡不是收支的紀錄沒有比對：$detail';
  }

  @override
  String uiReconcileResultOutside(Object count) {
    return '明細期間以外的 $count 筆，不算差異';
  }

  @override
  String get uiReconcileResultOutsideHint =>
      '比對時會前後多看幾天，找晚入帳的交易。這幾筆的日期不在明細裡，所以對不到。';

  @override
  String uiReconcileGroupStatement_only(Object count) {
    return '銀行有、帳上沒有（$count）';
  }

  @override
  String get uiReconcileGroupStatement_only_hint => '多半是忘了記。確認後補記一筆。';

  @override
  String uiReconcileGroupLedger_only(Object count) {
    return '帳上有、銀行沒有（$count）';
  }

  @override
  String get uiReconcileGroupLedger_only_hint => '可能還沒入帳、記了兩次，或選錯帳戶。';

  @override
  String uiReconcileGroupAmount_mismatch(Object count) {
    return '金額不一樣（$count）';
  }

  @override
  String get uiReconcileGroupAmount_mismatch_hint => '同一天、同方向，看起來是同一筆，但金額不同。';

  @override
  String get uiReconcileGroupNone_hint => '這邊沒有差異。';

  @override
  String get uiReconcileItemNoText => '沒有說明';

  @override
  String uiReconcileItemLine(Object line) {
    return '明細第 $line 列';
  }

  @override
  String uiReconcileItemInLedger(Object text) {
    return '帳上寫「$text」';
  }

  @override
  String get uiReconcileItemBank => '銀行';

  @override
  String get uiReconcileItemLedger => '帳上';

  @override
  String get uiReconcileItemOff => '差額';

  @override
  String uiReconcileItemOffLess(Object amount) {
    return '帳上少 $amount';
  }

  @override
  String uiReconcileItemOffMore(Object amount) {
    return '帳上多 $amount';
  }

  @override
  String get uiReconcileItemLikely => '金額剛好等於差額，先看這一筆';

  @override
  String get uiReconcileItemAdd => '補記這一筆';

  @override
  String uiReconcileItemAddOf(Object name) {
    return '補記這一筆：$name';
  }

  @override
  String get uiReconcileItemOpen => '看這一筆';

  @override
  String uiReconcileItemOpenOf(Object name) {
    return '看這一筆：$name';
  }

  @override
  String get uiReconcileItemFix => '去改這一筆';

  @override
  String uiReconcileItemFixOf(Object name) {
    return '去改這一筆：$name';
  }

  @override
  String get uiReconcileItemMark => '標示沒問題';

  @override
  String uiReconcileItemMarkOf(Object name) {
    return '標示沒問題：$name';
  }

  @override
  String get uiReconcileItemUnmark => '取消標示';

  @override
  String uiReconcileItemUnmarkOf(Object name) {
    return '取消標示：$name';
  }

  @override
  String get uiReconcileItemAdded => '已補記';

  @override
  String uiReconcileItemBookedOff(Object amount, Object off) {
    return '帳上記的是 $amount，和銀行差 $off，重新匯入時還是會列出來。';
  }

  @override
  String uiReconcileItemBookedForeign(Object amount) {
    return '帳上記的是 $amount。對帳用換算後的台幣比，重新匯入時還是會列出來。';
  }

  @override
  String get uiReconcileItemFixed => '帳上已經改好';

  @override
  String get uiReconcileItemKnown => '看過，沒問題';

  @override
  String uiReconcileItemShown(Object count, Object total) {
    return '先列出 $count 筆，共 $total 筆';
  }

  @override
  String get uiReconcileItemMore => '再看 50 筆';

  @override
  String get uiReconcileAddExpense => '補記一筆支出';

  @override
  String get uiReconcileAddIncome => '補記一筆收入';

  @override
  String get uiReconcileAddHint => '金額照銀行明細，存好後會加進帳上。';

  @override
  String get uiReconcileAddCurrency => '這筆錢的幣別';

  @override
  String get uiReconcileAddPickCurrency => '請選擇';

  @override
  String get uiReconcileAddCurrencyUnknown => '從明細看不出是哪一種錢，請照銀行的明細選。';

  @override
  String get uiReconcileAddNeedCurrency => '先選這筆錢的幣別。';

  @override
  String get uiReconcileAddNeedRate => '填匯率，要大於 0。';

  @override
  String get uiReconcileAddForeign => '對帳用換算後的台幣比，這一筆記好以後重新匯入，還是會列出來。';

  @override
  String uiReconcileAddRounded(Object amount, Object off) {
    return '台幣帳只記整數，這一筆會記成 $amount，和銀行差 $off。';
  }

  @override
  String get uiReconcileAddTooSmall =>
      '台幣帳只記整數，這一筆不到 0.5 元，記不進去。可以關掉以後按「標示沒問題」。';

  @override
  String get uiReconcileAddDate => '日期';

  @override
  String get uiReconcileAddNote => '備註';

  @override
  String get uiReconcileAddCategory => '分類';

  @override
  String get uiReconcileAddNoCategory => '先不分類';

  @override
  String get uiReconcileAddAccount => '帳戶';

  @override
  String get uiReconcileAddNoAccount => '先不選帳戶';

  @override
  String get uiReconcileAddAccountHint => '沒有選帳戶的話，下次對這個帳戶時還是對不到。';

  @override
  String get uiReconcileAddSave => '存好';

  @override
  String get uiReconcileAddOtherLedger => '你已經換到另一本帳本。換回原本的帳本再存。';

  @override
  String get uiReconcileAddUnsure => '網路中斷，不確定有沒有存好。再按一次「存好」，不會記成兩筆。';

  @override
  String uiReconcileAddDone(Object name, Object amount) {
    return '補記「$name」$amount';
  }

  @override
  String get uiReconcileAddUndone => '已復原，這一筆還沒補記';

  @override
  String get uiAppReconcileFileHint => 'CSV、TXT、OFX、QFX 都可以，最大 10 MB。';

  @override
  String uiAppReconcileGarbled(Object count) {
    return '有 $count 個字讀不出來，會顯示成 �。說明看不懂時，請回網路銀行重新下載，或用試算表另存成 CSV（UTF-8）再選一次。';
  }

  @override
  String get uiAppReconcileResult => '對帳結果';

  @override
  String get uiAppReconcileAddPending =>
      '上次沒收到回應，不確定有沒有記好。再按一次「補記這一筆」就會確認，不會記成兩筆。';

  @override
  String get uiReconcileAddExists => '這一筆之前已經補記過，沒有再記一次，帳上的內容也沒有改。';

  @override
  String featuresReconciliationMessagesRowError(Object line, Object reason) {
    return '第 $line 列：$reason';
  }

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
  String get uiReportsViewHeatmap => '熱力圖';

  @override
  String get uiReportsPeriodLabel => '期間';

  @override
  String get uiReportsPeriodThisMonth => '本月';

  @override
  String get uiReportsPeriodLastMonth => '上月';

  @override
  String get uiReportsPeriodLast3 => '近 3 個月';

  @override
  String get uiReportsPeriodLast6 => '近 6 個月';

  @override
  String get uiReportsPeriodThisYear => '今年';

  @override
  String get uiReportsPeriodCustom => '自訂';

  @override
  String get uiReportsPrevious => '看前一段期間';

  @override
  String get uiReportsNext => '看後一段期間';

  @override
  String uiReportsWhenMonth(Object month) {
    return '$month 月';
  }

  @override
  String uiReportsWhenMonthOfYear(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String get uiReportsWhenLast3 => '近 3 個月';

  @override
  String get uiReportsWhenLast6 => '近 6 個月';

  @override
  String get uiReportsWhenThisYear => '今年';

  @override
  String uiReportsWhenYear(Object year) {
    return '$year 年';
  }

  @override
  String uiReportsWhenDay(Object month, Object day) {
    return '$month/$day';
  }

  @override
  String uiReportsWhenDayOfYear(Object year, Object month, Object day) {
    return '$year/$month/$day';
  }

  @override
  String get uiReportsThanLastMonthSame => '上月同期';

  @override
  String get uiReportsThanLastMonth => '上個月';

  @override
  String uiReportsThanMonthSame(Object month) {
    return '$month 月同期';
  }

  @override
  String uiReportsThanMonth(Object month) {
    return '$month 月';
  }

  @override
  String get uiReportsThanLastYearSame => '去年同期';

  @override
  String uiReportsThanYearSame(Object year) {
    return '$year 年同期';
  }

  @override
  String uiReportsThanYear(Object year) {
    return '$year 年';
  }

  @override
  String uiReportsThanMonths(Object count) {
    return '前 $count 個月';
  }

  @override
  String uiReportsThanMonthsSame(Object count) {
    return '前 $count 個月同期';
  }

  @override
  String uiReportsThanDays(Object count) {
    return '前 $count 天';
  }

  @override
  String uiReportsTotalExpense(Object when) {
    return '$when花了';
  }

  @override
  String uiReportsTotalIncome(Object when) {
    return '$when收入';
  }

  @override
  String uiReportsChangeExpenseMore(Object than, Object amount) {
    return '比$than多花 $amount';
  }

  @override
  String uiReportsChangeExpenseLess(Object than, Object amount) {
    return '比$than少花 $amount';
  }

  @override
  String uiReportsChangeIncomeMore(Object than, Object amount) {
    return '比$than多收 $amount';
  }

  @override
  String uiReportsChangeIncomeLess(Object than, Object amount) {
    return '比$than少收 $amount';
  }

  @override
  String uiReportsChangeSame(Object than) {
    return '和$than一樣';
  }

  @override
  String uiReportsMainly(Object name) {
    return '，主要是$name';
  }

  @override
  String get uiReportsNothingBefore => '前一段期間沒有紀錄，還不能比較';

  @override
  String uiReportsBasis(Object now, Object before) {
    return '用 $now 和 $before 比';
  }

  @override
  String get uiReportsNoneExpense => '這段期間沒有支出';

  @override
  String get uiReportsNoneIncome => '這段期間沒有收入';

  @override
  String get uiReportsNoneHint => '換一段期間看看，或記下第一筆。';

  @override
  String get uiReportsAverageExpense => '平均每天花';

  @override
  String get uiReportsAverageIncome => '平均每天';

  @override
  String get uiReportsDaysExpense => '有花錢的日子';

  @override
  String get uiReportsDaysIncome => '有收入的日子';

  @override
  String uiReportsDayCount(Object count) {
    return '$count 天';
  }

  @override
  String get uiReportsTrendExpenseDay => '每天花多少';

  @override
  String get uiReportsTrendExpenseMonth => '每月花多少';

  @override
  String get uiReportsTrendIncomeDay => '每天收入多少';

  @override
  String get uiReportsTrendIncomeMonth => '每月收入多少';

  @override
  String get uiReportsGrainDay => '每日';

  @override
  String get uiReportsGrainMonth => '每月';

  @override
  String get uiReportsMost => '最多的是';

  @override
  String get uiReportsSeeMonth => '看這個月';

  @override
  String get uiReportsOneMonth => '這段期間只有一個月。選長一點，才看得出每月的變化。';

  @override
  String get uiReportsSeeLonger => '看近 6 個月';

  @override
  String get uiReportsIncomeTitle => '錢從哪裡來';

  @override
  String uiReportsDirect(Object name) {
    return '只記在$name的';
  }

  @override
  String uiReportsSeeAll(Object name) {
    return '看$name的全部交易';
  }

  @override
  String uiReportsNew(Object than) {
    return '$than沒有';
  }

  @override
  String uiReportsMore(Object amount) {
    return '多 $amount';
  }

  @override
  String uiReportsLess(Object amount) {
    return '少 $amount';
  }

  @override
  String uiReportsMovesTitleExpense(Object than) {
    return '和$than比，差在哪裡';
  }

  @override
  String uiReportsMovesTitleIncome(Object than) {
    return '和$than比，差在哪裡';
  }

  @override
  String get uiReportsCurrencyHint => '金額用帳本的匯率換算，只影響這一頁。';

  @override
  String uiReportsInCurrency(Object currency) {
    return '以 $currency 計算。';
  }

  @override
  String get uiReportsSchedule => '定期寄送報表';

  @override
  String uiReportsNoRateTitle(Object currency) {
    return '還沒有 $currency 的匯率';
  }

  @override
  String get uiReportsNoRateHint => '你的資料都還在，只是算不出這種幣別的金額。到帳戶頁設定匯率，或先用台幣看。';

  @override
  String get uiReportsNoRateViewer =>
      '你的資料都還在，只是算不出這種幣別的金額。先用台幣看，或請帳本的擁有者設定匯率。';

  @override
  String get uiReportsNoRateUseTwd => '用台幣看';

  @override
  String get uiReportsNoRateSetRate => '去設定匯率';

  @override
  String get uiReportsHeatmapExpense => '每天花多少';

  @override
  String get uiReportsHeatmapIncome => '每天收入多少';

  @override
  String get uiAppReportsCustomHint => '自己選開始和結束的日子';

  @override
  String get uiAppReportsCustomDone => '看這段期間';

  @override
  String get uiAppReportsTapMonth => '點一個月看金額，再點一次看明細';

  @override
  String get uiAppReportsNoneRead => '換一段期間看看。';

  @override
  String get uiAppReportsScheduleHint => '每天、每週或每月寄到你的信箱';

  @override
  String get uiAppReportsHeatmap => '熱力圖';

  @override
  String get uiAppReportsHeatmapHint => '用深淺看一整年哪幾天花得多、哪幾天有收入';

  @override
  String get uiAppReportsBoard => '年度月表';

  @override
  String get uiAppReportsBoardHint => '今年每個月的收支、資產與負債';

  @override
  String uiAppSendTo(Object email) {
    return '寄到 $email';
  }

  @override
  String get uiAppSendToYou => '寄到你登入用的信箱';

  @override
  String get uiAppSendPrivate => '這些設定只有你和網站管理員看得到，帳本的其他成員看不到，也不會收到信。';

  @override
  String get uiAppSendWhen => '時間到了就會寄出，不用打開 App。';

  @override
  String get uiAppSendAdd => '新增寄送';

  @override
  String get uiAppSendEdit => '修改寄送';

  @override
  String get uiAppSendChange => '修改';

  @override
  String get uiAppSendEmpty => '還沒有定期寄送';

  @override
  String get uiAppSendEmptyBody => '選一個開始，之後都可以改。';

  @override
  String uiAppSendDaily(Object time) {
    return '每天 $time';
  }

  @override
  String uiAppSendWeekly(Object weekday, Object time) {
    return '每$weekday $time';
  }

  @override
  String uiAppSendMonthly(Object day, Object time) {
    return '每月 $day 日 $time';
  }

  @override
  String uiAppSendMonthEnd(Object time) {
    return '每月最後一天 $time';
  }

  @override
  String get uiAppSendDailyWhat => '寄前一天的收支';

  @override
  String get uiAppSendWeeklyWhat => '寄前 7 天的收支，和再前 7 天比';

  @override
  String get uiAppSendMonthlyWhat => '寄上個月的收支，和再前一個月比';

  @override
  String get uiAppSendHowOften => '多久寄一次';

  @override
  String get uiAppSendLedger => '哪一本帳';

  @override
  String get uiAppSendLedgerLost => '這本帳你現在只能查看或已經離開，選另一本才能寄';

  @override
  String get uiAppSendDay => '哪一天';

  @override
  String get uiAppSendTime => '幾點';

  @override
  String get uiAppSendTimeHint => '照你帳號設定的時區';

  @override
  String get uiAppSendOn => '開啟寄送';

  @override
  String get uiAppSendOnHint => '關掉後設定會留著，但不會寄';

  @override
  String get uiAppSendStateOn => '會寄';

  @override
  String get uiAppSendStateOff => '先不寄';

  @override
  String uiAppSendLast(Object time) {
    return '上次寄出 $time';
  }

  @override
  String get uiAppSendNever => '還沒寄過';

  @override
  String uiAppSendFailed(Object reason) {
    return '上次沒有寄成：$reason';
  }

  @override
  String uiAppSendSaved(Object when) {
    return '存好了，$when 寄出';
  }

  @override
  String get uiAppSendSavedOff => '存好了，目前不會寄';

  @override
  String uiAppSendTurnedOn(Object when) {
    return '開啟了，$when 寄出';
  }

  @override
  String get uiAppSendTurnedOff => '關掉了，不會再寄';

  @override
  String get uiAppSendNotChanged => '沒有改成功，再試一次';

  @override
  String uiAppSendDelete(Object when) {
    return '刪除「$when」的寄送？';
  }

  @override
  String get uiAppSendDeleteBody => '之後不會再寄，帳目不會變';

  @override
  String get uiAppSendDeleted => '刪除了，不會再寄';

  @override
  String get uiAppSendTest => '寄一封測試信';

  @override
  String uiAppSendTestTo(Object email) {
    return '現在寄一封到 $email？';
  }

  @override
  String get uiAppSendTestToYou => '現在寄一封到你的信箱？';

  @override
  String get uiAppSendTestBody => '內容和平常寄的一樣。寄出後，今天不會再自動寄。';

  @override
  String get uiAppSendTestMonth => '內容和平常寄的一樣。這一封就算這個月的月報，這個月不會再寄。';

  @override
  String get uiAppSendTestGo => '寄出';

  @override
  String get uiAppSendTestDone => '寄出了。沒看到的話，找一下垃圾信匣';

  @override
  String get uiAppSendTestBusy => '正在寄，過一下再看信箱';

  @override
  String uiAppSendTestFailed(Object reason) {
    return '沒有寄出：$reason';
  }

  @override
  String get uiAppSendTestNoMail => '這個網站還沒有設定寄信服務';

  @override
  String get uiAppSendTestUnsure => '沒有收到回應，不確定有沒有寄出。先看信箱，再決定要不要重寄';

  @override
  String get uiAppSendTestAdmin => '想先看看信的樣子，可以請網站管理員寄一封測試信。';

  @override
  String uiAppSettingsDevices(Object count) {
    return '$count 台裝置登入中';
  }

  @override
  String get uiAppSettingsMailHint => '到了時間，把收支報表寄到你的信箱';

  @override
  String get uiAppSettingsMailNone => '沒有寄送';

  @override
  String uiAppSettingsMailCount(Object count) {
    return '$count 份寄送中';
  }

  @override
  String get uiAppSettingsPush => '手機通知';

  @override
  String get uiAppSettingsPushHint => '帳單、預算和股利有消息時，通知這支手機';

  @override
  String get uiAppPushPhone => '這支手機';

  @override
  String get uiAppPushSwitch => '在這支手機通知我';

  @override
  String get uiAppPushSwitchHint => '帳單、預算、股利和共用帳本有消息時會跳出來，不會寫出金額。';

  @override
  String get uiAppPushNotAsked => '還沒有按「允許」，所以沒有打開。';

  @override
  String uiAppPushFailed(Object reason) {
    return '還沒有打開：$reason';
  }

  @override
  String get uiAppPushTurnedOn => '這支手機會通知你';

  @override
  String get uiAppPushTurnedOff => '這支手機不再通知';

  @override
  String get uiAppPushTestSent => '傳出去了，看看有沒有跳出來';

  @override
  String get uiAppPushTestUnsure => '沒收到回應，不確定有沒有傳出去。看看手機有沒有跳出通知。';

  @override
  String get uiAppPushClosed => '目前無法在這支手機開啟推播。你仍可在 App 內查看提醒。';

  @override
  String get uiAppPushClosedShort => '暫時無法使用';

  @override
  String get uiAppPushBlocked => '手機擋住了 AssetPilot 的通知。到系統設定打開「允許通知」，再回到這裡。';

  @override
  String get uiAppPushBlockedShort => '被手機擋住';

  @override
  String get uiAppPushOpenSettings => '打開系統設定';

  @override
  String uiAppPushLedgerStuck(Object name) {
    return '沒有換到「$name」，所以沒有打開通知的頁面';
  }

  @override
  String get uiAppPushKindsHint => '和網頁版共用，每一台打開通知的裝置都會收到。';

  @override
  String uiAppPushPhoneName(Object system) {
    return 'AssetPilot App（$system）';
  }

  @override
  String get uiAppPushRemoveAgain => '想再收到，打開「在這支手機通知我」就好';

  @override
  String get uiAppPushOtherPhones =>
      '別支手機的 App 不會列在這裡。不想讓它收到通知，到「帳號與安全」把那支手機登出。';

  @override
  String get uiAppPushWebClosed => '目前無法開啟瀏覽器通知。';

  @override
  String get uiAppPushTestWeb => '傳送測試通知到瀏覽器';

  @override
  String get uiAppPushTestWebHint => '測試通知只會傳到上面的瀏覽器，不會傳到手機 App。';

  @override
  String get uiAppPushTestNone => '沒有裝置收得到通知，可能已經被拿掉了。先打開通知，再試一次。';

  @override
  String get uiAppSettingsCaptureHint => '把刷卡通知變成等你確認的草稿';

  @override
  String get uiAppSettingsWidget => '桌面小工具隱藏金額';

  @override
  String get uiAppSettingsWidgetHint => '和 App 裡的隱藏金額分開設定';

  @override
  String get uiAppSettingsVersionHint => '現在是哪一版、更新了什麼';

  @override
  String get uiAppSettingsReauth =>
      '為了安全，要先確認是你本人。請重新登入，五分鐘內回到這裡再做一次。這次什麼都還沒有改。';

  @override
  String get uiAppConfirmTitle => '先確認是你本人';

  @override
  String get uiAppCodesSave => '存成檔案';

  @override
  String get uiAppCodesSaved => '已存成檔案';

  @override
  String get uiAppCodesCopyFailed => '沒有複製成功，請改存成檔案，或自己抄下來。';

  @override
  String get uiAppCodesWait => '還沒複製也沒存成檔案。關掉後就看不到了，已經抄下來了嗎？';

  @override
  String get uiAppLinkGoogleWhy =>
      '綁定後可以用這個 Google 帳號登入。會打開 Google 的頁面，選好帳號後回到這裡。';

  @override
  String get uiAppLinkGoogleGo => '選擇 Google 帳號';

  @override
  String get uiAppLinkGoogleWait =>
      '請在瀏覽器選好 Google 帳號，完成後會回到這裡。瀏覽器已經關掉的話，按「取消」再選一次。';

  @override
  String get uiAppConfirmWhy =>
      '這件事很重要，要先確認是你本人。會打開瀏覽器，請登入同一個帳號，完成後回到這裡繼續。這一頁的內容都會留著。';

  @override
  String get uiAppConfirmGoogle => '用 Google 確認';

  @override
  String get uiAppConfirmWaitClosed => '瀏覽器已經關掉的話，按「取消」再確認一次。';

  @override
  String get uiAppConfirmOtherTitle => '剛才登入的是另一個帳號';

  @override
  String uiAppConfirmOtherHint(Object email) {
    return 'App 裡還是原本的帳號，什麼都沒有改。請改用 $email 這個帳號再確認一次。';
  }

  @override
  String get uiAppConfirmPasskeyHint => '可能是取消了，或等超過五分鐘。什麼都沒有改，再確認一次就可以。';

  @override
  String get uiAppConfirmUnread => '還不能確認身分';

  @override
  String get uiAppSettingsOpenWeb => '打開瀏覽器';

  @override
  String get uiAppSettingsPasskeyWeb =>
      '這件事要在瀏覽器裡做，會先離開 App。登入後按「新增 Passkey」，再用指紋、臉部或螢幕鎖確認。做完回到 App 就看得到。';

  @override
  String get uiAppSettingsCodesUnread => '讀不到復原碼的狀態';

  @override
  String get uiAppSettingsCountries =>
      'TW=台灣,JP=日本,US=美國,CN=中國,HK=香港,MO=澳門,KR=南韓,SG=新加坡,MY=馬來西亞,TH=泰國,VN=越南,PH=菲律賓,ID=印尼,IN=印度,AU=澳洲,NZ=紐西蘭,CA=加拿大,GB=英國,DE=德國,FR=法國,NL=荷蘭,IE=愛爾蘭,CH=瑞士,AT=奧地利,BE=比利時,IT=義大利,ES=西班牙,PT=葡萄牙,SE=瑞典,NO=挪威,FI=芬蘭,DK=丹麥,PL=波蘭,CZ=捷克,TR=土耳其,AE=阿拉伯聯合大公國,BR=巴西,MX=墨西哥,RU=俄羅斯,UA=烏克蘭,IL=以色列,ZA=南非';

  @override
  String get uiAppSettingsZoneSearch => '搜尋時區，例如日本或 Tokyo';

  @override
  String get uiAppSettingsPinnedHint => '選幣別時排在最前面';

  @override
  String get uiAppSettingsPinnedBody => '選好的會排在幣別清單最前面。台幣一定會在裡面。';

  @override
  String get uiAppSettingsPinnedSaved => '常用幣別改好了';

  @override
  String uiAppSettingsOwns(Object names) {
    return '你是「$names」的擁有者。要先把它交給其他成員，或刪除這本帳，才能刪除帳號。';
  }

  @override
  String get uiAppSettingsOwnsGo => '去看帳本';

  @override
  String get uiAppSettingsDeleteUnsure =>
      '沒收到回應，不確定刪除了沒有。關掉 App 再打開，要你重新登入的話，就是已經刪除。';

  @override
  String get uiAppSettingsLedgersHint => '按「切換」馬上換過去。點一本可以看有誰、能做什麼。';

  @override
  String get uiAppSettingsSwitch => '切換';

  @override
  String uiAppSettingsSwitchTo(Object name) {
    return '切換到「$name」';
  }

  @override
  String uiAppSettingsNowUsing(Object name) {
    return '現在用「$name」記帳';
  }

  @override
  String uiAppSettingsNowViewing(Object name) {
    return '現在看的是「$name」，你只能看，不能修改';
  }

  @override
  String uiAppSettingsMemberMe(Object name) {
    return '$name（你）';
  }

  @override
  String get uiAppSettingsLedgerNameHint => '例如「我們家」。之後可以再改。';

  @override
  String uiAppSettingsLedgerCreated(Object name) {
    return '「$name」建立好了，現在用這本記帳';
  }

  @override
  String get uiAppSettingsRename => '改名';

  @override
  String get uiAppSettingsRenameHint => '每一位成員看到的名稱都會一起改。';

  @override
  String uiAppSettingsRenamed(Object name) {
    return '已改名為「$name」';
  }

  @override
  String get uiAppSettingsLogRenamed => '改了帳本名稱';

  @override
  String get uiAppSettingsLedgerTooOld =>
      '這個網站的伺服器版本比較舊，還不能改名或刪除帳本。請管理員更新伺服器後再試，帳本沒有改變。';

  @override
  String get uiAppSettingsLedgerEnd => '刪除這本帳';

  @override
  String get uiAppSettingsLedgerEndOthers =>
      '還有其他成員，現在不能刪除，也不能離開。想離開的話，點一位成員，選「把帳本交給這個人」。想刪除的話，要先移除其他成員。';

  @override
  String get uiAppSettingsLedgerEndAlone => '只剩你一個人，可以刪除。裡面的帳會全部永久刪除，不能復原。';

  @override
  String get uiAppSettingsLedgerDelete => '刪除帳本';

  @override
  String uiAppSettingsLedgerDeleteAsk(Object name) {
    return '刪除「$name」？';
  }

  @override
  String uiAppSettingsLedgerDeleteCount(Object count) {
    return '$count 筆交易，連同帳戶、分類、投資和照片，全部永久刪除';
  }

  @override
  String get uiAppSettingsLedgerDeleteAll => '讀不到有幾筆交易。所有交易、帳戶、分類、投資和照片都會永久刪除';

  @override
  String get uiAppSettingsLedgerDeleteForever => '刪除後不能復原，等待中的邀請也會一起取消';

  @override
  String get uiAppSettingsLedgerExport => '先匯出一份';

  @override
  String uiAppSettingsLedgerDeleteType(Object name) {
    return '輸入帳本名稱「$name」';
  }

  @override
  String get uiAppSettingsLedgerDeleteTypeHint => '輸入一樣的名稱，才能按刪除。';

  @override
  String get uiAppSettingsLedgerDeleteUnsure =>
      '沒收到回應，不確定刪除了沒有。清單裡沒有這本帳了，就是已經刪除。';

  @override
  String uiAppSettingsLedgerDeleted(Object name) {
    return '已刪除「$name」';
  }

  @override
  String get uiAppSettingsLedgerHasMembers =>
      '這本帳還有其他成員，還沒有刪除。請先移除他們，或把帳本交給別人。';

  @override
  String get uiAppAdminMailAsk => '寄一封測試信？';

  @override
  String get uiAppAdminMailWhat => '內容只有兩句話，說明寄信設定正確，沒有任何帳目。';

  @override
  String get uiAppAdminPhoneHint => 'Android 和 iPhone App 跳出來的通知。';

  @override
  String get uiAppAdminPhoneTry => '到「手機通知」試一則';

  @override
  String get uiAppAdminPhoneHowTo =>
      '在主機的環境變數填好金鑰，再重新啟動伺服器。FCM 開頭的給 Android 用，APNS 開頭的給 iPhone 用，可以只設定一種。';

  @override
  String get uiAppAdminReportAsk => '現在就寄一次？';

  @override
  String get uiAppAdminReportUsers => '讀不到使用者名單，要先讀到才能新增。';

  @override
  String uiAppAdminReportEarlier(Object when) {
    return '剛才那一份（$when）其實已經新增好了，在清單裡。還要再加這一份的話，再按一次。';
  }

  @override
  String get uiAppAdminAiNeed => '這一欄要填。';

  @override
  String get uiAppAdminAiTestUnsure => '沒收到回應，不確定有沒有連上。測試不會改到設定，可以再測一次。';

  @override
  String get uiAppAdminLoginsExported => '已下載登入紀錄';

  @override
  String get uiAppAdminExportFailed => '檔案沒有下載完，什麼都沒有存下來。確認網路正常後再試一次。';

  @override
  String get uiAppAdminCertsReplaceAsk => '換掉現在放的檔案？';

  @override
  String get uiAppAdminCertsReplaceOld => '原本的會被蓋掉，這裡拿不回來。先確認手上另外留了一份。';

  @override
  String get uiAppAdminCertsReplaceCheck => '格式不對，或憑證和私鑰不相配，就不會換。';

  @override
  String get uiAppAdminCertsMasked => '貼上後只看得到圓點。';

  @override
  String uiBoardSaved(Object year) {
    return '$year 年到現在存下';
  }

  @override
  String uiBoardOverspent(Object year) {
    return '$year 年到現在多花了';
  }

  @override
  String uiBoardRate(Object rate) {
    return '存下收入的 $rate';
  }

  @override
  String get uiBoardIncomeWithDividends => '收入（含現金股利）';

  @override
  String get uiBoardDividendNote => '收入含現金股利。報表和首頁的收入只算記帳的，不含股利。';

  @override
  String get uiBoardSpentMore => '支出比收入多';

  @override
  String get uiBoardNoIncome => '今年還沒有收入的紀錄';

  @override
  String get uiBoardPersonal => '只看你自己的個人帳本，切換帳本也不會變。';

  @override
  String get uiBoardChart => '每月的收入與支出';

  @override
  String get uiBoardFlow => '每月收支';

  @override
  String uiBoardFlowLabel(Object year) {
    return '$year 年每月收支';
  }

  @override
  String get uiBoardSavingRate => '儲蓄率';

  @override
  String get uiBoardStock => '每月資產與負債';

  @override
  String get uiBoardStockNote => '每個月底的金額，最近一個月是現在。';

  @override
  String uiBoardStockLabel(Object year) {
    return '$year 年每月資產與負債';
  }

  @override
  String get uiBoardYearChange => '今年增減';

  @override
  String get uiBoardYearRatio => '增減比例';

  @override
  String get uiBoardAsset => '資產，還沒扣欠款';

  @override
  String get uiBoardDebt => '負債';

  @override
  String get uiBoardOtherAccounts => '證券與其他帳戶';

  @override
  String get uiBoardGrowth => '總資產月成長';

  @override
  String get uiBoardExpand => '全部展開';

  @override
  String get uiBoardCollapse => '全部收合';

  @override
  String get uiBoardEmpty => '今年還沒有紀錄';

  @override
  String get uiBoardEmptyHint => '記了收支或新增帳戶，就會看到每個月的變化。';

  @override
  String uiBoardPricesPending(Object months) {
    return '＊正在查月底的收盤價，$months先用現在的股價算，查好會自動更新。';
  }

  @override
  String uiBoardPricesMissing(Object months) {
    return '＊$months有股票沒有月底的收盤價，用現在的股價算。';
  }

  @override
  String get uiChartShowTable => '看表格';

  @override
  String get uiChartShowChart => '看圖';

  @override
  String get uiChartEmpty => '這段期間沒有資料';

  @override
  String get uiChartDate => '日期';

  @override
  String get uiChartItem => '項目';

  @override
  String get uiChartAmount => '金額';

  @override
  String get uiChartShare => '占比';

  @override
  String get uiChartTotal => '合計';

  @override
  String get uiChartIncome => '收入';

  @override
  String get uiChartExpense => '支出';

  @override
  String get uiChartNet => '結餘';

  @override
  String uiChartMonth(Object month) {
    return '$month月';
  }

  @override
  String uiChartHeatSummary(
    Object count,
    Object total,
    Object day,
    Object most,
  ) {
    return '有花錢的日子 $count 天，合計 $total。最多的是 $day，$most';
  }

  @override
  String uiChartSpentDays(Object count) {
    return '$count 天有花錢';
  }

  @override
  String get uiChartNoSpend => '沒有花錢';

  @override
  String get uiChartNoSpendYet => '還沒有支出';

  @override
  String get uiChartNotYet => '還沒到';

  @override
  String get uiChartLess => '少';

  @override
  String get uiChartMore => '多';

  @override
  String get uiChartNoIncome => '沒有收入';

  @override
  String get uiChartNoIncomeYet => '還沒有收入';

  @override
  String uiChartIncomeDays(Object count) {
    return '$count 天有收入';
  }

  @override
  String uiChartHeatIncomeSummary(
    Object count,
    Object total,
    Object day,
    Object most,
  ) {
    return '有收入的日子 $count 天，合計 $total。最多的是 $day，$most';
  }

  @override
  String get uiChartNow => '這段期間';

  @override
  String get uiChartChange => '增減';

  @override
  String uiRouteMonthLeft(Object month) {
    return '$month 月還能花';
  }

  @override
  String uiRoutePerDay(Object amount, Object days) {
    return '平均每天約 $amount，還有 $days 天';
  }

  @override
  String uiRouteDaysLeft(Object days) {
    return '還有 $days 天';
  }

  @override
  String get uiRouteOverTitle => '本月超出';

  @override
  String get uiRouteWillOverTitle => '本月預計超出';

  @override
  String get uiRouteWhichCategories => '看是哪些分類';

  @override
  String get uiRouteBalance => '本月結餘';

  @override
  String uiRouteMonthBalance(Object month) {
    return '$month 月結餘';
  }

  @override
  String get uiRouteSetBudget => '設定預算，就能看到還能花多少';

  @override
  String get uiRouteFirstEntry => '記下第一筆，就會看到這個月的狀況';

  @override
  String get uiRouteNoEntry => '這個月還沒有紀錄';

  @override
  String get uiRouteSoFar => '到今天為止的收入減支出';

  @override
  String get uiRoutePastPlain => '整個月的收入減支出';

  @override
  String uiRoutePastUnder(Object amount) {
    return '比預算少花 $amount';
  }

  @override
  String uiRoutePastOver(Object amount) {
    return '比預算多花 $amount';
  }

  @override
  String get uiRouteCanSpendShort => '還能花';

  @override
  String get uiRouteSpent => '已花';

  @override
  String get uiRouteFixed => '固定支出先留';

  @override
  String uiRouteTable(Object month) {
    return '$month 月每天的累計花費';
  }

  @override
  String get uiHomeTitle => '首頁';

  @override
  String get uiHomeUncategorized => '沒有分類';

  @override
  String get uiHomeAllHidden => '模組都關掉了，按下面的「編輯首頁」打開';

  @override
  String uiHomeUpdated(Object time) {
    return '更新於 $time';
  }

  @override
  String get uiHomeRecentAll => '全部交易';

  @override
  String get uiHomeRecentEmpty => '這個月還沒有交易';

  @override
  String get uiHomeRecentEmptyPast => '這個月沒有交易';

  @override
  String get uiHomeSpendingTitle => '花在哪裡';

  @override
  String get uiHomeSpendingEmpty => '記了支出就會出現分類';

  @override
  String get uiHomeSpendingEmptyIncome => '記了收入就會出現分類';

  @override
  String uiHomeSpendingExpenseMoreSame(Object amount) {
    return '比上月同期多花 $amount';
  }

  @override
  String uiHomeSpendingExpenseLessSame(Object amount) {
    return '比上月同期少花 $amount';
  }

  @override
  String uiHomeSpendingExpenseMoreLast(Object amount) {
    return '比上個月多花 $amount';
  }

  @override
  String uiHomeSpendingExpenseLessLast(Object amount) {
    return '比上個月少花 $amount';
  }

  @override
  String uiHomeSpendingIncomeMoreSame(Object amount) {
    return '比上月同期多收 $amount';
  }

  @override
  String uiHomeSpendingIncomeLessSame(Object amount) {
    return '比上月同期少收 $amount';
  }

  @override
  String uiHomeSpendingIncomeMoreLast(Object amount) {
    return '比上個月多收 $amount';
  }

  @override
  String uiHomeSpendingIncomeLessLast(Object amount) {
    return '比上個月少收 $amount';
  }

  @override
  String get uiHomeSpendingEqualSame => '和上月同期一樣';

  @override
  String get uiHomeSpendingEqualLast => '和上個月一樣';

  @override
  String get uiHomeSpendingVersus => '和上月比';

  @override
  String get uiHomeSpendingNew => '上月沒有';

  @override
  String get uiHomeSpendingSame => '相同';

  @override
  String get uiHomeNetWorthTitle => '總資產';

  @override
  String get uiHomeNetWorthStocks => '投資';

  @override
  String get uiHomeNetWorthDebt => '信用卡欠款';

  @override
  String get uiHomeNetWorthTrendFailed => '走勢暫時讀不到';

  @override
  String get uiHomeNetWorthFirstMonth => '下個月就能看到和上月底的差別';

  @override
  String get uiHomeNetWorthEmpty => '加入帳戶，就能看到總共有多少';

  @override
  String get uiHomeNetWorthAdd => '新增帳戶';

  @override
  String uiHomeNetWorthUnpriced(Object count) {
    return '不含 $count 檔沒有價格的股票';
  }

  @override
  String uiHomeNetWorthNoRate(Object currencies) {
    return '不含 $currencies，還沒有匯率';
  }

  @override
  String get uiHomeBalanceNet => '本月結餘';

  @override
  String get uiHomeBalanceIncome => '本月收入';

  @override
  String get uiHomeBalanceExpense => '本月支出';

  @override
  String get uiHomeBalanceIncomePast => '收入';

  @override
  String get uiHomeBalanceExpensePast => '支出';

  @override
  String get uiHomeUpcomingTitle => '接下來 7 天';

  @override
  String get uiHomeUpcomingLink => '固定收支';

  @override
  String uiHomeUpcomingCount(Object count) {
    return '$count 筆';
  }

  @override
  String uiHomeUpcomingOut(Object amount) {
    return '要付 $amount';
  }

  @override
  String uiHomeUpcomingIn(Object amount) {
    return '會收到 $amount';
  }

  @override
  String uiHomeUpcomingMore(Object count) {
    return '還有 $count 筆';
  }

  @override
  String get uiHomeUpcomingEmpty => '接下來 7 天沒有要付的錢';

  @override
  String get uiHomeHeatmapCalendar => '行事曆';

  @override
  String get uiHomeHeatmapOpen => '看這天';

  @override
  String get uiHomeInvestEmpty => '加入持股，就能看到市值和損益';

  @override
  String get uiHomeInvestAdd => '新增持股';

  @override
  String get uiHomeGoalsLink => '全部目標';

  @override
  String get uiHomeGoalsEmpty => '訂一個目標，看每天存到哪裡';

  @override
  String get uiHomeGoalsAdd => '新增目標';

  @override
  String uiHomeGoalsLeft(Object amount) {
    return '還差 $amount';
  }

  @override
  String uiHomeGoalsDays(Object days) {
    return '還有 $days 天';
  }

  @override
  String uiHomeGoalsBehind(Object amount) {
    return '進度少 $amount';
  }

  @override
  String uiHomeGoalsOverdue(Object date) {
    return '已過 $date';
  }

  @override
  String get uiHomeGoalsDone => '已達成';

  @override
  String uiHomeGoalsMore(Object count) {
    return '還有 $count 個目標';
  }

  @override
  String get uiHomeTodoLook => '看帳戶';

  @override
  String get uiHomeTodoFix => '去處理';

  @override
  String get uiHomeTodoConfirm => '去確認';

  @override
  String get uiHomeTodoSort => '去分類';

  @override
  String uiHomeTodoUncategorized(Object count) {
    return '$count 筆沒有分類';
  }

  @override
  String uiHomeTodoMore(Object count) {
    return '還有 $count 件';
  }

  @override
  String uiHomeStaleOffline(Object time) {
    return '連不上網路，這是 $time 的內容';
  }

  @override
  String uiHomeStaleFailed(Object time) {
    return '暫時讀不到最新的資料，這是 $time 的內容';
  }

  @override
  String get uiHomeWelcomeTitle => '先記一筆今天花的錢';

  @override
  String get uiHomeWelcomeHint => '之前用別的方式記帳，也可以把檔案匯入。';

  @override
  String get uiHomeWelcomeAdd => '記第一筆';

  @override
  String get uiHomeWelcomeImport => '匯入以前的紀錄';

  @override
  String get uiHomeWelcomeViewer => '這本帳還沒有紀錄';

  @override
  String get uiHomePresetDaily => '每天記帳';

  @override
  String get uiHomePresetAssets => '看資產';

  @override
  String get uiHomePresetSimple => '簡單';

  @override
  String uiHomeEditTop(Object name) {
    return '把$name移到最上面';
  }

  @override
  String get uiHomeEditSaved => '首頁已更新';

  @override
  String get uiHomeEditUndone => '已復原';

  @override
  String get uiHomeEditSuggestInvest => '你有持股，打開就能看到市值和損益';

  @override
  String get featuresGoalsSavingsTitle => '存錢目標';

  @override
  String get featuresGoalsEditGoal => '編輯目標';

  @override
  String get featuresGoalsNewGoal => '新增存錢目標';

  @override
  String get featuresGoalsTargetDateLabel => '目標日期';

  @override
  String get featuresGoalsRateLabel => '年利率（%）';

  @override
  String get featuresGoalsLinkNone => '不綁定';

  @override
  String featuresGoalsLinkAccount(Object name) {
    return '帳戶：$name';
  }

  @override
  String featuresGoalsLinkCategory(Object name) {
    return '分類：$name';
  }

  @override
  String get featuresGoalsMonthlyPayment => '每月應繳';

  @override
  String get featuresGoalsTotalPayment => '還款總額';

  @override
  String get featuresGoalsRemainingBalance => '剩餘本金';

  @override
  String get featuresGoalsFinalDue => '最後一期';

  @override
  String get featuresGoalsScheduleTitleFallback => '攤還表';

  @override
  String get featuresSmartAssistDismiss => '不再提示';

  @override
  String get featuresSmartAssistCreateRecurring => '設為固定收支';

  @override
  String get featuresTransactionsScanningReceipt => '辨識中…';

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
  String get uiTxExport => '匯出';

  @override
  String get uiTxExportHint => '把目前篩選的結果存成 CSV 檔';

  @override
  String get uiTxExportChanging => '剛才一直有人在改帳，檔案可能會少幾筆，所以沒有匯出。等一下再試一次。';

  @override
  String get uiTxSelect => '選取';

  @override
  String get uiTxChosenCategory => '指定的分類';

  @override
  String get uiTxTypeAll => '全部';

  @override
  String get uiTxSortLabel => '排序';

  @override
  String get uiTxSortDate_desc => '日期由新到舊';

  @override
  String get uiTxSortDate_asc => '日期由舊到新';

  @override
  String get uiTxSortAmount_desc => '金額由大到小';

  @override
  String get uiTxSortAmount_asc => '金額由小到大';

  @override
  String get uiTxTagModeLabel => '標籤的條件';

  @override
  String get uiTxTagAny => '有其中一個';

  @override
  String get uiTxTagAll => '每個都有';

  @override
  String get uiTxTagJoinAny => ' 或 ';

  @override
  String get uiTxTagJoinAll => ' 和 ';

  @override
  String get uiTxPresetMonth => '本月';

  @override
  String get uiTxPresetLastMonth => '上月';

  @override
  String get uiTxFrom => '從哪一天';

  @override
  String get uiTxTo => '到哪一天';

  @override
  String get uiTxReversed => '結束日期要在開始日期之後';

  @override
  String get uiTxNoConnection => '連不上伺服器，請確認網路後再試一次。';

  @override
  String get uiTxDelBody => '刪掉後救不回來。';

  @override
  String uiTxInvoiceIssued(Object date) {
    return '$date 開立';
  }

  @override
  String get uiTxInvoiceSameCategory => '和交易相同';

  @override
  String get uiTxInvoiceNetPaid => '實付';

  @override
  String get uiTxInvoiceUnbind => '解除綁定';

  @override
  String uiTxTagCount(Object count) {
    return '$count 個標籤';
  }

  @override
  String uiTxSeeMonth(Object month) {
    return '看 $month 月';
  }

  @override
  String get featuresTagsStatsCount => '筆數';

  @override
  String get uiTagsAdd => '新增標籤';

  @override
  String get uiTagsEdit => '編輯標籤';

  @override
  String get uiTagsIntro => '一筆帳只能有一個分類，但可以貼很多個標籤，例如「家用」「旅行」。只有支出和收入能貼。';

  @override
  String get uiTagsHead => '標籤';

  @override
  String uiTagsCount(Object count) {
    return '$count 筆';
  }

  @override
  String get uiTagsUnused => '還沒用過';

  @override
  String get uiTagsOff => '已停用';

  @override
  String get uiTagsOffHint => '記帳時選不到，以前貼的都還在。';

  @override
  String get uiTagsEmpty => '還沒有標籤';

  @override
  String get uiTagsEmptyViewer => '帳本的人新增之後，就會出現在這裡。';

  @override
  String get uiTagsSearch => '搜尋標籤';

  @override
  String uiTagsSearchNone(Object keyword) {
    return '找不到「$keyword」';
  }

  @override
  String get uiTagsFormName => '名稱';

  @override
  String get uiTagsFormNeedName => '請輸入名稱';

  @override
  String get uiTagsFormTooLong => '最多 30 個字';

  @override
  String uiTagsFormNameUsed(Object name) {
    return '已經有「$name」了，換一個名稱';
  }

  @override
  String uiTagsFormUsed(Object count) {
    return '有 $count 筆交易貼了它';
  }

  @override
  String get uiTagsFormActive => '記帳時可以選';

  @override
  String get uiTagsFormActiveHint => '關掉後選不到，以前貼的都還在。';

  @override
  String get uiTagsFormGone => '這個標籤已經被刪掉了';

  @override
  String get uiTagsDelTitle => '刪除這個標籤？';

  @override
  String uiTagsDelUsed(Object count) {
    return '會從 $count 筆交易拿掉這個標籤，交易本身不會刪除。';
  }

  @override
  String get uiTagsDelUnused => '沒有交易用到它。';

  @override
  String get uiTagsDelOff => '只是不想再看到它的話，改成停用就好，以前貼的會留著。';

  @override
  String get uiTagsStatsTitle => '標籤花了多少';

  @override
  String get uiTagsStatsPeriod => '期間';

  @override
  String get uiTagsStatsYear => '今年';

  @override
  String get uiTagsStatsMonth => '這個月';

  @override
  String get uiTagsStatsLastMonth => '上個月';

  @override
  String get uiTagsStatsThreeMonths => '最近三個月';

  @override
  String get uiTagsStatsAll => '全部';

  @override
  String get uiTagsStatsCustom => '自己選日期';

  @override
  String get uiTagsStatsFrom => '從';

  @override
  String get uiTagsStatsTo => '到';

  @override
  String get uiTagsStatsBadRange => '結束日期要在開始日期之後';

  @override
  String get uiTagsStatsPick => '只看這些標籤';

  @override
  String uiTagsStatsMore(Object count) {
    return '顯示全部 $count 個';
  }

  @override
  String get uiTagsStatsMode => '選了好幾個標籤時';

  @override
  String get uiTagsStatsAny => '有其中一個';

  @override
  String get uiTagsStatsAllOf => '全部都有';

  @override
  String get uiTagsStatsTotal => '合計（同一筆只算一次）';

  @override
  String get uiTagsStatsPerTag => '每個標籤';

  @override
  String get uiTagsStatsByMonth => '每個月用在哪些分類';

  @override
  String uiTagsStatsMonthTitle(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String get uiTagsStatsNone => '這段期間沒有貼標籤的交易';

  @override
  String get uiTagsStatsIncomeToo => '收入';

  @override
  String get uiTagsStatsNote =>
      '一筆交易貼了兩個標籤，兩個標籤都會算到，所以加起來可能比合計多。「不計入統計」的交易沒有算進來。';

  @override
  String get uiTagsStatsFailed => '這次沒有讀到，畫面是剛才的內容。';

  @override
  String get uiAppTagsDelUnread => '讀不到這個標籤有幾筆交易，先不刪。';

  @override
  String get uiAppTagsDelUnsure => '沒收到回應，不確定刪除了沒有。再試一次會先核對。';

  @override
  String get featuresStocksPerformanceFilterMarket => '市場';

  @override
  String get uiInvestRealized => '已賣出損益';

  @override
  String get uiInvestMarketValue => '市值';

  @override
  String uiInvestRecordCount(Object count) {
    return '$count 筆';
  }

  @override
  String get uiInvestRecordDividend => '股利';

  @override
  String uiInvestRecordAll(Object count) {
    return '看全部 $count 筆';
  }

  @override
  String get uiInvestRecordLess => '收起';

  @override
  String uiInvestSplitOthers(Object count) {
    return '其他 $count 檔';
  }

  @override
  String get uiInvestSplitTitle => '分布';

  @override
  String get uiInvestSplitStock => '個股';

  @override
  String get uiInvestSplitMarket => '市場';

  @override
  String get uiInvestSplitType => '類型';

  @override
  String get uiInvestDelTrade => '股數、成本和損益會重新計算。';

  @override
  String get uiInvestSaveForbidden => '你只能看這本帳本，不能修改。請擁有者調整權限。';

  @override
  String get uiInvestListStock => '股票';

  @override
  String get uiInvestListUnknownStock => '已選的股票';

  @override
  String get uiInvestListDate => '日期';

  @override
  String get uiInvestListAllDates => '全部日期';

  @override
  String uiInvestListYear(Object year) {
    return '$year 年';
  }

  @override
  String uiInvestListSince(Object date) {
    return '$date 以後';
  }

  @override
  String uiInvestListUntil(Object date) {
    return '$date 以前';
  }

  @override
  String get uiInvestListNoMatch => '沒有符合的紀錄';

  @override
  String get uiInvestListClear => '清除篩選';

  @override
  String uiInvestListFound(Object count) {
    return '符合的一共 $count 筆';
  }

  @override
  String uiInvestListTotal(Object count) {
    return '一共 $count 筆';
  }

  @override
  String get uiInvestListExport => '匯出 CSV';

  @override
  String get uiInvestListExported => '匯出好了';

  @override
  String get uiInvestListExportFailed => '暫時不能匯出，等一下再試一次。紀錄都還在。';

  @override
  String get uiInvestListExportOffline => '連不上網路，沒有匯出';

  @override
  String get uiInvestTradesCost => '費用與稅';

  @override
  String get uiInvestTradesPickNone => '選要刪除的紀錄';

  @override
  String uiInvestTradesPickAll(Object count) {
    return '選取全部 $count 筆';
  }

  @override
  String uiInvestTradesPicked(Object count) {
    return '已選 $count 筆';
  }

  @override
  String get uiInvestTradesStop => '取消選取';

  @override
  String uiInvestTradesDeleteTitle(Object count) {
    return '刪除這 $count 筆買賣？';
  }

  @override
  String get uiInvestTradesAllOrNone => '有一筆不能刪時，全部都不會刪。';

  @override
  String get uiInvestTradesChanged => '有幾筆剛才在別的地方改過，所以都沒有刪。請關掉後看過再決定。';

  @override
  String uiInvestTradesDeleted(Object count) {
    return '已刪除 $count 筆買賣';
  }

  @override
  String get uiInvestDivEmptyNoStock => '先加入股票，才能記股利。';

  @override
  String get uiInvestDivToHoldings => '到持股加入股票';

  @override
  String get uiInvestSoldThisYear => '今年';

  @override
  String get uiInvestSoldCount => '賣出';

  @override
  String get uiInvestPerfPeriod1m => '1月';

  @override
  String get uiInvestPerfPeriod3m => '3月';

  @override
  String get uiInvestPerfPeriod6m => '6月';

  @override
  String get uiInvestPerfPeriodYtd => '今年';

  @override
  String get uiInvestPerfPeriod1y => '1年';

  @override
  String get uiInvestPerfPeriod3y => '3年';

  @override
  String get uiInvestPerfLong1m => '近 1 個月';

  @override
  String get uiInvestPerfLong3m => '近 3 個月';

  @override
  String get uiInvestPerfLong6m => '近 6 個月';

  @override
  String get uiInvestPerfLongYtd => '今年到現在';

  @override
  String get uiInvestPerfLong1y => '近 1 年';

  @override
  String get uiInvestPerfLong3y => '近 3 年';

  @override
  String get uiInvestPerfCustom => '自訂';

  @override
  String get uiInvestPerfCustomTitle => '自訂期間';

  @override
  String get uiInvestPerfCustomHint => '一次最多看 3 年';

  @override
  String get uiInvestPerfApply => '看這段期間';

  @override
  String get uiInvestPerfErrorReversed => '結束要在開始之後';

  @override
  String get uiInvestPerfErrorLong => '一次最多看 3 年，請縮短一點';

  @override
  String uiInvestPerfMore(Object symbol) {
    return '比 $symbol 多賺';
  }

  @override
  String uiInvestPerfLess(Object symbol) {
    return '比 $symbol 少賺';
  }

  @override
  String uiInvestPerfPoints(Object points) {
    return '$points 個百分點';
  }

  @override
  String uiInvestPerfSame(Object symbol) {
    return '和 $symbol 差不多';
  }

  @override
  String get uiInvestPerfEarned => '總共賺了';

  @override
  String get uiInvestPerfLost => '總共賠了';

  @override
  String get uiInvestPerfUnknown => '資料還不夠，算不出這段期間的績效';

  @override
  String uiInvestPerfCompare(Object mine, Object symbol, Object theirs) {
    return '你 $mine，$symbol $theirs';
  }

  @override
  String uiInvestPerfBenchmarkFailed(Object symbol) {
    return '暫時查不到 $symbol 的股價，所以沒有比較。';
  }

  @override
  String uiInvestPerfBenchmarkMissing(Object symbol) {
    return '這段期間沒有 $symbol 的股價，所以沒有比較。';
  }

  @override
  String get uiInvestPerfRates => '報酬率';

  @override
  String get uiInvestPerfTwr => '選股成績';

  @override
  String get uiInvestPerfTwrHint =>
      '時間加權報酬率：不管你什麼時候加碼、加了多少，只看選的股票漲多少。和大盤比就是用這個。';

  @override
  String get uiInvestPerfIncomplete => '少了幾天的收盤價，只算得出一部分';

  @override
  String get uiInvestPerfXirr => '我的錢每年平均賺';

  @override
  String get uiInvestPerfXirrHint =>
      '年化報酬率（XIRR）：把每次投入的時間和金額都算進去，換成一年賺幾 %。期間不到一年時會放大，看看就好。';

  @override
  String get uiInvestPerfXirrMissing => '這段期間的買賣算不出來';

  @override
  String uiInvestPerfBenchmark(Object symbol) {
    return '大盤 $symbol';
  }

  @override
  String get uiInvestPerfBenchmarkHint => '同一段期間拿著不動的漲跌。只算股價，沒有加股利，也沒有扣手續費。';

  @override
  String get uiInvestPerfTrend => '市值和投入的錢';

  @override
  String get uiInvestPerfTrendHint => '投入的錢從開始那天的市值算起，兩條線的差距就是這段期間的賺賠。';

  @override
  String get uiInvestPerfPaidIn => '投入的錢';

  @override
  String get uiInvestPerfNoTrend => '這段期間還沒有足夠的資料';

  @override
  String get uiInvestPerfBreakdown => '這段期間賺賠';

  @override
  String uiInvestPerfAbout(Object currency) {
    return '約當 $currency';
  }

  @override
  String uiInvestPerfNoFx(Object currency) {
    return '還沒有 $currency 的匯率，沒有換算';
  }

  @override
  String get uiInvestPerfBookChange => '帳面損益的變化';

  @override
  String get uiInvestPerfDividends => '股利';

  @override
  String get uiInvestPerfFeesIncluded => '已經扣掉手續費與稅';

  @override
  String get uiInvestPerfStartValue => '開始時的市值';

  @override
  String get uiInvestPerfPutIn => '買進投入';

  @override
  String get uiInvestPerfTookOut => '賣出與股利拿回';

  @override
  String get uiInvestPerfNetFlow => '淨投入';

  @override
  String get uiInvestPerfEndValue => '結束時的市值';

  @override
  String get uiInvestPerfFlows => '錢的進出';

  @override
  String get uiInvestPerfNoFlows => '這段期間沒有買賣或股利';

  @override
  String get uiInvestPerfIn => '投入';

  @override
  String get uiInvestPerfOut => '拿回';

  @override
  String get uiInvestPerfMissing => '有些日子缺收盤價，選股成績和那幾天的市值可能不準。';

  @override
  String uiInvestPerfMissingMore(Object count) {
    return '等 $count 筆';
  }

  @override
  String get uiInvestPerfConvert => '換算成';

  @override
  String get uiInvestPerfConvertHint => '只換算賺賠的合計，匯出的檔案也會一起換算';

  @override
  String get uiInvestPerfNoConvert => '不換算';

  @override
  String get uiInvestPerfExportXlsx => '匯出 Excel';

  @override
  String get uiInvestPerfEmpty => '還沒有股票可以看績效';

  @override
  String get uiInvestPerfEmptyHint => '記下買進之後，就能和大盤比一比。';

  @override
  String get uiInvestFormUnread => '讀不到';

  @override
  String get uiAppStockNoData => '沒有資料';

  @override
  String get uiAppStockTotalValue => '總市值';

  @override
  String get uiAppStockDayPending => '正在查今天的漲跌…';

  @override
  String get uiAppStockNoDayChange => '今天的漲跌還沒有資料';

  @override
  String uiAppStockDayPartial(Object count) {
    return '少了 $count 檔的漲跌，還沒有資料';
  }

  @override
  String uiAppStockUnpricedNote(Object count) {
    return '不含 $count 檔沒有股價的股票';
  }

  @override
  String uiAppStockDividendNoRate(Object currency) {
    return '還沒有 $currency 的匯率，這些股利沒有算進去';
  }

  @override
  String uiAppStockMissingRateNote(Object count) {
    return '不含 $count 檔沒有匯率的股票';
  }

  @override
  String get uiAppStockTotalReturn => '總報酬（含股利）';

  @override
  String get uiAppStockTotalReturnParts => '帳面、已賣出、股利加總';

  @override
  String get uiAppStockTotalReturnSum => '上面三項相加';

  @override
  String get uiAppStockProfit => '帳面損益';

  @override
  String get uiAppStockProfitHint => '還沒賣。如果現在全賣，扣掉手續費和稅，大約賺賠多少';

  @override
  String get uiAppStockRealized => '已賣出損益';

  @override
  String get uiAppStockRealizedHint => '已經賣掉、確定的賺賠';

  @override
  String uiAppStockRealizedIn(Object year) {
    return '$year 年已賣出損益';
  }

  @override
  String get uiAppStockRealizedUnknown => '還沒有已賣出損益，所以先不算總報酬';

  @override
  String get uiAppStockDividend => '已領股利';

  @override
  String get uiAppStockDividendHint => '已經入帳的現金股利';

  @override
  String uiAppStockShares(Object count) {
    return '$count 股';
  }

  @override
  String get uiAppStockShareUnit => '股';

  @override
  String get uiAppStockShareCount => '股數';

  @override
  String get uiAppStockDelisted => '已下市';

  @override
  String uiAppStockStalePrice(Object date) {
    return '$date的價格';
  }

  @override
  String get uiAppStockNoPrice => '沒有股價';

  @override
  String get uiAppStockNoPriceHint => '還沒有股價，算不出市值和損益。可以按「更新股價」再查一次。';

  @override
  String get uiAppStockNoPriceDelisted => '已經下市，沒有股價，算不出市值和損益。';

  @override
  String get uiAppStockNoPriceReadOnly => '還沒有股價，算不出市值和損益。';

  @override
  String get uiAppStockNoRate => '沒有匯率';

  @override
  String get uiAppStockNoDay => '沒有漲跌資料';

  @override
  String get uiAppStockNeverHeld => '還沒有買賣';

  @override
  String get uiAppStockSortTitle => '排序';

  @override
  String uiAppStockSortAgain(Object order) {
    return '$order，再按一次反過來';
  }

  @override
  String uiAppStockSortIs(Object name, Object order) {
    return '排序：$name，$order';
  }

  @override
  String get uiAppStockSeePrice => '換看現價';

  @override
  String get uiAppStockSeeProfit => '換看損益';

  @override
  String get uiAppStockMarketValue => '市值';

  @override
  String get uiAppStockReturnRate => '報酬率';

  @override
  String get uiAppStockDayChange => '今天漲跌';

  @override
  String get uiAppStockSymbol => '股票代號';

  @override
  String get uiAppStockSymbolOrName => '股票代號或名稱';

  @override
  String get uiAppStockEmpty => '記下買進，就能看到市值和損益';

  @override
  String get uiAppStockEmptyHint => '先加入一檔股票，再記買進。';

  @override
  String get uiAppStockEmptyReadOnly => '這本帳本還沒有股票。';

  @override
  String get uiAppStockAddStock => '加入股票';

  @override
  String get uiAppStockAddStockHint => '還沒有買，先放進清單';

  @override
  String get uiAppStockAddTitle => '要記什麼';

  @override
  String uiAppStockAddedStock(Object name) {
    return '已加入 $name';
  }

  @override
  String uiAppStockSavedStock(Object name) {
    return '已改好 $name';
  }

  @override
  String get uiAppStockEditStock => '改名稱與類型';

  @override
  String get uiAppStockNoMatch => '沒有符合的股票';

  @override
  String uiAppStockNoMatchHint(Object query) {
    return '找不到「$query」。可以試試代號或名稱的一部分。';
  }

  @override
  String get uiAppStockHoldings => '持股';

  @override
  String get uiAppStockTrades => '交易';

  @override
  String get uiAppStockDividends => '股利';

  @override
  String get uiAppStockProfitTab => '損益';

  @override
  String get uiAppStockPlans => '定期定額';

  @override
  String uiAppStockSoldOut(Object count) {
    return '目前沒有持股 $count 檔';
  }

  @override
  String get uiAppStockHide => '收起';

  @override
  String get uiAppStockShow => '展開';

  @override
  String get uiAppStockHideSold => '收起沒有持股的股票';

  @override
  String get uiAppStockShowSold => '展開沒有持股的股票';

  @override
  String get uiAppStockUpdatePrices => '更新股價';

  @override
  String get uiAppStockUpdatingPrices => '更新中';

  @override
  String uiAppStockPricesUpdated(Object count) {
    return '$count 檔股價更新好了';
  }

  @override
  String uiAppStockPricesPartly(Object count, Object names) {
    return '更新了 $count 檔。查不到的保留原本的價格：$names';
  }

  @override
  String get uiAppStockPricesFailed => '暫時查不到股價，保留原本的價格，等一下再試一次';

  @override
  String get uiAppStockNothingToUpdate => '沒有需要更新的股票，已下市的不會查';

  @override
  String get uiAppStockSettings => '股票設定';

  @override
  String get uiAppStockSettingsHint => '漲跌顏色、手續費、稅率、下市';

  @override
  String get uiAppStockSearch => '搜尋股票名稱或代號';

  @override
  String get uiAppStockSearchClose => '關閉搜尋';

  @override
  String get uiAppStockReadOnly => '唯讀';

  @override
  String get uiAppStockMyProfit => '我的帳面損益';

  @override
  String uiAppStockPriceIs(Object price) {
    return '現價 $price';
  }

  @override
  String uiAppStockUpSpoken(Object amount) {
    return '上漲 $amount';
  }

  @override
  String uiAppStockDownSpoken(Object amount) {
    return '下跌 $amount';
  }

  @override
  String get uiAppStockAvgCost => '平均成本';

  @override
  String get uiAppStockShareOfAll => '占全部股票';

  @override
  String get uiAppStockSellNet => '現在賣出，大約拿回';

  @override
  String get uiAppStockDividendRate => '含股利報酬率';

  @override
  String get uiAppStockChart => '股價走勢';

  @override
  String get uiAppStockMyCost => '我的成本';

  @override
  String get uiAppStockChartTwOnly => '走勢圖目前只有台股。';

  @override
  String get uiAppStockChartFailed => '暫時讀不到股價走勢';

  @override
  String get uiAppStockChartEmpty => '這段期間沒有股價';

  @override
  String get uiAppStockRange => '期間';

  @override
  String get uiAppStockSpan1m => '近 1 個月';

  @override
  String get uiAppStockSpan3m => '近 3 個月';

  @override
  String get uiAppStockSpan6m => '近 6 個月';

  @override
  String get uiAppStockSpan1y => '近 1 年';

  @override
  String get uiAppStockSpanAll => '這段期間';

  @override
  String get uiAppStockRange1m => '1月';

  @override
  String get uiAppStockRange3m => '3月';

  @override
  String get uiAppStockRange6m => '6月';

  @override
  String get uiAppStockRangeYtd => '今年';

  @override
  String get uiAppStockRange1y => '1年';

  @override
  String get uiAppStockRangeAll => '全部';

  @override
  String uiAppStockRangeUp(Object range, Object percent) {
    return '$range漲了 $percent';
  }

  @override
  String uiAppStockRangeDown(Object range, Object percent) {
    return '$range跌了 $percent';
  }

  @override
  String uiAppStockRangeFlat(Object range) {
    return '$range持平';
  }

  @override
  String get uiAppStockStockGone => '這檔股票已經不在清單裡';

  @override
  String get uiAppStockStockGoneHint => '可能在別的地方刪掉了。';

  @override
  String uiAppStockStockMenu(Object name) {
    return '$name 的更多動作';
  }

  @override
  String get uiAppStockRecordBuy => '記買進';

  @override
  String get uiAppStockRecordSell => '記賣出';

  @override
  String get uiAppStockRecordDividend => '記股利';

  @override
  String get uiAppStockRecords => '紀錄';

  @override
  String get uiAppStockNoRecords => '還沒有買賣或股利紀錄';

  @override
  String get uiAppStockRecordsFailed => '讀不到買賣和股利紀錄';

  @override
  String uiAppStockCountRecords(Object count) {
    return '$count 筆';
  }

  @override
  String uiAppStockBoughtShares(Object count) {
    return '買進 $count 股';
  }

  @override
  String uiAppStockSoldShares(Object count) {
    return '賣出 $count 股';
  }

  @override
  String get uiAppStockDayTrade => '現股當沖';

  @override
  String get uiAppStockDayTradeHint => '同一天、同一個帳戶先買再賣，交易稅減半';

  @override
  String get uiAppStockFromDividend => '股利產生';

  @override
  String get uiAppStockFromDividendHint => '這一筆是股利產生的，請從股利紀錄修改。';

  @override
  String get uiAppStockFree => '配股';

  @override
  String get uiAppStockCashDividend => '現金股利';

  @override
  String uiAppStockPlusShares(Object count) {
    return '配股 $count 股';
  }

  @override
  String uiAppStockReinvested(Object count) {
    return '再投入買 $count 股';
  }

  @override
  String get uiAppStockWaiting => '等入帳';

  @override
  String get uiAppStockBuy => '買進';

  @override
  String get uiAppStockSell => '賣出';

  @override
  String uiAppStockInCurrency(Object what, Object currency) {
    return '$what（$currency）';
  }

  @override
  String get uiAppStockPriceEach => '每股價格';

  @override
  String get uiAppStockPickStock => '選一檔股票';

  @override
  String get uiAppStockSellAll => '全部賣出';

  @override
  String get uiAppStockOneLot => '1 張（1,000 股）';

  @override
  String uiAppStockCloseOn(Object date, Object price) {
    return '用$date的價格 $price';
  }

  @override
  String uiAppStockUsePrice(Object price) {
    return '用現價 $price';
  }

  @override
  String get uiAppStockFee => '手續費';

  @override
  String get uiAppStockTax => '交易稅';

  @override
  String get uiAppStockAuto => '自動';

  @override
  String get uiAppStockAutoLater => '自動計算';

  @override
  String get uiAppStockBackToAuto => '改回自動';

  @override
  String get uiAppStockOldAccount => '原本的帳戶（已停用或刪除）';

  @override
  String uiAppStockAmountIs(Object amount) {
    return '成交 $amount';
  }

  @override
  String uiAppStockFeeIs(Object amount) {
    return '手續費 $amount';
  }

  @override
  String uiAppStockTaxIs(Object amount) {
    return '稅 $amount';
  }

  @override
  String get uiAppStockYouPay => '要付';

  @override
  String get uiAppStockYouGet => '會拿回';

  @override
  String get uiAppStockAboutOutcome => '大約賺賠';

  @override
  String get uiAppStockNeedStock => '選一檔股票';

  @override
  String get uiAppStockNeedShares => '輸入大於 0 的股數';

  @override
  String get uiAppStockNeedPrice => '輸入大於 0 的價格';

  @override
  String get uiAppStockFeeInvalid => '手續費要是 0 以上的數字';

  @override
  String get uiAppStockTaxInvalid => '交易稅要是 0 以上的數字';

  @override
  String uiAppStockTooMany(Object count) {
    return '超過持股，這天最多可以賣 $count 股';
  }

  @override
  String get uiAppStockLoadingRecords => '還在讀取之前的紀錄，讀到就會存';

  @override
  String get uiAppStockRecordsNeeded => '讀不到帳戶或之前的紀錄，要先讀到才能存。內容都留著，等一下再按一次。';

  @override
  String get uiAppStockFormLoadFailed => '讀不到帳戶或之前的紀錄，要先讀到才能存。';

  @override
  String uiAppStockSavedBuy(Object name, Object count) {
    return '已記 $name 買進 $count 股';
  }

  @override
  String uiAppStockSavedSell(Object name, Object count) {
    return '已記 $name 賣出 $count 股';
  }

  @override
  String uiAppStockSavedEdit(Object name) {
    return '已改好 $name';
  }

  @override
  String uiAppStockSavedDividend(Object name) {
    return '已記 $name 股利';
  }

  @override
  String get uiAppStockDeleteBuy => '刪除這筆買進？';

  @override
  String get uiAppStockDeleteSell => '刪除這筆賣出？';

  @override
  String uiAppStockDeleteTradeHint(
    Object name,
    Object date,
    Object count,
    Object price,
  ) {
    return '$name，$date，$count 股，每股 $price。股數、成本和損益會重新計算。';
  }

  @override
  String get uiAppStockBatchOffline => '連不上網路，還沒有刪。選取都留著，連線後再按一次。';

  @override
  String get uiAppStockBatchNotSent => '伺服器暫時沒有回應，還沒有刪。選取都留著，等一下再試一次。';

  @override
  String get uiAppStockBatchUnsure => '沒有收到回應，還不確定有沒有刪掉。請再按一次，會先查清楚，重複按結果也一樣。';

  @override
  String uiAppStockBatchStill(Object count) {
    return '沒有收到回應。剛查過，還有 $count 筆在帳上。選取都留著，請再按一次。';
  }

  @override
  String get uiAppStockBatchLedger => '這些是另一本帳本的紀錄，請先換回那本帳本再刪。';

  @override
  String uiAppStockBatchShort(Object name, Object count, Object date) {
    return '$name：選了 $count 筆買進，刪掉後 $date 的股數會不夠賣。';
  }

  @override
  String uiAppStockBatchDayTrade(Object name, Object date, Object count) {
    return '$name：$date 有現股當沖賣出，選到的 $count 筆買進要留著。';
  }

  @override
  String uiAppStockBatchOthers(Object count) {
    return '還有 $count 檔也一樣。';
  }

  @override
  String get uiAppStockBatchKept => '全部都沒有刪，選取都留著。';

  @override
  String get uiAppStockSaveUnsure =>
      '已經送出，但還不確定有沒有存好。先不要重新輸入，連線後按「查一下有沒有存好」，不會變成兩筆。';

  @override
  String get uiAppStockSaveAbsent => '剛才那次沒有存到。內容都留著，再按一次就會重新送出。';

  @override
  String get uiAppStockSaveOffline => '連不上網路，還沒有存。內容都留著，連線後再按一次。';

  @override
  String get uiAppStockSaveNotSent => '伺服器暫時沒有回應，還沒有存。內容都留著，等一下再試一次。';

  @override
  String get uiAppStockChangeUnsure => '還不確定有沒有改好。請再按一次，重複按結果也一樣。';

  @override
  String get uiAppStockChangedElsewhere => '這筆剛才在別的地方改過，所以沒有存。請關掉後重新打開再改。';

  @override
  String get uiAppStockGone => '這筆已經在別的地方刪掉了，沒有存到。';

  @override
  String get uiAppStockCheckAgain => '查一下有沒有存好';

  @override
  String get uiAppStockLeaveUnsure => '還不確定有沒有存好，要先離開嗎？';

  @override
  String get uiAppStockLeaveUnsureHint => '離開後請到紀錄看看，沒有的話再記一次。';

  @override
  String get uiAppStockLeave => '先離開';

  @override
  String get uiAppStockCashTotalHint => '填實際入帳的金額';

  @override
  String get uiAppStockGiftShares => '配股';

  @override
  String uiAppStockHeldThen(Object count) {
    return '這天有 $count 股';
  }

  @override
  String uiAppStockPerShare(Object amount) {
    return '平均每股 $amount 元';
  }

  @override
  String uiAppStockPerShareIn(Object amount) {
    return '平均每股 $amount';
  }

  @override
  String get uiAppStockPaidOn => '日期';

  @override
  String get uiAppStockPaidInto => '入款帳戶';

  @override
  String get uiAppStockNotFilled => '還沒填';

  @override
  String get uiAppStockNeedDividend => '現金股利和配股至少填一個';

  @override
  String get uiAppStockNeedPaidInto => '選股利入帳的帳戶';

  @override
  String get uiAppStockNeedReinvest => '填再買進的股數和價格，金額不能超過現金股利';

  @override
  String get uiAppStockReinvest => '用股利再買進';

  @override
  String get uiAppStockReinvestHint => '會自動加一筆買進';

  @override
  String get uiAppStockReinvestShares => '買進股數';

  @override
  String get uiAppStockReinvestPrice => '買進價格';

  @override
  String get uiAppStockEditDividend => '編輯股利';

  @override
  String get uiAppStockDeleteDividend => '刪除這筆股利？';

  @override
  String uiAppStockDeleteDividendHint(Object name, Object date, Object amount) {
    return '$name，$date，$amount。入帳帳戶的餘額會扣回這筆股利。';
  }

  @override
  String uiAppStockDeleteDividendGiftHint(
    Object name,
    Object date,
    Object amount,
  ) {
    return '$name，$date，$amount。這筆股利產生的買進也會一起刪掉，股數會變少。';
  }

  @override
  String get uiAppStockNeedSymbol => '輸入股票代號';

  @override
  String get uiAppStockTwSymbolWrong => '台股代號是 1 到 8 個數字或英文字母';

  @override
  String get uiAppStockUsSymbolWrong => '美股代號是英文字母開頭，例如 AAPL';

  @override
  String get uiAppStockSymbolMissing => '查不到這個代號，請確認有沒有打錯。名稱可以自己填。';

  @override
  String get uiAppStockStockType => '類型';

  @override
  String get uiAppStockStockTypeHint => '賣出時的交易稅率不同';

  @override
  String get uiAppStockStockTypeEditHint => '改類型後，沒有自己填過的交易稅會重新計算。';

  @override
  String get uiAppStockMarkDelisted => '標示為已下市';

  @override
  String get uiAppStockDelistHint => '之後不會再查股價';

  @override
  String get uiAppStockRelist => '取消已下市';

  @override
  String uiAppStockDelistedDone(Object name) {
    return '$name 標示為已下市，之後不會再查股價';
  }

  @override
  String uiAppStockRelistedDone(Object name) {
    return '$name 取消已下市，之後會再查股價';
  }

  @override
  String get uiAppStockDeleteStock => '刪除這檔股票';

  @override
  String uiAppStockDeleteStockTitle(Object name) {
    return '刪除 $name？';
  }

  @override
  String uiAppStockDeleteStockHint(Object trades, Object dividends) {
    return '$trades 筆買賣、$dividends 筆股利和它的定期定額會一起刪掉，不能復原。';
  }

  @override
  String get uiAppStockDeleteStockAll => '所有買賣、股利和它的定期定額會一起刪掉，不能復原。';

  @override
  String get uiAppStockAddPlan => '新增定期定額';

  @override
  String get uiAppStockEditPlan => '編輯定期定額';

  @override
  String get uiAppStockPlanAmount => '每次扣款';

  @override
  String get uiAppStockNeedPlanAmount => '輸入每次要扣的金額';

  @override
  String get uiAppStockStartsOn => '從哪天開始';

  @override
  String get uiAppStockPaidFrom => '從哪個帳戶扣';

  @override
  String get uiAppStockEveryDay => '每天';

  @override
  String uiAppStockEveryWeek(Object day) {
    return '每$day';
  }

  @override
  String uiAppStockEveryMonth(Object day) {
    return '每月 $day 日';
  }

  @override
  String uiAppStockEveryYear(Object date) {
    return '每年 $date';
  }

  @override
  String get uiAppStockWeekday1 => '週一';

  @override
  String get uiAppStockWeekday2 => '週二';

  @override
  String get uiAppStockWeekday3 => '週三';

  @override
  String get uiAppStockWeekday4 => '週四';

  @override
  String get uiAppStockWeekday5 => '週五';

  @override
  String get uiAppStockWeekday6 => '週六';

  @override
  String get uiAppStockWeekday7 => '週日';

  @override
  String uiAppStockEachTime(Object amount) {
    return '每次 $amount';
  }

  @override
  String uiAppStockNextOn(Object date) {
    return '下次 $date';
  }

  @override
  String get uiAppStockNextSoon => '等收盤價出來就會記下買進';

  @override
  String uiAppStockAboutShares(Object count) {
    return '照現價大約買 $count 股';
  }

  @override
  String uiAppStockPlanTooSmall(Object price) {
    return '現價 $price，這個金額買不到 1 股，那次就不會買。';
  }

  @override
  String uiAppStockWillCatchUp(Object count) {
    return '開始日在今天以前，會一次補記 $count 次買進。';
  }

  @override
  String uiAppStockSavedPlan(Object name) {
    return '已存好 $name 的定期定額';
  }

  @override
  String get uiAppStockDeletePlan => '刪除這個定期定額？';

  @override
  String uiAppStockDeletePlanHint(Object name, Object amount) {
    return '$name，每次 $amount。已經買進的紀錄會留著，之後不再買。';
  }

  @override
  String get uiAppStockPlansActive => '使用中';

  @override
  String get uiAppStockPlansPaused => '已暫停';

  @override
  String get uiAppStockPaused => '已暫停';

  @override
  String get uiAppStockPausedHint => '恢復後從下一次開始買，暫停期間的不會補買。';

  @override
  String uiAppStockPlanSwitch(Object name) {
    return '$name 定期定額';
  }

  @override
  String uiAppStockPlanPaused(Object name) {
    return '已暫停 $name 的定期定額';
  }

  @override
  String uiAppStockPlanResumed(Object name) {
    return '已恢復 $name 的定期定額';
  }

  @override
  String get uiAppStockNoPlans => '固定時間買進，會自動幫你記下來';

  @override
  String get uiAppStockNoPlansHint => '設定金額和日期，到了那天就照收盤價記一筆買進。';

  @override
  String get uiAppStockNoPlansNoStock => '先加入一檔股票，再設定定期定額。';

  @override
  String get uiAppStockNoPlansReadOnly => '這本帳本還沒有定期定額。';

  @override
  String get uiAppStockNext30Days => '接下來 30 天會扣';

  @override
  String get uiAppStockNothingComing => '沒有要扣的';

  @override
  String get uiAppStockAll => '全部';

  @override
  String get uiAppStockAllStocks => '全部股票';

  @override
  String get uiAppStockNoTrades => '還沒有買賣紀錄';

  @override
  String get uiAppStockNoTradesHint => '記下第一筆買進，就會列在這裡。';

  @override
  String uiAppStockMonth(Object month) {
    return '$month月';
  }

  @override
  String uiAppStockYearMonth(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String uiAppStockYear(Object year) {
    return '$year 年';
  }

  @override
  String get uiAppStockEarlierYear => '前一年';

  @override
  String get uiAppStockLaterYear => '後一年';

  @override
  String get uiAppStockNoDividends => '還沒有股利紀錄';

  @override
  String get uiAppStockNoDividendsHint => '可以自己記，或自動查持有期間發過的股利。';

  @override
  String get uiAppStockNoDividendsReadOnly => '這本帳本還沒有股利紀錄。';

  @override
  String uiAppStockNoDividendYear(Object year) {
    return '$year 年還沒有股利';
  }

  @override
  String uiAppStockReceivedIn(Object year) {
    return '$year 年已領';
  }

  @override
  String get uiAppStockStillComing => '預計還會領 ';

  @override
  String get uiAppStockReceived => '已領';

  @override
  String get uiAppStockEstimated => '預估';

  @override
  String get uiAppStockEstimatedHint => '預估是照去年同一個月每股發的金額，乘上現在的股數。不是公司公告的。';

  @override
  String get uiAppStockByMonth => '每個月';

  @override
  String get uiAppStockSyncDividends => '自動查股利';

  @override
  String get uiAppStockSyncing => '正在查股利';

  @override
  String get uiAppStockSyncHint => '照你持有的期間，把發過的股利補進來';

  @override
  String get uiAppStockSyncingHint => '要幾分鐘，可以先看別頁';

  @override
  String uiAppStockSynced(Object count) {
    return '補了 $count 筆股利';
  }

  @override
  String get uiAppStockSyncedNone => '沒有要補的股利';

  @override
  String get uiAppStockSyncUnsure => '還沒收到結果，伺服器可能還在查。過幾分鐘往下拉更新看看。';

  @override
  String uiAppStockReviewCount(Object count) {
    return '$count 筆要你確認';
  }

  @override
  String get uiAppStockReviewHint => '自動查的時候沒有記下來';

  @override
  String get uiAppStockReviewTitle => '要確認的股利';

  @override
  String get uiAppStockNoSales => '還沒有賣出紀錄';

  @override
  String get uiAppStockNoSalesHint => '賣出股票後，賺賠會列在這裡。';

  @override
  String get uiAppStockByStock => '依個股';

  @override
  String get uiAppStockByYear => '依年份';

  @override
  String get uiAppStockBySale => '每一筆';

  @override
  String get uiAppStockAllYears => '全部年份';

  @override
  String uiAppStockSoldTimes(Object count) {
    return '賣出 $count 次';
  }

  @override
  String get uiAppStockFeeTitle => '手續費';

  @override
  String get uiAppStockTaxTitle => '賣出的交易稅';

  @override
  String get uiAppStockFeeRate => '手續費率';

  @override
  String get uiAppStockFeeDiscount => '折扣';

  @override
  String get uiAppStockFeeMinLot => '整股最低';

  @override
  String get uiAppStockFeeMinOdd => '零股最低';

  @override
  String get uiAppStockTaxStock => '股票';

  @override
  String get uiAppStockTaxEtf => 'ETF';

  @override
  String get uiAppStockTaxWarrant => '權證';

  @override
  String get uiAppStockTaxMin => '最低';

  @override
  String get uiAppStockZheUnit => '折';

  @override
  String get uiAppStockYuanUnit => '元';

  @override
  String uiAppStockFeeExample(Object fee, Object tax) {
    return '例如成交 100,000 元：手續費 $fee 元，賣出股票再加交易稅 $tax 元。';
  }

  @override
  String uiAppStockSettingPositive(Object most) {
    return '要大於 0，最多 $most';
  }

  @override
  String uiAppStockSettingRange(Object most) {
    return '要是 0 到 $most';
  }

  @override
  String uiAppStockSettingWhole(Object most) {
    return '要是 0 到 $most 的整數';
  }

  @override
  String get uiAppStockSettingsSaved => '已存好股票設定';

  @override
  String get uiAppStockDayPartialUnknown => '有股票的漲跌還沒有資料，沒有算進去';

  @override
  String uiAppStockDayGain(Object day) {
    return '$day賺賠';
  }

  @override
  String get uiAppStockDividendUnknown => '有外幣股利還沒有匯率，所以先不算總報酬';

  @override
  String uiAppStockNoRateHint(Object currency) {
    return '還沒有 $currency 的匯率，所以沒有算進總市值和總報酬。';
  }

  @override
  String get uiAppStockFalling => '由大到小';

  @override
  String get uiAppStockRising => '由小到大';

  @override
  String get uiAppStockFirstBuy => '記第一筆買進';

  @override
  String get uiAppStockAddOnly => '只加入股票';

  @override
  String get uiAppStockNotHeld => '目前沒有持股';

  @override
  String uiAppStockStockCount(Object count) {
    return '$count 檔';
  }

  @override
  String uiAppStockPricesNone(Object names) {
    return '查不到股價，都保留原本的價格：$names';
  }

  @override
  String get uiAppStockPricesOffline => '連不上網路，股價沒有更新';

  @override
  String uiAppStockAndMore(Object count) {
    return '等 $count 檔';
  }

  @override
  String get uiAppStockCostAll => '總成本';

  @override
  String get uiAppStockProfitRate => '帳面報酬率';

  @override
  String get uiAppStockAboutTwd => '約當台幣';

  @override
  String get uiAppStockPrice => '現價';

  @override
  String get uiAppStockUs => '美股';

  @override
  String uiAppStockDividendMonths(Object months) {
    return '$months配息';
  }

  @override
  String get uiAppStockNetFee => '已扣手續費';

  @override
  String get uiAppStockNetTax => '、稅';

  @override
  String uiAppStockEachPrice(Object price) {
    return '每股 $price';
  }

  @override
  String uiAppStockAllRecords(Object count) {
    return '看全部 $count 筆';
  }

  @override
  String uiAppStockCanSell(Object count) {
    return '最多可以賣 $count 股';
  }

  @override
  String uiAppStockCanSellLater(Object count) {
    return '之後還有賣出，這天最多可以賣 $count 股';
  }

  @override
  String get uiAppStockNothingToSell => '這天沒有持股可以賣';

  @override
  String uiAppStockAfterShares(Object count) {
    return '之後持有 $count 股';
  }

  @override
  String get uiAppStockStatusHint => '已下市的不會再查股價';

  @override
  String get offlineDraftsLogoutWarningTitle => '仍有未送出的草稿';

  @override
  String offlineDraftsLogoutWarningHint(Object count) {
    return '你有 $count 筆草稿尚未入帳。登出後草稿會保留在這台裝置，以同一個帳號登入時可以再次找到；它們不會自動入帳。';
  }

  @override
  String get uxBookkeeping => '記帳';

  @override
  String get uxReportOptions => '報表選項';

  @override
  String get uiAppInvest => '投資';

  @override
  String get uiAppReports => '報表';

  @override
  String get uiAppNavigation => '主要導覽';

  @override
  String get uiAppAddHint => '長按可選支出、收入或轉帳';

  @override
  String get uiAppAddReadOnly => '這本帳本是唯讀，不能記帳。可以切換到其他帳本，或請擁有者開放編輯。';

  @override
  String get uiAppLedgerShared => '共用帳本';

  @override
  String uiAppLedgerNow(Object name) {
    return '目前帳本：$name';
  }

  @override
  String uiAppAddToLedger(Object name) {
    return '記到$name';
  }

  @override
  String get uiAppEditNavTitle => '選擇底部的兩格';

  @override
  String get uiAppEditNavHint => '首頁、記一筆和更多的位置固定。沒選的項目都在「更多」裡。';

  @override
  String get uiAppNavLeft => '左邊';

  @override
  String get uiAppNavRight => '右邊';

  @override
  String get uiAppNavSwap => '左右對調';

  @override
  String get uiAppHideAmounts => '隱藏金額';

  @override
  String get uiAppShowAmounts => '顯示金額';

  @override
  String get uiAppAmountHidden => '金額已隱藏';

  @override
  String uiAppUp(Object amount) {
    return '上漲 $amount';
  }

  @override
  String uiAppDown(Object amount) {
    return '下跌 $amount';
  }

  @override
  String get uiAppUndo => '復原';

  @override
  String get uiAppRetry => '再試一次';

  @override
  String get uiAppDone => '完成';

  @override
  String get uiAppYesterday => '昨天';

  @override
  String get uiAppWeekdays => '週一,週二,週三,週四,週五,週六,週日';

  @override
  String get uiAppPickDate => '選擇日期';

  @override
  String get uiAppLoading => '讀取中';

  @override
  String uiAppRemoveFilter(Object name) {
    return '移除「$name」';
  }

  @override
  String get uiAppErrorTitle => '暫時讀不到資料';

  @override
  String get uiAppErrorBody => '你的資料沒有受影響。確認網路後再試一次。';

  @override
  String uiAppProgressUsed(Object used) {
    return '已用 $used%';
  }

  @override
  String uiAppProgressKept(Object kept) {
    return '固定支出先留 $kept%';
  }

  @override
  String uiAppProgressOver(Object over) {
    return '超出 $over%';
  }

  @override
  String get uiAppGainColor => '漲跌顏色';

  @override
  String get uiAppGainRed => '紅漲綠跌';

  @override
  String get uiAppGainGreen => '綠漲紅跌';

  @override
  String get uiAppChoose => '請選擇';

  @override
  String get uiAddSave => '存好';

  @override
  String get uiAddSaveEdit => '存好修改';

  @override
  String get uiAddEditExpense => '編輯支出';

  @override
  String get uiAddEditIncome => '編輯收入';

  @override
  String get uiAddEditTransfer => '編輯轉帳';

  @override
  String uiAddAmountIs(Object amount, Object currency) {
    return '金額 $amount $currency';
  }

  @override
  String get uiAddNeedAmount => '先輸入金額';

  @override
  String get uiAddNotPositive => '金額要大於 0';

  @override
  String get uiAddDivideByZero => '不能除以 0';

  @override
  String get uiAddTooBig => '金額超過上限';

  @override
  String get uiAddNowCommon => '這個時間常用';

  @override
  String get uiAddCommon => '常用分類';

  @override
  String get uiAddAllCategories => '全部分類';

  @override
  String get uiAddNeedCategory => '選一個分類';

  @override
  String get uiAddNoCategories => '還沒有可以選的子分類。到「更多」的「分類管理」新增後就能記帳。';

  @override
  String get uiAddNoChildren => '這個分類底下還沒有子分類';

  @override
  String get uiAddSearchCategory => '搜尋分類或店名';

  @override
  String get uiAddCategoryNotFound => '沒有符合的分類';

  @override
  String uiAddUsedAt(Object shop) {
    return '記過「$shop」';
  }

  @override
  String get uiAddPickAccount => '選擇帳戶';

  @override
  String get uiAddPickDate => '選日期';

  @override
  String get uiAddNote => '店名或備註';

  @override
  String get uiAddTags => '標籤';

  @override
  String get uiAddPhotos => '照片';

  @override
  String uiAddPhotoCount(Object count) {
    return '照片 $count';
  }

  @override
  String get uiAddScan => '掃收據';

  @override
  String get uiAddMore => '更多';

  @override
  String get uiAddExcludeHint => '不算進收支、預算和報表，帳戶餘額仍會變動';

  @override
  String get uiAddSearchTag => '搜尋或新增標籤';

  @override
  String uiAddCreateTag(Object name) {
    return '新增「$name」';
  }

  @override
  String get uiAddNoTags => '還沒有標籤，輸入名稱就能新增';

  @override
  String uiAddTagsFull(Object count) {
    return '一筆最多 $count 個標籤';
  }

  @override
  String get uiAddMorePhotos => '再加照片';

  @override
  String get uiAddViewPhoto => '看大圖';

  @override
  String get uiAddRemovePhoto => '移除照片';

  @override
  String get uiAddPhotoDenied => '沒有相機或相簿的權限。到手機的設定開啟後再試一次。';

  @override
  String get uiAddPhotosLost => '上次選的照片已經不在手機的暫存區，請重新加入。';

  @override
  String uiAddPhotosRejected(Object reason) {
    return '交易已經記好，但照片沒有上傳：$reason';
  }

  @override
  String uiAddAboutTwd(Object amount) {
    return '約 NT\$$amount';
  }

  @override
  String get uiAddSystemRate => '用系統匯率';

  @override
  String uiAddRate(Object rate) {
    return '匯率 $rate';
  }

  @override
  String uiAddRateManual(Object rate) {
    return '自訂匯率 $rate';
  }

  @override
  String uiAddFeeRate(Object rate) {
    return '手續費 $rate%';
  }

  @override
  String uiAddFeeManual(Object amount) {
    return '手續費 $amount';
  }

  @override
  String get uiAddRateTitle => '匯率與手續費';

  @override
  String get uiAddFeeInvalid => '手續費要是 0 以上的數字';

  @override
  String get uiAddSearchCurrency => '搜尋或輸入三個字母的代碼';

  @override
  String uiAddUseCurrency(Object currency) {
    return '使用 $currency';
  }

  @override
  String uiAddCurrencyFollowed(Object currency) {
    return '幣別跟著帳戶改成 $currency 了';
  }

  @override
  String uiAddCurrencyBack(Object currency) {
    return '改回 $currency';
  }

  @override
  String get uiAddFrom => '轉出';

  @override
  String get uiAddTo => '轉入';

  @override
  String get uiAddSwap => '轉出和轉入對調';

  @override
  String get uiAddNeedFrom => '選擇轉出帳戶';

  @override
  String get uiAddNeedTo => '選擇轉入帳戶';

  @override
  String get uiAddCrossCurrency => '兩個帳戶的幣別不同，請分開記一筆支出和一筆收入';

  @override
  String uiAddAfter(Object name) {
    return '轉出後 $name 剩下';
  }

  @override
  String get uiAddTransferLocked => '要換帳戶，請刪掉這筆轉帳後重新記。';

  @override
  String get uiAddTransferNoExtras => '轉帳不能加標籤和照片，剛才選的不會存進去。';

  @override
  String get uiAddContinuous => '連續記帳';

  @override
  String get uiAddContinuousOn => '連續記帳中';

  @override
  String uiAddTally(Object count) {
    return '已記 $count 筆';
  }

  @override
  String uiAddTallyDrafts(Object count) {
    return '草稿 $count 筆';
  }

  @override
  String uiAddSaved(Object item) {
    return '已記 $item';
  }

  @override
  String uiAddEdited(Object item) {
    return '已改好 $item';
  }

  @override
  String uiAddTodayTotal(Object amount) {
    return '今天共 $amount';
  }

  @override
  String uiAddUndone(Object item) {
    return '已復原 $item';
  }

  @override
  String get uiAddUndoGone => '這一筆已經不在帳上了';

  @override
  String get uiAddUndoOtherLedger => '已經換到別的帳本，沒有復原。切回原本的帳本後再刪除這一筆。';

  @override
  String get uiAddUndoFailed => '沒有復原成功，這一筆可能還在帳上。請到交易清單確認。';

  @override
  String get uiAddUnsure => '上次可能已經記好，目前無法確認。內容都留著，連線後再按一次「存好」，不會變成兩筆。';

  @override
  String uiAddLast(Object item) {
    return '上次還沒存：$item';
  }

  @override
  String get uiAddResume => '接續';

  @override
  String get uiAddOffline => '連不上伺服器，還不確定有沒有存到。內容都留著，連線後再按一次就好。';

  @override
  String get uiAddServerBusy => '伺服器暫時沒有回應。內容都留著，等一下再試一次。';

  @override
  String get uiAddRefused => '伺服器沒有接受這次的內容。請檢查金額、分類與帳戶，再試一次。';

  @override
  String get uiAddOddReply =>
      '收到的回應不對，可能是公共 Wi-Fi 要先登入。內容都留著，連上網路後再按一次，不會變成兩筆。';

  @override
  String get uiAddScanFailed => '沒有辨識成功，請自己輸入金額。';

  @override
  String get uiAddOtherLedger => '你已經換到別的帳本，這一筆記在原本的帳本。';

  @override
  String get uiAddEditGone => '這筆已經在別的地方刪掉了，沒有存到。';

  @override
  String get uiAddConflictTitle => '這筆剛才在別的地方改過';

  @override
  String get uiAddConflictHint => '先看現在的內容，再決定要留哪一個。';

  @override
  String get uiAddConflictLatest => '現在的內容';

  @override
  String get uiAddConflictMine => '你改的';

  @override
  String get uiAddConflictUseLatest => '改用現在的內容';

  @override
  String get uiAddConflictUseMine => '存我改的';

  @override
  String get uiAddDiscardTitle => '放棄這次的修改？';

  @override
  String get uiAddDiscard => '放棄修改';

  @override
  String get uiAddKeepEditing => '繼續編輯';

  @override
  String get uiAddKeyAdd => '加';

  @override
  String get uiAddKeySubtract => '減';

  @override
  String get uiAddKeyMultiply => '乘以';

  @override
  String get uiAddKeyDivide => '除以';

  @override
  String get uiAddKeyPoint => '小數點';

  @override
  String get uiAddKeyDelete => '刪除一個數字，長按全部清除';

  @override
  String get uiAddKeyDoubleZero => '兩個零';

  @override
  String get uiAddSuggested => '建議';

  @override
  String get uiAddStillLoading => '資料還在讀取，等一下再按一次。';

  @override
  String get uiAddLoadFailed => '讀不到帳戶和分類，現在還不能存。已經打的內容會留著。';

  @override
  String get uiAddOtherCurrency => '其他幣別';

  @override
  String get uiAddCurrencyCode => '三個字母的幣別代碼';

  @override
  String get uiAddNoAccount => '不指定帳戶';

  @override
  String get uiAppHomeReadOnly => '唯讀';

  @override
  String get uiAppHomeSearch => '搜尋交易';

  @override
  String get uiAppHomeTodo => '待處理';

  @override
  String uiAppHomeTodoCount(Object count) {
    return '待處理，$count 件';
  }

  @override
  String get uiAppHomeNetWorth => '總資產';

  @override
  String uiAppHomeUnpriced(Object count) {
    return '$count 檔股票沒有股價，沒算進去';
  }

  @override
  String uiAppHomeNoRate(Object codes) {
    return '$codes 沒有匯率，沒算進去';
  }

  @override
  String get uiAppHomeRecent => '最近交易';

  @override
  String get uiAppHomeAll => '全部';

  @override
  String get uiAppHomeSpending => '花在哪裡';

  @override
  String uiAppHomeTotal(Object amount) {
    return '共 $amount';
  }

  @override
  String uiAppHomeRowMore(Object amount) {
    return '多 $amount';
  }

  @override
  String uiAppHomeRowLess(Object amount) {
    return '少 $amount';
  }

  @override
  String uiAppHomeUpcoming(Object days) {
    return '接下來 $days 天';
  }

  @override
  String uiAppHomeInDays(Object days) {
    return '$days 天後';
  }

  @override
  String get uiAppHomeTomorrow => '明天';

  @override
  String get uiAppHomeCash => '現金與銀行';

  @override
  String get uiAppHomeStocks => '投資';

  @override
  String get uiAppHomeDebt => '信用卡欠款';

  @override
  String get uiAppHomeVsMonthEnd => '比上月底';

  @override
  String get uiAppHomeWorthMissing => '有些月份缺股價或匯率，沒有畫出來';

  @override
  String get uiAppHomeAccounts => '帳戶';

  @override
  String get uiAppHomeHeatmap => '每日消費';

  @override
  String get uiAppHomeHeatmapHint => '點一天看金額，再點一次看明細';

  @override
  String get uiAppHomeBookProfit => '帳面損益';

  @override
  String get uiAppHomeHoldings => '持股';

  @override
  String get uiAppHomeGoals => '目標';

  @override
  String get uiAppHomeFailed => '這一塊暫時讀不到';

  @override
  String get uiAppHomeEdit => '編輯首頁';

  @override
  String get uiAppHomeEditHint => '大數字、小卡和待處理固定在最上面。按住左邊的點可以拉動，也可以按上下鍵換順序。';

  @override
  String get uiAppHomeEditReset => '恢復預設';

  @override
  String uiAppHomeEditUp(Object name) {
    return '$name往上移';
  }

  @override
  String uiAppHomeEditDown(Object name) {
    return '$name往下移';
  }

  @override
  String uiAppHomeEditShow(Object name) {
    return '顯示$name';
  }

  @override
  String uiAppHomeEditDrag(Object name) {
    return '拉動$name';
  }

  @override
  String get uiAppHomeEditSavedHere => '先存在這台裝置，連上網路後會同步';

  @override
  String uiAppHomeStale(Object time) {
    return '更新失敗，先顯示 $time 的資料';
  }

  @override
  String uiAppHomeOffline(Object time) {
    return '沒有網路，先顯示 $time 的資料';
  }

  @override
  String uiAppHomeWaiting(Object time) {
    return '更新中，先顯示 $time 的資料';
  }

  @override
  String get uiAppHomeFirstFailed => '讀不到首頁，你的紀錄沒有受影響';

  @override
  String get uiAppOldServerTitle => '這裡還讀不到';

  @override
  String get uiAppOldServerBody =>
      '伺服器還是舊的版本，要等它更新才看得到這裡。你的資料都還在，請稍後再試，或請管理員更新。';

  @override
  String get uiAppOldServerAct => '伺服器還是舊的版本，還不能這樣做，什麼都沒有改變。請稍後再試，或請管理員更新。';

  @override
  String get uiAppFileUnreadable => '讀不到這個檔案，請重新選一次。';

  @override
  String get uiAppFileNoRoom => '檔案放不進這支手機，可能是空間不夠。清出一些空間後再試一次。';

  @override
  String get uiAppFileNotSaved => '檔案沒有存好。可能是空間不夠，或那個位置不能存。請換個位置再試一次。';

  @override
  String get uiAppFileNoScreen => '這支手機打不開選檔案的畫面。';

  @override
  String get uiAppOldServerHome =>
      '伺服器還是舊的版本，所以讀不到首頁。請稍後再試，或請管理員更新。記帳和其他頁面照常能用。';

  @override
  String uiAppOldServerStale(Object time) {
    return '伺服器還是舊的版本，這是 $time 的內容。請稍後再試，或請管理員更新。';
  }

  @override
  String get uiAppOldServerTotal => '伺服器還是舊的版本，暫時算不出總資產。帳戶和記帳照常能用。';

  @override
  String get uiAppHomeFirstOffline => '沒有網路，連上後會自動更新';

  @override
  String uiAppHomeCalc(Object month) {
    return '$month 月怎麼算的';
  }

  @override
  String get uiAppHomeCalcOpen => '看怎麼算的';

  @override
  String get uiAppHomeCalcBudget => '總預算';

  @override
  String get uiAppHomeBalance => '結餘';

  @override
  String uiAppHomeMonth(Object month) {
    return '$month 月';
  }

  @override
  String get uiAppHomeWorthYear => '近一年';

  @override
  String get uiAppHomeManageLedgers => '管理帳本';

  @override
  String get uxEditPrimaryNavigation => '編輯常用導覽';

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
  String get uxFindTool => '搜尋功能';

  @override
  String get uxNoToolMatches => '找不到符合的功能，換個關鍵字試試。';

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
  String get uiApiWho => '這一頁是給會寫程式、或在用自動化工具的人。只想記帳的話用不到，不用設定。';

  @override
  String get uiApiCopy => '複製';

  @override
  String get uiApiCopied => '已複製';

  @override
  String get uiApiKeptMyself => '我已經自己存好了';

  @override
  String get uiApiKeptClose => '存好了，關閉';

  @override
  String get uiApiLost => '沒收到回應，所以看不到這次的內容。再試一次會先把剛才可能建好的那一個作廢，再給你新的。';

  @override
  String get uiApiName => '名稱';

  @override
  String get uiApiNeedName => '請輸入名稱';

  @override
  String get uiApiCreated => '建立';

  @override
  String get uiApiLastUsed => '最後使用';

  @override
  String get uiApiNeverUsed => '還沒用過';

  @override
  String get uiApiExpires => '到期';

  @override
  String get uiApiNoExpiry => '不會到期';

  @override
  String uiApiLastUsedAt(Object time) {
    return '最後使用 $time';
  }

  @override
  String uiApiExpiresOn(Object date) {
    return '$date 到期';
  }

  @override
  String uiApiExpiresSoon(Object days) {
    return '$days 天後到期';
  }

  @override
  String get uiApiExpiresToday => '今天到期';

  @override
  String uiApiExpiredOn(Object date) {
    return '$date 已到期';
  }

  @override
  String get uiApiPeriod => '可以用多久';

  @override
  String get uiApiDays30 => '30 天';

  @override
  String get uiApiDays90 => '90 天';

  @override
  String get uiApiDays365 => '1 年';

  @override
  String get uiApiCustom => '自己選日期';

  @override
  String get uiApiUntil => '用到哪一天';

  @override
  String get uiApiNeedDate => '請選今天以後的日期';

  @override
  String uiApiPast(Object count) {
    return '已經不能用的（$count）';
  }

  @override
  String get uiApiRevoked => '已撤銷';

  @override
  String get uiApiRevoke => '撤銷';

  @override
  String get uiApiTokenTitle => 'API 權杖';

  @override
  String get uiApiTokenIntro => '像一把鑰匙，讓你自己的程式讀寫記帳資料。每把只給需要的權限。';

  @override
  String get uiApiTokenAdd => '新增權杖';

  @override
  String get uiApiTokenEmpty => '還沒有權杖';

  @override
  String get uiApiTokenNameHint => '寫給誰用的，之後才認得出來，例如「家裡的自動化」。';

  @override
  String get uiApiTokenCanRead => '可以看';

  @override
  String get uiApiTokenCanWrite => '可以改';

  @override
  String get uiApiTokenNeedScope => '至少勾一個';

  @override
  String get uiApiTokenCreate => '建立權杖';

  @override
  String get uiApiTokenOnce => '權杖建好了，現在就複製';

  @override
  String get uiApiTokenOnceHint =>
      '這串文字只會出現這一次，關掉後誰都看不到。拿到它的人就能讀寫你勾選的資料，不要貼給別人。';

  @override
  String get uiApiTokenScopes => '可以做什麼';

  @override
  String get uiApiTokenStarts => '開頭';

  @override
  String get uiApiTokenRevokeTitle => '撤銷這個權杖？';

  @override
  String get uiApiTokenRevokeEffect => '用這個權杖的程式會立刻連不上。';

  @override
  String get uiApiTokenRevokeKeep => '已經記好的帳都不受影響。';

  @override
  String get uiApiTokenRevokeNoUndo => '撤銷後不能恢復，要用就得重新建立一個。';

  @override
  String uiApiTokenRevokeDone(Object name) {
    return '已撤銷「$name」';
  }

  @override
  String get uiApiHookTitle => 'Webhook';

  @override
  String get uiApiHookIntro => '交易有變動時，主動通知你的程式。';

  @override
  String get uiApiHookAdd => '新增 Webhook';

  @override
  String get uiApiHookEdit => '編輯 Webhook';

  @override
  String get uiApiHookEmpty => '還沒有 Webhook';

  @override
  String get uiApiHookUrl => '通知到哪個網址';

  @override
  String get uiApiHookUrlHint => '要用 https:// 開頭，而且從網路上連得到，不能是家裡或公司內部的網址。';

  @override
  String get uiApiHookNeedUrl => '請輸入網址';

  @override
  String get uiApiHookBadUrl => '網址要用 https:// 開頭';

  @override
  String get uiApiHookEvents => '什麼時候通知';

  @override
  String get uiApiHookNeedEvent => '至少勾一個';

  @override
  String get uiApiHookCreated => '新增交易時';

  @override
  String get uiApiHookUpdated => '修改交易時';

  @override
  String get uiApiHookDeleted => '刪除交易時';

  @override
  String get uiApiHookCreate => '建立 Webhook';

  @override
  String get uiApiHookSaved => '已改好';

  @override
  String get uiApiHookOnce => 'Webhook 建好了，現在就複製密鑰';

  @override
  String get uiApiHookOnceHint => '密鑰只會出現這一次。你的程式用它確認通知真的是 AssetPilot 送的。';

  @override
  String get uiApiHookSecret => '簽章密鑰';

  @override
  String get uiApiHookHow => '怎麼確認是 AssetPilot 送的';

  @override
  String get uiApiHookHow1 => '每次通知都帶這個標頭：';

  @override
  String get uiApiHookHow2 =>
      '把 t 的數字、一個半形句點、收到的原始內容接起來，用密鑰算 HMAC-SHA256，結果要和 v1 相同。';

  @override
  String get uiApiHookHow3 => 't 和現在差超過 5 分鐘就不要收，避免有人重送舊的通知。';

  @override
  String uiApiHookOk(Object time) {
    return '上次送到 $time';
  }

  @override
  String uiApiHookBad(Object time) {
    return '上次沒送到 $time';
  }

  @override
  String get uiApiHookNever => '還沒送過';

  @override
  String get uiApiHookOff => '已停用';

  @override
  String get uiApiHookOn => '送出通知';

  @override
  String get uiApiHookOnHint => '關掉後不再送，排隊中的也會取消。';

  @override
  String get uiApiHookRecent => '最近送出的';

  @override
  String get uiApiHookNone => '還沒有送過。交易有變動時就會出現在這裡。';

  @override
  String get uiApiHookRetry => '沒送到會自動再試，最多 5 次，不用自己重送。';

  @override
  String get uiApiHookSent => '送到了';

  @override
  String get uiApiHookWaiting => '等一下再試';

  @override
  String get uiApiHookQueued => '等著送出';

  @override
  String get uiApiHookFailed => '沒送到';

  @override
  String uiApiHookTries(Object count) {
    return '試了 $count 次';
  }

  @override
  String get uiApiHookWhyRedirect => '對方把網址轉到別的地方。請直接填最後的網址。';

  @override
  String uiApiHookWhyRefused(Object code) {
    return '對方拒絕，可能是需要登入或沒有權限（$code）。';
  }

  @override
  String uiApiHookWhyMissing(Object code) {
    return '對方說沒有這個網址（$code）。請檢查網址。';
  }

  @override
  String uiApiHookWhyRejected(Object code) {
    return '對方不接受這個通知（$code）。';
  }

  @override
  String uiApiHookWhyBroken(Object code) {
    return '對方的伺服器出錯（$code）。';
  }

  @override
  String get uiApiHookWhySlow => '對方太久沒有回應。';

  @override
  String get uiApiHookWhyHost => '找不到這個網址的主機。請檢查網址。';

  @override
  String get uiApiHookWhyPrivate => '網址指向內部網路，為了安全不會送出。';

  @override
  String get uiApiHookWhySecret => '密鑰讀不出來了。請刪除這個 Webhook，再重新建立。';

  @override
  String get uiApiHookWhyStopped => '這個 Webhook 停用了，所以沒有送。';

  @override
  String get uiApiHookWhyCertificate => '對方網站的安全憑證有問題。';

  @override
  String get uiApiHookWhyUnreachable => '連不上對方的伺服器。';

  @override
  String get uiApiHookDelTitle => '刪除這個 Webhook？';

  @override
  String get uiApiHookDelEffect => '之後有交易變動，不會再通知這個網址。';

  @override
  String get uiApiHookDelLog => '送出的紀錄也會一起刪除，不能復原。';

  @override
  String get uiApiHookDelDone => '已刪除 Webhook';

  @override
  String get uiAppApiCopyFailed => '沒有複製到。請長按上面的文字，選起來自己複製。';

  @override
  String get uiAppApiSecretCopyFailed => '沒有複製到。再按一次，還是不行就自己抄下來。';

  @override
  String get featuresInvoicesTitle => '發票';

  @override
  String uiInvoicesPeriod(Object year, Object from, Object to) {
    return '$year 年 $from–$to 月';
  }

  @override
  String get uiInvoicesOffline => '現在沒有網路，還沒有送出。連上網路後再試一次。';

  @override
  String get uiInvoicesServerFailed => '伺服器暫時沒有回應，還沒有改。請稍後再試一次。';

  @override
  String get uiInvoicesNotSaved => '確認過了，剛才那次沒有存進去。請再試一次。';

  @override
  String get uiInvoicesUnsure => '沒收到回應，不確定有沒有存好。連上網路後再試一次，不會重複。';

  @override
  String get uiInvoicesNone => '還沒有發票';

  @override
  String get uiInvoicesAllDone => '發票都對好了';

  @override
  String uiInvoicesSkippedOf(Object count) {
    return '另外 $count 張放在「不處理」，不算在待確認裡。';
  }

  @override
  String get uiInvoicesStart => '開始確認';

  @override
  String get uiInvoicesStale => '暫時讀不到最新的發票，下面是之前讀到的內容。';

  @override
  String get uiInvoicesTabTodo => '待確認';

  @override
  String get uiInvoicesTabLinked => '已綁定';

  @override
  String get uiInvoicesTabSkipped => '不處理';

  @override
  String get uiInvoicesTabAll => '全部';

  @override
  String get uiInvoicesSearch => '搜尋店名、號碼、金額';

  @override
  String get uiInvoicesPeriodFilter => '期別';

  @override
  String get uiInvoicesEveryPeriod => '所有期別';

  @override
  String uiInvoicesFound(Object count) {
    return '找到 $count 張';
  }

  @override
  String uiInvoicesSearching(Object count) {
    return '正在讀取更早的發票…目前找到 $count 張';
  }

  @override
  String uiInvoicesShown(Object count, Object total) {
    return '已顯示 $count 張，共 $total 張';
  }

  @override
  String get uiInvoicesMore => '再看 50 張';

  @override
  String get uiInvoicesStatusLinked => '已綁定支出';

  @override
  String get uiInvoicesStatusCovered => '整張用禮券付清';

  @override
  String get uiInvoicesStatusSkipped => '你選了不處理';

  @override
  String get uiInvoicesStatusZero => '總額 0 元，不用綁定';

  @override
  String get uiInvoicesStatusNo_match => '找不到同一天、同金額的支出';

  @override
  String get uiInvoicesStatusMultiple_matches => '同一天有好幾筆同金額，要你選';

  @override
  String get uiInvoicesStatusReleased => '解除過綁定，要你選';

  @override
  String get uiInvoicesStatusPending => '等你確認是哪一筆';

  @override
  String get uiInvoicesEmptyTodo => '都確認完了';

  @override
  String get uiInvoicesEmptyTodoHint => '拿到新發票時，對不上的會出現在這裡。';

  @override
  String get uiInvoicesEmptyLinked => '還沒有綁定的發票';

  @override
  String get uiInvoicesEmptyLinkedHint => '發票綁到支出後，會列在這裡。';

  @override
  String get uiInvoicesEmptySkipped => '沒有不處理的發票';

  @override
  String get uiInvoicesEmptySkippedHint => '選了不處理的發票會放在這裡，隨時可以找回來。';

  @override
  String get uiInvoicesEmptyAll => '還沒有發票';

  @override
  String get uiInvoicesEmptyAllHint => '更新發票後會列在這裡。';

  @override
  String get uiInvoicesEmptyNothing => '還沒有發票';

  @override
  String get uiInvoicesEmptyNothingHint => '選一期，按「更新發票」就會拿到。';

  @override
  String get uiInvoicesEmptyFiltered => '沒有符合的發票';

  @override
  String get uiInvoicesEmptyClear => '清除搜尋與期別';

  @override
  String get uiInvoicesSharedTitle => '發票只在個人帳本';

  @override
  String get uiInvoicesSharedHint => '電子發票是你個人的，共用帳本的成員看不到。切換到個人帳本就能處理。';

  @override
  String get uiInvoicesSharedSwitch => '切換到個人帳本';

  @override
  String get uiInvoicesSyncPeriod => '要更新哪一期';

  @override
  String get uiInvoicesSyncStart => '更新發票';

  @override
  String get uiInvoicesSyncBusy => '正在向發票存摺拿資料，可能要一兩分鐘。離開這一頁也會繼續做完。';

  @override
  String uiInvoicesSyncDone(Object period, Object count) {
    return '$period多了 $count 張發票';
  }

  @override
  String uiInvoicesSyncNothing(Object period) {
    return '$period沒有新的發票';
  }

  @override
  String uiInvoicesSyncMatched(Object count) {
    return '有 $count 張自動綁到同一天、同金額的支出。';
  }

  @override
  String get uiInvoicesSyncRunning => '正在更新中';

  @override
  String get uiInvoicesSyncRunningHint => '另一個分頁或裝置已經開始更新。等一下再回來看清單。';

  @override
  String get uiInvoicesSyncUnsure => '沒收到回應，不確定有沒有更新完';

  @override
  String get uiInvoicesSyncUnsureHint => '伺服器可能還在做。過一兩分鐘再看清單，或再更新一次，不會重複。';

  @override
  String uiInvoicesSyncFailed(Object period) {
    return '$period的發票沒有更新';
  }

  @override
  String get uiInvoicesSettingsOpen => '發票設定';

  @override
  String get uiInvoicesSettingsTitle => '發票設定';

  @override
  String get uiInvoicesSettingsSave => '存好設定';

  @override
  String get uiInvoicesSettingsSaved => '發票設定已存好';

  @override
  String get uiInvoicesSettingsLoadFailed => '讀不到發票存摺的連線狀態，暫時不能更新發票。';

  @override
  String get uiInvoicesSettingsUnsure => '沒收到回應，不確定有沒有存好。連上網路後再存一次。';

  @override
  String get uiInvoicesSettingsServerTitle => '這台伺服器還不能連發票存摺';

  @override
  String get uiInvoicesSettingsServerHint => '需要管理員先在伺服器設定加密金鑰。已經有的發票仍然可以綁定。';

  @override
  String get uiInvoicesSettingsConnectTitle => '還沒有連上發票存摺';

  @override
  String get uiInvoicesSettingsConnectHint => '連上之後，載具裡的發票會自動拿來和支出配對。';

  @override
  String get uiInvoicesSettingsConnect => '設定連線';

  @override
  String get uiInvoicesSettingsToken => '發票存摺唯讀金鑰';

  @override
  String get uiInvoicesSettingsTokenSaved => '已經存好了';

  @override
  String get uiInvoicesSettingsTokenPlaceholder => 'inv_…';

  @override
  String get uiInvoicesSettingsTokenHint => '在發票存摺 App 建立。只能讀取發票，不能改你的資料。';

  @override
  String get uiInvoicesSettingsTokenKeep => '留白就沿用原本的金鑰。';

  @override
  String get uiInvoicesSettingsMethod => '新發票的品項金額怎麼算';

  @override
  String get uiInvoicesSettingsProportionalHint => '有折抵時，依品項價格的比例分到每一項。';

  @override
  String get uiInvoicesSettingsManualHint => '每一項實付多少，由你自己填。';

  @override
  String get uiInvoicesSettingsDisconnect => '解除連線';

  @override
  String get uiInvoicesSettingsDisconnectAsk => '解除發票存摺的連線？';

  @override
  String get uiInvoicesSettingsDisconnectHint =>
      '之後不會再拿到新發票。已經拿到的發票和綁定都會留著。想再連上時，要重新貼一次金鑰。';

  @override
  String get uiInvoicesSettingsDisconnected => '已解除連線，原本的發票都還在';

  @override
  String get uiInvoicesPanelDecide => '確認發票';

  @override
  String get uiInvoicesPanelTitle => '發票明細';

  @override
  String uiInvoicesPosition(Object at, Object of) {
    return '第 $at 張，共 $of 張待確認';
  }

  @override
  String get uiInvoicesGone => '這張發票已經不在了';

  @override
  String get uiInvoicesGoneHint => '可能在別的裝置刪掉了。關上後再看一次清單。';

  @override
  String get uiInvoicesLoadFailed => '讀不到這張發票';

  @override
  String get uiInvoicesNoNote => '沒有寫備註';

  @override
  String get uiInvoicesLinkedTo => '綁到這筆支出';

  @override
  String get uiInvoicesOpenExpense => '看這筆支出';

  @override
  String get uiInvoicesMatchTitle => '是哪一筆支出？';

  @override
  String get uiInvoicesMatchBest => '最可能是這一筆';

  @override
  String get uiInvoicesMatchNone => '前 3 天到後 7 天都沒有像的支出。可能還沒記，可以記成新的一筆。';

  @override
  String get uiInvoicesMatchBind => '綁到這一筆';

  @override
  String get uiInvoicesMatchBindShort => '綁定';

  @override
  String uiInvoicesMatchBindTo(Object name) {
    return '綁到「$name」';
  }

  @override
  String get uiInvoicesMatchOther => '都不是，用日期找';

  @override
  String get uiInvoicesMatchFind => '用日期找別的支出';

  @override
  String get uiInvoicesMatchLooking => '正在找…';

  @override
  String get uiInvoicesWhySameDay => '同一天';

  @override
  String uiInvoicesWhyLater(Object count) {
    return '晚 $count 天記帳';
  }

  @override
  String uiInvoicesWhyEarlier(Object count) {
    return '早 $count 天記帳';
  }

  @override
  String get uiInvoicesWhySameAmount => '金額一樣';

  @override
  String uiInvoicesWhyLess(Object amount) {
    return '少 $amount，可能用了折抵';
  }

  @override
  String uiInvoicesWhyMore(Object amount) {
    return '多 $amount';
  }

  @override
  String get uiInvoicesWhySameShop => '店名相同';

  @override
  String uiInvoicesBound(Object shop, Object date, Object amount) {
    return '$shop的發票已綁到 $date 的 $amount';
  }

  @override
  String uiInvoicesUndone(Object shop) {
    return '已復原，$shop的發票回到待確認';
  }

  @override
  String uiInvoicesReboundUndone(Object shop) {
    return '已復原，$shop的發票綁回原本的支出';
  }

  @override
  String get uiInvoicesUndoUnsure => '沒收到回應，不確定有沒有復原。請看這張發票現在的狀態。';

  @override
  String uiInvoicesUnbound(Object shop) {
    return '$shop的發票已解除綁定，支出還在';
  }

  @override
  String get uiInvoicesMoveOpen => '改綁別筆';

  @override
  String get uiInvoicesMoveCancel => '不改了';

  @override
  String get uiInvoicesSkipButton => '不處理';

  @override
  String uiInvoicesSkipDone(Object shop) {
    return '$shop的發票移到「不處理」';
  }

  @override
  String get uiInvoicesSkipTitle => '你選了不處理';

  @override
  String get uiInvoicesSkipHint => '沒有記帳，也沒有刪掉發票。之後改變主意，隨時可以放回待確認。';

  @override
  String get uiInvoicesSkipBack => '放回待確認';

  @override
  String uiInvoicesSkipUndone(Object shop) {
    return '$shop的發票放回待確認了';
  }

  @override
  String get uiInvoicesCoveredTitle => '整張用禮券付清';

  @override
  String get uiInvoicesCoveredHint => '沒有實際付錢，所以不用綁定支出。要改的話，打開下面的「付款與品項分類」。';

  @override
  String get uiInvoicesZeroTitle => '總額是 0 元';

  @override
  String get uiInvoicesZeroHint => '沒有付錢，不用綁定支出。';

  @override
  String get uiInvoicesRecordOpen => '記成新的一筆';

  @override
  String get uiInvoicesRecordTitle => '記成新的一筆支出';

  @override
  String get uiInvoicesRecordHint => '記好之後會自動綁上這張發票。';

  @override
  String get uiInvoicesRecordFilled => '分類和帳戶照你上次在這家店的紀錄填好了，記好之後會自動綁上這張發票。';

  @override
  String get uiInvoicesRecordAmount => '實付金額';

  @override
  String get uiInvoicesRecordAmountHint => '用了折抵就改成真正付的錢。';

  @override
  String get uiInvoicesRecordAmountWrong => '請填大於 0 的整數金額';

  @override
  String get uiInvoicesRecordDate => '日期';

  @override
  String get uiInvoicesRecordNote => '備註';

  @override
  String get uiInvoicesRecordCategory => '分類';

  @override
  String get uiInvoicesRecordNoCategory => '先不分類';

  @override
  String get uiInvoicesRecordAccount => '帳戶';

  @override
  String get uiInvoicesRecordNoAccount => '先不選帳戶';

  @override
  String get uiInvoicesRecordSave => '存好並綁定';

  @override
  String uiInvoicesRecordDone(Object name, Object amount) {
    return '已記好 $name $amount，也綁上發票了';
  }

  @override
  String get uiInvoicesRecordUndone => '已復原，剛記的那一筆刪掉了';

  @override
  String get uiInvoicesRecordUnsure =>
      '沒收到回應，不確定有沒有記好。內容都留著，連上網路後再按一次「存好並綁定」，不會記成兩筆。';

  @override
  String get uiInvoicesRecordOtherLedger => '已經換到別的帳本，沒有記。請切回個人帳本再試一次。';

  @override
  String uiInvoicesRecordNotBound(Object reason) {
    return '這一筆已經記好了，只是還沒綁上發票。$reason';
  }

  @override
  String get uiInvoicesRecordBindAgain => '再綁一次';

  @override
  String get uiInvoicesPayTitle => '付款與品項分類';

  @override
  String get uiInvoicesPayPending => '有金額要確認';

  @override
  String get uiInvoicesPayUnallocated => '還沒分到品項：';

  @override
  String get uiInvoicesPayVoucherHint => '用禮券或點數折掉的錢，沒有就留白。';

  @override
  String get uiInvoicesPayCovered => '整張都用禮券付清';

  @override
  String get uiInvoicesPayCoveredHint => '沒有實際付錢，不用綁定支出。每台裝置都看得到。';

  @override
  String get uiInvoicesPayProportional => '依價格比例分';

  @override
  String get uiInvoicesPayManual => '自己填';

  @override
  String get uiInvoicesPayBindFirst => '綁到支出、知道實際付了多少之後，才能填每一項的金額。';

  @override
  String get uiInvoicesPaySum => '已填';

  @override
  String get uiInvoicesPayWholeVoucher => '禮券折抵請填整數金額';

  @override
  String get uiInvoicesPayMustAddUp => '每個品項都要填整數金額，加起來要等於實際付的錢';

  @override
  String get uiInvoicesPaySave => '存好修改';

  @override
  String get uiInvoicesPaySaved => '付款與品項分類已存好';

  @override
  String get featuresInvoicesUnknownSeller => '店家未提供';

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
  String get featuresInvoicesTransactionDate => '支出日期';

  @override
  String get featuresInvoicesNoExpenses => '這天沒有可綁定的支出';

  @override
  String get featuresInvoicesAllocationMethod => '這張發票的分攤方式';

  @override
  String get featuresInvoicesNoItems => '店家未提供品項明細，支出按原交易分類計入。';

  @override
  String get featuresInvoicesPendingAllocation => '請確認各品項實付，完成前以原交易分類計入。';

  @override
  String get featuresInvoicesUseTransactionCategory => '沿用原交易分類';

  @override
  String get featuresInvoicesSaved => '已儲存';

  @override
  String get asyncStateFailedTitle => '暫時無法載入';

  @override
  String get asyncStateFailedHint => '你的資料都還在，可能是伺服器暫時沒有回應。';

  @override
  String get asyncStateOfflineTitle => '連不上網路';

  @override
  String get asyncStateOfflineHint => '你的資料都還在。確認網路連線後再試一次。';

  @override
  String get asyncStateForbiddenTitle => '沒有權限';

  @override
  String get uiCoreToday => '今天';

  @override
  String get uiCoreYesterday => '昨天';

  @override
  String get uiCoreOptional => '選填';

  @override
  String get uiCoreErrorHint => '你的資料都還在，可能是網路或伺服器暫時沒有回應。';

  @override
  String get uiGuideMore => '更多教學';

  @override
  String get uiGuideReplay => '重播動畫';

  @override
  String get uiGuidePlay => '播放示範';

  @override
  String get uiGuidePrevious => '上一步';

  @override
  String get uiGuideBack => '回到入門教學';

  @override
  String get uiGuideExample => '示範資料，不會寫入帳本';

  @override
  String get uiGuidePractice => '試記午餐';

  @override
  String get uiGuideDone => '已試記';

  @override
  String get uiGuideTitle => '使用教學';

  @override
  String get uiGuideSearch => '搜尋教學';

  @override
  String get uiGuideAll => '全部';

  @override
  String get uiGuideComplete => '標為已學';

  @override
  String get uiGuideCompleted => '已學完';

  @override
  String get uiGuideEmpty => '找不到相關教學，試試其他關鍵字。';

  @override
  String get uiGuideProgress => '已學';

  @override
  String get uiGuideNextLesson => '下一課';

  @override
  String get uiGuidePrevLesson => '上一課';

  @override
  String get uiGuideTopics => '教學目錄';

  @override
  String get uiGuideWeb => '網頁';

  @override
  String get uiGuideApp => 'App';

  @override
  String get uiGuideResult => '確認結果';

  @override
  String get uiGuideReset => '取消已學';

  @override
  String get uiGuideClearSearch => '清除搜尋';

  @override
  String get uiGuideProgressUnavailable => '目前無法保存教學進度，請稍後再試。';

  @override
  String uiLedgersJoinFrom(Object name, Object ledger) {
    return '$name 邀請你一起記「$ledger」';
  }

  @override
  String get uiLedgersJoinCanEditor => '加入後，你可以記帳和修改。';

  @override
  String get uiLedgersJoinCanViewer => '加入後，你只能看，不能新增或修改。';

  @override
  String get uiLedgersJoinSeen => '帳本裡的人會看到你的名字和信箱。你的個人帳本還是只有你看得到。';

  @override
  String uiLedgersJoinUntil(Object when) {
    return '$when 到期';
  }

  @override
  String uiLedgersJoinSoon(Object when) {
    return '快到期了，$when 之後就不能用。';
  }

  @override
  String get uiLedgersJoinLater => '晚點再說';

  @override
  String get uiLedgersJoinLaterDone => '邀請還留著，在「待處理」裡找得到';

  @override
  String uiLedgersJoinMore(Object count) {
    return '還有 $count 個邀請';
  }

  @override
  String get uiLedgersJoinLook => '看邀請';

  @override
  String get uiLedgersJoinReading => '正在讀取邀請…';

  @override
  String get uiLedgersJoinUnread => '現在讀不到這個邀請。';

  @override
  String get uiLedgersJoinDecline => '拒絕';

  @override
  String uiLedgersJoinDeclineName(Object ledger) {
    return '拒絕「$ledger」的邀請';
  }

  @override
  String get uiLedgersJoinDeclineTitle => '拒絕這個邀請？';

  @override
  String get uiLedgersJoinDeclineGone => '邀請會從你這裡消失，也不會再提醒';

  @override
  String get uiLedgersJoinDeclineTold => '對方會看到你選擇不加入';

  @override
  String get uiLedgersJoinDeclineAgain => '改變主意的話，請對方再邀請一次';

  @override
  String get uiLedgersJoinDeclineAction => '拒絕邀請';

  @override
  String uiLedgersJoinDeclined(Object ledger) {
    return '已拒絕「$ledger」的邀請';
  }

  @override
  String get uiLedgersJoinDeclineUnsure => '沒收到回應，不確定有沒有拒絕。邀請還在的話，再按一次就好。';

  @override
  String get uiLedgersJoinWrongAsk => '想用現在這個帳號加入，就把信箱傳給對方，請對方改邀請這個信箱。';

  @override
  String get uiLedgersJoinRelay => '你用 Apple 的「隱藏我的電子郵件」登入，所以信箱和邀請上的不一樣。';

  @override
  String get uiLedgersJoinSwitch => '換帳號登入';

  @override
  String get uiLedgersJoinCopyMine => '複製我的信箱';

  @override
  String get uiLedgersJoinExpiredTitle => '這個邀請過期了';

  @override
  String uiLedgersJoinExpired(Object when, Object ledger, Object name) {
    return '$when 到期的。想加入「$ledger」，請 $name 再邀請一次。';
  }

  @override
  String get uiLedgersJoinRevokedTitle => '這個邀請收回了';

  @override
  String uiLedgersJoinRevoked(Object ledger, Object name) {
    return '想加入「$ledger」的話，先問問 $name。';
  }

  @override
  String get uiLedgersJoinBrokenTitle => '這個連結不完整';

  @override
  String get uiLedgersJoinBroken => '網址可能被切斷了。不用找連結，用收到邀請的信箱登入，邀請會自己出現。';

  @override
  String get uiLedgersJoinOpen => '打開這本帳';

  @override
  String get uiLedgersJoinNoneTitle => '這個信箱沒有等待中的邀請';

  @override
  String uiLedgersJoinNone(Object email) {
    return '你現在用 $email 登入。邀請可能寄到你的另一個信箱，或已經過期、被收回。';
  }

  @override
  String uiLedgersWelcomeTitle(Object ledger) {
    return '你加入「$ledger」了';
  }

  @override
  String get uiLedgersWelcomeEditor => '現在記的帳會放進這本，大家都看得到。要記自己的，從左上角換回個人帳本。';

  @override
  String get uiLedgersWelcomeViewer => '你看得到這本帳全部的內容，不能新增或修改。要記自己的，從左上角換回個人帳本。';

  @override
  String get uiLedgersWelcomeMembers => '看有誰';

  @override
  String get uiLedgersInviteTooSoon => '今天已經寄給這個信箱好幾次了，明天再寄。急的話，把文字複製起來自己傳。';

  @override
  String get uiLedgersSentTitle => '邀請好了，跟對方說一聲';

  @override
  String uiLedgersSentBody(Object email) {
    return '信寄到 $email 了。對方用這個信箱登入就看得到邀請，不一定要點信。';
  }

  @override
  String uiLedgersSentNoMail(Object email) {
    return '邀請建立好了，但信沒有寄出去。對方用 $email 登入還是看得到，請把下面的文字傳給對方。';
  }

  @override
  String get uiLedgersShareTitle => '再提醒對方一次';

  @override
  String uiLedgersShareBody(Object email) {
    return '對方用 $email 登入，就會看到邀請。';
  }

  @override
  String get uiLedgersShareLabel => '傳給對方的文字';

  @override
  String uiLedgersShareText(Object ledger, Object email, Object url) {
    return '我在 AssetPilot 邀請你一起記「$ledger」。用 $email 登入，就會看到邀請：\n$url';
  }

  @override
  String get uiLedgersShareLine => '用 LINE 傳';

  @override
  String get uiLedgersShareCopy => '複製文字';

  @override
  String get uiLedgersShareCopied => '複製好了，貼給對方就可以';

  @override
  String get uiLedgersShareMore => '用別的方式傳';

  @override
  String get uiLedgersShareMail => '再寄一次信';

  @override
  String get uiLedgersShareSafe => '只有用這個信箱登入的人能加入，轉傳出去也不會讓別人進來。';

  @override
  String get uiLedgersRemind => '再提醒';

  @override
  String uiLedgersRemindName(Object email) {
    return '再提醒 $email';
  }

  @override
  String uiLedgersInviteExpired(Object role, Object when) {
    return '$role・$when 過期了';
  }

  @override
  String uiLedgersInviteRefused(Object role) {
    return '$role・對方選擇不加入';
  }

  @override
  String get uiLedgersInviteAgain => '再邀請一次';

  @override
  String uiLedgersInviteAgainName(Object email) {
    return '再邀請一次：$email';
  }

  @override
  String uiLedgersMemberJoined(Object name, Object ledger) {
    return '$name 加入「$ledger」了';
  }

  @override
  String uiEntryLoginInviteAs(Object email) {
    return '請用 $email 登入，才能加入。';
  }

  @override
  String get uiEntryLoginInviteAny => '請用收到邀請的那個信箱登入。';

  @override
  String get uiEntryLoginInviteFirst =>
      '第一次來，登入就會建立帳號。用 Apple 登入時，不要選「隱藏我的電子郵件」，信箱才對得上。';

  @override
  String get uiEntryLoginInviteNotAllowed =>
      '邀請還留著。把這個畫面傳給邀請你的人，請網站管理員開放你的信箱，再登入一次就能加入。';

  @override
  String get uiSettingsNotifyShared => '共用帳本';

  @override
  String get uiSettingsNotifySharedHint => '有人邀請你，或有人加入你的共用帳本時';

  @override
  String get uiLedgersJoinUnverifiedTitle => '有帳本邀請，先確認信箱是你的';

  @override
  String get uiLedgersJoinUnverified =>
      '邀請信寄到你登入用的信箱了，點信裡的連結，就看得到是誰、哪一本帳。找不到信的話，用同一個信箱的 Google 或 Apple 再登入一次。';

  @override
  String get uiLedgersJoinRefusedTitle => '你拒絕過這個邀請';

  @override
  String uiLedgersJoinRefused(Object ledger, Object name) {
    return '想加入「$ledger」的話，請 $name 再邀請一次。';
  }

  @override
  String uiLedgersJoinNoneIn(Object ledger) {
    return '你已經加入「$ledger」了，直接打開就能用。';
  }

  @override
  String get uiLedgersActDeclined => '選擇不加入帳本';

  @override
  String uiShellTodoInvites(Object count) {
    return '$count 個帳本邀請還沒回覆';
  }

  @override
  String uiShellTodoInviteHint(Object when) {
    return '還沒回覆，$when 到期';
  }

  @override
  String uiHomeTodoInvite(Object ledger) {
    return '「$ledger」的邀請還沒回覆';
  }

  @override
  String get uiAppLedgersOtherMailbox => '剛才用的信箱和這個帳號的不同，還看不到邀請。請改點信裡的連結。';

  @override
  String get uiGuidePause => '暫停示範';

  @override
  String get uiAdminSignupInvitedAdmin => '例外：收到超級管理員寄的帳本邀請，也能建立帳號。';

  @override
  String get uiAdminSignupInvitedMember => '例外：收到帳本邀請的人，也能建立帳號。';

  @override
  String get uiStartBody => '打金額、點分類、按「存好」。記錯了可以馬上復原。';

  @override
  String get uiStartTitle => '把首頁準備好';

  @override
  String get uiStartWhy => '再填兩個數字，首頁就能告訴你還能花多少、總共有多少。';

  @override
  String uiStartLeft(Object count) {
    return '還有 $count 件';
  }

  @override
  String get uiStartNext => '接著做下面幾件';

  @override
  String get uiStartRecord => '記下第一筆';

  @override
  String get uiStartBudget => '這個月想花多少？';

  @override
  String get uiStartBudgetHint => '先抓一個大概，隨時能改。';

  @override
  String get uiStartBudgetBoth => '這個月快結束了，會連下個月一起設好。';

  @override
  String uiStartBudgetDone(Object month, Object amount) {
    return '$month 月還能花 $amount';
  }

  @override
  String get uiStartBalance => '現在有多少錢？';

  @override
  String get uiStartBalanceHint => '填上現在的金額，總資產才會對。';

  @override
  String get uiStartBalanceMore => '再加一個銀行帳戶';

  @override
  String uiStartBalanceDone(Object amount) {
    return '總資產 $amount';
  }

  @override
  String get uiStartRecurring => '每個月固定要付什麼？';

  @override
  String get uiStartRecurringHint => '房租、電話費、訂閱設一次，時間到就自動記好。';

  @override
  String get uiStartFinished => '完成';

  @override
  String get uiStartHide => '收起來';

  @override
  String get uiStartHidden => '收起來了';

  @override
  String get uiStartNotKept => '沒有收好，下次打開還會看到。';

  @override
  String get uiStartAllDone => '首頁準備好了';

  @override
  String get uiStartAllDoneHint => '平常按＋記帳就好，其他功能用到再看。';

  @override
  String get uiStartOk => '知道了';

  @override
  String uiStartBack(Object date) {
    return '好久不見，上次記到 $date';
  }

  @override
  String get uiStartBackBody => '從今天接著記就好，中間的不用補。';

  @override
  String get uiStartToday => '記今天的';

  @override
  String get uiStartMissed => '匯入漏掉的紀錄';

  @override
  String get uiStartLast => '看上次的紀錄';

  @override
  String uiStartDay(Object month, Object day) {
    return '$month 月 $day 日';
  }

  @override
  String uiStartDayOfYear(Object year, Object month, Object day) {
    return '$year 年 $month 月 $day 日';
  }

  @override
  String get uiHomeWelcomeShared => '還沒有人記帳';

  @override
  String get uiHomeWelcomeSharedHint => '記下第一筆，大家都看得到。';

  @override
  String get uiHomeWelcomeViewerHint => '有人記帳以後，這裡就會出現。';

  @override
  String get uiAppStartFill => '填金額';
}

/// The translations for Chinese, as used in Taiwan, using the Han script (`zh_Hant_TW`).
class AppLocalizationsZhHantTw extends AppLocalizationsZh {
  AppLocalizationsZhHantTw() : super('zh_Hant_TW');

  @override
  String get notificationCaptureTitle => '從消費通知建立草稿';

  @override
  String get notificationCaptureEnable => '接收消費通知';

  @override
  String get notificationCaptureEnableHint =>
      '由捷徑接收所選 App 的通知，在這支 iPhone 建立待確認草稿。';

  @override
  String get notificationCaptureUnavailable => '目前無法使用消費通知辨識。';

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
  String get commonClose => '關閉';

  @override
  String get commonLoading => '載入中…';

  @override
  String get commonAdd => '新增';

  @override
  String get commonClear => '清除';

  @override
  String get commonSaving => '儲存中...';

  @override
  String get navReports => '統計報表';

  @override
  String get navAccounts => '帳戶管理';

  @override
  String get navCategories => '分類管理';

  @override
  String get navRecurring => '固定收支';

  @override
  String get navAdmin => '管理員';

  @override
  String get shellLogout => '登出';

  @override
  String get shellVersionInfo => '版本資訊';

  @override
  String get shellChangelogLoadFailed => '讀取版本資訊失敗';

  @override
  String get shellChangelogUpToDate => '已是最新版本';

  @override
  String get shellChangelogRecentContent => '最近更新內容';

  @override
  String get authLoginButton => '登入';

  @override
  String get authPasskeyButton => '使用 Passkey 登入';

  @override
  String get offlineDraftsTitle => '離線草稿';

  @override
  String get offlineDraftsEmpty => '目前沒有離線草稿。';

  @override
  String get offlineDraftsSavedHint => '已儲存為離線草稿 — 尚未入帳。稍後請前往「離線草稿」確認。';

  @override
  String get offlineDraftsPostedPhotoHint => '交易已經記好，照片還沒上傳。連線後請到「離線草稿」補傳。';

  @override
  String get offlineDraftsPostedNoPhotoHint =>
      '交易已經記好，但照片沒有上傳，也沒辦法先存在手機。請到這筆交易重新加照片。';

  @override
  String offlineDraftsPhotoPending(Object count) {
    return '另有 $count 張照片待補上傳';
  }

  @override
  String get offlineDraftsDiscardPostedHint =>
      '這筆交易已經在帳上，不會受影響。捨棄後，還沒上傳的照片不會補傳。';

  @override
  String get offlineDraftsSubmitAll => '全部送出';

  @override
  String get offlineDraftsConfirmSubmitAll => '確認送出全部草稿？';

  @override
  String get offlineDraftsSynced => '已入帳';

  @override
  String offlineDraftsSyncedCount(Object count) {
    return '已入帳 $count 筆';
  }

  @override
  String get authGoogleButton => '使用 Google 登入';

  @override
  String get authErrorsLoginFailed => '登入失敗';

  @override
  String get authErrorsGoogleStateFailed => '無法建立 Google 登入狀態';

  @override
  String get uiSettingsReload => '重新讀取';

  @override
  String get uiSettingsNotNow => '先不要';

  @override
  String get uiSettingsOffline => '現在沒有網路，什麼都沒有改。連上後再試一次。';

  @override
  String get uiSettingsUnsure => '沒收到回應，不確定有沒有改好。請重新讀取，看看現在的樣子再決定。';

  @override
  String get uiSettingsFailed => '沒有完成，什麼都沒有改。請過一會兒再試一次。';

  @override
  String get uiSettingsUnread => '讀不到';

  @override
  String uiSettingsShowAll(Object count) {
    return '顯示全部 $count 筆';
  }

  @override
  String get uiSettingsShowLess => '收起來';

  @override
  String uiSettingsWhen(Object day, Object time) {
    return '$day $time';
  }

  @override
  String get uiSettingsDeviceUnknown => '認不出來的裝置';

  @override
  String get uiSettingsSafetyTitle => '現在安不安全';

  @override
  String get uiSettingsSafetyGood => '目前安全';

  @override
  String uiSettingsSafetyGoodHint(Object methods) {
    return '有 $methods 種方式可以登入，也有復原碼。弄丟一台裝置還是進得來。';
  }

  @override
  String get uiSettingsSafetySingle => '目前安全，但只有一種登入方式';

  @override
  String get uiSettingsSafetySingleHint => '弄丟的話，要用復原碼救回帳號。多加一把 Passkey 會更方便。';

  @override
  String get uiSettingsSafetyLow => '復原碼快用完了';

  @override
  String uiSettingsSafetyLowHint(Object count) {
    return '只剩 $count 組。換一批新的，把舊的丟掉。';
  }

  @override
  String get uiSettingsSafetyNoCodes => '還差一步：沒有復原碼';

  @override
  String get uiSettingsSafetyNoCodesHint => '手機或 Passkey 弄丟時，要靠復原碼才救得回帳號。';

  @override
  String get uiSettingsSafetyRisk => '弄丟就進不來了';

  @override
  String get uiSettingsSafetyRiskHint => '只有一種登入方式，也沒有復原碼。現在就補一樣。';

  @override
  String get uiSettingsSafetyNone => '登出後會進不來';

  @override
  String get uiSettingsSafetyNoneHint => '這個帳號還沒有登入方式。請先新增一把 Passkey，再登出或換裝置。';

  @override
  String get uiSettingsSafetyUnknown => '暫時沒辦法判斷';

  @override
  String get uiSettingsSafetyUnknownHint => '登入方式或復原碼讀不到。你的帳號沒有改變。';

  @override
  String get uiSettingsSafetyMethods => '登入方式';

  @override
  String get uiSettingsSafetyCodes => '復原碼';

  @override
  String get uiSettingsSafetyDevices => '登入中的裝置';

  @override
  String uiSettingsSafetyMethodCount(Object count) {
    return '$count 種';
  }

  @override
  String uiSettingsSafetyCodeCount(Object count) {
    return '剩 $count 組';
  }

  @override
  String uiSettingsSafetyDeviceCount(Object count) {
    return '$count 台';
  }

  @override
  String get uiSettingsSafetyZero => '沒有';

  @override
  String get uiSettingsSafetyAddPasskey => '現在新增 Passkey';

  @override
  String get uiSettingsSafetyMakeCodes => '現在產生復原碼';

  @override
  String get uiSettingsMethodsTitle => '登入方式';

  @override
  String get uiSettingsMethodsHint => '用其中一種就能登入，這裡不用密碼。';

  @override
  String get uiSettingsMethodsGoogleOn => '已綁定。要換成另一個 Google 帳號時，請先解除綁定。';

  @override
  String get uiSettingsMethodsGoogleOff => '還沒綁定';

  @override
  String get uiSettingsMethodsGoogleClosed => '這個網站沒有開放 Google 登入，目前不能綁定。';

  @override
  String get uiSettingsMethodsGoogleIdle =>
      '以前綁定過，但這個網站現在沒有開放 Google 登入，不能用來登入。';

  @override
  String get uiSettingsMethodsGoogleUnread => '讀不到這個網站的登入設定。';

  @override
  String get uiSettingsMethodsLink => '綁定 Google 帳號';

  @override
  String get uiSettingsMethodsUnlink => '解除綁定';

  @override
  String get uiSettingsMethodsLinked => 'Google 帳號已綁定';

  @override
  String get uiSettingsMethodsLinkFailed => '沒有綁定成功，請再試一次。';

  @override
  String get uiSettingsMethodsUnlinkTitle => '解除綁定 Google？';

  @override
  String get uiSettingsMethodsUnlinkEffectsLogin => '之後不能再用這個 Google 帳號登入';

  @override
  String get uiSettingsMethodsUnlinkEffectsKeep => 'Passkey、已登入的裝置和帳目都不會變';

  @override
  String get uiSettingsMethodsUnlinkEffectsAgain =>
      '隨時可以再綁定回來，或綁定另一個 Google 帳號';

  @override
  String get uiSettingsMethodsUnlinkBlocked =>
      'Google 是你唯一的登入方式，解除後就進不來了。請先新增一把 Passkey。';

  @override
  String get uiSettingsMethodsUnlinked => '已解除綁定 Google';

  @override
  String get uiSettingsPasskeyNone => '還沒有 Passkey';

  @override
  String get uiSettingsPasskeyNoneHint => '建立後，用指紋、臉部或螢幕鎖就能登入。';

  @override
  String get uiSettingsPasskeyAdd => '新增 Passkey';

  @override
  String uiSettingsPasskeyMade(Object day) {
    return '$day建立';
  }

  @override
  String get uiSettingsPasskeySheetHint => 'Passkey 存在你的手機、電腦或密碼管理工具裡。';

  @override
  String get uiSettingsPasskeyName => '名稱';

  @override
  String get uiSettingsPasskeyNameHint => '寫下是哪一台裝置，之後才認得出來。';

  @override
  String get uiSettingsPasskeyNameNeeded => '請寫一個名稱。';

  @override
  String get uiSettingsPasskeySave => '存好名稱';

  @override
  String get uiSettingsPasskeyRenamed => '名稱改好了';

  @override
  String get uiSettingsPasskeyDelete => '刪除';

  @override
  String uiSettingsPasskeyDeleteTitle(Object name) {
    return '刪除「$name」？';
  }

  @override
  String get uiSettingsPasskeyEffectLogin => '之後不能再用它登入';

  @override
  String get uiSettingsPasskeyEffectDevices => '已經登入的裝置不會被登出';

  @override
  String get uiSettingsPasskeyEffectLocal => '裝置或密碼管理工具裡的那一份要自己刪';

  @override
  String get uiSettingsPasskeyLastBlocked =>
      '這是你唯一的登入方式，刪掉就進不來了。請先新增另一把 Passkey，或綁定 Google。';

  @override
  String uiSettingsPasskeyDeleted(Object name) {
    return '已刪除「$name」';
  }

  @override
  String get uiSettingsPasskeyUnread => '讀不到 Passkey 清單';

  @override
  String get uiSettingsCodesTitle => '復原碼';

  @override
  String get uiSettingsCodesHint => '手機弄丟、Passkey 不見時，用一組復原碼就能救回帳號。每組只能用一次。';

  @override
  String get uiSettingsCodesNone => '還沒有復原碼';

  @override
  String uiSettingsCodesLeft(Object count) {
    return '還有 $count 組可以用';
  }

  @override
  String uiSettingsCodesLeftHint(Object total, Object day) {
    return '共 $total 組，$day產生';
  }

  @override
  String get uiSettingsCodesUsedUp => '復原碼都用完了';

  @override
  String get uiSettingsCodesMake => '產生復原碼';

  @override
  String get uiSettingsCodesAgain => '換一批新的';

  @override
  String get uiSettingsCodesAgainTitle => '換一批新的復原碼？';

  @override
  String uiSettingsCodesAgainOld(Object count) {
    return '現在這 $count 組會馬上失效，紙本和檔案都要換掉';
  }

  @override
  String get uiSettingsCodesAgainNew => '會給你 10 組新的，只顯示一次';

  @override
  String get uiSettingsCodesUnsure =>
      '沒收到回應。新的可能已經產生，舊的也可能失效了，但這裡拿不到內容。請再產生一次，以最後看到的那一批為準。';

  @override
  String get uiSettingsCodesShowTitle => '把復原碼存好';

  @override
  String get uiSettingsCodesShowHint => '請立即妥善保存，這些復原碼只會顯示這一次。';

  @override
  String get uiSettingsCodesWhere => '可以印出來，或放進密碼管理工具。不要只存在這台裝置，也不要傳給別人。';

  @override
  String get uiSettingsCodesCopy => '複製';

  @override
  String get uiSettingsCodesCopied => '已複製';

  @override
  String get uiSettingsCodesDone => '我存好了';

  @override
  String get uiSettingsCodesCloseAnyway => '抄好了，關掉';

  @override
  String get uiSettingsSessionsTitle => '登入中的裝置';

  @override
  String get uiSettingsSessionsHint => '有不認得的，就把它登出。';

  @override
  String get uiSettingsSessionsHere => '這台裝置';

  @override
  String uiSettingsSessionsAt(Object when) {
    return '$when 登入';
  }

  @override
  String uiSettingsSessionsIp(Object ip) {
    return 'IP $ip';
  }

  @override
  String get uiSettingsSessionsEnd => '登出';

  @override
  String uiSettingsSessionsEndName(Object name) {
    return '登出 $name';
  }

  @override
  String get uiSettingsSessionsEndTitle => '登出這台裝置？';

  @override
  String get uiSettingsSessionsEffectNow => '那台裝置馬上要重新登入才能用';

  @override
  String get uiSettingsSessionsEffectUnsent =>
      '它如果有還沒上傳的帳，會留在那台裝置，重新登入同一個帳號後再送出';

  @override
  String get uiSettingsSessionsEffectMethod => '不是你的裝置時，也要刪掉不認得的 Passkey，它才進不來';

  @override
  String uiSettingsSessionsDone(Object name) {
    return '已登出「$name」';
  }

  @override
  String get uiSettingsSessionsUnread => '讀不到登入中的裝置';

  @override
  String uiSettingsSessionsAll(Object count) {
    return '顯示全部 $count 台';
  }

  @override
  String get uiSettingsLoginsTitle => '登入紀錄';

  @override
  String uiSettingsLoginsHint(Object count) {
    return '最近 $count 次成功的登入。';
  }

  @override
  String get uiSettingsLoginsNone => '還沒有登入紀錄';

  @override
  String get uiSettingsLoginsUnread => '讀不到登入紀錄';

  @override
  String get uiSettingsLoginsAdmin => '管理員身分';

  @override
  String get uiSettingsLoginsLocal => '內部網路';

  @override
  String get uiSettingsLoginsPassword => '密碼';

  @override
  String get uiSettingsLoginsRecovery => '復原碼';

  @override
  String uiSettingsLoginsWith(Object method) {
    return '用$method';
  }

  @override
  String get uiSettingsProfileTitle => '個人資料';

  @override
  String get uiSettingsProfileName => '顯示名稱';

  @override
  String get uiSettingsProfileNameHint => '共用帳本的成員會看到';

  @override
  String get uiSettingsProfileNameSheet => '改顯示名稱';

  @override
  String get uiSettingsProfileNameNeeded => '請寫一個名稱。';

  @override
  String get uiSettingsProfileNameSaved => '名稱改好了';

  @override
  String get uiSettingsProfileEmail => '電子郵件';

  @override
  String get uiSettingsProfileEmailHint => '登入和邀請都認這個信箱，不能改';

  @override
  String get uiSettingsProfileUnset => '沒有設定';

  @override
  String get uiSettingsProfileSave => '存好';

  @override
  String get uiSettingsPrefsTitle => '記帳習慣';

  @override
  String get uiSettingsPrefsTimezone => '時區';

  @override
  String get uiSettingsPrefsTimezoneHint => '決定個人帳本的「今天」和每個月從哪裡算起';

  @override
  String get uiSettingsPrefsTimezoneSheet => '改時區';

  @override
  String get uiSettingsPrefsTimezoneBody =>
      '個人帳本的今天、本月和固定收支的日期，都照這個時區算。已經記的帳不會改日期。共用帳本有自己的時區，不受影響。';

  @override
  String uiSettingsPrefsTimezoneHere(Object name) {
    return '這台裝置在 $name，';
  }

  @override
  String uiSettingsPrefsTimezoneUse(Object name) {
    return '改成 $name';
  }

  @override
  String get uiSettingsPrefsTimezoneSaved => '時區改好了';

  @override
  String uiSettingsPrefsTimezoneNow(Object name, Object time) {
    return '$name現在是 $time';
  }

  @override
  String get uiSettingsPrefsCurrency => '預設幣別';

  @override
  String get uiSettingsPrefsCurrencyHint => '新增帳戶時先選這個';

  @override
  String get uiSettingsPrefsCurrencySheet => '改預設幣別';

  @override
  String get uiSettingsPrefsCurrencyBody => '只是新增時先幫你選好，已經有的帳戶和交易不會換幣別。';

  @override
  String get uiSettingsPrefsCurrencyBad => '請寫三個英文字母，例如 THB。';

  @override
  String get uiSettingsPrefsCurrencySaved => '預設幣別改好了';

  @override
  String get uiSettingsPrefsAssist => '智慧輔助';

  @override
  String get uiSettingsPrefsAssistHint => '記帳時建議分類，找出可能是固定收支的帳';

  @override
  String get uiSettingsPrefsAssistOn => '智慧輔助已打開';

  @override
  String get uiSettingsPrefsAssistOff => '智慧輔助已關閉';

  @override
  String get uiSettingsDataTitle => '我的資料';

  @override
  String get uiSettingsDataExport => '匯出與備份';

  @override
  String get uiSettingsDataExportHint => '下載交易，或把整份資料存成一個檔案';

  @override
  String get uiSettingsLeaveTitle => '登出與刪除';

  @override
  String get uiSettingsLeaveSignOutHint => '登出後，這台裝置要重新登入才能看帳。';

  @override
  String get uiSettingsLeaveSignOutRisk => '你還沒有登入方式，登出後會進不來。請先新增一把 Passkey。';

  @override
  String get uiSettingsLeaveDelete => '刪除我的帳號';

  @override
  String get uiSettingsLeaveDeleteHint => '刪除帳號與個人帳本資料，完成後無法復原。';

  @override
  String get uiSettingsLeaveDeleteTitle => '刪除我的帳號？';

  @override
  String get uiSettingsLeaveDeleteBody => '帳號與個人帳本資料會刪除，完成後無法復原。請先匯出要保留的資料。';

  @override
  String get uiSettingsLeaveEffectBooks => '個人帳本的交易、帳戶、投資、發票與照片全部刪除';

  @override
  String get uiSettingsLeaveEffectShared => '你會離開共用的帳本，那些帳會留給其他成員';

  @override
  String get uiSettingsLeaveEffectTools =>
      'Passkey、復原碼、通知、API 權杖和 AI 工具的連線全部失效';

  @override
  String get uiSettingsLeaveBackup => '先下載備份';

  @override
  String uiSettingsLeaveConfirm(Object email) {
    return '輸入 $email 來確認';
  }

  @override
  String get uiSettingsLeaveConfirmHint => '輸入一樣的信箱，才能按刪除。';

  @override
  String get uiSettingsLeaveForever => '永久刪除帳號';

  @override
  String get uiSettingsNotifyUnread => '讀不到通知的狀態';

  @override
  String get uiSettingsNotifyKinds => '要通知哪些';

  @override
  String get uiSettingsNotifyKindsUnread => '讀不到通知的種類';

  @override
  String uiSettingsNotifyKindOn(Object name) {
    return '「$name」會通知你';
  }

  @override
  String uiSettingsNotifyKindOff(Object name) {
    return '「$name」不再通知';
  }

  @override
  String get uiSettingsNotifyBill => '帳單到期';

  @override
  String get uiSettingsNotifyBillHint => '信用卡結帳日當天，這一期有刷卡才通知';

  @override
  String get uiSettingsNotifyBudget => '預算超標';

  @override
  String get uiSettingsNotifyBudgetHint => '花費超過預算時，每項預算每個月一次';

  @override
  String get uiSettingsNotifyDividend => '股利發放';

  @override
  String get uiSettingsNotifyDividendHint => '股利發放日當天';

  @override
  String get uiSettingsNotifyDevices => '收通知的裝置';

  @override
  String get uiSettingsNotifyDevicesHint => '換手機或不用的裝置，可以從這裡拿掉。';

  @override
  String get uiSettingsNotifyDevicesNone => '還沒有裝置';

  @override
  String get uiSettingsNotifyDevicesNoneHint => '打開通知後，會出現在這裡，也可以傳一則測試。';

  @override
  String get uiSettingsNotifyDevicesUnread => '讀不到收通知的裝置';

  @override
  String uiSettingsNotifySince(Object when) {
    return '$when 打開';
  }

  @override
  String uiSettingsNotifyLast(Object when) {
    return '上次收到 $when';
  }

  @override
  String get uiSettingsNotifyNever => '還沒收到過';

  @override
  String get uiSettingsNotifyDead => '送不到，已經停了';

  @override
  String get uiSettingsNotifyRemove => '拿掉';

  @override
  String uiSettingsNotifyRemoveName(Object name) {
    return '拿掉 $name';
  }

  @override
  String get uiSettingsNotifyRemoveTitle => '拿掉這台裝置？';

  @override
  String get uiSettingsNotifyRemoveEffect => '它不會再收到推播通知';

  @override
  String get uiSettingsNotifyRemoveKeep => '它不會被登出，帳目也不會變';

  @override
  String get uiSettingsNotifyRemoveAgain => '想再收到，要用那台裝置重新打開通知';

  @override
  String uiSettingsNotifyRemoved(Object name) {
    return '已拿掉「$name」';
  }

  @override
  String get uiSettingsNotifyTest => '傳送測試通知';

  @override
  String uiSettingsNotifyTestSent(Object count) {
    return '測試通知送到 $count 台裝置了。沒看到的話，看看是不是開了勿擾模式。';
  }

  @override
  String uiSettingsNotifyTestFailed(Object reason) {
    return '測試通知送不出去：$reason';
  }

  @override
  String get uiSettingsNotifyTestUnsure => '沒收到回應，不確定有沒有送出去。看看裝置有沒有跳出通知。';

  @override
  String get uiSettingsHomeYou => '你和一起記帳的人';

  @override
  String get uiSettingsHomeAccountHint => '登入方式、復原碼、裝置、時區、登出';

  @override
  String get uiSettingsHomeLedgersHint => '和誰一起記帳、每個人能做什麼';

  @override
  String get uiSettingsHomeSafetyGood => '安全';

  @override
  String get uiSettingsHomeSafetySingle => '安全';

  @override
  String get uiSettingsHomeSafetyLow => '復原碼快用完';

  @override
  String get uiSettingsHomeSafetyNoCodes => '沒有復原碼';

  @override
  String get uiSettingsHomeSafetyRisk => '需要處理';

  @override
  String get uiSettingsHomeSafetyNone => '需要處理';

  @override
  String get uiSettingsHomePushOn => '已打開';

  @override
  String get uiSettingsHomePushOff => '沒有打開';

  @override
  String get uiSettingsHomeLook => '畫面';

  @override
  String get uiSettingsHomeLookHint => '馬上生效，只影響這台裝置。';

  @override
  String get uiSettingsHomeBooks => '記帳';

  @override
  String get uiSettingsHomeCategoriesHint => '收入和支出怎麼分';

  @override
  String get uiSettingsHomeTagsHint => '替交易加上自己的記號';

  @override
  String get uiSettingsHomeTransferHint => '下載備份，或把別處的資料放進來';

  @override
  String get uiSettingsHomeLinks => '和其他工具連線';

  @override
  String get uiSettingsHomeAiHint => '讓 ChatGPT、Claude 查帳或記帳';

  @override
  String get uiSettingsHomeApiHint => '用自己的程式或捷徑記帳';

  @override
  String get uiSettingsHomeSite => '服務資訊';

  @override
  String get uiSettingsHomeAdminHint => '使用者、註冊、寄信與排程';

  @override
  String get uiSettingsHomeAccount => '帳號與安全';

  @override
  String get uiSettingsHomeLedgers => '帳本與成員';

  @override
  String get settingsAccountPasskeyTitle => 'Passkey 管理';

  @override
  String get settingsAccountReauthConfirm => '用 Passkey 確認';

  @override
  String get settingsAccountReauthConfirmed => '已確認是你本人，請在五分鐘內按下面的按鈕繼續。';

  @override
  String get settingsAccountReauthRelogin => '重新登入';

  @override
  String get settingsAccountUnknownDevice => '未知裝置';

  @override
  String get settingsAccountNoSessions => '尚無登入裝置紀錄';

  @override
  String get settingsAccountDeleteTitle => '刪除帳號';

  @override
  String get dashboardUncategorized => '未分類';

  @override
  String get dashboardOverviewIncome => '收入';

  @override
  String get dashboardOverviewExpense => '支出';

  @override
  String get dashboardTableDate => '日期';

  @override
  String get dashboardTableCategory => '分類';

  @override
  String get dashboardTableAmount => '金額';

  @override
  String get dashboardFiltersPreviousMonth => '上一月';

  @override
  String get dashboardFiltersNextMonth => '下一月';

  @override
  String get publicCommonPrivacy => '隱私權政策';

  @override
  String get publicCommonTerms => '服務條款';

  @override
  String publicCommonLastUpdated(Object date) {
    return '最後更新日期：$date';
  }

  @override
  String get publicCommonDatesApiCredits => '2026 年 12 月 27 日';

  @override
  String get uiEntryPlace => '帳目存在這個網站自己的資料庫，由管理員保管。';

  @override
  String get uiEntryLoginLine => '登入後繼續記帳';

  @override
  String get uiEntryLoginInvite => '登入後就能打開共用帳本的邀請';

  @override
  String get uiEntryLoginNoGoogle => '目前可使用 Passkey 登入。';

  @override
  String get uiEntryLoginStuck => '登不進去？';

  @override
  String get uiEntryLoginRecoverTitle => '用復原碼救回帳號';

  @override
  String get uiEntryLoginRecoverHint => '換了手機，或 Passkey 不見了。要有之前存好的復原碼。';

  @override
  String get uiEntryLoginPasskeyTitle => '什麼是 Passkey';

  @override
  String get uiEntryLoginPasskeyHint =>
      '用指紋、臉部或螢幕鎖登入，不用記密碼。只能在建立過的裝置，或有同步的裝置上使用。';

  @override
  String get uiEntryLoginFirstTitle => '第一次來';

  @override
  String get uiEntryLoginFirstOpen => '首次使用支援註冊的登入方式，就會幫你建立帳號。';

  @override
  String get uiEntryLoginFirstList =>
      '請管理員先加入你的信箱，再用相同信箱註冊。若使用 Apple 的「隱藏我的電子郵件」，請提供 Apple 為此服務產生的轉寄地址。';

  @override
  String get uiEntryLoginFirstClosed => '這裡目前不開放新帳號。已有帳號的話，請用原本的方式登入。';

  @override
  String get uiEntryLoginConfigTitle => '登入方式沒有全部載入';

  @override
  String get uiEntryLoginConfigHint => '請重新載入登入方式後再試一次。';

  @override
  String get uiEntryProblemNetworkTitle => '連不上網站';

  @override
  String get uiEntryProblemNetworkHint => '檢查網路後再試一次。你的帳目都還在。';

  @override
  String get uiEntryProblemServerTitle => '伺服器暫時沒有回應';

  @override
  String get uiEntryProblemServerHint => '你的帳目都還在，請過一會兒再試一次。';

  @override
  String get uiEntryProblemTooManyTitle => '試太多次了';

  @override
  String get uiEntryProblemTooManyHint => '為了安全先暫停一下，請 15 分鐘後再試。';

  @override
  String get uiEntryProblemDisabledTitle => '這個帳號被停用了';

  @override
  String get uiEntryProblemDisabledHint => '停用期間無法登入，帳目仍會保留。需要協助時，請查看網站的聯絡方式。';

  @override
  String get uiEntryProblemSetupUnfinishedTitle => '這個網站還沒有設定好';

  @override
  String get uiEntryProblemSetupUnfinishedHint => '請架設的人先完成首次設定。';

  @override
  String get uiEntryProblemHumanTitle => '請先完成真人驗證';

  @override
  String get uiEntryProblemHumanHint => '勾選按鈕上方的方塊，再登入一次。';

  @override
  String get uiEntryProblemHumanDownTitle => '真人驗證暫時不能用';

  @override
  String get uiEntryProblemGoogleExpiredTitle => 'Google 登入放太久了';

  @override
  String get uiEntryProblemGoogleExpiredHint => '視窗開太久，或同時開了兩個登入頁。再按一次就可以。';

  @override
  String get uiEntryProblemGoogleRejectedTitle => 'Google 沒有完成登入';

  @override
  String get uiEntryProblemGoogleRejectedHint => '請再試一次，或改用先前設定的登入方式。';

  @override
  String get uiEntryProblemGoogleSetupTitle => 'Google 登入還沒有設定好';

  @override
  String get uiEntryProblemGoogleSetupHint => '請改用先前設定的登入方式。';

  @override
  String get uiEntryProblemGoogleUnverifiedTitle => 'Google 帳號的信箱還沒有驗證';

  @override
  String get uiEntryProblemGoogleUnverifiedHint => '先到 Google 完成信箱驗證，再回來登入。';

  @override
  String get uiEntryProblemOtherGoogleTitle => '這個信箱連結的是另一個 Google 帳號';

  @override
  String get uiEntryProblemOtherGoogleHint =>
      '請換成原本的 Google 帳號，或用 Passkey 登入，再到帳號設定更換。';

  @override
  String get uiEntryProblemEmailNotAllowedTitle => '這個信箱還不能註冊';

  @override
  String get uiEntryProblemEmailNotAllowedHint =>
      '已有帳號的話，請用原本的方式登入。第一次註冊時，請使用管理員已允許的信箱。';

  @override
  String get uiEntryProblemRegistrationClosedTitle => '這裡目前不開放新帳號';

  @override
  String get uiEntryProblemRegistrationClosedHint => '這裡只開放既有帳號登入。請使用原本的登入方式。';

  @override
  String get uiEntryProblemGoogleTitle => 'Google 登入沒有成功';

  @override
  String get uiEntryProblemGoogleHint => '請再試一次，或改用先前設定的登入方式。';

  @override
  String get uiEntryProblemPasskeyCancelledTitle => 'Passkey 登入沒有完成';

  @override
  String get uiEntryProblemPasskeyExpiredTitle => '這次登入放太久了';

  @override
  String get uiEntryProblemPasskeyExpiredHint => '再按一次就可以。';

  @override
  String get uiEntryProblemPasskeyUnknownTitle => '這把 Passkey 在這裡不能用';

  @override
  String get uiEntryProblemPasskeyUnknownHint =>
      '它可能已經被移除。請換另一把 Passkey，或用復原碼救回帳號。';

  @override
  String get uiEntryProblemPasskeyRejectedTitle => 'Passkey 沒有通過檢查';

  @override
  String get uiEntryProblemPasskeyRejectedHint =>
      '請再試一次。還是不行的話，換另一把 Passkey，或用復原碼救回帳號。';

  @override
  String get uiEntryProblemPasskeyTitle => 'Passkey 登入沒有成功';

  @override
  String get uiEntryProblemPasskeyHint => '請再試一次。還是不行的話，用復原碼救回帳號。';

  @override
  String get uiAppEntryWaitGoogle => '請在瀏覽器完成 Google 登入，完成後會回到這裡。';

  @override
  String get uiAppEntryWaitPasskey => '請在瀏覽器完成確認，完成後會回到這裡。';

  @override
  String get uiAppEntryWaitClosed => '瀏覽器已經關掉的話，按「取消」再登入一次。';

  @override
  String get uiAppEntryLapsed => '登入已經失效，再登入一次就能繼續';

  @override
  String get uiAppEntryServerTitle => 'App 連到哪裡';

  @override
  String uiAppEntryServerHint(Object host) {
    return '$host。這是固定的，不能在 App 裡更改。';
  }

  @override
  String get uiAppEntryProblemBrowserTitle => '瀏覽器沒有打開';

  @override
  String get uiAppEntryProblemBrowserHint =>
      '請確認手機裝了瀏覽器，例如 Chrome 或 Safari，再按一次。';

  @override
  String get uiAppEntryProblemGoogleUnfinishedTitle => 'Google 登入沒有完成';

  @override
  String get uiAppEntryProblemGoogleUnfinishedHint =>
      '可能是取消了，或等超過五分鐘。要登入就再按一次。';

  @override
  String get uiAppEntryProblemPasskeyUnfinishedHint =>
      '可能是取消了，或等超過五分鐘。再按一次，或看下面的「登不進去？」。';

  @override
  String get uiAppEntryProblemHumanDownHint => '可能是網路擋住了。換個網路，或過一會兒再試。';

  @override
  String get uiAppEntryProblemOriginSetupTitle => '伺服器還沒有開放 App 登入';

  @override
  String get uiAppEntryProblemOriginSetupHint => '請先用瀏覽器開啟平常登入的網站。';

  @override
  String get uiAppEntryProblemIntegrityTitle => '這個 App 沒有通過安全檢查';

  @override
  String get uiAppEntryProblemIntegrityHint =>
      '請從 Google Play 安裝官方的 AssetPilot 再試一次，或改用 Passkey。';

  @override
  String get uiAppEntryProblemAppleTitle => 'Apple 登入沒有成功';

  @override
  String get uiAppEntryProblemAppleHint => '請再試一次，或改用先前設定的登入方式。';

  @override
  String get uiAppStartAddTitle => '記下今天的午餐';

  @override
  String get uiAppStartHomeTitle => '這個月還能花多少？';

  @override
  String get publicHomeTagline => '個人資產管理';

  @override
  String get publicApiCreditsPageTitle => 'API 使用與授權';

  @override
  String get publicApiCreditsPageDescription =>
      '這裡列出 AssetPilot 會用到的外部服務，以及什麼時候會用到。完整的資料用途與其他選用整合，請看隱私權政策。';

  @override
  String get publicApiCreditsPageServiceKindsData => '資料查詢';

  @override
  String get publicApiCreditsPageServiceKindsAuth => '身份驗證';

  @override
  String get publicApiCreditsPageServiceKindsEmail => 'Email 通道';

  @override
  String get publicApiCreditsPageServiceKindsBackup => '雲端備份';

  @override
  String get publicApiCreditsPageServiceKindsPush => '手機通知';

  @override
  String get publicApiCreditsPageServiceKindsProtect => '安全與診斷';

  @override
  String get publicApiCreditsPageTransparencyText =>
      '不同功能會送出完成該功能所需的資料。以下說明各項傳輸的時機與範圍。';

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
  String publicApiCreditsPageServiceSummary(Object total) {
    return '此清單共 $total 項。服務方案與授權條款請查閱各官方網站。';
  }

  @override
  String get publicApiCreditsPageOfficialSite => '官方網站';

  @override
  String get featuresCommonAccount => '帳戶';

  @override
  String get featuresCommonDate => '日期';

  @override
  String get featuresCommonNote => '備註';

  @override
  String get featuresCommonStock => '股票';

  @override
  String get featuresCommonType => '類型';

  @override
  String get featuresCommonCurrency => '幣別';

  @override
  String get featuresCommonIncome => '收入';

  @override
  String get featuresCommonExpense => '支出';

  @override
  String get featuresCommonExcludeFromStats => '不計入統計';

  @override
  String get uiCategoriesAdd => '新增分類';

  @override
  String get uiCategoriesEdit => '編輯分類';

  @override
  String get uiCategoriesCountHead => '今年用了幾筆';

  @override
  String uiCategoriesCount(Object count) {
    return '$count 筆';
  }

  @override
  String get uiCategoriesCountNote => '父分類的筆數包含底下的子分類。';

  @override
  String get uiCategoriesSearch => '搜尋分類';

  @override
  String uiCategoriesSearchNone(Object keyword) {
    return '找不到「$keyword」';
  }

  @override
  String get uiCategoriesSearchClear => '清除搜尋';

  @override
  String get uiCategoriesSort => '調整順序';

  @override
  String get uiCategoriesEmptyExpense => '還沒有支出分類';

  @override
  String get uiCategoriesEmptyIncome => '還沒有收入分類';

  @override
  String get uiCategoriesEmptyHint => '新增之後，記帳時就能選。';

  @override
  String get uiCategoriesEmptyViewer => '帳本的人新增之後，就會出現在這裡。';

  @override
  String get uiCategoriesRestore => '加回預設分類';

  @override
  String uiCategoriesRestored(Object count) {
    return '加回了 $count 個分類';
  }

  @override
  String get uiCategoriesRestoredNone => '預設分類都在，沒有需要加回的。';

  @override
  String get uiCategoriesFormName => '名稱';

  @override
  String get uiCategoriesFormNeedName => '請輸入名稱';

  @override
  String uiCategoriesFormNameUsed(Object name) {
    return '已經有「$name」了，換一個名稱';
  }

  @override
  String get uiCategoriesFormIconHint => '圖示會依名稱自動換';

  @override
  String get uiCategoriesFormParent => '放在哪裡';

  @override
  String get uiCategoriesFormTop => '最上層';

  @override
  String uiCategoriesFormUnder(Object name) {
    return '「$name」底下';
  }

  @override
  String get uiCategoriesFormParentHint => '只能分兩層。';

  @override
  String get uiCategoriesFormHasChildren => '底下有子分類，不能再放到別的分類底下。';

  @override
  String get uiCategoriesFormColor => '顏色';

  @override
  String get uiCategoriesFormAuto => '自動，依名稱';

  @override
  String get uiCategoriesFormOther => '灰色';

  @override
  String get uiCategoriesFormCustom => '目前的顏色';

  @override
  String get uiCategoriesFormColor1 => '橘色';

  @override
  String get uiCategoriesFormColor2 => '藍綠色';

  @override
  String get uiCategoriesFormColor3 => '莓紅色';

  @override
  String get uiCategoriesFormColor4 => '天藍色';

  @override
  String get uiCategoriesFormColor5 => '橄欖色';

  @override
  String get uiCategoriesFormColor6 => '紫色';

  @override
  String get uiCategoriesFormColor7 => '草綠色';

  @override
  String get uiCategoriesFormColor8 => '咖啡色';

  @override
  String get uiCategoriesFormColor9 => '深藍色';

  @override
  String get uiCategoriesFormColor10 => '淡紫色';

  @override
  String uiCategoriesFormUsed(Object year, Object total) {
    return '今年 $year 筆，全部 $total 筆';
  }

  @override
  String uiCategoriesFormUsedAll(Object total) {
    return '全部 $total 筆';
  }

  @override
  String get uiCategoriesFormUnused => '還沒有交易用到';

  @override
  String get uiCategoriesFormSee => '看這些交易';

  @override
  String get uiCategoriesFormAddChild => '新增子分類';

  @override
  String get uiCategoriesFormGone => '這個分類已經被刪掉了';

  @override
  String uiCategoriesFormUpdated(Object name) {
    return '已改好「$name」';
  }

  @override
  String uiCategoriesFormCreated(Object name) {
    return '已新增「$name」';
  }

  @override
  String get uiCategoriesArrangeHint => '記帳選分類時，也照這個順序。';

  @override
  String get uiCategoriesArrangeWhich => '要排哪一層';

  @override
  String get uiCategoriesArrangeTop => '最上層的分類';

  @override
  String uiCategoriesArrangeToTop(Object name) {
    return '把「$name」移到最上面';
  }

  @override
  String uiCategoriesArrangeUp(Object name) {
    return '把「$name」往上移';
  }

  @override
  String uiCategoriesArrangeDown(Object name) {
    return '把「$name」往下移';
  }

  @override
  String get uiCategoriesArrangeDone => '順序存好了';

  @override
  String get uiCategoriesArrangeNone => '這一層不到兩個分類，不用排。';

  @override
  String uiCategoriesDelTitle(Object name) {
    return '刪除「$name」？';
  }

  @override
  String get uiCategoriesDelChecking => '正在看有沒有交易用到…';

  @override
  String get uiCategoriesDelFailed => '讀不到這個分類有幾筆交易，先不刪。';

  @override
  String uiCategoriesDelUsed(Object count, Object name) {
    return '有 $count 筆交易用到「$name」，要先改到別的分類才能刪。只改分類，日期和金額都不變。';
  }

  @override
  String uiCategoriesDelUsedChildren(Object name, Object count) {
    return '「$name」和底下的子分類共有 $count 筆交易，要先改到別的分類才能刪。只改分類，日期和金額都不變。';
  }

  @override
  String get uiCategoriesDelTarget => '改到哪個分類';

  @override
  String get uiCategoriesDelNeedTarget => '先選要改到哪個分類';

  @override
  String get uiCategoriesDelNoTarget => '沒有其他同類的分類可以改。先新增一個，再回來刪除。';

  @override
  String get uiCategoriesDelMoveAndDelete => '改好並刪除';

  @override
  String uiCategoriesDelMoving(Object done, Object left) {
    return '已改 $done 筆，還有 $left 筆…';
  }

  @override
  String uiCategoriesDelChildren(Object count, Object names) {
    return '會一起刪除 $count 個子分類：$names';
  }

  @override
  String get uiCategoriesDelNoTransactions => '沒有交易用到它，記好的帳都不受影響。';

  @override
  String get uiCategoriesDelInvoice => '發票品項如果選了它，會變成還沒分類。';

  @override
  String uiCategoriesDelRules(Object names) {
    return '固定收支「$names」也用這個分類，刪掉後會停止自動記帳。請先換一個分類。';
  }

  @override
  String get uiCategoriesDelRulesLink => '去換分類';

  @override
  String uiCategoriesDelPlans(Object names) {
    return '用到它的預算和存錢目標（$names）會找不到分類，要重新選。';
  }

  @override
  String get uiCategoriesDelBudget => '這個月的預算';

  @override
  String uiCategoriesDelPartly(Object count) {
    return '還有 $count 筆不能從這裡改，分類還沒刪。請到交易頁修改後再試一次。';
  }

  @override
  String get uiCategoriesDelConflict => '有交易剛被別人改過，分類還沒刪。已經改好的會留著，再試一次會接著改。';

  @override
  String get uiCategoriesDelUnsure => '沒收到回應，不確定做到哪裡。再試一次會先核對，接著做完。';

  @override
  String uiCategoriesDelDone(Object name) {
    return '已刪除「$name」';
  }

  @override
  String get uiCategoriesHeadExpense => '支出分類';

  @override
  String get uiCategoriesHeadIncome => '收入分類';

  @override
  String get featuresRecurringAdd => '新增固定收支';

  @override
  String get featuresRecurringEdit => '編輯固定收支';

  @override
  String get featuresRecurringFxFeeLabel => '海外手續費（TWD）';

  @override
  String get featuresRecurringFrequency => '頻率';

  @override
  String get featuresRecurringStartDate => '起始日期';

  @override
  String get featuresRecurringFrequencyLabelsDaily => '每日';

  @override
  String get featuresRecurringFrequencyLabelsWeekly => '每週';

  @override
  String get featuresRecurringFrequencyLabelsMonthly => '每月';

  @override
  String get featuresRecurringFrequencyLabelsYearly => '每年';

  @override
  String uiPlanDay(Object month, Object day) {
    return '$month 月 $day 日';
  }

  @override
  String uiPlanDayYear(Object year, Object month, Object day) {
    return '$year 年 $month 月 $day 日';
  }

  @override
  String get uiPlanSave => '存好';

  @override
  String get uiPlanSaveChanges => '存好修改';

  @override
  String get uiPlanDelete => '刪除';

  @override
  String get uiPlanNoUndo => '刪除後不能復原。';

  @override
  String get uiPlanUnsure => '沒收到回應，不確定有沒有存好。按「再試一次」會先核對，不會存成兩筆。';

  @override
  String get uiPlanEdit => '編輯';

  @override
  String get uiBudgetTotalName => '總預算';

  @override
  String get uiBudgetFixedTitle => '固定支出';

  @override
  String uiBudgetFixedShare(Object amount, Object percent) {
    return '平均每月 $amount，占總預算的 $percent%';
  }

  @override
  String uiBudgetFixedOver(Object amount, Object over) {
    return '平均每月 $amount，比總預算多 $over';
  }

  @override
  String uiBudgetFixedMonthly(Object amount) {
    return '平均每月 $amount';
  }

  @override
  String uiBudgetFixedStopped(Object count) {
    return '$count 筆固定支出停住了，不會自動記帳。';
  }

  @override
  String uiBudgetFixedMore(Object count, Object amount) {
    return '還有 $count 筆，共 $amount';
  }

  @override
  String get uiBudgetFixedAllPaid => '這個月的都扣完了。';

  @override
  String get uiGoalsEmpty => '還沒有存錢目標';

  @override
  String uiGoalsRemaining(Object amount) {
    return '還差 $amount';
  }

  @override
  String uiGoalsFinish(Object month) {
    return '$month存到';
  }

  @override
  String get uiGoalsOnTime => '和目標同一個月';

  @override
  String get uiGoalsPaceSoon => '滿兩週後估算';

  @override
  String get uiGoalsPaceNone => '還沒開始存';

  @override
  String get uiGoalsPaceFar => '50 年內存不到';

  @override
  String get uiGoalsPlanEmpty => '還沒有貸款';

  @override
  String get uiGoalsPaceFlat => '設定目標後沒有變多';

  @override
  String get uiRecurringAdd => '新增固定收支';

  @override
  String get uiRecurringResume => '恢復';

  @override
  String get uiRecurringPause => '暫停';

  @override
  String get uiRecurringStatsOut => '不計入統計';

  @override
  String get uiRecurringStatsIn => '計入統計';

  @override
  String uiRecurringMissedMany(Object date, Object count) {
    return '從 $date起有 $count 期還沒記。';
  }

  @override
  String uiRecurringMissedOne(Object date) {
    return '$date這一期還沒記。';
  }

  @override
  String get uiRecurringCatchUp => '現在補記';

  @override
  String uiRecurringTrouble(Object count) {
    return '$count 筆沒有自動記帳';
  }

  @override
  String get uiRecurringSoon => '接下來 7 天';

  @override
  String uiRecurringCaughtUp(Object count) {
    return '補記了 $count 筆';
  }

  @override
  String get uiRecurringNothing => '沒有需要補記的';

  @override
  String uiRecurringSumExcluded(Object count) {
    return '有 $count 筆不計入統計，沒有算進來。';
  }

  @override
  String get uiRecurringFoundTitle => '可能是固定收支';

  @override
  String get uiTransferAdminTitle => '管理服務備份';

  @override
  String get uiTransferViewerTitle => '你在這本帳本只能查看，所以不能匯入';

  @override
  String get uiTransferViewerHint => '仍然可以匯出。要匯入資料，請帳本的擁有者把你改成可以編輯。';

  @override
  String get uiTransferImportTitle => '把試算表或別的 App 的資料放進來';

  @override
  String get uiTransferImportHint => '選好檔案後會先給你看會新增幾筆，按下「匯入」以前都不會改到帳。';

  @override
  String get uiTransferImportChoose => '選擇 CSV 檔案';

  @override
  String get uiTransferImportChange => '換一個';

  @override
  String get uiTransferImportAnother => '再匯入一個檔案';

  @override
  String get uiTransferImportFileHint =>
      '逗號、分號、Tab 分隔和 Big5 都認得。一次最多 10 MB、20,000 筆。';

  @override
  String uiTransferImportRows(Object count) {
    return '$count 筆資料';
  }

  @override
  String get uiTransferImportEmpty => '這個檔案沒有可以匯入的資料。第一列要是欄位名稱，第二列開始才是內容。';

  @override
  String get uiTransferImportUnreadable => '這個檔案讀不到。確認檔案還在原本的位置，再選一次。';

  @override
  String get uiTransferImportColumnsTitle => '檔案可以有哪些欄位';

  @override
  String get uiTransferImportMust => '（必填）';

  @override
  String get uiTransferImportColumnsHint =>
      '從這裡匯出的檔案可以直接匯入。欄位名稱不一樣也沒關係，選好檔案後可以自己對應。';

  @override
  String get uiTransferImportKind => '檔案裡是什麼資料';

  @override
  String get uiTransferImportKindHint => '依欄位名稱猜的，不對就改。';

  @override
  String uiTransferImportGo(Object count) {
    return '匯入 $count 筆';
  }

  @override
  String get uiTransferImportGoAnyway => '仍然匯入';

  @override
  String get uiTransferImportGoPlain => '匯入';

  @override
  String uiTransferImportInto(Object ledger) {
    return '會存進「$ledger」。帳上已經有的會略過，不會改到原本的內容。';
  }

  @override
  String uiTransferImportIntoShared(Object ledger) {
    return '會存進共用帳本「$ledger」，其他成員也看得到。帳上已經有的會略過。';
  }

  @override
  String get uiTransferImportUnsure =>
      '沒收到完整的回應，不確定有沒有寫入，伺服器可能還在處理。過幾分鐘再匯入同一個檔案，帳上已經有的會自動略過。';

  @override
  String uiTransferImportOpenQuote(Object row) {
    return '第 $row 列有引號沒有關起來，從那裡開始分不清楚哪裡是下一筆，所以還沒有匯入任何資料。用試算表打開檔案，重新另存成 CSV 再選一次。';
  }

  @override
  String get uiTransferMapTitle => '欄位對應';

  @override
  String uiTransferMapCount(Object count) {
    return '對應了 $count 欄';
  }

  @override
  String get uiTransferMapHint => '每一格是這裡的欄位，選檔案裡的哪一欄要放進來。';

  @override
  String uiTransferMapExample(Object text) {
    return '例如：$text';
  }

  @override
  String get uiTransferMapPick => '選擇一欄';

  @override
  String get uiTransferMapNone => '不使用';

  @override
  String get uiTransferMapAllExpense => '每一筆都是支出';

  @override
  String get uiTransferMapAllIncome => '每一筆都是收入';

  @override
  String uiTransferMapMissing(Object names) {
    return '檔案裡找不到$names，在「欄位對應」選一欄才能匯入。';
  }

  @override
  String get uiTransferMapRenamed => '檔案裡有同名的欄位，後面的加上了編號';

  @override
  String uiTransferMapRenamedAs(Object name, Object text) {
    return '「$name」，例如：$text';
  }

  @override
  String get uiTransferPreviewCounting => '正在和帳上的比對…';

  @override
  String uiTransferPreviewTitle(Object count) {
    return '會新增 $count 筆';
  }

  @override
  String get uiTransferPreviewNothing => '沒有新的可以匯入';

  @override
  String uiTransferPreviewSkipped(Object count) {
    return '大約略過 $count 筆，帳上已經有一樣的。';
  }

  @override
  String get uiTransferPreviewUnknown => '帳上已經有的會在匯入時略過，結果會寫幾筆。';

  @override
  String uiTransferPreviewAccounts(Object count, Object names) {
    return '會自動建立 $count 個帳戶：$names';
  }

  @override
  String uiTransferPreviewCategories(Object count, Object names) {
    return '會自動建立 $count 個分類：$names';
  }

  @override
  String uiTransferPreviewAndMore(Object count) {
    return ' 等 $count 個';
  }

  @override
  String uiTransferPreviewProblems(Object count) {
    return '$count 筆有問題，不會匯入';
  }

  @override
  String uiTransferPreviewRow(Object row, Object reason) {
    return '第 $row 列：$reason';
  }

  @override
  String uiTransferPreviewMoreRows(Object count) {
    return '還有 $count 筆';
  }

  @override
  String get uiTransferPreviewProblemsHint =>
      '可以先回去改檔案，也可以先匯入其他的。匯入後能下載沒成功的那幾列。';

  @override
  String get uiTransferPreviewSample => '前幾筆長這樣';

  @override
  String uiTransferPreviewShort(Object count, Object rows) {
    return '$count 列的格子比標題少，少的當成空白：第 $rows 列';
  }

  @override
  String uiTransferPreviewUnused(Object names) {
    return '沒有用到、不會匯入的欄位：$names';
  }

  @override
  String get uiTransferProblemDate => '日期看不懂，要像 2026/12/24';

  @override
  String get uiTransferProblemAmount => '金額看不懂，要是大於 0 的數字';

  @override
  String get uiTransferProblemType => '類型看不懂，要是收入、支出、轉出或轉入（股票是買進或賣出）';

  @override
  String get uiTransferProblemName => '名稱是空的';

  @override
  String get uiTransferProblemSymbol => '沒有股票代號';

  @override
  String get uiTransferProblemNumber => '數字不對，或彼此不一致';

  @override
  String get uiTransferProblemDay => '結帳日要是 1 到 31';

  @override
  String get uiTransferProblemParent => '找不到上層分類';

  @override
  String get uiTransferProblemEmpty => '現金股利和股票股利都是空的';

  @override
  String get uiTransferProblemExtra => '格子比標題多，可能是內容裡的逗號沒有加引號';

  @override
  String get uiTransferProgressLabel => '匯入進度';

  @override
  String uiTransferProgressCount(Object count, Object total) {
    return '正在匯入 $count／$total 筆';
  }

  @override
  String uiTransferProgressPlain(Object total) {
    return '正在匯入 $total 筆…';
  }

  @override
  String get uiTransferProgressElsewhere => '上一個匯入還在進行';

  @override
  String get uiTransferProgressElsewhereHint => '做完以後才能匯入下一個檔案。';

  @override
  String get uiTransferProgressPhaseParsing => '正在讀檔案';

  @override
  String get uiTransferProgressPhaseValidating => '正在檢查每一筆';

  @override
  String get uiTransferProgressPhaseAuto_create => '正在建立帳戶和分類';

  @override
  String get uiTransferProgressPhaseWriting => '正在存進帳本';

  @override
  String get uiTransferProgressPhasePairing => '正在配對轉帳';

  @override
  String get uiTransferProgressPhaseFinalizing => '快好了';

  @override
  String get uiTransferProgressPhaseMatching => '正在比對發票';

  @override
  String uiTransferResultDownload(Object count) {
    return '下載沒成功的 $count 列';
  }

  @override
  String get uiTransferResultDownloadHint => '最後多一欄寫原因。改好後可以直接匯入這個檔案。';

  @override
  String get uiTransferResultReasonColumn => '錯誤原因';

  @override
  String get uiTransferResultFailedName => '沒成功的';

  @override
  String get uiTransferResultSeeTransactions => '去看交易';

  @override
  String get uiTransferResultSeeAccounts => '去看帳戶';

  @override
  String get uiTransferResultSeeCategories => '去看分類';

  @override
  String get uiTransferResultSeeStocks => '去看持股';

  @override
  String get uiTransferResultSeeDividends => '去看股利';

  @override
  String get uiTransferExportTitle => '拿去試算表看';

  @override
  String get uiTransferExportHint =>
      '匯出目前這本帳本的資料，用 Excel、Numbers 或 Google 試算表打開。';

  @override
  String get uiTransferExportReal =>
      '匯出的檔案一律是真正的金額。畫面上隱藏金額時，檔案裡也不會隱藏，分享以前請先看一下。';

  @override
  String get uiTransferExportHiddenNow => '你現在隱藏了金額，但匯出的檔案仍然是真正的金額。分享以前請先看一下。';

  @override
  String get uiTransferExportEverything => '從第一筆到現在';

  @override
  String get uiTransferExportInRange => '只有上面選的期間';

  @override
  String get uiTransferExportNoRange => '全部，不受期間影響';

  @override
  String get uiTransferExportBackwards => '結束日要在起始日之後。';

  @override
  String uiTransferExportActionOf(Object action, Object name) {
    return '$action：$name';
  }

  @override
  String uiTransferExportFailed(Object name) {
    return '「$name」沒有匯出。確認網路後再試一次。';
  }

  @override
  String get uiTransferBundleTitle => '備份我的資料';

  @override
  String get uiTransferBundleHint => '下載一份個人帳本資料和收據照片，或用備份檔補回資料。';

  @override
  String get uiTransferBundleInside =>
      '裡面有交易、帳戶、分類、標籤、發票、預算、固定收支、匯率、股票，以及收據照片。';

  @override
  String get uiTransferBundleOutside => '這份備份不包含存錢目標、貸款、對帳紀錄、報表排程或共用帳本。';

  @override
  String get uiTransferBundleMerge => '補回時只加進缺少的，不會刪除或覆蓋你現在的資料。';

  @override
  String get uiTransferBundleDownload => '下載我的資料';

  @override
  String get uiTransferBundleRestore => '從檔案補回';

  @override
  String get uiTransferBundleDownloaded => '下載好了。檔案沒有加密，請收在安全的地方。';

  @override
  String get uiTransferBundleDownloadFailed => '沒有下載成功。確認網路後再試一次。';

  @override
  String get uiTransferBundlePacking => '正在打包，照片多的話要幾分鐘。先留在這一頁。';

  @override
  String get uiTransferBundleUnsure =>
      '沒收到完整的回應，不確定有沒有補完。過幾分鐘再用同一個檔案補一次，已經有的會自動略過。';

  @override
  String uiTransferBundleNoPhotos(Object count) {
    return '有 $count 張照片暫時讀不到，沒有放進備份檔。請稍後再下載一次。';
  }

  @override
  String get uiTransferBundleOversize => '備份檔超過 200 MB，無法用它補回資料。';

  @override
  String get uiTransferBundleAsk => '用這個檔案補回資料？';

  @override
  String uiTransferBundleAskHint(Object name) {
    return '「$name」裡有、而你現在沒有的資料會加進個人帳本。現有的不會刪除或覆蓋，但加進來以後不能一次全部拿掉。';
  }

  @override
  String get uiTransferBundleAskYes => '補回資料';

  @override
  String uiAppTransferLedgerSwitched(Object ledger) {
    return '帳本換成「$ledger」了，剛才選的檔案沒有匯入。要匯入到這一本，請再選一次。';
  }

  @override
  String uiAppTransferToLedger(Object ledger) {
    return '匯入到「$ledger」';
  }

  @override
  String get uiAppTransferLeave => '可以離開這一頁，伺服器會繼續做完。之後回到這裡就看得到結果。';

  @override
  String get uiAppTransferNotSent => '連不上伺服器，還沒有送出，什麼都沒有改。連上網路後再按一次就好。';

  @override
  String get uiAppTransferChecking => '沒收到回應，正在向伺服器查這次到底有沒有做完。先不要再送一次。';

  @override
  String get uiAppTransferCheckAgain => '再查一次';

  @override
  String get uiAppTransferNotReceived => '伺服器沒有收到這次匯入，帳本沒有改到。再按一次匯入就好。';

  @override
  String get uiAppTransferFromLog => '回應沒有收完整，這是伺服器記下的筆數。';

  @override
  String get uiAppTransferFromLogErrors =>
      '想看是哪幾列、為什麼，再匯入同一個檔案就會列出來，帳上已經有的會自動略過。';

  @override
  String get uiAppTransferReading => '正在讀檔案…';

  @override
  String get uiAppTransferSaved => '存好了。';

  @override
  String get uiAppTransferNotCsv => '這不是 CSV 檔案。Excel 的檔案請先另存成 CSV，再選一次。';

  @override
  String get uiAppTransferBundleNotZip => '這不是資料包。請選從「下載我的資料」存下來的 .zip 檔案。';

  @override
  String uiAppTransferExported(Object name) {
    return '匯出了「$name」，檔案在你剛才選的位置。';
  }

  @override
  String get uiAppTransferNoLimit => '不限';

  @override
  String uiAppTransferClearDay(Object name) {
    return '清除$name';
  }

  @override
  String uiAppTransferOnlyLedger(Object ledger) {
    return '這裡匯出的是「$ledger」。';
  }

  @override
  String get uiAppTransferLedgerBundle => '整本帳本的資料和照片';

  @override
  String get uiAppTransferLedgerBundleHint =>
      '把這本帳本的資料和照片裝成一個檔案。檔案沒有加密，請收在安全的地方。';

  @override
  String get uiAppTransferLedgerBundleGet => '下載整本帳本';

  @override
  String get uiAppTransferLedgerBundleNot => '沒有存錢目標、貸款、對帳紀錄和報表排程。';

  @override
  String get uiAppTransferBundleRestoring =>
      '正在補回，照片多的話最久 30 分鐘。檔案傳完以前不要離開 App，否則會中斷。';

  @override
  String uiAppTransferBundleSent(Object done, Object total) {
    return '已經傳了 $done／$total MB';
  }

  @override
  String get uiAppTransferBundleArrived => '檔案傳好了，伺服器正在補回。';

  @override
  String uiAppTransferBundleGot(Object done) {
    return '已經下載 $done MB';
  }

  @override
  String get uiTransferBundleCut => '檔案還沒傳完就斷線了，沒有補回任何資料。請連上較穩定的網路再試一次。';

  @override
  String get uiTransferBundleTooLarge => '檔案超過上傳限制。補回資料的檔案上限為 200 MB。';

  @override
  String get uiAppTransferBundleNotDone => '這次沒有補完。再用同一個檔案補一次，已經有的會自動略過。';

  @override
  String uiAppTransferBundleFromLog(Object imported, Object skipped) {
    return '補好了：新增 $imported 筆，略過 $skipped 筆已經有的。';
  }

  @override
  String uiTransferBundlePhotos(Object count) {
    return '有 $count 張照片沒有補回。再用同一個檔案補一次；還是一樣的話，是檔案裡沒有這些照片。';
  }

  @override
  String get uiTransferDatabaseTitle => '備份整個網站';

  @override
  String get uiTransferDatabaseHint => '包含所有使用者、所有帳本。只有超級管理員可以操作。';

  @override
  String get uiTransferDatabaseDownloadTitle => '下載一份備份';

  @override
  String get uiTransferDatabaseDownloadHint => '檔案用你設的密語加密，忘記密語就打不開。';

  @override
  String get uiTransferDatabaseRestoreTitle => '用備份還原';

  @override
  String get uiTransferDatabaseRestoreHint =>
      '會用備份蓋掉現在的全部資料。可以用 .apb 或舊版的 .sql。';

  @override
  String get uiTransferDatabaseChoose => '選擇備份檔案';

  @override
  String get uiTransferDatabaseDownloaded => '備份下載好了。把檔案和密語分開保管。';

  @override
  String get uiTransferDatabaseDownloadOffline => '網路中斷，沒有下載成功。連上網路後再試一次。';

  @override
  String get uiTransferPassphraseDownload => '下載整個網站的備份';

  @override
  String get uiTransferPassphraseCloud => '上傳備份到 MEGA S4';

  @override
  String get uiTransferPassphraseHint => '先設一組密語來加密備份。以後還原要用同一組，忘記就打不開。';

  @override
  String get uiTransferPassphraseRule => '至少 16 個字。和備份檔分開保管。';

  @override
  String get uiTransferPassphraseDownloadGo => '下載備份';

  @override
  String get uiTransferPassphraseCloudGo => '上傳備份';

  @override
  String get uiTransferPassphraseDownloadWorking => '正在準備備份，資料多的話要幾分鐘。先留在這一頁。';

  @override
  String get uiTransferPassphraseCloudWorking => '正在上傳，資料多的話要幾分鐘。先留在這一頁。';

  @override
  String get uiTransferRestoreWord => '還原';

  @override
  String get uiTransferRestoreTitle => '用備份蓋掉整個網站？';

  @override
  String get uiTransferRestoreImpact =>
      '所有使用者現在的帳、帳戶、設定都會換成備份當時的內容。備份之後新增或修改的都會不見。';

  @override
  String get uiTransferRestoreFile => '要用的備份：';

  @override
  String get uiTransferRestoreCopy => '開始以前，伺服器會先用下面的密語把現在的資料另存一份副本。';

  @override
  String get uiTransferRestoreOthers => '還原期間所有人都不能使用，最久 30 分鐘。';

  @override
  String get uiTransferRestoreAfter => '完成後要重新登入。中途失敗時，伺服器會自動換回現在的資料。';

  @override
  String get uiTransferRestoreBackupFirst => '先下載現在的備份';

  @override
  String get uiTransferRestoreOldPassphrase => '當時備份用的那一組密語。';

  @override
  String uiTransferRestoreType(Object word) {
    return '輸入「$word」才能繼續';
  }

  @override
  String get uiTransferRestoreGo => '還原整個網站';

  @override
  String get uiTransferRestoreIdentity => '正在確認是你本人…';

  @override
  String get uiTransferRestoreDone => '還原好了，請重新登入';

  @override
  String get uiTransferRestoreDoneHint => '網站現在是備份當時的內容。';

  @override
  String get uiTransferRestoreFailed => '沒有還原成功';

  @override
  String get uiTransferMegaHint => '把加密的整站備份放到雲端，主機壞掉時還找得回來。';

  @override
  String get uiTransferMegaUnset => '還沒設定';

  @override
  String uiTransferMegaMissing(Object count) {
    return '還少 $count 項設定，補齊以後才能上傳。';
  }

  @override
  String get uiTransferMegaUpload => '上傳一份備份';

  @override
  String get uiTransferMegaReadOnly => '只有超級管理員可以上傳或更改設定。';

  @override
  String get uiTransferMegaKeepKey => '留空就沿用原本的。';

  @override
  String get uiTransferMegaSaved => '存好設定，馬上生效。';

  @override
  String get uiTransferMegaUnsure =>
      '沒收到回應，不確定有沒有上傳完成。到 MEGA S4 看有沒有剛剛這個時間的檔案；沒有的話再上傳一次，多一份也不影響舊的。';

  @override
  String get uiTransferMegaSaveUnknown =>
      '沒收到回應，不確定有沒有存好，現在也讀不到設定。連上網路後重新整理，看上面的設定和你填的一不一樣。';

  @override
  String get uiTransferResticHint => '伺服器自動定期備份整個網站，不必有人在旁邊。';

  @override
  String get uiTransferResticNever => '還沒備份過';

  @override
  String get uiTransferResticRunning => '正在備份，可以離開這一頁，伺服器會繼續做完。';

  @override
  String get uiTransferResticQueued => '已經排進去，輪到就會開始。可以離開這一頁。';

  @override
  String get uiTransferResticNotReady => '主機還沒有準備好備份的位置和密語，要先由管理主機的人設定。';

  @override
  String get uiTransferResticMinimumHint => '超過天數的會刪除，但至少留這麼多份。';

  @override
  String get uiTransferResticLoadFailed => '讀不到備份狀態，每十秒會自動再試。';

  @override
  String get uiTransferResticStale => '更新不到最新狀態，下面是上次讀到的。每十秒會自動再試。';

  @override
  String get uiTransferResticSaveUnsure =>
      '沒收到回應，不確定有沒有存好。連上網路後重新整理，看看條件是不是你填的。';

  @override
  String get uiTransferResticNotSaved => '伺服器現在還是原本的條件，可能沒有存好。再存一次。';

  @override
  String get uiTransferResticStartUnsure =>
      '沒收到回應，不確定有沒有排進去。上面的狀態會自動更新，沒有變成「等待執行」或「備份中」再按一次。';

  @override
  String get uiAppBackupDone => '還原好了';

  @override
  String get uiAppBackupUploading => '正在上傳備份。傳完以前不要關掉 App，否則會取消。';

  @override
  String get uiAppBackupHandling => '備份傳完了，伺服器正在還原，最久 30 分鐘。';

  @override
  String get uiAppBackupStay => '送出以後讓 App 開著，不要切到別的 App，也不要關掉螢幕。';

  @override
  String uiAppBackupGot(Object size) {
    return '已經收到 $size。';
  }

  @override
  String uiAppBackupSent(Object sent, Object total) {
    return '已經傳了 $sent，共 $total。';
  }

  @override
  String get uiAppBackupNotKept => '你沒有選存放的位置，備份沒有留下來。要留一份就再下載一次。';

  @override
  String get uiAppBackupNotABackup =>
      '收到的不是備份檔，所以沒有存下來。可能是公共 Wi-Fi 要先登入，連好以後再試一次。';

  @override
  String get uiAppBackupNotSent => '連不上伺服器，還沒有開始。連上網路後再試一次。';

  @override
  String get uiAppBackupSending => '還原還在進行，先不要再還原一次。';

  @override
  String get uiAppBackupChecking => '沒收到伺服器的回應，不確定有沒有還原完成。正在向伺服器查結果，先不要再還原一次。';

  @override
  String get uiAppBackupPaused => '伺服器現在暫停使用，可能還在還原。先不要再還原一次，有結果會寫在這裡。';

  @override
  String get uiAppBackupUnreachable => '現在連不上伺服器，查不到有沒有還原完成。先不要再還原一次，連上後會自動再查。';

  @override
  String get uiAppBackupCheckNow => '現在查';

  @override
  String get uiAppBackupNoTrace =>
      '伺服器沒有這次還原的紀錄，現在也沒有在還原，可能沒有開始。先看看資料是不是備份當時的內容，再決定要不要重來。';

  @override
  String get uiAppBackupUndone => '中途失敗，已經換回還原前的資料。';

  @override
  String get uiAppBackupStuck => '中途失敗，也無法自動換回來。請管理主機的人用還原前的加密副本復原。';

  @override
  String get uiTransferRestoreIncomplete =>
      '備份沒有傳完，所以沒有還原，資料沒有改變。連上比較穩的網路再試一次。一直這樣的話，可能是網站限制了上傳的大小，請問管理主機的人。';

  @override
  String get uiAppBackupWrongPhrase => '密語不對或檔案不完整，所以沒有還原，資料沒有改變。';

  @override
  String get uiAppBackupRefused => '伺服器沒有接受這次還原，資料沒有改變。';

  @override
  String get uiAppBackupSignedOut => '登入失效了，可能是網站已經還原完成。重新登入後再打開備份的畫面看結果。';

  @override
  String get uiAppBackupEditRestic => '改備份條件';

  @override
  String get uiAppBackupWrongDays => '填 1 到 3,650 的整數。';

  @override
  String get uiAppBackupWrongLeast => '填 8 到 10,000 的整數。';

  @override
  String uiAppBackupMegaUnsure(Object now) {
    return '沒收到回應，不確定有沒有存好。伺服器現在的設定是：$now。和你填的不同就再存一次。金鑰不會顯示，改過金鑰的話請再存一次。';
  }

  @override
  String get featuresDataTransferExportStartDate => '匯出起始日';

  @override
  String get featuresDataTransferExportEndDate => '匯出結束日';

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
  String featuresDataTransferMessagesImportComplete(Object name) {
    return '$name 匯入完成';
  }

  @override
  String get featuresDataTransferMessagesImportNotWritten =>
      '匯入沒有完成，資料都沒有寫入。請稍後再試一次。';

  @override
  String get featuresDataTransferMessagesImportTooLarge =>
      '檔案太大，資料都沒有寫入。一次最多 10 MB、20,000 筆，請拆成幾個檔案再匯入。';

  @override
  String get featuresDataTransferMessagesRestoreDone => '還原完成';

  @override
  String get featuresDataTransferMessagesDbExportFailed => '資料庫備份失敗';

  @override
  String get featuresDataTransferMessagesDbRestoreFailed => '資料庫還原失敗';

  @override
  String featuresDataTransferMessagesUploadedTo(Object bucket, Object key) {
    return '已上傳至 $bucket/$key';
  }

  @override
  String get featuresDataTransferMessagesMegaBackupFailed => 'MEGA S4 備份失敗';

  @override
  String get featuresDataTransferMessagesSaveFailed => '設定儲存失敗';

  @override
  String get featuresDataTransferResticTitle => 'Restic 定期備份';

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
  String get featuresDataTransferResticErrorsInvalid_backup_recipient =>
      '備份公鑰無效，密鑰無法上鎖，所以這次沒有備份。請檢查 ASSETPILOT_BACKUP_RECIPIENT。';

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
  String get featuresDataTransferDatabaseDownload => '下載加密備份';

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
  String get featuresDataTransferDatabaseLegacyPassphraseHelp =>
      '請設定一組新密語，保護還原前建立的回復副本。';

  @override
  String get featuresDataTransferDatabaseInvalidBackup =>
      '請選擇完整且支援的 AssetPilot .apb 或 .sql 備份檔。';

  @override
  String get featuresDataTransferDatabaseUploadTooLarge =>
      '備份大小超過上限。SQL 上限為 200 MiB，部署的上傳限制可能更低。';

  @override
  String featuresDataTransferDatabaseSnapshotLocation(Object path) {
    return '還原前的加密副本位於 $path。';
  }

  @override
  String get featuresDataTransferMegaTitle => 'MEGA S4 雲端備份';

  @override
  String get featuresDataTransferMegaState => '狀態：';

  @override
  String get featuresDataTransferMegaConfigured => '已設定';

  @override
  String get featuresDataTransferMegaNotConfigured => '尚未完整設定';

  @override
  String get featuresDataTransferMegaBucket => 'Bucket：';

  @override
  String get featuresDataTransferMegaConfigure => '設定';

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
  String get featuresAccountsCardDisabled => '信用卡已停用';

  @override
  String get featuresAccountsRepaymentTitle => '信用卡還款';

  @override
  String get featuresAccountsRepaymentPaymentAccount => '付款帳戶';

  @override
  String get featuresAccountsMessagesCurrencyInvalid => '幣別格式錯誤（需為 3 碼英文字母）';

  @override
  String get uiAppAccTitle => '帳戶';

  @override
  String get uiAppAccReadOnly => '唯讀';

  @override
  String get uiAppAccPickOne => '選一個帳戶，這裡會顯示明細';

  @override
  String get uiAppAccTotal => '總資產';

  @override
  String get uiAppAccInvest => '投資';

  @override
  String get uiAppAccDebt => '負債';

  @override
  String get uiAppAccSetRate => '設定匯率';

  @override
  String get uiAppAccGroupCash => '現金與銀行';

  @override
  String get uiAppAccGroupCard => '信用卡';

  @override
  String get uiAppAccGroupSecurities => '證券';

  @override
  String get uiAppAccGroupOther => '其他';

  @override
  String get uiAppAccGroupDisabled => '已停用的信用卡';

  @override
  String get uiAppAccOwed => '目前欠款';

  @override
  String get uiAppAccPrepaid => '多繳';

  @override
  String get uiAppAccNoDebt => '沒有欠款';

  @override
  String get uiAppAccBalance => '餘額';

  @override
  String get uiAppAccInTwd => '約當台幣';

  @override
  String get uiAppAccNoRate => '沒有匯率';

  @override
  String uiAppAccNoRateLong(Object currency) {
    return '還沒有 $currency 的匯率，所以這個帳戶沒有算進總資產。';
  }

  @override
  String uiAppAccCloseToday(Object date) {
    return '今天 $date 結帳';
  }

  @override
  String uiAppAccCloseIn(Object date, Object days) {
    return '$date 結帳，還有 $days 天';
  }

  @override
  String uiAppAccCycleSpent(Object amount) {
    return '這一期刷了 $amount';
  }

  @override
  String get uiAppAccNoClosing => '沒有設定結帳日';

  @override
  String get uiAppAccExcluded => '不計入總資產';

  @override
  String get uiAppAccIncluded => '計入總資產';

  @override
  String get uiAppAccRates => '匯率';

  @override
  String get uiAppAccRatesHint => '外幣換成台幣用的';

  @override
  String get uiAppAccEmpty => '先加第一個帳戶';

  @override
  String get uiAppAccEmptyHint => '錢包、銀行、信用卡都可以。加好就能看到總共有多少。';

  @override
  String get uiAppAccEmptyViewer => '這本帳本還沒有帳戶';

  @override
  String get uiAppAccNoTotal => '總資產暫時讀不到';

  @override
  String uiAppAccStale(Object reason, Object time) {
    return '$reason先顯示 $time 的資料。';
  }

  @override
  String get uiAppAccOffline => '沒有網路，你的資料都還在。';

  @override
  String get uiAppAccServerDown => '伺服器暫時沒有回應，你的資料都還在。';

  @override
  String get uiAppAccForbidden => '你沒有權限看這本帳。';

  @override
  String get uiAppAccYear => '近一年餘額';

  @override
  String get uiAppAccYearDebt => '近一年欠款';

  @override
  String get uiAppAccRecent => '最近交易';

  @override
  String get uiAppAccSeeAll => '看全部';

  @override
  String get uiAppAccNoTx => '這個帳戶還沒有交易';

  @override
  String get uiAppAccCycles => '每期帳單';

  @override
  String get uiAppAccCycleNow => '這一期';

  @override
  String uiAppAccPaid(Object amount) {
    return '已還 $amount';
  }

  @override
  String uiAppAccCyclesMore(Object count) {
    return '看全部 $count 期';
  }

  @override
  String get uiAppAccCyclesLess => '只看最近幾期';

  @override
  String get uiAppAccCyclesHelp => '結帳後下一期內還的錢，算回那一期帳單。';

  @override
  String get uiAppAccCyclesEmpty => '還沒有帳單';

  @override
  String get uiAppAccSetClosing => '設定結帳日';

  @override
  String get uiAppAccSetClosingHint => '設定結帳日之後，這裡會寫哪天結帳、這一期刷了多少，也看得到每期帳單。';

  @override
  String get uiAppAccCardsHere => '從這裡扣款的信用卡';

  @override
  String get uiAppAccRepay => '記錄還款';

  @override
  String get uiAppAccEdit => '編輯帳戶';

  @override
  String get uiAppAccGone => '這個帳戶已經不在這本帳裡了';

  @override
  String get uiAppAccAdd => '新增帳戶';

  @override
  String get uiAppAccEditTitle => '編輯帳戶';

  @override
  String get uiAppAccName => '帳戶名稱';

  @override
  String get uiAppAccNameHint => '例如 薪轉戶';

  @override
  String get uiAppAccType => '類型';

  @override
  String get uiAppAccCurrency => '幣別';

  @override
  String get uiAppAccCurrencyLocked => '已經有交易，不能換幣別';

  @override
  String get uiAppAccOpening => '期初餘額';

  @override
  String get uiAppAccOpeningHint => '開始記帳那天，帳戶裡有多少錢。';

  @override
  String get uiAppAccOpeningDebt => '期初欠款';

  @override
  String get uiAppAccOpeningDebtHint => '開始記帳那天欠多少。已經繳清就留空，多繳的寫負數。';

  @override
  String get uiAppAccInclude => '計入總資產';

  @override
  String get uiAppAccIncludeHint => '代管的錢或公款可以關掉';

  @override
  String get uiAppAccActive => '使用中';

  @override
  String get uiAppAccActiveHint => '停用後不能記新的消費，舊的紀錄都還在';

  @override
  String get uiAppAccInUse => '使用中';

  @override
  String get uiAppAccStopped => '停用中';

  @override
  String get uiAppAccPayFrom => '扣款帳戶';

  @override
  String get uiAppAccPayFromHint => '卡費從哪個銀行帳戶扣，記錄還款時會用到';

  @override
  String get uiAppAccPayFromNone => '沒有設定';

  @override
  String get uiAppAccClosingDay => '結帳日';

  @override
  String uiAppAccClosingDayN(Object day) {
    return '每月 $day 號';
  }

  @override
  String get uiAppAccClosingDayExample => '例如 5';

  @override
  String get uiAppAccClosingDayHint => '每月幾號，1 到 31。那個月沒有這一天時算月底';

  @override
  String get uiAppAccFeeRate => '海外手續費';

  @override
  String get uiAppAccFeeRateExample => '例如 1.5';

  @override
  String get uiAppAccFeeRateHint => '刷外幣時加收的百分比';

  @override
  String get uiAppAccNeedName => '請寫帳戶名稱';

  @override
  String get uiAppAccBadOpening => '請寫數字';

  @override
  String get uiAppAccBadOpeningWhole => '只能寫整數';

  @override
  String get uiAppAccBadOpeningCents => '最多到小數第二位';

  @override
  String get uiAppAccBadClosing => '請寫 1 到 31 的數字';

  @override
  String get uiAppAccBadFee => '請寫 0 到 100 的數字';

  @override
  String get uiAppAccSaved => '帳戶存好了';

  @override
  String get uiAppAccChanged => '改好了';

  @override
  String get uiAppAccNotSaved => '沒有存到，可以再試一次。';

  @override
  String get uiAppAccUnsure => '沒有收到回應，不確定有沒有存到。';

  @override
  String get uiAppAccCheck => '確認有沒有存到';

  @override
  String get uiAppAccChangedElsewhere => '這個帳戶剛才在別的地方改過，先看現在的內容再改一次。';

  @override
  String get uiAppAccConflictTitle => '這個帳戶剛才被改過';

  @override
  String get uiAppAccConflictHint => '先看現在的內容，再決定要留哪一個。';

  @override
  String get uiAppAccLeave => '改的內容還沒存，要離開嗎？';

  @override
  String get uiAppAccLeaveUnsure => '還不確定有沒有存到，要離開嗎？';

  @override
  String get uiAppAccLeaveYes => '離開';

  @override
  String get uiAppAccLeaveNo => '留在這裡';

  @override
  String uiAppAccInUseTitle(Object name) {
    return '「$name」不能刪除';
  }

  @override
  String uiAppAccInUseCard(Object count) {
    return '還有 $count 筆交易用到這張卡。不再使用時，可以把它停用。';
  }

  @override
  String uiAppAccInUseOther(Object count) {
    return '還有 $count 筆交易用到這個帳戶。要先把那些交易刪掉或改到別的帳戶。';
  }

  @override
  String get uiAppAccSeeTx => '看交易';

  @override
  String uiAppAccDeleteAsk(Object name) {
    return '刪除「$name」？';
  }

  @override
  String uiAppAccDeleteBalance(Object amount) {
    return '餘額 $amount，沒有交易用到它。';
  }

  @override
  String uiAppAccDeleteCards(Object names) {
    return '$names 會變成沒有設定扣款帳戶。';
  }

  @override
  String get uiAppAccDeleteNote => '刪除後不能復原。';

  @override
  String uiAppAccDeleted(Object name) {
    return '已刪除「$name」';
  }

  @override
  String get uiAppAccCurTWD => '台幣 TWD';

  @override
  String get uiAppAccCurUSD => '美元 USD';

  @override
  String get uiAppAccCurJPY => '日圓 JPY';

  @override
  String get uiAppAccCurEUR => '歐元 EUR';

  @override
  String get uiAppAccCurCNY => '人民幣 CNY';

  @override
  String get uiAppAccCurHKD => '港幣 HKD';

  @override
  String get uiAppAccCurGBP => '英鎊 GBP';

  @override
  String get uiAppAccCurAUD => '澳幣 AUD';

  @override
  String get uiAppAccThisTime => '這次還';

  @override
  String uiAppAccThisTimeIn(Object currency) {
    return '這次還（$currency，整數）';
  }

  @override
  String uiAppAccTooSmall(Object amount) {
    return '至少要 $amount，每張卡才分得到';
  }

  @override
  String get uiAppAccPayFromHere => '從這裡扣';

  @override
  String get uiAppAccPayFromAsk => '從哪個帳戶扣';

  @override
  String get uiAppAccPayerNow => '現在有';

  @override
  String get uiAppAccPayerLeft => '扣完剩';

  @override
  String get uiAppAccPayerShort => '餘額不夠';

  @override
  String uiAppAccToday(Object date) {
    return '今天 $date';
  }

  @override
  String get uiAppAccRepayDate => '還款日期';

  @override
  String get uiAppAccOnlyRecord => '這裡只記帳，不會真的付款';

  @override
  String uiAppAccSplitNote(Object bank) {
    return '都從$bank扣款，依欠款比例分配';
  }

  @override
  String get uiAppAccWillOwe => '還完還欠';

  @override
  String get uiAppAccWillPrepay => '還完多繳';

  @override
  String get uiAppAccWillClear => '還清了';

  @override
  String uiAppAccPays(Object amount) {
    return '還 $amount';
  }

  @override
  String uiAppAccPaysBoth(Object amount, Object from) {
    return '還 $amount，扣 $from';
  }

  @override
  String get uiAppAccLinkThis => '設定扣款帳戶';

  @override
  String get uiAppAccAllPaid => '目前沒有要還的卡';

  @override
  String get uiAppAccAllPaidHint => '有欠款的信用卡才會出現在這裡。';

  @override
  String get uiAppAccRepayUnsure => '沒有收到回應，不確定有沒有記到。先確認，才不會記成兩筆。';

  @override
  String get uiAppAccRepayCheck => '確認有沒有記到';

  @override
  String get uiAppAccRepayNotSaved => '沒有記到，金額還留著，可以再試一次。';

  @override
  String get uiAppAccRepayDone => '還款記好了';

  @override
  String uiAppAccRepayDoneFrom(Object date, Object name) {
    return '$date 從「$name」扣';
  }

  @override
  String get uiAppAccDone => '完成';

  @override
  String get uiAppAccRatesIntro => '1 塊外幣換多少台幣。總資產和「約當台幣」都用這裡的數字。';

  @override
  String get uiAppAccRatesEmpty => '還沒有外幣匯率';

  @override
  String get uiAppAccRateAdd => '新增匯率';

  @override
  String uiAppAccRateOne(Object currency) {
    return '1 $currency 等於多少台幣';
  }

  @override
  String get uiAppAccForeign => '外幣';

  @override
  String get uiAppAccRateCodeHint => '三個英文字母，例如 USD';

  @override
  String get uiAppAccRateBadCode => '請寫三個英文字母，例如 USD';

  @override
  String get uiAppAccRateTaken => '這個幣別已經有了';

  @override
  String get uiAppAccRateTwd => '台幣固定是 1，不用設定';

  @override
  String get uiAppAccRateBad => '請寫大於 0 的數字，例如 31.5';

  @override
  String uiAppAccRateSaved(Object currency) {
    return '$currency 匯率存好了';
  }

  @override
  String uiAppAccRateDeleteAsk(Object currency) {
    return '刪除 $currency 匯率？';
  }

  @override
  String get uiAppAccRateDeleteUsed => '這個幣別的帳戶會改用內建的匯率換算；沒有內建匯率的，就不算進總資產。';

  @override
  String get uiAppAccRateDeleteNote => '之後要用再新增就好。';

  @override
  String uiAppAccRateDeleted(Object currency) {
    return '已刪除 $currency 匯率';
  }

  @override
  String get uiAppAccRatesAuto => '自動更新';

  @override
  String get uiAppAccRatesSync => '現在更新';

  @override
  String get uiAppAccRatesSynced => '匯率更新好了';

  @override
  String uiAppAccSynced(Object time) {
    return '更新於 $time';
  }

  @override
  String get uiAppAccNeverSynced => '還沒有自動更新過';

  @override
  String get uiAppAccRateBuiltIn => '用內建的匯率';

  @override
  String get uiAppAccWhich => '還哪一張';

  @override
  String uiAppAccTogether(Object count) {
    return '$count 張一起還';
  }

  @override
  String get uiAppAccOtherCard => '換一張';

  @override
  String uiAppAccPayerHas(Object amount) {
    return '餘額 $amount';
  }

  @override
  String uiAppAccPayBill(Object amount) {
    return '上一期還差 $amount';
  }

  @override
  String uiAppAccThisTimeCur(Object currency) {
    return '這次還（$currency）';
  }

  @override
  String get uiAppAccRepaySave => '存好還款';

  @override
  String get uiAppAccRepayNote => '信用卡還款';

  @override
  String get uiAppAccDebtChanged => '欠款剛才變了，所以先沒有存。請看一下新的數字，再按一次。';

  @override
  String get uiAppAccDebtCleared => '這張卡剛才已經還清了，所以沒有再存一筆。';

  @override
  String uiAppAccExtraAsk(Object amount) {
    return '會多繳 $amount，確定嗎？';
  }

  @override
  String get uiAppAccExtraNote => '超過目前欠款。多的會留在卡片裡，抵之後的消費。';

  @override
  String get uiAppAccNoPayer => '找不到可以還這張卡的帳戶';

  @override
  String uiAppAccNoPayerLink(Object currency) {
    return '設定這張卡從哪個銀行帳戶扣款，或新增 $currency 帳戶。';
  }

  @override
  String uiAppAccNoPayerAdd(Object currency) {
    return '還款要從帳戶扣。請先新增 $currency 帳戶或銀行帳戶。';
  }

  @override
  String get uiAppAccOwedTotal => '共欠';

  @override
  String get uiAppAccSubtotal => '小計';

  @override
  String uiAppAccTrendMore(Object amount) {
    return '比上個月底多 $amount';
  }

  @override
  String uiAppAccTrendLess(Object amount) {
    return '比上個月底少 $amount';
  }

  @override
  String uiAppAccTrendMoreDebt(Object amount) {
    return '比上個月底多欠 $amount';
  }

  @override
  String uiAppAccTrendLessDebt(Object amount) {
    return '比上個月底少欠 $amount';
  }

  @override
  String get uiAppAccTrendSame => '和上個月底一樣';

  @override
  String get uiAppAccInvestHint => '股票市值';

  @override
  String get uiAppAccDebtHint => '信用卡欠款';

  @override
  String uiAppAccInside(Object list) {
    return '含$list';
  }

  @override
  String uiAppAccInSecurities(Object amount) {
    return '證券帳戶 $amount';
  }

  @override
  String uiAppAccInOther(Object amount) {
    return '其他帳戶 $amount';
  }

  @override
  String uiAppAccInPrepaid(Object amount) {
    return '信用卡多繳 $amount';
  }

  @override
  String uiAppAccExcludedNames(Object names) {
    return '不計入總資產：$names';
  }

  @override
  String uiAppAccExcludedMany(Object names, Object count) {
    return '不計入總資產：$names 等 $count 個';
  }

  @override
  String get uiAppAccNoRateShort => '沒有匯率，沒算進去';

  @override
  String uiAppAccRateIs(Object currency, Object rate) {
    return '（1 $currency = $rate）';
  }

  @override
  String get uiAppAccClosingUnset => '設定結帳日，就能看這一期刷了多少';

  @override
  String uiAppAccCloseInShort(Object days) {
    return '結帳日，還有 $days 天';
  }

  @override
  String get uiAppAccCloseTodayShort => '結帳日，就是今天';

  @override
  String get uiAppAccSpent => '這一期刷了';

  @override
  String get uiAppAccLastBill => '上一期帳單';

  @override
  String get uiAppAccNoDue => '依你的記帳計算。繳款截止日和最低應繳請看銀行帳單。';

  @override
  String get uiAppAccNotYet => '還沒結帳';

  @override
  String uiAppAccCount(Object count) {
    return '$count 個';
  }

  @override
  String get uiAppAccRepayShort => '還款';

  @override
  String get uiAppAccTrendEmpty => '這一年都是 0，還沒有走勢';

  @override
  String get uiAppAccTrendShort => '下個月就能看到走勢';

  @override
  String get uiAppAccSettings => '帳戶資料';

  @override
  String get uiAppAccReconcile => '對帳';

  @override
  String get uiAppAccReconcileHint => '用銀行明細核對，找出漏記的';

  @override
  String get uiAppAccReconcileViewer => '看這個帳戶的對帳結果';

  @override
  String get uiAppAccDelete => '刪除帳戶';

  @override
  String get uiAppAccDisable => '停用卡片';

  @override
  String get uiAppAccEnable => '啟用卡片';

  @override
  String uiAppAccDisabled(Object name) {
    return '已停用「$name」，記帳時不會再出現';
  }

  @override
  String uiAppAccEnabled(Object name) {
    return '已啟用「$name」';
  }

  @override
  String uiAccountsSortLabel(Object name) {
    return '排序：$name';
  }

  @override
  String get uiAccountsSortTitle => '每一組怎麼排';

  @override
  String get uiAccountsSortManual => '自己排';

  @override
  String get uiAccountsSortAdded => '依種類';

  @override
  String get uiAccountsSortBalance => '餘額多到少';

  @override
  String get uiAccountsSortName => '名稱';

  @override
  String get uiAccountsSortArrange => '調整順序';

  @override
  String get uiAccountsSortDevice => '同一組裡可以上下移動。順序存在這台裝置。';

  @override
  String uiAccountsSortTop(Object name) {
    return '把「$name」移到最上面';
  }

  @override
  String uiAccountsSortUp(Object name) {
    return '把「$name」往上移';
  }

  @override
  String uiAccountsSortDown(Object name) {
    return '把「$name」往下移';
  }

  @override
  String uiAccountsRepayAll(Object amount) {
    return '全部 $amount';
  }

  @override
  String get uiAccountsRatesAutoHint => '打開帳戶頁時，超過半小時就更新一次。自己填的也會換成最新的。';

  @override
  String get featuresTransactionsAllAccounts => '所有帳戶';

  @override
  String get featuresTransactionsAllCategories => '所有分類';

  @override
  String get featuresTransactionsTransfer => '轉帳';

  @override
  String featuresTransactionsBatchLimit(Object count) {
    return '每批最多 $count 筆。可先處理這一批，或取消勾選後重選。';
  }

  @override
  String get featuresTransactionsFxFee => '國外刷卡手續費';

  @override
  String get featuresTransactionsAiCreated => 'AI 建立';

  @override
  String get featuresTransactionsNoteAiModified => '備註經 AI 修改';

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
  String get featuresTransactionsRestoreNoteTitle => '還原備註';

  @override
  String get featuresTransactionsRestoreNoteConfirmMessage =>
      '還原後備註將復原為 AI 修改前的內容，且無法復原。確定要還原嗎？';

  @override
  String get featuresTransactionsRestoreNoteCurrentLabel => '目前備註';

  @override
  String get featuresTransactionsRestoreNotePreviewLabel => '還原後備註';

  @override
  String featuresTransactionsPhotoCount(Object count) {
    return '照片 $count';
  }

  @override
  String featuresTransactionsFxRateLabel(Object currency) {
    return '匯率（1 $currency = ? TWD）';
  }

  @override
  String get featuresTransactionsFxRatePlaceholder => '留空則使用系統匯率';

  @override
  String get featuresTransactionsPhotos => '照片';

  @override
  String get featuresTransactionsTakePhoto => '拍照';

  @override
  String get featuresTransactionsRemove => '移除';

  @override
  String get featuresTransactionsMessagesPhotoUploadFailed => '照片上傳失敗';

  @override
  String get featuresTransactionsTypeLabelsIncome => '收入';

  @override
  String get featuresTransactionsTypeLabelsExpense => '支出';

  @override
  String get uiAppTxTitle => '交易';

  @override
  String get uiAppTxDetail => '交易明細';

  @override
  String get uiAppTxReadOnly => '唯讀';

  @override
  String get uiAppTxSearch => '搜尋';

  @override
  String get uiAppTxSearchClose => '關閉搜尋';

  @override
  String get uiAppTxSearchHint => '店名、分類、帳戶或金額';

  @override
  String get uiAppTxDrafts => '草稿';

  @override
  String uiAppTxDraftsN(Object count) {
    return '草稿，$count 筆';
  }

  @override
  String uiAppTxMonth(Object month) {
    return '$month 月';
  }

  @override
  String uiAppTxYearMonth(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String uiAppTxYear(Object year) {
    return '$year 年';
  }

  @override
  String uiAppTxSince(Object date) {
    return '$date 起';
  }

  @override
  String uiAppTxUntil(Object date) {
    return '到 $date';
  }

  @override
  String get uiAppTxAllTime => '全部期間';

  @override
  String get uiAppTxLast3Months => '近 3 個月';

  @override
  String get uiAppTxThisYear => '今年';

  @override
  String get uiAppTxPickMonth => '選擇月份';

  @override
  String get uiAppTxPreviousYear => '前一年';

  @override
  String get uiAppTxNextYear => '後一年';

  @override
  String get uiAppTxCustomDateHint => '要指定起訖日期，請到「更多」';

  @override
  String get uiAppTxCustomDate => '自訂日期';

  @override
  String get uiAppTxDateOrder => '結束日期要在開始日期之後';

  @override
  String get uiAppTxInactiveAccount => '已停用';

  @override
  String get uiAppTxUnknownAccount => '找不到這個帳戶';

  @override
  String get uiAppTxTags => '標籤';

  @override
  String get uiAppTxNoTags => '還沒有標籤';

  @override
  String get uiAppTxNoTagsHint => '到標籤頁新增，回來就能在這裡選。';

  @override
  String get uiAppTxTagsOff => '標籤都停用了';

  @override
  String get uiAppTxTagsOffHint => '到標籤頁打開或新增，回來就能在這裡選。';

  @override
  String get uiAppTxTagsFailed => '標籤沒有讀到，再試一次';

  @override
  String uiAppTxTagPartly(Object name) {
    return '$name（部分）';
  }

  @override
  String get uiAppTxTagsChanged => '標籤已更新';

  @override
  String get uiAppTxStats => '統計';

  @override
  String get uiAppTxCounted => '計入統計';

  @override
  String get uiAppTxStatsOnly => '只看計入統計的';

  @override
  String get uiAppTxStatsOnlyHint => '不含轉帳和你設為不計入的交易';

  @override
  String get uiAppTxClearFilters => '清除條件';

  @override
  String get uiAppTxNet => '結餘';

  @override
  String uiAppTxCount(Object count) {
    return '共 $count 筆';
  }

  @override
  String get uiAppTxLoadingMore => '讀取更多…';

  @override
  String get uiAppTxMoreFailed => '後面的交易沒有讀到';

  @override
  String get uiAppTxRefreshFailed => '更新失敗，先顯示剛才的資料';

  @override
  String get uiAppTxEmpty => '還沒有交易';

  @override
  String uiAppTxEmptyMonth(Object month) {
    return '$month還沒有交易';
  }

  @override
  String get uiAppTxNoMatch => '找不到符合的交易';

  @override
  String get uiAppTxNoMatchHint => '換個條件，或清除條件看全部。';

  @override
  String uiAppTxNoMatchKeyword(Object keyword) {
    return '沒有和「$keyword」符合的店名、分類、帳戶、標籤或金額。';
  }

  @override
  String uiAppTxNoMatchIn(Object date, Object keyword) {
    return '$date沒有和「$keyword」符合的交易。';
  }

  @override
  String get uiAppTxSearchAll => '找全部期間';

  @override
  String uiAppTxMoreN(Object count) {
    return '更多（$count）';
  }

  @override
  String get uiAppTxExporting => '正在匯出';

  @override
  String uiAppTxExportRead(Object done, Object total) {
    return '已讀取 $done 筆，共 $total 筆';
  }

  @override
  String get uiAppTxExportMoved => '條件或帳本換了，這次沒有匯出';

  @override
  String get uiAppTxAiMade => '建立了這筆';

  @override
  String get uiAppTxAiNote => '改過備註';

  @override
  String get uiAppTxPickOne => '選一筆交易，明細會顯示在這裡';

  @override
  String get uiAppTxAbout => '約';

  @override
  String get uiAppTxCategoryShare => '本分類計入';

  @override
  String get uiAppTxExcludedShort => '不計入';

  @override
  String get uiAppTxChangeCategory => '改分類';

  @override
  String get uiAppTxChangeDate => '改日期';

  @override
  String get uiAppTxPickCategory => '選擇分類';

  @override
  String uiAppTxWholeGroup(Object name) {
    return '全部$name';
  }

  @override
  String get uiAppTxNoCategories => '還沒有可以選的分類';

  @override
  String uiAppTxSelected(Object count) {
    return '已選 $count 筆';
  }

  @override
  String get uiAppTxTotal => '合計';

  @override
  String get uiAppTxSelectEnd => '結束多選';

  @override
  String uiAppTxWillChange(Object count) {
    return '會改 $count 筆。';
  }

  @override
  String uiAppTxSkipIncome(Object count) {
    return '略過 $count 筆收入，分類不同，要分開改。';
  }

  @override
  String uiAppTxSkipExpense(Object count) {
    return '略過 $count 筆支出，分類不同，要分開改。';
  }

  @override
  String uiAppTxSkipLinked(Object count) {
    return '略過 $count 筆轉帳或手續費，它們不能改這一項。';
  }

  @override
  String uiAppTxSkipFee(Object count) {
    return '略過 $count 筆手續費，它的日期跟著原本那筆。';
  }

  @override
  String get uiAppTxNoCategoryHere => '轉帳和手續費沒有分類可以改';

  @override
  String get uiAppTxNoDateHere => '手續費的日期跟著原本那筆，請改原本那筆';

  @override
  String get uiAppTxNoTagsHere => '轉帳和手續費不能加標籤';

  @override
  String uiAppTxCategoryChanged(Object name) {
    return '分類改成「$name」了';
  }

  @override
  String uiAppTxCategoryChangedMany(Object count, Object name) {
    return '$count 筆的分類改成「$name」了';
  }

  @override
  String uiAppTxDateChanged(Object date) {
    return '日期改成 $date 了';
  }

  @override
  String uiAppTxMoveTitle(Object count, Object date) {
    return '把 $count 筆改到 $date？';
  }

  @override
  String get uiAppTxMoveTransfer => '轉帳的兩邊會一起改。';

  @override
  String get uiAppTxOutdated => '這筆剛在別的地方改過，這次沒有存。已經換成最新的內容，請再改一次。';

  @override
  String get uiAppTxOffline => '連不上伺服器，這次沒有存。確認網路後再試一次。';

  @override
  String uiAppTxDeleteOne(Object name) {
    return '刪除「$name」？';
  }

  @override
  String uiAppTxDeleteMany(Object count) {
    return '刪除 $count 筆交易？';
  }

  @override
  String uiAppTxDeletedMany(Object count) {
    return '已刪除 $count 筆';
  }

  @override
  String get uiAppTxDeleteTransfer => '轉出和轉入兩邊會一起刪除，兩個帳戶的餘額都會變回來。';

  @override
  String uiAppTxDeleteTogether(Object items) {
    return '會一起刪除：$items。';
  }

  @override
  String get uiAppTxDeleteInvoice => '綁定的發票會留著，變回還沒綁定。';

  @override
  String uiAppTxDeleteFee(Object name, Object amount) {
    return '這是「$name」的手續費，原本那筆 $amount 也會一起刪除。';
  }

  @override
  String get uiAppTxDeleteFeeUnknown => '這是手續費，原本那筆消費也會一起刪除。';

  @override
  String get uiAppTxDeleteFinal => '刪除後無法復原。';

  @override
  String uiAppTxFees(Object count) {
    return '$count 筆手續費';
  }

  @override
  String uiAppTxOriginals(Object count) {
    return '$count 筆手續費原本的消費';
  }

  @override
  String uiAppTxPhotos(Object count) {
    return '$count 張照片';
  }

  @override
  String uiAppTxCountExpense(Object count, Object amount) {
    return '支出 $count 筆 $amount';
  }

  @override
  String uiAppTxCountIncome(Object count, Object amount) {
    return '收入 $count 筆 $amount';
  }

  @override
  String uiAppTxCountTransfer(Object count) {
    return '轉帳 $count 筆';
  }

  @override
  String get uiAppTxGone => '這筆已經不在帳上，可能剛被刪除。';

  @override
  String get uiAppTxStale => '沒有讀到最新的內容，先顯示清單上的資料。';

  @override
  String get uiAppTxFrom => '轉出';

  @override
  String get uiAppTxTo => '轉入';

  @override
  String get uiAppTxOriginal => '原本那筆';

  @override
  String get uiAppTxSeeOriginal => '看原本那筆';

  @override
  String get uiAppTxAddTag => '加標籤';

  @override
  String get uiAppTxAddNote => '加一句備註';

  @override
  String get uiAppTxEmptyNote => '（沒有備註）';

  @override
  String get uiAppTxTransferHint => '轉帳的金額和帳戶不能直接改。要改的話，請刪除後再記一筆。';

  @override
  String get uiAppTxRate => '匯率';

  @override
  String get uiAppTxInTwd => '約當台幣';

  @override
  String get uiAppTxFee => '手續費';

  @override
  String get uiAppTxWithFee => '含手續費';

  @override
  String uiAppTxItemCount(Object count) {
    return '$count 項';
  }

  @override
  String get uiAppTxOriginalPrice => '原價';

  @override
  String get uiAppTxAddPhoto => '加照片';

  @override
  String uiAppTxPhotoN(Object n) {
    return '第 $n 張照片';
  }

  @override
  String get uiAppTxPhotoAdded => '照片已上傳';

  @override
  String get uiAppTxPhotoFailed => '照片沒有傳上去，交易不受影響。確認網路後再試一次。';

  @override
  String get uiAppTxPhotoAccess => '打不開相機或相簿，請到手機設定允許 AssetPilot 使用。';

  @override
  String get uiAppTxPhotoDelete => '刪除這張照片';

  @override
  String get uiAppTxPhotoDeleteHint => '只會刪除照片，交易不受影響。刪除後無法復原。';

  @override
  String get uiAppTxSource => '來源';

  @override
  String uiAppTxScheduled(Object date) {
    return '應付日 $date';
  }

  @override
  String get uiAppTxAi => 'AI';

  @override
  String get uiAppTxDeleteThis => '刪除這筆';

  @override
  String uiAppTxAiDeleteTitle(Object name) {
    return '刪除 AI 記的「$name」？';
  }

  @override
  String get uiAppTxAiDeleteHint => '這筆是 AI 工具記的。';

  @override
  String get uiAppTxAlreadyGone => '這筆已經在別的地方刪掉了';

  @override
  String get uiAppTxSomeGone => '有交易剛在別的地方刪掉了，這次沒有存。已經換成最新的內容。';

  @override
  String get uiAppTxNotDeleted => '連線中斷，這筆沒有刪掉。請再試一次。';

  @override
  String get uiAppTxUnsure => '沒有收到回應，不確定有沒有存好。連上網路後會換成帳上的內容。';

  @override
  String get uiAppTxFeeUnread => '手續費還沒有讀到，先不能編輯。確認網路後再試一次。';

  @override
  String get uiAppTxNoteRestored => '備註已還原';

  @override
  String get uiAppTxRepayment => '信用卡還款';

  @override
  String get uiAppTxCreatedAt => '記下的時間';

  @override
  String get uiAppTxEdit => '編輯這筆';

  @override
  String get uiAppTxAgain => '再記一筆';

  @override
  String uiAppTxDraftWaiting(Object count) {
    return '$count 筆還沒入帳';
  }

  @override
  String get uiAppTxDraftWaitingHint => '確認後才會計入帳目';

  @override
  String uiAppTxDraftAlsoPhotos(Object count) {
    return '另有 $count 筆已入帳，只差照片';
  }

  @override
  String uiAppTxDraftPhotos(Object count) {
    return '$count 筆只差照片';
  }

  @override
  String get uiAppTxDraftPhotosHint => '交易已經在帳上，不受影響';

  @override
  String get uiAppTxDraftOfflineHint => '沒有網路時記下的';

  @override
  String get uiAppTxDraftNoticeHint => '從手機通知帶進來的';

  @override
  String get uiAppTxDraftOnline => '已連線，可以送出';

  @override
  String get uiAppTxDraftOffline => '目前沒有網路。草稿存在這支手機，連線後再送出。';

  @override
  String get uiAppTxDraftEmptyHint => '沒有網路時記的帳，會先放在這裡。';

  @override
  String uiAppTxDraftNotPosted(Object count) {
    return '等你送出（$count）';
  }

  @override
  String get uiAppTxDraftNotPostedHint => '還沒記到帳本。不會自己送出，要你按送出才會記。';

  @override
  String uiAppDraftRefused(Object count) {
    return '沒有送成功（$count）';
  }

  @override
  String get uiAppDraftRefusedHint => '沒有記到帳本。改好再送，或再試一次。';

  @override
  String get uiAppDraftFix => '改好再送';

  @override
  String get uiAppDraftChange => '修改';

  @override
  String uiAppDraftLast(Object reason) {
    return '上次沒送到：$reason';
  }

  @override
  String get uiAppDraftNoServer => '連不上伺服器，不確定有沒有送到。再送一次不會變成兩筆。';

  @override
  String get uiAppDraftBusy => '伺服器暫時沒有回應，過一會兒再試一次。';

  @override
  String get uiAppDraftPhotosFailed => '照片沒有傳上去。';

  @override
  String uiAppDraftPhotos(Object count) {
    return '$count 張照片';
  }

  @override
  String uiAppDraftPhotosToo(Object count) {
    return '附的 $count 張照片也會一起刪掉。';
  }

  @override
  String get uiAppDraftSavedAt => '記下的時間';

  @override
  String uiAppDraftSendNote(Object count) {
    return '將送出 $count 筆，送出後才會記到帳本。';
  }

  @override
  String uiAppDraftSendSkip(Object count) {
    return '沒有送成功的 $count 筆不會一起送。';
  }

  @override
  String uiAppDraftLeft(Object count) {
    return '還有 $count 筆沒有送出';
  }

  @override
  String get uiAppDraftViewer => '你在這本帳本只能看，所以這些帳送不出去。要送出，請管理帳本的人改成可以編輯。';

  @override
  String get uiAppDraftNeedsChoice => '從別本帳本改記過來的。選好帳戶與分類才能送出。';

  @override
  String get uiAppDraftHereNone => '這一本沒有還沒送出的草稿。';

  @override
  String uiAppDraftHere(Object name) {
    return '$name（目前使用）';
  }

  @override
  String uiAppDraftPlace(Object name, Object count) {
    return '$name（$count）';
  }

  @override
  String uiAppDraftPlaceCount(Object name, Object count) {
    return '$name $count 筆';
  }

  @override
  String uiAppDraftPlaceGone(Object name) {
    return '$name（已經不在）';
  }

  @override
  String get uiAppDraftSomeLedger => '別的共用帳本';

  @override
  String get uiAppDraftElsewhereHint => '要先切到這本帳本才能送出。';

  @override
  String get uiAppDraftElsewhereViewer => '你在這本帳本只能看，所以這些帳送不出去。';

  @override
  String get uiAppDraftGoneHint => '這本帳本已經刪除，或你不再是成員，所以這些帳送不出去。可以改記到個人帳本，或刪除。';

  @override
  String get uiAppDraftUnsureHint => '還不知道這本帳本在不在，連上網路就會更新。';

  @override
  String get uiAppDraftSwitch => '切到這本帳本';

  @override
  String get uiAppDraftMove => '改記到個人帳本';

  @override
  String get uiAppDraftMoveAll => '全部改記到個人帳本';

  @override
  String uiAppDraftMoveTitle(Object count) {
    return '把 $count 筆改記到個人帳本？';
  }

  @override
  String get uiAppDraftMoveBody => '金額、日期、備註和照片會留著。帳戶與分類是原本那本的，要重新選好才能送出。';

  @override
  String uiAppDraftMoved(Object count) {
    return '$count 筆已改到個人帳本，選好帳戶與分類就能送出';
  }

  @override
  String get uiAppDraftDeleteAll => '全部刪除';

  @override
  String uiAppDraftDeleteTitle(Object name, Object count) {
    return '刪除「$name」的 $count 筆草稿？';
  }

  @override
  String uiAppDraftDeletePosted(Object count) {
    return '其中 $count 筆已經記在那本帳本，只會捨棄還沒傳的照片。';
  }

  @override
  String uiAppDraftDeletedN(Object count) {
    return '已刪除 $count 筆，沒有記到帳本';
  }

  @override
  String get uiAppDraftEditTitle => '修改草稿';

  @override
  String uiAppDraftSendPhotosToo(Object count) {
    return '$count 張照片會一起送出';
  }

  @override
  String get uiAppDraftKeep => '先存著';

  @override
  String get uiAppDraftKept => '改好了，還沒記到帳本。連上網路後再按送出。';

  @override
  String get uiAppDraftUnsure => '這筆上次可能已經送到，要連上網路才能確認。修改還沒存，連線後再按一次送出，不會變成兩筆。';

  @override
  String get uiAppNoticeLoading => '正在確認辨識服務有沒有開放…';

  @override
  String get uiAppNoticeLoadFailed => '讀不到辨識服務的設定，現在不能開啟。已經開啟的還是可以關閉。';

  @override
  String get uiAppNoticeNetwork => '連不上伺服器，沒有開啟成功。檢查網路後再試一次。';

  @override
  String get uiAppNoticeShare => '會分享哪些內容';

  @override
  String get uiAppNoticeSources => '可以接收的 App';

  @override
  String get uiAppNoticeEmptyTitle => '沒有要確認的通知';

  @override
  String get uiAppNoticeIntro => '不會自己記到帳本。看過內容，按確認入帳才會記。';

  @override
  String get uiAppNoticeOpen => '看過再入帳';

  @override
  String get uiAppNoticeFill => '補上資料';

  @override
  String get uiAppNoticeQueuedHint => '辨識好以後，就能在這裡確認。往下拉可以再試一次。';

  @override
  String uiAppTxDraftPosted(Object count) {
    return '只差照片（$count）';
  }

  @override
  String get uiAppTxDraftPostedHint => '交易已經在帳上，不會重複記。這裡只是把照片補傳上去。';

  @override
  String get uiAppTxDraftSend => '送出';

  @override
  String get uiAppTxDraftSendPhotos => '補傳照片';

  @override
  String get uiAppTxDraftDiscard => '捨棄';

  @override
  String get uiAppTxDraftDropPhotos => '不補傳這些照片？';

  @override
  String get uiAppPlanNotSent => '沒有網路，還沒有送出。連上後再試一次';

  @override
  String get uiAppPlanUnsure => '沒有收到回應，還不確定有沒有存好。再按一次會先確認，不會存兩次';

  @override
  String get uiAppPlanOffline => '沒有網路';

  @override
  String get uiAppPlanOfflineBody => '連上網路後就看得到，你的資料都還在';

  @override
  String get uiAppPlanDenied => '沒有權限看這一頁';

  @override
  String get uiAppPlanDeniedBody => '請帳本的擁有者幫你開權限';

  @override
  String get uiAppPlanServer => '伺服器暫時沒有回應';

  @override
  String get uiAppPlanServerBody => '你的資料都還在，過一下再試一次';

  @override
  String get uiAppPlanLeave => '要離開嗎？';

  @override
  String get uiAppPlanLeaveBody => '剛才改的內容還沒有存';

  @override
  String get uiAppPlanLeaveDo => '不存，離開';

  @override
  String uiAppPlanMax(Object amount) {
    return '最多 $amount';
  }

  @override
  String uiAppPlanMonth(Object month) {
    return '$month 月';
  }

  @override
  String uiAppPlanMonthYear(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String uiAppPlanDay(Object month, Object day) {
    return '$month 月 $day 日';
  }

  @override
  String uiAppPlanDayYear(Object year, Object month, Object day) {
    return '$year 年 $month 月 $day 日';
  }

  @override
  String uiAppPlanDaysAgo(Object days) {
    return '$days 天前';
  }

  @override
  String get uiAppPlanGone => '這一筆已經在別的裝置刪掉了';

  @override
  String get uiAppPlanConflictForm => '別的裝置剛改過這一筆，選好要用哪一邊的再存';

  @override
  String get uiAppPlanConflictTitle => '兩邊的內容不一樣';

  @override
  String get uiAppPlanTheirs => '那邊剛存的';

  @override
  String get uiAppPlanMine => '這裡填的';

  @override
  String get uiAppPlanUseTheirs => '改用那邊的';

  @override
  String get uiAppPlanSaveMine => '用這裡填的存';

  @override
  String uiAppPlanAdded(Object name) {
    return '已新增「$name」';
  }

  @override
  String uiAppPlanUpdated(Object name) {
    return '已改好「$name」';
  }

  @override
  String uiAppPlanDeleted(Object name) {
    return '已刪除「$name」';
  }

  @override
  String get uiAppPlanMissing => '已經刪除';

  @override
  String get uiAppPlanName => '名稱';

  @override
  String get uiAppPlanNeedName => '先寫名稱';

  @override
  String get uiAppPlanSetTotal => '設定總預算';

  @override
  String get uiAppPlanOverHint => '看下面哪些分類超出，再決定要不要調整';

  @override
  String uiAppPlanSpent(Object amount) {
    return '已花 $amount';
  }

  @override
  String uiAppPlanKept(Object amount) {
    return '固定支出先留 $amount';
  }

  @override
  String uiAppPlanBudgetOf(Object amount) {
    return '預算 $amount';
  }

  @override
  String uiAppPlanTotalOf(Object amount) {
    return '總預算 $amount';
  }

  @override
  String get uiAppPlanSum => '各分類合計';

  @override
  String get uiAppPlanUnknownCategory => '已刪除的分類';

  @override
  String uiAppPlanOverBy(Object amount) {
    return '超出 $amount';
  }

  @override
  String uiAppPlanLeft(Object amount) {
    return '還剩 $amount';
  }

  @override
  String uiAppPlanLeftPast(Object amount) {
    return '剩下 $amount';
  }

  @override
  String uiAppPlanAhead(Object amount) {
    return '照這個速度會超出 $amount';
  }

  @override
  String uiAppPlanShort(Object amount) {
    return '扣完固定支出會超出 $amount';
  }

  @override
  String get uiAppPlanUsedUp => '剛好用完';

  @override
  String get uiAppPlanEnough => '照這個速度夠用';

  @override
  String uiAppPlanUsed(Object percent) {
    return '用了 $percent%';
  }

  @override
  String get uiAppPlanFixedGroup => '固定支出';

  @override
  String get uiAppPlanAddCategory => '新增分類預算';

  @override
  String get uiAppPlanPickCategory => '選一個分類';

  @override
  String uiAppPlanFixedDue(Object paid, Object due) {
    return '已付 $paid 筆，還有 $due 筆';
  }

  @override
  String uiAppPlanFixedNone(Object due) {
    return '還有 $due 筆沒扣';
  }

  @override
  String uiAppPlanFixedPaid(Object paid) {
    return '$paid 筆都付完了';
  }

  @override
  String uiAppPlanSpentOf(Object used, Object amount) {
    return '$used／$amount';
  }

  @override
  String uiAppPlanInside(Object name) {
    return '已算在$name裡';
  }

  @override
  String get uiAppPlanAdjust => '調整預算';

  @override
  String get uiAppPlanOthers => '沒有設預算的分類';

  @override
  String uiAppPlanOthersMore(Object count) {
    return '還有 $count 個分類';
  }

  @override
  String get uiAppPlanOthersPartial => '不含已設預算的子分類';

  @override
  String uiAppPlanSetFor(Object name) {
    return '設定$name的預算';
  }

  @override
  String get uiAppPlanCategories => '各分類的預算';

  @override
  String uiAppPlanAdjustAll(Object month) {
    return '重新設定 $month 月的預算';
  }

  @override
  String get uiAppPlanNoLines => '這個月只設了總預算';

  @override
  String get uiAppPlanOnlyTotal => '只設總預算就可以用。想知道錢花在哪裡，再分到各分類';

  @override
  String get uiAppPlanAddLines => '分到各分類';

  @override
  String get uiAppPlanAdjustTotal => '調整總預算';

  @override
  String uiAppPlanEmpty(Object month) {
    return '$month 月還沒有預算';
  }

  @override
  String get uiAppPlanEmptyBody => '照上個月花的帶入，再改幾個數字就好';

  @override
  String get uiAppPlanSetUp => '設定預算';

  @override
  String uiAppPlanCopy(Object month, Object count) {
    return '沿用 $month 月的預算（$count 個）';
  }

  @override
  String uiAppPlanCopyMissing(Object month, Object count) {
    return '補上 $month 月有、這裡還沒設的 $count 個';
  }

  @override
  String get uiAppPlanHintEnough => '剛好夠用';

  @override
  String get uiAppPlanHintUsual => '平常';

  @override
  String get uiAppPlanHintLast => '上個月花的';

  @override
  String get uiAppPlanHintLastBudget => '上個月的預算';

  @override
  String uiAppPlanBudgetTitle(Object month, Object name) {
    return '$month 月$name';
  }

  @override
  String uiAppPlanBudgetSaved(Object name, Object amount) {
    return '$name的預算存好了，$amount';
  }

  @override
  String uiAppPlanTotalSaved(Object amount) {
    return '總預算存好了，$amount';
  }

  @override
  String uiAppPlanPast(Object count, Object amounts) {
    return '近 $count 個月：$amounts';
  }

  @override
  String uiAppPlanDeleteBudget(Object month, Object name, Object amount) {
    return '刪除 $month 月$name的預算 $amount？';
  }

  @override
  String get uiAppPlanDeleteBudgetBody => '只刪掉預算，記過的支出都會留著';

  @override
  String uiAppPlanBudgetDeleted(Object name) {
    return '已刪除$name的預算';
  }

  @override
  String uiAppPlanCopied(Object count) {
    return '複製好了，$count 個';
  }

  @override
  String get uiAppPlanRestored => '已經復原';

  @override
  String get uiAppPlanChanged => '預算剛在別的裝置改過，看過最新的再試一次';

  @override
  String uiAppPlanPartial(Object done, Object left) {
    return '存好 $done 個，還有 $left 個沒存。';
  }

  @override
  String uiAppPlanAllSaved(Object month) {
    return '$month 月的預算存好了';
  }

  @override
  String get uiAppPlanFactBudget => '預算';

  @override
  String get uiAppPlanFactSpent => '已花';

  @override
  String get uiAppPlanFactPercent => '用了';

  @override
  String get uiAppPlanFactDue => '還沒付的固定支出';

  @override
  String uiAppPlanFactPerDay(Object days) {
    return '還有 $days 天，平均一天';
  }

  @override
  String uiAppPlanAbout(Object amount) {
    return '約 $amount';
  }

  @override
  String get uiAppPlanFactBefore => '上月同期';

  @override
  String get uiAppPlanFactPrevious => '前一個月';

  @override
  String get uiAppPlanSeeTransactions => '看這些支出';

  @override
  String get uiAppPlanDeleteThis => '刪除這個預算';

  @override
  String uiAppPlanSetUpTitle(Object month) {
    return '設定 $month 月預算';
  }

  @override
  String get uiAppPlanNext => '下一步';

  @override
  String get uiAppPlanStepAmounts => '調整金額';

  @override
  String get uiAppPlanStepTotal => '總預算多少';

  @override
  String get uiAppPlanStepCheck => '確認';

  @override
  String get uiAppPlanGoneShort => '已刪除';

  @override
  String get uiAppPlanScope => '要設哪些';

  @override
  String get uiAppPlanScopeTotal => '只設總預算';

  @override
  String get uiAppPlanScopeTotalHint => '一個數字，管整個月';

  @override
  String get uiAppPlanScopeAll => '再分到各分類';

  @override
  String get uiAppPlanScopeAllHint => '看得出錢花在哪裡';

  @override
  String get uiAppPlanBasis => '金額從哪裡來';

  @override
  String get uiAppPlanBasisNow => '從現在的預算改';

  @override
  String get uiAppPlanBasisNowHint => '只改幾個數字';

  @override
  String get uiAppPlanBasisUsual => '照平常花的';

  @override
  String get uiAppPlanBasisUsualHint => '近三個月排在中間的數字，一次大筆不會影響';

  @override
  String get uiAppPlanBasisLast => '照上個月花的';

  @override
  String get uiAppPlanBasisLastHint => '上個月實際花了多少';

  @override
  String get uiAppPlanBasisAverage => '照平均';

  @override
  String get uiAppPlanBasisAverageHint => '近三個月平均一個月花的';

  @override
  String get uiAppPlanBasisBlank => '自己填';

  @override
  String get uiAppPlanBasisBlankHint => '從空白開始';

  @override
  String get uiAppPlanNoHistory => '前三個月沒有支出紀錄，所以沒有可以參考的金額';

  @override
  String uiAppPlanShortHistory(Object count) {
    return '只有 $count 個月的紀錄，先用這些算';
  }

  @override
  String uiAppPlanSumIs(Object amount) {
    return '各分類合計 $amount';
  }

  @override
  String uiAppPlanSumUnder(Object amount) {
    return '總預算還有 $amount 沒分';
  }

  @override
  String uiAppPlanSumOver(Object amount) {
    return '比總預算多 $amount';
  }

  @override
  String get uiAppPlanSumSame => '剛好等於總預算';

  @override
  String get uiAppPlanNoSpend => '近三個月沒有花費';

  @override
  String get uiAppPlanNotSet => '不設';

  @override
  String get uiAppPlanIncome => '平均每月收入';

  @override
  String get uiAppPlanCanSave => '照這樣一個月可以存';

  @override
  String get uiAppPlanNoChange => '金額都沒有變，不用再存';

  @override
  String uiAppPlanChanges(Object count) {
    return '會改 $count 個';
  }

  @override
  String get uiAppPlanWillDelete => '會刪掉這個預算';

  @override
  String get uiAppPlanNew => '新設定';

  @override
  String uiAppPlanFrom(Object amount) {
    return '原本 $amount';
  }

  @override
  String uiAppPlanOnlyThisMonth(Object month) {
    return '只改 $month 月，其他月份不受影響';
  }

  @override
  String get uiAppPlanMonthlyFixed => '平均每月固定支出';

  @override
  String uiAppPlanMonthlyIncome(Object amount) {
    return '固定收入平均每月 $amount';
  }

  @override
  String uiAppPlanWeek(Object count, Object amount) {
    return '接下來 7 天 $count 筆，共 $amount';
  }

  @override
  String get uiAppPlanWeekNone => '接下來 7 天沒有要付的';

  @override
  String uiAppPlanItems(Object count) {
    return '$count 筆';
  }

  @override
  String get uiAppPlanCatchUpUnsure =>
      '沒收到回應，不確定有沒有補記好。看一下重新讀取後的清單，還沒記的可以再按一次，同一期不會記兩次。';

  @override
  String uiAppPlanCatchUpLeft(Object count) {
    return '有 $count 筆固定收支補不了，通常是金額或匯率不對。打開檢查，存好後再補記一次。';
  }

  @override
  String get uiAppPlanWithinWeek => '接下來 7 天';

  @override
  String get uiAppPlanLater => '之後';

  @override
  String get uiAppPlanPaused => '已暫停';

  @override
  String get uiAppPlanPausedNote => '已暫停・不會自動記帳';

  @override
  String get uiAppPlanPausedForm => '現在是暫停的，恢復以後才會照這些日期記';

  @override
  String get uiAppPlanPause => '暫停';

  @override
  String get uiAppPlanResume => '恢復';

  @override
  String uiAppPlanResumed(Object name) {
    return '已恢復「$name」，暫停期間的不會補記';
  }

  @override
  String uiAppPlanPausedDone(Object name) {
    return '已暫停「$name」，不會再自動記帳';
  }

  @override
  String get uiAppPlanFix => '去修正';

  @override
  String get uiAppPlanNoCategory => '原本的分類已經刪除，選一個新的才會繼續記。';

  @override
  String get uiAppPlanNoAccount => '原本的帳戶已經刪除，選一個新的才會繼續記。';

  @override
  String get uiAppPlanCardOff => '這張信用卡已經停用，換一個帳戶才會繼續記。';

  @override
  String get uiAppPlanCannotPost => '分類或帳戶不能用了，重新選過才會繼續記。';

  @override
  String uiAppPlanWillCatchUp(Object date) {
    return '修好後會從 $date那一筆開始補記。';
  }

  @override
  String get uiAppPlanEnterAmount => '輸入金額';

  @override
  String get uiAppPlanSuggested => '可能是固定收支';

  @override
  String get uiAppPlanSuggestionOld => '這則建議已經過期。再按一次，會存成你自己新增的固定收支';

  @override
  String uiAppPlanSeen(Object count) {
    return '出現過 $count 次';
  }

  @override
  String get uiAppPlanOnlyRecords => '這裡只管自動記帳。要停掉訂閱，還是要到原本的服務取消。';

  @override
  String get uiAppPlanRecurringEmpty => '還沒有固定收支';

  @override
  String get uiAppPlanRecurringEmptyBody => '房租、訂閱、薪水設一次，時間到就會自動記好';

  @override
  String uiAppPlanDeleteRecurring(
    Object name,
    Object frequency,
    Object amount,
  ) {
    return '刪除「$name」（$frequency $amount）？';
  }

  @override
  String get uiAppPlanDeleteRecurringBody => '之後不會再自動記帳，已經記好的交易都會留著';

  @override
  String get uiAppPlanUnnamed => '沒有名稱';

  @override
  String get uiAppPlanNameOptional => '名稱（選填）';

  @override
  String get uiAppPlanNameHint => '例如 Netflix、房租。沒寫會用分類的名稱';

  @override
  String uiAppPlanAboutTwd(Object amount) {
    return '約當台幣 $amount';
  }

  @override
  String get uiAppPlanInTwd => '約當台幣';

  @override
  String get uiAppPlanCardFee => '海外手續費';

  @override
  String uiAppPlanOtherCurrency(Object account, Object currency) {
    return '帳戶是 $account，這筆用 $currency 記';
  }

  @override
  String get uiAppPlanExcludeHint => '會記到帳上，但不算進支出、收入和預算';

  @override
  String get uiAppPlanStats => '統計';

  @override
  String get uiAppPlanLastPosted => '上次記帳';

  @override
  String get uiAppPlanNextThree => '接下來三次';

  @override
  String uiAppPlanMonthEnd(Object day) {
    return '沒有 $day 日的月份，會記在最後一天';
  }

  @override
  String uiAppPlanBackfill(Object date, Object count) {
    return '起始日期在過去，存好後會從 $date起補記 $count 筆';
  }

  @override
  String get uiAppPlanLoans => '貸款';

  @override
  String get uiAppPlanAddLoan => '新增貸款';

  @override
  String get uiAppPlanAddGoal => '新增目標';

  @override
  String get uiAppPlanEditLoan => '編輯貸款';

  @override
  String get uiAppPlanNoGoals => '還沒有目標。旅行、換車、緊急備用金都可以設';

  @override
  String get uiAppPlanNoLoans => '還沒有貸款。填好本金和利率，就看得到什麼時候還清';

  @override
  String get uiAppPlanGoalsEmpty => '還沒有目標或貸款';

  @override
  String get uiAppPlanGoalsEmptyBody => '設一個想存到的金額，這裡會算出每個月要存多少';

  @override
  String get uiAppPlanSaved => '已存';

  @override
  String get uiAppPlanGoalDone => '已經存到了';

  @override
  String get uiAppPlanGoalUnlinked => '還沒連結帳戶或分類，所以不知道存了多少';

  @override
  String uiAppPlanGoalMonthly(Object amount, Object date) {
    return '每月再存 $amount，$date就能達成';
  }

  @override
  String uiAppPlanGoalLastMonth(Object amount, Object date) {
    return '再存 $amount，$date就能達成';
  }

  @override
  String uiAppPlanGoalPast(Object date, Object amount) {
    return '$date到期了，還差 $amount';
  }

  @override
  String uiAppPlanGoalLate(Object months) {
    return '照現在的速度會晚 $months 個月';
  }

  @override
  String uiAppPlanPaceLine(Object what) {
    return '照現在的速度：$what';
  }

  @override
  String uiAppPlanGoalBehind(Object amount) {
    return '比平均進度少存 $amount';
  }

  @override
  String get uiAppPlanGoalLeft => '還差';

  @override
  String uiAppPlanGoalOf(Object saved, Object target, Object percent) {
    return '已存 $saved／$target（$percent%）';
  }

  @override
  String get uiAppPlanGoalName => '目標名稱';

  @override
  String get uiAppPlanGoalNameHint => '例如：日本旅行';

  @override
  String get uiAppPlanGoalAmount => '目標金額';

  @override
  String get uiAppPlanAlready => '這個帳戶現在的餘額已經夠了';

  @override
  String uiAppPlanNeedMonthly(Object left, Object amount) {
    return '還差 $left，每個月大約要存 $amount';
  }

  @override
  String get uiAppPlanLink => '存在哪裡';

  @override
  String get uiAppPlanLinkHow => '怎麼知道存了多少';

  @override
  String get uiAppPlanLinkAccount => '看帳戶餘額';

  @override
  String get uiAppPlanLinkCategory => '看分類支出';

  @override
  String get uiAppPlanLinkAccountHint => '帳戶現在的餘額就是已經存的';

  @override
  String get uiAppPlanLinkCategoryHint => '從設定目標那天起，記在這個分類的都算已經存的';

  @override
  String get uiAppPlanLinkNoneHint => '只看得到目標金額和日期，不會自己更新進度';

  @override
  String get uiAppPlanPace => '目前平均';

  @override
  String get uiAppPlanPaceSoon => '再過兩週才看得出來';

  @override
  String uiAppPlanPerMonth(Object amount) {
    return '每月 $amount';
  }

  @override
  String get uiAppPlanAtThisPace => '照現在的速度';

  @override
  String uiAppPlanReach(Object date) {
    return '$date達成';
  }

  @override
  String get uiAppPlanNever => '這樣還存不到';

  @override
  String uiAppPlanDeleteGoal(Object name, Object amount) {
    return '刪除目標「$name」（$amount）？';
  }

  @override
  String get uiAppPlanDeleteGoalBody => '只刪掉目標，帳戶和記過的交易都不會變';

  @override
  String get uiAppPlanTrialTitle => '試算：每個月存';

  @override
  String get uiAppPlanTrialNote => '只是試算，不會改變目標';

  @override
  String get uiAppPlanOnTime => '剛好趕上';

  @override
  String uiAppPlanEarlier(Object months) {
    return '比目標早 $months 個月';
  }

  @override
  String uiAppPlanLaterThan(Object months) {
    return '比目標晚 $months 個月';
  }

  @override
  String uiAppPlanLess(Object amount) {
    return '減少 $amount';
  }

  @override
  String uiAppPlanMore(Object amount) {
    return '增加 $amount';
  }

  @override
  String get uiAppPlanLoanName => '貸款名稱';

  @override
  String get uiAppPlanLoanNameHint => '例如：車貸';

  @override
  String get uiAppPlanLoanAmount => '借款金額';

  @override
  String get uiAppPlanLoanRate => '年利率';

  @override
  String get uiAppPlanLoanPeriods => '期數（月）';

  @override
  String get uiAppPlanLoanStart => '第一次繳款日';

  @override
  String get uiAppPlanLoanStartHint => '之後每個月同一天繳';

  @override
  String get uiAppPlanNeedRate => '填 0 到 100，沒有利息就填 0';

  @override
  String get uiAppPlanNeedPeriods => '填 1 到 600';

  @override
  String uiAppPlanYears(Object years) {
    return '$years 年';
  }

  @override
  String uiAppPlanYearsMonths(Object years, Object months) {
    return '$years 年 $months 個月';
  }

  @override
  String get uiAppPlanLoanImpossible => '這樣算不出每月金額，請確認金額、利率和期數';

  @override
  String get uiAppPlanLoanInvalid => '這樣算不出每月金額，要調整金額、利率或期數';

  @override
  String get uiAppPlanLoanEstimate => '試算，實際以銀行為準';

  @override
  String get uiAppPlanLoanInterest => '利息總共';

  @override
  String get uiAppPlanLoanInterestLeft => '還沒付的利息';

  @override
  String get uiAppPlanLoanNote => '照本金、利率和日期推算，沒有記錄實際的還款，以銀行為準';

  @override
  String uiAppPlanLoanEnds(Object date) {
    return '預計 $date還清';
  }

  @override
  String get uiAppPlanLoanDone => '最後一期的日期已經過了';

  @override
  String uiAppPlanLoanElapsed(Object elapsed, Object periods) {
    return '依時程應已還 $elapsed／$periods 期';
  }

  @override
  String uiAppPlanLoanLeft(Object amount) {
    return '剩餘本金 $amount';
  }

  @override
  String uiAppPlanLoanNext(Object date, Object away, Object amount) {
    return '下次 $date（$away）繳 $amount';
  }

  @override
  String uiAppPlanNextPayment(Object date, Object away) {
    return '下次繳款，$date（$away）';
  }

  @override
  String uiAppPlanDeleteLoan(Object name, Object amount) {
    return '刪除貸款「$name」（借款 $amount）？';
  }

  @override
  String get uiAppPlanDeleteLoanBody => '只刪掉這份試算，帳戶和記過的交易都不會變';

  @override
  String get uiAppPlanFaster => '試算：每個月多還';

  @override
  String uiAppPlanFasterResult(Object date, Object months, Object interest) {
    return '$date還清，早 $months 個月，少付 $interest 利息';
  }

  @override
  String uiAppPlanFasterNoInterest(Object date, Object months) {
    return '$date還清，早 $months 個月';
  }

  @override
  String get uiAppPlanFasterNone => '多還這些還不會提早一個月';

  @override
  String uiAppPlanShowPast(Object count) {
    return '看前面 $count 期';
  }

  @override
  String uiAppPlanHidePast(Object count) {
    return '收起前面 $count 期';
  }

  @override
  String uiAppPlanPeriod(Object period) {
    return '第 $period 期';
  }

  @override
  String get uiAppPlanPeriodNext => '下一次';

  @override
  String uiAppPlanPeriodParts(
    Object principal,
    Object interest,
    Object balance,
  ) {
    return '本金 $principal・利息 $interest・剩 $balance';
  }

  @override
  String get uiAppPlanDeleteChanged => '這一筆剛在別的裝置改過，還沒有刪除。看過現在的內容再刪一次';

  @override
  String get uiAppMoreCalendar => '行事曆';

  @override
  String get uiAppMoreReconcile => '對帳';

  @override
  String get uiAppMoreSettings => '帳號與偏好';

  @override
  String get uiAppMoreHideHint => '金額改成圓點，在外面看也放心';

  @override
  String uiAppMoreLedgerReadOnly(Object name) {
    return '$name，只能查看';
  }

  @override
  String get uiAppMoreLogoutTitle => '要登出嗎？';

  @override
  String get uiAppMoreLogoutHint => '記好的帳都存在伺服器上，下次登入就看得到。';

  @override
  String get uiAppNewsFresh => '新版本改了什麼';

  @override
  String get uiAppNewsHad => '你的版本已經有的';

  @override
  String get uiAppNewsUpdateSource =>
      '請回到原本安裝 AssetPilot 的地方查看更新。剛推出的版本可能還沒出現在那裡。';

  @override
  String get uiAppNewsCheckFailed => '現在查不到有沒有新版本，請確認網路後再試一次。';

  @override
  String get uiAppNewsServerOnly => '只更新伺服器和網頁';

  @override
  String get uiAppNewsSecurity => '安全性';

  @override
  String get uiAppNewsOther => '其他變更';

  @override
  String uiAppNewsShowAll(Object count) {
    return '看全部 $count 項';
  }

  @override
  String get uiAppNewsEarlier => '看更早的版本';

  @override
  String get featuresStocksCommonMarketTaiwan => '台股';

  @override
  String get featuresStocksCommonMarketUs => '美股';

  @override
  String get featuresStocksCommonStockTypeStock => '股票';

  @override
  String get featuresStocksCommonStockTypeEtf => 'ETF';

  @override
  String get featuresStocksCommonStockTypeWarrant => '權證';

  @override
  String get featuresStocksCommonStockName => '股票名稱';

  @override
  String get featuresStocksCommonSearching => '查詢中...';

  @override
  String get featuresStocksCommonBuy => '買進';

  @override
  String get featuresStocksCommonSell => '賣出';

  @override
  String get uiAppChartToday => '今天';

  @override
  String get uiAppChartLastMonth => '上月';

  @override
  String uiAppChartMonthName(Object month) {
    return '$month 月';
  }

  @override
  String uiAppChartMonthSameDay(Object month) {
    return '$month 月同日';
  }

  @override
  String uiAppChartDayOfMonth(Object day) {
    return '$day 日';
  }

  @override
  String uiAppChartBudget(Object amount) {
    return '預算 $amount';
  }

  @override
  String uiAppChartLessThanLast(Object amount) {
    return '比上月同期少花 $amount';
  }

  @override
  String uiAppChartMoreThanLast(Object amount) {
    return '比上月同期多花 $amount';
  }

  @override
  String get uiAppChartSameThanLast => '和上月同期一樣';

  @override
  String uiAppChartLessThanPrevious(Object amount) {
    return '比前一個月少花 $amount';
  }

  @override
  String uiAppChartMoreThanPrevious(Object amount) {
    return '比前一個月多花 $amount';
  }

  @override
  String get uiAppChartSameThanPrevious => '和前一個月一樣';

  @override
  String get uiAppChartSpent => '已花';

  @override
  String get uiAppChartKept => '固定支出先留';

  @override
  String get uiAppChartCanSpend => '還能花';

  @override
  String get uiAppChartRemaining => '剩下';

  @override
  String get uiAppChartWillExceed => '預計超出';

  @override
  String get uiAppChartExceeded => '超出預算';

  @override
  String get uiAppChartCumulative => '累計';

  @override
  String get uiAppChartThatDay => '當天';

  @override
  String get uiAppChartLastMonthSameDay => '上月同日';

  @override
  String uiAppChartRouteSummary(Object amount) {
    return '本月累計花了 $amount';
  }

  @override
  String uiAppChartRouteSummaryPast(Object month, Object amount) {
    return '$month 月累計花了 $amount';
  }

  @override
  String get uiAppChartHiddenNote => '金額已隱藏';

  @override
  String get uiAppChartShowTable => '看表格';

  @override
  String get uiAppChartShowChart => '看圖';

  @override
  String get uiAppChartUpdating => '更新中';

  @override
  String get uiAppChartStale => '更新失敗，先顯示上次的資料';

  @override
  String get uiAppChartLoading => '讀取中';

  @override
  String get uiAppChartNoData => '這段期間沒有資料';

  @override
  String get uiAppChartNoSpending => '這段期間沒有支出';

  @override
  String get uiAppChartSingleHint => '再多一筆紀錄，就能看走勢';

  @override
  String get uiAppChartFailed => '圖表沒有讀到資料，你的紀錄沒有受影響';

  @override
  String get uiAppChartRetry => '再試一次';

  @override
  String get uiAppChartDate => '日期';

  @override
  String get uiAppChartMonth => '月份';

  @override
  String get uiAppChartMissing => '沒有資料';

  @override
  String uiAppChartOthers(Object count) {
    return '其他 $count 類';
  }

  @override
  String uiAppChartAllOne(Object name) {
    return '全部都是$name';
  }

  @override
  String uiAppChartShare(Object percent) {
    return '占 $percent';
  }

  @override
  String get uiAppChartBuy => '買';

  @override
  String get uiAppChartSell => '賣';

  @override
  String get uiAppChartDividend => '除息';

  @override
  String get uiAppChartExpense => '支出';

  @override
  String get uiAppChartNoneThatDay => '沒有花錢';

  @override
  String get uiAppChartNotYet => '還沒到';

  @override
  String uiAppChartLineSummary(
    Object name,
    Object latest,
    Object high,
    Object low,
  ) {
    return '$name最新 $latest，最高是 $high，最低是 $low';
  }

  @override
  String uiAppChartBarSummary(Object name, Object high) {
    return '$name最高是 $high';
  }

  @override
  String uiAppChartHeatSummary(
    Object month,
    Object days,
    Object date,
    Object amount,
  ) {
    return '$month 月有 $days 天花錢，最多是 $date 日的 $amount';
  }

  @override
  String get featuresStocksSettingsStockStatusTitle => '股票狀態管理';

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
  String get featuresStocksSettingsFrequencyLabelsDaily => '每日';

  @override
  String get featuresStocksSettingsFrequencyLabelsWeekly => '每週';

  @override
  String get featuresStocksSettingsFrequencyLabelsMonthly => '每月';

  @override
  String get featuresStocksSettingsFrequencyLabelsYearly => '每年';

  @override
  String get mobileLegacyDeleted => '已刪除';

  @override
  String get mobileLegacyLinked => '已綁定';

  @override
  String get mobileLegacyUnlinked => '已解除綁定';

  @override
  String get mobileLegacyTheme => '主題';

  @override
  String get mobileLegacyUnnamedPasskey => '未命名 Passkey';

  @override
  String get mobileLegacyNotLinked => '未綁定';

  @override
  String get mobileLegacyNoReleaseNotesAvailable => '目前沒有更新內容';

  @override
  String get mobileLegacyTransactions => '交易';

  @override
  String get mobileLegacyAll => '全部';

  @override
  String get mobileLegacyDeleteTransaction => '刪除交易';

  @override
  String get mobileLegacyDeletePhoto => '刪除照片';

  @override
  String get mobileLegacyImproved => '改進';

  @override
  String get mobileLegacyMore => '更多';

  @override
  String get mobileLegacyLastDayOfEachMonth => '每月最後一天';

  @override
  String get mobileLegacySignedOutAndClearedTheLocalSession => '使用者登出，已清除本機登入';

  @override
  String get mobileLegacyGettingStarted => '使用教學';

  @override
  String get mobileLegacyNotice => '注意';

  @override
  String get mobileLegacyDividendSyncCompleted => '股利同步完成';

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
  String get mobileLegacyForeignTransactionFeeInTwdOptional => '海外手續費 TWD（選填）';

  @override
  String get mobileLegacyAddTransaction => '記一筆';

  @override
  String get mobileLegacyStartDate => '起始日';

  @override
  String get mobileLegacyAccountDeleted => '帳號已刪除';

  @override
  String get mobileLegacyLinkedAccounts => '帳號綁定';

  @override
  String get mobileLegacyFrequentlyUsedCurrencies => '常用幣別';

  @override
  String get mobileLegacyChooseFromGallery => '從相簿選擇';

  @override
  String get mobileLegacyClearDates => '清除日期';

  @override
  String get mobileLegacyNoteOptional => '備註（選填）';

  @override
  String get mobileLegacyUpTo5PhotosPerTransaction => '單筆交易最多上傳 5 張照片';

  @override
  String get mobileLegacyReportNotifications => '報表通知';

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
  String get mobileLegacySignedInDevices => '登入裝置';

  @override
  String get mobileLegacyEndDate => '結束日';

  @override
  String get mobileLegacyExchangeRateMustBeGreaterThan0 => '匯率須大於 0';

  @override
  String get mobileLegacyFailedToLoadPhoto => '照片載入失敗';

  @override
  String get mobileLegacyLink => '綁定';

  @override
  String get mobileLegacyPersonalFinanceAndroidApp => '資產管理 · 安卓客戶端';

  @override
  String get mobileLegacyPersonalFinanceIosApp => '資產管理 · iOS 客戶端';

  @override
  String get mobileLegacySkip => '跳過';

  @override
  String get mobileLegacyBudgets => '預算';

  @override
  String get mobileLegacyCurrencySettings => '幣別設定';

  @override
  String get mobileLegacyDeleteThisUploadedPhotoThisCannotBeUndone =>
      '確定要刪除這張已上傳的照片嗎？此動作無法復原。';

  @override
  String get mobileLegacySelectACategory => '請選擇分類';

  @override
  String get mobileLegacySelectAnAccount => '請選擇帳戶';

  @override
  String get mobileLegacyFilterTransactions => '篩選交易';

  @override
  String get mobileLegacyToAccount => '轉入帳戶';

  @override
  String get mobileLegacyFromAccount => '轉出帳戶';

  @override
  String get mobileLegacyTheSourceAndDestinationAccountsMustDiffer =>
      '轉出與轉入不可相同';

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
  String mobileDynamicDayOfMonth(Object day) {
    return '$day 號';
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
  String mobileDynamicProviderLoginFailed(Object provider, Object error) {
    return '$provider 登入失敗：$error';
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
  String mobileDynamicUnknownHttpMethod(Object method) {
    return '未知的 HTTP method: $method';
  }

  @override
  String mobileDynamicDeleteTransactionDate(Object date) {
    return '確定刪除這筆 $date 的交易？此動作無法復原。';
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
  String get uiAiCanCreateShort => '新增';

  @override
  String get uiAiCanNoteShort => '改備註';

  @override
  String get uiAiHowSteps => '要再連一個，怎麼做';

  @override
  String get uiAiHowTitle => '連上 ChatGPT 或 Claude';

  @override
  String get uiAiHowIntro => '連好後，可以直接問它「這個月吃飯花了多少」。它會讀這裡的帳來回答。';

  @override
  String get uiAiHowAddress => '連線位址';

  @override
  String get uiAiHowStep1 => '複製上面的連線位址。';

  @override
  String get uiAiHowStep2 =>
      '打開 ChatGPT 或 Claude 的設定，找「連接器」（Connectors），選新增自訂的，把位址貼上。各家的名稱可能不同，有些方案沒有這個功能。';

  @override
  String get uiAiHowReadOnly =>
      '剛連上時只能看，不能新增或修改。要多給權限，到下面點那個工具。30 天沒有用會自動失效，再連一次就好。';

  @override
  String get uiAiListTitle => '現在連了哪些';

  @override
  String get uiAiListEmpty => '還沒有連上任何工具';

  @override
  String get uiAiListEmptyHint => '照上面的步驟連好後，會出現在這裡。';

  @override
  String get uiAiListPartFailed => '有一部分沒有讀到，清單可能不完整。';

  @override
  String get uiAiListPersonal => '個人憑證';

  @override
  String get uiAiCanRead => '只能看';

  @override
  String get uiAiCanCreate => '可以新增';

  @override
  String get uiAiCanNote => '可以改備註';

  @override
  String uiAiCanReadAnd(Object list) {
    return '可以看、$list';
  }

  @override
  String get uiAiSheetCan => '可以做什麼';

  @override
  String get uiAiSheetRead => '可用的查詢工具';

  @override
  String get uiAiSheetReadWhat => '寫入開關立即生效。修改期限或勾選下方的查詢工具後，請按儲存。不同工具可能查到相同資料。';

  @override
  String get uiAiSheetCreateHint => '幫你記一筆交易或信用卡還款。只能新增，不能修改或刪除。';

  @override
  String get uiAiSheetNoteHint => '只能改交易的備註，金額、日期、分類都不能改。';

  @override
  String get uiAiSheetNever => '不管怎麼設定，它都不能刪除你的資料。';

  @override
  String get uiAiSheetSince => '第一次連上';

  @override
  String get uiAiCutAction => '中斷';

  @override
  String get uiAiCutTitle => '中斷這個 AI 工具？';

  @override
  String get uiAiCutEffect => '它會立刻不能再讀你的資料。';

  @override
  String get uiAiCutAgain => '要再用，得從那個工具重新連線，再允許一次。';

  @override
  String get uiAiCutKeep => '它之前幫你記的帳會留著，已經讀過的內容也收不回來。';

  @override
  String uiAiCutDone(Object name) {
    return '已中斷「$name」';
  }

  @override
  String get uiAiPatTitle => '進階：個人憑證';

  @override
  String get uiAiPatIntro => '有些工具不能用上面的方法登入，要自己貼一串憑證。多數人用不到。';

  @override
  String get uiAiPatAdd => '新增憑證';

  @override
  String get uiAiPatCreate => '建立憑證';

  @override
  String get uiAiPatNameHint => '寫給哪個工具用的，之後才認得出來。';

  @override
  String get uiAiPatOnce => '憑證建好了，現在就複製';

  @override
  String get uiAiPatOnceHint => '這串文字只會出現這一次，關掉後誰都看不到。拿到它的人就能看你的帳，不要貼給別人。';

  @override
  String get uiAiPatRevokeTitle => '撤銷這組憑證？';

  @override
  String get uiAiPatRevokeEffect => '用這組憑證的工具會立刻不能再讀你的資料。';

  @override
  String get uiAiPatRevokeNoUndo => '撤銷後不能恢復，要用就得重新建立一組。';

  @override
  String get uiAppAiStep3 => '它會打開 AssetPilot 的網頁請你登入。看清楚是哪個工具，按「允許連接」就連好了。';

  @override
  String get uiAppAiToolLedgers => '查詢可存取帳本';

  @override
  String get uiAppAiToolTransactions => '查詢交易明細';

  @override
  String get uiAppAiToolSummary => '彙整收支';

  @override
  String get uiAppAiToolAccounts => '查詢帳戶';

  @override
  String get uiAppAiToolCategories => '查詢收支分類';

  @override
  String get uiAppAiToolBudgets => '查詢預算';

  @override
  String get uiAppAiToolRecurring => '查詢固定收支';

  @override
  String get uiAppAiToolHoldings => '查詢股票持股';

  @override
  String get uiAppAiToolTrades => '查詢股票交易';

  @override
  String get uiAppAiToolDividends => '查詢股票股利';

  @override
  String get uiAppAiToolStockPlans => '查詢股票定期定額';

  @override
  String get uiAppAiToolRealized => '查詢股票已實現損益';

  @override
  String get uiAppAiToolRepayPreview => '信用卡還款分配試算';

  @override
  String get uiAppAiToolRepayments => '查詢信用卡還款紀錄';

  @override
  String get uiAppAiToolTags => '查詢標籤';

  @override
  String get uiAppAiToolGoals => '查詢目標';

  @override
  String get uiAppAiToolLoans => '查詢貸款';

  @override
  String get adminRoleChangeTitle => '調整使用者角色';

  @override
  String get adminRoleChangeLastAdmin => '無法撤銷：這是系統最後一位管理員。';

  @override
  String get adminRoleChangeLastSuperAdmin =>
      '無法降級：這是系統最後一位超級管理員，降級後將無人能執行變更操作。';

  @override
  String get adminUserDeleteTitle => '刪除使用者';

  @override
  String get adminUserDeleteLastAdmin => '無法刪除：這是系統最後一位管理員。';

  @override
  String get adminUserDeleteLastSuperAdmin =>
      '無法刪除：這是系統最後一位超級管理員，刪除後將無人能執行變更操作。';

  @override
  String get uiAdminOn => '開';

  @override
  String get uiAdminOff => '關';

  @override
  String get uiAdminYes => '是';

  @override
  String get uiAdminNo => '不是';

  @override
  String get uiAdminUndo => '放棄修改';

  @override
  String get uiAdminHowTo => '怎麼設定';

  @override
  String get uiAdminToTransfer => '到匯入匯出';

  @override
  String get uiAdminReadOnly => '你是一般管理員，可以看全部的狀態，不能修改。要改的話，請找超級管理員。';

  @override
  String get uiAdminReadOnlyHere => '你是一般管理員，這裡只能看。';

  @override
  String get uiAdminGroupsPeople => '使用者';

  @override
  String get uiAdminGroupsService => '服務';

  @override
  String get uiAdminGroupsData => '資料';

  @override
  String get uiAdminGroupsSecurity => '安全';

  @override
  String get uiAdminSectionsUsers => '使用者與權限';

  @override
  String get uiAdminSectionsSignup => '註冊與登入';

  @override
  String get uiAdminSectionsLogins => '登入紀錄';

  @override
  String get uiAdminSectionsEmail => '寄信';

  @override
  String get uiAdminSectionsPush => '推播';

  @override
  String get uiAdminSectionsReports => '報表寄送';

  @override
  String get uiAdminSectionsStocks => '股價更新';

  @override
  String get uiAdminSectionsAi => '通知辨識';

  @override
  String get uiAdminSectionsPhotos => '照片';

  @override
  String get uiAdminSectionsBackup => '備份';

  @override
  String get uiAdminSectionsAudit => '操作紀錄';

  @override
  String get uiAdminSectionsKeys => '金鑰輪替';

  @override
  String get uiAdminSectionsCerts => '網站憑證';

  @override
  String get uiAdminSectionsTime => '伺服器時間';

  @override
  String get uiAdminAboutUsers => '按一個人看明細、改角色或刪除。';

  @override
  String get uiAdminAboutSignup => '決定誰可以註冊，以及管理員可以從哪些網路位址進來。';

  @override
  String get uiAdminAboutLogins => '成功和失敗的登入都會記下來，保留 90 天。';

  @override
  String get uiAdminAboutEmail => '報表、帳本邀請和測試信都從這裡寄出。';

  @override
  String get uiAdminAboutPush => '讓瀏覽器和電腦跳出提醒通知。';

  @override
  String get uiAdminAboutReports => '定期把收支報表寄到使用者的信箱。';

  @override
  String get uiAdminAboutStocks => '台股開盤時，定時更新所有人持股的現價。';

  @override
  String get uiAdminAboutAi => '把 iPhone 收到的消費通知交給辨識服務，變成一筆待確認的草稿。';

  @override
  String get uiAdminAboutPhotos => '記帳時附上的照片放在哪裡，以及怎麼保護。';

  @override
  String get uiAdminAboutBackup => '看上次備份是什麼時候、有沒有成功。';

  @override
  String get uiAdminAboutAudit => '匯出、還原、改設定、改權限都會留下紀錄。';

  @override
  String get uiAdminAboutKeys => '登入、API 金鑰和照片各用一把金鑰加密，可以定期換新的。';

  @override
  String get uiAdminAboutCerts => '網站放在 Cloudflare 後面時才需要。';

  @override
  String get uiAdminAboutTime => '時鐘差太多，登入和 Passkey 可能會失敗。';

  @override
  String get uiAdminActSaved => '已存好';

  @override
  String get uiAdminActUnsure => '沒收到回應，不確定有沒有做完。已經重新讀取，先看看現在的狀態，再決定要不要再按一次。';

  @override
  String get uiAdminActJobUnsure => '沒收到回應，伺服器可能還在做。過幾分鐘再看一次；還沒做完時再按，也不會同時做兩次。';

  @override
  String uiAdminConfirmType(Object word) {
    return '輸入「$word」';
  }

  @override
  String get uiAdminTimeNone => '不到 1 秒';

  @override
  String uiAdminTimeSeconds(Object count) {
    return '$count 秒';
  }

  @override
  String uiAdminTimeMinutes(Object count) {
    return '$count 分鐘';
  }

  @override
  String uiAdminTimeHours(Object count) {
    return '$count 小時';
  }

  @override
  String uiAdminTimeDays(Object count) {
    return '$count 天';
  }

  @override
  String get uiAdminWeekday0 => '星期日';

  @override
  String get uiAdminWeekday1 => '星期一';

  @override
  String get uiAdminWeekday2 => '星期二';

  @override
  String get uiAdminWeekday3 => '星期三';

  @override
  String get uiAdminWeekday4 => '星期四';

  @override
  String get uiAdminWeekday5 => '星期五';

  @override
  String get uiAdminWeekday6 => '星期六';

  @override
  String uiAdminStatusTodo(Object count) {
    return '有 $count 件事要處理';
  }

  @override
  String uiAdminStatusTodoViewer(Object count) {
    return '有 $count 件事要注意';
  }

  @override
  String get uiAdminStatusChecking => '正在檢查…';

  @override
  String get uiAdminStatusUnknown => '還不能確定都正常';

  @override
  String get uiAdminStatusFine => '都正常';

  @override
  String get uiAdminStatusCheckingHint => '時間、備份、寄信、金鑰和登入';

  @override
  String uiAdminStatusFineHint(Object time) {
    return '時間、備份、寄信、金鑰和登入都沒有問題。$time 檢查。';
  }

  @override
  String uiAdminStatusChecked(Object time) {
    return '$time 檢查';
  }

  @override
  String get uiAdminStatusAgain => '重新檢查';

  @override
  String uiAdminStatusOffline(Object count) {
    return '連不上網路，有 $count 項沒有讀到。';
  }

  @override
  String uiAdminStatusPartly(Object count) {
    return '有 $count 項沒有讀到，按「重新檢查」再試一次。資料都還在。';
  }

  @override
  String get uiAdminStatusNoBackupView => '自動備份的狀態只有超級管理員看得到。';

  @override
  String get uiAdminTodoBackupFailedTitle => '自動備份失敗';

  @override
  String uiAdminTodoBackupFailedHint(Object time) {
    return '$time 那次沒有做完。看看原因，再備份一次。';
  }

  @override
  String get uiAdminTodoBackupStaleTitle => '自動備份停了';

  @override
  String uiAdminTodoBackupStaleHint(Object time) {
    return '上次成功是 $time，之後都沒有新的備份。';
  }

  @override
  String get uiAdminTodoBackupNoneTitle => '還沒有備份過';

  @override
  String get uiAdminTodoBackupNoneHint => '已經設定好位置，但沒有任何一次成功的備份。';

  @override
  String get uiAdminTodoBackupUnsetTitle => '還沒有備份';

  @override
  String get uiAdminTodoBackupUnsetHint => '主機壞掉時，所有人的帳都救不回來。先下載一份，或設定自動備份。';

  @override
  String uiAdminTodoBackupOldTitle(Object days) {
    return '$days 天沒有備份了';
  }

  @override
  String uiAdminTodoBackupOldHint(Object time) {
    return '上次是 $time。沒有開自動備份，要自己記得做。';
  }

  @override
  String get uiAdminTodoKeysBrokenTitle => '讀不到加密用的金鑰';

  @override
  String get uiAdminTodoKeysBrokenHint => '登入、API 金鑰或照片可能會打不開，要檢查主機上的設定。';

  @override
  String uiAdminTodoKeysFailedTitle(Object name) {
    return '「$name」的金鑰輪替出錯';
  }

  @override
  String get uiAdminTodoKeysFailedHint => '舊的金鑰還能用，資料沒有事。看看原因再繼續。';

  @override
  String uiAdminTodoKeysPausedTitle(Object name) {
    return '「$name」的金鑰換到一半';
  }

  @override
  String get uiAdminTodoKeysPausedHint => '已經暫停。舊的金鑰還能用，記得回來按「恢復」。';

  @override
  String uiAdminTodoKeysRunningTitle(Object name) {
    return '正在換「$name」的金鑰';
  }

  @override
  String get uiAdminTodoKeysRunningHint => '會自己做完，不用處理。';

  @override
  String get uiAdminTodoCertBrokenTitle => '網站憑證壞了';

  @override
  String get uiAdminTodoCertBrokenHint => '檔案讀不懂，要重新貼上一份。';

  @override
  String uiAdminTodoCertExpiredTitle(Object date) {
    return '網站憑證 $date 已經過期';
  }

  @override
  String get uiAdminTodoCertExpiredHint => '網站可能打不開，要換一份新的。';

  @override
  String uiAdminTodoCertSoonTitle(Object date) {
    return '網站憑證 $date 到期';
  }

  @override
  String get uiAdminTodoCertSoonHint => '到期以前換一份新的，網站才不會打不開。';

  @override
  String uiAdminTodoClockAheadTitle(Object gap) {
    return '伺服器時間快了 $gap';
  }

  @override
  String get uiAdminTodoClockAheadHint => '和這台裝置比的。用「和標準時間比對」確認是哪一邊不準。';

  @override
  String uiAdminTodoClockBehindTitle(Object gap) {
    return '伺服器時間慢了 $gap';
  }

  @override
  String get uiAdminTodoClockBehindHint => '和這台裝置比的。用「和標準時間比對」確認是哪一邊不準。';

  @override
  String uiAdminTodoClockOffsetTitle(Object gap) {
    return '伺服器時間不準，差 $gap';
  }

  @override
  String get uiAdminTodoClockOffsetHint => '上次和標準時間比對的結果。要到主機上校時。';

  @override
  String uiAdminTodoMailNeededTitle(Object count) {
    return '有 $count 份報表寄不出去';
  }

  @override
  String get uiAdminTodoMailNeededHint => '還沒設定寄信服務。';

  @override
  String get uiAdminTodoMailUnsetTitle => '還沒設定寄信';

  @override
  String get uiAdminTodoMailUnsetHint => '帳本邀請和報表都寄不出去。';

  @override
  String uiAdminTodoReportsFailedTitle(Object count) {
    return '$count 份報表上次沒有寄成功';
  }

  @override
  String get uiAdminTodoReportsFailedHint => '看看原因，再寄一次。';

  @override
  String get uiAdminTodoPushUnsetTitle => '推播不能用';

  @override
  String get uiAdminTodoPushUnsetHint => '這台伺服器的推播金鑰和資料庫登記的不同，或還沒有金鑰。';

  @override
  String get uiAdminTodoStocksFailedTitle => '股價更新失敗';

  @override
  String uiAdminTodoStocksFailedHint(Object time) {
    return '$time 那次沒有更新，持股還是之前的價格。';
  }

  @override
  String uiAdminTodoLoginsFailedTitle(Object count) {
    return '過去一天有 $count 次登入失敗';
  }

  @override
  String uiAdminTodoLoginsFailedHint(Object ip, Object most) {
    return '最多的來源是 $ip，$most 次。看看是不是你認識的人。';
  }

  @override
  String get uiAdminValueUnread => '沒有讀到';

  @override
  String get uiAdminValueSet => '已設定';

  @override
  String get uiAdminValueUnset => '還沒設定';

  @override
  String get uiAdminValueOff => '關';

  @override
  String uiAdminValueUsers(Object count, Object admins) {
    return '$count 位，$admins 位管理員';
  }

  @override
  String get uiAdminValueSignupOpen => '誰都可以';

  @override
  String uiAdminValueSignupList(Object count) {
    return '名單上 $count 個';
  }

  @override
  String get uiAdminValueSignupClosed => '沒有開放';

  @override
  String uiAdminValueLogins(Object count) {
    return '一天內 $count 次失敗';
  }

  @override
  String get uiAdminValueLoginsNone => '一天內沒有失敗';

  @override
  String get uiAdminValuePushOn => '可以用';

  @override
  String get uiAdminValuePushOff => '不能用';

  @override
  String uiAdminValueReports(Object count, Object on) {
    return '$count 份，$on 份啟用';
  }

  @override
  String get uiAdminValueReportsNone => '沒有排程';

  @override
  String uiAdminValueStocks(Object minutes) {
    return '每 $minutes 分鐘';
  }

  @override
  String get uiAdminValueAiOn => '開放中';

  @override
  String get uiAdminValueAiOff => '沒有開放';

  @override
  String get uiAdminValuePhotosHere => '這台主機';

  @override
  String get uiAdminValuePhotosCloud => '雲端';

  @override
  String get uiAdminValuePhotosLocked => '有加密';

  @override
  String get uiAdminValuePhotosOpen => '沒有加密';

  @override
  String get uiAdminValueBackupNone => '沒有備份過';

  @override
  String get uiAdminValueBackupManualNone => '沒有手動備份過';

  @override
  String uiAdminValueAudit(Object days) {
    return '保留 $days 天';
  }

  @override
  String get uiAdminValueAuditForever => '一直保留';

  @override
  String get uiAdminValueKeysOff => '沒有啟用';

  @override
  String get uiAdminValueKeysBroken => '讀不到';

  @override
  String get uiAdminValueKeysRunning => '正在換';

  @override
  String uiAdminValueKeysAuto(Object count) {
    return '$count 種自動換';
  }

  @override
  String get uiAdminValueKeysManual => '沒有自動換';

  @override
  String uiAdminValueCerts(Object date) {
    return '$date 到期';
  }

  @override
  String get uiAdminValueCertsNone => '沒有放';

  @override
  String get uiAdminValueCertsBroken => '讀不懂';

  @override
  String get uiAdminValueTimeFine => '和這台裝置一致';

  @override
  String uiAdminValueTimeGap(Object gap) {
    return '差 $gap';
  }

  @override
  String uiAdminRecordsMore(Object count) {
    return '再看 $count 筆';
  }

  @override
  String uiAdminRecordsRecordsShown(Object shown, Object total) {
    return '看到 $shown 筆，共 $total 筆';
  }

  @override
  String get uiAdminRecordsClear => '清除條件';

  @override
  String get uiAdminRecordsFilters => '篩選';

  @override
  String uiAdminRecordsFiltersOn(Object count) {
    return '篩選（$count）';
  }

  @override
  String get uiAdminRecordsSee => '看結果';

  @override
  String uiAdminRecordsFound(Object count) {
    return '$count 筆';
  }

  @override
  String get uiAdminRecordsFrom => '從哪一天';

  @override
  String get uiAdminRecordsTo => '到哪一天';

  @override
  String get uiAdminRecordsAnyResult => '全部結果';

  @override
  String get uiAdminRecordsExport => '匯出 CSV';

  @override
  String uiAdminRecordsPickShown(Object count) {
    return '選取看得到的 $count 筆';
  }

  @override
  String uiAdminRecordsPicked(Object count) {
    return '已選 $count 筆';
  }

  @override
  String get uiAdminRecordsUnpick => '取消選取';

  @override
  String get uiAdminRoleUser => '一般使用者';

  @override
  String get uiAdminRoleReadonly => '一般管理員';

  @override
  String get uiAdminRoleSuper => '超級管理員';

  @override
  String get uiAdminRoleHintUser => '只能用自己的帳和受邀的共用帳本，進不來管理後台。';

  @override
  String get uiAdminRoleHintReadonly => '後台僅供查閱，包含服務狀態與活動紀錄。';

  @override
  String get uiAdminRoleHintSuper => '什麼都能改，包含還原整個資料庫和刪除使用者。';

  @override
  String get uiAdminUsersSearch => '找信箱或名稱';

  @override
  String get uiAdminUsersAll => '全部';

  @override
  String get uiAdminUsersAdmins => '管理員';

  @override
  String uiAdminUsersCount(Object count) {
    return '$count 位';
  }

  @override
  String get uiAdminUsersNone => '找不到符合的人';

  @override
  String get uiAdminUsersName => '名稱';

  @override
  String get uiAdminUsersNoName => '沒有填名稱';

  @override
  String get uiAdminUsersRole => '角色';

  @override
  String get uiAdminUsersGoogle => 'Google 帳號';

  @override
  String get uiAdminUsersApple => 'Apple 帳號';

  @override
  String get uiAdminUsersLinked => '已連結';

  @override
  String get uiAdminUsersNotLinked => '沒有連結';

  @override
  String get uiAdminUsersJoined => '加入日期';

  @override
  String get uiAdminUsersSelf => '這是你自己的帳號';

  @override
  String get uiAdminUsersOnlySuper =>
      '這是唯一的超級管理員，不能降級或刪除。先把另一個人改成超級管理員，才能改這一位。';

  @override
  String get uiAdminUsersChangeRole => '改角色';

  @override
  String get uiAdminUsersToUser => '改成一般使用者';

  @override
  String get uiAdminUsersToReadonly => '改成一般管理員';

  @override
  String get uiAdminUsersToSuper => '改成超級管理員';

  @override
  String get uiAdminUsersRemove => '刪除這個使用者';

  @override
  String get uiAdminUsersRemoveHint => '連同這個人的全部資料一起刪除，不能復原。';

  @override
  String get uiAdminUsersRemoveAsk => '刪除這個使用者？';

  @override
  String uiAdminUsersRoleAsk(Object from, Object to) {
    return '從$from改成$to，馬上生效。';
  }

  @override
  String get uiAdminUsersRaise => '提高權限前要先確認是你本人。';

  @override
  String get uiAdminUsersSelfRole => '這是你自己的帳號，改了以後可能不能自己改回來。';

  @override
  String get uiAdminUsersRemoveData => '帳戶、交易、投資、照片和設定全部刪除。';

  @override
  String get uiAdminUsersRemoveAccess => '這個人會馬上登出，API 金鑰與 AI 工具的連線也會失效。';

  @override
  String get uiAdminUsersRemoveShared => '他加入的共用帳本不受影響。他自己擁有的共用帳本要先移交，不然不能刪除。';

  @override
  String get uiAdminUsersSelfRemove => '這是你自己的帳號，刪除後你會馬上登出。';

  @override
  String get uiAdminUsersTypeEmail => '輸入這個人的信箱';

  @override
  String get uiAdminUsersBackupFirst => '想留一份的話，先下載整站備份。';

  @override
  String uiAdminUsersChanged(Object email) {
    return '已更新 $email 的角色';
  }

  @override
  String uiAdminUsersRemoved(Object email) {
    return '已刪除 $email';
  }

  @override
  String get uiAdminSignupTitle => '誰可以註冊';

  @override
  String get uiAdminSignupHint => '已經有帳號的人不受影響。';

  @override
  String get uiAdminSignupNow => '現在';

  @override
  String get uiAdminSignupNowOpen => '任何有 Google 帳號的人都能註冊。';

  @override
  String uiAdminSignupNowList(Object count) {
    return '只有名單上的 $count 個信箱或網域能註冊。';
  }

  @override
  String get uiAdminSignupNowClosed => '沒有開放，誰都不能註冊。';

  @override
  String get uiAdminSignupOpen => '開放註冊';

  @override
  String get uiAdminSignupOpenHint => '有填名單時以名單為準，這個開關不會用到。';

  @override
  String get uiAdminSignupEmails => '可以註冊的信箱';

  @override
  String get uiAdminSignupEmailsHint => '一行一個。整個網域寫 *@example.com。留空就是不限定名單。';

  @override
  String get uiAdminSignupNoList => '沒有名單';

  @override
  String uiAdminSignupWrongEmails(Object items) {
    return '看不懂 $items，改成 name@example.com 或 *@example.com。';
  }

  @override
  String get uiAdminSignupIpTitle => '管理員從哪裡進來';

  @override
  String get uiAdminSignupIpHint => '填了以後，只有這些網路位址打得開管理後台、下載和還原整站備份。';

  @override
  String get uiAdminSignupIps => '允許的網路位址';

  @override
  String get uiAdminSignupIpsHint => '一行一個完整的位址，不支援網段。留空就是哪裡都可以。';

  @override
  String get uiAdminSignupNoIps => '沒有限制';

  @override
  String uiAdminSignupYourIp(Object ip, Object time) {
    return '你上次以管理員登入的位址是 $ip（$time）。';
  }

  @override
  String uiAdminSignupWrongIps(Object items) {
    return '看不懂 $items，要寫完整的位址，例如 203.0.113.5。';
  }

  @override
  String get uiAdminSignupLockTitle => '存好後，你可能進不來';

  @override
  String get uiAdminSignupLockHint => '只有下面這些位址打得開管理後台。';

  @override
  String get uiAdminSignupLockAll => '所有管理員都受限制，其他人記帳不受影響。';

  @override
  String uiAdminSignupLockYou(Object ip) {
    return '名單裡沒有你上次登入的 $ip。';
  }

  @override
  String get uiAdminSignupLockUnknown => '查不到你現在的位址，不能確定你在不在名單裡。';

  @override
  String get uiAdminSignupLockFix => '進不來的話，要直接改資料庫才能解除。';

  @override
  String get uiAdminSignupLockGo => '還是要存';

  @override
  String get uiAdminLoginsEveryone => '所有人';

  @override
  String get uiAdminLoginsMine => '我自己';

  @override
  String get uiAdminLoginsTime => '時間';

  @override
  String get uiAdminLoginsPerson => '誰';

  @override
  String get uiAdminLoginsHow => '方式';

  @override
  String get uiAdminLoginsIp => '網路位址';

  @override
  String get uiAdminLoginsPlace => '國家';

  @override
  String get uiAdminLoginsDevice => '裝置';

  @override
  String get uiAdminLoginsAgent => '瀏覽器資訊';

  @override
  String get uiAdminLoginsResult => '結果';

  @override
  String get uiAdminLoginsOk => '成功';

  @override
  String get uiAdminLoginsFailed => '失敗';

  @override
  String get uiAdminLoginsOnlyFailed => '只看失敗';

  @override
  String get uiAdminLoginsNobody => '沒有對應的帳號';

  @override
  String get uiAdminLoginsNone => '沒有符合的登入紀錄';

  @override
  String uiAdminLoginsLimit(Object count) {
    return '只列出最近 $count 筆。';
  }

  @override
  String get uiAdminLoginsMethodPassword => '密碼（已停用）';

  @override
  String get uiAdminLoginsMethodApple => 'Apple';

  @override
  String get uiAdminLoginsMethodRecovery => '復原碼';

  @override
  String get uiAdminLoginsMethodOther => '其他';

  @override
  String get uiAdminLoginsReasonAccountDisabled => '帳號已停用';

  @override
  String get uiAdminLoginsReasonCredentialNotFound => '沒有登記過這把 Passkey';

  @override
  String get uiAdminLoginsReasonVerificationFailed => 'Passkey 沒有通過';

  @override
  String get uiAdminLoginsReasonTurnstileFailed => '沒有通過真人驗證';

  @override
  String get uiAdminLoginsReasonEmailUnverified => '信箱沒有驗證過';

  @override
  String get uiAdminLoginsReasonGoogleAccountMismatch => '信箱綁定的是另一個 Google 帳號';

  @override
  String get uiAdminLoginsReasonAccountMismatch => '確認身分時用的 Apple 帳號不同';

  @override
  String get uiAdminLoginsReasonAppleDuplicateLink => '這個 Apple 帳號已有另一筆綁定';

  @override
  String get uiAdminLoginsReasonAppleEmailUnverified => 'Apple 未提供已驗證的信箱';

  @override
  String get uiAdminLoginsReasonAppleExplicitLinkRequired =>
      '這個信箱已有帳號，請先在帳號設定綁定 Apple';

  @override
  String get uiAdminLoginsReasonOtherAccount => '確認身分時選了別的 Google 帳號';

  @override
  String get uiAdminLoginsReasonIntegrity => 'App 沒有通過檢查';

  @override
  String get uiAdminLoginsReasonBindingMismatch => '不是同一個瀏覽器送回來的';

  @override
  String get uiAdminLoginsReasonInvalidRedirectUri => 'Google 登入的網址沒有設定';

  @override
  String get uiAdminLoginsReasonEmailAlreadyRegistered => '信箱已經註冊過';

  @override
  String get uiAdminLoginsReasonInvalidIdentityToken => 'Apple 沒有通過驗證';

  @override
  String get uiAdminLoginsReasonUnknown => '沒有記下原因';

  @override
  String get uiAdminLoginsDeleteOne => '刪除這筆紀錄';

  @override
  String uiAdminLoginsDeleteAsk(Object count) {
    return '刪除 $count 筆登入紀錄？';
  }

  @override
  String uiAdminLoginsDeleteGo(Object count) {
    return '刪除 $count 筆';
  }

  @override
  String get uiAdminLoginsDeleteTrace => '操作紀錄會留下是誰刪的、刪了幾筆。';

  @override
  String get uiAdminLoginsDeleteKeep => '只刪紀錄，不會把人登出。';

  @override
  String uiAdminLoginsDeleted(Object count) {
    return '已刪除 $count 筆登入紀錄';
  }

  @override
  String get uiAdminEmailTitle => '用什麼寄信';

  @override
  String get uiAdminEmailHint => '先用主要的，寄不出去才換備援。';

  @override
  String get uiAdminEmailUnset => '還沒設定寄信服務。報表、帳本邀請和測試信都寄不出去。';

  @override
  String get uiAdminEmailPrimary => '主要';

  @override
  String get uiAdminEmailFallback => '備援';

  @override
  String get uiAdminEmailNoFallback => '主要的壞掉時就寄不出去';

  @override
  String get uiAdminEmailTest => '寄一封測試信給我';

  @override
  String get uiAdminEmailTestHint => '寄到你自己的信箱。';

  @override
  String get uiAdminEmailSending => '正在寄，最多可能要幾分鐘。';

  @override
  String uiAdminEmailSent(Object to, Object provider) {
    return '已經寄到 $to，用的是 $provider。沒看到的話，找一下垃圾信。';
  }

  @override
  String get uiAdminEmailHowTo =>
      '在主機的環境變數選好主要與備援（填 smtp 或 resend），再填那一種服務的帳號，然後重新啟動伺服器。';

  @override
  String get uiAdminPushTitle => '瀏覽器推播';

  @override
  String get uiAdminPushHint => '每個人要收哪些通知，在自己的「通知」設定裡選。';

  @override
  String get uiAdminPushBroken => '推播不能用。這台伺服器的金鑰和資料庫登記的不同，或還沒有金鑰。';

  @override
  String get uiAdminPushKey => '推播金鑰';

  @override
  String get uiAdminPushNoKey => '不能用';

  @override
  String get uiAdminPushKeyNote => '換掉金鑰，所有人都要重新打開通知。';

  @override
  String get uiAdminPushHowTo => '通常第一次啟動時會自動產生。同時執行好幾台伺服器時，每一台都要填相同的兩把金鑰。';

  @override
  String get uiAdminReportsList => '寄送排程';

  @override
  String get uiAdminReportsAdd => '新增報表寄送';

  @override
  String get uiAdminReportsAddHint => '從下一次到的時間開始寄。';

  @override
  String get uiAdminReportsNone => '還沒有寄送排程';

  @override
  String get uiAdminReportsNoneHint => '新增之後，會定期把收支報表寄到那個人的信箱。';

  @override
  String get uiAdminReportsNoMail => '還沒設定寄信服務，到時間也寄不出去。';

  @override
  String get uiAdminReportsTo => '寄給誰';

  @override
  String get uiAdminReportsState => '狀態';

  @override
  String get uiAdminReportsOn => '啟用中';

  @override
  String get uiAdminReportsPaused => '已暫停';

  @override
  String get uiAdminReportsOldChannel => '要改用 Email';

  @override
  String get uiAdminReportsLastAt => '上次寄送';

  @override
  String get uiAdminReportsLastResult => '上次結果';

  @override
  String get uiAdminReportsLastFailed => '上次沒有寄成功';

  @override
  String get uiAdminReportsNeverSent => '還沒寄過';

  @override
  String get uiAdminReportsGone => '已經刪除的使用者';

  @override
  String uiAdminReportsDaily(Object time) {
    return '每天 $time';
  }

  @override
  String uiAdminReportsWeekly(Object day, Object time) {
    return '每$day $time';
  }

  @override
  String uiAdminReportsMonthly(Object day, Object time) {
    return '每月 $day 日 $time';
  }

  @override
  String uiAdminReportsMonthEnd(Object time) {
    return '每月最後一天 $time';
  }

  @override
  String get uiAdminReportsOften => '多久一次';

  @override
  String get uiAdminReportsFreqDaily => '每天';

  @override
  String get uiAdminReportsFreqWeekly => '每週';

  @override
  String get uiAdminReportsFreqMonthly => '每月';

  @override
  String get uiAdminReportsWeekday => '星期幾';

  @override
  String get uiAdminReportsDay => '哪一天';

  @override
  String uiAdminReportsDayOf(Object day) {
    return '$day 日';
  }

  @override
  String get uiAdminReportsLastDay => '最後一天';

  @override
  String get uiAdminReportsTime => '幾點';

  @override
  String uiAdminReportsPreview(Object when) {
    return '$when 寄出。';
  }

  @override
  String uiAdminReportsTwin(Object when) {
    return '已經有一份一模一樣的（$when），不用再新增。';
  }

  @override
  String get uiAdminReportsZoneNote => '時間是收件人自己設定的時區。';

  @override
  String get uiAdminReportsMonthlyNote => '月報一個月只會寄一次，按「馬上寄」也算。時間是收件人自己設定的時區。';

  @override
  String get uiAdminReportsAdded => '已新增報表寄送';

  @override
  String get uiAdminReportsNowPaused => '已暫停寄送';

  @override
  String get uiAdminReportsNowOn => '已恢復寄送';

  @override
  String get uiAdminReportsNowEmail => '已改用 Email，按「恢復」就會開始寄';

  @override
  String get uiAdminReportsUseEmail => '改用 Email';

  @override
  String get uiAdminReportsSendNow => '馬上寄';

  @override
  String get uiAdminReportsDeleteAsk => '刪除這份報表寄送？';

  @override
  String get uiAdminReportsDeleteStop => '之後不會再寄給這個人。';

  @override
  String get uiAdminReportsDeleteKeep => '帳目和已經寄出的信不受影響。';

  @override
  String get uiAdminReportsDeleteGo => '刪除';

  @override
  String get uiAdminReportsDeleted => '已刪除報表寄送';

  @override
  String uiAdminReportsResultSent(Object email, Object detail) {
    return '已寄給 $email：$detail';
  }

  @override
  String uiAdminReportsResultPartly(Object detail) {
    return '只寄成功一部分：$detail';
  }

  @override
  String uiAdminReportsResultFailed(Object detail) {
    return '沒有寄成功：$detail';
  }

  @override
  String get uiAdminReportsResultSending => '這一份正在寄，等一下再看結果。';

  @override
  String get uiAdminReportsResultMissing => '這份排程已經不在了。';

  @override
  String get uiAdminReportsResultDisabled => '這份排程已經暫停。';

  @override
  String uiAdminReportsResultSkipped(Object detail) {
    return '這次沒有寄：$detail';
  }

  @override
  String get uiAdminStocksTitle => '自動更新';

  @override
  String get uiAdminStocksHint => '台股開盤時（台北時間週一到週五 9 點到 14 點）更新所有人的持股現價。';

  @override
  String get uiAdminStocksOn => '自動更新股價';

  @override
  String get uiAdminStocksOnHint => '關掉後，現價只會在有人手動更新時改變。';

  @override
  String get uiAdminStocksEvery => '多久更新一次';

  @override
  String get uiAdminStocksEveryHint => '1 到 1440 分鐘。';

  @override
  String get uiAdminStocksMinutes => '分鐘';

  @override
  String get uiAdminStocksWrong => '填 1 到 1440 的整數。';

  @override
  String get uiAdminStocksLast => '上次更新';

  @override
  String get uiAdminStocksNowHint => '不管現在有沒有開盤，馬上更新所有人的持股。';

  @override
  String get uiAdminStocksLastAt => '時間';

  @override
  String get uiAdminStocksLastResult => '結果';

  @override
  String get uiAdminStocksNever => '還沒更新過';

  @override
  String get uiAdminStocksNow => '現在更新';

  @override
  String get uiAdminStocksWorking => '正在更新，可以先離開這一頁。';

  @override
  String get uiAdminStocksRunning => '已經有一次更新在進行，等它做完。';

  @override
  String get uiAdminStocksFailed => '沒有更新成功，持股還是之前的價格。';

  @override
  String get uiAdminStocksNothing => '沒有人有持股，不用更新。';

  @override
  String uiAdminStocksDone(Object updated, Object rows) {
    return '更新了 $updated 檔，共 $rows 筆持股。';
  }

  @override
  String uiAdminStocksPartly(Object total, Object updated, Object failed) {
    return '$total 檔裡更新了 $updated 檔，$failed 檔沒有抓到，維持之前的價格。';
  }

  @override
  String get uiAdminAiTitle => '辨識服務';

  @override
  String get uiAdminAiHint => '使用和 OpenAI 相容的服務。只會送出篩選過、遮掉卡號的通知文字。';

  @override
  String get uiAdminAiOpen => '開放 iPhone 使用';

  @override
  String get uiAdminAiOpenHint => '每個人還要自己同意才會開始用。';

  @override
  String get uiAdminAiEndpoint => '服務網址';

  @override
  String get uiAdminAiEndpointHint => '要用 https 開頭的公開網址。換網址時，金鑰要重新輸入。';

  @override
  String get uiAdminAiModel => '模型名稱';

  @override
  String get uiAdminAiKey => 'API 金鑰';

  @override
  String get uiAdminAiKeySet => '已設定，不會顯示內容。留空就繼續用現在的。';

  @override
  String get uiAdminAiKeyUnset => '還沒設定。';

  @override
  String get uiAdminAiRemoveKey => '移除現在的金鑰';

  @override
  String get uiAdminAiRemoveKeyHint => '存好後就不能辨識，也會停止開放。';

  @override
  String get uiAdminAiCannotStore => '這台伺服器還不能保存金鑰，要先在主機上設定。';

  @override
  String get uiAdminAiConflict => '剛剛有人先改過了，還沒有存。看看下面現在的內容；要用你的內容蓋過去，就再存一次。';

  @override
  String get uiAdminAiTheirs => '現在存的內容';

  @override
  String get uiAdminAiTest => '測試連線';

  @override
  String get uiAdminAiTestHint => '測試會送出一則假的消費通知，用的是已經存好的設定。';

  @override
  String get uiAdminAiTested => '連線成功，範例通知辨識正確。';

  @override
  String get uiAdminAiHowTo => '在主機的環境變數設定一組加密用的金鑰，重新啟動後就能在這裡保存 API 金鑰。';

  @override
  String get uiAdminPhotosTitle => '新照片放哪裡';

  @override
  String get uiAdminPhotosHint => '只影響之後上傳的照片，已經有的留在原本的地方。';

  @override
  String get uiAdminPhotosPlace => '存放位置';

  @override
  String get uiAdminPhotosPlaceHint => '套用到所有人。';

  @override
  String get uiAdminPhotosDefault => '預設（這台主機）';

  @override
  String get uiAdminPhotosHere => '這台主機';

  @override
  String get uiAdminPhotosCloud => 'S3 雲端';

  @override
  String get uiAdminPhotosNoCloud => '還沒設定 S3 的位置，照片會先存在這台主機。';

  @override
  String get uiAdminPhotosMax => '一張最大';

  @override
  String get uiAdminPhotosMaxHint => '留空是 10 MiB。';

  @override
  String get uiAdminPhotosDefaultMax => '10 MiB（預設）';

  @override
  String get uiAdminPhotosWrongMax => '填大於 0 的數字。';

  @override
  String get uiAdminPhotosLock => '照片加密';

  @override
  String get uiAdminPhotosLockHint => '加密之後，就算檔案被拿走也打不開。';

  @override
  String get uiAdminPhotosLockKey => '照片金鑰';

  @override
  String get uiAdminPhotosLockNew => '新上傳的照片會自動加密。';

  @override
  String get uiAdminPhotosLockNone => '照片沒有加密。';

  @override
  String get uiAdminPhotosEncrypt => '加密以前的照片';

  @override
  String get uiAdminPhotosEncryptHint => '把還沒加密的照片都加密，已經加密的會跳過。';

  @override
  String get uiAdminPhotosWorking => '正在處理，可能要幾分鐘。離開這一頁也會繼續做完。';

  @override
  String get uiAdminPhotosEncryptAsk => '加密以前的照片？';

  @override
  String get uiAdminPhotosEncryptWhat => '主機和雲端上還沒加密的照片都會加密。';

  @override
  String get uiAdminPhotosOverwrite => '直接蓋掉原本的檔案，不能再變回沒有加密。';

  @override
  String get uiAdminPhotosKeepKey => '照片金鑰要另外收好。弄丟的話，所有照片都打不開。';

  @override
  String get uiAdminPhotosLeave => '處理期間不能備份或還原資料庫。';

  @override
  String uiAdminPhotosEncryptDone(
    Object scanned,
    Object encrypted,
    Object already,
  ) {
    return '看了 $scanned 張，加密了 $encrypted 張，$already 張本來就有加密。';
  }

  @override
  String uiAdminPhotosEncryptPartly(
    Object scanned,
    Object encrypted,
    Object already,
    Object failed,
  ) {
    return '看了 $scanned 張，加密了 $encrypted 張，$already 張本來就有加密，$failed 張沒有成功。沒成功的還是原本的樣子。';
  }

  @override
  String get uiAdminPhotosHowTo =>
      '用下面的指令產生一組金鑰，填進主機的環境變數，再重新啟動。金鑰要另外備份，弄丟就打不開照片。';

  @override
  String get uiAdminPhotosCompressTitle => '壓縮雲端上的照片';

  @override
  String get uiAdminPhotosCompressHint => '把以前的大照片縮小，節省雲端空間。縮小後不能變回原本的清晰度。';

  @override
  String get uiAdminPhotosCompress => '壓縮照片';

  @override
  String get uiAdminPhotosCompressAsk => '壓縮雲端上的照片？';

  @override
  String get uiAdminPhotosCompressWhat => '最長的一邊縮到 1,600 點，再重新存成 JPEG。';

  @override
  String get uiAdminPhotosCompressLoss => '直接蓋掉原本的檔案，不能復原。';

  @override
  String get uiAdminPhotosCompressAll => '所有人放在雲端、還沒壓縮過的照片都會處理。';

  @override
  String uiAdminPhotosCompressDone(
    Object scanned,
    Object done,
    Object skipped,
    Object size,
  ) {
    return '看了 $scanned 張，壓縮了 $done 張，略過 $skipped 張，省下 $size。';
  }

  @override
  String uiAdminPhotosCompressPartly(
    Object scanned,
    Object done,
    Object skipped,
    Object failed,
    Object size,
  ) {
    return '看了 $scanned 張，壓縮了 $done 張，略過 $skipped 張，$failed 張沒有成功，省下 $size。';
  }

  @override
  String get uiAdminBackupAuto => '自動備份';

  @override
  String get uiAdminBackupAutoHint => '用 Restic 定時把資料庫和照片加密，存到 MEGA S4。';

  @override
  String get uiAdminBackupAutoHidden => '自動備份的狀態只有超級管理員看得到。';

  @override
  String get uiAdminBackupAutoOff => '已設定，但沒有打開';

  @override
  String uiAdminBackupFailed(Object time) {
    return '$time 那次備份失敗。';
  }

  @override
  String get uiAdminBackupState => '現在';

  @override
  String uiAdminBackupEvery(Object hours) {
    return '每 $hours 小時一次';
  }

  @override
  String get uiAdminBackupKeep => '保留';

  @override
  String uiAdminBackupKeepValue(Object days, Object count) {
    return '$days 天，至少 $count 份';
  }

  @override
  String get uiAdminBackupSecrets => '備份裡的密鑰';

  @override
  String get uiAdminBackupSealed => '之後的備份會上鎖，要用離線保存的私鑰才打得開';

  @override
  String get uiAdminBackupUnsealed => '不會另外上鎖，知道備份密語就看得到';

  @override
  String get uiAdminBackupManual => '自己下載或上傳';

  @override
  String get uiAdminBackupManualHint => '把整個資料庫加密成一個檔案，自己收好，或上傳到 MEGA S4。';

  @override
  String get uiAdminBackupLastManual => '最近一次';

  @override
  String get uiAdminBackupNeverManual => '沒有紀錄';

  @override
  String get uiAdminBackupByMega => '上傳到 MEGA S4';

  @override
  String get uiAdminBackupByDownload => '下載';

  @override
  String get uiAdminAuditWho => '誰';

  @override
  String get uiAdminAuditKind => '哪一類';

  @override
  String get uiAdminAuditAnyKind => '全部動作';

  @override
  String get uiAdminAuditNone => '沒有符合的操作紀錄';

  @override
  String get uiAdminAuditGone => '已經刪除的使用者';

  @override
  String get uiAdminAuditSystem => '系統';

  @override
  String get uiAdminAuditPages => '換頁';

  @override
  String get uiAdminAuditNewer => '比較新的';

  @override
  String get uiAdminAuditOlder => '比較舊的';

  @override
  String uiAdminAuditPage(Object page, Object pages) {
    return '第 $page 頁，共 $pages 頁';
  }

  @override
  String uiAdminAuditExportAll(Object count) {
    return '匯出全部 $count 筆';
  }

  @override
  String uiAdminAuditExportSome(Object count) {
    return '匯出符合的 $count 筆';
  }

  @override
  String get uiAdminAuditExported => '已下載操作紀錄';

  @override
  String get uiAdminAuditGroupsPeople => '帳號與權限';

  @override
  String get uiAdminAuditGroupsSettings => '設定';

  @override
  String get uiAdminAuditGroupsBackup => '備份與還原';

  @override
  String get uiAdminAuditGroupsSecurity => '金鑰與憑證';

  @override
  String get uiAdminAuditGroupsPurge => '刪除紀錄';

  @override
  String get uiAdminAuditKeep => '保留多久';

  @override
  String get uiAdminAuditKeepHint => '超過時間的紀錄每天會自動清掉。';

  @override
  String get uiAdminAuditKeepFor => '保留時間';

  @override
  String uiAdminAuditDays(Object days) {
    return '$days 天';
  }

  @override
  String get uiAdminAuditForever => '一直保留';

  @override
  String get uiAdminAuditPurge => '清除過期的紀錄';

  @override
  String uiAdminAuditPurgeHint(Object days) {
    return '不等每天的自動清理，現在就刪掉超過 $days 天的。';
  }

  @override
  String get uiAdminAuditPurgeForever => '設定成一直保留，沒有過期的紀錄可以清除。';

  @override
  String get uiAdminAuditPurgeUnsaved => '先把保留時間存好，才能清除。';

  @override
  String get uiAdminAuditPurgeAsk => '清除過期的操作紀錄？';

  @override
  String uiAdminAuditPurgeWhat(Object days) {
    return '刪掉超過 $days 天的操作紀錄。';
  }

  @override
  String get uiAdminAuditPurgeSafe => '保留時間以內的不會動到。';

  @override
  String get uiAdminAuditPurgeTrace => '這次清除也會留下一筆紀錄。';

  @override
  String uiAdminAuditPurged(Object count, Object time) {
    return '已刪除 $count 筆 $time 以前的紀錄。';
  }

  @override
  String uiAdminAuditPurgedNone(Object count) {
    return '已刪除 $count 筆。';
  }

  @override
  String uiAdminAuditPurgeChanged(Object keep) {
    return '保留時間剛剛改成「$keep」，所以還沒有清除。先關掉，看過新的保留時間再決定。';
  }

  @override
  String get uiAdminAuditResultsSuccess => '成功';

  @override
  String get uiAdminAuditResultsFailed => '失敗';

  @override
  String get uiAdminAuditResultsRolledBack => '失敗，已復原';

  @override
  String get uiAdminAuditResultsFailure => '失敗';

  @override
  String get uiAdminAuditResultsCancelled => '已取消';

  @override
  String get uiAdminAuditRolesUser => '一般使用者';

  @override
  String get uiAdminAuditRolesReadonly => '一般管理員';

  @override
  String get uiAdminAuditRolesSuper => '超級管理員';

  @override
  String get uiAdminAuditRolesSuperAdmin => '超級管理員';

  @override
  String get uiAdminAuditRolesAdmin => '管理員';

  @override
  String get uiAdminAuditRolesSystem => '系統';

  @override
  String get uiAdminAuditFieldsPublicRegistration => '開放註冊';

  @override
  String get uiAdminAuditFieldsAllowedRegistrationEmails => '註冊名單';

  @override
  String get uiAdminAuditFieldsAdminIpAllowlist => '管理員位址';

  @override
  String get uiAdminAuditFieldsRouteAuditMode => '稽核模式';

  @override
  String get uiAdminAuditFieldsTransactionPhotoStorage => '照片位置';

  @override
  String get uiAdminAuditFieldsTransactionPhotoMaxBytes => '照片大小';

  @override
  String get uiAdminAuditFieldsStockAutoUpdateEnabled => '股價自動更新';

  @override
  String get uiAdminAuditFieldsStockAutoUpdateIntervalMin => '股價更新間隔';

  @override
  String get uiAdminAuditFieldsExpectedInstanceCount => '副本數';

  @override
  String get uiAdminAuditFieldsBackupConfirmation => '備份確認';

  @override
  String get uiAdminAuditFieldsScheduleSettings => '輪替排程';

  @override
  String get uiAdminAuditFieldsResumed => '恢復';

  @override
  String get uiAdminAuditFieldsPaused => '暫停';

  @override
  String get uiAdminAuditMetaTargetEmail => '對象';

  @override
  String get uiAdminAuditMetaTargetUserId => '對象編號';

  @override
  String get uiAdminAuditMetaWasAdmin => '原本是管理員';

  @override
  String get uiAdminAuditMetaIsAdmin => '現在是管理員';

  @override
  String get uiAdminAuditMetaOldRole => '原本的角色';

  @override
  String get uiAdminAuditMetaNewRole => '新的角色';

  @override
  String get uiAdminAuditMetaChangedFields => '改了';

  @override
  String get uiAdminAuditMetaSetting => '設定';

  @override
  String get uiAdminAuditMetaCertType => '憑證種類';

  @override
  String get uiAdminAuditMetaDeletedCount => '刪除筆數';

  @override
  String get uiAdminAuditMetaRequestedCount => '選了幾筆';

  @override
  String get uiAdminAuditMetaScope => '範圍';

  @override
  String get uiAdminAuditMetaLogId => '紀錄編號';

  @override
  String get uiAdminAuditMetaSelf => '改自己的';

  @override
  String get uiAdminAuditMetaFilename => '檔名';

  @override
  String get uiAdminAuditMetaFormat => '格式';

  @override
  String get uiAdminAuditMetaRows => '筆數';

  @override
  String get uiAdminAuditMetaImported => '匯入';

  @override
  String get uiAdminAuditMetaSkipped => '略過';

  @override
  String get uiAdminAuditMetaErrors => '失敗';

  @override
  String get uiAdminAuditMetaWarnings => '提醒';

  @override
  String get uiAdminAuditMetaByteSize => '位元組';

  @override
  String get uiAdminAuditMetaTransactionSummary => '交易';

  @override
  String get uiAdminAuditMetaMcpCredentialId => '連線編號';

  @override
  String get uiAdminAuditMetaMcpCredentialName => '連線名稱';

  @override
  String get uiAdminAuditMetaRetentionDays => '保留天數';

  @override
  String get uiAdminAuditMetaCutoff => '刪到';

  @override
  String get uiAdminAuditMetaFailureReason => '原因';

  @override
  String get uiAdminAuditMetaFailureStage => '停在';

  @override
  String get uiAdminAuditMetaBeforeRestorePath => '還原前的副本';

  @override
  String get uiAdminAuditMetaBucket => '儲存空間';

  @override
  String get uiAdminAuditMetaObjectKey => '檔案';

  @override
  String get uiAdminAuditMetaEndpoint => '位置';

  @override
  String get uiAdminAuditMetaRegion => '地區';

  @override
  String get uiAdminAuditMetaStorage => '存放';

  @override
  String get uiAdminAuditMetaPurpose => '用途';

  @override
  String get uiAdminAuditMetaRotationId => '輪替編號';

  @override
  String get uiAdminAuditMetaErrorCode => '錯誤代碼';

  @override
  String get uiAdminAuditMetaEnabled => '啟用';

  @override
  String get uiAdminAuditMetaIntervalHours => '每幾小時';

  @override
  String get uiAdminAuditMetaMinimumSnapshots => '最少份數';

  @override
  String get uiAdminAuditMetaDateFrom => '從';

  @override
  String get uiAdminAuditMetaDateTo => '到';

  @override
  String get uiAdminAuditMetaApiTokenName => 'API 金鑰';

  @override
  String get uiAdminAuditMetaApiTokenScopes => '權限';

  @override
  String get uiAdminAuditMetaWebhookUrl => '網址';

  @override
  String get uiAdminAuditMetaWebhookEvents => '事件';

  @override
  String get uiAdminAuditMetaProvider => '服務';

  @override
  String get uiAdminAuditMetaStatus => '狀態';

  @override
  String get uiAdminAuditMetaSource => '來源';

  @override
  String get uiAdminAuditMetaPath => '頁面';

  @override
  String get uiAdminAuditMetaRecoveryCodeCount => '復原碼數';

  @override
  String get uiAdminAuditMetaRemovedPasskeyCount => '移除的 Passkey';

  @override
  String get uiAdminAuditMetaRevokedSessionCount => '登出的裝置';

  @override
  String get uiAdminAuditMetaRevokedApiTokenCount => '撤銷的 API 金鑰';

  @override
  String get uiAdminAuditMetaRevokedAiConnectionCount => '中斷的 AI 工具';

  @override
  String get uiAdminAuditMetaUnlinkedGoogle => '解除 Google';

  @override
  String get uiAdminAuditMetaUnlinkedApple => '解除 Apple';

  @override
  String get uiAdminAuditMetaDisabledWebhookCount => '停用的 Webhook';

  @override
  String get uiAdminAuditMetaRemovedPushSubscriptionCount => '移除的推播';

  @override
  String get uiAdminAuditMetaLedgerName => '帳本';

  @override
  String get uiAdminAuditMetaLedgerId => '帳本編號';

  @override
  String get uiAdminAuditMetaTransactionId => '交易編號';

  @override
  String get uiAdminAuditMetaLinkedTransactionId => '另一邊的交易編號';

  @override
  String get uiAdminAuditMetaAttachmentId => '照片編號';

  @override
  String get uiAdminAuditMetaMimeType => '檔案種類';

  @override
  String get uiAdminAuditMetaRepaymentSummaryId => '還款編號';

  @override
  String get uiAdminAuditMetaApiTokenId => 'API 金鑰編號';

  @override
  String get uiAdminAuditMetaWebhookSubscriptionId => 'Webhook 編號';

  @override
  String get uiAdminAuditMetaWebhookDeliveryId => '通知編號';

  @override
  String get uiAdminAuditMetaWebhookEventType => '通知的事件';

  @override
  String get uiAdminAuditMetaWebhookStatus => '通知結果';

  @override
  String get uiAdminAuditMetaReconciliationSessionId => '對帳編號';

  @override
  String get uiAdminAuditMetaReconciliationProfileId => '對帳設定編號';

  @override
  String get uiAdminAuditMetaSourceFormat => '檔案格式';

  @override
  String get uiAdminAuditMetaSourceKind => '對帳單種類';

  @override
  String get uiAdminAuditMetaStatementTotal => '對帳單筆數';

  @override
  String get uiAdminAuditMetaLedgerTotal => '帳上筆數';

  @override
  String get uiAdminAuditMetaMatched => '對上的筆數';

  @override
  String get uiAdminAuditMetaLedgerOnly => '只在帳上';

  @override
  String get uiAdminAuditMetaStatementOnly => '只在對帳單';

  @override
  String get uiAdminAuditMetaAmountMismatch => '金額不同';

  @override
  String get uiAdminAuditMetaReason => '原因代碼';

  @override
  String get uiAdminAuditMetaFields => '改了哪些欄位';

  @override
  String get uiAdminAuditMetaRunId => '備份編號';

  @override
  String get uiAdminAuditMetaBackupPath => '備份檔位置';

  @override
  String get uiAdminAuditMetaUnknownColumns => '看不懂的欄位';

  @override
  String get uiAdminAuditMetaFilterParams => '篩選條件';

  @override
  String get uiAdminAuditMetaNormalizedPath => '整理後的頁面';

  @override
  String get uiAdminAuditMetaNext => '要去的頁面';

  @override
  String get uiAdminAuditMetaRawUrl => '原本的網址';

  @override
  String get uiAdminAuditMetaPattern => '符合的規則';

  @override
  String get uiAdminAuditActionsExportAccounts => '匯出帳戶';

  @override
  String get uiAdminAuditActionsImportAccounts => '匯入帳戶';

  @override
  String get uiAdminAuditActionsExportCategories => '匯出分類';

  @override
  String get uiAdminAuditActionsImportCategories => '匯入分類';

  @override
  String get uiAdminAuditActionsExportTransactions => '匯出交易';

  @override
  String get uiAdminAuditActionsImportTransactions => '匯入交易';

  @override
  String get uiAdminAuditActionsExportReports => '匯出報表';

  @override
  String get uiAdminAuditActionsExportStockTransactions => '匯出股票交易';

  @override
  String get uiAdminAuditActionsImportStockTransactions => '匯入股票交易';

  @override
  String get uiAdminAuditActionsExportStockDividends => '匯出股利';

  @override
  String get uiAdminAuditActionsImportStockDividends => '匯入股利';

  @override
  String get uiAdminAuditActionsExportStockPerformance => '匯出投資績效';

  @override
  String get uiAdminAuditActionsExportDataBundle => '下載個人完整備份';

  @override
  String get uiAdminAuditActionsRestoreDataBundle => '還原個人完整備份';

  @override
  String get uiAdminAuditActionsDownloadBackup => '下載整站備份';

  @override
  String get uiAdminAuditActionsRestoreBackup => '還原整站備份';

  @override
  String get uiAdminAuditActionsRestoreFailed => '還原整站備份失敗';

  @override
  String get uiAdminAuditActionsMegaS4Backup => '上傳備份到 MEGA S4';

  @override
  String get uiAdminAuditActionsMegaS4ConfigUpdate => '改雲端備份位置';

  @override
  String get uiAdminAuditActionsResticBackupRequested => '開始自動備份';

  @override
  String get uiAdminAuditActionsResticBackupSettingsUpdate => '改自動備份條件';

  @override
  String get uiAdminAuditActionsUserTimezoneUpdate => '改時區';

  @override
  String get uiAdminAuditActionsAdminUserCreate => '新增使用者';

  @override
  String get uiAdminAuditActionsAdminUserRoleChange => '改使用者角色';

  @override
  String get uiAdminAuditActionsAdminUserDelete => '刪除使用者';

  @override
  String get uiAdminAuditActionsAdminUserPasswordReset => '重設密碼';

  @override
  String get uiAdminAuditActionsAdminSystemSettingsUpdate => '改系統設定';

  @override
  String get uiAdminAuditActionsAdminNotificationAiUpdate => '改通知辨識設定';

  @override
  String get uiAdminAuditActionsAdminAuditPurge => '清除操作紀錄';

  @override
  String get uiAdminAuditActionsAdminAuditRetentionUpdate => '改紀錄保留時間';

  @override
  String get uiAdminAuditActionsAdminLoginAuditDelete => '刪除登入紀錄';

  @override
  String get uiAdminAuditActionsAdminLoginAuditBatchDelete => '刪除多筆登入紀錄';

  @override
  String get uiAdminAuditActionsAdminCertDeploy => '更新網站憑證';

  @override
  String get uiAdminAuditActionsAdminCertDelete => '刪除網站憑證';

  @override
  String get uiAdminAuditActionsAdminServerTimeUpdate => '清除校時結果';

  @override
  String get uiAdminAuditActionsAdminKeyringRotationSettingsUpdate => '改金鑰輪替設定';

  @override
  String get uiAdminAuditActionsAdminKeyringRotationPause => '暫停金鑰輪替';

  @override
  String get uiAdminAuditActionsAdminKeyringRotationResume => '恢復金鑰輪替';

  @override
  String get uiAdminAuditActionsKeyringRotationCompleted => '金鑰輪替完成';

  @override
  String get uiAdminAuditActionsKeyringRotationPaused => '金鑰輪替停止';

  @override
  String get uiAdminAuditActionsCompressTransactionPhotos => '壓縮照片';

  @override
  String get uiAdminAuditActionsEncryptTransactionPhotos => '加密照片';

  @override
  String get uiAdminAuditActionsUploadTransactionPhoto => '上傳照片';

  @override
  String get uiAdminAuditActionsDeleteTransactionPhoto => '刪除照片';

  @override
  String get uiAdminAuditActionsReceiptOcr => '辨識收據';

  @override
  String get uiAdminAuditActionsAccountSelfDelete => '刪除自己的帳號';

  @override
  String get uiAdminAuditActionsAccountPasswordChange => '改密碼';

  @override
  String get uiAdminAuditActionsRecoverySessionStart => '開始用復原碼';

  @override
  String get uiAdminAuditActionsRecoveryComplete => '用復原碼救回帳號';

  @override
  String get uiAdminAuditActionsApiTokenCreate => '新增 API 金鑰';

  @override
  String get uiAdminAuditActionsApiTokenRevoke => '撤銷 API 金鑰';

  @override
  String get uiAdminAuditActionsWebhookSubscriptionCreate => '新增 Webhook';

  @override
  String get uiAdminAuditActionsWebhookSubscriptionUpdate => '改 Webhook';

  @override
  String get uiAdminAuditActionsWebhookSubscriptionDelete => '刪除 Webhook';

  @override
  String get uiAdminAuditActionsMcpQuery => 'AI 工具查詢資料';

  @override
  String get uiAdminAuditActionsMcpCreateTransaction => 'AI 工具記一筆';

  @override
  String get uiAdminAuditActionsMcpUpdateTransactionNote => 'AI 工具改備註';

  @override
  String get uiAdminAuditActionsMcpCreateCreditCardRepayment => 'AI 工具記還款';

  @override
  String get uiAdminAuditActionsRestoreAiCreatedTransaction => '復原 AI 記的交易';

  @override
  String get uiAdminAuditActionsRestoreAiModifiedNote => '復原 AI 改的備註';

  @override
  String get uiAdminAuditActionsImportReconciliation => '匯入對帳檔';

  @override
  String get uiAdminAuditActionsDeleteReconciliationProfile => '刪除對帳設定';

  @override
  String get uiAdminAuditActionsRecurringGenerated => '固定收支入帳';

  @override
  String get uiAdminAuditActionsStockRecurringGenerated => '定期定額入帳';

  @override
  String get uiAdminAuditActionsDeniedReadOnly => '唯讀被拒絕';

  @override
  String get uiAdminAuditActionsInvitationAccepted => '接受帳本邀請';

  @override
  String get uiAdminAuditActionsInvitationRevoked => '收回帳本邀請';

  @override
  String get uiAdminAuditActionsLedgerCreated => '建立共用帳本';

  @override
  String get uiAdminAuditActionsLedgerOwnershipTransferred => '移交帳本';

  @override
  String get uiAdminAuditActionsApiTokenUpdate => '改 API 金鑰';

  @override
  String get uiAdminAuditActionsMcpConnectionUpdate => '改 AI 工具連線';

  @override
  String get uiAdminAuditActionsMcpCredentialUpdate => '改 AI 工具憑證';

  @override
  String get uiAdminAuditActionsRecoveryCodesGenerate => '產生復原碼';

  @override
  String get uiAdminAuditActionsRecoveryCodesRegenerate => '換一批復原碼';

  @override
  String get uiAdminAuditActionsSetupChallenge => '開始首次設定';

  @override
  String get uiAdminAuditActionsSetupComplete => '完成首次設定';

  @override
  String get uiAdminAuditActionsLedgerDelete => '刪除共用帳本';

  @override
  String get uiAdminKeysNow => '三把金鑰';

  @override
  String get uiAdminKeysNowHint => '換金鑰不會把人登出，也不會改到帳目。舊的金鑰會留著，以前的備份才打得開。';

  @override
  String get uiAdminKeysOff => '這台伺服器還沒啟用金鑰輪替，現在用的是固定的金鑰。功能都正常，只是不能自動換。';

  @override
  String get uiAdminKeysHowTo =>
      '要先備份，再照說明文件的順序設定，順序錯了會讀不到資料。文件在 docs/key-rotation-runbooks.md。';

  @override
  String get uiAdminKeysPurposeJwt => '登入';

  @override
  String get uiAdminKeysPurposeApiToken => 'API 金鑰與 Webhook';

  @override
  String get uiAdminKeysPurposePhoto => '照片';

  @override
  String get uiAdminKeysAboutJwt => '證明這個人已經登入。';

  @override
  String get uiAdminKeysAboutApiToken => '保護每個人建立的 API 金鑰與 Webhook。';

  @override
  String get uiAdminKeysAboutPhoto => '保護每張照片的加密金鑰。';

  @override
  String uiAdminKeysPlan(Object days, Object date) {
    return '每 $days 天自動換，下次是 $date';
  }

  @override
  String uiAdminKeysPlanPaused(Object days) {
    return '每 $days 天自動換，已暫停';
  }

  @override
  String get uiAdminKeysNoPlan => '沒有自動換';

  @override
  String uiAdminKeysCurrent(Object kid, Object date) {
    return '現在用的是 $kid，$date 建立';
  }

  @override
  String get uiAdminKeysNoKey => '還沒有金鑰';

  @override
  String uiAdminKeysSteps(Object name) {
    return '「$name」輪替的進度';
  }

  @override
  String get uiAdminKeysStepDone => '，已完成';

  @override
  String get uiAdminKeysStepMade => '備好新金鑰';

  @override
  String get uiAdminKeysStepChecked => '確認讀得到';

  @override
  String get uiAdminKeysStepReencrypt => '換上並重新加密';

  @override
  String get uiAdminKeysStepFinish => '完成';

  @override
  String uiAdminKeysWaiting(Object ready, Object expected) {
    return '等每一台伺服器確認讀得到新金鑰，$ready/$expected 台好了。全部通過以前，用的還是舊金鑰。';
  }

  @override
  String uiAdminKeysWorking(Object count) {
    return '已經重新加密 $count 筆，會自己做完。';
  }

  @override
  String uiAdminKeysStopped(Object count, Object time) {
    return '停在這一步，已經重新加密 $count 筆。$time 之後沒有再動。';
  }

  @override
  String get uiAdminKeysStoppedEarly => '停在這一步，還沒有換，用的還是舊金鑰。';

  @override
  String uiAdminKeysReadyFailed(Object count) {
    return '$count 台讀不到。';
  }

  @override
  String uiAdminKeysResumed(Object name) {
    return '「$name」已恢復';
  }

  @override
  String uiAdminKeysPausedDone(Object name) {
    return '「$name」已暫停';
  }

  @override
  String uiAdminKeysPauseAsk(Object name) {
    return '暫停「$name」的輪替？';
  }

  @override
  String get uiAdminKeysPauseHint => '隨時可以再恢復。';

  @override
  String get uiAdminKeysPauseBatch => '正在處理的這一批會做完，然後停在這一步。';

  @override
  String get uiAdminKeysPausePlan => '時間到了也不會開始，等你按「恢復」。';

  @override
  String get uiAdminKeysPauseSafe => '暫停期間，新舊金鑰都讀得到，登入和資料不受影響。';

  @override
  String get uiAdminKeysReplicas => '執行中的伺服器';

  @override
  String get uiAdminKeysReplicasHint => '同時執行好幾台時，要每一台都讀得到新金鑰才會換。';

  @override
  String get uiAdminKeysOnline => '在線';

  @override
  String uiAdminKeysOnlineOf(Object online, Object expected) {
    return '$online 台，應該有 $expected 台';
  }

  @override
  String uiAdminKeysFew(Object online, Object expected) {
    return '只看到 $online 台，設定是 $expected 台。到齊以前不會換金鑰。';
  }

  @override
  String uiAdminKeysReplica(Object id) {
    return '伺服器 $id';
  }

  @override
  String get uiAdminKeysReady => '正常';

  @override
  String get uiAdminKeysNotReady => '讀不到金鑰';

  @override
  String get uiAdminKeysLost => '沒有回應';

  @override
  String uiAdminKeysSeen(Object time) {
    return '$time 回報';
  }

  @override
  String get uiAdminKeysBackup => '備份確認';

  @override
  String uiAdminKeysBackupDone(Object time) {
    return '管理員 $time 確認過備份可以用';
  }

  @override
  String get uiAdminKeysBackupNot => '還沒有人確認過';

  @override
  String get uiAdminKeysSettings => '自動輪替設定';

  @override
  String get uiAdminKeysSettingsHint => '時間到了會自己開始，做完再排下一次。';

  @override
  String get uiAdminKeysSettingsOff => '啟用金鑰輪替以後，才能在這裡設定。';

  @override
  String uiAdminKeysAuto(Object name) {
    return '自動換「$name」';
  }

  @override
  String uiAdminKeysDays(Object name) {
    return '「$name」多久換一次';
  }

  @override
  String get uiAdminKeysDay => '天';

  @override
  String get uiAdminKeysWrongDays => '填 1 到 3650 的整數。';

  @override
  String get uiAdminKeysExpected => '應該有幾台伺服器';

  @override
  String get uiAdminKeysExpectedHint => '會處理使用者請求的都要算。沒有到齊就不會換。';

  @override
  String get uiAdminKeysWrongInstances => '填 1 到 100 的整數。';

  @override
  String get uiAdminKeysConfirmBackup => '我確認資料庫備份已經設定好，而且試過可以還原';

  @override
  String get uiAdminKeysConfirmBackupHint => '系統不會替你檢查外面的備份。換金鑰途中出事時，只能靠備份救回來。';

  @override
  String get uiAdminKeysOpenAsk => '打開自動輪替？';

  @override
  String get uiAdminKeysOpenHint => '時間到了會自己開始，不會再問一次。';

  @override
  String get uiAdminKeysOpenGo => '打開';

  @override
  String uiAdminKeysOpenItem(Object name, Object days) {
    return '$name：每 $days 天';
  }

  @override
  String get uiAdminKeysOpenWait => '每一台伺服器都讀得到新金鑰以後才會換。';

  @override
  String get uiAdminKeysOpenRewrite => '換上之後，會分批把舊資料用新金鑰重新加密。中途可以暫停。';

  @override
  String get uiAdminKeysOpenKeep => '舊的金鑰會留著，以前的備份才打得開。';

  @override
  String uiAdminKeysCodesOther(Object code) {
    return '沒有做完，代碼 $code。';
  }

  @override
  String get uiAdminKeysCodesKEYRINGCONFIGURATIONFAILED =>
      '金鑰的設定有問題，檢查主機上的金鑰設定。';

  @override
  String get uiAdminKeysCodesKEYRINGCHECKFAILED => '檢查金鑰時出錯，可能是資料庫暫時沒有回應。';

  @override
  String get uiAdminKeysCodesKEYRINGDISABLED => '金鑰輪替還沒啟用，不能打開自動輪替。';

  @override
  String get uiAdminKeysCodesBACKUPNOTCONFIRMED => '先勾選確認備份，才能打開自動輪替。';

  @override
  String get uiAdminKeysCodesACTIVEKEYMISSING => '還沒有可以用的金鑰，不能開始換。';

  @override
  String get uiAdminKeysCodesSCHEDULENOTFOUND => '還沒有這個排程，先把設定存好。';

  @override
  String get uiAdminKeysCodesINVALIDINSTANCECOUNT => '伺服器台數要是 1 到 100。';

  @override
  String get uiAdminKeysCodesINVALIDROTATIONSETTINGS => '設定的內容不對，重新整理後再試。';

  @override
  String get uiAdminKeysCodesROTATIONBUSY => '另一台伺服器正在處理，等一下再試。';

  @override
  String get uiAdminKeysCodesROTATIONINPROGRESS => '上一次還沒換完。';

  @override
  String get uiAdminKeysCodesROTATIONBATCHFAILED =>
      '重新加密到一半出錯。已經做完的不受影響，按「恢復」會接著做。';

  @override
  String get uiAdminKeysCodesROTATIONRUNFAILED => '這次沒有開始成功，會自己再試。';

  @override
  String get uiAdminKeysCodesRETRYLIMITEXCEEDED =>
      '試了好幾次都沒有成功，已經停下來。查出原因後按「恢復」。';

  @override
  String get uiAdminKeysCodesREPLICAREADINESSFAILED =>
      '有伺服器讀不到新金鑰，所以沒有換。檢查那一台的金鑰設定。';

  @override
  String get uiAdminKeysCodesREPLICAREADINESSINCOMPLETE =>
      '伺服器沒有到齊，所以沒有換。確認台數設定對不對。';

  @override
  String get uiAdminKeysCodesPENDINGKEYSELFTESTFAILED => '新金鑰沒有通過測試，所以沒有換。';

  @override
  String get uiAdminKeysCodesNODESTILLRUNNING => '還有舊版的伺服器在執行，全部更新後才能換。';

  @override
  String get uiAdminKeysCodesDATABASEUNAVAILABLE => '資料庫暫時沒有回應。';

  @override
  String get uiAdminCertsSite => '網站憑證與私鑰';

  @override
  String get uiAdminCertsSiteHint => '讓 Cloudflare 到這台主機的連線也加密。';

  @override
  String get uiAdminCertsCert => '憑證';

  @override
  String get uiAdminCertsKey => '私鑰';

  @override
  String get uiAdminCertsKeyHint => '只送出這一次，之後不會顯示。只換憑證時留空，會和現在的私鑰核對。';

  @override
  String get uiAdminCertsCa => 'Cloudflare 的根憑證';

  @override
  String get uiAdminCertsCaHint => '用來確認連進來的真的是 Cloudflare。';

  @override
  String uiAdminCertsRange(Object from, Object to) {
    return '$from 到 $to';
  }

  @override
  String get uiAdminCertsPaste => '貼上新的憑證或私鑰';

  @override
  String get uiAdminCertsPasteCa => '貼上根憑證';

  @override
  String get uiAdminCertsDeploy => '換上';

  @override
  String get uiAdminCertsDeployed => '已經換上新的憑證。';

  @override
  String get uiAdminCertsCaDeployed => '已經換上新的根憑證。';

  @override
  String get uiAdminCertsRestart => '重新啟動伺服器後才會生效。';

  @override
  String get uiAdminCertsRemoveCert => '刪除憑證';

  @override
  String get uiAdminCertsRemoveKey => '刪除私鑰';

  @override
  String get uiAdminCertsRemoveCa => '刪除根憑證';

  @override
  String get uiAdminCertsRemoveCertHint => '只刪憑證，私鑰留著。';

  @override
  String get uiAdminCertsRemoveKeyHint => '只刪私鑰。沒有另外留一份的話，拿不回來。';

  @override
  String get uiAdminCertsRemoveCaHint => '只刪根憑證，網站憑證和私鑰留著。';

  @override
  String get uiAdminCertsNoKeyBack => '這裡不能把私鑰顯示或下載出來，刪除後不能復原。';

  @override
  String get uiAdminCertsCanPaste => '手上有原本的檔案，就可以再貼回來。';

  @override
  String get uiAdminCertsWord => '刪除私鑰';

  @override
  String get uiAdminCertsOthers => '其他的檔案不受影響。';

  @override
  String get uiAdminCertsAskCert => '刪除網站憑證？';

  @override
  String get uiAdminCertsAskKey => '刪除私鑰？';

  @override
  String get uiAdminCertsAskCa => '刪除根憑證？';

  @override
  String get uiAdminCertsEffectCert => '重新啟動後，Cloudflare 可能連不到這個網站。';

  @override
  String get uiAdminCertsEffectKey => '重新啟動後，網站可能打不開，要換上新的憑證和私鑰才會恢復。';

  @override
  String get uiAdminCertsEffectCa => '重新啟動後，不會再確認連進來的是不是 Cloudflare。';

  @override
  String get uiAdminCertsGoneCert => '已刪除網站憑證，私鑰還在。';

  @override
  String get uiAdminCertsGoneKey => '已刪除私鑰，憑證還在。';

  @override
  String get uiAdminCertsGoneCa => '已刪除根憑證。';

  @override
  String get uiAdminClockTitle => '時鐘';

  @override
  String get uiAdminClockHint => '和標準時間比對只會量出差多少，不會改主機的時鐘，也不會動到帳目。';

  @override
  String uiAdminClockOff(Object gap) {
    return '伺服器和這台裝置差 $gap。先和標準時間比對，看是哪一邊不準。';
  }

  @override
  String get uiAdminClockOffset => '上次比對時，伺服器的時鐘不準，要到主機上校時。';

  @override
  String get uiAdminClockNow => '伺服器時間';

  @override
  String get uiAdminClockDevice => '和這台裝置比';

  @override
  String uiAdminClockAhead(Object gap) {
    return '伺服器快 $gap';
  }

  @override
  String uiAdminClockBehind(Object gap) {
    return '伺服器慢 $gap';
  }

  @override
  String get uiAdminClockStandard => '和標準時間比';

  @override
  String get uiAdminClockNever => '還沒比過，或沒有誤差';

  @override
  String get uiAdminClockExact => '差不到 1 秒';

  @override
  String uiAdminClockSlow(Object gap) {
    return '伺服器慢 $gap';
  }

  @override
  String uiAdminClockFast(Object gap) {
    return '伺服器快 $gap';
  }

  @override
  String get uiAdminClockZone => '主機的時區';

  @override
  String get uiAdminClockUp => '已經執行';

  @override
  String get uiAdminClockCompare => '和標準時間比對';

  @override
  String get uiAdminClockClear => '清除比對結果';

  @override
  String get uiAdminClockCleared => '已清除比對結果';

  @override
  String uiAdminClockResult(Object host, Object result) {
    return '問過 $host：$result。';
  }

  @override
  String get uiAdminClockFix => '時鐘不準怎麼辦';

  @override
  String get uiAdminClockHowTo =>
      '到主機上打開自動校時。Linux 執行 timedatectl set-ntp true，Windows 在「日期和時間」打開自動設定時間。容器用的是主機的時鐘，不用另外設定。';

  @override
  String uiOutsideCreditsCounts(Object total, Object kinds, Object marked) {
    return '共 $total 項：$kinds。其中 $marked 項需要標示來源。';
  }

  @override
  String uiOutsideCreditsKind(Object name, Object count) {
    return '$name $count';
  }

  @override
  String get uiOutsideCreditsWhen => '什麼時候會送出什麼';

  @override
  String get uiOutsideCreditsList => '全部的服務';

  @override
  String uiAppAboutSite(Object name) {
    return '$name 的官方網站（打開瀏覽器）';
  }

  @override
  String uiAppAboutMailCopied(Object mail) {
    return '手機沒有可以寄信的 App，已經複製 $mail';
  }

  @override
  String get uiShellNavHome => '首頁';

  @override
  String get uiShellNavTransactions => '交易';

  @override
  String get uiShellNavAccounts => '帳戶';

  @override
  String get uiShellNavInvest => '投資';

  @override
  String get uiShellNavPlanning => '規劃';

  @override
  String get uiShellNavAnalysis => '分析';

  @override
  String get uiShellNavSettings => '設定';

  @override
  String get uiShellTabsList => '明細';

  @override
  String get uiShellTabsHoldings => '持股';

  @override
  String get uiShellTabsTrades => '交易';

  @override
  String get uiShellTabsDividends => '股利';

  @override
  String get uiShellTabsRealized => '損益';

  @override
  String get uiShellTabsPerformance => '績效';

  @override
  String get uiShellTabsPlans => '定期定額';

  @override
  String get uiShellTabsBudget => '預算';

  @override
  String get uiShellTabsGoals => '目標與貸款';

  @override
  String get uiShellTabsRecurring => '固定收支';

  @override
  String get uiShellTabsReports => '報表';

  @override
  String get uiShellTabsYearly => '年度月表';

  @override
  String get uiShellTabsLedgers => '帳本與成員';

  @override
  String get uiShellTabsCategories => '分類';

  @override
  String get uiShellTabsTags => '標籤';

  @override
  String get uiShellTabsAi => 'AI 工具';

  @override
  String get uiShellTabsApi => 'API 與 Webhook';

  @override
  String get uiShellTabsTransfer => '匯入匯出';

  @override
  String get uiShellTabsAdmin => '管理後台';

  @override
  String get uiShellReadOnly => '唯讀';

  @override
  String get uiShellToPersonal => '換到個人帳本';

  @override
  String get uiShellThemeTitle => '外觀';

  @override
  String get uiShellThemeLight => '淺色';

  @override
  String get uiShellThemeDark => '深色';

  @override
  String get uiShellThemeSystem => '跟隨系統';

  @override
  String uiShellMonthLabel(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String get uiShellMonthCurrent => '回到本月';

  @override
  String get uiShellTodoEmpty => '沒有要處理的事';

  @override
  String uiShellTodoInvoices(Object count) {
    return '$count 張發票待確認';
  }

  @override
  String uiShellTodoRecurring(Object count) {
    return '$count 筆固定收支需要處理';
  }

  @override
  String uiShellTodoShortfall(Object date) {
    return '$date 帳戶餘額可能不夠';
  }

  @override
  String get uiShellUnsentDescription => '這些只存在這台裝置，還沒有記到帳本。';

  @override
  String get uiShellUnsentNoReason => '伺服器沒有說明原因。';

  @override
  String get uiShellUnsentTrying => '正在送出…';

  @override
  String get uiShellUnsentRetryAll => '全部再試一次';

  @override
  String get uiShellUnsentDeleteTitle => '刪除這一筆？';

  @override
  String get uiShellUnsentDeleteBody => '它只存在這台裝置，刪除後不能復原。';

  @override
  String get uiShellUnsentDeleted => '已刪除，沒有記到帳本';

  @override
  String get uiShellMoreAbout => '關於';

  @override
  String get uiShellMoreCredits => '資料來源與授權';

  @override
  String get uiShellMorePrivacy => '隱私權政策';

  @override
  String get uiShellMoreTerms => '服務條款';

  @override
  String get featuresCalendarTitle => '行事曆';

  @override
  String get featuresCalendarMonth => '月';

  @override
  String get featuresCalendarWeek => '週';

  @override
  String get featuresCalendarToday => '今天';

  @override
  String get featuresCalendarViewMode => '行事曆檢視模式';

  @override
  String featuresCalendarDividendCount(Object count) {
    return '$count 筆股利';
  }

  @override
  String get featuresCalendarDividend => '股利';

  @override
  String get uiCalendarThisMonth => '本月';

  @override
  String get uiCalendarThisWeek => '本週';

  @override
  String get uiCalendarPreviousMonth => '上個月';

  @override
  String get uiCalendarPreviousWeek => '上一週';

  @override
  String get uiCalendarNextMonth => '下個月';

  @override
  String get uiCalendarNextWeek => '下一週';

  @override
  String get uiCalendarSpent => '花了';

  @override
  String get uiCalendarEarned => '，收入';

  @override
  String uiCalendarNothing(Object name) {
    return '$name還沒有收支';
  }

  @override
  String get uiCalendarPlanned => '，預計';

  @override
  String uiCalendarForeign(Object count) {
    return '（外幣 $count 筆另計）';
  }

  @override
  String uiCalendarAheadExpense(Object count) {
    return '接下來還有 $count 筆支出';
  }

  @override
  String uiCalendarAheadIncome(Object count) {
    return '還有 $count 筆收入';
  }

  @override
  String uiCalendarFutureExpense(Object count) {
    return '已經排了 $count 筆支出';
  }

  @override
  String uiCalendarFutureIncome(Object count) {
    return '$count 筆收入';
  }

  @override
  String get uiCalendarNothingAhead => '還沒有排好的收支';

  @override
  String uiCalendarDue(Object count) {
    return '$count 筆固定收支到期了，還沒入帳';
  }

  @override
  String uiCalendarPlannedCount(Object count) {
    return '預計 $count 筆固定收支';
  }

  @override
  String uiCalendarDueCount(Object count) {
    return '$count 筆固定收支還沒入帳';
  }

  @override
  String get uiCalendarNoEvents => '沒有項目';

  @override
  String uiCalendarAndMore(Object count) {
    return '等 $count 筆';
  }

  @override
  String get uiCalendarLegendPlanned => '固定收支（預計）';

  @override
  String get uiCalendarPlannedTag => '預計';

  @override
  String get uiCalendarDueTag => '還沒入帳';

  @override
  String get uiCalendarAddHere => '記在這天';

  @override
  String get uiCalendarSeeDay => '看這天的交易';

  @override
  String uiCalendarShares(Object count) {
    return '$count 股';
  }

  @override
  String get uiCalendarTransferIn => '轉入';

  @override
  String get uiCalendarTransferOut => '轉出';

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
  String get settingsApiIntegrationScopePlanningRead => '查詢預算、目標與貸款';

  @override
  String get settingsApiIntegrationScopePlanningWrite => '新增、修改與刪除預算、目標與貸款';

  @override
  String get settingsApiIntegrationScopeActivityRead => '查詢轉帳、信用卡還款、帳戶活動與標籤統計';

  @override
  String get settingsApiIntegrationScopeActivityWrite => '維護轉帳、交易、信用卡還款與分類排序';

  @override
  String get settingsApiIntegrationScopeRecurringWrite => '維護與切換固定收支';

  @override
  String get settingsApiIntegrationScopeInvestmentsRead => '查詢持股、買賣、股利、績效與定期定額';

  @override
  String get settingsApiIntegrationScopeInvestmentsWrite =>
      '維護股票、交易、股利、費率與定期定額（可連動現金）';

  @override
  String get settingsApiIntegrationScopeReportsRead => '查詢首頁、資產淨值、綜合報表與行事曆';

  @override
  String get settingsApiIntegrationScopeRatesRead => '查詢帳本匯率';

  @override
  String get settingsApiIntegrationScopeRatesWrite => '修改及刪除單一幣別匯率';

  @override
  String get settingsApiIntegrationScopeReconciliationRead => '查詢銀行對帳紀錄與格式';

  @override
  String get settingsApiIntegrationScopeReconciliationWrite => '匯入對帳單、管理對帳格式';

  @override
  String get settingsApiIntegrationScopeBatchWrite => '批次修改、刪除與匯入（需搭配各領域權限）';

  @override
  String get settingsApiIntegrationScopeFilesRead => '讀取交易照片與附件';

  @override
  String get settingsApiIntegrationScopeFilesWrite => '上傳或刪除交易附件';

  @override
  String get settingsApiIntegrationScopeExportRead => '匯出帳本檔案（需搭配各領域權限）';

  @override
  String get settingsApiIntegrationScopeReceiptsRecognize =>
      '送收據影像給已設定的辨識服務（可能產生費用）';

  @override
  String get settingsApiIntegrationEventCreated => '交易新增';

  @override
  String get settingsApiIntegrationEventUpdated => '交易修改';

  @override
  String get settingsApiIntegrationEventDeleted => '交易刪除';

  @override
  String get uiLedgersList => '我的帳本';

  @override
  String get uiLedgersActive => '現在用這本';

  @override
  String uiLedgersPeople(Object count) {
    return '$count 個人';
  }

  @override
  String get uiLedgersOnlyYou => '只有你';

  @override
  String get uiLedgersCreate => '建立共用帳本';

  @override
  String get uiLedgersCreateHint => '會先放好常用分類和「現金」帳戶。你個人帳本裡的帳不會搬過去。';

  @override
  String get uiLedgersCreateName => '帳本名稱';

  @override
  String get uiLedgersCreateNeeded => '請寫一個名稱。';

  @override
  String get uiLedgersCreateButton => '建立帳本';

  @override
  String get uiLedgersCreateUnsure => '沒收到回應，不確定有沒有建立。清單裡有它就是好了，沒有再按一次。';

  @override
  String get uiLedgersUse => '改用這本記帳';

  @override
  String get uiLedgersRoleOwner => '擁有者';

  @override
  String get uiLedgersRoleEditor => '可編輯';

  @override
  String get uiLedgersRoleViewer => '只能看';

  @override
  String get uiLedgersYouOwner => '你是擁有者：可以記帳、修改，也能邀請和移除成員。';

  @override
  String get uiLedgersYouEditor => '你可以記帳和修改，不能邀請或移除成員。';

  @override
  String get uiLedgersYouViewer => '你只能看，不能新增或修改。';

  @override
  String get uiLedgersDoesOwner => '可以記帳、修改、管理成員';

  @override
  String get uiLedgersDoesEditor => '可以記帳和修改';

  @override
  String get uiLedgersDoesViewer => '只能看，不能改';

  @override
  String get uiLedgersPersonalBody => '個人帳本不能和別人共用。想和家人一起記帳，建立一本共用帳本，再邀請對方。';

  @override
  String get uiLedgersMembers => '成員';

  @override
  String get uiLedgersMembersUnread => '讀不到成員';

  @override
  String get uiLedgersInvite => '邀請成員';

  @override
  String get uiLedgersInviteBody =>
      '對方會收到一封信。用這個信箱登入 AssetPilot，也會直接看到邀請。七天內有效。';

  @override
  String get uiLedgersInviteEmail => '對方的電子郵件';

  @override
  String get uiLedgersInviteNeeded => '請寫對方的信箱，例如 name@example.com。';

  @override
  String get uiLedgersInviteRole => '對方能做什麼';

  @override
  String get uiLedgersInviteSend => '寄出邀請';

  @override
  String uiLedgersInviteSent(Object email) {
    return '邀請寄給 $email 了';
  }

  @override
  String get uiLedgersInviteUnsure => '沒收到回應，不確定有沒有邀請成功。「等對方加入」裡有這個信箱，就是好了。';

  @override
  String get uiLedgersInviteMailDown => '邀請信寄不出去，對方沒有收到。可能是這個網站還沒有設定寄信，請找管理員。';

  @override
  String get uiLedgersCanSee => '加入後，對方看得到這本帳全部的內容，包含以前記的。';

  @override
  String get uiLedgersPending => '等對方加入';

  @override
  String get uiLedgersPendingHint => '過期、對方沒有加入的，會在這裡留 30 天。';

  @override
  String get uiLedgersPendingNone => '沒有等待中的邀請';

  @override
  String get uiLedgersPendingUnread => '讀不到邀請';

  @override
  String uiLedgersExpires(Object role, Object when) {
    return '$role・$when 到期';
  }

  @override
  String get uiLedgersRevoke => '收回';

  @override
  String uiLedgersRevokeName(Object email) {
    return '收回給 $email 的邀請';
  }

  @override
  String get uiLedgersRevokeTitle => '收回這個邀請？';

  @override
  String get uiLedgersRevokeEffect => '信裡的連結馬上失效，對方不能用它加入';

  @override
  String get uiLedgersRevokeAgain => '想再邀請，重新寄一次就好';

  @override
  String get uiLedgersRevoked => '邀請收回了';

  @override
  String get uiLedgersSaveRole => '存好權限';

  @override
  String uiLedgersRoleSaved(Object name, Object role) {
    return '「$name」改成$role了';
  }

  @override
  String get uiLedgersHand => '把帳本交給這個人';

  @override
  String uiLedgersHandTitle(Object name) {
    return '把帳本交給「$name」？';
  }

  @override
  String get uiLedgersHandThem => '對方會變成擁有者，可以邀請和移除成員，包含你';

  @override
  String get uiLedgersHandYou => '你會變成「可編輯」，只有對方能再交還給你';

  @override
  String get uiLedgersHandKeep => '帳目不會變';

  @override
  String get uiLedgersHandAction => '交給這個人';

  @override
  String uiLedgersHanded(Object name) {
    return '「$name」現在是擁有者';
  }

  @override
  String get uiLedgersRemove => '移除';

  @override
  String uiLedgersRemoveTitle(Object name) {
    return '移除「$name」？';
  }

  @override
  String get uiLedgersRemoveNow => '對方馬上看不到這本帳';

  @override
  String get uiLedgersRemoveKeep => '對方記過的帳會留在這本帳裡，不會消失';

  @override
  String get uiLedgersRemoveAgain => '想再加入，要重新邀請';

  @override
  String uiLedgersRemoved(Object name) {
    return '已移除「$name」';
  }

  @override
  String get uiLedgersLeaveTitle => '離開這本帳';

  @override
  String get uiLedgersLeaveHint => '你記過的帳會留給其他成員。';

  @override
  String get uiLedgersLeave => '離開帳本';

  @override
  String uiLedgersLeaveAsk(Object name) {
    return '離開「$name」？';
  }

  @override
  String get uiLedgersLeaveNow => '你馬上看不到這本帳，也不能再記帳';

  @override
  String get uiLedgersLeaveKeep => '你記過的帳會留在裡面，其他成員照樣看得到';

  @override
  String get uiLedgersLeaveAgain => '想再加入，要由擁有者重新邀請';

  @override
  String get uiLedgersLeaveBack => '接下來會換回你的個人帳本';

  @override
  String uiLedgersLeft(Object name) {
    return '你離開「$name」了';
  }

  @override
  String get uiLedgersLog => '操作紀錄';

  @override
  String uiLedgersLogHint(Object count) {
    return '最近 $count 筆，只有擁有者看得到。';
  }

  @override
  String get uiLedgersLogNone => '還沒有紀錄';

  @override
  String get uiLedgersLogUnread => '讀不到操作紀錄';

  @override
  String get uiLedgersLogFailed => '沒有成功';

  @override
  String get uiLedgersLogDenied => '沒有權限，已擋下';

  @override
  String get uiLedgersLogSomeone => '一位成員';

  @override
  String get uiLedgersActCreated => '建立了帳本';

  @override
  String uiLedgersActInvited(Object email, Object role) {
    return '邀請 $email（$role）';
  }

  @override
  String uiLedgersActRoleChanged(Object name, Object role) {
    return '把「$name」改成$role';
  }

  @override
  String uiLedgersActRemoved(Object name) {
    return '移除「$name」';
  }

  @override
  String get uiLedgersActLeft => '離開帳本';

  @override
  String uiLedgersActHanded(Object name) {
    return '把帳本交給「$name」';
  }

  @override
  String get uiLedgersActRevoked => '收回一個邀請';

  @override
  String get uiLedgersActAccepted => '接受邀請，加入帳本';

  @override
  String get uiLedgersActRecurring => '自動記下固定收支';

  @override
  String get uiLedgersActStockRecurring => '自動記下定期定額';

  @override
  String uiLedgersActAdd(Object what) {
    return '新增$what';
  }

  @override
  String uiLedgersActEdit(Object what) {
    return '修改$what';
  }

  @override
  String uiLedgersActDelete(Object what) {
    return '刪除$what';
  }

  @override
  String uiLedgersActTool(Object what) {
    return '用 AI 工具改了$what';
  }

  @override
  String get uiLedgersWhatTransactions => '交易';

  @override
  String get uiLedgersWhatAccounts => '帳戶';

  @override
  String get uiLedgersWhatCategories => '分類';

  @override
  String get uiLedgersWhatTags => '標籤';

  @override
  String get uiLedgersWhatBudgets => '預算';

  @override
  String get uiLedgersWhatGoals => '目標';

  @override
  String get uiLedgersWhatRecurring => '固定收支';

  @override
  String get uiLedgersWhatStocks => '股票';

  @override
  String get uiLedgersWhatOther => '資料';

  @override
  String get uiLedgersJoinTitle => '有人邀請你一起記帳';

  @override
  String get uiLedgersJoinBody => '加入後，你看得到那本帳的內容。你的個人帳本還是只有你看得到。';

  @override
  String get uiLedgersJoinAccept => '加入帳本';

  @override
  String get uiLedgersJoinGoneTitle => '這個邀請不能用了';

  @override
  String get uiLedgersJoinGone => '可能已經過期、被收回，或是用過了。請對方再寄一次邀請。';

  @override
  String get uiLedgersJoinWrongTitle => '這封邀請是寄給別的信箱';

  @override
  String uiLedgersJoinWrong(Object to, Object email) {
    return '邀請寄給 $to，你現在用 $email 登入。換成那個信箱登入，邀請會自己出現。';
  }

  @override
  String get uiLedgersJoinAlreadyTitle => '你已經在這本帳裡';

  @override
  String get uiLedgersJoinAlready => '不用再加入，直接打開就能用。';

  @override
  String get uiLedgersJoinUnsure => '沒收到回應，不確定有沒有加入。再按一次就好，不會重複加入。';

  @override
  String get uiLedgersJoinClose => '知道了';

  @override
  String get uiLedgersUseView => '改看這本';

  @override
  String get uiLedgersHandHint => '你會變成「可編輯」，由對方管理成員。';

  @override
  String get uiLedgersLeaveHintView => '離開後就看不到這本帳了。';

  @override
  String get uiLedgersLeaveNowView => '你馬上看不到這本帳';

  @override
  String get uiLedgersLeaveUnsure => '沒收到回應，不確定離開了沒有。清單裡沒有這本帳了，就是已經離開。';

  @override
  String get ledgerPersonal => '個人帳本';

  @override
  String get ledgerOwner => '擁有者';

  @override
  String get ledgerEditor => '編輯者';

  @override
  String get ledgerViewer => '檢視者（唯讀）';

  @override
  String get ledgerSwitchTitle => '切換帳本';

  @override
  String get ledgerReadOnlyNotice => '此帳本為唯讀，你只能檢視資料。';

  @override
  String get ledgerNoLedger => '找不到可存取的帳本。';

  @override
  String get uiReconcileViewerTitle => '你在這本帳本只能查看';

  @override
  String get uiReconcileViewerHint => '以前的對帳結果都可以打開看。要對新的一期，請帳本的擁有者匯入明細。';

  @override
  String get uiReconcileImportTitle => '對一份新的明細';

  @override
  String get uiReconcileImportHint => '從網路銀行下載明細，選好檔案和帳戶，就會列出帳上和銀行差在哪裡。';

  @override
  String get uiReconcileImportFile => '銀行明細檔案';

  @override
  String get uiReconcileImportChoose => '選擇檔案';

  @override
  String get uiReconcileImportChange => '換一個';

  @override
  String get uiReconcileImportAccount => '是哪個帳戶的明細';

  @override
  String get uiReconcileImportAllAccounts => '全部帳戶一起比';

  @override
  String get uiReconcileImportAllHint => '其他帳戶的交易也會列成差異，只有一個檔案包含所有帳戶時才適合。';

  @override
  String get uiReconcileImportForeignHint => '外幣帳戶會用換算後的台幣金額比對，明細寫的是外幣時會對不上。';

  @override
  String get uiReconcileImportAccountsFailed => '帳戶清單讀不到，所以還不能開始比對。';

  @override
  String get uiReconcileImportNeedFile => '先選擇銀行明細檔案。';

  @override
  String get uiReconcileImportNeedAccount => '選擇這份明細是哪個帳戶的。';

  @override
  String get uiReconcileImportTooLarge => '這個檔案超過 10 MB。下載短一點的期間再試一次。';

  @override
  String uiReconcileImportTooMany(Object count, Object max) {
    return '這份明細有 $count 筆，一次最多比對 $max 筆。回網路銀行分段下載，例如一次下載一個月，再分次比對。';
  }

  @override
  String uiReconcileImportTooBig(Object size, Object max) {
    return '這份明細送出時有 $size MB，一次最多 $max MB。中文在送出時會比原本的檔案大。回網路銀行分段下載，例如一次下載一個月，再分次比對。';
  }

  @override
  String get uiReconcileImportUnreadable => '這個檔案讀不到。確認檔案還在原本的位置，再選一次。';

  @override
  String get uiReconcileImportEmptyFile => '這個檔案是空的。回網路銀行重新下載一次。';

  @override
  String get uiReconcileImportOfx => '這種檔案的格式是固定的，不必設定欄位。';

  @override
  String get uiReconcileImportCompare => '開始比對';

  @override
  String get uiReconcileImportWorking => '正在比對…可以離開這一頁，結果會留在下面的歷次對帳。';

  @override
  String get uiReconcileImportSafe => '只會比對，不會改動你的帳。';

  @override
  String get uiReconcileImportOffline => '現在沒有網路，還沒有送出。連上網路後再試一次。';

  @override
  String get uiReconcileImportNoReply =>
      '沒收到回應，不確定有沒有比對完成。你的帳沒有改動，先看下面的歷次對帳，沒有這一份再試一次。';

  @override
  String get uiReconcileImportFailed => '比對沒有完成，你的帳沒有改動。過一會兒再試一次。';

  @override
  String uiReconcilePreviewTitle(Object count) {
    return '讀到 $count 筆';
  }

  @override
  String uiReconcilePreviewSummary(
    Object range,
    Object income,
    Object expense,
  ) {
    return '$range，存入 $income 筆、支出 $expense 筆。前幾筆長這樣：';
  }

  @override
  String get uiReconcilePreviewCheck => '日期、加減號或金額不對時，打開下面的「檔案格式」調整。';

  @override
  String get uiReconcilePreviewNoneTitle => '用這個格式讀不到任何一筆';

  @override
  String get uiReconcilePreviewNoneHint => '檢查下面的日期欄和金額欄有沒有選對。';

  @override
  String uiReconcilePreviewBadTitle(Object count) {
    return '有 $count 列看不懂';
  }

  @override
  String get uiReconcilePreviewBadHint => '多半是最後的合計或說明。確認它們不是交易，才選擇略過。';

  @override
  String uiReconcilePreviewBadDate(Object line) {
    return '第 $line 列沒有日期：';
  }

  @override
  String uiReconcilePreviewBadAmount(Object line) {
    return '第 $line 列沒有金額：';
  }

  @override
  String uiReconcilePreviewBadMore(Object count) {
    return '還有 $count 列';
  }

  @override
  String uiReconcilePreviewSkipBad(Object count) {
    return '略過這 $count 列，其他的照樣比對';
  }

  @override
  String uiReconcilePreviewOpenQuote(Object line) {
    return '第 $line 列有引號沒有關起來，從那裡開始分不清楚哪裡是下一筆。用試算表打開檔案，重新另存成 CSV 再選一次。';
  }

  @override
  String uiReconcilePreviewBadExtra(Object line) {
    return '第 $line 列的格子比標題多：';
  }

  @override
  String get uiReconcileFormatTitle => '檔案格式';

  @override
  String uiReconcileFormatUsing(Object name) {
    return '用了「$name」';
  }

  @override
  String get uiReconcileFormatSaved => '存好的格式';

  @override
  String get uiReconcileFormatTemplate => '常用格式';

  @override
  String get uiReconcileFormatColumnDate => '日期欄';

  @override
  String get uiReconcileFormatColumnDescription => '說明欄';

  @override
  String get uiReconcileFormatColumnAmount => '金額欄';

  @override
  String get uiReconcileFormatColumnDebit => '支出金額欄';

  @override
  String get uiReconcileFormatColumnCredit => '存入金額欄';

  @override
  String get uiReconcileFormatColumnFitid => '交易識別碼欄';

  @override
  String get uiReconcileFormatNoColumn => '沒有';

  @override
  String uiReconcileFormatNth(Object number) {
    return '第 $number 欄';
  }

  @override
  String get uiReconcileFormatAmountHint => '金額只有一欄就選「金額欄」。支出和存入分成兩欄時，選後面兩個。';

  @override
  String get uiReconcileFormatSign => '金額欄的正負';

  @override
  String get uiReconcileFormatSignBank => '負的是支出（銀行帳戶）';

  @override
  String get uiReconcileFormatSignCard => '正的是消費（信用卡）';

  @override
  String get uiReconcileFormatDate => '日期寫法';

  @override
  String get uiReconcileFormatDateAuto => '自動判斷';

  @override
  String get uiReconcileFormatDelimiter => '分隔符號';

  @override
  String get uiReconcileFormatDelimitersComma => '逗號（,）';

  @override
  String get uiReconcileFormatDelimitersSemicolon => '分號（;）';

  @override
  String get uiReconcileFormatDelimitersTab => 'Tab';

  @override
  String get uiReconcileFormatSkip => '標題前面有幾列說明';

  @override
  String get uiReconcileFormatHeader => '檔案裡有一列是欄位名稱';

  @override
  String get uiReconcileFormatName => '把這個格式存起來';

  @override
  String get uiReconcileFormatNameHint => '例如「台新信用卡」。下次選到相同格式的檔案會自動使用，同名的會被取代。';

  @override
  String get uiReconcileFormatSave => '存好格式';

  @override
  String uiReconcileFormatSavedAs(Object name) {
    return '存好格式「$name」';
  }

  @override
  String get uiReconcileFormatDelete => '刪除這個格式';

  @override
  String uiReconcileFormatDeleteAsk(Object name) {
    return '刪除格式「$name」？';
  }

  @override
  String get uiReconcileFormatDeleteHint => '以前的對帳結果不受影響。下次遇到這種檔案會改成自動判斷。';

  @override
  String get uiReconcileFormatDeleteYes => '刪除';

  @override
  String uiReconcileFormatDeleted(Object name) {
    return '已刪除格式「$name」';
  }

  @override
  String get uiReconcileFormatNeedName => '先幫這個格式取個名字。';

  @override
  String get uiReconcileFormatUnsure => '網路中斷，不確定有沒有存好。看一下「存好的格式」，沒有的話再試一次。';

  @override
  String get uiReconcileFormatLoadFailed => '存好的格式讀不到，仍然可以自己選欄位。';

  @override
  String get uiReconcileFormatMissingDate => '還不知道哪一欄是日期，請選一欄。';

  @override
  String get uiReconcileFormatMissingAmount => '還不知道哪一欄是金額，請選一欄。';

  @override
  String get uiReconcileFormatConflictingAmount => '「金額欄」和「支出、存入金額欄」只能選一種。';

  @override
  String uiReconcileFormatMissingColumn(Object name) {
    return '這個檔案沒有「$name」這一欄，請重新選擇。';
  }

  @override
  String get uiReconcileHistoryTitle => '歷次對帳';

  @override
  String get uiReconcileHistoryEmpty => '還沒有對過帳';

  @override
  String get uiReconcileHistoryEmptyHint => '對過的每一次都會留在這裡，可以重新打開。';

  @override
  String get uiReconcileHistoryNoName => '沒有檔名';

  @override
  String uiReconcileHistoryWhen(Object time) {
    return '$time 比對';
  }

  @override
  String uiReconcileHistoryPeriod(Object range) {
    return '明細 $range';
  }

  @override
  String uiReconcileHistoryCount(Object count) {
    return '$count 筆差異';
  }

  @override
  String get uiReconcileHistorySame => '完全一致';

  @override
  String get uiReconcileHistoryDone => '已完成';

  @override
  String get uiReconcileResultGone => '找不到這次對帳，可能在別的帳本，或已經刪除。';

  @override
  String get uiReconcileResultSame => '帳上和銀行完全一致';

  @override
  String uiReconcileResultLess(Object amount) {
    return '帳上比銀行少 $amount 元';
  }

  @override
  String uiReconcileResultMore(Object amount) {
    return '帳上比銀行多 $amount 元';
  }

  @override
  String uiReconcileResultEvenBut(Object count) {
    return '總數一樣，但有 $count 筆對不起來';
  }

  @override
  String get uiReconcileResultSettled => '對好了，帳上和銀行一樣';

  @override
  String uiReconcileResultKnown(Object count) {
    return '其中 $count 筆你看過，標示沒問題。';
  }

  @override
  String uiReconcileResultProgress(Object handled, Object total) {
    return '處理了 $handled／$total 筆';
  }

  @override
  String get uiReconcileResultFinish => '完成對帳';

  @override
  String get uiReconcileResultFinished => '這一期對完了';

  @override
  String get uiReconcileResultFinishedToast => '完成對帳';

  @override
  String get uiReconcileResultDevice =>
      '處理到哪裡只記在這台裝置。補記或改過帳以後，重新匯入同一份明細可以再核對一次。';

  @override
  String uiReconcileResultMatched(Object count) {
    return '對上了 $count 筆';
  }

  @override
  String uiReconcileResultMatchedHint(Object statement, Object ledger) {
    return '明細有 $statement 筆，帳上同一段期間有 $ledger 筆。對上的不必再看。';
  }

  @override
  String uiReconcileResultSkippedTypes(Object detail) {
    return '明細裡不是收支的紀錄沒有比對：$detail';
  }

  @override
  String uiReconcileResultOutside(Object count) {
    return '明細期間以外的 $count 筆，不算差異';
  }

  @override
  String get uiReconcileResultOutsideHint =>
      '比對時會前後多看幾天，找晚入帳的交易。這幾筆的日期不在明細裡，所以對不到。';

  @override
  String uiReconcileGroupStatement_only(Object count) {
    return '銀行有、帳上沒有（$count）';
  }

  @override
  String get uiReconcileGroupStatement_only_hint => '多半是忘了記。確認後補記一筆。';

  @override
  String uiReconcileGroupLedger_only(Object count) {
    return '帳上有、銀行沒有（$count）';
  }

  @override
  String get uiReconcileGroupLedger_only_hint => '可能還沒入帳、記了兩次，或選錯帳戶。';

  @override
  String uiReconcileGroupAmount_mismatch(Object count) {
    return '金額不一樣（$count）';
  }

  @override
  String get uiReconcileGroupAmount_mismatch_hint => '同一天、同方向，看起來是同一筆，但金額不同。';

  @override
  String get uiReconcileGroupNone_hint => '這邊沒有差異。';

  @override
  String get uiReconcileItemNoText => '沒有說明';

  @override
  String uiReconcileItemLine(Object line) {
    return '明細第 $line 列';
  }

  @override
  String uiReconcileItemInLedger(Object text) {
    return '帳上寫「$text」';
  }

  @override
  String get uiReconcileItemBank => '銀行';

  @override
  String get uiReconcileItemLedger => '帳上';

  @override
  String get uiReconcileItemOff => '差額';

  @override
  String uiReconcileItemOffLess(Object amount) {
    return '帳上少 $amount';
  }

  @override
  String uiReconcileItemOffMore(Object amount) {
    return '帳上多 $amount';
  }

  @override
  String get uiReconcileItemLikely => '金額剛好等於差額，先看這一筆';

  @override
  String get uiReconcileItemAdd => '補記這一筆';

  @override
  String uiReconcileItemAddOf(Object name) {
    return '補記這一筆：$name';
  }

  @override
  String get uiReconcileItemOpen => '看這一筆';

  @override
  String uiReconcileItemOpenOf(Object name) {
    return '看這一筆：$name';
  }

  @override
  String get uiReconcileItemFix => '去改這一筆';

  @override
  String uiReconcileItemFixOf(Object name) {
    return '去改這一筆：$name';
  }

  @override
  String get uiReconcileItemMark => '標示沒問題';

  @override
  String uiReconcileItemMarkOf(Object name) {
    return '標示沒問題：$name';
  }

  @override
  String get uiReconcileItemUnmark => '取消標示';

  @override
  String uiReconcileItemUnmarkOf(Object name) {
    return '取消標示：$name';
  }

  @override
  String get uiReconcileItemAdded => '已補記';

  @override
  String uiReconcileItemBookedOff(Object amount, Object off) {
    return '帳上記的是 $amount，和銀行差 $off，重新匯入時還是會列出來。';
  }

  @override
  String uiReconcileItemBookedForeign(Object amount) {
    return '帳上記的是 $amount。對帳用換算後的台幣比，重新匯入時還是會列出來。';
  }

  @override
  String get uiReconcileItemFixed => '帳上已經改好';

  @override
  String get uiReconcileItemKnown => '看過，沒問題';

  @override
  String uiReconcileItemShown(Object count, Object total) {
    return '先列出 $count 筆，共 $total 筆';
  }

  @override
  String get uiReconcileItemMore => '再看 50 筆';

  @override
  String get uiReconcileAddExpense => '補記一筆支出';

  @override
  String get uiReconcileAddIncome => '補記一筆收入';

  @override
  String get uiReconcileAddHint => '金額照銀行明細，存好後會加進帳上。';

  @override
  String get uiReconcileAddCurrency => '這筆錢的幣別';

  @override
  String get uiReconcileAddPickCurrency => '請選擇';

  @override
  String get uiReconcileAddCurrencyUnknown => '從明細看不出是哪一種錢，請照銀行的明細選。';

  @override
  String get uiReconcileAddNeedCurrency => '先選這筆錢的幣別。';

  @override
  String get uiReconcileAddNeedRate => '填匯率，要大於 0。';

  @override
  String get uiReconcileAddForeign => '對帳用換算後的台幣比，這一筆記好以後重新匯入，還是會列出來。';

  @override
  String uiReconcileAddRounded(Object amount, Object off) {
    return '台幣帳只記整數，這一筆會記成 $amount，和銀行差 $off。';
  }

  @override
  String get uiReconcileAddTooSmall =>
      '台幣帳只記整數，這一筆不到 0.5 元，記不進去。可以關掉以後按「標示沒問題」。';

  @override
  String get uiReconcileAddDate => '日期';

  @override
  String get uiReconcileAddNote => '備註';

  @override
  String get uiReconcileAddCategory => '分類';

  @override
  String get uiReconcileAddNoCategory => '先不分類';

  @override
  String get uiReconcileAddAccount => '帳戶';

  @override
  String get uiReconcileAddNoAccount => '先不選帳戶';

  @override
  String get uiReconcileAddAccountHint => '沒有選帳戶的話，下次對這個帳戶時還是對不到。';

  @override
  String get uiReconcileAddSave => '存好';

  @override
  String get uiReconcileAddOtherLedger => '你已經換到另一本帳本。換回原本的帳本再存。';

  @override
  String get uiReconcileAddUnsure => '網路中斷，不確定有沒有存好。再按一次「存好」，不會記成兩筆。';

  @override
  String uiReconcileAddDone(Object name, Object amount) {
    return '補記「$name」$amount';
  }

  @override
  String get uiReconcileAddUndone => '已復原，這一筆還沒補記';

  @override
  String get uiAppReconcileFileHint => 'CSV、TXT、OFX、QFX 都可以，最大 10 MB。';

  @override
  String uiAppReconcileGarbled(Object count) {
    return '有 $count 個字讀不出來，會顯示成 �。說明看不懂時，請回網路銀行重新下載，或用試算表另存成 CSV（UTF-8）再選一次。';
  }

  @override
  String get uiAppReconcileResult => '對帳結果';

  @override
  String get uiAppReconcileAddPending =>
      '上次沒收到回應，不確定有沒有記好。再按一次「補記這一筆」就會確認，不會記成兩筆。';

  @override
  String get uiReconcileAddExists => '這一筆之前已經補記過，沒有再記一次，帳上的內容也沒有改。';

  @override
  String featuresReconciliationMessagesRowError(Object line, Object reason) {
    return '第 $line 列：$reason';
  }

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
  String get uiReportsViewHeatmap => '熱力圖';

  @override
  String get uiReportsPeriodLabel => '期間';

  @override
  String get uiReportsPeriodThisMonth => '本月';

  @override
  String get uiReportsPeriodLastMonth => '上月';

  @override
  String get uiReportsPeriodLast3 => '近 3 個月';

  @override
  String get uiReportsPeriodLast6 => '近 6 個月';

  @override
  String get uiReportsPeriodThisYear => '今年';

  @override
  String get uiReportsPeriodCustom => '自訂';

  @override
  String get uiReportsPrevious => '看前一段期間';

  @override
  String get uiReportsNext => '看後一段期間';

  @override
  String uiReportsWhenMonth(Object month) {
    return '$month 月';
  }

  @override
  String uiReportsWhenMonthOfYear(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String get uiReportsWhenLast3 => '近 3 個月';

  @override
  String get uiReportsWhenLast6 => '近 6 個月';

  @override
  String get uiReportsWhenThisYear => '今年';

  @override
  String uiReportsWhenYear(Object year) {
    return '$year 年';
  }

  @override
  String uiReportsWhenDay(Object month, Object day) {
    return '$month/$day';
  }

  @override
  String uiReportsWhenDayOfYear(Object year, Object month, Object day) {
    return '$year/$month/$day';
  }

  @override
  String get uiReportsThanLastMonthSame => '上月同期';

  @override
  String get uiReportsThanLastMonth => '上個月';

  @override
  String uiReportsThanMonthSame(Object month) {
    return '$month 月同期';
  }

  @override
  String uiReportsThanMonth(Object month) {
    return '$month 月';
  }

  @override
  String get uiReportsThanLastYearSame => '去年同期';

  @override
  String uiReportsThanYearSame(Object year) {
    return '$year 年同期';
  }

  @override
  String uiReportsThanYear(Object year) {
    return '$year 年';
  }

  @override
  String uiReportsThanMonths(Object count) {
    return '前 $count 個月';
  }

  @override
  String uiReportsThanMonthsSame(Object count) {
    return '前 $count 個月同期';
  }

  @override
  String uiReportsThanDays(Object count) {
    return '前 $count 天';
  }

  @override
  String uiReportsTotalExpense(Object when) {
    return '$when花了';
  }

  @override
  String uiReportsTotalIncome(Object when) {
    return '$when收入';
  }

  @override
  String uiReportsChangeExpenseMore(Object than, Object amount) {
    return '比$than多花 $amount';
  }

  @override
  String uiReportsChangeExpenseLess(Object than, Object amount) {
    return '比$than少花 $amount';
  }

  @override
  String uiReportsChangeIncomeMore(Object than, Object amount) {
    return '比$than多收 $amount';
  }

  @override
  String uiReportsChangeIncomeLess(Object than, Object amount) {
    return '比$than少收 $amount';
  }

  @override
  String uiReportsChangeSame(Object than) {
    return '和$than一樣';
  }

  @override
  String uiReportsMainly(Object name) {
    return '，主要是$name';
  }

  @override
  String get uiReportsNothingBefore => '前一段期間沒有紀錄，還不能比較';

  @override
  String uiReportsBasis(Object now, Object before) {
    return '用 $now 和 $before 比';
  }

  @override
  String get uiReportsNoneExpense => '這段期間沒有支出';

  @override
  String get uiReportsNoneIncome => '這段期間沒有收入';

  @override
  String get uiReportsNoneHint => '換一段期間看看，或記下第一筆。';

  @override
  String get uiReportsAverageExpense => '平均每天花';

  @override
  String get uiReportsAverageIncome => '平均每天';

  @override
  String get uiReportsDaysExpense => '有花錢的日子';

  @override
  String get uiReportsDaysIncome => '有收入的日子';

  @override
  String uiReportsDayCount(Object count) {
    return '$count 天';
  }

  @override
  String get uiReportsTrendExpenseDay => '每天花多少';

  @override
  String get uiReportsTrendExpenseMonth => '每月花多少';

  @override
  String get uiReportsTrendIncomeDay => '每天收入多少';

  @override
  String get uiReportsTrendIncomeMonth => '每月收入多少';

  @override
  String get uiReportsGrainDay => '每日';

  @override
  String get uiReportsGrainMonth => '每月';

  @override
  String get uiReportsMost => '最多的是';

  @override
  String get uiReportsSeeMonth => '看這個月';

  @override
  String get uiReportsOneMonth => '這段期間只有一個月。選長一點，才看得出每月的變化。';

  @override
  String get uiReportsSeeLonger => '看近 6 個月';

  @override
  String get uiReportsIncomeTitle => '錢從哪裡來';

  @override
  String uiReportsDirect(Object name) {
    return '只記在$name的';
  }

  @override
  String uiReportsSeeAll(Object name) {
    return '看$name的全部交易';
  }

  @override
  String uiReportsNew(Object than) {
    return '$than沒有';
  }

  @override
  String uiReportsMore(Object amount) {
    return '多 $amount';
  }

  @override
  String uiReportsLess(Object amount) {
    return '少 $amount';
  }

  @override
  String uiReportsMovesTitleExpense(Object than) {
    return '和$than比，差在哪裡';
  }

  @override
  String uiReportsMovesTitleIncome(Object than) {
    return '和$than比，差在哪裡';
  }

  @override
  String get uiReportsCurrencyHint => '金額用帳本的匯率換算，只影響這一頁。';

  @override
  String uiReportsInCurrency(Object currency) {
    return '以 $currency 計算。';
  }

  @override
  String get uiReportsSchedule => '定期寄送報表';

  @override
  String uiReportsNoRateTitle(Object currency) {
    return '還沒有 $currency 的匯率';
  }

  @override
  String get uiReportsNoRateHint => '你的資料都還在，只是算不出這種幣別的金額。到帳戶頁設定匯率，或先用台幣看。';

  @override
  String get uiReportsNoRateViewer =>
      '你的資料都還在，只是算不出這種幣別的金額。先用台幣看，或請帳本的擁有者設定匯率。';

  @override
  String get uiReportsNoRateUseTwd => '用台幣看';

  @override
  String get uiReportsNoRateSetRate => '去設定匯率';

  @override
  String get uiReportsHeatmapExpense => '每天花多少';

  @override
  String get uiReportsHeatmapIncome => '每天收入多少';

  @override
  String get uiAppReportsCustomHint => '自己選開始和結束的日子';

  @override
  String get uiAppReportsCustomDone => '看這段期間';

  @override
  String get uiAppReportsTapMonth => '點一個月看金額，再點一次看明細';

  @override
  String get uiAppReportsNoneRead => '換一段期間看看。';

  @override
  String get uiAppReportsScheduleHint => '每天、每週或每月寄到你的信箱';

  @override
  String get uiAppReportsHeatmap => '熱力圖';

  @override
  String get uiAppReportsHeatmapHint => '用深淺看一整年哪幾天花得多、哪幾天有收入';

  @override
  String get uiAppReportsBoard => '年度月表';

  @override
  String get uiAppReportsBoardHint => '今年每個月的收支、資產與負債';

  @override
  String uiAppSendTo(Object email) {
    return '寄到 $email';
  }

  @override
  String get uiAppSendToYou => '寄到你登入用的信箱';

  @override
  String get uiAppSendPrivate => '這些設定只有你和網站管理員看得到，帳本的其他成員看不到，也不會收到信。';

  @override
  String get uiAppSendWhen => '時間到了就會寄出，不用打開 App。';

  @override
  String get uiAppSendAdd => '新增寄送';

  @override
  String get uiAppSendEdit => '修改寄送';

  @override
  String get uiAppSendChange => '修改';

  @override
  String get uiAppSendEmpty => '還沒有定期寄送';

  @override
  String get uiAppSendEmptyBody => '選一個開始，之後都可以改。';

  @override
  String uiAppSendDaily(Object time) {
    return '每天 $time';
  }

  @override
  String uiAppSendWeekly(Object weekday, Object time) {
    return '每$weekday $time';
  }

  @override
  String uiAppSendMonthly(Object day, Object time) {
    return '每月 $day 日 $time';
  }

  @override
  String uiAppSendMonthEnd(Object time) {
    return '每月最後一天 $time';
  }

  @override
  String get uiAppSendDailyWhat => '寄前一天的收支';

  @override
  String get uiAppSendWeeklyWhat => '寄前 7 天的收支，和再前 7 天比';

  @override
  String get uiAppSendMonthlyWhat => '寄上個月的收支，和再前一個月比';

  @override
  String get uiAppSendHowOften => '多久寄一次';

  @override
  String get uiAppSendLedger => '哪一本帳';

  @override
  String get uiAppSendLedgerLost => '這本帳你現在只能查看或已經離開，選另一本才能寄';

  @override
  String get uiAppSendDay => '哪一天';

  @override
  String get uiAppSendTime => '幾點';

  @override
  String get uiAppSendTimeHint => '照你帳號設定的時區';

  @override
  String get uiAppSendOn => '開啟寄送';

  @override
  String get uiAppSendOnHint => '關掉後設定會留著，但不會寄';

  @override
  String get uiAppSendStateOn => '會寄';

  @override
  String get uiAppSendStateOff => '先不寄';

  @override
  String uiAppSendLast(Object time) {
    return '上次寄出 $time';
  }

  @override
  String get uiAppSendNever => '還沒寄過';

  @override
  String uiAppSendFailed(Object reason) {
    return '上次沒有寄成：$reason';
  }

  @override
  String uiAppSendSaved(Object when) {
    return '存好了，$when 寄出';
  }

  @override
  String get uiAppSendSavedOff => '存好了，目前不會寄';

  @override
  String uiAppSendTurnedOn(Object when) {
    return '開啟了，$when 寄出';
  }

  @override
  String get uiAppSendTurnedOff => '關掉了，不會再寄';

  @override
  String get uiAppSendNotChanged => '沒有改成功，再試一次';

  @override
  String uiAppSendDelete(Object when) {
    return '刪除「$when」的寄送？';
  }

  @override
  String get uiAppSendDeleteBody => '之後不會再寄，帳目不會變';

  @override
  String get uiAppSendDeleted => '刪除了，不會再寄';

  @override
  String get uiAppSendTest => '寄一封測試信';

  @override
  String uiAppSendTestTo(Object email) {
    return '現在寄一封到 $email？';
  }

  @override
  String get uiAppSendTestToYou => '現在寄一封到你的信箱？';

  @override
  String get uiAppSendTestBody => '內容和平常寄的一樣。寄出後，今天不會再自動寄。';

  @override
  String get uiAppSendTestMonth => '內容和平常寄的一樣。這一封就算這個月的月報，這個月不會再寄。';

  @override
  String get uiAppSendTestGo => '寄出';

  @override
  String get uiAppSendTestDone => '寄出了。沒看到的話，找一下垃圾信匣';

  @override
  String get uiAppSendTestBusy => '正在寄，過一下再看信箱';

  @override
  String uiAppSendTestFailed(Object reason) {
    return '沒有寄出：$reason';
  }

  @override
  String get uiAppSendTestNoMail => '這個網站還沒有設定寄信服務';

  @override
  String get uiAppSendTestUnsure => '沒有收到回應，不確定有沒有寄出。先看信箱，再決定要不要重寄';

  @override
  String get uiAppSendTestAdmin => '想先看看信的樣子，可以請網站管理員寄一封測試信。';

  @override
  String uiAppSettingsDevices(Object count) {
    return '$count 台裝置登入中';
  }

  @override
  String get uiAppSettingsMailHint => '到了時間，把收支報表寄到你的信箱';

  @override
  String get uiAppSettingsMailNone => '沒有寄送';

  @override
  String uiAppSettingsMailCount(Object count) {
    return '$count 份寄送中';
  }

  @override
  String get uiAppSettingsPush => '手機通知';

  @override
  String get uiAppSettingsPushHint => '帳單、預算和股利有消息時，通知這支手機';

  @override
  String get uiAppPushPhone => '這支手機';

  @override
  String get uiAppPushSwitch => '在這支手機通知我';

  @override
  String get uiAppPushSwitchHint => '帳單、預算、股利和共用帳本有消息時會跳出來，不會寫出金額。';

  @override
  String get uiAppPushNotAsked => '還沒有按「允許」，所以沒有打開。';

  @override
  String uiAppPushFailed(Object reason) {
    return '還沒有打開：$reason';
  }

  @override
  String get uiAppPushTurnedOn => '這支手機會通知你';

  @override
  String get uiAppPushTurnedOff => '這支手機不再通知';

  @override
  String get uiAppPushTestSent => '傳出去了，看看有沒有跳出來';

  @override
  String get uiAppPushTestUnsure => '沒收到回應，不確定有沒有傳出去。看看手機有沒有跳出通知。';

  @override
  String get uiAppPushClosed => '目前無法在這支手機開啟推播。你仍可在 App 內查看提醒。';

  @override
  String get uiAppPushClosedShort => '暫時無法使用';

  @override
  String get uiAppPushBlocked => '手機擋住了 AssetPilot 的通知。到系統設定打開「允許通知」，再回到這裡。';

  @override
  String get uiAppPushBlockedShort => '被手機擋住';

  @override
  String get uiAppPushOpenSettings => '打開系統設定';

  @override
  String uiAppPushLedgerStuck(Object name) {
    return '沒有換到「$name」，所以沒有打開通知的頁面';
  }

  @override
  String get uiAppPushKindsHint => '和網頁版共用，每一台打開通知的裝置都會收到。';

  @override
  String uiAppPushPhoneName(Object system) {
    return 'AssetPilot App（$system）';
  }

  @override
  String get uiAppPushRemoveAgain => '想再收到，打開「在這支手機通知我」就好';

  @override
  String get uiAppPushOtherPhones =>
      '別支手機的 App 不會列在這裡。不想讓它收到通知，到「帳號與安全」把那支手機登出。';

  @override
  String get uiAppPushWebClosed => '目前無法開啟瀏覽器通知。';

  @override
  String get uiAppPushTestWeb => '傳送測試通知到瀏覽器';

  @override
  String get uiAppPushTestWebHint => '測試通知只會傳到上面的瀏覽器，不會傳到手機 App。';

  @override
  String get uiAppPushTestNone => '沒有裝置收得到通知，可能已經被拿掉了。先打開通知，再試一次。';

  @override
  String get uiAppSettingsCaptureHint => '把刷卡通知變成等你確認的草稿';

  @override
  String get uiAppSettingsWidget => '桌面小工具隱藏金額';

  @override
  String get uiAppSettingsWidgetHint => '和 App 裡的隱藏金額分開設定';

  @override
  String get uiAppSettingsVersionHint => '現在是哪一版、更新了什麼';

  @override
  String get uiAppSettingsReauth =>
      '為了安全，要先確認是你本人。請重新登入，五分鐘內回到這裡再做一次。這次什麼都還沒有改。';

  @override
  String get uiAppConfirmTitle => '先確認是你本人';

  @override
  String get uiAppCodesSave => '存成檔案';

  @override
  String get uiAppCodesSaved => '已存成檔案';

  @override
  String get uiAppCodesCopyFailed => '沒有複製成功，請改存成檔案，或自己抄下來。';

  @override
  String get uiAppCodesWait => '還沒複製也沒存成檔案。關掉後就看不到了，已經抄下來了嗎？';

  @override
  String get uiAppLinkGoogleWhy =>
      '綁定後可以用這個 Google 帳號登入。會打開 Google 的頁面，選好帳號後回到這裡。';

  @override
  String get uiAppLinkGoogleGo => '選擇 Google 帳號';

  @override
  String get uiAppLinkGoogleWait =>
      '請在瀏覽器選好 Google 帳號，完成後會回到這裡。瀏覽器已經關掉的話，按「取消」再選一次。';

  @override
  String get uiAppConfirmWhy =>
      '這件事很重要，要先確認是你本人。會打開瀏覽器，請登入同一個帳號，完成後回到這裡繼續。這一頁的內容都會留著。';

  @override
  String get uiAppConfirmGoogle => '用 Google 確認';

  @override
  String get uiAppConfirmWaitClosed => '瀏覽器已經關掉的話，按「取消」再確認一次。';

  @override
  String get uiAppConfirmOtherTitle => '剛才登入的是另一個帳號';

  @override
  String uiAppConfirmOtherHint(Object email) {
    return 'App 裡還是原本的帳號，什麼都沒有改。請改用 $email 這個帳號再確認一次。';
  }

  @override
  String get uiAppConfirmPasskeyHint => '可能是取消了，或等超過五分鐘。什麼都沒有改，再確認一次就可以。';

  @override
  String get uiAppConfirmUnread => '還不能確認身分';

  @override
  String get uiAppSettingsOpenWeb => '打開瀏覽器';

  @override
  String get uiAppSettingsPasskeyWeb =>
      '這件事要在瀏覽器裡做，會先離開 App。登入後按「新增 Passkey」，再用指紋、臉部或螢幕鎖確認。做完回到 App 就看得到。';

  @override
  String get uiAppSettingsCodesUnread => '讀不到復原碼的狀態';

  @override
  String get uiAppSettingsCountries =>
      'TW=台灣,JP=日本,US=美國,CN=中國,HK=香港,MO=澳門,KR=南韓,SG=新加坡,MY=馬來西亞,TH=泰國,VN=越南,PH=菲律賓,ID=印尼,IN=印度,AU=澳洲,NZ=紐西蘭,CA=加拿大,GB=英國,DE=德國,FR=法國,NL=荷蘭,IE=愛爾蘭,CH=瑞士,AT=奧地利,BE=比利時,IT=義大利,ES=西班牙,PT=葡萄牙,SE=瑞典,NO=挪威,FI=芬蘭,DK=丹麥,PL=波蘭,CZ=捷克,TR=土耳其,AE=阿拉伯聯合大公國,BR=巴西,MX=墨西哥,RU=俄羅斯,UA=烏克蘭,IL=以色列,ZA=南非';

  @override
  String get uiAppSettingsZoneSearch => '搜尋時區，例如日本或 Tokyo';

  @override
  String get uiAppSettingsPinnedHint => '選幣別時排在最前面';

  @override
  String get uiAppSettingsPinnedBody => '選好的會排在幣別清單最前面。台幣一定會在裡面。';

  @override
  String get uiAppSettingsPinnedSaved => '常用幣別改好了';

  @override
  String uiAppSettingsOwns(Object names) {
    return '你是「$names」的擁有者。要先把它交給其他成員，或刪除這本帳，才能刪除帳號。';
  }

  @override
  String get uiAppSettingsOwnsGo => '去看帳本';

  @override
  String get uiAppSettingsDeleteUnsure =>
      '沒收到回應，不確定刪除了沒有。關掉 App 再打開，要你重新登入的話，就是已經刪除。';

  @override
  String get uiAppSettingsLedgersHint => '按「切換」馬上換過去。點一本可以看有誰、能做什麼。';

  @override
  String get uiAppSettingsSwitch => '切換';

  @override
  String uiAppSettingsSwitchTo(Object name) {
    return '切換到「$name」';
  }

  @override
  String uiAppSettingsNowUsing(Object name) {
    return '現在用「$name」記帳';
  }

  @override
  String uiAppSettingsNowViewing(Object name) {
    return '現在看的是「$name」，你只能看，不能修改';
  }

  @override
  String uiAppSettingsMemberMe(Object name) {
    return '$name（你）';
  }

  @override
  String get uiAppSettingsLedgerNameHint => '例如「我們家」。之後可以再改。';

  @override
  String uiAppSettingsLedgerCreated(Object name) {
    return '「$name」建立好了，現在用這本記帳';
  }

  @override
  String get uiAppSettingsRename => '改名';

  @override
  String get uiAppSettingsRenameHint => '每一位成員看到的名稱都會一起改。';

  @override
  String uiAppSettingsRenamed(Object name) {
    return '已改名為「$name」';
  }

  @override
  String get uiAppSettingsLogRenamed => '改了帳本名稱';

  @override
  String get uiAppSettingsLedgerTooOld =>
      '這個網站的伺服器版本比較舊，還不能改名或刪除帳本。請管理員更新伺服器後再試，帳本沒有改變。';

  @override
  String get uiAppSettingsLedgerEnd => '刪除這本帳';

  @override
  String get uiAppSettingsLedgerEndOthers =>
      '還有其他成員，現在不能刪除，也不能離開。想離開的話，點一位成員，選「把帳本交給這個人」。想刪除的話，要先移除其他成員。';

  @override
  String get uiAppSettingsLedgerEndAlone => '只剩你一個人，可以刪除。裡面的帳會全部永久刪除，不能復原。';

  @override
  String get uiAppSettingsLedgerDelete => '刪除帳本';

  @override
  String uiAppSettingsLedgerDeleteAsk(Object name) {
    return '刪除「$name」？';
  }

  @override
  String uiAppSettingsLedgerDeleteCount(Object count) {
    return '$count 筆交易，連同帳戶、分類、投資和照片，全部永久刪除';
  }

  @override
  String get uiAppSettingsLedgerDeleteAll => '讀不到有幾筆交易。所有交易、帳戶、分類、投資和照片都會永久刪除';

  @override
  String get uiAppSettingsLedgerDeleteForever => '刪除後不能復原，等待中的邀請也會一起取消';

  @override
  String get uiAppSettingsLedgerExport => '先匯出一份';

  @override
  String uiAppSettingsLedgerDeleteType(Object name) {
    return '輸入帳本名稱「$name」';
  }

  @override
  String get uiAppSettingsLedgerDeleteTypeHint => '輸入一樣的名稱，才能按刪除。';

  @override
  String get uiAppSettingsLedgerDeleteUnsure =>
      '沒收到回應，不確定刪除了沒有。清單裡沒有這本帳了，就是已經刪除。';

  @override
  String uiAppSettingsLedgerDeleted(Object name) {
    return '已刪除「$name」';
  }

  @override
  String get uiAppSettingsLedgerHasMembers =>
      '這本帳還有其他成員，還沒有刪除。請先移除他們，或把帳本交給別人。';

  @override
  String get uiAppAdminMailAsk => '寄一封測試信？';

  @override
  String get uiAppAdminMailWhat => '內容只有兩句話，說明寄信設定正確，沒有任何帳目。';

  @override
  String get uiAppAdminPhoneHint => 'Android 和 iPhone App 跳出來的通知。';

  @override
  String get uiAppAdminPhoneTry => '到「手機通知」試一則';

  @override
  String get uiAppAdminPhoneHowTo =>
      '在主機的環境變數填好金鑰，再重新啟動伺服器。FCM 開頭的給 Android 用，APNS 開頭的給 iPhone 用，可以只設定一種。';

  @override
  String get uiAppAdminReportAsk => '現在就寄一次？';

  @override
  String get uiAppAdminReportUsers => '讀不到使用者名單，要先讀到才能新增。';

  @override
  String uiAppAdminReportEarlier(Object when) {
    return '剛才那一份（$when）其實已經新增好了，在清單裡。還要再加這一份的話，再按一次。';
  }

  @override
  String get uiAppAdminAiNeed => '這一欄要填。';

  @override
  String get uiAppAdminAiTestUnsure => '沒收到回應，不確定有沒有連上。測試不會改到設定，可以再測一次。';

  @override
  String get uiAppAdminLoginsExported => '已下載登入紀錄';

  @override
  String get uiAppAdminExportFailed => '檔案沒有下載完，什麼都沒有存下來。確認網路正常後再試一次。';

  @override
  String get uiAppAdminCertsReplaceAsk => '換掉現在放的檔案？';

  @override
  String get uiAppAdminCertsReplaceOld => '原本的會被蓋掉，這裡拿不回來。先確認手上另外留了一份。';

  @override
  String get uiAppAdminCertsReplaceCheck => '格式不對，或憑證和私鑰不相配，就不會換。';

  @override
  String get uiAppAdminCertsMasked => '貼上後只看得到圓點。';

  @override
  String uiBoardSaved(Object year) {
    return '$year 年到現在存下';
  }

  @override
  String uiBoardOverspent(Object year) {
    return '$year 年到現在多花了';
  }

  @override
  String uiBoardRate(Object rate) {
    return '存下收入的 $rate';
  }

  @override
  String get uiBoardIncomeWithDividends => '收入（含現金股利）';

  @override
  String get uiBoardDividendNote => '收入含現金股利。報表和首頁的收入只算記帳的，不含股利。';

  @override
  String get uiBoardSpentMore => '支出比收入多';

  @override
  String get uiBoardNoIncome => '今年還沒有收入的紀錄';

  @override
  String get uiBoardPersonal => '只看你自己的個人帳本，切換帳本也不會變。';

  @override
  String get uiBoardChart => '每月的收入與支出';

  @override
  String get uiBoardFlow => '每月收支';

  @override
  String uiBoardFlowLabel(Object year) {
    return '$year 年每月收支';
  }

  @override
  String get uiBoardSavingRate => '儲蓄率';

  @override
  String get uiBoardStock => '每月資產與負債';

  @override
  String get uiBoardStockNote => '每個月底的金額，最近一個月是現在。';

  @override
  String uiBoardStockLabel(Object year) {
    return '$year 年每月資產與負債';
  }

  @override
  String get uiBoardYearChange => '今年增減';

  @override
  String get uiBoardYearRatio => '增減比例';

  @override
  String get uiBoardAsset => '資產，還沒扣欠款';

  @override
  String get uiBoardDebt => '負債';

  @override
  String get uiBoardOtherAccounts => '證券與其他帳戶';

  @override
  String get uiBoardGrowth => '總資產月成長';

  @override
  String get uiBoardExpand => '全部展開';

  @override
  String get uiBoardCollapse => '全部收合';

  @override
  String get uiBoardEmpty => '今年還沒有紀錄';

  @override
  String get uiBoardEmptyHint => '記了收支或新增帳戶，就會看到每個月的變化。';

  @override
  String uiBoardPricesPending(Object months) {
    return '＊正在查月底的收盤價，$months先用現在的股價算，查好會自動更新。';
  }

  @override
  String uiBoardPricesMissing(Object months) {
    return '＊$months有股票沒有月底的收盤價，用現在的股價算。';
  }

  @override
  String get uiChartShowTable => '看表格';

  @override
  String get uiChartShowChart => '看圖';

  @override
  String get uiChartEmpty => '這段期間沒有資料';

  @override
  String get uiChartDate => '日期';

  @override
  String get uiChartItem => '項目';

  @override
  String get uiChartAmount => '金額';

  @override
  String get uiChartShare => '占比';

  @override
  String get uiChartTotal => '合計';

  @override
  String get uiChartIncome => '收入';

  @override
  String get uiChartExpense => '支出';

  @override
  String get uiChartNet => '結餘';

  @override
  String uiChartMonth(Object month) {
    return '$month月';
  }

  @override
  String uiChartHeatSummary(
    Object count,
    Object total,
    Object day,
    Object most,
  ) {
    return '有花錢的日子 $count 天，合計 $total。最多的是 $day，$most';
  }

  @override
  String uiChartSpentDays(Object count) {
    return '$count 天有花錢';
  }

  @override
  String get uiChartNoSpend => '沒有花錢';

  @override
  String get uiChartNoSpendYet => '還沒有支出';

  @override
  String get uiChartNotYet => '還沒到';

  @override
  String get uiChartLess => '少';

  @override
  String get uiChartMore => '多';

  @override
  String get uiChartNoIncome => '沒有收入';

  @override
  String get uiChartNoIncomeYet => '還沒有收入';

  @override
  String uiChartIncomeDays(Object count) {
    return '$count 天有收入';
  }

  @override
  String uiChartHeatIncomeSummary(
    Object count,
    Object total,
    Object day,
    Object most,
  ) {
    return '有收入的日子 $count 天，合計 $total。最多的是 $day，$most';
  }

  @override
  String get uiChartNow => '這段期間';

  @override
  String get uiChartChange => '增減';

  @override
  String uiRouteMonthLeft(Object month) {
    return '$month 月還能花';
  }

  @override
  String uiRoutePerDay(Object amount, Object days) {
    return '平均每天約 $amount，還有 $days 天';
  }

  @override
  String uiRouteDaysLeft(Object days) {
    return '還有 $days 天';
  }

  @override
  String get uiRouteOverTitle => '本月超出';

  @override
  String get uiRouteWillOverTitle => '本月預計超出';

  @override
  String get uiRouteWhichCategories => '看是哪些分類';

  @override
  String get uiRouteBalance => '本月結餘';

  @override
  String uiRouteMonthBalance(Object month) {
    return '$month 月結餘';
  }

  @override
  String get uiRouteSetBudget => '設定預算，就能看到還能花多少';

  @override
  String get uiRouteFirstEntry => '記下第一筆，就會看到這個月的狀況';

  @override
  String get uiRouteNoEntry => '這個月還沒有紀錄';

  @override
  String get uiRouteSoFar => '到今天為止的收入減支出';

  @override
  String get uiRoutePastPlain => '整個月的收入減支出';

  @override
  String uiRoutePastUnder(Object amount) {
    return '比預算少花 $amount';
  }

  @override
  String uiRoutePastOver(Object amount) {
    return '比預算多花 $amount';
  }

  @override
  String get uiRouteCanSpendShort => '還能花';

  @override
  String get uiRouteSpent => '已花';

  @override
  String get uiRouteFixed => '固定支出先留';

  @override
  String uiRouteTable(Object month) {
    return '$month 月每天的累計花費';
  }

  @override
  String get uiHomeTitle => '首頁';

  @override
  String get uiHomeUncategorized => '沒有分類';

  @override
  String get uiHomeAllHidden => '模組都關掉了，按下面的「編輯首頁」打開';

  @override
  String uiHomeUpdated(Object time) {
    return '更新於 $time';
  }

  @override
  String get uiHomeRecentAll => '全部交易';

  @override
  String get uiHomeRecentEmpty => '這個月還沒有交易';

  @override
  String get uiHomeRecentEmptyPast => '這個月沒有交易';

  @override
  String get uiHomeSpendingTitle => '花在哪裡';

  @override
  String get uiHomeSpendingEmpty => '記了支出就會出現分類';

  @override
  String get uiHomeSpendingEmptyIncome => '記了收入就會出現分類';

  @override
  String uiHomeSpendingExpenseMoreSame(Object amount) {
    return '比上月同期多花 $amount';
  }

  @override
  String uiHomeSpendingExpenseLessSame(Object amount) {
    return '比上月同期少花 $amount';
  }

  @override
  String uiHomeSpendingExpenseMoreLast(Object amount) {
    return '比上個月多花 $amount';
  }

  @override
  String uiHomeSpendingExpenseLessLast(Object amount) {
    return '比上個月少花 $amount';
  }

  @override
  String uiHomeSpendingIncomeMoreSame(Object amount) {
    return '比上月同期多收 $amount';
  }

  @override
  String uiHomeSpendingIncomeLessSame(Object amount) {
    return '比上月同期少收 $amount';
  }

  @override
  String uiHomeSpendingIncomeMoreLast(Object amount) {
    return '比上個月多收 $amount';
  }

  @override
  String uiHomeSpendingIncomeLessLast(Object amount) {
    return '比上個月少收 $amount';
  }

  @override
  String get uiHomeSpendingEqualSame => '和上月同期一樣';

  @override
  String get uiHomeSpendingEqualLast => '和上個月一樣';

  @override
  String get uiHomeSpendingVersus => '和上月比';

  @override
  String get uiHomeSpendingNew => '上月沒有';

  @override
  String get uiHomeSpendingSame => '相同';

  @override
  String get uiHomeNetWorthTitle => '總資產';

  @override
  String get uiHomeNetWorthStocks => '投資';

  @override
  String get uiHomeNetWorthDebt => '信用卡欠款';

  @override
  String get uiHomeNetWorthTrendFailed => '走勢暫時讀不到';

  @override
  String get uiHomeNetWorthFirstMonth => '下個月就能看到和上月底的差別';

  @override
  String get uiHomeNetWorthEmpty => '加入帳戶，就能看到總共有多少';

  @override
  String get uiHomeNetWorthAdd => '新增帳戶';

  @override
  String uiHomeNetWorthUnpriced(Object count) {
    return '不含 $count 檔沒有價格的股票';
  }

  @override
  String uiHomeNetWorthNoRate(Object currencies) {
    return '不含 $currencies，還沒有匯率';
  }

  @override
  String get uiHomeBalanceNet => '本月結餘';

  @override
  String get uiHomeBalanceIncome => '本月收入';

  @override
  String get uiHomeBalanceExpense => '本月支出';

  @override
  String get uiHomeBalanceIncomePast => '收入';

  @override
  String get uiHomeBalanceExpensePast => '支出';

  @override
  String get uiHomeUpcomingTitle => '接下來 7 天';

  @override
  String get uiHomeUpcomingLink => '固定收支';

  @override
  String uiHomeUpcomingCount(Object count) {
    return '$count 筆';
  }

  @override
  String uiHomeUpcomingOut(Object amount) {
    return '要付 $amount';
  }

  @override
  String uiHomeUpcomingIn(Object amount) {
    return '會收到 $amount';
  }

  @override
  String uiHomeUpcomingMore(Object count) {
    return '還有 $count 筆';
  }

  @override
  String get uiHomeUpcomingEmpty => '接下來 7 天沒有要付的錢';

  @override
  String get uiHomeHeatmapCalendar => '行事曆';

  @override
  String get uiHomeHeatmapOpen => '看這天';

  @override
  String get uiHomeInvestEmpty => '加入持股，就能看到市值和損益';

  @override
  String get uiHomeInvestAdd => '新增持股';

  @override
  String get uiHomeGoalsLink => '全部目標';

  @override
  String get uiHomeGoalsEmpty => '訂一個目標，看每天存到哪裡';

  @override
  String get uiHomeGoalsAdd => '新增目標';

  @override
  String uiHomeGoalsLeft(Object amount) {
    return '還差 $amount';
  }

  @override
  String uiHomeGoalsDays(Object days) {
    return '還有 $days 天';
  }

  @override
  String uiHomeGoalsBehind(Object amount) {
    return '進度少 $amount';
  }

  @override
  String uiHomeGoalsOverdue(Object date) {
    return '已過 $date';
  }

  @override
  String get uiHomeGoalsDone => '已達成';

  @override
  String uiHomeGoalsMore(Object count) {
    return '還有 $count 個目標';
  }

  @override
  String get uiHomeTodoLook => '看帳戶';

  @override
  String get uiHomeTodoFix => '去處理';

  @override
  String get uiHomeTodoConfirm => '去確認';

  @override
  String get uiHomeTodoSort => '去分類';

  @override
  String uiHomeTodoUncategorized(Object count) {
    return '$count 筆沒有分類';
  }

  @override
  String uiHomeTodoMore(Object count) {
    return '還有 $count 件';
  }

  @override
  String uiHomeStaleOffline(Object time) {
    return '連不上網路，這是 $time 的內容';
  }

  @override
  String uiHomeStaleFailed(Object time) {
    return '暫時讀不到最新的資料，這是 $time 的內容';
  }

  @override
  String get uiHomeWelcomeTitle => '先記一筆今天花的錢';

  @override
  String get uiHomeWelcomeHint => '之前用別的方式記帳，也可以把檔案匯入。';

  @override
  String get uiHomeWelcomeAdd => '記第一筆';

  @override
  String get uiHomeWelcomeImport => '匯入以前的紀錄';

  @override
  String get uiHomeWelcomeViewer => '這本帳還沒有紀錄';

  @override
  String get uiHomePresetDaily => '每天記帳';

  @override
  String get uiHomePresetAssets => '看資產';

  @override
  String get uiHomePresetSimple => '簡單';

  @override
  String uiHomeEditTop(Object name) {
    return '把$name移到最上面';
  }

  @override
  String get uiHomeEditSaved => '首頁已更新';

  @override
  String get uiHomeEditUndone => '已復原';

  @override
  String get uiHomeEditSuggestInvest => '你有持股，打開就能看到市值和損益';

  @override
  String get featuresGoalsSavingsTitle => '存錢目標';

  @override
  String get featuresGoalsEditGoal => '編輯目標';

  @override
  String get featuresGoalsNewGoal => '新增存錢目標';

  @override
  String get featuresGoalsTargetDateLabel => '目標日期';

  @override
  String get featuresGoalsRateLabel => '年利率（%）';

  @override
  String get featuresGoalsLinkNone => '不綁定';

  @override
  String featuresGoalsLinkAccount(Object name) {
    return '帳戶：$name';
  }

  @override
  String featuresGoalsLinkCategory(Object name) {
    return '分類：$name';
  }

  @override
  String get featuresGoalsMonthlyPayment => '每月應繳';

  @override
  String get featuresGoalsTotalPayment => '還款總額';

  @override
  String get featuresGoalsRemainingBalance => '剩餘本金';

  @override
  String get featuresGoalsFinalDue => '最後一期';

  @override
  String get featuresGoalsScheduleTitleFallback => '攤還表';

  @override
  String get featuresSmartAssistDismiss => '不再提示';

  @override
  String get featuresSmartAssistCreateRecurring => '設為固定收支';

  @override
  String get featuresTransactionsScanningReceipt => '辨識中…';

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
  String get uiTxExport => '匯出';

  @override
  String get uiTxExportHint => '把目前篩選的結果存成 CSV 檔';

  @override
  String get uiTxExportChanging => '剛才一直有人在改帳，檔案可能會少幾筆，所以沒有匯出。等一下再試一次。';

  @override
  String get uiTxSelect => '選取';

  @override
  String get uiTxChosenCategory => '指定的分類';

  @override
  String get uiTxTypeAll => '全部';

  @override
  String get uiTxSortLabel => '排序';

  @override
  String get uiTxSortDate_desc => '日期由新到舊';

  @override
  String get uiTxSortDate_asc => '日期由舊到新';

  @override
  String get uiTxSortAmount_desc => '金額由大到小';

  @override
  String get uiTxSortAmount_asc => '金額由小到大';

  @override
  String get uiTxTagModeLabel => '標籤的條件';

  @override
  String get uiTxTagAny => '有其中一個';

  @override
  String get uiTxTagAll => '每個都有';

  @override
  String get uiTxTagJoinAny => ' 或 ';

  @override
  String get uiTxTagJoinAll => ' 和 ';

  @override
  String get uiTxPresetMonth => '本月';

  @override
  String get uiTxPresetLastMonth => '上月';

  @override
  String get uiTxFrom => '從哪一天';

  @override
  String get uiTxTo => '到哪一天';

  @override
  String get uiTxReversed => '結束日期要在開始日期之後';

  @override
  String get uiTxNoConnection => '連不上伺服器，請確認網路後再試一次。';

  @override
  String get uiTxDelBody => '刪掉後救不回來。';

  @override
  String uiTxInvoiceIssued(Object date) {
    return '$date 開立';
  }

  @override
  String get uiTxInvoiceSameCategory => '和交易相同';

  @override
  String get uiTxInvoiceNetPaid => '實付';

  @override
  String get uiTxInvoiceUnbind => '解除綁定';

  @override
  String uiTxTagCount(Object count) {
    return '$count 個標籤';
  }

  @override
  String uiTxSeeMonth(Object month) {
    return '看 $month 月';
  }

  @override
  String get featuresTagsStatsCount => '筆數';

  @override
  String get uiTagsAdd => '新增標籤';

  @override
  String get uiTagsEdit => '編輯標籤';

  @override
  String get uiTagsIntro => '一筆帳只能有一個分類，但可以貼很多個標籤，例如「家用」「旅行」。只有支出和收入能貼。';

  @override
  String get uiTagsHead => '標籤';

  @override
  String uiTagsCount(Object count) {
    return '$count 筆';
  }

  @override
  String get uiTagsUnused => '還沒用過';

  @override
  String get uiTagsOff => '已停用';

  @override
  String get uiTagsOffHint => '記帳時選不到，以前貼的都還在。';

  @override
  String get uiTagsEmpty => '還沒有標籤';

  @override
  String get uiTagsEmptyViewer => '帳本的人新增之後，就會出現在這裡。';

  @override
  String get uiTagsSearch => '搜尋標籤';

  @override
  String uiTagsSearchNone(Object keyword) {
    return '找不到「$keyword」';
  }

  @override
  String get uiTagsFormName => '名稱';

  @override
  String get uiTagsFormNeedName => '請輸入名稱';

  @override
  String get uiTagsFormTooLong => '最多 30 個字';

  @override
  String uiTagsFormNameUsed(Object name) {
    return '已經有「$name」了，換一個名稱';
  }

  @override
  String uiTagsFormUsed(Object count) {
    return '有 $count 筆交易貼了它';
  }

  @override
  String get uiTagsFormActive => '記帳時可以選';

  @override
  String get uiTagsFormActiveHint => '關掉後選不到，以前貼的都還在。';

  @override
  String get uiTagsFormGone => '這個標籤已經被刪掉了';

  @override
  String get uiTagsDelTitle => '刪除這個標籤？';

  @override
  String uiTagsDelUsed(Object count) {
    return '會從 $count 筆交易拿掉這個標籤，交易本身不會刪除。';
  }

  @override
  String get uiTagsDelUnused => '沒有交易用到它。';

  @override
  String get uiTagsDelOff => '只是不想再看到它的話，改成停用就好，以前貼的會留著。';

  @override
  String get uiTagsStatsTitle => '標籤花了多少';

  @override
  String get uiTagsStatsPeriod => '期間';

  @override
  String get uiTagsStatsYear => '今年';

  @override
  String get uiTagsStatsMonth => '這個月';

  @override
  String get uiTagsStatsLastMonth => '上個月';

  @override
  String get uiTagsStatsThreeMonths => '最近三個月';

  @override
  String get uiTagsStatsAll => '全部';

  @override
  String get uiTagsStatsCustom => '自己選日期';

  @override
  String get uiTagsStatsFrom => '從';

  @override
  String get uiTagsStatsTo => '到';

  @override
  String get uiTagsStatsBadRange => '結束日期要在開始日期之後';

  @override
  String get uiTagsStatsPick => '只看這些標籤';

  @override
  String uiTagsStatsMore(Object count) {
    return '顯示全部 $count 個';
  }

  @override
  String get uiTagsStatsMode => '選了好幾個標籤時';

  @override
  String get uiTagsStatsAny => '有其中一個';

  @override
  String get uiTagsStatsAllOf => '全部都有';

  @override
  String get uiTagsStatsTotal => '合計（同一筆只算一次）';

  @override
  String get uiTagsStatsPerTag => '每個標籤';

  @override
  String get uiTagsStatsByMonth => '每個月用在哪些分類';

  @override
  String uiTagsStatsMonthTitle(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String get uiTagsStatsNone => '這段期間沒有貼標籤的交易';

  @override
  String get uiTagsStatsIncomeToo => '收入';

  @override
  String get uiTagsStatsNote =>
      '一筆交易貼了兩個標籤，兩個標籤都會算到，所以加起來可能比合計多。「不計入統計」的交易沒有算進來。';

  @override
  String get uiTagsStatsFailed => '這次沒有讀到，畫面是剛才的內容。';

  @override
  String get uiAppTagsDelUnread => '讀不到這個標籤有幾筆交易，先不刪。';

  @override
  String get uiAppTagsDelUnsure => '沒收到回應，不確定刪除了沒有。再試一次會先核對。';

  @override
  String get featuresStocksPerformanceFilterMarket => '市場';

  @override
  String get uiInvestRealized => '已賣出損益';

  @override
  String get uiInvestMarketValue => '市值';

  @override
  String uiInvestRecordCount(Object count) {
    return '$count 筆';
  }

  @override
  String get uiInvestRecordDividend => '股利';

  @override
  String uiInvestRecordAll(Object count) {
    return '看全部 $count 筆';
  }

  @override
  String get uiInvestRecordLess => '收起';

  @override
  String uiInvestSplitOthers(Object count) {
    return '其他 $count 檔';
  }

  @override
  String get uiInvestSplitTitle => '分布';

  @override
  String get uiInvestSplitStock => '個股';

  @override
  String get uiInvestSplitMarket => '市場';

  @override
  String get uiInvestSplitType => '類型';

  @override
  String get uiInvestDelTrade => '股數、成本和損益會重新計算。';

  @override
  String get uiInvestSaveForbidden => '你只能看這本帳本，不能修改。請擁有者調整權限。';

  @override
  String get uiInvestListStock => '股票';

  @override
  String get uiInvestListUnknownStock => '已選的股票';

  @override
  String get uiInvestListDate => '日期';

  @override
  String get uiInvestListAllDates => '全部日期';

  @override
  String uiInvestListYear(Object year) {
    return '$year 年';
  }

  @override
  String uiInvestListSince(Object date) {
    return '$date 以後';
  }

  @override
  String uiInvestListUntil(Object date) {
    return '$date 以前';
  }

  @override
  String get uiInvestListNoMatch => '沒有符合的紀錄';

  @override
  String get uiInvestListClear => '清除篩選';

  @override
  String uiInvestListFound(Object count) {
    return '符合的一共 $count 筆';
  }

  @override
  String uiInvestListTotal(Object count) {
    return '一共 $count 筆';
  }

  @override
  String get uiInvestListExport => '匯出 CSV';

  @override
  String get uiInvestListExported => '匯出好了';

  @override
  String get uiInvestListExportFailed => '暫時不能匯出，等一下再試一次。紀錄都還在。';

  @override
  String get uiInvestListExportOffline => '連不上網路，沒有匯出';

  @override
  String get uiInvestTradesCost => '費用與稅';

  @override
  String get uiInvestTradesPickNone => '選要刪除的紀錄';

  @override
  String uiInvestTradesPickAll(Object count) {
    return '選取全部 $count 筆';
  }

  @override
  String uiInvestTradesPicked(Object count) {
    return '已選 $count 筆';
  }

  @override
  String get uiInvestTradesStop => '取消選取';

  @override
  String uiInvestTradesDeleteTitle(Object count) {
    return '刪除這 $count 筆買賣？';
  }

  @override
  String get uiInvestTradesAllOrNone => '有一筆不能刪時，全部都不會刪。';

  @override
  String get uiInvestTradesChanged => '有幾筆剛才在別的地方改過，所以都沒有刪。請關掉後看過再決定。';

  @override
  String uiInvestTradesDeleted(Object count) {
    return '已刪除 $count 筆買賣';
  }

  @override
  String get uiInvestDivEmptyNoStock => '先加入股票，才能記股利。';

  @override
  String get uiInvestDivToHoldings => '到持股加入股票';

  @override
  String get uiInvestSoldThisYear => '今年';

  @override
  String get uiInvestSoldCount => '賣出';

  @override
  String get uiInvestPerfPeriod1m => '1月';

  @override
  String get uiInvestPerfPeriod3m => '3月';

  @override
  String get uiInvestPerfPeriod6m => '6月';

  @override
  String get uiInvestPerfPeriodYtd => '今年';

  @override
  String get uiInvestPerfPeriod1y => '1年';

  @override
  String get uiInvestPerfPeriod3y => '3年';

  @override
  String get uiInvestPerfLong1m => '近 1 個月';

  @override
  String get uiInvestPerfLong3m => '近 3 個月';

  @override
  String get uiInvestPerfLong6m => '近 6 個月';

  @override
  String get uiInvestPerfLongYtd => '今年到現在';

  @override
  String get uiInvestPerfLong1y => '近 1 年';

  @override
  String get uiInvestPerfLong3y => '近 3 年';

  @override
  String get uiInvestPerfCustom => '自訂';

  @override
  String get uiInvestPerfCustomTitle => '自訂期間';

  @override
  String get uiInvestPerfCustomHint => '一次最多看 3 年';

  @override
  String get uiInvestPerfApply => '看這段期間';

  @override
  String get uiInvestPerfErrorReversed => '結束要在開始之後';

  @override
  String get uiInvestPerfErrorLong => '一次最多看 3 年，請縮短一點';

  @override
  String uiInvestPerfMore(Object symbol) {
    return '比 $symbol 多賺';
  }

  @override
  String uiInvestPerfLess(Object symbol) {
    return '比 $symbol 少賺';
  }

  @override
  String uiInvestPerfPoints(Object points) {
    return '$points 個百分點';
  }

  @override
  String uiInvestPerfSame(Object symbol) {
    return '和 $symbol 差不多';
  }

  @override
  String get uiInvestPerfEarned => '總共賺了';

  @override
  String get uiInvestPerfLost => '總共賠了';

  @override
  String get uiInvestPerfUnknown => '資料還不夠，算不出這段期間的績效';

  @override
  String uiInvestPerfCompare(Object mine, Object symbol, Object theirs) {
    return '你 $mine，$symbol $theirs';
  }

  @override
  String uiInvestPerfBenchmarkFailed(Object symbol) {
    return '暫時查不到 $symbol 的股價，所以沒有比較。';
  }

  @override
  String uiInvestPerfBenchmarkMissing(Object symbol) {
    return '這段期間沒有 $symbol 的股價，所以沒有比較。';
  }

  @override
  String get uiInvestPerfRates => '報酬率';

  @override
  String get uiInvestPerfTwr => '選股成績';

  @override
  String get uiInvestPerfTwrHint =>
      '時間加權報酬率：不管你什麼時候加碼、加了多少，只看選的股票漲多少。和大盤比就是用這個。';

  @override
  String get uiInvestPerfIncomplete => '少了幾天的收盤價，只算得出一部分';

  @override
  String get uiInvestPerfXirr => '我的錢每年平均賺';

  @override
  String get uiInvestPerfXirrHint =>
      '年化報酬率（XIRR）：把每次投入的時間和金額都算進去，換成一年賺幾 %。期間不到一年時會放大，看看就好。';

  @override
  String get uiInvestPerfXirrMissing => '這段期間的買賣算不出來';

  @override
  String uiInvestPerfBenchmark(Object symbol) {
    return '大盤 $symbol';
  }

  @override
  String get uiInvestPerfBenchmarkHint => '同一段期間拿著不動的漲跌。只算股價，沒有加股利，也沒有扣手續費。';

  @override
  String get uiInvestPerfTrend => '市值和投入的錢';

  @override
  String get uiInvestPerfTrendHint => '投入的錢從開始那天的市值算起，兩條線的差距就是這段期間的賺賠。';

  @override
  String get uiInvestPerfPaidIn => '投入的錢';

  @override
  String get uiInvestPerfNoTrend => '這段期間還沒有足夠的資料';

  @override
  String get uiInvestPerfBreakdown => '這段期間賺賠';

  @override
  String uiInvestPerfAbout(Object currency) {
    return '約當 $currency';
  }

  @override
  String uiInvestPerfNoFx(Object currency) {
    return '還沒有 $currency 的匯率，沒有換算';
  }

  @override
  String get uiInvestPerfBookChange => '帳面損益的變化';

  @override
  String get uiInvestPerfDividends => '股利';

  @override
  String get uiInvestPerfFeesIncluded => '已經扣掉手續費與稅';

  @override
  String get uiInvestPerfStartValue => '開始時的市值';

  @override
  String get uiInvestPerfPutIn => '買進投入';

  @override
  String get uiInvestPerfTookOut => '賣出與股利拿回';

  @override
  String get uiInvestPerfNetFlow => '淨投入';

  @override
  String get uiInvestPerfEndValue => '結束時的市值';

  @override
  String get uiInvestPerfFlows => '錢的進出';

  @override
  String get uiInvestPerfNoFlows => '這段期間沒有買賣或股利';

  @override
  String get uiInvestPerfIn => '投入';

  @override
  String get uiInvestPerfOut => '拿回';

  @override
  String get uiInvestPerfMissing => '有些日子缺收盤價，選股成績和那幾天的市值可能不準。';

  @override
  String uiInvestPerfMissingMore(Object count) {
    return '等 $count 筆';
  }

  @override
  String get uiInvestPerfConvert => '換算成';

  @override
  String get uiInvestPerfConvertHint => '只換算賺賠的合計，匯出的檔案也會一起換算';

  @override
  String get uiInvestPerfNoConvert => '不換算';

  @override
  String get uiInvestPerfExportXlsx => '匯出 Excel';

  @override
  String get uiInvestPerfEmpty => '還沒有股票可以看績效';

  @override
  String get uiInvestPerfEmptyHint => '記下買進之後，就能和大盤比一比。';

  @override
  String get uiInvestFormUnread => '讀不到';

  @override
  String get uiAppStockNoData => '沒有資料';

  @override
  String get uiAppStockTotalValue => '總市值';

  @override
  String get uiAppStockDayPending => '正在查今天的漲跌…';

  @override
  String get uiAppStockNoDayChange => '今天的漲跌還沒有資料';

  @override
  String uiAppStockDayPartial(Object count) {
    return '少了 $count 檔的漲跌，還沒有資料';
  }

  @override
  String uiAppStockUnpricedNote(Object count) {
    return '不含 $count 檔沒有股價的股票';
  }

  @override
  String uiAppStockDividendNoRate(Object currency) {
    return '還沒有 $currency 的匯率，這些股利沒有算進去';
  }

  @override
  String uiAppStockMissingRateNote(Object count) {
    return '不含 $count 檔沒有匯率的股票';
  }

  @override
  String get uiAppStockTotalReturn => '總報酬（含股利）';

  @override
  String get uiAppStockTotalReturnParts => '帳面、已賣出、股利加總';

  @override
  String get uiAppStockTotalReturnSum => '上面三項相加';

  @override
  String get uiAppStockProfit => '帳面損益';

  @override
  String get uiAppStockProfitHint => '還沒賣。如果現在全賣，扣掉手續費和稅，大約賺賠多少';

  @override
  String get uiAppStockRealized => '已賣出損益';

  @override
  String get uiAppStockRealizedHint => '已經賣掉、確定的賺賠';

  @override
  String uiAppStockRealizedIn(Object year) {
    return '$year 年已賣出損益';
  }

  @override
  String get uiAppStockRealizedUnknown => '還沒有已賣出損益，所以先不算總報酬';

  @override
  String get uiAppStockDividend => '已領股利';

  @override
  String get uiAppStockDividendHint => '已經入帳的現金股利';

  @override
  String uiAppStockShares(Object count) {
    return '$count 股';
  }

  @override
  String get uiAppStockShareUnit => '股';

  @override
  String get uiAppStockShareCount => '股數';

  @override
  String get uiAppStockDelisted => '已下市';

  @override
  String uiAppStockStalePrice(Object date) {
    return '$date的價格';
  }

  @override
  String get uiAppStockNoPrice => '沒有股價';

  @override
  String get uiAppStockNoPriceHint => '還沒有股價，算不出市值和損益。可以按「更新股價」再查一次。';

  @override
  String get uiAppStockNoPriceDelisted => '已經下市，沒有股價，算不出市值和損益。';

  @override
  String get uiAppStockNoPriceReadOnly => '還沒有股價，算不出市值和損益。';

  @override
  String get uiAppStockNoRate => '沒有匯率';

  @override
  String get uiAppStockNoDay => '沒有漲跌資料';

  @override
  String get uiAppStockNeverHeld => '還沒有買賣';

  @override
  String get uiAppStockSortTitle => '排序';

  @override
  String uiAppStockSortAgain(Object order) {
    return '$order，再按一次反過來';
  }

  @override
  String uiAppStockSortIs(Object name, Object order) {
    return '排序：$name，$order';
  }

  @override
  String get uiAppStockSeePrice => '換看現價';

  @override
  String get uiAppStockSeeProfit => '換看損益';

  @override
  String get uiAppStockMarketValue => '市值';

  @override
  String get uiAppStockReturnRate => '報酬率';

  @override
  String get uiAppStockDayChange => '今天漲跌';

  @override
  String get uiAppStockSymbol => '股票代號';

  @override
  String get uiAppStockSymbolOrName => '股票代號或名稱';

  @override
  String get uiAppStockEmpty => '記下買進，就能看到市值和損益';

  @override
  String get uiAppStockEmptyHint => '先加入一檔股票，再記買進。';

  @override
  String get uiAppStockEmptyReadOnly => '這本帳本還沒有股票。';

  @override
  String get uiAppStockAddStock => '加入股票';

  @override
  String get uiAppStockAddStockHint => '還沒有買，先放進清單';

  @override
  String get uiAppStockAddTitle => '要記什麼';

  @override
  String uiAppStockAddedStock(Object name) {
    return '已加入 $name';
  }

  @override
  String uiAppStockSavedStock(Object name) {
    return '已改好 $name';
  }

  @override
  String get uiAppStockEditStock => '改名稱與類型';

  @override
  String get uiAppStockNoMatch => '沒有符合的股票';

  @override
  String uiAppStockNoMatchHint(Object query) {
    return '找不到「$query」。可以試試代號或名稱的一部分。';
  }

  @override
  String get uiAppStockHoldings => '持股';

  @override
  String get uiAppStockTrades => '交易';

  @override
  String get uiAppStockDividends => '股利';

  @override
  String get uiAppStockProfitTab => '損益';

  @override
  String get uiAppStockPlans => '定期定額';

  @override
  String uiAppStockSoldOut(Object count) {
    return '目前沒有持股 $count 檔';
  }

  @override
  String get uiAppStockHide => '收起';

  @override
  String get uiAppStockShow => '展開';

  @override
  String get uiAppStockHideSold => '收起沒有持股的股票';

  @override
  String get uiAppStockShowSold => '展開沒有持股的股票';

  @override
  String get uiAppStockUpdatePrices => '更新股價';

  @override
  String get uiAppStockUpdatingPrices => '更新中';

  @override
  String uiAppStockPricesUpdated(Object count) {
    return '$count 檔股價更新好了';
  }

  @override
  String uiAppStockPricesPartly(Object count, Object names) {
    return '更新了 $count 檔。查不到的保留原本的價格：$names';
  }

  @override
  String get uiAppStockPricesFailed => '暫時查不到股價，保留原本的價格，等一下再試一次';

  @override
  String get uiAppStockNothingToUpdate => '沒有需要更新的股票，已下市的不會查';

  @override
  String get uiAppStockSettings => '股票設定';

  @override
  String get uiAppStockSettingsHint => '漲跌顏色、手續費、稅率、下市';

  @override
  String get uiAppStockSearch => '搜尋股票名稱或代號';

  @override
  String get uiAppStockSearchClose => '關閉搜尋';

  @override
  String get uiAppStockReadOnly => '唯讀';

  @override
  String get uiAppStockMyProfit => '我的帳面損益';

  @override
  String uiAppStockPriceIs(Object price) {
    return '現價 $price';
  }

  @override
  String uiAppStockUpSpoken(Object amount) {
    return '上漲 $amount';
  }

  @override
  String uiAppStockDownSpoken(Object amount) {
    return '下跌 $amount';
  }

  @override
  String get uiAppStockAvgCost => '平均成本';

  @override
  String get uiAppStockShareOfAll => '占全部股票';

  @override
  String get uiAppStockSellNet => '現在賣出，大約拿回';

  @override
  String get uiAppStockDividendRate => '含股利報酬率';

  @override
  String get uiAppStockChart => '股價走勢';

  @override
  String get uiAppStockMyCost => '我的成本';

  @override
  String get uiAppStockChartTwOnly => '走勢圖目前只有台股。';

  @override
  String get uiAppStockChartFailed => '暫時讀不到股價走勢';

  @override
  String get uiAppStockChartEmpty => '這段期間沒有股價';

  @override
  String get uiAppStockRange => '期間';

  @override
  String get uiAppStockSpan1m => '近 1 個月';

  @override
  String get uiAppStockSpan3m => '近 3 個月';

  @override
  String get uiAppStockSpan6m => '近 6 個月';

  @override
  String get uiAppStockSpan1y => '近 1 年';

  @override
  String get uiAppStockSpanAll => '這段期間';

  @override
  String get uiAppStockRange1m => '1月';

  @override
  String get uiAppStockRange3m => '3月';

  @override
  String get uiAppStockRange6m => '6月';

  @override
  String get uiAppStockRangeYtd => '今年';

  @override
  String get uiAppStockRange1y => '1年';

  @override
  String get uiAppStockRangeAll => '全部';

  @override
  String uiAppStockRangeUp(Object range, Object percent) {
    return '$range漲了 $percent';
  }

  @override
  String uiAppStockRangeDown(Object range, Object percent) {
    return '$range跌了 $percent';
  }

  @override
  String uiAppStockRangeFlat(Object range) {
    return '$range持平';
  }

  @override
  String get uiAppStockStockGone => '這檔股票已經不在清單裡';

  @override
  String get uiAppStockStockGoneHint => '可能在別的地方刪掉了。';

  @override
  String uiAppStockStockMenu(Object name) {
    return '$name 的更多動作';
  }

  @override
  String get uiAppStockRecordBuy => '記買進';

  @override
  String get uiAppStockRecordSell => '記賣出';

  @override
  String get uiAppStockRecordDividend => '記股利';

  @override
  String get uiAppStockRecords => '紀錄';

  @override
  String get uiAppStockNoRecords => '還沒有買賣或股利紀錄';

  @override
  String get uiAppStockRecordsFailed => '讀不到買賣和股利紀錄';

  @override
  String uiAppStockCountRecords(Object count) {
    return '$count 筆';
  }

  @override
  String uiAppStockBoughtShares(Object count) {
    return '買進 $count 股';
  }

  @override
  String uiAppStockSoldShares(Object count) {
    return '賣出 $count 股';
  }

  @override
  String get uiAppStockDayTrade => '現股當沖';

  @override
  String get uiAppStockDayTradeHint => '同一天、同一個帳戶先買再賣，交易稅減半';

  @override
  String get uiAppStockFromDividend => '股利產生';

  @override
  String get uiAppStockFromDividendHint => '這一筆是股利產生的，請從股利紀錄修改。';

  @override
  String get uiAppStockFree => '配股';

  @override
  String get uiAppStockCashDividend => '現金股利';

  @override
  String uiAppStockPlusShares(Object count) {
    return '配股 $count 股';
  }

  @override
  String uiAppStockReinvested(Object count) {
    return '再投入買 $count 股';
  }

  @override
  String get uiAppStockWaiting => '等入帳';

  @override
  String get uiAppStockBuy => '買進';

  @override
  String get uiAppStockSell => '賣出';

  @override
  String uiAppStockInCurrency(Object what, Object currency) {
    return '$what（$currency）';
  }

  @override
  String get uiAppStockPriceEach => '每股價格';

  @override
  String get uiAppStockPickStock => '選一檔股票';

  @override
  String get uiAppStockSellAll => '全部賣出';

  @override
  String get uiAppStockOneLot => '1 張（1,000 股）';

  @override
  String uiAppStockCloseOn(Object date, Object price) {
    return '用$date的價格 $price';
  }

  @override
  String uiAppStockUsePrice(Object price) {
    return '用現價 $price';
  }

  @override
  String get uiAppStockFee => '手續費';

  @override
  String get uiAppStockTax => '交易稅';

  @override
  String get uiAppStockAuto => '自動';

  @override
  String get uiAppStockAutoLater => '自動計算';

  @override
  String get uiAppStockBackToAuto => '改回自動';

  @override
  String get uiAppStockOldAccount => '原本的帳戶（已停用或刪除）';

  @override
  String uiAppStockAmountIs(Object amount) {
    return '成交 $amount';
  }

  @override
  String uiAppStockFeeIs(Object amount) {
    return '手續費 $amount';
  }

  @override
  String uiAppStockTaxIs(Object amount) {
    return '稅 $amount';
  }

  @override
  String get uiAppStockYouPay => '要付';

  @override
  String get uiAppStockYouGet => '會拿回';

  @override
  String get uiAppStockAboutOutcome => '大約賺賠';

  @override
  String get uiAppStockNeedStock => '選一檔股票';

  @override
  String get uiAppStockNeedShares => '輸入大於 0 的股數';

  @override
  String get uiAppStockNeedPrice => '輸入大於 0 的價格';

  @override
  String get uiAppStockFeeInvalid => '手續費要是 0 以上的數字';

  @override
  String get uiAppStockTaxInvalid => '交易稅要是 0 以上的數字';

  @override
  String uiAppStockTooMany(Object count) {
    return '超過持股，這天最多可以賣 $count 股';
  }

  @override
  String get uiAppStockLoadingRecords => '還在讀取之前的紀錄，讀到就會存';

  @override
  String get uiAppStockRecordsNeeded => '讀不到帳戶或之前的紀錄，要先讀到才能存。內容都留著，等一下再按一次。';

  @override
  String get uiAppStockFormLoadFailed => '讀不到帳戶或之前的紀錄，要先讀到才能存。';

  @override
  String uiAppStockSavedBuy(Object name, Object count) {
    return '已記 $name 買進 $count 股';
  }

  @override
  String uiAppStockSavedSell(Object name, Object count) {
    return '已記 $name 賣出 $count 股';
  }

  @override
  String uiAppStockSavedEdit(Object name) {
    return '已改好 $name';
  }

  @override
  String uiAppStockSavedDividend(Object name) {
    return '已記 $name 股利';
  }

  @override
  String get uiAppStockDeleteBuy => '刪除這筆買進？';

  @override
  String get uiAppStockDeleteSell => '刪除這筆賣出？';

  @override
  String uiAppStockDeleteTradeHint(
    Object name,
    Object date,
    Object count,
    Object price,
  ) {
    return '$name，$date，$count 股，每股 $price。股數、成本和損益會重新計算。';
  }

  @override
  String get uiAppStockBatchOffline => '連不上網路，還沒有刪。選取都留著，連線後再按一次。';

  @override
  String get uiAppStockBatchNotSent => '伺服器暫時沒有回應，還沒有刪。選取都留著，等一下再試一次。';

  @override
  String get uiAppStockBatchUnsure => '沒有收到回應，還不確定有沒有刪掉。請再按一次，會先查清楚，重複按結果也一樣。';

  @override
  String uiAppStockBatchStill(Object count) {
    return '沒有收到回應。剛查過，還有 $count 筆在帳上。選取都留著，請再按一次。';
  }

  @override
  String get uiAppStockBatchLedger => '這些是另一本帳本的紀錄，請先換回那本帳本再刪。';

  @override
  String uiAppStockBatchShort(Object name, Object count, Object date) {
    return '$name：選了 $count 筆買進，刪掉後 $date 的股數會不夠賣。';
  }

  @override
  String uiAppStockBatchDayTrade(Object name, Object date, Object count) {
    return '$name：$date 有現股當沖賣出，選到的 $count 筆買進要留著。';
  }

  @override
  String uiAppStockBatchOthers(Object count) {
    return '還有 $count 檔也一樣。';
  }

  @override
  String get uiAppStockBatchKept => '全部都沒有刪，選取都留著。';

  @override
  String get uiAppStockSaveUnsure =>
      '已經送出，但還不確定有沒有存好。先不要重新輸入，連線後按「查一下有沒有存好」，不會變成兩筆。';

  @override
  String get uiAppStockSaveAbsent => '剛才那次沒有存到。內容都留著，再按一次就會重新送出。';

  @override
  String get uiAppStockSaveOffline => '連不上網路，還沒有存。內容都留著，連線後再按一次。';

  @override
  String get uiAppStockSaveNotSent => '伺服器暫時沒有回應，還沒有存。內容都留著，等一下再試一次。';

  @override
  String get uiAppStockChangeUnsure => '還不確定有沒有改好。請再按一次，重複按結果也一樣。';

  @override
  String get uiAppStockChangedElsewhere => '這筆剛才在別的地方改過，所以沒有存。請關掉後重新打開再改。';

  @override
  String get uiAppStockGone => '這筆已經在別的地方刪掉了，沒有存到。';

  @override
  String get uiAppStockCheckAgain => '查一下有沒有存好';

  @override
  String get uiAppStockLeaveUnsure => '還不確定有沒有存好，要先離開嗎？';

  @override
  String get uiAppStockLeaveUnsureHint => '離開後請到紀錄看看，沒有的話再記一次。';

  @override
  String get uiAppStockLeave => '先離開';

  @override
  String get uiAppStockCashTotalHint => '填實際入帳的金額';

  @override
  String get uiAppStockGiftShares => '配股';

  @override
  String uiAppStockHeldThen(Object count) {
    return '這天有 $count 股';
  }

  @override
  String uiAppStockPerShare(Object amount) {
    return '平均每股 $amount 元';
  }

  @override
  String uiAppStockPerShareIn(Object amount) {
    return '平均每股 $amount';
  }

  @override
  String get uiAppStockPaidOn => '日期';

  @override
  String get uiAppStockPaidInto => '入款帳戶';

  @override
  String get uiAppStockNotFilled => '還沒填';

  @override
  String get uiAppStockNeedDividend => '現金股利和配股至少填一個';

  @override
  String get uiAppStockNeedPaidInto => '選股利入帳的帳戶';

  @override
  String get uiAppStockNeedReinvest => '填再買進的股數和價格，金額不能超過現金股利';

  @override
  String get uiAppStockReinvest => '用股利再買進';

  @override
  String get uiAppStockReinvestHint => '會自動加一筆買進';

  @override
  String get uiAppStockReinvestShares => '買進股數';

  @override
  String get uiAppStockReinvestPrice => '買進價格';

  @override
  String get uiAppStockEditDividend => '編輯股利';

  @override
  String get uiAppStockDeleteDividend => '刪除這筆股利？';

  @override
  String uiAppStockDeleteDividendHint(Object name, Object date, Object amount) {
    return '$name，$date，$amount。入帳帳戶的餘額會扣回這筆股利。';
  }

  @override
  String uiAppStockDeleteDividendGiftHint(
    Object name,
    Object date,
    Object amount,
  ) {
    return '$name，$date，$amount。這筆股利產生的買進也會一起刪掉，股數會變少。';
  }

  @override
  String get uiAppStockNeedSymbol => '輸入股票代號';

  @override
  String get uiAppStockTwSymbolWrong => '台股代號是 1 到 8 個數字或英文字母';

  @override
  String get uiAppStockUsSymbolWrong => '美股代號是英文字母開頭，例如 AAPL';

  @override
  String get uiAppStockSymbolMissing => '查不到這個代號，請確認有沒有打錯。名稱可以自己填。';

  @override
  String get uiAppStockStockType => '類型';

  @override
  String get uiAppStockStockTypeHint => '賣出時的交易稅率不同';

  @override
  String get uiAppStockStockTypeEditHint => '改類型後，沒有自己填過的交易稅會重新計算。';

  @override
  String get uiAppStockMarkDelisted => '標示為已下市';

  @override
  String get uiAppStockDelistHint => '之後不會再查股價';

  @override
  String get uiAppStockRelist => '取消已下市';

  @override
  String uiAppStockDelistedDone(Object name) {
    return '$name 標示為已下市，之後不會再查股價';
  }

  @override
  String uiAppStockRelistedDone(Object name) {
    return '$name 取消已下市，之後會再查股價';
  }

  @override
  String get uiAppStockDeleteStock => '刪除這檔股票';

  @override
  String uiAppStockDeleteStockTitle(Object name) {
    return '刪除 $name？';
  }

  @override
  String uiAppStockDeleteStockHint(Object trades, Object dividends) {
    return '$trades 筆買賣、$dividends 筆股利和它的定期定額會一起刪掉，不能復原。';
  }

  @override
  String get uiAppStockDeleteStockAll => '所有買賣、股利和它的定期定額會一起刪掉，不能復原。';

  @override
  String get uiAppStockAddPlan => '新增定期定額';

  @override
  String get uiAppStockEditPlan => '編輯定期定額';

  @override
  String get uiAppStockPlanAmount => '每次扣款';

  @override
  String get uiAppStockNeedPlanAmount => '輸入每次要扣的金額';

  @override
  String get uiAppStockStartsOn => '從哪天開始';

  @override
  String get uiAppStockPaidFrom => '從哪個帳戶扣';

  @override
  String get uiAppStockEveryDay => '每天';

  @override
  String uiAppStockEveryWeek(Object day) {
    return '每$day';
  }

  @override
  String uiAppStockEveryMonth(Object day) {
    return '每月 $day 日';
  }

  @override
  String uiAppStockEveryYear(Object date) {
    return '每年 $date';
  }

  @override
  String get uiAppStockWeekday1 => '週一';

  @override
  String get uiAppStockWeekday2 => '週二';

  @override
  String get uiAppStockWeekday3 => '週三';

  @override
  String get uiAppStockWeekday4 => '週四';

  @override
  String get uiAppStockWeekday5 => '週五';

  @override
  String get uiAppStockWeekday6 => '週六';

  @override
  String get uiAppStockWeekday7 => '週日';

  @override
  String uiAppStockEachTime(Object amount) {
    return '每次 $amount';
  }

  @override
  String uiAppStockNextOn(Object date) {
    return '下次 $date';
  }

  @override
  String get uiAppStockNextSoon => '等收盤價出來就會記下買進';

  @override
  String uiAppStockAboutShares(Object count) {
    return '照現價大約買 $count 股';
  }

  @override
  String uiAppStockPlanTooSmall(Object price) {
    return '現價 $price，這個金額買不到 1 股，那次就不會買。';
  }

  @override
  String uiAppStockWillCatchUp(Object count) {
    return '開始日在今天以前，會一次補記 $count 次買進。';
  }

  @override
  String uiAppStockSavedPlan(Object name) {
    return '已存好 $name 的定期定額';
  }

  @override
  String get uiAppStockDeletePlan => '刪除這個定期定額？';

  @override
  String uiAppStockDeletePlanHint(Object name, Object amount) {
    return '$name，每次 $amount。已經買進的紀錄會留著，之後不再買。';
  }

  @override
  String get uiAppStockPlansActive => '使用中';

  @override
  String get uiAppStockPlansPaused => '已暫停';

  @override
  String get uiAppStockPaused => '已暫停';

  @override
  String get uiAppStockPausedHint => '恢復後從下一次開始買，暫停期間的不會補買。';

  @override
  String uiAppStockPlanSwitch(Object name) {
    return '$name 定期定額';
  }

  @override
  String uiAppStockPlanPaused(Object name) {
    return '已暫停 $name 的定期定額';
  }

  @override
  String uiAppStockPlanResumed(Object name) {
    return '已恢復 $name 的定期定額';
  }

  @override
  String get uiAppStockNoPlans => '固定時間買進，會自動幫你記下來';

  @override
  String get uiAppStockNoPlansHint => '設定金額和日期，到了那天就照收盤價記一筆買進。';

  @override
  String get uiAppStockNoPlansNoStock => '先加入一檔股票，再設定定期定額。';

  @override
  String get uiAppStockNoPlansReadOnly => '這本帳本還沒有定期定額。';

  @override
  String get uiAppStockNext30Days => '接下來 30 天會扣';

  @override
  String get uiAppStockNothingComing => '沒有要扣的';

  @override
  String get uiAppStockAll => '全部';

  @override
  String get uiAppStockAllStocks => '全部股票';

  @override
  String get uiAppStockNoTrades => '還沒有買賣紀錄';

  @override
  String get uiAppStockNoTradesHint => '記下第一筆買進，就會列在這裡。';

  @override
  String uiAppStockMonth(Object month) {
    return '$month月';
  }

  @override
  String uiAppStockYearMonth(Object year, Object month) {
    return '$year 年 $month 月';
  }

  @override
  String uiAppStockYear(Object year) {
    return '$year 年';
  }

  @override
  String get uiAppStockEarlierYear => '前一年';

  @override
  String get uiAppStockLaterYear => '後一年';

  @override
  String get uiAppStockNoDividends => '還沒有股利紀錄';

  @override
  String get uiAppStockNoDividendsHint => '可以自己記，或自動查持有期間發過的股利。';

  @override
  String get uiAppStockNoDividendsReadOnly => '這本帳本還沒有股利紀錄。';

  @override
  String uiAppStockNoDividendYear(Object year) {
    return '$year 年還沒有股利';
  }

  @override
  String uiAppStockReceivedIn(Object year) {
    return '$year 年已領';
  }

  @override
  String get uiAppStockStillComing => '預計還會領 ';

  @override
  String get uiAppStockReceived => '已領';

  @override
  String get uiAppStockEstimated => '預估';

  @override
  String get uiAppStockEstimatedHint => '預估是照去年同一個月每股發的金額，乘上現在的股數。不是公司公告的。';

  @override
  String get uiAppStockByMonth => '每個月';

  @override
  String get uiAppStockSyncDividends => '自動查股利';

  @override
  String get uiAppStockSyncing => '正在查股利';

  @override
  String get uiAppStockSyncHint => '照你持有的期間，把發過的股利補進來';

  @override
  String get uiAppStockSyncingHint => '要幾分鐘，可以先看別頁';

  @override
  String uiAppStockSynced(Object count) {
    return '補了 $count 筆股利';
  }

  @override
  String get uiAppStockSyncedNone => '沒有要補的股利';

  @override
  String get uiAppStockSyncUnsure => '還沒收到結果，伺服器可能還在查。過幾分鐘往下拉更新看看。';

  @override
  String uiAppStockReviewCount(Object count) {
    return '$count 筆要你確認';
  }

  @override
  String get uiAppStockReviewHint => '自動查的時候沒有記下來';

  @override
  String get uiAppStockReviewTitle => '要確認的股利';

  @override
  String get uiAppStockNoSales => '還沒有賣出紀錄';

  @override
  String get uiAppStockNoSalesHint => '賣出股票後，賺賠會列在這裡。';

  @override
  String get uiAppStockByStock => '依個股';

  @override
  String get uiAppStockByYear => '依年份';

  @override
  String get uiAppStockBySale => '每一筆';

  @override
  String get uiAppStockAllYears => '全部年份';

  @override
  String uiAppStockSoldTimes(Object count) {
    return '賣出 $count 次';
  }

  @override
  String get uiAppStockFeeTitle => '手續費';

  @override
  String get uiAppStockTaxTitle => '賣出的交易稅';

  @override
  String get uiAppStockFeeRate => '手續費率';

  @override
  String get uiAppStockFeeDiscount => '折扣';

  @override
  String get uiAppStockFeeMinLot => '整股最低';

  @override
  String get uiAppStockFeeMinOdd => '零股最低';

  @override
  String get uiAppStockTaxStock => '股票';

  @override
  String get uiAppStockTaxEtf => 'ETF';

  @override
  String get uiAppStockTaxWarrant => '權證';

  @override
  String get uiAppStockTaxMin => '最低';

  @override
  String get uiAppStockZheUnit => '折';

  @override
  String get uiAppStockYuanUnit => '元';

  @override
  String uiAppStockFeeExample(Object fee, Object tax) {
    return '例如成交 100,000 元：手續費 $fee 元，賣出股票再加交易稅 $tax 元。';
  }

  @override
  String uiAppStockSettingPositive(Object most) {
    return '要大於 0，最多 $most';
  }

  @override
  String uiAppStockSettingRange(Object most) {
    return '要是 0 到 $most';
  }

  @override
  String uiAppStockSettingWhole(Object most) {
    return '要是 0 到 $most 的整數';
  }

  @override
  String get uiAppStockSettingsSaved => '已存好股票設定';

  @override
  String get uiAppStockDayPartialUnknown => '有股票的漲跌還沒有資料，沒有算進去';

  @override
  String uiAppStockDayGain(Object day) {
    return '$day賺賠';
  }

  @override
  String get uiAppStockDividendUnknown => '有外幣股利還沒有匯率，所以先不算總報酬';

  @override
  String uiAppStockNoRateHint(Object currency) {
    return '還沒有 $currency 的匯率，所以沒有算進總市值和總報酬。';
  }

  @override
  String get uiAppStockFalling => '由大到小';

  @override
  String get uiAppStockRising => '由小到大';

  @override
  String get uiAppStockFirstBuy => '記第一筆買進';

  @override
  String get uiAppStockAddOnly => '只加入股票';

  @override
  String get uiAppStockNotHeld => '目前沒有持股';

  @override
  String uiAppStockStockCount(Object count) {
    return '$count 檔';
  }

  @override
  String uiAppStockPricesNone(Object names) {
    return '查不到股價，都保留原本的價格：$names';
  }

  @override
  String get uiAppStockPricesOffline => '連不上網路，股價沒有更新';

  @override
  String uiAppStockAndMore(Object count) {
    return '等 $count 檔';
  }

  @override
  String get uiAppStockCostAll => '總成本';

  @override
  String get uiAppStockProfitRate => '帳面報酬率';

  @override
  String get uiAppStockAboutTwd => '約當台幣';

  @override
  String get uiAppStockPrice => '現價';

  @override
  String get uiAppStockUs => '美股';

  @override
  String uiAppStockDividendMonths(Object months) {
    return '$months配息';
  }

  @override
  String get uiAppStockNetFee => '已扣手續費';

  @override
  String get uiAppStockNetTax => '、稅';

  @override
  String uiAppStockEachPrice(Object price) {
    return '每股 $price';
  }

  @override
  String uiAppStockAllRecords(Object count) {
    return '看全部 $count 筆';
  }

  @override
  String uiAppStockCanSell(Object count) {
    return '最多可以賣 $count 股';
  }

  @override
  String uiAppStockCanSellLater(Object count) {
    return '之後還有賣出，這天最多可以賣 $count 股';
  }

  @override
  String get uiAppStockNothingToSell => '這天沒有持股可以賣';

  @override
  String uiAppStockAfterShares(Object count) {
    return '之後持有 $count 股';
  }

  @override
  String get uiAppStockStatusHint => '已下市的不會再查股價';

  @override
  String get offlineDraftsLogoutWarningTitle => '仍有未送出的草稿';

  @override
  String offlineDraftsLogoutWarningHint(Object count) {
    return '你有 $count 筆草稿尚未入帳。登出後草稿會保留在這台裝置，以同一個帳號登入時可以再次找到；它們不會自動入帳。';
  }

  @override
  String get uxBookkeeping => '記帳';

  @override
  String get uxReportOptions => '報表選項';

  @override
  String get uiAppInvest => '投資';

  @override
  String get uiAppReports => '報表';

  @override
  String get uiAppNavigation => '主要導覽';

  @override
  String get uiAppAddHint => '長按可選支出、收入或轉帳';

  @override
  String get uiAppAddReadOnly => '這本帳本是唯讀，不能記帳。可以切換到其他帳本，或請擁有者開放編輯。';

  @override
  String get uiAppLedgerShared => '共用帳本';

  @override
  String uiAppLedgerNow(Object name) {
    return '目前帳本：$name';
  }

  @override
  String uiAppAddToLedger(Object name) {
    return '記到$name';
  }

  @override
  String get uiAppEditNavTitle => '選擇底部的兩格';

  @override
  String get uiAppEditNavHint => '首頁、記一筆和更多的位置固定。沒選的項目都在「更多」裡。';

  @override
  String get uiAppNavLeft => '左邊';

  @override
  String get uiAppNavRight => '右邊';

  @override
  String get uiAppNavSwap => '左右對調';

  @override
  String get uiAppHideAmounts => '隱藏金額';

  @override
  String get uiAppShowAmounts => '顯示金額';

  @override
  String get uiAppAmountHidden => '金額已隱藏';

  @override
  String uiAppUp(Object amount) {
    return '上漲 $amount';
  }

  @override
  String uiAppDown(Object amount) {
    return '下跌 $amount';
  }

  @override
  String get uiAppUndo => '復原';

  @override
  String get uiAppRetry => '再試一次';

  @override
  String get uiAppDone => '完成';

  @override
  String get uiAppYesterday => '昨天';

  @override
  String get uiAppWeekdays => '週一,週二,週三,週四,週五,週六,週日';

  @override
  String get uiAppPickDate => '選擇日期';

  @override
  String get uiAppLoading => '讀取中';

  @override
  String uiAppRemoveFilter(Object name) {
    return '移除「$name」';
  }

  @override
  String get uiAppErrorTitle => '暫時讀不到資料';

  @override
  String get uiAppErrorBody => '你的資料沒有受影響。確認網路後再試一次。';

  @override
  String uiAppProgressUsed(Object used) {
    return '已用 $used%';
  }

  @override
  String uiAppProgressKept(Object kept) {
    return '固定支出先留 $kept%';
  }

  @override
  String uiAppProgressOver(Object over) {
    return '超出 $over%';
  }

  @override
  String get uiAppGainColor => '漲跌顏色';

  @override
  String get uiAppGainRed => '紅漲綠跌';

  @override
  String get uiAppGainGreen => '綠漲紅跌';

  @override
  String get uiAppChoose => '請選擇';

  @override
  String get uiAddSave => '存好';

  @override
  String get uiAddSaveEdit => '存好修改';

  @override
  String get uiAddEditExpense => '編輯支出';

  @override
  String get uiAddEditIncome => '編輯收入';

  @override
  String get uiAddEditTransfer => '編輯轉帳';

  @override
  String uiAddAmountIs(Object amount, Object currency) {
    return '金額 $amount $currency';
  }

  @override
  String get uiAddNeedAmount => '先輸入金額';

  @override
  String get uiAddNotPositive => '金額要大於 0';

  @override
  String get uiAddDivideByZero => '不能除以 0';

  @override
  String get uiAddTooBig => '金額超過上限';

  @override
  String get uiAddNowCommon => '這個時間常用';

  @override
  String get uiAddCommon => '常用分類';

  @override
  String get uiAddAllCategories => '全部分類';

  @override
  String get uiAddNeedCategory => '選一個分類';

  @override
  String get uiAddNoCategories => '還沒有可以選的子分類。到「更多」的「分類管理」新增後就能記帳。';

  @override
  String get uiAddNoChildren => '這個分類底下還沒有子分類';

  @override
  String get uiAddSearchCategory => '搜尋分類或店名';

  @override
  String get uiAddCategoryNotFound => '沒有符合的分類';

  @override
  String uiAddUsedAt(Object shop) {
    return '記過「$shop」';
  }

  @override
  String get uiAddPickAccount => '選擇帳戶';

  @override
  String get uiAddPickDate => '選日期';

  @override
  String get uiAddNote => '店名或備註';

  @override
  String get uiAddTags => '標籤';

  @override
  String get uiAddPhotos => '照片';

  @override
  String uiAddPhotoCount(Object count) {
    return '照片 $count';
  }

  @override
  String get uiAddScan => '掃收據';

  @override
  String get uiAddMore => '更多';

  @override
  String get uiAddExcludeHint => '不算進收支、預算和報表，帳戶餘額仍會變動';

  @override
  String get uiAddSearchTag => '搜尋或新增標籤';

  @override
  String uiAddCreateTag(Object name) {
    return '新增「$name」';
  }

  @override
  String get uiAddNoTags => '還沒有標籤，輸入名稱就能新增';

  @override
  String uiAddTagsFull(Object count) {
    return '一筆最多 $count 個標籤';
  }

  @override
  String get uiAddMorePhotos => '再加照片';

  @override
  String get uiAddViewPhoto => '看大圖';

  @override
  String get uiAddRemovePhoto => '移除照片';

  @override
  String get uiAddPhotoDenied => '沒有相機或相簿的權限。到手機的設定開啟後再試一次。';

  @override
  String get uiAddPhotosLost => '上次選的照片已經不在手機的暫存區，請重新加入。';

  @override
  String uiAddPhotosRejected(Object reason) {
    return '交易已經記好，但照片沒有上傳：$reason';
  }

  @override
  String uiAddAboutTwd(Object amount) {
    return '約 NT\$$amount';
  }

  @override
  String get uiAddSystemRate => '用系統匯率';

  @override
  String uiAddRate(Object rate) {
    return '匯率 $rate';
  }

  @override
  String uiAddRateManual(Object rate) {
    return '自訂匯率 $rate';
  }

  @override
  String uiAddFeeRate(Object rate) {
    return '手續費 $rate%';
  }

  @override
  String uiAddFeeManual(Object amount) {
    return '手續費 $amount';
  }

  @override
  String get uiAddRateTitle => '匯率與手續費';

  @override
  String get uiAddFeeInvalid => '手續費要是 0 以上的數字';

  @override
  String get uiAddSearchCurrency => '搜尋或輸入三個字母的代碼';

  @override
  String uiAddUseCurrency(Object currency) {
    return '使用 $currency';
  }

  @override
  String uiAddCurrencyFollowed(Object currency) {
    return '幣別跟著帳戶改成 $currency 了';
  }

  @override
  String uiAddCurrencyBack(Object currency) {
    return '改回 $currency';
  }

  @override
  String get uiAddFrom => '轉出';

  @override
  String get uiAddTo => '轉入';

  @override
  String get uiAddSwap => '轉出和轉入對調';

  @override
  String get uiAddNeedFrom => '選擇轉出帳戶';

  @override
  String get uiAddNeedTo => '選擇轉入帳戶';

  @override
  String get uiAddCrossCurrency => '兩個帳戶的幣別不同，請分開記一筆支出和一筆收入';

  @override
  String uiAddAfter(Object name) {
    return '轉出後 $name 剩下';
  }

  @override
  String get uiAddTransferLocked => '要換帳戶，請刪掉這筆轉帳後重新記。';

  @override
  String get uiAddTransferNoExtras => '轉帳不能加標籤和照片，剛才選的不會存進去。';

  @override
  String get uiAddContinuous => '連續記帳';

  @override
  String get uiAddContinuousOn => '連續記帳中';

  @override
  String uiAddTally(Object count) {
    return '已記 $count 筆';
  }

  @override
  String uiAddTallyDrafts(Object count) {
    return '草稿 $count 筆';
  }

  @override
  String uiAddSaved(Object item) {
    return '已記 $item';
  }

  @override
  String uiAddEdited(Object item) {
    return '已改好 $item';
  }

  @override
  String uiAddTodayTotal(Object amount) {
    return '今天共 $amount';
  }

  @override
  String uiAddUndone(Object item) {
    return '已復原 $item';
  }

  @override
  String get uiAddUndoGone => '這一筆已經不在帳上了';

  @override
  String get uiAddUndoOtherLedger => '已經換到別的帳本，沒有復原。切回原本的帳本後再刪除這一筆。';

  @override
  String get uiAddUndoFailed => '沒有復原成功，這一筆可能還在帳上。請到交易清單確認。';

  @override
  String get uiAddUnsure => '上次可能已經記好，目前無法確認。內容都留著，連線後再按一次「存好」，不會變成兩筆。';

  @override
  String uiAddLast(Object item) {
    return '上次還沒存：$item';
  }

  @override
  String get uiAddResume => '接續';

  @override
  String get uiAddOffline => '連不上伺服器，還不確定有沒有存到。內容都留著，連線後再按一次就好。';

  @override
  String get uiAddServerBusy => '伺服器暫時沒有回應。內容都留著，等一下再試一次。';

  @override
  String get uiAddRefused => '伺服器沒有接受這次的內容。請檢查金額、分類與帳戶，再試一次。';

  @override
  String get uiAddOddReply =>
      '收到的回應不對，可能是公共 Wi-Fi 要先登入。內容都留著，連上網路後再按一次，不會變成兩筆。';

  @override
  String get uiAddScanFailed => '沒有辨識成功，請自己輸入金額。';

  @override
  String get uiAddOtherLedger => '你已經換到別的帳本，這一筆記在原本的帳本。';

  @override
  String get uiAddEditGone => '這筆已經在別的地方刪掉了，沒有存到。';

  @override
  String get uiAddConflictTitle => '這筆剛才在別的地方改過';

  @override
  String get uiAddConflictHint => '先看現在的內容，再決定要留哪一個。';

  @override
  String get uiAddConflictLatest => '現在的內容';

  @override
  String get uiAddConflictMine => '你改的';

  @override
  String get uiAddConflictUseLatest => '改用現在的內容';

  @override
  String get uiAddConflictUseMine => '存我改的';

  @override
  String get uiAddDiscardTitle => '放棄這次的修改？';

  @override
  String get uiAddDiscard => '放棄修改';

  @override
  String get uiAddKeepEditing => '繼續編輯';

  @override
  String get uiAddKeyAdd => '加';

  @override
  String get uiAddKeySubtract => '減';

  @override
  String get uiAddKeyMultiply => '乘以';

  @override
  String get uiAddKeyDivide => '除以';

  @override
  String get uiAddKeyPoint => '小數點';

  @override
  String get uiAddKeyDelete => '刪除一個數字，長按全部清除';

  @override
  String get uiAddKeyDoubleZero => '兩個零';

  @override
  String get uiAddSuggested => '建議';

  @override
  String get uiAddStillLoading => '資料還在讀取，等一下再按一次。';

  @override
  String get uiAddLoadFailed => '讀不到帳戶和分類，現在還不能存。已經打的內容會留著。';

  @override
  String get uiAddOtherCurrency => '其他幣別';

  @override
  String get uiAddCurrencyCode => '三個字母的幣別代碼';

  @override
  String get uiAddNoAccount => '不指定帳戶';

  @override
  String get uiAppHomeReadOnly => '唯讀';

  @override
  String get uiAppHomeSearch => '搜尋交易';

  @override
  String get uiAppHomeTodo => '待處理';

  @override
  String uiAppHomeTodoCount(Object count) {
    return '待處理，$count 件';
  }

  @override
  String get uiAppHomeNetWorth => '總資產';

  @override
  String uiAppHomeUnpriced(Object count) {
    return '$count 檔股票沒有股價，沒算進去';
  }

  @override
  String uiAppHomeNoRate(Object codes) {
    return '$codes 沒有匯率，沒算進去';
  }

  @override
  String get uiAppHomeRecent => '最近交易';

  @override
  String get uiAppHomeAll => '全部';

  @override
  String get uiAppHomeSpending => '花在哪裡';

  @override
  String uiAppHomeTotal(Object amount) {
    return '共 $amount';
  }

  @override
  String uiAppHomeRowMore(Object amount) {
    return '多 $amount';
  }

  @override
  String uiAppHomeRowLess(Object amount) {
    return '少 $amount';
  }

  @override
  String uiAppHomeUpcoming(Object days) {
    return '接下來 $days 天';
  }

  @override
  String uiAppHomeInDays(Object days) {
    return '$days 天後';
  }

  @override
  String get uiAppHomeTomorrow => '明天';

  @override
  String get uiAppHomeCash => '現金與銀行';

  @override
  String get uiAppHomeStocks => '投資';

  @override
  String get uiAppHomeDebt => '信用卡欠款';

  @override
  String get uiAppHomeVsMonthEnd => '比上月底';

  @override
  String get uiAppHomeWorthMissing => '有些月份缺股價或匯率，沒有畫出來';

  @override
  String get uiAppHomeAccounts => '帳戶';

  @override
  String get uiAppHomeHeatmap => '每日消費';

  @override
  String get uiAppHomeHeatmapHint => '點一天看金額，再點一次看明細';

  @override
  String get uiAppHomeBookProfit => '帳面損益';

  @override
  String get uiAppHomeHoldings => '持股';

  @override
  String get uiAppHomeGoals => '目標';

  @override
  String get uiAppHomeFailed => '這一塊暫時讀不到';

  @override
  String get uiAppHomeEdit => '編輯首頁';

  @override
  String get uiAppHomeEditHint => '大數字、小卡和待處理固定在最上面。按住左邊的點可以拉動，也可以按上下鍵換順序。';

  @override
  String get uiAppHomeEditReset => '恢復預設';

  @override
  String uiAppHomeEditUp(Object name) {
    return '$name往上移';
  }

  @override
  String uiAppHomeEditDown(Object name) {
    return '$name往下移';
  }

  @override
  String uiAppHomeEditShow(Object name) {
    return '顯示$name';
  }

  @override
  String uiAppHomeEditDrag(Object name) {
    return '拉動$name';
  }

  @override
  String get uiAppHomeEditSavedHere => '先存在這台裝置，連上網路後會同步';

  @override
  String uiAppHomeStale(Object time) {
    return '更新失敗，先顯示 $time 的資料';
  }

  @override
  String uiAppHomeOffline(Object time) {
    return '沒有網路，先顯示 $time 的資料';
  }

  @override
  String uiAppHomeWaiting(Object time) {
    return '更新中，先顯示 $time 的資料';
  }

  @override
  String get uiAppHomeFirstFailed => '讀不到首頁，你的紀錄沒有受影響';

  @override
  String get uiAppOldServerTitle => '這裡還讀不到';

  @override
  String get uiAppOldServerBody =>
      '伺服器還是舊的版本，要等它更新才看得到這裡。你的資料都還在，請稍後再試，或請管理員更新。';

  @override
  String get uiAppOldServerAct => '伺服器還是舊的版本，還不能這樣做，什麼都沒有改變。請稍後再試，或請管理員更新。';

  @override
  String get uiAppFileUnreadable => '讀不到這個檔案，請重新選一次。';

  @override
  String get uiAppFileNoRoom => '檔案放不進這支手機，可能是空間不夠。清出一些空間後再試一次。';

  @override
  String get uiAppFileNotSaved => '檔案沒有存好。可能是空間不夠，或那個位置不能存。請換個位置再試一次。';

  @override
  String get uiAppFileNoScreen => '這支手機打不開選檔案的畫面。';

  @override
  String get uiAppOldServerHome =>
      '伺服器還是舊的版本，所以讀不到首頁。請稍後再試，或請管理員更新。記帳和其他頁面照常能用。';

  @override
  String uiAppOldServerStale(Object time) {
    return '伺服器還是舊的版本，這是 $time 的內容。請稍後再試，或請管理員更新。';
  }

  @override
  String get uiAppOldServerTotal => '伺服器還是舊的版本，暫時算不出總資產。帳戶和記帳照常能用。';

  @override
  String get uiAppHomeFirstOffline => '沒有網路，連上後會自動更新';

  @override
  String uiAppHomeCalc(Object month) {
    return '$month 月怎麼算的';
  }

  @override
  String get uiAppHomeCalcOpen => '看怎麼算的';

  @override
  String get uiAppHomeCalcBudget => '總預算';

  @override
  String get uiAppHomeBalance => '結餘';

  @override
  String uiAppHomeMonth(Object month) {
    return '$month 月';
  }

  @override
  String get uiAppHomeWorthYear => '近一年';

  @override
  String get uiAppHomeManageLedgers => '管理帳本';

  @override
  String get uxEditPrimaryNavigation => '編輯常用導覽';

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
  String get uxFindTool => '搜尋功能';

  @override
  String get uxNoToolMatches => '找不到符合的功能，換個關鍵字試試。';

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
  String get uiApiWho => '這一頁是給會寫程式、或在用自動化工具的人。只想記帳的話用不到，不用設定。';

  @override
  String get uiApiCopy => '複製';

  @override
  String get uiApiCopied => '已複製';

  @override
  String get uiApiKeptMyself => '我已經自己存好了';

  @override
  String get uiApiKeptClose => '存好了，關閉';

  @override
  String get uiApiLost => '沒收到回應，所以看不到這次的內容。再試一次會先把剛才可能建好的那一個作廢，再給你新的。';

  @override
  String get uiApiName => '名稱';

  @override
  String get uiApiNeedName => '請輸入名稱';

  @override
  String get uiApiCreated => '建立';

  @override
  String get uiApiLastUsed => '最後使用';

  @override
  String get uiApiNeverUsed => '還沒用過';

  @override
  String get uiApiExpires => '到期';

  @override
  String get uiApiNoExpiry => '不會到期';

  @override
  String uiApiLastUsedAt(Object time) {
    return '最後使用 $time';
  }

  @override
  String uiApiExpiresOn(Object date) {
    return '$date 到期';
  }

  @override
  String uiApiExpiresSoon(Object days) {
    return '$days 天後到期';
  }

  @override
  String get uiApiExpiresToday => '今天到期';

  @override
  String uiApiExpiredOn(Object date) {
    return '$date 已到期';
  }

  @override
  String get uiApiPeriod => '可以用多久';

  @override
  String get uiApiDays30 => '30 天';

  @override
  String get uiApiDays90 => '90 天';

  @override
  String get uiApiDays365 => '1 年';

  @override
  String get uiApiCustom => '自己選日期';

  @override
  String get uiApiUntil => '用到哪一天';

  @override
  String get uiApiNeedDate => '請選今天以後的日期';

  @override
  String uiApiPast(Object count) {
    return '已經不能用的（$count）';
  }

  @override
  String get uiApiRevoked => '已撤銷';

  @override
  String get uiApiRevoke => '撤銷';

  @override
  String get uiApiTokenTitle => 'API 權杖';

  @override
  String get uiApiTokenIntro => '像一把鑰匙，讓你自己的程式讀寫記帳資料。每把只給需要的權限。';

  @override
  String get uiApiTokenAdd => '新增權杖';

  @override
  String get uiApiTokenEmpty => '還沒有權杖';

  @override
  String get uiApiTokenNameHint => '寫給誰用的，之後才認得出來，例如「家裡的自動化」。';

  @override
  String get uiApiTokenCanRead => '可以看';

  @override
  String get uiApiTokenCanWrite => '可以改';

  @override
  String get uiApiTokenNeedScope => '至少勾一個';

  @override
  String get uiApiTokenCreate => '建立權杖';

  @override
  String get uiApiTokenOnce => '權杖建好了，現在就複製';

  @override
  String get uiApiTokenOnceHint =>
      '這串文字只會出現這一次，關掉後誰都看不到。拿到它的人就能讀寫你勾選的資料，不要貼給別人。';

  @override
  String get uiApiTokenScopes => '可以做什麼';

  @override
  String get uiApiTokenStarts => '開頭';

  @override
  String get uiApiTokenRevokeTitle => '撤銷這個權杖？';

  @override
  String get uiApiTokenRevokeEffect => '用這個權杖的程式會立刻連不上。';

  @override
  String get uiApiTokenRevokeKeep => '已經記好的帳都不受影響。';

  @override
  String get uiApiTokenRevokeNoUndo => '撤銷後不能恢復，要用就得重新建立一個。';

  @override
  String uiApiTokenRevokeDone(Object name) {
    return '已撤銷「$name」';
  }

  @override
  String get uiApiHookTitle => 'Webhook';

  @override
  String get uiApiHookIntro => '交易有變動時，主動通知你的程式。';

  @override
  String get uiApiHookAdd => '新增 Webhook';

  @override
  String get uiApiHookEdit => '編輯 Webhook';

  @override
  String get uiApiHookEmpty => '還沒有 Webhook';

  @override
  String get uiApiHookUrl => '通知到哪個網址';

  @override
  String get uiApiHookUrlHint => '要用 https:// 開頭，而且從網路上連得到，不能是家裡或公司內部的網址。';

  @override
  String get uiApiHookNeedUrl => '請輸入網址';

  @override
  String get uiApiHookBadUrl => '網址要用 https:// 開頭';

  @override
  String get uiApiHookEvents => '什麼時候通知';

  @override
  String get uiApiHookNeedEvent => '至少勾一個';

  @override
  String get uiApiHookCreated => '新增交易時';

  @override
  String get uiApiHookUpdated => '修改交易時';

  @override
  String get uiApiHookDeleted => '刪除交易時';

  @override
  String get uiApiHookCreate => '建立 Webhook';

  @override
  String get uiApiHookSaved => '已改好';

  @override
  String get uiApiHookOnce => 'Webhook 建好了，現在就複製密鑰';

  @override
  String get uiApiHookOnceHint => '密鑰只會出現這一次。你的程式用它確認通知真的是 AssetPilot 送的。';

  @override
  String get uiApiHookSecret => '簽章密鑰';

  @override
  String get uiApiHookHow => '怎麼確認是 AssetPilot 送的';

  @override
  String get uiApiHookHow1 => '每次通知都帶這個標頭：';

  @override
  String get uiApiHookHow2 =>
      '把 t 的數字、一個半形句點、收到的原始內容接起來，用密鑰算 HMAC-SHA256，結果要和 v1 相同。';

  @override
  String get uiApiHookHow3 => 't 和現在差超過 5 分鐘就不要收，避免有人重送舊的通知。';

  @override
  String uiApiHookOk(Object time) {
    return '上次送到 $time';
  }

  @override
  String uiApiHookBad(Object time) {
    return '上次沒送到 $time';
  }

  @override
  String get uiApiHookNever => '還沒送過';

  @override
  String get uiApiHookOff => '已停用';

  @override
  String get uiApiHookOn => '送出通知';

  @override
  String get uiApiHookOnHint => '關掉後不再送，排隊中的也會取消。';

  @override
  String get uiApiHookRecent => '最近送出的';

  @override
  String get uiApiHookNone => '還沒有送過。交易有變動時就會出現在這裡。';

  @override
  String get uiApiHookRetry => '沒送到會自動再試，最多 5 次，不用自己重送。';

  @override
  String get uiApiHookSent => '送到了';

  @override
  String get uiApiHookWaiting => '等一下再試';

  @override
  String get uiApiHookQueued => '等著送出';

  @override
  String get uiApiHookFailed => '沒送到';

  @override
  String uiApiHookTries(Object count) {
    return '試了 $count 次';
  }

  @override
  String get uiApiHookWhyRedirect => '對方把網址轉到別的地方。請直接填最後的網址。';

  @override
  String uiApiHookWhyRefused(Object code) {
    return '對方拒絕，可能是需要登入或沒有權限（$code）。';
  }

  @override
  String uiApiHookWhyMissing(Object code) {
    return '對方說沒有這個網址（$code）。請檢查網址。';
  }

  @override
  String uiApiHookWhyRejected(Object code) {
    return '對方不接受這個通知（$code）。';
  }

  @override
  String uiApiHookWhyBroken(Object code) {
    return '對方的伺服器出錯（$code）。';
  }

  @override
  String get uiApiHookWhySlow => '對方太久沒有回應。';

  @override
  String get uiApiHookWhyHost => '找不到這個網址的主機。請檢查網址。';

  @override
  String get uiApiHookWhyPrivate => '網址指向內部網路，為了安全不會送出。';

  @override
  String get uiApiHookWhySecret => '密鑰讀不出來了。請刪除這個 Webhook，再重新建立。';

  @override
  String get uiApiHookWhyStopped => '這個 Webhook 停用了，所以沒有送。';

  @override
  String get uiApiHookWhyCertificate => '對方網站的安全憑證有問題。';

  @override
  String get uiApiHookWhyUnreachable => '連不上對方的伺服器。';

  @override
  String get uiApiHookDelTitle => '刪除這個 Webhook？';

  @override
  String get uiApiHookDelEffect => '之後有交易變動，不會再通知這個網址。';

  @override
  String get uiApiHookDelLog => '送出的紀錄也會一起刪除，不能復原。';

  @override
  String get uiApiHookDelDone => '已刪除 Webhook';

  @override
  String get uiAppApiCopyFailed => '沒有複製到。請長按上面的文字，選起來自己複製。';

  @override
  String get uiAppApiSecretCopyFailed => '沒有複製到。再按一次，還是不行就自己抄下來。';

  @override
  String get featuresInvoicesTitle => '發票';

  @override
  String uiInvoicesPeriod(Object year, Object from, Object to) {
    return '$year 年 $from–$to 月';
  }

  @override
  String get uiInvoicesOffline => '現在沒有網路，還沒有送出。連上網路後再試一次。';

  @override
  String get uiInvoicesServerFailed => '伺服器暫時沒有回應，還沒有改。請稍後再試一次。';

  @override
  String get uiInvoicesNotSaved => '確認過了，剛才那次沒有存進去。請再試一次。';

  @override
  String get uiInvoicesUnsure => '沒收到回應，不確定有沒有存好。連上網路後再試一次，不會重複。';

  @override
  String get uiInvoicesNone => '還沒有發票';

  @override
  String get uiInvoicesAllDone => '發票都對好了';

  @override
  String uiInvoicesSkippedOf(Object count) {
    return '另外 $count 張放在「不處理」，不算在待確認裡。';
  }

  @override
  String get uiInvoicesStart => '開始確認';

  @override
  String get uiInvoicesStale => '暫時讀不到最新的發票，下面是之前讀到的內容。';

  @override
  String get uiInvoicesTabTodo => '待確認';

  @override
  String get uiInvoicesTabLinked => '已綁定';

  @override
  String get uiInvoicesTabSkipped => '不處理';

  @override
  String get uiInvoicesTabAll => '全部';

  @override
  String get uiInvoicesSearch => '搜尋店名、號碼、金額';

  @override
  String get uiInvoicesPeriodFilter => '期別';

  @override
  String get uiInvoicesEveryPeriod => '所有期別';

  @override
  String uiInvoicesFound(Object count) {
    return '找到 $count 張';
  }

  @override
  String uiInvoicesSearching(Object count) {
    return '正在讀取更早的發票…目前找到 $count 張';
  }

  @override
  String uiInvoicesShown(Object count, Object total) {
    return '已顯示 $count 張，共 $total 張';
  }

  @override
  String get uiInvoicesMore => '再看 50 張';

  @override
  String get uiInvoicesStatusLinked => '已綁定支出';

  @override
  String get uiInvoicesStatusCovered => '整張用禮券付清';

  @override
  String get uiInvoicesStatusSkipped => '你選了不處理';

  @override
  String get uiInvoicesStatusZero => '總額 0 元，不用綁定';

  @override
  String get uiInvoicesStatusNo_match => '找不到同一天、同金額的支出';

  @override
  String get uiInvoicesStatusMultiple_matches => '同一天有好幾筆同金額，要你選';

  @override
  String get uiInvoicesStatusReleased => '解除過綁定，要你選';

  @override
  String get uiInvoicesStatusPending => '等你確認是哪一筆';

  @override
  String get uiInvoicesEmptyTodo => '都確認完了';

  @override
  String get uiInvoicesEmptyTodoHint => '拿到新發票時，對不上的會出現在這裡。';

  @override
  String get uiInvoicesEmptyLinked => '還沒有綁定的發票';

  @override
  String get uiInvoicesEmptyLinkedHint => '發票綁到支出後，會列在這裡。';

  @override
  String get uiInvoicesEmptySkipped => '沒有不處理的發票';

  @override
  String get uiInvoicesEmptySkippedHint => '選了不處理的發票會放在這裡，隨時可以找回來。';

  @override
  String get uiInvoicesEmptyAll => '還沒有發票';

  @override
  String get uiInvoicesEmptyAllHint => '更新發票後會列在這裡。';

  @override
  String get uiInvoicesEmptyNothing => '還沒有發票';

  @override
  String get uiInvoicesEmptyNothingHint => '選一期，按「更新發票」就會拿到。';

  @override
  String get uiInvoicesEmptyFiltered => '沒有符合的發票';

  @override
  String get uiInvoicesEmptyClear => '清除搜尋與期別';

  @override
  String get uiInvoicesSharedTitle => '發票只在個人帳本';

  @override
  String get uiInvoicesSharedHint => '電子發票是你個人的，共用帳本的成員看不到。切換到個人帳本就能處理。';

  @override
  String get uiInvoicesSharedSwitch => '切換到個人帳本';

  @override
  String get uiInvoicesSyncPeriod => '要更新哪一期';

  @override
  String get uiInvoicesSyncStart => '更新發票';

  @override
  String get uiInvoicesSyncBusy => '正在向發票存摺拿資料，可能要一兩分鐘。離開這一頁也會繼續做完。';

  @override
  String uiInvoicesSyncDone(Object period, Object count) {
    return '$period多了 $count 張發票';
  }

  @override
  String uiInvoicesSyncNothing(Object period) {
    return '$period沒有新的發票';
  }

  @override
  String uiInvoicesSyncMatched(Object count) {
    return '有 $count 張自動綁到同一天、同金額的支出。';
  }

  @override
  String get uiInvoicesSyncRunning => '正在更新中';

  @override
  String get uiInvoicesSyncRunningHint => '另一個分頁或裝置已經開始更新。等一下再回來看清單。';

  @override
  String get uiInvoicesSyncUnsure => '沒收到回應，不確定有沒有更新完';

  @override
  String get uiInvoicesSyncUnsureHint => '伺服器可能還在做。過一兩分鐘再看清單，或再更新一次，不會重複。';

  @override
  String uiInvoicesSyncFailed(Object period) {
    return '$period的發票沒有更新';
  }

  @override
  String get uiInvoicesSettingsOpen => '發票設定';

  @override
  String get uiInvoicesSettingsTitle => '發票設定';

  @override
  String get uiInvoicesSettingsSave => '存好設定';

  @override
  String get uiInvoicesSettingsSaved => '發票設定已存好';

  @override
  String get uiInvoicesSettingsLoadFailed => '讀不到發票存摺的連線狀態，暫時不能更新發票。';

  @override
  String get uiInvoicesSettingsUnsure => '沒收到回應，不確定有沒有存好。連上網路後再存一次。';

  @override
  String get uiInvoicesSettingsServerTitle => '這台伺服器還不能連發票存摺';

  @override
  String get uiInvoicesSettingsServerHint => '需要管理員先在伺服器設定加密金鑰。已經有的發票仍然可以綁定。';

  @override
  String get uiInvoicesSettingsConnectTitle => '還沒有連上發票存摺';

  @override
  String get uiInvoicesSettingsConnectHint => '連上之後，載具裡的發票會自動拿來和支出配對。';

  @override
  String get uiInvoicesSettingsConnect => '設定連線';

  @override
  String get uiInvoicesSettingsToken => '發票存摺唯讀金鑰';

  @override
  String get uiInvoicesSettingsTokenSaved => '已經存好了';

  @override
  String get uiInvoicesSettingsTokenPlaceholder => 'inv_…';

  @override
  String get uiInvoicesSettingsTokenHint => '在發票存摺 App 建立。只能讀取發票，不能改你的資料。';

  @override
  String get uiInvoicesSettingsTokenKeep => '留白就沿用原本的金鑰。';

  @override
  String get uiInvoicesSettingsMethod => '新發票的品項金額怎麼算';

  @override
  String get uiInvoicesSettingsProportionalHint => '有折抵時，依品項價格的比例分到每一項。';

  @override
  String get uiInvoicesSettingsManualHint => '每一項實付多少，由你自己填。';

  @override
  String get uiInvoicesSettingsDisconnect => '解除連線';

  @override
  String get uiInvoicesSettingsDisconnectAsk => '解除發票存摺的連線？';

  @override
  String get uiInvoicesSettingsDisconnectHint =>
      '之後不會再拿到新發票。已經拿到的發票和綁定都會留著。想再連上時，要重新貼一次金鑰。';

  @override
  String get uiInvoicesSettingsDisconnected => '已解除連線，原本的發票都還在';

  @override
  String get uiInvoicesPanelDecide => '確認發票';

  @override
  String get uiInvoicesPanelTitle => '發票明細';

  @override
  String uiInvoicesPosition(Object at, Object of) {
    return '第 $at 張，共 $of 張待確認';
  }

  @override
  String get uiInvoicesGone => '這張發票已經不在了';

  @override
  String get uiInvoicesGoneHint => '可能在別的裝置刪掉了。關上後再看一次清單。';

  @override
  String get uiInvoicesLoadFailed => '讀不到這張發票';

  @override
  String get uiInvoicesNoNote => '沒有寫備註';

  @override
  String get uiInvoicesLinkedTo => '綁到這筆支出';

  @override
  String get uiInvoicesOpenExpense => '看這筆支出';

  @override
  String get uiInvoicesMatchTitle => '是哪一筆支出？';

  @override
  String get uiInvoicesMatchBest => '最可能是這一筆';

  @override
  String get uiInvoicesMatchNone => '前 3 天到後 7 天都沒有像的支出。可能還沒記，可以記成新的一筆。';

  @override
  String get uiInvoicesMatchBind => '綁到這一筆';

  @override
  String get uiInvoicesMatchBindShort => '綁定';

  @override
  String uiInvoicesMatchBindTo(Object name) {
    return '綁到「$name」';
  }

  @override
  String get uiInvoicesMatchOther => '都不是，用日期找';

  @override
  String get uiInvoicesMatchFind => '用日期找別的支出';

  @override
  String get uiInvoicesMatchLooking => '正在找…';

  @override
  String get uiInvoicesWhySameDay => '同一天';

  @override
  String uiInvoicesWhyLater(Object count) {
    return '晚 $count 天記帳';
  }

  @override
  String uiInvoicesWhyEarlier(Object count) {
    return '早 $count 天記帳';
  }

  @override
  String get uiInvoicesWhySameAmount => '金額一樣';

  @override
  String uiInvoicesWhyLess(Object amount) {
    return '少 $amount，可能用了折抵';
  }

  @override
  String uiInvoicesWhyMore(Object amount) {
    return '多 $amount';
  }

  @override
  String get uiInvoicesWhySameShop => '店名相同';

  @override
  String uiInvoicesBound(Object shop, Object date, Object amount) {
    return '$shop的發票已綁到 $date 的 $amount';
  }

  @override
  String uiInvoicesUndone(Object shop) {
    return '已復原，$shop的發票回到待確認';
  }

  @override
  String uiInvoicesReboundUndone(Object shop) {
    return '已復原，$shop的發票綁回原本的支出';
  }

  @override
  String get uiInvoicesUndoUnsure => '沒收到回應，不確定有沒有復原。請看這張發票現在的狀態。';

  @override
  String uiInvoicesUnbound(Object shop) {
    return '$shop的發票已解除綁定，支出還在';
  }

  @override
  String get uiInvoicesMoveOpen => '改綁別筆';

  @override
  String get uiInvoicesMoveCancel => '不改了';

  @override
  String get uiInvoicesSkipButton => '不處理';

  @override
  String uiInvoicesSkipDone(Object shop) {
    return '$shop的發票移到「不處理」';
  }

  @override
  String get uiInvoicesSkipTitle => '你選了不處理';

  @override
  String get uiInvoicesSkipHint => '沒有記帳，也沒有刪掉發票。之後改變主意，隨時可以放回待確認。';

  @override
  String get uiInvoicesSkipBack => '放回待確認';

  @override
  String uiInvoicesSkipUndone(Object shop) {
    return '$shop的發票放回待確認了';
  }

  @override
  String get uiInvoicesCoveredTitle => '整張用禮券付清';

  @override
  String get uiInvoicesCoveredHint => '沒有實際付錢，所以不用綁定支出。要改的話，打開下面的「付款與品項分類」。';

  @override
  String get uiInvoicesZeroTitle => '總額是 0 元';

  @override
  String get uiInvoicesZeroHint => '沒有付錢，不用綁定支出。';

  @override
  String get uiInvoicesRecordOpen => '記成新的一筆';

  @override
  String get uiInvoicesRecordTitle => '記成新的一筆支出';

  @override
  String get uiInvoicesRecordHint => '記好之後會自動綁上這張發票。';

  @override
  String get uiInvoicesRecordFilled => '分類和帳戶照你上次在這家店的紀錄填好了，記好之後會自動綁上這張發票。';

  @override
  String get uiInvoicesRecordAmount => '實付金額';

  @override
  String get uiInvoicesRecordAmountHint => '用了折抵就改成真正付的錢。';

  @override
  String get uiInvoicesRecordAmountWrong => '請填大於 0 的整數金額';

  @override
  String get uiInvoicesRecordDate => '日期';

  @override
  String get uiInvoicesRecordNote => '備註';

  @override
  String get uiInvoicesRecordCategory => '分類';

  @override
  String get uiInvoicesRecordNoCategory => '先不分類';

  @override
  String get uiInvoicesRecordAccount => '帳戶';

  @override
  String get uiInvoicesRecordNoAccount => '先不選帳戶';

  @override
  String get uiInvoicesRecordSave => '存好並綁定';

  @override
  String uiInvoicesRecordDone(Object name, Object amount) {
    return '已記好 $name $amount，也綁上發票了';
  }

  @override
  String get uiInvoicesRecordUndone => '已復原，剛記的那一筆刪掉了';

  @override
  String get uiInvoicesRecordUnsure =>
      '沒收到回應，不確定有沒有記好。內容都留著，連上網路後再按一次「存好並綁定」，不會記成兩筆。';

  @override
  String get uiInvoicesRecordOtherLedger => '已經換到別的帳本，沒有記。請切回個人帳本再試一次。';

  @override
  String uiInvoicesRecordNotBound(Object reason) {
    return '這一筆已經記好了，只是還沒綁上發票。$reason';
  }

  @override
  String get uiInvoicesRecordBindAgain => '再綁一次';

  @override
  String get uiInvoicesPayTitle => '付款與品項分類';

  @override
  String get uiInvoicesPayPending => '有金額要確認';

  @override
  String get uiInvoicesPayUnallocated => '還沒分到品項：';

  @override
  String get uiInvoicesPayVoucherHint => '用禮券或點數折掉的錢，沒有就留白。';

  @override
  String get uiInvoicesPayCovered => '整張都用禮券付清';

  @override
  String get uiInvoicesPayCoveredHint => '沒有實際付錢，不用綁定支出。每台裝置都看得到。';

  @override
  String get uiInvoicesPayProportional => '依價格比例分';

  @override
  String get uiInvoicesPayManual => '自己填';

  @override
  String get uiInvoicesPayBindFirst => '綁到支出、知道實際付了多少之後，才能填每一項的金額。';

  @override
  String get uiInvoicesPaySum => '已填';

  @override
  String get uiInvoicesPayWholeVoucher => '禮券折抵請填整數金額';

  @override
  String get uiInvoicesPayMustAddUp => '每個品項都要填整數金額，加起來要等於實際付的錢';

  @override
  String get uiInvoicesPaySave => '存好修改';

  @override
  String get uiInvoicesPaySaved => '付款與品項分類已存好';

  @override
  String get featuresInvoicesUnknownSeller => '店家未提供';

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
  String get featuresInvoicesTransactionDate => '支出日期';

  @override
  String get featuresInvoicesNoExpenses => '這天沒有可綁定的支出';

  @override
  String get featuresInvoicesAllocationMethod => '這張發票的分攤方式';

  @override
  String get featuresInvoicesNoItems => '店家未提供品項明細，支出按原交易分類計入。';

  @override
  String get featuresInvoicesPendingAllocation => '請確認各品項實付，完成前以原交易分類計入。';

  @override
  String get featuresInvoicesUseTransactionCategory => '沿用原交易分類';

  @override
  String get featuresInvoicesSaved => '已儲存';

  @override
  String get asyncStateFailedTitle => '暫時無法載入';

  @override
  String get asyncStateFailedHint => '你的資料都還在，可能是伺服器暫時沒有回應。';

  @override
  String get asyncStateOfflineTitle => '連不上網路';

  @override
  String get asyncStateOfflineHint => '你的資料都還在。確認網路連線後再試一次。';

  @override
  String get asyncStateForbiddenTitle => '沒有權限';

  @override
  String get uiCoreToday => '今天';

  @override
  String get uiCoreYesterday => '昨天';

  @override
  String get uiCoreOptional => '選填';

  @override
  String get uiCoreErrorHint => '你的資料都還在，可能是網路或伺服器暫時沒有回應。';

  @override
  String get uiGuideMore => '更多教學';

  @override
  String get uiGuideReplay => '重播動畫';

  @override
  String get uiGuidePlay => '播放示範';

  @override
  String get uiGuidePrevious => '上一步';

  @override
  String get uiGuideBack => '回到入門教學';

  @override
  String get uiGuideExample => '示範資料，不會寫入帳本';

  @override
  String get uiGuidePractice => '試記午餐';

  @override
  String get uiGuideDone => '已試記';

  @override
  String get uiGuideTitle => '使用教學';

  @override
  String get uiGuideSearch => '搜尋教學';

  @override
  String get uiGuideAll => '全部';

  @override
  String get uiGuideComplete => '標為已學';

  @override
  String get uiGuideCompleted => '已學完';

  @override
  String get uiGuideEmpty => '找不到相關教學，試試其他關鍵字。';

  @override
  String get uiGuideProgress => '已學';

  @override
  String get uiGuideNextLesson => '下一課';

  @override
  String get uiGuidePrevLesson => '上一課';

  @override
  String get uiGuideTopics => '教學目錄';

  @override
  String get uiGuideWeb => '網頁';

  @override
  String get uiGuideApp => 'App';

  @override
  String get uiGuideResult => '確認結果';

  @override
  String get uiGuideReset => '取消已學';

  @override
  String get uiGuideClearSearch => '清除搜尋';

  @override
  String get uiGuideProgressUnavailable => '目前無法保存教學進度，請稍後再試。';

  @override
  String uiLedgersJoinFrom(Object name, Object ledger) {
    return '$name 邀請你一起記「$ledger」';
  }

  @override
  String get uiLedgersJoinCanEditor => '加入後，你可以記帳和修改。';

  @override
  String get uiLedgersJoinCanViewer => '加入後，你只能看，不能新增或修改。';

  @override
  String get uiLedgersJoinSeen => '帳本裡的人會看到你的名字和信箱。你的個人帳本還是只有你看得到。';

  @override
  String uiLedgersJoinUntil(Object when) {
    return '$when 到期';
  }

  @override
  String uiLedgersJoinSoon(Object when) {
    return '快到期了，$when 之後就不能用。';
  }

  @override
  String get uiLedgersJoinLater => '晚點再說';

  @override
  String get uiLedgersJoinLaterDone => '邀請還留著，在「待處理」裡找得到';

  @override
  String uiLedgersJoinMore(Object count) {
    return '還有 $count 個邀請';
  }

  @override
  String get uiLedgersJoinLook => '看邀請';

  @override
  String get uiLedgersJoinReading => '正在讀取邀請…';

  @override
  String get uiLedgersJoinUnread => '現在讀不到這個邀請。';

  @override
  String get uiLedgersJoinDecline => '拒絕';

  @override
  String uiLedgersJoinDeclineName(Object ledger) {
    return '拒絕「$ledger」的邀請';
  }

  @override
  String get uiLedgersJoinDeclineTitle => '拒絕這個邀請？';

  @override
  String get uiLedgersJoinDeclineGone => '邀請會從你這裡消失，也不會再提醒';

  @override
  String get uiLedgersJoinDeclineTold => '對方會看到你選擇不加入';

  @override
  String get uiLedgersJoinDeclineAgain => '改變主意的話，請對方再邀請一次';

  @override
  String get uiLedgersJoinDeclineAction => '拒絕邀請';

  @override
  String uiLedgersJoinDeclined(Object ledger) {
    return '已拒絕「$ledger」的邀請';
  }

  @override
  String get uiLedgersJoinDeclineUnsure => '沒收到回應，不確定有沒有拒絕。邀請還在的話，再按一次就好。';

  @override
  String get uiLedgersJoinWrongAsk => '想用現在這個帳號加入，就把信箱傳給對方，請對方改邀請這個信箱。';

  @override
  String get uiLedgersJoinRelay => '你用 Apple 的「隱藏我的電子郵件」登入，所以信箱和邀請上的不一樣。';

  @override
  String get uiLedgersJoinSwitch => '換帳號登入';

  @override
  String get uiLedgersJoinCopyMine => '複製我的信箱';

  @override
  String get uiLedgersJoinExpiredTitle => '這個邀請過期了';

  @override
  String uiLedgersJoinExpired(Object when, Object ledger, Object name) {
    return '$when 到期的。想加入「$ledger」，請 $name 再邀請一次。';
  }

  @override
  String get uiLedgersJoinRevokedTitle => '這個邀請收回了';

  @override
  String uiLedgersJoinRevoked(Object ledger, Object name) {
    return '想加入「$ledger」的話，先問問 $name。';
  }

  @override
  String get uiLedgersJoinBrokenTitle => '這個連結不完整';

  @override
  String get uiLedgersJoinBroken => '網址可能被切斷了。不用找連結，用收到邀請的信箱登入，邀請會自己出現。';

  @override
  String get uiLedgersJoinOpen => '打開這本帳';

  @override
  String get uiLedgersJoinNoneTitle => '這個信箱沒有等待中的邀請';

  @override
  String uiLedgersJoinNone(Object email) {
    return '你現在用 $email 登入。邀請可能寄到你的另一個信箱，或已經過期、被收回。';
  }

  @override
  String uiLedgersWelcomeTitle(Object ledger) {
    return '你加入「$ledger」了';
  }

  @override
  String get uiLedgersWelcomeEditor => '現在記的帳會放進這本，大家都看得到。要記自己的，從左上角換回個人帳本。';

  @override
  String get uiLedgersWelcomeViewer => '你看得到這本帳全部的內容，不能新增或修改。要記自己的，從左上角換回個人帳本。';

  @override
  String get uiLedgersWelcomeMembers => '看有誰';

  @override
  String get uiLedgersInviteTooSoon => '今天已經寄給這個信箱好幾次了，明天再寄。急的話，把文字複製起來自己傳。';

  @override
  String get uiLedgersSentTitle => '邀請好了，跟對方說一聲';

  @override
  String uiLedgersSentBody(Object email) {
    return '信寄到 $email 了。對方用這個信箱登入就看得到邀請，不一定要點信。';
  }

  @override
  String uiLedgersSentNoMail(Object email) {
    return '邀請建立好了，但信沒有寄出去。對方用 $email 登入還是看得到，請把下面的文字傳給對方。';
  }

  @override
  String get uiLedgersShareTitle => '再提醒對方一次';

  @override
  String uiLedgersShareBody(Object email) {
    return '對方用 $email 登入，就會看到邀請。';
  }

  @override
  String get uiLedgersShareLabel => '傳給對方的文字';

  @override
  String uiLedgersShareText(Object ledger, Object email, Object url) {
    return '我在 AssetPilot 邀請你一起記「$ledger」。用 $email 登入，就會看到邀請：\n$url';
  }

  @override
  String get uiLedgersShareLine => '用 LINE 傳';

  @override
  String get uiLedgersShareCopy => '複製文字';

  @override
  String get uiLedgersShareCopied => '複製好了，貼給對方就可以';

  @override
  String get uiLedgersShareMore => '用別的方式傳';

  @override
  String get uiLedgersShareMail => '再寄一次信';

  @override
  String get uiLedgersShareSafe => '只有用這個信箱登入的人能加入，轉傳出去也不會讓別人進來。';

  @override
  String get uiLedgersRemind => '再提醒';

  @override
  String uiLedgersRemindName(Object email) {
    return '再提醒 $email';
  }

  @override
  String uiLedgersInviteExpired(Object role, Object when) {
    return '$role・$when 過期了';
  }

  @override
  String uiLedgersInviteRefused(Object role) {
    return '$role・對方選擇不加入';
  }

  @override
  String get uiLedgersInviteAgain => '再邀請一次';

  @override
  String uiLedgersInviteAgainName(Object email) {
    return '再邀請一次：$email';
  }

  @override
  String uiLedgersMemberJoined(Object name, Object ledger) {
    return '$name 加入「$ledger」了';
  }

  @override
  String uiEntryLoginInviteAs(Object email) {
    return '請用 $email 登入，才能加入。';
  }

  @override
  String get uiEntryLoginInviteAny => '請用收到邀請的那個信箱登入。';

  @override
  String get uiEntryLoginInviteFirst =>
      '第一次來，登入就會建立帳號。用 Apple 登入時，不要選「隱藏我的電子郵件」，信箱才對得上。';

  @override
  String get uiEntryLoginInviteNotAllowed =>
      '邀請還留著。把這個畫面傳給邀請你的人，請網站管理員開放你的信箱，再登入一次就能加入。';

  @override
  String get uiSettingsNotifyShared => '共用帳本';

  @override
  String get uiSettingsNotifySharedHint => '有人邀請你，或有人加入你的共用帳本時';

  @override
  String get uiLedgersJoinUnverifiedTitle => '有帳本邀請，先確認信箱是你的';

  @override
  String get uiLedgersJoinUnverified =>
      '邀請信寄到你登入用的信箱了，點信裡的連結，就看得到是誰、哪一本帳。找不到信的話，用同一個信箱的 Google 或 Apple 再登入一次。';

  @override
  String get uiLedgersJoinRefusedTitle => '你拒絕過這個邀請';

  @override
  String uiLedgersJoinRefused(Object ledger, Object name) {
    return '想加入「$ledger」的話，請 $name 再邀請一次。';
  }

  @override
  String uiLedgersJoinNoneIn(Object ledger) {
    return '你已經加入「$ledger」了，直接打開就能用。';
  }

  @override
  String get uiLedgersActDeclined => '選擇不加入帳本';

  @override
  String uiShellTodoInvites(Object count) {
    return '$count 個帳本邀請還沒回覆';
  }

  @override
  String uiShellTodoInviteHint(Object when) {
    return '還沒回覆，$when 到期';
  }

  @override
  String uiHomeTodoInvite(Object ledger) {
    return '「$ledger」的邀請還沒回覆';
  }

  @override
  String get uiAppLedgersOtherMailbox => '剛才用的信箱和這個帳號的不同，還看不到邀請。請改點信裡的連結。';

  @override
  String get uiGuidePause => '暫停示範';

  @override
  String get uiAdminSignupInvitedAdmin => '例外：收到超級管理員寄的帳本邀請，也能建立帳號。';

  @override
  String get uiAdminSignupInvitedMember => '例外：收到帳本邀請的人，也能建立帳號。';

  @override
  String get uiStartBody => '打金額、點分類、按「存好」。記錯了可以馬上復原。';

  @override
  String get uiStartTitle => '把首頁準備好';

  @override
  String get uiStartWhy => '再填兩個數字，首頁就能告訴你還能花多少、總共有多少。';

  @override
  String uiStartLeft(Object count) {
    return '還有 $count 件';
  }

  @override
  String get uiStartNext => '接著做下面幾件';

  @override
  String get uiStartRecord => '記下第一筆';

  @override
  String get uiStartBudget => '這個月想花多少？';

  @override
  String get uiStartBudgetHint => '先抓一個大概，隨時能改。';

  @override
  String get uiStartBudgetBoth => '這個月快結束了，會連下個月一起設好。';

  @override
  String uiStartBudgetDone(Object month, Object amount) {
    return '$month 月還能花 $amount';
  }

  @override
  String get uiStartBalance => '現在有多少錢？';

  @override
  String get uiStartBalanceHint => '填上現在的金額，總資產才會對。';

  @override
  String get uiStartBalanceMore => '再加一個銀行帳戶';

  @override
  String uiStartBalanceDone(Object amount) {
    return '總資產 $amount';
  }

  @override
  String get uiStartRecurring => '每個月固定要付什麼？';

  @override
  String get uiStartRecurringHint => '房租、電話費、訂閱設一次，時間到就自動記好。';

  @override
  String get uiStartFinished => '完成';

  @override
  String get uiStartHide => '收起來';

  @override
  String get uiStartHidden => '收起來了';

  @override
  String get uiStartNotKept => '沒有收好，下次打開還會看到。';

  @override
  String get uiStartAllDone => '首頁準備好了';

  @override
  String get uiStartAllDoneHint => '平常按＋記帳就好，其他功能用到再看。';

  @override
  String get uiStartOk => '知道了';

  @override
  String uiStartBack(Object date) {
    return '好久不見，上次記到 $date';
  }

  @override
  String get uiStartBackBody => '從今天接著記就好，中間的不用補。';

  @override
  String get uiStartToday => '記今天的';

  @override
  String get uiStartMissed => '匯入漏掉的紀錄';

  @override
  String get uiStartLast => '看上次的紀錄';

  @override
  String uiStartDay(Object month, Object day) {
    return '$month 月 $day 日';
  }

  @override
  String uiStartDayOfYear(Object year, Object month, Object day) {
    return '$year 年 $month 月 $day 日';
  }

  @override
  String get uiHomeWelcomeShared => '還沒有人記帳';

  @override
  String get uiHomeWelcomeSharedHint => '記下第一筆，大家都看得到。';

  @override
  String get uiHomeWelcomeViewerHint => '有人記帳以後，這裡就會出現。';

  @override
  String get uiAppStartFill => '填金額';
}
