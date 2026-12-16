import SwiftUI
import Observation
import CoreLocation
import MapKit

// Motorway view near an alert (GET /v1/verkeer/weg): hectometre signs, matrix signs (MSI) over the lanes, text signs
// (DRIP) and traffic jams, from the NDW open data via the A-Alerts API. Hectometre signs only come along when something
// is active in that area; when everything is over all lists are empty and only the alert stays on the map.

/// Decodes an array and skips the elements it cannot read, instead of failing the whole answer.
private struct LossyLijst<T: Decodable>: Decodable {
    let items: [T]
    init(from d: Decoder) throws {
        var c = try d.unkeyedContainer()
        var r: [T] = []
        while !c.isAtEnd {
            if let v = try? c.decode(T.self) { r.append(v) } else { _ = try? c.decode(OverslaanElement.self) }
        }
        items = r
    }
}

/// Reads any JSON value without looking at it (to step over an element that could not be decoded).
private struct OverslaanElement: Decodable {
    init(from d: Decoder) throws {}
}

private extension KeyedDecodingContainer {
    func lossy<T: Decodable>(_ type: T.Type, _ key: Key) -> [T] {
        ((try? decodeIfPresent(LossyLijst<T>.self, forKey: key)) ?? nil)?.items ?? []
    }
    /// A number that may come as a number or as a string ("31.5").
    func getal(_ key: Key) -> Double? {
        if let v = try? decodeIfPresent(Double.self, forKey: key) { return v }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }
}

enum WegZijde {
    /// "Re" or "Li", as on the hectometre sign. Anything else counts as "Re".
    static func normaal(_ s: String?) -> String {
        (s ?? "").lowercased().hasPrefix("l") ? "Li" : "Re"
    }
    /// "31,5": always one decimal with a comma, as on the sign.
    static func km(_ km: Double) -> String {
        let tiende = Int((km * 10).rounded())
        return "\(tiende / 10),\(abs(tiende % 10))"
    }
}

/// One hectometre sign along the road.
struct WegPaal: Decodable, Identifiable, Hashable, Sendable {
    let weg: String
    let km: Double
    let zijde: String
    let lat: Double
    let lon: Double
    /// Direction of travel of the road in degrees (0 = north, clockwise).
    let richting: Double

    var id: String { "\(weg)|\(zijde)|\(km)|\(lat)|\(lon)" }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    var kmTekst: String { WegZijde.km(km) }

    enum CodingKeys: String, CodingKey { case weg, km, zijde, lat, lon, richting }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        weg = ((try? c.decodeIfPresent(String.self, forKey: .weg)) ?? nil)?.uppercased() ?? ""
        km = c.getal(.km) ?? 0
        zijde = WegZijde.normaal((try? c.decodeIfPresent(String.self, forKey: .zijde)) ?? nil)
        guard let la = c.getal(.lat), let lo = c.getal(.lon) else {
            throw DecodingError.dataCorruptedError(forKey: .lat, in: c, debugDescription: "geen positie")
        }
        lat = la; lon = lo
        richting = c.getal(.richting) ?? 90
    }
}

/// What a matrix sign shows above one lane.
struct Rijstrook: Decodable, Hashable, Sendable {
    enum Beeld: String, Sendable {
        case snelheid, kruis, pijl, einde, open, leeg, onbekend
    }
    let nr: Int
    let beeld: Beeld
    /// Speed for `snelheid`.
    let waarde: Int?
    /// Red ring: the speed is mandatory.
    let rood: Bool
    /// "links" or "rechts" for `pijl`.
    let pijl: String?

    enum CodingKeys: String, CodingKey { case nr, beeld, waarde, rood, pijl }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        nr = c.getal(.nr).map { Int($0) } ?? 0
        let b = ((try? c.decodeIfPresent(String.self, forKey: .beeld)) ?? nil)?.lowercased() ?? ""
        beeld = Beeld(rawValue: b) ?? .onbekend
        waarde = c.getal(.waarde).map { Int($0.rounded()) }
        rood = ((try? c.decodeIfPresent(Bool.self, forKey: .rood)) ?? nil) ?? false
        pijl = ((try? c.decodeIfPresent(String.self, forKey: .pijl)) ?? nil)?.lowercased()
    }

    var naarLinks: Bool { pijl == "links" }

    /// "70 km/u", "rijstrook dicht" …
    var tekst: String {
        switch beeld {
        case .snelheid:
            guard let w = waarde else { return L("snelheid") }
            return rood ? Lf("max. %lld km/u", w) : Lf("%lld km/u (advies)", w)
        case .kruis: return L("rijstrook dicht")
        case .pijl: return naarLinks ? L("rijstrook dicht verderop, ga naar links") : L("rijstrook dicht verderop, ga naar rechts")
        case .einde: return L("einde beperking")
        case .open: return L("rijstrook open")
        case .leeg, .onbekend: return L("geen beeld")
        }
    }
}

/// A matrix sign (MSI) over the lanes of one carriageway.
struct Matrixbord: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let weg: String
    let km: Double?
    let zijde: String
    let lat: Double
    let lon: Double
    let richting: Double
    let rijstroken: [Rijstrook]

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    /// "A31 Re 31,5"
    var plekTekst: String { [weg, zijde, km.map(WegZijde.km)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ") }
    /// "rijstrook 1 t/m 3"
    var rijstrokenTekst: String? {
        let nrs = rijstroken.map(\.nr).filter { $0 > 0 }
        guard let a = nrs.min(), let b = nrs.max() else { return nil }
        return a == b ? Lf("rijstrook %lld", a) : Lf("rijstrook %lld t/m %lld", a, b)
    }

    enum CodingKeys: String, CodingKey { case id, weg, km, zijde, lat, lon, richting, rijstroken }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        weg = ((try? c.decodeIfPresent(String.self, forKey: .weg)) ?? nil)?.uppercased() ?? ""
        km = c.getal(.km)
        zijde = WegZijde.normaal((try? c.decodeIfPresent(String.self, forKey: .zijde)) ?? nil)
        guard let la = c.getal(.lat), let lo = c.getal(.lon) else {
            throw DecodingError.dataCorruptedError(forKey: .lat, in: c, debugDescription: "geen positie")
        }
        lat = la; lon = lo
        richting = c.getal(.richting) ?? 90
        rijstroken = c.lossy(Rijstrook.self, .rijstroken).sorted { $0.nr < $1.nr }
        id = ((try? c.decodeIfPresent(String.self, forKey: .id)) ?? nil) ?? "msi|\(weg)|\(zijde)|\(la)|\(lo)"
    }
}

/// A text sign (DRIP) along the road.
struct Tekstbord: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let lat: Double
    let lon: Double
    let richting: Double?
    let weg: String?
    let zijde: String?
    let km: Double?
    let regels: [String]
    let afbeelding: URL?

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    /// "A31 Re 30,4", nil without a road.
    var plekTekst: String? {
        guard let weg, !weg.isEmpty else { return nil }
        return [weg, zijde, km.map(WegZijde.km)].compactMap { $0 }.joined(separator: " ")
    }

    enum CodingKeys: String, CodingKey { case id, lat, lon, richting, weg, zijde, km, regels, afbeelding }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        guard let la = c.getal(.lat), let lo = c.getal(.lon) else {
            throw DecodingError.dataCorruptedError(forKey: .lat, in: c, debugDescription: "geen positie")
        }
        lat = la; lon = lo
        richting = c.getal(.richting)
        weg = ((try? c.decodeIfPresent(String.self, forKey: .weg)) ?? nil)?.uppercased()
        let z = (try? c.decodeIfPresent(String.self, forKey: .zijde)) ?? nil
        zijde = z.map { WegZijde.normaal($0) }
        km = c.getal(.km)
        regels = c.lossy(String.self, .regels).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        afbeelding = ((try? c.decodeIfPresent(String.self, forKey: .afbeelding)) ?? nil).flatMap { URL(string: $0) }
        id = ((try? c.decodeIfPresent(String.self, forKey: .id)) ?? nil) ?? "drip|\(la)|\(lo)"
    }
}

/// A traffic jam on one carriageway.
struct WegFile: Decodable, Identifiable, Hashable {
    let weg: String
    let zijde: String
    /// "stilstaand" or "langzaam".
    let niveau: String
    /// Average speed in km/h.
    let snelheid: Int?
    /// Length in km.
    let lengte: Double?
    let coordinates: [CLLocationCoordinate2D]

    var id: String {
        let p = coordinates.first
        return "file|\(weg)|\(zijde)|\(p?.latitude ?? 0)|\(p?.longitude ?? 0)|\(coordinates.count)"
    }
    var isStilstaand: Bool { niveau != "langzaam" }
    var kleur: Color { isStilstaand ? Color(hex: 0xE5383B) : Color(hex: 0xFF9500) }
    /// The point halfway along the line, for the tap target.
    var midden: CLLocationCoordinate2D? { coordinates.isEmpty ? nil : coordinates[coordinates.count / 2] }
    /// "File A31 Re · stilstaand verkeer · gem. 8 km/u · 3 km"
    var tekst: String {
        var d = [Lf("File %@", [weg, zijde].filter { !$0.isEmpty }.joined(separator: " "))]
        d.append(isStilstaand ? L("stilstaand verkeer") : L("langzaam rijdend verkeer"))
        if let s = snelheid { d.append(Lf("gem. %lld km/u", s)) }
        if let l = lengte, l > 0 { d.append("\(l.formatted(.number.precision(.fractionLength(0...1)))) km") }
        return d.joined(separator: " · ")
    }

    static func == (a: WegFile, b: WegFile) -> Bool {
        a.id == b.id && a.niveau == b.niveau && a.snelheid == b.snelheid && a.lengte == b.lengte
    }
    func hash(into h: inout Hasher) { h.combine(id) }

    enum CodingKeys: String, CodingKey { case weg, zijde, niveau, snelheid, lengte, lijn }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        weg = ((try? c.decodeIfPresent(String.self, forKey: .weg)) ?? nil)?.uppercased() ?? ""
        zijde = WegZijde.normaal((try? c.decodeIfPresent(String.self, forKey: .zijde)) ?? nil)
        niveau = ((try? c.decodeIfPresent(String.self, forKey: .niveau)) ?? nil)?.lowercased() ?? "stilstaand"
        snelheid = c.getal(.snelheid).map { Int($0.rounded()) }
        lengte = c.getal(.lengte)
        // Points are [lat, lon]. In the Netherlands the latitude (50–54) is always bigger than the longitude (3–7.5),
        // so a pair the other way round is turned.
        let lijn = ((try? c.decodeIfPresent([[Double]].self, forKey: .lijn)) ?? nil) ?? []
        coordinates = lijn.compactMap { p in
            guard p.count >= 2 else { return nil }
            return p[0] >= p[1] ? CLLocationCoordinate2D(latitude: p[0], longitude: p[1]) : CLLocationCoordinate2D(latitude: p[1], longitude: p[0])
        }
    }
}

/// The whole answer of /v1/verkeer/weg.
struct WegBeeld: Decodable, Equatable {
    var bijgewerkt: Date?
    var palen: [WegPaal] = []
    var matrix: [Matrixbord] = []
    var tekstborden: [Tekstbord] = []
    var file: [WegFile] = []

    static let leeg = WegBeeld()
    init() {}

    /// Nothing active: then nothing is drawn (the hectometre signs alone mean nothing).
    var isLeeg: Bool { matrix.isEmpty && tekstborden.isEmpty && file.isEmpty }
    var tijdTekst: String? { bijgewerkt.map(Fmt.time) }

    enum CodingKeys: String, CodingKey { case bijgewerkt, palen, matrix, tekstborden, file }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        bijgewerkt = ((try? c.decodeIfPresent(String.self, forKey: .bijgewerkt)) ?? nil).flatMap { Fmt.parseISO($0) }
        palen = c.lossy(WegPaal.self, .palen)
        matrix = c.lossy(Matrixbord.self, .matrix).filter { b in b.rijstroken.contains { $0.beeld != .leeg && $0.beeld != .onbekend } }
        tekstborden = c.lossy(Tekstbord.self, .tekstborden).filter { !$0.regels.isEmpty || $0.afbeelding != nil }
        file = c.lossy(WegFile.self, .file).filter { $0.coordinates.count >= 2 }
    }

    /// Where a matrix sign is drawn: at the nearest hectometre sign of the same road and side (outside it), or on its
    /// own position when there is none within 600 m.
    struct MatrixPlek: Identifiable, Hashable {
        let bord: Matrixbord
        let lat: Double
        let lon: Double
        let richting: Double
        let bijPaal: Bool
        var id: String { bord.id }
        var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    }

    var matrixPlekken: [MatrixPlek] {
        matrix.map { b in
            let kandidaten = palen.filter { $0.zijde == b.zijde && (b.weg.isEmpty || $0.weg == b.weg) }
            let dichtst = kandidaten.min { Self.afstand($0.lat, $0.lon, b.lat, b.lon) < Self.afstand($1.lat, $1.lon, b.lat, b.lon) }
            if let p = dichtst, Self.afstand(p.lat, p.lon, b.lat, b.lon) < 600 {
                return MatrixPlek(bord: b, lat: p.lat, lon: p.lon, richting: p.richting, bijPaal: true)
            }
            return MatrixPlek(bord: b, lat: b.lat, lon: b.lon, richting: b.richting, bijPaal: false)
        }
    }

    /// Distance in metres (flat earth, fine for a few kilometres).
    static func afstand(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let dy = (lat2 - lat1) * 111_320
        let dx = (lon2 - lon1) * 111_320 * cos(lat1 * .pi / 180)
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// Loads the motorway view for one map (alert detail, the big map, Apple TV). Every view has its own store.
@MainActor
@Observable
final class WegBeeldStore {
    private(set) var beeld: WegBeeld = .leeg

    /// Around a point (alert detail), radius in metres (the server allows at most 6000).
    func laad(rond c: CLLocationCoordinate2D, straal: Int = 3000) async {
        let q = ["lat": String(format: "%.5f", c.latitude), "lon": String(format: "%.5f", c.longitude), "r": String(min(max(straal, 100), 6000))]
        await haal(q)
    }

    /// For an area on the big map: "minLon,minLat,maxLon,maxLat".
    func laad(bbox: String) async {
        await haal(["bbox": bbox])
    }

    func wis() { beeld = .leeg }

    private func haal(_ q: [String: String]) async {
        guard let b = try? await P2000API.shared.getJSON("/v1/verkeer/weg", query: q, as: WegBeeld.self) else { return }
        if b != beeld { beeld = b }
    }

    /// The bbox for the big map: only when zoomed in far (latitude span below 0.03), at most about 15 × 15 km.
    static func bbox(voor regio: MKCoordinateRegion?) -> String? {
        guard let r = regio, r.span.latitudeDelta > 0, r.span.latitudeDelta < 0.03 else { return nil }
        let halfLat = min(r.span.latitudeDelta, 0.13) / 2
        let halfLon = min(r.span.longitudeDelta, 0.2) / 2
        // Rounded, so a tiny movement of the map does not ask again.
        func f(_ v: Double) -> String { String(format: "%.3f", v) }
        return [f(r.center.longitude - halfLon), f(r.center.latitude - halfLat), f(r.center.longitude + halfLon), f(r.center.latitude + halfLat)]
            .joined(separator: ",")
    }
}

extension Melding {
    /// Worth asking the motorway view for: an alert with a hectometre post or a street, of the last 24 hours (older
    /// alerts would show today's signs). The server answers with empty lists when no motorway is near.
    var snelwegRelevant: Bool {
        hasCoordinate && (hectometerpaal != nil || hasStreet) && Date.now.timeIntervalSince(datum) < 24 * 3600
    }
}

/// What was tapped on the motorway view.
enum WegSelectie: Identifiable, Hashable {
    case matrix(Matrixbord)
    case tekst(Tekstbord)
    case file(WegFile)

    var id: String {
        switch self {
        case .matrix(let b): return "m-" + b.id
        case .tekst(let t): return "t-" + t.id
        case .file(let f): return "f-" + f.id
        }
    }
}

#if !os(watchOS)

// MARK: - Drawing

/// Text turned 90° clockwise (reads from top to bottom), in a box of `breedte` × `hoogte`.
private struct GedraaideTekst: View {
    let tekst: String
    let grootte: CGFloat
    var gewicht: Font.Weight = .bold
    let breedte: CGFloat
    let hoogte: CGFloat

    var body: some View {
        Text(verbatim: tekst)
            .font(.system(size: grootte, weight: gewicht))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .frame(width: hoogte, height: breedte)
            .rotationEffect(.degrees(90))
            .frame(width: breedte, height: hoogte)
    }
}

/// The green hectometre sign as along a Dutch motorway, upright (85 × 115, scaled): red road number top right,
/// the kilometre in a white frame on the left, "Li"/"Re" bottom right, all text turned 90°.
struct HectometerBordje: View {
    let weg: String
    let km: String
    let zijde: String
    /// Width in points (the height is 115/85 of it).
    var breedte: CGFloat = 34

    var body: some View {
        let s = breedte / 85
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 9 * s, style: .continuous).fill(Color(hex: 0x1F6E3B))
            RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                .strokeBorder(.white.opacity(0.85), lineWidth: max(1.5 * s, 0.6))
                .padding(3 * s)
            // Kilometre in a white frame.
            GedraaideTekst(tekst: km, grootte: 24 * s, gewicht: .heavy, breedte: 30 * s, hoogte: 91 * s)
                .padding(.horizontal, 3 * s)
                .overlay(RoundedRectangle(cornerRadius: 6 * s, style: .continuous).strokeBorder(.white, lineWidth: max(2.5 * s, 0.8)))
                .offset(x: 9 * s, y: 12 * s)
            // Red label with the road number, top right.
            GedraaideTekst(tekst: weg, grootte: 17 * s, breedte: 23 * s, hoogte: 50 * s)
                .background(Color(hex: 0xC8102E), in: RoundedRectangle(cornerRadius: 3 * s, style: .continuous))
                .offset(x: 52 * s, y: 10 * s)
            // Li / Re, bottom right.
            GedraaideTekst(tekst: zijde, grootte: 16 * s, breedte: 23 * s, hoogte: 40 * s)
                .offset(x: 52 * s, y: 66 * s)
        }
        .frame(width: 85 * s, height: 115 * s)
        .shadow(color: .black.opacity(0.35), radius: 2 * s, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Lf("Hectometerpaal %@", "\(weg) \(zijde) \(km)"))
    }
}

/// One lane of a matrix sign: a black square with its image.
struct RijstrookBeeld: View {
    let rijstrook: Rijstrook
    var vak: CGFloat = 16

    private static let rood = Color(hex: 0xE5383B)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: vak * 0.12, style: .continuous).fill(Color.black)
            beeld
        }
        .frame(width: vak, height: vak)
    }

    @ViewBuilder private var beeld: some View {
        switch rijstrook.beeld {
        case .snelheid:
            ZStack {
                if rijstrook.rood {
                    Circle().strokeBorder(Self.rood, lineWidth: vak * 0.1).padding(vak * 0.06)
                }
                Text(verbatim: rijstrook.waarde.map { "\($0)" } ?? "")
                    .font(.system(size: vak * ((rijstrook.waarde ?? 0) >= 100 ? 0.34 : 0.42), weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(vak * 0.14)
            }
        case .kruis:
            ZStack {
                Capsule().fill(Self.rood).frame(width: vak * 0.78, height: vak * 0.13).rotationEffect(.degrees(45))
                Capsule().fill(Self.rood).frame(width: vak * 0.78, height: vak * 0.13).rotationEffect(.degrees(-45))
            }
        case .pijl:
            Image(systemName: rijstrook.naarLinks ? "arrow.down.left" : "arrow.down.right")
                .font(.system(size: vak * 0.55, weight: .heavy))
                .foregroundStyle(.white)
        case .einde:
            Capsule().fill(.white).frame(width: vak * 0.8, height: vak * 0.09).rotationEffect(.degrees(-45))
        case .open:
            Image(systemName: "arrow.down")
                .font(.system(size: vak * 0.55, weight: .heavy))
                .foregroundStyle(Color(hex: 0x34C759))
        case .leeg, .onbekend:
            EmptyView()
        }
    }
}

/// A matrix sign: dark panel with one square per lane, lane 1 first.
struct MatrixbordView: View {
    let bord: Matrixbord
    var vak: CGFloat = 16

    var body: some View {
        HStack(spacing: vak * 0.15) {
            ForEach(Array(bord.rijstroken.enumerated()), id: \.offset) { _, r in
                RijstrookBeeld(rijstrook: r, vak: vak)
            }
        }
        .padding(vak * 0.18)
        .background(Color(hex: 0x1C1C1E), in: RoundedRectangle(cornerRadius: vak * 0.22, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
    }

    /// Outer size, for placing it next to the road.
    static func maat(_ bord: Matrixbord, vak: CGFloat) -> CGSize {
        let n = CGFloat(max(bord.rijstroken.count, 1))
        return CGSize(width: n * vak + (n - 1) * vak * 0.15 + 2 * vak * 0.18, height: vak + 2 * vak * 0.18)
    }
}

/// A text sign (DRIP): amber monospaced text on black, on a small post.
struct TekstbordView: View {
    let bord: Tekstbord
    var grootte: CGFloat = 7

    var body: some View {
        VStack(spacing: 0) {
            paneel
            .padding(.horizontal, grootte * 0.6)
            .padding(.vertical, grootte * 0.45)
            .background(Color.black, in: RoundedRectangle(cornerRadius: grootte * 0.3, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: grootte * 0.3, style: .continuous).strokeBorder(Color(white: 0.4), lineWidth: 1))
            Rectangle().fill(Color(white: 0.45)).frame(width: max(grootte * 0.28, 1.5), height: grootte * 1.4)
        }
        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Tekstbord") + (bord.regels.isEmpty ? "" : ": " + bord.regels.joined(separator: ", ")))
    }

    /// The text in amber, or (most signs only send a picture) the picture of the sign (192 × 128) in the black panel.
    @ViewBuilder private var paneel: some View {
        if bord.regels.isEmpty, let u = bord.afbeelding {
            AsyncImage(url: u) { fase in
                if let img = fase.image {
                    img.resizable().interpolation(.none).scaledToFit()
                } else {
                    Color.black
                }
            }
            .frame(width: grootte * 9, height: grootte * 6)
        } else {
            VStack(spacing: grootte * 0.15) {
                ForEach(Array(bord.regels.prefix(4).enumerated()), id: \.offset) { _, r in
                    Text(verbatim: r)
                        .font(.system(size: grootte, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(hex: 0xFFB000))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
    }
}

/// Places a drawing beside the road: turned with the road (and against the turn of the map) and moved sideways,
/// to the right of the direction of travel for "Re", to the left for "Li". The frame only holds the drawing, so the
/// map stays usable around it.
private struct LangsDeWeg<Inhoud: View>: View {
    let richting: Double
    let heading: Double
    let zijde: String
    /// From the road to the middle of the drawing, in points.
    let afstand: CGFloat
    let maat: CGSize
    @ViewBuilder let inhoud: Inhoud

    private var hoek: Double { (richting - heading) * .pi / 180 }
    private var kant: Double { zijde == "Li" ? -1 : 1 }
    private var dx: CGFloat { CGFloat(cos(hoek) * kant) * afstand }
    private var dy: CGFloat { CGFloat(sin(hoek) * kant) * afstand }
    private var straal: CGFloat { (maat.width * maat.width + maat.height * maat.height).squareRoot() / 2 }

    var body: some View {
        inhoud
            .frame(width: maat.width, height: maat.height)
            .rotationEffect(.degrees(richting - 90 - heading))
            .offset(x: dx, y: dy)
            .frame(width: 2 * (abs(dx) + straal), height: 2 * (abs(dy) + straal))
    }
}

/// Small tap target in the middle of a traffic jam.
private struct FileKnop: View {
    let file: WegFile
    var schaal: CGFloat = 1

    var body: some View {
        Image(systemName: "car.2.fill")
            .font(.system(size: 9 * schaal, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 20 * schaal, height: 20 * schaal)
            .background(file.kleur, in: Circle())
            .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .accessibilityLabel(file.tekst)
    }
}

/// The motorway view as map content: jams on the road surface, hectometre signs beside the road, matrix signs outside
/// them, text signs on their own position. `heading` is the heading of the map camera.
struct SnelwegLaag: MapContent {
    let beeld: WegBeeld
    var heading: Double = 0
    /// 1 on iPhone, iPad and Mac; bigger on Apple TV.
    var schaal: CGFloat = 1
    /// Kaartlagen › Wegen › Snelwegbeeld (2.1.1): matrix and text signs, hectometre signs.
    var toonMatrix = true
    var toonPalen = true
    var onTik: (WegSelectie) -> Void = { _ in }

    private var bordBreedte: CGFloat { 34 * schaal }
    private var bordHoogte: CGFloat { 46 * schaal }
    private var vak: CGFloat { 15 * schaal }
    private var tussen: CGFloat { 5 * schaal }

    var body: some MapContent {
        if !beeld.isLeeg {
            ForEach(beeld.file) { f in
                MapPolyline(coordinates: f.coordinates)
                    .stroke(f.kleur, style: StrokeStyle(lineWidth: 5 * schaal, lineCap: .round, lineJoin: .round))
            }
            ForEach(toonPalen ? beeld.palen : []) { p in
                Annotation(p.weg, coordinate: p.coordinate, anchor: .center) {
                    LangsDeWeg(richting: p.richting, heading: heading, zijde: p.zijde, afstand: tussen + bordHoogte / 2,
                               maat: CGSize(width: bordBreedte, height: bordHoogte)) {
                        HectometerBordje(weg: p.weg, km: p.kmTekst, zijde: p.zijde, breedte: bordBreedte)
                    }
                    .allowsHitTesting(false)
                }
                .annotationTitles(.hidden)
            }
            ForEach(toonMatrix ? beeld.matrixPlekken : []) { m in
                Annotation(L("Matrixbord"), coordinate: m.coordinate, anchor: .center) {
                    let maat = MatrixbordView.maat(m.bord, vak: vak)
                    LangsDeWeg(richting: m.richting, heading: heading, zijde: m.bord.zijde,
                               afstand: (m.bijPaal ? tussen + bordHoogte + tussen : tussen) + maat.height / 2, maat: maat) {
                        MatrixbordView(bord: m.bord, vak: vak)
                            .contentShape(Rectangle())
                            .onTapGesture { onTik(.matrix(m.bord)) }
                    }
                }
                .annotationTitles(.hidden)
            }
            ForEach(toonMatrix ? beeld.tekstborden : []) { t in
                Annotation(L("Tekstbord"), coordinate: t.coordinate, anchor: .bottom) {
                    TekstbordView(bord: t, grootte: 7 * schaal)
                        .contentShape(Rectangle())
                        .onTapGesture { onTik(.tekst(t)) }
                }
                .annotationTitles(.hidden)
            }
            ForEach(beeld.file) { f in
                if let m = f.midden {
                    Annotation(L("File"), coordinate: m, anchor: .center) {
                        FileKnop(file: f, schaal: schaal)
                            .onTapGesture { onTik(.file(f)) }
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
    }
}

// MARK: - Details

/// What a tapped matrix sign, text sign or jam shows (sheet on iPhone, iPad and Mac).
struct WegInfoView: View {
    let selectie: WegSelectie
    let bijgewerkt: Date?

    private var tijd: String? { bijgewerkt.map(Fmt.time) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch selectie {
            case .matrix(let b):
                Text(Lf("Matrixbord %@", b.plekTekst)).font(AppFont.heading(20))
                Text([b.rijstrokenTekst, tijd].compactMap { $0 }.joined(separator: " · "))
                    .font(AppFont.body(14)).foregroundStyle(.secondary)
                MatrixbordView(bord: b, vak: 46)
                ForEach(Array(b.rijstroken.enumerated()), id: \.offset) { _, r in
                    Text(verbatim: "\(Lf("Rijstrook %lld", r.nr)): \(r.tekst)").font(AppFont.body(15))
                }
            case .tekst(let t):
                Text([L("Tekstbord"), t.plekTekst].compactMap { $0 }.joined(separator: " ")).font(AppFont.heading(20))
                if let tijd { Text(tijd).font(AppFont.body(14)).foregroundStyle(.secondary) }
                TekstbordView(bord: t, grootte: 18)
                if !t.regels.isEmpty, let u = t.afbeelding {
                    AsyncImage(url: u) { fase in
                        if let img = fase.image { img.resizable().scaledToFit().frame(maxWidth: 320) }
                    }
                }
            case .file(let f):
                HStack(spacing: 10) {
                    Capsule().fill(f.kleur).frame(width: 6, height: 28)
                    Text(f.tekst).font(AppFont.heading(18)).fixedSize(horizontal: false, vertical: true)
                }
                if let tijd { Text(tijd).font(AppFont.body(14)).foregroundStyle(.secondary) }
            }
            Text(L("Bron: Rijkswaterstaat via NDW.")).font(AppFont.body(12)).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Short list for Apple TV next to the map (the TV map cannot be tapped).
struct WegBeeldLijst: View {
    let beeld: WegBeeld

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Op de snelweg")).font(AppFont.heading(24))
            ForEach(beeld.file) { f in
                Label(f.tekst, systemImage: "car.2.fill").font(AppFont.body(20, .semibold)).foregroundStyle(f.kleur)
            }
            ForEach(beeld.matrix) { b in
                HStack(spacing: 14) {
                    MatrixbordView(bord: b, vak: 30)
                    Text([Lf("Matrixbord %@", b.plekTekst), b.rijstrokenTekst].compactMap { $0 }.joined(separator: " · "))
                        .font(AppFont.body(18, .regular))
                }
            }
            ForEach(beeld.tekstborden) { t in
                TekstbordView(bord: t, grootte: 16)
            }
            if let tijd = beeld.tijdTekst {
                Text(Lf("Bijgewerkt %@ · Rijkswaterstaat via NDW", tijd)).font(AppFont.body(14, .regular)).foregroundStyle(.secondary)
            }
        }
    }
}

#endif
