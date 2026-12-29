import Foundation

/// The smallest place on a board: half a module on a rail, or one space.
struct Cell: Hashable { let row, at: Int }

extension Project {
    /// How much room it takes: half modules on a rail, spaces in an American board.
    public func size(_ d: Device) -> Int {
        board.kind == .rail ? d.width : d.kind.isAsWideAsItsPoles ? d.poles : d.kind == .own ? max(d.poles, (d.width + 1) / 2) : (d.width + 1) / 2
    }
    /// The cells it takes there; nil when it does not fit inside the board.
    func cells(_ d: Device, at place: Place) -> [Cell]? {
        switch (board.kind, place) {
        case (.rail, .rail(let row, let at)):
            guard (0..<board.rows).contains(row), at >= 0, at <= board.modules * 2 - d.width else { return nil }
            return (at..<at + d.width).map { Cell(row: row, at: $0) }
        case (.spaces, .space(let first)):
            let n = size(d)
            guard first >= 1, first <= board.spaces, first + (n - 1) * 2 <= board.spaces else { return nil }
            return (0..<n).map { Cell(row: -1, at: first + $0 * 2) }
        case (.spaces, .main): return board.hasMain && d.kind == .main ? [Cell(row: -2, at: 0)] : nil
        default: return nil
        }
    }
    private func taken(ignoring id: Int?) -> Set<Cell> {
        var all = Set<Cell>()
        for d in devices where d.id != id { if let p = d.place, let c = cells(d, at: p) { all.formUnion(c) } }
        return all
    }
    public func fits(_ d: Device, at place: Place) -> Bool {
        guard let c = cells(d, at: place) else { return false }
        return taken(ignoring: d.id).isDisjoint(with: c)
    }

    /// Stretches of a row with nothing on them, in half modules.
    public func gaps(row: Int, ignoring id: Int? = nil) -> [Range<Int>] {
        var at = 0, all: [Range<Int>] = []
        for d in inRow(row) where d.id != id {
            guard case .rail(_, let start)? = d.place else { continue }
            if start > at { all.append(at..<start) }
            at = max(at, start + d.width)
        }
        if at < board.modules * 2 { all.append(at..<board.modules * 2) }
        return all
    }
    /// From left to right.
    public func inRow(_ row: Int) -> [Device] {
        devices.compactMap { d in if case .rail(row, let at)? = d.place { (at, d) } else { nil } }.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// The free place in this row nearest to `at`: a whole module, or the edge of a neighbour.
    public func nearest(_ d: Device, row: Int, at: Double) -> Place? {
        guard board.kind == .rail, (0..<board.rows).contains(row), at.isFinite else { return nil }
        var best: (Double, Int)?
        for g in gaps(row: row, ignoring: d.id) where g.count >= d.width {
            let first = g.lowerBound, last = g.upperBound - d.width
            let x = min(max(at, Double(first)), Double(last)), whole = Int((x / 2).rounded()) * 2
            for c in [whole, whole - 2, whole + 2, first, last] where c >= first && c <= last {
                let far = abs(Double(c) - at)
                if best == nil || far < best!.0 - 1e-9 { best = (far, c) }
            }
        }
        return best.map { .rail(row: row, at: $0.1) }
    }
    /// The free space nearest to this one, on the same side first.
    public func nearest(_ d: Device, space: Int) -> Place? {
        guard board.kind == .spaces else { return nil }
        let used = taken(ignoring: d.id)
        func far(_ s: Int) -> Int { abs((s - 1) / 2 - (space - 1) / 2) + (s % 2 == space % 2 ? 0 : 1000) }
        return (1...board.spaces).filter { s in cells(d, at: .space(s)).map(used.isDisjoint) ?? false }.min { (far($0), $0) < (far($1), $1) }.map { .space($0) }
    }
    /// The first free place, from the upper left.
    public func firstFree(_ d: Device) -> Place? {
        switch board.kind {
        case .rail:
            for row in 0..<board.rows { if let g = gaps(row: row, ignoring: d.id).first(where: { $0.count >= d.width }) { return .rail(row: row, at: g.lowerBound) } }
            return nil
        case .spaces:
            if fits(d, at: .main) { return .main }
            let used = taken(ignoring: d.id)
            return (1...board.spaces).first { s in cells(d, at: .space(s)).map(used.isDisjoint) ?? false }.map { .space($0) }
        }
    }

    /// Half modules or spaces with nothing on them, and all there are.
    public var room: (free: Int, all: Int) {
        let all = board.kind == .rail ? board.rows * board.modules * 2 : board.spaces
        return (all - taken(ignoring: nil).filter { $0.row != -2 }.count, all)
    }
    /// `5.5 modules` or `3 spaces`
    public func roomText(_ n: Int) -> String {
        if board.kind == .spaces { return n == 1 ? "1 space" : "\(n) spaces" }
        return n == 2 ? "1 module" : Numbers.plain(Double(n) / 2) + " modules"
    }

    // MARK: Number and phase

    /// The spaces of a device in an American board, or [].
    public func spaces(_ d: Device) -> [Int] {
        guard board.kind == .spaces, case .space(let s)? = d.place else { return [] }
        return (0..<size(d)).map { s + $0 * 2 }
    }
    /// What is printed as the circuit's number.
    public func number(_ c: Circuit) -> String {
        guard board.kind == .spaces else { return c.number.trimmingCharacters(in: .whitespaces) }
        return device(c.breaker).map { spaces($0).map(String.init).joined(separator: ",") } ?? ""
    }
    /// The line of a space: rows take them in turn.
    public func line(ofSpace s: Int) -> Lines { Lines.single[(s - 1) / 2 % supply.system.lines.count] }
    /// The live conductors of a circuit; empty when they are not known.
    public func lines(_ c: Circuit) -> Lines {
        if c.role == .dc { return [] }
        guard board.kind == .spaces else { return supply.system == .one ? .l1 : c.lines }
        guard let d = device(c.breaker) else { return supply.system == .one ? .l1 : [] }
        let used = spaces(d).prefix(d.poles).map(line(ofSpace:))
        if used.isEmpty { return supply.system == .one && d.poles == 1 ? .l1 : [] }
        let all = used.reduce(into: Lines()) { $0.formUnion($1) }
        // Two poles on one line make no circuit
        return used.count == d.poles && all.count == used.count ? all : []
    }
    /// `Circuit 4, Kitchen`
    public func title(_ c: Circuit) -> String {
        let n = number(c)
        return switch (n.isEmpty, c.name.isEmpty) { case (false, false): "Circuit \(n), \(c.name)"; case (false, true): "Circuit \(n)"; case (true, false): "Circuit “\(c.name)”"; case (true, true): "A circuit without number and name" }
    }
    /// `F1` or `Breaker, 1 pole, B16`
    public func title(_ d: Device) -> String { d.name.isEmpty ? d.summary : d.name }
    /// The circuits an RCD protects.
    public func circuits(behindRCD id: Int) -> [Circuit] { circuits.filter { $0.rcd == id } }

    /// In the order of their numbers, 2 before 10; those without one at the end.
    public var sortedCircuits: [Circuit] {
        circuits.map { (number($0), $0) }.enumerated().sorted { a, b in
            if a.element.0.isEmpty != b.element.0.isEmpty { return b.element.0.isEmpty }
            let o = a.element.0.compare(b.element.0, options: [.numeric, .caseInsensitive])
            return o == .orderedSame ? a.offset < b.offset : o == .orderedAscending
        }.map(\.element.1)
    }
}
