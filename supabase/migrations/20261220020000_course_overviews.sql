-- Course overviews, shared by every player: the course-overview Edge
-- Function writes one per course from OpenStreetMap and Wikipedia facts,
-- then answers every later request for that course from here.
--
-- Only the Edge Function reads and writes, with the service role. The text
-- is about public golf courses, not about players.

create table public.course_overviews (
  -- The course name, whitespace collapsed and lowercased (as the app keys it).
  course_key text primary key,
  course_name text not null,
  -- Null when no facts described this course; asked again after 30 days.
  overview text,
  -- [{ "title": ..., "uri": ... }]: the Wikipedia article and OpenStreetMap place used.
  sources jsonb not null default '[]'::jsonb,
  model text,
  created_at timestamptz not null default now()
);

alter table public.course_overviews enable row level security;
revoke all on public.course_overviews from anon, authenticated;
