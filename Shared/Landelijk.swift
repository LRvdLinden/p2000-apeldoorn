import Foundation
import Observation
import CoreLocation
#if canImport(WidgetKit) && !os(tvOS)
import WidgetKit
#endif

/// The install ID that every API call sends in the header X-AAlerts-Installatie. Thread-safe (also used off the main
/// actor by P2000API). A widget has its own defaults, so it sends the ID of its app, shared through the App Group.
enum Installatie {
    static let header = "X-AAlerts-Installatie"
    private static let idKey = "install.id", appIDKey = "install.appID"
    private static let lock = NSLock()

    private static let isExtension = Bundle.main.bundleURL.pathExtension == "appex"

    /// This install's own random ID (created on first use, same value as before in InstallPing).
    static var eigenID: String {
        lock.lock(); defer { lock.unlock() }
        let d = UserDefaults.standard
        let id: String
        if let v = d.string(forKey: idKey) { id = v } else {
            id = UUID().uuidString.lowercased()
            d.set(id, forKey: idKey)
        }
        if !isExtension, AppGroup.defaults !== d, AppGroup.defaults.string(forKey: appIDKey) != id {
            AppGroup.defaults.set(id, forKey: appIDKey)
        }
        return id
    }

    /// The ID for the header: in an app its own ID, in a widget the ID of the app (nil until the app has run once).
    static var voorAPI: String? {
        isExtension ? AppGroup.defaults.string(forKey: appIDKey) : eigenID
    }
}

/// The area the list, the map and the pushes cover. Derived, never chosen directly: `regio` (as before), `nl` (Heel
/// Nederland ticked) or `straal` (Heel Nederland ticked and Mijn buurt on: its radius and centre, through the country).
enum Gebied: String, CaseIterable, Sendable {
    case regio, nl, straal
}

/// Parts of the app that the server can deliver for the area (field `onderdelen` of GET /v1/toegang; missing =
/// only `p2000`). Only these are asked with `gebied`; the rest stays regional.
enum Onderdeel: String, CaseIterable, Sendable {
    case p2000, waarschuwingen, nieuws, verkeer, lucht
}

/// Access to all P2000 alerts in the Netherlands for this device (GET /v1/toegang). Device-only: kept in the App Group
/// (so the widgets follow it), never synced through iCloud, because the access belongs to this one install.
/// With access, the place filter gets the option "Heel Nederland" on top; only when that is ticked does anything change.
@MainActor
@Observable
final class Landelijk {
    static let shared = Landelijk()

    /// Highest Mijn buurt radius for a device with access (other devices keep their own maximum).
    nonisolated static let maxKm: Double = 150

    private enum Sleutel {
        static let toegang = "landelijk.toegang", gecontroleerd = "landelijk.gecontroleerd", onderdelen = "landelijk.onderdelen"
        static let serverRegios = "landelijk.serverRegios"
        static let heelNL = "landelijk.heelNL", regios = "landelijk.regios"
        static let ankerLat = "landelijk.ankerLat", ankerLon = "landelijk.ankerLon", ankerKm = "landelijk.ankerKm"
    }
    nonisolated private static var d: UserDefaults { AppGroup.defaults }

    /// True when this install may see the whole country (answer of the server, cached 10 minutes).
    private(set) var toegang: Bool = false
    /// "Heel Nederland" at the top of the place filter (only shown with access).
    var heelNL: Bool = false {
        didSet {
            guard !laden, heelNL != oldValue else { return }
            Self.d.set(heelNL, forKey: Sleutel.heelNL)
            if heelNL { Task { await VeiligheidsregioStore.shared.laad() } }
            pasToe()
        }
    }
    /// Safety regions (numbers of /v1/veiligheidsregios) within Heel Nederland; empty = the whole country.
    var regios: Set<Int> = [] {
        didSet {
            guard !laden, regios != oldValue else { return }
            Self.d.set(regios.sorted(), forKey: Sleutel.regios)
            if Self.effectiefGebied != .regio { verversen() }
        }
    }

    @ObservationIgnored private var laden = true
    @ObservationIgnored private var bezig = false
    @ObservationIgnored private var laatsteEffectief: Gebied = .regio

    private init() {
        toegang = Self.d.bool(forKey: Sleutel.toegang)
        heelNL = Self.d.bool(forKey: Sleutel.heelNL)
        regios = Set((Self.d.array(forKey: Sleutel.regios) as? [Int]) ?? [])
        laatsteEffectief = Self.effectiefGebied
        laden = false
    }

    /// What is in use now.
    var effectief: Gebied { Self.effectiefGebied }

    /// Heel Nederland is on with Mijn buurt around the current location: the location has to be followed.
    var straalActief: Bool { Self.effectiefGebied == .straal && Self.d.string(forKey: "settings.radiusMode") != "vast" }

    // MARK: - Read from any thread (P2000API, filters, widgets)

    nonisolated static var heeftToegang: Bool { d.bool(forKey: Sleutel.toegang) }

    nonisolated static var effectiefGebied: Gebied {
        guard heeftToegang, d.bool(forKey: Sleutel.heelNL) else { return .regio }
        return d.bool(forKey: "settings.radiusEnabled") && straalCentrum != nil ? .straal : .nl
    }

    /// Centre of Mijn buurt (keys of AppSettings): the fixed point, or the last known location of this device.
    nonisolated static var straalCentrum: (lat: Double, lon: Double)? {
        if d.string(forKey: "settings.radiusMode") == "vast" {
            let lat = d.double(forKey: "settings.fixedLat"), lon = d.double(forKey: "settings.fixedLon")
            return lat == 0 && lon == 0 ? nil : (lat, lon)
        }
        return huidigeLocatie
    }

    /// The Mijn buurt radius in km (1–150).
    nonisolated static var straalKm: Double {
        let km = d.double(forKey: "settings.radiusKm")
        return min(max(km > 0 ? km : 5, 1), maxKm)
    }

    /// Last known location of this device (rounded to ~100 m by LocationManager; key of AppSettings.currentLat/Lon).
    nonisolated static var huidigeLocatie: (lat: Double, lon: Double)? {
        let lat = d.double(forKey: "currentLat"), lon = d.double(forKey: "currentLon")
        return lat == 0 && lon == 0 ? nil : (lat, lon)
    }

    /// The chosen safety regions (only while Heel Nederland is in use).
    nonisolated static var gekozenRegios: [Int] {
        effectiefGebied == .regio ? [] : ((d.array(forKey: Sleutel.regios) as? [Int]) ?? []).sorted()
    }

    /// True when the server said it filters on `regios` itself; otherwise the app filters by the region polygons.
    nonisolated static var serverFiltertRegios: Bool { d.bool(forKey: Sleutel.serverRegios) }

    /// The parts the server delivers for the area (always at least p2000).
    nonisolated static var onderdelen: Set<Onderdeel> {
        let lijst = (d.stringArray(forKey: Sleutel.onderdelen) ?? []).compactMap(Onderdeel.init(rawValue:))
        return Set(lijst).union([.p2000])
    }

    /// True when this part is asked for the area (access, Heel Nederland ticked, and the server offers the part).
    /// Then the place filter and Mijn buurt of the app are skipped for it: the server chose the area.
    nonisolated static func actief(_ o: Onderdeel) -> Bool {
        effectiefGebied != .regio && onderdelen.contains(o)
    }

    /// True when the place filter of the app does not apply for P2000 (the server already chose the area).
    nonisolated static var plaatsenOverslaan: Bool { actief(.p2000) }

    /// Extra parameters for GET /v1/meldingen. Empty for the working area (exactly the request of before).
    nonisolated static var meldingenQuery: [String: String] { query(.p2000) }

    /// Extra parameters (gebied, lat/lon/km for straal, regios) for the endpoint of this part; empty when regional.
    nonisolated static func query(_ o: Onderdeel) -> [String: String] {
        actief(o) ? gebiedQuery : [:]
    }

    nonisolated private static var gebiedQuery: [String: String] {
        var q: [String: String]
        switch effectiefGebied {
        case .regio:
            return [:]
        case .nl:
            q = ["gebied": "nl"]
        case .straal:
            guard let c = straalCentrum else { return ["gebied": "nl"] }
            q = ["gebied": "straal", "lat": String(format: "%.3f", c.lat), "lon": String(format: "%.3f", c.lon),
                 "km": String(format: "%g", (straalKm * 10).rounded() / 10)]
        }
        let r = gekozenRegios
        if !r.isEmpty { q["regios"] = r.map(String.init).joined(separator: ",") }
        return q
    }

    // MARK: - Access

    /// Asks the server at start and when the app comes to the foreground (at most every 10 minutes, unless forced).
    /// Without the endpoint, or for a device without access, the answer is "no": everything stays regional.
    func controleer(forceer: Bool = false) async {
        let laatst = Self.d.double(forKey: Sleutel.gecontroleerd)
        guard !bezig, forceer || Date.now.timeIntervalSince1970 - laatst > 600 else { return }
        bezig = true
        defer { bezig = false }
        guard let antwoord = await P2000API.shared.toegang() else { return } // no connection: keep what we had
        Self.d.set(Date.now.timeIntervalSince1970, forKey: Sleutel.gecontroleerd)
        let nieuweOnderdelen = antwoord.landelijk ? (antwoord.onderdelen ?? []).sorted() : []
        let anders = nieuweOnderdelen != (Self.d.stringArray(forKey: Sleutel.onderdelen) ?? []).sorted()
            || antwoord.regios != Self.serverFiltertRegios
        Self.d.set(nieuweOnderdelen, forKey: Sleutel.onderdelen)
        Self.d.set(antwoord.landelijk && antwoord.regios, forKey: Sleutel.serverRegios)
        if antwoord.landelijk, heelNL { Task { await VeiligheidsregioStore.shared.laad() } }
        guard antwoord.landelijk != toegang else {
            // Same access, but the server now delivers more (or fewer) parts: fetch them for the area.
            if anders, effectief != .regio { verversen() }
            return
        }
        toegang = antwoord.landelijk
        Self.d.set(antwoord.landelijk, forKey: Sleutel.toegang)
        if !antwoord.landelijk, heelNL {
            heelNL = false // calls pasToe()
        } else {
            pasToe()
        }
    }

    // MARK: - Changes

    /// Mijn buurt or the location changed (called by AppSettings and LocationManager). With Heel Nederland and Mijn buurt
    /// the list and the push registration follow it once it moved more than a tenth of the radius (at least 1 km).
    func buurtBijgewerkt() {
        guard toegang, heelNL else { return }
        if laatsteEffectief != effectief { pasToe(); return }
        guard effectief == .straal, let c = Self.straalCentrum else { return }
        let lat = Self.d.double(forKey: Sleutel.ankerLat), lon = Self.d.double(forKey: Sleutel.ankerLon)
        let km = Self.d.double(forKey: Sleutel.ankerKm)
        let verplaatst = lat == 0 && lon == 0 ? Double.infinity : AppSettings.distanceKm(lat, lon, c.lat, c.lon)
        guard verplaatst > max(1, Self.straalKm / 10) || abs(km - Self.straalKm) >= 0.5 else { return }
        buurtTaak?.cancel()
        buurtTaak = Task { [weak self] in
            // A slider sends many values: fetch once it stands still.
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled else { return }
            self?.verversen()
        }
    }
    @ObservationIgnored private var buurtTaak: Task<Void, Never>?

    private func pasToe() {
        let nu = effectief
        guard nu != laatsteEffectief else { return }
        laatsteEffectief = nu
        verversen()
    }

    /// Fetches everything again for the new area and re-registers for push.
    private func verversen() {
        laatsteEffectief = effectief
        if let c = Self.straalCentrum {
            Self.d.set(c.lat, forKey: Sleutel.ankerLat)
            Self.d.set(c.lon, forKey: Sleutel.ankerLon)
        }
        Self.d.set(Self.straalKm, forKey: Sleutel.ankerKm)
        MeldingStore.shared.gebiedGewijzigd()
        // The other parts follow the area too (each one only when the server offers it; otherwise the same request).
        Task {
            await WaarschuwingStore.shared.refresh()
            await NieuwsStore.shared.load(force: true)
            await HeliStore.shared.refresh()
            await VerkeerStore.shared.vernieuwOpnieuw()
        }
        AppSettings.shared.onNotificationSettingsChanged?()
        #if canImport(WidgetKit) && !os(tvOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    // MARK: - Local region filter (until the server filters on `regios` itself)

    /// False when the point lies outside every chosen safety region. Points without a spot, and a region list that
    /// is not loaded yet, are left to the server.
    func inGekozenRegio(lat: Double?, lon: Double?) -> Bool {
        let gekozen = Self.gekozenRegios
        guard !gekozen.isEmpty, !Self.serverFiltertRegios, let lat, let lon, lat != 0 || lon != 0 else { return true }
        let store = VeiligheidsregioStore.shared
        guard !store.regios.isEmpty else { return true }
        guard let r = store.regio(op: CLLocationCoordinate2D(latitude: lat, longitude: lon)) else { return false }
        return gekozen.contains(r.nr)
    }

    // MARK: - Push

    /// Fields for the push registration (POST /v1/devices). Empty without access: the registration stays as before.
    var pushVelden: [String: Any] {
        guard toegang else { return [:] }
        var velden: [String: Any]
        switch effectief {
        case .straal:
            guard let c = Self.straalCentrum else { return ["gebied": Gebied.nl.rawValue] }
            velden = ["gebied": Gebied.straal.rawValue, "radius_km": Self.straalKm, "lat": c.lat, "lon": c.lon]
        case .nl:
            velden = ["gebied": Gebied.nl.rawValue]
        case .regio:
            return ["gebied": Gebied.regio.rawValue]
        }
        velden["veiligheidsregios"] = Self.gekozenRegios
        return velden
    }
}
