import 'package:assetpilot/ui/charts/chart_labels.dart';
import 'package:assetpilot/ui/charts/chart_scale.dart';
import 'package:assetpilot/ui/charts/chart_theme.dart';
import 'package:assetpilot/ui/charts/heatmap.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('刻度', () {
    test('股價用整齊的數字，和設計稿一樣是 1,000、1,200、1,400', () {
      final t = niceTicks(1030, 1465);
      expect(t.values, [1000, 1200, 1400]);
      expect(t.from, 1000);
      expect(t.to, greaterThan(1465));
    });

    test('每格只會是 1、2、2.5、5 乘 10 的次方', () {
      for (final span in [0.7, 3, 18, 99, 432, 8761, 45000, 987654321]) {
        for (final count in [2, 3, 4]) {
          var step = niceStep(span.toDouble(), count);
          while (step >= 10) {
            step /= 10;
          }
          while (step < 1 - 1e-9) {
            step *= 10;
          }
          expect(
            [1, 2, 2.5, 5, 10].any((m) => (step - m).abs() < 1e-6),
            isTrue,
            reason: '$span / $count → $step',
          );
        }
      }
    });

    test('從 0 開始時含負數，也標得出 0', () {
      final t = niceTicks(-18300, 33263, fromZero: true);
      expect(t.values, contains(0));
      expect(t.from, lessThanOrEqualTo(-18300));
      expect(niceTicks(300, 900, fromZero: true).from, 0);
    });

    test('縮寫後會不準的刻度，整組寫完整數字', () {
      const style = ApNumberStyle.money();
      expect(style.axisLabels([0, 12500, 25000]), ['0', '12,500', '25,000']);
      expect(style.axisLabels([0, 5000, 10000]), ['0', '5,000', '1 萬']);
    });

    test('不從 0 開始時底下不留一大截空白', () {
      final t = niceTicks(1398200, 1859344);
      expect(t.values, [1400000, 1600000, 1800000]);
      expect(t.from, greaterThan(1300000));
      expect(t.from, lessThan(1398200));
    });

    test('全部一樣、全部是 0、小數都不會壞', () {
      expect(niceTicks(500, 500).values, isNotEmpty);
      expect(niceTicks(0, 0, fromZero: true).values.first, 0);
      expect(niceTicks(0.1, 0.4).values, everyElement(isA<double>()));
      expect(
        niceTicks(0.1, 0.4).values.map((v) => '$v'.length),
        everyElement(lessThan(6)),
      );
    });
  });

  group('座標', () {
    test('月底貼齊右邊，今天在對應的比例', () {
      expect(dayToX(31, 31, 361), 361);
      expect(dayToX(24, 31, 310), 240);
    });

    test('拖曳對應到哪一天，超過今天就停在今天', () {
      const w = 310.0; // 每天 10
      expect(xToDay(0, 31, w, 24), 1);
      expect(xToDay(-50, 31, w, 24), 1);
      expect(xToDay(84, 31, w, 24), 8);
      expect(xToDay(86, 31, w, 24), 9);
      expect(xToDay(300, 31, w, 24), 24);
      expect(xToDay(300, 31, w, 31), 30);
      expect(xToDay(120, 31, w, 1), 1);
    });

    test('找最近的一點', () {
      const xs = [0.0, 10.0, 20.0, 50.0];
      expect(nearestIndex(xs, -5), 0);
      expect(nearestIndex(xs, 14), 1);
      expect(nearestIndex(xs, 16), 2);
      expect(nearestIndex(xs, 36), 3);
      expect(nearestIndex(xs, 99), 3);
      expect(nearestIndex([], 3), isNull);
    });

    test('曲線通過每一點，中間不會超過真實數字', () {
      final curve = ApCurve(const [
        Offset(0, 100),
        Offset(10, 60),
        Offset(20, 60),
        Offset(30, 5),
        Offset(40, 0),
      ]);
      for (final p in curve.points) {
        expect(curve.yAt(p.dx), closeTo(p.dy, 1e-6));
      }
      for (var x = 10.0; x <= 20; x++) {
        expect(curve.yAt(x), closeTo(60, 1e-6));
      }
      var last = 101.0;
      for (var x = 0.0; x <= 40; x += 0.5) {
        final y = curve.yAt(x);
        expect(y, lessThanOrEqualTo(last + 1e-6));
        last = y;
      }
      expect(ApCurve(const []).toPath().computeMetrics(), isEmpty);
    });
  });

  group('缺資料', () {
    test('線在缺的地方斷開，前後都缺的留單獨一點', () {
      const a = Offset(0, 1), b = Offset(1, 1), c = Offset(3, 1);
      expect(splitGaps([a, b, null, c, null]), [
        [a, b],
        [c],
      ]);
      expect(splitGaps([null, null]), isEmpty);
    });

    test('抽樣保留最高、最低、頭尾和缺口', () {
      final values = <num?>[for (var i = 0; i < 3000; i++) i % 7];
      values[1234] = 999;
      values[2001] = -999;
      values[777] = null;
      final kept = thinIndexes(values);
      expect(kept.length, lessThan(560));
      expect(kept, containsAll([0, 777, 1234, 2001, 2999]));
      expect(thinIndexes(const [1, 2, null]), [0, 1, 2]);
    });
  });

  group('熱力圖', () {
    test('只拿有花錢的日子排名，房租那天不會讓其他日子變白', () {
      final levels = heatLevels([18185, 342, 0, 1215, 268, 2640]);
      expect(levels, [4, 1, null, 2, 0, 3]);
    });

    test('金額相同就同一級，全部沒花錢就沒有級數', () {
      expect(heatLevels([50, 50, 50]), [2, 2, 2], reason: '每天都一樣就放中間');
      expect(heatLevels([0, null, -20]), [null, null, null]);
      expect(heatLevels([]), isEmpty);
    });

    test('格子和日期互相對得上', () {
      // 2026/12/1 是週二，前面空一格
      final grid = ApMonthGrid(2026, 12, 361, 44);
      expect(grid.lead, 1);
      expect(grid.rows, 5);
      for (var d = 1; d <= 31; d++) {
        expect(grid.dayAt(grid.rect(d).center), d);
      }
      expect(grid.dayAt(const Offset(5, 5)), isNull);
      expect(grid.dayAt(Offset(360, grid.height - 2)), isNull);
      expect(ApMonthGrid(2026, 2, 300, 44).days, 28);
    });
  });

  group('日期刻度', () {
    test('一年內每季一個', () {
      final t = dateTicks(DateTime(2026, 1, 1), DateTime(2026, 12, 24), 4);
      expect(t.map((e) => e.label), ['3月', '6月', '9月', '12月']);
    });
    test('跨年標出年份', () {
      final t = dateTicks(DateTime(2024, 6, 20), DateTime(2026, 12, 6), 5);
      expect(t.map((e) => e.label), containsAll(['2025', '2026']));
    });
    test('一個月內從最後一天往回數', () {
      final t = dateTicks(DateTime(2026, 12, 1), DateTime(2026, 12, 24), 4);
      expect(t.last.label, '12/24');
      expect(t.length, lessThanOrEqualTo(4));
      expect(dateTicks(DateTime(2026), DateTime(2026), 4), hasLength(1));
    });
  });

  group('標籤排位', () {
    TextPainter text(String s) =>
        chartLabel(s, const TextStyle(fontSize: 10), TextScaler.noScaling);

    test('照重要性放，不會互相重疊，放不下就省略', () {
      final p = text('一二三四');
      final placed = placeLabels([
        ApLabelRequest('a', p, const [Offset(0, 0)]),
        ApLabelRequest('b', p, const [Offset(5, 2), Offset(0, 30)]),
        ApLabelRequest('c', p, const [Offset(2, 2)]),
      ], bounds: const Rect.fromLTWH(0, 0, 100, 60));
      expect(placed.map((l) => l.id), ['a', 'b']);
      expect(placed[1].offset, const Offset(0, 30));
    });

    test('避開線，只有允許的線可以壓；同一組只放一個', () {
      final p = text('今天');
      const line = {
        'prev': [Offset(5, 5)],
        'main': [Offset(5, 35)],
      };
      final placed = placeLabels(
        [
          ApLabelRequest('x', p, const [Offset(0, 30)], group: 'g'),
          ApLabelRequest(
            'y',
            p,
            const [Offset(0, 0)],
            group: 'g',
            ignore: const {'prev'},
          ),
          ApLabelRequest('z', p, const [Offset(60, 0)], group: 'g'),
        ],
        bounds: const Rect.fromLTWH(0, 0, 100, 60),
        lines: line,
      );
      expect(placed.map((l) => l.id), ['y']);
    });
  });
}
