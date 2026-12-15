import {
  trackVisit, fetchMeldingen, fetchMelding, fetchWeather, addView, DIENSTEN, SELECTABLE, PLAATSEN, dienstOf, asset, date,
  fmtTime, fmtTimeSec, fmtDay, fmtDateTime, ago, esc, dayKey, isRecent, isUrgent, prioText, plaatsText, hasStreet,
  capPlaats, story, today as todayStats, yesterday as yesterdayStats, isRead, markRead, prefs, distanceKm, appleMapsURL,
  API, loadMapKit, mapsAllowed, markerAnnotation, rondSrc, spread, layout, clusterAnnotation, clusterEl, spiderAnnotation, metWaarschuwingen, CONDITIONS, compass, demoMode, countUp,
} from "./core.js?v=68";
import {
  BRONNEN, fetchWaarschuwingen, fetchHelikopters, fetchLuchtvaart, LUCHT_SOORT, LUCHT_SOORTEN, luchtSoort, isBuitenland, luchtKeuze, zetLuchtKeuze, wKop, wTijd, wKleur, wOpKleur, wStatus, wIcon, wStart, isActief, isBeeindigd,
  wRings, kazerneRoutes, routeFase, geschattePositie, verband, heliAnnotation, heliInfo, warnAnnotation, warnOverlays, kazerneAnnotation, kazernes,
  heliGenoemd, heliNaam, heliRelevant, heliVoor, heliImg, vliegtWest, fetchSpoor, fetchSpoorVol, inzetVoor, inzetVan, inzetTekst, fetchVerloop, fetchPost, fetchApp, fetchPand, pandTekst, inDeLucht, inzetEenheden, fetchVluchten, fetchHeliStatus, meldToestel, spoorOverlay, vluchtTekst, heliLaag, geschat, fetchLocaties, locatieAnnotation, locatieSoort, locatieIcon, voorspellingTekst, voorspellingOverlay, afspeelPunt,
  fetchVerkeer, fetchWeerNL, weerNLOverlays, weerNLLabel, verkeerOverlay, verkeerAnnotation, flitserAnnotation, verkeerHTML,
  CODES, isOpgeheven, isKind, isVnog, wShareUrl, mShareUrl, routeLinks, weergave, zetWeergave, kaartKleur, volgKaartKleur, isGrootIncident, radarLaag, meldingFeedback, reistijdenHTML,
  fetchWegBeeld, wegBeeldLaag, wegLeeg, wegDichtBij, toonWegInfo, wegKijkvak, wegInfoHTML, wegInfoTitel } from "./aalerts.js?v=92";

import { uitlegLinkHTML, openUitleg } from "./uitleg.js?v=1";
import { regioLijnen, openRegioIndeling, toonRegioPil } from "./regios.js?v=1";

const $ = (id) => document.getElementById(id);
trackVisit();
const shell = $("shell");
const WINDOW_MS = 24 * 3600_000; // the timeline shows the last 24 hours, like the app

const params = new URLSearchParams(location.search);
const state = {
  extra: new Map(),
  list: [],
  known: new Set(),
  online: false,
  lastOk: null,
  tab: "pager",
  selected: null,
  search: "",
  diensten: new Set(params.get("dienst") && DIENSTEN[params.get("dienst")] ? [params.get("dienst")] : prefs.get("p2000.diensten", [])),
  plaats: prefs.get("p2000.plaats", ""),
  prio: prefs.get("p2000.prio", ""),
  radiusKm: Number(prefs.get("p2000.radius", 0)),
  here: null,
  hideRead: prefs.get("p2000.hideRead", false),
  // Hidden everywhere on the site (core.js fetchMeldingen): "Graag contact meldkamer" and test calls.
  verbergContact: prefs.get("p2000.verbergContact", false),
  verbergTest: prefs.get("p2000.verbergTest", false),
  mapHours: 6, // the map opens on the last 6 hours
  mapDiensten: new Set(SELECTABLE),
  mapBronnen: new Set(["nlalert", "burgernet", "amber", "vermistkind", "vnog"]),
  // A-Alerts
  warnings: [],
  bron: BRONNEN[params.get("bron")] ? params.get("bron") : "",
  helis: [],
  lucht: [],
  lagenOpen: prefs.get("p2000.lagenOpen", false),
  lagen: new Set(prefs.get("p2000.lagen", ["waarschuwingen", "knmi", "verkeer", "helikopters"])),
  view: "meldingen",
  history: null,
};

const icon = (m) => asset(`assets/img/${dienstOf(m).icon}.png`);
const PIN = `<svg viewBox="0 0 24 24"><path d="M12 22s7-6.2 7-12a7 7 0 1 0-14 0c0 5.8 7 12 7 12z" fill="currentColor"/><circle cx="12" cy="10" r="2.6" fill="var(--surface)"/></svg>`;

function toast(text) {
  const el = $("tplToast").content.firstElementChild.cloneNode(true);
  el.textContent = text;
  document.body.appendChild(el);
  setTimeout(() => el.remove(), 2400);
}

// ------------------------------------------------------------------ clock & status

function tick() {
  const now = new Date();
  $("clock").textContent = fmtTimeSec(now);
  $("dateLabel").textContent = now.toLocaleDateString("nl-NL", { weekday: "short", day: "numeric", month: "short", timeZone: "Europe/Amsterdam" });
  const s = $("status");
  const dot = s.querySelector(".live-dot");
  dot.classList.toggle("is-off", !state.online);
  s.lastElementChild.textContent = demoMode ? "Voorbeeldgegevens" : state.online ? `Online · ${state.lastOk ? "bijgewerkt " + ago(state.lastOk).replace("zojuist", "nu") : ""}` : "Offline";
}
setInterval(tick, 1000);

// ------------------------------------------------------------------ filtering

function inWindow(m) { return Date.now() - date(m).getTime() < WINDOW_MS; }

// Followed capcodes (star), as in the apps: always in the list, also outside the filters.
const capKey = (c) => String(c || "").replace(/\D/g, "");
const volgCaps = () => prefs.get("p2000.volgCapcodes", {});
const volgtCapcode = (m) => { const v = volgCaps(); return [m.capcode, ...(m.eenheden || []).map((u) => u.code)].some((c) => v[capKey(c)]); };

function matches(m, { ignoreSearch = false } = {}) {
  if (!inWindow(m)) return false;
  if (volgtCapcode(m) && !ignoreSearch && !state.search && !(state.hideRead && isRead(m) && m.guid !== state.selected)) return true;
  if (state.diensten.size && !state.diensten.has(m.dienst)) return false;
  if (state.plaats && capPlaats(m.stad) !== state.plaats) return false;
  if (state.prio) {
    const p = String(m.prioriteit || "").toUpperCase();
    if (state.prio === "urgent" ? !isUrgent(m) : state.prio === "B" ? !/^B/.test(p) : p !== state.prio) return false;
  }
  if (state.radiusKm && state.here) {
    if (m.plaatscentrum || m.lat == null || distanceKm(state.here, m) > state.radiusKm) return false;
  }
  if (state.hideRead && isRead(m) && m.guid !== state.selected) return false;
  if (!ignoreSearch && state.search) {
    const q = state.search.toLowerCase();
    const hay = [m.title, m.stad, m.locatie, m.categorie, m.capcode, m.full_melding, ...(m.eenheden || []).map((u) => `${u.code} ${u.naam}`)].join(" ").toLowerCase();
    if (!hay.includes(q)) return false;
  }
  return true;
}

function saveFilters() {
  prefs.set("p2000.diensten", [...state.diensten]);
  prefs.set("p2000.plaats", state.plaats);
  prefs.set("p2000.prio", state.prio);
  prefs.set("p2000.radius", state.radiusKm);
  prefs.set("p2000.hideRead", state.hideRead);
  prefs.set("p2000.verbergContact", state.verbergContact);
  prefs.set("p2000.verbergTest", state.verbergTest);
}

function renderActiveFilters() {
  const chips = [];
  for (const d of state.diensten) chips.push([`dienst:${d}`, DIENSTEN[d].label]);
  if (state.plaats) chips.push(["plaats", state.plaats]);
  if (state.prio) chips.push(["prio", state.prio === "urgent" ? "Alleen spoed" : state.prio === "B" ? "B1 / B2" : state.prio]);
  if (state.radiusKm) chips.push(["radius", `Binnen ${state.radiusKm} km`]);
  if (state.hideRead) chips.push(["read", "Bekeken verborgen"]);
  if (state.verbergContact) chips.push(["contact", "Zonder contact meldkamer"]);
  if (state.verbergTest) chips.push(["test", "Zonder testoproepen"]);
  if (state.bron) chips.push(["bron", `Alleen ${BRONNEN[state.bron].label}`]);
  $("activeFilters").innerHTML = chips.map(([k, t]) => `<button class="afilter" data-k="${k}">${esc(t)} ✕</button>`).join("");
  const n = chips.length;
  $("filterCount").hidden = !n;
  $("filterCount").textContent = n;
}

$("activeFilters").addEventListener("click", (e) => {
  const k = e.target.closest(".afilter")?.dataset.k;
  if (!k) return;
  if (k.startsWith("dienst:")) state.diensten.delete(k.slice(7));
  if (k === "plaats") state.plaats = "";
  if (k === "prio") state.prio = "";
  if (k === "radius") state.radiusKm = 0;
  if (k === "read") state.hideRead = false;
  if (k === "contact") { state.verbergContact = false; saveFilters(); refresh(); }
  if (k === "test") { state.verbergTest = false; saveFilters(); refresh(); }
  if (k === "bron") { state.bron = ""; history.replaceState(history.state, "", location.pathname + location.hash); }
  syncFilterInputs(); saveFilters(); render();
});

function syncFilterInputs() {
  $("fPlaats").value = state.plaats;
  $("fPrio").value = state.prio;
  $("fRadius").value = String(state.radiusKm);
  $("fHideRead").checked = state.hideRead;
  $("fContact").checked = state.verbergContact;
  $("fTest").checked = state.verbergTest;
  $("fBron").value = state.bron || "";
}

$("fPlaats").innerHTML += PLAATSEN.map((p) => `<option>${p}</option>`).join("");
syncFilterInputs();
$("filterBtn").addEventListener("click", () => {
  const open = $("filters").hidden;
  $("filters").hidden = !open;
  $("filterBtn").setAttribute("aria-expanded", String(open));
});
$("fPlaats").addEventListener("change", (e) => { state.plaats = e.target.value; saveFilters(); render(); });
$("fPrio").addEventListener("change", (e) => { state.prio = e.target.value; saveFilters(); render(); });
$("fBron").addEventListener("change", (e) => { state.bron = e.target.value; saveFilters(); render(); });
$("fHideRead").addEventListener("change", (e) => { state.hideRead = e.target.checked; saveFilters(); render(); });
$("fContact").addEventListener("change", (e) => { state.verbergContact = e.target.checked; saveFilters(); refresh(); });
$("fTest").addEventListener("change", (e) => { state.verbergTest = e.target.checked; saveFilters(); refresh(); });
$("list").addEventListener("click", (e) => {
  if (!e.target.closest("[data-toonbekeken]")) return;
  e.preventDefault(); state.hideRead = false; $("fHideRead").checked = false; saveFilters(); render();
});
$("fRadius").addEventListener("change", (e) => {
  const km = Number(e.target.value);
  if (!km) { state.radiusKm = 0; saveFilters(); render(); return; }
  locate().then((ok) => {
    state.radiusKm = ok ? km : 0;
    if (!ok) { $("fRadius").value = "0"; toast("Je locatie is niet beschikbaar"); }
    saveFilters(); render();
  });
});
$("resetFilters").addEventListener("click", () => {
  state.diensten.clear(); state.plaats = ""; state.prio = ""; state.radiusKm = 0; state.hideRead = false; state.verbergContact = false; state.verbergTest = false;
  syncFilterInputs(); saveFilters(); refresh();
});
let searchTimer;
$("search").addEventListener("input", (e) => {
  clearTimeout(searchTimer);
  searchTimer = setTimeout(() => { state.search = e.target.value.trim(); renderList(); }, 150);
});

function locate() {
  if (state.here) return Promise.resolve(true);
  if (!navigator.geolocation) return Promise.resolve(false);
  return new Promise((resolve) => navigator.geolocation.getCurrentPosition(
    (p) => { state.here = { lat: p.coords.latitude, lon: p.coords.longitude }; resolve(true); },
    () => resolve(false), { enableHighAccuracy: false, timeout: 10_000, maximumAge: 300_000 }));
}
if (state.radiusKm) locate().then((ok) => { if (!ok) state.radiusKm = 0; render(); });

// ------------------------------------------------------------------ today tiles

function renderTiles() {
  const t = todayStats(state.list);
  const tiles = [["all", "Vandaag", t.totaal, "#DC2626", null], ...SELECTABLE.map((d) => [d, d === "traumaheli" ? "Traumaheli" : DIENSTEN[d].label, t.perDienst[d] || 0, DIENSTEN[d].color, icon({ dienst: d })])];
  const box = $("tiles");
  if (!box.children.length) {
    box.innerHTML = tiles.map(([k, label, , c, img]) => `
      <button class="tile" data-k="${k}" style="--c:${c}" aria-pressed="false">
        ${img ? `<img src="${img}" alt="">` : `<svg class="cal" viewBox="0 0 24 24"><rect x="3" y="5" width="18" height="16" rx="3" fill="none" stroke="#DC2626" stroke-width="2"/><path d="M3 10h18M8 3v4m8-4v4" stroke="#DC2626" stroke-width="2" stroke-linecap="round"/></svg>`}
        <b data-n>0</b><small>${label}</small></button>`).join("");
    box.addEventListener("click", (e) => {
      const k = e.target.closest(".tile")?.dataset.k;
      if (!k) return;
      if (k === "all") state.diensten.clear();
      else state.diensten.has(k) ? state.diensten.delete(k) : state.diensten.add(k);
      saveFilters(); render();
    });
  }
  tiles.forEach(([k, , n], i) => {
    const el = box.children[i];
    countUp(el.querySelector("[data-n]"), n, 700);
    const on = k === "all" ? state.diensten.size === 0 : state.diensten.has(k);
    el.classList.toggle("on", on);
    el.setAttribute("aria-pressed", String(on));
  });
}

// ------------------------------------------------------------------ list

function rowHTML(m, isNew) {
  const d = date(m);
  const dist = state.here && m.lat != null && !m.plaatscentrum ? ` · ${distanceKm(state.here, m).toFixed(1).replace(".", ",")} km` : "";
  return `
  <a class="row${isRead(m) ? " read" : ""}${m.guid === state.selected ? " sel" : ""}${isNew ? " is-new" : ""}" href="?melding=${encodeURIComponent(m.guid)}" data-guid="${esc(m.guid)}" style="--tc:${dienstOf(m).text}">
    <img src="${icon(m)}" alt="${esc(dienstOf(m).label)}">
    <div class="body">
      <div class="when">${esc(ago(d))} - ${fmtTime(d)}</div>
      <h3>${esc(m.title)}</h3>
      <div class="where">${PIN}${esc(plaatsText(m))}${dist}</div>
      <div class="pt">${esc(prioText(m))}</div>
    </div>
    <div class="meta">${isGrootIncident(m) ? `<span class="live groot" title="Groot incident">🔥</span>` : ""}${m.views ? `<span>👁 ${m.views}x</span>` : ""}</div>
  </a>`;
}

let firstRender = true;
/** NL-Alert and Burgernet rows: the time of the warning, never "x minutes ago". */
function warnRowHTML(w) {
  const b = BRONNEN[w.bron];
  return `
  <a class="row warn${isBeeindigd(w) ? " ended" : ""}${state.selected === `w:${w.id}` ? " sel" : ""}" href="?waarschuwing=${encodeURIComponent(w.id)}" data-wid="${esc(w.id)}" style="--tc:${b.text}">
    <img src="${wIcon(w)}" alt="${esc(b.label)}">
    <div class="body">
      <div class="when"><b style="color:${b.text}">${esc(wKop(w))}</b> <span class="wstatus">${esc(wStatus(w))}</span> · ${esc(wTijd(w))}</div>
      <h3>${esc(w.titel)}</h3>
      <div class="where">${PIN}${esc(w.plaats || "Gemeente Apeldoorn")}</div>
    </div>
  </a>`;
}

/** Warnings shown in the timeline: NL-Alert and Burgernet of the last 24 hours (or still active). */
function timelineWarnings() {
  if (state.diensten.size || state.prio || state.radiusKm) return [];
  if (state.bron && !["nlalert", "burgernet", "amber", "vermistkind", "vnog"].includes(state.bron)) return [];
  const q = state.search.toLowerCase();
  return state.warnings.filter((w) => w.bron !== "knmi" && (!state.bron || w.bron === state.bron)
    && (isActief(w) || Date.now() - wStart(w).getTime() < WINDOW_MS)
    && (!state.plaats || (w.plaats || "Apeldoorn") === state.plaats)
    && (!q || `${w.titel} ${w.tekst || ""} ${w.plaats || ""}`.toLowerCase().includes(q)));
}

const regels = (t) => String(t || "").split(/\n+/).map((r) => r.trim()).filter(Boolean);

/** Lifted KNMI warning: code green now, or the warning that applies now. */
function opgehevenHTML(w) {
  const ander = state.warnings.find((x) => x.bron === "knmi" && isActief(x) && x.id !== w.id);
  const eerder = w.niveau && w.niveau !== "green"
    ? `<p class="hint">Eerder gold ${esc([(CODES[w.niveau] || CODES.yellow)[0], w.soort].filter(Boolean).join(" · "))}${w.einde ? ` tot ${esc(fmtDateTime(new Date(w.einde)))}` : ""}.</p>` : "";
  return `<section class="card story opgeheven">
    <div class="groen"><span>✓</span><div><b>Code groen</b><small>Deze weerwaarschuwing is opgeheven.</small></div></div>${eerder}
    ${ander ? `<button class="amaps" data-wgoto="${esc(ander.id)}">Nu geldt: ${esc(wKop(ander))}</button>`
      : `<p>Er geldt nu geen weerwaarschuwing van het KNMI voor de gemeente Apeldoorn.</p>`}</section>`;
}

/** KNMI as on knmi.nl: headline and description, then risks and advice, details and the area. */
function knmiHTML(w) {
  const advies = [...regels(w.verwachting), ...regels(w.advies)];
  const vakken = Array.isArray(w.tijdvakken) && w.tijdvakken.length > 1 ? w.tijdvakken : [];
  const verloop = vakken.length ? `<section class="card verloop"><h2>Verloop</h2>${vakken.map((t) => {
    const s = new Date(t.start), e = new Date(t.einde);
    return `<div class="vak${e < new Date() ? " voorbij" : ""}"><i style="background:${(CODES[t.niveau] || CODES.yellow)[1]}"></i><b>${(CODES[t.niveau] || CODES.yellow)[0]}</b><span>${esc(fmtDateTime(s))} – ${esc(fmtTime(e))}</span></div>`;
  }).join("")}</section>` : "";
  return `${verloop}${w.kop || w.omschrijving ? `<section class="card story"><h2>${esc(w.kop || "Bericht")}</h2>${regels(w.omschrijving).map((p) => `<p>${esc(p)}</p>`).join("")}
      ${w.uitgifte ? `<p class="hint">Uitgifte: ${esc(w.uitgifte)}</p>` : ""}</section>` : ""}
    ${advies.length || w.details ? `<section class="card story knmi-advies"><h2>Risico's en advies</h2>
      ${advies.length ? `<div class="code"><img src="${wIcon(w)}" alt="" style="background:${wKleur(w)}"><span><b>${esc(wKop(w))}</b><small>Advies</small></span></div>
      <div class="box"><ul>${advies.map((p) => `<li>${esc(p)}</li>`).join("")}</ul></div>` : ""}
      ${w.details ? `<h3>Meer informatie</h3><p>${regels(w.details).map(esc).join("<br>")}</p>` : ""}
      ${w.plaats ? `<p class="hint">Geldt voor: ${esc(w.plaats)}</p>` : ""}</section>` : ""}`;
}

function renderKnmi() {
  // A missing child first, then a running VNOG incident (it stays here until VNOG closes it), then the weather codes.
  const kind = [...state.warnings.filter((w) => isKind(w) && isActief(w)), ...state.warnings.filter((w) => isVnog(w) && isActief(w))];
  const items = state.warnings.filter((w) => w.bron === "knmi" && isActief(w));
  $("knmiBar").innerHTML = kind.map((w) => `
    <a class="knmi kind-bar" href="?waarschuwing=${encodeURIComponent(w.id)}" data-wid="${esc(w.id)}" style="--c:${wKleur(w)};--on:${wOpKleur(w)}">
      <img src="${wIcon(w)}" alt=""><span><b>${esc(wKop(w))}${w.bron === "vermistkind" && w.plaats ? ` · ${esc(w.plaats)}` : ""}</b><small>${esc(w.titel)}</small><small>${esc((regels(w.tekst)[0] || "").slice(0, 140))}</small></span><i>›</i>
    </a>`).join("") + items.map((w) => `
    <a class="knmi" href="?waarschuwing=${encodeURIComponent(w.id)}" data-wid="${esc(w.id)}" style="--c:${wKleur(w)};--on:${wOpKleur(w)}">
      <img src="${wIcon(w)}" alt=""><span><b>${esc(wKop(w))}</b><small>${esc(w.titel)}${w.einde ? ` · tot ${esc(fmtTime(new Date(w.einde)))}` : ""}</small>${w.kop || w.verwachting ? `<small>${esc(regels(w.kop || w.verwachting)[0])}</small>` : ""}</span><i>›</i>
    </a>`).join("");
}

$("viewSeg").addEventListener("click", async (e) => {
  const v = e.target.closest("[data-view]")?.dataset.view;
  if (!v || v === state.view) return;
  state.view = v;
  $("viewSeg").querySelectorAll("button").forEach((b) => b.classList.toggle("on", b.dataset.view === v));
  if (v === "waarschuwingen" && !state.history) { state.history = []; renderList(); state.history = await fetchWaarschuwingen(30); }
  renderList();
});

/** "Alle waarschuwingen": NL-Alert, Burgernet and KNMI of the last two weeks, per day (like the app). */
function renderHistory() {
  const box = $("list");
  const items = (state.history || []).filter((w) => !state.bron || w.bron === state.bron).sort((a, b) => wStart(b) - wStart(a));
  if (!state.history?.length && state.history !== null) { box.innerHTML = Array.from({ length: 4 }, () => `<div class="skeleton"></div>`).join(""); }
  if (!items.length) { if (state.history?.length) box.innerHTML = `<div class="empty"><b>Geen waarschuwingen</b>In de laatste twee weken waren er geen waarschuwingen voor de gemeente Apeldoorn en Teuge.</div>`; return; }
  let html = `<p class="hint" style="margin:0 2px 8px">NL-Alert, Burgernet en KNMI van de laatste 14 dagen voor de gemeente Apeldoorn en Teuge.</p>`, lastDay = "";
  for (const w of items) {
    const k = dayKey(wStart(w));
    if (k !== lastDay) { html += `<div class="day">${fmtDay(wStart(w))}</div>`; lastDay = k; }
    html += warnRowHTML(w);
  }
  box.innerHTML = html;
}

function renderList(newGuids = new Set()) {
  renderKnmi();
  document.querySelector(".toolbar").hidden = state.view !== "meldingen";
  $("tiles").hidden = state.view !== "meldingen";
  if (state.view === "waarschuwingen") { renderHistory(); return; }
  const onlyWarnings = Boolean(state.bron);
  const items = [...(onlyWarnings ? [] : state.list.filter((m) => matches(m)).map((m) => ({ m, t: date(m) }))),
    ...timelineWarnings().map((w) => ({ w, t: wStart(w) }))].sort((a, b) => b.t - a.t);
  const box = $("list");
  if (!state.list.length && firstRender) {
    box.innerHTML = Array.from({ length: 6 }, () => `<div class="skeleton"></div>`).join("");
    return;
  }
  // Viewed alerts hidden: "you are all caught up".
  const verborgen = state.hideRead ? state.list.filter((m) => isRead(m) && m.guid !== state.selected).length : 0;
  const bij = verborgen ? `<div class="bij"><span>✓</span><div><b>Je bent helemaal bij</b><small>${verborgen} bekeken ${verborgen === 1 ? "melding" : "meldingen"} verborgen</small></div><button data-toonbekeken>Toon</button></div>` : "";
  if (!items.length && verborgen && !state.search) {
    box.innerHTML = `<div class="empty"><b>Je bent helemaal bij</b>Je hebt alle ${verborgen} meldingen al bekeken. Nieuwe meldingen verschijnen hier vanzelf.<br><button class="linkbtn" data-toonbekeken>Toon bekeken meldingen</button></div>`;
    return;
  }
  if (!items.length) {
    box.innerHTML = `<div class="empty"><b>${onlyWarnings ? `Geen ${esc(BRONNEN[state.bron].label)}` : "Geen meldingen"}</b>${state.search || state.diensten.size || state.plaats || state.prio || state.radiusKm || onlyWarnings ? "Er is niets dat past bij je filters in de laatste 24 uur." : "In de laatste 24 uur zijn er geen meldingen."}</div>`;
    return;
  }
  let html = "", lastDay = "";
  for (const it of items) {
    const k = dayKey(it.t);
    if (k !== lastDay) { html += `<div class="day">${fmtDay(it.t)}</div>`; lastDay = k; }
    html += it.m ? rowHTML(it.m, newGuids.has(it.m.guid)) : warnRowHTML(it.w);
  }
  box.innerHTML = html + bij;
  firstRender = false;
}

$("list").addEventListener("click", (e) => {
  const row = e.target.closest(".row");
  if (!row || e.metaKey || e.ctrlKey) return;
  e.preventDefault();
  if (row.dataset.wid) selectWarning(row.dataset.wid); else select(row.dataset.guid);
});
$("knmiBar").addEventListener("click", (e) => {
  const a = e.target.closest("[data-wid]");
  if (!a || e.metaKey || e.ctrlKey) return;
  e.preventDefault();
  selectWarning(a.dataset.wid);
});

// ------------------------------------------------------------------ detail

let detailMap = null;
/** Burgernet, AMBER Alert and Vermist Kind Alert: start message, updates and closing message as a timeline, newest on top. */
function tijdlijnHTML(w) {
  const lijst = w.berichten?.length ? w.berichten : [
    { soort: "start", label: "Startbericht", plaats: w.plaats, at: w.start, tekst: w.startbericht || w.tekst },
    ...(w.afloop ? [{ soort: "afloop", label: "Afloopbericht", plaats: w.plaats, at: w.einde, tekst: w.afloop }] : []),
  ];
  const kop = isVnog(w) ? { start: "Eerste bericht", update: "Update", afloop: "Afgesloten" } : { start: "Startbericht", update: "Update", afloop: "Afloopbericht" };
  const items = [...lijst].reverse().map((b) => {
    const d = b.at ? new Date(b.at) : null;
    // Like burgernet.nl: place, date (09/11/2026) and time.
    const dag = d ? d.toLocaleDateString("nl-NL", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "Europe/Amsterdam" }).replace(/-/g, "/") : null;
    const meta = [b.plaats, dag, d ? fmtTime(d) : null].filter(Boolean).map(esc).join(" · ");
    return `<li class="tl-${esc(b.soort)}"><span class="tl-dot"></span><div><h3>${esc(kop[b.soort] || b.label || "Bericht")}</h3>
      ${meta ? `<small>${meta}</small>` : ""}${String(b.tekst || "").split(/\n+/).map((p) => `<p>${esc(p)}</p>`).join("")}</div></li>`;
  }).join("");
  const titel = isKind(w)
    ? `${w.bron === "amber" ? `<img class="tl-logo" src="${asset("assets/img/logo_amber.png")}" alt="AMBER Alert">` : `<span class="tl-vk">Vermist Kind Alert</span>`}Berichten van de politie`
    : isVnog(w) ? `<img class="tl-logo" src="${asset("assets/img/logo_vnog.png")}" alt="VNOG">Berichten van VNOG` : "Berichten van Burgernet";
  return `<section class="card story tijdlijn tijdlijn-${esc(w.bron)}"><h2>${titel}</h2><ol>${items}</ol>
    ${isKind(w) ? `<p class="hint">Bron: Politie, via Burgernet.</p>` : isVnog(w) ? `<p class="hint">Bron: Veiligheidsregio Noord- en Oost-Gelderland (vnog.nl). A-Alerts is geen onderdeel van VNOG.</p>` : ""}</section>`;
}

/** AMBER Alert / Vermist Kind Alert: photo of the child (only while it runs) and what to do. */
function kindHTML(w) {
  if (!isKind(w)) return "";
  const actief = isActief(w);
  const tip = w.bron === "amber" ? "Zie je dit kind? Bel direct 112." : "Heb je een tip? Bel 0800-6070. Bij direct gevaar: 112.";
  return `<section class="card kind-card kind-${esc(w.bron)}">
    ${actief && w.foto ? `<img class="kind-foto" src="${esc(w.foto)}" alt="Foto van het vermiste kind" loading="lazy" referrerpolicy="no-referrer">` : ""}
    <div><b>${actief ? esc(tip) : "Deze oproep is beëindigd."}</b>
      ${actief ? `<a class="kind-bel" href="tel:${w.bron === "amber" ? "112" : "08006070"}">${w.bron === "amber" ? "Bel 112" : "Bel 0800-6070"}</a>` : ""}</div>
  </section>`;
}

/** "Route naar incident": the same choices as in the apps — Google Maps, Apple Kaarten or copy the address. */
function routePopup(m) {
  document.querySelector(".route-pop")?.remove();
  const adres = m.plaatscentrum ? (capPlaats(m.stad) || "Apeldoorn") : hasStreet(m) ? plaatsText(m) : plaatsText(m);
  const r = routeLinks(m, adres);
  const el = document.createElement("div");
  el.className = "route-pop";
  el.innerHTML = `<div class="route-sheet" role="dialog" aria-modal="true" aria-labelledby="routeTitel">
    <button class="route-x" type="button" aria-label="Sluiten">×</button>
    <h2 id="routeTitel">Route naar incident</h2>
    <p class="route-adres">${esc(adres)}</p>
    ${m.plaatscentrum ? `<p class="hint">Exacte incidentlocatie onbekend. De route gaat naar het woonplaatscentrum, niet naar het incident.</p>` : hasStreet(m) ? "" : `<p class="hint">De meldkamer gaf geen straat door: de route gaat naar het midden van de plaats.</p>`}
    <a class="route-opt" href="${r.google}" target="_blank" rel="noopener"><img src="${asset("assets/img/route_googlemaps.png")}" alt=""><span><b>Google Maps</b><small>Route met de auto in Google Maps</small></span><i>›</i></a>
    <a class="route-opt" href="${r.apple}" target="_blank" rel="noopener"><img src="${asset("assets/img/route_applemaps.png")}" alt=""><span><b>Apple Kaarten</b><small>Route met de auto in Kaarten</small></span><i>›</i></a>
    <button class="route-opt" type="button" data-kopieer><span class="route-copy">⧉</span><span><b>Kopieer adres</b><small>Om zelf in een andere app te plakken</small></span></button>
  </div>`;
  const sluit = () => { el.remove(); document.removeEventListener("keydown", esc_); };
  const esc_ = (e) => { if (e.key === "Escape") sluit(); };
  el.addEventListener("click", (e) => { if (e.target === el || e.target.closest(".route-x") || e.target.closest("a.route-opt")) sluit(); });
  el.querySelector("[data-kopieer]").addEventListener("click", async (e) => {
    try { await navigator.clipboard.writeText(adres); e.currentTarget.querySelector("b").textContent = "Gekopieerd"; toast("Adres gekopieerd"); } catch {}
  });
  document.addEventListener("keydown", esc_);
  document.body.append(el);
  el.querySelector(".route-x").focus();
}

const ICO = {
  pin: `<svg viewBox="0 0 24 24"><path d="M12 22s7-6.2 7-12a7 7 0 1 0-14 0c0 5.8 7 12 7 12z" fill="#fff"/></svg>`,
  warn: `<svg viewBox="0 0 24 24"><path d="M12 3 2 21h20L12 3z" fill="#fff"/><path d="M12 10v5" stroke="#DC2626" stroke-width="2" stroke-linecap="round"/><circle cx="12" cy="18" r="1" fill="#DC2626"/></svg>`,
  clock: `<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="9" fill="none" stroke="#fff" stroke-width="2.4"/><path d="M12 7v5l3 2" stroke="#fff" stroke-width="2.4" stroke-linecap="round"/></svg>`,
  share: `<svg viewBox="0 0 24 24"><path d="M12 3v12M7 8l5-5 5 5M5 13v6a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  arrow: `<svg viewBox="0 0 24 24"><path d="M12 3l6 16-6-4-6 4 6-16z" fill="#fff"/></svg>`,
  maps: `<svg viewBox="0 0 24 24"><path d="M3 11 21 3l-8 18-2-8-8-2z" fill="#fff"/></svg>`,
};

/** Keeps the description and canonical URL in step with the open alert (for search engines that render JS). */
function setMeta(description, query) {
  document.querySelector('meta[name="description"]')?.setAttribute("content", description);
  document.querySelector('link[rel="canonical"]')?.setAttribute("href", `https://a-alerts.nl/pager/${query}`);
}

async function select(guid, { push = true } = {}) {
  if (!guid) { closeDetail(push); return; }
  let m = state.list.find((x) => x.guid === guid) || await fetchMelding(guid);
  if (!m) { toast("Deze melding is niet meer beschikbaar"); closeDetail(push); return; }
  state.selected = guid;
  markRead(m);
  addView(guid);
  shell.classList.add("has-detail");
  if (push) history.pushState({ guid }, "", `?melding=${encodeURIComponent(guid)}${location.hash}`);
  document.title = `${m.title} – A-Alerts`;
  setMeta(`${m.title} · ${plaatsText(m)} · ${prioText(m)}`, `?melding=${encodeURIComponent(guid)}`);
  renderDetail(m);
  renderList();
}

function closeDetail(push = true) {
  state.selected = null;
  shell.classList.remove("has-detail");
  $("detail").innerHTML = "";
  if (detailMap) { try { detailMap.destroy(); } catch {} detailMap = null; }
  document.title = "Live P2000-meldingen Apeldoorn en kaart | A-Alerts";
  setMeta("Alle P2000-meldingen van de laatste 24 uur in gemeente Apeldoorn, live en op de kaart.", "");
  if (push) history.pushState({}, "", location.pathname + location.hash);
  renderList();
}

/** A hectometre post in the title ("A50 Re 211,2") → the road, the side and the number on the sign. */
const HM_RE = /(?<![\p{L}\d])([AN])\s?(\d{1,3})\s+(?:(Re|Li|R|L)\s+)?(\d{1,3})[,.](\d)(?!\d)/iu;
function hmPaal(titel) {
  const m = String(titel || "").match(HM_RE);
  if (!m) return null;
  const z = (m[3] || "").toLowerCase();
  const zijde = z.startsWith("r") ? "Re" : z.startsWith("l") ? "Li" : "";
  const weg = `${m[1].toUpperCase()}${m[2]}`, km = `${Number(m[4])},${m[5]}`;
  return { weg, zijde, km, soort: weg[0], tekst: [weg, zijde, km].filter(Boolean).join(" ") };
}
const hmBord = (p) => `<span class="hm" role="img" aria-label="Hectometerpaal ${esc(p.tekst)}"><span class="hm-r"><span class="hm-s ${p.soort}">${esc(p.weg)}</span>${p.zijde ? `<span class="hm-z">${p.zijde}</span>` : ""}</span><span class="hm-km">${esc(p.km)}</span></span>`;

function renderDetail(m) {
  const d = date(m), dienst = dienstOf(m), units = m.eenheden || [], cars = m.voertuigen || [];
  const t = todayStats(state.list), y = yesterdayStats(state.list);
  const stad = capPlaats(m.stad) || "Apeldoorn";
  const paal = hmPaal(m.title);
  $("detail").innerHTML = `
  <article class="detail">
    <button class="d-back" data-close>‹ Pager</button>
    <button class="d-close" data-close aria-label="Sluiten">✕</button>
    <div class="d-map" id="dMap">
      ${m.lat != null ? `<img class="static-pin static-rond" src="${rondSrc(m)}" alt="">` : ""}
      <div class="lookaround" id="lookAround" title="Look Around"></div>
    </div>
    ${!hasStreet(m) ? `<div class="notice"><b>Let op:</b> De meldkamer heeft geen straatnaam doorgegeven, hierdoor kunnen we geen exacte locatie tonen.</div>` : m.plaatscentrum ? `<div class="notice"><b>Exacte incidentlocatie onbekend.</b> De marker staat op het woonplaatscentrum van ${esc(stad)}, niet op de plaats van het incident.</div>` : ""}
    ${isGrootIncident(m) ? `<div class="groot-badge">🔥 <b>Groot incident</b>${Number(m.grip) > 0 ? `<span>GRIP ${esc(m.grip)}</span>` : ""}</div>` : ""}
    <div class="incident"><span>Incident ${esc((m.guid || "").slice(-7).replace(/-/g, ""))}</span><span>${m.views ? `👁 ${m.views}x` : ""}</span></div>
    <section class="card">
      <div class="head">
        <img src="${icon(m)}" alt="${esc(dienst.label)}">
        <h1>${esc(m.title)}</h1>
        <button class="share" id="shareBtn" aria-label="Delen">${ICO.share}</button>
      </div>
      ${uitlegLinkHTML()}
      <div class="info"><span class="ico" style="background:#3b82f6">${ICO.pin}</span><div><b>${esc(paal ? paal.tekst : hasStreet(m) ? m.locatie : stad)}</b><small>${m.plaatscentrum ? "Marker: woonplaatscentrum · incidentlocatie onbekend" : paal || hasStreet(m) ? esc(stad) : "Specifieke locatie niet bekend"}</small></div>${paal ? hmBord(paal) : ""}</div>
      <div class="info"><span class="ico" style="background:${isUrgent(m) ? "#DC2626" : "#f59e0b"}">${ICO.warn}</span><div><b>${esc(m.categorie || dienst.label)}</b><small>${m.prioriteit ? `Prioriteit ${esc(m.prioriteit)}` : "Prioriteit onbekend"}</small></div></div>
      <div class="info"><span class="ico" style="background:#ec4899">${ICO.clock}</span><div><b>${esc(fmtDateTime(d))}</b><small>${esc(ago(d))}</small></div></div>
      <div class="info" id="pandRij" hidden><span class="ico" style="background:#64748B">${ICO.pin}</span><div><b id="pandTekst"></b><small>Gebouw volgens de BAG (Kadaster)</small></div></div>
      ${m.lat != null || hasStreet(m) ? `<button class="amaps" id="routeBtn" type="button">${ICO.maps} ${m.plaatscentrum ? "Route naar woonplaatscentrum" : "Route naar incident"}</button>` : ""}
    </section>
    <section class="card" id="heliCard" hidden></section>
    <section class="card" id="kazernesCard" hidden></section>
    ${state.warnings.filter((w) => isVnog(w) && w.incident && (w.incident === m.incident || w.incident === m.guid)).map((w) => `<section class="card"><h2>Bericht van VNOG over dit incident</h2>
      <a class="vnog-link" href="?waarschuwing=${encodeURIComponent(w.id)}" style="display:flex;gap:12px;align-items:center;text-decoration:none;color:inherit">
        <img src="${asset("assets/img/icon_vnog.png")}" alt="" width="36" height="36"><span style="flex:1"><b style="display:block">${esc(w.titel)}</b><small>${esc(wKop(w))} · ${esc(wStatus(w))}</small></span><i>›</i></a>
      <p class="hint">VNOG noemt de straat van dit incident. Daarom is het bericht eraan gekoppeld.</p></section>`).join("")}
    <div id="verbandBlok">${verloopHTML(m)}
    ${inzetHTML(m)}</div>
    <section class="card story"><h2>Beschrijving</h2>${story(m, t, y).map((p) => `<p>${esc(p)}</p>`).join("")}</section>
    <section class="card"><h2>METEO-gegevens</h2><div class="meteo" id="meteo"><div class="skeleton" style="height:180px"></div></div></section>
    ${units.length ? `<section class="card"><h2>Capcodes (${units.length})</h2><div class="units">${units.map((u) => `
      <div class="unit"><div><b>${esc(u.naam || u.code)}</b><small>${esc([u.type, u.regio].filter(Boolean).join(" / "))}</small><code>${esc(u.code || "")}</code></div>${u.code ? `<button class="ster${volgCaps()[capKey(u.code)] ? " on" : ""}" data-volg="${esc(capKey(u.code))}" data-naam="${esc(u.naam || u.code)}" aria-label="${volgCaps()[capKey(u.code)] ? "Niet meer volgen" : "Volg deze capcode"}">★</button>` : ""}</div>`).join("")}</div>
      <p class="hint">Tik op de ster om een eenheid te volgen: je ziet die meldingen dan ook buiten je filters.</p></section>` : ""}
    ${cars.length ? `<section class="card"><h2>Voertuigen (${cars.length})</h2><div class="units">${cars.map((v) => `
      <div class="unit"><b>${esc(v.label || "Voertuig")}</b><code>${esc([v.nra, v.nrb].filter(Boolean).join(" · "))}</code></div>`).join("")}</div></section>` : ""}
    <section class="card"><h2>Meldinggegevens</h2><dl class="kv">
      <dt>Prioriteit</dt><dd>${esc(m.prioriteit || "Onbekend")}</dd>
      <dt>Discipline</dt><dd>${esc(dienst.label)}</dd>
      ${m.categorie ? `<dt>Categorie</dt><dd>${esc(m.categorie)}</dd>` : ""}
      <dt>Plaats</dt><dd>${esc(stad)}</dd>
      <dt>Regio</dt><dd>${esc(m.regio || "Noord- en Oost-Gelderland")}</dd>
      ${m.capcode ? `<dt>Capcode</dt><dd>${esc(m.capcode)}</dd>` : ""}
      ${m.grip ? `<dt>GRIP</dt><dd>${esc(m.grip)}</dd>` : ""}
      <dt>Volledige melding</dt><dd>${esc(m.full_melding || m.title)}</dd>
    </dl></section>
    <p class="source">Bron: <a href="https://p2000.page" target="_blank" rel="noopener">p2000.page</a></p>
    <section class="card feedback">
      <button class="link-btn" id="fbOpen">Klopt deze melding niet?</button>
      <form id="fbForm" hidden>
        <label>Wat klopt er niet?
          <select name="reden">
            <option value="locatie">De plek klopt niet</option><option value="dienst">Verkeerde hulpdienst</option>
            <option value="prioriteit">Verkeerde prioriteit</option><option value="dubbel">Dubbele melding</option>
            <option value="test">Test- of proefalarm</option><option value="anders">Iets anders</option>
          </select></label>
        <label>Toelichting (niet verplicht)<textarea name="toelichting" maxlength="500" rows="3"></textarea></label>
        <button type="submit" class="btn">Verstuur</button>
        <p class="hint" id="fbStatus">Je melding gaat anoniem naar de beheerder van A-Alerts. Een foute plek of tekst komt meestal uit de meldkamer zelf.</p>
      </form>
    </section>
  </article>`;
  $("detailPane").scrollTop = 0;
  if (innerWidth <= 900) document.querySelector(".detail-pane").scrollTop = 0;

  $("detail").querySelectorAll("[data-close]").forEach((b) => b.addEventListener("click", () => closeDetail()));
  $("fbOpen").addEventListener("click", () => { $("fbForm").hidden = !$("fbForm").hidden; });
  // "Klopt de uitleg niet?" in the explanation panel: the same report form, with "Iets anders" and the subject filled in.
  const fbUitleg = () => {
    const f = $("fbForm");
    if (!f) return;
    f.hidden = false;
    f.reden.value = "anders";
    if (!f.toelichting.value) f.toelichting.value = "Uitleg klopt niet: ";
    f.scrollIntoView({ behavior: "smooth", block: "center" });
    f.toelichting.focus();
  };
  $("detail").querySelector("[data-uitleg]")?.addEventListener("click", () => openUitleg(m, { onFeedback: fbUitleg }));
  // From the meldkamer: ?feedback=uitleg opens the form right away (once).
  const zoek = new URLSearchParams(location.search);
  if (zoek.get("feedback") === "uitleg") { zoek.delete("feedback"); history.replaceState(history.state, "", `?${zoek}${location.hash}`); setTimeout(fbUitleg, 300); }
  $("fbForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    const f = new FormData(e.target);
    const knop = e.target.querySelector("button"); knop.disabled = true;
    const fout = await meldingFeedback(m.guid, { reden: f.get("reden"), toelichting: f.get("toelichting") || "" });
    $("fbStatus").textContent = fout ? `Versturen mislukt: ${fout}` : "Bedankt! We kijken ernaar.";
    if (fout) knop.disabled = false; else e.target.querySelectorAll("select,textarea,button").forEach((x) => { x.disabled = true; });
  });
  $("detail").querySelectorAll("[data-volg]").forEach((b) => b.addEventListener("click", () => {
    const v = volgCaps(), k = b.dataset.volg;
    if (v[k]) delete v[k]; else v[k] = b.dataset.naam;
    prefs.set("p2000.volgCapcodes", v);
    b.classList.toggle("on", Boolean(v[k]));
    b.setAttribute("aria-label", v[k] ? "Niet meer volgen" : "Volg deze capcode");
    toast(v[k] ? `Je volgt ${b.dataset.naam}` : "Niet meer gevolgd");
    renderList();
  }));
  $("routeBtn")?.addEventListener("click", () => routePopup(m));
  $("shareBtn").addEventListener("click", async () => {
    const url = mShareUrl(m);
    try {
      // Same as the apps: the full alert, place · day and time, and the link (the preview shows the image of the alert).
      const wanneer = new Date(m.datum_tijd).toLocaleString("nl-NL", { weekday: "long", day: "numeric", month: "long", hour: "2-digit", minute: "2-digit", timeZone: "Europe/Amsterdam" }).replace(" om ", " om ").replace(/,? (\d{2}:\d{2})$/, " om $1");
      const text = `${m.full_melding || m.title}\n${plaatsText(m)} · ${wanneer}`;
      if (navigator.share) await navigator.share({ title: m.title, text, url });
      else { await navigator.clipboard.writeText(`${text}\n${url}`); toast("Melding gekopieerd"); }
    } catch {}
  });

  const mapReady = drawDetailMap(m);
  loadMeteo(m);
  loadKazernes(m, mapReady);
  if (heliRelevant(m)) loadHeli(m, mapReady);
  loadPand(m);
  loadVerloop(m);
  bindVerband();
}

/** Links inside the detail: to another alert, and from a Lifeliner or Zulu to the map. */
function bindVerband(root = $("detail")) {
  root.querySelectorAll("[data-goto]").forEach((b) => b.addEventListener("click", (e) => { e.preventDefault(); select(b.dataset.goto); }));
  // A Lifeliner or Zulu in "Eenheden bij deze inzet": to the map, following that helicopter.
  root.querySelectorAll("[data-volg-heli]").forEach((b) => b.addEventListener("click", () => { state.volgHeli = b.dataset.volgHeli; if (innerWidth <= 900) closeDetail(); setTab("kaart"); }));
}

/** Every unit alarmed for this incident with the time of its alarm (only when more than one alert belongs to it). */
/** The size of the incident as an alert gives it: [1 klein … 4 zeer groot, GRIP above that, name], or null. */
function niveau(x) {
  const g = Number(String(x.grip || "").replace(/\D/g, ""));
  if (g > 0) return [10 + g, `GRIP ${g}`];
  const o = String(x.opschaling || "").toLowerCase(), brand = x.dienst === "brandweer";
  if (o.includes("zeer groot")) return [4, brand ? "Zeer grote brand" : "Zeer groot"];
  if (o.includes("groot")) return [3, brand ? "Grote brand" : "Groot"];
  if (o.includes("middel")) return [2, brand ? "Middelbrand" : "Middel"];
  if (o.includes("klein")) return [1, brand ? "Kleine brand" : "Klein"];
  return null;
}

/** The list plus alerts of this incident that the server knows but the list does not hold (any more). */
const metExtra = () => (state.extra.size ? [...state.list, ...[...state.extra.values()].filter((x) => !state.list.some((l) => l.guid === x.guid))] : state.list);

/** Asks the server for every alert of this incident; alerts that are not in the list are added to the timeline. */
async function loadVerloop(m) {
  if (!m.incident) return;
  const alle = await fetchVerloop(m.guid);
  let nieuw = false;
  for (const x of alle) if (!state.list.some((l) => l.guid === x.guid) && !state.extra.has(x.guid)) { state.extra.set(x.guid, x); nieuw = true; }
  if (!nieuw || state.selected !== m.guid || !$("verbandBlok")) return;
  $("verbandBlok").innerHTML = `${verloopHTML(m)}${inzetHTML(m)}`;
  bindVerband($("verbandBlok"));
}

function inzetHTML(m) {
  const { eenheden, meldingen } = inzetEenheden(m, metExtra());
  if (meldingen < 2 || eenheden.length < 2) return "";
  return `<section class="card"><h2>Eenheden bij deze inzet (${eenheden.length})</h2><p class="hint">Alle eenheden uit de ${meldingen} meldingen die bij deze inzet horen, met de tijd van alarmering.</p>
    <ol class="inzet">${eenheden.map((u) => u.heli
      ? `<li style="--c:${u.heli.soort === "trauma" ? "#9333EA" : "#15428B"}"><time>${fmtTime(u.tijd)}</time><i></i><button class="inzet-heli" data-volg-heli="${esc(u.heli.id)}" title="Toon ${esc(u.heli.naam)} op de kaart"><img src="${heliImg({ id: u.heli.id, soort: u.heli.soort })}" alt=""><span><b>${esc(u.heli.naam)}</b><small>${u.heli.soort === "trauma" ? "Traumahelikopter" : "Politiehelikopter"} · toon op de kaart</small></span><em aria-hidden="true">›</em></button></li>`
      : `<li style="--c:${dienstOf(u.melding).color}"><time>${fmtTime(u.tijd)}</time><i></i><span><b>${esc(u.naam)}</b>${u.type ? `<small>${esc(u.type)}</small>` : ""}</span></li>`).join("")}</ol></section>`;
}
/** Year built and use of the building, at a fire alert with a house number. */
async function loadPand(m) {
  if (m.dienst !== "brandweer" || !hasStreet(m) || !/\d/.test(m.locatie || "")) return;
  const p = await fetchPand(m.guid);
  if (!p || state.selected !== m.guid || !$("pandRij")) return;
  $("pandTekst").textContent = pandTekst(p);
  $("pandRij").hidden = false;
}

/** Alerts that may belong to the same incident, as a timeline. Always a possible link, never a fact. */
function verloopHTML(m) {
  const links = verband(m, metExtra(), 8);
  if (!links.length) return "";
  const zeker = links.every((l) => l.zeker);
  const lijst = [m, ...links.map((l) => l.melding)].sort((a, b) => date(a) - date(b));
  const t0 = date(lijst[0]);
  let hoogste = 0;
  return `<section class="card"><h2>Verloop (${lijst.length} meldingen)</h2><p class="hint">${zeker ? "Meldingen van dezelfde inzet." : "Meldingen van dezelfde inzet, en meldingen die er mogelijk bij horen (geen zekerheid)."}</p>
    <ol class="verloop">${lijst.map((x) => {
      const plus = Math.round((date(x) - t0) / 60_000);
      const reden = links.find((l) => l.melding.guid === x.guid)?.redenen.join(" · ") || "";
      const zelf = x.guid === m.guid;
      // "↑ Opgeschaald naar Middelbrand": this alert is a step up from the ones before it.
      const nv = niveau(x), op = nv && nv[0] > hoogste && x !== lijst[0] ? `<li class="opschaling">↑ Opgeschaald naar ${esc(nv[1])}</li>` : "";
      hoogste = Math.max(hoogste, nv ? nv[0] : 0);
      return `${op}<li class="${zelf ? "zelf" : ""}" style="--c:${dienstOf(x).color}"><time>${fmtTime(date(x))}${plus ? `<small>+${plus} min</small>` : ""}</time>
        <a href="?melding=${encodeURIComponent(x.guid)}" ${zelf ? "" : `data-goto="${esc(x.guid)}"`}><img src="${icon(x)}" alt=""><span><b>${esc(x.title)}</b>${zelf ? `<em>Deze melding</em>` : reden ? `<small>${esc(reden)}</small>` : ""}</span></a></li>`;
    }).reverse().join("")}</ol></section>`; // worked out from old to new, shown with the newest on top
}

/** The Lifeliner (or Zulu) named in the alert: live on the detail map, every 10 seconds, with "Volg op de kaart". */
async function loadHeli(m, mapReady) {
  await mapReady;
  let items = [];
  const draw = async () => {
    if (state.selected !== m.guid) return false;
    const helis = await fetchHelikopters();
    if (state.selected !== m.guid) return false;
    const h = heliVoor(m, helis);
    const box = $("heliCard");
    if (!box) return false;
    box.hidden = false;
    const naam = h?.naam || (heliGenoemd(m) ? heliNaam(heliGenoemd(m)) : "Traumahelikopter");
    // Probably cancelled on its way here, or did not take off (worked out from the flight).
    const iz = inzetVoor(m.guid), izT = iz ? inzetTekst(iz) : null;
    const izHTML = izT ? `<div class="inzet-status ${iz.status}"><b>${esc(izT[0])}</b><small>${esc(izT[1])}</small></div>` : "";
    if (!h) {
      box.innerHTML = `<h2>${esc(naam)}</h2>${izHTML}<p class="hint">${esc(naam)} is nu niet live te zien. Laag vliegend of aan de grond ontbreekt de positie soms.</p>`;
    } else {
      const km = m.lat != null ? distanceKm(h, m) : null;
      const v = h.snelheid_kt != null ? h.snelheid_kt * 1.852 : null;
      const eta = km != null && v > 40 && !h.op_grond ? Math.round((km / v) * 60) : null;
      box.innerHTML = `<h2>${esc(h.naam)} <span class="live-tag">LIVE</span></h2>${izHTML}
        <div class="kz heli-live"><img src="${heliImg(h)}" alt="" style="width:84px;height:auto;${vliegtWest(h) ? "transform:scaleX(-1)" : ""}">
        <div><b>${esc(heliInfo(h))}</b>${km != null ? `<small>${km.toFixed(1).replace(".", ",")} km van de melding${eta ? ` · ± ${eta} min` : ""}</small>` : ""}${h.voorspelling ? `<small>${esc(voorspellingTekst(h.voorspelling))}</small>` : ""}</div></div>
        <button class="btn btn-red" id="volgHeli" style="width:100%;margin-top:10px">Volg ${esc(h.naam)} op de kaart</button>
        <p class="hint">Positie via open ADS-B (adsb.lol ODbL, adsb.fi, OpenSky), kan enkele seconden achterlopen.</p>`;
      $("volgHeli").onclick = () => { state.volgHeli = h.id; if (innerWidth <= 900) closeDetail(); setTab("kaart"); };
    }
    const mk = detailMap && window.mapkit;
    if (mk) {
      if (items.length) { try { detailMap.removeItems(items); } catch {} }
      items = [];
      if (h && m.lat != null) {
        const vlucht = spoorOverlay(mk, await fetchSpoor(h.id, "vlucht"), h);
        if (state.selected !== m.guid) return false;
        if (vlucht) { detailMap.addOverlay(vlucht); items.push(vlucht); }
        const a = heliAnnotation(mk, { ...h, ...geschat(h) });
        const line = new mk.PolylineOverlay([new mk.Coordinate(h.lat, h.lon), new mk.Coordinate(m.lat, m.lon)],
          { style: new mk.Style({ strokeColor: "#9333EA", lineWidth: 3, lineDash: [4, 7], lineCap: "round" }) });
        detailMap.addAnnotation(a); detailMap.addOverlay(line);
        items.push(a, line);
        if (!draw.done) { draw.done = true; try { detailMap.showItems([...detailMap.annotations, ...detailMap.overlays], { animate: true, padding: new mk.Padding(60, 40, 40, 40) }); } catch {} }
      }
    }
    return true;
  };
  while (await draw()) await new Promise((r) => setTimeout(r, 10_000));
}

/** Alarmed stations with an estimated arrival time (no vehicle positions). */
let voertuigTimer = null;

async function loadKazernes(m, mapReady) {
  const routes = await kazerneRoutes(m);
  await mapReady;
  const box = $("kazernesCard");
  if (!box || state.selected !== m.guid || !routes.length) return;
  box.hidden = false;
  const fase = (r) => {
    const [f, s] = routeFase(r);
    const min = s == null ? 0 : Math.max(1, Math.ceil(s / 60));
    return f === "uitrukken" ? ["uitrukken", `Uitrukken · vertrek over ${min} min`] : f === "onderweg" ? ["onderweg", `Onderweg · nog ${min} min · ± ${fmtTime(r.aankomst)}`]
      : f === "terplaatse" ? ["ter", "Ter plaatse"] : ["geweest", "Ter plaatse geweest"];
  };
  const regels = () => routes.map((r) => {
    const [cls, tekst] = fase(r);
    return `<div class="kz"><img src="${asset(`assets/img/icon_${r.kazerne.soort}.png`)}" alt=""><div><b>${esc(r.kazerne.naam)}</b><small>${r.km < 1 ? `${Math.round(r.km * 100) * 10} m` : `${r.km.toFixed(1).replace(".", ",")} km`} · ± ${Math.max(1, Math.round(r.rij))} min rijden</small></div>
      <span class="${cls}">${esc(tekst)}</span></div>`;
  }).join("");
  box.innerHTML = `<h2>${routes[0].genoemd ? "Gealarmeerde kazernes" : "Dichtstbijzijnde kazerne"}</h2><div id="kzRegels">${regels()}</div>
    <p class="hint">Schatting op basis van het alarmeringstijdstip, de gebruikelijke uitruktijd en de rijtijd volgens Apple Kaarten, bij spoed (A1, P1) een kwart korter. A-Alerts ontvangt geen positie van de voertuigen: het voertuigje op de kaart staat waar een eenheid volgens die schatting ongeveer zou rijden.</p>`;
  const mk = detailMap && window.mapkit;
  clearInterval(voertuigTimer);
  if (mk && state.selected === m.guid) {
    const kleur = dienstOf(m).color;
    const style = new mk.Style({ strokeColor: kleur, lineWidth: 2.5, lineDash: [7, 6], lineCap: "round" });
    for (const r of routes) {
      detailMap.addAnnotation(kazerneAnnotation(mk, r.kazerne, kleur));
      const lijn = r.route.length > 1 ? r.route : [[r.kazerne.lat, r.kazerne.lon], [m.lat, m.lon]];
      detailMap.addOverlay(new mk.PolylineOverlay(lijn.map(([la, lo]) => new mk.Coordinate(la, lo)), { style }));
    }
    try { detailMap.showItems([...detailMap.annotations, ...detailMap.overlays], { animate: true, padding: new mk.Padding(60, 40, 40, 40) }); } catch {}
    // Estimated vehicles on their way, moved every 5 seconds (an estimate from the times, not a real position).
    const voertuigen = new Map();
    const tik = () => {
      if (state.selected !== m.guid || !detailMap) { clearInterval(voertuigTimer); return; }
      for (const r of routes) {
        const p = geschattePositie(r);
        let a = voertuigen.get(r.kazerne.id);
        if (!p) { if (a) { try { detailMap.removeAnnotation(a); } catch {} voertuigen.delete(r.kazerne.id); } continue; }
        if (!a) {
          a = new mk.Annotation(new mk.Coordinate(p[0], p[1]), () => {
            const el = document.createElement("div");
            el.className = "voertuig"; el.style.setProperty("--c", kleur); el.title = `${r.kazerne.naam} (schatting)`;
            el.innerHTML = `<img src="${asset(`assets/img/icon_${r.kazerne.soort}.png`)}" alt="">`;
            return el;
          }, { calloutEnabled: false, title: `${r.kazerne.naam} (schatting)` });
          detailMap.addAnnotation(a); voertuigen.set(r.kazerne.id, a);
        } else a.coordinate = new mk.Coordinate(p[0], p[1]);
      }
      const box2 = $("kzRegels"); if (box2) box2.innerHTML = regels();
    };
    tik();
    if (routes.some((r) => r.aankomst > Date.now())) voertuigTimer = setInterval(tik, 5_000);
  }
}

// ------------------------------------------------------------------ warning detail

async function selectWarning(id, { push = true } = {}) {
  let w = state.warnings.find((x) => x.id === id);
  let near = [];
  try {
    const r = await fetch(`${API}/v1/waarschuwingen/${encodeURIComponent(id)}`, { signal: AbortSignal.timeout(10_000) });
    if (r.ok) { const full = await r.json(); w = full; near = full.bron === "knmi" ? [] : full.meldingen || []; }
  } catch {}
  if (!w) { toast("Deze waarschuwing is niet meer beschikbaar"); closeDetail(push); return; }
  state.selected = `w:${w.id}`;
  shell.classList.add("has-detail");
  if (push) history.pushState({ wid: w.id }, "", `?waarschuwing=${encodeURIComponent(w.id)}${location.hash}`);
  document.title = `${wKop(w)}: ${w.titel} – A-Alerts`;
  setMeta(`${wKop(w)} · ${w.titel} · ${w.plaats || "Gemeente Apeldoorn"}`, `?waarschuwing=${encodeURIComponent(w.id)}`);
  const b = BRONNEN[w.bron];
  $("detail").innerHTML = `
  <article class="detail">
    <button class="d-back" data-close>‹ Pager</button>
    <button class="d-close" data-close aria-label="Sluiten">✕</button>
    <div class="d-map" id="dMap" role="img" aria-label="${esc(w.bron === "knmi"
      ? `Kaart: ${(CODES[isOpgeheven(w) ? "green" : w.niveau] || CODES.yellow)[0]} voor ${String(w.soort || w.titel).toLowerCase()} in ${w.plaats || "de gemeente Apeldoorn"}.`
      : `Kaart: ${wKop(w)} in ${w.plaats || "de gemeente Apeldoorn"}.`)}">${w.bron === "burgernet" ? `<div class="lookaround" id="lookAround" title="Look Around"></div>` : ""}</div>
    <section class="card">
      <div class="head"><img src="${wIcon(w)}" alt="${esc(b.label)}"><h1><small style="color:${w.bron === "knmi" ? wKleur(w) : b.text}">${esc(wKop(w))}</small>${esc(w.titel)}</h1>
        <button class="share" id="wShareBtn" aria-label="Delen">${ICO.share}</button></div>
      <div class="info"><span class="ico" style="background:${isActief(w) ? "#DC2626" : "#6b7280"}">${ICO.warn}</span><div><b>${esc(wStatus(w))}</b><small>${esc(wTijd(w))}</small></div></div>
      <div class="info"><span class="ico" style="background:#3b82f6">${ICO.pin}</span><div><b>${esc(w.plaats || "Gemeente Apeldoorn")}</b><small>${w.bron === "nlalert" ? "Het gebied staat op de kaart" : w.bron === "knmi" ? "Gebied van de waarschuwing" : w.bron === "amber" ? "Landelijke oproep" : w.bron === "vermistkind" ? `Zoekgebied${w.straal_km ? ` van ${esc(w.straal_km)} km` : ""}` : isVnog(w) ? (w.lat == null ? "Geen exacte plek bekend" : w.incident ? `${esc(w.straat || "")} · plek van het P2000-incident`.replace(/^ · /, "") : `${esc(w.straat || "Straat")} · de straat die VNOG noemt`) : "Plaats van de oproep"}</small></div></div>
      ${w.link ? `<a class="amaps" href="${esc(w.link)}" target="_blank" rel="noopener">${ICO.maps} ${isKind(w) ? "Meer informatie bij de politie" : `Bekijk bij ${esc(b.label)}`}</a>` : ""}
    </section>
    ${isOpgeheven(w) ? opgehevenHTML(w) : ""}
    ${kindHTML(w)}
    ${w.bron === "knmi" && (w.kop || w.omschrijving || w.verwachting || w.advies) ? knmiHTML(w)
    : (w.bron === "burgernet" || isKind(w) || isVnog(w)) && (w.berichten?.length || w.afloop) ? tijdlijnHTML(w)
    : w.tekst ? `<section class="card story"><h2>Bericht</h2>${String(w.tekst).split(/\n+/).map((p) => `<p>${esc(p)}</p>`).join("")}</section>` : ""}
    <section class="card"><h2>METEO-gegevens${w.bron === "knmi" ? ` <span class="live-tag">● Live</span>` : ""}</h2><div class="meteo" id="meteo"><div class="skeleton" style="height:180px"></div></div></section>
    ${w.tekst_en ? `<section class="card story"><h2>English</h2>${String(w.tekst_en).split(/\n+/).map((p) => `<p>${esc(p)}</p>`).join("")}</section>` : ""}
    ${near.length ? `<section class="card"><h2>${isVnog(w) ? "P2000-meldingen bij dit incident" : "Meldingen in de buurt"}</h2><p class="hint">${isVnog(w) ? (w.incident ? "De P2000-meldingen van het incident in de straat die VNOG noemt. De plek op de kaart komt van dit incident." : "P2000-meldingen in de straat die VNOG noemt, rond het begin. Mogelijk verband, geen zekerheid.") : "P2000-meldingen in hetzelfde gebied rond dezelfde tijd. Mogelijk verband, geen zekerheid."}</p>
      <div class="cp-list">${near.slice(0, 10).map((m) => `<button data-goto="${esc(m.guid)}"><img src="${icon(m)}" alt=""><span><small>${esc(fmtTime(date(m)))}</small><b>${esc(m.title)}</b></span></button>`).join("")}</div></section>` : ""}
  </article>`;
  $("detail").querySelectorAll("[data-close]").forEach((x) => x.addEventListener("click", () => closeDetail()));
  $("detail").querySelectorAll("[data-goto]").forEach((x) => x.addEventListener("click", () => select(x.dataset.goto)));
  $("detail").querySelectorAll("[data-wgoto]").forEach((x) => x.addEventListener("click", () => selectWarning(x.dataset.wgoto)));
  // Share the warning on a-alerts.nl (not the source), so a later visit shows the current state (code green once lifted).
  $("wShareBtn").addEventListener("click", async () => {
    const url = wShareUrl(w);
    try {
      if (navigator.share) await navigator.share({ title: wKop(w), text: `${wKop(w)}: ${w.titel}`, url });
      else { await navigator.clipboard.writeText(url); toast("Link gekopieerd"); }
    } catch {}
  });
  $("detailPane").scrollTop = 0;
  renderList();
  const weerLader = async () => {
    try {
      const r = await fetch(`${API}/v1/waarschuwingen/${encodeURIComponent(w.id)}/weather`, { signal: AbortSignal.timeout(12_000) });
      return r.ok ? await r.json() : null;
    } catch { return null; }
  };
  loadMeteo(w, `w:${w.id}`, weerLader);
  // Weather code: the weather is live (now, in Apeldoorn), refreshed every 5 minutes while the warning is open.
  clearInterval(weerTimer);
  if (w.bron === "knmi") weerTimer = setInterval(() => state.selected === `w:${w.id}` ? loadMeteo(w, `w:${w.id}`, weerLader) : clearInterval(weerTimer), 300_000);
  const mk = await loadMapKit();
  if (!mk || state.selected !== `w:${w.id}`) return;
  if (detailMap) { try { detailMap.destroy(); } catch {} }
  const div = document.createElement("div"); div.className = "mk"; $("dMap").prepend(div);
  // AMBER Alert: all of the Netherlands.
  const landelijk = w.bron === "amber" && w.lat == null;
  detailMap = new mk.Map(div, { center: new mk.Coordinate(w.lat ?? (landelijk ? 52.2 : 52.2112), w.lon ?? (landelijk ? 5.3 : 5.9699)), cameraDistance: landelijk ? 420000 : 9000, showsMapTypeControl: false,
    colorScheme: kaartKleur(mk) });
  const overlays = warnOverlays(mk, w);
  if (overlays.length) { detailMap.addOverlays(overlays); try { detailMap.showItems(overlays, { padding: new mk.Padding(30, 30, 30, 30) }); } catch {} }
  if (w.lat != null && w.bron !== "knmi") detailMap.addAnnotation(warnAnnotation(mk, w));
  const la = $("lookAround");
  try { if (la && mk.LookAroundPreview && w.lat != null) new mk.LookAroundPreview(la, new mk.Coordinate(w.lat, w.lon), { openDialogOnClick: true }); } catch { if (la) la.innerHTML = ""; }
}

async function drawDetailMap(m) {
  if (m.lat == null || m.lon == null) return;
  const mk = await loadMapKit();
  if (!mk || state.selected !== m.guid) return;
  const host = $("dMap");
  host.querySelector(".static-pin")?.remove();
  if (detailMap) { try { detailMap.destroy(); } catch {} detailMap = null; }
  const div = document.createElement("div");
  div.className = "mk";
  host.prepend(div);
  const coord = new mk.Coordinate(m.lat, m.lon);
  detailMap = new mk.Map(div, {
    center: coord,
    cameraDistance: hasStreet(m) && !m.plaatscentrum ? 900 : 4500,
    showsCompass: mk.FeatureVisibility.Hidden,
    showsMapTypeControl: false,
    colorScheme: kaartKleur(mk),
  });
  detailMap.addAnnotation(markerAnnotation(mk, m));
  detailWeg(mk, m, detailMap, host);
  // Look Around preview (MapKit JS 5.78+), only when imagery exists at this spot.
  const la = $("lookAround");
  try {
    if (mk.LookAroundPreview && la) {
      const preview = new mk.LookAroundPreview(la, coord, { openDialogOnClick: true });
      preview.addEventListener?.("error", () => { la.innerHTML = ""; });
    }
  } catch { la.innerHTML = ""; }
}

/**
 * Motorway picture on the detail map (alert with a hectometre post or within 300 m of a motorway): posts, matrix and
 * text signs, jam; every 60 s while this alert is open, gone when nothing is active any more.
 */
async function detailWeg(mk, m, dm, host) {
  const laag = wegBeeldLaag(mk, dm, { onSelect: (k) => toonWegInfo(host, k) });
  const metPaal = Boolean(m.hm?.weg || hmPaal(m.title));
  const ververs = async () => {
    if (detailMap !== dm || state.selected !== m.guid) { clearInterval(t); return; }
    const w = await fetchWegBeeld({ lat: m.lat, lon: m.lon, r: 3000 });
    if (detailMap !== dm || !w) return;
    const tonen = !wegLeeg(w) && (metPaal || wegDichtBij(w, m.lat, m.lon, 0.3));
    laag.update(tonen ? w : null);
    if (!tonen) toonWegInfo(host, null);
  };
  const t = setInterval(ververs, 60_000);
  ververs();
}

let weerTimer = null;

async function loadMeteo(m, key = m.guid, loader = () => fetchWeather(m.guid)) {
  const box = $("meteo");
  const w = await loader();
  if (state.selected !== key || !box) return;
  if (!w) {
    box.innerHTML = `<p style="color:var(--muted);margin:0">${demoMode ? "Weergegevens zijn beschikbaar zodra de live-server draait." : "Weergegevens zijn op dit moment niet beschikbaar."}</p>`;
    return;
  }
  const [label, emoji] = CONDITIONS[w.condition] || [w.condition || "Onbekend", "🌡️"];
  const kmh = (v) => Math.round(v ?? 0);
  box.innerHTML = `
    <div class="mrow"><span class="ico" style="background:#f97316">🌡️</span><div><b>Temperatuur</b><small>Gevoelstemperatuur ${Math.round(w.apparent ?? w.temperature)}°C</small></div><em>${Math.round(w.temperature)}°C</em></div>
    <div class="mrow"><span class="ico" style="background:#64748b">${emoji}</span><div><b>${esc(label)}</b><small>Bewolking ${Math.round((w.cloudCover ?? 0) * 100)}% · luchtvochtigheid ${Math.round((w.humidity ?? 0) * 100)}%</small></div><em>${Math.round((w.cloudCover ?? 0) * 100)}%</em></div>
    <div class="mrow"><span class="ico">${ICO.arrow.replace("<svg", `<svg style="transform:rotate(${(w.windDirection ?? 0) + 180}deg)"`)}</span><div><b>Windrichting</b><small>De wind waait vanuit het ${compass(w.windDirection ?? 0)}</small></div><em>${compass(w.windDirection ?? 0)}</em></div>
    <div class="mrow"><span class="ico" style="background:#0ea5e9">💨</span><div><b>Windsnelheid</b><small>Windvlagen tot ${kmh(w.windGust)} km/h</small></div><em>${kmh(w.windSpeed)} km/h</em></div>
    ${w.precipitation ? `<div class="mrow"><span class="ico" style="background:#2563eb">🌧️</span><div><b>Neerslag</b><small>Intensiteit</small></div><em>${w.precipitation.toFixed(1)} mm/u</em></div>` : ""}
    <div class="attribution">${w.live ? `Het weer van nu in Apeldoorn (${esc(fmtTime(new Date(w.time)))}), elke 5 minuten bijgewerkt` : "Gegevens zijn op basis van incident tijdstip en locatie"} · <span> Weather</span> · <a href="${esc(w.attribution)}" target="_blank" rel="noopener">Bronnen</a></div>`;
}

addEventListener("popstate", () => {
  const sp = new URLSearchParams(location.search);
  const g = sp.get("melding"), wid = sp.get("waarschuwing");
  wid ? selectWarning(wid, { push: false }) : g ? select(g, { push: false }) : closeDetail(false);
  setTab((location.hash || "#pager").slice(1), false);
});
addEventListener("keydown", (e) => { if (e.key === "Escape" && state.selected) closeDetail(); });

// ------------------------------------------------------------------ tabs

function setTab(tab, push = true) {
  if (!["pager", "kaart", "stats"].includes(tab)) tab = "pager";
  state.tab = tab;
  shell.dataset.tab = tab;
  document.querySelectorAll("[data-tab]").forEach((b) => {
    if (b === shell) return;
    const on = b.dataset.tab === tab;
    b.classList.toggle("on", on);
    if (b.getAttribute("role") === "tab") b.setAttribute("aria-selected", String(on));
  });
  if (push) history.replaceState(history.state, "", location.pathname + location.search + (tab === "pager" ? "" : `#${tab}`));
  if (tab === "kaart") {
    if (state.volgHeli && !state.lagen.has("helikopters")) state.lagen.add("helikopters");
    renderMap();
    pollHelis();
    clearInterval(heliTimer);
    heliTimer = setInterval(pollHelis, 15_000);
  } else clearInterval(heliTimer);
  if (tab === "stats") renderStats();
  scrollTo({ top: 0 });
}
document.querySelectorAll("button[data-tab]").forEach((b) => b.addEventListener("click", () => setTab(b.dataset.tab)));

// ------------------------------------------------------------------ map

let bigMap = null, bigMapReady = null;
// [key, label, image, colour, category]: the layer bar shows them per category.
const LAGEN = [
  ["waarschuwingen", "Alerts", "icon_nlalert", "#FFC800", "Alerts"],
  ["knmi", "KNMI", "icon_knmi", "#3E9FDB", "Alerts"],
  ["knmiNL", "KNMI NL", "icon_knmi", "#F28C28", "Alerts"],
  ["helikopters", "Luchtvaart", "icon_traumaheli", "#9333EA", "Lucht"],
  ["verkeer", "Verkeer", "verkeer_ongeval", "#E3001B", "Verkeer"],
  ["verkeerNL", "Verkeer NL", "verkeer_file", "#B0002E", "Verkeer"],
  ["flitsers", "Flitsers", "verkeer_flitser", "#1A8CE8", "Verkeer"],
  ["kazernes", "Kazernes", "icon_brandweer", "#E30613", "Posten"],
  ["ziekenhuizen", "Ziekenhuizen", "locatie_trauma", "#DC2626", "Posten"],
  ["werkgebied", "Grens", "aalerts-icon-32", "#DC2626", "Kaart"],
  ["regio", "Veiligheidsregio", "icon_brandweer", "#0F766E", "Kaart"],
  ["veiligheidsregios", "Veiligheidsregio's", "icon_brandweer", "#2F6FDE", "Kaart"],
  ["buienradar", "Buien", "icon_knmi", "#2563EB", "Kaart"],
];
function renderMapChips() {
  const cutoff = Date.now() - state.mapHours * 3600_000;
  // The same alerts as on the map (with a spot), so the number on a pill is what you can find on the map.
  const recent = state.list.filter((m) => date(m).getTime() >= cutoff && m.lat != null && m.lon != null);
  // Disciplines, Burgernet (always), NL-Alert (when there is one), and Lifeliner / Zulu (tap: to the helicopter, or all of that type).
  const alle = state.warnings.filter((w) => w.bron !== "knmi" && (isActief(w) || new Date(w.einde || w.start).getTime() >= cutoff));
  const bronChip = (b, label, c) => {
    const n = alle.filter((w) => w.bron === b).length;
    const on = state.lagen.has("waarschuwingen") && state.mapBronnen.has(b);
    if (!n) return ""; // a pill with 0 is hidden; it comes back as soon as there is one
    return `<button class="chip${on ? "" : " off"}" data-bron="${b}" style="--c:${c}" aria-pressed="${on}" title="${label}"><img src="${asset(`assets/img/icon_${b}.png`)}" alt="${label}">${n}</button>`;
  };
  // Lifeliner, Zulu and the foreign trauma helicopters (these come with /v1/lucht).
  const heliChip = (soort, label) => {
    const list = vliegend().filter((h) => luchtSoort(h) === soort);
    if (!list.length) return "";
    return `<button class="chip heli-chip${state.lagen.has("helikopters") ? "" : " off"}" data-heli="${soort}" style="--c:${soort === "politie" ? "#15428B" : "#9333EA"}" title="${label}"><img src="${heliImg(list[0])}" alt="${label}">${list.length}</button>`;
  };
  // Pill for the layer Defensie en overheid: only while the layer is on and something is flying.
  const defensie = state.lucht.filter((h) => !isBuitenland(h));
  const luchtChip = () => (state.lagen.has("helikopters") && defensie.length
    ? `<button class="chip heli-chip" data-lucht style="--c:#586A33" title="Defensie en overheid"><img src="${heliImg(defensie[0])}" alt="Defensie">${defensie.length}</button>` : "");
  $("mapChips").innerHTML = SELECTABLE.map((d) => {
    const n = recent.filter((m) => m.dienst === d).length;
    if (!n) return "";
    return `<button class="chip${state.mapDiensten.has(d) ? "" : " off"}" data-d="${d}" style="--c:${DIENSTEN[d].color}"><img src="${icon({ dienst: d })}" alt="">${n}</button>`;
  }).join("") + bronChip("burgernet", "Burgernet", "#0067B1") + bronChip("nlalert", "NL-Alert", "#E3001B")
    + bronChip("amber", "AMBER Alert", "#EC6E24") + bronChip("vermistkind", "Vermist Kind Alert", "#1B265E") + bronChip("vnog", "VNOG", "#48277F")
    + heliChip("trauma", "Lifeliner") + heliChip("politie", "Zulu") + heliChip("buitenland", "Buitenlandse traumaheli") + luchtChip()
    + `<button class="chip pijl" data-lagen-pijl style="--c:#64748B" aria-expanded="${state.lagenOpen}" aria-controls="mapLagen" title="${state.lagenOpen ? "Kaartlagen verbergen" : "Kaartlagen tonen"}">Lagen <span aria-hidden="true">${state.lagenOpen ? "▴" : "▾"}</span></button>`;
  $("mapLagen").hidden = !state.lagenOpen;
  // One row per category: the label in front, its layers behind it.
  const laagChip = ([k, label, img, c]) => {
    const n = k === "helikopters" ? state.helis.length + state.lucht.length : k === "waarschuwingen" ? mapWarnings().length
      : k === "knmi" ? state.warnings.filter((w) => w.bron === "knmi" && isActief(w)).length : "";
    return `<button class="chip${state.lagen.has(k) ? "" : " off"}" data-laag="${k}" title="${({ waarschuwingen: "NL-Alert en Burgernet", knmi: "KNMI-weerwaarschuwingen", helikopters: "Luchtvaart: Lifeliners, politiehelikopters, buitenlandse traumaheli's en de toestellen die je kiest bij Weergave (Defensie, Kustwacht, Marechaussee, regering)", regio: "De grens van de veiligheidsregio Noord- en Oost-Gelderland", veiligheidsregios: "De grenzen van alle 25 veiligheidsregio's, elke regio een eigen kleur", kazernes: "Brandweerkazernes, ambulanceposten en politiebureaus; tik op een post voor zijn cijfers", ziekenhuizen: "Ziekenhuizen en helikopterbases", verkeer: "Verkeer (NDW): afsluitingen, werk, ongevallen, pech en files", verkeerNL: "Verkeer in heel Nederland (met de laag Verkeer aan)", knmiNL: "Weercodes van het KNMI in heel Nederland", flitsers: "Vaste flitsers en trajectcontroles (OpenStreetMap)", werkgebied: "Grens van het werkgebied (gemeente Apeldoorn en Teuge)", buienradar: "Buienradar (KNMI), elke 5 minuten nieuw" })[k]}" aria-pressed="${state.lagen.has(k)}" style="--c:${c}"><img src="${asset(`assets/img/${img}.png${img.startsWith("verkeer_") ? "?v=2" : ""}`)}" alt="">${label}${n ? ` <small>${n}</small>` : ""}</button>`;
  };
  const cats = [...new Set(LAGEN.map((l) => l[4]))];
  $("mapLagen").innerHTML = `<div class="lg-paneel">` + cats.map((cat) => `<div class="lg-rij"><span class="lg-kop">${cat}</span><div class="lg-chips">${LAGEN.filter((l) => l[4] === cat).map(laagChip).join("")}${cat === "Kaart" && state.lagen.has("veiligheidsregios") ? `<button class="chip" data-regio-indeling title="Regio-indeling: bekijk de grenzen van veiligheidsregio's" style="--c:#2F6FDE">⚙︎ Regio-indeling</button>` : ""}${cat === "Kaart" ? `<button class="chip" data-weergave title="Kaart en helikopters" style="--c:#64748B">⚙︎ Weergave</button>` : ""}</div></div>`).join("") + `</div>`;
}
$("mapLagen").addEventListener("click", (e) => {
  if (e.target.closest("[data-weergave]")) { openWeergave(); return; }
  if (e.target.closest("[data-regio-indeling]")) { openRegioIndeling(() => renderMap()); return; }
  const k = e.target.closest("[data-laag]")?.dataset.laag;
  if (!k) return;
  state.lagen.has(k) ? state.lagen.delete(k) : state.lagen.add(k);
  prefs.set("p2000.lagen", [...state.lagen]);
  renderMap();
});

function mapWarnings() {
  const cutoff = Date.now() - state.mapHours * 3600_000;
  return state.warnings.filter((w) => w.bron !== "knmi" && state.mapBronnen.has(w.bron) && (isActief(w) || new Date(w.einde || w.start).getTime() >= cutoff));
}

let heliTimer = null;
let aircraftPolling = false;

/** Independently updates ONLY the two MapKit aircraft layers.
 * Never redraws the pager/incident/NDW overlays, restarts the map or waits for traffic.
 * heliLaag owns stable MapKit annotations and moves them smoothly once per second.
 */
async function updateAircraftMap() {
  if (state.tab !== "kaart" || !bigMapReady) return;
  const mk = await bigMapReady;
  if (!mk || !bigMap || state.tab !== "kaart") return;
  heliMarkers ||= heliLaag(mk, bigMap, { onSelect: (id) => { const h = state.helis.find((x) => x.id === id); if (h) openHeli(h); }, gekozen: () => heliSpoor.id });
  luchtMarkers ||= heliLaag(mk, bigMap, { onSelect: (id) => { const h = state.lucht.find((x) => x.id === id); if (h) openHeli(h); }, gekozen: () => heliSpoor.id });
  const enabled = state.lagen.has("helikopters");
  heliMarkers.update(enabled ? state.helis : []);
  luchtMarkers.update(enabled ? state.lucht : []);
}

async function pollHelis() {
  if (state.tab !== "kaart" || document.hidden || aircraftPolling) return;
  aircraftPolling = true;
  try {
    const result = await fetchLuchtvaart();
    if (state.tab !== "kaart") return;
    const before = [...state.helis, ...state.lucht].map((h) => h.id).sort().join(",");
    state.helis = result.helis;
    state.lucht = result.lucht;
    const after = [...state.helis, ...state.lucht].map((h) => h.id).sort().join(",");
    await updateAircraftMap();
    // Only update the independent counters/chips when aircraft actually appear or disappear.
    // Never trigger a full MapKit redraw for a changing ADS-B coordinate.
    if (before !== after) renderMapChips();
  } catch (e) {
    console.warn("[luchtvaart poll]", e);
    // Keep last valid markers; the aircraft feed is not a traffic request.
  } finally { aircraftPolling = false; }
}
$("mapChips").addEventListener("click", async (e) => {
  const chip = e.target.closest(".chip");
  if (!chip) return;
  if (chip.dataset.bron) {
    const b = chip.dataset.bron;
    if (!state.lagen.has("waarschuwingen")) { state.lagen.add("waarschuwingen"); state.mapBronnen.add(b); prefs.set("p2000.lagen", [...state.lagen]); }
    else state.mapBronnen.has(b) ? state.mapBronnen.delete(b) : state.mapBronnen.add(b);
    renderMap();
    return;
  }
  if (chip.dataset.lagenPijl !== undefined) {
    state.lagenOpen = !state.lagenOpen;
    prefs.set("p2000.lagenOpen", state.lagenOpen);
    renderMapChips();
    return;
  }
  if (chip.dataset.lucht !== undefined) {
    const mk = await bigMapReady;
    const defensie = state.lucht.filter((h) => !isBuitenland(h));
    if (!mk || !bigMap || !defensie.length) return;
    if (defensie.length === 1) { bigMap.setCenterAnimated(new mk.Coordinate(defensie[0].lat, defensie[0].lon)); openHeli(defensie[0]); }
    else {
      const la = defensie.map((t) => t.lat), lo = defensie.map((t) => t.lon);
      bigMap.setRegionAnimated(new mk.BoundingRegion(Math.max(...la) + 0.15, Math.max(...lo) + 0.25, Math.min(...la) - 0.15, Math.min(...lo) - 0.25).toCoordinateRegion());
    }
    return;
  }
  if (chip.dataset.heli) {
    const list = vliegend().filter((h) => luchtSoort(h) === chip.dataset.heli);
    if (!state.lagen.has("helikopters")) { state.lagen.add("helikopters"); prefs.set("p2000.lagen", [...state.lagen]); }
    await renderMap();
    const mk = await bigMapReady;
    if (!mk || !bigMap || !list.length) return;
    if (list.length === 1) {
      const g = geschat(list[0]);
      bigMap.setCenterAnimated(new mk.Coordinate(g.lat, g.lon));
      if (bigMap.cameraDistance > 40000) bigMap.cameraDistance = 25000;
      openHeli(list[0]);
    } else {
      const lats = list.map((h) => geschat(h).lat), lons = list.map((h) => geschat(h).lon);
      const c = new mk.Coordinate((Math.min(...lats) + Math.max(...lats)) / 2, (Math.min(...lons) + Math.max(...lons)) / 2);
      bigMap.setRegionAnimated(new mk.CoordinateRegion(c, new mk.CoordinateSpan(Math.max(0.2, (Math.max(...lats) - Math.min(...lats)) * 1.5), Math.max(0.2, (Math.max(...lons) - Math.min(...lons)) * 1.5))), true);
    }
    return;
  }
  const d = chip.dataset.d;
  if (!d) return;
  state.mapDiensten.has(d) ? state.mapDiensten.delete(d) : state.mapDiensten.add(d);
  renderMap();
});
$("period").addEventListener("click", (e) => {
  const h = Number(e.target.closest("button")?.dataset.h);
  if (!h) return;
  state.mapHours = h;
  $("period").querySelectorAll("button").forEach((b) => b.classList.toggle("on", Number(b.dataset.h) === h));
  renderMap();
});

async function renderMap() {
  renderMapChips();
  const cutoff = Date.now() - state.mapHours * 3600_000;
  // Several alerts on one spot (with NL-Alert, Burgernet and VNOG within 40 m): a ring with the number, a tap fans them out.
  const puntW = state.lagen.has("waarschuwingen") ? mapWarnings().filter((w) => w.lat != null) : [];
  const { pins, clusters, los: losseW } = metWaarschuwingen(layout(state.list.filter((m) => date(m).getTime() >= cutoff && state.mapDiensten.has(m.dienst))), puntW);
  if (state.openGroep && !clusters.some((c) => c.id === state.openGroep)) state.openGroep = null;
  laatsteGroepen = clusters;
  if (!bigMapReady) {
    bigMapReady = loadMapKit().then((mk) => {
      if (!mk) {
        $("mapFallbackText").innerHTML = mapsAllowed()
          ? "De kaart van Apple Kaarten is nu niet bereikbaar. Je ziet de meldingen op een vereenvoudigde kaart."
          : 'De kaart komt van Apple Kaarten en laadt pas als je dat toestaat. Je ziet nu een vereenvoudigde kaart. <button class="link-btn" data-consent-open>Kaart toestaan</button>';
        $("mapFallback").hidden = false;
        return null;
      }
      bigMap = new mk.Map($("bigMap"), {
        center: new mk.Coordinate(52.2112, 5.9699),
        cameraDistance: 26000,
        showsMapTypeControl: true,
        colorScheme: kaartKleur(mk),
        padding: new mk.Padding(70, 20, 20, 20),
      });
      volgKaartKleur(mk, bigMap);
      // Motorway picture when zoomed in far (latitudeDelta < 0.03) with the traffic layer on: after every move and every 60 s.
      bigWeg = wegBeeldLaag(mk, bigMap, { onSelect: openWeg });
      bigMap.addEventListener("region-change-end", () => { clearTimeout(bigWegTimer); bigWegTimer = setTimeout(vernieuwBigWeg, 400); });
      // Layer Veiligheidsregio's, zoomed in far enough: the region of the middle of the map as a pill.
      bigMap.addEventListener("region-change-end", () => toonRegioPil(bigMap, $("regioPil"), state.lagen.has("veiligheidsregios")));
      setInterval(() => { if (state.tab === "kaart" && !document.hidden) vernieuwBigWeg(); }, 60_000);
      // A tap on the map outside a fanned-out group closes it.
      bigMap.addEventListener("single-tap", () => { if (state.openGroep) { state.openGroep = null; renderMap(); } });
      return mk;
    });
  }
  const mk = await bigMapReady;
  if (!mk) { renderStaticMarkers(pins, clusters); return; }
  bigMap.removeAnnotations(bigMap.annotations.filter((a) => !a._heli && !a._weg));
  bigMap.removeOverlays(bigMap.overlays.filter((o) => !o._weg));
  vernieuwBigWeg();
  // Keep the stable aircraft markers alive independently from NDW and radar.
  await updateAircraftMap();
  const actief = state.warnings.filter((w) => isActief(w));
  const extra = [];
  if (state.lagen.has("knmi")) actief.filter((w) => w.bron === "knmi").forEach((w) => bigMap.addOverlays(warnOverlays(mk, w)));
  if (state.lagen.has("waarschuwingen")) {
    // Like the app: NL-Alert and Burgernet within the chosen period, or still active (ended ones greyed out).
    mapWarnings().forEach((w) => {
      bigMap.addOverlays(warnOverlays(mk, w));
      if (w.lat != null && losseW.includes(w)) extra.push(warnAnnotation(mk, w, (x) => selectWarning(x.id)));
    });
  }
  if (state.lagen.has("kazernes")) (await kazernes()).forEach((k) => extra.push(kazerneAnnotation(mk, k, DIENSTEN[k.soort]?.color || "#E30613", openPost)));
  if (state.lagen.has("ziekenhuizen")) (await fetchLocaties()).forEach((l) => extra.push(locatieAnnotation(mk, l, openLocatie)));
  if (state.lagen.has("knmiNL")) (await fetchWeerNL()).forEach((g) => { bigMap.addOverlays(weerNLOverlays(mk, g)); const l = weerNLLabel(mk, g); if (l) extra.push(l); });
  if (state.lagen.has("verkeer") || state.lagen.has("flitsers")) {
    const nl = state.lagen.has("verkeer") && state.lagen.has("verkeerNL");
    const vk = await fetchVerkeer(nl);
    // All of the Netherlands: every line, but icons only for the region and the 300 nearest to the middle of the map.
    let items = vk.items || [];
    if (nl && items.length > 300) {
      const c = bigMap.center, d = (v) => (v.lat - c.latitude) ** 2 + ((v.lon - c.longitude) * 0.6) ** 2;
      const dichtbij = new Set(items.filter((v) => !v.regio).sort((a, b) => d(a) - d(b)).slice(0, 300).map((v) => v.id));
      items.forEach((v) => { const ov = verkeerOverlay(mk, v); if (ov) bigMap.addOverlay(ov); });
      items = items.filter((v) => v.regio || dichtbij.has(v.id));
      items.forEach((v) => extra.push(verkeerAnnotation(mk, v, openVerkeer)));
    } else if (state.lagen.has("verkeer")) items.forEach((v) => {
      const ov = verkeerOverlay(mk, v);
      if (ov) bigMap.addOverlay(ov);
      extra.push(verkeerAnnotation(mk, v, openVerkeer));
    });
    if (state.lagen.has("flitsers")) (vk.flitsers || []).forEach((f) => extra.push(flitserAnnotation(mk, f, openFlitser)));
  }
  // Travel times on the A1 and A50 with the delay (traffic layer on).
  {
    const el = $("mapReistijden"), html = state.lagen.has("verkeer") ? reistijdenHTML((await fetchVerkeer(false)).reistijden) : "";
    if (el) { el.innerHTML = html; el.hidden = !html; }
  }
  // No aircraft teardown here: their own 15-second polling loop owns both layers.
  if (state.lagen.has("helikopters")) {
    // Probable destination of every helicopter (or only the selected one).
    state.helis.filter((h) => !heliSpoor.id || h.id === heliSpoor.id).forEach((h) => { const v = voorspellingOverlay(mk, h); if (v) bigMap.addOverlay(v); });
  }
  if (state.lagen.has("helikopters") && heliSpoor.id) {
    const h = vliegend().find((x) => x.id === heliSpoor.id);
    const ov = spoorOverlay(mk, heliSpoor.punten, h, Date.now(), afspelen.f == null ? {} : { live: false, opacity: 0.35 });
    if (ov) bigMap.addOverlay(ov);
    afspelen.ov = null; // removed with the other overlays above
    renderAfspeel(mk, h);
  }
  if (state.lagen.has("werkgebied")) bigMap.addOverlays(await werkgebiedOverlays(mk));
  if (state.lagen.has("regio")) bigMap.addOverlays(await regioOverlays(mk));
  if (state.lagen.has("veiligheidsregios")) bigMap.addOverlays(await regioLijnen(mk));
  toonRegioPil(bigMap, $("regioPil"), state.lagen.has("veiligheidsregios"));
  await zetRadar(mk);
  groepAnn = null;
  bigMap.addAnnotations([
    ...clusters.filter((c) => c.id !== state.openGroep).map((c) => clusterAnnotation(mk, c, openGroep)),
    ...clusters.filter((c) => c.id === state.openGroep).map((c) => (groepAnn = spiderAnnotation(mk, c, groepActies()))),
    ...pins.map((m) => markerAnnotation(mk, m, (x) => select(x.guid))),
    ...extra,
  ]);
  // "Volg … op de kaart": centre on the helicopter at every new position.
  if (state.volgHeli) {
    const h = vliegend().find((x) => x.id === state.volgHeli);
    if (h) {
      const g = geschat(h);
      bigMap.setCenterAnimated(new mk.Coordinate(g.lat, g.lon));
      if (bigMap.cameraDistance > 30000) bigMap.cameraDistance = 15000;
      openHeli(h);
    }
  }
}

let bigWeg = null, bigWegTimer = null;
async function vernieuwBigWeg() {
  if (!bigMap || !bigWeg) return;
  const vak = state.lagen.has("verkeer") ? wegKijkvak(bigMap) : null;
  if (!vak) { bigWeg.clear(); return; }
  const w = await fetchWegBeeld({ bbox: vak });
  if (w) bigWeg.update(w);
}

/** Fan-out of a group on the map: open (with the spring animation), close, or redraw it with the chosen marker. */
let groepAnn = null, laatsteGroepen = [];
function openGroep(c) { state.openGroep = c.id; renderMap(); }
function groepActies() {
  return {
    gekozen: state.selected,
    onMelding: (g) => { select(g).then(() => vervangGroep()); },
    onWaarschuwing: (id) => selectWarning(id),
    onSluit: () => { state.openGroep = null; renderMap(); },
  };
}
async function vervangGroep() {
  const mk = await bigMapReady;
  const c = laatsteGroepen.find((x) => x.id === state.openGroep);
  if (!mk || !bigMap || !c) return;
  if (groepAnn) bigMap.removeAnnotation(groepAnn);
  groepAnn = spiderAnnotation(mk, c, groepActies());
  bigMap.addAnnotation(groepAnn);
}

/** Without MapKit: show the markers roughly placed over the brand map texture. */
function renderStaticMarkers(pins, clusters) {
  let box = $("bigMap").querySelector(".static-markers");
  if (!box) { box = document.createElement("div"); box.className = "static-markers"; $("bigMap").appendChild(box); }
  const lat0 = 52.2112, lon0 = 5.9699, span = 0.22;
  const pos = (m) => ({ x: 50 + ((m.lon - lon0) / (span * 1.6)) * 100, y: 50 - ((m.lat - lat0) / span) * 100 });
  const inside = ({ x, y }) => x >= 2 && x <= 98 && y >= 8 && y <= 98;
  box.innerHTML = pins.map((m) => {
    const p = pos(m);
    if (!inside(p)) return "";
    return `<img class="mk-marker" style="position:absolute;left:${p.x}%;top:${p.y}%;margin:-19px 0 0 -19px;width:38px;height:38px;border-radius:50%;border:3px solid #fff;box-shadow:0 1px 3px rgba(0,0,0,.35)" src="${rondSrc(m)}" alt="${esc(m.title)}" title="${esc(m.title)}" data-guid="${esc(m.guid)}">`;
  }).join("");
  for (const c of clusters) {
    const p = pos(c);
    if (!inside(p)) continue;
    const el = clusterEl(c, openCluster);
    el.style.cssText = `position:absolute;left:${p.x}%;top:${p.y}%;margin:-38px 0 0 -19px`;
    box.appendChild(el);
  }
  box.onclick = (e) => { const g = e.target.dataset.guid; if (g) select(g); };
}

// Rain radar (KNMI tiles via the A-Alerts API), refreshed every 5 minutes while the layer is on.
const radar = { ov: null, at: 0 };
async function zetRadar(mk) {
  const aan = state.lagen.has("buienradar");
  if (radar.ov && (!aan || Date.now() - radar.at > 300_000)) { bigMap.removeTileOverlay(radar.ov); radar.ov = null; }
  if (!aan || radar.ov) return;
  radar.ov = await radarLaag(mk);
  radar.at = Date.now();
  if (radar.ov) bigMap.addTileOverlay(radar.ov);
  else if (!radar.gemeld) { radar.gemeld = true; toast("De buienradar is nog niet beschikbaar."); }
}

/** "Kaart en helikopters": the same display choices as in the apps (kept in this browser). */
function openWeergave() {
  const v = weergave();
  const box = $("clusterPanel");
  const opt = (name, val, label, cur) => `<label class="radio"><input type="radio" name="${name}" value="${val}"${cur === val ? " checked" : ""}> ${label}</label>`;
  const keuze = luchtKeuze();
  const rij = ([k, label, img]) => `<label class="check lucht-keuze"><input type="checkbox" name="lucht" value="${k}"${keuze.has(k) ? " checked" : ""}><img src="${asset(`assets/img/${img}.png`)}" alt=""><span>${label}</span><small data-n="${k}"></small></label>`;
  box.innerHTML = `<header><b>Kaart en luchtvaart</b><button class="icon-btn" data-close aria-label="Sluit">✕</button></header>
    <form id="weergaveForm" class="weergave">
      <fieldset><legend>Toestellen op de kaart</legend><div class="lucht-lijst">${LUCHT_SOORTEN.map(rij).join("")}</div>
        <p class="hint"><button type="button" class="linkknop" data-lucht-alles>Alles</button> · <button type="button" class="linkknop" data-lucht-geen>Alleen Lifeliner en Zulu</button> · <a href="${asset("luchtvaart/")}">Uitleg per toestel</a></p></fieldset>
      <fieldset><legend>Kaartkleuren</legend>${opt("kaart", "licht", "Licht", v.kaart)}${opt("kaart", "donker", "Donker", v.kaart)}${opt("kaart", "auto", "Automatisch", v.kaart)}</fieldset>
      <label class="check"><input type="checkbox" name="kleurPerToestel"${v.kleurPerToestel ? " checked" : ""}> Eigen kleur per helikopter</label>
      <fieldset><legend>Grootte op de kaart</legend>${opt("icoon", "klein", "Klein", v.icoon)}${opt("icoon", "normaal", "Normaal", v.icoon)}${opt("icoon", "groot", "Groot", v.icoon)}</fieldset>
      <fieldset><legend>Eenheden</legend>${opt("eenheden", "metrisch", "Meter en km/u", v.luchtvaart ? "luchtvaart" : "metrisch")}${opt("eenheden", "luchtvaart", "Voet en knopen", v.luchtvaart ? "luchtvaart" : "metrisch")}</fieldset>
      <label class="check"><input type="checkbox" name="prestatie"${v.prestatie ? " checked" : ""}> Prestatiemodus (helikopters bewegen niet vloeiend)</label>
      <p class="hint">Deze keuzes gelden voor deze browser.</p>
    </form>`;
  box.hidden = false;
  // How many of each kind are flying now (unfiltered).
  fetchLuchtvaart({ alles: true }).then(({ alle }) => {
    for (const el of box.querySelectorAll("[data-n]")) { const n = alle.filter((h) => luchtSoort(h) === el.dataset.n && !h.op_grond).length; el.textContent = n ? String(n) : ""; }
  });
  const bewaarKeuze = () => { zetLuchtKeuze(new Set([...box.querySelectorAll('input[name="lucht"]:checked')].map((i) => i.value))); pollHelis(); };
  box.querySelector("[data-lucht-alles]").addEventListener("click", () => { box.querySelectorAll('input[name="lucht"]').forEach((i) => (i.checked = true)); bewaarKeuze(); });
  box.querySelector("[data-lucht-geen]").addEventListener("click", () => { box.querySelectorAll('input[name="lucht"]').forEach((i) => (i.checked = i.value === "trauma" || i.value === "politie")); bewaarKeuze(); });
  $("weergaveForm").addEventListener("change", async (e) => {
    if (e.target.name === "lucht") { bewaarKeuze(); return; }
    const f = e.currentTarget;
    const nieuw = zetWeergave({
      kaart: f.kaart.value, kleurPerToestel: f.kleurPerToestel.checked, prestatie: f.prestatie.checked,
      icoon: f.icoon.value, luchtvaart: f.eenheden.value === "luchtvaart",
    });
    const mk = await bigMapReady;
    if (mk && bigMap) bigMap.colorScheme = kaartKleur(mk);
    // Redraw the helicopter markers with the new size and colours.
    heliMarkers?.clear(); luchtMarkers?.clear();
    renderMap();
  });
}

/** Hospital or base tapped: what it is and which helicopter is probably heading there. */
function openVerkeer(v) {
  const box = $("clusterPanel");
  box.innerHTML = `<header><b>${esc(v.kop || v.titel)}</b><button class="icon-btn" data-close aria-label="Sluit">✕</button></header>${verkeerHTML(v)}`;
  box.hidden = false;
}
/** ?verkeer=<id> (link from the widgets): the map with the traffic report or speed camera opened. */
async function openVerkeerLink(id) {
  const vk = await fetchVerkeer();
  const v = [...(vk.items || []), ...(vk.gepland || [])].find((x) => x.id === id);
  const f = v ? null : (vk.flitsers || []).find((x) => x.id === id);
  const laag = f ? "flitsers" : "verkeer";
  if (!state.lagen.has(laag)) { state.lagen.add(laag); prefs.set("p2000.lagen", [...state.lagen]); }
  setTab("kaart");
  const mk = await bigMapReady;
  const x = v || f;
  if (!x) return;
  if (mk && bigMap && x.lat != null) {
    bigMap.setCenterAnimated(new mk.Coordinate(x.lat, x.lon));
    if (bigMap.cameraDistance > 20000) bigMap.cameraDistance = 9000;
  }
  v ? openVerkeer(v) : openFlitser(f);
}
/** Sign or jam of the motorway picture tapped: what it says. */
function openWeg(k) {
  const box = $("clusterPanel");
  box.innerHTML = `<header><b>${wegInfoTitel(k)}</b><button class="icon-btn" data-close aria-label="Sluit">✕</button></header>${wegInfoHTML(k)}`;
  box.hidden = false;
}
function openFlitser(f) {
  const box = $("clusterPanel");
  box.innerHTML = `<header><b>${f.soort === "trajectcontrole" ? "Trajectcontrole" : "Flitser"}</b><button class="icon-btn" data-close aria-label="Sluit">✕</button></header>
    ${f.max ? `<p><b>Max. ${f.max} km/u</b></p>` : ""}
    <p class="hint" style="margin:8px 0 0">Vaste flitser uit OpenStreetMap (© OpenStreetMap-bijdragers). Mobiele controles staan in geen enkele open bron.</p>`;
  box.hidden = false;
}
function openLocatie(l) {
  const box = $("clusterPanel");
  const op = state.helis.filter((h) => h.voorspelling?.id === l.id);
  box.innerHTML = `<header><b>${esc(l.naam)}</b><button class="icon-btn" data-close aria-label="Sluit">✕</button></header>
    <p><img src="${locatieIcon(l)}" alt="" style="width:18px;height:18px;vertical-align:-3px"> ${esc([locatieSoort(l), l.plaats].filter(Boolean).join(" · "))}</p>
    ${op.map((h) => `<p><b>${esc(h.naam)}</b> is waarschijnlijk onderweg hierheen${h.voorspelling.eta_min ? ` · ± ${h.voorspelling.eta_min} min` : ""}</p>`).join("")}
    <p class="hint" style="margin:8px 0 0">Bron: OpenStreetMap (ODbL)</p>`;
  box.hidden = false;
}

// Playback of the selected trail ("Vlucht terugspelen"): f = 0..1, null = live.
const afspelen = { f: null, speelt: false, snelheid: 60, timer: null, ann: null, ov: null };
function renderAfspeel(mk, h) {
  // Only the played part and the marker are redrawn (cheap enough four times a second).
  if (afspelen.ann) { bigMap.removeAnnotation(afspelen.ann); afspelen.ann = null; }
  if (afspelen.ov) { bigMap.removeOverlay(afspelen.ov); afspelen.ov = null; }
  const p = afspelen.f == null ? null : afspeelPunt(heliSpoor.punten, afspelen.f);
  const label = $("afspeelTijd");
  if (label) label.textContent = p ? `Terugspelen: ${fmtTime(p.t)}${p.hoogte_ft != null ? ` · ${Math.round((p.hoogte_ft * 0.3048) / 10) * 10} m` : ""}` : "";
  if (!p || !h) return;
  afspelen.ov = spoorOverlay(mk, p.gespeeld, h, Date.now(), { live: false, breedte: 6, opacity: 1 });
  if (afspelen.ov) bigMap.addOverlay(afspelen.ov);
  afspelen.ann = new mk.Annotation(new mk.Coordinate(p.lat, p.lon), () => {
    const el = document.createElement("div");
    el.innerHTML = `<img src="${heliImg(h)}" alt="" style="width:56px;height:auto;filter:drop-shadow(0 2px 4px rgba(0,0,0,.4))">`;
    return el;
  }, { calloutEnabled: false });
  afspelen.ann._heli = true;
  bigMap.addAnnotation(afspelen.ann);
}
const afspeelTick = async () => {
  const mk = await bigMapReady;
  if (mk && bigMap) renderAfspeel(mk, vliegend().find((x) => x.id === heliSpoor.id));
};
function speelAf(aan) {
  clearInterval(afspelen.timer);
  const was = afspelen.f;
  afspelen.speelt = aan && heliSpoor.punten.length >= 2;
  const btn = $("afspeelKnop");
  if (btn) btn.textContent = afspelen.speelt ? "❚❚" : "▶";
  if (!afspelen.speelt) return;
  if (afspelen.f == null || afspelen.f >= 1) afspelen.f = 0;
  if (was == null) renderMap(); // dim the full trail once
  const duur = Math.max(1, (Date.parse(heliSpoor.punten.at(-1).t) - Date.parse(heliSpoor.punten[0].t)) / 1000);
  afspelen.timer = setInterval(() => {
    afspelen.f = Math.min(1, afspelen.f + (0.25 * afspelen.snelheid) / duur);
    const sl = $("afspeelSlider"); if (sl) sl.value = String(afspelen.f);
    if (afspelen.f >= 1) speelAf(false);
    afspeelTick();
  }, 250);
}
function stopAfspelen() {
  speelAf(false); afspelen.f = null;
  if (afspelen.ann && bigMap) { bigMap.removeAnnotation(afspelen.ann); afspelen.ann = null; }
  const label = $("afspeelTijd"); if (label) label.textContent = "";
}

// Route trail and flights of the selected helicopter (refreshed every 20 seconds while its panel is open).
let heliMarkers = null, luchtMarkers = null;
const heliSpoor = { id: null, scope: (({ vandaag: "lang" })[prefs.get("p2000.spoorScope", "vlucht")] || prefs.get("p2000.spoorScope", "vlucht")), punten: [], vluchten: [], timer: null };
async function loadSpoor() {
  const id = heliSpoor.id;
  if (!id) return;
  const [vol, vluchten] = await Promise.all([fetchSpoorVol(id, heliSpoor.scope), fetchVluchten(id)]);
  if (heliSpoor.id !== id) return;
  const punten = vol.punten;
  // "25 min in de lucht" and the flight as a list of places, newest first.
  const duur = $("heliDuur"), pl = $("heliPlaatsen");
  if (duur) { duur.textContent = vol.vlucht?.onderweg ? inDeLucht(vol.vlucht.duur_min) : ""; duur.hidden = !vol.vlucht?.onderweg; }
  if (pl) {
    pl.innerHTML = vol.plaatsen.slice(0, 12).map((p, i) => `<li class="${i === 0 && vol.vlucht?.onderweg ? "nu" : ""}"><time>${fmtTime(new Date(p.van))}${i === 0 && vol.vlucht?.onderweg ? "" : `–${fmtTime(new Date(p.tot))}`}</time><span>${p.plaats ? `<b>${esc(p.plaats)}</b>${p.gemeente && p.gemeente !== p.plaats ? ` <small>${esc(p.gemeente)}</small>` : ""}` : "<i>Boven zee of over de grens</i>"}</span></li>`).join("");
    $("heliPlaatsenKop").hidden = pl.hidden = !vol.plaatsen.length;
    $("heliPlaatsenKop").textContent = heliSpoor.scope === "vlucht" ? "Waar geweest (deze vlucht)" : "Waar geweest";
  }
  Object.assign(heliSpoor, afspelen.f == null ? { punten, vluchten } : { vluchten });
  const box = $("heliVluchten");
  if (box) box.innerHTML = vluchten.length ? vluchten.slice(0, 4).map((v) => `<li class="${v.onderweg ? "on" : ""}">${esc(vluchtTekst(v))}</li>`).join("") : `<li class="hint">Nog geen vluchten opgeslagen.</li>`;
  renderMap();
}
function selectSpoor(id) {
  clearInterval(heliSpoor.timer);
  stopAfspelen();
  Object.assign(heliSpoor, { id, punten: [], vluchten: [] });
  if (!id) { renderMap(); return; }
  loadSpoor();
  heliSpoor.timer = setInterval(loadSpoor, 20_000);
}

/** Helicopter tapped: heading, altitude and speed (like the app's info card). */
/** Helicopters plus the chosen defence and government aircraft (the route trail and flights work for all of them). */
const vliegend = () => [...state.helis, ...state.lucht];
const heliVouw = { id: null, uit: false };
function openHeli(h) {
  const box = $("clusterPanel");
  if (heliVouw.id !== h.id) Object.assign(heliVouw, { id: h.id, uit: false });
  const uit = heliVouw.uit;
  const koers = h.koers != null && !h.op_grond ? `${h.koers}° ${["N", "NO", "O", "ZO", "Z", "ZW", "W", "NW"][Math.round(h.koers / 45) % 8]}` : "–";
  // Both units at once: metres with feet, km/h with knots.
  const hoogte = h.op_grond ? "Op de grond" : h.hoogte_ft != null ? `${Math.round((h.hoogte_ft * 0.3048) / 10) * 10} m <small>${Math.round(h.hoogte_ft / 25) * 25} ft</small>` : "–";
  const snelheid = h.snelheid_kt != null ? `${Math.round(h.snelheid_kt * 1.852)} km/u <small>${Math.round(h.snelheid_kt)} kn</small>` : "–";
  const kompas = h.koers != null && !h.op_grond ? `<svg class="kompas" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="10.5" fill="none" stroke="currentColor" stroke-opacity=".3" stroke-width="1.5"/><path d="M12 3.5l4 9.5h-8z" fill="#DC2626" transform="rotate(${Math.round(h.koers)} 12 12)"/><path d="M12 20.5l-4-7.5h8z" fill="currentColor" fill-opacity=".35" transform="rotate(${Math.round(h.koers)} 12 12)"/></svg>` : "";
  const herkenning = h.icoon ? `Herkend aan het toestel zelf${h.callsign ? `; vliegt nu als ${esc(h.callsign)}` : ""}` : h.herkenning === "toestel" ? `Herkend aan het toestel; vliegt nu als ${esc(h.callsign || "–")}` : h.herkenning === "operator" ? "Herkend aan de eigenaar van het toestel" : "";
  const oud = Math.max(0, Math.round((Date.now() - new Date(h.gezien).getTime()) / 1000));
  const afstand = state.here ? ` · ${distanceKm(state.here, h).toFixed(1).replace(".", ",")} km van je af` : "";
  box.innerHTML = `<header><b>${esc(h.naam)}</b><button class="icon-btn" data-close aria-label="Sluit">✕</button></header>
    <div class="heli-body">
    <p>${esc([isBuitenland(h) ? "Buitenlandse traumaheli" : h.icoon ? (LUCHT_SOORT[h.soort] || "Defensie") : h.medic ? "Ambulancehelikopter" : h.soort === "trauma" ? "Traumahelikopter" : "Politiehelikopter", h.icoon && !isBuitenland(h) ? h.type : h.registratie, h.basis ? `basis ${h.basis}` : null].filter(Boolean).join(" · "))}</p>
    ${!h.op_grond ? `<p class="heli-boven">${h.boven ? `Nu boven <b>${esc(h.boven)}</b>` : "Nu boven zee of over de grens"}<span id="heliDuur" hidden></span></p>` : ""}
    ${h.op_grond && h.plek ? `<p class="heli-boven">${h.plek_soort === "basis" ? "Op de basis: " : "Op de grond bij "}<b>${esc(h.plek)}</b></p>` : ""}
    ${h.samen ? `<p class="heli-samen"><b>Samen met ${esc(h.samen.met.join(", "))}</b> op één plek${h.samen.plaats ? ` in ${esc(h.samen.plaats)}` : ""}. Mogelijk een groot incident.</p>` : ""}
    <p class="heli-weer" id="heliWeer" hidden></p>
    ${h.voorspelling ? `<p class="voorspelling">${esc(voorspellingTekst(h.voorspelling))}</p>` : ""}
    ${inzetVan(h.id) ? `<div class="inzet-status geannuleerd"><b>${esc(inzetTekst(inzetVan(h.id))[0])}</b><small>${esc(inzetTekst(inzetVan(h.id))[1])}</small></div>` : ""}
    <p class="heli-kort" id="heliKort"${uit ? " hidden" : ""}>${h.op_grond ? "Op de grond" : [h.koers != null ? `<b>${koers}</b> koers` : "", h.hoogte_ft != null ? `<b>${Math.round((h.hoogte_ft * 0.3048) / 10) * 10} m</b> hoogte` : "", h.snelheid_kt != null ? `<b>${Math.round(h.snelheid_kt * 1.852)} km/u</b>` : ""].filter(Boolean).join(" · ")}</p>
    <button class="heli-vouw" id="heliVouw" aria-expanded="${uit}">${uit ? "Minder ⌄" : "Meer over deze vlucht ⌃"}</button>
    <div class="heli-meer" id="heliMeer"${uit ? "" : " hidden"}>
    <div class="heli-vals"><div><small>Koers</small><b class="met-kompas">${kompas}${koers}</b></div><div><small>Hoogte</small><b>${hoogte}</b></div><div><small>Snelheid</small><b>${snelheid}</b></div></div>
    <div class="seg" id="spoorScope">${[["vlucht", "Deze vlucht"], ["kort", "30 min"], ["lang", "2 uur"]].map(([k, l]) => `<button data-scope="${k}" class="${heliSpoor.scope === k ? "on" : ""}">${l}</button>`).join("")}</div>
    <div class="afspeel"><button id="afspeelKnop" class="icon-btn" aria-label="Vlucht terugspelen">▶</button>
      <input type="range" id="afspeelSlider" min="0" max="1" step="0.001" value="${afspelen.f ?? 1}" aria-label="Afspeelpositie">
      <button id="afspeelSnelheid" class="icon-btn" aria-label="Afspeelsnelheid">${afspelen.snelheid}×</button>
      <button id="afspeelStop" class="icon-btn" aria-label="Terug naar live">⟲</button></div>
    <small class="hint" id="afspeelTijd"></small>
    <h4 class="vl-head" id="heliPlaatsenKop" hidden>Waar geweest</h4><ol class="plaatsen" id="heliPlaatsen" hidden></ol>
    <h4 class="vl-head">Vluchten</h4><ul class="vluchten" id="heliVluchten"><li class="hint">Laden…</li></ul>
    <p class="hint${oud > 60 ? " oud" : ""}">${herkenning ? `${herkenning}. ` : ""}Positie van ${esc(fmtTime(new Date(h.gezien)))}${oud > 60 ? ` (${oud < 120 ? `${oud} seconden` : `${Math.round(oud / 60)} minuten`} oud)` : ""}${afstand} · data: adsb.lol (ODbL), adsb.fi, OpenSky</p>
    <details class="heli-meld"><summary>Klopt dit toestel niet?</summary>
      <textarea id="heliMeldTekst" rows="2" maxlength="500" placeholder="Wat klopt er niet? Bijvoorbeeld: verkeerde naam, of een toestel dat ontbreekt."></textarea>
      <button id="heliMeldKnop" class="btn">Verstuur</button><small class="hint" id="heliMeldUit"></small></details>
    </div>
    </div>`;
  box.hidden = false;
  // Opens small (the aircraft and its trail stay in sight); "Meer" unfolds the rest. Stays as chosen while this aircraft is open.
  $("heliVouw")?.addEventListener("click", (e) => {
    e.stopPropagation();
    heliVouw.uit = !heliVouw.uit;
    $("heliMeer").hidden = !heliVouw.uit; $("heliKort").hidden = heliVouw.uit;
    e.currentTarget.textContent = heliVouw.uit ? "Minder ⌄" : "Meer over deze vlucht ⌃";
    e.currentTarget.setAttribute("aria-expanded", String(heliVouw.uit));
  });
  // Weather that limits flying (a KNMI code for fog, wind, thunderstorms, snow or ice).
  fetchHeliStatus().then((st) => {
    const el = $("heliWeer");
    if (!el || !st?.weer) return;
    el.textContent = `Weinig helikopterinzet te verwachten: ${st.weer.reden} (code ${{ yellow: "geel", orange: "oranje", red: "rood" }[st.weer.niveau] || ""}).`;
    el.hidden = false;
  });
  $("heliMeldKnop")?.addEventListener("click", async (e) => {
    e.stopPropagation();
    const t = $("heliMeldTekst").value.trim(), uit = $("heliMeldUit");
    if (t.length < 3) { uit.textContent = "Schrijf kort wat er niet klopt."; return; }
    e.currentTarget.disabled = true;
    const ok = await meldToestel(h.id, `${h.naam}${h.registratie ? ` (${h.registratie})` : ""}: ${t}`);
    uit.textContent = ok ? "Bedankt, je melding is verstuurd." : "Versturen lukte niet. Probeer het later opnieuw.";
    if (!ok) e.currentTarget.disabled = false;
  });
  box.querySelectorAll("[data-scope]").forEach((b) => b.addEventListener("click", (e) => {
    e.stopPropagation();
    heliSpoor.scope = b.dataset.scope; prefs.set("p2000.spoorScope", heliSpoor.scope);
    box.querySelectorAll("[data-scope]").forEach((x) => x.classList.toggle("on", x === b));
    stopAfspelen();
    loadSpoor();
  }));
  $("afspeelKnop").addEventListener("click", (e) => { e.stopPropagation(); speelAf(!afspelen.speelt); });
  $("afspeelSlider").addEventListener("input", (e) => { const was = afspelen.f; speelAf(false); afspelen.f = Number(e.target.value); if (was == null) renderMap(); else afspeelTick(); });
  $("afspeelSnelheid").addEventListener("click", (e) => {
    e.stopPropagation();
    afspelen.snelheid = { 30: 60, 60: 120, 120: 300 }[afspelen.snelheid] || 30;
    e.target.textContent = `${afspelen.snelheid}×`;
    if (afspelen.speelt) speelAf(true);
  });
  $("afspeelStop").addEventListener("click", (e) => { e.stopPropagation(); stopAfspelen(); renderMap(); });
  if (heliSpoor.id !== h.id) selectSpoor(h.id); else loadSpoor();
}

let werkgebiedCache = null;
async function werkgebiedOverlays(mk) {
  if (!werkgebiedCache) werkgebiedCache = fetch(asset("assets/werkgebied.json")).then((r) => r.json()).catch(() => ({ gebied: [] }));
  const { gebied } = await werkgebiedCache;
  return gebied.map((ring) => new mk.PolylineOverlay([...ring, ring[0]].map(([lon, lat]) => new mk.Coordinate(lat, lon)),
    { style: new mk.Style({ strokeColor: "#DC2626", strokeOpacity: 0.8, lineWidth: 2.5, lineDash: [10, 6] }) }));
}

/** The border of the safety region (CBS, via PDOK). */
let regioCache = null;
async function regioOverlays(mk) {
  if (!regioCache) regioCache = fetch(asset("assets/veiligheidsregio.json?v=1")).then((r) => r.json()).catch(() => ({ ringen: [] }));
  const { ringen } = await regioCache;
  return (ringen || []).map((ring) => new mk.PolylineOverlay(ring.map(([lat, lon]) => new mk.Coordinate(lat, lon)),
    { style: new mk.Style({ strokeColor: "#0F766E", strokeOpacity: 0.85, lineWidth: 3 }) }));
}

/** A station tapped on the map: its call-outs (an incident counts once), per hour and per day, vehicles and capcodes. */
async function openPost(k) {
  const box = $("clusterPanel");
  const kop = `<header><b>${esc(k.naam)}</b><button class="icon-btn" data-close aria-label="Sluit">✕</button></header>`;
  box.innerHTML = `${kop}<div class="heli-body"><p class="hint">Cijfers ophalen…</p></div>`;
  box.hidden = false;
  const p = await fetchPost(k.id);
  if (box.hidden || !box.querySelector(".heli-body")) return;
  if (!p) { box.innerHTML = `${kop}<div class="heli-body"><p class="hint">De cijfers van deze post zijn nu niet op te halen.</p></div>`; return; }
  const balken = (rij, labels, metLabel = true) => { const max = Math.max(1, ...rij); return `<div class="balken" style="--n:${rij.length}">${rij.map((n, i) => `<div title="${labels[i]}: ${n}"><i style="height:${Math.round((n / max) * 100)}%"></i>${metLabel ? `<small>${labels[i]}</small>` : ""}</div>`).join("")}</div>`; };
  const uren = Array.from({ length: 24 }, (_, i) => (i % 6 === 0 ? String(i) : ""));
  const sinds = p.sinds ? new Date(p.sinds).toLocaleDateString("nl-NL", { day: "numeric", month: "long", year: "numeric" }) : null;
  box.innerHTML = `${kop}<div class="heli-body">
    <p>${esc(DIENSTEN[p.soort]?.label || "Post")} · ${esc(p.plaats || "")}</p>
    ${p.inzetten ? `<div class="heli-vals"><div><small>Inzetten</small><b>${p.inzetten}</b></div><div><small>Sinds</small><b>${esc(sinds)}</b></div><div><small>Laatste</small><b>${esc(ago(new Date(p.laatste)))}</b></div></div>
    <h4 class="vl-head">Per uur van de dag</h4>${balken(p.per_uur, Array.from({ length: 24 }, (_, i) => `${i} uur`), false)}
    <div class="balk-as">${uren.map((u) => `<span>${u}</span>`).join("")}</div>
    <h4 class="vl-head">Per dag van de week</h4>${balken(p.per_dag, ["ma", "di", "wo", "do", "vr", "za", "zo"])}`
    : `<p class="hint">Van deze post zijn nog geen inzetten geteld. We tellen sinds november 2026.</p>`}
    ${p.voertuigen.length ? `<h4 class="vl-head">Voertuigen (${p.voertuigen.length})</h4><ul class="post-lijst">${p.voertuigen.map((v) => `<li><b>${esc(v.nr)}</b><span>${esc(v.label)}</span></li>`).join("")}</ul>` : ""}
    ${p.capcodes.length ? `<h4 class="vl-head">Capcodes (${p.capcodes.length})</h4><ul class="post-lijst">${p.capcodes.map((c) => `<li><b>${esc(c.code)}</b><span>${esc(c.naam)}</span></li>`).join("")}</ul>` : ""}
    <p class="hint">Een herhaling of opschaling van hetzelfde incident telt als één inzet. Voertuigen en capcodes zijn afgeleid uit de meldingen waarin deze post is genoemd.</p></div>`;
}

/** A message of the makers (set in beheer): shown once, until it is closed. */
async function toonMededeling() {
  const { mededeling: md } = await fetchApp();
  if (!md || prefs.get("p2000.mededeling", "") === md.id) return;
  const el = document.createElement("div");
  el.className = "mededeling";
  el.innerHTML = `<div><b>${esc(md.titel)}</b><span>${esc(md.tekst)}</span></div><button class="icon-btn" aria-label="Sluit">✕</button>`;
  el.querySelector("button").addEventListener("click", () => { prefs.set("p2000.mededeling", md.id); el.remove(); });
  document.body.append(el);
}
toonMededeling();

/** Town marker tapped: list the alerts without a street name in that town. */
function openCluster(c) {
  const box = $("clusterPanel");
  box.innerHTML = `<header><b>${c.meldingen.length} ${c.adres ? "op" : "in"} ${esc(c.plaats)}</b><button class="icon-btn" data-close aria-label="Sluit">✕</button></header>
    ${c.adres ? "" : "<p>De meldkamer heeft bij deze meldingen geen straatnaam doorgegeven. Daarom staan ze samen op één punt in de plaats.</p>"}
    <div class="cp-list">${c.meldingen.map((m) => `<button data-guid="${esc(m.guid)}"><img src="${icon(m)}" alt=""><span><small>${esc(ago(date(m)))} · ${fmtTime(date(m))}</small><b>${esc(m.title)}</b></span></button>`).join("")}</div>`;
  box.hidden = false;
}
$("clusterPanel").addEventListener("click", (e) => {
  if (e.target.closest("[data-close]")) { $("clusterPanel").hidden = true; state.volgHeli = null; selectSpoor(null); return; }
  const g = e.target.closest("[data-guid]")?.dataset.guid;
  if (g) { $("clusterPanel").hidden = true; select(g); }
});

// ------------------------------------------------------------------ statistics (today vs yesterday)

function delta(diff) {
  const c = diff > 0 ? "#DC2626" : diff < 0 ? "#16a34a" : "var(--muted)";
  return `<span class="delta" style="--dc:${c}">${diff === 0 ? "=" : diff > 0 ? `↗ +${diff}` : `↘ −${-diff}`}</span>`;
}

function hourChart(t, y) {
  const W = 600, H = 190, pad = 22, bw = (W - pad) / 24;
  const max = Math.max(1, ...t.perUur, ...y.perUur);
  const curHour = Number(new Date().toLocaleString("en-GB", { hour: "2-digit", hour12: false, timeZone: "Europe/Amsterdam" })) % 24;
  let bars = "";
  for (let h = 0; h < 24; h++) {
    const x = pad + h * bw;
    const hy = (y.perUur[h] / max) * (H - 30), ht = (t.perUur[h] / max) * (H - 30);
    bars += `<rect x="${x + 1}" y="${H - 18 - hy}" width="${bw / 2 - 1.5}" height="${hy}" rx="2" fill="#9ca3af" opacity=".6"><title>Gisteren ${h}:00 – ${y.perUur[h]}</title></rect>`;
    if (h <= curHour) bars += `<rect x="${x + bw / 2}" y="${H - 18 - ht}" width="${bw / 2 - 1.5}" height="${ht}" rx="2" fill="#DC2626"><title>Vandaag ${h}:00 – ${t.perUur[h]}</title></rect>`;
  }
  const labels = [0, 6, 12, 18, 23].map((h) => `<text x="${pad + h * bw + bw / 2}" y="${H - 4}" text-anchor="middle">${String(h).padStart(2, "0")}:00</text>`).join("");
  const grid = [0.5, 1].map((k) => `<line class="grid" x1="${pad}" x2="${W}" y1="${H - 18 - k * (H - 30)}" y2="${H - 18 - k * (H - 30)}"/><text x="0" y="${H - 15 - k * (H - 30)}">${Math.round(max * k)}</text>`).join("");
  return `<svg class="chart bars" viewBox="0 0 ${W} ${H}" role="img" aria-label="Meldingen per uur, vandaag en gisteren">${grid}${bars}${labels}</svg>`;
}

function warnStatsHTML() {
  const key = (d) => d.toLocaleDateString("en-CA", { timeZone: "Europe/Amsterdam" });
  const vandaag = key(new Date()), gisteren = key(new Date(Date.now() - 86_400_000));
  return Object.entries(BRONNEN).map(([bron, b]) => {
    const eigen = state.warnings.filter((w) => w.bron === bron);
    const a = eigen.filter((w) => key(wStart(w)) === vandaag).length, y = eigen.filter((w) => key(wStart(w)) === gisteren).length;
    const nu = eigen.filter(isActief).length;
    return `<a class="drow" href="?bron=${bron}"><img src="${asset(`assets/img/${b.icon}.png`)}" alt=""><span>${b.label}${nu ? ` <em class="nu">${nu} actief</em>` : ""}</span><b>${a}</b><i>/ ${y}</i>${delta(a - y)}</a>`;
  }).join("");
}

function renderStats() {
  const t = todayStats(state.list), y = yesterdayStats(state.list);
  const dayFmt = (d) => d.toLocaleDateString("nl-NL", { weekday: "long", day: "numeric", month: "long", timeZone: "Europe/Amsterdam" });
  const dienstRows = SELECTABLE.map((d) => {
    const a = t.perDienst[d] || 0, b = y.perDienst[d] || 0;
    return `<div class="drow"><img src="${icon({ dienst: d })}" alt=""><span>${d === "traumaheli" ? "Lifeliner" : DIENSTEN[d].label}</span><b>${a}</b><i>/ ${b}</i>${delta(a - b)}</div>`;
  }).join("");
  const prios = [...new Set([...Object.keys(t.perPrioriteit), ...Object.keys(y.perPrioriteit)])].sort();
  const pmax = Math.max(1, ...prios.flatMap((p) => [t.perPrioriteit[p] || 0, y.perPrioriteit[p] || 0]));
  const prioHTML = prios.length ? prios.map((p) => `
    <div class="cat"><div class="cat-head"><span><b>${esc(p)}</b></span><b>${t.perPrioriteit[p] || 0}</b><i>/ ${y.perPrioriteit[p] || 0}</i></div>
      <div class="bar" style="--c:#DC2626"><div data-w="${((t.perPrioriteit[p] || 0) / pmax) * 100}"></div></div>
      <div class="bar" style="--c:#9ca3af"><div data-w="${((y.perPrioriteit[p] || 0) / pmax) * 100}"></div></div></div>`).join("") : `<p class="source">Nog geen meldingen</p>`;
  const cats = [...new Set([...Object.keys(t.perCategorie), ...Object.keys(y.perCategorie)])]
    .map((k) => ({ k, a: t.perCategorie[k] || 0, b: y.perCategorie[k] || 0 }))
    .sort((p, q) => q.a + q.b - (p.a + p.b) || q.a - p.a).slice(0, 8);
  const cmax = Math.max(1, ...cats.flatMap((c) => [c.a, c.b]));
  const catHTML = cats.length ? cats.map((c) => `
    <div class="cat"><div class="cat-head"><span>${esc(c.k)}</span><b>${c.a}</b><i>/ ${c.b}</i></div>
      <div class="bar" style="--c:#DC2626"><div data-w="${(c.a / cmax) * 100}"></div></div>
      <div class="bar" style="--c:#9ca3af"><div data-w="${(c.b / cmax) * 100}"></div></div></div>`).join("") : `<p class="source">Nog geen meldingen</p>`;
  const peak = t.perUur.reduce((best, n, h) => (n > best.n ? { h, n } : best), { h: 0, n: 0 });

  $("stats").innerHTML = `
  <div class="stats">
    <section class="card"><h2>Vandaag vs. gisteren</h2>
      <div class="vs">
        <div style="--c:#DC2626"><small>Vandaag</small><b>${t.totaal}</b><span>${dayFmt(t.day)}</span></div>
        <div style="--c:#6b7280"><small>Gisteren</small><b>${y.totaal}</b><span>${dayFmt(y.day)}</span></div>
      </div>
      <div class="cmp-line">${delta(t.totaal - y.totaalTotNu)}<span>Gisteren om deze tijd: ${y.totaalTotNu} meldingen</span></div>
    </section>
    <div class="stats-grid">
      <section class="card"><h2>Per discipline</h2>${dienstRows}<p class="source" style="text-align:left;margin:.6rem 0 0">Vandaag / gisteren (hele dag)</p></section>
      <section class="card"><h2>Per uur van de dag</h2>
        <div class="legend"><span style="--c:#DC2626">Vandaag</span><span style="--c:#9ca3af">Gisteren</span></div>
        ${hourChart(t, y)}
        ${peak.n ? `<p class="source" style="text-align:left;margin:.4rem 0 0">Drukste uur vandaag: ${String(peak.h).padStart(2, "0")}:00 (${peak.n} meldingen)</p>` : ""}
      </section>
      <section class="card"><h2>Per prioriteit</h2><div class="legend"><span style="--c:#DC2626">Vandaag</span><span style="--c:#9ca3af">Gisteren</span></div>${prioHTML}</section>
      <section class="card"><h2>Meest voorkomend</h2>${catHTML}</section>
      <section class="card"><h2>Waarschuwingen</h2>${warnStatsHTML()}<p class="source" style="text-align:left;margin:.6rem 0 0">Vandaag / gisteren · gemeente Apeldoorn en Teuge</p></section>
    </div>
    <p class="source">Statistieken van vandaag en gisteren</p>
  </div>`;
  requestAnimationFrame(() => $("stats").querySelectorAll("[data-w]").forEach((el) => { el.style.width = `${Math.max(Number(el.dataset.w), Number(el.dataset.w) > 0 ? 2 : 0)}%`; }));
}

// ------------------------------------------------------------------ loading

function render(newGuids, { mapChanged = true } = {}) {
  renderActiveFilters();
  renderTiles();
  renderList(newGuids);
  // Ordinary 15-second pager refreshes must not tear down the MapKit overlays.
  // Aircraft position updates have their own, completely independent loop.
  if (state.tab === "kaart" && mapChanged) renderMap();
  if (state.tab === "stats") renderStats();
}

let lastMapContentKey = null;
function mapContentKey() {
  // Track actual map content, not the normal "time ago" text in the pager.
  const alerts = state.list.map((m) => [m.guid, m.lat, m.lon, m.dienst, m.plaatscentrum]);
  const warnings = state.warnings.map((w) => [w.id, w.lat, w.lon, w.niveau, w.start, w.einde, isActief(w)]);
  return JSON.stringify([alerts, warnings]);
}

async function refresh() {
  const [{ list, online }, warnings] = await Promise.all([fetchMeldingen(500), fetchWaarschuwingen(7)]);
  state.warnings = warnings;
  state.online = online;
  if (online) state.lastOk = new Date();
  $("demoBanner").hidden = !demoMode;
  const fresh = state.known.size ? list.filter((m) => !state.known.has(m.guid)) : [];
  list.forEach((m) => state.known.add(m.guid));
  state.list = list;
  const nextMapContentKey = mapContentKey();
  const mapChanged = nextMapContentKey !== lastMapContentKey;
  lastMapContentKey = nextMapContentKey;
  render(new Set(fresh.map((m) => m.guid)), { mapChanged });
  if (fresh.length && document.hidden) document.title = `(${fresh.length}) Live pager – A-Alerts`;
  tick();
}

document.addEventListener("visibilitychange", () => {
  if (!document.hidden && !state.selected) document.title = "Live P2000-meldingen Apeldoorn en kaart | A-Alerts";
  if (!document.hidden) refresh();
});

renderList();
setTab((location.hash || "#pager").slice(1), false);
await refresh();
setInterval(() => { if (!document.hidden) refresh(); }, 15_000);
setInterval(() => { if (!document.hidden) renderList(); }, 60_000); // "x min geleden"
const initial = params.get("melding"), initialW = params.get("waarschuwing"), initialV = params.get("verkeer");
if (initialV) openVerkeerLink(initialV);
else if (initialW) selectWarning(initialW, { push: false });
else if (initial) select(initial, { push: false });
