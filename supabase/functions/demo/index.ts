// Създателят създава/обновява примерния храм: 5 измислени свещеници и
// данни около днешната дата. Паролата на примерните профили я дава
// създателят (само първия път или когато иска да я смени).
import { createClient } from "npm:@supabase/supabase-js@2";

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
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

// Измислени хора – никой истински.
const PEOPLE = [
  { username: "primer_nikolay", full_name: "Николай Петров", rank: "archpriest", phone: "0888 100 201" },
  { username: "primer_georgi", full_name: "Георги Иванов", rank: "priest", phone: "0888 100 202" },
  { username: "primer_stefan", full_name: "Стефан Димитров", rank: "priest", phone: "0888 100 203" },
  { username: "primer_mihail", full_name: "Михаил Стоянов", rank: "priest", phone: "0888 100 204" },
  { username: "primer_petar", full_name: "Петър Атанасов", rank: "hieromonk", phone: "0888 100 205" },
];

serveCors(async (req) => {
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

  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: who } = await admin.auth.getUser(jwt);
  const caller = who?.user;
  if (!caller) return json(401, { error: "not_authenticated" });
  const { data: creator } = await admin.from("app_creators").select("user_id").eq("user_id", caller.id).maybeSingle();
  if (!creator) return json(403, { error: "forbidden" });

  let password = "";
  try {
    const b = await req.json();
    password = String(b.password ?? "");
  } catch {
    // без тяло – само обновяване на данните
  }
  if (password && password.length < 8) return json(400, { error: "weak_password" });

  const ids: string[] = [];
  for (const p of PEOPLE) {
    const { data: prof } = await admin.from("profiles").select("id").eq("username", p.username).maybeSingle();
    let id = prof?.id as string | undefined;
    if (!id) {
      if (!password) return json(400, { error: "password_needed" });
      const { data, error } = await admin.auth.admin.createUser({
        email: `${p.username}@example.com`,
        password,
        email_confirm: true,
        user_metadata: { username: p.username, full_name: p.full_name },
      });
      if (error || !data?.user) return json(500, { error: "create_failed", detail: error?.message });
      id = data.user.id;
    } else if (password) {
      await admin.auth.admin.updateUserById(id, { password });
    }
    await admin.from("profiles").update({ full_name: p.full_name, rank: p.rank, phone: p.phone }).eq("id", id);
    ids.push(id);
  }

  let { data: church } = await admin.from("churches").select("id").eq("is_demo", true).maybeSingle();
  if (!church) {
    const code = "PR" + crypto.randomUUID().replace(/-/g, "").slice(0, 6).toUpperCase();
    const { data, error } = await admin.from("churches").insert({
      name: "Храм „Св. Николай Чудотворец“ (пример)",
      settlement: "Примерно",
      municipality: "Примерна",
      join_code: code,
      created_by: ids[0],
      is_demo: true,
    }).select("id").single();
    if (error || !data) return json(500, { error: "church_failed", detail: error?.message });
    church = data;
  }
  const { error } = await admin.rpc("demo_seed", { p_church: church.id, p_users: ids });
  if (error) return json(500, { error: "seed_failed", detail: error.message });
  return json(200, { church_id: church.id, usernames: PEOPLE.map((p) => p.username) });
});
