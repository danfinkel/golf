-- Row-level security tests for the social schema.
--
-- Runs in one transaction and rolls back, so it leaves no data behind.
-- Locally:  psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_test.sql
-- It prints "ALL RLS TESTS PASSED" at the end, or stops at the first failure.
--
-- Users: alice approves followers, bob and carol are ordinary accounts,
-- dave lets anyone follow him.

begin;

create function pg_temp.ok(cond boolean, what text) returns void language plpgsql as $$
begin
  if cond is distinct from true then raise exception 'FAILED: %', what; end if;
  raise notice 'ok: %', what;
end $$;

-- True when the statement raises an error (e.g. an RLS or privilege refusal).
create function pg_temp.fails(stmt text) returns boolean language plpgsql as $$
begin
  execute stmt;
  return false;
exception when others then
  return true;
end $$;

create function pg_temp.as_user(name text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', case name
      when 'alice' then '00000000-0000-0000-0000-00000000000a'
      when 'bob'   then '00000000-0000-0000-0000-00000000000b'
      when 'carol' then '00000000-0000-0000-0000-00000000000c'
      when 'dave'  then '00000000-0000-0000-0000-00000000000d' end, 'role', 'authenticated')::text, true);
end $$;

grant execute on all functions in schema pg_temp to authenticated, anon;

-- Setup, as the database owner ------------------------------------------------
insert into auth.users (id) values
  ('00000000-0000-0000-0000-00000000000a'), ('00000000-0000-0000-0000-00000000000b'),
  ('00000000-0000-0000-0000-00000000000c'), ('00000000-0000-0000-0000-00000000000d');

-- Each user creates their own profile.
set local role authenticated;
select pg_temp.as_user('alice');
insert into profiles (id, username, display_name) values ('00000000-0000-0000-0000-00000000000a', 'alice', 'Alice');
select pg_temp.ok(pg_temp.fails($q$insert into profiles (id, username, display_name)
  values ('00000000-0000-0000-0000-00000000000b', 'imposter', 'Not Bob')$q$),
  'alice cannot create a profile for someone else');
select pg_temp.as_user('bob');
insert into profiles (id, username, display_name) values ('00000000-0000-0000-0000-00000000000b', 'bob', 'Bob');
select pg_temp.as_user('carol');
insert into profiles (id, username, display_name) values ('00000000-0000-0000-0000-00000000000c', 'carol', 'Carol');
select pg_temp.as_user('dave');
insert into profiles (id, username, display_name, approve_followers)
  values ('00000000-0000-0000-0000-00000000000d', 'dave', 'Dave', false);

-- Alice shares three rounds with different visibility.
select pg_temp.as_user('alice');
insert into posts (id, kind, source_id, played_at, visibility, course_name, gross_score, summary) values
  ('00000000-0000-0000-0000-0000000000f1', 'round', 'h1', '2026-11-20', 'followers', 'Pine Hills', 84, '{"gross":84}'),
  ('00000000-0000-0000-0000-0000000000e1', 'round', 'h2', '2026-11-21', 'everyone',  'Pine Hills', 86, '{"gross":86}'),
  ('00000000-0000-0000-0000-0000000000d1', 'round', 'h3', '2026-11-22', 'only_me',   'Pine Hills', 99, '{"gross":99}');
select pg_temp.ok((select count(*) from posts) = 3, 'alice sees all three of her own posts');
select pg_temp.ok((select count(*) from get_feed()) = 0, 'your own posts are not in your feed');

-- Sharing the same round again updates it instead of duplicating.
insert into posts (kind, source_id, played_at, visibility, gross_score, summary)
  values ('round', 'h1', '2026-11-20', 'followers', 83, '{"gross":83}')
  on conflict (owner_id, source, source_id) do update set gross_score = excluded.gross_score, summary = excluded.summary;
select pg_temp.ok((select count(*) from posts) = 3 and
  (select gross_score from posts where id = '00000000-0000-0000-0000-0000000000f1') = 83,
  'upsert on the source id updates the existing post');

-- Bob asks to follow Alice; she approves followers, so it is pending.
select pg_temp.as_user('bob');
insert into follows (followee_id) values ('00000000-0000-0000-0000-00000000000a');
select pg_temp.ok((select status from follows where followee_id = '00000000-0000-0000-0000-00000000000a') = 'pending',
  'a follow request to alice starts pending');
select pg_temp.ok((select array_agg(id order by id) from posts) = array['00000000-0000-0000-0000-0000000000e1'::uuid],
  'a pending follower sees only the Everyone post');
select pg_temp.ok(pg_temp.fails($q$insert into kudos (post_id) values ('00000000-0000-0000-0000-0000000000f1')$q$),
  'bob cannot give kudos on a post he cannot see');
select pg_temp.ok(pg_temp.fails($q$insert into comments (post_id, body) values ('00000000-0000-0000-0000-0000000000f1', 'hi')$q$),
  'bob cannot comment on a post he cannot see');

-- Bob cannot accept his own request, or force it accepted.
update follows set status = 'accepted' where followee_id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.ok((select status from follows where followee_id = '00000000-0000-0000-0000-00000000000a') = 'pending',
  'bob cannot accept his own follow request');
select pg_temp.ok(pg_temp.fails($q$update follows set followee_id = '00000000-0000-0000-0000-00000000000c'$q$),
  'only the status column of a follow can be changed');
select pg_temp.ok(pg_temp.fails($q$insert into follows (follower_id, followee_id)
  values ('00000000-0000-0000-0000-00000000000c', '00000000-0000-0000-0000-00000000000a')$q$),
  'bob cannot create a follow on behalf of carol');

-- Carol follows Dave, who lets anyone follow; it is accepted at once even if she asks for pending.
select pg_temp.as_user('carol');
insert into follows (followee_id, status) values ('00000000-0000-0000-0000-00000000000d', 'pending');
select pg_temp.ok((select status from follows where followee_id = '00000000-0000-0000-0000-00000000000d') = 'accepted',
  'following an open account is accepted immediately');
select pg_temp.as_user('alice');
insert into follows (followee_id, status) values ('00000000-0000-0000-0000-00000000000c', 'accepted');
select pg_temp.ok((select status from follows where followee_id = '00000000-0000-0000-0000-00000000000c') = 'pending',
  'a client cannot skip approval by sending status accepted');
delete from follows where followee_id = '00000000-0000-0000-0000-00000000000c';

-- Alice approves Bob.
update follows set status = 'accepted' where follower_id = '00000000-0000-0000-0000-00000000000b';
select pg_temp.as_user('bob');
select pg_temp.ok((select count(*) from posts) = 2, 'an accepted follower sees Followers and Everyone posts');
select pg_temp.ok(not exists (select 1 from posts where id = '00000000-0000-0000-0000-0000000000d1'),
  'an accepted follower does not see an Only me post');
select pg_temp.ok((select count(*) from get_feed()) = 2, 'bob''s feed holds alice''s two visible posts');

-- Kudos and comments.
insert into kudos (post_id) values ('00000000-0000-0000-0000-0000000000f1');
insert into comments (id, post_id, body) values
  ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000f1', 'Nice round'),
  ('00000000-0000-0000-0000-0000000000c2', '00000000-0000-0000-0000-0000000000f1', 'Rematch?');
select pg_temp.ok((select kudoed from get_feed() where id = '00000000-0000-0000-0000-0000000000f1'),
  'the feed marks posts bob gave kudos to');
select pg_temp.ok(pg_temp.fails($q$insert into kudos (post_id, user_id)
  values ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-00000000000c')$q$),
  'bob cannot give kudos as carol');
select pg_temp.ok(pg_temp.fails($q$insert into posts (owner_id, kind, source_id, played_at, summary)
  values ('00000000-0000-0000-0000-00000000000a', 'round', 'x', now(), '{}')$q$),
  'bob cannot post as alice');
update posts set gross_score = 70;
delete from posts;
select pg_temp.as_user('alice');
select pg_temp.ok((select count(*) from posts) = 3 and
  (select gross_score from posts where id = '00000000-0000-0000-0000-0000000000f1') = 83,
  'bob cannot change or delete alice''s posts');
select pg_temp.ok((select count(*) from kudos where post_id = '00000000-0000-0000-0000-0000000000f1') = 1
  and (select count(*) from comments where post_id = '00000000-0000-0000-0000-0000000000f1') = 2,
  'alice sees the kudos and comments on her post');
delete from comments where id = '00000000-0000-0000-0000-0000000000c2';
select pg_temp.ok((select count(*) from comments) = 1, 'alice can delete a comment on her own post');

-- Carol does not follow Alice.
select pg_temp.as_user('carol');
select pg_temp.ok((select count(*) from posts) = 1, 'a non-follower sees only the Everyone post');
select pg_temp.ok((select count(*) from comments) = 0 and (select count(*) from kudos) = 0,
  'a non-follower cannot read comments or kudos on a Followers post');
select pg_temp.ok((select count(*) from get_feed()) = 0, 'the feed holds only people you follow');
select pg_temp.ok((select count(*) from follows) = 1, 'carol sees only follow rows she is part of');
select pg_temp.ok((select followers = 1 and posts = 1 from profile_stats('00000000-0000-0000-0000-00000000000a')),
  'profile stats count followers and only the posts carol can see');
delete from comments;
select pg_temp.as_user('alice');
select pg_temp.ok((select count(*) from comments) = 1, 'carol cannot delete bob''s comment');

-- Reports can be filed but not read back.
select pg_temp.as_user('carol');
insert into reports (post_id, reason) values ('00000000-0000-0000-0000-0000000000e1', 'spam');
select pg_temp.ok((select count(*) from reports) = 0, 'reports cannot be read from the app');
select pg_temp.ok(pg_temp.fails($q$insert into reports (reason) values ('no target')$q$),
  'a report must name a post, comment or profile');

-- Avatars: only under your own folder.
insert into storage.objects (bucket_id, name) values ('avatars', '00000000-0000-0000-0000-00000000000c/avatar.jpg');
select pg_temp.ok(pg_temp.fails($q$insert into storage.objects (bucket_id, name)
  values ('avatars', '00000000-0000-0000-0000-00000000000a/avatar.jpg')$q$),
  'carol cannot upload into alice''s avatar folder');

-- Alice blocks Bob: the follow goes, and they disappear for each other.
select pg_temp.as_user('alice');
insert into blocks (blocked_id) values ('00000000-0000-0000-0000-00000000000b');
select pg_temp.ok((select count(*) from comments) = 0, 'alice no longer sees comments from bob');
select pg_temp.ok(exists (select 1 from profiles where username = 'bob'), 'alice can still see bob''s profile to unblock him');
select pg_temp.as_user('bob');
select pg_temp.ok((select count(*) from follows) = 0, 'blocking removes the follow');
select pg_temp.ok((select count(*) from posts) = 0, 'a blocked user sees none of alice''s posts, even Everyone');
select pg_temp.ok(not exists (select 1 from profiles where username = 'alice'), 'a blocked user cannot find alice');
select pg_temp.ok(pg_temp.fails($q$insert into follows (followee_id) values ('00000000-0000-0000-0000-00000000000a')$q$),
  'a blocked user cannot follow alice again');
select pg_temp.ok((select count(*) from blocks) = 0, 'bob cannot see that he was blocked');

-- Signed out: nothing.
reset role;
set local role anon;
select pg_temp.ok(pg_temp.fails('select 1 from posts'), 'signed-out requests cannot read posts');
select pg_temp.ok(pg_temp.fails('select * from get_feed()'), 'signed-out requests cannot call the feed');

-- Deleting an account removes everything it owns.
reset role;
set local role authenticated;
select pg_temp.as_user('alice');
select delete_my_account();
reset role;
select pg_temp.ok(not exists (select 1 from auth.users where id = '00000000-0000-0000-0000-00000000000a')
  and not exists (select 1 from profiles where id = '00000000-0000-0000-0000-00000000000a')
  and not exists (select 1 from posts where owner_id = '00000000-0000-0000-0000-00000000000a')
  and not exists (select 1 from kudos where post_id = '00000000-0000-0000-0000-0000000000f1'),
  'deleting an account removes the user, profile, posts and their kudos');
select pg_temp.ok(exists (select 1 from profiles where id = '00000000-0000-0000-0000-00000000000b'),
  'deleting one account leaves others alone');
select pg_temp.ok((select count(*) from reports) = 1, 'reports outlive the post they named');
set local role anon;
select pg_temp.ok(pg_temp.fails('select delete_my_account()'), 'signed-out requests cannot delete accounts');

-- Ask the coach: only the service role claims questions, caps hold, users see only their own usage.
reset role;
set local role authenticated;
select pg_temp.as_user('bob');
select pg_temp.ok(pg_temp.fails($q$select ai_claim_question('00000000-0000-0000-0000-00000000000b', 'round', 5, 1000000)$q$),
  'a signed-in user cannot claim AI questions directly');
select pg_temp.ok(pg_temp.fails($q$insert into ai_usage (user_id, subject) values ('00000000-0000-0000-0000-00000000000b', 'round')$q$),
  'a signed-in user cannot write AI usage');
reset role;
set local role service_role;
select pg_temp.ok((select questions_left_today from ai_claim_question('00000000-0000-0000-0000-00000000000b', 'round', 2, 1000000)) = 1,
  'the first question of the day leaves one of two');
select ai_finish_question((select max(id) from ai_usage), 'claude-opus-5-5', 1000, 200, 0, 0, 8000);
select pg_temp.ok((select questions_left_today from ai_claim_question('00000000-0000-0000-0000-00000000000b', 'practice', 2, 1000000)) = 0,
  'the second question leaves none');
select pg_temp.ok(pg_temp.fails($q$select ai_claim_question('00000000-0000-0000-0000-00000000000b', 'round', 2, 1000000)$q$),
  'a third question in a day is refused');
select ai_release_question((select max(id) from ai_usage));
select pg_temp.ok((select count(*) from ai_usage where user_id = '00000000-0000-0000-0000-00000000000b') = 1,
  'a released question no longer counts');
select pg_temp.ok(pg_temp.fails($q$select ai_claim_question('00000000-0000-0000-0000-00000000000b', 'round', 10, 8000)$q$),
  'a question over the monthly budget is refused');
reset role;
set local role authenticated;
select pg_temp.as_user('bob');
select pg_temp.ok((select count(*) from ai_usage) = 1, 'bob sees his own AI usage');
select pg_temp.as_user('carol');
select pg_temp.ok((select count(*) from ai_usage) = 0, 'carol cannot see bob''s AI usage');

-- Course shapes: shared per course, written only by the Edge Function.
reset role;
set local role authenticated;
select pg_temp.as_user('bob');
select pg_temp.ok(pg_temp.fails($q$select * from course_shapes$q$), 'a signed-in user cannot read course shapes directly');
select pg_temp.ok(pg_temp.fails($q$insert into course_shapes (course_key, course_name) values ('x', 'X')$q$),
  'a signed-in user cannot write course shapes');

-- Offensive text is refused on the server; ordinary golf talk isn't.
reset role;
select pg_temp.ok(is_offensive('what a fucking round') and is_offensive('Sh1t.') and is_offensive('$hit')
  and is_offensive('fuuuuck') and is_offensive('go KILL yourself') and is_offensive('bad_bitch') and is_offensive('sh!t') and is_offensive('Bitch!!'),
  'the filter catches offensive words and common disguises');
select pg_temp.ok(not is_offensive('Mishit a 7175-yard par 72, 7175 yards, then hit 5 of 14 fairways')
  and not is_offensive('Scunthorpe Golf Club') and not is_offensive('Dick hit it stiff, class wedge')
  and not is_offensive('The Dyke Golf Club') and not is_offensive('Grape Creek') and not is_offensive(null),
  'the filter leaves golf talk, course names and people''s names alone');
set local role authenticated;
select pg_temp.as_user('bob');
select pg_temp.ok(pg_temp.fails($q$update profiles set display_name = 'Shit Head' where id = '00000000-0000-0000-0000-00000000000b'$q$),
  'an offensive display name is refused');
select pg_temp.ok(pg_temp.fails($q$insert into posts (kind, source_id, played_at, caption, summary) values ('round', 'filter-1', now(), 'fuck this course', '{}')$q$),
  'an offensive caption is refused');
select pg_temp.ok(pg_temp.fails($q$insert into posts (kind, source_id, played_at, summary) values ('round', 'filter-2', now(), '{"course": "Fuck Off Golf Club"}')$q$),
  'an offensive course name inside a shared round is refused');
insert into posts (id, kind, source_id, played_at, caption, summary)
  values ('00000000-0000-0000-0000-0000000000f9', 'round', 'filter-3', now(), 'Mishit two, still broke 90', '{"course": "Pine Hills"}');
select pg_temp.ok(pg_temp.fails($q$insert into comments (post_id, body) values ('00000000-0000-0000-0000-0000000000f9', 'you retard')$q$),
  'an offensive comment is refused');
insert into comments (post_id, body) values ('00000000-0000-0000-0000-0000000000f9', 'Nice round!');
select pg_temp.ok((select count(*) from comments where post_id = '00000000-0000-0000-0000-0000000000f9') = 1,
  'an ordinary post and comment go through');
select pg_temp.ok(pg_temp.fails('select * from blocked_words') and pg_temp.fails($q$insert into blocked_words (word) values ('golf')$q$)
  and pg_temp.fails($q$select is_offensive('x')$q$), 'a signed-in user cannot read or change the filter');

reset role;
do $$ begin raise notice 'ALL RLS TESTS PASSED'; end $$;
rollback;
