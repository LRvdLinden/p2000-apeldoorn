#!/bin/bash
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; SRC="$ROOT/P2000Apeldoorn/Services/Databronnen.swift"; cd "$(dirname "$0")"
END=$(grep -n "^// MARK: - Filters" $SRC | cut -d: -f1)
sed -n "4,$((END-1))p" $SRC > models.swift
cat > stubs.swift <<'S'
import Foundation
func L(_ k: String) -> String { k }
func Lf(_ k: String, _ args: CVarArg...) -> String { String(format: k, arguments: args) }
struct CLLocationCoordinate2D: Hashable { var latitude: Double; var longitude: Double; init(latitude: Double, longitude: Double) { self.latitude = latitude; self.longitude = longitude } }
struct Werkgebied { struct G { let naam = "Apeldoorn"; let code = "GM0200" }; struct P { let naam: String }
  static let shared = Werkgebied(); let gemeente = G(); func plaats(_ n: String) -> P? { nil } }
enum Fmt {
  static let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()
  static let isoFrac: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
  static func parseISO(_ s: String) -> Date? { if let d = isoFrac.date(from: s) ?? iso.date(from: s) { return d }; return iso.date(from: String(s.prefix(19)) + "Z") }
}
S
(echo "import Foundation"; cat models.swift) > models2.swift
${SWIFTC:-swiftc} -swift-version 5 -O -o dectest stubs.swift models2.swift main.swift 2>&1 | grep -E "error" -A3 | head -40
