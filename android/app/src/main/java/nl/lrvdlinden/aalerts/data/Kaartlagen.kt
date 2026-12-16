package nl.lrvdlinden.aalerts.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import nl.lrvdlinden.aalerts.R
import nl.lrvdlinden.aalerts.tr
import java.time.Instant

// 2.1.1: new map layers Posten, Natuurbrandrisico, Bliksem and the time bar of Neerslagradar (same as iOS).
// Formats: GET /v1/posten, /v1/natuurbrand, /v1/bliksem and the extra fields of /v1/radar. A layer whose endpoint gives
// nothing (404, beschikbaar: false or an empty list) is hidden.

/** One station or bridge from GET /v1/posten (all of the Netherlands). */
@Serializable
data class Post(
    val id: String, val soort: String = "", val naam: String = "", val lat: Double, val lon: Double, val plaats: String? = null,
    /** There is a station detail with figures (GET /v1/posten/{id}). */
    val stats: Boolean = false,
    /** Bridges only: open now (true), closed (false) or unknown (null), and since when open. */
    val open: Boolean? = null, val sinds: String? = null,
)

@Serializable
data class PostenAntwoord(val bijgewerkt: String? = null, val bron: String? = null, val items: List<Post> = emptyList())

/** The kinds of stations in "Posten", in this order (as iOS). */
object PostSoort {
    val ALLE = listOf("brandweer", "ambulance", "politie", "knrm", "helikopter", "bruggen")
    fun naam(s: String) = when (s) {
        "brandweer" -> tr("Brandweerkazernes", "Fire stations"); "ambulance" -> tr("Ambulanceposten", "Ambulance stations")
        "politie" -> tr("Politiebureaus", "Police stations"); "knrm" -> tr("KNRM-reddingstations", "KNRM lifeboat stations")
        "helikopter" -> tr("Helikopterbases", "Helicopter bases"); else -> tr("Bruggen", "Bridges")
    }
    /** Short name for the summary on the main screen ("Brandweer · ambulance · politie · KNRM"). */
    fun kort(s: String) = when (s) {
        "brandweer" -> tr("brandweer", "fire"); "ambulance" -> tr("ambulance", "ambulance"); "politie" -> tr("politie", "police")
        "knrm" -> "KNRM"; "helikopter" -> tr("helikopterbases", "helicopter bases"); else -> tr("bruggen", "bridges")
    }
    /** Our own service icon in white on a coloured square (brandweer #c8102e, ambulance #e6b800, politie #1f3c88). */
    fun tegelKleur(s: String): Long? = when (s) { "brandweer" -> 0xFFC8102E; "ambulance" -> 0xFFE6B800; "politie" -> 0xFF1F3C88; else -> null }
    /** The icon: a service icon (tinted white on [tegelKleur]) or an icon that is a whole tile/badge itself. */
    fun icoon(s: String): Int = when (s) {
        "brandweer" -> R.drawable.icon_brandweer; "ambulance" -> R.drawable.icon_ambulance; "politie" -> R.drawable.icon_politie
        "knrm" -> R.drawable.post_knrm; "helikopter" -> R.drawable.post_helikopterbasis; else -> R.drawable.post_brug
    }
}

@Serializable
data class NatuurbrandFase(val fase: Int = 1, val naam: String? = null, val kleur: String? = null, val advies: String? = null)

@Serializable
data class NatuurbrandRegio(val nr: Int = 0, val naam: String = "", val fase: Int = 1, val sinds: String? = null, val advies: String? = null)

@Serializable
data class Natuurbrand(
    val beschikbaar: Boolean = false, val bijgewerkt: String? = null, val bron: String? = null, val link: String? = null,
    val fases: List<NatuurbrandFase> = emptyList(), val regios: List<NatuurbrandRegio> = emptyList(),
) {
    companion object {
        /** Phase 1 green, 2 orange, 3 red. */
        fun kleur(fase: Int): Color = when (fase) { 3 -> Color(0xFFE5383B); 2 -> Color(0xFFF08C00); else -> Color(0xFF2E9E44) }
        fun kleurArgb(fase: Int): Long = when (fase) { 3 -> 0xFFE5383B; 2 -> 0xFFF08C00; else -> 0xFF2E9E44 }
        fun titel(fase: Int) = when (fase) { 3 -> tr("Hoog risico", "High risk"); 2 -> tr("Verhoogd risico", "Increased risk"); else -> tr("Laag risico", "Low risk") }
        fun uitleg(fase: Int) = when (fase) {
            3 -> tr("Grote kans op brand, en lastig te blussen. De regio kleurt rood.", "High chance of a fire, and hard to put out. The region turns red.")
            2 -> tr("Een brand kan ontstaan en zich snel uitbreiden. De regio kleurt oranje.", "A fire can start and spread quickly. The region turns orange.")
            else -> tr("Weinig kans op een natuurbrand. De normale stand.", "Little chance of a wildfire. The normal level.")
        }
    }
}

@Serializable
data class BliksemCel(val lat: Double, val lon: Double, val at: String? = null, val min: Int = 0)

@Serializable
data class Bliksem(
    val beschikbaar: Boolean = false, val van: String? = null, val tot: String? = null, val bron: String? = null,
    @SerialName("cel_km") val celKm: Double = 2.0, val cellen: List<BliksemCel> = emptyList(),
) {
    companion object {
        /** Red (newest) to yellow (30 minutes earlier). */
        fun kleur(min: Int): Long {
            val t = (min.coerceIn(0, 30)) / 30f
            val r = 0xE5 + ((0xFF - 0xE5) * t).toInt(); val g = 0x38 + ((0xD5 - 0x38) * t).toInt(); val b = 0x3B + ((0x4A - 0x3B) * t).toInt()
            return 0xFF000000 or (r.toLong() shl 16) or (g.toLong() shl 8) or b.toLong()
        }
    }
}

@Serializable
data class RadarFrame(val at: String? = null, val verwachting: Boolean = false, val url: String? = null, val tiles: String? = null) {
    val atInstant: Instant? get() = parseInstant(at)
}

/** Data of the new layers; null = not (yet) available, so the layer is hidden. */
object KaartData {
    var posten by mutableStateOf<List<Post>?>(null); private set
    var natuurbrand by mutableStateOf<Natuurbrand?>(null); private set
    var bliksem by mutableStateOf<Bliksem?>(null); private set
    private var postenGeladen = 0L

    /** Stations: refreshed at most every hour (the server refreshes them daily, bridges every few minutes). */
    suspend fun laadPosten(force: Boolean = false) {
        if (!force && posten != null && System.currentTimeMillis() - postenGeladen < 300_000) return
        Api.posten()?.let { posten = it.items.takeIf { l -> l.isNotEmpty() }; postenGeladen = System.currentTimeMillis() }
    }
    suspend fun laadNatuurbrand() { natuurbrand = Api.natuurbrand()?.takeIf { it.beschikbaar && it.regios.isNotEmpty() } }
    suspend fun laadBliksem() { bliksem = Api.bliksem()?.takeIf { it.beschikbaar } }

    /** Whether there is anything of that kind of station (KNRM and bridges only come from /v1/posten). */
    fun heeftSoort(s: String): Boolean = when (s) {
        "brandweer", "ambulance", "politie" -> true
        "helikopter" -> true
        else -> posten?.any { it.soort == s } == true
    }
}
