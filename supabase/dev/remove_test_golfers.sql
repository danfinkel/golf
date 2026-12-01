-- Removes the golfers that seed_test_golfers.sql made, with their posts,
-- kudos, comments, follows and blocks. Your own account is not touched.

delete from auth.users where email like '%@test-golfer.invalid';
