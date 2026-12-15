// Map layer "Veiligheidsregio's": the borders of all 25 safety regions, each in its own colour (only the line, no fill
// and no name), same as the apps. "Regio-indeling" chooses which regions show (kept in this browser).
import { API, esc, prefs } from "./core.js?v=68";

const KEY = "p2000.regiosUit";
let cache = null;

/** GET /v1/veiligheidsregios: [{nr, naam, kleur, lat, lon, vlakken: [[[lat, lon], …], …]}], sorted by number. */
export function fetchRegios() {
  cache ||= fetch(`${API}/v1/veiligheidsregios`, { signal: AbortSignal.timeout(15_000) })
    .then((r) => { if (!r.ok) throw new Error(r.status); return r.json(); })
    .then((j) => (j.regios || []).slice().sort((a, b) => a.nr - b.nr))
    .catch(() => { cache = null; return []; });
  return cache;
}

/** The numbers of the regions switched off; empty = all of them. */
export const regiosUit = () => new Set((prefs.get(KEY, []) || []).map(String));
const zetRegiosUit = (s) => prefs.set(KEY, [...s]);

/** One thin line (2 pt) per ring in the colour of its region. */
export async function regioLijnen(mk) {
  const uit = regiosUit();
  return (await fetchRegios()).filter((r) => !uit.has(String(r.nr))).flatMap((r) => (r.vlakken || []).filter((ring) => ring.length > 2).map((ring) => {
    const pts = ring.map(([lat, lon]) => new mk.Coordinate(lat, lon));
    pts.push(pts[0]);
    return new mk.PolylineOverlay(pts, { style: new mk.Style({ strokeColor: r.kleur || "#6B7280", strokeOpacity: 0.95, lineWidth: 2, lineJoin: "round" }) });
  }));
}

/** "Regio-indeling – Bekijk de grenzen van veiligheidsregio's": "Alle regio's" and the 25 regions with a tick. */
export function openRegioIndeling(onChange) {
  document.querySelector(".ul-bg")?.remove();
  const bg = document.createElement("div");
  bg.className = "ul-bg";
  bg.innerHTML = `<div class="ul" role="dialog" aria-modal="true" aria-labelledby="rgTitel">
    <div class="ul-grip" aria-hidden="true"></div>
    <div class="ul-bar"><button type="button" class="ul-klaar" data-ul-sluit>Klaar</button></div>
    <div class="ul-body"><h2 class="ul-titel" id="rgTitel">Regio-indeling</h2><p class="ul-uitleg">Bekijk de grenzen van veiligheidsregio's</p>
      <div class="rg-lijst"><div class="ul-laden" role="status">Regio's ophalen…</div></div></div></div>`;
  const vorige = document.activeElement;
  const sluit = () => { bg.remove(); document.removeEventListener("keydown", toets); vorige?.focus?.(); };
  const toets = (e) => { if (e.key === "Escape") sluit(); };
  document.addEventListener("keydown", toets);
  bg.addEventListener("click", (e) => { if (e.target === bg || e.target.closest("[data-ul-sluit]")) sluit(); });
  document.body.append(bg);
  bg.querySelector(".ul-klaar").focus();
  const lijst = bg.querySelector(".rg-lijst");
  fetchRegios().then((regios) => {
    if (!bg.isConnected) return;
    if (!regios.length) { lijst.innerHTML = `<p class="ul-fout">De regio's zijn nu niet op te halen. Probeer het later opnieuw.</p>`; return; }
    const teken = () => {
      const uit = regiosUit();
      lijst.innerHTML = `<label class="rg-alle"><span>Alle regio's</span><input type="checkbox" role="switch" data-alle${uit.size ? "" : " checked"}></label>
        <ul>${regios.map((r) => `<li><label><span class="rg-dot" style="background:${esc(r.kleur)}"></span><span class="rg-naam"><b>${esc(r.naam)}</b><small>Veiligheidsregio ${r.nr}</small></span>
          <input type="checkbox" data-nr="${r.nr}"${uit.has(String(r.nr)) ? "" : " checked"} aria-label="${esc(r.naam)}"><i class="rg-vink" aria-hidden="true"></i></label></li>`).join("")}</ul>`;
    };
    teken();
    lijst.addEventListener("change", (e) => {
      const uit = regiosUit();
      if (e.target.matches("[data-alle]")) zetRegiosUit(e.target.checked ? new Set() : new Set(regios.map((r) => String(r.nr))));
      else if (e.target.dataset.nr) { const nr = e.target.dataset.nr; e.target.checked ? uit.delete(nr) : uit.add(nr); zetRegiosUit(uit); }
      teken();
      onChange?.();
    });
  });
  return bg;
}

/** The region a spot lies in (even-odd over all rings, so holes count); rings as [lat, lon]. */
export function regioOpPunt(regios, lat, lon) {
  const uit = regiosUit();
  return regios.find((r) => {
    if (uit.has(String(r.nr))) return false;
    let binnen = false;
    for (const ring of r.vlakken || []) {
      for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        const [yi, xi] = ring[i], [yj, xj] = ring[j];
        if ((yi > lat) !== (yj > lat) && lon < ((xj - xi) * (lat - yi)) / (yj - yi) + xi) binnen = !binnen;
      }
    }
    return binnen;
  }) || null;
}

/**
 * The pill "● Regio <naam>" for the middle of a MapKit map, zoomed in far enough (about zoom 10: less than ~0.35° of
 * latitude in view). [el] is shown or hidden; [aan] says whether the layer is on.
 */
export async function toonRegioPil(map, el, aan) {
  if (!el) return;
  const r = map?.region;
  if (!aan || !r || r.span.latitudeDelta > 0.35) { el.hidden = true; return; }
  const regio = regioOpPunt(await fetchRegios(), r.center.latitude, r.center.longitude);
  if (!regio) { el.hidden = true; return; }
  el.innerHTML = `<span class="rg-dot" style="background:${esc(regio.kleur)}"></span>Regio ${esc(String(regio.naam).replace(/^Veiligheidsregio\s+/i, ""))}`;
  el.hidden = false;
}
