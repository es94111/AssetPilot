import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

Future<bool> _open(Uri url) async {
  try {
    return await launchUrl(url, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// 在瀏覽器打開外面的網站。
Future<void> openSite(BuildContext context, String url) async {
  if (await _open(Uri.parse(url)) || !context.mounted) return;
  apToast(
    context,
    trKey('mobileLegacyUnableToOpenBrowser'),
    kind: ApToastKind.error,
  );
}

/// 寫信給 [address]。沒有寄信的 App 時改成複製，才能貼到別的地方。
Future<void> openMail(BuildContext context, String address) async {
  if (await _open(Uri(scheme: 'mailto', path: address))) return;
  await Clipboard.setData(ClipboardData(text: address));
  if (!context.mounted) return;
  apToast(
    context,
    trKey('uiAppAboutMailCopied', {'mail': address}),
    kind: ApToastKind.plain,
  );
}
