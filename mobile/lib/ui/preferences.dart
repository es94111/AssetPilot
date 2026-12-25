import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 這台裝置上的顯示偏好：隱藏金額、漲跌顏色。
///
/// 桌面小工具的「隱藏金額」是另一個設定（`WidgetSnapshotService`），兩者互不影響。

const _hiddenKey = 'assetpilot.hide-amounts.v1';
const _gainKey = 'assetpilot.gain-color.v1';

/// 股票漲跌的顏色。
enum ApGainColor {
  /// 台灣習慣：紅漲綠跌（預設）。
  red,

  /// 歐美習慣：綠漲紅跌。
  green,
}

final ValueNotifier<bool> _amountsHidden = ValueNotifier(false);
final ValueNotifier<ApGainColor> _gainColor = ValueNotifier(ApGainColor.red);

/// 目前是不是隱藏金額。要改用 [setAmountsHidden]，才會記住。
ValueListenable<bool> get amountsHidden => _amountsHidden;

/// 目前的漲跌顏色。要改用 [setGainColor]，才會記住。
ValueListenable<ApGainColor> get gainColor => _gainColor;

/// 啟動時、第一個畫面出現以前呼叫，避免金額先閃出來才隱藏。
Future<void> loadUiPreferences() async {
  final preferences = await SharedPreferences.getInstance();
  _amountsHidden.value = preferences.getBool(_hiddenKey) ?? false;
  _gainColor.value = preferences.getString(_gainKey) == ApGainColor.green.name
      ? ApGainColor.green
      : ApGainColor.red;
}

Future<void> setAmountsHidden(bool hidden) async {
  _amountsHidden.value = hidden;
  final preferences = await SharedPreferences.getInstance();
  await preferences.setBool(_hiddenKey, hidden);
}

Future<void> setGainColor(ApGainColor color) async {
  _gainColor.value = color;
  final preferences = await SharedPreferences.getInstance();
  await preferences.setString(_gainKey, color.name);
}
