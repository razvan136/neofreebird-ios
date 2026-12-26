import Foundation
import WebKit

/// A one-way snapshot of rendered posts. No message handler is exposed to
/// the page. Never inspect form values, Web Storage, scripts or requests.
struct RenderedPage: Decodable {
    let rows: [RenderedPost]
    let videoIDs: [String]
    let empty: Bool
    let viewer: String?
    let selectedTab: String?
    let offset: Double
    let end: Bool

    var ready: Bool { empty || !rows.isEmpty || !videoIDs.isEmpty }

    @MainActor
    static func snapshot(_ view: WKWebView) async throws -> Self {
        let string: String = try await withCheckedThrowingContinuation { continuation in
            view.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
                guard case .success(let value as String) = result else {
                    continuation.resume(throwing: ReaderIssue.unavailable)
                    return
                }
                continuation.resume(returning: value)
            }
        }
        return try JSONDecoder().decode(Self.self, from: Data(string.utf8))
    }

    // Called only by the user's Bookmark or Remove Bookmark action. Match a
    // specific post and the requested state. Never click again when verifying.
    @MainActor
    static func bookmark(_ view: WKWebView, id: String, save: Bool, perform: Bool) async throws -> String {
        guard UInt64(id) != nil else { throw ReaderIssue.unsupported }
        let script = #"""
            const cards = document.querySelectorAll('article[data-testid="tweet"], article, [data-testid="tweet"]');
            for (const card of cards) {
              const link = card.querySelector('a[href*="/status/"] time')?.closest('a') || card.querySelector('a[href*="/status/"]');
              const match = link?.pathname?.match(/^\/[A-Za-z0-9_]{1,15}\/status\/(\d+)(?:\/|$)/);
              if (!match || match[1] !== identifier) continue;
              const target = card.querySelector(save ? '[data-testid="bookmark"]' : '[data-testid="removeBookmark"]');
              const finished = card.querySelector(save ? '[data-testid="removeBookmark"]' : '[data-testid="bookmark"]');
              if (finished && !target) return 'confirmed';
              if (!target || target.disabled || !target.getClientRects().length) return 'unavailable';
              if (!perform) return 'waiting';
              target.click();
              return 'sent';
            }
            return 'unavailable';
            """#
        return try await withCheckedThrowingContinuation { continuation in
            view.callAsyncJavaScript(
                script, arguments: ["identifier": id, "save": save, "perform": perform], in: nil,
                in: .defaultClient
            ) { result in
                guard case .success(let status as String) = result else {
                    continuation.resume(throwing: ReaderIssue.unavailable)
                    return
                }
                continuation.resume(returning: status)
            }
        }
    }

    static let script = #"""
        (() => {
          const main = document.querySelector('[data-testid="primaryColumn"]') ||
                       document.querySelector('main') || document.body;
          const text = node => (node?.innerText || '').trim();
          const profile = node => {
            const match = node?.pathname?.match(/^\/([A-Za-z0-9_]{1,15})\/?$/);
            return match ? match[1] : null;
          };
          const postLink = node => node?.pathname?.match(/^\/([A-Za-z0-9_]{1,15})\/status\/(\d+)(?:\/|$)/);
          const imageURL = node => {
            try {
              const url = new URL(node.src || node.currentSrc);
              if (url.protocol !== 'https:' || url.hostname !== 'pbs.twimg.com') return null;
              if (!/^\/(profile_images|sticky\/default_profile_images|media)\//.test(url.pathname)) return null;
              return url.href;
            } catch { return null; }
          };
          function body(node) {
            if (!node) return '';
            if (node.nodeType === Node.TEXT_NODE) return node.data;
            if (node.nodeName === 'BR') return '\n';
            if (node.nodeName === 'IMG') return node.alt || '';
            if (node.nodeName === 'A' && node.href?.startsWith('https://t.co/')) return node.href;
            return Array.from(node.childNodes, body).join('');
          }
          const rows = [], videoIDs = [];
          for (const card of Array.from(main.querySelectorAll('article,[data-testid="tweet"]')).slice(0, 80)) {
            if (card.parentElement?.closest('article,[data-testid="tweet"]') ||
                !card.getClientRects().length || card.closest('[aria-hidden="true"]')) continue;
            const select = selector => card.querySelector(selector);
            const time = select('a[href*="/status/"] time');
            const link = postLink(time?.closest('a')) ||
                         Array.from(card.querySelectorAll('a[href*="/status/"]'), postLink).find(Boolean);
            if (!link) continue;
            const [, handle, id] = link;
            // Skip the entire card, including quoted videos, GIF players and poster-only media.
            if (select('video, iframe[src*="youtube.com"], iframe[src*="player.vimeo.com"], source[type^="video"], [data-testid*="video" i], [data-testid="playButton"], [data-testid="gifPlayer"], img[src*="video_thumb"], img[src*="amplify_video"], img[src*="tweet_video"], a[href*="/video/"]')) {
              videoIDs.push(id);
              continue;
            }
            const byline = select('[data-testid="User-Name"]');
            const name = Array.from(byline?.querySelectorAll('a') || [])
              .find(a => profile(a)?.toLowerCase() === handle.toLowerCase());
            const avatar = select('img[src*="/profile_images/"], img[src*="default_profile_images"], [data-testid="Tweet-User-Avatar"] img, [data-testid^="UserAvatar-Container-"] img');
            const photos = [];
            for (const img of card.querySelectorAll('[data-testid="tweetPhoto"] img, img[src*="pbs.twimg.com/media/"]')) {
              const url = imageURL(img);
              if (url && !photos.some(p => p.url === url) && photos.length < 4) {
                photos.push({url, alt: (img.alt || '').slice(0, 1000)});
              }
            }
            const value = body(select('[data-testid="tweetText"]')).trim().slice(0, 30000);
            if (!value && !photos.length) continue;
            const count = name => {
              const el = select('[data-testid="' + name + '"]') || select('[data-testid="un' + name + '"]');
              if (!el) return null;
              const label = el.getAttribute('aria-label')?.match(/^\s*([\d,]+)(?=\s|$)/);
              if (label) return Number(label[1].replaceAll(',', '')) || 0;
              const compact = text(el).replaceAll(',', '').match(/^([\d.]+)\s*([KMB])?$/i);
              return compact ? Math.round(Number(compact[1]) * ({K:1e3,M:1e6,B:1e9}[compact[2]?.toUpperCase()] || 1)) : 0;
            };
            rows.push({
              id, handle, name: (text(name) || text(byline).split('\n')[0] || handle).slice(0, 128),
              verified: !!byline?.querySelector('[data-testid="icon-verified"]'),
              avatar: avatar ? imageURL(avatar) : null, date: time?.dateTime || null,
              value, photos, context: text(select('[data-testid="socialContext"]')).slice(0, 130),
              replies: count('reply'), reposts: count('retweet'), likes: count('like'),
              liked: !!select('[data-testid="unlike"]'), reposted: !!select('[data-testid="unretweet"]'),
              bookmarked: !!select('[data-testid="removeBookmark"]')
            });
          }
          const viewer = profile(document.querySelector('a[data-testid="AppTabBar_Profile_Link"]'));
          const selectedTab = text(main.querySelector('[role="tab"][aria-selected="true"]')).slice(0, 60);
          const scroll = document.scrollingElement;
          return JSON.stringify({rows, videoIDs, viewer, selectedTab,
            empty: !!main.querySelector('[data-testid="emptyState"]'),
            offset: scroll?.scrollTop || 0,
            end: !!scroll && scroll.scrollTop + window.innerHeight >= scroll.scrollHeight - 4
          });
        })()
        """#
}

struct RenderedPost: Decodable {
    struct Photo: Decodable {
        let url: String
        let alt: String
    }
    let id: String
    let handle: String
    let name: String
    let verified: Bool
    let avatar: String?
    let date: String?
    let value: String
    let photos: [Photo]
    let context: String
    let replies: Int?
    let reposts: Int?
    let likes: Int?
    let liked: Bool
    let reposted: Bool
    let bookmarked: Bool

    static func image(_ string: String?) -> URL? {
        guard let string, let url = URL(string: string), url.scheme == "https", url.host == "pbs.twimg.com",
            url.user == nil, url.password == nil, url.port == nil,
            ["/media/", "/profile_images/", "/sticky/default_profile_images/"].contains(where: url.path.hasPrefix)
        else { return nil }
        return url
    }

    func post() -> Post {
        let author = Person(
            id: handle.lowercased(), name: name, username: handle, profileImageUrl: Self.image(avatar),
            verified: verified)
        let created = date.flatMap { date in
            (try? Date(date, strategy: .iso8601.time(includingFractionalSeconds: true)))
                ?? (try? Date(date, strategy: .iso8601))
        }
        let images = photos.compactMap { photo -> Attachment? in
            guard let url = Self.image(photo.url) else { return nil }
            return Attachment(image: url, alt: photo.alt.isEmpty ? nil : photo.alt)
        }
        return Post(
            id: id, author: author, text: value, date: created ?? .now,
            metrics: Counts(replyCount: replies, retweetCount: reposts, likeCount: likes),
            attachments: images, repostedBy: context.isEmpty ? nil : context)
    }
}
