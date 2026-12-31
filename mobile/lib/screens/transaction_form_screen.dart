import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ledger_clock.dart';
import '../models.dart';
import '../offline/form_draft_store.dart';
import '../platform/notification_capture.dart';
import '../ui/ui.dart';
import 'add/add_fields.dart';
import 'add/add_form.dart';
import 'add/add_layout.dart';
import 'add/add_loader.dart';
import 'add/add_notice.dart';
import 'add/add_saver.dart';
import 'add/add_top_bar.dart';
import 'add/amount_keypad.dart';
import 'add/amount_panel.dart';
import 'add/category_grid.dart';
import 'add/detail_rows.dart';
import 'add/detail_sheets.dart';
import 'add/edit_conflict.dart';
import 'add/photo_sheet.dart';
import 'add/plain_error.dart';
import 'add/saved_message.dart';
import 'add/transfer_panel.dart';

/// 記一筆，也用來編輯與確認通知草稿。規則在 `add/addform.dart`，
/// 送出在 `add/add_saver.dart`，這裡只負責畫面與使用者的操作。
///
/// 有存、有刪或留下離線草稿時回傳 true。
class TransactionFormScreen extends StatefulWidget {
  final Txn? existing;

  /// 再記一筆：內容和這筆相同，日期改成今天。
  final Txn? copyOf;
  final NotificationDraft? notificationDraft;
  final String? initialType;
  final String? initialCategoryShortcut;

  /// Siri／捷徑帶入的金額（字串形式，保留使用者說出的精度）。
  final String? initialAmount;

  /// Siri／捷徑帶入的帳戶名稱。
  final String? initialAccount;

  /// Siri／捷徑帶入的分類名稱。
  final String? initialCategory;

  /// 從行事曆點某一天進來時，記在那天。
  final DateTime? initialDate;

  const TransactionFormScreen({
    super.key,
    this.existing,
    this.copyOf,
    this.notificationDraft,
    this.initialType,
    this.initialCategoryShortcut,
    this.initialAmount,
    this.initialAccount,
    this.initialCategory,
    this.initialDate,
  });

  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen>
    with WidgetsBindingObserver, AddFields {
  @override
  late final form = AddForm(
    existing: widget.existing,
    copyOf: widget.copyOf,
    notification: widget.notificationDraft,
    prefill: AddPrefill(
      type: widget.initialType,
      shortcut: widget.initialCategoryShortcut,
      amount: widget.initialAmount,
      account: widget.initialAccount,
      category: widget.initialCategory,
      date: widget.initialDate,
    ),
  );
  late final _saver = AddSaver(form);
  @override
  late final loader = AddLoader(form);

  /// 打開時的內容，用來判斷編輯有沒有改過。
  late String _original = _content;
  Object? _loadError;
  bool _saving = false;
  int _missed = 0;
  AddNotice? _notice;

  bool _continuous = false;
  final _tally = AddTally();

  /// 手機裡存的「上次沒存」是這次的內容，存好或清空時要一起拿掉。
  bool _keptHere = false;

  bool get _create => form.mode == AddMode.create;

  String get _content => jsonEncode(form.toJson()..remove('categoryName'));

  @override
  void initState() {
    super.initState();
    _original;
    WidgetsBinding.instance.addObserver(this);
    form.addListener(_onForm);
    unawaited(_load());
    unawaited(LedgerClock.refresh().then((_) => form.touch()));
    if (_create) unawaited(_offerLast());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    form.pin.close();
    form.dispose();
    super.dispose();
  }

  void _onForm() {
    if (!mounted) return;
    if (_notice?.blankOnly == true && form.hasContent) _notice = null;
    if (form.foreign) unawaited(loader.loadRates());
    final before = form.takeCurrencyChange();
    if (before != null) {
      _notice = currencyNotice(before);
    } else if (_notice?.currency == true && !form.currencyUndoable) {
      _notice = null;
    }
    setState(() {});
  }

  /// App 切到背景時可能被系統關掉，先把內容留著。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && !_saving) _keep();
  }

  void _keep() {
    // 帶入的內容沒有改過，不用留到下次。
    if (!_create || !form.hasContent || _content == _original) return;
    _keptHere = true;
    unawaited(_saver.keep());
  }

  Future<void> _load() async {
    if (_loadError != null) setState(() => _loadError = null);
    final draft = widget.notificationDraft;
    try {
      if (draft != null &&
          !ApiClient.instance.isPersonalLedgerFor(draft.ownerId)) {
        throw AddRefusal(trKey('notificationCapturePersonalLedger'));
      }
      await loader.loadData();
    } catch (error) {
      if (mounted) setState(() => _loadError = error);
      return;
    }
    if (!mounted) return;
    if (form.isEdit) {
      unawaited(loader.loadUploaded());
    } else {
      unawaited(loader.loadHabits());
    }
  }

  /// 上次沒存就關掉的內容，問要不要接續，不自己填進去。
  Future<void> _offerLast() async {
    final owner = await form.pin.ownerSoon();
    if (owner == null) return;
    final last = await FormDraftStore.load(owner, form.pin.ledgerId);
    if (last == null || !mounted || form.hasContent || _notice != null) return;
    setState(
      () => _notice = AddNotice(
        trKey('uiAddLast', {'item': unfinishedText(last)}),
        action: trKey('uiAddResume'),
        onAction: () => _resume(last),
        blankOnly: true,
      ),
    );
  }

  void _resume(Map<String, dynamic> last) {
    if (!form.ready) return;
    _notice = null;
    _keptHere = true;
    _saver.restore(last);
    if (dropLostPhotos(form)) {
      say(AddNotice(trKey('uiAddPhotosLost'), error: true));
    }
  }

  @override
  void say(AddNotice? notice) => setState(() => _notice = notice);

  /// 關掉訊息。關掉「接續上次」代表不要了，手機裡的也刪掉。
  void _closeNotice() {
    if (_notice?.onAction != null && _notice!.blankOnly && !_keptHere) {
      unawaited(_saver.forget());
    }
    setState(() => _notice = null);
  }

  // ── 存檔 ───────────────────────────────────────────────────

  Future<void> _save() async {
    if (_saving || !form.ready) return;
    final problem = form.check();
    if (problem != null) {
      unawaited(apHaptic(ApHaptic.failed));
      if (problem == AddProblem.category) setState(() => _missed++);
      if (problem == AddProblem.rate) unawaited(editRate(context, form));
      return;
    }
    setState(() {
      _saving = true;
      _notice = null;
    });
    final result = await _saver.save();
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case SaveFailed(:final message, :final calm):
        // 送出前留在手機的那份還在，之後關掉或接續都用同一個識別碼。
        _keptHere = _create;
        if (!calm) unawaited(apHaptic(ApHaptic.failed));
        setState(() => _notice = AddNotice(message, error: !calm));
      case SaveConflict(:final latest):
        await _settleConflict(latest);
      case SaveDrafted(:final message, :final warn):
        _tally.drafts++;
        if (_continuous) {
          return _next(AddNotice(message, error: warn));
        }
        _leave(message, kind: warn ? ApToastKind.error : ApToastKind.plain);
      case SavePosted(:final record, :final notices):
        unawaited(apHaptic(ApHaptic.saved));
        _posted(record, notices);
    }
  }

  /// 別的地方改過：讓使用者看現在的內容，再決定留哪一個。
  Future<void> _settleConflict(Txn latest) async {
    final choice = await showEditConflict(context, form, latest);
    if (!mounted) return;
    switch (choice) {
      case EditChoice.latest:
        form.reload(latest);
        _original = _content;
        unawaited(loader.loadUploaded());
      case EditChoice.mine:
        form.version = latest.updatedAt;
        await _save();
      case null:
        say(AddNotice(trKey('uiAddConflictTitle'), error: true));
    }
  }

  void _posted(PostedRecord record, List<String> notices) {
    loader.count(record);
    final text = [
      savedText(record, edit: form.isEdit, today: loader.todayExpense),
      if (!form.pin.current) trKey('uiAddOtherLedger'),
      ...notices,
    ].join('\n');
    _tally.add(record);
    // 有照片沒傳成功之類的事要說時，留著讓人看完，不急著給復原。
    final undo = !form.isEdit && record.id.isNotEmpty;
    final navigator = Navigator.of(context);
    if (_continuous) {
      return _next(
        AddNotice(
          text,
          error: notices.isNotEmpty,
          action: trKey('uiAppUndo'),
          onAction: undo ? () => _undoHere(record) : null,
          blankOnly: notices.isEmpty,
        ),
      );
    }
    _leave(
      text,
      kind: notices.isEmpty ? ApToastKind.success : ApToastKind.error,
      onAction: undo ? () => undoAfterClosing(navigator, record) : null,
    );
  }

  void _next(AddNotice notice) {
    _keptHere = false;
    form.clearForNext();
    setState(() => _notice = notice);
  }

  void _leave(
    String message, {
    required ApToastKind kind,
    VoidCallback? onAction,
  }) {
    final navigator = Navigator.of(context);
    apClose(context, true);
    apToast(navigator.context, message, kind: kind, onAction: onAction);
  }

  /// 連續記帳中復原上一筆。
  Future<void> _undoHere(PostedRecord record) async {
    setState(() {
      _notice = null;
      _saving = true;
    });
    final result = await AddSaver.undo(record);
    if (!mounted) return;
    final (:text, :done) = undoText(result, record);
    setState(() {
      _saving = false;
      _notice = AddNotice(text, error: !done, blankOnly: done);
      if (!done) return;
      _tally.remove(record);
      loader.count(record, undone: true);
    });
  }

  Future<void> _delete() async {
    final sure = await apConfirm(
      context,
      title: trKey('mobileLegacyDeleteTransaction'),
      message: trKey('mobileDynamicDeleteTransactionDate', {
        'date': widget.existing!.date,
      }),
      confirmLabel: trKey('commonDelete'),
      danger: true,
    );
    if (!sure || !mounted || form.pin.readOnly) return;
    setState(() => _saving = true);
    try {
      await _saver.delete();
      if (!mounted) return;
      _leave(trKey('mobileLegacyDeleted'), kind: ApToastKind.success);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _notice = AddNotice(plainError(error), error: true);
      });
    }
  }

  // ── 離開 ───────────────────────────────────────────────────

  Future<void> _close() async {
    // 送出途中離開，會不知道到底有沒有記好。
    if (_saving) return;
    switch (form.mode) {
      case AddMode.create:
        if (form.hasContent) {
          _keep();
        } else if (_keptHere) {
          unawaited(_saver.forget());
        }
      case AddMode.edit:
        if (_content != _original || form.photos.isNotEmpty) {
          final leave = await apConfirm(
            context,
            title: trKey('uiAddDiscardTitle'),
            confirmLabel: trKey('uiAddDiscard'),
            cancelLabel: trKey('uiAddKeepEditing'),
          );
          if (!leave) return;
        }
      case AddMode.notification:
        if (_content != _original) {
          try {
            await _saver.saveEdits();
          } catch (_) {
            // 存不下來時，原本的通知草稿還在。
          }
        }
    }
    if (mounted) apClose(context, _tally.isEmpty ? null : true);
  }

  /// 通知草稿：把改過的內容留著，之後再確認。
  Future<void> _keepEdits() async {
    setState(() => _saving = true);
    try {
      await _saver.saveEdits();
      if (mounted) apClose(context);
    } catch (_) {
      if (!mounted) return;
      _saving = false;
      say(AddNotice(trKey('notificationCaptureStorageError'), error: true));
    }
  }

  // ── 畫面 ───────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(_close());
    },
    child: AddLayout(
      tone: form.mode,
      onKey: (event) => handleAmountKey(form, event),
      onEnter: _save,
      topBar: AddTopBar(
        form: form,
        continuous: _continuous,
        onClose: _saving ? null : _close,
        onContinuous: () => setState(() => _continuous = !_continuous),
        onDelete: _saving || form.pin.readOnly ? null : _delete,
        onKeepEdits: _saving ? null : _keepEdits,
      ),
      amount: (compact) => AmountPanel(
        form: form,
        tally: _continuous ? _tally.text : null,
        compact: compact,
        rate: loader.rates[form.currency],
        onCurrency: form.isTransfer ? null : pickAnyCurrency,
        onRate: () => unawaited(editRate(context, form)),
      ),
      content: _buildContent,
      notice: _notice == null
          ? null
          : NoticeBar(notice: _notice!, onClose: _closeNotice),
      keypad: (keyHeight) => AmountKeypad(
        form: form,
        keyHeight: keyHeight,
        busy: _saving,
        onSave: form.ready && !scanning ? _save : null,
        saveLabel: trKey(switch (form.mode) {
          AddMode.create => 'uiAddSave',
          AddMode.edit => 'uiAddSaveEdit',
          AddMode.notification => 'notificationCaptureConfirm',
        }),
      ),
    ),
  );

  Widget _buildContent(bool compact) {
    if (_loadError != null && !form.ready) {
      return ApErrorState(
        title: _loadError is AddRefusal ? plainError(_loadError!) : null,
        onRetry: _load,
      );
    }
    final draft = widget.notificationDraft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (draft != null) NotificationSource(draft: draft),
        if (!form.ready)
          const AddSkeleton()
        else ...[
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
          ExtrasRow(
            form: form,
            photoCount: photoCount,
            scanning: scanning,
            onTags: openTags,
            onPhotos: openPhotos,
            onScan: scan,
            onMore: () => unawaited(
              showMore(
                context,
                form,
                onTags: openTags,
                onPhotos: openPhotos,
                onScan: scan,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
