import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'add_form.dart';
import 'add_loader.dart';
import 'add_notice.dart';
import 'add_suggestions.dart';
import 'category_picker.dart';
import 'detail_sheets.dart';
import 'photo_sheet.dart';

/// 各個欄位點下去之後要做的事：打開面板，把選好的內容放回 [form]。
mixin AddFields<T extends StatefulWidget> on State<T> {
  AddForm get form;
  AddLoader get loader;

  /// 打店名時要不要建議分類。修改已經在帳上的不用。
  bool get suggests => !form.isEdit;
  AddSuggestions? _suggestions;

  @override
  void initState() {
    super.initState();
    if (suggests) _suggestions = AddSuggestions(form);
  }

  @override
  void dispose() {
    _suggestions?.close();
    super.dispose();
  }

  /// 在鍵盤上方說一句話，null 是收起來。
  void say(AddNotice? notice);

  /// 正在辨識收據。
  bool scanning = false;

  /// 同一個數字換了幣別，差很多，要說出來並能改回去。
  AddNotice currencyNotice(String before) => AddNotice(
    trKey('uiAddCurrencyFollowed', {'currency': form.currency}),
    currency: true,
    action: trKey('uiAddCurrencyBack', {'currency': before}),
    onAction: form.undoCurrencyChange,
  );

  Future<void> pickFrom() async {
    final from = form.isTransfer;
    final id = await pickAccount(
      context,
      form,
      title: trKey(from ? 'mobileLegacyFromAccount' : 'featuresCommonAccount'),
      value: form.accountId,
    );
    if (id != null) form.pickAccount(id);
  }

  Future<void> pickTo() async {
    final id = await pickAccount(
      context,
      form,
      title: trKey('mobileLegacyToAccount'),
      value: form.toAccountId,
      except: form.accountId,
    );
    if (id != null) form.pickToAccount(id);
  }

  Future<void> pickDate() async {
    final day = await apPickDate(
      context,
      initial: form.date,
      today: form.today,
    );
    if (day != null) form.setDate(day);
  }

  Future<void> writeNote() async {
    final text = await editNote(
      context,
      note: form.note,
      shops: loader.shops.keys.toList().reversed,
      onTyping: _suggestions?.typing,
    );
    if (!mounted) return;
    if (text != null) form.setNote(text);
    _suggestions?.typing(null);
  }

  Future<void> pickAnyCategory() async {
    final id = await pickFromAllCategories(
      context,
      categories: form.categories,
      type: form.type,
      selected: form.categoryId,
      shops: loader.shops,
    );
    if (id != null) form.pickCategory(id);
  }

  Future<void> pickAnyCurrency() async {
    final code = await pickCurrency(context, form);
    if (code != null) form.setCurrency(code);
  }

  void openTags() => unawaited(
    pickTags(
      context,
      form,
      loader,
      onCreate: (name) async => TxnTag.fromJson(
        await form.pin.run(() => ApiClient.instance.createTag(name)),
      ),
    ),
  );

  int get photoCount => form.photos.length + loader.uploaded.length;

  /// 還沒有照片時直接去選，選過才打開清單。
  void openPhotos() => unawaited(
    photoCount == 0
        ? addPhotos(context, form, loader)
        : showPhotos(context, form, loader),
  );

  /// 掃收據只帶入空著的金額與備註，由使用者確認後才存。
  Future<void> scan() async {
    if (scanning) return;
    if (photoCount == 0 && !await addPhotos(context, form, loader)) return;
    if (!mounted) return;
    setState(() => scanning = true);
    final uploaded = form.photos.isEmpty ? loader.uploaded.first : null;
    AddNotice notice;
    try {
      final reply = await form.pin.run(
        () => ApiClient.instance.receiptOcr(
          imagePath: form.photos.firstOrNull,
          transactionId: uploaded == null ? null : form.existing!.id,
          attachmentId: uploaded == null ? null : '${uploaded['id']}',
        ),
      );
      if (!mounted) return;
      notice = _applyReceipt(reply);
    } catch (error) {
      notice = AddNotice(trKey('uiAddScanFailed'), error: true);
    }
    if (!mounted) return;
    setState(() => scanning = false);
    say(notice);
  }

  AddNotice _applyReceipt(Map<String, dynamic> reply) {
    final draft = reply['draft'] is Map ? reply['draft'] as Map : const {};
    final amount = draft['amount'];
    final date = DateTime.tryParse('${draft['date']}');
    final merchant = draft['merchant'] is String
        ? (draft['merchant'] as String).trim()
        : '';
    if (reply['status'] == 'unavailable') {
      return AddNotice(trKey('featuresTransactionsOcrUnavailable'));
    }
    if (reply['status'] != 'ok') {
      return AddNotice(
        trKey('featuresTransactionsOcrFailed', {
          'message': '${reply['message'] ?? ''}',
        }),
        error: true,
      );
    }
    if (amount is! num && date == null && merchant.isEmpty) {
      return AddNotice(trKey('featuresTransactionsOcrNoFields'));
    }
    if (amount is num && amount > 0 && form.amount.isEmpty) {
      form.setAmount('$amount');
    }
    if (date != null) form.setDate(DateUtils.dateOnly(date));
    if (merchant.isNotEmpty && form.note.isEmpty) {
      form.setNote(
        merchant.length > 200 ? merchant.substring(0, 200) : merchant,
      );
    }
    return AddNotice(trKey('featuresTransactionsOcrApplied'));
  }
}
