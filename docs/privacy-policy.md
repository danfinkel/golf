# D-Plane privacy policy

_Last updated: December 22, 2026_

D-Plane is a free, open-source iPhone app that shows your golf data,
from TrackMan or from your own files, as dashboards. It has no ads, no analytics and no tracking. This policy
says what the app does with your data, in plain terms.

D-Plane is a personal project. It is not made by or affiliated with
TrackMan.

## Your golf data stays on your phone

You choose where your data comes from, and can switch in Settings.

**Your own files.** The app reads only the CSV files you pick, on your phone,
and stores the rounds, shots and handicaps in them there. The files aren't
uploaded or changed, and no account is needed. **Remove imported data** in
Settings deletes what came from them.

**TrackMan sync.**

- You sign in on TrackMan's own login page, inside the app. Your TrackMan
  password goes only to TrackMan; the app never sees or stores it.
- The app keeps TrackMan's sign-in token and cookies in your iPhone's
  Keychain, and downloads your rounds, practice sessions, shots and handicap
  history into storage on your phone.
- None of this is sent to us or anyone else, except the summaries you choose
  to share (below).
- **Sign out** in Settings deletes the token, the cookies and the downloaded
  data from your phone.

However it got there, none of your golf data is sent to us or anyone else,
except the summaries you choose to share (below).

Practice routines you build and their grades are also stored only on your
phone.

## The Feed (optional)

The Feed tab lets you follow friends and share rounds and sessions. It is
optional: everything else works without it. If you sign in to the Feed, the
app stores the following on its server, which runs on
[Supabase](https://supabase.com/privacy):

- Your account: the email address and name from Sign in with Apple or
  Google, and an account id.
- Your profile: the username and display name you choose.
- What you share: summaries of rounds and sessions you post (for example
  score, holes, and carry distance by club), who can see each post, and your
  kudos and comments.
- Your net score and course handicap on rounds you share, only if you turn on
  **Share your net score**. Turning it off removes them from your posts.
- Who you follow, who follows you, who you block, and any reports you file.

Your posts are visible to the people you choose when you post. Everyone
signed in can see your username and display name, except people you block.

## Ask the coach

Round and session pages have an **Ask the coach** chat. You choose which AI
answers in Settings:

- **On this iPhone** (the default) uses Apple Intelligence on your device.
  Nothing leaves your phone.
- **Google Gemini** sends a text summary of that round or session (scores,
  stats, club averages, strike and strokes gained, next to your recent
  averages), your questions and the coach's earlier answers to the app's
  server, which passes them to [Google Gemini](https://ai.google.dev/gemini-api/terms).
  The summary contains golf numbers only, not your name or TrackMan login.
  The app asks your permission before the first time anything is sent to
  Gemini, and you can withdraw it in Settings. Google may keep these prompts
  and answers, have people review them, and use them to improve its
  products. The app's server records how many questions you asked and their
  size, to enforce a daily limit; it does not store the conversation.

## What we don't do

- No advertising, and no ad or analytics SDKs.
- No tracking across other companies' apps or websites.
- No selling or renting of your data.
- No access to your location, contacts, photos or health data.

Apple may share crash reports and usage statistics with developers if you
allow it in your iPhone's settings. They are anonymous and used only to fix
problems.

## Deleting your data

- **On your phone:** Sign out (or, with your own files, Erase data and start
  over) in Settings, or delete the app.
- **On the Feed server:** Settings > Feed account > Delete account removes
  your account, profile, posts, comments, kudos, follows and blocks.
  Reports you filed are kept without anything linking them to you, so
  moderation decisions can stand. Question counts for Ask the coach are
  deleted with your account.
- Prompts already sent to Google Gemini are handled under Google's terms.

## Children

D-Plane isn't meant for children under 13, and the Google Gemini coach is
only for people 18 and over.

## Changes

If this policy changes, the new version will be posted here with a new date.
Changes that affect what is sent to a third party will also be shown in the
app before anything new is sent.

## Contact

Questions or requests: **dan.finkel@gmail.com**

The app's source code is public at
[github.com/danfinkel/golf](https://github.com/danfinkel/golf).
