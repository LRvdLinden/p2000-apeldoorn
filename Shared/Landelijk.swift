import Foundation
import Observation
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

/// The area the list, the map and the pushes cover. Only a device that has been given access in beheer can choose
/// anything other than `regio`; every other device keeps the working area, exactly as before.
enum Gebied: String, CaseIterable, Sendable {
    case regio, nl, straal
}

/// Parts of the app that the server can deliver for the chosen area (field `onderdelen` of GET /v1/toegang; missing =
/// only `p2000`). Only these are asked with `gebied`; the rest stays regional.
enum Onderdeel: String, CaseIterable, Sendable {
    case p2000, waarschuwingen, nieuws, verkeer, lucht
}

/// Access to all P2000 alerts in the Netherlands for this device (GET /v1/toegang). Device-only: kept in the App Group
/// (so the widgets follow it), never synced through iCloud, because the access belongs to this one install.
@MainActor
@Observable
final class Landelijk {
    static let shared = Landelijk()

    nonisolated static let straalBereik: ClosedRange<Double> = 5...150
    nonisolated static let straalStandaard: Double = 25

    private enum Sleutel {
        static let toegang = "landelijk.toegang", gecontroleerd = "landelijk.gecontroleerd", onderdelen = "landelijk.onderdelen"
        static let gebied = "landelijk.gebied", straalKm = "landelijk.straalKm"
        static let ankerLat = "landelijk.ankerLat", ankerLon = "landelijk.ankerLon"
    }
    nonisolated private static var d: UserDefaults { AppGroup.defaults }

    /// True when this install may see the whole country (answer of the server, cached 10 minutes).
    private(set) var toegang: Bool = false
    /// The choice in Filteren › Gebied (only shown with access).
    var gebied: Gebied = .regio {
        didSet {
            guard !laden, gebied != oldValue else { return }
            Self.d.set(gebied.rawValue, forKey: Sleutel.gebied)
            pasToe()
        }
    }
    /// Radius around the current location for `straal` (5–150 km).
    var straalKm: Double = Landelijk.straalStandaard {
        didSet {
            guard !laden, straalKm != oldValue else { return }
            Self.d.set(straalKm, forKey: Sleutel.straalKm)
            straalTaak?.cancel()
            straalTaak = Task { [weak self] in
                // A slider sends many values: fetch once it stands still.
                try? await Task.sleep(for: .seconds(0.8))
                guard !Task.isCancelled, let self, self.effectief == .straal else { return }
                self.verversen()
            }
        }
    }

    @ObservationIgnored private var laden = true
    @ObservationIgnored private var straalTaak: Task<Void, Never>?
    @ObservationIgnored private var bezig = false
    @ObservationIgnored private var laatsteEffectief: Gebied = .regio

    private init() {
        toegang = Self.d.bool(forKey: Sleutel.toegang)
        gebied = Gebied(rawValue: Self.d.string(forKey: Sleutel.gebied) ?? "") ?? .regio
        let km = Self.d.double(forKey: Sleutel.straalKm)
        straalKm = km > 0 ? min(max(km, Self.straalBereik.lowerBound), Self.straalBereik.upperBound) : Self.straalStandaard
        laatsteEffectief = effectief
        laden = false
    }

    /// What is in use now: `regio` without access, and also for `straal` while the location is not known yet.
    var effectief: Gebied { Self.effectiefGebied }

    var straalActief: Bool { toegang && gebied == .straal }

    // MARK: - Read from any thread (P2000API, filters, widgets)

    nonisolated static var effectiefGebied: Gebied {
        guard d.bool(forKey: Sleutel.toegang) else { return .regio }
        let g = Gebied(rawValue: d.string(forKey: Sleutel.gebied) ?? "") ?? .regio
        if g == .straal && huidigeLocatie == nil { return .regio }
        return g
    }

    nonisolated static var effectiefStraalKm: Double {
        let km = d.double(forKey: Sleutel.straalKm)
        return min(max(km > 0 ? km : straalStandaard, straalBereik.lowerBound), straalBereik.upperBound)
    }

    /// Last known location of this device (rounded to ~100 m by LocationManager; key of AppSettings.currentLat/Lon).
    nonisolated static var huidigeLocatie: (lat: Double, lon: Double)? {
        let lat = d.double(forKey: "currentLat"), lon = d.double(forKey: "currentLon")
        return lat == 0 && lon == 0 ? nil : (lat, lon)
    }

    /// The parts the server delivers for the area (always at least p2000).
    nonisolated static var onderdelen: Set<Onderdeel> {
        let lijst = (d.stringArray(forKey: Sleutel.onderdelen) ?? []).compactMap(Onderdeel.init(rawValue:))
        return Set(lijst).union([.p2000])
    }

    /// True when this part is asked for the chosen area (nationwide access, nl or straal, and the server offers it).
    /// Then the local place filters and Mijn buurt of the app are skipped for it: the server chose the area.
    nonisolated static func actief(_ o: Onderdeel) -> Bool {
        effectiefGebied != .regio && onderdelen.contains(o)
    }

    /// True when the place filter of the app does not apply for P2000 (the server already chose the area).
    nonisolated static var plaatsenOverslaan: Bool { actief(.p2000) }

    /// Extra parameters for GET /v1/meldingen. Empty for the working area (exactly the request of before).
    nonisolated static var meldingenQuery: [String: String] { query(.p2000) }

    /// Extra parameters (gebied, and lat/lon/km for straal) for the endpoint of this part; empty when it stays regional.
    nonisolated static func query(_ o: Onderdeel) -> [String: String] {
        actief(o) ? gebiedQuery : [:]
    }

    nonisolated private static var gebiedQuery: [String: String] {
        switch effectiefGebied {
        case .regio:
            return [:]
        case .nl:
            return ["gebied": "nl"]
        case .straal:
            guard let c = huidigeLocatie else { return [:] }
            return ["gebied": "straal", "lat": String(format: "%.3f", c.lat), "lon": String(format: "%.3f", c.lon),
                    "km": String(Int(effectiefStraalKm.rounded()))]
        }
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
        let onderdelenAnders = nieuweOnderdelen != (Self.d.stringArray(forKey: Sleutel.onderdelen) ?? []).sorted()
        Self.d.set(nieuweOnderdelen, forKey: Sleutel.onderdelen)
        guard antwoord.landelijk != toegang else {
            // Same access, but the server now delivers more (or fewer) parts: fetch them for the area.
            if onderdelenAnders, effectief != .regio { verversen() }
            return
        }
        toegang = antwoord.landelijk
        Self.d.set(antwoord.landelijk, forKey: Sleutel.toegang)
        if !antwoord.landelijk, gebied != .regio {
            gebied = .regio // calls pasToe()
        } else {
            pasToe()
        }
    }

    // MARK: - Changes

    /// The current location moved (called by LocationManager). With `straal` the list and the push registration follow
    /// it once it moved more than a tenth of the radius (at least 1 km).
    func locatieBijgewerkt() {
        guard toegang else { return }
        if laatsteEffectief != effectief { pasToe(); return }
        guard effectief == .straal, let c = Self.huidigeLocatie else { return }
        let lat = Self.d.double(forKey: Sleutel.ankerLat), lon = Self.d.double(forKey: Sleutel.ankerLon)
        let verplaatst = lat == 0 && lon == 0 ? Double.infinity : AppSettings.distanceKm(lat, lon, c.lat, c.lon)
        guard verplaatst > max(1, Self.effectiefStraalKm / 10) else { return }
        verversen()
    }

    private func pasToe() {
        let nu = effectief
        guard nu != laatsteEffectief || nu == .straal else { return }
        laatsteEffectief = nu
        verversen()
    }

    /// Fetches the list again for the new area and re-registers for push.
    private func verversen() {
        if let c = Self.huidigeLocatie {
            Self.d.set(c.lat, forKey: Sleutel.ankerLat)
            Self.d.set(c.lon, forKey: Sleutel.ankerLon)
        }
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

    // MARK: - Push

    /// Fields for the push registration (POST /v1/devices). Empty without access: the registration stays as before.
    var pushVelden: [String: Any] {
        guard toegang else { return [:] }
        switch effectief {
        case .straal:
            guard let c = Self.huidigeLocatie else { return ["gebied": Gebied.regio.rawValue] }
            return ["gebied": Gebied.straal.rawValue, "radius_km": min(Self.effectiefStraalKm, 150), "lat": c.lat, "lon": c.lon]
        case .nl:
            return ["gebied": Gebied.nl.rawValue]
        case .regio:
            return ["gebied": Gebied.regio.rawValue]
        }
    }
}
