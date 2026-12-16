package nl.lrvdlinden.aalerts.ui

import androidx.compose.animation.*
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ViewList
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import kotlinx.coroutines.delay
import nl.lrvdlinden.aalerts.Bestemming
import nl.lrvdlinden.aalerts.BuildConfig
import nl.lrvdlinden.aalerts.data.Api
import nl.lrvdlinden.aalerts.data.NieuwsItem
import nl.lrvdlinden.aalerts.MainActivity
import nl.lrvdlinden.aalerts.R
import nl.lrvdlinden.aalerts.data.Settings
import nl.lrvdlinden.aalerts.data.Store
import nl.lrvdlinden.aalerts.data.MeldingFilter
import nl.lrvdlinden.aalerts.data.StatCategorie
import nl.lrvdlinden.aalerts.tr
import java.net.URLDecoder
import java.net.URLEncoder

fun enc(s: String): String = URLEncoder.encode(s, "UTF-8")
fun dec(s: String): String = URLDecoder.decode(s, "UTF-8")

enum class Tab { PAGER, KAART, ACTUEEL, STATISTIEKEN, INSTELLINGEN }

/** Shared navigation for all screens. */
class Nav(val nav: NavHostController) {
    var tab by mutableStateOf(Tab.PAGER)
    var kaartFocus by mutableStateOf<String?>(null)
    fun melding(guid: String) = nav.navigate("melding/${enc(guid)}")
    fun waarschuwing(id: String) = nav.navigate("waarschuwing/${enc(id)}")
    fun nieuws(id: String) { tab = Tab.ACTUEEL; nav.navigate("nieuws/${enc(id)}") }
    fun open(route: String) = nav.navigate(route)
    /** Regional news opens the source's own article in the app (web view), everything else the A-Alerts article. */
    fun openNieuws(x: NieuwsItem) {
        val url = x.externeUrl
        if (url != null) { web = x.bronnen; nav.navigate("web") } else nav.navigate("nieuws/${enc(x.id)}")
    }
    /** The article the web view shows (url, source name). */
    var web by mutableStateOf<List<Pair<String, String>>>(emptyList())
    fun back() { nav.popBackStack() }
    fun toonOpKaart(guid: String) { kaartFocus = guid; tab = Tab.KAART; nav.popBackStack("main", false) }
    /** Map tab, following a helicopter ("h:<id>"). */
    fun toonHeli(id: String) { kaartFocus = "h:$id"; tab = Tab.KAART; nav.popBackStack("main", false) }
    /** Traffic from Actueel: the map tab with the traffic layer on and this item selected (the existing traffic card). */
    var verkeerFocus by mutableStateOf<nl.lrvdlinden.aalerts.data.VerkeerItem?>(null)
    fun toonVerkeer(v: nl.lrvdlinden.aalerts.data.VerkeerItem) {
        if (KaartLaag.VERKEER.key !in Settings.kaartLagen) Settings.kaartLagen = Settings.kaartLagen + KaartLaag.VERKEER.key
        verkeerFocus = v; kaartFocus = "v:${v.id}"; tab = Tab.KAART; nav.popBackStack("main", false)
    }
}

@Composable
fun AAlertsRoot(activity: MainActivity) {
    AAlertsTheme {
        val navController = rememberNavController()
        val nav = remember { Nav(navController) }
        var onboarding by rememberSaveable { mutableStateOf(!Settings.onboardingDone) }
        LaunchedEffect(activity.startTab) {
            when (activity.startTab) { "kaart" -> nav.tab = Tab.KAART; "statistieken" -> nav.tab = Tab.STATISTIEKEN; "instellingen" -> nav.tab = Tab.INSTELLINGEN; "pager" -> nav.tab = Tab.PAGER; "nieuws", "actueel" -> nav.tab = Tab.ACTUEEL }
            if (activity.startTab == "waarschuwingen") nav.open("waarschuwingen")
        }

        // The lowest build that still works, asked once at start-up: an older build is asked to update.
        var verouderd by remember { mutableStateOf(false) }
        // A message of the makers (set in beheer): a dialog, once, until it is closed.
        var mededeling by remember { mutableStateOf<nl.lrvdlinden.aalerts.data.Mededeling?>(null) }
        LaunchedEffect(Unit) {
            val info = Api.appInfo() ?: return@LaunchedEffect
            val min = info.minBuild.android
            verouderd = min > 0 && BuildConfig.VERSION_CODE < min
            mededeling = info.mededeling?.takeIf { it.id.isNotEmpty() && it.id != Settings.mededelingGesloten }
        }
        mededeling?.let { md ->
            androidx.compose.material3.AlertDialog(
                onDismissRequest = { Settings.mededelingGesloten = md.id; mededeling = null },
                title = { androidx.compose.material3.Text(md.titel) },
                text = { androidx.compose.material3.Text(md.tekst) },
                confirmButton = { androidx.compose.material3.TextButton(onClick = { Settings.mededelingGesloten = md.id; mededeling = null }) { androidx.compose.material3.Text(tr("Sluiten", "Close")) } },
            )
        }
        if (verouderd) {
            val ctx = androidx.compose.ui.platform.LocalContext.current
            androidx.compose.material3.AlertDialog(
                onDismissRequest = { verouderd = false },
                title = { androidx.compose.material3.Text(tr("Werk de app bij", "Update the app")) },
                text = { androidx.compose.material3.Text(tr("Deze versie van A-Alerts is te oud en werkt niet meer goed. Installeer de nieuwste versie via a-alerts.nl.", "This version of A-Alerts is too old and no longer works properly. Install the latest version from a-alerts.nl.")) },
                confirmButton = { androidx.compose.material3.TextButton(onClick = { ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse("${BuildConfig.WEBSITE}/android/"))) }) { androidx.compose.material3.Text(tr("Bijwerken", "Update")) } },
                dismissButton = { androidx.compose.material3.TextButton(onClick = { verouderd = false }) { androidx.compose.material3.Text(tr("Later", "Later")) } },
            )
        }

        // Refresh alerts and warnings every 15 seconds while the app is open.
        LaunchedEffect(Unit) {
            while (true) {
                nl.lrvdlinden.aalerts.data.Landelijk.volgLocatie(activity.applicationContext); Store.refresh()
                // Stookwijzer as a warning (at most every 10 minutes).
                runCatching { nl.lrvdlinden.aalerts.data.StookData.laadAdvies() }
                delay(15_000)
            }
        }
        // Another area (only with access per device): fetch the list again at once.
        // Another area or other nationwide parts (only with access per device): fetch alerts, warnings and news again at once.
        val gebiedSleutel = nl.lrvdlinden.aalerts.data.Landelijk.sleutel
        var eersteGebied by remember { mutableStateOf(true) }
        LaunchedEffect(gebiedSleutel) {
            // Safety regions chosen and the server does not filter them: the app needs their borders.
            if (nl.lrvdlinden.aalerts.data.Landelijk.actief && nl.lrvdlinden.aalerts.data.Landelijk.regios.isNotEmpty() && !nl.lrvdlinden.aalerts.data.Landelijk.serverRegios) Store.laadVeiligheidsregios()
            if (eersteGebied) { eersteGebied = false; return@LaunchedEffect }
            Store.refresh()
            Store.refreshAlleWaarschuwingen()
            runCatching { nl.lrvdlinden.aalerts.data.NieuwsStore.load(force = true) }
        }

        // Push, widget or share link → the right screen.
        val dest = activity.bestemming
        LaunchedEffect(dest, onboarding, activity.locked) {
            if (dest == null || onboarding || activity.locked) return@LaunchedEffect
            when (dest) {
                is Bestemming.Melding -> if (dest.kaart) nav.toonOpKaart(dest.guid) else nav.melding(dest.guid)
                is Bestemming.Waarschuwing -> nav.waarschuwing(dest.id)
                is Bestemming.Nieuws -> nav.nieuws(dest.id)
                is Bestemming.Bericht -> { nav.tab = Tab.ACTUEEL; nav.open("bericht/${enc(dest.id)}") }
                is Bestemming.Statistiek -> { nav.tab = Tab.STATISTIEKEN; StatCategorie.van(dest.categorie)?.let { nav.open("statistiek/${it.key}/-") } }
            }
            activity.bestemming = null
        }

        Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
            if (onboarding) {
                Onboarding(onDone = { Settings.onboardingDone = true; onboarding = false })
            } else {
                NavHost(navController, startDestination = "main",
                    enterTransition = { slideInHorizontally { it / 3 } + fadeIn() }, exitTransition = { fadeOut() },
                    popEnterTransition = { fadeIn() }, popExitTransition = { slideOutHorizontally { it / 3 } + fadeOut() }) {
                    composable("main") { MainTabs(nav) }
                    composable("melding/{guid}") { MeldingDetail(dec(it.arguments?.getString("guid") ?: ""), nav) }
                    composable("waarschuwing/{id}") { WaarschuwingDetail(dec(it.arguments?.getString("id") ?: ""), nav) }
                    composable("waarschuwingen") { WaarschuwingenScreen(nav) }
                    composable("nieuws/{id}") { NieuwsDetail(dec(it.arguments?.getString("id") ?: ""), nav) }
                    composable("web") { if (nav.web.isNotEmpty()) NieuwsWebScreen(nav.web, nav) }
                    composable("bewaard") { BewaardScreen(nav) }
                    composable("capcodes") { VolgCapcodesScreen(nav) }
                    composable("helizones") { HeliZonesScreen(nav) }
                    composable("kaartweergave") { KaartWeergaveScreen(nav) }
                    composable("profiel/{id}") { ProfielScreen(dec(it.arguments?.getString("id") ?: ""), nav) }
                    composable("content/{name}") { ContentScreen(it.arguments?.getString("name") ?: "privacy", nav) }
                    composable("changelog") { ChangelogScreen(nav) }
                    composable("afkortingen") { AfkortingenScreen(nav) }
                    composable("regio-indeling") { RegioIndelingScreen(nav) }
                    composable("lijst/{soort}/{waarde}/{naam}") {
                        val waarde = dec(it.arguments?.getString("waarde") ?: "")
                        val naam = dec(it.arguments?.getString("naam") ?: "-").takeIf { n -> n != "-" }
                        MeldingenLijstScreen(if (it.arguments?.getString("soort") == "eenheid") MeldingFilter.Eenheid(waarde, naam) else MeldingFilter.Plaats(waarde), nav)
                    }
                    composable("status") { StatusScreen(nav) }
                    // 2.1.1: Mijn buurt only lives in Filteren; the old route opens that screen.
                    composable("buurt") { FilterScreen(nav) }
                    composable("filteren") { FilterScreen(nav) }
                    composable("notificaties") { NotificatiesScreen(nav) }
                    composable("waarschuwingen-instellingen") { WaarschuwingenInstellingenScreen(nav) }
                    composable("knmi-drempel") { KnmiDrempelScreen(nav) }
                    composable("stookwijzer-instellingen") { StookwijzerInstellingenScreen(nav) }
                    composable("stookwijzer-detail") { StookwijzerDetailScreen(nav) }
                    // 2.1.1 Statistieken: a category with its tabs ("-" = the first tab); official messages in Actueel.
                    composable("statistiek/{cat}/{tab}") { StatCategorieScreen(it.arguments?.getString("cat") ?: "", it.arguments?.getString("tab"), nav) }
                    composable("bericht/{id}") { BerichtDetailScreen(dec(it.arguments?.getString("id") ?: ""), nav) }
                }
                ReviewPrompt()
            }
            if (activity.locked) LockScreen { activity.unlock() }
        }
    }
}

@Composable
private fun MainTabs(nav: Nav) {
    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        contentWindowInsets = WindowInsets(0),
        bottomBar = {
            NavigationBar(containerColor = MaterialTheme.colorScheme.surface) {
                // 2.1.1: Material Symbols (Apache 2.0) closest to the new iOS icons, and the new pager icon.
                val items = listOf(
                    Triple(Tab.PAGER, tr("Pager", "Pager"), painterResource(R.drawable.tab_pager)),
                    Triple(Tab.KAART, tr("Kaart", "Map"), painterResource(R.drawable.tab_kaart)),
                    Triple(Tab.ACTUEEL, tr("Actueel", "Latest"), painterResource(R.drawable.tab_actueel)),
                    Triple(Tab.STATISTIEKEN, tr("Statistieken", "Statistics"), painterResource(R.drawable.tab_statistieken)),
                    Triple(Tab.INSTELLINGEN, tr("Instellingen", "Settings"), painterResource(R.drawable.tab_instellingen)),
                )
                items.forEach { (t, label, icon) ->
                    NavigationBarItem(selected = nav.tab == t, onClick = { nav.tab = t }, icon = { Icon(icon, label, Modifier.size(32.dp)) }, label = null, alwaysShowLabel = false,
                        colors = NavigationBarItemDefaults.colors(selectedIconColor = MaterialTheme.colorScheme.primary, selectedTextColor = MaterialTheme.colorScheme.primary,
                            indicatorColor = MaterialTheme.colorScheme.primary.copy(alpha = 0.12f)))
                }
            }
        },
    ) { pad ->
        Box(Modifier.padding(pad).fillMaxSize()) {
            when (nav.tab) {
                Tab.PAGER -> PagerScreen(nav)
                Tab.KAART -> MapScreen(nav)
                Tab.ACTUEEL -> ActueelScreen(nav)
                Tab.STATISTIEKEN -> StatsScreen(nav)
                Tab.INSTELLINGEN -> SettingsScreen(nav)
            }
        }
    }
}

@Composable
private fun LockScreen(onUnlock: () -> Unit) {
    LaunchedEffect(Unit) { onUnlock() }
    Column(Modifier.fillMaxSize().background(Color(0xFFB00A1A)).systemBarsPadding(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Image(painterResource(R.drawable.app_icon), null, Modifier.size(96.dp))
        Spacer(Modifier.height(16.dp))
        Text("A-Alerts", color = Color.White, fontSize = 24.sp, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(24.dp))
        Button(onClick = onUnlock, colors = ButtonDefaults.buttonColors(containerColor = Color.White, contentColor = Color(0xFFB00A1A))) {
            Icon(Icons.Filled.Lock, null); Spacer(Modifier.width(8.dp)); Text(tr("Ontgrendelen", "Unlock"))
        }
    }
}

/** Top bar used by the detail screens. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BackBar(title: String, nav: Nav, actions: @Composable RowScope.() -> Unit = {}) {
    TopAppBar(
        title = { Text(title, fontWeight = FontWeight.SemiBold, maxLines = 1) },
        navigationIcon = { IconButton(onClick = { nav.back() }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, tr("Terug", "Back")) } },
        actions = actions,
        colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
    )
}
