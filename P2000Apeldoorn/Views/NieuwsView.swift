import SwiftUI

/// Tab Actueel (2.1.1, was Nieuws): what plays near you now, newest first. Pinned on top under "Nu actief" the active
/// warnings (same filter as the pager), below the timeline with liveblogs, 112 Nieuws, police news (30 days) and
/// traffic near you (accidents, closures, jams, breakdowns; the same /v1/verkeer data as the map layer).
struct NieuwsView: View {
    @Environment(Router.self) private var router
    @Environment(AppSettings.self) private var settings
    @State private var store = NieuwsStore.shared
    @State private var waarschuwingen = WaarschuwingStore.shared
    @State private var verkeerItems: [VerkeerItem] = []
    @State private var verkeerGeladen = false
    @State private var filter: ActueelSoort?
    @State private var pad: [ActueelDoel] = []
    @State private var gekozenVerkeer: VerkeerItem?
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var nuActief: [Waarschuwing] { Actueel.nuActief(settings, waarschuwingen.items) }
    private var nieuws: [NieuwsItem] { Actueel.nieuws(store.items) }
    private var verkeer: [VerkeerItem] { Actueel.verkeer(settings, verkeerItems) }
    private var tijdlijn: [ActueelItem] {
        Actueel.tijdlijn(nieuws: filter == nil || filter == .nieuws ? nieuws : [],
                         verkeer: filter == nil || filter == .verkeer ? verkeer : [])
    }
    private var toonActief: Bool { (filter == nil || filter == .waarschuwingen) && !nuActief.isEmpty }
    private var isLeeg: Bool { nuActief.isEmpty && nieuws.isEmpty && verkeer.isEmpty }

    var body: some View {
        NavigationStack(path: $pad) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    chips
                    if store.loading && store.items.isEmpty && nuActief.isEmpty && !verkeerGeladen {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                    } else if isLeeg {
                        ContentUnavailableView(L("Op dit moment speelt er niets in je buurt."), systemImage: "checkmark.shield")
                            .padding(.top, 40)
                    } else {
                        if toonActief {
                            kop(L("Nu actief"))
                            kaarten(nuActief.map { w in
                                AnyView(NavigationLink(value: ActueelDoel.waarschuwing(w.id)) { ActueelWaarschuwingKaart(waarschuwing: w) }.buttonStyle(.plain))
                            })
                        }
                        if !tijdlijn.isEmpty {
                            if toonActief { kop(L("Tijdlijn")).padding(.top, 6) }
                            kaarten(tijdlijn.map { item in AnyView(kaart(item)) })
                        }
                    }
                    Text(L("Politieberichten: bron politie.nl, afbeeldingen zijn stockfoto's. Regionaal nieuws: 112 Nieuws, met hun eigen foto's. Verkeer: NDW."))
                        .font(AppFont.body(11)).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.top, 6)
                }
                .padding()
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            .background(Color.groupedBackground)
            .navigationTitle(L("Actueel"))
            .navigationDestination(for: ActueelDoel.self) { doel in
                switch doel {
                case .waarschuwing(let id):
                    WaarschuwingDetailView(id: id)
                case .nieuws(let id):
                    // Regional news: the source's own article, in the app.
                    if let item = store.items.first(where: { $0.id == id }), !item.bronnen.isEmpty {
                        NieuwsWebScherm(bronnen: item.bronnen)
                    } else {
                        NieuwsDetailView(id: id)
                    }
                }
            }
            .sheet(item: $gekozenVerkeer) { item in
                ScrollView { VerkeerDetail(item: item) }
                    .presentationDetents([.height(320), .large])
            }
            .refreshable { await laadAlles(force: true) }
            .task {
                await laadAlles(force: false)
                openUitRouter()
                // Refresh while the tab is open (liveblogs move up with each new message).
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(120))
                    await laadAlles(force: true)
                }
            }
            .onChange(of: router.nieuwsOpen) { _, _ in openUitRouter() }
            .onChange(of: beschikbaar) { _, _ in
                // The chosen button has nothing any more: back to Alles.
                if let f = filter, !beschikbaar.contains(f) { filter = nil }
            }
        }
    }

    private func laadAlles(force: Bool) async {
        await store.load(force: force)
        await waarschuwingen.refresh()
        if let lijst = await VerkeerStore.shared.laadBuurt() { verkeerItems = lijst }
        verkeerGeladen = true
    }

    private func openUitRouter() {
        guard let id = router.nieuwsOpen else { return }
        router.nieuwsOpen = nil
        pad = [.nieuws(id)]
    }

    @ViewBuilder private func kaart(_ item: ActueelItem) -> some View {
        switch item {
        case .nieuws(let n):
            NavigationLink(value: ActueelDoel.nieuws(n.id)) { ActueelNieuwsKaart(item: n) }.buttonStyle(.plain)
        case .verkeer(let v):
            Button { gekozenVerkeer = v } label: { ActueelVerkeerKaart(item: v) }.buttonStyle(.plain)
        }
    }

    private func kop(_ tekst: String) -> some View {
        Text(tekst).font(AppFont.heading(18)).accessibilityAddTraits(.isHeader)
    }

    /// One column on iPhone, a grid on iPad and Mac.
    @ViewBuilder private func kaarten(_ views: [AnyView]) -> some View {
        if sizeClass == .regular {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 12)], spacing: 12) {
                ForEach(views.indices, id: \.self) { views[$0] }
            }
        } else {
            LazyVStack(spacing: 10) {
                ForEach(views.indices, id: \.self) { views[$0] }
            }
        }
    }

    /// The buttons with something in them ("Alles" is always there).
    private var beschikbaar: [ActueelSoort] {
        var b: [ActueelSoort] = []
        if !nuActief.isEmpty { b.append(.waarschuwingen) }
        if !nieuws.isEmpty { b.append(.nieuws) }
        if !verkeer.isEmpty { b.append(.verkeer) }
        return b
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(L("Alles"), nil)
                ForEach(beschikbaar, id: \.self) { soort in
                    switch soort {
                    case .waarschuwingen: chip(L("Waarschuwingen"), .waarschuwingen)
                    case .nieuws: chip(L("Nieuws"), .nieuws)
                    case .verkeer: chip(L("Verkeer"), .verkeer)
                    }
                }
            }
        }
    }

    private func chip(_ titel: String, _ soort: ActueelSoort?) -> some View {
        let aan = filter == soort
        return Button { withAnimation(.snappy) { filter = soort } } label: {
            Text(titel).font(AppFont.body(14, .semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(aan ? Color.white : Color.primary)
                .background(aan ? Theme.red : Color.detailCard, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(aan ? .isSelected : [])
    }
}

/// Where a card in Actueel leads.
enum ActueelDoel: Hashable {
    case nieuws(String)
    case waarschuwing(String)
}

/// The shape of every card in Actueel: kind icon, title, a line with source or place, and the time.
struct ActueelKaartVorm<Icoon: View>: View {
    let icoon: Icoon
    let label: String
    let labelKleur: Color
    let titel: String
    let regel: String?
    let tijd: String
    var live = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            icoon.frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(label).font(AppFont.body(11, .bold)).foregroundStyle(labelKleur).lineLimit(1)
                    if live { Circle().fill(Color.red).frame(width: 7, height: 7).accessibilityHidden(true) }
                    Spacer(minLength: 4)
                    Text(tijd).font(AppFont.body(12)).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(titel).font(AppFont.body(15, .semibold)).lineLimit(3).multilineTextAlignment(.leading).foregroundStyle(.primary)
                if let regel, !regel.isEmpty {
                    Text(regel).font(AppFont.body(13)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.detailCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct ActueelWaarschuwingKaart: View {
    let waarschuwing: Waarschuwing
    var body: some View {
        let w = waarschuwing
        ActueelKaartVorm(icoon: WaarschuwingIcon(waarschuwing: w, size: 40),
                         label: w.kop.uppercased(), labelKleur: w.bron == .nlalert ? .orange : w.color,
                         titel: w.titel,
                         regel: [w.plaats, w.statusLabel].compactMap { $0 }.joined(separator: " · "),
                         tijd: NieuwsItem.wanneer(w.start), live: true)
    }
}

struct ActueelNieuwsKaart: View {
    let item: NieuwsItem
    var body: some View {
        if item.afbeelding != nil {
            fotoKaart
        } else {
            ActueelKaartVorm(icoon: Group {
                                if let icoon = item.icoon { Image(icoon).resizable().scaledToFit() }
                                else { Image(systemName: "newspaper").font(.title2).foregroundStyle(item.kleur) }
                             },
                             label: label, labelKleur: item.kleur, titel: item.titel, regel: regel,
                             tijd: NieuwsItem.wanneer(item.isLiveblog ? item.laatste : item.at), live: item.isLive)
        }
    }

    /// With a photo (112 Nieuws feed photo, politie.nl photo or stock photo): the photo on top in 16:9, like the old news list.
    private var fotoKaart: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { NieuwsAfbeelding(item: item) }
                .clipped()
                .overlay(alignment: .bottomTrailing) {
                    if let bron = item.fotoBron, !bron.isEmpty {
                        Text(Lf("Foto: %@", bron)).font(AppFont.body(10, .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(8)
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(label).font(AppFont.body(11, .bold)).foregroundStyle(item.kleur).lineLimit(1)
                    if item.isLive { Circle().fill(Color.red).frame(width: 7, height: 7).accessibilityHidden(true) }
                    Spacer(minLength: 4)
                    Text(NieuwsItem.wanneer(item.isLiveblog ? item.laatste : item.at)).font(AppFont.body(12)).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(item.titel).font(AppFont.body(16, .semibold)).lineLimit(3).multilineTextAlignment(.leading).foregroundStyle(.primary)
                if !regel.isEmpty {
                    Text(regel).font(AppFont.body(13)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.detailCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var label: String {
        (item.isLiveblog ? "\(L("Liveblog")) · \(item.bronNaam)" : item.bronNaam).uppercased()
    }

    private var regel: String {
        if item.isLiveblog {
            return [Lf("%lld berichten", item.aantal ?? 0), item.plaats, item.isAfgerond ? L("afgerond") : nil].compactMap { $0 }.joined(separator: " · ")
        }
        return [item.plaats, item.ookBij].compactMap { $0 }.joined(separator: " · ")
    }
}

struct ActueelVerkeerKaart: View {
    let item: VerkeerItem
    var body: some View {
        ActueelKaartVorm(icoon: VerkeerIcon(soort: item.soort, size: 30),
                         label: "\(L("Verkeer")) · \(item.soort.label)".uppercased(),
                         labelKleur: item.soort.kleur,
                         titel: item.titelLokaal,
                         regel: [item.kop ?? item.weg, item.plaats, item.fileTekst].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · "),
                         tijd: item.startDatum.map(NieuwsItem.wanneer) ?? "")
    }
}

/// Small pill with icon on the image: "Liveblog · Burgernet".
struct NieuwsLabel: View {
    let item: NieuwsItem
    var body: some View {
        HStack(spacing: 6) {
            if let icoon = item.icoon { Image(icoon).resizable().scaledToFit().frame(width: 16, height: 16) }
            Text(item.label.uppercased()).font(AppFont.body(11, .bold)).lineLimit(1)
            if item.isLive {
                Circle().fill(Color.red).frame(width: 7, height: 7).accessibilityHidden(true)
            }
        }
        .foregroundStyle(Color.black)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(.white, in: Capsule())
        .overlay(Capsule().stroke(Color.black.opacity(0.08), lineWidth: 1))
    }
}

/// The image of an item (A-Alerts image, own photo from the beheer); a colour block while loading.
struct NieuwsAfbeelding: View {
    let item: NieuwsItem
    var body: some View {
        AsyncImage(url: item.afbeelding) { fase in
            if let img = fase.image { img.resizable().scaledToFill() }
            else { LinearGradient(colors: [item.kleur, item.kleur.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing) }
        }
        .accessibilityHidden(true)
    }
}

enum NieuwsMeta {
    static func tekst(_ item: NieuwsItem) -> String {
        switch item.soort {
        case .liveblog:
            var delen = [Lf("%lld berichten", item.aantal ?? 0), "\(L("laatste")) \(NieuwsItem.wanneer(item.laatste))"]
            if item.isAfgerond { delen.append(L("afgerond")) }
            return delen.joined(separator: " · ")
        case .weer:
            return [NieuwsItem.wanneer(item.at), item.isAfgerond ? L("opgeheven") : nil].compactMap { $0 }.joined(separator: " · ")
        case .politie, .regionaal:
            return [item.plaats, NieuwsItem.wanneer(item.at), item.ookBij].compactMap { $0 }.joined(separator: " · ")
        }
    }
}

/// Article or liveblog: photo with title, the text (police / weather) or the timeline (newest on top).
struct NieuwsDetailView: View {
    let id: String
    @State private var detail: NieuwsDetail?
    @State private var fout: String?

    var body: some View {
        if let d = detail, !d.item.bronnen.isEmpty {
            NieuwsWebScherm(bronnen: d.item.bronnen)
        } else {
            artikel
        }
    }

    private var artikel: some View {
        ScrollView {
            if let d = detail {
                VStack(alignment: .leading, spacing: 18) {
                    if let weer = d.weer {
                        // Weather: like the warning on knmi.nl.
                        WeerKaart(weer: weer).padding(.horizontal).padding(.top, 8)
                    } else {
                        kop(d.item)
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        if let weer = d.weer {
                            WeerTekst(weer: weer)
                            Text(kopMeta(d.item)).font(AppFont.body(13)).foregroundStyle(.secondary)
                        }
                        if d.weer == nil, let intro = d.item.intro, !intro.isEmpty, d.item.soort != .liveblog {
                            Text(intro).font(AppFont.body(17, .semibold)).lineSpacing(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                        ForEach(d.weer == nil ? d.alineas : [], id: \.self) { a in
                            VStack(alignment: .leading, spacing: 6) {
                                if let t = a.titel, !t.isEmpty { Text(t).font(AppFont.heading(18)) }
                                Text(a.tekst).font(AppFont.body(16)).lineSpacing(5).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                            }
                        }
                        if d.item.soort == .regionaal, let url = d.item.bronUrl {
                            Link(destination: url) {
                                Label(Lf("Lees verder op %@", url.host()?.replacingOccurrences(of: "www.", with: "") ?? d.item.bronNaam), systemImage: "arrow.up.right.square.fill")
                                    .font(AppFont.body(16, .bold)).frame(maxWidth: .infinity)
                                    .padding(.vertical, 13).foregroundStyle(.white).background(Theme.red, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                        if let w = d.item.waarschuwing, d.item.soort != .politie, d.item.soort != .regionaal {
                            NavigationLink { WaarschuwingDetailView(id: w) } label: {
                                Label(d.item.soort == .weer ? L("Bekijk de weerwaarschuwing") : L("Bekijk de melding"), systemImage: "exclamationmark.triangle.fill")
                                    .font(AppFont.body(15, .semibold)).frame(maxWidth: .infinity)
                                    .padding(.vertical, 12).foregroundStyle(.white).background(d.item.kleur, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                        if !d.tijdlijn.isEmpty { tijdlijn(d) }
                        bron(d)
                    }
                    .padding(.horizontal)
                }
                .padding(.bottom, 30)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            } else if let fout {
                ContentUnavailableView(L("Bericht niet gevonden"), systemImage: "newspaper", description: Text(fout)).padding(.top, 80)
            } else {
                ProgressView().padding(.top, 120).frame(maxWidth: .infinity)
            }
        }
        .background(Color.groupedBackground)
        .navigationTitle(detail?.item.soort == .liveblog ? L("Liveblog") : L("Nieuws"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if let link = detail?.item.link {
                ToolbarItem(placement: .primaryAction) { ShareLink(item: link, subject: Text(detail?.item.titel ?? "")) }
            }
        }
        .refreshable { await laad() }
        .task(id: id) {
            await laad()
            // A running liveblog refreshes by itself.
            while !Task.isCancelled, detail?.item.isLive == true {
                try? await Task.sleep(for: .seconds(45))
                await laad()
            }
        }
    }

    private func laad() async {
        do { detail = try await P2000API.shared.nieuws(id: id); fout = nil }
        catch { if detail == nil { fout = error.localizedDescription } }
    }

    /// The image in full (16:9, never cropped) with the label, title and time below it, like the website.
    private func kop(_ item: NieuwsItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { NieuwsAfbeelding(item: item) }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            VStack(alignment: .leading, spacing: 8) {
                NieuwsLabel(item: item)
                Text(item.titel).font(AppFont.heading(24)).fixedSize(horizontal: false, vertical: true)
                Text(kopMeta(item)).font(AppFont.body(13)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }

    private func kopMeta(_ item: NieuwsItem) -> String {
        let f = item.at.formatted(.dateTime.day().month(.wide).year().hour().minute())
        switch item.soort {
        case .liveblog:
            let start = (item.start ?? item.at).formatted(.dateTime.day().month(.abbreviated).hour().minute())
            return [Lf("Gestart %@", start), item.isAfgerond ? L("afgerond") : L("loopt nog")].joined(separator: " · ")
        case .weer, .politie, .regionaal:
            return [f, item.plaats].compactMap { $0 }.joined(separator: " · ")
        }
    }

    private func tijdlijn(_ d: NieuwsDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("Tijdlijn")).font(AppFont.heading(18))
                Spacer()
                Text(L("nieuwste boven")).font(AppFont.body(12)).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(d.tijdlijn.enumerated()), id: \.element.id) { i, b in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            let kleur = b.isEigen ? Theme.red : d.item.kleur
                            Circle().fill(kleur).frame(width: 14, height: 14)
                                .overlay(Circle().stroke(kleur.opacity(0.25), lineWidth: 6)).padding(.top, 4)
                            if i < d.tijdlijn.count - 1 { Rectangle().fill(Color.secondary.opacity(0.25)).frame(width: 2).frame(maxHeight: .infinity) }
                        }
                        .frame(width: 20)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(WaarschuwingDetailView.burgernetDatum(b.at) + " · " + b.at.formatted(date: .omitted, time: .shortened))
                                    .font(AppFont.body(12)).foregroundStyle(.secondary)
                                Text(b.isEigen ? "A-Alerts" : bronNaam(b.door, item: d.item))
                                    .font(AppFont.body(11, .bold)).foregroundStyle(b.isEigen ? Theme.red : d.item.kleur)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background((b.isEigen ? Theme.red : d.item.kleur).opacity(0.12), in: Capsule())
                            }
                            if let t = b.titel, !t.isEmpty { Text(t).font(AppFont.body(15, .bold)) }
                            if !b.tekst.isEmpty {
                                Text(b.tekst).font(AppFont.body(15)).lineSpacing(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                            }
                            if let foto = b.foto {
                                AsyncImage(url: foto) { img in img.resizable().scaledToFit() } placeholder: { Color.secondary.opacity(0.12).frame(height: 160) }
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .frame(maxWidth: 520, alignment: .leading)
                            }
                            if let url = b.url {
                                Link(destination: url) {
                                    Label(url.host() ?? url.absoluteString, systemImage: "link").font(AppFont.body(14, .semibold))
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.detailCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(.bottom, i < d.tijdlijn.count - 1 ? 12 : 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func bronNaam(_ door: String, item: NieuwsItem) -> String {
        switch door {
        case "burgernet": return "Burgernet"
        case "amber", "vermistkind": return L("Politie")
        case "vnog": return "VNOG"
        default: return item.bronNaam
        }
    }

    @ViewBuilder private func bron(_ d: NieuwsDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let regel = d.item.bronRegel {
                Text(regel).font(AppFont.body(12)).foregroundStyle(.secondary)
            } else if d.item.soort == .weer {
                Text(L("Bron: KNMI.")).font(AppFont.body(12)).foregroundStyle(.secondary)
            } else {
                Text(d.item.bron == "vnog" ? L("Bron: Veiligheidsregio Noord- en Oost-Gelderland (vnog.nl). Berichten met het label A-Alerts zijn aangevuld door A-Alerts.")
                     : d.item.bron == "nlalert" ? L("Bron: NL-Alert (Rijksoverheid). Berichten met het label A-Alerts zijn aangevuld door A-Alerts.")
                     : d.item.bron == "burgernet" ? L("Bron: Burgernet. Berichten met het label A-Alerts zijn aangevuld door A-Alerts.")
                     : L("Bron: Politie, via Burgernet. Berichten met het label A-Alerts zijn aangevuld door A-Alerts."))
                    .font(AppFont.body(12)).foregroundStyle(.secondary)
            }
            if let url = d.item.bronUrl, d.item.soort != .regionaal {
                Link(destination: url) {
                    Label(d.item.soort == .politie ? L("Lees op politie.nl") : L("Bekijk de bron"), systemImage: "arrow.up.right.square")
                        .font(AppFont.body(15, .semibold))
                }
            }
        }
        .padding(.top, 6)
    }
}
