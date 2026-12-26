import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

import '../../../api/backup_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../../plan/plan_widgets.dart' show PlanForm;
import 'backup_words.dart';

/// 能整除一天的間隔，和伺服器相同。
const _intervals = [1, 2, 3, 4, 6, 8, 12, 24];

/// 改自動備份的條件。存好了回傳伺服器現在的狀態。
class ResticPage extends StatefulWidget {
  const ResticPage({super.key, required this.status});

  final Map<String, dynamic> status;

  @override
  State<ResticPage> createState() => _ResticPageState();
}

class _ResticPageState extends State<ResticPage> {
  late final Map _opened = widget.status['settings'] as Map;
  late bool _enabled = _opened['enabled'] == true;
  late int _hours = (_opened['intervalHours'] as num).toInt();
  late final _days = TextEditingController(text: '${_opened['retentionDays']}');
  late final _least = TextEditingController(
    text: '${_opened['minimumSnapshots']}',
  );
  bool _busy = false, _checked = false;
  String? _error;

  @override
  void dispose() {
    _days.dispose();
    _least.dispose();
    super.dispose();
  }

  static int? _whole(TextEditingController field, int low, int high) {
    final n = int.tryParse(field.text.trim());
    return n != null && n >= low && n <= high ? n : null;
  }

  int? get _keepDays => _whole(_days, 1, 3650);
  int? get _keepLeast => _whole(_least, 8, 10000);

  bool get _dirty =>
      _enabled != (_opened['enabled'] == true) ||
      _hours != _opened['intervalHours'] ||
      _days.text.trim() != '${_opened['retentionDays']}' ||
      _least.text.trim() != '${_opened['minimumSnapshots']}';

  Future<void> _save() async {
    final days = _keepDays, least = _keepLeast;
    setState(() {
      _checked = true;
      _error = null;
    });
    if (_busy || days == null || least == null) return;
    FocusScope.of(context).unfocus();
    final wanted = <String, dynamic>{
      'enabled': _enabled,
      'intervalHours': _hours,
      'retentionDays': days,
      'minimumSnapshots': least,
    };
    setState(() => _busy = true);
    final api = ApiClient.instance;
    Map<String, dynamic>? now;
    String? error;
    try {
      now = await api.saveResticSettings(wanted);
    } catch (failure) {
      if (!backupUnsure(failure)) {
        error = backupError(
          failure,
          trKey('featuresDataTransferResticRequestFailed'),
        );
      } else {
        // 讀一次伺服器現在的條件：和表單相同就是存好了。
        try {
          final found = await api.resticStatus();
          final same = mapEquals(
            (found['settings'] as Map).cast<String, dynamic>(),
            wanted,
          );
          same ? now = found : error = trKey('uiTransferResticNotSaved');
        } catch (_) {
          error = trKey('uiTransferResticSaveUnsure');
        }
      }
    }
    if (!mounted) return;
    if (now != null) return apClose(context, now);
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ready = widget.status['configured'] == true;
    return PlanForm(
      title: trKey('uiAppBackupEditRestic'),
      saveLabel: trKey('featuresDataTransferResticSave'),
      onSave: _save,
      busy: _busy,
      dirty: () => _dirty,
      error: _error,
      children: [
        ApCard(
          padding: EdgeInsets.zero,
          child: ApSwitchRow(
            title: trKey('featuresDataTransferResticEnabled'),
            // 主機還沒準備好時打不開，已經開著的可以關掉。
            subtitle: ready ? null : trKey('uiTransferResticNotReady'),
            value: _enabled,
            onChanged: !ready && !_enabled
                ? null
                : (on) => setState(() => _enabled = on),
          ),
        ),
        ApSelect<int>(
          label: trKey('featuresDataTransferResticInterval'),
          value: _hours,
          options: [
            for (final hours in _intervals)
              ApOption(
                hours,
                trKey('featuresDataTransferResticHours', {'count': hours}),
              ),
          ],
          onChanged: (hours) => setState(() => _hours = hours),
        ),
        ApField(
          label: trKey('featuresDataTransferResticRetention'),
          controller: _days,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          error: _checked && _keepDays == null
              ? trKey('uiAppBackupWrongDays')
              : null,
          onChanged: (_) => setState(() {}),
        ),
        ApField(
          label: trKey('featuresDataTransferResticMinimum'),
          controller: _least,
          enabled: !_busy,
          helper: trKey('uiTransferResticMinimumHint'),
          keyboardType: TextInputType.number,
          error: _checked && _keepLeast == null
              ? trKey('uiAppBackupWrongLeast')
              : null,
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}
