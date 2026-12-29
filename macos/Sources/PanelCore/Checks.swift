import Foundation

public struct Finding: Equatable, Sendable {
    public enum Kind: Int, Comparable, Sendable { case mistake, look, know; public static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue } }
    public enum Rule: String, CaseIterable, Sendable {
        case overload, noBreaker, notPlaced, doubleNumber, cableTooSmall, tooFewPoles, polesOnOneLine, rcdOverload, mainOverload, rcdLines, mainLines
        case noCable, noLoad, noPhase, noRating, noNumber, noName, noVoltage, noRCD, noLeakage, uneven, oddVoltages, noMain, full, longText, doubleName, noWarning
        case morePoles, cableNotCompared, notSummed, severalMains, spareBreaker, idleRCD
    }
    /// What to show when it is clicked.
    public enum Target: Equatable, Sendable { case circuit(Int), device(Int), board, loads, labels }
    public let rule: Rule, kind: Kind, text: String, target: Target
}

public enum Checks {
    /// Shown with every result.
    public static let caution = "Novrin Panel plans and labels only. Its checks do not prove that a board is safe or meets local rules. A qualified electrician must check the plan and do the work."

    /// Mistakes first. What cannot be checked is a finding of its own.
    public static func run(_ p: Project) -> [Finding] {
        var all: [Finding] = []
        func add(_ r: Finding.Rule, _ k: Finding.Kind, _ t: Finding.Target, _ text: String) { all.append(Finding(rule: r, kind: k, text: text, target: t)) }
        /// Greater, and not only by the error of the last digit
        func over(_ a: Double, _ b: Double) -> Bool { a > b * (1 + 1e-9) }
        let american = p.board.kind == .spaces, byID = Dictionary(uniqueKeysWithValues: p.devices.map { ($0.id, $0) })
        let limits = Dictionary(p.cables.map { ($0.size, $0.allowed) }, uniquingKeysWith: { a, _ in a })
        let fed = Set(p.circuits.compactMap(\.breaker))

        // Circuits
        var numbers: [String: Circuit] = [:]
        var notCompared: [String: [Circuit]] = [:]
        for c in p.sortedCircuits {
            let t = p.title(c), here = Finding.Target.circuit(c.id), d = c.breaker.flatMap { byID[$0] }, l = p.load(c), lines = p.lines(c)
            let isPlaced = d?.place != nil
            if american ? false : p.number(c).isEmpty { add(.noNumber, .look, here, "\(t) has no number.") }
            if !american, !p.number(c).isEmpty {
                let key = p.number(c).lowercased()
                if let other = numbers[key] { add(.doubleNumber, .mistake, here, "Number \(p.number(c)) is used twice: \(quoted(other)) and \(quoted(c)).") } else { numbers[key] = c }
            }
            if c.name.trimmingCharacters(in: .whitespaces).isEmpty { add(.noName, .look, here, "\(t) has no name, so its label says nothing.") }
            if d == nil { add(.noBreaker, .mistake, here, "\(t) has no breaker. Nothing protects its cable.") }
            switch l.gap {
            case .noLoad?: add(.noLoad, .look, here, "\(t) has no load, so it is not in the sums and cannot be compared with its breaker.")
            case .noVoltage?: add(.noVoltage, .look, here, "\(t) is DC and has no voltage, so its current is not known.")
            case .noPhase?, nil: break
            }
            if c.role != .dc, lines.isEmpty {
                if let d, isPlaced, american, d.poles > p.supply.system.lines.count {
                    add(.polesOnOneLine, .mistake, here, "\(t) has a breaker with \(d.poles) poles, but the supply has only \(["one line", "two lines", "three lines"][p.supply.system.lines.count - 1]). Its current is not worked out.")
                } else if !(american && d != nil && !isPlaced) { add(.noPhase, .look, here, "\(t) has no phase, so it is not in the sums and its current is not known.") }
            }
            if let d {
                if let rating = d.rating {
                    if let amps = l.amps, over(amps, rating) { add(.overload, .mistake, here, "\(t) takes \(Numbers.amps(amps)), more than its breaker of \(Numbers.plain(rating)) A.") }
                    if let allowed = c.allowed ?? c.cable.flatMap({ limits[$0] }) {
                        if over(rating, allowed) { add(.cableTooSmall, .mistake, here, "\(t): the breaker of \(Numbers.plain(rating)) A is more than the \(Numbers.plain(allowed)) A you allow for its cable\(c.cable.map { " of " + CableSize.shown($0) } ?? "").") }
                    } else if let cable = c.cable { notCompared[cable, default: []].append(c) }
                } else { add(.noRating, .look, .device(d.id), "\(t): the breaker \(d.name.isEmpty ? "" : d.name + " ")has no rating, so nothing can be compared with it.") }
                if !american, c.role != .dc, lines.count > d.poles { add(.tooFewPoles, .mistake, here, "\(t) has \(lines.count) phases, but its breaker has only \(d.poles == 1 ? "1 pole" : "\(d.poles) poles").") }
                if !american, c.role != .dc, d.poles >= 3, !lines.isEmpty, lines.count < 3 { add(.morePoles, .look, here, "\(t) has a breaker with \(d.poles) poles, but only \(lines.count == 1 ? "1 phase" : "2 phases"). If it uses three phases, the sums are wrong.") }
            }
            if c.cable == nil { add(.noCable, .look, here, "\(t) has no cable size.") }
            if c.role == .load, c.rcd == nil, d?.kind != .rcbo { add(.noRCD, .look, here, "\(t) has no RCD and no RCBO. Many rules ask for one on most circuits.") }
        }
        for (size, cs) in notCompared.sorted(by: { $0.key.compare($1.key, options: .numeric) == .orderedAscending }) {
            add(.cableNotCompared, .know, .circuit(cs[0].id), "Cable \(CableSize.shown(size)) was not compared with \(cs.count == 1 ? "the breaker of \(lowered(p.title(cs[0])))" : "the breakers of \(cs.count) circuits"), because you typed no allowed current for it.")
        }

        /// Supplies and DC circuits are in no sum, so nothing is known about them
        func notSummed(_ s: Sums, _ here: Finding.Target, _ t: String) {
            let n = s.supplies.count + s.dc.count
            if n > 0 { add(.notSummed, .know, here, "\(n == 1 ? "1 supply or DC circuit" : "\(n) supply or DC circuits") \(n == 1 ? "was" : "were") left out when the loads were compared with \(t).") }
        }

        // Devices
        var names: [String: Device] = [:]
        for d in p.devices {
            let t = p.title(d), here = Finding.Target.device(d.id)
            if d.place == nil {
                add(.notPlaced, .mistake, here, "\(t) is not on the board." + (p.firstFree(d) == nil ? " There is no free space of \(p.roomText(p.size(d))) in one piece." : " Drag it to a free space."))
            }
            let key = d.name.trimmingCharacters(in: .whitespaces).lowercased()
            if !key.isEmpty { if names[key] != nil { add(.doubleName, .look, here, "Two devices have the name \(d.name).") } else { names[key] = d } }
            if d.kind == .breaker || d.kind == .rcbo, !fed.contains(d.id) { add(.spareBreaker, .know, here, "\(t) has no circuit.") }
            if d.kind.hasLeakage, d.leakage == nil { add(.noLeakage, .look, here, "\(t) has no leakage current. Type the mA that stand on it.") }
            if d.kind == .rcd {
                let behind = p.circuits(behindRCD: d.id), sums = Sums(p, behind)
                if behind.isEmpty { add(.idleRCD, .know, here, "\(t) protects no circuit.") }
                if let r = d.rating {
                    if over(sums.highest, r) { add(.rcdOverload, .mistake, here, "The circuits behind \(t) take \(Numbers.amps(sums.highest)), more than its \(Numbers.plain(r)) A.") }
                    notSummed(sums, here, t)
                } else { add(.noRating, .look, here, "\(t) has no rating, so the loads behind it cannot be compared with it.") }
                if d.poles <= 2 {
                    let sets = Set(behind.map(p.lines).filter { !$0.isEmpty })
                    // One line with its neutral, or exactly the same two lines
                    if sets.count > 1 || sets.contains(where: { $0.count > d.poles }) { add(.rcdLines, .mistake, here, "\(t) has \(d.poles == 1 ? "1 pole" : "2 poles"), but the circuits behind it are on \(p.supply.name(sets.reduce(into: Lines()) { $0.formUnion($1) })).") }
                } else if let most = behind.map({ p.lines($0).count }).max(), most > d.poles { add(.rcdLines, .mistake, here, "\(t) has fewer poles than a circuit behind it has phases.") }
            }
        }

        // The board
        let sums = Sums(p), mains = p.devices.filter { $0.kind == .main }
        if !p.devices.isEmpty || !p.circuits.isEmpty {
            if mains.isEmpty { add(.noMain, .look, .board, "The board has no main switch.") }
            else if mains.count == 1 {
                let used = p.circuits.filter { $0.role != .dc }.reduce(into: Lines()) { $0.formUnion(p.lines($1)) }
                if used.count > mains[0].poles { add(.mainLines, .mistake, .device(mains[0].id), "\(p.title(mains[0])) has \(mains[0].poles == 1 ? "1 pole" : "\(mains[0].poles) poles"), but the circuits are on \(p.supply.name(used)). It cannot switch all of them off.") }
                if let r = mains[0].rating { if over(sums.highest, r) { add(.mainOverload, .mistake, .device(mains[0].id), "All loads together take \(Numbers.amps(sums.highest)) in one phase, more than the \(Numbers.plain(r)) A of \(p.title(mains[0])).") }; notSummed(sums, .device(mains[0].id), p.title(mains[0])) }
                else { add(.noRating, .look, .device(mains[0].id), "\(p.title(mains[0])) has no rating, so the loads cannot be compared with it.") }
            } else { add(.severalMains, .know, .board, "There are \(mains.count) main switches. The app cannot tell which loads are behind which, so none was compared with the loads.") }
            if p.room.free == 0 { add(.full, .look, .board, "The board has no free space left.") }
        }
        if let u = sums.unevenness, over(u, p.supply.unevenLimit) {
            add(.uneven, .look, .loads, "The phases are loaded unevenly: the lowest has \(Numbers.percent(u)) less than the highest. Your limit is \(Numbers.percent(p.supply.unevenLimit)).")
        }
        if p.supply.system != .one {
            let should = p.supply.lineToNeutral * (p.supply.system == .two ? 2 : 3.0.squareRoot())
            if abs(p.supply.lineToLine - should) > 0.05 * should { add(.oddVoltages, .look, .board, "The two voltages do not fit together: with \(Numbers.plain(p.supply.lineToNeutral)) V to neutral, \(Numbers.plain(should.rounded())) V between lines would be usual.") }
        }
        let sources = p.circuits.filter { $0.role == .supply }.count
        if sources > 0 || mains.count > 1, !p.labels.warnings.contains(where: isAboutSeveral) {
            add(.noWarning, .look, .labels, "The board seems to have more than one supply, but no warning label says so.")
        }
        func short(_ s: String) -> String { s.count > 60 ? s.prefix(60) + "…" : s }
        for (id, name) in Labels.tooLong(p) { add(.longText, .look, .device(id), "“\(short(name))” does not fit on its label and is cut there.") }
        for (id, number) in Labels.tooSmall(p) { add(.longText, .look, .device(id), "The number \(short(number)) is so long that its label can hardly be read.") }
        for w in p.labels.warnings where Labels.isCut(warning: w, p.labels) { add(.longText, .look, .labels, "The warning “\(short(w))” does not fit on its label and is cut there.") }
        return all.enumerated().sorted { ($0.element.kind, $0.offset) < ($1.element.kind, $1.offset) }.map(\.element)
    }
    /// “Electricity supply” alone does not say that there are several.
    private static func isAboutSeveral(_ text: String) -> Bool {
        let w = text.lowercased()
        return (w.contains("suppl") || w.contains("source")) && ["more than one", "two ", "second", "several", "both", "other suppl", "other source", "dual", "multiple", "solar", "battery", "inverter", "generator"].contains(where: w.contains)
    }
    /// What stands above the list. It never sounds like “all right” while something was not compared.
    public static func summary(_ all: [Finding]) -> String {
        func n(_ k: Finding.Kind) -> Int { all.filter { $0.kind == k }.count }
        let m = n(.mistake), l = n(.look), k = n(.know)
        if m + l + k == 0 { return "Nothing found by these checks" }
        return [m > 0 ? "\(m) mistake\(m == 1 ? "" : "s")" : "", l > 0 ? "\(l) to look at" : "", k > 0 ? "\(k) to know" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
    private static func quoted(_ c: Circuit) -> String { c.name.isEmpty ? "one without a name" : "“\(c.name)”" }
    private static func lowered(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }
}
