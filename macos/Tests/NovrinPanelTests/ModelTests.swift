import AppKit
import Foundation
import PanelCore
import Testing
@testable import NovrinPanel

@Suite(.serialized) @MainActor struct ModelTests {
    // MARK: Changing

    @Test func undoIsWhole() {
        let m = PanelModel(Project()), empty = m.project
        m.add(.breaker)
        let c = m.pickedCircuit!, d = m.pickedDevice!
        for t in ["K", "Ki", "Kit"] { m.change(c, "Name", key: "name", circuit: { $0.name = t }) }
        m.change(d, "Rating", key: "rating", device: { $0.rating = 1 }); m.change(d, "Rating", key: "rating", device: { $0.rating = 16 })
        m.delete()
        #expect(m.project.devices.isEmpty && m.project.circuits.map(\.name) == ["Kit"] && m.said.contains("without a breaker"))
        let last = m.project
        for _ in 0..<4 { m.undo() }
        #expect(m.project == empty && m.undoTitle == nil)
        for _ in 0..<4 { m.redo() }
        #expect(m.project == last)
    }
    @Test func typingBackLeavesNoStep() {
        let m = PanelModel(Project())
        m.add(.breaker)
        let d = m.pickedDevice!, before = m.project
        m.change(d, "Rating", key: "rating", device: { $0.rating = 1 }); m.change(d, "Rating", key: "rating", device: { $0.rating = nil })
        #expect(m.project == before && m.undoTitle == "Add breaker")
    }
    @Test func whatIsNotPossibleIsRefused() {
        let m = PanelModel(Project())
        m.add(.breaker); m.add(.breaker)
        let before = m.project
        #expect(!m.edit("x") { $0.devices[1].place = $0.devices[0].place })
        #expect(!m.edit("x") { $0.supply.diversity = .nan })
        #expect(m.project == before && m.said.contains("Not changed"))
    }
    @Test func aDeviceAndItsCircuitArePickedTogether() {
        let m = PanelModel(Template.house.project), c = m.project.circuits[3]
        m.pick(circuit: c.id)
        #expect(m.pickedDevice == c.breaker)
        m.pick(device: m.project.circuits[5].breaker)
        #expect(m.pickedCircuit == m.project.circuits[5].id)
        m.pick(device: m.project.devices.first { $0.kind == .rcd }!.id)
        #expect(m.pickedCircuit == nil)
        m.pick(circuit: c.id); m.connect(c.id, to: nil)
        #expect(m.pickedCircuit == c.id && m.pickedDevice == nil)
        m.addBreaker(to: c.id)
        #expect(m.pickedCircuit == c.id && m.device?.kind == .breaker && m.project.circuits.count == Template.house.project.circuits.count)
    }

    @Test func typingANumberCountsFromBefore() {
        let m = PanelModel(Template.house.project), before = m.project
        func modules(_ n: Int) { m.perform("Modules", key: "modules") { p -> String in p.change(board: { $0.modules = n }) } }
        modules(2)
        #expect(!m.tray.isEmpty)
        modules(24)
        #expect(m.project.devices == before.devices && m.project.board.modules == 24 && m.said.isEmpty)
        modules(1); modules(12)
        #expect(m.said.contains("new place"))
        m.undo()
        #expect(m.project == before)
    }

    // MARK: Dragging

    @Test func draggingNeverOverlapsAndCanBeStopped() {
        let m = PanelModel(Template.house.project), before = m.project, picture = Picture(before)
        for (i, d) in before.devices.enumerated() {
            for x in stride(from: -100.0, through: 500, by: 37) {
                m.hold(d.id, corner: .zero); m.carry(to: CGPoint(x: x + Double(i), y: x * 0.8)); m.letGo()
                #expect(m.project.problem == nil && m.project.devices.count == before.devices.count && m.project.circuits.count == before.circuits.count)
            }
        }
        while m.undoTitle != nil { m.undo() }
        #expect(m.project == before)
        m.hold(before.devices[0].id, corner: .zero); m.carry(to: CGPoint(x: 60, y: 260)); m.escape(); m.letGo()
        #expect(m.project == before && m.held == nil)
        // Far away nothing changes, over the tray it is taken off
        m.hold(before.devices[0].id, corner: .zero); m.carry(to: CGPoint(x: 9000, y: 0)); m.letGo()
        #expect(m.project == before)
        m.hold(before.devices[0].id, corner: .zero); m.carry(to: CGPoint(x: 0, y: picture.size.height), overTray: true); m.letGo()
        #expect(m.tray.map(\.id) == [before.devices[0].id])
    }
    @Test func aNewDeviceIsOnlyThereAfterLettingGo() {
        let m = PanelModel(Project())
        m.hold(new: .breaker, poles: 3); m.carry(to: CGPoint(x: 24 + 18 * 4 + 3, y: 20))
        #expect(m.project.devices.isEmpty)
        m.letGo()
        #expect(m.project.devices.map(\.place) == [.rail(row: 0, at: 8)] && m.project.circuits.count == 1 && m.device?.poles == 3)
        m.hold(new: .breaker); m.carry(to: CGPoint(x: -900, y: 0)); m.letGo()
        #expect(m.project.devices.count == 1)
        // A step in between must not let an old one come back
        m.hold(new: .breaker); m.undo()
        #expect(m.held == nil && m.project.devices.count == 1)
    }
    @Test func arrowsJumpOverNeighbours() {
        let m = PanelModel(Project())
        for _ in 0..<3 { m.add(.breaker) }
        m.pick(device: m.project.devices[0].id)
        m.nudge(1, 0)
        #expect(m.device?.place == .rail(row: 0, at: 6))
        m.nudge(0, 1)
        #expect(m.device?.place == .rail(row: 1, at: 6))
        m.nudge(-1, 0)
        #expect(m.device?.place == .rail(row: 1, at: 5))
        let a = PanelModel(Template.american.project)
        a.add(.breaker)
        #expect(a.device?.place == .space(1))
        a.nudge(0, 1); a.nudge(1, 0)
        #expect(a.device?.place == .space(4))
        a.nudge(1, 0)
        #expect(a.device?.place == .space(4))
        a.nudge(-1, 0); a.nudge(0, -1)
        #expect(a.device?.place == .space(1))
    }

    // MARK: Phases

    @Test func anOfferChangesNothingUntilTaken() {
        let m = PanelModel(Demo.house())
        m.edit("x") { p in for i in p.circuits.indices where p.circuits[i].lines.count == 1 { p.circuits[i].lines = .l1 } }
        let before = m.project, uneven = m.sums.unevenness!
        m.makeOffer()
        #expect(m.offer != nil && m.project == before)
        m.refuseOffer(); m.takeOffer()
        #expect(m.project == before)
        m.makeOffer(); m.change(before.circuits[0].id, "Name", circuit: { $0.name = "Other" }); m.takeOffer()
        #expect(m.offer == nil && m.project.circuits[0].name == "Other" && m.sums.unevenness == uneven, "an old offer is gone after a change")
        m.makeOffer(); m.takeOffer()
        #expect(m.sums.unevenness! < uneven / 2 && m.sums.connectedWatts == Sums(before).connectedWatts)
        m.undo()
        #expect(m.sums.unevenness == uneven)
    }
    @Test func findingsBelongToTheBoardAsItIs() async {
        let m = PanelModel(Project())
        await wait { m.isChecked }
        m.add(.breaker)
        #expect(!m.isChecked)
        await wait { m.isChecked }
        #expect(m.findings == Checks.run(m.project) && m.looks > 0)
    }

    // MARK: Paper

    @Test func printedLabelsAreNeverScaled() throws {
        let d = DocumentWindow(PanelModel(Demo.house()), Keeper(PanelModel(Project()), recovery: nil))
        let odd = NSPrintInfo()
        odd.scalingFactor = 0.9
        for kind in [PaperKind.all, .strips, .warnings] {
            d.model.paperKind = kind
            let op = try #require(d.printing(odd))
            #expect(op.printInfo.scalingFactor == 1 && op.printInfo.leftMargin == 0)
        }
    }

    // MARK: Keeping

    @Test func aKeptBoardFromANewerVersionStays() throws {
        let f = Folder(), r = try #require(Recovery(f.url)), a = f.url.appendingPathComponent("a.npanel"), b = f.url.appendingPathComponent("b.npanel")
        try Data("{\"format\":\"novrin-panel\",\"version\":2}".utf8).write(to: a)
        try Data("half".utf8).write(to: b)
        let left = r.left()
        #expect(left.kept.isEmpty && left.unreadable.count == 2 && FileManager.default.fileExists(atPath: a.path) && FileManager.default.fileExists(atPath: f.url.appendingPathComponent("b.unreadable").path))
    }
    @Test func withoutAPlaceToKeepItTheUserIsTold() async {
        let f = Folder(), first = Recovery(f.url), m = PanelModel(Project()), k = Keeper(m, recovery: Recovery(f.url))
        k.pause = 0.05
        m.edit("x") { $0.titleBlock.title = "work" }
        await wait { k.problem != nil }
        #expect(first != nil && k.problem?.text.contains("save it in a file") == true)
        #expect(k.save(as: f.url.appendingPathComponent("a.npanel")) && k.problem == nil)
    }
    @Test func steadyChangesAreSavedToo() async throws {
        let f = Folder(), r = Recovery(f.url.appendingPathComponent("r")), m = PanelModel(Project()), k = Keeper(m, recovery: r)
        k.pause = 0.3; k.latest = 0.6
        let start = Date()
        // Never a pause of 0.3 seconds, and still it is kept
        while Date().timeIntervalSince(start) < 1.2 { m.edit("x") { $0.titleBlock.title += "a" }; try await Task.sleep(for: .milliseconds(40)) }
        k.waitForDisk()
        #expect(r?.left().kept.first?.project.titleBlock.title.count ?? 0 > 5)
    }
    @Test func aFileThatCannotBeWrittenIsKeptElsewhere() async throws {
        let f = Folder(), r = Recovery(f.url.appendingPathComponent("r")), m = PanelModel(Project()), k = Keeper(m, recovery: r), folder = f.url.appendingPathComponent("d"), file = folder.appendingPathComponent("a.npanel")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        k.pause = 0.05
        #expect(k.save(as: file) && !k.hasUnsaved)
        chmod(folder.path, 0o500)
        m.edit("x") { $0.titleBlock.title = "new" }
        await wait { k.problem != nil }
        #expect(k.problem?.kind == .disk && k.hasUnsaved && r?.left().kept.first?.project.titleBlock.title == "new")
        #expect(!k.saveNow())
        chmod(folder.path, 0o700)
        #expect(k.saveNow() && k.problem == nil && r?.left().kept.isEmpty == true)
        #expect(try Store.load(file).0.titleBlock.title == "new")
        // Saving right after a save by itself is no conflict
        for i in 0..<5 { m.edit("x") { $0.titleBlock.title = "\(i)" }; try await Task.sleep(for: .milliseconds(50)); #expect(k.saveNow(), "\(k.problem?.text ?? "")") }
    }
    @Test func aDeletedFileIsNoticedWhenClosing() throws {
        let f = Folder(), m = PanelModel(Project()), k = Keeper(m, recovery: nil), file = f.url.appendingPathComponent("a.npanel")
        m.edit("x") { $0.titleBlock.title = "mine" }
        #expect(k.save(as: file) && k.saveNow())
        try FileManager.default.removeItem(at: file)
        #expect(!k.saveNow() && k.hasUnsaved && k.problem?.kind == .gone)
    }
    @Test func readingAgainCanBeUndone() throws {
        let f = Folder(), m = PanelModel(Project()), k = Keeper(m, recovery: nil), file = f.url.appendingPathComponent("a.npanel")
        m.edit("x") { $0.titleBlock.title = "mine" }
        k.save(as: file)
        var other = Project(); other.titleBlock.title = "theirs"
        try Store.save(other, to: file, over: .anything)
        m.edit("x") { $0.titleBlock.title = "mine 2" }
        #expect(!k.saveNow() && k.problem?.kind == .changedOutside)
        try k.readAgain()
        #expect(m.project.titleBlock.title == "theirs" && !k.hasUnsaved)
        m.undo()
        #expect(m.project.titleBlock.title == "mine 2" && k.hasUnsaved)
    }

    private final class Folder { let url = FileManager.default.temporaryDirectory.appendingPathComponent("panel-keeper-\(UUID().uuidString)"); init() { try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }; deinit { try? FileManager.default.removeItem(at: url) } }
    private func wait(_ check: () -> Bool) async { let end = Date().addingTimeInterval(5); while !check(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) } }
}
