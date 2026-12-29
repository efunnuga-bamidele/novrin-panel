import CoreGraphics
import CoreText
import Foundation

/// Measures and fits texts. Results are kept, because the board is drawn again for every step of a drag.
public final class Letters: @unchecked Sendable {
    public struct Fit: Sendable { public let lines: [String]; public let size: Double; /// Something was left out, and ends with “…”
        public let isCut: Bool }
    private struct Key: Hashable { let text: String, width, height, largest, smallest: Double, bold: Bool }
    private let lock = NSLock()
    private var kept: [Key: Fit] = [:]
    public static let shared = Letters()

    public static func font(_ size: Double, bold: Bool) -> CTFont { CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil) }
    private static func line(_ s: String, _ size: Double, _ bold: Bool, _ colour: CGColor?) -> CTLine {
        var a: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): font(size, bold: bold)]
        if let colour { a[.init(kCTForegroundColorAttributeName as String)] = colour }
        return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: a))
    }
    /// Measured at a large size, since hinting makes small ones uneven.
    public static func width(_ s: String, _ size: Double, bold: Bool = false) -> Double { s.isEmpty ? 0 : CTLineGetTypographicBounds(line(s, 100, bold, nil), nil, nil, nil) * size / 100 }

    /// The largest size at which the text fits, in as many lines as there is room for.
    public func fit(_ text: String, width: Double, height: Double, largest: Double, smallest: Double, bold: Bool = false) -> Fit {
        let key = Key(text: text, width: width, height: height, largest: largest, smallest: smallest, bold: bold)
        lock.lock(); defer { lock.unlock() }
        if let f = kept[key] { return f }
        let f = Self.work(key)
        if kept.count > 20_000 { kept = [:] }
        kept[key] = f
        return f
    }
    private static func work(_ k: Key) -> Fit {
        let text = k.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return Fit(lines: [], size: k.largest, isCut: false) }
        var size = k.largest
        while true {
            let isLast = size <= k.smallest * 1.0001, most = max(1, Int(k.height / (size * 1.15) + 1e-6))
            let (lines, broke) = wrap(text, width: k.width, size: size, bold: k.bold)
            if lines.count <= most, !broke || isLast { return Fit(lines: lines, size: size, isCut: false) }
            if isLast {
                var some = Array(lines.prefix(most))
                var last = some[most - 1] + "…"
                while last.count > 1, width(last, size, bold: k.bold) > k.width { last = String(last.dropLast(2)) + "…" }
                some[most - 1] = last
                return Fit(lines: some, size: size, isCut: true)
            }
            size = max(k.smallest, size * 0.93)
        }
    }
    /// Lines no wider than `width`. A word that is too wide alone is broken, and `broke` says so.
    static func wrap(_ text: String, width: Double, size: Double, bold: Bool) -> (lines: [String], broke: Bool) {
        var lines: [String] = [], now = "", broke = false
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
            for word in paragraph.split(separator: " ") {
                let longer = now.isEmpty ? String(word) : now + " " + word
                if Self.width(longer, size, bold: bold) <= width { now = longer; continue }
                if !now.isEmpty { lines.append(now); now = "" }
                var rest = word[...]
                while Self.width(String(rest), size, bold: bold) > width, rest.count > 1 {
                    broke = true
                    // The longest piece that fits, found by halves
                    var low = 1, high = rest.count - 1
                    while low < high { let m = (low + high + 1) / 2; if Self.width(String(rest.prefix(m)), size, bold: bold) <= width { low = m } else { high = m - 1 } }
                    lines.append(String(rest.prefix(low)))
                    rest = rest.dropFirst(low)
                }
                now = String(rest)
            }
            lines.append(now); now = ""
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return (lines, broke)
    }

    public enum Side: Sendable { case left, centre, right }
    /// One line; `at.y` is the base line. The context's y goes down.
    public static func draw(_ s: String, in c: CGContext, at p: CGPoint, size: Double, side: Side = .left, bold: Bool = false, colour: CGColor) {
        guard !s.isEmpty else { return }
        let w = side == .left ? 0 : width(s, size, bold: bold)
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        c.textPosition = CGPoint(x: side == .left ? p.x : side == .centre ? p.x - w / 2 : p.x - w, y: p.y)
        CTLineDraw(line(s, size, bold, colour), c)
    }
    /// A text in a box, in the middle from top to bottom.
    @discardableResult public static func draw(_ s: String, in c: CGContext, box: CGRect, largest: Double, smallest: Double, side: Side = .centre, bold: Bool = false, colour: CGColor) -> Fit {
        let f = shared.fit(s, width: box.width, height: box.height, largest: largest, smallest: smallest, bold: bold)
        let all = Double(f.lines.count) * f.size * 1.15
        for (i, l) in f.lines.enumerated() {
            let y = box.midY - all / 2 + (Double(i) + 0.5) * f.size * 1.15 + f.size * 0.35
            draw(l, in: c, at: CGPoint(x: side == .left ? box.minX : side == .centre ? box.midX : box.maxX, y: y), size: f.size, side: side, bold: bold, colour: colour)
        }
        return f
    }
}

/// Colours of the drawing.
public struct Look: Sendable {
    public let ground, plate, edge, rail, empty, device, nose, ink, faint, mark, label, bad: CGColor
    private static func c(_ hex: UInt32, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: a) }
    public static let light = Look(ground: c(0xE9ECF2), plate: c(0xFFFFFF), edge: c(0x8D95A5), rail: c(0xC9CED8), empty: c(0xF3F5F9), device: c(0xF7F8FB), nose: c(0xE3E7EF), ink: c(0x171B26), faint: c(0x5A6273), mark: c(0x1667D9), label: c(0xFFFFFF), bad: c(0xC22B20))
    public static let dark = Look(ground: c(0x141926), plate: c(0x222938), edge: c(0x707C94), rail: c(0x4C566B), empty: c(0x1B2130), device: c(0x333C50), nose: c(0x414C64), ink: c(0xF2F5FB), faint: c(0xB4BED0), mark: c(0x6FB4FF), label: c(0x2A3244), bad: c(0xFF8A7A))
    /// White paper, black ink
    public static let paper = Look(ground: c(0xFFFFFF), plate: c(0xFFFFFF), edge: c(0x5A5A5A), rail: c(0xD6D6D6), empty: c(0xFFFFFF), device: c(0xFFFFFF), nose: c(0xEFEFEF), ink: c(0x000000), faint: c(0x404040), mark: c(0x000000), label: c(0xFFFFFF), bad: c(0x000000))

    public static func accent(_ k: Device.Kind) -> CGColor {
        switch k {
        case .main: c(0xD0453B)
        case .breaker: c(0x3B7DD8)
        case .rcd: c(0x2F9B62)
        case .rcbo: c(0x1E9AA8)
        case .surge: c(0x8A5BD6)
        case .contactor, .relay: c(0xD88A24)
        case .meter: c(0x6B7690)
        case .terminal, .blank, .own: c(0x9AA3B5)
        }
    }
}

/// The front of the board in millimetres, y downwards. Screen and paper use the same.
public struct Picture: Sendable {
    public static let module = 18.0, space = 25.4, deviceHeight = 85.0, labelHeight = 15.0
    static let side = 24.0, top = 16.0, breaker = 76.0, middle = 14.0, number = 11.0, words = 66.0, mainHeight = 100.0
    public let project: Project
    public init(_ p: Project) { project = p }
    private var b: Board { project.board }

    public var size: CGSize {
        b.kind == .rail ? CGSize(width: 2 * Self.side + Double(b.modules) * Self.module, height: 2 * Self.top + Double(b.rows - 1) * b.pitch + Self.deviceHeight + Self.labelHeight + 2)
            : CGSize(width: 2 * (Self.top + Self.words + Self.number + Self.breaker) + Self.middle, height: 2 * Self.top + mainRoom + Double(b.spaces / 2) * Self.space)
    }
    private var mainRoom: Double { b.hasMain ? Self.mainHeight + 10 : 0 }
    func railTop(_ row: Int) -> Double { Self.top + Double(row) * b.pitch }
    private func column(left: Bool) -> Double { let x = Self.top + Self.words + Self.number; return left ? x : x + Self.breaker + Self.middle }

    /// The body of a device that is there.
    public func rect(_ d: Device, at place: Place) -> CGRect {
        switch place {
        case .rail(let row, let at): return CGRect(x: Self.side + Double(at) * Self.module / 2, y: railTop(row), width: Double(d.width) * Self.module / 2, height: Self.deviceHeight)
        case .space(let s): return CGRect(x: column(left: s % 2 == 1), y: Self.top + mainRoom + Double((s - 1) / 2) * Self.space, width: Self.breaker, height: Double(project.size(d)) * Self.space)
        case .main: return CGRect(x: size.width / 2 - 38, y: Self.top, width: 76, height: Self.mainHeight)
        }
    }
    /// The field for its label.
    public func labelRect(_ d: Device, at place: Place) -> CGRect {
        let r = rect(d, at: place)
        switch place {
        case .rail: return CGRect(x: r.minX, y: r.maxY + 2, width: r.width, height: Self.labelHeight)
        case .space(let s): return CGRect(x: s % 2 == 1 ? Self.top : r.maxX + Self.number, y: r.minY, width: Self.words, height: r.height)
        case .main: return CGRect(x: r.maxX + 4, y: r.minY, width: Self.words, height: 25)
        }
    }
    /// The device under a point; its label counts too.
    public func device(at p: CGPoint) -> Device? {
        project.devices.last { d in d.place.map { rect(d, at: $0).contains(p) || labelRect(d, at: $0).contains(p) } ?? false }
    }
    /// The free place nearest to a device whose upper left corner is at `corner`. Nil when it is far from the board or nothing is free there.
    public func place(for d: Device, corner: CGPoint) -> Place? {
        let whole = CGRect(origin: .zero, size: size), w = b.kind == .rail ? Double(d.width) * Self.module / 2 : Self.breaker, h = b.kind == .rail ? Self.deviceHeight : Double(project.size(d)) * Self.space
        guard corner.x.isFinite, corner.y.isFinite, whole.insetBy(dx: -20, dy: -20).contains(CGPoint(x: corner.x + w / 2, y: corner.y + min(h, Self.deviceHeight) / 2)) else { return nil }
        switch b.kind {
        case .rail:
            let row = min(max(0, Int(((corner.y - Self.top) / b.pitch).rounded())), b.rows - 1)
            return project.nearest(d, row: row, at: (corner.x - Self.side) / (Self.module / 2))
        case .spaces:
            if b.hasMain, d.kind == .main, corner.y < Self.top + mainRoom - 30 { return project.fits(d, at: .main) ? .main : nil }
            let isLeft = corner.x + w / 2 < size.width / 2, line = min(max(0, Int(((corner.y - Self.top - mainRoom) / Self.space).rounded())), b.spaces / 2 - 1)
            return project.nearest(d, space: line * 2 + (isLeft ? 1 : 2))
        }
    }

    /// `picked` gets a frame. `hidden` is being dragged and is drawn by the caller. `bad` are devices with a mistake.
    public func draw(in c: CGContext, look: Look, picked: Set<Int> = [], hidden: Int? = nil, bad: Set<Int> = []) {
        let all = CGRect(origin: .zero, size: size)
        c.setFillColor(look.plate); c.setStrokeColor(look.edge); c.setLineWidth(0.7)
        c.addPath(CGPath(roundedRect: all.insetBy(dx: 1, dy: 1), cornerWidth: 6, cornerHeight: 6, transform: nil)); c.drawPath(using: .fillStroke)
        if b.kind == .rail { drawRails(c, look, hidden) } else { drawSpaces(c, look, hidden) }
        for d in project.devices where d.id != hidden { if let p = d.place { draw(d, at: p, in: c, look: look, isPicked: picked.contains(d.id), isBad: bad.contains(d.id)) } }
    }
    private func drawRails(_ c: CGContext, _ look: Look, _ hidden: Int?) {
        let w = Double(b.modules) * Self.module
        for row in 0..<b.rows {
            let y = railTop(row), mid = y + Self.deviceHeight / 2
            c.setFillColor(look.empty); c.fill(CGRect(x: Self.side, y: y, width: w, height: Self.deviceHeight))
            c.setFillColor(look.rail); c.fill(CGRect(x: Self.side, y: mid - 17.5, width: w, height: 35))
            c.setStrokeColor(look.edge); c.setLineWidth(0.25)
            c.stroke(CGRect(x: Self.side, y: y, width: w, height: Self.deviceHeight))
            for m in 1..<max(2, b.modules) where m < b.modules { let x = Self.side + Double(m) * Self.module; c.move(to: CGPoint(x: x, y: mid - 22.5)); c.addLine(to: CGPoint(x: x, y: mid + 22.5)) }
            c.strokePath()
            Letters.draw("\(row + 1)", in: c, at: CGPoint(x: Self.side / 2, y: mid + 3), size: 8, side: .centre, bold: true, colour: look.faint)
            for g in project.gaps(row: row, ignoring: hidden) {
                let r = CGRect(x: Self.side + Double(g.lowerBound) * 9, y: mid - 22.5, width: Double(g.count) * 9, height: 45)
                Letters.draw(g.count == 1 ? "½ free" : "\(Numbers.plain(Double(g.count) / 2)) free", in: c, box: r.insetBy(dx: 0.5, dy: 14), largest: 6.5, smallest: 1.8, colour: look.faint)
            }
        }
    }
    private func drawSpaces(_ c: CGContext, _ look: Look, _ hidden: Int?) {
        var used = Set<Int>()
        for d in project.devices where d.id != hidden { used.formUnion(project.spaces(d)) }
        for s in 1...b.spaces {
            let left = s % 2 == 1, r = CGRect(x: column(left: left), y: Self.top + mainRoom + Double((s - 1) / 2) * Self.space, width: Self.breaker, height: Self.space)
            c.setFillColor(look.empty); c.setStrokeColor(look.edge); c.setLineWidth(0.25); c.addRect(r); c.drawPath(using: .fillStroke)
            Letters.draw("\(s)", in: c, at: CGPoint(x: left ? r.minX - Self.number / 2 : r.maxX + Self.number / 2, y: r.midY + 2.2), size: 6, side: .centre, bold: true, colour: look.ink)
            if !used.contains(s) { Letters.draw("free, \(project.supply.name(project.line(ofSpace: s)))", in: c, at: CGPoint(x: r.midX, y: r.midY + 1.5), size: 4, side: .centre, colour: look.faint) }
        }
        if b.hasMain, !project.devices.contains(where: { $0.place == .main && $0.id != hidden }) {
            let r = CGRect(x: size.width / 2 - 38, y: Self.top, width: 76, height: Self.mainHeight)
            c.setFillColor(look.empty); c.setStrokeColor(look.edge); c.setLineWidth(0.25); c.addRect(r); c.drawPath(using: .fillStroke)
            Letters.draw("Place for the main breaker", in: c, box: r.insetBy(dx: 6, dy: 30), largest: 5, smallest: 3, colour: look.faint)
        }
    }

    /// One device with its label.
    public func draw(_ d: Device, at place: Place, in c: CGContext, look: Look, isPicked: Bool = false, isBad: Bool = false) {
        let circuit = project.circuit(behind: d.id), r = rect(d, at: place), lr = labelRect(d, at: place), body = r.insetBy(dx: 0.3, dy: 0.3)
        body_(c, look, body)
        let accent = Look.accent(d.kind)
        if case .rail = place {
            let mid = r.midY, nose = CGRect(x: body.minX, y: mid - 22.5, width: body.width, height: 45), w = body.width - 1.6, x = body.minX + 0.8
            c.setFillColor(look.nose); c.fill(nose)
            c.setFillColor(accent); c.fill(CGRect(x: nose.minX, y: nose.minY, width: nose.width, height: 2))
            c.setStrokeColor(look.edge); c.setLineWidth(0.25); c.stroke(nose)
            Letters.draw(d.name, in: c, box: CGRect(x: x, y: body.minY + 1.5, width: w, height: 8), largest: 5.5, smallest: 1.8, bold: true, colour: look.ink)
            let on = circuit.map { $0.role == .dc ? "DC" : project.supply.name(project.lines($0)) } ?? ""
            Letters.draw(on, in: c, box: CGRect(x: x, y: body.minY + 10, width: w, height: 8.5), largest: 4, smallest: 1.8, colour: look.faint)
            let has = d.kind.hasPoles && d.kind != .own && d.kind != .contactor
            let main = !d.ratingText.isEmpty ? d.ratingText : d.kind == .blank ? "" : d.kind == .own && !d.text.isEmpty ? d.text : d.kind.title
            Letters.draw(main, in: c, box: CGRect(x: x, y: nose.minY + 3, width: w, height: 9), largest: 6, smallest: 1.8, bold: true, colour: look.ink)
            let second = d.kind.hasLeakage ? d.leakageText : main == d.text ? "" : d.text
            if has { toggle(c, look, CGRect(x: body.midX - min(d.width >= 4 ? 14 : 5, body.width * 0.35), y: nose.minY + 13.5, width: 2 * min(d.width >= 4 ? 14 : 5, body.width * 0.35), height: 13), accent) }
            Letters.draw(second, in: c, box: CGRect(x: x, y: has ? nose.minY + 28 : nose.minY + 14, width: w, height: has ? 15 : 28), largest: 4, smallest: 1.8, colour: look.faint)
            if let circuit { Letters.draw(project.number(circuit), in: c, box: CGRect(x: x, y: nose.maxY + 3, width: w, height: 14), largest: 10, smallest: 2, bold: true, colour: look.ink) }
            c.setFillColor(look.label); c.setStrokeColor(look.edge); c.setLineWidth(0.25); c.addRect(lr); c.drawPath(using: .fillStroke)
            Letters.draw(Labels.words(project, d).text, in: c, box: lr.insetBy(dx: 0.8, dy: 0.8), largest: 4, smallest: 1.6, colour: look.ink)
        } else {
            let isMain = place == .main
            c.setFillColor(accent); c.fill(CGRect(x: body.minX, y: body.minY, width: 2.5, height: body.height))
            let left: Bool = { if case .space(let s) = place { s % 2 == 1 } else { true } }()
            // The handle is on the side of the middle
            toggle(c, look, CGRect(x: left && !isMain ? body.maxX - 22 : body.minX + 7, y: body.midY - 5, width: 15, height: 10), accent)
            let words = CGRect(x: left && !isMain ? body.minX + 5 : body.minX + 25, y: body.minY + 1.5, width: body.width - 30, height: body.height - 3)
            let half = words.height / 2
            Letters.draw([d.name, d.ratingText].filter { !$0.isEmpty }.joined(separator: "  "), in: c, box: CGRect(x: words.minX, y: words.minY, width: words.width, height: half), largest: 6.5, smallest: 2, bold: true, colour: look.ink)
            let on = circuit.map { $0.role == .dc ? "DC" : project.supply.name(project.lines($0)) } ?? ""
            Letters.draw([d.kind == .breaker ? "" : d.kind.title, d.kind.hasPoles ? "\(d.poles)P" : "", on, d.leakageText].filter { !$0.isEmpty }.joined(separator: "  "), in: c, box: CGRect(x: words.minX, y: words.minY + half, width: words.width, height: half), largest: 4.5, smallest: 2, colour: look.faint)
            Letters.draw(Labels.words(project, d).text, in: c, box: lr.insetBy(dx: 2, dy: 1.5), largest: 6, smallest: 2, side: isMain ? .left : left ? .right : .left, colour: look.ink)
        }
        if isBad { c.setFillColor(look.bad); c.fillEllipse(in: CGRect(x: body.maxX - 4.5, y: body.minY + 1, width: 3.5, height: 3.5)) }
        if isPicked { c.setStrokeColor(look.mark); c.setLineWidth(1.6); c.addPath(CGPath(roundedRect: r.insetBy(dx: 0.4, dy: 0.4), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)); c.strokePath() }
    }
    private func body_(_ c: CGContext, _ look: Look, _ r: CGRect) {
        c.setFillColor(look.device); c.setStrokeColor(look.edge); c.setLineWidth(0.4)
        c.addPath(CGPath(roundedRect: r, cornerWidth: 1, cornerHeight: 1, transform: nil)); c.drawPath(using: .fillStroke)
    }
    private func toggle(_ c: CGContext, _ look: Look, _ r: CGRect, _ accent: CGColor) {
        c.setFillColor(look.device); c.setStrokeColor(look.edge); c.setLineWidth(0.3); c.addRect(r); c.drawPath(using: .fillStroke)
        c.setFillColor(accent)
        c.fill(r.width > r.height * 1.6 || r.height < 11 ? CGRect(x: r.minX + 1, y: r.minY + 1.5, width: r.width - 2, height: r.height - 3) : CGRect(x: r.minX + 1, y: r.minY + 1, width: r.width - 2, height: r.height / 2 - 1))
    }
}
