package nl.lrvdlinden.aalerts.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.decodeFromJsonElement
import nl.lrvdlinden.aalerts.R
import nl.lrvdlinden.aalerts.tr
import java.time.Instant

/**
 * Tab Nieuws (same as iOS): police news about our places (text politie.nl, image A-Alerts), an article per KNMI warning
 * and a liveblog per Burgernet, AMBER Alert and Vermist Kind Alert with messages added by the beheer.
 */
@Serializable
data class NieuwsItem(
    val id: String,
    val soort: String,
    val bron: String,
    val titel: String = "",
    val intro: String? = null,
    val plaats: String? = null,
    val at: String? = null,
    val bijgewerkt: String? = null,
    val start: String? = null,
    val status: String? = null,
    val niveau: String? = null,
    val categorie: String? = null,
    val afbeelding: String? = null,
    val link: String? = null,
    @SerialName("bron_url") val bronUrl: String? = null,
    val waarschuwing: String? = null,
    val aantal: Int? = null,
    val alineas: List<NieuwsAlinea>? = null,
    val tijdlijn: List<NieuwsBericht>? = null,
    /** Weather articles: the content in the layout of knmi.nl (map, headline, code, advice). */
    val weer: WeerArtikel? = null,
    /** Set in the beheer: shown as a liveblog (label and banner). Older servers: every Burgernet/AMBER/Vermist Kind item. */
    val liveblog: Boolean? = null,
    /** Photographer of the stock photo when it needs a credit ("JS Fotografie"). */
    @SerialName("foto_bron") val fotoBron: String? = null,
    /** Regional news (112 Nieuws, Omroep Gelderland): tapping opens the source's own article in the app. */
    val extern: Boolean? = null,
    /** The same incident at other regional sources: one item with "Ook bij …". */
    val ook: List<NieuwsOok> = emptyList(),
    /** 2.1.1: the real photo of the item (112 Nieuws feed photo, politie.nl photo) and its credit; older servers send neither. */
    @SerialName("bron_foto") val bronFoto: String? = null,
    @SerialName("bron_foto_credit") val bronFotoCredit: String? = null,
) {
    /**
     * Photo for the cards in Actueel: for 112 Nieuws (regionaal) the photo of the article itself (bron_foto) when there is
     * one; everything else (police: bron_foto is a tiny thumbnail or the logo) keeps afbeelding, as in the old list.
     */
    val actueelFoto: String? get() = bronFoto?.takeIf { soort == "regionaal" && it.isNotBlank() } ?: afbeelding
    /** Credit of that photo ("John Stevens"), only with bron_foto. */
    val actueelFotoCredit: String? get() = if (soort == "regionaal" && !bronFoto.isNullOrBlank()) bronFotoCredit?.takeIf { it.isNotBlank() } else null
    /** All sources of this article (name, url), the leading one first: the source switch in the web view. */
    val bronnen: List<Pair<String, String>> get() = externeUrl?.let { eigen ->
        listOf(bronNaam to eigen) + ook.mapNotNull { o -> o.bronUrl?.let { (o.bronNaam ?: o.bron) to it } }
    } ?: emptyList()
    /** "Ook bij De Stentor en Omroep Gelderland". */
    val ookBij: String? get() {
        val namen = ook.map { it.bronNaam ?: it.bron }
        if (namen.isEmpty()) return null
        val lijst = if (namen.size == 1) namen[0] else namen.dropLast(1).joinToString(", ") + tr(" en ", " and ") + namen.last()
        return tr("Ook bij ", "Also at ") + lijst
    }
    /** The source article to open in the app's web view, for regional news. */
    val externeUrl: String? get() = bronUrl.takeIf { extern == true }
    val isLiveblog: Boolean get() = liveblog ?: (soort == "liveblog")
    /** Filter chips: "Liveblogs" follows the beheer switch, the others the kind of item. */
    fun hoortBij(filter: String?): Boolean = filter == null || (if (filter == "liveblog") isLiveblog else soort == filter)
    val atInstant: Instant get() = parseInstant(at) ?: Instant.now()
    val laatste: Instant get() = maxOf(parseInstant(bijgewerkt) ?: atInstant, atInstant)
    val isAfgerond get() = status == "afgerond"
    val isLive get() = soort == "liveblog" && !isAfgerond
    val bronNaam: String get() = when (bron) {
        "burgernet" -> "Burgernet"
        "amber" -> "AMBER Alert"
        "vermistkind" -> tr("Vermist Kind", "Missing Child")
        "vnog" -> "VNOG"
        "nlalert" -> "NL-Alert"
        "knmi" -> "KNMI"
        "112nieuws" -> "112 Nieuws"
        "gld" -> "Omroep Gelderland"
        "stentor" -> "De Stentor"
        else -> tr("Politie", "Police")
    }
    val label: String get() = if (isLiveblog) tr("Liveblog", "Live blog") + " · " + basisLabel else basisLabel
    private val basisLabel: String get() = when (soort) {
        "liveblog" -> bronNaam
        "weer" -> tr("Weer", "Weather") + " · " + Waarschuwing.codeLabel(niveau)
        "regionaal" -> bronNaam + (plaats?.let { " · $it" } ?: "")
        else -> tr("Politie", "Police") + (plaats?.let { " · $it" } ?: "")
    }
    val kleur: Color get() = when (bron) {
        "burgernet" -> Color(0xFF0067B1)
        "amber" -> Color(0xFFEC6E24)
        "vermistkind" -> Color(0xFF1B265E)
        "vnog" -> Color(0xFF48277F)
        "nlalert" -> Color(0xFF1D1D1F)
        "knmi" -> Waarschuwing.codeColor(niveau)
        "112nieuws" -> Color(0xFFDC2626)
        "gld" -> Color(0xFF0A5BA5)
        "stentor" -> Color(0xFF1F3E7A)
        else -> Color(0xFF1E3A8C)
    }
    val icon: Int get() = when (bron) {
        "burgernet" -> R.drawable.icon_burgernet
        "amber" -> R.drawable.icon_amber
        "vermistkind" -> R.drawable.icon_vermistkind
        "vnog" -> R.drawable.icon_vnog
        "nlalert" -> R.drawable.icon_nlalert
        "knmi" -> R.drawable.icon_knmi
        "112nieuws", "gld", "stentor" -> when (categorie) { "brand" -> R.drawable.icon_brandweer; "traumaheli" -> R.drawable.icon_traumaheli; "politie" -> R.drawable.icon_politie; else -> R.drawable.icon_ambulance }
        else -> R.drawable.icon_politie
    }
}

@Serializable
data class NieuwsAlinea(val titel: String? = null, val tekst: String = "")

@Serializable
data class NieuwsBericht(
    val id: Int? = null,
    val at: String? = null,
    val soort: String = "update",
    val door: String = "",
    val titel: String? = null,
    val tekst: String = "",
    val plaats: String? = null,
    val foto: String? = null,
    val url: String? = null,
) {
    val atInstant: Instant get() = parseInstant(at) ?: Instant.now()
    /** Added by A-Alerts (beheer). */
    val isEigen get() = door == "a-alerts"
}

object NieuwsStore {
    var items by mutableStateOf<List<NieuwsItem>>(emptyList())
    var loading by mutableStateOf(false)
    var fout by mutableStateOf<String?>(null)
    private var geladen = 0L

    suspend fun load(force: Boolean = false) {
        if (!force && items.isNotEmpty() && System.currentTimeMillis() - geladen < 60_000) return
        loading = items.isEmpty()
        try {
            items = Api.nieuws30()
            fout = null
            geladen = System.currentTimeMillis()
        } catch (e: Exception) {
            if (items.isEmpty()) fout = e.message
        } finally { loading = false }
    }
}

/** One item that fails to decode is skipped, never the whole list. */
internal fun nieuwsLijst(json: String): List<NieuwsItem> =
    (AppJson.parseToJsonElement(json) as? JsonArray).orEmpty().mapNotNull { runCatching { AppJson.decodeFromJsonElement<NieuwsItem>(it) }.getOrNull() }


/** Weather article like the warning on knmi.nl (GET /v1/nieuws/:id → "weer"). */
@Serializable
data class WeerArtikel(
    val kop: String = "",
    val code: String = "",
    val niveau: String? = null,
    val soort: String? = null,
    val omschrijving: String? = null,
    val uitgifte: String? = null,
    val details: String? = null,
    val adviezen: List<String> = emptyList(),
    val opgeheven: Boolean = false,
    val tijdvak: String? = null,
    val datumKop: String? = null,
    val vanafTot: String? = null,
    val tijdvakken: List<WeerVak>? = null,
    val gebieden: List<WeerGebied> = emptyList(),
) {
    val kleur: Color get() = Waarschuwing.codeColor(if (opgeheven) "green" else niveau)
    /** Dark text on yellow, white on the other codes. */
    val opKleur: Color get() = if (!opgeheven && (niveau == null || niveau == "yellow")) Color(0xFF1D1D1F) else Color.White
}

@Serializable
data class WeerVak(val niveau: String? = null, val code: String = "", val tekst: String = "")

@Serializable
data class WeerGebied(val niveau: String? = null, val gebied: List<List<List<Double>>>? = null)

/** The same incident at another regional source. */
@Serializable
data class NieuwsOok(
    val id: String,
    val bron: String = "",
    @SerialName("bron_naam") val bronNaam: String? = null,
    val titel: String = "",
    @SerialName("bron_url") val bronUrl: String? = null,
)
