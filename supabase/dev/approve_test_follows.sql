-- The test golfers can't sign in, so run this to have Sam approve your
-- follow request. His followers-only round then shows up in your feed.

update public.follows set status = 'accepted'
where followee_id in (select id from auth.users where email like '%@test-golfer.invalid');
