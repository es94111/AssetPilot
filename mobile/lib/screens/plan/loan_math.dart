import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

/// 貸款的一期。
@immutable
class LoanPayment {
  const LoanPayment(
    this.period,
    this.payment,
    this.principal,
    this.interest,
    this.balance,
  );

  final int period;
  final num payment, principal, interest, balance;
}

/// 本息平均攤還表，算法和伺服器的 `accounts/plan.go`、網頁的 `lib/savingsGoal.ts`
/// 相同：每期先以餘額計息，四捨五入到分，最後一期付清剩下的。
@immutable
class LoanSchedule {
  const LoanSchedule(this.monthly, this.payments, this.total, this.interest);

  final num monthly, total, interest;
  final List<LoanPayment> payments;

  static const maxPeriods = 600;
  static const maxAmount = 1000000000;

  /// 湊不出每期一樣的金額時是 null，和伺服器拒絕的條件相同。
  static LoanSchedule? of({
    required num principal,
    required num annualRate,
    required int periods,
  }) {
    if (principal <= 0 ||
        principal > maxAmount ||
        annualRate < 0 ||
        annualRate > 100 ||
        periods < 1 ||
        periods > maxPeriods) {
      return null;
    }
    var balance = (principal * 100).round();
    final rate = _RatePart(annualRate);
    final int monthly;
    if (rate.zero) {
      monthly = (balance / periods).round();
    } else {
      final step = annualRate / 1200;
      final growth = math.pow(1 + step, periods);
      monthly = (balance * step * growth / (growth - 1)).round();
    }
    if (monthly <= rate.interest(balance)) return null;
    final payments = <LoanPayment>[];
    var total = 0, totalInterest = 0;
    for (var period = 1; period <= periods; period++) {
      if (balance <= 0) return null; // 還沒到最後一期就先還完了
      final interest = rate.interest(balance);
      final part = period == periods || monthly - interest >= balance
          ? balance
          : monthly - interest;
      balance -= part;
      total += part + interest;
      totalInterest += interest;
      payments.add(
        LoanPayment(
          period,
          (part + interest) / 100,
          part / 100,
          interest / 100,
          balance / 100,
        ),
      );
    }
    final last = (payments.last.payment * 100).round();
    if (last - monthly > periods) return null;
    return LoanSchedule(
      monthly / 100,
      payments,
      total / 100,
      totalInterest / 100,
    );
  }
}

/// 每個月多還一些，會提早幾個月、少付多少利息。
({int months, num interest})? payFaster({
  required num balance,
  required num annualRate,
  required num monthly,
  required num extra,
  required int periodsLeft,
}) {
  if (balance <= 0 || extra <= 0 || periodsLeft <= 0) return null;
  final rate = _RatePart(annualRate);
  final pay = (monthly * 100).round();
  ({int months, int interest}) run(int amount) {
    var left = (balance * 100).round();
    var months = 0, interest = 0;
    while (left > 0 && months < periodsLeft) {
      final part = rate.interest(left);
      interest += part;
      months++;
      left = months == periodsLeft ? 0 : math.max(0, left + part - amount);
    }
    return (months: months, interest: interest);
  }

  final before = run(pay), after = run(pay + (extra * 100).round());
  return (
    months: before.months - after.months,
    interest: (before.interest - after.interest) / 100,
  );
}

/// 用整數算利息：利率到小數四位，金額到分，不會有浮點誤差。
class _RatePart {
  _RatePart(num annualRate) : _tenThousandths = (annualRate * 10000).round();

  final int _tenThousandths;
  static const _divisor = 1200 * 10000;

  bool get zero => _tenThousandths == 0;

  int interest(int cents) =>
      (cents * _tenThousandths * 2 + _divisor) ~/ (_divisor * 2);
}

// ── 目標 ─────────────────────────────────────────────────────

const daysPerMonth = 365.25 / 12;

/// 還差 [remaining]、還有 [days] 天，每個月要存多少。往上取才存得到。
int monthlyNeeded(num remaining, int days) => remaining <= 0
    ? 0
    // 不到一個月就是全部。
    : (remaining / math.max(1, days / daysPerMonth)).ceil();

/// 每個月存 [monthly]，還要幾個月；存不到或要 50 年以上時是 null。
int? monthsToReach(num remaining, num monthly) {
  if (remaining <= 0) return 0;
  if (monthly <= 0) return null;
  final months = remaining / monthly - 1e-9;
  return months > 600 ? null : months.ceil();
}
