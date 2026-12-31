// 元件圖庫：每個元件在手機、平板、窄螢幕、字級 200%、深淺色都畫一次，溢出就失敗。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:assetpilot/home_preferences.dart';
import 'package:assetpilot/ui/nav_bar.dart';
import 'package:assetpilot/ui/nav_editor.dart';
import 'package:assetpilot/ui/shell.dart';
import 'package:assetpilot/ui/ui.dart';

import 'shots.dart';

final _today = DateTime(2026, 12, 24);

Widget _tx(
  String title,
  String category,
  String parent,
  String account,
  num amount, {
  bool receipt = false,
  ApFlow flow = ApFlow.expense,
}) => ApRow(
  leading: ApCategoryBadge(name: category, parent: parent),
  title: title,
  subtitle: '$category · $account',
  amount: ApMoney.flow(amount, flow),
  note: receipt ? const Icon(ApIcons.receiptText, size: 16) : null,
  onTap: () {},
);

class _Transactions extends StatelessWidget {
  const _Transactions();

  @override
  Widget build(BuildContext context) => ApScaffold(
    title: '交易',
    actions: [
      ApIconButton(icon: ApIcons.calendarDays, label: '行事曆', onPressed: () {}),
      ApIconButton(icon: ApIcons.search, label: '搜尋', onPressed: () {}),
    ],
    body: Builder(
      builder: (context) => CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ApChip(
                    label: '12 月',
                    selected: true,
                    dropdown: true,
                    onTap: () {},
                  ),
                  ApChip(label: '帳戶', dropdown: true, onTap: () {}),
                  ApChip(label: '分類', dropdown: true, onTap: () {}),
                  ApChip(
                    label: '更多',
                    icon: ApIcons.slidersHorizontal,
                    onTap: () {},
                  ),
                ],
              ),
            ),
          ),
          ApDaySliver(
            date: _today,
            today: _today,
            expense: 306,
            rows: [
              _tx('捷運', '捷運', '交通', '行動支付', 54),
              _tx('水餃', '午餐', '餐飲', '現金回饋卡', 170, receipt: true),
              _tx('巷口早餐店', '早餐', '餐飲', '錢包', 82),
            ],
          ),
          ApDaySliver(
            date: DateTime(2026, 12, 23),
            today: _today,
            expense: 512,
            rows: [
              _tx('和風拉麵', '晚餐', '餐飲', '現金回饋卡', 390),
              _tx('薪資', '薪資', '', '薪轉戶', 68500, flow: ApFlow.income),
              _tx('轉到證券戶', '轉帳', '', '薪轉戶', 10000, flow: ApFlow.transfer),
            ],
          ),
          ApDaySliver(
            date: DateTime(2026, 12, 22),
            today: _today,
            expense: 616,
            rows: [
              _tx('好鄰居超市', '日用品', '購物', '現金回饋卡', 486, receipt: true),
              _tx('很長的店名會換到第二行而不是把金額擠掉的測試商店', '日用品', '購物', '現金回饋卡', 1234567),
              _tx('公車', '大眾運輸', '交通', '行動支付', 15),
            ],
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: ApScaffold.bottomPadding(context)),
          ),
        ],
      ),
    ),
  );
}

class _Shell extends StatefulWidget {
  const _Shell(this.page, [this.selected = 'transactions']);

  final Widget page;
  final String selected;

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  final _navigators = {
    for (final id in apSectionIds) id: GlobalKey<NavigatorState>(),
  };

  @override
  Widget build(BuildContext context) => ApShell(
    selected: widget.selected,
    pinned: const ['transactions', 'stocks'],
    navigators: _navigators,
    pageBuilder: (id) => id == widget.selected ? widget.page : const SizedBox(),
    onSelected: (_) {},
    onAdd: (_) {},
  );
}

Widget _list(String title, List<Widget> children) => ApScaffold(
  title: title,
  body: Builder(
    builder: (context) => ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        ApScaffold.bottomPadding(context),
      ),
      children: [
        for (final child in children)
          Padding(padding: const EdgeInsets.only(bottom: 14), child: child),
      ],
    ),
  ),
);

final _controls = _list('按鈕與選擇', [
  Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      ApButton(label: '記一筆', icon: ApIcons.plus, onPressed: () {}),
      ApButton.soft(label: '加入帳本', onPressed: () {}),
      ApButton.outline(label: '匯出', onPressed: () {}),
      ApButton.text(label: '取消', onPressed: () {}),
      ApButton.danger(label: '刪除', onPressed: () {}),
      ApButton.dangerSolid(label: '刪除', onPressed: () {}),
      const ApButton(label: '不能按', onPressed: null),
      ApButton(label: '處理中', busy: true, onPressed: () {}),
    ],
  ),
  ApButton(label: '存好', large: true, onPressed: () {}),
  ApSegmented<int>(
    options: const [(0, '支出'), (1, '收入'), (2, '轉帳')],
    value: 0,
    onChanged: (_) {},
  ),
  ApTabs(
    labels: const ['持股', '交易', '股利', '損益', '定期定額'],
    index: 0,
    onChanged: (_) {},
    padding: EdgeInsets.zero,
  ),
  Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      ApChip(label: '12 月', selected: true, dropdown: true, onTap: () {}),
      ApChip(label: '帳戶', dropdown: true, onTap: () {}),
      ApChip(label: '餐飲', selected: true, onRemove: () {}),
    ],
  ),
  const Row(
    children: [
      ApHideAmountsButton(),
      ApIconButton(icon: ApIcons.search, label: '搜尋', onPressed: null),
      ApIconButton(icon: ApIcons.bell, label: '待處理', badge: 3, onPressed: null),
    ],
  ),
  ApField(
    label: '店名或備註',
    hint: '例如：巷口早餐店',
    controller: TextEditingController(),
  ),
  ApField(
    label: '金額',
    error: '請輸入大於 0 的金額',
    controller: TextEditingController(text: '0'),
  ),
  ApSelect<int>(
    label: '帳戶',
    options: const [ApOption(1, '現金回饋卡', detail: '尾號 1234')],
    value: 1,
    onChanged: (_) {},
  ),
  ApSearchField(label: '搜尋交易', onChanged: (_) {}),
  ApCard.rows(
    dividerInset: 16,
    rows: [
      ApSwitchRow(
        title: '每日提醒',
        subtitle: '晚上 9 點',
        value: true,
        onChanged: (_) {},
      ),
      const ApGainColorSetting(),
    ],
  ),
]);

final _money = _list('卡片與金額', [
  const ApMoney.hero(7264),
  const ApMoney.hero(123456789012),
  const Wrap(
    spacing: 16,
    runSpacing: 8,
    children: [
      ApMoney.flow(170, ApFlow.expense),
      ApMoney.flow(68500, ApFlow.income),
      ApMoney.flow(10000, ApFlow.transfer),
      ApMoney(12.5, currency: 'USD'),
      ApChange(amount: 6543, percent: .82),
      ApChange(amount: -1200, percent: -3.81),
      ApChange(percent: 0),
      ApChange(percent: 31.06, tag: true),
      ApChange(percent: -3.81, tag: true),
    ],
  ),
  ApCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('已花 35,237'),
        const SizedBox(height: 8),
        const ApProgress(value: .78, kept: .055, today: .774),
        const SizedBox(height: 14),
        const ApProgress(value: .4),
        const SizedBox(height: 14),
        const ApProgress(value: 1.2),
      ],
    ),
  ),
  ApCard.rows(
    header: ApCardHeader(title: '最近交易', link: '全部', onLink: () {}),
    rows: [
      _tx('捷運', '捷運', '交通', '行動支付', 54),
      _tx('水餃', '午餐', '餐飲', '現金回饋卡', 170, receipt: true),
    ],
  ),
  ApTicketStack(
    header: const ApCardHeader(
      title: '接下來 7 天',
      trailing: Text('2 筆，共 14,949'),
    ),
    tickets: [
      ApTicket(
        date: DateTime(2026, 12, 25),
        title: '房租',
        subtitle: '薪轉戶',
        amount: const ApMoney.flow(12450, ApFlow.expense),
        onTap: () {},
      ),
      ApTicket(
        date: DateTime(2026, 12, 28),
        title: '現金回饋卡帳單',
        subtitle: '尾號 1234',
        amount: const ApMoney.flow(2499, ApFlow.expense),
        onTap: () {},
      ),
    ],
  ),
]);

Widget _opener(Future<void> Function(BuildContext) open) => ApScaffold(
  title: '背景',
  body: Builder(
    builder: (context) => Center(
      child: ApButton(label: '打開', onPressed: () => open(context)),
    ),
  ),
);

void main() {
  const light = Brightness.light, dark = Brightness.dark;
  final pages = {
    'tx': const _Shell(_Transactions()),
    'controls': _Shell(_controls, 'more'),
    'money': _Shell(_money, 'home'),
  };
  for (final MapEntry(key: name, value: page) in pages.entries) {
    for (final (device, brightness, scale) in [
      (Device.iphone, light, 1.0),
      (Device.iphone, dark, 1.0),
      (Device.android, light, 1.0),
      (Device.android, dark, 1.0),
      (Device.tablet, light, 1.0),
      (Device.tablet, dark, 1.0),
      (Device.narrow, light, 1.0),
      (Device.narrow, light, 2.0),
      (Device.iphone, light, 2.0),
      (Device.iphone, dark, 2.0),
      (Device.se, light, 1.0),
    ]) {
      testWidgets('$name ${device.name} ${brightness.name} $scale', (
        tester,
      ) async {
        await shoot(
          tester,
          name,
          device,
          page,
          brightness: brightness,
          textScale: scale,
        );
        if (name != 'tx') {
          await shoot(
            tester,
            '$name-2',
            device,
            page,
            brightness: brightness,
            textScale: scale,
            act: () async {
              final list = find.byType(ListView).hitTestable();
              await tester.drag(list.first, const Offset(0, -900));
              await tester.pump(const Duration(milliseconds: 100));
              await tester.pump(const Duration(seconds: 1));
              await tester.pump(const Duration(seconds: 1));
            },
          );
        }
      });
    }
  }

  Future<void> tapOpen(WidgetTester tester) async {
    await tester.tap(find.text('打開'));
    await tester.pump();
  }

  final popups = <String, Future<void> Function(BuildContext)>{
    'confirm': (c) => apConfirm(
      c,
      title: '刪除這筆交易？',
      message: '刪除後 8 秒內可以復原。',
      confirmLabel: '刪除',
      danger: true,
    ),
    'date': (c) => apPickDate(c, initial: _today, today: _today),
    'nav-editor': (c) =>
        apEditNavigation(c, MobileNavigationPreference.defaults()),
    'picker': (c) => apPickOption<int>(
      c,
      title: '選擇帳戶',
      value: 1,
      options: [
        for (final (i, name) in const ['錢包', '現金回饋卡', '薪轉戶', '證券戶'].indexed)
          ApOption(i, name, leading: const ApIconBadge(icon: ApIcons.wallet)),
      ],
    ),
    'toast-undo': (c) async => apToast(c, '已刪除「巷口早餐店」', onAction: () {}),
    'toast-error': (c) async =>
        apToast(c, '沒有存好：連不上伺服器，請再試一次', kind: ApToastKind.error),
  };
  for (final MapEntry(key: name, value: open) in popups.entries) {
    testWidgets('彈出 $name', (tester) async {
      for (final (device, brightness, scale) in [
        (Device.iphone, light, 1.0),
        (Device.android, dark, 1.0),
        (Device.tablet, light, 1.0),
        (Device.narrow, light, 2.0),
      ]) {
        await shoot(
          tester,
          name,
          device,
          _Shell(_opener(open), 'home'),
          brightness: brightness,
          textScale: scale,
          act: () => tapOpen(tester),
        );
      }
    });
  }

  testWidgets('＋的長按選單', (tester) async {
    for (final (device, brightness) in [
      (Device.iphone, light),
      (Device.android, dark),
      (Device.tablet, light),
    ]) {
      await shoot(
        tester,
        'add-menu',
        device,
        const _Shell(_Transactions()),
        brightness: brightness,
        act: () => tester.longPress(find.byType(ApAddButton)),
      );
    }
  });

  testWidgets('空白、錯誤、載入中', (tester) async {
    for (final (name, body) in [
      (
        'empty',
        ApEmptyState(
          title: '這個月還沒有交易',
          message: '記下第一筆，就會出現在這裡。',
          actionLabel: '記一筆',
          onAction: () {},
        ),
      ),
      ('error', ApErrorState(onRetry: () {})),
      (
        'loading',
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ApCard(padding: EdgeInsets.zero, child: ApSkeleton.rows()),
          ],
        ),
      ),
    ]) {
      for (final (device, brightness, scale) in [
        (Device.iphone, light, 1.0),
        (Device.android, dark, 1.0),
        (Device.narrow, light, 2.0),
      ]) {
        await shoot(
          tester,
          name,
          device,
          _Shell(ApScaffold(title: '交易', body: body)),
          brightness: brightness,
          textScale: scale,
        );
      }
    }
  });
}
