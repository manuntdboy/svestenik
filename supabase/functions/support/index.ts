// Нова парола по еднократна връзка от „Поддръжка“.
// Човекът отваря връзката (…/nova-parola/?t=…) и сам избира парола –
// създателят не я вижда. Ключът важи 24 часа и само веднъж.
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

async function sha256(s: string): Promise<string> {
  const b = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });
  const url = Deno.env.get("SUPABASE_URL")!;
  let secret = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!secret) {
    try {
      secret = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default ?? "";
    } catch {
      secret = "";
    }
  }
  if (!secret) return json(500, { error: "server_config" });
  const admin = createClient(url, secret, { auth: { persistSession: false, autoRefreshToken: false } });

  let body: Record<string, unknown> = {};
  try {
    body = await req.json();
  } catch {
    return json(400, { error: "bad_request" });
  }
  const action = String(body.action ?? "");
  const token = String(body.token ?? "");
  if (!/^[0-9a-f]{48}$/.test(token)) return json(400, { error: "bad_token" });
  const hash = await sha256(token);
  const { data: t } = await admin.from("support_tokens").select("*").eq("token_hash", hash).maybeSingle();
  if (!t || t.used_at || new Date(t.expires_at).getTime() < Date.now()) return json(410, { error: "expired" });
  const { data: p } = await admin.from("profiles").select("full_name, username").eq("id", t.user_id).maybeSingle();
  if (!p) return json(410, { error: "expired" });

  if (action === "check") return json(200, { name: p.full_name, username: p.username });

  if (action === "set_password") {
    const password = String(body.password ?? "");
    if (password.length < 6 || password.length > 72) return json(400, { error: "weak_password" });
    // Първо се отбелязва като използван – вторият опит със същата връзка не минава.
    const { data: used } = await admin.from("support_tokens").update({ used_at: new Date().toISOString() })
      .eq("token_hash", hash).is("used_at", null).select("user_id");
    if (!used || used.length === 0) return json(410, { error: "expired" });
    const { error } = await admin.auth.admin.updateUserById(t.user_id, { password });
    if (error) return json(500, { error: "update_failed" });
    await admin.from("login_attempts").delete().eq("username", p.username);
    await admin.from("support_log").insert({ by_user: t.created_by, target: t.user_id, action: "Сам избра нова парола" });
    return json(200, { ok: true, username: p.username });
  }
  return json(400, { error: "bad_request" });
});
