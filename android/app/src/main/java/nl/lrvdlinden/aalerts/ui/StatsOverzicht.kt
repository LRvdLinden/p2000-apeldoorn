package nl.lrvdlinden.aalerts.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import nl.lrvdlinden.aalerts.R
import nl.lrvdlinden.aalerts.ZONE
import nl.lrvdlinden.aalerts.data.*
import nl.lrvdlinden.aalerts.tr
import java.time.Instant
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.time.temporal.IsoFields

// 2.1.1 Statistieken (same as iOS): the tab is an overview of categories; each opens its own page with tabs.

/** Tab Statistieken: location and year at the top, filter button top right, then the categories. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StatsScreen(nav: Nav) {
    val scope = rememberCoroutineScope()
    var filterOpen by remember { mutableStateOf(false) }
    var refreshing by remember { mutableStateOf(false) }
    LaunchedEffect(Landelijk.toegang) { StatStore.controleerRechten() }
    LaunchedEffect(Unit) { StatStore.laadBronnen(); Store.refreshAlleWaarschuwingen(); StatistiekStore.laad() }
    LaunchedEffect(StatStore.filter, StatStore.bronnen) { StatStore.laadOverzicht() }
    val categorieen = StatCategorie.entries.filter { StatStore.zichtbaar(it) }

    Scaffold(containerColor = MaterialTheme.colorScheme.background, contentWindowInsets = WindowInsets.statusBars,
        topBar = {
            TopAppBar(title = { Text(tr("Statistieken", "Statistics"), fontWeight = FontWeight.Bold) },
                actions = { IconButton(onClick = { filterOpen = true }) { Icon(Icons.Outlined.Tune, tr("Filters", "Filters")) } },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background))
        }) { pad ->
        PullToRefreshBox(isRefreshing = refreshing, onRefresh = {
            scope.launch { refreshing = true; StatStore.laadBronnen(force = true); StatStore.laadOverzicht(force = true); StatistiekStore.laad(force = true); Store.refresh(); refreshing = false }
        }, modifier = Modifier.padding(pad)) {
            BoxWithConstraints(Modifier.fillMaxSize()) {
                val breed = maxWidth >= 700.dp
                LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    item { LocatieJaarBalk() }
                    // Two columns on a tablet.
                    val rijen = if (breed) categorieen.chunked(2) else categorieen.map { listOf(it) }
                    items(rijen, key = { r -> r.joinToString { it.key } }) { rij ->
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.height(IntrinsicSize.Min)) {
                            rij.forEach { c -> CategorieKaart(c, Modifier.weight(1f).fillMaxHeight()) { nav.open("statistiek/${c.key}/-") } }
                            if (rij.size == 1 && breed) Spacer(Modifier.weight(1f))
                        }
                    }
                    item {
                        Text(tr("Officiële cijfers komen van de bronhouders en worden per bron getoond met hun eigen periode. Cijfers uit verschillende bronnen worden niet bij elkaar opgeteld.",
                            "Official figures come from their publishers and are shown per source with their own period. Figures from different sources are never added up."),
                            color = Muted, fontSize = 11.sp, modifier = Modifier.padding(top = 4.dp))
                    }
                }
            }
        }
    }
    if (filterOpen) StatFilterSheet(null) { filterOpen = false }
}

/** The icon of a category: the app's own service artwork on a square in the service colour. */
@Composable
fun CategorieIcoon(c: StatCategorie, size: Dp = 52.dp) {
    val kleur = statKleur(c.kleur)
    Box(Modifier.size(size).clip(RoundedCornerShape(size * 0.27f)).background(kleur.copy(alpha = 0.14f)), contentAlignment = Alignment.Center) {
        when (c) {
            StatCategorie.ALLE -> Icon(painterResource(R.drawable.tab_statistieken), null, tint = kleur, modifier = Modifier.size(size * 0.55f))
            StatCategorie.P2000 -> Icon(painterResource(R.drawable.stat_p2000), null, tint = kleur, modifier = Modifier.size(size * 0.62f))
            StatCategorie.POLITIE -> Image(painterResource(R.drawable.icon_politie), null, Modifier.size(size * 0.62f))
            StatCategorie.BRANDWEER -> Image(painterResource(R.drawable.icon_brandweer), null, Modifier.size(size * 0.62f))
            StatCategorie.AMBULANCE -> Image(painterResource(R.drawable.icon_ambulance), null, Modifier.size(size * 0.62f))
            StatCategorie.HELIKOPTERS -> Image(painterResource(R.drawable.heli_lifeliner), null, Modifier.size(size * 0.8f), contentScale = ContentScale.Fit)
            StatCategorie.LOCATIES -> KazerneIcon(Dienst.BRANDWEER, size * 0.58f)
        }
    }
}

@Composable
private fun CategorieKaart(c: StatCategorie, modifier: Modifier, onClick: () -> Unit) {
    // 1–2 key figures from the overview (each with its own period), for P2000 also today's alerts on this device.
    val cijfers = remember(StatStore.overzicht, c) { StatStore.overzicht?.kerncijfers.orEmpty().filter { StatCategorie.van(it.doel) == c }.take(2) }
    val vandaag = if (c == StatCategorie.P2000 && cijfers.isEmpty()) remember(Store.meldingen) { Store.stats(LocalDate.now(ZONE)).totaal } else null
    Surface(shape = RoundedCornerShape(18.dp), color = MaterialTheme.colorScheme.surface, modifier = modifier.clickable(onClick = onClick)) {
        Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
            CategorieIcoon(c)
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(c.titel, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                Text(c.omschrijving, color = Muted, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                cijfers.forEach { k ->
                    Text(k.label + ": " + kerncijferTekst(k) + (k.periode?.label?.let { " · $it" } ?: ""), color = statTekstKleur(k.kleur ?: c.kleur), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                vandaag?.let { Text(tr("$it meldingen vandaag", "$it alerts today"), color = statTekstKleur(c.kleur), fontSize = 12.sp, fontWeight = FontWeight.SemiBold) }
            }
            Icon(Icons.Filled.ChevronRight, null, tint = Muted)
        }
    }
}

/** Location picker (default: the user's own area) and year picker. */
@Composable
fun LocatieJaarBalk(niveaus: List<String>? = null) {
    val f = StatStore.filter
    var kiezer by remember { mutableStateOf(false) }
    var jaarMenu by remember { mutableStateOf(false) }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        Surface(shape = RoundedCornerShape(14.dp), color = MaterialTheme.colorScheme.surface, border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
            modifier = Modifier.weight(1f).height(50.dp).clickable { kiezer = true }) {
            Row(Modifier.padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.Place, null, tint = Muted, modifier = Modifier.size(20.dp)); Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f)) {
                    Text(f.geoNaam, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    niveauLabel(f.geoNiveau)?.let { Text(it, fontSize = 11.sp, color = Muted, maxLines = 1) }
                }
                Icon(Icons.Filled.ExpandMore, tr("Kies een gebied", "Choose an area"), tint = Muted)
            }
        }
        Box {
            Surface(shape = RoundedCornerShape(14.dp), color = MaterialTheme.colorScheme.surface, border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                modifier = Modifier.height(50.dp).clickable { jaarMenu = true }) {
                Row(Modifier.padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("${f.jaar}", fontSize = 16.sp); Icon(Icons.Filled.ExpandMore, tr("Kies een jaar", "Choose a year"), tint = Muted)
                }
            }
            DropdownMenu(jaarMenu, onDismissRequest = { jaarMenu = false }) {
                StatStore.jaren().forEach { j ->
                    DropdownMenuItem(text = { Text("$j", fontWeight = if (j == f.jaar) FontWeight.Bold else FontWeight.Normal) }, onClick = {
                        jaarMenu = false
                        // Another year: a chosen week, day or range of the old year does not apply any more.
                        StatStore.zet(f.copy(jaar = j, periode = if (f.periode in setOf("jaar", "maand")) f.periode else "jaar", van = null, tot = null))
                    })
                }
            }
        }
    }
    if (kiezer) RegioKiezer(niveaus, onKies = { r -> StatStore.zet(StatStore.filter.copy(geoCode = r.code, geoNaam = r.naam, geoNiveau = r.niveau)); kiezer = false }) { kiezer = false }
}

/**
 * Choose an area. Only areas this device may see: its own area (municipality with districts, neighbourhoods and
 * places, safety region, ambulance region), or more when the server allows it for this device.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun RegioKiezer(niveaus: List<String>?, onKies: (StatRegio) -> Unit, onDismiss: () -> Unit) {
    val ruim = StatRechten.ruim
    // The server lists only the areas this device may choose (own area: the Netherlands, Gelderland, VR06/RAV06 and its municipalities).
    val alle = listOf("land", "provincie", "veiligheidsregio", "ambulanceregio", "gemeente", "plaats", "wijk", "buurt")
    val keuzes = alle.filter { niveaus.isNullOrEmpty() || it in niveaus }.ifEmpty { alle }
    var niveau by remember { mutableStateOf(if ("gemeente" in keuzes) "gemeente" else keuzes.first()) }
    var q by remember { mutableStateOf("") }
    var lijst by remember { mutableStateOf<List<StatRegio>>(emptyList()) }
    var laden by remember { mutableStateOf(false) }
    // Districts need a municipality, neighbourhoods a municipality or district: the chosen one, else Apeldoorn.
    val f = StatStore.filter
    val gemeente = when {
        f.geoCode.startsWith("GM") -> f.geoCode
        f.geoCode.startsWith("WK") || f.geoCode.startsWith("BU") -> "GM" + f.geoCode.substring(2, 6)
        else -> StatRechten.STANDAARD.code
    }
    val parent = when (niveau) { "wijk" -> gemeente; "buurt" -> if (f.geoCode.startsWith("WK")) f.geoCode else gemeente; else -> null }
    LaunchedEffect(niveau, q) {
        lijst = emptyList()
        // All places of the country: only after a search term.
        if (ruim && niveau == "plaats" && q.trim().length < 2) return@LaunchedEffect
        delay(250)
        laden = true
        lijst = StatStore.regios(niveau, q.trim(), parent).filter { StatRechten.toegestaan(it) }
        laden = false
    }
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(shape = RoundedCornerShape(22.dp), color = MaterialTheme.colorScheme.background, modifier = Modifier.fillMaxWidth(0.94f).widthIn(max = 560.dp).fillMaxHeight(0.85f)) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(tr("Kies een gebied", "Choose an area"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                    IconButton(onClick = onDismiss) { Icon(Icons.Filled.Close, tr("Sluit", "Close")) }
                }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) { keuzes.forEach { n -> SelectChip(niveauLabel(n) ?: n, n == niveau) { niveau = n } } }
                if (parent != null) Text(tr("In ", "In ") + (if (parent == f.geoCode) f.geoNaam else if (parent == StatRechten.STANDAARD.code) StatRechten.STANDAARD.naam else parent), color = Muted, fontSize = 12.sp)
                if (niveau != "land") OutlinedTextField(q, { q = it }, singleLine = true, placeholder = { Text(tr("Zoek op naam", "Search by name")) },
                    leadingIcon = { Icon(Icons.Outlined.Search, null) }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp))
                Box(Modifier.weight(1f)) {
                    when {
                        laden && lijst.isEmpty() -> Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                        lijst.isEmpty() && ruim && niveau == "plaats" && q.trim().length < 2 ->
                            Text(tr("Typ minstens twee letters van de naam.", "Type at least two letters of the name."), color = Muted, fontSize = 13.sp, modifier = Modifier.padding(8.dp))
                        lijst.isEmpty() -> Text(tr("Geen gebieden gevonden.", "No areas found."), color = Muted, fontSize = 13.sp, modifier = Modifier.padding(8.dp))
                        else -> LazyColumn {
                            items(lijst, key = { it.code + it.niveau }) { r ->
                                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable { onKies(r) }.padding(vertical = 10.dp, horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Column(Modifier.weight(1f)) {
                                        Text(r.naam, fontSize = 15.sp)
                                        Text(listOfNotNull(niveauLabel(r.niveau), r.code).joinToString(" · "), color = Muted, fontSize = 12.sp)
                                    }
                                    if (r.code == StatStore.filter.geoCode) Icon(Icons.Outlined.Check, null, tint = MaterialTheme.colorScheme.primary)
                                }
                                HorizontalDivider()
                            }
                        }
                    }
                }
            }
        }
    }
}

/**
 * The filters. [cat] null: the general filters of the overview (area, period, comparison; they apply where a source
 * supports them). With a category: only what its sources deliver.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun StatFilterSheet(cat: StatCategorie?, blok: StatBlock? = null, onDismiss: () -> Unit) {
    val f = StatStore.filter
    val ondersteund: Set<String> = if (cat == null) emptySet() else (blok?.filters?.toSet()?.takeIf { it.isNotEmpty() } ?: StatStore.filters(cat))
    val alles = cat == null
    fun heeft(x: String) = alles || x in ondersteund
    var kiezer by remember { mutableStateOf<String?>(null) }
    var datum by remember { mutableStateOf<String?>(null) }
    ModalBottomSheet(onDismissRequest = onDismiss, containerColor = MaterialTheme.colorScheme.background) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 32.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(tr("Filters", "Filters") + (cat?.let { " · " + it.titel } ?: ""), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            if (alles) Text(tr("Deze filters gelden voor alle categorieën, voor zover de bron ze ondersteunt.", "These filters apply to every category, as far as the source supports them."), color = Muted, fontSize = 12.sp)

            SectionCard(tr("Gebied", "Area")) {
                NavRow(f.geoNaam, niveauLabel(f.geoNiveau), Icons.Outlined.Place) { kiezer = "geo" }
            }

            val types = listOf("jaar" to tr("Jaar", "Year"), "maand" to tr("Maand", "Month"), "week" to tr("Week", "Week"), "dag" to tr("Dag", "Day"), "aangepast" to tr("Aangepaste periode", "Custom period"))
                .filter { (k, _) -> k == "jaar" || heeft("periode:$k") }
            SectionCard(tr("Periode", "Period")) {
                if (types.size > 1) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    types.forEach { (k, l) -> SelectChip(l, f.periode == k) { StatStore.zet(f.copy(periode = k, van = if (k == f.periode) f.van else null, tot = if (k == f.periode) f.tot else null)) } }
                }
                if (f.periode in setOf("jaar", "maand")) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    StatStore.jaren().forEach { j -> SelectChip("$j", j == f.jaar) { StatStore.zet(f.copy(jaar = j)) } }
                }
                if (f.periode == "maand") FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    (1..12).forEach { m -> SelectChip(StatFilter.maandNaam(m), f.maand == m) { StatStore.zet(f.copy(maand = m)) } }
                }
                if (f.periode in setOf("week", "dag", "aangepast")) {
                    val tekst = when {
                        f.van == null -> tr("Kies een datum", "Choose a date")
                        f.periode == "dag" -> f.van
                        else -> "${f.van} – ${f.tot ?: "…"}"
                    }
                    NavRow(tekst, if (f.periode == "week") tr("Kies een dag in de week", "Choose a day in the week") else null, Icons.Outlined.DateRange) { datum = f.periode }
                }
            }

            // Type of crime, nuisance or incident: the choices from the figures of this source.
            val catFilter = ondersteund.firstOrNull { it.startsWith("categorie:") }
            val opties = blok?.verdelingen?.let { vs -> (vs.firstOrNull { v -> catFilter != null && v.id.contains(catFilter.removePrefix("categorie:").substringAfter("_"), true) } ?: vs.firstOrNull())?.items }.orEmpty()
            if (cat != null && catFilter != null && opties.isNotEmpty()) SectionCard(tr("Categorie", "Category")) {
                val gekozen = f.categorie[cat.key]
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SelectChip(tr("Alle", "All"), gekozen == null) { StatStore.zet(f.copy(categorie = f.categorie - cat.key)) }
                    opties.forEach { o -> SelectChip(o.label, gekozen == o.id) { StatStore.zet(f.copy(categorie = f.categorie + (cat.key to o.id))) } }
                }
            }

            val vergelijk = listOf(null to tr("Geen", "None"), "vorige" to tr("Vorige periode", "Previous period"), "vorigjaar" to tr("Zelfde periode vorig jaar", "Same period last year"))
                .filter { (k, _) -> k == null || heeft("vergelijk:$k") }
            if (vergelijk.size > 1 || heeft("vergelijk:geo")) SectionCard(tr("Vergelijken", "Compare")) {
                if (vergelijk.size > 1) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    vergelijk.forEach { (k, l) -> SelectChip(l, f.vergelijk == k) { StatStore.zet(f.copy(vergelijk = k)) } }
                }
                if (heeft("vergelijk:geo")) {
                    Text(tr("Vergelijken met andere gebieden (gemeenten, wijken)", "Compare with other areas (municipalities, districts)"), fontSize = 14.sp)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        f.vergelijkGeo.forEach { r -> InputChip(selected = true, onClick = { StatStore.zet(f.copy(vergelijkGeo = f.vergelijkGeo - r)) }, label = { Text(r.naam) },
                            trailingIcon = { Icon(Icons.Filled.Close, tr("Verwijder", "Remove"), Modifier.size(16.dp)) }) }
                        if (f.vergelijkGeo.size < 4) AssistChip(onClick = { kiezer = "vergelijk" }, label = { Text(tr("Gebied toevoegen", "Add area")) }, leadingIcon = { Icon(Icons.Outlined.Add, null, Modifier.size(16.dp)) })
                    }
                }
            }
            TextButton(onClick = {
                val s = StatRechten.standaard()
                StatStore.zet(StatFilter(s.code, s.naam, s.niveau, locatieTypes = f.locatieTypes))
            }) { Text(tr("Standaardfilters herstellen", "Restore default filters"), color = MaterialTheme.colorScheme.error) }
        }
    }
    when (kiezer) {
        "geo" -> RegioKiezer(geoNiveaus(cat, ondersteund), onKies = { r -> StatStore.zet(StatStore.filter.copy(geoCode = r.code, geoNaam = r.naam, geoNiveau = r.niveau)); kiezer = null }) { kiezer = null }
        "vergelijk" -> RegioKiezer(geoNiveaus(cat, ondersteund), onKies = { r ->
            val cur = StatStore.filter
            if (r.code != cur.geoCode && cur.vergelijkGeo.none { it.code == r.code }) StatStore.zet(cur.copy(vergelijkGeo = cur.vergelijkGeo + r)); kiezer = null
        }) { kiezer = null }
    }
    datum?.let { soort -> DatumKiezer(soort) { datum = null } }
}

private fun geoNiveaus(cat: StatCategorie?, ondersteund: Set<String>): List<String>? =
    if (cat == null) null else ondersteund.filter { it.startsWith("geo:") }.map { it.removePrefix("geo:") }.takeIf { it.isNotEmpty() }

/** Day, week (any day in it) or a custom range. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DatumKiezer(soort: String, onDismiss: () -> Unit) {
    fun iso(ms: Long): LocalDate = Instant.ofEpochMilli(ms).atZone(java.time.ZoneOffset.UTC).toLocalDate()
    val vandaag = System.currentTimeMillis()
    if (soort == "aangepast") {
        val state = rememberDateRangePickerState()
        DatePickerDialog(onDismissRequest = onDismiss,
            confirmButton = {
                TextButton(enabled = state.selectedStartDateMillis != null, onClick = {
                    val van = iso(state.selectedStartDateMillis!!); val tot = state.selectedEndDateMillis?.let { iso(it) } ?: van
                    StatStore.zet(StatStore.filter.copy(periode = "aangepast", van = van.toString(), tot = tot.toString(), jaar = van.year)); onDismiss()
                }) { Text(tr("Kies", "Choose")) }
            },
            dismissButton = { TextButton(onClick = onDismiss) { Text(tr("Annuleer", "Cancel")) } }) {
            DateRangePicker(state, Modifier.height(480.dp), title = { Text(tr("Aangepaste periode", "Custom period"), Modifier.padding(16.dp)) })
        }
    } else {
        val state = rememberDatePickerState(initialSelectedDateMillis = vandaag)
        DatePickerDialog(onDismissRequest = onDismiss,
            confirmButton = {
                TextButton(enabled = state.selectedDateMillis != null, onClick = {
                    val d = iso(state.selectedDateMillis!!)
                    val f = StatStore.filter
                    if (soort == "week") {
                        val ma = d.minusDays((d.dayOfWeek.value - 1).toLong())
                        StatStore.zet(f.copy(periode = "week", van = ma.toString(), tot = ma.plus(6, ChronoUnit.DAYS).toString(), jaar = ma.get(IsoFields.WEEK_BASED_YEAR)))
                    } else StatStore.zet(f.copy(periode = "dag", van = d.toString(), tot = d.toString(), jaar = d.year))
                    onDismiss()
                }) { Text(tr("Kies", "Choose")) }
            },
            dismissButton = { TextButton(onClick = onDismiss) { Text(tr("Annuleer", "Cancel")) } }) {
            DatePicker(state)
        }
    }
}

/** A category page: its own tabs (only the available ones), filters, charts and figures. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StatCategorieScreen(key: String, startTab: String?, nav: Nav) {
    val cat = StatCategorie.van(key) ?: run {
        Scaffold(containerColor = MaterialTheme.colorScheme.background, topBar = { BackBar(tr("Statistieken", "Statistics"), nav) }) { pad ->
            EmptyState(tr("Niet gevonden", "Not found"), tr("Deze statistieken zijn niet beschikbaar.", "These statistics are not available."), Modifier.padding(pad))
        }
        return
    }
    LaunchedEffect(Unit) { StatStore.laadBronnen(); StatStore.controleerRechten() }
    val tabs = StatStore.tabs(cat)
    // The chosen tab, else the tab of a link, else the server's first tab with data; never a tab that is not there.
    var gekozenTab by rememberSaveable(cat) { mutableStateOf(startTab?.takeIf { s -> s != "-" }) }
    val tab = gekozenTab?.takeIf { t -> tabs.any { it.first == t } } ?: StatStore.standaardTab(cat) ?: "overzicht"
    var filterOpen by remember { mutableStateOf(false) }
    var blok by remember(cat, tab) { mutableStateOf<StatBlock?>(null) }
    var fout by remember(cat, tab) { mutableStateOf<String?>(null) }
    var laden by remember(cat, tab) { mutableStateOf(false) }
    var poging by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    // Only a tab the sources really deliver is asked from the server.
    // Alle hulpdiensten combines the sources (GET /v1/statistics/overview): there as soon as any source is.
    val serverTab = StatStore.tabAan(cat, tab)
    LaunchedEffect(cat, tab, StatStore.filter, serverTab, poging) {
        if (!serverTab) { blok = null; fout = null; return@LaunchedEffect }
        laden = true
        // A failure never leaves the figures of another selection on screen.
        runCatching { StatStore.blok(cat, tab, force = poging > 0) }.onSuccess { blok = it; fout = null }.onFailure { blok = null; fout = it.message }
        // No access (any more) to the saved area: back to the own area.
        blok?.takeIf { !it.beschikbaar && !StatRechten.ruim && it.reden?.contains("toegang", true) == true }?.let { StatStore.geenToegang() }
        laden = false
    }
    Scaffold(containerColor = MaterialTheme.colorScheme.background, topBar = {
        BackBar(cat.titel, nav) {
            IconButton(onClick = { filterOpen = true }) { Icon(Icons.Outlined.Tune, tr("Filters", "Filters")) }
        }
    }) { pad ->
        Column(Modifier.padding(pad).fillMaxSize()) {
            Box(Modifier.padding(horizontal = 14.dp, vertical = 6.dp)) { LocatieJaarBalk(geoNiveaus(cat, blok?.filters?.toSet() ?: StatStore.filters(cat))) }
            if (tabs.size > 1) ScrollableTabRow(selectedTabIndex = tabs.indexOfFirst { it.first == tab }.coerceAtLeast(0), edgePadding = 14.dp,
                containerColor = MaterialTheme.colorScheme.background, contentColor = statTekstKleur(cat.kleur), divider = {}) {
                tabs.forEach { (id, label) -> Tab(selected = id == tab, onClick = { gekozenTab = id }, text = { Text(label, fontWeight = if (id == tab) FontWeight.SemiBold else FontWeight.Normal) }) }
            }
            PullToRefreshBox(isRefreshing = laden && blok != null, onRefresh = { scope.launch { poging++; if (cat == StatCategorie.P2000 || cat == StatCategorie.HELIKOPTERS || cat == StatCategorie.ALLE) { StatistiekStore.laad(force = true); Store.refresh() } } },
                modifier = Modifier.fillMaxSize()) {
                BoxWithConstraints(Modifier.fillMaxSize()) {
                    val breed = maxWidth >= 700.dp
                    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        // Partial data (e.g. stations but no imported figures yet): the remark of the source.
                        StatStore.opmerkingen(cat).forEach { o ->
                            Surface(shape = RoundedCornerShape(14.dp), color = statKleur(cat.kleur).copy(alpha = 0.08f), modifier = Modifier.fillMaxWidth()) {
                                Row(Modifier.padding(12.dp), verticalAlignment = Alignment.Top) {
                                    Icon(Icons.Outlined.Info, null, tint = Muted, modifier = Modifier.size(18.dp)); Spacer(Modifier.width(8.dp))
                                    Text(o, color = Muted, fontSize = 12.sp)
                                }
                            }
                        }
                        CategorieInhoud(cat, tab, blok, laden, fout, serverTab, breed, nav) { poging++ }
                        Spacer(Modifier.height(24.dp))
                    }
                }
            }
        }
    }
    if (filterOpen) StatFilterSheet(cat, blok) { filterOpen = false }
}

@Composable
private fun CategorieInhoud(cat: StatCategorie, tab: String, blok: StatBlock?, laden: Boolean, fout: String?, serverTab: Boolean, breed: Boolean, nav: Nav, opnieuw: () -> Unit) {
    // The existing statistics first (P2000 and helicopters, from the alerts and the 28 days of the server).
    if (tab == "overzicht") when (cat) {
        StatCategorie.P2000 -> {
            P2000Vandaag()
            Laatste28Dagen(nav, metHelis = false)
            if (serverTab) Text(tr("P2000-statistieken", "P2000 statistics") + " · " + StatStore.filter.samenvatting(), fontSize = 22.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 8.dp))
        }
        StatCategorie.HELIKOPTERS -> {
            LaunchedEffect(Unit) { StatistiekStore.laad() }
            StatistiekStore.stat?.helikopters?.let { HeliInzetten(it, StatistiekStore.stat?.dagen) }
            if (!serverTab && StatistiekStore.stat?.helikopters.let { it == null || (it.inzetten ?: 0) <= 0 && it.perToestel.isEmpty() })
                EmptyState(tr("Nog geen cijfers", "No figures yet"), tr("Er zijn in deze periode geen helikopterinzetten geteld.", "No helicopter missions were counted in this period."))
            if (serverTab) Text(tr("Waargenomen vluchten", "Observed flights") + " · " + StatStore.filter.samenvatting(), fontSize = 22.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 8.dp))
        }
        StatCategorie.ALLE -> {
            // Today's P2000 alerts on this device, tappable, and the warnings: the overview of the old Statistieken tab.
            val vandaag = remember(Store.meldingen) { Store.stats(LocalDate.now(ZONE)).totaal }
            KerncijferTegel(Kerncijfer("p2000_vandaag", tr("P2000-meldingen vandaag", "P2000 alerts today"), vandaag.toDouble(), "aantal", if (vandaag == 0) "nul" else "ok", kleur = "p2000",
                periode = StatPeriode(label = tr("Vandaag", "Today")), bronRaw = kotlinx.serialization.json.JsonPrimitive("P2000")), Modifier.fillMaxWidth(), "p2000") { nav.open("statistiek/p2000/-") }
        }
        else -> {}
    }
    when {
        !serverTab -> {
            if (cat == StatCategorie.ALLE) WaarschuwingStats(nav)
            if (!cat.heeftBestaand) NietBeschikbaar(null)
        }
        blok == null && laden -> Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
        blok == null && fout != null -> SectionCard(tr("Laden mislukt", "Could not load"), Icons.Outlined.WarningAmber) {
            Text(tr("De cijfers konden niet worden geladen ($fout).", "The figures could not be loaded ($fout)."), color = Muted, fontSize = 13.sp)
            TextButton(onClick = opnieuw) { Text(tr("Opnieuw proberen", "Try again")) }
        }
        blok != null -> {
            val f = StatStore.filter
            when {
                cat == StatCategorie.ALLE -> {
                    // Every figure with its own period and source; tap → its category. Never added up.
                    StatBlockView(blok, cat.kleur, breed, onKerncijfer = { k ->
                        StatCategorie.van(k.doel)?.takeIf { it != StatCategorie.ALLE && StatStore.zichtbaar(it) }?.let { c -> { nav.open("statistiek/${c.key}/${k.tab ?: "-"}") } }
                    })
                    WaarschuwingStats(nav)
                }
                cat == StatCategorie.LOCATIES && tab == "kaart" -> {
                    StatKaart(blok.kaart, "overig", blok.itemLijst, typeFilter = true, filterTypes = f.locatieTypes, onTypes = { StatStore.zet(StatStore.filter.copy(locatieTypes = it)) })
                    if (blok.kerncijfers.isNotEmpty()) KerncijfersRaster(blok.kerncijfers, if (breed) 4 else 2, cat.kleur)
                    BronVoet(blok)
                }
                cat == StatCategorie.LOCATIES -> StatBlockView(blok, if (tab in setOf("politie", "brandweer", "ambulance")) tab else cat.kleur, breed,
                    kaart = { b -> StatKaart(b.kaart, tab, b.itemLijst) })
                else -> StatBlockView(blok, cat.kleur, breed, kaart = { b -> StatKaart(b.kaart, cat.kleur, emptyList()) })
            }
        }
    }
    // The figures of the police are registered crime and nuisance, not live alerts.
    if (cat == StatCategorie.POLITIE && blok != null) Text(tr("Officiële geregistreerde politiestatistieken; dit zijn geen realtime meldingen van de meldkamer.",
        "Official registered police statistics; these are not real-time control room alerts."), color = Muted, fontSize = 11.sp)
    if (cat == StatCategorie.HELIKOPTERS && blok != null) Text(tr("Een waargenomen vlucht is niet automatisch een inzet of incident.",
        "An observed flight is not necessarily a mission or incident."), color = Muted, fontSize = 11.sp)
    if (cat == StatCategorie.AMBULANCE && blok != null && blok.periode?.type == "jaar") Text(tr("Ambulancecijfers worden meestal per jaar gepubliceerd.",
        "Ambulance figures are usually published per year."), color = Muted, fontSize = 11.sp)
}
