import Foundation
import Observation
import PanelCore

/// One open board and what is being done to it. The window only shows this and passes on clicks and keys.
@MainActor @Observable final class PanelModel {
    enum Page: String, CaseIterable { case board = "Board", circuits = "Circuits", loads = "Loads", print = "Print" }
    enum Tab: String, CaseIterable { case selected = "Selected", board = "Board", checks = "Checks" }
    enum Field: Hashable { case deviceName, circuitName }

    private(set) var project: Project
    /// Changes with every change of the project.
    private(set) var revision = 0
    private(set) var sums: Sums
    private(set) var findings: [Finding] = []
    /// The findings belong to the project as it is now.
    private(set) var isChecked = false
    /// The first page with the templates.
    private(set) var showsStart = false
    var page = Page.board { didSet { if page != oldValue { drop(); if page == .print, tab == .selected { tab = .board } } } }
    var tab = Tab.selected
    /// Asks the window to put the keyboard there.
    var wants: Field?
    /// One line about the last thing that happened.
    private(set) var said = ""
    /// The board follows the look of the Mac.
    var isLight = false
    // What is printed
    var paperKind = PaperKind.all
    var paperSize: PaperSize = Locale.current.measurementSystem == .us ? .letter : .a4

    /// A device and its circuit are picked together.
    private(set) var pickedDevice: Int?
    private(set) var pickedCircuit: Int?

    /// A device that is being dragged: a new one, or one of the board.
    struct Held: Equatable {
        var device: Device
        let isNew: Bool
        /// Upper left corner in millimetres of the picture.
        var corner: CGPoint
        /// Where it would go. Nil: nowhere, it stays as it was.
        var place: Place?
        var isOverTray = false
    }
    private(set) var held: Held?
    /// An offer that the user has not answered yet.
    private(set) var offer: Balance?

    var onChange: () -> Void = {}

    init(_ project: Project, showsStart: Bool = false) {
        self.project = project
        self.showsStart = showsStart
        sums = Sums(project)
        opened = project
        check(soon: false)
    }

    // MARK: Changing, undo

    private struct Step { let title: String; let project: Project; let device: Int?, circuit: Int? }
    private var undos: [Step] = []
    private var redos: [Step] = []
    private var lastKey: String?
    private(set) var opened: Project
    var undoTitle: String? { undos.last?.title }
    var redoTitle: String? { redos.last?.title }
    static let steps = 200

    /// The only way the project changes. Changes with the same `key` one after another are one step for undo.
    /// What `problem` does not allow is refused, and the user is told.
    @discardableResult func perform(_ title: String, key: String? = nil, _ change: (inout Project) -> String) -> Bool {
        // While typing goes on, each key press counts from how it was before: “2” on the way to “24” must not leave its marks
        var new = key != nil && key == lastKey ? undos.last?.project ?? project : project
        let words = change(&new)
        guard new != project else { if !words.isEmpty { said = words }; return true }
        if let p = new.problem { said = "Not changed. \(p)"; return false }
        if let key, key == lastKey, undos.last?.project == new {
            // Typed back to what it was: no step is left
            undos.removeLast()
            lastKey = nil
            redos = []
            said = words
            set(new)
            return true
        }
        if key == nil || key != lastKey {
            undos.append(Step(title: title, project: project, device: pickedDevice, circuit: pickedCircuit))
            if undos.count > Self.steps { undos.removeFirst() }
        }
        lastKey = key
        redos = []
        said = words
        set(new)
        return true
    }
    @discardableResult func edit(_ title: String, key: String? = nil, _ change: (inout Project) -> Void) -> Bool { perform(title, key: key) { p -> String in change(&p); return "" } }

    private func set(_ new: Project) {
        project = new
        sums = Sums(new)
        revision += 1
        showsStart = false
        offer = nil
        held = nil
        if new.device(pickedDevice) == nil { pickedDevice = nil }
        if new.circuit(pickedCircuit) == nil { pickedCircuit = nil }
        // The two belong together, also after a breaker was exchanged
        if let c = pickedCircuit { pickedDevice = new.circuit(c)?.breaker ?? (new.circuit(behind: pickedDevice) == nil ? nil : pickedDevice) }
        if let d = pickedDevice { pickedCircuit = new.circuit(behind: d)?.id }
        check(soon: true)
        onChange()
    }
    func undo() { step(back: true) }
    func redo() { step(back: false) }
    private func step(back: Bool) {
        if held != nil { return drop() }
        guard let s = back ? undos.popLast() : redos.popLast() else { return }
        let here = Step(title: s.title, project: project, device: pickedDevice, circuit: pickedCircuit)
        if back { redos.append(here) } else { undos.append(here) }
        lastKey = nil
        set(s.project)
        if let d = s.device, project.device(d) != nil { pick(device: d) } else if let c = s.circuit, project.circuit(c) != nil { pick(circuit: c) }
        said = "\(back ? "Undone" : "Done again"): \(s.title)"
    }
    var canGoBack: Bool { !FileFormat.same(opened, project) }
    func goBackToOpened() { edit("Go back to how it was opened") { $0 = opened } }
    /// After a new version was read from the file.
    func replace(_ p: Project) { edit("Read the file again") { $0 = p }; opened = p }
    func say(_ s: String) { said = s }
    /// The next change is a step of its own.
    func endStep() { lastKey = nil }

    /// Begins with a template. Nothing was there before, so there is nothing to undo.
    func begin(_ t: Template, date: String) {
        var p = t.project
        p.titleBlock.date = date
        guard showsStart, p.problem == nil else { return }
        project = p
        opened = p
        sums = Sums(p)
        revision += 1
        showsStart = false
        check(soon: false)
        said = p.devices.isEmpty ? "Click a device on the left, or drag it to its place." : "This is an example with invented loads. Change it to what you have."
    }

    private var checking: Task<Void, Never>?
    private func check(soon: Bool) {
        isChecked = false
        checking?.cancel()
        let p = project
        checking = Task { [weak self] in
            if soon { try? await Task.sleep(for: .milliseconds(150)) }
            guard !Task.isCancelled else { return }
            let found = await Task.detached(priority: .userInitiated) { Checks.run(p) }.value
            guard !Task.isCancelled, let self else { return }
            findings = found
            isChecked = true
        }
    }
    var mistakes: Int { findings.filter { $0.kind == .mistake }.count }
    var notes: Int { findings.count - mistakes - looks }
    var looks: Int { findings.filter { $0.kind == .look }.count }
    /// Devices with a mistake, their own or that of their circuit.
    var bad: Set<Int> {
        Set(findings.filter { $0.kind == .mistake }.compactMap { switch $0.target { case .device(let d): d; case .circuit(let c): project.circuit(c)?.breaker; default: nil } })
    }
    /// Circuits with a mistake, their own or that of their breaker.
    var badCircuits: Set<Int> {
        Set(findings.filter { $0.kind == .mistake }.compactMap { switch $0.target { case .circuit(let c): c; case .device(let d): project.circuit(behind: d)?.id; default: nil } })
    }
    func show(_ f: Finding) {
        switch f.target {
        case .circuit(let c): pick(circuit: c); tab = .selected; if page != .circuits { page = project.circuit(c)?.breaker == nil ? .circuits : .board }
        case .device(let d): pick(device: d); tab = .selected; page = .board
        case .board: tab = .board
        case .loads: page = .loads
        case .labels: page = .print; paperKind = .warnings
        }
    }

    // MARK: Picking

    func pick(device id: Int?) {
        endStep()
        pickedDevice = project.device(id)?.id
        pickedCircuit = project.circuit(behind: pickedDevice)?.id
    }
    func pick(circuit id: Int?) {
        endStep()
        pickedCircuit = project.circuit(id)?.id
        pickedDevice = project.circuit(pickedCircuit)?.breaker
    }
    var device: Device? { project.device(pickedDevice) }
    var circuit: Circuit? { project.circuit(pickedCircuit) }
    var tray: [Device] { project.devices.filter { $0.place == nil } }

    // MARK: Devices

    /// Puts a new device in the first free place.
    func add(_ kind: Device.Kind, poles: Int = 1, width: Int? = nil) {
        var id = 0
        if perform("Add \(kind.title.lowercasedFirst)", { p -> String in let d = p.newDevice(kind, poles: poles, width: width); id = d.id; return p.add(d) }) { pick(device: id); tab = .selected }
    }
    func change(_ id: Int, _ title: String, key: String? = nil, device change: (inout Device) -> Void) { perform(title, key: key.map { "\($0) \(id)" }) { p -> String in p.change(device: id, change) } }
    func change(_ id: Int, _ title: String, key: String? = nil, circuit change: (inout Circuit) -> Void) {
        edit(title, key: key.map { "\($0) \(id)" }) { p in if let i = p.circuits.firstIndex(where: { $0.id == id }) { change(&p.circuits[i]) } }
    }
    func addCircuit() {
        var id = 0
        if perform("Add circuit", { p -> String in let r = p.addCircuit(); id = r.id; return r.said }) { pick(circuit: id); wants = .circuitName; tab = .selected }
    }
    /// Gives a circuit without one a breaker.
    func addBreaker(to circuit: Int) {
        perform("Add breaker") { p -> String in
            let d = p.newDevice(.breaker, poles: max(1, p.circuit(circuit)?.lines.count ?? 1))
            let words = p.add(d)
            return [words, p.connect(circuit: circuit, breaker: d.id)].filter { !$0.isEmpty }.joined(separator: " ")
        }
        pick(circuit: circuit)
    }
    func connect(_ circuit: Int, to breaker: Int?) { perform("Breaker of the circuit") { p -> String in p.connect(circuit: circuit, breaker: breaker) }; pick(circuit: circuit) }
    func duplicate() {
        guard let d = pickedDevice else { return }
        var id = 0
        if perform("Duplicate", { p -> String in let r = p.duplicate(device: d); id = r?.id ?? 0; return r?.said ?? "" }) { pick(device: id) }
    }
    func delete() {
        if held != nil { return drop() }
        if let d = pickedDevice { perform("Delete device") { p -> String in p.delete(device: d) } } else if let c = pickedCircuit { perform("Delete circuit") { p -> String in p.delete(circuit: c) } }
    }
    /// In the table a line goes with its breaker.
    func deleteCircuit() { if let c = pickedCircuit { perform("Delete circuit") { p -> String in p.delete(circuit: c) } } }
    func takeOff() { if let d = pickedDevice, project.device(d)?.place != nil { edit("Take off the board") { p in p.devices[p.devices.firstIndex { $0.id == d }!].place = nil } } }
    var pickedRow: Int? { if case .rail(let row, _)? = device?.place { row } else { nil } }
    func closeGaps() { if let row = pickedRow { edit("Close gaps") { $0.closeGaps(row: row) } } }
    func renumber() { edit("Number the circuits") { $0.renumber() } }

    /// One step with the arrow keys: the next place in this direction where it fits.
    func nudge(_ dx: Int, _ dy: Int) {
        guard let d = device, held == nil else { return }
        let p = project
        var to: Place?
        switch d.place {
        case .rail(let row, let at)?:
            if dx != 0 { to = stride(from: at + dx, through: dx > 0 ? p.board.modules * 2 : 0, by: dx).map { .rail(row: row, at: $0) }.first { p.fits(d, at: $0) } }
            else { to = stride(from: row + dy, through: dy > 0 ? p.board.rows - 1 : 0, by: dy).lazy.compactMap { p.nearest(d, row: $0, at: Double(at)) }.first }
        case .space(let s)?:
            if dx != 0 { to = (dx > 0) == (s % 2 == 1) ? p.nearest(d, space: s + dx).flatMap { if case .space(let n) = $0, n % 2 != s % 2 { $0 } else { nil } } : nil }
            else { to = stride(from: s + dy * 2, through: dy > 0 ? p.board.spaces : 1, by: dy * 2).map { .space($0) }.first { p.fits(d, at: $0) } }
        case .main?: to = dy > 0 ? p.nearest(d, space: 1) : nil
        case nil: to = p.firstFree(d)
        }
        guard let to else { said = "There is no free place in this direction."; return }
        move(d.id, to: to, key: "nudge \(d.id)")
    }
    private func move(_ id: Int, to place: Place?, key: String? = nil) {
        edit(place == nil ? "Take off the board" : "Move", key: key) { p in p.devices[p.devices.firstIndex { $0.id == id }!].place = place }
    }

    // MARK: Dragging

    /// Takes a device from the library.
    func hold(new kind: Device.Kind, poles: Int = 1, width: Int? = nil) { held = Held(device: project.newDevice(kind, poles: poles, width: width), isNew: true, corner: CGPoint(x: -1000, y: -1000)) }
    func hold(_ id: Int, corner: CGPoint) { if let d = project.device(id) { held = Held(device: d, isNew: false, corner: corner, place: d.place) } }
    func carry(to corner: CGPoint, overTray: Bool = false) {
        guard var h = held else { return }
        h.corner = corner
        h.isOverTray = overTray
        h.place = overTray ? nil : Picture(project).place(for: h.device, corner: corner)
        if h != held { held = h }
    }
    /// Lets go. Beside the board nothing changes; over the tray it is taken off.
    func letGo() {
        guard let h = held else { return }
        held = nil
        endStep()
        if h.isNew {
            guard h.place != nil || h.isOverTray else { said = "Let go over a free place on the board."; return }
            if perform("Add \(h.device.kind.title.lowercasedFirst)", { p -> String in
                let words = p.add(h.device, at: h.place)
                guard h.isOverTray else { return words }
                p.devices[p.devices.firstIndex { $0.id == h.device.id }!].place = nil
                return ""
            }) { pick(device: h.device.id); tab = .selected }
        } else if h.isOverTray { move(h.device.id, to: nil) } else if let place = h.place { if place != project.device(h.device.id)?.place { move(h.device.id, to: place) } }
        else { said = "Nothing was moved. Let go over a free place, or over the tray below." }
    }
    func drop() { held = nil }
    /// Esc
    func escape() { if held != nil { drop() } else { pick(device: nil) } }

    // MARK: Phases

    func makeOffer() {
        endStep()
        offer = Balance(project)
        if offer == nil { said = sums.counted.isEmpty ? "No circuit has a load and a phase yet." : "No move or swap would make the phases noticeably more even." }
    }
    func takeOffer() {
        guard let o = offer, o.base == project else { offer = nil; return }
        perform("Spread the circuits") { p -> String in p = o.result; return "\(o.changes.count == 1 ? "1 circuit has" : "\(o.changes.count) circuits have") another phase now. The real wires must be changed too." }
    }
    func refuseOffer() { offer = nil }
}
extension String {
    /// RCD and RCBO stay as they are.
    var lowercasedFirst: String { dropFirst().first?.isUppercase == true ? self : prefix(1).lowercased() + dropFirst() }
}
