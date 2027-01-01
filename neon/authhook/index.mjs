// Nyumba Dashboard sign-up check (Neon Function "authhook").
// Neon Auth calls this before creating any account (the user.before_create webhook).
// It only allows emails that have an approved, unexpired invite, so nobody gets an
// account without an admin's approval. Other events are acknowledged and ignored.
import crypto from "node:crypto";

const REJECT = {
  allowed: false,
  error_code: "INVITE_REQUIRED",
  error_message: "Nyumba Dashboard accounts are by invitation. Request access on the front page and you'll get an invite link once approved.",
};

let jwks = null;
async function publicKey(kid) {
  if (!jwks || !jwks.keys.some((k) => k.kid === kid)) {
    const res = await fetch(`${process.env.NEON_AUTH_BASE_URL}/.well-known/jwks.json`);
    jwks = await res.json();
  }
  const jwk = jwks.keys.find((k) => k.kid === kid);
  if (!jwk) throw new Error(`Key ${kid} not found`);
  return crypto.createPublicKey({ key: jwk, format: "jwk" });
}

// Detached JWS over base64url(timestamp + "." + base64url(body)), signed with Ed25519.
async function verify(rawBody, h) {
  const sig = h["neon-better-auth-signature"], kid = h["neon-better-auth-signature-kid"], ts = h["neon-better-auth-timestamp"];
  if (!sig || !kid || !ts) throw new Error("Missing signature headers");
  if (Math.abs(Date.now() - Number(ts)) > 5 * 60 * 1000) throw new Error("Stale request");
  const [headerB64, empty, sigB64] = sig.split(".");
  if (empty !== "") throw new Error("Expected detached JWS");
  const payloadB64 = Buffer.from(rawBody, "utf8").toString("base64url");
  const signingInput = `${headerB64}.${Buffer.from(`${ts}.${payloadB64}`, "utf8").toString("base64url")}`;
  const ok = crypto.verify(null, Buffer.from(signingInput), await publicKey(kid), Buffer.from(sigB64, "base64url"));
  if (!ok) throw new Error("Bad signature");
  return JSON.parse(rawBody);
}

// One query over Neon's HTTP endpoint, the same one the serverless driver uses.
async function inviteAllows(email) {
  const url = new URL(process.env.DATABASE_URL);
  const endpoint = `https://${url.hostname.replace(/^[^.]+\./, "api.")}/sql`;
  const res = await fetch(endpoint, {
    method: "POST",
    headers: { "Neon-Connection-String": process.env.DATABASE_URL, "Content-Type": "application/json" },
    body: JSON.stringify({ query: "select public.invite_allows($1) as ok", params: [email] }),
  });
  if (!res.ok) throw new Error(`Database answered ${res.status}`);
  const out = await res.json();
  const v = out.rows && out.rows[0] && out.rows[0].ok;
  return v === true || v === "t" || v === "true";
}

export default {
  async fetch(request) {
    if (request.method !== "POST") return new Response("Nyumba Dashboard sign-up check", { status: 200 });
    const rawBody = await request.text();
    let event;
    try {
      event = await verify(rawBody, Object.fromEntries(request.headers));
    } catch {
      return new Response("Invalid signature", { status: 401 });
    }
    if (event.event_type !== "user.before_create") return new Response(null, { status: 200 });
    const user = event.user || {};
    if (user.is_anonymous) return Response.json({ allowed: true });
    const email = String(user.email || "").trim().toLowerCase();
    if (!email) return Response.json(REJECT);
    try {
      return Response.json((await inviteAllows(email)) ? { allowed: true } : REJECT);
    } catch {
      // A 5xx is retried by Neon; if it keeps failing the sign-up is refused, never allowed.
      return new Response("Check failed", { status: 503 });
    }
  },
};
