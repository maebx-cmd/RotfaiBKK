import Foundation

/// Tarifberechnung je Fahrt in einem Tarifsystem (Normaltarif für Erwachsene, keine Thai-ID-Ermäßigungen).
enum Fares {
    struct Result { let amount: Int; let estimate: Bool }

    /// `edges`: befahrene Kanten (Stations-IDs) einer zusammenhängenden Fahrt im selben Tarifsystem.
    @MainActor
    static func fare(line: Line, edges: [(String, String)], km: Double, store: NetworkStore) -> Result {
        let n = max(1, edges.count)
        let f = line.fare
        switch f.model {
        case "flat":
            return Result(amount: f.amount ?? 0, estimate: false)
        case "table":
            let t = f.table ?? [0]
            return Result(amount: t[min(n, t.count) - 1], estimate: false)
        case "linear":
            let v = (f.base ?? 0) + (f.step ?? 0) * Double(n - 1)
            return Result(amount: Int(min(f.max ?? v, v).rounded()), estimate: f.estimate ?? false)
        case "perkm":
            let v = max(f.base ?? 0, ((f.perKm ?? 0) * km).rounded())
            return Result(amount: Int(min(f.max ?? v, v)), estimate: true)
        case "bts":
            return bts(edges: edges, store: store)
        default:
            return Result(amount: 0, estimate: true)
        }
    }

    @MainActor
    private static func bts(edges: [(String, String)], store: NetworkStore) -> Result {
        guard let file = store.file else { return Result(amount: 0, estimate: true) }
        let fareDef = file.btsFare
        var core = Set<String>()
        for (lineId, codes) in file.btsCore { for c in codes { core.insert("\(lineId):\(c)") } }
        // Siam liegt auf beiden Linien im Kern
        var coreEdges = 0, extEdges = 0, silomExt = 0
        for (a, b) in edges {
            if core.contains(a) && core.contains(b) { coreEdges += 1 }
            else {
                extEdges += 1
                if a.hasPrefix("bts_silom") { silomExt += 1 }
            }
        }
        var total = 0
        if coreEdges > 0 { total += fareDef.coreTable[min(coreEdges, fareDef.coreTable.count) - 1] }
        if extEdges > 0 {
            let maxExt = silomExt == extEdges ? fareDef.silomExtMax : fareDef.extMax
            total += min(maxExt, fareDef.extBase + fareDef.extStep * (extEdges - 1))
        }
        return Result(amount: min(fareDef.cap, max(17, total)), estimate: true)
    }

    static func describe(_ line: Line) -> String {
        let f = line.fare
        switch f.model {
        case "flat": return "Einheitstarif ฿\(f.amount ?? 0)"
        case "table":
            let t = f.table ?? []
            return "฿\(t.first ?? 0)–\(t.last ?? 0) nach Anzahl Stationen (ab \(t.count) Stationen Höchstpreis)"
        case "linear":
            return "฿\(Int(f.base ?? 0))–\(Int(f.max ?? 0)) nach Anzahl Stationen" + ((f.estimate ?? false) ? " (Näherung)" : "")
        case "perkm":
            return "฿\(Int(f.base ?? 0))–\(Int(f.max ?? 0)), ca. ฿\(String(format: "%.1f", f.perKm ?? 0)) pro km"
        case "bts":
            return "Kernstrecke ฿17–47, Verlängerungen ab ฿17, durchgehend höchstens ฿65; Sukhumvit- und Silom-Linie mit einem Ticket"
        default: return ""
        }
    }
}
