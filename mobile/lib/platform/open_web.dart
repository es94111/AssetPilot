import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ui/ui.dart';

/// 在瀏覽器打開網頁版的一頁。只給 App 做不到的兩件事用：新增 Passkey、用復原碼救回帳號。
Future<void> openWeb(BuildContext context, String path) async {
  final url = Uri.parse('${ApiClient.instance.baseUrl}$path');
  bool opened;
  try {
    opened = await launchUrl(url, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    apToast(
      context,
      trKey('mobileLegacyUnableToOpenBrowser'),
      kind: ApToastKind.error,
    );
  }
}
