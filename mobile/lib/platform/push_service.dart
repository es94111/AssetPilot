import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api_client.dart';
import 'platform_info.dart';

/// 手機的通知權限。
enum PushPermission {
  /// 會顯示。
  granted,

  /// 還沒問過。
  unknown,

  /// 使用者不要，只能到系統設定打開。
  denied,
}

/// 這支手機收不收得到通知。
enum PushState { on, off, blocked, siteClosed }

/// 打開通知時，使用者沒有允許。
class PushDenied implements Exception {
  const PushDenied();
}

/// 手機向 Google 或 Apple 登記失敗。
class PushRegisterFailed implements Exception {
  const PushRegisterFailed(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

/// 手機通知：Android 經過 Google（FCM），iPhone 直接來自 Apple（APNs）。
///
/// 要不要通知是「這個人在這支手機」的選擇，存在手機上。每次打開 App 都重新登記，
/// 伺服器才知道這支手機還在用，換過的識別碼也會跟著更新。
/// 伺服器只送給登入還有效的手機，所以遠端登出後也不會再收到。
///
/// 原生的部分在 `PushNotifications.kt` 與 `PushChannel.swift`。
class PushService {
  PushService._();

  static final PushService instance = PushService._();

  static const MethodChannel channel = MethodChannel('assetpilot/push');

  /// 點通知可以打開的頁面，和伺服器 internal/push/native.go 的 Target 相同。
  static const Set<String> targets = {
    'home',
    'accounts',
    'budget',
    'dividends',
    'notifications',
  };

  static bool get supported => PlatformInfo.isAndroid || PlatformInfo.isIOS;

  static String get _platform => PlatformInfo.isIOS ? 'ios' : 'android';

  static String _key(String userId) => 'assetpilot.push.$userId';

  ApiClient get _api => ApiClient.instance;

  /// 登記要連到 Google 或 Apple，網路不通時不能一直等。
  @visibleForTesting
  static Duration patience = const Duration(seconds: 30);

  /// 這個人在這支手機打開過通知。
  Future<bool> wanted(String userId) async {
    final saved = await SharedPreferences.getInstance();
    return userId.isNotEmpty && (saved.getBool(_key(userId)) ?? false);
  }

  Future<void> _want(String userId, bool on) async {
    final saved = await SharedPreferences.getInstance();
    on ? await saved.setBool(_key(userId), true) : await saved.remove(_key(userId));
  }

  Future<PushPermission> permission() async =>
      switch (await channel.invokeMethod<String>('status')) {
        'granted' => PushPermission.granted,
        'unknown' => PushPermission.unknown,
        _ => PushPermission.denied,
      };

  /// 現在的狀態，給設定頁顯示。
  Future<PushState> state(String userId) async {
    final site = await _api.pushDevice();
    if (site[_platform] != true) return PushState.siteClosed;
    final permission = await this.permission();
    if (permission == PushPermission.denied) return PushState.blocked;
    return permission == PushPermission.granted &&
            site['registered'] == true &&
            await wanted(userId)
        ? PushState.on
        : PushState.off;
  }

  /// 打開通知。要由使用者按下去才呼叫，系統只會問一次。
  Future<void> turnOn(String userId) async {
    final allowed =
        await permission() == PushPermission.granted ||
        await channel.invokeMethod<bool>('request') == true;
    if (!allowed) throw const PushDenied();
    await _register();
    await _want(userId, true);
  }

  /// 關掉這支手機的通知。先請伺服器刪除，再取消手機的登記。
  Future<void> turnOff(String userId) async {
    await _api.removePushDevice();
    await _want(userId, false);
    await silence();
  }

  Future<void> openSettings() => channel.invokeMethod<void>('openSettings');

  /// 打開 App 或登入之後呼叫。打開過通知的重新登記；沒有打開的確定這支手機是安靜的，
  /// 不會收到上一個人的通知。失敗不打擾使用者，下次再試。
  Future<void> sync(String userId) async {
    if (!supported || userId.isEmpty) return;
    try {
      if (!await wanted(userId)) return await silence();
      if (await permission() == PushPermission.granted) await _register();
    } catch (_) {
      // 沒有網路、網站沒有開放，或舊版伺服器。
    }
  }

  /// 取消手機的登記，並清掉還掛著的通知。登出時也會呼叫，不需要網路。
  Future<void> silence() async {
    if (!supported) return;
    try {
      await channel.invokeMethod<void>('unregister');
    } on PlatformException {
      // 伺服器已經撤銷登入，不會再送到這支手機。
    } on MissingPluginException {
      // 這個版本沒有原生的部分。
    }
  }

  Future<void> _register() async {
    final site = await _api.pushDevice();
    if (site[_platform] != true) {
      throw const PushRegisterFailed('這個網站沒有開放手機通知');
    }
    final String? token;
    try {
      token = await channel
          .invokeMethod<String>('register', site['firebase'])
          .timeout(patience);
    } on PlatformException catch (error) {
      throw PushRegisterFailed(error.message ?? error.code);
    } on TimeoutException {
      throw const PushRegisterFailed('等太久沒有回應');
    }
    if (token == null || token.isEmpty) {
      throw const PushRegisterFailed('沒有拿到識別碼');
    }
    await _api.registerPushDevice(_platform, token);
  }
}
