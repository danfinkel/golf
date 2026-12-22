# App Store Connect answers (draft)

Drafted December 22, 2026 from the code and Apple's current questions. The
name, description, keywords and review notes are in
[testflight.md](testflight.md). Only Dan can enter these; check each one, since
the answers are statements to Apple.

## Before you submit

1. **Turn on the text filter.** In the Supabase SQL editor, run
   `supabase/migrations/20261222000000_text_filter.sql`. Until then the Feed
   accepts offensive text, whatever the app says.
2. **Make a review account.** Run `supabase/dev/seed_test_golfers.sql`, create a
   Feed account in the app with an email and password only for this, and follow
   `maya_test`. Leave the test golfers in place during review.
3. **Check a build can be submitted.** Builds made as "TestFlight (Internal
   Testing Only)" can't be. In Xcode Cloud, edit the workflow's **Archive**
   action, set Deployment Preparation to the option that includes the **App
   Store**, and make a new build.
4. **Check reports.** Read new ones in Supabase regularly; there's no
   notification yet. See "Moderating the Feed" in
   [supabase/README.md](../../supabase/README.md).

## App information

| Field | Answer |
| --- | --- |
| Privacy Policy URL | https://github.com/danfinkel/golf/blob/main/docs/privacy-policy.md |
| Support URL | https://github.com/danfinkel/golf/blob/main/docs/support.md |
| Marketing URL | https://github.com/danfinkel/golf |
| Category | Sports |
| Price | Free |
| Availability | United States only at first. Gemini's free tier isn't allowed for users in the EEA, UK or Switzerland, and the EU also needs a trader declaration. |
| Export compliance | Already answered in the app (HTTPS only) |
| Version | Must match the build, now 0.1.0. Raise `MARKETING_VERSION` in `project.yml` first if you want 1.0. |

**Content rights: your decision.** Apple asks whether the app shows or accesses
third-party content and, if so, whether you have the rights. It does:
OpenStreetMap maps (ODbL) and Wikipedia facts (CC BY-SA) are licensed for this
and credited in the app. TrackMan is different: we have no written permission,
and rule 5.2.2 lets Apple ask for it.

## Screenshots

iPhone only, 1 to 10, with no transparency. 1206 x 2622 is an accepted size.
Use sample data. The pictures in `docs/screenshots` need their transparency
removed, and `ask-the-coach.png` is the wrong size. Lead with the
dashboards, then importing files.

## Privacy labels

**Do you collect data?** Yes. **Used for tracking?** No. Every type below is
linked to the user, and its only purpose is App Functionality.

| Data type | Why |
| --- | --- |
| Email Address | Feed account |
| Name | Feed display name |
| User ID | Feed account id and username |
| Contacts | Who you follow and who follows you. Apple counts a social graph here; the phone's contacts aren't read. |
| Other User Content | Shared rounds and sessions, comments, reports |
| Other Usage Data | Gemini questions counted against the daily limit |

These match `GolfDash/PrivacyInfo.xcprivacy`. Golf data that stays on the
phone isn't "collected".

## Age rating

| Question | Answer |
| --- | --- |
| Parental controls, age assurance | No |
| Unrestricted web access | No. The only web page inside the app is TrackMan's sign-in. |
| User-generated content | Yes |
| Social media | Yes: a feed with kudos and comments |
| Social media disabled for under 13s | No. The app doesn't check age. |
| Messaging and chat | Yes. Apple includes public posting. |
| Shared location, advertising | No |
| Mature themes, medical, sexuality, violence | None |
| Gambling, contests, loot boxes | None |

Expected result: 13+, because of Social media.

Our privacy policy says the Gemini coach is for people 18 and over, as Google's
terms require, but the app doesn't say so or check. Add that, or launch
without Gemini.
