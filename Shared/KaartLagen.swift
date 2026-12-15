import SwiftUI
import CoreLocation

/// Map layers that can each be switched on or off (phase 5).
enum KaartLaag: String, CaseIterable, Identifiable {
    case p2000, nlalert, burgernet, kind, vnog, knmi, knmiNL, verkeer, verkeerNL, flitsers, werkgebied, kazernes, ziekenhuizen, helikopters, buienradar, regio, regios

    var id: String { rawValue }

    /// On by default: everything except the stations, the rain radar and the speed cameras (they make the map busy).
    static let standaard: Set<String> = Set(allCases.filter { ![.kazernes, .buienradar, .flitsers, .regio, .regios, .verkeerNL, .knmiNL].contains($0) }.map(\.rawValue))

    var titel: String {
        switch self {
        case .p2000: return L("P2000-meldingen")
        case .nlalert: return "NL-Alert"
        case .burgernet: return "Burgernet"
        case .kind: return L("AMBER Alert en Vermist Kind Alert")
        case .vnog: return L("VNOG-incidenten")
        case .knmi: return L("KNMI-weer")
        case .knmiNL: return L("Weercodes in heel Nederland")
        case .verkeer: return L("Verkeer")
        case .verkeerNL: return L("Verkeer in heel Nederland")
        case .flitsers: return L("Flitsers (vast)")
        case .werkgebied: return L("Grens werkgebied")
        case .kazernes: return L("Kazernes en posten")
        case .ziekenhuizen: return L("Ziekenhuizen en vliegbases")
        case .helikopters: return L("Luchtvaart (live)")
        case .buienradar: return L("Buienradar (KNMI)")
        case .regio: return L("Grens veiligheidsregio")
        case .regios: return L("Veiligheidsregio's")
        }
    }

    var systemImage: String {
        switch self {
        case .p2000: return "light.beacon.max.fill"
        case .nlalert: return "exclamationmark.triangle.fill"
        case .burgernet: return "megaphone.fill"
        case .kind: return "figure.child"
        case .vnog: return "exclamationmark.shield.fill"
        case .knmi: return "cloud.sun.rain.fill"
        case .knmiNL: return "cloud.bolt.rain.fill"
        case .verkeer: return "car.side.fill"
        case .verkeerNL: return "road.lanes"
        case .flitsers: return "camera.fill"
        case .werkgebied: return "skew"
        case .kazernes: return "building.2.fill"
        case .ziekenhuizen: return "cross.case.fill"
        case .helikopters: return "airplane"
        case .buienradar: return "cloud.rain.fill"
        case .regio: return "map"
        case .regios: return "square.on.square.dashed"
        }
    }
}

/// The layers per category, as they are listed under "Kaartlagen".
enum KaartLaagGroep: String, CaseIterable, Identifiable {
    case meldingen, lucht, verkeer, posten, kaart

    var id: String { rawValue }
    var titel: String {
        switch self {
        case .meldingen: return L("Meldingen en alerts")
        case .lucht: return L("Lucht")
        case .verkeer: return L("Verkeer")
        case .posten: return L("Posten en ziekenhuizen")
        case .kaart: return L("Kaart")
        }
    }
    var lagen: [KaartLaag] {
        switch self {
        // 2.1.1: one switch per subject. "Weercodes in heel Nederland" and "Verkeer in heel Nederland" are the
        // choice "Mijn regio / Heel Nederland" under KNMI-weer and Verkeer; "Grens veiligheidsregio" is gone
        // (Veiligheidsregio's with Regio-indeling does the same).
        case .meldingen: return [.p2000, .nlalert, .burgernet, .kind, .vnog, .knmi]
        case .lucht: return [.helikopters]
        case .verkeer: return [.verkeer, .flitsers]
        case .posten: return [.kazernes, .ziekenhuizen]
        case .kaart: return [.werkgebied, .regios, .buienradar]
        }
    }
}

extension AppSettings {
    func laag(_ l: KaartLaag) -> Bool { kaartLagen.contains(l.rawValue) }
    func setLaag(_ l: KaartLaag, _ on: Bool) {
        if on { kaartLagen.insert(l.rawValue) } else { kaartLagen.remove(l.rawValue) }
    }

    /// The one switch of a layer in the list (2.1.1). KNMI-weer is on with either the region or the national layer.
    func laagSchakelaar(_ l: KaartLaag) -> Bool {
        l == .knmi ? (laag(.knmi) || laag(.knmiNL)) : laag(l)
    }
    func setLaagSchakelaar(_ l: KaartLaag, _ on: Bool) {
        var v = kaartLagen
        switch (l, on) {
        case (.knmi, false): v.remove(KaartLaag.knmi.rawValue); v.remove(KaartLaag.knmiNL.rawValue)
        default: if on { v.insert(l.rawValue) } else { v.remove(l.rawValue) }
        }
        kaartLagen = v
    }

    /// Layers with a choice "Mijn regio / Heel Nederland" and the layer that stands for Heel Nederland.
    static func landelijkeVariant(van l: KaartLaag) -> KaartLaag? {
        switch l {
        case .verkeer: return .verkeerNL
        case .knmi: return .knmiNL
        default: return nil
        }
    }
    /// Verkeer: "Heel Nederland" is the existing extra layer verkeerNL (only with Verkeer on, as before).
    /// KNMI-weer: "Mijn regio" = the warning areas of the region; "Heel Nederland" = the weather codes of the whole
    /// country, with the warnings of the region kept (they can be tapped).
    func laagHeelNL(_ l: KaartLaag) -> Bool {
        guard let nl = Self.landelijkeVariant(van: l) else { return false }
        return laag(nl)
    }
    func setLaagHeelNL(_ l: KaartLaag, _ heelNL: Bool) {
        guard let nl = Self.landelijkeVariant(van: l) else { return }
        var v = kaartLagen
        if heelNL { v.insert(nl.rawValue) } else { v.remove(nl.rawValue) }
        v.insert(l.rawValue)
        kaartLagen = v
    }

    /// 2.1.1: the old layer "Grens veiligheidsregio" (raw value "regio") is gone. Was it on, then the layer
    /// "Veiligheidsregio's" goes on with only Noord- en Oost-Gelderland ticked (if that layer was not on already).
    /// Runs whenever "regio" is in the stored layers (also when an older version on another device sets it again).
    func migreerKaartLagen211() {
        guard kaartLagen.contains(KaartLaag.regio.rawValue) else { return }
        var v = kaartLagen
        v.remove(KaartLaag.regio.rawValue)
        if !v.contains(KaartLaag.regios.rawValue) {
            v.insert(KaartLaag.regios.rawValue)
            verborgenRegios = Set((1...25).filter { $0 != Self.eigenVeiligheidsregio }.map(String.init))
            // Checked against the names once the regions are loaded (VeiligheidsregioStore.laad).
            UserDefaults.standard.set(true, forKey: Self.regioControleSleutel)
        }
        kaartLagen = v
    }

    static let regioControleSleutel = "laag.regio.211.controle"

    /// After the migration above: tick only the region whose name is Noord- en Oost-Gelderland, by name, in case
    /// the server numbers the regions differently.
    func controleerEigenRegio(_ regios: [Veiligheidsregio]) {
        guard UserDefaults.standard.bool(forKey: Self.regioControleSleutel), !regios.isEmpty else { return }
        UserDefaults.standard.removeObject(forKey: Self.regioControleSleutel)
        guard let eigen = regios.first(where: { $0.naam.localizedCaseInsensitiveContains("Noord- en Oost") }) else { return }
        let verborgen = Set(regios.map(\.nr).filter { $0 != eigen.nr }.map(String.init))
        if verborgenRegios != verborgen { verborgenRegios = verborgen }
    }

    /// Number of the safety region Noord- en Oost-Gelderland in /v1/veiligheidsregios (CBS numbering, VR06).
    static let eigenVeiligheidsregio = 6
}

// MARK: - Border of the safety region

/// The border of the safety region Noord- en Oost-Gelderland (CBS, via PDOK), asked once from the server.
@MainActor
@Observable
final class RegioStore {
    static let shared = RegioStore()
    private(set) var ringen: [[CLLocationCoordinate2D]] = []
    @ObservationIgnored private var bezig = false

    func laad() async {
        guard ringen.isEmpty, !bezig else { return }
        bezig = true
        defer { bezig = false }
        struct Antwoord: Decodable { let ringen: [[[Double]]] }
        guard let a = try? await P2000API.shared.getJSON("v1/veiligheidsregio", as: Antwoord.self) else { return }
        ringen = a.ringen.map { $0.compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil } }
    }
}

// MARK: - All 25 safety regions (GET /v1/veiligheidsregios)

/// One safety region: only its border is drawn, in its own colour (no fill, no label on the map).
struct Veiligheidsregio: Identifiable, Sendable {
    let nr: Int
    let naam: String
    let kleur: Color
    /// Rings (a multipolygon flattened), each closed.
    let vlakken: [[CLLocationCoordinate2D]]
    let minLat: Double, maxLat: Double, minLon: Double, maxLon: Double

    var id: Int { nr }

    /// Whether a point lies inside the region (even-odd over all rings, so holes count too).
    func bevat(_ c: CLLocationCoordinate2D) -> Bool {
        guard c.latitude >= minLat, c.latitude <= maxLat, c.longitude >= minLon, c.longitude <= maxLon else { return false }
        var binnen = false
        for ring in vlakken where ring.count >= 3 {
            var j = ring.count - 1
            for i in 0..<ring.count {
                let a = ring[i], b = ring[j]
                if (a.latitude > c.latitude) != (b.latitude > c.latitude) {
                    let x = (b.longitude - a.longitude) * (c.latitude - a.latitude) / (b.latitude - a.latitude) + a.longitude
                    if c.longitude < x { binnen.toggle() }
                }
                j = i
            }
        }
        return binnen
    }

    /// "#2F6FDE" → colour (A-Alerts red when the server sends something else).
    static func kleur(_ hex: String?) -> Color {
        let h = (hex ?? "").trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return Theme.red }
        return Color(hex: v)
    }
}

/// The regions, asked once per session from the server and kept in the caches folder for offline use.
@MainActor
@Observable
final class VeiligheidsregioStore {
    static let shared = VeiligheidsregioStore()
    private(set) var regios: [Veiligheidsregio] = []
    @ObservationIgnored private var bezig = false
    @ObservationIgnored private var geladen = false

    private struct Antwoord: Decodable {
        struct Regio: Decodable {
            let nr: Int?
            let naam: String?
            let kleur: String?
            let vlakken: [[[Double]]]?
        }
        let regios: [Regio]
    }

    private static var bestand: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("veiligheidsregios.v1.json")
    }

    func laad() async {
        guard !geladen, !bezig else { return }
        bezig = true
        defer { bezig = false }
        if regios.isEmpty, let url = Self.bestand, let data = try? Data(contentsOf: url) { regios = Self.lees(data) }
        guard let data = try? await P2000API.shared.getData("v1/veiligheidsregios") else { return }
        let nieuw = Self.lees(data)
        guard !nieuw.isEmpty else { return }
        regios = nieuw
        geladen = true
        AppSettings.shared.controleerEigenRegio(nieuw)
        if let url = Self.bestand { try? data.write(to: url, options: .atomic) }
    }

    /// The region the point lies in (nil outside the Netherlands).
    func regio(op c: CLLocationCoordinate2D) -> Veiligheidsregio? {
        regios.first { $0.bevat(c) }
    }

    private static func lees(_ data: Data) -> [Veiligheidsregio] {
        guard let a = try? JSONDecoder().decode(Antwoord.self, from: data) else { return [] }
        return a.regios.compactMap { r -> Veiligheidsregio? in
            guard let nr = r.nr, let naam = r.naam, !naam.isEmpty else { return nil }
            let ringen: [[CLLocationCoordinate2D]] = (r.vlakken ?? []).compactMap { ring in
                var pts = ring.compactMap { $0.count >= 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
                guard pts.count >= 3 else { return nil }
                if let f = pts.first, let l = pts.last, f.latitude != l.latitude || f.longitude != l.longitude { pts.append(f) }
                return pts
            }
            let alle = ringen.flatMap { $0 }
            guard !alle.isEmpty else { return nil }
            let lats = alle.map(\.latitude), lons = alle.map(\.longitude)
            return Veiligheidsregio(nr: nr, naam: naam, kleur: Veiligheidsregio.kleur(r.kleur), vlakken: ringen,
                                   minLat: lats.min()!, maxLat: lats.max()!, minLon: lons.min()!, maxLon: lons.max()!)
        }
        .sorted { $0.nr < $1.nr }
    }
}

extension AppSettings {
    /// Whether a region is ticked in "Regio-indeling" (all are, until one is switched off).
    func regioZichtbaar(_ nr: Int) -> Bool { !verborgenRegios.contains(String(nr)) }
}

/// "● Regio Noord- en Oost-Gelderland": the region in the middle of the map (no labels on the map itself).
struct RegioPil: View {
    let regio: Veiligheidsregio
    var groot = false

    var body: some View {
        HStack(spacing: groot ? 10 : 6) {
            Circle().fill(regio.kleur).frame(width: groot ? 14 : 9, height: groot ? 14 : 9)
            Text(Lf("Regio %@", regio.naam))
                .font(AppFont.body(groot ? 20 : 12, .semibold, relativeTo: .caption))
                .lineLimit(1)
        }
        .padding(.horizontal, groot ? 16 : 10)
        .padding(.vertical, groot ? 9 : 6)
        .background(.regularMaterial, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - KNMI codes in all of the Netherlands

/// One KNMI warning area anywhere in the Netherlands (GET /v1/weer/landelijk). Only a map layer: never a push.
struct WeerGebied: Decodable, Identifiable, Sendable {
    let id: String
    let soort: String
    let niveau: String
    let gebied_naam: String?
    let start: String
    let einde: String
    let status: String
    let verwachting: String?
    let gebied: [[[Double]]]?
    /// Rings as coordinates ([lon, lat] pairs from the server, like GeoJSON).
    var ringen: [[CLLocationCoordinate2D]] {
        (gebied ?? []).map { $0.compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil } }.filter { $0.count >= 3 }
    }
    var kleur: Color { Waarschuwing.codeColor(niveau) }
    var codeTekst: String {
        switch niveau {
        case "red": return L("Code rood")
        case "orange": return L("Code oranje")
        default: return L("Code geel")
        }
    }
    /// Middle of the biggest ring, for the label on the map.
    var midden: CLLocationCoordinate2D? {
        guard let r = ringen.max(by: { $0.count < $1.count }), !r.isEmpty else { return nil }
        return CLLocationCoordinate2D(latitude: r.map(\.latitude).reduce(0, +) / Double(r.count), longitude: r.map(\.longitude).reduce(0, +) / Double(r.count))
    }
}

/// Loaded every 5 minutes while the layer "Weercodes in heel Nederland" is on.
@MainActor
@Observable
final class WeerNLStore {
    static let shared = WeerNLStore()
    private(set) var gebieden: [WeerGebied] = []

    func vernieuw() async {
        struct Antwoord: Decodable { let items: [WeerGebied] }
        guard let a = try? await P2000API.shared.getJSON("v1/weer/landelijk", as: Antwoord.self) else { return }
        gebieden = a.items
    }
}

