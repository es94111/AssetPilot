import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ledger_changes.dart';
import '../../ledger_clock.dart';
import '../../models.dart';
import '../../ui/ui.dart';
import '../accounts/account_fields.dart' show currencyName;
import '../transactions/tx_tag_sheet.dart' show txOpenWeb;
import 'edit_sheet.dart';
import 'settings_act.dart';
import 'settings_feed.dart';
import 'settings_parts.dart';

/// 名稱與信箱。
class ProfileSettings extends StatelessWidget {
  const ProfileSettings({super.key, required this.feed});

  final Feed<AppUser> feed;

  @override
  Widget build(BuildContext context) {
    final user = feed.data!;
    // 沒有取名的人，App 其他地方用信箱代替，這裡要說清楚是沒有設定。
    final named = user.displayName != user.email;
    return SettingGroup(
      title: trKey('uiSettingsProfileTitle'),
      rows: [
        SettingRow(
          name: trKey('uiSettingsProfileName'),
          hint: trKey('uiSettingsProfileNameHint'),
          value: named ? user.displayName : trKey('uiSettingsProfileUnset'),
          onTap: () => openSheet<void>(
            context,
            (_) => _NameSheet(
              page: context,
              now: named ? user.displayName : '',
              feed: feed,
            ),
          ),
        ),
        SettingRow(
          name: trKey('uiSettingsProfileEmail'),
          hint: '${user.email}\n${trKey('uiSettingsProfileEmailHint')}',
        ),
      ],
    );
  }
}

class _NameSheet extends StatefulWidget {
  const _NameSheet({required this.page, required this.now, required this.feed});

  final BuildContext page;
  final String now;
  final Feed<AppUser> feed;

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final _name = TextEditingController(text: widget.now);
  bool _missing = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EditSheet(
    page: widget.page,
    title: trKey('uiSettingsProfileNameSheet'),
    hint: trKey('uiSettingsProfileNameHint'),
    submitLabel: trKey('uiSettingsProfileSave'),
    valid: () {
      setState(() => _missing = _name.text.trim().isEmpty);
      return !_missing;
    },
    save: () => ApiClient.instance.updateDisplayName(_name.text.trim()),
    onUnsure: widget.feed.load,
    onSaved: () {
      widget.feed.load();
      if (widget.page.mounted) {
        apToast(widget.page, trKey('uiSettingsProfileNameSaved'));
      }
    },
    children: [
      ApField(
        label: trKey('uiSettingsProfileName'),
        controller: _name,
        inputFormatters: [LengthLimitingTextInputFormatter(50)],
        error: _missing ? trKey('uiSettingsProfileNameNeeded') : null,
        onChanged: (_) {
          if (_missing) setState(() => _missing = false);
        },
      ),
    ],
  );
}

/// 台灣使用者最常選的時區。App 沒有時區資料庫，其他的到網頁版改。
List<ApOption<String>> commonZones() => [
  for (final pair in trKey('uiAppSettingsZones').split(','))
    if (pair.split('=') case [final id, final name]) ApOption(id, name),
];

String zoneWords(String zone) =>
    commonZones().where((o) => o.value == zone).firstOrNull?.label ?? zone;

const _currencies = [
  'TWD',
  'USD',
  'JPY',
  'EUR',
  'CNY',
  'HKD',
  'KRW',
  'GBP',
  'AUD',
  'CAD',
  'SGD',
  'THB',
];

/// 時區、預設幣別、常用幣別、智慧輔助。
class HabitSettings extends StatefulWidget {
  const HabitSettings({super.key, required this.user});

  final Feed<AppUser> user;

  @override
  State<HabitSettings> createState() => _HabitSettingsState();
}

class _HabitSettingsState extends State<HabitSettings>
    with AutomaticKeepAliveClientMixin {
  /// 捲過去再回來不用重讀。
  @override
  bool get wantKeepAlive => true;

  final _api = ApiClient.instance;
  late final _zone = Feed(
    () async => '${(await _api.userProfile())['timezone'] ?? ''}',
  );
  late final _pinned = Feed(() async {
    final reply = await _api.pinnedCurrencies();
    // 台幣一律包含在內。
    return {
      'TWD',
      for (final code in reply['pinnedCurrencies'] as List? ?? const [])
        '$code',
    }.toList();
  });
  late final _assist = Feed(
    () async => (await _api.smartAssist())['enabled'] != false,
  );
  final _act = Act();

  /// 剛按下、還在存的開關。
  bool? _wanted;

  @override
  void initState() {
    super.initState();
    unawaited(loadAll([_zone, _pinned, _assist]));
  }

  @override
  void dispose() {
    _zone.dispose();
    _pinned.dispose();
    _assist.dispose();
    _act.dispose();
    super.dispose();
  }

  Future<void> _setAssist(bool on) async {
    setState(() => _wanted = on);
    final done = await _act.run(
      () => _api.setSmartAssist(on),
      onUnsure: _assist.load,
    );
    if (!mounted) return;
    if (done) {
      _assist.put(on);
      apToast(
        context,
        trKey(on ? 'uiSettingsPrefsAssistOn' : 'uiSettingsPrefsAssistOff'),
      );
    }
    setState(() => _wanted = null);
  }

  void _openZone(String now) => openSheet<void>(
    context,
    (_) => _ZoneSheet(page: context, now: now, feed: _zone),
  );

  void _openCurrency(String now) => openSheet<void>(
    context,
    (_) => _CurrencySheet(page: context, now: now, feed: widget.user),
  );

  void _openPinned(List<String> now) => openSheet<void>(
    context,
    (_) => _PinnedSheet(page: context, now: now, feed: _pinned),
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_zone, _pinned, _assist, _act]),
      builder: (context, _) {
        final zone = _zone.data;
        final pinned = _pinned.data;
        final currency = widget.user.data!.defaultCurrency.toUpperCase();
        String? unread(Feed<Object?> feed) =>
            feed.data == null && feed.error != null
            ? trKey('uiSettingsUnread')
            : null;
        return SettingGroup(
          title: trKey('uiSettingsPrefsTitle'),
          rows: [
            SettingRow(
              name: trKey('uiSettingsPrefsTimezone'),
              hint: trKey('uiSettingsPrefsTimezoneHint'),
              value: unread(_zone) ?? (zone == null ? null : zoneWords(zone)),
              onTap: zone == null || zone.isEmpty
                  ? (unread(_zone) == null ? null : _zone.load)
                  : () => _openZone(zone),
            ),
            SettingRow(
              name: trKey('uiSettingsPrefsCurrency'),
              hint: trKey('uiSettingsPrefsCurrencyHint'),
              value: currencyName(currency),
              onTap: () => _openCurrency(currency),
            ),
            SettingRow(
              name: trKey('mobileLegacyFrequentlyUsedCurrencies'),
              hint: trKey('uiAppSettingsPinnedHint'),
              value: unread(_pinned) ?? pinned?.join('、'),
              onTap: pinned == null
                  ? (unread(_pinned) == null ? null : _pinned.load)
                  : () => _openPinned(pinned),
            ),
            ApSwitchRow(
              title: trKey('uiSettingsPrefsAssist'),
              subtitle: unread(_assist) ?? trKey('uiSettingsPrefsAssistHint'),
              value: _wanted ?? _assist.data ?? false,
              onChanged: _assist.data == null || _act.busy ? null : _setAssist,
            ),
          ],
          foot: [if (_act.problem != null) ProblemNotice(_act.problem!)],
        );
      },
    );
  }
}

class _ZoneSheet extends StatefulWidget {
  const _ZoneSheet({required this.page, required this.now, required this.feed});

  final BuildContext page;
  final String now;
  final Feed<String> feed;

  @override
  State<_ZoneSheet> createState() => _ZoneSheetState();
}

class _ZoneSheetState extends State<_ZoneSheet> {
  late String _zone = widget.now;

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
    foot: [
      ApButton.text(
        label: trKey('uiAppSettingsZoneOther'),
        icon: ApIcons.externalLink,
        onPressed: () => txOpenWeb(widget.page, '/settings/account'),
      ),
    ],
    children: [
      ApSelect<String>(
        label: trKey('uiSettingsPrefsTimezone'),
        value: _zone,
        options: [
          ...commonZones(),
          if (!commonZones().any((o) => o.value == widget.now))
            ApOption(widget.now, widget.now),
        ],
        onChanged: (value) => setState(() => _zone = value),
      ),
    ],
  );
}

class _CurrencySheet extends StatefulWidget {
  const _CurrencySheet({
    required this.page,
    required this.now,
    required this.feed,
  });

  final BuildContext page;
  final String now;
  final Feed<AppUser> feed;

  @override
  State<_CurrencySheet> createState() => _CurrencySheetState();
}

class _CurrencySheetState extends State<_CurrencySheet> {
  static const _other = '';
  final _custom = TextEditingController();
  late String _code = widget.now;
  bool _bad = false;

  String get _value =>
      _code == _other ? _custom.text.trim().toUpperCase() : _code;

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EditSheet(
    page: widget.page,
    title: trKey('uiSettingsPrefsCurrencySheet'),
    hint: trKey('uiSettingsPrefsCurrencyBody'),
    submitLabel: trKey('uiSettingsProfileSave'),
    valid: () {
      setState(() => _bad = !RegExp(r'^[A-Z]{3}$').hasMatch(_value));
      return !_bad;
    },
    save: () async {
      if (_value != widget.now) {
        await ApiClient.instance.setDefaultCurrency(_value);
      }
    },
    onUnsure: widget.feed.load,
    onSaved: () {
      widget.feed.load();
      if (widget.page.mounted) {
        apToast(widget.page, trKey('uiSettingsPrefsCurrencySaved'));
      }
    },
    children: [
      ApSelect<String>(
        label: trKey('uiSettingsPrefsCurrency'),
        value: _code,
        options: [
          for (final code in {..._currencies, widget.now})
            ApOption(code, currencyName(code)),
          ApOption(_other, trKey('uiAddOtherCurrency')),
        ],
        onChanged: (value) => setState(() {
          _code = value;
          _bad = false;
        }),
      ),
      if (_code == _other)
        ApField(
          label: trKey('uiAddCurrencyCode'),
          controller: _custom,
          hint: 'THB',
          autofocus: true,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[A-Za-z]')),
            LengthLimitingTextInputFormatter(3),
          ],
          error: _bad ? trKey('uiSettingsPrefsCurrencyBad') : null,
          onChanged: (_) {
            if (_bad) setState(() => _bad = false);
          },
        ),
    ],
  );
}

class _PinnedSheet extends StatefulWidget {
  const _PinnedSheet({
    required this.page,
    required this.now,
    required this.feed,
  });

  final BuildContext page;
  final List<String> now;
  final Feed<List<String>> feed;

  @override
  State<_PinnedSheet> createState() => _PinnedSheetState();
}

class _PinnedSheetState extends State<_PinnedSheet> {
  late final _picked = {...widget.now};

  @override
  Widget build(BuildContext context) => EditSheet(
    page: widget.page,
    title: trKey('mobileLegacyFrequentlyUsedCurrencies'),
    hint: trKey('uiAppSettingsPinnedBody'),
    submitLabel: trKey('uiSettingsProfileSave'),
    save: () => ApiClient.instance.setPinnedCurrencies(_picked.toList()),
    onUnsure: widget.feed.load,
    onSaved: () {
      widget.feed.put(_picked.toList());
      if (widget.page.mounted) {
        apToast(widget.page, trKey('uiAppSettingsPinnedSaved'));
      }
    },
    children: [
      Wrap(
        spacing: 8,
        children: [
          for (final code in {..._currencies, ...widget.now})
            ApChip(
              label: currencyName(code),
              icon: _picked.contains(code) ? ApIcons.check : null,
              selected: _picked.contains(code),
              // 台幣一律包含在內，不能拿掉。
              onTap: code == 'TWD'
                  ? null
                  : () => setState(() {
                      if (!_picked.remove(code)) _picked.add(code);
                    }),
            ),
        ],
      ),
    ],
  );
}
