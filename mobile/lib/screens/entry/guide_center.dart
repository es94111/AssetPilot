import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../generated/guide_lessons.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import 'guide_scene.dart';
import 'start_cards.dart';

/// 教學只讀固定內容。每位已確認身分的使用者有各自的本機進度。
class GuideCenter extends StatefulWidget {
  const GuideCenter({
    super.key,
    required this.userId,
    required this.isAdmin,
    required this.onReturnToGuide,
  });

  final String userId;
  final bool isAdmin;
  final VoidCallback onReturnToGuide;

  @override
  State<GuideCenter> createState() => _GuideCenterState();
}

class _GuideCenterState extends State<GuideCenter> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  late final _progress = _GuideProgress(widget.userId);
  String? _group;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _progress.load();
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _progress.dispose();
    super.dispose();
  }

  bool _matches(GuideLessonData lesson) {
    if (_group != null && _group != lesson.group) return false;
    final query = _query.toLowerCase().trim();
    if (query.isEmpty) return true;
    final terms = [
      lesson.title,
      lesson.group,
      lesson.path,
      lesson.app,
      lesson.web,
      ...lesson.steps,
      lesson.result,
    ].join(' ').toLowerCase();
    return query.split(RegExp(r'\s+')).every(terms.contains);
  }

  void _open(List<GuideLessonData> lessons, GuideLessonData lesson) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _searchFocus.unfocus();
    Navigator.of(context).push<void>(
      ApPageRoute(
        builder: (_) => _GuideDetail(
          lessons: lessons,
          initialIndex: lessons.indexOf(lesson),
          progress: _progress,
          onReturnToGuide: widget.onReturnToGuide,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = guideLessons
        .where((lesson) => widget.isAdmin || !lesson.admin)
        .toList(growable: false);
    final groups = {for (final lesson in all) lesson.group};
    final matching = all.where(_matches).toList(growable: false);
    return ApScaffold(
      title: trKey('uiGuideTopics'),
      bottom: ApButton.text(
        label: trKey('uiGuideBack'),
        onPressed: widget.onReturnToGuide,
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: AnimatedBuilder(
                  animation: _progress,
                  builder: (context, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _GuideMeter(
                        learned: all
                            .where((lesson) => _progress.has(lesson.id))
                            .length,
                        total: all.length,
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: ApField(
                              label: trKey('uiGuideSearch'),
                              prefix: const Icon(ApIcons.search, size: 18),
                              controller: _search,
                              focusNode: _searchFocus,
                              textInputAction: TextInputAction.search,
                              onChanged: (value) =>
                                  setState(() => _query = value),
                            ),
                          ),
                          if (_query.isNotEmpty)
                            ApIconButton(
                              icon: ApIcons.x,
                              label: trKey('uiGuideClearSearch'),
                              onPressed: () {
                                _search.clear();
                                setState(() => _query = '');
                                _searchFocus.requestFocus();
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        children: [
                          ApChip(
                            label: trKey('uiGuideAll'),
                            selected: _group == null,
                            onTap: () => setState(() => _group = null),
                          ),
                          for (final group in groups)
                            ApChip(
                              label: group,
                              selected: _group == group,
                              onTap: () => setState(() => _group = group),
                            ),
                        ],
                      ),
                      if (matching.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              trKey('uiGuideEmpty'),
                              textAlign: TextAlign.center,
                              style: ApType.body.copyWith(
                                color: context.ap.text2,
                              ),
                            ),
                          ),
                        ),
                      for (final group in groups)
                        if (matching.any(
                          (lesson) => lesson.group == group,
                        )) ...[
                          const SizedBox(height: 16),
                          if (_group == null) ...[
                            _GuideHeading(group),
                            const SizedBox(height: 6),
                          ],
                          ApCard.rows(
                            rows: [
                              for (final lesson in matching.where(
                                (lesson) => lesson.group == group,
                              ))
                                ApRow(
                                  key: ValueKey(lesson.id),
                                  leading: ApIconBadge(
                                    icon: guideExampleOf(lesson.scene).icon,
                                  ),
                                  title: lesson.title,
                                  subtitle: _progress.has(lesson.id)
                                      ? trKey('uiGuideCompleted')
                                      : null,
                                  chevron: true,
                                  onTap: () => _open(all, lesson),
                                ),
                            ],
                          ),
                        ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuideMeter extends StatelessWidget {
  const _GuideMeter({required this.learned, required this.total});

  final int learned;
  final int total;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    final status = '${trKey('uiGuideProgress')} $learned / $total';
    return Semantics(
      liveRegion: true,
      label: status,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(status, style: ApType.body.copyWith(color: p.text2)),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(ApCorner.pill),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : learned / total,
              minHeight: 6,
              color: p.accent,
              backgroundColor: p.surface2,
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideProgress extends ChangeNotifier {
  _GuideProgress(String userId)
    : _key = userId.isEmpty ? null : 'assetPilotGuideLearned.v1.$userId';

  final String? _key;
  SharedPreferences? _store;
  Set<String> _learned = {};
  bool _disposed = false;
  bool _ready = false;
  bool _saving = false;

  bool get unavailable => _ready && _store == null;
  bool get canMark => _ready && !_saving && !unavailable;
  bool has(String id) => _learned.contains(id);

  Future<void> load() async {
    final key = _key;
    if (key != null) {
      try {
        final store = await SharedPreferences.getInstance();
        if (_disposed) return;
        _learned = (store.getStringList(key) ?? []).toSet();
        _store = store;
      } catch (_) {
        // 教學內容仍可瀏覽，直到能載入各帳號的本機進度才啟用標記。
      }
    }
    if (_disposed) return;
    _ready = true;
    notifyListeners();
  }

  Future<bool> toggle(String id) async {
    if (!canMark) return false;
    final next = {..._learned};
    if (!next.remove(id)) next.add(id);
    _saving = true;
    notifyListeners();
    try {
      final store = _store;
      final key = _key;
      if (store != null &&
          key != null &&
          !await store.setStringList(key, next.toList(growable: false))) {
        return false;
      }
      _learned = next;
      return true;
    } catch (_) {
      return false;
    } finally {
      _saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _GuideDetail extends StatefulWidget {
  const _GuideDetail({
    required this.lessons,
    required this.initialIndex,
    required this.progress,
    required this.onReturnToGuide,
  });

  final List<GuideLessonData> lessons;
  final int initialIndex;
  final _GuideProgress progress;
  final VoidCallback onReturnToGuide;

  @override
  State<_GuideDetail> createState() => _GuideDetailState();
}

class _GuideDetailState extends State<_GuideDetail> {
  final _scroll = ScrollController();
  late var _index = widget.initialIndex;

  void _go(int index) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _index = index);
  }

  Future<void> _toggle(String id) async {
    if (await widget.progress.toggle(id) || !mounted) return;
    apToast(
      context,
      trKey('uiGuideProgressUnavailable'),
      kind: ApToastKind.error,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lesson = widget.lessons[_index];
    final example = guideExampleOf(lesson.scene);
    return ApScaffold(
      title: trKey('uiGuideTopics'),
      bottom: ApButton.text(
        label: trKey('uiGuideBack'),
        onPressed: widget.onReturnToGuide,
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: ApStep(
                  index: _index,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        liveRegion: true,
                        child: Text(lesson.title, style: ApType.title),
                      ),
                      const SizedBox(height: 18),
                      _EntryPaths(app: lesson.app, web: lesson.web),
                      const SizedBox(height: 16),
                      GuideDemo(
                        key: ValueKey(lesson.id),
                        example: example,
                        sceneLabel: lesson.title,
                        sceneSteps: lesson.steps,
                        standardScene: const {
                          'lunch',
                          'budget',
                          'report',
                          'transfer',
                          'recurring',
                          'invest',
                          'import',
                        }.contains(lesson.id),
                        showScene:
                            MediaQuery.textScalerOf(context).scale(16) < 24,
                      ),
                      const SizedBox(height: 14),
                      _GuideHeading(trKey('uiGuideSteps')),
                      const SizedBox(height: 8),
                      ApCard.rows(
                        dividerInset: 49,
                        rows: [
                          for (final (index, step) in lesson.steps.indexed)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 11,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  CircleAvatar(
                                    radius: 13,
                                    backgroundColor: context.ap.accentSoft,
                                    foregroundColor: context.ap.accentText,
                                    child: FittedBox(
                                      child: Padding(
                                        padding: const EdgeInsets.all(3),
                                        child: Text(
                                          '${index + 1}',
                                          style: ApType.sub,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(step, style: ApType.body),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 15),
                      _GuideHeading(trKey('uiGuideResult')),
                      const SizedBox(height: 6),
                      Text(
                        lesson.result,
                        style: ApType.body.copyWith(color: context.ap.text2),
                      ),
                      const SizedBox(height: 16),
                      AnimatedBuilder(
                        animation: widget.progress,
                        builder: (context, _) {
                          if (widget.progress.unavailable) {
                            return Text(
                              trKey('uiGuideProgressUnavailable'),
                              textAlign: TextAlign.center,
                              style: ApType.sub.copyWith(
                                color: context.ap.text2,
                              ),
                            );
                          }
                          final done = widget.progress.has(lesson.id);
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (done)
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    trKey('uiGuideCompleted'),
                                    textAlign: TextAlign.center,
                                    style: ApType.body.copyWith(
                                      color: context.ap.accentText,
                                    ),
                                  ),
                                ),
                              ApButton.outline(
                                label: trKey(
                                  done ? 'uiGuideReset' : 'uiGuideComplete',
                                ),
                                icon: done ? ApIcons.rotateCcw : ApIcons.check,
                                onPressed: widget.progress.canMark
                                    ? () => _toggle(lesson.id)
                                    : null,
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          if (_index > 0)
                            ApButton.text(
                              label: trKey('uiGuidePrevLesson'),
                              icon: ApIcons.arrowLeft,
                              onPressed: () => _go(_index - 1),
                            ),
                          if (_index + 1 < widget.lessons.length)
                            ApButton.text(
                              label: trKey('uiGuideNextLesson'),
                              icon: ApIcons.arrowRight,
                              onPressed: () => _go(_index + 1),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuideHeading extends StatelessWidget {
  const _GuideHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Semantics(header: true, child: Text(text, style: ApType.section));
}

class _EntryPaths extends StatelessWidget {
  const _EntryPaths({required this.app, required this.web});

  final String app;
  final String web;

  @override
  Widget build(BuildContext context) => ApCard.rows(
    rows: [
      ApRow(
        leading: const ApIconBadge(icon: ApIcons.smartphone),
        title: trKey('uiGuideApp'),
        subtitle: app,
      ),
      ApRow(
        leading: const ApIconBadge(icon: ApIcons.globe),
        title: trKey('uiGuideWeb'),
        subtitle: web,
      ),
    ],
  );
}
