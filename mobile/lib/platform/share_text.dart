import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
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

/// 打開手機的分享選單。打不開時是 false。
///
/// Android 用 Flutter 內建的，和選取文字後的「分享」相同。iPhone 與 iPad 自己開：iPad 的
/// 選單會指著一個位置，[from] 是按鈕在畫面上的範圍；Flutter 內建的只會指著上一個輸入框。
Future<bool> shareText(String text, {Rect? from}) async {
  try {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      await SystemChannels.platform.invokeMethod<void>('Share.invoke', text);
      return true;
    }
    return await const MethodChannel('assetpilot/files').invokeMethod<bool>(
          'share',
          {
            'text': text,
            if (from != null)
              'from': [from.left, from.top, from.width, from.height],
          },
        ) ??
        false;
  } catch (_) {
    return false;
  }
}

/// [context] 那個元件在畫面上的範圍。
Rect? screenRectOf(BuildContext context) => switch (context.findRenderObject()) {
  final RenderBox box when box.hasSize =>
    box.localToGlobal(Offset.zero) & box.size,
  _ => null,
};

/// 複製到剪貼簿。沒有複製到時是 false。
Future<bool> copyText(String text) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  } catch (_) {
    return false;
  }
}
