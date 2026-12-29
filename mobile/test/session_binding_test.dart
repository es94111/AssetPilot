import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/offline/offline_draft_service.dart';
import 'package:assetpilot/offline/offline_draft_store.dart';
import 'package:assetpilot/screens/accounts/account_saver.dart';
import 'package:assetpilot/screens/add/ledger_pin.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient.instance;
  final seen = <http.Request>[];
  late Future<http.Response> Function(http.Request) answer;
  const body = {
    'name': 'A private bank',
    'category': 'bank',
    'currency': 'TWD',
    'initialBalance': 24680,
  };

  Future<void> signIn(String user, {LoginRenewal? renewal, String? token}) =>
      http.runWithClient(
        () => api.exchangeAppAuthTicket(user, renewal: renewal),
        () => MockClient(
          (request) async => http.Response(
            jsonEncode({
              'user': {'id': user},
            }),
            200,
            headers: {'set-cookie': 'authToken=${token ?? user}'},
          ),
        ),
      );

  Future<Object?> failure(Future<Object?> work) =>
      work.then<Object?>((_) => null, onError: (Object error) => error);

  Future<void> expireAndSignInB() async {
    expect(await failure(api.me()), isA<ApiException>());
    expect(api.isLoggedIn, isFalse);
    await signIn('B');
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    OfflineDraftStore.overrideBackend = {};
    seen.clear();
    answer = (request) async {
      if (request.url.path == '/api/auth/me') return http.Response('{}', 401);
      if (request.method == 'POST' && request.url.path == '/api/accounts') {
        return http.Response('{"id":"new"}', 201);
      }
      return http.Response('[]', 200);
    };
    ApiClient.testClientFactory = () => MockClient((request) async {
      seen.add(request);
      return answer(request);
    });
    await api.init();
    await api.clearActiveLedger();
    await signIn('A');
    await OfflineDraftService.instance.bind(userId: 'A', ledgerId: '');
  });

  tearDown(() async {
    ApiClient.testClientFactory = null;
    OfflineDraftStore.overrideBackend = null;
  });

  test(
    'old account form GET cannot resume its POST under B after automatic 401',
    () async {
      final arrived = Completer<void>(), release = Completer<http.Response>();
      answer = (request) async {
        if (request.url.path == '/api/accounts') {
          if (request.method == 'GET') {
            arrived.complete();
            return release.future;
          }
          return http.Response('{"id":"new"}', 201);
        }
        return http.Response('{}', 401);
      };
      final pin = LedgerPin();
      final saving = AccountSaver(pin.run).create(body);
      await arrived.future;
      expect(seen.single.headers['Cookie'], 'authToken=A');
      await expireAndSignInB();
      release.complete(http.Response('[]', 200));
      expect(await saving, isA<AccountRefused>());
      // The personal-ledger request has no foreign IDs to make the server reject it.
      expect(seen.where((r) => r.method == 'POST'), isEmpty);
      expect(api.mediaHeaders()['Cookie'], 'authToken=B');
      pin.close();
    },
  );

  test(
    'a ledger operation remains bound across a local await and nested scope',
    () async {
      final release = Completer<void>();
      final work = failure(
        api.inLedger('', () async {
          await release.future;
          return api.inLedger('', () => api.createAccount(body));
        }),
      );
      await expireAndSignInB();
      release.complete();
      expect(await work, isA<ApiException>());
      expect(seen.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  test('a transient GET retry cannot adopt the next login', () async {
    final arrived = Completer<void>();
    answer = (request) async {
      if (request.url.path == '/api/accounts') {
        if (!arrived.isCompleted) arrived.complete();
        return http.Response('{}', 503);
      }
      return http.Response('{}', 401);
    };
    final work = failure(api.accounts());
    await arrived.future;
    await expireAndSignInB();
    expect(await work, isA<ApiException>());
    expect(seen.where((r) => r.url.path == '/api/accounts'), hasLength(1));
  });

  test(
    'same-user renewal preserves a pin; the current login can still write',
    () async {
      final pin = LedgerPin(), generation = api.loginCount;
      await signIn('A', renewal: api.renewal('A'), token: 'A-renewed');
      expect(api.loginCount, generation);
      answer = (_) async => http.Response('{"id":"new"}', 201);
      await pin.run(() => api.createAccount(body));
      expect(seen.last.headers['Cookie'], 'authToken=A-renewed');
      await api.logout();
      await signIn('B');
      await LedgerPin().run(
        () => api.createAccount({...body, 'name': 'B bank'}),
      );
      expect(seen.last.headers['Cookie'], 'authToken=B');
      pin.close();
    },
  );

  test(
    'a transient GET retry uses same-user renewed cookie and original ledger',
    () async {
      await api.setActiveLedgerId('shared:original');
      final arrived = Completer<void>();
      var attempts = 0;
      answer = (request) async {
        if (request.url.path == '/api/accounts') {
          if (++attempts == 1) {
            arrived.complete();
            return http.Response('{}', 503);
          }
          return http.Response(
            '[]',
            request.headers['Cookie'] == 'authToken=A-renewed' ? 200 : 401,
          );
        }
        return http.Response('{}', 200);
      };
      final generation = api.loginCount;
      final work = api.accounts();
      await arrived.future;
      await signIn('A', renewal: api.renewal('A'), token: 'A-renewed');
      await api.setActiveLedgerId('shared:later');
      expect(await work, isEmpty);
      expect(api.loginCount, generation);
      final attemptsSeen = seen
          .where((r) => r.url.path == '/api/accounts')
          .toList();
      expect(attemptsSeen.map((r) => r.headers['Cookie']), [
        'authToken=A',
        'authToken=A-renewed',
      ]);
      expect(attemptsSeen.map((r) => r.headers[ApiClient.ledgerHeader]), [
        'shared:original',
        'shared:original',
      ]);
      expect(attemptsSeen[1].url, attemptsSeen[0].url);
    },
  );

  test(
    'upload delayed on file length cannot dispatch after the login changes',
    () async {
      final file = _HeldFile();
      final work = failure(api.upload('/api/transactions/import', file));
      await expireAndSignInB();
      file.lengthReady.complete(1);
      expect(await work, isA<ApiException>());
      expect(seen.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  for (final download in [false, true]) {
    test(
      '${download ? 'download' : 'upload'} does not return an old-session response',
      () async {
        final arrived = Completer<void>(), release = Completer<http.Response>();
        answer = (request) async {
          if (request.url.path == '/api/transactions/import') {
            arrived.complete();
            return release.future;
          }
          return http.Response('{}', 401);
        };
        final file = _HeldFile()..lengthReady.complete(1);
        final work = failure(
          download
              ? api.download(
                  '/api/transactions/import',
                  fallbackName: 'old.csv',
                )
              : api.upload('/api/transactions/import', file),
        );
        await arrived.future;
        expect(seen.first.headers['Cookie'], 'authToken=A');
        await expireAndSignInB();
        release.complete(http.Response('{}', 200));
        expect(await work, isA<ApiException>());
        expect(api.isLoggedIn, isTrue);
      },
    );
  }
}

class _HeldFile implements File {
  final lengthReady = Completer<int>();

  @override
  Future<int> length() => lengthReady.future;

  @override
  Stream<List<int>> openRead([int? start, int? end]) => Stream.value([1]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
