import Foundation
import SwiftUI

// MARK: - Dienst (discipline)

enum Dienst: String, CaseIterable, Codable, Identifiable, Hashable {
    case brandweer, ambulance, politie, traumaheli, kustwacht, onbekend

    var id: String { rawValue }

    /// Maps the raw `dienst` value from the API (also handles lifeliner/mmt).
    init(raw: String?) {
        let value = (raw ?? "").lowercased()
        switch value {
        case "lifeliner", "mmt", "traumaheli": self = .traumaheli
        default: self = Dienst(rawValue: value) ?? .onbekend
        }
    }

    /// The disciplines a user can filter on (same as the website).
    static let selectable: [Dienst] = [.brandweer, .ambulance, .politie, .traumaheli]

    var label: String {
        switch self {
        case .brandweer: return L("Brandweer")
        case .ambulance: return L("Ambulance")
        case .politie: return L("Politie")
        case .traumaheli: return L("Traumaheli")
        case .kustwacht: return L("Kustwacht")
        case .onbekend: return L("Onbekend")
        }
    }

    /// The map pin artwork from a-alerts.nl.
    var markerImage: String? {
        switch self {
        case .brandweer, .ambulance, .politie, .traumaheli: return "marker_\(rawValue)"
        default: return nil
        }
    }

    /// The list icon artwork from a-alerts.nl.
    var iconImage: String? {
        switch self {
        case .brandweer, .ambulance, .politie, .traumaheli: return "icon_\(rawValue)"
        default: return nil
        }
    }

    var systemImage: String {
        switch self {
        case .brandweer: return "flame.fill"
        case .ambulance: return "cross.case.fill"
        case .politie: return "shield.lefthalf.filled"
        case .traumaheli: return "airplane"
        case .kustwacht: return "water.waves"
        case .onbekend: return "questionmark.circle.fill"
        }
    }

    /// Readable on light and dark backgrounds (yellow becomes amber).
    var textColor: Color {
        switch self {
        case .ambulance: return Color(light: 0xB45309, dark: 0xFACC15)
        case .politie: return Color(light: 0x15428B, dark: 0x7FA7E8)
        default: return color
        }
    }

    var color: Color {
        switch self {
        case .brandweer: return Color(hex: 0xE30613)
        case .ambulance: return Color(hex: 0xF4C400)
        case .politie: return Color(hex: 0x15428B)
        case .traumaheli: return Color(hex: 0x9333EA)
        case .kustwacht: return Color(hex: 0x0891B2)
        case .onbekend: return Color(hex: 0x6B7280)
        }
    }
}

// MARK: - Melding

struct Eenheid: Codable, Hashable {
    var code: String?
    var naam: String?
    var type: String?
    var regio: String?
}

struct Voertuig: Codable, Hashable {
    var nra: String?
    var nrb: String?
    var label: String?
}

struct Weer: Codable, Hashable {
    var temp: Double?
    var description: String?
    var clouds: Double?
    var windSpeed: Double?
    var windDirection: Double?
}

struct Melding: Identifiable, Hashable, Codable {
    var recordID: String
    var guid: String
    var title: String
    var fullMelding: String?
    var dienstRaw: String?
    var prioriteit: String?
    var datum: Date
    var locatie: String?
    var lat: Double?
    var lon: Double?
    var link: String?
    var stad: String?
    var regio: String?
    var provincie: String?
    var capcode: String?
    var categorie: String?
    var grip: String?
    var opschaling: String?
    var eenheden: [Eenheid]
    var voertuigen: [Voertuig]
    var views: Int
    var weather: Weer?
    /// The incident this alert belongs to: the guid of its first alert, worked out by the server. Nil for older alerts.
    var incident: String?
    /// The hectometre post the server found and placed on the map ("A50 Re hm 123,4"), also from the full text.
    var hm: HmInfo?
    /// 2.1.1: "knrm" or "brug" for a KNRM or bridge alert (own round icon); nil otherwise or from an older server.
    var subdienst: String? = nil
    /// 2.1.1 (build 138): press alert of the police, recognised by the server in the P2000 stream; nil from an older server.
    var persalarm: Bool? = nil

    var id: String { guid }
    /// The own round icon of a KNRM or bridge alert ("rond_knrm", "rond_brug"), else nil.
    var subdienstIcoon: String? { Melding.subdienstIcoon(subdienst) }
    static func subdienstIcoon(_ sub: String?) -> String? {
        switch sub?.lowercased() {
        case "knrm": return "rond_knrm"
        case "brug": return "rond_brug"
        default: return nil
        }
    }
    var dienst: Dienst { Dienst(raw: dienstRaw) }

    var hasCoordinate: Bool {
        guard let lat, let lon else { return false }
        return lat != 0 && lon != 0
    }

    /// A hectometre post in the title ("A50 Re 211,2"): the road, the side and the number on the sign.
    var hectometerpaal: Hectometerpaal? { hm.flatMap(Hectometerpaal.init(server:)) ?? Hectometerpaal(titel: title) }

    /// The dispatcher sent a street name. Without one the coordinate is only the town centre.
    var hasStreet: Bool {
        guard let loc = locatie?.trimmingCharacters(in: .whitespaces) else { return false }
        return !loc.isEmpty && loc.lowercased() != "onbekend"
    }

    /// Town name for grouping, e.g. "Apeldoorn" or "Ugchelen".
    var plaatsNaam: String {
        guard let s = stad?.trimmingCharacters(in: .whitespaces), !s.isEmpty, s.lowercased() != "onbekend" else { return "Apeldoorn" }
        return s.capitalizedPlaats
    }

    /// "Prioriteit A1 - Ambulance spoedurgentie" like the website.
    var prioriteitText: String {
        let cat = (categorie?.isEmpty == false ? categorie : nil) ?? ""
        if let p = prioriteit, !p.isEmpty, p.lowercased() != "onbekend" {
            return cat.isEmpty ? Lf("Prioriteit %@", p) : Lf("Prioriteit %@ - %@", p, cat)
        }
        return cat
    }

    /// Less than 10 minutes old ("LIVE" badge).
    var isRecent: Bool { Date.now.timeIntervalSince(datum) < 10 * 60 }

    /// "Graag contact OC/meldkamer": a unit is asked to call the control room; no incident of its own.
    var isContactMeldkamer: Bool { Self.isContactMeldkamer(fullMelding ?? title, categorie: categorie) }
    /// A test call of the P2000 network ("TESTOPROEP", "proefalarm"); no real incident.
    var isTestOproep: Bool { Self.isTestOproep(fullMelding ?? title) }

    nonisolated static func isContactMeldkamer(_ text: String, categorie: String? = nil) -> Bool {
        if categorie == "Graag contact meldkamer" { return true }
        return text.range(of: #"\bcontact\b.{0,25}\b(oc|meldkamer|mka|mkb|mkp|mk|gms|mka\s*nog)\b|\b(graag|svp|s\.v\.p\.?|verzoeke?)\b.{0,12}\b(opnieuw\s+)?contact\b"#,
                          options: [.regularExpression, .caseInsensitive]) != nil
    }

    nonisolated static func isTestOproep(_ text: String) -> Bool {
        text.range(of: #"\btest(oproep|bericht|melding|alarm|page|paging)?\b|\bproef(alarm|oproep)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    var isUrgent: Bool {
        guard let p = prioriteit?.uppercased() else { return false }
        return ["A0", "A1", "P1"].contains(p)
    }

    /// "Koedijk, Loenen" or just "Apeldoorn".
    var plaatsText: String {
        let parts = [locatie, stad?.capitalizedPlaats].compactMap { value -> String? in
            guard let v = value?.trimmingCharacters(in: .whitespaces), !v.isEmpty, v.lowercased() != "onbekend" else { return nil }
            return v
        }
        return parts.isEmpty ? "Apeldoorn" : parts.joined(separator: ", ")
    }

    var shareText: String {
        "\(title)\n\(plaatsText) · \(Fmt.dayTime(datum))\n\(prioriteitText)\n\nA-Alerts – \(Config.website.appendingPathComponent("melding").appendingPathComponent(dienst.rawValue).appendingPathComponent(guid).absoluteString)"
    }

    enum CodingKeys: String, CodingKey {
        case recordID = "id", guid, title, fullMelding = "full_melding", dienstRaw = "dienst", prioriteit
        case datum = "datum_tijd", locatie, lat, lon, link, stad, regio, provincie, capcode, categorie, grip, opschaling
        case eenheden, voertuigen, views, weather, incident, hm, subdienst, persalarm
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recordID = (try? c.decodeIfPresent(String.self, forKey: .recordID)) ?? UUID().uuidString
        guid = (try? c.decodeIfPresent(String.self, forKey: .guid)) ?? recordID
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        fullMelding = try? c.decodeIfPresent(String.self, forKey: .fullMelding)
        dienstRaw = try? c.decodeIfPresent(String.self, forKey: .dienstRaw)
        prioriteit = try? c.decodeIfPresent(String.self, forKey: .prioriteit)
        if let raw = try? c.decodeIfPresent(String.self, forKey: .datum), let d = Fmt.parseISO(raw) {
            datum = d
        } else if let d = try? c.decodeIfPresent(Date.self, forKey: .datum) {
            datum = d
        } else {
            datum = .distantPast
        }
        locatie = try? c.decodeIfPresent(String.self, forKey: .locatie)
        lat = c.flexibleDouble(.lat)
        lon = c.flexibleDouble(.lon)
        link = try? c.decodeIfPresent(String.self, forKey: .link)
        stad = try? c.decodeIfPresent(String.self, forKey: .stad)
        regio = try? c.decodeIfPresent(String.self, forKey: .regio)
        provincie = try? c.decodeIfPresent(String.self, forKey: .provincie)
        capcode = try? c.decodeIfPresent(String.self, forKey: .capcode)
        categorie = try? c.decodeIfPresent(String.self, forKey: .categorie)
        grip = c.flexibleString(.grip)
        opschaling = c.flexibleString(.opschaling)
        eenheden = (try? c.decodeIfPresent([Eenheid].self, forKey: .eenheden)) ?? []
        voertuigen = (try? c.decodeIfPresent([Voertuig].self, forKey: .voertuigen)) ?? []
        views = Int(c.flexibleDouble(.views) ?? 0)
        weather = try? c.decodeIfPresent(Weer.self, forKey: .weather)
        incident = try? c.decodeIfPresent(String.self, forKey: .incident)
        hm = try? c.decodeIfPresent(HmInfo.self, forKey: .hm)
        subdienst = ((try? c.decodeIfPresent(String.self, forKey: .subdienst)) ?? nil).flatMap { $0.isEmpty ? nil : $0.lowercased() }
        persalarm = (try? c.decodeIfPresent(Bool.self, forKey: .persalarm)) ?? ((try? c.decodeIfPresent(Int.self, forKey: .persalarm)) ?? nil).map { $0 != 0 }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(subdienst, forKey: .subdienst)
        try c.encode(recordID, forKey: .recordID)
        try c.encode(guid, forKey: .guid)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(fullMelding, forKey: .fullMelding)
        try c.encodeIfPresent(dienstRaw, forKey: .dienstRaw)
        try c.encodeIfPresent(prioriteit, forKey: .prioriteit)
        try c.encode(Fmt.isoString(datum), forKey: .datum)
        try c.encodeIfPresent(locatie, forKey: .locatie)
        try c.encodeIfPresent(lat, forKey: .lat)
        try c.encodeIfPresent(lon, forKey: .lon)
        try c.encodeIfPresent(link, forKey: .link)
        try c.encodeIfPresent(stad, forKey: .stad)
        try c.encodeIfPresent(regio, forKey: .regio)
        try c.encodeIfPresent(provincie, forKey: .provincie)
        try c.encodeIfPresent(capcode, forKey: .capcode)
        try c.encodeIfPresent(categorie, forKey: .categorie)
        try c.encodeIfPresent(grip, forKey: .grip)
        try c.encodeIfPresent(opschaling, forKey: .opschaling)
        try c.encode(eenheden, forKey: .eenheden)
        try c.encode(voertuigen, forKey: .voertuigen)
        try c.encode(views, forKey: .views)
        try c.encodeIfPresent(weather, forKey: .weather)
        try c.encodeIfPresent(incident, forKey: .incident)
        try c.encodeIfPresent(hm, forKey: .hm)
        try c.encodeIfPresent(persalarm, forKey: .persalarm)
    }
}

// MARK: - Statistics (today vs yesterday, computed in the app)

struct DayStats: Hashable {
    var day: Date
    var totaal = 0
    var perDienst: [Dienst: Int] = [:]
    var perPrioriteit: [String: Int] = [:]
    var perCategorie: [String: Int] = [:]
    /// Index 0…23 (local hour).
    var perUur: [Int] = Array(repeating: 0, count: 24)
    /// Alerts up to the same time of day (for a fair "so far" comparison with today).
    var totaalTotNu = 0

    init(day: Date, meldingen: [Melding], now: Date = .now) {
        let cal = Calendar.current
        self.day = cal.startOfDay(for: day)
        let nowSeconds = now.timeIntervalSince(cal.startOfDay(for: now))
        for m in meldingen where cal.isDate(m.datum, inSameDayAs: day) {
            totaal += 1
            perDienst[m.dienst, default: 0] += 1
            if let p = m.prioriteit, !p.isEmpty, p.lowercased() != "onbekend" { perPrioriteit[p.uppercased(), default: 0] += 1 }
            if let c = m.categorie, !c.isEmpty { perCategorie[c, default: 0] += 1 }
            perUur[cal.component(.hour, from: m.datum)] += 1
            if m.datum.timeIntervalSince(self.day) <= nowSeconds { totaalTotNu += 1 }
        }
    }
}

/// HTML text pages served by the API (privacy, terms, disclaimer).
struct ContentPage: Codable, Hashable {
    var title: String?
    var content: String?
    /// English text (only the help page for now, 2.1.1); missing or empty = no English, use the Dutch text.
    var titleEn: String?
    var contentEn: String?
    var version: String?
    var sourceName: String?
    var sourceURL: String?

    enum CodingKeys: String, CodingKey {
        case title, content, version, sourceName = "source_name", sourceURL = "source_url", titleEn = "title_en", contentEn = "content_en"
    }

    /// The text in the language of the app: English when the app runs in English and there is an English text, otherwise Dutch.
    var isEngels: Bool { Config.uiLanguage == "en" && !(contentEn ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var titelInTaal: String? { isEngels ? (titleEn?.isEmpty == false ? titleEn : title) : title }
    var inhoudInTaal: String? { isEngels ? contentEn : content }
}

struct ChangelogEntry: Codable, Hashable, Identifiable {
    var id: String
    var title: String?
    var content: String?
    var version: String?
    var releaseDate: String?

    enum CodingKeys: String, CodingKey {
        case id, title, content, version, releaseDate = "release_date"
    }
}

// MARK: - Decoding helpers

extension KeyedDecodingContainer {
    func flexibleDouble(_ key: Key) -> Double? {
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return d }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return Double(i) }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    func flexibleString(_ key: Key) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s.isEmpty ? nil : s }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return String(Int(d)) }
        return nil
    }
}

extension String {
    /// "beemte broekland" → "Beemte Broekland".
    var capitalizedPlaats: String {
        split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// Normalised for comparing places ("Beemte-broekland" == "Beemte broekland").
    var plaatsKey: String {
        lowercased().replacingOccurrences(of: "-", with: " ").trimmingCharacters(in: .whitespaces)
    }
}

/// The sign along a motorway or provincial road: "A50 Re 211,2".
struct Hectometerpaal: Equatable {
    let weg: String      // A50, N345
    let zijde: String    // Re, Li or empty
    let km: String       // 211,2

    var isSnelweg: Bool { weg.hasPrefix("A") }
    var tekst: String { [weg, zijde, km].filter { !$0.isEmpty }.joined(separator: " ") }

    /// From the post the server found: hm 1234 on the A50, right side → "A50 Re 123,4".
    init?(server h: HmInfo) {
        guard let weg = h.weg?.uppercased(), !weg.isEmpty, let n = h.hm, n >= 0 else { return nil }
        self.weg = weg
        let z = (h.zijde ?? "").lowercased()
        zijde = z.hasPrefix("r") ? "Re" : z.hasPrefix("l") ? "Li" : ""
        km = "\(n / 10),\(n % 10)"
    }

    init?(titel: String) {
        let patroon = #"(?<![\p{L}\d])([ANan])\s?(\d{1,3})\s+(?:([Rr][Ee]?|[Ll][Ii]?)\s+)?(\d{1,3})[,.](\d)(?!\d)"#
        guard let re = try? NSRegularExpression(pattern: patroon),
              let m = re.firstMatch(in: titel, range: NSRange(titel.startIndex..., in: titel)) else { return nil }
        func deel(_ i: Int) -> String { Range(m.range(at: i), in: titel).map { String(titel[$0]) } ?? "" }
        let z = deel(3).lowercased()
        weg = deel(1).uppercased() + deel(2)
        zijde = z.hasPrefix("r") ? "Re" : z.hasPrefix("l") ? "Li" : ""
        km = "\(Int(deel(4)) ?? 0),\(deel(5))"
    }
}
