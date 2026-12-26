# NeoFreeBird for iOS 27

A standalone SwiftUI client built from [NeoFreeBird/app](https://github.com/NeoFreeBird/app). The native target runs on iPhone and iPad without the Twitter binary, Theos or a jailbreak. The original tweak and its [build guide](TWEAK.md) remain in this repository. The `v7` branch keeps the original project separate.

<p>
  <img src="docs/ios/light.png" alt="Following timeline in light appearance on iOS 27" width="300">
  <img src="docs/ios/dark.png" alt="Following timeline in dark appearance on iOS 27" width="300">
</p>

## Run the app

1. Open [NeoFreeBird.xcodeproj](NeoFreeBird.xcodeproj) in Xcode 27 or later. Select the **NeoFreeBird** scheme and an iOS 27 simulator.
2. Press **⌘R**. The sample account works offline. Its fictional posts, messages and reactions stay on the device. The portraits and bridge photo are generated sample assets.
3. Tap a post to read the thread, swipe to reply or bookmark, or tap a photo for the full-screen viewer. Tap the profile picture for your profile. Tap or hold the bird to open Settings. The filter menu also includes Settings.

For a physical device, select your development team under **Signing & Capabilities** and use an available bundle identifier. The checked-in project needs no package downloads. If you change the target structure, update [project.yml](project.yml) and regenerate with `xcodegen generate`.

## Connect an X account

Live mode uses the [X API](https://docs.x.com/x-api/posts/timelines/introduction). Endpoint availability and usage charges depend on the developer account. No shared API credentials are included.

1. In the [X Developer Console](https://console.x.com), configure a Native App with [OAuth 2.0 authorization code and PKCE](https://docs.x.com/fundamentals/authentication/oauth-2-0/authorization-code). Register the exact callback URL `neofreebird://oauth/callback`. The requested scopes are listed in [SignIn.swift](Native/App/SignIn.swift).
2. Open **Settings → Sample Account**. Enter your public OAuth 2.0 client ID. Keep client secrets out of the app and repository.
3. Choose **Sign In with X**. The system authentication session presents X’s consent screen. Signing in switches to a separate live account. Live posts, follows, reactions, and messages affect that account.
4. **Settings → Account → Sign Out** removes the local session from Keychain and restores the sample account. To withdraw the authorization on X, revoke the app in X’s connected-app settings.

## What carries over

| Area | Native support |
| --- | --- |
| Timeline | Following, mentions, recent search, profiles, replies, quote posts, polls, bookmarks, likes, pull to refresh, pagination and local filters |
| Writing | Text, up to four photos, replies, quotes, deletion, confirmation prompts and timed Undo before sending |
| Media and sharing | Full-screen photos, MP4 playback, system sharing, saving to Photos, text cards, custom sharing domain, expanded links and tracking removal |
| Messages | Recent direct message conversations and text replies, including starting a chat from a profile |
| Personalization | Per-account tab order, light and dark appearance, six accents, text styles, avatar shapes, Twitter names, counters, reply order and refresh sounds |
| Privacy | Device authentication, search-history controls, local Home mutes and sensitive media warnings |

The interface uses native tab bars, lists, toolbars, sheets, Dynamic Type and system colors following [Apple’s iPhone design guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-ios). The target shares the original preference registry, terminology engine, localization resources, link filtering, tab storage, timeline gutter calculation, bird artwork and sound effects. New interface copy is in English.

**Settings → Import and Export** reads and writes version 1 NeoFreeBird JSON files. It applies supported values after confirmation. Unknown or invalid values are skipped. Account data, per-account tab order and device lock stay out of exports.

## Limits

- The standalone client uses the chronological timeline and [recent search](https://docs.x.com/x-api/posts/search/introduction) for thread replies. Old or unavailable replies can be missing. People suggestions use authors already loaded. A poll opens on X for voting.
- The inbox uses up to 100 recent DM events. Encrypted XChat, attachment sending, background delivery and push notifications are outside this build. Keep the app open until a queued post sends. The composer uses a local 280-character count and the server can apply different counting rules.
- Reaction indicators reflect actions in this session and loaded bookmark or like pages. The live feed, local mutes and recent searches are in memory. The sample account persists locally.
- Host-specific features such as modifying X’s own navigation, ads, Grok, feature switches, custom launch assets and private video player remain in the original tweak. They have no equivalent host in the SwiftUI target.
- Live OAuth and account operations require an authorized developer app. Automated tests use sample data and simulated responses.

## Tests

Run **Product → Test** in Xcode or use the command line with an installed iOS 27 simulator.

```sh
xcodebuild -project NeoFreeBird.xcodeproj -scheme NeoFreeBird \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -parallel-testing-enabled NO test
./test.sh
```

The native tests cover shared defaults and terminology, preset validation, account-scoped tabs, filters, conversations, undo, privacy, OAuth callbacks, response decoding, request construction and common gestures. The upstream script separately checks localizations and the original regression suites on macOS.

## Credits

This is an independent fork of NeoFreeBird and BHTwitter. See [LICENSE](LICENSE) and [upstream contribution guidance](docs/CONTRIBUTING.md). No upstream pull request is implied.
