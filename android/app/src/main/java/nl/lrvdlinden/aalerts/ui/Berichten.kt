package nl.lrvdlinden.aalerts.ui

import android.content.Intent
import android.net.Uri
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
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.outlined.Campaign
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.text.HtmlCompat
import nl.lrvdlinden.aalerts.Fmt
import nl.lrvdlinden.aalerts.R
import nl.lrvdlinden.aalerts.data.*
import nl.lrvdlinden.aalerts.tr

// 2.1.1 Official messages (police news, missing persons, wanted, witness appeals, safety region incidents) in Actueel
// and in the incident timeline: always with their source and a link to the original, images when the source has them.

fun berichtKleur(b: Bericht): Color = when {
    b.isPolitie -> Color(0xFF1E3A8C)
    b.bron == "vnog" -> Color(0xFF48277F)
    else -> Color(0xFFF28B1E)
}

fun berichtIcoon(b: Bericht): Int = when {
    b.isPolitie -> R.drawable.icon_politie
    b.bron == "vnog" -> R.drawable.icon_vnog
    else -> R.drawable.tegel_veiligheidsregios
}

fun berichtLabel(b: Bericht): String = b.bronNaam + " · " + b.soortLabel

fun berichtMeta(b: Bericht): String = listOfNotNull(b.plaats, nieuwsWanneer(b.gepubliceerdAt),
    parseInstant(b.bijgewerkt)?.takeIf { it.isAfter(b.gepubliceerdAt.plusSeconds(60)) }?.let { tr("bijgewerkt ", "updated ") + nieuwsWanneer(it) }).joinToString(" · ")

@Composable
private fun BerichtLabel(b: Bericht) {
    Row(Modifier.background(Color.White, RoundedCornerShape(50)).border(1.dp, Color.Black.copy(alpha = 0.08f), RoundedCornerShape(50)).padding(horizontal = 9.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Image(painterResource(berichtIcoon(b)), null, Modifier.size(16.dp))
        Spacer(Modifier.width(6.dp))
        Text(berichtLabel(b).uppercase(), color = Color.Black, fontSize = 11.sp, fontWeight = FontWeight.Bold, maxLines = 1)
    }
}

/** The photo of the message, or its colour with the source icon when there is none. */
@Composable
private fun BerichtBeeld(b: Bericht, modifier: Modifier, iconSize: Int = 40) {
    val foto = b.alleAfbeeldingen.firstOrNull()
    Box(modifier) {
        NetImage(foto, berichtKleur(b), Modifier.matchParentSize())
        if (foto == null) Image(painterResource(berichtIcoon(b)), null, Modifier.align(Alignment.Center).size(iconSize.dp))
    }
}

/** A message as the first, large card in Actueel. */
@Composable
fun BerichtHero(b: Bericht, onClick: () -> Unit) {
    Box(Modifier.fillMaxWidth().height(230.dp).clip(RoundedCornerShape(22.dp)).clickable(onClick = onClick)) {
        BerichtBeeld(b, Modifier.matchParentSize(), 72)
        Box(Modifier.matchParentSize().background(Brush.verticalGradient(0.4f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.85f))))
        b.afbeeldingCredit?.takeIf { b.alleAfbeeldingen.isNotEmpty() }?.let {
            Text(tr("Foto: ", "Photo: ") + it, color = Color.White, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.align(Alignment.TopEnd).padding(10.dp).background(Color.Black.copy(alpha = 0.55f), RoundedCornerShape(50)).padding(horizontal = 6.dp, vertical = 2.dp))
        }
        Column(Modifier.align(Alignment.BottomStart).padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            BerichtLabel(b)
            Text(b.titel, color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold, maxLines = 3, overflow = TextOverflow.Ellipsis, lineHeight = 24.sp)
            Text(berichtMeta(b), color = Color.White.copy(alpha = 0.85f), fontSize = 12.sp)
        }
    }
}

/** A message as a card in Actueel (thumbnail, label, title, intro, place and time). */
@Composable
fun BerichtRij(b: Bericht, onClick: () -> Unit) {
    Surface(shape = RoundedCornerShape(18.dp), color = MaterialTheme.colorScheme.surface, modifier = Modifier.fillMaxWidth().clickable(onClick = onClick)) {
        Row(Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
            BerichtBeeld(b, Modifier.size(128.dp, 72.dp).clip(RoundedCornerShape(12.dp)))
            Spacer(Modifier.width(12.dp))
            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(berichtLabel(b), color = berichtKleur(b), fontSize = 11.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                Text(b.titel, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 3, overflow = TextOverflow.Ellipsis, lineHeight = 19.sp)
                b.intro?.takeIf { it.isNotBlank() }?.let { Text(it, color = Muted, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis, lineHeight = 17.sp) }
                Text(berichtMeta(b), color = Muted, fontSize = 12.sp)
            }
        }
    }
}

private fun htmlTekst(html: String?): String? = html?.takeIf { it.isNotBlank() }?.let {
    HtmlCompat.fromHtml(it, HtmlCompat.FROM_HTML_MODE_LEGACY).toString().replace(Regex("\n{3,}"), "\n\n").trim().ifBlank { null }
}

/** A message in full: the images large, the text, the updates, and the link to the original. */
@Composable
fun BerichtDetailScreen(id: String, nav: Nav) {
    val ctx = LocalContext.current
    var b by remember(id) { mutableStateOf(BerichtenStore.bericht(id)) }
    var klaar by remember(id) { mutableStateOf(b != null) }
    // Not in the lists (a push, an older message): asked by its id; a withdrawn message is gone (404).
    LaunchedEffect(id) {
        if (b == null) { b = Api.bericht(id)?.also { BerichtenStore.onthoud(it) } ?: run { BerichtenStore.load(force = true); BerichtenStore.bericht(id) } }
        klaar = true
    }
    Scaffold(containerColor = MaterialTheme.colorScheme.background, topBar = {
        BackBar(b?.soortLabel ?: tr("Bericht", "Message"), nav) {
            b?.url?.let { u ->
                IconButton(onClick = { ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "${b?.titel}\n$u"), tr("Delen", "Share"))) }) {
                    Icon(Icons.Outlined.Share, tr("Delen", "Share"))
                }
            }
        }
    }) { pad ->
        val d = b
        if (d == null) {
            Box(Modifier.padding(pad).fillMaxSize(), contentAlignment = Alignment.Center) {
                if (klaar) EmptyState(tr("Bericht niet gevonden", "Message not found"), tr("Het bericht is mogelijk ingetrokken of verwijderd.", "The message may have been withdrawn or removed.")) else CircularProgressIndicator()
            }
            return@Scaffold
        }
        val fotos = d.alleAfbeeldingen
        var groot by remember(d.id) { mutableStateOf(fotos.firstOrNull()) }
        LazyColumn(Modifier.padding(pad).fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            item {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    // Large and never cropped (a photo of a missing or wanted person must stay whole).
                    if (groot != null) Box {
                        NetImage(groot, berichtKleur(d), Modifier.fillMaxWidth().heightIn(max = 420.dp).aspectRatio(4f / 3f).clip(RoundedCornerShape(22.dp)), ContentScale.Fit)
                    } else BerichtBeeld(d, Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(22.dp)), 72)
                    if (fotos.size > 1) LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        items(fotos) { u ->
                            NetImage(u, Color.Gray, Modifier.size(84.dp, 64.dp).clip(RoundedCornerShape(10.dp)).then(if (u == groot) Modifier.border(2.dp, MaterialTheme.colorScheme.primary, RoundedCornerShape(10.dp)) else Modifier).clickable { groot = u })
                        }
                    }
                    d.afbeeldingCredit?.takeIf { fotos.isNotEmpty() }?.let { Text(tr("Foto: ", "Photo: ") + it, color = Muted, fontSize = 11.sp) }
                    Spacer(Modifier.height(4.dp))
                    BerichtLabel(d)
                    Text(d.titel, fontSize = 22.sp, fontWeight = FontWeight.Bold, lineHeight = 27.sp)
                    Text(listOfNotNull(Fmt.day(d.gepubliceerdAt) + " " + Fmt.time(d.gepubliceerdAt), d.plaats,
                        parseInstant(d.bijgewerkt)?.takeIf { it.isAfter(d.gepubliceerdAt.plusSeconds(60)) }?.let { tr("bijgewerkt ", "updated ") + Fmt.dayTime(it) }).joinToString(" · "), color = Muted, fontSize = 13.sp)
                }
            }
            d.intro?.takeIf { it.isNotBlank() }?.let { item { Text(it, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, lineHeight = 24.sp) } }
            htmlTekst(d.tekstHtml)?.let { item { Text(it, fontSize = 16.sp, lineHeight = 23.sp) } }
            if (d.updates.isNotEmpty()) {
                item { Text(tr("Updates", "Updates"), fontSize = 18.sp, fontWeight = FontWeight.Bold) }
                items(d.updates.sortedByDescending { it.tijdAt }) { u ->
                    Row {
                        Box(Modifier.padding(top = 6.dp).size(12.dp).background(berichtKleur(d), CircleShape))
                        Spacer(Modifier.width(12.dp))
                        Surface(shape = RoundedCornerShape(14.dp), color = MaterialTheme.colorScheme.surface, modifier = Modifier.fillMaxWidth()) {
                            Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                u.tijdAt?.let { Text(Fmt.dayTime(it), color = Muted, fontSize = 12.sp) }
                                u.titel?.takeIf { it.isNotBlank() }?.let { Text(it, fontWeight = FontWeight.Bold, fontSize = 15.sp) }
                                Text(htmlTekst(u.tekst) ?: u.tekst, fontSize = 15.sp, lineHeight = 21.sp)
                            }
                        }
                    }
                }
            }
            item {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    d.url?.let { u ->
                        Button(onClick = { runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u))) } }, colors = ButtonDefaults.buttonColors(containerColor = berichtKleur(d)), modifier = Modifier.fillMaxWidth()) {
                            Icon(Icons.AutoMirrored.Filled.OpenInNew, null); Spacer(Modifier.width(8.dp))
                            Text(tr("Lees op ", "Read on ") + (d.bronHost ?: d.bronNaam), color = Color.White, fontWeight = FontWeight.Bold)
                        }
                    }
                    Text(tr("Bron: ", "Source: ") + d.bronNaam + (d.bronHost?.let { " ($it)" } ?: "") + tr(". Officieel bericht, geen melding van de meldkamer.", ". Official message, not a control room alert."), color = Muted, fontSize = 12.sp)
                }
            }
        }
    }
}

/**
 * Incident detail, additive: the official messages linked to this incident (police, safety region, press alarm) with
 * their source and link. Nothing else on the page changes.
 */
@Composable
fun OfficieleBerichten(m: Melding, nav: Nav) {
    var lijst by remember(m.guid) { mutableStateOf<List<Bericht>>(emptyList()) }
    // Only messages of the police (no safety region messages).
    LaunchedEffect(m.guid) { lijst = Api.incidentBerichten(m.incident ?: m.guid).filter { it.isPolitie } }
    if (lijst.isEmpty()) return
    SectionCard(tr("Officiële berichten", "Official messages"), Icons.Outlined.Campaign) {
        Text(tr("Berichten van de politie over dit incident.", "Messages from the police about this incident."), color = Muted, fontSize = 12.sp)
        lijst.forEachIndexed { i, b ->
            if (i > 0) HorizontalDivider()
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable { BerichtenStore.onthoud(b); nav.open("bericht/${enc(b.id)}") }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                BerichtBeeld(b, Modifier.size(64.dp, 48.dp).clip(RoundedCornerShape(8.dp)), 26)
                Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f)) {
                    Text(berichtLabel(b), color = berichtKleur(b), fontSize = 11.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                    Text(b.titel, fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Text(listOfNotNull(Fmt.dayTime(b.gepubliceerdAt), b.bronHost).joinToString(" · "), color = Muted, fontSize = 12.sp)
                }
                Icon(Icons.Filled.ChevronRight, null, tint = Muted)
            }
        }
    }
}
