# Turn on the coach's cloud model

"Ask the coach" can use Apple's larger model on Private Cloud Compute. The
code is in the app but switched off, because Apple has to grant this developer
account access first. While it's off, the coach runs on the iPhone as before.

Turning it on early breaks things in one of two ways:

- **Switch without entitlement:** the app stops with "Missing entitlement"
  the first time someone asks the coach. The code can't catch that.
- **Entitlement without access:** signing fails, so Xcode Cloud makes no build.

`scripts/ci/check_cloud_coach.sh` fails a pull request that has only one.

## Steps

1. Join the [App Store Small Business Program](https://developer.apple.com/app-store/small-business-program/).
2. [Request access](https://developer.apple.com/private-cloud-compute/) to
   Private Cloud Compute, and wait for Apple to say yes.
3. If the capability is listed for the app's identifier (`com.danfinkel.golfdash`)
   in the [developer account](https://developer.apple.com/account/resources/identifiers/list),
   turn it on there.
4. In one pull request:
   - `Config/Social.xcconfig`: `APPLE_CLOUD_COACH_ENABLED = YES`
   - `project.yml`: uncomment `com.apple.developer.private-cloud-compute: true`
   - `docs/privacy-policy.md`, the review notes and the listing in
     [testflight.md](testflight.md): use the text below
5. Try it on an iPhone with iOS 27 through TestFlight. It doesn't run on a
   simulator. Check an answer online, then one in airplane mode, which should
   say it was answered on the iPhone.
6. Check the App Store privacy answers against Apple's current definitions
   before submitting.

## Privacy policy text

Replace the "Ask the coach" section with:

> Round and session pages have an **Ask the coach** chat on iPhones that support
> Apple Intelligence. The coach is an AI. On iOS 27 or later, your question, the
> earlier messages in that chat and a summary of that round or session (golf
> numbers, the course's name and dates) go to Apple's Private Cloud Compute to
> be answered. Apple says it uses this data only to answer, doesn't keep it and
> can't see it. We don't receive it. You can turn this off in Settings > Ask the
> coach. When it's off, or on earlier versions of iOS, the coach runs on your
> iPhone and sends nothing.

The "Children" section says the coach sends us nothing, which stays true.

## Review notes text

> Ask the coach uses Apple's Foundation Models: Private Cloud Compute on iOS 27,
> and the on-device model otherwise. It appears on round and session pages only
> on iPhones that support Apple Intelligence, with iOS 26 or later.
