import Foundation
struct Omhulsel<T: Decodable>: Decodable {
    let lijst: [T]; let fouten: Int
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        var l: [T] = []; var f = 0
        for k in ["items", "bronnen"] {
            if var u = try? c.nestedUnkeyedContainer(forKey: AnyKey(k)) {
                while !u.isAtEnd { do { l.append(try u.decode(T.self)) } catch { f += 1; print("  ELEMENT FAIL:", error); _ = try? u.decode(JSONWaarde.self) } }
            }
        }
        lijst = l; fouten = f
    }
}
let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "fixtures"
var totaalFout = 0
for n in 0...10 {
    let p = "\(dir)/dump-\(String(format: "%02d", n)).json"
    guard let data = FileManager.default.contents(atPath: p) else { continue }
    print("== \(p)")
    let txt = String(data: data, encoding: .utf8)!
    do {
        if txt.hasPrefix("{\"items\"") {
            let o = try JSONDecoder().decode(Omhulsel<OfficieelBericht>.self, from: data)
            print("  berichten:", o.lijst.count, "fouten:", o.fouten); totaalFout += o.fouten
            for b in o.lijst.prefix(2) { print("   ", b.id, b.soort, b.status, b.label, b.alineas.count, b.updates.count, b.afbeelding?.absoluteString ?? "-") }
        } else if txt.hasPrefix("{\"bijgewerkt\"") {
            let o = try JSONDecoder().decode(Omhulsel<StatBron>.self, from: data)
            print("  bronnen:", o.lijst.count, "fouten:", o.fouten); totaalFout += o.fouten
            for b in o.lijst { print("   ", b.id, b.categorie ?? "-", b.heeftTabs, b.tabs.map { "\($0.id)=\($0.beschikbaar)" }.joined(separator: ",")) }
        } else {
            let b = try JSONDecoder().decode(StatBlock.self, from: data)
            print("  tab=\(b.tab ?? "-") beschikbaar=\(b.beschikbaar) periode=\(b.periode?.tekst ?? "-") kern=\(b.kerncijfers.count) reeksen=\(b.reeksen.count)(\(b.reeksen.map { $0.punten.count })) verd=\(b.verdelingen.map { $0.items.count }) heat=\(b.heatmap != nil) kaart=\(b.kaart?.features.count ?? -1) punten=\(b.kaart?.features.filter { $0.punt != nil }.count ?? 0) vlakken=\(b.kaart?.features.filter { !$0.ringen.isEmpty }.count ?? 0) tabel=\(b.tabel?.rijen.count ?? -1) items=\(b.items.count) leeg=\(b.isLeeg) bron=\(b.bron?.naam ?? "-")")
            for k in b.kerncijfers.prefix(12) { print("    K", k.id, k.label, k.waarde ?? -1, k.status.rawValue, k.doel ?? "", k.periode?.tekst ?? "", k.bron?.naam ?? "") }
            for i in b.items.prefix(3) { print("    I", i.id, i.naam, i.soort, i.coordinaat != nil) }
        }
    } catch { print("  FAIL", error); totaalFout += 1 }
}
print("TOTAAL FOUTEN:", totaalFout)
