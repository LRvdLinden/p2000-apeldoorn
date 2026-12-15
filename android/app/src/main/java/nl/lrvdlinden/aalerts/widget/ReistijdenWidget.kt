package nl.lrvdlinden.aalerts.widget

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.*
import androidx.glance.action.actionStartActivity
import androidx.glance.action.clickable
import androidx.glance.appwidget.*
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.layout.*
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import nl.lrvdlinden.aalerts.Fmt
import nl.lrvdlinden.aalerts.MainActivity
import nl.lrvdlinden.aalerts.R
import nl.lrvdlinden.aalerts.data.Api
import nl.lrvdlinden.aalerts.data.Reistijd
import nl.lrvdlinden.aalerts.data.Settings
import nl.lrvdlinden.aalerts.tr
import java.time.Instant

/** Home screen widget: the travel times on the A1 and A50 through the region, with the delay ("+4 min"). */
class ReistijdenWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Settings.init(context.applicationContext)
        nl.lrvdlinden.aalerts.data.Landelijk.init(context.applicationContext)
        val alle = Reistijd.gesorteerd(Api.verkeer()?.reistijden.orEmpty())
        // Nationwide (access per device): many roads, so the largest delays first.
        val lijst = if (nl.lrvdlinden.aalerts.data.Landelijk.actiefVoor("verkeer")) alle.sortedByDescending { it.vertragingMin } else alle
        val nu = Instant.now()
        provideContent { Content(lijst, nu) }
    }

    @Composable
    private fun Content(lijst: List<Reistijd>, nu: Instant) {
        val compact = LocalSize.current.width < 220.dp
        val fg = ColorProvider(R.color.widget_fg)
        val sub = ColorProvider(R.color.widget_sub)
        Column(
            modifier = GlanceModifier.fillMaxSize().background(ColorProvider(R.color.widget_bg)).cornerRadius(20.dp).padding(12.dp)
                .clickable(actionStartActivity<MainActivity>()),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = GlanceModifier.fillMaxWidth()) {
                Image(ImageProvider(R.drawable.app_icon), contentDescription = null, modifier = GlanceModifier.size(18.dp))
                Spacer(GlanceModifier.width(6.dp))
                Text(tr("Reistijden", "Travel times"), style = TextStyle(color = fg, fontWeight = FontWeight.Bold, fontSize = 13.sp), modifier = GlanceModifier.defaultWeight())
                Text(Fmt.time(nu), style = TextStyle(color = sub, fontSize = 11.sp))
            }
            Spacer(GlanceModifier.height(6.dp))
            if (lijst.isEmpty()) Text(tr("Geen reistijden", "No travel times"), style = TextStyle(color = sub, fontSize = 13.sp))
            lijst.take(4).forEach { r ->
                val kleur = ColorProvider(Color(r.kleurArgb))
                Row(verticalAlignment = Alignment.CenterVertically, modifier = GlanceModifier.fillMaxWidth().padding(vertical = 3.dp)) {
                    Box(GlanceModifier.size(4.dp, if (compact) 14.dp else 26.dp).background(kleur).cornerRadius(2.dp)) {}
                    Spacer(GlanceModifier.width(8.dp))
                    Column(GlanceModifier.defaultWeight()) {
                        Text(if (compact) "${r.weg} ${r.richting}" else r.kop, maxLines = 1, style = TextStyle(color = fg, fontWeight = FontWeight.Medium, fontSize = 13.sp))
                        if (!compact) r.trajectTekst?.let { Text(it, maxLines = 1, style = TextStyle(color = sub, fontSize = 11.sp)) }
                    }
                    if (!compact || r.vertragingTekst == null) Text(r.minutenTekst, style = TextStyle(color = fg, fontWeight = FontWeight.Bold, fontSize = 13.sp))
                    r.vertragingTekst?.let {
                        Spacer(GlanceModifier.width(4.dp))
                        Text(it, style = TextStyle(color = kleur, fontWeight = FontWeight.Bold, fontSize = 12.sp))
                    }
                }
            }
        }
    }
}

class ReistijdenWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = ReistijdenWidget()
    override fun onEnabled(context: Context) { super.onEnabled(context); WidgetUpdater.schedule(context) }
}
