import AppLayout from "@/components/layout/AppLayout";
import ReportsClient from "@/components/features/reports/ReportsClient";
import { requireServerAuth } from "@/lib/serverAuth";
import { cookies } from "next/headers";
import { ledgerTimezoneForUser, lookupMemberLedger } from "@/lib/ledgerContext";
import { isValidIanaTimezone } from "@/lib/userTime";
import { todayInTimezone } from "@/lib/savingsGoal";

export default async function ReportsPage() {
  const user = await requireServerAuth();
  // 與 applyLedgerContext 相同：共用帳本以帳本時區為準（未設定時為 Asia/Taipei），否則用使用者時區，
  // 讓熱力圖的「今天」和伺服器彙總報表的日期一致，不受瀏覽器時區影響。
  const cookieStore = await cookies();
  const activeLedgerId = cookieStore.get("activeLedgerId")?.value || "";
  const activeLedger = activeLedgerId ? lookupMemberLedger(user.id, activeLedgerId) : null;
  const selectedTimezone = ledgerTimezoneForUser(activeLedger, user.timezone);
  const userTimezone = isValidIanaTimezone(selectedTimezone) ? selectedTimezone : "Asia/Taipei";
  return (
    <AppLayout user={user}>
      <ReportsClient key={activeLedgerId} userTimezone={userTimezone} initialToday={todayInTimezone(userTimezone)} />
    </AppLayout>
  );
}
