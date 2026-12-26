import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../platform/exchange_folder.dart';
import '../../platform/file_exchange.dart';
import '../../ui/ui.dart';
import '../settings/confirm_identity.dart';

/// 伺服器要求先確認是本人時，確認完再送一次。
Future<T> withIdentity<T>(
  BuildContext context,
  Future<T> Function() work,
) async {
  try {
    return await work();
  } on ApiException catch (error) {
    if (!error.reauthRequired || !context.mounted) rethrow;
    if (!await confirmIdentity(context)) rethrow;
    return work();
  }
}

/// 把 App 自己整理的內容存成檔案。使用者取消時是 false。
Future<bool> saveText(
  String text, {
  required String name,
  required String mime,
}) async {
  final file = File('${(await ExchangeFolder.newPlace()).path}/$name');
  try {
    await file.writeAsString(text, flush: true);
  } on FileSystemException {
    await ExchangeFolder.remove(file);
    throw FileTrouble(trKey('uiAppFileNoRoom'));
  }
  return FileExchange.instance.save(file, name: name, mime: mime);
}

/// 平常收起來，按一下才展開的內容。
class Fold extends StatefulWidget {
  const Fold({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  State<Fold> createState() => _FoldState();
}

class _FoldState extends State<Fold> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      MergeSemantics(
        child: Semantics(
          button: true,
          expanded: _open,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => setState(() => _open = !_open),
              borderRadius: BorderRadius.circular(ApCorner.control),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: ApLayout.touch),
                child: Row(
                  spacing: 4,
                  children: [
                    Flexible(
                      child: Text(
                        widget.title,
                        style: ApType.row.copyWith(
                          color: context.ap.accentText,
                        ),
                      ),
                    ),
                    Icon(
                      _open ? ApIcons.chevronUp : ApIcons.chevronDown,
                      size: 18,
                      color: context.ap.accentText,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      // 收起來時留著，填到一半的內容才不會不見。
      Offstage(
        offstage: !_open,
        child: TickerMode(enabled: _open, child: widget.child),
      ),
    ],
  );
}

/// 清除、刪除這類要另外確認的事：是什麼、會怎樣、紅色的按鈕。
class DangerRow extends StatelessWidget {
  const DangerRow({
    super.key,
    required this.title,
    required this.hint,
    this.button = true,
    required this.onPressed,
  });

  final String title, hint;

  /// 沒有東西可以清除時只留說明。
  final bool button;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Divider(height: 1, color: context.ap.line),
      const SizedBox(height: 12),
      Text(title, style: ApType.row),
      Text(hint, style: ApType.sub.copyWith(color: context.ap.text2)),
      if (button) ...[
        const SizedBox(height: 8),
        ApButton.danger(
          label: title,
          icon: ApIcons.trash2,
          onPressed: onPressed,
        ),
      ],
    ],
  );
}

/// 匯出沒有成功時的說明。只是讀取，不會說「不確定有沒有做完」。
String get exportFailed => trKey('uiAppAdminExportFailed');
