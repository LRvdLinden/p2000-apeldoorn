package nl.lrvdlinden.aalerts.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import nl.lrvdlinden.aalerts.Fmt
import nl.lrvdlinden.aalerts.data.*
import nl.lrvdlinden.aalerts.tr

// 2.1.1 Stookwijzer (RIVM): settings screen, the advice card with the 6-hour blocks, and the sheet for a postcode area.

/** "code oranje" as a coloured pill. */
@Composable
fun StookPil(code: String?) {
    val k = Stookwijzer.kleur(code)
    Text(Stookwijzer.codeNaam(code).replaceFirstChar { it.uppercase() }, color = if (code == "geel" || code == null) Color(0xFF1D1D1F) else Color.White,
        fontSize = 12.sp, fontWeight = FontWeight.Bold, modifier = Modifier.clip(RoundedCornerShape(50)).background(k).padding(horizontal = 9.dp, vertical = 3.dp))
}

/** The forecast in blocks of 6 hours: a coloured bar per block with its time ("nog verwachting" lighter). */
@Composable
fun StookBlokken(blokken: List<StookBlok>) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        blokken.take(4).forEach { b ->
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                Box(Modifier.fillMaxWidth().height(8.dp).clip(RoundedCornerShape(4.dp)).background(Stookwijzer.kleur(b.code).copy(alpha = if (b.definitief) 1f else 0.5f)))
                Text(b.vanAt?.let { Fmt.time(it) } ?: "", fontSize = 11.sp, color = Muted, modifier = Modifier.padding(top = 3.dp))
            }
        }
    }
}

/** Advice for one place: name, code, text, the 6-hour blocks, wind and air quality, updated and the source. */
@Composable
fun StookAdviesInhoud(s: Stookwijzer, link: Boolean = true) {
    val ctx = LocalContext.current
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(listOfNotNull(s.naam.ifBlank { null }, s.pc4?.takeIf { it != s.naam }).joinToString(" · "), fontSize = 17.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            StookPil(s.advies?.code)
        }
        Text(s.advies?.tekst ?: Stookwijzer.uitleg(s.advies?.code ?: "geel"), fontSize = 15.sp)
        val van = parseInstant(s.advies?.geldigVan); val tot = parseInstant(s.advies?.geldigTot)
        if (van != null && tot != null) Text(tr("Geldt van ${Fmt.time(van)} tot ${Fmt.time(tot)}", "Applies from ${Fmt.time(van)} to ${Fmt.time(tot)}"), color = Muted, fontSize = 13.sp)
        if (s.verwachting.isNotEmpty()) {
            Text(tr("Verwachting per 6 uur", "Forecast per 6 hours"), fontWeight = FontWeight.SemiBold, fontSize = 14.sp, modifier = Modifier.padding(top = 4.dp))
            StookBlokken(s.verwachting)
        }
        listOfNotNull(s.windBft?.let { tr("Wind $it Bft", "Wind $it Bft") }, s.lki?.let { tr("Luchtkwaliteit $it", "Air quality $it") }).takeIf { it.isNotEmpty() }?.let {
            Text(it.joinToString(" · "), color = Muted, fontSize = 13.sp)
        }
        parseInstant(s.bijgewerkt)?.let { Text(tr("Bijgewerkt ", "Updated ") + Fmt.dayTimeLang(it) + " · " + tr("Bron: RIVM Stookwijzer", "Source: RIVM Stookwijzer"), color = Muted, fontSize = 12.sp) }
        if (link) Text(tr("Meer op atlasleefomgeving.nl/stookwijzer", "More on atlasleefomgeving.nl/stookwijzer"), color = MaterialTheme.colorScheme.primary, fontSize = 13.sp,
            modifier = Modifier.clickable { runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(s.link ?: "https://www.atlasleefomgeving.nl/stookwijzer"))) } })
    }
}

/** Instellingen › Waarschuwingen › Stookwijzer (as iOS, like the KNMI screen). */
@Composable
fun StookwijzerInstellingenScreen(nav: Nav) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    var zoek by remember { mutableStateOf("") }
    var gevonden by remember { mutableStateOf<List<PdokPlek>>(emptyList()) }
    LaunchedEffect(zoek) {
        if (zoek.trim().length < 2) { gevonden = emptyList(); return@LaunchedEffect }
        delay(350); gevonden = StookData.zoek(zoek.trim())
    }
    LaunchedEffect(Settings.stookPc4, Settings.stookLat, Settings.stookPlaats) { StookData.laadHier(force = true) }
    fun kies(p: PdokPlek) {
        Settings.stookPlaats = p.naam.substringBefore(",").trim(); Settings.stookLat = p.lat; Settings.stookLon = p.lon; Settings.stookPc4 = p.pc4 ?: ""
        zoek = ""; gevonden = emptyList()
        // The server knows the postcode of a spot: take its postcode and place.
        scope.launch { Api.stookwijzer("lat=%.4f&lon=%.4f".format(java.util.Locale.US, p.lat, p.lon))?.let { s -> s.pc4?.let { Settings.stookPc4 = it } } }
    }
    Scaffold(containerColor = MaterialTheme.colorScheme.background, topBar = { BackBar(tr("Stookwijzer", "Wood burning advice"), nav) }) { pad ->
        Column(Modifier.padding(pad).fillMaxSize().verticalScroll(rememberScrollState()).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            SectionCard {
                SwitchRow(tr("Stookwijzer", "Wood burning advice"), tr("Een melding als het stookadvies voor je plaats verandert", "A notification when the wood burning advice for your place changes"), Settings.stookAan) { Settings.stookAan = it }
            }
            Text(tr("PLAATS", "PLACE"), color = Muted, fontSize = 11.sp, fontWeight = FontWeight.Bold)
            SectionCard {
                Text(if (Settings.stookHeeftPlek) listOfNotNull(Settings.stookPlaats.ifBlank { null }, Settings.stookPc4.ifBlank { null }).joinToString(" · ").ifBlank { tr("Mijn locatie", "My location") } else tr("Nog geen plaats gekozen", "No place chosen yet"),
                    fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                OutlinedTextField(zoek, { zoek = it }, singleLine = true, placeholder = { Text(tr("Zoek een plaats of postcode", "Search a place or postcode")) },
                    leadingIcon = { Icon(Icons.Filled.Search, null) }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp))
                gevonden.forEach { p ->
                    Row(Modifier.fillMaxWidth().clickable { kies(p) }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.Place, null, tint = Muted, modifier = Modifier.size(18.dp)); Spacer(Modifier.width(8.dp)); Text(p.naam, fontSize = 14.sp)
                    }
                }
                TextButton(onClick = {
                    updateLocation(ctx)
                    if (Settings.currentLat != 0.0) {
                        Settings.stookLat = Settings.currentLat; Settings.stookLon = Settings.currentLon; Settings.stookPc4 = ""; Settings.stookPlaats = ""
                        scope.launch { Api.stookwijzer("lat=%.4f&lon=%.4f".format(java.util.Locale.US, Settings.currentLat, Settings.currentLon))?.let { s ->
                            s.pc4?.let { Settings.stookPc4 = it }; Settings.stookPlaats = s.plaats ?: s.gemeente ?: "" } }
                    }
                }) { Icon(Icons.Filled.MyLocation, null); Spacer(Modifier.width(6.dp)); Text(tr("Mijn locatie", "My location")) }
            }
            Text(tr("MELDING VANAF", "NOTIFY FROM"), color = Muted, fontSize = 11.sp, fontWeight = FontWeight.Bold)
            SectionCard {
                listOf("oranje" to tr("Code oranje", "Code orange"), "rood" to tr("Code rood", "Code red")).forEach { (k, naam) ->
                    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable { Settings.stookVanaf = k }.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(14.dp).clip(CircleShape).background(Stookwijzer.kleur(k)))
                        Spacer(Modifier.width(12.dp)); Text(naam, fontSize = 15.sp, modifier = Modifier.weight(1f))
                        if (Settings.stookVanaf == k) Icon(Icons.Filled.Check, null, tint = MaterialTheme.colorScheme.primary)
                    }
                }
                SwitchRow(tr("Ook als het advies weer geel is", "Also when the advice is yellow again"), checked = Settings.stookOpgeheven) { Settings.stookOpgeheven = it }
            }
            StookData.hier?.let { s -> SectionCard { StookAdviesInhoud(s) } }
            Text(tr("Het stookadvies van het RIVM geldt per postcode en loopt in blokken van 6 uur, met de verwachting voor het weer en de luchtkwaliteit. Je krijgt hooguit één melding per blok.",
                "The RIVM wood burning advice applies per postcode and runs in blocks of 6 hours, with the forecast for weather and air quality. You get at most one notification per block."), color = Muted, fontSize = 12.sp)
        }
    }
}

/** Compact card at the top of Actueel: "Stookwijzer Apeldoorn: code oranje" with the 6-hour blocks. */
@Composable
fun StookwijzerKaartje(s: Stookwijzer, onClick: () -> Unit) {
    Surface(shape = RoundedCornerShape(18.dp), color = MaterialTheme.colorScheme.surface, modifier = Modifier.fillMaxWidth().clickable(onClick = onClick)) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(30.dp).clip(RoundedCornerShape(8.dp)).background(Color(0xFFF08C00)), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.Fireplace, null, tint = Color.White, modifier = Modifier.size(18.dp))
                }
                Spacer(Modifier.width(10.dp))
                Text(tr("Stookwijzer ${s.naam}: ", "Wood burning ${s.naam}: ") + Stookwijzer.codeNaam(s.advies?.code), fontSize = 15.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                StookPil(s.advies?.code)
            }
            if (s.verwachting.isNotEmpty()) StookBlokken(s.verwachting)
        }
    }
}

/** Sheet for a postcode area tapped on the map: the advice there. */
@Composable
fun StookwijzerVel(pc4: String) {
    var s by remember(pc4) { mutableStateOf<Stookwijzer?>(null) }
    var klaar by remember(pc4) { mutableStateOf(false) }
    LaunchedEffect(pc4) { s = Api.stookwijzer("pc4=$pc4"); klaar = true }
    Column(Modifier.fillMaxWidth().padding(horizontal = 22.dp).padding(bottom = 28.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(tr("Stookwijzer", "Wood burning advice"), color = Muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        val x = s
        when {
            x != null && x.beschikbaar -> StookAdviesInhoud(x)
            !klaar -> LinearProgressIndicator(Modifier.fillMaxWidth())
            else -> Text(tr("Het advies voor postcode $pc4 is nu niet op te halen.", "The advice for postcode $pc4 cannot be loaded right now."), color = Muted)
        }
    }
}

/** "16:00–22:00" from a period (local time). */
fun stookTijdvak(van: String?, tot: String?): String? {
    val a = parseInstant(van) ?: return null; val b = parseInstant(tot) ?: return null
    return Fmt.time(a) + "–" + Fmt.time(b)
}

/** "Stookwijzer Apeldoorn: code oranje". */
fun stookTitel(s: Stookwijzer) = tr("Stookwijzer ${s.naam}: ", "Wood burning ${s.naam}: ") + Stookwijzer.codeNaam(s.advies?.code)

/** The period now ("16:00–22:00"), plus the next block that is orange or red too ("ook morgen 06:00–12:00"), as iOS. */
fun stookPeriodes(s: Stookwijzer): String {
    val nu = s.verwachting.firstOrNull()?.let { stookTijdvak(it.van, it.tot) } ?: stookTijdvak(s.advies?.geldigVan, s.advies?.geldigTot)
    val ook = s.verwachting.drop(1).firstOrNull { it.code == "oranje" || it.code == "rood" }?.let { b ->
        val van = b.vanAt ?: return@let null; val tot = b.totAt ?: return@let null
        val d = van.atZone(nl.lrvdlinden.aalerts.ZONE).toLocalDate(); val vandaag = java.time.LocalDate.now(nl.lrvdlinden.aalerts.ZONE)
        val dag = when (d) { vandaag -> tr("vandaag", "today"); vandaag.plusDays(1) -> tr("morgen", "tomorrow")
            else -> java.time.format.DateTimeFormatter.ofPattern("EEEE", if (nl.lrvdlinden.aalerts.isDutch) java.util.Locale("nl", "NL") else java.util.Locale.UK).format(d) }
        tr("ook $dag ${Fmt.time(van)}–${Fmt.time(tot)}", "also $dag ${Fmt.time(van)}–${Fmt.time(tot)}")
    }
    return listOfNotNull(nu, ook).joinToString(" · ")
}

@Composable
private fun StookIcoon(size: androidx.compose.ui.unit.Dp) {
    Box(Modifier.size(size).clip(RoundedCornerShape(size * 0.26f)).background(Color(0xFFF08C00)), contentAlignment = Alignment.Center) {
        Icon(Icons.Filled.Fireplace, null, tint = Color.White, modifier = Modifier.size(size * 0.6f))
    }
}

/** Bar above the pager at code orange or red, in the colour of the code (as KnmiBar). */
@Composable
fun StookBalk(s: Stookwijzer, onClick: () -> Unit) {
    val kleur = Stookwijzer.kleur(s.advies?.code)
    Row(Modifier.padding(horizontal = 16.dp, vertical = 6.dp).fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(kleur).clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Filled.Fireplace, null, tint = Color.White, modifier = Modifier.size(22.dp))
        Spacer(Modifier.width(8.dp))
        Column(Modifier.weight(1f)) {
            Text(stookTitel(s), color = Color.White, fontWeight = FontWeight.Bold, fontSize = 14.sp)
            Text(stookPeriodes(s), color = Color.White.copy(alpha = 0.85f), fontSize = 12.sp)
        }
        Icon(Icons.Filled.ChevronRight, null, tint = Color.White)
    }
}

/** Row in Alle waarschuwingen (as WaarschuwingRow). */
@Composable
fun StookRij(s: Stookwijzer, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.Top) {
        StookIcoon(40.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) { StookPil(s.advies?.code); Spacer(Modifier.width(6.dp)); Tag(tr("Actief", "Active"), Color(0xFF16A34A), Color.White) }
            Text(stookTitel(s), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
            Text(stookPeriodes(s), color = Muted, fontSize = 13.sp)
        }
    }
}

/** Detail of the Stookwijzer warning: the advice with the forecast and the link to atlasleefomgeving.nl. */
@Composable
fun StookwijzerDetailScreen(nav: Nav) {
    LaunchedEffect(Unit) { StookData.laadAdvies(force = true) }
    Scaffold(containerColor = MaterialTheme.colorScheme.background, topBar = { BackBar(tr("Stookwijzer", "Wood burning advice"), nav) }) { pad ->
        Column(Modifier.padding(pad).fillMaxSize().verticalScroll(rememberScrollState()).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            val s = StookData.advies
            if (s == null) Box(Modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            else {
                SectionCard { StookAdviesInhoud(s) }
                SectionCard {
                    listOf("geel", "oranje", "rood").forEach { c ->
                        Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.Top) {
                            StookPil(c); Spacer(Modifier.width(12.dp)); Text(Stookwijzer.uitleg(c), color = Muted, fontSize = 13.sp, modifier = Modifier.weight(1f))
                        }
                    }
                }
                TextButton(onClick = { nav.open("stookwijzer-instellingen") }) { Text(tr("Plaats en meldingen wijzigen", "Change place and notifications")) }
            }
        }
    }
}
