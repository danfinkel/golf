# TestFlight and App Store text

Copy these into App Store Connect.

## TestFlight: Test Information

**Beta App Description** (shown to testers, up to 4,000 characters)

> D-Plane turns your golf rounds and practice sessions into simple
> dashboards on your iPhone. Bring your own data: import CSV files of your
> shots, rounds or handicap. See how today went, what to practice next,
> whether you're improving, and how far each club really goes.
>
> - Home: swings this month, handicap, streak, and a practice calendar.
> - Practice: club gapping, every session with its strike spread, and
>   practice routines with targets to hit.
> - Rounds: every round with its scorecard, plus hole maps, your shot pattern
>   and strokes gained for rounds with shot tracking.
> - Progress: handicap history, where you lose strokes, and trends.
> - Feed: share rounds with friends (optional).
> - Ask the coach: an AI read of any round or session, on iPhones with Apple
>   Intelligence.
>
> No files handy? Tap "Try with sample data" to look around with made-up
> rounds. If you use TrackMan, you can also sync your own account.
>
> D-Plane is free, open source, and not affiliated with TrackMan.

**What to Test** (shown to testers with each build)

> Tap "I have files", "I use TrackMan" or "Try with sample data". Look through each
> tab and tap into a round, a session and a club. Tell me anything that
> looks wrong, confusing or slow, especially the first sync after signing
> in. Shake your phone or take a screenshot to send feedback from TestFlight.

**Feedback Email:** dan.finkel@gmail.com

**Marketing URL:** https://d-plane.com

**Privacy Policy URL:**
https://github.com/danfinkel/golf/blob/main/docs/privacy-policy.md

## Beta App Review Information

**Sign-in required:** Yes, for the Feed only. Enter the review account you
made for App Review. Everything else
works without signing in.

**Contact:** your name, phone and dan.finkel@gmail.com.

**Review Notes**

> This app shows a golfer's own rounds and practice as dashboards. No
> account is needed. On the first screen the golfer picks where their data
> comes from:
>
> - "I have files" imports CSV files the golfer has, such as launch
>   monitor exports. To try it: tap it, tap "Save example files" and save
>   them to Files, then tap "Choose files", select them and tap "Import".
> - "I use TrackMan" reads the golfer's own data from their own TrackMan
>   (trackmangolf.com) account, after they sign in. It is optional: the app
>   also works from imported files alone. Only strokes gained, hole maps and
>   shot patterns need rounds with shot tracking, which CSV files don't have.
>   The sample data below shows them. D-Plane is not affiliated with TrackMan.
>
> To see every feature with months of data, use the demo mode:
>
> 1. On the first screen, tap "Try with sample data".
> 2. Every tab now works on generated sample data (rounds, practice
>    sessions, handicap). Nothing is fetched from TrackMan.
> 3. To leave demo mode: "Add mine" on the banner, or person icon (top right) > Leave sample data.
>
> New in version 1.1. The first three can be seen in the sample data:
>
> - Shot pattern: Rounds > any round > a hole > Shot pattern. It lays the
>   golfer's practice shots over the hole. The sample course is made up.
> - Copy as an AI prompt: on any shot's page, such as Rounds > any round > a
>   hole > a shot. It makes text the golfer can edit, then copy or share. The
>   app itself sends it nowhere.
> - Stars: the star at the top of a round's or session's page, and
>   All / Starred above the lists in Rounds and Practice.
> - Garmin Golf practice files can be imported, with "I have files".
> - Send feedback: person icon (top right) > Send feedback. It sends the
>   message, the app and iOS versions, and an email address if one is given.
>
> The data source can be changed later in Settings > Data source. The app is
> open source: https://github.com/danfinkel/golf
>
> When a user chooses TrackMan, they log in on TrackMan's own web page inside
> the app. The app never sees their password; it reads their data with the
> session TrackMan gives them.
>
> The Feed tab (optional social sharing) has its own account, made with an
> email address and password. Use the review account in the sign-in fields
> above; it follows a test golfer, so its feed has posts. The Feed is for
> people 13 and over: before sign-in it asks for a birth month and year, so
> enter an adult's. To check the safeguards for user content:
>
> - Age check: on a fresh install, open the Feed tab and enter a recent birth
>   year. The Feed stays closed; delete the app to answer again.
>   Where the law requires it, the app uses the Declared Age Range API instead.
> - Filter: comment on a post with a swear word. The server refuses it.
> - Report: press and hold a post in the Feed, swipe left on a comment, or use
>   the menu on a golfer's page.
> - Block: the menu on a golfer's page.
> - Send feedback: person icon (top right) > Send feedback. No account needed.
> - Contact, Feed rules, terms and privacy policy: person icon (top right) > About.
> - Account deletion: person icon > Feed account > Delete feed account.
>
> Ask the coach runs entirely on the iPhone with Apple Intelligence and sends
> nothing. New in 1.1, it can look up the golfer's other rounds, strokes gained
> and practice saved on the phone. It appears on round and session pages only on iPhones that support
> Apple Intelligence, with iOS 26 or later.

## App Privacy answers

In App Store Connect, these must match `GolfDash/PrivacyInfo.xcprivacy`: Email
Address, Name, User ID, Device ID (the address notifications go to), Contacts,
Other User Content, and Customer Support (the feedback form). Each is linked to the user, not used for tracking, and only for
App Functionality.

## App Store listing

**Name:** D-Plane

**Subtitle** (30 characters): Range and round golf stats

**Promotional text** (170 characters):

> New: lay your practice shots over a hole and see where to aim. Plus Garmin
> practice imports, starred rounds, and a coach that can look back at your
> other rounds.

**Description** (up to 4,000 characters)

> D-Plane turns your rounds and range sessions into simple dashboards. See
> how today went, what to practice next, whether you're improving, and how
> far each club really goes.
>
> BRING YOUR OWN DATA
> Import CSV files of your shots, rounds, holes or handicap, such as launch
> monitor exports, including practice sessions from Garmin Golf. Files are read on your iPhone. No account needed. It's
> your data, so you can export it any time.
>
> DASHBOARDS
> - Home: swings this month, handicap, streak and a practice calendar.
> - Practice: club gapping, strike spread and routines with targets to hit.
> - Rounds: scorecards, round summaries, and strokes gained for rounds with
>   shot tracking.
> - Progress: handicap history, trends and where you lose strokes.
> - Star the rounds and sessions you want to find again.
>
> KNOW WHERE TO AIM
> Lay a club's practice shots over a hole you've played and move your aim. On
> mapped holes, see how often you'd find the fairway or green, how often water
> or sand, and which aim does best. Needs a round with shot tracking and 20
> practice shots with the club. Course maps come from OpenStreetMap when
> you're signed in to the Feed.
>
> ASK THE COACH
> Ask about any round or session. The coach can look up your other rounds,
> strokes gained and practice to answer. It needs iOS 26 and an iPhone with
> Apple Intelligence, and answers are written on your phone. It's AI, so it can
> get things wrong.
>
> Prefer another AI app? Copy any shot as a ready-made prompt.
>
> SHARE WITH FRIENDS
> The Feed is optional. Follow friends, post a round, trade kudos and see who
> had the best round of the week. You choose who sees each post.
>
> Just looking? Try it with sample data first.
>
> Optional: if you have a TrackMan account, you can sync your own data from
> it. D-Plane is not made by, affiliated with or endorsed by TrackMan or
> Garmin.
>
> Free, open source, no ads and no tracking.

**What's New in This Version** (1.1, up to 4,000 characters)

> SHOT PATTERNS
> Open a hole from a round with shot tracking and tap Shot pattern. It lays
> your practice shots over the hole, so you can see where they'd finish and
> where to aim.
>
> ALSO NEW
> - Import practice sessions from Garmin Golf.
> - Star rounds and practice sessions, and filter the lists to them.
> - Copy any shot as a prompt for the AI app of your choice.
> - Ask the coach can look up your other rounds, strokes gained and practice.
>   It needs iOS 26 and Apple Intelligence.
> - Send feedback from Settings. No account needed.
>
> BETTER NUMBERS
> - Strokes gained uses TrackMan's shot positions when a round has them. Your
>   first sync after updating takes longer, because it downloads your rounds
>   again.
> - Handicap badges are better at finding the right round when you play more
>   than one in a day.

**Marketing URL:** https://d-plane.com

**Keywords** (100 characters):
golf,stats,strokes gained,launch monitor,handicap,practice,driving range,club gapping,scorecard

**Category:** Sports

**Copyright:** 2026 Dan Finkel
