import Foundation

/// Tab Actueel (2.1.1): active warnings, liveblogs, news and traffic near you in one list.
/// Only existing data: WaarschuwingStore (/v1/waarschuwingen), NieuwsStore (/v1/nieuws) and /v1/verkeer (same as the map layer).
enum ActueelSoort: String, CaseIterable, Hashable, Sendable {
    case waarschuwingen, nieuws, verkeer
}

/// One card in the timeline under "Nu actief": a news item or a traffic item.
enum ActueelItem: Identifiable, Hashable {
    case nieuws(NieuwsItem)
    case verkeer(VerkeerItem)

    var id: String {
        switch self {
        case .nieuws(let n): "n:\(n.id)"
        case .verkeer(let v): "v:\(v.id)"
        }
    }

    var soort: ActueelSoort {
        switch self {
        case .nieuws: .nieuws
        case .verkeer: .verkeer
        }
    }

    /// Newest first: a liveblog by its last message, an article by its time, traffic by its start.
    var datum: Date {
        switch self {
        case .nieuws(let n): n.isLiveblog ? n.laatste : n.at
        case .verkeer(let v): v.startDatum ?? .distantPast
        }
    }
}

enum Actueel {
    /// News stays 30 days (the server delivers that; older items in a cache are left out).
    static let nieuwsDagen: Double = 30

    /// Active warnings for this user, newest first: the same filter as the pager and the Waarschuwingen view
    /// (`matchesList`: warning filter, places, Mijn buurt; AMBER Alert always, for everyone).
    @MainActor
    static func nuActief(_ s: AppSettings, _ items: [Waarschuwing]) -> [Waarschuwing] {
        items.filter { $0.isActief && s.matchesList($0) }.sorted { $0.start > $1.start }
    }

    /// Liveblogs, 112 Nieuws and police news (no separate weather articles: the KNMI warning is under "Nu actief").
    static func nieuws(_ items: [NieuwsItem], nu: Date = .now) -> [NieuwsItem] {
        let grens = nu.addingTimeInterval(-nieuwsDagen * 86400)
        return items.filter { n in
            guard n.isLiveblog || n.soort == .politie || n.soort == .regionaal else { return false }
            return (n.isLiveblog ? n.laatste : n.at) >= grens
        }
    }

    /// Accidents, closures, jams and breakdowns. No planned roadworks (also no closure for roadworks, nothing that
    /// starts later) and no speed cameras. Mijn buurt on: only what lies within the radius; otherwise the region the server gives.
    @MainActor
    static func verkeer(_ s: AppSettings, _ items: [VerkeerItem], nu: Date = .now) -> [VerkeerItem] {
        items.filter { v in
            guard v.soort != .werk else { return false }
            if v.soort == .afsluiting, v.titel.lowercased().contains("werkzaamheden") { return false }
            if let start = v.startDatum, start > nu.addingTimeInterval(60) { return false }
            return binnenStraal(s, v)
        }
    }

    /// Same rule as alerts (`withinRadius`): without Mijn buurt or without a centre everything passes.
    @MainActor
    static func binnenStraal(_ s: AppSettings, _ v: VerkeerItem) -> Bool {
        guard s.radiusEnabled, let c = s.radiusCenter else { return true }
        let km = s.radiusKmInGebruik
        if AppSettings.distanceKm(c.lat, c.lon, v.lat, v.lon) <= km { return true }
        // A jam or closure along a stretch: any point of the stretch within the radius counts.
        return (v.lijn ?? []).contains { $0.count == 2 && AppSettings.distanceKm(c.lat, c.lon, $0[1], $0[0]) <= km }
    }

    /// The timeline under "Nu actief", newest first.
    static func tijdlijn(nieuws: [NieuwsItem], verkeer: [VerkeerItem]) -> [ActueelItem] {
        (nieuws.map(ActueelItem.nieuws) + verkeer.map(ActueelItem.verkeer)).sorted { $0.datum > $1.datum }
    }
}

extension VerkeerStore {
    /// Traffic for Actueel: the same /v1/verkeer request as the map layer "Verkeer" with "Mijn regio"
    /// (for nationwide access the chosen area, exactly as the map). Kept apart so the map's choice of layer is untouched.
    func laadBuurt() async -> [VerkeerItem]? {
        guard let r = try? await P2000API.shared.getJSON("/v1/verkeer", query: Landelijk.query(.verkeer), as: VerkeerResponse.self) else { return nil }
        return r.items
    }
}
