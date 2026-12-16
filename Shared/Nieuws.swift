import Foundation
import SwiftUI

/// Tab Nieuws: police news about our places, an article per KNMI weather warning and a liveblog per
/// Burgernet, AMBER Alert and Vermist Kind Alert (with messages the beheer adds).
/// Police texts come from politie.nl (source named); their photos are never shown: the server gives an A-Alerts image.
struct NieuwsItem: Decodable, Identifiable, Hashable, Sendable {
    enum Soort: String, Decodable, Sendable, CaseIterable { case politie, weer, liveblog, regionaal }

    let id: String
    let soort: Soort
    let bron: String
    let titel: String
    let intro: String?
    let plaats: String?
    let at: Date
    let bijgewerkt: Date?
    let start: Date?
    let status: String?
    let niveau: String?
    let categorie: String?
    let afbeelding: URL?
    let link: URL?
    let bronUrl: URL?
    let waarschuwing: String?
    let aantal: Int?
    /// Set in the beheer: shown as a liveblog (label and banner). Older servers: every Burgernet/AMBER/Vermist Kind item.
    let isLiveblog: Bool
    /// Photographer of the stock photo when it needs a credit ("JS Fotografie"), or the source of the photo (112 Nieuws, Omroep Gelderland).
    let fotoBron: String?
    /// Regional news: tapping opens the source's own article in the app (web view) instead of a detail page.
    let extern: Bool
    /// The same incident at other regional sources (De Stentor, Omroep Gelderland …): one item with "Ook bij …".
    let ook: [NieuwsOok]
    /// The original photo of the article itself (2.1.1): 112 Nieuws feed photo; for politie.nl a small picture (not used in the lists).
    let bronFoto: URL?
    /// Photographer or press agency of `bronFoto`, when the source names one ("John Stevens").
    let bronFotoCredit: String?

    enum CodingKeys: String, CodingKey {
        case id, soort, bron, titel, intro, plaats, at, bijgewerkt, start, status, niveau, categorie, afbeelding, link, waarschuwing, aantal, liveblog, extern, ook
        case fotoBron = "foto_bron"
        case bronUrl = "bron_url"
        case bronFoto = "bron_foto"
        case bronFotoCredit = "bron_foto_credit"
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        soort = try c.decode(Soort.self, forKey: .soort)
        bron = try c.decode(String.self, forKey: .bron)
        titel = try c.decode(String.self, forKey: .titel)
        intro = try c.decodeIfPresent(String.self, forKey: .intro)
        plaats = try c.decodeIfPresent(String.self, forKey: .plaats)
        at = NieuwsItem.datum(try c.decode(String.self, forKey: .at)) ?? Date()
        bijgewerkt = (try c.decodeIfPresent(String.self, forKey: .bijgewerkt)).flatMap(NieuwsItem.datum)
        start = (try? c.decodeIfPresent(String.self, forKey: .start)).flatMap { $0 }.flatMap(NieuwsItem.datum)
        status = try c.decodeIfPresent(String.self, forKey: .status)
        niveau = try c.decodeIfPresent(String.self, forKey: .niveau)
        categorie = try c.decodeIfPresent(String.self, forKey: .categorie)
        afbeelding = (try c.decodeIfPresent(String.self, forKey: .afbeelding)).flatMap(URL.init(string:))
        link = (try c.decodeIfPresent(String.self, forKey: .link)).flatMap(URL.init(string:))
        bronUrl = (try c.decodeIfPresent(String.self, forKey: .bronUrl)).flatMap(URL.init(string:))
        waarschuwing = try c.decodeIfPresent(String.self, forKey: .waarschuwing)
        aantal = try c.decodeIfPresent(Int.self, forKey: .aantal)
        isLiveblog = (try? c.decodeIfPresent(Bool.self, forKey: .liveblog)) ?? (soort == .liveblog)
        fotoBron = (try? c.decodeIfPresent(String.self, forKey: .fotoBron)) ?? nil
        extern = ((try? c.decodeIfPresent(Bool.self, forKey: .extern)) ?? nil) ?? false
        ook = ((try? c.decodeIfPresent([NieuwsOok].self, forKey: .ook)) ?? nil) ?? []
        bronFoto = ((try? c.decodeIfPresent(String.self, forKey: .bronFoto)) ?? nil).flatMap(URL.init(string:))
        bronFotoCredit = ((try? c.decodeIfPresent(String.self, forKey: .bronFotoCredit)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The photo in the Actueel list: for 112 Nieuws the original photo of the article when the server sends it,
    /// otherwise (and for every other kind) `afbeelding` as before.
    var lijstFoto: URL? { soort == .regionaal ? (bronFoto ?? afbeelding) : afbeelding }
    /// Stookwijzer news (categorie "stookwijzer", 2.1.1): shown with its own banner.
    var isStookwijzer: Bool { categorie == "stookwijzer" || bron == "stookwijzer" }
    /// Credit under that photo ("Foto: John Stevens"), only for the original 112 Nieuws photo.
    var lijstFotoCredit: String? { soort == .regionaal && bronFoto != nil ? bronFotoCredit : nil }

    /// All sources of this article, the leading one first (for the source switch in the web view).
    var bronnen: [(naam: String, url: URL)] {
        guard let eigen = externeUrl else { return [] }
        return [(bronNaam, eigen)] + ook.compactMap { o in o.bronUrl.map { (o.bronNaam ?? o.bron, $0) } }
    }
    /// "Ook bij De Stentor en Omroep Gelderland".
    var ookBij: String? {
        let namen = ook.map { $0.bronNaam ?? $0.bron }
        guard !namen.isEmpty else { return nil }
        let lijst = namen.count == 1 ? namen[0] : namen.dropLast().joined(separator: ", ") + " " + L("en") + " " + namen.last!
        return Lf("Ook bij %@", lijst)
    }

    /// The source article to open in the app, for regional news.
    var externeUrl: URL? { extern ? bronUrl : nil }

    /// Filter chips: "Liveblogs" follows the beheer switch, the others the kind of item.
    func hoortBij(_ filter: Soort?) -> Bool {
        guard let filter else { return true }
        return filter == .liveblog ? isLiveblog : soort == filter
    }

    static func datum(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    var isAfgerond: Bool { status == "afgerond" }
    var isLive: Bool { soort == .liveblog && !isAfgerond }
    var laatste: Date { max(bijgewerkt ?? at, at) }

    /// Label on the photo: "Liveblog · Burgernet", "Politie · Ugchelen", "Weer · Code oranje".
    var label: String { isLiveblog ? "\(L("Liveblog")) · \(basisLabel)" : basisLabel }

    private var basisLabel: String {
        switch soort {
        case .liveblog: return bronNaam
        case .politie: return "\(L("Politie"))\(plaats.map { " · \($0)" } ?? "")"
        case .weer: return "\(L("Weer")) · \(Waarschuwing.codeLabel(niveau))"
        case .regionaal: return "\(bronNaam)\(plaats.map { " · \($0)" } ?? "")"
        }
    }

    /// Source line under police and 112 Nieuws articles, with the photo credit when there is one.
    var bronRegel: String? {
        switch soort {
        case .regionaal:
            if bron == "gld" { return L("Bron: Omroep Gelderland (gld.nl). Foto: Omroep Gelderland.") }
            if bron == "stentor" { return L("Bron: De Stentor (destentor.nl). Foto: De Stentor.") }
            return fotoBron.map { Lf("Bron: 112 Nieuws Nederland (112nieuws.net), met toestemming. Foto: %@.", $0) } ?? L("Bron: 112 Nieuws Nederland (112nieuws.net), met toestemming. De foto is een stockfoto.")
        case .politie: return fotoBron.map { Lf("Bron: politie.nl. Foto: %@.", $0) } ?? L("Bron: politie.nl. De afbeelding is een stockfoto.")
        default: return nil
        }
    }

    var bronNaam: String {
        switch bron {
        case "burgernet": return "Burgernet"
        case "amber": return "AMBER Alert"
        case "vermistkind": return L("Vermist Kind")
        case "vnog": return "VNOG"
        case "nlalert": return "NL-Alert"
        case "knmi": return "KNMI"
        case "112nieuws": return "112 Nieuws"
        case "gld": return "Omroep Gelderland"
        case "stentor": return "De Stentor"
        default: return L("Politie")
        }
    }

    /// Small icon next to the label (same images as the warnings).
    var icoon: String? {
        switch bron {
        case "burgernet", "amber", "vermistkind", "knmi", "nlalert", "vnog": return "icon_\(bron)"
        case "112nieuws", "gld", "stentor":
            switch categorie {
            case "brand": return "icon_brandweer"
            case "traumaheli": return "icon_traumaheli"
            case "politie": return "icon_politie"
            default: return "icon_ambulance"
            }
        default: return "icon_politie"
        }
    }

    var kleur: Color {
        switch bron {
        case "burgernet": return Color(hex: 0x0067B1)
        case "amber": return Color(hex: 0xEC6E24)
        case "vermistkind": return Color(hex: 0x1B265E)
        case "vnog": return Color(hex: 0x48277F)
        case "nlalert": return Color(hex: 0x1D1D1F)
        case "knmi": return Waarschuwing.codeColor(niveau ?? "yellow")
        case "112nieuws": return Color(hex: 0xDC2626)
        case "gld": return Color(hex: 0x0A5BA5)
        case "stentor": return Color(hex: 0x1F3E7A)
        default: return Color(hex: 0x1E3A8C)
        }
    }
}

struct NieuwsDetail: Decodable, Sendable {
    struct Alinea: Decodable, Hashable, Sendable { let titel: String?; let tekst: String }
    struct Bericht: Decodable, Hashable, Sendable, Identifiable {
        let serverId: Int?
        let at: Date
        let soort: String
        let door: String
        let titel: String?
        let tekst: String
        let plaats: String?
        let foto: URL?
        let url: URL?
        var id: String { "\(serverId.map(String.init) ?? "b")-\(at.timeIntervalSince1970)-\(tekst.hashValue)" }
        /// Added by A-Alerts (beheer) instead of the official source.
        var isEigen: Bool { door == "a-alerts" }

        enum CodingKeys: String, CodingKey { case serverId = "id", at, soort, door, titel, tekst, plaats, foto, url }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            serverId = try? c.decodeIfPresent(Int.self, forKey: .serverId)
            at = (try c.decodeIfPresent(String.self, forKey: .at)).flatMap(NieuwsItem.datum) ?? Date()
            soort = (try c.decodeIfPresent(String.self, forKey: .soort)) ?? "update"
            door = (try c.decodeIfPresent(String.self, forKey: .door)) ?? ""
            titel = try c.decodeIfPresent(String.self, forKey: .titel)
            tekst = (try c.decodeIfPresent(String.self, forKey: .tekst)) ?? ""
            plaats = try c.decodeIfPresent(String.self, forKey: .plaats)
            foto = (try c.decodeIfPresent(String.self, forKey: .foto)).flatMap(URL.init(string:))
            url = (try c.decodeIfPresent(String.self, forKey: .url)).flatMap(URL.init(string:))
        }
    }

    let item: NieuwsItem
    let alineas: [Alinea]
    let tijdlijn: [Bericht]
    let bronNaam: String?
    /// Weather articles: the content in the layout of knmi.nl (map, headline, code, advice).
    let weer: WeerArtikel?

    enum CodingKeys: String, CodingKey { case alineas, tijdlijn, bronNaam = "bron_naam", weer }
    init(from d: Decoder) throws {
        item = try NieuwsItem(from: d)
        let c = try d.container(keyedBy: CodingKeys.self)
        alineas = (try? c.decodeIfPresent([Alinea].self, forKey: .alineas)) ?? []
        tijdlijn = (try? c.decodeIfPresent([Bericht].self, forKey: .tijdlijn)) ?? []
        bronNaam = try c.decodeIfPresent(String.self, forKey: .bronNaam)
        weer = try? c.decodeIfPresent(WeerArtikel.self, forKey: .weer)
    }
}

/// One item that fails to decode is skipped, never the whole list.
private struct LosNieuws: Decodable {
    let item: NieuwsItem?
    init(from d: Decoder) throws { item = try? NieuwsItem(from: d) }
}

extension P2000API {
    func nieuws(soort: NieuwsItem.Soort? = nil, limit: Int = 100, before: Date? = nil) async throws -> [NieuwsItem] {
        var q = Landelijk.query(.nieuws)
        q["limit"] = String(limit)
        if let soort { q["soort"] = soort.rawValue }
        if let before {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            q["before"] = f.string(from: before)
        }
        return try await getJSON("v1/nieuws", query: q, as: [LosNieuws].self).compactMap(\.item)
    }

    /// Everything the server keeps (30 days, every kind): pages of 100, further back with `before`
    /// (the server sorts on the last update, so the cursor is the oldest `laatste` of the page).
    func alleNieuws(maxPaginas: Int = 10) async throws -> [NieuwsItem] {
        var alles: [NieuwsItem] = []
        var gezien = Set<String>()
        var voor: Date?
        for _ in 0..<maxPaginas {
            let pagina = try await nieuws(limit: 100, before: voor)
            for item in pagina where gezien.insert(item.id).inserted { alles.append(item) }
            guard pagina.count >= 100, let oudste = pagina.map(\.laatste).min(), oudste != voor else { break }
            voor = oudste
        }
        return alles
    }

    func nieuws(id: String) async throws -> NieuwsDetail {
        try await getJSON("v1/nieuws/\(id)", as: NieuwsDetail.self)
    }
}

/// The list for the tab (kept per app run, refreshed every two minutes while visible).
@MainActor
@Observable
final class NieuwsStore {
    static let shared = NieuwsStore()
    var items: [NieuwsItem] = []
    var loading = false
    var error: String?
    private var lastLoad: Date?

    func load(force: Bool = false) async {
        if !force, let lastLoad, Date().timeIntervalSince(lastLoad) < 60, !items.isEmpty { return }
        loading = items.isEmpty
        defer { loading = false }
        do {
            items = try await P2000API.shared.alleNieuws()
            error = nil
            lastLoad = Date()
        } catch {
            if items.isEmpty { self.error = error.localizedDescription }
        }
    }
}

extension NieuwsItem {
    /// "zojuist", "12 min geleden", "vandaag 14:05", "gisteren 21:44", "3 nov 09:30".
    static func wanneer(_ d: Date) -> String {
        let s = Date().timeIntervalSince(d)
        if s < 60 { return L("zojuist") }
        if s < 3600 { return Lf("%lld min geleden", Int(s / 60)) }
        let cal = Calendar.current
        let tijd = d.formatted(date: .omitted, time: .shortened)
        if cal.isDateInToday(d) { return "\(L("vandaag")) \(tijd)" }
        if cal.isDateInYesterday(d) { return "\(L("gisteren")) \(tijd)" }
        return "\(d.formatted(.dateTime.day().month(.abbreviated))) \(tijd)"
    }
}

/// The same incident at another regional source.
struct NieuwsOok: Decodable, Hashable, Sendable {
    let id: String
    let bron: String
    let bronNaam: String?
    let titel: String
    let bronUrl: URL?
    enum CodingKeys: String, CodingKey { case id, bron, titel, bronNaam = "bron_naam", bronUrl = "bron_url" }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        bron = (try? c.decode(String.self, forKey: .bron)) ?? ""
        bronNaam = try? c.decodeIfPresent(String.self, forKey: .bronNaam)
        titel = (try? c.decode(String.self, forKey: .titel)) ?? ""
        bronUrl = ((try? c.decodeIfPresent(String.self, forKey: .bronUrl)) ?? nil).flatMap(URL.init(string:))
    }
}
