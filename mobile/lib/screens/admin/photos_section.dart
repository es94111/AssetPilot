import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import 'admin_attention.dart' show Json;
import 'admin_parts.dart';
import 'service_parts.dart';

const _mib = 1024 * 1024;

String _sizeWords(num bytes) {
  final size = (bytes / _mib).toStringAsFixed(1);
  return '${size.endsWith('.0') ? size.substring(0, size.length - 2) : size} MiB';
}

/// 交易照片放在哪裡、多大、有沒有加密，以及整理既有的照片。
class PhotosSection extends StatefulWidget {
  const PhotosSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<PhotosSection> createState() => _PhotosSectionState();
}

class _PhotosSectionState extends State<PhotosSection> {
  final _settings = SystemSettings();
  final _storage = Feed<Json>(
    () async => (await ApiClient.instance.adminStatus(
      '/api/transactions/attachments/storage',
    ) as Map).cast(),
  );
  final _max = TextEditingController();
  String? _place;
  bool _typed = false;
  bool _wrong = false;

  @override
  void initState() {
    super.initState();
    _settings.feed.addListener(_fill);
    unawaited(_load());
  }

  @override
  void dispose() {
    _settings.dispose();
    _storage.dispose();
    _max.dispose();
    super.dispose();
  }

  Future<void> _load() => loadAll([_settings.feed, _storage]);

  void _fill() {
    final now = _settings.feed.data;
    if (now == null || _typed) return;
    final bytes = now['transactionPhotoMaxBytes'] as num? ?? 0;
    final size = bytes / _mib;
    _max.text = bytes <= 0
        ? ''
        : size == size.roundToDouble()
        ? '${size.round()}'
        : '$size';
  }

  Future<void> _save() async {
    final text = _max.text.trim();
    final size = num.tryParse(text);
    final wrong =
        text.isNotEmpty && (size == null || size <= 0 || !size.isFinite);
    setState(() => _wrong = wrong);
    if (wrong) return;
    final now = _settings.feed.data!;
    // 空字串與 0 代表用預設。讀出來是 null，要當成一樣，才不會多送沒有改的欄位。
    final place = _place ?? '${now['transactionPhotoStorage'] ?? ''}';
    final bytes = size == null ? 0 : (size * _mib).round();
    final done = await _settings.save(context, {
      'transactionPhotoStorage':
          place.isEmpty && now['transactionPhotoStorage'] == null
          ? null
          : place,
      'transactionPhotoMaxBytes':
          bytes == 0 && now['transactionPhotoMaxBytes'] == null ? null : bytes,
    });
    if (!done || !mounted) return;
    _reset();
    unawaited(_storage.load());
  }

  void _reset() => setState(() {
    _place = null;
    _typed = false;
    _wrong = false;
    _settings.act.clear();
    _fill();
  });

  Future<void> _encrypt() async {
    if (!await _ask(
      title: trKey('uiAdminPhotosEncryptAsk'),
      what: trKey('uiAdminPhotosEncryptWhat'),
      effects: [
        trKey('uiAdminPhotosOverwrite'),
        trKey('uiAdminPhotosKeepKey'),
        trKey('uiAdminPhotosLeave'),
      ],
      action: trKey('uiAdminPhotosEncrypt'),
    )) {
      return;
    }
    await AdminJob.encrypt.start(() async {
      final reply = await ApiClient.instance.adminEncryptTransactionPhotos();
      final failed = reply['failed'] as num? ?? 0;
      final vars = {
        'scanned': reply['scanned'] ?? 0,
        'encrypted': reply['encrypted'] ?? 0,
        'already': reply['alreadyEncrypted'] ?? 0,
        'failed': failed,
      };
      return failed > 0
          ? (
              kind: NoticeKind.warn,
              text: trKey('uiAdminPhotosEncryptPartly', vars),
            )
          : (
              kind: NoticeKind.good,
              text: trKey('uiAdminPhotosEncryptDone', vars),
            );
    });
  }

  Future<void> _compress() async {
    if (!await _ask(
      title: trKey('uiAdminPhotosCompressAsk'),
      what: trKey('uiAdminPhotosCompressWhat'),
      effects: [
        trKey('uiAdminPhotosCompressLoss'),
        trKey('uiAdminPhotosCompressAll'),
        trKey('uiAdminPhotosLeave'),
      ],
      action: trKey('uiAdminPhotosCompress'),
    )) {
      return;
    }
    await AdminJob.compress.start(() async {
      final reply = await ApiClient.instance.adminCompressTransactionPhotos();
      final failed = reply['failed'] as num? ?? 0;
      final saved =
          (reply['bytesBefore'] as num? ?? 0) -
          (reply['bytesAfter'] as num? ?? 0);
      final vars = {
        'scanned': reply['scanned'] ?? 0,
        'done': reply['recompressed'] ?? 0,
        'skipped': reply['skipped'] ?? 0,
        'failed': failed,
        'size': _sizeWords(saved < 0 ? 0 : saved),
      };
      return failed > 0
          ? (
              kind: NoticeKind.warn,
              text: trKey('uiAdminPhotosCompressPartly', vars),
            )
          : (
              kind: NoticeKind.good,
              text: trKey('uiAdminPhotosCompressDone', vars),
            );
    });
  }

  /// 做完的結果寫在按鈕下面，所以確認以後就關掉視窗。
  Future<bool> _ask({
    required String title,
    required String what,
    required List<String> effects,
    required String action,
  }) => apConfirm(
    context,
    title: title,
    message: [what, ...effects].join('\n'),
    confirmLabel: action,
    danger: true,
  );

  String _placeName(Object? value) => switch (value) {
    's3' => trKey('uiAdminPhotosCloud'),
    'local' => trKey('uiAdminPhotosHere'),
    _ => trKey('uiAdminPhotosDefault'),
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_settings.changes, _storage]),
    builder: (context, _) {
      final cloud = (_storage.data?['s3'] as Map?)?['configured'];
      return SectionPage(
        title: trKey('uiAdminSectionsPhotos'),
        about: trKey('uiAdminAboutPhotos'),
        canWrite: widget.canWrite,
        onRefresh: _load,
        dirty: _place != null || _typed,
        busy: _settings.act.busy,
        children: [
          ...feedCards(_settings.feed, (data) => [_where(data, cloud)]),
          ...feedCards(_storage, (data) => [_lock(data)]),
          if (widget.canWrite && cloud == true)
            SettingGroup(
              title: trKey('uiAdminPhotosCompressTitle'),
              hint: trKey('uiAdminPhotosCompressHint'),
              foot: [
                JobRow(
                  job: AdminJob.compress,
                  working: trKey('uiAdminPhotosWorking'),
                  button: (running) => ApButton.danger(
                    label: trKey('uiAdminPhotosCompress'),
                    busy: running,
                    onPressed: _compress,
                  ),
                ),
              ],
            ),
        ],
      );
    },
  );

  Widget _where(Json data, Object? cloud) {
    final bytes = data['transactionPhotoMaxBytes'] as num? ?? 0;
    final place = _place ?? '${data['transactionPhotoStorage'] ?? ''}';
    final busy = _settings.act.busy;
    return SettingGroup(
      title: trKey('uiAdminPhotosTitle'),
      hint: trKey('uiAdminPhotosHint'),
      foot: [
        if (!widget.canWrite)
          ValueList([
            (trKey('uiAdminPhotosPlace'), _placeName(place)),
            (
              trKey('uiAdminPhotosMax'),
              bytes > 0 ? _sizeWords(bytes) : trKey('uiAdminPhotosDefaultMax'),
            ),
          ])
        else ...[
          ApSelect<String>(
            label: trKey('uiAdminPhotosPlace'),
            helper: trKey('uiAdminPhotosPlaceHint'),
            value: place,
            options: [
              for (final option in ['', 'local', 's3'])
                ApOption(option, _placeName(option)),
            ],
            onChanged: busy ? null : (value) => setState(() => _place = value),
          ),
          ApField(
            label: '${trKey('uiAdminPhotosMax')}（MiB）',
            controller: _max,
            hint: '10',
            enabled: !busy,
            helper: trKey('uiAdminPhotosMaxHint'),
            error: _wrong ? trKey('uiAdminPhotosWrongMax') : null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {
              _typed = true;
              _wrong = false;
            }),
          ),
          if (place == 's3' && cloud == false)
            SettingNotice(trKey('uiAdminPhotosNoCloud')),
          SaveRow(
            act: _settings.act,
            dirty: _place != null || _typed,
            onSave: _save,
            onReset: _reset,
          ),
        ],
      ],
    );
  }

  Widget _lock(Json data) {
    final on = data['encryptionEnabled'] == true;
    final quiet = ApType.sub.copyWith(color: context.ap.text2);
    return SettingGroup(
      title: trKey('uiAdminPhotosLock'),
      hint: trKey('uiAdminPhotosLockHint'),
      foot: [
        ValueList([
          (
            trKey('uiAdminPhotosLockKey'),
            trKey(on ? 'uiAdminValueSet' : 'uiAdminValueUnset'),
          ),
        ]),
        Text(
          trKey(on ? 'uiAdminPhotosLockNew' : 'uiAdminPhotosLockNone'),
          style: quiet,
        ),
        if (on && widget.canWrite) ...[
          Text(trKey('uiAdminPhotosEncryptHint'), style: quiet),
          JobRow(
            job: AdminJob.encrypt,
            working: trKey('uiAdminPhotosWorking'),
            button: (running) => ApButton.outline(
              label: trKey('uiAdminPhotosEncrypt'),
              busy: running,
              onPressed: _encrypt,
            ),
          ),
        ],
        if (!on && widget.canWrite)
          HowTo(
            trKey('uiAdminPhotosHowTo'),
            names: const ['PHOTO_MASTER_KEY', 'openssl rand -base64 32'],
          ),
      ],
    );
  }
}
