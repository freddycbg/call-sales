// Receives one hot lead as JSON or form data. The caller must send a secret in the x-webhook-secret header.
// Two keys live in Vault: lead_webhook (internal use) and funnel_form (the public page; visitors can read it, so it only allows checked, limited submissions).
import { createClient } from "npm:@supabase/supabase-js@2";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "content-type, x-webhook-secret", "Access-Control-Allow-Methods": "POST" };
const reply = (status: number, body: unknown) => Response.json(body, { status, headers: cors });
const CRM = "https://10k-month-crm.netlify.app/#leads", MAIL = Deno.env.get("RESEND_URL") ?? "https://api.resend.com/emails";
// Accepted field names, in English and Spanish.
const NAMES: Record<string, string[]> = {
  name: ["name", "nombre", "full_name"], phone: ["phone", "telefono", "teléfono", "phone_number"], email: ["email", "correo"],
  city: ["city", "ciudad"], state: ["state", "estado"], zip: ["zip", "zip_code", "codigo_postal"], lang: ["lang", "language", "idioma"],
  legal_status: ["legal_status", "estatus_legal"], best_time: ["best_time", "mejor_hora"], video: ["video", "video_visto"], consent: ["consent", "acepta"],
  received_at: ["received_at", "created_time", "fecha_hora"], lead_type: ["lead_type", "tipo"], source: ["source", "fuente"], test: ["test", "prueba"],
};
const STATES = "AL AK AZ AR CA CO CT DE DC FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA PR RI SC SD TN TX UT VT VA WA WV WI WY".split(" ");
const FORM: Record<string, (v: string) => boolean> = {
  name: (v) => v.length >= 2 && v.length <= 100, phone: (v) => /^1?[2-9]\d{2}[2-9]\d{6}$/.test(v.replace(/\D/g, "")) && v.length <= 25,
  email: (v) => /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(v) && v.length <= 200, city: (v) => v.length >= 2 && v.length <= 100,
  state: (v) => STATES.includes(v), zip: (v) => /^\d{5}$/.test(v), best_time: (v) => ["Mañana", "Tarde", "Noche", "Cualquier hora"].includes(v),
  lang: (v) => ["es", "en"].includes(v), legal_status: (v) => ["si", "no"].includes(v), video: (v) => ["con_estatus", "sin_estatus"].includes(v), consent: (v) => v === "si",
};
async function mail(id: number, p: Record<string, string>) {
  let result = "failed";
  try {
    const { data } = await db.rpc("mail_setup");
    if (!data?.key || !data.to) result = "no_key";
    else {
      const line = (s = "") => s.replace(/[\r\n]+/g, " ").slice(0, 100);
      const r = await fetch(MAIL, { method: "POST", signal: AbortSignal.timeout(10000), headers: { authorization: "Bearer " + data.key, "content-type": "application/json" },
        body: JSON.stringify({ from: "CRM 10K <onboarding@resend.dev>", to: [data.to], subject: "Lead nuevo: " + line(p.name),
          text: `${line(p.name)}\nTeléfono: ${line(p.phone)}\nEstado: ${line(p.state)}\nMejor hora: ${line(p.best_time) || "no indicada"}\n\nEstá en la Bolsa común, sin asignar:\n${CRM}` }) });
      if (r.ok) result = "sent"; else console.error("mail failed", r.status);
    }
  } catch { console.error("mail failed"); }
  await db.rpc("notice_emailed", { p_id: id, p_result: result });
}
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply(405, { error: "Use POST" });
  const value = req.headers.get("x-webhook-secret") ?? "";
  const keys = await Promise.all(["lead_webhook", "funnel_form"].map((p_name) => db.rpc("check_secret", { p_name, p_value: value })));
  if (keys.some((k) => k.error)) { console.error("check_secret failed"); return reply(500, { error: "Lead not saved" }); }
  const form = keys[0].data !== true;
  if (form && keys[1].data !== true) return reply(401, { error: "Unauthorized" });
  let raw: Record<string, unknown>;
  try {
    if ((req.headers.get("content-type") ?? "").includes("json")) {
      const text = await req.text();
      if (text.length > 10000) return reply(413, { error: "Too large" });
      raw = JSON.parse(text);
    } else if (form) return reply(400, { error: "Invalid body" });
    else raw = Object.fromEntries(await req.formData());
  } catch { return reply(400, { error: "Invalid body" }); }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return reply(400, { error: "Send one lead" });
  const p: Record<string, string> = {};
  for (const [k, names] of Object.entries(NAMES)) for (const n of names) if (raw[n] != null && raw[n] !== "") { p[k] = String(raw[n]).trim(); break; }
  if (form) {
    const bad = Object.keys(FORM).filter((k) => !FORM[k](p[k] ?? ""));
    if (bad.length) return reply(422, { error: "Revisa los datos", fields: bad });
    if (raw.contacto_extra) return reply(201, { ok: true }); // a field people cannot see: only robots fill it in
    const { data: room, error } = await db.rpc("form_allowed", { p_ip: (req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim() });
    if (error) { console.error("form_allowed failed", error.code); return reply(500, { error: "Lead not saved" }); }
    if (!room) return reply(429, { error: "Demasiados envíos. Intenta más tarde." });
    delete p.received_at; delete p.lead_type; p.source = "Embudo";
  }
  const { data, error } = await db.rpc("ingest_lead", { p });
  if (error) { console.error("ingest_lead failed", error.code); return reply(500, { error: "Lead not saved" }); }
  if (data.notice_id) {
    const job = mail(data.notice_id, p), rt = (globalThis as { EdgeRuntime?: { waitUntil(j: Promise<void>): void } }).EdgeRuntime;
    if (rt) rt.waitUntil(job); else await job;
  }
  if (form) return reply(data.result === "invalid" ? 422 : 201, data.result === "invalid" ? { error: "Revisa los datos", fields: ["phone"] } : { ok: true }); // never says whether the phone was known
  return reply(data.result === "invalid" ? 422 : data.result === "new" ? 201 : 200, { result: data.result, lead_id: data.lead_id });
});
