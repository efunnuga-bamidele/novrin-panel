import Foundation
import Testing
@testable import PanelCore

struct ChecksTests {
    /// A board with one circuit that has everything.
    private func whole() -> Project {
        var p = Project()
        p.supply.system = .one
        var q = p.newDevice(.main, poles: 2); q.rating = 40; p.add(q)
        var r = p.newDevice(.rcd, poles: 2); r.rating = 40; r.leakage = 30; p.add(r)
        put(&p, "Sockets", Load(2300))
        p.circuits[0].cable = "2.5 mm²"; p.circuits[0].rcd = r.id
        p.setAllowed("2.5 mm²", 20)
        return p
    }
    @Test func aWholeBoardHasNoFindings() { #expect(Checks.run(whole()).map(\.text) == []) }

    /// Each gap alone must give its finding, and no other mistake may hide it.
    @Test func eachGapIsFound() {
        func after(_ change: (inout Project) -> Void) -> [Finding.Rule] { var p = whole(); change(&p); #expect(p.problem == nil); return rules(p) }
        #expect(after { $0.circuits[0].load = Load(3681) } == [.overload])
        #expect(after { $0.circuits[0].load = Load(3680) } == [], "exactly the rating is not too much")
        #expect(after { $0.circuits[0].load = nil } == [.noLoad])
        #expect(after { $0.circuits[0].cable = nil } == [.noCable])
        #expect(after { $0.circuits[0].rcd = nil } == [.noRCD, .idleRCD])
        #expect(after { $0.circuits[0].breaker = nil } == [.noBreaker, .spareBreaker])
        #expect(after { $0.devices[2].rating = nil } == [.noRating])
        #expect(after { $0.devices[1].rating = nil } == [.noRating])
        #expect(after { $0.devices[0].rating = nil } == [.noRating])
        #expect(after { $0.setAllowed("2.5 mm²", nil) } == [.cableNotCompared])
        #expect(after { $0.setAllowed("2.5 mm²", 15.9) } == [.cableTooSmall])
        #expect(after { $0.setAllowed("2.5 mm²", 16) } == [])
        #expect(after { $0.circuits[0].allowed = 10 } == [.cableTooSmall], "the circuit's own value comes first")
        #expect(after { $0.circuits[0].number = " " } == [.noNumber])
        #expect(after { $0.circuits[0].name = "" } == [.noName])
        #expect(after { $0.devices[2].place = nil } == [.notPlaced])
        #expect(after { $0.devices[1].rating = 5 } == [.rcdOverload])
        #expect(after { $0.devices[1].leakage = nil } == [.noLeakage])
        #expect(after { $0.devices[0].rating = 5 } == [.mainOverload])
        #expect(after { $0.devices[2].name = "q1" } == [.doubleName])
        #expect(after { $0.delete(device: $0.devices[0].id) } == [.noMain])
        #expect(after { $0.circuits[0].name = String(repeating: "Sockets in the living room ", count: 5) } == [.longText])
        #expect(after { $0.board.rows = 1; $0.board.modules = 5 } == [.full])
    }
    @Test func whatWasNotComparedIsSaid() {
        var p = whole()
        #expect(Checks.summary(Checks.run(p)) == "Nothing found by these checks")
        p.setAllowed("2.5 mm²", nil)
        #expect(Checks.summary(Checks.run(p)) == "1 to know")
        p = whole(); p.circuits[0].cable = nil; p.circuits[0].allowed = 10
        #expect(rules(p) == [.cableTooSmall, .noCable], "a typed value counts without a size")
        // A supply of 100 A is in no sum: said for the RCD and for the main switch
        p = whole()
        put(&p, "Inverter", Load(100, .A)); p.circuits[1].role = .supply; p.circuits[1].rcd = p.circuits[0].rcd
        #expect(rules(p).filter { $0 == .notSummed }.count == 2)
    }
    @Test func threePolesWithOnePhaseAreNoticed() {
        var p = Project()
        put(&p, "Machine", Load(11000), on: [.l1, .l2, .l3], poles: 3)
        #expect(!rules(p).contains(.morePoles))
        #expect(p.change(system: .one).contains("1 circuit had another phase") && rules(p).contains(.morePoles))
        #expect(p.change(system: .three).contains("Choose the phase of 1 circuit") && p.circuits[0].lines == [] && rules(p).contains(.noPhase))
        p.circuits[0].lines = .l1
        #expect(rules(p).contains(.morePoles))
    }
    @Test func theMainSwitchHasToReachEveryLine() {
        var p = Project()
        for l in Lines.single { put(&p, "c", Load(100), on: l) }
        p.add(p.newDevice(.main, poles: 1))
        #expect(rules(p).contains(.mainLines))
        p.change(device: p.devices.last!.id) { $0.poles = 3 }
        #expect(!rules(p).contains(.mainLines))
    }
    @Test func cutWarningsAndTinyNumbersAreSaid() {
        var p = whole()
        p.labels.warnings = [String(repeating: "Danger of death. ", count: 17)]
        #expect(rules(p) == [])
        p.labels.warningWidth = 40; p.labels.warningHeight = 20
        #expect(rules(p) == [.longText])
        p = whole(); p.circuits[0].number = String(repeating: "8", count: 40)
        #expect(rules(p) == [.longText])
    }
    @Test func numbersUsedTwice() {
        var p = whole()
        put(&p, "Other", Load(1))
        p.circuits[1].number = " 1"
        #expect(rules(p).contains(.doubleNumber))
        p.circuits[1].number = "2"
        #expect(!rules(p).contains(.doubleNumber))
    }
    @Test func phasesAndPoles() {
        var p = Project()
        let a = put(&p, "a", Load(1000), on: [.l1, .l2])
        #expect(rules(p).contains(.tooFewPoles))
        p.circuits[0].lines = []
        #expect(rules(p).contains(.noPhase) && p.circuit(a) != nil)
        p.circuits[0].lines = .l1
        #expect(rules(p).contains(.uneven))
        p.supply.unevenLimit = 1
        #expect(!rules(p).contains(.uneven))
        p.supply.lineToLine = 230
        #expect(rules(p).contains(.oddVoltages))
        var q = Template.american.project
        put(&q, "three", Load(1000), poles: 3, space: 1)
        #expect(rules(q).contains(.polesOnOneLine) && Sums(q).withoutPhase.count == 1)
    }
    @Test func aTwoPoleRCDHasOneLine() {
        var p = Project()
        var r = p.newDevice(.rcd, poles: 2); r.rating = 40; p.add(r)
        put(&p, "a", Load(1000)); put(&p, "b", Load(1000), on: .l2)
        for i in 0..<2 { p.circuits[i].rcd = r.id }
        #expect(rules(p).contains(.rcdLines))
        p.circuits[1].lines = .l1
        #expect(!rules(p).contains(.rcdLines))
        p.change(device: r.id) { $0.poles = 4 }
        p.circuits[1].lines = .l2
        #expect(!rules(p).contains(.rcdLines))
    }
    @Test func moreThanOneSupply() {
        var p = whole()
        put(&p, "Inverter", nil); p.circuits[1].role = .supply
        #expect(rules(p).contains(.noWarning))
        for w in ["Electricity supply", "Switch off the supply before any other work."] { p.labels.warnings = [w]; #expect(rules(p).contains(.noWarning)) }
        p.labels.warnings = [Labels.proposals[2]]
        #expect(!rules(p).contains(.noWarning))
        var q = p.newDevice(.main, poles: 2); q.rating = 1; p.add(q)
        #expect(rules(p).contains(.severalMains) && !rules(p).contains(.mainOverload))
    }
    @Test func templatesAreSound() {
        for t in Template.allCases {
            let p = t.project
            #expect(p.problem == nil && p.devices.allSatisfy { $0.place != nil })
            let bad = Checks.run(p).filter { $0.kind == .mistake || [.uneven, .longText, .noCable, .noPhase].contains($0.rule) }
            #expect(bad.map(\.text) == [], "\(t.title)")
        }
    }
}
