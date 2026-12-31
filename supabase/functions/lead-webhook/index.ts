// Receives one hot lead as JSON or form data. The caller must send the secret in the x-webhook-secret header.
import { createClient } from "npm:@supabase/supabase-js@2";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const hash = async (s: string) => new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)));
const same = async (a: string, b: string) => { const [x, y] = await Promise.all([hash(a), hash(b)]); let d = 0; x.forEach((v, i) => d |= v ^ y[i]); return d === 0; };
const reply = (status: number, body: unknown) => Response.json(body, { status });
// Accepted field names, in English and Spanish.
const NAMES: Record<string, string[]> = {
  name: ["name", "nombre", "full_name"], phone: ["phone", "telefono", "teléfono", "phone_number"], email: ["email", "correo"],
  city: ["city", "ciudad"], state: ["state", "estado"], zip: ["zip", "zip_code", "codigo_postal"], lang: ["lang", "language", "idioma"],
  legal_status: ["legal_status", "estatus_legal"], received_at: ["received_at", "created_time", "fecha_hora"], lead_type: ["lead_type", "tipo"], source: ["source", "fuente"], test: ["test", "prueba"],
};
Deno.serve(async (req) => {
  if (req.method !== "POST") return reply(405, { error: "Use POST" });
  const secret = Deno.env.get("LEAD_WEBHOOK_SECRET");
  if (!secret || !(await same(req.headers.get("x-webhook-secret") ?? "", secret))) return reply(401, { error: "Unauthorized" });
  let raw: Record<string, unknown>;
  try {
    raw = (req.headers.get("content-type") ?? "").includes("json") ? await req.json() : Object.fromEntries(await req.formData());
  } catch { return reply(400, { error: "Invalid body" }); }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return reply(400, { error: "Send one lead" });
  const p: Record<string, string> = {};
  for (const [k, names] of Object.entries(NAMES)) for (const n of names) if (raw[n] != null && raw[n] !== "") { p[k] = String(raw[n]); break; }
  const { data, error } = await db.rpc("ingest_lead", { p });
  if (error) { console.error("ingest_lead failed", error.code); return reply(500, { error: "Lead not saved" }); }
  return reply(data.result === "invalid" ? 422 : data.result === "new" ? 201 : 200, data);
});
