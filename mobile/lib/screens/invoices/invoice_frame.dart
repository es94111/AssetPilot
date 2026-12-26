import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 明細的外框：手機是整頁，和清單並排時（有給 [onClose]）是右半邊。
class InvoiceFrame extends StatelessWidget {
  const InvoiceFrame({
    super.key,
    required this.title,
    required this.body,
    this.bar,
    this.onClose,
    this.closable = true,
  });

  final String title;

  /// 第二個參數是最下面要留的高度。
  final Widget Function(BuildContext context, double bottom) body;

  /// 固定在底部的按鈕。
  final Widget? bar;
  final VoidCallback? onClose;
  final bool closable;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final bar = this.bar;
    if (onClose == null) {
      return ApScaffold(
        title: title,
        actions: const [ApHideAmountsButton()],
        body: Builder(
          builder: (context) => Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: ApLayout.form),
              child: body(context, ApScaffold.bottomPadding(context)),
            ),
          ),
        ),
        bottom: bar,
      );
    }
    final safe = MediaQuery.paddingOf(context).bottom;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: ApType.body.copyWith(color: p.text2),
                  ),
                ),
              ),
              ApIconButton(
                icon: ApIcons.x,
                label: trKey('featuresInvoicesCloseDetail'),
                onPressed: closable ? onClose : null,
              ),
            ],
          ),
        ),
        Expanded(child: body(context, bar == null ? safe + 16 : 16)),
        if (bar != null)
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: p.line)),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, safe + 8),
              child: bar,
            ),
          ),
      ],
    );
  }
}
