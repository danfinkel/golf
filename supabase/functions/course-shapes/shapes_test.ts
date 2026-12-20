// deno test supabase/functions/course-shapes/shapes_test.ts
import { assert, assertEquals } from "jsr:@std/assert@1";
import {
  buildShapes,
  courseFit,
  CourseShapes,
  Element,
  expandAbbreviations,
  fromOsmApi,
  holeNumber,
  isConvincing,
  lengthsAgree,
  projector,
  searchNames,
  simplify,
} from "./shapes.ts";

const origin = { lat: 40, lon: -75 };
const M_PER_DEG_LAT = 111_034; // at 40°N
const at = (east: number, north: number) => ({ lat: origin.lat + north / M_PER_DEG_LAT, lon: origin.lon + east / (85_394) });

function hole(ref: string, par: number, meters: number, east = 0): Element {
  return { type: "way", tags: { golf: "hole", ref, par: `${par}` }, parts: [[at(east, 0), at(east, meters)]] };
}

function square(tags: Record<string, string>, east: number, north: number, half = 10): Element {
  const ring = [at(east - half, north - half), at(east + half, north - half), at(east + half, north + half), at(east - half, north + half)];
  return { type: "way", tags, parts: [[...ring, ring[0]]] };
}

Deno.test("projects to meters east and north", () => {
  const [east, north] = projector(origin)({ lat: 40.001, lon: -74.999 });
  assert(Math.abs(north - 111.03) < 0.5, `north ${north}`);
  assert(Math.abs(east - 85.39) < 0.5, `east ${east}`);
});

Deno.test("simplify drops points on a straight line", () => {
  assertEquals(simplify([[0, 0], [1, 0.1], [2, 0], [10, 0]]), [[0, 0], [10, 0]]);
  assertEquals(simplify([[0, 0], [5, 3], [10, 0]]), [[0, 0], [5, 3], [10, 0]]);
});

Deno.test("builds holes and closed shapes, skipping open ones and other tags", () => {
  const open: Element = { type: "way", tags: { golf: "bunker" }, parts: [[at(0, 0), at(5, 5), at(10, 0), at(15, 5)]] };
  const shapes = buildShapes([
    hole("1", 4, 366),
    square({ golf: "green" }, 0, 366),
    square({ golf: "lateral_water_hazard" }, 40, 200, 30),
    square({ golf: "clubhouse" }, 0, -50),
    open,
  ], origin, "https://www.openstreetmap.org/way/1");
  assertEquals(shapes.holes.length, 1);
  assertEquals(shapes.holes[0].par, 4);
  assertEquals(shapes.features.map((f) => f.kind), ["green", "water"]);
  assertEquals(shapes.features[0].ring.length, 4, "the closing point is dropped");
  assert(Math.abs(shapes.holes[0].line[1][1] - 366) < 1);
});

Deno.test("holes outside the course outline are left out", () => {
  const outline = [[at(-50, -50), at(50, -50), at(50, 500), at(-50, 500), at(-50, -50)]];
  const shapes = buildShapes([hole("1", 4, 366), hole("1", 4, 300, 400)], origin, null, outline);
  assertEquals(shapes.holes.length, 1);
});

Deno.test("hole numbers and lengths", () => {
  assertEquals(holeNumber("07"), 7);
  assertEquals(holeNumber("Hole 12"), 12);
  assertEquals(holeNumber("A"), null);
  assert(lengthsAgree(438, 336), "mapped from the back tees");
  assert(!lengthsAgree(300, 400), "mapped much shorter");
  assert(!lengthsAgree(560, 380), "mapped much longer");
});

Deno.test("a course whose holes run a steady ratio fits; a namesake does not", () => {
  const yd = 1 / 1.0936132983;
  const card = [1, 2, 3, 4, 5, 6].map((n) => ({ number: n, par: 4, yards: 300 + n * 20 }));
  const right: CourseShapes = buildShapes(card.map((h) => hole(`${h.number}`, 4, h.yards * 1.15 * yd, h.number * 200)), origin, null);
  const fit = courseFit(right, card);
  assertEquals(fit, { matched: 6, consistent: 6 });
  assert(isConvincing(fit, card));

  const scattered = [0.9, 1.4, 0.95, 1.38, 1.0, 1.42];
  const wrong = buildShapes(card.map((h, i) => hole(`${h.number}`, 4, h.yards * scattered[i] * yd, h.number * 200)), origin, null);
  const wrongFit = courseFit(wrong, card);
  assertEquals(wrongFit.matched, 6);
  assert(!isConvincing(wrongFit, card), `steady ${wrongFit.consistent}`);
});

Deno.test("search names spell out abbreviations and fall back to the club", () => {
  assertEquals(expandAbbreviations("Hillcrest C.C."), "Hillcrest Country Club");
  assertEquals(expandAbbreviations("Port Huron G.C."), "Port Huron Golf Club");
  assertEquals(expandAbbreviations("Deal Golf & Country Club"), "Deal Golf and Country Club");
  assertEquals(searchNames("Golf de Joyenval - The Retz Course").slice(0, 2), ["Golf de Joyenval - The Retz Course", "Golf de Joyenval"]);
  assert(searchNames("Logan Country Club").includes("golf course logan"));
});

Deno.test("reads the OSM API's map call", () => {
  const body = {
    elements: [
      { type: "node", id: 1, lat: 40, lon: -75 },
      { type: "node", id: 2, lat: 40.001, lon: -75 },
      { type: "node", id: 3, lat: 40.001, lon: -74.999 },
      { type: "way", id: 10, nodes: [1, 2], tags: { golf: "hole", ref: "3" } },
      { type: "way", id: 11, nodes: [1, 2, 3, 1], tags: { golf: "green" } },
      { type: "way", id: 12, nodes: [1, 2, 3, 1] },
      { type: "relation", id: 20, members: [{ type: "way", ref: 12, role: "outer" }], tags: { golf: "fairway", type: "multipolygon" } },
    ],
  };
  const elements = fromOsmApi(body as Parameters<typeof fromOsmApi>[0]);
  assertEquals(elements.map((e) => e.tags.golf), ["hole", "green", "fairway"]);
  assertEquals(elements[2].parts[0].length, 4);
});
