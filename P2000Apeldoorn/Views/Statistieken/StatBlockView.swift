import SwiftUI
import Charts

// The one renderer of every statistics block (contract §2): key figures, series, distributions, heat map, map,
// table and list, with the source line under it. Charts show a value when you tap or hover.

extension StatKleur {
    /// House colours: police blue, fire red, ambulance yellow, helicopters green, P2000 purple, other grey.
    var color: Color {
        switch self {
        case .politie: return Color(light: 0x15428B, dark: 0x5B8DEF)
        case .brandweer: return Dienst.brandweer.color
        case .ambulance: return Color(light: 0xE0B000, dark: 0xF4C400)
        case .heli: return Color(light: 0x16A34A, dark: 0x22C55E)
        case .p2000: return Color(light: 0x7E22CE, dark: 0xA855F7)
        case .overig: return Color(light: 0x6B7280, dark: 0x9CA3AF)
        }
    }
}

struct StatBlockView: View {
    let block: StatBlock
    let categorie: StatCategorie
    /// Overview: tap a key figure to open its category.
    var openCategorie: ((StatCategorie) -> Void)? = nil

    private let columns = [GridItem(.adaptive(minimum: 320), spacing: 16)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !block.beschikbaar {
                NietBeschikbaar(reden: block.reden)
            } else if block.isLeeg {
                NietBeschikbaar(reden: block.reden ?? L("Voor deze keuze zijn (nog) geen gegevens gepubliceerd."), symbool: "tray")
            } else {
                if !zichtbareKerncijfers.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], alignment: .leading, spacing: 12) {
                        ForEach(zichtbareKerncijfers) { k in
                            if let doel = k.doel.flatMap(categorieVan), let openCategorie {
                                Button { openCategorie(doel) } label: { KerncijferTegel(cijfer: k, metBron: categorie == .alle) }
                                    .buttonStyle(.plain)
                                    .accessibilityHint(L("Opent de statistieken van deze bron"))
                            } else {
                                KerncijferTegel(cijfer: k, metBron: categorie == .alle)
                            }
                        }
                    }
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    ForEach(block.reeksen) { r in ReeksKaart(reeks: r) }
                    ForEach(block.verdelingen) { v in VerdelingKaart(verdeling: v, kleur: categorie.kleur) }
                    if let h = block.heatmap { HeatmapKaart(heatmap: h, kleur: categorie.kleur) }
                }
                if isLocaties {
                    // Emergency-service locations (Hulpdienstlocaties, fire stations, ambulance posts, MMT): map with a
                    // filter per service, then the list with address, opening hours and source.
                    LocatiesKaart(items: block.items)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                        ForEach(Array(block.items.prefix(300))) { LocatieDetail(item: $0) }
                    }
                } else {
                    if let k = block.kaart, !k.features.isEmpty {
                        StatGeoKaart(kaart: k, kleur: categorie.kleur)
                    }
                    if let t = block.tabel, !t.rijen.isEmpty { TabelKaart(tabel: t) }
                    if !block.items.isEmpty { ItemsKaart(items: block.items, kleur: categorie.kleur) }
                }
            }
            BronVoet(block: block, categorie: categorie)
        }
    }

    /// Overview: only figures of the categories in the app (P2000, Politie); elsewhere all of them.
    private var zichtbareKerncijfers: [StatBlock.Kerncijfer] {
        guard categorie == .alle else { return block.kerncijfers }
        return block.kerncijfers.filter { StatCategorie.van($0.doel) != nil }
    }

    /// The items are places with a spot on the map (not flights or other rows).
    private var isLocaties: Bool {
        !block.items.isEmpty && block.items.contains { $0.coordinaat != nil && $0.start == nil }
    }

    private func categorieVan(_ doel: String) -> StatCategorie? {
        let d = doel.lowercased()
        return StatCategorie.allCases.first { $0 != .alle && $0.aliassen.contains(d) }
    }
}

/// "Niet beschikbaar" with the reason the server gives.
struct NietBeschikbaar: View {
    let reden: String?
    var symbool = "exclamationmark.circle"
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbool).font(.title2).foregroundStyle(.secondary)
            Text(L("Niet beschikbaar")).font(AppFont.heading(17))
            if let reden, !reden.isEmpty {
                Text(reden).font(AppFont.body(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Key figures

struct KerncijferTegel: View {
    let cijfer: StatBlock.Kerncijfer
    /// Overview: every figure shows its own source and period.
    var metBron = false

    var body: some View {
        let kleur = cijfer.kleur.color
        VStack(alignment: .leading, spacing: 4) {
            Text(cijfer.label)
                .font(AppFont.body(12, .bold, relativeTo: .caption)).textCase(.uppercase)
                .foregroundStyle(kleur).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            waarde
            if cijfer.status == .ok || cijfer.status == .nul {
                HStack(spacing: 6) {
                    if let pct = cijfer.veranderingPct { VeranderingBadge(pct: pct) }
                    if let v = cijfer.vorige {
                        Text(Lf("vorige: %@", StatFormat.waarde(v, eenheid: cijfer.eenheid)))
                            .font(AppFont.body(11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if let p = cijfer.per1000 {
                    Text(StatFormat.getal(p, decimalen: 1) + " " + L("per 1.000 inwoners"))
                        .font(AppFont.body(11)).foregroundStyle(.secondary)
                }
            }
            if cijfer.voorlopig {
                Text(L("Voorlopig")).font(AppFont.body(10, .bold)).foregroundStyle(.orange)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Color.orange.opacity(0.12), in: Capsule())
            }
            if metBron {
                Text([cijfer.periode?.tekst, cijfer.bron?.naam].compactMap { $0 }.joined(separator: " · "))
                    .font(AppFont.body(11)).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(kleur.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var waarde: some View {
        switch cijfer.status {
        case .ok, .nul:
            Text(StatFormat.waarde(cijfer.waarde ?? 0, eenheid: cijfer.eenheid))
                .font(AppFont.heading(28)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        case .onbekend:
            Text(L("Onbekend")).font(AppFont.heading(20)).foregroundStyle(.secondary)
        case .nietBeschikbaar:
            Text(L("Niet beschikbaar")).font(AppFont.heading(17)).foregroundStyle(.secondary)
        }
    }
}

/// "+2,9 %" up or "−4,1 %" down compared with the period before (same colours as the day comparison).
struct VeranderingBadge: View {
    let pct: Double
    var body: some View {
        let kleur: Color = pct > 0 ? Theme.red : (pct < 0 ? .green : .secondary)
        HStack(spacing: 2) {
            if pct != 0 { Image(systemName: pct > 0 ? "arrow.up.right" : "arrow.down.right") }
            Text(StatFormat.verandering(pct))
        }
        .font(.caption.weight(.bold).monospacedDigit())
        .foregroundStyle(kleur)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(kleur.opacity(0.12), in: Capsule())
        .accessibilityLabel(Lf("Verandering %@", StatFormat.verandering(pct)))
    }
}

// MARK: - Series (line / bar)

struct ReeksKaart: View {
    let reeks: StatBlock.Reeks
    @State private var gekozen: String?

    private struct Punt: Identifiable {
        let x: String, label: String, waarde: Double, voorlopig: Bool, groep: String, segment: Int
        var id: String { "\(groep)-\(x)" }
    }

    private var hoofdLabel: String { reeks.label.isEmpty ? L("Waarde") : reeks.label }
    private var vergelijkLabel: String { reeks.vergelijkLabel ?? L("Vergelijking") }

    /// Points with a value; a gap (unknown) starts a new line segment, so it is never drawn as zero.
    private func punten(_ lijst: [StatBlock.Punt], groep: String) -> [Punt] {
        var segment = 0
        var uit: [Punt] = []
        for p in lijst {
            if let w = p.waarde {
                uit.append(Punt(x: p.x, label: p.label, waarde: w, voorlopig: p.voorlopig, groep: groep, segment: segment))
            } else {
                segment += 1
            }
        }
        return uit
    }

    var body: some View {
        let hoofd = punten(reeks.punten, groep: hoofdLabel)
        // The comparison is drawn on the same x positions (by index), labelled with its own period.
        let vergelijk: [Punt] = reeks.vergelijk.enumerated().compactMap { i, p in
            guard i < reeks.punten.count, let w = p.waarde else { return nil }
            return Punt(x: reeks.punten[i].x, label: p.label, waarde: w, voorlopig: p.voorlopig, groep: vergelijkLabel, segment: 0)
        }
        let labels = Dictionary(reeks.punten.map { ($0.x, $0.label) }, uniquingKeysWith: { a, _ in a })
        let kleur = reeks.kleur.color
        let isLijn = reeks.type.lowercased().hasPrefix("lijn") || reeks.type.lowercased() == "line"
        let onbekend = reeks.punten.filter { $0.waarde == nil }.count

        Card(title: reeks.label, icon: isLijn ? "chart.xyaxis.line" : "chart.bar.xaxis") {
            if hoofd.isEmpty {
                Text(L("Onbekend voor deze periode")).font(AppFont.body(14)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
            } else {
                Chart {
                    ForEach(vergelijk) { p in vergelijkMerk(p, isLijn: isLijn) }
                    ForEach(hoofd) { p in hoofdMerk(p, isLijn: isLijn, kleur: kleur) }
                    if let gekozen {
                        RuleMark(x: .value(L("Periode"), gekozen))
                            .foregroundStyle(Color.secondary.opacity(0.35))
                            .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                                selectie(gekozen, hoofd: hoofd, vergelijk: vergelijk, labels: labels)
                            }
                    }
                }
                .chartForegroundStyleScale(domain: vergelijk.isEmpty ? [hoofdLabel] : [hoofdLabel, vergelijkLabel],
                                           range: vergelijk.isEmpty ? [kleur] : [kleur, Color.gray.opacity(0.6)])
                .chartLegend(vergelijk.isEmpty ? .hidden : .visible)
                .chartLegend(position: .top, alignment: .leading)
                .chartXAxis {
                    AxisMarks(values: asLabels(reeks.punten.map(\.x))) { v in
                        AxisGridLine()
                        AxisValueLabel { if let x = v.as(String.self) { Text(labels[x] ?? x) } }
                    }
                }
                .chartXSelection(value: $gekozen)
                .frame(height: 210)
                .padding(.top, gekozen == nil ? 0 : 6)
                if hoofd.contains(where: \.voorlopig) {
                    Text(L("Lichtere waarden zijn voorlopig.")).font(.caption).foregroundStyle(.secondary)
                }
                if onbekend > 0 {
                    Text(Lf("%lld perioden onbekend (niet als nul getekend).", onbekend)).font(.caption).foregroundStyle(.secondary)
                }
                if let e = reeks.eenheid { Text(Lf("Eenheid: %@", StatFormat.eenheidLabel(e))).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    @ChartContentBuilder private func vergelijkMerk(_ p: Punt, isLijn: Bool) -> some ChartContent {
        if isLijn {
            LineMark(x: .value(L("Periode"), p.x), y: .value(hoofdLabel, p.waarde), series: .value(L("Reeks"), p.groep))
                .foregroundStyle(by: .value(L("Reeks"), p.groep))
                .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
        } else {
            BarMark(x: .value(L("Periode"), p.x), y: .value(hoofdLabel, p.waarde))
                .foregroundStyle(by: .value(L("Reeks"), p.groep))
                .position(by: .value(L("Reeks"), p.groep))
                .cornerRadius(3)
        }
    }

    @ChartContentBuilder private func hoofdMerk(_ p: Punt, isLijn: Bool, kleur: Color) -> some ChartContent {
        if isLijn {
            LineMark(x: .value(L("Periode"), p.x), y: .value(hoofdLabel, p.waarde), series: .value(L("Reeks"), "\(p.groep)#\(p.segment)"))
                .foregroundStyle(kleur)
                .interpolationMethod(.monotone)
            PointMark(x: .value(L("Periode"), p.x), y: .value(hoofdLabel, p.waarde))
                .foregroundStyle(kleur.opacity(p.voorlopig ? 0.45 : 1))
                .symbolSize(gekozen == p.x ? 70 : 18)
        } else {
            BarMark(x: .value(L("Periode"), p.x), y: .value(hoofdLabel, p.waarde))
                .foregroundStyle(by: .value(L("Reeks"), p.groep))
                .position(by: .value(L("Reeks"), p.groep))
                .opacity(p.voorlopig ? 0.45 : (gekozen == nil || gekozen == p.x ? 1 : 0.55))
                .cornerRadius(3)
        }
    }

    /// At most about eight labels on the axis.
    private func asLabels(_ xs: [String]) -> [String] {
        guard xs.count > 8 else { return xs }
        let stap = Int((Double(xs.count) / 8).rounded(.up))
        return xs.enumerated().filter { $0.offset % stap == 0 }.map(\.element)
    }

    private func selectie(_ x: String, hoofd: [Punt], vergelijk: [Punt], labels: [String: String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(labels[x] ?? x).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            if let p = hoofd.first(where: { $0.x == x }) {
                Text(StatFormat.waarde(p.waarde, eenheid: reeks.eenheid) + (p.voorlopig ? " (" + L("voorlopig") + ")" : ""))
                    .font(.caption.weight(.bold)).monospacedDigit()
            } else {
                Text(L("Onbekend")).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            }
            if let v = vergelijk.first(where: { $0.x == x }) {
                Text("\(v.label): \(StatFormat.waarde(v.waarde, eenheid: reeks.eenheid))").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Distributions (horizontal bars / donut)

struct VerdelingKaart: View {
    let verdeling: StatBlock.Verdeling
    let kleur: StatKleur
    @State private var hoek: Double?
    @State private var gekozenID: String?

    private var items: [StatBlock.VerdelingItem] { verdeling.items }

    var body: some View {
        let isDonut = verdeling.type.lowercased() == "donut"
        Card(title: verdeling.label, icon: isDonut ? "chart.pie" : "chart.bar.doc.horizontal") {
            if items.isEmpty {
                Text(L("Onbekend voor deze periode")).font(AppFont.body(14)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
            } else if isDonut {
                donut
            } else {
                staven
            }
            if let e = verdeling.eenheid { Text(Lf("Eenheid: %@", StatFormat.eenheidLabel(e))).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func itemKleur(_ i: StatBlock.VerdelingItem, _ index: Int) -> Color {
        if let k = i.kleur, k != .overig { return k.color }
        // Shades of the category colour, so the slices stay apart.
        return kleur.color.opacity(max(0.3, 1 - Double(index) * 0.12))
    }

    private var staven: some View {
        let maxV = max(items.compactMap(\.waarde).max() ?? 1, 1)
        return VStack(spacing: 8) {
            ForEach(Array(items.prefix(15).enumerated()), id: \.element.id) { index, i in
                Button { withAnimation(.snappy) { gekozenID = gekozenID == i.id ? nil : i.id } } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(i.label).font(AppFont.body(15, .regular, relativeTo: .callout)).lineLimit(gekozenID == i.id ? 3 : 1)
                            Spacer()
                            Text(i.waarde.map { StatFormat.waarde($0, eenheid: verdeling.eenheid) } ?? L("Onbekend"))
                                .font(AppFont.body(15, .semibold, relativeTo: .callout).monospacedDigit())
                                .foregroundStyle(i.waarde == nil ? .secondary : .primary)
                        }
                        GeometryReader { geo in
                            let f = (i.waarde ?? 0) / maxV
                            Capsule().fill(itemKleur(i, 0).opacity(0.15))
                                .overlay(alignment: .leading) { Capsule().fill(itemKleur(i, 0)).frame(width: max(geo.size.width * f, f > 0 ? 4 : 0)) }
                        }
                        .frame(height: 5)
                        if gekozenID == i.id, let a = i.aandeel {
                            Text(Lf("%@ van het totaal", StatFormat.getal(a, decimalen: 1) + " %")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
            if items.count > 15 {
                Text(Lf("En %lld meer", items.count - 15)).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var donut: some View {
        let metWaarde = items.filter { ($0.waarde ?? 0) > 0 }
        let totaal = metWaarde.compactMap(\.waarde).reduce(0, +)
        let gekozen = gekozenItem(metWaarde)
        return VStack(alignment: .leading, spacing: 10) {
            Chart(Array(metWaarde.enumerated()), id: \.element.id) { index, i in
                SectorMark(angle: .value(L("Aantal"), i.waarde ?? 0), innerRadius: .ratio(0.62), angularInset: 1.5)
                    .foregroundStyle(itemKleur(i, index))
                    .opacity(gekozen == nil || gekozen?.id == i.id ? 1 : 0.4)
                    .cornerRadius(3)
            }
            .chartAngleSelection(value: $hoek)
            .chartBackground { _ in
                VStack(spacing: 2) {
                    if let g = gekozen {
                        Text(g.label).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                        Text(StatFormat.waarde(g.waarde ?? 0, eenheid: verdeling.eenheid)).font(AppFont.heading(18)).monospacedDigit()
                        if totaal > 0 { Text(StatFormat.getal((g.waarde ?? 0) / totaal * 100, decimalen: 1) + " %").font(.caption2).foregroundStyle(.secondary) }
                    } else {
                        Text(L("Totaal")).font(.caption).foregroundStyle(.secondary)
                        Text(StatFormat.waarde(totaal, eenheid: verdeling.eenheid)).font(AppFont.heading(18)).monospacedDigit()
                    }
                }
                .frame(maxWidth: 110)
            }
            .frame(height: 200)
            ForEach(Array(metWaarde.prefix(8).enumerated()), id: \.element.id) { index, i in
                HStack(spacing: 8) {
                    Circle().fill(itemKleur(i, index)).frame(width: 9, height: 9)
                    Text(i.label).font(AppFont.body(14)).lineLimit(1)
                    Spacer()
                    Text(StatFormat.waarde(i.waarde ?? 0, eenheid: verdeling.eenheid)).font(AppFont.body(14, .semibold).monospacedDigit())
                }
                .accessibilityElement(children: .combine)
            }
            let zonder = items.count - metWaarde.count
            if zonder > 0 {
                Text(Lf("%lld categorieën met nul of onbekend", zonder)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func gekozenItem(_ lijst: [StatBlock.VerdelingItem]) -> StatBlock.VerdelingItem? {
        guard let hoek else { return nil }
        var som = 0.0
        for i in lijst {
            som += i.waarde ?? 0
            if hoek <= som { return i }
        }
        return nil
    }
}

// MARK: - Heat map (hour × day)

struct HeatmapKaart: View {
    let heatmap: StatBlock.Heatmap
    let kleur: StatKleur
    @State private var gekozen: (x: Int, y: Int)?

    var body: some View {
        let maxV = max(heatmap.waarden.flatMap { $0.compactMap { $0 } }.max() ?? 1, 1)
        Card(title: heatmap.label ?? L("Drukte per uur en dag"), icon: "square.grid.3x3.fill") {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(heatmap.y.enumerated()), id: \.offset) { yi, y in
                    HStack(spacing: 2) {
                        Text(y).font(.caption2).foregroundStyle(.secondary).frame(width: 26, alignment: .leading)
                        ForEach(Array(heatmap.x.enumerated()), id: \.offset) { xi, _ in
                            let w = waarde(xi, yi)
                            Button { if gekozen?.x == xi && gekozen?.y == yi { gekozen = nil } else { gekozen = (x: xi, y: yi) } } label: {
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(w == nil ? Color.secondary.opacity(0.08) : kleur.color.opacity(0.1 + 0.9 * (w! / maxV)))
                                    .overlay {
                                        if gekozen?.x == xi && gekozen?.y == yi {
                                            RoundedRectangle(cornerRadius: 2).stroke(Color.primary, lineWidth: 1.5)
                                        }
                                    }
                                    .aspectRatio(1, contentMode: .fit)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(y) \(heatmap.x[xi]): \(w.map { StatFormat.getal($0) } ?? L("Onbekend"))")
                        }
                    }
                }
                HStack(spacing: 2) {
                    Color.clear.frame(width: 26, height: 1)
                    ForEach(Array(heatmap.x.enumerated()), id: \.offset) { xi, x in
                        Text(xi % 6 == 0 ? x : "").font(.system(size: 9)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            if let g = gekozen, heatmap.y.indices.contains(g.y), heatmap.x.indices.contains(g.x) {
                let w = waarde(g.x, g.y)
                Text("\(heatmap.y[g.y]) \(heatmap.x[g.x]):00 – " + (w.map { StatFormat.waarde($0, eenheid: heatmap.eenheid) } ?? L("Onbekend")))
                    .font(.callout.weight(.semibold)).monospacedDigit()
            } else {
                Text(L("Tik op een vakje voor het aantal. Grijs = onbekend.")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func waarde(_ x: Int, _ y: Int) -> Double? {
        guard heatmap.waarden.indices.contains(y), heatmap.waarden[y].indices.contains(x) else { return nil }
        return heatmap.waarden[y][x]
    }
}

// MARK: - Table and list

struct TabelKaart: View {
    let tabel: StatBlock.Tabel
    var body: some View {
        Card(title: tabel.titel ?? L("Tabel"), icon: "tablecells") {
            ScrollView(.horizontal, showsIndicators: true) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    if !tabel.kolommen.isEmpty {
                        GridRow {
                            ForEach(Array(tabel.kolommen.enumerated()), id: \.offset) { _, k in
                                Text(k).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                            }
                        }
                        Divider()
                    }
                    ForEach(Array(tabel.rijen.prefix(200).enumerated()), id: \.offset) { _, rij in
                        GridRow {
                            ForEach(Array(rij.enumerated()), id: \.offset) { i, cel in
                                Text(cel).font(i == 0 ? .callout : .callout.monospacedDigit()).lineLimit(2)
                            }
                        }
                    }
                }
                .textSelection(.enabled)
            }
        }
    }
}

struct ItemsKaart: View {
    let items: [StatItem]
    let kleur: StatKleur
    var body: some View {
        Card(title: L("Lijst"), icon: "list.bullet") {
            VStack(spacing: 10) {
                ForEach(items.prefix(100)) { i in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(i.naam).font(AppFont.body(15, .semibold))
                            let sub = [i.adres, i.plaats, i.gemeente].compactMap { $0 }.joined(separator: ", ")
                            if !sub.isEmpty { Text(sub).font(AppFont.body(13)).foregroundStyle(.secondary) }
                            // Helicopters › Vluchten: when and how long the flight was observed.
                            let vlucht = [i.start.map(StatFormat.datumTijd), i.duurMin.map { Lf("%lld min", Int($0)) },
                                          i.afstandKm.map { StatFormat.getal($0, decimalen: 0) + " km" }].compactMap { $0 }.joined(separator: " · ")
                            if !vlucht.isEmpty { Text(vlucht).font(AppFont.body(13)).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if let w = i.waarde {
                            Text(StatFormat.waarde(w, eenheid: i.eenheid)).font(AppFont.body(15, .semibold).monospacedDigit()).foregroundStyle(kleur.color)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: - Source line

/// Under every official statistic: source, period, publication, last sync, provisional, geographic level and unit.
struct BronVoet: View {
    let block: StatBlock
    let categorie: StatCategorie

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let b = block.bron {
                HStack(spacing: 4) {
                    Text(L("Bron:")).foregroundStyle(.secondary)
                    if let url = b.url {
                        Link(b.naam ?? url.host() ?? url.absoluteString, destination: url)
                    } else {
                        Text(b.naam ?? "–")
                    }
                }
                if let v = b.bronvermelding, v != b.naam { regel(v) }
                if let l = b.licentie { regel(Lf("Licentie: %@", l)) }
            }
            ForEach(Array(block.bronnen.enumerated()), id: \.offset) { _, b in
                if let url = b.url { Link(b.naam ?? url.absoluteString, destination: url) } else if let n = b.naam { regel(n) }
            }
            if let p = block.periode?.tekst { regel(Lf("Gegevensperiode: %@", p)) }
            if let d = block.gepubliceerd { regel(Lf("Laatste publicatie: %@", StatFormat.datum(d))) }
            if let d = block.gesynchroniseerd { regel(Lf("Laatst gesynchroniseerd: %@", StatFormat.datumTijd(d))) }
            if block.voorlopig {
                Text(L("Bevat voorlopige cijfers; die kunnen nog worden bijgesteld.")).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let g = block.geo, let naam = g.naam {
                regel(Lf("Geografisch niveau: %@ (%@)", naam, StatRegio.niveauLabel(g.niveau ?? StatRegio.niveau(van: g.code)).lowercased()))
            }
            let e = block.eenheden
            if !e.isEmpty { regel(Lf("Eenheid: %@", e.map(StatFormat.eenheidLabel).joined(separator: ", "))) }
            if let o = block.opmerking { regel(o) }
            regel(categorie.aard)
        }
        .font(AppFont.body(12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private func regel(_ t: String) -> some View {
        Text(t).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
