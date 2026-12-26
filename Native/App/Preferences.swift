import SwiftUI
import UniformTypeIdentifiers

enum MiddleTab: String, CaseIterable, Codable {
    case mentions = "Mentions"
    case saved = "Bookmarks"
    case messages = "Messages"
    var icon: String {
        switch self {
        case .mentions: "bell"
        case .saved: "bookmark"
        case .messages: "envelope"
        }
    }
}

@Observable @MainActor
final class Preferences {
    static let flags = [
        "hide_retweets", "hide_quote_tweets", "hide_verified_tweets", "hide_tweet_button",
        "show_scroll_indicator", "no_tab_bar_hiding", "wide_timeline_margins", "restore_refresh_sounds",
        "square_avatars", "hide_blue_verified", "show_unrounded_counts", "show_account_location",
        "restore_twitter_names", "show_quote_numbers", "show_unrounded_quote_numbers",
        "hide_view_count", "hide_bookmark_button", "hide_media_previews", "show_poll_results",
        "restore_reply_context", "like_confirm", "tweet_confirm", "follow_confirm", "no_history",
        "always_open_safari", "strip_tracking_params", "block_link_tracking", "download_videos",
        "direct_save", "disable_double_tap_like", "force_tweet_full_frame", "tweet_to_image",
        "disable_rtl", "copy_profile_info", "hide_message_button",
    ]
    static let accentKey = "bh_color_theme_selectedColor"
    static let accents: [(String, Color)] = [
        ("Blue", .blue), ("Yellow", .yellow), ("Red", .red), ("Purple", .purple), ("Orange", .orange),
        ("Green", .green),
    ]
    static let timeouts = [0, 5, 10, 20, 30, 60]
    static let sorts = ["Default", "Relevant", "Recent", "Most Liked"]
    static let choices = [
        "undo_tweet_timeout": timeouts, "default_reply_sort": Array(sorts.indices),
        accentKey: Array(1...6), "native_appearance": Array(0...2), "native_text": Array(0...2),
    ]
    private let tabs: BHTNativeTabSelectionStore
    private let tabKey = "app-navigation-swiftui-tab_identifiers"
    private var tabLayouts = [String: [MiddleTab]]()

    func layout(for id: String) -> [MiddleTab] {
        if let cached = tabLayouts[id] { return cached }
        guard let data = tabs.data(forAccountID: id, settingsKey: tabKey),
            let order = try? JSONDecoder().decode([MiddleTab].self, from: data),
            order.count == MiddleTab.allCases.count, Set(order) == Set(MiddleTab.allCases)
        else { return MiddleTab.allCases }
        return order
    }

    func move(_ indices: IndexSet, to destination: Int, account id: String) {
        var order = layout(for: id)
        order.move(fromOffsets: indices, toOffset: destination)
        tabs.save(try? JSONEncoder().encode(order), forAccountID: id, settingsKey: tabKey)
        tabLayouts[id] = order
    }

    func resetTabs(for id: String) {
        tabs.save(nil, forAccountID: id, settingsKey: tabKey)
        tabLayouts[id] = MiddleTab.allCases
    }

    private let defaults: UserDefaults
    private var values: [String: Any] = [:]
    private let matcher: BHTTerminology

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        tabs = BHTNativeTabSelectionStore(userDefaults: defaults)
        let english = Bundle.main.path(forResource: "en", ofType: "lproj")
        func table(_ name: String) -> [String: String] {
            guard let english else { return [:] }
            return BHTLoadTerminologyTable(english + "/" + name + ".strings") ?? [:]
        }
        // Only app-owned English interface strings go through the English matcher.
        matcher = BHTTerminology(
            words: table("RenameWords"), phrases: table("RenamePhrases"), locale: Locale(identifier: "en"))
        for key in Self.flags + Array(Self.choices.keys) + ["sharing_domain", "padlock"] {
            values[key] = defaults.object(forKey: key)
        }
    }

    func enabled(_ key: String) -> Bool {
        (values[key] as? Bool) ?? (BHTSettings.setting(forKey: key)?["default"] as? Bool) ?? false
    }

    func number(_ key: String) -> Int {
        let fallback = (BHTSettings.setting(forKey: key)?["default"] as? Int) ?? Self.choices[key]?.first ?? 0
        guard let number = values[key] as? Int, Self.choices[key]?.contains(number) == true else {
            return fallback
        }
        return number
    }

    func set(_ key: String, _ value: Any?) {
        values[key] = value
        defaults.set(value, forKey: key)
    }

    func toggle(_ key: String) -> Binding<Bool> {
        Binding(get: { self.enabled(key) }, set: { self.set(key, $0) })
    }

    func choice(_ key: String) -> Binding<Int> {
        Binding(get: { self.number(key) }, set: { self.set(key, $0) })
    }

    var accent: Color { Self.accents[number(Self.accentKey) - 1].1 }
    var appearance: ColorScheme? { [nil, ColorScheme.light, .dark][number("native_appearance")] }
    var bodyFont: Font {
        [.body, .system(.body, design: .rounded), .system(.body, design: .serif)][number("native_text")]
    }
    var domain: String {
        guard let host = values["sharing_domain"] as? String, Self.valid(host) else { return "x.com" }
        return host
    }

    static func valid(_ host: String) -> Bool {
        host.count <= 253 && host.contains(".")
            && host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
                !$0.isEmpty && $0.count <= 63 && !$0.hasPrefix("-") && !$0.hasSuffix("-")
                    && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            }
    }

    func term(_ source: String) -> String {
        guard enabled("restore_twitter_names"), let edits = matcher.edits(for: source) else { return source }
        let result = NSMutableString(string: source)
        for edit in edits.reversed() {
            if let range = edit["range"] as? NSValue, let replacement = edit["repl"] as? String {
                result.replaceCharacters(in: range.rangeValue, with: replacement)
            }
        }
        return result as String
    }

    func destination(_ link: URL, expansions: [String: String]) -> URL {
        var url = link
        if enabled("block_link_tracking"), link.host?.lowercased() == "t.co",
            let target = expansions[link.absoluteString], let expanded = URL(string: target), IsWebURL(expanded)
        {
            url = expanded
        }
        return enabled("strip_tracking_params") ? URLByStrippingTrackingParameters(url) ?? url : url
    }

    func reset() {
        for key in Self.flags + Array(Self.choices.keys) + ["sharing_domain"] { set(key, nil) }
    }

    // Only portable UI preferences travel between installs. Never import device lock or account data.
    func export() throws -> Data {
        var settings: [String: Any] = ["sharing_domain": domain]
        for key in Self.flags { settings[key] = enabled(key) }
        for key in Self.choices.keys { settings[key] = number(key) }
        return try JSONSerialization.data(
            withJSONObject: [
                "format": "neofreebird-settings", "formatVersion": 1,
                "exportedBy": "NeoFreeBird iOS", "exportedAt": Date.now.ISO8601Format(), "settings": settings,
            ], options: [.prettyPrinted, .sortedKeys])
    }

    @discardableResult
    func apply(_ data: Data) throws -> Int {
        guard data.count <= 512_000, let file = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            file["format"] as? String == "neofreebird-settings", file["formatVersion"] as? Int == 1,
            let settings = file["settings"] as? [String: Any]
        else {
            throw ClientError("Choose a NeoFreeBird settings file.")
        }
        var changes = [String: Any]()
        for (key, raw) in settings {
            if let value = raw as? NSNumber {
                let boolean = CFGetTypeID(value) == CFBooleanGetTypeID()
                if Self.flags.contains(key), boolean { changes[key] = value.boolValue }
                if !boolean, Self.choices[key]?.contains(value.intValue) == true,
                    value.doubleValue == Double(value.intValue)
                {
                    changes[key] = value.intValue
                }
            }
            if key == "sharing_domain", let domain = raw as? String, Self.valid(domain) { changes[key] = domain }
        }
        guard !changes.isEmpty else { throw ClientError("No supported preferences were found.") }
        for (key, value) in changes { set(key, value) }
        return changes.count
    }
}

struct SettingsFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
