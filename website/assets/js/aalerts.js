// A-Alerts on the website: NL-Alert, Burgernet, KNMI, live helicopters, alarmed stations and the "verloop".
// Same rules as the app (Shared/Waarschuwing.swift, Verband.swift, Kazernes.swift, Helikopters.swift).
import { API, asset, esc, date, capPlaats, hasStreet, distanceKm, fmtTime } from "./core.js?v=68";

const TZ = "Europe/Amsterdam";

// ------------------------------------------------------------------ warnings

export const BRONNEN = {
  nlalert: { label: "NL-Alert", color: "#FFC800", on: "#000", icon: "icon_nlalert", text: "#B45309" },
  burgernet: { label: "Burgernet", color: "#0067B1", on: "#fff", icon: "icon_burgernet", text: "#0067B1" },
  knmi: { label: "KNMI", color: "#3E9FDB", on: "#fff", icon: "icon_knmi", text: "#2563eb" },
  // Missing children, from the police (through Burgernet): national AMBER Alert and regional Vermist Kind Alert.
  amber: { label: "AMBER Alert", color: "#EC6E24", on: "#fff", icon: "icon_amber", text: "#C2410C" },
  vermistkind: { label: "Vermist Kind Alert", color: "#1B265E", on: "#F4E005", icon: "icon_vermistkind", text: "#1B265E" },
  // Incident pages of the safety region (Veiligheidsregio Noord- en Oost-Gelderland), in its own colours.
  vnog: { label: "VNOG", color: "#48277F", on: "#fff", icon: "icon_vnog", text: "#7350C4" },
};
/** An incident of VNOG. */
export const isVnog = (w) => w?.bron === "vnog";
/** Warnings about a missing child (AMBER Alert, Vermist Kind Alert). */
export const isKind = (w) => w?.bron === "amber" || w?.bron === "vermistkind";
export const CODES = { yellow: ["Code geel", "#F7C600", "#000"], orange: ["Code oranje", "#F28C28", "#fff"], red: ["Code rood", "#E3001B", "#fff"], green: ["Code groen", "#2E9E44", "#fff"] };
/** KNMI: the code that applies now; a lifted (ended) warning is code green. */
export const codeNu = (w) => (w.bron === "knmi" && w.status === "beeindigd" ? "green" : w.niveau);
export const isOpgeheven = (w) => w.bron === "knmi" && w.status === "beeindigd";
/** Link to this warning on a-alerts.nl (for sharing). */
export const wShareUrl = (w) => `https://a-alerts.nl/waarschuwing/${encodeURIComponent(w.id).replace(/%3A/gi, ":")}`;
/** Link to this alert (for sharing): a-alerts.nl/melding/<dienst>/<guid>. Previews show the banner of the service,
 *  and with the app installed the link opens in the app. */
export const mShareUrl = (m) => {
  const d = String(m.dienst || "").toLowerCase();
  const dienst = ["lifeliner", "mmt"].includes(d) ? "traumaheli" : ["brandweer", "ambulance", "politie", "traumaheli", "kustwacht"].includes(d) ? d : "onbekend";
  return `https://a-alerts.nl/melding/${dienst}/${encodeURIComponent(m.guid)}`;
};
/** Route links to the alert: Google Maps, Apple Kaarten and the address to copy. */
export const routeLinks = (m, adres) => {
  const dest = m.lat != null && m.lon != null ? `${m.lat},${m.lon}` : adres;
  return {
    google: `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(dest)}&travelmode=driving`,
    apple: `https://maps.apple.com/?daddr=${encodeURIComponent(dest)}&dirflg=d&q=${encodeURIComponent(adres)}`,
  };
};

export async function fetchWaarschuwingen(days = 7) {
  try {
    const r = await fetch(`${API}/v1/waarschuwingen?days=${days}&kind=1&vnog=1`, { signal: AbortSignal.timeout(10_000) });
    return r.ok ? await r.json() : [];
  } catch { return []; }
}

/** Map layer "Defensie en overheid": defence, coastguard, Marechaussee and the government aircraft. */
export async function fetchLucht() {
  try {
    const r = await fetch(`${API}/v1/lucht`, { signal: AbortSignal.timeout(10_000) });
    return r.ok ? (await r.json()).toestellen || [] : [];
  } catch { return []; }
}
/** One map layer "Luchtvaart": the kinds of aircraft someone can choose to see, [key, label, drawing]. */
export const LUCHT_SOORTEN = [
  ["trauma", "Lifeliner", "heli_lifeliner"], ["politie", "Zulu (politie)", "heli_politie"], ["buitenland", "Buitenlandse traumaheli", "lucht_trauma_geel"],
  ["chinook", "Chinook", "lucht_chinook"], ["apache", "Apache", "lucht_apache"], ["cougar", "Cougar", "lucht_cougar"], ["nh90", "NH90", "lucht_nh90"],
  ["heli", "Overige helikopter (Defensie)", "lucht_heli"], ["f35", "Straaljager", "lucht_f35"], ["hercules", "Transportvliegtuig", "lucht_hercules2"],
  ["les", "Lesvliegtuig", "lucht_les2"], ["caracal", "Caracal", "lucht_caracal"], ["c390", "Transportvliegtuig C-390", "lucht_c390"], ["gulfstream", "Gulfstream (Defensie)", "lucht_gulfstream"], ["tanker", "Tanker A330 MRTT (NAVO)", "lucht_tanker"], ["c17", "C-17 Globemaster (NAVO)", "lucht_c17"], ["rq4", "RQ-4D Phoenix (NAVO)", "lucht_rq4"],
  ["reaper", "Drone (MQ-9 Reaper)", "lucht_reaper"], ["awacs", "AWACS (NAVO)", "lucht_awacs"], ["vliegtuig", "Overig vliegtuig (Defensie)", "lucht_vliegtuig"],
  ["kustwacht_dash8", "Kustwacht vliegtuig", "lucht_kustwacht_dash82"], ["kustwacht_aw189", "Kustwacht helikopter", "lucht_kustwacht_aw189"],
  ["kmar", "Koninklijke Marechaussee", "lucht_kmar"], ["phgov", "Regeringsvliegtuig PH-GOV", "lucht_phgov2"],
];
/** Foreign trauma helicopter (ADAC, DRF, Belgian MUG helicopter) above or near the Netherlands; comes with /v1/lucht. */
export const isBuitenland = (h) => h?.soort === "buitenland";
export const luchtSoort = (h) => (isBuitenland(h) ? "buitenland" : h.icoon || h.soort);
const NIEUWE_TEKENING = new Set(["phgov", "kustwacht_dash8", "les", "hercules"]);
const LUCHT_KEY = "p2000.luchtSoorten";
/** Existing custom choices stay intact; new installations also show coastguard SAR helicopters. */
export function luchtKeuze() {
  try {
    const v = JSON.parse(localStorage.getItem(LUCHT_KEY));
    if (Array.isArray(v)) {
      // New kind "buitenland" (2.1.0, foreign trauma helicopters): on once for everyone who already chose kinds (as in the apps).
      if (!localStorage.getItem("p2000.lucht.buitenland.v1")) {
        localStorage.setItem("p2000.lucht.buitenland.v1", "1");
        if (!v.includes("buitenland")) { v.push("buitenland"); localStorage.setItem(LUCHT_KEY, JSON.stringify(v)); }
      }
      return new Set(v);
    }
  } catch {}
  return new Set(["trauma", "politie", "buitenland", "kustwacht_aw189"]);
}
export function zetLuchtKeuze(set) { try { localStorage.setItem(LUCHT_KEY, JSON.stringify([...set])); } catch {} }
/** Everything that flies, limited to the chosen kinds; `alle` is unfiltered (for the numbers in the list of choices). */
// A single failed 15-second poll or partial ADS-B snapshot must never erase the whole map.
// Keep real fixes through brief reception gaps (90 seconds maximum); offline aircraft disappear.
const luchtLast = { helis: [], lucht: [] };
export function behoudLuchtvaart(nieuw, oud, now = Date.now()) {
  const byId = new Map();
  for (const h of nieuw || []) {
    const at = Date.parse(h.gezien);
    if (h.id && Number.isFinite(at) && now - at < 90_000)
      byId.set(h.id, { ...h, verouderd: Boolean(h.verouderd) || now - at > 60_000 });
  }
  for (const h of oud || []) {
    const at = Date.parse(h.gezien);
    if (!h.id || !Number.isFinite(at) || now - at >= 90_000) continue;
    const incoming = byId.get(h.id);
    if (!incoming || Date.parse(incoming.gezien) < at)
      byId.set(h.id, { ...h, verouderd: now - at > 60_000 });
  }
  return [...byId.values()];
}
export async function fetchLuchtvaart({ alles = false } = {}) {
  const keuze = luchtKeuze();
  const metLucht = alles || [...keuze].some((k) => k !== "trauma" && k !== "politie" && k !== "buitenland");
  const [h, l] = await Promise.all([fetchHelikopters(), metLucht ? fetchLucht() : Promise.resolve([])]);
  luchtLast.helis = behoudLuchtvaart(h, luchtLast.helis);
  if (metLucht) luchtLast.lucht = behoudLuchtvaart(l, luchtLast.lucht);
  return { helis: luchtLast.helis.filter((x) => keuze.has(luchtSoort(x))), lucht: luchtLast.lucht.filter((x) => keuze.has(luchtSoort(x))), alle: [...luchtLast.helis, ...luchtLast.lucht] };
}
export const LUCHT_SOORT = { defensie: "Defensie", kustwacht: "Kustwacht", kmar: "Koninklijke Marechaussee", regering: "Regering", navo: "NAVO" };

/** Lifeliners that were probably cancelled on their way to an alert, or did not take off (filled by fetchHelikopters). */
let heliInzet = [];
export const inzetVoor = (guid) => heliInzet.find((x) => x.guid === guid) || null;
/** The last cancellation of this helicopter, at most half an hour ago. */
export const inzetVan = (heliId, now = Date.now()) => heliInzet.find((x) => x.heli === heliId && x.status === "geannuleerd" && now - new Date(x.at).getTime() < 30 * 60_000) || null;
/** ["Waarschijnlijk geannuleerd om 11:42", "Keerde om boven Ugchelen. Afgeleid uit de vlucht; P2000 meldt geen annulering."] */
export function inzetTekst(x) {
  if (x.status === "niet_opgestegen") return ["Opgeroepen, maar niet opgestegen", "De helikopter staat nog aan de grond."];
  return [`Waarschijnlijk geannuleerd om ${fmtTime(new Date(x.at))}`, `${x.boven ? `Keerde om boven ${x.boven}. ` : ""}Afgeleid uit de vlucht; P2000 meldt geen annulering.`];
}
export async function fetchHelikopters() {
  try {
    const r = await fetch(`${API}/v1/helikopters`, { signal: AbortSignal.timeout(10_000) });
    if (!r.ok) return [];
    const j = await r.json();
    heliInzet = j.inzet || [];
    return j.helikopters || [];
  } catch { return []; }
}

export const wStart = (w) => new Date(w.start);
export const wEinde = (w) => (w.einde ? new Date(w.einde) : null);
export const isActief = (w) => w.status === "actief";
export const isBeeindigd = (w) => w.status === "beeindigd";

export function wKleur(w) {
  return w.bron === "knmi" ? (CODES[w.niveau] || CODES.yellow)[1] : BRONNEN[w.bron].color;
}
export function wOpKleur(w) {
  return w.bron === "knmi" ? (CODES[w.niveau] || CODES.yellow)[2] : BRONNEN[w.bron].on;
}
/** "Code geel · Mist", "Burgernet · Vermissing", "NL-Alert". */
export function wKop(w) {
  if (w.bron === "knmi") return [(CODES[w.niveau] || CODES.yellow)[0], w.soort].filter(Boolean).join(" · ");
  if (w.bron === "burgernet") return ["Burgernet", w.soort].filter(Boolean).join(" · ");
  if (w.bron === "amber" || w.bron === "vermistkind") return BRONNEN[w.bron].label;
  // The GRIP is the official one of VNOG.
  if (w.bron === "vnog") return `VNOG · ${w.grip ? `GRIP ${w.grip}` : "Incident"}`;
  return "NL-Alert";
}
export const wStatus = (w) => (isOpgeheven(w) ? "Opgeheven · code groen" : w.status === "beeindigd" ? (w.bron === "vnog" ? "Afgesloten" : "Beëindigd") : w.status === "verwacht" ? "Verwacht" : "Actief");
export const wIcon = (w) => asset(`assets/img/${BRONNEN[w.bron].icon}.png`);

/** The time of the warning ("13:15", or "5 nov 13:15"), with the end time once ended – never "x min ago". */
export function wTijd(w) {
  const s = wStart(w);
  const key = (d) => d.toLocaleDateString("en-CA", { timeZone: TZ });
  const begin = key(s) === key(new Date()) ? fmtTime(s) : `${s.toLocaleDateString("nl-NL", { day: "numeric", month: "short", timeZone: TZ })} ${fmtTime(s)}`;
  const e = wEinde(w);
  return isBeeindigd(w) && e && e > s ? `${begin}–${fmtTime(e)}` : begin;
}

/** Rings of [lat, lon] for MapKit (the API sends [lon, lat]). */
export const wRings = (w) => (Array.isArray(w.gebied) ? w.gebied : []).map((r) => r.map(([lon, lat]) => [lat, lon]));

// ------------------------------------------------------------------ stations and arrival estimate

let kazernesCache = null;
export async function kazernes() {
  if (!kazernesCache) kazernesCache = fetch(asset("assets/kazernes.json")).then((r) => r.json()).catch(() => []);
  return kazernesCache;
}
const SOORT = { brandweer: "brandweer", ambulance: "ambulance", politie: "politie" };
const UITRUK = { brandweer: 1, ambulance: 1, politie: 0 };

/**
 * The stations named in the alert (or the nearest one), with an estimate: straight line × 1.3 at 50 km/h,
 * ×0.75 with urgency, plus turnout time. Always shown as an estimate, never as vehicle positions.
 */
const routesCache = new Map();
export async function kazerneRoutes(m) {
  const soort = SOORT[m.dienst];
  if (!soort || !hasStreet(m) || m.lat == null) return [];
  // 1. The A-Alerts API: road route by Apple Maps, computed once per alert, the same in every app.
  if (!routesCache.has(m.guid)) routesCache.set(m.guid, fetch(`${API}/v1/meldingen/${encodeURIComponent(m.guid)}/routes`, { signal: AbortSignal.timeout(12_000) })
    .then((r) => (r.ok ? r.json() : null)).catch(() => null));
  const api = await routesCache.get(m.guid);
  if (api?.kazernes?.length) {
    return api.kazernes.map((r) => ({
      kazerne: { id: r.id, naam: r.naam, soort: r.soort, lat: r.lat, lon: r.lon }, genoemd: r.genoemd, km: r.km, rij: r.rij_min,
      vertrek: new Date(r.vertrek), aankomst: new Date(r.aankomst), route: r.route || [], via: r.via,
    }));
  }
  // 2. Fallback: straight line × 1.3 at 50 km/h.
  const all = (await kazernes()).filter((k) => k.soort === soort);
  const namen = [...(m.eenheden || []).map((u) => String(u.naam || "").toLowerCase()), String(m.full_melding || "").toLowerCase()];
  const reEsc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  let gekozen = all.filter((k) => (k.aliassen || []).some((a) => namen.some((n) => new RegExp(`\\b${reEsc(a.toLowerCase())}\\b`).test(n))));
  const genoemd = gekozen.length > 0;
  if (!gekozen.length && all.length) gekozen = [all.reduce((best, k) => (distanceKm(k, m) < distanceKm(best, m) ? k : best))];
  gekozen = gekozen.filter((k) => distanceKm(k, m) < 40).slice(0, 5);
  const spoed = ["A0", "A1", "P1"].includes(String(m.prioriteit || "").toUpperCase());
  return gekozen.map((k) => {
    const km = distanceKm(k, m) * 1.3;
    const rij = (km / 50) * 60 * (spoed ? 0.75 : 1);
    const vertrek = new Date(date(m).getTime() + UITRUK[soort] * 60_000);
    const aankomst = new Date(vertrek.getTime() + rij * 60_000);
    return { kazerne: k, genoemd, km, rij, vertrek, aankomst, route: [[k.lat, k.lon], [m.lat, m.lon]] };
  }).sort((a, b) => a.aankomst - b.aankomst);
}

/** Estimated phase (as in the apps): ["uitrukken"|"onderweg"|"terplaatse"|"geweest", seconds left or null]. */
export function routeFase(r, now = Date.now()) {
  if (now < r.vertrek) return ["uitrukken", (r.vertrek - now) / 1000];
  if (now < r.aankomst) return ["onderweg", (r.aankomst - now) / 1000];
  return now - r.aankomst < 45 * 60_000 ? ["terplaatse", null] : ["geweest", null];
}

/** Where the unit would roughly be by this estimate (never a real position): along the route. */
export function geschattePositie(r, now = Date.now()) {
  if (routeFase(r, now)[0] !== "onderweg") return null;
  const lijn = r.route.length > 1 ? r.route : [[r.kazerne.lat, r.kazerne.lon]];
  const deel = Math.min(1, Math.max(0, (now - r.vertrek) / Math.max(1, r.aankomst - r.vertrek)));
  const d = (a, b) => distanceKm({ lat: a[0], lon: a[1] }, { lat: b[0], lon: b[1] });
  const stukken = lijn.slice(1).map((p, i) => d(lijn[i], p));
  let rest = stukken.reduce((s, x) => s + x, 0) * deel;
  for (let i = 0; i < stukken.length; i++) {
    if (rest <= stukken[i] && stukken[i] > 0) { const f = rest / stukken[i], a = lijn[i], b = lijn[i + 1]; return [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f]; }
    rest -= stukken[i];
  }
  return lijn[lijn.length - 1];
}

// ------------------------------------------------------------------ possible links between alerts ("verloop")

// Never part of an incident: planned patient transport (B1–B3), and restaffing a station or a test alarm (those go out
// to the same units as the incident before them, but are a call of their own).
const besteld = (m) => ["B1", "B2", "B3"].includes(String(m.prioriteit || "").toUpperCase()) || /herbezet|kazerneren|proefalarm/i.test(m.title || "");
const norm = (s) => String(s || "").toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[^a-z0-9]/g, "");
const plaats = (m) => capPlaats(m.stad) || "Apeldoorn";

export function verband(m, list, max = 6) {
  const groot = m.grip || m.opschaling;
  const venster = (groot ? 120 : 45) * 60_000;
  const codes = new Set((m.eenheden || []).map((u) => u.code).filter(Boolean));
  const out = [];
  for (const o of list) {
    if (o.guid === m.guid) continue;
    const dt = date(o) - date(m);
    // The server gives every alert the incident it belongs to: the same incident is certain, a different one at most "possible".
    const zelfde = m.incident && o.incident ? m.incident === o.incident : null;
    if (zelfde) {
      const min0 = Math.round(Math.abs(dt) / 60_000);
      out.push({ melding: o, redenen: ["Zelfde inzet", min0 === 0 ? "Zelfde minuut" : dt < 0 ? `${min0} min eerder` : `${min0} min later`], score: 5, zeker: true });
      continue;
    }
    if (Math.abs(dt) > venster || besteld(o) || besteld(m)) continue;
    const redenen = [];
    let score = 0;
    const zelfdePlaats = plaats(o) === plaats(m);
    if (hasStreet(m) && hasStreet(o) && zelfdePlaats && norm(m.locatie) === norm(o.locatie)) { redenen.push("Zelfde adres"); score += 3; }
    else if (hasStreet(m) && hasStreet(o) && m.lat != null && o.lat != null) {
      const km = distanceKm(m, o);
      if (km <= 0.35) { redenen.push(`Op ${Math.round(km * 100) * 10} m afstand`); score += 2; }
    }
    if ((o.eenheden || []).some((u) => codes.has(u.code))) { redenen.push("Zelfde eenheid opgeroepen"); score += 2; }
    if (!score && zelfdePlaats && (!hasStreet(m) || !hasStreet(o)) && o.dienst !== m.dienst && Math.abs(dt) <= 15 * 60_000 && plaats(m) !== "Apeldoorn") {
      redenen.push(`Zelfde plaats (${plaats(m)})`); score += 1;
    }
    if (!score) continue;
    if (o.dienst !== m.dienst) score += 1;
    if (zelfde === false) score = Math.min(score, 2);
    const min = Math.round(Math.abs(dt) / 60_000);
    redenen.push(min === 0 ? "Zelfde minuut" : dt < 0 ? `${min} min eerder` : `${min} min later`);
    out.push({ melding: o, redenen, score });
  }
  return out.sort((a, b) => b.score - a.score || Math.abs(date(a.melding) - date(m)) - Math.abs(date(b.melding) - date(m))).slice(0, max);
}

/** Every alert of the incident this alert belongs to (also the ones that are not in the list any more). */
export async function fetchVerloop(guid) {
  try {
    const r = await fetch(`${API}/v1/meldingen/${encodeURIComponent(guid)}/verloop`, { signal: AbortSignal.timeout(10_000) });
    return r.ok ? (await r.json()).meldingen || [] : [];
  } catch { return []; }
}

/**
 * Every unit alarmed for this incident, with the time of its alarm: the units of this alert plus those of alerts that
 * almost certainly belong to it (same address, or close by with the same unit). Oldest first, one line per unit.
 */
export function inzetEenheden(m, list) {
  const bij = [m, ...verband(m, list, 12).filter((l) => l.score >= 3).map((l) => l.melding)].sort((a, b) => date(a) - date(b));
  const gezien = new Set(), out = [];
  for (const x of bij) for (const u of x.eenheden || []) {
    const key = u.code || u.naam;
    if (!key || gezien.has(key)) continue;
    gezien.add(key);
    // A Lifeliner or Zulu in the list: shown as the helicopter itself, tappable to the map.
    const t = String(u.naam || "");
    const ll = t.match(/life\s*liner\s*0?([1-4])/i), zu = t.match(/zulu\s*0?(\d{1,2})/i);
    const heli = ll ? { id: `lifeliner${ll[1]}`, naam: `Lifeliner ${ll[1]}`, soort: "trauma" } : zu ? { id: `zulu${zu[1].padStart(2, "0")}`, naam: `Zulu ${zu[1].padStart(2, "0")}`, soort: "politie" } : null;
    out.push({ naam: u.naam || u.code, code: u.code || "", type: u.type || "", tijd: date(x), melding: x, heli });
  }
  return { eenheden: out, meldingen: bij.length };
}

// ------------------------------------------------------------------ helicopters

export function heliImg(h) {
  // Foreign trauma helicopter: only the two known drawings, the yellow one for anything else.
  if (isBuitenland(h)) return asset(`assets/img/lucht_trauma_${h.icoon === "trauma_rood" ? "rood" : "geel"}.png`);
  // A new drawing gets a new file name ("…2"), because images stay cached for 30 days.
  if (h.icoon) return asset(`assets/img/lucht_${h.icoon}${NIEUWE_TEKENING.has(h.icoon) ? "2" : ""}.png`);
  if (h.soort === "trauma") return asset("assets/img/heli_lifeliner.png?v=3");
  return h.type === "A139" || ["zulu24", "zulu25", "zulu26"].includes(h.id) ? asset("assets/img/heli_politie_aw139.png?v=3") + "?v=2" : asset("assets/img/heli_politie.png?v=3");
}
export const vliegtWest = (h) => h.koers != null && !h.op_grond && ((h.koers % 360) + 360) % 360 > 180;
// "Kaart en helikopters" (same choices as the apps), kept in this browser.
const WEERGAVE_KEY = "aalerts.weergave";
export function weergave() {
  const basis = { kleurPerToestel: false, luchtvaart: false, icoon: "normaal", kaart: "licht", prestatie: false };
  try {
    const v = { ...basis, ...JSON.parse(localStorage.getItem(WEERGAVE_KEY) || "{}") };
    if (!["licht", "donker", "auto"].includes(v.kaart)) v.kaart = "licht";
    return v;
  } catch { return basis; }
}
/** Map colours: light (default), dark, or automatic (follows the device). Same choice as in the apps. */
export function kaartKleur(mk) {
  const k = weergave().kaart;
  const donker = k === "donker" || (k === "auto" && matchMedia("(prefers-color-scheme: dark)").matches);
  return donker ? mk.Map.ColorSchemes.Dark : mk.Map.ColorSchemes.Light;
}
/** Keeps maps in automatic mode in step when the device switches between light and dark. */
export function volgKaartKleur(mk, map) {
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => { if (weergave().kaart === "auto") map.colorScheme = kaartKleur(mk); });
}
export function zetWeergave(patch) {
  const v = { ...weergave(), ...patch };
  try { localStorage.setItem(WEERGAVE_KEY, JSON.stringify(v)); } catch {}
  return v;
}
const heliBreedte = () => ({ klein: 60, groot: 108 })[weergave().icoon] || 84;
export const hoogteTekst = (h) => h.op_grond ? "op de grond" : h.hoogte_ft == null ? "–"
  : weergave().luchtvaart ? `${Math.round(h.hoogte_ft / 50) * 50} ft` : `${Math.round((h.hoogte_ft * 0.3048) / 10) * 10} m`;
export const snelheidTekst = (h) => h.snelheid_kt == null ? "–" : weergave().luchtvaart ? `${Math.round(h.snelheid_kt)} kn` : `${Math.round(h.snelheid_kt * 1.852)} km/u`;

/** A large incident (same rule as the apps and the server). */
const GROOT = /\bGRIP\s*[1-5]\b|zeer\s+grote\s+brand|\bgrote\s+brand\b|middel\s*brand|\bopschaling\b|\bramp\b|\bCoPI\b|grootschalig|\bMMA\b|multi\s*trauma/i;
export function isGrootIncident(m) {
  if (Number(m.grip) > 0 || /middel|groot|grip/i.test(m.opschaling || "")) return true; // "klein" is a small fire
  if (GROOT.test([m.title, m.full_melding, m.categorie].filter(Boolean).join(" "))) return true;
  return Array.isArray(m.eenheden) && m.eenheden.length >= 10;
}

/** Rain radar (KNMI) as a MapKit tile overlay; null when the server has no radar. */
export async function radarLaag(mk) {
  try {
    const r = await fetch(`${API}/v1/radar`).then((x) => x.json());
    if (!r?.beschikbaar || !r.tiles) return null;
    const t = r.tiles;
    return new mk.TileOverlay((x, y, z) => t.replace("{z}", z).replace("{x}", x).replace("{y}", y), { minimumZ: 5, maximumZ: 12, opacity: 0.6 });
  } catch { return null; }
}

/** "Klopt deze melding niet?" – null when sent, otherwise the error text. */
export async function meldingFeedback(guid, body) {
  try {
    const r = await fetch(`${API}/v1/meldingen/${encodeURIComponent(guid)}/feedback`, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ ...body, platform: "web" }) });
    if (r.ok) return null;
    const j = await r.json().catch(() => ({}));
    return j.error || `Fout ${r.status}`;
  } catch (e) { return "Geen verbinding"; }
}

export function heliInfo(h) {
  const hoogte = hoogteTekst(h);
  const snelheid = snelheidTekst(h);
  const soort = h.medic ? "Ambulancehelikopter" : isBuitenland(h) ? "Buitenlandse traumaheli" : h.soort === "trauma" ? "Traumahelikopter"
    : h.soort === "politie" ? "Politiehelikopter" : h.soort === "kustwacht" ? "Kustwacht"
    : h.soort === "defensie" ? "Defensie" : h.soort === "navo" ? "NAVO" : h.soort === "kmar" ? "Marechaussee" : "Overheidsluchtvaart";
  const stale = h.verouderd || Date.now() - new Date(h.gezien).getTime() > 90_000;
  return stale ? `${soort} · laatst gezien ${fmtTime(new Date(h.gezien))} · geen live positie`
    : `${soort} · ${hoogte} · ${snelheid}`;
}

/** MapKit JS annotation for a helicopter (side view, mirrored when flying west). */
export function heliAnnotation(mk, h, { naam = true } = {}) {
  const factory = () => {
    const el = document.createElement("div");
    el.className = "heli-marker";
    // Sizes inline so the drawing never shows at its full size (also with an old stylesheet in the cache).
    const b = heliBreedte();
    el.style.cssText = `display:grid;justify-items:center;gap:2px;width:${b + 12}px;transform:translateY(-50%)${Date.now() - new Date(h.gezien).getTime() > 60_000 ? ";opacity:.5;filter:grayscale(.8)" : ""}`;
    el.innerHTML = `<img src="${heliImg(h)}" alt="" width="${b}" style="width:${b}px;height:auto;display:block;filter:drop-shadow(0 3px 4px rgba(0,0,0,.35));${vliegtWest(h) ? "transform:scaleX(-1)" : ""}">`
      + (naam ? `<span style="font-size:11px;font-weight:700;padding:1px 6px;border-radius:8px;background:rgba(255,255,255,.9);color:#111;white-space:nowrap">${esc(h.naam)}</span>` : "");
    el.title = h.verouderd ? `${h.naam} · Laatst gezien om ${fmtTime(new Date(h.gezien))} (geen live positie)` : `${h.naam} · ${heliInfo(h)}`;
    return el;
  };
  return new mk.Annotation(new mk.Coordinate(h.lat, h.lon), factory, { calloutEnabled: false, title: h.naam, anchorOffset: new DOMPoint(0, 0) });
}

/** MapKit JS annotation for an NL-Alert or Burgernet warning. */
export function warnAnnotation(mk, w, onSelect) {
  const factory = () => {
    const el = document.createElement("div");
    el.className = "mk-marker mk-rond warn-marker";
    if (isBeeindigd(w)) el.style.cssText = "opacity:.6;filter:grayscale(1)";
    el.innerHTML = `<img src="${asset(`assets/img/rond_${w.bron}.png`)}" alt="">`;
    return el;
  };
  const a = new mk.Annotation(new mk.Coordinate(w.lat, w.lon), factory, { calloutEnabled: false, title: w.titel, anchorOffset: new DOMPoint(0, 0) });
  if (onSelect) a.addEventListener("select", () => onSelect(w));
  return a;
}

export function warnOverlays(mk, w) {
  return wRings(w).map((ring) => new mk.PolygonOverlay(ring.map(([lat, lon]) => new mk.Coordinate(lat, lon)), {
    style: new mk.Style({ fillColor: wKleur(w), fillOpacity: 0.2, strokeColor: wKleur(w), lineWidth: 2 }),
  }));
}

/** Figures of one station: call-outs (an incident counts once), per hour and per day, vehicles and capcodes. */
export async function fetchPost(id) {
  try {
    const r = await fetch(`${API}/v1/posten/${encodeURIComponent(id)}`, { signal: AbortSignal.timeout(10_000) });
    return r.ok ? await r.json() : null;
  } catch { return null; }
}
/** What the apps and the site ask at start-up: { min_build, mededeling: { id, titel, tekst } | null }. */
export async function fetchApp() {
  try {
    const r = await fetch(`${API}/v1/app`, { signal: AbortSignal.timeout(10_000) });
    return r.ok ? await r.json() : {};
  } catch { return {}; }
}

export function kazerneAnnotation(mk, k, color, onClick = null) {
  const factory = () => {
    const el = document.createElement("div");
    el.className = "kazerne-marker";
    el.style.setProperty("--c", color);
    el.style.cssText = "width:28px;height:28px;border-radius:8px;background:#fff;display:grid;place-items:center;box-shadow:0 0 0 2px " + color + ",0 3px 8px rgba(0,0,0,.3)";
    el.innerHTML = `<img src="${asset(`assets/img/icon_${k.soort}.png`)}" alt="" style="width:20px;height:20px;object-fit:contain">`;
    el.title = k.naam;
    if (onClick) { el.style.cursor = "pointer"; el.addEventListener("click", (e) => { e.stopPropagation(); onClick(k); }); }
    return el;
  };
  return new mk.Annotation(new mk.Coordinate(k.lat, k.lon), factory, { calloutEnabled: false, title: k.naam });
}

// ------------------------------------------------------------------ helicopter of an alert (same rules as the apps)

/** Helicopter id named in the call-out: "Traumaheli LifeLiner 3" → "lifeliner3", "Zulu 5" → "zulu05". */
export function heliGenoemd(m) {
  const tekst = [...(m.eenheden || []).map((u) => u.naam || ""), m.full_melding || "", m.title || ""].join(" ");
  const ll = /life\s*liner\s*0?([1-4])/i.exec(tekst);
  if (ll) return `lifeliner${ll[1]}`;
  const z = /zulu\s*0?(\d{1,2})/i.exec(tekst);
  return z ? `zulu${z[1].padStart(2, "0")}` : null;
}
export const heliNaam = (id) => id.replace(/^lifeliner/, "Lifeliner ").replace(/^zulu/, "Zulu ");
export const heliRelevant = (m) => m.dienst === "traumaheli" || m.dienst === "lifeliner" || heliGenoemd(m) != null;
/** The named helicopter, or for a trauma alert without a number the closest trauma helicopter in the air. */
export function heliVoor(m, helis) {
  const id = heliGenoemd(m);
  if (id) return helis.find((h) => h.id === id) || null;
  if (!heliRelevant(m) || m.lat == null) return null;
  const best = helis.filter((h) => h.soort === "trauma" && !h.medic).sort((a, b) => distanceKm(a, m) - distanceKm(b, m))[0];
  return best && distanceKm(best, m) < 120 ? best : null;
}

// ------------------------------------------------------------------ route trail, flights and smooth movement

/** Trail of one helicopter: scope "vlucht" (this flight), "kort" (30 min) or "lang" (2 hours). Points old → new. */
export async function fetchSpoor(id, scope = "vlucht") {
  try {
    const r = await fetch(`${API}/v1/helikopters/${encodeURIComponent(id)}/spoor?scope=${scope}`, { signal: AbortSignal.timeout(10_000) });
    return r.ok ? (await r.json()).punten || [] : [];
  } catch { return []; }
}
/** The same trail with everything around it: { punten, plaatsen (newest first), vlucht }. */
export async function fetchSpoorVol(id, scope = "vlucht") {
  try {
    const r = await fetch(`${API}/v1/helikopters/${encodeURIComponent(id)}/spoor?scope=${scope}`, { signal: AbortSignal.timeout(10_000) });
    const j = r.ok ? await r.json() : {};
    return { punten: j.punten || [], plaatsen: j.plaatsen || [], vlucht: j.vlucht || null };
  } catch { return { punten: [], plaatsen: [], vlucht: null }; }
}
/** Building facts from the BAG for an alert at an address with a house number: { bouwjaar, gebruik[], adressen } or null. */
export async function fetchPand(guid) {
  try {
    const r = await fetch(`${API}/v1/meldingen/${encodeURIComponent(guid)}/pand`, { signal: AbortSignal.timeout(12_000) });
    return r.ok ? (await r.json()).pand || null : null;
  } catch { return null; }
}
/** "Bouwjaar 1966 · Winkel, Wonen · 3 adressen" */
export function pandTekst(p) {
  return [p.bouwjaar ? `Bouwjaar ${p.bouwjaar}` : null, (p.gebruik || []).join(", ") || null, p.adressen > 1 ? `${p.adressen} adressen` : null].filter(Boolean).join(" · ");
}
/** "25 min in de lucht" / "1 u 05 min in de lucht" */
export function inDeLucht(min) {
  if (!(min >= 1)) return "Net opgestegen";
  return `${min < 60 ? `${Math.round(min)} min` : `${Math.floor(min / 60)} u ${String(Math.round(min % 60)).padStart(2, "0")} min`} in de lucht`;
}
/** Status of all known aircraft and weather that limits flying: { toestellen, weer } or null. */
export async function fetchHeliStatus() {
  try {
    const r = await fetch(`${API}/v1/helikopters/status`, { signal: AbortSignal.timeout(10_000) });
    return r.ok ? await r.json() : null;
  } catch { return null; }
}
/** "Klopt dit toestel niet?": sends a note about an aircraft to the makers. True when it arrived. */
export async function meldToestel(id, toelichting) {
  try {
    const r = await fetch(`${API}/v1/helikopters/${encodeURIComponent(id)}/melden`, { method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ toelichting, platform: "web" }), signal: AbortSignal.timeout(10_000) });
    return r.ok;
  } catch { return false; }
}
export async function fetchVluchten(id) {
  try {
    const r = await fetch(`${API}/v1/helikopters/${encodeURIComponent(id)}/vluchten`, { signal: AbortSignal.timeout(10_000) });
    return r.ok ? (await r.json()).vluchten || [] : [];
  } catch { return []; }
}

/** Dead reckoning: position now from the last fix, speed and heading (at most 90 s ahead, never on the ground). */
export function geschat(h, now = Date.now()) {
  if (h.op_grond || h.verouderd || now - new Date(h.gezien).getTime() > 90_000 ||
      !(h.snelheid_kt > 20) || h.koers == null) return { lat: h.lat, lon: h.lon };
  const dt = Math.min(Math.max((now - new Date(h.gezien).getTime()) / 1000, 0), 90);
  const km = (h.snelheid_kt * 1.852 * dt) / 3600;
  const rad = (h.koers * Math.PI) / 180;
  return { lat: h.lat + (km * Math.cos(rad)) / 110.574, lon: h.lon + (km * Math.sin(rad)) / (111.32 * Math.cos((h.lat * Math.PI) / 180)) };
}

const PALET = { lifeliner1: "#E11D48", lifeliner2: "#F59E0B", lifeliner3: "#16A34A", lifeliner4: "#7C3AED", lifeliner5: "#0891B2" };
const BLAUW = ["#1D4ED8", "#0EA5E9", "#4F46E5", "#0284C7", "#2563EB", "#6366F1"];
/** Route colour: purple (Lifeliner) and police blue, or a colour per helicopter ("Eigen kleur per helikopter"). */
export const heliKleur = (h) => weergave().kleurPerToestel
  ? PALET[h.id] || BLAUW[(Number(String(h.id).replace(/\D/g, "")) || 0) % BLAUW.length]
  : (h.soort === "trauma" || isBuitenland(h) ? "#9333EA" : "#15428B");

/** MapKit JS line for a trail (thinned out to ~400 points), ending at the live position. */
export function spoorOverlay(mk, punten, h, now = Date.now(), { kleur, live = true, breedte = 4, opacity = 0.9 } = {}) {
  const step = Math.max(1, Math.floor(punten.length / 400));
  const pts = punten.filter((_, i) => i % step === 0 || i === punten.length - 1).map((p) => [p.lat, p.lon]);
  if (h && live) { const g = geschat(h, now); pts.push([g.lat, g.lon]); }
  if (pts.length < 2) return null;
  return new mk.PolylineOverlay(pts.map(([la, lo]) => new mk.Coordinate(la, lo)), {
    style: new mk.Style({ strokeColor: kleur || (h ? heliKleur(h) : "#9333EA"), lineWidth: breedte, lineCap: "round", lineJoin: "round", strokeOpacity: opacity }),
  });
}

/** "14:02 – 14:31 · 29 min · 48 km", or "14:02 – nog in de lucht". */
export function vluchtTekst(v) {
  const s = fmtTime(new Date(v.start));
  const tijd = v.onderweg ? `${s} – nog in de lucht` : `${s} – ${fmtTime(new Date(v.einde))}`;
  return `${tijd} · ${v.duur_min} min · ${Math.round(v.afstand_km)} km`;
}

/**
 * Keeps one MapKit annotation per helicopter and moves it smoothly (dead reckoning every second) instead of
 * redrawing all markers. update(list) after every fetch; stop() when the map goes away.
 */
// `gekozen` (optional) gives the id of the chosen aircraft: then only that one shows its name under the drawing.
export function heliLaag(mk, map, { onSelect, gekozen } = {}) {
  const anns = new Map();
  let list = [];
  const timer = setInterval(() => {
    if (weergave().prestatie) return;
    const now = Date.now();
    for (const h of list) { const a = anns.get(h.id); if (a && !h.op_grond) { const g = geschat(h, now); a.coordinate = new mk.Coordinate(g.lat, g.lon); } }
  }, 1000);
  return {
    update(next) {
      list = next || [];
      const ids = new Set(list.map((h) => h.id));
      for (const [id, a] of anns) if (!ids.has(id)) { map.removeAnnotation(a); anns.delete(id); }
      for (const h of list) {
        const old = anns.get(h.id);
        // Flip direction / name changes: replace the marker; otherwise only move it.
        const metNaam = gekozen ? gekozen() === h.id : true;
        if (old && old._west === vliegtWest(h) && old._naam === metNaam) { const g = geschat(h); old.coordinate = new mk.Coordinate(g.lat, g.lon); continue; }
        if (old) map.removeAnnotation(old);
        const a = heliAnnotation(mk, { ...h, ...geschat(h) }, { naam: metNaam });
        a._west = vliegtWest(h);
        a._naam = metNaam;
        a._heli = true;
        if (onSelect) a.addEventListener("select", () => onSelect(h.id));
        anns.set(h.id, a);
        map.addAnnotation(a);
      }
    },
    current: (id) => list.find((h) => h.id === id),
    clear() { for (const a of anns.values()) map.removeAnnotation(a); anns.clear(); list = []; },
    stop() { clearInterval(timer); this.clear(); },
  };
}

let werkgebiedCache = null;
/** Dashed border of the municipality (working area). */
export async function werkgebiedLijnen(mk, kleur = "#DC2626") {
  if (!werkgebiedCache) werkgebiedCache = fetch(asset("assets/werkgebied.json")).then((r) => r.json()).catch(() => ({ gebied: [] }));
  const { gebied = [] } = await werkgebiedCache;
  return gebied.map((ring) => new mk.PolylineOverlay([...ring, ring[0]].map(([lon, lat]) => new mk.Coordinate(lat, lon)),
    { style: new mk.Style({ strokeColor: kleur, strokeOpacity: 0.8, lineWidth: 2.5, lineDash: [10, 6] }) }));
}

// ------------------------------------------------------------------ traffic (NDW) and fixed speed cameras (OSM)

const VERKEER_KLEUR = { ongeval: "#E3001B", afsluiting: "#C4001A", file: "#B0002E", pech: "#F08C00", werk: "#F5B400" };
export const VERKEER_SOORT = { ongeval: "Ongeval", afsluiting: "Afsluiting", file: "File", pech: "Pech of obstakel", werk: "Werkzaamheden" };
const verkeerCache = {};
/** GET /v1/verkeer, at most once a minute. landelijk: all of the Netherlands (layer "Verkeer NL"), else the region. */
export async function fetchVerkeer(landelijk = false) {
  const k = landelijk ? "nl" : "regio", c = verkeerCache[k];
  if (c && Date.now() - c.at < 60_000) return c.data;
  const data = await fetch(`${API}/v1/verkeer${landelijk ? "?landelijk=1" : ""}`, { signal: AbortSignal.timeout(15_000) }).then((r) => r.json()).catch(() => null);
  if (data) verkeerCache[k] = { at: Date.now(), data };
  return data || c?.data || { items: [], gepland: [], flitsers: [] };
}

// ------------------------------------------------------------------ KNMI codes in all of the Netherlands (map layer only)

let weerNLCache = null;
/** GET /v1/weer/landelijk, at most every 5 minutes: every KNMI warning area of the Netherlands. */
export async function fetchWeerNL() {
  if (weerNLCache && Date.now() - weerNLCache.at < 300_000) return weerNLCache.items;
  const d = await fetch(`${API}/v1/weer/landelijk`, { signal: AbortSignal.timeout(10_000) }).then((r) => r.json()).catch(() => null);
  if (d?.items) weerNLCache = { at: Date.now(), items: d.items };
  return d?.items || weerNLCache?.items || [];
}
/** The area in its code colour (dashed while it is still to come) and a label "Code oranje · Wind" in the middle. */
export function weerNLOverlays(mk, g) {
  const kleur = (CODES[g.niveau] || CODES.yellow)[1], verwacht = g.status === "verwacht";
  return (Array.isArray(g.gebied) ? g.gebied : []).map((r) => new mk.PolygonOverlay(r.map(([lon, lat]) => new mk.Coordinate(lat, lon)), {
    style: new mk.Style({ fillColor: kleur, fillOpacity: verwacht ? 0.08 : 0.16, strokeColor: kleur, lineWidth: 1.5, ...(verwacht ? { lineDash: [6, 4] } : {}) }),
  }));
}
export function weerNLLabel(mk, g) {
  const ring = (g.gebied || []).slice().sort((a, b) => b.length - a.length)[0];
  if (!ring?.length) return null;
  const lat = ring.reduce((s, p) => s + p[1], 0) / ring.length, lon = ring.reduce((s, p) => s + p[0], 0) / ring.length;
  const [code, kleur, op] = CODES[g.niveau] || CODES.yellow;
  const titel = `${code} · ${g.soort}${g.gebied_naam ? ` · ${g.gebied_naam}` : ""}${g.status === "verwacht" ? " (verwacht)" : ""}`;
  return new mk.Annotation(new mk.Coordinate(lat, lon), () => {
    const el = document.createElement("div");
    el.textContent = `${code} · ${g.soort}`;
    el.title = titel;
    el.style.cssText = `background:${kleur};color:${op};font:600 11px/1.2 system-ui,sans-serif;padding:3px 7px;border-radius:99px;white-space:nowrap;box-shadow:0 1px 3px rgba(0,0,0,.3)`;
    return el;
  }, { calloutEnabled: false, title: titel, anchorOffset: new DOMPoint(0, 10) });
}
export const verkeerKleur = (v) => VERKEER_KLEUR[v.soort] || VERKEER_KLEUR.werk;
// ?v=2: the site caches images 30 days; raise when the icons change.
export const verkeerIcon = (soort) => asset(`assets/img/verkeer_${soort}.png?v=2`);
/** "2,4 km · +4 min" */
/** Travel times on the A1 and A50 (field "reistijden" of /v1/verkeer): green without delay, orange up to 5 min, red above. */
export const reistijdKleur = (r) => (r.vertraging_min >= 6 ? "#E3001B" : r.vertraging_min >= 1 ? "#F08C00" : "#1E9E4A");
export const reistijdenSorteer = (l) => [...(l || [])].sort((a, b) => a.weg.length - b.weg.length || a.weg.localeCompare(b.weg) || a.id.localeCompare(b.id));
/** One chip per direction: "A1 → Hengelo 15 min +4 min". */
export function reistijdenHTML(lijst) {
  const l = reistijdenSorteer(lijst);
  if (!l.length) return "";
  return `<span class="rt-kop" aria-hidden="true">⏱</span>` + l.map((r) => {
    const titel = [r.van && r.tot ? `${r.van} – ${r.tot}` : "", r.lengte_km ? `${String(r.lengte_km).replace(".", ",")} km` : "", r.normaal_minuten ? `normaal ${r.normaal_minuten} min` : ""].filter(Boolean).join(" · ");
    return `<span class="rt" style="--rc:${reistijdKleur(r)}" title="${esc(titel)}"><i></i>${esc(r.weg)} → ${esc(r.richting)} <b>${r.minuten} min</b>${r.vertraging_min > 0 ? ` <em>+${r.vertraging_min} min</em>` : ""}</span>`;
  }).join("");
}
export const verkeerFile = (v) => [v.lengte_km ? `${String(v.lengte_km).replace(".", ",")} km` : "", v.vertraging_min ? `+${v.vertraging_min} min` : ""].filter(Boolean).join(" · ");
export function verkeerOverlay(mk, v) {
  if (!Array.isArray(v.lijn) || v.lijn.length < 2) return null;
  return new mk.PolylineOverlay(v.lijn.map(([lon, lat]) => new mk.Coordinate(lat, lon)), {
    style: new mk.Style({ strokeColor: verkeerKleur(v), strokeOpacity: 0.9, lineWidth: v.soort === "file" ? 6 : 4, lineCap: "round", lineJoin: "round",
      ...(v.soort === "afsluiting" ? { lineDash: [6, 5] } : {}) }),
  });
}
// A pin (accident, breakdown, speed camera) stands with its point on the spot (MapKit JS anchors the bottom centre);
// a round icon (closure, jam, roadworks) is centred on the spot.
function iconAnnotation(mk, lat, lon, src, title, size, onSelect, item, pin = false) {
  const h = pin ? Math.round(size * 1.25) : size;
  const a = new mk.Annotation(new mk.Coordinate(lat, lon), () => {
    const el = document.createElement("div");
    el.innerHTML = `<img src="${src}" alt="" style="width:${size}px;height:${h}px;display:block;filter:drop-shadow(0 2px 3px rgba(0,0,0,.35))">`;
    el.title = title;
    return el;
  }, { calloutEnabled: false, title, ...(pin ? {} : { anchorOffset: new DOMPoint(0, size / 2) }) });
  if (onSelect) a.addEventListener("select", () => onSelect(item));
  return a;
}
export const verkeerAnnotation = (mk, v, onSelect) =>
  iconAnnotation(mk, v.lat, v.lon, verkeerIcon(v.soort), [v.kop, v.titel, v.traject].filter(Boolean).join(" · "), 26, onSelect, v, v.soort === "ongeval" || v.soort === "pech");
export const flitserAnnotation = (mk, f, onSelect) =>
  iconAnnotation(mk, f.lat, f.lon, verkeerIcon("flitser"), f.soort === "trajectcontrole" ? "Trajectcontrole" : "Flitser", 24, onSelect, f, true);
const vTijd = (t, opts) => new Date(t).toLocaleString("nl-NL", { timeZone: TZ, ...opts });
const vUur = (t) => vTijd(t, { hour: "2-digit", minute: "2-digit" });
const vDag = (t) => vTijd(t, { weekday: "short", day: "numeric", month: "short" });
/** "do 12 nov 19:00–04:00" (a time slot). */
export const verkeerTijdvak = ([a, e]) => `${vDag(a)} ${vUur(a)}–${vUur(e)}`;
const HINDER = { 1: "weinig hinder", 2: "hinder", 3: "veel hinder" };
/**
 * The lines of a traffic item, like the traffic sites:
 *  kop: "A1 richting Amersfoort" (or the street), wat: "Rijstrook dicht voor werkzaamheden · tussen … en …",
 *  details: ["1 van 2 rijstroken open", "max. 70 km/u", "3,3 km · +7 min"], extra: cause, comments, time slots, end.
 */
export function verkeerRegels(v) {
  const kop = v.kop || v.weg || v.titel;
  const wat = [v.kop || v.weg ? v.titel : null, v.traject, !v.kop && v.plaats ? v.plaats : v.kop && v.plaats && !/^[AN]\d/.test(v.kop) ? v.plaats : null].filter(Boolean).join(" · ");
  const details = [
    verkeerFile(v),
    v.rijstroken?.totaal && v.rijstroken.open < v.rijstroken.totaal ? `${v.rijstroken.open} van ${v.rijstroken.totaal} rijstroken open` : "",
    v.max_snelheid ? `max. ${v.max_snelheid} km/u` : "",
    v.omleiding && v.soort === "afsluiting" ? "omleiding ingesteld" : "",
  ].filter(Boolean);
  const eind = v.einde ? `tot ${vDag(v.einde)} ${vUur(v.einde)}` : "";
  return { kop, wat, details, eind, oorzaak: v.oorzaak || "", toelichting: v.toelichting || [], tijdvakken: v.tijdvakken || [], hinder: HINDER[v.hinder] || "" };
}
/** Panel text of a traffic item (HTML). */
export function verkeerHTML(v) {
  const r = verkeerRegels(v);
  return `<p><img src="${verkeerIcon(v.soort)}" alt="" style="width:20px;height:auto;vertical-align:-4px"> <b style="color:${verkeerKleur(v)}">${esc(VERKEER_SOORT[v.soort] || "")}</b></p>
    ${r.wat ? `<p>${esc(r.wat)}</p>` : ""}
    ${r.details.length ? `<p><b style="color:${verkeerKleur(v)}">${esc(r.details.join(" · "))}</b></p>` : ""}
    ${r.oorzaak ? `<p>${esc(r.oorzaak)}</p>` : ""}${r.toelichting.map((t) => `<p>${esc(t)}</p>`).join("")}
    ${r.tijdvakken.length ? `<p>${esc(r.tijdvakken.map(verkeerTijdvak).join(" · "))}</p>` : ""}
    <p class="hint" style="margin:8px 0 0">${[v.start ? `Sinds ${vDag(v.start)} ${vUur(v.start)}` : "", r.eind, r.hinder, v.bron ? `bron: ${esc(v.bron)} via NDW` : "bron: NDW"].filter(Boolean).join(" · ")}
    ${v.info_url ? ` · <a href="${esc(v.info_url)}" target="_blank" rel="noopener">meer info</a>` : ""}</p>`;
}

// ------------------------------------------------------------------ hospitals, bases, prediction, playback

let locatiesCache = null;
/** Hospitals (emergency department, helipad or trauma centre) and helicopter bases. */
export async function fetchLocaties() {
  locatiesCache ||= fetch(`${API}/v1/locaties`, { signal: AbortSignal.timeout(10_000) }).then((r) => r.json())
    .then((d) => [...(d.bases || []).map((b) => ({ ...b, basis: true })), ...(d.ziekenhuizen || [])]).catch(() => { locatiesCache = null; return []; });
  return locatiesCache;
}
export const locatieIcon = (l) => asset(`assets/img/locatie_${l.basis ? "basis" : l.trauma ? "trauma" : "ziekenhuis"}.png`);
export const locatieSoort = (l) => l.basis ? "Helikopterbasis / vliegveld" : l.trauma ? "Traumacentrum" : l.helipad ? "Ziekenhuis met helipad" : "Ziekenhuis met SEH";
export function locatieAnnotation(mk, l, onSelect) {
  const factory = () => {
    const el = document.createElement("div");
    el.innerHTML = `<img src="${locatieIcon(l)}" alt="" style="width:24px;height:24px;filter:drop-shadow(0 2px 3px rgba(0,0,0,.35))">`;
    el.title = `${l.naam} – ${locatieSoort(l)}`;
    return el;
  };
  const a = new mk.Annotation(new mk.Coordinate(l.lat, l.lon), factory, { calloutEnabled: false, title: l.naam });
  if (onSelect) a.addEventListener("select", () => onSelect(l));
  return a;
}
/** "Waarschijnlijk naar Isala · ± 12 min" */
export const voorspellingTekst = (v) => {
  if (!v) return "";
  const eta = v.eta_min ? ` · ± ${v.eta_min} min` : "";
  if (v.soort === "melding") {
    return `Onderweg naar de melding${v.plaats ? ` in ${capPlaats(v.plaats)}` : ""}${eta}${v.daarna ? ` · daarna waarschijnlijk naar ${v.daarna.naam}` : ""}`;
  }
  return `Waarschijnlijk naar ${v.naam}${eta}`;
};
/** Thin dashed line from the helicopter to where it is probably heading. */
export function voorspellingOverlay(mk, h, now = Date.now()) {
  const v = h?.voorspelling;
  if (!v) return null;
  const g = geschat(h, now);
  return new mk.PolylineOverlay([new mk.Coordinate(g.lat, g.lon), new mk.Coordinate(v.lat, v.lon)],
    { style: new mk.Style({ strokeColor: heliKleur(h), strokeOpacity: 0.7, lineWidth: 2, lineDash: [3, 7], lineCap: "round" }) });
}
/** Playback: interpolated point at fraction f (0..1) of a trail, with the time and the trail up to it. */
export function afspeelPunt(punten, f) {
  if (!punten || punten.length < 2) return null;
  const t0 = Date.parse(punten[0].t), t1 = Date.parse(punten[punten.length - 1].t);
  const t = t0 + (t1 - t0) * f;
  let i = punten.findIndex((p) => Date.parse(p.t) >= t);
  if (i < 0) i = punten.length - 1;
  const b = punten[i], a = punten[Math.max(0, i - 1)];
  const ta = Date.parse(a.t), tb = Date.parse(b.t);
  const k = tb > ta ? (t - ta) / (tb - ta) : 1;
  const p = { lat: a.lat + (b.lat - a.lat) * k, lon: a.lon + (b.lon - a.lon) * k, hoogte_ft: a.hoogte_ft ?? b.hoogte_ft };
  return { ...p, t: new Date(t), gespeeld: [...punten.slice(0, i), p] };
}

// ------------------------------------------------------------------ motorway picture (GET /v1/verkeer/weg)
// Hectometre posts, matrix signs (MSI), text signs (DRIP) and traffic jams along a motorway: same drawing as the
// apps (approved example v6). Signs are MapKit JS annotations with their own element, turned with the road (CSS
// rotate = direction − 90 − map rotation); a jam is a coloured line on the road.

const wegCache = new Map();
/** { bijgewerkt, palen, matrix, tekstborden, file } around a spot ({ lat, lon, r }) or in a box ({ bbox: [minLon, minLat, maxLon, maxLat] }). */
export async function fetchWegBeeld(q) {
  const qs = q.bbox ? `bbox=${q.bbox.map((x) => x.toFixed(4)).join(",")}` : `lat=${q.lat.toFixed(5)}&lon=${q.lon.toFixed(5)}&r=${Math.min(6000, q.r || 3000)}`;
  const c = wegCache.get(qs);
  if (c && Date.now() - c.at < 55_000) return c.data;
  try {
    const r = await fetch(`${API}/v1/verkeer/weg?${qs}`, { signal: AbortSignal.timeout(12_000) });
    if (!r.ok) return null;
    const data = await r.json();
    if (wegCache.size > 40) wegCache.clear();
    wegCache.set(qs, { at: Date.now(), data });
    return data;
  } catch { return null; }
}
/** A text sign shows its lines, or (most of them) only its picture: https://api.a-alerts.nl/v1/verkeer/drip/<id>.png?v=… */
const heeftTekst = (t) => (t.regels || []).length > 0 || Boolean(t.afbeelding);
const dripSrc = (u) => (String(u).startsWith("/") ? API + u : String(u));
/** Black DRIP panel: amber lines, or the picture of the sign when there are no lines. */
function dripHTML(t, groot = false) {
  if (!(t.regels || []).length && t.afbeelding) {
    const b = groot ? 192 : 54;
    return `<div class="weg-drip weg-drip-img"><img src="${esc(dripSrc(t.afbeelding))}" alt="Tekstbord" width="${b}" height="${Math.round(b * 2 / 3)}"></div>`;
  }
  return `<div class="weg-drip">${(t.regels || []).slice(0, groot ? 8 : 4).map((r) => `<span>${esc(r)}</span>`).join("")}</div>`;
}
const wegKm = (km) => (Number(km) || 0).toFixed(1).replace(".", ",");
const isLi = (z) => String(z || "").toLowerCase().startsWith("l");
/** Nothing active (any more): no posts, no matrix sign with a picture, no text, no jam. */
export const wegLeeg = (w) => !w || (!(w.palen || []).length && !(w.matrix || []).some((m) => (m.rijstroken || []).some((r) => r.beeld !== "leeg"))
  && !(w.tekstborden || []).some(heeftTekst) && !(w.file || []).some((f) => (f.lijn || []).length > 1));
/** Is something of the motorway within [km] of this spot (alert within 300 m of a motorway)? */
export function wegDichtBij(w, lat, lon, km = 0.3) {
  if (!w) return false;
  const bij = (a, b) => distanceKm({ lat: a, lon: b }, { lat, lon }) < km;
  return (w.palen || []).some((p) => bij(p.lat, p.lon)) || (w.matrix || []).some((p) => bij(p.lat, p.lon))
    || (w.tekstborden || []).some((p) => bij(p.lat, p.lon)) || (w.file || []).some((f) => (f.lijn || []).some(([a, b]) => bij(a, b)));
}

/** The green hectometre sign (85×115, on the map 34×46): red label with the road, km in a white box, Li/Re; text turned 90°. */
function hectoSVG(weg, km, zijde, b = 34) {
  const kmT = wegKm(km), wegT = esc(weg || "");
  const kmSize = Math.min(30, 87 / (kmT.length * 0.6)), wegSize = Math.min(17, 42 / (Math.max(1, wegT.length) * 0.66));
  const t = (x, y, s, tekst) => `<text x="${x}" y="${y}" transform="rotate(90 ${x} ${y})" font-size="${s.toFixed(1)}" font-weight="700" fill="#fff" text-anchor="middle" dominant-baseline="central" font-family="system-ui,-apple-system,Segoe UI,Roboto,sans-serif">${tekst}</text>`;
  return `<svg class="hm-bord" width="${b}" height="${Math.round(b * 115 / 85)}" viewBox="0 0 85 115" aria-hidden="true">
<rect width="85" height="115" rx="9" fill="#1F6E3B"/><rect x="3.5" y="3.5" width="78" height="108" rx="6.5" fill="none" stroke="#fff" stroke-opacity=".85" stroke-width="1.5"/>
<rect x="53" y="8" width="25" height="48" rx="3.5" fill="#C8102E"/>${t(65.5, 32, wegSize, wegT)}
<rect x="9" y="9" width="37" height="97" rx="6" fill="none" stroke="#fff" stroke-width="2.5"/>${t(27.5, 57.5, kmSize, kmT)}
${t(65.5, 86, 19, zijde)}</svg>`;
}
/** One lane of a matrix sign: a black square with its picture. */
function strookSVG(r, x, c = 15) {
  const cx = x + c / 2, cy = 2.5 + c / 2, ln = (x1, y1, x2, y2, k, w) => `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${k}" stroke-width="${w}" stroke-linecap="round"/>`;
  let s = `<rect x="${x}" y="2.5" width="${c}" height="${c}" rx="${c * 0.12}" fill="#000"/>`;
  if (r.beeld === "snelheid") {
    if (r.rood) s += `<circle cx="${cx}" cy="${cy}" r="${c * 0.38}" fill="none" stroke="#E5383B" stroke-width="${c * 0.1}"/>`;
    s += `<text x="${cx}" y="${cy}" font-size="${c * ((r.waarde || 0) >= 100 ? 0.34 : 0.42)}" font-weight="700" fill="#fff" text-anchor="middle" dominant-baseline="central" font-family="system-ui,sans-serif">${esc(r.waarde ?? "")}</text>`;
  } else if (r.beeld === "kruis") {
    const d = c * 0.27;
    s += ln(cx - d, cy - d, cx + d, cy + d, "#E5383B", c * 0.13) + ln(cx + d, cy - d, cx - d, cy + d, "#E5383B", c * 0.13);
  } else if (r.beeld === "pijl") {
    const sx = r.pijl === "rechts" ? 1 : -1, d = c * 0.25, bx = cx + sx * d, by = cy + d;
    s += ln(cx - sx * d, cy - d, bx, by, "#fff", c * 0.1) + ln(bx, by, bx - sx * c * 0.2, by, "#fff", c * 0.1) + ln(bx, by, bx, by - c * 0.2, "#fff", c * 0.1);
  } else if (r.beeld === "einde") {
    const d = c * 0.24;
    s += `<circle cx="${cx}" cy="${cy}" r="${c * 0.34}" fill="none" stroke="#fff" stroke-width="${c * 0.06}"/>` + ln(cx + d, cy - d, cx - d, cy + d, "#fff", c * 0.08);
  } else if (r.beeld === "open") {
    const d = c * 0.27;
    s += ln(cx, cy - d, cx, cy + d, "#34C759", c * 0.1) + ln(cx, cy + d, cx - c * 0.17, cy + d - c * 0.17, "#34C759", c * 0.1) + ln(cx, cy + d, cx + c * 0.17, cy + d - c * 0.17, "#34C759", c * 0.1);
  }
  return s;
}
/** Matrix sign (MSI): dark panel, one black square per lane. */
function matrixSVG(m) {
  const st = [...(m.rijstroken || [])].sort((a, b) => a.nr - b.nr), c = 15, g = 2, pad = 2.5;
  const w = pad * 2 + st.length * c + Math.max(0, st.length - 1) * g, h = pad * 2 + c;
  return `<svg class="msi-bord" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" aria-hidden="true"><rect width="${w}" height="${h}" rx="3" fill="#1C1C1E"/>${st.map((r, i) => strookSVG(r, pad + i * (c + g), c)).join("")}</svg>`;
}

/** Ties every matrix sign to the nearest post of the same road and side (within 350 m); the rest stands on its own. */
function koppelMatrix(w) {
  const palen = w.palen || [], bij = new Map(), los = [];
  for (const m of (w.matrix || []).filter((x) => (x.rijstroken || []).some((r) => r.beeld !== "leeg"))) {
    let best = -1, bd = Infinity;
    palen.forEach((p, i) => {
      if (bij.has(i) || isLi(p.zijde) !== isLi(m.zijde) || (m.weg && p.weg && p.weg.toUpperCase() !== m.weg.toUpperCase())) return;
      const d = distanceKm(p, m);
      if (d < bd) { bd = d; best = i; }
    });
    if (best >= 0 && bd < 0.35) bij.set(best, m); else los.push(m);
  }
  return { bij, los };
}

const wegTijd = (w) => (w?.bijgewerkt ? fmtTime(new Date(w.bijgewerkt)) : "");
/** The text of a tapped sign or jam: "Matrixbord A31 Re 31,5 · rijstrook 1 t/m 3 · 20:01" … */
export function wegKeuzeTekst(k) {
  if (k.soort === "matrix") {
    const m = k.item, nrs = (m.rijstroken || []).map((r) => r.nr).filter((n) => n > 0);
    const stroken = !nrs.length ? "" : nrs.length === 1 ? `rijstrook ${nrs[0]}` : `rijstrook ${Math.min(...nrs)} t/m ${Math.max(...nrs)}`;
    const beeld = (r) => r.beeld === "snelheid" ? `${r.waarde ?? ""} km/u${r.rood ? " (verplicht)" : " (advies)"}` : r.beeld === "kruis" ? "dicht"
      : r.beeld === "pijl" ? `dicht verderop, uitwijken naar ${r.pijl === "rechts" ? "rechts" : "links"}` : r.beeld === "einde" ? "einde beperking" : r.beeld === "open" ? "open" : "leeg";
    return { titel: [`Matrixbord ${[m.weg, m.zijde, wegKm(m.km)].filter(Boolean).join(" ")}`, stroken, k.tijd].filter(Boolean).join(" · "),
      regels: [...(m.rijstroken || [])].sort((a, b) => a.nr - b.nr).map((r) => `Rijstrook ${r.nr}: ${beeld(r)}`) };
  }
  if (k.soort === "tekst") {
    const t = k.item;
    return { titel: `Tekstbord${t.weg ? ` ${t.weg}` : ""}${t.zijde ? ` ${t.zijde}` : ""}${t.km != null ? ` ${wegKm(t.km)}` : ""}`, drip: t.regels || [], bord: t, regels: [k.tijd].filter(Boolean), afbeelding: t.afbeelding };
  }
  if (k.soort === "file") {
    const f = k.item;
    return { titel: [`File ${f.weg} ${f.zijde}`, f.niveau === "stilstaand" ? "stilstaand verkeer" : "langzaam rijdend verkeer",
      f.snelheid != null ? `gem. ${f.snelheid} km/u` : "", f.lengte != null ? `${Number.isInteger(f.lengte) ? f.lengte : wegKm(f.lengte)} km` : ""].filter(Boolean).join(" · "),
      kleur: f.niveau === "stilstaand" ? "#E5383B" : "#FF9500", regels: [] };
  }
  const p = k.item;
  return { titel: `Hectometerpaal ${p.weg} ${p.zijde} ${wegKm(p.km)}`, regels: [] };
}
/** Body of the info about a tapped sign or jam (without the title). */
export function wegInfoHTML(k) {
  const t = wegKeuzeTekst(k);
  return `${t.bord ? dripHTML(t.bord, true) : ""}
    ${t.regels.map((r) => `<small>${esc(r)}</small>`).join("")}
    <small class="weg-bron">Bron: Rijkswaterstaat via NDW</small>`;
}
/** Title of the info, with the colour of the jam in front of it. */
export const wegInfoTitel = (k) => { const t = wegKeuzeTekst(k); return `${t.kleur ? `<i class="weg-kleur" style="background:${t.kleur}"></i>` : ""}${esc(t.titel)}`; };
/** The info box on a map: what the tapped sign or jam says. [host] is the element around the map. */
export function toonWegInfo(host, k) {
  if (!host) return;
  host.querySelector(".weg-info")?.remove();
  if (!k) return;
  const el = document.createElement("div");
  el.className = "weg-info";
  el.innerHTML = `<button type="button" class="weg-info-x" aria-label="Sluit">✕</button><b>${wegInfoTitel(k)}</b>${wegInfoHTML(k)}`;
  el.querySelector(".weg-info-x").addEventListener("click", (e) => { e.stopPropagation(); el.remove(); });
  for (const ev of ["click", "pointerdown", "mousedown", "touchstart"]) el.addEventListener(ev, (e) => e.stopPropagation());
  host.appendChild(el);
}

/**
 * Layer of the motorway picture on a MapKit JS map. update(data) after every fetch (null/empty = everything gone);
 * the signs turn along with the map. onSelect({ soort, item, tijd }) on a tap.
 */
export function wegBeeldLaag(mk, map, { onSelect } = {}) {
  let anns = [], ovs = [];
  const rotatie = () => Number(map.rotation) || 0;
  const draai = () => { for (const a of anns) if (a._rotor) a._rotor.style.transform = `rotate(${a._rot - rotatie()}deg)`; };
  map.addEventListener("rotation-end", draai);
  map.addEventListener("region-change-end", draai);
  // A tap reaches both the element and MapKit's "select": only once.
  let laatste = 0;
  const kies = (k) => { if (Date.now() - laatste < 400) return; laatste = Date.now(); if (onSelect) onSelect(k); };
  function bord(lat, lon, richting, links, html, keuze) {
    const rot = (((richting || 0) - 90) % 360 + 360) % 360;
    // A zero-size anchor on the spot (= the road); the turning part has its pivot there, the stack of signs stands on
    // the road with its bottom edge (Li, left of the direction of travel) or its top edge (Re).
    const a = new mk.Annotation(new mk.Coordinate(lat, lon), () => {
      const el = document.createElement("div");
      el.className = "weg-anker";
      const rotor = document.createElement("div");
      rotor.className = "weg-rotor";
      rotor.style.transform = `rotate(${rot - rotatie()}deg)`;
      const s = document.createElement("div");
      s.className = `weg-stapel ${links ? "li" : "re"}`;
      s.innerHTML = html;
      s.addEventListener("click", (e) => { e.stopPropagation(); kies(keuze); });
      rotor.appendChild(s);
      el.appendChild(rotor);
      a._rotor = rotor;
      return el;
    }, { calloutEnabled: false, anchorOffset: new DOMPoint(0, 0), title: "" });
    a.addEventListener("select", () => { kies(keuze); try { map.selectedAnnotation = null; } catch {} });
    a._rot = rot;
    a._weg = true;
    return a;
  }
  return {
    update(w) {
      this.clear();
      if (wegLeeg(w)) return;
      const tijd = wegTijd(w);
      for (const f of w.file || []) {
        if (!(f.lijn || []).length || f.lijn.length < 2) continue;
        const o = new mk.PolylineOverlay(f.lijn.map(([la, lo]) => new mk.Coordinate(la, lo)), {
          style: new mk.Style({ strokeColor: f.niveau === "stilstaand" ? "#E5383B" : "#FF9500", strokeOpacity: 0.95, lineWidth: 5, lineCap: "round", lineJoin: "round" }),
        });
        o._weg = true;
        o.addEventListener?.("select", () => kies({ soort: "file", item: f, tijd }));
        ovs.push(o);
      }
      const { bij, los } = koppelMatrix(w);
      (w.palen || []).forEach((p, i) => {
        const m = bij.get(i), links = isLi(p.zijde);
        const hecto = hectoSVG(p.weg, p.km, links ? "Li" : "Re");
        const html = m ? (links ? matrixSVG(m) + hecto : hecto + matrixSVG(m)) : hecto;
        anns.push(bord(p.lat, p.lon, p.richting, links, html, m ? { soort: "matrix", item: m, tijd } : { soort: "paal", item: p, tijd }));
      });
      for (const m of los) {
        const links = isLi(m.zijde);
        anns.push(bord(m.lat, m.lon, m.richting, links, links ? matrixSVG(m) + `<i class="weg-paaltje"></i>` : `<i class="weg-paaltje"></i>` + matrixSVG(m), { soort: "matrix", item: m, tijd }));
      }
      for (const t of (w.tekstborden || []).filter(heeftTekst)) {
        const links = isLi(t.zijde);
        const drip = dripHTML(t);
        anns.push(bord(t.lat, t.lon, t.richting, links, links ? drip + `<i class="weg-paaltje"></i>` : `<i class="weg-paaltje"></i>` + drip, { soort: "tekst", item: t, tijd }));
      }
      if (ovs.length) map.addOverlays(ovs);
      if (anns.length) map.addAnnotations(anns);
    },
    clear() {
      if (anns.length) { try { map.removeAnnotations(anns); } catch {} }
      if (ovs.length) { try { map.removeOverlays(ovs); } catch {} }
      anns = []; ovs = [];
    },
    stop() { this.clear(); map.removeEventListener("rotation-end", draai); map.removeEventListener("region-change-end", draai); },
  };
}
/** Visible box of a MapKit map as [minLon, minLat, maxLon, maxLat] when zoomed in far enough (latitudeDelta < 0.03, at most ~15×15 km); else null. */
export function wegKijkvak(map) {
  const r = map?.region;
  if (!r || r.span.latitudeDelta >= 0.03) return null;
  const c = r.center, dLat = Math.min(r.span.latitudeDelta, 0.135) / 2, dLon = Math.min(r.span.longitudeDelta, 0.22) / 2;
  return [c.longitude - dLon, c.latitude - dLat, c.longitude + dLon, c.latitude + dLat];
}
