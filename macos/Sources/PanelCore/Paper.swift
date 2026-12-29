import CoreGraphics
import CoreText
import Foundation

public enum PaperKind: String, CaseIterable, Sendable {
    case all, board, circuits, loads, parts, door, strips, warnings
    public var title: String {
        switch self {
        case .all: "Everything"
        case .board: "Board"
        case .circuits: "Circuits"
        case .loads: "Loads and checks"
        case .parts: "Parts list"
        case .door: "Circuit list for the door"
        case .strips: "Device labels"
        case .warnings: "Warning labels"
        }
    }
    /// Has a ruler and must not be scaled.
    public var isTrueSize: Bool { self == .strips || self == .warnings }
}
public enum PaperSize: String, CaseIterable, Sendable {
    case a4, letter
    /// Millimetres, upright
    var size: CGSize { self == .a4 ? CGSize(width: 210, height: 297) : CGSize(width: 215.9, height: 279.4) }
    public var title: String { self == .a4 ? "A4" : "US Letter" }
}

/// Pages in millimetres, y downwards. PDF, preview and printing are the same data.
public enum Paper {
    static let margin = 12.0, foot = 27.0, ink = Look.paper.ink, faint = Look.paper.faint
    struct Page { let title: String; let lying: Bool; let draw: (CGContext, CGRect) -> Void }

    public static func pdf(_ p: Project, _ kind: PaperKind, _ paper: PaperSize = .a4) -> Data {
        let pages = kind == .all ? PaperKind.allCases.dropFirst().filter { $0 != .warnings || !p.labels.warnings.isEmpty }.flatMap { Self.pages(p, $0, paper) } : Self.pages(p, kind, paper)
        let data = NSMutableData(), k = 72 / 25.4
        let info = [kCGPDFContextTitle: p.titleBlock.title.isEmpty ? "Panel" : p.titleBlock.title, kCGPDFContextCreator: "Novrin Panel"] as CFDictionary
        guard let c = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: nil, info) else { return Data() }
        for (n, page) in pages.enumerated() {
            let s = page.lying ? CGSize(width: paper.size.height, height: paper.size.width) : paper.size
            var box = CGRect(x: 0, y: 0, width: s.width * k, height: s.height * k)
            c.beginPage(mediaBox: &box)
            c.translateBy(x: 0, y: box.height)
            c.scaleBy(x: k, y: -k)
            let inner = CGRect(x: margin, y: margin, width: s.width - 2 * margin, height: s.height - 2 * margin - foot)
            Letters.draw(page.title, in: c, at: CGPoint(x: margin, y: margin + 4.5), size: 5.5, bold: true, colour: ink)
            c.saveGState()
            page.draw(c, CGRect(x: inner.minX, y: inner.minY + 9, width: inner.width, height: inner.height - 9))
            c.restoreGState()
            footer(p, c, CGRect(x: margin, y: s.height - margin - foot + 3, width: s.width - 2 * margin, height: foot - 3), "Page \(n + 1) of \(pages.count)")
            c.endPage()
        }
        c.closePDF()
        return data as Data
    }
    /// The area of a page for its content.
    private static func area(_ paper: PaperSize, lying: Bool) -> CGSize {
        let s = lying ? CGSize(width: paper.size.height, height: paper.size.width) : paper.size
        return CGSize(width: s.width - 2 * margin, height: s.height - 2 * margin - foot - 9)
    }

    private static func footer(_ p: Project, _ c: CGContext, _ r: CGRect, _ page: String) {
        c.setStrokeColor(ink); c.setLineWidth(0.25)
        let words = CGRect(x: r.minX, y: r.minY, width: r.width, height: 8), block = CGRect(x: r.minX, y: r.minY + 9, width: r.width, height: 15)
        Letters.draw(Checks.caution, in: c, box: words, largest: 2.9, smallest: 1.9, side: .left, bold: true, colour: ink)
        c.stroke(block)
        let t = p.titleBlock, shares: [(String, String, Double)] = [("Title", t.title, 0.25), ("Number", t.number, 0.1), ("Place", t.place, 0.15), ("Company", t.company, 0.14), ("Drawn by", t.drawnBy, 0.1), ("Checked by", t.checkedBy, 0.1), ("Date", t.date, 0.09), ("Rev.", t.revision, 0.07)]
        var x = block.minX
        for (name, value, share) in shares {
            let w = block.width * share
            if x > block.minX { c.move(to: CGPoint(x: x, y: block.minY)); c.addLine(to: CGPoint(x: x, y: block.maxY)); c.strokePath() }
            Letters.draw(name, in: c, at: CGPoint(x: x + 1, y: block.minY + 2.8), size: 2, colour: faint)
            Letters.draw(value, in: c, box: CGRect(x: x + 1, y: block.minY + 3.6, width: w - 2, height: 10.8), largest: 3.6, smallest: 1.8, side: .left, colour: ink)
            x += w
        }
        Letters.draw(page + "  ·  Novrin Panel", in: c, at: CGPoint(x: r.maxX, y: r.maxY + 3.6), size: 2.4, side: .right, colour: faint)
    }

    static func pages(_ p: Project, _ kind: PaperKind, _ paper: PaperSize) -> [Page] {
        switch kind {
        case .all: []
        case .board: [board(p, paper)] + tray(p, paper)
        case .circuits: circuits(p, paper)
        case .loads: loads(p, paper)
        case .parts: table("Parts list", Lists.partRows(p), [0.09, 0.4, 0.16, 0.15, 0.2], paper, lying: false)
        case .door: door(p, paper)
        case .strips: strips(p, paper)
        case .warnings: warnings(p, paper)
        }
    }

    // MARK: Board

    public static let scales = [1, 1.5, 2, 2.5, 3, 4, 5, 6, 7.5, 10, 15, 20, 25, 30, 40, 50]
    static func scale(_ size: CGSize, in a: CGSize) -> Double { scales.first { size.width / $0 <= a.width && size.height / $0 <= a.height } ?? 100 }
    private static func board(_ p: Project, _ paper: PaperSize) -> Page {
        let picture = Picture(p), size = picture.size, up = scale(size, in: area(paper, lying: false)), flat = scale(size, in: area(paper, lying: true)), k = min(up, flat)
        return Page(title: "Board, scale 1 : \(Numbers.plain(k))", lying: flat < up) { c, r in
            c.translateBy(x: r.midX - size.width / k / 2, y: r.minY)
            c.scaleBy(x: 1 / k, y: 1 / k)
            picture.draw(in: c, look: .paper)
        }
    }
    /// What is not on the board may not be missing on paper.
    private static func tray(_ p: Project, _ paper: PaperSize) -> [Page] {
        let left = p.devices.filter { $0.place == nil }
        return left.isEmpty ? [] : table("Not on the board", [["Name", "Device", "Circuit"]] + left.map { d in [d.name, d.summary, p.circuit(behind: d.id).map(p.title) ?? ""] }, [0.2, 0.4, 0.4], paper, lying: false)
    }

    // MARK: Tables

    /// Rows go on over as many pages as they need. Nothing is cut: long cells wrap, and go on on the next page.
    static func table(_ title: String, _ rows: [[String]], _ shares: [Double], _ paper: PaperSize, lying: Bool, size: Double = 3) -> [Page] {
        let a = area(paper, lying: lying), widths = shares.map { $0 * a.width }, step = size * 1.2, pad = 1.1
        func lines(_ row: [String], bold: Bool) -> [[String]] { zip(row, widths).map { Letters.wrap($0, width: $1 - 2 * pad, size: size, bold: bold).lines } }
        struct Chunk { let cells: [[String]]; let height: Double }
        let head = lines(rows[0], bold: true), headHeight = Double(max(1, head.map(\.count).max() ?? 1)) * step + 2 * pad
        var pages: [[Chunk]] = [[]], room = a.height - headHeight
        for row in rows.dropFirst() {
            var cells = lines(row, bold: false)
            while true {
                let need = max(1, cells.map(\.count).max() ?? 1), whole = Double(need) * step + 2 * pad
                if whole <= room { pages[pages.count - 1].append(Chunk(cells: cells, height: whole)); room -= whole; break }
                let fit = Int((a.height - headHeight - 2 * pad) / step)
                if need > fit, room > 6 * step {
                    let n = Int((room - 2 * pad) / step)
                    pages[pages.count - 1].append(Chunk(cells: cells.map { Array($0.prefix(n)) }, height: Double(n) * step + 2 * pad))
                    cells = cells.map { Array($0.dropFirst(n)) }
                }
                pages.append([]); room = a.height - headHeight
            }
        }
        return pages.enumerated().map { i, chunks in
            Page(title: title + (pages.count > 1 ? " (\(i + 1) of \(pages.count))" : ""), lying: lying) { c, r in
                var y = r.minY
                func draw(_ cells: [[String]], _ height: Double, bold: Bool) {
                    var x = r.minX
                    if bold { c.setFillColor(Look.paper.nose); c.fill(CGRect(x: r.minX, y: y, width: r.width, height: height)) }
                    c.setStrokeColor(ink); c.setLineWidth(0.15)
                    for (cell, w) in zip(cells, widths) {
                        for (n, l) in cell.enumerated() { Letters.draw(l, in: c, at: CGPoint(x: x + pad, y: y + pad + (Double(n) + 0.8) * step), size: size, bold: bold, colour: ink) }
                        c.stroke(CGRect(x: x, y: y, width: w, height: height))
                        x += w
                    }
                    y += height
                }
                draw(head, headHeight, bold: true)
                for k in chunks { draw(k.cells, k.height, bold: false) }
                if rows.count == 1 { Letters.draw("Nothing here yet.", in: c, at: CGPoint(x: r.minX, y: y + 6), size: 3.2, colour: faint) }
            }
        }
    }
    private static func circuits(_ p: Project, _ paper: PaperSize) -> [Page] {
        table("Circuits", Lists.circuitRows(p), [0.05, 0.12, 0.08, 0.08, 0.04, 0.05, 0.07, 0.06, 0.06, 0.06, 0.05, 0.06, 0.05, 0.05, 0.05, 0.07], paper, lying: true, size: 2.5)
    }
    private static func door(_ p: Project, _ paper: PaperSize) -> [Page] {
        let rows = p.sortedCircuits.map { [p.number($0), $0.name, $0.room, Lists.breaker(p, $0), Lists.phase(p, $0), Lists.rcd(p, $0)] }
        return table("Circuits of this board", [["No.", "Circuit", "Room", "Breaker", "Phase", "RCD"]] + rows, [0.1, 0.34, 0.2, 0.15, 0.09, 0.12], paper, lying: false, size: 3.8)
    }

    // MARK: Loads

    /// Said beside every sum.
    public static func remarks(_ p: Project, _ s: Sums) -> [String] {
        var all: [String] = []
        func names(_ ids: [Int]) -> String {
            let n = ids.map { id in p.circuit(id).map { p.number($0).isEmpty ? ($0.name.isEmpty ? "one without a name" : "“\($0.name)”") : p.number($0) } ?? "" }
            return n.prefix(12).joined(separator: ", ") + (n.count > 12 ? " and \(n.count - 12) more" : "")
        }
        if !s.withoutLoad.isEmpty { all.append("Not in the sums, because no load is typed: \(names(s.withoutLoad)).") }
        if !s.withoutPhase.isEmpty { all.append("Not in the sums, because the phase is not known: \(names(s.withoutPhase)).") }
        if !s.supplies.isEmpty { all.append("Not in the sums, because they feed the board: \(names(s.supplies)).") }
        if !s.dc.isEmpty { all.append("Not in the sums, because they are DC: \(names(s.dc)).") }
        all.append("Power factor \(Numbers.plain(p.supply.powerFactor)) where a circuit has none of its own. Diversity \(Numbers.percent(p.supply.diversity)) where a circuit has none of its own.")
        if s.lines.contains(where: \.isLargestAlone) { all.append("With diversity, a phase never counts less than its largest circuit alone.") }
        all.append("Currents are added as plain numbers, so the real ones are not higher. Neutral, harmonics and starting currents are not worked out.")
        return all
    }
    public static func sumRows(_ p: Project, _ s: Sums) -> [[String]] {
        [["Phase", "Connected", "Current", "With diversity", "Current"]]
            + s.lines.map { l in [p.supply.name(Lines.single[l.number]), Numbers.watts(l.connectedWatts), Numbers.amps(l.connectedAmps), Numbers.watts(l.watts), Numbers.amps(l.amps)] }
            + [["Together", Numbers.watts(s.connectedWatts), "", Numbers.watts(s.watts), ""]]
    }
    private static func loads(_ p: Project, _ paper: PaperSize) -> [Page] {
        let s = Sums(p), findings = Checks.run(p)
        var rows = [["", "Loads and checks"]]
        rows.append(["Supply", "\(p.supply.system.title), \(Numbers.plain(p.supply.lineToNeutral)) V to neutral" + (p.supply.system == .one ? "" : ", \(Numbers.plain(p.supply.lineToLine)) V between lines")])
        rows += remarks(p, s).map { ["Note", $0] }
        if let u = s.unevenness { rows.append(["Evenness", "The lowest phase has \(Numbers.percent(u)) less than the highest."]) }
        rows += findings.map { [$0.kind == .mistake ? "Mistake" : $0.kind == .look ? "Look" : "To know", $0.text] }
        if findings.isEmpty { rows.append(["Checks", p.devices.isEmpty && p.circuits.isEmpty ? "The board is empty. There is nothing to check." : "Nothing found by these checks."]) }
        return table("Loads", sumRows(p, s), [0.2, 0.2, 0.2, 0.2, 0.2], paper, lying: false, size: 3.6) + table("Loads and checks, in words", rows, [0.14, 0.86], paper, lying: false, size: 3.2)
    }

    // MARK: Labels

    /// 100 mm along and 50 mm down, to measure on the paper.
    static func ruler(_ c: CGContext, _ r: CGRect) {
        c.setStrokeColor(ink)
        let y = r.maxY - 1, x = r.maxX - 1
        for i in 0...100 { c.setLineWidth(i % 10 == 0 ? 0.2 : 0.1); c.move(to: CGPoint(x: r.minX + Double(i), y: y)); c.addLine(to: CGPoint(x: r.minX + Double(i), y: y - (i % 10 == 0 ? 4 : i % 5 == 0 ? 3 : 2))); c.strokePath() }
        c.setLineWidth(0.2); c.move(to: CGPoint(x: r.minX, y: y)); c.addLine(to: CGPoint(x: r.minX + 100, y: y)); c.strokePath()
        for i in 0...50 { c.setLineWidth(i % 10 == 0 ? 0.2 : 0.1); c.move(to: CGPoint(x: x, y: y - Double(i))); c.addLine(to: CGPoint(x: x - (i % 10 == 0 ? 4 : i % 5 == 0 ? 3 : 2), y: y - Double(i))); c.strokePath() }
        c.setLineWidth(0.2); c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x, y: y - 50)); c.strokePath()
        Letters.draw("Measure on the paper: exactly 100 mm along, and 50 mm down at the right. If not, print again at 100 %, without “fit to page”.", in: c, at: CGPoint(x: r.minX, y: y - 5.5), size: 2.6, colour: ink)
    }
    private static let rulerRoom = 12.0

    private static func strips(_ p: Project, _ paper: PaperSize) -> [Page] {
        let vertical = p.board.kind == .spaces, a = area(paper, lying: !vertical)
        // The ruler down needs its own edge on the right
        let wide = a.width - 8, high = a.height - rulerRoom
        let pieces = Labels.pieces(p, longest: vertical ? high - 5 : wide), width = vertical ? p.labels.spaceWidth : p.labels.height
        let title = "Device labels, true size" + (vertical ? "" : ", module \(Numbers.plain(p.labels.moduleWidth)) mm")
        guard !pieces.isEmpty else { return [Page(title: title, lying: true) { c, r in Letters.draw("There are no devices on the board yet.", in: c, at: CGPoint(x: r.minX, y: r.minY + 6), size: 3.4, colour: faint) }] }
        let fits = max(1, vertical ? Int((wide + 6) / (width + 6)) : Int(high / (width + 8)))
        return stride(from: 0, to: pieces.count, by: fits).map { from in
            Page(title: title, lying: !vertical) { c, r in
                for (i, piece) in pieces[from..<min(pieces.count, from + fits)].enumerated() {
                    let at = vertical ? CGPoint(x: r.minX + Double(i) * (width + 6), y: r.minY + 5) : CGPoint(x: r.minX, y: r.minY + 4 + Double(i) * (width + 8))
                    Letters.draw(piece.title, in: c, at: CGPoint(x: at.x, y: at.y - 1), size: 2.6, colour: faint)
                    Labels.draw(piece, at: at, width: width, vertical: vertical, in: c)
                }
                ruler(c, r)
            }
        }
    }
    private static func warnings(_ p: Project, _ paper: PaperSize) -> [Page] {
        let w = p.labels.warningWidth, h = p.labels.warningHeight, texts = p.labels.warnings, a = area(paper, lying: false)
        let across = max(1, Int((a.width - 6 + 4) / (w + 4))), down = max(1, Int((a.height - rulerRoom + 4) / (h + 4))), fits = across * down
        guard !texts.isEmpty else { return [Page(title: "Warning labels, true size", lying: false) { c, r in Letters.draw("No warning labels are chosen.", in: c, at: CGPoint(x: r.minX, y: r.minY + 6), size: 3.4, colour: faint) }] }
        return stride(from: 0, to: texts.count, by: fits).map { from in
            Page(title: "Warning labels, true size", lying: false) { c, r in
                for (i, t) in texts[from..<min(texts.count, from + fits)].enumerated() { warning(t, c, CGRect(x: r.minX + Double(i % across) * (w + 4), y: r.minY + Double(i / across) * (h + 4), width: w, height: h)) }
                ruler(c, r)
            }
        }
    }
    static func warning(_ text: String, _ c: CGContext, _ r: CGRect) {
        let yellow = CGColor(srgbRed: 1, green: 0.84, blue: 0.1, alpha: 1)
        c.setFillColor(yellow); c.setStrokeColor(ink); c.setLineWidth(0.8)
        c.addPath(CGPath(roundedRect: r.insetBy(dx: 0.4, dy: 0.4), cornerWidth: 3, cornerHeight: 3, transform: nil)); c.drawPath(using: .fillStroke)
        let s = min(r.height - 8, r.width * 0.28), x = r.minX + 4, y = r.midY - s * 0.45, h = s * 0.88
        c.setLineJoin(.round); c.setLineWidth(s * 0.06)
        c.addLines(between: [CGPoint(x: x + s / 2, y: y), CGPoint(x: x + s, y: y + h), CGPoint(x: x, y: y + h)]); c.closePath(); c.strokePath()
        c.setFillColor(ink)
        // A flash
        func q(_ a: Double, _ b: Double) -> CGPoint { CGPoint(x: x + a * s, y: y + b * h) }
        c.addLines(between: [q(0.56, 0.3), q(0.4, 0.64), q(0.5, 0.62), q(0.44, 0.9), q(0.62, 0.54), q(0.52, 0.56)]); c.closePath(); c.fillPath()
        Letters.draw(text, in: c, box: CGRect(x: x + s + 4, y: r.minY + 3, width: r.width - s - 12, height: r.height - 6), largest: 8, smallest: 1.6, side: .left, bold: true, colour: ink)
    }
}
