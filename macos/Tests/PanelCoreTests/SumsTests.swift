import Foundation
import Testing
@testable import PanelCore

/// A circuit with a placed breaker.
@discardableResult func put(_ p: inout Project, _ name: String, _ load: Load?, on lines: Lines = .l1, poles: Int = 1, rating: Double? = 16, pf: Double? = 1, space: Int? = nil) -> Int {
    var d = p.newDevice(.breaker, poles: poles)
    d.rating = rating
    p.add(d, at: space.map { .space($0) })
    let i = p.circuits.count - 1
    p.circuits[i].name = name; p.circuits[i].load = load; p.circuits[i].lines = lines; p.circuits[i].powerFactor = pf
    return p.circuits[i].id
}
func near(_ a: Double?, _ b: Double, _ by: Double = 0.001) -> Bool { a.map { abs($0 - b) < by } ?? false }
func rules(_ p: Project) -> [Finding.Rule] { Checks.run(p).map(\.rule) }

struct SumsTests {
    /// Example 1 of docs/design.md
    @Test func onePhaseByHand() {
        var p = Project()
        p.supply.system = .one
        put(&p, "a", Load(2300)); put(&p, "b", Load(1840), pf: nil)
        var s = Sums(p)
        #expect(near(s.lines[0].connectedAmps, 20) && near(s.connectedWatts, 4140) && s.unevenness == nil && s.lines.count == 1)
        p.supply.diversity = 0.6; s = Sums(p)
        #expect(near(s.lines[0].amps, 12) && near(s.watts, 2484) && near(s.lines[0].connectedAmps, 20))
        p.supply.diversity = 0.4; s = Sums(p)
        #expect(near(s.lines[0].plainAmps, 8) && near(s.lines[0].amps, 10) && s.lines[0].isLargestAlone)
        #expect(near(s.watts, 2300))
        p.circuits[0].diversity = 1; s = Sums(p)
        #expect(near(s.lines[0].amps, 14), "10 A at 1 and 10 A at 0.4")
    }
    /// Example 2
    @Test func threePhasesByHand() {
        var p = Project()
        put(&p, "machine", Load(11000), on: [.l1, .l2, .l3], poles: 3); put(&p, "a", Load(2300)); put(&p, "b", Load(1150), on: .l2)
        let s = Sums(p)
        #expect(near(s.lines[0].amps, 25.877) && near(s.lines[1].amps, 20.877) && near(s.lines[2].amps, 15.877))
        #expect(near(s.unevenness, 0.38644, 0.0001) && near(s.connectedWatts, 14450) && near(s.lines[2].connectedWatts, 3666.667))
    }
    /// Example 3
    @Test func americanByHand() {
        var p = Template.american.project
        put(&p, "dryer", Load(4800), poles: 2, space: 1); put(&p, "light", Load(1200), space: 2)
        #expect(p.number(p.circuits[0]) == "1,3" && p.lines(p.circuits[0]) == [.l1, .l2] && p.number(p.circuits[1]) == "2" && p.lines(p.circuits[1]) == .l1)
        let s = Sums(p)
        #expect(near(s.lines[0].amps, 30) && near(s.lines[1].amps, 20) && near(s.watts, 6000))
    }
    @Test func unitsAndPowerFactor() {
        var p = Project()
        put(&p, "VA", Load(2300, .VA), pf: 0.5); put(&p, "A", Load(10, .A), pf: 0.5); put(&p, "W", Load(1150), pf: 0.5); put(&p, "3A", Load(10, .A), on: [.l1, .l2, .l3], poles: 3, pf: 0.8); put(&p, "2", Load(4000), on: [.l1, .l3], poles: 2)
        let l = p.circuits.map(p.load)
        #expect(l[0..<4].allSatisfy { near($0.amps, 10) } && near(l[4].amps, 10))
        #expect(near(l[0].watts, 1150) && near(l[1].watts, 1150) && near(l[3].watts, 5542.563))
        #expect(near(Sums(p).lines[1].amps, 10) && near(Sums(p).lines[2].amps, 20) && near(Sums(p).lines[0].amps, 50))
    }
    @Test func nothingIsLeftOutInSilence() {
        var p = Project()
        let a = put(&p, "none", nil), b = put(&p, "phase", Load(1000), on: []), c = put(&p, "inverter", Load(9000)), d = put(&p, "battery", Load(960)), e = put(&p, "zero", Load(0))
        p.circuits[2].role = .supply; p.circuits[3].role = .dc
        let s = Sums(p)
        #expect(s.withoutLoad == [a] && s.withoutPhase == [b] && s.supplies == [c] && s.dc == [d] && s.counted == [e] && s.watts == 0 && s.unevenness == nil)
        #expect(Paper.remarks(p, s).count >= 6)
        #expect(p.load(p.circuits[3]).amps == nil)
        p.circuits[3].voltage = 48
        #expect(near(p.load(p.circuits[3]).amps, 20))
    }
    @Test func aBreakerInTheTrayOfAnAmericanBoardHasNoPhase() {
        var p = Template.american.project
        put(&p, "x", Load(100))
        p.devices[0].place = nil
        p.supply.system = .one
        #expect(Sums(p).withoutPhase.count == 1)
        p.supply.system = .two
        #expect(Sums(p).withoutPhase.count == 1 && p.number(p.circuits[0]).isEmpty && rules(p).contains(.notPlaced))
    }

    @Test func anOwnDeviceTakesASpaceForEachPole() {
        var p = Template.american.project
        p.supply.system = .three; p.supply.lineToNeutral = 120; p.supply.lineToLine = 208; p.supply.powerFactor = 1
        let d = p.newDevice(.own, poles: 3, width: 4)
        p.add(d)
        var c = Circuit(id: p.nextID); c.breaker = d.id; c.load = Load(10_000); p.circuits.append(c)
        // 10000 / (√3 · 208) = 27.757
        #expect(p.problem == nil && p.spaces(p.devices[0]).count == 3 && Sums(p).lines.allSatisfy { near($0.connectedAmps, 27.757, 0.001) })
    }

    // MARK: Spreading

    @Test func spreadingOverloadsNoRCD() {
        for american in [false, true] {
            var p = american ? Template.american.project : Project()
            p.supply.system = .three; p.supply.diversity = 1
            var r = p.newDevice(.rcd, poles: 4); r.rating = 25; p.add(r, at: american ? .space(p.board.spaces - 7) : nil)
            for (n, amps, line) in [("c1", 20.0, 0), ("c2", 20, 1), ("c3", 25, 1), ("c4", 40, 2)] {
                put(&p, n, Load(amps, .A), on: Lines.single[line], space: american ? 1 + line * 2 + (n == "c3" ? 1 : 0) : nil)
                if n < "c3" { p.circuits[p.circuits.count - 1].rcd = r.id }
            }
            #expect(p.problem == nil && !rules(p).contains(.rcdOverload))
            if let b = Balance(p) { #expect(!rules(b.result).contains(.rcdOverload), "\(american)") }
        }
    }

    @Test func spreadsCircuits() throws {
        var p = Project()
        for i in 0..<6 { put(&p, "c\(i)", Load(2300)) }
        let b = try #require(Balance(p))
        #expect(near(b.before, 1) && near(b.after, 0) && b.changes.count == 4 && b.ampsAfter.allSatisfy { near($0, 20) } && b.base == p)
        #expect(Balance(b.result) == nil, "nothing left to do")
        #expect(b.result.devices == p.devices && near(b.ampsBefore.reduce(0, +), b.ampsAfter.reduce(0, +)))
    }
    @Test func circuitsBehindATwoPoleRCDStayTogether() throws {
        var p = Project()
        var r = p.newDevice(.rcd, poles: 2); r.rating = 40; p.add(r)
        for i in 0..<4 { let id = put(&p, "c\(i)", i == 3 ? nil : Load(1000)); p.circuits[p.circuits.firstIndex { $0.id == id }!].rcd = r.id }
        put(&p, "other", Load(3000)); put(&p, "supply", Load(3000)); p.circuits[5].role = .supply
        let b = try #require(Balance(p)), behind = b.result.circuits(behindRCD: r.id)
        #expect(Set(behind.map(\.lines)).count == 1 && b.result.circuits[5].lines == .l1)
        #expect(!rules(b.result).contains(.rcdLines))
    }
    @Test func swapsAmericanBreakers() throws {
        var p = Template.american.project
        for (i, s) in [1, 2, 5, 6].enumerated() { put(&p, "c\(i)", Load(1200), space: s) }
        let b = try #require(Balance(p))
        #expect(near(b.before, 1) && near(b.after, 0) && b.changes.count == 2 && b.result.problem == nil)
        #expect(b.changes.allSatisfy { $0.from.contains("L1") && $0.to.contains("L2") })
    }
    /// Never worse, never another sum, never against the rules.
    @Test func spreadingIsNeverWorse() {
        var g = Seeded(7)
        for round in 0..<60 {
            var p = round % 2 == 0 ? Project() : Template.american.project
            if round % 4 == 1 { p.supply.system = .three }
            p.board.rows = 4
            for i in 0..<Int.random(in: 2...16, using: &g) { put(&p, "c\(i)", Load(Double(Int.random(in: 0...3000, using: &g))), on: p.supply.system.lines.each.randomElement(using: &g)!) }
            guard let b = Balance(p) else { continue }
            #expect(b.after <= b.before + 1e-9 && b.ampsAfter.max()! <= b.ampsBefore.max()! && b.ampsAfter.min()! >= b.ampsBefore.min()! - 1e-9 && b.result != p && b.result.problem == nil && near(Sums(p).connectedWatts, Sums(b.result).connectedWatts, 0.01) && b.result.circuits.count == p.circuits.count)
            #expect(near(Sums(b.result).lines.reduce(0) { $0 + $1.connectedAmps }, Sums(p).lines.reduce(0) { $0 + $1.connectedAmps }, 0.01))
        }
    }
}

/// The same random numbers in every run.
struct Seeded: RandomNumberGenerator {
    private var x: UInt64
    init(_ seed: UInt64) { x = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> UInt64 { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x &* 2685821657736338717 }
}
