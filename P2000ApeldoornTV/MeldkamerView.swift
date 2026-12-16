import SwiftUI
import MapKit

/// The control-room screen: live map on the left, clock, today's counts and the latest alerts on the right.
struct MeldkamerView: View {
    @Environment(MeldingStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(TVSettings.self) private var tv
    /// Stookwijzer for the working area (Apple TV has no own place), refreshed every 10 minutes.
    @State private var stookTV: StookAdvies?
    @State private var toonStookTV: StookAdvies?
    @State private var position: MapCameraPosition = .region(Self.overview)
    @State private var focusGuid: String?
    @State private var tourIndex = 0
    @State private var selected: Melding?
    @State private var selectedWaarschuwing: Waarschuwing?
    @State private var sporen = HeliSporen()
    @State private var nu = Date.now
    /// Motorway view around the alert the map flew to (only while zoomed in on it), every minute.
    @State private var weg = WegBeeldStore()
    @State private var wegMPP: Double?
    @State private var dichtbij = false
    /// Visible part of the map, for the region pill of the layer Veiligheidsregio's.
    @State private var zicht: MKCoordinateRegion?
    private var waarschuwingen: WaarschuwingStore { WaarschuwingStore.shared }

    /// NL-Alert and Burgernet of the last 24 hours, between the alerts (KNMI is the bar at the top).
    private var lijst: [TVLijstItem] {
        let cutoff = Date.now.addingTimeInterval(-24 * 3600)
        let w = waarschuwingen.items.filter { $0.bron != .knmi && ($0.isActief || $0.start >= cutoff) }.map(TVLijstItem.waarschuwing)
        return (items.prefix(40).map(TVLijstItem.melding) + w).sorted { $0.datum > $1.datum }
    }
    private var knmiActief: [Waarschuwing] { waarschuwingen.items.filter { $0.bron == .knmi && $0.isActief } }

    static let apeldoorn = CLLocationCoordinate2D(latitude: 52.2112, longitude: 5.9699)
    static let overview = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 52.205, longitude: 5.95),
                                             span: MKCoordinateSpan(latitudeDelta: 0.24, longitudeDelta: 0.42))

    private var items: [Melding] { store.filtered(settings) }
    /// Layer Luchtvaart from /v1/lucht, without what /v1/helikopters already sends (a foreign trauma helicopter).
    private var luchtLijst: [Helikopter] {
        let ids = Set(HeliStore.shared.items.map(\.id))
        return LuchtStore.shared.items.filter { settings.luchtSoorten.contains($0.luchtSoort) && !ids.contains($0.id) }
    }
    /// Lifeliners, Zulu's or foreign trauma helicopters for the counter at the top.
    private func heliTelling(_ soort: String) -> [Helikopter] {
        (HeliStore.shared.items + luchtLijst.filter(\.isBuitenland)).filter { $0.luchtSoort == soort }
    }
    private var mapped: [Melding] { items.filter { $0.hasCoordinate } }
    private var layout: (pins: [MapPin], clusters: [PlaatsCluster]) { MapLayout.build(items) }

    var body: some View {
        HStack(alignment: .top, spacing: 40) {
            mapPanel
            sidePanel.frame(width: 600)
        }
        .padding(.horizontal, 60)
        .padding(.vertical, 30)
        .background(
            RadialGradient(colors: [Color(hex: 0x3A0710), Color(hex: 0x0B0B0F)], center: .topLeading, startRadius: 50, endRadius: 1400)
                .ignoresSafeArea()
        )
        .fullScreenCover(item: $selected) { m in TVDetailView(melding: m) }
        .fullScreenCover(item: $selectedWaarschuwing) { w in TVWaarschuwingDetail(waarschuwing: w) }
        .onChange(of: items.first?.guid) { _, guid in
            // A new alert: fly to it.
            guard let guid, let m = items.first(where: { $0.guid == guid }) else { return }
            fly(to: m)
        }
        .task(id: tv.autoTour) { await tour() }
    }

    // MARK: Map

    /// Hectometre signs, matrix signs, text signs and jams around the alert in focus, only while zoomed in on it.
    /// 2.1.1: KNRM stations and bridges, wildfire risk (phase label per region, phase 2 and 3 coloured) and lightning.
    @MapContentBuilder private var tvNieuweLagen: some MapContent {
        ForEach(PostenStore.shared.items.filter { ($0.soort == .knrm || $0.soort == .bruggen) && settings.laag($0.soort.laag) }) { p in
            Annotation(p.naam, coordinate: p.coordinate, anchor: .center) { PostIcon(soort: p.soort, size: 32, open: p.open) }
                .annotationTitles(.hidden)
        }
        if settings.laag(.natuurbrand), NatuurbrandStore.shared.beschikbaar {
            ForEach(VeiligheidsregioStore.shared.regios.filter { (NatuurbrandStore.shared.regio($0.nr)?.fase ?? 1) >= 2 }) { r in
                let fase = NatuurbrandStore.shared.regio(r.nr)?.fase ?? 1
                ForEach(Array(r.vlakken.enumerated()), id: \.offset) { _, ring in
                    MapPolygon(coordinates: ring).foregroundStyle(NatuurbrandInfo.kleur(fase).opacity(0.22))
                        .stroke(NatuurbrandInfo.kleur(fase).opacity(0.8), lineWidth: 2)
                }
            }
            ForEach(VeiligheidsregioStore.shared.regios.filter { NatuurbrandStore.shared.regio($0.nr) != nil }) { r in
                Annotation(r.naam, coordinate: r.labelPunt, anchor: .center) {
                    FaseBadge(fase: NatuurbrandStore.shared.regio(r.nr)?.fase ?? 1, rand: true, groot: true)
                }
                .annotationTitles(.hidden)
            }
        }
        if settings.laag(.stookwijzer) {
            ForEach(StookwijzerKaartStore.shared.vlakken) { v in
                ForEach(Array(v.ringen.enumerated()), id: \.offset) { _, ring in
                    MapPolygon(coordinates: ring).foregroundStyle(Stookwijzer.kleur(v.code).opacity(0.25))
                        .stroke(Stookwijzer.kleur(v.code).opacity(0.7), lineWidth: 1.5)
                }
            }
        }
        if settings.laag(.bliksem), let b = BliksemStore.shared.info, b.beschikbaar {
            ForEach(b.cellen) { c in
                MapPolygon(coordinates: b.vierkant(c)).foregroundStyle(BliksemInfo.kleur(minuten: c.min).opacity(0.8))
            }
        }
    }

    @MapContentBuilder private var snelwegLaag: some MapContent {
        if focusGuid != nil && dichtbij {
            SnelwegLaag(beeld: weg.beeld, schaal: 1.4, toonMatrix: settings.wegBeeldAan(.matrix), toonPalen: settings.wegBeeldAan(.hectometer),
                        meterPerPunt: wegMPP)
        }
    }

    /// Helicopters in the air, with altitude and speed (the info card of the app), at most 3, right of the alert banner.
    @ViewBuilder private var heliKaarten: some View {
        if settings.laag(.helikopters), !HeliStore.shared.items.isEmpty {
            VStack(alignment: .trailing, spacing: 10) {
                ForEach(HeliStore.shared.items.prefix(3)) { h in
                    HStack(spacing: 12) {
                        Image(h.afbeelding).resizable().scaledToFit().frame(width: 70, height: 26)
                            .scaleEffect(x: h.vliegtWest ? -1 : 1, y: 1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.naam).font(AppFont.body(18, .bold))
                            Text([h.hoogteTekst, h.opGrond ? nil : h.snelheidTekst, h.koersTekst]
                                    .compactMap { $0 }.joined(separator: " · "))
                                .font(AppFont.body(14, .regular)).foregroundStyle(.secondary)
                            if let v = h.voorspelling {
                                Text(v.tekst).font(AppFont.body(14, .semibold)).lineLimit(1)
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .frame(maxWidth: 440)
        }
    }

    /// Meldkamer (build 139): the counters, weather codes and travel times each in one row above the map, the legend
    /// in its own panel beside the map, the map itself free, the alert card at the bottom of the map only.
    private var mapPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            kaartBalk
            HStack(alignment: .top, spacing: 16) {
                if tv.legenda {
                    KaartLegenda(groot: true, breedte: 380)
                        .allowsHitTesting(false)
                }
                kaart
            }
        }
    }

    private var kaart: some View {
        ZStack(alignment: .bottomLeading) {
            let groups = layout
            Map(position: $position, interactionModes: []) {
                // Alerts without a street name: one marker per town instead of a ring of identical pins.
                // Border of the working area.
                if settings.laag(.werkgebied) {
                    ForEach(Array(Werkgebied.shared.gemeente.gebied.enumerated()), id: \.offset) { _, ring in
                        MapPolyline(coordinates: (ring + ring.prefix(1)).map { CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) })
                            .stroke(Theme.red.opacity(0.75), style: StrokeStyle(lineWidth: 3, dash: [12, 7]))
                    }
                }
                // Safety regions: only the border in the colour of the region (no fill, no labels).
                ForEach(regioLijnen) { l in
                    MapPolyline(coordinates: l.punten).stroke(l.kleur, lineWidth: 2.5)
                }
                // KNMI areas.
                if settings.laag(.knmi) {
                    ForEach(waarschuwingen.items.filter { $0.bron == .knmi && $0.isActief }) { w in
                        ForEach(Array(w.rings.enumerated()), id: \.offset) { _, ring in
                            MapPolygon(coordinates: ring).foregroundStyle(w.color.opacity(0.18)).stroke(w.color, lineWidth: 2)
                        }
                    }
                }
                // Fire, ambulance and police stations.
                ForEach(Kazernes.all.filter { k in
                    settings.laag(k.soort == .brandweer ? .kazernes : k.soort == .ambulance ? .ambulanceposten : .politiebureaus)
                }) { k in
                    Annotation(k.naam, coordinate: k.coordinate, anchor: .center) {
                        PostIcon(soort: k.soort == .brandweer ? .brandweer : k.soort == .ambulance ? .ambulance : .politie, size: 30)
                    }
                    .annotationTitles(.hidden)
                }
                // Traffic from the NDW (closures, roadworks, accidents, breakdowns, jams).
                if settings.laag(.verkeer) {
                    ForEach(VerkeerStore.shared.items.filter { $0.route.count >= 2 && settings.wegSoortAan($0.soort) }) { v in
                        MapPolyline(coordinates: v.route).stroke(v.soort.kleur, style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: v.soort == .afsluiting ? [8, 6] : []))
                    }
                    ForEach(VerkeerStore.shared.items.filter { settings.wegSoortAan($0.soort) }) { v in
                        Annotation(v.titelLokaal, coordinate: v.coordinate, anchor: .center) { VerkeerIcon(soort: v.soort, size: 34) }
                            .annotationTitles(.hidden)
                    }
                }
                if settings.laag(.flitsers) {
                    ForEach(VerkeerStore.shared.flitsers) { f in
                        Annotation("", coordinate: f.coordinate, anchor: .center) { FlitserIcon(flitser: f, size: 32) }
                            .annotationTitles(.hidden)
                    }
                }
                snelwegLaag
                tvNieuweLagen
                // Hospitals and helicopter bases.
                if settings.laag(.ziekenhuizen) || settings.laag(.helibases) {
                    ForEach(LocatieStore.shared.items.filter { settings.laag($0.isBasis ? .helibases : .ziekenhuizen) }) { l in
                        Annotation(l.naam, coordinate: l.coordinate, anchor: .center) { LocatieIcon(locatie: l, size: 28) }
                            .annotationTitles(.hidden)
                    }
                }
                ForEach(groups.clusters) { c in
                    Annotation(c.plaats, coordinate: c.coordinate, anchor: .center) {
                        ClusterMarker(cluster: c, selected: c.meldingen.contains { $0.guid == focusGuid })
                    }
                    .annotationTitles(.hidden)
                }
                ForEach(groups.pins) { pin in
                    Annotation(pin.melding.title, coordinate: pin.coordinate, anchor: .center) {
                        TVMarker(melding: pin.melding, highlighted: pin.melding.guid == focusGuid)
                    }
                    .annotationTitles(.hidden)
                }
                // Active NL-Alert areas and Burgernet calls (A-Alerts).
                ForEach(waarschuwingen.items.filter { $0.isActief && $0.bron != .knmi && settings.laag($0.bron == .nlalert ? .nlalert : $0.bron == .vnog ? .vnog : $0.isKind ? .kind : .burgernet) }) { w in
                    ForEach(Array(w.rings.enumerated()), id: \.offset) { _, ring in
                        MapPolygon(coordinates: ring).foregroundStyle(w.color.opacity(0.2)).stroke(w.color, lineWidth: 2)
                    }
                    if let c = w.coordinate {
                        Annotation(w.titel, coordinate: c, anchor: .center) { WaarschuwingMarker(waarschuwing: w) }
                            .annotationTitles(.hidden)
                    }
                }
                // Defence, coastguard, Marechaussee and the government aircraft.
                if settings.laag(.helikopters) {
                    ForEach(luchtLijst) { h in
                        Annotation(h.naam, coordinate: h.geschat(op: nu), anchor: .center) { HeliMarker(heli: h, size: 34) }
                            .annotationTitles(.hidden)
                    }
                }
                // Live trauma and police helicopters (A-Alerts).
                if settings.laag(.helikopters) {
                    // Route of the last 30 minutes behind every helicopter in the air.
                    ForEach(HeliStore.shared.items) { h in
                        let lijn = sporen.lijn(h, nu: nu)
                        if lijn.count >= 2 {
                            MapPolyline(coordinates: lijn)
                                .stroke(h.color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        }
                    }
                    // Probable destination: dashed line to the hospital or base.
                    ForEach(HeliStore.shared.items.filter { $0.voorspelling != nil }) { h in
                        if let v = h.voorspelling {
                            MapPolyline(coordinates: [h.geschat(op: nu), v.coordinate])
                                .stroke(h.color.opacity(0.75), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [4, 8]))
                        }
                    }
                    ForEach(HeliStore.shared.items) { h in
                        Annotation(h.naam, coordinate: h.geschat(op: nu), anchor: .center) {
                            HeliMarker(heli: h, size: 34)
                        }
                        .annotationTitles(.hidden)
                    }
                }
            }
            .onAppear { HeliStore.shared.start(); LuchtStore.shared.zet(settings.laag(.helikopters) && LuchtSoort.meerDanHelis(settings.luchtSoorten)) }
            .onChange(of: settings.laag(.helikopters) && LuchtSoort.meerDanHelis(settings.luchtSoorten)) { _, on in LuchtStore.shared.zet(on) }
            .task { await LocatieStore.shared.load() }
            .task(id: settings.laag(.verkeer) || settings.laag(.flitsers)) {
                while settings.laag(.verkeer) || settings.laag(.flitsers), !Task.isCancelled {
                    await VerkeerStore.shared.vernieuw()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            .onDisappear { HeliStore.shared.stop(); LuchtStore.shared.zet(false) }
            .onMapCameraChange(frequency: .onEnd) { ctx in
                dichtbij = ctx.region.span.latitudeDelta < 0.08
                zicht = ctx.region
            }
            .snelwegSchaal($wegMPP)
            .task(id: settings.laag(.regios)) { if settings.laag(.regios) { await VeiligheidsregioStore.shared.laad() } }
            .task(id: settings.laag(.knrm) || settings.laag(.bruggen)) {
                while settings.laag(.knrm) || settings.laag(.bruggen), !Task.isCancelled {
                    await PostenStore.shared.laad()
                    await PostenStore.shared.vernieuwBruggen()
                    try? await Task.sleep(for: .seconds(300))
                }
            }
            .task(id: settings.laag(.natuurbrand)) {
                guard settings.laag(.natuurbrand) else { return }
                await VeiligheidsregioStore.shared.laad()
                while settings.laag(.natuurbrand), !Task.isCancelled {
                    await NatuurbrandStore.shared.laad(force: true)
                    try? await Task.sleep(for: .seconds(1800))
                }
            }
            .task {
                while !Task.isCancelled {
                    if let a = await Stookwijzer.laad(["plaats": "Apeldoorn"]), a.beschikbaar { stookTV = a }
                    try? await Task.sleep(for: .seconds(600))
                }
            }
            .fullScreenCover(item: $toonStookTV) { a in StookVel(advies: a) { toonStookTV = nil } }
            .task(id: settings.laag(.stookwijzer)) {
                while settings.laag(.stookwijzer), !Task.isCancelled {
                    await StookwijzerKaartStore.shared.laad(force: true)
                    try? await Task.sleep(for: .seconds(900))
                }
            }
            .task(id: settings.laag(.bliksem)) {
                while settings.laag(.bliksem), !Task.isCancelled {
                    await BliksemStore.shared.laad(force: true)
                    try? await Task.sleep(for: .seconds(300))
                }
            }
            .overlay(alignment: .topTrailing) {
                // The region in the middle of the map, small in the corner.
                if settings.laag(.regios), let z = zicht, z.span.latitudeDelta < 0.35,
                   let r = VeiligheidsregioStore.shared.regio(op: z.center) {
                    RegioPil(regio: r, groot: true).padding(24)
                }
            }
            .task(id: focusGuid) {
                weg.wis()
                guard let g = focusGuid, let m = items.first(where: { $0.guid == g }), m.snelwegRelevant,
                      let lat = m.lat, let lon = m.lon else { return }
                while !Task.isCancelled {
                    await weg.laad(rond: CLLocationCoordinate2D(latitude: lat, longitude: lon), straal: 3000)
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            .task {
                while !Task.isCancelled {
                    await sporen.refresh(HeliStore.shared.items)
                    try? await Task.sleep(for: .seconds(30))
                }
            }
            .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { t in
                guard settings.laag(.helikopters), HeliStore.shared.items.contains(where: { !$0.opGrond }) else { return }
                withAnimation(.linear(duration: 2)) { nu = t }
            }
            .mapStyle(mapStyle)
            .kaartThema()
            .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 36, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 2))

            // The alert banner on the left and the helicopters on the right, side by side, so they never overlap.
            HStack(alignment: .bottom, spacing: 16) {
                if let m = items.first(where: { $0.guid == focusGuid }) ?? items.first {
                    latestCard(m).layoutPriority(1)
                }
                Spacer(minLength: 0)
                heliKaarten
            }
            .padding(28)
        }
    }

    // MARK: Rows above the map

    private var kaartBalk: some View {
        VStack(alignment: .leading, spacing: 10) {
            // One row of counters; when it does not fit, a more compact row (never two rows over each other).
            ViewThatFits(in: .horizontal) {
                tellerRij(compact: false)
                tellerRij(compact: true)
            }
            if settings.laag(.knmi), !knmiActief.isEmpty { knmiRij }
            if settings.laag(.verkeer), !VerkeerStore.shared.reistijden.isEmpty {
                ViewThatFits(in: .horizontal) {
                    reistijdRij(aantal: 4, compact: false)
                    reistijdRij(aantal: 4, compact: true)
                    reistijdRij(aantal: 2, compact: true)
                }
            }
        }
    }

    private func tellerRij(compact: Bool) -> some View {
        let dag = Date.now.addingTimeInterval(-86_400)
        let telling = { (b: Waarschuwing.Bron) -> Int in
            waarschuwingen.items.filter { $0.bron == b && (!$0.isBeeindigd || ($0.einde ?? $0.start) >= dag) }.count
        }
        return HStack(spacing: compact ? 8 : 14) {
            ForEach(Dienst.selectable) { (d: Dienst) in
                dienstTeller(d, compact: compact)
            }
            // Burgernet (always), NL-Alert, Lifeliners and Zulu's (when in the list).
            teller(Image("icon_burgernet"), telling(.burgernet), breed: false, compact: compact)
            teller(Image("icon_nlalert"), telling(.nlalert), breed: false, compact: compact)
            ForEach(["trauma", "politie", "buitenland"], id: \.self) { (soort: String) in
                heliTeller(soort, compact: compact)
            }
            Text(L("Laatste 24 uur")).font(AppFont.body(compact ? 16 : 20, .semibold))
                .padding(.horizontal, compact ? 10 : 16).padding(.vertical, compact ? 8 : 10)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .fixedSize()
    }

    private func dienstTeller(_ d: Dienst, compact: Bool) -> some View {
        HStack(spacing: compact ? 6 : 8) {
            DienstIcon(dienst: d, size: compact ? 24 : 28)
            Text("\(mapped.filter { $0.dienst == d }.count)").font(AppFont.body(compact ? 20 : 24, .bold).monospacedDigit())
        }
        .padding(.horizontal, compact ? 10 : 16).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }

    @ViewBuilder private func heliTeller(_ soort: String, compact: Bool) -> some View {
        let list = heliTelling(soort)
        if let h = list.first { teller(Image(h.afbeelding), list.count, breed: true, compact: compact) }
    }

    /// KNMI weather codes on the map.
    private var knmiRij: some View {
        HStack(spacing: 12) {
            ForEach(knmiActief) { w in
                HStack(spacing: 10) {
                    Image(systemName: w.systemImage).font(.system(size: 22, weight: .semibold))
                    Text(verbatim: "\(Waarschuwing.codeLabel(w.niveau)) · \(w.titel)").font(AppFont.body(20, .bold)).lineLimit(1)
                    if let e = w.einde { Text(Lf("tot %@", Fmt.time(e))).font(AppFont.body(18, .regular)).opacity(0.85) }
                }
                .foregroundStyle(w.onColor)
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(w.color, in: Capsule())
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Travel times on the A1 and A50 with the delay (traffic layer), in one row.
    private func reistijdRij(aantal: Int, compact: Bool) -> some View {
        HStack(spacing: compact ? 8 : 12) {
            Image(systemName: "timer").font(.system(size: compact ? 18 : 22, weight: .semibold))
            ForEach(Array(VerkeerStore.shared.reistijden.prefix(aantal))) { r in
                HStack(spacing: compact ? 6 : 8) {
                    Circle().fill(r.kleur).frame(width: 12, height: 12)
                    Text(r.kop).font(AppFont.body(compact ? 17 : 20, .semibold)).lineLimit(1)
                    Text(r.minutenTekst).font(AppFont.body(compact ? 17 : 20, .bold).monospacedDigit()).lineLimit(1)
                    if let v = r.vertragingTekst {
                        Text(v).font(AppFont.body(compact ? 17 : 20, .bold).monospacedDigit()).foregroundStyle(r.kleur).lineLimit(1)
                    }
                }
                .padding(.horizontal, compact ? 12 : 16).padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .fixedSize()
    }

    /// Layer Veiligheidsregio's on the TV: all regions (no separate choice here).
    private var regioLijnen: [TVRegioLijn] {
        guard settings.laag(.regios) else { return [] }
        return VeiligheidsregioStore.shared.regios.flatMap { r in
            r.vlakken.enumerated().map { TVRegioLijn(id: "\(r.nr)-\($0.offset)", punten: $0.element, kleur: r.kleur) }
        }
    }

    private func teller(_ img: Image, _ n: Int, breed: Bool, compact: Bool = false) -> some View {
        HStack(spacing: compact ? 6 : 8) {
            img.resizable().scaledToFit().frame(width: breed ? (compact ? 44 : 52) : (compact ? 24 : 28), height: compact ? 24 : 28)
            Text("\(n)").font(AppFont.body(compact ? 20 : 24, .bold).monospacedDigit())
        }
        .padding(.horizontal, compact ? 10 : 16).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var mapStyle: MapStyle {
        switch settings.mapType {
        case "satellite": return .imagery(elevation: .realistic)
        case "hybrid": return .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll)
        default: return .standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll)
        }
    }

    private func latestCard(_ m: Melding) -> some View {
        HStack(spacing: 22) {
            DienstIcon(dienst: m.dienst, subdienst: m.subdienst, size: 56)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    if m.isRecent { LivePill() }
                    Text(m.agoText).foregroundStyle(.secondary)
                }
                .font(AppFont.body(20, .semibold))
                Text(m.title).font(AppFont.heading(30)).lineLimit(2)
                Text(m.plaatsText).font(AppFont.body(22, .medium)).foregroundStyle(.secondary)
                if !m.prioriteitText.isEmpty {
                    Text(m.prioriteitText).font(AppFont.body(22, .semibold)).foregroundStyle(m.dienst.textColor)
                }
            }
        }
        .padding(22)
        .frame(maxWidth: 820, alignment: .leading)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 30, y: 12)
        .id(m.guid)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .animation(.spring(duration: 0.6), value: m.guid)
    }

    private func fly(to m: Melding) {
        guard let lat = m.lat, let lon = m.lon else { return }
        focusGuid = m.guid
        // Without a street the coordinate is only the town centre: show the town, not a street corner.
        withAnimation(.easeInOut(duration: 2.2)) {
            position = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                         distance: m.hasStreet ? 3200 : 9000, heading: 0, pitch: m.hasStreet ? 55 : 35))
        }
    }

    /// Automatic tour: every 12 seconds the next alert of the last 24 hours, now and then the overview.
    private func tour() async {
        guard tv.autoTour else {
            withAnimation(.easeInOut(duration: 1.5)) { position = .region(Self.overview) }
            return
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(12))
            // Each town without street names only once, so the tour doesn't keep flying to the same centre.
            var seenTowns = Set<String>()
            let list = Array(mapped.filter { $0.hasStreet || seenTowns.insert($0.plaatsNaam).inserted }.prefix(8))
            guard !list.isEmpty else { continue }
            if tourIndex >= list.count {
                tourIndex = 0
                focusGuid = nil
                withAnimation(.easeInOut(duration: 2.2)) { position = .region(Self.overview) }
            } else {
                fly(to: list[tourIndex])
                tourIndex += 1
            }
        }
    }

    // MARK: Side panel

    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 14) {
                AppMark(size: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "A-Alerts").font(AppFont.heading(28)).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 8) {
                        LiveDot(online: store.isOnline)
                        Text(store.isOnline ? L("Meldkamer · live") : L("Offline")).font(AppFont.body(18, .medium))
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 10)
                TVClock(size: 40)
            }

            let today = store.vandaag
            HStack(spacing: 12) {
                TodayTile(value: today.totaal, label: L("Vandaag"), color: Theme.red, icon: nil)
                ForEach(Dienst.selectable) { d in
                    TodayTile(value: today.perDienst[d] ?? 0, label: d == .traumaheli ? L("Lifeliner") : d.label, color: d.color, icon: d)
                }
            }

            // Stookwijzer for the working area while it is orange or red (like a KNMI code).
            if let a = stookTV, a.code == "oranje" || a.code == "rood",
               settings.waarschuwingFilter.isEmpty || settings.waarschuwingFilter.contains("stookwijzer") {
                StookBalk(advies: a, plaats: a.plaats ?? "Apeldoorn") { toonStookTV = a }
            }
            if !knmiActief.isEmpty {
                TVKnmiBalk(items: knmiActief) { selectedWaarschuwing = $0 }
            }

            Text(L("Laatste meldingen")).font(AppFont.body(22, .semibold)).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(lijst) { item in
                        switch item {
                        case .melding(let m):
                            Button { selected = m } label: { TVRow(melding: m, read: settings.isRead(m)) }
                                .buttonStyle(.card)
                        case .waarschuwing(let w):
                            Button { selectedWaarschuwing = w } label: { TVWaarschuwingRow(waarschuwing: w) }
                                .buttonStyle(.card)
                        }
                    }
                    if items.isEmpty {
                        Text(L("Geen meldingen in de laatste 24 uur"))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 6)
            }
            .scrollClipDisabled()
        }
    }
}

// MARK: - Building blocks

struct TVMarker: View {
    let melding: Melding
    var highlighted: Bool
    @State private var pulse = false

    var body: some View {
        ZStack {
            if highlighted || melding.isRecent {
                Circle()
                    .stroke(melding.dienst.color, lineWidth: 4)
                    .frame(width: 60, height: 60)
                    .scaleEffect(pulse ? 2.4 : 0.6)
                    .opacity(pulse ? 0 : 0.9)
                    .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulse)
                    .onAppear { pulse = true }
            }
            DienstMarker(dienst: melding.dienst, subdienst: melding.subdienst, size: highlighted ? 86 : 58)
                .shadow(color: .black.opacity(0.4), radius: 6, y: 4)
                .animation(.spring(duration: 0.5), value: highlighted)
        }
    }
}

struct LivePill: View {
    @State private var blink = false
    var body: some View {
        Text("LIVE")
            .font(AppFont.heading(14))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Theme.red, in: Capsule())
            .foregroundStyle(.white)
            .opacity(blink ? 0.55 : 1)
            .animation(.easeInOut(duration: 0.7).repeatForever(), value: blink)
            .onAppear { blink = true }
    }
}

struct TodayTile: View {
    let value: Int
    let label: String
    let color: Color
    let icon: Dienst?

    var body: some View {
        VStack(spacing: 6) {
            if let icon { DienstIcon(dienst: icon, size: 26) } else {
                Image(systemName: "calendar").font(.system(size: 22)).foregroundStyle(color).frame(height: 26)
            }
            Text("\(value)").font(AppFont.heading(32).monospacedDigit()).contentTransition(.numericText())
            Text(label).font(AppFont.body(15, .semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct TVRow: View {
    let melding: Melding
    let read: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            DienstIcon(dienst: melding.dienst, subdienst: melding.subdienst, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 10) {
                    if melding.isRecent { LivePill() }
                    Text("\(melding.agoText) · \(melding.datum.formatted(date: .omitted, time: .shortened))")
                        .font(AppFont.body(16, .regular)).foregroundStyle(.secondary)
                }
                Text(melding.title).font(AppFont.body(22, .semibold)).lineLimit(2)
                Text(melding.plaatsText).font(AppFont.body(16, .regular)).foregroundStyle(.secondary)
                if !melding.prioriteitText.isEmpty {
                    Text(melding.prioriteitText).font(AppFont.body(16, .semibold)).foregroundStyle(melding.dienst.textColor).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(read ? 0.6 : 1)
    }
}

/// One border line of the layer Veiligheidsregio's.
struct TVRegioLijn: Identifiable {
    let id: String
    let punten: [CLLocationCoordinate2D]
    let kleur: Color
}
