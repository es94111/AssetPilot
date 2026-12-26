import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_changes.dart';
import '../../ledger_clock.dart';
import '../../offline/connectivity_service.dart';
import '../../offline/form_draft_store.dart';
import '../../offline/offline_draft_core.dart';
import '../../offline/offline_draft_service.dart';
import '../../ui/ui.dart';
import '../add/add_fields.dart';
import '../add/add_form.dart';
import '../add/add_layout.dart';
import '../add/add_loader.dart';
import '../add/add_notice.dart';
import '../add/add_saver.dart';
import '../add/amount_expression.dart';
import '../add/amount_keypad.dart';
import '../add/amount_panel.dart';
import '../add/category_grid.dart';
import '../add/detail_rows.dart';
import '../add/detail_sheets.dart';
import '../add/transfer_panel.dart';

/// 把沒有送出去的草稿改好再送。欄位和「記一筆」相同，送出的規則也是同一套
/// （`add/add_saver.dart`），沿用草稿的識別碼，不會記成兩筆。
///
/// 照片不在這裡改。交易送成功以後，由離線草稿的服務接著補傳。
class DraftEditScreen extends StatefulWidget {
  const DraftEditScreen({super.key, required this.draft});

  final OfflineDraft draft;

  static Route<void> route(OfflineDraft draft) => MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => DraftEditScreen(draft: draft),
  );

  @override
  State<DraftEditScreen> createState() => _DraftEditScreenState();
}

class _DraftEditScreenState extends State<DraftEditScreen> with AddFields {
  final _service = OfflineDraftService.instance;

  OfflineDraft get _draft => widget.draft;
  bool get _transfer => _draft.kind == OfflineDraftKind.transfer;

  @override
  late final form = AddForm(
    prefill: AddPrefill(type: _transfer ? 'transfer' : _field('type')),
  );
  @override
  late final loader = AddLoader(form);
  late final _saver = AddSaver(form);

  Object? _loadError;
  bool _ready = false;
  bool _saving = false;

  /// 已經把「這筆可能送到過」告訴 [_saver]。
  bool _told = false;
  int _missed = 0;
  AddNotice? _notice;
  String _original = '';

  String get _content => jsonEncode(form.toJson()..remove('categoryName'));

  String? _field(String key) => switch (_draft.payload[key]) {
    null || '' => null,
    final value => '$value',
  };

  @override
  void initState() {
    super.initState();
    // 正在改的時候，不能用舊的內容自動再送。
    _service.pause();
    form.addListener(_onForm);
    unawaited(_load());
  }

  @override
  void dispose() {
    form.pin.close();
    form.dispose();
    super.dispose();
  }

  void _onForm() {
    if (!mounted) return;
    if (form.foreign) unawaited(loader.loadRates());
    final before = form.takeCurrencyChange();
    if (before != null) {
      _notice = currencyNotice(before);
    } else if (_notice?.currency == true && !form.currencyUndoable) {
      _notice = null;
    }
    setState(() {});
  }

  /// 草稿的內容使用者已經決定好了，也多半沒有網路。
  @override
  bool get suggests => false;

  @override
  void say(AddNotice? notice) => setState(() => _notice = notice);

  Future<void> _load() async {
    if (_loadError != null) setState(() => _loadError = null);
    try {
      await loader.loadData();
    } catch (error) {
      if (mounted) setState(() => _loadError = error);
      return;
    }
    if (!mounted) return;
    _fill();
    unawaited(loader.loadHabits());
    if (form.tagIds.isNotEmpty) unawaited(loader.loadTags());
  }

  void _fill() {
    final from = _field(_transfer ? 'fromAccountId' : 'accountId');
    _saver.restore({
      'type': _transfer ? 'transfer' : _field('type') ?? 'expense',
      'amount': AmountExpression.parse(_field('amount')).encode(),
      // 轉帳的內容沒有寫幣別，照轉出帳戶。
      'currency':
          _field('currency') ?? form.accountById(from)?.currency ?? 'TWD',
      'fxRate': _field('fxRate') ?? '',
      'fxFee': _field('fxFee') ?? '',
      'date': _field('date') ?? LedgerDate.ymd(form.today),
      'categoryId': _field('categoryId'),
      'accountId': from,
      'toAccountId': _field('toAccountId'),
      'note': _field('note') ?? '',
      'excludeFromStats': _draft.payload['excludeFromStats'] == true,
      'tagIds': [
        for (final id in _draft.payload['tagIds'] as List? ?? const []) '$id',
      ],
      'photos': <String>[],
      'transactionRef': _draft.clientRef,
      'transferRef': _draft.clientRef,
      'attempt': null,
    });
    // 帳戶或分類已經不能用時，直接標出要補的地方。
    form.check();
    _original = _content;
    setState(() => _ready = true);
  }

  /// 上次可能已經送到、只是沒有收到回應。這時改過的內容要先跟伺服器確認。
  bool get _maybeSent =>
      _draft.attempts > 1 ||
      _draft.attempts == 1 && _draft.status != OfflineDraftStatus.failed;

  Future<void> _save() async {
    if (_saving || !_ready) return;
    final problem = form.check();
    if (problem != null) {
      if (problem == AddProblem.category) setState(() => _missed++);
      if (problem == AddProblem.rate) unawaited(editRate(context, form));
      return;
    }
    final online = ConnectivityService.instance.online;
    // 轉帳沒有「用新內容更新」。連得上時一律先確認，不會留下舊的那一筆。
    if (!_told && (_maybeSent || _transfer && online)) {
      _told = true;
      _saver.restore({
        ..._saver.toJson(),
        'attempt': {
          'transfer': _transfer,
          'ref': _draft.clientRef,
          'body': _draft.payload,
        },
      });
    }
    setState(() {
      _saving = true;
      _notice = null;
    });
    final result = await _keepingOther(_saver.save);
    switch (result) {
      case SavePosted(:final record):
        final photos = await _finish(record);
        _leave(
          photos == 0 ? trKey('offlineDraftsSynced') : draftPhotosLeft(photos),
          kind: photos == 0 ? ApToastKind.success : ApToastKind.error,
        );
      case SaveDrafted():
        await _dropReplaced();
        _leave(trKey('uiAppDraftKept'), kind: ApToastKind.plain);
      case SaveFailed(:final message, :final calm):
        if (!mounted) return;
        setState(() {
          _saving = false;
          _notice = AddNotice(
            calm ? trKey('uiAppDraftUnsure') : message,
            error: !calm,
          );
        });
      case SaveConflict():
        // 只有編輯已經在帳上的交易才會發生。
        if (mounted) setState(() => _saving = false);
    }
  }

  /// 送出時會借用「上次沒存」的位置，原本留在那裡的另一筆要放回去。
  Future<SaveResult> _keepingOther(Future<SaveResult> Function() save) async {
    final owner = await form.pin.owner();
    final other = await FormDraftStore.load(owner, form.pin.ledgerId);
    final result = await save();
    if (other == null) {
      await FormDraftStore.clear(owner, form.pin.ledgerId);
    } else {
      await FormDraftStore.save(owner, form.pin.ledgerId, other);
    }
    return result;
  }

  /// 已經在帳上了：沒有照片就拿掉草稿，有照片就接著補傳。回傳還沒傳的張數。
  Future<int> _finish(PostedRecord record) async {
    ledgerChanges.value++;
    if (_draft.photoPaths.isEmpty || record.id.isEmpty) {
      await _service.discard(_draft);
      return 0;
    }
    // 帳上已經是改過的內容，草稿要跟著換，補傳照片時才不會把舊的寫回去。
    final body = form.body();
    final posted = await _service.save(
      payload: body,
      sentPayload: body,
      clientRef: _draft.clientRef,
      postedTransactionId: record.id,
      place: (owner: await form.pin.owner(), ledgerId: form.pin.ledgerId),
    );
    final result = await _service.submit(posted);
    return result.isSynced ? 0 : _draft.photoPaths.length;
  }

  /// 重新記的轉帳會換識別碼，存回來時是另一筆草稿，舊的要拿掉。
  Future<void> _dropReplaced() async {
    if (!_transfer || !_told) return;
    final drafts = await _service.list();
    final newer = drafts.any(
      (draft) =>
          draft.clientRef != _draft.clientRef &&
          jsonEncode(draft.payload) == jsonEncode(form.body()),
    );
    if (newer) await _service.discard(_draft);
  }

  void _leave(String message, {required ApToastKind kind}) {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    apClose(context);
    apToast(navigator.context, message, kind: kind);
  }

  Future<void> _close() async {
    // 送出途中離開，會不知道到底有沒有記好。
    if (_saving) return;
    if (_ready && _content != _original) {
      final leave = await apConfirm(
        context,
        title: trKey('uiAddDiscardTitle'),
        confirmLabel: trKey('uiAddDiscard'),
        cancelLabel: trKey('uiAddKeepEditing'),
      );
      if (!leave) return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(_close());
    },
    child: ValueListenableBuilder<bool>(
      valueListenable: ConnectivityService.instance.isOnline,
      builder: (context, online, _) => AddLayout(
        tone: AddMode.edit,
        ledgerId: form.pin.ledgerId,
        onKey: (event) => handleAmountKey(form, event),
        onEnter: _save,
        topBar: _TopBar(onClose: _saving ? null : _close),
        amount: (compact) => AmountPanel(
          form: form,
          tally: null,
          compact: compact,
          rate: loader.rates[form.currency],
          onCurrency: form.isTransfer ? null : pickAnyCurrency,
          onRate: () => unawaited(editRate(context, form)),
        ),
        content: _fields,
        notice: _notice == null
            ? null
            : NoticeBar(notice: _notice!, onClose: () => say(null)),
        keypad: (keyHeight) => AmountKeypad(
          form: form,
          keyHeight: keyHeight,
          busy: _saving,
          onSave: _ready ? _save : null,
          saveLabel: trKey(online ? 'uiAppTxDraftSend' : 'uiAppDraftKeep'),
        ),
      ),
    ),
  );

  Widget _fields(bool compact) {
    if (_loadError != null && !_ready) return ApErrorState(onRetry: _load);
    if (!_ready) return const AddSkeleton();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (form.isTransfer)
          TransferPanel(form: form, onFrom: pickFrom, onTo: pickTo),
        DetailRow(
          form: form,
          onAccount: pickFrom,
          onDate: pickDate,
          onNote: writeNote,
        ),
        if (!form.isTransfer)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
            child: CategoryGrid(
              form: form,
              onAll: pickAnyCategory,
              oneRow: compact,
              missed: _missed,
            ),
          ),
        if (_draft.photoPaths.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Icon(ApIcons.image, size: 18, color: context.ap.text2),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    trKey('uiAppDraftSendPhotosToo', {
                      'count': _draft.photoPaths.length,
                    }),
                    style: ApType.body.copyWith(color: context.ap.text2),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 「已入帳，還有 2 張照片沒傳」。
String draftPhotosLeft(int count) =>
    '${trKey('offlineDraftsSynced')}\n'
    '${trKey('offlineDraftsPhotoPending', {'count': count})}';

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onClose});

  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final ink = context.ap.accentText;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            ApIconButton(
              icon: ApIcons.x,
              label: trKey('commonClose'),
              onPressed: onClose,
            ),
            Icon(ApIcons.pencil, size: 18, color: ink),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                header: true,
                namesRoute: true,
                child: Text(
                  trKey('uiAppDraftEditTitle'),
                  style: ApType.section.copyWith(color: ink),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
