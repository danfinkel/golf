# The coach's cloud model

On iOS 27, "Ask the coach" uses Apple's larger model on Private Cloud Compute.
The model on the iPhone answers when that one can't: offline, over Apple's daily
limit, or when the golfer turns it off in Settings.

Two settings go together, and `scripts/ci/check_cloud_coach.sh` fails a pull
request that has only one:

- `APPLE_CLOUD_COACH_ENABLED = YES` in `Config/Social.xcconfig`. Without the
  entitlement, other developers report that the app stops with "Missing
  entitlement" when someone asks the coach.
- `com.apple.developer.private-cloud-compute: true` in `project.yml`. Until Apple
  grants the account access, signing fails and Xcode Cloud makes no build.

## Before merging the change that turns them on

1. Join the [App Store Small Business Program](https://developer.apple.com/app-store/small-business-program/).
2. [Request access](https://developer.apple.com/private-cloud-compute/) to
   Private Cloud Compute, and wait for Apple to say yes.
3. If the capability is listed for the app's identifier (`com.danfinkel.golfdash`)
   in the [developer account](https://developer.apple.com/account/resources/identifiers/list),
   turn it on there.
4. Set the "Last updated" date in `docs/privacy-policy.md` to the day you merge.

The promotion page (`site/index.html`) changes in the same pull request, so it
may go live before the app update does.

## After merging

1. Try the TestFlight build on an iPhone with iOS 27; it doesn't run on a
   simulator. Check an answer online, one that needs a lookup ("How do I usually
   score here?"), and one in airplane mode, which should say it was answered on
   the iPhone.
2. Copy the review notes and listing from [testflight.md](testflight.md) into
   App Store Connect.
3. Check the App Store privacy answers against Apple's current definitions
   before submitting.
