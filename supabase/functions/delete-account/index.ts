import { createClient } from "npm:@supabase/supabase-js@2";
import { createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT } from "npm:jose@6";

const bundle = "com.structacode.houseexpenses";
const issuer = "https://appleid.apple.com";
const appleKeys = createRemoteJWKSet(new URL(issuer + "/auth/keys"));
const fail = (status: number) => Response.json({ deleted: false }, { status });

function secret(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error("Missing server configuration");
  return value;
}

async function revokeApple(code: string, expectedSubject: string) {
  const key = await importPKCS8(secret("APPLE_AUTH_KEY").replace(/\\n/g, "\n"), "ES256");
  const clientSecret = await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: secret("APPLE_AUTH_KEY_ID") })
    .setIssuer(secret("APPLE_TEAM_ID")).setSubject(bundle).setAudience(issuer)
    .setIssuedAt().setExpirationTime("5m").sign(key);
  const post = (endpoint: string, values: Record<string, string>) =>
    fetch(issuer + endpoint, {
      method: "POST", redirect: "error",
      body: new URLSearchParams({ client_id: bundle, client_secret: clientSecret, ...values }),
    });
  const response = await post("/auth/token", { code, grant_type: "authorization_code" });
  if (!response.ok) return false;
  const result = await response.json();
  const { payload } = await jwtVerify(result.id_token, appleKeys, {
    issuer, audience: bundle, algorithms: ["RS256"],
  });
  if (payload.sub !== expectedSubject || !result.refresh_token) return false;
  return (await post("/auth/revoke", {
    token: result.refresh_token, token_type_hint: "refresh_token",
  })).ok;
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return fail(405);
  const bearer = request.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1];
  if (!bearer) return fail(401);
  try {
    const admin = createClient(secret("SUPABASE_URL"), secret("SUPABASE_SERVICE_ROLE_KEY"), {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    // Resolve identity from the verified bearer token, never a caller-supplied ID.
    const { data: { user }, error } = await admin.auth.getUser(bearer);
    if (error || !user || user.is_anonymous) return fail(401);
    const { data, error: claimsError } = await admin.auth.getClaims(bearer);
    const sessionId = data?.claims.session_id;
    if (claimsError || !sessionId || data?.claims.sub !== user.id) return fail(401);
    const fresh = await admin.rpc("recent_account_login", {
      subject_id: user.id, login_id: sessionId,
    });
    if (fresh.error || fresh.data !== true) return fail(403);
    const apple = user.identities?.find((i) => i.provider === "apple");
    if (apple || user.app_metadata.provider === "apple") {
      const { appleCode } = await request.json();
      const subject = apple?.identity_data?.sub;
      if (!subject || typeof appleCode !== "string" || !appleCode) return fail(422);
      try {
        if (!await revokeApple(appleCode, subject)) return fail(422);
      } catch { return fail(422); }
    }
    const deletion = await admin.auth.admin.deleteUser(user.id);
    if (deletion.error) return fail(500);
    return Response.json({ deleted: true });
  } catch {
    return fail(500);
  }
});
