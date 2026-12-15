package nl.lrvdlinden.aalerts.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import nl.lrvdlinden.aalerts.data.*
import nl.lrvdlinden.aalerts.tr

// "Wat betekent deze melding?": the kind of alert in plain words, every abbreviation in it and the pager text as it came.
// Same build-up as iOS and the website (GET /v1/meldingen/{guid}/uitleg).

private val Rood = Color(0xFFDC2626)
private val LichtRood = Color(0x33DC2626)

/** Red link under the alert text that opens the sheet. */
@Composable
fun UitlegLink(onClick: () -> Unit) {
    Row(Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button, onClick = onClick).padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Outlined.Info, null, tint = Rood, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(6.dp))
        Text(tr("Wat betekent deze melding?", "What does this alert mean?"), color = Rood, fontSize = 15.sp, fontWeight = FontWeight.Medium)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun UitlegSheet(m: Melding, onAfkortingen: () -> Unit, onFeedback: () -> Unit, onDismiss: () -> Unit) {
    val ctx = LocalContext.current
    val pagertekst = m.fullMelding?.takeIf { it.isNotBlank() } ?: m.title
    var uitleg by remember(m.guid) { mutableStateOf<MeldingUitleg?>(null) }
    var fout by remember(m.guid) { mutableStateOf(false) }
    LaunchedEffect(m.guid) {
        try { uitleg = Api.uitleg(m.guid) } catch (e: Exception) {
            // No explanation from the server: the abbreviations from the list on this device, so the sheet is never empty.
            Afkortingen.laad(ctx)
            fout = true
            uitleg = MeldingUitleg.lokaal(pagertekst)
        }
    }
    var gekozen by remember(m.guid) { mutableStateOf<String?>(null) }
    val kies: (String) -> Unit = { id -> gekozen = if (gekozen == id) null else id }

    ModalBottomSheet(onDismissRequest = onDismiss, containerColor = MaterialTheme.colorScheme.background) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                TextButton(onClick = onDismiss) { Text(tr("Klaar", "Done"), color = Rood, fontWeight = FontWeight.SemiBold) }
            }
            val u = uitleg
            if (u == null) {
                Box(Modifier.fillMaxWidth().height(160.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = Rood) }
                return@Column
            }
            if (fout) Text(tr("De uitleg kon nu niet worden geladen. Hieronder staan de afkortingen uit de lijst op je toestel.",
                "The explanation could not be loaded right now. Below are the abbreviations from the list on your device."), color = Muted, fontSize = 13.sp)
            u.soort?.let { s ->
                val d = Dienst.of(s.dienst ?: m.soort.key)
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(8.dp).clip(CircleShape).background(d.color))
                        Spacer(Modifier.width(6.dp))
                        Text(listOfNotNull(d.label, s.groepTekst?.takeIf { it.isNotBlank() }).joinToString(" · "), color = d.textColor, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                    }
                    Text(s.titelTekst, fontSize = 24.sp, fontWeight = FontWeight.Bold, lineHeight = 29.sp)
                    if (s.uitlegTekst.isNotBlank()) Text(s.uitlegTekst, color = Muted, fontSize = 15.sp)
                }
            }
            if (u.afkortingen.isNotEmpty()) {
                Kop(tr("Afkortingen in deze melding", "Abbreviations in this alert"))
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    u.afkortingen.forEach { a ->
                        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).background(if (gekozen == a.id) LichtRood else Color.Transparent)
                            .clickable { kies(a.id) }.padding(horizontal = 6.dp, vertical = 6.dp).semantics(mergeDescendants = true) {},
                            verticalAlignment = Alignment.Top) {
                            Text(a.term, color = Rood, fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, fontSize = 14.sp, modifier = Modifier.width(60.dp))
                            Spacer(Modifier.width(8.dp))
                            Text(a.tekst, fontSize = 14.sp, modifier = Modifier.weight(1f))
                        }
                    }
                }
            } else if (u.soort == null) {
                Text(tr("In deze melding staan geen afkortingen die we kunnen uitleggen.", "This alert has no abbreviations we can explain."), color = Muted, fontSize = 14.sp)
            }
            Kop(tr("Zo kwam het binnen", "How it came in"))
            PagerTekst(u.delen.takeIf { it.isNotEmpty() } ?: listOf(UitlegDeel(pagertekst)), gekozen, kies)
            u.bronTekst?.takeIf { it.isNotBlank() }?.let { Text(it, color = Muted, fontSize = 12.sp) }
            Text(tr("Klopt de uitleg niet? Laat het weten", "Is the explanation wrong? Let us know"), color = Rood, fontSize = 14.sp, fontWeight = FontWeight.Medium,
                modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(role = Role.Button, onClick = onFeedback).padding(vertical = 4.dp))
            Text(tr("Alle afkortingen", "All abbreviations"), color = Rood, fontSize = 12.sp,
                modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(role = Role.Button, onClick = onAfkortingen).padding(vertical = 2.dp))
        }
    }
}

@Composable
private fun Kop(tekst: String) {
    Text(tekst.uppercase(), color = Muted, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.6.sp, modifier = Modifier.padding(top = 6.dp))
}

/** The pager text in monospace; abbreviations red with a dotted line under them, the chosen one on light red. */
@Composable
private fun PagerTekst(delen: List<UitlegDeel>, gekozen: String?, kies: (String) -> Unit) {
    val stijl = TextLinkStyles(SpanStyle(color = Rood))
    val bereiken = remember(delen) {
        var pos = 0
        delen.mapNotNull { d -> val r = d.id?.let { Triple(pos, pos + d.t.length, it) }; pos += d.t.length; r }
    }
    val tekst = remember(delen) {
        buildAnnotatedString {
            delen.forEach { d ->
                val id = d.id
                if (id == null) append(d.t)
                else withLink(LinkAnnotation.Clickable(id, stijl) { kies(id) }) { append(d.t) }
            }
        }
    }
    var layout by remember { mutableStateOf<TextLayoutResult?>(null) }
    val streep = remember { PathEffect.dashPathEffect(floatArrayOf(4f, 4f)) }
    Text(tekst, fontFamily = FontFamily.Monospace, fontSize = 14.sp, lineHeight = 22.sp, onTextLayout = { layout = it },
        modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.6f))
            .padding(14.dp)
            .drawBehind {
                val l = layout ?: return@drawBehind
                bereiken.forEach { (s, e, id) ->
                    if (e <= s || e > l.layoutInput.text.length) return@forEach
                    for (regel in l.getLineForOffset(s)..l.getLineForOffset(e - 1)) {
                        val x1 = if (regel == l.getLineForOffset(s)) l.getHorizontalPosition(s, true) else l.getLineLeft(regel)
                        val x2 = if (regel == l.getLineForOffset(e - 1)) l.getHorizontalPosition(e, true) else l.getLineRight(regel)
                        if (id == gekozen) drawRoundRect(LichtRood, Offset(x1 - 2f, l.getLineTop(regel)), Size(x2 - x1 + 4f, l.getLineBottom(regel) - l.getLineTop(regel)), CornerRadius(6f))
                        val y = l.getLineBaseline(regel) + 3.dp.toPx()
                        drawLine(Rood, Offset(x1, y), Offset(x2, y), strokeWidth = 1.5.dp.toPx(), pathEffect = streep)
                    }
                }
            })
}
