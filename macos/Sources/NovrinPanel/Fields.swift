import NovrinUI
import PanelCore
import SwiftUI

/// The same fields stand on the dark side and in the light table.
private struct FieldLook: ViewModifier {
    var isBad = false, isFocused = false, small = false
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let light = scheme == .light, edge = isBad ? (light ? Color(hex: 0xC22B20) : Color(hex: 0xFF8A7A)) : light ? Color(hex: isFocused ? 0x6D6680 : 0xCFC7DE) : .white.opacity(isFocused ? 0.5 : 0.16)
        content.textFieldStyle(.plain).font(.system(size: small ? 12.5 : 13)).foregroundStyle(light ? Tone.ink : .white)
            .padding(.horizontal, small ? 6 : 9).padding(.vertical, small ? 4 : 6)
            .background(light ? .white : .white.opacity(0.13), in: .rect(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(edge, lineWidth: isBad ? 1.5 : 1))
    }
}
struct FieldTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    @Environment(\.colorScheme) private var scheme
    var body: some View { Text(text).font(.system(size: 11)).foregroundStyle(scheme == .light ? Tone.inkSecondary : Tone.secondary).accessibilityHidden(true) }
}

/// Every key press is in the project at once, so nothing typed can get lost.
struct TextEntry: View {
    let title: String, text: String
    var lines = 1...1, inTable = false
    let set: (String) -> Void
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !inTable { FieldTitle(title) }
            TextField(title, text: Binding { text } set: { set(lines.upperBound > 1 ? Texts.note($0) : Texts.line($0)) }, prompt: Text(""), axis: lines.upperBound > 1 ? .vertical : .horizontal)
                .lineLimit(lines).focused($focused).modifier(FieldLook(isFocused: focused, small: inTable)).accessibilityLabel(title)
        }
    }
}

/// A field for a value that has to be read first. It is in use with every key press that makes sense.
/// When what is typed makes no sense, the value from before typing is in use again, never a part of what was typed, and the field says why.
struct ValueEntry<Value: Equatable & Sendable>: View {
    let title: String
    let value: Value?
    var hint = "", unit = "", inTable = false
    /// An empty field is no value here.
    var isNeeded = false
    let show: (Value) -> String
    let read: (String) -> Typed<Value>
    let set: (Value?) -> Void
    var tell: (String) -> Void = { _ in }
    @State private var text = ""
    @State private var start: Value?
    /// What was given to the board last. `value` can be older: it comes with the next drawing, and keys can follow each other faster.
    @State private var latest: Value?
    /// Counts up when typing ends. With the next drawing the field shows what the board made of the value.
    @State private var ends = 0
    @State private var problem: String?
    @FocusState private var focused: Bool

    private func shown(_ v: Value?) -> String { v.map(show) ?? "" }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !inTable { FieldTitle(title) }
            HStack(spacing: 6) {
                TextField(title, text: $text, prompt: Text(hint).foregroundStyle(.secondary)).monospacedDigit().focused($focused).modifier(FieldLook(isBad: problem != nil, isFocused: focused, small: inTable))
                    .accessibilityLabel(title).accessibilityHint(problem ?? "").help(problem ?? "")
                if !unit.isEmpty { Text(unit).font(.system(size: 12)).fixedSize().accessibilityHidden(true) }
            }
            if let problem, !inTable { Text(problem).font(.system(size: 11.5)).foregroundStyle(Color(hex: 0xFFB4A8)).fixedSize(horizontal: false, vertical: true) }
        }
        .onAppear { (text, start, latest) = (shown(value), value, value) }
        // ↩ says that this is meant. It can come before the change of the text was looked at
        .onSubmit { typed(); (text, start, problem) = (shown(latest), latest, nil); ends += 1 }
        .onChange(of: text) { if focused { typed() } }
        .onChange(of: value) { latest = value; if !focused { (text, start) = (shown(value), value) } }
        .onChange(of: focused) { if focused { start = latest } else { (text, start, problem) = (shown(latest), latest, nil); ends += 1 } }
        .onChange(of: ends) { (text, start, latest) = (shown(value), value, value) }
    }
    private func typed() {
        guard text != shown(latest) else { problem = nil; return }
        var r = read(text)
        if r == .empty, isNeeded { r = .bad("Write a value.") }
        switch r {
        case .empty: problem = nil; take(nil)
        case .value(let v): problem = nil; if v != latest { take(v) }
        case .bad(let why):
            problem = why
            if inTable { tell("“\(text.prefix(30))” is not taken. \(why)") }
            if latest != start { take(start) }
        }
    }
    private func take(_ v: Value?) { latest = v; set(v) }
}
extension ValueEntry where Value == Double {
    /// A plain number in a range.
    init(_ title: String, _ value: Double?, in range: ClosedRange<Double>, unit: String = "", hint: String = "", inTable: Bool = false, isNeeded: Bool = false, tell: @escaping (String) -> Void = { _ in }, set: @escaping (Double?) -> Void) {
        self.init(title: title, value: value, hint: hint, unit: unit, inTable: inTable, isNeeded: isNeeded, show: { Numbers.plain($0) }, read: { Numbers.read($0, in: range, unit: unit) }, set: set, tell: tell)
    }
    /// 0.01 to 1, written as percent.
    init(percent title: String, _ value: Double?, hint: String = "", isNeeded: Bool = false, set: @escaping (Double?) -> Void) {
        self.init(title: title, value: value, hint: hint, unit: "%", isNeeded: isNeeded, show: { Numbers.plain($0 * 100) }, read: {
            switch Numbers.read($0, in: 1...100, unit: "%") { case .value(let v): .value(v / 100); case .empty: .empty; case .bad(let w): .bad(w) }
        }, set: set)
    }
}
extension ValueEntry where Value == Int {
    init(_ title: String, _ value: Int, in range: ClosedRange<Int>, unit: String = "", isEven: Bool = false, set: @escaping (Int) -> Void) {
        self.init(title: title, value: value, unit: unit, isNeeded: true, show: { "\($0)" }, read: {
            switch Numbers.read($0, in: Double(range.lowerBound)...Double(range.upperBound), unit: unit) {
            case .value(let v): v != v.rounded() ? .bad("Write a whole number.") : isEven && Int(v) % 2 != 0 ? .bad("Write an even number.") : .value(Int(v))
            case .empty: .empty
            case .bad(let w): .bad(w)
            }
        }, set: { if let v = $0 { set(v) } })
    }
    /// Half modules, written as modules.
    init(modules title: String, _ value: Int, set: @escaping (Int) -> Void) {
        self.init(title: title, value: value, unit: "modules", isNeeded: true, show: { Numbers.plain(Double($0) / 2) }, read: {
            switch Numbers.read($0, in: 0.5...24) { case .value(let v): v * 2 == (v * 2).rounded() ? .value(Int(v * 2)) : .bad("Write whole or half modules."); case .empty: .empty; case .bad(let w): .bad(w) }
        }, set: { if let v = $0 { set(v) } })
    }
}

/// A few choices beside each other.
struct Choice: View {
    let title: String, all: [String], now: Int?
    let set: (Int) -> Void
    init(_ title: String, _ all: [String], _ now: Int?, set: @escaping (Int) -> Void) { self.title = title; self.all = all; self.now = now; self.set = set }
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let light = scheme == .light, ink = light ? Color.black : .white
        VStack(alignment: .leading, spacing: 4) {
            FieldTitle(title)
            HStack(spacing: 2) {
                ForEach(Array(all.enumerated()), id: \.offset) { i, t in
                    Button { set(i) } label: { Text(t).font(.system(size: 12, weight: i == now ? .semibold : .regular)).lineLimit(1).frame(maxWidth: .infinity).frame(height: 25).background(light && i == now ? Color.white : ink.opacity(i == now ? 0.26 : 0), in: .rect(cornerRadius: 7)).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("\(title): \(t)").accessibilityAddTraits(i == now ? .isSelected : [])
                }
            }
            .padding(2).background(ink.opacity(light ? 0.07 : 0.09), in: .rect(cornerRadius: 9))
        }
    }
}
/// A menu that looks like a field.
struct Pick<Value: Hashable>: View {
    let title: String, value: Value, all: [(String, Value)]
    var inTable = false
    let set: (Value) -> Void
    @Environment(\.colorScheme) private var scheme
    init(_ title: String, _ value: Value, _ all: [(String, Value)], inTable: Bool = false, set: @escaping (Value) -> Void) { self.title = title; self.value = value; self.all = all; self.inTable = inTable; self.set = set }
    var body: some View {
        let light = scheme == .light, name = all.first { $0.1 == value }?.0 ?? "–"
        VStack(alignment: .leading, spacing: 4) {
            if !inTable { FieldTitle(title) }
            Menu {
                Picker(title, selection: Binding { value } set: { if $0 != value { set($0) } }) { ForEach(all, id: \.1) { Text($0.0).tag($0.1) } }.pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 4) { Text(name).lineLimit(1).truncationMode(.tail); Spacer(minLength: 0); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).opacity(0.7) }
                    .font(.system(size: inTable ? 12.5 : 13)).foregroundStyle(light ? Tone.ink : .white).padding(.horizontal, inTable ? 6 : 9).frame(height: inTable ? 24 : 28)
                    .background(light ? .white : .white.opacity(0.13), in: .rect(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(light ? Color(hex: 0xCFC7DE) : .white.opacity(0.16))).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).accessibilityLabel("\(title): \(name)")
        }
    }
}
struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    @Environment(\.colorScheme) private var scheme
    var body: some View { Text(text).font(.system(size: 12)).foregroundStyle(scheme == .light ? Tone.inkSecondary : Tone.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
}
struct Heading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader) }
}
struct IconButton: View {
    let symbol, help: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).frame(width: 32, height: 30)
                .background(.white.opacity(0.12), in: .rect(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.14))).opacity(enabled ? 1 : 0.4).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

/// The fields that the side and the table have in common.
@MainActor struct CircuitFields {
    let model: PanelModel
    let circuit: Circuit
    var inTable = false
    private var id: Int { circuit.id }
    private var p: Project { model.project }
    private var tell: (String) -> Void { { [model] in model.say($0) } }

    var number: some View { TextEntry(title: "Number", text: circuit.number, inTable: inTable) { t in model.change(id, "Number", key: "number", circuit: { $0.number = t }) } }
    var name: some View { TextEntry(title: "Name", text: circuit.name, inTable: inTable) { t in model.change(id, "Name", key: "name", circuit: { $0.name = t }) } }
    var room: some View { TextEntry(title: "Room", text: circuit.room, inTable: inTable) { t in model.change(id, "Room", key: "room", circuit: { $0.room = t }) } }
    var notes: some View { TextEntry(title: "Notes", text: circuit.notes, lines: inTable ? 1...1 : 2...6, inTable: inTable) { t in model.change(id, "Notes", key: "notes", circuit: { $0.notes = t }) } }
    var cable: some View {
        ValueEntry(title: "Cable size", value: circuit.cable, hint: inTable ? "" : p.usesGauge ? "12 AWG" : "mm²", inTable: inTable, show: { CableSize.shown($0) }, read: { CableSize.read($0, american: model.project.usesGauge) },
                   set: { v in model.change(id, "Cable size", key: "cable", circuit: { $0.cable = v }) }, tell: tell)
    }
    var load: some View {
        ValueEntry(title: "Load", value: circuit.load, hint: inTable ? "" : "2000 W, 3.5 kW, 8 A", inTable: inTable, show: { Numbers.text($0) }, read: { Numbers.load($0) }, set: { v in model.change(id, "Load", key: "load", circuit: { $0.load = v }) }, tell: tell)
    }
    var phase: some View {
        let lines = p.supply.system.lines.each, pairs = lines.count == 3 ? [Lines([.l1, .l2]), [.l2, .l3], [.l1, .l3], [.l1, .l2, .l3]] : lines.count == 2 ? [[.l1, .l2]] : []
        return Pick("Phase", circuit.lines, [("not chosen", Lines())] + (lines + pairs).map { (p.supply.name($0), $0) }, inTable: inTable) { v in model.change(id, "Phase", circuit: { $0.lines = v }) }
    }
    var rcd: some View {
        Pick("Protected by RCD", circuit.rcd, [("none", nil)] + p.devices.filter { $0.kind == .rcd }.map { (p.title($0), Optional($0.id)) }, inTable: inTable) { v in model.change(id, "RCD", circuit: { $0.rcd = v }) }
    }
}
@MainActor struct DeviceFields {
    let model: PanelModel
    let device: Device
    var inTable = false
    private var id: Int { device.id }
    var rating: some View { ValueEntry("Rating", device.rating, in: 0.1...10_000, unit: inTable ? "" : "A", inTable: inTable, tell: { [model] in model.say($0) }) { v in model.change(id, "Rating", key: "rating", device: { $0.rating = v }) } }
    var curve: some View { Pick("Curve", device.curve, [("none", nil)] + Device.Curve.allCases.map { ($0.rawValue, Optional($0)) }, inTable: inTable) { v in model.change(id, "Curve", device: { $0.curve = v }) } }
    var poles: some View { Pick("Poles", device.poles, (1...4).map { ("\($0)", $0) }, inTable: inTable) { v in model.change(id, "Poles", device: { $0.poles = v }) } }
}
