import 'package:shared_preferences/shared_preferences.dart';

import 'generated/app_locales.dart';
import 'generated/shared_translations.dart';

final appLocale = kFlutterLocaleParts[kDefaultAppLocale]!.toLocale();
final appIntlLocaleTag = kAppIntlLocaleTags[kDefaultAppLocale]!;

/// 以共用 ARB 的固定鍵取得繁體中文介面文字。
String trKey(String key, [Map<String, Object?>? vars]) =>
    lookupSharedTranslationByKey(kDefaultAppLocale, key, vars) ?? key;

/// 清除舊版 App 內保存的語系選擇。
Future<void> clearLegacyAppLocale() async {
  final preferences = await SharedPreferences.getInstance();
  if (preferences.containsKey('appLocale')) {
    await preferences.remove('appLocale');
  }
}
