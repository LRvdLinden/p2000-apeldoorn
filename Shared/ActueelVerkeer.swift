import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Tab Actueel (2.1.1, was Nieuws): the news list as before, with traffic near you between the articles.
/// One row of the list: an article or a traffic item.
enum ActueelRegel: Identifiable, Hashable {
    case nieuws(NieuwsItem)
    case verkeer(VerkeerItem)

    var id: String {
        switch self {
        case .nieuws(let n): "n:\(n.id)"
        case .verkeer(let v): "v:\(v.id)"
        }
    }

    /// Newest first: an article by its last update (as the server sorts), traffic by its start.
    var datum: Date {
        switch self {
        case .nieuws(let n): n.laatste
        case .verkeer(let v): v.startDatum ?? .distantPast
        }
    }

    /// Articles in server order with the traffic items sorted in by time.
    static func lijst(nieuws: [NieuwsItem], verkeer: [VerkeerItem]) -> [ActueelRegel] {
        (nieuws.map(ActueelRegel.nieuws) + verkeer.map(ActueelRegel.verkeer)).sorted { $0.datum > $1.datum }
    }
}

enum ActueelVerkeer {
    /// Accidents, closures, jams and breakdowns from /v1/verkeer (the same data as the map layer). No roadworks
    /// (also no closure for roadworks, nothing that starts later) and no speed cameras. Mijn buurt on: only within the radius.
    @MainActor
    static func filter(_ s: AppSettings, _ items: [VerkeerItem], nu: Date = .now) -> [VerkeerItem] {
        items.filter { v in
            guard v.soort != .werk else { return false }
            if v.soort == .afsluiting, v.titel.lowercased().contains("werkzaamheden") { return false }
            if let start = v.startDatum, start > nu.addingTimeInterval(60) { return false }
            return binnenStraal(s, v)
        }
    }

    /// Same rule as alerts (`withinRadius`): without Mijn buurt or without a centre everything passes.
    /// A jam or closure along a stretch counts when any point of the stretch lies within the radius.
    @MainActor
    static func binnenStraal(_ s: AppSettings, _ v: VerkeerItem) -> Bool {
        guard s.radiusEnabled, let c = s.radiusCenter else { return true }
        let km = s.radiusKmInGebruik
        if AppSettings.distanceKm(c.lat, c.lon, v.lat, v.lon) <= km { return true }
        return (v.lijn ?? []).contains { $0.count == 2 && AppSettings.distanceKm(c.lat, c.lon, $0[1], $0[0]) <= km }
    }

    /// "A1 richting Amersfoort · Apeldoorn · 2,4 km · +4 min"
    static func regel(_ v: VerkeerItem) -> String {
        [v.kop ?? v.weg, v.plaats, v.fileTekst].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }
}

extension VerkeerStore {
    /// Traffic for Actueel: the same /v1/verkeer request as the map layer "Verkeer" with "Mijn regio"
    /// (for nationwide access the chosen area, exactly as the map). Kept apart so the map's layer choice is untouched.
    func laadBuurt() async -> [VerkeerItem]? {
        guard let r = try? await P2000API.shared.getJSON("/v1/verkeer", query: Landelijk.query(.verkeer), as: VerkeerResponse.self) else { return nil }
        return r.items
    }
}

extension VerkeerItem.Soort {
    /// The banner of this kind in Actueel ("banner_verkeer_ongeval" …), else the general traffic banner, else nil
    /// (then the coloured block with the icon). The files can be replaced without code changes.
    var banner: String? {
        for naam in ["banner_verkeer_\(rawValue)", "banner_verkeer_verkeer"] where Self.bestaat(naam) { return naam }
        return nil
    }
    private static func bestaat(_ naam: String) -> Bool {
        #if canImport(UIKit)
        return UIImage(named: naam) != nil
        #elseif canImport(AppKit)
        return NSImage(named: naam) != nil
        #else
        return false
        #endif
    }
}

/// Traffic image in Actueel: the banner of its kind, or the coloured block with the round icon.
struct VerkeerBeeld: View {
    let item: VerkeerItem
    var iconGrootte: CGFloat = 34
    var iconOffset: CGFloat = 0
    var body: some View {
        Group {
            if let b = item.soort.banner {
                Image(b).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [item.soort.kleur, item.soort.kleur.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay { VerkeerIcon(soort: item.soort, size: iconGrootte).offset(y: iconOffset) }
            }
        }
        .accessibilityHidden(true)
    }
}
