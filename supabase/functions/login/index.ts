// Вход с потребителско име и парола.
// Намира имейла по потребителското име на сървъра (така имейлите не се
// показват на никого), влиза и връща сесията на приложението.
import { createClient } from "npm:@supabase/supabase-js@2";

// Уеб версията (браузър) праща заявки от друг адрес – разрешаваме ги (CORS).
const CORS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
function serveCors(h: (req: Request) => Promise<Response> | Response) {
  Deno.serve(async (req) => {
    if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
    const r = await h(req);
    const hd = new Headers(r.headers);
    for (const [k, v] of Object.entries(CORS)) hd.set(k, v);
    return new Response(r.body, { status: r.status, headers: hd });
  });
}


const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

const WRONG = { error: "wrong_credentials" };

serveCors(async (req) => {
  if (req.method !== "POST") return json(405, { error: "method_not_allowed" });

  let username = "";
  let password = "";
  try {
    const body = await req.json();
    username = String(body.username ?? "").trim().toLowerCase();
    password = String(body.password ?? "");
  } catch {
    return json(400, { error: "bad_request" });
  }
  if (!username || !password) return json(400, { error: "bad_request" });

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

  const admin = createClient(url, secret, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // Твърде много грешни опита за това име през последните 15 минути?
  const since = new Date(Date.now() - 15 * 60 * 1000).toISOString();
  const { count: fails } = await admin
    .from("login_attempts")
    .select("*", { count: "exact", head: true })
    .eq("username", username)
    .gte("at", since);
  if ((fails ?? 0) >= 5) return json(429, { error: "too_many_attempts" });
  const failed = async () => {
    await admin.from("login_attempts").insert({ username });
    // Старите опити не трябват.
    await admin.from("login_attempts").delete().lt("at", new Date(Date.now() - 24 * 3600 * 1000).toISOString());
  };

  const { data: profile } = await admin
    .from("profiles")
    .select("id")
    .eq("username", username)
    .maybeSingle();
  if (!profile) {
    await failed();
    return json(401, WRONG);
  }

  const { data: userData, error: userErr } = await admin.auth.admin.getUserById(profile.id);
  const email = userData?.user?.email;
  if (userErr || !email) return json(401, WRONG);

  const { data, error } = await admin.auth.signInWithPassword({ email, password });
  if (error || !data.session) {
    if (error?.message?.toLowerCase().includes("not confirmed")) {
      return json(401, { error: "email_not_confirmed" });
    }
    if (error?.message?.toLowerCase().includes("banned")) {
      return json(401, { error: "suspended" });
    }
    await failed();
    return json(401, WRONG);
  }
  // Успешен вход – броенето започва отначало.
  await admin.from("login_attempts").delete().eq("username", username);

  return json(200, {
    access_token: data.session.access_token,
    refresh_token: data.session.refresh_token,
  });
});
