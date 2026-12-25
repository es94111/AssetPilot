import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/app_flow.dart';

/// 流程寫在 `test/app_flow.dart`，一般測試環境也會跑同一段。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'phone navigation, quick accounting and month-specific reports',
    runAppFlow,
  );
}
