import Foundation

/// Changes that touch more than one value. Each leaves the project as `problem` wants it, and says what it did beyond what was asked.
extension Project {
    // MARK: New things

    func freeName(_ prefix: String, among names: [String]) -> String {
        guard !prefix.isEmpty else { return "" }
        let used = Set(names.map { $0.lowercased() })
        return (1...).lazy.map { "\(prefix)\($0)" }.first { !used.contains($0.lowercased()) }!
    }
    public var freeNumber: String { freeName("#", among: circuits.map { "#" + $0.number.trimmingCharacters(in: .whitespaces) }).replacingOccurrences(of: "#", with: "") }

    /// A new device with a free name. Rating and curve are those of the last one of its kind, never invented.
    public func newDevice(_ kind: Device.Kind, poles: Int = 1, width: Int? = nil) -> Device {
        var d = Device(id: nextID, kind: kind, poles: poles, width: width)
        d.name = freeName(kind.prefix, among: devices.map(\.name))
        if let like = devices.last(where: { $0.kind == kind && $0.poles == poles }) {
            (d.rating, d.curve, d.leakage, d.leakageType) = (like.rating, like.curve, like.leakage, like.leakageType)
            if width == nil { d.width = like.width }
        }
        return d
    }
    /// Puts it there, or in the first free place when `place` is nil, or in the tray when there is none.
    /// A breaker gets a circuit with the next number.
    @discardableResult public mutating func add(_ device: Device, at place: Place? = nil) -> String {
        var d = device
        d.place = place.flatMap { fits(d, at: $0) ? $0 : nil } ?? firstFree(d)
        devices.append(d)
        if d.kind == .breaker || d.kind == .rcbo {
            var c = Circuit(id: nextID)
            c.number = freeNumber
            c.breaker = d.id
            circuits.append(c)
        }
        return d.place == nil ? "There is no free space for \(title(d)). It lies in the tray below the board." : ""
    }
    /// A new line in the table, with a breaker of its own.
    @discardableResult public mutating func addCircuit() -> (id: Int, said: String) {
        let said = add(newDevice(.breaker, poles: circuits.last.flatMap { device($0.breaker) }.map { $0.kind == .breaker ? $0.poles : 1 } ?? 1))
        return (circuits.last!.id, said)
    }
    @discardableResult public mutating func duplicate(device id: Int) -> (id: Int, said: String)? {
        guard let old = device(id) else { return nil }
        var d = Device(id: nextID, kind: old.kind, poles: old.poles, width: old.width)
        (d.rating, d.curve, d.leakage, d.leakageType, d.text, d.order) = (old.rating, old.curve, old.leakage, old.leakageType, old.text, old.order)
        d.name = freeName(old.kind.prefix, among: devices.map(\.name))
        let near: Place? = switch old.place { case .rail(let row, let at)?: nearest(d, row: row, at: Double(at + old.width)); case .space(let s)?: nearest(d, space: s); default: nil }
        let said = add(d, at: near)
        guard let c = circuit(behind: id) else { return (d.id, said) }
        // The copy has all but number and phase
        var new = Circuit(id: circuit(behind: d.id)?.id ?? nextID)
        (new.name, new.room, new.notes, new.role, new.lines) = (c.name, c.room, c.notes, c.role, c.lines)
        (new.cableType, new.cable, new.allowed, new.load, new.powerFactor, new.diversity, new.voltage, new.rcd) = (c.cableType, c.cable, c.allowed, c.load, c.powerFactor, c.diversity, c.voltage, c.rcd)
        new.breaker = d.id
        if let i = circuits.firstIndex(where: { $0.breaker == d.id }) { new.number = circuits[i].number; circuits[i] = new } else { new.number = freeNumber; circuits.append(new) }
        return (d.id, said)
    }

    // MARK: Taking away

    /// The circuit of a breaker stays, unless nothing was typed for it.
    @discardableResult public mutating func delete(device id: Int) -> String {
        guard let d = device(id) else { return "" }
        var said: [String] = []
        if let c = circuit(behind: id) {
            if c.isEmpty { circuits.removeAll { $0.id == c.id } } else {
                said.append("\(title(c)) is still in the table, without a breaker.")
                circuits[circuits.firstIndex { $0.id == c.id }!].breaker = nil
            }
        }
        let behind = circuits(behindRCD: id).count
        if behind > 0 {
            said.append("\(behind == 1 ? "1 circuit has" : "\(behind) circuits have") no RCD now, because \(title(d)) is gone.")
            for i in circuits.indices where circuits[i].rcd == id { circuits[i].rcd = nil }
        }
        devices.removeAll { $0.id == id }
        return said.joined(separator: " ")
    }
    /// Takes the breaker along.
    @discardableResult public mutating func delete(circuit id: Int) -> String {
        guard let c = circuit(id) else { return "" }
        let d = device(c.breaker)
        circuits.removeAll { $0.id == id }
        devices.removeAll { $0.id == c.breaker }
        return d.map { "\($0.name.isEmpty ? "Its breaker" : "Its breaker \($0.name)") is deleted too." } ?? ""
    }

    // MARK: Changing

    /// Changes a device. When it no longer fits where it is, it goes to the nearest free place, or to the tray.
    @discardableResult public mutating func change(device id: Int, _ change: (inout Device) -> Void) -> String {
        guard let i = devices.firstIndex(where: { $0.id == id }) else { return "" }
        let old = devices[i]
        var d = old
        change(&d)
        if d.kind != old.kind || d.poles != old.poles, d.width == old.width { d.width = Device.usualWidth(d.kind, d.poles) }
        if !d.kind.hasRating { d.rating = nil }
        if !d.kind.hasCurve { d.curve = nil }
        if !d.kind.hasLeakage { d.leakage = nil; d.leakageType = nil }
        devices[i] = d
        var said = ""
        if let place = d.place, size(d) != size(old) || d.kind != old.kind, !fits(d, at: place) {
            let near: Place? = switch place { case .rail(let row, let at): nearest(d, row: row, at: Double(at)); case .space(let s): nearest(d, space: s); case .main: nil }
            devices[i].place = near ?? firstFree(d)
            said = devices[i].place == nil ? "\(title(d)) does not fit any more. It lies in the tray below the board." : "\(title(d)) was moved, because it did not fit there any more."
        }
        if d.kind != old.kind {
            if !d.kind.feedsCircuit, let c = circuits.firstIndex(where: { $0.breaker == id }) { circuits[c].breaker = nil; said += " \(title(circuits[c])) has no breaker now." }
            let behind = circuits(behindRCD: id).count
            if d.kind != .rcd, behind > 0 {
                said += " \(behind == 1 ? "1 circuit has" : "\(behind) circuits have") no RCD now."
                for c in circuits.indices where circuits[c].rcd == id { circuits[c].rcd = nil }
            }
        }
        return said.trimmingCharacters(in: .whitespaces)
    }
    /// Changes the board and finds a place for everything that no longer has one.
    @discardableResult public mutating func change(board change: (inout Board) -> Void) -> String {
        let old = board
        change(&board)
        guard board != old, Board.rowsRange.contains(board.rows), Board.modulesRange.contains(board.modules), Board.spacesRange.contains(board.spaces) else { return "" }
        if board.kind != old.kind, old.kind == .spaces {
            // What the spaces have said about number and phase is kept as typed values
            var was = self
            was.board = old
            for (i, c) in circuits.enumerated() {
                let n = was.number(c), l = was.lines(c)
                if !n.isEmpty { circuits[i].number = n }
                if !l.isEmpty { circuits[i].lines = l }
            }
        }
        func order(_ d: Device) -> Int { switch d.place { case .main?: -1; case .rail(let row, let at)?: row * 1000 + at; case .space(let s)?: s; case nil: Int.max } }
        var lost = devices.filter { d in d.place.map { board.kind != old.kind || cells(d, at: $0) == nil } ?? false }.sorted { (order($0), $0.id) < (order($1), $1.id) }
        // Those with the most poles first, so that they find room
        if board.kind == .spaces { lost = lost.filter { $0.kind == .main } + lost.filter { $0.kind != .main } }
        for d in lost { devices[devices.firstIndex { $0.id == d.id }!].place = nil }
        var tray = 0
        for d in lost { let p = firstFree(d); if p == nil { tray += 1 }; devices[devices.firstIndex { $0.id == d.id }!].place = p }
        guard !lost.isEmpty else { return "" }
        return (lost.count == 1 ? "1 device has a new place." : "\(lost.count) devices have a new place.") + (tray > 0 ? " \(tray) of them \(tray == 1 ? "does" : "do") not fit and \(tray == 1 ? "lies" : "lie") in the tray." : "")
    }
    @discardableResult public mutating func change(system new: Supply.System) -> String {
        guard new != supply.system else { return "" }
        let old = supply.system, volts = (supply.lineToNeutral, supply.lineToLine)
        supply.system = new
        switch new {
        case .one: break
        case .two: (supply.lineToNeutral, supply.lineToLine) = (120, 240)
        case .three: supply.lineToLine = supply.lineToNeutral == 230 ? 400 : (supply.lineToNeutral * 3.0.squareRoot()).rounded()
        }
        var said = volts == (supply.lineToNeutral, supply.lineToLine) ? "" : "The voltages are now \(Numbers.plain(supply.lineToNeutral)) V and \(Numbers.plain(supply.lineToLine)) V. Change them if yours are others. "
        var n = 0
        for i in circuits.indices where circuits[i].role != .dc {
            // With one line there is nothing to choose, so L1 says nothing about the phase among several
            if old == .one { circuits[i].lines = []; n += 1 }
            else if !new.lines.isSuperset(of: circuits[i].lines) { circuits[i].lines = new == .one ? .l1 : []; n += 1 }
        }
        // A DC circuit has none, but what is written there must be possible
        for i in circuits.indices where circuits[i].role == .dc && (old == .one || !new.lines.isSuperset(of: circuits[i].lines)) { circuits[i].lines = [] }
        if n > 0, board.kind == .rail {
            let who = n == 1 ? "1 circuit" : "\(n) circuits"
            said += new == .one ? "\(who) had another phase and \(n == 1 ? "is" : "are") on the only one now." : old == .one ? "Choose the phase of \(who)." : "\(who) \(n == 1 ? "needs" : "need") a new phase, because L3 is gone."
        }
        return said.trimmingCharacters(in: .whitespaces)
    }
    /// Pushes everything in a row to the left.
    public mutating func closeGaps(row: Int) {
        var at = 0
        for d in inRow(row) { devices[devices.firstIndex { $0.id == d.id }!].place = .rail(row: row, at: at); at += d.width }
    }
    /// 1, 2, 3 … in the order of the board, from the upper left; circuits that are not on the board come after.
    public mutating func renumber() {
        guard board.kind == .rail else { return }
        var ids = (0..<board.rows).flatMap(inRow).compactMap { circuit(behind: $0.id)?.id }
        let there = Set(ids)
        ids += circuits.filter { !there.contains($0.id) }.map(\.id)
        for (n, id) in ids.enumerated() { circuits[circuits.firstIndex { $0.id == id }!].number = "\(n + 1)" }
    }
    /// Gives a circuit this breaker. One that had it loses it.
    @discardableResult public mutating func connect(circuit id: Int, breaker: Int?) -> String {
        guard let i = circuits.firstIndex(where: { $0.id == id }) else { return "" }
        var said = ""
        if let breaker, let j = circuits.firstIndex(where: { $0.breaker == breaker && $0.id != id }) {
            circuits[j].breaker = nil
            if circuits[j].isEmpty { let gone = circuits[j].id; circuits.removeAll { $0.id == gone }; return connect(circuit: id, breaker: breaker) }
            said = "\(title(circuits[j])) has no breaker now."
        }
        circuits[i].breaker = breaker
        return said
    }
    /// Sets the allowed current of a size, or takes it away.
    public mutating func setAllowed(_ size: String, _ amps: Double?) {
        cables.removeAll { $0.size == size }
        if let amps { cables.append(CableLimit(size, amps)) }
        cables.sort { $0.size.compare($1.size, options: .numeric) == .orderedAscending }
    }
}
