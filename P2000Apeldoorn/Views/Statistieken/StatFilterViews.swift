import SwiftUI

// Filters of the statistics: area, period, category and comparisons. Only what the source supports is shown
// (tokens such as "geo:gemeente", "periode:maand", "categorie:soort_misdrijf", "vergelijk:vorige" in `filters`).
// The area follows the rights of this device: the working area, or more where this device may see more.

/// The filter tokens of a source, read once.
struct StatOndersteuning {
    let tokens: Set<String>

    init(_ tokens: Set<String>) { self.tokens = tokens }

    private func waarden(_ soort: String) -> [String] {
        tokens.filter { $0.hasPrefix(soort + ":") }.map { String($0.dropFirst(soort.count + 1)) }
    }

    var geoNiveaus: Set<String> { Set(waarden("geo")) }
    var perioden: [String] {
        let volgorde = ["jaar", "maand", "week", "dag", "aangepast"]
        let w = Set(waarden("periode"))
        return volgorde.filter(w.contains)
    }
    var categorieen: [String] { waarden("categorie").sorted() }
    var vergelijkVorige: Bool { tokens.contains("vergelijk:vorige") }
    var vergelijkVorigJaar: Bool { tokens.contains("vergelijk:vorigjaar") }
    var vergelijkGeo: Bool { tokens.contains("vergelijk:geo") }
    var isLeeg: Bool { tokens.isEmpty }

    static func categorieLabel(_ c: String) -> String {
        switch c {
        case "soort_misdrijf", "misdrijf", "type_misdrijf": return L("Type misdrijf")
        case "soort_overlast", "overlast", "type_overlast": return L("Type overlast")
        case "incidentcategorie", "incident", "categorie": return L("Incidentcategorie")
        case "dienst", "hulpdienst": return L("Hulpdienst")
        case "prioriteit", "urgentie": return L("Prioriteit")
        default: return c.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func periodeLabel(_ p: String) -> String {
        switch p {
        case "jaar": return L("Jaar")
        case "maand": return L("Maand")
        case "week": return L("Week")
        case "dag": return L("Dag")
        case "aangepast": return L("Aangepaste periode")
        default: return p
        }
    }
}

/// The filter sheet.
struct StatFilterSheet: View {
    let ondersteuning: StatOndersteuning
    /// Options for the category filter (the items of the first distribution of the block).
    var categorieOpties: [StatBlock.VerdelingItem] = []
    @State private var store = StatFilterStore.shared
    @State private var bronnen = StatBronnenStore.shared
    @State private var toonGebied = false
    @State private var toonVergelijk = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    Button { toonGebied = true } label: {
                        LabeledContent(L("Gebied")) {
                            Text(store.filters.geo.naam).foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                } header: {
                    Text(L("Gebied"))
                } footer: {
                    Text(Lf("Niveau: %@", StatRegio.niveauLabel(store.filters.geo.niveau)))
                }

                if !ondersteuning.perioden.isEmpty {
                    Section(L("Periode")) {
                        Picker(L("Per"), selection: $store.filters.periode) {
                            ForEach(ondersteuning.perioden, id: \.self) { Text(StatOndersteuning.periodeLabel($0)).tag($0) }
                        }
                        switch store.filters.periode {
                        case "maand":
                            Picker(L("Jaar"), selection: $store.filters.jaar) { ForEach(bronnen.jaren, id: \.self) { Text(String($0)).tag($0) } }
                            Picker(L("Maand"), selection: $store.filters.maand) {
                                ForEach(1...12, id: \.self) { m in Text(Calendar.current.monthSymbols[m - 1].capitalized).tag(m) }
                            }
                        case "week", "dag":
                            DatePicker(store.filters.periode == "week" ? L("Week van") : L("Dag"), selection: datum, in: ...Date.now, displayedComponents: .date)
                        case "aangepast":
                            DatePicker(L("Van"), selection: van, in: ...Date.now, displayedComponents: .date)
                            DatePicker(L("Tot en met"), selection: tot, in: ...Date.now, displayedComponents: .date)
                        default:
                            Picker(L("Jaar"), selection: $store.filters.jaar) { ForEach(bronnen.jaren, id: \.self) { Text(String($0)).tag($0) } }
                        }
                    }
                }

                if let dimensie = ondersteuning.categorieen.first, !categorieOpties.isEmpty {
                    Section(StatOndersteuning.categorieLabel(dimensie)) {
                        Picker(StatOndersteuning.categorieLabel(dimensie), selection: Binding(get: { store.filters.categorie ?? "" }, set: { v in
                            store.filters.categorie = v.isEmpty ? nil : v
                            store.filters.categorieLabel = categorieOpties.first { $0.id == v }?.label
                        })) {
                            Text(L("Alle")).tag("")
                            ForEach(categorieOpties) { Text($0.label).tag($0.id) }
                        }
                    }
                }

                if ondersteuning.vergelijkVorige || ondersteuning.vergelijkVorigJaar || ondersteuning.vergelijkGeo {
                    Section {
                        if ondersteuning.vergelijkVorige || ondersteuning.vergelijkVorigJaar {
                            Picker(L("Vergelijk met"), selection: $store.filters.vergelijk) {
                                Text(L("Niets")).tag(StatFilters.Vergelijk.geen)
                                if ondersteuning.vergelijkVorige { Text(L("Vorige periode")).tag(StatFilters.Vergelijk.vorige) }
                                if ondersteuning.vergelijkVorigJaar { Text(L("Zelfde periode vorig jaar")).tag(StatFilters.Vergelijk.vorigjaar) }
                            }
                        }
                        if ondersteuning.vergelijkGeo {
                            Button { toonVergelijk = true } label: {
                                LabeledContent(L("Vergelijk gebieden")) {
                                    Text(store.filters.vergelijkGeo.isEmpty ? L("Geen") : store.filters.vergelijkGeo.map(\.naam).joined(separator: ", "))
                                        .foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    } header: {
                        Text(L("Vergelijken"))
                    } footer: {
                        Text(L("Vergelijk met de periode ervoor, dezelfde periode een jaar eerder, of met andere gemeenten of wijken (tot vier)."))
                    }
                }

                Section {
                    Button(L("Standaardfilters"), role: .destructive) { store.herstel() }
                } footer: {
                    Text(L("Je laatste keuze wordt op dit apparaat bewaard."))
                }
            }
            .formStyle(.grouped)
            .navigationTitle(L("Filters"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Klaar")) { dismiss() } } }
            .sheet(isPresented: $toonGebied) {
                StatGebiedKiezer(niveaus: ondersteuning.geoNiveaus, geselecteerd: [store.filters.geo.id]) { r in
                    store.filters.geo = r
                    store.filters.vergelijkGeo.removeAll { $0.id == r.id }
                    toonGebied = false
                }
            }
            .sheet(isPresented: $toonVergelijk) {
                StatGebiedKiezer(niveaus: ondersteuning.geoNiveaus, geselecteerd: Set(store.filters.vergelijkGeo.map(\.id)), meerdere: true) { r in
                    if let i = store.filters.vergelijkGeo.firstIndex(where: { $0.id == r.id }) {
                        store.filters.vergelijkGeo.remove(at: i)
                    } else if store.filters.vergelijkGeo.count < 4, r.id != store.filters.geo.id {
                        store.filters.vergelijkGeo.append(r)
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }

    private var datum: Binding<Date> {
        Binding(get: { store.filters.van ?? .now }, set: { d in
            let cal = Calendar.current
            if store.filters.periode == "week" {
                let start = cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d
                store.filters.van = start
                store.filters.tot = cal.date(byAdding: .day, value: 6, to: start)
            } else {
                store.filters.van = cal.startOfDay(for: d)
                store.filters.tot = cal.startOfDay(for: d)
            }
        })
    }
    private var van: Binding<Date> {
        Binding(get: { store.filters.van ?? Calendar.current.date(byAdding: .month, value: -1, to: .now)! }, set: { store.filters.van = $0 })
    }
    private var tot: Binding<Date> {
        Binding(get: { store.filters.tot ?? .now }, set: { store.filters.tot = max($0, store.filters.van ?? $0) })
    }
}

/// Choose an area. Without more rights only the working area (its places, districts and neighbourhoods).
struct StatGebiedKiezer: View {
    /// Levels the source supports (empty = every level).
    var niveaus: Set<String> = []
    var geselecteerd: Set<String> = []
    var meerdere = false
    let kies: (StatRegio) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var zoek = ""
    @State private var lijsten: [String: [StatRegio]] = [:]
    @State private var zoekResultaat: [StatRegio] = []
    @State private var laden = true

    private var landelijk: Bool { StatGebiedRechten.landelijk }
    private func mag(_ niveau: String) -> Bool { niveaus.isEmpty || niveaus.contains(niveau) }
    private var werkgebiedCode: String { Werkgebied.shared.gemeente.code }
    /// Districts of the chosen municipality (else of the working area).
    private var wijkGemeente: String {
        let g = StatFilterStore.shared.filters.geo
        if g.niveau == "gemeente", let c = g.code, c.hasPrefix("GM") { return c }
        if let p = g.parent, p.hasPrefix("GM") { return p }
        return werkgebiedCode
    }

    var body: some View {
        NavigationStack {
            List {
                if !zoek.isEmpty {
                    Section(L("Zoekresultaten")) {
                        let lokaal = lijsten.values.flatMap { $0 }.filter { $0.naam.localizedCaseInsensitiveContains(zoek) }
                        let alles = uniek(lokaal + zoekResultaat).filter(StatGebiedRechten.toegestaan)
                        if alles.isEmpty { Text(L("Niets gevonden")).foregroundStyle(.secondary) }
                        ForEach(alles) { rij($0, metNiveau: true) }
                    }
                } else {
                    // The server already leaves out the areas this device may not choose.
                    if mag("land") { Section { rij(.nederland) } }
                    sectie(L("Provincies"), "provincie")
                    sectie(L("Veiligheidsregio's"), "veiligheidsregio")
                    sectie(L("Ambulanceregio's"), "ambulanceregio")
                    if mag("gemeente") {
                        Section(L("Gemeenten")) {
                            rij(.werkgebied)
                            ForEach((lijsten["gemeente"] ?? []).filter { $0.code != StatRegio.werkgebied.code }) { rij($0) }
                        }
                    }
                    sectie(L("Plaatsen"), "plaats")
                    if mag("wijk"), let wijken = lijsten["wijk"], !wijken.isEmpty {
                        Section(L("Wijken")) {
                            ForEach(wijken) { w in
                                if mag("buurt") {
                                    NavigationLink { BuurtenLijst(wijk: w, geselecteerd: geselecteerd, meerdere: meerdere, kies: kiesEnSluit) } label: { label(w, metNiveau: false) }
                                } else {
                                    rij(w)
                                }
                            }
                        }
                    }
                    if laden { ProgressView().frame(maxWidth: .infinity) }
                }
            }
            .navigationTitle(meerdere ? L("Vergelijk gebieden") : L("Kies een gebied"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $zoek, prompt: landelijk ? L("Zoek een gemeente, plaats of wijk") : L("Zoek een plaats of wijk"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Klaar")) { dismiss() } } }
            .task { await laad() }
            .task(id: zoek) {
                guard landelijk, zoek.count >= 2 else { zoekResultaat = []; return }
                try? await Task.sleep(for: .milliseconds(300))
                var r: [StatRegio] = []
                for n in ["gemeente", "plaats", "wijk"] where mag(n) {
                    r += (try? await P2000API.shared.statRegios(niveau: n, zoek: zoek)) ?? []
                }
                zoekResultaat = r
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    @ViewBuilder private func sectie(_ titel: String, _ niveau: String) -> some View {
        if mag(niveau), let l = lijsten[niveau], !l.isEmpty {
            Section(titel) { ForEach(l) { rij($0) } }
        }
    }

    private func kiesEnSluit(_ r: StatRegio) {
        kies(r)
        if !meerdere { dismiss() }
    }

    private func rij(_ r: StatRegio, metNiveau: Bool = false) -> some View {
        Button { kiesEnSluit(r) } label: { label(r, metNiveau: metNiveau) }
            .foregroundStyle(.primary)
    }

    private func label(_ r: StatRegio, metNiveau: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(r.naam)
                if metNiveau { Text(StatRegio.niveauLabel(r.niveau)).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if geselecteerd.contains(r.id) { Image(systemName: "checkmark").foregroundStyle(Theme.red) }
        }
        .contentShape(Rectangle())
    }

    private func uniek(_ l: [StatRegio]) -> [StatRegio] {
        var gezien = Set<String>()
        return l.filter { gezien.insert($0.id).inserted }
    }

    private func laad() async {
        defer { laden = false }
        var nieuw: [String: [StatRegio]] = [:]
        for n in ["provincie", "veiligheidsregio", "ambulanceregio"] where mag(n) {
            nieuw[n] = (try? await P2000API.shared.statRegios(niveau: n)) ?? []
        }
        if mag("gemeente"), !landelijk {
            // The municipalities of the own safety region (all of them with more rights: search).
            nieuw["gemeente"] = ((try? await P2000API.shared.statRegios(niveau: "gemeente", parent: "VR06")) ?? [])
                .sorted { $0.naam.localizedCompare($1.naam) == .orderedAscending }
        }
        if mag("plaats") {
            var plaatsen = (try? await P2000API.shared.statRegios(niveau: "plaats", parent: werkgebiedCode)) ?? []
            // Teuge belongs to the working area but lies in another municipality.
            let ontbreekt = Werkgebied.shared.plaatsen.filter { p in p.woonplaats && !plaatsen.contains { $0.naam.caseInsensitiveCompare(p.naam) == .orderedSame } }
            if plaatsen.isEmpty {
                // No region list from the server: the places of the working area by name (the server matches them).
                plaatsen = ontbreekt.map { StatRegio(code: nil, naam: $0.naam, niveau: "plaats", lat: $0.lat, lon: $0.lon) }
            } else {
                for p in ontbreekt.prefix(3) {
                    let r = try? await P2000API.shared.statRegios(niveau: "plaats", zoek: p.naam).first { $0.naam.caseInsensitiveCompare(p.naam) == .orderedSame }
                    plaatsen.append(r ?? StatRegio(code: nil, naam: p.naam, niveau: "plaats", lat: p.lat, lon: p.lon))
                }
            }
            nieuw["plaats"] = plaatsen.sorted { $0.naam.localizedCompare($1.naam) == .orderedAscending }
        }
        if mag("wijk") {
            nieuw["wijk"] = ((try? await P2000API.shared.statRegios(niveau: "wijk", parent: wijkGemeente)) ?? [])
                .sorted { $0.naam.localizedCompare($1.naam) == .orderedAscending }
        }
        // The server lists only what this device may choose.
        lijsten = nieuw
    }
}

/// The neighbourhoods of one district (and the district itself).
private struct BuurtenLijst: View {
    let wijk: StatRegio
    let geselecteerd: Set<String>
    let meerdere: Bool
    let kies: (StatRegio) -> Void
    @State private var buurten: [StatRegio] = []
    @State private var laden = true

    var body: some View {
        List {
            Section { knop(wijk) }
            Section(L("Buurten")) {
                if laden { ProgressView() }
                ForEach(buurten) { knop($0) }
            }
        }
        .navigationTitle(wijk.naam)
        .task {
            if let code = wijk.code {
                buurten = ((try? await P2000API.shared.statRegios(niveau: "buurt", parent: code)) ?? [])
                    .filter(StatGebiedRechten.toegestaan)
                    .sorted { $0.naam.localizedCompare($1.naam) == .orderedAscending }
            }
            laden = false
        }
    }

    private func knop(_ r: StatRegio) -> some View {
        Button { kies(r) } label: {
            HStack {
                Text(r.naam)
                Spacer()
                if geselecteerd.contains(r.id) { Image(systemName: "checkmark").foregroundStyle(Theme.red) }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
    }
}
