// 存檔安全：沒收到回應、離線、別處改過，都不能說已經存好，也不能變成兩筆。
import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/offline/connectivity_service.dart';
import 'package:assetpilot/screens/add/ledger_pin.dart';
import 'package:assetpilot/screens/stocks/invest_text.dart';
import 'package:assetpilot/screens/stocks/record_saver.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invest_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LedgerPin pin;
  late RecordSaver saver;
  setUp(() async {
    await InvestServer().install();
    pin = LedgerPin();
    saver = RecordSaver(pin, wait: Duration.zero);
    addTearDown(() {
      saver.dispose();
      pin.close();
    });
  });

  Never lost() => throw ApiException(0, '沒有回應');

  test('正常存好', () async {
    expect(await saver.create((_) async => {'id': 'a'}, () async => null), 'a');
    expect(saver.phase, SavePhase.idle);
    expect(saver.notice, isNull);
  });

  test('沒收到回應但其實有存到：找到那一筆，不再送一次', () async {
    var sent = 0;
    final id = await saver.create((_) async {
      sent++;
      lost();
    }, () async => 'found');
    expect([id, sent], ['found', 1]);
  });

  test('沒收到回應也查不到：鎖住，只能再查，查到就算存好', () async {
    Future<String?> Function() find = () async => lost();
    var sent = 0;
    Future<Json> send(String ref) async {
      sent++;
      lost();
    }

    expect(await saver.create(send, () => find()), isNull);
    expect(saver.phase, SavePhase.unsure);
    expect(saver.locked, isTrue);
    expect(saver.notice, investText('SaveUnsure'));
    expect(await saver.recheck(), isNull);
    expect(saver.phase, SavePhase.unsure);
    find = () async => 'late';
    expect([await saver.recheck(), sent], ['late', 1]);
  });

  test('查過確定沒有才讓人重送；晚到的那一筆改內容，不新增', () async {
    String? there;
    var sent = 0;
    final updated = <String>[];
    Future<String?> save() => saver.create(
      (_) async {
        sent++;
        lost();
      },
      () async => there,
      update: (id) async => updated.add(id),
    );
    expect(await save(), isNull);
    expect(saver.phase, SavePhase.idle);
    expect(saver.notice, investText('SaveAbsent'));
    there = 'late';
    expect(await save(), 'late');
    expect([sent, updated], [
      1,
      ['late'],
    ]);
  });

  test('重送用同一個識別碼；送出時才寫好的那一筆換成現在的內容，存好後換新的', () async {
    final refs = <String>[], updated = <String>[];
    Json? reply;
    Future<String?> save() => saver.create(
      (ref) async {
        refs.add(ref);
        return reply ?? lost();
      },
      () async => null,
      update: (id) async => updated.add(id),
    );
    expect(await save(), isNull);
    expect(saver.tied, isTrue);
    reply = {'id': 'first', 'inserted': false};
    expect(await save(), 'first');
    expect([refs.first, saver.tied], [refs[1], false]);
    expect(refs.first, matches(RegExp(r'^[a-f0-9]{32}$')));
    expect(updated, ['first']);
    reply = {'id': 'second', 'inserted': true};
    expect(await save(), 'second');
    expect(refs.last, isNot(refs.first));
    expect(updated, ['first']);
  });

  test('換成現在的內容時不確定，再按會重做；那一筆已經刪掉就重新新增', () async {
    final log = <String>[];
    var status = 504;
    Json reply = {'id': 'first', 'inserted': false};
    Future<String?> save() => saver.create(
      (_) async {
        log.add('新增');
        return reply;
      },
      () async => null,
      update: (id) async {
        log.add('修改 $id');
        if (status != 200) throw ApiException(status, '');
      },
    );
    expect(await save(), isNull);
    expect(saver.notice, investText('ChangeUnsure'));
    status = 200;
    expect(await save(), 'first');
    expect(log, ['新增', '修改 first', '修改 first']);

    log.clear();
    status = 404;
    expect(await save(), isNull);
    expect(saver.notice, investText('SaveAbsent'));
    reply = {'id': 'again', 'inserted': true};
    expect(await save(), 'again');
    expect(log, ['新增', '修改 first', '新增']);
  });

  test('回應不是預期的格式也當成不確定', () async {
    var looked = 0;
    final id = await saver.create((_) async => {'html': 1}, () async {
      looked++;
      return 'x';
    });
    expect([id, looked], ['x', 1]);
  });

  test('伺服器說不行就是沒有存，照原因說', () async {
    expect(
      await saver.create(
        (_) async => throw ApiException(400, '股數不足'),
        () async => fail('不用查'),
      ),
      isNull,
    );
    expect([saver.notice, saver.wrong, saver.locked], ['股數不足', true, false]);
  });

  test('離線時確定沒有送出', () async {
    ConnectivityService.instance.isOnline.value = false;
    expect(
      await saver.create((_) async => lost(), () async => fail('不用查')),
      isNull,
    );
    expect(saver.notice, investText('SaveOffline'));
    expect(saver.locked, isFalse);
  });

  test('存到一半再按一次不會送兩次', () async {
    var sent = 0;
    Future<Json> send(String ref) async {
      sent++;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return {'id': 'a'};
    }

    final results = await Future.wait([
      saver.create(send, () async => null),
      saver.create(send, () async => null),
    ]);
    expect([results, sent], [
      ['a', null],
      1,
    ]);
  });

  group('修改', () {
    test('別處改過就不蓋掉，刪掉了也說清楚', () async {
      for (final (now, text) in [
        (false, 'ChangedElsewhere'),
        (null, 'Gone'),
      ]) {
        final done = await saver.change(
          () async => fail('不能送'),
          () async => false,
          before: () async => now,
        );
        expect([done, saver.notice], [false, investText(text)]);
      }
    });

    test('沒收到回應時再讀一次，已經改好就算完成', () async {
      expect(
        await saver.change(() async => lost(), () async => true),
        isTrue,
      );
    });

    test('不知道有沒有改好時再按一次，不會誤說別處改過', () async {
      var known = false;
      Future<bool> change() => saver.change(
        () async => lost(),
        () async => known ? true : lost(),
        before: () async => !known,
      );
      expect(await change(), isFalse);
      expect(saver.notice, investText('ChangeUnsure'));
      known = true;
      expect(await change(), isTrue);
    });
  });

  test('打開之後換了帳本，仍然存到原本那一本', () async {
    late String target;
    final server = InvestServer();
    await server.install();
    await ApiClient.instance.setActiveLedgerId('other');
    await saver.create((_) async {
      final saved = await ApiClient.instance.createStockTransaction({
        'stockId': '2330',
        'type': 'buy',
        'date': '2026-12-24',
        'shares': 1,
        'price': 1,
      });
      target = server.requests.last.headers.toString();
      return saved;
    }, () async => null);
    expect(target, contains('personal:fixture'));
    expect(target, isNot(contains('other')));
  });
}
