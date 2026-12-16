// Homepage section "Statistieken": shows only the categories whose data source is available (/v1/statistics/sources,
// same API and site token as the rest of a-alerts.nl). No figures here; they are on /statistieken with their source.
const API = (window.P2000_CONFIG && window.P2000_CONFIG.api) || "https://api.a-alerts.nl";
const MATCH = { p2000: ["p2000", "persalarm"], politie: ["politie", "police"], brandweer: ["brandweer", "fire", "nipv"], ambulance: ["ambulance", "rav"], helikopters: ["heli", "adsb"], hulpdienstlocaties: ["locatie", "locations"] };
const catVan = (b) => {
  if (/(^|_)(api|rss|nieuws|news|mik)$/.test(String(b.id || "").toLowerCase()) || String(b.type || "").toLowerCase() === "rss") return null; // news is never on the website
  const c = String(b.categorie || b.id || "").toLowerCase();
  return Object.keys(MATCH).find((k) => MATCH[k].some((m) => c.includes(m))) || null;
};
(async () => {
  const lijst = document.getElementById("statCats");
  if (!lijst) return;
  try {
    const r = await fetch(`${API}/v1/statistics/sources`, { signal: AbortSignal.timeout(10_000) });
    if (!r.ok) return;
    const d = await r.json();
    const bronnen = Array.isArray(d) ? d : d.bronnen || d.sources || d.items || [];
    // On and not hidden, and available or with at least one tab with data (contract §9.2: tabs[].beschikbaar).
    const metData = (b) => b.beschikbaar === true || (Array.isArray(b.tabs) && b.tabs.some((t) => t && t.beschikbaar !== false && t.id !== "kaart"));
    const aan = new Set(bronnen.filter((b) => b && b.actief !== false && !b.verborgen && metData(b)).map(catVan).filter(Boolean));
    lijst.querySelectorAll("[data-cat]").forEach((li) => { li.hidden = !aan.has(li.dataset.cat); });
    lijst.hidden = !aan.size;
  } catch { /* the section keeps its link to /statistieken */ }
})();
