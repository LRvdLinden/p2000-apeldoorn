<?php
declare(strict_types=1);
/**
 * Statistics of a-alerts.nl (2.1.1): the categories P2000, Politie, Brandweer, Ambulance, Helikopters and
 * Hulpdienstlocaties, read from the same API as the apps (/v1/statistics/sources and the StatBlock endpoints) with the
 * server-side site token of _token.php. One renderer for every StatBlock. No news or messages on the website: only
 * statistics and public locations. A category whose source is not available (beschikbaar:false), switched off or hidden
 * in the beheer is not shown at all. Never a made-up number: 0, "onbekend" and "niet beschikbaar" are kept apart.
 */
require_once __DIR__ . '/_lib.php';

/** Category → endpoint, name, own A-Alerts icon(s) and colour key. Order as in the apps (without "Alle hulpdiensten"). */
const ST_CAT = [
  'p2000' => ['pad' => '/v1/statistics/p2000', 'naam' => 'P2000', 'kort' => 'Meldingen, unieke incidenten en inzetten van brandweer, ambulance en politie via P2000.',
    'icoon' => ['/assets/img/tegel_p2000.svg'], 'kleur' => 'p2000', 'match' => ['p2000', 'persalarm']],
  'politie' => ['pad' => '/v1/police/statistics', 'naam' => 'Politie', 'kort' => 'Geregistreerde misdrijven, overlast en reactietijden uit de open data van de politie.',
    'icoon' => ['/assets/img/icon_politie.png'], 'kleur' => 'politie', 'match' => ['politie', 'police']],
  'brandweer' => ['pad' => '/v1/fire/statistics', 'naam' => 'Brandweer', 'kort' => 'Incidenten, branden, opkomsttijden, kazernes en materieel uit de kerncijfers van de brandweer.',
    'icoon' => ['/assets/img/icon_brandweer.png'], 'kleur' => 'brandweer', 'match' => ['brandweer', 'fire', 'nipv']],
  'ambulance' => ['pad' => '/v1/ambulance/statistics', 'naam' => 'Ambulance', 'kort' => 'Inzetten, urgenties en responstijden uit de openbare cijfers van de ambulancezorg.',
    'icoon' => ['/assets/img/icon_ambulance.png'], 'kleur' => 'ambulance', 'match' => ['ambulance', 'rav']],
  'helikopters' => ['pad' => '/v1/helicopters/statistics', 'naam' => 'Helikopters', 'kort' => 'Waargenomen vluchten van Lifeliners, politie, Defensie en Kustwacht. Een vlucht is niet altijd een inzet.',
    'icoon' => ['/assets/img/icon_traumaheli.png'], 'kleur' => 'heli', 'match' => ['heli', 'adsb']],
  'hulpdienstlocaties' => ['pad' => '/v1/emergency-services/locations', 'naam' => 'Hulpdienstlocaties', 'kort' => 'Openbare locaties van politiebureaus, brandweerkazernes, ambulance- en MMT-standplaatsen.',
    'icoon' => ['/assets/img/rond_politie.png', '/assets/img/rond_brandweer.png', '/assets/img/rond_ambulance.png'], 'kleur' => 'overig', 'match' => ['locatie', 'locations']],
];
const ST_KLEUR = ['politie' => 'var(--politie)', 'brandweer' => 'var(--brandweer)', 'ambulance' => 'var(--ambulance)', 'heli' => '#16A34A', 'p2000' => '#7C3AED', 'overig' => '#6B7280'];
/** Tabs that need a map: those are in the apps, not on the website. */
const ST_ZONDER_WEB = ['kaart'];
const ST_GEO = [
  'land' => ['NL01', 'Heel Nederland'], 'provincie' => ['PV25', 'Provincie Gelderland'],
  'veiligheidsregio' => ['VR06', 'Veiligheidsregio Noord- en Oost-Gelderland'], 'ambulanceregio' => ['RAV06', 'Ambulanceregio Noord- en Oost-Gelderland'],
  'gemeente' => ['GM0200', 'Gemeente Apeldoorn'],
];

function st_kleur(?string $k): string { return ST_KLEUR[(string)$k] ?? ST_KLEUR['overig']; }

/** The sources per category from /v1/statistics/sources (cached 10 min). Null when the API does not answer. */
function st_bronnen(): ?array {
  $r = ap_api('/v1/statistics/sources', 600);
  if (!is_array($r)) return null;
  $lijst = array_is_list($r) ? $r : ($r['bronnen'] ?? $r['sources'] ?? $r['items'] ?? []);
  return array_values(array_filter($lijst, 'is_array'));
}

/** Category of a source (its categorie, else its id). */
function st_cat_van(array $b): ?string {
  // The categorie of the source decides; its id only when there is no categorie.
  $c = strtolower(trim((string)($b['categorie'] ?? ''))) ?: strtolower((string)($b['id'] ?? ''));
  foreach (ST_CAT as $id => $cat) foreach ($cat['match'] as $m) if (str_contains($c, $m)) return $id;
  return null;
}
/** News and messages (Politie API, RSS, safety-region feeds) are never on the website: only statistical sources count. */
function st_is_bericht(array $b): bool {
  return in_array(strtolower((string)($b['type'] ?? '')), ['rss'], true) || (bool)preg_match('/(^|_)(api|rss|nieuws|news|mik)$/', strtolower((string)($b['id'] ?? '')));
}

/** Usable sources of a category: active, available and not hidden. */
function st_bronnen_van(?array $bronnen, string $cat): array {
  // A source counts when it is on and not hidden, and it is available or has at least one tab with data (e.g. the
  // fire stations before the NIPV import). Tabs: tabs[].beschikbaar of /v1/statistics/sources (contract §9.2).
  return array_values(array_filter($bronnen ?? [], fn($b) => st_cat_van($b) === $cat && !st_is_bericht($b)
    && ($b['actief'] ?? true) !== false && empty($b['verborgen'])
    && (($b['beschikbaar'] ?? false) === true || st_tabs([$b]))));
}

/** Available tabs of a category (union over its sources, in order), without the hidden ones and the map. */
function st_tabs(array $bronnen): array {
  $tabs = [];
  foreach ($bronnen as $b) {
    $verborgen = array_map('strval', (array)($b['verborgen_tabs'] ?? []));
    foreach ((array)($b['tabs'] ?? []) as $t) {
      $t = is_array($t) ? $t : ['id' => (string)$t, 'label' => ucfirst((string)$t), 'beschikbaar' => true];
      $id = (string)($t['id'] ?? '');
      if ($id === '' || ($t['beschikbaar'] ?? true) === false || in_array($id, $verborgen, true) || in_array($id, ST_ZONDER_WEB, true)) continue;
      $tabs[$id] ??= (string)($t['label'] ?? ucfirst($id));
    }
  }
  return $tabs;
}

/** Filters the sources of a category support ("geo:gemeente", "periode:jaar", "vergelijk:vorigjaar", …). */
function st_filters(array $bronnen, ?array $blok = null): array {
  $f = [];
  foreach ($bronnen as $b) foreach ((array)($b['filters'] ?? []) as $x) $f[(string)$x] = true;
  foreach ((array)($blok['filters'] ?? []) as $x) $f[(string)$x] = true;
  return array_keys($f);
}

/** Years between the oldest and newest period of the sources (only what the sources say they have). */
function st_jaren(array $bronnen): array {
  $min = null; $max = null;
  foreach ($bronnen as $b) {
    if (preg_match('/(\d{4})/', (string)($b['oudste_periode'] ?? $b['state']['oudste'] ?? ''), $m)) $min = $min === null ? (int)$m[1] : min($min, (int)$m[1]);
    if (preg_match('/(\d{4})/', (string)($b['nieuwste_periode'] ?? $b['state']['nieuwste'] ?? ''), $m)) $max = $max === null ? (int)$m[1] : max($max, (int)$m[1]);
  }
  if ($min === null || $max === null || $max < $min || $max - $min > 40) return [];
  return range($max, $min);
}

function st_getal(mixed $v, int $dec = 0): string { return number_format((float)$v, $dec, ',', '.'); }

/** A figure with its unit; the status decides between a number, 0, "onbekend" and "niet beschikbaar". */
function st_waarde(array $k): string {
  $s = (string)($k['status'] ?? 'ok');
  if ($s === 'niet_beschikbaar') return '<span class="st-nb">niet beschikbaar</span>';
  if ($s === 'onbekend' || (!array_key_exists('waarde', $k) || $k['waarde'] === null) && $s !== 'nul') return '<span class="st-nb">onbekend</span>';
  $v = $s === 'nul' ? 0 : $k['waarde'];
  if (!is_numeric($v)) return ap_h($v);
  $e = strtolower((string)($k['eenheid'] ?? 'aantal'));
  $dec = floor((float)$v) == (float)$v ? 0 : 1;
  return match (true) {
    in_array($e, ['procent', '%', 'percentage'], true) => st_getal($v, 1) . '%',
    in_array($e, ['minuten', 'min'], true) => st_getal($v, $dec) . ' min',
    in_array($e, ['seconden', 's', 'sec'], true) => (float)$v >= 60 ? sprintf('%d:%02d min', intdiv((int)round((float)$v), 60), (int)round((float)$v) % 60) : st_getal($v) . ' s',
    $e === 'aantal' || $e === '' => st_getal($v, $dec),
    default => st_getal($v, $dec) . ' ' . ap_h($k['eenheid']),
  };
}

function st_kerncijfers(array $ks, string $standaard): string {
  if (!$ks) return '';
  $o = '<div class="st-k">';
  foreach ($ks as $k) {
    if (!is_array($k)) continue;
    $pct = $k['verandering_pct'] ?? null;
    $o .= '<div style="--k:' . st_kleur($k['kleur'] ?? $standaard) . '"><b>' . st_waarde($k) . '</b><span>' . ap_h($k['label'] ?? '') . '</span>';
    if (is_numeric($pct)) $o .= '<small class="' . ((float)$pct > 0 ? 'op' : ((float)$pct < 0 ? 'neer' : '')) . '">' . ((float)$pct > 0 ? '▲ +' : ((float)$pct < 0 ? '▼ ' : '')) . st_getal($pct, 1) . '% t.o.v. ' . (isset($k['vorige_label']) ? ap_h($k['vorige_label']) : 'vorige periode') . '</small>';
    if (is_numeric($k['per_1000'] ?? null)) $o .= '<small>' . st_getal($k['per_1000'], 1) . ' per 1.000 inwoners</small>';
    if (!empty($k['periode'])) $o .= '<small>' . ap_h(is_array($k['periode']) ? ($k['periode']['label'] ?? '') : $k['periode']) . (!empty($k['bron']) ? ' · ' . ap_h(is_array($k['bron']) ? ($k['bron']['naam'] ?? '') : $k['bron']) : '') . '</small>';
    $o .= '</div>';
  }
  return $o . '</div>';
}

/** Bars (staaf) or a line (lijn), with the comparison series next to it; every value in a tooltip. */
function st_reeks(array $r, string $standaard): string {
  $punten = array_values(array_filter((array)($r['punten'] ?? []), 'is_array'));
  if (!$punten) return '';
  $verg = array_values(array_filter((array)($r['vergelijk'] ?? []), 'is_array'));
  $kleur = st_kleur($r['kleur'] ?? $standaard);
  $max = max(1, ...array_map(fn($p) => (float)($p['waarde'] ?? 0), array_merge($punten, $verg)));
  $n = count($punten);
  $toon = fn(int $i) => $n <= 12 || $i === 0 || $i === $n - 1 || $i % (int)ceil($n / 6) === 0;
  $eh = (string)($r['eenheid'] ?? '');
  $fmt = fn($p) => $p === null || !array_key_exists('waarde', $p) || $p['waarde'] === null ? 'onbekend' : st_getal($p['waarde'], floor((float)$p['waarde']) == (float)$p['waarde'] ? 0 : 1) . ($eh && $eh !== 'aantal' ? " $eh" : '');
  $o = '<figure class="st-g"><figcaption>' . ap_h($r['label'] ?? '') . '</figcaption>';
  if (($r['type'] ?? 'staaf') === 'lijn') {
    $W = 600; $H = 170; $x = fn($i) => 8 + ($n > 1 ? $i * ($W - 16) / ($n - 1) : ($W - 16) / 2); $y = fn($v) => $H - 22 - (float)$v / $max * ($H - 36);
    $pad = function (array $ps) use ($x, $y) { $d = ''; foreach ($ps as $i => $p) if (isset($p['waarde'])) $d .= ($d === '' ? 'M' : 'L') . round($x($i), 1) . ',' . round($y($p['waarde']), 1); return $d; };
    $o .= '<svg class="st-lijn" viewBox="0 0 ' . $W . ' ' . $H . '" role="img" aria-label="' . ap_h(($r['label'] ?? '') . ': ' . implode(', ', array_map(fn($p) => ($p['label'] ?? $p['x'] ?? '') . ' ' . $fmt($p), $punten))) . '">';
    $o .= '<line x1="0" x2="' . $W . '" y1="' . ($H - 22) . '" y2="' . ($H - 22) . '" class="st-as"/>';
    if ($verg) $o .= '<path d="' . $pad($verg) . '" fill="none" stroke="var(--muted)" stroke-width="2" stroke-dasharray="5 4" opacity=".7"/>';
    $o .= '<path d="' . $pad($punten) . '" fill="none" stroke="' . $kleur . '" stroke-width="3" stroke-linejoin="round" stroke-linecap="round"/>';
    foreach ($punten as $i => $p) {
      if (!isset($p['waarde'])) continue;
      $v = $verg[$i] ?? null;
      $o .= '<circle cx="' . round($x($i), 1) . '" cy="' . round($y($p['waarde']), 1) . '" r="5" fill="' . $kleur . '"' . (!empty($p['voorlopig']) ? ' fill-opacity=".45"' : '') . ' tabindex="0"><title>' . ap_h(($p['label'] ?? $p['x'] ?? '') . ': ' . $fmt($p) . (!empty($p['voorlopig']) ? ' (voorlopig)' : '') . ($v ? ' · vergelijking ' . ($v['label'] ?? $v['x'] ?? '') . ': ' . $fmt($v) : '')) . '</title></circle>';
      if ($toon($i)) $o .= '<text x="' . round($x($i), 1) . '" y="' . ($H - 5) . '" text-anchor="middle">' . ap_h($p['label'] ?? $p['x'] ?? '') . '</text>';
    }
    $o .= '</svg>';
  } else {
    $o .= '<div class="pb st-pb" role="img" aria-label="' . ap_h(($r['label'] ?? '') . ': ' . implode(', ', array_map(fn($p) => ($p['label'] ?? $p['x'] ?? '') . ' ' . $fmt($p), $punten))) . '">';
    foreach ($punten as $i => $p) {
      $v = $verg[$i] ?? null;
      $h = (int)round(100 * (float)($p['waarde'] ?? 0) / $max);
      $o .= '<div class="pb-k" tabindex="0" title="' . ap_h(($p['label'] ?? $p['x'] ?? '') . ': ' . $fmt($p) . (!empty($p['voorlopig']) ? ' (voorlopig)' : '') . ($v ? ' · vergelijking ' . ($v['label'] ?? $v['x'] ?? '') . ': ' . $fmt($v) : '')) . '"><div class="st-duo">';
      if ($v) $o .= '<div class="pb-s st-vg" style="height:' . max(isset($v['waarde']) && $v['waarde'] ? 3 : 0, (int)round(100 * (float)($v['waarde'] ?? 0) / $max)) . '%"></div>';
      $o .= '<div class="pb-s" style="height:' . max(!empty($p['waarde']) ? 3 : 0, $h) . '%;background:' . $kleur . (!empty($p['voorlopig']) ? ';opacity:.5' : '') . '"></div></div><span>' . ($toon($i) ? ap_h($p['label'] ?? $p['x'] ?? '') : '') . '</span></div>';
    }
    $o .= '</div>';
  }
  if ($verg) $o .= '<p class="st-leg"><i style="background:' . $kleur . '"></i>' . ap_h($r['label_huidig'] ?? 'Deze periode') . ' <i class="st-vgl"></i>' . ap_h($r['label_vergelijk'] ?? 'Vergelijking') . '</p>';
  if (array_filter($punten, fn($p) => !empty($p['voorlopig']))) $o .= '<p class="pg">Lichtere waarden zijn voorlopig.</p>';
  return $o . '</figure>';
}

/** Distribution: horizontal bars (hbar) or a donut, with the share. */
function st_verdeling(array $d, string $standaard): string {
  $items = array_values(array_filter((array)($d['items'] ?? []), 'is_array'));
  if (!$items) return '';
  $kleur = st_kleur($d['kleur'] ?? $standaard);
  $o = '<figure class="st-g"><figcaption>' . ap_h($d['label'] ?? '') . '</figcaption>';
  $tot = array_sum(array_map(fn($i) => (float)($i['waarde'] ?? 0), $items)) ?: 1;
  if (($d['type'] ?? 'hbar') === 'donut') {
    $pal = ['#7C3AED', '#2563EB', '#DC2626', '#F4C400', '#16A34A', '#EA580C', '#0891B2', '#6B7280'];
    $hoek = 0.0; $stops = [];
    foreach ($items as $i => $it) {
      $c = isset($it['kleur']) ? st_kleur($it['kleur']) : $pal[$i % count($pal)];
      $a = 360 * (float)($it['waarde'] ?? 0) / $tot; $stops[] = "$c {$hoek}deg " . ($hoek + $a) . 'deg'; $hoek += $a; $items[$i]['_c'] = $c;
    }
    $o .= '<div class="st-donut"><div class="st-ring" role="img" aria-label="' . ap_h(implode(', ', array_map(fn($i) => ($i['label'] ?? '') . ' ' . st_getal($i['waarde'] ?? 0), $items))) . '" style="background:conic-gradient(' . implode(',', $stops) . ')"></div><ul>';
    foreach ($items as $it) $o .= '<li tabindex="0" title="' . ap_h(($it['label'] ?? '') . ': ' . st_getal($it['waarde'] ?? 0)) . '"><i style="background:' . $it['_c'] . '"></i>' . ap_h($it['label'] ?? '') . '<b>' . st_getal($it['waarde'] ?? 0) . '</b><small>' . st_getal($it['aandeel'] ?? 100 * (float)($it['waarde'] ?? 0) / $tot, 1) . '%</small></li>';
    $o .= '</ul></div>';
  } else {
    $max = max(1, ...array_map(fn($i) => (float)($i['waarde'] ?? 0), $items));
    $o .= '<ul class="st-hb">';
    foreach (array_slice($items, 0, 25) as $it) {
      $o .= '<li tabindex="0" title="' . ap_h(($it['label'] ?? '') . ': ' . st_getal($it['waarde'] ?? 0)) . '"><span>' . ap_h($it['label'] ?? '') . '</span><b>' . st_getal($it['waarde'] ?? 0, floor((float)($it['waarde'] ?? 0)) == (float)($it['waarde'] ?? 0) ? 0 : 1) . (isset($it['aandeel']) ? ' <small>' . st_getal($it['aandeel'], 1) . '%</small>' : '') . '</b><i style="width:' . round(100 * (float)($it['waarde'] ?? 0) / $max, 1) . '%;background:' . (isset($it['kleur']) ? st_kleur($it['kleur']) : $kleur) . '"></i></li>';
    }
    $o .= '</ul>';
  }
  return $o . '</figure>';
}

/** Heatmap hour × day: colour intensity, value in the tooltip. */
function st_heatmap(array $h, string $standaard): string {
  $x = (array)($h['x'] ?? []); $y = (array)($h['y'] ?? []); $w = (array)($h['waarden'] ?? []);
  if (!$x || !$y || !$w) return '';
  $max = 1; foreach ($w as $rij) foreach ((array)$rij as $v) $max = max($max, (float)$v);
  $o = '<figure class="st-g"><figcaption>' . ap_h($h['label'] ?? 'Drukte per uur en dag') . '</figcaption><div class="st-hm" style="--n:' . count($x) . ';--k:' . st_kleur($h['kleur'] ?? $standaard) . '"><span></span>';
  foreach ($x as $i => $l) $o .= '<span class="st-hx">' . ($i % 3 === 0 ? ap_h($l) : '') . '</span>';
  foreach ($y as $j => $dag) {
    $o .= '<span class="st-hy">' . ap_h($dag) . '</span>';
    foreach ($x as $i => $l) { $v = (float)($w[$j][$i] ?? 0); $o .= '<i tabindex="0" title="' . ap_h("$dag $l:00 – " . st_getal($v)) . '" style="opacity:' . round(0.08 + 0.92 * $v / $max, 2) . '"></i>'; }
  }
  return $o . '</div></figure>';
}

/** A table {kolommen:[], rijen:[[]]} or a list of objects. */
function st_tabel(mixed $t): string {
  if (!is_array($t)) return '';
  $kol = $t['kolommen'] ?? null; $rijen = $t['rijen'] ?? null;
  if (!$kol && array_is_list($t) && isset($t[0]) && is_array($t[0])) { $kol = array_keys($t[0]); $rijen = array_map('array_values', $t); }
  if (!$kol || !$rijen) return '';
  $kol = array_map(fn($k) => is_array($k) ? ($k['label'] ?? $k['id'] ?? '') : $k, $kol);
  $o = '<div class="st-tw"><table class="st-t">' . (!empty($t['label']) ? '<caption>' . ap_h($t['label']) . '</caption>' : '') . '<thead><tr>' . implode('', array_map(fn($k) => '<th>' . ap_h($k) . '</th>', $kol)) . '</tr></thead><tbody>';
  foreach (array_slice($rijen, 0, 200) as $r) $o .= '<tr>' . implode('', array_map(fn($c) => '<td>' . (is_numeric($c) ? st_getal($c, floor((float)$c) == (float)$c ? 0 : 1) : ap_h(is_scalar($c) ? $c : '')) . '</td>', (array)$r)) . '</tr>';
  return $o . '</tbody></table></div>';
}

/** Public locations (Hulpdienstlocaties): name, address, place, municipality, region, type, opening hours, source. */
function st_locaties(array $items): string {
  $items = array_values(array_filter($items, 'is_array'));
  if (!$items) return '<p class="pg">Geen locaties voor dit gebied.</p>';
  $o = '<div class="st-tw"><table class="st-t"><thead><tr><th>Naam</th><th>Adres</th><th>Plaats</th><th>Type</th><th>Openingstijden</th><th>Bron</th></tr></thead><tbody>';
  foreach ($items as $l) {
    $adres = trim((string)($l['adres'] ?? '') . (!empty($l['postcode']) ? ', ' . $l['postcode'] : ''));
    $plaats = trim(implode(' · ', array_filter([(string)($l['plaats'] ?? ''), (string)($l['gemeente'] ?? '') !== (string)($l['plaats'] ?? '') ? (string)($l['gemeente'] ?? '') : ''])));
    $ot = $l['openingstijden'] ?? '';
    $bron = $l['bron'] ?? ''; if (is_string($bron) && !empty($l['bronvermelding'])) $bron = $l['bronvermelding'];
    $naam = !empty($l['url']) && preg_match('~^https://~', (string)$l['url']) ? '<a href="' . ap_h($l['url']) . '" rel="noopener">' . ap_h($l['naam'] ?? '') . '</a>' : ap_h($l['naam'] ?? '');
    $o .= '<tr><td><b>' . $naam . '</b>' . (!empty($l['telefoon']) ? '<br><small>' . ap_h($l['telefoon']) . '</small>' : '') . '</td><td>' . ap_h($adres) . '</td><td>' . ap_h($plaats) . '</td><td>' . ap_h($l['type_label'] ?? $l['type'] ?? '') . '</td><td>' . ap_h(is_array($ot) ? implode(', ', array_map(fn($k, $v) => is_string($k) ? "$k $v" : (string)$v, array_keys($ot), $ot)) : $ot) . '</td><td>'
      . (is_array($bron) ? (!empty($bron['url']) ? '<a href="' . ap_h($bron['url']) . '" rel="noopener">' . ap_h($bron['naam'] ?? 'bron') . '</a>' : ap_h($bron['naam'] ?? '')) : ap_h($bron)) . '</td></tr>';
  }
  return $o . '</tbody></table></div>';
}

/** Generic list of items (e.g. observed helicopter flights): known columns with Dutch headers, times formatted. */
function st_items(array $items): string {
  $items = array_values(array_filter($items, 'is_array'));
  if (!$items) return '<p class="pg">Geen gegevens in deze periode.</p>';
  $namen = ['naam' => 'Naam', 'soort' => 'Soort', 'registratie' => 'Registratie', 'start' => 'Start', 'einde' => 'Einde', 'duur_min' => 'Duur (min)', 'regio' => 'Regio', 'plaats' => 'Plaats', 'gemeente' => 'Gemeente'];
  $kol = array_values(array_filter(array_keys($namen), fn($k) => array_key_exists($k, $items[0])));
  if (!$kol) $kol = array_values(array_filter(array_keys($items[0]), fn($k) => is_scalar($items[0][$k]) && !in_array($k, ['id', 'lat', 'lon', 'afbeelding', 'heli'], true)));
  $o = '<div class="st-tw"><table class="st-t"><thead><tr>' . implode('', array_map(fn($k) => '<th>' . ap_h($namen[$k] ?? ucfirst(str_replace('_', ' ', $k))) . '</th>', $kol)) . '</tr></thead><tbody>';
  foreach (array_slice($items, 0, 200) as $it) {
    $o .= '<tr>' . implode('', array_map(function ($k) use ($it) {
      $v = $it[$k] ?? '';
      if (is_string($v) && preg_match('/^\d{4}-\d\d-\d\dT/', $v)) return '<td>' . ap_h(ap_tijd($v)) . '</td>';
      return '<td>' . (is_numeric($v) ? st_getal($v) : ap_h(is_scalar($v) ? $v : '')) . '</td>';
    }, $kol)) . '</tr>';
  }
  return $o . '</tbody></table></div>';
}

/** Source line under every official statistic: source, period, publication, sync, provisional, geo level, unit. */
function st_bron(array $blok): string {
  $b = is_array($blok['bron'] ?? null) ? $blok['bron'] : ['naam' => (string)($blok['bron'] ?? '')];
  $eenheden = [];
  foreach (array_merge((array)($blok['kerncijfers'] ?? []), (array)($blok['reeksen'] ?? [])) as $x) if (is_array($x) && !empty($x['eenheid'])) $eenheden[(string)$x['eenheid']] = true;
  $per = $blok['periode'] ?? null;
  $r = [];
  if (!empty($b['naam'])) $r['Bron'] = (!empty($b['url']) ? '<a href="' . ap_h($b['url']) . '" rel="noopener">' . ap_h($b['naam']) . '</a>' : ap_h($b['naam'])) . (!empty($b['licentie']) ? ' · licentie ' . ap_h($b['licentie']) : '');
  if (!empty($b['bronvermelding'])) $r['Bronvermelding'] = ap_h($b['bronvermelding']);
  if (is_array($per)) $r['Gegevensperiode'] = ap_h($per['label'] ?? trim(($per['van'] ?? '') . ' – ' . ($per['tot'] ?? ''), ' –'));
  if (!empty($blok['gepubliceerd'])) $r['Laatste publicatie'] = ap_h(ap_tijd($blok['gepubliceerd']));
  if (!empty($blok['gesynchroniseerd'])) $r['Laatst opgehaald'] = ap_h(ap_tijd($blok['gesynchroniseerd']));
  if (is_array($blok['geo'] ?? null)) $r['Gebied'] = ap_h(trim(($blok['geo']['naam'] ?? '') . (!empty($blok['geo']['niveau']) ? ' (' . $blok['geo']['niveau'] . ')' : '')));
  if ($eenheden) $r['Eenheid'] = ap_h(implode(', ', array_keys($eenheden)));
  if (!$r) return '';
  $o = '<dl class="st-bron">';
  foreach ($r as $k => $v) $o .= "<div><dt>$k</dt><dd>$v</dd></div>";
  if (!empty($blok['voorlopig'])) $o .= '<div><dt>Status</dt><dd>Voorlopige cijfers; de bron kan ze nog aanpassen.</dd></div>';
  return $o . '</dl>';
}

/** Whole StatBlock (key figures, series, distributions, heatmap, table, locations, source). */
function st_blok(array $blok, string $standaard, string $cat = ''): string {
  if (($blok['beschikbaar'] ?? true) === false) return '<p class="pg">Dit onderdeel is nu niet beschikbaar' . (!empty($blok['reden']) ? ': ' . ap_h($blok['reden']) : '') . '.</p>';
  $o = st_kerncijfers(array_values(array_filter((array)($blok['kerncijfers'] ?? []), 'is_array')), $standaard);
  $g = '';
  foreach ((array)($blok['reeksen'] ?? []) as $r) if (is_array($r)) $g .= st_reeks($r, $standaard);
  foreach ((array)($blok['verdelingen'] ?? []) as $d) if (is_array($d)) $g .= st_verdeling($d, $standaard);
  if (is_array($blok['heatmap'] ?? null)) $g .= st_heatmap($blok['heatmap'], $standaard);
  if ($g !== '') $o .= '<div class="st-gs">' . $g . '</div>';
  $o .= st_tabel($blok['tabel'] ?? null);
  if (is_array($blok['items'] ?? null)) $o .= ($cat === 'hulpdienstlocaties' || array_key_exists('adres', (array)($blok['items'][0] ?? [])) ? st_locaties($blok['items']) : st_items($blok['items']));
  if ($o === '') $o = '<p class="pg">Voor deze keuze zijn er geen cijfers.</p>';
  return $o . st_bron($blok);
}

/** Card of a category for the overview (icon, title, short text, at most two key figures). */
function st_kaart(string $id, array $kern = []): string {
  $c = ST_CAT[$id];
  $ic = implode('', array_map(fn($s) => '<img src="' . $s . '" alt="" width="40" height="40" loading="lazy">', $c['icoon']));
  $k = '';
  foreach (array_slice($kern, 0, 2) as $x) if (is_array($x)) $k .= '<span><b>' . st_waarde($x) . '</b> ' . ap_h($x['label'] ?? '') . (!empty($x['periode']) ? ' <small>(' . ap_h(is_array($x['periode']) ? ($x['periode']['label'] ?? '') : $x['periode']) . ')</small>' : '') . '</span>';
  return '<a class="st-cat" href="/statistieken/' . $id . '" style="--k:' . st_kleur($c['kleur']) . '"><span class="st-ic' . (count($c['icoon']) > 1 ? ' st-ic3' : '') . '">' . $ic . '</span><span class="st-ct"><b>' . ap_h($c['naam']) . '</b><span>' . ap_h($c['kort']) . '</span>' . ($k !== '' ? '<span class="st-kc">' . $k . '</span>' : '') . '</span><span class="st-pijl" aria-hidden="true">›</span></a>';
}
