<?php
declare(strict_types=1);
// /statistieken/{categorie}: P2000, Politie, Brandweer, Ambulance, Helikopters or Hulpdienstlocaties with their tabs,
// filters (area, year, comparison) and charts, from the same API as the apps. Unavailable categories give a 404.
require __DIR__ . '/_stat.php';

$cat = (string)($_GET['c'] ?? '');
if (!isset(ST_CAT[$cat])) ap_niet_gevonden('Deze statistiek bestaat niet.');
$c = ST_CAT[$cat];
$alle = st_bronnen();
$bronnen = st_bronnen_van($alle, $cat);
if (!$bronnen) ap_niet_gevonden('Deze statistieken zijn nu niet beschikbaar.');

$tabs = st_tabs($bronnen);
if (!$tabs) $tabs = ['overzicht' => 'Overzicht'];
$tab = (string)($_GET['tab'] ?? array_key_first($tabs));
if (!isset($tabs[$tab])) $tab = (string)array_key_first($tabs);

// Filters: only what the source supports. The area starts at the municipality of Apeldoorn when the source has it.
$filters = st_filters($bronnen);
$geoKeuzes = [];
foreach (ST_GEO as $niveau => [$code, $naam]) if (in_array("geo:$niveau", $filters, true)) $geoKeuzes[$code] = $naam;
$wijken = [];
if (in_array('geo:wijk', $filters, true) && isset($geoKeuzes['GM0200'])) {
  $w = ap_api('/v1/regions?niveau=wijk&parent=GM0200', 86400);
  foreach ((is_array($w) ? (array_is_list($w) ? $w : ($w['items'] ?? [])) : []) as $x) if (is_array($x) && !empty($x['code'])) $wijken[(string)$x['code']] = (string)($x['naam'] ?? $x['code']);
  asort($wijken);
}
$geo = (string)($_GET['geo'] ?? '');
if (!isset($geoKeuzes[$geo]) && !isset($wijken[$geo])) $geo = isset($geoKeuzes['GM0200']) ? 'GM0200' : (string)(array_key_first($geoKeuzes) ?? '');
$jaren = in_array('periode:jaar', $filters, true) ? st_jaren($bronnen) : [];
$jaar = (int)($_GET['jaar'] ?? 0); if (!in_array($jaar, $jaren, true)) $jaar = 0;
$kanVergelijk = in_array('vergelijk:vorigjaar', $filters, true) || in_array('vergelijk:vorige', $filters, true);
$vergelijk = $kanVergelijk && in_array($_GET['vergelijk'] ?? '', ['vorigjaar', 'vorige'], true) ? (string)$_GET['vergelijk'] : '';

$q = ['tab' => $tab];
if ($geo !== '') $q['geo'] = $geo;
if ($jaar) { $q['jaar'] = $jaar; $q['periode'] = 'jaar'; }
if ($vergelijk) $q['vergelijk'] = $vergelijk;
if ($cat === 'hulpdienstlocaties') {
  if (in_array($tab, ['politie', 'brandweer', 'ambulance', 'mmt', 'overig'], true)) $q['type'] = $tab;
  $q['per_pagina'] = 100; $q['pagina'] = max(1, (int)($_GET['pagina'] ?? 1));
}
$blok = ap_api($c['pad'] . '?' . http_build_query($q), 900);
// The locations endpoint may answer with a plain list: show it as items.
if (is_array($blok) && array_is_list($blok)) $blok = ['items' => $blok];

$url = fn(array $extra) => '/statistieken/' . $cat . (($p = http_build_query(array_filter(array_merge(['tab' => $tab === array_key_first($tabs) ? null : $tab, 'geo' => $geo !== '' && $geo !== 'GM0200' ? $geo : null, 'jaar' => $jaar ?: null, 'vergelijk' => $vergelijk ?: null], $extra), fn($v) => $v !== null && $v !== ''))) !== '' ? "?$p" : '');
$isStandaard = $tab === array_key_first($tabs) && ($geo === '' || $geo === 'GM0200') && !$jaar && !$vergelijk && empty($_GET['pagina']);
$gebied = $geoKeuzes[$geo] ?? $wijken[$geo] ?? '';
ap_kop(['titel' => $c['naam'] . '-statistieken' . ($tab !== array_key_first($tabs) ? ': ' . $tabs[$tab] : '') . ($gebied ? " – $gebied" : ''),
  'omschrijving' => $c['kort'] . ' Met grafieken, vergelijkingen en de bron bij elk cijfer.',
  'pad' => $url([]), 'nav' => 'stat', 'index' => $isStandaard, 'css' => ['/assets/css/statistieken.css?v=1'],
  'ld' => ['@context' => 'https://schema.org', '@type' => 'Dataset', 'name' => $c['naam'] . '-statistieken op A-Alerts', 'description' => $c['kort'], 'url' => AP_SITE . '/statistieken/' . $cat,
    'isAccessibleForFree' => true, 'inLanguage' => 'nl-NL', 'creator' => ['@type' => 'Organization', 'name' => 'A-Alerts', 'url' => AP_SITE . '/'],
    'isBasedOn' => array_values(array_filter(array_map(fn($b) => $b['url'] ?? null, $bronnen)))]]);
?>
<article class="pa st">
  <p class="st-terug"><a href="/statistieken">‹ Alle statistieken</a></p>
  <div class="st-kop" style="--k:<?= st_kleur($c['kleur']) ?>">
    <span class="st-ic<?= count($c['icoon']) > 1 ? ' st-ic3' : '' ?>"><?php foreach ($c['icoon'] as $s): ?><img src="<?= $s ?>" alt="" width="48" height="48"><?php endforeach; ?></span>
    <div><h1><?= ap_h($c['naam']) ?></h1><p class="pa-m"><?= ap_h($c['kort']) ?></p></div>
  </div>

  <?php if (count($tabs) > 1): ?>
  <nav class="st-tabs" aria-label="Onderdelen"><?php foreach ($tabs as $id => $label): ?><a href="<?= ap_h('/statistieken/' . $cat . (($p = http_build_query(array_filter(['tab' => $id === array_key_first($tabs) ? null : $id, 'geo' => $geo !== '' && $geo !== 'GM0200' ? $geo : null, 'jaar' => $jaar ?: null, 'vergelijk' => $vergelijk ?: null]))) !== '' ? "?$p" : '')) ?>"<?= $id === $tab ? ' aria-current="page"' : '' ?>><?= ap_h($label) ?></a><?php endforeach; ?></nav>
  <?php endif; ?>

  <?php if ($geoKeuzes || $wijken || $jaren || $kanVergelijk): ?>
  <form class="st-f" method="get" action="/statistieken/<?= $cat ?>">
    <?php if ($tab !== array_key_first($tabs)): ?><input type="hidden" name="tab" value="<?= ap_h($tab) ?>"><?php endif; ?>
    <?php if ($geoKeuzes || $wijken): ?><label>Gebied<select name="geo">
      <?php foreach ($geoKeuzes as $k => $n): ?><option value="<?= ap_h($k) ?>"<?= $k === $geo ? ' selected' : '' ?>><?= ap_h($n) ?></option><?php endforeach; ?>
      <?php if ($wijken): ?><optgroup label="Wijken in Apeldoorn"><?php foreach ($wijken as $k => $n): ?><option value="<?= ap_h($k) ?>"<?= $k === $geo ? ' selected' : '' ?>><?= ap_h($n) ?></option><?php endforeach; ?></optgroup><?php endif; ?>
    </select></label><?php endif; ?>
    <?php if ($jaren): ?><label>Jaar<select name="jaar"><option value="">Nieuwste</option><?php foreach ($jaren as $j): ?><option value="<?= $j ?>"<?= $j === $jaar ? ' selected' : '' ?>><?= $j ?></option><?php endforeach; ?></select></label><?php endif; ?>
    <?php if ($kanVergelijk): ?><label>Vergelijken<select name="vergelijk"><option value="">Niet vergelijken</option>
      <?php if (in_array('vergelijk:vorige', $filters, true)): ?><option value="vorige"<?= $vergelijk === 'vorige' ? ' selected' : '' ?>>Met de vorige periode</option><?php endif; ?>
      <?php if (in_array('vergelijk:vorigjaar', $filters, true)): ?><option value="vorigjaar"<?= $vergelijk === 'vorigjaar' ? ' selected' : '' ?>>Met dezelfde periode vorig jaar</option><?php endif; ?>
    </select></label><?php endif; ?>
    <button class="pk-knop" type="submit">Toon</button>
  </form>
  <?php endif; ?>

  <?php if (!is_array($blok)): ?>
  <p>De cijfers zijn nu niet beschikbaar. Probeer het straks opnieuw.</p>
  <?php else: ?>
  <h2 class="st-h"><?= ap_h($tabs[$tab]) ?><?php if (is_array($blok['periode'] ?? null) && !empty($blok['periode']['label'])): ?> <small><?= ap_h($blok['periode']['label']) ?></small><?php endif; ?></h2>
  <?= st_blok($blok, $c['kleur'], $cat) ?>
  <?php if ($cat === 'hulpdienstlocaties' && is_array($blok['items'] ?? null)): $pg = max(1, (int)($_GET['pagina'] ?? 1)); ?>
  <p class="st-pag"><?php if ($pg > 1): ?><a href="<?= ap_h($url(['pagina' => $pg - 1])) ?>">‹ Vorige</a><?php endif; ?><?php if ($pg * 100 < (int)($blok['meta']['totaal'] ?? (count($blok['items']) >= 100 ? PHP_INT_MAX : 0))): ?><a href="<?= ap_h($url(['pagina' => $pg + 1])) ?>">Volgende ›</a><?php endif; ?></p>
  <?php endif; ?>
  <?php endif; ?>

  <?php if ($cat === 'politie'): ?>
  <p class="pg">Dit zijn officiële, geregistreerde politiecijfers per periode. Het zijn geen live meldingen van de meldkamer of P2000.</p>
  <?php elseif ($cat === 'helikopters'): ?>
  <p class="pg">Waargenomen vluchten komen uit openbare ADS-B-signalen. Een waargenomen vlucht is niet automatisch een inzet bij een incident.</p>
  <?php elseif ($cat === 'p2000'): ?>
  <p class="pg">Berichten, unieke incidenten en inzetten worden apart geteld: meerdere alarmeringen voor hetzelfde incident tellen als één incident.</p>
  <?php elseif (in_array($cat, ['brandweer', 'ambulance'], true)): ?>
  <p class="pg">Veel van deze cijfers worden per jaar gepubliceerd. Een jaarcijfer is geen actueel maandcijfer.</p>
  <?php endif; ?>
  <p class="pg">De kaart van dit onderdeel en meer filters staan in de app A-Alerts. Cijfers van verschillende bronnen worden niet bij elkaar opgeteld.</p>
</article>
<?php ap_voet();
