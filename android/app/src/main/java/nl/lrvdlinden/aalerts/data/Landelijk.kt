package nl.lrvdlinden.aalerts.data

import android.annotation.SuppressLint
import android.content.Context
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import java.util.Locale
import kotlin.coroutines.resume

/** Answer of GET /v1/toegang: nationwide or not, which parts the server delivers nationwide, and the region filter. */
data class Toegang(val landelijk: Boolean, val onderdelen: Set<String> = emptySet(), val regios: Boolean = false)

/**
 * Access per device: the server can give this install access to all of the Netherlands (GET /v1/toegang).
 * Only then the place filter shows "Heel Nederland" at the top. Only with that ticked the app works nationwide:
 * without "Mijn buurt" everything in the Netherlands (gebied=nl), with "Mijn buurt" its radius and centre anywhere in
 * the Netherlands (gebied=straal), optionally limited to some safety regions. Otherwise everything is exactly as before.
 */
object Landelijk {
    private lateinit var prefs: SharedPreferences

    /** True only when the server said so for this install. */
    var toegang by mutableStateOf(false); private set
    /** Parts the server delivers nationwide: "p2000", "waarschuwingen", "nieuws", "verkeer", "lucht" (missing = only p2000). */
    var onderdelen by mutableStateOf(setOf("p2000")); private set
    /** The server filters on safety regions itself (?regios=); otherwise the app filters what it can. */
    var serverRegios by mutableStateOf(false); private set
    private val heelNLState = mutableStateOf(false)
    private val regiosState = mutableStateOf<Set<Int>>(emptySet())
    private var laatsteCheck = 0L

    fun init(ctx: Context) {
        if (::prefs.isInitialized) return
        prefs = ctx.applicationContext.getSharedPreferences("toegang", Context.MODE_PRIVATE)
        toegang = prefs.getBoolean("landelijk", false)
        onderdelen = (prefs.getStringSet("onderdelen", null)?.toSet() ?: emptySet()) + "p2000"
        serverRegios = prefs.getBoolean("serverRegios", false)
        heelNLState.value = prefs.getBoolean("heelNL", false)
        regiosState.value = prefs.getStringSet("regios", null)?.mapNotNull { it.toIntOrNull() }?.toSet() ?: emptySet()
    }

    /** "Heel Nederland" in the place filter (kept while access is gone, but then it does nothing). */
    var heelNL: Boolean
        get() = heelNLState.value
        set(v) {
            if (heelNLState.value == v) return
            heelNLState.value = v
            if (::prefs.isInitialized) prefs.edit().putBoolean("heelNL", v).apply()
            Settings.onPushSettingsChanged?.invoke()
        }

    /** Chosen safety regions (numbers of /v1/veiligheidsregios); empty = all of the Netherlands. */
    var regios: Set<Int>
        get() = regiosState.value
        set(v) {
            if (regiosState.value == v) return
            regiosState.value = v
            if (::prefs.isInitialized) prefs.edit().putStringSet("regios", v.map { it.toString() }.toSet()).apply()
            Settings.onPushSettingsChanged?.invoke()
        }

    /** Mijn buurt may go up to 150 km for a device with access (others: as before). */
    val maxBuurtKm: Int get() = if (toegang) MAX_KM else 25

    /** What applies now: "regio" (as before), "nl" or "straal" (Mijn buurt anywhere in the Netherlands). */
    val effectief: String get() = when {
        !toegang || !heelNL -> "regio"
        Settings.radiusActive -> "straal"
        else -> "nl"
    }

    /** Nationwide or radius: the server picks the area, the place filter and the werkgebied are skipped. */
    val actief: Boolean get() = effectief != "regio"

    /** Nationwide or radius for this part of the app (only when the server offers it nationwide). */
    fun actiefVoor(onderdeel: String): Boolean = actief && onderdeel in onderdelen

    /** Extra parameters for one part ("p2000", "waarschuwingen", "nieuws", "verkeer"), or null for regional. */
    fun query(onderdeel: String): String? = if (onderdeel in onderdelen) query else null

    /** The same without the region filter: the fallback when the server refuses ?regios=. */
    fun queryZonderRegios(onderdeel: String): String? = if (onderdeel in onderdelen) basis() else null

    /** Changes when what the app fetches changes (area, radius, regions, parts): a key to fetch again. */
    val sleutel: String get() = "${query ?: "regio"}|${onderdelen.sorted().joinToString(",")}"

    /** Extra parameters for GET /v1/meldingen and the other lists, or null for the regional list. */
    val query: String? get() {
        val b = basis() ?: return null
        return if (regios.isEmpty()) b else b + "&regios=" + regios.sorted().joinToString(",")
    }

    private fun basis(): String? = when (effectief) {
        "nl" -> "gebied=nl"
        "straal" -> Settings.radiusCenter?.let { (la, lo) -> "gebied=straal&lat=${f(la)}&lon=${f(lo)}&km=${km()}" }
        else -> null
    }

    private fun km(): Int = Settings.radiusKm.toInt().coerceIn(1, MAX_KM)
    private fun f(d: Double) = String.format(Locale.US, "%.3f", d)

    /**
     * Safety regions in the app itself, for what the server did not filter (it does not know ?regios= yet, or a part
     * it does not filter): a spot inside one of the chosen regions. Items without a spot are kept.
     */
    fun inRegios(lat: Double?, lon: Double?): Boolean {
        if (!actief || regios.isEmpty() || serverRegios) return true
        val la = lat ?: return true; val lo = lon ?: return true
        val lijst = Store.veiligheidsregios.filter { it.nr in regios }
        if (lijst.isEmpty()) return true
        return lijst.any { it.bevat(la, lo) }
    }

    /** GET /v1/toegang at start and back in the foreground (at most every 10 minutes unless forced). */
    suspend fun check(force: Boolean = false) {
        if (!::prefs.isInitialized) return
        val nu = System.currentTimeMillis()
        if (!force && nu - laatsteCheck < 10 * 60_000) return
        val t = Api.toegang() ?: return // no connection: keep what we knew
        laatsteCheck = nu
        val o = t.onderdelen + "p2000"
        if (o != onderdelen) { onderdelen = o; prefs.edit().putStringSet("onderdelen", o).apply() }
        if (t.regios != serverRegios) { serverRegios = t.regios; prefs.edit().putBoolean("serverRegios", t.regios).apply() }
        if (t.landelijk == toegang) return
        toegang = t.landelijk
        prefs.edit().putBoolean("landelijk", t.landelijk).apply()
        if (!t.landelijk) {
            // Access gone: "Heel Nederland" off, Mijn buurt back within the normal maximum.
            heelNLState.value = false
            prefs.edit().putBoolean("heelNL", false).apply()
            if (Settings.radiusKm > maxBuurtKm) Settings.radiusKm = maxBuurtKm.toDouble()
        }
        Settings.onPushSettingsChanged?.invoke()
    }

    // ------------------------------------------------------------ location for Mijn buurt nationwide (foreground only)

    private var pushPunt: Pair<Double, Double>? = null
    private var laatsteVers = 0L

    /** The distance after which the push registration gets the new spot. */
    private fun drempelKm() = maxOf(1.0, km() * 0.1)

    /**
     * While Mijn buurt runs nationwide around the current location: refreshes that location (last known; at most every
     * 2 minutes a fresh one, never in the background) and, after a significant move, tells the server so pushes follow.
     */
    suspend fun volgLocatie(ctx: Context, vers: Boolean = false): Boolean {
        if (!toegang || !heelNL || !Settings.radiusEnabled || Settings.radiusMode == "vast") return false
        if (ContextCompat.checkSelfPermission(ctx, android.Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) return false
        val voor = huidig()
        val nu = System.currentTimeMillis()
        val punt = (if (vers || nu - laatsteVers > 2 * 60_000) { laatsteVers = nu; huidigeLocatie(ctx) } else null) ?: laatstBekend(ctx)
        punt ?: return false
        Settings.currentLat = Math.round(punt.first * 1000) / 1000.0
        Settings.currentLon = Math.round(punt.second * 1000) / 1000.0
        val na = huidig() ?: return false
        val verplaatst = voor == null || Geo.distanceKm(voor.first, voor.second, na.first, na.second) >= drempelKm()
        val p = pushPunt
        if (p == null || Geo.distanceKm(p.first, p.second, na.first, na.second) >= drempelKm()) {
            pushPunt = na
            Settings.onPushSettingsChanged?.invoke()
        }
        return verplaatst
    }

    private fun huidig(): Pair<Double, Double>? = if (Settings.currentLat != 0.0) Settings.currentLat to Settings.currentLon else null

    @SuppressLint("MissingPermission")
    private fun laatstBekend(ctx: Context): Pair<Double, Double>? {
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return lm.getProviders(true).mapNotNull { runCatching { lm.getLastKnownLocation(it) }.getOrNull() }.maxByOrNull { it.time }?.let { it.latitude to it.longitude }
    }

    /** One current fix (Android 11+; network first, it is cheap), otherwise null. */
    @SuppressLint("MissingPermission")
    private suspend fun huidigeLocatie(ctx: Context): Pair<Double, Double>? {
        if (Build.VERSION.SDK_INT < 30) return null
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val provider = listOf(LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER).firstOrNull { runCatching { lm.isProviderEnabled(it) }.getOrDefault(false) } ?: return null
        return withTimeoutOrNull(10_000) {
            suspendCancellableCoroutine<Pair<Double, Double>?> { cont ->
                val cancel = android.os.CancellationSignal()
                cont.invokeOnCancellation { cancel.cancel() }
                runCatching {
                    lm.getCurrentLocation(provider, cancel, ContextCompat.getMainExecutor(ctx)) { loc ->
                        if (cont.isActive) cont.resume(loc?.let { it.latitude to it.longitude })
                    }
                }.onFailure { if (cont.isActive) cont.resume(null) }
            }
        }
    }

    /** What the push registration sends: the area, for "straal" the Mijn buurt radius and spot, and the regions. */
    fun pushVelden(): Map<String, Any?> {
        val g = effectief
        val out = mutableMapOf<String, Any?>("gebied" to g)
        when (g) {
            // All of the Netherlands: no radius.
            "nl" -> { out["radius_km"] = null; out["lat"] = null; out["lon"] = null }
            "straal" -> Settings.radiusCenter?.let { (la, lo) ->
                out["radius_km"] = km().toDouble()
                out["lat"] = Math.round(la * 1000) / 1000.0
                out["lon"] = Math.round(lo * 1000) / 1000.0
            }
        }
        if (g != "regio") out["veiligheidsregios"] = regios.sorted()
        return out
    }

    const val MAX_KM = 150
}
