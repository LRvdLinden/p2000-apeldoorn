package nl.lrvdlinden.aalerts.data

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import nl.lrvdlinden.aalerts.ZONE
import nl.lrvdlinden.aalerts.tr
import java.time.Instant
import java.time.LocalDate

// 2.1.1 Databronnen (same contract as iOS and the website): official statistics of police, fire brigade and ambulance,
// helicopters and emergency service locations, all through api.a-alerts.nl in one generic format (StatBlock), and the
// official messages (police news, missing persons, wanted, witness calls, safety regions). Every field is optional:
// what the server does not send is left out, never invented. 0, unknown and not available stay apart.

@Serializable
data class StatBron(
    val id: String = "",
    val naam: String = "",
    val url: String? = null,
    val licentie: String? = null,
    val bronvermelding: String? = null,
)

@Serializable
data class StatGeo(val niveau: String? = null, val code: String? = null, val naam: String? = null)

@Serializable
data class StatPeriode(val type: String? = null, val van: String? = null, val tot: String? = null, val label: String? = null)

@Serializable
data class Kerncijfer(
    val id: String = "",
    val label: String = "",
    val waarde: Double? = null,
    val eenheid: String? = null,
    /** ok | nul | onbekend | niet_beschikbaar */
    val status: String? = null,
    val vorige: Double? = null,
    @SerialName("verandering_pct") val veranderingPct: Double? = null,
    @SerialName("per_1000") val per1000: Double? = null,
    val kleur: String? = null,
    /** Overview: the category this figure belongs to (politie, brandweer, …): tapping opens it. */
    val doel: String? = null,
    /** Overview: the tab of that category, when the server names one. */
    val tab: String? = null,
    /** Overview: every figure has its own period and source (the server sends the source as its name). */
    val periode: StatPeriode? = null,
    @SerialName("bron") val bronRaw: JsonElement? = null,
    val bronvermelding: String? = null,
    val gepubliceerd: String? = null,
    val voorlopig: Boolean? = null,
    /** Short explanation ("Een waargenomen vlucht is geen hulpdienstinzet"). */
    val uitleg: String? = null,
) {
    val bronNaam: String? get() = when (val b = bronRaw) {
        is JsonPrimitive -> b.contentOrNull
        is JsonObject -> (b["naam"] as? JsonPrimitive)?.contentOrNull
        else -> null
    }?.takeIf { it.isNotBlank() }
}

@Serializable
data class StatPunt(val x: String = "", val label: String? = null, val waarde: Double? = null, val voorlopig: Boolean = false)

@Serializable
data class StatReeks(
    val id: String = "",
    val label: String = "",
    val type: String = "lijn",
    val eenheid: String? = null,
    val kleur: String? = null,
    val punten: List<StatPunt> = emptyList(),
    val vergelijk: List<StatPunt>? = null,
    @SerialName("vergelijk_label") val vergelijkLabel: String? = null,
)

@Serializable
data class VerdelingItem(val id: String = "", val label: String = "", val waarde: Double? = null, val aandeel: Double? = null, val kleur: String? = null)

@Serializable
data class StatVerdeling(val id: String = "", val label: String = "", val type: String = "hbar", val eenheid: String? = null, val kleur: String? = null, val items: List<VerdelingItem> = emptyList())

/** Hour × day: x = "0".."23", y = "ma".."zo", waarden[y][x]. */
@Serializable
data class StatHeatmap(val x: List<String> = emptyList(), val y: List<String> = emptyList(), val waarden: List<List<Double?>> = emptyList(), val label: String? = null, val kleur: String? = null)

@Serializable
data class StatMeta(
    @SerialName("cache_tot") val cacheTot: String? = null,
    @SerialName("volgende_sync") val volgendeSync: String? = null,
    /** A remark of the server ("MMT-standplaatsen zijn landelijk", "opgebouwd sinds de eerste vlucht"). */
    val opmerking: String? = null,
    val totaal: Int? = null,
)

@Serializable
data class StatBlock(
    val bron: StatBron? = null,
    val tab: String? = null,
    val geo: StatGeo? = null,
    val periode: StatPeriode? = null,
    val gepubliceerd: String? = null,
    val gesynchroniseerd: String? = null,
    val voorlopig: Boolean = false,
    val beschikbaar: Boolean = true,
    val reden: String? = null,
    val filters: List<String> = emptyList(),
    val kerncijfers: List<Kerncijfer> = emptyList(),
    val reeksen: List<StatReeks> = emptyList(),
    val verdelingen: List<StatVerdeling> = emptyList(),
    val heatmap: StatHeatmap? = null,
    /** GeoJSON FeatureCollection (points or neighbourhood areas with properties.waarde). */
    val kaart: JsonElement? = null,
    val tabel: JsonElement? = null,
    val items: JsonElement? = null,
    val meta: StatMeta? = null,
) {
    /** Nothing to draw (no figures, series, lists, map or items). */
    val leeg: Boolean get() = kerncijfers.isEmpty() && reeksen.isEmpty() && verdelingen.isEmpty() && heatmap == null &&
        (kaart == null || kaart is JsonNull) && (tabel == null || tabel is JsonNull) && itemLijst.isEmpty()
    val itemLijst: List<JsonObject> get() = (items as? JsonArray)?.mapNotNull { it as? JsonObject } ?: emptyList()
}

@Serializable
data class StatTab(val id: String = "", val label: String = "", val beschikbaar: Boolean = true, val reden: String? = null)

/** GET /v1/statistics/sources: one source with what it can deliver. */
@Serializable
data class StatSource(
    val id: String = "",
    val naam: String = "",
    val categorie: String? = null,
    val type: String? = null,
    val url: String? = null,
    val licentie: String? = null,
    val bronvermelding: String? = null,
    val frequentie: String? = null,
    val actief: Boolean = true,
    val beschikbaar: Boolean = false,
    val reden: String? = null,
    val tabs: List<StatTab> = emptyList(),
    @SerialName("laatste_sync") val laatsteSync: String? = null,
    @SerialName("laatste_succes") val laatsteSucces: String? = null,
    val status: String? = null,
    @SerialName("nieuwste_periode") val nieuwstePeriode: String? = null,
    @SerialName("oudste_periode") val oudstePeriode: String? = null,
    val filters: List<String> = emptyList(),
    /** Hidden in the beheer (the whole source or some tabs). */
    val verborgen: Boolean = false,
    @SerialName("verborgen_tabs") val verborgenTabs: List<String> = emptyList(),
    /** The first tab with data (the category opens on it). */
    @SerialName("standaard_tab") val standaardTab: String? = null,
    /** Only part of the data (e.g. stations, but no imported figures yet): [opmerking] says why. */
    val gedeeltelijk: Boolean = false,
    val opmerking: String? = null,
) {
    val bruikbaar: Boolean get() = actief && beschikbaar && !verborgen
    /** A source with statistics tabs; an import source may not be available itself while tabs from other data are (stations). */
    val metTabs: Boolean get() = actief && !verborgen && tabs.isNotEmpty()
    fun tabAan(id: String): Boolean = metTabs && id !in verborgenTabs && tabs.any { it.id == id && it.beschikbaar }
}

/** GET /v1/regions: one area. */
@Serializable
data class StatRegio(val code: String = "", val naam: String = "", val niveau: String = "", val parent: String? = null, val lat: Double? = null, val lon: Double? = null)

/** An official message (§4): police news, missing person, wanted, witness call, safety region incident, press alarm. */
@Serializable
data class Bericht(
    val id: String = "",
    val bron: String = "",
    val soort: String = "nieuws",
    val titel: String = "",
    val intro: String? = null,
    @SerialName("tekst_html") val tekstHtml: String? = null,
    val plaats: String? = null,
    @SerialName("gemeente_code") val gemeenteCode: String? = null,
    val regio: String? = null,
    val lat: Double? = null,
    val lon: Double? = null,
    val gepubliceerd: String? = null,
    val bijgewerkt: String? = null,
    val status: String? = null,
    val url: String? = null,
    val afbeelding: String? = null,
    val afbeeldingen: List<String> = emptyList(),
    @SerialName("afbeelding_credit") val afbeeldingCredit: String? = null,
    @SerialName("incident_id") val incidentId: String? = null,
    val updates: List<BerichtUpdate> = emptyList(),
    /** Name of the source as the server registers it ("Veiligheidsregio Gooi en Vechtstreek"). */
    @SerialName("bron_naam") val bronNaamServer: String? = null,
    val bronvermelding: String? = null,
    /** VNOG: the GRIP level, when VNOG gives it. */
    val grip: JsonElement? = null,
) {
    val gepubliceerdAt: Instant get() = parseInstant(gepubliceerd) ?: parseInstant(bijgewerkt) ?: Instant.EPOCH
    val laatste: Instant get() = maxOf(parseInstant(bijgewerkt) ?: gepubliceerdAt, gepubliceerdAt)
    /** Withdrawn or removed (also solved) messages are never shown; news without a status is. */
    val tonen: Boolean get() = titel.isNotBlank() && (status == null || status == "actief")
    /** All images, the large one first, without doubles. */
    val alleAfbeeldingen: List<String> get() = (listOfNotNull(afbeelding) + afbeeldingen).filter { it.startsWith("http") }.distinct()
    val isPolitie: Boolean get() = bron.startsWith("politie")
    val isVeiligheidsregio: Boolean get() = bron == "vnog" || bron.startsWith("vr") || soort == "incident" && !isPolitie
    /** Filter key in Actueel. */
    val filterKey: String get() = when {
        soort == "vermissing" -> "vermissing"
        soort == "opsporing" -> "opsporing"
        soort == "getuigenoproep" -> "getuigen"
        isVeiligheidsregio -> "veiligheidsregio"
        else -> "politie"
    }
    val soortLabel: String get() = when (soort) {
        "vermissing" -> tr("Vermissing", "Missing person")
        "opsporing" -> tr("Opsporing", "Wanted")
        "getuigenoproep" -> tr("Getuigenoproep", "Witness appeal")
        "incident" -> tr("Incident", "Incident")
        "update" -> tr("Update", "Update")
        "persalarm" -> tr("Persalarm", "Press alarm")
        else -> tr("Nieuws", "News")
    }
    val bronNaam: String get() = when {
        isPolitie -> tr("Politie", "Police")
        bron == "vnog" -> "VNOG"
        bron.startsWith("vr") -> bronNaamServer?.takeIf { it.isNotBlank() } ?: (tr("Veiligheidsregio", "Safety region") + (regioNaam?.let { " $it" } ?: ""))
        else -> bron.replaceFirstChar { it.uppercase() }
    }
    private val regioNaam: String? get() {
        val nr = (regio ?: bron).filter { it.isDigit() }.toIntOrNull() ?: return null
        return Store.veiligheidsregios.firstOrNull { it.nr == nr }?.kortNaam
    }
    /** "politie.nl", "vnog.nl": the host of the original message. */
    val bronHost: String? get() = url?.let { runCatching { java.net.URI(it).host?.removePrefix("www.") }.getOrNull() }
}

@Serializable
data class BerichtUpdate(val tijd: String? = null, val tekst: String = "", val titel: String? = null) {
    val tijdAt: Instant? get() = parseInstant(tijd)
}

/** The categories under the Statistieken tab, in the fixed order. */
enum class StatCategorie(val key: String, val kleur: String) {
    ALLE("alle", "overig"),
    P2000("p2000", "p2000"),
    POLITIE("politie", "politie"),
    BRANDWEER("brandweer", "brandweer"),
    AMBULANCE("ambulance", "ambulance"),
    HELIKOPTERS("helikopters", "heli"),
    LOCATIES("locaties", "overig");

    val titel: String get() = when (this) {
        ALLE -> tr("Alle hulpdiensten", "All emergency services")
        P2000 -> "P2000"
        POLITIE -> tr("Politie Open Data", "Police Open Data")
        BRANDWEER -> tr("Brandweer Open Data", "Fire Brigade Open Data")
        AMBULANCE -> tr("Ambulancezorg Open Data", "Ambulance Care Open Data")
        HELIKOPTERS -> tr("Helikopters", "Helicopters")
        LOCATIES -> tr("Hulpdienstlocaties", "Emergency service locations")
    }
    val omschrijving: String get() = when (this) {
        ALLE -> tr("Gecombineerde kerncijfers en trends", "Combined key figures and trends")
        P2000 -> tr("Meldingen, prioriteiten en incidenten", "Alerts, priorities and incidents")
        POLITIE -> tr("Criminaliteit, overlast en reactietijden", "Crime, nuisance and response times")
        BRANDWEER -> tr("Incidenten, kazernes en opkomsttijden", "Incidents, stations and turnout times")
        AMBULANCE -> tr("Inzetten, urgenties en responstijden", "Deployments, urgencies and response times")
        HELIKOPTERS -> tr("Vluchten, registraties en trends", "Flights, registrations and trends")
        LOCATIES -> tr("Kazernes, bureaus en standplaatsen", "Stations, police offices and posts")
    }
    /** The endpoint of the StatBlock (bestaande API, contract §3). */
    fun pad(tab: String): String = when (this) {
        ALLE -> "v1/statistics/overview"
        P2000 -> "v1/statistics/p2000"
        // Every police tab (also Kaart: district and neighbourhood figures) is the same StatBlock endpoint.
        POLITIE -> "v1/police/statistics"
        BRANDWEER -> "v1/fire/statistics"
        AMBULANCE -> "v1/ambulance/statistics"
        HELIKOPTERS -> "v1/helicopters/statistics"
        LOCATIES -> "v1/emergency-services/locations"
    }
    /** The tabs of the contract (id, label); the server decides which ones are available. */
    val standaardTabs: List<Pair<String, String>> get() = when (this) {
        ALLE -> listOf("overzicht" to tr("Overzicht", "Overview"))
        P2000 -> listOf("overzicht" to tr("Overzicht", "Overview"), "politie" to tr("Politie", "Police"), "brandweer" to tr("Brandweer", "Fire brigade"),
            "ambulance" to tr("Ambulance", "Ambulance"), "overige" to tr("Overige", "Other"), "prioriteiten" to tr("Prioriteiten", "Priorities"),
            "locaties" to tr("Locaties", "Locations"), "trends" to tr("Trends", "Trends"))
        POLITIE -> listOf("overzicht" to tr("Overzicht", "Overview"), "criminaliteit" to tr("Criminaliteit", "Crime"), "diefstal" to tr("Diefstal", "Theft"),
            "inbraken" to tr("Inbraken", "Burglaries"), "geweld" to tr("Geweld", "Violence"), "overlast" to tr("Overlast", "Nuisance"),
            "reactietijden" to tr("Reactietijden", "Response times"), "wijken" to tr("Wijken en buurten", "Districts and neighbourhoods"),
            "trends" to tr("Trends", "Trends"), "kaart" to tr("Kaart", "Map"))
        BRANDWEER -> listOf("overzicht" to tr("Overzicht", "Overview"), "incidenten" to tr("Incidenten", "Incidents"), "branden" to tr("Branden", "Fires"),
            "hulpverlening" to tr("Hulpverlening", "Assistance"), "opkomsttijden" to tr("Opkomsttijden", "Turnout times"), "kazernes" to tr("Kazernes", "Stations"),
            "materieel" to tr("Materieel", "Equipment"), "personeel" to tr("Personeel", "Personnel"), "bijzonder" to tr("Bijzondere incidenten", "Special incidents"),
            "trends" to tr("Trends", "Trends"), "kaart" to tr("Kaart", "Map"))
        AMBULANCE -> listOf("overzicht" to tr("Overzicht", "Overview"), "inzetten" to tr("Inzetten", "Deployments"), "urgenties" to tr("Urgenties", "Urgencies"),
            "responstijden" to tr("Responstijden", "Response times"), "mmt" to "MMT", "rapid" to "Rapid responders", "first" to "First responders",
            "standplaatsen" to tr("Standplaatsen", "Posts"), "materieel" to tr("Materieel", "Equipment"), "personeel" to tr("Personeel", "Personnel"),
            "trends" to tr("Trends", "Trends"), "kaart" to tr("Kaart", "Map"))
        HELIKOPTERS -> listOf("overzicht" to tr("Overzicht", "Overview"), "lifeliner" to "Lifeliner", "politie" to tr("Politie", "Police"),
            "defensie" to tr("Defensie", "Defence"), "kustwacht" to tr("Kustwacht", "Coastguard"), "overige" to tr("Overige", "Other"),
            "vluchten" to tr("Vluchten", "Flights"), "trends" to tr("Trends", "Trends"))
        LOCATIES -> listOf("overzicht" to tr("Overzicht", "Overview"), "politie" to tr("Politie", "Police"), "brandweer" to tr("Brandweer", "Fire brigade"),
            "ambulance" to tr("Ambulance", "Ambulance"), "mmt" to "MMT", "kaart" to tr("Kaart", "Map"))
    }
    /** P2000 and helicopters always have their existing statistics (from the alerts), also without the new sources. */
    val heeftBestaand: Boolean get() = this == P2000 || this == HELIKOPTERS || this == ALLE

    companion object {
        fun van(key: String?): StatCategorie? = entries.firstOrNull { it.key == key } ?: key?.let { k -> vanBron(k) }
        /** The category of a source (by its categorie, else its id). */
        fun vanBron(raw: String): StatCategorie? {
            val v = raw.lowercase()
            return when {
                v.contains("p2000") || v.contains("persalarm") -> P2000
                v.contains("heli") -> HELIKOPTERS
                v.contains("locatie") || v.contains("location") || v.contains("emergency") || v.contains("hulpdienst") -> LOCATIES
                v.contains("brand") || v.contains("fire") || v.contains("nipv") -> BRANDWEER
                v.contains("ambu") || v.contains("rav") -> AMBULANCE
                v.contains("politie") || v.contains("police") || v.contains("misdaad") || v.contains("crime") -> POLITIE
                v.contains("overzicht") || v.contains("overview") || v.contains("alle") -> ALLE
                else -> null
            }
        }
    }
}

/** The chosen filters, kept on the device (last used). */
@Serializable
data class StatFilter(
    val geoCode: String = StatRechten.STANDAARD.code,
    val geoNaam: String = StatRechten.STANDAARD.naam,
    val geoNiveau: String = StatRechten.STANDAARD.niveau,
    val jaar: Int = LocalDate.now(ZONE).year,
    /** jaar | maand | week | dag | aangepast */
    val periode: String = "jaar",
    val maand: Int? = null,
    /** ISO date (week, dag, aangepast). */
    val van: String? = null,
    val tot: String? = null,
    /** vorige | vorigjaar | null */
    val vergelijk: String? = null,
    val vergelijkGeo: List<StatRegio> = emptyList(),
    /** Chosen category (type of crime, nuisance, incident) per statistics category. */
    val categorie: Map<String, String> = emptyMap(),
    /** Hulpdienstlocaties map: the services shown (empty = all). */
    val locatieTypes: Set<String> = emptySet(),
) {
    val geo: StatRegio get() = StatRegio(geoCode, geoNaam, geoNiveau)
    /** Query for one category and tab; only filters the source supports ([ondersteund] empty = only area and year). */
    fun query(cat: StatCategorie, tab: String, ondersteund: Set<String>): String {
        val p = mutableListOf("tab=$tab", "geo=" + Api.enc(geoCode))
        val per = if (ondersteund.isEmpty() || "periode:$periode" in ondersteund || periode == "jaar") periode else "jaar"
        p += "periode=$per"
        p += "jaar=$jaar"
        when (per) {
            "maand" -> maand?.let { p += "maand=$it" }
            "week", "dag", "aangepast" -> { van?.let { p += "van=$it" }; tot?.let { p += "tot=$it" } }
        }
        categorie[cat.key]?.takeIf { ondersteund.isEmpty() || ondersteund.any { it.startsWith("categorie:") } }?.let { p += "categorie=" + Api.enc(it) }
        vergelijk?.takeIf { "vergelijk:$it" in ondersteund }?.let { p += "vergelijk=$it" }
        if (vergelijkGeo.isNotEmpty() && "vergelijk:geo" in ondersteund) p += "vergelijk_geo=" + Api.enc(vergelijkGeo.joinToString(",") { it.code })
        if (cat == StatCategorie.LOCATIES && tab in setOf("politie", "brandweer", "ambulance", "mmt")) p += "type=$tab"
        // Lists of locations: the most the server gives in one page (the map has all of them).
        if (cat == StatCategorie.LOCATIES || tab in setOf("kazernes", "standplaatsen", "mmt", "kaart", "vluchten")) p += "per_pagina=100"
        return p.joinToString("&")
    }
    /** "Apeldoorn · 2026", "Apeldoorn · mrt 2026". */
    fun samenvatting(): String {
        val per = when (periode) {
            "maand" -> maand?.let { maandNaam(it) + " $jaar" } ?: "$jaar"
            "week" -> van?.let { tr("week van ", "week of ") + it } ?: "$jaar"
            "dag" -> van ?: "$jaar"
            "aangepast" -> listOfNotNull(van, tot).joinToString(" – ").ifBlank { "$jaar" }
            else -> "$jaar"
        }
        return "$geoNaam · $per"
    }

    companion object {
        fun maandNaam(m: Int): String = java.time.Month.of(m.coerceIn(1, 12)).getDisplayName(java.time.format.TextStyle.SHORT, if (nl.lrvdlinden.aalerts.isDutch) java.util.Locale("nl", "NL") else java.util.Locale.UK)
    }
}

/**
 * Which areas this device may choose: without access to all of the Netherlands only its own area (the municipality of
 * Apeldoorn with its districts, neighbourhoods and places, the safety region and the ambulance region). The server
 * checks the same; this only keeps the choice honest.
 */
object StatRechten {
    val STANDAARD = StatRegio("GM0200", "Apeldoorn", "gemeente", "VR06", 52.2112, 5.9699)
    val ruim: Boolean get() = Landelijk.toegang

    /**
     * A saved choice that clearly lies outside the own area (the server decides the rest: GET /v1/regions only lists
     * the allowed areas, and a statistic outside them says "Geen toegang tot dit gebied").
     */
    fun toegestaan(r: StatRegio): Boolean {
        if (ruim) return true
        val c = r.code.uppercase()
        return when {
            c in setOf("NL01", "PV25", "VR06", "RAV06") -> true
            c.startsWith("VR") || c.startsWith("RAV") || c.startsWith("PV") || c.startsWith("RE") -> false
            else -> true
        }
    }

    /** The first time: the user's own area (a single chosen safety region when the device works more widely). */
    fun standaard(): StatRegio {
        if (ruim && Landelijk.heelNL && Landelijk.regios.size == 1) {
            val nr = Landelijk.regios.first()
            val naam = Store.veiligheidsregios.firstOrNull { it.nr == nr }?.kortNaam
            if (naam != null) return StatRegio("VR%02d".format(nr), naam, "veiligheidsregio")
        }
        return STANDAARD
    }
}

object StatStore {
    private lateinit var prefs: SharedPreferences
    var filter by mutableStateOf(StatFilter()); private set
    /** null: not loaded yet or the server does not know the sources (then only the existing statistics). */
    var bronnen by mutableStateOf<List<StatSource>?>(null); internal set // internal: the unit test sets real answers
    var bronnenGeladen by mutableStateOf(false); private set
    var overzicht by mutableStateOf<StatBlock?>(null); private set
    private var bronnenTijd = 0L
    private val cache = object : LinkedHashMap<String, Pair<Long, StatBlock>>(32, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Pair<Long, StatBlock>>?) = size > 40
    }

    fun init(ctx: Context) {
        if (::prefs.isInitialized) return
        prefs = ctx.applicationContext.getSharedPreferences("statistieken", Context.MODE_PRIVATE)
        val f = prefs.getString("filter", null)?.let { runCatching { AppJson.decodeFromString<StatFilter>(it) }.getOrNull() }
        filter = f ?: StatRechten.standaard().let { StatFilter(it.code, it.naam, it.niveau) }
    }

    /** The server refused the area (no access any more): back to the own area. */
    fun geenToegang() {
        val st = StatRechten.STANDAARD
        if (filter.geoCode != st.code) zet(filter.copy(geoCode = st.code, geoNaam = st.naam, geoNiveau = st.niveau, vergelijkGeo = emptyList()))
    }

    /** A saved area this device may (no longer) choose: back to its own area. */
    fun controleerRechten() {
        if (!StatRechten.toegestaan(filter.geo)) zet(filter.copy(geoCode = StatRechten.STANDAARD.code, geoNaam = StatRechten.STANDAARD.naam, geoNiveau = StatRechten.STANDAARD.niveau,
            vergelijkGeo = filter.vergelijkGeo.filter { StatRechten.toegestaan(it) }))
        else if (filter.vergelijkGeo.any { !StatRechten.toegestaan(it) }) zet(filter.copy(vergelijkGeo = filter.vergelijkGeo.filter { StatRechten.toegestaan(it) }))
    }

    fun zet(f: StatFilter) {
        if (f == filter) return
        filter = f
        if (::prefs.isInitialized) prefs.edit().putString("filter", AppJson.encodeToString(StatFilter.serializer(), f)).apply()
    }

    suspend fun laadBronnen(force: Boolean = false) {
        if (!force && bronnenGeladen && System.currentTimeMillis() - bronnenTijd < 30 * 60_000L) return
        val lijst = runCatching { Api.statBronnen() }.getOrNull()
        if (lijst != null) { bronnen = lijst; bronnenTijd = System.currentTimeMillis() }
        bronnenGeladen = true
    }

    fun bronnenVan(cat: StatCategorie): List<StatSource> = bronnen.orEmpty().filter { s -> StatCategorie.vanBron(s.categorie ?: s.id) == cat || (s.categorie == null && StatCategorie.vanBron(s.id) == cat) }

    /** Shown in the list: a category with an available source, or with its existing statistics. */
    fun zichtbaar(cat: StatCategorie): Boolean = cat.heeftBestaand || bronnenVan(cat).any { s -> s.tabs.any { s.tabAan(it.id) } }

    /** This tab is delivered by a source of the category (GET /v1/statistics/sources, tabs[].beschikbaar). */
    fun tabAan(cat: StatCategorie, tab: String): Boolean =
        if (cat == StatCategorie.ALLE) bronnen.orEmpty().any { it.bruikbaar } else bronnenVan(cat).any { it.tabAan(tab) }

    /** The tabs to show: only the available ones, in the order of the contract (then any extra the server has). */
    fun tabs(cat: StatCategorie): List<Pair<String, String>> {
        val bron = bronnenVan(cat).filter { it.metTabs }
        val serverTabs = bron.flatMap { s -> s.tabs.filter { s.tabAan(it.id) && it.id.isNotBlank() } }
        val standaard = cat.standaardTabs
        val labels = standaard.toMap()
        val ids = (standaard.map { it.first }.filter { id -> serverTabs.any { it.id == id } } + serverTabs.map { it.id }).distinct()
        val uit = ids.map { id -> id to (labels[id] ?: serverTabs.first { it.id == id }.label.ifBlank { id }) }.toMutableList()
        // The existing statistics always live in Overzicht.
        if (cat.heeftBestaand && uit.none { it.first == "overzicht" }) uit.add(0, "overzicht" to tr("Overzicht", "Overview"))
        return uit
    }

    /** The tab a category opens on: the server's first tab with data, else the first available one. */
    fun standaardTab(cat: StatCategorie): String? {
        val t = tabs(cat).map { it.first }
        if (cat.heeftBestaand && "overzicht" in t) return "overzicht"
        return bronnenVan(cat).mapNotNull { it.standaardTab }.firstOrNull { it in t } ?: t.firstOrNull()
    }

    /** Remarks of sources with partial data ("Nog geen geïmporteerde cijfers; kazernes en kaart wel"). */
    fun opmerkingen(cat: StatCategorie): List<String> = bronnenVan(cat).filter { it.metTabs && it.gedeeltelijk }.mapNotNull { it.opmerking?.takeIf { o -> o.isNotBlank() } }.distinct()

    /** Filters the sources of a category support. */
    fun filters(cat: StatCategorie): Set<String> = bronnenVan(cat).filter { it.metTabs }.flatMap { it.filters }.toSet()

    /** Years to choose: from the oldest period any source has (at most 15 years back) to this year. */
    fun jaren(): List<Int> {
        val nu = LocalDate.now(ZONE).year
        val oudste = bronnen.orEmpty().mapNotNull { it.oudstePeriode?.take(4)?.toIntOrNull() }.minOrNull()?.coerceIn(nu - 15, nu) ?: (nu - 9)
        return (nu downTo oudste).toList()
    }

    suspend fun blok(cat: StatCategorie, tab: String, force: Boolean = false): StatBlock {
        val q = filter.query(cat, tab, filters(cat))
        val sleutel = cat.pad(tab) + "?" + q
        cache[sleutel]?.let { (t, b) -> if (!force && System.currentTimeMillis() - t < 10 * 60_000L) return b }
        return try {
            Api.statBlok(cat.pad(tab), q).also { cache[sleutel] = System.currentTimeMillis() to it }
        } catch (e: Exception) {
            // Temporarily unreachable: the figures fetched before stay (with their own sync time).
            cache[sleutel]?.second ?: throw e
        }
    }

    suspend fun laadOverzicht(force: Boolean = false) {
        if (!zichtbaarOverzicht()) return
        runCatching { blok(StatCategorie.ALLE, "overzicht", force) }.onSuccess { overzicht = it }
    }
    private fun zichtbaarOverzicht() = bronnen != null

    suspend fun regios(niveau: String, q: String?, parent: String?): List<StatRegio> = runCatching { Api.regios(niveau, q, parent) }.getOrDefault(emptyList())
}

/** Official messages in Actueel: police news, missing persons, wanted and witness calls, safety region incidents. */
object BerichtenStore {
    var items by mutableStateOf<List<Bericht>>(emptyList()); private set
    /** Messages opened from an incident timeline (not in the lists). */
    private val extra = mutableMapOf<String, Bericht>()
    private var geladen = 0L

    /** The last answer per list: a list that fails keeps what it had. */
    private val perLijst = mutableMapOf<String, List<Bericht>>()

    suspend fun load(force: Boolean = false) {
        if (!force && System.currentTimeMillis() - geladen < 60_000) return
        val bronnen: List<Pair<String, suspend () -> List<Bericht>>> = listOf(
            "nieuws" to { Api.berichten("v1/police/news") },
            "vermist" to { Api.berichten("v1/police/missing-persons") },
            "gezocht" to { Api.berichten("v1/police/wanted") },
            "regio" to { Api.veiligheidsregioBerichten() },
        )
        val antwoorden = coroutineScope { bronnen.map { (k, f) -> k to async { runCatching { f() }.getOrNull() } }.map { (k, d) -> k to d.await() } }
        // Another area (access per device) gives other lists: the old ones do not stay.
        val gebied = Landelijk.sleutel
        if (gebied != laatsteGebied) { perLijst.clear(); laatsteGebied = gebied }
        antwoorden.forEach { (k, l) -> if (l != null) perLijst[k] = l }
        geladen = System.currentTimeMillis()
        // A withdrawn or removed message disappears (also from a list that answered before). Only the working area.
        items = ontdubbel(perLijst.values.flatten()).filter { it.tonen && inWerkgebied(it) }.sortedByDescending { it.laatste }
    }
    private var laatsteGebied: String? = null

    fun bericht(id: String): Bericht? = items.firstOrNull { it.id == id } ?: extra[id]
    fun onthoud(b: Bericht) { extra[b.id] = b }

    /** Police API and RSS (and a news item that is also in Nieuws): one message, by url, then title + day. */
    fun ontdubbel(lijst: List<Bericht>): List<Bericht> {
        val gezien = mutableSetOf<String>()
        return lijst.sortedByDescending { it.bron == "politie_api" }.filter { b ->
            val sleutels = listOfNotNull(b.id.takeIf { it.isNotBlank() }, b.url?.let { normUrl(it) }, b.titel.lowercase().trim() + "|" + b.gepubliceerdAt.atZone(ZONE).toLocalDate())
            if (sleutels.any { it in gezien }) false else { gezien += sleutels; true }
        }
    }

    fun normUrl(u: String): String = u.lowercase().substringBefore("?").substringBefore("#").removeSuffix("/").replace("http://", "https://").replace("://www.", "://")

    /** Not twice in Actueel: a message whose original is already a news item there. */
    fun alInNieuws(b: Bericht, nieuws: List<NieuwsItem>): Boolean {
        val u = b.url?.let { normUrl(it) }
        val t = b.titel.lowercase().trim()
        return nieuws.any { n -> (u != null && listOfNotNull(n.bronUrl, n.link).any { normUrl(it) == u }) || (t.isNotEmpty() && n.titel.lowercase().trim() == t) }
    }
}

/** Officially published messages linked to an incident (GET /v1/incidents/{id}/timeline), oldest first. */
internal fun timelineBerichten(json: String): List<Bericht> {
    val el = runCatching { AppJson.parseToJsonElement(json) }.getOrNull() ?: return emptyList()
    val kandidaten: List<JsonElement> = when (el) {
        is JsonArray -> el
        is JsonObject -> listOf("berichten", "officieel", "gekoppeld", "items", "timeline").flatMap { k -> (el[k] as? JsonArray).orEmpty() }
        else -> emptyList()
    }
    return kandidaten.mapNotNull { e ->
        val o = e as? JsonObject ?: return@mapNotNull null
        // P2000 alerts of the same incident are already in Verloop.
        if (o["guid"] != null && o["titel"] == null) return@mapNotNull null
        runCatching { AppJson.decodeFromJsonElement<Bericht>(o) }.getOrNull()?.takeIf { it.tonen && it.bron != "p2000" }
    }.distinctBy { it.id.ifBlank { it.titel } }.sortedBy { it.gepubliceerdAt }
}

// MARK: Parsers (pure, also used by the unit test with real API answers)

fun JsonObject.tekst(vararg keys: String): String? = keys.firstNotNullOfOrNull { k -> (this[k] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() } }
fun JsonObject.getal(vararg keys: String): Double? = keys.firstNotNullOfOrNull { k -> (this[k] as? JsonPrimitive)?.doubleOrNull }

/** Service of a location or map point ("politie", "brandweer", "ambulance", "mmt", "overig"). */
fun locatieType(o: JsonObject): String {
    val t = (o.tekst("type", "dienst", "soort", "categorie", "kleur") ?: "").lowercase()
    return when {
        t.contains("mmt") || t.contains("trauma") || t.contains("heli") -> "mmt"
        t.contains("politie") || t.contains("police") -> "politie"
        t.contains("brand") || t.contains("fire") || t.contains("kazerne") -> "brandweer"
        t.contains("ambu") || t.contains("standplaats") -> "ambulance"
        else -> "overig"
    }
}

data class KaartPunt(val id: String, val lat: Double, val lon: Double, val type: String, val props: JsonObject)
data class KaartVlak(val id: String, val ringen: List<List<List<Double>>>, val props: JsonObject)

private fun features(geo: JsonElement?): List<JsonObject> = ((geo as? JsonObject)?.get("features") as? JsonArray)?.mapNotNull { it as? JsonObject } ?: emptyList()

/** Point features of a GeoJSON map ([lon, lat]); a point without a service gets [standaard]. */
fun kaartPunten(geo: JsonElement?, standaard: String? = null): List<KaartPunt> = features(geo).mapIndexedNotNull { i, f ->
    val g = f["geometry"] as? JsonObject ?: return@mapIndexedNotNull null
    if ((g["type"] as? JsonPrimitive)?.contentOrNull != "Point") return@mapIndexedNotNull null
    val c = (g["coordinates"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.doubleOrNull } ?: return@mapIndexedNotNull null
    if (c.size < 2) return@mapIndexedNotNull null
    val p = f["properties"] as? JsonObject ?: JsonObject(emptyMap())
    KaartPunt(p.tekst("id", "code") ?: "f$i", c[1], c[0], locatieType(p).let { t -> if (t == "overig") standaard ?: "overig" else t }, p)
}

/** List items with lat/lon (locations) as map points. */
fun itemPunten(items: List<JsonObject>): List<KaartPunt> = items.mapIndexedNotNull { i, o ->
    val la = o.getal("lat") ?: return@mapIndexedNotNull null; val lo = o.getal("lon", "lng") ?: return@mapIndexedNotNull null
    KaartPunt(o.tekst("id") ?: "l$i", la, lo, locatieType(o), o)
}

/** Polygon and MultiPolygon features (districts with properties.waarde). */
fun kaartVlakken(geo: JsonElement?): List<KaartVlak> = features(geo).mapIndexedNotNull { i, f ->
    val g = f["geometry"] as? JsonObject ?: return@mapIndexedNotNull null
    val t = (g["type"] as? JsonPrimitive)?.contentOrNull
    val coords = g["coordinates"] as? JsonArray ?: return@mapIndexedNotNull null
    fun ring(a: JsonArray) = a.mapNotNull { p -> (p as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.doubleOrNull }?.takeIf { it.size >= 2 } }
    val ringen: List<List<List<Double>>> = when (t) {
        "Polygon" -> coords.mapNotNull { (it as? JsonArray)?.let(::ring) }
        "MultiPolygon" -> coords.flatMap { poly -> (poly as? JsonArray)?.mapNotNull { (it as? JsonArray)?.let(::ring) } ?: emptyList() }
        else -> return@mapIndexedNotNull null
    }
    val p = f["properties"] as? JsonObject ?: JsonObject(emptyMap())
    KaartVlak(p.tekst("id", "code") ?: "v$i", ringen, p)
}

/** A StatBlock answer; a plain list (locations) becomes a block with only items. */
fun parseStatBlok(json: String): StatBlock {
    val el = AppJson.parseToJsonElement(json)
    return if (el is JsonArray) StatBlock(items = el) else AppJson.decodeFromJsonElement(el)
}

/** GET /v1/statistics/sources: a list, or {"bronnen": […]}. One source that does not decode is skipped. */
fun parseBronnen(json: String): List<StatSource> {
    val el = AppJson.parseToJsonElement(json)
    val lijst = (el as? JsonArray) ?: (el as? JsonObject)?.let { o -> (o["bronnen"] ?: o["sources"] ?: o["items"]) as? JsonArray } ?: JsonArray(emptyList())
    return lijst.mapNotNull { runCatching { AppJson.decodeFromJsonElement<StatSource>(it) }.getOrNull() }
}

/** GET /v1/regions: {"niveau", "parent", "bron", "regios": […]}. */
fun parseRegios(json: String): List<StatRegio> {
    val el = AppJson.parseToJsonElement(json)
    val lijst = (el as? JsonArray) ?: (el as? JsonObject)?.let { o -> (o["regios"] ?: o["items"]) as? JsonArray } ?: JsonArray(emptyList())
    return lijst.mapNotNull { runCatching { AppJson.decodeFromJsonElement<StatRegio>(it) }.getOrNull() }
}

/** Message lists: {"items": […], "pagina", …} (or a plain list). One message that does not decode is skipped. */
fun parseBerichten(json: String): List<Bericht> {
    val el = AppJson.parseToJsonElement(json)
    val lijst = (el as? JsonArray) ?: (el as? JsonObject)?.let { o -> (o["items"] ?: o["berichten"]) as? JsonArray } ?: JsonArray(emptyList())
    return lijst.mapNotNull { runCatching { AppJson.decodeFromJsonElement<Bericht>(it) }.getOrNull() }
}

/**
 * Actueel shows only messages of the working area (the municipality of Apeldoorn and Teuge), also for a device with
 * nationwide access: municipality code GM0200, a place of the working area, or a spot inside the municipality.
 */
fun inWerkgebied(b: Bericht): Boolean {
    if (b.gemeenteCode?.uppercase() == "GM0200") return true
    if (b.plaats?.let { Werkgebied.plaats(it) } != null) return true
    val la = b.lat; val lo = b.lon
    if (la != null && lo != null) return Werkgebied.contains(la, lo, 0.0)
    return false
}
