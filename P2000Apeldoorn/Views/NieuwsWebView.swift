import SwiftUI
import WebKit

/// Regional news (112 Nieuws, Omroep Gelderland) opens the source's own article inside the app:
/// pushed in the navigation stack with the source name and domain as title, a loading bar and a share button.
struct NieuwsWebScherm: View {
    /// The article at each source; the first leads. More than one = a source switch in the toolbar.
    let bronnen: [(naam: String, url: URL)]
    @State private var keuze = 0
    @State private var voortgang: Double = 0
    @State private var bezig = true

    init(bronnen: [(naam: String, url: URL)]) { self.bronnen = bronnen }
    init(url: URL, bron: String) { self.bronnen = [(bron, url)] }

    private var url: URL { bronnen[min(keuze, bronnen.count - 1)].url }
    private var bron: String { bronnen[min(keuze, bronnen.count - 1)].naam }

    var body: some View {
        NieuwsWebView(url: url, voortgang: $voortgang, bezig: $bezig)
            .id(url)
            .ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .top) {
                if bezig {
                    GeometryReader { geo in
                        Rectangle().fill(Theme.red).frame(width: max(geo.size.width * voortgang, 24), height: 3)
                            .animation(.easeOut(duration: 0.2), value: voortgang)
                    }
                    .frame(height: 3)
                    .transition(.opacity)
                    .accessibilityHidden(true)
                }
            }
            .animation(.easeOut(duration: 0.3), value: bezig)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(bron).font(.headline).lineLimit(1)
                        Text(url.host()?.replacingOccurrences(of: "www.", with: "") ?? "").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
                if bronnen.count > 1 {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Picker(L("Bron"), selection: $keuze) {
                                ForEach(bronnen.indices, id: \.self) { i in Text(bronnen[i].naam).tag(i) }
                            }
                        } label: { Label(L("Andere bron"), systemImage: "square.stack") }
                    }
                }
                ToolbarItem(placement: .primaryAction) { ShareLink(item: url) }
            }
    }
}

@MainActor
struct NieuwsWebView {
    let url: URL
    @Binding var voortgang: Double
    @Binding var bezig: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var ouder: NieuwsWebView
        private var waarneming: NSKeyValueObservation?
        init(_ ouder: NieuwsWebView) { self.ouder = ouder }

        func volg(_ view: WKWebView) {
            waarneming = view.observe(\.estimatedProgress, options: [.new]) { [weak self] v, _ in
                let p = v.estimatedProgress
                Task { @MainActor in
                    self?.ouder.voortgang = p
                    self?.ouder.bezig = p < 1
                }
            }
        }

        /// Links to other sites (ads, social) open in the browser; the source's own pages stay in the app.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.navigationType == .linkActivated, let doel = action.request.url, let host = doel.host(),
                  let eigen = ouder.url.host() else { return .allow }
            let basis = { (h: String) in h.split(separator: ".").suffix(2).joined(separator: ".") }
            if basis(host) == basis(eigen) { return .allow }
            #if os(macOS)
            NSWorkspace.shared.open(doel)
            #else
            _ = await UIApplication.shared.open(doel)
            #endif
            return .cancel
        }
    }

    fileprivate func maak(_ context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        context.coordinator.volg(view)
        view.load(URLRequest(url: url))
        return view
    }
}

#if os(macOS)
extension NieuwsWebView: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { maak(context) }
    func updateNSView(_ view: WKWebView, context: Context) { context.coordinator.ouder = self }
}
#else
extension NieuwsWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { maak(context) }
    func updateUIView(_ view: WKWebView, context: Context) { context.coordinator.ouder = self }
}
#endif
