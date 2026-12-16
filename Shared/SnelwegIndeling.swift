import Foundation

/// Screen layout of the motorway signs (2.1.1, build 139): always upright, "Li" left and "Re" right of the carriageway
/// (seen in its direction of travel, worked out on screen from the direction of the road at that spot), at a fixed
/// distance in points from the road, and thinned out when zoomed out so that no two signs touch.
/// Plain arithmetic (no SwiftUI or MapKit), so it can be tested anywhere.
enum SnelwegIndeling {
    /// One sign (a hectometre sign with the matrix sign of the same carriageway under it, or one of the two).
    struct Kandidaat: Sendable {
        let id: String
        let lat: Double
        let lon: Double
        /// Direction of travel of the carriageway in degrees (0 = north, clockwise).
        let richting: Double
        /// "Li": left of the road; otherwise right.
        let links: Bool
        /// Size of the whole drawing in points.
        let breedte: Double
        let hoogte: Double
        /// Lower comes first when thinning out (0 = with a matrix sign: live information).
        let prioriteit: Int
        /// Order along the road (the kilometre), so that thinning drops every other sign.
        let volgorde: Double
    }

    /// Where the drawing goes relative to its spot on the road, in screen points (x to the right, y down).
    struct Plaatsing: Equatable, Sendable {
        /// Middle of the drawing.
        let dx: Double
        let dy: Double
        /// Unit vector from the road to the drawing.
        let nx: Double
        let ny: Double
        /// Free space between the road and the edge of the drawing (the dotted line).
        let tussenruimte: Double
    }

    /// The drawing beside the road: on the side of its carriageway, its nearest edge `tussenruimte` points from the road.
    static func plaatsing(richting: Double, heading: Double, links: Bool, breedte: Double, hoogte: Double,
                          tussenruimte: Double) -> Plaatsing {
        // On screen the road runs at angle t (0 = up); to the right of the direction of travel is (cos t, sin t).
        let t = (richting - heading) * Double.pi / 180
        let kant: Double = links ? -1 : 1
        let nx = cos(t) * kant
        let ny = sin(t) * kant
        // Distance from the middle of a box to its edge in the direction (nx, ny).
        let rand = abs(nx) * breedte / 2 + abs(ny) * hoogte / 2
        let d = tussenruimte + rand
        return Plaatsing(dx: nx * d, dy: ny * d, nx: nx, ny: ny, tussenruimte: tussenruimte)
    }

    /// Point on screen (relative to the first sign) of a coordinate, for a map turned to `heading`.
    static func schermpunt(lat: Double, lon: Double, lat0: Double, lon0: Double, meterPerPunt: Double, heading: Double) -> (x: Double, y: Double) {
        let oost = (lon - lon0) * 111_320 * cos(lat0 * Double.pi / 180) / meterPerPunt
        let noord = (lat - lat0) * 111_320 / meterPerPunt
        let h = heading * Double.pi / 180
        return (oost * cos(h) - noord * sin(h), -(noord * cos(h) + oost * sin(h)))
    }

    /// The ids of the signs that fit: signs with a matrix sign first, then along the road; a sign whose box (with a
    /// small margin) would touch one already placed is left out. Without a scale everything stays.
    static func zichtbaar(_ lijst: [Kandidaat], meterPerPunt: Double?, heading: Double, tussenruimte: Double,
                          marge: Double = 4) -> Set<String> {
        guard let mpp = meterPerPunt, mpp > 0, let eerste = lijst.first else { return Set(lijst.map(\.id)) }
        let volgorde = lijst.sorted { ($0.prioriteit, $0.volgorde, $0.id) < ($1.prioriteit, $1.volgorde, $1.id) }
        var vakken: [(x0: Double, y0: Double, x1: Double, y1: Double)] = []
        var ids = Set<String>()
        for k in volgorde {
            let p = schermpunt(lat: k.lat, lon: k.lon, lat0: eerste.lat, lon0: eerste.lon, meterPerPunt: mpp, heading: heading)
            let pl = plaatsing(richting: k.richting, heading: heading, links: k.links, breedte: k.breedte, hoogte: k.hoogte,
                               tussenruimte: tussenruimte)
            let cx = p.x + pl.dx, cy = p.y + pl.dy
            let vak = (x0: cx - k.breedte / 2 - marge, y0: cy - k.hoogte / 2 - marge, x1: cx + k.breedte / 2 + marge, y1: cy + k.hoogte / 2 + marge)
            let raakt = vakken.contains { v in vak.x0 < v.x1 && v.x0 < vak.x1 && vak.y0 < v.y1 && v.y0 < vak.y1 }
            if !raakt {
                vakken.append(vak)
                ids.insert(k.id)
            }
        }
        return ids
    }
}
