package nl.lrvdlinden.aalerts

import android.app.Application
import nl.lrvdlinden.aalerts.data.Settings
import nl.lrvdlinden.aalerts.data.Werkgebied
import nl.lrvdlinden.aalerts.push.Notifier
import nl.lrvdlinden.aalerts.push.Push
import org.maplibre.android.MapLibre

class AAlertsApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Settings.init(this)
        nl.lrvdlinden.aalerts.data.Api.installId = nl.lrvdlinden.aalerts.data.InstallPing.id(this)
        nl.lrvdlinden.aalerts.data.Landelijk.init(this)
        if (Settings.firstUse == 0L) Settings.firstUse = System.currentTimeMillis()
        Werkgebied.load(this)
        // 2.1.1 Statistieken: the last used filters (after Landelijk and Werkgebied, which decide what may be chosen).
        nl.lrvdlinden.aalerts.data.StatStore.init(this)
        nl.lrvdlinden.aalerts.data.InAppAlarm.init(this)
        Push.init(this)
        Notifier.createChannels(this)
        MapLibre.getInstance(this)
    }
}
