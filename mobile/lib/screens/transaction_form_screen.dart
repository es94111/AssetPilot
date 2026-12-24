import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'package:image_picker/image_picker.dart';

import '../api_client.dart';
import '../app_widget_sync.dart';
import '../models.dart';
import '../offline/connectivity_service.dart';
import '../offline/offline_draft_core.dart';
import '../offline/offline_draft_service.dart';
import '../platform/notification_capture.dart';
import '../theme.dart';
import '../widgets.dart';
import '../l10n.dart';

/// 幣別輸入的預設建議；實際清單會再併入使用者帳戶的幣別與目前交易幣別。
const _kDefaultCurrencies = [
  'TWD',
  'USD',
  'JPY',
  'EUR',
  'CNY',
  'HKD',
  'GBP',
  'AUD',
  'CAD',
  'SGD',
];

/// 新增／編輯交易。轉帳僅支援新增。
class TransactionFormScreen extends StatefulWidget {
  final Txn? existing;
  final NotificationDraft? notificationDraft;
  final String? initialType;
  final String? initialCategoryShortcut;

  /// Siri／捷徑帶入的金額（字串形式，保留使用者說出的精度）。
  final String? initialAmount;

  /// Siri／捷徑帶入的帳戶名稱。
  final String? initialAccount;

  /// Siri／捷徑帶入的分類名稱。
  final String? initialCategory;

  const TransactionFormScreen({
    super.key,
    this.existing,
    this.notificationDraft,
    this.initialType,
    this.initialCategoryShortcut,
    this.initialAmount,
    this.initialAccount,
    this.initialCategory,
  });

  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _advanced = ExpansibleController();
  final _currencyField = GlobalKey<FormFieldState<String>>();
  final _rateField = GlobalKey<FormFieldState<String>>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _fxFee = TextEditingController();
  final _fxRate = TextEditingController();
  TextEditingController? _currencyInput;
  bool _excludeFromStats = false;
  // 交易幣別。預設跟隨所選帳戶，但可獨立輸入（外幣消費／刷卡）。
  String _currency = 'TWD';

  late Future<void> _loadFuture;
  List<Account> _accounts = [];
  List<Category> _categories = [];

  String _type = 'expense'; // expense / income / transfer
  /// 收支類型是否已由呼叫端明確指定（Siri／捷徑或深層連結）。
  /// 已指定時不讓分類快捷方式覆寫成支出。
  bool _typeExplicit = false;
  DateTime _date = DateTime.now();
  bool _notificationDateChosen = false;
  String? _categoryId; // 實際存到後端的子分類 id
  String? _accountId;
  String? _toAccountId;
  bool _saving = false;

  /// 這次新增的識別碼。伺服器可能已經記好，只是回應沒有送回來或照片上傳失敗；
  /// 之後重按儲存、改存草稿再送出都沿用同一個，才不會記成兩筆。
  /// 收支與轉帳各用一個，伺服器不接受同一個識別碼換種類。
  final _transactionRef = newClientRef(Random.secure());
  final _transferRef = newClientRef(Random.secure());
  bool _ocrRunning = false;
  final _picker = ImagePicker();
  final List<XFile> _photos = [];
  // 編輯模式下，後端已存在的照片附件（含 id，供檢視／刪除）。
  List<Map<String, dynamic>> _existingPhotos = [];

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _type = e.type == 'transfer' ? 'expense' : e.type;
      // 外幣交易以原幣別金額（originalAmount）編輯；TWD 交易等同 amount。
      _amount.text = e.originalAmount.toString();
      _note.text = e.note;
      _categoryId = e.categoryId.isEmpty ? null : e.categoryId;
      _accountId = e.accountId.isEmpty ? null : e.accountId;
      _date = DateTime.tryParse(e.date) ?? DateTime.now();
      _excludeFromStats = e.excludeFromStats;
      _currency = e.currency.isEmpty ? 'TWD' : e.currency;
      // 帶入原交易匯率，避免儲存時被系統匯率覆寫；'1' 視為未指定。
      final rate = num.tryParse(e.fxRate) ?? 1;
      if (_currency != 'TWD' && rate > 0 && rate != 1) _fxRate.text = e.fxRate;
      if (e.fxFee > 0) _fxFee.text = e.fxFee.round().toString();
    } else if (widget.notificationDraft case final NotificationDraft draft) {
      final edits = draft.edits;
      _amount.text = edits?['amount'] as String? ?? draft.amount ?? '';
      _currency = edits?['currency'] as String? ?? draft.currency ?? '';
      _note.text = edits?['note'] as String? ?? draft.merchant ?? '';
      final date = DateTime.tryParse(
        (edits == null ? draft.date : edits['date'] as String?) ?? '',
      );
      if (date != null) {
        _date = date;
        _notificationDateChosen = true;
      }
      _accountId = edits?['accountId'] as String?;
      _categoryId = edits?['categoryId'] as String?;
      _fxRate.text = edits?['fxRate'] as String? ?? '';
      _fxFee.text = edits?['fxFee'] as String? ?? '';
      _excludeFromStats = edits?['excludeFromStats'] == true;
    } else {
      final initialType = widget.initialType;
      if (initialType == 'expense' ||
          initialType == 'income' ||
          initialType == 'transfer') {
        _type = initialType!;
        _typeExplicit = true;
      }
      // Siri／捷徑帶入的金額：只在可解析為正數時預填，避免帶入無效值。
      final initialAmount = widget.initialAmount?.trim();
      if (initialAmount != null && initialAmount.isNotEmpty) {
        final parsed = num.tryParse(initialAmount);
        if (parsed != null && parsed > 0) _amount.text = initialAmount;
      }
    }
    _loadFuture = _loadRefs();
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _fxFee.dispose();
    _fxRate.dispose();
    _advanced.dispose();
    super.dispose();
  }

  Account? get _selectedAccount {
    for (final a in _accounts) {
      if (a.id == _accountId) return a;
    }
    return null;
  }

  /// 信用卡帳戶、以外幣消費、且該卡有海外手續費率時，顯示手續費相關欄位。
  /// 與網頁版一致：是否為外幣以「交易幣別」判斷，而非帳戶幣別。
  bool get _overseasApplies {
    final a = _selectedAccount;
    return _type == 'expense' &&
        a != null &&
        a.category == 'credit_card' &&
        _currency != 'TWD' &&
        a.overseasFeeRate > 0;
  }

  /// 幣別建議選項：交易幣別 + TWD + 各帳戶幣別 + 常見幣別（去重、保序）。
  List<String> get _currencyOptions => <String>{
    _currency,
    'TWD',
    for (final a in _accounts) a.currency,
    ..._kDefaultCurrencies,
  }.toList();

  Future<void> _loadRefs() async {
    final api = ApiClient.instance;
    final notificationDraft = widget.notificationDraft;
    if (notificationDraft != null &&
        !api.isPersonalLedgerFor(notificationDraft.ownerId)) {
      throw StateError(trKey('notificationCapturePersonalLedger'));
    }
    final acc = await api.accounts();
    final cat = await api.categories();
    _accounts = acc
        .map((e) => Account.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    _categories = cat
        .map((e) => Category.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    if (notificationDraft == null) {
      _accountId ??= _accounts.isNotEmpty ? _accounts.first.id : null;
    } else if (_selectedAccount == null) {
      _accountId = null;
    }
    // 新增模式：幣別預設跟隨預選帳戶。編輯模式維持原交易幣別（已於 initState 帶入）。
    if (!_isEdit && notificationDraft == null) {
      _applyInitialAccount();
      final a = _selectedAccount;
      if (a != null) {
        _currency = a.currency;
        _currencyInput?.text = _currency;
      }
      _applyInitialCategoryShortcut();
      _applySiriCategory();
    }
    final e = widget.existing;
    if (e != null) {
      // 附件載入失敗不應擋住整張編輯表單，靜默略過。
      try {
        final list = await api.listTransactionAttachments(e.id);
        _existingPhotos = list
            .whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .toList();
      } catch (_) {
        _existingPhotos = [];
      }
    }
  }

  void _applyInitialCategoryShortcut() {
    final shortcut = widget.initialCategoryShortcut?.trim().toLowerCase();
    if (shortcut == null || shortcut.isEmpty) return;

    final parentNames = _shortcutParentNames(shortcut);
    if (parentNames.isEmpty) return;

    // 分類快捷方式只對支出有意義；Siri 明確指定的類型優先，不被覆寫。
    if (!_typeExplicit) _type = 'expense';
    final parent = _findCategory(
      _categories.where((c) => c.type == 'expense' && c.isParent),
      parentNames,
    );
    if (parent == null) return;
    final children = _childCatsOf(parent.id);
    final preferredChild = _findCategory(
      children,
      _shortcutChildNames(shortcut),
    );
    _categoryId =
        (preferredChild ?? (children.isEmpty ? null : children.first))?.id;
  }

  /// Siri／捷徑帶入的帳戶名稱：比對不到時保留預設值，由使用者自行挑選，
  /// 不猜測也不靜默忽略（計畫書 5.4）。
  void _applyInitialAccount() {
    final name = widget.initialAccount?.trim();
    if (name == null || name.isEmpty) return;
    final match = _accounts.where((a) => a.name.trim() == name).firstOrNull;
    if (match != null) _accountId = match.id;
  }

  /// Siri／捷徑帶入的分類名稱：優先完全比對，其次以父分類比對；
  /// 找不到時留空讓使用者挑選，不猜測後直接儲存。
  void _applySiriCategory() {
    final name = widget.initialCategory?.trim();
    if (name == null || name.isEmpty) return;

    // 先找同類型的子分類（使用者最可能指的那一筆）。
    final direct = _findCategory(_categories.where((c) => c.type == _type), [
      name,
    ]);
    if (direct != null) {
      _categoryId = direct.id;
      return;
    }

    // 再找父分類：選中最接近的子分類交由使用者確認。
    final parent = _findCategory(
      _categories.where((c) => c.type == _type && c.isParent),
      [name],
    );
    if (parent == null) return;
    final children = _childCatsOf(parent.id);
    _categoryId = children.isEmpty ? null : children.first.id;
  }

  List<String> _shortcutParentNames(String shortcut) {
    switch (shortcut) {
      case 'food':
        return [
          '餐飲',
          '飲食',
          '食物',
          'food',
          'dining',
          'meal',
          'meals',
          'restaurant',
          'restaurants',
        ];
      case 'transport':
        return [
          '交通',
          '交通費',
          'transport',
          'transportation',
          'transit',
          'commute',
        ];
      case 'shopping':
        return ['購物', 'shopping', 'shop', '日用品', '生活用品'];
      default:
        return const [];
    }
  }

  List<String> _shortcutChildNames(String shortcut) {
    switch (shortcut) {
      case 'food':
        final hour = DateTime.now().hour;
        if (hour >= 5 && hour < 11) {
          return ['早餐', '早午餐', 'breakfast', 'brunch', '餐飲', '飲食'];
        }
        if (hour >= 11 && hour < 16) {
          return ['午餐', '便當', 'lunch', '餐飲', '飲食'];
        }
        if (hour >= 16 && hour < 22) {
          return ['晚餐', 'dinner', '餐飲', '飲食'];
        }
        return ['飲料', '點心', '宵夜', 'drink', 'snack', '餐飲', '飲食'];
      case 'transport':
        return ['大眾運輸', '捷運', '公車', '火車', '高鐵', 'transport', 'transit'];
      case 'shopping':
        return ['日用品', '生活用品', '購物', 'shopping', 'daily'];
      default:
        return const [];
    }
  }

  Category? _findCategory(
    Iterable<Category> categories,
    List<String> candidateNames,
  ) {
    final normalizedCandidates = candidateNames
        .map(_normalizeCategoryName)
        .where((name) => name.isNotEmpty)
        .toSet();
    if (normalizedCandidates.isEmpty) return null;

    for (final category in categories) {
      if (normalizedCandidates.contains(
        _normalizeCategoryName(category.name),
      )) {
        return category;
      }
    }
    for (final category in categories) {
      final name = _normalizeCategoryName(category.name);
      if (normalizedCandidates.any((candidate) {
        return name.contains(candidate) || candidate.contains(name);
      })) {
        return category;
      }
    }
    return null;
  }

  String _normalizeCategoryName(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'\s+'), '');

  /// 僅顯示符合目前收支類型的子分類（交易必須掛在子分類）。
  List<Category> get _selectableCats =>
      _categories.where((c) => c.type == _type && !c.isParent).toList();

  /// 指定父分類底下、符合目前收支類型的子分類。
  List<Category> _childCatsOf(String parentId) =>
      _selectableCats.where((c) => c.parentId == parentId).toList();

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null && mounted) {
      setState(() {
        _date = d;
        _notificationDateChosen = true;
      });
    }
  }

  String get _dateStr =>
      '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  Future<void> _pickPhotos() async {
    final remaining = 5 - _photos.length;
    if (remaining <= 0) {
      toast(context, trKey('mobileLegacyUpTo5PhotosPerTransaction'));
      return;
    }
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: Icon(Icons.camera_alt_outlined),
              title: Text(trKey('featuresTransactionsTakePhoto')),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: Icon(Icons.photo_library_outlined),
              title: Text(trKey('mobileLegacyChooseFromGallery')),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    // 與網頁版一致：縮到最長邊 1600px、JPEG 品質 82，省上傳頻寬與 S3 空間。
    // image_picker 會在裝置端直接縮圖／重新編碼，免額外套件。
    if (source == ImageSource.camera) {
      final shot = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
      );
      if (shot == null) return;
      setState(() => _photos.add(shot));
    } else {
      final picked = await _picker.pickMultiImage(
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
        limit: remaining,
      );
      if (picked.isEmpty) return;
      setState(() => _photos.addAll(picked.take(remaining)));
    }
  }

  /// 收據 OCR：只預填表單草稿，使用者確認後才儲存。已手動填寫的金額／備註不覆寫。
  Future<void> _scanReceipt() async {
    if (_ocrRunning) return;
    final String? localPath = _photos.isNotEmpty ? _photos.first.path : null;
    final String? existingId =
        localPath == null && _existingPhotos.isNotEmpty && _isEdit
        ? '${_existingPhotos.first['id']}'
        : null;
    if (localPath == null && existingId == null) return;
    setState(() => _ocrRunning = true);
    try {
      final result = await ApiClient.instance.receiptOcr(
        imagePath: localPath,
        transactionId: existingId == null ? null : widget.existing!.id,
        attachmentId: existingId,
      );
      if (!mounted) return;
      final status = result['status'];
      final draft = result['draft'];
      final d = draft is Map ? draft : const {};
      final amount = d['amount'];
      final date = d['date'] is String
          ? DateTime.tryParse(d['date'] as String)
          : null;
      final merchant = d['merchant'] is String
          ? (d['merchant'] as String).trim()
          : '';
      final hasAny = amount is num || date != null || merchant.isNotEmpty;
      if (status == 'ok' && hasAny) {
        setState(() {
          if (amount is num && amount > 0 && _amount.text.trim().isEmpty) {
            _amount.text = amount == amount.roundToDouble()
                ? amount.toInt().toString()
                : amount.toString();
          }
          if (date != null) {
            _date = date;
            _notificationDateChosen = true;
          }
          if (merchant.isNotEmpty && _note.text.trim().isEmpty) {
            _note.text = merchant.length > 200
                ? merchant.substring(0, 200)
                : merchant;
          }
        });
        toast(context, trKey('featuresTransactionsOcrApplied'));
      } else if (status == 'unavailable') {
        toast(context, trKey('featuresTransactionsOcrUnavailable'));
      } else if (status == 'ok') {
        toast(context, trKey('featuresTransactionsOcrNoFields'));
      } else {
        toast(
          context,
          trKey('featuresTransactionsOcrFailed', {
            'message': '${result['message'] ?? ''}',
          }),
        );
      }
    } catch (e) {
      if (mounted) {
        toast(
          context,
          trKey('featuresTransactionsOcrFailed', {'message': '$e'}),
        );
      }
    } finally {
      if (mounted) setState(() => _ocrRunning = false);
    }
  }

  void _removePhoto(int index) {
    setState(() => _photos.removeAt(index));
  }

  /// 刪除已上傳到後端的照片（需確認）。
  Future<void> _removeExistingPhoto(Map<String, dynamic> photo) async {
    final id = '${photo['id'] ?? ''}';
    if (id.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trKey('mobileLegacyDeletePhoto')),
        content: Text(
          trKey('mobileLegacyDeleteThisUploadedPhotoThisCannotBeUndone'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(trKey('commonCancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(trKey('commonDelete')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ApiClient.instance.deleteTransactionAttachment(
        widget.existing!.id,
        id,
      );
      if (mounted) {
        setState(() => _existingPhotos.removeWhere((p) => '${p['id']}' == id));
      }
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  /// 全螢幕檢視已上傳的照片，支援縮放。
  void _viewExistingPhoto(Map<String, dynamic> photo) {
    final api = ApiClient.instance;
    final url = api.attachmentFileUrl(widget.existing!.id, '${photo['id']}');
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              maxScale: 5,
              child: Center(
                child: Image.network(
                  url,
                  headers: api.mediaHeaders(),
                  fit: BoxFit.contain,
                  loadingBuilder: (c, child, progress) => progress == null
                      ? child
                      : Padding(
                          padding: EdgeInsets.all(48),
                          child: CircularProgressIndicator(),
                        ),
                  errorBuilder: (c, e, s) => Padding(
                    padding: EdgeInsets.all(48),
                    child: Text(
                      trKey('mobileLegacyFailedToLoadPhoto'),
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: IconButton(
                icon: Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) {
      if (_currencyField.currentState?.hasError == true ||
          _rateField.currentState?.hasError == true) {
        _advanced.expand();
      }
      return;
    }
    // 離線草稿不經過 API 的統一唯讀防線，所以在這裡先擋。
    if (ApiClient.instance.activeLedgerReadOnly) {
      toast(context, trKey('ledgerReadOnlyNotice'), isError: true);
      return;
    }
    final notification = widget.notificationDraft;
    if (notification != null && !_notificationDateChosen) {
      toast(context, trKey('notificationCaptureChooseDate'), isError: true);
      return;
    }
    final amount = num.parse(_amount.text.trim());
    setState(() => _saving = true);
    try {
      final api = ApiClient.instance;
      final isTransfer = _type == 'transfer';
      final body = isTransfer
          ? <String, dynamic>{
              'fromAccountId': _accountId,
              'toAccountId': _toAccountId,
              'amount': amount,
              'date': _dateStr,
              'note': _note.text.trim(),
            }
          : <String, dynamic>{
              'type': _type,
              'amount': amount,
              'currency': _currency,
              'date': _dateStr,
              'categoryId': _categoryId,
              'accountId': _accountId,
              'note': _note.text.trim(),
              'excludeFromStats': _excludeFromStats,
            };
      if (!isTransfer) {
        // 外幣交易：金額即原幣別金額；匯率留空則由後端套系統匯率。
        if (_currency != 'TWD') {
          body['originalAmount'] = amount;
          final rate = num.tryParse(_fxRate.text.trim());
          if (rate != null && rate > 0) body['fxRate'] = rate;
        }
        // 海外手續費：有手動填則送（覆寫），否則交由伺服器依卡片費率自動計算。
        final feeText = _fxFee.text.trim();
        if (_overseasApplies && feeText.isNotEmpty) {
          body['fxFee'] = num.tryParse(feeText) ?? 0;
        }
      }

      if (notification != null) {
        await _confirmNotificationDraft(notification, body);
        return;
      }

      // 編輯既有交易不支援離線草稿（計畫書 4.3：離線草稿僅涵蓋「新增」）。
      if (_isEdit) {
        if (isTransfer) {
          await api.transfer(body);
        } else {
          await api.updateTransaction(widget.existing!.id, body);
          if (_photos.isNotEmpty) {
            await api.uploadTransactionPhotos(
              widget.existing!.id,
              _photos.map((p) => p.path).toList(),
            );
          }
        }
        await _refreshDashboardWidgets();
        if (mounted) Navigator.pop(context, true);
        return;
      }

      // 新增：送出前先確認連線。離線（或送出失敗）時改存成草稿，
      // 由使用者之後明確確認再送出，App 不會自行入帳。
      if (!ConnectivityService.instance.online) {
        await _saveAsDraft(body, isTransfer: isTransfer);
        return;
      }

      String? postedId;
      try {
        if (isTransfer) {
          await api.transfer({...body, 'clientRef': _transferRef});
        } else {
          final created = await _create(body, _transactionRef);
          final id = '${created['id'] ?? ''}';
          postedId = id.isEmpty ? null : id;
          if (_photos.isNotEmpty && id.isNotEmpty) {
            try {
              await api.uploadTransactionPhotos(
                id,
                _photos.map((p) => p.path).toList(),
              );
            } on ApiException catch (e) {
              if (isRetryableStatus(e.statusCode)) rethrow;
              // 交易已經記好，只有照片不被接受。留在表單會讓人以為沒存到，
              // 改了內容再按一次，伺服器認得同一個識別碼，也不會更新。
              if (mounted) {
                toast(
                  context,
                  '${trKey('featuresTransactionsMessagesPhotoUploadFailed')}：$e',
                  isError: true,
                );
              }
            }
          }
        }
      } on ApiException catch (e) {
        // 連線相關錯誤改成草稿；驗證／權限錯誤直接顯示（不可重試的 4xx）。
        if (!isRetryableStatus(e.statusCode)) {
          rethrow;
        }
        await _saveAsDraft(body, isTransfer: isTransfer, postedId: postedId);
        return;
      }
      await _refreshDashboardWidgets();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        toast(context, '$e');
      }
    }
  }

  /// 新增一筆收支。伺服器認得 [ref]、沒有再新增時，表示上一次其實已經記好，
  /// 改用這次的內容更新，否則使用者後來改的金額會不見。
  Future<Map<String, dynamic>> _create(
    Map<String, dynamic> body,
    String ref,
  ) async {
    final api = ApiClient.instance;
    final created = await api.createTransaction({...body, 'clientRef': ref});
    final id = '${created['id'] ?? ''}';
    if (created['inserted'] == false && id.isNotEmpty) {
      await api.updateTransaction(id, body);
    }
    return created;
  }

  Future<void> _confirmNotificationDraft(
    NotificationDraft draft,
    Map<String, dynamic> body,
  ) async {
    final api = ApiClient.instance;
    await _saveNotificationEdits(draft);
    if (!mounted) return;
    if (!api.isLoggedIn ||
        !api.isPersonalLedgerFor(draft.ownerId) ||
        NotificationCapturePlatform.snapshot.value.ownerId != draft.ownerId) {
      throw StateError(trKey('notificationCapturePersonalLedger'));
    }
    if (!ConnectivityService.instance.online) {
      toast(context, trKey('notificationCaptureConfirmLater'));
      setState(() => _saving = false);
      return;
    }

    final Map<String, dynamic> created;
    try {
      created = await _create(body, draft.id);
    } on ApiException catch (error) {
      if (!isRetryableStatus(error.statusCode)) rethrow;
      if (mounted) {
        toast(context, trKey('notificationCaptureConfirmLater'));
        setState(() => _saving = false);
      }
      return;
    }
    final id = '${created['id'] ?? ''}';
    if (id.isEmpty) throw StateError(trKey('notificationCaptureConfirmLater'));

    // Posting and uploading optional photos are distinct outcomes. Retire the
    // draft once the ledger acknowledges the transaction, even if photos fail.
    final notices = <String>[];
    try {
      await NotificationCapturePlatform.discard(draft);
    } catch (_) {
      notices.add(trKey('notificationCapturePostedCleanup'));
    }
    if (!mounted ||
        !api.isLoggedIn ||
        NotificationCapturePlatform.snapshot.value.ownerId != draft.ownerId) {
      return;
    }
    if (created['inserted'] == false) {
      notices.add(trKey('offlineDraftsSynced'));
    }
    if (_photos.isNotEmpty && api.isPersonalLedgerFor(draft.ownerId)) {
      try {
        await api.uploadTransactionPhotos(
          id,
          _photos.map((photo) => photo.path).toList(),
        );
      } catch (_) {
        notices.add(trKey('featuresTransactionsMessagesPhotoUploadFailed'));
      }
    }
    if (mounted && notices.isNotEmpty) {
      toast(context, notices.join('\n'));
    }
    await _refreshDashboardWidgets();
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _saveNotificationEdits(NotificationDraft draft) async {
    final validScope =
        ApiClient.instance.isLoggedIn &&
        ApiClient.instance.isPersonalLedgerFor(draft.ownerId);
    if (!validScope) {
      throw StateError(trKey('notificationCapturePersonalLedger'));
    }
    final saved = await NotificationCapturePlatform.saveEdits(draft, {
      'amount': _amount.text.trim(),
      'currency': _currency,
      'note': _note.text.trim(),
      if (_notificationDateChosen) 'date': _dateStr,
      if (_accountId != null) 'accountId': _accountId,
      if (_categoryId != null) 'categoryId': _categoryId,
      'fxRate': _fxRate.text.trim(),
      'fxFee': _fxFee.text.trim(),
      'excludeFromStats': _excludeFromStats,
    });
    if (!saved) throw StateError(trKey('notificationCaptureStorageError'));
  }

  Future<void> _saveNotificationAndClose(NotificationDraft draft) async {
    setState(() => _saving = true);
    try {
      await _saveNotificationEdits(draft);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        toast(context, trKey('notificationCaptureStorageError'), isError: true);
        setState(() => _saving = false);
      }
    }
  }

  /// 把這次輸入存成離線草稿。[postedId] 有值時交易已經入帳，草稿只用來補傳照片。
  ///
  /// 草稿帶穩定的冪等識別，之後送出時用同一識別，因此不會重複入帳。
  /// 照片一併複製到 App 私有目錄，避免使用者以為照片已遺失。
  Future<void> _saveAsDraft(
    Map<String, dynamic> body, {
    required bool isTransfer,
    String? postedId,
  }) async {
    final service = OfflineDraftService.instance;
    final draft = await service.save(
      payload: body,
      clientRef: isTransfer ? _transferRef : _transactionRef,
      postedTransactionId: postedId,
      kind: isTransfer
          ? OfflineDraftKind.transfer
          : OfflineDraftKind.transaction,
      photoPaths: _photos.map((p) => p.path).toList(),
    );
    // 交易已經入帳，照片又存不下來（例如空間不足）：草稿沒有東西可以補傳。
    final nothingLeft = postedId != null && draft.photoPaths.isEmpty;
    if (nothingLeft) await service.discard(draft);
    if (!mounted) return;
    setState(() => _saving = false);
    toast(
      context,
      trKey(switch ((postedId, nothingLeft)) {
        (null, _) => 'offlineDraftsSavedHint',
        (_, true) => 'offlineDraftsPostedNoPhotoHint',
        _ => 'offlineDraftsPostedPhotoHint',
      }),
      isError: nothingLeft,
    );
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _refreshDashboardWidgets() async {
    try {
      final now = DateTime.now();
      final ym = '${now.year}-${now.month.toString().padLeft(2, '0')}';
      final json = await ApiClient.instance.dashboard(ym);
      await AppWidgetSync.updateDashboard(Dashboard.fromJson(json));
      final rawBudgets = await ApiClient.instance.budgets(ym);
      final rawCategories = await ApiClient.instance.categories();
      final budgets = rawBudgets
          .map((e) => Budget.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
      final categories = rawCategories
          .map((e) => Category.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
      await AppWidgetSync.updateBudgetAlerts(
        yearMonth: ym,
        budgets: budgets,
        categoryNames: {
          for (final category in categories) category.id: category.name,
        },
      );
    } catch (_) {
      // 小工具同步失敗不應阻斷交易儲存。
    }
  }

  /// 刪除目前編輯中的交易（需確認）。國外刷卡手續費等連動交易由後端一併處理。
  Future<void> _confirmDelete() async {
    final e = widget.existing;
    if (e == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trKey('mobileLegacyDeleteTransaction')),
        content: Text(
          trKey('mobileDynamicDeleteTransactionDate', {'date': e.date}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(trKey('commonCancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(trKey('commonDelete')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || ApiClient.instance.activeLedgerReadOnly) {
      return;
    }
    setState(() => _saving = true);
    try {
      await ApiClient.instance.deleteTransaction(e.id);
      await _refreshDashboardWidgets();
      if (mounted) Navigator.pop(context, true);
    } catch (err) {
      if (mounted) {
        setState(() => _saving = false);
        toast(context, '$err');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final notification = widget.notificationDraft;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          notification != null
              ? trKey('notificationCaptureReviewTitle')
              : _isEdit
              ? trKey('featuresTransactionsEdit')
              : trKey('mobileLegacyAddTransaction'),
        ),
        actions: [
          if (notification != null)
            IconButton(
              tooltip: trKey('notificationCaptureSaveDraft'),
              icon: const Icon(Icons.save_outlined),
              onPressed: _saving
                  ? null
                  : () => _saveNotificationAndClose(notification),
            ),
          if (_isEdit && !ApiClient.instance.activeLedgerReadOnly)
            IconButton(
              tooltip: trKey('mobileLegacyDeleteTransaction'),
              icon: Icon(Icons.delete_outline),
              onPressed: _saving ? null : _confirmDelete,
            ),
        ],
      ),
      bottomNavigationBar: FutureBuilder<void>(
        future: _loadFuture,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done || snap.hasError) {
            return const SizedBox.shrink();
          }
          return _TransactionFormFooter(
            saving: _saving,
            onCancel: () => Navigator.pop(context),
            onSave: _save,
            saveLabel: notification == null
                ? null
                : trKey('notificationCaptureConfirm'),
          );
        },
      ),
      body: FutureBuilder<void>(
        future: _loadFuture,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Text(
                trKey('mobileDynamicFailedToLoad', {'value': snap.error}),
              ),
            );
          }
          return _buildForm(context);
        },
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final categories = _selectableCats;
    final parentNames = {
      for (final parent in _categories.where((c) => c.isParent))
        parent.id: parent.name,
    };
    final selectedCategory = categories.any((item) => item.id == _categoryId)
        ? _categoryId
        : null;
    return Form(
      key: _formKey,
      child: ListView(
        // 底部加上系統導覽列（edge-to-edge）高度，避免「儲存」鈕被手機功能鍵蓋住。
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          // Keep validators mounted when their fields are below the viewport.
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.notificationDraft case final NotificationDraft draft)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: Text(draft.sourceName),
                  subtitle: Text(
                    draft.possibleDuplicate
                        ? trKey('notificationCaptureCompare')
                        : trKey('dashboardOverviewExpense'),
                  ),
                )
              else if (!_isEdit)
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'expense',
                      label: Text(trKey('dashboardOverviewExpense')),
                    ),
                    ButtonSegment(
                      value: 'income',
                      label: Text(trKey('dashboardOverviewIncome')),
                    ),
                    ButtonSegment(
                      value: 'transfer',
                      label: Text(trKey('featuresTransactionsTransfer')),
                    ),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => setState(() {
                    _type = s.first;
                    _categoryId = null;
                  }),
                ),
              SizedBox(height: 16),
              TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: trKey('dashboardTableAmount'),
                  suffixText: _type == 'transfer'
                      ? _selectedAccount?.currency
                      : _currency,
                  prefixIcon: Icon(Icons.attach_money),
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
                validator: (v) {
                  final n = num.tryParse(v?.trim() ?? '');
                  if (n == null || !n.isFinite || n <= 0) {
                    return trKey('mobileLegacyEnterAnAmountGreaterThan0');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              if (widget.notificationDraft != null) ...[
                ListTile(
                  shape: RoundedRectangleBorder(
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: ApRadius.rSm,
                  ),
                  leading: Icon(Icons.calendar_today),
                  title: Text(trKey('dashboardTableDate')),
                  subtitle: Text(
                    widget.notificationDraft != null && !_notificationDateChosen
                        ? trKey('notificationCaptureChooseDate')
                        : _dateStr,
                  ),
                  onTap: _pickDate,
                ),
                const SizedBox(height: 16),
              ],
              if (_type == 'transfer') ...[
                _accountDropdown(
                  label: trKey('mobileLegacyFromAccount'),
                  value: _accountId,
                  onChanged: (v) => setState(() => _accountId = v),
                ),
                SizedBox(height: 16),
                _accountDropdown(
                  label: trKey('mobileLegacyToAccount'),
                  value: _toAccountId,
                  onChanged: (v) => setState(() => _toAccountId = v),
                  validator: (v) {
                    if (v == null) {
                      return trKey('mobileLegacySelectADestinationAccount');
                    }
                    if (v == _accountId) {
                      return trKey(
                        'mobileLegacyTheSourceAndDestinationAccountsMustDiffer',
                      );
                    }
                    return null;
                  },
                ),
              ] else ...[
                DropdownButtonFormField<String>(
                  menuMaxHeight: 420,
                  key: ValueKey('category_${_type}_$selectedCategory'),
                  initialValue: selectedCategory,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: trKey('dashboardTableCategory'),
                    prefixIcon: const Icon(Icons.category_outlined),
                  ),
                  items: [
                    for (final category in categories)
                      DropdownMenuItem(
                        value: category.id,
                        child: Text(
                          parentNames.containsKey(category.parentId)
                              ? '${parentNames[category.parentId]} › ${category.name}'
                              : category.name,
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => _categoryId = value),
                  validator: (value) => value == null
                      ? trKey('mobileLegacySelectASubcategory')
                      : null,
                ),
                const SizedBox(height: 16),
                _accountDropdown(
                  label: trKey('featuresCommonAccount'),
                  value: _accountId,
                  onChanged: (v) => setState(() {
                    _accountId = v;
                    // 換帳戶時幣別跟著帳戶走，並清掉手動匯率（與網頁版一致）。
                    final a = _selectedAccount;
                    if (a != null && widget.notificationDraft == null) {
                      _currency = a.currency;
                      _currencyInput?.text = _currency;
                      _fxRate.clear();
                    }
                  }),
                ),
              ],
              const SizedBox(height: 16),
              OptionGroup(
                label: trKey('uxTransactionDetails'),
                hint: widget.notificationDraft == null ? _dateStr : null,
                initiallyExpanded: _isEdit,
                maintainState: true,
                children: [
                  if (widget.notificationDraft == null) ...[
                    ListTile(
                      shape: RoundedRectangleBorder(
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        borderRadius: ApRadius.rSm,
                      ),
                      leading: Icon(Icons.calendar_today),
                      title: Text(trKey('dashboardTableDate')),
                      subtitle: Text(
                        widget.notificationDraft != null &&
                                !_notificationDateChosen
                            ? trKey('notificationCaptureChooseDate')
                            : _dateStr,
                      ),
                      onTap: _pickDate,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: _note,
                    decoration: InputDecoration(
                      labelText: trKey('mobileLegacyNoteOptional'),
                      prefixIcon: Icon(Icons.notes),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_type != 'transfer') ...[
                    if (_existingPhotos.isNotEmpty) ...[
                      SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          trKey('mobileDynamicUploadedPhotosCount', {
                            'count': _existingPhotos.length,
                          }),
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final photo in _existingPhotos)
                            Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: InkWell(
                                    onTap: () => _viewExistingPhoto(photo),
                                    child: Image.network(
                                      ApiClient.instance.attachmentFileUrl(
                                        widget.existing!.id,
                                        '${photo['id']}',
                                      ),
                                      headers: ApiClient.instance
                                          .mediaHeaders(),
                                      width: 76,
                                      height: 76,
                                      fit: BoxFit.cover,
                                      loadingBuilder: (c, child, progress) =>
                                          progress == null
                                          ? child
                                          : SizedBox(
                                              width: 76,
                                              height: 76,
                                              child: Center(
                                                child: SizedBox(
                                                  width: 20,
                                                  height: 20,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                ),
                                              ),
                                            ),
                                      errorBuilder: (c, e, s) => Container(
                                        width: 76,
                                        height: 76,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerHighest,
                                        child: Icon(
                                          Icons.broken_image_outlined,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  child: InkWell(
                                    onTap: _saving
                                        ? null
                                        : () => _removeExistingPhoto(photo),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: 0.65,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      padding: const EdgeInsets.all(3),
                                      child: Icon(
                                        Icons.close,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                    SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _pickPhotos,
                      icon: Icon(Icons.photo_library_outlined),
                      label: Text(
                        _photos.isEmpty
                            ? trKey('mobileLegacyAddPhotosOptional')
                            : trKey('mobileDynamicAddPhotosCount', {
                                'count': _photos.length,
                              }),
                      ),
                    ),
                    if (_photos.isNotEmpty ||
                        (_isEdit && _existingPhotos.isNotEmpty)) ...[
                      SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _saving || _ocrRunning ? null : _scanReceipt,
                        icon: _ocrRunning
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(Icons.document_scanner_outlined),
                        label: Text(
                          _ocrRunning
                              ? trKey('featuresTransactionsScanningReceipt')
                              : trKey('featuresTransactionsScanReceipt'),
                        ),
                      ),
                    ],
                    if (_photos.isNotEmpty) ...[
                      SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (var i = 0; i < _photos.length; i++)
                            Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.file(
                                    File(_photos[i].path),
                                    width: 76,
                                    height: 76,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  child: InkWell(
                                    onTap: _saving
                                        ? null
                                        : () => _removePhoto(i),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: 0.65,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      padding: const EdgeInsets.all(3),
                                      child: Icon(
                                        Icons.close,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
              const SizedBox(height: 12),
              OptionGroup(
                label: trKey('uxAdvancedOptions'),
                hint: _type == 'transfer' ? null : _currency,
                controller: _advanced,
                maintainState: true,
                children: [
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final delta in [50, 100, 500, 1000])
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text('+$delta'),
                          onPressed: () {
                            final current =
                                num.tryParse(_amount.text.trim()) ?? 0;
                            final next = current + delta;
                            setState(() {
                              _amount.text = next == next.roundToDouble()
                                  ? next.toInt().toString()
                                  : next.toString();
                            });
                          },
                        ),
                      if (_amount.text.isNotEmpty)
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(trKey('commonClear')),
                          avatar: const Icon(
                            Icons.backspace_outlined,
                            size: 14,
                          ),
                          onPressed: () {
                            setState(() {
                              _amount.clear();
                            });
                          },
                        ),
                    ],
                  ),
                  if (_type != 'transfer') ...[
                    const SizedBox(height: 12),
                    Autocomplete<String>(
                      initialValue: TextEditingValue(text: _currency),
                      optionsBuilder: (value) {
                        final query = value.text.trim().toUpperCase();
                        if (query.isEmpty) return _currencyOptions;
                        return _currencyOptions.where(
                          (c) => c.startsWith(query),
                        );
                      },
                      onSelected: (value) => setState(() {
                        _currency = value;
                        _fxRate.clear();
                      }),
                      fieldViewBuilder:
                          (context, controller, focusNode, onFieldSubmitted) {
                            _currencyInput = controller;
                            return TextFormField(
                              key: _currencyField,
                              controller: controller,
                              focusNode: focusNode,
                              maxLength: 3,
                              textCapitalization: TextCapitalization.characters,
                              decoration: InputDecoration(
                                labelText: trKey('featuresCommonCurrency'),
                                prefixIcon: Icon(Icons.payments_outlined),
                                border: OutlineInputBorder(),
                                counterText: '',
                              ),
                              onChanged: (value) {
                                final normalized = value.trim().toUpperCase();
                                setState(() {
                                  _currency = normalized;
                                  _fxRate.clear();
                                });
                                if (value != normalized) {
                                  controller.value = TextEditingValue(
                                    text: normalized,
                                    selection: TextSelection.collapsed(
                                      offset: normalized.length,
                                    ),
                                  );
                                }
                              },
                              validator: (value) =>
                                  RegExp(r'^[A-Z]{3}$')
                                      .hasMatch(value?.trim() ?? '')
                                  ? null
                                  : trKey(
                                      'featuresAccountsMessagesCurrencyInvalid',
                                    ),
                            );
                          },
                    ),
                    if (_currency != 'TWD') ...[
                      SizedBox(height: 16),
                      TextFormField(
                        key: _rateField,
                        controller: _fxRate,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: trKey(
                            'mobileDynamicExchangeRateForCurrency',
                            {'currency': _currency},
                          ),
                          helperText: trKey(
                            'featuresTransactionsFxRatePlaceholder',
                          ),
                          prefixIcon: Icon(Icons.currency_exchange),
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final s = v?.trim() ?? '';
                          if (s.isEmpty) return null;
                          final n = num.tryParse(s);
                          if (n == null || n <= 0) {
                            return trKey(
                              'mobileLegacyExchangeRateMustBeGreaterThan0',
                            );
                          }
                          return null;
                        },
                      ),
                    ],
                    if (_overseasApplies) ...[
                      SizedBox(height: 16),
                      TextFormField(
                        controller: _fxFee,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: trKey(
                            'mobileLegacyForeignTransactionFeeInTwdOptional',
                          ),
                          helperText: trKey('mobileDynamicCardRateAutoFee', {
                            'rate': _selectedAccount!.overseasFeeRate,
                          }),
                          prefixIcon: Icon(Icons.currency_exchange),
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(trKey('featuresCommonExcludeFromStats')),
                      value: _excludeFromStats,
                      onChanged: (v) => setState(() => _excludeFromStats = v),
                    ),
                  ],
                ],
              ),
              SizedBox(height: 24),
            ],
          ),
        ],
      ),
    );
  }

  Widget _accountDropdown({
    required String label,
    required String? value,
    required ValueChanged<String?> onChanged,
    String? Function(String?)? validator,
  }) {
    final hasVal = value != null && _accounts.any((a) => a.id == value);
    final safeValue = hasVal ? value : null;
    return DropdownButtonFormField<String>(
      key: ValueKey('acc_${label}_$safeValue'),
      initialValue: safeValue,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(Icons.account_balance_wallet_outlined),
        border: OutlineInputBorder(),
      ),
      items: [
        for (final a in _accounts)
          DropdownMenuItem(
            value: a.id,
            child: Text('${a.name}（${a.currency}）'),
          ),
      ],
      onChanged: onChanged,
      validator:
          validator ??
          (v) => v == null ? trKey('mobileLegacySelectAnAccount') : null,
    );
  }
}

class _TransactionFormFooter extends StatelessWidget {
  final bool saving;
  final VoidCallback onCancel;
  final VoidCallback onSave;
  final String? saveLabel;

  const _TransactionFormFooter({
    required this.saving,
    required this.onCancel,
    required this.onSave,
    this.saveLabel,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        elevation: 3,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: saving ? null : onCancel,
                  child: Text(trKey('commonCancel')),
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: saving ? null : onSave,
                  child: saving
                      ? SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(saveLabel ?? trKey('commonSave')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
