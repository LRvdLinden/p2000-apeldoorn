package nl.lrvdlinden.aalerts.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import nl.lrvdlinden.aalerts.ZONE
import java.time.Instant
import java.time.LocalDate

/** Alerts, warnings and helicopters in memory, refreshed by the screens (15 s for alerts, 10 s for helicopters). */
object Store {
    var meldingen by mutableStateOf<List<Melding>>(emptyList()); private set
    /** The border of the safety region as rings of [lon, lat] (the order the map wants), asked once. */
    var regio by mutableStateOf<List<List<List<Double>>>>(emptyList()); private set
    suspend fun laadRegio() { if (regio.isEmpty()) regio = Api.regio().map { ring -> ring.filter { it.size == 2 }.map { listOf(it[1], it[0]) } } }
    /** The 25 safety regions (layer "Veiligheidsregio's"), rings already as [lon, lat]; asked until it worked once. */
    var veiligheidsregios by mutableStateOf<List<VeiligheidsRegio>>(emptyList()); private set
    suspend fun laadVeiligheidsregios() {
        if (veiligheidsregios.isNotEmpty()) return
        runCatching { Api.veiligheidsregios().regios }.getOrNull()?.takeIf { it.isNotEmpty() }?.let { l ->
            veiligheidsregios = l.sortedBy { it.nr }.map { r -> r.copy(vlakken = r.vlakken.map { ring -> ring.filter { it.size >= 2 }.map { listOf(it[1], it[0]) } }) }
            Settings.controleerEigenRegio(veiligheidsregios)
        }
    }
    /** Alerts of an opened incident that the server knows but the list does not hold (any more). */
    var incidentExtra by mutableStateOf<List<Melding>>(emptyList()); private set
    /** The list plus those extra alerts: what the timeline of an alert is built from. */
    val metVerloop: List<Melding> get() = if (incidentExtra.isEmpty()) meldingen else meldingen + incidentExtra.filter { e -> meldingen.none { it.guid == e.guid } }
    /** Asks the server for every alert of the incident of this alert. */
    suspend fun laadVerloop(m: Melding) {
        if (m.incident == null) return
        val nieuw = Api.verloop(m.guid).filter { a -> meldingen.none { it.guid == a.guid } && incidentExtra.none { it.guid == a.guid } }
        if (nieuw.isNotEmpty()) incidentExtra = (incidentExtra + nieuw).takeLast(80)
    }
    var waarschuwingen by mutableStateOf<List<Waarschuwing>>(emptyList()); private set
    var alleWaarschuwingen by mutableStateOf<List<Waarschuwing>>(emptyList()); private set
    var helikopters by mutableStateOf<List<Helikopter>>(emptyList()); private set
    var loading by mutableStateOf(false); private set
    var error by mutableStateOf<String?>(null); private set
    var lastUpdated by mutableStateOf<Instant?>(null); private set
    private val lock = Mutex()

    suspend fun refresh() = lock.withLock {
        loading = true
        try {
            meldingen = Api.meldingen(300).sortedByDescending { it.millis }
            InAppAlarm.handle(meldingen)
            error = null
            lastUpdated = Instant.now()
        } catch (e: Exception) {
            error = e.message
        } finally { loading = false }
        runCatching { waarschuwingen = Api.waarschuwingen(7) }
    }

    suspend fun refreshAlleWaarschuwingen() { runCatching { alleWaarschuwingen = Api.waarschuwingen(30) } }
    suspend fun refreshHelikopters() { val r = Api.helikoptersVol(); helikopters = r.helikopters; heliInzet = r.inzet }
    /** Lifeliners that were probably cancelled on their way to an alert, or did not take off. */
    var heliInzet by mutableStateOf<List<HeliInzet>>(emptyList()); private set
    fun inzetVoor(guid: String) = heliInzet.firstOrNull { it.guid == guid }
    /** The last cancellation of this helicopter, at most half an hour ago. */
    fun annuleringVan(heliId: String) = heliInzet.firstOrNull { x -> x.heli == heliId && x.geannuleerd && (parseInstant(x.at)?.let { java.time.Duration.between(it, java.time.Instant.now()).toMinutes() < 30 } ?: false) }
    var lucht by mutableStateOf<List<Helikopter>>(emptyList()); private set
    suspend fun refreshLucht(aan: Boolean) { lucht = if (aan) Api.lucht() else emptyList(); if (aan) luchtAlle = lucht }
    /** Unfiltered, for the numbers in the list of choices. */
    var luchtAlle by mutableStateOf<List<Helikopter>>(emptyList()); private set
    suspend fun refreshLuchtAlle() { luchtAlle = Api.lucht() }

    /** Traffic (NDW) and fixed speed cameras: refreshed every minute while the map shows one of the two layers. */
    var verkeer by mutableStateOf<VerkeerResponse?>(null); private set
    suspend fun refreshVerkeer(landelijk: Boolean = false) { Api.verkeer(landelijk)?.let { verkeer = it } }
    /** Traffic for tab Actueel: always the region (or the area per device), apart from the map layer "Heel Nederland". */
    var verkeerBuurt by mutableStateOf<VerkeerResponse?>(null); private set
    private var verkeerBuurtGeladen = 0L
    suspend fun refreshVerkeerBuurt(force: Boolean = false) {
        if (!force && verkeerBuurt != null && System.currentTimeMillis() - verkeerBuurtGeladen < 60_000) return
        Api.verkeer(false)?.let { verkeerBuurt = it; verkeerBuurtGeladen = System.currentTimeMillis() }
    }

    /** KNMI codes in all of the Netherlands: refreshed every 5 minutes while that map layer is on. */
    var weerNL by mutableStateOf<List<WeerCodeGebied>>(emptyList()); private set
    suspend fun refreshWeerNL() { Api.weerLandelijk()?.let { weerNL = it } }

    /** Hospitals and bases: loaded once. */
    var locaties by mutableStateOf<List<Locatie>>(emptyList()); private set
    suspend fun loadLocaties() { if (locaties.isEmpty()) locaties = Api.locaties() }

    fun melding(guid: String) = meldingen.firstOrNull { it.guid == guid }
    fun waarschuwing(id: String) = (waarschuwingen + alleWaarschuwingen).firstOrNull { it.id == id }

    /** Active KNMI codes for the bar above the list. */
    /** Bar at the top of the pager: a missing child (AMBER Alert, Vermist Kind Alert) first, then the KNMI codes. */
    val knmiActief: List<Waarschuwing> get() = waarschuwingen.filter { it.isKind && it.isActief }.sortedByDescending { it.startAt } +
        // A running VNOG incident next: it stays in the bar until VNOG closes it.
        waarschuwingen.filter { it.isVnog && it.isActief && Settings.matchesList(it) }.sortedByDescending { it.startAt } +
        waarschuwingen.filter { it.bron == "knmi" && !it.isBeeindigd && (!Landelijk.actief || Settings.matchesList(it)) }

    fun stats(day: LocalDate): DayStats = DayStats(day, meldingen)
}

/** Statistics for one day (computed in the app, like on iOS). */
class DayStats(val day: LocalDate, list: List<Melding>) {
    var totaal = 0; private set
    var totaalTotNu = 0; private set
    val perDienst = mutableMapOf<Dienst, Int>()
    val perPrioriteit = mutableMapOf<String, Int>()
    val perCategorie = mutableMapOf<String, Int>()
    val perUur = IntArray(24)

    init {
        val now = java.time.ZonedDateTime.now(ZONE)
        val nowSec = now.toLocalTime().toSecondOfDay()
        for (m in list) {
            val z = m.datum.atZone(ZONE)
            if (z.toLocalDate() != day) continue
            totaal++
            perDienst[m.soort] = (perDienst[m.soort] ?: 0) + 1
            m.prioriteit?.takeIf { it.isNotBlank() && it.lowercase() != "onbekend" }?.uppercase()?.let { perPrioriteit[it] = (perPrioriteit[it] ?: 0) + 1 }
            m.categorie?.takeIf { it.isNotBlank() }?.let { perCategorie[it] = (perCategorie[it] ?: 0) + 1 }
            perUur[z.hour]++
            if (z.toLocalTime().toSecondOfDay() <= nowSec) totaalTotNu++
        }
    }
}
