import 'admin_attention.dart' show Json, adminMs, adminPurposes, adminRows;

/// 輪替停在第幾步：0 備好新金鑰、1 每個副本都讀得到、2 重新加密、3 完成。
///
/// 伺服器的狀態：prepared 等副本回報，running 重新加密中，paused 停下來了。
/// [ready] 是已經通過副本的檢查。
int keyStep(Json rotation, {required bool ready}) {
  num of(String key) => rotation[key] as num? ?? 0;
  if (rotation['status'] == 'prepared') return 1;
  // 還沒通過檢查就停下來的，沒有開始處理資料。
  if (rotation['status'] == 'paused' &&
      !ready &&
      of('scanned') == 0 &&
      of('reencrypted') == 0) {
    return 1;
  }
  return 2;
}

/// 某一種金鑰的那一列資料，沒有時是 null。
Json? keyRowOf(Object? rows, String purpose) =>
    adminRows(rows).where((row) => row['purpose'] == purpose).firstOrNull;

typedef KeyPlan = ({bool enabled, String days});

/// 還沒存的修改，沒有動過的是 null。
class KeyDraft {
  const KeyDraft({this.instances, this.backup, this.plans = const {}});

  final String? instances;
  final bool? backup;
  final Map<String, ({bool? enabled, String? days})> plans;

  bool get isEmpty => instances == null && backup == null && plans.isEmpty;

  KeyDraft edit({String? instances, bool? backup}) => KeyDraft(
    instances: instances ?? this.instances,
    backup: backup ?? this.backup,
    plans: plans,
  );

  KeyDraft plan(String purpose, {bool? enabled, String? days}) => KeyDraft(
    instances: instances,
    backup: backup,
    plans: {
      ...plans,
      purpose: (
        enabled: enabled ?? plans[purpose]?.enabled,
        days: days ?? plans[purpose]?.days,
      ),
    },
  );
}

/// 目前的設定加上還沒存的修改。
class KeyForm {
  KeyForm(this.status, KeyDraft draft)
    : instances =
          draft.instances ?? '${_or(status['expectedInstanceCount'], 1)}',
      backup = draft.backup ?? false,
      plans = {
        for (final purpose in adminPurposes)
          purpose: _plan(status, draft, purpose),
      };

  final Json status;
  final String instances;
  final bool backup;
  final Map<String, KeyPlan> plans;

  static num _or(Object? value, num fallback) =>
      value is num && value != 0 ? value : fallback;

  static KeyPlan _plan(Json status, KeyDraft draft, String purpose) {
    final saved = keyRowOf(status['schedules'], purpose);
    final mine = draft.plans[purpose];
    return (
      enabled: mine?.enabled ?? saved?['enabled'] == true,
      days:
          mine?.days ??
          '${_or(saved?['intervalDays'], purpose == 'jwt' ? 90 : 365)}',
    );
  }

  static bool _whole(String text, int max) {
    final value = RegExp(r'^\d+$').hasMatch(text.trim())
        ? int.tryParse(text.trim())
        : null;
    return value != null && value >= 1 && value <= max;
  }

  bool get wrongInstances => !_whole(instances, 100);
  bool wrongDays(String purpose) => !_whole(plans[purpose]!.days, 3650);
  bool get wrong => wrongInstances || adminPurposes.any(wrongDays);

  /// 要打開自動輪替，卻從來沒有確認過備份。伺服器也會拒絕。
  bool get needsBackup =>
      !backup &&
      adminMs(status['backupConfirmedAt']) == 0 &&
      plans.values.any((plan) => plan.enabled);

  /// 這次新打開的用途，存之前要再確認一次。
  List<String> get newlyOn => [
    for (final purpose in adminPurposes)
      if (plans[purpose]!.enabled &&
          keyRowOf(status['schedules'], purpose)?['enabled'] != true)
        purpose,
  ];

  Json get body => {
    'expectedInstanceCount': int.parse(instances.trim()),
    'backupConfirmed': backup,
    'schedules': [
      for (final purpose in adminPurposes)
        {
          'purpose': purpose,
          'enabled': plans[purpose]!.enabled,
          'intervalDays': int.parse(plans[purpose]!.days.trim()),
        },
    ],
  };
}
