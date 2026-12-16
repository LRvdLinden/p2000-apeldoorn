// A-Alerts-beheer (P2000Beheer) web dashboard – talks to the beheer part of the A-Alerts API.
const API = (/^(localhost|127\.)/.test(location.hostname) && new URLSearchParams(location.search).get("api"))
  || "https://api.a-alerts.nl";
// The 26 A-Alerts places (same list as Shared/Werkgebied.json).
const PLAATSEN = ["Apeldoorn", "Beekbergen", "Beemte-Broekland", "Hoenderloo", "Hoog Soeren", "Klarenbeek", "Loenen", "Uddel", "Ugchelen", "Wenum-Wiesel", "Teuge", "Assel", "Engeland", "Gerritsflesch", "Groenendaal", "De Haere", "Hoog Buurlo", "Hooilanden", "De Jonas", "De Krim", "Lieren", "Meerveld", "Nieuw-Milligen", "Oosterhuizen", "Radio Kootwijk", "Woeste Hoeve"];
// Same pager icons as the A-Alerts app (img/icon_*.png).
const icon = (name, alt = "") => `<img class="dicon" src="img/icon_${name}.png" alt="${alt}" width="22" height="22">`;
const DIENST = {
  brandweer: [icon("brandweer", "Brandweer"), "Brandweer", "#E30613"], ambulance: [icon("ambulance", "Ambulance"), "Ambulance", "#F4C400"],
  politie: [icon("politie", "Politie"), "Politie", "#15428B"], traumaheli: [icon("traumaheli", "Traumaheli"), "Traumaheli", "#9333EA"],
};
const PLATFORM = { ios: ["iPhone", "#DC2626"], ipados: ["iPad", "#f97316"], macos: ["Mac", "#3b82f6"], watchos: ["Apple Watch", "#22c55e"], tvos: ["Apple TV", "#9333EA"], android: ["Android", "#14b8a6"] };

const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const store = {
  get: (k) => { try { return localStorage.getItem(k); } catch { return null; } },
  set: (k, v) => { try { v == null ? localStorage.removeItem(k) : localStorage.setItem(k, v); } catch {} },
};
let token = store.get("beheer.token");

function toast(text) {
  const t = $("toast");
  t.textContent = text;
  t.hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => (t.hidden = true), 2600);
}

async function api(method, path, body) {
  const res = await fetch(API + path, {
    method,
    headers: { ...(token ? { authorization: `Bearer ${token}` } : {}), ...(body !== undefined ? { "content-type": "application/json" } : {}) },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  let data = null;
  try { data = await res.json(); } catch {}
  if (res.status === 401 && path !== "/v1/beheer/login") { logout(); throw new Error(data?.error || "Niet ingelogd"); }
  if (!res.ok) throw new Error(data?.error || `Fout ${res.status}`);
  return data;
}

const ago = (iso) => {
  if (!iso) return "nooit";
  const s = Math.round((Date.now() - Date.parse(iso)) / 1000);
  if (s < 60) return "zojuist";
  if (s < 3600) return `${Math.floor(s / 60)} min geleden`;
  if (s < 86400) return `${Math.floor(s / 3600)} uur geleden`;
  return `${Math.floor(s / 86400)} dagen geleden`;
};
const dt = (iso) => new Date(iso).toLocaleString("nl-NL", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });

// ------------------------------------------------------------------ login

function showLogin() { $("login").hidden = false; $("app").hidden = true; $("password").focus(); }
function showApp() { $("login").hidden = true; $("app").hidden = false; $("whoami").textContent = store.get("beheer.user") || ""; route(); }
function logout() { token = null; store.set("beheer.token", null); showLogin(); }

$("loginForm").addEventListener("submit", async (e) => {
  e.preventDefault();
  $("loginBtn").disabled = true;
  $("loginError").hidden = true;
  try {
    const r = await api("POST", "/v1/beheer/login", { user: $("user").value.trim(), password: $("password").value });
    token = r.token;
    store.set("beheer.token", r.token);
    store.set("beheer.user", r.user);
    $("password").value = "";
    showApp();
  } catch (err) {
    $("loginError").textContent = err.message;
    $("loginError").hidden = false;
  } finally {
    $("loginBtn").disabled = false;
  }
});
$("logout").addEventListener("click", logout);

// ------------------------------------------------------------------ routing

const VIEWS = { dashboard: ["Dashboard", dashboard], status: ["Status", statusView], bronnen: ["Bronnen", bronnenView], databronnen: ["Databronnen", databronnen], meldingen: ["Meldingen", meldingen], waarschuwingen: ["Waarschuwingen", waarschuwingen], nieuws: ["Nieuws", nieuws], widgets: ["Widgets", widgets], fouten: ["Gemelde fouten", fouten], toestel: ["Toestel zoeken", toestel], toestellen: ["Alle toestellen", toestellen], push: ["Push", push], teksten: ["Teksten", teksten], instellingen: ["Instellingen", instellingen] };
let current = null, timer = null;

function route() {
  const key = (location.hash || "#dashboard").slice(1).split("/")[0];
  const [title, fn] = VIEWS[key] || VIEWS.dashboard;
  current = fn;
  $("title").textContent = title;
  document.querySelectorAll("#nav a").forEach((a) => a.classList.toggle("on", a.dataset.view === (VIEWS[key] ? key : "dashboard")));
  $("error").hidden = true;
  $("updated").textContent = "";
  clearInterval(timer);
  run();
  if (fn === dashboard || fn === statusView || fn === bronnenView || fn === databronnen) timer = setInterval(run, 60_000);
}
async function run() {
  try { await current($("view")); $("error").hidden = true; }
  catch (err) { $("error").textContent = err.message; $("error").hidden = false; }
}
addEventListener("hashchange", route);
$("refresh").addEventListener("click", run);

// ------------------------------------------------------------------ charts (inline SVG)

function bars(points, key, color, { height = 160 } = {}) {
  const W = 600, H = height, pad = 26, bw = (W - pad) / Math.max(points.length, 1);
  const max = Math.max(1, ...points.map((p) => p[key]));
  let out = "";
  points.forEach((p, i) => {
    const h = (p[key] / max) * (H - 30);
    out += `<rect x="${pad + i * bw + 1.5}" y="${H - 18 - h}" width="${Math.max(bw - 3, 1)}" height="${h}" rx="2.5" fill="${color}"><title>${p.day}: ${p[key]}</title></rect>`;
  });
  const labels = points.map((p, i) => (i % 7 === 0 || i === points.length - 1)
    ? `<text x="${pad + i * bw + bw / 2}" y="${H - 4}" text-anchor="middle">${new Date(p.day).toLocaleDateString("nl-NL", { day: "numeric", month: "short" })}</text>` : "").join("");
  const grid = [0.5, 1].map((k) => `<line class="grid" x1="${pad}" x2="${W}" y1="${H - 18 - k * (H - 30)}" y2="${H - 18 - k * (H - 30)}"/><text x="0" y="${H - 15 - k * (H - 30)}">${Math.round(max * k)}</text>`).join("");
  return `<svg class="chart" viewBox="0 0 ${W} ${H}">${grid}${out}${labels}</svg>`;
}

function line(points, key, color, extra) {
  const W = 600, H = 160, pad = 26, step = (W - pad) / Math.max(points.length - 1, 1);
  const max = Math.max(1, ...points.map((p) => p[key]), ...(extra ? extra.points.map((p) => p[extra.key]) : []));
  const y = (v) => H - 18 - (v / max) * (H - 30);
  const path = points.map((p, i) => `${i ? "L" : "M"}${pad + i * step},${y(p[key])}`).join(" ");
  const area = `${path} L${pad + (points.length - 1) * step},${H - 18} L${pad},${H - 18} Z`;
  const extraBars = extra ? extra.points.map((p, i) => {
    const h = (p[extra.key] / max) * (H - 30);
    return h ? `<rect x="${pad + i * step - 3}" y="${H - 18 - h}" width="6" height="${h}" rx="2" fill="${extra.color}"><title>${p.day}: ${p[extra.key]} nieuw</title></rect>` : "";
  }).join("") : "";
  const labels = points.map((p, i) => (i % 7 === 0 || i === points.length - 1)
    ? `<text x="${pad + i * step}" y="${H - 4}" text-anchor="middle">${new Date(p.day).toLocaleDateString("nl-NL", { day: "numeric", month: "short" })}</text>` : "").join("");
  const grid = [0.5, 1].map((k) => `<line class="grid" x1="${pad}" x2="${W}" y1="${y(max * k)}" y2="${y(max * k)}"/><text x="0" y="${y(max * k) + 3}">${Math.round(max * k)}</text>`).join("");
  return `<svg class="chart" viewBox="0 0 ${W} ${H}">${grid}<path d="${area}" fill="${color}" opacity=".15"/>${extraBars}<path d="${path}" fill="none" stroke="${color}" stroke-width="2.5" stroke-linejoin="round"/>${labels}</svg>`;
}

function donut(parts, center) {
  const total = parts.reduce((a, p) => a + p.n, 0) || 1;
  let a0 = -Math.PI / 2, segs = "";
  const R = 52, r = 34;
  for (const p of parts) {
    if (!p.n) continue;
    const a1 = a0 + (p.n / total) * Math.PI * 2 - (parts.filter((x) => x.n).length > 1 ? 0.03 : 0);
    const large = a1 - a0 > Math.PI ? 1 : 0;
    const pt = (ang, rad) => `${60 + rad * Math.cos(ang)},${60 + rad * Math.sin(ang)}`;
    segs += p.n === total
      ? `<circle cx="60" cy="60" r="${(R + r) / 2}" fill="none" stroke="${p.color}" stroke-width="${R - r}"/>`
      : `<path d="M${pt(a0, R)} A${R},${R} 0 ${large} 1 ${pt(a1, R)} L${pt(a1, r)} A${r},${r} 0 ${large} 0 ${pt(a0, r)} Z" fill="${p.color}"/>`;
    a0 = a1 + 0.03;
  }
  return `<svg viewBox="0 0 120 120" width="130" height="130">${segs}<text x="60" y="58" text-anchor="middle" font-size="18" font-weight="800" fill="currentColor">${center[0]}</text><text x="60" y="74" text-anchor="middle" font-size="9" fill="currentColor" opacity=".6">${center[1]}</text></svg>`;
}

// ------------------------------------------------------------------ views

async function dashboard(el) {
  const d = await api("GET", "/v1/beheer/overview");
  $("updated").textContent = `bijgewerkt ${ago(d.generated)}`;
  const s = d.status, a = d.app, w = d.website;
  const fresh = (iso) => iso && Date.now() - Date.parse(iso) < 5 * 60_000;
  const status = (ok, title, detail) => `<div class="row"><span class="${ok ? "ok" : "warn"}">${ok ? "●" : "▲"}</span><div class="grow"><b>${esc(title)}</b><br><small>${esc(detail)}</small></div></div>`;
  const pct = a.actief ? Math.round((a.appleLogin.ja / a.actief) * 100) : 0;
  const pages = { "/": "Homepage", "/pager/": "Live pager", "/android/": "Android-download", "/info/": "Privacy / voorwaarden", "/melding/": "Oude meldinglinks" };

  el.innerHTML = `
  <div class="kpis">
    <div class="kpi"><i>📱</i><b>${a.actief}</b><span>Actieve app-gebruikers</span><small>laatste 30 dagen · ${a.totaal} totaal</small></div>
    <div class="kpi"><i>👤</i><b>${a.appleLogin.ja}</b><span>Ingelogd met Apple</span><small>${a.appleLogin.nee} zonder login</small></div>
    <div class="kpi"><i>🔔</i><b>${a.push.toestellen}</b><span>Pushmeldingen aan</span><small>toestellen geregistreerd</small></div>
    <div class="kpi"><i>🌐</i><b>${w.vandaag}</b><span>Websitebezoekers vandaag</span><small>gisteren ${w.gisteren} · 30 dagen ${w.bezoeken30}</small></div>
    <div class="kpi"><i>🚨</i><b>${d.meldingen.vandaag}</b><span>Meldingen vandaag</span><small>gisteren ${d.meldingen.gisteren}</small></div>
  </div>
  <div class="grid">
    <div class="card"><h2>Status</h2>
      ${status(fresh(s.feed.lastOk), "P2000 (Koyeb-stream)", s.feed.lastError || `laatste bericht ${ago(s.feed.lastOk)}`)}
      ${status(fresh(s.cron), "Achtergrondtaken (api.a-alerts.nl)", ago(s.cron))}
      ${status(s.apns, "Pushmeldingen (APNs)", s.apns ? "sleutel actief" : "sleutel ontbreekt")}
      ${s.fcm === undefined ? "" : status(s.fcm, "Android-push (Firebase)", s.fcm ? "serviceaccount actief" : "FCM_SERVICE_ACCOUNT ontbreekt")}
      ${status(s.weatherkit, "WeatherKit", s.weatherkit ? "actief" : "niet ingesteld")}
      ${status(s.mapkit && s.mapsServer, "Apple Maps", `MapKit JS ${s.mapkit ? "✓" : "✗"} · Server API ${s.mapsServer ? "✓" : "✗"}`)}
      <p class="muted" style="font-size:.8rem;margin:8px 0 0">${s.meldingenInDatabase} meldingen in de database${s.outbox ? ` · ${s.outbox} pushes in de wachtrij` : ""}</p>
    </div>
    <div class="card"><h2>Inloggen met Apple</h2>
      ${a.actief ? `<div class="donut">${donut([{ n: a.appleLogin.ja, color: "currentColor" }, { n: a.appleLogin.nee, color: "#9ca3af55" }], [`${pct}%`, "met Apple"])}
        <div class="grow">
          <div class="row"><span class="dot" style="background:currentColor"></span><span class="grow">Met Apple</span><b>${a.appleLogin.ja}</b></div>
          <div class="row"><span class="dot" style="background:#9ca3af55"></span><span class="grow">Zonder login</span><b>${a.appleLogin.nee}</b></div>
          <div class="row"><span class="dot" style="background:var(--orange)"></span><span class="grow">Push aan</span><b>${a.push.aan}</b></div>
        </div></div>` : `<p class="muted">Nog geen app-gebruikers. De telling begint vanaf build 6.</p>`}
    </div>
    <div class="card"><h2>Websitebezoekers · 30 dagen</h2>
      ${bars(w.perDag, "bezoekers", "#3b82f6")}
      <p class="muted" style="font-size:.75rem;margin:6px 0 0">Zonder cookies geteld: een bezoeker is één apparaat per dag.</p>
    </div>
    <div class="card"><h2>App-gebruikers per dag</h2>
      ${line(a.actiefPerDag, "n", "#DC2626", { points: a.nieuwPerDag, key: "n", color: "#22c55e" })}
      <div class="legend"><span style="--c:#DC2626">Actief</span><span style="--c:#22c55e">Nieuw geïnstalleerd</span></div>
    </div>
    <div class="card"><h2>Apparaten</h2>
      ${a.platforms.length ? a.platforms.map((p) => {
        const [label, color] = PLATFORM[p.platform] || [p.platform, "#888"];
        return `<div class="row"><span class="dot" style="background:${color}"></span><span class="grow">${esc(label)}</span><b>${p.n}</b></div><div class="bar"><div style="width:${(p.n / Math.max(a.actief, 1)) * 100}%;background:${color}"></div></div>`;
      }).join("") : `<p class="muted">Nog geen gegevens</p>`}
    </div>
    <div class="card"><h2>Versies in gebruik</h2>
      ${a.versies.length ? a.versies.map((v) => `<div class="row"><span class="grow">${esc(v.version || "?")} (${esc(v.build || "?")})</span><b>${v.n}</b></div><div class="bar"><div style="width:${(v.n / Math.max(a.actief, 1)) * 100}%"></div></div>`).join("") : `<p class="muted">Nog geen gegevens</p>`}
    </div>
    <div class="card"><h2>Meldingen vandaag / gisteren</h2>
      ${Object.entries(DIENST).map(([k, [icon, label]]) => `<div class="row"><span>${icon}</span><span class="grow">${label}</span><b>${d.meldingen.perDienst[k] || 0}</b><small>/ ${d.meldingen.perDienstGisteren[k] || 0}</small></div>`).join("")}
    </div>
    <div class="card"><h2>Website</h2>
      <div class="row"><span class="grow">Pagina's vandaag</span><b>${w.paginasVandaag}</b></div>
      ${w.topPaginas.map((p) => `<div class="row"><span class="grow">${esc(pages[p.path] || p.path)}</span><small>${p.n}</small></div>`).join("")}
      ${w.apparaten.length ? `<p class="muted" style="font-size:.85rem">${w.apparaten.map((x) => `${x.device === "mobiel" ? "📱" : x.device === "tablet" ? "📲" : "💻"} ${x.n}`).join(" · ")}</p>` : ""}
    </div>
    <div class="card"><h2>Meest bekeken meldingen</h2>
      ${d.topBekeken.length ? d.topBekeken.map((t) => `<div class="row"><span>${(DIENST[t.dienst] || ["🔔"])[0]}</span><div class="grow"><b style="font-weight:600">${esc(t.title)}</b><br><small>${ago(t.datum_tijd)}</small></div><small>👁 ${t.views}</small></div>`).join("") : `<p class="muted">Nog geen views</p>`}
    </div>
    ${d.android ? androidCard(d.android) : ""}
    ${d.aAlerts ? aAlertsCards(d.aAlerts, status) : ""}
  </div>`;
}

// ------------------------------------------------------------------ Android-app (APK-downloads van a-alerts.nl)

function androidCard(a) {
  return `<div class="card"><h2>Android-app · downloads</h2>
    <div class="row" style="gap:18px">
      <div><b style="font-size:1.6rem">${a.totaal}</b><br><small>Totaal</small></div>
      <div><b style="font-size:1.6rem">${a.dagen30}</b><br><small>30 dagen</small></div>
      <div><b style="font-size:1.6rem">${a.vandaag}</b><br><small>Vandaag</small></div>
    </div>
    ${a.perDag.some((x) => x.n) ? bars(a.perDag, "n", "#14b8a6") : `<p class="muted">Nog geen downloads in de laatste 30 dagen</p>`}
    ${a.perVersie.map((v) => `<div class="row"><span class="grow">${esc(v.version)}</span><b>${v.n}×</b></div>`).join("")}
    <div class="row"><span class="dot" style="background:#14b8a6"></span><span class="grow">Android-installaties (actief 30 dagen)</span><b>${a.actief}</b></div>
    <div class="row"><span class="dot" style="background:#22c55e"></span><span class="grow">Android-toestellen met push</span><b>${a.pushToestellen}</b></div>
    <p class="muted" style="font-size:.75rem;margin:6px 0 0">Een download telt één keer per apparaat per dag, zonder cookies.</p>
  </div>`;
}

// ------------------------------------------------------------------ A-Alerts

const BRON = {
  nlalert: [icon("nlalert", "NL-Alert"), "NL-Alert", "#FFC800"], burgernet: [icon("burgernet", "Burgernet"), "Burgernet", "#0067B1"], knmi: [icon("knmi", "KNMI"), "KNMI", "#3E9FDB"],
  amber: ["🧒", "AMBER Alert", "#EC6E24"], vermistkind: ["🧒", "Vermist Kind Alert", "#1B265E"], kind: ["🧒", "AMBER Alert / Vermist Kind (Burgernet)", "#EC6E24"],
  vnog: ["🛡️", "VNOG-incidenten", "#48277F"],
  helikopters: ["🚁", "Helikopters (adsb.lol)", "#9333EA"],
  verkeer: ["🚧", "Verkeer (NDW, Koyeb)", "#F08C00"],
};
const CODE = { yellow: "Code geel", orange: "Code oranje", red: "Code rood" };
const STATUS = { actief: "Actief", verwacht: "Verwacht", beeindigd: "Beëindigd" };

function aAlertsCards(a, status) {
  const p = a.profielen, wb = a.waarschuwingen.perBron;
  const maxV = Math.max(1, ...Object.values(p.verdeling));
  return `
    <div class="card"><h2>A-Alerts-bronnen</h2>
      ${Object.keys(BRON).map((k) => a.bronnen[k] ? status(!a.bronnen[k].storing, BRON[k][1],
        a.bronnen[k].storing ? (a.bronnen[k].laatsteFout || "geen gegevens") : `${ago(a.bronnen[k].laatstOk)} · ${a.bronnen[k].laatsteStatus || ""}`) : "").join("")}
      ${a.bronnen.vnog?.schakelbaar ? `<label class="chips"><label><input type="checkbox" id="vnogAan" ${a.bronnen.vnog.aan ? "checked" : ""}> VNOG-incidenten ophalen</label></label>
      <p class="muted" style="font-size:.75rem;margin:2px 0 0">Uit: er wordt niets meer opgehaald bij VNOG. Wat er al staat blijft staan.</p>` : ""}
      <p class="muted" style="font-size:.75rem;margin:6px 0 0">Storing = langer dan 30 minuten geen gegevens (pushmelding in de beheer-app).</p>
    </div>
    <div class="card"><h2>Helikopters in de lucht</h2>
      ${a.inDeLucht.length ? a.inDeLucht.map((h) => `<div class="row"><span>🚁</span><span class="grow"><b>${esc(h.naam)}</b></span><small>${h.hoogte_m === 0 ? "op de grond" : h.hoogte_m != null ? `${h.hoogte_m} m` : ""}${h.snelheid_kmh != null ? ` · ${h.snelheid_kmh} km/u` : ""}</small></div>`).join("") : `<p class="muted">Er is nu geen Lifeliner of Zulu in de lucht.</p>`}
    </div>
    <div class="card"><h2>Waarschuwingen · 7 dagen</h2>
      ${["nlalert", "burgernet", "knmi", "amber", "vermistkind", "vnog"].map((k) => `<div class="row"><span>${BRON[k][0]}</span><span class="grow">${BRON[k][1]}</span><b>${wb[k]?.week || 0}</b><small>${wb[k]?.actief || 0} actief</small></div>`).join("")}
      ${a.waarschuwingen.verborgen ? `<p class="muted" style="font-size:.8rem">${a.waarschuwingen.verborgen} verborgen</p>` : ""}
    </div>
    <div class="card"><h2>Notificatieprofielen</h2>
      ${p.metProfielen ? `
        ${[1, 2, 3, 4, 5].map((n) => `<div class="row"><span class="grow">${n} profiel${n > 1 ? "en" : ""}</span><b>${p.verdeling[n] || 0}</b></div><div class="bar"><div style="width:${((p.verdeling[n] || 0) / maxV) * 100}%"></div></div>`).join("")}
        <div class="row"><span class="grow">Toestellen met profielen</span><b>${p.metProfielen}</b></div>
        <div class="row"><span class="grow">Nog zonder profielen (oudere versie)</span><b>${p.zonderProfielen}</b></div>
        <div class="row"><span class="grow">Met eigen tijden</span><b>${p.metTijden}</b></div>
        <div class="row"><span class="grow">Wil NL-Alert / Burgernet</span><b>${p.waarschuwingen.nlalert} / ${p.waarschuwingen.burgernet}</b></div>
        <div class="row"><span class="grow">Wil AMBER Alert / Vermist Kind</span><b>${p.waarschuwingen.amber ?? 0} / ${p.waarschuwingen.vermistkind ?? 0}</b></div>
        <div class="row"><span class="grow">Wil VNOG-incidenten</span><b>${p.waarschuwingen.vnog ?? 0}</b></div>
        <div class="row"><span class="grow">Wil KNMI geel / oranje / rood</span><b>${p.waarschuwingen.knmi.yellow} / ${p.waarschuwingen.knmi.orange} / ${p.waarschuwingen.knmi.red}</b></div>
        ${p.topPlaatsen.length ? `<p class="muted" style="font-size:.8rem;margin:8px 0 2px">Populairste plaatsen</p>${p.topPlaatsen.slice(0, 6).map((x) => `<div class="row"><span class="grow">${esc(x.plaats)}</span><small>${x.n}</small></div>`).join("")}` : ""}
        <p class="muted" style="font-size:.75rem;margin:6px 0 0">Gemiddeld ${p.gemiddeld} profiel per toestel · ${p.pushToestellen} toestellen met push</p>
      ` : `<p class="muted">Nog geen toestellen met profielen. Dat begint bij A-Alerts 1.0.0 (17).</p>`}
    </div>`;
}

// Source switch (VNOG) on the dashboard: saved at once.
document.addEventListener("change", async (e) => {
  if (e.target?.id !== "vnogAan") return;
  try { await api("POST", "/v1/beheer/bronnen/vnog", { aan: e.target.checked }); toast(e.target.checked ? "VNOG staat aan" : "VNOG staat uit"); }
  catch (err) { e.target.checked = !e.target.checked; toast(err.message); }
});

let wBron = "", wStatus = "", wQuery = "";
async function waarschuwingen(el) {
  const qs = new URLSearchParams({ days: "30", ...(wBron ? { bron: wBron } : {}), ...(wStatus ? { status: wStatus } : {}), ...(wQuery ? { q: wQuery } : {}) });
  const list = await api("GET", `/v1/beheer/waarschuwingen?${qs}`);
  const kop = (w) => w.bron === "knmi" ? `${CODE[w.niveau] || "KNMI"} · ${w.soort || ""}` : w.bron === "burgernet" ? `Burgernet · ${w.plaats || "Apeldoorn"}` : w.bron === "amber" ? "AMBER Alert" : w.bron === "vermistkind" ? `Vermist Kind Alert · ${w.plaats || ""}` : w.bron === "vnog" ? `VNOG · ${w.grip ? `GRIP ${w.grip} · ` : ""}${w.plaats || ""}` : "NL-Alert";
  el.innerHTML = `
    <div class="toolbar">
      <input type="search" id="wq" placeholder="Zoek in titel, tekst of plaats" value="${esc(wQuery)}">
      <select id="wb"><option value="">Alle bronnen</option>${["nlalert", "burgernet", "knmi", "amber", "vermistkind", "vnog"].map((b) => `<option value="${b}" ${wBron === b ? "selected" : ""}>${BRON[b][1]}</option>`).join("")}</select>
      <select id="ws"><option value="">Alle statussen</option>${Object.entries(STATUS).map(([k, v]) => `<option value="${k}" ${wStatus === k ? "selected" : ""}>${v}</option>`).join("")}</select>
    </div>
    <div class="list">${list.length ? list.map((w) => `
      <div class="item${w.verborgen ? " hidden" : ""}" data-id="${esc(w.id)}">
        <span class="ico">${BRON[w.bron]?.[0] || "⚠️"}</span>
        <div class="grow" style="flex:1;min-width:0">
          <small>${dt(w.start)} · ${esc(kop(w))}</small>
          <div class="t">${esc(w.titel || "–")}</div>
          <div><span class="tag">${STATUS[w.status] || esc(w.status)}</span>${w.verborgen ? `<span class="tag orange">Verborgen</span>` : ""}${w.handmatig_beeindigd ? `<span class="tag blue">Handmatig beëindigd</span>` : ""}</div>
        </div>
      </div>`).join("") : `<p class="muted" style="padding:16px">Geen waarschuwingen in de laatste 30 dagen.</p>`}</div>
    <p class="muted" style="font-size:.8rem">Verbergen haalt een waarschuwing weg uit de apps en de website. Beëindigen zet hem op beëindigd als de bron dat niet zelf doet. De brongegevens blijven ongewijzigd.</p>`;
  let t;
  $("wq").addEventListener("input", (e) => { clearTimeout(t); t = setTimeout(() => { wQuery = e.target.value.trim(); run(); }, 350); });
  $("wb").addEventListener("change", (e) => { wBron = e.target.value; run(); });
  $("ws").addEventListener("change", (e) => { wStatus = e.target.value; run(); });
  el.querySelectorAll(".item").forEach((row) => row.addEventListener("click", () => editWaarschuwing(list.find((w) => w.id === row.dataset.id))));
}

function editWaarschuwing(w) {
  openModal(`
    <h2>${esc(BRON[w.bron]?.[1] || w.bron)}</h2>
    <p class="muted">${STATUS[w.status] || esc(w.status)} · ${dt(w.start)}${w.einde ? ` – ${dt(w.einde)}` : ""}${w.plaats ? ` · ${esc(w.plaats)}` : ""}</p>
    <p><b>${esc(w.titel || "–")}</b></p>
    ${w.tekst && w.tekst !== w.titel ? `<p style="white-space:pre-wrap">${esc(w.tekst)}</p>` : ""}
    ${w.link ? `<p><a href="${esc(w.link)}" target="_blank" rel="noopener">Bekijk bij de bron ↗</a></p>` : ""}
    ${w.bron === "vnog" ? `<div class="card" style="margin:8px 0"><b>Plek op de kaart</b>
      <p class="muted" style="font-size:.8rem;margin:4px 0">${w.lat == null ? "Nu geen marker." : `Nu: ${w.lat}, ${w.lon} · ${w.plek === "p2000" ? "van het gekoppelde P2000-incident" : w.plek === "beheer" ? "door het beheer gezet" : "midden van de straat"}`}${w.straat ? ` · straat: ${esc(w.straat)}` : " · geen straat genoemd"}${w.incident ? ` · incident ${esc(w.incident)}` : ""}</p>
      <select id="vPlek"><option value="">Niets wijzigen</option><option value="melding">Koppelen aan een P2000-melding</option><option value="punt">Zelf een punt opgeven</option><option value="geen">Geen marker tonen</option><option value="auto">Terug naar automatisch</option></select>
      <input id="vMelding" placeholder="Guid van de P2000-melding (staat onderaan de melding in het beheer)" style="display:none;margin-top:6px">
      <input id="vPunt" placeholder="52.2112, 5.9699" style="display:none;margin-top:6px"></div>` : ""}
    <label class="chips"><label><input type="checkbox" id="wHide" ${w.verborgen ? "checked" : ""}> Verbergen in apps en website</label></label>
    <label class="chips"><label><input type="checkbox" id="wEnd" ${w.handmatig_beeindigd ? "checked" : ""}> Handmatig beëindigd</label></label>
    <p class="muted" style="font-size:.8rem">Werkt binnen een minuut in de apps. Zet je het terug, dan geldt weer wat de bron zegt.</p>
    <p class="muted" style="font-size:.75rem">${esc(w.id)}</p>
    <div class="actions"><button class="btn" id="wClose">Annuleren</button><button class="btn primary" id="wSave">Opslaan</button></div>`);
  $("wClose").addEventListener("click", closeModal);
  $("vPlek")?.addEventListener("change", (e) => { $("vMelding").style.display = e.target.value === "melding" ? "" : "none"; $("vPunt").style.display = e.target.value === "punt" ? "" : "none"; });
  $("wSave").addEventListener("click", async () => {
    try {
      // VNOG: the spot or the link with a P2000 incident, corrected by hand.
      const keus = $("vPlek")?.value, plek = {};
      if (keus === "melding") { if (!$("vMelding").value.trim()) throw new Error("Vul de guid van de melding in"); plek.melding = $("vMelding").value.trim(); }
      else if (keus === "punt") {
        const [lat, lon] = $("vPunt").value.split(/[,;\s]+/).map(Number);
        if (!(lat > 50 && lat < 54 && lon > 3 && lon < 8)) throw new Error("Vul een punt in als 52.2112, 5.9699");
        plek.lat = lat; plek.lon = lon;
      } else if (keus === "geen" || keus === "auto") plek.plek = keus;
      await api("PATCH", `/v1/beheer/waarschuwingen/${encodeURIComponent(w.id)}`, { verborgen: $("wHide").checked, beeindigd: $("wEnd").checked, ...plek });
      closeModal();
      toast("Opgeslagen");
      run();
    } catch (err) { toast(err.message); }
  });
}

// ------------------------------------------------------------------ nieuws (tab Nieuws in the apps and on a-alerts.nl)

const N_SOORT = { liveblog: "Meldingen (Burgernet, AMBER, NL-Alert, Vermist Kind)", politie: "Politie", regionaal: "112 Nieuws", weer: "Weer" };
const N_BRON = { burgernet: "Burgernet", amber: "AMBER Alert", vermistkind: "Vermist Kind", vnog: "VNOG", nlalert: "NL-Alert", knmi: "KNMI", politie: "Politie", "112nieuws": "112 Nieuws" };
const N_CAT = { algemeen: "Algemeen", verkeer: "Verkeer", inbraak: "Inbraak", getuigen: "Getuigen gezocht", drugs: "Drugs", brand: "Brand", vermist: "Vermist" };
let nSoort = "";

/** Photo from a file input → JPEG data URL of at most 1600 px (the server takes up to 1.8 MB). */
function fotoNaarData(file) {
  return new Promise((resolve, reject) => {
    if (!file) return resolve(null);
    const img = new Image();
    img.onload = () => {
      const s = Math.min(1, 1600 / Math.max(img.width, img.height));
      const c = document.createElement("canvas");
      c.width = Math.round(img.width * s); c.height = Math.round(img.height * s);
      c.getContext("2d").drawImage(img, 0, 0, c.width, c.height);
      URL.revokeObjectURL(img.src);
      let q = 0.85, data = c.toDataURL("image/jpeg", q);
      while (data.length > 2_300_000 && q > 0.4) { q -= 0.1; data = c.toDataURL("image/jpeg", q); }
      resolve(data);
    };
    img.onerror = () => reject(new Error("Kan deze foto niet lezen"));
    img.src = URL.createObjectURL(file);
  });
}

async function nieuws(el) {
  const list = await api("GET", `/v1/beheer/nieuws?limit=100${nSoort ? `&soort=${nSoort}` : ""}`);
  el.innerHTML = `
    <div class="toolbar">
      <select id="ns"><option value="">Alles</option>${Object.entries(N_SOORT).map(([k, v]) => `<option value="${k}" ${nSoort === k ? "selected" : ""}>${v}</option>`).join("")}</select>
      <button class="btn" id="nStock">Standaardafbeeldingen politie</button>
    </div>
    <div class="list">${list.length ? list.map((x) => `
      <div class="item${x.hidden ? " hidden" : ""}" data-id="${esc(x.id)}">
        <img src="${esc(x.afbeelding)}" alt="" width="96" height="60" style="border-radius:10px;object-fit:cover;flex:none">
        <div class="grow" style="flex:1;min-width:0">
          <small>${dt(x.at)} · ${N_SOORT[x.soort]}${x.soort !== "politie" ? ` · ${N_BRON[x.bron] || esc(x.bron)}` : x.plaats ? ` · ${esc(x.plaats)}` : ""}</small>
          <div class="t">${esc(x.titel)}</div>
          <div>${x.soort === "liveblog" ? `<span class="tag${x.status === "afgerond" ? "" : " blue"}">${x.status === "afgerond" ? "Afgerond" : "Loopt"}</span>` : ""}${x.liveblog ? `<span class="tag red">Liveblog</span>` : ""}${x.aantal ? `<span class="tag">${x.aantal} berichten</span>` : ""}${x.hidden ? `<span class="tag orange">Verborgen</span>` : ""}</div>
        </div>
      </div>`).join("") : `<p class="muted" style="padding:16px">Nog geen nieuws.</p>`}</div>
    <p class="muted" style="font-size:.8rem">Politieberichten komen van politie.nl (tekst met bronvermelding, nooit hun foto's). Liveblogs volgen Burgernet, AMBER Alert en Vermist Kind Alert; met “Bericht toevoegen” vul je ze aan met tekst, foto en link. Na afloop van een kind-alert worden foto's en teksten van het kind automatisch weggehaald.</p>`;
  $("ns").addEventListener("change", (e) => { nSoort = e.target.value; run(); });
  $("nStock").addEventListener("click", stockBeheer);
  el.querySelectorAll(".item").forEach((row) => row.addEventListener("click", () => nieuwsItem(row.dataset.id)));
}

async function nieuwsItem(id) {
  const x = await api("GET", `/v1/beheer/nieuws/${id}`);
  const kindKlaar = ["amber", "vermistkind"].includes(x.bron) && x.status === "afgerond";
  const tl = (x.tijdlijn || []).map((b) => `
    <div class="item" style="cursor:default">
      <div class="grow" style="flex:1;min-width:0">
        <small>${dt(b.at)} · ${b.door === "a-alerts" ? "<b style='color:var(--red)'>A-Alerts</b>" : esc(N_BRON[b.door] || b.door)}</small>
        ${b.titel ? `<div class="t">${esc(b.titel)}</div>` : ""}
        <div style="white-space:pre-wrap">${esc(b.tekst)}</div>
        ${b.foto ? `<img src="${esc(b.foto)}" alt="" style="max-width:220px;border-radius:10px;margin-top:6px">` : ""}
        ${b.url ? `<div><a href="${esc(b.url)}" target="_blank" rel="noopener">${esc(b.url)}</a></div>` : ""}
      </div>
      ${b.door === "a-alerts" && b.id ? `<div style="display:flex;flex-direction:column;gap:6px"><button class="btn" data-edit="${b.id}">Wijzig</button><button class="btn danger" data-del="${b.id}">Verwijder</button></div>` : ""}
    </div>`).join("");
  openModal(`
    <h2>${esc(x.titel)}</h2>
    <p class="muted">${N_SOORT[x.soort]} · ${esc(N_BRON[x.bron] || x.bron)} · ${dt(x.at)}${x.plaats ? ` · ${esc(x.plaats)}` : ""} · <a href="${esc(x.link)}" target="_blank" rel="noopener">Bekijk op a-alerts.nl ↗</a></p>
    <img src="${esc(x.afbeelding)}" alt="" style="width:100%;max-height:220px;object-fit:cover;border-radius:14px">
    <div class="form" style="margin-top:12px">
      <label class="check"><input type="checkbox" id="nHide" ${x.hidden ? "checked" : ""}> Verbergen in de apps en op de website</label>
      ${x.soort === "weer" || x.soort === "liveblog" ? `<label class="check"><input type="checkbox" id="nLive" ${x.liveblog ? "checked" : ""}> Liveblog (label "Liveblog" en "LIVEBLOG" op de afbeelding, in het filter Liveblogs)</label>` : ""}
      ${kindKlaar ? `<p class="muted" style="font-size:.8rem">Deze kind-alert is afgelopen: er kan geen foto meer bij.</p>` : `<label>Eigen afbeelding (vervangt de standaardafbeelding)<input type="file" id="nFoto" accept="image/*"></label>`}
      <div class="actions"><button class="btn" id="nFotoWeg">Eigen afbeelding weghalen</button><button class="btn primary" id="nBewaar">Bewaar</button></div>
    </div>
    <h3 style="margin-top:18px">Bericht toevoegen aan de tijdlijn</h3>
    <form class="form" id="nAdd">
      <label>Kop (optioneel)<input name="titel" maxlength="160"></label>
      <label>Tekst<textarea name="tekst" rows="4" maxlength="4000"></textarea></label>
      <label>Link (https://, optioneel)<input name="url" type="url" placeholder="https://"></label>
      ${kindKlaar ? "" : `<label>Foto (optioneel)<input type="file" name="foto" accept="image/*"></label>`}
      <label class="check"><input type="checkbox" name="push" checked> Pushmelding sturen (${x.soort === "regionaal" ? "naar wie 112 Nieuws aan heeft" : x.soort === "politie" ? "naar wie Politienieuws aan heeft" : "naar wie Liveblogs aan heeft en deze bron volgt"})</label>
      <div class="actions"><button type="submit" class="btn primary">Toevoegen</button></div>
    </form>
    <h3 style="margin-top:18px">Tijdlijn (nieuwste boven)</h3>
    <div class="list">${tl || `<p class="muted" style="padding:12px">Nog geen berichten.</p>`}</div>
    <div class="actions"><button class="btn" id="nClose">Sluiten</button></div>`);
  $("nClose").onclick = () => { closeModal(); run(); };
  $("nBewaar").onclick = async () => {
    try {
      const body = { hidden: $("nHide").checked };
      if ($("nLive")) body.liveblog = $("nLive").checked;
      const f = $("nFoto")?.files?.[0];
      if (f) body.foto = await fotoNaarData(f);
      await api("PATCH", `/v1/beheer/nieuws/${id}`, body);
      toast("Bewaard"); nieuwsItem(id);
    } catch (err) { toast(err.message); }
  };
  $("nFotoWeg").onclick = async () => { try { await api("PATCH", `/v1/beheer/nieuws/${id}`, { foto: null }); toast("Afbeelding weggehaald"); nieuwsItem(id); } catch (err) { toast(err.message); } };
  $("nAdd").onsubmit = async (e) => {
    e.preventDefault();
    const f = new FormData(e.target);
    const btn = e.target.querySelector("button[type=submit]");
    btn.disabled = true;
    try {
      const body = { titel: f.get("titel"), tekst: f.get("tekst"), url: f.get("url"), push: f.get("push") === "on" };
      const file = e.target.querySelector("input[name=foto]")?.files?.[0];
      if (file) body.foto = await fotoNaarData(file);
      const r = await api("POST", `/v1/beheer/nieuws/${id}/updates`, body);
      toast(body.push ? `Toegevoegd · push naar ${r.ontvangers} toestel(len)` : "Toegevoegd");
      nieuwsItem(id);
    } catch (err) { toast(err.message); btn.disabled = false; }
  };
  document.querySelectorAll("[data-del]").forEach((b) => b.onclick = async () => {
    if (!confirm("Dit bericht verwijderen?")) return;
    try { await api("DELETE", `/v1/beheer/nieuws/${id}/updates/${b.dataset.del}`); toast("Verwijderd"); nieuwsItem(id); } catch (err) { toast(err.message); }
  });
  document.querySelectorAll("[data-edit]").forEach((b) => b.onclick = async () => {
    const u = x.tijdlijn.find((t) => String(t.id) === b.dataset.edit);
    const tekst = prompt("Tekst", u?.tekst || "");
    if (tekst === null) return;
    const url = prompt("Link (leeg = geen)", u?.url || "");
    if (url === null) return;
    try { await api("PATCH", `/v1/beheer/nieuws/${id}/updates/${b.dataset.edit}`, { tekst, url }); toast("Gewijzigd"); nieuwsItem(id); } catch (err) { toast(err.message); }
  });
}

async function stockBeheer() {
  const lijst = await api("GET", "/v1/beheer/nieuws/stock");
  openModal(`
    <h2>Standaardafbeeldingen politieberichten</h2>
    <p class="muted" style="font-size:.85rem">Elk politiebericht krijgt de afbeelding van zijn onderwerp. Foto's van politie.nl mogen niet gebruikt worden; kies hier eigen foto's of stockfoto's met een vrije licentie.</p>
    <div class="grid" style="grid-template-columns:repeat(auto-fill,minmax(200px,1fr))">${lijst.map((s) => `
      <div class="card">
        <img src="${esc(s.afbeelding)}" alt="" style="width:100%;aspect-ratio:16/9;object-fit:cover;border-radius:10px">
        <b>${N_CAT[s.categorie] || esc(s.categorie)}</b>${s.eigen ? ` <span class="tag blue">Eigen</span>` : ""}
        <input type="file" accept="image/*" data-cat="${s.categorie}" style="margin-top:6px;max-width:100%">
        ${s.eigen ? `<button class="btn" data-reset="${s.categorie}" style="margin-top:6px">Terug naar standaard</button>` : ""}
      </div>`).join("")}</div>
    <div class="actions"><button class="btn" id="sClose">Sluiten</button></div>`);
  $("sClose").onclick = closeModal;
  document.querySelectorAll("input[data-cat]").forEach((inp) => inp.onchange = async () => {
    try { await api("PUT", "/v1/beheer/nieuws/stock", { [inp.dataset.cat]: await fotoNaarData(inp.files[0]) }); toast("Afbeelding bewaard"); stockBeheer(); } catch (err) { toast(err.message); }
  });
  document.querySelectorAll("[data-reset]").forEach((b) => b.onclick = async () => {
    try { await api("PUT", "/v1/beheer/nieuws/stock", { [b.dataset.reset]: null }); toast("Standaard hersteld"); stockBeheer(); } catch (err) { toast(err.message); }
  });
}

let meldingQuery = "", onlyHidden = false;
async function meldingen(el) {
  const qs = new URLSearchParams({ limit: "300", ...(meldingQuery ? { q: meldingQuery } : {}), ...(onlyHidden ? { hidden: "1" } : {}) });
  const list = await api("GET", `/v1/beheer/meldingen?${qs}`);
  el.innerHTML = `
    <div class="toolbar">
      <input type="search" id="mq" placeholder="Zoek op titel, plaats, straat of capcode" value="${esc(meldingQuery)}">
      <label class="chips"><label><input type="checkbox" id="mh" ${onlyHidden ? "checked" : ""}> Alleen verborgen</label></label>
    </div>
    <div class="list">${list.length ? list.map((m) => `
      <div class="item${m.hidden ? " hidden" : ""}" data-guid="${esc(m.guid)}">
        <span class="ico">${(DIENST[m.dienst] || ["🔔"])[0]}</span>
        <div class="grow" style="flex:1;min-width:0">
          <small>${dt(m.datum_tijd)} · ${esc(m.stad || "")}</small>
          <div class="t">${esc(m.title)}</div>
          <div>${m.prioriteit ? `<span class="tag">${esc(m.prioriteit)}</span>` : ""}${m.hidden ? `<span class="tag orange">Verborgen</span>` : ""}${m.edited && !m.hidden ? `<span class="tag blue">Aangepast</span>` : ""}<small>${esc(m.categorie || "")}</small></div>
        </div>
        <small>${m.views ? `👁 ${m.views}` : ""}</small>
      </div>`).join("") : `<p class="muted" style="padding:16px">Geen meldingen gevonden</p>`}</div>`;
  let t;
  $("mq").addEventListener("input", (e) => { clearTimeout(t); t = setTimeout(() => { meldingQuery = e.target.value.trim(); run(); }, 350); });
  $("mh").addEventListener("change", (e) => { onlyHidden = e.target.checked; run(); });
  el.querySelectorAll(".item").forEach((row) => row.addEventListener("click", () => editMelding(list.find((m) => m.guid === row.dataset.guid))));
}

function openModal(html) { $("modalCard").innerHTML = html; $("modal").hidden = false; }
function closeModal() { $("modal").hidden = true; }
$("modal").addEventListener("click", (e) => { if (e.target === $("modal")) closeModal(); });

function editMelding(m) {
  openModal(`
    <h2>${esc(m.title)}</h2>
    <p class="muted" style="font-size:.85rem">${dt(m.datum_tijd)} · ${esc((DIENST[m.dienst] || [0, "Overig"])[1])} · ${esc(m.stad || "")}${m.capcode ? ` · capcode ${esc(m.capcode)}` : ""}</p>
    <p style="font-family:ui-monospace,monospace;font-size:.8rem" class="muted">${esc(m.full_melding || "")}</p>
    <form class="form" id="mf">
      <label class="check"><input type="checkbox" name="hidden" ${m.hidden ? "checked" : ""}> Verbergen in de app en op de website</label>
      <label>Titel<input name="title" value="${esc(m.title)}"></label>
      <label>Categorie<input name="categorie" value="${esc(m.categorie || "")}"></label>
      <label>Straat / locatie<input name="locatie" value="${esc(m.locatie || "")}"></label>
      <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px">
        <label>Breedtegraad<input name="lat" value="${m.lat ?? ""}"></label>
        <label>Lengtegraad<input name="lon" value="${m.lon ?? ""}"></label>
      </div>
      <div class="actions">
        ${m.edited ? `<button type="button" class="btn danger" id="mreset">Aanpassingen terugdraaien</button>` : ""}
        <button type="button" class="btn" id="mcancel">Annuleer</button>
        <button type="submit" class="btn primary">Bewaar</button>
      </div>
    </form>`);
  $("mcancel").onclick = closeModal;
  if ($("mreset")) $("mreset").onclick = async () => { await api("PATCH", `/v1/beheer/meldingen/${m.guid}`, { reset: true }); closeModal(); toast("Teruggedraaid"); run(); };
  $("mf").onsubmit = async (e) => {
    e.preventDefault();
    const f = new FormData(e.target), change = {};
    const num = (v) => (v === "" ? null : Number(String(v).replace(",", ".")));
    if (f.get("hidden") === "on" !== Boolean(m.hidden)) change.hidden = f.get("hidden") === "on";
    for (const k of ["title", "categorie", "locatie"]) if ((f.get(k) || "").trim() !== (m[k] || "")) change[k] = f.get(k).trim();
    for (const k of ["lat", "lon"]) { const v = num(f.get(k)); if (v !== null && Math.abs(v - (m[k] ?? 0)) > 1e-6) change[k] = v; }
    if (Object.keys(change).length) { await api("PATCH", `/v1/beheer/meldingen/${m.guid}`, change); toast("Bewaard"); }
    closeModal();
    run();
  };
}

// ------------------------------------------------------------------ status (a-alerts.nl/status)

const ST = { ok: ["Werkt", "#16A34A"], warn: ["Verstoord", "#F59E0B"], down: ["Storing", "#DC2626"], maint: ["Onderhoud", "#3B82F6"], geen: ["Geen gegevens", "#9CA3AF"] };
const SOORT = { storing: "Storing", vertraagd: "Verstoord", onderhoud: "Onderhoud" };
const FASEN = { onderzoek: "Onderzoek", oorzaak: "Oorzaak gevonden", herstel: "Herstel", monitoren: "Monitoren", opgelost: "Opgelost", gepland: "Gepland", bezig: "Bezig", afgerond: "Afgerond" };
const stDot = (s) => `<i style="display:inline-block;width:10px;height:10px;border-radius:50%;background:${(ST[s] || ST.geen)[1]}"></i>`;

// Sources of api.a-alerts.nl: state per source, the database and how complete the P2000 alerts of the last 24 hours are.
async function bronnenView(el) {
  const d = await api("GET", "/v1/beheer/bronnen");
  const k = d.p2000.dekking;
  const velden = [["Capcodes", k.capcodes], ["Prioriteit", k.prioriteit], ["Dienst", k.dienst], ["Plaats", k.plaats], ["Regio", k.regio], ["Straat", k.straat], ["Plek op kaart", k.locatie], ["Opschaling", k.opschaling]];
  const max = Math.max(1, ...d.p2000.perUur);
  const kleur = { live: "ok", ok: "ok", overname: "blue", gepland: "blue", uit: "muted" };
  el.innerHTML = `
    <div class="card" style="margin-bottom:16px"><h2>P2000 · ${esc(d.p2000.bron)}</h2>
      <p><b style="font-size:2rem">${k.meldingen}</b> <span class="muted">meldingen in de laatste 24 uur</span></p>
      <div style="display:flex;align-items:flex-end;gap:3px;height:90px" aria-label="Meldingen per uur">${d.p2000.perUur.map((n, i) => `<div title="${23 - i === 0 ? "nu" : `${23 - i} uur geleden`}: ${n}" style="flex:1;background:#DC2626;border-radius:3px 3px 0 0;height:${Math.max(2, Math.round(n / max * 90))}px"></div>`).join("")}</div>
      <small class="muted">24 uur geleden → nu${d.p2000.perBron ? " · " + Object.entries(d.p2000.perBron).map(([b, n]) => `${esc(b)}: ${n}`).join(" · ") : ""}</small>
    </div>
    <div class="card" style="margin-bottom:16px"><h2>Dekking van de velden</h2>
      <div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(120px,1fr));gap:8px">${velden.map(([n, p]) => `<div style="text-align:center;padding:12px;border-radius:10px;background:rgba(37,99,235,${(0.15 + 0.85 * p / 100).toFixed(2)});color:${p >= 50 ? "#fff" : "inherit"}"><b style="font-size:1.2rem">${p}%</b><br><small>${n}</small></div>`).join("")}</div>
      <p class="muted"><small>Aandeel van de meldingen van de laatste 24 uur waarin het veld is ingevuld. Opschaling staat alleen bij meldingen met GRIP of opschaling, dus een laag percentage is normaal.</small></p>
    </div>
    <div class="card" style="margin-bottom:16px"><h2>Bronnen</h2>
      ${d.bronnen.map((b) => `<div class="row" style="align-items:flex-start"><span class="${kleur[b.staat] || "warn"}">●</span><div class="grow"><b>${esc(b.naam)}</b>${b.laatst ? ` <small class="muted">· ${ago(b.laatst)}</small>` : ""}<br><small>${esc(b.detail || "")}</small></div></div>`).join("")}
    </div>
    <div class="card"><h2>Database (MySQL)</h2>
      <div class="row"><span class="${d.database ? "ok" : "warn"}">●</span><div class="grow"><b>Verbinding</b><br><small>${d.database ? "bereikbaar" : "niet bereikbaar"}</small></div></div>
      ${d.tabellen.map((t) => `<div class="row"><div class="grow">${esc(t.label)}</div><b>${t.aantal == null ? "—" : t.aantal.toLocaleString("nl-NL")}</b></div>`).join("")}
    </div>`;
}

// ------------------------------------------------------------------ Databronnen (2.1.1): /v1/admin/… achter de beheer-login
// Every official data source of the statistics and current information, with its sync state and all management actions.
// The API decides the exact fields; everything here is read defensively (missing = "–", never a made-up number).
const ADMIN = "/v1/admin";
const DB_CAT = [
  ["p2000", "P2000", "tegel_p2000.svg"], ["politie", "Politie", "icon_politie.png"], ["brandweer", "Brandweer", "icon_brandweer.png"],
  ["ambulance", "Ambulance", "icon_ambulance.png"], ["helikopters", "Helikopters", "icon_traumaheli.png"],
  ["locaties", "Hulpdienstlocaties", "rond_brandweer.png"], ["veiligheidsregio", "Veiligheidsregio's", "tegel_veiligheidsregios.svg"], ["overig", "Overige", "tegel_p2000.svg"],
];
// Status of a source → [label, colour, kind]. "wacht" = no new publication yet according to the schedule: not an outage.
const DB_ST = {
  ok: ["Werkt", "#16A34A"], operational: ["Werkt", "#16A34A"], live: ["Werkt", "#16A34A"], ongewijzigd: ["Werkt", "#16A34A"],
  degraded: ["Verstoord", "#F59E0B"], warn: ["Verstoord", "#F59E0B"], vertraagd: ["Verstoord", "#F59E0B"],
  partial: ["Gedeeltelijke storing", "#EA580C"], partial_outage: ["Gedeeltelijke storing", "#EA580C"],
  down: ["Storing", "#DC2626"], fout: ["Storing", "#DC2626"], error: ["Storing", "#DC2626"], major_outage: ["Storing", "#DC2626"], storing: ["Storing", "#DC2626"],
  maint: ["Onderhoud", "#3B82F6"], maintenance: ["Onderhoud", "#3B82F6"], onderhoud: ["Onderhoud", "#3B82F6"],
  wacht: ["Wacht op publicatie", "#64748B"], wacht_op_publicatie: ["Wacht op publicatie", "#64748B"], degraded_performance: ["Verstoord", "#F59E0B"],
  onbekend: ["Nog geen gegevens", "#9CA3AF"], gepland: ["Wacht op publicatie", "#64748B"], geen_nieuwe_publicatie: ["Wacht op publicatie", "#64748B"], scheduled: ["Wacht op publicatie", "#64748B"],
  bezig: ["Synchroniseert", "#3B82F6"], sync: ["Synchroniseert", "#3B82F6"],
  uit: ["Uit", "#9CA3AF"], inactief: ["Uit", "#9CA3AF"],
  onbeschikbaar: ["Niet beschikbaar", "#9CA3AF"], niet_beschikbaar: ["Niet beschikbaar", "#9CA3AF"],
};
const DB_TYPE = { api: "API", rss: "RSS", odata: "OData", csv: "CSV", xlsx: "Excel", excel: "Excel", json: "JSON", website: "Website", html: "Website", p2000: "P2000-stroom", adsb: "ADS-B", import: "Handmatige import", geojson: "GeoJSON", wfs: "WFS" };
const DB_INTERVAL = [[5, "Elke 5 minuten"], [15, "Elke 15 minuten"], [60, "Elk uur"], [360, "Elke 6 uur"], [1440, "Dagelijks"], [10080, "Wekelijks"], [43200, "Maandelijks"]];
let dbFilter = "", dbZoek = "", dbCache = [];

const dbLijst = (d) => Array.isArray(d) ? d : (d?.bronnen || d?.sources || d?.items || []);
// A field of the source itself or of its sync state (the API keeps that in "state"); times may be ms since 1970.
const dbV = (b, k) => b[k] ?? b.state?.[k] ?? null;
const dbIso = (v) => v == null || v === "" || v === 0 ? null : typeof v === "number" ? new Date(v < 1e12 ? v * 1000 : v).toISOString() : String(v);
const dbT = (b, k) => dbIso(dbV(b, k));
const dbIntervalMin = (b) => b.interval_min ?? (b.frequentie_s ? Math.round(b.frequentie_s / 60) : null) ?? (typeof b.interval === "number" ? b.interval : null);
const dbFreq = (b) => b.frequentie || (b.frequentie_s ? (DB_INTERVAL.find(([m]) => m * 60 === b.frequentie_s)?.[1] || `elke ${Math.round(b.frequentie_s / 60)} min`) : b.frequentie_s === 0 ? "realtime of op aanvraag" : null);
const dbStatus = (b) => {
  if (b.actief === false || b.aan === false) return "uit";
  if (b.beschikbaar === false) return "onbeschikbaar";
  // "status" can also be the id of the status-page component; take the first value that is a known state.
  for (const k of [b.staat, b.status, b.state?.status, b.sync_status]) if (k && DB_ST[String(k).toLowerCase()]) return String(k).toLowerCase();
  return "geen";
};
const dbStLabel = (s) => (DB_ST[s] || ["Geen gegevens", "#9CA3AF"]);
const dbCat = (b) => {
  if (b.regio || b.veiligheidsregio) return "veiligheidsregio";
  const c = String(b.categorie || b.id || "").toLowerCase(); // categorie decides; id only without categorie
  for (const [k] of DB_CAT) if (c.includes(k === "helikopters" ? "heli" : k === "locaties" ? "locatie" : k === "veiligheidsregio" ? "veiligheidsregio" : k)) return k;
  if (/police|politie|misdaad/.test(c)) return "politie";
  if (/fire|nipv|brandweer/.test(c)) return "brandweer";
  if (/ambu|rav|witte/.test(c)) return "ambulance";
  if (/vnog|^vr\d|safety/.test(c)) return "veiligheidsregio";
  return "overig";
};
const dbIcoon = (b) => {
  if (b.icoon && /^https:\/\//.test(b.icoon)) return `<img class="dicon" src="${esc(b.icoon)}" alt="" width="22" height="22">`;
  if (String(b.id || "").includes("vnog")) return `<img class="dicon" src="img/icon_vnog.png" alt="" width="22" height="22">`;
  const c = DB_CAT.find(([k]) => k === dbCat(b));
  return `<img class="dicon" src="img/${c ? c[2] : "tegel_p2000.svg"}" alt="" width="22" height="22">`;
};
const dbNum = (v) => v == null || v === "" ? "–" : typeof v === "number" ? v.toLocaleString("nl-NL") : esc(v);
const dbDuur = (b) => {
  const ms = dbV(b, "duur_ms") ?? (b.duur_s != null ? b.duur_s * 1000 : null) ?? (typeof b.duur === "number" ? b.duur : null);
  if (ms == null) return "–";
  return ms < 1000 ? `${Math.round(ms)} ms` : ms < 60000 ? `${(ms / 1000).toFixed(1).replace(".", ",")} s` : `${Math.floor(ms / 60000)} min ${Math.round((ms % 60000) / 1000)} s`;
};
const dbRecords = (b, k) => dbV(b, `records_${k}`) ?? b.records?.[k] ?? (k === "geimporteerd" ? dbV(b, "records_nieuw") : null);
const dbTijd = (iso) => iso ? `${dt(iso)} <small class="muted">(${ago(iso)})</small>` : "–";
const dbVolgende = (iso) => iso ? (Date.parse(iso) > Date.now() ? `${dt(iso)}` : `${dt(iso)} <small class="muted">(achterstallig)</small>`) : "–";
const dbFouten = (b) => {
  const f = b.fouten ?? dbV(b, "fout") ?? b.laatste_fout ?? null;
  if (f == null || f === "" || (Array.isArray(f) && !f.length)) return null;
  if (Array.isArray(f)) return f.map((x) => typeof x === "string" ? x : x.bericht || x.tekst || x.message || JSON.stringify(x)).join(" · ");
  if (typeof f === "number") return f ? `${f} fout${f === 1 ? "" : "en"}` : null;
  return typeof f === "string" ? f : f.bericht || f.tekst || f.message || JSON.stringify(f);
};
const dbFeatures = (b) => {
  const f = b.features ?? b.functies;
  if (Array.isArray(f)) return f.map((x) => typeof x === "string" ? { id: x, label: x, aan: true } : { id: x.id, label: x.label || x.naam || x.id, aan: x.aan ?? x.actief ?? true });
  if (f && typeof f === "object") return Object.entries(f).map(([id, v]) => ({ id, label: typeof v === "object" ? (v.label || id) : id, aan: typeof v === "object" ? (v.aan ?? v.actief ?? true) : !!v }));
  return [];
};
const dbTabs = (b) => (Array.isArray(b.tabs) ? b.tabs : []).map((t) => typeof t === "string" ? { id: t, label: t, beschikbaar: true } : t);
const dbVerborgenTabs = (b) => new Set(b.verborgen_tabs || []);

async function databronnen(el) {
  const d = await api("GET", `${ADMIN}/sources`);
  const bronnen = dbLijst(d);
  dbCache = bronnen;
  $("updated").textContent = `bijgewerkt ${ago(d?.bijgewerkt || new Date().toISOString())}`;
  const st = bronnen.map(dbStatus);
  const telt = (f) => st.filter(f).length;
  const zoek = dbZoek.toLowerCase();
  const zicht = bronnen.filter((b) => (!dbFilter || dbCat(b) === dbFilter) && (!zoek || `${b.naam || ""} ${b.id || ""} ${b.url || ""} ${b.regio || ""}`.toLowerCase().includes(zoek)));
  const groepen = DB_CAT.map(([k, n, ic]) => [k, n, ic, zicht.filter((b) => dbCat(b) === k)]).filter((g) => g[3].length);
  const rij = (b) => {
    const s = dbStatus(b), [lab, kl] = dbStLabel(s), fout = dbFouten(b);
    return `<div class="item" data-bron="${esc(b.id)}">
      <span class="ico">${dbIcoon(b)}</span>
      <div class="grow" style="min-width:0">
        <div class="t">${esc(b.naam || b.id)} ${b.regio ? `<span class="tag blue">${esc(b.regio)}</span>` : ""}${b.verborgen ? `<span class="tag">verborgen in app</span>` : ""}</div>
        <small>${esc(DB_TYPE[String(b.type || "").toLowerCase()] || b.type || "–")} · laatste sync ${dbT(b, "laatste_sync") ? ago(dbT(b, "laatste_sync")) : "nooit"} · geslaagd ${dbT(b, "laatste_succes") ? ago(dbT(b, "laatste_succes")) : "nooit"}${(dbV(b, "nieuwste_periode") ?? dbV(b, "nieuwste")) ? ` · t/m ${esc((dbV(b, "nieuwste_periode") ?? dbV(b, "nieuwste")))}` : ""}</small>
        ${s === "onbeschikbaar" && b.reden ? `<br><small>${esc(b.reden)}</small>` : ""}
        ${fout && !["ok", "operational", "ongewijzigd", "wacht", "gepland"].includes(s) ? `<br><small style="color:var(--red)">${esc(fout)}</small>` : ""}
      </div>
      <span style="display:flex;align-items:center;gap:6px;white-space:nowrap;font-size:.85rem;font-weight:600;color:${kl}"><i style="width:10px;height:10px;border-radius:50%;background:${kl};display:inline-block"></i>${lab}</span>
    </div>`;
  };
  el.innerHTML = `
    <div class="kpis">
      <div class="kpi"><b>${bronnen.length}</b><span>Databronnen</span><small>${telt((s) => s !== "uit")} actief</small></div>
      <div class="kpi"><b class="ok">${telt((s) => ["ok", "operational", "live", "ongewijzigd"].includes(s))}</b><span>Werken</span><small>laatste sync geslaagd</small></div>
      <div class="kpi"><b style="color:#64748B">${telt((s) => ["wacht", "gepland", "geen_nieuwe_publicatie", "scheduled"].includes(s))}</b><span>Wacht op publicatie</span><small>volgens planning, geen storing</small></div>
      <div class="kpi"><b class="warn">${telt((s) => ["degraded", "warn", "vertraagd", "partial", "partial_outage"].includes(s))}</b><span>Verstoord</span><small>gedeeltelijk of traag</small></div>
      <div class="kpi"><b style="color:var(--red)">${telt((s) => ["down", "fout", "error", "major_outage", "storing"].includes(s))}</b><span>Storing</span><small>niet bereikbaar of fout</small></div>
      <div class="kpi"><b class="muted">${telt((s) => s === "onbeschikbaar")}</b><span>Niet beschikbaar</span><small>verborgen in de apps</small></div>
    </div>
    ${d?.politie_wachtrij && Object.keys(d.politie_wachtrij).length ? `<div class="card" style="margin-bottom:12px"><h2>Historische import Politie Open Data</h2>${Object.entries(d.politie_wachtrij).map(([ds, j]) => `<div class="row"><b style="min-width:90px">${esc(ds)}</b><span class="grow"><small>${esc(j.modus || "")} vanaf ${esc(j.vanaf || "–")} · ${dbNum(j.klaar)} klaar, ${dbNum(j.open)} open · ${dbNum(j.nieuw)} nieuw, ${dbNum(j.gewijzigd)} gewijzigd${j.start ? ` · gestart ${esc(dt(j.start))}` : ""}</small></span></div>`).join("")}</div>` : ""}
    <div class="toolbar">
      <input type="search" id="dbZoek" placeholder="Zoek op naam, id, URL of regio" value="${esc(dbZoek)}">
      <select id="dbCat" class="btn">${[["", "Alle categorieën"], ...DB_CAT.map(([k, n]) => [k, n])].map(([k, n]) => `<option value="${k}"${k === dbFilter ? " selected" : ""}>${n}</option>`).join("")}</select>
      <button class="btn primary" id="dbImport">Bestand importeren</button>
      <button class="btn" id="dbImports">Importgeschiedenis</button>
    </div>
    ${groepen.length ? groepen.map(([k, n, ic, lijst]) => `<h2 style="font-size:1rem;margin:18px 0 8px;display:flex;align-items:center;gap:8px"><img class="dicon" src="img/${ic}" alt="">${n} <small class="muted">${lijst.length}</small></h2>
      <div class="list">${(k === "veiligheidsregio" ? [...lijst].sort((a, b) => String(a.regio || a.id).localeCompare(String(b.regio || b.id), "nl", { numeric: true })) : lijst).map(rij).join("")}</div>`).join("")
      : `<div class="card"><p class="muted">${bronnen.length ? "Geen bronnen die passen bij de filter." : "De API geeft nog geen databronnen terug."}</p></div>`}
    <p class="muted" style="font-size:.8rem;margin-top:12px">"Wacht op publicatie" betekent dat de bron volgens haar planning nog geen nieuwe cijfers heeft (bijvoorbeeld een jaarlijkse dataset). Dat is geen storing en staat op de statuspagina niet in het rood.</p>`;
  const zv = $("dbZoek");
  if (databronnen.focus) { zv.focus(); zv.setSelectionRange(zv.value.length, zv.value.length); }
  zv.oninput = (e) => { dbZoek = e.target.value; databronnen.focus = true; clearTimeout(databronnen.t); databronnen.t = setTimeout(run, 250); };
  zv.onblur = () => { databronnen.focus = false; };
  $("dbCat").onchange = (e) => { dbFilter = e.target.value; run(); };
  $("dbImport").onclick = () => dbImportModal();
  $("dbImports").onclick = () => dbImportsModal();
  el.querySelectorAll("[data-bron]").forEach((r) => (r.onclick = () => dbDetail(bronnen.find((b) => String(b.id) === r.dataset.bron))));
}

function dbVeld(label, waarde) { return `<div class="row" style="align-items:flex-start"><span class="grow muted" style="flex:0 0 42%">${label}</span><span class="grow" style="overflow-wrap:anywhere">${waarde}</span></div>`; }

function dbDetail(b) {
  if (!b) return;
  const s = dbStatus(b), [lab, kl] = dbStLabel(s), fout = dbFouten(b);
  const features = dbFeatures(b), tabs = dbTabs(b), verborgen = dbVerborgenTabs(b);
  const interval = dbIntervalMin(b);
  const notif = b.notificaties;
  // Object with switches, or one bool: push notifications to users for this source.
  const notifVelden = notif && typeof notif === "object" ? Object.entries(notif) : [["gebruikers", notif !== false]];
  const notifNaam = { gebruikers: "Pushmeldingen naar gebruikers (bij nieuwe gegevens van deze bron)", beheer: "Beheer-push bij een storing van deze bron" };
  openModal(`<h2 style="display:flex;align-items:center;gap:10px">${dbIcoon(b)}${esc(b.naam || b.id)}</h2>
    <div style="display:flex;gap:8px;align-items:center;margin:-6px 0 12px;flex-wrap:wrap"><span class="tag" style="background:${kl}22;color:${kl}">${lab}</span><small class="muted">${esc(b.id)}</small>${b.regio ? `<span class="tag blue">${esc(b.regio)}${b.regio_naam ? ` · ${esc(b.regio_naam)}` : ""}</span>` : ""}</div>
    ${s === "onbeschikbaar" && b.reden ? `<p class="banner">Niet beschikbaar: ${esc(b.reden)}</p>` : ""}
    ${fout ? `<p class="banner" style="background:rgba(220,38,38,.12)">${esc(fout)}</p>` : ""}
    <div class="card" style="margin-bottom:12px">
      ${dbVeld("URL", b.url ? `<a href="${esc(b.url)}" target="_blank" rel="noopener">${esc(b.url)}</a>` : "–")}
      ${dbVeld("Type koppeling", esc(DB_TYPE[String(b.type || "").toLowerCase()] || b.type || "–"))}
      ${dbVeld("Frequentie", esc(dbFreq(b) || "–"))}
      ${dbVeld("Laatste synchronisatie", dbTijd(dbT(b, "laatste_sync")))}
      ${dbVeld("Laatste geslaagde synchronisatie", dbTijd(dbT(b, "laatste_succes")))}
      ${dbVeld("Volgende synchronisatie", dbVolgende(dbT(b, "volgende_sync")))}
      ${dbVeld("Duur laatste synchronisatie", dbDuur(b))}
      ${dbVeld("Records geïmporteerd", dbNum(dbRecords(b, "geimporteerd")))}
      ${dbVeld("Records gewijzigd", dbNum(dbRecords(b, "gewijzigd")))}
      ${dbRecords(b, "totaal") != null ? dbVeld("Records totaal", dbNum(dbRecords(b, "totaal"))) : ""}
      ${dbVeld("Nieuwste gegevensperiode", esc((dbV(b, "nieuwste_periode") ?? dbV(b, "nieuwste")) || "–"))}
      ${dbVeld("Oudste gegevensperiode", esc((dbV(b, "oudste_periode") ?? dbV(b, "oudste")) || "–"))}
      ${dbVeld("Fouten (24 uur)", dbNum(b.fouten_24u))}
      ${b.website ? dbVeld("Website", `<a href="${esc(b.website)}" target="_blank" rel="noopener">${esc(b.website)}</a>`) : ""}
      ${b.voorwaarden ? dbVeld("Voorwaarden", esc(b.voorwaarden)) : ""}
      ${b.opmerking ? dbVeld("Opmerking", esc(b.opmerking)) : ""}
      ${dbVeld("Licentie", esc(b.licentie || "–"))}
      ${dbVeld("Bronvermelding", esc(b.bronvermelding || "–"))}
    </div>
    <form class="form" id="dbForm" style="max-width:none">
      <label class="check"><input type="checkbox" name="actief" ${b.actief === false || b.aan === false ? "" : "checked"}> Bron actief (synchroniseren)</label>
      <label class="check"><input type="checkbox" name="verborgen" ${b.verborgen ? "checked" : ""}> Verbergen in de apps en op de website</label>
      <label>Synchronisatie-interval<select name="interval">${interval == null ? `<option value="">Standaard (${esc(dbFreq(b) || "server")})</option>` : ""}${DB_INTERVAL.map(([m, n]) => `<option value="${m}"${Number(interval) === m ? " selected" : ""}>${n}</option>`).join("")}${interval != null && !DB_INTERVAL.some(([m]) => m === Number(interval)) ? `<option value="${esc(interval)}" selected>Elke ${esc(interval)} minuten</option>` : ""}</select></label>
      ${features.length ? `<div><b style="font-size:.85rem">Functies van deze bron</b><div class="chips" style="margin-top:8px">${features.map((f) => `<label><input type="checkbox" name="feat" value="${esc(f.id)}" ${f.aan ? "checked" : ""}> ${esc(f.label)}</label>`).join("")}</div></div>` : ""}
      ${tabs.length ? `<div><b style="font-size:.85rem">Onderdelen in de app</b> <small class="muted">uitvinken = verbergen; onderdelen zonder gegevens zijn altijd verborgen</small><div class="chips" style="margin-top:8px">${tabs.map((t) => `<label title="${t.beschikbaar === false ? esc(t.reden || "Geen gegevens van de bron") : ""}" style="${t.beschikbaar === false ? "opacity:.55" : ""}"><input type="checkbox" name="tab" value="${esc(t.id)}" ${t.beschikbaar !== false && !verborgen.has(t.id) ? "checked" : ""} ${t.beschikbaar === false ? "disabled" : ""}> ${esc(t.label || t.id)}${t.beschikbaar === false ? " (geen gegevens)" : ""}</label>`).join("")}</div></div>` : ""}
      ${dbCat(b) === "veiligheidsregio" ? `<div><b style="font-size:.85rem">Koppeling van deze veiligheidsregio</b>
        <div style="display:grid;grid-template-columns:2fr 1fr 1fr;gap:8px;margin-top:8px">
          <label>Feed-URL (https)<input name="cfg_url" type="url" placeholder="https://…" value="${esc(b.config?.url || (b.type === "rss" || b.type === "json" ? b.url || "" : ""))}"></label>
          <label>Type<select name="cfg_type">${["rss", "json"].map((t) => `<option value="${t}"${(b.config?.type || b.type) === t ? " selected" : ""}>${t.toUpperCase()}</option>`).join("")}</select></label>
          <label>Soort<select name="cfg_soort">${[["incident", "Incidenten"], ["nieuws", "Nieuws"]].map(([v, n]) => `<option value="${v}"${(b.config?.soort || b.soort) === v ? " selected" : ""}>${n}</option>`).join("")}</select></label>
        </div><small class="muted">Leeg = geen feed (de regio blijft uit). Alleen openbare feeds.</small></div>` : ""}
      <div><b style="font-size:.85rem">Notificaties</b><div style="display:grid;gap:6px;margin-top:8px">${notifVelden.map(([k, v]) => `<label class="check"><input type="checkbox" name="notif" value="${esc(k)}" ${v ? "checked" : ""}> ${esc(notifNaam[k] || k)}</label>`).join("")}</div></div>
      <div class="actions" style="justify-content:flex-start"><button class="btn primary" type="submit">Opslaan</button></div>
    </form>
    <h3 style="font-size:.95rem;margin:18px 0 8px">Acties</h3>
    <div class="actions" style="justify-content:flex-start;margin-top:0">
      <button class="btn" data-act="sync">↻ Nu synchroniseren</button>
      <button class="btn" data-act="test">Verbinding testen</button>
      <button class="btn" data-act="response">API-response bekijken</button>
      <button class="btn" data-act="logs">Foutlogs</button>
      ${b.id === "politie_open_data" ? `<button class="btn" data-act="hist">Historische import…</button>` : ""}
      ${b.type === "import" ? `<button class="btn" data-act="import">Bestand importeren…</button>` : ""}
    </div>
    <div id="dbUit" style="margin-top:12px"></div>
    <div class="actions"><button class="btn" id="dbSluit">Sluiten</button></div>`);
  $("dbSluit").onclick = closeModal;
  const pad = `${ADMIN}/sources/${encodeURIComponent(b.id)}`;
  $("dbForm").onsubmit = async (e) => {
    e.preventDefault();
    const f = e.target, fd = new FormData(f);
    const fe = f.elements;
    const body = { actief: fe.namedItem("actief").checked, verborgen: fe.namedItem("verborgen").checked };
    if (fd.get("interval")) body.interval_min = Number(fd.get("interval"));
    if (dbCat(b) === "veiligheidsregio") body.config = { url: String(fd.get("cfg_url") || "").trim(), type: fd.get("cfg_type"), soort: fd.get("cfg_soort") };
    if (features.length) { const aan = new Set(fd.getAll("feat")); body.features = Object.fromEntries(features.map((x) => [x.id, aan.has(x.id)])); }
    if (tabs.length) { const aan = new Set(fd.getAll("tab")); body.verborgen_tabs = tabs.filter((t) => t.beschikbaar !== false && !aan.has(t.id)).map((t) => t.id); }
    const nAan = new Set(fd.getAll("notif"));
    body.notificaties = notif && typeof notif === "object" ? Object.fromEntries(notifVelden.map(([k]) => [k, nAan.has(k)])) : nAan.has("gebruikers");
    try { await api("PATCH", pad, body); toast("Opgeslagen"); closeModal(); run(); } catch (err) { toast(err.message); }
  };
  const uit = $("dbUit");
  const pre = (obj) => `<pre class="code" style="max-height:340px;overflow:auto">${esc(typeof obj === "string" ? obj : JSON.stringify(obj, null, 2)).slice(0, 200000)}</pre>`;
  $("modalCard").querySelectorAll("[data-act]").forEach((knop) => (knop.onclick = async () => {
    const act = knop.dataset.act;
    if (act === "import") return dbImportModal(b);
    if (act === "hist") {
      uit.innerHTML = `<form class="form" id="histF" style="max-width:none"><div style="display:grid;grid-template-columns:1fr 1fr;gap:10px">
        <label>Vanaf (jaar, vanaf 2012)<input name="vanaf" inputmode="numeric" pattern="20[0-9]{2}" placeholder="2012" required></label><label>Tot en met<input name="tot" placeholder="${esc((dbV(b, "nieuwste_periode") ?? dbV(b, "nieuwste")) || "leeg = nu")}"></label></div>
        <p class="muted" style="font-size:.8rem;margin:0">Haalt oudere perioden op bij de bron. Tijdens deze import gaan er geen pushmeldingen naar gebruikers.</p>
        <div class="actions" style="justify-content:flex-start"><button class="btn primary" type="submit">Start historische import</button></div></form>`;
      $("histF").onsubmit = async (e) => {
        e.preventDefault(); const fd = new FormData(e.target);
        try { const r = await api("POST", `${pad}/sync`, { historisch: true, vanaf: fd.get("vanaf"), tot: fd.get("tot") || null }); toast("Historische import gestart"); uit.innerHTML = pre(r ?? { ok: true }); }
        catch (err) { uit.innerHTML = `<p class="banner">${esc(err.message)}</p>`; }
      };
      return;
    }
    knop.disabled = true; uit.innerHTML = `<p class="muted">Bezig…</p>`;
    try {
      if (act === "sync") { const r = await api("POST", `${pad}/sync`, {}); toast("Synchronisatie gestart"); uit.innerHTML = pre(r ?? { ok: true }); }
      if (act === "test") {
        const r = await api("POST", `${pad}/test`, {});
        const ok = r?.ok ?? r?.bereikbaar ?? true;
        uit.innerHTML = `<div class="row"><span class="${ok ? "ok" : "warn"}">●</span><div class="grow"><b>${ok ? "Verbinding werkt" : "Verbinding mislukt"}</b><br><small>${[r?.status != null ? `HTTP ${r.status}` : null, r?.duur_ms != null ? `${r.duur_ms} ms` : null, r?.bytes != null ? `${dbNum(r.bytes)} bytes` : null, r?.content_type, r?.fout].filter((x) => x != null && x !== "").map(esc).join(" · ")}</small>${r?.url ? `<br><small class="muted" style="overflow-wrap:anywhere">${esc(r.url)}</small>` : ""}</div></div>${pre(r?.voorbeeld ?? r)}`;
      }
      if (act === "response") { const r = await api("GET", `${pad}/response`); uit.innerHTML = pre(r); }
      if (act === "logs") {
        // { fouten[{at, niveau, bericht, context}], syncs[{soort, start, eind, ok, nieuw, gewijzigd, totaal, fout}], versies[{dataset, versie, gewijzigd_bron, reden, at}] }
        const r = await api("GET", `${pad}/logs`);
        const fouten = Array.isArray(r) ? r : r?.fouten || r?.logs || [], syncs = r?.syncs || [], versies = r?.versies || [];
        const regel = (l) => `<div class="item" style="cursor:default"><div class="grow"><span class="tag ${/(fout|error)/i.test(l.niveau || "") ? "red" : /(waarschuwing|warn)/i.test(l.niveau || "") ? "orange" : "blue"}">${esc(l.niveau || "info")}</span> <small class="muted">${l.at || l.tijd ? dt(l.at || l.tijd) : ""}</small><br>${esc(l.bericht || l.tekst || "")}${l.context ? `<br><small class="muted" style="overflow-wrap:anywhere">${esc(typeof l.context === "string" ? l.context : JSON.stringify(l.context))}</small>` : ""}</div></div>`;
        uit.innerHTML = `<h3 style="font-size:.9rem">Foutlogs (${fouten.length})</h3>${fouten.length ? `<div class="list" style="max-height:260px;overflow:auto">${fouten.map(regel).join("")}</div>` : `<p class="muted">Geen foutlogs.</p>`}
          ${syncs.length ? `<h3 style="font-size:.9rem">Synchronisaties</h3><div style="overflow:auto;max-height:240px"><table class="tabel"><thead><tr><th>Start</th><th>Soort</th><th>Resultaat</th><th>Records</th></tr></thead><tbody>${syncs.map((x) => `<tr><td>${x.start ? dt(x.start) : "–"}</td><td>${esc(x.soort || "")}</td><td>${x.ok ? `<span class="tag green">ok</span>` : `<span class="tag red">fout</span> <small>${esc(x.fout || "")}</small>`}</td><td>${dbNum(x.nieuw)} nieuw · ${dbNum(x.gewijzigd)} gewijzigd${x.totaal ? ` · ${dbNum(x.totaal)} totaal` : ""}</td></tr>`).join("")}</tbody></table></div>` : ""}
          ${versies.length ? `<h3 style="font-size:.9rem">Datasetversies</h3><div style="overflow:auto;max-height:200px"><table class="tabel"><thead><tr><th>Wanneer</th><th>Dataset</th><th>Versie</th><th>Reden</th></tr></thead><tbody>${versies.map((v) => `<tr><td>${v.at ? (typeof v.at === "number" ? dt(new Date(v.at).toISOString()) : dt(v.at)) : "–"}</td><td>${esc(v.dataset || "")}</td><td>${esc(v.versie || "")}</td><td>${esc(v.reden || "")}</td></tr>`).join("")}</tbody></table></div>` : ""}`;
      }
    } catch (err) { uit.innerHTML = `<p class="banner">${esc(err.message)}</p>`; }
    finally { knop.disabled = false; }
  }));
}

/** Multipart POST (CSV/Excel import) with the beheer token. */
async function dbUpload(pad, fd) {
  const res = await fetch(API + pad, { method: "POST", headers: token ? { authorization: `Bearer ${token}` } : {}, body: fd });
  let data = null; try { data = await res.json(); } catch {}
  if (res.status === 401) { logout(); throw new Error(data?.error || "Niet ingelogd"); }
  if (res.status === 422 && data && "geldig" in data) return data; // import refused: same body as the validation
  if (!res.ok) throw new Error(data?.error || `Fout ${res.status}`);
  return data;
}

function dbImportModal(bron) {
  // Only sources that take a file (type import: NIPV, Ambulancezorg Nederland, regional ambulance services).
  const bronnen = dbCache.filter((b) => b.type === "import").length ? dbCache.filter((b) => b.type === "import") : dbCache;
  const datasets = (b) => Array.isArray(b?.datasets) ? b.datasets.map((d) => typeof d === "string" ? { id: d, label: d } : { id: d.id, label: d.label || d.naam || d.id })
    : b?.datasets && typeof b.datasets === "object" ? Object.entries(b.datasets).map(([id, label]) => ({ id, label: `${id} – ${label}` })) : [];
  openModal(`<h2>CSV- of Excel-bestand importeren</h2>
    <form class="form" id="impF" style="max-width:none">
      <label>Databron<select name="bron" required>${bronnen.map((b) => `<option value="${esc(b.id)}"${bron && b.id === bron.id ? " selected" : ""}>${esc(b.naam || b.id)}</option>`).join("")}</select></label>
      <label>Dataset<input name="dataset" list="impDs" required placeholder="bijv. responstijden-2025"><datalist id="impDs"></datalist></label>
      <label>Bestand (.csv met ; , of tab, of .xlsx; max. 10 MB; officiële publicatie)<input type="file" name="bestand" accept=".csv,.xlsx,text/csv,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" required></label>
      <p class="muted" style="font-size:.8rem;margin:0">Kolommen: dataset, geo_code (CBS-code of 4 cijfers = gemeente), geo_naam, categorie, subcategorie, meting, periode (JJJJ, JJJJ-MM of JJJJ-Kn, of een kolom jaar), waarde (leeg = onbekend), eenheid (aantal, %, minuten, seconden, uur, euro, fte, per_1000, waarde), voorlopig.</p>
      <p class="muted" style="font-size:.8rem;margin:0">Eerst valideren: de server controleert kolommen, perioden, gebiedscodes en dubbelingen en laat zien wat er verandert. Pas daarna kun je importeren. Tijdens een import gaan er geen pushmeldingen naar gebruikers.</p>
      <div id="impUit"></div>
      <div class="actions"><button type="button" class="btn" id="impAnnuleer">Annuleer</button><button type="submit" class="btn" id="impVal">Valideren</button><button type="button" class="btn primary" id="impGo" disabled>Importeren</button></div>
    </form>`);
  const f = $("impF"), uit = $("impUit"), veld = (n) => f.elements.namedItem(n);
  let gevalideerd = null;
  const vulDs = () => { $("impDs").innerHTML = datasets(bronnen.find((b) => b.id === veld("bron").value)).map((d) => `<option value="${esc(d.id)}">${esc(d.label)}</option>`).join(""); };
  vulDs();
  const reset = () => { gevalideerd = null; $("impGo").disabled = true; };
  veld("bron").onchange = () => { vulDs(); reset(); };
  veld("dataset").oninput = reset; veld("bestand").onchange = reset;
  $("impAnnuleer").onclick = closeModal;
  const formData = () => { const fd = new FormData(); fd.append("bron", veld("bron").value); fd.append("dataset", veld("dataset").value.trim()); fd.append("bestand", veld("bestand").files[0]); return fd; };
  f.onsubmit = async (e) => {
    e.preventDefault();
    if (!veld("bestand").files[0]) return;
    $("impVal").disabled = true; uit.innerHTML = `<p class="muted">Valideren…</p>`;
    try {
      const r = await dbUpload(`${ADMIN}/import/validate`, formData());
      const fouten = r?.fouten || r?.errors || [], waarsch = r?.waarschuwingen || r?.warnings || [];
      const ok = (r?.geldig ?? r?.ok ?? !fouten.length) && !fouten.length;
      const vb = r?.voorbeeld || r?.preview || [];
      const kol = r?.kolommen || (vb[0] && !Array.isArray(vb[0]) ? Object.keys(vb[0]) : []);
      uit.innerHTML = `<div class="card" style="background:var(--surface-2)">
        <div class="row"><span class="${ok ? "ok" : "warn"}">●</span><b class="grow">${ok ? "Bestand is geldig" : "Bestand bevat fouten"}</b></div>
        <div class="kpis" style="margin:8px 0">${[["Rijen", r?.rijen], ["Nieuw", r?.nieuw], ["Gewijzigd", r?.gewijzigd], ["Ongewijzigd", r?.ongewijzigd]].filter(([, v]) => v != null).map(([n, v]) => `<div class="kpi" style="padding:10px"><b style="font-size:1.4rem">${dbNum(v)}</b><span>${n}</span></div>`).join("")}</div>
        ${r?.periode ? `<p style="margin:4px 0"><small>Periode: <b>${esc(typeof r.periode === "string" ? r.periode : `${r.periode.van || "?"} – ${r.periode.tot || "?"}`)}</b>${r?.geo_niveau ? ` · niveau ${esc(r.geo_niveau)}` : ""}</small></p>` : ""}
        ${fouten.length ? `<p style="margin:8px 0 4px"><b style="color:var(--red)">Fouten (${fouten.length})</b></p><ul style="margin:0;padding-left:18px;max-height:160px;overflow:auto">${fouten.slice(0, 200).map((x) => `<li><small>${typeof x === "string" ? esc(x) : `${x.rij != null ? `rij ${esc(x.rij)}: ` : ""}${x.kolom ? `${esc(x.kolom)} – ` : ""}${esc(x.tekst || x.bericht || x.message || "")}`}</small></li>`).join("")}</ul>` : ""}
        ${waarsch.length ? `<p style="margin:8px 0 4px"><b class="warn">Waarschuwingen (${waarsch.length})</b></p><ul style="margin:0;padding-left:18px;max-height:120px;overflow:auto">${waarsch.slice(0, 100).map((x) => `<li><small>${esc(typeof x === "string" ? x : `${x.rij != null ? `rij ${x.rij}: ` : ""}${x.tekst || x.bericht || ""}`)}</small></li>`).join("")}</ul>` : ""}
        ${vb.length ? `<p style="margin:8px 0 4px"><b>Voorbeeld</b></p><div style="overflow:auto;max-height:220px"><table class="tabel"><thead><tr>${kol.map((k) => `<th>${esc(k)}</th>`).join("")}</tr></thead><tbody>${vb.slice(0, 20).map((rw) => `<tr>${(Array.isArray(rw) ? rw : kol.map((k) => rw[k])).map((c) => `<td>${esc(c)}</td>`).join("")}</tr>`).join("")}</tbody></table></div>` : ""}
      </div>`;
      gevalideerd = ok ? (r?.validatie_id || r?.id || true) : null;
      $("impGo").disabled = !ok;
    } catch (err) { uit.innerHTML = `<p class="banner">${esc(err.message)}</p>`; }
    finally { $("impVal").disabled = false; }
  };
  $("impGo").onclick = async () => {
    if (!gevalideerd) return;
    $("impGo").disabled = true;
    try {
      // With a validatie_id the server imports the rows it already checked (valid 1 hour), without a new upload.
      let fd = formData();
      if (typeof gevalideerd === "string" || typeof gevalideerd === "number") { fd = new FormData(); fd.append("bron", veld("bron").value); fd.append("dataset", veld("dataset").value.trim()); fd.append("validatie_id", String(gevalideerd)); }
      const r = await dbUpload(`${ADMIN}/import`, fd);
      if (r?.geldig === false) { uit.insertAdjacentHTML("beforeend", `<p class="banner">Import geweigerd: ${esc((r.fouten || []).slice(0, 3).map((x) => typeof x === "string" ? x : x.tekst || x.bericht || "").join(" · ") || "bestand bevat fouten")}</p>`); $("impGo").disabled = false; return; }
      toast(`Geïmporteerd: ${dbNum(r?.nieuw ?? r?.rijen)} nieuw, ${dbNum(r?.gewijzigd)} gewijzigd`);
      closeModal(); run();
    } catch (err) { uit.insertAdjacentHTML("beforeend", `<p class="banner">${esc(err.message)}</p>`); $("impGo").disabled = false; }
  };
}

async function dbImportsModal() {
  openModal(`<h2>Importgeschiedenis</h2><div id="impLijst"><p class="muted">Laden…</p></div><div class="actions"><button class="btn" id="impSluit">Sluiten</button></div>`);
  $("impSluit").onclick = closeModal;
  try {
    const r = await api("GET", `${ADMIN}/imports`);
    const l = Array.isArray(r) ? r : r?.imports || r?.items || [];
    $("impLijst").innerHTML = l.length ? `<div style="overflow:auto"><table class="tabel"><thead><tr><th>Wanneer</th><th>Bron · dataset</th><th>Bestand</th><th>Records</th><th>Status</th></tr></thead><tbody>${l.map((i) => `<tr>
      <td>${i.tijd || i.at || i.created_at ? dt(i.tijd || i.at || i.created_at) : "–"}</td><td>${esc(i.bron || "–")}${i.dataset ? ` · ${esc(i.dataset)}` : ""}</td><td>${esc(i.bestand || i.soort || "–")}</td>
      <td>${dbNum(i.geimporteerd ?? i.rijen)}${i.geldig != null && i.geldig !== i.rijen ? ` <small class="muted">(${dbNum(i.geldig)} geldig)</small>` : ""}${i.door ? `<br><small class="muted">${esc(i.door)}</small>` : ""}</td>
      <td><span class="tag ${/fout|mislukt|error/i.test(i.status || "") ? "red" : /bezig|wacht/i.test(i.status || "") ? "orange" : "green"}">${esc(i.status || "–")}</span></td></tr>`).join("")}</tbody></table></div>` : `<p class="muted">Nog geen imports.</p>`;
  } catch (err) { $("impLijst").innerHTML = `<p class="banner">${esc(err.message)}</p>`; }
}

async function statusView(el) {
  const d = await api("GET", "/v1/beheer/status");
  const ond = d.groepen.flatMap((g) => g.onderdelen);
  const naam = Object.fromEntries(ond.map((o) => [o.id, o.naam]));
  const inc = (i, open) => `<div class="row" style="align-items:flex-start"><div class="grow">
      <span class="tag ${i.soort === "onderhoud" ? "blue" : i.soort === "vertraagd" ? "orange" : ""}">${SOORT[i.soort] || i.soort}</span>
      <b>${esc(i.titel)}</b><br><small>${i.onderdelen.map((o) => esc(naam[o] || o)).join(", ") || "Algemeen"} · ${i.gepland_start ? `gepland ${dt(i.gepland_start)}${i.gepland_einde ? ` – ${dt(i.gepland_einde)}` : ""}` : `sinds ${dt(i.start)}`}${i.einde ? ` · klaar ${dt(i.einde)}` : ""}</small>
      ${i.updates.map((u) => `<div style="margin-top:6px"><small><b>${esc(FASEN[u.fase] || u.fase)}</b> · ${dt(u.at)}</small><br>${esc(u.tekst)}</div>`).join("")}</div>
      <div style="display:flex;flex-direction:column;gap:6px">${open ? `<button class="btn" data-upd="${i.id}">Update</button><button class="btn primary" data-klaar="${i.id}">${i.soort === "onderhoud" ? "Afgerond" : "Opgelost"}</button>` : ""}<button class="btn danger" data-del="${i.id}">Verwijder</button></div></div>`;
  el.innerHTML = `
    <div class="card" style="margin-bottom:16px;display:flex;align-items:center;gap:12px;flex-wrap:wrap">
      ${stDot(d.staat)}<b style="font-size:1.1rem">${d.staat === "ok" ? "Alle systemen werken" : `Status: ${(ST[d.staat] || ST.geen)[0]}`}</b>
      <small class="muted">bijgewerkt ${dt(d.bijgewerkt)}</small>
      <a class="btn" style="margin-left:auto" href="https://a-alerts.nl/status/" target="_blank" rel="noopener">Openbare pagina ↗</a>
      <button class="btn primary" id="nieuwInc">Storing of onderhoud melden</button>
    </div>
    ${d.afwijkingen?.length ? `<div class="card" style="margin-bottom:16px"><h2>Afwijkingen (alleen beheer)</h2>${d.afwijkingen.map((a) => `<div class="row">🟠 ${esc(a.tekst)}</div>`).join("")}</div>` : ""}
    <div class="grid" style="grid-template-columns:repeat(auto-fill,minmax(360px,1fr))">
      ${d.groepen.map((g) => `<div class="card"><h2>${esc(g.naam)}</h2>${g.onderdelen.map((o) => `<div class="row" style="align-items:flex-start">
        <div style="padding-top:5px">${stDot(o.staat)}</div>
        <div class="grow"><b>${esc(o.naam)}</b> <small class="muted">${(ST[o.staat] || ST.geen)[0]}${o.uptime != null ? ` · ${String(o.uptime).replace(".", ",")}% (90 d)` : ""}</small>
          ${o.detail ? `<br><small>${esc(o.detail)}</small>` : ""}${o.fout ? `<br><small style="color:var(--red)">${esc(o.fout)}</small>` : ""}
          <div style="display:flex;gap:1px;height:14px;margin-top:6px">${o.dagen.slice(-30).map((x) => `<span title="${esc(x.dag)} · ${(ST[x.staat] || ST.geen)[0]}" style="flex:1;border-radius:2px;background:${(ST[x.staat] || ST.geen)[1]}"></span>`).join("")}</div>
        </div></div>`).join("")}</div>`).join("")}
    </div>
    <div class="grid" style="grid-template-columns:repeat(auto-fill,minmax(360px,1fr));margin-top:16px">
      <div class="card"><h2>Lopend</h2>${d.incidenten.actief.length ? d.incidenten.actief.map((i) => inc(i, true)).join("") : `<p class="muted">Geen lopende storingen</p>`}</div>
      <div class="card"><h2>Gepland onderhoud</h2>${d.incidenten.gepland.length ? d.incidenten.gepland.map((i) => inc(i, true)).join("") : `<p class="muted">Niets gepland</p>`}</div>
      <div class="card"><h2>Afgelopen 30 dagen</h2>${d.incidenten.recent.length ? d.incidenten.recent.map((i) => inc(i, false)).join("") : `<p class="muted">Geen storingen</p>`}</div>
    </div>
    <p class="muted" style="font-size:.8rem;margin-top:12px">Pushmeldingen naar dit beheer bij afwijkingen schakel je in de beheer-app bij Instellingen › Storingen en afwijkingen.</p>`;
  $("nieuwInc").onclick = () => nieuwIncident(ond);
  el.querySelectorAll("[data-upd]").forEach((b) => (b.onclick = () => incidentUpdate(Number(b.dataset.upd), false)));
  el.querySelectorAll("[data-klaar]").forEach((b) => (b.onclick = () => incidentUpdate(Number(b.dataset.klaar), true)));
  el.querySelectorAll("[data-del]").forEach((b) => (b.onclick = async () => {
    if (!confirm("Deze storing verwijderen? Hij verdwijnt ook van de statuspagina.")) return;
    await api("DELETE", `/v1/beheer/status/incidenten/${b.dataset.del}`); toast("Verwijderd"); run();
  }));
}

function nieuwIncident(ond) {
  openModal(`<h2>Storing of onderhoud melden</h2>
    <form class="form" id="incf">
      <label>Soort<select name="soort"><option value="storing">Storing</option><option value="vertraagd">Verstoord / vertraagd</option><option value="onderhoud">Gepland onderhoud</option></select></label>
      <label>Titel<input name="titel" maxlength="140" required placeholder="Bijv. Vertraagde pushmeldingen op Android"></label>
      <label>Titel (Engels, optioneel)<input name="titel_en" maxlength="140"></label>
      <div><b style="font-size:.85rem">Onderdelen</b><div class="chips" style="margin-top:8px">${ond.map((o) => `<label><input type="checkbox" name="ond" value="${o.id}"> ${esc(o.naam)}</label>`).join("")}</div></div>
      <label>Eerste bericht<textarea name="tekst" maxlength="1000" required placeholder="Wat merken gebruikers en wat doen we eraan?"></textarea></label>
      <label>Bericht (Engels, optioneel)<textarea name="tekst_en" maxlength="1000"></textarea></label>
      <div id="planVelden" hidden style="display:grid;grid-template-columns:1fr 1fr;gap:10px">
        <label>Begin<input type="datetime-local" name="gepland_start"></label>
        <label>Einde<input type="datetime-local" name="gepland_einde"></label>
      </div>
      <p class="muted" style="font-size:.8rem;margin:0">Komt direct op a-alerts.nl/status en in de apps (Instellingen › Status). Er gaat geen pushmelding naar gebruikers.</p>
      <div class="actions"><button type="button" class="btn" id="incCancel">Annuleer</button><button class="btn primary" type="submit">Plaats</button></div>
    </form>`);
  const f = $("incf");
  f.soort.onchange = () => { $("planVelden").hidden = f.soort.value !== "onderhoud"; };
  $("incCancel").onclick = closeModal;
  f.onsubmit = async (e) => {
    e.preventDefault();
    const fd = new FormData(f);
    const iso = (v) => v ? new Date(v).toISOString() : null;
    await api("POST", "/v1/beheer/status/incidenten", {
      soort: fd.get("soort"), titel: fd.get("titel"), titel_en: fd.get("titel_en"), onderdelen: fd.getAll("ond"),
      tekst: fd.get("tekst"), tekst_en: fd.get("tekst_en"),
      ...(fd.get("soort") === "onderhoud" ? { gepland_start: iso(fd.get("gepland_start")), gepland_einde: iso(fd.get("gepland_einde")) } : {}),
    });
    closeModal(); toast("Geplaatst op de statuspagina"); run();
  };
}

function incidentUpdate(id, klaar) {
  openModal(`<h2>${klaar ? "Afronden" : "Update plaatsen"}</h2>
    <form class="form" id="updf">
      ${klaar ? "" : `<label>Fase<select name="fase">${Object.entries(FASEN).filter(([k]) => !["opgelost", "afgerond", "gepland"].includes(k)).map(([k, v]) => `<option value="${k}">${v}</option>`).join("")}</select></label>`}
      <label>Bericht<textarea name="tekst" maxlength="1000" ${klaar ? "" : "required"} placeholder="${klaar ? "Bijv. Opgelost: pushmeldingen komen weer direct binnen." : ""}">${klaar ? "Opgelost: alles werkt weer normaal." : ""}</textarea></label>
      <label>Bericht (Engels, optioneel)<textarea name="tekst_en" maxlength="1000">${klaar ? "Resolved: everything is working normally again." : ""}</textarea></label>
      <div class="actions"><button type="button" class="btn" id="updCancel">Annuleer</button><button class="btn primary" type="submit">${klaar ? "Rond af" : "Plaats"}</button></div>
    </form>`);
  $("updCancel").onclick = closeModal;
  $("updf").onsubmit = async (e) => {
    e.preventDefault();
    const fd = new FormData(e.target);
    await api("POST", `/v1/beheer/status/incidenten/${id}`, { fase: fd.get("fase") || undefined, tekst: fd.get("tekst"), tekst_en: fd.get("tekst_en"), opgelost: klaar });
    closeModal(); toast(klaar ? "Afgerond" : "Update geplaatst"); run();
  };
}

// "Klopt deze melding niet?": reports from users (apps and website), kept 90 days.
const REDEN = { locatie: "De plek klopt niet", dienst: "Verkeerde hulpdienst", prioriteit: "Verkeerde prioriteit", dubbel: "Dubbele melding", test: "Test- of proefalarm", anders: "Iets anders" };
let foutFilter = "open";
// Widgets (live map, "Verkeer nu", weather warning) for other websites: the code to copy, and on which sites they are embedded.
let wKeus = { thema: "auto" };
// One script per widget: it puts the widget where it stands, comes from a-alerts.nl, sizes itself and cannot be changed by the site.
const WIDGET_SOORTEN = [["kaart", "Live kaart"], ["verkeer", "Verkeer nu"], ["weer", "Weerwaarschuwing"]];
function widgetCode(w) {
  return `<script src="https://a-alerts.nl/widget/${w}.js" data-thema="${wKeus.thema}" async></script>`;
}
async function widgets(el) {
  const d = await api("GET", "/v1/beheer/widgets");
  const knop = (k, v, l) => `<button class="btn${wKeus[k] === v ? " primary" : ""}" data-wk="${k}" data-wv="${v}">${l}</button>`;
  const blok = (w, titel) => `<p style="margin:14px 0 6px;font-weight:600">${titel} <a class="muted" style="font-weight:400;font-size:.8rem" href="https://a-alerts.nl/widget/?w=${w}&thema=${wKeus.thema}" target="_blank" rel="noopener">voorbeeld ↗</a></p><pre class="code">${esc(widgetCode(w))}</pre>
    <button class="btn primary" data-wcopy="${w}">Kopieer script</button>`;
  el.innerHTML = `<div class="card"><h3 style="margin-top:0">Code om te delen</h3>
      <div class="toolbar" style="flex-wrap:wrap;gap:6px">${knop("thema", "auto", "Thema: automatisch")}${knop("thema", "licht", "Licht")}${knop("thema", "donker", "Donker")}</div>
      ${WIDGET_SOORTEN.map(([w, t]) => blok(w, t)).join("")}
      <p class="muted" style="font-size:.8rem;margin-top:12px">Elke widget heeft een eigen script: de widget verschijnt op de plek van het script, komt van a-alerts.nl, past zijn hoogte vanzelf aan en kan door de website niet worden aangepast. In de widget staat altijd "A-Alerts" in de kop en elke link gaat naar a-alerts.nl. Handleiding: <a href="https://a-alerts.nl/widget/A-Alerts-widgets.pdf" target="_blank" rel="noopener">PDF ↗</a></p></div>
    <div class="card" style="margin-top:16px"><h3 style="margin-top:0">Ingesloten op</h3>
      ${d.sites.length ? `<table class="tabel"><tr><th>Website</th><th>Widget</th><th>Eerst gezien</th><th>Laatst gezien</th><th>Weergaven 7 dagen</th><th>Status</th><th></th></tr>
        ${d.sites.map((s) => `<tr><td><a href="https://${esc(s.site)}" target="_blank" rel="noopener"><b>${esc(s.site)}</b></a></td><td>${esc(s.widgets.replaceAll(",", " + "))}</td>
          <td>${dt(s.eerst)}</td><td>${dt(s.laatst)}</td><td>${s.views7.toLocaleString("nl-NL")}</td>
          <td>${s.blok ? '<span class="tag red">geblokkeerd</span>' : s.actief ? '<span class="tag green">actief</span>' : '<span class="muted">geen bezoek >3 dagen</span>'}</td>
          <td><button class="btn${s.blok ? "" : " danger"}" data-wblok="${esc(s.site)}" data-aan="${s.blok ? 0 : 1}">${s.blok ? "Deblokkeer" : "Blokkeer"}</button></td></tr>`).join("")}</table>`
        : '<p class="muted">Nog op geen enkele andere website ingesloten.</p>'}
      <p class="muted" style="font-size:.8rem;margin-top:10px">De widget meldt alleen de domeinnaam van de site waarop hij staat, geen gegevens van bezoekers. Een geblokkeerde site toont alleen een link naar a-alerts.nl.</p></div>`;
  el.querySelectorAll("[data-wk]").forEach((b) => (b.onclick = () => { wKeus = { ...wKeus, [b.dataset.wk]: b.dataset.wv }; run(); }));
  el.querySelectorAll("[data-wcopy]").forEach((b) => (b.onclick = async () => { await navigator.clipboard.writeText(widgetCode(b.dataset.wcopy)); toast("Gekopieerd"); }));
  el.querySelectorAll("[data-wblok]").forEach((b) => (b.onclick = async () => {
    const aan = b.dataset.aan === "1";
    if (aan && !confirm(`${b.dataset.wblok} blokkeren? De site toont dan alleen een link naar a-alerts.nl.`)) return;
    await api("POST", "/v1/beheer/widgets/blok", { site: b.dataset.wblok, blok: aan }); toast(aan ? "Geblokkeerd" : "Gedeblokkeerd"); run();
  }));
}

async function fouten(el) {
  const d = await api("GET", `/v1/beheer/feedback${foutFilter ? `?status=${foutFilter}` : ""}`);
  const knop = (k, l) => `<button class="btn${foutFilter === k ? " primary" : ""}" data-ff="${k}">${l}</button>`;
  el.innerHTML = `<div class="toolbar">${knop("open", `Open (${d.open})`)}${knop("afgehandeld", "Afgehandeld")}${knop("", "Alles")}</div>
    <div class="card">${d.items.length ? d.items.map((f) => `<div class="row" style="align-items:flex-start"><div class="grow">
      <span class="tag ${f.status === "open" ? "orange" : "blue"}">${esc(REDEN[f.reden] || f.reden)}</span>
      <b>${esc(f.title || "(melding verwijderd)")}</b> <small class="muted">${esc(f.stad || "")}${f.datum ? ` · ${dt(f.datum)}` : ""}</small>
      ${f.toelichting ? `<br>${esc(f.toelichting)}` : ""}
      <br><small class="muted">Gemeld ${dt(f.at)} · ${esc(f.platform || "?")}${f.lat != null ? ` · <a href="https://maps.apple.com/?ll=${f.lat},${f.lon}&q=Juiste%20plek" target="_blank" rel="noopener">juiste plek ↗</a>` : ""} · <a href="https://a-alerts.nl/melding/${encodeURIComponent(f.guid)}" target="_blank" rel="noopener">melding ↗</a></small>
    </div><div style="display:flex;flex-direction:column;gap:6px">
      ${f.status === "open" ? `<button class="btn primary" data-fok="${f.id}">Afgehandeld</button>` : `<button class="btn" data-fopen="${f.id}">Heropen</button>`}
      ${f.title ? `<button class="btn" data-fedit="${esc(f.guid)}">Bewerk melding</button>` : ""}
      <button class="btn danger" data-fdel="${f.id}">Verwijder</button></div></div>`).join("") : `<p class="muted">Geen gemelde fouten</p>`}</div>
    <p class="muted" style="font-size:.8rem;margin-top:12px">Gebruikers melden dit anoniem via "Klopt deze melding niet?" onderaan een melding. Een foute plek of titel pas je aan bij Meldingen.</p>`;
  el.querySelectorAll("[data-ff]").forEach((b) => (b.onclick = () => { foutFilter = b.dataset.ff; run(); }));
  el.querySelectorAll("[data-fok]").forEach((b) => (b.onclick = async () => { await api("POST", `/v1/beheer/feedback/${b.dataset.fok}`, { status: "afgehandeld" }); toast("Afgehandeld"); run(); }));
  el.querySelectorAll("[data-fopen]").forEach((b) => (b.onclick = async () => { await api("POST", `/v1/beheer/feedback/${b.dataset.fopen}`, { status: "open" }); run(); }));
  el.querySelectorAll("[data-fedit]").forEach((b) => (b.onclick = async () => editMelding(await api("GET", `/v1/beheer/meldingen/${encodeURIComponent(b.dataset.fedit)}`))));
  el.querySelectorAll("[data-fdel]").forEach((b) => (b.onclick = async () => { if (!confirm("Deze melding van een fout verwijderen?")) return; await api("DELETE", `/v1/beheer/feedback/${b.dataset.fdel}`); toast("Verwijderd"); run(); }));
}

// Toestel-ID (Instellingen › onder Disclaimer in de apps): find a user's install and push registration.
let laatsteCode = "";
async function toestel(el) {
  el.innerHTML = `<div class="card"><form id="tzForm" class="toolbar" style="gap:8px">
      <input id="tzCode" placeholder="Toestel-ID, bijv. 3F9A-12BC" value="${esc(laatsteCode)}" style="flex:1;font-family:monospace;text-transform:uppercase" maxlength="9" autocomplete="off">
      <button class="btn primary">Zoek</button></form>
    <p class="muted" style="font-size:.8rem">De gebruiker vindt dit in de app bij Instellingen, onder Disclaimer.</p></div><div id="tzOut"></div>`;
  const zoek = async () => {
    laatsteCode = $("tzCode").value.trim().toUpperCase();
    if (!laatsteCode) return;
    const out = $("tzOut");
    out.innerHTML = `<p class="muted">Zoeken…</p>`;
    try {
      const r = await api("GET", `/v1/beheer/toestel/${encodeURIComponent(laatsteCode)}`);
      if (!r.gevonden) { out.innerHTML = `<div class="card"><p class="muted">Geen toestel met dit ID. Heeft de app al eens verbinding gehad?</p></div>`; return; }
      out.innerHTML = r.toestellen.map((t) => `<div class="card">
        <h3 style="margin-top:0;font-family:monospace">${esc(t.code)}</h3>
        <div class="row"><span>Toestel</span><b>${esc(t.model || "?")} · ${esc(t.platform)} ${esc(t.os || "")}</b></div>
        <div class="row"><span>App</span><b>${esc(t.app_version || "?")} (${esc(t.build || "?")})</b></div>
        <div class="row"><span>Pushmeldingen in de app</span><b>${t.push_aan ? "aan" : "uit"}</b></div>
        <div class="row"><span>Inloggen met Apple</span><b>${t.apple_login ? "ja" : "nee"}</b></div>
        <div class="row"><span>Eerst gezien · laatst</span><b>${dt(t.eerst)} · ${dt(t.laatst)}</b></div>
        <h4>Pushregistratie</h4>
        ${t.push.length ? t.push.map((p) => `<div class="row" style="flex-wrap:wrap"><span>${esc(p.platform)} · ${esc(p.omgeving)} · ${esc(p.app_version || "")}</span>
          <b>${p.aan ? "aan" : "uit"}${p.stille_uren ? " · stille uren" : ""}${p.straal_km ? ` · ${p.straal_km} km` : ""} · ${p.profielen} profiel(en) · ${p.heli_zones} heli-zone(s)${p.groot_incident ? " · groot incident" : ""}${p.capcodes ? ` · ${p.capcodes} capcode(s)` : ""} · bijgewerkt ${p.bijgewerkt ? dt(p.bijgewerkt) : "?"}</b></div>`).join("")
          + `<button class="btn" data-tztest="${esc(t.code)}" style="margin-top:8px">Stuur testmelding</button><span class="muted" data-tzres style="margin-left:8px"></span>`
          : `<p class="muted">Geen pushregistratie gekoppeld. Pushmeldingen staan uit, of de app is ouder dan versie 2.0.0 (build 56) / Android van 9 november.</p>`}
      </div>`).join("");
      out.querySelectorAll("[data-tztest]").forEach((b) => (b.onclick = async () => {
        const res = b.nextElementSibling; res.textContent = "Versturen…";
        try {
          const t = await api("POST", `/v1/beheer/toestel/${encodeURIComponent(b.dataset.tztest)}/test`);
          res.textContent = t.resultaten.map((x) => `${x.platform}: ${x.ok ? "verstuurd" : `mislukt (${x.status} ${x.reason || ""})`}`).join(" · ");
        } catch (e) { res.textContent = e.message; }
      }));
    } catch (e) { out.innerHTML = `<div class="card"><p style="color:var(--red)">${esc(e.message)}</p></div>`; }
  };
  $("tzForm").onsubmit = (e) => { e.preventDefault(); zoek(); };
  if (laatsteCode) zoek();
}

// Alle toestellen, met per toestel de schakelaar Heel Nederland (landelijke toegang, alleen via het beheer).
// GET /v1/beheer/toestellen?zoek=&landelijk=0|1&limit=100&offset=0, POST /v1/beheer/toestellen/landelijk {id, aan}
const TS = { zoek: "", landelijk: false, lijst: [], totaal: 0, gen: 0 };
const PLATFORM_ICON = { ios: "📱", ipados: "📱", macos: "💻", android: "🤖", tvos: "📺", watchos: "⌚️" };
async function toestellen(el) {
  el.innerHTML = `<div class="card"><div class="toolbar" style="align-items:center;margin-bottom:6px">
      <input type="search" id="tsZoek" placeholder="Zoek op code, model of platform" value="${esc(TS.zoek)}" autocomplete="off">
      <label class="switch-label"><input type="checkbox" id="tsLand" ${TS.landelijk ? "checked" : ""}> Alleen landelijk</label></div>
    <p class="muted" style="font-size:.8rem;margin:0">Met Heel Nederland krijgt een toestel alle P2000-meldingen van Nederland en kiest de gebruiker in de app het gebied. Andere toestellen merken niets.</p></div>
    <div class="card" style="padding:0"><div id="tsKop" class="muted" style="padding:12px 14px;font-size:.8rem"></div><div id="tsLijst"></div>
    <div style="padding:12px 14px;text-align:center"><button class="btn" id="tsMeer" hidden>Meer laden</button></div></div>`;
  let timerZoek = null;
  $("tsZoek").oninput = () => { clearTimeout(timerZoek); timerZoek = setTimeout(() => { TS.zoek = $("tsZoek").value.trim(); laad(true); }, 400); };
  $("tsZoek").onkeydown = (e) => { if (e.key === "Enter") { clearTimeout(timerZoek); TS.zoek = $("tsZoek").value.trim(); laad(true); } };
  $("tsLand").onchange = () => { TS.landelijk = $("tsLand").checked; laad(true); };
  $("tsMeer").onclick = () => laad(false);

  const rij = (t) => {
    const [naam] = PLATFORM[t.platform] || [t.platform || "?"];
    const sinds = t.landelijk && t.landelijk_sinds ? ` · landelijk sinds ${dt(t.landelijk_sinds)}` : "";
    return `<div class="item" style="cursor:default" data-tsid="${esc(t.id)}">
      <div style="font-size:1.4rem;width:28px;text-align:center" title="${esc(naam)}">${PLATFORM_ICON[t.platform] || "❔"}</div>
      <div class="grow" style="flex:1;min-width:0">
        <div><b style="font-family:monospace;font-size:1rem">${esc(t.code)}</b>
          <button class="link" data-tscopy="${esc(t.code)}" title="Kopieer code">⧉</button>
          ${t.landelijk ? `<span class="tag">Landelijk</span>` : ""}</div>
        <div>${esc(naam)} ${esc(t.os || "")}${t.model ? ` · ${esc(t.model)}` : ""}</div>
        <small>A-Alerts ${esc(t.app_version || "?")} (${esc(t.build || "?")}) · push ${t.push ? "aan" : "uit"} · laatst gezien ${ago(t.laatst)}${sinds}</small>
      </div>
      <label class="switch-label" title="Alle P2000-meldingen van Nederland voor dit toestel"><input type="checkbox" data-tsland="${esc(t.id)}" ${t.landelijk ? "checked" : ""}> Heel Nederland</label>
    </div>`;
  };
  const teken = () => {
    $("tsKop").textContent = `${TS.lijst.length} van ${TS.totaal} toestellen`;
    $("tsLijst").innerHTML = TS.lijst.length ? TS.lijst.map(rij).join("")
      : `<p class="muted" style="padding:0 14px 12px">${TS.zoek ? "Geen toestel gevonden met deze zoekterm." : "Er zijn nog geen toestellen."}</p>`;
    $("tsMeer").hidden = TS.lijst.length >= TS.totaal;
    $("tsLijst").querySelectorAll("[data-tscopy]").forEach((b) => (b.onclick = async () => {
      try { await navigator.clipboard.writeText(b.dataset.tscopy); toast("Code gekopieerd"); } catch { toast(b.dataset.tscopy); }
    }));
    $("tsLijst").querySelectorAll("[data-tsland]").forEach((c) => (c.onchange = async () => {
      const id = c.dataset.tsland, aan = c.checked;
      const i = TS.lijst.findIndex((x) => x.id === id);
      if (i < 0) return;
      const oud = TS.lijst[i];
      TS.lijst[i] = { ...oud, landelijk: aan }; // optimistisch
      c.disabled = true;
      try {
        TS.lijst[i] = await api("POST", "/v1/beheer/toestellen/landelijk", { id, aan });
        toast(`${oud.code}: Heel Nederland ${aan ? "aan" : "uit"}`);
      } catch (e) {
        TS.lijst[i] = oud;
        toast(`Heel Nederland ${aan ? "aanzetten" : "uitzetten"} mislukt: ${e.message}`);
      }
      teken();
    }));
  };
  const laad = async (opnieuw) => {
    const gen = ++TS.gen;
    const q = new URLSearchParams({ limit: "100", offset: String(opnieuw ? 0 : TS.lijst.length) });
    if (TS.zoek) q.set("zoek", TS.zoek);
    if (TS.landelijk) q.set("landelijk", "1");
    $("tsMeer").disabled = true;
    try {
      const r = await api("GET", `/v1/beheer/toestellen?${q}`);
      if (gen !== TS.gen) return;
      const bekend = new Set(opnieuw ? [] : TS.lijst.map((x) => x.id));
      TS.lijst = opnieuw ? r.toestellen : TS.lijst.concat(r.toestellen.filter((x) => !bekend.has(x.id)));
      TS.totaal = r.totaal;
      teken();
      $("updated").textContent = "Bijgewerkt " + new Date().toLocaleTimeString("nl-NL", { hour: "2-digit", minute: "2-digit" });
      $("error").hidden = true;
    } catch (e) {
      if (gen === TS.gen) { $("error").textContent = e.message; $("error").hidden = false; }
    } finally { if (gen === TS.gen && $("tsMeer")) $("tsMeer").disabled = false; }
  };
  await laad(true);
}

async function push(el) {
  const history = await api("GET", "/v1/beheer/push");
  el.innerHTML = `
    <div class="grid" style="grid-template-columns:repeat(auto-fill,minmax(360px,1fr))">
      <div class="card"><h2>Pushmelding versturen</h2>
        <form class="form" id="pf">
          <label>Titel<input name="title" value="A-Alerts" maxlength="120" required></label>
          <label>Bericht<textarea name="body" maxlength="1000" required></textarea></label>
          <div><b style="font-size:.85rem">Ontvangers</b> <small class="muted">(niets aangevinkt = iedereen)</small>
            <div class="chips" style="margin-top:8px">${PLAATSEN.map((p) => `<label><input type="checkbox" name="plaats" value="${p}"> ${p}</label>`).join("")}</div></div>
          <p class="muted" style="font-size:.8rem;margin:0">Gebruikers zonder plaatsfilter krijgen het bericht altijd. Het bericht gaat binnen een minuut de deur uit.</p>
          <div class="actions"><button class="btn primary" type="submit">Verstuur</button></div>
        </form>
      </div>
      <div class="card"><h2>Eerder verstuurd</h2>
        ${history.length ? history.map((b) => `<div class="row" style="align-items:flex-start"><div class="grow"><b>${esc(b.title)}</b><br>${esc(b.body)}<br><small>${dt(b.at)} · ${(b.plaatsen || []).length ? esc(b.plaatsen.join(", ")) : "Iedereen"} · ${b.ontvangers ?? 0} toestellen</small></div></div>`).join("") : `<p class="muted">Nog niets verstuurd</p>`}
      </div>
    </div>`;
  $("pf").onsubmit = async (e) => {
    e.preventDefault();
    const f = new FormData(e.target);
    const plaatsen = f.getAll("plaats");
    if (!confirm(`Pushmelding versturen naar ${plaatsen.length ? plaatsen.join(", ") : "iedereen"}?`)) return;
    const r = await api("POST", "/v1/beheer/push", { title: f.get("title"), body: f.get("body"), plaatsen });
    toast(`In de wachtrij voor ${r.queued} toestellen`);
    run();
  };
}

const DOCS = { privacy: "Privacyverklaring", cookies: "Cookies", terms: "Gebruiksvoorwaarden", disclaimer: "Disclaimer", hulp: "Hulp en veelgestelde vragen", mededeling: "Mededeling in de app (leeg = geen)", changelog: "Changelog" };
let doc = "privacy";
async function teksten(el) {
  const data = await api("GET", `/v1/beheer/content/${doc}`);
  const tabs = Object.entries(DOCS).map(([k, v]) => `<button class="btn${k === doc ? " primary" : ""}" data-doc="${k}">${v}</button>`).join("");
  if (doc === "changelog") {
    el.innerHTML = `<div class="toolbar">${tabs}</div>
      <div class="form" style="max-width:900px">
        <p class="muted" style="margin:0">De changelog staat in de app. Bewerk hem als JSON-lijst (nieuwste bovenaan).</p>
        <textarea class="code" id="cl">${esc(JSON.stringify(data, null, 2))}</textarea>
        <div class="actions"><button class="btn danger" id="creset">Standaard terugzetten</button><button class="btn primary" id="csave">Bewaar</button></div>
      </div>`;
    $("csave").onclick = async () => {
      let list;
      try { list = JSON.parse($("cl").value); } catch { return toast("Geen geldige JSON"); }
      await api("PUT", "/v1/beheer/content/changelog", list);
      toast("Bewaard");
    };
  } else {
    el.innerHTML = `<div class="toolbar">${tabs}</div>
      <div class="form" style="max-width:900px">
        <label>Titel<input id="ct" value="${esc(data?.title || "")}"></label>
        <label>Inhoud (HTML)<textarea class="code" id="cc">${esc(data?.content || "")}</textarea></label>
        <p class="muted" style="margin:0;font-size:.8rem">${data?.updated_at ? `Laatst aangepast ${ago(data.updated_at)} · ` : ""}Binnen 5 minuten zichtbaar in de app en op de website.</p>
        <div class="actions"><button class="btn danger" id="creset">Standaard terugzetten</button><button class="btn primary" id="csave">Bewaar</button></div>
      </div>`;
    $("csave").onclick = async () => {
      await api("PUT", `/v1/beheer/content/${doc}`, { title: $("ct").value, content: $("cc").value });
      toast("Bewaard");
      run();
    };
  }
  $("creset").onclick = async () => {
    if (!confirm("De standaardtekst terugzetten? Je aanpassingen gaan verloren.")) return;
    await api("DELETE", `/v1/beheer/content/${doc}`);
    toast("Teruggezet");
    run();
  };
  el.querySelectorAll("[data-doc]").forEach((b) => (b.onclick = () => { doc = b.dataset.doc; run(); }));
}

async function instellingen(el) {
  const me = await api("GET", "/v1/beheer/me");
  el.innerHTML = `
    <div class="grid">
      <div class="card"><h2>Account</h2>
        <div class="row"><span class="grow">Ingelogd als</span><b>${esc(me.user)}</b></div>
        <div class="row"><span class="grow">Sessie geldig tot</span><span>${new Date(me.expires).toLocaleDateString("nl-NL", { day: "numeric", month: "long", year: "numeric" })}</span></div>
        <p class="muted" style="font-size:.85rem">Wachtwoord wijzigen? Pas het GitHub-secret <code>BEHEER_PASSWORD</code> aan en start de workflow Worker. Iedereen wordt dan uitgelogd.</p>
        <div class="actions"><button class="btn danger" id="lo">Uitloggen</button></div>
      </div>
      <div class="card"><h2>Links</h2>
        <div class="row"><a href="https://a-alerts.nl" target="_blank" rel="noopener">a-alerts.nl</a></div>
        <div class="row"><a href="${API}/health" target="_blank" rel="noopener">API-status (health)</a></div>
        <div class="row"><a href="https://github.com/LRvdLinden/p2000-apeldoorn" target="_blank" rel="noopener">GitHub-repo</a></div>
      </div>
    </div>`;
  $("lo").onclick = logout;
}

// ------------------------------------------------------------------ start

if (token) showApp(); else showLogin();
