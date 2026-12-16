import Foundation
import CoreLocation
import SwiftUI

/// One alert on the map at its own spot.
struct MapPin: Identifiable {
    let melding: Melding
    let coordinate: CLLocationCoordinate2D
    var id: String { melding.guid }
}

/// Alerts without a street name (the dispatcher only sent the town). They are all geocoded to the town centre,
/// so instead of a ring of identical pins we show one marker per town with the number of alerts.
struct PlaatsCluster: Identifiable {
    let plaats: String
    let meldingen: [Melding]          // newest first
    let coordinate: CLLocationCoordinate2D
    /// True when these are several alerts at one address (not alerts without a street in one town).
    var adres = false
    var sleutel: String? = nil
    /// NL-Alert, Burgernet, VNOG … on the same spot: they join the group (ring and fan-out).
    var waarschuwingen: [Waarschuwing] = []
    var aantal: Int { meldingen.count + waarschuwingen.count }
    var id: String { adres ? "adres-" + (sleutel ?? plaats) : "plaats-" + plaats }
    /// The marker on top: trauma helicopter first, then police, otherwise the service with the most alerts.
    var hoofdDienst: Dienst {
        if meldingen.contains(where: { $0.dienst == .traumaheli }) { return .traumaheli }
        if meldingen.contains(where: { $0.dienst == .politie }) { return .politie }
        return Dictionary(grouping: meldingen, by: \.dienst).max { $0.value.count < $1.value.count }?.key ?? .ambulance
    }
    var diensten: [Dienst] { Dienst.selectable.filter { d in meldingen.contains { $0.dienst == d } } }

    /// The ring around the number: one part per service or source, in the colours of the app, in a fixed order.
    var ringDelen: [RingDeel] {
        var uit: [RingDeel] = []
        for d in Dienst.allCases {
            let n = meldingen.filter { $0.dienst == d }.count
            if n > 0 { uit.append(RingDeel(id: "d-\(d.rawValue)", kleur: d.color, aantal: n)) }
        }
        for b in Dictionary(grouping: waarschuwingen, by: \.bron).sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            uit.append(RingDeel(id: "w-\(b.key.rawValue)", kleur: b.value[0].color, aantal: b.value.count))
        }
        return uit
    }

    /// Everything in the group for the fan-out, newest first.
    var items: [KaartItem] {
        (meldingen.map(KaartItem.melding) + waarschuwingen.map(KaartItem.waarschuwing)).sorted { $0.datum > $1.datum }
    }
}

struct RingDeel: Identifiable {
    let id: String
    let kleur: Color
    let aantal: Int
}

/// One thing in a fanned-out group: a P2000 alert or a warning (NL-Alert, Burgernet, VNOG …).
enum KaartItem: Identifiable {
    case melding(Melding)
    case waarschuwing(Waarschuwing)
    var id: String {
        switch self { case .melding(let m): return "m-" + m.guid; case .waarschuwing(let w): return "w-" + w.id }
    }
    var datum: Date {
        switch self { case .melding(let m): return m.datum; case .waarschuwing(let w): return w.start }
    }
    /// Colour of the service or source (the line to it in a fan-out).
    var kleur: Color {
        switch self { case .melding(let m): return m.dienst.color; case .waarschuwing(let w): return w.color }
    }
}

/// Fan-out: the spots around the centre, in rings (the first ring 46 pt out, then every 36 pt one more ring),
/// as many per ring as fit with a marker every 38 pt. Offsets in points from the centre.
enum Uitwaaier {
    static func posities(_ n: Int, afstand: CGFloat = 38, eerste: CGFloat = 46, stap: CGFloat = 36) -> [CGPoint] {
        var uit: [CGPoint] = []
        var ring = 0
        while uit.count < n {
            let r = eerste + CGFloat(ring) * stap
            let past = max(1, Int((2 * .pi * r) / afstand))
            let k = min(past, n - uit.count)
            for j in 0..<k {
                let a = 2 * Double.pi * Double(j) / Double(k) + Double(ring) * 0.26
                uit.append(CGPoint(x: r * CGFloat(cos(a)), y: r * CGFloat(sin(a))))
            }
            ring += 1
        }
        return uit
    }
    /// Radius of the outer ring for n items.
    static func straal(_ n: Int) -> CGFloat { posities(n).map { hypot($0.x, $0.y) }.max() ?? 0 }
}

enum MapLayout {
    /// Splits alerts into exact pins (with a street) and one cluster per town for alerts without a street.
    /// Exact pins at the same spot become one marker with a number, like the website.
    /// `samenvoegen` false (Kaartopties): every alert with a street its own marker, no number per address.
    static func build(_ list: [Melding], samenvoegen: Bool = true) -> (pins: [MapPin], clusters: [PlaatsCluster]) {
        let withCoord = list.filter(\.hasCoordinate)
        let exact = withCoord.filter(\.hasStreet)
        let loose = withCoord.filter { !$0.hasStreet }

        var pins: [MapPin] = []
        let groups = Dictionary(grouping: exact) { m in
            "\(Int(((m.lat ?? 0) * 1000).rounded())),\(Int(((m.lon ?? 0) * 1000).rounded()))"
        }
        // Several alerts at one address: one marker with the number on top (no ring of pins).
        var adressen: [PlaatsCluster] = []
        for (key, group) in groups {
            let sorted = group.sorted { $0.datum > $1.datum }
            guard samenvoegen, sorted.count > 1, let m = sorted.first else {
                for m in sorted { pins.append(MapPin(melding: m, coordinate: CLLocationCoordinate2D(latitude: m.lat ?? 0, longitude: m.lon ?? 0))) }
                continue
            }
            let naam = [m.locatie, m.plaatsNaam].compactMap { $0 }.joined(separator: ", ")
            adressen.append(PlaatsCluster(plaats: naam, meldingen: sorted,
                                          coordinate: CLLocationCoordinate2D(latitude: m.lat ?? 0, longitude: m.lon ?? 0), adres: true, sleutel: key))
        }
        pins.sort { $0.melding.datum < $1.melding.datum } // newest on top

        let clusters = Dictionary(grouping: loose, by: \.plaatsNaam).map { plaats, items -> PlaatsCluster in
            let sorted = items.sorted { $0.datum > $1.datum }
            let lat = sorted.compactMap(\.lat).reduce(0, +) / Double(sorted.count)
            let lon = sorted.compactMap(\.lon).reduce(0, +) / Double(sorted.count)
            return PlaatsCluster(plaats: plaats, meldingen: sorted, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
        .sorted { $0.meldingen.count < $1.meldingen.count }
        // One alert in a town without a street: just its marker, at the town centre.
        let enkel = clusters.filter { $0.meldingen.count == 1 }.map { MapPin(melding: $0.meldingen[0], coordinate: $0.coordinate) }
        return (pins + enkel, clusters.filter { $0.meldingen.count > 1 } + adressen)
    }

    /// Warnings with a spot (NL-Alert, Burgernet, VNOG, AMBER …) within 40 m of a group or a single alert join it;
    /// a single alert with a warning on the same spot becomes a group of two. Returns the warnings that stay on their own.
    static func metWaarschuwingen(_ groups: (pins: [MapPin], clusters: [PlaatsCluster]), _ ws: [Waarschuwing])
        -> (pins: [MapPin], clusters: [PlaatsCluster], los: [Waarschuwing]) {
        var pins = groups.pins, clusters = groups.clusters, los: [Waarschuwing] = []
        func dichtbij(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Bool {
            CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude)) < 40
        }
        for w in ws {
            guard w.bron != .knmi, let c = w.coordinate else { los.append(w); continue }
            if let i = clusters.firstIndex(where: { dichtbij($0.coordinate, c) }) {
                clusters[i].waarschuwingen.append(w)
            } else if let i = pins.firstIndex(where: { dichtbij($0.coordinate, c) }) {
                let p = pins.remove(at: i)
                let naam = [p.melding.locatie, p.melding.plaatsNaam].compactMap { $0 }.joined(separator: ", ")
                clusters.append(PlaatsCluster(plaats: naam, meldingen: [p.melding], coordinate: p.coordinate, adres: true,
                                              sleutel: "w-\(p.melding.guid)", waarschuwingen: [w]))
            } else {
                los.append(w)
            }
        }
        return (pins, clusters, los)
    }
}
