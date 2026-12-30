import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_client.dart';
import '../l10n.dart';
import '../ui/ui.dart';

/// 在瀏覽器開啟目前連線的 AssetPilot 網站頁面。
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
