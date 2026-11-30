# Supabase backend for the social feed

The social feed (follows, shared rounds and practice sessions, kudos and
comments) runs on Supabase. The database holds only **summaries** that the
phone builds; raw shots and TrackMan credentials never leave the device.

Project URL: `https://syrkbwyjejfmrehhphdi.supabase.co`

The app uses the project's **publishable** key, which is safe to ship in the
app because row-level security guards every table. Never put the secret
(service_role) key in the app or in this repository.

## Apply the database

Pick one:

- **SQL editor (quickest).** In the Supabase dashboard, open SQL Editor, paste
  the whole of `migrations/20261130000000_social.sql`, and run it once.
- **Supabase CLI.** From the repo root: `supabase init` (first time only, keep
  the existing `supabase/` folder), `supabase link --project-ref syrkbwyjejfmrehhphdi`,
  then `supabase db push`.

The migration creates the tables, the policies, the `get_feed` and
`profile_stats` functions, and a public `avatars` storage bucket.

## What is in it

| Table | One row per |
| --- | --- |
| `profiles` | account: username, display name, avatar, opt-in handicap, privacy defaults |
| `follows` | follower and followee; `pending` until approved when the followee approves followers |
| `posts` | shared round or practice session: a few typed columns plus the `summary` JSON |
| `kudos` | post and person |
| `comments` | comment on a post |
| `blocks` | blocker and blocked; hides everything both ways and drops follows |
| `reports` | report of a post, comment or profile; readable only from the dashboard |

A post is visible to its owner, to any signed-in user when it is `everyone`,
and to accepted followers when it is `followers`. `only_me` posts are visible
to the owner alone. Kudos and comments follow their post's visibility.

## Tests

`tests/rls_test.sql` signs in as four test users and checks 37 rules, such as
"a pending follower cannot see a Followers post" and "a blocked user cannot
find you". It runs in one transaction and rolls back.

Against a plain local Postgres (CI does this):

```sh
createdb social_test
psql -d social_test -v ON_ERROR_STOP=1 -f supabase/tests/local/supabase_stub.sql
psql -d social_test -v ON_ERROR_STOP=1 -f supabase/migrations/20261130000000_social.sql
psql -d social_test -v ON_ERROR_STOP=1 -q -t -f supabase/tests/rls_test.sql
```

`tests/local/supabase_stub.sql` stands in for Supabase's `auth` and `storage`
schemas. Never run it against the real project. The RLS test itself can run
against the real database (`psql "$DB_URL" -f supabase/tests/rls_test.sql`);
it leaves nothing behind.
