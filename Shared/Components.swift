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
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let name = dienst.iconImage {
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

/// Map pin artwork from the website (pin tip at the bottom centre). The size is the height of the drawn pin: the artwork
/// has an empty edge (the pin is 118 of 128 pixels high), so the image is drawn that much larger around the same centre.
struct DienstMarker: View {
    let dienst: Dienst
    var size: CGFloat = KaartMaat.pin
    var selected = false

    var body: some View {
        Group {
            if let name = dienst.markerImage {
                Image(name).resizable().scaledToFit().frame(width: size * 128 / 118, height: size * 128 / 118)
            } else {
                ZStack {
                    Circle().fill(dienst.color)
                    Image(systemName: dienst.systemImage).foregroundStyle(.white).font(.system(size: size * 0.4, weight: .bold))
                }
                .padding(size * 0.12)
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(selected ? 1.25 : 1, anchor: .bottom)
        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        .animation(.spring(duration: 0.3), value: selected)
    }
}

/// One marker for several alerts on one spot (an address, or a town for alerts without a street): the number in a
/// white circle with a ring in the colours of the services and sources in it, each part as large as its share.
/// Anchor: the centre. A tap fans the group out (UitwaaierView).
struct ClusterMarker: View {
    let cluster: PlaatsCluster
    var size: CGFloat = KaartMaat.pin
    var selected = false

    var body: some View {
        ZStack {
            Circle().fill(.white)
            GroepRing(delen: cluster.ringDelen, lijn: size * 0.15)
            Text("\(cluster.aantal)")
                .font(AppFont.heading(size * (cluster.aantal > 99 ? 0.3 : 0.36)).monospacedDigit())
                .foregroundStyle(Color(hex: 0x1C1C1E))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(size * 0.18)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
        .scaleEffect(selected ? 1.18 : 1)
        .animation(.spring(duration: 0.3), value: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cluster.adres ? Lf("%lld meldingen op %@", cluster.aantal, cluster.plaats) : Lf("%lld meldingen zonder adres in %@", cluster.aantal, cluster.plaats))
    }
}

/// The ring in parts: a part per service or source, with a small white gap between the parts.
struct GroepRing: View {
    let delen: [RingDeel]
    var lijn: CGFloat

    var body: some View {
        let totaal = max(1, delen.reduce(0) { $0 + $1.aantal })
        let gat = delen.count > 1 ? 0.012 : 0
        ZStack {
            ForEach(Array(delen.enumerated()), id: \.element.id) { i, deel in
                let van = Double(delen.prefix(i).reduce(0) { $0 + $1.aantal }) / Double(totaal)
                let tot = van + Double(deel.aantal) / Double(totaal)
                Circle()
                    .trim(from: van + gat, to: max(van + gat, tot - gat))
                    .stroke(deel.kleur, style: StrokeStyle(lineWidth: lijn, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
        }
        .padding(lijn / 2)
    }
}

/// A fanned-out group: thin lines from the spot to every alert and warning, in rings around it, with the app's own
/// markers. Tap a marker to open it; tap the ring in the middle to close the group. Sized in points, so it keeps
/// its shape while zooming.
struct UitwaaierView: View {
    let cluster: PlaatsCluster
    var size: CGFloat = KaartMaat.pin * 0.8
    var gekozen: String? = nil
    var kies: (KaartItem) -> Void = { _ in }
    var sluit: () -> Void = {}
    @State private var uit = false

    var body: some View {
        let items = cluster.items
        let pos = Uitwaaier.posities(items.count)
        let r = (Uitwaaier.straal(items.count) + size)
        let midden = CGPoint(x: r, y: r)
        ZStack {
            Path { p in
                for q in pos { p.move(to: midden); p.addLine(to: CGPoint(x: midden.x + q.x, y: midden.y + q.y)) }
            }
            .trim(from: 0, to: uit ? 1 : 0)
            .stroke(Color.black.opacity(0.45), lineWidth: 1.2)
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                marker(item)
                    .position(x: midden.x + (uit ? pos[i].x : 0), y: midden.y + (uit ? pos[i].y : 0))
                    .onTapGesture { kies(item) }
                    .accessibilityAddTraits(.isButton)
            }
            ZStack {
                Circle().fill(.white)
                GroepRing(delen: cluster.ringDelen, lijn: 5)
            }
            .frame(width: 22, height: 22)
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .position(midden)
            .onTapGesture { sluit() }
            .accessibilityLabel(L("Groep sluiten"))
            .accessibilityAddTraits(.isButton)
        }
        .frame(width: r * 2, height: r * 2)
        .onAppear { withAnimation(.spring(duration: 0.35, bounce: 0.25)) { uit = true } }
    }

    @ViewBuilder private func marker(_ item: KaartItem) -> some View {
        switch item {
        case .melding(let m):
            DienstMarker(dienst: m.dienst, size: size, selected: gekozen == item.id)
                .accessibilityLabel(Text(verbatim: m.title))
        case .waarschuwing(let w):
            WaarschuwingMarker(waarschuwing: w, size: size)
                .scaleEffect(gekozen == item.id ? 1.25 : 1)
        }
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
