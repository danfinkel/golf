# Testing changes before TestFlight

Code for this app is often written without a Mac, so nothing on a phone
proves a change compiles or works until it reaches TestFlight. This
process catches that on the pull request instead.

## What runs on every pull request

| Check | Where | What it proves |
| --- | --- | --- |
| **Database migration and RLS tests** (`checks.yml`) | GitHub, Linux | Migrations apply; row-level security holds |
| **iOS build and acceptance tests** (`mac-checks.yml`) | GitHub, macOS | TrackManKit's unit tests pass, the app compiles for iOS, data saved by an older version still opens (`GolfDashTests`), and a fresh install can be walked through on a simulator without crashing |
| **Strokes gained harness** (`strokes-gained.yml`) | GitHub, macOS | "Where you lose strokes" gives the right answer in every distance bin. Only runs when TrackManKit changes |
| **Post screenshots on the PR** (`mac-checks.yml`) | GitHub, Linux | Posts one comment on the PR with a screenshot of every step, updated on each push |

The acceptance test (`GolfDashUITests/AcceptanceTests.swift`) does what a
tester would do on a new phone: welcome screen, **Try with sample data**,
each of the five tabs, the first round and Settings. A second one
(`testBringYourOwnFiles`) starts with **I have files** and imports the
app's example CSVs, and `testGarminFile` imports a made-up Garmin Golf
export the same way. A third checks that the Feed turns away a child, and a
fourth (`testFeedLeaderboard`) opens the feed on made-up friends
(`-sampleFeed YES`, debug builds only), since CI can't sign in. A fifth
(`testFeedPasswordReset`) resets a password there, starting signed out with
`-sampleFeedSignedOut YES`; it sends no email. `testCompete` answers a
challenge, watches a result, settles a doubtful round and challenges a friend
on the same made-up feed. `testStartFreshWithATypedRound` types in a round. `testAddMineFromSampleData`
replaces sample data with imported files, and `testFirstTrackManSync` shows a
first sync with `-sampleFirstSync` (debug builds only). `testCopyShotPrompt` copies a
practice shot and a course shot as AI prompts. `testSendFeedback` fills in the
feedback form with `-sampleFeedback YES` (debug builds only), which sends nothing. A crash, a missing
tab or a screen that never appears fails the check. It uses the app's
sample data, so it needs no TrackMan account and no secrets.

The screenshots are the "look at it" part of acceptance: open the PR,
scroll to the **Acceptance screenshots** comment and check the change looks
right. Images live on the `ci-screenshots` branch (CI writes it; it's safe
to delete).

`AppStoreScreenshots` is skipped here. It only runs in the **App Store
screenshots** workflow; see
[App Store screenshots](#app-store-screenshots).

## Order of operations

1. A PR is opened. Both workflows start automatically.
2. If **iOS build and acceptance tests** fails, the run's **Show compile
   errors** step lists the errors, and the failing run uploads the build log
   and test results as artifacts. Whoever wrote the PR fixes it and pushes.
   If the app froze ("Timed out while evaluating UI query"), **Show slow
   steps, and what the app was doing** has the slow steps and stack samples.
3. When it's green, look at the screenshots comment.
4. Merge. Xcode Cloud ships `main` to TestFlight, for checking on the phone
   with real TrackMan data.

## Adding to the acceptance test

Add steps to `testSampleDataTour`, or a new `test...` method, in
`GolfDashUITests/AcceptanceTests.swift`. Call `snapshot("Name")` wherever a
screenshot helps. Find elements by what the user sees (button titles, tab
names, `accessibilityLabel`); add an `accessibilityIdentifier` in the view
only when there's no stable label. New screens should get a step here in the
same PR that adds them.

Locally: `xcodegen generate`, open the project and press ⌘U with an iPhone
simulator selected. Or from Terminal:

```sh
xcodebuild test -project GolfDash.xcodeproj -scheme GolfDash \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO
```

## Strokes gained harness

`StrokesHarnessTests` checks "Where you lose strokes" on made-up rounds where
every stroke is known. `StrokesOracle` works out the answer separately, with
its own copy of the baseline tables and distance bins, and the two must agree
on shots and strokes in all 17 bins of the "By distance" card:

- one shot from both ends and the middle of each bin, from every lie, against
  all 7 baselines, in each way TrackMan can report a hole;
- a planted leak: 12 duffed shots from one bin must cost exactly 12 strokes
  there and nothing anywhere else;
- random rounds with duffs, chip-ins, water and unlisted drops.

If you mean to change a baseline or a bin, change it in the app and in
`StrokesOracle`.

Those rounds are played straight at the pin. A second set misses sideways, like
real golf. With TrackMan's shot positions the app must match it exactly. When a
hole has no positions, or they don't fit the shots, the app only knows how far
each ball went and estimates the rest; `testSidewaysMissesStayClose` limits that
error, and the second table on the run's page shows its size.

To run it by hand: Actions > **Strokes gained** > **Run workflow**, with a seed
and a number of holes. The results table is on the run's summary page. On a
Mac: `cd Packages/TrackManKit && swift test --filter StrokesHarness`.

## App Store screenshots

iPhone only, 1 to 10 per size, with no transparency. The **App Store
screenshots** workflow makes them from sample data, in both sizes that current
iPhones use (1320 x 2868 and 1206 x 2622). Apple scales them for older phones.
It puts them in
[`app-store/` on the `ci-screenshots` branch](https://github.com/danfinkel/golf/tree/ci-screenshots/app-store).
Upload them in number order: search results show the first three.

To redo them after the app changes, run the workflow from the Actions tab. The
screens are picked in `GolfDashUITests/AppStoreScreenshots.swift`; the captions
and order are in `scripts/app-store/compose.py`.

Strokes gained, shot patterns and hole maps need shot tracking, which imported CSVs don't
have, so their captions say so. Ask the coach is left out because it doesn't
run on a simulator.

## macOS runners

A test that fails in the Mac job runs once more, and the job passes if it
passes then: on a busy runner the simulator sometimes can't start or stop the
app. The log shows both results, so a test that often needs its second try is
still worth looking into.

GitHub's arm64 macOS pool often left jobs unassigned in December 2026, so
the Mac job runs on the Intel pool (`macos-26-intel`). If that pool gets
slow too, set the repository variable `MAC_RUNNER` (Settings > Secrets and
variables > Actions > Variables) to another label, such as `macos-26`, with
no code change. A run whose job was never picked up can be re-run from the
Actions tab.

If GitHub's runners stay unreliable, Xcode Cloud can run the same tests on
Apple's machines: add a workflow that starts on **Pull Request Changes**
with a **Test** action on the **GolfDash** scheme and an iOS simulator
destination. It reports a check on the PR, but its logs live in App Store
Connect, and every run spends the 25 monthly compute hours that TestFlight
builds also use.

## One-time setup (repository settings)

1. **Make `main` the default branch.** Settings > General > Default branch.
   A workflow's **Run workflow** button only appears for workflows on the
   default branch, and new PRs target it.
2. **Require the checks before merging.** Settings > Rules > Rulesets >
   New branch ruleset: target `main`, turn on **Require status checks to
   pass**, and add `iOS build and acceptance tests` and `Database migration
   and RLS tests`. Leave yourself in the bypass list so a stuck runner never
   blocks a merge for good.
