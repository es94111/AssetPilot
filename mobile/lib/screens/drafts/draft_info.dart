import '../../l10n.dart';
import '../../offline/offline_draft_core.dart';
import '../../offline/offline_draft_service.dart';
import '../../ui/ui.dart';
import '../transactions/tx_filter.dart';
import '../transactions/tx_refs.dart';

/// 把一筆草稿寫成看得懂的字：是哪一筆、多少錢、為什麼還沒送出。
///
/// 帳戶與分類的名稱要問伺服器。沒有網路時 [refs] 是空的，就只寫手機裡有的。
class DraftInfo {
  DraftInfo(this.draft, this.refs);

  final OfflineDraft draft;
  final TxRefs refs;

  String field(String key) => '${draft.payload[key] ?? ''}'.trim();

  bool get transfer => draft.kind == OfflineDraftKind.transfer;

  /// 交易已經在帳上，只差照片。
  bool get posted => draft.postedTransactionId != null;

  /// 從別本帳改記過來的，要先選帳戶與分類。
  bool get needsChoice => draft.needsChoice;

  /// 沒有送成功，App 不會再自己試，要使用者決定。
  bool get refused => !posted && draft.status == OfflineDraftStatus.failed;

  int get photos => draft.photoPaths.length;

  ApFlow get flow => transfer
      ? ApFlow.transfer
      : field('type') == 'income'
      ? ApFlow.income
      : ApFlow.expense;

  String get kind => trKey(switch (flow) {
    ApFlow.transfer => 'featuresTransactionsTransfer',
    ApFlow.income => 'featuresTransactionsTypeLabelsIncome',
    ApFlow.expense => 'featuresTransactionsTypeLabelsExpense',
  });

  String get category => refs.category(field('categoryId'))?.name ?? '';

  /// 帳戶名稱；轉帳是「從 → 到」。還不知道名稱時是空字串。
  String get account {
    if (!transfer) return refs.accountName(field('accountId'));
    final from = refs.accountName(field('fromAccountId'));
    final to = refs.accountName(field('toAccountId'));
    return from.isEmpty || to.isEmpty ? '' : '$from → $to';
  }

  /// 主行：備註、分類、類型，有什麼寫什麼。
  String get title => [
    field('note'),
    if (transfer) account else category,
    kind,
  ].firstWhere((text) => text.isNotEmpty);

  num? get amount => num.tryParse(field('amount'));

  /// 轉帳的內容沒有寫幣別，照轉出帳戶。
  String get currency {
    final own = transfer
        ? refs.account(field('fromAccountId'))?.currency ?? ''
        : field('currency');
    return own.isEmpty ? 'TWD' : own;
  }

  String get date {
    final day = DateTime.tryParse(field('date'));
    return day == null
        ? ''
        : ApDateHeader.text(day, txToday()).replaceAll('\u3000', ' ');
  }

  /// 次行：類型、日期、照片。主行已經寫過的不重複。
  String get subtitle => [
    if (title != kind) kind,
    date,
    if (photos > 0) trKey('uiAppDraftPhotos', {'count': photos}),
  ].where((text) => text.isNotEmpty).join(' · ');

  /// 刪除前說清楚是哪一筆、多少錢。
  String get spoken => [
    title,
    if (amount case final value?)
      amountsHidden.value
          ? hiddenAmount
          : formatMoney(value, currency: currency, symbol: true),
    date,
  ].where((text) => text.isNotEmpty).join(' · ');

  /// 上次沒有送成功的原因。還沒送過時是 null。
  String? get reason {
    if (needsChoice) return trKey('uiAppDraftNeedsChoice');
    final said = draft.lastError?.trim() ?? '';
    if (said.isNotEmpty) return plainDraftReason(said, posted: posted);
    return refused ? trKey('uiShellUnsentNoReason') : null;
  }
}

/// 草稿存的原因是當時的原文，可能有網址或狀態碼，換成看得懂的話。
String plainDraftReason(String said, {bool posted = false}) {
  if (posted && said.startsWith(trKey('offlineDraftsSynced'))) {
    return trKey('uiAppDraftPhotosFailed');
  }
  if (said.startsWith('無法連線')) return trKey('uiAppDraftNoServer');
  if (RegExp(r'HTTP (5\d\d|429)').hasMatch(said)) {
    return trKey('uiAppDraftBusy');
  }
  // 伺服器用中文說明的最清楚；英文代碼與程式的例外不給人看。
  final readable = said.runes.any((c) => c > 0x7f) && !said.contains('HTTP');
  return readable ? said : trKey('uiShellUnsentNoReason');
}

/// 送完以後的一句話：記好幾筆、差幾張照片、剩幾筆。
String draftSummary(List<DraftSubmitResult> results, {required int left}) {
  final posted = results
      .where((result) => result.isSynced || result.isPostedWithPendingPhotos)
      .length;
  final photos = results.fold<int>(
    0,
    (sum, result) => sum + result.pendingPhotoCount,
  );
  return [
    if (posted > 0) trKey('offlineDraftsSyncedCount', {'count': posted}),
    if (photos > 0) trKey('offlineDraftsPhotoPending', {'count': photos}),
    if (left > 0) trKey('uiAppDraftLeft', {'count': left}),
  ].join('\n');
}
