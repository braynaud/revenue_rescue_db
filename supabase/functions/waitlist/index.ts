// Saves sign-ups from the one-page website, so it works without the service.
// The service has the same endpoint: revenue_rescue_service, routes/waitlist.ts.

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const MAX_PER_HOUR = 200; // for everyone together; stops a flood from filling the table

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

function table(query: string, init: RequestInit = {}) {
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  return fetch(`${Deno.env.get("SUPABASE_URL")}/rest/v1/waitlist?${query}`, {
    ...init,
    headers: { apikey: key, Authorization: `Bearer ${key}`, ...init.headers },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return reply(405, { error: "Use POST" });

  const body = await req.json().catch(() => null);

  // Hidden form field that people never see. Bots that fill it in are told it worked.
  if (body?.referral_note) return reply(201, { joined: true });

  const email = typeof body?.email === "string" ? body.email.trim().toLowerCase() : "";
  if (email.length > 254 || !EMAIL.test(email)) {
    return reply(400, { error: "Enter a valid email address" });
  }

  try {
    const hourAgo = new Date(Date.now() - 60 * 60 * 1000).toISOString();
    const recent = await table(`select=id&created_at=gte.${hourAgo}&limit=${MAX_PER_HOUR}`);
    if (!recent.ok) throw new Error(`Count failed: ${recent.status}`);
    if ((await recent.json()).length >= MAX_PER_HOUR) {
      return reply(429, { error: "Too many sign-ups. Try again later." });
    }

    // Same reply for an email that is already on the list, so nobody can use
    // this to find out who signed up.
    const saved = await table("on_conflict=email", {
      method: "POST",
      headers: { "Content-Type": "application/json", Prefer: "resolution=ignore-duplicates,return=minimal" },
      body: JSON.stringify({ email }),
    });
    if (!saved.ok) throw new Error(`Save failed: ${saved.status}`);
    return reply(201, { joined: true });
  } catch (err) {
    console.error("Failed to save waitlist email:", err instanceof Error ? err.message : err);
    return reply(500, { error: "Failed to join the waitlist" });
  }
});
