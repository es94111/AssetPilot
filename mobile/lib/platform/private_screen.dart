import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'platform_info.dart';

const _channel = MethodChannel('assetpilot/private');

Future<void> _android(String method, Object argument) async {
  if (!PlatformInfo.isAndroid) return;
  try {
    await _channel.invokeMethod<void>(method, argument);
  } on MissingPluginException {
    // 沒有原生端（例如測試）時，畫面照常使用。
  } on PlatformException {
    // 擋不住截圖不影響使用。
  }
}

/// 複製密鑰或復原碼。Android 13 以上複製後會在畫面角落顯示內容，要說明這是敏感的才會遮住。
Future<void> copyPrivate(String text) async {
  if (PlatformInfo.isAndroid) {
    try {
      return await _channel.invokeMethod<void>('copy', text);
    } on MissingPluginException {
      // 改用一般的複製。
    }
  }
  await Clipboard.setData(ClipboardData(text: text));
}

/// 只顯示一次的密鑰、復原碼用的外框。
///
/// Android 在這段時間不能截圖和錄影，切換 App 的縮圖也看不到。iPhone 沒有這種設定，
/// 離開 App 時 [builder] 會收到 `covered`，要把內容蓋住。
class PrivateScreen extends StatefulWidget {
  const PrivateScreen({super.key, required this.builder});

  final Widget Function(BuildContext context, bool covered) builder;

  @override
  State<PrivateScreen> createState() => _PrivateScreenState();
}

class _PrivateScreenState extends State<PrivateScreen>
    with WidgetsBindingObserver {
  /// 同時開著幾個。最後一個關掉才能恢復截圖。
  static int _open = 0;

  bool _covered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_open++ == 0) _android('protect', true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (--_open == 0) _android('protect', false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      setState(() => _covered = state != AppLifecycleState.resumed);

  @override
  Widget build(BuildContext context) => widget.builder(context, _covered);
}
