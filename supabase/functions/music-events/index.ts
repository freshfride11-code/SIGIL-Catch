// Accepts batched recommendation events. The client sends only which
// arrangement was chosen or started, the coarse region it was sent from, the app
// version and a pseudonymous installation token. A score, a run's failure
// reason, a device model or anything ad-related is rejected rather than stored.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const CORS = {
  "content-type": "application/json",
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "apikey, authorization, content-type",
};

const ALLOWED = new Set([
  "recommendation_requested",
  "arrangement_selected",
  "playback_started",
  "arrangement_skipped",
  "playback_milestone",
]);

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: CORS });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (request.method !== "POST") return json({ error: "method not allowed" }, 405);

  const body = await request.json().catch(() => null);
  const events = Array.isArray(body?.events) ? body.events.slice(0, 40) : [];
  if (events.length === 0) return json({ accepted: 0 });

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );

  let accepted = 0;
  for (const event of events) {
    if (typeof event?.arrangementID !== "string" || event.arrangementID.length > 80) continue;
    if (!ALLOWED.has(event.event)) continue;
    if (typeof event.installationToken !== "string") continue;
    if (event.installationToken.length < 8 || event.installationToken.length > 64) continue;
    const region = typeof event.regionCode === "string" ? event.regionCode.slice(0, 8).toUpperCase() : null;

    const { error } = await supabase.rpc("record_recommendation_event", {
      p_installation: event.installationToken,
      p_region: region,
      p_arrangement: event.arrangementID,
      p_event: event.event,
      // Only an explicit "keep this mix" or "skip this" would move these; the
      // game never reports a missed tile, a low score or a death as dislike.
      p_positive: Number(event.liked) === 1 ? 1 : 0,
      p_negative: Number(event.skipped) === 1 ? 1 : 0,
    });
    if (!error) accepted += 1;
  }

  return json({ accepted });
});
