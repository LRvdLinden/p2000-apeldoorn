import SwiftUI
import MapKit

/// "Kaart": recent alerts with the website's marker pins, plus layers for NL-Alert, Burgernet,
/// KNMI areas, the working-area border, stations and live helicopters (each can be switched on or off).
struct MapScreen: View {
    @Environment(MeldingStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(WaarschuwingStore.self) private var waarschuwingen

    /// The map opens on the last 6 hours. Map only (Filter kaart); the fixed filters stay in Instellingen › Filteren.
    @State private var range: KaartPeriode = .uur6
    /// Filter kaart: services (and KNRM/bridges) shown on the map, and priority.
    @State private var zichtbareSub: Set<String> = ["knrm", "brug"]
    @State private var kaartPrio: KaartPrioriteit = .alles
    @State private var showFilter = false
    @State private var showLegenda = false
    @State private var showOpties = false
    @State private var is3D = false
    @State private var selected: Melding?
    @State private var selectedCluster: PlaatsCluster?
    /// The group that is fanned out on the map (tap on a ring with a number).
    @State private var openGroep: String?
    @State private var selectedHeli: Helikopter.ID?
    @State private var selectedKazerne: Kazerne?
    /// A post without figures from the server (KNRM, bridge, a post without a post page).
    @State private var selectedPost: Post?
    @State private var posten = PostenStore.shared
    @State private var natuurbrand = NatuurbrandStore.shared
    @State private var bliksem = BliksemStore.shared
    @State private var gekozenNatuurbrand: NatuurbrandKeuze?
    @State private var stook = StookwijzerKaartStore.shared
    @State private var gekozenStook: StookAdvies?
    @State private var openedWaarschuwing: WaarschuwingRef?
    @State private var position: MapCameraPosition = .region(MapScreen.apeldoorn)
    @State private var visibleDiensten: Set<Dienst> = Set(Dienst.selectable)
    @State private var showLagen = false
    @State private var helis = HeliStore.shared
    @State private var lucht = LuchtStore.shared
    @State private var volgen = false
    /// Route trail and flights of the selected helicopter.
    @State private var spoor = HeliSpoorStore()
    /// Clock for the smooth (dead-reckoned) helicopter positions.
    @State private var nu = Date.now
    @State private var locaties = LocatieStore.shared
    @State private var selectedLocatie: Locatie?
    @Environment(\.colorScheme) private var colorScheme
    @State private var radar = RadarStore.shared
    @State private var verkeer = VerkeerStore.shared
    @State private var weerNL = WeerNLStore.shared
    /// The visible part of the map: with all of the Netherlands only the traffic icons in view are drawn (lines everywhere).
    @State private var zicht: MKCoordinateRegion?
    @State private var selectedVerkeer: VerkeerItem?
    @State private var selectedFlitser: Flitser?
    @State private var toonReistijden = false
    /// Motorway view (hectometre signs, matrix signs, text signs, jams) when zoomed in far, with the traffic layer on.
    @State private var wegBeeld = WegBeeldStore()
    /// Scale of the map for thinning out the motorway signs (build 139).
    @State private var wegMPP: Double?
    @State private var selectedWeg: WegSelectie?
    /// Heading of the map camera, so the signs stay in line with the road when the map turns.
    @State private var kaartHeading: Double = 0
    /// Bumped on every camera move while the rain radar is on, so its image follows the map.
    @State private var cameraTeller = 0
    /// Long press on the map: make a helicopter zone or plan a route there.
    @State private var langGedrukt: CLLocationCoordinate2D?
    @State private var nieuweZone: HeliZone?

    static let apeldoorn = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: Config.center.lat, longitude: Config.center.lon),
                                              span: MKCoordinateSpan(latitudeDelta: 0.15, longitudeDelta: 0.15))

    private var cutoff: Date { range.interval.van }
    private var einde: Date { range.interval.tot }

    /// The map filter of the alerts: period, service (KNRM and bridges apart), priority.
    private func inKaartFilter(_ m: Melding) -> Bool {
        guard m.datum >= cutoff, m.datum <= einde else { return false }
        if let sub = m.subdienst, sub == "knrm" || sub == "brug" {
            guard zichtbareSub.contains(sub) else { return false }
        } else if !(visibleDiensten.contains(m.dienst) || !Dienst.selectable.contains(m.dienst)) {
            return false
        }
        return kaartPrio.past(m)
    }

    /// Alerts on the map now (for the count in Filter kaart).
    private var aantalOpKaart: Int {
        guard settings.laag(.p2000) else { return 0 }
        return store.meldingen.filter { $0.hasCoordinate && inKaartFilter($0) && settings.matchesList($0) }.count
    }

    /// "Laatste 6 uur · alle diensten"
    private var filterTekst: String {
        let alleDiensten = visibleDiensten.isSuperset(of: Dienst.selectable) && zichtbareSub.count == 2
        var delen = [range.lang, alleDiensten ? L("alle diensten") : Lf("%lld diensten", visibleDiensten.count + zichtbareSub.count)]
        if kaartPrio != .alles { delen.append(kaartPrio.label) }
        return delen.joined(separator: " · ")
    }

    /// Alerts with a street get their own pin; alerts with only a town name are grouped into one marker per town.
    private var layout: (pins: [MapPin], clusters: [PlaatsCluster]) {
        guard settings.laag(.p2000) else { return ([], []) }
        return MapLayout.build(store.meldingen.filter { inKaartFilter($0) && settings.matchesList($0) }, samenvoegen: settings.kaartSamenvoegen)
    }

    /// NL-Alert and Burgernet within the period (or still active), KNMI while it applies.
    private var zichtbareWaarschuwingen: [Waarschuwing] {
        let cutoff = cutoff
        return waarschuwingen.items.filter { w in
            switch w.bron {
            case .nlalert: guard settings.laag(.nlalert) else { return false }
            case .burgernet: guard settings.laag(.burgernet) else { return false }
            case .amber, .vermistkind: guard settings.laag(.kind), w.coordinate != nil else { return false }
            // VNOG: only with a known spot (the linked P2000 incident or the street); never a made-up one.
            case .vnog: guard settings.laag(.vnog), w.coordinate != nil else { return false }
            case .knmi: guard settings.laag(.knmi), !w.isBeeindigd else { return false }
            }
            guard w.start <= einde, !w.isBeeindigd || (w.einde ?? w.start) >= cutoff else { return false }
            return settings.matchesList(w)
        }
    }

    /// Layer Luchtvaart: only the kinds chosen in the map options.
    private var heliLijst: [Helikopter] { helis.items.filter { settings.luchtSoorten.contains($0.luchtSoort) } }
    /// From /v1/lucht; an aircraft that /v1/helikopters also sends (a foreign trauma helicopter) is drawn only once.
    private var luchtLijst: [Helikopter] {
        let ids = Set(helis.items.map(\.id))
        return lucht.items.filter { settings.luchtSoorten.contains($0.luchtSoort) && !ids.contains($0.id) }
    }
    /// The pill "Defensie": defence, NAVO, coastguard, Marechaussee and government, not the foreign trauma helicopters.
    private var defensieLijst: [Helikopter] { luchtLijst.filter { !$0.isBuitenland } }
    private var luchtAan: Bool { settings.laag(.helikopters) && LuchtSoort.meerDanHelis(settings.luchtSoorten) }
    private var heli: Helikopter? { selectedHeli.flatMap { id in helis.items.first { $0.id == id } ?? lucht.items.first { $0.id == id } } }

    /// "Volg Lifeliner 3 op de kaart" from an alert: helicopter layer on, select it and follow it.
    private func volgGevraagd() {
        guard let id = Router.shared.volgHeli else { return }
        Router.shared.volgHeli = nil
        if !settings.laag(.helikopters) { settings.setLaag(.helikopters, true) }
        selected = nil; selectedKazerne = nil; selectedPost = nil
        selectedHeli = id
        volgen = true
        if let h = helis.items.first(where: { $0.id == id }) {
            withAnimation { position = .region(MKCoordinateRegion(center: h.coordinate, latitudinalMeters: 15000, longitudinalMeters: 15000)) }
        } else {
            Task { await helis.refresh(); if let h = helis.items.first(where: { $0.id == id }) { withAnimation { position = .region(MKCoordinateRegion(center: h.coordinate, latitudinalMeters: 15000, longitudinalMeters: 15000)) } } }
        }
    }

    var body: some View {
        NavigationStack {
            let groups = layout
            let ws = zichtbareWaarschuwingen
            let samen = MapLayout.metWaarschuwingen(groups, ws)
            MapReader { proxy in
            Map(position: $position) {
                werkgebiedLaag
                regioLaag
                regiosLaag
                weerNLLaag
                gebiedenLaag(ws)
                nieuweLagen
                kazernesLaag
                verkeerLaag
                snelwegLaag
                ziekenhuizenLaag
                meldingenLaag((samen.pins, samen.clusters))
                waarschuwingMarkers(samen.los)
                radiusLaag
                helikoptersLaag
                luchtLaag
                UserAnnotation()
            }
            .mapStyle(MapStyleSetting.style(for: settings))
            .kaartThema()
            .mapControls {
                // My location and 3D are own buttons in the row at the top; the compass shows when the map is turned.
                MapCompass()
                MapScaleView()
            }
            .overlay {
                if settings.laag(.buienradar) { RadarOverlay(proxy: proxy, camera: cameraTeller) }
            }
            .overlay(alignment: .topLeading) {
                if showLegenda {
                    KaartLegenda(diensten: visibleDiensten, sub: zichtbareSub) { withAnimation { showLegenda = false } }
                        .padding(.leading, 12).padding(.top, 170)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
                }
            }
            .onMapCameraChange(frequency: .continuous) { ctx in
                if settings.laag(.buienradar) { cameraTeller &+= 1 }
                if wegBBox != nil, !wegBeeld.beeld.isLeeg, abs(ctx.camera.heading - kaartHeading) > 0.5 { kaartHeading = ctx.camera.heading }
            }
            .onMapCameraChange(frequency: .onEnd) { ctx in
                zicht = ctx.region
                kaartHeading = ctx.camera.heading
            }
            .snelwegSchaal($wegMPP)
            #if !os(tvOS)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.6)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .onEnded { v in
                        if case .second(true, let drag?) = v, let c = proxy.convert(drag.location, from: .local) { langGedrukt = c }
                    }
            )
            #endif
            }
            .confirmationDialog(L("Deze plek"), isPresented: Binding(get: { langGedrukt != nil }, set: { if !$0 { langGedrukt = nil } }), titleVisibility: .visible) {
                if let c = langGedrukt {
                    if settings.heliZones.count < HeliZone.maximum {
                        Button(L("Maak hier een heli-zone")) {
                            nieuweZone = HeliZone(naam: settings.heliZones.isEmpty ? L("Thuis") : Lf("Zone %lld", settings.heliZones.count + 1),
                                                  lat: (c.latitude * 1e4).rounded() / 1e4, lon: (c.longitude * 1e4).rounded() / 1e4)
                        }
                    }
                    Button(L("Route hierheen in Apple Kaarten")) {
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: c))
                        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
                    }
                }
                Button(L("Annuleer"), role: .cancel) { langGedrukt = nil }
            }
            .sheet(item: $nieuweZone) { zone in
                NavigationStack {
                    HeliZoneEditor(zone: zone, isNieuw: true) { z in
                        if settings.heliZones.count < HeliZone.maximum { settings.heliZones.append(z) }
                        nieuweZone = nil
                    }
                }
            }
            // Traffic and speed cameras: every minute while one of the two layers is on.
            .task(id: "\(settings.laag(.verkeer) || settings.laag(.flitsers))\(settings.laag(.verkeerNL))") {
                while settings.laag(.verkeer) || settings.laag(.flitsers), !Task.isCancelled {
                    await verkeer.vernieuw(landelijk: settings.laag(.verkeer) && settings.laag(.verkeerNL))
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            // KNMI codes in all of the Netherlands: every 5 minutes while that layer is on.
            .task(id: settings.laag(.knmiNL)) {
                while settings.laag(.knmiNL), !Task.isCancelled {
                    await weerNL.vernieuw()
                    try? await Task.sleep(for: .seconds(300))
                }
            }
            .sheet(item: $selectedVerkeer) { item in
                ScrollView { VerkeerDetail(item: item) }
                    .presentationDetents([.height(320), .large])
            }
            // Motorway view: every minute while zoomed in far (and again after moving the map).
            .task(id: wegBBox) {
                guard let b = wegBBox else { wegBeeld.wis(); return }
                while !Task.isCancelled {
                    await wegBeeld.laad(bbox: b)
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            .sheet(item: $selectedWeg) { s in
                ScrollView { WegInfoView(selectie: s, bijgewerkt: wegBeeld.beeld.bijgewerkt) }
                    .presentationDetents([.height(320), .large])
            }
            .sheet(item: $selectedFlitser) { f in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        FlitserIcon(flitser: f, size: 40)
                        Text(f.isTraject ? L("Trajectcontrole") : L("Flitser")).font(AppFont.heading(20))
                    }
                    if let m = f.max { Text(Lf("Max. %lld km/u", m)).font(AppFont.body(16, .semibold)) }
                    Text(L("Vaste flitser uit OpenStreetMap. Mobiele controles staan in geen enkele open bron.")).font(AppFont.body(13)).foregroundStyle(.secondary)
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .presentationDetents([.height(200)])
            }
            // Posts (daily), bridges (every 3 minutes), wildfire risk (hourly) and lightning (every 5 minutes) while on.
            .task(id: KaartLaag.posten.filter { settings.laag($0) }.map(\.rawValue).joined()) {
                guard KaartLaag.posten.contains(where: { $0 != .helibases && settings.laag($0) }) else { return }
                await posten.laad()
                while settings.laag(.bruggen), !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(180))
                    await posten.vernieuwBruggen()
                }
            }
            .task(id: settings.laag(.natuurbrand)) {
                guard settings.laag(.natuurbrand) else { return }
                await VeiligheidsregioStore.shared.laad()
                while settings.laag(.natuurbrand), !Task.isCancelled {
                    await natuurbrand.laad()
                    try? await Task.sleep(for: .seconds(1800))
                }
            }
            .task(id: settings.laag(.bliksem) || settings.laag(.buienradar)) {
                if settings.laag(.bliksem) || settings.laag(.buienradar) { await VeiligheidsregioStore.shared.laad() }
                while settings.laag(.bliksem), !Task.isCancelled {
                    await bliksem.laad(force: true)
                    try? await Task.sleep(for: .seconds(300))
                }
            }
            .task(id: settings.laag(.stookwijzer)) {
                while settings.laag(.stookwijzer), !Task.isCancelled {
                    await stook.laad(force: true)
                    try? await Task.sleep(for: .seconds(900))
                }
            }
            .sheet(item: $gekozenStook) { a in
                StookVel(advies: a) { gekozenStook = nil }
                    .presentationDetents([.medium, .large])
            }
            .sheet(item: $gekozenNatuurbrand) { k in
                NatuurbrandVel(keuze: k) { gekozenNatuurbrand = nil }
                    .presentationDetents([.medium, .large])
            }
            .task(id: settings.laag(.buienradar)) {
                while settings.laag(.buienradar), !Task.isCancelled {
                    await radar.vernieuw()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            .safeAreaInset(edge: .top) { controls }
            .safeAreaInset(edge: .bottom) { onderkaart }
            .sheet(item: $selectedCluster) { cluster in
                ClusterSheet(cluster: cluster)
                    .presentationDetents([.medium, .large])
            }
            .sheet(item: $openedWaarschuwing) { ref in
                NavigationStack { WaarschuwingDetailView(id: ref.id) }
            }
            .sheet(isPresented: $showLagen) {
                KaartLagenView()
                    .presentationDetents([.medium, .large])
            }
            .navigationTitle(L("Kaart"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            #endif
            .toolbar {
                // "Live": connected to the server or not (Kaartopties and the period moved onto the map, 2.1.1).
                ToolbarItem(placement: .navigation) {
                    LivePil(online: store.isOnline)
                }
            }
            .sheet(isPresented: $showFilter) {
                KaartFilterVel(periode: $range, diensten: $visibleDiensten, sub: $zichtbareSub, prio: $kaartPrio, aantal: aantalOpKaart)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showOpties) {
                KaartOptiesVel(terug: { withAnimation { position = .region(Self.apeldoorn) } },
                               lagen: { showOpties = false; Task { try? await Task.sleep(for: .milliseconds(450)); showLagen = true } })
                    .presentationDetents([.medium, .large])
            }
            .onAppear { helis.start(); lucht.zet(luchtAan); volgGevraagd() }
            .onChange(of: luchtAan) { _, on in
                lucht.zet(on)
                if !on, selectedHeli?.hasPrefix("lucht-") == true { selectedHeli = nil }
            }
            .task { await locaties.load() }
            .task(id: settings.laag(.regio)) { if settings.laag(.regio) { await RegioStore.shared.laad() } }
            .task(id: settings.laag(.regios)) { if settings.laag(.regios) { await VeiligheidsregioStore.shared.laad() } }
            .onChange(of: Router.shared.volgHeli) { _, _ in volgGevraagd() }
            // Following a helicopter: the camera moves along with every new position, until the user moves the map.
            .onChange(of: heli?.lat) { _, _ in
                guard volgen, let h = heli else { return }
                withAnimation(.easeInOut(duration: 1)) { position = .region(MKCoordinateRegion(center: h.coordinate, latitudinalMeters: 15000, longitudinalMeters: 15000)) }
            }
            .onMapCameraChange(frequency: .onEnd) { ctx in
                if volgen, let h = heli, Werkgebied.distanceKm(ctx.region.center.latitude, ctx.region.center.longitude, h.lat, h.lon) > 3 { volgen = false }
            }
            .onDisappear { helis.stop(); lucht.zet(false); spoor.volg(nil) }
            .onChange(of: selectedHeli) { _, id in
                if id != nil, let b = SpoorBereik(rawValue: settings.spoorStandaard), spoor.bereik != b, spoor.heliID == nil { spoor.bereik = b }
                spoor.volg(id)
            }
            // Smooth movement: every 2 seconds a new estimated position while a helicopter is in the air.
            .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { t in
                guard !settings.prestatieModus, settings.laag(.helikopters),
                      heliLijst.contains(where: { !$0.opGrond }) || !luchtLijst.isEmpty else { return }
                withAnimation(.linear(duration: 2)) { nu = t }
            }
            .onChange(of: settings.laag(.helikopters)) { _, on in
                if !on { selectedHeli = nil }
            }
        }
    }

    // MARK: Map layers (split up so the compiler can type-check them)

    /// A ring of [lon, lat] as a closed line.
    private static func gesloten(_ ring: [[Double]]) -> [CLLocationCoordinate2D] {
        var coords: [CLLocationCoordinate2D] = []
        for p in ring where p.count == 2 { coords.append(CLLocationCoordinate2D(latitude: p[1], longitude: p[0])) }
        if let first = coords.first { coords.append(first) }
        return coords
    }

    /// The border of the safety region (solid teal line).
    @MapContentBuilder private var regioLaag: some MapContent {
        if settings.laag(.regio) {
            ForEach(Array(RegioStore.shared.ringen.enumerated()), id: \.offset) { _, ring in
                MapPolyline(coordinates: ring).stroke(Color(hex: 0x0F766E).opacity(0.85), lineWidth: 3)
            }
        }
    }

    /// All safety regions: only the border, 2 pt in the colour of the region (no fill, no labels).
    private var regioLijnen: [RegioLijn] {
        guard settings.laag(.regios) else { return [] }
        return VeiligheidsregioStore.shared.regios.filter { settings.regioZichtbaar($0.nr) }.flatMap { r in
            r.vlakken.enumerated().map { RegioLijn(id: "\(r.nr)-\($0.offset)", punten: $0.element, kleur: r.kleur) }
        }
    }

    @MapContentBuilder private var regiosLaag: some MapContent {
        ForEach(regioLijnen) { l in
            MapPolyline(coordinates: l.punten).stroke(l.kleur, lineWidth: 2)
        }
    }

    /// The region in the middle of the map when zoomed in far enough (layer on and the region ticked).
    /// Time bar under the map: with the rain radar (frames from the server) or lightning on.
    private var toonTijdbalk: Bool {
        (settings.laag(.buienradar) && radar.frames.count > 1) || (settings.laag(.bliksem) && bliksem.beschikbaar)
    }
    /// The region in the middle of the map (pill above the time bar), also without the layer Veiligheidsregio's.
    private var regioInBeeld: Veiligheidsregio? {
        guard let z = zicht else { return nil }
        return VeiligheidsregioStore.shared.regio(op: z.center)
    }

    private var huidigeRegio: Veiligheidsregio? {
        guard settings.laag(.regios), let z = zicht, z.span.latitudeDelta < 0.35,
              let r = VeiligheidsregioStore.shared.regio(op: z.center), settings.regioZichtbaar(r.nr) else { return nil }
        return r
    }

    @MapContentBuilder private var werkgebiedLaag: some MapContent {
        if settings.laag(.werkgebied) {
            ForEach(Array(Werkgebied.shared.gemeente.gebied.enumerated()), id: \.offset) { _, ring in
                MapPolyline(coordinates: Self.gesloten(ring))
                    .stroke(Theme.red.opacity(0.75), style: StrokeStyle(lineWidth: 2.5, dash: [10, 6]))
            }
        }
    }

    @MapContentBuilder private func gebiedenLaag(_ ws: [Waarschuwing]) -> some MapContent {
        ForEach(ws) { w in
            ForEach(Array(w.rings.enumerated()), id: \.offset) { _, ring in
                MapPolygon(coordinates: ring)
                    .foregroundStyle(w.color.opacity(w.bron == .knmi ? 0.16 : 0.22))
                    .stroke(w.bron == .nlalert ? Color.orange : w.color, lineWidth: 2)
            }
        }
    }

    /// Posts (2.1.1): fire stations, ambulance posts, police stations, KNRM and bridges of all of the Netherlands
    /// (/v1/posten) when zoomed in far enough; without the server the stations of the region. Helicopter bases: always.
    @MapContentBuilder private var kazernesLaag: some MapContent {
        ForEach(zichtbarePosten) { p in
            Annotation(p.naam, coordinate: p.coordinate, anchor: .center) {
                PostIcon(soort: p.soort, size: (selectedKazerne?.id == p.id || selectedPost?.id == p.id) ? 36 : 28, open: p.open)
                    .onTapGesture { withAnimation { kiesPost(p) } }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel([p.soortLabel, p.naam, p.brugStatus].compactMap { $0 }.joined(separator: " "))
            }
            .annotationTitles(.hidden)
        }
    }

    /// The posts of the switched-on kinds in view (at most 300; none when zoomed out far).
    private var zichtbarePosten: [Post] {
        let soorten = Post.Soort.allCases.filter { $0 != .helikopter && settings.laag($0.laag) }
        guard !soorten.isEmpty else { return [] }
        var lijst: [Post] = []
        for s in soorten {
            let vanServer = posten.items(s)
            if !vanServer.isEmpty { lijst += vanServer; continue }
            // Without the server: the stations of the region (bundled).
            let k: Kazerne.Soort? = s == .brandweer ? .brandweer : s == .ambulance ? .ambulance : s == .politie ? .politie : nil
            if let k { lijst += Kazernes.all.filter { $0.soort == k }.map { Post.lokaal($0) } }
        }
        guard let z = zicht else { return Array(lijst.prefix(300)) }
        guard z.span.latitudeDelta < 0.8 else { return [] }
        let la = z.span.latitudeDelta / 2 * 1.2, lo = z.span.longitudeDelta / 2 * 1.2
        return Array(lijst.filter { abs($0.lat - z.center.latitude) <= la && abs($0.lon - z.center.longitude) <= lo }.prefix(300))
    }

    private func kiesPost(_ p: Post) {
        selected = nil; selectedHeli = nil; selectedLocatie = nil
        if let k = p.kazerne, p.stats || Kazernes.all.contains(where: { $0.id == p.id }) {
            selectedKazerne = k; selectedPost = nil
        } else {
            selectedPost = p; selectedKazerne = nil
        }
    }

    /// Wildfire risk (a phase label per safety region, regions in phase 2 and 3 coloured) and lightning (2 x 2 km squares).
    @MapContentBuilder private var nieuweLagen: some MapContent {
        if settings.laag(.natuurbrand), natuurbrand.beschikbaar {
            ForEach(VeiligheidsregioStore.shared.regios.filter { (natuurbrand.regio($0.nr)?.fase ?? 1) >= 2 }) { r in
                let fase = natuurbrand.regio(r.nr)?.fase ?? 1
                ForEach(Array(r.vlakken.enumerated()), id: \.offset) { _, ring in
                    MapPolygon(coordinates: ring).foregroundStyle(NatuurbrandInfo.kleur(fase).opacity(0.22))
                        .stroke(NatuurbrandInfo.kleur(fase).opacity(0.8), lineWidth: 1.5)
                }
            }
            ForEach(VeiligheidsregioStore.shared.regios) { r in
                if let n = natuurbrand.regio(r.nr) {
                    Annotation(r.naam, coordinate: r.labelPunt, anchor: .center) {
                        FaseBadge(fase: n.fase, rand: true)
                            .onTapGesture {
                                gekozenNatuurbrand = NatuurbrandKeuze(regio: r.naam, fase: n.fase, advies: n.advies,
                                                                      bijgewerkt: natuurbrand.info?.bijgewerkt.flatMap(Fmt.parseISO),
                                                                      link: natuurbrand.info?.link.flatMap(URL.init(string:)))
                            }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityLabel(Lf("%@: natuurbrandrisico fase %lld", r.naam, n.fase))
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        // Stookwijzer: postcode areas with code orange or red, light and see-through; a label to tap.
        if settings.laag(.stookwijzer) {
            ForEach(stook.vlakken) { v in
                ForEach(Array(v.ringen.enumerated()), id: \.offset) { _, ring in
                    MapPolygon(coordinates: ring).foregroundStyle(Stookwijzer.kleur(v.code).opacity(0.25))
                        .stroke(Stookwijzer.kleur(v.code).opacity(0.7), lineWidth: 1)
                }
            }
            ForEach(stook.vlakken) { v in
                Annotation(v.pc4, coordinate: v.midden, anchor: .center) {
                    Image(systemName: "smoke.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 22, height: 22).background(Stookwijzer.kleur(v.code), in: Circle())
                        .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        .onTapGesture { Task { gekozenStook = await Stookwijzer.laad(["pc4": v.pc4]) } }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel(Lf("Stookwijzer %@: %@", v.pc4, Stookwijzer.codeTekst(v.code)))
                }
                .annotationTitles(.hidden)
            }
        }
        if settings.laag(.bliksem), let b = bliksem.info, b.beschikbaar {
            ForEach(bliksem.zichtbareCellen) { c in
                MapPolygon(coordinates: b.vierkant(c)).foregroundStyle(BliksemInfo.kleur(minuten: c.min).opacity(0.8))
            }
        }
    }

    @MapContentBuilder private func meldingenLaag(_ groups: (pins: [MapPin], clusters: [PlaatsCluster])) -> some MapContent {
        // Several alerts (and warnings) on one spot: a ring with the number; a tap fans them out around the spot.
        ForEach(groups.clusters.filter { $0.id != openGroep }) { cluster in
            Annotation(cluster.plaats, coordinate: cluster.coordinate, anchor: .center) {
                ClusterMarker(cluster: cluster)
                    .onTapGesture { withAnimation(.spring(duration: 0.3)) { selected = nil; openGroep = cluster.id } }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(L("Toont alle meldingen op deze plek"))
            }
            .annotationTitles(.hidden)
        }
        if let open = groups.clusters.first(where: { $0.id == openGroep }) {
            Annotation(open.plaats, coordinate: open.coordinate, anchor: .center) {
                UitwaaierView(cluster: open, gekozen: gekozenItem, gelezen: { settings.isRead($0) }, kies: kiesItem, sluit: { withAnimation { openGroep = nil; selected = nil } })
                    .id(open.id)
            }
            .annotationTitles(.hidden)
        }
        ForEach(groups.pins) { pin in
            Annotation(pin.melding.title, coordinate: pin.coordinate, anchor: .center) {
                DienstMarker(dienst: pin.melding.dienst, subdienst: pin.melding.subdienst, selected: selected?.guid == pin.melding.guid)
                    .onTapGesture { withAnimation { selected = pin.melding; selectedHeli = nil; selectedKazerne = nil; selectedPost = nil } }
                    .accessibilityAddTraits(.isButton)
            }
            .annotationTitles(.hidden)
        }
    }

    /// The marker that is open in a fanned-out group.
    private var gekozenItem: String? {
        if let m = selected { return "m-" + m.guid }
        if let w = openedWaarschuwing { return "w-" + w.id }
        return nil
    }

    private func kiesItem(_ item: KaartItem) {
        switch item {
        case .melding(let m): withAnimation { selected = m; selectedHeli = nil; selectedKazerne = nil; selectedPost = nil; selectedLocatie = nil }
        case .waarschuwing(let w): openedWaarschuwing = WaarschuwingRef(id: w.id)
        }
    }

    @MapContentBuilder private func waarschuwingMarkers(_ ws: [Waarschuwing]) -> some MapContent {
        ForEach(ws.filter { $0.bron != .knmi && $0.coordinate != nil }) { w in
            Annotation(w.kop, coordinate: w.coordinate ?? CLLocationCoordinate2D(latitude: Config.center.lat, longitude: Config.center.lon), anchor: .center) {
                WaarschuwingMarker(waarschuwing: w)
                    .opacity(w.isBeeindigd ? 0.6 : 1)
                    .onTapGesture { openedWaarschuwing = WaarschuwingRef(id: w.id) }
                    .accessibilityAddTraits(.isButton)
            }
            .annotationTitles(.hidden)
        }
    }

    @MapContentBuilder private var radiusLaag: some MapContent {
        if settings.radiusActive, let c = settings.radiusCenter {
            MapCircle(center: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lon), radius: settings.radiusKmInGebruik * 1000)
                // Mijn buurt: only the dashed rim, no fill (2.1.1).
                .foregroundStyle(.clear)
                .stroke(Theme.red, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
        }
    }

    /// With "Verkeer in heel Nederland" (hundreds of items) only the icons in view are drawn, at most 250.
    private var zichtbaarVerkeer: [VerkeerItem] {
        let items = verkeer.items.filter { settings.wegSoortAan($0.soort) }
        guard settings.laag(.verkeerNL), items.count > 150, let z = zicht else { return items }
        let la = z.span.latitudeDelta / 2 * 1.2, lo = z.span.longitudeDelta / 2 * 1.2
        return Array(items.filter { abs($0.lat - z.center.latitude) <= la && abs($0.lon - z.center.longitude) <= lo }.prefix(250))
    }

    /// KNMI codes in all of the Netherlands: the areas in their code colour with a label "Code oranje · Wind".
    @MapContentBuilder private var weerNLLaag: some MapContent {
        if settings.laag(.knmiNL) {
            ForEach(weerNL.gebieden) { g in
                ForEach(Array(g.ringen.enumerated()), id: \.offset) { _, ring in
                    MapPolygon(coordinates: ring)
                        .foregroundStyle(g.kleur.opacity(g.status == "verwacht" ? 0.08 : 0.18))
                        .stroke(g.kleur, style: StrokeStyle(lineWidth: 1.5, dash: g.status == "verwacht" ? [6, 4] : []))
                }
                if let m = g.midden {
                    Annotation("\(g.codeTekst) · \(g.soort)", coordinate: m) {
                        Text("\(g.codeTekst) · \(g.soort)")
                            .font(AppFont.body(11, .semibold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(g.kleur, in: Capsule())
                            .foregroundStyle(g.niveau == "yellow" ? Color.black : Color.white)
                            .accessibilityLabel([g.codeTekst, g.soort, g.gebied_naam, g.status == "verwacht" ? L("verwacht") : nil].compactMap { $0 }.joined(separator: ", "))
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
    }

    /// Area of the motorway view: only with the traffic layer on and zoomed in far (latitude span below 0.03).
    private var wegBBox: String? { settings.laag(.verkeer) ? WegBeeldStore.bbox(voor: zicht) : nil }

    /// Hectometre signs, matrix signs, text signs and jams on the motorway (contract: only when zoomed in far).
    @MapContentBuilder private var snelwegLaag: some MapContent {
        if wegBBox != nil {
            SnelwegLaag(beeld: wegBeeld.beeld, heading: kaartHeading, toonMatrix: settings.wegBeeldAan(.matrix),
                        toonPalen: settings.wegBeeldAan(.hectometer), meterPerPunt: wegMPP) { s in
                withAnimation { selected = nil; selectedHeli = nil; selectedKazerne = nil; selectedPost = nil; selectedLocatie = nil }
                selectedWeg = s
            }
        }
    }

    /// Traffic from the NDW: the route of closures, roadworks and jams as a line, every item as an icon; fixed speed cameras.
    @MapContentBuilder private var verkeerLaag: some MapContent {
        if settings.laag(.verkeer) {
            ForEach(verkeer.items.filter { $0.route.count >= 2 && settings.wegSoortAan($0.soort) }) { v in
                MapPolyline(coordinates: v.route)
                    .stroke(v.soort.kleur, style: StrokeStyle(lineWidth: v.soort == .file ? 6 : 4, lineCap: .round, lineJoin: .round,
                                                               dash: v.soort == .afsluiting ? [6, 5] : []))
            }
            ForEach(zichtbaarVerkeer) { v in
                Annotation(v.kopTekst, coordinate: v.coordinate, anchor: .center) {
                    VerkeerIcon(soort: v.soort, size: selectedVerkeer?.id == v.id ? 38 : 30)
                        .onTapGesture { selectedVerkeer = v }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel([v.soort.label, v.kopTekst, v.watTekst, v.detailTekst].compactMap { $0 }.joined(separator: ", "))
                }
                .annotationTitles(.hidden)
            }
        }
        if settings.laag(.flitsers) {
            ForEach(verkeer.flitsers) { f in
                Annotation(f.isTraject ? L("Trajectcontrole") : L("Flitser"), coordinate: f.coordinate, anchor: .center) {
                    FlitserIcon(flitser: f, size: selectedFlitser?.id == f.id ? 36 : 28)
                        .onTapGesture { selectedFlitser = f }
                        .accessibilityAddTraits(.isButton)
                }
                .annotationTitles(.hidden)
            }
        }
    }

    @MapContentBuilder private var ziekenhuizenLaag: some MapContent {
        if settings.laag(.ziekenhuizen) || settings.laag(.helibases) {
            ForEach(locaties.items.filter { settings.laag($0.isBasis ? .helibases : .ziekenhuizen) }) { l in
                Annotation(l.naam, coordinate: l.coordinate, anchor: .center) {
                    LocatieIcon(locatie: l, size: l.isBasis ? (selectedLocatie?.id == l.id ? 32 : 26) : (selectedLocatie?.id == l.id ? 30 : 22))
                        .onTapGesture { withAnimation { selectedLocatie = l; selected = nil; selectedHeli = nil; selectedKazerne = nil; selectedPost = nil } }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("\(l.soortLabel) \(l.naam)")
                }
                .annotationTitles(.hidden)
            }
        }
    }

    @MapContentBuilder private var helikoptersLaag: some MapContent {
        if settings.laag(.helikopters) {
            if let h = heli, spoor.heliID == h.id {
                let lijn = spoor.coordinates(live: spoor.afspeel == nil ? h.geschat(op: nu) : nil)
                if lijn.count >= 2 {
                    MapPolyline(coordinates: lijn)
                        .stroke(h.color.opacity(spoor.afspeel == nil ? 1 : 0.35), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                }
                // Playback: the flown part bold, with the helicopter at the playback position.
                if spoor.afspeel != nil, let p = spoor.afspeelPunt {
                    let gespeeld = spoor.afgespeeldeLijn
                    if gespeeld.count >= 2 {
                        MapPolyline(coordinates: gespeeld).stroke(h.color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    }
                    Annotation(L("Terugspelen"), coordinate: p.coordinate, anchor: .center) {
                        Image(h.afbeelding).resizable().scaledToFit().frame(width: 54, height: 20)
                            .padding(4).background(.thinMaterial, in: Capsule())
                    }
                    .annotationTitles(.hidden)
                }
            }
            // Where each helicopter is probably heading: a thin dashed line to the hospital or base.
            ForEach(heliLijst.filter { $0.voorspelling != nil && (selectedHeli == nil || selectedHeli == $0.id) }) { h in
                if let v = h.voorspelling {
                    MapPolyline(coordinates: [h.geschat(op: nu), v.coordinate])
                        .stroke(h.color.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 6]))
                }
            }
            ForEach(heliLijst) { h in
                Annotation(h.naam, coordinate: h.geschat(op: nu), anchor: .center) {
                    HeliMarker(heli: h, size: settings.heliIcoonGrootte, selected: selectedHeli == h.id, toonNaam: selectedHeli == h.id)
                        .onTapGesture { withAnimation { selectedHeli = h.id; selected = nil; selectedKazerne = nil; selectedPost = nil; selectedLocatie = nil } }
                        .accessibilityAddTraits(.isButton)
                }
                .annotationTitles(.hidden)
            }
        }
    }

    /// Defence, coastguard, Marechaussee and the government aircraft: same marker as the helicopters, own drawing per type.
    @MapContentBuilder private var luchtLaag: some MapContent {
        if settings.laag(.helikopters) {
            ForEach(luchtLijst) { h in
                Annotation(h.naam, coordinate: h.geschat(op: nu), anchor: .center) {
                    HeliMarker(heli: h, size: settings.heliIcoonGrootte, selected: selectedHeli == h.id, toonNaam: selectedHeli == h.id)
                        .onTapGesture { withAnimation { selectedHeli = h.id; selected = nil; selectedKazerne = nil; selectedPost = nil; selectedLocatie = nil } }
                        .accessibilityAddTraits(.isButton)
                }
                .annotationTitles(.hidden)
            }
        }
    }

    private var onderkaart: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if let r = huidigeRegio ?? (toonTijdbalk ? regioInBeeld : nil) {
                RegioPil(regio: r)
                    .transition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: r.nr)
            }
            if toonTijdbalk {
                RadarTijdbalk(radarAan: settings.laag(.buienradar), bliksemAan: settings.laag(.bliksem) && bliksem.beschikbaar)
            }
            Group {
                if let selected {
                    MapPreviewCard(melding: selected) { self.selected = nil }
                } else if let heli {
                    HeliInfoKaart(heli: heli, afstandKm: afstand(heli.lat, heli.lon), spoor: spoor, inklapbaar: true) { selectedHeli = nil }
                        .id(heli.id)
                } else if let k = selectedKazerne {
                    KazerneKaart(kazerne: k) { selectedKazerne = nil }
                } else if let p = selectedPost {
                    PostKaart(post: p) { selectedPost = nil }
                } else if let l = selectedLocatie {
                    LocatieKaart(locatie: l, helis: helis.items.filter { $0.voorspelling?.id == l.id }) { selectedLocatie = nil }
                } else if settings.laag(.verkeer), !verkeer.reistijden.isEmpty {
                    reistijdenStrook
                }
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    /// Travel times on the A1 and A50 (traffic layer on): one tile per direction, tap for the list.
    private var reistijdenStrook: some View {
        Button { toonReistijden = true } label: {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Image(systemName: "timer").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
                    ForEach(verkeer.reistijden.prefix(12)) { r in
                        HStack(spacing: 4) {
                            Circle().fill(r.kleur).frame(width: 7, height: 7)
                            Text(r.kop).lineLimit(1)
                            Text(r.minutenTekst).monospacedDigit()
                            if let v = r.vertragingTekst { Text(v).monospacedDigit().foregroundStyle(r.kleur) }
                        }
                        .font(AppFont.body(12, .bold, relativeTo: .caption))
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(r.toegankelijk)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("Toont alle reistijden"))
        .sheet(isPresented: $toonReistijden) {
            ScrollView { ReistijdenLijst(reistijden: verkeer.reistijden) }
                .presentationDetents([.height(360), .large])
        }
    }

    private func afstand(_ lat: Double, _ lon: Double) -> Double? {
        guard settings.currentLat != 0 else { return nil }
        return AppSettings.distanceKm(settings.currentLat, settings.currentLon, lat, lon)
    }

    /// Left: Lagen (long press: Kaartopties) and Legenda; middle: the filter pill with the active choice.
    /// Location, 3D/2D and the compass are the map's own buttons on the right.
    private var kaartKnoppen: some View {
        HStack(spacing: 8) {
            KaartKnop(symbool: "square.3.layers.3d", label: L("Kaartlagen"))
                .onTapGesture { showLagen = true }
                .onLongPressGesture(minimumDuration: 0.45) { showOpties = true }
                .accessibilityAction(named: Text(L("Kaartopties"))) { showOpties = true }
            KaartKnop(symbool: "list.bullet", label: L("Legenda"), aan: showLegenda)
                .onTapGesture { withAnimation(.snappy) { showLegenda.toggle() } }
            Button { showFilter = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease.circle").font(.system(size: 15, weight: .semibold))
                    // Narrow screen or a long text: shortened with "…", so the buttons on the right keep fitting.
                    Text(filterTekst).lineLimit(1).truncationMode(.tail)
                }
                .font(AppFont.body(14, .semibold, relativeTo: .subheadline))
                .foregroundStyle(Theme.red)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
            }
            .buttonStyle(.plain)
            .layoutPriority(-1)
            .accessibilityHint(L("Filter kaart"))
            // My location and 3D/2D in the same row; the compass (system) appears below it when the map is turned.
            KaartKnop(symbool: "location", label: L("Mijn locatie"))
                .onTapGesture { withAnimation { position = .userLocation(fallback: .region(Self.apeldoorn)) } }
            KaartKnopTekst(tekst: is3D ? "2D" : "3D", label: is3D ? L("Toon in 2D") : L("Toon in 3D"))
                .onTapGesture { wissel3D() }
            Spacer(minLength: 0)
        }
    }

    /// 3D/2D: tilt the camera around the middle of the map (and back flat).
    private func wissel3D() {
        is3D.toggle()
        let z = zicht ?? Self.apeldoorn
        let afstand = max(800, z.span.latitudeDelta * 111_000 * 1.6)
        withAnimation(.easeInOut(duration: 0.6)) {
            position = .camera(MapCamera(centerCoordinate: z.center, distance: afstand, heading: kaartHeading, pitch: is3D ? 60 : 0))
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            kaartKnoppen

            // A pill with 0 is hidden and comes back as soon as there is one.
            // One row of filter chips: the disciplines, Burgernet and NL-Alert and the
            // Lifeliners / Zulu's in the air (tap: to the helicopter, or all of that type when there are more).
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if settings.laag(.p2000) || !visibleDiensten.isEmpty {
                        ForEach(Dienst.selectable.filter { count($0) > 0 }) { d in
                            let on = settings.laag(.p2000) && visibleDiensten.contains(d)
                            chip(on: on, color: d.color, label: "\(d.label): \(count(d))") {
                                if !settings.laag(.p2000) { settings.setLaag(.p2000, true); visibleDiensten = [d] }
                                else if on { visibleDiensten.remove(d) } else { visibleDiensten.insert(d) }
                            } content: {
                                DienstIcon(dienst: d, size: 14)
                                Text("\(count(d))")
                            }
                        }
                    }
                    let bn = aantal(.burgernet)
                    if bn > 0 { chip(on: settings.laag(.burgernet), color: Color(hex: 0x0067B1), label: "Burgernet: \(bn)") {
                        settings.setLaag(.burgernet, !settings.laag(.burgernet))
                    } content: {
                        Image("icon_burgernet").resizable().scaledToFit().frame(width: 16, height: 16)
                        Text("\(bn)")
                    } }
                    let vn = aantal(.vnog)
                    if vn > 0 { chip(on: settings.laag(.vnog), color: Color(hex: 0x48277F), label: "VNOG: \(vn)") {
                        settings.setLaag(.vnog, !settings.laag(.vnog))
                    } content: {
                        Image("icon_vnog").resizable().scaledToFit().frame(width: 16, height: 16)
                        Text("\(vn)")
                    } }
                    let nl = aantal(.nlalert)
                    if nl > 0 { chip(on: settings.laag(.nlalert), color: Color(hex: 0xE3001B), label: "NL-Alert: \(nl)") {
                        settings.setLaag(.nlalert, !settings.laag(.nlalert))
                    } content: {
                        Image("icon_nlalert").resizable().scaledToFit().frame(width: 16, height: 16)
                        Text("\(nl)")
                    } }
                    // AMBER Alert / Vermist Kind Alert: only when there is one (a missing child).
                    let kind = aantal(.amber) + aantal(.vermistkind)
                    if kind > 0 {
                        chip(on: settings.laag(.kind), color: Color(hex: 0xEC6E24), label: "\(L("Vermist kind")): \(kind)") {
                            settings.setLaag(.kind, !settings.laag(.kind))
                        } content: {
                            Image(aantal(.amber) > 0 ? "icon_amber" : "icon_vermistkind").resizable().scaledToFit().frame(width: 16, height: 16)
                            Text("\(kind)")
                        }
                    }
                    // Pill for the layer Defensie en overheid: only while the layer is on and something is flying.
                    if settings.laag(.helikopters), let eerste = defensieLijst.first {
                        chip(on: true, color: Color(hex: 0x586A33), label: "\(L("Defensie")): \(defensieLijst.count)") {
                            naarHelis(defensieLijst)
                        } content: {
                            Image(eerste.afbeelding).resizable().scaledToFit().frame(width: 28, height: 14)
                            Text("\(defensieLijst.count)")
                        }
                    }
                    ForEach(heliSoorten, id: \.soort) { g in
                        chip(on: settings.laag(.helikopters), color: g.color, label: "\(g.naam): \(g.items.count)") {
                            naarHelis(g.items)
                        } content: {
                            Image(g.items[0].afbeelding).resizable().scaledToFit().frame(width: 28, height: 14)
                            Text("\(g.items.count)")
                        }
                    }
                }
                .padding(.horizontal, 1)
            }
        }
        .padding(.horizontal)
        .padding(.top, 6)
    }

    /// A filter chip: coloured outline when on, faded when off.
    private func chip<C: View>(on: Bool, color: Color, label: String, action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button { withAnimation { action() } } label: {
            HStack(spacing: 4) { content() }
                .font(AppFont.body(12, .bold, relativeTo: .caption).monospacedDigit())
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(on ? color.opacity(0.22) : Color.secondary.opacity(0.08), in: Capsule())
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? color : .clear, lineWidth: 1))
                .opacity(on ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(on ? L("Zichtbaar") : L("Verborgen"))
    }

    /// NL-Alert or Burgernet in the chosen period (or still active).
    private func aantal(_ bron: Waarschuwing.Bron) -> Int {
        let cutoff = cutoff
        return waarschuwingen.items.filter { $0.bron == bron && $0.start <= einde && (!$0.isBeeindigd || ($0.einde ?? $0.start) >= cutoff) && settings.matchesList($0) }.count
    }

    private struct HeliSoort { let soort: String; let naam: String; let color: Color; let items: [Helikopter] }
    /// Lifeliners, police helicopters and foreign trauma helicopters in the air, one chip per type.
    private var heliSoorten: [HeliSoort] {
        let lucht = heliLijst + luchtLijst.filter(\.isBuitenland)
        return [("trauma", "Lifeliner"), ("politie", "Zulu"), ("buitenland", L("Buitenlandse traumaheli"))].compactMap { soort, naam in
            let items = lucht.filter { $0.luchtSoort == soort }
            return items.isEmpty ? nil : HeliSoort(soort: soort, naam: naam, color: items[0].color, items: items)
        }
    }

    /// One helicopter: select and follow it. More: show all of them on the map.
    private func naarHelis(_ items: [Helikopter]) {
        if !settings.laag(.helikopters) { settings.setLaag(.helikopters, true) }
        selected = nil; selectedKazerne = nil; selectedPost = nil; selectedLocatie = nil
        if items.count == 1, let h = items.first {
            selectedHeli = h.id
            position = .region(MKCoordinateRegion(center: h.geschat(op: nu), latitudinalMeters: 20000, longitudinalMeters: 20000))
            return
        }
        selectedHeli = nil
        let lats = items.map(\.lat), lons = items.map(\.lon)
        let c = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        position = .region(MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: max(0.2, (lats.max()! - lats.min()!) * 1.5),
                                                                                longitudeDelta: max(0.2, (lons.max()! - lons.min()!) * 1.5))))
    }

    private func count(_ d: Dienst) -> Int {
        let cutoff = cutoff
        // The same alerts as on the map: within the period and through the same filter (places, radius, priority,
        // hidden types), so the number on the pill is what you can find on the map.
        return store.meldingen.filter { $0.dienst == d && $0.hasCoordinate && $0.datum >= cutoff && $0.datum <= einde && settings.matchesList($0) }.count
    }
}

/// One border line of the layer Veiligheidsregio's.
struct RegioLijn: Identifiable {
    let id: String
    let punten: [CLLocationCoordinate2D]
    let kleur: Color
}

/// "Regio-indeling": which of the 25 safety regions are drawn (kept in the settings, synced).
struct RegioIndelingView: View {
    @Environment(AppSettings.self) private var settings
    @State private var store = VeiligheidsregioStore.shared

    var body: some View {
        Form {
            Section {
                Toggle(L("Alle regio's"), isOn: Binding(
                    get: { settings.verborgenRegios.isEmpty },
                    set: { aan in settings.verborgenRegios = aan ? [] : Set(store.regios.map { String($0.nr) }) }))
            } footer: {
                Text(L("Bekijk de grenzen van veiligheidsregio's"))
            }
            Section {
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
                                Text(Lf("Veiligheidsregio %lld", r.nr)).font(.caption).foregroundStyle(.secondary)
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
        .navigationTitle(L("Regio-indeling"))
        .task { await store.laad() }
    }
}

/// Card for a tapped station.
/// Card for a hospital or base: what it is, and which helicopter is probably heading there.
struct LocatieKaart: View {
    let locatie: Locatie
    var helis: [Helikopter] = []
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                LocatieIcon(locatie: locatie, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(locatie.naam).font(AppFont.heading(20))
                    Text([locatie.soortLabel, locatie.plaats].compactMap { $0 }.joined(separator: " · "))
                        .font(AppFont.body(12, .regular, relativeTo: .caption)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel(L("Sluit"))
            }
            ForEach(helis) { h in
                Label(Lf("%@ is waarschijnlijk onderweg hierheen", h.naam) + (h.voorspelling?.etaMin.map { " · ± \($0) min" } ?? ""), systemImage: "airplane")
                    .font(AppFont.body(13, .medium, relativeTo: .footnote))
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }
}

struct KazerneKaart: View {
    let kazerne: Kazerne
    var onClose: () -> Void
    @State private var cijfers: PostCijfers?
    @State private var geladen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 12) {
            PostIcon(soort: kazerne.soort == .brandweer ? .brandweer : kazerne.soort == .ambulance ? .ambulance : .politie, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(kazerne.naam).font(AppFont.heading(20))
                Text("\(kazerne.soortLabel) · \(kazerne.plaats)").font(AppFont.body(12, .regular, relativeTo: .caption)).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Sluit"))
        }
            // Figures of this station: call-outs (an incident counts once), per hour and per day, vehicles and capcodes.
            if let c = cijfers {
                PostCijfersView(cijfers: c)
            } else if geladen {
                Text(L("De cijfers van deze post zijn nu niet op te halen.")).font(.footnote).foregroundStyle(.secondary)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
        .task(id: kazerne.id) {
            cijfers = nil; geladen = false
            cijfers = await P2000API.shared.post(id: kazerne.id)
            geladen = true
        }
    }
}

/// Figures of one station (GET /v1/posten/<id>).
struct PostCijfers: Decodable, Hashable, Sendable {
    struct Regel: Decodable, Hashable, Sendable { let nr: String?; let code: String?; let label: String?; let naam: String? }
    let inzetten: Int
    let sinds: String?
    let laatste: String?
    let perUur: [Int]
    let perDag: [Int]
    let voertuigen: [Regel]
    let capcodes: [Regel]

    enum CodingKeys: String, CodingKey { case inzetten, sinds, laatste, perUur = "per_uur", perDag = "per_dag", voertuigen, capcodes }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inzetten = (try? c.decode(Int.self, forKey: .inzetten)) ?? 0
        sinds = try? c.decodeIfPresent(String.self, forKey: .sinds)
        laatste = try? c.decodeIfPresent(String.self, forKey: .laatste)
        perUur = (try? c.decode([Int].self, forKey: .perUur)) ?? []
        perDag = (try? c.decode([Int].self, forKey: .perDag)) ?? []
        voertuigen = (try? c.decode([Regel].self, forKey: .voertuigen)) ?? []
        capcodes = (try? c.decode([Regel].self, forKey: .capcodes)) ?? []
    }
}

extension P2000API {
    func post(id: String) async -> PostCijfers? {
        try? await getJSON("v1/posten/\(id)", as: PostCijfers.self)
    }
}

struct PostCijfersView: View {
    let cijfers: PostCijfers

    var body: some View {
        if cijfers.inzetten == 0 {
            Text(L("Van deze post zijn nog geen inzetten geteld. We tellen sinds november 2026."))
                .font(.footnote).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: "\(cijfers.inzetten)").font(AppFont.heading(26))
                    Text(cijfers.inzetten == 1 ? L("inzet") : L("inzetten")).font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    if let s = cijfers.sinds.flatMap(Fmt.parseISO) {
                        Text(Lf("sinds %@", s.formatted(date: .abbreviated, time: .omitted))).font(.caption).foregroundStyle(.secondary)
                    }
                }
                balken(L("Per uur van de dag"), cijfers.perUur, labels: (0..<24).map { $0 % 6 == 0 ? String($0) : "" })
                balken(L("Per dag van de week"), cijfers.perDag, labels: [L("ma"), L("di"), L("wo"), L("do"), L("vr"), L("za"), L("zo")])
                if !cijfers.voertuigen.isEmpty {
                    lijst(Lf("Voertuigen (%lld)", cijfers.voertuigen.count), cijfers.voertuigen.prefix(8).map { ($0.nr ?? "", $0.label ?? "") })
                }
                if !cijfers.capcodes.isEmpty {
                    lijst(Lf("Capcodes (%lld)", cijfers.capcodes.count), cijfers.capcodes.prefix(8).map { ($0.code ?? "", $0.naam ?? "") })
                }
                Text(L("Een herhaling of opschaling van hetzelfde incident telt als één inzet."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func balken(_ titel: String, _ rij: [Int], labels: [String]) -> some View {
        let hoogste = max(1, rij.max() ?? 1)
        return VStack(alignment: .leading, spacing: 4) {
            Text(titel).font(AppFont.body(12, .semibold, relativeTo: .caption)).foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(rij.enumerated()), id: \.offset) { i, n in
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 2).fill(Theme.red)
                            .frame(height: max(2, 44 * CGFloat(n) / CGFloat(hoogste)))
                        Text(verbatim: i < labels.count ? labels[i] : "").font(.system(size: 9)).foregroundStyle(.secondary).frame(height: 10)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Text(verbatim: "\(i < labels.count ? labels[i] : String(i)): \(n)"))
                }
            }
            .frame(height: 58, alignment: .bottom)
        }
    }

    private func lijst(_ titel: String, _ regels: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titel).font(AppFont.body(12, .semibold, relativeTo: .caption)).foregroundStyle(.secondary)
            ForEach(Array(regels.enumerated()), id: \.offset) { _, r in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: r.0).font(.caption.monospacedDigit().weight(.semibold)).frame(width: 66, alignment: .leading)
                    Text(verbatim: r.1).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

/// The alerts behind a town marker: all alerts without a street name in that town.
struct ClusterSheet: View {
    let cluster: PlaatsCluster
    @Environment(\.dismiss) private var dismiss
    @Environment(WaarschuwingStore.self) private var waarschuwingen

    /// The VNOG incident these alerts belong to (the server linked it to their P2000 incident).
    private var vnog: [Waarschuwing] {
        waarschuwingen.items.filter { w in w.bron == .vnog && cluster.meldingen.contains { w.relates(to: $0) } }
    }

    var body: some View {
        NavigationStack {
            List {
                if !vnog.isEmpty {
                    Section {
                        ForEach(vnog) { w in
                            NavigationLink { WaarschuwingDetailView(id: w.id) } label: { WaarschuwingRow(waarschuwing: w) }
                        }
                    } header: {
                        Text(L("Bericht van VNOG over dit incident"))
                    }
                }
                Section {
                    ForEach(cluster.meldingen) { m in
                        NavigationLink { MeldingDetailView(melding: m) } label: { MeldingRow(melding: m) }
                    }
                } footer: {
                    if !cluster.adres {
                        Text(L("De meldkamer heeft bij deze meldingen geen straatnaam doorgegeven. Daarom staan ze samen op één punt in de plaats."))
                    }
                }
            }
            .navigationTitle(cluster.adres ? Lf("%lld op %@", cluster.meldingen.count, cluster.plaats) : Lf("%lld in %@", cluster.meldingen.count, cluster.plaats))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Klaar")) { dismiss() }
                }
            }
        }
    }
}

/// Small card at the bottom of the map for the tapped pin.
struct MapPreviewCard: View {
    let melding: Melding
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                NavigationLink {
                    MeldingDetailView(melding: melding)
                } label: {
                    MeldingRow(melding: melding, rond: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Sluit"))
            }
            HStack {
                Spacer()
                NavigationLink {
                    MeldingDetailView(melding: melding)
                } label: {
                    Label(L("Details"), systemImage: "chevron.right")
                        .labelStyle(.titleAndIcon)
                        .font(AppFont.body(16, .semibold, relativeTo: .callout))
                }
            }
            .padding(.top, 6)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }
}

/// Layer Luchtvaart: choose per kind of aircraft whether it shows on the map, with its drawing and how many are flying now.
struct LuchtKeuzeView: View {
    @Environment(AppSettings.self) private var settings
    @State private var inDeLucht: [String: Int] = [:]

    var body: some View {
        Form {
            Section {
                ForEach(LuchtSoort.alle) { s in
                    Toggle(isOn: Binding(get: { settings.luchtSoorten.contains(s.id) },
                                         set: { aan in if aan { settings.luchtSoorten.insert(s.id) } else { settings.luchtSoorten.remove(s.id) } })) {
                        HStack(spacing: 10) {
                            Image(s.afbeelding).resizable().scaledToFit().frame(width: 62, height: 24)
                            Text(s.titel)
                            Spacer(minLength: 0)
                            if let n = inDeLucht[s.id], n > 0 {
                                Text("\(n)").font(AppFont.body(12, .bold)).padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.18), in: Capsule())
                            }
                        }
                    }
                }
            } footer: {
                Text(L("Het getal is het aantal dat nu in de lucht is. Een toestel wordt herkend aan het toestel zelf, ook als de roepnaam per vlucht anders is."))
            }
            Section {
                Button(L("Alles tonen")) { settings.luchtSoorten = Set(LuchtSoort.alle.map(\.id)) }
                Button(L("Alleen traumaheli's en Zulu")) { settings.luchtSoorten = LuchtSoort.standaard }
            }
        }
        .navigationTitle(L("Toestellen op de kaart"))
        .task {
            let helis = (try? await P2000API.shared.helikopters()) ?? []
            let ids = Set(helis.map(\.id))
            let alle = helis + ((try? await P2000API.shared.lucht()) ?? []).filter { !ids.contains($0.id) }
            inDeLucht = Dictionary(grouping: alle.filter { !$0.opGrond }, by: \.luchtSoort).mapValues(\.count)
        }
    }
}
