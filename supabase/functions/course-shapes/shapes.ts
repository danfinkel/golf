// Turning OpenStreetMap elements into the shapes the app draws, and
// picking which mapped course matches a scorecard. Pure functions, so they
// can be tested without the network (shapes_test.ts).

export type Kind = "water" | "fairway" | "tee" | "green" | "bunker";
export type Pair = [number, number];

export interface HoleLine {
  ref: string;
  par: number | null;
  line: Pair[];
}

export interface Feature {
  kind: Kind;
  ring: Pair[];
}

/** What the app decodes as `CourseShapes`: meters east and north of a point near the course. */
export interface CourseShapes {
  holes: HoleLine[];
  features: Feature[];
  source: string | null;
}

export interface ScorecardHole {
  number: number;
  par: number | null;
  yards: number;
}

export interface LatLon {
  lat: number;
  lon: number;
}

/** A way or relation member as lat/lon points, with the element's tags. */
export interface Element {
  tags: Record<string, string>;
  /** Each part's points; a way has one, a multipolygon one per outer ring. */
  parts: LatLon[][];
  /** "way" for a line or area, "relation" for a multipolygon. */
  type: "way" | "relation";
}

const YARDS_PER_METER = 1.0936132983;
const SIMPLIFY_METERS = 0.5;
const MAX_RING_POINTS = 400;
const MAX_FEATURE_METERS = 1_500;

export function kindOf(tags: Record<string, string>): Kind | null {
  switch (tags.golf) {
    case "green":
      return "green";
    case "fairway":
      return "fairway";
    case "tee":
      return "tee";
    case "bunker":
      return "bunker";
    case "water_hazard":
    case "lateral_water_hazard":
      return "water";
  }
  if (tags.natural === "water") return "water";
  return null;
}

/** The number in a hole's ref: "7", "07" and "Hole 7" are all 7. */
export function holeNumber(ref: string): number | null {
  const match = ref.match(/\d+/);
  return match ? Number(match[0]) : null;
}

/** Meters east and north of `origin`; accurate to well under a meter across a course. */
export function projector(origin: LatLon): (p: LatLon) => Pair {
  const rad = Math.PI / 180;
  const lat = origin.lat * rad;
  const perLat = 111_132.954 - 559.822 * Math.cos(2 * lat) + 1.175 * Math.cos(4 * lat);
  const perLon = 111_412.84 * Math.cos(lat) - 93.5 * Math.cos(3 * lat);
  return (p) => [(p.lon - origin.lon) * perLon, (p.lat - origin.lat) * perLat];
}

function distance(a: Pair, b: Pair): number {
  return Math.hypot(a[0] - b[0], a[1] - b[1]);
}

/** Douglas–Peucker: drops points within `tolerance` meters of the line through their neighbours. */
export function simplify(points: Pair[], tolerance = SIMPLIFY_METERS): Pair[] {
  if (points.length <= 2) return points;
  const keep = new Array(points.length).fill(false);
  keep[0] = keep[points.length - 1] = true;
  const stack: [number, number][] = [[0, points.length - 1]];
  while (stack.length > 0) {
    const [start, end] = stack.pop()!;
    const a = points[start], b = points[end];
    const length = distance(a, b);
    let worst = -1, worstGap = 0;
    for (let i = start + 1; i < end; i++) {
      const p = points[i];
      const gap = length < 1e-9
        ? distance(p, a)
        : Math.abs((b[0] - a[0]) * (a[1] - p[1]) - (a[0] - p[0]) * (b[1] - a[1])) / length;
      if (gap > worstGap) {
        worst = i;
        worstGap = gap;
      }
    }
    if (worst >= 0 && worstGap > tolerance) {
      keep[worst] = true;
      stack.push([start, worst], [worst, end]);
    }
  }
  return points.filter((_, i) => keep[i]);
}

const round1 = (p: Pair): Pair => [Math.round(p[0] * 10) / 10, Math.round(p[1] * 10) / 10];

function lineLength(line: Pair[]): number {
  let total = 0;
  for (let i = 1; i < line.length; i++) total += distance(line[i - 1], line[i]);
  return total;
}

/** Whether a point is inside any of the outlines (even-odd rule). */
export function inside(p: LatLon, outlines: LatLon[][]): boolean {
  let count = 0;
  for (const ring of outlines) {
    for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      const a = ring[i], b = ring[j];
      if ((a.lat > p.lat) !== (b.lat > p.lat) && p.lon < (b.lon - a.lon) * (p.lat - a.lat) / (b.lat - a.lat) + a.lon) count++;
    }
  }
  return count % 2 === 1;
}

/**
 * The course's shapes in meters around `origin`. Open outlines and stray
 * points are left out. With the course's `outline`, only holes whose middle
 * is inside it are kept, so a neighbouring course's hole 7 isn't mistaken
 * for this one's; greens and bunkers nearby are kept either way.
 */
export function buildShapes(elements: Element[], origin: LatLon, source: string | null, outline: LatLon[][] | null = null): CourseShapes {
  const project = projector(origin);
  const holes: HoleLine[] = [];
  const features: Feature[] = [];
  const seen = new Set<string>();

  for (const element of elements) {
    const tags = element.tags ?? {};
    if (tags.golf === "hole" && element.type === "way") {
      const ref = (tags.ref ?? "").trim();
      const points = element.parts[0]?.map(project) ?? [];
      if (!ref || holeNumber(ref) === null || points.length < 2) continue;
      if (outline && outline.length > 0) {
        const line = element.parts[0];
        const middle = line[Math.floor(line.length / 2)];
        const ends = [line[0], line[line.length - 1]];
        if (![middle, ...ends].some((p) => inside(p, outline))) continue;
      }
      const par = Number.parseInt(tags.par ?? "", 10);
      holes.push({ ref, par: Number.isFinite(par) ? par : null, line: simplify(points).map(round1) });
      continue;
    }
    const kind = kindOf(tags);
    if (!kind) continue;
    for (const part of element.parts) {
      if (part.length < 4) continue;
      const first = part[0], last = part[part.length - 1];
      if (first.lat !== last.lat || first.lon !== last.lon) continue; // not a closed outline
      let ring = simplify(part.map(project));
      ring = ring.slice(0, -1); // the app closes rings itself
      if (ring.length < 3 || ring.length > MAX_RING_POINTS) continue;
      const xs = ring.map((p) => p[0]), ys = ring.map((p) => p[1]);
      if (Math.max(...xs) - Math.min(...xs) > MAX_FEATURE_METERS || Math.max(...ys) - Math.min(...ys) > MAX_FEATURE_METERS) continue;
      const rounded = ring.map(round1);
      const key = `${kind}:${JSON.stringify(rounded)}`;
      if (seen.has(key)) continue;
      seen.add(key);
      features.push({ kind, ring: rounded });
    }
  }
  return { holes, features, source };
}

/**
 * Whether a mapped hole's length fits the one played: the same test the app
 * uses before drawing a hole (HoleOverlayBuilder.lengthsAgree). Holes are
 * often mapped from the back tees, so a mapped hole may be up to 45%
 * longer; one more than 15% shorter is a different hole. Within 45 yards
 * always fits.
 */
export function lengthsAgree(mapped: number, played: number): boolean {
  const gap = mapped - played;
  if (Math.abs(gap) <= 45) return true;
  return gap > 0 ? mapped <= played * 1.45 : mapped >= played * 0.85;
}

/** The usual ratio of a hole mapped from the back tees to one played from the middle. */
export const TYPICAL_RATIO = 1.12;

/**
 * How well the mapped holes fit the scorecard. For each scorecard hole,
 * the mapped hole with its number and par whose length fits best; the
 * right course has its holes mapped from one set of tees, so their
 * lengths run a steady ratio to the ones played. `consistent` counts the
 * holes within 12% of the median ratio: a course that merely shares a
 * name, with pars that happen to line up, scatters.
 */
export function courseFit(shapes: CourseShapes, scorecard: ScorecardHole[]): { matched: number; consistent: number } {
  const ratios: number[] = [];
  for (const hole of scorecard) {
    if (!(hole.yards > 0)) continue;
    let best: number | null = null;
    for (const mapped of shapes.holes) {
      if (holeNumber(mapped.ref) !== hole.number) continue;
      if (hole.par !== null && mapped.par !== null && mapped.par !== hole.par) continue;
      const yards = lineLength(mapped.line) * YARDS_PER_METER;
      if (!lengthsAgree(yards, hole.yards)) continue;
      const ratio = yards / hole.yards;
      if (best === null || Math.abs(ratio - TYPICAL_RATIO) < Math.abs(best - TYPICAL_RATIO)) best = ratio;
    }
    if (best !== null) ratios.push(best);
  }
  if (ratios.length === 0) return { matched: 0, consistent: 0 };
  const sorted = [...ratios].sort((x, y) => x - y);
  const median = sorted[Math.floor(sorted.length / 2)];
  const consistent = ratios.filter((r) => r >= median * 0.88 && r <= median * 1.12).length;
  return { matched: ratios.length, consistent };
}

/** Enough holes fit steadily that this is the course on the scorecard: at least 2, and 60% of those with a length. */
export function isConvincing(fit: { consistent: number }, scorecard: ScorecardHole[]): boolean {
  const withLength = scorecard.filter((h) => h.yards > 0).length;
  return fit.consistent >= 2 && fit.consistent >= Math.ceil(withLength * 0.6);
}

const GENERIC_WORDS = new Set([
  "golf", "club", "course", "country", "the", "and", "of", "at", "gc", "cc", "g", "c", "links", "resort", "de", "old", "new",
  "no", "klub", "golfklubb", "golfklub", "golfclub", "golfplatz", "gk", "gcc", "polo", "lake", "leas", "melbourne",
]);

/** "C.C." → "Country Club", "G.C." → "Golf Club", "&" → "and". */
export function expandAbbreviations(name: string): string {
  return name
    .replace(/\bG\.?\s?&\s?C\.?C\.?(?=\s|$)/gi, "Golf and Country Club")
    .replace(/\bC\.\s?C\.?(?=\s|$)|\bCC(?=\s|$)/g, "Country Club")
    .replace(/\bG\.\s?C\.?(?=\s|$)|\bGC(?=\s|$)/g, "Golf Club")
    .replace(/\s*&\s*/g, " and ")
    .replace(/\s+/g, " ")
    .trim();
}

/** Words of a course name that tell it apart: "Pine Hills Golf Club" → pine, hills. */
export function nameWords(name: string): string[] {
  return expandAbbreviations(name).toLowerCase().normalize("NFC").replace(/[^\p{L}\p{N}\s]/gu, " ").split(/\s+/)
    .filter((w) => w.length > 1 && !GENERIC_WORDS.has(w));
}

/**
 * Names to search for, most specific first: the name with abbreviations
 * spelled out, the club before a " - Course" suffix, then golf courses at
 * a place named by its distinctive words. Search stops at the first that
 * finds a golf course.
 */
export function searchNames(course: string): string[] {
  const full = expandAbbreviations(course);
  const club = full.split(/\s+-\s+/)[0].trim();
  const words = nameWords(club);
  const names = [full, club];
  // "golf course Logan" finds golf courses in or near a place called Logan.
  if (words.length > 0) names.push(`golf course ${words.join(" ")}`);
  if (words.length > 0) names.push(`${words.join(" ")} golf`);
  return [...new Set(names.filter((n) => n.length > 0))];
}

// MARK: - Reading Overpass and OSM API answers

interface OverpassElement {
  type: string;
  tags?: Record<string, string>;
  geometry?: (LatLon | null)[];
  members?: { type: string; role: string; geometry?: (LatLon | null)[] }[];
}

/** Elements from an Overpass `out geom` answer. Outer members of a multipolygon that close by themselves become rings. */
export function fromOverpass(body: { elements?: OverpassElement[] }): Element[] {
  const out: Element[] = [];
  for (const e of body.elements ?? []) {
    const tags = e.tags ?? {};
    if (e.type === "way" && e.geometry) {
      out.push({ type: "way", tags, parts: [e.geometry.filter((p): p is LatLon => p !== null)] });
    } else if (e.type === "relation" && e.members) {
      const parts = e.members
        .filter((m) => m.type === "way" && (m.role === "outer" || m.role === "") && m.geometry)
        .map((m) => m.geometry!.filter((p): p is LatLon => p !== null));
      out.push({ type: "relation", tags, parts });
    }
  }
  return out;
}

interface ApiElement {
  type: string;
  id: number;
  lat?: number;
  lon?: number;
  tags?: Record<string, string>;
  nodes?: number[];
  members?: { type: string; ref: number; role: string }[];
}

/** Elements from the OSM API's `map.json`, joining ways to their nodes. */
export function fromOsmApi(body: { elements?: ApiElement[] }): Element[] {
  const nodes = new Map<number, LatLon>();
  const ways = new Map<number, LatLon[]>();
  const elements = body.elements ?? [];
  for (const e of elements) {
    if (e.type === "node" && e.lat !== undefined && e.lon !== undefined) nodes.set(e.id, { lat: e.lat, lon: e.lon });
  }
  for (const e of elements) {
    if (e.type === "way" && e.nodes) {
      ways.set(e.id, e.nodes.map((id) => nodes.get(id)).filter((p): p is LatLon => p !== undefined));
    }
  }
  const out: Element[] = [];
  for (const e of elements) {
    const tags = e.tags ?? {};
    if (!tags.golf && !tags.natural) continue;
    if (e.type === "way") out.push({ type: "way", tags, parts: [ways.get(e.id) ?? []] });
    if (e.type === "relation" && e.members) {
      const parts = e.members
        .filter((m) => m.type === "way" && (m.role === "outer" || m.role === ""))
        .map((m) => ways.get(m.ref))
        .filter((p): p is LatLon[] => p !== undefined);
      out.push({ type: "relation", tags, parts });
    }
  }
  return out;
}
