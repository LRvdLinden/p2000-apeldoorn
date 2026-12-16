import SwiftUI
import MapKit

// Kaartlagen 2.1.1: posts of all of the Netherlands, wildfire risk, lightning and the rain radar time bar.
// Formats: GET /v1/posten, /v1/natuurbrand, /v1/bliksem and the extra fields of /v1/radar. A layer whose endpoint
// gives nothing (404, beschikbaar false or an empty list) is hidden in the layer list and on the map.

// MARK: - Posts

/// A post anywhere in the Netherlands: fire station, ambulance post, police station, KNRM lifeboat station,
/// helicopter base or movable bridge (open or closed).
struct Post: Decodable, Identifiable, Hashable, Sendable {
    enum Soort: String, Decodable, Sendable, CaseIterable { case brandweer, ambulance, politie, knrm, helikopter, bruggen }

    let id: String
    let soort: Soort
    let naam: String
    let lat: Double
    let lon: Double
    let plaats: String?
    /// There is a post page with figures (GET /v1/posten/{id}).
    let stats: Bool
    /// Bridges: true = open now, false = closed, nil = unknown (location only).
    let open: Bool?
    let sinds: Date?

    enum CodingKeys: String, CodingKey { case id, soort, naam, lat, lon, plaats, stats, open, sinds }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        soort = try c.decode(Soort.self, forKey: .soort)
        naam = (try? c.decode(String.self, forKey: .naam)) ?? ""
        lat = try c.decode(Double.self, forKey: .lat)
        lon = try c.decode(Double.self, forKey: .lon)
        plaats = (try? c.decodeIfPresent(String.self, forKey: .plaats)) ?? nil
        stats = ((try? c.decodeIfPresent(Bool.self, forKey: .stats)) ?? nil) ?? false
        open = (try? c.decodeIfPresent(Bool.self, forKey: .open)) ?? nil
        sinds = ((try? c.decodeIfPresent(String.self, forKey: .sinds)) ?? nil).flatMap(Fmt.parseISO)
    }

    init(id: String, soort: Soort, naam: String, lat: Double, lon: Double, plaats: String?, stats: Bool, open: Bool? = nil, sinds: Date? = nil) {
        self.id = id; self.soort = soort; self.naam = naam; self.lat = lat; self.lon = lon
        self.plaats = plaats; self.stats = stats; self.open = open; self.sinds = sinds
    }

    /// A bundled station of the region (used while the server gives no posts).
    static func lokaal(_ k: Kazerne) -> Post {
        let s: Soort = k.soort == .brandweer ? .brandweer : k.soort == .ambulance ? .ambulance : .politie
        return Post(id: k.id, soort: s, naam: k.naam, lat: k.lat, lon: k.lon, plaats: k.plaats, stats: true)
    }

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }

    /// As a station of the existing post card (figures, vehicles, capcodes) when it is a fire, ambulance or police post.
    var kazerne: Kazerne? {
        let s: Kazerne.Soort
        switch soort {
        case .brandweer: s = .brandweer
        case .ambulance: s = .ambulance
        case .politie: s = .politie
        default: return nil
        }
        return Kazerne(id: id, naam: naam, soort: s, plaats: plaats ?? "", lat: lat, lon: lon, aliassen: nil)
    }

    var soortLabel: String { soort.label }

    /// "Open sinds 08:01", "Dicht", or nil when unknown.
    var brugStatus: String? {
        guard soort == .bruggen, let open else { return nil }
        if open { return sinds.map { Lf("Open sinds %@", Fmt.time($0)) } ?? L("Open") }
        return L("Dicht")
    }
}

extension Post.Soort {
    var label: String {
        switch self {
        case .brandweer: return L("Brandweerkazerne")
        case .ambulance: return L("Ambulancepost")
        case .politie: return L("Politiebureau")
        case .knrm: return L("KNRM-reddingstation")
        case .helikopter: return L("Helikopterbasis")
        case .bruggen: return L("Beweegbare brug")
        }
    }
    /// The layer switch of this kind under Kaartlagen › Posten.
    var laag: KaartLaag {
        switch self {
        case .brandweer: return .kazernes
        case .ambulance: return .ambulanceposten
        case .politie: return .politiebureaus
        case .knrm: return .knrm
        case .helikopter: return .helibases
        case .bruggen: return .bruggen
        }
    }
}

/// GET /v1/posten, loaded once a day (bridges every few minutes while that layer is on).
@MainActor
@Observable
final class PostenStore {
    static let shared = PostenStore()
    private(set) var items: [Post] = []
    private(set) var bijgewerkt: Date?
    private(set) var geladen = false
    @ObservationIgnored private var bezig = false

    private struct Antwoord: Decodable {
        struct Los: Decodable { let post: Post?; init(from d: Decoder) throws { post = try? Post(from: d) } }
        let items: [Los]
    }

    func laad(force: Bool = false) async {
        guard !bezig, force || bijgewerkt.map({ Date.now.timeIntervalSince($0) > 6 * 3600 }) ?? true else { return }
        bezig = true
        defer { bezig = false; geladen = true }
        guard let a = try? await P2000API.shared.getJSON("/v1/posten", as: Antwoord.self) else { return }
        items = a.items.compactMap(\.post)
        bijgewerkt = .now
    }

    /// Bridges again (open/closed changes every few minutes).
    func vernieuwBruggen() async {
        guard let a = try? await P2000API.shared.getJSON("/v1/posten", query: ["soort": "bruggen"], as: Antwoord.self) else { return }
        let bruggen = a.items.compactMap(\.post)
        guard !bruggen.isEmpty else { return }
        items = items.filter { $0.soort != .bruggen } + bruggen
    }

    func items(_ soort: Post.Soort) -> [Post] { items.filter { $0.soort == soort } }
    /// Whether the server gives this kind (the switch is hidden until it does). Fire stations, ambulance posts,
    /// police stations and helicopter bases also exist without the server (the stations of the region, /v1/locaties).
    func heeft(_ soort: Post.Soort) -> Bool {
        switch soort {
        case .brandweer, .ambulance, .politie, .helikopter: return true
        case .knrm, .bruggen: return items.contains { $0.soort == soort }
        }
    }
}

/// Post icon (2.1.1): a coloured square with the white service icon; helicopter bases round and yellow with an H.
struct PostIcon: View {
    let soort: Post.Soort
    var size: CGFloat = 30
    /// Bridges: open (red) or closed (green) on the map.
    var open: Bool? = nil

    static func kleur(_ s: Post.Soort) -> Color {
        switch s {
        case .brandweer: return Color(hex: 0xC8102E)
        case .ambulance: return Color(hex: 0xE6B800)
        case .politie: return Color(hex: 0x1F3C88)
        case .knrm: return Color(hex: 0xFF6600)
        case .helikopter: return Color(hex: 0xF5C518)
        case .bruggen: return Color(hex: 0x3E9E78)
        }
    }

    var body: some View {
        if soort == .helikopter {
            WegIcoon(naam: "post_helikopterbasis", size: size)
        } else if soort == .bruggen {
            // Green square with a white bascule bridge; an open bridge gets a small red dot.
            Image("post_brug").resizable().scaledToFit()
                .frame(width: size, height: size)
                .overlay(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous).strokeBorder(.white, lineWidth: max(1.5, size * 0.07)))
                .overlay(alignment: .topTrailing) {
                    if open == true {
                        Circle().fill(Color(hex: 0xE03B3B)).overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                            .frame(width: size * 0.38, height: size * 0.38).offset(x: size * 0.12, y: -size * 0.12)
                    }
                }
                .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1)
                .accessibilityHidden(true)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .fill(Self.kleur(soort))
                symbool
            }
            .frame(width: size, height: size)
            .overlay(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).strokeBorder(.white, lineWidth: max(1.5, size * 0.07)))
            .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var symbool: some View {
        switch soort {
        case .brandweer, .ambulance, .politie:
            Image("icon_\(soort.rawValue)").renderingMode(.template).resizable().scaledToFit()
                .foregroundStyle(.white).frame(width: size * 0.62, height: size * 0.62)
        case .knrm:
            // The KNRM emblem in white (from the KNRM marker of the P2000 brand set).
            Image("post_knrm").renderingMode(.template).resizable().scaledToFit()
                .foregroundStyle(.white).frame(width: size * 0.62, height: size * 0.62)
        case .bruggen, .helikopter:
            EmptyView()
        }
    }
}

// MARK: - Wildfire risk

struct NatuurbrandInfo: Decodable, Sendable {
    struct Fase: Decodable, Sendable, Identifiable {
        let fase: Int
        let naam: String?
        let advies: String?
        var id: Int { fase }
    }
    struct Regio: Decodable, Sendable, Identifiable {
        let nr: Int
        let naam: String?
        let fase: Int
        let advies: String?
        var id: Int { nr }
    }
    let beschikbaar: Bool
    let bijgewerkt: String?
    let bron: String?
    let link: String?
    let fases: [Fase]
    let regios: [Regio]

    enum CodingKeys: String, CodingKey { case beschikbaar, bijgewerkt, bron, link, fases, regios }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        beschikbaar = ((try? c.decodeIfPresent(Bool.self, forKey: .beschikbaar)) ?? nil) ?? false
        bijgewerkt = (try? c.decodeIfPresent(String.self, forKey: .bijgewerkt)) ?? nil
        bron = (try? c.decodeIfPresent(String.self, forKey: .bron)) ?? nil
        link = (try? c.decodeIfPresent(String.self, forKey: .link)) ?? nil
        fases = ((try? c.decodeIfPresent([Fase].self, forKey: .fases)) ?? nil) ?? []
        regios = ((try? c.decodeIfPresent([Regio].self, forKey: .regios)) ?? nil) ?? []
    }

    static func kleur(_ fase: Int) -> Color {
        switch fase {
        case 3: return Color(hex: 0xE0302A)
        case 2: return Color(hex: 0xF08A24)
        default: return Color(hex: 0x34A853)
        }
    }
    static func titel(_ fase: Int) -> String {
        switch fase {
        case 3: return L("Hoog risico")
        case 2: return L("Verhoogd risico")
        default: return L("Laag risico")
        }
    }
    static func uitleg(_ fase: Int) -> String {
        switch fase {
        case 3: return L("Grote kans op brand, en lastig te blussen. De regio kleurt rood.")
        case 2: return L("Een brand kan ontstaan en zich snel uitbreiden. De regio kleurt oranje.")
        default: return L("Weinig kans op een natuurbrand. De normale stand.")
        }
    }
}

/// GET /v1/natuurbrand, every hour while the layer is on (and once for the layer list).
@MainActor
@Observable
final class NatuurbrandStore {
    static let shared = NatuurbrandStore()
    private(set) var info: NatuurbrandInfo?
    private(set) var geladen: Date?

    var beschikbaar: Bool { info?.beschikbaar == true && !(info?.regios.isEmpty ?? true) }
    func regio(_ nr: Int) -> NatuurbrandInfo.Regio? { info?.regios.first { $0.nr == nr } }

    func laad(force: Bool = false) async {
        guard force || geladen.map({ Date.now.timeIntervalSince($0) > 1800 }) ?? true else { return }
        if let i = try? await P2000API.shared.getJSON("/v1/natuurbrand", as: NatuurbrandInfo.self) { info = i }
        geladen = .now
    }
}

/// "Fase 2" badge with a flame, in the colour of the phase. On the map and in the sheet with a white rim and a shadow.
struct FaseBadge: View {
    let fase: Int
    var rand = false
    var groot = false
    var body: some View {
        Label(Lf("Fase %lld", fase), systemImage: "flame.fill")
            .font(AppFont.body(groot ? 15 : 12, .bold, relativeTo: .caption))
            .foregroundStyle(.white)
            .padding(.horizontal, groot ? 12 : 9).padding(.vertical, groot ? 6 : 4)
            .background(NatuurbrandInfo.kleur(fase), in: Capsule())
            .overlay { if rand { Capsule().strokeBorder(.white, lineWidth: 2) } }
            .shadow(color: .black.opacity(rand ? 0.25 : 0), radius: 3, y: 1)
    }
}

/// Tapped wildfire label on the map: region, phase, explanation, what you can do, time and a link.
struct NatuurbrandVel: View {
    let keuze: NatuurbrandKeuze
    var onClose: () -> Void

    /// Our own advice per phase (more from phase 2).
    static func adviezen(_ fase: Int) -> [String] {
        var a = [L("Wees voorzichtig met vuur in de natuur."), L("Zie je een natuurbrand? Bel direct 112.")]
        if fase >= 2 {
            a += [L("Barbecue en rook niet in de natuur."), L("Gooi geen sigaretten of glas weg."), L("Parkeer niet op droog gras.")]
        }
        if fase >= 3 {
            a += [L("Open vuur is verboden, ook een vuurkorf of kampvuur."), L("Volg de aanwijzingen van brandweer en boswachters, en houd uitgangen vrij.")]
        }
        return a
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Natuurbrandrisico")).font(AppFont.body(14, .semibold)).foregroundStyle(.secondary)
                        Text(keuze.regio).font(AppFont.heading(26)).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel(L("Sluit"))
                }
                HStack(spacing: 10) {
                    FaseBadge(fase: keuze.fase, rand: true, groot: true)
                    Text(NatuurbrandInfo.titel(keuze.fase)).font(AppFont.body(17, .semibold)).foregroundStyle(NatuurbrandInfo.kleur(keuze.fase))
                }
                Text(NatuurbrandInfo.uitleg(keuze.fase)).font(AppFont.body(16)).fixedSize(horizontal: false, vertical: true)
                Text(L("Wat kun je doen?")).font(AppFont.heading(19)).padding(.top, 4)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Self.adviezen(keuze.fase), id: \.self) { a in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(hex: 0x34A853))
                            Text(a).font(AppFont.body(16)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    if let b = keuze.bijgewerkt {
                        Text(Lf("Bijgewerkt %@", b.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).hour().minute())))
                    }
                    Link(L("Meer op brandweer.nl"), destination: keuze.link ?? URL(string: "https://www.brandweer.nl/natuurbrandrisico/")!)
                }
                .font(AppFont.body(14)).foregroundStyle(.secondary)
                .padding(.top, 4)
            }
            .padding(22)
        }
    }
}

// MARK: - Lightning

struct BliksemInfo: Decodable, Sendable {
    struct Cel: Decodable, Sendable, Identifiable {
        let lat: Double
        let lon: Double
        let min: Int
        var id: String { "\(lat),\(lon),\(min)" }
        enum CodingKeys: String, CodingKey { case lat, lon, min }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            lat = try c.decode(Double.self, forKey: .lat)
            lon = try c.decode(Double.self, forKey: .lon)
            min = ((try? c.decodeIfPresent(Int.self, forKey: .min)) ?? nil) ?? 0
        }
    }
    let beschikbaar: Bool
    let van: Date?
    let tot: Date?
    let bron: String?
    let celKm: Double
    let cellen: [Cel]

    enum CodingKeys: String, CodingKey { case beschikbaar, van, tot, bron, cellen, celKm = "cel_km" }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        beschikbaar = ((try? c.decodeIfPresent(Bool.self, forKey: .beschikbaar)) ?? nil) ?? false
        van = ((try? c.decodeIfPresent(String.self, forKey: .van)) ?? nil).flatMap(Fmt.parseISO)
        tot = ((try? c.decodeIfPresent(String.self, forKey: .tot)) ?? nil).flatMap(Fmt.parseISO)
        bron = (try? c.decodeIfPresent(String.self, forKey: .bron)) ?? nil
        celKm = ((try? c.decodeIfPresent(Double.self, forKey: .celKm)) ?? nil) ?? 2
        let los = ((try? c.decodeIfPresent([LosseCel].self, forKey: .cellen)) ?? nil) ?? []
        cellen = los.compactMap(\.cel)
    }
    private struct LosseCel: Decodable { let cel: Cel?; init(from d: Decoder) throws { cel = try? Cel(from: d) } }

    /// Red (newest) to yellow (30 minutes earlier).
    static func kleur(minuten: Int) -> Color {
        let t = min(1, max(0, Double(minuten) / 30))
        return Color(red: 0.88 + 0.08 * t, green: 0.19 + 0.68 * t, blue: 0.16 + 0.1 * t)
    }

    /// The square of a cell (cel_km around its middle).
    func vierkant(_ c: Cel) -> [CLLocationCoordinate2D] {
        let dLat = celKm / 2 / 111.0
        let dLon = celKm / 2 / (111.0 * max(0.2, cos(c.lat * .pi / 180)))
        return [CLLocationCoordinate2D(latitude: c.lat - dLat, longitude: c.lon - dLon),
                CLLocationCoordinate2D(latitude: c.lat - dLat, longitude: c.lon + dLon),
                CLLocationCoordinate2D(latitude: c.lat + dLat, longitude: c.lon + dLon),
                CLLocationCoordinate2D(latitude: c.lat + dLat, longitude: c.lon - dLon)]
    }
}

/// GET /v1/bliksem, every 5 minutes while the layer is on.
@MainActor
@Observable
final class BliksemStore {
    static let shared = BliksemStore()
    private(set) var info: BliksemInfo?
    private(set) var geladen: Date?

    var beschikbaar: Bool { info?.beschikbaar == true }
    /// Time bar: show the discharges up to this many minutes before `tot` (nil = live, everything).
    var tot: Int?

    /// The squares to draw for the chosen moment on the time bar.
    var zichtbareCellen: [BliksemInfo.Cel] {
        guard let info else { return [] }
        guard let t = tot else { return info.cellen }
        return info.cellen.filter { $0.min >= t }
    }

    func laad(force: Bool = false) async {
        guard force || geladen.map({ Date.now.timeIntervalSince($0) > 240 }) ?? true else { return }
        if let i = try? await P2000API.shared.getJSON("/v1/bliksem", as: BliksemInfo.self) { info = i }
        geladen = .now
    }
}

/// Legend of the lightning layer: red (newest) to yellow (30 min earlier).
struct BliksemLegenda: View {
    var body: some View {
        VStack(spacing: 6) {
            LinearGradient(colors: [BliksemInfo.kleur(minuten: 0), BliksemInfo.kleur(minuten: 15), BliksemInfo.kleur(minuten: 30)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(height: 10).clipShape(Capsule())
            HStack {
                Text(L("Nieuwst"))
                Spacer()
                Text(L("15 min"))
                Spacer()
                Text(L("30 min eerder"))
            }
            .font(AppFont.body(12, relativeTo: .caption)).foregroundStyle(.secondary)
        }
    }
}

/// Legend of the rain radar in mm per hour.
struct RadarLegenda: View {
    var body: some View {
        VStack(spacing: 6) {
            LinearGradient(colors: [Color(hex: 0xCFE8FF), Color(hex: 0x6FB1FF), Color(hex: 0x2F6FE0), Color(hex: 0x1F2FA8), Color(hex: 0x1A1A7A)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(height: 10).clipShape(Capsule())
            HStack {
                Text(verbatim: "0,1"); Spacer(); Text(verbatim: "1"); Spacer(); Text(verbatim: "5"); Spacer(); Text(verbatim: "20"); Spacer()
                Text(L("100 mm/u"))
            }
            .font(AppFont.body(12, relativeTo: .caption)).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Rain radar frames (time bar)

/// One radar image of the time bar: the last hour (every 5 minutes) and the forecast for the next hour.
struct RadarFrame: Decodable, Sendable, Identifiable, Hashable {
    let at: Date
    let url: String
    let verwachting: Bool
    var id: String { url }

    enum CodingKeys: String, CodingKey { case at, url, verwachting }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        at = Fmt.parseISO(try c.decode(String.self, forKey: .at)) ?? .now
        url = try c.decode(String.self, forKey: .url)
        verwachting = ((try? c.decodeIfPresent(Bool.self, forKey: .verwachting)) ?? nil) ?? false
    }
}

/// A tapped wildfire label: region, phase and advice.
struct NatuurbrandKeuze: Identifiable, Equatable {
    let regio: String
    let fase: Int
    let advies: String?
    var bijgewerkt: Date? = nil
    var link: URL? = nil
    var id: String { regio }
}

extension Veiligheidsregio {
    /// Where the phase label goes: the middle of the biggest ring.
    var labelPunt: CLLocationCoordinate2D {
        guard let r = vlakken.max(by: { $0.count < $1.count }), !r.isEmpty else {
            return CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        }
        return CLLocationCoordinate2D(latitude: r.map(\.latitude).reduce(0, +) / Double(r.count),
                                      longitude: r.map(\.longitude).reduce(0, +) / Double(r.count))
    }
}
