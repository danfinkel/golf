// Finding a course on OpenStreetMap and fetching its holes and shapes.

import {
  buildShapes,
  CourseShapes,
  Element,
  fromOsmApi,
  fromOverpass,
  isConvincing,
  courseFit,
  LatLon,
  nameWords,
  ScorecardHole,
  searchNames,
} from "./shapes.ts";

// Nominatim, Overpass and the OSM API ask users to identify themselves.
const USER_AGENT = "GolfDash-course-shapes/1.0 (https://github.com/danfinkel/golf)";
const LOOKUP_TIMEOUT_MS = 10_000;
const OVERPASS_TIMEOUT_MS = 25_000;
const MAX_CANDIDATES = 4;
// Around the course's outline, so tees and greens on its edge are included.
const PAD_DEGREES = 0.0015;
const OVERPASS_SERVERS = ["https://overpass-api.de/api/interpreter", "https://overpass.private.coffee/api/interpreter"];

/** Every OpenStreetMap service failed; nothing is saved so the next request tries again. */
export class Unreachable extends Error {}

async function fetchJSON(url: string, init: RequestInit = {}, timeout = LOOKUP_TIMEOUT_MS): Promise<unknown> {
  const response = await fetch(url, {
    ...init,
    headers: { "User-Agent": USER_AGENT, "Accept": "application/json", ...(init.headers ?? {}) },
    signal: AbortSignal.timeout(timeout),
  });
  if (!response.ok) throw new Error(`${new URL(url).hostname} ${response.status}`);
  return await response.json();
}

interface Candidate {
  name: string;
  /** How many of the course name's distinctive words its name has. */
  words: number;
  osmURL: string;
  /** south, west, north, east */
  bbox: [number, number, number, number];
  /** The course's outer outlines, when OpenStreetMap has it as an area. */
  outline: LatLon[][] | null;
}

// A course mapped only as a point gets a box this many degrees each way.
const POINT_HALF_DEGREES = 0.006;

/** The outer rings of a GeoJSON Polygon or MultiPolygon, as lat/lon. */
function outlineOf(geojson: { type?: string; coordinates?: unknown } | undefined): LatLon[][] | null {
  const toRing = (ring: number[][]) => ring.map(([lon, lat]) => ({ lat, lon }));
  if (geojson?.type === "Polygon") return [toRing((geojson.coordinates as number[][][])[0])];
  if (geojson?.type === "MultiPolygon") return (geojson.coordinates as number[][][][]).map((polygon) => toRing(polygon[0]));
  return null;
}

/**
 * Golf courses on OpenStreetMap whose name shares a distinctive word with
 * the course, trying the names from `searchNames` in turn.
 */
async function findCourses(course: string): Promise<Candidate[]> {
  const words = nameWords(course);
  const found = new Map<string, Candidate>();
  for (const name of searchNames(course)) {
    const url = `https://nominatim.openstreetmap.org/search?format=jsonv2&limit=10&polygon_geojson=1&polygon_threshold=0.00005&q=${encodeURIComponent(name)}`;
    type Result = {
      osm_type?: string;
      osm_id?: number;
      type?: string;
      name?: string;
      boundingbox?: string[];
      geojson?: { type?: string; coordinates?: unknown };
    };
    const results = (await fetchJSON(url)) as Result[];
    for (const r of results) {
      if (r.type !== "golf_course" || !r.osm_type || !r.osm_id || r.boundingbox?.length !== 4) continue;
      const lower = (r.name ?? "").toLowerCase().normalize("NFC");
      const shared = words.filter((w) => lower.includes(w)).length;
      if (words.length > 0 && shared === 0) continue;
      let [south, north, west, east] = r.boundingbox.map(Number);
      if (![south, north, west, east].every(Number.isFinite)) continue;
      const outline = outlineOf(r.geojson);
      if (!outline) {
        // Only a point: look at the area around it.
        const lat = (south + north) / 2, lon = (west + east) / 2;
        const lonHalf = POINT_HALF_DEGREES / Math.max(0.2, Math.cos(lat * Math.PI / 180));
        [south, north, west, east] = [lat - POINT_HALF_DEGREES, lat + POINT_HALF_DEGREES, lon - lonHalf, lon + lonHalf];
      }
      const osmURL = `https://www.openstreetmap.org/${r.osm_type}/${r.osm_id}`;
      found.set(osmURL, { name: r.name ?? course, words: shared, osmURL, bbox: [south, west, north, east], outline });
    }
    if (found.size > 0) break;
    await new Promise((resolve) => setTimeout(resolve, 1_100)); // Nominatim: one request a second
  }
  // Closest names first; the scorecard decides between them.
  return [...found.values()].sort((a, b) => b.words - a.words).slice(0, MAX_CANDIDATES);
}

function padded(bbox: Candidate["bbox"]): Candidate["bbox"] {
  const [s, w, n, e] = bbox;
  return [s - PAD_DEGREES, w - PAD_DEGREES, n + PAD_DEGREES, e + PAD_DEGREES];
}

/** The course area's holes and shapes: Overpass first, then the OSM API's map call. */
async function fetchElements(bbox: Candidate["bbox"]): Promise<Element[]> {
  const [s, w, n, e] = padded(bbox).map((v) => v.toFixed(6));
  const box = `${s},${w},${n},${e}`;
  const query = `[out:json][timeout:25];
(
  way["golf"="hole"](${box});
  way["golf"~"^(green|fairway|tee|bunker|water_hazard|lateral_water_hazard)$"](${box});
  relation["golf"~"^(green|fairway|tee|bunker|water_hazard|lateral_water_hazard)$"](${box});
  way["natural"="water"](${box});
  relation["natural"="water"](${box});
);
out geom;`;
  const errors: string[] = [];
  for (const server of OVERPASS_SERVERS) {
    try {
      const body = await fetchJSON(server, {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({ data: query }).toString(),
      }, OVERPASS_TIMEOUT_MS) as { elements?: unknown[]; remark?: string };
      if (body.remark && /error|timed out/i.test(body.remark)) throw new Error(`overpass: ${body.remark.slice(0, 120)}`);
      return fromOverpass(body as Parameters<typeof fromOverpass>[0]);
    } catch (error) {
      errors.push(String(error));
    }
  }
  try {
    const body = await fetchJSON(`https://api.openstreetmap.org/api/0.6/map.json?bbox=${w},${s},${e},${n}`, {}, OVERPASS_TIMEOUT_MS);
    return fromOsmApi(body as Parameters<typeof fromOsmApi>[0]);
  } catch (error) {
    errors.push(String(error));
  }
  throw new Unreachable(errors.join("; "));
}

/** The mapped course that matches the scorecard, or null when none does. */
export async function lookUp(ask: { course: string; holes: ScorecardHole[] }): Promise<CourseShapes | null> {
  const candidates = await findCourses(ask.course);
  let best: { shapes: CourseShapes; consistent: number } | null = null;
  let reached = candidates.length === 0;
  for (const candidate of candidates) {
    let elements: Element[];
    try {
      elements = await fetchElements(candidate.bbox);
      reached = true;
    } catch (error) {
      console.warn(`course-shapes: ${candidate.osmURL}: ${error}`);
      continue;
    }
    const [s, w, n, e] = candidate.bbox;
    const shapes = buildShapes(elements, { lat: (s + n) / 2, lon: (w + e) / 2 }, candidate.osmURL, candidate.outline);
    const fit = courseFit(shapes, ask.holes);
    console.log(`course-shapes: ${candidate.osmURL} "${candidate.name}": ${shapes.holes.length} holes, ` +
      `${shapes.features.length} shapes, ${fit.matched} fit, ${fit.consistent} steady`);
    if (isConvincing(fit, ask.holes) && (!best || fit.consistent > best.consistent)) best = { shapes, consistent: fit.consistent };
  }
  if (!reached) throw new Unreachable("no OpenStreetMap service answered");
  return best?.shapes ?? null;
}
