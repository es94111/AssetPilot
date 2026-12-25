/// 名單的寫法：一行一個，也接受逗號、分號、空白分開，和伺服器相同。
/// 規則和網頁的 `admin/people/registration.ts` 一樣。
List<String> parseList(String text) => {
  for (final item in text.split(RegExp(r'[\s,;]+')))
    if (item.isNotEmpty) item.toLowerCase(),
}.toList();

final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
final _domain = RegExp(r'^\*@[a-z0-9.-]+\.[a-z]{2,}$');

/// 伺服器會默默略過看不懂的信箱，所以存之前先挑出來。
List<String> wrongEmails(List<String> list) => [
  for (final item in list)
    if (!(item.startsWith('*') ? _domain : _email).hasMatch(item)) item,
];

final _ipv4 = RegExp(
  r'^(25[0-5]|2[0-4]\d|1?\d?\d)(\.(25[0-5]|2[0-4]\d|1?\d?\d)){3}$',
);
final _ipv6 = RegExp(r'^[0-9a-f:.]+$');

/// 只比對完整的位址，網段寫了也不會生效。寫錯的會讓所有管理員都進不來。
List<String> wrongIps(List<String> list) => [
  for (final item in list)
    if (!_ipv4.hasMatch(item) && !(item.contains(':') && _ipv6.hasMatch(item)))
      item,
];

/// 存好之後，現在這個人會不會進不來。不知道自己的位址時當成會。
bool locksOut(List<String> list, String mine) =>
    list.isNotEmpty && !list.contains(mine.toLowerCase());
