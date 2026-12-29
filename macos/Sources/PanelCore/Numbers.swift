import Foundation

/// What a field with a typed value gave.
public enum Typed<Value: Equatable & Sendable>: Equatable, Sendable {
    case empty, value(Value), bad(String)
    public var value: Value? { if case .value(let v) = self { v } else { nil } }
}

public enum Numbers {
    /// This Mac writes 2,5 and not 2.5.
    public static let hasComma = Locale.current.decimalSeparator == ","

    /// A point or a comma is the decimal sign. `1,500` has two readings and is refused.
    public static func read(_ text: String) -> Typed<Double> {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return .empty }
        guard t.count <= 20, t.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }), t.contains(where: \.isNumber) else { return .bad("Write a number.") }
        let parts = t.split(omittingEmptySubsequences: false) { $0 == "." || $0 == "," }
        guard parts.count <= 2 else { return .bad("Write it without marks for thousands.") }
        if parts.count == 2, parts[1].count == 3, !parts[0].isEmpty, parts[0].count <= 3, parts[0].contains(where: { $0 != "0" }) {
            let small = String(parts[1].reversed().drop { $0 == "0" }.reversed())
            return .bad("Two readings. Write \(parts[0])\(parts[1])" + (small.isEmpty ? " or \(parts[0])." : small.count == 3 ? " or \(parts[0])\(hasComma ? "," : ".")\(small)0." : " or \(parts[0])\(hasComma ? "," : ".")\(small)."))
        }
        guard let v = Double(t.replacingOccurrences(of: ",", with: ".")), v.isFinite else { return .bad("Write a number.") }
        return .value(v)
    }
    public static func read(_ text: String, in range: ClosedRange<Double>, unit: String = "") -> Typed<Double> {
        var t = text.trimmingCharacters(in: .whitespaces)
        if !unit.isEmpty, t.lowercased().hasSuffix(unit.lowercased()) { t = String(t.dropLast(unit.count)) }
        let r = read(t)
        if case .value(let v) = r, !range.contains(v) { return .bad("Write \(plain(range.lowerBound)) to \(plain(range.upperBound)).") }
        return r
    }
    /// The number as it is, up to `places` decimals, without marks for thousands.
    public static func plain(_ x: Double, places: Int = 6, comma: Bool = hasComma) -> String {
        guard x.isFinite else { return "?" }
        var s = String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), x)
        if s.contains(".") { while s.hasSuffix("0") { s.removeLast() }; if s.hasSuffix(".") { s.removeLast() } }
        if s == "-0" { s = "0" }
        // Exactly three decimals would have two readings
        if let dot = s.firstIndex(of: "."), s.distance(from: dot, to: s.endIndex) == 4, !s.hasPrefix("0.") { s += "0" }
        return comma ? s.replacingOccurrences(of: ".", with: ",") : s
    }
    /// Rounded up, never smaller than it is.
    public static func up(_ x: Double, places: Int, comma: Bool = hasComma) -> String {
        guard x.isFinite else { return "?" }
        let ten = pow(10, Double(places)), y = x * ten, near = y.rounded()
        return plain((abs(y - near) <= 1e-9 * max(1, abs(y)) ? near : y.rounded(.up)) / ten, places: places, comma: comma)
    }
    public static func amps(_ x: Double, comma: Bool = hasComma) -> String { up(x, places: 1, comma: comma) + " A" }
    public static func watts(_ x: Double, comma: Bool = hasComma) -> String { up(x, places: 0, comma: comma) + " W" }
    public static func percent(_ x: Double) -> String { plain(x * 100, places: 1) + " %" }

    // MARK: Loads

    /// `2000`, `2000 W`, `3.5 kW`, `1200 VA`, `4 kVA`, `8 A`. A bare number takes `unit`.
    public static func load(_ text: String, unit: Load.Unit = .W) -> Typed<Load> {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return .empty }
        let digits = t.prefix { !$0.isLetter }, word = t.dropFirst(digits.count).lowercased()
        let kinds: [String: (Load.Unit, Double)] = ["": (unit, 1), "w": (.W, 1), "kw": (.W, 1000), "va": (.VA, 1), "kva": (.VA, 1000), "a": (.A, 1)]
        guard let (u, times) = kinds[word] else { return .bad("Write W, kW, VA, kVA or A after the number.") }
        switch read(String(digits)) {
        case .empty: return .bad("Write a number.")
        case .bad(let why): return .bad(why)
        case .value(let v):
            // 1.1 × 1000 is not exactly 1100
            let x = times == 1 ? v : (v * times * 1000).rounded() / 1000
            guard x <= (u == .A ? Project.mostAmps : Project.mostLoad) else { return .bad("That is too much for one circuit.") }
            return .value(Load(x, u))
        }
    }
    public static func text(_ l: Load, comma: Bool = hasComma) -> String { "\(plain(l.value, comma: comma)) \(l.unit.rawValue)" }
}

/// Cable sizes in one way of writing each, so that they can be compared: `2.5 mm²`, `12 AWG`, `2/0 AWG`, `250 kcmil`.
public enum CableSize {
    /// A bare whole number is AWG when `american`, or else mm².
    public static func read(_ text: String, american: Bool) -> Typed<String> {
        let t = text.lowercased().filter { !$0.isWhitespace }
        if t.isEmpty { return .empty }
        let hint = "Write only the size: 2.5, 12 AWG or 250 kcmil."
        func whole(_ s: some StringProtocol) -> Int? { s.count <= 5 && !s.isEmpty && s.allSatisfy { $0.isASCII && $0.isNumber } ? Int(s) : nil }
        func gauge(_ s: some StringProtocol) -> Typed<String> {
            if s.hasSuffix("/0") { return whole(s.dropLast(2)).flatMap { (1...4).contains($0) ? .value("\($0)/0 AWG") : nil } ?? .bad(hint) }
            return whole(s).flatMap { n in n == 0 ? .value("1/0 AWG") : n <= 40 ? .value("\(n) AWG") : nil } ?? .bad(hint)
        }
        for word in ["kcmil", "mcm"] where t.hasSuffix(word) { return whole(t.dropLast(word.count)).flatMap { (100...2500).contains($0) ? .value("\($0) kcmil") : nil } ?? .bad(hint) }
        if t.hasSuffix("awg") { return gauge(t.dropLast(3)) }
        if t.hasPrefix("awg") { return gauge(t.dropFirst(3)) }
        if t.hasPrefix("#") { return gauge(t.dropFirst()) }
        if t.hasSuffix("/0") { return gauge(t) }
        var number = t[...], hasUnit = false
        for word in ["mm²", "mm2", "qmm", "mm"] where t.hasSuffix(word) { number = t.dropLast(word.count); hasUnit = true; break }
        if american, !hasUnit, whole(number) != nil { return gauge(number) }
        switch Numbers.read(String(number)) {
        case .value(let v) where (0.05...2000).contains(v): return .value(Numbers.plain(v, comma: false) + " mm²")
        case .bad(let why) where why.hasPrefix("Two"): return .bad(why)
        default: return .bad(hint)
        }
    }
    /// With the decimal sign of this Mac.
    public static func shown(_ size: String, comma: Bool = Numbers.hasComma) -> String { comma ? size.replacingOccurrences(of: ".", with: ",") : size }
}
