package nl.lrvdlinden.aalerts.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import nl.lrvdlinden.aalerts.data.WegMatrix
import nl.lrvdlinden.aalerts.data.WegPaal
import nl.lrvdlinden.aalerts.data.WegRijstrook
import nl.lrvdlinden.aalerts.data.WegTekstbord

// Drawings of the motorway picture (same as the approved example on iOS and the website):
// the green hectometre sign, the matrix sign (MSI) and the text sign (DRIP). Every bitmap is drawn with its
// bottom edge along the road; the map turns it with the road (icon-rotate, rotation alignment "map").

/** Hectometre sign in design units 85×115; on the map about 34×46 dp. */
private const val HW = 85f
private const val HH = 115f
const val HECTO_BREEDTE_DP = 34f
private const val CEL_DP = 15f

private val wegCache = mutableMapOf<String, Bitmap>()

private fun tekstPaint(kleur: Int, grootte: Float, vet: Boolean = true, mono: Boolean = false) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
    color = kleur; textSize = grootte; textAlign = Paint.Align.CENTER
    typeface = Typeface.create(if (mono) Typeface.MONOSPACE else Typeface.SANS_SERIF, if (vet) Typeface.BOLD else Typeface.NORMAL)
}

/** Text turned 90° clockwise (reads from top to bottom), centred on (cx, cy), shrunk to fit in [max] along its length. */
private fun Canvas.gedraaid(tekst: String, cx: Float, cy: Float, p: Paint, max: Float, maxHoog: Float = Float.MAX_VALUE) {
    val w = p.measureText(tekst)
    if (w > max) p.textSize *= max / w
    val fm = p.fontMetrics
    if (fm.descent - fm.ascent > maxHoog * 1.25f) p.textSize *= maxHoog * 1.25f / (fm.descent - fm.ascent)
    val f2 = p.fontMetrics
    save(); translate(cx, cy); rotate(90f)
    drawText(tekst, 0f, -(f2.ascent + f2.descent) / 2f, p)
    restore()
}

/** The hectometre sign itself, [s] pixels per design unit, with its top-left corner at (x, y). */
private fun Canvas.hectoBord(x: Float, y: Float, s: Float, weg: String, km: String, zijde: String) {
    save(); translate(x, y); scale(s, s)
    val groen = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF1F6E3B.toInt() }
    drawRoundRect(RectF(0f, 0f, HW, HH), 9f, 9f, groen)
    val rand = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1.5f; color = 0xD9FFFFFF.toInt() }
    drawRoundRect(RectF(3.5f, 3.5f, HW - 3.5f, HH - 3.5f), 6.5f, 6.5f, rand)
    // Red label top right with the road number.
    val rood = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFC8102E.toInt() }
    val label = RectF(53f, 8f, 78f, 56f)
    drawRoundRect(label, 3.5f, 3.5f, rood)
    gedraaid(weg, label.centerX(), label.centerY(), tekstPaint(0xFFFFFFFF.toInt(), 17f), label.height() - 6f, label.width() - 6f)
    // White framed box on the left with the kilometre.
    val vak = RectF(9f, 9f, 46f, HH - 9f)
    drawRoundRect(vak, 6f, 6f, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 2.5f; color = 0xFFFFFFFF.toInt() })
    gedraaid(km, vak.centerX(), vak.centerY(), tekstPaint(0xFFFFFFFF.toInt(), 30f), vak.height() - 12f, vak.width() - 8f)
    // "Li" / "Re" bottom right.
    gedraaid(zijde, 65.5f, 86f, tekstPaint(0xFFFFFFFF.toInt(), 19f), 34f, 22f)
    restore()
}

/** One lane of a matrix sign: a black square of [c] pixels with its picture, top-left at (x, y). */
private fun Canvas.rijstrook(x: Float, y: Float, c: Float, r: WegRijstrook) {
    drawRoundRect(RectF(x, y, x + c, y + c), c * 0.12f, c * 0.12f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF000000.toInt() })
    val cx = x + c / 2f; val cy = y + c / 2f
    val lijn = { kleur: Int, dik: Float -> Paint(Paint.ANTI_ALIAS_FLAG).apply { color = kleur; style = Paint.Style.STROKE; strokeWidth = dik; strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND } }
    when (r.beeld) {
        "snelheid" -> {
            if (r.rood) drawCircle(cx, cy, c * 0.38f, lijn(0xFFE5383B.toInt(), c * 0.1f))
            val p = tekstPaint(0xFFFFFFFF.toInt(), c * (if ((r.waarde ?: 0) >= 100) 0.34f else 0.42f))
            val fm = p.fontMetrics
            drawText("${r.waarde ?: ""}", cx, cy - (fm.ascent + fm.descent) / 2f, p)
        }
        "kruis" -> {
            val d = c * 0.27f; val p = lijn(0xFFE5383B.toInt(), c * 0.13f)
            drawLine(cx - d, cy - d, cx + d, cy + d, p); drawLine(cx + d, cy - d, cx - d, cy + d, p)
        }
        "pijl" -> {
            // White slanting arrow, down to the left or the right.
            val sx = if (r.pijl == "rechts") 1f else -1f
            val d = c * 0.25f; val p = lijn(0xFFFFFFFF.toInt(), c * 0.1f)
            val ax = cx - sx * d; val ay = cy - d; val bx = cx + sx * d; val by = cy + d
            drawLine(ax, ay, bx, by, p)
            drawLine(bx, by, bx - sx * c * 0.2f, by, p); drawLine(bx, by, bx, by - c * 0.2f, p)
        }
        "einde" -> {
            val p = lijn(0xFFFFFFFF.toInt(), c * 0.06f)
            drawCircle(cx, cy, c * 0.34f, p)
            val d = c * 0.24f
            drawLine(cx + d, cy - d, cx - d, cy + d, lijn(0xFFFFFFFF.toInt(), c * 0.08f))
        }
        "open" -> {
            val p = lijn(0xFF34C759.toInt(), c * 0.1f); val d = c * 0.27f
            drawLine(cx, cy - d, cx, cy + d, p)
            drawLine(cx, cy + d, cx - c * 0.17f, cy + d - c * 0.17f, p); drawLine(cx, cy + d, cx + c * 0.17f, cy + d - c * 0.17f, p)
        }
        else -> {}
    }
}

private fun matrixMaat(n: Int, d: Float): Pair<Float, Float> {
    val c = CEL_DP * d; val g = 2f * d; val pad = 2.5f * d
    return (pad * 2 + n * c + (n - 1).coerceAtLeast(0) * g) to (pad * 2 + c)
}

private fun Canvas.matrixBord(x: Float, y: Float, d: Float, m: WegMatrix) {
    val stroken = m.rijstroken.sortedBy { it.nr }
    val (w, h) = matrixMaat(stroken.size, d)
    drawRoundRect(RectF(x, y, x + w, y + h), 3f * d, 3f * d, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF1C1C1E.toInt() })
    val c = CEL_DP * d; val g = 2f * d; val pad = 2.5f * d
    stroken.forEachIndexed { i, r -> rijstrook(x + pad + i * (c + g), y + pad, c, r) }
}

/**
 * A post along the road: the hectometre sign at the road side and, when there is one, the matrix sign beyond it
 * (on the outside). Every sign turns with rotation = direction − 90, so the long side of the bitmap lies along the road:
 * Li (left of the direction of travel) stands above that line, its bottom edge on the road; Re below it, its top edge
 * on the road. [d] = display density.
 */
fun paalBitmap(p: WegPaal?, m: WegMatrix?, links: Boolean, d: Float): Bitmap {
    val key = "paal-${p?.weg}-${p?.km}-$links-${m?.rijstroken?.joinToString { "${it.nr}${it.beeld}${it.waarde}${it.rood}${it.pijl}" }}-$d"
    wegCache[key]?.let { return it }
    val hw = HECTO_BREEDTE_DP * d; val hh = hw * HH / HW
    val (mw, mh) = m?.let { matrixMaat(it.rijstroken.size, d) } ?: (0f to 0f)
    val gap = if (m != null && p != null) 3f * d else 0f
    val paalH = if (m != null && p == null) 4f * d else 0f
    val w = maxOf(if (p != null) hw else 0f, mw, 1f)
    val h = (if (p != null) hh else 0f) + gap + mh + paalH
    val b = Bitmap.createBitmap(w.toInt().coerceAtLeast(1), h.toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
    val c = Canvas(b)
    val grijs = Paint().apply { color = 0xFF6B7280.toInt() }
    if (links) {
        // Road at the bottom: hectometre sign below, matrix sign above it.
        if (m != null) {
            c.matrixBord((w - mw) / 2f, 0f, d, m)
            if (paalH > 0) c.drawRect(w / 2f - 1f * d, mh, w / 2f + 1f * d, h, grijs)
        }
        if (p != null) c.hectoBord((w - hw) / 2f, h - hh, hw / HW, p.weg, p.kmTekst, "Li")
    } else {
        // Road at the top: hectometre sign at the top, matrix sign below it.
        if (p != null) c.hectoBord((w - hw) / 2f, 0f, hw / HW, p.weg, p.kmTekst, "Re")
        if (m != null) {
            if (paalH > 0) c.drawRect(w / 2f - 1f * d, 0f, w / 2f + 1f * d, paalH, grijs)
            c.matrixBord((w - mw) / 2f, h - mh, d, m)
        }
    }
    if (wegCache.size > 300) wegCache.clear()
    wegCache[key] = b
    return b
}

/**
 * 2.1.1 Snelwegbeeld (approved proposal): the hectometre sign upright and readable (red road number and Li/Re on top,
 * the kilometre below) and the matrix sign of the same carriageway directly under it, with exactly the lanes of the
 * portal (lane 1 on the left). Not turned with the road; the map places it beside the road.
 */
fun bordBitmap(p: WegPaal?, m: WegMatrix?, d: Float): Bitmap {
    val key = "bord-${p?.weg}-${p?.km}-${p?.zijde}-${m?.rijstroken?.sortedBy { it.nr }?.joinToString { "${it.nr}${it.beeld}${it.waarde}${it.rood}${it.pijl}" }}-$d"
    wegCache[key]?.let { return it }
    val hw = if (p != null) 58f * d else 0f; val hh = if (p != null) 40f * d else 0f
    val (mw, mh) = m?.let { matrixMaat(it.rijstroken.size, d) } ?: (0f to 0f)
    val gap = if (p != null && m != null) 3f * d else 0f
    val w = maxOf(hw, mw, 1f); val h = hh + gap + mh
    val b = Bitmap.createBitmap(w.toInt().coerceAtLeast(1), h.toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
    val c = Canvas(b)
    if (p != null) {
        val x = (w - hw) / 2f
        // White outline (also readable on a dark or aerial map), green sign, thin white inner border.
        c.drawRoundRect(RectF(x, 0f, x + hw, hh), 6f * d, 6f * d, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFFFFFFF.toInt() })
        c.drawRoundRect(RectF(x + 1.5f * d, 1.5f * d, x + hw - 1.5f * d, hh - 1.5f * d), 5f * d, 5f * d, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF1F6E3B.toInt() })
        val rood = RectF(x + 5f * d, 5f * d, x + 27f * d, 15.5f * d)
        c.drawRoundRect(rood, 2.5f * d, 2.5f * d, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFC8102E.toInt() })
        fun tekst(t: String, cx: Float, base: Float, grootte: Float, max: Float) {
            val pt = tekstPaint(0xFFFFFFFF.toInt(), grootte)
            if (pt.measureText(t) > max) pt.textSize *= max / pt.measureText(t)
            c.drawText(t, cx, base, pt)
        }
        tekst(p.weg, rood.centerX(), rood.bottom - 2.6f * d, 8.5f * d, rood.width() - 3f * d)
        tekst(if (p.isLinks) "Li" else "Re", x + hw - 14f * d, 14f * d, 8.5f * d, 20f * d)
        tekst(p.kmTekst, x + hw / 2f, hh - 7f * d, 16f * d, hw - 10f * d)
    }
    if (m != null) c.matrixBord((w - mw) / 2f, hh + gap, d, m)
    if (wegCache.size > 300) wegCache.clear()
    wegCache[key] = b
    return b
}

private val dripPlaatjes = java.util.concurrent.ConcurrentHashMap<String, Bitmap>()
/** The loaded picture of a text sign without lines (null when it has lines, none, or is not loaded yet). */
fun dripPlaatje(t: WegTekstbord): Bitmap? = if (t.regels.isEmpty()) t.afbeelding?.let { dripPlaatjes[it] } else null
/** Loads the pictures of the text signs that only have a picture (most of them); call before showing [w]. */
suspend fun laadDripPlaatjes(w: nl.lrvdlinden.aalerts.data.WegBeeld) {
    if (dripPlaatjes.size > 400) dripPlaatjes.clear()
    w.tekstborden.filter { it.regels.isEmpty() && !it.afbeelding.isNullOrBlank() && !dripPlaatjes.containsKey(it.afbeelding) }.take(40).forEach { t ->
        nl.lrvdlinden.aalerts.data.Api.dripPng(t.afbeelding!!)?.let { b -> android.graphics.BitmapFactory.decodeByteArray(b, 0, b.size)?.let { dripPlaatjes[t.afbeelding] = it } }
    }
}

/** Text sign (DRIP): black panel with amber monospace lines (or its picture), on a small post at the road side (same layout rule as above). */
fun dripBitmap(t: WegTekstbord, links: Boolean, d: Float): Bitmap {
    dripPlaatje(t)?.let { return dripPlaatjeBitmap(it, t.afbeelding ?: "", links, d) }
    val regels = t.regels.take(4).ifEmpty { listOf(" ") }
    val key = "drip-${regels.joinToString("|")}-$links-$d"
    wegCache[key]?.let { return it }
    val p = tekstPaint(0xFFFFB000.toInt(), 7.5f * d, vet = true, mono = true)
    val fm = p.fontMetrics
    val regelH = (fm.descent - fm.ascent) * 1.05f
    val pad = 3f * d
    val tw = regels.maxOf { p.measureText(it) }
    val w = tw + pad * 2
    val ph = regelH * regels.size + pad * 2
    val paal = 5f * d
    val b = Bitmap.createBitmap(w.toInt().coerceAtLeast(1), (ph + paal).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
    val c = Canvas(b)
    val top = if (links) 0f else paal
    val grijs = Paint().apply { color = 0xFF6B7280.toInt() }
    if (links) c.drawRect(w / 2f - 1.2f * d, ph - 1f, w / 2f + 1.2f * d, ph + paal, grijs) else c.drawRect(w / 2f - 1.2f * d, 0f, w / 2f + 1.2f * d, paal + 1f, grijs)
    c.drawRoundRect(RectF(0f, top, w, top + ph), 2.5f * d, 2.5f * d, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF000000.toInt() })
    c.drawRoundRect(RectF(0.5f * d, top + 0.5f * d, w - 0.5f * d, top + ph - 0.5f * d), 2f * d, 2f * d, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1f * d; color = 0xFF3A3A3C.toInt() })
    regels.forEachIndexed { i, r -> c.drawText(r, w / 2f, top + pad + i * regelH - fm.ascent, p) }
    if (wegCache.size > 300) wegCache.clear()
    wegCache[key] = b
    return b
}

/** A text sign that only has a picture: the picture (about 54×36 dp) in the black panel, on its post. */
private fun dripPlaatjeBitmap(img: Bitmap, url: String, links: Boolean, d: Float): Bitmap {
    val key = "dripimg-$url-$links-$d"
    wegCache[key]?.let { return it }
    val pad = 2f * d
    val iw = 54f * d; val ih = iw * img.height / img.width.coerceAtLeast(1)
    val w = iw + pad * 2; val ph = ih + pad * 2; val paal = 5f * d
    val b = Bitmap.createBitmap(w.toInt().coerceAtLeast(1), (ph + paal).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
    val c = Canvas(b)
    val top = if (links) 0f else paal
    val grijs = Paint().apply { color = 0xFF6B7280.toInt() }
    if (links) c.drawRect(w / 2f - 1.2f * d, ph - 1f, w / 2f + 1.2f * d, ph + paal, grijs) else c.drawRect(w / 2f - 1.2f * d, 0f, w / 2f + 1.2f * d, paal + 1f, grijs)
    c.drawRoundRect(RectF(0f, top, w, top + ph), 2.5f * d, 2.5f * d, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF000000.toInt() })
    c.drawBitmap(img, null, RectF(pad, top + pad, pad + iw, top + pad + ih), Paint(Paint.FILTER_BITMAP_FLAG))
    if (wegCache.size > 300) wegCache.clear()
    wegCache[key] = b
    return b
}

/** Rotation of every sign: direction of the road − 90, so the bottom of the sign lies along the road. */
fun wegRotatie(richting: Double): Float = (((richting - 90) % 360 + 360) % 360).toFloat()
