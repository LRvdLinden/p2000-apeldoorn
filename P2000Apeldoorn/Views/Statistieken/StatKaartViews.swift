import SwiftUI
import MapKit

// Maps of the statistics: points of a block (clustered by the app) or areas with a value, and the map of emergency
// service locations with a filter per service. Separate from the incident map and the live vehicle display.

/// A point on a statistics map.
struct StatKaartPunt: Identifiable, Hashable {
    let id: String
    let coordinaat: CLLocationCoordinate2D
    let titel: String
    let sub: String?
    /// politie | brandweer | ambulance | mmt | overig.
    let soort: String
    let waarde: String?
    var item: StatItem? = nil

    static func == (a: StatKaartPunt, b: StatKaartPunt) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Points grouped per grid cell of the visible area; tap a group to zoom in.
struct ClusterKaart: View {
    let punten: [StatKaartPunt]
    var kleur: StatKleur = .overig
    var polygonen: [StatGeoJSON.Feature] = []
    var hoogte: CGFloat = 380
    @Binding var gekozen: StatKaartPunt?
    @State private var positie: MapCameraPosition = .automatic
    @State private var span: Double = 1
    @State private var gekozenVlak: StatGeoJSON.Feature?

    private struct Groep: Identifiable {
        let id: String
        let punten: [StatKaartPunt]
        var midden: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: punten.map(\.coordinaat.latitude).reduce(0, +) / Double(punten.count),
                                   longitude: punten.map(\.coordinaat.longitude).reduce(0, +) / Double(punten.count))
        }
    }

    private var groepen: [Groep] {
        let cel = max(span / 9, 0.0005)
        let perCel = Dictionary(grouping: punten) { p in "\(Int(floor(p.coordinaat.latitude / cel))):\(Int(floor(p.coordinaat.longitude / cel)))" }
        return perCel.map { Groep(id: $0.key + "-" + ($0.value.first?.id ?? ""), punten: $0.value) }
    }

    private var maxWaarde: Double { max(polygonen.compactMap(\.waarde).max() ?? 1, 1) }

    private func vlakVulling(_ f: StatGeoJSON.Feature) -> Color {
        guard let w = f.waarde else { return Color.gray.opacity(0.12) }
        let deel: Double = w / maxWaarde
        return kleur.color.opacity(0.15 + 0.6 * deel)
    }

    private func vlakRand(_ f: StatGeoJSON.Feature) -> (Color, CGFloat) {
        let gekozenNu: Bool = gekozenVlak?.id == f.id
        return gekozenNu ? (Color.primary, 2.5) : (kleur.color.opacity(0.6), 0.8)
    }

    @MapContentBuilder private var vlakkenLaag: some MapContent {
        ForEach(polygonen) { (f: StatGeoJSON.Feature) in
            let rand = vlakRand(f)
            let vulling = vlakVulling(f)
            ForEach(Array(f.ringen.enumerated()), id: \.offset) { item in
                MapPolygon(coordinates: item.element)
                    .foregroundStyle(vulling)
                    .stroke(rand.0, lineWidth: rand.1)
            }
        }
    }

    @MapContentBuilder private var puntenLaag: some MapContent {
        ForEach(groepen) { (g: Groep) in
            if g.punten.count == 1, let p = g.punten.first {
                Annotation(p.titel, coordinate: p.coordinaat, anchor: .center) {
                    puntKnop(p)
                }
                .annotationTitles(.hidden)
            } else {
                Annotation("", coordinate: g.midden, anchor: .center) {
                    groepKnop(g)
                }
                .annotationTitles(.hidden)
            }
        }
    }

    private func puntKnop(_ p: StatKaartPunt) -> some View {
        Button { gekozen = p; gekozenVlak = nil } label: { StatKaartIcoon(soort: p.soort, kleur: kleur, groot: gekozen?.id == p.id) }
            .buttonStyle(.plain)
    }

    private func groepKnop(_ g: Groep) -> some View {
        Button { zoom(naar: g.punten) } label: { groepLabel(g) }
            .buttonStyle(.plain)
            .accessibilityLabel(Lf("%lld locaties, tik om in te zoomen", g.punten.count))
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $positie) {
                vlakkenLaag
                puntenLaag
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .onMapCameraChange(frequency: .onEnd) { ctx in span = ctx.region.span.latitudeDelta }
            .onTapGesture { punt in
                guard !polygonen.isEmpty, let c = proxy.convert(punt, from: .local) else { return }
                gekozenVlak = polygonen.first { f in f.ringen.contains { Self.bevat($0, c) } }
                if gekozenVlak != nil { gekozen = nil }
            }
        }
        .frame(height: hoogte)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            if let v = gekozenVlak {
                VStack(alignment: .leading, spacing: 2) {
                    Text(v.naam.isEmpty ? L("Gebied") : v.naam).font(.callout.weight(.semibold))
                    Text(v.waarde.map { StatFormat.getal($0, decimalen: 1) } ?? L("Onbekend")).font(.callout.monospacedDigit())
                }
                .padding(10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(10)
            }
        }
    }

    private func groepLabel(_ g: Groep) -> some View {
        let soorten = Set(g.punten.map(\.soort))
        let k = soorten.count == 1 ? StatKaartIcoon.kleur(soorten.first!, standaard: kleur) : kleur.color
        return Text("\(g.punten.count)")
            .font(.caption.weight(.bold)).monospacedDigit()
            .foregroundStyle(.white)
            .frame(minWidth: 30, minHeight: 30)
            .padding(.horizontal, 4)
            .background(k, in: Capsule())
            .overlay(Capsule().strokeBorder(.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
    }

    private func zoom(naar lijst: [StatKaartPunt]) {
        let lats = lijst.map(\.coordinaat.latitude), lons = lijst.map(\.coordinaat.longitude)
        guard let a = lats.min(), let b = lats.max(), let c = lons.min(), let d = lons.max() else { return }
        let regio = MKCoordinateRegion(center: .init(latitude: (a + b) / 2, longitude: (c + d) / 2),
                                       span: .init(latitudeDelta: max((b - a) * 1.6, 0.01), longitudeDelta: max((d - c) * 1.6, 0.01)))
        withAnimation { positie = .region(regio) }
    }

    /// Point in polygon (ray casting).
    static func bevat(_ ring: [CLLocationCoordinate2D], _ p: CLLocationCoordinate2D) -> Bool {
        guard ring.count > 2 else { return false }
        var binnen = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let a = ring[i], b = ring[j]
            if (a.latitude > p.latitude) != (b.latitude > p.latitude),
               p.longitude < (b.longitude - a.longitude) * (p.latitude - a.latitude) / (b.latitude - a.latitude) + a.longitude {
                binnen.toggle()
            }
            j = i
        }
        return binnen
    }
}

/// The own round icon of the service (same artwork as on the incident map), grey for other locations.
struct StatKaartIcoon: View {
    let soort: String
    var kleur: StatKleur = .overig
    var groot = false
    var body: some View {
        let size: CGFloat = groot ? 34 : 26
        Group {
            switch soort {
            case "politie": RondIcoon(afbeelding: "rond_politie", kleur: Dienst.politie.color, size: size)
            case "brandweer": RondIcoon(afbeelding: "rond_brandweer", kleur: Dienst.brandweer.color, size: size)
            case "ambulance": RondIcoon(afbeelding: "rond_ambulance", kleur: Dienst.ambulance.color, size: size)
            case "mmt": RondIcoon(afbeelding: "rond_traumaheli", kleur: Dienst.traumaheli.color, size: size)
            default: RondIcoon(afbeelding: nil, kleur: kleur.color, symbool: "circle.fill", size: size)
            }
        }
        .animation(.snappy, value: groot)
    }

    static func kleur(_ soort: String, standaard: StatKleur) -> Color {
        switch soort {
        case "politie": return StatKleur.politie.color
        case "brandweer": return StatKleur.brandweer.color
        case "ambulance": return StatKleur.ambulance.color
        case "mmt": return Dienst.traumaheli.color
        default: return standaard.color
        }
    }
}

/// The map of a statistics block (GeoJSON): points clustered, areas coloured by their value.
struct StatGeoKaart: View {
    let kaart: StatGeoJSON
    let kleur: StatKleur
    @State private var gekozen: StatKaartPunt?

    var body: some View {
        let punten: [StatKaartPunt] = kaart.features.compactMap { f in
            guard let p = f.punt else { return nil }
            let soort = f.properties["soort"]?.tekst ?? f.properties["type"]?.tekst ?? kleur.rawValue
            let datum = f.properties["datum"]?.tekst ?? f.properties["periode"]?.tekst
            return StatKaartPunt(id: f.id, coordinaat: p, titel: f.naam.isEmpty ? (f.properties["categorie"]?.tekst ?? L("Locatie")) : f.naam,
                                 sub: datum, soort: soort, waarde: f.waarde.map { StatFormat.getal($0) })
        }
        let vlakken = kaart.features.filter { !$0.ringen.isEmpty }
        VStack(alignment: .leading, spacing: 10) {
            Label(kaart.label ?? L("Kaart"), systemImage: "map").font(AppFont.heading(18, relativeTo: .headline))
            ClusterKaart(punten: punten, kleur: kleur, polygonen: vlakken, gekozen: $gekozen)
            if let g = gekozen {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.titel).font(.callout.weight(.semibold))
                        if let s = g.sub { Text(s).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if let w = g.waarde { Text(w).font(.callout.weight(.bold).monospacedDigit()) }
                }
                .padding(12)
                .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            Text(vlakken.isEmpty ? L("Groepjes tonen het aantal punten; tik om in te zoomen. De plekken hebben de nauwkeurigheid die de bron toestaat.")
                 : L("Tik op een gebied voor de waarde. Donkerder is hoger; grijs is onbekend."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Hulpdienstlocaties › Kaart: every public location, with a filter per service.
struct LocatiesKaart: View {
    let items: [StatItem]
    @State private var aan: Set<String> = ["politie", "brandweer", "ambulance", "mmt", "overig"]
    @State private var gekozen: StatKaartPunt?

    private static let volgorde = ["politie", "brandweer", "ambulance", "mmt", "overig"]

    var body: some View {
        let soorten = Self.volgorde.filter { s in items.contains { $0.soort == s && $0.coordinaat != nil } }
        let punten: [StatKaartPunt] = items.compactMap { i in
            guard let c = i.coordinaat, aan.contains(i.soort) else { return nil }
            return StatKaartPunt(id: i.id, coordinaat: c, titel: i.naam, sub: [i.adres, i.plaats].compactMap { $0 }.joined(separator: ", "),
                                 soort: i.soort, waarde: nil, item: i)
        }
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(soorten, id: \.self) { s in
                        let isAan = aan.contains(s)
                        Button { withAnimation(.snappy) { if isAan { aan.remove(s) } else { aan.insert(s) } } } label: {
                            HStack(spacing: 6) {
                                StatKaartIcoon(soort: s).scaleEffect(0.7).frame(width: 20, height: 20)
                                Text(LocatieSoort.label(s)).font(AppFont.body(14, .semibold))
                            }
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .foregroundStyle(isAan ? Color.white : Color.primary)
                            .background(isAan ? StatKaartIcoon.kleur(s, standaard: .overig) : Color.detailCard, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isAan ? .isSelected : [])
                    }
                }
            }
            ClusterKaart(punten: punten, gekozen: $gekozen)
            if let item = gekozen?.item { LocatieDetail(item: item) }
        }
    }
}

enum LocatieSoort {
    static func label(_ s: String) -> String {
        switch s {
        case "politie": return L("Politie")
        case "brandweer": return L("Brandweer")
        case "ambulance": return L("Ambulance")
        case "mmt": return L("MMT")
        default: return L("Overige")
        }
    }
}

/// Name, address, opening hours and the other public information of one location.
struct LocatieDetail: View {
    let item: StatItem
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StatKaartIcoon(soort: item.soort)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.naam).font(AppFont.body(16, .semibold))
                if let t = item.type { Text(t).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                let adres = [item.adres ?? "", [item.postcode, item.plaats].compactMap { $0 }.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: ", ")
                if !adres.isEmpty { Text(adres).font(.callout) }
                let gebied = [item.gemeente.map { Lf("Gemeente %@", $0) }, item.veiligheidsregio].compactMap { $0 }.joined(separator: " · ")
                if !gebied.isEmpty { Text(gebied).font(.caption).foregroundStyle(.secondary) }
                if let o = item.openingstijden { Text(o).font(.caption).foregroundStyle(.secondary) }
                if let t = item.telefoon { Text(t).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                if let i = item.info { Text(i).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                if let c = item.coordinaat {
                    Text(String(format: "%.5f, %.5f", c.latitude, c.longitude)).font(.caption2.monospacedDigit()).foregroundStyle(.tertiary).textSelection(.enabled)
                }
                HStack(spacing: 12) {
                    if let url = item.url { Link(L("Meer informatie"), destination: url).font(.caption.weight(.semibold)) }
                    if let b = item.bron { Text(Lf("Bron: %@", b)).font(.caption2).foregroundStyle(.secondary) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
