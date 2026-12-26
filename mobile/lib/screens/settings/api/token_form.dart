import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../api/connect_api.dart';
import '../../../api_client.dart';
import '../../../l10n.dart';
import '../../../ui/ui.dart';
import '../../plan/plan_widgets.dart' show PlanForm;
import '../connect/connect_parts.dart';
import '../connect/connect_words.dart';
import '../connect/expiry_field.dart';
import '../connect/secret_once.dart';
import '../settings_act.dart';
import '../settings_feed.dart';
import 'token_scopes.dart';

/// 新增權杖時回傳只顯示一次的內容；修改 [token] 時，存好回傳空字串。取消是 null。
class TokenForm extends StatefulWidget {
  const TokenForm({
    super.key,
    this.token,
    required this.once,
    required this.feed,
  });

  final ApiToken? token;
  final SecretOnce<ApiToken> once;
  final Feed<List<ApiToken>> feed;

  @override
  State<TokenForm> createState() => _TokenFormState();
}

class _TokenFormState extends State<TokenForm> {
  final _act = Act();
  final _scroll = ScrollController();
  final _name = TextEditingController();
  late final _before = switch (widget.token) {
    final token? => knownOptions(token.scopes, tokenScopes),
    null => const ['transactions:read'],
  };
  late var _scopes = _before;
  late var _term = Term.start(
    widget.token == null ? Period.days90 : Period.keep,
  );
  late final _first = _term;
  String? _nameError, _scopeError, _dateError;

  @override
  void initState() {
    super.initState();
    _first;
  }

  @override
  void dispose() {
    _act.dispose();
    _scroll.dispose();
    _name.dispose();
    super.dispose();
  }

  bool get _scopesChanged => _scopes.join(' ') != _before.join(' ');

  bool _dirty() =>
      _name.text.trim().isNotEmpty || _scopesChanged || _term != _first;

  bool _check() {
    setState(() {
      _nameError = widget.token == null && _name.text.trim().isEmpty
          ? trKey('uiApiNeedName')
          : null;
      _scopeError = _scopes.isEmpty ? trKey('uiApiTokenNeedScope') : null;
      _dateError = _term.valid ? null : trKey('uiApiNeedDate');
    });
    final above = _nameError != null || _scopeError != null;
    if (above || _dateError != null) {
      _scroll.jumpTo(above ? 0 : _scroll.position.maxScrollExtent);
      return false;
    }
    return true;
  }

  Future<void> _save() async {
    if (_act.busy || !_check()) return;
    FocusScope.of(context).unfocus();
    final token = widget.token;
    var secret = '';
    final done = await _act.run(() async {
      if (token == null) {
        secret = await widget.once.create({
          'name': _name.text.trim(),
          'scopes': _scopes,
          'expiresAt': _term.expiresAt,
        });
        return;
      }
      final patch = {
        if (_scopesChanged) 'scopes': _scopes,
        if (_term.period != Period.keep) 'expiresAt': _term.expiresAt,
      };
      if (patch.isNotEmpty) {
        await ApiClient.instance.editApiToken(token.id, patch);
      }
    }, unsure: trKey('uiPlanUnsure'));
    if (!mounted) return;
    unawaited(widget.feed.load());
    if (done) apClose(context, secret);
  }

  void _toggle(String scope) => setState(() {
    _scopeError = null;
    _scopes = toggleOption(_scopes, scope, tokenScopes);
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _act,
    builder: (context, _) {
      final token = widget.token;
      final problem = _act.problem?.text;
      return PlanForm(
        title: token == null
            ? trKey('uiApiTokenAdd')
            : '${trKey('commonEdit')} · ${token.name}',
        saveLabel: problem != null
            ? trKey('uiAppRetry')
            : trKey(token == null ? 'uiApiTokenCreate' : 'commonSave'),
        onSave: _save,
        busy: _act.busy,
        dirty: _dirty,
        error: problem,
        scroll: _scroll,
        children: [
          if (token == null)
            ApField(
              label: trKey('uiApiName'),
              controller: _name,
              helper: trKey('uiApiTokenNameHint'),
              error: _nameError,
              textInputAction: TextInputAction.done,
              inputFormatters: [LengthLimitingTextInputFormatter(100)],
              onChanged: (_) => setState(() => _nameError = null),
            ),
          Checks(
            label: trKey('uiApiTokenCanRead'),
            options: tokenReadScopes,
            selected: _scopes,
            onToggle: _toggle,
            error: _scopeError,
          ),
          Checks(
            label: trKey('uiApiTokenCanWrite'),
            options: tokenWriteScopes,
            selected: _scopes,
            onToggle: _toggle,
          ),
          ExpiryField(
            term: _term,
            canBeNone: token != null,
            now: token == null
                ? null
                : token.expiresAt == null
                ? trKey('uiApiNoExpiry')
                : trKey('uiApiExpiresOn', {
                    'date': connectDay(token.expiresAt!),
                  }),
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
