import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';
import '../add/add_layout.dart';
import '../add/add_notice.dart';
import '../add/add_types.dart';
import '../add/amount_input.dart';
import '../add/amount_keypad.dart';
import 'invest_text.dart';
import 'number_input.dart';
import 'record_saver.dart';

/// 記買賣、記股利、定期定額共用的頁面：上面是要輸入的數字，中間是其他欄位，
/// 鍵盤和「存好」沿用記一筆的。
class RecordPage extends StatelessWidget {
  const RecordPage({
    super.key,
    required this.saver,
    required this.title,
    required this.edit,
    required this.dirty,
    required this.input,
    required this.numbers,
    required this.children,
    required this.onSave,
    required this.onFound,
    this.onDelete,
    this.saveLabel,
  });

  final RecordSaver saver;

  /// 標題，或買進與賣出的切換。
  final Widget title;
  final bool edit;

  /// 改過內容，關掉前要問。
  final bool dirty;

  /// 鍵盤現在打到哪一格。
  final AmountInput input;

  /// 參數是「矮螢幕」。
  final Widget Function(bool compact) numbers;
  final List<Widget> children;
  final VoidCallback onSave;

  /// 按「再查一次」後，查到剛才那一筆已經存好。
  final ValueChanged<String> onFound;

  /// 只有編輯時可以刪除。
  final VoidCallback? onDelete;
  final String? saveLabel;

  Future<void> _close(BuildContext context) async {
    // 送出途中離開，會不知道到底有沒有存好。
    if (saver.saving) return;
    if (await confirmLeave(context, saver, dirty: dirty) && context.mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _recheck() async {
    final id = await saver.recheck();
    if (id != null) onFound(id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: saver,
    builder: (context, _) {
      final locked = saver.locked;
      final unsure = saver.phase == SavePhase.unsure;
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) unawaited(_close(context));
        },
        child: AddLayout(
          tone: edit ? AddMode.edit : AddMode.create,
          ledgerId: saver.pin.ledgerId,
          onKey: (event) => locked
              ? KeyEventResult.ignored
              : handleAmountKey(input, event),
          onEnter: locked ? () {} : onSave,
          topBar: _topBar(context, locked),
          amount: (compact) =>
              _Locked(locked: locked, child: numbers(compact)),
          content: (_) => _Locked(
            locked: locked,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
          notice: saver.notice == null
              ? null
              : NoticeBar(
                  notice: AddNotice(saver.notice!, error: saver.wrong),
                  onClose: () => saver.say(null),
                ),
          keypad: (keyHeight) => unsure
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: SizedBox(
                    width: double.infinity,
                    child: ApButton(
                      label: investText('CheckAgain'),
                      large: true,
                      onPressed: _recheck,
                    ),
                  ),
                )
              : AmountKeypad(
                  form: input,
                  keyHeight: keyHeight,
                  saveLabel:
                      saveLabel ??
                      trKey(edit ? 'uiAddSaveEdit' : 'uiAddSave'),
                  busy: saver.saving,
                  onSave: onSave,
                ),
        ),
      );
    },
  );

  Widget _topBar(BuildContext context, bool locked) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          ApIconButton(
            icon: ApIcons.x,
            label: trKey('commonClose'),
            onPressed: saver.saving ? null : () => _close(context),
          ),
          Expanded(
            child: _Locked(locked: locked, child: title),
          ),
          if (onDelete != null)
            ApIconButton(
              icon: ApIcons.trash2,
              label: trKey('commonDelete'),
              color: context.ap.danger,
              onPressed: locked ? null : onDelete,
            )
          else
            const SizedBox(width: 48),
        ],
      ),
    ),
  );
}

/// 還不知道有沒有存好、或改過沒存時，離開前先問。
Future<bool> confirmLeave(
  BuildContext context,
  RecordSaver saver, {
  required bool dirty,
}) async {
  if (saver.phase == SavePhase.unsure) {
    return apConfirm(
      context,
      title: investText('LeaveUnsure'),
      message: investText('LeaveUnsureHint'),
      confirmLabel: investText('Leave'),
      cancelLabel: trKey('commonCancel'),
    );
  }
  if (!dirty) return true;
  return apConfirm(
    context,
    title: trKey('uiAddDiscardTitle'),
    confirmLabel: trKey('uiAddDiscard'),
    cancelLabel: trKey('uiAddKeepEditing'),
  );
}

/// 送出的內容就是畫面上的內容，存的時候不能改。
class _Locked extends StatelessWidget {
  const _Locked({required this.locked, required this.child});

  final bool locked;
  final Widget child;

  @override
  Widget build(BuildContext context) => AbsorbPointer(
    absorbing: locked,
    child: AnimatedOpacity(
      opacity: locked ? .6 : 1,
      duration: ApTime.exit,
      child: child,
    ),
  );
}

/// 表單的標題。
class RecordTitle extends StatelessWidget {
  const RecordTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    namesRoute: true,
    child: Text(text, style: ApType.section),
  );
}

/// 一格要輸入的數字。按下去之後鍵盤就打在這裡。
class NumberBox extends StatelessWidget {
  const NumberBox({
    super.key,
    required this.label,
    required this.input,
    required this.active,
    required this.onTap,
    this.unit = '',
    this.wrong = false,
    this.compact = false,
  });

  final String label;
  final NumberInput input;
  final bool active;
  final VoidCallback onTap;

  /// 數字前面的幣別，或後面的「股」。
  final String unit;
  final bool wrong;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final empty = input.isEmpty;
    final number = empty ? '0' : input.amount.display(input.decimals);
    final formula = input.amount.hasOperator
        ? '${input.amount.formula}${input.result.rounded ? ' ≈' : ''}'
        : '';
    return Semantics(
      button: true,
      selected: active,
      label: '$label $number$unit',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ApCorner.control),
          side: BorderSide(
            color: wrong
                ? p.danger
                : active
                ? p.accent
                : p.lineStrong,
            width: active || wrong ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          canRequestFocus: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, compact ? 4 : 8, 12, 4),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formula.isEmpty ? label : '$label　$formula',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ApType.sub.copyWith(
                      color: wrong ? p.danger : p.text2,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  SizedBox(
                    height: MediaQuery.textScalerOf(
                      context,
                    ).scale(compact ? 34 : 42).clamp(34, 56),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          // 帶入的數字像被選取的文字，直接打會整個換掉。
                          color: active && input.amountSelected
                              ? p.accent.withValues(alpha: .16)
                              : null,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text.rich(
                          TextSpan(
                            text: number,
                            children: [
                              if (unit.isNotEmpty)
                                TextSpan(
                                  text: ' $unit',
                                  style: ApType.body.copyWith(color: p.text2),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          style: ApType.amountLarge.copyWith(
                            fontSize: 30,
                            height: 38 / 30,
                            color: empty ? p.text3 : p.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 表單的一列：左邊是名稱，右邊是目前的內容，按下去可以改。
class RecordRow extends StatelessWidget {
  const RecordRow({
    super.key,
    required this.label,
    required this.value,
    this.hint,
    this.active = false,
    this.wrong = false,
    this.onTap,
    this.action,
    this.onAction,
  });

  final String label;
  final String value;

  /// 內容旁邊的小字，例如「自動」。
  final String? hint;

  /// 鍵盤正打在這一列。
  final bool active;
  final bool wrong;
  final VoidCallback? onTap;

  /// 右邊的小按鈕，例如「改回自動」。
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final quiet = ApType.body.copyWith(color: p.text2);
    return Material(
      color: active ? p.accentSoft : p.surface.withValues(alpha: 0),
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                button: onTap != null,
                selected: active ? true : null,
                child: InkWell(
                  onTap: onTap,
                  canRequestFocus: false,
                  child: Container(
                    constraints: const BoxConstraints(
                      minHeight: ApLayout.touch,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    alignment: Alignment.center,
                    child: Row(
                      children: [
                        Text(label, style: quiet),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              text: value,
                              children: [
                                if (hint != null)
                                  TextSpan(text: '　$hint', style: quiet),
                              ],
                            ),
                            textAlign: TextAlign.end,
                            style: ApType.body.copyWith(
                              fontWeight: FontWeight.w600,
                              color: wrong ? p.danger : p.text,
                            ),
                          ),
                        ),
                        if (onTap != null) ...[
                          const SizedBox(width: 4),
                          Icon(
                            ApIcons.chevronRight,
                            size: 16,
                            color: p.text3,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (action != null)
            ApButton.text(label: action!, onPressed: onAction),
        ],
      ),
    );
  }
}
