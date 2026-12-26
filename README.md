# NeoFreeBird for iOS 27

A standalone SwiftUI client built from [NeoFreeBird/app](https://github.com/NeoFreeBird/app). The native target runs on iPhone and iPad without the Twitter binary, Theos or a jailbreak. The original tweak and its [build guide](TWEAK.md) remain in this repository. The `v7` branch keeps the original project separate.

| Mode | Where the timeline runs | What you need |
| --- | --- | --- |
| Sign In to Twitter | SwiftUI reader for text and photos rendered by x.com | Your existing Twitter account |
| Try Sample Account | SwiftUI with fictional local data | Nothing |
| Sign In to Native Timeline | SwiftUI with live X API data | An authorized X developer app configured by the builder or in account settings |

These screenshots use the sample account to show the same SwiftUI post cards without exposing anyone’s timeline.

<p>
  <img src="docs/ios/welcome.png" alt="Sign in to Twitter or use the offline sample account" width="254">
  <img src="docs/ios/light.png" alt="Following timeline in light appearance on iOS 27" width="254">
  <img src="docs/ios/dark.png" alt="Following timeline in dark appearance on iOS 27" width="254">
</p>

## Run the app

1. Open [NeoFreeBird.xcodeproj](NeoFreeBird.xcodeproj) in Xcode 27 or later. Select the **NeoFreeBird** scheme and an iOS 27 simulator.
2. Press **⌘R**. Choose **Sign In to Twitter** to use your account or **Try Sample Account** for the offline SwiftUI demo. Its fictional posts, messages and reactions stay on the device. The portraits and bridge photo are generated sample assets.
3. Tap a post to read the thread or tap a photo for the full-screen viewer. Tap or hold the bird to open Settings. The filter menu also includes Settings.

For a physical device, select your development team under **Signing & Capabilities** and use an available bundle identifier. The checked-in project needs no package downloads. If you change the target structure, update [project.yml](project.yml) and regenerate with `xcodegen generate`.

## Sign in without a developer account

Choose **Sign In to Twitter** on the welcome screen. If you’re in the sample timeline, tap the bird and choose **Sample Account → Sign In to Twitter**. Use your email or username on X’s own sign-in page. Third-party identity providers can require a different browser.

WebKit signs you in to [x.com](https://x.com) and keeps the session in the app’s dedicated website data store. When the Home page has readable posts, NeoFreeBird switches to SwiftUI. The reader needs no API key or client ID. It reads the rendered post cards in an isolated WebKit script context. It does not read passwords, cookies, session tokens or private messages.

- **Home** uses the timeline X has selected. The app reads text, public handles, timestamps, photos and visible counts. It skips cards with detected video players, GIF players and video thumbnails. The site may still load media while laying out its pages.
- Pull down to refresh. Scrolling near the end requests another screen of posts. You can also tap **Load More**. The reader keeps its post list in memory. WebKit manages its own caches.
- Search, profiles, mentions, bookmarks and threads use the corresponding web pages as sources. X can change its markup or require an extra login. Some details, long posts, quotes, polls, reply context and counts may be incomplete. **Open X** shows the original page.
- Tap the blue reply bubble to read a native conversation. X can display older context, related posts and nested replies together. The reader uses the visible cards and their post IDs to omit the original and older posts, so the exact reply tree can differ.
- The orange bookmark button uses the matching X page control once per tap. The reader checks whether the control changed state before updating the saved indicator. If X can’t confirm the change, refresh Bookmarks to check.
- Composing, liking, reposting, following and messaging still open X for the actual action. Tap Back to return to your native feed. Pull down to refresh its counts. The sample account and optional API client have separate native controls.
- External links open with the same sky header and page controls in a separate, temporary WebKit session. The address at the top shows the current site. Choose **Open in Browser** from the menu to switch to your default browser.
- On the website, tap the bird beside **x.com** to open shortcuts. Choose **••• → Native Timeline** to retry the reader. The browser uses a Back button because swipe navigation caused a touch-handling crash on iPhone.
- To sign out, tap the bird in the reader, open the account row and choose **Sign Out on This Device**. You can also use the **•••** menu on the website. This clears the app’s local website data for all Twitter accounts. Other browsers keep their own sessions.

<p>
  <img src="docs/ios/shortcuts.png" alt="Native shortcuts over the x.com sign-in page" width="254">
  <img src="docs/ios/night.png" alt="Welcome screen in dark mode" width="254">
</p>

## Optional native API connection

The optional API client uses the [X API](https://docs.x.com/x-api/posts/timelines/introduction). Endpoint availability and usage charges depend on the developer account. No shared API credentials are included.

1. In the [X Developer Console](https://console.x.com), configure a Native App with [OAuth 2.0 authorization code and PKCE](https://docs.x.com/fundamentals/authentication/oauth-2-0/authorization-code). Register the exact callback URL `neofreebird://oauth/callback`. The requested scopes are listed in [SignIn.swift](Native/App/SignIn.swift).
2. Set the Xcode build setting `NFB_X_CLIENT_ID` to the public client ID for a build that offers native sign-in on the welcome screen. Alternatively, open **Settings → Sample Account → Advanced · Native X API** and enter the public client ID there. Keep client secrets out of the app and repository.
3. Choose **Sign In to Native Timeline**. The system authentication session presents X’s consent screen. Signing in switches to a separate live account. Live posts, follows, reactions, and messages affect that account.
4. **Settings → Account → Sign Out** removes the local session from Keychain and restores the sample account. To withdraw the authorization on X, revoke the app in X’s connected-app settings.

## Sample and API client features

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

- The API client uses the chronological timeline and [recent search](https://docs.x.com/x-api/posts/search/introduction) for thread replies. Old or unavailable replies can be missing. People suggestions use authors already loaded. A poll opens on X for voting.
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

The native tests cover shared defaults and terminology, preset validation, account-scoped tabs, filters, conversations, undo, privacy, OAuth callbacks, response decoding, request construction, browser configuration, navigation failures, rendered post extraction, video exclusion, shortcuts and common gestures. The upstream script separately checks localizations and the original regression suites on macOS.

## Credits

The rounded, reflective controls draw inspiration from [@kirdercee’s portfolio](https://kdc.framer.website/). The day and night skies are original generated artwork. The bird comes from NeoFreeBird’s existing icon.

This is an independent fork of NeoFreeBird and BHTwitter. See [LICENSE](LICENSE) and [upstream contribution guidance](docs/CONTRIBUTING.md). No upstream pull request is implied.
