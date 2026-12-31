import 'package:cupertino_ui/cupertino_ui.dart' hide RefreshCallback;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/design_tokens.dart';
import '../l10n.dart';
import 'controls.dart';
import 'motion.dart';
import 'palette.dart';
import 'sheet.dart';

/// 跟著平台習慣走的操作都在這個檔案。頁面不要自己判斷 iPhone 或 Android。

/// 目前是不是用 iPhone／iPad 的操作習慣。
bool apIsApple(BuildContext context) => switch (Theme.of(context).platform) {
  TargetPlatform.iOS || TargetPlatform.macOS => true,
  _ => false,
};

// ── 觸覺 ─────────────────────────────────────────────────────

/// 只有這幾個時機會震動，其他地方不要加。長按不用：`InkWell` 自己會震。
enum ApHaptic {
  /// 存檔成功。
  saved,

  /// 按了存好但沒有存成：缺欄位、伺服器不接受。
  failed,

  /// 切換支出、收入、轉帳這類選項。
  switched,

  /// 撥動開關。
  toggled,

  /// 按下刪除的最後確認。
  deleted,
}

Future<void> apHaptic(ApHaptic kind) {
  final android = defaultTargetPlatform == TargetPlatform.android;
  return switch (kind) {
    ApHaptic.saved => HapticFeedback.successNotification(),
    ApHaptic.failed => HapticFeedback.errorNotification(),
    ApHaptic.switched => HapticFeedback.selectionClick(),
    // iPhone 的開關都會輕震，Flutter 的 `Switch.adaptive` 沒有；Android 沒有對應的。
    ApHaptic.toggled => android ? Future.value() : HapticFeedback.lightImpact(),
    // Android 沒有「警告」，Flutter 會換成打字的震動，改用「確認」。
    ApHaptic.deleted =>
      android
          ? HapticFeedback.successNotification()
          : HapticFeedback.warningNotification(),
  };
}

// ── 確認 ─────────────────────────────────────────────────────

/// 打開對話框，不直接用 `showDialog`。時間和網頁相同：打開 220 毫秒，關閉 150 毫秒而且一按就動。
Future<T?> apShowDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final root = Navigator.of(context, rootNavigator: true);
  return root.push(
    _DialogRoute<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      themes: InheritedTheme.capture(from: context, to: root.context),
      open: apTime(context, ApTime.dialog),
      close: apTime(context, ApTime.exit),
    ),
  );
}

/// 內建的 `animationStyle` 不看關閉的時間，一律和打開一樣長。
class _DialogRoute<T> extends DialogRoute<T> {
  _DialogRoute({
    required super.context,
    required super.builder,
    required super.barrierDismissible,
    required super.themes,
    required Duration open,
    required this.close,
  }) : super(
         animationStyle: AnimationStyle(
           duration: open,
           curve: ApTime.ease,
           reverseCurve: ApTime.ease.flipped,
         ),
       );

  final Duration close;

  @override
  Duration get reverseTransitionDuration => close;
}

/// 問一個是非題，按下確認才回傳 true。[confirmLabel] 寫動詞，例如「刪除」。
///
/// [danger] 用在無法復原的動作：按鈕變紅並震動一次。
Future<bool> apConfirm(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  String? cancelLabel,
  bool danger = false,
}) async {
  final cancel = cancelLabel ?? trKey('commonCancel');
  void close(BuildContext context, bool value) {
    if (value && danger) apHaptic(ApHaptic.deleted);
    Navigator.pop(context, value);
  }

  final content = message == null ? null : Text(message);
  final confirmed = apIsApple(context)
      ? await showCupertinoDialog<bool>(
          context: context,
          barrierDismissible: !danger,
          builder: (context) => CupertinoAlertDialog(
            title: Text(title),
            content: content,
            actions: [
              CupertinoDialogAction(
                onPressed: () => close(context, false),
                child: Text(cancel),
              ),
              CupertinoDialogAction(
                isDefaultAction: !danger,
                isDestructiveAction: danger,
                onPressed: () => close(context, true),
                child: Text(confirmLabel),
              ),
            ],
          ),
        )
      : await apShowDialog<bool>(
          context,
          barrierDismissible: !danger,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: content,
            actions: [
              ApButton.text(
                label: cancel,
                onPressed: () => close(context, false),
              ),
              danger
                  ? ApButton.dangerSolid(
                      label: confirmLabel,
                      onPressed: () => close(context, true),
                    )
                  : ApButton(
                      label: confirmLabel,
                      onPressed: () => close(context, true),
                    ),
            ],
          ),
        );
  return confirmed ?? false;
}

// ── 日期 ─────────────────────────────────────────────────────

/// 選日期，取消時回傳 null。iPhone 是滾輪、Android 是月曆，上面都有「今天、昨天」。
///
/// [today] 要給帳本時區的今天；沒給就用手機的時間。
Future<DateTime?> apPickDate(
  BuildContext context, {
  required DateTime initial,
  DateTime? first,
  DateTime? last,
  DateTime? today,
  bool shortcuts = true,
}) {
  final from = DateUtils.dateOnly(first ?? DateTime(2000));
  final to = DateUtils.dateOnly(last ?? DateTime(2100, 12, 31));
  final day = DateUtils.dateOnly(initial);
  return apShowSheet<DateTime>(
    context,
    title: trKey('uiAppPickDate'),
    builder: (context) => _DateSheet(
      initial: day.isBefore(from)
          ? from
          : day.isAfter(to)
          ? to
          : day,
      first: from,
      last: to,
      today: DateUtils.dateOnly(today ?? DateTime.now()),
      shortcuts: shortcuts,
    ),
  );
}

class _DateSheet extends StatefulWidget {
  const _DateSheet({
    required this.initial,
    required this.first,
    required this.last,
    required this.today,
    required this.shortcuts,
  });

  final DateTime initial;
  final DateTime first;
  final DateTime last;
  final DateTime today;
  final bool shortcuts;

  @override
  State<_DateSheet> createState() => _DateSheetState();
}

class _DateSheetState extends State<_DateSheet> {
  late DateTime _value = widget.initial;

  @override
  Widget build(BuildContext context) {
    final yesterday = DateUtils.addDaysToDate(widget.today, -1);
    final quick = [
      for (final (label, date) in [
        (trKey('featuresCalendarToday'), widget.today),
        (trKey('uiAppYesterday'), yesterday),
      ])
        if (!date.isBefore(widget.first) && !date.isAfter(widget.last))
          (label, date),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.shortcuts && quick.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Wrap(
              spacing: 8,
              children: [
                for (final (label, date) in quick)
                  ApChip(
                    label: label,
                    selected: DateUtils.isSameDay(_value, date),
                    onTap: () => Navigator.pop(context, date),
                  ),
              ],
            ),
          ),
        if (apIsApple(context))
          SizedBox(
            height: 216,
            child: CupertinoTheme(
              data: CupertinoTheme.of(context).copyWith(
                brightness: Theme.of(context).brightness,
                textTheme: CupertinoTextThemeData(
                  dateTimePickerTextStyle: DefaultTextStyle.of(context).style
                      .merge(ApType.row)
                      .copyWith(fontSize: 21, color: context.ap.text),
                ),
              ),
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.date,
                dateOrder: DatePickerDateOrder.ymd,
                initialDateTime: widget.initial,
                minimumDate: widget.first,
                maximumDate: widget.last,
                onDateTimeChanged: (value) => _value = value,
              ),
            ),
          )
        else
          CalendarDatePicker(
            initialDate: widget.initial,
            firstDate: widget.first,
            lastDate: widget.last,
            currentDate: widget.today,
            onDateChanged: (value) => setState(() => _value = value),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: ApButton(
            label: trKey('uiAppDone'),
            large: true,
            onPressed: () => Navigator.pop(context, DateUtils.dateOnly(_value)),
          ),
        ),
      ],
    );
  }
}

// ── 開關、下拉更新 ────────────────────────────────────────────

/// 開關。單獨使用時一定要給 [label]，讓報讀軟體知道在切換什麼。
class ApSwitch extends StatelessWidget {
  const ApSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Switch.adaptive(
      value: value,
      onChanged: onChanged == null ? null : _change,
      activeTrackColor: context.ap.accent,
      // 深色模式的軌道是淺色，圓鈕要用深色才看得清楚。
      activeThumbColor: context.ap.onAccent,
    ),
  );

  void _change(bool value) {
    apHaptic(ApHaptic.toggled);
    onChanged!(value);
  }
}

/// 下拉更新。[child] 要是能捲動的清單。
class ApRefresh extends StatelessWidget {
  const ApRefresh({super.key, required this.onRefresh, required this.child});

  final RefreshCallback onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator.adaptive(
    onRefresh: onRefresh,
    color: context.ap.accentText,
    backgroundColor: context.ap.raised,
    child: child,
  );
}

// ── 減少透明度 ────────────────────────────────────────────────

/// iPhone 的「減少透明度」。Flutter 還沒有內建，所以問原生端
/// （`ios/Runner/AppDelegate.swift` 的 `AccessibilityChannel`）。
abstract final class ApTransparency {
  static const _channel = MethodChannel('assetpilot/accessibility');
  static final ValueNotifier<bool> _reduced = ValueNotifier(false);

  static ValueListenable<bool> get reduced => _reduced;

  /// 啟動與回到前景時各問一次。Android 的導覽列本來就不透明，不用問。
  static Future<void> refresh() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      _reduced.value =
          await _channel.invokeMethod<bool>('reduceTransparency') ?? false;
    } on PlatformException catch (_) {
      // 問不到就維持上次的值。
    } on MissingPluginException catch (_) {
      // 測試環境沒有原生端。
    }
  }
}
