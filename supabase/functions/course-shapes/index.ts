// Course shapes: each hole's tee-to-green line and the greens, fairways,
// tees, bunkers and water around it, from OpenStreetMap, fetched once per
// course and shared by every player. The app draws them under a hole's
// shot traces, and draws its usual generic hole when there are none.
//
// The phone sends the course's name and its scorecard (number, par and
// yards of each hole). On the first request for a course this function:
//   1. finds golf courses by that name on OpenStreetMap (Nominatim),
//   2. fetches each one's mapped holes and shapes (Overpass, or the OSM
//      API when Overpass is busy),
//   3. keeps the one whose mapped holes match the scorecard's numbers, pars
//      and lengths, so a course with a common name is never mixed up,
// then saves the result in course_shapes. Every later request for that
// course, from anyone, is answered from the table without calling anything.
// A course with nothing mapped is saved as "none" and tried again after 14
// days, in case someone maps it. No AI is involved and nothing is counted
// against the player's AI limit.
//
// OpenStreetMap data is ODbL; the answer carries the course's OSM link and
// the app credits "© OpenStreetMap contributors" under the map.
//
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.

import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";
import { lookUp } from "./osm.ts";
import { CourseShapes, ScorecardHole } from "./shapes.ts";

const VERSION = "2026-12-20.1";

const MAX_COURSE_CHARS = 160;
const MAX_HOLES = 36;
// A course nobody has mapped is looked up again after this long.
const RETRY_NONE_DAYS = 14;
// Mapped courses are refreshed after this long, to pick up edits.
const REFRESH_DAYS = 180;

interface LookupRequest {
  course: string;
  holes: ScorecardHole[];
}

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function reply(status: number, body: unknown): Response {
  return new Response(JSON.stringify({ ...(body as object), version: VERSION }), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function fail(status: number, error: string, message: string): Response {
  return reply(status, { error, message });
}

function parse(body: unknown): LookupRequest | string {
  if (typeof body !== "object" || body === null) return "The request must be a JSON object.";
  const { course, holes } = body as Record<string, unknown>;
  if (typeof course !== "string" || course.trim().length === 0) return "course is missing.";
  if (course.length > MAX_COURSE_CHARS) return "course is too long.";
  if (!Array.isArray(holes) || holes.length === 0) return "holes are missing.";
  if (holes.length > MAX_HOLES) return "too many holes.";
  const parsed: ScorecardHole[] = [];
  for (const hole of holes) {
    const { number, par, yards } = (hole ?? {}) as Record<string, unknown>;
    if (typeof number !== "number" || !Number.isInteger(number) || number < 1 || number > MAX_HOLES) return "a hole number is wrong.";
    if (typeof yards !== "number" || !Number.isFinite(yards) || yards < 0 || yards > 1_000) return "a hole length is wrong.";
    parsed.push({ number, par: typeof par === "number" && Number.isInteger(par) ? par : null, yards });
  }
  return { course: course.trim().replace(/\s+/g, " "), holes: parsed };
}

/** The same key the app uses: whitespace collapsed, lowercased. */
function courseKey(name: string): string {
  return name.trim().replace(/\s+/g, " ").toLowerCase();
}

// MARK: - Cache

interface CachedRow {
  shapes: CourseShapes | null;
  created_at: string;
}

async function cached(admin: SupabaseClient, key: string): Promise<{ shapes: CourseShapes | null } | null> {
  const { data, error } = await admin.from("course_shapes").select("shapes, created_at").eq("course_key", key).maybeSingle();
  if (error) {
    console.error("cache read failed", error);
    return null;
  }
  const row = data as CachedRow | null;
  if (!row) return null;
  const ageDays = (Date.now() - Date.parse(row.created_at)) / 86_400_000;
  if (row.shapes === null && ageDays > RETRY_NONE_DAYS) return null;
  if (row.shapes !== null && ageDays > REFRESH_DAYS) return null;
  return { shapes: row.shapes };
}

// MARK: - Handler

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return fail(405, "method", "Use POST.");

  const supabaseURL = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseURL || !serviceKey) return fail(503, "not_configured", "Course maps aren't set up on the server yet.");

  const token = request.headers.get("Authorization")?.replace(/^Bearer\s+/i, "");
  if (!token) return fail(401, "signed_out", "Sign in to load course maps.");
  const admin = createClient(supabaseURL, serviceKey, { auth: { persistSession: false } });
  const { data: userData, error: userError } = await admin.auth.getUser(token);
  if (userError || !userData.user) return fail(401, "signed_out", "Sign in to load course maps.");

  let parsed: LookupRequest | string;
  try {
    parsed = parse(await request.json());
  } catch {
    parsed = "The request must be JSON.";
  }
  if (typeof parsed === "string") return fail(400, "bad_request", parsed);
  const ask = parsed;
  const key = courseKey(ask.course);

  const saved = await cached(admin, key);
  if (saved) return reply(200, { ...saved, cached: true });

  let shapes: CourseShapes | null;
  try {
    shapes = await lookUp(ask);
  } catch (error) {
    console.warn(`course-shapes ${VERSION}: ${error}`);
    return fail(503, "upstream", "OpenStreetMap didn't answer. Try again later.");
  }

  const { error: saveError } = await admin.from("course_shapes").upsert({
    course_key: key,
    course_name: ask.course,
    shapes,
    source: shapes?.source ?? null,
    created_at: new Date().toISOString(),
  });
  if (saveError) console.error("cache write failed", saveError);
  console.log(`course-shapes ${VERSION}: ${shapes ? `${shapes.holes.length} holes` : "none"} for a new course`);
  return reply(200, { shapes, cached: false });
});
