// "Wat betekent deze melding?": the kind of alert in plain words, every abbreviation in it and the pager text as it came.
// Same build-up as the apps (GET /v1/meldingen/{guid}/uitleg). Without the server: the abbreviation list as a fallback.
import { API, esc, DIENSTEN, asset } from "./core.js?v=68";

const INFO = `<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9.5" fill="none" stroke="currentColor" stroke-width="2"/><path d="M12 11v6" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/><circle cx="12" cy="7.6" r="1.3" fill="currentColor"/></svg>`;

/** The red link under the alert text. */
export const uitlegLinkHTML = () => `<button type="button" class="uitleg-link" data-uitleg>${INFO}<span>Wat betekent deze melding?</span></button>`;

export async function fetchUitleg(guid) {
  const r = await fetch(`${API}/v1/meldingen/${encodeURIComponent(guid)}/uitleg`, { signal: AbortSignal.timeout(10_000) });
  if (!r.ok) throw new Error(`HTTP ${r.status}`);
  return r.json();
}

let afkCache = null;
async function afkortingen() {
  afkCache ||= fetch(`${API}/v1/afkortingen`, { signal: AbortSignal.timeout(10_000) }).then((r) => (r.ok ? r.json() : { items: [] }))
    .then((j) => (j.items || []).filter((a) => a.term && a.uitleg)).catch(() => { afkCache = null; return []; });
  return afkCache;
}

/** Like the apps: whole words only, longest term first ("OvD-B" before "OvD"). */
export function lokaleUitleg(tekst, lijst) {
  const treffers = [];
  const escRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  for (const a of lijst.filter((x) => x.in_tekst !== false).sort((x, y) => y.term.length - x.term.length)) {
    const re = new RegExp(`(?<![\\p{L}\\p{N}])${escRe(a.term)}(?![\\p{L}\\p{N}])`, a.hoofdletters ? "gu" : "giu");
    for (const m of tekst.matchAll(re)) {
      const s = m.index, e = s + m[0].length;
      if (!treffers.some((t) => t.s < e && s < t.e)) treffers.push({ s, e, a });
    }
  }
  treffers.sort((x, y) => x.s - y.s);
  const delen = [], afk = [];
  let i = 0;
  for (const t of treffers) {
    if (t.s > i) delen.push({ t: tekst.slice(i, t.s) });
    const id = `a:${t.a.term.toLowerCase()}`;
    delen.push({ t: tekst.slice(t.s, t.e), id });
    if (!afk.some((x) => x.id === id)) afk.push({ id, term: t.a.term, uitleg: t.a.uitleg });
    i = t.e;
  }
  if (i < tekst.length) delen.push({ t: tekst.slice(i) });
  return { soort: null, afkortingen: afk, delen };
}

function inhoudHTML(u, m, fout) {
  const tekst = m.full_melding || m.title || "";
  const delen = u.delen?.length ? u.delen : [{ t: tekst }];
  const s = u.soort;
  const d = s ? DIENSTEN[s.dienst] || DIENSTEN[m.dienst] || DIENSTEN.onbekend : null;
  return `${fout ? `<p class="ul-fout">De uitleg kon nu niet worden geladen. Hieronder staan de afkortingen uit de afkortingenlijst.</p>` : ""}
    ${s ? `<div class="ul-soort" style="--c:${d.text}"><span class="ul-dot" style="background:${d.color}"></span>${esc([d.label, s.groep].filter(Boolean).join(" · "))}</div>
      <h2 class="ul-titel" id="ulTitel">${esc(s.titel)}</h2>${s.uitleg ? `<p class="ul-uitleg">${esc(s.uitleg)}</p>` : ""}` : `<h2 class="sr-only" id="ulTitel">Wat betekent deze melding?</h2>`}
    ${u.afkortingen?.length ? `<h3 class="ul-kop">Afkortingen in deze melding</h3>
      <ul class="ul-afk">${u.afkortingen.map((a) => `<li><button type="button" data-afk="${esc(a.id)}"><code>${esc(a.term)}</code><span>${esc(a.uitleg)}</span></button></li>`).join("")}</ul>`
      : !s ? `<p class="ul-uitleg">In deze melding staan geen afkortingen die we kunnen uitleggen.</p>` : ""}
    <h3 class="ul-kop">Zo kwam het binnen</h3>
    <p class="ul-pager">${delen.map((x) => (x.id ? `<button type="button" data-afk="${esc(x.id)}">${esc(x.t)}</button>` : esc(x.t))).join("")}</p>
    ${u.bron ? `<p class="ul-bron">${esc(u.bron)}</p>` : ""}
    <button type="button" class="ul-meld" data-ul-feedback>Klopt de uitleg niet? Laat het weten</button>
    <a class="ul-alle" href="${asset("afkortingen")}">Alle afkortingen</a>`;
}

/**
 * Opens the panel (a sheet on a phone). onFeedback(): "Klopt de uitleg niet?" → the site's own report form.
 * Returns the panel element.
 */
export function openUitleg(m, { onFeedback } = {}) {
  document.querySelector(".ul-bg")?.remove();
  const bg = document.createElement("div");
  bg.className = "ul-bg";
  bg.innerHTML = `<div class="ul" role="dialog" aria-modal="true" aria-labelledby="ulTitel">
    <div class="ul-grip" aria-hidden="true"></div>
    <div class="ul-bar"><button type="button" class="ul-klaar" data-ul-sluit>Klaar</button></div>
    <div class="ul-body"><div class="ul-laden" role="status">Uitleg ophalen…</div></div></div>`;
  const vorige = document.activeElement;
  const sluit = () => { bg.remove(); document.removeEventListener("keydown", toets); vorige?.focus?.(); };
  const toets = (e) => { if (e.key === "Escape") sluit(); };
  document.addEventListener("keydown", toets);
  bg.addEventListener("click", (e) => {
    if (e.target === bg || e.target.closest("[data-ul-sluit]")) { sluit(); return; }
    if (e.target.closest("[data-ul-feedback]")) { sluit(); onFeedback?.(); return; }
    const knop = e.target.closest("[data-afk]");
    if (!knop) return;
    const id = knop.dataset.afk, aan = !knop.classList.contains("on");
    bg.querySelectorAll("[data-afk]").forEach((b) => b.classList.toggle("on", aan && b.dataset.afk === id));
  });
  document.body.append(bg);
  bg.querySelector(".ul-klaar").focus();
  const body = bg.querySelector(".ul-body");
  (async () => {
    let u, fout = false;
    try { u = await fetchUitleg(m.guid); } catch {
      fout = true;
      u = lokaleUitleg(m.full_melding || m.title || "", await afkortingen());
    }
    if (!bg.isConnected) return;
    body.innerHTML = inhoudHTML(u, m, fout);
  })();
  return bg;
}
