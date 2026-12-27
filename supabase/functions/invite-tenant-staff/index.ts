import { createClient } from "npm:@supabase/supabase-js@2";

const allowedOrigins = new Set([
  "https://hojreh38-accounting-preview.rahavard.workers.dev",
  "https://ideh-novin-hojreh38.onrender.com",
]);
const allowedOrigin = (req: Request) => {
  const origin = req.headers.get("Origin");
  const configuredOrigin = Deno.env.get("APP_ORIGIN");
  return origin && (allowedOrigins.has(origin) || origin === configuredOrigin) ? origin : null;
};
const headersFor = (req: Request) => {
  const origin = allowedOrigin(req);
  return {
    ...(origin ? { "Access-Control-Allow-Origin": origin } : {}),
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
};
const json = (req: Request, body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...headersFor(req), "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: headersFor(req) });
  if (req.method !== "POST") return json(req, { error: "Method not allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceKey) return json(req, { error: "Server configuration incomplete" }, 500);

  const authHeader = req.headers.get("Authorization");
  if (!authHeader?.startsWith("Bearer ")) return json(req, { error: "Authentication required" }, 401);

  const userClient = createClient(url, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const adminClient = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: authData, error: authError } = await userClient.auth.getUser();
  if (authError || !authData.user) return json(req, { error: "Invalid session" }, 401);

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json(req, { error: "Invalid JSON" }, 400); }

  const tenantId = typeof body.tenant_id === "string" ? body.tenant_id : "";
  const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
  const fullName = typeof body.full_name === "string" ? body.full_name.trim() : "";
  const roleCode = typeof body.role_code === "string" ? body.role_code : "";
  const isActive = body.is_active !== false;

  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(tenantId)
    || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
    || fullName.length < 2 || fullName.length > 120
    || !["accountant", "seller", "cashier", "warehouse", "custom"].includes(roleCode)) {
    return json(req, { error: "Invalid invitation details" }, 400);
  }

  const { data: membership, error: membershipError } = await userClient
    .from("tenant_memberships")
    .select("id")
    .eq("tenant_id", tenantId)
    .eq("user_id", authData.user.id)
    .eq("role_code", "manager")
    .eq("is_active", true)
    .maybeSingle();
  if (membershipError || !membership) return json(req, { error: "Only an active tenant manager can invite staff" }, 403);

  const { data: profile, error: profileError } = await userClient
    .from("staff_profiles")
    .select("is_active")
    .eq("tenant_id", tenantId)
    .eq("user_id", authData.user.id)
    .maybeSingle();
  if (profileError || !profile?.is_active) return json(req, { error: "Active staff profile required" }, 403);

  const redirectTo = Deno.env.get("INVITE_REDIRECT_URL") ?? allowedOrigin(req) ?? Deno.env.get("APP_ORIGIN");
  const inviteOptions = {
    data: { full_name: fullName, invited_tenant_id: tenantId },
    ...(redirectTo ? { redirectTo } : {}),
  };
  const { data: invited, error: inviteError } = await adminClient.auth.admin.inviteUserByEmail(email, inviteOptions);
  if (inviteError || !invited.user) return json(req, { error: inviteError?.message ?? "Invitation failed" }, 400);

  const { data: membershipId, error: attachError } = await userClient.rpc("upsert_tenant_staff", {
    p_tenant_id: tenantId,
    p_user_id: invited.user.id,
    p_full_name: fullName,
    p_role_code: roleCode,
    p_is_active: isActive,
  });

  if (attachError || !membershipId) {
    await adminClient.auth.admin.deleteUser(invited.user.id);
    return json(req, { error: attachError?.message ?? "Could not attach invited user to tenant" }, 409);
  }

  return json(req, { invited: true, membership_id: membershipId, email, message: "Invitation sent" }, 201);
});
