// 帳本邀請的網址：只認得那兩種，其他網址不能進到 App 的流程。
import 'dart:io';

import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/platform/deep_link_service.dart';
import 'package:assetpilot/platform/invite_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final token = 'a1' * 32;
  const page = 'https://asset.shao.one/settings/ledgers';
  String app(String link) => '${canonicalLink(Uri.parse(link))}';

  test('信裡的網址換成 App 自己的格式', () {
    // 信箱或通訊軟體可能加上追蹤參數、# 或大寫的主機名稱。
    for (final link in [
      '$page?invite=$token',
      '$page?invite=$token&utm_source=mail',
      '$page?fbclid=x&invite=$token#top',
      '$page?invited=1&invite=$token',
      'HTTPS://Asset.Shao.One/settings/ledgers?invite=$token',
      'https://asset.shao.one:443/settings/ledgers?invite=$token',
    ]) {
      expect(
        app(link),
        'assetpilot://ledger/invite?token=$token',
        reason: link,
      );
    }
  });

  test('擁有者自己傳的網址沒有權杖', () {
    for (final link in [
      '$page?invited=1',
      '$page?invited=1&openExternalBrowser=1',
      '$page?openExternalBrowser=1&invited=1&fbclid=x',
    ]) {
      expect(app(link), 'assetpilot://ledger/invites', reason: link);
    }
  });

  test('被切斷的邀請碼也打開，內容不帶進來', () {
    for (final cut in ['a1b2', '${token}0', '../../x', '%E4%BD%A0']) {
      expect(
        app('$page?invite=$cut'),
        'assetpilot://ledger/invite?token=broken',
        reason: cut,
      );
    }
  });

  test('其他網址不收', () {
    for (final link in [
      'http://asset.shao.one/settings/ledgers?invite=$token',
      'http://asset.shao.one/settings/ledgers?invited=1',
      'https://asset.shao.one.evil.example/settings/ledgers?invite=$token',
      'https://evil.example/settings/ledgers?invite=$token',
      'https://evil.example/settings/ledgers?invited=1',
      'https://www.asset.shao.one/settings/ledgers?invite=$token',
      'https://asset.shao.one@evil.example/settings/ledgers?invite=$token',
      'https://user@asset.shao.one/settings/ledgers?invited=1',
      'https://asset.shao.one:8443/settings/ledgers?invite=$token',
      page,
      '$page?invite=',
      '$page?invite=%FF',
      '$page?token=$token',
      '$page?invite=$token&invite=x',
      '$page?invited=',
      '$page?invited=0',
      '$page?invited=true',
      '$page?invited=1&invited=1',
      '$page/x?invite=$token',
      '${page}x?invited=1',
      'https://asset.shao.one/settings%2Fledgers?invited=1',
      '$page?invited=1&a=%FF',
      'https://asset.shao.one/settings/account?invited=1',
      'https://asset.shao.one/transaction/new?amount=1',
      'https://transaction/new?amount=1',
      'https://ledger/invite?token=$token',
      'https://ledger/invites',
      'intent://asset.shao.one/settings/ledgers?invite=$token',
    ]) {
      expect(
        DeepLinkService.isSupported(canonicalLink(Uri.parse(link))),
        isFalse,
        reason: link,
      );
    }
  });

  test('App 自己的格式不分大小寫', () {
    final link = canonicalLink(Uri.parse('AssetPilot://ledger/invites'));
    expect(DeepLinkService.isSupported(link), isTrue);
  });

  test('登入的回呼原樣交回', () {
    const google = 'https://asset.shao.one/app/google-callback?code=c&state=s';
    expect(app(google), google);
  });

  test('iPhone 的規則相同，主機就是 App 連線的那一台', () {
    final swift = File('ios/Runner/DeepLinkQueue.swift').readAsStringSync();
    expect(swift, contains('static let inviteHost = "$inviteHost"'));
    expect(swift, contains('static let invitePath = "$invitePath"'));
    expect(ApiClient.defaultBaseUrl, 'https://$inviteHost');
  });
}
