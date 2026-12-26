# NeoFreeBird for iOS 27

A standalone SwiftUI client built from [NeoFreeBird/app](https://github.com/NeoFreeBird/app). The native target runs on iPhone and iPad without the Twitter binary, Theos or a jailbreak. The original tweak and its [build guide](TWEAK.md) remain in this repository. The `v7` branch keeps the original project separate.

| Mode | Where the timeline runs | What you need |
| --- | --- | --- |
| Sign In to Twitter | x.com in an embedded WebKit browser with native navigation and shortcuts | Your existing Twitter account |
| Try Sample Account | SwiftUI with fictional local data | Nothing |
| Sign In to Native Timeline | SwiftUI with live X API data | An authorized X developer app configured by the builder or in account settings |

The Following screenshots below show the native sample timeline.

<p>
  <img src="docs/ios/welcome.png" alt="Sign in to Twitter or use the offline sample account" width="254">
  <img src="docs/ios/light.png" alt="Following timeline in light appearance on iOS 27" width="254">
  <img src="docs/ios/dark.png" alt="Following timeline in dark appearance on iOS 27" width="254">
</p>

## Run the app

1. Open [NeoFreeBird.xcodeproj](NeoFreeBird.xcodeproj) in Xcode 27 or later. Select the **NeoFreeBird** scheme and an iOS 27 simulator.
2. Press **⌘R**. Choose **Sign In to Twitter** to use your account or **Try Sample Account** for the offline SwiftUI demo. Its fictional posts, messages and reactions stay on the device. The portraits and bridge photo are generated sample assets.
3. In the native timeline, tap a post to read the thread, swipe to reply or bookmark, or tap a photo for the full-screen viewer. Tap the profile picture for your profile. Tap or hold the bird to open Settings. The filter menu also includes Settings.

For a physical device, select your development team under **Signing & Capabilities** and use an available bundle identifier. The checked-in project needs no package downloads. If you change the target structure, update [project.yml](project.yml) and regenerate with `xcodegen generate`.

## Sign in without a developer account

Choose **Sign In to Twitter** on the welcome screen. If you’re in the sample timeline, tap the bird and choose **Sample Account → Sign In to Twitter**. Use your email or username on X’s own sign-in page. Third-party identity providers can require a different browser.

This mode runs the [Twitter website](https://x.com) in an embedded WebKit browser with native navigation controls. It needs no API key, client ID or developer account. WebKit remembers the session in a dedicated website data store on this device. The app returns to the site on relaunch. X may ask you to authenticate again.

- Tap the bird beside **x.com** for native shortcuts to Home, Search, Mentions, Messages, Bookmarks and Compose. Each opens the corresponding page on X.
- Use the top-left **Back** button to return to the previous page. Swipe navigation is disabled to avoid a touch-handling crash on iPhone. Tap **•••** to reload, return to Welcome or switch to the sample account. Switching away keeps your session.
- If a page fails to load, try **Open Home** to resume your session. **Use Safari** opens a separate browser session that may require another sign-in.
- Choose **••• → Sign Out on This Device** to clear the embedded browser’s local website data for all Twitter accounts. This does not revoke sessions elsewhere.
- The website handles authentication and displays the live timeline. Web credentials are never transferred into the SwiftUI timeline. Native timeline filters, Undo and other post controls only apply to the SwiftUI client.

<p>
  <img src="docs/ios/shortcuts.png" alt="Native shortcuts over the x.com sign-in page" width="254">
  <img src="docs/ios/night.png" alt="Welcome screen in dark mode" width="254">
</p>

## Optional native API connection

The SwiftUI client uses the [X API](https://docs.x.com/x-api/posts/timelines/introduction). Endpoint availability and usage charges depend on the developer account. No shared API credentials are included.

1. In the [X Developer Console](https://console.x.com), configure a Native App with [OAuth 2.0 authorization code and PKCE](https://docs.x.com/fundamentals/authentication/oauth-2-0/authorization-code). Register the exact callback URL `neofreebird://oauth/callback`. The requested scopes are listed in [SignIn.swift](Native/App/SignIn.swift).
2. Set the Xcode build setting `NFB_X_CLIENT_ID` to the public client ID for a build that offers native sign-in on the welcome screen. Alternatively, open **Settings → Sample Account → Advanced · Native X API** and enter the public client ID there. Keep client secrets out of the app and repository.
3. Choose **Sign In to Native Timeline**. The system authentication session presents X’s consent screen. Signing in switches to a separate live account. Live posts, follows, reactions, and messages affect that account.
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
- Native OAuth requires an authorized developer app. API tests use simulated responses. The browser UI test opens the real login page using a nonpersistent WebKit store and never enters credentials.

## Tests

Run **Product → Test** in Xcode or use the command line with an installed iOS 27 simulator.

```sh
xcodebuild -project NeoFreeBird.xcodeproj -scheme NeoFreeBird \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -parallel-testing-enabled NO test
./test.sh
```

The native tests cover shared defaults and terminology, preset validation, account-scoped tabs, filters, conversations, undo, privacy, OAuth callbacks, response decoding, request construction, browser configuration, navigation failures, shortcuts and common gestures. The upstream script separately checks localizations and the original regression suites on macOS.

## Credits

The rounded, reflective controls draw inspiration from [@kirdercee’s portfolio](https://kdc.framer.website/). The day and night skies are original generated artwork. The bird comes from NeoFreeBird’s existing icon.

This is an independent fork of NeoFreeBird and BHTwitter. See [LICENSE](LICENSE) and [upstream contribution guidance](docs/CONTRIBUTING.md). No upstream pull request is implied.
