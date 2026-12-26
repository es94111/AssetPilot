import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../api/connect_api.dart';
import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../../plan/plan_widgets.dart' show PlanForm;
import '../connect/expiry_field.dart';
import '../connect/secret_once.dart';
import '../settings_act.dart';
import '../settings_feed.dart';

/// 新增個人憑證，回傳只顯示一次的內容。新的憑證只能看，要多給權限另外打開。
class CredentialForm extends StatefulWidget {
  const CredentialForm({super.key, required this.once, required this.feed});

  final SecretOnce<AiCredential> once;
  final Feed<List<AiCredential>> feed;

  @override
  State<CredentialForm> createState() => _CredentialFormState();
}

class _CredentialFormState extends State<CredentialForm> {
  final _act = Act();
  final _name = TextEditingController();
  var _term = Term.start(Period.days90);
  String? _nameError, _dateError;

  @override
  void dispose() {
    _act.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_act.busy) return;
    final name = _name.text.trim();
    setState(() {
      _nameError = name.isEmpty ? trKey('uiApiNeedName') : null;
      _dateError = _term.valid ? null : trKey('uiApiNeedDate');
    });
    if (_nameError != null || _dateError != null) return;
    FocusScope.of(context).unfocus();
    var secret = '';
    final done = await _act.run(() async {
      secret = await widget.once.create({
        'name': name,
        'expiresAt': _term.expiresAt,
      });
    });
    if (!mounted) return;
    unawaited(widget.feed.load());
    if (done) apClose(context, secret);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _act,
    builder: (context, _) {
      final problem = _act.problem?.text;
      return PlanForm(
        title: trKey('uiAiPatAdd'),
        saveLabel: trKey(problem == null ? 'uiAiPatCreate' : 'uiAppRetry'),
        onSave: _save,
        busy: _act.busy,
        dirty: () => _name.text.trim().isNotEmpty,
        error: problem,
        children: [
          ApField(
            label: trKey('uiApiName'),
            controller: _name,
            helper: trKey('uiAiPatNameHint'),
            error: _nameError,
            textInputAction: TextInputAction.done,
            inputFormatters: [LengthLimitingTextInputFormatter(100)],
            onChanged: (_) => setState(() => _nameError = null),
          ),
          ExpiryField(
            term: _term,
            error: _dateError,
            onChanged: (term) => setState(() {
              _dateError = null;
              _term = term;
            }),
          ),
        ],
      );
    },
  );
}
