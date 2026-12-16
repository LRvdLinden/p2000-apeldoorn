package nl.lrvdlinden.aalerts.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression
import org.maplibre.android.style.layers.FillLayer
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.Property
import org.maplibre.android.style.layers.PropertyFactory.*
import org.maplibre.android.style.layers.SymbolLayer
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point
import org.maplibre.geojson.Polygon

/** A pin on the map. [image] is a drawable; [widthDp] its drawn width. */
/** Width in dp that draws a pin 44 dp high: the service art is square with an empty edge, the source art is a bare pin. */
const val PIN_DIENST = 48
const val PIN_BRON = 36
/** Size of the round markers (alerts and warnings), in dp. */
const val ROND = 38

/** The round artwork of the app per service or source (the map pin as a circle). */
fun rondIcoon(key: String): Int = when (key) {
    "knrm" -> nl.lrvdlinden.aalerts.R.drawable.rond_knrm; "brug" -> nl.lrvdlinden.aalerts.R.drawable.rond_brug
    "brandweer" -> nl.lrvdlinden.aalerts.R.drawable.rond_brandweer; "ambulance" -> nl.lrvdlinden.aalerts.R.drawable.rond_ambulance; "politie" -> nl.lrvdlinden.aalerts.R.drawable.rond_politie
    "traumaheli" -> nl.lrvdlinden.aalerts.R.drawable.rond_traumaheli; "vnog" -> nl.lrvdlinden.aalerts.R.drawable.rond_vnog; "nlalert" -> nl.lrvdlinden.aalerts.R.drawable.rond_nlalert
    "burgernet" -> nl.lrvdlinden.aalerts.R.drawable.rond_burgernet; "amber" -> nl.lrvdlinden.aalerts.R.drawable.rond_amber; "vermistkind" -> nl.lrvdlinden.aalerts.R.drawable.rond_vermistkind
    else -> nl.lrvdlinden.aalerts.R.drawable.rond_brandweer
}

data class MapPoint(
    val id: String, val lat: Double, val lon: Double, val image: Int, val widthDp: Int = 34,
    val label: String? = null, val flip: Boolean = false, val dim: Boolean = false, val anchorBottom: Boolean = true,
    /** Station style (like the web meldkamer): white rounded square with a border in this colour around the icon. */
    val kazerne: Long? = null,
    /** Several alerts at one address: this number in a black badge on top of the marker. */
    val count: Int? = null,
    /** Group marker: the number in a white circle with a ring in these colours (colour, how many). */
    val ring: List<Pair<Long, Int>>? = null,
    /** Round marker in a fan-out: the artwork as a circle with a white edge; the line to it in this colour. */
    val spaak: Long? = null,
    /** 2.1.1 Posten: the service icon in white on a rounded square of this colour. */
    val tegel: Long? = null,
    /** 2.1.1: a small red dot at the top right (an open bridge). */
    val stip: Boolean = false,
    /** 2.1.1 Natuurbrandrisico: a text label ("Fase 2") in a pill of [badgeKleur] instead of an image. */
    val badge: String? = null,
    val badgeKleur: Long = 0xFF2E9E44,
)

/** A fanned-out group: [items] in rings around the spot, with thin lines to it; the ring in the middle closes it (id "sluit:<id>"). */
data class Spider(val id: String, val lat: Double, val lon: Double, val items: List<MapPoint>, val ring: List<Pair<Long, Int>>)

/** Fan-out: offsets in dp from the centre. First ring 46 dp out, then every 36 dp one more, a marker every 38 dp. */
fun uitwaaierPosities(n: Int, afstand: Double = 38.0, eerste: Double = 46.0, stap: Double = 36.0): List<Pair<Double, Double>> {
    val uit = mutableListOf<Pair<Double, Double>>()
    var ring = 0
    while (uit.size < n) {
        val r = eerste + ring * stap
        val past = maxOf(1, ((2 * Math.PI * r) / afstand).toInt())
        val k = minOf(past, n - uit.size)
        for (j in 0 until k) {
            val a = 2 * Math.PI * j / k + ring * 0.26
            uit += r * Math.cos(a) to r * Math.sin(a)
        }
        ring++
    }
    return uit
}
/** 2.1.1: the floating map buttons move the camera through this (my location, 3D/2D, compass, back to my region). */
class KaartBesturing {
    internal var map: MapLibreMap? = null
    /** Bearing (degrees) and tilt now, for the compass and the 3D/2D button. */
    var richting by mutableStateOf(0.0); private set
    var kanteling by mutableStateOf(0.0); private set
    internal fun bijwerken(m: MapLibreMap) { richting = m.cameraPosition.bearing; kanteling = m.cameraPosition.tilt }
    fun naar(lat: Double, lon: Double, zoom: Double) { map?.animateCamera(CameraUpdateFactory.newLatLngZoom(LatLng(lat, lon), zoom), 600) }
    fun kantel(drieD: Boolean) { map?.let { m -> m.animateCamera(CameraUpdateFactory.newCameraPosition(org.maplibre.android.camera.CameraPosition.Builder(m.cameraPosition).tilt(if (drieD) 60.0 else 0.0).build()), 500) } }
    fun noord() { map?.let { m -> m.animateCamera(CameraUpdateFactory.newCameraPosition(org.maplibre.android.camera.CameraPosition.Builder(m.cameraPosition).bearing(0.0).tilt(0.0).build()), 500) } }
}

/** An area of rings of [lon, lat]. */
data class MapArea(val id: String, val rings: List<List<List<Double>>>, val color: Long, val fill: Double = 0.18, val dashed: Boolean = false, val width: Double = 2.0)
/** A line: dashed (station or helicopter → alert) or solid (a helicopter's route). */
data class MapLine(val id: String, val points: List<Pair<Double, Double>>, val color: Long, val dashed: Boolean = true, val width: Double = 3.5)

/** What the camera should show: a point with zoom, or the bounds around a set of points. */
data class MapCamera(val lat: Double, val lon: Double, val zoom: Double = 12.0, val fit: List<Pair<Double, Double>> = emptyList(), val key: Any? = null)

private const val STYLE_LIGHT = "https://tiles.openfreemap.org/styles/liberty"
private const val STYLE_DARK = "https://tiles.openfreemap.org/styles/dark"
private const val STYLE_MUTED = "https://tiles.openfreemap.org/styles/positron"
val APELDOORN = MapCamera(52.2112, 5.9699, 10.6)

private fun hex(c: Long) = String.format("#%06X", c and 0xFFFFFF)

/**
 * MapLibre map with OpenFreeMap tiles (© OpenMapTiles, © OpenStreetMap). Pins, areas and lines are GeoJSON layers,
 * so hundreds of alerts stay smooth.
 */
@Composable
fun AMap(
    modifier: Modifier = Modifier,
    points: List<MapPoint> = emptyList(),
    areas: List<MapArea> = emptyList(),
    lines: List<MapLine> = emptyList(),
    camera: MapCamera = APELDOORN,
    interactive: Boolean = true,
    onPointClick: (String) -> Unit = {},
    onMapClick: () -> Unit = {},
    /** Long press: the spot that was pressed (lat, lon). */
    onLongPress: ((Double, Double) -> Unit)? = null,
    /** Called when the map stops moving, with the centre (lat, lon). */
    onCameraIdle: ((Double, Double) -> Unit)? = null,
    /** Rain radar tile URL ({z}/{x}/{y}); null = off. */
    radarTiles: String? = null,
    /** The group that is fanned out, if any. */
    spider: Spider? = null,
    /** Motorway picture (hectometre posts, matrix and text signs, jams); null = none. */
    weg: nl.lrvdlinden.aalerts.data.WegBeeld? = null,
    /** Tap on a sign or a jam of the motorway picture. */
    onWegClick: ((nl.lrvdlinden.aalerts.data.WegKeuze) -> Unit)? = null,
    /** When the map stops moving: zoom and the visible area (minLon, minLat, maxLon, maxLat). */
    onViewport: ((Double, Double, Double, Double, Double) -> Unit)? = null,
    /** 2.1.1 Kaartopties: "standaard", "satelliet" (aerial photo) or "hybride" (photo with the names and roads on top). */
    kaartType: String = "standaard",
    /** 2.1.1: buildings in 3D (visible when the map is tilted). */
    gebouwen3D: Boolean = false,
    /** 2.1.1: the floating buttons (my location, 3D/2D, compass, back to my region) move the camera through this. */
    besturing: KaartBesturing? = null,
    /** 2.1.1: tap on an area (no marker there): its id; return true when handled (e.g. a Stookwijzer postcode area). */
    onAreaClick: ((String) -> Boolean)? = null,
) {
    val ctx = LocalContext.current
    // Map colours (light by default, dark or automatic) and "Rustige kaartkleuren" (Kaart en helikopters).
    val dark = when (nl.lrvdlinden.aalerts.data.Settings.kaartThema) {
        "donker" -> true
        "auto" -> LocalDark.current
        else -> false
    }
    val muted = !dark && nl.lrvdlinden.aalerts.data.Settings.gedemptKaart
    val longPress = rememberUpdatedState(onLongPress)
    val idle = rememberUpdatedState(onCameraIdle)
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val mapView = remember { MapView(ctx).also { it.onCreate(null) } }
    var map by remember { mutableStateOf<MapLibreMap?>(null) }
    var style by remember { mutableStateOf<Style?>(null) }
    val click = rememberUpdatedState(onPointClick)
    // Zoom level (rounded): the fan-out is laid out in screen points, so it is placed again when the zoom changes.
    var zoomStap by remember { mutableStateOf(0) }
    var draaiStap by remember { mutableStateOf(0) }
    var idleTeller by remember { mutableStateOf(0) }
    val mapClick = rememberUpdatedState(onMapClick)
    val wegClick = rememberUpdatedState(onWegClick)
    val areaClick = rememberUpdatedState(onAreaClick)
    val viewport = rememberUpdatedState(onViewport)
    val wegItems = remember(weg) { weg?.let { wegOnderdelen(it) }.orEmpty() }
    val wegKeuzes = rememberUpdatedState(wegItems.associate { it.id to it.keuze })

    DisposableEffect(lifecycle) {
        val obs = LifecycleEventObserver { _, e ->
            when (e) {
                Lifecycle.Event.ON_START -> mapView.onStart()
                Lifecycle.Event.ON_RESUME -> mapView.onResume()
                Lifecycle.Event.ON_PAUSE -> mapView.onPause()
                Lifecycle.Event.ON_STOP -> mapView.onStop()
                else -> {}
            }
        }
        lifecycle.addObserver(obs)
        if (lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) mapView.onStart()
        if (lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) mapView.onResume()
        onDispose {
            lifecycle.removeObserver(obs)
            mapView.onPause(); mapView.onStop(); mapView.onDestroy()
        }
    }

    LaunchedEffect(dark, muted) {
        mapView.getMapAsync { m ->
            map = m
            m.uiSettings.apply {
                isRotateGesturesEnabled = interactive && besturing != null
                isTiltGesturesEnabled = interactive && besturing != null
                isCompassEnabled = false
                isScrollGesturesEnabled = interactive
                isZoomGesturesEnabled = interactive
                isDoubleTapGesturesEnabled = interactive
                isLogoEnabled = false
            }
            m.addOnMapClickListener { ll ->
                val p = m.projection.toScreenLocation(ll)
                val hit = m.queryRenderedFeatures(android.graphics.RectF(p.x - 24, p.y - 24, p.x + 24, p.y + 24), "a-points")
                val id = hit.firstOrNull()?.getStringProperty("id")
                // Motorway picture: a sign (hectometre, matrix, text) or a jam on the road.
                val wegId = if (id == null && wegClick.value != null) (m.queryRenderedFeatures(android.graphics.RectF(p.x - 16, p.y - 16, p.x + 16, p.y + 16), "a-weg").firstOrNull()
                    ?: m.queryRenderedFeatures(android.graphics.RectF(p.x - 12, p.y - 12, p.x + 12, p.y + 12), "a-wegfile").firstOrNull())?.getStringProperty("id") else null
                val keuze = wegId?.let { wegKeuzes.value[it] }
                val vlak = if (id == null && keuze == null && areaClick.value != null) m.queryRenderedFeatures(p, "a-fill").firstNotNullOfOrNull { it.getStringProperty("id") } else null
                if (id != null) click.value(id) else if (keuze != null) wegClick.value?.invoke(keuze)
                else if (vlak == null || areaClick.value?.invoke(vlak) != true) mapClick.value()
                true
            }
            m.addOnMapLongClickListener { ll -> longPress.value?.let { it(ll.latitude, ll.longitude); true } ?: false }
            m.addOnCameraIdleListener {
                m.cameraPosition.target?.let { t -> idle.value?.invoke(t.latitude, t.longitude) }
                viewport.value?.let { v -> runCatching { m.projection.visibleRegion.latLngBounds }.getOrNull()?.let { b -> v(m.cameraPosition.zoom, b.longitudeWest, b.latitudeSouth, b.longitudeEast, b.latitudeNorth) } }
            }
            m.addOnCameraMoveListener {
                val z = (m.cameraPosition.zoom * 20).toInt(); if (z != zoomStap) zoomStap = z
                // Turning or tilting the map: the motorway signs are placed again (they stay upright beside the road).
                val st = (m.cameraPosition.bearing / 3).toInt() * 1000 + (m.cameraPosition.tilt / 3).toInt()
                if (st != draaiStap) draaiStap = st
                besturing?.bijwerken(m)
            }
            m.addOnCameraIdleListener { idleTeller++ }
            besturing?.map = m
            style = null
            m.setStyle(Style.Builder().fromUri(if (dark) STYLE_DARK else if (muted) STYLE_MUTED else STYLE_LIGHT)) { s ->
                s.addSource(GeoJsonSource("a-areas"))
                s.addSource(GeoJsonSource("a-lines"))
                s.addSource(GeoJsonSource("a-points"))
                s.addLayer(FillLayer("a-fill", "a-areas").withProperties(
                    fillColor(Expression.toColor(Expression.get("color"))), fillOpacity(Expression.get("fill"))))
                s.addLayer(LineLayer("a-outline", "a-areas").withProperties(
                    lineColor(Expression.toColor(Expression.get("color"))), lineWidth(Expression.get("width")), lineOpacity(0.9f)))
                s.addLayer(LineLayer("a-trail", "a-lines").withProperties(
                    lineColor(Expression.toColor(Expression.get("color"))), lineWidth(Expression.get("width")), lineOpacity(0.85f),
                    lineCap(Property.LINE_CAP_ROUND), lineJoin(Property.LINE_JOIN_ROUND)).withFilter(Expression.eq(Expression.get("dashed"), false)))
                s.addLayer(LineLayer("a-routes", "a-lines").withProperties(
                    lineColor(Expression.toColor(Expression.get("color"))), lineWidth(Expression.get("width")), lineDasharray(arrayOf(1.5f, 1.2f)),
                    lineCap(Property.LINE_CAP_ROUND)).withFilter(Expression.eq(Expression.get("dashed"), true)))
                // Motorway picture: the jam as a coloured line on the road, then the signs turned with the road.
                s.addSource(GeoJsonSource("a-wegfile"))
                s.addSource(GeoJsonSource("a-weg"))
                s.addLayer(LineLayer("a-wegfile", "a-wegfile").withProperties(
                    lineColor(Expression.toColor(Expression.get("color"))), lineOpacity(0.95f),
                    lineWidth(Expression.interpolate(Expression.linear(), Expression.zoom(), Expression.stop(11, 3f), Expression.stop(15, 5f))),
                    lineCap(Property.LINE_CAP_ROUND), lineJoin(Property.LINE_JOIN_ROUND)))
                // 2.1.1: signs upright beside the road (placed on the screen, see plaatsWegBorden), a thin dotted line to their spot.
                s.addSource(GeoJsonSource("a-wegstip"))
                s.addLayer(LineLayer("a-wegstip", "a-wegstip").withProperties(
                    lineColor(if (dark) "#D1D5DB" else "#4B5563"), lineWidth(1.2f), lineOpacity(0.85f), lineDasharray(arrayOf(1.5f, 2f))))
                s.addLayer(SymbolLayer("a-weg", "a-weg").withProperties(
                    iconImage(Expression.get("icon")),
                    iconRotationAlignment(Property.ICON_ROTATION_ALIGNMENT_VIEWPORT), iconPitchAlignment(Property.ICON_PITCH_ALIGNMENT_VIEWPORT),
                    iconAnchor(Property.ICON_ANCHOR_CENTER), iconAllowOverlap(true), iconIgnorePlacement(true),
                    symbolSortKey(Expression.get("sort"))))
                s.addLayer(SymbolLayer("a-points", "a-points").withProperties(
                    iconImage(Expression.get("icon")),
                    iconAllowOverlap(true), iconIgnorePlacement(true),
                    iconAnchor(Expression.get("anchor")),
                    iconOpacity(Expression.get("opacity")),
                    symbolSortKey(Expression.get("sort")),
                    textField(Expression.get("label")),
                    textFont(arrayOf("Noto Sans Bold")),
                    textSize(11f), textAnchor(Property.TEXT_ANCHOR_TOP), textOffset(arrayOf(0f, 0.6f)),
                    textColor(if (dark) "#FFFFFF" else "#111111"), textHaloColor(if (dark) "#000000" else "#FFFFFF"), textHaloWidth(1.5f),
                    textAllowOverlap(true), textOptional(true),
                ))
                style = s
            }
        }
    }

    // Kaartopties: aerial photo (PDOK, open data) under our layers, for hybrid under the names of the map; 3D buildings.
    LaunchedEffect(style, kaartType, gebouwen3D) {
        val s = style ?: return@LaunchedEffect
        s.getLayer("a-sat")?.let { s.removeLayer(it) }
        s.getSource("a-sat")?.let { s.removeSource(it) }
        s.getLayer("a-3d")?.let { s.removeLayer(it) }
        if (kaartType == "satelliet" || kaartType == "hybride") {
            s.addSource(org.maplibre.android.style.sources.RasterSource("a-sat",
                org.maplibre.android.style.sources.TileSet("2.1.0", "https://service.pdok.nl/hwh/luchtfotorgb/wmts/v1_0/Actueel_orthoHR/EPSG:3857/{z}/{x}/{y}.jpeg")
                    .apply { minZoom = 6f; maxZoom = 19f; attribution = "Luchtfoto: PDOK (CC BY 4.0)" }, 256))
            val onder = if (kaartType == "hybride") s.layers.firstOrNull { it is SymbolLayer && !it.id.startsWith("a-") }?.id ?: "a-fill" else "a-fill"
            s.addLayerBelow(org.maplibre.android.style.layers.RasterLayer("a-sat", "a-sat"), onder)
        }
        if (gebouwen3D && s.getSource("openmaptiles") != null) {
            s.addLayerBelow(org.maplibre.android.style.layers.FillExtrusionLayer("a-3d", "openmaptiles").withSourceLayer("building").withProperties(
                org.maplibre.android.style.layers.PropertyFactory.fillExtrusionColor(if (dark) "#3a3a3c" else "#d9d4cc"),
                org.maplibre.android.style.layers.PropertyFactory.fillExtrusionHeight(Expression.coalesce(Expression.toNumber(Expression.get("render_height")), Expression.literal(6))),
                org.maplibre.android.style.layers.PropertyFactory.fillExtrusionBase(Expression.coalesce(Expression.toNumber(Expression.get("render_min_height")), Expression.literal(0))),
                org.maplibre.android.style.layers.PropertyFactory.fillExtrusionOpacity(0.8f)), "a-fill")
        }
    }

    // Data → sources (also after a style change).
    LaunchedEffect(style, points, areas, lines, spider, zoomStap) {
        val s = style ?: return@LaunchedEffect
        val density = ctx.resources.displayMetrics.density
        // Fan-out: every item at its spot in screen points around the group, converted back to the map.
        var points = points
        var lines = lines
        val m = map
        if (spider != null && m != null) {
            val c = m.projection.toScreenLocation(LatLng(spider.lat, spider.lon))
            val pos = uitwaaierPosities(spider.items.size)
            val geplaatst = spider.items.mapIndexed { i, p ->
                val ll = m.projection.fromScreenLocation(android.graphics.PointF(c.x + (pos[i].first * density).toFloat(), c.y + (pos[i].second * density).toFloat()))
                p.copy(lat = ll.latitude, lon = ll.longitude, anchorBottom = false)
            }
            lines = lines + geplaatst.map { p -> MapLine("spaak:${p.id}", listOf(spider.lat to spider.lon, p.lat to p.lon), p.spaak ?: 0xFF3A3A3A, dashed = false, width = 2.0) }
            points = points + geplaatst + MapPoint("sluit:${spider.id}", spider.lat, spider.lon, 0, 22, anchorBottom = false, ring = spider.ring)
        }
        for (p in points) {
            val name = imgName(p)
            if (s.getImage(name) == null) (if (p.badge != null) badgeBitmap(ctx, p.badge, p.badgeKleur, density) else if (p.tegel != null || p.stip) tegelBitmap(ctx, p.image, (p.widthDp * density).toInt(), p.tegel, p.stip) else if (p.spaak != null) rondBitmap(ctx, p.image, (p.widthDp * density).toInt()) else if (p.ring != null) ringBitmap((p.widthDp * density).toInt(), p.ring, if (p.id.startsWith("sluit:")) null else p.count) else if (p.count != null) countBitmap(ctx, p.image, (p.widthDp * density).toInt(), p.count) else if (p.kazerne != null) kazerneBitmap(ctx, p.image, (p.widthDp * density).toInt(), p.kazerne) else bitmap(ctx, p.image, (p.widthDp * density).toInt(), p.flip))?.let { s.addImage(name, it) }
        }
        s.getSourceAs<GeoJsonSource>("a-points")?.setGeoJson(FeatureCollection.fromFeatures(points.mapIndexed { i, p ->
            Feature.fromGeometry(Point.fromLngLat(p.lon, p.lat)).apply {
                addStringProperty("id", p.id)
                addStringProperty("icon", imgName(p))
                addStringProperty("anchor", if (p.anchorBottom) "bottom" else "center")
                addNumberProperty("opacity", if (p.dim) 0.45 else 1.0)
                addNumberProperty("sort", i)
                addStringProperty("label", p.label ?: "")
            }
        }))
        s.getSourceAs<GeoJsonSource>("a-areas")?.setGeoJson(FeatureCollection.fromFeatures(areas.flatMap { a ->
            a.rings.filter { it.size >= 3 }.map { ring ->
                Feature.fromGeometry(Polygon.fromLngLats(listOf(ring.map { Point.fromLngLat(it[0], it[1]) }))).apply {
                    addStringProperty("id", a.id); addStringProperty("color", hex(a.color)); addNumberProperty("fill", a.fill); addNumberProperty("width", a.width)
                }
            }
        }))
        s.getSourceAs<GeoJsonSource>("a-lines")?.setGeoJson(FeatureCollection.fromFeatures(lines.filter { it.points.size >= 2 }.map { l ->
            Feature.fromGeometry(LineString.fromLngLats(l.points.map { Point.fromLngLat(it.second, it.first) })).apply {
                addStringProperty("color", hex(l.color)); addBooleanProperty("dashed", l.dashed); addNumberProperty("width", l.width)
            }
        }))
    }

    // Motorway picture → its sources (also after a style change, and after every zoom, turn or tilt of the map).
    LaunchedEffect(style, wegItems, zoomStap, draaiStap, idleTeller) {
        val s = style ?: return@LaunchedEffect
        val m = map ?: return@LaunchedEffect
        val density = ctx.resources.displayMetrics.density
        val symbolen = wegItems.filter { it.bitmap != null }
        val bitmaps = symbolen.associate { o -> o.id to o.bitmap!!(density) }
        symbolen.forEach { o -> val name = "weg-${o.sleutel}"; if (s.getImage(name) == null) s.addImage(name, bitmaps.getValue(o.id)) }
        // Upright beside the road at a fixed distance on the screen; zoomed out, signs that would touch are left out.
        val bearing = m.cameraPosition.bearing
        val labels = symbolen.map { o ->
            val pt = m.projection.toScreenLocation(LatLng(o.lat, o.lon))
            val bm = bitmaps.getValue(o.id)
            WegLabel(o.id, pt.x, pt.y, bm.width.toFloat(), bm.height.toFloat(), o.richting - bearing, o.volgorde)
        }
        val plekken = plaatsWegBorden(labels, 16f * density, 3f * density)
        val perId = symbolen.associateBy { it.id }
        s.getSourceAs<GeoJsonSource>("a-weg")?.setGeoJson(FeatureCollection.fromFeatures(plekken.mapIndexed { i, pl ->
            val o = perId.getValue(pl.id)
            val ll = m.projection.fromScreenLocation(android.graphics.PointF(pl.cx, pl.cy))
            Feature.fromGeometry(Point.fromLngLat(ll.longitude, ll.latitude)).apply {
                addStringProperty("id", o.id); addStringProperty("icon", "weg-${o.sleutel}"); addNumberProperty("sort", i)
            }
        }))
        s.getSourceAs<GeoJsonSource>("a-wegstip")?.setGeoJson(FeatureCollection.fromFeatures(plekken.map { pl ->
            val o = perId.getValue(pl.id)
            val eind = m.projection.fromScreenLocation(android.graphics.PointF(pl.lijnX, pl.lijnY))
            Feature.fromGeometry(LineString.fromLngLats(listOf(Point.fromLngLat(o.lon, o.lat), Point.fromLngLat(eind.longitude, eind.latitude))))
        }))
        s.getSourceAs<GeoJsonSource>("a-wegfile")?.setGeoJson(FeatureCollection.fromFeatures(wegItems.filter { it.lijn.size >= 2 }.map { o ->
            Feature.fromGeometry(LineString.fromLngLats(o.lijn.map { Point.fromLngLat(it.second, it.first) })).apply {
                addStringProperty("id", o.id); addStringProperty("color", hex(o.kleur))
            }
        }))
    }

    // Rain radar: KNMI tiles through the A-Alerts API, under the alerts and areas.
    LaunchedEffect(style, radarTiles) {
        val s = style ?: return@LaunchedEffect
        s.getLayer("a-radar")?.let { s.removeLayer(it) }
        s.getSource("a-radar")?.let { s.removeSource(it) }
        val url = radarTiles ?: return@LaunchedEffect
        s.addSource(org.maplibre.android.style.sources.RasterSource("a-radar",
            org.maplibre.android.style.sources.TileSet("2.1.0", url).apply { minZoom = 5f; maxZoom = 12f }, 256))
        s.addLayerBelow(org.maplibre.android.style.layers.RasterLayer("a-radar", "a-radar").withProperties(rasterOpacity(0.6f)), "a-fill")
    }

    LaunchedEffect(map, camera.key, camera.lat, camera.lon) {
        val m = map ?: return@LaunchedEffect
        if (camera.fit.size >= 2) {
            val b = LatLngBounds.Builder().apply { camera.fit.forEach { include(LatLng(it.first, it.second)) } }.build()
            runCatching { m.moveCamera(CameraUpdateFactory.newLatLngBounds(b, 120)) }
                .onFailure { m.cameraPosition = CameraPosition.Builder().target(LatLng(camera.lat, camera.lon)).zoom(camera.zoom).build() }
            if (m.cameraPosition.zoom > 16) m.moveCamera(CameraUpdateFactory.zoomTo(16.0))
        } else {
            m.cameraPosition = CameraPosition.Builder().target(LatLng(camera.lat, camera.lon)).zoom(camera.zoom).build()
        }
    }

    AndroidView(factory = { mapView }, modifier = modifier)
}

private fun imgName(p: MapPoint) = "img-${p.image}-${p.widthDp}-${p.flip}" + (p.tegel?.let { "-t$it" } ?: "") + (if (p.stip) "-stip" else "") +
    (p.badge?.let { "-b$it-${p.badgeKleur}" } ?: "") + (p.kazerne?.let { "-k$it" } ?: "") + (p.count?.let { "-c$it" } ?: "") +
    (p.ring?.joinToString("") { "-r${it.first}x${it.second}" } ?: "") + (if (p.spaak != null) "-rond" else "")

/** Round marker for a fan-out: the artwork (already round) with a white edge and a soft shadow. */
private fun rondBitmap(ctx: Context, res: Int, sizePx: Int): Bitmap? {
    val key = "rond-$res-$sizePx"
    cache[key]?.let { return it }
    val rand = maxOf(3f, sizePx * 0.08f)
    val icon = bitmap(ctx, res, (sizePx - rand * 2).toInt(), false) ?: return null
    val pad = sizePx * 0.12f
    val total = (sizePx + pad * 2).toInt()
    val b = Bitmap.createBitmap(total, total, Bitmap.Config.ARGB_8888)
    val c = android.graphics.Canvas(b)
    val cx = total / 2f; val cy = total / 2f
    val shadow = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = 0x55000000; maskFilter = android.graphics.BlurMaskFilter(pad * 0.8f, android.graphics.BlurMaskFilter.Blur.NORMAL) }
    c.drawCircle(cx, cy + pad * 0.3f, sizePx / 2f, shadow)
    c.drawCircle(cx, cy, sizePx / 2f, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = android.graphics.Color.WHITE })
    c.drawBitmap(icon, cx - icon.width / 2f, cy - icon.height / 2f, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG or android.graphics.Paint.FILTER_BITMAP_FLAG))
    cache[key] = b
    return b
}

/** Group marker: white circle with the number, a ring in parts in the colours of the services and sources (each part as
 *  large as its share, small white gaps between the parts), and a soft shadow. Without [count] only the ring (the centre of a fan-out). */
private fun ringBitmap(sizePx: Int, ring: List<Pair<Long, Int>>, count: Int?): Bitmap {
    val key = "r-$sizePx-${ring.joinToString { "${it.first}x${it.second}" }}-$count"
    cache[key]?.let { return it }
    val pad = sizePx * 0.12f
    val total = (sizePx + pad * 2).toInt()
    val b = Bitmap.createBitmap(total, total, Bitmap.Config.ARGB_8888)
    val c = android.graphics.Canvas(b)
    val cx = total / 2f; val cy = total / 2f; val r = sizePx / 2f
    val shadow = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = 0x55000000; maskFilter = android.graphics.BlurMaskFilter(pad * 0.8f, android.graphics.BlurMaskFilter.Blur.NORMAL) }
    c.drawCircle(cx, cy + pad * 0.3f, r, shadow)
    c.drawCircle(cx, cy, r, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = android.graphics.Color.WHITE })
    val dik = maxOf(3f, sizePx * (if (count == null) 0.27f else 0.17f))
    val vak = android.graphics.RectF(cx - r + dik / 2, cy - r + dik / 2, cx + r - dik / 2, cy + r - dik / 2)
    val totaal = ring.sumOf { it.second }.coerceAtLeast(1)
    val gat = 0f
    var start = -90f
    for ((kleur, n) in ring) {
        val hoek = 360f * n / totaal
        c.drawArc(vak, start, hoek, false, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            style = android.graphics.Paint.Style.STROKE; strokeWidth = dik; color = (kleur and 0xFFFFFFFF).toInt() })
        start += hoek
    }
    if (count != null) {
        val tekst = if (count > 99) "99+" else count.toString()
        val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF1C1C1E.toInt(); textSize = sizePx * (if (count > 99) 0.3f else 0.36f); typeface = android.graphics.Typeface.DEFAULT_BOLD; textAlign = android.graphics.Paint.Align.CENTER
        }
        c.drawText(tekst, cx, cy - (paint.descent() + paint.ascent()) / 2, paint)
    }
    cache[key] = b
    return b
}

private val cache = mutableMapOf<String, Bitmap>()

/** 2.1.1 Posten: white icon on a rounded square in [kleur] (null: the image is the whole tile or badge), red dot when [stip]. */
private fun tegelBitmap(ctx: Context, res: Int, sizePx: Int, kleur: Long?, stip: Boolean): Bitmap? {
    val key = "t-$res-$sizePx-$kleur-$stip"
    cache[key]?.let { return it }
    val pad = sizePx * 0.14f
    val total = (sizePx + pad * 2).toInt()
    val b = Bitmap.createBitmap(total, total, Bitmap.Config.ARGB_8888)
    val c = android.graphics.Canvas(b)
    val rect = android.graphics.RectF(pad, pad, pad + sizePx, pad + sizePx)
    if (kleur != null) {
        val r = sizePx * 0.24f
        val shadow = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = 0x55000000; maskFilter = android.graphics.BlurMaskFilter(pad * 0.7f, android.graphics.BlurMaskFilter.Blur.NORMAL) }
        c.drawRoundRect(android.graphics.RectF(rect.left, rect.top + pad * 0.3f, rect.right, rect.bottom + pad * 0.3f), r, r, shadow)
        c.drawRoundRect(rect, r, r, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = (kleur and 0xFFFFFFFF).toInt() })
        val icon = bitmap(ctx, res, (sizePx * 0.66f).toInt(), false)
        if (icon != null) c.drawBitmap(icon, (total - icon.width) / 2f, (total - icon.height) / 2f,
            android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG or android.graphics.Paint.FILTER_BITMAP_FLAG).apply {
                colorFilter = android.graphics.PorterDuffColorFilter(android.graphics.Color.WHITE, android.graphics.PorterDuff.Mode.SRC_IN) })
    } else {
        bitmap(ctx, res, sizePx, false)?.let { c.drawBitmap(it, pad, pad + (sizePx - it.height) / 2f, android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG)) }
    }
    if (stip) {
        val rr = sizePx * 0.17f
        c.drawCircle(rect.right - rr * 0.4f, rect.top + rr * 0.4f, rr + maxOf(1.5f, sizePx * 0.04f), android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = android.graphics.Color.WHITE })
        c.drawCircle(rect.right - rr * 0.4f, rect.top + rr * 0.4f, rr, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFE5383B.toInt() })
    }
    cache[key] = b
    return b
}

/** 2.1.1 Natuurbrandrisico: a flame and "Fase 2" in white on a pill of the phase colour, with a white edge and shadow. */
private fun badgeBitmap(ctx: Context, tekst: String, kleur: Long, density: Float): Bitmap {
    val key = "b-$tekst-$kleur-$density"
    cache[key]?.let { return it }
    val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
        color = android.graphics.Color.WHITE; textSize = 12f * density; typeface = android.graphics.Typeface.DEFAULT_BOLD; textAlign = android.graphics.Paint.Align.CENTER
    }
    paint.textAlign = android.graphics.Paint.Align.LEFT
    val vlam = 13f * density; val gat = 4f * density; val zij = 9f * density
    val h = 24f * density; val w = zij + vlam + gat + paint.measureText(tekst) + zij; val rand = 2f * density; val sch = 3f * density
    val b = Bitmap.createBitmap((w + rand * 2 + sch * 2).toInt(), (h + rand * 2 + sch * 2).toInt(), Bitmap.Config.ARGB_8888)
    val c = android.graphics.Canvas(b)
    val buiten = android.graphics.RectF(sch, sch, sch + w + rand * 2, sch + h + rand * 2)
    c.drawRoundRect(android.graphics.RectF(buiten.left, buiten.top + sch * 0.4f, buiten.right, buiten.bottom + sch * 0.4f), h, h,
        android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = 0x40000000; maskFilter = android.graphics.BlurMaskFilter(sch, android.graphics.BlurMaskFilter.Blur.NORMAL) })
    c.drawRoundRect(buiten, h, h, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = android.graphics.Color.WHITE })
    c.drawRoundRect(android.graphics.RectF(buiten.left + rand, buiten.top + rand, buiten.right - rand, buiten.bottom - rand), h, h, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = (kleur and 0xFFFFFFFF).toInt() })
    val midY = buiten.centerY()
    androidx.core.content.ContextCompat.getDrawable(ctx, nl.lrvdlinden.aalerts.R.drawable.ic_vlam)?.let { d ->
        val x = buiten.left + rand + zij; d.setBounds(x.toInt(), (midY - vlam / 2).toInt(), (x + vlam).toInt(), (midY + vlam / 2).toInt()); d.draw(c)
    }
    c.drawText(tekst, buiten.left + rand + zij + vlam + gat, midY - (paint.descent() + paint.ascent()) / 2, paint)
    cache[key] = b
    return b
}

/** Station marker: white rounded square, border in the service colour, service icon inside. */
private fun kazerneBitmap(ctx: Context, res: Int, sizePx: Int, color: Long): Bitmap? {
    val key = "k-$res-$sizePx-$color"
    cache[key]?.let { return it }
    val icon = bitmap(ctx, res, (sizePx * 0.72f).toInt(), false) ?: return null
    val pad = (sizePx * 0.12f)
    val total = (sizePx + pad * 2).toInt()
    val b = Bitmap.createBitmap(total, total, Bitmap.Config.ARGB_8888)
    val c = android.graphics.Canvas(b)
    val r = sizePx * 0.28f
    val rect = android.graphics.RectF(pad, pad, pad + sizePx, pad + sizePx)
    val shadow = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { this.color = 0x55000000; maskFilter = android.graphics.BlurMaskFilter(pad * 0.8f, android.graphics.BlurMaskFilter.Blur.NORMAL) }
    c.drawRoundRect(android.graphics.RectF(rect.left, rect.top + pad * 0.4f, rect.right, rect.bottom + pad * 0.4f), r, r, shadow)
    c.drawRoundRect(rect, r, r, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { this.color = android.graphics.Color.WHITE })
    val stroke = maxOf(2f, sizePx * 0.07f)
    c.drawRoundRect(android.graphics.RectF(rect.left + stroke / 2, rect.top + stroke / 2, rect.right - stroke / 2, rect.bottom - stroke / 2), r, r,
        android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { style = android.graphics.Paint.Style.STROKE; strokeWidth = stroke; this.color = (color and 0xFFFFFFFF).toInt() })
    c.drawBitmap(icon, (total - icon.width) / 2f, (total - icon.height) / 2f, null)
    cache[key] = b
    return b
}
/** Marker with the number of alerts at that address in a black badge at the top right (the marker stays centred). */
private fun countBitmap(ctx: Context, res: Int, widthPx: Int, count: Int): Bitmap? {
    val key = "c-$res-$widthPx-$count"
    cache[key]?.let { return it }
    val icon = bitmap(ctx, res, widthPx, false) ?: return null
    val pad = (widthPx * 0.3f).toInt()
    val b = Bitmap.createBitmap(icon.width + pad * 2, icon.height + pad, Bitmap.Config.ARGB_8888)
    val c = android.graphics.Canvas(b)
    c.drawBitmap(icon, pad.toFloat(), pad.toFloat(), null)
    val tekst = if (count > 99) "99+" else count.toString()
    val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
        color = android.graphics.Color.WHITE; textSize = widthPx * 0.34f; typeface = android.graphics.Typeface.DEFAULT_BOLD; textAlign = android.graphics.Paint.Align.CENTER
    }
    val hoog = widthPx * 0.5f
    val breed = maxOf(hoog, paint.measureText(tekst) + widthPx * 0.2f)
    val rechts = b.width - 1f
    val vak = android.graphics.RectF(rechts - breed, 1f, rechts, 1f + hoog)
    c.drawRoundRect(vak, hoog / 2, hoog / 2, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = android.graphics.Color.WHITE })
    val rand = maxOf(2f, widthPx * 0.045f)
    c.drawRoundRect(android.graphics.RectF(vak.left + rand, vak.top + rand, vak.right - rand, vak.bottom - rand), hoog / 2, hoog / 2,
        android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = android.graphics.Color.BLACK })
    c.drawText(tekst, vak.centerX(), vak.centerY() - (paint.descent() + paint.ascent()) / 2, paint)
    cache[key] = b
    return b
}
private fun bitmap(ctx: Context, res: Int, widthPx: Int, flip: Boolean): Bitmap? {
    val key = "$res-$widthPx-$flip"
    cache[key]?.let { return it }
    // PNG, or a VectorDrawable (the round road icons) drawn at this width.
    val src = BitmapFactory.decodeResource(ctx.resources, res) ?: androidx.core.content.ContextCompat.getDrawable(ctx, res)?.let { d ->
        val w = widthPx.coerceAtLeast(1); val h = (w * d.intrinsicHeight.toFloat() / d.intrinsicWidth.coerceAtLeast(1)).toInt().coerceAtLeast(1)
        Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { b -> d.setBounds(0, 0, w, h); d.draw(android.graphics.Canvas(b)) }
    } ?: return null
    val h = (src.height * widthPx.toFloat() / src.width).toInt().coerceAtLeast(1)
    var b = Bitmap.createScaledBitmap(src, widthPx.coerceAtLeast(1), h, true)
    if (flip) b = Bitmap.createBitmap(b, 0, 0, b.width, b.height, Matrix().apply { preScale(-1f, 1f) }, true)
    cache[key] = b
    return b
}

/** One part of the motorway picture on the map: a sign (upright bitmap beside the road) or a jam (line). */
private class WegOnderdeel(
    val id: String, val keuze: nl.lrvdlinden.aalerts.data.WegKeuze, val lat: Double = 0.0, val lon: Double = 0.0,
    /** Direction of travel of the carriageway (degrees, 0 = north). */
    val richting: Double = 0.0,
    /** Order along the road for leaving signs out when zoomed out: side, then hectometre. */
    val volgorde: Double = 0.0,
    val sleutel: String = "", val bitmap: ((Float) -> Bitmap)? = null,
    val lijn: List<Pair<Double, Double>> = emptyList(), val kleur: Long = 0,
)

private fun lampen(m: nl.lrvdlinden.aalerts.data.WegMatrix?) = m?.rijstroken?.sortedBy { it.nr }?.joinToString("") { "${it.nr}${it.beeld}${it.waarde}${it.rood}${it.pijl}" } ?: ""

private fun wegOnderdelen(w: nl.lrvdlinden.aalerts.data.WegBeeld): List<WegOnderdeel> {
    val uit = mutableListOf<WegOnderdeel>()
    val tijd = w.tijd
    w.file.forEachIndexed { i, f -> if (f.punten.size >= 2) uit += WegOnderdeel("wf:$i", nl.lrvdlinden.aalerts.data.WegKeuze.File(f), lijn = f.punten, kleur = f.kleur) }
    val (bij, los) = w.koppel()
    // Posts and portals first (hectometre order per side), text signs last: they give way when signs would touch.
    w.palen.forEachIndexed { i, p ->
        val m = bij[i]
        val keuze = if (m != null) nl.lrvdlinden.aalerts.data.WegKeuze.Matrix(m, tijd) else nl.lrvdlinden.aalerts.data.WegKeuze.Paal(p)
        uit += WegOnderdeel("wp:$i", keuze, p.lat, p.lon, p.richting, (if (p.isLinks) 100_000.0 else 0.0) + p.km,
            "b${p.weg}${p.km}${p.zijde}${lampen(m)}", bitmap = { d: Float -> bordBitmap(p, m, d) })
    }
    los.forEachIndexed { i, m ->
        uit += WegOnderdeel("wm:$i", nl.lrvdlinden.aalerts.data.WegKeuze.Matrix(m, tijd), m.lat, m.lon, m.richting, (if (m.isLinks) 100_000.0 else 0.0) + m.km + 0.01,
            "bm${m.id}${lampen(m)}", bitmap = { d: Float -> bordBitmap(null, m, d) })
    }
    // A sign with only a picture shows once that picture is loaded (dripPlaatje).
    w.tekstborden.filter { it.regels.isNotEmpty() || dripPlaatje(it) != null }.forEachIndexed { i, t ->
        uit += WegOnderdeel("wt:$i", nl.lrvdlinden.aalerts.data.WegKeuze.Tekst(t, tijd), t.lat, t.lon, t.richting, 1_000_000.0 + (t.km ?: i.toDouble()),
            "t${t.regels.joinToString("|")}${t.afbeelding.takeIf { t.regels.isEmpty() } ?: ""}", bitmap = { d: Float -> dripBitmap(t, false, d) })
    }
    return uit
}
