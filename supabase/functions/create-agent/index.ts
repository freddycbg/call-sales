// Lets the admin create an agent account. There is no public sign-up.
import { createClient } from "npm:@supabase/supabase-js@2";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type" };
const reply = (status: number, body: unknown) => Response.json(body, { status, headers: cors });
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const { data: { user } } = await db.auth.getUser((req.headers.get("authorization") ?? "").replace(/^Bearer /i, ""));
  const { data: me } = user ? await db.from("profiles").select("role,active").eq("id", user.id).single() : { data: null };
  if (!me?.active || me.role !== "admin") return reply(403, { error: "No autorizado" });
  const { name, email, password } = await req.json().catch(() => ({}));
  if (!name || !email || typeof password !== "string" || password.length < 10) return reply(400, { error: "Nombre, correo y contraseña de 10 caracteres o más" });
  const { data, error } = await db.auth.admin.createUser({ email, password, email_confirm: true, user_metadata: { name }, app_metadata: { crm_role: "agent" } });
  return error ? reply(400, { error: error.message }) : reply(201, { id: data.user.id });
});
