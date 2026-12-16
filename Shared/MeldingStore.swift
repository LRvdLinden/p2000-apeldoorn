import Foundation
import Observation
#if canImport(WidgetKit) && !os(tvOS)
import WidgetKit
#endif

/// Keeps the live list of alerts from the app's own API. Polls while the app is active and
/// caches the last result in the App Group (also read by the widgets) for an instant start.
@MainActor
@Observable
final class MeldingStore {
    static let shared = MeldingStore()

    private(set) var meldingen: [Melding] = []
    /// Alerts of an opened incident that the server knows but the list does not hold (any more).
    private(set) var incidentExtra: [Melding] = []
    /// The list plus those extra alerts: what the timeline of an alert is built from.
    var metVerloop: [Melding] {
        incidentExtra.isEmpty ? meldingen : meldingen + incidentExtra.filter { e in !meldingen.contains { $0.guid == e.guid } }
    }
    /// Extra things to fetch with the Verloop (the iPhone/iPad/Mac app: official messages of the incident, 2.1.1).
    @ObservationIgnored var extraVerloop: ((Melding) async -> Void)?

    /// Asks the server for every alert of the incident of this alert.
    func laadVerloop(_ m: Melding) async {
        if let extraVerloop { Task { await extraVerloop(m) } }
        guard m.incident != nil else { return }
        let alle = await P2000API.shared.verloop(guid: m.guid)
        let nieuw = alle.filter { a in !meldingen.contains { $0.guid == a.guid } && !incidentExtra.contains { $0.guid == a.guid } }
        if !nieuw.isEmpty { incidentExtra = Array((incidentExtra + nieuw).suffix(80)) }
    }
    private(set) var lastUpdated: Date?
    private(set) var isLoading = false
    private(set) var isOnline = true
    /// One failed poll is not "offline" yet (a short network blip); two in a row are.
    @ObservationIgnored private var mislukt = 0
    private(set) var errorMessage: String?

    /// Called with alerts that arrived since the previous refresh (used for local notifications on macOS).
    @ObservationIgnored var onNew: (([Melding]) -> Void)?

    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var knownIDs: Set<String> = []
    @ObservationIgnored private let api = P2000API.shared
    @ObservationIgnored private var limit = 500
    @ObservationIgnored private var didReloadWidgets = false

    private init() {
        loadCache()
    }

    // MARK: - Loading

    @ObservationIgnored private var bezig: Task<Void, Never>?

    /// Fetches the latest alerts from the app's own API. A refresh that is already running is awaited instead of
    /// skipped; with `opnieuw` it is cancelled and a new one starts. That matters when the app comes back: a request
    /// from before the app went to the background can still hang there (dead connection, up to the 20 s timeout),
    /// and the timeline then stayed on the old list until a pull to refresh.
    func refresh(opnieuw: Bool = false) async {
        if let bezig {
            if !opnieuw { await bezig.value; return }
            bezig.cancel()
        }
        let taak: Task<Void, Never> = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.haal()
        }
        bezig = taak
        await taak.value
        if bezig == taak { bezig = nil }
    }

    private func haal() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let fresh = try await api.meldingen(limit: limit)
            let newOnes = knownIDs.isEmpty ? [] : fresh.filter { !knownIDs.contains($0.guid) }
            meldingen = fresh
            knownIDs.formUnion(fresh.map(\.guid))
            lastUpdated = .now
            isOnline = true
            mislukt = 0
            errorMessage = nil
            saveCache()
            if !newOnes.isEmpty { onNew?(newOnes) }
            #if canImport(WidgetKit) && !os(tvOS)
            if !newOnes.isEmpty || !didReloadWidgets {
                didReloadWidgets = true
                WidgetCenter.shared.reloadAllTimelines()
            }
            #endif
        } catch {
            // Cancelled because a new refresh took over (app back in the foreground): not a failure.
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { return }
            mislukt += 1
            if mislukt >= 2 || meldingen.isEmpty { isOnline = false }
            errorMessage = error.localizedDescription
        }
    }

    /// The area changed (nationwide access: region, all of the Netherlands or a radius): fetch the list again.
    /// The known IDs are forgotten first, so the alerts of the new area do not count as new (no alarm for each of them).
    func gebiedGewijzigd() {
        knownIDs = []
        incidentExtra = []
        guard pollTask != nil || bezig != nil || !meldingen.isEmpty else { return }
        Task { await refresh(opnieuw: true) }
    }

    /// Starts polling every 15 seconds; call when the scene becomes active.
    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            // First round right away and fresh: never wait for a request left over from the background.
            var eerste = true
            while !Task.isCancelled {
                await self?.refresh(opnieuw: eerste)
                eerste = false
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
        bezig?.cancel()
        bezig = nil
    }

    /// Finds an alert (e.g. from a push notification), fetching it if it is not in the list.
    func melding(guid: String) async -> Melding? {
        if let m = meldingen.first(where: { $0.guid == guid }) { return m }
        return try? await api.melding(guid: guid)
    }

    func registerView(_ m: Melding) {
        Task { await api.incrementViews(guid: m.guid) }
    }

    // MARK: - Derived

    /// Alerts stay on the timeline for 24 hours.
    nonisolated static let timelineWindow: TimeInterval = 24 * 60 * 60

    /// `buitenFilters`: while searching, also find alerts that the list filters would hide.
    func filtered(_ settings: AppSettings, search: String = "", onlyBewaard: Bool = false, buitenFilters: Bool = false) -> [Melding] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let cutoff = Date.now.addingTimeInterval(-Self.timelineWindow)
        return meldingen.filter { m in
            if onlyBewaard { return settings.bewaard.contains(m.guid) }
            // The timeline only shows the last 24 hours.
            guard m.datum >= cutoff else { return false }
            // A followed capcode is always shown, also outside the list filters.
            let alles = buitenFilters && !q.isEmpty
            // A followed capcode does not get past the radius of Mijn buurt.
            guard alles || ((settings.matchesList(m) || (settings.volgtCapcode(m) && settings.binnenStraal(m))) && !settings.isVerborgenSoort(m)) else { return false }
            if !alles && settings.hideRead && settings.isRead(m) { return false }
            // 2.1.1: filter Persalarm (only press alerts of the police).
            if !alles && settings.alleenPersalarm && m.persalarm != true { return false }
            guard !q.isEmpty else { return true }
            return ([m.title, m.stad ?? "", m.locatie ?? "", m.categorie ?? "", m.capcode ?? "", m.fullMelding ?? ""] + m.eenheden.flatMap { [$0.code ?? "", $0.naam ?? ""] })
                .contains { $0.lowercased().contains(q) }
        }
    }

    /// Groups by calendar day, newest day first.
    static func groupedByDay(_ list: [Melding]) -> [(day: Date, items: [Melding])] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: list) { cal.startOfDay(for: $0.datum) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0]!.sorted { $0.datum > $1.datum }) }
    }

    /// Today's counts per discipline (same tiles as "P2000 Statistieken" on the website).
    var vandaag: (totaal: Int, perDienst: [Dienst: Int]) {
        let s = statsVandaag
        return (s.totaal, s.perDienst)
    }

    /// Statistics are kept for today and yesterday only, computed from the alerts.
    var statsVandaag: DayStats { DayStats(day: .now, meldingen: meldingen) }
    var statsGisteren: DayStats {
        DayStats(day: Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now, meldingen: meldingen)
    }

    // MARK: - Cache


    private func loadCache() {
        let list = AppGroup.readCache()
        guard !list.isEmpty else { return }
        meldingen = list
        knownIDs = Set(list.map(\.guid))
    }

    private func saveCache() {
        let list = meldingen
        Task.detached(priority: .utility) { AppGroup.writeCache(list) }
    }
}
