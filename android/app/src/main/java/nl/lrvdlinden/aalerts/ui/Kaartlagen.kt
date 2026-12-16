package nl.lrvdlinden.aalerts.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import nl.lrvdlinden.aalerts.Fmt
import nl.lrvdlinden.aalerts.R
import nl.lrvdlinden.aalerts.data.*
import nl.lrvdlinden.aalerts.tr

// 2.1.1 (deel 3): Kaartlagen in groups with a coloured tile, "Aan/Uit ›" and a screen per layer (same as iOS).

/** The icon of a kind of station: our service icon in white on its colour, or the tile/badge itself (KNRM, bases, bridges). */
@Composable
fun PostIcoon(soort: String, size: Dp = 34.dp, open: Boolean = false) {
    Box(Modifier.size(size)) {
        val kleur = PostSoort.tegelKleur(soort)
        if (kleur != null) {
            Box(Modifier.matchParentSize().clip(RoundedCornerShape(size * 0.24f)).background(Color(kleur)), contentAlignment = Alignment.Center) {
                Image(painterResource(PostSoort.icoon(soort)), null, Modifier.size(size * 0.66f), colorFilter = ColorFilter.tint(Color.White))
            }
        } else Image(painterResource(PostSoort.icoon(soort)), null, Modifier.matchParentSize())
        if (open) Box(Modifier.align(Alignment.TopEnd).size(size * 0.34f).clip(CircleShape).background(Color.White).padding(size * 0.04f).clip(CircleShape).background(Color(0xFFE5383B)))
    }
}

/** Coloured tile with a white symbol, in front of every row of the main screen. */
@Composable
private fun Tegel(kleur: Color, icon: ImageVector) {
    Box(Modifier.size(32.dp).clip(RoundedCornerShape(8.dp)).background(kleur), contentAlignment = Alignment.Center) {
        Icon(icon, null, tint = Color.White, modifier = Modifier.size(20.dp))
    }
}

@Composable
private fun TegelBeeld(res: Int) { Image(painterResource(res), null, Modifier.size(32.dp)) }

@Composable
private fun Groep(titel: String, content: @Composable ColumnScope.() -> Unit) {
    Text(titel, color = Muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 4.dp, top = 14.dp, bottom = 6.dp))
    Surface(shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.surface) { Column(Modifier.padding(horizontal = 12.dp, vertical = 2.dp), content = content) }
}

@Composable
private fun LaagRij(titel: String, sub: String? = null, waarde: String, tegel: @Composable () -> Unit, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
        tegel()
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(titel, fontSize = 16.sp)
            sub?.let { Text(it, color = Muted, fontSize = 12.sp, maxLines = 2) }
        }
        Text(waarde, color = Muted, fontSize = 14.sp)
        Icon(Icons.Filled.ChevronRight, null, tint = Muted)
    }
}

private fun aanUit(aan: Boolean) = if (aan) tr("Aan", "On") else tr("Uit", "Off")
private fun laagAan(k: KaartLaag) = k.key in Settings.kaartLagen
private fun zetLaag(k: KaartLaag, aan: Boolean) { Settings.kaartLagen = if (aan) Settings.kaartLagen + k.key else Settings.kaartLagen - k.key }

/** Waarschuwingen on the map: the four sources (AMBER covers AMBER Alert and Vermist Kind Alert). */
private val BRONNEN get() = listOf("nlalert" to "NL-Alert", "burgernet" to "Burgernet", "amber" to tr("AMBER en Vermist Kind", "AMBER and Missing Child"), "vnog" to "VNOG")
/** Kinds of the layer Wegen (title, subtitle, icon). */
private val WEG_SOORTEN get() = listOf(
    Triple("ongeval", tr("Ongevallen", "Accidents"), tr("Ongevallen op de weg", "Accidents on the road")),
    Triple("pech", tr("Pech en obstakels", "Breakdowns and obstacles"), tr("Pech en voorwerpen op de weg", "Breakdowns and objects on the road")),
    Triple("afsluiting", tr("Afsluitingen", "Closures"), tr("Afgesloten wegen en rijstroken", "Closed roads and lanes")),
    Triple("file", tr("Files", "Traffic jams"), tr("Langzaam en stilstaand verkeer", "Slow and stationary traffic")),
    Triple("werk", tr("Werkzaamheden", "Roadworks"), tr("Wegwerkzaamheden, als gestreepte lijn", "Roadworks, as a dashed line")),
    Triple("omleiding", tr("Omleidingen", "Detours"), tr("Omleidingsroutes", "Detour routes")),
)

/** Is a warning shown on the map under the source switches of the layer Waarschuwingen? */
fun kaartBronAan(bron: String): Boolean = (if (bron == "vermistkind") "amber" else bron) !in Settings.kaartBronnenUit

/** Kaartlagen: the main screen and a screen per layer, inside the sheet on the map. */
@Composable
fun KaartlagenBlad(nav: Nav, radar: RadarInfo?, onSluit: () -> Unit) {
    var scherm by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { KaartData.laadPosten(); if (KaartData.natuurbrand == null) KaartData.laadNatuurbrand(); if (KaartData.bliksem == null) KaartData.laadBliksem() }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 32.dp)) {
        Box(Modifier.fillMaxWidth().padding(bottom = 4.dp)) {
            if (scherm != null) IconButton(onClick = { scherm = null }, modifier = Modifier.align(Alignment.CenterStart)) { Icon(Icons.AutoMirrored.Filled.ArrowBack, tr("Terug", "Back")) }
            Column(Modifier.align(Alignment.Center).padding(horizontal = 48.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(schermTitel(scherm), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, maxLines = 1)
                schermSub(scherm)?.let { Text(it, color = Muted, fontSize = 12.sp) }
            }
        }
        when (scherm) {
            null -> Hoofdscherm(radar) { scherm = it }
            "meldingen" -> SchakelScherm(KaartLaag.MELDINGEN, tr("Toon P2000-meldingen", "Show P2000 alerts"),
                tr("Meldingen van brandweer, ambulance, politie en de traumahelikopter, met je filters.", "Alerts of the fire service, ambulance, police and the trauma helicopter, with your filters."))
            "waarschuwingen" -> {
                Kaart { SwitchRow(tr("Toon waarschuwingen", "Show warnings"), checked = laagAan(KaartLaag.WAARSCHUWINGEN)) { zetLaag(KaartLaag.WAARSCHUWINGEN, it) } }
                if (laagAan(KaartLaag.WAARSCHUWINGEN)) {
                    Kopje(tr("Tonen", "Show"))
                    Kaart {
                        BRONNEN.forEach { (k, naam) ->
                            Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                                Image(painterResource(when (k) { "nlalert" -> R.drawable.icon_nlalert; "burgernet" -> R.drawable.icon_burgernet; "amber" -> R.drawable.icon_amber; else -> R.drawable.icon_vnog }), null, Modifier.size(30.dp))
                                Spacer(Modifier.width(12.dp))
                                Text(naam, fontSize = 15.sp, modifier = Modifier.weight(1f))
                                Switch(checked = k !in Settings.kaartBronnenUit, onCheckedChange = { Settings.kaartBronnenUit = Settings.kaartBronnenUit.toggle(k) })
                            }
                        }
                    }
                }
                Voetje(tr("Gebieden en plekken van waarschuwingen op de kaart. Welke waarschuwingen je als pushmelding krijgt, kies je bij Instellingen › Waarschuwingen.", "Areas and spots of warnings on the map. Which warnings you get as a notification, you choose in Settings › Warnings."))
            }
            "luchtvaart" -> {
                Kaart { SwitchRow(tr("Toon luchtvaart", "Show aviation"), checked = laagAan(KaartLaag.HELIKOPTERS)) { zetLaag(KaartLaag.HELIKOPTERS, it) } }
                Voetje(tr("Helikopters en vliegtuigen boven Nederland, live op de kaart.", "Helicopters and aircraft above the Netherlands, live on the map."))
                if (laagAan(KaartLaag.HELIKOPTERS)) {
                    Kopje(tr("Wat wil je zien?", "What do you want to see?"))
                    val alle = Store.helikopters + Store.luchtAlle
                    LaunchedEffect(Unit) { Store.refreshLuchtAlle() }
                    Kaart {
                        LUCHT_SOORTEN.forEach { (k, naam, img) ->
                            val n = alle.count { it.keuzeSoort == k && !it.opGrond }
                            Row(Modifier.fillMaxWidth().clickable { Settings.luchtSoorten = Settings.luchtSoorten.toggle(k) }.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                                Image(painterResource(img), null, Modifier.width(64.dp).height(26.dp))
                                Spacer(Modifier.width(10.dp)); Text(naam, Modifier.weight(1f), fontSize = 15.sp)
                                if (n > 0) Text("$n", fontWeight = FontWeight.Bold, fontSize = 13.sp, color = Muted, modifier = Modifier.padding(end = 6.dp))
                                Switch(checked = k in Settings.luchtSoorten, onCheckedChange = { Settings.luchtSoorten = Settings.luchtSoorten.toggle(k) })
                            }
                        }
                    }
                    // Now in the air: the trauma and police helicopters, a Lifeliner with its number (as iOS).
                    Kopje(tr("Nu in de lucht", "In the air now"))
                    val inDeLucht = Store.helikopters.filter { !it.opGrond && (it.isTrauma || it.soort == "politie") }
                    Kaart {
                        if (inDeLucht.isEmpty()) Text(tr("Er is nu geen trauma- of politiehelikopter in de lucht.", "There is no trauma or police helicopter in the air right now."), color = Muted, fontSize = 13.sp, modifier = Modifier.padding(vertical = 8.dp))
                        inDeLucht.forEach { h ->
                            Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                                Image(painterResource(h.afbeelding), null, Modifier.width(56.dp).height(22.dp))
                                Spacer(Modifier.width(10.dp))
                                Column(Modifier.weight(1f)) { Text(h.kaartNaam, fontSize = 15.sp, fontWeight = FontWeight.SemiBold); Text(h.kaartOndertitel, color = Muted, fontSize = 12.sp) }
                            }
                        }
                    }
                    Kaart { NavRow(tr("Kaart en helikopters", "Map and helicopters"), tr("Routespoor, grootte, eenheden, prestatiemodus", "Route trail, size, units, performance mode")) { onSluit(); nav.open("kaartweergave") } }
                }
            }
            "wegen" -> {
                Kaart { SwitchRow(tr("Toon wegen", "Show roads"), checked = laagAan(KaartLaag.VERKEER)) { zetLaag(KaartLaag.VERKEER, it) } }
                if (laagAan(KaartLaag.VERKEER)) {
                    Kopje(tr("Gebied", "Area"))
                    RegioOfNLKeuze(KaartLaag.VERKEER_NL.key in Settings.kaartLagen) { nl -> Settings.kaartLagen = if (nl) Settings.kaartLagen + KaartLaag.VERKEER_NL.key else Settings.kaartLagen - KaartLaag.VERKEER_NL.key }
                    Kopje(tr("Tonen", "Show"))
                    Kaart {
                        WEG_SOORTEN.forEach { (k, titel, sub) ->
                            IcoonSchakelaar(wegIcoon(k), titel, sub, k !in Settings.wegSoortenUit) { Settings.wegSoortenUit = Settings.wegSoortenUit.toggle(k) }
                        }
                    }
                    Kopje(tr("Snelwegbeeld", "Motorway view"))
                    Kaart {
                        IcoonSchakelaar(wegIcoon("matrix"), tr("Matrixborden en tekst", "Matrix and text signs"), null, "matrix" !in Settings.wegBeeldUit) { Settings.wegBeeldUit = Settings.wegBeeldUit.toggle("matrix") }
                        IcoonSchakelaar(wegIcoon("hectometer"), tr("Hectometerpalen", "Hectometre posts"), null, "hectometer" !in Settings.wegBeeldUit) { Settings.wegBeeldUit = Settings.wegBeeldUit.toggle("hectometer") }
                    }
                }
                Voetje(tr("Elke minuut bijgewerkt. Tik op een melding voor de details. Bron: NDW.", "Updated every minute. Tap an item for the details. Source: NDW."))
            }
            "flitsers" -> {
                Kaart { IcoonSchakelaar(wegIcoon("flitser"), tr("Toon flitsers", "Show speed cameras"), null, laagAan(KaartLaag.FLITSERS)) { zetLaag(KaartLaag.FLITSERS, !laagAan(KaartLaag.FLITSERS)) } }
                Voetje(tr("Vaste flitsers en trajectcontroles uit OpenStreetMap. Mobiele controles staan in geen enkele open bron.", "Fixed speed cameras and average speed checks from OpenStreetMap. Mobile checks are not in any open source."))
            }
            "regios" -> {
                Kaart { SwitchRow(tr("Toon veiligheidsregio's", "Show safety regions"), checked = laagAan(KaartLaag.VEILIGHEIDSREGIOS)) { zetLaag(KaartLaag.VEILIGHEIDSREGIOS, it) } }
                if (laagAan(KaartLaag.VEILIGHEIDSREGIOS)) Kaart {
                    NavRow(tr("Regio-indeling", "Region layout"), if (Settings.regiosUit.isEmpty()) tr("Alle regio's", "All regions") else tr("${25 - Settings.regiosUit.size} van 25 regio's", "${25 - Settings.regiosUit.size} of 25 regions")) { onSluit(); nav.open("regio-indeling") }
                }
                Voetje(tr("De grenzen van de 25 veiligheidsregio's, elk in een eigen kleur.", "The borders of the 25 safety regions, each in its own colour."))
            }
            "werkgebied" -> SchakelScherm(KaartLaag.WERKGEBIED, tr("Toon grens werkgebied", "Show working area border"),
                tr("De grens van de gemeente Apeldoorn en Teuge, het werkgebied van A-Alerts.", "The border of the municipality of Apeldoorn and Teuge, the working area of A-Alerts."))
            "ziekenhuizen" -> SchakelScherm(KaartLaag.ZIEKENHUIZEN, tr("Toon ziekenhuizen", "Show hospitals"),
                tr("Ziekenhuizen met een spoedeisende hulp, een helipad of een traumacentrum. Tik op een ziekenhuis om te zien welke helikopter er waarschijnlijk heen vliegt.", "Hospitals with an emergency department, a helipad or a trauma centre. Tap a hospital to see which helicopter is probably flying there."))
            "posten" -> {
                val soorten = PostSoort.ALLE.filter { KaartData.heeftSoort(it) }
                Kaart { SwitchRow(tr("Alle posten", "All stations"), checked = soorten.all { it in Settings.postSoorten }) { aan -> Settings.postSoorten = if (aan) soorten.toSet() else emptySet() } }
                Kopje(tr("Kies posten", "Choose stations"))
                Kaart {
                    soorten.forEach { s ->
                        Row(Modifier.fillMaxWidth().clickable { Settings.postSoorten = Settings.postSoorten.toggle(s) }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                            PostIcoon(s, 34.dp)
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text(PostSoort.naam(s), fontSize = 15.sp)
                                if (s == "bruggen") Text(tr("Beweegbare bruggen, open of dicht", "Movable bridges, open or closed"), color = Muted, fontSize = 12.sp)
                            }
                            Switch(checked = s in Settings.postSoorten, onCheckedChange = { Settings.postSoorten = Settings.postSoorten.toggle(s) })
                        }
                    }
                }
                Voetje(tr("De posten staan op de kaart als je ver genoeg inzoomt; helikopterbases altijd. Tik op een post voor de cijfers, de laatste inzetten, de voertuigen en de capcodes. Bron: OpenStreetMap; bruggen open of dicht: NDW.",
                    "The stations show on the map when you zoom in far enough; helicopter bases always. Tap a station for the figures, the latest call-outs, the vehicles and the capcodes. Source: OpenStreetMap; bridges open or closed: NDW."))
            }
            "natuurbrand" -> {
                val nb = KaartData.natuurbrand
                Kaart { IcoonSchakelaarVector(Color(0xFFF08C00), Icons.Filled.LocalFireDepartment, tr("Natuurbrandrisico", "Wildfire risk"), laagAan(KaartLaag.NATUURBRAND)) { zetLaag(KaartLaag.NATUURBRAND, it) } }
                nb?.regios?.firstOrNull { it.nr == 6 }?.let { r -> Voetje(tr("Nu: ${r.naam} fase ${r.fase}", "Now: ${r.naam} phase ${r.fase}")) }
                Kopje(tr("De fases", "The phases"))
                Kaart {
                    (1..3).forEach { f ->
                        Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.Top) {
                            FaseBadge(f)
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text(Natuurbrand.titel(f), fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                                Text(Natuurbrand.uitleg(f), color = Muted, fontSize = 13.sp)
                            }
                        }
                    }
                }
                Voetje(tr("Elke veiligheidsregio krijgt een label met de fase; regio's in fase 2 en 3 worden ingekleurd. Tik op een label voor wat je kunt doen. Elk uur bijgewerkt. Bron: brandweer.",
                    "Every safety region gets a label with its phase; regions in phase 2 and 3 are coloured in. Tap a label for what you can do. Updated every hour. Source: fire service."))
                nb?.link?.let { BronLink(tr("Brandweer: natuurbrandrisico", "Fire service: wildfire risk"), it) }
            }
            "knmi" -> {
                Kaart { IcoonSchakelaarVector(Color(0xFFF59E0B), Icons.Filled.Cloud, tr("KNMI-weerwaarschuwingen", "KNMI weather warnings"), laagAan(KaartLaag.KNMI)) { zetLaag(KaartLaag.KNMI, it) } }
                Voetje(tr("Gebieden met een weerwaarschuwing in de kleur van de code. Wat nog moet ingaan staat lichter en gestippeld. Bron: KNMI.", "Areas with a weather warning in the colour of the code. What has yet to start is lighter and dotted. Source: KNMI."))
                if (laagAan(KaartLaag.KNMI)) {
                    Kopje(tr("Gebied", "Area"))
                    RegioOfNLKeuze(KaartLaag.KNMI_NL.key in Settings.kaartLagen) { nl -> Settings.kaartLagen = if (nl) Settings.kaartLagen + KaartLaag.KNMI_NL.key else Settings.kaartLagen - KaartLaag.KNMI_NL.key }
                }
                Kopje(tr("Nu en verwacht", "Now and expected"))
                val knmi = if (KaartLaag.KNMI_NL.key in Settings.kaartLagen) Store.weerNL.map { it.niveau } else Store.waarschuwingen.filter { it.bron == "knmi" && !it.isBeeindigd }.map { it.niveau ?: "yellow" }
                Kaart {
                    listOf("yellow" to tr("Code geel", "Code yellow"), "orange" to tr("Code oranje", "Code orange"), "red" to tr("Code rood", "Code red")).forEach { (c, naam) ->
                        Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.size(12.dp).clip(CircleShape).background(Waarschuwing.codeColor(c)))
                            Spacer(Modifier.width(12.dp)); Text(naam, fontSize = 15.sp, modifier = Modifier.weight(1f))
                            Text("${knmi.count { it == c }}", color = Muted, fontSize = 15.sp)
                        }
                    }
                }
            }
            "radar" -> {
                Kaart { IcoonSchakelaarVector(Color(0xFF1E88E5), Icons.Filled.Umbrella, tr("Neerslagradar", "Precipitation radar"), laagAan(KaartLaag.BUIENRADAR)) { zetLaag(KaartLaag.BUIENRADAR, it) } }
                parseInstant(radar?.tijd)?.let { Voetje(tr("Radarbeeld van ", "Radar picture of ") + Fmt.time(it)) }
                if (radar?.beschikbaar == false) Voetje(tr("De neerslagradar is nu niet beschikbaar.", "The precipitation radar is not available right now."))
                Kopje(tr("Neerslag per uur", "Precipitation per hour"))
                Kaart {
                    Box(Modifier.fillMaxWidth().height(10.dp).clip(RoundedCornerShape(5.dp)).background(Brush.horizontalGradient(listOf(Color(0xFFCFE8FF), Color(0xFF5AA9F2), Color(0xFF2A6FDB), Color(0xFF1A2A9C)))))
                    Row(Modifier.fillMaxWidth().padding(top = 4.dp, bottom = 4.dp), horizontalArrangement = Arrangement.SpaceBetween) {
                        listOf("0,1", "1", "5", "20", tr("100 mm/u", "100 mm/h")).forEach { Text(it, color = Muted, fontSize = 12.sp) }
                    }
                }
                Voetje(tr("Radarbeeld van het KNMI, elke 5 minuten bijgewerkt. Met de tijdbalk onder de kaart speel je het afgelopen uur af en de verwachting voor het komende uur. Zet ook Bliksem aan om te zien in welke buien het onweert.",
                    "Radar picture of the KNMI, updated every 5 minutes. With the time bar below the map you play back the past hour and the forecast for the next hour. Also turn on Lightning to see which showers have thunder."))
                BronLink(tr("KNMI neerslagradar", "KNMI precipitation radar"), "https://www.knmi.nl/nederland-nu/weer/waarnemingen")
            }
            "stookwijzer" -> {
                LaunchedEffect(Unit) { StookData.laadHier() }
                Kaart { IcoonSchakelaarVector(Color(0xFFF08C00), Icons.Filled.Fireplace, tr("Stookwijzer", "Wood burning advice"), laagAan(KaartLaag.STOOKWIJZER)) { zetLaag(KaartLaag.STOOKWIJZER, it) } }
                StookData.hier?.let { s -> Voetje(tr("Nu voor ${s.naam}: ", "Now for ${s.naam}: ") + Stookwijzer.codeNaam(s.advies?.code)) }
                Kopje(tr("De codes", "The codes"))
                Kaart {
                    listOf("geel", "oranje", "rood").forEach { c ->
                        Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.Top) {
                            StookPil(c); Spacer(Modifier.width(12.dp)); Text(Stookwijzer.uitleg(c), color = Muted, fontSize = 13.sp, modifier = Modifier.weight(1f))
                        }
                    }
                }
                Voetje(tr("Postcodegebieden met code oranje of rood kleuren op de kaart; geel staat er niet op. Tik op een gebied voor het advies en de verwachting per 6 uur. Elk half uur bijgewerkt. Bron: RIVM.",
                    "Postcode areas with code orange or red are coloured on the map; yellow is not shown. Tap an area for the advice and the forecast per 6 hours. Updated every half hour. Source: RIVM."))
                BronLink(tr("RIVM Stookwijzer", "RIVM wood burning advice"), "https://www.atlasleefomgeving.nl/stookwijzer")
            }
            "bliksem" -> {
                val bl = KaartData.bliksem
                Kaart { IcoonSchakelaarVector(Color(0xFFF5C518), Icons.Filled.Bolt, tr("Bliksem", "Lightning"), laagAan(KaartLaag.BLIKSEM)) { zetLaag(KaartLaag.BLIKSEM, it) } }
                val van = parseInstant(bl?.van); val tot = parseInstant(bl?.tot)
                if (van != null && tot != null) Voetje(tr("Ontladingen van ${Fmt.time(van)} tot ${Fmt.time(tot)}", "Discharges from ${Fmt.time(van)} to ${Fmt.time(tot)}"))
                Kopje(tr("Hoe oud de ontladingen zijn", "How old the discharges are"))
                Kaart {
                    Box(Modifier.fillMaxWidth().height(10.dp).clip(RoundedCornerShape(5.dp)).background(Brush.horizontalGradient(listOf(Color(Bliksem.kleur(0)), Color(Bliksem.kleur(15)), Color(Bliksem.kleur(30))))))
                    Row(Modifier.fillMaxWidth().padding(top = 4.dp, bottom = 4.dp), horizontalArrangement = Arrangement.SpaceBetween) {
                        listOf(tr("Nieuwst", "Newest"), "15 min", tr("30 min eerder", "30 min earlier")).forEach { Text(it, color = Muted, fontSize = 12.sp) }
                    }
                }
                Voetje(tr("Vlakjes van ongeveer 2 bij 2 km waar de satelliet in 5 minuten minstens één ontlading zag. Rood is het nieuwst, geel ouder: zo zie je welke kant de bui op trekt. Loopt ongeveer 10 minuten achter.",
                    "Squares of about 2 by 2 km where the satellite saw at least one discharge within 5 minutes. Red is the newest, yellow older: so you see which way the shower moves. About 10 minutes behind."))
                BronLink(tr("EUMETSAT (satelliet)", "EUMETSAT (satellite)"), "https://www.eumetsat.int/mtg-lightning-imager")
            }
        }
    }
}

private fun schermTitel(s: String?) = when (s) {
    null -> tr("Kaartlagen", "Map layers"); "meldingen" -> tr("P2000-meldingen", "P2000 alerts"); "waarschuwingen" -> tr("Waarschuwingen", "Warnings")
    "luchtvaart" -> tr("Luchtvaart", "Aviation"); "wegen" -> tr("Wegen", "Roads"); "flitsers" -> tr("Flitsers", "Speed cameras")
    "regios" -> tr("Veiligheidsregio's", "Safety regions"); "werkgebied" -> tr("Grens werkgebied", "Working area border"); "posten" -> tr("Posten", "Stations")
    "natuurbrand" -> tr("Natuurbrandrisico", "Wildfire risk"); "ziekenhuizen" -> tr("Ziekenhuizen", "Hospitals"); "knmi" -> tr("KNMI-weer", "KNMI weather")
    "radar" -> tr("Neerslagradar", "Precipitation radar"); "stookwijzer" -> tr("Stookwijzer", "Wood burning advice"); else -> tr("Bliksem", "Lightning")
}
private fun schermSub(s: String?) = when (s) {
    null -> tr("Kies wat je op de kaart ziet", "Choose what you see on the map"); "wegen" -> tr("Verkeer op de kaart", "Traffic on the map")
    "luchtvaart" -> tr("Kies welke toestellen je op de kaart ziet", "Choose which aircraft you see on the map"); "regios" -> tr("Bekijk de grenzen van de regio's", "View the borders of the regions")
    else -> null
}

@Composable
private fun Hoofdscherm(radar: RadarInfo?, open: (String) -> Unit) {
    val wegenSub = if (KaartLaag.VERKEER_NL.key in Settings.kaartLagen) tr("Heel Nederland", "All of the Netherlands") else tr("Mijn regio", "My region")
    Groep(tr("Meldingen en alerts", "Alerts")) {
        LaagRij(tr("P2000-meldingen", "P2000 alerts"), null, aanUit(laagAan(KaartLaag.MELDINGEN)), { TegelBeeld(R.drawable.tegel_p2000) }) { open("meldingen") }
        val bronnenAan = if (laagAan(KaartLaag.WAARSCHUWINGEN)) BRONNEN.count { it.first !in Settings.kaartBronnenUit } else 0
        LaagRij(tr("Waarschuwingen", "Warnings"), "NL-Alert · Burgernet · AMBER · VNOG", if (bronnenAan == 0) tr("Uit", "Off") else tr("$bronnenAan aan", "$bronnenAan on"),
            { Tegel(Color(0xFFE5383B), Icons.Filled.Warning) }) { open("waarschuwingen") }
    }
    Groep(tr("Verkeer", "Traffic")) {
        LaagRij(tr("Luchtvaart", "Aviation"), null, aanUit(laagAan(KaartLaag.HELIKOPTERS)), {
            // The Lifeliner drawing on a light tile (#eef3f8), as iOS.
            Box(Modifier.size(32.dp).clip(RoundedCornerShape(8.dp)).background(Color(0xFFEEF3F8)), contentAlignment = Alignment.Center) {
                Image(painterResource(R.drawable.heli_lifeliner), null, Modifier.width(30.dp).height(14.dp))
            }
        }) { open("luchtvaart") }
        LaagRij(tr("Wegen", "Roads"), wegenSub, aanUit(laagAan(KaartLaag.VERKEER)), { TegelBeeld(wegIcoon("ongeval")) }) { open("wegen") }
        LaagRij(tr("Flitsers", "Speed cameras"), null, aanUit(laagAan(KaartLaag.FLITSERS)), { TegelBeeld(wegIcoon("flitser")) }) { open("flitsers") }
    }
    Groep(tr("Grenzen en informatie", "Borders and information")) {
        LaagRij(tr("Veiligheidsregio's", "Safety regions"), null, aanUit(laagAan(KaartLaag.VEILIGHEIDSREGIOS)), { TegelBeeld(R.drawable.tegel_veiligheidsregios) }) { open("regios") }
        LaagRij(tr("Grens werkgebied", "Working area border"), null, aanUit(laagAan(KaartLaag.WERKGEBIED)), { Tegel(Color(0xFF6D5BD0), Icons.Filled.CropFree) }) { open("werkgebied") }
        val posten = PostSoort.ALLE.filter { it in Settings.postSoorten && KaartData.heeftSoort(it) }
        LaagRij(tr("Posten", "Stations"), tr("Brandweer · ambulance · politie · KNRM", "Fire · ambulance · police · KNRM"),
            if (posten.isEmpty()) tr("Uit", "Off") else tr("${posten.size} aan", "${posten.size} on"), { Tegel(Color(0xFFB91C1C), Icons.Filled.Home) }) { open("posten") }
        if (KaartData.natuurbrand != null) LaagRij(tr("Natuurbrandrisico", "Wildfire risk"), null, aanUit(laagAan(KaartLaag.NATUURBRAND)), { Tegel(Color(0xFFF08C00), Icons.Filled.LocalFireDepartment) }) { open("natuurbrand") }
        LaagRij(tr("Ziekenhuizen", "Hospitals"), null, aanUit(laagAan(KaartLaag.ZIEKENHUIZEN)), { Tegel(Color(0xFF16A34A), Icons.Filled.LocalHospital) }) { open("ziekenhuizen") }
    }
    Groep(tr("Weer", "Weather")) {
        LaagRij(tr("KNMI-weer", "KNMI weather"), if (KaartLaag.KNMI_NL.key in Settings.kaartLagen) tr("Heel Nederland", "All of the Netherlands") else tr("Mijn regio", "My region"),
            aanUit(laagAan(KaartLaag.KNMI)), { Tegel(Color(0xFFF59E0B), Icons.Filled.Cloud) }) { open("knmi") }
        LaagRij(tr("Neerslagradar", "Precipitation radar"), null, aanUit(laagAan(KaartLaag.BUIENRADAR)), { Tegel(Color(0xFF1E88E5), Icons.Filled.Umbrella) }) { open("radar") }
        if (KaartData.bliksem != null) LaagRij(tr("Bliksem", "Lightning"), null, aanUit(laagAan(KaartLaag.BLIKSEM)), { Tegel(Color(0xFFF5C518), Icons.Filled.Bolt) }) { open("bliksem") }
        LaagRij(tr("Stookwijzer", "Wood burning advice"), null, aanUit(laagAan(KaartLaag.STOOKWIJZER)), { Tegel(Color(0xFFF08C00), Icons.Filled.Fireplace) }) { open("stookwijzer") }
    }
    Text(tr("Kaart: © OpenFreeMap, © OpenMapTiles, © OpenStreetMap. Helikopters: open ADS-B (adsb.lol ODbL, adsb.fi, OpenSky), posities kunnen achterlopen.",
        "Map: © OpenFreeMap, © OpenMapTiles, © OpenStreetMap. Helicopters: open ADS-B (adsb.lol ODbL, adsb.fi, OpenSky), positions may lag."), color = Muted, fontSize = 11.sp, modifier = Modifier.padding(top = 14.dp))
}

@Composable
private fun Kaart(content: @Composable ColumnScope.() -> Unit) {
    Surface(shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.surface, modifier = Modifier.fillMaxWidth().padding(top = 6.dp)) {
        Column(Modifier.padding(horizontal = 14.dp, vertical = 6.dp), content = content)
    }
}

@Composable
private fun Kopje(t: String) { Text(t, color = Muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 4.dp, top = 14.dp, bottom = 2.dp)) }

@Composable
private fun Voetje(t: String) { Text(t, color = Muted, fontSize = 12.sp, modifier = Modifier.padding(start = 4.dp, end = 4.dp, top = 6.dp)) }

@Composable
private fun SchakelScherm(laag: KaartLaag, titel: String, uitleg: String) {
    Kaart { SwitchRow(titel, checked = laagAan(laag)) { zetLaag(laag, it) } }
    Voetje(uitleg)
}

@Composable
private fun IcoonSchakelaar(icoon: Int, titel: String, sub: String?, aan: Boolean, onToggle: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onToggle).padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Image(painterResource(icoon), null, Modifier.size(34.dp))
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) { Text(titel, fontSize = 15.sp); sub?.let { Text(it, color = Muted, fontSize = 12.sp) } }
        Switch(checked = aan, onCheckedChange = { onToggle() })
    }
}

@Composable
private fun IcoonSchakelaarVector(kleur: Color, icon: ImageVector, titel: String, aan: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().clickable { onChange(!aan) }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Tegel(kleur, icon)
        Spacer(Modifier.width(12.dp))
        Text(titel, fontSize = 15.sp, modifier = Modifier.weight(1f))
        Switch(checked = aan, onCheckedChange = onChange)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RegioOfNLKeuze(heelNL: Boolean, onKies: (Boolean) -> Unit) {
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(top = 4.dp)) {
        SegmentedButton(selected = !heelNL, onClick = { onKies(false) }, shape = SegmentedButtonDefaults.itemShape(0, 2)) { Text(tr("Mijn regio", "My region"), fontSize = 13.sp) }
        SegmentedButton(selected = heelNL, onClick = { onKies(true) }, shape = SegmentedButtonDefaults.itemShape(1, 2)) { Text(tr("Heel Nederland", "All of the Netherlands"), fontSize = 13.sp) }
    }
}

/** "Fase 2" on its colour (green, orange, red). */
@Composable
fun FaseBadge(fase: Int) {
    Row(Modifier.clip(RoundedCornerShape(50)).background(Natuurbrand.kleur(fase)).padding(horizontal = 9.dp, vertical = 3.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Filled.LocalFireDepartment, null, tint = Color.White, modifier = Modifier.size(12.dp))
        Spacer(Modifier.width(4.dp))
        Text(tr("Fase $fase", "Phase $fase"), color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
    }
}

@Composable
private fun BronLink(tekst: String, url: String) {
    val ctx = LocalContext.current
    Kopje(tr("Bron", "Source"))
    Kaart {
        Row(Modifier.fillMaxWidth().clickable { runCatching { ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(url))) } }.padding(vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.AutoMirrored.Filled.OpenInNew, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(10.dp)); Text(tekst, color = MaterialTheme.colorScheme.primary, fontSize = 15.sp)
        }
    }
}

// ------------------------------------------------------------------ 2.1.1 map: filter, floating buttons, legend, options

/** The time window of "Filter kaart" (from, until in ms): hours back, or -1 today, -2 yesterday. */
fun kaartVenster(periode: Int): Pair<Long, Long> {
    val zone = nl.lrvdlinden.aalerts.ZONE
    val vandaag = java.time.LocalDate.now(zone).atStartOfDay(zone).toInstant().toEpochMilli()
    return when (periode) {
        -1 -> vandaag to Long.MAX_VALUE
        -2 -> (vandaag - 86_400_000L) to vandaag
        else -> (System.currentTimeMillis() - periode * 3600_000L) to Long.MAX_VALUE
    }
}

/** Map-only filter: services (KNRM and bridge alerts by their subservice) and priority. */
fun kaartFilterOk(m: Melding): Boolean {
    if (m.icoonKey in Settings.kaartDienstenUit) return false
    return when (Settings.kaartPrioriteit) { "spoed" -> m.isUrgent; "geen" -> !m.isUrgent; else -> true }
}

private val KAART_DIENSTEN get() = listOf(
    Triple("brandweer", tr("Brandweer", "Fire"), 0xFFE30613), Triple("ambulance", tr("Ambulance", "Ambulance"), 0xFFE6B800),
    Triple("politie", tr("Politie", "Police"), 0xFF1F3C88), Triple("traumaheli", tr("Traumaheli", "Trauma heli"), 0xFF9333EA),
    Triple("knrm", "KNRM", 0xFFFF6600), Triple("brug", tr("Bruggen", "Bridges"), 0xFF3E9E78),
)
private fun periodeNaam(p: Int) = when (p) { -1 -> tr("Vandaag", "Today"); -2 -> tr("Gisteren", "Yesterday"); 168 -> tr("7 dagen", "7 days"); else -> tr("$p uur", "$p h") }

/** "Laatste 6 uur · alle diensten" on the filter pill. */
fun kaartFilterTekst(periode: Int): String {
    val tijd = if (periode < 0 || periode == 168) periodeNaam(periode) else tr("Laatste $periode uur", "Last $periode h")
    val uit = Settings.kaartDienstenUit
    val diensten = if (uit.isEmpty()) tr("alle diensten", "all services") else tr("${KAART_DIENSTEN.size - uit.size} diensten", "${KAART_DIENSTEN.size - uit.size} services")
    val prio = when (Settings.kaartPrioriteit) { "spoed" -> " · " + tr("spoed", "urgent"); "geen" -> " · " + tr("geen spoed", "not urgent"); else -> "" }
    return "$tijd · $diensten$prio"
}

/** Round floating button on the map; [onLong] for a long press (Lagen → Kaartopties). */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun KaartKnop(label: String, onLong: (() -> Unit)? = null, onClick: () -> Unit, content: @Composable () -> Unit) {
    Surface(shape = CircleShape, color = MaterialTheme.colorScheme.surface, shadowElevation = 3.dp,
        modifier = Modifier.size(46.dp).clip(CircleShape).combinedClickable(onClickLabel = label, onClick = onClick, onLongClick = onLong)
            .then(Modifier.semantics { contentDescription = label })) {
        Box(contentAlignment = Alignment.Center) { content() }
    }
}

/** "Filter kaart": period, services and priority, for the map only. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun FilterKaart(aantal: Int, onKlaar: () -> Unit) {
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 28.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.fillMaxWidth()) {
            TextButton(onClick = { Settings.kaartPeriode = 6; Settings.kaartDienstenUit = emptySet(); Settings.kaartPrioriteit = "alles" }, modifier = Modifier.align(Alignment.CenterStart)) { Text(tr("Herstel", "Reset"), color = Muted) }
            Text(tr("Filter kaart", "Filter map"), fontWeight = FontWeight.Bold, fontSize = 18.sp, modifier = Modifier.align(Alignment.Center))
            TextButton(onClick = onKlaar, modifier = Modifier.align(Alignment.CenterEnd)) { Text(tr("Klaar", "Done"), color = Color(0xFFB3261E), fontWeight = FontWeight.Bold) }
        }
        Surface(shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.surface, modifier = Modifier.fillMaxWidth()) {
            Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("$aantal", fontSize = 40.sp, fontWeight = FontWeight.Black, color = Color(0xFFB3261E))
                Spacer(Modifier.width(14.dp))
                Column {
                    Text(tr("meldingen op de kaart", "alerts on the map"), fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                    Text(kaartFilterTekst(Settings.kaartPeriode), color = Muted, fontSize = 13.sp)
                }
            }
        }
        Text(tr("Periode", "Period"), color = Muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 6.dp))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp), maxItemsInEachRow = 4) {
            listOf(1, 2, 6, 12, 24, -1, -2, 168).forEach { p ->
                val aan = Settings.kaartPeriode == p
                Surface(shape = RoundedCornerShape(12.dp), color = if (aan) Color(0xFFB3261E) else MaterialTheme.colorScheme.surface,
                    modifier = Modifier.weight(1f).clickable { Settings.kaartPeriode = p }) {
                    Text(periodeNaam(p), color = if (aan) Color.White else MaterialTheme.colorScheme.onSurface, fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                        textAlign = androidx.compose.ui.text.style.TextAlign.Center, modifier = Modifier.padding(vertical = 11.dp))
                }
            }
        }
        Text(tr("Diensten", "Services"), color = Muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 6.dp))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp), maxItemsInEachRow = 2) {
            KAART_DIENSTEN.forEach { (k, naam, kleur) ->
                val aan = k !in Settings.kaartDienstenUit
                val c = Color(kleur)
                Surface(shape = RoundedCornerShape(14.dp), color = c.copy(alpha = if (aan) 0.12f else 0.05f), border = androidx.compose.foundation.BorderStroke(1.dp, c.copy(alpha = if (aan) 0.5f else 0.2f)),
                    modifier = Modifier.weight(1f).clickable { Settings.kaartDienstenUit = Settings.kaartDienstenUit.toggle(k) }) {
                    Row(Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                        RondMarkerIcoon(rondIcoon(k), 30.dp)
                        Spacer(Modifier.width(8.dp))
                        Text(naam, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f), maxLines = 1)
                        Box(Modifier.size(22.dp).clip(CircleShape).background(if (aan) c else Color.Gray.copy(alpha = 0.35f)), contentAlignment = Alignment.Center) {
                            Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(15.dp))
                        }
                    }
                }
            }
        }
        Text(tr("Prioriteit", "Priority"), color = Muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 6.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf("alles" to tr("Alles", "All"), "spoed" to tr("Spoed (A1/P1)", "Urgent (A1/P1)"), "geen" to tr("Geen spoed", "Not urgent")).forEach { (k, naam) ->
                val aan = Settings.kaartPrioriteit == k
                Surface(shape = RoundedCornerShape(12.dp), color = if (aan) Color(0xFFB3261E) else MaterialTheme.colorScheme.surface, modifier = Modifier.weight(1f).clickable { Settings.kaartPrioriteit = k }) {
                    Text(naam, color = if (aan) Color.White else MaterialTheme.colorScheme.onSurface, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1,
                        textAlign = androidx.compose.ui.text.style.TextAlign.Center, modifier = Modifier.padding(vertical = 11.dp))
                }
            }
        }
        Text(tr("Werkt alleen op de kaart. Je vaste filters stel je in bij Instellingen › Filteren.", "Works on the map only. You set your fixed filters in Settings › Filters."), color = Muted, fontSize = 12.sp, modifier = Modifier.padding(top = 6.dp))
    }
}

/** Legend: only the sections of the layers that are on now; it follows every switch at once. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun KaartLegenda(onSluit: () -> Unit) {
    @Composable fun Sectie(titel: String, inhoud: @Composable () -> Unit) {
        Text(titel.uppercase(), color = Muted, fontSize = 11.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 10.dp, bottom = 4.dp))
        inhoud()
    }
    @Composable fun Item(tekst: String, icoon: @Composable () -> Unit) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(end = 10.dp, bottom = 4.dp)) { icoon(); Spacer(Modifier.width(6.dp)); Text(tekst, fontSize = 13.sp) }
    }
    @Composable fun Blok(kleur: Long) { Box(Modifier.size(18.dp, 10.dp).clip(RoundedCornerShape(3.dp)).background(Color(kleur))) }
    val lagen = Settings.kaartLagen
    Surface(shape = RoundedCornerShape(18.dp), color = MaterialTheme.colorScheme.surface, shadowElevation = 6.dp, modifier = Modifier.widthIn(max = 320.dp).heightIn(max = 460.dp)) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(tr("Legenda", "Legend"), fontWeight = FontWeight.Bold, fontSize = 17.sp, modifier = Modifier.weight(1f))
                IconButton(onClick = onSluit, modifier = Modifier.size(28.dp)) { Icon(Icons.Filled.Close, tr("Sluiten", "Close"), modifier = Modifier.size(18.dp)) }
            }
            var iets = false
            if (KaartLaag.MELDINGEN.key in lagen) { iets = true; Sectie(tr("Meldingen", "Alerts")) {
                FlowRow { KAART_DIENSTEN.filter { it.first !in Settings.kaartDienstenUit }.forEach { (k, naam, _) -> Item(naam) { RondMarkerIcoon(rondIcoon(k), 18.dp) } } }
            } }
            if (KaartLaag.HELIKOPTERS.key in lagen) { iets = true; Sectie(tr("Luchtvaart", "Aviation")) {
                Column {
                    LUCHT_SOORTEN.filter { it.first in Settings.luchtSoorten }.forEach { (_, naam, img) -> Item(naam) { Image(painterResource(img), null, Modifier.width(40.dp).height(16.dp)) } }
                    Item(tr("Afgelopen uur", "Past hour")) { Box(Modifier.width(40.dp).height(4.dp).clip(RoundedCornerShape(2.dp)).background(Color(0xFFF5C518).copy(alpha = 0.7f))) }
                }
            } }
            if (KaartLaag.VERKEER.key in lagen) { iets = true; Sectie(tr("Wegen", "Roads")) {
                FlowRow {
                    listOf("ongeval" to tr("Ongeval", "Accident"), "pech" to tr("Pech", "Breakdown"), "file" to tr("File", "Jam"), "afsluiting" to tr("Afsluiting", "Closure"),
                        "werk" to tr("Werk", "Works"), "omleiding" to tr("Omleiding", "Detour")).filter { it.first !in Settings.wegSoortenUit }
                        .forEach { (k, naam) -> Item(naam) { Image(painterResource(wegIcoon(k)), null, Modifier.size(20.dp)) } }
                    if (KaartLaag.FLITSERS.key in lagen) Item(tr("Flitser", "Speed camera")) { Image(painterResource(wegIcoon("flitser")), null, Modifier.size(20.dp)) }
                }
            } } else if (KaartLaag.FLITSERS.key in lagen) { iets = true; Sectie(tr("Flitsers", "Speed cameras")) { Item(tr("Flitser", "Speed camera")) { Image(painterResource(wegIcoon("flitser")), null, Modifier.size(20.dp)) } } }
            if (KaartLaag.BUIENRADAR.key in lagen) { iets = true; Sectie(tr("Neerslagradar", "Precipitation radar")) {
                FlowRow { listOf(0xFFCFE8FF to tr("Licht", "Light"), 0xFF5AA9F2 to tr("Matig", "Moderate"), 0xFF2A6FDB to tr("Zwaar", "Heavy"), 0xFF1A2A9C to tr("Extreem", "Extreme"))
                    .forEach { (c, naam) -> Item(naam) { Box(Modifier.size(4.dp, 14.dp).background(Color(c))) } } }
            } }
            if (KaartLaag.BLIKSEM.key in lagen && KaartData.bliksem != null) { iets = true; Sectie(tr("Bliksem, laatste half uur", "Lightning, last half hour")) {
                FlowRow { Item(tr("Nieuwst", "Newest")) { Blok(Bliksem.kleur(0)) }; Item("5–15 min") { Blok(Bliksem.kleur(10)) }; Item("15–30 min") { Blok(Bliksem.kleur(25)) } }
            } }
            if (KaartLaag.NATUURBRAND.key in lagen && KaartData.natuurbrand != null) { iets = true; Sectie(tr("Natuurbrandrisico", "Wildfire risk")) {
                FlowRow { (1..3).forEach { f -> Item(tr("Fase $f", "Phase $f")) { Blok(Natuurbrand.kleurArgb(f)) } } }
            } }
            if (KaartLaag.STOOKWIJZER.key in lagen) { iets = true; Sectie(tr("Stookwijzer", "Wood burning advice")) {
                FlowRow { listOf("oranje" to tr("Oranje", "Orange"), "rood" to tr("Rood", "Red")).forEach { (c, naam) -> Item(naam) { Blok(Stookwijzer.kleurArgb(c)) } } }
            } }
            if (KaartLaag.KNMI.key in lagen) { iets = true; Sectie("KNMI") {
                FlowRow { listOf("yellow" to tr("Geel", "Yellow"), "orange" to tr("Oranje", "Orange"), "red" to tr("Rood", "Red")).forEach { (c, naam) ->
                    Item(naam) { Box(Modifier.size(18.dp, 10.dp).clip(RoundedCornerShape(3.dp)).background(Waarschuwing.codeColor(c).copy(alpha = 0.7f))) } } }
            } }
            if (KaartLaag.VEILIGHEIDSREGIOS.key in lagen) { iets = true; Sectie(tr("Regio's", "Regions")) {
                Item(tr("Grens per veiligheidsregio, elk in een eigen kleur", "Border per safety region, each in its own colour")) { Box(Modifier.size(18.dp, 3.dp).background(Color(0xFF6D5BD0))) }
            } }
            val posten = PostSoort.ALLE.filter { it in Settings.postSoorten && KaartData.heeftSoort(it) }
            if (posten.isNotEmpty()) { iets = true; Sectie(tr("Posten", "Stations")) {
                FlowRow { posten.forEach { s -> Item(PostSoort.naam(s)) { PostIcoon(s, 20.dp) } } }
            } }
            Text(if (iets) tr("Alleen wat nu aan staat wordt getoond.", "Only what is on now is shown.") else tr("Er staat nu geen kaartlaag aan.", "No map layer is on right now."),
                color = Muted, fontSize = 11.sp, modifier = Modifier.padding(top = 10.dp))
        }
    }
}

/** Kaartopties (long press on the Lagen button): map type, display, back to my region, Kaartlagen…. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun KaartOpties(onRegio: () -> Unit, onLagen: () -> Unit) {
    Column(Modifier.padding(horizontal = 16.dp).padding(bottom = 28.dp)) {
        Text(tr("Kaartopties", "Map options"), fontWeight = FontWeight.Bold, fontSize = 18.sp, modifier = Modifier.align(Alignment.CenterHorizontally))
        Kopje(tr("Kaarttype", "Map type"))
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(top = 4.dp)) {
            listOf("standaard" to tr("Standaard", "Standard"), "satelliet" to tr("Satelliet", "Satellite"), "hybride" to tr("Hybride", "Hybrid")).forEachIndexed { i, (k, naam) ->
                SegmentedButton(selected = Settings.kaartType == k, onClick = { Settings.kaartType = k }, shape = SegmentedButtonDefaults.itemShape(i, 3)) { Text(naam, fontSize = 13.sp) }
            }
        }
        Kopje(tr("Weergave", "Display"))
        Kaart {
            SwitchRow(tr("3D-gebouwen", "3D buildings"), checked = Settings.kaartGebouwen3D) { Settings.kaartGebouwen3D = it }
            SwitchRow(tr("Rustige kaartkleuren", "Calm map colours"), checked = Settings.gedemptKaart) { Settings.gedemptKaart = it }
            SwitchRow(tr("Meldingen samenvoegen per adres", "Group alerts per address"), checked = Settings.kaartSamenvoegen) { Settings.kaartSamenvoegen = it }
        }
        Kaart {
            Row(Modifier.fillMaxWidth().clickable(onClick = onRegio).padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.MyLocation, null, tint = Color(0xFFB3261E)); Spacer(Modifier.width(10.dp)); Text(tr("Terug naar mijn regio", "Back to my region"), color = Color(0xFFB3261E), fontSize = 16.sp)
            }
            HorizontalDivider()
            Row(Modifier.fillMaxWidth().clickable(onClick = onLagen).padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Layers, null, tint = Color(0xFFB3261E)); Spacer(Modifier.width(10.dp)); Text(tr("Kaartlagen…", "Map layers…"), color = Color(0xFFB3261E), fontSize = 16.sp)
            }
        }
        if (Settings.kaartType != "standaard") Voetje(tr("Luchtfoto: PDOK (Beeldmateriaal Nederland), alleen boven Nederland.", "Aerial photo: PDOK (Beeldmateriaal Nederland), only above the Netherlands."))
    }
}
