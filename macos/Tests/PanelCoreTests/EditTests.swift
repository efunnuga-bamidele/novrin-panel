import CoreGraphics
import Foundation
import Testing
@testable import PanelCore

struct EditTests {
    @Test func snapsAndNeverOverlaps() {
        var p = Project()
        var a = p.newDevice(.breaker); p.add(a, at: .rail(row: 0, at: 4)); a = p.devices[0]
        var b = p.newDevice(.breaker, poles: 2)
        #expect(p.nearest(b, row: 0, at: 9.4) == .rail(row: 0, at: 10) && p.nearest(b, row: 0, at: 1.4) == .rail(row: 0, at: 0) && p.nearest(b, row: 0, at: 5.5) == .rail(row: 0, at: 6))
        #expect(p.nearest(b, row: 0, at: -50) == .rail(row: 0, at: 0) && p.nearest(b, row: 0, at: 900) == .rail(row: 0, at: 20) && p.nearest(b, row: 5, at: 0) == nil && p.nearest(b, row: 0, at: .nan) == nil)
        var h = p.newDevice(.own, width: 3); h.place = .rail(row: 0, at: 6); p.devices.append(h)
        b = p.newDevice(.breaker, poles: 2)
        #expect(p.nearest(b, row: 0, at: 8.6) == .rail(row: 0, at: 9), "the edge of the neighbour")
        #expect(!p.fits(b, at: .rail(row: 0, at: 8)) && p.problem == nil)
        p.devices[1].place = .rail(row: 0, at: 5)
        #expect(p.problem?.contains("lies on another") == true)
        p.devices[1].place = .rail(row: 0, at: 22)
        #expect(p.problem?.contains("outside") == true)
    }
    @Test func aFullBoardUsesTheTray() {
        var p = Project()
        p.board.rows = 1; p.board.modules = 2
        #expect(p.add(p.newDevice(.breaker)).isEmpty && p.add(p.newDevice(.breaker)).isEmpty)
        #expect(p.add(p.newDevice(.breaker)).contains("no free space") && p.devices[2].place == nil && p.problem == nil && p.circuits.map(\.number) == ["1", "2", "3"])
        #expect(rules(p).contains(.notPlaced))
    }
    @Test func deletingKeepsWhatWasTyped() {
        var p = Project()
        let a = put(&p, "Kitchen", nil), r = p.newDevice(.rcd, poles: 4)
        p.add(r); p.circuits[0].rcd = r.id
        #expect(p.delete(device: p.circuits[0].breaker!).contains("still in the table") && p.circuit(a)?.breaker == nil)
        #expect(p.delete(device: r.id).contains("no RCD now") && p.circuit(a)?.rcd == nil && p.problem == nil)
        p.add(p.newDevice(.breaker))
        #expect(p.circuits.count == 2)
        p.delete(device: p.circuits[1].breaker!)
        #expect(p.circuits.count == 1, "an empty circuit goes with its breaker")
        _ = p.addCircuit()
        #expect(p.delete(circuit: p.circuits[1].id).contains("deleted too") && p.devices.isEmpty)
    }
    @Test func aWiderDeviceFindsRoom() {
        var p = Project()
        for _ in 0..<3 { p.add(p.newDevice(.breaker)) }
        let id = p.devices[0].id
        #expect(p.change(device: id) { $0.poles = 3 }.contains("moved") && p.device(id)?.width == 6 && p.device(id)?.place == .rail(row: 0, at: 6) && p.problem == nil)
        #expect(p.change(device: id) { $0.name = "X" }.isEmpty)
    }
    @Test func theOtherKindOfBoardLosesNothing() {
        var p = Template.house.project
        let before = p
        p.change(board: { $0.kind = .spaces; $0.spaces = 10 })
        #expect(p.problem == nil && p.devices.count == before.devices.count && p.circuits.map(\.name) == before.circuits.map(\.name) && p.devices.contains { $0.place == nil } && p.devices.contains { $0.place == .main })
        p.change(board: { $0.spaces = 84 })
        let lines = p.circuits.map(p.lines), numbers = p.circuits.map(p.number)
        p.change(board: { $0.kind = .rail })
        #expect(p.problem == nil && p.devices.count == before.devices.count)
        for (i, c) in p.circuits.enumerated() where !lines[i].isEmpty { #expect(c.lines == lines[i] && c.number == numbers[i]) }
    }
    @Test func anRCDThatBecomesSomethingElseIsSaid() {
        var p = Template.flat.project
        let r = p.devices.first { $0.kind == .rcd }!.id
        #expect(p.change(device: r) { $0.kind = .surge }.contains("no RCD now") && p.problem == nil)
    }
    @Test func fromOnePhaseToThreeEveryPhaseIsChosenAgain() {
        var p = Project()
        p.supply.system = .one
        for _ in 0..<3 { p.add(p.newDevice(.breaker)) }
        p.circuits[0].lines = .l1; p.circuits[1].lines = .l1; p.circuits[1].role = .dc
        #expect(p.change(system: .three).contains("phase of 2 circuits") && p.circuits.allSatisfy { $0.lines.isEmpty })
    }
    @Test func smallerBoardAndOtherSupply() {
        var p = Template.workshop.project
        let n = p.devices.count
        #expect(p.change(board: { $0.rows = 1 }).contains("tray") && p.devices.count == n && p.problem == nil)
        #expect(p.change(system: .two).contains("new phase") && p.problem == nil && p.supply.lineToLine == 240)
        p.change(system: .one)
        #expect(p.problem == nil && p.circuits.allSatisfy { p.lines($0) == .l1 })
    }
    @Test func numbersInTheOrderOfTheBoard() {
        var p = Project()
        for n in ["a", "b", "c"] { put(&p, n, nil) }
        p.devices[0].place = .rail(row: 1, at: 0)
        p.renumber()
        #expect(p.circuits.map(\.number) == ["3", "1", "2"])
        p.closeGaps(row: 0)
        #expect(p.inRow(0).map(\.place) == [.rail(row: 0, at: 0), .rail(row: 0, at: 2)] && p.sortedCircuits.map(\.name) == ["b", "c", "a"])
    }
    @Test func aCopyHasItsOwnNumberAndName() throws {
        var p = Project()
        let id = put(&p, "Kitchen", Load(500)), made = p.duplicate(device: p.circuit(id)!.breaker!), copy = try #require(made)
        #expect(p.devices.map(\.name) == ["F1", "F2"] && p.circuits.map(\.number) == ["1", "2"] && p.circuits[1].name == "Kitchen" && p.circuits[1].load == Load(500) && p.circuits[1].breaker == copy.id && p.problem == nil)
    }
    @Test func oneCircuitForABreaker() {
        var p = Project()
        let a = put(&p, "a", nil), b = put(&p, "b", nil), breaker = p.circuit(a)!.breaker!
        #expect(p.connect(circuit: b, breaker: breaker).contains("no breaker") && p.circuit(a)?.breaker == nil && p.circuit(b)?.breaker == breaker && p.problem == nil)
        p.circuits[0].breaker = breaker
        #expect(p.problem != nil)
    }

    /// Thousands of random edits: no overlap, no lost device, no lost circuit, and the file gives the same again.
    @Test func randomEditsKeepEverything() throws {
        for seed in 1...12 {
            var g = Seeded(UInt64(seed)), p = Template.allCases[seed % 6].project, names = Set(p.circuits.map { "\($0.id)" }), count = 0
            func any(_ g: inout Seeded) -> Int? { p.devices.randomElement(using: &g)?.id }
            for step in 0..<400 {
                var gone: Int?
                switch Int.random(in: 0..<17, using: &g) {
                case 0, 1, 2: let k = Device.Kind.allCases.randomElement(using: &g)!; p.add(p.newDevice(k, poles: Int.random(in: 1...4, using: &g)))
                case 3: if p.devices.count > 5, let id = any(&g) { if p.circuit(behind: id)?.isEmpty == true { gone = p.circuit(behind: id)?.id }; p.delete(device: id) }
                case 4, 5, 6: if let id = any(&g), let d = p.device(id) { let i = p.devices.firstIndex { $0.id == id }!; if let to = Picture(p).place(for: d, corner: CGPoint(x: Double.random(in: -50...600, using: &g), y: Double.random(in: -50...900, using: &g))) { p.devices[i].place = to } }
                case 7: if let id = any(&g) { p.change(device: id) { $0.poles = Int.random(in: 1...4, using: &g) } }
                case 8: if let id = any(&g) { p.change(device: id) { $0.width = Int.random(in: 1...20, using: &g) } }
                case 9: if let id = any(&g) { p.change(device: id) { $0.kind = .allCases.randomElement(using: &g)! } }
                case 10: p.change(board: { $0.rows = Int.random(in: 1...6, using: &g); $0.modules = Int.random(in: 2...24, using: &g); $0.spaces = 2 * Int.random(in: 1...30, using: &g) })
                case 11: if step % 5 == 0 { p.change(board: { $0.kind = $0.kind == .rail ? .spaces : .rail; $0.hasMain = Bool.random(using: &g) }) }
                case 12: if let id = any(&g) { p.duplicate(device: id) }
                case 13: p.change(system: .allCases.randomElement(using: &g)!)
                case 14: if let c = p.circuits.randomElement(using: &g), let b = p.devices.filter({ $0.kind.feedsCircuit }).randomElement(using: &g) { if let old = p.circuit(behind: b.id), old.isEmpty, old.id != c.id { gone = old.id }; p.connect(circuit: c.id, breaker: b.id) }
                case 15: if let c = p.circuits.indices.randomElement(using: &g) { p.circuits[c].name = "n\(step)"; p.circuits[c].load = Load(Double.random(in: 0...5000, using: &g)); p.circuits[c].rcd = p.devices.filter { $0.kind == .rcd }.randomElement(using: &g)?.id }
                default: p.closeGaps(row: 0); p.renumber(); if let b = Balance(p) { p = b.result }
                }
                #expect(p.problem == nil, "seed \(seed), step \(step)")
                if let gone { names.remove("\(gone)") }
                let now = Set(p.circuits.map { "\($0.id)" })
                #expect(names.isSubset(of: now), "seed \(seed), step \(step): a circuit was lost")
                names = now
                count += 1
                if step % 40 == 0 { #expect(try FileFormat.same(FileFormat.read(FileFormat.write(p)), p)); _ = Checks.run(p); _ = Sums(p) }
            }
            #expect(count == 400)
        }
    }
}

struct NumberTests {
    @Test func numbersWithTwoReadingsAreRefused() {
        for t in ["1.500", "1,500", "12.000", "999,999"] { if case .bad(let why) = Numbers.read(t) { #expect(why.contains("Two readings")) } else { Issue.record("\(t) was taken") } }
        #expect(Numbers.read("1500") == .value(1500) && Numbers.read("1,5") == .value(1.5) && Numbers.read("0.125") == .value(0.125) && Numbers.read("2.1250") == .value(2.125) && Numbers.read(" ") == .empty)
        for t in ["1.2.3", "1,234.5", "-5", "1e5", "nan", "inf", "٣", ".", "5 0"] { if case .bad = Numbers.read(t) {} else { Issue.record("\(t) was taken") } }
    }
    @Test func loads() {
        #expect(Numbers.load("3,5 kW") == .value(Load(3500)) && Numbers.load("1.1kw") == .value(Load(1100)) && Numbers.load("4 kVA") == .value(Load(4000, .VA)) && Numbers.load("8 A") == .value(Load(8, .A)) && Numbers.load("8", unit: .A) == .value(Load(8, .A)) && Numbers.load("2000") == .value(Load(2000)))
        for t in ["kW", "5 hp", "5 k", "1.500 W", "20000 kW", "20000 A", "5 W 5"] { if case .bad = Numbers.load(t) {} else { Issue.record("\(t) was taken") } }
    }
    @Test func cableSizes() {
        #expect(CableSize.read("2,5", american: false) == .value("2.5 mm²") && CableSize.read("2.5mm2", american: true) == .value("2.5 mm²") && CableSize.read("12", american: true) == .value("12 AWG") && CableSize.read("12", american: false) == .value("12 mm²") && CableSize.read("#10", american: false) == .value("10 AWG") && CableSize.read("AWG 2/0", american: false) == .value("2/0 AWG") && CableSize.read("250 MCM", american: false) == .value("250 kcmil"))
        for t in ["3 x 2.5", "3G2.5", "99 AWG", "5/0", "thick", "0"] { if case .bad = CableSize.read(t, american: false) {} else { Issue.record("\(t) was taken") } }
    }
    @Test func shownNumbersAreNeverTooSmall() {
        #expect(Numbers.up(16.04, places: 1, comma: false) == "16.1" && Numbers.up(16.000000000001, places: 1, comma: false) == "16" && Numbers.up(0.001, places: 1, comma: false) == "0.1" && Numbers.plain(2.5, comma: true) == "2,5" && Numbers.plain(1.125, comma: false) == "1.1250")
    }
}
