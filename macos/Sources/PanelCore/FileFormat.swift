import Foundation

/// What went wrong, in words for the user.
public struct Trouble: Error, Equatable, LocalizedError, Sendable {
    public enum Kind: Equatable, Sendable { case damaged, newer, notOurs, changedOutside, gone, disk }
    public let kind: Kind
    public let text: String
    public init(_ kind: Kind, _ text: String) { self.kind = kind; self.text = text }
    public var errorDescription: String? { text }
}

/// The documented JSON of a project, see docs/design.md.
public enum FileFormat {
    public static let word = "novrin-panel", version = 1, ending = "npanel"
    static let largest = 8 << 20

    // MARK: Writing

    /// One object on one line. What is empty is left out.
    private struct Line {
        var fields: [String] = []
        mutating func put(_ key: String, _ s: String) { if !s.isEmpty { fields.append("\(quote(key)): \(quote(s))") } }
        mutating func put(_ key: String, _ n: Double?) { if let n { fields.append("\(quote(key)): \(number(n))") } }
        mutating func put(_ key: String, _ n: Int?) { if let n { fields.append("\(quote(key)): \(n)") } }
        mutating func put(_ key: String, _ b: Bool) { fields.append("\(quote(key)): \(b)") }
        mutating func raw(_ key: String, _ s: String) { fields.append("\(quote(key)): \(s)") }
        var text: String { "{" + fields.joined(separator: ", ") + "}" }
    }
    /// 15 digits: the JSON reader of macOS changes some numbers with 16 or 17, and then the check before saving would fail.
    static func number(_ d: Double) -> String { d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : String(format: "%.15g", d) }

    public static func write(_ p: Project) -> Data {
        var title = Line(), supply = Line(), board = Line(), labels = Line()
        for f in TitleBlock.fields { title.put(f.key, p.titleBlock[keyPath: f.path]) }
        supply.put("system", p.supply.system.rawValue); supply.put("lineToNeutral", p.supply.lineToNeutral); supply.put("lineToLine", p.supply.lineToLine)
        supply.put("powerFactor", p.supply.powerFactor); supply.put("diversity", p.supply.diversity); supply.put("unevenLimit", p.supply.unevenLimit)
        board.put("kind", p.board.kind.rawValue); board.put("rows", p.board.rows); board.put("modules", p.board.modules); board.put("pitch", p.board.pitch); board.put("spaces", p.board.spaces); board.put("main", p.board.hasMain)
        labels.put("moduleWidth", p.labels.moduleWidth); labels.put("height", p.labels.height); labels.put("spaceWidth", p.labels.spaceWidth); labels.put("warningWidth", p.labels.warningWidth); labels.put("warningHeight", p.labels.warningHeight)
        labels.raw("warnings", "[" + p.labels.warnings.map(quote).joined(separator: ", ") + "]")
        func list(_ all: [String]) -> String { all.isEmpty ? "[]" : "[\n    " + all.joined(separator: ",\n    ") + "\n  ]" }
        let parts = [
            "\"format\": \(quote(word))", "\"version\": \(version)", "\"titleBlock\": \(title.text)", "\"supply\": \(supply.text)", "\"board\": \(board.text)", "\"labels\": \(labels.text)",
            "\"cables\": " + list(p.cables.map { var l = Line(); l.put("size", $0.size); l.put("allowed", $0.allowed); return l.text }),
            "\"devices\": " + list(p.devices.map(device)), "\"circuits\": " + list(p.circuits.map(circuit)),
        ]
        return Data(("{\n  " + parts.joined(separator: ",\n  ") + "\n}\n").utf8)
    }
    private static func device(_ d: Device) -> String {
        var l = Line()
        l.put("id", d.id); l.put("kind", d.kind.rawValue); l.put("poles", d.poles); l.put("width", d.width); l.put("rating", d.rating); l.put("curve", d.curve?.rawValue ?? ""); l.put("leakage", d.leakage); l.put("leakageType", d.leakageType?.rawValue ?? "")
        l.put("name", d.name); l.put("text", d.text); l.put("order", d.order)
        switch d.place { case .rail(let row, let at)?: l.put("row", row); l.put("at", at); case .space(let s)?: l.put("space", s); case .main?: l.put("atMain", true); case nil: break }
        return l.text
    }
    private static func circuit(_ c: Circuit) -> String {
        var l = Line()
        l.put("id", c.id); l.put("number", c.number); l.put("name", c.name); l.put("room", c.room)
        if c.role != .load { l.put("role", c.role.rawValue) }
        l.put("breaker", c.breaker)
        if !c.lines.isEmpty { l.raw("lines", "[" + c.lines.words.map(quote).joined(separator: ", ") + "]") }
        l.put("cableType", c.cableType); l.put("cable", c.cable ?? ""); l.put("allowed", c.allowed)
        if let load = c.load { l.put("load", load.value); l.put("unit", load.unit.rawValue) }
        l.put("powerFactor", c.powerFactor); l.put("diversity", c.diversity); l.put("voltage", c.voltage); l.put("rcd", c.rcd); l.put("notes", c.notes)
        return l.text
    }
    static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case _ where u.value < 0x20 || u.value == 0x7F || u.value == 0x2028 || u.value == 0x2029: out += String(format: "\\u%04x", u.value)
            default: out.unicodeScalars.append(u)
            }
        }
        return out + "\""
    }

    // MARK: Reading

    /// Everything or nothing: what this version does not understand is an error, never left out.
    public static func read(_ data: Data) throws(Trouble) -> Project {
        guard data.count <= largest else { throw Trouble(.damaged, "The file is too big for a panel.") }
        let json: Any
        do { json = try JSONSerialization.jsonObject(with: data) } catch {
            throw data.isEmpty ? Trouble(.damaged, "The file is empty.") : Trouble(.damaged, "The file is damaged, or it is not a panel: it cannot be read as JSON.")
        }
        guard let top = json as? [String: Any], top["format"] as? String == word else { throw Trouble(.notOurs, "This is not a Novrin Panel file.") }
        let head = Node(top, "The file")
        guard let v = try head.int("version"), v >= 1 else { throw head.bad("“version” is missing") }
        guard v <= version else { throw Trouble(.newer, "The file was made with a newer version of Novrin Panel. Update the app to open it. The file was not changed.") }
        try head.only(["format", "version", "titleBlock", "supply", "board", "labels", "cables", "devices", "circuits"])

        var p = Project()
        if let t = try head.object("titleBlock", "The title block") {
            try t.only(TitleBlock.fields.map(\.key))
            for f in TitleBlock.fields { p.titleBlock[keyPath: f.path] = try t.text(f.key) }
        }
        guard let s = try head.object("supply", "The supply"), let b = try head.object("board", "The board") else { throw head.bad("“supply” or “board” is missing") }
        try s.only(["system", "lineToNeutral", "lineToLine", "powerFactor", "diversity", "unevenLimit"])
        p.supply.system = try s.need(s.choice("system", Supply.System.init(rawValue:)), "system")
        p.supply.lineToNeutral = try s.need(s.number("lineToNeutral"), "lineToNeutral")
        p.supply.lineToLine = try s.need(s.number("lineToLine"), "lineToLine")
        p.supply.powerFactor = try s.need(s.number("powerFactor"), "powerFactor")
        p.supply.diversity = try s.need(s.number("diversity"), "diversity")
        p.supply.unevenLimit = try s.need(s.number("unevenLimit"), "unevenLimit")
        try b.only(["kind", "rows", "modules", "pitch", "spaces", "main"])
        p.board.kind = try b.need(b.choice("kind", Board.Kind.init(rawValue:)), "kind")
        if p.board.kind == .rail { p.board.rows = try b.need(b.int("rows"), "rows"); p.board.modules = try b.need(b.int("modules"), "modules") } else { p.board.spaces = try b.need(b.int("spaces"), "spaces"); p.board.hasMain = try b.need(b.bool("main"), "main") }
        p.board.rows = try b.int("rows") ?? p.board.rows; p.board.modules = try b.int("modules") ?? p.board.modules
        p.board.pitch = try b.number("pitch") ?? p.board.pitch
        p.board.spaces = try b.int("spaces") ?? p.board.spaces; p.board.hasMain = try b.bool("main") ?? p.board.hasMain
        if let l = try head.object("labels", "The labels") {
            try l.only(["moduleWidth", "height", "spaceWidth", "warningWidth", "warningHeight", "warnings"])
            p.labels.moduleWidth = try l.number("moduleWidth") ?? p.labels.moduleWidth; p.labels.height = try l.number("height") ?? p.labels.height; p.labels.spaceWidth = try l.number("spaceWidth") ?? p.labels.spaceWidth
            p.labels.warningWidth = try l.number("warningWidth") ?? p.labels.warningWidth; p.labels.warningHeight = try l.number("warningHeight") ?? p.labels.warningHeight
            p.labels.warnings = try l.texts("warnings", most: LabelSettings.mostWarnings)
        }
        for o in try head.objects("cables", "Cable", most: Project.mostCables) {
            try o.only(["size", "allowed"])
            p.cables.append(CableLimit(try o.text("size"), try o.need(o.number("allowed"), "allowed")))
        }
        for o in try head.objects("devices", "Device", most: Project.mostDevices) { p.devices.append(try device(o)) }
        for o in try head.objects("circuits", "Circuit", most: Project.mostCircuits) { p.circuits.append(try circuit(o)) }
        if let why = p.problem { throw head.bad(why.hasSuffix(".") ? String(why.dropLast()) : why) }
        return p
    }
    private static func device(_ o: Node) throws(Trouble) -> Device {
        try o.only(["id", "kind", "poles", "width", "rating", "curve", "leakage", "leakageType", "name", "text", "order", "row", "at", "space", "atMain"])
        var d = Device(id: try o.need(o.int("id"), "id"), kind: try o.need(o.choice("kind", Device.Kind.init(rawValue:)), "kind"), poles: try o.int("poles") ?? 1, width: try o.need(o.int("width"), "width"))
        d.rating = try o.number("rating"); d.curve = try o.choice("curve", Device.Curve.init(rawValue:)); d.leakage = try o.number("leakage"); d.leakageType = try o.choice("leakageType", Device.LeakageType.init(rawValue:))
        d.name = try o.text("name"); d.text = try o.text("text"); d.order = try o.text("order")
        let row = try o.int("row"), at = try o.int("at"), space = try o.int("space"), main = try o.bool("atMain") ?? false
        switch (row, at, space, main) {
        case (nil, nil, nil, false): break
        case (let r?, let a?, nil, false): d.place = .rail(row: r, at: a)
        case (nil, nil, let s?, false): d.place = .space(s)
        case (nil, nil, nil, true): d.place = .main
        default: throw o.bad("its place is not clear")
        }
        return d
    }
    private static func circuit(_ o: Node) throws(Trouble) -> Circuit {
        try o.only(["id", "number", "name", "room", "role", "breaker", "lines", "cableType", "cable", "allowed", "load", "unit", "powerFactor", "diversity", "voltage", "rcd", "notes"])
        var c = Circuit(id: try o.need(o.int("id"), "id"))
        c.number = try o.text("number"); c.name = try o.text("name"); c.room = try o.text("room"); c.notes = try o.text("notes", isNote: true); c.cableType = try o.text("cableType")
        c.role = try o.choice("role", Circuit.Role.init(rawValue:)) ?? .load
        c.breaker = try o.int("breaker"); c.rcd = try o.int("rcd")
        for w in try o.texts("lines", most: 3) {
            guard let i = ["L1", "L2", "L3"].firstIndex(of: w), !c.lines.contains(Lines.single[i]) else { throw o.bad("“lines” has a value that is not known") }
            c.lines.insert(Lines.single[i])
        }
        let cable = try o.text("cable")
        c.cable = cable.isEmpty ? nil : cable
        c.allowed = try o.number("allowed"); c.powerFactor = try o.number("powerFactor"); c.diversity = try o.number("diversity"); c.voltage = try o.number("voltage")
        if let v = try o.number("load") { c.load = Load(v, try o.need(o.choice("unit", Load.Unit.init(rawValue:)), "unit")) } else if o.has("unit") { throw o.bad("it has a unit without a load") }
        return c
    }

    /// One object of the file, with a name for messages.
    private struct Node {
        let fields: [String: Any]
        let title: String
        init(_ fields: [String: Any], _ title: String) { self.fields = fields; self.title = title }

        func bad(_ why: String) -> Trouble { Trouble(.damaged, "The file is damaged or was changed by hand. \(title): \(why). The file was not changed.") }
        func has(_ key: String) -> Bool { fields[key] != nil }
        func only(_ keys: [String]) throws(Trouble) {
            if let other = fields.keys.filter({ !keys.contains($0) }).min() { throw bad("“\(other.prefix(60))” is not known") }
        }
        func need<T>(_ v: T?, _ key: String) throws(Trouble) -> T { guard let v else { throw bad("“\(key)” is missing") }; return v }
        private func clean(_ v: Any, _ key: String, isNote: Bool) throws(Trouble) -> String {
            guard let s = v as? String, s.unicodeScalars.count <= (isNote ? Texts.longestNote : Texts.longest) else { throw bad("“\(key)” has to be a text that is not too long") }
            guard (isNote ? Texts.note(s) : Texts.line(s)) == s else { throw bad("“\(key)” has hidden characters in it") }
            return s
        }
        func text(_ key: String, isNote: Bool = false) throws(Trouble) -> String { try fields[key].map { v throws(Trouble) in try clean(v, key, isNote: isNote) } ?? "" }
        private func isBool(_ v: Any) -> Bool { CFGetTypeID(v as CFTypeRef) == CFBooleanGetTypeID() }
        func bool(_ key: String) throws(Trouble) -> Bool? {
            guard let v = fields[key] else { return nil }
            guard isBool(v), let b = v as? Bool else { throw bad("“\(key)” has to be true or false") }
            return b
        }
        func number(_ key: String) throws(Trouble) -> Double? {
            guard let v = fields[key] else { return nil }
            guard let n = v as? NSNumber, !isBool(v), n.doubleValue.isFinite else { throw bad("“\(key)” has to be a number") }
            return n.doubleValue
        }
        func int(_ key: String) throws(Trouble) -> Int? {
            guard let d = try number(key) else { return nil }
            guard abs(d) <= 1e9, let i = Int(exactly: d) else { throw bad("“\(key)” has to be a whole number in the right range") }
            return i
        }
        func choice<T>(_ key: String, _ make: (String) -> T?) throws(Trouble) -> T? {
            guard let v = fields[key] else { return nil }
            guard let s = v as? String, let c = make(s) else { throw bad("“\(key)” has a value that is not known") }
            return c
        }
        func list(_ key: String, most: Int) throws(Trouble) -> [Any] {
            guard let v = fields[key] else { return [] }
            guard let l = v as? [Any] else { throw bad("“\(key)” has to be a list") }
            guard l.count <= most else { throw bad("“\(key)” has too many entries") }
            return l
        }
        func texts(_ key: String, most: Int) throws(Trouble) -> [String] {
            var all: [String] = []
            for v in try list(key, most: most) { all.append(try clean(v, key, isNote: false)) }
            return all
        }
        func object(_ key: String, _ title: String) throws(Trouble) -> Node? {
            guard let v = fields[key] else { return nil }
            guard let o = v as? [String: Any] else { throw bad("“\(key)” is not right") }
            return Node(o, title)
        }
        func objects(_ key: String, _ title: String, most: Int) throws(Trouble) -> [Node] {
            var all: [Node] = []
            for (i, v) in try list(key, most: most).enumerated() {
                guard let o = v as? [String: Any] else { throw Node([:], "\(title) \(i + 1)").bad("it is not right") }
                all.append(Node(o, "\(title) \(i + 1)"))
            }
            return all
        }
    }

    /// Two projects that would give the same file.
    public static func same(_ a: Project, _ b: Project) -> Bool { write(a) == write(b) }
}
