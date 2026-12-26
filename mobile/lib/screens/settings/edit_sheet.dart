import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ledger_pages.dart';
import '../../ui/ui.dart';
import 'settings_act.dart';
import 'settings_parts.dart';

/// 打開改一個值的面板，內容是 [EditSheet]。外觀和動作與 `apShowSheet` 相同。
/// 設定和現在用哪本帳無關，點通知換帳本時留著；內容屬於某一本帳的，[keep] 給 false。
Future<T?> openSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool keep = true,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: false,
  sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: ApTime.sheet,
          reverseDuration: ApTime.exit,
          curve: ApTime.ease,
        ),
  builder: keep
      ? (context) => KeepOpen(child: Builder(builder: builder))
      : builder,
);

/// 改一個值的面板：說明、欄位、失敗的原因、底部一顆按鈕。存的時候欄位鎖住，
/// 失敗時填的內容都留著。
class EditSheet extends StatefulWidget {
  const EditSheet({
    super.key,
    required this.page,
    required this.title,
    this.hint,
    required this.submitLabel,
    required this.save,
    required this.onSaved,
    this.valid,
    this.unsure,
    this.onUnsure,
    this.foot = const [],
    required this.children,
  });

  /// 打開面板的那一頁。面板先被拉掉時，結果改在頁面上說。
  final BuildContext page;
  final String title;
  final String? hint;
  final String submitLabel;

  /// 送出。[valid] 回傳 false 時不會呼叫。
  final Future<void> Function() save;
  final bool Function()? valid;

  /// 存好以後做的事，例如重讀和說「改好了」。
  final VoidCallback onSaved;
  final String? unsure;
  final VoidCallback? onUnsure;

  /// 按鈕下面的其他動作，例如移除。存的時候不能按。
  final List<Widget> foot;
  final List<Widget> children;

  @override
  State<EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<EditSheet> {
  final _act = Act();

  @override
  void dispose() {
    _act.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_act.busy || widget.valid?.call() == false) return;
    final EditSheet(:page, :onSaved) = widget;
    FocusScope.of(context).unfocus();
    final done = await _act.run(
      widget.save,
      unsure: widget.unsure,
      onUnsure: widget.onUnsure,
    );
    if (done) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.pop(context);
      }
      onSaved();
    } else if (!mounted && page.mounted && _act.problem != null) {
      apToast(page, _act.problem!.text, kind: ApToastKind.error);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _act,
    builder: (context, _) => PopScope(
      canPop: !_act.busy,
      child: ApSheet(
        title: widget.title,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.hint != null) ...[
                Text(
                  widget.hint!,
                  style: ApType.body.copyWith(color: context.ap.text2),
                ),
                const SizedBox(height: 16),
              ],
              AbsorbPointer(
                absorbing: _act.busy,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: widget.children,
                ),
              ),
              if (_act.problem != null) ...[
                const SizedBox(height: 16),
                ProblemNotice(_act.problem!),
              ],
              const SizedBox(height: 20),
              ApButton(
                label: _act.problem == null
                    ? widget.submitLabel
                    : trKey('uiAppRetry'),
                large: true,
                busy: _act.busy,
                onPressed: _submit,
              ),
              if (widget.foot.isNotEmpty)
                AbsorbPointer(
                  absorbing: _act.busy,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final item in widget.foot) ...[
                        const SizedBox(height: 12),
                        item,
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 幾個選項裡選一個，每一項都直接寫出來，例如「可編輯」「只能看」。
class ChoiceList<T> extends StatelessWidget {
  const ChoiceList({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String label;

  /// 值、名稱、說明。
  final List<(T, String, String?)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: ApType.body.copyWith(
            fontSize: 14,
            height: 20 / 14,
            fontWeight: FontWeight.w500,
            color: p.text2,
          ),
        ),
        for (final (option, name, detail) in options)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: MergeSemantics(
              child: Semantics(
                inMutuallyExclusiveGroup: true,
                checked: option == value,
                child: Material(
                  color: option == value ? p.accentSoft : p.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(ApCorner.control),
                    side: BorderSide(
                      color: option == value ? p.accent : p.lineStrong,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onChanged(option),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 56),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name, style: ApType.row),
                                if (detail != null)
                                  Text(
                                    detail,
                                    style: ApType.sub.copyWith(color: p.text2),
                                  ),
                              ],
                            ),
                          ),
                          if (option == value)
                            Icon(ApIcons.check, size: 20, color: p.accentText),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
