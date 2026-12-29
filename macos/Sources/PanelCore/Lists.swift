import Foundation

/// Circuits and parts as rows of text, headings first; the same for paper, CSV and the window.
public enum Lists {
    public struct Part: Equatable, Sendable { public var count: Int; public let title, text, order: String; public var names: [String] }

    /// Equal devices together, in the order of the board.
    public static func parts(_ p: Project) -> [Part] {
        var all: [Part] = [], at: [String: Int] = [:]
        for d in p.devices {
            let size = p.board.kind == .rail ? p.roomText(d.width) : p.roomText(p.size(d))
            let title = d.summary + ", " + size, key = [title, d.text, d.order].joined(separator: "\u{1}")
            if let i = at[key] { all[i].count += 1; if !d.name.isEmpty { all[i].names.append(d.name) } } else { at[key] = all.count; all.append(Part(count: 1, title: title, text: d.text, order: d.order, names: d.name.isEmpty ? [] : [d.name])) }
        }
        return all
    }
    public static func boardTitle(_ p: Project) -> String {
        p.board.kind == .rail ? "Board for DIN rail, \(p.board.rows) row\(p.board.rows == 1 ? "" : "s") of \(p.board.modules) modules" : "American board, \(p.board.spaces) spaces" + (p.board.hasMain ? " and a main breaker" : "")
    }
    public static func partRows(_ p: Project) -> [[String]] {
        [["Quantity", "Part", "Text", "Order number", "Names"], ["1", boardTitle(p), "", "", ""]]
            + parts(p).map { ["\($0.count)", $0.title, $0.text, $0.order, $0.names.joined(separator: ", ")] }
    }

    public static let circuitHeads = ["No.", "Name", "Room", "Breaker", "Poles", "Phase", "Cable", "Size", "Allowed (A)", "Load", "Power factor", "Diversity", "Current (A)", "RCD", "Kind", "Notes"]
    /// Breaker with its values: `F1 B16`, `none`
    public static func breaker(_ p: Project, _ c: Circuit) -> String {
        guard let d = p.device(c.breaker) else { return "none" }
        let t = [d.name, d.ratingText].filter { !$0.isEmpty }.joined(separator: " ")
        return (t.isEmpty ? d.kind.title : t) + (d.place == nil ? " (not on the board)" : "")
    }
    /// `RCD1`, `RCBO` or `none`
    public static func rcd(_ p: Project, _ c: Circuit) -> String {
        let own = p.device(c.breaker)?.kind == .rcbo ? "RCBO" : nil, front = p.device(c.rcd).map { $0.name.isEmpty ? "RCD" : $0.name }
        return [own, front].compactMap { $0 }.isEmpty ? "none" : [own, front].compactMap { $0 }.joined(separator: " + ")
    }
    public static func phase(_ p: Project, _ c: Circuit) -> String { c.role == .dc ? "DC" : p.supply.name(p.lines(c)) }
    public static func circuitRows(_ p: Project, comma: Bool = Numbers.hasComma) -> [[String]] {
        [circuitHeads] + p.sortedCircuits.map { c in
            let d = p.device(c.breaker), l = p.load(c)
            return [p.number(c), c.name, c.room, breaker(p, c), d.map { "\($0.poles)" } ?? "", phase(p, c), c.cableType, c.cable.map { CableSize.shown($0, comma: comma) } ?? "",
                    (c.allowed ?? c.cable.flatMap { s in p.cables.first { $0.size == s }?.allowed }).map { Numbers.plain($0, comma: comma) } ?? "", c.load.map { Numbers.text($0, comma: comma) } ?? "",
                    c.powerFactor.map { Numbers.plain($0, comma: comma) } ?? "", c.diversity.map { Numbers.plain($0 * 100, comma: comma) + " %" } ?? "",
                    l.amps.map { Numbers.up($0, places: 1, comma: comma) } ?? "?", rcd(p, c), c.role.title, c.notes]
        }
    }

    // MARK: CSV

    private static func isDangerous(_ s: Substring) -> Bool { s.first { !$0.isWhitespace && !$0.isNewline }.map { "=+-@＝＋－＠".contains($0) } ?? false }
    /// A cell that a spreadsheet would run as a formula gets an apostrophe in front.
    static func harmless(_ s: String) -> String { isDangerous(s.drop { $0 == "'" || $0.isWhitespace }) ? "'" + s : s }
    public static func csv(_ rows: [[String]], comma: Bool = Numbers.hasComma) -> Data {
        let separator = comma ? ";" : ","
        let text = rows.map { $0.map { cell in
            let c = harmless(cell)
            return c.contains(where: { ",;\t\"".contains($0) || $0.isNewline }) ? "\"" + c.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : c
        }.joined(separator: separator) }.joined(separator: "\r\n") + "\r\n"
        return Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8)
    }
}
