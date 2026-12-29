import Foundation

/// An offer to spread the circuits more evenly. Nothing changes until the user takes it.
public struct Balance: Equatable, Sendable {
    /// The project it was made for, and as it would be.
    public let base: Project, result: Project
    public struct Change: Equatable, Identifiable, Sendable { public let id: Int; public let title, from, to: String }
    public let changes: [Change]
    public let before: Double, after: Double
    /// Currents of the lines
    public let ampsBefore: [Double], ampsAfter: [Double]

    /// Nil when no change makes it noticeably more even.
    public init?(_ p: Project) {
        let sums = Sums(p)
        guard let uneven = sums.unevenness, uneven > 0 else { return nil }
        var q = p, fixed = Set<Int>()
        while true {
            q = p
            if p.board.kind == .rail { Self.spreadLines(&q, sums, fixed) } else { Self.swapSpaces(&q, sums, fixed) }
            // An RCD must not get more than its rating by this; then the circuits behind it stay where they are
            let worse = p.devices.filter { d in
                guard d.kind == .rcd, let r = d.rating, !fixed.contains(d.id) else { return false }
                let now = Sums(q, q.circuits(behindRCD: d.id)).highest
                return now > r * (1 + 1e-9) && now > Sums(p, p.circuits(behindRCD: d.id)).highest * (1 + 1e-9)
            }
            if worse.isEmpty { break }
            fixed.formUnion(worse.map(\.id))
        }
        let new = Sums(q)
        // Each step brings two lines nearer to each other, so the highest is never higher and the lowest never lower
        guard let after = new.unevenness, q != p, after <= uneven + 1e-9, q.problem == nil else { return nil }
        base = p
        result = q
        before = uneven
        self.after = after
        ampsBefore = sums.lines.map(\.plainAmps)
        ampsAfter = new.lines.map(\.plainAmps)
        changes = p.sortedCircuits.compactMap { c in
            guard let d = q.circuit(c.id) else { return nil }
            let l0 = p.supply.name(p.lines(c)), l1 = q.supply.name(q.lines(d)), n0 = p.number(c), n1 = q.number(d)
            guard l0 != l1 || n0 != n1 else { return nil }
            return p.board.kind == .rail ? Change(id: c.id, title: p.title(c), from: l0, to: l1)
                : Change(id: c.id, title: c.name.isEmpty ? p.title(c) : "“\(c.name)”", from: "space \(n0) (\(l0))", to: "space \(n1) (\(l1))")
        }
    }

    /// Something with a current on one line that can go to another.
    private struct Unit { let amps: Double; var line: Int; let circuits: [Int]; var space = 0 }
    /// Less than this share of all is not worth a change.
    private static let worth = 0.001

    private static func amps(_ p: Project, _ c: Circuit) -> Double { c.role == .load ? (p.load(c).amps ?? 0) * (c.diversity ?? p.supply.diversity) : 0 }

    private static func spreadLines(_ p: inout Project, _ sums: Sums, _ fixed: Set<Int>) {
        let twoPole = Set(p.devices.filter { $0.kind == .rcd && $0.poles <= 2 }.map(\.id))
        var units: [Unit] = [], groups: [Int: [Circuit]] = [:]
        for c in p.circuits where !(c.rcd.map(fixed.contains) ?? false) {
            if let r = c.rcd, twoPole.contains(r) { groups[r, default: []].append(c); continue }
            guard c.role == .load, c.lines.count == 1, amps(p, c) > 0 else { continue }
            units.append(Unit(amps: amps(p, c), line: c.lines.numbers[0], circuits: [c.id]))
        }
        for (_, g) in groups.sorted(by: { $0.key < $1.key }) {
            // They share one line, so they move together or not at all
            guard let line = g.first?.lines, line.count == 1, g.allSatisfy({ $0.role == .load && $0.lines == line }) else { continue }
            let sum = g.reduce(0) { $0 + amps(p, $1) }
            if sum > 0 { units.append(Unit(amps: sum, line: line.numbers[0], circuits: g.map(\.id))) }
        }
        var now = sums.lines.map(\.plainAmps)
        let least = now.reduce(0, +) * now.reduce(0, +) * worth, start = units.map(\.line)
        for _ in 0..<400 {
            var best = (gain: least, a: -1, to: -1, b: -1)
            for a in units.indices {
                let x = units[a].amps, from = units[a].line
                for to in now.indices where to != from {
                    // Σ I² falls by this much
                    let gain = 2 * x * (now[from] - now[to] - x)
                    if gain > best.gain { best = (gain, a, to, -1) }
                }
                for b in units.indices where b > a && units[b].line != from {
                    let move = x - units[b].amps, gain = 2 * move * (now[from] - now[units[b].line] - move)
                    if gain > best.gain { best = (gain, a, units[b].line, b) }
                }
            }
            guard best.a >= 0 else { break }
            let from = units[best.a].line
            now[from] -= units[best.a].amps; now[best.to] += units[best.a].amps; units[best.a].line = best.to
            if best.b >= 0 { now[best.to] -= units[best.b].amps; now[from] += units[best.b].amps; units[best.b].line = from }
        }
        for (u, old) in zip(units, start) where u.line != old {
            for i in p.circuits.indices where u.circuits.contains(p.circuits[i].id) { p.circuits[i].lines = Lines.single[u.line] }
        }
    }

    private static func swapSpaces(_ p: inout Project, _ sums: Sums, _ fixed: Set<Int>) {
        let twoPole = Set(p.devices.filter { $0.kind == .rcd && $0.poles <= 2 }.map(\.id))
        var units: [Unit] = []
        for c in p.circuits where c.role == .load && !(c.rcd.map { twoPole.contains($0) || fixed.contains($0) } ?? false) {
            guard let d = p.device(c.breaker), p.size(d) == 1, case .space(let s)? = d.place, amps(p, c) > 0 else { continue }
            units.append(Unit(amps: amps(p, c), line: p.line(ofSpace: s).numbers[0], circuits: [d.id], space: s))
        }
        let used = Set(p.devices.flatMap(p.spaces))
        var free = (1...p.board.spaces).filter { !used.contains($0) }, now = sums.lines.map(\.plainAmps)
        let least = now.reduce(0, +) * now.reduce(0, +) * worth
        func line(_ s: Int) -> Int { p.line(ofSpace: s).numbers[0] }
        for _ in 0..<400 {
            var best = (gain: least, a: -1, free: -1, b: -1)
            for a in units.indices {
                let x = units[a].amps, from = units[a].line
                for (f, s) in free.enumerated() where line(s) != from {
                    let gain = 2 * x * (now[from] - now[line(s)] - x)
                    if gain > best.gain { best = (gain, a, f, -1) }
                }
                for b in units.indices where b > a && units[b].line != from {
                    let move = x - units[b].amps, gain = 2 * move * (now[from] - now[units[b].line] - move)
                    if gain > best.gain { best = (gain, a, -1, b) }
                }
            }
            guard best.a >= 0 else { break }
            let old = units[best.a]
            if best.b >= 0 {
                let other = units[best.b]
                now[old.line] += other.amps - old.amps; now[other.line] += old.amps - other.amps
                (units[best.a].space, units[best.a].line, units[best.b].space, units[best.b].line) = (other.space, other.line, old.space, old.line)
            } else {
                let s = free[best.free]
                now[old.line] -= old.amps; now[line(s)] += old.amps
                free[best.free] = old.space
                units[best.a].space = s; units[best.a].line = line(s)
            }
        }
        for u in units { p.devices[p.devices.firstIndex { $0.id == u.circuits[0] }!].place = .space(u.space) }
    }
}
