# D-Plane privacy policy

_Last updated: January 1, 2027_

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
- **Sign out** in Settings deletes the token, the cookies and the downloaded
  data from your phone.

However it got there, your golf data leaves your phone only in the ways
described below: files you export, what you share on the Feed, and course
lookups once you're signed in to the Feed.

Practice routines you build and their grades are also stored only on your
phone.

**Export your data** in Settings makes files of all this on your phone. They
go only where you choose to save or send them.

## The Feed (optional)

The Feed tab lets you follow friends and share rounds and sessions. It is
optional: everything else works without it. If you sign in to the Feed, the
app stores the following on its server, which runs on
[Supabase](https://supabase.com/privacy):

- Your account: your email address, an account id and your password. The
  password is stored only in scrambled (hashed) form, so we can't read it.
  If you ask to reset it, an email service we use gets your address to send
  you a code.
- Your profile: the username and display name you choose.
- What you share: summaries of rounds and sessions you post (for example
  course, score, holes, and carry distance by club), who can see each post,
  and your kudos and comments. If you turn on Auto-share in Settings, new
  rounds or sessions, and those from the past week, are posted without asking
  each time.
- Your net score and course handicap on rounds you share, only if you turn on
  **Share your net score**. Turning it off removes them from your posts.
- Challenges: the round you dare friends to beat, any line you add, and the
  round you play when you accept a challenge or take one on. Accepting means
  the first round that fits is sent without asking again. Only the players in
  that challenge see it: course, tees and scores, and, when it's scored net,
  your net score and course handicap, even if **Share your net score** is off.
  The challenge keeps its own copy, so removing a post doesn't remove it.
- If you allow notifications, an address Apple gives the app for your phone,
  so the server can tell you about challenges. It's removed when you sign out
  of the Feed. What a notification says goes through Apple.
- Who you follow, who follows you, who you block, and any reports you file.

Your posts are visible to the people you choose when you post. Everyone
signed in can see your username and display name, except people you block.

The server checks names, posts, comments and challenges against a list of offensive words
and refuses those that match. We may read reported content, and remove posts
or accounts that break the [Feed rules](community-rules.md).

## Course lookups

While you're signed in to the Feed, opening a round may send the course's name
and each hole's number, par and length to the app's server, which looks the
course up on [OpenStreetMap](https://osmfoundation.org/wiki/Privacy_Policy) to
draw its hole maps.

That doesn't include your scores, your shots or your phone's location.
OpenStreetMap gets the request from our server, not from your phone, without
your name or account. The server saves the course's name and map for everyone
who plays there, not against your account.

## Ask the coach

Round and session pages have an **Ask the coach** chat on iPhones that support
Apple Intelligence. It runs on your iPhone: your questions, your golf data and
the answers aren't sent to us or anyone else. The app also uses Apple
Intelligence on your iPhone to write short summaries.

## Copy as an AI prompt

A shot's page can turn its numbers into text for an AI app of your choice. You
see and can edit the text first, and the app sends it nowhere: it leaves your
phone only if you paste or share it. What happens to it then is up to that
app's own privacy policy.

## Sending feedback

**Send feedback** in Settings and the form on [d-plane.com](https://d-plane.com)
send us only what you type and, from the app, the app's version and your iOS
version. Your email address is optional, and used only to reply to you. No golf data is
sent, and the message isn't linked to your Feed account.

Messages are stored on the same Supabase server as the Feed. We may copy one to
D-Plane's public list of issues on GitHub, without your email address or
anything personal in it.

To limit spam, the server also keeps a scrambled (hashed) form of your network
address, separate from your message. Once it's a day old, it is deleted the next
time anyone sends feedback.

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
  moderation decisions can stand.

- **Feedback you sent:** email us and we'll delete it.

## Children

The dashboards and the coach are for all ages, need no account and send us
nothing. The Feed is for people 13 and over, or older where local law says so.

Where the law requires it, such as in Texas, the app asks the App Store for your
age range (for example 13 to 15, or 18 and over) when it opens. That comes from
your Apple Account and never includes your birthday. The app uses it only to
decide whether you can use the Feed and whether the feedback form asks for an
email address, and keeps just that yes or no on your
iPhone.

Otherwise, before you can sign in to the Feed, the app asks for your birth month
and year. It checks them on your iPhone and doesn't save them or send them anywhere. It
keeps only that you're old enough or, if you aren't yet, the date it can ask
again.

Children under 13 shouldn't give an email address with feedback.

If a child under 13 has made a Feed account or sent us an email address, email
us and we'll delete it.

## Changes

If this policy changes, the new version will be posted here with a new date.
Changes that affect what is sent to a third party will also be shown in the
app before anything new is sent.

## Contact

Questions or requests: **dan.finkel@gmail.com**, or see
[Help and support](support.md).

The app's source code is public at
[github.com/danfinkel/golf](https://github.com/danfinkel/golf).
