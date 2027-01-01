-- WIPES ALL SOCIAL DATA: every profile, post, kudos, comment, follow, block,
-- challenge and report, for every user including you. Sign-in accounts are kept, so
-- next time you open the Feed tab you'll be asked to pick a username again.
-- This can't be undone. Only for development, never once real people use
-- the app.

truncate public.reports, public.comments, public.kudos, public.posts,
         public.follows, public.blocks, public.challenge_players, public.challenges,
         public.challenge_pushes, public.push_tokens,
         public.profiles;

-- To also delete every sign-in account, uncomment the next line. You'll
-- need to create your account again in the app.
-- delete from auth.users;
