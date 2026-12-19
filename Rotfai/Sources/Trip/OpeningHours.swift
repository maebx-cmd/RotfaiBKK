import Foundation

/// Vereinfachter Parser für das OpenStreetMap-Format `opening_hours`.
/// Unterstützt: "24/7", Wochentagsbereiche/-listen (Mo-Fr, Sa,Su), mehrere Zeitfenster,
/// "off"/"closed", Zeiten über Mitternacht, "10:00+", sunrise/sunset (≈ 06:00/18:00).
/// Feiertage (PH/SH) und Monatsangaben werden ignoriert.
struct OpeningHours: Hashable {
    static let unknown = OpeningHours("")
    /// Wochentag 1 = Montag … 7 = Sonntag → Zeitfenster in Minuten ab Mitternacht
    private(set) var table: [Int: [Range<Int>]] = [:]
    /// false, wenn nichts Sinnvolles erkannt wurde
    private(set) var isKnown = false

    static let dayCodes = ["Mo": 1, "Tu": 2, "We": 3, "Th": 4, "Fr": 5, "Sa": 6, "Su": 7]
    static let dayNamesDE = [1: "Mo", 2: "Di", 3: "Mi", 4: "Do", 5: "Fr", 6: "Sa", 7: "So"]
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    init(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        if text == "24/7" {
            for d in 1...7 { table[d] = [0..<1440] }
            isKnown = true
            return
        }

        let rules = text
            .replacingOccurrences(of: "||", with: ";")
            .split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        for rule in rules {
            parseRule(rule)
        }
    }

    private mutating func parseRule(_ rule: String) {
        // Kommentare in Anführungszeichen entfernen
        var rule = rule
        if let q = rule.firstIndex(of: "\"") { rule = String(rule[..<q]).trimmingCharacters(in: .whitespaces) }
        guard !rule.isEmpty else { return }

        // Regeln mit Monats- oder Datumsangaben überspringen
        if Self.months.contains(where: { rule.hasPrefix($0) }) || rule.first?.isNumber == true && rule.contains("-") && rule.range(of: #"^\d{4}"#, options: .regularExpression) != nil {
            return
        }

        var days: Set<Int> = []
        var rest = Substring(rule)

        // Wochentags-Selektor erkennen (beginnt mit Buchstaben, aber nicht "off"/"closed"/"sunrise")
        let lower = rule.lowercased()
        let startsWithTimeKeyword = lower.hasPrefix("off") || lower.hasPrefix("closed") || lower.hasPrefix("sunrise") || lower.hasPrefix("sunset")
        if let first = rule.first, first.isLetter, !startsWithTimeKeyword {
            let parts = rule.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            let selector = parts[0]
            rest = parts.count > 1 ? parts[1] : ""
            var onlyHolidays = true
            for token in selector.split(separator: ",") {
                let t = token.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("PH") || t.hasPrefix("SH") { continue }
                // "Mo[1]" o. ä. → Klammern entfernen
                let clean = t.components(separatedBy: "[").first ?? t
                if clean.contains("-") {
                    let ends = clean.split(separator: "-").map(String.init)
                    if ends.count == 2, let a = Self.dayCodes[ends[0]], let b = Self.dayCodes[ends[1]] {
                        onlyHolidays = false
                        var d = a
                        while true {
                            days.insert(d)
                            if d == b { break }
                            d = d % 7 + 1
                        }
                    }
                } else if let d = Self.dayCodes[clean] {
                    onlyHolidays = false
                    days.insert(d)
                }
            }
            if onlyHolidays || days.isEmpty { return }
        } else {
            days = Set(1...7)
        }

        let timePart = rest.trimmingCharacters(in: .whitespaces).lowercased()
        if timePart.isEmpty {
            // "Mo-Fr" ohne Zeit = ganztägig
            for d in days { table[d] = [0..<1440] }
            isKnown = true
            return
        }
        if timePart.hasPrefix("off") || timePart.hasPrefix("closed") {
            for d in days { table[d] = [] }
            isKnown = true
            return
        }

        var ranges: [Range<Int>] = []
        for span in timePart.split(separator: ",") {
            let s = span.trimmingCharacters(in: .whitespaces)
            if s.hasSuffix("+"), let start = Self.minutes(String(s.dropLast())) {
                ranges.append(start..<1440)
                continue
            }
            let ends = s.split(separator: "-").map(String.init)
            guard ends.count == 2, let a = Self.minutes(ends[0]), var b = Self.minutes(ends[1]) else { continue }
            if b <= a { b = 1440 } // über Mitternacht → bis Tagesende
            ranges.append(a..<min(b, 1440))
        }
        guard !ranges.isEmpty else { return }
        for d in days { table[d] = ranges.sorted { $0.lowerBound < $1.lowerBound } }
        isKnown = true
    }

    private static func minutes(_ s: String) -> Int? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("sunrise") { return 6 * 60 }
        if t.hasPrefix("sunset") { return 18 * 60 }
        let p = t.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]), let m = Int(p[1].prefix(2)) else { return nil }
        return h * 60 + m
    }

    /// Zeitfenster für einen Wochentag (1 = Montag … 7 = Sonntag). Unbekannte Zeiten → ganzer Tag offen.
    func windows(weekday: Int) -> [Range<Int>] {
        guard isKnown else { return [0..<1440] }
        return table[weekday] ?? []
    }

    func isClosedAllDay(weekday: Int) -> Bool {
        windows(weekday: weekday).isEmpty
    }

    /// Lesbare Zusammenfassung, z. B. "Mo–Fr 08:30–15:30 · Sa, So geschlossen"
    var summary: String {
        guard isKnown else { return "Öffnungszeiten unbekannt – ganztägig angenommen" }
        var groups: [(days: [Int], text: String)] = []
        for d in 1...7 {
            let w = table[d]
            let text: String
            if let w, !w.isEmpty {
                text = w.map { "\($0.lowerBound.clockString)–\($0.upperBound == 1440 ? "24:00" : $0.upperBound.clockString)" }.joined(separator: ", ")
            } else if w == nil {
                text = "keine Angabe"
            } else {
                text = "geschlossen"
            }
            if let last = groups.last, last.text == text, last.days.last == d - 1 {
                groups[groups.count - 1].days.append(d)
            } else {
                groups.append(([d], text))
            }
        }
        return groups.map { g in
            let name = g.days.count == 1
                ? Self.dayNamesDE[g.days[0]]!
                : "\(Self.dayNamesDE[g.days.first!]!)–\(Self.dayNamesDE[g.days.last!]!)"
            return "\(name) \(g.text)"
        }.joined(separator: " · ")
    }
}
