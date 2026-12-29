import Foundation

/// Examples to start from. The values are invented, to be changed; they are no advice.
public enum Template: String, CaseIterable, Sendable {
    case rail, american, flat, house, workshop, solar
    public var title: String {
        switch self {
        case .rail: "Empty, DIN rail"
        case .american: "Empty, American"
        case .flat: "Small flat"
        case .house: "House"
        case .workshop: "Workshop"
        case .solar: "Solar and battery"
        }
    }
    public var note: String {
        switch self {
        case .rail: "2 rows of 12 modules, three phases"
        case .american: "24 spaces, 120/240 V"
        case .flat: "One phase, 6 circuits"
        case .house: "Three phases, 14 circuits"
        case .workshop: "Three phases with machines"
        case .solar: "House with inverter and battery"
        }
    }

    public var project: Project {
        var p = Project()
        switch self {
        case .rail: break
        case .american: p.board.kind = .spaces; p.supply.system = .two; (p.supply.lineToNeutral, p.supply.lineToLine) = (120, 240)
        case .flat:
            p.titleBlock.title = "Small flat"
            p.supply.system = .one
            p.board.rows = 2
            p.put(.main, 2, 40, "Q1")
            let r = p.put(.rcd, 2, 40, "RCD1", leakage: 30)
            p.circuit("Lights", "All rooms", 10, "1.5 mm²", 400, rcd: r)
            p.circuit("Sockets", "Living room", 16, "2.5 mm²", 1800, rcd: r)
            p.circuit("Sockets", "Bedroom", 16, "2.5 mm²", 1200, rcd: r)
            p.circuit("Sockets", "Kitchen", 16, "2.5 mm²", 2500, rcd: r)
            p.circuit("Washing machine", "Bathroom", 16, "2.5 mm²", 2200, rcd: r)
            p.circuit("Cooker", "Kitchen", 32, "6 mm²", 6000, pf: 1, rcd: r)
            p.supply.diversity = 0.5
        case .house:
            p.titleBlock.title = "House"
            p.board.rows = 3; p.board.modules = 18
            p.house()
        case .workshop:
            p.titleBlock.title = "Workshop"
            p.board.rows = 3; p.board.modules = 18
            p.put(.main, 4, 63, "Q1")
            p.put(.surge, 1, nil, "SPD1", text: "Surge")
            let r = p.put(.rcd, 4, 63, "RCD1", leakage: 30)
            p.circuit("Lights", "Workshop", 10, "1.5 mm²", 900, on: .l1, rcd: r)
            p.circuit("Lights", "Office", 10, "1.5 mm²", 300, on: .l2, rcd: r)
            p.circuit("Sockets", "Bench left", 16, "2.5 mm²", 2000, on: .l2, rcd: r)
            p.circuit("Sockets", "Bench right", 16, "2.5 mm²", 2000, on: .l3, rcd: r)
            p.circuit("Sockets", "Office", 16, "2.5 mm²", 1200, on: .l1, rcd: r)
            p.circuit("Lathe", "Workshop", 16, "2.5 mm²", 4000, poles: 3, on: [.l1, .l2, .l3], curve: .C, rcd: r)
            p.circuit("Compressor", "Yard", 16, "2.5 mm²", 5500, poles: 3, on: [.l1, .l2, .l3], curve: .C, rcd: r)
            p.circuit("Welding socket", "Workshop", 32, "6 mm²", 11000, poles: 3, on: [.l1, .l2, .l3], curve: .C, rcd: r)
            p.put(.contactor, 4, 25, "K1", text: "Extraction")
            p.supply.diversity = 0.6
            p.labels.warnings = [Labels.proposals[0]]
        case .solar:
            p.titleBlock.title = "House with solar and battery"
            p.board.rows = 4; p.board.modules = 18
            p.house()
            p.circuit("Inverter", "Garage", 20, "4 mm²", nil, poles: 4, on: [.l1, .l2, .l3], role: .supply)
            p.put(.meter, 1, nil, "P1", text: "Energy meter")
            p.circuit("Solar panels", "Roof", 16, "6 mm²", 5000, poles: 2, role: .dc, volts: 500)
            p.circuit("Battery", "Garage", 63, "16 mm²", 5000, poles: 2, role: .dc, volts: 100)
            p.labels.warnings = [Labels.proposals[2], Labels.proposals[3], Labels.proposals[4]]
        }
        return p
    }
}

private extension Project {
    @discardableResult mutating func put(_ kind: Device.Kind, _ poles: Int, _ rating: Double?, _ name: String, text: String = "", leakage: Double? = nil) -> Int {
        var d = Device(id: nextID, kind: kind, poles: poles)
        (d.rating, d.name, d.text, d.leakage, d.leakageType) = (rating, name, text, leakage, leakage == nil ? nil : .A)
        d.place = firstFree(d)
        devices.append(d)
        return d.id
    }
    mutating func circuit(_ name: String, _ room: String, _ rating: Double, _ cable: String, _ watts: Double?, poles: Int = 1, on: Lines = .l1, curve: Device.Curve = .B, pf: Double? = nil, rcd: Int? = nil, role: Circuit.Role = .load, volts: Double? = nil) {
        let b = put(.breaker, poles, rating, freeName("F", among: devices.map(\.name)))
        devices[devices.count - 1].curve = role == .dc ? nil : curve
        var c = Circuit(id: nextID)
        (c.number, c.name, c.room, c.breaker, c.cable, c.rcd, c.role, c.voltage, c.powerFactor) = (freeNumber, name, room, b, cable, rcd, role, volts, pf)
        c.lines = role == .dc ? [] : on
        c.load = watts.map { Load($0) }
        circuits.append(c)
    }
    mutating func house() {
        put(.main, 4, 63, "Q1")
        put(.surge, 1, nil, "SPD1", text: "Surge")
        let a = put(.rcd, 4, 40, "RCD1", leakage: 30)
        circuit("Lights", "Ground floor", 10, "1.5 mm²", 400, on: .l1, rcd: a)
        circuit("Lights", "First floor", 10, "1.5 mm²", 400, on: .l2, rcd: a)
        circuit("Sockets", "Living room", 16, "2.5 mm²", 1500, on: .l3, rcd: a)
        circuit("Sockets", "Bedrooms", 16, "2.5 mm²", 1200, on: .l1, rcd: a)
        circuit("Sockets", "Office", 16, "2.5 mm²", 1000, on: .l2, rcd: a)
        circuit("Sockets", "Bathroom", 16, "2.5 mm²", 1500, on: .l3, rcd: a)
        let b = put(.rcd, 4, 40, "RCD2", leakage: 30)
        circuit("Sockets", "Kitchen", 16, "2.5 mm²", 2200, on: .l1, rcd: b)
        circuit("Dishwasher", "Kitchen", 16, "2.5 mm²", 2100, on: .l2, rcd: b)
        circuit("Fridge", "Kitchen", 16, "2.5 mm²", 300, on: .l3, rcd: b)
        circuit("Washing machine", "Cellar", 16, "2.5 mm²", 2200, on: .l3, rcd: b)
        circuit("Dryer", "Cellar", 16, "2.5 mm²", 2200, on: .l2, rcd: b)
        circuit("Heating", "Cellar", 10, "1.5 mm²", 300, on: .l1, rcd: b)
        circuit("Cooker", "Kitchen", 16, "2.5 mm²", 9000, poles: 3, on: [.l1, .l2, .l3], pf: 1, rcd: b)
        circuit("Garden", "Outside", 16, "2.5 mm²", 1000, on: .l1, rcd: b)
        supply.diversity = 0.5
        labels.warnings = [Labels.proposals[0]]
    }
}
