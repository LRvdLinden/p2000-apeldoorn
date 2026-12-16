package nl.lrvdlinden.aalerts.ui

import android.content.Intent
import android.net.Uri
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.outlined.Link
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material.icons.outlined.VerifiedUser
import androidx.compose.material3.*
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import nl.lrvdlinden.aalerts.Fmt
import nl.lrvdlinden.aalerts.ZONE
import nl.lrvdlinden.aalerts.data.*
import nl.lrvdlinden.aalerts.tr
import java.time.Duration
import java.time.Instant
import java.time.format.DateTimeFormatter

private val RED = Color(0xFFDC2626)

/** Images from the web (A-Alerts images and photos from the beheer), kept in memory. */
private object NetImages {
    val cache = object : LruCache<String, ImageBitmap>(24 * 1024 * 1024) {
        override fun sizeOf(key: String, value: ImageBitmap) = value.width * value.height * 4
    }
    suspend fun load(url: String): ImageBitmap? = cache.get(url) ?: withContext(Dispatchers.IO) {
        runCatching {
            (java.net.URL(url).openConnection() as java.net.HttpURLConnection).run {
                connectTimeout = 10_000; readTimeout = 15_000
                inputStream.use { android.graphics.BitmapFactory.decodeStream(it) }?.asImageBitmap()
            }
        }.getOrNull()?.also { cache.put(url, it) }
    }
}

@Composable
fun NetImage(url: String?, fallback: Color, modifier: Modifier = Modifier, contentScale: ContentScale = ContentScale.Crop) {
    val img by produceState(url?.let { NetImages.cache.get(it) }, url) { if (value == null && url != null) value = NetImages.load(url) }
    Box(modifier.background(Brush.linearGradient(listOf(fallback, fallback.copy(alpha = 0.6f))))) {
        img?.let { Image(it, null, Modifier.matchParentSize(), contentScale = contentScale) }
    }
}

fun nieuwsWanneer(i: Instant): String {
    val s = Duration.between(i, Instant.now()).seconds
    return when {
        s < 60 -> tr("zojuist", "just now")
        s < 3600 -> tr("${s / 60} min geleden", "${s / 60} min ago")
        else -> Fmt.dayTime(i).let { if (i.atZone(ZONE).toLocalDate() == java.time.LocalDate.now(ZONE)) tr("vandaag ", "today ") + it else it }
    }
}

fun nieuwsMeta(x: NieuwsItem): String = when (x.soort) {
    "liveblog" -> listOfNotNull(tr("${x.aantal ?: 0} berichten", "${x.aantal ?: 0} messages"), tr("laatste ", "latest ") + nieuwsWanneer(x.laatste),
        if (x.isAfgerond) tr("afgerond", "ended") else null).joinToString(" · ")
    "weer" -> listOfNotNull(nieuwsWanneer(x.atInstant), if (x.isAfgerond) tr("opgeheven", "lifted") else null).joinToString(" · ")
    else -> listOfNotNull(x.plaats, nieuwsWanneer(x.atInstant), x.ookBij).joinToString(" · ")
}

@Composable
fun NieuwsLabel(x: NieuwsItem) {
    Row(Modifier.background(Color.White, RoundedCornerShape(50)).border(1.dp, Color.Black.copy(alpha = 0.08f), RoundedCornerShape(50)).padding(horizontal = 9.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Image(painterResource(x.icon), null, Modifier.size(16.dp))
        Spacer(Modifier.width(6.dp))
        Text(x.label.uppercase(), color = Color.Black, fontSize = 11.sp, fontWeight = FontWeight.Bold, maxLines = 1)
        if (x.isLive) { Spacer(Modifier.width(6.dp)); Box(Modifier.size(7.dp).background(Color.Red, CircleShape)) }
    }
}

/** One card in the timeline under "Nu actief": a news item or traffic (same as iOS ActueelItem). */
sealed class ActueelItem {
    abstract val key: String
    abstract val datum: Instant
    abstract val soort: String
    /** Newest first: a liveblog by its last message, an article by its time. */
    data class N(val x: NieuwsItem) : ActueelItem() { override val key get() = "n:${x.id}"; override val datum: Instant get() = if (x.isLiveblog) x.laatste else x.atInstant; override val soort get() = "nieuws" }
    /** Traffic by its start (without a start: at the bottom). */
    data class V(val v: VerkeerItem) : ActueelItem() { override val key get() = "v:${v.id}"; override val datum: Instant get() = v.startAt ?: Instant.EPOCH; override val soort get() = "verkeer" }
}

/** Tab Actueel (2.1.1): the same rules as iOS (Shared/Actueel.swift). */
object Actueel {
    /** News stays 30 days (the server delivers that; older items are left out). */
    const val NIEUWS_DAGEN = 30L

    /**
     * Active warnings for this user, newest first: the same filter as the pager and the Waarschuwingen list
     * (warning filter, places, Mijn buurt, nationwide per device). AMBER Alert always, for everyone.
     */
    fun nuActief(items: List<Waarschuwing>): List<Waarschuwing> =
        items.filter { it.isActief && (it.bron == "amber" || Settings.matchesList(it)) }.sortedByDescending { it.startAt }

    /** Liveblogs, 112 Nieuws and police news (no separate weather articles: the KNMI warning is under "Nu actief"). */
    fun nieuws(items: List<NieuwsItem>, nu: Instant = Instant.now()): List<NieuwsItem> {
        val grens = nu.minusSeconds(NIEUWS_DAGEN * 86400)
        return items.filter { n -> (n.isLiveblog || n.soort == "politie" || n.soort == "regionaal") && !(if (n.isLiveblog) n.laatste else n.atInstant).isBefore(grens) }
    }

    /**
     * Accidents, closures, jams and breakdowns. No planned roadworks (also no closure for roadworks, nothing that
     * starts later) and no speed cameras. Mijn buurt on: only what lies within the radius; otherwise the region the server gives.
     */
    fun verkeer(items: List<VerkeerItem>, nu: Instant = Instant.now()): List<VerkeerItem> = items.filter { v ->
        v.soort != "werk" &&
            !(v.soort == "afsluiting" && v.titel.lowercase().contains("werkzaamheden")) &&
            v.startAt?.isAfter(nu.plusSeconds(60)) != true &&
            binnenStraal(v)
    }

    /** Same rule as alerts (withinRadius): without Mijn buurt or without a centre everything passes. */
    fun binnenStraal(v: VerkeerItem): Boolean {
        if (!Settings.radiusEnabled) return true
        val c = Settings.radiusCenter ?: return true
        val km = Settings.radiusKm
        if (Geo.distanceKm(c.first, c.second, v.lat, v.lon) <= km) return true
        // A jam or closure along a stretch: any point of the stretch within the radius counts.
        return v.route.any { (la, lo) -> Geo.distanceKm(c.first, c.second, la, lo) <= km }
    }

    /** The timeline under "Nu actief", newest first. */
    fun tijdlijn(nieuws: List<NieuwsItem>, verkeer: List<VerkeerItem>): List<ActueelItem> =
        (nieuws.map { ActueelItem.N(it) } + verkeer.map { ActueelItem.V(it) }).sortedByDescending { it.datum }
}

/**
 * Tab Actueel (2.1.1, was Nieuws; same as iOS): what plays near you now, newest first. Pinned on top under "Nu actief"
 * the active warnings, below the timeline with liveblogs, 112 Nieuws, police news (30 days) and traffic near you
 * (accidents, closures, jams, breakdowns; the same /v1/verkeer data as the map layer).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ActueelScreen(nav: Nav) {
    val scope = rememberCoroutineScope()
    var filter by remember { mutableStateOf<String?>(null) }
    var refreshing by remember { mutableStateOf(false) }
    suspend fun laadAlles(force: Boolean) {
        NieuwsStore.load(force)
        Store.refreshVerkeerBuurt(force)
    }
    LaunchedEffect(Unit) {
        laadAlles(false)
        // Refresh while the tab is open (liveblogs move up with each new message).
        while (true) { delay(120_000); laadAlles(true) }
    }
    val nuActief = Actueel.nuActief(Store.waarschuwingen)
    val nieuws = Actueel.nieuws(NieuwsStore.items)
    val verkeer = Actueel.verkeer(Store.verkeerBuurt?.items.orEmpty())
    val tijdlijn = Actueel.tijdlijn(if (filter == null || filter == "nieuws") nieuws else emptyList(), if (filter == null || filter == "verkeer") verkeer else emptyList())
    val toonActief = (filter == null || filter == "waarschuwingen") && nuActief.isNotEmpty()
    val isLeeg = nuActief.isEmpty() && nieuws.isEmpty() && verkeer.isEmpty()
    // The buttons with something in them ("Alles" is always there).
    val beschikbaar = listOfNotNull("waarschuwingen".takeIf { nuActief.isNotEmpty() }, "nieuws".takeIf { nieuws.isNotEmpty() }, "verkeer".takeIf { verkeer.isNotEmpty() })
    // The chosen button has nothing any more: back to Alles.
    LaunchedEffect(beschikbaar) { if (filter != null && filter !in beschikbaar) filter = null }
    PullToRefreshBox(isRefreshing = refreshing, onRefresh = { scope.launch { refreshing = true; Store.refresh(); laadAlles(true); refreshing = false } }) {
        LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxSize()) {
            item { Text(tr("Actueel", "Latest"), fontSize = 30.sp, fontWeight = FontWeight.Bold) }
            item {
                LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    val knoppen = listOf<Pair<String?, String>>(null to tr("Alles", "All")) + beschikbaar.map { k ->
                        k to when (k) { "waarschuwingen" -> tr("Waarschuwingen", "Warnings"); "nieuws" -> tr("Nieuws", "News"); else -> tr("Verkeer", "Traffic") }
                    }
                    items(knoppen) { (k, t) ->
                        FilterChip(selected = filter == k, onClick = { filter = k }, label = { Text(t) },
                            colors = FilterChipDefaults.filterChipColors(selectedContainerColor = RED, selectedLabelColor = Color.White))
                    }
                }
            }
            when {
                NieuwsStore.loading && NieuwsStore.items.isEmpty() && nuActief.isEmpty() && Store.verkeerBuurt == null ->
                    item { Box(Modifier.fillMaxWidth().padding(top = 60.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() } }
                isLeeg -> item {
                    Column(Modifier.fillMaxWidth().padding(top = 48.dp, bottom = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(Icons.Outlined.VerifiedUser, null, tint = Muted, modifier = Modifier.size(44.dp))
                        Text(tr("Op dit moment speelt er niets in je buurt.", "Nothing is going on near you right now."), fontSize = 16.sp, fontWeight = FontWeight.SemiBold,
                            textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                    }
                }
                else -> {
                    if (toonActief) {
                        item(key = "kop-actief") { ActueelKop(tr("Nu actief", "Active now")) }
                        items(nuActief, key = { "w:${it.id}" }) { w -> ActueelWaarschuwingKaart(w) { nav.waarschuwing(w.id) } }
                    }
                    if (tijdlijn.isNotEmpty()) {
                        if (toonActief) item(key = "kop-tijdlijn") { ActueelKop(tr("Tijdlijn", "Timeline"), Modifier.padding(top = 6.dp)) }
                        items(tijdlijn, key = { it.key }) { item ->
                            when (item) {
                                is ActueelItem.N -> ActueelNieuwsKaart(item.x) { nav.openNieuws(item.x) }
                                is ActueelItem.V -> ActueelVerkeerKaart(item.v) { nav.toonVerkeer(item.v) }
                            }
                        }
                    }
                }
            }
            item {
                Text(tr("Politieberichten: bron politie.nl, afbeeldingen zijn stockfoto's. Regionaal nieuws: 112 Nieuws, met hun eigen foto's. Verkeer: NDW.",
                    "Police news: source politie.nl, images are stock photos. Regional news: 112 Nieuws, with their own photos. Traffic: NDW."),
                    color = Muted, fontSize = 11.sp, textAlign = androidx.compose.ui.text.style.TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(top = 6.dp))
            }
        }
    }
}

@Composable
private fun ActueelKop(tekst: String, modifier: Modifier = Modifier) {
    Text(tekst, fontSize = 18.sp, fontWeight = FontWeight.Bold, modifier = modifier.semantics { heading() })
}

/** The shape of every card in Actueel: kind icon, title, a line with source or place, and the time (as iOS ActueelKaartVorm). */
@Composable
fun ActueelKaartVorm(label: String, labelKleur: Color, titel: String, regel: String?, tijd: String, live: Boolean = false, onClick: () -> Unit, icoon: @Composable () -> Unit) {
    Surface(shape = RoundedCornerShape(18.dp), color = MaterialTheme.colorScheme.surface, modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).clickable(onClick = onClick)) {
        Row(Modifier.padding(12.dp), verticalAlignment = Alignment.Top) {
            Box(Modifier.size(40.dp), contentAlignment = Alignment.Center) { icoon() }
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(label, color = labelKleur, fontSize = 11.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                    if (live) { Spacer(Modifier.width(6.dp)); Box(Modifier.size(7.dp).background(Color.Red, CircleShape)) }
                    Spacer(Modifier.weight(1f).widthIn(min = 4.dp))
                    Text(tijd, color = Muted, fontSize = 12.sp, maxLines = 1)
                }
                Text(titel, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 3, overflow = TextOverflow.Ellipsis, lineHeight = 19.sp)
                if (!regel.isNullOrEmpty()) Text(regel, color = Muted, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

@Composable
fun ActueelWaarschuwingKaart(w: Waarschuwing, onClick: () -> Unit) {
    ActueelKaartVorm(label = w.kop.uppercase(), labelKleur = if (w.bron == "nlalert") Color(0xFFFF9500) else w.color, titel = w.titel,
        regel = listOfNotNull(w.plaats, w.statusLabel).joinToString(" · "), tijd = nieuwsWanneer(w.startAt), live = true, onClick = onClick) {
        WaarschuwingIcon(w, 40.dp)
    }
}

@Composable
fun ActueelNieuwsKaart(x: NieuwsItem, onClick: () -> Unit) {
    val regel = if (x.isLiveblog) listOfNotNull(tr("${x.aantal ?: 0} berichten", "${x.aantal ?: 0} messages"), x.plaats, if (x.isAfgerond) tr("afgerond", "ended") else null).joinToString(" · ")
        else listOfNotNull(x.plaats, x.ookBij).joinToString(" · ")
    ActueelKaartVorm(label = (if (x.isLiveblog) tr("Liveblog", "Live blog") + " · " + x.bronNaam else x.bronNaam).uppercase(),
        labelKleur = if (x.bron == "vermistkind") MaterialTheme.colorScheme.primary else x.kleur, titel = x.titel, regel = regel,
        tijd = nieuwsWanneer(if (x.isLiveblog) x.laatste else x.atInstant), live = x.isLive, onClick = onClick) {
        Image(painterResource(x.icon), null, Modifier.size(40.dp))
    }
}

@Composable
fun ActueelVerkeerKaart(v: VerkeerItem, onClick: () -> Unit) {
    ActueelKaartVorm(label = (tr("Verkeer", "Traffic") + " · " + v.soortLabel).uppercase(), labelKleur = v.kleur, titel = v.titelLokaal,
        regel = listOfNotNull(v.kop ?: v.weg, v.plaats, v.fileTekst).filter { it.isNotEmpty() }.joinToString(" · "),
        tijd = v.startAt?.let { nieuwsWanneer(it) } ?: "", onClick = onClick) {
        Image(painterResource(v.icon), null, Modifier.size(30.dp, if (v.isMarker) 37.dp else 30.dp))
    }
}

@Composable
fun NieuwsHero(x: NieuwsItem, onClick: () -> Unit) {
    Box(Modifier.fillMaxWidth().height(230.dp).clip(RoundedCornerShape(22.dp)).clickable(onClick = onClick)) {
        NetImage(x.afbeelding, x.kleur, Modifier.matchParentSize())
        Box(Modifier.matchParentSize().background(Brush.verticalGradient(0.4f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.85f))))
        Column(Modifier.align(Alignment.BottomStart).padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            NieuwsLabel(x)
            Text(x.titel, color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold, maxLines = 3, overflow = TextOverflow.Ellipsis, lineHeight = 24.sp)
            Text(nieuwsMeta(x), color = Color.White.copy(alpha = 0.85f), fontSize = 12.sp)
        }
    }
}

@Composable
fun NieuwsRij(x: NieuwsItem, onClick: () -> Unit) {
    Surface(shape = RoundedCornerShape(18.dp), color = MaterialTheme.colorScheme.surface, modifier = Modifier.fillMaxWidth().clickable(onClick = onClick)) {
        Row(Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
            NetImage(x.afbeelding, x.kleur, Modifier.size(128.dp, 72.dp).clip(RoundedCornerShape(12.dp)))
            Spacer(Modifier.width(12.dp))
            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(x.label, color = if (x.bron == "vermistkind") MaterialTheme.colorScheme.primary else x.kleur, fontSize = 11.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                Text(x.titel, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 3, overflow = TextOverflow.Ellipsis, lineHeight = 19.sp)
                if ((x.soort == "regionaal" || x.soort == "politie") && !x.intro.isNullOrBlank())
                    Text(x.intro, color = Muted, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis, lineHeight = 17.sp)
                Text(nieuwsMeta(x), color = Muted, fontSize = 12.sp)
            }
        }
    }
}

private val DATUM = DateTimeFormatter.ofPattern("dd/MM/yyyy · HH:mm")

@Composable
fun NieuwsDetail(id: String, nav: Nav) {
    val ctx = LocalContext.current
    var x by remember(id) { mutableStateOf<NieuwsItem?>(null) }
    var klaar by remember(id) { mutableStateOf(false) }
    LaunchedEffect(id) {
        x = Api.nieuwsItem(id); klaar = true
        // A running liveblog refreshes by itself.
        while (x?.isLive == true) { delay(45_000); Api.nieuwsItem(id)?.let { x = it } }
    }
    x?.bronnen?.takeIf { it.isNotEmpty() }?.let { NieuwsWebScreen(it, nav); return }
    Scaffold(containerColor = MaterialTheme.colorScheme.background, topBar = {
        BackBar(if (x?.soort == "liveblog") tr("Liveblog", "Live blog") else tr("Nieuws", "News"), nav) {
            x?.link?.let { link ->
                IconButton(onClick = {
                    ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "${x?.titel}\n$link"), tr("Delen", "Share")))
                }) { Icon(Icons.Outlined.Share, tr("Delen", "Share")) }
            }
        }
    }) { pad ->
        val d = x
        if (d == null) {
            Box(Modifier.padding(pad).fillMaxSize(), contentAlignment = Alignment.Center) {
                if (klaar) EmptyState(tr("Bericht niet gevonden", "Item not found"), "") else CircularProgressIndicator()
            }
            return@Scaffold
        }
        LazyColumn(Modifier.padding(pad).fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            val weer = d.weer
            if (weer != null) {
                // Weather: like the warning on knmi.nl.
                item { WeerKaart(weer) }
                item { WeerTekst(weer) }
                item { Text(Fmt.day(d.atInstant) + " " + Fmt.time(d.atInstant), color = Muted, fontSize = 13.sp) }
            } else item {
                // The image in full (16:9, never cropped), the label, title and time below it (same as iOS and the website).
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    NetImage(d.afbeelding, d.kleur, Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(22.dp)))
                    Spacer(Modifier.height(4.dp))
                    NieuwsLabel(d)
                    Text(d.titel, fontSize = 22.sp, fontWeight = FontWeight.Bold, lineHeight = 27.sp)
                    Text(if (d.soort == "liveblog") listOf(tr("Gestart ", "Started ") + Fmt.dayTime(parseInstant(d.start) ?: d.atInstant), if (d.isAfgerond) tr("afgerond", "ended") else tr("loopt nog", "ongoing")).joinToString(" · ")
                        else listOfNotNull(Fmt.day(d.atInstant) + " " + Fmt.time(d.atInstant), d.plaats).joinToString(" · "),
                        color = Muted, fontSize = 13.sp)
                }
            }
            if (weer == null && !d.intro.isNullOrBlank() && d.soort != "liveblog") item { Text(d.intro, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, lineHeight = 24.sp) }
            items(if (weer == null) d.alineas.orEmpty() else emptyList()) { a ->
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (!a.titel.isNullOrBlank()) Text(a.titel, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                    Text(a.tekst, fontSize = 16.sp, lineHeight = 23.sp)
                }
            }
            if (d.soort == "regionaal" && d.bronUrl != null) item {
                Button(onClick = { runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(d.bronUrl))) } }, colors = ButtonDefaults.buttonColors(containerColor = RED), modifier = Modifier.fillMaxWidth()) {
                    Icon(Icons.AutoMirrored.Filled.OpenInNew, null); Spacer(Modifier.width(8.dp))
                    Text(tr("Lees verder op ", "Read more on ") + (Uri.parse(d.bronUrl).host?.removePrefix("www.") ?: d.bronNaam), color = Color.White, fontWeight = FontWeight.Bold)
                }
            }
            if (d.waarschuwing != null && d.soort != "politie" && d.soort != "regionaal") item {
                Button(onClick = { nav.waarschuwing(d.waarschuwing) }, colors = ButtonDefaults.buttonColors(containerColor = d.kleur), modifier = Modifier.fillMaxWidth()) {
                    Icon(Icons.Outlined.WarningAmber, null); Spacer(Modifier.width(8.dp))
                    Text(if (d.soort == "weer") tr("Bekijk de weerwaarschuwing", "View the weather warning") else tr("Bekijk de melding", "View the alert"), color = Color.White)
                }
            }
            val tl = d.tijdlijn.orEmpty()
            if (tl.isNotEmpty()) item {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(tr("Tijdlijn", "Timeline"), fontSize = 18.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                    Text(tr("nieuwste boven", "newest on top"), color = Muted, fontSize = 12.sp)
                }
            }
            items(tl) { b ->
                val kleur = if (b.isEigen) RED else d.kleur
                Row {
                    Box(Modifier.padding(top = 6.dp).size(14.dp).background(kleur, CircleShape))
                    Spacer(Modifier.width(12.dp))
                    Surface(shape = RoundedCornerShape(14.dp), color = MaterialTheme.colorScheme.surface, modifier = Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(DATUM.format(b.atInstant.atZone(ZONE)), color = Muted, fontSize = 12.sp)
                                Spacer(Modifier.width(6.dp))
                                Text(if (b.isEigen) "A-Alerts" else if (b.door == "burgernet") "Burgernet" else if (b.door == "amber" || b.door == "vermistkind") tr("Politie", "Police") else if (b.door == "vnog") "VNOG" else d.bronNaam,
                                    color = if (b.isEigen || d.bron != "vermistkind") kleur else MaterialTheme.colorScheme.primary, fontSize = 11.sp, fontWeight = FontWeight.Bold,
                                    modifier = Modifier.background(kleur.copy(alpha = 0.12f), RoundedCornerShape(50)).padding(horizontal = 7.dp, vertical = 2.dp))
                            }
                            if (!b.titel.isNullOrBlank()) Text(b.titel, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                            if (b.tekst.isNotBlank()) Text(b.tekst, fontSize = 15.sp, lineHeight = 21.sp)
                            b.foto?.let { NetImage(it, Color.Gray, Modifier.fillMaxWidth().heightIn(max = 280.dp).aspectRatio(4f / 3f).clip(RoundedCornerShape(12.dp)), ContentScale.Fit) }
                            b.url?.let { u ->
                                Row(Modifier.clickable { runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u))) } }, verticalAlignment = Alignment.CenterVertically) {
                                    Icon(Icons.Outlined.Link, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(16.dp)); Spacer(Modifier.width(6.dp))
                                    Text(Uri.parse(u).host ?: u, color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                                }
                            }
                        }
                    }
                }
            }
            item {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(when (d.soort) {
                        "politie" -> d.fotoBron?.let { tr("Bron: politie.nl. Foto: $it.", "Source: politie.nl. Photo: $it.") } ?: tr("Bron: politie.nl. De afbeelding is een stockfoto.", "Source: politie.nl. The image is a stock photo.")
                        "weer" -> tr("Bron: KNMI.", "Source: KNMI.")
                        "regionaal" -> if (d.bron == "gld") tr("Bron: Omroep Gelderland (gld.nl). Foto: Omroep Gelderland.", "Source: Omroep Gelderland (gld.nl). Photo: Omroep Gelderland.") else if (d.bron == "stentor") tr("Bron: De Stentor (destentor.nl). Foto: De Stentor.", "Source: De Stentor (destentor.nl). Photo: De Stentor.") else d.fotoBron?.let { tr("Bron: 112 Nieuws Nederland (112nieuws.net), met toestemming. Foto: $it.", "Source: 112 Nieuws Nederland (112nieuws.net), with permission. Photo: $it.") } ?: tr("Bron: 112 Nieuws Nederland (112nieuws.net), met toestemming. De foto is een stockfoto.", "Source: 112 Nieuws Nederland (112nieuws.net), with permission. The photo is a stock photo.")
                        else -> if (d.bron == "vnog") tr("Bron: Veiligheidsregio Noord- en Oost-Gelderland (vnog.nl). Berichten met het label A-Alerts zijn aangevuld door A-Alerts.", "Source: Veiligheidsregio Noord- en Oost-Gelderland (vnog.nl). Messages labelled A-Alerts were added by A-Alerts.")
                            else if (d.bron == "nlalert") tr("Bron: NL-Alert (Rijksoverheid). Berichten met het label A-Alerts zijn aangevuld door A-Alerts.", "Source: NL-Alert (Dutch government). Messages labelled A-Alerts were added by A-Alerts.")
                            else if (d.bron == "burgernet") tr("Bron: Burgernet. Berichten met het label A-Alerts zijn aangevuld door A-Alerts.", "Source: Burgernet. Messages labelled A-Alerts were added by A-Alerts.")
                            else tr("Bron: Politie, via Burgernet. Berichten met het label A-Alerts zijn aangevuld door A-Alerts.", "Source: Police, via Burgernet. Messages labelled A-Alerts were added by A-Alerts.")
                    }, color = Muted, fontSize = 12.sp)
                    d.bronUrl?.takeIf { d.soort != "regionaal" }?.let { u ->
                        TextButton(onClick = { runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u))) } }, contentPadding = PaddingValues(0.dp)) {
                            Icon(Icons.AutoMirrored.Filled.OpenInNew, null); Spacer(Modifier.width(6.dp))
                            Text(if (d.soort == "politie") tr("Lees op politie.nl", "Read on politie.nl") else tr("Bekijk de bron", "View the source"))
                        }
                    }
                }
            }
        }
    }
}
