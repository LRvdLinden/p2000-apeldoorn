package nl.lrvdlinden.aalerts.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*
import nl.lrvdlinden.aalerts.BuildConfig
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.net.URLEncoder
import java.util.concurrent.TimeUnit

/** Client for the A-Alerts API (Cloudflare Worker): the same API the Apple apps and the website use. */
object Api {
    /** The install id of this device (X-AAlerts-Installatie on every call to the A-Alerts API); set at app start. */
    @Volatile var installId: String? = null
    private val apiHost: String? = runCatching { java.net.URI(BuildConfig.API_BASE).host }.getOrNull()

    /** Signed token for X-AAlerts-Token (soort a, valid 10 minutes); null without a key. */
    private fun token(): String? {
        val key = BuildConfig.API_KEY
        if (key.isEmpty()) return null
        val basis = "a.${System.currentTimeMillis() / 1000}"
        val mac = javax.crypto.Mac.getInstance("HmacSHA256").apply { init(javax.crypto.spec.SecretKeySpec(key.toByteArray(), "HmacSHA256")) }
        return basis + "." + mac.doFinal(basis.toByteArray()).joinToString("") { "%02x".format(it) }
    }

    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .addInterceptor { chain ->
            chain.proceed(chain.request().newBuilder()
                .apply { token()?.let { header("X-AAlerts-Token", it) } }
                .apply { installId?.takeIf { chain.request().url.host == apiHost }?.let { header("X-AAlerts-Installatie", it) } }
                .header("Accept", "application/json")
                .header("X-App-Client", "A-Alerts-Android/${BuildConfig.VERSION_NAME}")
                .header("User-Agent", "A-Alerts-Android/${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
                .build())
        }
        .build()
    private val JSON_TYPE = "application/json; charset=utf-8".toMediaType()
    private val base = BuildConfig.API_BASE

    class HttpException(val code: Int, val reason: String? = null) : Exception(if (reason.isNullOrBlank()) "HTTP $code" else "HTTP $code ($reason)")

    /** The worker answers errors with {"error": …} or, for pushes, {"reason": …}. */
    private fun reasonOf(body: String?): String? = runCatching {
        val o = AppJson.parseToJsonElement(body ?: "").jsonObject
        (o["reason"] ?: o["error"])?.jsonPrimitive?.contentOrNull
    }.getOrNull()

    private suspend fun getText(url: String): String = withContext(Dispatchers.IO) {
        client.newCall(Request.Builder().url(url).build()).execute().use { r ->
            if (!r.isSuccessful) throw HttpException(r.code)
            r.body?.string() ?: ""
        }
    }

    /**
     * GET with the area of this device (access per device, [Landelijk.query]) for one part of the app; regional when the
     * server does not offer that part nationwide. A refused area (4xx) falls back to the regional answer.
     */
    private suspend fun getGebied(url: String, onderdeel: String): String {
        val q = Landelijk.query(onderdeel) ?: return getText(url)
        val sep = if ('?' in url) "&" else "?"
        return try { getText(url + sep + q) }
        catch (e: HttpException) {
            if (e.code !in 400..499) throw e
            // A server that does not know ?regios= yet: the area without it (the app filters the regions), else regional.
            val zonder = Landelijk.queryZonderRegios(onderdeel)
            if (zonder != null && zonder != q) runCatching { getText(url + sep + zonder) }.getOrNull()?.let { return it }
            getText(url)
        }
    }

    private suspend fun send(method: String, path: String, body: Any? = null): String = withContext(Dispatchers.IO) {
        val rb = body?.let { toJson(it).toString().toRequestBody(JSON_TYPE) } ?: if (method == "POST") "".toRequestBody(JSON_TYPE) else null
        client.newCall(Request.Builder().url(base + path).method(method, rb).build()).execute().use { r ->
            if (!r.isSuccessful) throw HttpException(r.code, reasonOf(r.body?.string()))
            r.body?.string() ?: ""
        }
    }

    fun toJson(v: Any?): JsonElement = when (v) {
        null -> JsonNull
        is JsonElement -> v
        is String -> JsonPrimitive(v)
        is Number -> JsonPrimitive(v)
        is Boolean -> JsonPrimitive(v)
        is Map<*, *> -> JsonObject(v.entries.associate { it.key.toString() to toJson(it.value) })
        is Iterable<*> -> JsonArray(v.map { toJson(it) })
        else -> JsonPrimitive(v.toString())
    }

    internal fun enc(s: String) = URLEncoder.encode(s, "UTF-8").replace("+", "%20")

    /** The list: regional, or (only for a device with access) all of the Netherlands / a radius ([Landelijk.query]). */
    suspend fun meldingen(limit: Int = 300): List<Melding> =
        AppJson.decodeFromString(getGebied("${base}v1/meldingen?limit=$limit", "p2000"))
    /** GET /v1/toegang: true when this install may see all of the Netherlands; false on any answer that is not a yes
     *  (also when the server does not know the route yet); null without a connection. */
    suspend fun toegang(): Toegang? = try {
        val o = AppJson.parseToJsonElement(getText("${base}v1/toegang")).jsonObject
        val ja = o["landelijk"]?.jsonPrimitive?.booleanOrNull ?: false
        // Without "onderdelen" the server only knows the P2000 alerts nationwide.
        val onderdelen = (o["onderdelen"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }?.toSet() ?: setOf("p2000")
        Toegang(ja, if (ja) onderdelen + "p2000" else emptySet(), ja && o["regios"]?.jsonPrimitive?.booleanOrNull == true)
    } catch (e: HttpException) { if (e.code >= 500) null else Toegang(false) } catch (e: kotlinx.serialization.SerializationException) { Toegang(false) } catch (e: IllegalArgumentException) { Toegang(false) } catch (e: Exception) { null }
    /** Alerts of one place (?plaats=) or unit (?eenheid=), newest first. */
    suspend fun meldingen(filter: MeldingFilter, limit: Int = 100): List<Melding> =
        AppJson.decodeFromString(getText("${base}v1/meldingen?${filter.query}&limit=$limit"))
    /** GET /v1/afkortingen as it came (kept on the device). */
    suspend fun afkortingenRaw(): String = getText("${base}v1/afkortingen")
    /** Figures of the last [dagen] days, optionally of one place or unit. */
    suspend fun statistiek(dagen: Int = 28, filter: MeldingFilter? = null): Statistiek =
        AppJson.decodeFromString(getText("${base}v1/statistiek?dagen=$dagen" + (filter?.let { "&" + it.query } ?: "")))
    // 2.1.1 Databronnen (contract deel 5): statistics in one format, regions and official messages.

    /** GET /v1/statistics/sources: a list, or {"bronnen": […]}; throws when the server does not know it. */
    suspend fun statBronnen(): List<StatSource> {
        val el = AppJson.parseToJsonElement(getText("${base}v1/statistics/sources"))
        val lijst = (el as? JsonArray) ?: (el as? JsonObject)?.let { o -> (o["bronnen"] ?: o["sources"] ?: o["items"]) as? JsonArray } ?: JsonArray(emptyList())
        return lijst.mapNotNull { runCatching { AppJson.decodeFromJsonElement<StatSource>(it) }.getOrNull() }
    }
    /** One StatBlock; a plain list (locations) becomes a block with only items. */
    suspend fun statBlok(pad: String, query: String): StatBlock {
        // A refused area (police: HTTP 403) still answers with a StatBlock that says why.
        val tekst = withContext(Dispatchers.IO) {
            client.newCall(Request.Builder().url("$base$pad?$query").build()).execute().use { r ->
                val body = r.body?.string() ?: ""
                if (!r.isSuccessful && !(r.code == 403 && body.trimStart().startsWith("{") && "beschikbaar" in body)) throw HttpException(r.code)
                body
            }
        }
        val el = AppJson.parseToJsonElement(tekst)
        return if (el is JsonArray) StatBlock(items = el) else AppJson.decodeFromJsonElement(el)
    }
    /** GET /v1/regions?niveau=&q=&parent= */
    suspend fun regios(niveau: String, q: String?, parent: String?): List<StatRegio> {
        val url = "${base}v1/regions?niveau=${enc(niveau)}" + (q?.takeIf { it.isNotBlank() }?.let { "&q=" + enc(it) } ?: "") + (parent?.let { "&parent=" + enc(it) } ?: "")
        val el = AppJson.parseToJsonElement(getText(url))
        // {"niveau", "parent", "bron", "regios": […]}; only the areas this device may choose.
        val lijst = (el as? JsonArray) ?: (el as? JsonObject)?.let { o -> (o["regios"] ?: o["items"]) as? JsonArray } ?: JsonArray(emptyList())
        return lijst.mapNotNull { runCatching { AppJson.decodeFromJsonElement<StatRegio>(it) }.getOrNull() }
    }
    /**
     * The area of the official messages: the server gives a device without nationwide access its own area (VR06 and
     * national messages). A device with access: all of the Netherlands, one chosen safety region, or (Heel Nederland
     * off) the own region.
     */
    private fun berichtGebied(): String = when {
        !Landelijk.toegang -> ""
        !Landelijk.actief -> "&regio=VR06"
        Landelijk.regios.size == 1 -> "&regio=VR%02d".format(Landelijk.regios.first())
        else -> ""
    }
    /** Official messages (police news, missing persons, wanted) of the area of this device. */
    suspend fun berichten(pad: String): List<Bericht> = berichtLijst(getText("$base$pad?per_pagina=100" + berichtGebied()))
    /** Incidents and messages of the safety regions (the same area rules). */
    suspend fun veiligheidsregioBerichten(): List<Bericht> = berichtLijst(getText("${base}v1/safety-regions/incidents?per_pagina=100" + berichtGebied()))
    /** One message (also from a push); null when it is gone (withdrawn: 404). */
    suspend fun bericht(id: String): Bericht? = runCatching {
        AppJson.decodeFromString<Bericht>(getText("${base}v1/police/news/${padId(id)}"))
    }.getOrNull()?.takeIf { it.tonen }
    /** Messages linked to an incident (by the guid of its first alert). */
    suspend fun incidentBerichten(id: String): List<Bericht> = runCatching { timelineBerichten(getText("${base}v1/incidents/${padId(id)}/timeline")) }.getOrDefault(emptyList())
    /** Ids as the routes expect them ("politie:ab12", "vnog:123"): unchanged when they are safe, else encoded. */
    private fun padId(id: String): String = if (Regex("^[\\w:.-]{6,90}$").matches(id)) id else enc(id)
    private fun berichtLijst(json: String): List<Bericht> {
        val el = AppJson.parseToJsonElement(json)
        val lijst = (el as? JsonArray) ?: (el as? JsonObject)?.let { o -> (o["items"] ?: o["berichten"]) as? JsonArray } ?: JsonArray(emptyList())
        return lijst.mapNotNull { runCatching { AppJson.decodeFromJsonElement<Bericht>(it) }.getOrNull() }
    }

    /** The share image of an alert as PNG bytes (og 1200×630, vierkant 1080×1350, staand 1080×1920). */
    suspend fun afbeelding(guid: String, formaat: String): ByteArray = withContext(Dispatchers.IO) {
        client.newCall(Request.Builder().url("${base}v1/meldingen/${enc(guid)}/afbeelding.png?formaat=${enc(formaat)}").header("Accept", "image/png").build()).execute().use { r ->
            if (!r.isSuccessful) throw HttpException(r.code)
            val b = r.body?.bytes() ?: ByteArray(0)
            if (b.size < 100 || b[0] != 0x89.toByte() || b[1] != 0x50.toByte()) throw HttpException(415)
            b
        }
    }
    /** Every alert of the incident this alert belongs to, oldest first. */
    suspend fun verloop(guid: String): List<Melding> = runCatching { AppJson.decodeFromString<VerloopAntwoord>(getText("${base}v1/meldingen/${enc(guid)}/verloop")).meldingen }.getOrDefault(emptyList())
    /** The lowest build of the app that still works (0 = no minimum). */
    suspend fun appInfo(): AppAntwoord? = runCatching { AppJson.decodeFromString<AppAntwoord>(getText("${base}v1/app")) }.getOrNull()
    suspend fun heliStatus(): HeliStatusAntwoord? = runCatching { AppJson.decodeFromString<HeliStatusAntwoord>(getText("${base}v1/helikopters/status")) }.getOrNull()
    /** "Klopt dit toestel niet?": a note about an aircraft for the makers. True when it arrived. */
    suspend fun meldToestel(id: String, toelichting: String): Boolean =
        runCatching { send("POST", "v1/helikopters/${enc(id)}/melden", mapOf("toelichting" to toelichting, "platform" to "android")) }.isSuccess
    suspend fun post(id: String): PostCijfers? = runCatching { AppJson.decodeFromString<PostCijfers>(getText("${base}v1/posten/${enc(id)}")) }.getOrNull()
    /** All 25 safety regions with their borders (layer "Veiligheidsregio's"). Throws on an error. */
    suspend fun veiligheidsregios(): VeiligheidsregiosAntwoord = AppJson.decodeFromString(getText("${base}v1/veiligheidsregios"))
    suspend fun regio(): List<List<List<Double>>> = runCatching { AppJson.decodeFromString<RegioAntwoord>(getText("${base}v1/veiligheidsregio")).ringen }.getOrDefault(emptyList())
    suspend fun melding(guid: String): Melding? = runCatching { AppJson.decodeFromString<Melding>(getText("${base}v1/meldingen/${enc(guid)}")) }.getOrNull()
    suspend fun addView(guid: String) { runCatching { send("POST", "v1/meldingen/${enc(guid)}/view") } }
    suspend fun routes(guid: String): RoutesAntwoord? = runCatching { AppJson.decodeFromString<RoutesAntwoord>(getText("${base}v1/meldingen/${enc(guid)}/routes")) }.getOrNull()
    /** "Wat betekent deze melding?": the kind of alert in plain words and every abbreviation in it. Throws on an error. */
    suspend fun uitleg(guid: String): MeldingUitleg = AppJson.decodeFromString(getText("${base}v1/meldingen/${enc(guid)}/uitleg"))
    suspend fun weather(guid: String): AlertWeather? = runCatching { AppJson.decodeFromString<AlertWeather>(getText("${base}v1/meldingen/${enc(guid)}/weather")) }.getOrNull()

    /** kind=1: also AMBER Alert and Vermist Kind Alert (2.0.1); vnog=1: also the incidents of VNOG (build 100). */
    suspend fun waarschuwingen(days: Int = 7): List<Waarschuwing> = AppJson.decodeFromString(getGebied("${base}v1/waarschuwingen?days=$days&kind=1&vnog=1", "waarschuwingen"))
    suspend fun waarschuwing(id: String): Waarschuwing? = runCatching { AppJson.decodeFromString<Waarschuwing>(getText("${base}v1/waarschuwingen/${enc(id)}")) }.getOrNull()
    suspend fun waarschuwingWeather(id: String): AlertWeather? = runCatching { AppJson.decodeFromString<AlertWeather>(getText("${base}v1/waarschuwingen/${enc(id)}/weather")) }.getOrNull()

    /** Tab Nieuws. */
    suspend fun nieuws(soort: String? = null, limit: Int = 60): List<NieuwsItem> =
        nieuwsLijst(getGebied("${base}v1/nieuws?limit=$limit" + (soort?.let { "&soort=$it" } ?: ""), "nieuws"))
    /**
     * All news of the last 30 days (the server keeps every kind that long): pages of 100 (its maximum), further with
     * before = the sort time of the oldest item (a liveblog by its last message), until a page is not full.
     */
    suspend fun nieuws30(): List<NieuwsItem> {
        val alles = mutableListOf<NieuwsItem>()
        var before: String? = null
        repeat(10) {
            val pagina = nieuwsLijst(getGebied("${base}v1/nieuws?limit=100" + (before?.let { "&before=" + enc(it) } ?: ""), "nieuws"))
            alles += pagina.filter { n -> alles.none { it.id == n.id } }
            if (pagina.size < 100) return alles
            val oudste = pagina.minOf { it.laatste }
            val volgende = oudste.toString()
            if (volgende == before) return alles
            before = volgende
        }
        return alles
    }
    suspend fun nieuwsItem(id: String): NieuwsItem? = runCatching { AppJson.decodeFromString<NieuwsItem>(getText("${base}v1/nieuws/${enc(id)}")) }.getOrNull()

    suspend fun heliSpoor(id: String, bereik: SpoorBereik): List<HeliSpoorPunt> = runCatching { AppJson.decodeFromString<HeliSpoor>(getText("${base}v1/helikopters/${enc(id)}/spoor?scope=${bereik.key}")).punten }.getOrDefault(emptyList())
    /** The trail with the places of the flight and the flight itself. */
    suspend fun heliSpoorVol(id: String, bereik: SpoorBereik): HeliSpoor = runCatching { AppJson.decodeFromString<HeliSpoor>(getText("${base}v1/helikopters/${enc(id)}/spoor?scope=${bereik.key}")) }.getOrDefault(HeliSpoor())
    suspend fun pand(guid: String): Pand? = runCatching { AppJson.decodeFromString<PandAntwoord>(getText("${base}v1/meldingen/${enc(guid)}/pand")).pand }.getOrNull()
    suspend fun heliVluchten(id: String): List<HeliVlucht> = runCatching { AppJson.decodeFromString<HeliVluchten>(getText("${base}v1/helikopters/${enc(id)}/vluchten")).vluchten }.getOrDefault(emptyList())
    suspend fun status(): AppStatus? = runCatching { AppJson.decodeFromString<AppStatus>(getText("${base}v1/status")) }.getOrNull()
    /** landelijk: all of the Netherlands (layer "Verkeer in heel Nederland"); otherwise the region of A-Alerts. */
    suspend fun verkeer(landelijk: Boolean = false): VerkeerResponse? = runCatching { verkeerLijst(getGebied("${base}v1/verkeer" + if (landelijk) "?landelijk=1" else "", "verkeer")) }.getOrNull()
    /** Motorway picture around a spot (alert detail): hectometre posts, matrix and text signs, jams. r in metres (max 6000). */
    suspend fun verkeerWeg(lat: Double, lon: Double, r: Int = 3000): WegBeeld? =
        runCatching { AppJson.decodeFromString<WegBeeld>(getText("${base}v1/verkeer/weg?lat=${"%.5f".format(java.util.Locale.US, lat)}&lon=${"%.5f".format(java.util.Locale.US, lon)}&r=$r")) }.getOrNull()
    /** The same for the visible part of the big map (only when zoomed in far, bbox at most ~15×15 km). */
    suspend fun verkeerWeg(minLon: Double, minLat: Double, maxLon: Double, maxLat: Double): WegBeeld? =
        runCatching { AppJson.decodeFromString<WegBeeld>(getText("${base}v1/verkeer/weg?bbox=" + listOf(minLon, minLat, maxLon, maxLat).joinToString(",") { "%.5f".format(java.util.Locale.US, it) })) }.getOrNull()
    /** Picture of a text sign (DRIP) as PNG bytes; most signs only have this, no text lines. */
    suspend fun dripPng(url: String): ByteArray? = withContext(Dispatchers.IO) {
        runCatching {
            client.newCall(Request.Builder().url(if (url.startsWith("/")) base + url.removePrefix("/") else url).header("Accept", "image/png").build()).execute().use { r ->
                if (r.isSuccessful) r.body?.bytes() else null
            }
        }.getOrNull()
    }
    /** KNMI warning areas of all of the Netherlands (map layer only, never a push). */
    suspend fun weerLandelijk(): List<WeerCodeGebied>? = runCatching { AppJson.decodeFromString<WeerLandelijk>(getText("${base}v1/weer/landelijk")).items }.getOrNull()
    suspend fun locaties(): List<Locatie> = runCatching { AppJson.decodeFromString<Locaties>(getText("${base}v1/locaties")).let { it.bases + it.ziekenhuizen } }.getOrDefault(emptyList())
    /** Layer "Defensie en overheid": defence, coastguard, Marechaussee and the government aircraft. */
    /** Aircraft: the server already delivers all of the Netherlands (also for access per device), no area needed. */
    suspend fun lucht(): List<Helikopter> = runCatching { AppJson.decodeFromString<LuchtResponse>(getText("${base}v1/lucht")).toestellen }.getOrDefault(emptyList())
    suspend fun helikoptersVol(): HeliResponse = runCatching { AppJson.decodeFromString<HeliResponse>(getText("${base}v1/helikopters")) }.getOrDefault(HeliResponse())
    suspend fun helikopters(): List<Helikopter> = runCatching { AppJson.decodeFromString<HeliResponse>(getText("${base}v1/helikopters")).helikopters }.getOrDefault(emptyList())

    suspend fun content(name: String): ContentPage? = runCatching { AppJson.decodeFromString<ContentPage>(getText("${base}v1/content/$name")) }.getOrNull()
    suspend fun changelog(): List<ChangelogEntry> = runCatching { AppJson.decodeFromString<List<ChangelogEntry>>(getText("${base}v1/changelog")) }.getOrDefault(emptyList())

    /** 2.1.1 layer Posten: stations and bridges in all of the Netherlands; null when the endpoint is not there (yet). */
    suspend fun posten(): PostenAntwoord? = runCatching { AppJson.decodeFromString<PostenAntwoord>(getText("${base}v1/posten")) }.getOrNull()
    /** 2.1.1 layer Natuurbrandrisico: the phase per safety region. */
    suspend fun natuurbrand(): Natuurbrand? = runCatching { AppJson.decodeFromString<Natuurbrand>(getText("${base}v1/natuurbrand")) }.getOrNull()
    /** 2.1.1 layer Bliksem: discharges of the last half hour in cells of about 2 km. */
    suspend fun bliksem(): Bliksem? = runCatching { AppJson.decodeFromString<Bliksem>(getText("${base}v1/bliksem")) }.getOrNull()
    /** 2.1.1 Stookwijzer for a place (query "pc4=…", "plaats=…" or "lat=…&lon=…"); no token needed. */
    suspend fun stookwijzer(query: String): Stookwijzer? = runCatching { AppJson.decodeFromString<Stookwijzer>(getText("${base}v1/stookwijzer?$query")) }.getOrNull()
    /** 2.1.1 Stookwijzer map layer: postcode areas in orange and red. */
    suspend fun stookwijzerKaart(): List<StookVlak>? = runCatching { StookData.parseKaart(getText("${base}v1/stookwijzer/kaart")) }.getOrNull()
    suspend fun radar(): RadarInfo? = runCatching { AppJson.decodeFromString<RadarInfo>(getText("${base}v1/radar")) }.getOrNull()
    /** "Klopt deze melding niet?" – null when sent, otherwise the error text. */
    suspend fun meldingFeedback(guid: String, body: Map<String, Any?>): String? =
        runCatching { send("POST", "v1/meldingen/${enc(guid)}/feedback", body) }.exceptionOrNull()?.message

    suspend fun recordInstall(body: Map<String, Any?>) = send("POST", "v1/installs", body)
    suspend fun registerDevice(body: Map<String, Any?>) = send("POST", "v1/devices", body)
    suspend fun unregisterDevice(token: String) = send("DELETE", "v1/devices/${enc("fcm:$token")}")
    suspend fun testPush(token: String) = send("POST", "v1/devices/${enc("fcm:$token")}/test")

    /** Signs this device off at the old server (once), so only the new server sends pushes. True when gone there. */
    suspend fun unregisterAtOldServer(token: String): Boolean = withContext(Dispatchers.IO) {
        runCatching {
            client.newCall(Request.Builder().url(BuildConfig.OLD_API_BASE + "v1/devices/${enc("fcm:$token")}").delete().build()).execute().use { it.isSuccessful || it.code == 404 }
        }.getOrDefault(false)
    }

    /** Latest APK on the website (for "Er is een nieuwe versie"). */
    suspend fun apkInfo(): ApkInfo? = runCatching { AppJson.decodeFromString<ApkInfo>(getText("${BuildConfig.WEBSITE}/downloads/android.json")) }.getOrNull()
}
