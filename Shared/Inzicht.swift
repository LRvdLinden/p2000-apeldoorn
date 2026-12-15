import Foundation
import SwiftUI

// Insight into the alerts, from api.a-alerts.nl: the hectometre post the server placed, the explanation of the
// abbreviations in a P2000 text, the figures of the last 28 days (also per place and per unit) and the share image.
// Everything is decoded leniently: a field the server does not (yet) send leaves that part out, never invented.

// MARK: - Hectometre post from the server

/// `hm` of an alert: {"weg":"A50","hm":1234,"zijde":"Re","tekst":"A50 Re hm 123,4"} (hm in hundreds of metres × 10).
struct HmInfo: Codable, Hashable, Sendable {
    var weg: String?
    var hm: Int?
    var zijde: String?
    var tekst: String?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        weg = try? c.decodeIfPresent(String.self, forKey: .weg)
        hm = c.flexibleDouble(.hm).map { Int($0.rounded()) }
        zijde = try? c.decodeIfPresent(String.self, forKey: .zijde)
        tekst = try? c.decodeIfPresent(String.self, forKey: .tekst)
    }
}

// MARK: - Abbreviations

struct Afkorting: Codable, Hashable, Identifiable, Sendable {
    var term: String
    var uitleg: String
    var uitlegEN: String?
    var dienst: String?
    /// Only in capitals counts ("TS" yes, "ts" no).
    var hoofdletters: Bool
    /// false: only in the list of all abbreviations, never highlighted in an alert text (short vehicle codes such as "BE" or "OR").
    var inTekst: Bool = true

    var id: String { term }
    /// In the language of the app (English when the server has an English text).
    var tekst: String { Config.uiLanguage.hasPrefix("en") ? (uitlegEN?.isEmpty == false ? uitlegEN! : uitleg) : uitleg }

    enum CodingKeys: String, CodingKey { case term, uitleg, uitlegEN = "uitleg_en", dienst, hoofdletters, inTekst = "in_tekst" }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        term = (try? c.decode(String.self, forKey: .term)) ?? ""
        uitleg = (try? c.decode(String.self, forKey: .uitleg)) ?? ""
        uitlegEN = try? c.decodeIfPresent(String.self, forKey: .uitlegEN)
        dienst = try? c.decodeIfPresent(String.self, forKey: .dienst)
        hoofdletters = (try? c.decodeIfPresent(Bool.self, forKey: .hoofdletters)) ?? false
        inTekst = (try? c.decodeIfPresent(Bool.self, forKey: .inTekst)) ?? true
    }
}

struct AfkortingenAntwoord: Codable, Sendable {
    var bijgewerkt: String?
    var items: [Afkorting]
}

/// The list of abbreviations: from the server, kept on the device so it also works offline.
@MainActor
@Observable
final class AfkortingenStore {
    static let shared = AfkortingenStore()
    private(set) var items: [Afkorting] = []
    var error: String?
    private var geladen: Date?
    private let opslagKey = "afkortingen.v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: opslagKey),
           let a = try? JSONDecoder().decode(AfkortingenAntwoord.self, from: data) {
            items = a.items.filter { !$0.term.isEmpty && !$0.uitleg.isEmpty }
        }
    }

    /// At most every six hours from the server (the list hardly changes).
    func laad(force: Bool = false) async {
        if !force, let geladen, Date().timeIntervalSince(geladen) < 6 * 3600, !items.isEmpty { return }
        do {
            let data = try await P2000API.shared.getData("v1/afkortingen")
            let a = try JSONDecoder().decode(AfkortingenAntwoord.self, from: data)
            let lijst = a.items.filter { !$0.term.isEmpty && !$0.uitleg.isEmpty }
            if !lijst.isEmpty {
                items = lijst
                UserDefaults.standard.set(data, forKey: opslagKey)
            }
            geladen = Date()
            error = nil
        } catch {
            if items.isEmpty { self.error = error.localizedDescription }
        }
    }

    /// The abbreviations in a text, each once, in the order they appear. Whole words only.
    func gevonden(in tekst: String) -> [(range: Range<String.Index>, afkorting: Afkorting)] {
        Self.zoek(in: tekst, items: items)
    }

    nonisolated static func zoek(in tekst: String, items: [Afkorting]) -> [(range: Range<String.Index>, afkorting: Afkorting)] {
        var uit: [(range: Range<String.Index>, afkorting: Afkorting)] = []
        // Longest terms first, so "OvD-B" wins from "OvD".
        for a in items.filter(\.inTekst).sorted(by: { $0.term.count > $1.term.count }) {
            let escaped = NSRegularExpression.escapedPattern(for: a.term)
            let patroon = #"(?<![\p{L}\p{N}])"# + escaped + #"(?![\p{L}\p{N}])"#
            guard let re = try? NSRegularExpression(pattern: patroon, options: a.hoofdletters ? [] : [.caseInsensitive]) else { continue }
            for m in re.matches(in: tekst, range: NSRange(tekst.startIndex..., in: tekst)) {
                guard let r = Range(m.range, in: tekst) else { continue }
                if uit.contains(where: { $0.range.overlaps(r) }) { continue }
                uit.append((r, a))
            }
        }
        return uit.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }
}

// MARK: - "Wat betekent deze melding?" (GET /v1/meldingen/{guid}/uitleg)

/// The explanation of one alert: what kind of alert it is, its abbreviations and the pager text in parts.
/// Decoded leniently: an unknown or missing field never breaks the sheet.
struct MeldingUitleg: Decodable, Sendable {
    struct Soort: Decodable, Hashable, Sendable {
        var dienst: String?
        var groep: String?
        var titel: String
        var uitleg: String?
        var groepEN: String?
        var titelEN: String?
        var uitlegEN: String?

        enum CodingKeys: String, CodingKey {
            case dienst, groep, titel, uitleg, groepEN = "groep_en", titelEN = "titel_en", uitlegEN = "uitleg_en"
        }

        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            dienst = c.uitlegTekst(.dienst)
            groep = c.uitlegTekst(.groep)
            titel = c.uitlegTekst(.titel) ?? ""
            uitleg = c.uitlegTekst(.uitleg)
            groepEN = c.uitlegTekst(.groepEN)
            titelEN = c.uitlegTekst(.titelEN)
            uitlegEN = c.uitlegTekst(.uitlegEN)
        }

        /// In the language of the app (Dutch when there is no English text).
        var titelTekst: String { MeldingUitleg.engels ? (titelEN ?? titel) : titel }
        var uitlegTekst: String? { MeldingUitleg.engels ? (uitlegEN ?? uitleg) : uitleg }
        var groepTekst: String? { MeldingUitleg.engels ? (groepEN ?? groep) : groep }
    }

    struct Term: Decodable, Hashable, Identifiable, Sendable {
        var id: String
        var term: String
        var uitleg: String
        var uitlegEN: String?

        enum CodingKeys: String, CodingKey { case id, term, uitleg, uitlegEN = "uitleg_en" }

        init(id: String, term: String, uitleg: String, uitlegEN: String?) {
            self.id = id
            self.term = term
            self.uitleg = uitleg
            self.uitlegEN = uitlegEN
        }

        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            term = c.uitlegTekst(.term) ?? ""
            id = c.uitlegTekst(.id) ?? term
            uitleg = c.uitlegTekst(.uitleg) ?? ""
            uitlegEN = c.uitlegTekst(.uitlegEN)
        }

        var tekst: String { MeldingUitleg.engels ? (uitlegEN ?? uitleg) : uitleg }
    }

    /// One piece of the pager text; with an `id` it is an abbreviation.
    struct Deel: Decodable, Hashable, Sendable {
        var t: String
        var id: String?

        enum CodingKeys: String, CodingKey { case t, id }

        init(t: String, id: String?) {
            self.t = t
            self.id = id
        }

        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            t = (try? c.decodeIfPresent(String.self, forKey: .t)) ?? ""
            id = c.uitlegTekst(.id)
        }
    }

    var soort: Soort?
    var afkortingen: [Term]
    var delen: [Deel]
    var bron: String?
    var bronEN: String?

    enum CodingKeys: String, CodingKey { case soort, afkortingen, delen, bron, bronEN = "bron_en" }

    init(soort: Soort?, afkortingen: [Term], delen: [Deel], bron: String?, bronEN: String?) {
        self.soort = soort
        self.afkortingen = afkortingen
        self.delen = delen
        self.bron = bron
        self.bronEN = bronEN
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let s = (try? c.decodeIfPresent(Soort.self, forKey: .soort)) ?? nil
        soort = (s?.titel.isEmpty == false) ? s : nil
        let termen = (try? c.decodeIfPresent([MeldingUitlegLos<Term>].self, forKey: .afkortingen)) ?? []
        afkortingen = termen.compactMap(\.waarde).filter { !$0.term.isEmpty && !$0.uitleg.isEmpty }
        let stukken = (try? c.decodeIfPresent([MeldingUitlegLos<Deel>].self, forKey: .delen)) ?? []
        delen = stukken.compactMap(\.waarde).filter { !$0.t.isEmpty }
        bron = c.uitlegTekst(.bron)
        bronEN = c.uitlegTekst(.bronEN)
    }

    static var engels: Bool { Config.uiLanguage.hasPrefix("en") }

    var bronTekst: String? { Self.engels ? (bronEN ?? bron) : bron }

    /// The pager text as it came in (the parts together).
    var pagerTekst: String { delen.map(\.t).joined() }

    /// Built on the device from the stored list of abbreviations, when the server has no explanation (offline or an error).
    static func lokaal(tekst: String, items: [Afkorting]) -> MeldingUitleg {
        let gevonden = AfkortingenStore.zoek(in: tekst, items: items)
        var termen: [Term] = []
        var gezien = Set<String>()
        var delen: [Deel] = []
        var cursor = tekst.startIndex
        for g in gevonden {
            if cursor < g.range.lowerBound { delen.append(Deel(t: String(tekst[cursor..<g.range.lowerBound]), id: nil)) }
            let id = g.afkorting.term
            delen.append(Deel(t: String(tekst[g.range]), id: id))
            if gezien.insert(id).inserted {
                termen.append(Term(id: id, term: g.afkorting.term, uitleg: g.afkorting.uitleg, uitlegEN: g.afkorting.uitlegEN))
            }
            cursor = g.range.upperBound
        }
        if cursor < tekst.endIndex { delen.append(Deel(t: String(tekst[cursor...]), id: nil)) }
        return MeldingUitleg(soort: nil, afkortingen: termen, delen: delen, bron: nil, bronEN: nil)
    }
}

/// One element of a list that is skipped when it cannot be decoded (instead of failing the whole list).
private struct MeldingUitlegLos<T: Decodable>: Decodable {
    let waarde: T?
    init(from d: Decoder) throws { waarde = try? T(from: d) }
}

private extension KeyedDecodingContainer {
    /// A non-empty string, also when the server sends a number; nil otherwise.
    func uitlegTekst(_ key: Key) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: key) {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : s
        }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return String(i) }
        return nil
    }
}

extension P2000API {
    /// GET /v1/meldingen/{guid}/uitleg.
    func uitleg(guid: String) async throws -> MeldingUitleg {
        try await getJSON("v1/meldingen/\(guid)/uitleg", as: MeldingUitleg.self)
    }
}

// MARK: - Statistics (GET /v1/statistiek)

struct Statistiek: Decodable, Hashable, Sendable {
    struct Dag: Decodable, Hashable, Sendable {
        var datum: String
        var totaal: Int
        var perDienst: [String: Int]
        enum CodingKeys: String, CodingKey { case datum, totaal, perDienst = "per_dienst" }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            datum = (try? c.decode(String.self, forKey: .datum)) ?? ""
            totaal = Int(c.flexibleDouble(.totaal) ?? 0)
            perDienst = (try? c.decodeIfPresent([String: Int].self, forKey: .perDienst)) ?? [:]
        }
        var date: Date? { Statistiek.dagFormat.date(from: String(datum.prefix(10))) }
    }
    struct Plaats: Decodable, Hashable, Sendable { var plaats: String; var aantal: Int }
    struct Eenheid: Decodable, Hashable, Sendable {
        var code: String?
        var naam: String?
        var dienst: String?
        var aantal: Int
        var titel: String { naam?.isEmpty == false ? naam! : (code ?? "–") }
    }
    struct Gisteren: Decodable, Hashable, Sendable { var totaal: Int?; var gemiddeld: Double? }
    struct Toestel: Decodable, Hashable, Sendable { var naam: String; var aantal: Int }
    struct Helis: Decodable, Hashable, Sendable {
        var inzetten: Int?
        var perToestel: [Toestel]
        enum CodingKeys: String, CodingKey { case inzetten, perToestel = "per_toestel" }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            inzetten = c.flexibleDouble(.inzetten).map { Int($0) }
            perToestel = (try? c.decodeIfPresent([Toestel].self, forKey: .perToestel)) ?? []
        }
    }

    var bijgewerkt: Date?
    var dagen: Int
    var totaal: Int
    /// 0…23.
    var perUur: [Int]
    /// Monday…Sunday.
    var perWeekdag: [Int]
    var perDienst: [String: Int]
    var perPrioriteit: [String: Int]
    var perDag: [Dag]
    var topPlaatsen: [Plaats]
    var topEenheden: [Eenheid]
    var gisteren: Gisteren?
    var helikopters: Helis?

    enum CodingKeys: String, CodingKey {
        case bijgewerkt, dagen, totaal, perUur = "per_uur", perWeekdag = "per_weekdag", perDienst = "per_dienst"
        case perPrioriteit = "per_prioriteit", perDag = "per_dag", topPlaatsen = "top_plaatsen", topEenheden = "top_eenheden"
        case gisteren, helikopters
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        bijgewerkt = ((try? c.decodeIfPresent(String.self, forKey: .bijgewerkt)) ?? nil).flatMap { Fmt.parseISO($0) }
        dagen = Int(c.flexibleDouble(.dagen) ?? 28)
        totaal = Int(c.flexibleDouble(.totaal) ?? 0)
        let uur = (try? c.decodeIfPresent([Int].self, forKey: .perUur)) ?? []
        perUur = uur.count == 24 ? uur : Array(repeating: 0, count: 24)
        let wd = (try? c.decodeIfPresent([Int].self, forKey: .perWeekdag)) ?? []
        perWeekdag = wd.count == 7 ? wd : Array(repeating: 0, count: 7)
        perDienst = (try? c.decodeIfPresent([String: Int].self, forKey: .perDienst)) ?? [:]
        perPrioriteit = (try? c.decodeIfPresent([String: Int].self, forKey: .perPrioriteit)) ?? [:]
        perDag = (try? c.decodeIfPresent([Dag].self, forKey: .perDag)) ?? []
        topPlaatsen = (try? c.decodeIfPresent([Plaats].self, forKey: .topPlaatsen)) ?? []
        topEenheden = (try? c.decodeIfPresent([Eenheid].self, forKey: .topEenheden)) ?? []
        gisteren = try? c.decodeIfPresent(Gisteren.self, forKey: .gisteren)
        helikopters = try? c.decodeIfPresent(Helis.self, forKey: .helikopters)
    }

    /// Busiest hour (nil without alerts).
    var druksteUur: Int? { perUur.max().flatMap { $0 > 0 ? perUur.firstIndex(of: $0) : nil } }
    /// Busiest weekday, 0 = Monday.
    var druksteWeekdag: Int? { perWeekdag.max().flatMap { $0 > 0 ? perWeekdag.firstIndex(of: $0) : nil } }

    nonisolated static let dagFormat: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Amsterdam")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// "ma", "di" … in the language of the app, Monday first.
    static var weekdagKort: [String] {
        let namen = Calendar.current.shortWeekdaySymbols // Sunday first
        return Array(namen[1...]) + [namen[0]]
    }
}

/// What a list of alerts is filtered on: a place or a unit (capcode).
enum MeldingFilter: Hashable, Identifiable, Sendable {
    case plaats(String)
    case eenheid(code: String, naam: String?)

    var id: String {
        switch self {
        case .plaats(let p): return "p:" + p
        case .eenheid(let c, _): return "e:" + c
        }
    }
    var titel: String {
        switch self {
        case .plaats(let p): return p
        case .eenheid(let c, let n): return n?.isEmpty == false ? n! : c
        }
    }
    var query: [String: String] {
        switch self {
        case .plaats(let p): return ["plaats": p]
        case .eenheid(let c, _): return ["eenheid": c]
        }
    }
}

/// Share image formats of GET /v1/meldingen/{guid}/afbeelding.png.
enum AfbeeldingFormaat: String, CaseIterable, Identifiable, Sendable {
    case og, vierkant, staand
    var id: String { rawValue }
    var label: String {
        switch self {
        case .og: return L("Liggend")
        case .vierkant: return L("Vierkant")
        case .staand: return L("Staand")
        }
    }
    var uitleg: String {
        switch self {
        case .og: return L("Voor berichten en X (1200 × 630)")
        case .vierkant: return L("Voor een Instagram-bericht (1080 × 1350)")
        case .staand: return L("Voor een story (1080 × 1920)")
        }
    }
}

extension P2000API {
    /// Raw body of a GET (abbreviations are kept as they came).
    func getData(_ path: String, query: [String: String] = [:]) async throws -> Data {
        var comps = URLComponents(url: Config.apiBase.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var request = URLRequest(url: comps.url!)
        request.setValue("A-Alerts-Apple/\(Config.version)", forHTTPHeaderField: "X-App-Client")
        if let token = await Config.geldigToken() { request.setValue(token, forHTTPHeaderField: "X-AAlerts-Token") }
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 25
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw APIError.badStatus(http.statusCode) }
        return data
    }

    func statistiek(dagen: Int = 28, filter: MeldingFilter? = nil) async throws -> Statistiek {
        var q = ["dagen": String(dagen)]
        if let filter { q.merge(filter.query) { $1 } }
        return try await getJSON("v1/statistiek", query: q, as: Statistiek.self)
    }

    /// Alerts of one place or one unit, newest first.
    func meldingen(_ filter: MeldingFilter, limit: Int = 100) async throws -> [Melding] {
        var q = filter.query
        q["limit"] = String(limit)
        return try await getJSON("v1/meldingen", query: q, as: [Melding].self)
    }

    /// The share image as a PNG file in the temporary folder (ready for the share sheet).
    func afbeelding(guid: String, formaat: AfbeeldingFormaat) async throws -> URL {
        let data = try await getData("v1/meldingen/\(guid)/afbeelding.png", query: ["formaat": formaat.rawValue])
        guard data.count > 100, data.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { throw APIError.badStatus(415) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("A-Alerts-\(guid.suffix(12))-\(formaat.rawValue).png")
        try data.write(to: url, options: .atomic)
        return url
    }
}
