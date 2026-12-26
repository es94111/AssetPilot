import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../format.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/plain_error.dart' show AddRefusal;
import '../ledger_screen.dart' show LedgerOption;
import '../transfer/transfer_screen.dart';
import 'confirm_dialog.dart';
import 'settings_parts.dart';

/// 舊的伺服器沒有改名與刪除。回 405，或說找不到、但這本帳明明還在清單裡，就是它。
Future<void> _orTooOld(
  LedgerOption ledger,
  Future<void> Function() work,
) async {
  try {
    await work();
  } on ApiException catch (error) {
    if (error.statusCode != 404 && error.statusCode != 405) rethrow;
    final bool still;
    if (error.statusCode == 405) {
      still = true;
    } else {
      try {
        still = (await ApiClient.instance.ledgers()).any(
          (row) => row is Map && '${row['id']}' == ledger.id,
        );
      } catch (_) {
        throw error;
      }
    }
    if (still) throw AddRefusal(trKey('uiAppSettingsLedgerTooOld'));
    rethrow;
  }
}

Future<void> renameLedger(LedgerOption ledger, String name) =>
    _orTooOld(ledger, () => ApiClient.instance.renameLedger(ledger.id, name));

/// 刪除共用帳本：先說會少掉幾筆、建議先匯出，輸入帳本名稱才能按。伺服器還會
/// 確認是本人，而且不能還有其他成員。刪掉了才回傳 true。
Future<bool> askDeleteLedger(
  BuildContext context, {
  required LedgerOption ledger,
  required bool active,
  required VoidCallback onUnsure,
}) async {
  final api = ApiClient.instance;
  int? count;
  try {
    count = (await api.inLedger(
      ledger.id,
      () => api.transactions(pageSize: 1),
    )).total;
  } catch (_) {
    // 讀不到筆數時照實說不知道，不寫 0。
  }
  if (!context.mounted) return false;
  final name = ledger.displayName;
  return askAndRun(
    context,
    Confirmation(
      title: trKey('uiAppSettingsLedgerDeleteAsk', {'name': name}),
      effects: [
        count == null
            ? trKey('uiAppSettingsLedgerDeleteAll')
            : trKey('uiAppSettingsLedgerDeleteCount', {'count': intFmt(count)}),
        trKey('uiAppSettingsLedgerDeleteForever'),
        if (active) trKey('uiLedgersLeaveBack'),
      ],
      extra: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ApButton.outline(
          label: trKey('uiAppSettingsLedgerExport'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => TransferScreen(ledgerId: ledger.id),
            ),
          ),
        ),
      ),
      word: ledger.name,
      wordLabel: trKey('uiAppSettingsLedgerDeleteType', {'name': ledger.name}),
      wordHint: trKey('uiAppSettingsLedgerDeleteTypeHint'),
      action: trKey('uiAppSettingsLedgerDelete'),
      run: () => _orTooOld(ledger, () async {
        try {
          await api.deleteLedger(ledger.id, ledger.name);
        } on ApiException catch (error) {
          if (error.code != 'ledger_has_members') rethrow;
          throw AddRefusal(trKey('uiAppSettingsLedgerHasMembers'));
        }
      }),
      unsure: trKey('uiAppSettingsLedgerDeleteUnsure'),
      onUnsure: onUnsure,
    ),
  );
}

/// 最下面獨立一區：成員可以離開，擁有者可以刪除。
class LedgerEnd extends StatelessWidget {
  const LedgerEnd({
    super.key,
    required this.ledger,
    required this.members,
    required this.onLeave,
    required this.onDelete,
  });

  final LedgerOption ledger;

  /// 有幾位成員，還沒讀到時是 null。
  final int? members;
  final VoidCallback onLeave, onDelete;

  @override
  Widget build(BuildContext context) {
    final quiet = ApType.body.copyWith(color: context.ap.text2);
    if (ledger.role != 'owner') {
      return SettingGroup(
        title: trKey('uiLedgersLeaveTitle'),
        foot: [
          Text(
            trKey(
              ledger.readOnly ? 'uiLedgersLeaveHintView' : 'uiLedgersLeaveHint',
            ),
            style: quiet,
          ),
          ApButton.danger(label: trKey('uiLedgersLeave'), onPressed: onLeave),
        ],
      );
    }
    final others = (members ?? ledger.memberCount) > 1;
    return SettingGroup(
      title: trKey('uiAppSettingsLedgerEnd'),
      foot: [
        Text(
          trKey(
            others
                ? 'uiAppSettingsLedgerEndOthers'
                : 'uiAppSettingsLedgerEndAlone',
          ),
          style: quiet,
        ),
        // 還有別人在時伺服器不讓刪，不給會被拒絕的按鈕。
        if (!others)
          ApButton.danger(
            label: trKey('uiAppSettingsLedgerDelete'),
            onPressed: onDelete,
          ),
      ],
    );
  }
}
