import Foundation

extension Project {
    public static let mostDevices = 1500, mostCircuits = 1000, mostCables = 60
    static let voltRange = 1.0...2000.0, ratingRange = 0.1...10_000.0, leakageRange = 1.0...100_000.0, partRange = 0.01...1.0, mostLoad = 10_000_000.0, mostAmps = 10_000.0

    /// What must always hold, in words, or nil when it does. Every edit and every file goes through this.
    public var problem: String? {
        func bad(_ v: Double?, _ r: ClosedRange<Double>) -> Bool { v.map { !($0.isFinite && r.contains($0)) } ?? false }
        /// Too long, or with characters that the file does not take
        func badText(_ s: String, _ most: Int = Texts.longest) -> Bool {
            let u = s.utf8
            if u.count <= most, u.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) { return false }
            return s.unicodeScalars.count > most || (most == Texts.longest ? Texts.line(s) : Texts.note(s)) != s
        }

        // Board and supply
        if !Board.rowsRange.contains(board.rows) || !Board.modulesRange.contains(board.modules) || bad(board.pitch, Board.pitchRange) { return "The size of the board is not possible." }
        if !Board.spacesRange.contains(board.spaces) || board.spaces % 2 != 0 { return "The number of spaces has to be even, from 2 to 84." }
        if bad(supply.lineToNeutral, Self.voltRange) || bad(supply.lineToLine, Self.voltRange) { return "A voltage is out of range." }
        if bad(supply.powerFactor, Self.partRange) || bad(supply.diversity, Self.partRange) || bad(supply.unevenLimit, Self.partRange) { return "A factor of the supply is out of range." }
        if bad(labels.moduleWidth, LabelSettings.moduleRange) || bad(labels.height, LabelSettings.heightRange) || bad(labels.spaceWidth, LabelSettings.spaceWidthRange) || bad(labels.warningWidth, LabelSettings.warningWidthRange) || bad(labels.warningHeight, LabelSettings.warningHeightRange) { return "A size of the labels is out of range." }
        if labels.warnings.count > LabelSettings.mostWarnings || labels.warnings.contains(where: { badText($0) }) { return "There are too many warning labels, or one is too long." }
        if TitleBlock.fields.contains(where: { badText(titleBlock[keyPath: $0.path]) }) { return "A text in the title block is too long or has hidden characters." }
        if cables.count > Self.mostCables { return "There are too many cable sizes." }
        if Set(cables.map(\.size)).count != cables.count { return "A cable size is listed twice." }
        for c in cables where CableSize.read(c.size, american: false).value != c.size || bad(c.allowed, Self.ratingRange) { return "The allowed current of “\(c.size.prefix(30))” is not right." }

        // Devices
        if devices.count > Self.mostDevices { return "More than \(Self.mostDevices) devices are not possible." }
        if circuits.count > Self.mostCircuits { return "More than \(Self.mostCircuits) circuits are not possible." }
        var ids = Set<Int>(), taken = Set<Cell>(), byID: [Int: Device] = [:]
        for d in devices {
            guard d.id > 0, d.id <= Self.largestID, ids.insert(d.id).inserted else { return "Two things have the same id \(d.id)." }
            byID[d.id] = d
            let title = "Device “\(d.name.isEmpty ? d.kind.title : String(d.name.prefix(40)))”"
            if !(1...4).contains(d.poles) || !Device.widthRange.contains(d.width) { return "\(title) has a size that is not possible." }
            if bad(d.rating, Self.ratingRange) || bad(d.leakage, Self.leakageRange) { return "\(title) has a rating that is not possible." }
            if (d.rating != nil && !d.kind.hasRating) || (d.curve != nil && !d.kind.hasCurve) || ((d.leakage != nil || d.leakageType != nil) && !d.kind.hasLeakage) { return "\(title) has a value that its kind does not have." }
            if badText(d.name) || badText(d.text) || badText(d.order) { return "\(title) has a text that is too long or has hidden characters." }
            guard let place = d.place else { continue }
            guard let cells = cells(d, at: place) else { return "\(title) is outside the board." }
            for c in cells where !taken.insert(c).inserted { return "\(title) lies on another device." }
        }

        // Circuits
        var fed = Set<Int>()
        for c in circuits {
            guard c.id > 0, c.id <= Self.largestID, ids.insert(c.id).inserted else { return "Two things have the same id \(c.id)." }
            let title = "Circuit “\((c.number.isEmpty ? c.name : c.number).prefix(40))”"
            if badText(c.number) || badText(c.name) || badText(c.room) || badText(c.cableType) || badText(c.notes, Texts.longestNote) { return "\(title) has a text that is too long or has hidden characters." }
            if let b = c.breaker {
                guard byID[b]?.kind.feedsCircuit == true else { return "\(title) has a breaker that is not there." }
                guard fed.insert(b).inserted else { return "\(title) has a breaker that already has a circuit." }
            }
            if let r = c.rcd, byID[r]?.kind != .rcd { return "\(title) has an RCD that is not there." }
            if !supply.system.lines.isSuperset(of: c.lines) { return "\(title) is on a phase that the supply does not have." }
            if let s = c.cable, CableSize.read(s, american: false).value != s { return "\(title) has a cable size that is not possible." }
            if let l = c.load, !l.value.isFinite || l.value < 0 || l.value > (l.unit == .A ? Self.mostAmps : Self.mostLoad) { return "\(title) has a load that is not possible." }
            if bad(c.allowed, Self.ratingRange) || bad(c.powerFactor, Self.partRange) || bad(c.diversity, Self.partRange) || bad(c.voltage, Self.voltRange) { return "\(title) has a value that is out of range." }
        }
        return nil
    }
}
