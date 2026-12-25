# Ship every merge to main to TestFlight (Xcode Cloud)

Every push to `main` (merging a PR counts) is archived by Xcode Cloud,
signed, uploaded to App Store Connect and handed to the internal TestFlight
group. Nothing runs on GitHub's macOS runners and no signing secrets live in
GitHub.

Why Xcode Cloud rather than GitHub Actions:

- It runs on Apple's machines, so it doesn't depend on GitHub's macOS
  runners, which kept going unassigned (see `.github/workflows/mac-checks.yml`).
- Signing is automatic: no certificates, profiles or App Store Connect API
  keys to export and store.
- It sets a new build number on every build, so uploads never collide.
- The Apple Developer Program includes 25 compute hours a month. One
  archive of this app should take roughly 10 to 15 minutes.

## What's in the repo

`ci_scripts/ci_post_clone.sh` runs after Xcode Cloud clones the repo. It:

1. Sets `DEVELOPMENT_TEAM` to the Xcode Cloud team (`CI_TEAM_ID`) on the
   build machine only.
2. Installs XcodeGen and generates `GolfDash.xcodeproj` (it isn't in git).
3. Resolves Swift packages, because Xcode Cloud won't resolve them itself.

The script must stay executable (`chmod +x`) and in a folder named
`ci_scripts` next to `project.yml`.

## One-time setup (about 10 minutes, on your Mac)

1. Pull `main`, run `xcodegen generate`, and open `GolfDash.xcodeproj`.
2. Open the Report navigator (⌘9), click **Cloud**, then **Get Started**.
   Pick the **GolfDash** product (the app), and confirm it's D-Plane
   (`com.danfinkel.golfdash`) in App Store Connect.
3. When asked, grant Xcode Cloud access to the `danfinkel/golf` GitHub repo.
   It installs a GitHub app on the repo; allow only that repo.
4. Edit the workflow Xcode proposes (or create one named **TestFlight**):
   - **General**: Project or workspace `GolfDash.xcodeproj`. Tick
     "Restrict editing" if you like.
   - **Environment**: Xcode version **Latest Release** (the app needs the
     iOS 26 SDK for FoundationModels). macOS: Latest.
   - **Start Conditions**: delete the default one and add **Branch
     Changes**, Source Branch **main**. Turn off "Auto-cancel builds" so a
     quick second merge doesn't cancel the first.
   - **Actions**: add **Archive**, platform iOS, scheme **GolfDash**,
     Deployment Preparation set to the option that includes the **App
     Store**. These builds go to TestFlight too. Builds made with
     **TestFlight (Internal Testing Only)** can't be submitted.
   - **Post-Actions**: add **TestFlight Internal Testing** and pick your
     internal tester group.
5. Save. Xcode offers to start a build. Start one on `main` to check it.

### Build numbers

Xcode Cloud numbers its builds 1, 2, 3, and App Store Connect uses that
number. If you already uploaded `0.1.0` by hand from Xcode, build `1`
would clash with it. Before the first build, in App Store Connect open
D-Plane > **Xcode Cloud** > **Settings** > **Build Number** and set the
next build number above the highest one you've uploaded (for example 100).

To ship a new version, bump `MARKETING_VERSION` in `project.yml`. Do this
right after a version is approved: App Store Connect refuses new builds of a
version that's already approved.

## Day to day

To check the pipeline end to end, merge any small PR (even a docs change)
and watch for a new build in Xcode > Report navigator > Cloud.


- Merge a PR into `main`. About 15 to 20 minutes later the build appears in
  TestFlight on your phone, after Apple's processing.
- Builds and logs: Xcode > Report navigator > Cloud, or App Store Connect >
  D-Plane > Xcode Cloud.
- A failed build emails you. The usual causes are a compile error on `main`
  or a package that failed to resolve (see the post-clone script log).
- To ship a specific commit by hand: Xcode Cloud > the TestFlight workflow >
  Start Build, and pick the branch.

## Later, if wanted

Pull requests are checked on GitHub before they reach `main`
([docs/testing.md](../testing.md)). If GitHub's macOS runners stay
unreliable, Xcode Cloud can run those tests instead: that guide says how.
