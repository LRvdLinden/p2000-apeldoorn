// Which version of A-Alerts is live in the App Store, per platform (iOS and macOS apart: their timing can differ):
// the newest version in App Store Connect with the state "Ready for Distribution" (READY_FOR_DISTRIBUTION, formerly
// READY_FOR_SALE) and its build number. Writes website/downloads/apple.json {ios, macos}; api.a-alerts.nl reads that
// and sends one push per platform to the iPhones/iPads or the Macs on an older build (tap opens the App Store).
// Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_P8 (App Store Connect API key). Never logs a secret.
import crypto from "node:crypto";
import fs from "node:fs";

const APP_ID = "6829732272";
const STORE_URL = "https://apps.apple.com/nl/app/a-alerts/id6829732272";
const OUT = "website/downloads/apple.json";
const { ASC_KEY_ID, ASC_ISSUER_ID } = process.env;
let p8 = (process.env.ASC_P8 || "").trim();
if (!ASC_KEY_ID || !ASC_ISSUER_ID || !p8) { console.log("::warning::App Store Connect-secrets ontbreken (ASC_KEY_ID, ASC_ISSUER_ID, ASC_P8)"); process.exit(0); }
if (!p8.includes("BEGIN")) p8 = `-----BEGIN PRIVATE KEY-----\n${p8.replace(/\s+/g, "")}\n-----END PRIVATE KEY-----`;

const b64 = (o) => Buffer.from(typeof o === "string" ? o : JSON.stringify(o)).toString("base64url");
const now = Math.floor(Date.now() / 1000);
const head = b64({ alg: "ES256", kid: ASC_KEY_ID.trim(), typ: "JWT" });
const body = b64({ iss: ASC_ISSUER_ID.trim(), iat: now, exp: now + 600, aud: "appstoreconnect-v1" });
const sig = crypto.sign("sha256", Buffer.from(`${head}.${body}`), { key: p8, dsaEncoding: "ieee-p1363" }).toString("base64url");
const jwt = `${head}.${body}.${sig}`;

const cmp = (a, b) => { const x = a.split(".").map(Number), y = b.split(".").map(Number); for (let i = 0; i < 4; i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) - (y[i] || 0); return 0; };

/** The newest version of one platform (IOS or MAC_OS) that is on "Ready for Distribution", with its build. */
async function live(platform) {
  const url = `https://api.appstoreconnect.apple.com/v1/apps/${APP_ID}/appStoreVersions?filter[platform]=${platform}&limit=10&include=build&fields[builds]=version&fields[appStoreVersions]=versionString,appStoreState,appVersionState,build`;
  const res = await fetch(url, { headers: { authorization: `Bearer ${jwt}` } });
  if (!res.ok) throw new Error(`App Store Connect ${platform} HTTP ${res.status}`);
  const json = await res.json();
  const builds = new Map((json.included || []).filter((i) => i.type === "builds").map((b) => [b.id, b.attributes.version]));
  for (const v of (json.data || []).slice(0, 3)) console.log(`${platform} ${v.attributes.versionString}: ${v.attributes.appVersionState || v.attributes.appStoreState}`);
  const klaar = (json.data || []).filter((v) => v.attributes.appVersionState === "READY_FOR_DISTRIBUTION" || v.attributes.appStoreState === "READY_FOR_SALE")
    .sort((a, b) => cmp(b.attributes.versionString, a.attributes.versionString));
  if (!klaar.length) return null;
  const v = klaar[0];
  return { version: v.attributes.versionString, build: Number(builds.get(v.relationships?.build?.data?.id)) || null, url: STORE_URL };
}

const oud = fs.existsSync(OUT) ? JSON.parse(fs.readFileSync(OUT, "utf8")) : {};
const nieuw = { ...oud };
let veranderd = [];
for (const [key, platform] of [["ios", "IOS"], ["macos", "MAC_OS"]]) {
  const info = await live(platform);
  if (!info) continue;
  const o = oud[key];
  if (o && o.version === info.version && o.build === info.build) { console.log(`${platform} ongewijzigd: ${info.version} (${info.build})`); continue; }
  nieuw[key] = { ...info, sinds: new Date().toISOString() };
  veranderd.push(`${key === "ios" ? "iOS" : "macOS"} ${info.version} (${info.build})`);
}
if (!veranderd.length) process.exit(0);
fs.writeFileSync(OUT, JSON.stringify(nieuw, null, 1) + "\n");
console.log(`Nieuw op Ready for Distribution: ${veranderd.join(", ")}`);
fs.appendFileSync(process.env.GITHUB_OUTPUT || "/dev/null", `nieuw=true\nwat=${veranderd.join(", ")}\n`);
