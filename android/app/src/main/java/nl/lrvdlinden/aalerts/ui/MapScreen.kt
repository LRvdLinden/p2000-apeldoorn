package nl.lrvdlinden.aalerts.ui

import nl.lrvdlinden.aalerts.data.Dienst

import androidx.compose.ui.graphics.Color

import androidx.compose.ui.semantics.semantics

import androidx.compose.ui.semantics.contentDescription

import androidx.compose.ui.draw.alpha

import androidx.compose.ui.graphics.compositeOver

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.clickable
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.Layers
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import nl.lrvdlinden.aalerts.Fmt
import nl.lrvdlinden.aalerts.R
import kotlinx.coroutines.launch
import nl.lrvdlinden.aalerts.data.*
import nl.lrvdlinden.aalerts.tr

/** Map layers (same as the app, the website and Apple TV). */
/** Figures of one station: call-outs (an incident counts once), per hour and per day, vehicles and capcodes. */
@Composable
private fun PostCijfersBlok(id: String) {
    var c by remember(id) { mutableStateOf<PostCijfers?>(null) }
    var klaar by remember(id) { mutableStateOf(false) }
    LaunchedEffect(id) { c = Api.post(id); klaar = true }
    val p = c
    when {
        p == null && !klaar -> LinearProgressIndicator(Modifier.fillMaxWidth())
        p == null -> Text(tr("De cijfers van deze post zijn nu niet op te halen.", "The figures of this station cannot be loaded right now."), color = Muted, fontSize = 12.sp)
        p.inzetten == 0 -> Text(tr("Van deze post zijn nog geen inzetten geteld. We tellen sinds november 2026.", "No call-outs counted for this station yet. We count since November 2026."), color = Muted, fontSize = 12.sp)
        else -> {
            Text("${p.inzetten} " + (if (p.inzetten == 1) tr("inzet", "call-out") else tr("inzetten", "call-outs")) + (parseInstant(p.sinds)?.let { " · " + tr("sinds ", "since ") + Fmt.shortDay(it) } ?: ""), fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
            @Composable fun balken(titel: String, rij: List<Int>, labels: List<String>) {
                val hoogste = (rij.maxOrNull() ?: 1).coerceAtLeast(1)
                Text(titel, color = Muted, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                Row(Modifier.fillMaxWidth().height(56.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    rij.forEachIndexed { i, n ->
                        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Bottom) {
                            Box(Modifier.fillMaxWidth().height((2 + 40 * n / hoogste).dp).background(androidx.compose.ui.graphics.Color(0xFFDC2626), RoundedCornerShape(2.dp)))
                            Text(labels.getOrElse(i) { "" }, fontSize = 9.sp, color = Muted, maxLines = 1)
                        }
                    }
                }
            }
            balken(tr("Per uur van de dag", "Per hour of the day"), p.perUur, List(24) { if (it % 6 == 0) "$it" else "" })
            balken(tr("Per dag van de week", "Per day of the week"), p.perDag, listOf(tr("ma", "Mo"), tr("di", "Tu"), tr("wo", "We"), tr("do", "Th"), tr("vr", "Fr"), tr("za", "Sa"), tr("zo", "Su")))
            if (p.voertuigen.isNotEmpty()) {
                Text(tr("Voertuigen (${p.voertuigen.size})", "Vehicles (${p.voertuigen.size})"), color = Muted, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                p.voertuigen.take(6).forEach { Text("${it.nr ?: ""}  ${it.label ?: ""}", fontSize = 12.sp, maxLines = 1) }
            }
            if (p.capcodes.isNotEmpty()) {
                Text(tr("Capcodes (${p.capcodes.size})", "Capcodes (${p.capcodes.size})"), color = Muted, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                p.capcodes.take(6).forEach { Text("${it.code ?: ""}  ${it.naam ?: ""}", fontSize = 12.sp, maxLines = 1) }
            }
            Text(tr("Een herhaling of opschaling van hetzelfde incident telt als één inzet.", "A repeat or scale-up of the same incident counts as one call-out."), color = Muted, fontSize = 11.sp)
        }
    }
}

enum class KaartLaag(val key: String) {
    MELDINGEN("meldingen"), WAARSCHUWINGEN("waarschuwingen"), KNMI("knmi"), HELIKOPTERS("helikopters"), KAZERNES("kazernes"), ZIEKENHUIZEN("ziekenhuizen"), VERKEER("verkeer"), FLITSERS("flitsers"), WERKGEBIED("werkgebied"), BUIENRADAR("buienradar"), REGIO("regio"), KNMI_NL("knmiNL"), VERKEER_NL("verkeerNL"), VEILIGHEIDSREGIOS("veiligheidsregios"),
    /** 2.1.1: new layers (hidden while the server has no data for them). */
    NATUURBRAND("natuurbrand"), BLIKSEM("bliksem"), STOOKWIJZER("stookwijzer");
    val label get() = when (this) {
        MELDINGEN -> tr("Meldingen", "Alerts"); WAARSCHUWINGEN -> "NL-Alert & Burgernet"; KNMI -> tr("KNMI-weer", "KNMI weather")
        HELIKOPTERS -> tr("Luchtvaart (live)", "Aviation (live)"); KAZERNES -> tr("Kazernes en posten (brandweer, ambulance, politie)", "Stations (fire, ambulance, police)")
        ZIEKENHUIZEN -> tr("Ziekenhuizen en vliegbases", "Hospitals and air bases"); WERKGEBIED -> tr("Gemeentegrens", "Municipal border")
        BUIENRADAR -> tr("Buienradar (KNMI)", "Rain radar (KNMI)")
        REGIO -> tr("Grens veiligheidsregio", "Border of the safety region")
        VEILIGHEIDSREGIOS -> tr("Veiligheidsregio's", "Safety regions")
        VERKEER -> tr("Verkeer", "Traffic"); FLITSERS -> tr("Flitsers (vast)", "Speed cameras (fixed)")
        KNMI_NL -> tr("Weercodes in heel Nederland", "Weather codes in all of the Netherlands"); VERKEER_NL -> tr("Verkeer in heel Nederland", "Traffic in all of the Netherlands")
        NATUURBRAND -> tr("Natuurbrandrisico", "Wildfire risk"); BLIKSEM -> tr("Bliksem", "Lightning"); STOOKWIJZER -> tr("Stookwijzer", "Wood burning advice")
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MapScreen(nav: Nav) {
    val lagen = Settings.kaartLagen
    var selected by remember { mutableStateOf<String?>(nav.kaartFocus?.let { it }) }
    var showLayers by remember { mutableStateOf(false) }
    var showOpties by remember { mutableStateOf(false) }
    var showFilter by remember { mutableStateOf(false) }
    var showLegenda by remember { mutableStateOf(false) }
    val besturing = remember { KaartBesturing() }
    val periode = Settings.kaartPeriode
    val focus = nav.kaartFocus
    // Filter chips on the map: hidden disciplines and sources (dienst keys, "burgernet", "nlalert").
    var verborgen by remember { mutableStateOf(setOf<String>()) }
    // Tapping a Lifeliner/Zulu chip with more than one: show all of them.
    var heliFit by remember { mutableStateOf<MapCamera?>(null) }

    // Traffic and speed cameras: every minute while one of the two layers is on.
    val verkeerAan = KaartLaag.VERKEER.key in lagen || KaartLaag.FLITSERS.key in lagen
    val verkeerNL = KaartLaag.VERKEER.key in lagen && KaartLaag.VERKEER_NL.key in lagen
    LaunchedEffect(verkeerAan, verkeerNL, nl.lrvdlinden.aalerts.data.Landelijk.sleutel) {
        while (verkeerAan) { Store.refreshVerkeer(verkeerNL); delay(60_000) }
    }
    // Motorway picture (hectometre posts, matrix and text signs, jams): only when zoomed in far (zoom 13.5+, at most
    // about 15×15 km), with the traffic layer on; every 60 s and after every move of the map.
    var kijkvak by remember { mutableStateOf<List<Double>?>(null) }
    var wegBeeld by remember { mutableStateOf<WegBeeld?>(null) }
    var wegKeuze by remember { mutableStateOf<WegKeuze?>(null) }
    val wegVak = kijkvak?.takeIf { v ->
        KaartLaag.VERKEER.key in lagen && v[0] >= 13.5 &&
            Geo.distanceKm(v[2], v[1], v[2], v[3]) <= 16 && Geo.distanceKm(v[2], v[1], v[4], v[1]) <= 16
    }
    LaunchedEffect(wegVak) {
        val v = wegVak ?: run { wegBeeld = null; wegKeuze = null; return@LaunchedEffect }
        delay(400)
        while (true) {
            Api.verkeerWeg(v[1], v[2], v[3], v[4])?.let { laadDripPlaatjes(it); wegBeeld = it.takeIf { b -> !b.isLeeg } }
            delay(60_000)
        }
    }
    // KNMI codes in all of the Netherlands: every 5 minutes while that layer is on.
    val weerNLAan = KaartLaag.KNMI.key in lagen && KaartLaag.KNMI_NL.key in lagen
    LaunchedEffect(weerNLAan) {
        while (weerNLAan) { Store.refreshWeerNL(); delay(300_000) }
    }
    // Defence and government aircraft: only loaded while that layer is on.
    // The foreign trauma helicopters come with /v1/helikopters, like Lifeliner and Zulu.
    val defensieAan = KaartLaag.HELIKOPTERS.key in Settings.kaartLagen && Settings.luchtSoorten.any { it != "trauma" && it != "politie" && it != "buitenland" }
    LaunchedEffect(defensieAan, nl.lrvdlinden.aalerts.data.Landelijk.sleutel) {
        while (true) { Store.refreshLucht(defensieAan); if (!defensieAan) break; delay(10_000) }
    }
    // Layer Luchtvaart: only the kinds chosen under Kaartlagen; the route trail and flights work for all of them.
    val heliLijst = Store.helikopters.filter { it.soort in Settings.luchtSoorten }
    val luchtLijst = Store.lucht.filter { it.keuzeSoort in Settings.luchtSoorten }
    val vliegend = heliLijst + luchtLijst
    // Always loaded: the Lifeliner and Zulu chips show even when the helicopter layer is off.
    // The border of the safety region is asked once, when its layer is switched on.
    val regiosAan = KaartLaag.VEILIGHEIDSREGIOS.key in Settings.kaartLagen
    LaunchedEffect(regiosAan) { if (regiosAan) Store.laadVeiligheidsregios() }
    LaunchedEffect(Unit) {
        while (true) { Store.refreshHelikopters(); delay(10_000) }
    }
    // Smooth movement: between updates the helicopters fly on along speed and heading (like AirAssist/iOS).
    var nu by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(KaartLaag.HELIKOPTERS.key in lagen) {
        while (KaartLaag.HELIKOPTERS.key in Settings.kaartLagen) { delay(if (Settings.prestatieModus) 10_000 else 1_000); nu = System.currentTimeMillis() }
    }
    // Route of the last 30 minutes for every helicopter in the air (at most 6), refreshed every 30 s.
    var sporen by remember { mutableStateOf<Map<String, List<HeliSpoorPunt>>>(emptyMap()) }
    LaunchedEffect(KaartLaag.HELIKOPTERS.key in lagen) {
        while (KaartLaag.HELIKOPTERS.key in Settings.kaartLagen) {
            val lucht = (Store.helikopters + Store.lucht).filter { !it.opGrond && it.keuzeSoort in Settings.luchtSoorten }.take(6)
            sporen = lucht.associate { it.id to Api.heliSpoor(it.id, SpoorBereik.KORT) }
            delay(30_000)
        }
    }
    // Selected helicopter: its route in the chosen range and its recent flights.
    val selHeli = selected?.takeIf { it.startsWith("h:") }?.removePrefix("h:")
    var bereik by remember { mutableStateOf(SpoorBereik.entries.firstOrNull { it.key == Settings.spoorStandaard } ?: SpoorBereik.VLUCHT) }
    // Rain radar (KNMI) tiles, refreshed every 5 minutes; null when off or not available.
    var radar by remember { mutableStateOf<RadarInfo?>(null) }
    LaunchedEffect(KaartLaag.BUIENRADAR.key in lagen) {
        radar = null
        while (KaartLaag.BUIENRADAR.key in Settings.kaartLagen) { radar = Api.radar(); delay(60_000) }
    }
    // Time bar of Neerslagradar: a frame of the past hour or the forecast (null = the newest picture), and playing.
    var radarFrame by remember { mutableStateOf<Int?>(null) }
    var radarSpeelt by remember { mutableStateOf(false) }
    // The time bar follows the radar frames; with only Bliksem on, the last half hour in steps of 5 minutes.
    val radarFrames = run {
        val r = if (KaartLaag.BUIENRADAR.key in lagen) radar?.frames.orEmpty().filter { !it.tiles.isNullOrBlank() } else emptyList()
        if (r.isNotEmpty()) r
        else if (KaartLaag.BLIKSEM.key in lagen) parseInstant(KaartData.bliksem?.tot)?.let { tot -> (6 downTo 0).map { RadarFrame(at = tot.minusSeconds(it * 300L).toString()) } } ?: emptyList()
        else emptyList()
    }
    val tijdbalkMoment = radarFrame?.let { radarFrames.getOrNull(it)?.atInstant }
    LaunchedEffect(radarSpeelt, radarFrames.size) {
        while (radarSpeelt && radarFrames.isNotEmpty()) {
            delay(700)
            radarFrame = ((radarFrame ?: -1) + 1).let { if (it >= radarFrames.size) 0 else it }
        }
    }
    // 2.1.1 Posten (stations and bridges, all of the Netherlands), Natuurbrandrisico (hourly) and Bliksem (every 5 minutes).
    val postenAan = Settings.postSoorten.isNotEmpty()
    LaunchedEffect(postenAan) { while (postenAan) { KaartData.laadPosten(); delay(300_000) } }
    LaunchedEffect(Unit) { KaartData.laadNatuurbrand(); KaartData.laadBliksem() }
    val natuurbrandAan = KaartLaag.NATUURBRAND.key in lagen && KaartData.natuurbrand != null
    LaunchedEffect(natuurbrandAan) { if (natuurbrandAan) Store.laadVeiligheidsregios(); while (natuurbrandAan) { delay(3_600_000); KaartData.laadNatuurbrand() } }
    // Stookwijzer: the postcode areas in orange and red, every 30 minutes while the layer is on.
    val stookAan = KaartLaag.STOOKWIJZER.key in lagen
    LaunchedEffect(stookAan) { while (stookAan) { StookData.laadVlakken(); StookData.laadHier(); delay(1_800_000) } }
    val bliksemAan = KaartLaag.BLIKSEM.key in lagen && KaartData.bliksem != null
    LaunchedEffect(bliksemAan) { while (bliksemAan) { delay(300_000); KaartData.laadBliksem() } }
    // Long press on the map: make a helicopter zone or plan a route there.
    var langGedrukt by remember { mutableStateOf<Pair<Double, Double>?>(null) }
    val ctx = androidx.compose.ui.platform.LocalContext.current
    var selSpoor by remember { mutableStateOf<List<HeliSpoorPunt>>(emptyList()) }
    var selVluchten by remember { mutableStateOf<List<HeliVlucht>?>(null) }
    // The flight as a list of places (newest first) and the flight itself ("25 min in de lucht").
    var selPlaatsen by remember { mutableStateOf<List<SpoorPlaats>>(emptyList()) }
    var selVlucht by remember { mutableStateOf<HeliVlucht?>(null) }
    LaunchedEffect(selHeli, bereik) {
        selSpoor = emptyList(); selPlaatsen = emptyList(); selVlucht = null
        val id = selHeli ?: return@LaunchedEffect
        while (true) { val s = Api.heliSpoorVol(id, bereik); selSpoor = s.punten; selPlaatsen = s.plaatsen; selVlucht = s.vlucht; delay(20_000) }
    }
    LaunchedEffect(selHeli) { selVluchten = null; selHeli?.let { selVluchten = Api.heliVluchten(it) } }
    LaunchedEffect(Unit) { Store.loadLocaties() }

    // Playback of the selected trail: position 0..1 (null = live), playing, speed (flight seconds per second).
    var afspeel by remember(selHeli, bereik) { mutableStateOf<Float?>(null) }
    var speelt by remember(selHeli, bereik) { mutableStateOf(false) }
    var snelheid by remember { mutableIntStateOf(60) }
    val tijden = remember(selSpoor) { selSpoor.map { parseInstant(it.t)?.toEpochMilli() ?: 0L } }
    val duur = if (tijden.size >= 2) (tijden.last() - tijden.first()).coerceAtLeast(1) else 0L
    LaunchedEffect(speelt, snelheid, duur) {
        while (speelt && duur > 0) {
            delay(100)
            val v = ((afspeel ?: 0f) + 100f * snelheid / duur).coerceAtMost(1f)
            afspeel = v
            if (v >= 1f) speelt = false
        }
    }
    val afspeelMoment = afspeel?.takeIf { duur > 0 }?.let { tijden.first() + (duur * it).toLong() }
    val afspeelPunt: Pair<Double, Double>? = afspeelMoment?.let { t ->
        val i = tijden.indexOfFirst { it >= t }
        when {
            i < 0 -> selSpoor.last().let { it.lat to it.lon }
            i == 0 -> selSpoor[0].let { it.lat to it.lon }
            else -> {
                val a = selSpoor[i - 1]; val b = selSpoor[i]
                val span = (tijden[i] - tijden[i - 1]).toDouble()
                val f = if (span > 0) (t - tijden[i - 1]) / span else 1.0
                (a.lat + (b.lat - a.lat) * f) to (a.lon + (b.lon - a.lon) * f)
            }
        }
    }

    // Period of "Filter kaart": hours back, or -1 today, -2 yesterday.
    val (cutoff, totMs) = kaartVenster(periode)
    val meldingen = remember(Store.meldingen, periode, Settings.diensten, Settings.plaatsen, Settings.prioriteiten, Settings.radiusEnabled, nl.lrvdlinden.aalerts.data.Landelijk.effectief,
        Settings.kaartDienstenUit, Settings.kaartPrioriteit) {
        Store.meldingen.filter { it.millis >= cutoff && it.millis <= totMs && it.hasCoordinate && it.hasStreet && Settings.matchesList(it) && kaartFilterOk(it) }
    }.filter { it.soort.key !in verborgen }
    // Nationwide (access per device): the same area, regions and Mijn buurt radius as the list.
    val warns = Store.waarschuwingen.filter { (it.startAt.toEpochMilli() >= cutoff || it.isActief) && (!Landelijk.actief || Settings.matchesList(it)) }
    val points = mutableListOf<MapPoint>()
    val areas = mutableListOf<MapArea>()
    if (KaartLaag.WERKGEBIED.key in lagen) areas += MapArea("werkgebied", Werkgebied.gemeenteGebied, 0xFFCF0A1E, 0.03, width = 1.5)
    // All 25 safety regions, each in its own colour: only the border line, no fill and no name.
    if (regiosAan) Store.veiligheidsregios.filter { "${it.nr}" !in Settings.regiosUit }.forEach { r ->
        areas += MapArea("vr:${r.nr}", r.vlakken, r.argb, 0.0, width = 2.0)
    }
    if (weerNLAan) Store.weerNL.forEach { g ->
        areas += MapArea("nl:${g.id}", g.gebied ?: emptyList(), Waarschuwing.codeColor(g.niveau).toArgb().toLong(), if (g.status == "verwacht") 0.08 else 0.16, dashed = g.status == "verwacht", width = 1.5)
    }
    if (KaartLaag.KNMI.key in lagen) warns.filter { it.bron == "knmi" && !it.isBeeindigd }.forEach { areas += MapArea(it.id, it.gebied ?: emptyList(), it.color.toArgb().toLong(), 0.18) }
    val puntWaarschuwingen = mutableListOf<Waarschuwing>()
    if (KaartLaag.WAARSCHUWINGEN.key in lagen) warns.filter { it.bron != "knmi" && it.bron !in verborgen && kaartBronAan(it.bron) }.forEach { w ->
        if (w.bron == "nlalert") areas += MapArea(w.id, w.gebied ?: emptyList(), w.color.toArgb().toLong(), if (w.isBeeindigd) 0.06 else 0.2)
        if (w.hasCoordinate) puntWaarschuwingen += w
    }
    // Posten: stations when zoomed in far enough (zoom 10+), helicopter bases always; our service icon in white on its colour.
    val postZoom = (kijkvak?.get(0) ?: 0.0) >= 10.0
    val postLijst = KaartData.posten
    Settings.postSoorten.forEach { soort ->
        when {
            soort == "helikopter" -> Store.locaties.filter { it.isBasis }.forEach { l ->
                points += MapPoint("l:${l.id}", l.lat, l.lon, PostSoort.icoon("helikopter"), if (selected == "l:${l.id}") 36 else 30, anchorBottom = false)
            }
            !postZoom -> {}
            postLijst != null -> postLijst.filter { it.soort == soort }.forEach { p ->
                points += MapPoint("p:${p.id}", p.lat, p.lon, PostSoort.icoon(soort), if (selected == "p:${p.id}") 30 else 24, anchorBottom = false,
                    tegel = PostSoort.tegelKleur(soort), stip = soort == "bruggen" && p.open == true)
            }
            // Without /v1/posten: the stations of our own region, as before.
            soort in setOf("brandweer", "ambulance", "politie") -> Werkgebied.kazernes.filter { it.dienst.key == soort }.forEach { k ->
                points += MapPoint("k:${k.id}", k.lat, k.lon, PostSoort.icoon(soort), if (selected == "k:${k.id}") 30 else 24, anchorBottom = false, tegel = PostSoort.tegelKleur(soort))
            }
        }
    }
    // Natuurbrandrisico: a phase label per safety region; regions in phase 2 and 3 coloured in.
    if (natuurbrandAan) KaartData.natuurbrand?.regios?.forEach { nb ->
        val r = Store.veiligheidsregios.firstOrNull { it.nr == nb.nr }
        if (r != null && nb.fase >= 2) areas += MapArea("nbv:${nb.nr}", r.vlakken, Natuurbrand.kleurArgb(nb.fase), 0.28, width = 1.5)
        val la = r?.lat ?: r?.vlakken?.flatten()?.map { it[1] }?.average(); val lo = r?.lon ?: r?.vlakken?.flatten()?.map { it[0] }?.average()
        if (la != null && lo != null && !la.isNaN()) points += MapPoint("nb:${nb.nr}", la, lo, 0, 0, anchorBottom = false, badge = tr("Fase ${nb.fase}", "Phase ${nb.fase}"), badgeKleur = Natuurbrand.kleurArgb(nb.fase))
    }
    // Stookwijzer: postcode areas light and transparent in the colour of the code (yellow is not drawn).
    if (stookAan) StookData.vlakken?.filter { it.code != "geel" }?.forEach { v -> areas += MapArea("sw:${v.pc4}", v.rings, Stookwijzer.kleurArgb(v.code), 0.22, width = 0.8) }
    // Bliksem: squares of about 2 by 2 km, red (newest) to yellow (30 minutes earlier).
    if (bliksemAan) KaartData.bliksem?.let { bl ->
        val half = bl.celKm / 2
        val tot = parseInstant(bl.tot)
        // With the time bar on an earlier moment: only what had happened by then.
        bl.cellen.filter { c -> tijdbalkMoment == null || tot == null || !tot.minusSeconds(c.min * 60L).isAfter(tijdbalkMoment) }.sortedByDescending { it.min }.forEachIndexed { i, c ->
            val dLat = half / 111.0; val dLon = half / (111.0 * Math.cos(Math.toRadians(c.lat)))
            areas += MapArea("bl:$i", listOf(listOf(listOf(c.lon - dLon, c.lat - dLat), listOf(c.lon + dLon, c.lat - dLat), listOf(c.lon + dLon, c.lat + dLat), listOf(c.lon - dLon, c.lat + dLat), listOf(c.lon - dLon, c.lat - dLat))),
                Bliksem.kleur(c.min), 0.8, width = 0.0)
        }
    }
    // Several alerts (and NL-Alert, Burgernet, VNOG … within 40 m) on one spot: a ring in the colours of the services
    // with the number; a tap fans them out around the spot with the app's own markers (like the iPhone app).
    val zichtbareMeldingen = if (KaartLaag.MELDINGEN.key in lagen) meldingen else emptyList()
    val adressen = remember(zichtbareMeldingen) { zichtbareMeldingen.groupBy { "%.4f,%.4f".format(java.util.Locale.US, it.lat, it.lon) }.mapValues { (_, l) -> l.sortedByDescending { it.millis } } }
    val bijAdres = mutableMapOf<String, MutableList<Waarschuwing>>()
    val losseWaarschuwingen = mutableListOf<Waarschuwing>()
    puntWaarschuwingen.forEach { w ->
        val k = adressen.entries.firstOrNull { (_, l) -> Geo.distanceKm(l[0].lat!!, l[0].lon!!, w.lat!!, w.lon!!) < 0.04 }?.key
        if (k != null) bijAdres.getOrPut(k) { mutableListOf() } += w else losseWaarschuwingen += w
    }
    losseWaarschuwingen.forEach { w -> points += MapPoint("w:${w.id}", w.lat!!, w.lon!!, rondIcoon(w.bron), if (selected == "w:${w.id}") ROND + 8 else ROND, anchorBottom = false, dim = w.isBeeindigd, spaak = w.color.toArgb().toLong()) }
    // Kaartopties "Meldingen samenvoegen per adres" off: every alert on its own.
    val groepen = if (!Settings.kaartSamenvoegen) emptyMap() else adressen.filter { (k, l) -> l.size + (bijAdres[k]?.size ?: 0) > 1 }
    fun ringVan(k: String): List<Pair<Long, Int>> =
        Dienst.entries.mapNotNull { d -> adressen[k].orEmpty().count { it.soort == d }.takeIf { it > 0 }?.let { d.color.toArgb().toLong() to it } } +
            bijAdres[k].orEmpty().groupBy { it.bron }.toSortedMap().map { (_, ws) -> ws[0].color.toArgb().toLong() to ws.size }
    var openGroep by remember { mutableStateOf<String?>(null) }
    fun rondVan(k: String) = rondIcoon(k)
    val openK = openGroep?.takeIf { it in groepen }
    adressen.filter { it.key !in groepen }.values.flatten().sortedBy { it.millis }.forEach { m -> points += MapPoint(m.guid, m.lat!!, m.lon!!, rondIcoon(m.icoonKey), if (m.guid == selected) ROND + 10 else ROND, anchorBottom = false, dim = m.guid in Settings.gelezen && m.guid != selected, spaak = m.soort.color.toArgb().toLong()) }
    groepen.filter { it.key != openK }.forEach { (k, l) ->
        points += MapPoint("a:$k", l[0].lat!!, l[0].lon!!, 0, 42, anchorBottom = false, count = l.size + (bijAdres[k]?.size ?: 0), ring = ringVan(k))
    }
    val spider = openK?.let { k -> groepen[k]?.let { l ->
        val items = (l.map { m -> m.millis to MapPoint(m.guid, 0.0, 0.0, rondVan(m.icoonKey), if (m.guid == selected) 40 else 30,
                dim = m.guid in Settings.gelezen && m.guid != selected, spaak = m.soort.color.toArgb().toLong()) } +
            bijAdres[k].orEmpty().map { w -> w.startAt.toEpochMilli() to MapPoint("w:${w.id}", 0.0, 0.0, rondVan(w.bron), if (selected == "w:${w.id}") 40 else 30,
                spaak = w.color.toArgb().toLong()) })
            .sortedByDescending { it.first }.map { it.second }
        Spider(k, l[0].lat!!, l[0].lon!!, items, ringVan(k))
    } }
    val lines = mutableListOf<MapLine>()
    // Mijn buurt (as iOS): the radius as a dashed edge only, without a fill.
    if (Settings.radiusActive) Settings.radiusCenter?.let { c -> lines += MapLine("buurt", circle(c.first, c.second, Settings.radiusKm).map { it[1] to it[0] }, 0xFFCF0A1E, dashed = true, width = 2.5) }
    // Traffic from the NDW: the route as a line (closure dashed), every item as an icon; fixed speed cameras.
    val vk = Store.verkeer
    if (KaartLaag.VERKEER.key in lagen) vk?.items?.filter { v -> (if (v.soort == "obstakel") "pech" else v.soort) !in Settings.wegSoortenUit }?.forEach { v ->
        val r = v.route
        if (r.size >= 2) lines += MapLine("vl:${v.id}", r, v.kleur.toArgb().toLong(), dashed = v.soort == "afsluiting", width = if (v.soort == "file") 6.0 else 4.0)
        // Accident and breakdown: a pin on the spot; closure, jam and roadworks: round on the stretch.
        points += MapPoint("v:${v.id}", v.lat, v.lon, v.icon, if (selected == "v:${v.id}") 36 else 30, anchorBottom = false)
    }
    if (KaartLaag.FLITSERS.key in lagen) vk?.flitsers?.forEach { f ->
        points += MapPoint("f:${f.id}", f.lat, f.lon, R.drawable.weg_flitser, if (selected == "f:${f.id}") 34 else 28, anchorBottom = false)
    }
    if (KaartLaag.ZIEKENHUIZEN.key in lagen) Store.locaties.filter { !it.isBasis }.forEach { l ->
        points += MapPoint("l:${l.id}", l.lat, l.lon, l.icon, if (selected == "l:${l.id}") 30 else 22, anchorBottom = false)
    }
    if (KaartLaag.HELIKOPTERS.key in lagen) vliegend.forEach { h ->
        val (la, lo) = h.geschat(nu)
        points += MapPoint("h:${h.id}", la, lo, h.afbeelding, Settings.heliBreedte, label = (if (h.lifelinerNaam != null) h.lifelinerNaam else h.naam.takeIf { h.id == selHeli }), flip = h.vliegtWest, anchorBottom = false)
        val spoor = if (h.id == selHeli && selSpoor.isNotEmpty()) selSpoor else sporen[h.id].orEmpty()
        val afspelen = h.id == selHeli && afspeelPunt != null
        if (spoor.isNotEmpty()) lines += MapLine("spoor:${h.id}", spoor.lijn() + listOfNotNull((la to lo).takeIf { !afspelen }),
            if (afspelen) (h.kleur and 0x00FFFFFF) or 0x66000000 else h.kleur, dashed = false, width = if (h.id == selHeli) 4.5 else 3.0)
        if (afspelen && afspeelMoment != null) {
            lines += MapLine("afgespeeld:${h.id}", selSpoor.filterIndexed { i, _ -> tijden[i] <= afspeelMoment }.map { it.lat to it.lon } + afspeelPunt!!, h.kleur, dashed = false, width = 6.0)
            points += MapPoint("afspeel:${h.id}", afspeelPunt.first, afspeelPunt.second, h.afbeelding, 54, flip = h.vliegtWest, anchorBottom = false)
        }
        // Probable destination: thin dashed line to the hospital or base.
        h.voorspelling?.takeIf { selHeli == null || selHeli == h.id }?.let { v -> lines += MapLine("dest:${h.id}", listOf(la to lo, v.lat to v.lon), h.kleur, dashed = true, width = 2.0) }
    }

    val focusMelding = focus?.let { Store.melding(it) }
    // Following a helicopter: the camera moves along with every new position.
    val focusHeli = focus?.takeIf { it.startsWith("h:") }?.let { f -> (Store.helikopters + Store.lucht).firstOrNull { it.id == f.removePrefix("h:") } }
    LaunchedEffect(focus) {
        if (focus?.startsWith("h:") == true && KaartLaag.HELIKOPTERS.key !in Settings.kaartLagen) Settings.kaartLagen = Settings.kaartLagen + KaartLaag.HELIKOPTERS.key
    }
    val camera = when {
        heliFit != null -> heliFit!!
        focusHeli != null -> MapCamera(focusHeli.lat, focusHeli.lon, 12.5, key = "${focusHeli.id}${focusHeli.gezien}")
        focusMelding?.hasCoordinate == true -> MapCamera(focusMelding.lat!!, focusMelding.lon!!, 15.0, key = focus)
        // Traffic from Actueel: on the spot (the route in view when there is one).
        focus?.startsWith("v:") == true && nav.verkeerFocus?.id == focus.removePrefix("v:") -> nav.verkeerFocus!!.let { v ->
            MapCamera(v.lat, v.lon, 14.0, fit = v.route.takeIf { it.size >= 2 } ?: emptyList(), key = focus) }
        else -> APELDOORN
    }

    Box(Modifier.fillMaxSize()) {
        AMap(Modifier.fillMaxSize(), points = points, areas = areas, lines = lines, camera = camera, spider = spider,
            kaartType = Settings.kaartType, gebouwen3D = Settings.kaartGebouwen3D, besturing = besturing,
            onPointClick = { id ->
                when {
                    id.startsWith("sluit:") -> { openGroep = null; selected = null }
                    id.startsWith("a:") -> { openGroep = id.removePrefix("a:"); selected = null }
                    else -> { selected = id; wegKeuze = null }
                }
            }, onMapClick = { selected = null; wegKeuze = null; heliFit = null; if (nav.kaartFocus?.startsWith("h:") == true || nav.kaartFocus?.startsWith("v:") == true) nav.kaartFocus = null },
            onLongPress = { la, lo -> langGedrukt = la to lo },
            onAreaClick = { id -> if (id.startsWith("sw:")) { selected = id; wegKeuze = null; true } else false },
            weg = wegBeeld?.let { b -> b.copy(matrix = if ("matrix" in Settings.wegBeeldUit) emptyList() else b.matrix, tekstborden = if ("matrix" in Settings.wegBeeldUit) emptyList() else b.tekstborden,
                palen = if ("hectometer" in Settings.wegBeeldUit) emptyList() else b.palen) }, onWegClick = { selected = null; wegKeuze = it },
            onViewport = { z, w, so, e, n -> kijkvak = listOf(z, w, so, e, n) },
            radarTiles = radar?.takeIf { it.beschikbaar && KaartLaag.BUIENRADAR.key in lagen }?.let { r -> radarFrame?.let { radarFrames.getOrNull(it)?.tiles } ?: r.tiles }?.takeIf { it.isNotBlank() })

        // 2.1.1: floating buttons. Top left "Live"; left Lagen (long press: Kaartopties) and Legenda; in the middle the filter
        // pill with the chips below it; right Mijn locatie, 3D/2D and the compass.
        Column(Modifier.fillMaxWidth().statusBarsPadding().padding(top = 6.dp)) {
            val live = Store.error == null && Store.lastUpdated != null
            Surface(shape = RoundedCornerShape(50), color = MaterialTheme.colorScheme.surface, shadowElevation = 2.dp, modifier = Modifier.padding(start = 12.dp)) {
                Row(Modifier.padding(horizontal = 10.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(8.dp).clip(CircleShape).background(if (live) Color(0xFF34C759) else Color.Gray))
                    Spacer(Modifier.width(6.dp)); Text(if (live) "Live" else "Offline", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
            }
            // One row (as iOS): Lagen and Legenda, the filter pill (shortened with "…"), then Mijn locatie and 3D/2D.
            Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                KaartKnop(tr("Kaartlagen", "Map layers"), onLong = { showOpties = true }, onClick = { showLayers = true }) { Icon(Icons.Outlined.Layers, null, tint = Color(0xFFB3261E)) }
                KaartKnop(tr("Legenda", "Legend"), onClick = { showLegenda = !showLegenda }) { Icon(Icons.AutoMirrored.Filled.List, null, tint = Color(0xFFB3261E)) }
                Surface(shape = RoundedCornerShape(23.dp), color = MaterialTheme.colorScheme.surface, shadowElevation = 3.dp, modifier = Modifier.weight(1f, fill = false).height(46.dp).clickable { showFilter = true }) {
                    Row(Modifier.padding(start = 6.dp, end = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.ArrowDropDown, null, tint = Color(0xFFB3261E))
                        Text(kaartFilterTekst(periode), color = Color(0xFFB3261E), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1,
                            overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                    }
                }
                KaartKnop(tr("Mijn locatie", "My location"), onClick = {
                    updateLocation(ctx)
                    if (Settings.currentLat != 0.0) besturing.naar(Settings.currentLat, Settings.currentLon, 14.0)
                }) { Icon(Icons.Filled.Navigation, null, tint = Color(0xFFB3261E), modifier = Modifier.graphicsLayer { rotationZ = 45f }) }
                val drieD = besturing.kanteling > 5
                KaartKnop(if (drieD) "2D" else "3D", onClick = { besturing.kantel(!drieD) }) { Text(if (drieD) "2D" else "3D", color = Color(0xFFB3261E), fontWeight = FontWeight.Bold, fontSize = 15.sp) }
            }
            // Compass only when the map is turned (or tilted): tap = north up.
            if (Math.abs(besturing.richting) > 1 || besturing.kanteling > 5) Box(Modifier.fillMaxWidth().padding(end = 12.dp), contentAlignment = Alignment.CenterEnd) {
                KaartKnop(tr("Noord boven", "North up"), onClick = { besturing.noord() }) {
                    Text("N", fontWeight = FontWeight.Bold, fontSize = 15.sp, modifier = Modifier.graphicsLayer { rotationZ = -besturing.richting.toFloat() })
                }
            }
            // Filter chips: disciplines, Burgernet and NL-Alert (always), Lifeliner and Zulu (when in the list).
            // The same alerts as on the map (with a street and through the same filter), so the number on a pill is what
            // you can find on the map; a switched-off service keeps its pill so it can be switched on again.
            val alleMeldingen = Store.meldingen.filter { it.millis >= cutoff && it.millis <= totMs && it.hasCoordinate && it.hasStreet && Settings.matchesList(it) && kaartFilterOk(it) }
            val aantalBron = { b: String -> Store.waarschuwingen.count { it.bron == b && (it.startAt.toEpochMilli() >= cutoff || it.isActief) } }
            // Lifeliner, Zulu and the foreign trauma helicopters (these come with the layer "Defensie en overheid").
            val heliGroepen = listOf("trauma" to "Lifeliner", "politie" to "Zulu", "buitenland" to tr("Buitenlandse traumaheli", "Foreign air ambulance")).mapNotNull { (soort, naam) ->
                vliegend.filter { it.keuzeSoort == soort }.takeIf { it.isNotEmpty() }?.let { Triple(soort, naam, it) }
            }
            LazyRow(contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                // A pill with 0 is hidden and comes back as soon as there is one.
                items(listOf(Dienst.BRANDWEER, Dienst.AMBULANCE, Dienst.POLITIE, Dienst.TRAUMAHELI).filter { d -> alleMeldingen.any { it.soort == d } }, key = { it.key }) { d ->
                    val on = d.key !in verborgen && KaartLaag.MELDINGEN.key in lagen
                    KaartChip(on, d.color, "${d.label}: ${alleMeldingen.count { it.soort == d }}", {
                        if (KaartLaag.MELDINGEN.key !in lagen) { Settings.kaartLagen = Settings.kaartLagen + KaartLaag.MELDINGEN.key; verborgen = verborgen - d.key }
                        else verborgen = if (on) verborgen + d.key else verborgen - d.key
                    }) {
                        d.icon?.let { Image(painterResource(it), null, Modifier.size(16.dp)) }
                        Spacer(Modifier.width(4.dp)); Text("${alleMeldingen.count { it.soort == d }}", fontSize = 12.sp, fontWeight = FontWeight.Bold)
                    }
                }
                val bronnen = listOf(Triple("burgernet", "Burgernet", Color(0xFF0067B1)), Triple("nlalert", "NL-Alert", Color(0xFFE3001B)),
                    Triple("amber", "AMBER Alert", Color(0xFFEC6E24)), Triple("vermistkind", tr("Vermist Kind Alert", "Missing Child Alert"), Color(0xFF1B265E)), Triple("vnog", "VNOG", Color(0xFF48277F)))
                    .filter { aantalBron(it.first) > 0 }
                items(bronnen, key = { it.first }) { (b, naam, kleur) ->
                    val n = aantalBron(b)
                    val on = b !in verborgen && KaartLaag.WAARSCHUWINGEN.key in lagen
                    KaartChip(on, kleur, "$naam: $n", {
                        if (KaartLaag.WAARSCHUWINGEN.key !in lagen) { Settings.kaartLagen = Settings.kaartLagen + KaartLaag.WAARSCHUWINGEN.key; verborgen = verborgen - b }
                        else verborgen = if (on) verborgen + b else verborgen - b
                    }) {
                        Image(painterResource(when (b) { "burgernet" -> R.drawable.icon_burgernet; "amber" -> R.drawable.icon_amber; "vermistkind" -> R.drawable.icon_vermistkind; "vnog" -> R.drawable.icon_vnog; else -> R.drawable.icon_nlalert }), null, Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp)); Text("$n", fontSize = 12.sp, fontWeight = FontWeight.Bold)
                    }
                }
                // Pill for the layer Defensie en overheid: only while the layer is on and something is flying.
                if (KaartLaag.HELIKOPTERS.key in lagen && luchtLijst.any { !it.isBuitenland }) item(key = "defensie") {
                    val list = luchtLijst.filter { !it.isBuitenland }
                    KaartChip(true, Color(0xFF586A33), tr("Defensie", "Defence") + ": ${list.size}", {
                        if (list.size == 1) { heliFit = null; selected = "h:${list[0].id}" }
                        else { selected = null; heliFit = MapCamera(list[0].lat, list[0].lon, 8.0, fit = list.map { it.lat to it.lon }, key = "fit-defensie-${System.nanoTime()}") }
                    }) {
                        Image(painterResource(list[0].afbeelding), null, Modifier.width(30.dp).height(15.dp))
                        Spacer(Modifier.width(4.dp)); Text("${list.size}", fontSize = 12.sp, fontWeight = FontWeight.Bold)
                    }
                }
                items(heliGroepen, key = { it.first }) { (_, naam, list) ->
                    KaartChip(KaartLaag.HELIKOPTERS.key in lagen, Color(list[0].kleur), "$naam: ${list.size}", {
                        if (KaartLaag.HELIKOPTERS.key !in lagen) Settings.kaartLagen = Settings.kaartLagen + KaartLaag.HELIKOPTERS.key
                        if (list.size == 1) { heliFit = null; selected = "h:${list[0].id}"; nav.kaartFocus = "h:${list[0].id}" }
                        else { selected = null; nav.kaartFocus = null; heliFit = MapCamera(list[0].lat, list[0].lon, 9.0, fit = list.map { it.lat to it.lon }, key = "fit-$naam-${System.nanoTime()}") }
                    }) {
                        Image(painterResource(list[0].afbeelding), null, Modifier.width(30.dp).height(15.dp))
                        Spacer(Modifier.width(4.dp)); Text("${list.size}", fontSize = 12.sp, fontWeight = FontWeight.Bold)
                    }
                }
            }
        }
        if (showLegenda) Box(Modifier.statusBarsPadding().padding(start = 12.dp, top = 140.dp)) { KaartLegenda { showLegenda = false } }

        // Layer Veiligheidsregio's, zoomed in far enough: the region of the middle of the map as a pill (no labels on the map).
        val midden = kijkvak?.takeIf { it[0] >= 10.0 }?.let { (it[2] + it[4]) / 2 to (it[1] + it[3]) / 2 }
        val tijdbalkAan = radarFrames.isNotEmpty()
        LaunchedEffect(tijdbalkAan) { if (tijdbalkAan) Store.laadVeiligheidsregios() }
        val regioHier = remember(midden, regiosAan, tijdbalkAan, Store.veiligheidsregios, Settings.regiosUit) {
            if ((!regiosAan && !tijdbalkAan) || midden == null) null
            else if (tijdbalkAan) Store.veiligheidsregios.firstOrNull { it.bevat(midden.first, midden.second) }
            else Store.veiligheidsregios.firstOrNull { "${it.nr}" !in Settings.regiosUit && it.bevat(midden.first, midden.second) }
        }
        if (regioHier != null && selected == null && !tijdbalkAan) Surface(shape = RoundedCornerShape(50), color = MaterialTheme.colorScheme.surface, shadowElevation = 3.dp,
            modifier = Modifier.align(Alignment.BottomEnd).padding(end = 12.dp, bottom = 64.dp)) {
            Row(Modifier.padding(horizontal = 12.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(9.dp).clip(CircleShape).background(androidx.compose.ui.graphics.Color(regioHier.argb)))
                Spacer(Modifier.width(6.dp))
                Text(tr("Regio ", "Region ") + regioHier.kortNaam, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            }
        }

        // Preview of the selection
        val sel = selected
        val wk = wegKeuze
        Box(Modifier.align(Alignment.BottomCenter).padding(12.dp)) {
            when {
                sel == null && wk != null && wegBeeld != null -> WegInfoKaart(wk) { wegKeuze = null }
                sel == null -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (radarFrames.isNotEmpty() && regioHier != null) Surface(shape = RoundedCornerShape(50), color = MaterialTheme.colorScheme.surface, shadowElevation = 3.dp, modifier = Modifier.align(Alignment.End)) {
                        Row(Modifier.padding(horizontal = 12.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.size(9.dp).clip(CircleShape).background(Color(0xFF34C759)))
                            Spacer(Modifier.width(6.dp))
                            Text(tr("Regio ", "Region ") + regioHier.kortNaam, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }
                    if (radarFrames.isNotEmpty()) RadarTijdbalk(radarFrames, radarFrame, radarSpeelt,
                        onKies = { radarSpeelt = false; radarFrame = it }, onSpeel = { radarSpeelt = !radarSpeelt }, onLive = { radarSpeelt = false; radarFrame = null })
                    // Travel times on the A1 and A50 (traffic layer on): one chip per direction, tap for the list.
                    val rt = Reistijd.gesorteerd(Store.verkeer?.reistijden.orEmpty())
                    if (KaartLaag.VERKEER.key in lagen && rt.isNotEmpty()) LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        items(rt, key = { it.id }) { r ->
                            Surface(shape = RoundedCornerShape(50), tonalElevation = 3.dp, shadowElevation = 2.dp, modifier = Modifier.clickable { selected = "r" }) {
                                Row(Modifier.padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Box(Modifier.size(7.dp).background(r.kleur, RoundedCornerShape(50)))
                                    Spacer(Modifier.width(5.dp))
                                    Text("${r.kop} ${r.minutenTekst}", fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                    r.vertragingTekst?.let { Spacer(Modifier.width(4.dp)); Text(it, color = r.kleur, fontSize = 12.sp, fontWeight = FontWeight.Bold) }
                                }
                            }
                        }
                    }
                }
                sel == "r" -> PreviewCard(onClose = { selected = null }) {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(tr("Reistijden A1 en A50", "Travel times A1 and A50"), fontSize = 17.sp, fontWeight = FontWeight.Bold)
                        Reistijd.gesorteerd(Store.verkeer?.reistijden.orEmpty()).forEach { r ->
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Box(Modifier.width(4.dp).height(30.dp).background(r.kleur, RoundedCornerShape(2.dp)))
                                Spacer(Modifier.width(8.dp))
                                Column(Modifier.weight(1f)) {
                                    Text(r.kop, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                                    r.trajectTekst?.let { Text(it, color = Muted, fontSize = 12.sp, maxLines = 1) }
                                }
                                Text(r.minutenTekst, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                                r.vertragingTekst?.let { Spacer(Modifier.width(6.dp)); Text(it, color = r.kleur, fontSize = 13.sp, fontWeight = FontWeight.Bold) }
                            }
                        }
                        Text(tr("Gemeten reistijd door het werkgebied, vergeleken met de reistijd bij de maximumsnelheid. Bron: Rijkswaterstaat via NDW.",
                            "Measured travel time through the region, compared with the travel time at the speed limit. Source: Rijkswaterstaat via NDW."), color = Muted, fontSize = 12.sp)
                    }
                }
                sel.startsWith("h:") -> (Store.helikopters + Store.lucht).firstOrNull { it.id == sel.removePrefix("h:") }?.let {
                    HeliCard(it, bereik, { b -> bereik = b }, selVluchten, selPlaatsen, selVlucht,
                        afspelen = Afspelen(afspeel, speelt, snelheid, afspeelMoment, kanAfspelen = selSpoor.size >= 2,
                            onSpeel = { if (afspeel == null || afspeel!! >= 1f) afspeel = 0f; speelt = true }, onPauze = { speelt = false },
                            onZoek = { speelt = false; afspeel = it }, onSnelheid = { snelheid = it }, onStop = { speelt = false; afspeel = null })) { selected = null }
                }
                sel.startsWith("v:") -> (Store.verkeer?.items?.firstOrNull { it.id == sel.removePrefix("v:") } ?: nav.verkeerFocus?.takeIf { it.id == sel.removePrefix("v:") })?.let { v ->
                    PreviewCard(onClose = { selected = null }) {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Image(painterResource(v.icon), null, Modifier.size(40.dp))
                                Spacer(Modifier.width(10.dp))
                                Column {
                                    Text(v.soortLabel.uppercase(), color = v.kleur, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                                    Text(v.kopTekst, fontSize = 17.sp, fontWeight = FontWeight.Bold)
                                }
                            }
                            v.watTekst?.let { Text(it, fontSize = 15.sp) }
                            v.detailTekst?.let { Text(it, color = v.kleur, fontSize = 15.sp, fontWeight = FontWeight.SemiBold) }
                            (listOfNotNull(v.oorzaak) + v.toelichting).forEach { Text(it, fontSize = 14.sp) }
                            if (v.tijdvakTeksten.isNotEmpty()) Text(v.tijdvakTeksten.joinToString(" · "), fontSize = 14.sp)
                            val tijden = listOfNotNull(v.startAt?.let { tr("Sinds ", "Since ") + Fmt.dayTime(it) }, v.eindeAt?.let { tr("Tot ", "Until ") + Fmt.dayTime(it) }, v.hinderTekst)
                            if (tijden.isNotEmpty()) Text(tijden.joinToString(" · "), color = Muted, fontSize = 13.sp)
                            v.bron?.let { Text(tr("Bron: $it via NDW", "Source: $it via NDW"), color = Muted, fontSize = 13.sp) }
                        }
                    }
                }
                sel.startsWith("f:") -> Store.verkeer?.flitsers?.firstOrNull { it.id == sel.removePrefix("f:") }?.let { f ->
                    PreviewCard(onClose = { selected = null }) {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Image(painterResource(R.drawable.weg_flitser), null, Modifier.size(40.dp))
                                Spacer(Modifier.width(10.dp))
                                Text(if (f.isTraject) tr("Trajectcontrole", "Average speed check") else tr("Flitser", "Speed camera"), fontSize = 17.sp, fontWeight = FontWeight.Bold)
                            }
                            f.max?.let { Text(tr("Max. $it km/u", "Max. $it km/h"), fontSize = 15.sp, fontWeight = FontWeight.SemiBold) }
                            Text(tr("Vaste flitser uit OpenStreetMap. Mobiele controles staan in geen enkele open bron.", "Fixed speed camera from OpenStreetMap. Mobile checks are not in any open source."), color = Muted, fontSize = 13.sp)
                        }
                    }
                }
                sel.startsWith("l:") -> Store.locaties.firstOrNull { it.id == sel.removePrefix("l:") }?.let { l ->
                    PreviewCard(onClose = { selected = null }) {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Image(painterResource(l.icon), null, Modifier.size(36.dp)); Spacer(Modifier.width(10.dp))
                                Column { Text(l.naam, fontWeight = FontWeight.SemiBold); Text(listOfNotNull(l.soortLabel, l.plaats).joinToString(" · "), color = Muted, fontSize = 12.sp) }
                            }
                            Store.helikopters.filter { it.voorspelling?.id == l.id }.forEach { h ->
                                Text(tr("${h.kaartNaam} is waarschijnlijk onderweg hierheen", "${h.kaartNaam} is probably on its way here") + (h.voorspelling?.etaMin?.let { " · ± $it min" } ?: ""), fontSize = 13.sp, fontWeight = FontWeight.Medium)
                            }
                        }
                    }
                }
                sel.startsWith("w:") -> Store.waarschuwing(sel.removePrefix("w:"))?.let { w -> PreviewCard(onClose = { selected = null }) { WaarschuwingRow(w) { nav.waarschuwing(w.id) } } }
                sel.startsWith("p:") -> KaartData.posten?.firstOrNull { it.id == sel.removePrefix("p:") }?.let { p ->
                    PreviewCard(onClose = { selected = null }) {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                PostIcoon(p.soort, 36.dp, open = p.soort == "bruggen" && p.open == true); Spacer(Modifier.width(10.dp))
                                Column { Text(p.naam, fontWeight = FontWeight.SemiBold); Text(listOfNotNull(PostSoort.naam(p.soort), p.plaats).joinToString(" · "), color = Muted, fontSize = 12.sp) }
                            }
                            if (p.soort == "bruggen") Text(when (p.open) {
                                true -> tr("Open", "Open") + (parseInstant(p.sinds)?.let { tr(" sinds ", " since ") + Fmt.time(it) } ?: "")
                                false -> tr("Dicht", "Closed")
                                null -> tr("Of de brug open is, is niet bekend.", "Whether the bridge is open is not known.")
                            }, fontWeight = FontWeight.SemiBold, color = if (p.open == true) Color(0xFFE5383B) else MaterialTheme.colorScheme.onSurface)
                            if (p.stats) PostCijfersBlok(p.id)
                        }
                    }
                }
                // Natuurbrandrisico: its own bottom sheet (below).
                sel.startsWith("nb:") -> {}
                sel.startsWith("sw:") -> {}
                sel.startsWith("k:") -> Werkgebied.kazernes.firstOrNull { it.id == sel.removePrefix("k:") }?.let { k ->
                    PreviewCard(onClose = { selected = null }) {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                PostIcoon(k.dienst.key, 36.dp); Spacer(Modifier.width(10.dp))
                                Column { Text(k.naam, fontWeight = FontWeight.SemiBold); Text(k.plaats ?: "", color = Muted, fontSize = 12.sp) }
                            }
                            PostCijfersBlok(k.id)
                        }
                    }
                }
                sel.startsWith("a:") -> adressen[sel.removePrefix("a:")]?.let { l ->
                    PreviewCard(onClose = { selected = null }) {
                        Column(Modifier.heightIn(max = 320.dp).verticalScroll(rememberScrollState())) {
                            Text(tr("${l.size} meldingen op ${l[0].plaatsText}", "${l.size} alerts at ${l[0].plaatsText}"), fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(bottom = 4.dp))
                            // The VNOG incident these alerts belong to (the server linked it to their P2000 incident).
                            Store.waarschuwingen.filter { w -> w.isVnog && l.any { w.relates(it) } }.forEach { w ->
                                Text(tr("Bericht van VNOG over dit incident", "Message from VNOG about this incident"), color = Muted, fontSize = 12.sp)
                                WaarschuwingRow(w) { nav.waarschuwing(w.id) }
                            }
                            l.forEach { m -> MeldingRow(m) { nav.melding(m.guid) } }
                        }
                    }
                }
                else -> Store.melding(sel)?.let { m -> PreviewCard(onClose = { selected = null }) { MeldingRow(m, rond = true) { nav.melding(m.guid) } } }
            }
        }
    }
    langGedrukt?.let { (la, lo) ->
        AlertDialog(onDismissRequest = { langGedrukt = null }, title = { Text(tr("Deze plek", "This spot")) },
            text = {
                Column {
                    if (Settings.heliZones.size < HeliZone.MAX) TextButton(onClick = {
                        ZoneConcept.nieuw = HeliZone(naam = if (Settings.heliZones.isEmpty()) tr("Thuis", "Home") else tr("Zone ${Settings.heliZones.size + 1}", "Zone ${Settings.heliZones.size + 1}"),
                            lat = Math.round(la * 1e4) / 1e4, lon = Math.round(lo * 1e4) / 1e4)
                        langGedrukt = null; nav.open("helizones")
                    }) { Text(tr("Maak hier een heli-zone", "Create a helicopter zone here")) }
                    TextButton(onClick = {
                        langGedrukt = null
                        runCatching { ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse("google.navigation:q=$la,$lo"))) }
                            .onFailure { ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse("geo:$la,$lo?q=$la,$lo"))) }
                    }) { Text(tr("Route hierheen", "Route here")) }
                }
            },
            confirmButton = {}, dismissButton = { TextButton(onClick = { langGedrukt = null }) { Text(tr("Annuleer", "Cancel")) } })
    }
    // Natuurbrandrisico: tap a phase label → region, phase, explanation, what you can do, updated, link.
    KaartData.natuurbrand?.let { nbData -> nbData.regios.firstOrNull { "nb:${it.nr}" == selected }?.let { nb ->
        ModalBottomSheet(onDismissRequest = { selected = null }, containerColor = MaterialTheme.colorScheme.surface) { NatuurbrandDetail(nb, nbData) }
    } }
    // Stookwijzer: tap a postcode area → the advice there.
    selected?.takeIf { it.startsWith("sw:") }?.let { id ->
        ModalBottomSheet(onDismissRequest = { selected = null }, containerColor = MaterialTheme.colorScheme.surface) { StookwijzerVel(id.removePrefix("sw:")) }
    }
    if (showLayers) ModalBottomSheet(onDismissRequest = { showLayers = false }, containerColor = MaterialTheme.colorScheme.background) {
        KaartlagenBlad(nav, radar) { showLayers = false }
    }
    if (showOpties) ModalBottomSheet(onDismissRequest = { showOpties = false }, containerColor = MaterialTheme.colorScheme.background) {
        KaartOpties(onRegio = { showOpties = false; besturing.naar(APELDOORN.lat, APELDOORN.lon, APELDOORN.zoom) }, onLagen = { showOpties = false; showLayers = true })
    }
    if (showFilter) ModalBottomSheet(onDismissRequest = { showFilter = false }, containerColor = MaterialTheme.colorScheme.background) {
        FilterKaart(aantal = meldingen.size, onKlaar = { showFilter = false })
    }
}

/** Time bar of Neerslagradar and Bliksem: play, slider, the time and "Live" (the past hour plus the forecast when there is one). */
@Composable
private fun RadarTijdbalk(frames: List<RadarFrame>, gekozen: Int?, speelt: Boolean, onKies: (Int) -> Unit, onSpeel: () -> Unit, onLive: () -> Unit) {
    val nu = frames.indexOfLast { !it.verwachting }.coerceAtLeast(0)
    val i = gekozen ?: nu
    val f = frames.getOrNull(i)
    val rood = Color(0xFFB3261E)
    Surface(shape = RoundedCornerShape(50), color = MaterialTheme.colorScheme.surface, shadowElevation = 4.dp, modifier = Modifier.fillMaxWidth().widthIn(max = 560.dp)) {
        Row(Modifier.padding(start = 4.dp, end = 16.dp, top = 2.dp, bottom = 2.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onSpeel) { Icon(if (speelt) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (speelt) tr("Pauze", "Pause") else tr("Afspelen", "Play"), tint = rood) }
            Slider(value = i.toFloat(), onValueChange = { onKies(it.toInt().coerceIn(0, frames.size - 1)) }, valueRange = 0f..(frames.size - 1).coerceAtLeast(1).toFloat(),
                modifier = Modifier.weight(1f), colors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = rood.copy(alpha = 0.75f)))
            Spacer(Modifier.width(8.dp))
            Column(Modifier.clickable(onClick = onLive), horizontalAlignment = Alignment.End) {
                Text(f?.atInstant?.let { Fmt.time(it) } ?: "", fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                Text(if (f?.verwachting == true) tr("Verwachting", "Forecast") else if (gekozen == null || i == nu) "Live" else tr("Terug naar live", "Back to live"),
                    color = if (f?.verwachting == true) MaterialTheme.colorScheme.primary else Muted, fontSize = 12.sp)
            }
        }
    }
}

/** Natuurbrandrisico of one safety region: name, phase badge and risk, explanation, what you can do, updated and the link. */
@Composable
private fun NatuurbrandDetail(nb: NatuurbrandRegio, data: Natuurbrand) {
    val ctx = androidx.compose.ui.platform.LocalContext.current
    Column(Modifier.fillMaxWidth().padding(horizontal = 22.dp).padding(bottom = 28.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(tr("Natuurbrandrisico", "Wildfire risk"), color = Muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        Text(nb.naam, fontSize = 24.sp, fontWeight = FontWeight.Bold)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.clip(RoundedCornerShape(50)).background(Color.White).padding(2.dp)) { FaseBadge(nb.fase) }
            Spacer(Modifier.width(10.dp))
            Text(Natuurbrand.titel(nb.fase), color = Natuurbrand.kleur(nb.fase), fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        }
        Text(when (nb.fase) {
            3 -> tr("Er is een grote kans op een natuurbrand, en een brand is lastig te blussen.", "There is a high chance of a wildfire, and a fire is hard to put out.")
            2 -> tr("Een natuurbrand kan makkelijk ontstaan en zich snel uitbreiden.", "A wildfire can start easily and spread quickly.")
            else -> tr("Er is weinig kans op een natuurbrand. Dit is de normale stand.", "There is little chance of a wildfire. This is the normal level.")
        }, fontSize = 15.sp)
        val advies = (nb.advies ?: data.fases.firstOrNull { it.fase == nb.fase }?.advies)?.split(Regex("(?<=[.!?])\\s+|\\n+"))?.map { it.trim() }?.filter { it.isNotEmpty() }.orEmpty()
            .ifEmpty { listOf(tr("Wees voorzichtig met vuur in de natuur.", "Be careful with fire in nature."), tr("Zie je een natuurbrand? Bel direct 112.", "Do you see a wildfire? Call 112 right away.")) }
        Text(tr("Wat kun je doen?", "What can you do?"), fontSize = 17.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 4.dp))
        advies.forEach { a ->
            Row(verticalAlignment = Alignment.Top) {
                Icon(Icons.Filled.CheckCircle, null, tint = Color(0xFF34C759), modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(10.dp)); Text(a, fontSize = 15.sp)
            }
        }
        parseInstant(data.bijgewerkt)?.let { Text(tr("Bijgewerkt ", "Updated ") + Fmt.dayTimeLang(it), color = Muted, fontSize = 13.sp, modifier = Modifier.padding(top = 6.dp)) }
        Text(tr("Meer op brandweer.nl", "More on brandweer.nl"), color = Muted, fontSize = 13.sp, modifier = Modifier.clickable {
            runCatching { ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(data.link ?: "https://www.brandweer.nl/natuurbrandrisico/"))) }
        })
    }
}

@Composable
private fun PreviewCard(onClose: () -> Unit, content: @Composable () -> Unit) {
    Surface(shape = RoundedCornerShape(18.dp), color = MaterialTheme.colorScheme.surface, shadowElevation = 8.dp, modifier = Modifier.fillMaxWidth().widthIn(max = 520.dp)) {
        Box {
            content()
            IconButton(onClick = onClose, modifier = Modifier.align(Alignment.TopEnd).size(28.dp)) { Icon(Icons.Filled.Close, tr("Sluiten", "Close"), modifier = Modifier.size(16.dp)) }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun HeliCard(h: Helikopter, bereik: SpoorBereik, onBereik: (SpoorBereik) -> Unit, vluchten: List<HeliVlucht>?, plaatsen: List<SpoorPlaats>, vlucht: HeliVlucht?, afspelen: Afspelen, onClose: () -> Unit) {
    PreviewCard(onClose) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Image(painterResource(h.afbeelding), null, Modifier.width(80.dp).graphicsLayer { scaleX = if (h.vliegtWest) -1f else 1f })
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) { Text(h.kaartNaam, fontWeight = FontWeight.Bold, fontSize = 17.sp); Text(h.kaartOndertitel, color = Muted, fontSize = 13.sp) }
                // The bell on this aircraft: a push when it takes off, wherever that is.
                val volgt = h.id in Settings.heliVolg
                IconButton(onClick = { Settings.heliVolg = if (volgt) Settings.heliVolg - h.id else if (Settings.heliVolg.size < 40) Settings.heliVolg + h.id else Settings.heliVolg }, modifier = Modifier.padding(end = 24.dp)) {
                    Icon(if (volgt) Icons.Filled.Notifications else Icons.Outlined.Notifications,
                        if (volgt) tr("Geen melding meer als ${h.kaartNaam} opstijgt", "No more notification when ${h.kaartNaam} takes off") else tr("Melding als ${h.kaartNaam} opstijgt", "Notify me when ${h.kaartNaam} takes off"),
                        tint = if (volgt) androidx.compose.ui.graphics.Color(0xFFF59E0B) else Muted)
                }
            }
            if (!h.opGrond) Row(verticalAlignment = Alignment.CenterVertically) {
                Text(h.boven?.let { tr("Nu boven $it", "Now above $it") } ?: tr("Nu boven zee of over de grens", "Now above sea or across the border"), fontWeight = FontWeight.SemiBold, fontSize = 15.sp, modifier = Modifier.weight(1f))
                if (vlucht?.onderweg == true) Text(vlucht.inDeLucht, color = androidx.compose.ui.graphics.Color(0xFF16A34A), fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
            }
            if (h.opGrond && h.plek != null) Text(if (h.plekSoort == "basis") tr("Op de basis: ${h.plek}", "At the base: ${h.plek}") else tr("Op de grond bij ${h.plek}", "On the ground at ${h.plek}"), fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
            h.samen?.takeIf { it.met.isNotEmpty() }?.let { s ->
                val met = s.met.joinToString(", ")
                Text(if (s.plaats != null) tr("Samen met $met op één plek in ${s.plaats}. Mogelijk een groot incident.", "Together with $met at one spot in ${s.plaats}. Possibly a large incident.")
                    else tr("Samen met $met op één plek. Mogelijk een groot incident.", "Together with $met at one spot. Possibly a large incident."),
                    color = androidx.compose.ui.graphics.Color(0xFFDC2626), fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
            }
            // Weather that limits flying (a KNMI code for fog, wind, thunderstorms, snow or ice).
            var weer by remember { mutableStateOf<HeliWeer?>(null) }
            LaunchedEffect(Unit) { weer = Api.heliStatus()?.weer }
            weer?.let { w ->
                val code = when (w.niveau) { "red" -> tr("code rood", "code red"); "orange" -> tr("code oranje", "code orange"); else -> tr("code geel", "code yellow") }
                Text(tr("Weinig helikopterinzet te verwachten: ${w.reden} ($code).", "Few helicopter flights expected: ${w.redenEn ?: w.reden} ($code)."), color = Muted, fontSize = 12.sp)
            }
            // Opens small, so the aircraft and its trail stay in sight; "Meer" unfolds the rest.
            var uit by remember(h.id) { mutableStateOf(false) }
            if (!uit) {
                Text(listOfNotNull(h.koersTekst?.takeIf { !h.opGrond }?.let { "$it " + tr("koers", "heading") }, h.hoogteTekst, h.snelheidTekst.takeIf { !h.opGrond }).joinToString("  ·  "), fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                h.voorspelling?.let { Text(it.tekst, fontWeight = FontWeight.Medium, fontSize = 13.sp) }
                Store.annuleringVan(h.id)?.let { HeliInzetRegel(it) }
            }
            TextButton(onClick = { uit = !uit }, modifier = Modifier.fillMaxWidth()) {
                Icon(if (uit) Icons.Filled.KeyboardArrowDown else Icons.Filled.KeyboardArrowUp, null); Spacer(Modifier.width(4.dp))
                Text(if (uit) tr("Minder", "Less") else tr("Meer over deze vlucht", "More about this flight"), fontWeight = FontWeight.SemiBold)
            }
            if (uit) {
            InfoRow(tr("Hoogte", "Altitude"), listOfNotNull(h.hoogteTekst, h.hoogteTweede).joinToString(" · "))
            InfoRow(tr("Snelheid", "Speed"), listOfNotNull(h.snelheidTekst, h.snelheidTweede).joinToString(" · "))
            if (!h.opGrond && h.koers != null) Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(tr("Koers", "Heading"), color = Muted, fontSize = 14.sp, modifier = Modifier.weight(1f))
                // A small compass: the needle points where the aircraft is heading.
                Icon(Icons.Filled.Navigation, null, tint = androidx.compose.ui.graphics.Color(0xFFDC2626),
                    modifier = Modifier.size(16.dp).graphicsLayer { rotationZ = h.koers.toFloat() })
                Spacer(Modifier.width(6.dp)); Text(h.koersTekst ?: "–", fontSize = 14.sp, fontWeight = FontWeight.Medium)
            }
            InfoRow(tr("Laatst gezien", "Last seen"), parseInstant(h.gezien)?.let { Fmt.ago(it) + if (java.time.Duration.between(it, java.time.Instant.now()).seconds > 60) tr(" (verouderd)", " (outdated)") else "" })
            // "Klopt dit toestel niet?": a short note that arrives with the makers.
            var meldOpen by remember(h.id) { mutableStateOf(false) }
            var meldTekst by remember(h.id) { mutableStateOf("") }
            var meldKlaar by remember(h.id) { mutableStateOf<Boolean?>(null) }
            val meldScope = rememberCoroutineScope()
            TextButton(onClick = { meldOpen = true }, enabled = meldKlaar != true) {
                Text(if (meldKlaar == true) tr("Bedankt, je melding is verstuurd", "Thanks, your report has been sent") else tr("Klopt dit toestel niet?", "Is this aircraft wrong?"), fontSize = 12.sp)
            }
            if (meldOpen) AlertDialog(onDismissRequest = { meldOpen = false },
                title = { Text(tr("Klopt dit toestel niet?", "Is this aircraft wrong?")) },
                text = { OutlinedTextField(value = meldTekst, onValueChange = { meldTekst = it.take(500) }, placeholder = { Text(tr("Bijvoorbeeld een verkeerde naam, of een toestel dat ontbreekt.", "For example a wrong name, or an aircraft that is missing.")) }) },
                confirmButton = { TextButton(enabled = meldTekst.trim().length >= 3, onClick = {
                    meldOpen = false
                    val naam = h.naam + (h.registratie?.let { " ($it)" } ?: "")
                    meldScope.launch { meldKlaar = Api.meldToestel(h.id, "$naam: ${meldTekst.trim()}") }
                }) { Text(tr("Verstuur", "Send")) } },
                dismissButton = { TextButton(onClick = { meldOpen = false }) { Text(tr("Annuleer", "Cancel")) } })
            h.voorspelling?.let { Text(it.tekst, fontWeight = FontWeight.Medium, fontSize = 13.sp) }
            Store.annuleringVan(h.id)?.let { HeliInzetRegel(it) }
            // Route on the map: this flight, the last 30 minutes or the whole day.
            Text(tr("Routespoor", "Route"), fontWeight = FontWeight.SemiBold, fontSize = 13.sp, modifier = Modifier.padding(top = 4.dp))
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                SpoorBereik.entries.forEachIndexed { i, b ->
                    SegmentedButton(selected = bereik == b, onClick = { onBereik(b) }, shape = SegmentedButtonDefaults.itemShape(i, SpoorBereik.entries.size)) { Text(b.label, fontSize = 12.sp) }
                }
            }
            if (afspelen.kanAfspelen) AfspeelBalk(afspelen)
            if (plaatsen.isNotEmpty()) {
                Text(tr("Waar geweest", "Where it has been"), fontWeight = FontWeight.SemiBold, fontSize = 13.sp, modifier = Modifier.padding(top = 4.dp))
                plaatsen.take(5).forEachIndexed { i, p ->
                    val nu = i == 0 && vlucht?.onderweg == true
                    val van = parseInstant(p.van)?.let { Fmt.time(it) } ?: ""
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(if (nu) van else "$van–${parseInstant(p.tot)?.let { Fmt.time(it) } ?: ""}", color = Muted, fontSize = 12.sp, modifier = Modifier.width(88.dp))
                        Text(p.plaats ?: tr("Boven zee of over de grens", "Above sea or across the border"), fontSize = 13.sp, fontWeight = if (p.plaats != null) FontWeight.SemiBold else FontWeight.Normal,
                            color = if (nu) androidx.compose.ui.graphics.Color(0xFF16A34A) else if (p.plaats == null) Muted else androidx.compose.ui.graphics.Color.Unspecified)
                        p.gemeente?.takeIf { it != p.plaats }?.let { Spacer(Modifier.width(6.dp)); Text(it, color = Muted, fontSize = 12.sp, maxLines = 1) }
                    }
                }
            }
            Text(tr("Vluchten", "Flights"), fontWeight = FontWeight.SemiBold, fontSize = 13.sp, modifier = Modifier.padding(top = 4.dp))
            when {
                vluchten == null -> LinearProgressIndicator(Modifier.fillMaxWidth())
                vluchten.isEmpty() -> Text(tr("Nog geen vluchten opgeslagen.", "No flights saved yet."), color = Muted, fontSize = 12.sp)
                else -> vluchten.take(4).forEach { v ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(8.dp).background(if (v.onderweg) androidx.compose.ui.graphics.Color(0xFF22C55E) else Muted, RoundedCornerShape(50)))
                        Spacer(Modifier.width(8.dp)); Text(v.tekst, fontSize = 12.sp)
                    }
                }
            }
            }
        }
    }
}

/** State and actions of the trail playback ("Vlucht terugspelen"). */
private class Afspelen(
    val positie: Float?, val speelt: Boolean, val snelheid: Int, val moment: Long?, val kanAfspelen: Boolean,
    val onSpeel: () -> Unit, val onPauze: () -> Unit, val onZoek: (Float) -> Unit, val onSnelheid: (Int) -> Unit, val onStop: () -> Unit,
)

@Composable
private fun AfspeelBalk(a: Afspelen) {
    Column {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = { if (a.speelt) a.onPauze() else a.onSpeel() }) {
                Icon(if (a.speelt) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (a.speelt) tr("Pauze", "Pause") else tr("Vlucht terugspelen", "Play back flight"))
            }
            Slider(value = a.positie ?: 1f, onValueChange = a.onZoek, modifier = Modifier.weight(1f))
            TextButton(onClick = { a.onSnelheid(when (a.snelheid) { 30 -> 60; 60 -> 120; 120 -> 300; else -> 30 }) }) { Text("${a.snelheid}×", fontSize = 12.sp) }
            if (a.positie != null) IconButton(onClick = a.onStop) { Icon(Icons.Filled.Close, tr("Terug naar live", "Back to live")) }
        }
        a.moment?.let { Text(tr("Terugspelen: ", "Playback: ") + Fmt.time(java.time.Instant.ofEpochMilli(it)), color = Muted, fontSize = 11.sp) }
    }
}

/** Filter chip on the map: coloured outline when on, faded when off. */
@Composable
private fun KaartChip(on: Boolean, color: Color, label: String, onClick: () -> Unit, content: @Composable RowScope.() -> Unit) {
    Surface(onClick = onClick, shape = RoundedCornerShape(50), color = if (on) color.copy(alpha = 0.22f).compositeOver(MaterialTheme.colorScheme.surface) else MaterialTheme.colorScheme.surface,
        border = if (on) androidx.compose.foundation.BorderStroke(1.dp, color) else null,
        modifier = Modifier.alpha(if (on) 1f else 0.55f).semantics { contentDescription = label }) {
        Row(Modifier.padding(horizontal = 10.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically, content = content)
    }
}

/** "Regio-indeling": which safety regions the layer shows. "Alle regio's" and a list of all 25 with a tick (kept). */
@Composable
fun RegioIndelingScreen(nav: Nav) {
    LaunchedEffect(Unit) { Store.laadVeiligheidsregios() }
    val regios = Store.veiligheidsregios
    val uit = Settings.regiosUit
    Scaffold(containerColor = MaterialTheme.colorScheme.background, topBar = { BackBar(tr("Regio-indeling", "Region layout"), nav) }) { pad ->
        LazyColumn(Modifier.padding(pad).fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                Text(tr("Bekijk de grenzen van veiligheidsregio's", "View the borders of the safety regions"), color = Muted, fontSize = 13.sp, modifier = Modifier.padding(bottom = 8.dp))
                SwitchRow(tr("Alle regio's", "All regions"), checked = uit.isEmpty()) { aan ->
                    Settings.regiosUit = if (aan) emptySet() else regios.map { "${it.nr}" }.toSet().ifEmpty { (1..25).map { "$it" }.toSet() }
                }
                HorizontalDivider(Modifier.padding(vertical = 6.dp))
            }
            if (regios.isEmpty()) item { Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() } }
            items(regios, key = { it.nr }) { r ->
                val aan = "${r.nr}" !in uit
                Row(Modifier.fillMaxWidth().clickable { Settings.regiosUit = uit.toggle("${r.nr}") }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(12.dp).clip(CircleShape).background(androidx.compose.ui.graphics.Color(r.argb)))
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(r.naam, fontSize = 15.sp)
                        Text(tr("Veiligheidsregio ${r.nr}", "Safety region ${r.nr}"), color = Muted, fontSize = 12.sp)
                    }
                    if (aan) Icon(Icons.Filled.Check, tr("Aan", "On"), tint = androidx.compose.ui.graphics.Color(0xFFDC2626))
                }
            }
        }
    }
}
