package nl.lrvdlinden.aalerts.ui

import nl.lrvdlinden.aalerts.data.WegBeeld
import nl.lrvdlinden.aalerts.data.WegMatrix
import nl.lrvdlinden.aalerts.data.WegPaal
import nl.lrvdlinden.aalerts.data.WegRijstrook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Snelwegbeeld: signs beside the road on the right side, thinning when zoomed out, portals under the right post. */
class SnelwegbeeldTest {

    private fun label(id: String, y: Float, richting: Double, volgorde: Double) = WegLabel(id, 500f, y, 120f, 80f, richting, volgorde)

    @Test
    fun reRechtsLiLinksRechtop() {
        // A road running up the screen: Re drives up (0°), Li drives down (180°).
        val p = plaatsWegBorden(listOf(label("re", 800f, 0.0, 1.0), label("li", 400f, 180.0, 100_001.0)), 40f, 6f).associateBy { it.id }
        val re = p.getValue("re"); val li = p.getValue("li")
        assertTrue("Re rechts van de weg", re.cx > 500f + 40f)
        assertEquals("Re op dezelfde hoogte", 800f, re.cy, 0.5f)
        assertEquals("rand op vaste afstand", 500f + 40f + 60f, re.cx, 0.5f)
        assertTrue("Li links van de weg", li.cx < 500f - 40f)
        // The dotted line ends at the near edge of the sign.
        assertEquals(540f, re.lijnX, 0.5f); assertEquals(460f, li.lijnX, 0.5f)
        // Map turned 90° (road now runs left-right on the screen): Re goes below the road.
        val gedraaid = plaatsWegBorden(listOf(label("re", 800f, 90.0, 1.0)), 40f, 6f).single()
        assertTrue(gedraaid.cy > 800f + 40f); assertEquals(500f, gedraaid.cx, 0.5f)
    }

    @Test
    fun omEnOmWeglatenBijBotsing() {
        // Zoomed out: posts every 50 px along the road, signs 80 px high → every other one stays.
        val labels = (0 until 8).map { label("re$it", 1000f - it * 50f, 0.0, it.toDouble()) }
        val gehouden = plaatsWegBorden(labels, 40f, 6f).map { it.id }
        assertEquals(listOf("re0", "re2", "re4", "re6"), gehouden)
        // Zoomed in (200 px apart): all of them.
        assertEquals(8, plaatsWegBorden((0 until 8).map { label("re$it", 2000f - it * 200f, 0.0, it.toDouble()) }, 40f, 6f).size)
        // Li and Re at the same hectometre never take each other's place.
        assertEquals(2, plaatsWegBorden(listOf(label("re", 800f, 0.0, 1.0), label("li", 800f, 180.0, 100_001.0)), 40f, 6f).size)
    }

    @Test
    fun portaalOnderDeJuistePaalMetAlleRijstroken() {
        fun paal(km: Double, zijde: String, lat: Double) = WegPaal("A50", km, zijde, lat, 5.95, if (zijde == "Re") 0.0 else 180.0)
        fun matrix(id: String, km: Double, zijde: String, lat: Double, n: Int) = WegMatrix(id, "A50", km, zijde, lat, 5.95, if (zijde == "Re") 0.0 else 180.0,
            (1..n).map { WegRijstrook(it, if (it == 2) "leeg" else "open") })
        val w = WegBeeld(
            palen = listOf(paal(192.0, "Re", 52.100), paal(192.5, "Re", 52.1045), paal(192.0, "Li", 52.100), paal(192.5, "Li", 52.1045)),
            matrix = listOf(matrix("a", 192.41, "Re", 52.1037, 3), matrix("b", 192.02, "Re", 52.1002, 2), matrix("c", 192.48, "Li", 52.1043, 2), matrix("d", 195.0, "Re", 52.13, 4)),
        )
        val (bij, los) = w.koppel()
        assertEquals("a", bij[1]?.id); assertEquals(3, bij[1]?.rijstroken?.size)
        assertEquals("b", bij[0]?.id); assertEquals(2, bij[0]?.rijstroken?.size)
        assertEquals("c", bij[3]?.id)
        assertEquals(null, bij[2])
        assertEquals(listOf("d"), los.map { it.id })
    }
}
