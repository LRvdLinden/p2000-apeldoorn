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
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.util.Locale
import kotlin.coroutines.resume

/**
 * Access per device: the server can give this install access to all of the Netherlands (GET /v1/toegang).
 * Only then the filter shows "Gebied": the own region (default), all of the Netherlands, or a radius around the
 * current location. Without access (or when the server does not know the route yet) everything stays regional.
 */
/** Answer of GET /v1/toegang: nationwide or not, and which parts of the app the server delivers nationwide. */
data class Toegang(val landelijk: Boolean, val onderdelen: Set<String> = emptySet())

object Landelijk {
    private lateinit var prefs: SharedPreferences
    private lateinit var app: Context

    /** True only when the server said so for this install. */
    var toegang by mutableStateOf(false); private set
    /** Parts the server delivers nationwide: "p2000", "waarschuwingen", "nieuws", "verkeer", "lucht" (missing = only p2000). */
    var onderdelen by mutableStateOf(setOf("p2000")); private set
    private var gebiedState = mutableStateOf("regio")
    private var kmState = mutableStateOf(25)
    private var laatsteCheck = 0L

    fun init(ctx: Context) {
        if (::prefs.isInitialized) return
        app = ctx.applicationContext
        prefs = app.getSharedPreferences("toegang", Context.MODE_PRIVATE)
        toegang = prefs.getBoolean("landelijk", false)
        onderdelen = (prefs.getStringSet("onderdelen", null)?.toSet() ?: emptySet()) + "p2000"
        gebiedState.value = prefs.getString("gebied", "regio")?.takeIf { it in GEBIEDEN } ?: "regio"
        kmState.value = prefs.getInt("km", 25).coerceIn(MIN_KM, MAX_KM)
    }

    /** The choice of the user: "regio", "nl" or "straal" (kept also while access is gone). */
    var gebied: String
        get() = gebiedState.value
        set(v) {
            val n = v.takeIf { it in GEBIEDEN } ?: "regio"
            if (gebiedState.value == n) return
            gebiedState.value = n
            if (::prefs.isInitialized) prefs.edit().putString("gebied", n).apply()
            Settings.onPushSettingsChanged?.invoke()
        }

    /** Radius in km for "straal" (5–150). */
    var km: Int
        get() = kmState.value
        set(v) {
            val n = v.coerceIn(MIN_KM, MAX_KM)
            if (kmState.value == n) return
            kmState.value = n
            if (::prefs.isInitialized) prefs.edit().putInt("km", n).apply()
            Settings.onPushSettingsChanged?.invoke()
        }

    /** What applies now: the choice only counts with access. */
    val effectief: String get() = if (toegang) gebied else "regio"

    /** The current location for "straal" (rounded, from the same place as "Mijn buurt"); null when unknown. */
    val locatie: Pair<Double, Double>? get() = if (Settings.currentLat != 0.0) Settings.currentLat to Settings.currentLon else null

    /** All of the Netherlands or a radius with a known location: the server picks the alerts, the place filter is skipped. */
    val actief: Boolean get() = when (effectief) {
        "nl" -> true
        "straal" -> locatie != null
        else -> false
    }

    /** Nationwide or radius for this part of the app (only when the server offers it nationwide). */
    fun actiefVoor(onderdeel: String): Boolean = actief && onderdeel in onderdelen

    /** Extra parameters for one part ("p2000", "waarschuwingen", "nieuws", "verkeer", "lucht"), or null for regional. */
    fun query(onderdeel: String): String? = if (onderdeel in onderdelen) query else null

    /** Changes when what the app fetches changes (area, radius, parts): a key to fetch again. */
    val sleutel: String get() = "$effectief|$km|${onderdelen.sorted().joinToString(",")}"

    /** Extra parameters for GET /v1/meldingen, or null for the regional list. */
    val query: String? get() = when (effectief) {
        "nl" -> "gebied=nl"
        "straal" -> locatie?.let { (la, lo) -> "gebied=straal&lat=${f(la)}&lon=${f(lo)}&km=$km" }
        else -> null
    }

    private fun f(d: Double) = String.format(Locale.US, "%.3f", d)

    /** GET /v1/toegang at start and back in the foreground (at most every 10 minutes unless forced). */
    suspend fun check(force: Boolean = false) {
        if (!::prefs.isInitialized) return
        val nu = System.currentTimeMillis()
        if (!force && nu - laatsteCheck < 10 * 60_000) return
        val t = Api.toegang() ?: return // no connection: keep what we knew
        laatsteCheck = nu
        val r = t.landelijk
        val o = t.onderdelen + "p2000"
        if (o != onderdelen) { onderdelen = o; prefs.edit().putStringSet("onderdelen", o).apply() }
        if (r == toegang) return
        toegang = r
        prefs.edit().putBoolean("landelijk", r).apply()
        if (!r) {
            // Access gone: back to the region.
            gebiedState.value = "regio"
            prefs.edit().putString("gebied", "regio").apply()
        }
        Settings.onPushSettingsChanged?.invoke()
    }

    // ------------------------------------------------------------ location for "straal" (foreground only)

    private var pushPunt: Pair<Double, Double>? = null
    private var laatsteVers = 0L

    /** The distance after which the list is fetched again and the push registration gets the new spot. */
    private fun drempelKm() = maxOf(1.0, km * 0.1)

    /**
     * While "straal" is on: refreshes the location (last known; at most every 2 minutes once a fresh one, never in the
     * background) and, after a significant move, tells the server so pushes follow. Returns true when the spot moved.
     */
    suspend fun volgLocatie(ctx: Context, vers: Boolean = false): Boolean {
        if (effectief != "straal") return false
        if (ContextCompat.checkSelfPermission(ctx, android.Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) return false
        val voor = locatie
        val nu = System.currentTimeMillis()
        val punt = (if (vers || nu - laatsteVers > 2 * 60_000) { laatsteVers = nu; huidigeLocatie(ctx) } else null) ?: laatstBekend(ctx)
        punt ?: return false
        Settings.currentLat = Math.round(punt.first * 1000) / 1000.0
        Settings.currentLon = Math.round(punt.second * 1000) / 1000.0
        val na = locatie ?: return false
        val verplaatst = voor == null || Geo.distanceKm(voor.first, voor.second, na.first, na.second) >= drempelKm()
        val p = pushPunt
        if (p == null || Geo.distanceKm(p.first, p.second, na.first, na.second) >= drempelKm()) {
            pushPunt = na
            Settings.onPushSettingsChanged?.invoke()
        }
        return verplaatst
    }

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

    /** Name of the place at the current location (on the device), for under the radius. */
    suspend fun plaatsNaam(ctx: Context): String? {
        val (la, lo) = locatie ?: return null
        Werkgebied.plaatsen.firstOrNull { it.woonplaats && it.contains(la, lo) }?.let { return it.naam }
        return withContext(Dispatchers.IO) { runCatching { geocode(ctx, la, lo) }.getOrNull() }
    }

    @Suppress("DEPRECATION")
    private fun geocode(ctx: Context, la: Double, lo: Double): String? {
        if (!android.location.Geocoder.isPresent()) return null
        val a = android.location.Geocoder(ctx, Locale("nl", "NL")).getFromLocation(la, lo, 1)?.firstOrNull() ?: return null
        return a.locality ?: a.subAdminArea
    }

    /** What the push registration sends: the area, and for "straal" the km and the rounded spot. */
    fun pushVelden(): Map<String, Any?> {
        val g = effectief
        val out = mutableMapOf<String, Any?>("gebied" to if (g == "straal" && locatie == null) "regio" else g)
        // All of the Netherlands: no radius ("Mijn buurt" does not apply there, as in the list).
        if (out["gebied"] == "nl") { out["radius_km"] = null; out["lat"] = null; out["lon"] = null }
        if (out["gebied"] == "straal") locatie?.let { (la, lo) ->
            out["radius_km"] = km.coerceAtMost(MAX_KM).toDouble()
            out["lat"] = Math.round(la * 1000) / 1000.0
            out["lon"] = Math.round(lo * 1000) / 1000.0
        }
        return out
    }

    const val MIN_KM = 5
    const val MAX_KM = 150
    private val GEBIEDEN = setOf("regio", "nl", "straal")
}
