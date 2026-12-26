// 挑檔案與存檔案：交給手機系統，用完不留下檔案。
import 'dart:io';

import 'package:assetpilot/platform/exchange_folder.dart';
import 'package:assetpilot/platform/file_exchange.dart';
import 'package:assetpilot/screens/add/plain_error.dart';
import 'package:assetpilot/screens/plan/plan_save.dart' show planUncertain;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final files = PhoneFileExchange();
  late Directory temp;
  final calls = <MethodCall>[];

  void phone(Object? Function(Map<Object?, Object?> args) reply) => messenger
      .setMockMethodCallHandler(PhoneFileExchange.channel, (call) async {
        calls.add(call);
        return reply(call.arguments as Map);
      });

  setUp(() async {
    calls.clear();
    temp = await Directory.systemTemp.createTemp('exchange');
    ExchangeFolder.forget();
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => temp.path,
    );
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(PhoneFileExchange.channel, null);
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  Future<File> downloaded() async =>
      File('${(await ExchangeFolder.newPlace()).path}/download')
          .writeAsString('內容');

  bool gone(File file) => !file.existsSync() && !file.parent.existsSync();

  test('挑檔案：拿到名稱與大小，用完連資料夾一起刪掉', () async {
    phone((args) {
      File('${args['to']}').writeAsStringSync('a,b');
      return '../交易 2026.csv';
    });
    final picked = (await files.pick(extensions: ['csv']))!;
    expect(calls.single.arguments['extensions'], ['csv']);
    expect(picked.name, '交易 2026.csv');
    expect(picked.size, 3);
    await picked.discard();
    expect(gone(picked.file), isTrue);
  });

  test('取消是 null，讀不到時說原因，都不留下檔案', () async {
    late File target;
    phone((args) {
      target = File('${args['to']}');
      return null;
    });
    expect(await files.pick(extensions: ['csv']), isNull);
    expect(gone(target), isTrue);
    phone((args) {
      target = File('${args['to']}')..writeAsStringSync('一半');
      throw PlatformException(code: 'failed');
    });
    final error = await files
        .pick(extensions: ['csv'])
        .then<Object?>((v) => v, onError: (Object e) => e);
    expect(plainError(error!), '讀不到這個檔案，請重新選一次。');
    expect(planUncertain(error), isFalse, reason: '沒有送到伺服器，不能說不確定');
    expect(gone(target), isTrue);
  });

  test('存檔案：用原本的檔名與種類，存好就刪掉', () async {
    final file = await downloaded();
    String? content;
    phone((args) {
      content = File('${args['from']}').readAsStringSync();
      return true;
    });
    expect(
      await files.save(file, name: '備份.zip', mime: 'application/zip; x=1'),
      isTrue,
    );
    final args = calls.single.arguments as Map;
    expect(content, '內容');
    expect('${args['from']}', endsWith('/備份.zip'));
    expect(args['name'], '備份.zip');
    expect(args['mime'], 'application/zip');
    expect(gone(file), isTrue);
    expect(gone(File('${args['from']}')), isTrue);
  });

  test('存到一半取消或失敗也要刪掉', () async {
    var file = await downloaded();
    phone((_) => false);
    expect(await files.save(file, name: 'a.csv', mime: 'text/csv'), isFalse);
    expect(gone(file), isTrue);
    file = await downloaded();
    phone((_) => throw PlatformException(code: 'failed'));
    await expectLater(
      files.save(file, name: 'a.csv', mime: 'text/csv'),
      throwsA(isA<FileTrouble>()),
    );
    expect(gone(file), isTrue);
    expect(gone(File('${calls.last.arguments['from']}')), isTrue);
  });

  test('另一個檔案視窗還開著：存檔等它關掉再問，挑檔案當作沒有挑', () async {
    var open = true;
    phone((args) {
      if (open) throw PlatformException(code: 'busy');
      return File('${args['from']}').existsSync();
    });
    expect(await files.pick(extensions: ['csv']), isNull);
    expect(gone(File('${calls.single.arguments['to']}')), isTrue);
    final file = await downloaded();
    final saving = files.save(file, name: 'a.zip', mime: 'application/zip');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    open = false;
    expect(await saving, isTrue, reason: '下載好的檔案不能因為要等就刪掉');
    expect(gone(File('${calls.last.arguments['from']}')), isTrue);
  });

  test('上次沒清掉的，這次第一次用到時清掉', () async {
    final old = File('${temp.path}/file_exchange/abc/backup.zip')
      ..createSync(recursive: true);
    final other = File('${temp.path}/photo.jpg')..createSync();
    await ExchangeFolder.newPlace();
    expect(old.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
  });

  test('打開 App 時就清掉，不用等到下次匯出或還原', () async {
    final old = File('${temp.path}/file_exchange/abc/backup.apb')
      ..createSync(recursive: true);
    await ExchangeFolder.sweep();
    expect(old.existsSync(), isFalse);
    final now = await downloaded();
    await ExchangeFolder.sweep();
    expect(now.existsSync(), isTrue, reason: '這次正在用的不能清');
    expect(
      File('lib/main.dart').readAsStringSync(),
      contains('ExchangeFolder.sweep()'),
    );
  });

  test('測試檔之間不共用資料夾，不會清掉別的測試檔正在用的檔案', () async {
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    final other = File(
      '${Directory.systemTemp.path}/file_exchange/other/failed.csv',
    )..createSync(recursive: true);
    addTearDown(() => other.parent.deleteSync(recursive: true));
    final mine = await ExchangeFolder.newPlace();
    expect(other.existsSync(), isTrue);
    expect(mine.path, startsWith(ExchangeFolder.fallback!.path));
  });

  test('檔名：擋掉路徑、控制字元與偽裝', () {
    for (final (header, want) in const [
      (null, 'x.csv'),
      ('attachment', 'x.csv'),
      ('attachment; filename="a b.csv"', 'a b.csv'),
      ('attachment; filename=plain.csv', 'plain.csv'),
      ('attachment; filename="../../etc/passwd"', 'passwd'),
      (r'attachment; filename="..\\..\\a.csv"', 'a.csv'),
      ('attachment; filename="..%2F..%2Fa.csv"', 'a.csv'),
      ('attachment; filename=".."', 'x.csv'),
      ('attachment; filename=""', 'x.csv'),
      ('attachment; filename="50% off.csv"', '50% off.csv'),
      (
        "attachment; filename*=UTF-8''%E5%B8%B3.csv; filename=\"a.csv\"",
        '帳.csv',
      ),
      (
        "attachment; filename=\"a.csv\"; filename*=utf-8'zh'%2Fb%0A.csv",
        'b.csv',
      ),
      ('attachment; filename="a:b?.csv"', 'a_b_.csv'),
      ('attachment; filename="gpj%E2%80%AEcsv.exe"', 'gpjcsv.exe'),
    ]) {
      expect(fileNameFrom(header, 'x.csv'), want, reason: '$header');
    }
    final long = safeFileName('${'長' * 300}.csv');
    expect(long.runes.length, 120);
    expect(long, endsWith('.csv'));
  });

  test('兩個平台的原生程式都接上了，通道與方法的名稱相同', () {
    final name = PhoneFileExchange.channel.name;
    const android = 'android/app/src/main/kotlin/com/assetpilot/assetpilot';
    final activity = File('$android/MainActivity.kt').readAsStringSync();
    expect(activity, contains('"$name").setMethodCallHandler(files)'));
    final kotlin = File('$android/FileExchange.kt').readAsStringSync();
    final swift = File('ios/Runner/FileExchangeChannel.swift')
        .readAsStringSync();
    expect(swift, contains('channelName = "$name"'));
    for (final word in ['pick', 'save', 'to', 'from', 'no_screen']) {
      expect(kotlin, contains('"$word"'));
      expect(swift, contains('"$word"'));
    }
    expect(
      File('ios/Runner/AppDelegate.swift').readAsStringSync(),
      contains('FileExchangeChannel.register('),
    );
    // 建置階段、檔案、群組與來源各一次。少一個就不會編進 App。
    final project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    for (final file in [
      'FileExchangeChannel.swift',
      'FileExchangeChannelTests.swift',
    ]) {
      expect('/* $file in Sources */'.allMatches(project), hasLength(2));
      expect(
        '/* $file */ = {isa = PBXFileReference'.allMatches(project),
        hasLength(1),
      );
    }
  });
}
