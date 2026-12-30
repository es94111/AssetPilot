import type { Metadata } from "next";
import LoginClient from "./LoginClient";

// returnTo 可能帶著邀請的權杖，不要跟著 Referer 留在代理伺服器的紀錄裡。
// 不能用 no-referrer：這一頁要靠來源分辨是不是站內轉過來的。
export const metadata: Metadata = { referrer: "strict-origin" };

export default function LoginPage() {
  return <LoginClient />;
}
