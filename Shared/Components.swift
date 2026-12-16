import SwiftUI

/// The shield from the P2000 Apeldoorn logo (24 × 24 design grid, same path as the website).
struct ShieldShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 18, sy = rect.height / 22
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + (x - 3) * sx, y: rect.minY + (y - 1) * sy) }
        var path = Path()
        path.move(to: p(12, 1))
        path.addLine(to: p(3, 5))
        path.addLine(to: p(3, 11))
        path.addCurve(to: p(12, 23), control1: p(3, 16.55), control2: p(6.84, 21.74))
        path.addCurve(to: p(21, 11), control1: p(17.16, 21.74), control2: p(21, 16.55))
        path.addLine(to: p(21, 5))
        path.closeSubpath()
        return path
    }
}

/// Red app mark: white shield with a red exclamation mark.
struct AppMark: View {
    var size: CGFloat = 56
    var showsTile = true

    var body: some View {
        if showsTile {
            // The real app icon (built from the Apple TV icon layers), so it always matches the home screen.
            Image("AppIconDisplay")
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
                .accessibilityHidden(true)
        } else {
            shield
        }
    }

    /// The white shield alone (lock screen, splash), on whatever background is behind it.
    private var shield: some View {
        ZStack {
            ShieldShape()
                .fill(LinearGradient(colors: [.white, Color(white: 0.84)], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.52, height: size * 0.62)
                .shadow(color: .black.opacity(0.18), radius: size * 0.03, y: size * 0.015)
                .overlay {
                    VStack(spacing: size * 0.035) {
                        Capsule().fill(Theme.iconRed).frame(width: size * 0.075, height: size * 0.24)
                        Circle().fill(Theme.iconRed).frame(width: size * 0.085, height: size * 0.085)
                    }
                    .offset(y: -size * 0.02)
                }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The discipline artwork from the website, with an SF Symbol fallback.
struct DienstIcon: View {
    let dienst: Dienst
    /// KNRM or bridge alert (2.1.1): its own round icon.
    var subdienst: String? = nil
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let rond = Melding.subdienstIcoon(subdienst) {
                Image(rond).resizable().scaledToFit()
            } else if let name = dienst.iconImage {
                Image(name).resizable().scaledToFit()
            } else {
                Image(systemName: dienst.systemImage)
                    .resizable().scaledToFit()
                    .foregroundStyle(dienst.color)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(dienst.label)
    }
}

/// Round map marker: the artwork of the service as a circle with a white edge and a soft shadow (anchor: the centre).
/// The same marker in the map, the fan-out, the card on the map and the map on the detail page.
struct DienstMarker: View {
    let dienst: Dienst
    var subdienst: String? = nil
    var size: CGFloat = KaartMaat.pin
    var selected = false

    var body: some View {
        RondIcoon(afbeelding: Melding.subdienstIcoon(subdienst) ?? ([.brandweer, .ambulance, .politie, .traumaheli].contains(dienst) ? "rond_\(dienst.rawValue)" : nil),
                  kleur: dienst.color, symbool: dienst.systemImage, size: size * 0.82)
            .frame(width: size, height: size)
            .scaleEffect(selected ? 1.25 : 1)
            .animation(.spring(duration: 0.3), value: selected)
            .accessibilityLabel(dienst.label)
    }
}

/// A round artwork (or a coloured circle with a symbol) with a white edge and a soft shadow.
struct RondIcoon: View {
    let afbeelding: String?
    var kleur: Color
    var symbool: String = "circle.fill"
    var size: CGFloat

    var body: some View {
        Group {
            if let afbeelding {
                Image(afbeelding).resizable().scaledToFit()
            } else {
                ZStack {
                    Circle().fill(kleur)
                    Image(systemName: symbool).foregroundStyle(.white).font(.system(size: size * 0.42, weight: .bold))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white, lineWidth: max(2, size * 0.08)))
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
    }
}

/// One marker for several alerts on one spot (an address, or a town for alerts without a street): the number in a
/// white circle with a thick ring in the colours of the services and sources in it, each part as large as its share.
/// Anchor: the centre. A tap fans the group out (UitwaaierView).
struct ClusterMarker: View {
    let cluster: PlaatsCluster
    var size: CGFloat = KaartMaat.pin
    var selected = false

    var body: some View {
        ZStack {
            Circle().fill(.white)
            GroepRing(delen: cluster.ringDelen, lijn: size * 0.17)
            Text("\(cluster.aantal)")
                .font(AppFont.heading(size * (cluster.aantal > 99 ? 0.3 : 0.4)).monospacedDigit())
                .foregroundStyle(Color(hex: 0x1C1C1E))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(size * 0.2)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
        .scaleEffect(selected ? 1.18 : 1)
        .animation(.spring(duration: 0.3), value: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cluster.adres ? Lf("%lld meldingen op %@", cluster.aantal, cluster.plaats) : Lf("%lld meldingen zonder adres in %@", cluster.aantal, cluster.plaats))
    }
}

/// The ring in parts: a part per service or source, starting at the top, clockwise.
struct GroepRing: View {
    let delen: [RingDeel]
    var lijn: CGFloat

    var body: some View {
        let totaal = max(1, delen.reduce(0) { $0 + $1.aantal })
        ZStack {
            ForEach(Array(delen.enumerated()), id: \.element.id) { i, deel in
                let van = Double(delen.prefix(i).reduce(0) { $0 + $1.aantal }) / Double(totaal)
                let tot = van + Double(deel.aantal) / Double(totaal)
                Circle()
                    .trim(from: van, to: tot)
                    .stroke(deel.kleur, style: StrokeStyle(lineWidth: lijn, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
        }
        .padding(lijn / 2)
    }
}

/// The round marker of the app for an alert or a warning in a fan-out: the artwork of the map pin as a circle,
/// with a white edge. Viewed alerts are dimmed, the chosen one is larger.
struct RondMarker: View {
    let item: KaartItem
    var size: CGFloat = 30
    var gekozen = false
    var gelezen = false

    private var afbeelding: String? {
        switch item {
        case .melding(let m): return m.subdienstIcoon ?? ([.brandweer, .ambulance, .politie, .traumaheli].contains(m.dienst) ? "rond_\(m.dienst.rawValue)" : nil)
        case .waarschuwing(let w): return w.bron == .knmi ? nil : "rond_\(w.bron.rawValue)"
        }
    }

    var body: some View {
        Group {
            if let afbeelding {
                Image(afbeelding).resizable().scaledToFit()
            } else {
                Circle().fill(item.kleur)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white, lineWidth: max(2, size * 0.08)))
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        .opacity(gelezen && !gekozen ? 0.55 : 1)
        .scaleEffect(gekozen ? 1.3 : 1)
        .animation(.spring(duration: 0.3), value: gekozen)
    }
}

/// A fanned-out group: a line in the colour of each alert or warning from the spot to its round marker, in rings
/// around the spot (the first one at 3 o'clock). The ring in the middle shows the mix; a tap on it closes the group.
/// Laid out in points, so it keeps its shape while zooming.
struct UitwaaierView: View {
    let cluster: PlaatsCluster
    var size: CGFloat = 30
    var gekozen: String? = nil
    var gelezen: (Melding) -> Bool = { _ in false }
    var kies: (KaartItem) -> Void = { _ in }
    var sluit: () -> Void = {}
    @State private var uit = false

    var body: some View {
        let items = cluster.items
        let pos = Uitwaaier.posities(items.count)
        let r = Uitwaaier.straal(items.count) + size
        let midden = CGPoint(x: r, y: r)
        ZStack {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                Path { p in p.move(to: midden); p.addLine(to: CGPoint(x: midden.x + pos[i].x, y: midden.y + pos[i].y)) }
                    .trim(from: 0, to: uit ? 1 : 0)
                    .stroke(item.kleur, lineWidth: 2)
            }
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                RondMarker(item: item, size: size, gekozen: gekozen == item.id, gelezen: {
                    if case .melding(let m) = item { return gelezen(m) } else { return false }
                }())
                .position(x: midden.x + (uit ? pos[i].x : 0), y: midden.y + (uit ? pos[i].y : 0))
                .onTapGesture { kies(item) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: {
                    switch item { case .melding(let m): return m.title; case .waarschuwing(let w): return w.kop }
                }()))
                .accessibilityAddTraits(.isButton)
            }
            ZStack {
                GroepRing(delen: cluster.ringDelen, lijn: 6)
                Circle().fill(.white).padding(6)
            }
            .frame(width: 22, height: 22)
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .position(midden)
            .onTapGesture { sluit() }
            .accessibilityLabel(L("Groep sluiten"))
            .accessibilityAddTraits(.isButton)
        }
        .frame(width: r * 2, height: r * 2)
        .onAppear { withAnimation(.spring(duration: 0.35, bounce: 0.25)) { uit = true } }
    }
}

/// The green hectometre sign with the road number (red for an A road, yellow for an N road), the side and the number.
struct HectometerBord: View {
    let paal: Hectometerpaal

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Text(paal.weg)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(paal.isSnelweg ? Color.white : Color.black)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(paal.isSnelweg ? Color(hex: 0xD0021B) : Color(hex: 0xFFD200), in: RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(paal.isSnelweg ? Color.white : Color.black, lineWidth: 1))
                if !paal.zijde.isEmpty { Text(paal.zijde).font(.system(size: 10, weight: .bold)) }
            }
            Text(paal.km).font(.system(size: 17, weight: .bold).monospacedDigit())
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 6).padding(.vertical, 4)
        .frame(minWidth: 50)
        .background(Color(hex: 0x0A7A3D), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).inset(by: 1.5).strokeBorder(.white, lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Lf("Hectometerpaal %@", paal.tekst))
    }
}

struct PrioBadge: View {
    let melding: Melding

    var body: some View {
        if let p = melding.prioriteit, !p.isEmpty, p.lowercased() != "onbekend" {
            Text(p.uppercased())
                .font(AppFont.body(11, .bold, relativeTo: .caption2))
                .monospaced()
                .padding(.horizontal, 6).padding(.vertical, 2)
                .foregroundStyle(.white)
                .background(melding.isUrgent ? Theme.red : Color.gray, in: Capsule())
                .accessibilityLabel(Lf("Prioriteit %@", p))
        }
    }
}

/// Green pulsing "Online" dot (red when offline).
struct LiveDot: View {
    var online: Bool
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle().fill((online ? Theme.online : Theme.red).opacity(0.35))
                .frame(width: 14, height: 14)
                .scaleEffect(pulse ? 1.4 : 0.7)
                .opacity(pulse ? 0 : 1)
            Circle().fill(online ? Theme.online : Theme.red).frame(width: 8, height: 8)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityHidden(true)
    }
}
