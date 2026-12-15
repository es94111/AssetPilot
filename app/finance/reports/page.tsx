import AppLayout from "@/components/layout/AppLayout";
import ReportsClient from "@/components/features/reports/ReportsClient";
import { requireServerAuth } from "@/lib/serverAuth";
import { cookies } from "next/headers";
import { queryOne } from "@/lib/db";
import { isValidIanaTimezone } from "@/lib/userTime";
import { todayInTimezone } from "@/lib/savingsGoal";

export default async function ReportsPage() {
  const user = await requireServerAuth();
  // 與 applyLedgerContext 相同：共用帳本以帳本時區為準（未設定時為 Asia/Taipei），否則用使用者時區，
  // 讓熱力圖的「今天」和伺服器彙總報表的日期一致，不受瀏覽器時區影響。
  const cookieStore = await cookies();
  const activeLedgerId = cookieStore.get("activeLedgerId")?.value || "";
  const activeLedger = activeLedgerId
    ? queryOne(
      `SELECT l.timezone, l.is_shared FROM financial_ledgers l
       JOIN ledger_members m ON m.ledger_id = l.id AND m.user_id = ?
       WHERE l.id = ?`,
      [user.id, activeLedgerId],
    )
    : null;
  const selectedTimezone = Number(activeLedger?.is_shared) === 1
    ? String(activeLedger?.timezone || "Asia/Taipei")
    : String(user.timezone || "Asia/Taipei");
  const userTimezone = isValidIanaTimezone(selectedTimezone) ? selectedTimezone : "Asia/Taipei";
  return (
    <AppLayout user={user}>
      <ReportsClient userTimezone={userTimezone} initialToday={todayInTimezone(userTimezone)} />
    </AppLayout>
  );
}
