import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import 'add_form.dart';
import 'add_loader.dart';
import 'plain_error.dart';

/// 選帳戶。停用的信用卡不會出現在支出裡，因為伺服器不收。
Future<String?> pickAccount(
  BuildContext context,
  AddForm form, {
  required String title,
  required String? value,
  String? except,
}) async {
  final picked = await apPickOption<String>(
    context,
    title: title,
    value: value,
    options: [
      for (final Account a in form.choices)
        if (a.id != except)
          ApOption(
            a.id,
            a.name,
            detail: [
              a.currency,
              if (!amountsHidden.value)
                formatMoney(a.balance, currency: a.currency),
            ].join('・'),
          ),
    ],
  );
  return picked?.value;
}

/// 店名或備註。下面是以前寫過的店名，點一下就帶入。
Future<String?> editNote(
  BuildContext context, {
  required String note,
  required Iterable<String> shops,
  ValueChanged<String>? onTyping,
}) {
  final controller = TextEditingController(text: note);
  return apShowSheet<String>(
    context,
    title: trKey('uiAddNote'),
    doneLabel: trKey('uiAppDone'),
    onDone: () =>
        Navigator.of(context, rootNavigator: true).pop(controller.text),
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final query = controller.text.trim().toLowerCase();
          final hints = shops
              .where(
                (shop) =>
                    shop.length <= 20 &&
                    shop.toLowerCase().contains(query) &&
                    shop.toLowerCase() != query,
              )
              .take(6);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ApField(
                label: trKey('mobileLegacyNoteOptional'),
                controller: controller,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onChanged: onTyping,
                onSubmitted: (text) => Navigator.pop(context, text),
              ),
              if (hints.isNotEmpty) const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final shop in hints)
                    ApChip(
                      label: shop,
                      onTap: () => Navigator.pop(context, shop),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );
}

const _currencies = [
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
  'KRW',
  'THB',
];

/// 選幣別：目前的、帳戶有的、常見的。清單沒有的可以直接打三個字母。
Future<String?> pickCurrency(BuildContext context, AddForm form) {
  final options = {
    if (form.currency.isNotEmpty) form.currency,
    'TWD',
    for (final a in form.accounts) a.currency,
    ..._currencies,
  };
  var query = '';
  return apShowSheet<String>(
    context,
    title: trKey('featuresCommonCurrency'),
    scrollable: false,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final code = query.trim().toUpperCase();
        final found = options.where((c) => c.startsWith(code)).toList();
        final custom =
            RegExp(r'^[A-Z]{3}$').hasMatch(code) && !options.contains(code);
        return SizedBox(
          height: MediaQuery.sizeOf(context).height * .6,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: ApSearchField(
                  label: trKey('uiAddSearchCurrency'),
                  onChanged: (text) => setState(() => query = text),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final c in [if (custom) code, ...found])
                      ApRow(
                        key: ValueKey('pick-currency-$c'),
                        title: custom && c == code
                            ? trKey('uiAddUseCurrency', {'currency': c})
                            : c,
                        amount: c == form.currency
                            ? Icon(
                                ApIcons.check,
                                size: 20,
                                color: context.ap.accentText,
                              )
                            : null,
                        onTap: () => Navigator.pop(context, c),
                      ),
                    if (!custom && found.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          trKey('featuresAccountsMessagesCurrencyInvalid'),
                          textAlign: TextAlign.center,
                          style: ApType.body.copyWith(color: context.ap.text2),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// 匯率與海外手續費。留空就用系統匯率與卡片費率。
Future<void> editRate(BuildContext context, AddForm form) {
  final rate = TextEditingController(text: form.fxRate);
  final fee = TextEditingController(text: form.fxFee);
  final tried = ValueNotifier(form.problem == AddProblem.rate);
  final number = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
  return apShowSheet<void>(
    context,
    title: trKey('uiAddRateTitle'),
    doneLabel: trKey('uiAppDone'),
    onDone: () {
      final ok =
          validRate(rate.text.trim()) &&
          (!form.feeApplies || validFee(fee.text.trim()));
      if (!ok) {
        tried.value = true;
        return;
      }
      form.setRate(rate.text, fee.text);
      Navigator.of(context, rootNavigator: true).pop();
    },
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: ListenableBuilder(
        listenable: Listenable.merge([tried, rate, fee]),
        builder: (context, _) => Column(
          children: [
            ApField(
              label: trKey('mobileDynamicExchangeRateForCurrency', {
                'currency': form.currency,
              }),
              controller: rate,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: number,
              helper: trKey('featuresTransactionsFxRatePlaceholder'),
              error: tried.value && !validRate(rate.text.trim())
                  ? trKey('mobileLegacyExchangeRateMustBeGreaterThan0')
                  : null,
            ),
            if (form.feeApplies) ...[
              const SizedBox(height: 16),
              ApField(
                label: trKey('mobileLegacyForeignTransactionFeeInTwdOptional'),
                controller: fee,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: number,
                // 沒有費率的帳戶不會自動算，只是原本就有手續費。
                helper: (form.account?.overseasFeeRate ?? 0) > 0
                    ? trKey('mobileDynamicCardRateAutoFee', {
                        'rate': form.account!.overseasFeeRate,
                      })
                    : null,
                error: tried.value && !validFee(fee.text.trim())
                    ? trKey('uiAddFeeInvalid')
                    : null,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// 選標籤，沒有的可以直接新增。
Future<void> pickTags(
  BuildContext context,
  AddForm form,
  AddLoader loader, {
  required Future<TxnTag> Function(String name) onCreate,
}) => apShowSheet<void>(
  context,
  title: trKey('uiAddTags'),
  builder: (context) =>
      _TagSheet(form: form, loader: loader, onCreate: onCreate),
);

class _TagSheet extends StatefulWidget {
  const _TagSheet({
    required this.form,
    required this.loader,
    required this.onCreate,
  });

  final AddForm form;
  final AddLoader loader;
  final Future<TxnTag> Function(String name) onCreate;

  @override
  State<_TagSheet> createState() => _TagSheetState();
}

class _TagSheetState extends State<_TagSheet> {
  /// 伺服器規定每筆交易最多幾個標籤、名稱最長幾個字。
  static const _most = 20;
  static const _longest = 30;

  final _search = TextEditingController();
  String? _error;
  bool _busy = false;

  AddForm get _form => widget.form;

  @override
  void initState() {
    super.initState();
    if (_form.tags.isEmpty) _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ok = await widget.loader.loadTags();
    if (mounted) {
      setState(() => _error = ok ? null : trKey('uiAppErrorTitle'));
    }
  }

  void _toggle(String id) {
    final ids = {..._form.tagIds};
    if (!ids.remove(id)) {
      if (ids.length >= _most) {
        setState(() => _error = trKey('uiAddTagsFull', {'count': _most}));
        return;
      }
      ids.add(id);
    }
    setState(() => _error = null);
    _form.setTags(ids);
  }

  Future<void> _create(String name) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final tag = await widget.onCreate(name);
      _form.tags = [..._form.tags, tag];
      _search.clear();
      _toggle(tag.id);
    } catch (error) {
      if (mounted) setState(() => _error = plainError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_form, _search]),
    builder: (context, _) {
      final name = _search.text.trim();
      final query = name.toLowerCase();
      final known = {
        for (final tag in [..._form.tags, ...?_form.existing?.tags])
          if (tag.isActive || _form.tagIds.contains(tag.id)) tag.id: tag,
      }.values;
      final shown = known.where((t) => t.name.toLowerCase().contains(query));
      final exists = _form.tags.any((t) => t.name.toLowerCase() == query);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ApSearchField(label: trKey('uiAddSearchTag'), controller: _search),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final tag in shown)
                  ApChip(
                    key: ValueKey('pick-tag-${tag.id}'),
                    label: tag.name,
                    icon: _form.tagIds.contains(tag.id)
                        ? ApIcons.check
                        : ApIcons.tag,
                    selected: _form.tagIds.contains(tag.id),
                    onTap: () => _toggle(tag.id),
                  ),
              ],
            ),
            if (name.isNotEmpty && !exists && name.length <= _longest)
              ApButton.text(
                icon: ApIcons.plus,
                label: trKey('uiAddCreateTag', {'name': name}),
                busy: _busy,
                onPressed: () => _create(name),
              )
            else if (known.isEmpty && name.isEmpty && _error == null)
              Text(
                trKey('uiAddNoTags'),
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: ApType.sub.copyWith(color: context.ap.danger),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// 更多：不計入統計，以及標籤、照片、掃收據的入口。
Future<void> showMore(
  BuildContext context,
  AddForm form, {
  required VoidCallback onTags,
  required VoidCallback onPhotos,
  required VoidCallback onScan,
}) => apShowSheet<void>(
  context,
  title: trKey('uiAddMore'),
  builder: (context) {
    void open(VoidCallback next) {
      Navigator.pop(context);
      next();
    }

    return ListenableBuilder(
      listenable: form,
      builder: (context, _) => Column(
        children: [
          ApSwitchRow(
            title: trKey('featuresCommonExcludeFromStats'),
            subtitle: trKey('uiAddExcludeHint'),
            value: form.excludeFromStats,
            onChanged: form.setExcluded,
          ),
          for (final (icon, label, next) in [
            (ApIcons.tag, 'uiAddTags', onTags),
            (ApIcons.camera, 'uiAddPhotos', onPhotos),
            (ApIcons.scanLine, 'uiAddScan', onScan),
          ])
            ApRow(
              leading: Icon(icon, size: 22, color: context.ap.text2),
              title: trKey(label),
              chevron: true,
              onTap: () => open(next),
            ),
        ],
      ),
    );
  },
);
