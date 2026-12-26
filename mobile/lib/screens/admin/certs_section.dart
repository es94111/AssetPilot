import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/admin_security_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../plan/plan_widgets.dart' show PlanColumn;
import '../settings/confirm_dialog.dart';
import '../settings/settings_feed.dart';
import '../settings/settings_parts.dart';
import 'admin_attention.dart' show Json, adminMs;
import 'admin_parts.dart';
import 'admin_words.dart' show dateOnlyWords;
import 'cert_deploy.dart';
import 'security_parts.dart';

const _warnDays = 30;

/// 網站和 Cloudflare 之間用的憑證。貼上新的、刪除舊的，都要重新啟動伺服器才會生效。
class CertsSection extends StatefulWidget {
  const CertsSection({super.key, required this.canWrite});

  final bool canWrite;

  @override
  State<CertsSection> createState() => _CertsSectionState();
}

class _CertsSectionState extends State<CertsSection> {
  final _api = ApiClient.instance;
  late final _certs = Feed<Json>(_api.adminCerts);
  final _site = CertDraft(), _ca = CertDraft();

  /// 剛做完的事，等管理員重新啟動伺服器。
  String _done = '';

  @override
  void initState() {
    super.initState();
    unawaited(_certs.load());
  }

  @override
  void dispose() {
    _certs.dispose();
    _site.dispose();
    _ca.dispose();
    super.dispose();
  }

  void _finish(String text) {
    if (!mounted) return;
    setState(() => _done = text);
    // 說明在最上面，手機捲到下面時看不到。
    apToast(context, text);
    unawaited(_certs.load());
  }

  Future<void> _remove({
    required String title,
    required String hint,
    required String effect,
    String? word,
    required String action,
    required String gone,
    required Future<void> Function() send,
  }) async {
    setState(() => _done = '');
    final done = await askAndRun(
      context,
      Confirmation(
        title: title,
        name: hint,
        effects: [
          effect,
          trKey('uiAdminCertsOthers'),
          trKey('uiAdminCertsRestart'),
        ],
        word: word,
        wordLabel: word == null
            ? null
            : trKey('uiAdminConfirmType', {'word': word}),
        action: action,
        run: () => withIdentity(context, send),
        unsure: trKey('uiAdminActUnsure'),
        onUnsure: _certs.load,
      ),
    );
    if (done) _finish(gone);
  }

  Future<void> _removeCert() => _remove(
    title: trKey('uiAdminCertsAskCert'),
    hint: trKey('uiAdminCertsCanPaste'),
    effect: trKey('uiAdminCertsEffectCert'),
    action: trKey('uiAdminCertsRemoveCert'),
    gone: trKey('uiAdminCertsGoneCert'),
    send: _api.adminDeleteCert,
  );

  Future<void> _removeKey() => _remove(
    title: trKey('uiAdminCertsAskKey'),
    hint: trKey('uiAdminCertsNoKeyBack'),
    effect: trKey('uiAdminCertsEffectKey'),
    word: trKey('uiAdminCertsWord'),
    action: trKey('uiAdminCertsRemoveKey'),
    gone: trKey('uiAdminCertsGoneKey'),
    send: _api.adminDeleteCertKey,
  );

  Future<void> _removeCa() => _remove(
    title: trKey('uiAdminCertsAskCa'),
    hint: trKey('uiAdminCertsCanPaste'),
    effect: trKey('uiAdminCertsEffectCa'),
    action: trKey('uiAdminCertsRemoveCa'),
    gone: trKey('uiAdminCertsGoneCa'),
    send: _api.adminDeleteCa,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_certs, _site, _ca]),
    builder: (context, _) => SectionPage(
      title: trKey('uiAdminSectionsCerts'),
      about: trKey('uiAdminAboutCerts'),
      canWrite: widget.canWrite,
      onRefresh: _certs.load,
      dirty: !_site.isEmpty || !_ca.isEmpty,
      busy: _site.busy || _ca.busy,
      second: [if (_certs.data case final data?) _caCard(data)],
      // 放在同一欄，上面多一則提示時，填到一半的欄位才不會跟著重建。
      children: [
        PlanColumn([
          if (_done.isNotEmpty)
            SettingNotice(
              '$_done ${trKey('uiAdminCertsRestart')}',
              kind: NoticeKind.good,
              live: true,
            ),
          ...feedCards(_certs, (data) => [_siteCard(data)]),
        ]),
      ],
    ),
  );

  static Json? _cert(Object? value) => value is Map ? value.cast() : null;

  static String _until(Json? cert) => cert == null
      ? trKey('uiAdminValueCertsNone')
      : '${cert['error'] ?? ''}'.isNotEmpty
      ? trKey('uiAdminValueCertsBroken')
      : trKey('uiAdminCertsRange', {
          'from': dateOnlyWords(adminMs(cert['validFrom'])),
          'to': dateOnlyWords(adminMs(cert['validTo'])),
        });

  /// 讀不懂、過期或快過期時的提醒。
  Widget? _notice(Json? cert) {
    final error = '${cert?['error'] ?? ''}';
    if (error.isNotEmpty) return SettingNotice(error, kind: NoticeKind.bad);
    final until = adminMs(cert?['validTo']);
    final left = until - _certs.savedAt!.millisecondsSinceEpoch;
    if (until == 0 || left > _warnDays * Duration.millisecondsPerDay) {
      return null;
    }
    final date = {'date': dateOnlyWords(until)};
    return left <= 0
        ? SettingNotice(
            trKey('uiAdminTodoCertExpiredTitle', date),
            kind: NoticeKind.bad,
          )
        : SettingNotice(trKey('uiAdminTodoCertSoonTitle', date));
  }

  Widget _siteCard(Json data) {
    final cert = _cert(data['originCert']);
    final hasKey = data['originKeyExists'] == true;
    return SettingGroup(
      key: const ValueKey('site'),
      title: trKey('uiAdminCertsSite'),
      hint: trKey('uiAdminCertsSiteHint'),
      foot: [
        ?_notice(cert),
        ValueList([
          (trKey('uiAdminCertsCert'), _until(cert)),
          (
            trKey('uiAdminCertsKey'),
            trKey(hasKey ? 'uiAdminValueSet' : 'uiAdminValueCertsNone'),
          ),
        ]),
        if (widget.canWrite) ...[
          CertDeploy(
            key: const ValueKey('deploy-site'),
            pair: true,
            draft: _site,
            hasCert: cert != null,
            hasKey: hasKey,
            onStart: () => setState(() => _done = ''),
            onDone: () => _finish(trKey('uiAdminCertsDeployed')),
            onUnsure: _certs.load,
          ),
          if (cert != null)
            DangerRow(
              title: trKey('uiAdminCertsRemoveCert'),
              hint: trKey('uiAdminCertsRemoveCertHint'),
              onPressed: _site.busy ? null : _removeCert,
            ),
          if (hasKey)
            DangerRow(
              title: trKey('uiAdminCertsRemoveKey'),
              hint: trKey('uiAdminCertsRemoveKeyHint'),
              onPressed: _site.busy ? null : _removeKey,
            ),
        ],
      ],
    );
  }

  Widget _caCard(Json data) {
    final cert = _cert(data['originCa']);
    return SettingGroup(
      title: trKey('uiAdminCertsCa'),
      hint: trKey('uiAdminCertsCaHint'),
      foot: [
        ?_notice(cert),
        ValueList([(trKey('uiAdminCertsCa'), _until(cert))]),
        if (widget.canWrite) ...[
          CertDeploy(
            key: const ValueKey('deploy-ca'),
            draft: _ca,
            hasCert: cert != null,
            onStart: () => setState(() => _done = ''),
            onDone: () => _finish(trKey('uiAdminCertsCaDeployed')),
            onUnsure: _certs.load,
          ),
          if (cert != null)
            DangerRow(
              title: trKey('uiAdminCertsRemoveCa'),
              hint: trKey('uiAdminCertsRemoveCaHint'),
              onPressed: _ca.busy ? null : _removeCa,
            ),
        ],
      ],
    );
  }
}
