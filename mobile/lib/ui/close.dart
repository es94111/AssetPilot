import 'package:flutter/widgets.dart';

/// 等存檔或刪除做完之後，關掉 [context] 自己所在的頁面、面板或對話框。
///
/// 等的時候可能有別的頁面疊上來，例如點了通知。`Navigator.pop` 只關最上面那一頁，
/// 會關錯，自己還留在下面。平常在最上面時和 `Navigator.pop` 完全一樣。
/// 已經關掉的不會再關一次，也不會關到別頁。
void apClose(BuildContext context, [Object? result]) {
  if (!context.mounted) return;
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  final navigator = route.navigator!;
  route.isCurrent
      ? navigator.pop(result)
      : navigator.removeRoute(route, result);
}
