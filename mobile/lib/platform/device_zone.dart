import 'package:flutter/services.dart';

/// 這支手機在哪個時區，以及某個時區現在幾點。時區規則用系統的，不必另外帶一份。
typedef DeviceZone = ({String local, DateTime? now});

const _channel = MethodChannel('assetpilot/zone');

/// [zone] 是要看時間的時區。系統不認得時 `now` 是 null，問不到系統時整個是 null。
Future<DeviceZone?> readDeviceZone(String zone) async {
  try {
    final reply = await _channel.invokeMapMethod<String, Object?>('read', zone);
    if (reply == null) return null;
    final seconds = reply['seconds'];
    return (
      local: '${reply['local'] ?? ''}',
      now: seconds is int
          ? DateTime.now().toUtc().add(Duration(seconds: seconds))
          : null,
    );
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}
