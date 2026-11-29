import LoginClient from "./LoginClient";
import { getWebLoginConfig } from "@/lib/webLoginConfig";

export default function LoginPage() {
  return <LoginClient config={getWebLoginConfig()} />;
}
