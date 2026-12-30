import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanPick;
import '../settings/settings_notice.dart';
import '../transactions/tx_category_picker.dart';
import '../transactions/tx_refs.dart';
import 'invoice_models.dart';

/// 分攤方式的選項與說明，發票設定也用這兩個。
List<(String, String)> allocationMethods() => [
  ('proportional', trKey('uiInvoicesPayProportional')),
  ('manual', trKey('uiInvoicesPayManual')),
];

String allocationHint(String method) => trKey(
  method == 'manual'
      ? 'uiInvoicesSettingsManualHint'
      : 'uiInvoicesSettingsProportionalHint',
);

/// 存一次修改，改好了回傳 true。
typedef SaveAllocation = Future<bool> Function(
  Map<String, dynamic> change,
  bool Function(InvoiceDetail now) done,
);

/// 付款與品項分類：禮券折抵多少、每個品項算哪一類、實付怎麼分到品項上。
/// 平常用不到，先收起來。
class Allocation extends StatefulWidget {
  const Allocation({
    super.key,
    required this.invoice,
    required this.refs,
    required this.locked,
    required this.open,
    required this.onOpen,
    required this.onSave,
  });

  final InvoiceDetail invoice;
  final TxRefs? refs;

  /// 正在存別的修改。
  final bool locked;
  final bool open;
  final ValueChanged<bool> onOpen;
  final SaveAllocation onSave;

  @override
  State<Allocation> createState() => _AllocationState();
}

class _AllocationState extends State<Allocation> {
  late final _voucher = _field(widget.invoice.voucherAmount);

  /// 整張用禮券付清時，折抵就是發票總額，不能改。
  late final _full = _field(widget.invoice.total);
  late final _amounts = [
    for (final item in widget.invoice.items)
      _field(item.manualAmount ?? item.netAmount),
  ];
  late final _categories = [
    for (final item in widget.invoice.items) item.categoryId,
  ];
  late String _method = widget.invoice.allocationMethod;
  late bool _covered = widget.invoice.covered;
  bool _saving = false;
  String? _error;

  /// 打開時的內容，沒有改就不能存。
  late final _before = _now;

  TextEditingController _field(num? value) =>
      TextEditingController(text: '${value ?? ''}')..addListener(_typed);

  void _typed() => setState(() {});

  @override
  void initState() {
    super.initState();
    _before;
  }

  @override
  void dispose() {
    for (final field in [_voucher, _full, ..._amounts]) {
      field.dispose();
    }
    super.dispose();
  }

  String get _now => [
    _method,
    _covered,
    _voucher.text,
    ..._categories,
    for (final field in _amounts) field.text,
  ].join('\n');

  /// 整數新台幣，還沒填或不是整數時是 null。
  static int? _whole(String text) =>
      RegExp(r'^\d+$').hasMatch(text.trim()) ? int.parse(text.trim()) : null;

  num? get _paid =>
      widget.invoice.transactionId == null ? null : widget.invoice.paidAmount;

  /// 每個品項的實付由自己填。綁到支出、知道實際付了多少之後才能填。
  bool get _byHand =>
      _method == 'manual' && _paid != null && widget.invoice.items.isNotEmpty;

  int get _sum =>
      _amounts.fold(0, (sum, field) => sum + (_whole(field.text) ?? 0));

  Future<void> _save() async {
    if (_saving || widget.locked) return;
    final voucher = _voucher.text.trim();
    final unfinished = _amounts.any((field) => _whole(field.text) == null);
    final problem = voucher.isNotEmpty && _whole(voucher) == null
        ? trKey('uiInvoicesPayWholeVoucher')
        : _byHand && (unfinished || _sum != _paid)
        ? trKey('uiInvoicesPayMustAddUp')
        : null;
    if (problem != null) return setState(() => _error = problem);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _error = null;
      _saving = true;
    });
    final items = widget.invoice.items;
    final (method, covered) = (_method, _covered);
    final categories = [..._categories];
    final num? amount = covered ? widget.invoice.total : _whole(voucher);
    // 還不能自己填的時候，原本存的金額照原樣送回，才不會不見。
    final manual = [
      for (final (index, item) in items.indexed)
        _byHand ? _whole(_amounts[index].text) : item.manualAmount,
    ];
    await widget.onSave(
      {
        'allocationMethod': method,
        'voucherAmount': amount,
        'fullyVoucherCovered': covered,
        'items': [
          for (final (index, item) in items.indexed)
            {
              'id': item.id,
              'categoryId': categories[index],
              'manualAmount': manual[index],
            },
        ],
      },
      (now) =>
          now.allocationMethod == method &&
          now.voucherAmount == amount &&
          now.covered == covered &&
          now.items.length == categories.length &&
          now.items.indexed.every(
            (entry) =>
                entry.$2.categoryId == categories[entry.$1] &&
                (method != 'manual' ||
                    entry.$2.manualAmount == manual[entry.$1]),
          ),
    );
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _pick(int index) async {
    final picked = await txPickCategory(
      context,
      refs: widget.refs!,
      kinds: const ['expense'],
      value: _categories[index] ?? '',
      parents: true,
      extras: [('', trKey('uiTxInvoiceSameCategory'))],
      title: widget.invoice.items[index].name,
    );
    if (picked == null || !mounted) return;
    setState(() => _categories[index] = picked.id.isEmpty ? null : picked.id);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final invoice = widget.invoice;
    return ApCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: widget.open,
            child: ApRow(
              title: trKey('uiInvoicesPayTitle'),
              subtitle: invoice.allocationPending
                  ? trKey('uiInvoicesPayPending')
                  : null,
              trailing: Icon(
                widget.open ? ApIcons.chevronUp : ApIcons.chevronDown,
                size: 20,
                color: p.text3,
              ),
              onTap: () => widget.onOpen(!widget.open),
            ),
          ),
          ApExpand(
            open: widget.open,
            // 沒有展開的不用先建立欄位。
            child: Builder(
              builder: (context) => AbsorbPointer(
                absorbing: _saving || widget.locked,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 20,
                    children: _fields(context),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _fields(BuildContext context) {
    final p = context.ap;
    final invoice = widget.invoice;
    final items = invoice.items;
    return [
      if (invoice.allocationPending)
        SettingNotice(trKey('featuresInvoicesPendingAllocation')),
      if (invoice.allocationPending && invoice.unallocated > 0)
        _Money(
          label: trKey('uiInvoicesPayUnallocated'),
          values: [invoice.unallocated],
        ),
      ApField(
        label:
            '${trKey('featuresInvoicesVoucherAmount')}（${trKey('uiCoreOptional')}）',
        controller: _covered ? _full : _voucher,
        enabled: !_covered,
        keyboardType: TextInputType.number,
        helper: trKey('uiInvoicesPayVoucherHint'),
      ),
      if (invoice.transactionId == null && invoice.total > 0)
        ClipRRect(
          borderRadius: BorderRadius.circular(ApCorner.control),
          child: ColoredBox(
            color: p.surface2,
            child: ApSwitchRow(
              title: trKey('uiInvoicesPayCovered'),
              subtitle: trKey('uiInvoicesPayCoveredHint'),
              value: _covered,
              onChanged: (value) => setState(() => _covered = value),
            ),
          ),
        ),
      if (items.isNotEmpty) ...[
        ApFieldFrame(
          label: trKey('featuresInvoicesAllocationMethod'),
          helper: allocationHint(_method),
          child: ApSegmented(
            options: allocationMethods(),
            value: _method,
            onChanged: (value) => setState(() => _method = value),
          ),
        ),
        if (_method == 'manual' && !_byHand)
          Text(
            trKey('uiInvoicesPayBindFirst'),
            style: ApType.sub.copyWith(color: p.text2),
          ),
        for (var index = 0; index < items.length; index++)
          _item(context, index),
        if (_byHand)
          _Money(
            label: trKey('uiInvoicesPaySum'),
            values: [_sum, _paid!],
            warn: _sum != _paid,
          ),
      ],
      if (_error case final error?)
        SettingNotice(error, kind: NoticeKind.bad, live: true),
      ApButton.outline(
        label: trKey('uiInvoicesPaySave'),
        busy: _saving,
        // 支出的金額改過之後要重新確認，內容沒有改也能存。
        onPressed: _now == _before && !invoice.allocationPending ? null : _save,
      ),
    ];
  }

  /// 品名寫一次就好，下面的欄位用報讀軟體時會先聽到品名。
  Widget _item(BuildContext context, int index) {
    final p = context.ap;
    final item = widget.invoice.items[index];
    return Semantics(
      key: ValueKey(item.id),
      container: true,
      explicitChildNodes: true,
      label: item.name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(
                child: Text(
                  item.name,
                  style: ApType.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (item.subtotal case final price?)
                ApMoney(price, style: ApType.body.copyWith(color: p.text2)),
            ],
          ),
          PlanPick(
            label: trKey('uiInvoicesRecordCategory'),
            value: switch (_categories[index]) {
              null => trKey('uiTxInvoiceSameCategory'),
              final id => switch (widget.refs?.categoryPath(id)) {
                final path? when path.isNotEmpty => path,
                _ => trKey('uiTxChosenCategory'),
              },
            },
            onTap: widget.refs == null ? null : () => _pick(index),
          ),
          if (_byHand)
            ApField(
              label: trKey('uiTxInvoiceNetPaid'),
              controller: _amounts[index],
              keyboardType: TextInputType.number,
            ),
        ],
      ),
    );
  }
}

/// 一行文字加金額，例如「已填 150 ／ 185」。
class _Money extends StatelessWidget {
  const _Money({required this.label, required this.values, this.warn = false});

  final String label;
  final List<num> values;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final style = ApType.body.copyWith(
      color: warn ? p.warn : p.text2,
      fontWeight: warn ? FontWeight.w600 : null,
    );
    return MergeSemantics(
      child: Wrap(
        spacing: 6,
        children: [
          Text(label, style: style),
          for (final (index, value) in values.indexed) ...[
            if (index > 0) Text('／', style: style),
            ApMoney(value, style: style),
          ],
        ],
      ),
    );
  }
}
