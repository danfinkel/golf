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
   Store**, and make a new build. Builds made before the change stay greyed
   out under **Add Build**, and so do builds whose version isn't 1.0.
4. **Turn on password reset emails.** Until you do, **Forgot password?** in
   the Feed sends nothing to golfers. Follow "Password reset emails" in
   [supabase/README.md](../../supabase/README.md).
5. **Check reports.** Read new ones in Supabase regularly; there's no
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
| Availability | United States only. In Pricing and Availability, choose specific countries and tick only the United States. |
| Export compliance | Already answered in the app (HTTPS only) |
| Version | 1.0. It must match `MARKETING_VERSION` in `project.yml`. |

**Content rights: your decision.** Apple asks whether the app shows or accesses
third-party content and, if so, whether you have the rights. It does:
OpenStreetMap maps (ODbL) are licensed for this and credited in the app. TrackMan is different: we have no written permission,
and rule 5.2.2 lets Apple ask for it.

## Screenshots

iPhone only, 1 to 10 per size, with no transparency. The **App Store
screenshots** workflow makes them from sample data, in both sizes that current
iPhones use (1320 x 2868 and 1206 x 2622). Apple scales them for older phones.
It puts them in
[`app-store/` on the `ci-screenshots` branch](https://github.com/danfinkel/golf/tree/ci-screenshots/app-store).
Upload them in number order: search results show the first three.

To redo them after the app changes, run the workflow from the Actions tab. The
screens are picked in `GolfDashUITests/AppStoreScreenshots.swift`; the captions
and order are in `scripts/app-store/compose.py`.

Strokes gained and hole maps need shot tracking, which imported CSVs don't
have, so their captions say so. Ask the coach is left out because it doesn't
run on a simulator.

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

These match `GolfDash/PrivacyInfo.xcprivacy`. Golf data that stays on the
phone isn't "collected".

## Age rating

| Question | Answer |
| --- | --- |
| Parental controls | No |
| Age assurance | Yes. Apple's definition includes the Declared Age Range API, which the app uses where the law requires it. |
| Unrestricted web access | No. The only web page inside the app is TrackMan's sign-in. |
| User-generated content | Yes |
| Social media | Yes: a feed with kudos and comments |
| Social media disabled for under 13s | No. Apple allows a Yes only if every user's age range is checked before social features. We ask for it only where the law requires, and use a typed birthday elsewhere. |
| Messaging and chat | Yes. Apple includes public posting. |
| Shared location, advertising | No |
| Mature themes, medical, sexuality, violence | None |
| Gambling, contests, loot boxes | None |

Expected result in the US: 13+, because of Social media.

## Age laws

Checked December 22, 2026. This is a summary to plan from, not legal advice.

| Where | Status | What it asks of apps |
| --- | --- | --- |
| US, under 13 (COPPA) | In force | The Feed's birthday question turns away under-13s before anything is collected, following the [FTC's guidance](https://www.ftc.gov/business-guidance/resources/complying-coppa-frequently-asked-questions). |
| Texas (SB 2420) | Enforceable since June 4, 2026; appeal pending | Get each user's age range from the App Store, and parents' consent again after significant changes |
| California (AB 1043) | January 1, 2027 | Request the age signal when the app is downloaded and opened |
| Alabama (HB 161) | January 1, 2027; court challenge pending | Similar to Texas |
| Utah, Louisiana | May 6 and July 1, 2027 | Similar to Texas |

The state laws cover the whole app, not only the Feed, and [the summary we
used](https://www.privacyworld.blog/2026/11/app-store-age-verification-laws-your-questions-answered-updated/)
mentions no exemption for free or small apps. Launching in the US only doesn't
avoid them, because App Store availability is set by country, not state.

**What the app does.** Each time it opens on iOS 26.2 or later, the app asks
Apple whether this person's age range must be requested. If so, it requests it
with Apple's [Declared Age Range API](https://developer.apple.com/documentation/declaredagerange/requesting-people-share-their-age-range-with-your-app)
(`GolfDash/AppAgeCheck.swift`) and closes the Feed to under-13s. Otherwise the
Feed asks for a birthday. The rest of the app suits all ages, so nothing else
changes with age.

**What it doesn't do, for a lawyer to check:**

- On iOS before 26.2 there's no way to ask, so those phones only get the
  birthday question.
- Apple's documentation doesn't say whether it will report California users as
  needing the request from January 1.
- **Significant changes.** Texas also wants parents asked again after a
  significant change, such as a new age rating. The first version has nothing to
  compare with. Before an update that changes the rating, or adds something like
  messaging, build Apple's consent request (`SignificantAppUpdateTopic`).
- When a parent withdraws consent, Apple stops the app from opening. Our server
  isn't told, so the Feed account stays until someone asks for it to be deleted.

**Test before submitting.** On an iPhone with Developer Mode on, use Apple's
[sandbox age scenarios](https://developer.apple.com/documentation/storekit/testing-age-assurance-in-sandbox):
a Texas user under 13 should find the Feed closed, and one 13 or over should go
straight to sign-in.

## Before adding other countries

- The EU needs a trader declaration.
- Apple's table rates social media higher in some countries: 16+ in Brazil and
  Vietnam, and 15+ in Korea.
- Check each country's age and privacy laws.
