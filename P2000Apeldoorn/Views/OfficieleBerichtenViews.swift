import SwiftUI

// Official messages in Actueel and in the Verloop of an incident (2.1.1, build 138): police news, missing persons,
// wanted, witness appeals and incidents of the safety region. Always with the source and a link to the original;
// the photo of the source when it has one (thumbnail in the list, large on the page). Withdrawn messages never show.

/// The group of a message for the filter buttons in Actueel.
enum BerichtGroep: String, CaseIterable {
    case politie, vermissing, opsporing, getuigen, regio

    static func van(_ b: OfficieelBericht) -> BerichtGroep {
        switch b.soort {
        case "vermissing": return .vermissing
        case "opsporing": return .opsporing
        case "getuigenoproep": return .getuigen
        default: return b.isVeiligheidsregio ? .regio : .politie
        }
    }

    var titel: String {
        switch self {
        case .politie: return L("Politie")
        case .vermissing: return L("Vermissingen")
        case .opsporing: return L("Opsporing")
        case .getuigen: return L("Getuigenoproepen")
        case .regio: return L("Veiligheidsregio")
        }
    }
}

/// The photo of the message, or a block in the colour of the source with its icon.
struct BerichtAfbeelding: View {
    let bericht: OfficieelBericht
    var iconGrootte: CGFloat = 34
    var body: some View {
        if let url = bericht.afbeelding {
            AsyncImage(url: url) { fase in
                if let img = fase.image { img.resizable().scaledToFill() } else { vervanger }
            }
            .accessibilityHidden(true)
        } else {
            vervanger
        }
    }

    private var vervanger: some View {
        LinearGradient(colors: [bericht.kleur.color, bericht.kleur.color.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay { Image(bericht.icoon).resizable().scaledToFit().frame(width: iconGrootte, height: iconGrootte).opacity(0.9) }
            .accessibilityHidden(true)
    }
}

/// "POLITIE · VERMISSING · APELDOORN" on the image.
struct BerichtLabel: View {
    let bericht: OfficieelBericht
    var body: some View {
        HStack(spacing: 6) {
            Image(bericht.icoon).resizable().scaledToFit().frame(width: 16, height: 16)
            Text(bericht.label.uppercased()).font(AppFont.body(11, .bold)).lineLimit(1)
            if bericht.isOpgelost {
                Text(L("Opgelost").uppercased()).font(AppFont.body(10, .heavy)).foregroundStyle(.green)
            }
        }
        .foregroundStyle(Color.black)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(.white, in: Capsule())
        .overlay(Capsule().stroke(Color.black.opacity(0.08), lineWidth: 1))
    }
}

enum BerichtMeta {
    static func tekst(_ b: OfficieelBericht) -> String {
        var delen = [b.plaats, NieuwsItem.wanneer(b.gepubliceerd)]
        if let u = b.bijgewerkt, u > b.gepubliceerd.addingTimeInterval(60) { delen.append(Lf("bijgewerkt %@", NieuwsItem.wanneer(u))) }
        return delen.compactMap { $0 }.joined(separator: " · ")
    }
}

struct BerichtHeroCard: View {
    let bericht: OfficieelBericht
    var hoogte: CGFloat = 230
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity).frame(height: hoogte)
            .overlay { BerichtAfbeelding(bericht: bericht, iconGrootte: 64) }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .topTrailing) {
                if let c = bericht.afbeeldingCredit, bericht.afbeelding != nil {
                    Text(Lf("Foto: %@", c)).font(AppFont.body(10, .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(10)
                }
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    BerichtLabel(bericht: bericht)
                    Text(bericht.titel).font(AppFont.heading(20)).foregroundStyle(.white).lineLimit(3).multilineTextAlignment(.leading)
                    Text(BerichtMeta.tekst(bericht)).font(AppFont.body(12)).foregroundStyle(.white.opacity(0.85))
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

struct BerichtRij: View {
    let bericht: OfficieelBericht
    var body: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: 128, height: 72)
                .overlay { BerichtAfbeelding(bericht: bericht) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(bericht.label).font(AppFont.body(11, .bold)).foregroundStyle(bericht.kleur.color).lineLimit(1)
                Text(bericht.titel).font(AppFont.body(15, .semibold)).lineLimit(3).multilineTextAlignment(.leading).foregroundStyle(.primary)
                if let intro = bericht.intro, !intro.isEmpty {
                    Text(intro).font(AppFont.body(13)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
                Text(BerichtMeta.tekst(bericht)).font(AppFont.body(12)).foregroundStyle(.secondary)
                if let c = bericht.afbeeldingCredit, bericht.afbeelding != nil {
                    Text(Lf("Foto: %@", c)).font(AppFont.body(10)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.detailCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The page of one message: the photos large, the text, the updates, the source and the link to the original.
struct BerichtDetailView: View {
    let bericht: OfficieelBericht
    /// Off when the page is opened from the alert itself.
    var toonMelding = true
    @Environment(\.openURL) private var openURL

    private var fotos: [URL] {
        var lijst = bericht.afbeelding.map { [$0] } ?? []
        for u in bericht.afbeeldingen where !lijst.contains(u) { lijst.append(u) }
        return lijst
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !fotos.isEmpty {
                    fotoView
                    .frame(height: 300)
                    .background(Color.black.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .accessibilityLabel(L("Foto bij het bericht"))
                    if let c = bericht.afbeeldingCredit {
                        Text(Lf("Foto: %@", c)).font(AppFont.body(11)).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    BerichtLabel(bericht: bericht)
                    Text(bericht.titel).font(AppFont.heading(24)).fixedSize(horizontal: false, vertical: true)
                    Text(meta).font(AppFont.body(13)).foregroundStyle(.secondary)
                }
                if let intro = bericht.intro, !intro.isEmpty {
                    Text(intro).font(AppFont.body(17, .semibold)).lineSpacing(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                ForEach(Array(bericht.alineas.enumerated()), id: \.offset) { _, a in
                    Text(a).font(AppFont.body(16)).lineSpacing(5).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                if !bericht.updates.isEmpty { updates }
                if toonMelding, let id = bericht.incidentID, !id.isEmpty {
                    Button { Router.shared.open(guid: id) } label: {
                        Label(L("Bekijk de P2000-melding"), systemImage: "light.beacon.max.fill")
                            .font(AppFont.body(15, .semibold)).frame(maxWidth: .infinity)
                            .padding(.vertical, 12).foregroundStyle(.white)
                            .background(Theme.red, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                if let url = bericht.url {
                    Link(destination: url) {
                        Label(Lf("Lees het bericht op %@", url.host()?.replacingOccurrences(of: "www.", with: "") ?? bericht.bronNaam), systemImage: "arrow.up.right.square.fill")
                            .font(AppFont.body(16, .bold)).frame(maxWidth: .infinity)
                            .padding(.vertical, 13).foregroundStyle(.white)
                            .background(bericht.kleur.color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                Text(bronRegel).font(AppFont.body(12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding()
            .padding(.bottom, 20)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .background(Color.groupedBackground)
        .navigationTitle(bericht.soortLabel)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if let url = bericht.url {
                ToolbarItem(placement: .primaryAction) { ShareLink(item: url, subject: Text(bericht.titel)) }
            }
        }
    }

    /// iPhone and iPad: swipe through the photos; Mac: the first (largest) photo.
    @ViewBuilder private var fotoView: some View {
        #if os(iOS)
        TabView {
            ForEach(fotos, id: \.self) { url in foto(url) }
        }
        .tabViewStyle(.page(indexDisplayMode: fotos.count > 1 ? .automatic : .never))
        #else
        if let url = fotos.first { foto(url) }
        #endif
    }

    private func foto(_ url: URL) -> some View {
        AsyncImage(url: url) { fase in
            if let img = fase.image { img.resizable().scaledToFit() } else { Color.secondary.opacity(0.1) }
        }
        .frame(maxWidth: .infinity)
    }

    private var meta: String {
        var delen = [bericht.gepubliceerd.formatted(.dateTime.day().month(.wide).year().hour().minute())]
        if let p = bericht.plaats { delen.append(p) }
        if let u = bericht.bijgewerkt, u > bericht.gepubliceerd.addingTimeInterval(60) {
            delen.append(Lf("bijgewerkt %@", u.formatted(.dateTime.day().month(.abbreviated).hour().minute())))
        }
        return delen.joined(separator: " · ")
    }

    private var bronRegel: String {
        let host = bericht.url?.host()?.replacingOccurrences(of: "www.", with: "")
        let bron = host.map { "\(bericht.bronNaam) (\($0))" } ?? bericht.bronNaam
        return Lf("Bron: %@. Officieel bericht, geen realtime melding.", bron)
    }

    private var updates: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Updates")).font(AppFont.heading(18))
            ForEach(Array(bericht.updates.enumerated()), id: \.offset) { _, u in
                VStack(alignment: .leading, spacing: 4) {
                    if let t = u.tijd {
                        Text(t.formatted(.dateTime.day().month(.abbreviated).hour().minute())).font(AppFont.body(12)).foregroundStyle(.secondary)
                    }
                    Text(u.tekst).font(AppFont.body(15)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.detailCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }
}

/// In the Verloop of an incident: the official messages the server linked to it (GET /v1/incidents/{id}/timeline).
struct OfficieleBerichtenVerloop: View {
    let berichten: [OfficieelBericht]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Officiële berichten")).font(AppFont.heading(18))
                Spacer()
                Text(Lf("%lld berichten", berichten.count)).font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
            ForEach(berichten) { b in
                NavigationLink { BerichtDetailView(bericht: b, toonMelding: false) } label: { BerichtRij(bericht: b) }
                    .buttonStyle(.plain)
            }
            Text(L("Berichten van politie en veiligheidsregio die bij deze melding horen, met link naar de bron."))
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
    }
}

/// Instellingen › Notificaties: the new switches for official sources (2.1.1, build 138), each separate and off by
/// default. Shown once the server offers the new sources; the existing switches (Politienieuws, VNOG) stay where they were.
struct OfficieleBronnenPushSection: View {
    @Environment(AppSettings.self) private var settings
    @State private var bronnen = StatBronnenStore.shared

    var body: some View {
        @Bindable var settings = settings
        Group {
            if bronnen.geladen {
                Section {
                    Toggle(isOn: $settings.pushOpsporing) {
                        SettingsRow(icon: "magnifyingglass", color: .blue, title: L("Opsporingsberichten"))
                    }
                    Toggle(isOn: $settings.pushVermissing) {
                        SettingsRow(icon: "person.fill.questionmark", color: .orange, title: L("Vermissingen"))
                    }
                    Toggle(isOn: $settings.pushGetuigen) {
                        SettingsRow(icon: "eye.fill", color: .indigo, title: L("Getuigenoproepen"))
                    }
                    Toggle(isOn: $settings.pushPersalarm) {
                        SettingsRow(icon: "megaphone.fill", color: .blue, title: L("Persalarm politie"))
                    }
                    Toggle(isOn: $settings.pushVrIncidenten) {
                        SettingsRow(icon: "building.columns.fill", color: .red, title: L("Veiligheidsregio-incidenten"))
                    }
                    Toggle(isOn: $settings.pushIncidentUpdates) {
                        SettingsRow(icon: "text.bubble.fill", color: .teal, title: L("Officiële incidentupdates"))
                    }
                } header: {
                    Text(L("Officiële bronnen"))
                } footer: {
                    Text(L("Berichten van politie en veiligheidsregio voor je gebied. Over hetzelfde incident krijg je één pushmelding, ook als meer bronnen erover berichten. Politienieuws en VNOG staan bij Nieuws en Waarschuwingen."))
                }
                let stat: [(StatCategorie, String, Binding<Bool>)] = [
                    (.politie, L("Nieuwe politiestatistieken"), $settings.pushStatPolitie),
                    (.brandweer, L("Nieuwe brandweerstatistieken"), $settings.pushStatBrandweer),
                    (.ambulance, L("Nieuwe ambulancestatistieken"), $settings.pushStatAmbulance),
                ].filter { bronnen.zichtbaar($0.0, overzicht: nil) }
                if !stat.isEmpty {
                    Section {
                        ForEach(stat, id: \.0) { item in
                            Toggle(isOn: item.2) {
                                Label { Text(item.1) } icon: { StatCategorieIcoon(categorie: item.0, size: 28) }
                            }
                        }
                    } header: {
                        Text(L("Statistieken"))
                    } footer: {
                        Text(L("Alleen als er echt een nieuwe periode is gepubliceerd, niet bij elke bijwerking."))
                    }
                }
            }
        }
        .task { await bronnen.laad() }
    }
}
