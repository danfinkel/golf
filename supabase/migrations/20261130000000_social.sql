-- Trackmania social MVP: profiles, follows, posts, kudos, comments,
-- blocks and reports, with row-level security on every table.
--
-- Posts hold a SUMMARY of a round or practice session built on the phone.
-- Raw shots and TrackMan credentials never reach this database.

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------

create type public.visibility as enum ('only_me', 'followers', 'everyone');
create type public.post_kind as enum ('round', 'practice');
create type public.follow_status as enum ('pending', 'accepted');

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  username text not null unique check (username ~ '^[a-z0-9_]{3,20}$'),
  display_name text not null check (char_length(display_name) between 1 and 50),
  avatar_path text,
  -- Uploaded only when the player turns on "Show your handicap".
  handicap numeric(4,1),
  approve_followers boolean not null default true,
  default_visibility public.visibility not null default 'followers',
  created_at timestamptz not null default now()
);

create table public.follows (
  follower_id uuid not null default auth.uid() references public.profiles on delete cascade,
  followee_id uuid not null references public.profiles on delete cascade,
  status public.follow_status not null default 'pending',
  created_at timestamptz not null default now(),
  primary key (follower_id, followee_id),
  check (follower_id <> followee_id)
);
create index follows_followee_idx on public.follows (followee_id, status);

create table public.posts (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references public.profiles on delete cascade,
  kind public.post_kind not null,
  source text not null default 'trackman' check (char_length(source) <= 32),
  -- A hash of the source's own id, so sharing again updates the same post.
  source_id text not null check (char_length(source_id) <= 128),
  played_at timestamptz not null,
  visibility public.visibility not null default 'followers',
  caption text check (char_length(caption) <= 500),
  -- Rounds
  course_name text check (char_length(course_name) <= 120),
  holes_played int,
  gross_score int,
  to_par int,
  -- Practice
  shot_count int,
  -- The card's contents, versioned so older apps ignore new fields.
  summary jsonb not null check (jsonb_typeof(summary) = 'object' and pg_column_size(summary) <= 16384),
  summary_version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (owner_id, source, source_id)
);
create index posts_owner_played_idx on public.posts (owner_id, played_at desc);

create table public.kudos (
  post_id uuid not null references public.posts on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);
create index kudos_user_idx on public.kudos (user_id);

create table public.comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts on delete cascade,
  author_id uuid not null default auth.uid() references public.profiles on delete cascade,
  body text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index comments_post_idx on public.comments (post_id, created_at);
create index comments_author_idx on public.comments (author_id);

create table public.blocks (
  blocker_id uuid not null default auth.uid() references public.profiles on delete cascade,
  blocked_id uuid not null references public.profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
create index blocks_blocked_idx on public.blocks (blocked_id);

-- Read from the Supabase dashboard only; the app can file reports but not read them.
create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null default auth.uid() references public.profiles on delete cascade,
  post_id uuid references public.posts on delete set null,
  comment_id uuid references public.comments on delete set null,
  profile_id uuid references public.profiles on delete set null,
  reason text not null check (char_length(reason) between 1 and 500),
  created_at timestamptz not null default now(),
  check (num_nonnulls(post_id, comment_id, profile_id) >= 1)
);

-- ---------------------------------------------------------------------------
-- Helpers. SECURITY DEFINER so policies can consult follows and blocks
-- without recursing into those tables' own policies. Each one answers only
-- about the signed-in user.
-- ---------------------------------------------------------------------------

create function public.is_blocked(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.blocks
    where (blocker_id = a and blocked_id = b)
       or (blocker_id = b and blocked_id = a));
$$;

create function public.can_view(owner uuid, vis public.visibility) returns boolean
language sql stable security definer set search_path = '' as $$
  select owner = auth.uid()
      or (not public.is_blocked(owner, auth.uid()) and (
            vis = 'everyone'
         or (vis = 'followers' and exists (
               select 1 from public.follows f
               where f.follower_id = auth.uid()
                 and f.followee_id = owner
                 and f.status = 'accepted'))));
$$;

-- Follower, following and visible post counts for a profile page.
create function public.profile_stats(user_id uuid)
returns table (followers bigint, following bigint, posts bigint)
language sql stable security definer set search_path = '' as $$
  select
    (select count(*) from public.follows where followee_id = user_id and status = 'accepted'),
    (select count(*) from public.follows where follower_id = user_id and status = 'accepted'),
    (select count(*) from public.posts p where p.owner_id = user_id and public.can_view(p.owner_id, p.visibility))
  where not public.is_blocked(user_id, auth.uid());
$$;

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------

-- A new follow is accepted at once unless the followee approves followers.
create function public.set_follow_status() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.status := case
    when (select approve_followers from public.profiles where id = new.followee_id)
      then 'pending'::public.follow_status
    else 'accepted'::public.follow_status
  end;
  new.created_at := now();
  return new;
end $$;
create trigger follows_set_status before insert on public.follows
  for each row execute function public.set_follow_status();

-- Blocking someone removes the follows between you, both ways.
create function public.drop_follows_on_block() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.follows
  where (follower_id = new.blocker_id and followee_id = new.blocked_id)
     or (follower_id = new.blocked_id and followee_id = new.blocker_id);
  return new;
end $$;
create trigger blocks_drop_follows after insert on public.blocks
  for each row execute function public.drop_follows_on_block();

create function public.touch_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;
create trigger posts_touch before update on public.posts
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.follows  enable row level security;
alter table public.posts    enable row level security;
alter table public.kudos    enable row level security;
alter table public.comments enable row level security;
alter table public.blocks   enable row level security;
alter table public.reports  enable row level security;

-- Profiles: any signed-in user can find you unless one of you blocked the other.
create policy profiles_read on public.profiles for select to authenticated
  using (id = (select auth.uid()) or not public.is_blocked(id, (select auth.uid())));
create policy profiles_insert on public.profiles for insert to authenticated
  with check (id = (select auth.uid()));
create policy profiles_update on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- Follows: you see rows you are part of. The followee accepts by changing status.
create policy follows_read on public.follows for select to authenticated
  using ((select auth.uid()) in (follower_id, followee_id));
create policy follows_insert on public.follows for insert to authenticated
  with check (follower_id = (select auth.uid()) and not public.is_blocked(follower_id, followee_id));
create policy follows_accept on public.follows for update to authenticated
  using (followee_id = (select auth.uid())) with check (followee_id = (select auth.uid()));
create policy follows_delete on public.follows for delete to authenticated
  using ((select auth.uid()) in (follower_id, followee_id));
revoke update on public.follows from authenticated, anon;
grant update (status) on public.follows to authenticated;

-- Posts
create policy posts_read on public.posts for select to authenticated
  using (public.can_view(owner_id, visibility));
create policy posts_insert on public.posts for insert to authenticated
  with check (owner_id = (select auth.uid()));
create policy posts_update on public.posts for update to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy posts_delete on public.posts for delete to authenticated
  using (owner_id = (select auth.uid()));

-- Kudos and comments follow their post: the subquery on posts applies the
-- posts policy, so a post you cannot see has no kudos or comments for you.
create policy kudos_read on public.kudos for select to authenticated
  using (exists (select 1 from public.posts p where p.id = post_id));
create policy kudos_insert on public.kudos for insert to authenticated
  with check (user_id = (select auth.uid())
              and exists (select 1 from public.posts p where p.id = post_id));
create policy kudos_delete on public.kudos for delete to authenticated
  using (user_id = (select auth.uid()));

create policy comments_read on public.comments for select to authenticated
  using (exists (select 1 from public.posts p where p.id = post_id)
         and not public.is_blocked(author_id, (select auth.uid())));
create policy comments_insert on public.comments for insert to authenticated
  with check (author_id = (select auth.uid())
              and exists (select 1 from public.posts p where p.id = post_id));
create policy comments_delete on public.comments for delete to authenticated
  using (author_id = (select auth.uid())
         or exists (select 1 from public.posts p
                    where p.id = post_id and p.owner_id = (select auth.uid())));

-- Blocks: yours only.
create policy blocks_read on public.blocks for select to authenticated
  using (blocker_id = (select auth.uid()));
create policy blocks_insert on public.blocks for insert to authenticated
  with check (blocker_id = (select auth.uid()));
create policy blocks_delete on public.blocks for delete to authenticated
  using (blocker_id = (select auth.uid()));

-- Reports: file only.
create policy reports_insert on public.reports for insert to authenticated
  with check (reporter_id = (select auth.uid()));

-- Nothing is readable or writable without signing in.
revoke all on public.profiles, public.follows, public.posts, public.kudos,
              public.comments, public.blocks, public.reports from anon;

-- ---------------------------------------------------------------------------
-- Feed: your posts and those of people you follow, newest round first.
-- SECURITY INVOKER, so every row still passes the policies above.
-- Page with the played_at and id of the last item you have.
-- ---------------------------------------------------------------------------

create function public.get_feed(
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
    and (p.owner_id = auth.uid()
         or p.owner_id in (select f.followee_id from public.follows f
                           where f.follower_id = auth.uid() and f.status = 'accepted'))
  order by p.played_at desc, p.id desc
  limit least(greatest(page_size, 1), 50);
$$;

revoke execute on function public.get_feed(timestamptz, uuid, int) from anon, public;
grant execute on function public.get_feed(timestamptz, uuid, int) to authenticated;
revoke execute on function public.profile_stats(uuid) from anon, public;
grant execute on function public.profile_stats(uuid) to authenticated;
revoke execute on function public.can_view(uuid, public.visibility) from anon, public;
grant execute on function public.can_view(uuid, public.visibility) to authenticated;
revoke execute on function public.is_blocked(uuid, uuid) from anon, public;
grant execute on function public.is_blocked(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Avatars: public to read, each user writes only under their own folder,
-- e.g. avatars/<user id>/avatar.jpg
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public) values ('avatars', 'avatars', true)
on conflict (id) do nothing;

create policy avatars_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy avatars_update on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy avatars_delete on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
