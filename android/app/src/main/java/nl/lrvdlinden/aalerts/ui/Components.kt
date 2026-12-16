package nl.lrvdlinden.aalerts.ui

import androidx.compose.ui.draw.shadow

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.outlined.BookmarkBorder
import androidx.compose.material.icons.outlined.BookmarkRemove
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import nl.lrvdlinden.aalerts.Fmt
import nl.lrvdlinden.aalerts.data.Dienst
import nl.lrvdlinden.aalerts.data.Melding
import nl.lrvdlinden.aalerts.data.Settings
import nl.lrvdlinden.aalerts.data.Waarschuwing
import nl.lrvdlinden.aalerts.tr
import kotlin.math.roundToInt

@Composable
fun SectionCard(title: String? = null, icon: ImageVector? = null, modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Surface(modifier = modifier.fillMaxWidth(), shape = RoundedCornerShape(18.dp), color = MaterialTheme.colorScheme.surface, tonalElevation = 0.dp, shadowElevation = 0.dp) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (title != null) Row(verticalAlignment = Alignment.CenterVertically) {
                icon?.let { Icon(it, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(18.dp)); Spacer(Modifier.width(8.dp)) }
                Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            }
            content()
        }
    }
}

@Composable
fun DienstIcon(d: Dienst, size: Dp = 40.dp) {
    val res = d.icon
    if (res != null) Image(painterResource(res), null, Modifier.size(size))
    else Box(Modifier.size(size).clip(CircleShape).background(d.color), contentAlignment = Alignment.Center) {
        Text(d.label.take(1), color = Color.White, fontWeight = FontWeight.Bold)
    }
}

/** The icon of an alert: KNRM and bridge alerts (subdienst) their own, otherwise the service icon. */
@Composable
fun MeldingIcoon(m: Melding, size: Dp = 40.dp) {
    // KNRM and bridge alerts: the round artwork with a white edge and shadow, as the round markers on the map.
    if (m.icoonKey != m.soort.key) RondMarkerIcoon(rondIcoon(m.icoonKey), size) else DienstIcon(m.soort, size)
}

/** Station icon, same as the web meldkamer and the Apple apps: white rounded square, border in the service colour. */
@Composable
fun KazerneIcon(d: Dienst, size: Dp = 30.dp) {
    val shape = RoundedCornerShape(size * 0.28f)
    Box(Modifier.size(size).shadow(2.dp, shape).clip(shape).background(Color.White).border(maxOf(2.dp, size * 0.07f), d.color, shape),
        contentAlignment = Alignment.Center) {
        d.icon?.let { Image(painterResource(it), null, Modifier.size(size * 0.72f)) }
    }
}

@Composable
fun Tag(text: String, bg: Color, fg: Color = Color.White, modifier: Modifier = Modifier) {
    Text(text, color = fg, fontSize = 11.sp, fontWeight = FontWeight.Bold, maxLines = 1,
        modifier = modifier.clip(RoundedCornerShape(6.dp)).background(bg).padding(horizontal = 6.dp, vertical = 2.dp))
}

@Composable
fun PrioBadge(m: Melding) {
    val p = m.prioriteit?.takeIf { it.isNotBlank() && it.lowercase() != "onbekend" } ?: return
    val urgent = m.isUrgent
    Tag(p.uppercase(), if (urgent) Color(0xFFE3001B) else MaterialTheme.colorScheme.surfaceVariant, if (urgent) Color.White else MaterialTheme.colorScheme.onSurface)
}

@Composable
fun LiveBadge() = Tag("LIVE", Color(0xFFE3001B))

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun MeldingRow(m: Melding, rond: Boolean = false, onClick: () -> Unit) {
    val read = m.guid in Settings.gelezen
    val ctx = androidx.compose.ui.platform.LocalContext.current
    var menu by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(false) }
    // Long press: save and share (as the context menu on iOS).
    Box {
    DropdownMenu(menu, onDismissRequest = { menu = false }) {
        val bewaard = m.guid in Settings.bewaard
        DropdownMenuItem(text = { Text(if (bewaard) tr("Niet meer bewaren", "Remove from saved") else tr("Bewaar", "Save")) },
            leadingIcon = { Icon(if (bewaard) Icons.Outlined.BookmarkRemove else Icons.Outlined.BookmarkBorder, null) },
            onClick = { Settings.toggleBewaard(m.guid); menu = false })
        DropdownMenuItem(text = { Text(tr("Deel", "Share")) }, leadingIcon = { Icon(Icons.Outlined.Share, null) }, onClick = { menu = false; share(ctx, m) })
    }
    Row(
        Modifier.fillMaxWidth().combinedClickable(onClick = onClick, onLongClick = { menu = true }).padding(horizontal = 16.dp, vertical = 10.dp).alpha(if (read) 0.55f else 1f),
        verticalAlignment = Alignment.Top,
    ) {
        if (rond) RondMarkerIcoon(rondIcoon(m.icoonKey), 44.dp) else MeldingIcoon(m, 40.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(m.soort.label, color = m.soort.textColor, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                PrioBadge(m)
                if (m.isRecent) LiveBadge()
                if (!m.grip.isNullOrBlank()) Tag("GRIP ${m.grip}", Color(0xFF7C3AED))
                // 2.1.1: a press alarm of the police.
                if (m.persalarm == true) Tag(tr("PERSALARM", "PRESS ALARM"), Color(0xFF15428B))
                Spacer(Modifier.weight(1f))
                if (m.guid in Settings.bewaard) Icon(Icons.Filled.Bookmark, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(14.dp))
                Settings.afstandKm(m)?.let { Text(if (it < 1) "${(it * 1000).roundToInt() / 10 * 10} m" else "%.1f km".format(it).replace('.', ','), color = Muted, fontSize = 12.sp) }
                Text(Fmt.time(m.datum), color = Muted, fontSize = 12.sp)
            }
            Text(m.title, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(m.plaatsText, color = Muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
    }
}

@Composable
fun WaarschuwingIcon(w: Waarschuwing, size: Dp = 40.dp) {
    Image(painterResource(w.icon), null, Modifier.size(size).alpha(if (w.isBeeindigd) 0.5f else 1f))
}

/** Time of the warning ("13:15", "5 nov 13:15"), with the end time once ended – never "x min ago". */
fun wTijd(w: Waarschuwing): String {
    val begin = Fmt.dayTime(w.startAt)
    val e = w.eindeAt
    return if (w.isBeeindigd && e != null && e.isAfter(w.startAt)) "$begin–${Fmt.time(e)}" else begin
}

@Composable
fun WaarschuwingRow(w: Waarschuwing, onClick: () -> Unit) {
    val ended = w.isBeeindigd
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.Top) {
        WaarschuwingIcon(w)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f).alpha(if (ended) (if (w.isOpgeheven) 0.85f else 0.6f) else 1f)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Tag(w.kop, if (ended && !w.isOpgeheven) Color.Gray else w.color, if (ended && !w.isOpgeheven) Color.White else w.onColor)
                Tag(w.statusLabel, if (w.isOpgeheven) Color(0xFF2E9E44) else if (ended) MaterialTheme.colorScheme.surfaceVariant else Color(0xFF16A34A), if (ended && !w.isOpgeheven) MaterialTheme.colorScheme.onSurface else Color.White)
                Spacer(Modifier.weight(1f))
                Text(wTijd(w), color = Muted, fontSize = 12.sp)
            }
            Text(w.titel, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            (w.plaats ?: w.tekstLokaal)?.let { Text(it, color = Muted, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis) }
        }
    }
}

/** Active KNMI codes above the list. */
@Composable
fun KnmiBar(list: List<Waarschuwing>, onClick: (Waarschuwing) -> Unit) {
    if (list.isEmpty()) return
    Column(Modifier.padding(horizontal = 16.dp, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        list.forEach { w ->
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(w.color).clickable { onClick(w) }.padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Image(painterResource(w.icon), null, Modifier.size(22.dp))
                Spacer(Modifier.width(8.dp))
                Column(Modifier.weight(1f)) {
                    Text(w.kop, color = w.onColor, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                    Text(if (w.isKind || w.isVnog) listOfNotNull(w.titel.takeIf { it.isNotBlank() }, w.plaats?.takeUnless { w.isVnog && w.titel.contains(it, ignoreCase = true) }).joinToString(" · ")
                        else "${w.statusLabel} · ${wTijd(w)}" + (w.eindeAt?.let { tr(" tot ", " until ") + Fmt.dayTime(it) } ?: ""), color = w.onColor.copy(alpha = 0.85f), fontSize = 12.sp)
                }
                Icon(Icons.Filled.ChevronRight, null, tint = w.onColor)
            }
        }
    }
}

@Composable
fun InfoRow(label: String, value: String?) {
    if (value.isNullOrBlank()) return
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(label, color = Muted, fontSize = 14.sp)
        Spacer(Modifier.width(12.dp))
        Text(value, fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
fun EmptyState(title: String, text: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        Text(text, color = Muted, fontSize = 14.sp)
    }
}

@Composable
fun SelectChip(label: String, selected: Boolean, onClick: () -> Unit) {
    FilterChip(selected = selected, onClick = onClick, label = { Text(label, fontSize = 13.sp) },
        colors = FilterChipDefaults.filterChipColors(selectedContainerColor = MaterialTheme.colorScheme.primary.copy(alpha = 0.14f), selectedLabelColor = MaterialTheme.colorScheme.primary))
}

@Composable
fun NavRow(title: String, sub: String? = null, icon: ImageVector? = null, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable(onClick = onClick).padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        icon?.let { Icon(it, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(22.dp)); Spacer(Modifier.width(12.dp)) }
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 15.sp)
            sub?.let { Text(it, color = Muted, fontSize = 12.sp) }
        }
        Icon(Icons.Filled.ChevronRight, null, tint = Muted)
    }
}

@Composable
fun SwitchRow(title: String, sub: String? = null, checked: Boolean, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(enabled = enabled) { onChange(!checked) }.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 15.sp)
            sub?.let { Text(it, color = Muted, fontSize = 12.sp) }
        }
        Switch(checked = checked, onCheckedChange = onChange, enabled = enabled)
    }
}

@Composable
fun Pill(text: String, color: Color, modifier: Modifier = Modifier) {
    Text(text, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = color,
        modifier = modifier.clip(RoundedCornerShape(50)).border(1.dp, color.copy(alpha = 0.4f), RoundedCornerShape(50)).padding(horizontal = 10.dp, vertical = 4.dp))
}

/** Round map marker as on the map (the card on the map): the round artwork with a white edge and a soft shadow. */
@Composable
fun RondMarkerIcoon(res: Int, size: Dp) {
    Image(painterResource(res), null, Modifier.size(size).shadow(3.dp, androidx.compose.foundation.shape.CircleShape)
        .background(androidx.compose.ui.graphics.Color.White, androidx.compose.foundation.shape.CircleShape).padding(size * 0.07f)
        .clip(androidx.compose.foundation.shape.CircleShape))
}
