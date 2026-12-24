import { createClient } from "npm:@supabase/supabase-js@2";
import { decodeJwt, importPKCS8, SignJWT } from "npm:jose@6";
import { timingSafeEqual } from "node:crypto";

const bundle = "com.structacode.houseexpenses";
const appleGroup = "22752903";
const products = new Set(["personal_monthly","house4_monthly","house6_monthly","house8_monthly"]);
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
type Store = "android" | "ios";
type Purchase = {
  key: string; product: string; original: string; expiry: number;
  linked?: string; revisit: boolean; acknowledge?: () => Promise<void>;
};
type Check = { store: Store; proof: string; sandbox: boolean };
function requireValue(value: unknown): asserts value {
  if (!value) throw new Error("invalid_receipt");
}
function secret(name: string) {
  const value = Deno.env.get(name);
  if (!value) throw new Error("unavailable");
  return value;
}
const db = createClient(secret("SUPABASE_URL"), secret("SUPABASE_SERVICE_ROLE_KEY"), {
  auth:{autoRefreshToken:false,persistSession:false},
});
async function rpc(name: string, params: Record<string,unknown> = {}) {
  const {data,error} = await db.rpc(name,params);
  if (error) throw new Error(error.message);
  return data;
}
const api = (url:string, token:string, post=false) => fetch(url,{
  signal:AbortSignal.timeout(8500),redirect:"error",
  method:post?"POST":"GET",
  headers:{Authorization:"Bearer "+token,"Content-Type":"application/json"},
  body:post?"{}":undefined,
});
let oauth: {value:string;until:number}|undefined;
async function googleToken() {
  if (oauth && oauth.until>Date.now()) return oauth.value;
  const account = JSON.parse(secret("PLAY_SERVICE_ACCOUNT"));
  const url = "https://oauth2.googleapis.com/token";
  const key = await importPKCS8(account.private_key,"RS256");
  const assertion = await new SignJWT({scope:"https://www.googleapis.com/auth/androidpublisher"})
    .setProtectedHeader({alg:"RS256"}).setIssuer(account.client_email).setAudience(url)
    .setIssuedAt().setExpirationTime("1h").sign(key);
  const res = await fetch(url,{method:"POST",signal:AbortSignal.timeout(8500),
    body:new URLSearchParams({assertion,grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer"})});
  if(!res.ok) throw new Error("unavailable");
  const data = await res.json();
  requireValue(data.access_token);
  oauth = {value:data.access_token,until:Date.now()+(data.expires_in-120)*1000};
  return oauth.value;
}
async function google(proof:string, sandbox:boolean):Promise<Purchase>{
  requireValue(/^[A-Za-z0-9._~:+/=-]{10,4096}$/.test(proof));
  const bearer=await googleToken();
  const root="https://androidpublisher.googleapis.com/androidpublisher/v3/applications/"+bundle+"/purchases/";
  const id=encodeURIComponent(proof);
  const response=await api(root+"subscriptionsv2/tokens/"+id,bearer);
  if(!response.ok) throw new Error("store_lookup");
  const record=await response.json();
  requireValue(Boolean(record.testPurchase)===sandbox);
  const state=record.subscriptionState;
  if(state==="SUBSCRIPTION_STATE_PENDING") throw new Error("pending");
  const valid=["SUBSCRIPTION_STATE_ACTIVE","SUBSCRIPTION_STATE_CANCELED","SUBSCRIPTION_STATE_IN_GRACE_PERIOD"].includes(state);
  const items=record.lineItems;
  requireValue(items?.length===1);
  const item=items[0];
  requireValue(item.autoRenewingPlan && products.has(item.productId));
  const expiry=Date.parse(item.expiryTime);
  requireValue(!valid || Number.isFinite(expiry));
  return {
    key:record.externalAccountIdentifiers?.obfuscatedExternalAccountId,
    product:item.productId,original:proof,linked:record.linkedPurchaseToken,
    expiry:valid?expiry:0,
    revisit:["SUBSCRIPTION_STATE_PAUSED","SUBSCRIPTION_STATE_ON_HOLD"].includes(state) ||
      (valid && expiry<=Date.now()),
    acknowledge:record.acknowledgementState==="ACKNOWLEDGEMENT_STATE_PENDING"?async()=>{
      const ack=await api(root+"subscriptions/"+item.productId+"/tokens/"+id+":acknowledge",bearer,true);
      if(!ack.ok) throw new Error("acknowledgement");
    }:undefined,
  };
}
async function appleToken(){
  const key=await importPKCS8(secret("APPLE_IAP_KEY").replace(/\\n/g,"\n"),"ES256");
  return await new SignJWT({bid:bundle})
    .setProtectedHeader({alg:"ES256",kid:secret("APPLE_IAP_KEY_ID"),typ:"JWT"})
    .setIssuer(secret("APPLE_IAP_ISSUER_ID")).setAudience("appstoreconnect-v1")
    .setIssuedAt().setExpirationTime("5m").sign(key);
}
async function apple(proof:string,sandbox:boolean):Promise<Purchase>{
  requireValue(/^\d{1,32}$/.test(proof));
  const root=sandbox?"https://api.storekit-sandbox.apple.com":"https://api.storekit.apple.com";
  const bearer=await appleToken();
  async function read(path:string){
    const response=await api(root+"/inApps/v1/"+path,bearer);
    if(!response.ok) throw new Error("store_lookup");
    return await response.json();
  }
  // Decode only JWS returned directly by Apple's authenticated HTTPS API.
  // The client supplies a numeric lookup ID, never the transaction payload.
  const initial=decodeJwt((await read("transactions/"+proof)).signedTransactionInfo);
  const original=initial.originalTransactionId;
  const environment=sandbox?"Sandbox":"Production";
  requireValue(initial.bundleId===bundle && initial.environment===environment &&
    initial.transactionId===proof && typeof original==="string" && /^\d+$/.test(original));
  const statuses=await read("subscriptions/"+original);
  requireValue(statuses.bundleId===bundle && statuses.environment===environment);
  for(const group of statuses.data){
    if(String(group.subscriptionGroupIdentifier)!==appleGroup) continue;
    for(const line of group.lastTransactions){
      if(line.originalTransactionId!==original) continue;
      const tx=decodeJwt(line.signedTransactionInfo);
      const accountToken=tx.appAccountToken??initial.appAccountToken;
      requireValue(tx.bundleId===bundle && tx.environment===environment &&
        tx.originalTransactionId===original && tx.inAppOwnershipType==="PURCHASED" &&
        typeof tx.productId==="string" && products.has(tx.productId) &&
        typeof accountToken==="string");
      const renewal=line.status===4 ? decodeJwt(line.signedRenewalInfo) : null;
      if(renewal) requireValue(renewal.originalTransactionId===original && renewal.environment===environment);
      const expiry=renewal ? renewal.gracePeriodExpiresDate : tx.expiresDate;
      const valid=(line.status===1 || line.status===4) && !tx.revocationDate && !tx.isUpgraded;
      requireValue(!valid || typeof expiry==="number");
      return {key:accountToken.toLowerCase(),product:tx.productId,original,
        expiry:valid?Number(expiry):0,revisit:line.status===3 || (valid && Number(expiry)<=Date.now())};
    }
  }
  throw new Error("invalid_receipt");
}

async function verify(who:string|null,check:Check){
  const started=new Date().toISOString();
  const {store,proof,sandbox}=check;
  const p=store==="ios"?await apple(proof,sandbox):await google(proof,sandbox);
  requireValue(uuid.test(p.key) && products.has(p.product));
  const active=await rpc("apply_store_purchase",{
    who,store,account_key:p.key,receipt:p.original,product:p.product,
    until_at:new Date(p.expiry).toISOString(),testing:sandbox,linked:p.linked??null,
    revisit:p.revisit,started,
  });
  let acknowledged=true;
  if(active && p.acknowledge){
    try{await p.acknowledge();}
    catch{
      acknowledged=false;
      await db.from("subscriptions").update({check_after:new Date().toISOString()})
        .eq("platform",store).eq("store_ref",p.original);
    }
  }
  return {active,acknowledged};
}

function internal(req:Request){
  const utf8=new TextEncoder();
  const actual=utf8.encode(req.headers.get("x-billing-hook")??"");
  const expected=utf8.encode(Deno.env.get("BILLING_HOOK_SECRET")??"");
  return expected.length>=32 && actual.length===expected.length && timingSafeEqual(actual,expected);
}
Deno.serve(async(req)=>{
  if(req.method!=="POST") return new Response(null,{status:405});
  try{
    const mode=secret("BILLING_MODE");
    if(mode!=="sandbox" && mode!=="production") throw new Error("unavailable");
    const sandbox=mode==="sandbox";
    if(internal(req)){
      const jobs=await rpc("claim_store_checks") as Check[];
      let deferred=0;
      for(let i=0;i<jobs.length;i+=5){
        await Promise.all(jobs.slice(i,i+5).map(async(job)=>{
          if(job.sandbox!==sandbox) return;
          try{await verify(null,job);}catch{deferred++;}
        }));
      }
      return Response.json({checked:jobs.length,deferred});
    }
    const auth=req.headers.get("authorization")??"";
    if(!auth.startsWith("Bearer ")) return new Response(null,{status:401});
    const {data:{user},error}=await db.auth.getUser(auth.slice(7));
    if(error || !user || user.is_anonymous || !user.email_confirmed_at) return new Response(null,{status:401});
    const body=await req.json();
    const store=body.platform;
    requireValue(store==="ios" || store==="android");
    if(body.action==="begin"){
      requireValue(products.has(body.product) && uuid.test(body.houseId));
      const prior=body.previousReceipt??null;
      requireValue(prior===null || (store==="android" && typeof prior==="string" &&
        /^[A-Za-z0-9._~:+/=-]{10,4096}$/.test(prior)));
      // Don't open the purchase sheet with missing server credentials.
      if(store==="android") await googleToken(); else await appleToken();
      const binding=await rpc("begin_store_purchase",{
        who:user.id,target:body.houseId,store,product:body.product,testing:sandbox,previous_receipt:prior,
      });
      return Response.json({binding});
    }
    requireValue(body.action==="verify" && typeof body.proof==="string");
    return Response.json(await verify(user.id,{store,proof:body.proof,sandbox}));
  }catch(e){
    const known=["checkout_busy","need_residents","already_covered","other_home","other_store","restore_first","wrong_owner","pending","unavailable"];
    const code=e instanceof Error && known.includes(e.message)?e.message:"verification_failed";
    return Response.json({code},{status:code==="unavailable"?503:409});
  }
});
