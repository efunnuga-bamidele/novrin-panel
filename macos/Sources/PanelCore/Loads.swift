import Foundation

/// What one circuit takes, as far as it is known.
public struct CircuitLoad: Equatable, Sendable {
    public enum Gap: Equatable, Sendable { case noLoad, noPhase, noVoltage }
    public let watts: Double?
    /// In each of its lines
    public let amps: Double?
    public let gap: Gap?
}

extension Project {
    /// The formulas are in docs/design.md, "Sums".
    public func load(_ c: Circuit) -> CircuitLoad {
        guard let l = c.load else { return CircuitLoad(watts: nil, amps: nil, gap: .noLoad) }
        if c.role == .dc {
            switch l.unit {
            case .A: return CircuitLoad(watts: c.voltage.map { $0 * l.value }, amps: l.value, gap: nil)
            case .W, .VA: return CircuitLoad(watts: l.value, amps: c.voltage.map { l.value / $0 }, gap: c.voltage == nil ? .noVoltage : nil)
            }
        }
        let pf = c.powerFactor ?? supply.powerFactor, n = lines(c).count
        guard n > 0 else {
            switch l.unit { case .W: return CircuitLoad(watts: l.value, amps: nil, gap: .noPhase); case .VA: return CircuitLoad(watts: l.value * pf, amps: nil, gap: .noPhase); case .A: return CircuitLoad(watts: nil, amps: l.value, gap: .noPhase) }
        }
        let volts = [supply.lineToNeutral, supply.lineToLine, supply.lineToLine * 3.0.squareRoot()][n - 1]
        switch l.unit {
        case .W: return CircuitLoad(watts: l.value, amps: l.value / (volts * pf), gap: nil)
        case .VA: return CircuitLoad(watts: l.value * pf, amps: l.value / volts, gap: nil)
        case .A: return CircuitLoad(watts: l.value * volts * pf, amps: l.value, gap: nil)
        }
    }
}

public struct Sums: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        /// 0, 1, 2
        public let number: Int
        /// Everything at full load
        public var connectedAmps = 0.0, connectedWatts = 0.0
        /// With the factors, and without the rule about the largest circuit. Unevenness is made of these.
        public var plainAmps = 0.0
        var plainWatts = 0.0, largestAmps = 0.0, largestWatts = 0.0
        /// With the factors, but never less than the largest circuit alone
        public var amps: Double { max(plainAmps, largestAmps) }
        public var watts: Double { max(plainWatts, largestWatts) }
        public var isLargestAlone: Bool { largestAmps > plainAmps }
    }
    public var lines: [Line]
    public private(set) var connectedWatts = 0.0
    private var plainWatts = 0.0, largestWatts = 0.0
    public var watts: Double { max(plainWatts, largestWatts) }
    /// Circuits that are in the sums, and those that are not and why
    public private(set) var counted: [Int] = [], withoutLoad: [Int] = [], withoutPhase: [Int] = [], supplies: [Int] = [], dc: [Int] = []

    /// All load circuits, or only `circuits`.
    public init(_ p: Project, _ circuits: [Circuit]? = nil) {
        lines = p.supply.system.lines.numbers.map { Line(number: $0) }
        for c in circuits ?? p.circuits {
            switch c.role { case .supply: supplies.append(c.id); continue; case .dc: dc.append(c.id); continue; case .load: break }
            let l = p.load(c), on = p.lines(c)
            if l.gap == .noLoad { withoutLoad.append(c.id); continue }
            guard let amps = l.amps, let watts = l.watts, !on.isEmpty else { withoutPhase.append(c.id); continue }
            counted.append(c.id)
            let factor = c.diversity ?? p.supply.diversity
            connectedWatts += watts
            plainWatts += watts * factor
            largestWatts = max(largestWatts, watts)
            let share = watts / Double(on.count)
            for n in on.numbers {
                lines[n].connectedAmps += amps
                lines[n].connectedWatts += share
                lines[n].plainAmps += amps * factor
                lines[n].plainWatts += share * factor
                lines[n].largestAmps = max(lines[n].largestAmps, amps)
                lines[n].largestWatts = max(lines[n].largestWatts, share)
            }
        }
    }
    /// (highest − lowest) / highest; nil with one line or without any load.
    public var unevenness: Double? { Self.unevenness(lines.map(\.plainAmps)) }
    static func unevenness(_ amps: [Double]) -> Double? {
        guard amps.count > 1, let high = amps.max(), let low = amps.min(), high > 0 else { return nil }
        return (high - low) / high
    }
    /// The highest current of all lines, with the factors
    public var highest: Double { lines.map(\.amps).max() ?? 0 }
    public var hasGaps: Bool { !withoutLoad.isEmpty || !withoutPhase.isEmpty }
}
