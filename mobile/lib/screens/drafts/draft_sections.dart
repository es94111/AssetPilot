import 'package:material_ui/material_ui.dart';

import '../../l10n.dart';
import '../../offline/connectivity_service.dart';
import '../../ui/ui.dart';

/// 只能看的人：草稿還在，但送不出去。
class DraftViewerLine extends StatelessWidget {
  const DraftViewerLine({super.key});

  @override
  Widget build(BuildContext context) => _Line(
    icon: ApIcons.eye,
    color: context.ap.text2,
    text: trKey('uiAppDraftViewer'),
  );
}

class DraftConnectionLine extends StatelessWidget {
  const DraftConnectionLine({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: ConnectivityService.instance.isOnline,
    builder: (context, online, _) => Semantics(
      liveRegion: true,
      child: _Line(
        icon: online ? ApIcons.circleCheck : ApIcons.cloudOff,
        color: online ? context.ap.text2 : context.ap.warn,
        text: trKey(online ? 'uiAppTxDraftOnline' : 'uiAppTxDraftOffline'),
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: 18, color: color),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(text, style: ApType.body.copyWith(color: context.ap.text2)),
      ),
    ],
  );
}

class DraftSection extends StatelessWidget {
  const DraftSection({super.key, required this.title, required this.hint});

  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(title, style: ApType.section)),
        if (hint != null)
          Text(hint!, style: ApType.body.copyWith(color: context.ap.text2)),
      ],
    ),
  );
}
