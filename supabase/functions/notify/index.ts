// Push известие до свещеника, за когото колега е записал (или променил) събитие.
// Извиква се от приложението след запис. Проверява, че извикващият е записал
// събитието, и праща известие през Firebase Cloud Messaging (HTTP v1).
//
// Нужна тайна в Supabase (Edge Functions → Secrets): FCM_SERVICE_ACCOUNT –
// целият JSON ключ на service account с роля „Firebase Cloud Messaging API Admin“.
import { createClient } from "npm:@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "npm:jose@5";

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


// Сан пред името – същото правило като в приложението (models.dart withRank).
const RANKS: Record<string, string> = {
  deacon: "Дякон", hierodeacon: "Йеродякон", protodeacon: "Протодякон", archdeacon: "Архидякон",
  priest: "Иерей", hieromonk: "Йеромонах", archpriest: "Протойерей", stavrophor: "Свещеноиконом",
  archimandrite: "Архимандрит", bishop: "Епископ",
};
const TITLE_WORDS = new Set(["о.", "о", "отец", "свещеник", "иерей", "йерей", "протойерей", "протоиерей",
  "дякон", "протодякон", "свещеноиконом", "ставрофор", "йеродякон", "иеродякон",
  "архидякон", "йеромонах", "иеромонах", "архимандрит", "епископ", "владика"]);
function withRank(rank: string | null | undefined, name: string): string {
  const label = rank ? RANKS[rank] : undefined;
  if (!label) return name;
  let words = name.trim().split(/\s+/).filter((w) => w);
  while (words.length) {
    const w = words[0].toLowerCase();
    if (TITLE_WORDS.has(w)) words = words.slice(1);
    else if (w.startsWith("о.") && w.length > 2) words = [words[0].slice(2), ...words.slice(1)];
    else break;
  }
  return words.length ? `${label} ${words.join(" ")}` : label;
}


const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

const KIND: Record<string, string> = {
  krashtene: "Кръщене",
  venchavka: "Венчавка",
  pogrebenie: "Погребение",
  panihida: "Панихида",
  vodosvet: "Водосвет",
  sluzhba: "Служба",
  arhiereyska: "Архиерейска Литургия",
  izpoved: "Изповед",
  maslosvet: "Маслосвет",
  kurban: "Курбан",
  drugo: "Друго",
};

type ServiceAccount = { client_email: string; private_key: string; project_id: string; token_uri?: string };

let cachedToken: { value: string; expires: number } | null = null;

async function fcmAccessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.expires > now + 60) return cachedToken.value;
  const tokenUri = sa.token_uri ?? "https://oauth2.googleapis.com/token";
  const key = await importPKCS8(sa.private_key, "RS256");
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(sa.client_email)
    .setSubject(sa.client_email)
    .setAudience(tokenUri)
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);
  const res = await fetch(tokenUri, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!res.ok) throw new Error(`token ${res.status}: ${await res.text()}`);
  const data = await res.json();
  cachedToken = { value: data.access_token, expires: now + (data.expires_in ?? 3600) };
  return cachedToken.value;
}

declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void } | undefined;

// Праща до всички устройства; изтритите/сменени токени се чистят.
// deno-lint-ignore no-explicit-any
async function pushTo(admin: any, sa: ServiceAccount, tokens: { token: string }[], title: string, text: string,
  data: Record<string, string>, androidNote: Record<string, string>) {
  const access = await fcmAccessToken(sa);
  let sent = 0;
  let stale = 0; // стари/изтрити телефони – чистят се сами, не са грешка
  const fcmErrors: number[] = [];
  for (const { token } of tokens) {
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: "POST",
      headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: {
          token,
          notification: { title, body: text },
          data,
          android: { priority: "high", notification: androidNote },
          // Браузър (компютър, iPhone): иконата и сайтът при натискане.
          webpush: {
            notification: { icon: "https://manuntdboy.github.io/svestenik/icons/Icon-192.png" },
            fcm_options: { link: "https://manuntdboy.github.io/svestenik/" },
          },
        },
      }),
    });
    const mark = (ok: boolean, e: string | null) =>
      admin.from("device_tokens").update({ last_push_at: new Date().toISOString(), last_push_ok: ok, last_push_error: e })
        .eq("token", token).then(() => {}, () => {});
    if (res.ok) {
      sent++;
      await mark(true, null);
    } else {
      const text = await res.text();
      await mark(false, `${res.status}`);
      // Изтрит или сменен токен – махаме го.
      if (res.status === 404 || text.includes("UNREGISTERED") || text.includes("INVALID_ARGUMENT")) {
        await admin.from("device_tokens").delete().eq("token", token);
        stale++;
      } else {
        fcmErrors.push(res.status);
        console.error("FCM", res.status, text.slice(0, 300));
      }
    }
  }
  return { sent, stale, fcmErrors };
}

async function handle(req: Request): Promise<Response> {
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

  // Кой извиква?
  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  // Системно извикване (сутрешното обобщение от GitHub) – със служебния ключ.
  const sysKeys = [Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? ""];
  try {
    sysKeys.push(...Object.values(JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}") as Record<string, string>));
  } catch { /* няма */ }
  let system = jwt.length > 20 && sysKeys.includes(jwt);
  // …или с еднократен билет, оставен в базата от GitHub (виж 0090).
  const ticket = req.headers.get("x-kairos-ticket") ?? "";
  if (!system && ticket.length >= 32) {
    const dig = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(ticket));
    const hash = [...new Uint8Array(dig)].map((b) => b.toString(16).padStart(2, "0")).join("");
    const { data: used } = await admin.from("system_tickets").delete()
      .eq("hash", hash).gt("expires_at", new Date().toISOString()).select("hash");
    system = (used ?? []).length > 0;
  }
  const { data: who } = system ? { data: null } : await admin.auth.getUser(jwt);
  const caller = system ? { id: "00000000-0000-0000-0000-000000000000" } : who?.user;
  if (!caller) return json(401, { error: "not_authenticated" });

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json(400, { error: "bad_request" });
  }
  const type = String(body.type ?? "event");

  let sa: ServiceAccount;
  try {
    // Тайната е записана и като CM_SERVICE_ACCOUNT (без F) – приемаме и двете.
    sa = JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT") ?? Deno.env.get("CM_SERVICE_ACCOUNT") ?? "");
  } catch {
    return json(500, { error: "fcm_not_configured" });
  }

  const { data: callerProfile } = await admin.from("profiles").select("full_name, rank").eq("id", caller.id).maybeSingle();
  const callerName = withRank(callerProfile?.rank, callerProfile?.full_name ?? "");

  // Кому и какво пращаме.
  let recipients: string[] = [];
  let title = "";
  let negative = false; // отказ / върнато – свой звук и цвят
  let text = "";
  let data: Record<string, string> = {};
  let callIds: string[] = []; // повикване в кабинета – за повторното звънене

  const fmtD = (d: string) =>
    new Date(d + "T12:00:00Z").toLocaleDateString("bg-BG", { day: "numeric", month: "long" });
  const rangeD = (a: string, b: string) => (a === b ? fmtD(a) : `${fmtD(a)} – ${fmtD(b)}`);

  const recent = new Date(Date.now() - 15 * 60 * 1000).toISOString();
  if (type === "chat") {
    // Ново съобщение в чата → до колегите (без заглушилите).
    const { data: m } = await admin.from("chat_messages").select("*").eq("id", String(body.message_id ?? "")).maybeSingle();
    if (!m || m.sender_id !== caller.id) return json(404, { error: "not_found" });
    const thread = m.recipient_id ? caller.id : "c"; // заглушаването е от гледна точка на получателя
    let ids: string[] = [];
    if (m.recipient_id) {
      ids = [m.recipient_id];
    } else {
      const { data: ms } = await admin.from("church_members").select("user_id").eq("church_id", m.church_id).eq("status", "active");
      ids = (ms ?? []).map((x) => x.user_id);
    }
    const { data: muted } = await admin.from("chat_mutes").select("user_id").eq("church_id", m.church_id).eq("thread", thread);
    const mutedSet = new Set((muted ?? []).map((x) => x.user_id));
    recipients = ids.filter((u) => !mutedSet.has(u));
    const { data: ch } = await admin.from("churches").select("name").eq("id", m.church_id).maybeSingle();
    // Храмът стои и в личните съобщения – свещеник може да е в повече от един храм.
    title = m.recipient_id ? `${callerName} · ${ch?.name ?? "храм"}` : `Чат · ${ch?.name ?? "храм"}`;
    const t = String(m.body);
    text = m.recipient_id ? t.slice(0, 180) : `${callerName}: ${t.slice(0, 160)}`;
    data = { type: "chat", church_id: String(m.church_id), thread: m.recipient_id ? caller.id : "c" };
  } else if (type === "metro_chat") {
    // Чат „Митрополия“ → до администрацията на епархията (или до събеседника).
    const { data: m } = await admin.from("metro_messages").select("*").eq("id", String(body.message_id ?? "")).maybeSingle();
    if (!m || m.sender_id !== caller.id) return json(404, { error: "not_found" });
    if (m.recipient_id) {
      recipients = [m.recipient_id];
    } else {
      const { data: st } = await admin.from("diocese_staff").select("user_id")
        .eq("diocese_id", m.diocese_id).in("role", ["metropolitan", "secretary", "protosyngel", "employee"]);
      recipients = [...new Set((st ?? []).map((x) => x.user_id))];
    }
    title = m.recipient_id ? `${callerName} · Митрополия` : "Чат · Митрополия";
    const t = String(m.body);
    text = m.recipient_id ? t.slice(0, 180) : `${callerName}: ${t.slice(0, 160)}`;
    data = { type: "metro_chat", diocese_id: String(m.diocese_id), thread: m.recipient_id ? caller.id : "c" };
  } else if (type === "metro_call") {
    // Владиката вика в кабинета → до повиканите (току-що записани от него).
    const ids = Array.isArray(body.call_ids) ? (body.call_ids as unknown[]).map(String).slice(0, 20) : [];
    const { data: cs } = await admin.from("metro_calls").select("id,callee_id,note")
      .in("id", ids).eq("caller_id", caller.id).is("answer", null).gte("created_at", recent);
    if (!cs || cs.length === 0) return json(404, { error: "not_found" });
    callIds = cs.map((c) => c.id);
    recipients = [...new Set(cs.map((c) => c.callee_id))];
    title = "Митрополитът ви вика";
    const note = cs.find((c) => c.note)?.note;
    text = note ? `${callerName}: ${String(note).slice(0, 180)}` : `${callerName} ви вика в кабинета.`;
    data = { type: "metro_call", call: "1" };
  } else if (type === "metro_call_answer") {
    // Отговор на повикване → до владиката.
    const { data: c } = await admin.from("metro_calls").select("*").eq("id", String(body.call_id ?? "")).maybeSingle();
    if (!c || c.callee_id !== caller.id || !c.answer || !c.caller_id) return json(404, { error: "not_found" });
    recipients = [c.caller_id];
    title = c.answer === "coming" ? `${callerName} – идва` : `${callerName} – не може да дойде`;
    text = c.answer === "coming" ? "Идвам." : "Не мога сега.";
    negative = c.answer !== "coming";
    data = { type: "metro_call_answer" };
  } else if (type === "metro_task") {
    // Митрополитът възложи задача → до изпълнителите, които още не са известени.
    const { data: n } = await admin.from("metro_notes").select("*").eq("id", String(body.note_id ?? "")).maybeSingle();
    if (!n) return json(404, { error: "not_found" });
    const { data: me } = await admin.from("diocese_staff").select("user_id")
      .eq("diocese_id", n.diocese_id).eq("user_id", caller.id).eq("role", "metropolitan").maybeSingle();
    if (!me) return json(403, { error: "forbidden" });
    const { data: as } = await admin.from("metro_note_assignees").select("user_id")
      .eq("note_id", n.id).is("notified_at", null);
    recipients = (as ?? []).map((a) => a.user_id);
    if (recipients.length) {
      await admin.from("metro_note_assignees").update({ notified_at: new Date().toISOString() })
        .eq("note_id", n.id).in("user_id", recipients);
    }
    title = "Задача от митрополита";
    const due = n.deadline
      ? " · срок " + new Date(n.deadline).toLocaleString("bg-BG", n.deadline_has_time
        ? { timeZone: "Europe/Sofia", day: "numeric", month: "long", hour: "2-digit", minute: "2-digit" }
        : { timeZone: "Europe/Sofia", day: "numeric", month: "long" })
      : "";
    text = String(n.body).slice(0, 160) + due;
    data = { type: "metro_task" };
  } else if (type === "metro_task_done") {
    // Изпълнителят натисна „Изпълнено“ → до митрополита.
    const { data: n } = await admin.from("metro_notes").select("*").eq("id", String(body.note_id ?? "")).maybeSingle();
    if (!n) return json(404, { error: "not_found" });
    const { data: all } = await admin.from("metro_note_assignees").select("user_id,done_at,done_note").eq("note_id", n.id);
    const mine = (all ?? []).find((a) => a.user_id === caller.id);
    if (!mine || !mine.done_at) return json(404, { error: "not_found" });
    const { data: ms } = await admin.from("diocese_staff").select("user_id")
      .eq("diocese_id", n.diocese_id).eq("role", "metropolitan");
    recipients = (ms ?? []).map((m) => m.user_id);
    const total = (all ?? []).length;
    const done = (all ?? []).filter((a) => a.done_at).length;
    title = `Изпълнено: ${String(n.body).slice(0, 80)}`;
    text = [callerName, total > 1 ? `${done} от ${total} ✓` : "", mine.done_note ?? ""].filter(Boolean).join(" · ");
    data = { type: "metro_task_done" };
  } else if (type === "metro_task_returned") {
    // Митрополитът върна задачата → до изпълнителя.
    const { data: n } = await admin.from("metro_notes").select("*").eq("id", String(body.note_id ?? "")).maybeSingle();
    if (!n) return json(404, { error: "not_found" });
    const { data: me } = await admin.from("diocese_staff").select("user_id")
      .eq("diocese_id", n.diocese_id).eq("user_id", caller.id).eq("role", "metropolitan").maybeSingle();
    if (!me) return json(403, { error: "forbidden" });
    const { data: a } = await admin.from("metro_note_assignees").select("*")
      .eq("note_id", n.id).eq("user_id", String(body.user_id ?? "")).maybeSingle();
    if (!a || a.done_at || !a.returned_at || a.returned_at < recent) return json(404, { error: "not_found" });
    recipients = [a.user_id];
    title = "Върната задача от митрополита";
    text = [String(n.body).slice(0, 120), a.return_note ?? ""].filter(Boolean).join(" · ");
    negative = true;
    data = { type: "metro_task" };
  } else if (type === "announcement") {
    // Съобщение от създателя → до всички или до членовете на един храм.
    const { data: creator } = await admin.from("app_creators").select("user_id").eq("user_id", caller.id).maybeSingle();
    if (!creator) return json(403, { error: "forbidden" });
    const { data: a } = await admin.from("announcements").select("*").eq("id", String(body.announcement_id ?? "")).maybeSingle();
    if (!a) return json(404, { error: "not_found" });
    if (a.recipient_id) {
      // Лично съобщение (нова роля, изваждане от храм) – само до този човек.
      recipients = [a.recipient_id];
    } else if (a.church_id) {
      const { data: ms } = await admin.from("church_members").select("user_id").eq("church_id", a.church_id).eq("status", "active");
      recipients = (ms ?? []).map((m) => m.user_id);
    } else {
      const { data: ps } = await admin.from("profiles").select("id");
      recipients = (ps ?? []).map((p) => p.id);
    }
    title = a.title;
    text = a.body ?? "";
    data = { type: "announcement", church_id: a.recipient_id ? "" : String(a.church_id ?? "") };
  } else if (type === "creator_event") {
    // Важно за създателя: нов потребител, нов храм, грешка, обратна връзка.
    const kind = String(body.kind ?? "");
    let ok = false;
    if (kind === "new_user") {
      const { data: u } = await admin.from("profiles").select("created_at").eq("id", caller.id).maybeSingle();
      ok = !!u && u.created_at >= recent;
      title = "Нов потребител";
      text = callerName;
    } else if (kind === "new_church") {
      const { data: c } = await admin.from("churches").select("name,settlement").eq("created_by", caller.id)
        .gte("created_at", recent).order("created_at", { ascending: false }).limit(1).maybeSingle();
      ok = !!c;
      title = "Нов храм";
      text = c ? `${c.name}, ${c.settlement} · ${callerName}` : "";
    } else if (kind === "error") {
      const { data: e } = await admin.from("app_errors").select("message,build,screen").eq("user_id", caller.id)
        .gte("at", recent).order("at", { ascending: false }).limit(1).maybeSingle();
      ok = !!e;
      title = "Грешка в приложението";
      text = e ? `${callerName} · версия ${e.build ?? "?"}${e.screen ? " · " + e.screen : ""}\n${String(e.message).slice(0, 140)}` : "";
    } else if (kind === "feedback") {
      const { data: f } = await admin.from("feedback").select("body").eq("user_id", caller.id)
        .gte("at", recent).order("at", { ascending: false }).limit(1).maybeSingle();
      ok = !!f;
      title = "Обратна връзка";
      text = f ? `${callerName}: ${String(f.body).slice(0, 160)}` : "";
    } else if (kind === "survey") {
      // Само отговор с име – анонимният не праща известие.
      const { data: r } = await admin.from("survey_responses").select("recommend").eq("user_id", caller.id)
        .gte("at", recent).order("at", { ascending: false }).limit(1).maybeSingle();
      ok = !!r;
      title = "Нов отговор на анкетата";
      text = r ? `${callerName}${r.recommend != null ? ` · препоръка ${r.recommend}/10` : ""}` : "";
    }
    if (!ok) return json(404, { error: "not_found" });
    const { data: cs } = await admin.from("app_creators").select("user_id");
    recipients = (cs ?? []).map((c) => c.user_id);
    data = { type: "creator", kind };
  } else if (type === "creator_digest") {
    // Сутрешно обобщение / сигнал до създателя – само системно извикване.
    if (!system) return json(403, { error: "forbidden" });
    const { data: cs } = await admin.from("app_creators").select("user_id");
    recipients = (cs ?? []).map((c) => c.user_id);
    title = String(body.title ?? "Кайрос").slice(0, 80);
    text = String(body.text ?? "").slice(0, 400);
    data = { type: "creator", kind: "digest" };
  } else if (type === "version_reminder") {
    // Напомняне за нова версия → до всички. Само по решение на създателя
    // (бутон в „Кайрос в числа“), най-много веднъж на 24 часа.
    const { data: creator } = await admin.from("app_creators").select("user_id").eq("user_id", caller.id).maybeSingle();
    if (!creator) return json(403, { error: "forbidden" });
    const dayAgo = new Date(Date.now() - 24 * 3600 * 1000).toISOString();
    const { data: prev } = await admin.from("notify_log").select("at,info")
      .eq("type", "version_reminder").eq("status", 200).gte("at", dayAgo).order("at", { ascending: false });
    const last = (prev ?? []).find((r) => Number((r.info as Record<string, unknown> | null)?.sent ?? 0) > 0);
    if (body.dry_run) {
      const { count } = await admin.from("device_tokens").select("token", { count: "exact", head: true })
        .neq("user_id", caller.id);
      return json(200, { sent: 0, dry_run: true, devices: count ?? 0, last_at: last?.at ?? null });
    }
    if (last) return json(429, { error: "too_soon", last_at: last.at });
    title = String(body.title ?? "").trim().slice(0, 80) || "Кайрос има нова версия";
    text = String(body.body ?? "").trim().slice(0, 300);
    if (!text) return json(400, { error: "bad_request" });
    const { data: ps } = await admin.from("profiles").select("id");
    recipients = (ps ?? []).map((x) => x.id);
    data = { type: "version" };
  } else if (type === "creator_test") {
    // Пробно известие от създателя до един човек – проверка дали телефонът получава.
    const { data: creator } = await admin.from("app_creators").select("user_id").eq("user_id", caller.id).maybeSingle();
    if (!creator) return json(403, { error: "forbidden" });
    const userId = String(body.user_id ?? "");
    if (!userId) return json(400, { error: "bad_request" });
    recipients = [userId];
    title = "Пробно известие от Кайрос";
    text = "Ако виждате това, известията на телефона ви работят. Не е нужно да правите нищо.";
    data = { type: "creator_test" };
  } else if (type === "duty") {
    // Промени в графика на дежурствата → до засегнатия свещеник (един ред на човек).
    const userId = String(body.user_id ?? "");
    const ids = (Array.isArray(body.log_ids) ? body.log_ids : []).map((x) => Number(x)).filter((x) => x > 0);
    if (!userId || ids.length === 0) return json(400, { error: "bad_request" });
    const { data: logs } = await admin.from("duty_log").select("*").in("id", ids.slice(0, 120))
      .eq("user_id", userId).eq("by_user", caller.id)
      .gte("at", new Date(Date.now() - 15 * 60 * 1000).toISOString()).order("start_date");
    if (!logs || logs.length === 0) return json(404, { error: "not_found" });
    const add = logs.filter((l) => l.kind === "assigned").map((l) => rangeD(l.start_date, l.end_date));
    const rem = logs.filter((l) => l.kind === "removed").map((l) => rangeD(l.start_date, l.end_date));
    const chg = logs.filter((l) => l.kind === "changed").map((l) => rangeD(l.start_date, l.end_date));
    const lines: string[] = [];
    if (add.length) lines.push(`Дежурен сте: ${add.join("; ")}`);
    if (chg.length) lines.push(`Нови дати: ${chg.join("; ")}`);
    if (rem.length) lines.push(`Отпада: ${rem.join("; ")}`);
    recipients = [userId];
    title = add.length && !rem.length && !chg.length ? "Дежурство" : "Промяна в дежурствата";
    text = `${lines.join("\n")}\n${callerName}`;
    data = { type: "duty", church_id: String(logs[0].church_id) };
  } else if (type === "duty_swap") {
    const { data: w } = await admin.from("duty_swaps").select("*").eq("id", String(body.swap_id ?? "")).maybeSingle();
    if (!w) return json(404, { error: "not_found" });
    const { data: ds } = await admin.from("duties").select("id,start_date,end_date").in("id", [w.from_duty, w.to_duty]);
    const a = (ds ?? []).find((d) => d.id === w.from_duty);
    const b = (ds ?? []).find((d) => d.id === w.to_duty);
    const ra = a ? rangeD(a.start_date, a.end_date) : "";
    const rb = b ? rangeD(b.start_date, b.end_date) : "";
    const { data: names } = await admin.from("profiles").select("id,full_name,rank").in("id", [w.from_user, w.to_user]);
    const nm = (id: string) => {
      const p = (names ?? []).find((x) => x.id === id);
      return p ? withRank(p.rank, p.full_name) : "";
    };
    const { data: managers } = await admin.from("church_members").select("user_id")
      .eq("church_id", w.church_id).eq("role", "manager").eq("status", "active");
    const isManager = (managers ?? []).some((m) => m.user_id === caller.id);
    const involved = caller.id === w.from_user || caller.id === w.to_user;
    if (!involved && !isManager) return json(403, { error: "forbidden" });
    if (w.status === "peer") {
      recipients = [w.to_user];
      title = "Молба за размяна на дежурство";
      text = `${nm(w.from_user)} предлага: вашето ${rb} срещу неговото ${ra}${w.note ? "\n„" + w.note + "“" : ""}`;
    } else if (w.status === "chair") {
      recipients = (managers ?? []).map((m) => m.user_id);
      title = "Размяна на дежурства чака одобрение";
      text = `${nm(w.from_user)} (${ra}) ⇄ ${nm(w.to_user)} (${rb})`;
    } else if (w.status === "approved") {
      recipients = [w.from_user, w.to_user];
      title = "Размяната на дежурства е одобрена";
      text = `${nm(w.from_user)} поема ${rb} · ${nm(w.to_user)} поема ${ra}`;
    } else if (w.status === "rejected") {
      recipients = [w.from_user, w.to_user];
      title = "Размяната на дежурства не е приета";
      negative = true;
      text = `${ra} ⇄ ${rb} · ${callerName}${w.reason ? "\n„" + w.reason + "“" : ""}`;
    } else {
      recipients = [w.to_user];
      title = "Молбата за размяна е оттеглена";
      text = `${ra} ⇄ ${rb}`;
    }
    data = { type: "duty", church_id: String(w.church_id) };
  } else if (type === "join_request") {
    // Нов свещеник чака одобрение → до председателите на храма.
    const churchId = String(body.church_id ?? "");
    const { data: me } = await admin.from("church_members").select("status")
      .eq("church_id", churchId).eq("user_id", caller.id).maybeSingle();
    if (!me || me.status !== "pending") return json(403, { error: "forbidden" });
    const { data: church } = await admin.from("churches").select("name").eq("id", churchId).maybeSingle();
    const { data: managers } = await admin.from("church_members").select("user_id")
      .eq("church_id", churchId).eq("role", "manager").eq("status", "active");
    recipients = (managers ?? []).map((m) => m.user_id);
    title = "Нов свещеник чака одобрение";
    text = `${callerName} иска да се присъедини към ${church?.name ?? "храма"}`;
    data = { type, church_id: churchId };
  } else if (type === "member_approved") {
    // Председателят одобри → до одобрения свещеник.
    const churchId = String(body.church_id ?? "");
    const userId = String(body.user_id ?? "");
    const { data: me } = await admin.from("church_members").select("role,status")
      .eq("church_id", churchId).eq("user_id", caller.id).maybeSingle();
    if (!me || me.role !== "manager" || me.status !== "active") return json(403, { error: "forbidden" });
    const { data: target } = await admin.from("church_members").select("status")
      .eq("church_id", churchId).eq("user_id", userId).maybeSingle();
    if (!target || target.status !== "active") return json(409, { error: "not_approved" });
    const { data: church } = await admin.from("churches").select("name").eq("id", churchId).maybeSingle();
    recipients = [userId];
    title = "Одобрен сте";
    text = `${callerName} ви одобри в ${church?.name ?? "храма"}. Отворете Кайрос.`;
    data = { type, church_id: churchId };
  } else if (type === "chair_proposed" || type === "chair_responded") {
    const churchId = String(body.church_id ?? "");
    const { data: church } = await admin.from("churches").select("name,pending_chair,chair_proposed_by")
      .eq("id", churchId).maybeSingle();
    if (!church) return json(404, { error: "not_found" });
    if (type === "chair_proposed") {
      const { data: me } = await admin.from("church_members").select("role,status")
        .eq("church_id", churchId).eq("user_id", caller.id).maybeSingle();
      if (!me || me.role !== "manager" || me.status !== "active" || !church.pending_chair) {
        return json(403, { error: "forbidden" });
      }
      recipients = [church.pending_chair];
      title = "Предложение да станете председател";
      text = `${callerName} ви предлага за председател на ${church.name}. Отворете Кайрос, за да отговорите.`;
    } else {
      const proposer = String(body.proposer_id ?? "");
      const accepted = body.accepted === true;
      const { data: me } = await admin.from("church_members").select("role")
        .eq("church_id", churchId).eq("user_id", caller.id).maybeSingle();
      // при приемане извикващият вече е председател; при отказ – не
      if (!me || (accepted && me.role !== "manager")) return json(403, { error: "forbidden" });
      const { data: prop } = await admin.from("church_members").select("user_id")
        .eq("church_id", churchId).eq("user_id", proposer).maybeSingle();
      if (!prop) return json(403, { error: "forbidden" });
      recipients = [proposer];
      title = accepted ? `${callerName} е новият председател` : `${callerName} отказа председателството`;
      negative = !accepted;
      text = accepted
        ? `Вие вече сте редови свещеник в ${church.name}.`
        : `Остава председател на ${church.name} както досега.`;
    }
    data = { type, church_id: churchId };
  } else if (type === "leave_request" || type === "leave_decided" || type === "leave_ended") {
    const requestId = String(body.request_id ?? "");
    const { data: lv } = await admin.from("leave_requests").select("*").eq("id", requestId).maybeSingle();
    if (!lv) return json(404, { error: "not_found" });
    const fmt = (d: string) =>
      new Date(d + "T12:00:00Z").toLocaleDateString("bg-BG", { day: "numeric", month: "long" });
    const period = lv.start_date === lv.end_date ? fmt(lv.start_date) : `${fmt(lv.start_date)} – ${fmt(lv.end_date)}`;
    if (type === "leave_request") {
      if (lv.user_id !== caller.id || lv.status !== "pending") return json(403, { error: "forbidden" });
      const { data: managers } = await admin.from("church_members").select("user_id")
        .eq("church_id", lv.church_id).eq("role", "manager").eq("status", "active");
      recipients = (managers ?? []).map((m) => m.user_id);
      title = "Заявка за почивка";
      text = `${callerName} · ${period}${lv.note ? " · " + lv.note : ""}`;
    } else {
      const { data: me } = await admin.from("church_members").select("role,status")
        .eq("church_id", lv.church_id).eq("user_id", caller.id).maybeSingle();
      if (!me || me.role !== "manager" || me.status !== "active") return json(403, { error: "forbidden" });
      recipients = [lv.user_id];
      if (type === "leave_ended") {
        if (lv.status === "ended") {
          title = "Почивката е отменена";
          text = `${period} · ${callerName}`;
        } else {
          const planned = lv.planned_end ? `${fmt(lv.start_date)} – ${fmt(lv.planned_end)}` : period;
          title = "Почивката е прекратена";
          text = `${planned} · последен ден ${fmt(lv.end_date)} · ${callerName}`;
        }
        if (lv.end_note) text += `\n„${lv.end_note}“`;
      } else {
        title = lv.status === "approved" ? "Почивката е одобрена" : "Почивката не е одобрена";
        negative = lv.status !== "approved";
        text = `${period} · ${callerName}`;
        if (lv.decision_note) text += `\n„${lv.decision_note}“`;
      }
    }
    data = { type, church_id: lv.church_id, request_id: lv.id };
  } else if (type === "stock_loaded" || type === "stock_pending" || type === "stock_decided") {
    // Склад: зареждане (за знание) и ръчно изписване (за одобрение) → другият; решение → въвелият.
    const moveId = String(body.move_id ?? "");
    const { data: mv } = await admin.from("stock_moves").select("*").eq("id", moveId).maybeSingle();
    if (!mv) return json(404, { error: "not_found" });
    const ITEMS: Record<string, [string, string]> = {
      candle_020: ["свещи 0,20 €", "кг"], candle_050: ["свещи 0,50 €", "кг"], candle_1: ["свещи 1 €", "кг"],
      candle_2: ["свещи 2 €", "кг"], candle_4: ["свещи 4 €", "кг"],
      cert_baptism: ["кръщелни свидетелства", "бр."], cert_baptism_dup: ["дубликати на кръщелни свидетелства", "бр."], cert_wedding: ["венчални свидетелства", "бр."],
      diploma: ["грамоти", "бр."],
    };
    const [name, unit] = ITEMS[mv.item] ?? [mv.item, ""];
    const q = `${Math.abs(mv.qty)} ${unit} ${name}`;
    const { data: members } = await admin.from("church_members").select("user_id, role, permissions")
      .eq("church_id", mv.church_id).eq("status", "active");
    const holders = (members ?? []).filter((m) => m.role === "manager" || (m.permissions ?? []).includes("cash"))
      .map((m) => m.user_id);
    if (type === "stock_loaded") {
      if (mv.created_by !== caller.id || mv.kind !== "load") return json(403, { error: "forbidden" });
      recipients = holders;
      title = "Склад: заредено";
      text = `${callerName} зареди ${q}`;
    } else if (type === "stock_pending") {
      if (mv.created_by !== caller.id || mv.status !== "pending") return json(403, { error: "forbidden" });
      recipients = holders;
      title = "Склад: изписване чака одобрение";
      text = `${q} · ${mv.note ?? ""} · ${callerName}`;
    } else {
      if (mv.decided_by !== caller.id) return json(403, { error: "forbidden" });
      recipients = [mv.created_by];
      title = mv.status === "approved" ? "Склад: изписването е одобрено" : "Склад: изписването е върнато";
      negative = mv.status !== "approved";
      text = `${q}${mv.return_reason ? " · " + mv.return_reason : ""} · ${callerName}`;
    }
    data = { type: "stock", church_id: mv.church_id };
  } else if (type === "cash_close_pending" || type === "cash_close_decided") {
    // Приключване на месец: касиерът иска → председателят; решение → касиерът.
    const churchId = String(body.church_id ?? "");
    const month = String(body.month ?? "");
    const { data: members } = await admin.from("church_members").select("user_id, role, permissions")
      .eq("church_id", churchId).eq("status", "active");
    const me = (members ?? []).find((m) => m.user_id === caller.id);
    const label = new Date(month + "T12:00:00Z").toLocaleDateString("bg-BG", { month: "long", year: "numeric" });
    if (type === "cash_close_pending") {
      const { data: per } = await admin.from("cash_periods").select("*")
        .eq("church_id", churchId).eq("month", month).maybeSingle();
      if (!per || per.requested_by !== caller.id || per.status !== "pending") return json(403, { error: "forbidden" });
      recipients = (members ?? []).filter((m) => m.role === "manager").map((m) => m.user_id);
      title = "Каса: приключване на месеца";
      text = `${callerName} иска да приключи ${label} – моля, одобрете`;
    } else {
      if (!me || me.role !== "manager") return json(403, { error: "forbidden" });
      const cashier = (members ?? []).find((m) => m.role !== "manager" && (m.permissions ?? []).includes("cash"));
      recipients = cashier ? [cashier.user_id] : [];
      title = body.approved ? `Каса: ${label} е приключен` : `Каса: приключването на ${label} е върнато`;
      negative = !body.approved;
      text = callerName;
    }
    data = { type: "cash", church_id: churchId };
  } else if (type === "cash_pending" || type === "cash_decided") {
    // Каса: чакащ запис → до този, който трябва да го реши; решение → до въвелия.
    const entryId = String(body.entry_id ?? "");
    const { data: ce } = await admin.from("cash_entries").select("*").eq("id", entryId).maybeSingle();
    if (!ce) return json(404, { error: "not_found" });
    const eur = new Intl.NumberFormat("bg-BG", { style: "currency", currency: "EUR" }).format(Math.abs(Number(ce.amount)));
 const what = ce.reverses ? "Сторно" : ce.book === "opening" ? "Начално салдо" : ce.book === "income" ? "Приход" : ce.book === "expense" ? "Разход"
      : ce.direction === "to_bank" ? "Внасяне в банката" : "Теглене от банката";
    const cat = ce.category === "Друго" && ce.category_other ? ce.category_other : ce.category;
    const { data: members } = await admin.from("church_members").select("user_id, role, permissions")
      .eq("church_id", ce.church_id).eq("status", "active");
    const holders = (members ?? []).filter((m) => m.role === "manager" || (m.permissions ?? []).includes("cash"));
    const cashier = (members ?? []).find((m) => m.role !== "manager" && (m.permissions ?? []).includes("cash"));
    if (type === "cash_pending") {
      if (ce.created_by !== caller.id || ce.status !== "pending") return json(403, { error: "forbidden" });
      const creatorHolder = holders.some((m) => m.user_id === caller.id);
      if (ce.book === "income" && !ce.reverses && !creatorHolder) {
        recipients = cashier ? [cashier.user_id] : holders.map((m) => m.user_id);
      } else {
        recipients = holders.map((m) => m.user_id);
      }
      title = `Каса: ${what.toLowerCase()} чака одобрение`;
      text = `${eur} · ${cat} · ${callerName}`;
    } else {
      if (ce.decided_by !== caller.id) return json(403, { error: "forbidden" });
      recipients = [ce.created_by];
      const ok = ce.status === "approved";
      negative = !ok;
      title = ok ? `Каса: ${what.toLowerCase()} е ${ce.book === "income" && !ce.reverses ? "приет" : "одобрен"}`
        : `Каса: ${what.toLowerCase()} е върнат`;
      text = `${eur} · ${cat}${ok ? "" : ce.return_reason ? " · " + ce.return_reason : ""} · ${callerName}`;
    }
    data = { type: "cash", church_id: ce.church_id, entry_id: ce.id };
  } else if (type === "church_event" || type === "event_confirmed") {
    // Архиерейска Литургия: при записване – до всички свещеници в храма;
    // при потвърждение – до записалия.
    const eventId = String(body.event_id ?? "");
    const { data: ev } = await admin.from("events").select("*").eq("id", eventId).maybeSingle();
    if (!ev || ev.kind !== "arhiereyska") return json(404, { error: "not_found" });
    const when = new Date(ev.starts_at).toLocaleString("bg-BG", {
      timeZone: "Europe/Sofia", weekday: "long", day: "numeric", month: "long", hour: "2-digit", minute: "2-digit",
    });
    if (type === "church_event") {
      if (ev.owner_id !== caller.id) return json(403, { error: "forbidden" });
      const { data: members } = await admin.from("church_members").select("user_id")
        .eq("church_id", ev.church_id).eq("status", "active").neq("role", "office");
      recipients = (members ?? []).map((m) => m.user_id);
      title = "Архиерейска Литургия – моля, потвърдете";
      text = `${when}${callerName ? " · записа " + callerName : ""}`;
    } else {
      const { data: conf } = await admin.from("event_confirmations").select("user_id")
        .eq("event_id", ev.id).eq("user_id", caller.id).maybeSingle();
      if (!conf) return json(403, { error: "forbidden" });
      recipients = [ev.owner_id];
      title = "Потвърдено участие";
      text = `${callerName} · Архиерейска Литургия · ${when}`;
    }
    data = { type: "event", event_id: ev.id, church_id: ev.church_id };
  } else if (type === "assignment_accepted" || type === "assignment_declined" || type === "assignment_kept") {
    const eventId = String(body.event_id ?? "");
    const { data: ev } = await admin.from("events").select("*").eq("id", eventId).maybeSingle();
    if (!ev) return json(404, { error: "not_found" });
    const kind = KIND[ev.kind] ?? "Събитие";
    const when = new Date(ev.starts_at).toLocaleString("bg-BG", {
      timeZone: "Europe/Sofia", weekday: "long", day: "numeric", month: "long", hour: "2-digit", minute: "2-digit",
    });
    if (type === "assignment_accepted") {
      if (ev.assignee_id !== caller.id || ev.assignment_status !== "accepted") return json(403, { error: "forbidden" });
      recipients = [ev.owner_id];
      title = `${callerName} прие: ${kind}`;
      text = [when, ev.for_whom].filter(Boolean).join(" · ");
    } else if (type === "assignment_declined") {
      if (ev.declined_by !== caller.id || ev.assignment_status !== "declined") return json(403, { error: "forbidden" });
      const { data: managers } = await admin.from("church_members").select("user_id")
        .eq("church_id", ev.church_id).eq("role", "manager").eq("status", "active");
      recipients = [...(managers ?? []).map((m) => m.user_id), ev.owner_id];
      let sub = "";
      if (ev.proposed_substitute) {
        const { data: sp } = await admin.from("profiles").select("full_name, rank").eq("id", ev.proposed_substitute).maybeSingle();
        if (sp?.full_name) sub = ` · предлага ${withRank(sp.rank, sp.full_name)}`;
      }
      title = `${callerName} отказа: ${kind}`;
      negative = true;
      text = [when, ev.decline_reason].filter(Boolean).join(" · ") + sub;
    } else {
      // председателят остави събитието на отказалия
      const { data: me } = await admin.from("church_members").select("role,status")
        .eq("church_id", ev.church_id).eq("user_id", caller.id).maybeSingle();
      if (!me || me.role !== "manager" || me.status !== "active") return json(403, { error: "forbidden" });
      recipients = [ev.assignee_id];
      title = `Председателят ви остави: ${kind}`;
      text = [when, ev.for_whom].filter(Boolean).join(" · ");
    }
    data = { type, event_id: ev.id, church_id: ev.church_id };
  } else {
    // Събитие, записано от колега.
    const eventId = String(body.event_id ?? "");
    const change = body.change === "updated" ? "updated" : "created";
    const { data: ev } = await admin.from("events").select("*").eq("id", eventId).maybeSingle();
    if (!ev) return json(404, { error: "not_found" });
    // Уведомява записалият, или председателят след прехвърляне; на себе си не пращаме.
    let allowed = ev.owner_id === caller.id;
    if (!allowed) {
      const { data: me } = await admin.from("church_members").select("role,status")
        .eq("church_id", ev.church_id).eq("user_id", caller.id).maybeSingle();
      allowed = !!me && me.role === "manager" && me.status === "active";
    }
    if (!allowed) return json(403, { error: "forbidden" });
    if (ev.assignee_id === caller.id) return json(200, { sent: 0, reason: "self" });
    const when = new Date(ev.starts_at).toLocaleString("bg-BG", {
      timeZone: "Europe/Sofia",
      weekday: "long",
      day: "numeric",
      month: "long",
      hour: "2-digit",
      minute: "2-digit",
    });
    const kind = KIND[ev.kind] ?? "Събитие";
    title = ev.assignment_status === "pending"
      ? `Моля, потвърдете: ${kind}`
      : change === "updated" ? `Промяна: ${kind}` : `Ново събитие за вас: ${kind}`;
    const parts = [when];
    if (ev.for_whom) parts.push(ev.for_whom);
    if (callerName) parts.push(`записа ${callerName}`);
    text = parts.join(" · ");
    recipients = [ev.assignee_id];
    data = { type: "event", event_id: ev.id, church_id: ev.church_id };
  }

  // Дневник без лични данни: вид, колко получатели, устройства и изпратени.
  const log = (o: Record<string, unknown>) => console.log("notify " + JSON.stringify({ type, ...o }));
  const before = recipients.length;
  // Пробното известие от създателя може да е и до самия него.
  recipients = recipients.filter((r) => r && (r !== caller.id || type === "creator_test"));
  if (recipients.length === 0) {
    log({ recipients: 0, self: before > 0 });
    return json(200, { sent: 0, reason: before > 0 ? "only_self" : "no_recipients" });
  }
  const { data: tokens } = await admin.from("device_tokens").select("token").in("user_id", recipients);
  if (!tokens || tokens.length === 0) {
    log({ recipients: recipients.length, devices: 0 });
    return json(200, { sent: 0, reason: "no_devices", recipients: recipients.length });
  }

  // „Чака одобрение“ (каса и склад): отделен канал със собствен звук и
  // златист цвят, за да не се бави колегата, който чака.
  const approval = type === "cash_pending" || type === "cash_close_pending" || type === "stock_pending";
  if (approval) data = { ...data, approval: "1" };
  else if (negative) data = { ...data, negative: "1" };
  const call = type === "metro_call";
  const androidNote: Record<string, string> = call
    ? { channel_id: "calls", sound: "call", color: "#E2B553" }
    : approval
    ? { channel_id: "approvals", sound: "approval", color: "#E0AD2C" }
    : negative
    ? { channel_id: "declined", sound: "declined", color: "#A33A3A" }
    : { channel_id: "events", sound: "default" };

  const { sent, stale, fcmErrors } = await pushTo(admin, sa, tokens, title, text, data, androidNote);

  // Повикване в кабинета: ако някой не отговори до 2 минути – звъни повторно.
  if (type === "metro_call" && typeof EdgeRuntime !== "undefined") {
    const ids = callIds;
    EdgeRuntime.waitUntil((async () => {
      await new Promise((r) => setTimeout(r, 120_000));
      const { data: open } = await admin.from("metro_calls").select("callee_id").in("id", ids).is("answer", null);
      const again = [...new Set((open ?? []).map((x) => x.callee_id))];
      if (again.length === 0) return;
      const { data: tk } = await admin.from("device_tokens").select("token").in("user_id", again);
      if (tk && tk.length) await pushTo(admin, sa, tk, "Повторно: " + title, text, data, androidNote);
      console.log("notify " + JSON.stringify({ type: "metro_call_again", recipients: again.length }));
    })());
  }
  log({ recipients: recipients.length, devices: tokens.length, sent, stale });
  return json(200, { sent, stale, recipients: recipients.length, devices: tokens.length, fcm_errors: fcmErrors });
}

// Всяко извикване оставя ред в notify_log: вид, код и кратък резултат
// (брой получатели/устройства/изпратени или грешка) – без лични данни.
// Чете се само от сървъра (Actions → „Дневник на известията“).
serveCors(async (req) => {
  let type = "?";
  try {
    type = String((await req.clone().json()).type ?? "event");
  } catch {
    // няма тяло
  }
  const res = await handle(req);
  try {
    const info = await res.clone().json();
    let secret = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!secret) secret = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default ?? "";
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, secret, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    await admin.from("notify_log").insert({ type, status: res.status, info });
  } catch (e) {
    console.error("notify_log", String(e).slice(0, 200));
  }
  return res;
});
