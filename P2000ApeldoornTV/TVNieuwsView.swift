import SwiftUI

/// Tab Actueel on Apple TV (2.1.1, was Nieuws): large image cards with the title on the photo, with traffic near you
/// sorted in by time; select one to read it.
struct TVNieuwsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var store = NieuwsStore.shared
    @State private var filter: NieuwsItem.Soort?
    @State private var alleenVerkeer = false
    @State private var verkeerItems: [VerkeerItem] = []

    private var verkeer: [VerkeerItem] { ActueelVerkeer.filter(settings, verkeerItems) }
    private var zichtbaar: [ActueelRegel] {
        if alleenVerkeer { return ActueelRegel.lijst(nieuws: [], verkeer: verkeer) }
        if filter != nil { return store.items.filter { $0.hoortBij(filter) }.map(ActueelRegel.nieuws) }
        // "Alles": only news and liveblogs, as before; traffic only under the button Verkeer.
        return store.items.map(ActueelRegel.nieuws)
    }
    private let kolommen = [GridItem(.adaptive(minimum: 540), spacing: 48)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    HStack(spacing: 20) {
                        filterKnop(L("Alles"), nil)
                        // Only the categories that have something now (2.1.1); "Alles" always.
                        if heeft(.liveblog) { filterKnop(L("Liveblogs"), .liveblog) }
                        if heeft(.politie) { filterKnop(L("Politie"), .politie) }
                        if heeft(.regionaal) { filterKnop("112 Nieuws", .regionaal) }
                        if heeft(.weer) { filterKnop(L("Weer"), .weer) }
                        if !verkeer.isEmpty { filterKnop(L("Verkeer"), nil, verkeer: true) }
                    }
                    if store.loading && store.items.isEmpty && verkeer.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 120)
                    } else if zichtbaar.isEmpty {
                        Text(L("Er is nu geen nieuws in deze categorie.")).font(AppFont.body(28)).foregroundStyle(.secondary).padding(.top, 80)
                    } else {
                        LazyVGrid(columns: kolommen, spacing: 56) {
                            ForEach(zichtbaar) { regel in
                                switch regel {
                                case .nieuws(let item):
                                    NavigationLink { TVNieuwsDetail(id: item.id) } label: { TVNieuwsKaart(item: item) }
                                        .buttonStyle(.card)
                                case .verkeer(let v):
                                    NavigationLink { ScrollView { VerkeerDetail(item: v).frame(maxWidth: 1100) }.focusable() } label: { TVVerkeerKaart(item: v) }
                                        .buttonStyle(.card)
                                }
                            }
                        }
                    }
                    Text(L("Politieberichten: bron politie.nl. Afbeeldingen bij politieberichten zijn stockfoto's."))
                        .font(AppFont.body(20)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 80).padding(.vertical, 40)
            }
            .onChange(of: store.items.map(\.id) + verkeer.map(\.id)) { _, _ in
                if let f = filter, !heeft(f) { filter = nil }
                if alleenVerkeer, verkeer.isEmpty { alleenVerkeer = false }
            }
            .task {
                await laad(force: false)
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(120))
                    await laad(force: true)
                }
            }
        }
    }

    private func laad(force: Bool) async {
        await store.load(force: force)
        if let lijst = await VerkeerStore.shared.laadBuurt() { verkeerItems = lijst }
    }

    private func heeft(_ soort: NieuwsItem.Soort) -> Bool {
        store.items.contains { $0.hoortBij(soort) }
    }

    private func filterKnop(_ titel: String, _ soort: NieuwsItem.Soort?, verkeer: Bool = false) -> some View {
        let aan = verkeer ? alleenVerkeer : (!alleenVerkeer && filter == soort)
        return Button { filter = soort; alleenVerkeer = verkeer } label: {
            Text(titel).font(AppFont.body(24, aan ? .bold : .regular))
        }
        .buttonStyle(.bordered)
        .tint(aan ? Theme.red : nil)
    }
}

/// Traffic in the style of TVNieuwsKaart: a block in the colour of its kind with the map icon instead of a photo.
struct TVVerkeerKaart: View {
    let item: VerkeerItem
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity).frame(height: 320)
            .overlay { VerkeerBeeld(item: item, iconGrootte: 90, iconOffset: -50) }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(verbatim: "\(L("Verkeer")) · \(item.soort.label)".uppercased()).font(AppFont.body(18, .bold)).foregroundStyle(.black)
                        .padding(.horizontal, 12).padding(.vertical, 5).background(.white, in: Capsule())
                    Text(item.titelLokaal).font(AppFont.heading(30)).foregroundStyle(.white).lineLimit(2)
                    Text(verbatim: [ActueelVerkeer.regel(item), item.startDatum.map(NieuwsItem.wanneer)].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · "))
                        .font(AppFont.body(18)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .clipped()
    }
}

struct TVNieuwsKaart: View {
    let item: NieuwsItem
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity).frame(height: 320)
            .overlay { NieuwsAfbeeldingTV(item: item, lijst: true) }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .topTrailing) {
                if let credit = item.lijstFotoCredit {
                    Text(Lf("Foto: %@", credit)).font(AppFont.body(16, .semibold)).foregroundStyle(.white)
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
    /// In the Actueel grid: for 112 Nieuws the original photo (bron_foto) when the server sends it.
    var lijst = false
    var body: some View {
        if item.isStookwijzer {
            Image("banner_stookwijzer").resizable().scaledToFill()
        } else {
            foto
        }
    }

    private var foto: some View {
        AsyncImage(url: lijst ? item.lijstFoto : item.afbeelding) { fase in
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

