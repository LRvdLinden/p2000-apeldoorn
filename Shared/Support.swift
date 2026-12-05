import Foundation
import SwiftUI
import CryptoKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Localisation

/// Looks up a string in Localizable.xcstrings (Dutch is the source language).
func L(_ key: String) -> String {
    String(localized: String.LocalizationValue(key))
}

/// Localised format string, e.g. `Lf("%lld min geleden", 5)`.
func Lf(_ key: String, _ args: CVarArg...) -> String {
    String(format: L(key), locale: Locale.current, arguments: args)
}

enum Config {
    /// Access key of the A-Alerts API (from Secrets.xcconfig through Info.plist; empty when it is not set).
    static let apiKey: String = {
        let k = Bundle.main.object(forInfoDictionaryKey: "AALERTS_KEY") as? String ?? ""
        return k.contains("$(") ? "" : k
    }()
    /// Signed token for the header X-AAlerts-Token (soort a, valid 10 minutes); nil when there is no key.
    static func apiToken(now: Date = .now) -> String? {
        guard !apiKey.isEmpty else { return nil }
        let basis = "a.\(Int(now.timeIntervalSince1970))"
        let mac = HMAC<SHA256>.authenticationCode(for: Data(basis.utf8), using: SymmetricKey(data: Data(apiKey.utf8)))
        return basis + "." + mac.map { String(format: "%02x", $0) }.joined()
    }
    /// The token for a request: signed with the key in the app, or, when the app has no key
    /// (built without Secrets.xcconfig), the website token from a-alerts.nl/token.php, kept until just before it expires.
    static func geldigToken() async -> String? {
        if let t = apiToken() { return t }
        return await WebToken.shared.token()
    }
    /// Own backend: api.a-alerts.nl (replaces the Cloudflare Worker of worker/). The app does not use the website.
    static let apiBase: URL = {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "P2000APIURL") as? String,
           raw.hasPrefix("http"), !raw.contains("$("), let url = URL(string: raw) {
            return url
        }
        return URL(string: "https://api.a-alerts.nl")!
    }()
    /// The former backend. Only used once, to sign this device off there, so it never gets a push twice.
    static let oudeApiBase = URL(string: "https://p2000-apeldoorn-api.lrvdlinden.workers.dev")!
    static let website = URL(string: "https://a-alerts.nl")!
    static let whatsapp = URL(string: "https://chat.whatsapp.com/IgZ5zvVTD25Getrk91nIMf")!
    static let pixelForges = URL(string: "https://pixelforges.nl")!
    static let source = URL(string: "https://p2000.page")!
    /// App Store ID of A-Alerts ("Schrijf een recensie" opens the review page of the Dutch App Store).
    static let appStoreID = "6829732272"

    /// Language the UI is shown in (only languages the app ships).
    static var uiLanguage: String { Bundle.main.preferredLocalizations.first ?? "nl" }

    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0" }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1" }

    /// The 26 A-Alerts places: municipality of Apeldoorn + Teuge (see Werkgebied.json).
    static var plaatsen: [String] { Werkgebied.shared.namen }
    /// Grouped as in the settings: places and villages, then hamlets.
    static var plaatsGroepen: [(titel: String, opties: [String])] {
        let w = Werkgebied.shared.plaatsen
        return [(L("Plaatsen en dorpen"), w.filter { $0.groep == "plaats" }.map(\.naam)),
                (L("Buurtschappen"), w.filter { $0.groep != "plaats" }.map(\.naam))]
    }
    static let prioriteiten = ["A0", "A1", "A2", "B1", "B2", "B3", "P1", "P2", "P3"]
    static let center = (lat: 52.2112, lon: 5.9699)
}

// MARK: - Formatting

enum Fmt {
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parseISO(_ s: String) -> Date? {
        if let d = isoFrac.date(from: s) ?? iso.date(from: s) { return d }
        // Some sources store dates without timezone ("2026-11-02T10:55:16.525000") – these are UTC.
        let trimmed = String(s.prefix(19))
        return iso.date(from: trimmed + "Z")
    }

    static func isoString(_ d: Date) -> String { isoFrac.string(from: d) }

    static func time(_ d: Date) -> String { d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }

    static func dayTime(_ d: Date) -> String {
        d.formatted(.dateTime.weekday(.wide).day().month(.wide).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    static func dayHeader(_ d: Date) -> String {
        let s = d.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// "25 min geleden", "1 uur, 10 min geleden" – like the website.
    static func ago(_ d: Date, now: Date = .now) -> String {
        let secs = max(0, Int(now.timeIntervalSince(d)))
        let mins = secs / 60
        if mins < 1 { return L("Zojuist") }
        if mins < 60 { return Lf("%lld min geleden", mins) }
        let hours = mins / 60
        if hours < 24 { return Lf("%lld uur, %lld min geleden", hours, mins % 60) }
        let days = hours / 24
        return days == 1 ? L("Gisteren") : Lf("%lld dagen geleden", days)
    }

    /// Short variant for the watch and compact rows.
    static func agoShort(_ d: Date, now: Date = .now) -> String {
        let mins = max(0, Int(now.timeIntervalSince(d))) / 60
        if mins < 1 { return L("nu") }
        if mins < 60 { return Lf("%lld min", mins) }
        let hours = mins / 60
        if hours < 24 { return Lf("%lld uur", hours) }
        return Lf("%lld d", hours / 24)
    }

    static func distance(_ meters: Double) -> String {
        let m = Measurement(value: meters, unit: UnitLength.meters)
        if meters < 1000 {
            return m.formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
        }
        return m.converted(to: .kilometers).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
    }
}

// MARK: - Colours

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// A colour with a dark-mode variant.
    init(light: UInt32, dark: UInt32) {
        #if canImport(UIKit) && !os(watchOS)
        self.init(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
        #elseif canImport(AppKit)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(Color(hex: isDark ? dark : light))
        })
        #else
        self.init(hex: dark)
        #endif
    }
}

enum Theme {
    /// A-Alerts red (website buttons / app icon).
    static let red = Color(hex: 0xDC2626)
    static let redDeep = Color(hex: 0xB0001A)
    static let iconRed = Color(hex: 0xD0021E)
    static let online = Color(hex: 0x22C55E)
}


/// Fallback token for builds without the app key: the same token the website uses (soort w, about 2 hours).
actor WebToken {
    static let shared = WebToken()
    private var waarde: String?
    private var tot = Date.distantPast
    private var bezig: Task<String?, Never>?

    func token() async -> String? {
        if let waarde, Date.now < tot { return waarde }
        if let bezig { return await bezig.value }
        let taak = Task<String?, Never> {
            guard let url = URL(string: "https://a-alerts.nl/token.php") else { return nil }
            var req = URLRequest(url: url)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.timeoutInterval = 15
            guard let antwoord = try? await URLSession.shared.data(for: req),
                  (antwoord.1 as? HTTPURLResponse)?.statusCode == 200,
                  let obj = try? JSONSerialization.jsonObject(with: antwoord.0) as? [String: Any],
                  let t = obj["t"] as? String, !t.isEmpty else { return nil }
            let ttl = (obj["ttl"] as? Double) ?? 3600
            await self.bewaar(t, geldig: max(60, ttl - 300))
            return t
        }
        bezig = taak
        let t = await taak.value
        bezig = nil
        return t
    }

    private func bewaar(_ t: String, geldig: Double) {
        waarde = t
        tot = Date.now.addingTimeInterval(geldig)
    }
}
