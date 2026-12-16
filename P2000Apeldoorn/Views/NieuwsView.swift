import SwiftUI

/// Tab Actueel (2.1.1, was Nieuws): police news about our places, 112 Nieuws, weather articles and liveblogs (30 days),
/// with traffic near you (accidents, closures, jams, breakdowns from /v1/verkeer) sorted in by time. Newest first.
struct NieuwsView: View {
    @Environment(Router.self) private var router
    @Environment(AppSettings.self) private var settings
    @State private var store = NieuwsStore.shared
    @State private var filter: NieuwsItem.Soort?
    /// Filter button "Verkeer": only the traffic items.
    @State private var alleenVerkeer = false
    @State private var verkeerItems: [VerkeerItem] = []
    @State private var gekozenVerkeer: VerkeerItem?
    @State private var stook = StookwijzerInstelling.shared
    @State private var toonStook: StookAdvies?
    @State private var pad: [String] = []
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// 2.1.1: official messages (police news, missing persons, wanted, witness appeals, safety region).
    @State private var officieel = OfficieleBerichtenStore.shared
    /// Filter button of one group of official messages (Vermissingen, Opsporing …).
    @State private var berichtGroep: BerichtGroep?
    /// Opened from a push (`bericht`): the message page.
    @State private var pushBericht: OfficieelBericht?

    private var verkeer: [VerkeerItem] { ActueelVerkeer.filter(settings, verkeerItems) }
    /// Official messages that are not already in the news list.
    private var berichten: [OfficieelBericht] { officieel.nieuw(naast: store.items) }
    private var zichtbaar: [ActueelRij] {
        if alleenVerkeer { return ActueelRegel.lijst(nieuws: [], verkeer: verkeer).map(ActueelRij.regel) }
        if let g = berichtGroep { return berichten.filter { BerichtGroep.van($0) == g }.map(ActueelRij.bericht) }
        if filter == .politie {
            return ActueelRij.lijst(nieuws: store.items.filter { $0.hoortBij(.politie) }, berichten: berichten.filter { BerichtGroep.van($0) == .politie })
        }
        if filter != nil { return store.items.filter { $0.hoortBij(filter) }.map { .regel(.nieuws($0)) } }
        // "Alles": news, liveblogs and the official messages; traffic only under the button Verkeer.
        return ActueelRij.lijst(nieuws: store.items, berichten: berichten)
    }

    var body: some View {
        NavigationStack(path: $pad) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    chips
                    // Stookwijzer for your place (on in Instellingen › Waarschuwingen): only at code orange or red, under Alles and Weer, not under Verkeer.
                    if stook.aan, let a = stook.advies, a.code == "oranje" || a.code == "rood", !alleenVerkeer, filter == nil || filter == .weer {
                        Button { toonStook = a } label: { StookKaartje(advies: a, plaats: stook.plaatsNaam) }
                            .buttonStyle(.plain)
                    }
                    if store.loading && store.items.isEmpty && verkeer.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                    } else if let fout = store.error, store.items.isEmpty, verkeer.isEmpty {
                        ContentUnavailableView(L("Nieuws laden mislukt"), systemImage: "wifi.exclamationmark", description: Text(fout))
                    } else if zichtbaar.isEmpty {
                        ContentUnavailableView(L("Geen nieuws"), systemImage: "newspaper", description: Text(L("Er is nu geen nieuws in deze categorie.")))
                    } else if sizeClass == .regular {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 16)], spacing: 16) {
                            ForEach(zichtbaar) { regel in kaart(regel, groot: true) }
                        }
                    } else {
                        ForEach(Array(zichtbaar.enumerated()), id: \.element.id) { i, regel in kaart(regel, groot: i == 0) }
                    }
                    Text(L("Politieberichten: bron politie.nl, afbeeldingen zijn stockfoto's. Regionaal nieuws: 112 Nieuws, met hun eigen foto's. Verkeer: NDW."))
                        .font(AppFont.body(11)).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.top, 6)
                    if !berichten.isEmpty {
                        Text(L("Vermissingen, opsporing, getuigenoproepen en berichten van de veiligheidsregio: officiële bronnen, met de foto van de bron en een link naar het oorspronkelijke bericht."))
                            .font(AppFont.body(11)).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    }
                }
                .padding()
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            .background(Color.groupedBackground)
            .navigationTitle(L("Actueel"))
            .navigationDestination(for: String.self) { id in
                // Regional news: the source's own article, in the app.
                if let item = store.items.first(where: { $0.id == id }), !item.bronnen.isEmpty {
                    NieuwsWebScherm(bronnen: item.bronnen)
                } else {
                    NieuwsDetailView(id: id)
                }
            }
            .sheet(item: $toonStook) { a in
                StookVel(advies: a) { toonStook = nil }
                    .presentationDetents([.medium, .large])
            }
            .sheet(item: $gekozenVerkeer) { item in
                ScrollView { VerkeerDetail(item: item) }
                    .presentationDetents([.height(320), .large])
            }
            .refreshable { await laad(force: true) }
            .task {
                await laad(force: false)
                openUitRouter()
                // Refresh while the tab is open (liveblogs move up with each new message).
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(120))
                    await laad(force: true)
                }
            }
            .onChange(of: router.nieuwsOpen) { _, _ in openUitRouter() }
            .navigationDestination(item: $pushBericht) { BerichtDetailView(bericht: $0) }
            .task(id: router.berichtOpen) { await openBerichtUitRouter() }
        }
    }

    private func laad(force: Bool) async {
        await store.load(force: force)
        await officieel.laad(force: force)
        if stook.aan { await stook.vernieuw() }
        if let lijst = await VerkeerStore.shared.laadBuurt() { verkeerItems = lijst }
    }

    /// An article opens its page (as before); traffic opens the traffic details, as on the map; an official message its own page.
    @ViewBuilder private func kaart(_ rij: ActueelRij, groot: Bool) -> some View {
        switch rij {
        case .regel(let regel): kaart(regel, groot: groot)
        case .bericht(let b):
            NavigationLink { BerichtDetailView(bericht: b) } label: {
                if groot { BerichtHeroCard(bericht: b, hoogte: 230) } else { BerichtRij(bericht: b) }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private func kaart(_ regel: ActueelRegel, groot: Bool) -> some View {
        switch regel {
        case .nieuws(let item):
            NavigationLink(value: item.id) {
                if groot { NieuwsHeroCard(item: item, hoogte: 230) } else { NieuwsRij(item: item) }
            }
            .buttonStyle(.plain)
        case .verkeer(let v):
            Button { gekozenVerkeer = v } label: {
                if groot { VerkeerHeroCard(item: v, hoogte: 230) } else { VerkeerRij(item: v) }
            }
            .buttonStyle(.plain)
        }
    }

    /// A push of an official message: from the list when it is there, else fetched (nothing when it was withdrawn).
    private func openBerichtUitRouter() async {
        guard let id = router.berichtOpen else { return }
        router.berichtOpen = nil
        var gevonden = officieel.items.first(where: { $0.id == id })
        if gevonden == nil { gevonden = await P2000API.shared.officieelBericht(id: id) }
        if let b = gevonden {
            pad = []
            pushBericht = b
        }
    }

    private func openUitRouter() {
        guard let id = router.nieuwsOpen else { return }
        router.nieuwsOpen = nil
        pad = [id]
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(L("Alles"), nil)
                // Only the categories that have something now (2.1.1); "Alles" always.
                if heeft(.liveblog) { chip(L("Liveblogs"), .liveblog) }
                if heeft(.politie) || berichten.contains(where: { BerichtGroep.van($0) == .politie }) { chip(L("Politie"), .politie) }
                ForEach([BerichtGroep.vermissing, .opsporing, .getuigen, .regio], id: \.self) { g in
                    if berichten.contains(where: { BerichtGroep.van($0) == g }) { groepChip(g) }
                }
                if heeft(.regionaal) { chip(L("Regio"), .regionaal) }
                if heeft(.weer) { chip(L("Weer"), .weer) }
                if !verkeer.isEmpty { chip(L("Verkeer"), nil, verkeer: true) }
            }
        }
        .onChange(of: store.items.map(\.id) + verkeer.map(\.id) + berichten.map(\.id)) { _, _ in
            // The chosen category is empty now: back to Alles.
            if let f = filter, !heeft(f), !(f == .politie && berichten.contains { BerichtGroep.van($0) == .politie }) { filter = nil }
            if alleenVerkeer, verkeer.isEmpty { alleenVerkeer = false }
            if let g = berichtGroep, !berichten.contains(where: { BerichtGroep.van($0) == g }) { berichtGroep = nil }
        }
    }

    private func heeft(_ soort: NieuwsItem.Soort) -> Bool {
        store.items.contains { $0.hoortBij(soort) }
    }

    private func groepChip(_ g: BerichtGroep) -> some View {
        let aan = berichtGroep == g
        return Button { withAnimation(.snappy) { filter = nil; alleenVerkeer = false; berichtGroep = g } } label: {
            Text(g.titel).font(AppFont.body(14, .semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(aan ? Color.white : Color.primary)
                .background(aan ? Theme.red : Color.detailCard, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(aan ? .isSelected : [])
    }

    private func chip(_ titel: String, _ soort: NieuwsItem.Soort?, verkeer: Bool = false) -> some View {
        let aan = verkeer ? alleenVerkeer : (!alleenVerkeer && berichtGroep == nil && filter == soort)
        return Button { withAnimation(.snappy) { filter = soort; alleenVerkeer = verkeer; berichtGroep = nil } } label: {
            Text(titel).font(AppFont.body(14, .semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(aan ? Color.white : Color.primary)
                .background(aan ? Theme.red : Color.detailCard, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(aan ? .isSelected : [])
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
    /// In the Actueel list: for 112 Nieuws the original photo (bron_foto) when the server sends it.
    var lijst = false
    var body: some View {
        if item.isStookwijzer {
            // Stookwijzer news (code red): its own banner, in the style of the others.
            Image("banner_stookwijzer").resizable().scaledToFill().accessibilityHidden(true)
        } else {
            foto
        }
    }

    private var foto: some View {
        AsyncImage(url: lijst ? item.lijstFoto : item.afbeelding) { fase in
            if let img = fase.image { img.resizable().scaledToFill() }
            else { LinearGradient(colors: [item.kleur, item.kleur.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing) }
        }
        .accessibilityHidden(true)
    }
}

struct NieuwsHeroCard: View {
    let item: NieuwsItem
    var hoogte: CGFloat = 230
    var body: some View {
        // The photo is an overlay of a fixed-size frame: a wide photo (scaledToFill) can then never make the card wider than the screen.
        Color.clear
            .frame(maxWidth: .infinity).frame(height: hoogte)
            .overlay { NieuwsAfbeelding(item: item, lijst: true) }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .topTrailing) {
                if let credit = item.lijstFotoCredit {
                    Text(Lf("Foto: %@", credit)).font(AppFont.body(10, .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(10)
                }
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    NieuwsLabel(item: item)
                    Text(item.titel).font(AppFont.heading(20)).foregroundStyle(.white).lineLimit(3).multilineTextAlignment(.leading)
                    Text(NieuwsMeta.tekst(item)).font(AppFont.body(12)).foregroundStyle(.white.opacity(0.85))
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct NieuwsRij: View {
    let item: NieuwsItem
    var body: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: 128, height: 72) // 16:9, like every news image (1200x675): never cropped
                .overlay { NieuwsAfbeelding(item: item, lijst: true) }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(item.label).font(AppFont.body(11, .bold)).foregroundStyle(item.kleur).lineLimit(1)
                Text(item.titel).font(AppFont.body(15, .semibold)).lineLimit(3).multilineTextAlignment(.leading).foregroundStyle(.primary)
                if item.soort == .regionaal || item.soort == .politie, let intro = item.intro, !intro.isEmpty {
                    Text(intro).font(AppFont.body(13)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
                Text(NieuwsMeta.tekst(item)).font(AppFont.body(12)).foregroundStyle(.secondary)
                if let credit = item.lijstFotoCredit {
                    Text(Lf("Foto: %@", credit)).font(AppFont.body(10)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.detailCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Traffic in Actueel: the banner of its kind (VerkeerBeeld), or a block in its colour with the map icon.
struct VerkeerAfbeelding: View {
    let item: VerkeerItem
    var iconGrootte: CGFloat = 34
    var iconOffset: CGFloat = 0
    var body: some View { VerkeerBeeld(item: item, iconGrootte: iconGrootte, iconOffset: iconOffset) }
}

/// Small pill on the block: "Verkeer · Ongeval".
private struct VerkeerLabel: View {
    let item: VerkeerItem
    var body: some View {
        Text(verbatim: "\(L("Verkeer")) · \(item.soort.label)".uppercased()).font(AppFont.body(11, .bold)).lineLimit(1)
            .foregroundStyle(Color.black)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(.white, in: Capsule())
            .overlay(Capsule().stroke(Color.black.opacity(0.08), lineWidth: 1))
    }
}

enum VerkeerMeta {
    /// "A1 richting Amersfoort · Apeldoorn · 12 min geleden"
    static func tekst(_ v: VerkeerItem) -> String {
        [ActueelVerkeer.regel(v), v.startDatum.map(NieuwsItem.wanneer)].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }
}

/// Traffic in the style of NieuwsHeroCard.
struct VerkeerHeroCard: View {
    let item: VerkeerItem
    var hoogte: CGFloat = 230
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity).frame(height: hoogte)
            .overlay { VerkeerAfbeelding(item: item, iconGrootte: 64, iconOffset: -30) }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    VerkeerLabel(item: item)
                    Text(item.titelLokaal).font(AppFont.heading(20)).foregroundStyle(.white).lineLimit(3).multilineTextAlignment(.leading)
                    Text(VerkeerMeta.tekst(item)).font(AppFont.body(12)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Traffic in the style of NieuwsRij.
struct VerkeerRij: View {
    let item: VerkeerItem
    var body: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: 128, height: 72)
                .overlay { VerkeerAfbeelding(item: item) }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "\(L("Verkeer")) · \(item.soort.label)").font(AppFont.body(11, .bold)).foregroundStyle(item.soort.kleur).lineLimit(1)
                Text(item.titelLokaal).font(AppFont.body(15, .semibold)).lineLimit(3).multilineTextAlignment(.leading).foregroundStyle(.primary)
                Text(VerkeerMeta.tekst(item)).font(AppFont.body(12)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.detailCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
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

/// A row in Actueel: an article or traffic (as before) or an official message (2.1.1).
enum ActueelRij: Identifiable {
    case regel(ActueelRegel)
    case bericht(OfficieelBericht)

    var id: String {
        switch self {
        case .regel(let r): return r.id
        case .bericht(let b): return "o:\(b.id)"
        }
    }

    var datum: Date {
        switch self {
        case .regel(let r): return r.datum
        case .bericht(let b): return b.laatste
        }
    }

    /// The news in server order with the official messages sorted in by time (without messages: exactly as before).
    static func lijst(nieuws: [NieuwsItem], berichten: [OfficieelBericht]) -> [ActueelRij] {
        let regels = nieuws.map { ActueelRij.regel(.nieuws($0)) }
        guard !berichten.isEmpty else { return regels }
        return (regels + berichten.map(ActueelRij.bericht)).sorted { $0.datum > $1.datum }
    }
}
