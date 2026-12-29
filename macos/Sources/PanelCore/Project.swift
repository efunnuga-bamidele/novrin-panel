import Foundation

/// A board with its devices, circuits and labels. Plain values; `problem` says what must always hold.
public struct Project: Equatable, Sendable {
    public var titleBlock = TitleBlock()
    public var supply = Supply()
    public var board = Board()
    public var labels = LabelSettings()
    /// Allowed currents the user typed for cable sizes.
    public var cables: [CableLimit] = []
    public var devices: [Device] = []
    public var circuits: [Circuit] = []
    public init() {}

    public func device(_ id: Int?) -> Device? { id.flatMap { id in devices.first { $0.id == id } } }
    public func circuit(_ id: Int?) -> Circuit? { id.flatMap { id in circuits.first { $0.id == id } } }
    /// The circuit behind this breaker.
    public func circuit(behind device: Int?) -> Circuit? { device.flatMap { id in circuits.first { $0.breaker == id } } }
    static let largestID = 1_000_000_000
    public var nextID: Int {
        let most = max(devices.map(\.id).max() ?? 0, circuits.map(\.id).max() ?? 0)
        if most < Self.largestID { return most + 1 }
        let used = Set(devices.map(\.id) + circuits.map(\.id))
        return (1...).first { !used.contains($0) }!
    }
    /// A bare number for a cable is AWG.
    public var usesGauge: Bool { board.kind == .spaces || supply.system == .two }
}

public struct TitleBlock: Equatable, Sendable {
    public var title = "", number = "", place = "", company = "", drawnBy = "", checkedBy = "", date = "", revision = ""
    public init() {}
    public struct Field: Sendable { public let key, title: String; public let path: WritableKeyPath<TitleBlock, String> & Sendable }
    public static let fields = [
        Field(key: "title", title: "Title", path: \.title), Field(key: "number", title: "Number", path: \.number), Field(key: "place", title: "Place", path: \.place), Field(key: "company", title: "Company", path: \.company),
        Field(key: "drawnBy", title: "Drawn by", path: \.drawnBy), Field(key: "checkedBy", title: "Checked by", path: \.checkedBy), Field(key: "date", title: "Date", path: \.date), Field(key: "revision", title: "Revision", path: \.revision),
    ]
}

/// The live conductors of a supply or a circuit.
public struct Lines: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let l1 = Lines(rawValue: 1), l2 = Lines(rawValue: 2), l3 = Lines(rawValue: 4)
    public static let single = [l1, l2, l3]
    public var count: Int { rawValue.nonzeroBitCount }
    public var each: [Lines] { Self.single.filter { contains($0) } }
    /// 0, 1, 2
    public var numbers: [Int] { (0..<3).filter { contains(Self.single[$0]) } }
    public var words: [String] { numbers.map { "L\($0 + 1)" } }
}

public struct Supply: Equatable, Sendable {
    public enum System: String, CaseIterable, Sendable {
        case one, two, three
        public var lines: Lines { switch self { case .one: .l1; case .two: [.l1, .l2]; case .three: [.l1, .l2, .l3] } }
        public var title: String { switch self { case .one: "One phase"; case .two: "Two lines (120/240)"; case .three: "Three phases" } }
    }
    public var system = System.three
    /// Volts
    public var lineToNeutral = 230.0, lineToLine = 400.0
    /// Used for circuits without one of their own.
    public var powerFactor = 0.8
    /// The part of the load that runs at the same time, 0.01 to 1.
    public var diversity = 1.0
    /// More than this is called uneven, 0.01 to 1.
    public var unevenLimit = 0.3
    public init() {}
    /// `L` in a system with one line, or else `L1`.
    public func name(_ lines: Lines) -> String { system == .one ? (lines.isEmpty ? "" : "L") : lines.words.joined(separator: " ") }
}

public struct Board: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case rail, spaces }
    public var kind = Kind.rail
    // DIN rail
    public var rows = 2, modules = 12
    /// Millimetres from one rail to the next.
    public var pitch = 125.0
    // American
    public var spaces = 24
    /// There is a place for a main breaker above the spaces.
    public var hasMain = true
    public init() {}

    public static let rowsRange = 1...20, modulesRange = 1...60, spacesRange = 2...84, pitchRange = 115.0...300.0
}

/// Where a device is.
public enum Place: Hashable, Sendable {
    /// `at` counts half modules from the left.
    case rail(row: Int, at: Int)
    /// The first of its spaces, from 1.
    case space(Int)
    /// Above the spaces of an American board.
    case main
}

public struct Device: Equatable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case main, breaker, rcd, rcbo, surge, contactor, relay, meter, terminal, blank, own
        public var title: String {
            switch self {
            case .main: "Main switch"
            case .breaker: "Breaker"
            case .rcd: "RCD"
            case .rcbo: "RCBO"
            case .surge: "Surge protection"
            case .contactor: "Contactor"
            case .relay: "Relay"
            case .meter: "Meter"
            case .terminal: "Terminal block"
            case .blank: "Blank cover"
            case .own: "Own device"
            }
        }
        /// Names are made of this and a number.
        public var prefix: String { switch self { case .main: "Q"; case .breaker, .rcbo: "F"; case .rcd: "RCD"; case .surge: "SPD"; case .contactor, .relay: "K"; case .meter: "P"; case .terminal: "X"; case .blank: ""; case .own: "A" } }
        public var hasPoles: Bool { [.main, .breaker, .rcd, .rcbo, .contactor, .own].contains(self) }
        public var hasRating: Bool { hasPoles || self == .meter }
        public var hasCurve: Bool { self == .breaker || self == .rcbo }
        public var hasLeakage: Bool { self == .rcd || self == .rcbo }
        /// A circuit may leave from it.
        public var feedsCircuit: Bool { self == .breaker || self == .rcbo || self == .own }
        /// One module for each pole, in an American board one space.
        public var isAsWideAsItsPoles: Bool { [.main, .breaker, .rcd, .rcbo].contains(self) }
    }
    public enum Curve: String, CaseIterable, Sendable { case B, C, D, K, Z }
    public enum LeakageType: String, CaseIterable, Sendable { case AC, A, F, B }

    public let id: Int
    public var kind: Kind
    /// 1 to 4; only for kinds that have them.
    public var poles: Int
    /// Half modules
    public var width: Int
    /// Amperes
    public var rating: Double?
    public var curve: Curve?
    /// Milliamperes
    public var leakage: Double?
    public var leakageType: LeakageType?
    public var name = "", text = "", order = ""
    /// Nil: in the tray, not on the board.
    public var place: Place?

    public init(id: Int, kind: Kind, poles: Int = 1, width: Int? = nil) {
        self.id = id
        self.kind = kind
        self.poles = poles
        self.width = width ?? Self.usualWidth(kind, poles)
    }
    public static func usualWidth(_ kind: Kind, _ poles: Int) -> Int {
        switch kind {
        case .main, .breaker, .rcd: poles * 2
        case .rcbo: max(2, poles) * 2
        case .surge: 6
        case .contactor, .own: 4
        case .meter: 8
        case .relay, .terminal, .blank: 2
        }
    }
    public static let widthRange = 1...48

    /// `Breaker, 1 pole, B16`
    public var summary: String {
        var parts = [kind.title]
        if kind.hasPoles { parts.append(poles == 1 ? "1 pole" : "\(poles) poles") }
        let r = ratingText
        if !r.isEmpty { parts.append(r) }
        let l = leakageText
        if !l.isEmpty { parts.append(l) }
        return parts.joined(separator: ", ")
    }
    /// `B16` or `40 A`
    public var ratingText: String {
        guard kind.hasRating, let rating else { return kind.hasCurve ? curve.map { "Curve \($0.rawValue)" } ?? "" : "" }
        if kind.hasCurve, let curve { return curve.rawValue + Numbers.plain(rating) }
        return Numbers.plain(rating) + " A"
    }
    /// `30 mA, type A`
    public var leakageText: String {
        guard kind.hasLeakage else { return "" }
        return [leakage.map { Numbers.plain($0) + " mA" }, leakageType.map { "type \($0.rawValue)" }].compactMap { $0 }.joined(separator: ", ")
    }
}

public struct Load: Equatable, Sendable {
    public enum Unit: String, CaseIterable, Sendable { case W, VA, A }
    public var value: Double
    public var unit: Unit
    public init(_ value: Double, _ unit: Unit = .W) { self.value = value; self.unit = unit }
}

public struct Circuit: Equatable, Identifiable, Sendable {
    public enum Role: String, CaseIterable, Sendable {
        case load
        /// Brings power into the board: an inverter or a generator.
        case supply
        case dc
        public var title: String { switch self { case .load: "Load"; case .supply: "Supply into the board"; case .dc: "DC circuit" } }
    }
    public let id: Int
    /// As typed. In an American board the spaces are shown instead; see `Project.number`.
    public var number = ""
    public var name = "", room = "", notes = ""
    public var role = Role.load
    public var breaker: Int?
    /// As chosen. In an American board they follow from the space; see `Project.lines`.
    public var lines: Lines = []
    /// `NYM-J 3G`, free text
    public var cableType = ""
    /// Canonical, see `CableSize`: `2.5 mm²`, `12 AWG`
    public var cable: String?
    /// Amperes the cable may carry as it is laid, typed by the user for this circuit.
    public var allowed: Double?
    public var load: Load?
    public var powerFactor: Double?
    public var diversity: Double?
    /// Volts, only for DC.
    public var voltage: Double?
    /// The RCD in front of it.
    public var rcd: Int?
    public init(id: Int) { self.id = id }

    /// Nothing was typed that could be lost.
    public var isEmpty: Bool {
        name.isEmpty && room.isEmpty && notes.isEmpty && cableType.isEmpty && cable == nil && allowed == nil && load == nil && powerFactor == nil && diversity == nil && voltage == nil && role == .load && rcd == nil
    }
}

public struct CableLimit: Equatable, Sendable {
    public var size: String
    /// Amperes
    public var allowed: Double
    public init(_ size: String, _ allowed: Double) { self.size = size; self.allowed = allowed }
}

public struct LabelSettings: Equatable, Sendable {
    /// Millimetres. Many devices are a little narrower than 18.
    public var moduleWidth = 18.0
    public var height = 12.0
    /// Width of the fields beside American breakers.
    public var spaceWidth = 60.0
    public var warningWidth = 100.0, warningHeight = 40.0
    public var warnings: [String] = []
    public init() {}
    public static let moduleRange = 17.0...18.5, heightRange = 5.0...40.0, spaceWidthRange = 30.0...80.0, warningWidthRange = 40.0...180.0, warningHeightRange = 20.0...120.0, mostWarnings = 40
}

/// Texts: what may be in them.
public enum Texts {
    public static let longest = 300, longestNote = 2000
    static func isHidden(_ s: Unicode.Scalar) -> Bool {
        // Needed inside emoji and some scripts
        if s.value == 0x200D || s.value == 0x200C || (0xFE00...0xFE0F).contains(s.value) { return false }
        return switch s.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned: true
        default: s.properties.isDefaultIgnorableCodePoint
        }
    }
    /// One line without control characters, and not too long.
    public static func line(_ s: String) -> String { cut(s.unicodeScalars.map { $0 == "\n" || $0 == "\t" || $0 == "\r" ? " " : $0 }.filter { !isHidden($0) }, longest) }
    public static func note(_ s: String) -> String { cut(s.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars.map { $0 == "\r" || $0.value == 0x2028 || $0.value == 0x2029 ? "\n" : $0 == "\t" ? " " : $0 }.filter { $0 == "\n" || !isHidden($0) }, longestNote) }
    private static func cut(_ s: [Unicode.Scalar], _ most: Int) -> String { var v = String.UnicodeScalarView(); v.append(contentsOf: s.prefix(most)); return String(v) }
}
