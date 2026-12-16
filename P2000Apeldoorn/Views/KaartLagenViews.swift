import SwiftUI
import MapKit

// MARK: - Kaartlagen (2.1.1)

/// "Kaartlagen": groups with a coloured tile per layer, "Aan/Uit ›" and a screen of its own per layer.
/// Everything is kept in the settings and synced between devices.
struct KaartLagenView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var natuurbrand = NatuurbrandStore.shared
    @State private var bliksem = BliksemStore.shared

    var body: some View {
        NavigationStack {
            Form {
                Section(L("Meldingen en alerts")) {
                    rij(titel: KaartLaag.p2000.titel, sub: nil, tegel: TegelAfbeelding(naam: "tegel_p2000"), waarde: aanUit(.p2000)) {
                        EenLaagView(laag: .p2000, uitleg: L("Meldingen van brandweer, ambulance, politie en de traumahelikopter, met je filters."))
                    }
                    rij(titel: L("Waarschuwingen"), sub: "NL-Alert · Burgernet · AMBER · VNOG", tegel: LaagTegel(kleur: KaartLaag.nlalert.tegelKleur, symbool: "exclamationmark.triangle.fill"),
                        waarde: telling(KaartLaag.waarschuwingen)) { WaarschuwingenLagenView() }
                }
                Section(L("Verkeer")) {
                    rij(titel: KaartLaag.helikopters.titel, sub: nil, tegel: LuchtTegel(), waarde: aanUit(.helikopters)) { LuchtvaartLaagView() }
                    rij(titel: L("Wegen"), sub: settings.laag(.verkeer) ? (settings.laagHeelNL(.verkeer) ? L("Heel Nederland") : L("Mijn regio")) : nil,
                        tegel: WegIcoon(naam: "verkeer_ongeval", size: 30), waarde: aanUit(.verkeer)) { WegenLaagView() }
                    rij(titel: L("Flitsers"), sub: nil, tegel: WegIcoon(naam: "verkeer_flitser", size: 30), waarde: aanUit(.flitsers)) {
                        EenLaagView(laag: .flitsers, uitleg: L("Vaste flitsers en trajectcontroles uit OpenStreetMap. Mobiele controles staan in geen enkele open bron."))
                    }
                }
                Section(L("Grenzen en informatie")) {
                    rij(titel: KaartLaag.regios.titel, sub: nil, tegel: TegelAfbeelding(naam: "tegel_veiligheidsregios"), waarde: aanUit(.regios)) {
                        VeiligheidsregiosLaagView()
                    }
                    rij(.werkgebied) { EenLaagView(laag: .werkgebied, uitleg: L("De grens van de gemeente Apeldoorn en Teuge, het werkgebied van A-Alerts.")) }
                    rij(titel: L("Posten"), sub: L("Brandweer · ambulance · politie · KNRM"), tegel: LaagTegel(kleur: KaartLaag.kazernes.tegelKleur, symbool: "house.fill"),
                        waarde: telling(KaartLaag.posten)) { PostenLaagView() }
                    if natuurbrand.beschikbaar || settings.laag(.natuurbrand) {
                        rij(.natuurbrand) { NatuurbrandLaagView() }
                    }
                    rij(.ziekenhuizen) { EenLaagView(laag: .ziekenhuizen, uitleg: L("Ziekenhuizen met een spoedeisende hulp, een helipad of een traumacentrum. Tik op een ziekenhuis om te zien welke helikopter er waarschijnlijk heen vliegt.")) }
                }
                Section(L("Weer")) {
                    rij(titel: L("KNMI-weer"), sub: settings.laagSchakelaar(.knmi) ? (settings.laagHeelNL(.knmi) ? L("Heel Nederland") : L("Mijn regio")) : nil,
                        tegel: LaagTegel(kleur: KaartLaag.knmi.tegelKleur, symbool: "cloud.sun.fill"), waarde: settings.laagSchakelaar(.knmi) ? L("Aan") : L("Uit")) { KnmiLaagView() }
                    rij(titel: L("Neerslagradar"), sub: nil, tegel: LaagTegel(kleur: KaartLaag.buienradar.tegelKleur, symbool: "cloud.rain.fill"), waarde: aanUit(.buienradar)) { RadarLaagView() }
                    if bliksem.beschikbaar || settings.laag(.bliksem) {
                        rij(.bliksem) { BliksemLaagView() }
                    }
                    rij(.stookwijzer) { StookwijzerLaagView() }
                }
                Section {
                    NavigationLink {
                        KaartWeergaveView()
                    } label: {
                        Label(L("Kaart en helikopters"), systemImage: "slider.horizontal.3")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(L("Kaartlagen"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("Klaar")) { dismiss() } }
            }
            .task { await natuurbrand.laad() }
            .task { await bliksem.laad() }
        }
    }

    private func aanUit(_ l: KaartLaag) -> String { settings.laag(l) ? L("Aan") : L("Uit") }
    /// "4 aan", "Uit".
    private func telling(_ lagen: [KaartLaag]) -> String {
        let n = lagen.filter { settings.laag($0) }.count
        return n == 0 ? L("Uit") : Lf("%lld aan", n)
    }

    private func rij<Doel: View>(_ l: KaartLaag, @ViewBuilder doel: @escaping () -> Doel) -> some View {
        rij(titel: l.titel, sub: nil, tegel: LaagTegelVoor(laag: l), waarde: aanUit(l), doel: doel)
    }

    private func rij<Tegel: View, Doel: View>(titel: String, sub: String?, tegel: Tegel, waarde: String, @ViewBuilder doel: @escaping () -> Doel) -> some View {
        NavigationLink {
            doel()
        } label: {
            HStack(spacing: 12) {
                tegel.frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(titel).foregroundStyle(.primary)
                    if let sub { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 8)
                Text(waarde).foregroundStyle(.secondary)
            }
        }
    }
}

/// Coloured tile with a white SF Symbol.
struct LaagTegel: View {
    let kleur: Color
    let symbool: String
    var size: CGFloat = 30
    var body: some View {
        Image(systemName: symbool)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(kleur, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Luchtvaart: the Lifeliner drawing on a light tile (#eef3f8).
struct LuchtTegel: View {
    var size: CGFloat = 30
    var body: some View {
        Image("heli_lifeliner_ec135").resizable().scaledToFit().padding(size * 0.08)
            .frame(width: size, height: size)
            .background(Color(hex: 0xEEF3F8), in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A ready-made tile from the asset catalog (P2000 shield, safety regions).
struct TegelAfbeelding: View {
    let naam: String
    var size: CGFloat = 30
    var body: some View {
        Image(naam).resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// A layer with only a switch and an explanation (P2000, Flitsers, Grens werkgebied, Ziekenhuizen).
struct EenLaagView: View {
    @Environment(AppSettings.self) private var settings
    let laag: KaartLaag
    let uitleg: String

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { settings.laag(laag) }, set: { settings.setLaag(laag, $0) })) {
                    Label { Text(laag.titel) } icon: { LaagTegelVoor(laag: laag, size: 28) }
                }
            } footer: {
                Text(uitleg)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(laag.titel)
    }
}

/// Kaartlagen › Waarschuwingen: NL-Alert, Burgernet, AMBER and Vermist Kind, VNOG.
struct WaarschuwingenLagenView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Form {
            Section {
                ForEach(KaartLaag.waarschuwingen) { l in
                    Toggle(isOn: Binding(get: { settings.laag(l) }, set: { settings.setLaag(l, $0) })) {
                        Label { Text(l.titel) } icon: { BronIcoon(bron: bron(l), size: 28) }
                    }
                }
            } footer: {
                Text(L("Gebieden en plekken van waarschuwingen op de kaart. Welke waarschuwingen je als pushmelding krijgt, kies je bij Instellingen › Waarschuwingen."))
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Waarschuwingen"))
    }

    private func bron(_ l: KaartLaag) -> Waarschuwing.Bron {
        switch l {
        case .burgernet: return .burgernet
        case .kind: return .amber
        case .vnog: return .vnog
        default: return .nlalert
        }
    }
}

/// Kaartlagen › Luchtvaart: switch, route trail and the kinds of aircraft with their drawings.
struct LuchtvaartLaagView: View {
    @Environment(AppSettings.self) private var settings
    @State private var helis = HeliStore.shared

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(L("Toon luchtvaart"), isOn: Binding(get: { settings.laag(.helikopters) }, set: { settings.setLaag(.helikopters, $0) }))
                Picker(L("Routespoor"), selection: $settings.spoorStandaard) {
                    ForEach(SpoorBereik.allCases) { Text($0.label).tag($0.rawValue) }
                }
            } footer: {
                Text(L("Helikopters en vliegtuigen boven Nederland, live op de kaart."))
            }
            Section {
                NavigationLink {
                    LuchtKeuzeView()
                } label: {
                    LabeledContent {
                        Text("\(settings.luchtSoorten.count)")
                    } label: {
                        Label(L("Wat wil je zien?"), systemImage: "checklist")
                    }
                }
            } footer: {
                Text(L("Kies welke helikopters en vliegtuigen je ziet: Lifeliner, Zulu, buitenlandse traumaheli's, Defensie, Kustwacht, Marechaussee en het regeringsvliegtuig."))
            }
            if settings.laag(.helikopters) {
                Section {
                    if helis.items.isEmpty {
                        Text(helis.failed ? L("Helikopterposities zijn nu niet beschikbaar.") : L("Er is nu geen trauma- of politiehelikopter in de lucht."))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(helis.items) { h in
                        HStack {
                            Image(systemName: "airplane").foregroundStyle(h.color)
                            Text(h.naam)
                            Spacer()
                            Text(h.hoogteTekst).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text(L("Nu in de lucht"))
                } footer: {
                    Text(L("Helikopterposities komen van open ADS-B-bronnen (adsb.lol, adsb.fi, OpenSky Network). Een helikopter die laag vliegt of op de grond staat, is soms niet te zien."))
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Luchtvaart"))
    }
}

/// "Mijn regio / Heel Nederland" for Wegen and KNMI-weer (the public choice, for everyone).
private struct GebiedKeuze: View {
    @Environment(AppSettings.self) private var settings
    let laag: KaartLaag
    var body: some View {
        Picker(selection: Binding(get: { settings.laagHeelNL(laag) }, set: { settings.setLaagHeelNL(laag, $0) })) {
            Text(L("Mijn regio")).tag(false)
            Text(L("Heel Nederland")).tag(true)
        } label: {
            EmptyView()
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel(Lf("%@: gebied", laag.titel))
    }
}

/// Kaartlagen › Wegen: switch, area, a switch per kind with its round icon, and the motorway view.
struct WegenLaagView: View {
    @Environment(AppSettings.self) private var settings

    private static let soorten: [(VerkeerItem.Soort, String, String)] = [
        (.ongeval, "Ongevallen", "Ongevallen op de weg"),
        (.pech, "Pech en obstakels", "Pech en voorwerpen op de weg"),
        (.afsluiting, "Afsluitingen", "Afgesloten wegen en rijstroken"),
        (.file, "Files", "Langzaam en stilstaand verkeer"),
        (.werk, "Werkzaamheden", "Wegwerkzaamheden, als gestreepte lijn"),
        (.omleiding, "Omleidingen", "Omleidingsroutes"),
    ]

    var body: some View {
        Form {
            Section {
                Toggle(L("Toon wegen"), isOn: Binding(get: { settings.laag(.verkeer) }, set: { settings.setLaag(.verkeer, $0) }))
            }
            Section(L("Gebied")) {
                GebiedKeuze(laag: .verkeer)
            }
            Section(L("Tonen")) {
                ForEach(Self.soorten, id: \.0) { soort, titel, sub in
                    Toggle(isOn: Binding(get: { settings.wegSoortAan(soort) }, set: { settings.setWegSoort(soort, $0) })) {
                        HStack(spacing: 12) {
                            VerkeerIcon(soort: soort, size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(L(titel))
                                Text(L(sub)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Section {
                Toggle(isOn: Binding(get: { settings.wegBeeldAan(.matrix) }, set: { settings.setWegBeeld(.matrix, $0) })) {
                    HStack(spacing: 12) { WegIcoon(naam: "verkeer_matrix", size: 30); Text(L("Matrixborden en tekst")) }
                }
                Toggle(isOn: Binding(get: { settings.wegBeeldAan(.hectometer) }, set: { settings.setWegBeeld(.hectometer, $0) })) {
                    HStack(spacing: 12) { WegIcoon(naam: "verkeer_hectometer", size: 30); Text(L("Hectometerpalen")) }
                }
            } header: {
                Text(L("Snelwegbeeld"))
            } footer: {
                Text(L("Elke minuut bijgewerkt. Tik op een melding voor de details. Bron: NDW."))
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Wegen"))
    }
}

/// Kaartlagen › Posten: all posts, or per kind.
struct PostenLaagView: View {
    @Environment(AppSettings.self) private var settings
    @State private var posten = PostenStore.shared

    private var soorten: [Post.Soort] { [.brandweer, .ambulance, .politie, .knrm, .helikopter, .bruggen].filter { posten.heeft($0) } }

    var body: some View {
        Form {
            Section {
                Toggle(L("Alle posten"), isOn: Binding(
                    get: { soorten.allSatisfy { settings.laag($0.laag) } },
                    set: { aan in for s in soorten { settings.setLaag(s.laag, aan) } }))
            }
            Section {
                ForEach(soorten, id: \.self) { s in
                    Toggle(isOn: Binding(get: { settings.laag(s.laag) }, set: { settings.setLaag(s.laag, $0) })) {
                        HStack(spacing: 12) {
                            PostIcon(soort: s, size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.laag.titel)
                                if s == .bruggen { Text(L("Beweegbare bruggen, open of dicht")).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
            } header: {
                Text(L("Kies posten"))
            } footer: {
                Text(L("De posten staan op de kaart als je ver genoeg inzoomt; helikopterbases altijd. Tik op een post voor de cijfers, de laatste inzetten, de voertuigen en de capcodes. Bron: OpenStreetMap; bruggen open of dicht: NDW."))
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Posten"))
        .task { await posten.laad() }
    }
}

/// Kaartlagen › Natuurbrandrisico: switch, the phase now, the phases with their badges.
struct NatuurbrandLaagView: View {
    @Environment(AppSettings.self) private var settings
    @State private var store = NatuurbrandStore.shared

    private var nu: String? {
        guard let r = store.regio(AppSettings.eigenVeiligheidsregio) else { return nil }
        return Lf("Nu: %@ fase %lld", r.naam ?? L("Noord- en Oost-Gelderland"), r.fase)
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { settings.laag(.natuurbrand) }, set: { settings.setLaag(.natuurbrand, $0) })) {
                    Label { Text(L("Natuurbrandrisico")) } icon: { LaagTegel(kleur: KaartLaag.natuurbrand.tegelKleur, symbool: "flame.fill", size: 28) }
                }
            } footer: {
                if let nu { Text(nu) } else if !store.beschikbaar { Text(L("Het natuurbrandrisico is nu niet beschikbaar.")) }
            }
            Section(L("De fases")) {
                ForEach(1...3, id: \.self) { f in
                    HStack(alignment: .top, spacing: 12) {
                        FaseBadge(fase: f)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(NatuurbrandInfo.titel(f)).font(.body.weight(.semibold))
                            Text(NatuurbrandInfo.uitleg(f)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            Section {
            } footer: {
                Text(L("Elke veiligheidsregio krijgt een label met de fase; regio's in fase 2 en 3 worden ingekleurd. Tik op een label voor wat je kunt doen. Elk uur bijgewerkt. Bron: brandweer."))
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Natuurbrandrisico"))
        .task { await store.laad() }
    }
}

/// Kaartlagen › Bliksem: switch, the time span, the legend, explanation and source.
struct BliksemLaagView: View {
    @Environment(AppSettings.self) private var settings
    @State private var store = BliksemStore.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { settings.laag(.bliksem) }, set: { settings.setLaag(.bliksem, $0) })) {
                    Label { Text(L("Bliksem")) } icon: { LaagTegel(kleur: KaartLaag.bliksem.tegelKleur, symbool: "bolt.fill", size: 28) }
                }
            } footer: {
                if let van = store.info?.van, let tot = store.info?.tot {
                    Text(Lf("Ontladingen van %@ tot %@", Fmt.time(van), Fmt.time(tot)))
                } else if !store.beschikbaar {
                    Text(L("Bliksem is nu niet beschikbaar."))
                }
            }
            Section {
                BliksemLegenda().padding(.vertical, 4)
            } header: {
                Text(L("Hoe oud de ontladingen zijn"))
            } footer: {
                Text(L("Vlakjes van ongeveer 2 bij 2 km waar de satelliet in 5 minuten minstens één ontlading zag. Rood is het nieuwst, geel ouder: zo zie je welke kant de bui op trekt. Loopt ongeveer 10 minuten achter."))
            }
            Section(L("Bron")) {
                Link(destination: URL(string: "https://www.eumetsat.int")!) {
                    Label(L("EUMETSAT (satelliet)"), systemImage: "arrow.up.right")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Bliksem"))
        .task { await store.laad(force: true) }
    }
}

/// Kaartlagen › Neerslagradar: switch, time of the image, legend, explanation and source.
struct RadarLaagView: View {
    @Environment(AppSettings.self) private var settings
    @State private var radar = RadarStore.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { settings.laag(.buienradar) }, set: { settings.setLaag(.buienradar, $0) })) {
                    Label { Text(L("Neerslagradar")) } icon: { LaagTegel(kleur: KaartLaag.buienradar.tegelKleur, symbool: "cloud.rain.fill", size: 28) }
                }
            } footer: {
                if radar.info?.beschikbaar == false {
                    Text(L("De neerslagradar is nu niet beschikbaar."))
                } else if let t = radar.info?.tijd {
                    Text(Lf("Radarbeeld van %@", Fmt.time(t)))
                }
            }
            Section {
                RadarLegenda().padding(.vertical, 4)
            } header: {
                Text(L("Neerslag per uur"))
            } footer: {
                Text(L("Radarbeeld van het KNMI, elke 5 minuten bijgewerkt. Met de tijdbalk onder de kaart speel je het afgelopen uur af en de verwachting voor het komende uur. Zet ook Bliksem aan om te zien in welke buien het onweert."))
            }
            Section(L("Bron")) {
                Link(destination: URL(string: "https://www.knmi.nl/nederland-nu/weer/actueel-weer/neerslagradar")!) {
                    Label(L("KNMI neerslagradar"), systemImage: "arrow.up.right")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Neerslagradar"))
        .task { await radar.vernieuw() }
    }
}

/// Kaartlagen › KNMI-weer: switch, area and the number of warnings per code now and expected.
struct KnmiLaagView: View {
    @Environment(AppSettings.self) private var settings
    @State private var waarschuwingen = WaarschuwingStore.shared
    @State private var weerNL = WeerNLStore.shared

    private func aantal(_ niveau: String) -> Int {
        if settings.laagHeelNL(.knmi) { return weerNL.gebieden.filter { $0.niveau == niveau }.count }
        return waarschuwingen.items.filter { $0.bron == .knmi && !$0.isBeeindigd && $0.niveau == niveau }.count
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { settings.laagSchakelaar(.knmi) }, set: { settings.setLaagSchakelaar(.knmi, $0) })) {
                    Label { Text(L("KNMI-weerwaarschuwingen")) } icon: { LaagTegel(kleur: KaartLaag.knmi.tegelKleur, symbool: "cloud.sun.fill", size: 28) }
                }
            } footer: {
                Text(L("Gebieden met een weerwaarschuwing in de kleur van de code. Wat nog moet ingaan staat lichter en gestippeld. Bron: KNMI."))
            }
            Section(L("Gebied")) {
                GebiedKeuze(laag: .knmi)
            }
            Section(L("Nu en verwacht")) {
                ForEach([("yellow", L("Code geel")), ("orange", L("Code oranje")), ("red", L("Code rood"))], id: \.0) { code, titel in
                    HStack {
                        Circle().fill(Waarschuwing.codeColor(code)).frame(width: 10, height: 10)
                        Text(titel)
                        Spacer()
                        Text("\(aantal(code))").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("KNMI-weer"))
        .task(id: settings.laagHeelNL(.knmi)) {
            if settings.laagHeelNL(.knmi) { await weerNL.vernieuw() } else { await waarschuwingen.refresh() }
        }
    }
}

/// Kaartlagen › Veiligheidsregio's: switch, all regions or separate ones, with the own region marked.
struct VeiligheidsregiosLaagView: View {
    @Environment(AppSettings.self) private var settings
    @State private var store = VeiligheidsregioStore.shared

    var body: some View {
        Form {
            Section {
                Toggle(L("Toon veiligheidsregio's"), isOn: Binding(get: { settings.laag(.regios) }, set: { settings.setLaag(.regios, $0) }))
                Toggle(L("Alle regio's"), isOn: Binding(
                    get: { settings.verborgenRegios.isEmpty },
                    set: { aan in settings.verborgenRegios = aan ? [] : Set(store.regios.map { String($0.nr) }) }))
            } footer: {
                Text(L("Bekijk de grenzen van veiligheidsregio's"))
            }
            Section(L("Kies regio's")) {
                if store.regios.isEmpty {
                    ProgressView().frame(maxWidth: .infinity)
                }
                ForEach(store.regios) { r in
                    let aan = settings.regioZichtbaar(r.nr)
                    Button {
                        if aan { settings.verborgenRegios.insert(String(r.nr)) } else { settings.verborgenRegios.remove(String(r.nr)) }
                    } label: {
                        HStack(spacing: 12) {
                            Circle().fill(r.kleur).frame(width: 12, height: 12)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.naam).foregroundStyle(.primary)
                                Text(r.nr == AppSettings.eigenVeiligheidsregio ? Lf("Veiligheidsregio %lld · jouw regio", r.nr) : Lf("Veiligheidsregio %lld", r.nr))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if aan { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.red) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(aan ? .isSelected : [])
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Veiligheidsregio's"))
        .task { await store.laad() }
    }
}

// MARK: - On the map

/// Card for a KNRM station, a bridge or a post without figures.
struct PostKaart: View {
    let post: Post
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            PostIcon(soort: post.soort, size: 40, open: post.open)
            VStack(alignment: .leading, spacing: 2) {
                Text(post.naam).font(AppFont.heading(20))
                Text([post.soortLabel, post.plaats].compactMap { $0 }.joined(separator: " · "))
                    .font(AppFont.body(12, .regular, relativeTo: .caption)).foregroundStyle(.secondary)
                if post.soort == .bruggen {
                    Text(post.brugStatus ?? L("Open of dicht is niet bekend"))
                        .font(AppFont.body(14, .semibold)).foregroundStyle(post.open == true ? Color(hex: 0xE03B3B) : .primary)
                }
            }
            Spacer()
            Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary) }
                .buttonStyle(.plain).accessibilityLabel(L("Sluit"))
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }
}

/// Time bar under the map (rain radar and lightning): play button, slider, the time and "Live" on the right.
/// Rain radar: the last hour and the forecast for the next hour (frames from the server). Lightning only: the last
/// half hour in steps of 5 minutes (the squares up to that moment).
struct RadarTijdbalk: View {
    let radarAan: Bool
    let bliksemAan: Bool
    @State private var radar = RadarStore.shared
    @State private var bliksem = BliksemStore.shared
    @State private var speelt = false

    private var metRadar: Bool { radarAan && radar.frames.count > 1 }
    private var frames: [RadarFrame] { radar.frames }
    /// Number of steps and the step that is shown now.
    private var aantal: Int { metRadar ? frames.count : 7 }
    private var liveStap: Int { metRadar ? (radar.liveIndex ?? max(0, frames.count - 1)) : 6 }
    private var stap: Int {
        if metRadar { return radar.gekozen ?? liveStap }
        return bliksem.tot.map { 6 - $0 / 5 } ?? 6
    }
    private var isLive: Bool { metRadar ? radar.gekozen == nil : bliksem.tot == nil }

    private var tijd: Date? {
        if metRadar { return frames.indices.contains(stap) ? frames[stap].at : radar.info?.tijd }
        guard let tot = bliksem.info?.tot else { return nil }
        return tot.addingTimeInterval(-Double((6 - stap) * 5) * 60)
    }
    private var isVerwachting: Bool { metRadar && frames.indices.contains(stap) && frames[stap].verwachting }
    /// "+40 min" for the forecast, "-15 min" for the past; tap to go back to live.
    private var verschilTekst: String {
        let liveTijd: Date? = metRadar ? (frames.indices.contains(liveStap) ? frames[liveStap].at : nil) : bliksem.info?.tot
        guard let t = tijd, let l = liveTijd else { return L("Live") }
        let min = Int((t.timeIntervalSince(l) / 60).rounded())
        return min > 0 ? Lf("+%lld min", min) : Lf("%lld min", min)
    }

    private func kies(_ i: Int) async {
        if metRadar {
            await radar.kies(i == liveStap ? nil : i)
        } else {
            bliksem.tot = i >= 6 ? nil : (6 - i) * 5
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                speelt.toggle()
            } label: {
                Image(systemName: speelt ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.red).frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(speelt ? L("Pauzeer") : L("Afspelen"))
            Slider(value: Binding(get: { Double(stap) }, set: { v in
                speelt = false
                Task { await kies(Int(v.rounded())) }
            }), in: 0...Double(max(1, aantal - 1)), step: 1)
            .tint(isVerwachting ? .orange : Theme.red)
            .accessibilityLabel(L("Tijd"))
            VStack(alignment: .trailing, spacing: 0) {
                if let tijd { Text(Fmt.time(tijd)).font(AppFont.body(15, .semibold)).monospacedDigit() }
                Button {
                    speelt = false
                    Task { await kies(liveStap) }
                } label: {
                    Text(isLive ? L("Live") : verschilTekst)
                        .font(AppFont.body(12, .semibold))
                        .foregroundStyle(isLive ? Color.secondary : (isVerwachting ? Color.orange : Theme.red))
                }
                .buttonStyle(.plain)
            }
            .frame(minWidth: 70, alignment: .trailing)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .frame(maxWidth: 560)
        .task(id: speelt) {
            guard speelt, aantal > 1 else { return }
            var i = (stap + 1) % aantal
            while speelt, !Task.isCancelled {
                await kies(i)
                try? await Task.sleep(for: .milliseconds(650))
                i = (i + 1) % aantal
            }
        }
    }
}

// MARK: - Filter kaart and Kaartopties (2.1.1)

/// "Filter kaart": period, services and priority, only for the map.
struct KaartFilterVel: View {
    @Binding var periode: KaartPeriode
    @Binding var diensten: Set<Dienst>
    @Binding var sub: Set<String>
    @Binding var prio: KaartPrioriteit
    let aantal: Int
    @Environment(\.dismiss) private var dismiss

    private let kolommen = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
    private let periodeKolommen = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        Text("\(aantal)").font(AppFont.heading(44)).foregroundStyle(Theme.red).monospacedDigit()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("meldingen op de kaart")).font(AppFont.body(17, .semibold))
                            Text(periode.lang).font(AppFont.body(13)).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(16)
                    .background(Color.detailCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    Label(L("Periode"), systemImage: "clock").font(AppFont.body(14, .semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: periodeKolommen, spacing: 8) {
                        ForEach(KaartPeriode.allCases) { p in
                            Button { periode = p } label: {
                                Text(p.label).font(AppFont.body(14, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                                    .foregroundStyle(periode == p ? Color.white : Color.primary)
                                    .background(periode == p ? Theme.red : Color.detailCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(periode == p ? .isSelected : [])
                        }
                    }

                    Text(L("Diensten")).font(AppFont.body(14, .semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: kolommen, spacing: 10) {
                        ForEach(Dienst.selectable) { d in
                            dienstKaart(d.label, kleur: d.color, aan: diensten.contains(d)) { DienstMarker(dienst: d, size: 30) } actie: {
                                if diensten.contains(d) { diensten.remove(d) } else { diensten.insert(d) }
                            }
                        }
                        dienstKaart("KNRM", kleur: Color(hex: 0xFF6600), aan: sub.contains("knrm")) { DienstMarker(dienst: .onbekend, subdienst: "knrm", size: 30) } actie: {
                            if sub.contains("knrm") { sub.remove("knrm") } else { sub.insert("knrm") }
                        }
                        dienstKaart(L("Bruggen"), kleur: Color(hex: 0x3E9E78), aan: sub.contains("brug")) { DienstMarker(dienst: .onbekend, subdienst: "brug", size: 30) } actie: {
                            if sub.contains("brug") { sub.remove("brug") } else { sub.insert("brug") }
                        }
                    }

                    Text(L("Prioriteit")).font(AppFont.body(14, .semibold)).foregroundStyle(.secondary)
                    Picker(L("Prioriteit"), selection: $prio) {
                        ForEach(KaartPrioriteit.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Text(L("Werkt alleen op de kaart. Je vaste filters stel je in bij Instellingen › Filteren."))
                        .font(AppFont.body(12)).foregroundStyle(.secondary)
                }
                .padding()
            }
            .background(Color.groupedBackground)
            .navigationTitle(L("Filter kaart"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Herstel")) {
                        periode = .uur6; diensten = Set(Dienst.selectable); sub = ["knrm", "brug"]; prio = .alles
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button(L("Klaar")) { dismiss() } }
            }
        }
    }

    private func dienstKaart<I: View>(_ titel: String, kleur: Color, aan: Bool, @ViewBuilder icoon: () -> I, actie: @escaping () -> Void) -> some View {
        Button(action: actie) {
            HStack(spacing: 10) {
                icoon()
                Text(titel).font(AppFont.body(16, .semibold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Image(systemName: aan ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20)).foregroundStyle(aan ? kleur : Color.secondary.opacity(0.5))
            }
            .padding(12)
            .background(kleur.opacity(aan ? 0.14 : 0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(kleur.opacity(aan ? 0.6 : 0.15), lineWidth: 1))
            .opacity(aan ? 1 : 0.7)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(titel)
        .accessibilityAddTraits(aan ? .isSelected : [])
    }
}

/// "Kaartopties" (long press on the layers button): map type, view, back to my region, Kaartlagen.
struct KaartOptiesVel: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    let terug: () -> Void
    let lagen: () -> Void

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section(L("Kaarttype")) {
                    Picker(L("Kaarttype"), selection: $settings.mapType) {
                        Text(L("Standaard")).tag("standard")
                        Text(L("Satelliet")).tag("satellite")
                        Text(L("Hybride")).tag("hybrid")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Section(L("Weergave")) {
                    Toggle(L("3D-gebouwen"), isOn: $settings.kaart3D)
                    Toggle(L("Rustige kaartkleuren"), isOn: $settings.gedemptKaart)
                    Toggle(L("Meldingen samenvoegen per adres"), isOn: $settings.kaartSamenvoegen)
                }
                Section {
                    Button { terug(); dismiss() } label: { Label(L("Terug naar mijn regio"), systemImage: "scope") }
                    Button { lagen() } label: { Label(L("Kaartlagen…"), systemImage: "square.3.layers.3d") }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(L("Kaartopties"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("Klaar")) { dismiss() } }
            }
        }
    }
}

/// The tile of a layer: the own artwork where there is one (P2000, safety regions, aviation), else a coloured SF Symbol tile.
struct LaagTegelVoor: View {
    let laag: KaartLaag
    var size: CGFloat = 30
    var body: some View {
        switch laag {
        case .p2000: TegelAfbeelding(naam: "tegel_p2000", size: size)
        case .regios, .regio: TegelAfbeelding(naam: "tegel_veiligheidsregios", size: size)
        case .helikopters: LuchtTegel(size: size)
        default: LaagTegel(kleur: laag.tegelKleur, symbool: laag.systemImage, size: size)
        }
    }
}

/// Kaartlagen › Stookwijzer: switch, the advice now for your place, the codes explained, source.
struct StookwijzerLaagView: View {
    @Environment(AppSettings.self) private var settings
    @State private var instelling = StookwijzerInstelling.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { settings.laag(.stookwijzer) }, set: { settings.setLaag(.stookwijzer, $0) })) {
                    Label { Text(L("Stookwijzer")) } icon: { LaagTegel(kleur: KaartLaag.stookwijzer.tegelKleur, symbool: "smoke.fill", size: 28) }
                }
            } footer: {
                if let a = instelling.advies {
                    Text(Lf("Nu voor %@: %@", instelling.plaatsNaam, Stookwijzer.codeTekst(a.code).lowercased()))
                }
            }
            Section(L("De codes")) {
                ForEach(["geel", "oranje", "rood"], id: \.self) { code in
                    HStack(alignment: .top, spacing: 12) {
                        StookBadge(code: code)
                        Text(Stookwijzer.uitleg(code)).font(.callout).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
            Section {
            } footer: {
                Text(L("Gebieden met code oranje of rood kleuren op de kaart; tik op een gebied voor het advies en de verwachting per 6 uur. Geel staat niet op de kaart. Bron: RIVM Stookwijzer."))
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Stookwijzer"))
        .task { await instelling.vernieuw() }
    }
}

/// Instellingen › Waarschuwingen › Stookwijzer: a push when the advice for your place goes orange or red.
struct StookwijzerInstellingView: View {
    @State private var instelling = StookwijzerInstelling.shared
    @State private var zoek = ""
    @State private var zoekt = false
    @State private var fout: String?

    var body: some View {
        @Bindable var instelling = instelling
        Form {
            Section {
                Toggle(L("Stookwijzer"), isOn: $instelling.aan)
            } footer: {
                Text(L("Een melding als het stookadvies voor je plaats code oranje of rood wordt. Bron: RIVM Stookwijzer."))
            }
            Section(L("Plaats")) {
                Toggle(L("Mijn locatie"), isOn: $instelling.mijnLocatie)
                if !instelling.mijnLocatie {
                    LabeledContent(L("Plaats"), value: instelling.naam)
                    HStack {
                        TextField(L("Zoek een plaats of postcode"), text: $zoek)
                            .onSubmit { Task { await zoekPlaats() } }
                        if zoekt { ProgressView() }
                    }
                    if let fout { Text(fout).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            Section {
                Picker(L("Melding vanaf"), selection: $instelling.vanaf) {
                    Text(L("Code oranje")).tag("oranje")
                    Text(L("Code rood")).tag("rood")
                }
                Toggle(L("Ook als het advies weer geel is"), isOn: $instelling.opgeheven)
            }
            if let a = instelling.advies {
                Section(L("Nu")) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(instelling.plaatsNaam).font(.headline)
                            Spacer()
                            StookBadge(code: a.code)
                        }
                        Text(a.advies?.tekst ?? Stookwijzer.uitleg(a.code)).font(.callout)
                        if !a.verwachting.isEmpty { StookVerwachting(blokken: a.verwachting) }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(L("Stookwijzer"))
        .task(id: "\(instelling.mijnLocatie)\(instelling.lat)\(instelling.lon)") { await instelling.vernieuw() }
    }

    private func zoekPlaats() async {
        let q = zoek.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        zoekt = true; fout = nil
        defer { zoekt = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = q
        request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 52.2, longitude: 5.4), latitudinalMeters: 350_000, longitudinalMeters: 350_000)
        if let item = try? await MKLocalSearch(request: request).start().mapItems.first {
            instelling.lat = item.placemark.coordinate.latitude
            instelling.lon = item.placemark.coordinate.longitude
            instelling.naam = item.placemark.locality ?? item.name ?? q
            zoek = ""
        } else {
            fout = L("Niets gevonden.")
        }
    }
}
