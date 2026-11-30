import { connection } from "next/server";
import LoginClient from "./LoginClient";
import { getWebLoginConfig } from "@/lib/webLoginConfig";

export default async function LoginPage() {
  // 自架 Docker 容器啟動時才會收到 Google 與 Turnstile 設定。
  await connection();
  return <LoginClient config={getWebLoginConfig()} />;
}
