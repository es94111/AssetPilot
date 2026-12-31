import 'package:material_ui/material_ui.dart';

import '../../api_client.dart';
import '../../l10n.dart';
import '../../ui/ui.dart';
import '../entry/guide_player.dart';
import '../entry/guide_stage.dart';
import '../plan/plan_amount.dart';
import '../settings/settings_parts.dart' show bigText;
import 'home_actions.dart';
import 'home_data.dart';
import 'home_start.dart';
import 'home_start_save.dart';

/// 首頁最上面的引導卡：記第一筆、起步清單、都做完了、好久不見。一次只有一張，放在頁面裡，
/// 不蓋住畫面。樣子和網頁的 `StartCard.tsx` 相同。
///
/// 做完沒有由帳本的資料決定，所以中斷了可以接著做，換手機也一樣。
class HomeStartCard extends StatefulWidget {
  const HomeStartCard({
    super.key,
    required this.data,
    required this.start,
    required this.hidden,
    required this.actions,
  });

  final HomeData data;
  final HomeStart start;

  /// 隱藏金額。
  final bool hidden;
  final HomeActions actions;

  @override
  State<HomeStartCard> createState() => _HomeStartCardState();
}

class _HomeStartCardState extends State<HomeStartCard> {
  /// 上一次看到的樣子，才知道剛做完哪一件。換人登入就不算。
  static ({int login, HomeStart start})? _seen;

  /// 這次打開 App 已經演過的卡片。空帳本的首頁會看好幾次，不必每次都演。
  static final _played = <String>{};

  late String _film;

  /// 不演，直接停在最後。
  late bool _still;

  /// 演之前的總資產。
  late num _worth = widget.data.worth.total;
  Future<GuideTimeline>? _timeline;

  /// 存好了，首頁還在重新讀取的那幾件。
  final _saved = <StartStep>{};

  /// 使用者自己打開的那一件，沒有動過就打開下一件。[_closed] 是全部收起來了。
  StartStep? _picked;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void didUpdateWidget(HomeStartCard old) {
    super.didUpdateWidget(old);
    if (old.start.version == widget.start.version) return;
    _worth = old.data.worth.total;
    _saved.removeAll(widget.start.done);
    _look();
  }

  void _look() {
    final start = widget.start, login = ApiClient.instance.loginCount;
    final seen = _seen;
    final just = justDone(seen?.login == login ? seen!.start : null, start);
    _film = start.kind == StartKind.list && just != null
        ? just
        : restingFilm(start);
    final once = '$login:$_film';
    final first = start.kind != StartKind.list && !_played.contains(once);
    _still = just == null && !first;
    _played.add(once);
    _seen = (login: login, start: start);
    _timeline = GuideTimeline.load(filmAsset(_film, start));
  }

  String _say(num value) => widget.hidden ? hiddenAmount : formatMoney(value);

  /// 小圖裡的字都是使用者自己的，不是示範。
  Map<String, String> get _values {
    final HomeStartCard(:data, :start) = widget;
    return switch (_film) {
      recordedFilm => switch (_still ? null : data.recent.firstOrNull) {
        final first? => {
          'name': _nameOf(first),
          'amount': _say(
            first.txn.type == 'income' ? first.txn.amount : -first.txn.amount,
          ),
        },
        null => {'name': trKey('uiStartNext'), 'amount': ''},
      },
      'budget' => {'was': _say(data.net), 'now': _say(data.budget?.left ?? 0)},
      'balance' => {'was': _say(_worth), 'now': _say(data.worth.total)},
      'back' => {'then': _day(start.lastDate!, data.today)},
      _ => const {},
    };
  }

  static String _nameOf(HomeTxn row) => row.txn.note.isNotEmpty
      ? row.txn.note
      : row.txn.catName ?? trKey('uiStartRecord');

  static String _day(DateTime date, DateTime today) => trKey(
    date.year == today.year ? 'uiStartDay' : 'uiStartDayOfYear',
    {'year': date.year, 'month': date.month, 'day': date.day},
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 640 && !bigText(context);
      final body = switch (widget.start.kind) {
        StartKind.start => _first(),
        StartKind.list => _list(),
        StartKind.done => _done(),
        StartKind.back => _back(),
      };
      return ApCard(
        padding: wide ? const EdgeInsets.all(20) : EdgeInsets.zero,
        child: wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 344, child: _art(ApCorner.control)),
                  const SizedBox(width: 24),
                  Expanded(child: body),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _art(0),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                    child: body,
                  ),
                ],
              ),
      );
    },
  );

  Widget _art(double corner) => FutureBuilder(
    key: ValueKey(widget.start.version),
    future: _timeline,
    builder: (context, film) => film.hasData
        ? GuideCardArt(
            timeline: film.data!,
            values: _values,
            still: _still,
            corner: corner,
          )
        : const AspectRatio(aspectRatio: 320 / 124),
  );

  Widget _words(String title, [String? text]) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(header: true, child: Text(title, style: ApType.section)),
      if (text != null)
        Text(text, style: ApType.body.copyWith(color: context.ap.text2)),
    ],
  );

  Widget _buttons(List<Widget> buttons) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: buttons,
    ),
  );

  Widget _first() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _words(trKey('uiHomeWelcomeTitle'), trKey('uiStartBody')),
      _buttons([
        ApButton(
          label: trKey('uiHomeWelcomeAdd'),
          onPressed: widget.actions.addTransaction,
        ),
        ApButton.outline(
          label: trKey('uiHomeWelcomeImport'),
          onPressed: widget.actions.openImport,
        ),
        ApButton.text(
          label: trKey('uiGuideTitle'),
          icon: ApIcons.bookOpen,
          onPressed: widget.actions.openGuide,
        ),
      ]),
    ],
  );

  Widget _done() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _words(trKey('uiStartAllDone'), trKey('uiStartAllDoneHint')),
      _buttons([
        ApButton.outline(label: trKey('uiStartOk'), onPressed: _putAway),
      ]),
    ],
  );

  Widget _back() {
    final last = widget.start.lastDate!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _headed(
          _words(
            trKey('uiStartBack', {'date': _day(last, widget.data.today)}),
            trKey('uiStartBackBody'),
          ),
          ApIconButton(
            icon: ApIcons.x,
            label: trKey('commonClose'),
            color: context.ap.text2,
            onPressed: _putAway,
          ),
        ),
        _buttons([
          ApButton(
            label: trKey('uiStartToday'),
            onPressed: widget.actions.addTransaction,
          ),
          ApButton.outline(
            label: trKey('uiStartMissed'),
            onPressed: widget.actions.openImport,
          ),
          ApButton.text(
            label: trKey('uiStartLast'),
            onPressed: () => widget.actions.showMonth(last),
          ),
        ]),
      ],
    );
  }

  /// 右上角的按鈕往外推一點，看起來才和卡片的邊對齊，文字也不會被擠低。
  Widget _headed(Widget words, Widget button) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: words),
      Transform.translate(offset: const Offset(12, -12), child: button),
    ],
  );

  void _putAway() => widget.actions.putAwayStart(widget.start);

  // ── 起步清單 ──────────────────────────────────────────────

  bool _isDone(StartStep step) =>
      widget.start.done.contains(step) || _saved.contains(step);

  Widget _list() {
    final data = widget.data;
    final left = StartStep.values.where((step) => !_isDone(step)).toList();
    final picked = _picked;
    final open = _closed
        ? null
        : picked != null && !_isDone(picked)
        ? picked
        : left.firstOrNull;
    final result = {
      if (data.budget case final budget?)
        StartStep.budget: trKey('uiStartBudgetDone', {
          'month': data.month.month,
          'amount': _say(budget.left),
        }),
      if (widget.start.done.contains(StartStep.balance))
        StartStep.balance: trKey('uiStartBalanceDone', {
          'amount': _say(data.worth.total),
        }),
    };
    final line = Divider(height: 1, color: context.ap.line, indent: 36);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _headed(
          Semantics(
            container: true,
            liveRegion: true,
            child: _words(
              trKey('uiStartTitle'),
              left.length == 3
                  ? trKey('uiStartWhy')
                  : left.isEmpty
                  ? null
                  : trKey('uiStartLeft', {'count': left.length}),
            ),
          ),
          ApButton.text(label: trKey('uiStartHide'), onPressed: _putAway),
        ),
        _DoneRow(trKey('uiStartRecord')),
        for (final step in StartStep.values) ...[
          line,
          if (_isDone(step))
            _DoneRow(_title(step), result[step])
          else
            _TodoRow(
              title: _title(step),
              open: step == open,
              onTap: () => setState(() {
                _closed = step == open;
                _picked = _closed ? null : step;
              }),
              child: _help(step),
            ),
        ],
      ],
    );
  }

  static String _title(StartStep step) => trKey(switch (step) {
    StartStep.budget => 'uiStartBudget',
    StartStep.balance => 'uiStartBalance',
    StartStep.recurring => 'uiStartRecurring',
  });

  bool get _monthEnds =>
      budgetMonths(widget.data.month, widget.data.daysLeft).length > 1;

  String _hint(StartStep step) => trKey(switch (step) {
    StartStep.budget => _monthEnds ? 'uiStartBudgetBoth' : 'uiStartBudgetHint',
    StartStep.balance => 'uiStartBalanceHint',
    StartStep.recurring => 'uiStartRecurringHint',
  });

  Widget _help(StartStep step) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(_hint(step), style: ApType.body.copyWith(color: context.ap.text2)),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          if (step == StartStep.recurring)
            ApButton.outline(
              label: trKey('uiRecurringAdd'),
              onPressed: widget.actions.openRecurring,
            )
          else
            ApButton.outline(
              label: trKey('uiAppStartFill'),
              onPressed: () => _fill(step),
            ),
          if (step == StartStep.balance)
            ApButton.text(
              label: trKey('uiStartBalanceMore'),
              icon: ApIcons.plus,
              onPressed: widget.actions.addAccount,
            ),
        ],
      ),
    ],
  );

  /// 只填一個數字。存好以後首頁會自己更新，下一件接著打開。
  Future<void> _fill(StartStep step) async {
    final saver = StartSaver(), data = widget.data;
    final amount = await pickAmount(
      context,
      title: _title(step),
      note: _hint(step),
      saveLabel: trKey('uiPlanSave'),
      onSave: (value) => step == StartStep.budget
          ? saver.budget(data, value)
          : saver.balance(value),
    );
    if (amount == null || !mounted) return;
    setState(() {
      _saved.add(step);
      _picked = null;
      _closed = false;
    });
  }
}

class _DoneRow extends StatelessWidget {
  const _DoneRow(this.title, [this.result]);

  final String title;
  final String? result;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Semantics(
      container: true,
      label: trKey('uiStartFinished'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: p.text,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: 24,
                  child: Icon(ApIcons.check, size: 15, color: p.surface),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: ApType.row.copyWith(color: p.text2)),
                    if (result case final result?)
                      Text(result, style: ApType.sub.copyWith(color: p.text2)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TodoRow extends StatelessWidget {
  const _TodoRow({
    required this.title,
    required this.open,
    required this.onTap,
    required this.child,
  });

  final String title;
  final bool open;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.ap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            button: true,
            expanded: open,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(ApCorner.tag),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: p.lineStrong, width: 2),
                          ),
                          child: const SizedBox.square(dimension: 24),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Text(title, style: ApType.row)),
                        const SizedBox(width: 8),
                        AnimatedRotation(
                          turns: open ? .5 : 0,
                          duration: apTime(context, ApTime.expand),
                          child: Icon(
                            ApIcons.chevronDown,
                            size: 20,
                            color: p.text2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        ApExpand(
          open: open,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(36, 0, 0, 12),
            child: child,
          ),
        ),
      ],
    );
  }
}
