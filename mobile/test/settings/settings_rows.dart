// 假伺服器用的資料列。
import 'dart:convert';

import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

const personalLedger = 'personal:u1';

/// 2026/12/24 20:00，台北時間。
final settingsNow = DateTime.utc(2026, 12, 24, 12);
int ago(Duration time) => settingsNow.subtract(time).millisecondsSinceEpoch;

http.Response reply(Object? data, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(data)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final notFound = reply({'error': 'Not Found'}, 404);
final okReply = reply({'ok': true});

Json ledgerRow(
  String id,
  String name, {
  String role = 'owner',
  int members = 1,
}) => {
  'id': id,
  'name': name,
  'isShared': id != personalLedger,
  'isPersonal': id == personalLedger,
  'ownerUserId': role == 'owner' ? 'u1' : 'u9',
  'role': role,
  'memberCount': members,
  'createdAt': 1000,
  'timezone': 'Asia/Taipei',
};

Json memberRow(String id, String email, String? name, String role) => {
  'id': id,
  'email': email,
  'displayName': name,
  'role': role,
  'joinedAt': 1000,
};

/// 寄出去的一份邀請。[left] 是還有多久到期，過期的是負的。
Json sentRow(
  String id,
  String email, {
  String role = 'editor',
  Duration left = const Duration(days: 6),
  bool declined = false,
}) => {
  'id': id,
  'email': email,
  'role': role,
  'createdAt': ago(const Duration(days: 7) - left),
  'expiresAt': ago(-left),
  'status': declined
      ? 'declined'
      : left.isNegative
      ? 'expired'
      : 'pending',
};

Json session(
  String id,
  String device,
  Duration age, {
  bool current = false,
  String ip = '203.0.113.4',
}) => {
  'id': id,
  'deviceName': device,
  'loginAt': ago(age),
  'ipAddress': ip,
  'deviceId': 'a81fbb20',
  'isCurrent': current,
};

Json category(
  String id,
  String name, {
  String parent = '',
  String type = 'expense',
  String color = '#94a3b8',
  int all = 0,
  int year = 0,
}) => {
  'id': id,
  'name': name,
  'type': type,
  'color': color,
  'isDefault': false,
  'sortOrder': 0,
  'parentId': parent,
  'usedCount': all,
  'usedThisYear': year,
};

List<Json> demoCategories() => [
  category('food', '餐飲', color: '#ea580c', all: 4, year: 2),
  category('lunch', '午餐', parent: 'food', all: 612, year: 257),
  category('breakfast', '早餐', parent: 'food', all: 380, year: 171),
  category('drink', '飲料', parent: 'food', all: 300, year: 160),
  category('move', '交通'),
  category('bus', '大眾運輸', parent: 'move', all: 420, year: 196),
  category('taxi', '計程車', parent: 'move', all: 30, year: 7),
  category('parking', '停車費', parent: 'move'),
  category('shop', '購物'),
  category('daily', '日用品', parent: 'shop', all: 99, year: 52),
  category('wear', '服飾', parent: 'shop', all: 20, year: 7),
  category('fun', '娛樂'),
  category('film', '電影/影音', parent: 'fun', all: 9, year: 4),
  category('home', '居住'),
  category('rent', '房租/房貸', parent: 'home', all: 36, year: 12),
  category('other', '其他', all: 5, year: 5),
  category('salary', '薪資', type: 'income'),
  category('pay', '月薪', parent: 'salary', type: 'income', all: 36, year: 12),
];

Json auditRow(
  String id,
  String action,
  String type, {
  String? target,
  String result = 'success',
  Json metadata = const {},
}) => {
  'id': id,
  'actorUserId': 'u2',
  'actorEmail': 'mei@example.com',
  'actorRole': 'editor',
  'action': action,
  'resourceType': type,
  'resourceId': target,
  'result': result,
  'ipAddress': '203.0.113.4',
  'userAgent': '',
  'metadata': jsonEncode(metadata),
  'createdAt': ago(Duration(hours: int.parse(id.substring(1)) * 7)),
};
