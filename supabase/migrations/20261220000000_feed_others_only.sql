-- ---------------------------------------------------------------------------
-- Feed: posts from people you follow, newest round first. Your own posts are
-- no longer in it; you share and unshare from the round or session itself.
-- Same signature and grants as before; SECURITY INVOKER, so every row still
-- passes the row-level policies.
-- ---------------------------------------------------------------------------

create or replace function public.get_feed(
  before_played_at timestamptz default 'infinity',
  before_id uuid default null,
  page_size int default 20)
returns table (
  id uuid, owner_id uuid, kind public.post_kind, played_at timestamptz,
  visibility public.visibility, caption text, course_name text,
  holes_played int, gross_score int, to_par int, shot_count int,
  summary jsonb, summary_version int, created_at timestamptz, updated_at timestamptz,
  username text, display_name text, avatar_path text,
  kudos_count bigint, comment_count bigint, kudoed boolean)
language sql stable security invoker set search_path = '' as $$
  select p.id, p.owner_id, p.kind, p.played_at, p.visibility, p.caption, p.course_name,
         p.holes_played, p.gross_score, p.to_par, p.shot_count,
         p.summary, p.summary_version, p.created_at, p.updated_at,
         pr.username, pr.display_name, pr.avatar_path,
         (select count(*) from public.kudos k where k.post_id = p.id),
         (select count(*) from public.comments c where c.post_id = p.id),
         exists (select 1 from public.kudos k where k.post_id = p.id and k.user_id = auth.uid())
  from public.posts p
  join public.profiles pr on pr.id = p.owner_id
  where (p.played_at, p.id) < (before_played_at, coalesce(before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid))
    and p.owner_id <> auth.uid()
    and p.owner_id in (select f.followee_id from public.follows f
                       where f.follower_id = auth.uid() and f.status = 'accepted')
  order by p.played_at desc, p.id desc
  limit least(greatest(page_size, 1), 50);
$$;

revoke execute on function public.get_feed(timestamptz, uuid, int) from anon, public;
grant execute on function public.get_feed(timestamptz, uuid, int) to authenticated;
