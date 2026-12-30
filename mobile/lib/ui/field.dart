import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../l10n.dart';
import 'icons.dart';
import 'motion.dart';
import 'palette.dart';
import 'platform.dart';
import 'sheet.dart';

/// 輸入框。標籤在上面、一直看得到；[error] 寫在下方並朗讀。
class ApField extends StatelessWidget {
  const ApField({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.helper,
    this.error,
    this.prefix,
    this.suffix,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.autofillHints,
    this.obscureText = false,
    this.autofocus = false,
    this.enabled = true,
    this.maxLines = 1,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint;
  final String? helper;
  final String? error;
  final Widget? prefix;

  /// 欄位後面的單位或圖示，只給眼睛看：不朗讀，也不放能按的東西。
  /// 欄位合成一個朗讀單位，這裡再放一段會朗讀的文字，捲動時會出錯。
  final Widget? suffix;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final bool obscureText;
  final bool autofocus;
  final bool enabled;
  final int? maxLines;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => ApFieldFrame(
    label: label,
    helper: helper,
    error: error,
    child: TextField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      inputFormatters: inputFormatters,
      autofillHints: autofillHints,
      obscureText: obscureText,
      autofocus: autofocus,
      enabled: enabled,
      maxLines: obscureText ? 1 : maxLines,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: ApType.row.copyWith(color: context.ap.text),
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: prefix,
        suffixIcon: suffix == null ? null : ExcludeSemantics(child: suffix),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        // 錯誤文字由 ApFieldFrame 寫，這裡只借用紅色邊線。
        error: error == null ? null : const SizedBox.shrink(),
      ),
    ),
  );
}

/// 欄位的標籤、說明與錯誤。自己做的欄位也用它，看起來才會一致。
class ApFieldFrame extends StatelessWidget {
  const ApFieldFrame({
    super.key,
    required this.label,
    required this.child,
    this.helper,
    this.error,
  });

  final String label;
  final Widget child;
  final String? helper;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final below = error ?? helper;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              label,
              style: ApType.body.copyWith(
                fontSize: 14,
                height: 20 / 14,
                fontWeight: FontWeight.w500,
                color: p.text2,
              ),
            ),
          ),
        ),
        MergeSemantics(
          child: Semantics(label: label, child: child),
        ),
        if (below != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: error != null,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (error != null) ...[
                    const _ErrorMark(),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      below,
                      style: ApType.sub.copyWith(
                        color: error == null ? p.text2 : p.danger,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// 錯誤剛出現時圖示跳一下，和網頁的 `ui-field-error-in` 相同。文字馬上看得到。
class _ErrorMark extends StatelessWidget {
  const _ErrorMark();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: .84, end: 1),
    duration: apTime(context, ApTime.toggle),
    curve: ApTime.ease,
    builder: (_, scale, icon) => Transform.scale(scale: scale, child: icon),
    child: Icon(ApIcons.circleAlert, size: 18, color: context.ap.danger),
  );
}

/// 選單的一個選項。
class ApOption<T> {
  const ApOption(this.value, this.label, {this.detail, this.leading});

  final T value;
  final String label;
  final String? detail;
  final Widget? leading;
}

/// 單選欄位，按下打開底部面板。選項不多又常切換時改用 `ApSegmented`。
class ApSelect<T> extends StatelessWidget {
  const ApSelect({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    this.helper,
    this.error,
  });

  final String label;
  final List<ApOption<T>> options;
  final T? value;
  final ValueChanged<T>? onChanged;
  final String? helper;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final current = options
        .where((option) => option.value == value)
        .firstOrNull;
    return ApFieldFrame(
      label: label,
      helper: helper,
      error: error,
      child: Semantics(
        button: true,
        child: Material(
          color: p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ApCorner.control),
            side: BorderSide(
              color: error != null
                  ? p.danger
                  : onChanged == null
                  ? p.line
                  : p.lineStrong,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onChanged == null
                ? null
                : () async {
                    final picked = await apPickOption<T>(
                      context,
                      title: label,
                      options: options,
                      value: value,
                    );
                    if (picked != null) onChanged!(picked.value);
                  },
            child: Container(
              constraints: const BoxConstraints(minHeight: ApLayout.touch),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  if (current?.leading != null) ...[
                    current!.leading!,
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Text(
                      current?.label ?? trKey('uiAppChoose'),
                      style: ApType.row.copyWith(
                        color: current == null ? p.text3 : p.text,
                      ),
                    ),
                  ),
                  Icon(ApIcons.chevronDown, size: 18, color: p.text2),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 打開面板選一個，取消時回傳 null。選中的選項右邊有勾。
Future<ApOption<T>?> apPickOption<T>(
  BuildContext context, {
  required String title,
  required List<ApOption<T>> options,
  T? value,
}) => apShowSheet<ApOption<T>>(
  context,
  title: title,
  scrollable: false,
  builder: (context) => ListView.builder(
    shrinkWrap: true,
    padding: EdgeInsets.zero,
    itemCount: options.length,
    itemBuilder: (context, index) {
      final option = options[index];
      final selected = option.value == value;
      final p = context.ap;
      return MergeSemantics(
        child: Semantics(
          button: true,
          inMutuallyExclusiveGroup: true,
          selected: selected,
          child: InkWell(
            onTap: () => Navigator.pop(context, option),
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                children: [
                  if (option.leading != null) ...[
                    option.leading!,
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          option.label,
                          style: ApType.row.copyWith(
                            color: selected ? p.accentText : p.text,
                          ),
                        ),
                        if (option.detail != null)
                          Text(
                            option.detail!,
                            style: ApType.sub.copyWith(color: p.text3),
                          ),
                      ],
                    ),
                  ),
                  if (selected)
                    Icon(ApIcons.check, size: 20, color: p.accentText),
                ],
              ),
            ),
          ),
        ),
      );
    },
  ),
);

/// 搜尋框。有字時右邊出現清除。
class ApSearchField extends StatefulWidget {
  const ApSearchField({
    super.key,
    required this.label,
    this.controller,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
  });

  /// 顯示成提示文字，也會朗讀，例如「搜尋店名、分類或金額」。
  final String label;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  @override
  State<ApSearchField> createState() => _ApSearchFieldState();
}

class _ApSearchFieldState extends State<ApSearchField> {
  TextEditingController? _own;
  TextEditingController get _controller =>
      widget.controller ?? (_own ??= TextEditingController());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Semantics(
      label: widget.label,
      child: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => TextField(
          controller: _controller,
          autofocus: widget.autofocus,
          textInputAction: TextInputAction.search,
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
          style: ApType.row.copyWith(color: p.text),
          decoration: InputDecoration(
            hint: ExcludeSemantics(
              child: Text(
                widget.label,
                style: ApType.row.copyWith(
                  color: p.text3,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            prefixIcon: Icon(ApIcons.search, size: 20, color: p.text2),
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: trKey('commonClear'),
                    onPressed: () {
                      _controller.clear();
                      widget.onChanged?.call('');
                    },
                    icon: Icon(ApIcons.x, size: 20, color: p.text2),
                  ),
          ),
        ),
      ),
    );
  }
}

/// 一列設定加開關，整列都可以按。
class ApSwitchRow extends StatelessWidget {
  const ApSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onChanged == null
            ? null
            : () {
                apHaptic(ApHaptic.toggled);
                onChanged!(!value);
              },
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: ApType.row),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: ApType.sub.copyWith(color: context.ap.text3),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ApSwitch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    ),
  );
}
