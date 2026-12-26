// 手機系統的替身：通知權限、向 Google 或 Apple 登記。
import 'package:assetpilot/platform/push_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 手機系統的替身。
class FakePhone {
  FakePhone(TestWidgetsFlutterBinding binding) {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      PushService.channel,
      (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'status':
            return status;
          case 'request':
            status = answer ? 'granted' : 'denied';
            return answer;
          case 'register':
            options = call.arguments;
            if (broken != null) {
              throw PlatformException(code: 'REGISTER_FAILED', message: broken);
            }
            registered = true;
            return token;
          case 'unregister':
            registered = false;
        }
        return null;
      },
    );
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        PushService.channel,
        null,
      ),
    );
  }

  String status = 'unknown';
  String token = 'phone-token-1';
  bool answer = true;
  bool registered = false;
  String? broken;
  Object? options;
  final calls = <String>[];
}
