package nl.lrvdlinden.aalerts.ui

import android.Manifest
import android.app.TimePickerDialog
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings as AndroidSettings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Article
import androidx.compose.material.icons.automirrored.outlined.HelpOutline
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Fireplace
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.fragment.app.FragmentActivity
import kotlinx.coroutines.launch
import nl.lrvdlinden.aalerts.BuildConfig
import nl.lrvdlinden.aalerts.MainActivity
import nl.lrvdlinden.aalerts.R
import nl.lrvdlinden.aalerts.data.*
import nl.lrvdlinden.aalerts.push.Push
import nl.lrvdlinden.aalerts.tr

fun hm(m: Int) = "%02d:%02d".format(m / 60, m % 60)

/** Group header above the cards (as the section headers on iOS). */
@Composable
private fun Kop(titel: String) {
    Text(titel.uppercase(), color = Muted, fontSize = 12.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(start = 6.dp, top = 6.dp))
}

/** Footer text under a card (as the section footers on iOS). */
@Composable
private fun Voet(tekst: String) {
    Text(tekst, color = Muted, fontSize = 12.sp, modifier = Modifier.padding(horizontal = 6.dp))
}

/**
 * Instellingen, 2.1.1 layout (same order and names as iOS): Meldingen (Notificaties, Waarschuwingen, Alarmgeluid in de
 * app), Wat je ziet (Filteren, Gevolgde capcodes), Uiterlijk, Beveiliging, Over deze app, Volg ons, Meer apps.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun SettingsScreen(nav: Nav) {
    val ctx = LocalContext.current
    var update by remember { mutableStateOf<ApkInfo?>(null) }
    LaunchedEffect(Unit) { update = Api.apkInfo()?.takeIf { it.build > BuildConfig.VERSION_CODE } }
    val locPerm = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { updateLocation(ctx) }
    LaunchedEffect(Settings.toonAfstand) { if (Settings.toonAfstand) updateLocation(ctx) }

    Scaffold(containerColor = MaterialTheme.colorScheme.background, contentWindowInsets = WindowInsets.statusBars,
        topBar = { TopAppBar(title = { Text(tr("Instellingen", "Settings"), fontWeight = FontWeight.Bold) }, colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background)) }) { pad ->
        Column(Modifier.padding(pad).fillMaxSize().verticalScroll(rememberScrollState()).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            update?.let { u ->
                SectionCard(tr("Nieuwe versie beschikbaar", "New version available"), Icons.Outlined.SystemUpdate) {
                    Text(tr("Versie ${u.version} (${u.build}) staat klaar op a-alerts.nl.", "Version ${u.version} (${u.build}) is ready on a-alerts.nl."), fontSize = 14.sp)
                    u.notes?.let { Text(it, color = Muted, fontSize = 13.sp) }
                    Button(onClick = { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("${BuildConfig.WEBSITE}/android/"))) }) { Text(tr("Bijwerken", "Update")) }
                }
            }
            MeldingenUitBanner()

            // Meldingen
            Kop(tr("Meldingen", "Alerts"))
            SectionCard {
                NavRow(tr("Notificaties", "Notifications"), if (Settings.notificationsEnabled) tr("Aan", "On") else tr("Uit", "Off"), Icons.Outlined.Notifications) { nav.open("notificaties") }
                NavRow(tr("Waarschuwingen", "Warnings"), waarschuwingenSamenvatting(), Icons.Outlined.WarningAmber) { nav.open("waarschuwingen-instellingen") }
                SwitchRow(tr("Alarmgeluid in de app", "Alarm sound in the app"), checked = Settings.alarmSound) { Settings.alarmSound = it }
                if (Settings.alarmSound) {
                    Text(tr("Alarm bij", "Alarm for"), fontSize = 15.sp)
                    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                        SegmentedButton(!Settings.alarmOnlyUrgent, { Settings.alarmOnlyUrgent = false }, SegmentedButtonDefaults.itemShape(0, 2)) { Text(tr("Alle meldingen", "All alerts"), fontSize = 13.sp) }
                        SegmentedButton(Settings.alarmOnlyUrgent, { Settings.alarmOnlyUrgent = true }, SegmentedButtonDefaults.itemShape(1, 2)) { Text(tr("Alleen spoed (A1, P1)", "Urgent only (A1, P1)"), fontSize = 13.sp) }
                    }
                    OutlinedButton(onClick = { InAppAlarm.test(Settings.alarmOnlyUrgent) }, modifier = Modifier.fillMaxWidth()) { Text(tr("Geluid testen", "Test sound")) }
                }
            }
            Voet(tr("Het alarmgeluid klinkt als er een nieuwe melding binnenkomt terwijl de app open is. Het volgt je filters en de stille modus.",
                "The alarm sound plays when a new alert comes in while the app is open. It follows your filters and quiet mode."))

            // Wat je ziet
            Kop(tr("Wat je ziet", "What you see"))
            SectionCard {
                NavRow(tr("Filteren", "Filters"), if (Settings.listFilterActive) tr("Aan", "On") else tr("Uit", "Off"), Icons.Outlined.FilterList) { nav.open("filteren") }
                NavRow(tr("Gevolgde capcodes", "Followed capcodes"), if (Settings.gevolgd.isEmpty()) tr("Geen", "None") else "${Settings.gevolgd.size}", Icons.Outlined.StarBorder) { nav.open("capcodes") }
            }
            Voet(tr("Filteren: disciplines, plaatsen, prioriteit, Mijn buurt en welke meldingen je verbergt. Let op: niet alle meldingen van politie en ambulance staan in de app, omdat deze niet altijd via het P2000-netwerk worden verstuurd.",
                "Filters: services, places, priority, My area and which alerts you hide. Please note: not all police and ambulance alerts appear in the app, because they are not always sent over the P2000 network."))

            // Uiterlijk
            Kop(tr("Uiterlijk", "Appearance"))
            SectionCard {
                Text(tr("Weergave", "Display mode"), fontSize = 15.sp)
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    listOf("systeem" to tr("Systeem", "System"), "licht" to tr("Licht", "Light"), "donker" to tr("Donker", "Dark")).forEachIndexed { i, (k, l) ->
                        SegmentedButton(selected = Settings.appearance == k, onClick = { Settings.appearance = k }, shape = SegmentedButtonDefaults.itemShape(i, 3)) { Text(l, fontSize = 13.sp) }
                    }
                }
                Text(tr("Kaartkleuren", "Map colours"), fontSize = 15.sp)
                Keuzes(listOf("licht" to tr("Licht", "Light"), "donker" to tr("Donker", "Dark"), "auto" to tr("Automatisch", "Automatic")), Settings.kaartThema) { Settings.kaartThema = it }
                SwitchRow(tr("Rustige kaartkleuren", "Muted map colours"), tr("Meldingen en helikopters vallen beter op", "Alerts and helicopters stand out more"), Settings.gedemptKaart) { Settings.gedemptKaart = it }
                SwitchRow(tr("Eigen kleur per helikopter", "Own colour per helicopter"), checked = Settings.heliKleurPerToestel) { Settings.heliKleurPerToestel = it }
                NavRow(tr("Kaart en helikopters", "Map and helicopters"), tr("Routespoor, grootte, eenheden, prestatiemodus", "Route trail, size, units, performance mode"), Icons.Outlined.Map) { nav.open("kaartweergave") }
                SwitchRow(tr("Meldingen groeperen per dag", "Group alerts by day"), checked = Settings.groupByDay) { Settings.groupByDay = it }
                SwitchRow(tr("Verberg bekeken meldingen", "Hide viewed alerts"), checked = Settings.hideRead) { Settings.hideRead = it }
                SwitchRow(tr("Afstand tonen", "Show distance"), tr("Hoe ver een melding van je locatie is", "How far an alert is from your location"), Settings.toonAfstand) {
                    Settings.toonAfstand = it
                    if (it) locPerm.launch(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION))
                }
                if (Build.VERSION.SDK_INT >= 33) NavRow(tr("Taal van de app", "App language"), tr("Nederlands of Engels", "Dutch or English"), Icons.Outlined.Translate) {
                    ctx.startActivity(Intent(AndroidSettings.ACTION_APP_LOCALE_SETTINGS, Uri.parse("package:${ctx.packageName}")))
                }
            }
            Voet(tr("Afstand tonen: de afstand van jouw locatie tot de melding. Je locatie blijft op je apparaat.", "Show distance: the distance from your location to the alert. Your location stays on your device.")
                + "\n" + tr("Je instellingen gaan mee in de Android-back-up (Google), zodat je ze op een nieuwe telefoon terugkrijgt.", "Your settings are part of the Android backup (Google), so you get them back on a new phone."))

            // Beveiliging
            val act = ctx as? MainActivity
            Kop(tr("Beveiliging", "Security"))
            SectionCard {
                SwitchRow(tr("App-vergrendeling", "App lock"), tr("Ontgrendel met vingerafdruk, gezicht of pincode", "Unlock with fingerprint, face or PIN"), Settings.appLock, enabled = act?.canLock == true) { Settings.appLock = it }
            }
            Voet(tr("De app vraagt bij het openen direct om te ontgrendelen.", "The app asks you to unlock as soon as it opens."))

            // Over deze app
            Kop(tr("Over deze app", "About this app"))
            SectionCard {
                StatusNavRow { nav.open("status") }
                NavRow(tr("Hulp en veelgestelde vragen", "Help and FAQ"), icon = Icons.AutoMirrored.Outlined.HelpOutline) { nav.open("content/hulp") }
                NavRow(tr("Afkortingen", "Abbreviations"), icon = Icons.Outlined.Abc) { nav.open("afkortingen") }
                NavRow(tr("Changelog", "Changelog"), icon = Icons.Outlined.NewReleases) { nav.open("changelog") }
                NavRow(tr("Gebruiksvoorwaarden", "Terms of use"), icon = Icons.AutoMirrored.Outlined.Article) { nav.open("content/terms") }
                NavRow(tr("Privacyverklaring", "Privacy statement"), icon = Icons.Outlined.PrivacyTip) { nav.open("content/privacy") }
                NavRow("Disclaimer", icon = Icons.Outlined.Gavel) { nav.open("content/disclaimer") }
                NavRow(tr("Website", "Website"), "a-alerts.nl", Icons.Outlined.Language) { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(BuildConfig.WEBSITE))) }
                ToestelIdRow()
            }
            Voet(tr("Heb je een vraag of werkt iets niet? Geef dit toestel-ID door, dan kunnen we jouw toestel terugvinden. Er staat geen naam of telefoonnummer in.",
                "Got a question or is something not working? Share this device ID so we can find your device. It contains no name or phone number."))

            // Volg ons
            Kop(tr("Volg ons", "Follow us"))
            SectionCard {
                NavRow(tr("WhatsApp-groep", "WhatsApp group"), icon = Icons.Outlined.Forum) { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://chat.whatsapp.com/IgZ5zvVTD25Getrk91nIMf"))) }
            }

            MoreAppsCard()

            Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Image(painterResource(R.drawable.app_icon), null, Modifier.size(56.dp).clip(RoundedCornerShape(14.dp)))
                Text("A-Alerts", fontWeight = FontWeight.Bold)
                Text(tr("Versie", "Version") + " ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE}) · Android", color = Muted, fontSize = 12.sp)
                Text(tr("Bel bij nood altijd 112.", "In an emergency always call 112."), color = Muted, fontSize = 12.sp)
                Text("© ${java.time.Year.now().value} A-Alerts. All rights reserved.", color = Muted, fontSize = 12.sp)
                Text(tr("Made & Powered by PixelForges", "Made & Powered by PixelForges"), color = Muted, fontSize = 12.sp,
                    modifier = Modifier.clickable { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://pixelforges.nl"))) })
            }
        }
    }
}

/** Value of the row Waarschuwingen: the warnings with a push (as iOS). */
private fun waarschuwingenSamenvatting(): String =
    listOfNotNull("NL-Alert".takeIf { Settings.pushAan("nlalert") }, "Burgernet".takeIf { Settings.pushAan("burgernet") }, "KNMI".takeIf { Settings.pushAan("knmi") },
        "AMBER".takeIf { Settings.pushAan("amber") }, "VNOG".takeIf { Settings.pushAan("vnog") }).joinToString(", ").ifEmpty { tr("Uit", "Off") }

/**
 * Instellingen › Notificaties (as iOS NotificationSettingsView): push on/off, profiles, extra notifications (large
 * incident, helicopters in your zone), news, Mijn buurt (link to Filteren), quiet mode and the test notification.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun NotificatiesScreen(nav: Nav) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    var testResult by remember { mutableStateOf<String?>(null) }
    var systemAllowed by remember { mutableStateOf(Push.systemAllowed) }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        systemAllowed = Push.systemAllowed
        if (ok) Settings.notificationsEnabled = true
    }
    Scaffold(containerColor = MaterialTheme.colorScheme.background, topBar = { BackBar(tr("Notificaties", "Notifications"), nav) }) { pad ->
        Column(Modifier.padding(pad).fillMaxSize().verticalScroll(rememberScrollState()).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            SectionCard {
                if (!Push.available) {
                    Text(tr("Deze versie is gebouwd zonder pushmeldingen.", "This version was built without push notifications."), color = Muted, fontSize = 13.sp)
                } else {
                    SwitchRow(tr("Pushmeldingen", "Push notifications"), checked = Settings.notificationsEnabled && systemAllowed) { on ->
                        if (on && !Push.systemAllowed) {
                            if (Build.VERSION.SDK_INT >= 33) permission.launch(Manifest.permission.POST_NOTIFICATIONS)
                            else ctx.startActivity(Intent(AndroidSettings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(AndroidSettings.EXTRA_APP_PACKAGE, ctx.packageName))
                        } else Settings.notificationsEnabled = on
                    }
                    if (Settings.notificationsEnabled && !systemAllowed) {
                        Text(tr("Meldingen staan uit in Android. Zet ze aan bij de app-instellingen.", "Notifications are off in Android. Turn them on in the app settings."), color = MaterialTheme.colorScheme.error, fontSize = 13.sp)
                    }
                    if (Build.VERSION.SDK_INT >= 26) NavRow(tr("Geluid en trillen per soort", "Sound and vibration per type"), tr("Android-meldingskanalen", "Android notification channels"), Icons.Outlined.VolumeUp) {
                        ctx.startActivity(Intent(AndroidSettings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(AndroidSettings.EXTRA_APP_PACKAGE, ctx.packageName))
                    }
                }
            }
            Voet(tr("Je krijgt een pushmelding zodra er een nieuwe melding is die bij je keuzes past.", "You get a push notification as soon as there is a new alert that matches your choices."))
            // As iOS: with push off only the switch; profiles, extra notifications, news, Mijn buurt, quiet mode and the test are hidden.
            if (Push.available && Settings.notificationsEnabled) {
            MeldingenUitBanner()

            Kop(tr("Profielen", "Profiles"))
            SectionCard {
                Settings.profielen.forEach { p ->
                    NavRow(p.naam + if (!p.actief) tr(" (uit)", " (off)") else "", p.samenvatting + " · " + p.tijdSamenvatting) { nav.open("profiel/${enc(p.id)}") }
                }
                if (Settings.profielen.size < MeldingProfiel.MAX) TextButton(onClick = {
                    val p = MeldingProfiel(naam = tr("Profiel ${Settings.profielen.size + 1}", "Profile ${Settings.profielen.size + 1}"))
                    Settings.profielen = Settings.profielen + p
                    nav.open("profiel/${enc(p.id)}")
                }) { Icon(Icons.Filled.Add, null); Spacer(Modifier.width(6.dp)); Text(tr("Profiel toevoegen", "Add profile")) }
            }
            Voet(tr("Tot ${MeldingProfiel.MAX} profielen, elk met eigen plaatsen, disciplines, waarschuwingen en tijden.", "Up to ${MeldingProfiel.MAX} profiles, each with its own places, services, warnings and times."))

            ExtraMeldingenCard(nav)

            run {
                Kop(tr("Nieuws", "News"))
                SectionCard {
                    SwitchRow(tr("Liveblogs", "Live blogs"), tr("Een pushmelding als A-Alerts een bericht toevoegt aan een liveblog van een melding die je volgt", "A notification when A-Alerts adds a message to a live blog of an alert you follow"), Settings.pushNieuwsLiveblog) { Settings.pushNieuwsLiveblog = it }
                    SwitchRow(tr("Politienieuws", "Police news"), tr("Nieuwe berichten van de politie over je plaatsen", "New police messages about your places"), Settings.pushNieuwsPolitie) { Settings.pushNieuwsPolitie = it }
                    SwitchRow("112 Nieuws", tr("Nieuwe artikelen van 112nieuws.net over je plaatsen", "New articles from 112nieuws.net about your places"), Settings.pushNieuwsRegio) { Settings.pushNieuwsRegio = it }
                }
            }

            // 2.1.1 Databronnen: official messages and new statistics, each on its own (off by default).
            Kop(tr("Officiële berichten", "Official messages"))
            SectionCard {
                SwitchRow(tr("Opsporingsberichten", "Wanted notices"), tr("Nieuwe opsporingsberichten van de politie in je gebied", "New wanted notices from the police in your area"), Settings.pushOpsporing) { Settings.pushOpsporing = it }
                SwitchRow(tr("Vermissingen", "Missing persons"), tr("Nieuwe vermissingen die de politie in je gebied meldt", "New missing persons the police report in your area"), Settings.pushVermissing) { Settings.pushVermissing = it }
                SwitchRow(tr("Getuigenoproepen", "Witness appeals"), tr("Oproepen van de politie aan getuigen in je gebied", "Police appeals for witnesses in your area"), Settings.pushGetuigen) { Settings.pushGetuigen = it }
                SwitchRow(tr("Persalarm politie", "Police press alarm"), tr("Incidenten die de politie via persalarm meldt", "Incidents the police report through a press alarm"), Settings.pushPersalarm) { Settings.pushPersalarm = it }
                SwitchRow(tr("Veiligheidsregio-incidenten", "Safety region incidents"), tr("Grotere incidenten en crisiscommunicatie van de veiligheidsregio", "Major incidents and crisis communication of the safety region"), Settings.pushVrIncidenten) { Settings.pushVrIncidenten = it }
                SwitchRow(tr("Officiële incidentupdates", "Official incident updates"), tr("Een nieuw officieel bericht bij een incident dat je volgt", "A new official message about an incident you follow"), Settings.pushIncidentUpdates) { Settings.pushIncidentUpdates = it }
            }
            Voet(tr("Politienieuws en VNOG-incidenten stel je in bij Nieuws en bij Waarschuwingen. Over hetzelfde incident krijg je één melding, ook als meerdere bronnen erover berichten.",
                "Police news and VNOG incidents are set under News and Warnings. You get one notification per incident, also when several sources report on it."))

            Kop(tr("Nieuwe statistieken", "New statistics"))
            SectionCard {
                SwitchRow(tr("Politiestatistieken", "Police statistics"), tr("Als de politie cijfers over een nieuwe periode publiceert", "When the police publish figures for a new period"), Settings.pushStatPolitie) { Settings.pushStatPolitie = it }
                SwitchRow(tr("Brandweerstatistieken", "Fire brigade statistics"), tr("Als er brandweercijfers over een nieuwe periode zijn", "When fire brigade figures for a new period are published"), Settings.pushStatBrandweer) { Settings.pushStatBrandweer = it }
                SwitchRow(tr("Ambulancestatistieken", "Ambulance statistics"), tr("Als er ambulancecijfers over een nieuwe periode zijn", "When ambulance figures for a new period are published"), Settings.pushStatAmbulance) { Settings.pushStatAmbulance = it }
            }
            Voet(tr("Alleen bij een nieuwe gegevensperiode voor je gebied, niet bij correcties van oudere cijfers.", "Only for a new data period for your area, not for corrections of older figures."))

            // Mijn buurt is set in Filteren; here only what it is, with a link.
            SectionCard {
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable { nav.open("filteren") }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Outlined.MyLocation, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(22.dp))
                    Spacer(Modifier.width(12.dp))
                    Text(tr("Mijn buurt: ", "My area: ") + mijnBuurtWaarde(), fontSize = 15.sp, modifier = Modifier.weight(1f))
                    Text(tr("Wijzigen", "Change"), color = MaterialTheme.colorScheme.primary, fontSize = 15.sp)
                }
            }
            Voet(tr("Met Mijn buurt krijg je voor alle profielen alleen meldingen binnen de gekozen afstand. Je stelt het in bij Filteren.", "With My area you only get notifications within the chosen distance, for all profiles. You set it up under Filters."))

            Kop(tr("Stille modus", "Quiet mode"))
            SectionCard {
                SwitchRow(tr("Stille modus", "Quiet mode"), tr("Geen meldingen tussen ${hm(Settings.quietFrom)} en ${hm(Settings.quietTo)}", "No notifications between ${hm(Settings.quietFrom)} and ${hm(Settings.quietTo)}"), Settings.quietMode) { Settings.quietMode = it }
                if (Settings.quietMode) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    OutlinedButton(onClick = { TimePickerDialog(ctx, { _, h, m -> Settings.quietFrom = h * 60 + m }, Settings.quietFrom / 60, Settings.quietFrom % 60, true).show() }, Modifier.weight(1f)) { Text(tr("Van ", "From ") + hm(Settings.quietFrom)) }
                    OutlinedButton(onClick = { TimePickerDialog(ctx, { _, h, m -> Settings.quietTo = h * 60 + m }, Settings.quietTo / 60, Settings.quietTo % 60, true).show() }, Modifier.weight(1f)) { Text(tr("Tot ", "Until ") + hm(Settings.quietTo)) }
                }
                SwitchRow(tr("Kritieke meldingen", "Critical alerts"), tr("A0, A1 en P1 komen ook in de stille modus door", "A0, A1 and P1 still come through in quiet mode"), Settings.criticalAlerts) { Settings.criticalAlerts = it }
            }
            Voet(tr("Zet de stille modus aan om in het ingestelde tijdsblok geen pushmeldingen te krijgen. Met 'Kritieke meldingen' komen spoedmeldingen ook in de stille modus door.",
                "Turn on quiet mode to get no push notifications during the set time. With 'Critical alerts', urgent alerts still come through in quiet mode."))

            SectionCard {
                Button(onClick = { scope.launch { testResult = Push.sendTest() ?: tr("Verstuurd. Zie je niets binnen een halve minuut? Kijk bij Instellingen › Apps › A-Alerts › Meldingen en zet batterijbesparing voor A-Alerts uit.", "Sent. Nothing within half a minute? Check Settings › Apps › A-Alerts › Notifications and turn off battery optimisation for A-Alerts.") } }, modifier = Modifier.fillMaxWidth()) {
                    Text(tr("Stuur een testmelding", "Send a test notification"))
                }
                testResult?.let { Text(it, color = Muted, fontSize = 13.sp) }
            }
            }
        }
    }
}

/**
 * Instellingen › Waarschuwingen (new on Android in 2.1.1, as iOS WaarschuwingenOverzichtView): one push switch per
 * source across all profiles, the KNMI threshold, and the list of all warnings. Same server fields as before/iOS.
 */
@Composable
fun WaarschuwingenInstellingenScreen(nav: Nav) {
    Scaffold(containerColor = MaterialTheme.colorScheme.background, topBar = { BackBar(tr("Waarschuwingen", "Warnings"), nav) }) { pad ->
        Column(Modifier.padding(pad).fillMaxSize().verticalScroll(rememberScrollState()).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Kop(tr("Pushmeldingen", "Push notifications"))
            SectionCard {
                BronRij("nlalert", "NL-Alert", tr("Waarschuwingen van de overheid bij noodsituaties, zoals een grote brand of gevaarlijke stoffen.", "Government warnings in emergencies, such as a major fire or hazardous substances."))
                BronRij("burgernet", "Burgernet", tr("Oproepen van de politie om mee te kijken, bijvoorbeeld bij een vermissing.", "Police calls asking the public to look out, for example for a missing person."))
                BronRij("amber", "AMBER Alert", tr("Landelijke oproep van de politie als een kind vermist is en in levensgevaar kan zijn.", "National police call when a child is missing and may be in danger."))
                BronRij("vermistkind", tr("Vermist Kind Alert", "Missing Child Alert"), tr("Regionale oproep van de politie bij een vermist kind, als het zoekgebied in het werkgebied valt (Apeldoorn, alle dorpen en buurtschappen, en Teuge).", "Regional police call for a missing child, when the search area lies in the working area (Apeldoorn, all its villages and hamlets, and Teuge)."))
                BronRij("vnog", tr("VNOG-incidenten", "VNOG incidents"), tr("Grote incidenten waarover de Veiligheidsregio Noord- en Oost-Gelderland bericht: een melding bij een nieuw incident, elke update, een hogere GRIP en de afsluiting. Alleen de gemeente Apeldoorn en Teuge.", "Major incidents the safety region Noord- en Oost-Gelderland reports on: a notification for a new incident, every update, a higher GRIP level and the closing. Only the municipality of Apeldoorn and Teuge."))
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable { nav.open("knmi-drempel") }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Image(painterResource(R.drawable.icon_knmi), null, Modifier.size(30.dp))
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(tr("KNMI-weerwaarschuwingen", "KNMI weather warnings"), fontSize = 15.sp)
                        Text(tr("Code geel, oranje en rood bij gevaarlijk weer.", "Code yellow, orange and red for dangerous weather."), color = Muted, fontSize = 12.sp)
                    }
                    Text(knmiSamenvatting(), color = Muted, fontSize = 14.sp)
                    Icon(Icons.Filled.ChevronRight, null, tint = Muted)
                }
                // 2.1.1 Stookwijzer (RIVM): own screen with place, notification from orange or red, and the advice now.
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable { nav.open("stookwijzer-instellingen") }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(30.dp).clip(RoundedCornerShape(8.dp)).background(Color(0xFFF08C00)), contentAlignment = Alignment.Center) {
                        Icon(Icons.Filled.Fireplace, null, tint = Color.White, modifier = Modifier.size(18.dp))
                    }
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(tr("Stookwijzer", "Wood burning advice"), fontSize = 15.sp)
                        Text(tr("Stookadvies van het RIVM voor je plaats.", "Wood burning advice of the RIVM for your place."), color = Muted, fontSize = 12.sp)
                    }
                    Text(if (Settings.stookAan && Settings.stookHeeftPlek) (if (Settings.stookVanaf == "rood") tr("Rood", "Red") else tr("Oranje", "Orange")) else tr("Uit", "Off"), color = Muted, fontSize = 14.sp)
                    Icon(Icons.Filled.ChevronRight, null, tint = Muted)
                }
            }
            Voet(tr("Geldt voor al je profielen; per profiel aanpassen kan bij Notificaties › Profielen. Je krijgt een waarschuwing als die de plaatsen van een profiel raakt (geen plaatsen gekozen = het hele werkgebied) en, als Mijn buurt aan staat, ook binnen je straal valt.",
                "Applies to all your profiles; you can change it per profile under Notifications › Profiles. You get a warning when it touches the places of a profile (no places chosen = the whole area) and, when My area is on, also falls within your radius."))
            SectionCard {
                NavRow(tr("Alle waarschuwingen", "All warnings"), icon = Icons.Outlined.ListAlt) { nav.open("waarschuwingen") }
            }
            Voet(tr("Een NL-Alert komt ook via je telefoon zelf binnen, vaak iets eerder dan via deze app. Hier lees je hem rustig terug en zie je het gebied op de kaart.",
                "An NL-Alert also arrives through your phone itself, often a little earlier than through this app. Here you can read it back calmly and see the area on the map."))
        }
    }
}

@Composable
private fun BronRij(bron: String, titel: String, tekst: String) {
    val aan = Settings.pushAan(bron)
    Row(Modifier.fillMaxWidth().clickable { Settings.zetPush(bron, !aan) }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Image(painterResource(bronIcoon(bron)), null, Modifier.size(30.dp))
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(titel, fontSize = 15.sp)
            Text(tekst, color = Muted, fontSize = 12.sp)
        }
        Spacer(Modifier.width(8.dp))
        Switch(checked = aan, onCheckedChange = { Settings.zetPush(bron, it) })
    }
}

private fun bronIcoon(bron: String) = when (bron) {
    "nlalert" -> R.drawable.icon_nlalert; "burgernet" -> R.drawable.icon_burgernet; "amber" -> R.drawable.icon_amber
    "vermistkind" -> R.drawable.icon_vermistkind; "vnog" -> R.drawable.icon_vnog; else -> R.drawable.icon_knmi
}

/** Highest-sensitivity KNMI code across the profiles: "yellow", "orange", "red" or "" (off), as iOS. */
private fun knmiHuidig(): String { val c = Settings.knmiCodes; return when { c.isEmpty() -> ""; "yellow" in c -> "yellow"; "orange" in c -> "orange"; else -> "red" } }
private fun knmiSamenvatting() = when (knmiHuidig()) { "" -> tr("Uit", "Off"); "yellow" -> tr("Geel", "Yellow"); "orange" -> tr("Oranje", "Orange"); else -> tr("Rood", "Red") }

/** From which KNMI code a push comes (all profiles), plus the extra KNMI pushes (as iOS KnmiDrempelView / KnmiCodesView). */
@Composable
fun KnmiDrempelScreen(nav: Nav) {
    Scaffold(containerColor = MaterialTheme.colorScheme.background, topBar = { BackBar(tr("KNMI-weerwaarschuwingen", "KNMI weather warnings"), nav) }) { pad ->
        Column(Modifier.padding(pad).fillMaxSize().verticalScroll(rememberScrollState()).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            SectionCard {
                val huidig = knmiHuidig()
                listOf(Triple("yellow", tr("Vanaf code geel", "From code yellow"), Color(0xFFFFD500)), Triple("orange", tr("Vanaf code oranje", "From code orange"), Color(0xFFFF8A00)),
                    Triple("red", tr("Alleen code rood", "Code red only"), Color(0xFFE30613)), Triple("", tr("Uit", "Off"), Muted)).forEach { (code, titel, kleur) ->
                    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable {
                        Settings.knmiCodes = when (code) { "yellow" -> setOf("yellow", "orange", "red"); "orange" -> setOf("orange", "red"); "red" -> setOf("red"); else -> emptySet() }
                    }.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(14.dp).clip(androidx.compose.foundation.shape.CircleShape).background(kleur))
                        Spacer(Modifier.width(12.dp))
                        Text(titel, fontSize = 15.sp, modifier = Modifier.weight(1f))
                        if (huidig == code) Icon(Icons.Filled.Check, null, tint = MaterialTheme.colorScheme.primary)
                    }
                }
            }
            Voet(tr("Bij een hogere code krijg je opnieuw een pushmelding (bijvoorbeeld als geel oranje wordt).", "When the code is raised you get another notification (for example when yellow becomes orange)."))
            Kop(tr("Extra meldingen", "Extra notifications"))
            SectionCard {
                SwitchRow(tr("Een uur voordat de code ingaat", "One hour before the code starts"), checked = Settings.pushKnmiVooraf) { Settings.pushKnmiVooraf = it }
                SwitchRow(tr("Als de code is opgeheven", "When the code is lifted"), checked = Settings.pushKnmiOpgeheven) { Settings.pushKnmiOpgeheven = it }
            }
            Voet(tr("Alleen voor de codes die je hierboven kiest. Vooraf: als de waarschuwing al eerder bekend was. Opgeheven: als er voor dit weer geen code meer geldt (code groen).",
                "Only for the codes you choose above. In advance: when the warning was known earlier. Lifted: when no code applies for this weather any more (code green)."))
        }
    }
}

/** "Meer apps van de ontwikkelaar" (same card as in the Apple apps). */
@Composable
fun MoreAppsCard() {
    val ctx = LocalContext.current
    SectionCard(tr("Meer apps van de ontwikkelaar", "More apps by the developer"), Icons.Outlined.Apps) {
        Text(tr("Bekijk alle apps van LRvdLinden: voor iPhone, iPad, Mac, Apple TV, Homey en Android.", "See all apps by LRvdLinden: for iPhone, iPad, Mac, Apple TV, Homey and Android."), color = Muted, fontSize = 13.sp)
        OutlinedButton(onClick = { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://lrvdlinden.app"))) }) { Text(tr("Bekijk", "View")) }
    }
}
