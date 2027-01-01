# D-Plane

A personal iPhone app that turns your golf data into dashboards. Import your
own CSV files, or sync with a TrackMan account if you have one. It answers
four questions: how did today go, what should I practice,
am I improving, and how far does each club go. An AI coach explains any
round or session, and a small social feed lets friends follow along.

<p>
  <img src="docs/screenshots/01-home.png" width="200" alt="Your golf, at a glance: the Home tab">
  <img src="docs/screenshots/02-progress.png" width="200" alt="See where you lose strokes: the Progress tab">
  <img src="docs/screenshots/03-import.png" width="200" alt="Bring your own data: importing CSV files">
  <img src="docs/screenshots/04-round.png" width="200" alt="Every round, broken down: a round page">
  <img src="docs/screenshots/05-clubs.png" width="200" alt="Know how far each club goes: the Clubs page">
  <img src="docs/screenshots/06-strikes.png" width="200" alt="Find the center of the face: a session's strike spread">
  <img src="docs/screenshots/07-hole-map.png" width="200" alt="Replay every hole: a hole's shot map">
  <img src="docs/screenshots/08-leaderboard.png" width="200" alt="Play against your friends: the weekly leaderboard">
</p>

It is a personal project and is not affiliated with TrackMan.

## Contents

- [Try it without TrackMan](#try-it-without-trackman)
- [Bring your own data](#bring-your-own-data)
- [The app, tab by tab](#the-app-tab-by-tab)
- [Ask the coach](#ask-the-coach)
- [How strokes gained works](#how-strokes-gained-works)
- [Practice routines](#practice-routines)
- [Architecture](#architecture)
- [Data and privacy](#data-and-privacy)
- [Set up and build](#set-up-and-build)
- [Repository layout](#repository-layout)
- [Contributing and license](#contributing-and-license)

## Try it without TrackMan

The welcome screen's **Try with sample data** opens the app on about four
months of made-up rounds, practice sessions and handicap updates for a
mid-handicap golfer (`Packages/TrackManKit/Sources/TrackManKit/Demo`). Every
page works as it does with real data. A banner says the golf is made
up, and its **Add mine** replaces it with your own. **Leave sample data** in
Settings goes back to the first screen. App Review uses this too.

## Bring your own data

TrackMan is optional. On the first screen, **I have files** imports CSV
files instead: practice shots (launch monitor exports are matched by their
column names), rounds, holes and handicap history. Settings > **Data source** switches
between syncing and your own files at any time and keeps what's already on
the phone. The columns, units and rules are in
[docs/csv-import.md](docs/csv-import.md). Files are read on the phone and
never uploaded.

No files either? **I'm starting fresh** on the first screen, or **+** on the
Rounds tab, types in a round: a date and a score are enough. Typed rounds can
be edited and deleted, and syncing or removing imported files keeps them.

## The app, tab by tab

Five tabs, one per question. The person icon at the top right of every tab
opens **Settings**. Wherever rounds and practice sessions are listed, a
green flag marks a round and a blue target a practice session. One time frame (Last 5, 1M, 3M, 6M, 1Y, All) is shared
by every page that filters by time, so a choice made on one page holds on
all of them; practice pages leave out Last 5. Every page pulls down to
refresh from TrackMan.

### Home: what just happened, what's next

- **Month tiles**: swings and practice days, TrackMan handicap, current
  streak (days in a row with a session or round), and rounds played. Tiles
  with a chevron open a page: swings opens practice volume by month and day,
  handicap opens its history.
- **Calendar**: practice days shaded by swing count, round days ringed in
  yellow. Tap a day for its rounds, sessions and per-club averages, or
  Analyze that day's sessions.
- **Latest session** and **Latest round** cards, one tap to each.
- **Focus next**: the part of the game costing the most strokes over your
  last 5 rounds, how many per 18, and a ready-made routine that trains it
  (putting has none, since TrackMan doesn't measure it on the range).

### Rounds: how did my round go

Scoring averages, then every finished round by month (a round counts when
TrackMan marks it complete or when you play a full 9 or 18), each with the
total yardage of the holes played. A round's page has the score and course
handicap, putts, fairways, greens and drive
distance, the scoring mix, the scorecard, Ask the coach, strokes gained for
that round, the strike spread when TrackMan recorded strikes, and every
hole. A hole shows a map of its shots, and each shot opens its ball flight
and club delivery. Share puts a round on the feed.

A hole's map switches between **Your shots** and **Shot pattern**, which lays
a club's practice shots over the hole, off the tee or from where you played
your approach. It shows how often they'd find the fairway or green, how often
mapped water or sand, and the aim that does best, once it beats aiming
straight by 5 percentage points. Patterns use full swings from the last 90
days (or the latest 20 when there are fewer) and need at least 20. A hole
whose fairway or green isn't on OpenStreetMap shows the pattern without
percentages. The math is `ShotPattern.swift` in TrackManKit.

Star a round from its page, or swipe right on it in the list, then switch the
list from All to **Starred**. Practice sessions work the same way. Stars are
private, and a full resync or signing in again keeps them.

### Practice: how did my session go

- **Next range session**: the routine you're working on, its drill count
  and last score. Start opens its drills in order and grades a session
  against it; Switch routine picks another, or a ready-made one (see
  [Practice routines](#practice-routines)). It defaults to the routine you
  graded last.
- **My yardages**: median carry for every club, longest first. Tap it for
  club gapping from practice: median carry and the middle half
  of shots per club, gaps flagged as overlapping, tight, good or wide, and
  the least consistent club. Tap any club, driver included, for its carry,
  ball and club speed, smash, launch, spin, carry trend and dispersion.
  The driver's page links to range vs course.
- **Compare**, beside the sessions: the deep dive. Pick sessions, then a study (path, speed,
  strike, shape) for one club or all of them. Numbers and charts are
  computed in code; on iOS 26 with Apple Intelligence a coach writes a read
  of each study and answers typed questions by calling the same analysis
  functions as tools, so it never makes up a number.
- **Every session**, newest first and grouped by month, with the routine
  graded from it and its score. A session's page shows the strike spread on the face, a routine
  grade (or "Grade against a routine"), Ask the coach, and every shot; tap
  a shot to replay its ball flight from behind, the side or above.

### Progress: am I improving

All under the one time frame:

- **Handicap**: the current TrackMan handicap and how far it moved; tap for
  its history, recent updates and course handicap by round. A round marked
  **Counted** is one the current handicap is averaged from (TrackMan uses the
  best 8 of the latest 20); every rated round shows its score differential.
- **Where you lose strokes**: strokes gained by driving, approach, short
  game, putting and penalties (see
  [How strokes gained works](#how-strokes-gained-works)). Tap for approach
  proximity, putting by first-putt length, scrambling, 3-putts and scoring
  by par.
- **Trends**: score, fairways, greens and putts round by round, early
  rounds against recent ones, and what's moving your handicap.
- **Personal records**: all time, whatever the time frame. Best 18 and 9
  hole rounds, most birdies, fewest putts, most greens, lowest handicap,
  longest drives on the course and in practice, and highest club and ball
  speed, each with when it was set and what it beat. Tap one for the round or
  shot that set it.
- **Driving**: average drive per round with a 5-round rolling average,
  longest drive, fairways hit and where tee shots finish (left, fairway,
  right).
- **Practice and scoring**: range driver against driver tee shots on the
  course, and monthly swings against scoring and handicap change.

### Feed: friends

Sign in with email and password (or Google once it is set up), with
**Forgot password?** emailing a code to set a new one. Pick a username and follow friends. Share a round or session from its page, or
turn on auto-share in Settings. Posts carry a summary card (score and holes
for a round, carries by club for a session), with kudos and comments.
The feed shows only posts from golfers you follow, not your own; a
shared round or session's Share sheet can remove its post. You can approve
followers, choose who sees each post, block and report.

**Leaderboard**, at the top of the feed, ranks your best round of the past
7 days against those of golfers you follow, by gross or net score. Nine and
eighteen hole rounds have separate boards. Friends appear with rounds they've
shared; yours come from your phone, shared or not. Net needs each golfer to
turn on **Share your net score** (off by default), which adds the net score
and course handicap to their shared rounds.

**Compete** turns a finished round into a target. Tap **Challenge friends to
beat it** on a round, or **Take it on** under a friend's. Friends get a number
to shoot and a deadline, and their first round over the same holes counts: the
phone finds it after a sync (`ChallengeMatcher`) and asks only when the course
name, the nine or the day is in doubt. The result plays back hole by hole.
Three notifications, asked for after your first challenge: a friend dares you,
a friend has played against your round, and two days left to play yours.

### Settings

**Send feedback**, a short form for problems and ideas;
TrackMan account and sign out; the data source (TrackMan sync or your own
CSV files, with import and removal); the feed account (privacy, blocked golfers,
sign out, delete); auto-share for new rounds and sessions; which coach
answers; the strokes gained baseline (tour pro, scratch, or a 5 to 25
handicap) and whether strokes gained pages show strokes or handicaps; five themes (Fairway, Clubhouse, Coastal, Desert, Night Range),
each with its own colors and type and following light or dark mode; last
sync and a full resync; and **Export your data**, which saves rounds, holes,
shots, handicap and practice routines as files
([docs/data-export.md](docs/data-export.md)).

## Ask the coach

Round and session pages have an **Ask the coach** card that opens a short
chat (up to seven questions). The app writes a plain-text summary of that
round (stats, scorecard, strokes gained) or session (per-club averages,
strike and spread), next to the same numbers from your recent rounds or the
last 90 days of practice, so answers compare with your own norm. It
suggests a few questions to start.

The coach runs on the iPhone with Apple Intelligence. Phones that can't run it
don't show the card; if Apple Intelligence is only turned off or still
downloading, the chat says so.

A question starts from a short summary of that round or session. When it needs
more, the model looks it up with read-only tools: rounds by course or date, a
round's holes, strokes gained by distance, and practice numbers by club. The app
computes every number (`CoachLookups` in TrackManKit); the model picks what to
look up and explains it. A line under the answer says what it looked up. Gemini
gets the summary only.

Google Gemini is a second coach, **off** in the app today
(`GEMINI_ENABLED = NO` in `Config/Social.xcconfig`) because Google's terms
require users to be 18 or over. Course overviews from Wikipedia use Gemini, so
they're off too. With it on, players pick who answers in Settings or at the
top of the chat. The first time Gemini is picked, a sheet says what is sent, to whom, and
that Google may use it, and nothing goes to Gemini until the player allows
it (App Store guideline 5.1.2(i)). Settings can withdraw it.

| Coach | Where it runs | Notes |
| --- | --- | --- |
| **On this iPhone** (default) | Apple Intelligence, iOS 26 | Nothing leaves the phone. A shorter summary, to fit the on-device model's context. |
| **Google Gemini** | `ask-coach` Supabase Edge Function | Needs the Feed sign-in. The function holds the Gemini key, caps questions per person per day, and falls back across free-tier models when one is busy. Google may use free-tier prompts to improve its products. |

The summaries hold golf numbers only, no names or TrackMan ids.

### Copy a shot for another AI

Every shot's page has **Copy as an AI prompt**, on any iPhone. It writes the
shot's numbers next to your usual ones with that club (practice shots from the
90 days before), opens with one of three questions (Explain it, What to
practice, Your question), and lets you edit all of it before you copy or share
it. The app sends nothing itself, and the text has no name, date or course.
The text is `ShotPrompt` in TrackManKit. To offer prompts on another page, such
as a round, give `PromptSubject` a case that returns a `PromptDraft` with its
own questions and data; the button and editor are shared.

## How strokes gained works

Strokes gained compares every shot with how many strokes a tour pro would
expect to need from the same spot. If a pro needs 3.0 strokes from 160
yards in the fairway and 1.9 from 20 feet on the green, a shot between
those two gains 3.0 − 1.9 − 1 = 0.1 strokes. Add up every shot and you see
where strokes go.

- **Baseline**: approximate PGA Tour expected strokes to hole out by lie
  (tee, fairway, rough, sand, recovery, green) and distance, after Mark
  Broadie's published tables. Settings can switch it to a scratch golfer or
  a 5, 10, 15, 20 or 25 handicap. Those add strokes to the tour tables by
  lie and distance in proportion to handicap, shaped after Broadie's tour
  vs 90-shooter comparisons and sized so a typical 6,800 yard course costs
  about one stroke per handicap point over a plus 3 tour pro. They are
  approximate, so the useful read is which part of the game loses the
  most, not the size of the number. Against a tour pro bars are usually
  negative; the longest one is the biggest leak.
- **Handicap view**: every strokes gained card has a Strokes gained /
  Handicap toggle (one choice for the whole app). Handicap shows the
  handicap each part of the game plays to: the handicap whose typical
  golfer would gain nothing against you there. Strokes gained is linear in
  the baseline's handicap, so this is solved exactly from two baselines.
  Penalties read against typical penalty strokes per round for each
  handicap. It doesn't depend on the baseline picked in Settings.
- **Categories**: driving is tee shots on par 4s and 5s; approach is every
  shot from over 50 yards, including par 3 tee shots; short game is off the
  green inside 50 yards; putting is every stroke on the green. Penalty
  strokes (water, out of bounds, unplayable, or a drop TrackMan didn't list
  when the tracked shots come up one short of the score) get their own bar,
  so the categories plus penalties add up to the total.
- **Following each hole**: TrackMan's lie names are read loosely
  ("LIGHT_ROUGH", "Greenside bunker"). Distance to the pin may be reported
  where a shot finished or where it started; the app checks both readings
  against how far each ball went and keeps the one that agrees. Rounds with
  GPS tracking but no pin distances are worked back from the cup using each
  shot's ground distance. A hole is left out, with the reason shown, when
  it can't be followed tee to cup: no shots, a missing distance, shots that
  don't add up to the score, or a putt that would start over 120 feet out.
- **Per 18**: totals are scaled to 18 holes once there are enough holes;
  a single round or fewer than 18 holes shows totals instead.

`tools/export_round_shots.py` saves your latest rounds shot by shot, with
only the fields strokes gained reads, so a strange number can be traced.

## Practice routines

A **drill** is a club, a number of balls and one to three targets measured
by TrackMan (carry 150 ±5 yd, face to path within ±2°, club speed at least
100 mph); a shot hits when it meets all of them. A **routine** is an ordered
list of drills, built from scratch or from ready-made ones (Wedge ladder,
Full bag check, Ball striking).

Grade a session from its page ("Grade against a routine") or from the
routine ("Grade a session"). The app matches the session's shots to the
drills in order by club, treating extra shots before a drill as warm-up;
any shot can be moved to another drill or left out. A run shows every
drill's hit rate and misses (short or long, left or right), an overall
score (the average of the drills' hit rates), the score over time, and a
short coach's note written on device. Routines and runs are stored on the
phone and survive clearing the TrackMan cache.

## Rounds, practice and target practice

TrackMan saves each course round a second time as a "Simulator" session with
the same shots. After every sync, a simulator session with at least half its
carries in a round from within a day is tied to that round and left out of
practice (`RoundCopies`, `SessionSorting`). Swing counts still include the
round's own shots, without putts; practice days and yardages don't. A session graded against a
routine is left alone, because its grade needs the shots.

The remaining simulator sessions are labeled **Target practice**. TrackMan
doesn't say which practice mode was used, so this is an assumption, and the
session's page can change it. It doesn't save the pin distance either: under
**Misses by distance**, enter one for each block of shots (a new block starts
when the club changes, and blocks can be split or joined). Each distance then
shows the typical miss, short or long, left or right, and the share finishing
within 10 yards, assuming the pin was straight ahead. The distances are
stored on the phone and survive clearing the TrackMan cache.

## Architecture

```mermaid
flowchart LR
  subgraph Phone["iPhone app (SwiftUI, iOS 17+)"]
    Views["Views: five tabs"] --> Store["SwiftData cache"]
    Sync["SyncService"] --> Store
    CSV["Your CSV files"] --> Sync
    Kit["TrackManKit: portal session, GraphQL, metrics, strokes gained, grading"]
    Sync --> Kit
    Views --> Kit
    AI["On-device coach (Foundation Models, iOS 26)"]
    Views --> AI
  end
  Kit -- "bearer token, GraphQL" --> TM["TrackMan portal and API"]
  Views -- "post summaries, follows, kudos" --> SB[("Supabase: Postgres + RLS, auth, storage")]
  Views -- "coach question" --> EF["ask-coach Edge Function"]
  EF --> Gemini["Google Gemini (free tier)"]
  EF --> SB
```

- **TrackManKit** (`Packages/TrackManKit`) is a Swift package with no UI:
  the portal session and token renewal, Keychain storage, the GraphQL
  client and queries, and every calculation (metrics, bag gapping, strokes
  gained, round trends, strike spread, ball flight, deep dive studies,
  routine grading, coach summaries, feed post summaries). It is unit tested
  and runs on macOS without a simulator.
- **The app** (`GolfDash/`) is SwiftUI over SwiftData. `SyncService` pulls
  new rounds, sessions, shots and handicap history incrementally (a
  session's shots are downloaded once), so the first sync after installing
  takes longest. Pages read the cache with `@Query` and compute their
  numbers through TrackManKit.
- **Supabase** (`supabase/`) backs only the feed and the Gemini coach:
  Postgres with row-level security on every table, auth (Google, Apple,
  email in debug), an avatars bucket, and the `ask-coach` Edge Function
  (TypeScript, Deno).

### TrackMan sync
TrackMan has no public API, and its web portal signs in on its own server
(it holds the OAuth client secret), so the app cannot redeem a login code
itself. Instead it signs in through the portal, like a browser:

1. The login sheet loads `portal.trackmangolf.com` in a web view, which sends
   you to TrackMan's own login page. You type your credentials there.
2. Once the web view is back on the portal, the app reads the portal's
   `/api/account/me`, which returns the bearer token the portal itself uses
   (valid 7 days). The token is stored in the Keychain.
3. The app saves TrackMan's cookies (portal and login) in the Keychain and
   puts them back into the web view at launch, because session cookies do
   not survive iOS closing the app. When the token expires, the app calls
   `/api/account/me` again with those cookies for a fresh one, and keeps any
   cookie the portal renews.
4. If TrackMan ends the session anyway, the app reopens the login sheet. The
   saved login cookie usually signs you straight back in; if not, the
   TrackMan page accepts iPhone password AutoFill (the key above the
   keyboard). The app never sees or stores your password.

Only **Sign out** in Settings clears the token and the saved cookies.

This relies on undocumented portal behaviour that TrackMan could change. The
URLs live in `Packages/TrackManKit/Sources/TrackManKit/TrackManConfig.swift`.

## Data and privacy

TrackMan data is cached on the phone and never goes to a server of ours,
except the summaries you post on the feed and,
while you're signed in to the feed, course names with their hole pars and
lengths to look up maps. **Send feedback** in Settings sends only the message,
an optional email, and the app and iOS versions. Raw shots and TrackMan credentials never leave the device. The app
never sees your TrackMan password. **Sign out** in Settings clears the token
and cookies and deletes the cache; signing out of the feed leaves your
dashboards alone.

## Set up and build

### The app

Requirements: a Mac with Xcode 15.3 or later (Xcode 26 to build the
on-device coach), and an iPhone on iOS 17 or later. The on-device coach
needs iOS 26 with Apple Intelligence.

```sh
brew install xcodegen        # once
xcodegen generate            # creates GolfDash.xcodeproj from project.yml
open GolfDash.xcodeproj
```

Run `xcodegen generate` again whenever files are added, moved or removed:
the Xcode project is generated, not committed.

In Xcode, select the **GolfDash** target, open **Signing & Capabilities**
and pick your Personal Team. If Xcode says the bundle id is taken, change
`PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` and regenerate. With free
signing the app must be reinstalled from Xcode every 7 days. If your team
can't sign the Declared Age Range capability, remove the `entitlements` block
from `project.yml` for your own builds.

The feed and the Gemini coach read their settings from
`Config/Social.xcconfig`: `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`,
`GOOGLE_IOS_CLIENT_ID`, `GOOGLE_REVERSED_CLIENT_ID` and
`SIGN_IN_WITH_APPLE_ENABLED`. All of these are public by design. Without a
Supabase project the dashboards and the on-device coach still work; the
Feed tab says it isn't set up.

### Supabase (feed and Gemini coach)

Full steps are in [`supabase/README.md`](supabase/README.md). In short, with
the Supabase CLI linked to the project:

```sh
supabase db push                                  # applies supabase/migrations
supabase secrets set GEMINI_API_KEY=...           # free key from Google AI Studio
supabase functions deploy ask-coach --no-verify-jwt
```

Optional secrets: `GEMINI_MODELS` (models to try in order) and
`AI_DAILY_QUESTIONS` (questions per person per day, default 20). Then set
up Google sign-in (and Apple, once enrolled in the Apple Developer Program)
as `supabase/README.md` describes.

Secrets stay out of the repository: the Gemini key lives only as a Supabase
secret, the service-role key never goes in the app, and `.gitignore`
excludes TrackMan token files.

### On-device data

SwiftData's schema is versioned (`GolfDash/Store/AppSchema.swift`), frozen
at version 1. Routines, graded runs and stars exist only on the phone, so a model
change needs a new schema version and a migration stage; the file's
comment lists the steps. `GolfDash/PrivacyInfo.xcprivacy` declares the
data the Feed and the feedback form collect and the `UserDefaults` use.

### Tests and CI

```sh
cd Packages/TrackManKit && swift test     # logic tests, no simulator needed
```

`supabase/tests/rls_test.sql` checks the row-level security rules against a
plain Postgres. On every pull request GitHub Actions runs the database tests
(`.github/workflows/checks.yml`) and, on a macOS runner, TrackManKit's tests,
an iOS build and the acceptance tests in `GolfDashUITests`, which walk a fresh
install through every tab on sample data and post a screenshot of each step
on the PR (`.github/workflows/mac-checks.yml`). How to use and extend them:
[docs/testing.md](docs/testing.md).

Every merge to `main` is archived by Xcode Cloud and sent to the internal
TestFlight group. `ci_scripts/ci_post_clone.sh` generates the project there;
setup is in [docs/app-store/xcode-cloud.md](docs/app-store/xcode-cloud.md).

## Repository layout

| Path | What |
| --- | --- |
| `GolfDash/Views` | The five tabs and every page: `HomeView`, `PracticeTab`, `RoundViews`, `ProgressTab`, `Social/`, plus clubs, shots, strokes, trends, the deep dive, routines, settings and the shared time-frame picker |
| `GolfDash/Store` | SwiftData models and `SyncService` |
| `GolfDash/Auth` | Session state and the TrackMan login sheet |
| `GolfDash/AI` | The coach: on-device (Foundation Models) and Gemini |
| `GolfDash/Social` | Feed session, posts, follows, auto-share |
| `GolfDash/Theme.swift` | The five themes' colors and fonts |
| `Packages/TrackManKit` | Portal session, GraphQL, and all the golf math; unit tested |
| `supabase/` | Database migrations, RLS tests and the `ask-coach` function |
| `tools/` | Read-only Python scripts for exploring TrackMan's API and exporting round shots |
| `site/` | The promotion page, published to GitHub Pages ([how](site/README.md)) |
| `design/AppIcon.svg` | Icon source (also the in-app mark, `BrandMark` in the asset catalog) |
| `docs/screenshots` | The App Store screenshots shown above, made from the sample data |
| `GolfDashUITests` | Acceptance tests run on every PR, with screenshots |
| `scripts/ci` | Helpers for the Mac checks workflow |

The project, target and bundle id keep the working name `GolfDash`, so an
installed copy updates in place and stays signed in. The home-screen name,
icon and theme are D-Plane.

## Contributing and license

Bug reports and pull requests are welcome; start with
[CONTRIBUTING.md](CONTRIBUTING.md). Report security problems privately, as
[SECURITY.md](SECURITY.md) describes.

The code is under the [MIT License](LICENSE). Hole maps use data from
[OpenStreetMap](https://www.openstreetmap.org/copyright), which has its own
license (ODbL). TrackMan is a trademark of its owner.
