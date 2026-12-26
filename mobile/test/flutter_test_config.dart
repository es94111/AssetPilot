import 'dart:async';
import 'dart:io';

import 'package:assetpilot/platform/exchange_folder.dart';
import 'package:flutter_test/flutter_test.dart';

/// 每個測試檔執行以前都會先經過這裡。
///
/// 好幾個測試檔會同時跑。暫放檔案的資料夾第一次用時會整個清空，共用的話，
/// 會刪掉別的測試檔正在用的檔案，所以每個測試檔各用自己的。
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final folder = Directory.systemTemp.createTempSync('test_files');
  ExchangeFolder.fallback = folder;
  tearDownAll(() {
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });
  await testMain();
}
