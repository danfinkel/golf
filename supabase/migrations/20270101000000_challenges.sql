-- Compete: one golfer's finished round is the target, and friends play the
-- same holes before a deadline to beat it.
--
-- Scores are copied into the challenge, so editing or deleting a post can't
-- change a result, and only the challenge's players can see them. The app
-- never touches these tables directly: every read and write goes through the
-- functions below, which answer only for the signed-in golfer.
-- Their error messages are written to be shown in the app as they are.

create table public.challenges (
  id uuid primary key default gen_random_uuid(),
  -- Who started it: the golfer with the round, or a friend who took it on.
  creator_id uuid not null references public.profiles on delete cascade,
  -- Whose round it is that everyone is trying to beat.
  target_id uuid not null references public.profiles on delete cascade,
  -- Null: any course counts, scored net against par.
  course text check (char_length(course) between 1 and 120),
  -- 'nine' is nine holes without knowing which, such as a typed-in round.
  holes text not null check (holes in ('front', 'back', 'nine', 'eighteen')),
  metric text not null check (metric in ('net', 'gross')),
  message text check (char_length(message) between 1 and 140),
  created_at timestamptz not null default now(),
  ends_at timestamptz not null,
  check (course is not null or metric = 'net')
);
create index challenges_creator_idx on public.challenges (creator_id, created_at);
create index challenges_target_idx on public.challenges (target_id);

create table public.challenge_players (
  challenge_id uuid not null references public.challenges on delete cascade,
  player_id uuid not null references public.profiles on delete cascade,
  status text not null check (status in ('invited', 'accepted', 'declined')),
  accepted_at timestamptz,
  -- The round played: see clean_challenge_entry.
  entry jsonb,
  entered_at timestamptz,
  -- Source ids of rounds the golfer said were the wrong one. The others see
  -- how many, so a bad score can't quietly be swapped for a better one.
  removed text[] not null default '{}',
  primary key (challenge_id, player_id)
);
create index challenge_players_player_idx on public.challenge_players (player_id);

alter table public.challenges enable row level security;
alter table public.challenge_players enable row level security;
revoke all on public.challenges, public.challenge_players from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Helpers, for the functions below only.
-- ---------------------------------------------------------------------------

-- A round as the phone sends it: source_id, played_at, course, tee, gross,
-- net, course_handicap, to_par, source and holes. Unknown keys are dropped.
create function public.clean_challenge_entry(e jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
begin
  if e is null or jsonb_typeof(e) <> 'object' or pg_column_size(e) > 8192
     or jsonb_typeof(e -> 'gross') is distinct from 'number' or (e ->> 'gross')::numeric not between 1 and 400
     or coalesce(char_length(e ->> 'source_id'), 0) not between 1 and 128
     or jsonb_typeof(e -> 'played_at') is distinct from 'string'
     or coalesce(jsonb_typeof(e -> 'net'), 'null') not in ('number', 'null')
     or coalesce(jsonb_typeof(e -> 'to_par'), 'null') not in ('number', 'null')
     or coalesce(jsonb_typeof(e -> 'holes'), 'null') not in ('array', 'null')
     or char_length(coalesce(e ->> 'course', '')) > 120 or char_length(coalesce(e ->> 'tee', '')) > 60 then
    raise exception 'That round can''t be used in a challenge.';
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'source_id', e -> 'source_id', 'played_at', e -> 'played_at', 'course', e -> 'course', 'tee', e -> 'tee',
    'gross', e -> 'gross', 'net', e -> 'net', 'course_handicap', e -> 'course_handicap', 'to_par', e -> 'to_par',
    'source', e -> 'source', 'holes', e -> 'holes'));
end $$;

-- A golfer with no net score joins a net challenge: score it gross for
-- everyone, unless a friend has already played for a net score.
create function public.challenge_without_net(challenge uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.challenges;
begin
  select * into c from public.challenges where id = challenge;
  if c.metric <> 'net' then return; end if;
  if c.course is null or exists (
       select 1 from public.challenge_players p
       where p.challenge_id = c.id and p.player_id <> c.target_id and p.entry is not null) then
    raise exception 'This challenge is scored net, so it needs a round with a handicap.';
  end if;
  update public.challenges set metric = 'gross' where id = c.id;
end $$;

revoke execute on function public.clean_challenge_entry(jsonb) from anon, authenticated, public;
revoke execute on function public.challenge_without_net(uuid) from anon, authenticated, public;

-- ---------------------------------------------------------------------------
-- Starting one
-- ---------------------------------------------------------------------------

-- Dares friends to beat one of your rounds. They have to follow you already.
create function public.send_challenge(players uuid[], entry jsonb, course text, holes text, metric text,
                                      message text default null, days int default 14)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  friends uuid[];
  round jsonb;
  new_id uuid;
begin
  if not exists (select 1 from public.profiles where id = me) then raise exception 'Sign in on the Feed tab first.'; end if;
  friends := array(select distinct p from unnest(players) p where p <> me);
  if coalesce(cardinality(friends), 0) not between 1 and 20 then raise exception 'Pick between 1 and 20 friends.'; end if;
  if exists (select 1 from unnest(friends) p
             where public.is_blocked(me, p)
                or not exists (select 1 from public.follows f
                               where f.follower_id = p and f.followee_id = me and f.status = 'accepted')) then
    raise exception 'You can only challenge people who follow you.';
  end if;
  if days is null or days not in (7, 14, 30) then raise exception 'Pick 7, 14 or 30 days.'; end if;
  round := public.clean_challenge_entry(entry);
  if metric = 'net' and round -> 'net' is null then raise exception 'This round has no net score. Use gross.'; end if;
  if course is null and round -> 'to_par' is null then raise exception 'This round has no par, so it needs the same course.'; end if;
  if (select count(*) from public.challenges c where c.creator_id = me and c.created_at > now() - interval '1 day') >= 30 then
    raise exception 'That''s a lot of challenges for one day. Try again tomorrow.';
  end if;
  insert into public.challenges (creator_id, target_id, course, holes, metric, message, ends_at)
  values (me, me, nullif(btrim(course), ''), holes, metric, nullif(btrim(message), ''), now() + make_interval(days => days))
  returning id into new_id;
  insert into public.challenge_players (challenge_id, player_id, status, accepted_at, entry, entered_at)
  values (new_id, me, 'accepted', now(), round, now());
  insert into public.challenge_players (challenge_id, player_id, status)
  select new_id, p, 'invited' from unnest(friends) p;
  return new_id;
end $$;

-- Takes on a round a friend has shared. They've already shown it to you, so
-- it starts at once. Taking the same round on again finds the open challenge.
create function public.take_on(post uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  p public.posts;
  round jsonb;
  first_hole int;
  last_hole int;
  made uuid;
begin
  if not exists (select 1 from public.profiles where id = me) then raise exception 'Sign in on the Feed tab first.'; end if;
  select * into p from public.posts
  where id = post and kind = 'round' and owner_id <> me and public.can_view(owner_id, visibility)
    and exists (select 1 from public.follows f
                where f.follower_id = me and f.followee_id = owner_id and f.status = 'accepted');
  if p.id is null then raise exception 'That round isn''t shared with you any more.'; end if;
  if p.summary ->> 'holes_played' is distinct from '9' and p.summary ->> 'holes_played' is distinct from '18'
     or coalesce(btrim(p.summary ->> 'course'), '') = '' then
    raise exception 'That round can''t be used in a challenge.';
  end if;
  select c.id into made from public.challenges c
  join public.challenge_players mine on mine.challenge_id = c.id and mine.player_id = me and mine.status = 'accepted'
  join public.challenge_players theirs on theirs.challenge_id = c.id and theirs.player_id = c.target_id
  where c.target_id = p.owner_id and theirs.entry ->> 'source_id' = p.source_id and c.ends_at > now()
  limit 1;
  if made is not null then return made; end if;
  if (select count(*) from public.challenges c where c.creator_id = me and c.created_at > now() - interval '1 day') >= 30 then
    raise exception 'That''s a lot of challenges for one day. Try again tomorrow.';
  end if;
  round := public.clean_challenge_entry(p.summary || jsonb_build_object('source_id', p.source_id, 'played_at', p.played_at));
  if jsonb_typeof(p.summary -> 'holes') = 'array' then
    select min((h ->> 'number')::int), max((h ->> 'number')::int) into first_hole, last_hole
    from jsonb_array_elements(p.summary -> 'holes') h;
  end if;
  insert into public.challenges (creator_id, target_id, course, holes, metric, ends_at)
  values (me, p.owner_id, btrim(p.summary ->> 'course'),
          case when p.summary ->> 'holes_played' = '18' then 'eighteen'
               when last_hole <= 9 then 'front' when first_hole >= 10 then 'back' else 'nine' end,
          case when round -> 'net' is null then 'gross' else 'net' end, now() + interval '14 days')
  returning id into made;
  insert into public.challenge_players (challenge_id, player_id, status, accepted_at, entry, entered_at)
  values (made, p.owner_id, 'accepted', now(), round, now()),
         (made, me, 'accepted', now(), null, null);
  return made;
end $$;

-- "Your turn": goes after the round a friend played in a challenge you were
-- both in, on the same terms. It starts at once, like take_on.
create function public.chase_round(challenge uuid, player uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  c public.challenges;
  theirs jsonb;
  made uuid;
begin
  select * into c from public.challenges where id = challenge;
  select p.entry into theirs from public.challenge_players p where p.challenge_id = challenge and p.player_id = player;
  if player = me or theirs is null or public.is_blocked(me, player) or not exists (
       select 1 from public.challenge_players p where p.challenge_id = challenge and p.player_id = me and p.entry is not null) then
    raise exception 'That round can''t be used in a challenge.';
  end if;
  select ch.id into made from public.challenges ch
  join public.challenge_players mine on mine.challenge_id = ch.id and mine.player_id = me and mine.status = 'accepted'
  join public.challenge_players t on t.challenge_id = ch.id and t.player_id = ch.target_id
  where ch.target_id = player and t.entry ->> 'source_id' = theirs ->> 'source_id' and ch.ends_at > now()
  limit 1;
  if made is not null then return made; end if;
  if (select count(*) from public.challenges ch where ch.creator_id = me and ch.created_at > now() - interval '1 day') >= 30 then
    raise exception 'That''s a lot of challenges for one day. Try again tomorrow.';
  end if;
  insert into public.challenges (creator_id, target_id, course, holes, metric, ends_at)
  values (me, player, c.course, c.holes, c.metric, now() + interval '14 days')
  returning id into made;
  insert into public.challenge_players (challenge_id, player_id, status, accepted_at, entry, entered_at)
  values (made, player, 'accepted', now(), theirs, now()),
         (made, me, 'accepted', now(), null, null);
  return made;
end $$;

-- ---------------------------------------------------------------------------
-- Playing one
-- ---------------------------------------------------------------------------

-- Accepts or turns down a dare. has_net: whether your rounds carry a net score.
create function public.answer_challenge(challenge uuid, accept boolean, has_net boolean default true) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.challenges where id = challenge and ends_at > now() for update;
  if not found or not exists (select 1 from public.challenge_players
                              where challenge_id = challenge and player_id = auth.uid() and status = 'invited') then
    raise exception 'That challenge isn''t open any more.';
  end if;
  if accept and not has_net then perform public.challenge_without_net(challenge); end if;
  update public.challenge_players
  set status = case when accept then 'accepted' else 'declined' end,
      accepted_at = case when accept then now() end
  where challenge_id = challenge and player_id = auth.uid();
end $$;

-- Puts your round in. Your first one counts; there's a day's grace after the
-- deadline for a round that was played in time but synced late.
create function public.enter_challenge_round(challenge uuid, entry jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.challenges;
  mine public.challenge_players;
  round jsonb := public.clean_challenge_entry(entry);
  played timestamptz := (entry ->> 'played_at')::timestamptz;
begin
  select * into c from public.challenges where id = challenge for update;
  select * into mine from public.challenge_players where challenge_id = challenge and player_id = auth.uid();
  if mine.status is distinct from 'accepted' or c.target_id = auth.uid() or now() > c.ends_at + interval '1 day' then
    raise exception 'That challenge isn''t open any more.';
  end if;
  if mine.entry is not null then raise exception 'You already have a round in this challenge.'; end if;
  -- The phone knows the exact rule. Files and typed rounds often have only a
  -- day, in the golfer's own time zone, so this allows a day either side.
  if played < mine.accepted_at - interval '1 day' or played > c.ends_at + interval '1 day' then
    raise exception 'That round wasn''t played during the challenge.';
  end if;
  if (round ->> 'source_id') = any (mine.removed) then raise exception 'You took that round out of this challenge.'; end if;
  if c.metric = 'net' and round -> 'net' is null then perform public.challenge_without_net(challenge); end if;
  if c.course is null and round -> 'to_par' is null then raise exception 'That round can''t be used in a challenge.'; end if;
  update public.challenge_players set entry = round, entered_at = now()
  where challenge_id = challenge and player_id = auth.uid();
end $$;

-- "Wrong round": takes yours out so another can count, before the deadline.
create function public.remove_challenge_round(challenge uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.challenge_players p
  set removed = p.removed || (p.entry ->> 'source_id'), entry = null, entered_at = null
  from public.challenges c
  where c.id = challenge and p.challenge_id = c.id and p.player_id = auth.uid()
    and c.target_id <> p.player_id and p.entry is not null and now() < c.ends_at and cardinality(p.removed) < 3;
  if not found then raise exception 'That round can''t be taken out now.'; end if;
end $$;

-- Leaves before playing. The golfer whose round it is calls the whole thing
-- off, which stops being possible once someone has played.
create function public.leave_challenge(challenge uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.challenges;
begin
  select ch.* into c from public.challenges ch
  join public.challenge_players p on p.challenge_id = ch.id and p.player_id = auth.uid()
  where ch.id = challenge for update of ch;
  if c.id is null then return; end if;
  if exists (select 1 from public.challenge_players p
             where p.challenge_id = c.id and p.player_id <> c.target_id and p.entry is not null
               and (c.target_id = auth.uid() or p.player_id = auth.uid())) then
    raise exception 'A round is already in, so the result stands.';
  end if;
  if c.target_id = auth.uid() then
    delete from public.challenges where id = c.id;
  else
    delete from public.challenge_players where challenge_id = c.id and player_id = auth.uid();
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Reading
-- ---------------------------------------------------------------------------

-- Your challenges, newest first, each with its players and their rounds.
create function public.get_challenges() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(row order by created_at desc), '[]'::jsonb) from (
    select c.created_at, jsonb_build_object(
      'id', c.id, 'creator_id', c.creator_id, 'target_id', c.target_id, 'course', c.course, 'holes', c.holes,
      'metric', c.metric, 'message', c.message, 'created_at', c.created_at, 'ends_at', c.ends_at,
      'players', (
        select jsonb_agg(jsonb_build_object(
          'id', p.player_id, 'username', pr.username, 'display_name', pr.display_name, 'status', p.status,
          'accepted_at', p.accepted_at, 'entry', p.entry - 'source_id', 'removed_count', cardinality(p.removed),
          'removed', case when p.player_id = auth.uid() then to_jsonb(p.removed) else '[]'::jsonb end)
          order by p.player_id)
        from public.challenge_players p join public.profiles pr on pr.id = p.player_id
        where p.challenge_id = c.id)) as row
    from public.challenges c
    join public.challenge_players me on me.challenge_id = c.id and me.player_id = auth.uid() and me.status <> 'declined'
    where exists (select 1 from public.challenge_players o where o.challenge_id = c.id and o.player_id <> c.target_id)
    order by c.created_at desc
    limit 200) mine;
$$;

-- ---------------------------------------------------------------------------
-- Blocking someone ends challenges between you: if either of you set the
-- target, the other leaves; if you were both chasing a third golfer's round,
-- the one who blocked leaves.
-- ---------------------------------------------------------------------------

create function public.leave_challenges_on_block() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.challenge_players p
  using public.challenges c, public.challenge_players o
  where c.id = p.challenge_id and o.challenge_id = c.id
    and ((p.player_id = new.blocker_id and o.player_id = new.blocked_id)
      or (p.player_id = new.blocked_id and o.player_id = new.blocker_id))
    and p.player_id <> c.target_id
    and (o.player_id = c.target_id or p.player_id = new.blocker_id);
  return new;
end $$;
create trigger blocks_leave_challenges after insert on public.blocks
  for each row execute function public.leave_challenges_on_block();

-- ---------------------------------------------------------------------------
-- The text filter covers challenges too.
-- ---------------------------------------------------------------------------

create or replace function public.refuse_offensive_text() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  checked text;
begin
  checked := case tg_table_name
    when 'profiles' then concat_ws(' ', to_jsonb(new) ->> 'username', to_jsonb(new) ->> 'display_name')
    when 'comments' then to_jsonb(new) ->> 'body'
    -- The course's name can come from a player's own file.
    when 'posts' then concat_ws(' ', to_jsonb(new) ->> 'caption', to_jsonb(new) ->> 'course_name',
                                to_jsonb(new) ->> 'summary')
    when 'challenges' then concat_ws(' ', to_jsonb(new) ->> 'message', to_jsonb(new) ->> 'course')
    -- Not the source id, whose random letters could spell anything.
    when 'challenge_players' then ((to_jsonb(new) -> 'entry') - 'source_id')::text
  end;
  if public.is_offensive(checked) then
    raise exception using errcode = 'DP001', message = case tg_table_name
      when 'profiles' then 'That name isn''t allowed on the Feed. Try another.'
      else 'That has words that aren''t allowed on the Feed. Change them and try again.' end;
  end if;
  return new;
end $$;
create trigger challenges_text_filter before insert or update of message, course on public.challenges
  for each row execute function public.refuse_offensive_text();
create trigger challenge_players_text_filter before insert or update of entry on public.challenge_players
  for each row when (new.entry is not null) execute function public.refuse_offensive_text();

do $$
declare f text;
begin
  foreach f in array array['send_challenge(uuid[], jsonb, text, text, text, text, int)', 'take_on(uuid)', 'chase_round(uuid, uuid)',
    'answer_challenge(uuid, boolean, boolean)', 'enter_challenge_round(uuid, jsonb)', 'remove_challenge_round(uuid)',
    'leave_challenge(uuid)', 'get_challenges()'] loop
    execute 'revoke execute on function public.' || f || ' from anon, public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;
revoke execute on function public.leave_challenges_on_block() from anon, authenticated, public;
