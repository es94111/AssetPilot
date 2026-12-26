import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../format.dart';
import '../../l10n.dart';
import '../../offline/offline_draft_core.dart' show isSameLedger;
import '../../ui/ui.dart';
import '../categories/category_colors.dart';
import '../categories/category_model.dart' show greyColor;
import '../plan/plan_form.dart';
import '../plan/plan_widgets.dart';
import '../reports/report_links.dart' show openTransactions;
import '../transactions/tx_filter.dart';
import 'tag_model.dart';
import 'tag_save.dart';

/// 新增或修改標籤。存好時交回要說的話，按了刪除時交回那個 [Tag]。
class TagFormScreen extends StatefulWidget {
  const TagFormScreen({super.key, this.existing, required this.all});

  final Tag? existing;

  /// 打開時的清單。剛才其實有存好、只是沒收到回應時，再試一次不能被同名擋下，
  /// 所以只和打開時的比。
  final List<Tag> all;

  @override
  State<TagFormScreen> createState() => _TagFormScreenState();
}

class _TagFormScreenState extends State<TagFormScreen>
    with PlanSaving<TagFormScreen, Tag> {
  final _create = TagCreate();
  final _name = TextEditingController();
  late String _color;
  late bool _active;
  late Map<String, dynamic> _opened;
  String? _nameError;

  /// 使用者看過的那一版。選過要用哪一邊之後，換成別的裝置存的。
  late Tag? _seen = widget.existing;

  @override
  void initState() {
    super.initState();
    _fill(widget.existing);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _fill(Tag? tag) {
    _name.text = tag?.name ?? '';
    _color = tag?.color ?? greyColor;
    _active = tag?.isActive ?? true;
    _opened = _body();
  }

  Map<String, dynamic> _body() => {
    'name': tidyTagName(_name.text),
    'color': _color,
    'isActive': _active,
  };

  bool _dirty() => _body().toString() != _opened.toString();

  Future<void> _save() async {
    final body = _body();
    final name = '${body['name']}';
    final problem = name.isEmpty
        ? trKey('uiTagsFormNeedName')
        : name.length > tagNameMax
        ? trKey('uiTagsFormTooLong')
        : tagNameTaken(widget.all, id: _seen?.id ?? '', name: name)
        ? trKey('uiTagsFormNameUsed', {'name': name})
        : null;
    if (problem != null) return setState(() => _nameError = problem);
    final seen = _seen;
    await submit(
      () => seen == null
          ? _create.run({...body}..remove('isActive'))
          : updateTag(
              seen,
              body,
              onConflict: (latest) => theirs = _seen = latest,
            ),
      done: () => trKey(
        seen == null ? 'uiCategoriesFormCreated' : 'uiCategoriesFormUpdated',
        {'name': name},
      ),
    );
  }

  Future<void> _delete(Tag tag) async {
    if (_dirty() && !await PlanForm.leave(context)) return;
    if (mounted) Navigator.of(context).pop(tag);
  }

  String _choice(bool active) => trKey(active ? 'uiAppAccActive' : 'uiTagsOff');

  List<PlanDifference> _differences(Tag latest) => [
    (
      label: trKey('uiTagsFormName'),
      theirs: latest.name,
      mine: tidyTagName(_name.text),
    ),
    (
      label: trKey('uiCategoriesFormColor'),
      theirs: colorName(latest.color),
      mine: colorName(_color),
    ),
    (
      label: trKey('uiTagsFormActive'),
      theirs: _choice(latest.isActive),
      mine: _choice(_active),
    ),
  ].where((row) => row.theirs != row.mine).toList();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ApiClient.instance.activeLedgerReadOnlyChanges,
      ApiClient.instance.activeLedgerChanges,
    ]),
    builder: (context, _) {
      final readOnly = ApiClient.instance.activeLedgerReadOnly;
      // App 換到別本帳以後只能存這一個標籤，不能再從這裡去看交易或刪除。
      final here = isSameLedger(ledger.id, ApiClient.instance.activeLedgerId);
      final tag = widget.existing;
      return PlanForm(
        ledgerId: ledger.id,
        title: trKey(tag == null ? 'uiTagsAdd' : 'uiTagsEdit'),
        saveLabel: saveLabel(tag == null),
        busy: busy,
        dirty: _dirty,
        error: readOnly ? trKey('ledgerReadOnlyNotice') : error,
        onSave: readOnly ? null : _save,
        onDelete: tag == null || readOnly || !here ? null : () => _delete(tag),
        children: [
          if (theirs case final latest?)
            PlanConflict(
              differences: _differences(latest),
              onTheirs: () => setState(() {
                _fill(latest);
                theirs = null;
                error = null;
              }),
            ),
          if (tag != null) _usage(tag, link: here),
          _nameField(),
          CategoryColors(
            value: _color,
            auto: false,
            onChanged: (color) => setState(() => _color = color),
          ),
          if (tag != null)
            ApCard(
              padding: EdgeInsets.zero,
              child: ApSwitchRow(
                title: trKey('uiTagsFormActive'),
                subtitle: trKey('uiTagsFormActiveHint'),
                value: _active,
                onChanged: (on) => setState(() => _active = on),
              ),
            ),
        ],
      );
    },
  );

  Widget _usage(Tag tag, {required bool link}) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: [
      Text(
        tag.used == 0
            ? trKey('uiTagsUnused')
            : trKey('uiTagsFormUsed', {'count': intFmt(tag.used)}),
        style: ApType.body.copyWith(color: context.ap.text2),
      ),
      if (tag.used > 0 && link)
        ApLink(
          label: trKey('uiCategoriesFormSee'),
          onTap: () => openTransactions(context, TxFilter(tagIds: [tag.id])),
        ),
    ],
  );

  Widget _nameField() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        // 和輸入框對齊，標題的高度跟著系統字級變。
        padding: EdgeInsets.only(
          top: MediaQuery.textScalerOf(context).scale(20) + 10,
        ),
        child: ApCategoryBadge(name: '', color: _color),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: ApField(
          label: trKey('uiTagsFormName'),
          controller: _name,
          autofocus: widget.existing == null,
          error: _nameError,
          inputFormatters: [LengthLimitingTextInputFormatter(tagNameMax)],
          onChanged: (_) => setState(() => _nameError = null),
        ),
      ),
    ],
  );
}
