#if DEBUG
import AppKit
import PanelCore
import PDFKit

/// `NOVRIN_SELFTEST=<empty folder>` drives the app with invented boards through its own canvas, keys, menu, fields and buttons.
/// Nothing is shown and the user's files are not touched. Exit code 0 when everything was right.
@MainActor enum SelfTest {
    private static var bad = 0, checks = 0

    static func run(_ app: AppDelegate, _ folder: URL) {
        if ProcessInfo.processInfo.environment["NOVRIN_CRASH"] != nil { Task { await crash(app, folder) }; return }
        Task { try? await Task.sleep(for: .seconds(50)); say("done within a minute", false); exit(1) }
        Task {
            await all(app, folder)
            print(bad == 0 ? "ok   all \(checks) checks" : "BAD  \(bad) of \(checks) wrong")
            exit(bad == 0 ? 0 : 1)
        }
    }
    private static func say(_ what: String, _ ok: Bool) { checks += 1; if !ok { bad += 1 }; print(ok ? "ok  " : "BAD ", what); fflush(stdout) }
    private static func expect(_ what: String, within seconds: Double = 4, _ check: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !check(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
        say(what, check())
    }
    private static func rest(_ s: Double = 0.08) async { try? await Task.sleep(for: .seconds(s)) }

    /// A second copy of the app: makes a change, waits until it is kept, and dies.
    private static func crash(_ app: AppDelegate, _ folder: URL) async {
        app.start(folder, shows: false)
        let m = app.documents[0].model
        m.begin(.flat, date: "")
        m.add(.surge)
        try? await Task.sleep(for: .seconds(3.5))
        kill(getpid(), SIGKILL)
    }
    private static func press(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = [], in w: NSWindow) async {
        if flags.contains(.command) {
            // As the keyboard makes it: only then macOS compares it with the menu as usual
            let k = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
            k.flags = flags.contains(.shift) ? [.maskCommand, .maskShift] : .maskCommand
            let e = NSEvent(cgEvent: k)!
            if !w.performKeyEquivalent(with: e) { _ = NSApp.mainMenu?.performKeyEquivalent(with: e) }
            return await rest()
        }
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
        NSApp.sendEvent(e)
        await rest()
    }
    /// Everything that VoiceOver finds in the window. Its buttons are pressed like VoiceOver does it.
    private static func elements(_ root: Any, _ depth: Int = 0) -> [NSObject] {
        guard depth < 60, let o = root as? NSObject else { return [] }
        return [o] + ((o.ask("accessibilityChildren") as? [Any]) ?? []).flatMap { elements($0, depth + 1) }
    }
    private static func find(_ label: String, in w: NSWindow) -> NSObject? { (w.contentView?.subviews ?? []).flatMap { elements($0) }.first { $0.ask("accessibilityLabel") as? String == label } }
    private static func push(_ label: String, in w: NSWindow) async {
        guard let b = find(label, in: w) else {
            print("     ", (w.contentView?.subviews ?? []).flatMap { elements($0) }.map { "\(type(of: $0)) \($0.ask("accessibilityLabel") as? String ?? "")" }.prefix(60))
            return say("there is a button “\(label)”", false)
        }
        _ = b.perform(NSSelectorFromString("accessibilityPerformPress"))
        await rest(0.12)
    }

    private static func all(_ app: AppDelegate, _ folder: URL) async {
        // The crash runs beside the other checks
        let crashFolder = folder.appendingPathComponent("crash"), child = Process()
        child.executableURL = Bundle.main.executableURL
        child.environment = ProcessInfo.processInfo.environment.merging(["NOVRIN_SELFTEST": crashFolder.path, "NOVRIN_CRASH": "1"]) { $1 }
        try? child.run()

        // SwiftUI makes its list of buttons only when something like VoiceOver asks
        _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface")
        app.start(folder.appendingPathComponent("data"), shows: false)
        let d = app.documents[0], m = d.model, w = d.window
        w.setFrameAutosaveName("")
        w.setContentSize(NSSize(width: 1360, height: 850))
        w.alphaValue = 0
        // The real mouse passes over it while somebody works on this Mac
        w.ignoresMouseEvents = true
        w.orderFrontRegardless()
        w.makeKey()
        await rest(0.4)
        d.keeper.pause = 0.3

        // Start
        say("the app begins with its templates", m.showsStart && d.holder.canvas == nil)
        await push("Empty, DIN rail. 2 rows of 12 modules, three phases", in: w)
        await expect("a template opens the board") { !m.showsStart && d.holder.canvas?.window != nil }
        guard let c = d.holder.canvas else { return }
        d.ready()
        func at(_ p: CGPoint) -> CGPoint { c.convert(p, to: nil) }
        /// Through the canvas' own mouse handling: macOS ignores made-up events in a window that is not in front
        func mouse(_ kind: NSEvent.EventType, _ p: CGPoint, clicks: Int = 1) {
            let e = NSEvent.mouseEvent(with: kind, location: at(p), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
            switch kind { case .leftMouseDown: c.mouseDown(with: e); case .leftMouseUp: c.mouseUp(with: e); default: c.mouseDragged(with: e) }
        }
        /// The middle of a device or of a place, in the view
        func middle(_ d: Device, _ place: Place? = nil) -> CGPoint { let r = Picture(m.project).rect(d, at: place ?? d.place!); return c.toView(CGPoint(x: r.midX, y: r.midY)) }
        func click(_ p: CGPoint, clicks: Int = 1) async { mouse(.leftMouseDown, p, clicks: clicks); mouse(.leftMouseUp, p, clicks: clicks); await rest() }
        func pull(_ a: CGPoint, _ b: CGPoint) async { mouse(.leftMouseDown, a); for i in 1...5 { mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * Double(i) / 5, y: a.y + (b.y - a.y) * Double(i) / 5)); await rest(0.01) }; mouse(.leftMouseUp, b); await rest() }
        func named(_ n: String) -> Device { m.project.devices.first { $0.name == n }! }

        // Devices
        await push("Add Main switch, 4 poles", in: w); await push("Add RCD, 4 poles", in: w)
        for _ in 0..<3 { await push("Add Breaker, 1 pole", in: w) }
        say("the library puts devices side by side", m.project.devices.compactMap(\.place) == [0, 8, 16, 18, 20].map { .rail(row: 0, at: $0) } && m.project.circuits.map(\.number) == ["1", "2", "3"])
        await pull(middle(named("F1")), middle(named("F1"), .rail(row: 1, at: 4)))
        say("a device is dragged to another row", named("F1").place == .rail(row: 1, at: 4) && m.pickedDevice == named("F1").id)
        await pull(middle(named("F2")), middle(named("Q1")))
        say("it never lands on another one", m.project.problem == nil && named("Q1").place == .rail(row: 0, at: 0))
        await press(6, "z", .command, in: w)
        await pull(middle(named("F3")), CGPoint(x: c.bounds.midX, y: c.trayRect.midY))
        say("the tray takes a device off", named("F3").place == nil && m.tray.count == 1)
        let r = c.trayRects()[0].1
        await pull(CGPoint(x: r.midX, y: r.midY), middle(named("F3"), .rail(row: 1, at: 8)))
        say("and gives it back", named("F3").place == .rail(row: 1, at: 8))
        await press(124, String(UnicodeScalar(NSRightArrowFunctionKey)!), [.function, .numericPad], in: w)
        say("arrow keys move by half a module", named("F3").place == .rail(row: 1, at: 9))
        await press(2, "d", .command, in: w)
        say("⌘D duplicates, with a circuit", m.project.devices.count == 6 && m.project.circuits.count == 4)
        await press(51, "\u{7F}", in: w)
        say("⌫ deletes, and an empty circuit with it", m.project.devices.count == 5 && m.project.circuits.count == 3)
        for _ in 0..<2 { await press(6, "z", .command, in: w) }
        say("⌘Z takes both back", m.project.devices.count == 5)
        await press(6, "z", [.command, .shift], in: w)
        say("⇧⌘Z does it again", m.project.devices.count == 6)
        await press(6, "z", .command, in: w)
        // As a drag from the library does it
        m.hold(new: .rcbo, poles: 2)
        c.carryNew(fromWindow: at(middle(named("F1"), .rail(row: 1, at: 14))))
        m.letGo()
        say("a new device is dragged from the library", m.device?.kind == .rcbo && m.device.map { if case .rail(1, _)? = $0.place { true } else { false } } == true)
        await press(6, "z", .command, in: w)

        // Fields
        func write(_ s: String) async { (w.firstResponder as? NSTextView)?.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)); await rest() }
        func focus(_ label: String) async {
            d.holder.focus()
            await rest()
            // The side has the field first, or the table when it is there
            func fields(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { [$0] } ?? [] + v.subviews.flatMap(fields) }
            guard let v = w.contentView, let f = fields(v).first(where: { $0.accessibilityLabel() == label }) else { return say("there is a field “\(label)”", false) }
            w.makeFirstResponder(f)
            f.currentEditor()?.selectAll(nil)
            await rest()
        }
        await click(middle(named("F1")), clicks: 2)
        await expect("a double click goes to the name of the circuit") { w.firstResponder is NSTextView }
        await write("Kitchen")
        let first = m.project.circuits[0].id
        say("the name is there while typing", m.project.circuit(first)?.name == "Kitchen")
        await press(51, "\u{7F}", in: w)
        say("⌫ belongs to the field", m.project.circuit(first)?.name == "Kitche" && m.project.devices.count == 5)
        await focus("Load"); await write("3.5 kW")
        say("a load with its unit", m.project.circuit(first)?.load == Load(3500))
        await focus("Load"); await write("1,500")
        say("two readings are refused, and no part of them is taken", m.project.circuit(first)?.load == Load(3500))
        await focus("Rating"); await write("16")
        await focus("Cable size"); await write("2.5")
        say("rating and cable size", named("F1").rating == 16 && m.project.circuit(first)?.cable == "2.5 mm²")
        // Return can come before the window was drawn again, as on a busy Mac: the keys then follow each other without a pause
        func atOnce(_ all: [String], return end: Bool = true) async {
            guard let v = w.firstResponder as? NSTextView else { return say("a field is being typed in", false) }
            for s in all { v.selectAll(nil); v.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
            if end { NSApp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!) }
            await rest(0.3)
        }
        func shown() -> String { (w.firstResponder as? NSTextView)?.string ?? "" }
        await focus("Rating"); await atOnce(["20"])
        say("a new rating stays when Return follows at once", named("F1").rating == 20)
        say("and the field shows it", shown() == "20")
        await focus("Rating"); await atOnce(["10", "25", "16"])
        say("the last of several quick ones counts", named("F1").rating == 16 && shown() == "16")
        await focus("Rating"); await atOnce(["32"], return: false); await atOnce(["16"])
        say("and so does the old one, typed again", named("F1").rating == 16)
        await focus("Rating"); await atOnce(["nonsense"])
        say("what cannot be read leaves the rating as it was", named("F1").rating == 16 && shown() == "16")
        await focus("Load"); await atOnce(["2 kW"])
        say("a new load stays as well", m.project.circuit(first)?.load == Load(2000))
        await focus("Load"); await atOnce(["3.5 kW"])
        say("and the one before, typed again", m.project.circuit(first)?.load == Load(3500))
        // The first one is in the library: the width of an own device, which is not in the board yet
        let before = m.project
        await focus("Width"); await atOnce(["12"])
        say("the width for an own device stays", shown() == "12" && m.project == before)
        await atOnce(["2"])
        await expect("the check runs by itself: no phase yet") { m.isChecked && m.findings.contains { $0.rule == .noPhase && $0.target == .circuit(first) } }
        m.change(first, "Phase", circuit: { $0.lines = .l1 })
        // 3500 W / (230 V × 0.8) = 19.02 A
        await expect("more than the breaker is a mistake") { m.isChecked && m.findings.contains { $0.rule == .overload && $0.text.contains("19") } }
        d.holder.focus()
        await click(middle(named("F2")))
        await focus("Name")
        say("another device has its own fields", (w.firstResponder as? NSTextView)?.string == "F2")
        d.holder.focus()

        // The same in the table
        await press(19, "2", .command, in: w)
        await expect("⌘2 shows the table") { m.page == .circuits }
        await push("Add Circuit", in: w)
        say("a new line has a breaker", m.project.circuits.count == 4 && m.circuit?.breaker != nil && m.project.problem == nil)
        await rest(0.2)
        await write("Garden")
        say("and its name can be typed at once", m.circuit?.name == "Garden")
        w.makeFirstResponder(nil)
        await push("Number in Order", in: w)
        say("numbers follow the board", Set(m.project.circuits.map(\.number)) == ["1", "2", "3", "4"] && m.project.circuits.map(\.name).contains("Garden"))

        // Keys in a panel are not for the board
        m.page = .board
        await rest(0.2)
        d.holder.focus()
        m.pick(device: named("F1").id)
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: .titled, backing: .buffered, defer: false), field = NSTextField(frame: NSRect(x: 10, y: 10, width: 180, height: 24)), whole = m.project
        panel.alphaValue = 0
        panel.contentView?.addSubview(field)
        w.beginSheet(panel) { _ in }
        panel.makeKey()
        panel.makeFirstResponder(field)
        await press(46, "m", in: panel); await press(51, "\u{7F}", in: panel)
        say("keys in a panel stay there", m.project == whole)
        w.endSheet(panel)
        panel.orderOut(nil)
        w.makeKey()

        // Saving
        let file = folder.appendingPathComponent("Test.npanel")
        await expect("without a file it is kept in the app's folder") { !d.keeper.isWaiting && FileManager.default.fileExists(atPath: folder.path + "/data/Recovery/" + d.keeper.slot + ".npanel") }
        d.ask = { _ in .alertSecondButtonReturn }
        say("closing asks, and Cancel stays", !d.mayClose())
        d.askPlace = { _ in file }
        await press(1, "s", .command, in: w)
        func isSaved(_ f: URL) -> Bool { (try? Store.load(f).0).map { FileFormat.same($0, m.project) } == true && !d.keeper.hasUnsaved }
        say("⌘S saves", isSaved(file))
        say("the kept copy is gone", !FileManager.default.fileExists(atPath: folder.path + "/data/Recovery/" + d.keeper.slot + ".npanel"))
        m.add(.relay)
        await expect("changes go into the file by themselves") { isSaved(file) }
        let foreign = Data("something else".utf8)
        try? foreign.write(to: file)
        m.add(.relay)
        await expect("a file changed by something else is not written over") { d.keeper.problem?.kind == .changedOutside }
        say("it is as it was", (try? Data(contentsOf: file)) == foreign)
        let second = folder.appendingPathComponent("Second.npanel")
        d.askPlace = { _ in second }
        say("saving under a new name works", d.saveAs() && d.keeper.problem == nil && d.keeper.name == "Second")

        // Files that must not be opened
        for (name, text, kind) in [("Newer", "{\"format\":\"novrin-panel\",\"version\":2}", Trouble.Kind.newer), ("Damaged", "{\"format\":\"novrin-panel\",\"ver", .damaged)] {
            let f = folder.appendingPathComponent(name + ".npanel")
            try? Data(text.utf8).write(to: f)
            let n = app.documents.count
            say("\(name): not opened, not touched", app.open(f, shows: false)?.kind == kind && app.documents.count == n && (try? Data(contentsOf: f)) == Data(text.utf8))
        }
        say("the same file is not opened twice", app.open(second, shows: false) == nil && app.documents.count == 1)

        // Paper, lists
        let e = app.open(PanelModel(Template.solar.project), proposal: "Solar", shows: false)
        for (kind, name) in [(DocumentWindow.Kind.pdf, "a.pdf"), (.circuits, "c.csv"), (.parts, "p.csv")] { let f = folder.appendingPathComponent(name); e.askPlace = { _ in f }; e.export(kind) }
        let pdf = PDFDocument(url: folder.appendingPathComponent("a.pdf")), words = pdf?.string ?? ""
        say("the PDF has everything and the caution", (pdf?.pageCount ?? 0) >= 8 && ["Inverter", "RCD1", "qualified electrician"].allSatisfy(words.contains))
        func text(_ n: String) -> String { (try? String(contentsOf: folder.appendingPathComponent(n), encoding: .utf8)) ?? "" }
        say("the lists have circuits and parts", text("c.csv").contains("Dishwasher") && text("p.csv").contains("Surge protection"))
        let paper = folder.appendingPathComponent("printed.pdf"), info = NSPrintInfo(dictionary: [.jobDisposition: NSPrintInfo.JobDisposition.save, .jobSavingURL: paper])
        if let op = e.printing(info) { op.showsPrintPanel = false; op.showsProgressPanel = false; op.run() }
        let printed = PDFDocument(url: paper)
        say("printing gives the same pages", printed?.pageCount == pdf?.pageCount)
        // The text of the ruler page must be as wide on the printed page as in the PDF
        func width(_ p: PDFDocument?) -> Double? { p?.findString("Measure on the paper", withOptions: []).first.flatMap { s in s.pages.first.map { p in let b = s.bounds(for: p); return max(b.width, b.height) } } }
        let a = width(pdf), b = width(printed)
        say("and labels in their true size", a != nil && b != nil && abs(a! - b!) < 0.002 * a!)
        if a == nil || b == nil || abs(a! - b!) >= 0.002 * a! { print("     ", a as Any, b as Any) }
        e.ask = { _ in .alertThirdButtonReturn }
        e.window.performClose(nil)
        await expect("a window that nobody changed closes") { app.documents.count == 1 }

        // After the crash
        await expect("the second copy has died", within: 15) { !child.isRunning }
        let after = AppDelegate()
        after.start(crashFolder, shows: false)
        let found = after.documents.first
        say("after a crash the board is there again", after.documents.count == 1 && found?.model.project.devices.contains { $0.kind == .surge } == true && found?.model.project.circuits.count == 6 && found?.keeper.hasUnsaved == true && found?.keeper.url == nil)
    }
}
extension NSObject {
    fileprivate func ask(_ key: String) -> Any? { responds(to: NSSelectorFromString(key)) ? perform(NSSelectorFromString(key))?.takeUnretainedValue() : nil }
}
#endif
