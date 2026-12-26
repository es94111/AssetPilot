import 'package:assetpilot/api_client.dart';
import 'package:assetpilot/screens/transfer/backup/backup_words.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('密語的規則和網頁相同', () {
    expect(goodPassphrase('1234567890123456'), isTrue);
    expect(goodPassphrase('123456789012345'), isFalse);
    expect(goodPassphrase(' ' * 20), isFalse);
    expect(goodPassphrase('1234567890123456\n'), isFalse);
    // 算字數不是算位元組，表情符號是一個字。
    expect(goodPassphrase('密' * 16), isTrue);
    expect(goodPassphrase('🔒' * 15), isFalse);
    expect(goodPassphrase('🔒' * 16), isTrue);
    expect(goodPassphrase('a' * 1024), isTrue);
    expect(goodPassphrase('a' * 1025), isFalse);
    expect(goodPassphrase('密' * 342), isFalse);
    expect(goodPassphrase('${'a' * 16}\ud83d'), isFalse);
  });

  test('分得出確定失敗和不確定', () {
    ApiException e(int status, [String code = '']) =>
        ApiException(status, '說明', code: code);
    expect(backupUnsure(e(0)), isTrue);
    expect(backupUnsure(e(500)), isTrue);
    expect(backupUnsure(e(504, 'timeout')), isTrue);
    expect(backupUnsure(const FormatException()), isTrue);
    expect(backupUnsure(e(500, 'restore_failed')), isFalse);
    expect(backupUnsure(e(503, 'database_busy')), isFalse);
    expect(backupUnsure(e(422, 'RESTORE_FAILED_ROLLED_BACK')), isFalse);
    expect(backupUnsure(e(400, 'decryption_failed')), isFalse);
  });

  test('臺北時間與大小', () {
    final at = DateTime.utc(2026, 12, 24, 16, 5).millisecondsSinceEpoch;
    expect(taipeiWords(at), '2026/12/25 00:05');
    expect(taipeiWords(null), '—');
    expect(sizeWords(500), '1 KB');
    expect(sizeWords(1293274), '1.2 MB');
    expect(sizeWords(3 * 1024 * 1024 * 1024), '3.00 GB');
  });
}
