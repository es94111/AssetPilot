// 手機的分享選單：打不開時要說沒有成功，畫面才會改成複製。
import 'package:assetpilot/platform/share_text.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const files = MethodChannel('assetpilot/files');
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger
      ..setMockMethodCallHandler(files, null)
      ..setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('iPhone 與 iPad：原生說有打開才算，並告訴它按鈕在哪裡', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final calls = <MethodCall>[];
    Object? answer = true;
    messenger.setMockMethodCallHandler(files, (call) async {
      calls.add(call);
      if (answer is Exception) throw answer;
      return answer;
    });
    expect(
      await shareText('一起記帳', from: const Rect.fromLTWH(10, 20, 100, 48)),
      isTrue,
    );
    expect(calls.single.method, 'share');
    expect(calls.single.arguments, {
      'text': '一起記帳',
      'from': [10.0, 20.0, 100.0, 48.0],
    });
    for (final reply in <Object?>[
      false,
      null,
      PlatformException(code: 'no_window'),
    ]) {
      answer = reply;
      expect(await shareText('一起記帳'), isFalse, reason: '$answer');
    }
    // 沒有人接的時候，例如 App 比原生的部分新。
    messenger.setMockMethodCallHandler(files, null);
    expect(await shareText('一起記帳'), isFalse);
  });

  test('Android 用內建的分享', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final shared = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Share.invoke') shared.add(call.arguments);
      return null;
    });
    expect(await shareText('一起記帳'), isTrue);
    expect(shared, ['一起記帳']);
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => throw PlatformException(code: 'error'),
    );
    expect(await shareText('一起記帳'), isFalse);
  });
}
