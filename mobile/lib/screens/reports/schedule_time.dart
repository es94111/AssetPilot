import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../ui/ui.dart';

/// 選幾點幾分：iPhone 用滾輪，Android 用系統的時鐘。都是 24 小時制。
Future<({int hour, int minute})?> pickClock(
  BuildContext context, {
  required String title,
  required int hour,
  required int minute,
}) async {
  if (!apIsApple(context)) {
    final picked = await showTimePicker(
      context: context,
      helpText: title,
      confirmText: trKey('uiAppDone'),
      cancelText: trKey('commonCancel'),
      initialTime: TimeOfDay(hour: hour, minute: minute),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    return picked == null ? null : (hour: picked.hour, minute: picked.minute);
  }
  var value = DateTime(2000, 1, 1, hour, minute);
  return apShowSheet<({int hour, int minute})>(
    context,
    title: title,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
              mode: CupertinoDatePickerMode.time,
              use24hFormat: true,
              initialDateTime: value,
              onDateTimeChanged: (next) => value = next,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: ApButton(
            label: trKey('uiAppDone'),
            large: true,
            onPressed: () => Navigator.pop(context, (
              hour: value.hour,
              minute: value.minute,
            )),
          ),
        ),
      ],
    ),
  );
}
