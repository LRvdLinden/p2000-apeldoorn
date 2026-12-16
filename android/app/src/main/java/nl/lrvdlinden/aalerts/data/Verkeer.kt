package nl.lrvdlinden.aalerts.data

import androidx.compose.ui.graphics.Color
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import nl.lrvdlinden.aalerts.R
import nl.lrvdlinden.aalerts.tr
import java.time.Instant

// Traffic layer on the map (GET /v1/verkeer): closures, roadworks, accidents, breakdowns and traffic jams in the region
// from the NDW open data, and the fixed speed cameras from OpenStreetMap (same as iOS and the website).

@Serializable
data class VerkeerItem(
    val id: String, val soort: String = "werk", val titel: String = "", val opmerking: String? = null, val bron: String? = null,
    val start: String? = null, val einde: String? = null, val lat: Double, val lon: Double,
    /** Route as [lon, lat] pairs. */
    val lijn: List<List<Double>>? = null,
    @SerialName("vertraging_min") val vertragingMin: Int? = null,
    @SerialName("lengte_km") val lengteKm: Double? = null,
    val weg: String? = null, val plaats: String? = null,
    /** "A1 richting Amersfoort" (or the street) and "tussen afrit 22 Twello en afrit 18 Kootwijk". */
    val kop: String? = null, val traject: String? = null, val oorzaak: String? = null, val toelichting: List<String> = emptyList(),
    val rijstroken: Rijstroken? = null, @SerialName("max_snelheid") val maxSnelheid: Int? = null, val hinder: Int? = null,
    val omleiding: Boolean = false, @SerialName("info_url") val infoUrl: String? = null, val tijdvakken: List<List<String>> = emptyList(),
) {
    @Serializable data class Rijstroken(val open: Int? = null, val totaal: Int? = null)
    val kopTekst: String get() = kop ?: weg ?: titelLokaal
    val watTekst: String? get() = listOfNotNull(if (kop != null || weg != null) titelLokaal else null, traject, plaats?.takeIf { it.isNotBlank() }).joinToString(" · ").ifBlank { null }
    val detailTekst: String? get() = listOfNotNull(
        fileTekst,
        rijstroken?.let { r -> if (r.open != null && r.totaal != null && r.open < r.totaal) tr("${r.open} van ${r.totaal} rijstroken open", "${r.open} of ${r.totaal} lanes open") else null },
        maxSnelheid?.let { tr("max. $it km/u", "max. $it km/h") },
        if (omleiding && soort == "afsluiting") tr("omleiding ingesteld", "detour in place") else null,
    ).joinToString(" · ").ifBlank { null }
    val hinderTekst: String? get() = when (hinder) { 1 -> tr("weinig hinder", "little delay"); 2 -> tr("hinder", "some delay"); 3 -> tr("veel hinder", "major delay"); else -> null }
    val tijdvakTeksten: List<String> get() = tijdvakken.mapNotNull { p ->
        if (p.size != 2) return@mapNotNull null
        val a = runCatching { Instant.parse(p[0]) }.getOrNull() ?: return@mapNotNull null
        val e = runCatching { Instant.parse(p[1]) }.getOrNull() ?: return@mapNotNull null
        "${nl.lrvdlinden.aalerts.Fmt.day(a)} ${nl.lrvdlinden.aalerts.Fmt.time(a)}–${nl.lrvdlinden.aalerts.Fmt.time(e)}"
    }
    val route: List<Pair<Double, Double>> get() = lijn.orEmpty().filter { it.size == 2 }.map { it[1] to it[0] }
    val kleur: Color get() = when (soort) {
        "ongeval" -> Color(0xFFE3001B); "afsluiting" -> Color(0xFFC4001A); "file" -> Color(0xFFB0002E); "pech" -> Color(0xFFF08C00); else -> Color(0xFFF5B400)
    }
    /** Round road icon (2.1.1, same on the map, in Actueel and in the details as iOS). */
    val icon: Int get() = wegIcoon(soort)
    val soortLabel: String get() = when (soort) {
        "ongeval" -> tr("Ongeval", "Accident"); "afsluiting" -> tr("Afsluiting", "Closure"); "file" -> tr("File", "Traffic jam")
        "pech" -> tr("Pech of obstakel", "Breakdown or obstacle"); else -> tr("Werkzaamheden", "Roadworks")
    }
    /** 2.1.1: every kind is a round badge on its spot (no pins any more). */
    val isMarker: Boolean get() = false
    val titelLokaal: String get() = tr(titel, TITELS_EN[titel] ?: titel)
    val waar: String? get() = listOfNotNull(weg?.takeIf { it.isNotBlank() }, plaats?.takeIf { it.isNotBlank() }).joinToString(", ").ifBlank { null }
    val fileTekst: String? get() = listOfNotNull(
        lengteKm?.let { "${if (it % 1.0 == 0.0) it.toInt().toString() else it.toString().replace('.', ',')} km" },
        vertragingMin?.takeIf { it > 0 }?.let { "+$it min" },
    ).joinToString(" · ").ifBlank { null }
    val startAt: Instant? get() = start?.let { runCatching { Instant.parse(it) }.getOrNull() }
    val eindeAt: Instant? get() = einde?.let { runCatching { Instant.parse(it) }.getOrNull() }

    companion object {
        val TITELS_EN = mapOf(
            "Ongeval" to "Accident", "Ongeval, weg afgesloten" to "Accident, road closed", "Ongeval, rijstrook dicht" to "Accident, lane closed",
            "Pijlwagen bij werk of incident" to "Arrow vehicle at works or incident", "Voertuig met pech" to "Broken-down vehicle",
            "Stilstaand voertuig" to "Stationary vehicle", "Lading of vloeistof op de weg" to "Load or spillage on the road",
            "Obstakel op de weg" to "Obstacle on the road", "Stilstaand verkeer" to "Stationary traffic", "File" to "Traffic jam",
            "Langzaam rijdend verkeer" to "Slow traffic", "Werkzaamheden" to "Roadworks", "Afgesloten voor evenement" to "Closed for an event",
            "Afgesloten voor werkzaamheden" to "Closed for roadworks", "Weg afgesloten" to "Road closed",
            "Voertuig met pech, rijstrook dicht" to "Broken-down vehicle, lane closed", "Rijstrook dicht" to "Lane closed",
            "Rijstrook dicht voor werkzaamheden" to "Lane closed for roadworks", "Versmalde rijstroken" to "Narrowed lanes", "Rijstroken verlegd" to "Lanes moved",
            "Afrit dicht" to "Exit closed", "Oprit dicht" to "Entry closed", "Verbindingsweg dicht" to "Link road closed",
        )
    }
}

/** Kind → round road icon (wegen-iconen): pech red, file orange. */
fun wegIcoon(soort: String): Int = when (soort) {
    "ongeval" -> R.drawable.weg_ongeval; "afsluiting" -> R.drawable.weg_afsluiting; "file" -> R.drawable.weg_file
    "pech", "obstakel" -> R.drawable.weg_pech; "omleiding" -> R.drawable.weg_omleiding; "matrix", "matrixbord" -> R.drawable.weg_matrix
    "hectometer", "hectometerpaal" -> R.drawable.weg_hectometer; "flitser", "trajectcontrole" -> R.drawable.weg_flitser
    "werk" -> R.drawable.weg_werk
    // A traffic item of an unknown kind: its own icon (2.1.1).
    else -> R.drawable.weg_verkeer
}

@Serializable
data class Flitser(val id: String, val lat: Double, val lon: Double, val max: Int? = null, val soort: String? = null) {
    val isTraject get() = soort == "trajectcontrole"
}

/** Travel time over the A1 or A50 through the region, per direction (field "reistijden"), with the delay. */
@Serializable
data class Reistijd(
    val id: String, val weg: String = "", val richting: String = "", val van: String? = null, val tot: String? = null,
    @SerialName("lengte_km") val lengteKm: Double? = null, val minuten: Int = 0,
    @SerialName("normaal_minuten") val normaalMinuten: Int? = null, @SerialName("vertraging_min") val vertragingMin: Int = 0,
) {
    /** "A1 → Hengelo" */
    val kop: String get() = "$weg → $richting"
    val trajectTekst: String? get() = listOfNotNull(
        if (van != null && tot != null) "$van – $tot" else null,
        lengteKm?.let { "${it.toString().replace('.', ',').removeSuffix(",0")} km" },
    ).joinToString(" · ").ifBlank { null }
    val minutenTekst: String get() = "$minuten min"
    val vertragingTekst: String? get() = vertragingMin.takeIf { it > 0 }?.let { "+$it min" }
    /** Green without delay, orange up to 5 minutes, red above. */
    val kleur: Color get() = when { vertragingMin >= 6 -> Color(0xFFE3001B); vertragingMin >= 1 -> Color(0xFFF08C00); else -> Color(0xFF1E9E4A) }
    val kleurArgb: Long get() = when { vertragingMin >= 6 -> 0xFFE3001B; vertragingMin >= 1 -> 0xFFF08C00; else -> 0xFF1E9E4A }

    companion object {
        /** A1 first, then A50; per road by direction. */
        fun gesorteerd(l: List<Reistijd>) = l.sortedWith(compareBy({ it.weg.length }, { it.weg }, { it.id }))
    }
}

/** One item that fails to decode (nationwide there are many) is skipped, never the whole layer. */
internal fun verkeerLijst(json: String): VerkeerResponse {
    val o = AppJson.parseToJsonElement(json) as? kotlinx.serialization.json.JsonObject ?: return VerkeerResponse()
    fun <T> lijst(k: String, f: (kotlinx.serialization.json.JsonElement) -> T): List<T> =
        (o[k] as? kotlinx.serialization.json.JsonArray).orEmpty().mapNotNull { runCatching { f(it) }.getOrNull() }
    return VerkeerResponse(
        items = lijst("items") { AppJson.decodeFromJsonElement(VerkeerItem.serializer(), it) },
        flitsers = lijst("flitsers") { AppJson.decodeFromJsonElement(Flitser.serializer(), it) },
        reistijden = lijst("reistijden") { AppJson.decodeFromJsonElement(Reistijd.serializer(), it) },
        bijgewerkt = (o["bijgewerkt"] as? kotlinx.serialization.json.JsonPrimitive)?.takeIf { it.isString }?.content,
    )
}

@Serializable
data class VerkeerResponse(val items: List<VerkeerItem> = emptyList(), val flitsers: List<Flitser> = emptyList(),
                           val reistijden: List<Reistijd> = emptyList(), val bijgewerkt: String? = null)

/** One KNMI warning area anywhere in the Netherlands (GET /v1/weer/landelijk). */
@Serializable
data class WeerCodeGebied(
    val id: String, val soort: String = "", val niveau: String = "yellow", val gebied_naam: String? = null,
    val start: String = "", val einde: String = "", val status: String = "actief", val verwachting: String? = null,
    val gebied: List<List<List<Double>>>? = null,
)
@Serializable
data class WeerLandelijk(val items: List<WeerCodeGebied> = emptyList())


// ------------------------------------------------------------------ Snelwegbeeld (GET /v1/verkeer/weg)
// Hectometre posts, matrix signs (MSI), text signs (DRIP) and traffic jams along a motorway, same as iOS and the website.

@Serializable
data class WegPaal(val weg: String = "", val km: Double = 0.0, val zijde: String = "Re", val lat: Double, val lon: Double, val richting: Double = 0.0) {
    /** "31,5" */
    val kmTekst: String get() = WegBeeld.kmTekst(km)
    val isLinks: Boolean get() = zijde.lowercase().startsWith("l")
}

@Serializable
data class WegRijstrook(val nr: Int = 0, val beeld: String = "leeg", val waarde: Int? = null, val rood: Boolean = false, val pijl: String? = null)

@Serializable
data class WegMatrix(
    val id: String = "", val weg: String = "", val km: Double = 0.0, val zijde: String = "Re", val lat: Double, val lon: Double,
    val richting: Double = 0.0, val rijstroken: List<WegRijstrook> = emptyList(),
) {
    val isLinks: Boolean get() = zijde.lowercase().startsWith("l")
    val zichtbaar: Boolean get() = rijstroken.any { it.beeld != "leeg" }
}

@Serializable
data class WegTekstbord(
    val id: String = "", val lat: Double, val lon: Double, val richting: Double = 0.0, val weg: String? = null, val zijde: String? = null,
    val km: Double? = null, val regels: List<String> = emptyList(), val afbeelding: String? = null,
) {
    val isLinks: Boolean get() = (zijde ?: "").lowercase().startsWith("l")
    /** Lines, or (most signs) only a picture. */
    val heeftTekst: Boolean get() = regels.isNotEmpty() || !afbeelding.isNullOrBlank()
}

@Serializable
data class WegFile(
    val weg: String = "", val zijde: String = "Re", val niveau: String = "langzaam", val snelheid: Int? = null, val lengte: Double? = null,
    /** Points [lat, lon] along the carriageway of that side. */
    val lijn: List<List<Double>> = emptyList(),
) {
    val punten: List<Pair<Double, Double>> get() = lijn.filter { it.size >= 2 }.map { it[0] to it[1] }
    val stilstaand: Boolean get() = niveau == "stilstaand"
    /** Red #E5383B (stationary) or orange #FF9500 (slow). */
    val kleur: Long get() = if (stilstaand) 0xFFE5383B else 0xFFFF9500
}

@Serializable
data class WegBeeld(
    val bijgewerkt: String? = null, val palen: List<WegPaal> = emptyList(), val matrix: List<WegMatrix> = emptyList(),
    val tekstborden: List<WegTekstbord> = emptyList(), val file: List<WegFile> = emptyList(),
) {
    val isLeeg: Boolean get() = palen.isEmpty() && matrix.none { it.zichtbaar } && tekstborden.none { it.heeftTekst } && file.none { it.punten.size >= 2 }
    /** "20:01" */
    val tijd: String get() = bijgewerkt?.let { runCatching { nl.lrvdlinden.aalerts.Fmt.time(Instant.parse(it)) }.getOrNull() } ?: ""

    /**
     * Every matrix portal under the post of the same road and carriageway it belongs to: the nearest hectometre (within
     * 0,3 km; by place when a portal has no hectometre), each post at most one portal, the closest pairs first. A portal
     * without a post nearby stands on its own. Every portal keeps all its lanes as the source sends them.
     */
    fun koppel(): Pair<Map<Int, WegMatrix>, List<WegMatrix>> {
        val bij = mutableMapOf<Int, WegMatrix>()
        val gebruikt = mutableSetOf<String>()
        val portalen = matrix.filter { it.zichtbaar }
        fun afstand(i: Int, m: WegMatrix): Double {
            val p = palen[i]
            val km = if (m.km > 0 && p.km > 0) kotlin.math.abs(p.km - m.km) else Double.MAX_VALUE
            val plek = Geo.distanceKm(p.lat, p.lon, m.lat, m.lon)
            return if (km != Double.MAX_VALUE && plek < 1.0) km else plek
        }
        val paren = portalen.flatMapIndexed { mi, m ->
            palen.indices.filter { palen[it].isLinks == m.isLinks && (m.weg.isBlank() || palen[it].weg.equals(m.weg, true)) }
                .map { Triple(it, mi, afstand(it, m)) }.filter { it.third < 0.3 }
        }.sortedBy { it.third }
        for ((pi, mi, _) in paren) {
            val m = portalen[mi]; val sleutel = "$mi"
            if (pi in bij || sleutel in gebruikt) continue
            bij[pi] = m; gebruikt += sleutel
        }
        val los = portalen.filterIndexed { mi, _ -> "$mi" !in gebruikt }
        return bij to los
    }

    /** Is there something of the motorway within [km] of this spot? */
    fun dichtBij(lat: Double, lon: Double, km: Double = 0.3): Boolean =
        palen.any { Geo.distanceKm(it.lat, it.lon, lat, lon) < km } || matrix.any { Geo.distanceKm(it.lat, it.lon, lat, lon) < km } ||
            tekstborden.any { Geo.distanceKm(it.lat, it.lon, lat, lon) < km } || file.any { f -> f.punten.any { Geo.distanceKm(it.first, it.second, lat, lon) < km } }

    companion object {
        fun kmTekst(km: Double): String = String.format(java.util.Locale.US, "%.1f", km).replace('.', ',')
    }
}

/** What was tapped on the motorway picture, with its text (same wording as iOS and the website). */
sealed class WegKeuze {
    abstract val titel: String
    abstract val regels: List<String>
    data class Matrix(val m: WegMatrix, val tijd: String) : WegKeuze() {
        override val titel get() = tr("Matrixbord", "Matrix sign") + " ${m.weg} ${m.zijde} ${WegBeeld.kmTekst(m.km)}".replace("  ", " ")
        override val regels: List<String> get() {
            val nrs = m.rijstroken.map { it.nr }.filter { it > 0 }
            val stroken = when {
                nrs.isEmpty() -> null
                nrs.size == 1 -> tr("rijstrook ${nrs[0]}", "lane ${nrs[0]}")
                else -> tr("rijstrook ${nrs.min()} t/m ${nrs.max()}", "lanes ${nrs.min()} to ${nrs.max()}")
            }
            return listOf(listOfNotNull(titel, stroken, tijd.ifBlank { null }).joinToString(" · ")) + m.rijstroken.sortedBy { it.nr }.map { r ->
                "${tr("Rijstrook", "Lane")} ${r.nr}: " + when (r.beeld) {
                    "snelheid" -> (r.waarde?.let { tr("$it km/u", "$it km/h") } ?: tr("snelheid", "speed")) + if (r.rood) tr(" (verplicht)", " (mandatory)") else tr(" (advies)", " (advisory)")
                    "kruis" -> tr("dicht", "closed")
                    "pijl" -> if (r.pijl == "rechts") tr("dicht verderop, uitwijken naar rechts", "closed ahead, move right") else tr("dicht verderop, uitwijken naar links", "closed ahead, move left")
                    "einde" -> tr("einde beperking", "end of restriction")
                    "open" -> tr("open", "open")
                    else -> tr("leeg", "blank")
                }
            }
        }
    }
    data class Tekst(val t: WegTekstbord, val tijd: String) : WegKeuze() {
        override val titel get() = tr("Tekstbord", "Text sign") + (t.weg?.let { " $it" } ?: "") + (t.zijde?.let { " $it" } ?: "") + (t.km?.let { " ${WegBeeld.kmTekst(it)}" } ?: "")
        override val regels: List<String> get() = t.regels.ifEmpty { listOf(tr("(afbeelding van het bord)", "(picture of the sign)")) } + listOfNotNull(tijd.ifBlank { null })
    }
    data class File(val f: WegFile) : WegKeuze() {
        override val titel get() = tr("File", "Traffic jam") + " ${f.weg} ${f.zijde}"
        override val regels: List<String> get() = listOf(listOfNotNull(
            titel,
            if (f.stilstaand) tr("stilstaand verkeer", "stationary traffic") else tr("langzaam rijdend verkeer", "slow traffic"),
            f.snelheid?.let { tr("gem. $it km/u", "avg. $it km/h") },
            f.lengte?.let { "${if (it % 1.0 == 0.0) it.toInt().toString() else WegBeeld.kmTekst(it)} km" },
        ).joinToString(" · "))
    }
    data class Paal(val p: WegPaal) : WegKeuze() {
        override val titel get() = tr("Hectometerpaal", "Hectometre post") + " ${p.weg} ${p.zijde} ${p.kmTekst}"
        override val regels: List<String> get() = listOf(titel)
    }
}
