import 'package:integration_test/integration_test.dart';

import '../test/onboarding_flow.dart';

/// 流程寫在 `test/onboarding_flow.dart`，一般測試環境也會跑同一段。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  onboardingFlow();
}
