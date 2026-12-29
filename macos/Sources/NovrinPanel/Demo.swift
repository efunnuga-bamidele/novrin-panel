#if DEBUG
import AppKit
import NovrinKit
import NovrinUI
import PanelCore

/// Invented boards for pictures, trials and tests, in folders of their own.
@MainActor enum Demo {
    /// The house, with a few things that are wrong.
    static func house() -> Project {
        var p = Template.house.project
        p.titleBlock.title = "Example house"; p.titleBlock.number = "DB-1"; p.titleBlock.place = "Example Street 1"; p.titleBlock.date = "2026-12-29"; p.titleBlock.revision = "A"
        p.setAllowed("2.5 mm²", 20)
        let own = p.newDevice(.own, width: 3)
        p.add(own)
        p.change(device: own.id) { $0.text = "Door bell" }
        return p
    }
    static func wrong() -> Project {
        var p = house()
        let c = p.circuits.filter { $0.role == .load }
        for (i, x) in p.circuits.enumerated() {
            if x.id == c[2].id { p.circuits[i].load = Load(6000); p.circuits[i].name = "Sockets for a very long name that never fits on a label of one module" }
            if x.id == c[3].id { p.circuits[i].number = p.circuits[i - 1].number }
            if x.id == c[4].id { p.circuits[i].cable = nil }
        }
        if let d = c[5].breaker, let i = p.devices.firstIndex(where: { $0.id == d }) { p.devices[i].place = nil }
        return p
    }
    static func american() -> Project {
        var p = Template.american.project
        p.add(p.newDevice(.main, poles: 2)); p.change(device: p.devices[0].id) { $0.rating = 100 }
        for (name, poles, amps, load) in [("Dryer", 2, 30.0, 4800.0), ("Lights upstairs", 1, 15, 900), ("Kitchen counter", 1, 20, 1500), ("Range", 2, 40, 7200), ("Bath", 1, 20, 1200), ("Garage", 1, 20, 700), ("Fridge", 1, 20, 400)] {
            var d = p.newDevice(.breaker, poles: poles); d.rating = amps; d.curve = nil
            p.add(d)
            let i = p.circuits.count - 1
            p.circuits[i].name = name; p.circuits[i].load = Load(load); p.circuits[i].cable = amps > 20 ? "10 AWG" : "12 AWG"
        }
        return p
    }

    static func runIfAsked(_ app: AppDelegate) -> Bool {
        let e = ProcessInfo.processInfo.environment
        if let path = e["NOVRIN_SELFTEST"] { SelfTest.run(app, URL(fileURLWithPath: path, isDirectory: true)); return true }
        guard e["NOVRIN_DEMO"] != nil || e["NOVRIN_SNAPSHOT"] != nil else { return false }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-panel-demo-\(getpid())"), scene = e["NOVRIN_SCENE"] ?? ""
        app.start(folder, shows: false)
        let project = switch scene { case "american": american(); case "checks", "tray", "mistakes": wrong(); case "solar": Template.solar.project; default: house() }
        let d = scene == "start" ? app.documents[0] : app.open(PanelModel(project), proposal: "Example house", shows: e["NOVRIN_SNAPSHOT"] == nil)
        if scene != "start" { app.documents.first?.window.close() }
        if let path = e["NOVRIN_SNAPSHOT"] { Task { await snapshot(d, path, e, folder); try? FileManager.default.removeItem(at: folder); exit(0) } }
        return true
    }
    /// `NOVRIN_SCENE`: `start`, `board`, `american`, `solar`, `tray`, `drag`, `circuits`, `mistakes`, `loads`, `offer`, `print`, `strips`, `warnings`, `checks`, `settings`, `rcd` or `problem`;
    /// `NOVRIN_SIZE`: `1400x900` or `smallest`; `NOVRIN_LOOK`: `light` or `dark`.
    private static func snapshot(_ d: DocumentWindow, _ path: String, _ e: [String: String], _ folder: URL) async {
        let w = d.window, m = d.model
        if let look = e["NOVRIN_LOOK"] { NSApp.appearance = NSAppearance(named: look == "light" ? .aqua : .darkAqua) }
        w.setFrameAutosaveName("")
        let size = e["NOVRIN_SIZE"] == "smallest" ? [w.contentMinSize.width, w.contentMinSize.height] : (e["NOVRIN_SIZE"] ?? "1360x850").split(separator: "x").compactMap { Double($0) }
        w.setContentSize(NSSize(width: size[0], height: size[1]))
        w.alphaValue = 0
        w.ignoresMouseEvents = true
        w.orderFrontRegardless()
        d.ready()
        try? await Task.sleep(for: .seconds(0.7))
        let circuits = m.project.sortedCircuits
        switch e["NOVRIN_SCENE"] {
        case "start": break
        case "drag": m.hold(new: .breaker, poles: 3); m.carry(to: CGPoint(x: 190, y: 270))
        case "circuits", "mistakes": m.page = .circuits; m.pick(circuit: circuits[3].id)
        case "loads": m.page = .loads
        case "offer":
            m.edit("x") { p in for i in p.circuits.indices where p.circuits[i].lines.count == 1 { p.circuits[i].lines = .l1 } }
            m.page = .loads; m.makeOffer()
        case "print": m.page = .print; m.paperKind = .board
        case "strips": m.page = .print; m.paperKind = .strips
        case "warnings": m.page = .print; m.paperKind = .warnings
        case "checks": m.tab = .checks
        case "settings": m.tab = .board
        case "rcd": m.pick(device: m.project.devices.first { $0.kind == .rcd }?.id)
        case "problem":
            let f = folder.appendingPathComponent("Example house.npanel")
            d.keeper.save(as: f)
            try? Data("changed".utf8).write(to: f)
            m.edit("x") { $0.titleBlock.revision = "B" }
            d.keeper.saveNow()
        default: m.pick(circuit: circuits.first { $0.name == "Cooker" }?.id ?? circuits.first?.id)
        }
        try? await Task.sleep(for: .seconds(1.4))
        write(w, to: path)
    }
    static func write(_ window: NSWindow, to path: String) {
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
