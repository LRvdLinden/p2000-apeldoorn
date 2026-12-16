import SwiftUI

/// Tab Actueel on Apple TV (2.1.1, was Nieuws): the active warnings pinned on top under "Nu actief", then the
/// timeline with liveblogs, 112 Nieuws, police news and traffic near you, newest first; select one to read it.
struct TVNieuwsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var store = NieuwsStore.shared
    @State private var waarschuwingen = WaarschuwingStore.shared
    @State private var verkeerItems: [VerkeerItem] = []
    @State private var filter: ActueelSoort?
    @State private var gekozen: Waarschuwing?

    private var nuActief: [Waarschuwing] { Actueel.nuActief(settings, waarschuwingen.items) }
    private var nieuws: [NieuwsItem] { Actueel.nieuws(store.items) }
    private var verkeer: [VerkeerItem] { Actueel.verkeer(settings, verkeerItems) }
    private var tijdlijn: [ActueelItem] {
        Actueel.tijdlijn(nieuws: filter == nil || filter == .nieuws ? nieuws : [],
                         verkeer: filter == nil || filter == .verkeer ? verkeer : [])
    }
    private var beschikbaar: [ActueelSoort] {
        var b: [ActueelSoort] = []
        if !nuActief.isEmpty { b.append(.waarschuwingen) }
        if !nieuws.isEmpty { b.append(.nieuws) }
        if !verkeer.isEmpty { b.append(.verkeer) }
        return b
    }
    private let kolommen = [GridItem(.adaptive(minimum: 540), spacing: 48)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    HStack(spacing: 20) {
                        filterKnop(L("Alles"), nil)
                        ForEach(beschikbaar, id: \.self) { soort in
                            switch soort {
                            case .waarschuwingen: filterKnop(L("Waarschuwingen"), .waarschuwingen)
                            case .nieuws: filterKnop(L("Nieuws"), .nieuws)
                            case .verkeer: filterKnop(L("Verkeer"), .verkeer)
                            }
                        }
                    }
                    if store.loading && store.items.isEmpty && nuActief.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 120)
                    } else if nuActief.isEmpty && nieuws.isEmpty && verkeer.isEmpty {
                        Text(L("Op dit moment speelt er niets in je buurt.")).font(AppFont.body(28)).foregroundStyle(.secondary).padding(.top, 80)
                    } else {
                        if (filter == nil || filter == .waarschuwingen) && !nuActief.isEmpty {
                            Text(L("Nu actief")).font(AppFont.heading(30))
                            ForEach(nuActief) { w in
                                Button { gekozen = w } label: { TVWaarschuwingRow(waarschuwing: w) }
                                    .buttonStyle(.card)
                            }
                        }
                        if !tijdlijn.isEmpty {
                            LazyVGrid(columns: kolommen, spacing: 56) {
                                ForEach(tijdlijn) { item in
                                    switch item {
                                    case .nieuws(let n):
                                        NavigationLink { TVNieuwsDetail(id: n.id) } label: { TVNieuwsKaart(item: n) }
                                            .buttonStyle(.card)
                                    case .verkeer(let v):
                                        NavigationLink { ScrollView { VerkeerDetail(item: v).frame(maxWidth: 1100) }.focusable() } label: { TVVerkeerKaart(item: v) }
                                            .buttonStyle(.card)
                                    }
                                }
                            }
                        }
                    }
                    Text(L("Politieberichten: bron politie.nl. Afbeeldingen bij politieberichten zijn stockfoto's."))
                        .font(AppFont.body(20)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 80).padding(.vertical, 40)
            }
            .fullScreenCover(item: $gekozen) { w in TVWaarschuwingDetail(waarschuwing: w) }
            .onChange(of: beschikbaar) { _, _ in
                if let f = filter, !beschikbaar.contains(f) { filter = nil }
            }
            .task {
                while !Task.isCancelled {
                    await store.load(force: true)
                    await waarschuwingen.refresh()
                    if let lijst = await VerkeerStore.shared.laadBuurt() { verkeerItems = lijst }
                    try? await Task.sleep(for: .seconds(120))
                }
            }
        }
    }

    private func filterKnop(_ titel: String, _ soort: ActueelSoort?) -> some View {
        Button { filter = soort } label: {
            Text(titel).font(AppFont.body(24, filter == soort ? .bold : .regular))
        }
        .buttonStyle(.bordered)
        .tint(filter == soort ? Theme.red : nil)
    }
}

/// Traffic near you as a card in the grid (same height as a news card).
struct TVVerkeerKaart: View {
    let item: VerkeerItem
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                VerkeerIcon(soort: item.soort, size: 48)
                Text(verbatim: "\(L("Verkeer")) · \(item.soort.label)".uppercased()).font(AppFont.body(18, .bold)).foregroundStyle(item.soort.kleur)
                Spacer()
                if let s = item.startDatum { Text(NieuwsItem.wanneer(s)).font(AppFont.body(18)).foregroundStyle(.secondary) }
            }
            Text(item.titelLokaal).font(AppFont.heading(30)).lineLimit(2)
            Text([item.kop ?? item.weg, item.plaats, item.fileTekst].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · "))
                .font(AppFont.body(20)).foregroundStyle(.secondary).lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 320)
        .background(Color.white.opacity(0.06))
    }
}

struct TVNieuwsKaart: View {
    let item: NieuwsItem
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity).frame(height: 320)
            .overlay { NieuwsAfbeeldingTV(item: item) }
            .overlay {
                // No photo: the kind icon on the colour block.
                if item.afbeelding == nil, let icoon = item.icoon {
                    Image(icoon).resizable().scaledToFit().frame(width: 96, height: 96).padding(28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .topTrailing) {
                if item.afbeelding != nil, let bron = item.fotoBron, !bron.isEmpty {
                    Text(Lf("Foto: %@", bron)).font(AppFont.body(16, .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(18)
                }
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(item.label.uppercased()).font(AppFont.body(18, .bold)).foregroundStyle(.black)
                        .padding(.horizontal, 12).padding(.vertical, 5).background(.white, in: Capsule())
                    Text(item.titel).font(AppFont.heading(30)).foregroundStyle(.white).lineLimit(2)
                    Text(TVNieuwsMeta.tekst(item)).font(AppFont.body(18)).foregroundStyle(.white.opacity(0.85))
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .clipped()
    }
}

struct NieuwsAfbeeldingTV: View {
    let item: NieuwsItem
    var body: some View {
        AsyncImage(url: item.afbeelding) { fase in
            if let img = fase.image { img.resizable().scaledToFill() }
            else { LinearGradient(colors: [item.kleur, item.kleur.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing) }
        }
    }
}

enum TVNieuwsMeta {
    /// Same date format as the timeline in the app (dd/MM/yyyy).
    static func datum(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "dd/MM/yyyy"
        f.timeZone = TimeZone(identifier: "Europe/Amsterdam")
        return f.string(from: d)
    }

    static func tekst(_ item: NieuwsItem) -> String {
        switch item.soort {
        case .liveblog:
            return [Lf("%lld berichten", item.aantal ?? 0), NieuwsItem.wanneer(item.laatste), item.isAfgerond ? L("afgerond") : nil].compactMap { $0 }.joined(separator: " · ")
        case .weer, .politie, .regionaal:
            return [NieuwsItem.wanneer(item.at), item.plaats].compactMap { $0 }.joined(separator: " · ")
        }
    }
}

/// Reading an item on the TV: every block is focusable so the remote can scroll through it.
struct TVNieuwsDetail: View {
    let id: String
    @State private var detail: NieuwsDetail?

    var body: some View {
        ScrollView {
            if let weer = detail?.weer {
                // Weather: like the warning on knmi.nl, the map left and the text right.
                HStack(alignment: .top, spacing: 60) {
                    WeerKaart(weer: weer, hoogte: 760, interactief: false).frame(width: 760)
                    VStack(alignment: .leading, spacing: 22) {
                        blok { WeerTekst(weer: weer, schaal: 1.45) }
                        Text(L("Bron: KNMI.")).font(AppFont.body(18)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 80).padding(.vertical, 40)
            } else if let d = detail {
                HStack(alignment: .top, spacing: 60) {
                    VStack(alignment: .leading, spacing: 24) {
                        Color.clear.frame(width: 640, height: 360).overlay { NieuwsAfbeeldingTV(item: d.item) }.clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        Text(d.item.label.uppercased()).font(AppFont.body(20, .bold)).foregroundStyle(d.item.kleur)
                        Text(d.item.titel).font(AppFont.heading(40)).fixedSize(horizontal: false, vertical: true)
                        Text(TVNieuwsMeta.tekst(d.item)).font(AppFont.body(22)).foregroundStyle(.secondary)
                        Text(d.item.bronRegel ?? (d.item.soort == .weer ? L("Bron: KNMI.") : L("Berichten met het label A-Alerts zijn aangevuld door A-Alerts.")))
                            .font(AppFont.body(18)).foregroundStyle(.secondary)
                    }
                    .frame(width: 640)
                    VStack(alignment: .leading, spacing: 22) {
                        if let intro = d.item.intro, !intro.isEmpty, d.item.soort != .liveblog {
                            blok { Text(intro).font(AppFont.body(28, .semibold)) }
                        }
                        ForEach(d.alineas, id: \.self) { a in
                            blok {
                                VStack(alignment: .leading, spacing: 8) {
                                    if let t = a.titel, !t.isEmpty { Text(t).font(AppFont.heading(28)) }
                                    Text(a.tekst).font(AppFont.body(26))
                                }
                            }
                        }
                        ForEach(d.tijdlijn) { b in
                            blok {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 12) {
                                        Text(TVNieuwsMeta.datum(b.at) + " · " + Fmt.time(b.at)).font(AppFont.body(20)).foregroundStyle(.secondary)
                                        Text(b.isEigen ? "A-Alerts" : d.item.bronNaam).font(AppFont.body(18, .bold))
                                            .foregroundStyle(b.isEigen ? Theme.red : d.item.kleur)
                                    }
                                    if let t = b.titel, !t.isEmpty { Text(t).font(AppFont.body(26, .bold)) }
                                    if !b.tekst.isEmpty { Text(b.tekst).font(AppFont.body(26)) }
                                    if let foto = b.foto {
                                        AsyncImage(url: foto) { img in img.resizable().scaledToFit() } placeholder: { Color.secondary.opacity(0.15) }
                                            .frame(maxHeight: 420).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 80).padding(.vertical, 40)
            } else {
                ProgressView().padding(.top, 200).frame(maxWidth: .infinity)
            }
        }
        .task(id: id) {
            detail = try? await P2000API.shared.nieuws(id: id)
            while !Task.isCancelled, detail?.item.isLive == true {
                try? await Task.sleep(for: .seconds(45))
                if let d = try? await P2000API.shared.nieuws(id: id) { detail = d }
            }
        }
    }

    /// Focusable block: the remote moves from block to block and the page scrolls along.
    private func blok<C: View>(@ViewBuilder _ inhoud: () -> C) -> some View {
        TVFocusBlok(inhoud: inhoud())
    }
}

private struct TVFocusBlok<C: View>: View {
    let inhoud: C
    @FocusState private var focus: Bool
    var body: some View {
        inhoud
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
            .background(Color.white.opacity(focus ? 0.16 : 0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .scaleEffect(focus ? 1.01 : 1)
            .animation(.easeOut(duration: 0.15), value: focus)
            .focusable()
            .focused($focus)
    }
}

