import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../tags/tags_screen.dart';

/// 在瀏覽器打開網頁版的一頁。
Future<void> txOpenWeb(BuildContext context, String path) async {
  final url = Uri.parse('${ApiClient.instance.baseUrl}$path');
  bool opened;
  try {
    opened = await launchUrl(url, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    apToast(
      context,
      trKey('mobileLegacyUnableToOpenBrowser'),
      kind: ApToastKind.error,
    );
  }
}

/// 選標籤，回傳要加上與拿掉的識別碼；取消或沒有變更時是 null。
///
/// 多筆的時候，只有一部分有的標籤會標「部分」，不去動它就維持原樣。
Future<({List<String> add, List<String> remove})?> txPickTags(
  BuildContext context,
  List<Txn> items, {
  String? note,
}) => showModalBottomSheet<({List<String> add, List<String> remove})>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: false,
  builder: (_) => _TagSheet(items: items, note: note),
);

class _TagSheet extends StatefulWidget {
  const _TagSheet({required this.items, required this.note});

  final List<Txn> items;
  final String? note;

  @override
  State<_TagSheet> createState() => _TagSheetState();
}

class _TagSheetState extends State<_TagSheet> {
  List<TxnTag>? _tags;
  bool _failed = false;

  /// 有標籤，但全部停用了。
  bool _allOff = false;
  final _changed = <String, bool>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final all = TxnTag.listFrom(await ApiClient.instance.tags());
      final used = {
        for (final item in widget.items)
          for (final tag in item.tags) tag.id: tag,
      };
      final known = {for (final tag in all) tag.id};
      if (!mounted) return;
      setState(() {
        _allOff = all.isNotEmpty;
        _tags = [
          // 停用的標籤只有正在使用時才列出，才拿得掉。
          for (final tag in all)
            if (tag.isActive || used.containsKey(tag.id)) tag,
          for (final tag in used.values)
            if (!known.contains(tag.id)) tag,
        ];
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// 去標籤頁新增，回來時重讀。
  Future<void> _manage() async {
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => const TagsScreen()));
    if (!mounted) return;
    // 讀到以前不能還說沒有標籤。
    setState(() => _tags = null);
    await _load();
  }

  /// true 全部都有、false 都沒有、null 一部分有。
  bool? _original(String id) {
    final count = widget.items
        .where((item) => item.tags.any((tag) => tag.id == id))
        .length;
    return count == 0
        ? false
        : count == widget.items.length
        ? true
        : null;
  }

  bool? _state(String id) =>
      _changed.containsKey(id) ? _changed[id] : _original(id);

  void _toggle(String id) => setState(() {
    final next = _state(id) != true;
    if (next == _original(id)) {
      _changed.remove(id);
    } else {
      _changed[id] = next;
    }
  });

  void _done() => Navigator.pop(context, (
    add: [
      for (final MapEntry(:key, :value) in _changed.entries)
        if (value) key,
    ],
    remove: [
      for (final MapEntry(:key, :value) in _changed.entries)
        if (!value) key,
    ],
  ));

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final tags = _tags;
    final empty = tags != null && tags.isEmpty;
    return ApSheet(
      title: trKey('uiAppTxTags'),
      doneLabel: empty || _failed ? null : trKey('uiAppDone'),
      onDone: _changed.isEmpty ? null : _done,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.note case final note?)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(note, style: ApType.body.copyWith(color: p.text2)),
              ),
            if (_failed)
              ApErrorState(onRetry: _load)
            else if (tags == null)
              ApSkeleton.rows(count: 2)
            else if (empty)
              ApEmptyState(
                title: trKey(_allOff ? 'uiAppTxTagsOff' : 'uiAppTxNoTags'),
                message: trKey(
                  _allOff ? 'uiAppTxTagsOffHint' : 'uiAppTxNoTagsHint',
                ),
                actionLabel: trKey('uiShellTabsTags'),
                onAction: _manage,
              )
            else
              Wrap(
                spacing: 8,
                children: [
                  for (final tag in tags)
                    ApChip(
                      label: _state(tag.id) == null
                          ? trKey('uiAppTxTagPartly', {'name': tag.name})
                          : tag.name,
                      icon: _state(tag.id) == true ? ApIcons.check : null,
                      selected: _state(tag.id) == true,
                      onTap: () => _toggle(tag.id),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
