import SwiftUI
import Observation
import CoreLocation

// Traffic layer on the map (GET /v1/verkeer): closures, roadworks, accidents, breakdowns and traffic jams in the
// region from the NDW open data (Rijkswaterstaat, provinces and municipalities), and the fixed speed cameras from
// OpenStreetMap. The server reads them from the separate A-Alerts verkeer service.

struct VerkeerItem: Decodable, Identifiable, Hashable, Sendable {
    enum Soort: String, Decodable, Sendable, CaseIterable { case ongeval, afsluiting, file, pech, werk, omleiding, verkeer }

    let id: String
    let soort: Soort
    let titel: String
    let opmerking: String?
    let bron: String?
    let start: String?
    let einde: String?
    let lat: Double
    let lon: Double
    let lijn: [[Double]]?
    let vertragingMin: Int?
    let lengteKm: Double?
    let weg: String?
    let plaats: String?
    /// "A1 richting Amersfoort" (or the street), "tussen afrit 22 Twello en afrit 18 Kootwijk".
    let kop: String?
    let traject: String?
    let oorzaak: String?
    let toelichting: [String]
    let rijstrokenOpen: Int?
    let rijstrokenTotaal: Int?
    let maxSnelheid: Int?
    let hinder: Int?
    let omleiding: Bool
    let infoURL: URL?
    let tijdvakken: [[String]]

    struct Rijstroken: Decodable { let open: Int?; let totaal: Int? }
    enum CodingKeys: String, CodingKey {
        case id, soort, titel, opmerking, bron, start, einde, lat, lon, lijn, weg, plaats, kop, traject, oorzaak, toelichting, rijstroken, hinder, omleiding, tijdvakken
        case vertragingMin = "vertraging_min", lengteKm = "lengte_km", maxSnelheid = "max_snelheid", infoURL = "info_url"
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        soort = (try? c.decode(Soort.self, forKey: .soort)) ?? .verkeer  // unknown kind: the general traffic icon (2.1.1)
        titel = (try? c.decode(String.self, forKey: .titel)) ?? ""
        opmerking = try? c.decodeIfPresent(String.self, forKey: .opmerking)
        bron = try? c.decodeIfPresent(String.self, forKey: .bron)
        start = try? c.decodeIfPresent(String.self, forKey: .start)
        einde = try? c.decodeIfPresent(String.self, forKey: .einde)
        lat = try c.decode(Double.self, forKey: .lat)
        lon = try c.decode(Double.self, forKey: .lon)
        lijn = try? c.decodeIfPresent([[Double]].self, forKey: .lijn)
        vertragingMin = try? c.decodeIfPresent(Int.self, forKey: .vertragingMin)
        lengteKm = try? c.decodeIfPresent(Double.self, forKey: .lengteKm)
        weg = try? c.decodeIfPresent(String.self, forKey: .weg)
        plaats = try? c.decodeIfPresent(String.self, forKey: .plaats)
        kop = try? c.decodeIfPresent(String.self, forKey: .kop)
        traject = try? c.decodeIfPresent(String.self, forKey: .traject)
        oorzaak = try? c.decodeIfPresent(String.self, forKey: .oorzaak)
        toelichting = (try? c.decodeIfPresent([String].self, forKey: .toelichting)) ?? []
        let r = try? c.decodeIfPresent(Rijstroken.self, forKey: .rijstroken)
        rijstrokenOpen = r?.open; rijstrokenTotaal = r?.totaal
        maxSnelheid = try? c.decodeIfPresent(Int.self, forKey: .maxSnelheid)
        hinder = try? c.decodeIfPresent(Int.self, forKey: .hinder)
        omleiding = (try? c.decodeIfPresent(Bool.self, forKey: .omleiding)) ?? false
        infoURL = (try? c.decodeIfPresent(String.self, forKey: .infoURL)).flatMap { URL(string: $0) }
        tijdvakken = (try? c.decodeIfPresent([[String]].self, forKey: .tijdvakken)) ?? []
    }

    /// Road and direction, or the street, or the kind.
    var kopTekst: String { kop ?? weg ?? titelLokaal }
    /// "Rijstrook dicht voor werkzaamheden · tussen … en …"
    var watTekst: String? {
        let w = [kop != nil || weg != nil ? titelLokaal : nil, traject, plaats].compactMap { $0?.isEmpty == false ? $0 : nil }
        return w.isEmpty ? nil : w.joined(separator: " · ")
    }
    /// "1 van 2 rijstroken open · max. 70 km/u · omleiding ingesteld"
    var detailTekst: String? {
        var d: [String] = []
        if let f = fileTekst { d.append(f) }
        if let o = rijstrokenOpen, let t = rijstrokenTotaal, o < t { d.append(Lf("%lld van %lld rijstroken open", o, t)) }
        if let m = maxSnelheid { d.append(Lf("max. %lld km/u", m)) }
        if omleiding && soort == .afsluiting { d.append(L("omleiding ingesteld")) }
        return d.isEmpty ? nil : d.joined(separator: " · ")
    }
    var hinderTekst: String? { switch hinder { case 1: L("weinig hinder"); case 2: L("hinder"); case 3: L("veel hinder"); default: nil } }
    /// "do 12 nov 20:00–05:00"
    var tijdvakTeksten: [String] {
        tijdvakken.compactMap { p in
            guard p.count == 2, let a = Self.datum(p[0]), let e = Self.datum(p[1]) else { return nil }
            return "\(a.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) \(a.formatted(date: .omitted, time: .shortened))–\(e.formatted(date: .omitted, time: .shortened))"
        }
    }
    private static func datum(_ s: String) -> Date? { ISO8601DateFormatter.verkeer.date(from: s) ?? ISO8601DateFormatter().date(from: s) }

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    /// The route as coordinates (the server sends [lon, lat]).
    var route: [CLLocationCoordinate2D] {
        (lijn ?? []).compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil }
    }
    /// The titles the server sends (Dutch); listed here so they get an English translation in Localizable.xcstrings.
    static let titels = ["Ongeval", "Ongeval, weg afgesloten", "Ongeval, rijstrook dicht", "Pijlwagen bij werk of incident",
                         "Voertuig met pech", "Stilstaand voertuig", "Lading of vloeistof op de weg", "Obstakel op de weg",
                         "Stilstaand verkeer", "File", "Langzaam rijdend verkeer", "Werkzaamheden", "Afgesloten voor evenement",
                         "Afgesloten voor werkzaamheden", "Weg afgesloten", "Voertuig met pech, rijstrook dicht", "Rijstrook dicht",
                         "Rijstrook dicht voor werkzaamheden", "Versmalde rijstroken", "Rijstroken verlegd", "Afrit dicht", "Oprit dicht", "Verbindingsweg dicht"]
    var titelLokaal: String { L(titel) }
    var startDatum: Date? { start.flatMap { ISO8601DateFormatter.verkeer.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) } }
    var eindDatum: Date? { einde.flatMap { ISO8601DateFormatter.verkeer.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) } }
    /// "2,4 km · +4 min"
    var fileTekst: String? {
        var d: [String] = []
        if let l = lengteKm { d.append("\(l.formatted(.number.precision(.fractionLength(0...1)))) km") }
        if let v = vertragingMin, v > 0 { d.append(Lf("+%lld min", v)) }
        return d.isEmpty ? nil : d.joined(separator: " · ")
    }
}

extension VerkeerItem.Soort {
    /// Accidents and breakdowns are a spot: a pin. Closures, jams and roadworks: a round icon on the stretch.
    var isMarker: Bool { self == .ongeval || self == .pech }
    var label: String {
        switch self {
        case .ongeval: return L("Ongeval")
        case .afsluiting: return L("Afsluiting")
        case .file: return L("File")
        case .pech: return L("Pech of obstakel")
        case .werk: return L("Werkzaamheden")
        case .omleiding: return L("Omleiding")
        case .verkeer: return L("Verkeer")
        }
    }
    /// The colour of its round icon (2.1.1): accident, breakdown and closure red, jam orange, roadworks amber, detour blue.
    var kleur: Color {
        switch self {
        case .ongeval, .afsluiting, .pech: return Color(hex: 0xE03B3B)
        case .file: return Color(hex: 0xE8913A)
        case .werk: return Color(hex: 0xDC8A2C)
        case .omleiding: return Color(hex: 0x2F7FF0)
        case .verkeer: return Color(hex: 0x3A3A3C)
        }
    }
    /// Name of the round icon in the asset catalog (vector, the same everywhere: map, details, Actueel, layers).
    var icoon: String { "verkeer_\(rawValue)" }
    var symbool: String {
        switch self {
        case .ongeval: return "car.side.rear.and.collision.and.car.side.front"
        case .afsluiting: return "minus"
        case .file: return "car.2.fill"
        case .pech: return "exclamationmark"
        case .werk: return "hammer.fill"
        case .omleiding: return "arrow.turn.up.right"
        case .verkeer: return "car.fill"
        }
    }
}

extension ISO8601DateFormatter {
    static let verkeer: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}

struct Flitser: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let lat: Double
    let lon: Double
    let max: Int?
    let soort: String?
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    var isTraject: Bool { soort == "trajectcontrole" }
}

/// Travel time over the A1 or A50 through the region, per direction (field "reistijden" of /v1/verkeer):
/// the measured time now, the time at the speed limit and the delay, from the NDW travel times of Rijkswaterstaat.
struct Reistijd: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let weg: String
    let richting: String
    let van: String?
    let tot: String?
    let lengteKm: Double?
    let minuten: Int
    let normaalMinuten: Int?
    let vertragingMin: Int
    let lijn: [[Double]]?

    enum CodingKeys: String, CodingKey {
        case id, weg, richting, van, tot, minuten, lijn
        case lengteKm = "lengte_km", normaalMinuten = "normaal_minuten", vertragingMin = "vertraging_min"
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        weg = (try? c.decode(String.self, forKey: .weg)) ?? ""
        richting = (try? c.decode(String.self, forKey: .richting)) ?? ""
        van = try? c.decodeIfPresent(String.self, forKey: .van)
        tot = try? c.decodeIfPresent(String.self, forKey: .tot)
        lengteKm = try? c.decodeIfPresent(Double.self, forKey: .lengteKm)
        minuten = (try? c.decode(Int.self, forKey: .minuten)) ?? 0
        normaalMinuten = try? c.decodeIfPresent(Int.self, forKey: .normaalMinuten)
        vertragingMin = max(0, (try? c.decode(Int.self, forKey: .vertragingMin)) ?? 0)
        lijn = try? c.decodeIfPresent([[Double]].self, forKey: .lijn)
    }
    init(id: String, weg: String, richting: String, van: String?, tot: String?, lengteKm: Double?, minuten: Int, normaalMinuten: Int?, vertragingMin: Int) {
        self.id = id; self.weg = weg; self.richting = richting; self.van = van; self.tot = tot; self.lengteKm = lengteKm
        self.minuten = minuten; self.normaalMinuten = normaalMinuten; self.vertragingMin = vertragingMin; self.lijn = nil
    }

    /// "A1 → Hengelo"
    var kop: String { "\(weg) → \(richting)" }
    /// "afrit 17 Stroe – afrit 21 Voorst · 25,7 km"
    var trajectTekst: String? {
        var d: [String] = []
        if let v = van, let t = tot { d.append("\(v) – \(t)") }
        if let l = lengteKm { d.append("\(l.formatted(.number.precision(.fractionLength(0...1)))) km") }
        return d.isEmpty ? nil : d.joined(separator: " · ")
    }
    /// "15 min"
    var minutenTekst: String { Lf("%lld min", minuten) }
    /// "+4 min", nil without delay.
    var vertragingTekst: String? { vertragingMin > 0 ? Lf("+%lld min", vertragingMin) : nil }
    /// Green without delay, orange up to 5 minutes, red above.
    var kleur: Color { vertragingMin >= 6 ? Color(hex: 0xE3001B) : vertragingMin >= 1 ? Color(hex: 0xF08C00) : Color(hex: 0x1E9E4A) }
    var route: [CLLocationCoordinate2D] {
        (lijn ?? []).compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil }
    }
    var toegankelijk: String { [kop, trajectTekst, minutenTekst, vertragingTekst.map { Lf("%@ vertraging", $0) }].compactMap { $0 }.joined(separator: ", ") }

    static let samples: [Reistijd] = [
        Reistijd(id: "A1-hrr", weg: "A1", richting: "Hengelo", van: "afrit 17 Stroe", tot: "afrit 21 Voorst", lengteKm: 25.7, minuten: 15, normaalMinuten: 15, vertragingMin: 0),
        Reistijd(id: "A1-hrl", weg: "A1", richting: "Amersfoort", van: "afrit 22 Twello", tot: "afrit 18 Kootwijk", lengteKm: 25.7, minuten: 19, normaalMinuten: 15, vertragingMin: 4),
        Reistijd(id: "A50-hrr", weg: "A50", richting: "Zwolle", van: "afrit 21 Schaarsbergen", tot: "afrit 25 Apeldoorn-Noord", lengteKm: 27.8, minuten: 17, normaalMinuten: 17, vertragingMin: 0),
        Reistijd(id: "A50-hrl", weg: "A50", richting: "Arnhem", van: "afrit 26 Vaassen", tot: "afrit 22 Hoenderloo", lengteKm: 27.6, minuten: 18, normaalMinuten: 17, vertragingMin: 1),
    ]

    /// For the widget: the last list from the app or the widget itself, in the app group.
    private static let cacheKey = "reistijden.cache"
    static func leesCache() -> [Reistijd] {
        guard let d = AppGroup.defaults.data(forKey: cacheKey) else { return [] }
        return (try? JSONDecoder().decode([Reistijd].self, from: d)) ?? []
    }
    static func schrijfCache(_ lijst: [Reistijd]) {
        let zonderLijn = lijst.map { Reistijd(id: $0.id, weg: $0.weg, richting: $0.richting, van: $0.van, tot: $0.tot, lengteKm: $0.lengteKm,
                                              minuten: $0.minuten, normaalMinuten: $0.normaalMinuten, vertragingMin: $0.vertragingMin) }
        if let d = try? JSONEncoder().encode(zonderLijn) { AppGroup.defaults.set(d, forKey: cacheKey) }
    }
    /// The four directions from /v1/verkeer (region), in a fixed order: A1, then A50.
    static func laad() async -> [Reistijd]? {
        guard let r = try? await P2000API.shared.getJSON("/v1/verkeer", query: Landelijk.query(.verkeer), as: VerkeerResponse.self) else { return nil }
        let lijst = gesorteerd(r.reistijden)
        if !lijst.isEmpty { schrijfCache(lijst) }
        return lijst
    }
    static func gesorteerd(_ l: [Reistijd]) -> [Reistijd] {
        // For a larger area (nationwide access) there are many: the biggest delay first, so the widget and the
        // control room show what matters.
        if Landelijk.actief(.verkeer) {
            return l.sorted { (-$0.vertragingMin, $0.weg.count, $0.weg, $0.id) < (-$1.vertragingMin, $1.weg.count, $1.weg, $1.id) }
        }
        return l.sorted { ($0.weg.count, $0.weg, $0.id) < ($1.weg.count, $1.weg, $1.id) }
    }
}

/// One line per direction: "A1 → Hengelo   15 min  +4".
struct ReistijdRij: View {
    let reistijd: Reistijd
    var compact = false
    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(reistijd.kleur).frame(width: 4, height: compact ? 16 : 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(reistijd.kop).font(AppFont.body(compact ? 12 : 15, .semibold, relativeTo: compact ? Font.TextStyle.caption : Font.TextStyle.body)).lineLimit(1)
                if !compact, let t = reistijd.trajectTekst {
                    Text(t).font(AppFont.body(12, relativeTo: .caption)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Text(reistijd.minutenTekst).font(AppFont.body(compact ? 12 : 15, .bold, relativeTo: compact ? Font.TextStyle.caption : Font.TextStyle.body)).monospacedDigit()
            if let v = reistijd.vertragingTekst {
                Text(v).font(AppFont.body(compact ? 11 : 13, .bold, relativeTo: .caption)).monospacedDigit().foregroundStyle(reistijd.kleur)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reistijd.toegankelijk)
    }
}

/// All directions with a title, for the map (sheet) and Apple TV.
struct ReistijdenLijst: View {
    let reistijden: [Reistijd]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(L("Reistijden A1 en A50"), systemImage: "timer").font(AppFont.heading(20))
            ForEach(reistijden) { ReistijdRij(reistijd: $0) }
            Text(L("Gemeten reistijd door het werkgebied, vergeleken met de reistijd bij de maximumsnelheid. Bron: Rijkswaterstaat via NDW."))
                .font(AppFont.body(12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct VerkeerResponse: Decodable, Sendable {
    let items: [VerkeerItem]
    let flitsers: [Flitser]
    let reistijden: [Reistijd]
    let bijgewerkt: String?
    enum CodingKeys: String, CodingKey { case items, flitsers, reistijden, bijgewerkt }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        items = (try? c.decode([VerkeerItem].self, forKey: .items)) ?? []
        flitsers = (try? c.decode([Flitser].self, forKey: .flitsers)) ?? []
        reistijden = (try? c.decode([Reistijd].self, forKey: .reistijden)) ?? []
        bijgewerkt = try? c.decodeIfPresent(String.self, forKey: .bijgewerkt)
    }
}

/// Loaded while the map shows the traffic or speed camera layer, every minute.
@MainActor
@Observable
final class VerkeerStore {
    static let shared = VerkeerStore()
    private(set) var items: [VerkeerItem] = []
    private(set) var flitsers: [Flitser] = []
    private(set) var reistijden: [Reistijd] = []
    private(set) var bijgewerkt: Date?
    @ObservationIgnored private var laatsteLandelijk = false

    /// The area changed: fetch again with the last choice of layer (only when something was loaded before).
    func vernieuwOpnieuw() async {
        guard bijgewerkt != nil else { return }
        await vernieuw(landelijk: laatsteLandelijk)
    }

    /// `landelijk`: all of the Netherlands (layer "Verkeer in heel Nederland"); otherwise the region of A-Alerts.
    /// With nationwide access the chosen area (nl or straal) is asked instead of the region, unless the layer for all
    /// of the Netherlands is on.
    func vernieuw(landelijk: Bool = false) async {
        laatsteLandelijk = landelijk
        let query = landelijk ? ["landelijk": "1"] : Landelijk.query(.verkeer)
        guard let r = try? await P2000API.shared.getJSON("/v1/verkeer", query: query, as: VerkeerResponse.self) else { return }
        items = r.items
        flitsers = r.flitsers
        reistijden = Reistijd.gesorteerd(r.reistijden)
        if !reistijden.isEmpty { Reistijd.schrijfCache(reistijden) }
        bijgewerkt = r.bijgewerkt.flatMap { ISO8601DateFormatter.verkeer.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) }
    }
}

/// Round traffic icon (2.1.1): a coloured disc with a white rim and a light shadow, the same on the map, in the
/// details, in Actueel and in the layer screens. Own drawings, vector, in SharedAssets.
struct VerkeerIcon: View {
    let soort: VerkeerItem.Soort
    var size: CGFloat = 30

    var body: some View {
        WegIcoon(naam: soort.icoon, size: size)
    }
}

/// One of the round road icons by name: verkeer_ongeval … verkeer_omleiding, verkeer_matrix, verkeer_hectometer, verkeer_flitser.
struct WegIcoon: View {
    let naam: String
    var size: CGFloat = 30
    var body: some View {
        Image(naam).resizable().scaledToFit()
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.28), radius: size / 40 * 1.2, y: size / 48)
            .accessibilityHidden(true)
    }
}

struct FlitserIcon: View {
    let flitser: Flitser
    var size: CGFloat = 30
    var body: some View {
        WegIcoon(naam: "verkeer_flitser", size: size)
    }
}

/// Details of a traffic item (sheet on the map): road and direction, stretch, lanes, speed, cause, comments, time slots.
struct VerkeerDetail: View {
    let item: VerkeerItem
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VerkeerIcon(soort: item.soort, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.soort.label.uppercased()).font(AppFont.body(11, .bold)).foregroundStyle(item.soort.kleur)
                    Text(item.kopTekst).font(AppFont.heading(20)).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let w = item.watTekst { Text(w).font(AppFont.body(16)).fixedSize(horizontal: false, vertical: true) }
            if let d = item.detailTekst { Text(d).font(AppFont.body(16, .semibold)).foregroundStyle(item.soort.kleur).fixedSize(horizontal: false, vertical: true) }
            ForEach([item.oorzaak].compactMap { $0 } + item.toelichting, id: \.self) { t in
                Text(t).font(AppFont.body(15)).fixedSize(horizontal: false, vertical: true)
            }
            if !item.tijdvakTeksten.isEmpty {
                Label(item.tijdvakTeksten.joined(separator: " · "), systemImage: "calendar.badge.clock").font(AppFont.body(14))
            }
            VStack(alignment: .leading, spacing: 4) {
                if let s = item.startDatum { Text(Lf("Sinds %@", s.formatted(.dateTime.day().month(.abbreviated).hour().minute()))) }
                if let e = item.eindDatum { Text(Lf("Tot %@", e.formatted(.dateTime.day().month(.abbreviated).hour().minute()))) }
                if let h = item.hinderTekst { Text(h) }
                if let b = item.bron { Text(Lf("Bron: %@ via NDW", b)) }
            }
            .font(AppFont.body(13)).foregroundStyle(.secondary)
            if let u = item.infoURL { Link(L("Meer informatie"), destination: u).font(AppFont.body(14, .semibold)) }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
