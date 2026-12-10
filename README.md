# Trackmania

A personal iPhone app that signs in to TrackMan and shows dashboards of your
golf data, in five tabs along the bottom, one per question:

- **Home** (what just happened, what's next): swings, handicap, streak and
  rounds for the month, a month calendar of TrackMan days (tap a day for its
  rounds, sessions and per-club averages), your latest session and latest
  round, and a **Focus next** card: the part of the game costing the most
  strokes in your last 5 rounds, with a ready-made routine that trains it.
- **Practice** (how did my session go): Routines, Clubs and Analyze on top,
  then every practice session by month, newest first. A session's page has
  its strike spread, its shots, "Grade against a routine" and Ask the coach.
  **Clubs** is club gapping (median carry and the middle half of shots per
  club, gaps flagged as overlapping, tight or wide); tap any club, driver
  included, for its carry, speeds, launch, spin, carry trend and dispersion.
  **Analyze** is the deep dive.
- **Rounds** (how did my round go): every finished round by month; tap one
  for its summary, scorecard, strokes gained, holes and shots.
- **Progress** (am I improving): handicap, "Where you lose strokes" (strokes
  gained by driving, approach, short game and putting against an
  approximate tour baseline, with proximity, putting by length, scrambling
  and par-type scoring), trends, driving on the course, and practice vs
  course.
- **Feed**: friends' posts and yours.

Settings (TrackMan, the feed account, auto-share, the coach, theme and data)
is the button at the top right of every tab. One time frame (Last 5, 1M,
3M, 6M, 1Y, All) is shared by every page that filters by time; practice
pages leave out Last 5. Every page pulls down to refresh.

The deep dive's preset studies (path, speed, strike, shape) are
computed in code. On iOS 26 with Apple Intelligence, the on-device model
writes a coach's read of each study and answers typed questions by calling
the same analysis functions as tools (`GolfDash/AI`); it never makes up a
number. Elsewhere the deep dive works without it.

**Practice routines** (also on Home) grade a session against a plan. A
drill is a club, a number of balls and one to three targets measured by
TrackMan (carry 150 ±5 yd, face to path within ±2°, club speed at least
100 mph); a shot hits when it meets all of them. A routine is an ordered
list of drills, built from scratch or from the ready-made drills and
routines. Attach a synced practice session and the app matches its shots to
the drills in order by club, treating extra shots before a drill as
warm-up; any shot can be moved to another drill or left out. Each run shows
every drill's hit rate and misses (short or long, left or right), an overall
score (the average of the drills' hit rates), the score over time, and a
short coach's note written on device. The grading lives in
`TrackManKit/Practice`; routines and runs are stored on the phone and are
kept when the TrackMan cache is cleared.

Only finished rounds count anywhere: completed in
TrackMan, or a full 9 or 18 holes.

Data is cached on the phone (SwiftData) and refreshed incrementally. Practice
shots are downloaded once per session, so the first sync after installing
takes longer. TrackMan data never goes to a server of ours, except the
summaries you choose to share on the feed or send to the coach (below).

**Ask the coach.** A round's page and a practice session's page have an
"Ask the coach" card. It opens a short chat about that round or session.
The app builds a text summary (the round's stats, scorecard and strokes
gained, or the session's per-club averages and spread) next to the same
numbers from your recent rounds or the last 90 days of practice, so answers
compare with your own norm. Settings (or the chat) picks who answers, both
free:

- **On this iPhone** (default): Apple Intelligence on iOS 26, with a shorter
  summary to fit its small context window. Nothing leaves the phone.
- **Google Gemini**: the free tier, through the `ask-coach` Supabase Edge
  Function, which holds the Gemini key and caps questions per person per
  day. Needs the Feed tab's sign-in. Google may use free-tier prompts to
  improve its products. Setup is in `supabase/README.md`.

The project, target and bundle id keep the working name `GolfDash`, so an
installed copy updates in place and stays signed in. The home-screen name,
icon and theme are Trackmania: the icon source is
`design/app-icon.svg`, the colors are in `GolfDash/Assets.xcassets` (light
and dark), and `GolfDash/Theme.swift` holds the fonts and the welcome-screen
mark. The landing page is `site/index.html`.

## Run it

Requirements: a Mac with Xcode 15.3 or later, and an iPhone on iOS 17+.

```sh
brew install xcodegen        # once
xcodegen generate            # creates GolfDash.xcodeproj from project.yml
open GolfDash.xcodeproj
```

In Xcode, select the **GolfDash** target, open **Signing & Capabilities**,
and pick your Personal Team. If Xcode says the bundle id is taken, change
`PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` and regenerate. With free signing
the app must be reinstalled from Xcode every 7 days.

Run the logic tests without a simulator:

```sh
cd Packages/TrackManKit && swift test
```

## How sign-in works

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

## Layout

| Path | What |
| --- | --- |
| `Packages/TrackManKit` | Portal session and token renewal, Keychain, GraphQL client and queries, metrics. Unit tested. |
| `GolfDash/Auth` | Session state and the TrackMan login sheet |
| `GolfDash/Store` | SwiftData models and sync |
| `GolfDash/Views` | Tab bar, Home, Driver, Rounds, Bag, detail screens, settings |
| `GolfDash/AI` | Apple Intelligence write-ups and questions (Foundation Models, iOS 26) |
| `tools/find_handicap_field.py` | Lists TrackMan schema fields that look like a handicap |

Never commit a TrackMan token; `.gitignore` excludes the POC's `token` file.
