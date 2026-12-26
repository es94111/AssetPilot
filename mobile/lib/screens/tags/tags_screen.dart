import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../format.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../ledger_title.dart';
import '../plan/plan_source.dart';
import '../plan/plan_widgets.dart' show PlanFailed, PlanStale;
import '../reports/report_links.dart' show openTransactions;
import '../settings/settings_parts.dart';
import '../transactions/tx_filter.dart';
import 'tag_delete.dart';
import 'tag_form.dart';
import 'tag_model.dart';
import 'tag_save.dart';
import 'tag_stats.dart';
import 'tag_stats_source.dart';

/// 標籤不多時一眼就看完，不用搜尋。
const _searchFrom = 15;

class _TagSource extends PlanSource<List<Tag>> {
  _TagSource(this.onLoaded);

  final ValueChanged<List<Tag>> onLoaded;

  @override
  Future<List<Tag>> fetch() => listTags();

  @override
  void loaded(List<Tag> data) => onLoaded(data);
}

/// 標籤：有哪些、各用了幾筆、一段期間花了多少。能修改的人點一個打開表單，
/// 只能看的人點了去看貼了它的交易。
class TagsScreen extends StatefulWidget {
  const TagsScreen({super.key});

  @override
  State<TagsScreen> createState() => _TagsScreenState();
}

class _TagsScreenState extends State<TagsScreen> {
  final _stats = TagStatsSource();
  late final _source = _TagSource(_stats.follow);
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _source.start();
  }

  @override
  void dispose() {
    _source.dispose();
    _stats.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() => (_source.load(), _stats.load()).wait;

  Future<void> _openForm([Tag? tag]) async {
    final all = _source.data;
    if (all == null || ApiClient.instance.activeLedgerReadOnly) return;
    final result = await Navigator.of(context, rootNavigator: true)
        .push<Object>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => TagFormScreen(existing: tag, all: all),
          ),
        );
    if (!mounted) return;
    switch (result) {
      case final String saved:
        apToast(context, saved);
      case final Tag tag:
        await showTagDelete(context, tag);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _source,
      _search,
      ApiClient.instance.activeLedgerReadOnlyChanges,
    ]),
    builder: (context, _) {
      final canWrite = !ApiClient.instance.activeLedgerReadOnly;
      final all = _source.data;
      return ApScaffold(
        titleWidget: LedgerPageTitle(trKey('uiShellTabsTags')),
        actions: [
          if (canWrite && all != null && all.isNotEmpty)
            ApIconButton(
              icon: ApIcons.plus,
              label: trKey('uiTagsAdd'),
              onPressed: _openForm,
            ),
        ],
        body: SettingsBody(
          onRefresh: _reload,
          first: [
            if (all != null && _source.error != null)
              PlanStale(
                error: _source.error,
                at: _source.savedAt,
                onRetry: _source.loading ? null : _source.load,
              ),
            if (all != null)
              ..._list(all, canWrite)
            else if (_source.error != null)
              PlanFailed(error: _source.error, onRetry: _source.load)
            else
              ApCard(child: ApSkeleton.rows(count: 5)),
          ],
          second: [
            // 都還沒用過就沒有統計。
            if (all != null && all.any((tag) => tag.used > 0))
              TagStatsCard(source: _stats, tags: all),
          ],
        ),
      );
    },
  );

  List<Widget> _list(List<Tag> all, bool canWrite) {
    if (all.isEmpty) {
      return [
        ApCard(
          child: ApEmptyState(
            title: trKey('uiTagsEmpty'),
            message: trKey(canWrite ? 'uiTagsIntro' : 'uiTagsEmptyViewer'),
            actionLabel: canWrite ? trKey('uiTagsAdd') : null,
            onAction: canWrite ? _openForm : null,
          ),
        ),
      ];
    }
    final searchable = all.length >= _searchFrom;
    final keyword = searchable ? tagNameKey(_search.text) : '';
    final shown = [
      for (final tag in all)
        if (tagNameKey(tag.name).contains(keyword)) tag,
    ];
    final active = [...shown.where((tag) => tag.isActive)];
    final off = [...shown.where((tag) => !tag.isActive)];
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          trKey('uiTagsIntro'),
          style: ApType.body.copyWith(color: context.ap.text2),
        ),
      ),
      if (searchable)
        ApSearchField(label: trKey('uiTagsSearch'), controller: _search),
      if (shown.isEmpty)
        ApCard(
          child: ApEmptyState(
            title: trKey('uiTagsSearchNone', {'keyword': _search.text.trim()}),
            actionLabel: trKey('uiCategoriesSearchClear'),
            onAction: _search.clear,
          ),
        ),
      if (active.isNotEmpty) _card(trKey('uiTagsHead'), active, canWrite),
      if (off.isNotEmpty)
        _card(trKey('uiTagsOff'), off, canWrite, hint: trKey('uiTagsOffHint')),
    ];
  }

  Widget _card(String title, List<Tag> tags, bool canWrite, {String? hint}) =>
      SettingGroup(
        title: title,
        hint: hint,
        dividerInset: 68,
        rows: [
          for (final tag in tags)
            ApRow(
              key: ValueKey('tag-${tag.id}'),
              leading: ApCategoryBadge(name: '', color: tag.color),
              title: tag.name,
              amount: Text(
                tag.used == 0
                    ? trKey('uiTagsUnused')
                    : trKey('uiTagsCount', {'count': intFmt(tag.used)}),
                style: ApType.body.copyWith(color: context.ap.text2),
              ),
              onTap: canWrite
                  ? () => unawaited(_openForm(tag))
                  : () => openTransactions(context, TxFilter(tagIds: [tag.id])),
            ),
        ],
      );
}
