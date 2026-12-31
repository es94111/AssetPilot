import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'guide_flow.dart';

/// 和模擬器上的 `integration_test/guide_test.dart` 是同一段流程。
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  guideFlow();
}
