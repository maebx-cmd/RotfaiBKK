import Foundation

/// Planmäßige Takte und Betriebszeiten (keine Echtzeit verfügbar).
enum Schedule {
    enum Period: String { case peak = "Hauptverkehrszeit", day = "Tagsüber", evening = "Abends", night = "Spätabends" }

    static func minutesOfDay(_ d: Date) -> Int {
        let c = Bangkok.calendar.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func parse(_ s: String) -> Int {
        let p = s.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : 0
    }

    static func period(_ d: Date) -> Period {
        let m = minutesOfDay(d)
        let wd = Bangkok.calendar.component(.weekday, from: d) // 1 = So, 7 = Sa
        let weekday = wd >= 2 && wd <= 6
        if weekday && ((m >= 7 * 60 && m < 9 * 60 + 30) || (m >= 17 * 60 && m < 19 * 60 + 30)) { return .peak }
        if m >= 22 * 60 || m < 6 * 60 + 30 { return .night }
        if m >= 19 * 60 + 30 { return .evening }
        return .day
    }

    static func headway(_ line: Line, at d: Date) -> Double {
        switch period(d) {
        case .peak: return line.headway.peak
        case .day: return line.headway.day
        case .evening: return line.headway.evening
        case .night: return line.headway.night
        }
    }

    static func isOperating(_ line: Line, at d: Date) -> Bool {
        let m = minutesOfDay(d)
        let start = parse(line.hours.first ?? "06:00")
        let end = parse(line.hours.last ?? "24:00")
        return m >= start && m < end
    }

    /// Minuten bis zu den nächsten planmäßigen Abfahrten (am Takt ausgerichtet, versetzt je Richtung).
    static func nextDepartures(_ line: Line, at d: Date, offset: Double, count: Int = 3) -> [Double] {
        guard isOperating(line, at: d) else { return [] }
        let h = headway(line, at: d)
        let start = Double(parse(line.hours.first ?? "06:00"))
        let now = Double(minutesOfDay(d))
        let since = now - start - offset
        var first = h - since.truncatingRemainder(dividingBy: h)
        if first >= h { first -= h }
        let end = Double(parse(line.hours.last ?? "24:00"))
        return (0..<count).map { first + Double($0) * h }.filter { now + $0 < end }
    }
}
