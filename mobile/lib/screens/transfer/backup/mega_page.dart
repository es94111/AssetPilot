import 'package:material_ui/material_ui.dart';

import '../../../api/backup_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../../plan/plan_widgets.dart' show PlanForm;
import '../../settings/settings_feed.dart';
import 'backup_words.dart';

const _regions = ['eu-central-1', 'eu-central-2', 'ca-central-1', 'ca-west-1'];

String _or(Object? value, String otherwise) =>
    value is String && value.isNotEmpty ? value : otherwise;

String megaRegion(Map<String, dynamic> data) =>
    _or(data['region'], _regions.first);
String megaPrefix(Map<String, dynamic> data) =>
    _or(data['prefix'], 'assetpilot');
String megaEndpoint(Map<String, dynamic> data) =>
    _or(data['endpoint'], _usual(megaRegion(data)));

String _usual(String region) => 'https://s3.$region.s4.mega.io';

/// 改 MEGA S4 的位置和金鑰。金鑰不會讀回來，留空就沿用原本的。存好了回傳 true。
class MegaPage extends StatefulWidget {
  const MegaPage({super.key, required this.feed});

  final Feed<Map<String, dynamic>> feed;

  @override
  State<MegaPage> createState() => _MegaPageState();
}

class _MegaPageState extends State<MegaPage> {
  late final _now = widget.feed.data!;
  late final _bucket = TextEditingController(text: _or(_now['bucket'], '')),
      _prefix = TextEditingController(text: megaPrefix(_now)),
      // 自動推算出來的不用填，換 Region 時才會跟著換。
      _endpoint = TextEditingController(
        text: megaEndpoint(_now) == _usual(megaRegion(_now))
            ? ''
            : megaEndpoint(_now),
      );
  final _keyId = TextEditingController(), _secret = TextEditingController();
  late String _region = megaRegion(_now);
  late final _opened = _filled;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _opened; // 記住打開時的樣子
  }

  @override
  void dispose() {
    for (final field in [_bucket, _prefix, _endpoint, _keyId, _secret]) {
      field.dispose();
    }
    super.dispose();
  }

  /// 空的不送，伺服器會沿用原本的。
  Map<String, String> get _filled => {
    for (final (name, value) in [
      ('bucket', _bucket.text),
      ('region', _region),
      ('endpoint', _endpoint.text),
      ('prefix', _prefix.text),
      ('accessKeyId', _keyId.text),
      ('secretAccessKey', _secret.text),
    ])
      if (value.isNotEmpty) name: value,
  };

  bool get _dirty => '$_filled' != '$_opened';

  Future<void> _save() async {
    if (_busy) return;
    final body = _filled;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    // 備份會送到別的地方時要先確認身分，只改前綴不用。伺服器用相同的規則檢查。
    final now = widget.feed.data!;
    final moved =
        body.containsKey('accessKeyId') ||
        body.containsKey('secretAccessKey') ||
        [
          'bucket',
          'region',
          'endpoint',
        ].any((name) => body[name] != null && body[name]!.trim() != now[name]);
    final api = ApiClient.instance;
    String? error;
    var saved = false;
    try {
      final reply = await withIdentity(
        context,
        ask: moved,
        () => api.saveMegaSettings(body),
      );
      widget.feed.put(reply);
      saved = true;
    } on IdentityRefused {
      // 原因已經說過了。
    } catch (failure) {
      if (!backupUnsure(failure)) {
        error = backupError(
          failure,
          trKey('featuresDataTransferMessagesSaveFailed'),
        );
      } else {
        // 可能已經存好了：讀一次現在的設定。金鑰看不到，所以仍然說不確定。
        try {
          widget.feed.put(await api.megaStatus());
          error = trKey('uiAppBackupMegaUnsure', {'now': _nowWords()});
        } catch (_) {
          error = trKey('uiTransferMegaSaveUnknown');
        }
      }
    }
    if (!mounted) return;
    if (saved) {
      _keyId.clear();
      _secret.clear();
      return apClose(context, true);
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  /// 伺服器現在的設定，寫在同一頁才能和填的比對。
  String _nowWords() {
    final now = widget.feed.data!;
    return [
      _or(now['bucket'], trKey('uiTransferMegaUnset')),
      megaRegion(now),
      megaPrefix(now),
      megaEndpoint(now),
    ].join('、');
  }

  @override
  Widget build(BuildContext context) => PlanForm(
    title: trKey('featuresDataTransferMegaTitle'),
    saveLabel: trKey('featuresDataTransferMegaSaveSettings'),
    onSave: _save,
    busy: _busy,
    dirty: () => _dirty,
    error: _error,
    children: [
      Text(
        trKey('featuresDataTransferMegaFormHelp'),
        style: ApType.body.copyWith(color: context.ap.text2),
      ),
      _field(trKey('featuresDataTransferMegaBucketName'), _bucket),
      ApSelect<String>(
        label: 'Region',
        value: _region,
        options: [
          for (final region in {..._regions, _region}) ApOption(region, region),
        ],
        onChanged: (region) => setState(() => _region = region),
      ),
      _field(
        'Access Key ID',
        _keyId,
        helper: trKey('uiTransferMegaKeepKey'),
        // 不讓鍵盤記住打過的金鑰。
        keyboard: TextInputType.visiblePassword,
      ),
      _field(
        'Secret Access Key',
        _secret,
        helper: trKey('uiTransferMegaKeepKey'),
        secret: true,
      ),
      _field(trKey('featuresDataTransferMegaPrefix'), _prefix),
      _field(
        trKey('featuresDataTransferMegaEndpoint'),
        _endpoint,
        hint: _usual(_region),
        keyboard: TextInputType.url,
      ),
    ],
  );

  Widget _field(
    String label,
    TextEditingController controller, {
    String? helper,
    String? hint,
    bool secret = false,
    TextInputType? keyboard,
  }) => ApField(
    label: label,
    controller: controller,
    helper: helper,
    hint: hint,
    obscureText: secret,
    enabled: !_busy,
    keyboardType: keyboard ?? (secret ? null : TextInputType.visiblePassword),
  );
}
