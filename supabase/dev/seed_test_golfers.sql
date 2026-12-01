-- Test golfers for trying out the feed. Paste into the Supabase SQL editor
-- and run. Safe to run again: it removes the old test golfers first.
--
-- It creates two golfers you can find from Find golfers in the app:
--   maya_test  Maya Test  anyone can follow her straight away
--   sam_test   Sam Test   approves followers, so following him sends a request.
--                         Run approve_test_follows.sql to have him accept it.
-- Each has rounds and a practice session. Once you follow them, their
-- posts show up in your feed.
--
-- Optional: put your own username below and Sam will also ask to follow
-- you, so you can try approving a request. Leave it as '' to skip.
--
-- These golfers can't sign in. Remove them with remove_test_golfers.sql.

create or replace function pg_temp.round_summary(
  course text, tee text, pars int[], scores int[], putts int[],
  fairways_hit int, fairways_left int, fairways_right int, gir int,
  drive_avg_m numeric, drive_max_m numeric) returns jsonb
language sql as $$
  with h as (
    select i, pars[i] as par, scores[i] as score, putts[i] as putt, scores[i] - pars[i] as d
    from generate_subscripts(pars, 1) as i)
  select jsonb_build_object(
    'course', course, 'tee', tee,
    'holes_played', (select count(*) from h),
    'par', (select sum(par) from h),
    'gross', (select sum(score) from h),
    'to_par', (select sum(d) from h),
    'out_score', (select sum(score) from h where i <= 9),
    'in_score', (select sum(score) from h where i > 9),
    'fairways', jsonb_build_object('hit', fairways_hit, 'left', fairways_left, 'right', fairways_right),
    'gir', gir,
    'putts', (select sum(putt) from h),
    'scoring', (select jsonb_build_object(
        'eagles', count(*) filter (where d <= -2),
        'birdies', count(*) filter (where d = -1),
        'pars', count(*) filter (where d = 0),
        'bogeys', count(*) filter (where d = 1),
        'doubles', count(*) filter (where d = 2),
        'triples_plus', count(*) filter (where d >= 3)) from h),
    'drive_avg_m', drive_avg_m, 'drive_max_m', drive_max_m,
    'holes', (select jsonb_agg(jsonb_build_object('number', i, 'par', par, 'score', score, 'putts', putt) order by i) from h))
$$;

do $$
declare
  my_username text := '';   -- e.g. 'dan', to get a follow request from Sam

  maya uuid := '5eed0000-0000-4000-8000-000000000001';
  sam  uuid := '5eed0000-0000-4000-8000-000000000002';
  me uuid;
  pars int[] := array[4,4,3,5,4,4,3,4,5, 4,3,4,5,4,4,3,5,4];
  r jsonb;
  post uuid;
begin
  delete from auth.users where email like '%@test-golfer.invalid';

  insert into auth.users (id, instance_id, aud, role, email, raw_app_meta_data, raw_user_meta_data,
                          email_confirmed_at, created_at, updated_at)
  values
    (maya, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'maya@test-golfer.invalid',
     '{"provider":"email","providers":["email"]}', '{}', now(), now(), now()),
    (sam, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'sam@test-golfer.invalid',
     '{"provider":"email","providers":["email"]}', '{}', now(), now(), now());

  insert into public.profiles (id, username, display_name, handicap, approve_followers, default_visibility)
  values
    (maya, 'maya_test', 'Maya Test', 8.4, false, 'everyone'),
    (sam, 'sam_test', 'Sam Test', 17.2, true, 'followers');

  -- Maya: a public round two days ago.
  r := pg_temp.round_summary('Pine Hollow GC', 'Blue', pars,
         array[5,4,3,4,5,4,4,4,5, 4,4,4,6,4,5,3,5,4],
         array[2,2,2,1,2,2,2,2,2, 2,2,1,2,2,2,2,2,2], 8, 3, 3, 9, 228.6, 251.0);
  insert into public.posts (id, owner_id, kind, source, source_id, played_at, visibility, caption,
                            course_name, holes_played, gross_score, to_par, summary)
  values (gen_random_uuid(), maya, 'round', 'seed', 'maya-round-1', now() - interval '2 days', 'everyone',
          'Birdied the par 5 4th and held on. Back nine wind was brutal.',
          r->>'course', (r->>'holes_played')::int, (r->>'gross')::int, (r->>'to_par')::int, r)
  returning id into post;

  -- Sam comments on it so you can see a comment thread.
  insert into public.comments (post_id, author_id, body) values (post, sam, 'Nice round! What did you hit into 4?');
  insert into public.kudos (post_id, user_id) values (post, sam);

  -- Maya: a range session yesterday, followers only.
  insert into public.posts (owner_id, kind, source, source_id, played_at, visibility, caption, shot_count, summary)
  values (maya, 'practice', 'seed', 'maya-practice-1', now() - interval '1 day', 'followers',
          'Working on a lower ball flight with the 7 iron.', 64,
          jsonb_build_object('session_kind', 'Practice', 'shots', 64, 'top_ball_speed_mps', 69.3,
            'clubs', jsonb_build_array(
              jsonb_build_object('club', 'Driver', 'shots', 16, 'avg_carry_m', 221.4, 'avg_ball_speed_mps', 66.1, 'avg_smash', 1.46),
              jsonb_build_object('club', '7 Iron', 'shots', 28, 'avg_carry_m', 146.2, 'avg_ball_speed_mps', 51.8, 'avg_smash', 1.37),
              jsonb_build_object('club', 'Pitching Wedge', 'shots', 20, 'avg_carry_m', 104.7, 'avg_ball_speed_mps', 40.3, 'avg_smash', 1.24))));

  -- Sam: a followers-only round this morning, so you only see it once he approves you.
  r := pg_temp.round_summary('Riverside Muni', 'White', pars,
         array[5,5,4,6,5,4,4,5,6, 5,4,5,7,5,4,4,6,5],
         array[2,2,2,2,3,2,2,2,2, 2,2,2,3,2,2,2,2,2], 5, 5, 4, 3, 205.2, 233.5);
  insert into public.posts (owner_id, kind, source, source_id, played_at, visibility, caption,
                            course_name, holes_played, gross_score, to_par, summary)
  values (sam, 'round', 'seed', 'sam-round-1', now() - interval '3 hours', 'followers',
          'Broke 90 for the first time!',
          r->>'course', (r->>'holes_played')::int, (r->>'gross')::int, (r->>'to_par')::int, r);

  -- Sam: a nine-hole round last week that anyone can see.
  r := pg_temp.round_summary('Riverside Muni', 'White', pars[1:9],
         array[6,5,4,6,5,5,3,5,6],
         array[2,2,2,2,2,3,1,2,2], 3, 2, 2, 1, 201.0, 226.3);
  insert into public.posts (owner_id, kind, source, source_id, played_at, visibility, caption,
                            course_name, holes_played, gross_score, to_par, summary)
  values (sam, 'round', 'seed', 'sam-round-2', now() - interval '6 days', 'everyone', null,
          r->>'course', (r->>'holes_played')::int, (r->>'gross')::int, (r->>'to_par')::int, r);

  if my_username <> '' then
    select id into me from public.profiles where username = lower(my_username);
    if me is null then
      raise notice 'No golfer named %, so Sam did not send you a follow request', my_username;
    else
      insert into public.follows (follower_id, followee_id) values (sam, me);
    end if;
  end if;

  raise notice 'Created maya_test and sam_test';
end $$;
