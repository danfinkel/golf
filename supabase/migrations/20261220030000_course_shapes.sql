-- Course shapes, shared by every player: the course-shapes Edge Function
-- fetches each course's holes, greens, fairways, tees, bunkers and water
-- from OpenStreetMap once, then answers every later request for that
-- course from here. The app draws them under a hole's shot traces.
--
-- Only the Edge Function reads and writes, with the service role. The
-- shapes are public map data (ODbL) about golf courses, not about players.

create table public.course_shapes (
  -- The course name, whitespace collapsed and lowercased (as the app keys it).
  course_key text primary key,
  course_name text not null,
  -- { "holes": [...], "features": [...], "source": ... } in meters around
  -- the course. Null when OpenStreetMap has no matching course; asked
  -- again after 14 days, in case someone maps it.
  shapes jsonb,
  -- The OpenStreetMap course used, for attribution.
  source text,
  created_at timestamptz not null default now()
);

alter table public.course_shapes enable row level security;
revoke all on public.course_shapes from anon, authenticated;
