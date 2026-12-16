import SwiftUI

// Tab Statistieken (2.1.1, build 138): first choose a category or data source, then its page with tabs, filters,
// charts and figures. No new main tab. iPhone: a list that opens the page; iPad and Mac: list and page side by side.

extension StatCategorie {
    var titel: String {
        switch self {
        case .alle: return L("Alle hulpdiensten")
        case .p2000: return "P2000"
        case .politie: return L("Politie Open Data")
        case .brandweer: return L("Brandweer Open Data")
        case .ambulance: return L("Ambulancezorg Open Data")
        case .helikopters: return L("Helikopters")
        case .locaties: return L("Hulpdienstlocaties")
        }
    }

    var omschrijving: String {
        switch self {
        case .alle: return L("Gecombineerde kerncijfers en trends")
        case .p2000: return L("Meldingen, prioriteiten en incidenten")
        case .politie: return L("Criminaliteit, overlast en reactietijden")
        case .brandweer: return L("Incidenten, kazernes en opkomsttijden")
        case .ambulance: return L("Inzetten, urgenties en responstijden")
        case .helikopters: return L("Vluchten, registraties en trends")
        case .locaties: return L("Kazernes, bureaus en standplaatsen")
        }
    }
}

/// The own A-Alerts icon of a category on a tile in its colour.
struct StatCategorieIcoon: View {
    let categorie: StatCategorie
    var size: CGFloat = 44

    var body: some View {
        let kleur = categorie.kleur.color
        Group {
            switch categorie {
            case .p2000:
                TegelAfbeelding(naam: "tegel_p2000", size: size)
            case .locaties:
                // Same tile as Posten in Kaartlagen.
                LaagTegel(kleur: kleur, symbool: "house.fill", size: size)
            case .alle:
                tegel(Image("tab_statistieken").renderingMode(.template).resizable().scaledToFit().foregroundStyle(kleur), kleur: kleur)
            case .helikopters:
                tegel(Image("heli_lifeliner_ec135").resizable().scaledToFit(), kleur: kleur)
            case .politie:
                tegel(Image("icon_politie").resizable().scaledToFit(), kleur: kleur)
            case .brandweer:
                tegel(Image("icon_brandweer").resizable().scaledToFit(), kleur: kleur)
            case .ambulance:
                tegel(Image("icon_ambulance").resizable().scaledToFit(), kleur: kleur)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func tegel(_ beeld: some View, kleur: Color) -> some View {
        beeld
            .padding(size * 0.2)
            .frame(width: size, height: size)
            .background(kleur.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

struct StatsView: View {
    @State private var bronnen = StatBronnenStore.shared
    @State private var filterStore = StatFilterStore.shared
    @State private var legacy = StatistiekStore.shared
    @State private var selectie: StatCategorie?
    @State private var overzicht: StatBlock?
    @State private var toonFilters = false
    @State private var toonGebied = false
    @Environment(Router.self) private var router
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private var zichtbaar: [StatCategorie] {
        StatCategorie.allCases.filter { bronnen.zichtbaar($0, overzicht: overzicht) }
    }

    /// Every filter any available source supports (for the filter button of the overview).
    private var ondersteuning: StatOndersteuning {
        StatOndersteuning(Set(StatCategorie.allCases.flatMap { bronnen.filters($0) }))
    }

    var body: some View {
        NavigationSplitView {
            lijst
                .navigationTitle(L("Statistieken"))
                #if os(macOS)
                .navigationSplitViewColumnWidth(min: 300, ideal: 340)
                #endif
        } detail: {
            NavigationStack {
                if let selectie {
                    StatCategorieView(categorie: selectie) { self.selectie = $0 }
                        .id(selectie)
                } else {
                    ContentUnavailableView(L("Kies een categorie"), systemImage: "chart.bar.xaxis",
                                           description: Text(L("Kies links een hulpdienst of databron.")))
                }
            }
        }
        .task {
            await bronnen.laad()
            await legacy.laad()
            await laadOverzicht()
            #if os(macOS)
            if selectie == nil { selectie = .p2000 }
            #else
            if selectie == nil, sizeClass == .regular { selectie = .p2000 }
            #endif
        }
        .task(id: filterStore.filters) { await laadOverzicht() }
        // Push of a new statistics period: open that category.
        .onChange(of: router.statistiekOpen, initial: true) { _, cat in
            guard let cat else { return }
            router.statistiekOpen = nil
            selectie = cat
        }
        .sheet(isPresented: $toonFilters) { StatFilterSheet(ondersteuning: ondersteuning) }
        .sheet(isPresented: $toonGebied) {
            StatGebiedKiezer(niveaus: ondersteuning.geoNiveaus, geselecteerd: [filterStore.filters.geo.id]) { r in
                filterStore.filters.geo = r
                toonGebied = false
            }
        }
    }

    private var lijst: some View {
        List(selection: $selectie) {
            Section {
                kiezers
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                ForEach(zichtbaar) { cat in
                    NavigationLink(value: cat) { rij(cat) }
                }
            } footer: {
                if !bronnen.geladen, bronnen.fout != nil {
                    Text(L("Nieuwe statistiekbronnen zijn nu niet bereikbaar; de P2000-cijfers werken wel."))
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
        .refreshable {
            await bronnen.laad(force: true)
            await legacy.laad(force: true)
            await laadOverzicht(force: true)
        }
        .toolbar {
            if !ondersteuning.isLeeg {
                ToolbarItem(placement: .primaryAction) {
                    Button { toonFilters = true } label: { Label(L("Filters"), systemImage: "slider.horizontal.3") }
                }
            }
        }
    }

    /// Location (default: the area of the user) and year, like the categories below them.
    private var kiezers: some View {
        @Bindable var filterStore = filterStore
        return HStack(spacing: 10) {
            Button { toonGebied = true } label: {
                HStack {
                    Image(systemName: "mappin.and.ellipse")
                    Text(filterStore.filters.geo.naam).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .font(AppFont.body(16, .medium))
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.secondary.opacity(0.2)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Lf("Gebied: %@", filterStore.filters.geo.naam))
            Menu {
                Picker(L("Jaar"), selection: Binding(get: { filterStore.filters.jaar }, set: { j in
                    filterStore.filters.jaar = j
                    if filterStore.filters.periode != "maand" { filterStore.filters.periode = "jaar" }
                })) {
                    ForEach(bronnen.jaren, id: \.self) { Text(String($0)).tag($0) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(String(filterStore.filters.jaar)).monospacedDigit()
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .font(AppFont.body(16, .medium))
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.secondary.opacity(0.2)))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel(Lf("Jaar: %@", String(filterStore.filters.jaar)))
        }
        .foregroundStyle(.primary)
    }

    private func rij(_ cat: StatCategorie) -> some View {
        let cijfers = (overzicht?.kerncijfers ?? []).filter { k in
            guard let d = k.doel?.lowercased() else { return false }
            return cat.aliassen.contains(d) && (k.status == .ok || k.status == .nul)
        }.prefix(2)
        return HStack(spacing: 14) {
            StatCategorieIcoon(categorie: cat)
            VStack(alignment: .leading, spacing: 3) {
                Text(cat.titel).font(AppFont.heading(17, relativeTo: .headline))
                Text(cat.omschrijving).font(AppFont.body(14, .light, relativeTo: .subheadline)).foregroundStyle(.secondary).lineLimit(2)
                if !cijfers.isEmpty {
                    Text(cijfers.map { "\($0.label): \(StatFormat.waarde($0.waarde ?? 0, eenheid: $0.eenheid))" }.joined(separator: " · "))
                        .font(AppFont.body(12, .semibold, relativeTo: .caption)).foregroundStyle(cat.kleur.color).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func laadOverzicht(force: Bool = false) async {
        guard bronnen.geladen else { return }
        overzicht = try? await StatBlockCache.shared.block(StatCategorie.alle.pad, query: filterStore.filters.query(tab: nil), force: force)
    }
}

// MARK: - Category page

struct StatCategorieView: View {
    let categorie: StatCategorie
    var openCategorie: (StatCategorie) -> Void

    @Environment(MeldingStore.self) private var store
    @State private var bronnen = StatBronnenStore.shared
    @State private var filterStore = StatFilterStore.shared
    @State private var legacy = StatistiekStore.shared
    /// nil until the page knows its tabs: then the server's standard tab.
    @State private var gekozenTab: String?
    private var tab: String { gekozenTab ?? bronnen.standaardTab(categorie) ?? "overzicht" }
    @State private var block: StatBlock?
    @State private var fout: String?
    @State private var laden = false
    @State private var toonFilters = false

    private var tabs: [(id: String, label: String)] {
        categorie == .alle ? [(id: "overzicht", label: L("Overzicht"))] : bronnen.tabs(categorie)
    }

    private var apiTab: Bool { categorie == .alle ? bronnen.geladen : bronnen.apiTab(categorie, tab) }

    private var ondersteuning: StatOndersteuning {
        var t = bronnen.filters(categorie)
        t.formUnion((block?.filters ?? []).filter { !$0.hasPrefix("categorie:") })
        if categorie == .locaties { t = t.filter { $0.hasPrefix("geo:") } }
        return StatOndersteuning(t)
    }

    private var laadSleutel: String {
        "\(categorie.rawValue)|\(tab)|\(apiTab)|\((try? JSONEncoder().encode(filterStore.filters)).map { $0.base64EncodedString() } ?? "")"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if tabs.count > 1 { tabBalk }
                ForEach(bronnen.opmerkingen(categorie), id: \.self) { o in
                    Label(o, systemImage: "info.circle")
                        .font(AppFont.body(13)).foregroundStyle(.secondary)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if apiTab, !ondersteuning.isLeeg { filterRegel }
                inhoud
            }
            .padding()
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .background(Color.groupedBackground)
        .navigationTitle(categorie.titel)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if apiTab, !ondersteuning.isLeeg {
                ToolbarItem(placement: .primaryAction) {
                    Button { toonFilters = true } label: { Label(L("Filters"), systemImage: "slider.horizontal.3") }
                }
            }
        }
        .sheet(isPresented: $toonFilters) {
            StatFilterSheet(ondersteuning: ondersteuning, categorieOpties: block?.verdelingen.first?.items ?? [])
        }
        .task(id: laadSleutel) { await laad() }
        .onAppear(perform: kiesGeldigeTab)
        .onChange(of: tabs.map(\.id)) { _, _ in kiesGeldigeTab() }
        .refreshable {
            if categorie == .p2000 || categorie == .helikopters {
                await legacy.laad(force: true)
                await store.refresh()
                await WaarschuwingStore.shared.refresh()
            }
            await laad(force: true)
        }
    }

    // MARK: Tabs and filters

    /// The chosen tab is not (or no longer) offered: the first one that is.
    private func kiesGeldigeTab() {
        if let g = gekozenTab, !tabs.contains(where: { StatTabLabel.normaal($0.id) == StatTabLabel.normaal(g) }) { gekozenTab = nil }
    }

    private var tabBalk: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tabs, id: \.id) { t in
                    let aan = StatTabLabel.normaal(t.id) == StatTabLabel.normaal(tab)
                    Button { withAnimation(.snappy) { gekozenTab = t.id } } label: {
                        Text(t.label).font(AppFont.body(14, .semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .foregroundStyle(aan ? Color.white : Color.primary)
                            .background(aan ? categorie.kleur.color : Color.detailCard, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(aan ? .isSelected : [])
                }
            }
        }
    }

    /// "Apeldoorn · 2026 · vergeleken met vorig jaar" – tap for the filters.
    private var filterRegel: some View {
        let f = filterStore.filters
        var delen = [f.geo.naam]
        if categorie != .locaties {
            switch f.periode {
            case "maand": delen.append("\(Calendar.current.monthSymbols[max(0, min(11, f.maand - 1))]) \(f.jaar)")
            case "week", "dag", "aangepast":
                if let v = f.van { delen.append([v, f.tot].compactMap { $0 }.map(StatFormat.datum).joined(separator: " – ")) }
            default: delen.append(String(f.jaar))
            }
            if let c = f.categorieLabel ?? f.categorie { delen.append(c) }
            switch f.vergelijk {
            case .vorige: delen.append(L("vergeleken met de vorige periode"))
            case .vorigjaar: delen.append(L("vergeleken met vorig jaar"))
            case .geen: break
            }
            if !f.vergelijkGeo.isEmpty { delen.append(Lf("vergeleken met %@", f.vergelijkGeo.map(\.naam).joined(separator: ", "))) }
        }
        return Button { toonFilters = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                Text(delen.joined(separator: " · ")).lineLimit(2).multilineTextAlignment(.leading)
            }
            .font(AppFont.body(13, .medium))
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: Content

    @ViewBuilder private var inhoud: some View {
        let isOverzicht = StatTabLabel.normaal(tab) == "overzicht"
        if apiTab { apiInhoud }
        if isOverzicht && categorie == .p2000 {
            // The P2000 figures of before 2.1.1: today vs. yesterday, the warnings and the last 28 days.
            if apiTab { Text(L("Vandaag en gisteren")).font(AppFont.heading(24)).padding(.top, 8) }
            P2000VandaagSectie()
            Laatste28DagenSectie(metHelis: false)
        }
        if isOverzicht && categorie == .helikopters, let h = legacy.stat?.helikopters, (h.inzetten ?? 0) > 0 || !h.perToestel.isEmpty {
            Text(Lf("Traumahelikopters, laatste %lld dagen", legacy.stat?.dagen ?? 28)).font(AppFont.heading(22)).padding(.top, 8)
            TraumaheliStatKaart(helis: h)
            Text(L("Inzetten van traumahelikopters volgens P2000 in het werkgebied.")).font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var apiInhoud: some View {
        if let block {
            StatBlockView(block: block, categorie: categorie) { openCategorie($0) }
            if !block.beschikbaar, vraagtGemeente {
                // Districts and the district map need a municipality (the server says why above).
                Button { filterStore.filters.geo = .werkgebied } label: {
                    Label(Lf("Toon voor %@", StatRegio.werkgebied.naam), systemImage: "mappin.and.ellipse")
                        .font(AppFont.body(15, .semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .tint(categorie.kleur.color)
            }
        } else if let fout {
            VStack(spacing: 10) {
                NietBeschikbaar(reden: Lf("De cijfers konden niet worden geladen (%@).", fout), symbool: "wifi.exclamationmark")
                Button(L("Opnieuw proberen")) { Task { await laad(force: true) } }
            }
        } else if laden {
            ProgressView().frame(maxWidth: .infinity, minHeight: 160)
        }
    }

    /// Tab Wijken en buurten or Kaart while a region or the country is chosen.
    private var vraagtGemeente: Bool {
        let t = StatTabLabel.normaal(tab)
        let niveau = filterStore.filters.geo.niveau
        return (t == "wijken" || t == "kaart") && !["gemeente", "wijk", "buurt"].contains(niveau)
    }

    private func laad(force: Bool = false) async {
        guard apiTab else { block = nil; return }
        laden = true
        defer { laden = false }
        let serverTab = bronnen.serverTab(categorie, tab)
        let pad = categorie.pad
        var query: [String: String]
        switch categorie {
        case .locaties:
            query = [:]
            if let code = filterStore.filters.geo.code { query["geo"] = code }
            let t = StatTabLabel.normaal(tab)
            if t != "overzicht" && t != "kaart" { query["type"] = t }
        case .alle:
            query = filterStore.filters.query(tab: nil)
        default:
            query = filterStore.filters.query(tab: serverTab)
        }
        do {
            var b = try await StatBlockCache.shared.block(pad, query: query, force: force)
            // Police map: the neighbourhood figures of the statistics; the separate crime map only when the server has it.
            if categorie == .politie, StatTabLabel.normaal(tab) == "kaart", b.kaart?.features.isEmpty ?? true,
               let kaart = try? await StatBlockCache.shared.block("v1/police/crime-map", query: query, force: force),
               kaart.beschikbaar, !(kaart.kaart?.features.isEmpty ?? true) {
                b = kaart
            }
            block = b
            fout = nil
        } catch is CancellationError {
        } catch {
            if (error as? URLError)?.code == .cancelled { return }
            block = nil
            fout = error.localizedDescription
        }
    }
}
