package nl.lrvdlinden.aalerts.ui

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

// 2.1.1 Snelwegbeeld (same as the approved proposal): every sign stands upright next to the road, at a fixed distance on
// the screen, on the outer side of its own carriageway (Re to the right of the direction of increasing hectometres, Li to
// the left), with a thin dotted line to its exact spot. Zoomed out, signs that would touch are left out one by one.
// Pure screen geometry, so it can be tested without a map.

/** One sign to place: its spot on the screen (px), its bitmap size (px), the screen direction of travel of its carriageway. */
data class WegLabel(
    val id: String,
    /** Spot on the screen of the exact location (px, y downwards). */
    val x: Float, val y: Float,
    val breedte: Float, val hoogte: Float,
    /** Direction of travel of that carriageway on the screen, degrees clockwise from screen-up (= course − map bearing). */
    val schermRichting: Double,
    /** Order along the road (side, then hectometre): thinning keeps the first and leaves out what touches a kept one. */
    val volgorde: Double,
)

/** Where a sign goes: the centre of the bitmap and the end of the dotted line at the sign (px). */
data class WegPlek(val id: String, val cx: Float, val cy: Float, val lijnX: Float, val lijnY: Float)

/**
 * Places every sign to the right of its own direction of travel (the outer shoulder: for Re that is right of increasing
 * hectometres, for Li, which drives the other way, left of them), [afstand] px from the spot, upright. Signs whose
 * rectangle (plus [marge]) would overlap a sign kept before are left out ("om en om" along the road).
 */
fun plaatsWegBorden(labels: List<WegLabel>, afstand: Float, marge: Float): List<WegPlek> {
    data class Rect(val l: Float, val t: Float, val r: Float, val b: Float) {
        fun raakt(o: Rect) = l < o.r && o.l < r && t < o.b && o.t < b
    }
    val gehouden = mutableListOf<Rect>()
    val uit = mutableListOf<WegPlek>()
    for (lb in labels.sortedBy { it.volgorde }) {
        val a = Math.toRadians(lb.schermRichting)
        // Right of the direction of travel on the screen (x right, y down): (cos a, sin a).
        val nx = cos(a).toFloat(); val ny = sin(a).toFloat()
        // Half the extent of the bitmap along that normal, so its near edge is exactly [afstand] from the spot.
        val half = abs(nx) * lb.breedte / 2f + abs(ny) * lb.hoogte / 2f
        val cx = lb.x + nx * (afstand + half); val cy = lb.y + ny * (afstand + half)
        val r = Rect(cx - lb.breedte / 2f - marge, cy - lb.hoogte / 2f - marge, cx + lb.breedte / 2f + marge, cy + lb.hoogte / 2f + marge)
        if (gehouden.any { it.raakt(r) }) continue
        gehouden += r
        uit += WegPlek(lb.id, cx, cy, lb.x + nx * afstand, lb.y + ny * afstand)
    }
    return uit
}
