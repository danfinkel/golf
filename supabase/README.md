# Supabase backend for the social feed and the coach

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

`tests/rls_test.sql` signs in as four test users and checks 52 rules, such as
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

## Sign-in setup

The app reads its Supabase and Google settings from `Config/Social.xcconfig`.
All of those values are public by design.

### Email and password (works today, including TestFlight)

Supabase only lets you edit email templates with a custom SMTP server, so
the app uses email and password instead of an emailed code:

1. In Supabase, open Authentication, then Sign In / Providers, then **Email**.
2. Turn off **Confirm email** and save.
3. The Feed tab shows email and password fields. Debug builds always do;
   TestFlight and App Store builds do while `EMAIL_SIGN_IN_ENABLED = YES`
   in `Config/Social.xcconfig`.
   "Create account" signs you straight in.

Turn **Confirm email** back on (with custom SMTP) before real users arrive.
Set `EMAIL_SIGN_IN_ENABLED = NO` once Google or Apple sign-in works if
you want to hide it.

### Google

1. In [Google Cloud Console](https://console.cloud.google.com/), create a project
   and configure the OAuth consent screen (External, app name D-Plane).
2. Under Credentials, create an **OAuth client ID** of type **iOS** with bundle id
   `com.danfinkel.golfdash`. Note its client id and its "iOS URL scheme"
   (the reversed id that starts with `com.googleusercontent.apps.`).
3. Create a second OAuth client ID of type **Web application**. Note its client
   id and secret.
4. In Supabase, open Authentication, then Sign In / Providers, then **Google**. Turn it on,
   paste the **Web** client id and secret, add the **iOS** client id to
   "Authorized Client IDs" (comma-separated after the web one), and turn on
   **Skip nonce checks** (the iOS Google SDK doesn't pass a nonce Supabase can check).
5. Put the iOS client id and reversed id into `Config/Social.xcconfig`
   (`GOOGLE_IOS_CLIENT_ID`, `GOOGLE_REVERSED_CLIENT_ID`), then run `xcodegen generate`.

### Apple (after joining the Apple Developer Program)

1. Add the Sign in with Apple capability to `com.danfinkel.golfdash`.
2. In Supabase, turn on the **Apple** provider and add `com.danfinkel.golfdash`
   as an authorized client id.
3. Set `SIGN_IN_WITH_APPLE_ENABLED = YES` in `Config/Social.xcconfig`.

## Ask the coach (Gemini)

"Ask the coach" on round and session pages answers on the phone with Apple
Intelligence by default. When the player picks **Google Gemini** instead,
the app calls the `ask-coach` Edge Function (`functions/ask-coach/index.ts`)
with a text summary of one round or session plus their recent baseline. The
function checks the signed-in user, claims one question against their caps,
asks Gemini, and records the tokens in `ai_usage`. The Gemini key exists only
as a Supabase secret.

Gemini's free tier costs nothing, but has per-project limits (shown in
[AI Studio](https://aistudio.google.com/rate-limit)) and Google may use
free-tier prompts and answers to improve its products. The summaries hold
golf stats only, no names or TrackMan ids.

Caps, per user: questions in the last 24 hours (`AI_DAILY_QUESTIONS`,
default 20), which also keeps one person from using up the project's free
quota. A chat holds up to seven questions.

Set it up once, with the Supabase CLI linked to the project (see "Apply the
database"):

1. Apply `migrations/20261209000000_ask_coach.sql` (SQL editor, or
   `supabase db push`).
2. Create a free API key at [Google AI Studio](https://aistudio.google.com/apikey),
   then store it: `supabase secrets set GEMINI_API_KEY=...`
   Optional: `GEMINI_MODELS`, a comma-separated list of models to try in
   order (default `gemini-3.6-flash,gemini-3.5-flash-lite,gemini-3.1-flash-lite`,
   all on the free tier), and `AI_DAILY_QUESTIONS`.

When a model is overloaded (503), rate limited (429) or missing (404), the
function tries it again once, then moves to the next model, all within 45
seconds, before telling the player Gemini is busy. Every response carries a
`version` field, and each request logs `ask-coach <version>`, so the logs
show which version is deployed.
3. Deploy: `supabase functions deploy ask-coach --no-verify-jwt`.
   The function checks the user's session token itself, so the gateway check
   is off; that also keeps it working with the new publishable keys.

The function can also answer with Claude (`provider: "claude"`, model
`claude-opus-5-5`) if `ANTHROPIC_API_KEY` is set; that is paid, so the app
doesn't offer it today, and `AI_MONTHLY_BUDGET_USD` (default 5) caps its
spend per person per month.

## Course lookups (Gemini with Google Search)

Each round page shows a short description of its course, written on the
phone from the scorecard (pars, lengths, stroke index) and saved once per
course. **Look it up on the web with Gemini** calls the `course-overview`
Edge Function (`functions/course-overview/index.ts`) with the course's name
and scorecard. It asks Gemini with Grounding with Google Search and returns
a short overview, its source links and Google's search-suggestion chips.
Each lookup is a row in `ai_usage` with subject `course` and counts against
`AI_DAILY_QUESTIONS`. The phone saves the answer for that course, so it
asks once per course.

Google's terms for grounded answers: show them only to the person who asked,
unchanged, with their search suggestions. That's why nothing is cached on
the server and the app shows the overview apart from its own text. Gemini 3
models get 5,000 free grounded searches a month per project.

Set up, after "Ask the coach" above (it uses the same `GEMINI_API_KEY`):

1. Apply `migrations/20261220010000_ai_usage_course.sql`.
2. Deploy: `supabase functions deploy course-overview --no-verify-jwt`.

To see usage: `select user_id, model, count(*) from ai_usage
where created_at > now() - interval '1 day' group by 1, 2;`
