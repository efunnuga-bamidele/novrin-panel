import AppKit
import PanelCore

/// Everything in the menu bar that belongs to the board. The File menu is made in main.swift.
enum Command: Int, CaseIterable {
    case addCircuit = 1, duplicate, delete, takeOff, closeGaps, renumber, spread
    case board, circuits, loads, print, selected, settings, checks, zoomIn, zoomOut, fit, goBack

    private var look: (String, String, NSEvent.ModifierFlags) {
        switch self {
        case .addCircuit: ("Add Circuit", "n", [.command, .shift])
        case .duplicate: ("Duplicate", "d", .command)
        case .delete: ("Delete", "\u{8}", [])
        case .takeOff: ("Take Off the Board", "\u{8}", .command)
        case .closeGaps: ("Close the Gaps in This Row", "", [])
        case .renumber: ("Number Circuits in the Order of the Board", "", [])
        case .spread: ("Spread the Circuits Better…", "", [])
        case .board: ("Board", "1", .command)
        case .circuits: ("Circuits", "2", .command)
        case .loads: ("Loads", "3", .command)
        case .print: ("Print", "4", .command)
        case .selected: ("Show Selected", "1", [.command, .option])
        case .settings: ("Show Board and Title Block", "2", [.command, .option])
        case .checks: ("Show Checks", "3", [.command, .option])
        case .zoomIn: ("Zoom In", "+", .command)
        case .zoomOut: ("Zoom Out", "-", .command)
        case .fit: ("Whole Board", "0", .command)
        case .goBack: ("Go Back to How It Was Opened", "", [])
        }
    }
    @MainActor func item() -> NSMenuItem {
        let (title, key, flags) = look, i = NSMenuItem(title: title, action: #selector(AppDelegate.command(_:)), keyEquivalent: key)
        i.keyEquivalentModifierMask = flags
        i.tag = rawValue
        return i
    }
    @MainActor static func menus() -> [NSMenuItem] {
        func menu(_ title: String, _ groups: [[Command]]) -> NSMenuItem {
            let m = NSMenu(title: title)
            for (n, g) in groups.enumerated() { if n > 0 { m.addItem(.separator()) }; g.forEach { m.addItem($0.item()) } }
            let holder = NSMenuItem()
            holder.submenu = m
            return holder
        }
        return [menu("Board", [[.addCircuit, .duplicate], [.takeOff, .delete], [.closeGaps, .renumber, .spread]]),
                menu("View", [[.board, .circuits, .loads, .print], [.selected, .settings, .checks], [.zoomIn, .zoomOut, .fit]])]
    }
    @MainActor func isPossible(_ m: PanelModel, typing: Bool) -> Bool {
        // Delete belongs to the text that is being typed
        if typing, [.delete, .takeOff, .duplicate].contains(self) { return false }
        if m.showsStart { return false }
        switch self {
        case .duplicate: return m.pickedDevice != nil
        case .takeOff: return m.device?.place != nil
        case .delete: return m.pickedDevice != nil || m.pickedCircuit != nil
        case .closeGaps: return m.pickedRow != nil
        case .renumber: return m.project.board.kind == .rail && !m.project.circuits.isEmpty
        case .zoomIn, .zoomOut, .fit: return m.page == .board
        case .goBack: return m.revision > 0 && m.canGoBack
        default: return true
        }
    }
    @MainActor func run(_ m: PanelModel, _ canvas: Canvas?) {
        switch self {
        case .addCircuit: m.addCircuit()
        case .duplicate: m.duplicate()
        case .delete: m.delete()
        case .takeOff: m.takeOff()
        case .closeGaps: m.closeGaps()
        case .renumber: m.renumber()
        case .spread: m.page = .loads; m.makeOffer()
        case .board: m.page = .board
        case .circuits: m.page = .circuits
        case .loads: m.page = .loads
        case .print: m.page = .print
        case .selected: m.tab = .selected
        case .settings: m.tab = .board
        case .checks: m.tab = .checks
        case .zoomIn: canvas?.zoom(by: 1.25)
        case .zoomOut: canvas?.zoom(by: 0.8)
        case .fit: canvas?.fit()
        case .goBack: m.goBackToOpened()
        }
    }
}
