import Foundation
import Observation
import CoreLocation

// A-Alerts 2.1.1 (build 138): official data sources (contract deel 5).
// Statistics come as one generic block (StatBlock) from every endpoint, so the app has one renderer.
// Everything is decoded leniently: a missing or unknown field never breaks a screen, and a source the server marks
// as not available (`beschikbaar: false`) is hidden.

// MARK: - Any JSON value

/// A JSON value of unknown shape (table cells, map properties).
enum JSONWaarde: Decodable, Hashable, Sendable {
    case tekst(String), getal(Double), waar(Bool), lijst([JSONWaarde]), object([String: JSONWaarde]), leeg

    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .leeg }
        else if let b = try? c.decode(Bool.self) { self = .waar(b) }
        else if let n = try? c.decode(Double.self) { self = .getal(n) }
        else if let s = try? c.decode(String.self) { self = .tekst(s) }
        else if let l = try? c.decode([JSONWaarde].self) { self = .lijst(l) }
        else if let o = try? c.decode([String: JSONWaarde].self) { self = .object(o) }
        else { self = .leeg }
    }

    var getal: Double? {
        switch self {
        case .getal(let n): return n
        case .tekst(let s): return Double(s.replacingOccurrences(of: ",", with: "."))
        default: return nil
        }
    }

    var tekst: String? {
        switch self {
        case .tekst(let s): return s
        case .getal(let n): return n.rounded() == n && abs(n) < 1e15 ? String(Int(n)) : StatFormat.getal(n, decimalen: 1)
        case .waar(let b): return b ? L("Ja") : L("Nee")
        default: return nil
        }
    }

    var lijst: [JSONWaarde]? { if case .lijst(let l) = self { return l } else { return nil } }
    var object: [String: JSONWaarde]? { if case .object(let o) = self { return o } else { return nil } }
}

/// Keys of any name (for the few places where the API may use more than one name).
struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

private extension KeyedDecodingContainer where Key == AnyKey {
    func str(_ keys: String...) -> String? {
        for k in keys {
            if let s = try? decodeIfPresent(String.self, forKey: AnyKey(k)), !s.isEmpty { return s }
            if let n = try? decodeIfPresent(Double.self, forKey: AnyKey(k)) {
                return n.rounded() == n ? String(Int(n)) : String(n)
            }
        }
        return nil
    }
    func num(_ keys: String...) -> Double? {
        for k in keys {
            if let n = try? decodeIfPresent(Double.self, forKey: AnyKey(k)) { return n }
            if let s = try? decodeIfPresent(String.self, forKey: AnyKey(k)), let n = Double(s.replacingOccurrences(of: ",", with: ".")) { return n }
        }
        return nil
    }
    func bool(_ keys: String...) -> Bool? {
        for k in keys {
            if let b = try? decodeIfPresent(Bool.self, forKey: AnyKey(k)) { return b }
            if let n = try? decodeIfPresent(Int.self, forKey: AnyKey(k)) { return n != 0 }
        }
        return nil
    }
    func datum(_ keys: String...) -> Date? {
        for k in keys {
            if let s = try? decodeIfPresent(String.self, forKey: AnyKey(k)), let d = Fmt.parseISO(s) ?? StatFormat.alleenDatum(s) { return d }
        }
        return nil
    }
    func list<T: Decodable>(_ type: T.Type, _ keys: String...) -> [T] {
        for k in keys {
            if let l = try? decodeIfPresent([Los<T>].self, forKey: AnyKey(k)) { return l.compactMap(\.waarde) }
        }
        return []
    }
    func one<T: Decodable>(_ type: T.Type, _ keys: String...) -> T? {
        for k in keys { if let v = try? decodeIfPresent(T.self, forKey: AnyKey(k)) { return v } }
        return nil
    }
    func strings(_ keys: String...) -> [String] {
        for k in keys { if let l = try? decodeIfPresent([String].self, forKey: AnyKey(k)) { return l } }
        return []
    }
}

/// One element of a list that fails to decode is skipped, never the whole list.
struct Los<T: Decodable>: Decodable {
    let waarde: T?
    init(from d: Decoder) throws { waarde = try? T(from: d) }
}

// MARK: - Colours and categories

/// Colour key of the contract: politie|brandweer|ambulance|heli|p2000|overig.
enum StatKleur: String, Sendable {
    case politie, brandweer, ambulance, heli, p2000, overig

    init(_ raw: String?) {
        switch raw?.lowercased() {
        case "politie", "police": self = .politie
        case "brandweer", "fire": self = .brandweer
        case "ambulance", "mmt": self = .ambulance
        case "heli", "helikopters", "helicopters", "lifeliner": self = .heli
        case "p2000": self = .p2000
        default: self = .overig
        }
    }
}

/// The categories of the tab Statistieken, in the order of the contract.
enum StatCategorie: String, CaseIterable, Identifiable, Hashable, Sendable {
    case alle, p2000, politie, brandweer, ambulance, helikopters, locaties
    var id: String { rawValue }

    /// Names the server may use for this category (field `categorie` or the start of a source id).
    var aliassen: [String] {
        switch self {
        case .alle: return ["alle", "overview", "overzicht"]
        case .p2000: return ["p2000"]
        case .politie: return ["politie", "police"]
        case .brandweer: return ["brandweer", "fire", "nipv"]
        case .ambulance: return ["ambulance", "ambulancezorg"]
        case .helikopters: return ["helikopters", "helicopters", "heli"]
        case .locaties: return ["locaties", "hulpdienstlocaties", "emergency-services", "emergency_services", "locations"]
        }
    }

    var kleur: StatKleur {
        switch self {
        case .alle, .locaties: return .overig
        case .p2000: return .p2000
        case .politie: return .politie
        case .brandweer: return .brandweer
        case .ambulance: return .ambulance
        case .helikopters: return .heli
        }
    }

    /// Endpoint of the statistics of this category.
    var pad: String {
        switch self {
        case .alle: return "v1/statistics/overview"
        case .p2000: return "v1/statistics/p2000"
        case .politie: return "v1/police/statistics"
        case .brandweer: return "v1/fire/statistics"
        case .ambulance: return "v1/ambulance/statistics"
        case .helikopters: return "v1/helicopters/statistics"
        case .locaties: return "v1/emergency-services/locations"
        }
    }

    /// The tabs of the contract, in order (shown only when the server says they are available).
    var standaardTabs: [String] {
        switch self {
        case .alle: return ["overzicht"]
        case .p2000: return ["overzicht", "politie", "brandweer", "ambulance", "overige", "prioriteiten", "locaties", "trends"]
        case .politie: return ["overzicht", "criminaliteit", "diefstal", "inbraken", "geweld", "overlast", "reactietijden", "wijken", "trends", "kaart"]
        case .brandweer: return ["overzicht", "incidenten", "branden", "hulpverlening", "opkomsttijden", "kazernes", "materieel", "personeel", "bijzonder", "trends", "kaart"]
        case .ambulance: return ["overzicht", "inzetten", "urgenties", "responstijden", "mmt", "rapid_responders", "first_responders", "standplaatsen", "materieel", "personeel", "trends", "kaart"]
        case .helikopters: return ["overzicht", "lifeliner", "politie", "defensie", "kustwacht", "overige", "vluchten", "trends"]
        case .locaties: return ["overzicht", "politie", "brandweer", "ambulance", "mmt", "kaart"]
        }
    }

    /// What the category is about, for the note under every block.
    var aard: String {
        switch self {
        case .p2000: return L("P2000: berichten, unieke incidenten en inzetten worden apart geteld. Meerdere alarmeringen voor één incident tellen als één incident.")
        case .helikopters: return L("Waargenomen vluchten via ADS-B. Een waargenomen vlucht is niet automatisch een inzet of incident.")
        case .politie: return L("Officieel geregistreerde politiestatistieken, periodiek gepubliceerd. Dit zijn geen realtime meldingen.")
        case .brandweer, .ambulance: return L("Officiële periodieke statistieken. Dit zijn geen realtime meldingen.")
        case .alle: return L("Cijfers uit verschillende bronnen worden niet opgeteld: een incident kan in meer bronnen staan en de bronnen meten over andere perioden.")
        case .locaties: return L("Alleen openbare locatiegegevens.")
        }
    }
}

/// Labels of the known tab ids (the server label is used for others).
enum StatTabLabel {
    static func label(_ id: String, server: String?) -> String {
        switch normaal(id) {
        case "overzicht": return L("Overzicht")
        case "politie": return L("Politie")
        case "brandweer": return L("Brandweer")
        case "ambulance": return L("Ambulance")
        case "overige": return L("Overige")
        case "prioriteiten": return L("Prioriteiten")
        case "locaties": return L("Locaties")
        case "trends": return L("Trends")
        case "criminaliteit": return L("Criminaliteit")
        case "diefstal": return L("Diefstal")
        case "inbraken": return L("Inbraken")
        case "geweld": return L("Geweld")
        case "overlast": return L("Overlast")
        case "reactietijden": return L("Reactietijden")
        case "wijken": return L("Wijken en buurten")
        case "kaart": return L("Kaart")
        case "incidenten": return L("Incidenten")
        case "branden": return L("Branden")
        case "hulpverlening": return L("Hulpverlening")
        case "opkomsttijden": return L("Opkomsttijden")
        case "kazernes": return L("Kazernes")
        case "materieel": return L("Materieel")
        case "personeel": return L("Personeel")
        case "bijzonder": return L("Bijzondere incidenten")
        case "inzetten": return L("Inzetten")
        case "urgenties": return L("Urgenties")
        case "responstijden": return L("Responstijden")
        case "mmt": return L("MMT")
        case "rapid_responders": return L("Rapid responders")
        case "first_responders": return L("First responders")
        case "standplaatsen": return L("Standplaatsen")
        case "lifeliner": return L("Lifeliner")
        case "defensie": return L("Defensie")
        case "kustwacht": return L("Kustwacht")
        case "vluchten": return L("Vluchten")
        default: return server ?? id
        }
    }

    /// "wijken-en-buurten", "Wijken_en_buurten" → "wijken"; "rapid-responders" → "rapid_responders".
    static func normaal(_ id: String) -> String {
        let s = id.lowercased().replacingOccurrences(of: "-", with: "_")
        if s.hasPrefix("wijken") || s == "buurten" { return "wijken" }
        if s.hasPrefix("bijzonder") { return "bijzonder" }
        if s == "politie_zulu" || s == "zulu" { return "politie" }
        if s == "rapid" { return "rapid_responders" }
        if s == "first" { return "first_responders" }
        return s
    }
}

// MARK: - /v1/statistics/sources

struct StatBron: Decodable, Identifiable, Hashable, Sendable {
    struct Tab: Decodable, Hashable, Sendable {
        let id: String
        let label: String?
        let beschikbaar: Bool
        init(from d: Decoder) throws {
            if let s = try? d.singleValueContainer().decode(String.self) {
                id = s; label = nil; beschikbaar = true; return
            }
            let c = try d.container(keyedBy: AnyKey.self)
            id = c.str("id", "tab") ?? ""
            label = c.str("label", "naam")
            beschikbaar = c.bool("beschikbaar") ?? true
        }
    }

    let id: String
    let naam: String
    let categorie: String?
    let type: String?
    let url: URL?
    let licentie: String?
    let bronvermelding: String?
    let frequentie: String?
    let actief: Bool
    let beschikbaar: Bool
    /// Hidden in the beheer (then also `beschikbaar: false`).
    let verborgen: Bool
    let reden: String?
    let tabs: [Tab]
    /// First tab with data (§9.6), the tab to open with.
    let standaardTab: String?
    /// Only part of the data is there (e.g. fire stations, but no NIPV figures yet); `opmerking` says what.
    let gedeeltelijk: Bool
    let opmerking: String?
    let laatsteSync: Date?
    let laatsteSucces: Date?
    let status: String?
    let nieuwstePeriode: String?
    let oudstePeriode: String?
    let filters: [String]

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        id = c.str("id") ?? UUID().uuidString
        naam = c.str("naam", "name") ?? id
        categorie = c.str("categorie", "category")
        type = c.str("type")
        url = c.str("url").flatMap(URL.init(string:))
        licentie = c.str("licentie", "license")
        bronvermelding = c.str("bronvermelding", "attribution")
        frequentie = c.str("frequentie")
        actief = c.bool("actief") ?? true
        beschikbaar = c.bool("beschikbaar", "available") ?? false
        verborgen = c.bool("verborgen") ?? false
        reden = c.str("reden")
        tabs = c.list(Tab.self, "tabs")
        standaardTab = c.str("standaard_tab")
        gedeeltelijk = c.bool("gedeeltelijk") ?? false
        opmerking = c.str("opmerking")
        laatsteSync = c.datum("laatste_sync")
        laatsteSucces = c.datum("laatste_succes")
        status = c.str("status")
        nieuwstePeriode = c.str("nieuwste_periode")
        oudstePeriode = c.str("oudste_periode")
        filters = c.strings("filters")
    }

    /// True when this source belongs to the category (field `categorie`, or the start of its id).
    func hoortBij(_ cat: StatCategorie) -> Bool {
        let c = (categorie ?? "").lowercased()
        let i = id.lowercased()
        return cat.aliassen.contains { c == $0 || i == $0 || i.hasPrefix($0 + "_") || i.hasPrefix($0 + "-") }
    }

    /// Usable: on and available.
    var bruikbaar: Bool { actief && beschikbaar }

    /// Offers at least one tab: on, not hidden, and a tab with data. An import source without its own figures is
    /// `beschikbaar: false`, but its category can still have tabs from other data (fire stations, ambulance posts).
    var heeftTabs: Bool { actief && !verborgen && tabs.contains(where: \.beschikbaar) }

    /// Years from the oldest to the newest period ("2019-01" … "2026-11").
    var jaren: ClosedRange<Int>? {
        guard let a = oudstePeriode.flatMap({ Int($0.prefix(4)) }), let b = nieuwstePeriode.flatMap({ Int($0.prefix(4)) }), a <= b else { return nil }
        return a...b
    }
}

// MARK: - StatBlock (contract §2)

struct StatBlock: Decodable, Hashable, Sendable {
    struct Bron: Decodable, Hashable, Sendable {
        let id: String?
        let naam: String?
        let url: URL?
        let licentie: String?
        let bronvermelding: String?
        init(from d: Decoder) throws {
            if let s = try? d.singleValueContainer().decode(String.self) {
                id = nil; naam = s; url = nil; licentie = nil; bronvermelding = nil; return
            }
            let c = try d.container(keyedBy: AnyKey.self)
            id = c.str("id"); naam = c.str("naam", "name"); url = c.str("url").flatMap(URL.init(string:))
            licentie = c.str("licentie"); bronvermelding = c.str("bronvermelding")
        }
    }
    struct Geo: Decodable, Hashable, Sendable {
        let niveau: String?
        let code: String?
        let naam: String?
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: AnyKey.self)
            niveau = c.str("niveau"); code = c.str("code"); naam = c.str("naam")
        }
    }
    struct Periode: Decodable, Hashable, Sendable {
        let type: String?
        let van: String?
        let tot: String?
        let label: String?
        init(from d: Decoder) throws {
            if let s = try? d.singleValueContainer().decode(String.self) {
                type = nil; van = nil; tot = nil; label = s; return
            }
            let c = try d.container(keyedBy: AnyKey.self)
            type = c.str("type"); van = c.str("van"); tot = c.str("tot"); label = c.str("label")
        }
        var tekst: String? {
            if let label, !label.isEmpty { return label }
            switch (van, tot) {
            case let (v?, t?) where v != t: return "\(v) – \(t)"
            case let (v?, _): return v
            case let (nil, t?): return t
            default: return nil
            }
        }
    }

    /// One key figure. `status` makes the difference between zero, unknown and not available.
    struct Kerncijfer: Decodable, Hashable, Sendable, Identifiable {
        enum Status: String, Sendable { case ok, nul, onbekend, nietBeschikbaar = "niet_beschikbaar" }
        let id: String
        let label: String
        let waarde: Double?
        let eenheid: String?
        let status: Status
        let vorige: Double?
        let veranderingPct: Double?
        let per1000: Double?
        let kleur: StatKleur
        /// Overview: the category this figure belongs to (tap → that category).
        let doel: String?
        /// Overview: every figure has its own period and source.
        let periode: Periode?
        let bron: Bron?
        let voorlopig: Bool

        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: AnyKey.self)
            id = c.str("id") ?? UUID().uuidString
            label = c.str("label", "naam") ?? ""
            waarde = c.num("waarde", "value")
            eenheid = c.str("eenheid", "unit")
            if let s = c.str("status"), let st = Status(rawValue: s) {
                status = st
            } else if let w = waarde {
                status = w == 0 ? .nul : .ok
            } else {
                status = .onbekend
            }
            vorige = c.num("vorige")
            veranderingPct = c.num("verandering_pct", "verandering")
            per1000 = c.num("per_1000", "per1000")
            kleur = StatKleur(c.str("kleur"))
            doel = c.str("doel", "categorie")
            periode = c.one(Periode.self, "periode")
            bron = c.one(Bron.self, "bron")
            voorlopig = c.bool("voorlopig") ?? false
        }
    }

    struct Punt: Decodable, Hashable, Sendable {
        let x: String
        let label: String
        /// nil = unknown (a gap in the chart, never drawn as zero).
        let waarde: Double?
        let voorlopig: Bool
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: AnyKey.self)
            x = c.str("x", "periode") ?? ""
            label = c.str("label") ?? x
            waarde = c.num("waarde", "y", "value")
            voorlopig = c.bool("voorlopig") ?? false
        }
    }

    struct Reeks: Decodable, Hashable, Sendable, Identifiable {
        let id: String
        let label: String
        let type: String
        let eenheid: String?
        let kleur: StatKleur
        let punten: [Punt]
        let vergelijk: [Punt]
        let vergelijkLabel: String?
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: AnyKey.self)
            id = c.str("id") ?? UUID().uuidString
            label = c.str("label") ?? ""
            type = c.str("type") ?? "staaf"
            eenheid = c.str("eenheid")
            kleur = StatKleur(c.str("kleur"))
            punten = c.list(Punt.self, "punten")
            vergelijk = c.list(Punt.self, "vergelijk")
            vergelijkLabel = c.str("vergelijk_label")
        }
    }

    struct VerdelingItem: Decodable, Hashable, Sendable, Identifiable {
        let id: String
        let label: String
        let waarde: Double?
        let aandeel: Double?
        let kleur: StatKleur?
        let code: String?
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: AnyKey.self)
            label = c.str("label", "naam") ?? ""
            id = c.str("id") ?? label
            waarde = c.num("waarde", "value")
            aandeel = c.num("aandeel")
            kleur = c.str("kleur").map(StatKleur.init)
            code = c.str("code", "geo")
        }
    }

    struct Verdeling: Decodable, Hashable, Sendable, Identifiable {
        let id: String
        let label: String
        let type: String
        let eenheid: String?
        let items: [VerdelingItem]
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: AnyKey.self)
            id = c.str("id") ?? UUID().uuidString
            label = c.str("label") ?? ""
            type = c.str("type") ?? "hbar"
            eenheid = c.str("eenheid")
            items = c.list(VerdelingItem.self, "items")
        }
    }

    struct Heatmap: Decodable, Hashable, Sendable {
        let x: [String]
        let y: [String]
        /// waarden[y][x]; nil = unknown.
        let waarden: [[Double?]]
        let label: String?
        let eenheid: String?
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: AnyKey.self)
            x = c.strings("x")
            y = c.strings("y")
            label = c.str("label")
            eenheid = c.str("eenheid")
            let rijen = (try? c.decodeIfPresent([[JSONWaarde]].self, forKey: AnyKey("waarden"))) ?? []
            waarden = rijen.map { $0.map(\.getal) }
        }
    }

    struct Tabel: Decodable, Hashable, Sendable {
        let kolommen: [String]
        let rijen: [[String]]
        let titel: String?
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: AnyKey.self)
            titel = c.str("titel", "label")
            // Columns as names ("naam", "vorig_jaar") or as objects {id, label}.
            let ruweKolommen = ((try? c.decodeIfPresent([JSONWaarde].self, forKey: AnyKey("kolommen"))) ?? nil)
                ?? ((try? c.decodeIfPresent([JSONWaarde].self, forKey: AnyKey("koppen"))) ?? nil) ?? []
            let sleutels: [String] = ruweKolommen.compactMap { k in k.object.flatMap { $0["id"]?.tekst } ?? k.tekst }
            let labels: [String] = ruweKolommen.compactMap { k in k.object.flatMap { $0["label"]?.tekst ?? $0["id"]?.tekst } ?? k.tekst.map(Tabel.kolomLabel) }
            let ruweRijen = ((try? c.decodeIfPresent([JSONWaarde].self, forKey: AnyKey("rijen"))) ?? nil)
                ?? ((try? c.decodeIfPresent([JSONWaarde].self, forKey: AnyKey("rows"))) ?? nil) ?? []
            var rijen: [[String]] = []
            var kolomSleutels = sleutels
            for rij in ruweRijen {
                if let cellen = rij.lijst {
                    rijen.append(cellen.map { $0.tekst ?? "–" })
                } else if let obj = rij.object {
                    // A row as an object: the cells in the order of the columns (or of its own keys).
                    if kolomSleutels.isEmpty { kolomSleutels = obj.keys.sorted() }
                    rijen.append(kolomSleutels.map { obj[$0]?.tekst ?? "–" })
                }
            }
            kolommen = labels.isEmpty ? kolomSleutels.map(Tabel.kolomLabel) : labels
            self.rijen = rijen
        }

        /// "vorig_jaar" → "Vorig jaar".
        static func kolomLabel(_ s: String) -> String {
            let t = s.replacingOccurrences(of: "_", with: " ")
            return t.prefix(1).uppercased() + t.dropFirst()
        }
    }

    let bron: Bron?
    /// Extra sources (overview: one per figure).
    let bronnen: [Bron]
    let tab: String?
    let geo: Geo?
    let periode: Periode?
    let gepubliceerd: Date?
    let gesynchroniseerd: Date?
    let voorlopig: Bool
    let beschikbaar: Bool
    let reden: String?
    let filters: [String]
    let kerncijfers: [Kerncijfer]
    let reeksen: [Reeks]
    let verdelingen: [Verdeling]
    let heatmap: Heatmap?
    let kaart: StatGeoJSON?
    let tabel: Tabel?
    let items: [StatItem]
    let opmerking: String?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        bron = c.one(Bron.self, "bron")
        bronnen = c.list(Bron.self, "bronnen")
        tab = c.str("tab")
        geo = c.one(Geo.self, "geo")
        periode = c.one(Periode.self, "periode")
        gepubliceerd = c.datum("gepubliceerd")
        gesynchroniseerd = c.datum("gesynchroniseerd")
        voorlopig = c.bool("voorlopig") ?? false
        beschikbaar = c.bool("beschikbaar") ?? true
        reden = c.str("reden")
        filters = c.strings("filters")
        kerncijfers = c.list(Kerncijfer.self, "kerncijfers")
        reeksen = c.list(Reeks.self, "reeksen")
        verdelingen = c.list(Verdeling.self, "verdelingen")
        heatmap = c.one(Heatmap.self, "heatmap")
        kaart = c.one(StatGeoJSON.self, "kaart")
        tabel = c.one(Tabel.self, "tabel")
        items = c.list(StatItem.self, "items")
        let meta = (try? c.decodeIfPresent([String: JSONWaarde].self, forKey: AnyKey("meta"))) ?? [:]
        let notities = [c.str("opmerking", "toelichting"), meta["opmerking"]?.tekst, meta["kaart_bron"]?.tekst].compactMap { $0 }
        opmerking = notities.isEmpty ? nil : notities.joined(separator: " ")
    }

    /// A block made from a plain list of items (an endpoint that answers with an array).
    init(items: [StatItem]) {
        bron = nil; bronnen = []; tab = nil; geo = nil; periode = nil; gepubliceerd = nil; gesynchroniseerd = nil
        voorlopig = false; beschikbaar = true; reden = nil; filters = []; kerncijfers = []; reeksen = []; verdelingen = []
        heatmap = nil; kaart = nil; tabel = nil; self.items = items; opmerking = nil
    }

    /// Nothing to show (also not an explanation).
    var isLeeg: Bool {
        kerncijfers.isEmpty && reeksen.isEmpty && verdelingen.isEmpty && heatmap == nil && (kaart?.features.isEmpty ?? true)
            && tabel == nil && items.isEmpty
    }

    /// Every unit used in the block ("aantal", "minuten" …).
    var eenheden: [String] {
        var gezien = Set<String>()
        return (kerncijfers.compactMap(\.eenheid) + reeksen.compactMap(\.eenheid) + verdelingen.compactMap(\.eenheid))
            .filter { gezien.insert($0).inserted }
    }
}

/// A list entry: an emergency-service location, or another row of a block.
struct StatItem: Decodable, Hashable, Sendable, Identifiable {
    let id: String
    let naam: String
    let type: String?
    let adres: String?
    let plaats: String?
    let gemeente: String?
    let veiligheidsregio: String?
    let lat: Double?
    let lon: Double?
    let openingstijden: String?
    let info: String?
    let url: URL?
    let bron: String?
    let afbeelding: URL?
    let waarde: Double?
    let eenheid: String?
    let postcode: String?
    let telefoon: String?
    /// Helicopters › Vluchten: start and duration of an observed flight.
    let start: Date?
    let duurMin: Double?
    let afstandKm: Double?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        naam = c.str("naam", "titel", "label", "name") ?? ""
        id = c.str("id") ?? "\(naam)-\(c.num("lat") ?? 0)-\(c.num("lon") ?? 0)"
        type = c.str("type", "soort")
        adres = c.str("adres", "address")
        plaats = c.str("plaats", "woonplaats")
        gemeente = c.str("gemeente", "gemeente_naam")
        veiligheidsregio = c.str("veiligheidsregio", "regio_naam", "regio")
        lat = c.num("lat", "latitude")
        lon = c.num("lon", "lng", "longitude")
        if let s = c.str("openingstijden") {
            openingstijden = s
        } else if let l = try? c.decodeIfPresent([String].self, forKey: AnyKey("openingstijden")) {
            openingstijden = l.joined(separator: "\n")
        } else {
            openingstijden = nil
        }
        info = c.str("info", "omschrijving", "toelichting", "intro")
        url = c.str("url", "link").flatMap(URL.init(string:))
        bron = c.str("bron", "bron_naam")
        afbeelding = c.str("afbeelding").flatMap(URL.init(string:))
        waarde = c.num("waarde")
        eenheid = c.str("eenheid")
        postcode = c.str("postcode")
        telefoon = c.str("telefoon")
        start = c.datum("start")
        duurMin = c.num("duur_min")
        afstandKm = c.num("afstand_km")
    }

    var coordinaat: CLLocationCoordinate2D? {
        guard let lat, let lon, lat != 0 || lon != 0 else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// politie | brandweer | ambulance | mmt | overig.
    var soort: String {
        let t = (type ?? "").lowercased()
        if t.contains("mmt") || t.contains("trauma") || t.contains("heli") { return "mmt" }
        if t.contains("politie") || t.contains("police") { return "politie" }
        if t.contains("brandweer") || t.contains("kazerne") || t.contains("fire") { return "brandweer" }
        if t.contains("ambulance") || t.contains("standplaats") { return "ambulance" }
        return "overig"
    }
}

// MARK: - GeoJSON of a map block

struct StatGeoJSON: Decodable, Hashable, Sendable {
    struct Feature: Decodable, Hashable, Sendable, Identifiable {
        let id: String
        let type: String
        /// Point: one coordinate; polygons: the outer rings (lon, lat pairs converted).
        let punt: CLLocationCoordinate2D?
        let ringen: [[CLLocationCoordinate2D]]
        let properties: [String: JSONWaarde]

        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: AnyKey.self)
            properties = (try? c.decodeIfPresent([String: JSONWaarde].self, forKey: AnyKey("properties"))) ?? [:]
            let geo = try? c.decodeIfPresent(JSONWaarde.self, forKey: AnyKey("geometry"))
            let g = geo?.object ?? [:]
            type = g["type"]?.tekst ?? ""
            let coords = g["coordinates"]
            func paar(_ w: JSONWaarde?) -> CLLocationCoordinate2D? {
                guard let l = w?.lijst, l.count >= 2, let lon = l[0].getal, let lat = l[1].getal else { return nil }
                return CLLocationCoordinate2D(latitude: lat, longitude: lon)
            }
            func ring(_ w: JSONWaarde) -> [CLLocationCoordinate2D] { (w.lijst ?? []).compactMap(paar) }
            switch type {
            case "Point":
                punt = paar(coords); ringen = []
            case "Polygon":
                punt = nil; ringen = (coords?.lijst?.first).map { [ring($0)] } ?? []
            case "MultiPolygon":
                punt = nil; ringen = (coords?.lijst ?? []).compactMap { $0.lijst?.first.map(ring) }
            default:
                punt = nil; ringen = []
            }
            let pid = properties["id"]?.tekst ?? properties["code"]?.tekst
            id = (try? c.decodeIfPresent(String.self, forKey: AnyKey("id"))) ?? pid
                ?? "\(punt?.latitude ?? ringen.first?.first?.latitude ?? 0),\(punt?.longitude ?? ringen.first?.first?.longitude ?? 0),\(properties.count)"
        }

        static func == (a: Feature, b: Feature) -> Bool { a.id == b.id && a.type == b.type }
        func hash(into h: inout Hasher) { h.combine(id); h.combine(type) }

        var naam: String { properties["naam"]?.tekst ?? properties["name"]?.tekst ?? properties["label"]?.tekst ?? "" }
        var waarde: Double? { properties["waarde"]?.getal }
        /// Centre of the area or the point itself.
        var midden: CLLocationCoordinate2D? {
            if let punt { return punt }
            guard let r = ringen.max(by: { $0.count < $1.count }), !r.isEmpty else { return nil }
            return CLLocationCoordinate2D(latitude: r.map(\.latitude).reduce(0, +) / Double(r.count),
                                          longitude: r.map(\.longitude).reduce(0, +) / Double(r.count))
        }
    }

    let features: [Feature]
    let eenheid: String?
    let label: String?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        features = c.list(Feature.self, "features")
        eenheid = c.str("eenheid")
        label = c.str("label", "titel")
    }
}

// MARK: - Regions (/v1/regions)

struct StatRegio: Codable, Hashable, Sendable, Identifiable {
    var code: String?
    var naam: String
    var niveau: String
    var parent: String?
    var lat: Double?
    var lon: Double?
    var id: String { code ?? "\(niveau):\(naam)" }

    init(code: String?, naam: String, niveau: String, parent: String? = nil, lat: Double? = nil, lon: Double? = nil) {
        self.code = code; self.naam = naam; self.niveau = niveau; self.parent = parent; self.lat = lat; self.lon = lon
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        code = c.str("code")
        naam = c.str("naam", "name") ?? (code ?? "")
        niveau = c.str("niveau") ?? StatRegio.niveau(van: code)
        parent = c.str("parent")
        lat = c.num("lat")
        lon = c.num("lon")
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: AnyKey.self)
        try c.encodeIfPresent(code, forKey: AnyKey("code"))
        try c.encode(naam, forKey: AnyKey("naam"))
        try c.encode(niveau, forKey: AnyKey("niveau"))
        try c.encodeIfPresent(parent, forKey: AnyKey("parent"))
        try c.encodeIfPresent(lat, forKey: AnyKey("lat"))
        try c.encodeIfPresent(lon, forKey: AnyKey("lon"))
    }

    /// The level from a CBS code (NL01, PV25, VR06, RAV06, GM0200, WK020001, BU02000101).
    static func niveau(van code: String?) -> String {
        guard let c = code?.uppercased() else { return "plaats" }
        if c.hasPrefix("NL") { return "land" }
        if c.hasPrefix("PV") { return "provincie" }
        if c.hasPrefix("VR") { return "veiligheidsregio" }
        if c.hasPrefix("RAV") { return "ambulanceregio" }
        if c.hasPrefix("GM") { return "gemeente" }
        if c.hasPrefix("WK") { return "wijk" }
        if c.hasPrefix("BU") { return "buurt" }
        if c.hasPrefix("RE") { return "eenheid" }
        return "plaats"
    }

    static func niveauLabel(_ n: String) -> String {
        switch n {
        case "land": return L("Heel Nederland")
        case "provincie": return L("Provincie")
        case "veiligheidsregio": return L("Veiligheidsregio")
        case "ambulanceregio": return L("Ambulanceregio")
        case "gemeente": return L("Gemeente")
        case "plaats": return L("Plaats")
        case "wijk": return L("Wijk")
        case "buurt": return L("Buurt")
        case "eenheid": return L("Politie-eenheid")
        default: return n
        }
    }

    /// The working area of A-Alerts: the municipality of Apeldoorn.
    static var werkgebied: StatRegio {
        StatRegio(code: Werkgebied.shared.gemeente.code, naam: Werkgebied.shared.gemeente.naam, niveau: "gemeente")
    }
    static let nederland = StatRegio(code: "NL01", naam: "Nederland", niveau: "land")
}

// MARK: - Official messages (contract §4)

/// Police news, missing persons, wanted, witness appeals and safety-region incidents, from the A-Alerts API.
struct OfficieelBericht: Decodable, Identifiable, Hashable, Sendable {
    struct Update: Decodable, Hashable, Sendable {
        let tijd: Date?
        let tekst: String
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: AnyKey.self)
            tijd = c.datum("tijd", "at", "datum")
            tekst = c.str("tekst", "text") ?? ""
        }
    }

    let id: String
    let bron: String
    let soort: String
    let titel: String
    let intro: String?
    let tekstHTML: String?
    let plaats: String?
    let gemeenteCode: String?
    let regio: String?
    let lat: Double?
    let lon: Double?
    let gepubliceerd: Date
    let bijgewerkt: Date?
    let status: String
    let url: URL?
    let afbeelding: URL?
    let afbeeldingen: [URL]
    let afbeeldingCredit: String?
    let incidentID: String?
    let updates: [Update]
    let bronNaamServer: String?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        id = c.str("id") ?? UUID().uuidString
        bron = c.str("bron") ?? ""
        soort = (c.str("soort") ?? "nieuws").lowercased()
        titel = c.str("titel", "title") ?? ""
        intro = c.str("intro")
        tekstHTML = c.str("tekst_html", "tekst")
        plaats = c.str("plaats")
        gemeenteCode = c.str("gemeente_code")
        regio = c.str("regio")
        lat = c.num("lat")
        lon = c.num("lon")
        gepubliceerd = c.datum("gepubliceerd", "at", "datum") ?? .distantPast
        bijgewerkt = c.datum("bijgewerkt")
        status = (c.str("status") ?? "actief").lowercased()
        url = c.str("url", "link").flatMap(URL.init(string:))
        let grote = c.str("afbeelding").flatMap(URL.init(string:))
        let lijst = c.strings("afbeeldingen").compactMap(URL.init(string:))
        afbeelding = grote ?? lijst.first
        afbeeldingen = lijst
        afbeeldingCredit = c.str("afbeelding_credit")
        incidentID = c.str("incident_id", "incident")
        updates = c.list(Update.self, "updates")
        bronNaamServer = c.str("bron_naam")
        guard !titel.isEmpty else { throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: "geen titel")) }
    }

    /// Withdrawn or removed messages are never shown.
    var isZichtbaar: Bool { status != "ingetrokken" && status != "verwijderd" }
    var isOpgelost: Bool { status == "opgelost" }
    var laatste: Date { max(bijgewerkt ?? gepubliceerd, gepubliceerd) }
    var isVeiligheidsregio: Bool { bron == "vnog" || bron.hasPrefix("vr") || soort == "incident" || soort == "update" }

    var bronNaam: String {
        // Police API and RSS are one source for the reader: "Politie" (the server names the technical feed).
        if bron.hasPrefix("politie") { return L("Politie") }
        if isVNOG { return "VNOG" }
        if let b = bronNaamServer, !b.isEmpty { return b }
        switch bron {
        default:
            if bron.hasPrefix("vr") { return L("Veiligheidsregio") }
            return bron.isEmpty ? L("Politie") : bron
        }
    }

    var soortLabel: String {
        switch soort {
        case "vermissing": return L("Vermissing")
        case "opsporing": return L("Opsporing")
        case "getuigenoproep": return L("Getuigenoproep")
        case "incident": return L("Incident")
        case "update": return L("Update")
        case "persalarm": return L("Persalarm")
        default: return L("Nieuws")
        }
    }

    /// "Politie · Vermissing · Apeldoorn".
    var label: String { [bronNaam, soortLabel, plaats].compactMap { $0 }.joined(separator: " · ") }

    /// Veiligheidsregio Noord- en Oost-Gelderland (bron vr06, ids "vnog:…").
    var isVNOG: Bool { bron == "vnog" || bron == "vr06" || id.hasPrefix("vnog:") }

    var icoon: String {
        if isVNOG { return "icon_vnog" }
        if isVeiligheidsregio { return "icon_brandweer" }
        return "icon_politie"
    }

    var kleur: StatKleur { isVeiligheidsregio ? .brandweer : .politie }

    /// The text as plain paragraphs (the API sends simple HTML).
    var alineas: [String] {
        guard let html = tekstHTML, !html.isEmpty else { return [] }
        return HTMLTekst.alineas(html)
    }

    /// Same message from another source (police API and RSS): url, else title and day.
    var dedupSleutel: String {
        if let url { return url.absoluteString.lowercased().replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
        return OfficieelBericht.titelSleutel(titel) + "|" + StatFormat.dagSleutel(gepubliceerd)
    }

    static func titelSleutel(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

/// Simple HTML → paragraphs (no WebKit needed).
enum HTMLTekst {
    static func alineas(_ html: String) -> [String] {
        var s = html
        for blok in ["</p>", "<br>", "<br/>", "<br />", "</li>", "</h2>", "</h3>", "</div>"] {
            s = s.replacingOccurrences(of: blok, with: "\n", options: .caseInsensitive)
        }
        s = s.replacingOccurrences(of: "<li>", with: "• ", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entiteiten = ["&nbsp;": " ", "&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">",
                          "&euml;": "ë", "&eacute;": "é", "&egrave;": "è", "&iuml;": "ï", "&ouml;": "ö", "&uuml;": "ü", "&ndash;": "–", "&mdash;": "—"]
        for (k, v) in entiteiten { s = s.replacingOccurrences(of: k, with: v) }
        return s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

// MARK: - Formatting

enum StatFormat {
    static func getal(_ n: Double, decimalen: Int = 0) -> String {
        n.formatted(.number.precision(.fractionLength(0...decimalen)).grouping(.automatic))
    }

    /// A value with its unit: "5.123", "12,4 %", "8 min 30 s", "31,2 per 1.000".
    static func waarde(_ n: Double, eenheid: String?) -> String {
        switch (eenheid ?? "aantal").lowercased() {
        case "aantal", "count", "": return getal(n, decimalen: n.rounded() == n ? 0 : 1)
        case "procent", "%", "pct", "percentage": return getal(n, decimalen: 1) + " %"
        case "seconden", "sec", "s":
            let m = Int(n) / 60, s = Int(n) % 60
            return m > 0 ? (s > 0 ? "\(m) min \(s) s" : "\(m) min") : "\(s) s"
        case "minuten", "min": return getal(n, decimalen: 1) + " min"
        case "uur", "uren": return getal(n, decimalen: 1) + " " + L("uur")
        case "per_1000", "per 1000", "per1000": return getal(n, decimalen: 1) + " " + L("per 1.000 inwoners")
        default: return getal(n, decimalen: 1) + " " + eenheid!
        }
    }

    static func eenheidLabel(_ e: String) -> String {
        switch e.lowercased() {
        case "aantal", "count": return L("aantal")
        case "procent", "%", "pct", "percentage": return L("procent")
        case "seconden", "sec", "s": return L("seconden")
        case "minuten", "min": return L("minuten")
        case "per_1000", "per1000", "per 1000": return L("per 1.000 inwoners")
        default: return e
        }
    }

    /// "+2,9 %" / "−4,1 %".
    static func verandering(_ pct: Double) -> String {
        let t = getal(abs(pct), decimalen: 1) + " %"
        return pct > 0 ? "+" + t : (pct < 0 ? "−" + t : "0 %")
    }

    private static let dagFormat: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Amsterdam")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dagSleutel(_ d: Date) -> String { dagFormat.string(from: d) }
    static func alleenDatum(_ s: String) -> Date? { s.count >= 10 ? dagFormat.date(from: String(s.prefix(10))) : nil }

    static func datumTijd(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).year().hour().minute()) }
    static func datum(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).year()) }
}

// MARK: - Filters

/// The chosen filters (kept on this device, the last ones used).
struct StatFilters: Codable, Hashable, Sendable {
    enum Vergelijk: String, Codable, CaseIterable, Sendable { case geen, vorige, vorigjaar }
    var geo: StatRegio
    /// jaar | maand | week | dag | aangepast.
    var periode: String = "jaar"
    var jaar: Int
    var maand: Int
    var van: Date?
    var tot: Date?
    var categorie: String?
    var categorieLabel: String?
    var vergelijk: Vergelijk = .geen
    var vergelijkGeo: [StatRegio] = []

    static var standaard: StatFilters {
        let nu = Calendar.current.dateComponents([.year, .month], from: .now)
        return StatFilters(geo: .werkgebied, jaar: nu.year ?? 2026, maand: nu.month ?? 1)
    }

    /// Query parameters of the contract (§2).
    func query(tab: String?) -> [String: String] {
        var q: [String: String] = [:]
        if let tab { q["tab"] = tab }
        if let code = geo.code { q["geo"] = code } else { q["plaats"] = geo.naam }
        if geo.niveau == "plaats", let code = geo.code, code.hasPrefix("WP:") { q["plaats"] = String(code.dropFirst(3)) }
        // "aangepast" is not a period type of the server: then only van/tot.
        if periode != "aangepast" { q["periode"] = periode }
        switch periode {
        case "maand":
            q["jaar"] = String(jaar); q["maand"] = String(maand)
        case "week", "dag", "aangepast":
            if let van { q["van"] = StatFormat.dagSleutel(van) }
            if let tot { q["tot"] = StatFormat.dagSleutel(tot) }
        default:
            q["jaar"] = String(jaar)
        }
        if vergelijk != .geen { q["vergelijk"] = vergelijk.rawValue }
        let codes = vergelijkGeo.compactMap(\.code)
        if !codes.isEmpty { q["vergelijk_geo"] = codes.joined(separator: ",") }
        return q
    }
}

// MARK: - API

extension P2000API {
    func statBronnen() async throws -> [StatBron] {
        struct Omhulsel: Decodable {
            let lijst: [StatBron]
            init(from d: Decoder) throws {
                if let l = try? d.singleValueContainer().decode([Los<StatBron>].self) { lijst = l.compactMap(\.waarde); return }
                let c = try d.container(keyedBy: AnyKey.self)
                lijst = c.list(StatBron.self, "bronnen", "sources", "items")
            }
        }
        return try await getJSON("v1/statistics/sources", as: Omhulsel.self).lijst
    }

    func statBlock(_ pad: String, query: [String: String]) async throws -> StatBlock {
        let data = try await getData(pad, query: query)
        if let block = try? JSONDecoder().decode(StatBlock.self, from: data) { return block }
        if let lijst = try? JSONDecoder().decode([Los<StatItem>].self, from: data) { return StatBlock(items: lijst.compactMap(\.waarde)) }
        throw APIError.badStatus(422)
    }

    func statRegios(niveau: String, parent: String? = nil, zoek: String? = nil) async throws -> [StatRegio] {
        var q = ["niveau": niveau]
        if let parent { q["parent"] = parent }
        if let zoek, !zoek.isEmpty { q["q"] = zoek }
        struct Omhulsel: Decodable {
            let lijst: [StatRegio]
            init(from d: Decoder) throws {
                if let l = try? d.singleValueContainer().decode([Los<StatRegio>].self) { lijst = l.compactMap(\.waarde); return }
                let c = try d.container(keyedBy: AnyKey.self)
                lijst = c.list(StatRegio.self, "regios", "items", "regions")
            }
        }
        return try await getJSON("v1/regions", query: q, as: Omhulsel.self).lijst
    }

    /// A list of official messages (§4). Withdrawn ones are left out here already.
    func officieleBerichten(_ pad: String, query: [String: String] = [:]) async throws -> [OfficieelBericht] {
        struct Omhulsel: Decodable {
            let lijst: [OfficieelBericht]
            init(from d: Decoder) throws {
                if let l = try? d.singleValueContainer().decode([Los<OfficieelBericht>].self) { lijst = l.compactMap(\.waarde); return }
                let c = try d.container(keyedBy: AnyKey.self)
                lijst = c.list(OfficieelBericht.self, "berichten", "items", "data")
            }
        }
        return try await getJSON(pad, query: query, as: Omhulsel.self).lijst.filter(\.isZichtbaar)
    }

    /// One message (push tap): GET /v1/police/news/{id} or /v1/safety-regions/incidents/{id}; nil when withdrawn (404).
    func officieelBericht(id: String) async -> OfficieelBericht? {
        let enc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let regio = id.hasPrefix("vnog:") || id.range(of: #"^vr\d\d:"#, options: .regularExpression) != nil
        let pad = regio ? "v1/safety-regions/incidents/\(enc)" : "v1/police/news/\(enc)"
        guard let b = try? await getJSON(pad, as: OfficieelBericht.self), b.isZichtbaar else { return nil }
        return b
    }

    /// GET /v1/incidents/{id}/timeline: the official messages linked to an incident (P2000 itself is in Verloop already).
    func incidentTijdlijn(_ id: String) async -> [OfficieelBericht] {
        struct Omhulsel: Decodable {
            let lijst: [OfficieelBericht]
            init(from d: Decoder) throws {
                if let l = try? d.singleValueContainer().decode([Los<OfficieelBericht>].self) { lijst = l.compactMap(\.waarde); return }
                let c = try d.container(keyedBy: AnyKey.self)
                lijst = c.list(OfficieelBericht.self, "berichten", "officieel", "timeline", "tijdlijn", "items")
            }
        }
        let pad = "v1/incidents/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)/timeline"
        let lijst = (try? await getJSON(pad, as: Omhulsel.self).lijst) ?? []
        // P2000 alerts in the timeline are shown by the existing Verloop; here only the official messages.
        return lijst.filter { $0.isZichtbaar && $0.bron != "p2000" }
    }
}

// MARK: - Stores

/// The sources and what the server offers (GET /v1/statistics/sources), kept 10 minutes.
@MainActor
@Observable
final class StatBronnenStore {
    static let shared = StatBronnenStore()
    private(set) var bronnen: [StatBron] = []
    /// True once the endpoint answered (a server with the new statistics).
    private(set) var geladen = false
    private(set) var fout: String?
    /// The legacy 28-day figures (also the helicopter figures of before).
    var legacy: Statistiek? { StatistiekStore.shared.stat }
    @ObservationIgnored private var laatst: Date?

    func laad(force: Bool = false) async {
        if !force, let laatst, Date.now.timeIntervalSince(laatst) < 600, geladen { return }
        do {
            bronnen = try await P2000API.shared.statBronnen()
            geladen = true
            fout = nil
            laatst = .now
        } catch {
            fout = error.localizedDescription
        }
    }

    func bronnen(van cat: StatCategorie) -> [StatBron] { bronnen.filter { $0.hoortBij(cat) } }

    /// Statistical sources of this category that are on and available and list at least one available tab.
    func bruikbaar(_ cat: StatCategorie) -> [StatBron] {
        bronnen(van: cat).filter(\.heeftTabs)
    }

    /// The tabs to show, in the order of the contract (unknown tabs of the server after them).
    func tabs(_ cat: StatCategorie) -> [(id: String, label: String)] {
        var lijst: [(id: String, label: String)] = []
        var gezien = Set<String>()
        let serverTabs = bruikbaar(cat).flatMap(\.tabs).filter(\.beschikbaar)
        let beschikbaar = Dictionary(serverTabs.map { (StatTabLabel.normaal($0.id), $0) }, uniquingKeysWith: { a, _ in a })
        // P2000 and helicopters always have their overview (the figures the app had before).
        let altijd: Set<String> = (cat == .p2000 || cat == .helikopters) ? ["overzicht"] : []
        for id in cat.standaardTabs where beschikbaar[id] != nil || altijd.contains(id) {
            lijst.append((id, StatTabLabel.label(id, server: beschikbaar[id]?.label)))
            gezien.insert(id)
        }
        for t in serverTabs where !gezien.contains(StatTabLabel.normaal(t.id)) {
            gezien.insert(StatTabLabel.normaal(t.id))
            lijst.append((t.id, StatTabLabel.label(t.id, server: t.label)))
        }
        return lijst
    }

    /// The tab to open with: the server's `standaard_tab` when it is offered, else the first tab.
    func standaardTab(_ cat: StatCategorie) -> String? {
        let lijst = tabs(cat)
        for b in bruikbaar(cat) {
            if let t = b.standaardTab, let tab = lijst.first(where: { StatTabLabel.normaal($0.id) == StatTabLabel.normaal(t) }) { return tab.id }
        }
        return lijst.first?.id
    }

    /// Notes of sources that have only part of their data (shown above the page).
    func opmerkingen(_ cat: StatCategorie) -> [String] {
        var gezien = Set<String>()
        return bronnen(van: cat).filter { $0.heeftTabs && $0.gedeeltelijk }.compactMap { $0.opmerking ?? $0.reden }
            .filter { !$0.isEmpty && gezien.insert($0).inserted }
    }

    /// The server tab id for a normalised id (so the request uses the server's own spelling).
    func serverTab(_ cat: StatCategorie, _ id: String) -> String {
        bruikbaar(cat).flatMap(\.tabs).first { StatTabLabel.normaal($0.id) == StatTabLabel.normaal(id) }?.id ?? id
    }

    /// True when the tab is served by the API (not only the figures of before).
    func apiTab(_ cat: StatCategorie, _ id: String) -> Bool {
        bruikbaar(cat).flatMap(\.tabs).contains { $0.beschikbaar && StatTabLabel.normaal($0.id) == StatTabLabel.normaal(id) }
    }

    /// Which categories are shown in the list.
    func zichtbaar(_ cat: StatCategorie, overzicht: StatBlock?) -> Bool {
        switch cat {
        case .p2000: return true
        case .helikopters:
            if !bruikbaar(.helikopters).isEmpty { return true }
            guard let h = legacy?.helikopters else { return false }
            return (h.inzetten ?? 0) > 0 || !h.perToestel.isEmpty
        case .alle:
            return geladen && (overzicht.map { $0.beschikbaar && !$0.kerncijfers.isEmpty } ?? false)
        default:
            return !bruikbaar(cat).isEmpty
        }
    }

    /// Filters every source of this category supports (tokens such as "geo:gemeente", "periode:maand").
    func filters(_ cat: StatCategorie) -> Set<String> {
        // The category filter is left out: the server splits categories by tab, not by this parameter.
        Set(bruikbaar(cat).flatMap(\.filters)).filter { !$0.hasPrefix("categorie:") }
    }

    /// Years for the year picker: from the oldest to the newest period the sources have; at least this year.
    var jaren: [Int] {
        let nu = Calendar.current.component(.year, from: .now)
        var set = Set<Int>([nu])
        for b in bronnen where b.heeftTabs { if let r = b.jaren { set.formUnion(r) } }
        return set.sorted(by: >)
    }

    /// A source by id (for the source line).
    func bron(_ id: String?) -> StatBron? { id.flatMap { i in bronnen.first { $0.id == i } } }
}

/// The filters in use, saved on this device after every change.
@MainActor
@Observable
final class StatFilterStore {
    static let shared = StatFilterStore()
    private static let sleutel = "stat.filters.v1"

    var filters: StatFilters { didSet { bewaar() } }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.sleutel),
           let f = try? JSONDecoder().decode(StatFilters.self, from: data) {
            filters = f
        } else {
            filters = .standaard
        }
        // Without access to the whole country only the own working area may be chosen.
        if !StatGebiedRechten.toegestaan(filters.geo) { filters.geo = .werkgebied }
        filters.vergelijkGeo = filters.vergelijkGeo.filter(StatGebiedRechten.toegestaan)
    }

    private func bewaar() {
        if let data = try? JSONEncoder().encode(filters) { UserDefaults.standard.set(data, forKey: Self.sleutel) }
    }

    func herstel() { filters = .standaard }
}

/// Which areas this device may choose: the own working area, or anything with access to the whole country.
enum StatGebiedRechten {
    static var landelijk: Bool { Landelijk.heeftToegang }

    static func toegestaan(_ r: StatRegio) -> Bool {
        if landelijk { return true }
        let gm = Werkgebied.shared.gemeente.code.uppercased()
        let gmNummer = String(gm.dropFirst(2))
        guard let code = r.code?.uppercased() else {
            // A place without a code: only the places of the working area (Teuge included).
            return Werkgebied.shared.plaats(r.naam) != nil
        }
        if code == gm { return true }
        // Also allowed by the server without more rights: the country, Gelderland, safety region and ambulance region
        // Noord- en Oost-Gelderland and the municipalities in it (the server filters its region lists the same way).
        if ["NL01", "PV25", "VR06", "RAV06"].contains(code) { return true }
        if r.niveau == "gemeente", r.parent?.uppercased() == "VR06" { return true }
        if code.hasPrefix("WP:"), r.parent?.uppercased() == gm { return true }
        if code.hasPrefix("WK" + gmNummer) || code.hasPrefix("BU" + gmNummer) { return true }
        // Districts and neighbourhoods come from the server's lists, which follow the rights already.
        if code.hasPrefix("WK") || code.hasPrefix("BU") { return true }
        if r.parent?.uppercased() == gm { return true }
        if r.niveau == "plaats", Werkgebied.shared.plaats(r.naam) != nil { return true }
        return false
    }
}

/// One cache per request, 10 minutes (statistics change at most daily).
@MainActor
final class StatBlockCache {
    static let shared = StatBlockCache()
    private var cache: [String: (block: StatBlock, at: Date)] = [:]

    func block(_ pad: String, query: [String: String], force: Bool = false) async throws -> StatBlock {
        let sleutel = pad + "?" + query.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        if !force, let c = cache[sleutel], Date.now.timeIntervalSince(c.at) < 600 { return c.block }
        let b = try await P2000API.shared.statBlock(pad, query: query)
        cache[sleutel] = (b, .now)
        return b
    }
}

/// Police news, missing persons, wanted, witness appeals and safety-region incidents for the tab Actueel.
@MainActor
@Observable
final class OfficieleBerichtenStore {
    static let shared = OfficieleBerichtenStore()
    private(set) var items: [OfficieelBericht] = []
    @ObservationIgnored private var laatst: Date?

    func laad(force: Bool = false) async {
        if !force, let laatst, Date.now.timeIntervalSince(laatst) < 120 { return }
        laatst = .now
        // Léon (2.1.1): Actueel shows only messages for the working area (Apeldoorn and Teuge), also on a device that
        // may see more: the server's own region (VR06) is asked, and the app keeps what belongs to the working area.
        let regio = ["regio": "VR06"]
        async let nieuws = haal("v1/police/news", regio)
        async let vermist = haal("v1/police/missing-persons", regio)
        async let gezocht = haal("v1/police/wanted", regio)
        async let incidenten = haal("v1/safety-regions/incidents", regio)
        let lijsten = await [nieuws, vermist, gezocht, incidenten]
        let alles = lijsten.flatMap { $0 }.filter(Self.inWerkgebied)
        // Police API and RSS can bring the same message: keep the newest version once.
        // Like the rest of Actueel: the last 30 days (the safety region also lists closed incidents of long ago).
        let grens = Date.now.addingTimeInterval(-30 * 86_400)
        var gezien = [String: OfficieelBericht]()
        for b in alles where b.isZichtbaar && b.laatste >= grens {
            if let oud = gezien[b.dedupSleutel], oud.laatste >= b.laatste { continue }
            gezien[b.dedupSleutel] = b
        }
        items = gezien.values.sorted { $0.laatste > $1.laatste }
    }

    /// Municipality of Apeldoorn, a place of the working area (Teuge), or a spot inside it.
    nonisolated static func inWerkgebied(_ b: OfficieelBericht) -> Bool {
        let wg = Werkgebied.shared
        if let gm = b.gemeenteCode?.uppercased(), gm == wg.gemeente.code.uppercased() { return true }
        if let p = b.plaats, wg.plaats(p) != nil { return true }
        if let lat = b.lat, let lon = b.lon, wg.contains(lat: lat, lon: lon) { return true }
        return false
    }

    private func haal(_ pad: String, _ q: [String: String]) async -> [OfficieelBericht] {
        var q = q
        q["per_pagina"] = "100"
        return (try? await P2000API.shared.officieleBerichten(pad, query: q)) ?? []
    }

    /// The messages that are not already in the news list (the existing police news has the same url or title).
    func nieuw(naast nieuws: [NieuwsItem]) -> [OfficieelBericht] {
        let urls = Set(nieuws.flatMap { [$0.bronUrl, $0.link] }.compactMap { $0?.absoluteString.lowercased() })
        let titels = Set(nieuws.map { OfficieelBericht.titelSleutel($0.titel) })
        return items.filter { b in
            if let u = b.url?.absoluteString.lowercased(), urls.contains(u) { return false }
            return !titels.contains(OfficieelBericht.titelSleutel(b.titel))
        }
    }
}

/// Official messages per incident for the Verloop of an alert, fetched together with the P2000 Verloop.
@MainActor
@Observable
final class IncidentBerichtenStore {
    static let shared = IncidentBerichtenStore()
    private var perIncident: [String: [OfficieelBericht]] = [:]
    @ObservationIgnored private var geladen: [String: Date] = [:]

    private func sleutel(_ m: Melding) -> String { m.incident ?? m.guid }

    func berichten(voor m: Melding) -> [OfficieelBericht] { perIncident[sleutel(m)] ?? [] }

    func laad(_ m: Melding) async {
        let id = sleutel(m)
        if let t = geladen[id], Date.now.timeIntervalSince(t) < 120 { return }
        geladen[id] = .now
        let lijst = await P2000API.shared.incidentTijdlijn(id).sorted { $0.gepubliceerd > $1.gepubliceerd }
        if lijst != (perIncident[id] ?? []) { perIncident[id] = lijst }
    }
}
