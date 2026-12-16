package nl.lrvdlinden.aalerts.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import nl.lrvdlinden.aalerts.data.Api
import nl.lrvdlinden.aalerts.data.WegBeeld
import nl.lrvdlinden.aalerts.data.WegKeuze
import nl.lrvdlinden.aalerts.tr

/**
 * Motorway picture around a spot, refreshed every 60 s while on screen. Null while there is nothing (or nothing
 * active any more): then only the alert stays on the map.
 */
@Composable
fun rememberWegBeeld(lat: Double?, lon: Double?, aan: Boolean = true, r: Int = 3000): WegBeeld? {
    var w by remember(lat, lon) { mutableStateOf<WegBeeld?>(null) }
    LaunchedEffect(lat, lon, aan) {
        if (!aan || lat == null || lon == null) { w = null; return@LaunchedEffect }
        while (true) {
            Api.verkeerWeg(lat, lon, r)?.let { laadDripPlaatjes(it); w = it.takeIf { b -> !b.isLeeg } }
            delay(60_000)
        }
    }
    return w
}

/** What a tapped sign or jam says: "Matrixbord A31 Re 31,5 · rijstrook 1 t/m 3 · 20:01" and so on. */
@Composable
fun WegInfoKaart(k: WegKeuze, modifier: Modifier = Modifier, onClose: () -> Unit) {
    Surface(shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.surface, shadowElevation = 8.dp, modifier = modifier.fillMaxWidth().widthIn(max = 520.dp)) {
        Box {
            Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                when (k) {
                    is WegKeuze.Tekst -> {
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(end = 24.dp)) {
                            androidx.compose.foundation.Image(androidx.compose.ui.res.painterResource(nl.lrvdlinden.aalerts.data.wegIcoon("matrix")), null, Modifier.size(28.dp))
                            Spacer(Modifier.width(8.dp))
                            Text(k.titel, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                        }
                        Column(Modifier.background(Color.Black, RoundedCornerShape(6.dp)).padding(horizontal = 10.dp, vertical = 6.dp)) {
                            val plaatje = dripPlaatje(k.t)
                            if (plaatje != null) androidx.compose.foundation.Image(plaatje.asImageBitmap(), tr("Tekstbord", "Text sign"), Modifier.width(192.dp),
                                contentScale = androidx.compose.ui.layout.ContentScale.FillWidth, filterQuality = androidx.compose.ui.graphics.FilterQuality.None)
                            else k.t.regels.forEach { Text(it, color = Color(0xFFFFB000), fontFamily = FontFamily.Monospace, fontWeight = FontWeight.Bold, fontSize = 14.sp) }
                        }
                        if (k.tijd.isNotBlank()) Text(k.tijd, color = Muted, fontSize = 12.sp)
                    }
                    is WegKeuze.File -> {
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(end = 24.dp)) {
                            androidx.compose.foundation.Image(androidx.compose.ui.res.painterResource(nl.lrvdlinden.aalerts.data.wegIcoon("file")), null, Modifier.size(28.dp))
                            Spacer(Modifier.width(8.dp))
                            Text(k.regels.first(), fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                        }
                    }
                    else -> {
                        // Matrix sign or hectometre post: the round road icon in front (2.1.1).
                        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(end = 24.dp)) {
                            androidx.compose.foundation.Image(androidx.compose.ui.res.painterResource(nl.lrvdlinden.aalerts.data.wegIcoon(if (k is WegKeuze.Matrix) "matrix" else "hectometer")), null, Modifier.size(28.dp))
                            Spacer(Modifier.width(8.dp))
                            Text(k.regels.first(), fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                        }
                        k.regels.drop(1).forEach { Text(it, fontSize = 13.sp, color = Muted) }
                    }
                }
                Text(tr("Bron: Rijkswaterstaat via NDW", "Source: Rijkswaterstaat via NDW"), color = Muted, fontSize = 11.sp)
            }
            IconButton(onClick = onClose, modifier = Modifier.align(Alignment.TopEnd).size(28.dp)) { Icon(Icons.Filled.Close, tr("Sluiten", "Close"), modifier = Modifier.size(16.dp)) }
        }
    }
}
