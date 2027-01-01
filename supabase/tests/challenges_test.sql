-- Tests for Compete (challenges). One transaction, rolled back, like
-- rls_test.sql. Prints "ALL CHALLENGE TESTS PASSED".
--
-- bob and carol follow alice, and alice follows bob. dave follows nobody.

begin;

create function pg_temp.ok(cond boolean, what text) returns void language plpgsql as $$
begin
  if cond is distinct from true then raise exception 'FAILED: %', what; end if;
  raise notice 'ok: %', what;
end $$;

-- The error a statement raises, or null when it works.
create function pg_temp.error(stmt text) returns text language plpgsql as $$
begin
  execute stmt;
  return null;
exception when others then
  return sqlerrm;
end $$;

create function pg_temp.id(name text) returns uuid language sql immutable as $$
  select ('00000000-0000-0000-0000-00000000000' || left(name, 1))::uuid $$;

create function pg_temp.as_user(name text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', pg_temp.id(name), 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.round(source text, gross int, net int, played timestamptz default now()) returns jsonb language sql as $$
  select jsonb_build_object('source_id', source, 'played_at', played, 'course', 'Pine Hollow GC', 'tee', 'Blue',
    'gross', gross, 'net', net, 'to_par', gross - 36, 'secret', 'dropped',
    'holes', '[{"number": 1, "par": 4, "score": 5}]'::jsonb) $$;

-- One player's row of one challenge, as the signed-in user sees it.
create function pg_temp.seen(challenge uuid) returns jsonb language sql as $$
  select c from jsonb_array_elements(get_challenges()) c where c ->> 'id' = challenge::text $$;
create function pg_temp.player(challenge uuid, name text) returns jsonb language sql as $$
  select p from jsonb_array_elements(pg_temp.seen(challenge) -> 'players') p where p ->> 'id' = pg_temp.id(name)::text $$;

grant execute on all functions in schema pg_temp to authenticated, anon;

insert into auth.users (id) select pg_temp.id(n) from unnest(array['alice', 'bob', 'carol', 'dave']) n;
insert into profiles (id, username, display_name) select pg_temp.id(n), n, initcap(n) from unnest(array['alice', 'bob', 'carol', 'dave']) n;
insert into follows (follower_id, followee_id) values
  (pg_temp.id('bob'), pg_temp.id('alice')), (pg_temp.id('carol'), pg_temp.id('alice')), (pg_temp.id('alice'), pg_temp.id('bob'));
update follows set status = 'accepted';
insert into posts (id, owner_id, kind, source_id, played_at, visibility, summary) values
  ('00000000-0000-0000-0000-0000000000a1', pg_temp.id('alice'), 'round', 'pa1', now(), 'followers',
   '{"course": "Cedar Ridge", "holes_played": 9, "gross": 46, "to_par": 10, "holes": [{"number": 10, "par": 4, "score": 5}, {"number": 18, "par": 4, "score": 6}]}'),
  ('00000000-0000-0000-0000-0000000000a2', pg_temp.id('alice'), 'round', 'pa2', now(), 'only_me',
   '{"course": "Cedar Ridge", "holes_played": 18, "gross": 90}'),
  ('00000000-0000-0000-0000-0000000000a3', pg_temp.id('alice'), 'round', 'pa3', now(), 'everyone',
   '{"course": "Cedar Ridge", "holes_played": 18, "gross": 90, "net": 74, "to_par": 18}');

create temp table made (name text primary key, id uuid);
grant all on made to authenticated, service_role;

set local role authenticated;
select pg_temp.as_user('alice');

-- Tables are closed; only the functions work.
select pg_temp.ok(pg_temp.error('select * from challenges') is not null and pg_temp.error('select * from challenge_players') is not null
  and pg_temp.error(format('insert into challenge_players values (%L, %L, ''accepted'')', gen_random_uuid(), auth.uid())) is not null,
  'the tables cannot be read or written directly');
select pg_temp.ok(pg_temp.error('select clean_challenge_entry(''{}'')') like 'permission denied%'
  and pg_temp.error(format('select challenge_without_net(%L)', gen_random_uuid())) like 'permission denied%', 'helpers are private');

-- Sending.
insert into made select 'dare', send_challenge(array[pg_temp.id('bob'), pg_temp.id('carol'), pg_temp.id('bob')],
  pg_temp.round('a1', 43, 34), 'Pine Hollow GC', 'front', 'net', ' Loser buys breakfast ');
select pg_temp.ok(jsonb_array_length(get_challenges()) = 1 and jsonb_array_length(pg_temp.seen(id) -> 'players') = 3
  and pg_temp.seen(id) ->> 'message' = 'Loser buys breakfast', 'alice dares bob and carol') from made where name = 'dare';
select pg_temp.ok(pg_temp.player(id, 'alice') #>> '{entry,gross}' = '43' and not pg_temp.player(id, 'alice') -> 'entry' ? 'source_id'
  and not pg_temp.player(id, 'alice') -> 'entry' ? 'secret', 'her round is the target, without its id or unknown fields') from made where name = 'dare';
select pg_temp.ok(pg_temp.error(format('select send_challenge(array[%L]::uuid[], %L, ''X'', ''front'', ''net'')', pg_temp.id('dave'), pg_temp.round('a1', 43, 34)))
  like '%people who follow you%', 'she cannot dare someone who does not follow her');
select pg_temp.ok(pg_temp.error(format('select send_challenge(array[%L]::uuid[], %L, ''X'', ''front'', ''net'')', pg_temp.id('bob'), pg_temp.round('a1', 43, null)))
  like '%no net score%', 'net needs a net score');
select pg_temp.ok(pg_temp.error(format('select send_challenge(array[%L]::uuid[], %L, null, ''front'', ''gross'')', pg_temp.id('bob'), pg_temp.round('a1', 43, 34)))
  is not null, 'any course cannot be scored gross');
select pg_temp.ok(pg_temp.error(format('select send_challenge(array[%L]::uuid[], ''{"gross": "x"}'', ''X'', ''front'', ''gross'')', pg_temp.id('bob')))
  like '%can''t be used%', 'a malformed round is refused');
select pg_temp.ok(pg_temp.error(format('select send_challenge(array[%L]::uuid[], %L, ''X'', ''front'', ''gross'', ''you wanker'')', pg_temp.id('bob'), pg_temp.round('a1', 43, 34)))
  like '%aren''t allowed%', 'the text filter reads the message');

-- Only players see it.
select pg_temp.as_user('dave');
select pg_temp.ok(get_challenges() = '[]'::jsonb, 'dave does not see it');
select pg_temp.ok(pg_temp.error(format('select answer_challenge(%L, true)', id)) like '%isn''t open%'
  and pg_temp.error(format('select enter_challenge_round(%L, %L)', id, pg_temp.round('d1', 30, 30))) like '%isn''t open%',
  'dave cannot join it') from made where name = 'dare';

-- Playing.
select pg_temp.as_user('bob');
select pg_temp.ok(pg_temp.error(format('select enter_challenge_round(%L, %L)', id, pg_temp.round('b1', 39, 33))) like '%isn''t open%',
  'bob has to accept before he plays') from made where name = 'dare';
select answer_challenge(id, true) from made where name = 'dare';
select pg_temp.ok(pg_temp.error(format('select enter_challenge_round(%L, %L)', id, pg_temp.round('b0', 30, 24, now() - interval '3 days'))) like '%wasn''t played during%',
  'an old round does not count') from made where name = 'dare';
select enter_challenge_round(id, pg_temp.round('b1', 39, 33)) from made where name = 'dare';
select pg_temp.ok(pg_temp.error(format('select enter_challenge_round(%L, %L)', id, pg_temp.round('b2', 38, 32))) like '%already have%',
  'only his first round counts') from made where name = 'dare';
select pg_temp.ok(pg_temp.error(format('select leave_challenge(%L)', id)) like '%result stands%', 'he cannot leave after playing') from made where name = 'dare';
select remove_challenge_round(id) from made where name = 'dare';
select pg_temp.ok(pg_temp.error(format('select enter_challenge_round(%L, %L)', id, pg_temp.round('b1', 39, 33))) like '%took that round out%',
  'a round taken out stays out') from made where name = 'dare';
select enter_challenge_round(id, pg_temp.round('b2', 41, 35)) from made where name = 'dare';

select pg_temp.as_user('alice');
select pg_temp.ok(pg_temp.player(id, 'bob') ->> 'removed_count' = '1' and pg_temp.player(id, 'bob') -> 'removed' = '[]'
  and pg_temp.player(id, 'bob') #>> '{entry,gross}' = '41', 'alice sees his round and that he took one out') from made where name = 'dare';
select pg_temp.ok(pg_temp.error(format('select leave_challenge(%L)', id)) like '%result stands%'
  and pg_temp.error(format('select enter_challenge_round(%L, %L)', id, pg_temp.round('a9', 30, 30))) like '%isn''t open%'
  and pg_temp.error(format('select remove_challenge_round(%L)', id)) like '%can''t be taken out%',
  'alice cannot call it off or change her round once bob has played') from made where name = 'dare';

-- Going after bob's round.
insert into made select 'chase', chase_round(id, pg_temp.id('bob')) from made where name = 'dare';
select pg_temp.ok(pg_temp.seen(id) ->> 'target_id' = pg_temp.id('bob')::text and pg_temp.player(id, 'bob') #>> '{entry,gross}' = '41'
  and pg_temp.player(id, 'alice') ->> 'status' = 'accepted' and pg_temp.player(id, 'alice') -> 'entry' = 'null',
  'alice goes after bob''s round') from made where name = 'chase';
select pg_temp.ok(chase_round(id, pg_temp.id('bob')) = (select id from made where name = 'chase')
  and pg_temp.error(format('select chase_round(%L, %L)', id, pg_temp.id('carol'))) is not null, 'once, and only a round that was played') from made where name = 'dare';
select pg_temp.as_user('dave');
select pg_temp.ok(pg_temp.error(format('select chase_round(%L, %L)', id, pg_temp.id('bob'))) is not null, 'not from outside the challenge') from made where name = 'dare';

-- No handicap.
select pg_temp.as_user('carol');
select pg_temp.ok(pg_temp.error(format('select answer_challenge(%L, true, false)', id)) like '%scored net%',
  'carol cannot turn it gross after bob played net') from made where name = 'dare';
select answer_challenge(id, false) from made where name = 'dare';
select pg_temp.ok(get_challenges() = '[]'::jsonb, 'turning it down hides it');
select pg_temp.as_user('alice');
insert into made select 'gross', send_challenge(array[pg_temp.id('carol')], pg_temp.round('a1', 43, 34), 'Pine Hollow GC', 'front', 'net');
insert into made select 'any', send_challenge(array[pg_temp.id('carol')], pg_temp.round('a1', 43, 34), null, 'front', 'net');
select pg_temp.as_user('carol');
select answer_challenge(id, true, false) from made where name = 'gross';
select pg_temp.ok(pg_temp.seen(id) ->> 'metric' = 'gross', 'without a handicap it is scored gross') from made where name = 'gross';
select pg_temp.ok(pg_temp.error(format('select answer_challenge(%L, true, false)', id)) like '%needs a round with a handicap%',
  'any course needs a handicap') from made where name = 'any';

-- Taking on a shared round.
select pg_temp.as_user('bob');
insert into made select 'taken', take_on('00000000-0000-0000-0000-0000000000a1');
select pg_temp.ok(pg_temp.seen(id) ->> 'holes' = 'back' and pg_temp.seen(id) ->> 'metric' = 'gross'
  and pg_temp.player(id, 'alice') #>> '{entry,gross}' = '46' and pg_temp.player(id, 'bob') ->> 'status' = 'accepted',
  'bob takes on alice''s back nine, gross because she keeps her net score off it') from made where name = 'taken';
select pg_temp.ok(take_on('00000000-0000-0000-0000-0000000000a1') = id, 'taking it on twice finds the same challenge') from made where name = 'taken';
select pg_temp.ok(pg_temp.seen(take_on('00000000-0000-0000-0000-0000000000a3')) ->> 'metric' = 'net', 'net when her post has it');
select pg_temp.ok(pg_temp.error('select take_on(''00000000-0000-0000-0000-0000000000a2'')') like '%isn''t shared%', 'a private round cannot be taken on');
select pg_temp.as_user('dave');
select pg_temp.ok(pg_temp.error('select take_on(''00000000-0000-0000-0000-0000000000a3'')') like '%isn''t shared%', 'nor a public one by a stranger');

-- Notifications.
select pg_temp.as_user('bob');
select save_push_token(repeat('b', 64)), save_push_token(repeat('e', 64), true);
select pg_temp.as_user('alice');
select save_push_token(repeat('a', 64));
select pg_temp.ok(pg_temp.error('select * from push_tokens') is not null and pg_temp.error('select save_push_token(''x'')') is not null
  and pg_temp.error(format('select claim_challenge_pushes(%L, %L)', auth.uid(), id)) like 'permission denied%',
  'phones cannot read tokens or claim notifications') from made where name = 'dare';
insert into made select 'told', send_challenge(array[pg_temp.id('bob')], pg_temp.round('a5', 43, 34), 'Pine Hollow GC', 'front', 'net');
set local role service_role;
create temp table sent as select p.* from made, claim_challenge_pushes(pg_temp.id('alice'), id) p where name = 'told';
select pg_temp.ok((select count(*) from sent) = 2 and (select count(*) from sent where sandbox) = 1
  and (select bool_and(title = 'Alice dares you to beat 43' and body = 'Pine Hollow GC, front 9. You have 14 days.') from sent),
  'bob hears about the dare on both phones');
select pg_temp.ok(not exists (select 1 from claim_challenge_pushes(pg_temp.id('alice'), id))
  and not exists (select 1 from claim_challenge_pushes(pg_temp.id('bob'), id))
  and not exists (select 1 from claim_challenge_pushes(pg_temp.id('dave'), id)), 'once, and nobody else can set one off') from made where name = 'told';
set local role authenticated;
select pg_temp.as_user('bob');
select answer_challenge(id, true) from made where name = 'told';
select enter_challenge_round(id, pg_temp.round('b9', 39, 33)) from made where name = 'told';
set local role service_role;
select pg_temp.ok((select array_agg(p.title || '/' || p.body || '/' || p.token) from claim_challenge_pushes(pg_temp.id('bob'), id) p)
  = array['Bob took on your 43/Open to see how it went./' || repeat('a', 64)], 'alice hears that bob has played, not the score') from made where name = 'told';
set local role authenticated;
select pg_temp.as_user('carol');
select save_push_token(repeat('e', 64)), remove_push_token(repeat('b', 64));
reset role;
select pg_temp.ok((select user_id from push_tokens where token = repeat('e', 64)) = pg_temp.id('carol')
  and exists (select 1 from push_tokens where token = repeat('b', 64)), 'a phone follows who signs in there, and nobody can remove another''s');
set local role authenticated;

-- Leaving and calling off.
select pg_temp.as_user('bob');
select leave_challenge(id) from made where name = 'taken';
select pg_temp.ok(pg_temp.seen(id) is null, 'bob leaves before playing') from made where name = 'taken';
select pg_temp.as_user('alice');
select pg_temp.ok(pg_temp.seen(id) is null, 'and alice no longer sees an empty challenge') from made where name = 'taken';
select leave_challenge(id) from made where name = 'any';
select pg_temp.as_user('carol');
select pg_temp.ok(pg_temp.seen(id) is null, 'alice calls one off for everyone') from made where name = 'any';

-- Time runs out.
reset role;
update challenges set ends_at = now() - interval '2 days' where id = (select id from made where name = 'gross');
set local role authenticated;
select pg_temp.as_user('carol');
select pg_temp.ok(pg_temp.error(format('select enter_challenge_round(%L, %L)', id, pg_temp.round('c1', 40, null))) like '%isn''t open%',
  'nothing counts after the deadline') from made where name = 'gross';

-- Blocking.
select pg_temp.as_user('bob');
insert into blocks (blocked_id) values (pg_temp.id('alice'));
select pg_temp.ok(get_challenges() = '[]'::jsonb, 'blocking alice takes bob out of her challenges');

set local role anon;
select pg_temp.ok(pg_temp.error('select get_challenges()') like 'permission denied%', 'signed out, nothing works');

reset role;
do $$ begin raise notice 'ALL CHALLENGE TESTS PASSED'; end $$;
rollback;
