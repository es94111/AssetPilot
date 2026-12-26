import '../../api/tags_api.dart';
import '../../api_client.dart';
import '../../l10n.dart';
import '../add/plain_error.dart';
import '../plan/plan_save.dart';
import '../settings/settings_act.dart';
import 'tag_model.dart';

final _api = ApiClient.instance;

Future<List<Tag>> listTags() async => [
  for (final row in await _api.tags())
    Tag.fromJson((row as Map).cast<String, dynamic>()),
];

/// 名稱和別的標籤一樣，什麼都沒有存。
class TagNameTaken extends AddRefusal {
  TagNameTaken(String name)
    : super(trKey('uiTagsFormNameUsed', {'name': name}));
}

bool _taken(Object error) => error is ApiException && error.statusCode == 409;

/// 新增標籤，再按幾次都只有一個。
class TagCreate {
  final _create = PlanCreate<Tag>(
    list: listTags,
    idOf: (tag) => tag.id,
    // 同一本帳的標籤不會同名。
    same: (tag, body) => tagNameKey(tag.name) == tagNameKey('${body['name']}'),
  );

  /// 送出過、但不知道結果。
  bool _unsure = false;

  Future<PlanSaved> run(Map<String, dynamic> body) async {
    Future<PlanSaved> send() => _create.run(
      body,
      post: () => _api.addTag(body),
      put: (id) => _api.updateTag(id, body),
    );
    try {
      try {
        return await send();
      } on ApiException catch (error) {
        // 上一次的剛好在核對之後才存好，再核對一次就找得到。
        if (!_taken(error) || !_unsure) rethrow;
        return await send();
      }
    } on ApiException catch (error) {
      if (_taken(error)) throw TagNameTaken('${body['name']}');
      rethrow;
    } on PlanUnsure {
      _unsure = true;
      rethrow;
    }
  }
}

/// 標籤可以改的欄位，寫成送出的樣子。
Map<String, dynamic> tagBody(Tag tag) => {
  'name': tag.name,
  'color': tag.color,
  'isActive': tag.isActive,
};

bool _same(Tag tag, Map<String, dynamic> body) =>
    body.entries.every((field) => tagBody(tag)[field.key] == field.value);

/// 修改標籤。[opened] 是使用者看到的那一版。
///
/// 伺服器沒有記標籤的版本，所以送出前先讀一次，和打開時不一樣就先問；
/// 也只送有改的欄位，沒動到的不會蓋掉別的裝置剛存的。
Future<PlanSaved> updateTag(
  Tag opened,
  Map<String, dynamic> body, {
  required void Function(Tag latest) onConflict,
}) async {
  Future<Tag?> find() async =>
      (await listTags()).where((tag) => tag.id == opened.id).firstOrNull;
  final gone = AddRefusal(trKey('uiTagsFormGone'));

  final now = await find();
  if (now == null) throw gone;
  if (_same(now, body)) return PlanSaved.saved;
  if (!_same(now, tagBody(opened))) {
    onConflict(now);
    return PlanSaved.conflict;
  }
  final seen = tagBody(now);
  try {
    await _api.updateTag(opened.id, {
      for (final MapEntry(:key, :value) in body.entries)
        if (seen[key] != value) key: value,
    });
    return PlanSaved.saved;
  } on ApiException catch (error) {
    if (_taken(error)) throw TagNameTaken('${body['name']}');
    if (error.statusCode == 404) throw gone;
    if (!planUncertain(error)) rethrow;
  } catch (_) {
    // 沒收到可以用的回應，下面再確認。
  }
  try {
    final after = await find();
    if (after != null && _same(after, body)) return PlanSaved.saved;
  } catch (_) {
    // 還是連不上。
  }
  throw const PlanUnsure();
}

/// 刪除標籤，已經不在的當成刪好了。沒收到回應時看清單裡還有沒有。
Future<void> removeTag(String id) async {
  try {
    await goneIsDone(() => _api.deleteTag(id));
  } catch (error) {
    if (!planUncertain(error)) rethrow;
    final List<Tag> left;
    try {
      left = await listTags();
    } catch (_) {
      throw error;
    }
    if (left.any((tag) => tag.id == id)) rethrow;
  }
}
