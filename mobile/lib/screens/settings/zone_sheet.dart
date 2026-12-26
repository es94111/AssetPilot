import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../generated/time_zones.dart';
import '../../l10n.dart';
import '../../ledger_changes.dart';
import '../../ledger_clock.dart';
import '../../platform/device_zone.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanPick;
import 'edit_sheet.dart';
import 'settings_feed.dart';

/// 時區的中文名稱，例如「台北標準時間」。不認得時用原本的代號。
String zoneWords(String zone) => timeZoneNames[zone] ?? zone;

/// 很多地方的名稱相同，後面寫上代號才分得出來。
String _zoneLabel(String zone) =>
    zoneWords(zone) == zone ? zone : '${zoneWords(zone)}（$zone）';

/// 全部可以選的時區，順序和網頁相同：常用的在前面。[now] 一定在裡面。
List<String> allZones(String now) {
  final zones = {now, ...commonTimeZones, ...timeZoneNames.keys};
  return [
    ...zones.where(commonTimeZones.contains),
    ...zones.where((zone) => !commonTimeZones.contains(zone)),
  ];
}

/// 用中文名稱或英文代號找。代號的底線可以打成空白。
List<String> searchZones(List<String> zones, String keyword) {
  String key(String text) => text.toLowerCase().replaceAll('_', ' ');
  final words = key(keyword).split(' ').where((word) => word.isNotEmpty);
  return [
    for (final zone in zones)
      if (words.every(key(_zoneLabel(zone)).contains)) zone,
  ];
}

/// 改時區。存好之後整個 App 的「今天」跟著變。
class ZoneSheet extends StatefulWidget {
  const ZoneSheet({
    super.key,
    required this.page,
    required this.now,
    required this.feed,
  });

  final BuildContext page;
  final String now;
  final Feed<String> feed;

  @override
  State<ZoneSheet> createState() => _ZoneSheetState();
}

class _ZoneSheetState extends State<ZoneSheet> {
  late String _zone = widget.now;
  DeviceZone? _device;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  /// 選的時區現在幾點，和這支手機在哪個時區。問不到就不顯示。
  Future<void> _look() async {
    final zone = _zone;
    final device = await readDeviceZone(zone);
    if (mounted && zone == _zone) setState(() => _device = device);
  }

  void _use(String zone) {
    setState(() => _zone = zone);
    unawaited(_look());
  }

  Future<void> _pick() async {
    final picked = await apShowSheet<String>(
      context,
      title: trKey('uiSettingsPrefsTimezone'),
      scrollable: false,
      builder: (_) => _ZoneList(now: widget.now, picked: _zone),
    );
    if (picked != null && mounted) _use(picked);
  }

  /// 例如「台北標準時間現在是 21:30」。
  String? get _clock {
    final now = _device?.now;
    if (now == null) return null;
    String two(int value) => '$value'.padLeft(2, '0');
    return trKey('uiSettingsPrefsTimezoneNow', {
      'name': zoneWords(_zone),
      'time': '${two(now.hour)}:${two(now.minute)}',
    });
  }

  @override
  Widget build(BuildContext context) => EditSheet(
    page: widget.page,
    title: trKey('uiSettingsPrefsTimezoneSheet'),
    hint: trKey('uiSettingsPrefsTimezoneBody'),
    submitLabel: trKey('uiSettingsProfileSave'),
    save: () => _zone == widget.now
        ? Future.value()
        : ApiClient.instance.setTimezone(_zone),
    onUnsure: widget.feed.load,
    onSaved: () async {
      if (_zone == widget.now) return;
      widget.feed.put(_zone);
      if (widget.page.mounted) {
        apToast(widget.page, trKey('uiSettingsPrefsTimezoneSaved'));
      }
      // 整個 App 的「今天」都看這裡，要重新問伺服器現在幾點。
      await LedgerClock.forget();
      await LedgerClock.refresh();
      ledgerChanges.value++;
    },
    children: [
      PlanPick(
        label: trKey('uiSettingsPrefsTimezone'),
        value: _zoneLabel(_zone),
        helper: _clock,
        onTap: () => unawaited(_pick()),
      ),
      if (_device case (:final local, now: _)
          when local.isNotEmpty && local != _zone)
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              trKey('uiSettingsPrefsTimezoneHere', {'name': zoneWords(local)}),
              style: ApType.sub.copyWith(color: context.ap.text2),
            ),
            ApButton.text(
              label: trKey('uiSettingsPrefsTimezoneUse', {
                'name': zoneWords(local),
              }),
              onPressed: () => _use(local),
            ),
          ],
        ),
    ],
  );
}

class _ZoneList extends StatefulWidget {
  const _ZoneList({required this.now, required this.picked});

  final String now, picked;

  @override
  State<_ZoneList> createState() => _ZoneListState();
}

class _ZoneListState extends State<_ZoneList> {
  final _search = TextEditingController();
  late final _all = allZones(widget.now);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _search,
    builder: (context, _) {
      final zones = searchZones(_all, _search.text);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: ApSearchField(
              label: trKey('uiAppSettingsZoneSearch'),
              controller: _search,
            ),
          ),
          Expanded(
            child: zones.isEmpty
                ? SingleChildScrollView(
                    child: ApEmptyState(
                      title: trKey('uiCategoriesSearchNone', {
                        'keyword': _search.text.trim(),
                      }),
                      actionLabel: trKey('uiCategoriesSearchClear'),
                      onAction: _search.clear,
                    ),
                  )
                : ListView.builder(
                    // 換了關鍵字就從頭看。
                    key: ValueKey(_search.text),
                    padding: EdgeInsets.zero,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: zones.length,
                    itemBuilder: (context, index) => _row(zones[index]),
                  ),
          ),
        ],
      );
    },
  );

  Widget _row(String zone) {
    final p = context.ap;
    final selected = zone == widget.picked;
    final name = zoneWords(zone);
    return MergeSemantics(
      child: Semantics(
        button: true,
        inMutuallyExclusiveGroup: true,
        selected: selected,
        child: InkWell(
          onTap: () => Navigator.pop(context, zone),
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: ApType.row.copyWith(
                          color: selected ? p.accentText : p.text,
                        ),
                      ),
                      if (name != zone)
                        Text(zone, style: ApType.sub.copyWith(color: p.text2)),
                    ],
                  ),
                ),
                if (selected)
                  Icon(ApIcons.check, size: 20, color: p.accentText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
