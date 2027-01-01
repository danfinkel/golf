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
  the whole of `migrations/20261130000000_social.sql`, and run it once. Then do
  the same with each later file in `migrations/`, in order.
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
| `challenges` | round that friends try to beat, with its rules and deadline; reached only through functions |
| `challenge_players` | golfer in a challenge, with a copy of the round they played |
| `push_tokens` | phone that Compete's notifications go to; closed to the app |
| `challenge_pushes` | notification already sent, so none goes out twice; closed to the app |
| `blocks` | blocker and blocked; hides everything both ways and drops follows |
| `blocked_words` | word or phrase the Feed refuses; readable only from the dashboard |
| `reports` | report of a post, comment or profile; readable only from the dashboard |
| `feedback` | message from the app's or web page's feedback form; readable only from the dashboard |

A post is visible to its owner, to any signed-in user when it is `everyone`,
and to accepted followers when it is `followers`. `only_me` posts are visible
to the owner alone. Kudos and comments follow their post's visibility.

## Tests

`tests/rls_test.sql` signs in as four test users and checks more than 60 rules, such as
"a pending follower cannot see a Followers post" and "a blocked user cannot
find you". It runs in one transaction and rolls back.

Against a plain local Postgres (CI does this):

```sh
createdb social_test
psql -d social_test -v ON_ERROR_STOP=1 -f supabase/tests/local/supabase_stub.sql
for f in supabase/migrations/*.sql; do psql -d social_test -v ON_ERROR_STOP=1 -f "$f"; done
psql -d social_test -v ON_ERROR_STOP=1 -q -t -f supabase/tests/rls_test.sql
psql -d social_test -v ON_ERROR_STOP=1 -q -t -f supabase/tests/challenges_test.sql
```

`tests/local/supabase_stub.sql` stands in for Supabase's `auth` and `storage`
schemas. Never run it against the real project. The RLS test itself can run
against the real database (`psql "$DB_URL" -f supabase/tests/rls_test.sql`);
it leaves nothing behind.

## Moderating the Feed

**Filter.** `migrations/20261222000000_text_filter.sql` refuses offensive
words in names, captions, comments and shared rounds. Add or remove words in
the SQL editor; no app update is needed:

```sql
insert into blocked_words (word) values ('example');
delete from blocked_words where word = 'example';
```

It applies to new and edited text, not to what's already there.

**Reports.** Nothing notifies you, so check regularly:

```sql
select r.created_at, r.reason, r.post_id, r.comment_id, r.profile_id,
       p.caption, c.body as comment, coalesce(pr.username, po.username, ca.username) as about
from reports r
left join posts p on p.id = r.post_id
left join profiles po on po.id = p.owner_id
left join comments c on c.id = r.comment_id
left join profiles ca on ca.id = c.author_id
left join profiles pr on pr.id = r.profile_id
order by r.created_at desc;
```

Delete a post or comment by its id in the Table Editor. To close an account,
delete the user under Authentication > Users, which removes everything they
posted.

## Feedback

**Send feedback** in the app's Settings and the form on d-plane.com save to the
`feedback` table (`migrations/20261228000000_feedback.sql`). Nobody needs an
account. Nothing notifies you, so check regularly:

```sql
select id, created_at, kind, message, email, source, app_version, ios_version
from feedback where not done order by created_at desc;
```

To turn one into a GitHub issue, copy its message and versions into a
[new issue](https://github.com/danfinkel/golf/issues/new/choose). Issues are
public, so leave out the email and anything personal. Then record it:

```sql
update feedback set done = true, github_issue = 'https://github.com/danfinkel/golf/issues/123' where id = 1;
```

Delete a message with `delete from feedback where id = 1;`, for example when
someone asks you to.

**Limits.** One network address can send 5 messages an hour, and everyone
together 200 a day. Change the numbers in `send_feedback`. For this the server
keeps a salted hash of each sender's address in `feedback_senders`, apart from
the messages, and deletes hashes over a day old whenever a new message comes in.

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

### Password reset emails

**Forgot password?** on the Feed's sign-in emails a code, which the golfer
types into the app with a new password. It needs no website or redirect link.
It does need two dashboard changes, because Supabase's built-in email
[only sends to your own team, twice an hour](https://supabase.com/docs/guides/auth/auth-smtp),
and its standard email has a link instead of the code.

1. **Get an email sender.** Any SMTP service works. [Brevo](https://www.brevo.com/free-smtp-server)
   has a free plan and lets you start without owning a domain, though it then
   [sends from a substitute address](https://help.brevo.com/hc/de/articles/14925263522578)
   that is likelier to land in spam. Resend and others need a domain. Verify
   your sender address there and create an SMTP key.
2. **Connect it.** In Supabase, open Authentication > Emails > **SMTP
   Settings**, turn on custom SMTP, and enter the sender address, the name
   D-Plane, and the service's host, port, username and key. The key belongs
   only there, never in this repository.
3. **Put the code in the email.** In Authentication > Emails > Templates >
   **Reset password**, set the subject to `Your D-Plane code` and the body to:

   ```html
   <h2>Reset your Feed password</h2>
   <p>Enter this code in D-Plane, with your new password:</p>
   <p style="font-size: 28px; letter-spacing: 4px"><strong>{{ .Token }}</strong></p>
   <p>If you didn't ask for this, ignore this email. Your password hasn't changed.</p>
   ```

   Leave out `{{ .ConfirmationURL }}`: some mail services open links to scan
   them, which would use up the code.
4. **Check it.** Make a Feed account with an email that isn't on your Supabase
   team, sign out, and reset its password.

The code's length (6 to 10 digits; the app accepts any of these) and how long
it lasts are in Authentication > Sign In / Providers > Email. An hour or less
is sensible. Saving a new password signs the account out on other phones.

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

## Course overviews (Wikipedia and OpenStreetMap)

Each round page shows a short description of its course, written on the
phone from the scorecard (pars, lengths, stroke index) and saved once per
course. Below it, the app asks the `course-overview` Edge Function
(`functions/course-overview/index.ts`) for an overview of the course. The
first time anyone asks about a course, the function:

1. finds where it is on OpenStreetMap (Nominatim), when one golf course by
   that name stands out,
2. finds its Wikipedia article, when there is one,
3. asks Gemini (free tier, no web search) to write two or three sentences
   from those facts and the scorecard only,

and saves the result in `course_overviews`. Every later request for that
course, from anyone, is answered from the table, so the cost doesn't grow
with players. Only that first request counts against `AI_DAILY_QUESTIONS`
(as an `ai_usage` row with subject `course`). A course with no facts is
saved as "not found" and tried again after 7 days. With only an OpenStreetMap place, the overview is one plain sentence saying where the course is, written without the model. The answer links its
Wikipedia article (CC BY-SA) and OpenStreetMap place (ODbL), and the app
shows those links.

To start over for a course: `delete from course_overviews where course_key = 'pine hills golf club';`
**Wikipedia rate limits.** Wikipedia answers anonymous requests from cloud servers (Supabase's included) with HTTP 429 after very few calls, so without a token most lookups get only the OpenStreetMap sentence. To lift that, create an owner-only OAuth 2 consumer at https://meta.wikimedia.org/wiki/Special:OAuthConsumerRegistration/propose/oauth2 (tick "This consumer is for use only by" you, grant "Basic rights"), copy its access token, and store it: `supabase secrets set WIKIMEDIA_API_TOKEN=...`. The function sends it as a Bearer token.

To clear every "not found": `delete from course_overviews where overview is null;`

Each lookup logs what it found, e.g. `{"place":"Deal, New Jersey, United States","article":"none"}`, or the error from OpenStreetMap or Wikipedia. A lookup that errored isn't saved.

Set up, after "Ask the coach" above (it uses the same `GEMINI_API_KEY`):

1. Apply `migrations/20261220010000_ai_usage_course.sql` and
   `migrations/20261220020000_course_overviews.sql`.
2. Deploy: `supabase functions deploy course-overview --no-verify-jwt`.

To see usage: `select user_id, model, count(*) from ai_usage
where created_at > now() - interval '1 day' group by 1, 2;`

## Course shapes (OpenStreetMap hole maps)

A hole's map in the app draws the course's real greens, fairways, tees,
bunkers and water under the shot traces when OpenStreetMap has them. The app
asks the `course-shapes` Edge Function (`functions/course-shapes/`) once
per course, as soon as a round page opens. The first time anyone asks about
a course, the function:

1. finds golf courses by that name on OpenStreetMap (Nominatim, trying the
   name with "C.C." and "G.C." spelled out, then the club before a
   " - Course" suffix, then golf courses at a place with that name),
2. fetches each one's holes and shapes (Overpass; the OSM API's map call
   when Overpass doesn't answer),
3. keeps the course whose mapped holes match the scorecard's hole numbers
   and pars, with lengths that run a steady ratio to the ones played (holes
   are often mapped from the back tees), so a course that only shares a
   name is never used,

and saves the result in `course_shapes`. Every later request for that
course, from anyone, is answered from the table. A course with nothing
mapped is saved as "none" and tried again after 14 days; mapped courses are
refreshed after 180 days. No AI is involved and nothing counts against
`AI_DAILY_QUESTIONS`. The data is ODbL; the app credits "© OpenStreetMap
contributors" under the map with a link to the course.

If OpenStreetMap doesn't answer, nothing is saved and the phone tries again
on the next launch. The phone never shows a spinner or an error for this:
without shapes it draws its usual generic hole.

To start over for a course: `delete from course_shapes where course_key = 'aronimink golf club';`
If a course is mapped badly or not at all, it can be fixed on
openstreetmap.org (each hole needs a `golf=hole` line with `ref` and `par`);
delete its row here to pick the change up straight away.

Set up:

1. Apply `migrations/20261220030000_course_shapes.sql`.
2. Deploy: `supabase functions deploy course-shapes --no-verify-jwt`.

Tests for the parsing and matching: `deno test supabase/functions/course-shapes/shapes_test.ts`.

## Compete notifications

After someone dares friends, or puts in a round against a friend's, the app
calls the `challenge-push` Edge Function (`functions/challenge-push/`) with
the challenge's id. `claim_challenge_pushes` in the database decides who hears
and what it says, once each, and the function sends it through Apple. The
"2 days left" reminder is set by the phone itself.

To set it up:

1. In [Identifiers](https://developer.apple.com/account/resources/identifiers/list),
   open `com.danfinkel.golfdash`, turn on **Push Notifications** and save. Do
   this before building: signing fails without it.
2. In [Keys](https://developer.apple.com/account/resources/authkeys/list), add
   a key with **Apple Push Notifications service (APNs)** turned on, for both
   sandbox and production. Download its `.p8` file (Apple lets you only once)
   and note the Key ID. Your Team ID is under
   [Membership](https://developer.apple.com/account#MembershipDetailsCard).
3. Run `migrations/20270102000000_challenge_push.sql`.
4. In Supabase, under Edge Functions > Secrets, add `APNS_KEY_ID`,
   `APNS_TEAM_ID` and `APNS_PRIVATE_KEY` (the whole text of the `.p8` file).
   The key belongs only there, never in this repository.
5. Deploy: `supabase functions deploy challenge-push --no-verify-jwt`. The
   function checks the user's session token itself.

Until then everything else in Compete works, without notifications. The
function's log says how many were sent, and why Apple refused any.

Tests for signing and sending: `deno test supabase/functions/challenge-push/`.
