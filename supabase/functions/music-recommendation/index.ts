// Returns the regional aggregate for the arrangements the client asked about, so
// the client can blend it with its own global prior. The client already knows
// which ids it can play; this only ever echoes ids it was given.
//
// Nothing a player did individually, and no cohort size, is ever returned.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const CORS = {
  "content-type": "application/json",
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "apikey, authorization, content-type",
};

/** Weight of the regional aggregate: none below five installs, then n / (n + 20). */
const REGIONAL_SMOOTHING = 20;
const REGIONAL_THRESHOLD = 5;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: CORS });
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (request.method !== "POST") return json({ error: "method not allowed" }, 405);

  const body = await request.json().catch(() => null);
  if (!body || body.schemaVersion !== 1 || !Array.isArray(body.candidateIDs)) {
    return json({ error: "invalid request" }, 400);
  }

  const candidates: string[] = body.candidateIDs
    .filter((id: unknown): id is string => typeof id === "string" && id.length > 0 && id.length <= 80)
    .slice(0, 32);
  const region: string | null =
    typeof body.regionCode === "string" ? body.regionCode.slice(0, 8).toUpperCase() : null;

  const empty = {
    schemaVersion: 1,
    modelVersion: "v1",
    regionCode: region,
    regionalWeight: 0,
    tallies: {},
  };

  // Personalization off, no usable region, or nothing to recommend: the client's
  // own global mix decides and no region data is read.
  if (body.personalizationEnabled !== true || !region || candidates.length === 0) {
    return json(empty);
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );

  const { count } = await supabase
    .from("region_installations")
    .select("*", { count: "exact", head: true })
    .eq("region_code", region);

  const installations = count ?? 0;
  const weight = installations >= REGIONAL_THRESHOLD
    ? Math.min(1, installations / (installations + REGIONAL_SMOOTHING))
    : 0;

  // Below the threshold the client keeps its global mix; it learns from the
  // fifth distinct installation onward.
  if (weight === 0) return json(empty);

  const { data, error } = await supabase
    .from("recommendation_tallies")
    .select("arrangement_id, positive, negative")
    .eq("region_code", region)
    .in("arrangement_id", candidates);

  if (error) return json(empty);

  const tallies: Record<string, { positive: number; negative: number }> = {};
  for (const row of data ?? []) {
    if (!candidates.includes(row.arrangement_id)) continue;
    tallies[row.arrangement_id] = {
      positive: Number(row.positive) || 0,
      negative: Number(row.negative) || 0,
    };
  }

  return json({
    schemaVersion: 1,
    modelVersion: "v1",
    regionCode: region,
    regionalWeight: weight,
    tallies,
  });
});
