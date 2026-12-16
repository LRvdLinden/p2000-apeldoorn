package nl.lrvdlinden.aalerts.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.automirrored.outlined.ShowChart
import androidx.compose.material.icons.automirrored.outlined.Sort
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.serialization.json.*
import nl.lrvdlinden.aalerts.Fmt
import nl.lrvdlinden.aalerts.data.*
import nl.lrvdlinden.aalerts.isDutch
import nl.lrvdlinden.aalerts.tr
import java.text.NumberFormat
import java.util.Locale
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.roundToInt

// 2.1.1 Statistieken: one renderer for every StatBlock (contract §2), with interactive charts in Compose Canvas.

/** Colours per service (contract §16), in the tints the app already uses. */
fun statKleur(key: String?): Color = when (key) {
    "politie" -> Dienst.POLITIE.color
    "brandweer" -> Dienst.BRANDWEER.color
    "ambulance" -> Dienst.AMBULANCE.color
    "heli", "helikopters" -> Color(0xFF16A34A)
    "p2000" -> Color(0xFF7C3AED)
    else -> Color(0xFF6B7280)
}

/** Text colour on light backgrounds for a service colour (yellow is too light for text). */
fun statTekstKleur(key: String?): Color = if (key == "ambulance") Dienst.AMBULANCE.textColor else statKleur(key)

private val nlLocale: Locale get() = if (isDutch) Locale("nl", "NL") else Locale.UK

/** "5.123", "4,5 min", "93 %", "—". Never invents a value. */
fun statGetal(w: Double?, eenheid: String? = null): String {
    if (w == null) return "—"
    val nf = NumberFormat.getNumberInstance(nlLocale).apply { maximumFractionDigits = if (abs(w) < 10 && w % 1.0 != 0.0) 1 else if (w % 1.0 != 0.0) 1 else 0 }
    val e = (eenheid ?: "").lowercase()
    return when {
        e == "" || e == "aantal" || e == "count" -> nf.format(w)
        e == "procent" || e == "%" || e == "pct" -> nf.format(w) + " %"
        e == "minuten" || e == "min" -> nf.format(w) + " min"
        e == "seconden" || e == "sec" || e == "s" -> if (w >= 120) nf.format(w / 60.0) + " min" else nf.format(w) + " s"
        e == "uur" || e == "uren" -> nf.format(w) + tr(" uur", " h")
        e == "per_1000" || e == "per 1000" -> nf.format(w) + tr(" per 1.000", " per 1,000")
        else -> nf.format(w) + " " + eenheid
    }
}

/** Value of a key figure: 0, unknown and not available stay apart. */
fun kerncijferTekst(k: Kerncijfer): String = when (k.status) {
    "nul" -> statGetal(0.0, k.eenheid)
    "onbekend" -> tr("Onbekend", "Unknown")
    "niet_beschikbaar" -> tr("Niet beschikbaar", "Not available")
    else -> if (k.waarde == null) tr("Onbekend", "Unknown") else statGetal(k.waarde, k.eenheid)
}

fun eenheidLabel(e: String?): String? = when ((e ?: "").lowercase()) {
    "", "aantal", "count" -> tr("aantal", "count")
    "procent", "%", "pct" -> tr("procent", "percent")
    "minuten", "min" -> tr("minuten", "minutes")
    "seconden", "sec", "s" -> tr("seconden", "seconds")
    "per_1000" -> tr("per 1.000 inwoners", "per 1,000 inhabitants")
    else -> e
}

fun niveauLabel(n: String?): String? = when (n) {
    "land" -> tr("Heel Nederland", "The Netherlands")
    "provincie" -> tr("Provincie", "Province")
    "veiligheidsregio" -> tr("Veiligheidsregio", "Safety region")
    "ambulanceregio" -> tr("Ambulanceregio", "Ambulance region")
    "politieregio", "eenheid" -> tr("Politie-eenheid", "Police unit")
    "gemeente" -> tr("Gemeente", "Municipality")
    "plaats" -> tr("Plaats", "Place")
    "wijk" -> tr("Wijk", "District")
    "buurt" -> tr("Buurt", "Neighbourhood")
    null -> null
    else -> n.replaceFirstChar { it.uppercase() }
}

@Composable
fun KerncijferTegel(k: Kerncijfer, modifier: Modifier = Modifier, standaardKleur: String? = null, onClick: (() -> Unit)? = null) {
    val kleur = statKleur(k.kleur ?: standaardKleur)
    val tekstKleur = statTekstKleur(k.kleur ?: standaardKleur)
    Column(modifier.clip(RoundedCornerShape(14.dp)).background(kleur.copy(alpha = 0.10f))
        .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier).padding(12.dp)
        .semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            Text(k.label, color = tekstKleur, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
            if (onClick != null) Icon(Icons.Filled.ChevronRight, null, tint = Muted, modifier = Modifier.size(16.dp))
        }
        val tekst = kerncijferTekst(k)
        val getal = k.status != "onbekend" && k.status != "niet_beschikbaar" && (k.waarde != null || k.status == "nul")
        Text(tekst, fontSize = if (getal) 24.sp else 15.sp, fontWeight = FontWeight.Bold, color = if (getal) MaterialTheme.colorScheme.onSurface else Muted, maxLines = 1)
        k.veranderingPct?.takeIf { getal }?.let { p ->
            val omhoog = p > 0
            val nl = NumberFormat.getNumberInstance(nlLocale).apply { maximumFractionDigits = 1 }
            Text((if (p == 0.0) "= " else if (omhoog) "▲ +" else "▼ −") + nl.format(abs(p)) + " %" + (k.vorige?.let { tr(" (was ", " (was ") + statGetal(it, k.eenheid) + ")" } ?: ""),
                fontSize = 11.sp, color = Muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        k.per1000?.takeIf { getal }?.let { Text(statGetal(it) + tr(" per 1.000 inwoners", " per 1,000 inhabitants"), fontSize = 11.sp, color = Muted, maxLines = 1) }
        k.periode?.label?.let { Text(it, fontSize = 11.sp, color = Muted, maxLines = 1) }
        k.uitleg?.takeIf { it.isNotBlank() }?.let { Text(it, fontSize = 11.sp, color = Muted, maxLines = 2, overflow = TextOverflow.Ellipsis) }
        k.bronNaam?.let { Text(tr("Bron: ", "Source: ") + it, fontSize = 10.sp, color = Muted, maxLines = 1, overflow = TextOverflow.Ellipsis) }
        if (k.voorlopig == true) Text(tr("Voorlopig", "Provisional"), fontSize = 10.sp, color = Color(0xFFB45309), fontWeight = FontWeight.SemiBold)
    }
}

@Composable
fun KerncijfersRaster(lijst: List<Kerncijfer>, kolommen: Int, standaardKleur: String?, onClick: ((Kerncijfer) -> (() -> Unit)?)? = null) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        lijst.chunked(kolommen).forEach { rij ->
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.height(IntrinsicSize.Min)) {
                rij.forEach { k -> KerncijferTegel(k, Modifier.weight(1f).fillMaxHeight(), standaardKleur, onClick?.invoke(k)) }
                repeat(kolommen - rij.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** Line or bar chart; tap a point to see its value (and the value it is compared with). */
@Composable
fun ReeksGrafiek(r: StatReeks, standaardKleur: String?) {
    val kleur = statKleur(r.kleur ?: standaardKleur)
    val grijs = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.45f)
    val raster = MaterialTheme.colorScheme.outlineVariant
    val punten = r.punten
    val vergelijk = r.vergelijk.orEmpty()
    if (punten.isEmpty()) { Text(tr("Geen gegevens in deze periode.", "No data in this period."), color = Muted, fontSize = 13.sp); return }
    var gekozen by remember(r) { mutableStateOf<Int?>(null) }
    val max = ((punten + vergelijk).mapNotNull { it.waarde }.maxOrNull() ?: 0.0).coerceAtLeast(1.0)
    val staaf = r.type == "staaf" || r.type == "bar"
    val i = gekozen
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        // The value of the tapped point (or the last one).
        val toon = i ?: punten.indexOfLast { it.waarde != null }.takeIf { it >= 0 }
        Row(verticalAlignment = Alignment.Bottom) {
            if (toon != null) {
                val p = punten[toon]
                Text(statGetal(p.waarde, r.eenheid), fontSize = 18.sp, fontWeight = FontWeight.Bold)
                Spacer(Modifier.width(6.dp))
                Text((p.label ?: p.x) + (if (p.voorlopig) tr(" · voorlopig", " · provisional") else "") +
                    (vergelijk.getOrNull(toon)?.let { v -> "  ·  " + (r.vergelijkLabel ?: v.label ?: v.x) + ": " + statGetal(v.waarde, r.eenheid) } ?: ""),
                    color = Muted, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(bottom = 2.dp))
            }
        }
        Canvas(Modifier.fillMaxWidth().height(150.dp)
            .semantics { contentDescription = r.label + ": " + punten.joinToString { (it.label ?: it.x) + " " + statGetal(it.waarde, r.eenheid) } }
            .pointerInput(r) {
                detectTapGestures { o ->
                    val w = size.width / punten.size.toFloat()
                    gekozen = (o.x / w).toInt().coerceIn(0, punten.size - 1)
                }
            }) {
            val n = punten.size
            val w = size.width / n
            for (g in 1..3) { val y = size.height * g / 4f; drawLine(raster, Offset(0f, y), Offset(size.width, y), 1f) }
            if (staaf) {
                punten.forEachIndexed { k, p ->
                    vergelijk.getOrNull(k)?.waarde?.let { v ->
                        val h = (size.height * v / max).toFloat()
                        drawRoundRect(grijs, Offset(k * w + w * 0.1f, size.height - h), Size(w * 0.8f, h), CornerRadius(3f))
                    }
                    val v = p.waarde ?: return@forEachIndexed
                    val h = (size.height * v / max).toFloat()
                    val c = if (p.voorlopig) kleur.copy(alpha = 0.5f) else if (i == null || i == k) kleur else kleur.copy(alpha = 0.55f)
                    drawRoundRect(c, Offset(k * w + w * (if (vergelijk.isEmpty()) 0.15f else 0.28f), size.height - h), Size(w * (if (vergelijk.isEmpty()) 0.7f else 0.44f), h), CornerRadius(3f))
                }
            } else {
                fun lijn(lijst: List<StatPunt>, c: Color, gestippeld: Boolean) {
                    var vorige: Offset? = null
                    lijst.forEachIndexed { k, p ->
                        val v = p.waarde ?: run { vorige = null; return@forEachIndexed }
                        val pt = Offset(k * w + w / 2, size.height - (size.height * v / max).toFloat())
                        vorige?.let { a -> drawLine(c, a, pt, 5f, StrokeCap.Round, pathEffect = if (gestippeld || p.voorlopig) PathEffect.dashPathEffect(floatArrayOf(10f, 8f)) else null) }
                        vorige = pt
                    }
                }
                if (vergelijk.isNotEmpty()) lijn(vergelijk, grijs, true)
                lijn(punten, kleur, false)
                punten.forEachIndexed { k, p ->
                    val v = p.waarde ?: return@forEachIndexed
                    val pt = Offset(k * w + w / 2, size.height - (size.height * v / max).toFloat())
                    if (i == k) { drawLine(raster, Offset(pt.x, 0f), Offset(pt.x, size.height), 2f); drawCircle(kleur, 9f, pt); drawCircle(Color.White, 4f, pt) }
                    else if (n <= 24) drawCircle(if (p.voorlopig) kleur.copy(alpha = 0.5f) else kleur, 5f, pt)
                }
            }
        }
        // First, middle and last label under the chart.
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            val idx = listOf(0, punten.size / 2, punten.size - 1).distinct()
            idx.forEach { Text(punten[it].label ?: punten[it].x, color = Muted, fontSize = 10.sp, maxLines = 1) }
        }
        if (vergelijk.isNotEmpty() || punten.any { it.voorlopig }) Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(10.dp).clip(RoundedCornerShape(2.dp)).background(kleur)); Text(" " + r.label + "   ", fontSize = 11.sp, color = Muted)
            if (vergelijk.isNotEmpty()) { Box(Modifier.size(10.dp).clip(RoundedCornerShape(2.dp)).background(grijs)); Text(" " + (r.vergelijkLabel ?: tr("Vergelijking", "Comparison")) + "   ", fontSize = 11.sp, color = Muted) }
            if (punten.any { it.voorlopig }) Text(tr("Lichter/gestippeld = voorlopig", "Lighter/dashed = provisional"), fontSize = 11.sp, color = Muted)
        }
        Text(tr("Tik op de grafiek voor de waarde.", "Tap the chart for the value."), color = Muted, fontSize = 10.sp)
    }
}

/** Horizontal bars, tap a row for its share. */
@Composable
fun HBarLijst(v: StatVerdeling, standaardKleur: String?, onItem: ((VerdelingItem) -> Unit)? = null) {
    val kleur = statKleur(v.kleur ?: standaardKleur)
    val max = (v.items.mapNotNull { it.waarde }.maxOrNull() ?: 1.0).coerceAtLeast(1.0)
    var open by remember(v) { mutableStateOf(false) }
    val lijst = if (open) v.items else v.items.take(10)
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        lijst.forEach { it ->
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).then(if (onItem != null) Modifier.clickable { onItem(it) } else Modifier).padding(vertical = 2.dp)) {
                Row {
                    Text(it.label, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                    Text(statGetal(it.waarde, v.eenheid) + (it.aandeel?.let { a -> "  ·  " + statGetal(a, "%") } ?: ""), fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                }
                val f = ((it.waarde ?: 0.0) / max).toFloat()
                Box(Modifier.padding(top = 3.dp).fillMaxWidth(f.coerceIn(0.01f, 1f)).height(7.dp).clip(RoundedCornerShape(4.dp)).background(it.kleur?.let { k -> statKleur(k) } ?: kleur))
            }
        }
        if (v.items.size > 10) TextButton(onClick = { open = !open }) { Text(if (open) tr("Minder tonen", "Show less") else tr("Alle ${v.items.size} tonen", "Show all ${v.items.size}")) }
    }
}

/** Donut: tap a segment (or a legend row) for its value. */
@Composable
fun DonutGrafiek(v: StatVerdeling, standaardKleur: String?) {
    val basis = statKleur(v.kleur ?: standaardKleur)
    val items = v.items.filter { (it.waarde ?: 0.0) > 0 }
    val totaal = items.sumOf { it.waarde ?: 0.0 }
    if (totaal <= 0) { Text(tr("Geen gegevens in deze periode.", "No data in this period."), color = Muted, fontSize = 13.sp); return }
    val kleuren = items.mapIndexed { k, it -> it.kleur?.let { c -> statKleur(c) } ?: basis.copy(alpha = (1f - k * 0.12f).coerceAtLeast(0.25f)) }
    var gekozen by remember(v) { mutableStateOf<Int?>(null) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(140.dp), contentAlignment = Alignment.Center) {
            Canvas(Modifier.fillMaxSize().pointerInput(v) {
                detectTapGestures { o ->
                    val c = Offset(size.width / 2f, size.height / 2f)
                    var hoek = Math.toDegrees(atan2((o.y - c.y).toDouble(), (o.x - c.x).toDouble())) + 90
                    if (hoek < 0) hoek += 360
                    var acc = 0.0
                    gekozen = items.indexOfFirst { acc += (it.waarde ?: 0.0) / totaal * 360; hoek <= acc }.takeIf { it >= 0 }
                }
            }) {
                var start = -90f
                items.forEachIndexed { k, it ->
                    val sweep = ((it.waarde ?: 0.0) / totaal * 360).toFloat()
                    val dik = if (gekozen == k) 34f else 26f
                    drawArc(kleuren[k], start, sweep - 1f, false, style = Stroke(dik), topLeft = Offset(20f, 20f), size = Size(size.width - 40f, size.height - 40f))
                    start += sweep
                }
            }
            val g = gekozen?.let { items[it] }
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text(statGetal(g?.waarde ?: totaal, v.eenheid), fontWeight = FontWeight.Bold, fontSize = 16.sp)
                Text(g?.label ?: tr("totaal", "total"), color = Muted, fontSize = 10.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 80.dp))
            }
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            items.forEachIndexed { k, it ->
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(6.dp)).clickable { gekozen = k }.padding(vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(10.dp).clip(RoundedCornerShape(2.dp)).background(kleuren[k]))
                    Text(" " + it.label, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f), fontWeight = if (gekozen == k) FontWeight.Bold else FontWeight.Normal)
                    Text(statGetal((it.aandeel ?: ((it.waarde ?: 0.0) / totaal * 100)), "%"), fontSize = 12.sp, color = Muted)
                }
            }
        }
    }
}

/** Hour × day heatmap; tap a cell for its value. */
@Composable
fun HeatmapGrafiek(h: StatHeatmap, standaardKleur: String?) {
    val kleur = statKleur(h.kleur ?: standaardKleur)
    val leeg = MaterialTheme.colorScheme.surfaceVariant
    val rand = MaterialTheme.colorScheme.onSurface
    val rijen = h.waarden
    if (rijen.isEmpty() || h.x.isEmpty()) return
    val max = (rijen.flatten().filterNotNull().maxOrNull() ?: 0.0).coerceAtLeast(1.0)
    var gekozen by remember(h) { mutableStateOf<Pair<Int, Int>?>(null) }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val g = gekozen
        Text(if (g != null) "${h.y.getOrElse(g.first) { "" }} ${h.x.getOrElse(g.second) { "" }}:00 · " + statGetal(rijen.getOrNull(g.first)?.getOrNull(g.second))
            else tr("Tik op een vakje voor de waarde.", "Tap a cell for the value."), color = Muted, fontSize = 12.sp)
        Row {
            Column(Modifier.padding(end = 4.dp)) { h.y.forEach { Text(it, fontSize = 10.sp, color = Muted, modifier = Modifier.height(18.dp)) } }
            Canvas(Modifier.weight(1f).height((18 * h.y.size).dp).pointerInput(h) {
                detectTapGestures { o ->
                    val cw = size.width / h.x.size.toFloat(); val ch = size.height / h.y.size.toFloat()
                    gekozen = (o.y / ch).toInt().coerceIn(0, h.y.size - 1) to (o.x / cw).toInt().coerceIn(0, h.x.size - 1)
                }
            }) {
                val cw = size.width / h.x.size; val ch = size.height / h.y.size
                rijen.forEachIndexed { r, rij ->
                    rij.forEachIndexed { c, v ->
                        val f = ((v ?: 0.0) / max).toFloat()
                        drawRoundRect(if (v == null) leeg.copy(alpha = 0.5f) else if (f <= 0f) leeg else kleur.copy(alpha = 0.12f + 0.88f * f),
                            Offset(c * cw + 1f, r * ch + 1f), Size(cw - 2f, ch - 2f), CornerRadius(3f))
                        if (gekozen == r to c) drawRoundRect(rand.copy(alpha = 0.7f), Offset(c * cw + 1f, r * ch + 1f), Size(cw - 2f, ch - 2f), CornerRadius(3f), style = Stroke(3f))
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(start = 22.dp), horizontalArrangement = Arrangement.SpaceBetween) {
            listOf(0, h.x.size / 4, h.x.size / 2, h.x.size * 3 / 4, h.x.size - 1).distinct().forEach { Text(h.x[it].padStart(2, '0'), color = Muted, fontSize = 10.sp) }
        }
    }
}

/** A table as the server sends it: {"kolommen":[…],"rijen":[[…]]} or a list of objects. */
@Composable
fun StatTabelView(t: JsonElement) {
    val (kop, rijen) = when (t) {
        is JsonObject -> {
            val k = (t["kolommen"] as? JsonArray)?.map { (it as? JsonPrimitive)?.contentOrNull ?: (it as? JsonObject)?.get("label")?.jsonPrimitive?.contentOrNull ?: "" } ?: emptyList()
            k to ((t["rijen"] as? JsonArray)?.map { r -> (r as? JsonArray)?.map { celTekst(it) } ?: emptyList() } ?: emptyList())
        }
        is JsonArray -> {
            val objs = t.mapNotNull { it as? JsonObject }
            val k = objs.flatMap { it.keys }.distinct()
            k to objs.map { o -> k.map { celTekst(o[it]) } }
        }
        else -> emptyList<String>() to emptyList()
    }
    if (rijen.isEmpty()) return
    Column(Modifier.horizontalScroll(rememberScrollState())) {
        Row { kop.forEach { Text(it, fontWeight = FontWeight.SemiBold, fontSize = 12.sp, modifier = Modifier.width(110.dp).padding(4.dp)) } }
        HorizontalDivider()
        rijen.take(200).forEach { r -> Row { r.forEach { Text(it, fontSize = 12.sp, modifier = Modifier.width(110.dp).padding(4.dp), maxLines = 2) } } }
    }
}

private fun celTekst(e: JsonElement?): String = when (e) {
    null, JsonNull -> "—"
    is JsonPrimitive -> e.doubleOrNull?.takeIf { !e.isString }?.let { statGetal(it) } ?: e.content
    else -> e.toString()
}

/** Under every official statistic: source, period, publication, sync, provisional, level, unit. */
@Composable
fun BronVoet(b: StatBlock) {
    val ctx = LocalContext.current
    Column(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        b.bron?.let { bron ->
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.then(if (bron.url != null) Modifier.clickable { runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(bron.url))) } } else Modifier)) {
                Text(bron.bronvermelding?.takeIf { it.isNotBlank() } ?: (tr("Bron: ", "Source: ") + bron.naam), color = Muted, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                if (bron.url != null) { Spacer(Modifier.width(4.dp)); Icon(Icons.AutoMirrored.Filled.OpenInNew, null, tint = Muted, modifier = Modifier.size(12.dp)) }
            }
            bron.licentie?.let { Text(tr("Licentie: ", "Licence: ") + it, color = Muted, fontSize = 11.sp) }
        }
        val regels = listOfNotNull(
            b.periode?.label?.let { tr("Periode: ", "Period: ") + it },
            b.geo?.let { g -> listOfNotNull(niveauLabel(g.niveau), g.naam).joinToString(": ").takeIf { it.isNotBlank() }?.let { tr("Gebied: ", "Area: ") + it } },
            parseInstant(b.gepubliceerd)?.let { tr("Gepubliceerd: ", "Published: ") + Fmt.shortDay(it) + " " + Fmt.time(it) },
            parseInstant(b.gesynchroniseerd)?.let { tr("Laatste synchronisatie: ", "Last sync: ") + Fmt.dayTime(it) },
            (b.kerncijfers.map { it.eenheid } + b.reeksen.map { it.eenheid }).mapNotNull { eenheidLabel(it) }.distinct().takeIf { it.isNotEmpty() }?.let { tr("Eenheid: ", "Unit: ") + it.joinToString(", ") },
        )
        regels.forEach { Text(it, color = Muted, fontSize = 11.sp) }
        if (b.voorlopig) Text(tr("Deze cijfers zijn (deels) voorlopig en kunnen nog wijzigen.", "These figures are (partly) provisional and may still change."), color = Color(0xFFB45309), fontSize = 11.sp)
    }
}

@Composable
fun NietBeschikbaar(reden: String?) {
    SectionCard(tr("Niet beschikbaar", "Not available"), Icons.Outlined.Info) {
        Text(reden?.takeIf { it.isNotBlank() } ?: tr("Deze gegevens zijn voor dit gebied of deze periode niet beschikbaar.", "This data is not available for this area or period."), color = Muted, fontSize = 13.sp)
    }
}

/**
 * The generic renderer of a StatBlock: key figures, series, distributions, heatmap, map, table and items, and the
 * source under it. [kolommen] 2 on a phone, more on a tablet. [onKerncijfer]: tappable figures (overview).
 */
@Composable
fun StatBlockView(
    b: StatBlock,
    standaardKleur: String?,
    breed: Boolean,
    onKerncijfer: ((Kerncijfer) -> (() -> Unit)?)? = null,
    kaart: @Composable (StatBlock) -> Unit = { StatKaart(it.kaart, standaardKleur, emptyList()) },
    items: @Composable (List<JsonObject>) -> Unit = { l -> if (l.any { it["duur_min"] != null || it["heli"] != null }) VluchtenLijst(l) else LocatieLijst(l, standaardKleur) },
) {
    if (!b.beschikbaar) { NietBeschikbaar(b.reden); BronVoet(b); return }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (b.leeg) SectionCard { Text(tr("Er zijn voor deze selectie geen gegevens.", "There is no data for this selection."), color = Muted, fontSize = 13.sp) }
        if (b.kerncijfers.isNotEmpty()) KerncijfersRaster(b.kerncijfers, if (breed) 4 else 2, standaardKleur, onKerncijfer)
        // Charts side by side on a tablet.
        val kaarten = mutableListOf<@Composable () -> Unit>()
        b.reeksen.forEach { r -> kaarten += { SectionCard(r.label, if (r.type == "staaf") Icons.Outlined.BarChart else Icons.AutoMirrored.Outlined.ShowChart) { ReeksGrafiek(r, standaardKleur) } } }
        b.verdelingen.forEach { v ->
            kaarten += {
                SectionCard(v.label, if (v.type == "donut") Icons.Outlined.DonutLarge else Icons.AutoMirrored.Outlined.Sort) {
                    if (v.type == "donut") DonutGrafiek(v, standaardKleur) else HBarLijst(v, standaardKleur)
                }
            }
        }
        b.heatmap?.let { h -> kaarten += { SectionCard(h.label ?: tr("Per uur en dag", "By hour and day"), Icons.Outlined.GridOn) { HeatmapGrafiek(h, standaardKleur) } } }
        if (breed) kaarten.chunked(2).forEach { paar ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { paar.forEach { Box(Modifier.weight(1f)) { it() } }; if (paar.size == 1) Spacer(Modifier.weight(1f)) }
        } else kaarten.forEach { it() }
        b.kaart?.takeIf { it !is JsonNull }?.let { kaart(b) }
        b.tabel?.takeIf { it !is JsonNull }?.let { t -> SectionCard(tr("Tabel", "Table"), Icons.Outlined.TableChart) { StatTabelView(t) } }
        if (b.itemLijst.isNotEmpty()) items(b.itemLijst)
        BronVoet(b)
    }
}

/** Helikopters › Vluchten: observed flights (not missions), newest first. */
@Composable
fun VluchtenLijst(items: List<JsonObject>) {
    var open by remember(items) { mutableStateOf(false) }
    SectionCard(tr("Waargenomen vluchten (${items.size})", "Observed flights (${items.size})"), Icons.Outlined.FlightTakeoff) {
        (if (open) items else items.take(25)).forEachIndexed { i, o ->
            if (i > 0) HorizontalDivider()
            val start = parseInstant(o.tekst("start"))
            Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(o.tekst("naam", "heli") ?: "–", fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 1)
                    Text(listOfNotNull(o.tekst("soort")?.replaceFirstChar { it.uppercase() }, o.tekst("gemeente"), o.getal("afstand_km")?.let { statGetal(it) + " km" }).joinToString(" · "),
                        color = Muted, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Column(horizontalAlignment = Alignment.End) {
                    start?.let { Text(Fmt.dayTime(it), fontSize = 12.sp) }
                    o.getal("duur_min")?.let { Text(statGetal(it, "min"), color = Muted, fontSize = 12.sp) }
                }
            }
        }
        if (items.size > 25) TextButton(onClick = { open = !open }) { Text(if (open) tr("Minder tonen", "Show less") else tr("Alle ${items.size} tonen", "Show all ${items.size}")) }
        Text(tr("Een waargenomen vlucht is niet automatisch een inzet of incident.", "An observed flight is not necessarily a mission or incident."), color = Muted, fontSize = 11.sp)
    }
}

// MARK: Locations (Hulpdienstlocaties) and map items

fun JsonObject.tekst(vararg keys: String): String? = keys.firstNotNullOfOrNull { k -> (this[k] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() } }
fun JsonObject.getal(vararg keys: String): Double? = keys.firstNotNullOfOrNull { k -> (this[k] as? JsonPrimitive)?.doubleOrNull }

/** Service of a location or map point ("politie", "brandweer", "ambulance", "mmt", "overig"). */
fun locatieType(o: JsonObject): String {
    val t = (o.tekst("type", "dienst", "soort", "categorie") ?: "").lowercase()
    return when {
        t.contains("mmt") || t.contains("trauma") || t.contains("heli") -> "mmt"
        t.contains("politie") || t.contains("police") -> "politie"
        t.contains("brand") || t.contains("fire") || t.contains("kazerne") -> "brandweer"
        t.contains("ambu") || t.contains("standplaats") -> "ambulance"
        else -> "overig"
    }
}

fun locatieIcoon(type: String): Int? = when (type) {
    "politie" -> Dienst.POLITIE.icon
    "brandweer" -> Dienst.BRANDWEER.icon
    "ambulance" -> Dienst.AMBULANCE.icon
    "mmt" -> Dienst.TRAUMAHELI.icon
    else -> null
}

fun locatieKleur(type: String): Color = when (type) { "mmt" -> Dienst.TRAUMAHELI.color; else -> statKleur(type) }

/** Opening hours as text: a string, a list of lines or an object (day → hours). */
fun openingstijden(e: JsonElement?): String? = when (e) {
    null, JsonNull -> null
    is JsonPrimitive -> e.contentOrNull?.takeIf { it.isNotBlank() }
    is JsonArray -> e.mapNotNull { (it as? JsonPrimitive)?.contentOrNull ?: (it as? JsonObject)?.let { o -> listOfNotNull(o.tekst("dag", "label"), o.tekst("tijd", "tijden", "open")).joinToString(": ") } }.joinToString("\n").ifBlank { null }
    is JsonObject -> e.entries.joinToString("\n") { (k, v) -> "$k: " + ((v as? JsonPrimitive)?.contentOrNull ?: v.toString()) }.ifBlank { null }
}

@Composable
fun LocatieLijst(items: List<JsonObject>, standaardKleur: String?) {
    var gekozen by remember { mutableStateOf<JsonObject?>(null) }
    var open by remember(items) { mutableStateOf(false) }
    SectionCard(tr("Locaties (${items.size})", "Locations (${items.size})"), Icons.Outlined.Place) {
        (if (open) items else items.take(30)).forEach { o -> LocatieRij(o) { gekozen = o }; HorizontalDivider() }
        if (items.size > 30) TextButton(onClick = { open = !open }) { Text(if (open) tr("Minder tonen", "Show less") else tr("Alle ${items.size} tonen", "Show all ${items.size}")) }
    }
    gekozen?.let { LocatieDialoog(it) { gekozen = null } }
}

@Composable
fun LocatieRij(o: JsonObject, onClick: () -> Unit) {
    val type = locatieType(o)
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable(onClick = onClick).padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        val d = when (type) { "politie" -> Dienst.POLITIE; "brandweer" -> Dienst.BRANDWEER; "ambulance" -> Dienst.AMBULANCE; "mmt" -> Dienst.TRAUMAHELI; else -> null }
        if (d != null) KazerneIcon(d, 30.dp) else Box(Modifier.size(30.dp).clip(RoundedCornerShape(8.dp)).background(statKleur("overig")), contentAlignment = Alignment.Center) {
            Icon(Icons.Outlined.Place, null, tint = Color.White, modifier = Modifier.size(18.dp))
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(o.tekst("naam", "titel", "label") ?: tr("Onbekende locatie", "Unknown location"), fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 2)
            Text(listOfNotNull(o.tekst("adres"), o.tekst("plaats"), o.tekst("type_label", "type")).joinToString(" · "), color = Muted, fontSize = 12.sp, maxLines = 2)
        }
        Icon(Icons.Filled.ChevronRight, null, tint = Muted)
    }
}

@Composable
fun LocatieDialoog(o: JsonObject, onDismiss: () -> Unit) {
    val ctx = LocalContext.current
    val url = o.tekst("url", "link")
    AlertDialog(onDismissRequest = onDismiss,
        title = { Text(o.tekst("naam", "titel", "label") ?: tr("Locatie", "Location")) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                o.tekst("afbeelding", "foto")?.let { NetImage(it, Color.Gray, Modifier.fillMaxWidth().height(140.dp).clip(RoundedCornerShape(12.dp))) }
                InfoRow(tr("Type", "Type"), o.tekst("type_label", "type"))
                InfoRow(tr("Adres", "Address"), o.tekst("adres"))
                InfoRow(tr("Plaats", "Place"), o.tekst("plaats"))
                InfoRow(tr("Gemeente", "Municipality"), o.tekst("gemeente", "gemeente_naam"))
                InfoRow(tr("Veiligheidsregio", "Safety region"), o.tekst("veiligheidsregio", "regio_naam", "regio"))
                InfoRow(tr("Telefoon", "Phone"), o.tekst("telefoon"))
                val lat = o.getal("lat"); val lon = o.getal("lon", "lng")
                if (lat != null && lon != null) InfoRow(tr("Coördinaten", "Coordinates"), "%.5f, %.5f".format(Locale.US, lat, lon))
                openingstijden(o["openingstijden"])?.let { Text(tr("Openingstijden", "Opening hours"), fontWeight = FontWeight.SemiBold, fontSize = 14.sp); Text(it, fontSize = 13.sp) }
                o.tekst("info", "omschrijving", "toelichting")?.let { Text(it, fontSize = 13.sp, color = Muted) }
                o.tekst("bron", "bron_naam")?.let { Text(tr("Bron: ", "Source: ") + it, fontSize = 11.sp, color = Muted) }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(tr("Sluit", "Close")) } },
        dismissButton = url?.let { u -> { TextButton(onClick = { runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u))) } }) { Text(tr("Bekijk de bron", "View the source")) } } })
}

// MARK: Map with clustering (MapLibre, the map library of the app)

private data class KaartPunt(val id: String, val lat: Double, val lon: Double, val type: String, val props: JsonObject)

/** GeoJSON → points and areas. Points of the same spot cluster on the screen; areas get their colour from the value. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun StatKaart(geo: JsonElement?, standaardKleur: String?, extraPunten: List<JsonObject>, typeFilter: Boolean = false, filterTypes: Set<String> = emptySet(), onTypes: ((Set<String>) -> Unit)? = null) {
    val features = remember(geo) { ((geo as? JsonObject)?.get("features") as? JsonArray)?.mapNotNull { it as? JsonObject } ?: emptyList() }
    val punten = remember(features, extraPunten) {
        features.mapIndexedNotNull { i, f ->
            val g = f["geometry"] as? JsonObject ?: return@mapIndexedNotNull null
            if ((g["type"] as? JsonPrimitive)?.contentOrNull != "Point") return@mapIndexedNotNull null
            val c = (g["coordinates"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.doubleOrNull } ?: return@mapIndexedNotNull null
            if (c.size < 2) return@mapIndexedNotNull null
            val p = f["properties"] as? JsonObject ?: JsonObject(emptyMap())
            KaartPunt(p.tekst("id") ?: "f$i", c[1], c[0], locatieType(p).let { t -> if (t == "overig") standaardKleur ?: "overig" else t }, p)
        } + extraPunten.mapIndexedNotNull { i, o ->
            val la = o.getal("lat") ?: return@mapIndexedNotNull null; val lo = o.getal("lon", "lng") ?: return@mapIndexedNotNull null
            KaartPunt(o.tekst("id") ?: "l$i", la, lo, locatieType(o), o)
        }
    }
    val zichtbaar = punten.filter { filterTypes.isEmpty() || it.type in filterTypes }
    val vlakken = remember(features) {
        features.mapIndexedNotNull { i, f ->
            val g = f["geometry"] as? JsonObject ?: return@mapIndexedNotNull null
            val t = (g["type"] as? JsonPrimitive)?.contentOrNull
            val coords = g["coordinates"] as? JsonArray ?: return@mapIndexedNotNull null
            fun ring(a: JsonArray) = a.mapNotNull { p -> (p as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.doubleOrNull }?.takeIf { it.size >= 2 } }
            val ringen: List<List<List<Double>>> = when (t) {
                "Polygon" -> coords.mapNotNull { (it as? JsonArray)?.let(::ring) }
                "MultiPolygon" -> coords.flatMap { poly -> (poly as? JsonArray)?.mapNotNull { (it as? JsonArray)?.let(::ring) } ?: emptyList() }
                else -> return@mapIndexedNotNull null
            }
            val p = f["properties"] as? JsonObject ?: JsonObject(emptyMap())
            Triple(p.tekst("id", "code") ?: "v$i", ringen, p)
        }
    }
    val maxWaarde = vlakken.mapNotNull { it.third.getal("waarde") }.maxOrNull()?.coerceAtLeast(1.0) ?: 1.0
    var zoom by remember { mutableStateOf(9.0) }
    var gekozen by remember { mutableStateOf<JsonObject?>(null) }
    val besturing = remember { KaartBesturing() }
    val kleurBasis = statKleur(standaardKleur)
    // Grid clustering on the screen: one cell ≈ 48 dp at the current zoom.
    val cel = 48.0 * 360.0 / (512.0 * Math.pow(2.0, zoom))
    val groepen = remember(zichtbaar, (zoom * 2).roundToInt()) { zichtbaar.groupBy { (Math.floor(it.lon / cel).toLong() to Math.floor(it.lat / cel).toLong()) }.values.toList() }
    // One marker per group: the service icon in station style, or a ring with the number in the service colours.
    val markers: Map<String, Pair<MapPoint, List<KaartPunt>>> = groepen.mapIndexed { gi, g ->
        if (g.size == 1) {
            val p = g[0]
            val res = locatieIcoon(p.type) ?: rondIcoon(standaardKleur ?: "politie")
            MapPoint(p.id, p.lat, p.lon, res, 26, anchorBottom = false, kazerne = argb(locatieKleur(p.type))) to g
        } else {
            val la = g.sumOf { it.lat } / g.size; val lo = g.sumOf { it.lon } / g.size
            val ring = g.groupBy { it.type }.map { (t, l) -> argb(locatieKleur(t)) to l.size }
            MapPoint("c:$gi", la, lo, 0, 40, anchorBottom = false, count = g.size, ring = ring) to g
        }
    }.associateBy { it.first.id }
    val mapPoints = markers.values.map { it.first }
    val areas = vlakken.map { (id, ringen, p) ->
        val w = p.getal("waarde")
        MapArea("vlak:$id", ringen, argb(kleurBasis), fill = if (w == null) 0.05 else 0.12 + 0.5 * (w / maxWaarde), width = 1.0)
    }
    val alle = punten.map { it.lat to it.lon } + vlakken.flatMap { v -> v.second.flatten().map { it[1] to it[0] } }
    val camera = remember(geo, extraPunten.size) {
        if (alle.size >= 2) MapCamera(alle.first().first, alle.first().second, fit = alle.take(2000), key = geo.hashCode() + extraPunten.size)
        else alle.firstOrNull()?.let { MapCamera(it.first, it.second, 12.0, key = it) } ?: APELDOORN
    }
    SectionCard(tr("Kaart", "Map"), Icons.Outlined.Map) {
        if (typeFilter && onTypes != null) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            val types = punten.map { it.type }.distinct().sortedBy { listOf("politie", "brandweer", "ambulance", "mmt", "overig").indexOf(it) }
            types.forEach { t ->
                SelectChip(typeNaam(t) + " (" + punten.count { it.type == t } + ")", filterTypes.isEmpty() || t in filterTypes) {
                    val huidig = if (filterTypes.isEmpty()) types.toSet() else filterTypes
                    val nieuw = if (t in huidig) huidig - t else huidig + t
                    onTypes(if (nieuw.size == types.size) emptySet() else nieuw.ifEmpty { setOf(t) })
                }
            }
        }
        if (punten.isEmpty() && vlakken.isEmpty()) { Text(tr("Geen locaties op de kaart voor deze selectie.", "No locations on the map for this selection."), color = Muted, fontSize = 13.sp); return@SectionCard }
        Box(Modifier.fillMaxWidth().height(360.dp).clip(RoundedCornerShape(14.dp))) {
            AMap(Modifier.fillMaxSize(), points = mapPoints, areas = areas, camera = camera, besturing = besturing,
                onPointClick = { id ->
                    val (mp, g) = markers[id] ?: return@AMap
                    if (g.size > 1) besturing.naar(mp.lat, mp.lon, (zoom + 2).coerceAtMost(17.0)) else gekozen = g[0].props
                },
                onAreaClick = { id -> vlakken.firstOrNull { "vlak:" + it.first == id }?.let { gekozen = it.third; true } ?: false },
                onViewport = { z, _, _, _, _ -> zoom = z })
        }
        Text(tr("Tik op een groep om in te zoomen, of op een punt of vlak voor de gegevens. Locaties kunnen om privacyredenen afgerond zijn.",
            "Tap a group to zoom in, or a point or area for its data. Locations may be rounded for privacy reasons."), color = Muted, fontSize = 11.sp)
    }
    gekozen?.let { LocatieDialoog(it) { gekozen = null } }
}

private fun argb(c: Color): Long = c.toArgb().toLong() and 0xFFFFFFFFL

fun typeNaam(t: String): String = when (t) {
    "politie" -> tr("Politie", "Police"); "brandweer" -> tr("Brandweer", "Fire brigade"); "ambulance" -> tr("Ambulance", "Ambulance")
    "mmt" -> "MMT"; else -> tr("Overige", "Other")
}
