import 'dart:math';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../models.dart';
import '../../offline/offline_draft_core.dart' show newClientRef;
import '../add/plain_error.dart';
import 'accounts_store.dart';

/// 存、改、刪一個帳戶之後的結果。
sealed class AccountOutcome {
  const AccountOutcome();
}

/// 伺服器確實有存到（或刪掉了）。
class AccountSaved extends AccountOutcome {
  const AccountSaved();
}

/// 確定沒有存到，[message] 說明原因。
class AccountRefused extends AccountOutcome {
  const AccountRefused(this.message);

  final String message;
}

/// 別的裝置剛改過。[latest] 是現在的內容。
class AccountConflict extends AccountOutcome {
  const AccountConflict(this.latest);

  final Account latest;
}

/// 已經不在帳上了。
class AccountGone extends AccountOutcome {
  const AccountGone();
}

/// 沒有收到回應，也問不到有沒有存到。
class AccountUnsure extends AccountOutcome {
  const AccountUnsure();
}

/// 不知道伺服器有沒有做：連不上、逾時、伺服器出錯、收到的不是我們的回應。
bool outcomeUnknown(Object error) =>
    error is! ApiException ||
    error.statusCode < 400 ||
    error.statusCode == 408 ||
    error.statusCode >= 500;

/// 送出的欄位在這個帳戶上的值，用來比對有沒有存到。
Object? accountField(Account account, String field) => switch (field) {
  'name' => account.name,
  'category' => account.category,
  'currency' => account.currency,
  'initialBalance' => account.initialBalance,
  'linkedBankId' => account.linkedBankId.isEmpty ? null : account.linkedBankId,
  'overseasFeeRate' => account.overseasFeeRate,
  'statementClosingDay' => account.statementClosingDay,
  'excludeFromTotal' => account.excludeFromTotal,
  'isActive' => account.isActive,
  _ => null,
};

bool accountHas(Account account, Map<String, dynamic> body) =>
    body.entries.every((entry) {
      final now = accountField(account, entry.key);
      final sent = entry.value;
      // 沒填手續費時送 null，伺服器回傳 0。
      if (entry.key == 'overseasFeeRate') return now == (sent ?? 0);
      return now == sent;
    });

/// 送出帳戶的修改，並確認結果。
///
/// 新增時每次都帶同一個識別碼，新的伺服器不會因此多出一個。舊的伺服器不認得它，
/// 所以沒收到回應時，再送之前還是要先看帳上有沒有。
class AccountSaver {
  AccountSaver(this.run);

  /// 請求要送到哪本帳。
  final T Function<T>(T Function() action) run;

  final _api = ApiClient.instance;
  final _ref = newClientRef(Random.secure());

  /// 第一次送出新增之前帳上的帳戶，和正在等結果的內容。
  Set<String>? _before;
  Map<String, dynamic>? _sent;

  /// 沒收到回應、當時也還沒看到的內容。伺服器可能晚一點才做完，再送之前要再看一次。
  final _late = <Map<String, dynamic>>[];

  /// 已經知道上次存好的是哪一個。之後改名也找得到。
  String? _made;

  /// 上一次新增還不知道結果。這時只能確認，不能再送。
  bool get waiting => _sent != null;

  Future<List<Account>> _list() async =>
      parseAccounts(await run(_api.accounts));

  Future<AccountOutcome> create(Map<String, dynamic> body) async {
    if (waiting) return check();
    final Account? there;
    try {
      final now = await _list();
      _before ??= {for (final account in now) account.id};
      there =
          now.where((account) => account.id == _made).firstOrNull ??
          _late.map((sent) => _added(now, sent)).nonNulls.firstOrNull;
    } catch (error) {
      // 這一次還沒有送出任何東西。
      return AccountRefused(readFailure(error));
    }
    // 上次的其實有存到，內容換成這次的，不能再新增一個。
    if (there != null) return _become(there, body);
    _sent = body;
    try {
      final reply = await run(
        () => _api.createAccount({...body, 'clientRef': _ref}),
      );
      _sent = null;
      if (reply['inserted'] != false) return const AccountSaved();
      final id = '${reply['id'] ?? ''}';
      final first = (await _list()).where((a) => a.id == id).firstOrNull;
      if (first == null) return const AccountUnsure();
      return await _become(first, body);
    } catch (error) {
      if (_sent == null) {
        _late.add(body);
        return const AccountUnsure();
      }
      if (outcomeUnknown(error)) return check();
      _sent = null;
      return AccountRefused(plainError(error));
    }
  }

  /// 看上次新增的帳戶在不在帳上。
  Future<AccountOutcome> check() async {
    try {
      final sent = _sent!;
      final found = _added(await _list(), sent);
      _sent = null;
      if (found != null) return const AccountSaved();
      _late.add(sent);
      return AccountRefused(trKey('uiAppAccNotSaved'));
    } catch (_) {
      return const AccountUnsure();
    }
  }

  /// 送出之後才多出來、名稱與種類都相同的帳戶。
  Account? _added(List<Account> now, Map<String, dynamic> body) => now
      .where(
        (account) =>
            !_before!.contains(account.id) &&
            account.name == body['name'] &&
            account.category == body['category'],
      )
      .firstOrNull;

  /// 已經存好的那一個改成 [body] 的內容。
  Future<AccountOutcome> _become(
    Account account,
    Map<String, dynamic> body,
  ) async {
    _made = account.id;
    if (accountHas(account, body)) return const AccountSaved();
    final outcome = await update(account, body);
    // 畫面還是新增的表單，沒有兩邊的內容可以比。再按一次會從頭確認。
    return outcome is AccountSaved || outcome is AccountRefused
        ? outcome
        : AccountRefused(trKey('uiAppAccNotSaved'));
  }

  Future<AccountOutcome> update(Account account, Map<String, dynamic> body) =>
      _change(
        account,
        () => _api.updateAccount(account.id, {
          ...body,
          if (account.updatedAt > 0) 'expectedUpdatedAt': account.updatedAt,
        }),
        done: (latest) => latest != null && accountHas(latest, body),
      );

  Future<AccountOutcome> delete(Account account) => _change(
    account,
    () => _api.deleteAccount(
      account.id,
      expectedUpdatedAt: account.updatedAt > 0 ? account.updatedAt : null,
    ),
    done: (latest) => latest == null,
  );

  Future<AccountOutcome> _change(
    Account account,
    Future<void> Function() send, {
    required bool Function(Account? latest) done,
  }) async {
    Object failure;
    try {
      await run(send);
      return const AccountSaved();
    } catch (error) {
      failure = error;
    }
    final status = failure is ApiException ? failure.statusCode : 0;
    final unknown = outcomeUnknown(failure);
    if (!unknown && status != 409 && status != 404) {
      return AccountRefused(plainError(failure));
    }
    final Account? latest;
    try {
      latest = (await _list()).where((a) => a.id == account.id).firstOrNull;
    } catch (_) {
      return unknown
          ? const AccountUnsure()
          : AccountRefused(trKey('uiAppAccChangedElsewhere'));
    }
    if (done(latest)) return const AccountSaved();
    if (latest == null) return const AccountGone();
    return latest.updatedAt == account.updatedAt
        ? AccountRefused(
            unknown ? trKey('uiAppAccNotSaved') : plainError(failure),
          )
        : AccountConflict(latest);
  }
}

/// 讀取失敗的原因，寫成使用者看得懂的話。
String readFailure(Object? error) => switch (error) {
  ApiException(statusCode: 0) => trKey('uiAppAccOffline'),
  ApiException(serverOld: true) => trKey('uiAppOldServerBody'),
  ApiException(statusCode: 401 || 403) => trKey('uiAppAccForbidden'),
  ApiException(:final statusCode) when statusCode >= 500 => trKey(
    'uiAppAccServerDown',
  ),
  ApiException() => trKey('uiAppAccServerDown'),
  _ => trKey('uiAppAccOffline'),
};
