package nl.lrvdlinden.aalerts.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import nl.lrvdlinden.aalerts.tr
import java.time.Instant

// 2.1.1 Stookwijzer (RIVM, per 4-digit postcode): advice for a place, a map layer and a notification (same as iOS).
// Formats: GET /v1/stookwijzer and GET /v1/stookwijzer/kaart (see stookwijzer-api.md).

@Serializable
data class StookAdvies(val code: String = "geel", val tekst: String? = null, @SerialName("geldig_van") val geldigVan: String? = null, @SerialName("geldig_tot") val geldigTot: String? = null)

@Serializable
data class StookBlok(val code: String = "geel", val van: String? = null, val tot: String? = null, val definitief: Boolean = true) {
    val vanAt: Instant? get() = parseInstant(van)
    val totAt: Instant? get() = parseInstant(tot)
}

@Serializable
data class Stookwijzer(
    val beschikbaar: Boolean = false, val pc4: String? = null, val plaats: String? = null, val gemeente: String? = null,
    val advies: StookAdvies? = null, val verwachting: List<StookBlok> = emptyList(),
    @SerialName("wind_bft") val windBft: Int? = null, val lki: Int? = null, val bijgewerkt: String? = null,
    val bron: String? = null, val link: String? = null,
) {
    val naam: String get() = plaats ?: gemeente ?: pc4 ?: ""
    companion object {
        fun kleur(code: String?): Color = when (code) { "rood" -> Color(0xFFE5383B); "oranje" -> Color(0xFFF08C00); else -> Color(0xFFF5C518) }
        fun kleurArgb(code: String?): Long = when (code) { "rood" -> 0xFFE5383B; "oranje" -> 0xFFF08C00; else -> 0xFFF5C518 }
        fun codeNaam(code: String?) = when (code) { "rood" -> tr("code rood", "code red"); "oranje" -> tr("code oranje", "code orange"); else -> tr("code geel", "code yellow") }
        fun uitleg(code: String) = when (code) {
            "rood" -> tr("Stook niet. Het weer en de luchtkwaliteit zorgen dat rook veel overlast en schade geeft.", "Do not burn. The weather and air quality make smoke cause a lot of nuisance and harm.")
            "oranje" -> tr("Liever niet stoken. De rook blijft hangen of de lucht is al vervuild.", "Preferably do not burn. The smoke lingers or the air is already polluted.")
            else -> tr("Je kunt stoken. Houd rekening met je buren en stook alleen droog hout.", "You can burn. Mind your neighbours and only burn dry wood.")
        }
    }
}

/** One postcode area of the map layer: [lon, lat] rings and the code. */
data class StookVlak(val pc4: String, val code: String, val rings: List<List<List<Double>>>)

/** A place found at PDOK (Stookwijzer › Plaats). */
data class PdokPlek(val naam: String, val lat: Double, val lon: Double, val pc4: String?)

object StookData {
    /** Advice for the place in the Stookwijzer settings (null = none, off, or not available). */
    var hier by mutableStateOf<Stookwijzer?>(null); private set
    /** The postcode areas in orange and red (the map layer); null = not available. */
    var vlakken by mutableStateOf<List<StookVlak>?>(null); private set
    private var hierGeladen = 0L
    private var hierSleutel = ""

    private fun query(): String? = when {
        !Settings.stookPc4.isNullOrBlank() -> "pc4=" + Settings.stookPc4
        Settings.stookLat != 0.0 -> "lat=%.4f&lon=%.4f".format(java.util.Locale.US, Settings.stookLat, Settings.stookLon)
        !Settings.stookPlaats.isNullOrBlank() -> "plaats=" + java.net.URLEncoder.encode(Settings.stookPlaats, "UTF-8")
        else -> null
    }

    /** The advice for the chosen place, at most every 10 minutes (unless forced). */
    suspend fun laadHier(force: Boolean = false) {
        val q = query() ?: run { hier = null; return }
        if (!force && q == hierSleutel && hier != null && System.currentTimeMillis() - hierGeladen < 600_000) return
        Api.stookwijzer(q)?.takeIf { it.beschikbaar }?.let { hier = it; hierGeladen = System.currentTimeMillis(); hierSleutel = q }
    }

    suspend fun laadVlakken() { Api.stookwijzerKaart()?.let { vlakken = it } }

    /**
     * Stookwijzer as a warning (Alle waarschuwingen and the bar above the pager, as KNMI): the chosen place, otherwise the
     * working area (Apeldoorn). Only while the Stookwijzer switch is on; shown only at code orange or red.
     */
    var advies by mutableStateOf<Stookwijzer?>(null); private set
    private var adviesGeladen = 0L
    private var adviesSleutel = ""
    suspend fun laadAdvies(force: Boolean = false) {
        if (!Settings.stookAan) { advies = null; return }
        val q = query() ?: "plaats=Apeldoorn"
        if (!force && q == adviesSleutel && System.currentTimeMillis() - adviesGeladen < 600_000) return
        adviesGeladen = System.currentTimeMillis(); adviesSleutel = q
        Api.stookwijzer(q)?.let { advies = it.takeIf { s -> s.beschikbaar } }
    }
    /** The advice when it is orange or red now (and the switch is on); otherwise null. */
    val actief: Stookwijzer? get() = advies?.takeIf { Settings.stookAan && (it.advies?.code == "oranje" || it.advies?.code == "rood") }

    /** Search places and postcodes at PDOK (the open locatieserver), as for Mijn buurt on iOS. */
    suspend fun zoek(q: String): List<PdokPlek> = withContext(Dispatchers.IO) {
        runCatching {
            val url = "https://api.pdok.nl/bzk/locatieserver/search/v3_1/free?rows=8&fl=weergavenaam,centroide_ll,postcode,type&fq=type:(woonplaats%20OR%20postcode%20OR%20gemeente)&q=" +
                java.net.URLEncoder.encode(q, "UTF-8")
            val tekst = (java.net.URL(url).openConnection() as java.net.HttpURLConnection).run {
                connectTimeout = 10_000; readTimeout = 10_000; inputStream.bufferedReader().use { it.readText() }
            }
            val docs = Json.parseToJsonElement(tekst).jsonObject["response"]?.jsonObject?.get("docs")?.jsonArray.orEmpty()
            docs.mapNotNull { d ->
                val o = d.jsonObject
                val naam = o["weergavenaam"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                val punt = o["centroide_ll"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                val m = Regex("POINT\\(([-0-9.]+) ([-0-9.]+)\\)").find(punt) ?: return@mapNotNull null
                PdokPlek(naam, m.groupValues[2].toDouble(), m.groupValues[1].toDouble(), o["postcode"]?.jsonPrimitive?.contentOrNull?.take(4))
            }
        }.getOrDefault(emptyList())
    }

    /** GeoJSON of the map layer → areas (Polygon and MultiPolygon). */
    fun parseKaart(json: String): List<StookVlak> {
        val feats = (Json.parseToJsonElement(json) as? JsonObject)?.get("features") as? JsonArray ?: return emptyList()
        return feats.mapNotNull { f ->
            runCatching {
                val o = f.jsonObject
                val p = o["properties"]!!.jsonObject
                val g = o["geometry"]!!.jsonObject
                fun ring(a: JsonElement) = a.jsonArray.map { pt -> pt.jsonArray.map { it.jsonPrimitive.double } }
                val rings = when (g["type"]?.jsonPrimitive?.content) {
                    "Polygon" -> g["coordinates"]!!.jsonArray.map { ring(it) }
                    "MultiPolygon" -> g["coordinates"]!!.jsonArray.flatMap { poly -> poly.jsonArray.map { ring(it) } }
                    else -> emptyList()
                }
                StookVlak(p["pc4"]!!.jsonPrimitive.content, p["code"]?.jsonPrimitive?.content ?: "geel", rings)
            }.getOrNull()
        }
    }
}
