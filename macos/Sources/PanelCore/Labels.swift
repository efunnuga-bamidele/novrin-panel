import CoreGraphics
import Foundation

/// The strips beside the devices, in true size.
public enum Labels {
    static let point = 25.4 / 72
    /// Letters on strips are never smaller than 4.5 points.
    static let smallest = 4.5 * point
    static let edge = 0.8

    /// What stands on the label of a device.
    public static func words(_ p: Project, _ d: Device) -> (number: String, text: String) {
        if let c = p.circuit(behind: d.id) { return (p.number(c), [c.name, c.room].filter { !$0.isEmpty }.joined(separator: ", ")) }
        if d.kind == .blank { return ("", d.text) }
        return ("", d.text.isEmpty ? [d.name, d.kind == .rcd ? "RCD" : d.kind.title, d.leakage.map { Numbers.plain($0) + " mA" } ?? ""].filter { !$0.isEmpty }.joined(separator: " ") : [d.name, d.text].filter { !$0.isEmpty }.joined(separator: " "))
    }

    /// One field of a strip. `length` is along the strip.
    public struct Field: Equatable, Sendable {
        public var length: Double
        public let device: Int?
        public let number, text: String
        /// A field longer than the paper goes on in the next piece.
        public var isContinued = false
    }
    /// A strip that fits on the paper.
    public struct Piece: Equatable, Sendable {
        public let title: String
        public let fields: [Field]
        public var length: Double { fields.reduce(0) { $0 + $1.length } }
    }

    /// Every row with a device, or both sides of an American board, as one long strip.
    public static func strips(_ p: Project) -> [Piece] {
        func field(_ d: Device?, _ length: Double) -> Field { let w = d.map { words(p, $0) } ?? ("", ""); return Field(length: length, device: d?.id, number: w.0, text: w.1) }
        if p.board.kind == .rail {
            let half = p.labels.moduleWidth / 2
            return (0..<p.board.rows).filter { !p.inRow($0).isEmpty }.map { row in
                var at = 0, all: [Field] = []
                for d in p.inRow(row) {
                    guard case .rail(_, let start)? = d.place else { continue }
                    if start > at { all.append(field(nil, Double(start - at) * half)) }
                    all.append(field(d, Double(d.width) * half))
                    at = start + d.width
                }
                if at < p.board.modules * 2 { all.append(field(nil, Double(p.board.modules * 2 - at) * half)) }
                return Piece(title: "Row \(row + 1)", fields: all)
            }
        }
        // A main breaker above the columns has a label of its own
        let main = p.devices.filter { $0.place == .main }.map { Piece(title: "Main breaker", fields: [field($0, Picture.space)]) }
        return [1, 2].map { side in
            var all: [Field] = [], s = side
            while s <= p.board.spaces {
                if let d = p.devices.first(where: { $0.place == .space(s) }) { let n = p.size(d); all.append(field(d, Double(n) * Picture.space)); s += n * 2 }
                else { all.append(Field(length: Picture.space, device: nil, number: "\(s)", text: "")); s += 2 }
            }
            return Piece(title: side == 1 ? "Left side" : "Right side", fields: all)
        } + main
    }
    /// Cut between two fields where the paper ends.
    public static func pieces(_ p: Project, longest: Double) -> [Piece] {
        strips(p).flatMap { strip -> [Piece] in
            var all: [[Field]] = [[]], used = 0.0
            for f in strip.fields {
                var f = f
                while f.length > 0 {
                    if used + f.length <= longest + 1e-6 { all[all.count - 1].append(f); used += f.length; break }
                    if used > 0 { all.append([]); used = 0; continue }
                    // Longer than the paper by itself
                    var part = f
                    part.length = longest; part.isContinued = true
                    all[all.count - 1].append(part)
                    f.length -= longest; f.isContinued = true
                    all.append([]); used = 0
                }
            }
            return all.enumerated().map { i, fields in Piece(title: strip.title + (all.count > 1 ? ", part \(i + 1) of \(all.count)" : ""), fields: fields) }
        }
    }

    /// Where number and text of a field go. `r` is the field on the paper.
    static func boxes(_ f: Field, _ r: CGRect, vertical: Bool) -> (number: CGRect, text: CGRect) {
        let i = r.insetBy(dx: edge, dy: edge)
        if f.number.isEmpty { return (.zero, i) }
        if vertical { let w = min(14, i.width * 0.25); return (CGRect(x: i.minX, y: i.minY, width: w, height: i.height), CGRect(x: i.minX + w + 1, y: i.minY, width: i.width - w - 1, height: i.height)) }
        if f.text.isEmpty { return (i, .zero) }
        let h = i.height * 0.36
        return (CGRect(x: i.minX, y: i.minY, width: i.width, height: h), CGRect(x: i.minX, y: i.minY + h, width: i.width, height: i.height - h))
    }
    static func fit(_ f: Field, _ r: CGRect, vertical: Bool) -> (number: Letters.Fit, text: Letters.Fit) {
        let b = boxes(f, r, vertical: vertical)
        // The number is made as small as it takes; it is never cut
        return (Letters.shared.fit(f.number, width: b.number.width, height: b.number.height, largest: vertical ? 6 : 4.5, smallest: 0.6, bold: true),
                Letters.shared.fit(f.text, width: b.text.width, height: b.text.height, largest: vertical ? 5 : 3.6, smallest: smallest))
    }
    /// Devices whose text does not fit on the strip.
    public static func tooLong(_ p: Project) -> [(Int, String)] {
        let vertical = p.board.kind == .spaces
        return strips(p).flatMap(\.fields).compactMap { f in
            guard let id = f.device, !f.text.isEmpty else { return nil }
            let r = vertical ? CGRect(x: 0, y: 0, width: p.labels.spaceWidth, height: f.length) : CGRect(x: 0, y: 0, width: f.length, height: p.labels.height)
            return fit(f, r, vertical: vertical).text.isCut ? (id, f.text) : nil
        }
    }
    /// Devices whose number is smaller than the smallest letters, because it is long.
    public static func tooSmall(_ p: Project) -> [(Int, String)] {
        let vertical = p.board.kind == .spaces
        return strips(p).flatMap(\.fields).compactMap { f in
            guard let id = f.device, !f.number.isEmpty else { return nil }
            let r = vertical ? CGRect(x: 0, y: 0, width: p.labels.spaceWidth, height: f.length) : CGRect(x: 0, y: 0, width: f.length, height: p.labels.height)
            let n = fit(f, r, vertical: vertical).number
            return n.isCut || n.size < smallest - 1e-9 ? (id, f.number) : nil
        }
    }
    /// The words of a warning label beside its sign.
    static func warningBox(_ r: CGRect) -> CGRect { let s = min(r.height - 8, r.width * 0.28); return CGRect(x: r.minX + 4 + s + 4, y: r.minY + 3, width: r.width - s - 12, height: r.height - 6) }
    static let warningSizes = (largest: 8.0, smallest: 1.6)
    public static func isCut(warning text: String, _ l: LabelSettings) -> Bool {
        let b = warningBox(CGRect(x: 0, y: 0, width: l.warningWidth, height: l.warningHeight))
        return Letters.shared.fit(text, width: b.width, height: b.height, largest: warningSizes.largest, smallest: warningSizes.smallest, bold: true).isCut
    }
    /// Draws one strip from `at`, unit millimetres, y downwards.
    static func draw(_ piece: Piece, at: CGPoint, width: Double, vertical: Bool, in c: CGContext) {
        let ink = Look.paper.ink
        var along = 0.0
        for f in piece.fields {
            let r = vertical ? CGRect(x: at.x, y: at.y + along, width: width, height: f.length) : CGRect(x: at.x + along, y: at.y, width: f.length, height: width)
            along += f.length
            c.setStrokeColor(ink); c.setLineWidth(0.1); c.stroke(r)
            let b = boxes(f, r, vertical: vertical), fits = fit(f, r, vertical: vertical)
            for (box, text, bold) in [(b.number, fits.number, true), (b.text, fits.text, false)] where !text.lines.isEmpty {
                let all = Double(text.lines.count) * text.size * 1.15
                for (i, l) in text.lines.enumerated() { Letters.draw(l, in: c, at: CGPoint(x: vertical && !bold ? box.minX : box.midX, y: box.midY - all / 2 + (Double(i) + 0.5) * text.size * 1.15 + text.size * 0.35), size: text.size, side: vertical && !bold ? .left : .centre, bold: bold, colour: ink) }
            }
        }
    }

    /// Offered in the window. General words, not those of a standard.
    public static let proposals = [
        "Danger: electricity. Only a qualified person may open this board.",
        "Switch off the main switch and check that there is no voltage before you work here.",
        "More than one supply. Switch off every one of them before work.",
        "Solar system: some parts are live whenever there is daylight.",
        "Battery system: some parts stay live when the mains are off.",
        "Press the test button of the RCD regularly.",
        "Keep the space in front of this board free.",
    ]
}
