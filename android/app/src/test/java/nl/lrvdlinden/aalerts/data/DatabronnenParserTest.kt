package nl.lrvdlinden.aalerts.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Every real API answer of the probe (src/test/resources/probe/dump-*.txt, "DUMP <pad> <params> <json>") through the
 * parsers of the app: a block must keep its items, map, key figures and series. Some dumps were cut off by the probe;
 * they are closed first (open strings, objects and lists), so what is there is still checked.
 */
class DatabronnenParserTest {

    private data class Dump(val naam: String, val pad: String, val json: String)

    private fun dumps(): List<Dump> = (0..99).mapNotNull { i ->
        val naam = "probe/dump-%02d.txt".format(i)
        val tekst = javaClass.classLoader?.getResource(naam)?.readText() ?: return@mapNotNull null
        val pad = tekst.removePrefix("DUMP ").substringBefore(' ')
        // The JSON starts after the parameters object: "DUMP v1/… {params} {json}".
        val start = tekst.indexOf("} {").takeIf { it >= 0 }?.plus(2) ?: tekst.indexOf('{')
        Dump(naam, pad, sluit(tekst.substring(start).trim()))
    }

    /** Closes JSON that was cut off: an open string, a key without a value, a trailing comma, open objects and lists. */
    private fun sluit(json: String): String {
        val stapel = ArrayDeque<Char>()
        var inString = false; var escape = false
        for (c in json) {
            if (inString) { if (escape) escape = false else if (c == '\\') escape = true else if (c == '"') inString = false; continue }
            when (c) { '"' -> inString = true; '{' -> stapel.addLast('}'); '[' -> stapel.addLast(']'); '}', ']' -> stapel.removeLastOrNull() }
        }
        if (stapel.isEmpty() && !inString) return json
        var s = json
        if (escape) s = s.dropLast(1)
        if (inString) s += "\""
        s = s.trimEnd()
        // A key without its value ({"a": 1, "b") or a key with a colon ({"a": ) gets null.
        if (stapel.lastOrNull() == '}') {
            if (s.endsWith(":")) s += " null"
            else if (s.endsWith("\"")) {
                val open = s.lastIndexOf('"', s.length - 2)
                val voor = s.substring(0, open).trimEnd()
                if (voor.endsWith(",") || voor.endsWith("{")) s += ": null"
            }
        }
        if (s.endsWith(",")) s = s.dropLast(1)
        while (stapel.isNotEmpty()) s += stapel.removeLast()
        return s
    }

    @Test
    fun alleDumpsWordenGelezen() {
        val lijst = dumps()
        assertTrue("geen probe-dumps gevonden", lijst.size >= 11)
        for (d in lijst) {
            when {
                d.pad.startsWith("v1/statistics/sources") -> bronnen(d)
                d.pad.startsWith("v1/police/news") || d.pad.contains("missing") || d.pad.contains("wanted") || d.pad.startsWith("v1/safety-regions/incidents") -> berichten(d)
                else -> blok(d)
            }
        }
    }

    private fun bronnen(d: Dump) {
        val b = parseBronnen(d.json)
        assertTrue("${d.naam}: geen bronnen", b.isNotEmpty())
        // (The probe cut the sources off after a few; the categories that are there must have their tabs.)
        b.filter { StatCategorie.vanBron(it.categorie ?: it.id) != null && it.actief && it.beschikbaar }.forEach { s ->
            assertTrue("${d.naam}: ${s.id} zonder beschikbare tab", s.tabs.isEmpty() || s.tabs.any { s.tabAan(it.id) })
        }
        // Safety regions and regions are no statistics category.
        assertTrue(b.filter { it.categorie == "veiligheidsregio" || it.categorie == "regio" }.all { StatCategorie.vanBron(it.categorie!!) == null })
    }

    private fun berichten(d: Dump) {
        val b = parseBerichten(d.json)
        assertTrue("${d.naam}: geen berichten", b.isNotEmpty())
        b.forEach { m ->
            assertTrue("${d.naam}: bericht zonder id", m.id.isNotBlank())
            assertTrue("${d.naam}: bericht zonder titel", m.titel.isNotBlank())
            assertTrue("${d.naam}: bericht zonder bron", m.bron.isNotBlank())
        }
    }

    private fun blok(d: Dump) {
        val b = parseStatBlok(d.json)
        assertNotNull(b.bron)
        val pad = d.pad
        when {
            pad.startsWith("v1/emergency-services/locations") || pad.startsWith("v1/fire") || pad.startsWith("v1/ambulance") -> {
                assertTrue("${d.naam}: niet beschikbaar (${b.reden})", b.beschikbaar)
                assertTrue("${d.naam}: geen items", b.itemLijst.isNotEmpty())
                assertTrue("${d.naam}: items zonder plek", itemPunten(b.itemLijst).isNotEmpty())
                assertTrue("${d.naam}: geen kaartpunten", kaartPunten(b.kaart).isNotEmpty())
                assertTrue("${d.naam}: geen kerncijfers", b.kerncijfers.isNotEmpty())
                assertTrue("${d.naam}: punt zonder dienst", kaartPunten(b.kaart).all { it.type != "overig" } || pad.startsWith("v1/emergency-services"))
            }
            pad.startsWith("v1/statistics/overview") -> {
                assertTrue("${d.naam}: geen kerncijfers", b.kerncijfers.isNotEmpty())
                assertTrue("${d.naam}: kerncijfer zonder doel", b.kerncijfers.all { !it.doel.isNullOrBlank() })
                // Tiles of the categories in the app (P2000, police) are there; the others are left out by the app.
                assertTrue("${d.naam}: geen P2000/politie-tegels", b.kerncijfers.any { StatCategorie.van(it.doel) == StatCategorie.P2000 } && b.kerncijfers.any { StatCategorie.van(it.doel) == StatCategorie.POLITIE })
                // The source of a figure is a name (text).
                assertTrue("${d.naam}: kerncijfer zonder bron", b.kerncijfers.any { it.bronNaam != null })
                assertTrue("${d.naam}: kerncijfer zonder periode", b.kerncijfers.all { it.periode != null })
            }
            pad.startsWith("v1/police/statistics") && d.json.contains("\"tab\": \"kaart\"") -> {
                assertTrue("${d.naam}: geen wijkvlakken", kaartVlakken(b.kaart).isNotEmpty())
                assertTrue("${d.naam}: wijk zonder waarde", kaartVlakken(b.kaart).all { it.props.getal("waarde") != null })
                assertNotNull("${d.naam}: geen tabel", b.tabel)
            }
            pad.startsWith("v1/police/statistics") -> {
                assertTrue("${d.naam}: geen kerncijfers", b.kerncijfers.isNotEmpty())
                assertTrue("${d.naam}: geen reeksen", b.reeksen.any { it.punten.isNotEmpty() })
                assertTrue("${d.naam}: lege verdeling", b.verdelingen.all { it.items.isNotEmpty() })
            }
            pad.startsWith("v1/helicopters") -> {
                assertTrue("${d.naam}: geen kerncijfers", b.kerncijfers.isNotEmpty())
                assertTrue("${d.naam}: geen reeksen", b.reeksen.isNotEmpty())
                assertTrue("${d.naam}: geen verdelingen", b.verdelingen.isNotEmpty())
            }
            pad.startsWith("v1/statistics/p2000") -> {
                assertEquals("${d.naam}: kerncijfers", true, b.kerncijfers.isNotEmpty())
                assertTrue("${d.naam}: geen reeksen", b.reeksen.any { it.punten.isNotEmpty() })
                // (The probe cut this dump off before the heatmap; checked when it is there.)
                if (d.json.contains("\"heatmap\": {")) {
                    assertNotNull("${d.naam}: geen heatmap", b.heatmap)
                    assertTrue("${d.naam}: heatmap leeg", b.heatmap!!.waarden.isNotEmpty() && b.heatmap!!.x.size == 24)
                }
            }
            else -> assertFalse("${d.naam}: leeg blok", b.leeg)
        }
    }

    /**
     * Only Alle hulpdiensten, P2000 and Politie Open Data are in the app: the sources of fire brigade, ambulance,
     * helicopters and locations (as the probe lists them) never make a category, also not through a link or push.
     */
    @Test
    fun alleenOverzichtP2000EnPolitie() {
        fun tabs(ids: List<String>, aan: Set<String>) = "[" + ids.joinToString(",") { """{"id":"$it","label":"$it","beschikbaar":${it in aan}}""" } + "]"
        val politieTabs = listOf("overzicht", "criminaliteit", "diefstal", "inbraken", "geweld", "overlast", "reactietijden", "wijken", "trends", "kaart")
        val json = """{"bronnen":[
            {"id":"p2000","categorie":"p2000","actief":true,"beschikbaar":true,"tabs":${tabs(listOf("overzicht", "politie", "trends"), setOf("overzicht", "politie", "trends"))}},
            {"id":"politie_open_data","categorie":"politie","actief":true,"beschikbaar":true,"verborgen_tabs":["wijken"],"tabs":${tabs(politieTabs, politieTabs.toSet())}},
            {"id":"politie_bureaus","categorie":"locaties","actief":true,"beschikbaar":true,"tabs":${tabs(listOf("overzicht", "politie", "kaart"), setOf("overzicht", "politie", "kaart"))}},
            {"id":"nipv_brandweer","categorie":"brandweer","actief":true,"beschikbaar":true,"tabs":${tabs(listOf("kazernes", "kaart"), setOf("kazernes", "kaart"))}},
            {"id":"ambulancezorg","categorie":"ambulance","actief":true,"beschikbaar":true,"tabs":${tabs(listOf("mmt", "kaart"), setOf("mmt", "kaart"))}},
            {"id":"helikopters","categorie":"helikopters","actief":true,"beschikbaar":true,"tabs":${tabs(listOf("overzicht"), setOf("overzicht"))}},
            {"id":"vr06","categorie":"veiligheidsregio","actief":true,"beschikbaar":true,"tabs":[]}
        ]}"""
        StatStore.bronnen = parseBronnen(json)
        assertEquals(listOf(StatCategorie.ALLE, StatCategorie.P2000, StatCategorie.POLITIE), StatCategorie.entries.filter { StatStore.zichtbaar(it) })
        listOf("brandweer", "ambulance", "helikopters", "locaties", "nipv_brandweer", "osm_posten", "politie_bureaus", "veiligheidsregio").forEach {
            assertEquals("$it hoort niet bij een categorie", null, StatCategorie.van(it))
        }
        // A tab hidden in the beheer is not shown; the police only from its own statistics source.
        assertEquals(politieTabs - "wijken", StatStore.tabs(StatCategorie.POLITIE).map { it.first })
        assertEquals("overzicht", StatStore.standaardTab(StatCategorie.P2000))
        assertTrue(StatStore.tabAan(StatCategorie.POLITIE, "kaart"))
        assertFalse(StatStore.tabAan(StatCategorie.POLITIE, "wijken"))
        StatStore.bronnen = null
    }
}
