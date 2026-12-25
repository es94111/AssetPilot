import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import 'settings_act.dart';
import 'settings_parts.dart';

enum _Problem { gone, wrong, already }

/// 從邀請信點進來。加入以前先說會看到什麼，不能用時說原因和下一步。
class InviteCard extends StatefulWidget {
  const InviteCard({
    super.key,
    required this.token,
    required this.onJoined,
    required this.onClose,
    required this.onUnsure,
  });

  final String token;
  final Future<void> Function(String ledgerId, {required bool readOnly})
  onJoined;
  final VoidCallback onClose, onUnsure;

  @override
  State<InviteCard> createState() => _InviteCardState();
}

class _InviteCardState extends State<InviteCard> {
  final _act = Act();

  /// 格式不對的（例如信箱軟體切斷了網址）和過期的一樣，都不能用。
  late _Problem? _problem =
      RegExp(r'^[a-f0-9]{64}$', caseSensitive: false).hasMatch(widget.token)
      ? null
      : _Problem.gone;
  String _email = '';

  @override
  void dispose() {
    _act.dispose();
    super.dispose();
  }

  Future<void> _accept() async {
    var ledgerId = '';
    var role = '';
    final done = await _act.run(
      () async {
        try {
          final result = await ApiClient.instance.acceptLedgerInvitation(
            widget.token,
          );
          ledgerId = '${result['ledgerId'] ?? ''}';
          role = '${result['role'] ?? ''}';
        } on ApiException catch (error) {
          final known = switch (error.statusCode) {
            403 => _Problem.wrong,
            404 => _Problem.gone,
            409 => _Problem.already,
            _ => null,
          };
          if (known == null) rethrow;
          if (known == _Problem.wrong) {
            try {
              _email = '${(await ApiClient.instance.me())['email'] ?? ''}';
            } catch (_) {
              // 只是少寫目前的信箱。
            }
          }
          _problem = known;
        }
      },
      unsure: trKey('uiLedgersJoinUnsure'),
      onUnsure: widget.onUnsure,
    );
    if (!mounted) return;
    setState(() {});
    if (done && ledgerId.isNotEmpty) {
      await widget.onJoined(ledgerId, readOnly: role == 'viewer');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _act,
    builder: (context, _) {
      final (title, body) = switch (_problem) {
        null => (trKey('uiLedgersJoinTitle'), trKey('uiLedgersJoinBody')),
        _Problem.gone => (
          trKey('uiLedgersJoinGoneTitle'),
          trKey('uiLedgersJoinGone'),
        ),
        _Problem.wrong => (
          trKey('uiLedgersJoinWrongTitle'),
          trKey('uiLedgersJoinWrong', {'email': _email}),
        ),
        _Problem.already => (
          trKey('uiLedgersJoinAlreadyTitle'),
          trKey('uiLedgersJoinAlready'),
        ),
      };
      return ApCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              liveRegion: _problem != null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: ApType.title),
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: ApType.body.copyWith(color: context.ap.text2),
                  ),
                ],
              ),
            ),
            if (_act.problem != null) ...[
              const SizedBox(height: 12),
              ProblemNotice(_act.problem!),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                if (_problem == null)
                  ApButton(
                    label: trKey('uiLedgersJoinAccept'),
                    busy: _act.busy,
                    onPressed: _accept,
                  ),
                if (_problem == _Problem.wrong)
                  ApButton(
                    label: trKey('uiLedgersJoinAccount'),
                    onPressed: () => signInAgain(context),
                  ),
                ApButton.outline(
                  label: trKey(
                    _problem == null
                        ? 'uiSettingsNotNow'
                        : 'uiLedgersJoinClose',
                  ),
                  onPressed: _act.busy ? null : widget.onClose,
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
