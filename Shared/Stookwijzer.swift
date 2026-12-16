import SwiftUI
import MapKit

// Stookwijzer (2.1.1): the RIVM wood-burning advice per 4-digit postcode, as a map layer, a card in Actueel and a push.
// Formats: GET /v1/stookwijzer (one place) and /v1/stookwijzer/kaart (GeoJSON of the orange and red areas).

/// The advice for one place, with the forecast in blocks of 6 hours.
struct StookAdvies: Decodable, Sendable, Identifiable {
    struct Blok: Decodable, Sendable, Identifiable, Hashable {
        let code: String
        let van: Date
        let tot: Date
        let definitief: Bool
        var id: Date { van }
        enum CodingKeys: String, CodingKey { case code, van, tot, definitief }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            code = ((try? c.decodeIfPresent(String.self, forKey: .code)) ?? nil) ?? "geel"
            van = ((try? c.decodeIfPresent(String.self, forKey: .van)) ?? nil).flatMap(Fmt.parseISO) ?? .now
            tot = ((try? c.decodeIfPresent(String.self, forKey: .tot)) ?? nil).flatMap(Fmt.parseISO) ?? .now
            definitief = ((try? c.decodeIfPresent(Bool.self, forKey: .definitief)) ?? nil) ?? true
        }
    }
    struct Advies: Decodable, Sendable {
        let code: String
        let tekst: String?
        let geldigTot: Date?
        enum CodingKeys: String, CodingKey { case code, tekst, geldigTot = "geldig_tot" }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            code = ((try? c.decodeIfPresent(String.self, forKey: .code)) ?? nil) ?? "geel"
            tekst = (try? c.decodeIfPresent(String.self, forKey: .tekst)) ?? nil
            geldigTot = ((try? c.decodeIfPresent(String.self, forKey: .geldigTot)) ?? nil).flatMap(Fmt.parseISO)
        }
    }

    let beschikbaar: Bool
    let pc4: String?
    let plaats: String?
    let advies: Advies?
    let verwachting: [Blok]
    let windBft: Int?
    let bijgewerkt: Date?
    let link: URL?
    var id: String { pc4 ?? plaats ?? "?" }

    enum CodingKeys: String, CodingKey { case beschikbaar, pc4, plaats, advies, verwachting, bijgewerkt, link, windBft = "wind_bft" }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        beschikbaar = ((try? c.decodeIfPresent(Bool.self, forKey: .beschikbaar)) ?? nil) ?? true
        pc4 = (try? c.decodeIfPresent(String.self, forKey: .pc4)) ?? nil
        plaats = (try? c.decodeIfPresent(String.self, forKey: .plaats)) ?? nil
        advies = (try? c.decodeIfPresent(Advies.self, forKey: .advies)) ?? nil
        verwachting = ((try? c.decodeIfPresent([Blok].self, forKey: .verwachting)) ?? nil) ?? []
        windBft = (try? c.decodeIfPresent(Int.self, forKey: .windBft)) ?? nil
        bijgewerkt = ((try? c.decodeIfPresent(String.self, forKey: .bijgewerkt)) ?? nil).flatMap(Fmt.parseISO)
        link = ((try? c.decodeIfPresent(String.self, forKey: .link)) ?? nil).flatMap(URL.init(string:))
    }

    var code: String { advies?.code ?? verwachting.first?.code ?? "geel" }
}

enum Stookwijzer {
    static func kleur(_ code: String) -> Color {
        switch code {
        case "rood": return Color(hex: 0xE3001B)
        case "oranje": return Color(hex: 0xF28C28)
        default: return Color(hex: 0xF7C600)
        }
    }
    static func codeTekst(_ code: String) -> String {
        switch code {
        case "rood": return L("Code rood")
        case "oranje": return L("Code oranje")
        default: return L("Code geel")
        }
    }
    static func uitleg(_ code: String) -> String {
        switch code {
        case "rood": return L("Stook geen hout. De rook geeft nu veel overlast en is slecht voor de gezondheid.")
        case "oranje": return L("Liever niet stoken. De rook kan overlast geven voor mensen in de buurt.")
        default: return L("Je kunt stoken. Houd rekening met je buren en stook alleen droog hout.")
        }
    }
    /// "do 21:00–03:00"
    static func blokTekst(_ b: StookAdvies.Blok) -> String {
        "\(b.van.formatted(.dateTime.weekday(.abbreviated))) \(Fmt.time(b.van))–\(Fmt.time(b.tot))"
    }

    static func laad(_ query: [String: String]) async -> StookAdvies? {
        try? await P2000API.shared.getJSON("/v1/stookwijzer", query: query, as: StookAdvies.self)
    }
}

/// Instellingen › Waarschuwingen › Stookwijzer: kept on this device (the server gets it with the push registration).
@MainActor
@Observable
final class StookwijzerInstelling {
    static let shared = StookwijzerInstelling()
    private let d = AppGroup.defaults

    var aan: Bool { didSet { bewaar() } }
    /// Mijn locatie (the last known location of this device) instead of a chosen place.
    var mijnLocatie: Bool { didSet { bewaar() } }
    var naam: String { didSet { bewaar() } }
    var lat: Double { didSet { bewaar() } }
    var lon: Double { didSet { bewaar() } }
    /// "oranje" or "rood".
    var vanaf: String { didSet { bewaar() } }
    var opgeheven: Bool { didSet { bewaar() } }
    /// The advice now for the chosen place (for the card in Actueel and the settings screen).
    private(set) var advies: StookAdvies?
    @ObservationIgnored private var laden = true

    private init() {
        aan = d.bool(forKey: "stook.aan")
        mijnLocatie = d.object(forKey: "stook.locatie") as? Bool ?? false
        naam = d.string(forKey: "stook.naam") ?? "Apeldoorn"
        lat = d.object(forKey: "stook.lat") as? Double ?? Config.center.lat
        lon = d.object(forKey: "stook.lon") as? Double ?? Config.center.lon
        vanaf = d.string(forKey: "stook.vanaf") ?? "oranje"
        opgeheven = d.object(forKey: "stook.opgeheven") as? Bool ?? true
        laden = false
    }

    private func bewaar() {
        guard !laden else { return }
        d.set(aan, forKey: "stook.aan"); d.set(mijnLocatie, forKey: "stook.locatie"); d.set(naam, forKey: "stook.naam")
        d.set(lat, forKey: "stook.lat"); d.set(lon, forKey: "stook.lon"); d.set(vanaf, forKey: "stook.vanaf"); d.set(opgeheven, forKey: "stook.opgeheven")
        AppSettings.shared.onNotificationSettingsChanged?()
    }

    /// The spot in use: the chosen place, or the last known location of this device.
    var plek: (lat: Double, lon: Double) {
        let s = AppSettings.shared
        if mijnLocatie, s.currentLat != 0 { return (s.currentLat, s.currentLon) }
        return (lat, lon)
    }
    var plaatsNaam: String { advies?.plaats ?? naam }

    func vernieuw() async {
        let p = plek
        if let a = await Stookwijzer.laad(["lat": String(p.lat), "lon": String(p.lon)]), a.beschikbaar {
            advies = a
        } else if let a = await Stookwijzer.laad(["plaats": "Apeldoorn"]), a.beschikbaar {
            // No advice for the spot: the working area.
            advies = a
        }
        geladen = .now
    }

    @ObservationIgnored private var geladen: Date?
    /// Refreshed together with the warnings (like KNMI), at most every 10 minutes.
    func vernieuwAlsNodig() async {
        guard aan, geladen.map({ Date.now.timeIntervalSince($0) > 600 }) ?? true else { return }
        await vernieuw()
    }

    /// For Alle waarschuwingen and the bar at the top of the pager: only code orange or red, only with the switch on,
    /// and only when the warning filter lets "stookwijzer" through.
    func waarschuwing(_ s: AppSettings) -> StookAdvies? {
        guard aan, let a = advies, a.code == "oranje" || a.code == "rood" else { return nil }
        guard s.waarschuwingFilter.isEmpty || s.waarschuwingFilter.contains("stookwijzer") else { return nil }
        return a
    }

    /// For POST /v1/devices (settings.stookwijzer); `aan: false` switches the push off on the server.
    var pushVeld: [String: Any] {
        let p = plek
        var v: [String: Any] = ["aan": aan, "lat": p.lat, "lon": p.lon, "naam": plaatsNaam, "vanaf": vanaf, "opgeheven": opgeheven]
        if let pc4 = advies?.pc4 { v["pc4"] = pc4 }
        return v
    }
}

/// The orange and red areas for the map layer (GET /v1/stookwijzer/kaart).
@MainActor
@Observable
final class StookwijzerKaartStore {
    static let shared = StookwijzerKaartStore()
    struct Vlak: Identifiable {
        let id: String
        let pc4: String
        let code: String
        let ringen: [[CLLocationCoordinate2D]]
        var midden: CLLocationCoordinate2D {
            let r = ringen.max(by: { $0.count < $1.count }) ?? []
            guard !r.isEmpty else { return CLLocationCoordinate2D(latitude: 0, longitude: 0) }
            return CLLocationCoordinate2D(latitude: r.map(\.latitude).reduce(0, +) / Double(r.count),
                                          longitude: r.map(\.longitude).reduce(0, +) / Double(r.count))
        }
    }
    private(set) var vlakken: [Vlak] = []
    private(set) var geladen: Date?

    private struct GeoJSON: Decodable {
        struct Feature: Decodable {
            struct Props: Decodable { let pc4: String?; let code: String? }
            struct Geometry: Decodable {
                let type: String
                let coordinates: Coords
            }
            let properties: Props?
            let geometry: Geometry?
        }
        let features: [Feature]?
    }
    /// Polygon ([[[lon, lat]]]) or MultiPolygon ([[[[lon, lat]]]]).
    fileprivate enum Coords: Decodable {
        case polygon([[[Double]]]), multi([[[[Double]]]])
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let p = try? c.decode([[[Double]]].self) { self = .polygon(p) } else { self = .multi((try? c.decode([[[[Double]]]].self)) ?? []) }
        }
        var ringen: [[[Double]]] {
            switch self {
            case .polygon(let p): return p
            case .multi(let m): return m.flatMap { $0 }
            }
        }
    }

    func laad(force: Bool = false) async {
        guard force || geladen.map({ Date.now.timeIntervalSince($0) > 900 }) ?? true else { return }
        guard let g = try? await P2000API.shared.getJSON("/v1/stookwijzer/kaart", as: GeoJSON.self) else { return }
        geladen = .now
        vlakken = (g.features ?? []).enumerated().compactMap { i, f in
            guard let code = f.properties?.code, let geo = f.geometry else { return nil }
            let ringen = geo.coordinates.ringen.map { $0.compactMap { $0.count >= 2 ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil } }.filter { $0.count >= 3 }
            guard !ringen.isEmpty else { return nil }
            return Vlak(id: "\(f.properties?.pc4 ?? "?")-\(i)", pc4: f.properties?.pc4 ?? "", code: code, ringen: ringen)
        }
    }
}

/// "Code oranje" badge in the colour of the code.
struct StookBadge: View {
    let code: String
    var body: some View {
        Text(Stookwijzer.codeTekst(code))
            .font(AppFont.body(12, .bold, relativeTo: .caption))
            .foregroundStyle(code == "geel" ? Color.black : Color.white)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Stookwijzer.kleur(code), in: Capsule())
    }
}

/// The forecast in blocks of 6 hours: a coloured bar per block with the time.
struct StookVerwachting: View {
    let blokken: [StookAdvies.Blok]
    var body: some View {
        HStack(spacing: 6) {
            ForEach(blokken) { b in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 4).fill(Stookwijzer.kleur(b.code).opacity(b.definitief ? 1 : 0.55)).frame(height: 10)
                    Text(Fmt.time(b.van)).font(AppFont.body(11, relativeTo: .caption2)).foregroundStyle(.secondary).monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Stookwijzer.blokTekst(b)): \(Stookwijzer.codeTekst(b.code))")
            }
        }
    }
}

/// Tapped area on the map (or the card in Actueel): postcode, place, code, advice, forecast and a link.
struct StookVel: View {
    let advies: StookAdvies
    var onClose: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Stookwijzer")).font(AppFont.body(14, .semibold)).foregroundStyle(.secondary)
                        Text([advies.pc4, advies.plaats].compactMap { $0 }.joined(separator: " · ")).font(AppFont.heading(26))
                    }
                    Spacer()
                    Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel(L("Sluit"))
                }
                StookBadge(code: advies.code)
                Text(advies.advies?.tekst ?? Stookwijzer.uitleg(advies.code)).font(AppFont.body(16)).fixedSize(horizontal: false, vertical: true)
                if !advies.verwachting.isEmpty {
                    Text(L("Verwachting per 6 uur")).font(AppFont.heading(18)).padding(.top, 4)
                    StookVerwachting(blokken: advies.verwachting)
                }
                VStack(alignment: .leading, spacing: 6) {
                    if let b = advies.bijgewerkt {
                        Text(Lf("Bijgewerkt %@", b.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).hour().minute())))
                    }
                    Text(L("Bron: RIVM Stookwijzer."))
                    Link(L("Meer op atlasleefomgeving.nl/stookwijzer"), destination: advies.link ?? URL(string: "https://www.atlasleefomgeving.nl/stookwijzer")!)
                }
                .font(AppFont.body(13)).foregroundStyle(.secondary)
            }
            .padding(22)
        }
    }
}

/// Compact card at the top of Actueel: "Stookwijzer Apeldoorn: code oranje" with the forecast.
struct StookKaartje: View {
    let advies: StookAdvies
    let plaats: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "smoke.fill").foregroundStyle(Stookwijzer.kleur(advies.code))
                Text(Lf("Stookwijzer %@: %@", plaats, Stookwijzer.codeTekst(advies.code).lowercased()))
                    .font(AppFont.body(15, .semibold)).foregroundStyle(.primary).lineLimit(2)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            if !advies.verwachting.isEmpty { StookVerwachting(blokken: advies.verwachting) }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Stookwijzer.kleur(advies.code).opacity(0.5), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

extension StookAdvies {
    /// "16:00–22:00" (the current block, local time).
    var tijdvak: String? {
        guard let b = verwachting.first else { return nil }
        return "\(Fmt.time(b.van))–\(Fmt.time(b.tot))"
    }
    /// "ook morgen 06:00–12:00": the next block that is orange or red too (after the current one).
    var ookTekst: String? {
        guard let b = verwachting.dropFirst().first(where: { $0.code == "oranje" || $0.code == "rood" }) else { return nil }
        let dag = Calendar.current.isDateInToday(b.van) ? L("vandaag") : Calendar.current.isDateInTomorrow(b.van) ? L("morgen") : b.van.formatted(.dateTime.weekday(.wide))
        return Lf("ook %@ %@–%@", dag, Fmt.time(b.van), Fmt.time(b.tot))
    }
    /// "Stookwijzer Apeldoorn: code oranje"
    func titel(_ plaats: String) -> String {
        Lf("Stookwijzer %@: %@", plaats, Stookwijzer.codeTekst(code).lowercased())
    }
    var regel: String { [tijdvak, ookTekst].compactMap { $0 }.joined(separator: " · ") }
}

/// The bar at the top of the pager while the advice is orange or red (like a KNMI code), in the colour of the code.
struct StookBalk: View {
    let advies: StookAdvies
    let plaats: String
    var open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "smoke.fill").font(.title3.weight(.semibold)).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(advies.titel(plaats)).font(AppFont.body(15, .bold, relativeTo: .subheadline))
                    if !advies.regel.isEmpty { Text(advies.regel).font(AppFont.body(12, .regular, relativeTo: .caption)) }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).opacity(0.7)
            }
            .foregroundStyle(Color.white)
            .padding(12)
            .background(Stookwijzer.kleur(advies.code), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("Open het stookadvies"))
    }
}

/// One row in Alle waarschuwingen: icon, "Stookwijzer Apeldoorn: code oranje", the time slot.
struct StookRij: View {
    let advies: StookAdvies
    let plaats: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "smoke.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 36, height: 36).background(Stookwijzer.kleur(advies.code), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(advies.titel(plaats)).font(.subheadline.weight(.semibold)).foregroundStyle(Stookwijzer.kleur(advies.code))
                Text(advies.advies?.tekst ?? Stookwijzer.uitleg(advies.code)).font(.body).lineLimit(3)
                if !advies.regel.isEmpty { Text(advies.regel).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
