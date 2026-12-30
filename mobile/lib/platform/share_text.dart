import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// 打開 LINE 選要傳給誰。手機沒有 LINE 時會打開它的網頁。打不開時是 false。
Future<bool> shareToLine(String text) async {
  final share = Uri.parse(
    'https://line.me/R/share?text=${Uri.encodeComponent(text)}',
  );
  try {
    return await launchUrl(share, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// 打開手機的分享選單。選取文字後的「分享」就是用 Flutter 的這一個，兩個平台都有，
/// 不用另外裝套件。打不開時是 false。
Future<bool> shareText(String text) async {
  try {
    await SystemChannels.platform.invokeMethod<void>('Share.invoke', text);
    return true;
  } catch (_) {
    return false;
  }
}

/// 複製到剪貼簿。沒有複製到時是 false。
Future<bool> copyText(String text) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  } catch (_) {
    return false;
  }
}
