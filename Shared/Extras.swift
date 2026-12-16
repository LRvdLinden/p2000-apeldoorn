import SwiftUI
import Observation
import CoreLocation

// A-Alerts extras (build 53): helicopter zones, display settings for the helicopter map, large incidents,
// rain radar and "Klopt deze melding niet?". Shared by all targets, so no UIKit here.

/// A zone for helicopter notifications: a push when a helicopter takes off, lands or flies into it.
struct HeliZone: Codable, Identifiable, Hashable, Sendable {
    static let maximum = 5
    var id: String = UUID().uuidString
    var naam: String
    var lat: Double
    var lon: Double
    /// Radius in km (1–25).
    var km: Double = 5

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

/// Display choices for helicopters that the shared (Sendable) model reads. Set by AppSettings.
enum HeliWeergave {
    nonisolated(unsafe) static var kleurPerToestel = false
    nonisolated(unsafe) static var luchtvaart = false

    /// Fixed colour per helicopter (same on all platforms and the website).
    static let palet: [String: UInt32] = [
        "lifeliner1": 0xE11D48, "lifeliner2": 0xF59E0B, "lifeliner3": 0x16A34A, "lifeliner4": 0x7C3AED,
        "lifeliner5": 0x0891B2,
    ]
    static func kleur(id: String, soort: String) -> Color? {
        guard kleurPerToestel else { return nil }
        if let hex = palet[id] { return Color(hex: hex) }
        // Police helicopters: shades of blue by number.
        let n = Int(id.filter(\.isNumber)) ?? 0
        let blauw: [UInt32] = [0x1D4ED8, 0x0EA5E9, 0x4F46E5, 0x0284C7, 0x2563EB, 0x6366F1]
        return Color(hex: blauw[n % blauw.count])
    }
}

extension Helikopter {
    /// Height in the chosen unit: "450 m" or "1.500 ft".
    var hoogteTekst: String {
        if opGrond { return L("Op de grond") }
        guard let ft = hoogteFt else { return "–" }
        if HeliWeergave.luchtvaart { return "\(Int((ft / 50).rounded() * 50).formatted()) ft" }
        return hoogteMeter.map { "\($0) m" } ?? "–"
    }
    /// Speed in the chosen unit: "240 km/u" or "130 kn".
    var snelheidTekst: String {
        guard let kt = snelheidKt else { return "–" }
        return HeliWeergave.luchtvaart ? "\(Int(kt.rounded())) kn" : Lf("%lld km/u", Int((kt * 1.852).rounded()))
    }
}

extension Melding {
    /// A large incident (same rule as the server): GRIP, scaling up, a (very) large or medium fire, or 10+ units.
    var isGrootIncident: Bool {
        if let g = grip, let n = Int(g), n > 0 { return true }
        // opschaling = size of the fire ("klein", "middel", "groot", "zeer groot"): only middel and up count.
        if let o = opschaling, o.range(of: "middel|groot|grip", options: [.regularExpression, .caseInsensitive]) != nil { return true }
        let tekst = [title, fullMelding ?? "", categorie ?? ""].joined(separator: " ")
        let pattern = #"\bGRIP\s*[1-5]\b|zeer\s+grote\s+brand|\bgrote\s+brand\b|middel\s*brand|\bopschaling\b|\bramp\b|\bCoPI\b|grootschalig|\bMMA\b|multi\s*trauma"#
        if tekst.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        return eenheden.count >= 10
    }
}

// MARK: - Rain radar

/// GET /v1/radar: the KNMI radar image of the Netherlands (refreshed every 5 minutes). 2.1.1: `tijd` (newest image) and
/// `frames` for the time bar (the last hour and the forecast for the next hour, old to new); without frames no time bar.
struct RadarInfo: Decodable, Sendable {
    struct BBox: Decodable, Sendable { let west, east, south, north: Double }
    let beschikbaar: Bool
    let bbox: BBox?
    let url: String?
    let tijd: Date?
    let frames: [RadarFrame]

    enum CodingKeys: String, CodingKey { case beschikbaar, bbox, url, tijd, frames }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        beschikbaar = ((try? c.decodeIfPresent(Bool.self, forKey: .beschikbaar)) ?? nil) ?? false
        bbox = (try? c.decodeIfPresent(BBox.self, forKey: .bbox)) ?? nil
        url = (try? c.decodeIfPresent(String.self, forKey: .url)) ?? nil
        tijd = ((try? c.decodeIfPresent(String.self, forKey: .tijd)) ?? nil).flatMap(Fmt.parseISO)
        frames = ((try? c.decodeIfPresent([RadarFrame].self, forKey: .frames)) ?? nil) ?? []
    }
}

@MainActor
@Observable
final class RadarStore {
    static let shared = RadarStore()
    private(set) var info: RadarInfo?
    /// The image on the map: the newest radar image, or the frame chosen on the time bar.
    private(set) var afbeelding: Image?
    private(set) var geladen: Date?
    /// Index in `info.frames` chosen on the time bar; nil = the newest image (live).
    private(set) var gekozen: Int?
    @ObservationIgnored private var bezig = false
    @ObservationIgnored private var nieuwste: Image?
    @ObservationIgnored private var cache: [String: Image] = [:]

    var frames: [RadarFrame] { info?.frames ?? [] }
    /// The frame that is the newest measured image (the last one that is not a forecast).
    var liveIndex: Int? { frames.lastIndex { !$0.verwachting } }

    /// Loads the newest image when the last one is older than 5 minutes.
    func vernieuw() async {
        guard !bezig, geladen.map({ Date.now.timeIntervalSince($0) > 290 }) ?? true else { return }
        bezig = true
        defer { bezig = false }
        guard let info = try? await P2000API.shared.getJSON("/v1/radar", as: RadarInfo.self) else { return }
        self.info = info
        if let g = gekozen, g >= info.frames.count { gekozen = nil }
        cache = cache.filter { k, _ in info.frames.contains { $0.url == k } }
        guard info.beschikbaar, let s = info.url, let img = await Self.laadBeeld(s) else { return }
        nieuwste = img
        geladen = .now
        if gekozen == nil { afbeelding = img }
    }

    /// Choose a frame on the time bar (nil = live). The image is fetched once and kept while the frame exists.
    func kies(_ index: Int?) async {
        gekozen = index
        guard let index, frames.indices.contains(index) else { afbeelding = nieuwste; return }
        let f = frames[index]
        if let img = cache[f.url] { afbeelding = img; return }
        guard let img = await Self.laadBeeld(f.url) else { return }
        cache[f.url] = img
        if gekozen == index { afbeelding = img }
    }

    private static func laadBeeld(_ s: String) async -> Image? {
        guard let url = URL(string: s), let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        #if canImport(UIKit)
        return UIImage(data: data).map { Image(uiImage: $0) }
        #elseif canImport(AppKit)
        return NSImage(data: data).map { Image(nsImage: $0) }
        #else
        return nil
        #endif
    }
}

// MARK: - "Klopt deze melding niet?"

enum FeedbackReden: String, CaseIterable, Identifiable {
    case locatie, dienst, prioriteit, dubbel, test, anders
    var id: String { rawValue }
    var label: String {
        switch self {
        case .locatie: return L("De plek klopt niet")
        case .dienst: return L("Verkeerde hulpdienst")
        case .prioriteit: return L("Verkeerde prioriteit")
        case .dubbel: return L("Dubbele melding")
        case .test: return L("Test- of proefalarm")
        case .anders: return L("Iets anders")
        }
    }
}

extension P2000API {
    func meldingFeedback(guid: String, reden: FeedbackReden, toelichting: String, plek: CLLocationCoordinate2D?) async throws {
        var body: [String: Any] = ["reden": reden.rawValue, "toelichting": toelichting, "platform": Self.platformNaam]
        if let plek { body["lat"] = plek.latitude; body["lon"] = plek.longitude }
        try await postJSON("v1/meldingen/\(guid)/feedback", body)
    }

    static var platformNaam: String {
        #if os(macOS)
        "macos"
        #elseif os(tvOS)
        "tvos"
        #elseif os(watchOS)
        "watchos"
        #else
        "ios"
        #endif
    }
}
