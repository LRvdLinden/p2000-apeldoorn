import SwiftUI

// Kaart 2.1.1: the map filter (period, services, priority) and the dynamic legend.

/// Period of the map (Filter kaart).
enum KaartPeriode: String, CaseIterable, Identifiable, Hashable {
    case uur1, uur2, uur6, uur12, uur24, vandaag, gisteren, dagen7
    var id: String { rawValue }

    var label: String {
        switch self {
        case .uur1: return L("1 uur")
        case .uur2: return L("2 uur")
        case .uur6: return L("6 uur")
        case .uur12: return L("12 uur")
        case .uur24: return L("24 uur")
        case .vandaag: return L("Vandaag")
        case .gisteren: return L("Gisteren")
        case .dagen7: return L("7 dagen")
        }
    }
    /// "Laatste 6 uur", "Vandaag" …
    var lang: String {
        switch self {
        case .vandaag, .gisteren: return label
        default: return Lf("Laatste %@", label)
        }
    }

    var interval: (van: Date, tot: Date) {
        let nu = Date.now
        let cal = Calendar.current
        switch self {
        case .uur1: return (nu.addingTimeInterval(-3600), nu.addingTimeInterval(60))
        case .uur2: return (nu.addingTimeInterval(-2 * 3600), nu.addingTimeInterval(60))
        case .uur6: return (nu.addingTimeInterval(-6 * 3600), nu.addingTimeInterval(60))
        case .uur12: return (nu.addingTimeInterval(-12 * 3600), nu.addingTimeInterval(60))
        case .uur24: return (nu.addingTimeInterval(-24 * 3600), nu.addingTimeInterval(60))
        case .vandaag: return (cal.startOfDay(for: nu), nu.addingTimeInterval(60))
        case .gisteren:
            let vandaag = cal.startOfDay(for: nu)
            return (cal.date(byAdding: .day, value: -1, to: vandaag) ?? vandaag.addingTimeInterval(-86400), vandaag)
        case .dagen7: return (nu.addingTimeInterval(-7 * 86400), nu.addingTimeInterval(60))
        }
    }
}

/// Priority on the map: all, urgent (A0/A1/P1) or not urgent.
enum KaartPrioriteit: String, CaseIterable, Identifiable, Hashable {
    case alles, spoed, geenSpoed
    var id: String { rawValue }
    var label: String {
        switch self {
        case .alles: return L("Alles")
        case .spoed: return L("Spoed (A1/P1)")
        case .geenSpoed: return L("Geen spoed")
        }
    }
    func past(_ m: Melding) -> Bool {
        switch self {
        case .alles: return true
        case .spoed: return m.isUrgent
        case .geenSpoed: return !m.isUrgent
        }
    }
}

/// "● Live": connected to the server (green) or not (grey).
struct LivePil: View {
    let online: Bool
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(online ? Color(hex: 0x34C759) : Color.secondary).frame(width: 8, height: 8)
            Text(online ? L("Live") : L("Offline")).font(AppFont.body(13, .semibold, relativeTo: .caption))
                .lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// Round floating map button with text ("3D" / "2D").
struct KaartKnopTekst: View {
    let tekst: String
    let label: String
    var body: some View {
        Text(verbatim: tekst)
            .font(.system(size: 16, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.red)
            .frame(width: 44, height: 44)
            .background(.regularMaterial, in: Circle())
            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
            .contentShape(Circle())
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
    }
}

/// Round floating map button (Lagen, Legenda).
struct KaartKnop: View {
    let symbool: String
    let label: String
    var aan = false
    var body: some View {
        Image(systemName: symbool)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(aan ? Color.white : Theme.red)
            .frame(width: 44, height: 44)
            .background(aan ? AnyShapeStyle(Theme.red) : AnyShapeStyle(.regularMaterial), in: Circle())
            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
            .contentShape(Circle())
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
    }
}

/// The legend: only the layers that are on now, and it changes along at once when a layer goes on or off.
struct KaartLegenda: View {
    var diensten: Set<Dienst> = Set(Dienst.selectable)
    var sub: Set<String> = ["knrm", "brug"]
    var groot = false
    var onClose: (() -> Void)? = nil
    /// Apple TV Meldkamer (build 139): narrower panel beside the map.
    var breedte: CGFloat? = nil
    @State private var settings = AppSettings.shared

    private var f: Font { AppFont.body(groot ? 20 : 13, relativeTo: .caption) }
    private var icoon: CGFloat { groot ? 28 : 18 }

    var body: some View {
        VStack(alignment: .leading, spacing: groot ? 14 : 10) {
            HStack {
                Text(L("Legenda")).font(AppFont.heading(groot ? 26 : 17))
                Spacer()
                if let onClose {
                    Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel(L("Sluit"))
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: groot ? 14 : 10) { secties }
            }
            .frame(maxHeight: groot ? 700 : 420)
            Text(L("Alleen wat nu aan staat wordt getoond.")).font(AppFont.body(groot ? 16 : 11, relativeTo: .caption2)).foregroundStyle(.secondary)
        }
        .padding(groot ? 24 : 14)
        .frame(width: breedte ?? (groot ? 520 : 300), alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }

    @ViewBuilder private var secties: some View {
        let leeg = !heeftIets
        if leeg {
            Text(L("Er staat nu geen kaartlaag aan.")).font(f).foregroundStyle(.secondary)
        }
        if settings.laag(.p2000) {
            sectie(L("Meldingen")) {
                ForEach(Dienst.selectable.filter { diensten.contains($0) }) { d in
                    regel(d.label) { DienstMarker(dienst: d, size: icoon) }
                }
                if sub.contains("knrm") { regel("KNRM") { DienstMarker(dienst: .onbekend, subdienst: "knrm", size: icoon) } }
                if sub.contains("brug") { regel(L("Bruggen")) { DienstMarker(dienst: .onbekend, subdienst: "brug", size: icoon) } }
            }
        }
        if settings.laag(.helikopters) {
            sectie(L("Luchtvaart")) {
                ForEach(LuchtSoort.alle.filter { settings.luchtSoorten.contains($0.id) }) { s in
                    regel(s.titel) { Image(s.afbeelding).resizable().scaledToFit().frame(width: icoon * 2, height: icoon) }
                }
                regel(L("Afgelopen uur")) {
                    Capsule().fill(Theme.red.opacity(0.5)).frame(width: icoon * 2, height: 3)
                }
            }
        }
        if settings.laag(.verkeer) {
            let soorten = VerkeerItem.Soort.allCases.filter { settings.wegSoortAan($0) }
            if !soorten.isEmpty {
                sectie(L("Wegen")) {
                    ForEach(soorten, id: \.self) { s in regel(s.label) { VerkeerIcon(soort: s, size: icoon) } }
                }
            }
        }
        if settings.laag(.flitsers) {
            sectie(L("Flitsers")) { regel(L("Flitser of trajectcontrole")) { WegIcoon(naam: "verkeer_flitser", size: icoon) } }
        }
        if settings.laag(.buienradar) {
            sectie(L("Neerslagradar")) {
                ForEach([(L("Licht"), 0x9CCBFF), (L("Matig"), 0x3F8CF0), (L("Zwaar"), 0x1F3FB0), (L("Extreem"), 0x6A1FA8)], id: \.0) { t, k in
                    regel(t) { RoundedRectangle(cornerRadius: 2).fill(Color(hex: UInt32(k))).frame(width: icoon, height: icoon * 0.6) }
                }
            }
        }
        if settings.laag(.bliksem) {
            sectie(L("Bliksem, laatste half uur")) {
                regel(L("Nieuwst")) { vlakje(BliksemInfo.kleur(minuten: 0)) }
                regel(L("5–15 min")) { vlakje(BliksemInfo.kleur(minuten: 10)) }
                regel(L("15–30 min")) { vlakje(BliksemInfo.kleur(minuten: 25)) }
            }
        }
        if settings.laag(.natuurbrand) {
            sectie(L("Natuurbrandrisico")) {
                ForEach(1...3, id: \.self) { fase in regel(Lf("Fase %lld", fase)) { vlakje(NatuurbrandInfo.kleur(fase)) } }
            }
        }
        if settings.laag(.stookwijzer) {
            sectie(L("Stookwijzer")) {
                regel(L("Code oranje")) { vlakje(Stookwijzer.kleur("oranje")) }
                regel(L("Code rood")) { vlakje(Stookwijzer.kleur("rood")) }
            }
        }
        if settings.laagSchakelaar(.knmi) {
            sectie(L("KNMI")) {
                regel(L("Geel")) { vlakje(Waarschuwing.codeColor("yellow")) }
                regel(L("Oranje")) { vlakje(Waarschuwing.codeColor("orange")) }
                regel(L("Rood")) { vlakje(Waarschuwing.codeColor("red")) }
            }
        }
        if settings.laag(.regios) || settings.laag(.werkgebied) {
            sectie(L("Regio's")) {
                if settings.laag(.regios) {
                    regel(L("Veiligheidsregio's, elk een eigen kleur")) { Capsule().fill(Color(hex: 0x48277F)).frame(width: icoon, height: 3) }
                }
                if settings.laag(.werkgebied) {
                    regel(L("Grens werkgebied")) {
                        Capsule().stroke(Theme.red, style: StrokeStyle(lineWidth: 2, dash: [4, 3])).frame(width: icoon, height: 2)
                    }
                }
            }
        }
        let posten = Post.Soort.allCases.filter { settings.laag($0.laag) }
        if !posten.isEmpty || settings.laag(.ziekenhuizen) {
            sectie(L("Posten")) {
                ForEach(posten, id: \.self) { s in regel(s.laag.titel) { PostIcon(soort: s, size: icoon) } }
                if settings.laag(.ziekenhuizen) {
                    regel(L("Ziekenhuizen")) {
                        Image(systemName: "cross.fill").font(.system(size: icoon * 0.55, weight: .bold)).foregroundStyle(.red)
                            .frame(width: icoon, height: icoon).background(.white, in: RoundedRectangle(cornerRadius: icoon * 0.28))
                    }
                }
            }
        }
    }

    private var heeftIets: Bool {
        settings.laag(.p2000) || settings.laag(.helikopters) || settings.laag(.verkeer) || settings.laag(.flitsers)
            || settings.laag(.buienradar) || settings.laag(.bliksem) || settings.laag(.stookwijzer) || settings.laag(.natuurbrand) || settings.laagSchakelaar(.knmi)
            || settings.laag(.regios) || settings.laag(.werkgebied) || settings.laag(.ziekenhuizen)
            || Post.Soort.allCases.contains { settings.laag($0.laag) }
    }

    private func vlakje(_ c: Color) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(c).frame(width: icoon, height: icoon * 0.6)
    }

    private func sectie<C: View>(_ titel: String, @ViewBuilder _ inhoud: () -> C) -> some View {
        VStack(alignment: .leading, spacing: groot ? 8 : 5) {
            Text(titel.uppercased()).font(AppFont.body(groot ? 15 : 11, .bold, relativeTo: .caption2)).foregroundStyle(.secondary)
            inhoud()
        }
    }

    private func regel<I: View>(_ tekst: String, @ViewBuilder _ icoon: () -> I) -> some View {
        HStack(spacing: groot ? 12 : 8) {
            icoon().frame(minWidth: self.icoon)
            Text(tekst).font(f).lineLimit(1)
        }
    }
}
