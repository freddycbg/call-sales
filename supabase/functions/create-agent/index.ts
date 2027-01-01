// Lets the admin create an agent account. There is no public sign-up.
import { createClient } from "npm:@supabase/supabase-js@2";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type" };
const reply = (status: number, body: unknown) => Response.json(body, { status, headers: cors });
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = await req.json().catch(() => ({}));
  // First set-up only: works while the secret crm_setup exists in Vault. Delete it after creating the first admin.
  const setup = req.headers.get("x-setup-secret");
  const first = !!setup && (await db.rpc("check_secret", { p_name: "crm_setup", p_value: setup })).data === true;
  const { data: { user } } = first ? { data: { user: null } } : await db.auth.getUser((req.headers.get("authorization") ?? "").replace(/^Bearer /i, ""));
  const { data: me } = user ? await db.from("profiles").select("role,active").eq("id", user.id).single() : { data: null };
  if (!first && (!me?.active || me.role !== "admin")) return reply(403, { error: "No autorizado" });
  const { name, email, password } = json;
  if (!name || !email || typeof password !== "string" || password.length < 10) return reply(400, { error: "Nombre, correo y contraseña de 10 caracteres o más" });
  const { error: e1 } = await db.rpc("allow_account", { p_email: email, p_name: name, p_role: first ? "admin" : "agent" });
  if (e1) return reply(500, { error: "No se pudo autorizar la cuenta" });
  const { data, error } = await db.auth.admin.createUser({ email, password, email_confirm: true });
  if (error) return reply(400, { error: error.message });
  return reply(201, { id: data.user.id });
});
