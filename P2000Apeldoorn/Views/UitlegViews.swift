import SwiftUI

// MARK: - "Wat betekent deze melding?"

/// The red link under the alert text in the detail; opens the explanation sheet.
struct UitlegLink: View {
    let actie: () -> Void

    var body: some View {
        Button(action: actie) {
            Label(L("Wat betekent deze melding?"), systemImage: "info.circle")
                .font(AppFont.body(14, .medium))
                .foregroundStyle(Theme.red)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Sheet with the explanation of one alert (GET /v1/meldingen/{guid}/uitleg): kind of alert, the abbreviations and
/// the pager text as it came in. Without a connection it shows the abbreviations the app knows itself.
struct MeldingUitlegSheet: View {
    let melding: Melding

    @Environment(\.dismiss) private var dismiss
    @State private var afkortingen = AfkortingenStore.shared
    @State private var fase: Fase = .laden
    /// The abbreviation lit up in both the list and the pager text.
    @State private var gekozen: String?
    @State private var toonFeedback = false

    enum Fase {
        case laden
        case klaar(MeldingUitleg)
        case fout
    }

    /// The text the alert came in with.
    private var pagerTekst: String {
        let f = (melding.fullMelding ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return f.isEmpty ? melding.title : f
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    switch fase {
                    case .laden:
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 160)
                    case .klaar(let uitleg):
                        inhoud(uitleg)
                    case .fout:
                        Label(L("De uitleg kon nu niet worden geladen. Hieronder de afkortingen die de app zelf kent."),
                              systemImage: "wifi.exclamationmark")
                            .font(AppFont.body(14))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        inhoud(MeldingUitleg.lokaal(tekst: pagerTekst, items: afkortingen.items))
                    }
                }
                .padding(20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Klaar")) { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 560, minHeight: 520, idealHeight: 640)
        #endif
        .sheet(isPresented: $toonFeedback) {
            MeldingFeedbackSheet(melding: melding, reden: .anders, toelichting: L("De uitleg klopt niet: "))
                .presentationDetents([.large])
        }
        .task(id: melding.guid) { await laad() }
    }

    private func laad() async {
        fase = .laden
        gekozen = nil
        do {
            fase = .klaar(try await P2000API.shared.uitleg(guid: melding.guid))
        } catch is CancellationError {
        } catch {
            // Fallback: the abbreviations stored on the device, so the sheet always shows something.
            await afkortingen.laad()
            fase = .fout
        }
    }

    // MARK: Content

    @ViewBuilder
    private func inhoud(_ uitleg: MeldingUitleg) -> some View {
        if let soort = uitleg.soort { kop(soort) }

        if !uitleg.afkortingen.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                sectieKop(L("Afkortingen in deze melding"))
                ForEach(uitleg.afkortingen) { a in afkortingRij(a) }
            }
        }

        let delen = uitleg.delen.isEmpty ? [MeldingUitleg.Deel(t: pagerTekst, id: nil)] : uitleg.delen
        VStack(alignment: .leading, spacing: 8) {
            sectieKop(L("Zo kwam het binnen"))
            UitlegPagerTekst(delen: delen, bekend: Set(uitleg.afkortingen.map(\.id)), gekozen: $gekozen)
        }

        VStack(alignment: .leading, spacing: 12) {
            if let bron = uitleg.bronTekst {
                Text(bron)
                    .font(AppFont.body(12, relativeTo: .caption))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button { toonFeedback = true } label: {
                Text(L("Klopt de uitleg niet? Laat het weten"))
                    .font(AppFont.body(14, .medium))
                    .foregroundStyle(Theme.red)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            NavigationLink { AfkortingenView() } label: {
                Label(L("Alle afkortingen"), systemImage: "character.book.closed")
                    .font(AppFont.body(12, .medium, relativeTo: .caption))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
    }

    private func kop(_ soort: MeldingUitleg.Soort) -> some View {
        let dienst = Dienst(raw: soort.dienst ?? melding.dienst.rawValue)
        let kleur = dienst == .onbekend ? Theme.red : dienst.color
        let tekstKleur = dienst == .onbekend ? Theme.red : dienst.textColor
        let regel = [dienst == .onbekend ? nil : dienst.label, soort.groepTekst].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 8) {
            if !regel.isEmpty {
                HStack(spacing: 7) {
                    Circle().fill(kleur).frame(width: 8, height: 8)
                    Text(regel)
                        .font(AppFont.body(13, .semibold, relativeTo: .footnote))
                        .foregroundStyle(tekstKleur)
                }
                .accessibilityElement(children: .combine)
            }
            Text(soort.titelTekst)
                .font(AppFont.heading(26, relativeTo: .title))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let u = soort.uitlegTekst {
                Text(u)
                    .font(AppFont.body(16, relativeTo: .body))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sectieKop(_ tekst: String) -> some View {
        Text(tekst)
            .font(AppFont.body(12, .semibold, relativeTo: .caption))
            .textCase(.uppercase)
            .kerning(0.6)
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func afkortingRij(_ a: MeldingUitleg.Term) -> some View {
        let aan = gekozen == a.id
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { gekozen = aan ? nil : a.id }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: a.term)
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.red)
                    .fixedSize()
                    .frame(minWidth: 60, alignment: .leading)
                Text(a.tekst)
                    .font(AppFont.body(14))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(aan ? Theme.red.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(aan ? .isSelected : [])
    }
}

/// The pager text in a grey block, monospaced, with the abbreviations in red and dotted underlined; tap one to light it up.
struct UitlegPagerTekst: View {
    let delen: [MeldingUitleg.Deel]
    let bekend: Set<String>
    @Binding var gekozen: String?

    var body: some View {
        Text(attributed)
            .font(.system(size: 14, design: .monospaced))
            .lineSpacing(3)
            .tint(Theme.red)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "aalerts-uitleg", let i = Int(url.host ?? ""), delen.indices.contains(i),
                      let id = delen[i].id else { return .systemAction }
                withAnimation(.easeOut(duration: 0.2)) { gekozen = gekozen == id ? nil : id }
                return .handled
            })
    }

    private var attributed: AttributedString {
        var uit = AttributedString()
        for (i, d) in delen.enumerated() {
            var stuk = AttributedString(d.t)
            if let id = d.id, bekend.contains(id) {
                stuk.link = URL(string: "aalerts-uitleg://\(i)")
                stuk.swiftUI.foregroundColor = Theme.red
                stuk.swiftUI.underlineStyle = Text.LineStyle(pattern: .dot, color: Theme.red)
                if gekozen == id { stuk.swiftUI.backgroundColor = Theme.red.opacity(0.18) }
            }
            uit += stuk
        }
        return uit
    }
}
