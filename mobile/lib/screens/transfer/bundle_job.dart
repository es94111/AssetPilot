import 'dart:io' show File;

import '../../api/transfer_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../platform/file_exchange.dart';
import 'tracked_job.dart';

class BundleOrder extends JobOrder {
  const BundleOrder({required super.name, required this.size})
    : super(action: 'restore_data_bundle', ledgerId: '');

  final int size;

  /// 沒有做成的紀錄只寫原因，沒有檔案大小。
  @override
  bool matches(OperationRecord record) =>
      !record.success || record.count('byteSize') == size;

  @override
  Map<String, dynamic> toJson() => {'name': name, 'size': size};
}

/// [photosLost] 是沒有補回的照片，同一個檔案再補一次就會補上。
typedef BundleReply = ({String text, int photosLost});

/// 用個人資料包補回資料，一律補進個人帳本。
class BundleJob extends TrackedJob<BundleOrder, BundleReply> {
  BundleJob._() : super('assetpilot.transfer.bundle.v1');

  static final instance = BundleJob._();
  static const maxBytes = 200 * 1024 * 1024;

  /// 傳了多少，還沒開始傳時 total 是 0。
  int sent = 0, total = 0;

  Future<void> restore(PickedFile file, {String? user}) async {
    if (busy) return file.discard();
    sent = total = 0;
    try {
      await start(
        BundleOrder(name: file.name, size: file.size),
        user: user,
        send: () => _send(file.file),
      );
    } finally {
      await file.discard();
    }
  }

  Future<BundleReply> _send(File file) async {
    final reply = await api.restoreDataBundle(
      file,
      onProgress: (done, all) {
        // 每傳 1 MB 才更新一次畫面。
        final step = done >> 20 != sent >> 20 || done >= all || total != all;
        sent = done;
        total = all;
        if (step) notifyListeners();
      },
    );
    if (reply is! Map) throw const FormatException('Invalid restore reply');
    final text = '${reply['message'] ?? ''}';
    return (
      text: text.isEmpty
          ? trKey('featuresDataTransferMessagesRestoreDone')
          : text,
      photosLost: (reply['attachmentsFailed'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  BundleReply resultFrom(OperationRecord record) => (
    text: trKey('uiAppTransferBundleFromLog', {
      'imported': record.count('imported'),
      'skipped': record.count('skipped'),
    }),
    photosLost: 0,
  );

  @override
  BundleOrder orderFrom(Map<String, dynamic> json) =>
      BundleOrder(name: '${json['name']}', size: json['size'] as int);

  @override
  Future<bool?> stillRunning(BundleOrder order) async => null;

  @override
  int get patience => 60;

  /// total 是 0 時連開始傳都還沒有。
  @override
  String? get cutShort =>
      total == 0 || sent < total ? trKey('uiAppTransferBundleCut') : null;

  @override
  String? refusal(ApiException error) =>
      error.statusCode == 413 ? trKey('uiAppTransferBundleTooLarge') : null;

  @override
  String get failedText => trKey('uiAppTransferBundleNotDone');
  @override
  String get missingText => trKey('uiAppTransferBundleCut');
  @override
  String get unsureText => trKey('uiTransferBundleUnsure');
}
