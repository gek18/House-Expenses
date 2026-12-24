import { createClient } from "npm:@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "npm:jose@6";
import { timingSafeEqual } from "node:crypto";

type Job = {
  id: string; token: string; event_id: string; attempts: number;
  house_id: string; user_id: string; actor: string; description: string;
  currency: string; amount: string; share: string | null;
  operation: "created" | "updated" | "deleted";
};

const project = "house-expenses-app";
const endpoint = "https://oauth2.googleapis.com/token";
const names: Record<string, string> = {
  TRY: "ليرة تركية", SYP: "ليرة سورية", USD: "دولار أمريكي", EUR: "يورو",
  JOD: "دينار أردني", SAR: "ريال سعودي", AED: "درهم إماراتي", KWD: "دينار كويتي",
  QAR: "ريال قطري", BHD: "دينار بحريني", OMR: "ريال عُماني",
};

function money(minor: string, currency: string, short = false) {
  const digits = ["JOD","KWD","OMR","BHD"].includes(currency) ? 3 : 2;
  const raw = minor.padStart(digits + 1, "0");
  const fraction = raw.slice(-digits).replace(/0+$/, "");
  const unit = short && currency === "TRY" ? "ليرة" : names[currency];
  return raw.slice(0, -digits) + (fraction ? "." + fraction : "") + " " + unit;
}

function message(j: Job) {
  const item = "«" + j.description + "»";
  const value = money(j.amount, j.currency);
  const share = j.share === null ? null : money(j.share, j.currency, true);
  const [title, body] = j.operation === "created"
    ? ["مصروف جديد 🧾", "سجّل " + j.actor + " مصروف " + item + " بقيمة " + value + ". حصتك " + share + "."]
    : j.operation === "deleted"
    ? ["تم حذف مصروف 🗑️", "حذف " + j.actor + " مصروف " + item + " بقيمة " + value + "."]
    : ["في تعديل على المصروف ✏️", "عدّل " + j.actor + " مصروف " + item + "، " +
      (share === null ? "وما عاد عليك حصة فيه." : "وصارت حصتك " + share + ".")];
  return {
    fid: j.token,
    notification: { title, body },
    data: { uid: j.user_id, houseId: j.house_id, kind: j.operation, eventId: j.event_id },
    android: { priority: "high", ttl: "3600s",
      notification: { tag: j.event_id, channel_id: "expenses", icon: "ic_receipt", sound: "default" } },
    apns: { headers: { "apns-push-type": "alert", "apns-priority": "10",
      "apns-collapse-id": j.event_id, "apns-expiration": String(Math.floor(Date.now()/1000)+3600) },
      payload: { aps: { sound: "default" } } },
  };
}

let cached: { token: string; until: number } | undefined;
async function accessToken() {
  if (cached && cached.until > Date.now()) return cached.token;
  const account = JSON.parse(Deno.env.get("FIREBASE_SERVICE_ACCOUNT") ?? "{}");
  if (account.project_id !== project || !account.client_email || !account.private_key) {
    throw new Error("Invalid FCM configuration");
  }
  const key = await importPKCS8(account.private_key, "RS256");
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256" }).setIssuer(account.client_email)
    .setAudience(endpoint).setIssuedAt().setExpirationTime("1h").sign(key);
  const response = await fetch(endpoint, {
    method: "POST", signal: AbortSignal.timeout(8000),
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  const data = await response.json();
  if (!response.ok || !data.access_token) throw new Error("FCM authorization failed");
  cached = { token: data.access_token, until: Date.now() + (data.expires_in - 120) * 1000 };
  return cached.token;
}

async function send(j: Job, bearer: string) {
  const response = await fetch("https://fcm.googleapis.com/v1/projects/" + project + "/messages:send", {
    method: "POST", signal: AbortSignal.timeout(8000),
    headers: { Authorization: "Bearer " + bearer, "Content-Type": "application/json" },
    body: JSON.stringify({ message: message(j) }),
  });
  const data = await response.json();
  if (response.ok) return "sent";
  if (response.status === 401) cached = undefined;
  if (data.error?.details?.some((entry: {errorCode?: string}) =>
    entry.errorCode === "UNREGISTERED")) return "unregistered";
  console.warn("FCM request failed", response.status);
  return "retry";
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response(null, {status:405});
  const encoder = new TextEncoder();
  const expected = encoder.encode(Deno.env.get("PUSH_HOOK_SECRET") ?? "");
  const supplied = encoder.encode(req.headers.get("x-push-hook") ?? "");
  if (expected.length < 32 || supplied.length !== expected.length || !timingSafeEqual(expected, supplied)) {
    return new Response(null, {status:401});
  }
  // Only the database selects recipients and content. Ignore the request body.
  try {
    const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      {auth:{persistSession:false,autoRefreshToken:false}});
    const {data,error} = await db.rpc("claim_expense_push");
    if (error) throw new Error("Claim failed");
    const jobs = data as Job[];
    if (!jobs.length) return new Response(null,{status:204});
    const bearer = await accessToken();
    let retries = 0;
    for (let i=0;i<jobs.length;i+=5) {
      await Promise.all(jobs.slice(i,i+5).map(async (job) => {
        const outcome = await send(job,bearer).catch(() => "retry");
        const {error} = await db.rpc("finish_expense_push", {
          job:job.id,attempt:job.attempts,outcome,
        });
        if (error || outcome === "retry") retries++;
      }));
    }
    return Response.json({processed:jobs.length,retries});
  } catch {
    console.error("Expense push unavailable. Check FCM secrets and database migration.");
    return new Response(null,{status:503});
  }
});
