import NovrinUI
import PanelCore
import SwiftUI

struct RootView: View {
    @Bindable var model: PanelModel
    let keeper: Keeper
    let holder: CanvasHolder
    let actions: DocumentActions

    var body: some View {
        ZStack(alignment: .top) {
            Backdrop(.ember)
            VStack(spacing: 9) {
                if let p = keeper.problem { ProblemView(problem: p, actions: actions) }
                if model.showsStart { StartView(model: model, actions: actions) } else {
                    HStack(spacing: 12) {
                        if model.page == .board { Library(model: model, holder: holder).frame(width: 184) }
                        VStack(spacing: 9) {
                            Bar(model: model, holder: holder)
                            switch model.page {
                            case .board:
                                CanvasView(model: model, holder: holder)
                                    .clipShape(.rect(cornerRadius: 14, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Tone.edge))
                            case .circuits: CircuitsPage(model: model)
                            case .loads: LoadsPage(model: model)
                            case .print: PrintPage(model: model, actions: actions)
                            }
                            Text(model.said.isEmpty ? Self.usual(model) : model.said).font(.system(size: 12)).foregroundStyle(model.said.isEmpty ? Tone.secondary : .white).lineLimit(2).frame(maxWidth: .infinity, minHeight: 16, alignment: .leading)
                        }
                        Inspector(model: model, holder: holder).frame(width: 276)
                    }
                }
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.shield.fill").foregroundStyle(Tone.warning).accessibilityHidden(true)
                    Text(Checks.caution).font(.system(size: 11.5)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
            }
            .padding(EdgeInsets(top: 42, leading: 14, bottom: 10, trailing: 14))
            HStack(spacing: 6) {
                Text(keeper.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(state).font(.system(size: 12)).foregroundStyle(keeper.problem == nil ? Tone.secondary : Tone.warning)
            }
            .frame(maxWidth: 460).frame(height: 40).accessibilityElement(children: .combine)
        }
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .tint(Palette.ember.bright)
        .environment(\.palette, .ember)
        .environment(\.colorScheme, .dark)
    }
    private static func usual(_ m: PanelModel) -> String {
        let r = m.project.room
        return m.page == .board ? "\(m.project.roomText(r.free)) free of \(m.project.roomText(r.all)). Drag a device to its place, or click it for the first free one." : ""
    }
    private var state: String {
        if keeper.problem != nil { return "not in its file" }
        if keeper.url == nil { return keeper.hasUnsaved ? "not saved in a file yet" : "" }
        return keeper.hasUnsaved ? "saving…" : "saved"
    }
}

/// What the document window can do. Set by the window.
@MainActor final class DocumentActions {
    var save: () -> Void = {}, saveAs: () -> Void = {}, replace: () -> Void = {}, readAgain: () -> Void = {}, print: () -> Void = {}
    var export: (DocumentWindow.Kind) -> Void = { _ in }
}

private struct ProblemView: View {
    let problem: Keeper.Problem
    let actions: DocumentActions
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tone.warning).accessibilityHidden(true)
                Text(problem.text).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            HStack(spacing: 8) {
                Button("Save as New File…", action: actions.saveAs).buttonStyle(.chip)
                switch problem.kind {
                case .changedOutside:
                    Button("Open the File’s Version", action: actions.readAgain).buttonStyle(.chip)
                    Button("Replace the File", action: actions.replace).buttonStyle(.chip)
                case .gone: Button("Save There Again", action: actions.replace).buttonStyle(.chip)
                default: Button("Try Again", action: actions.save).buttonStyle(.chip)
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.ember.dark.opacity(0.75), in: .rect(cornerRadius: 12))
    }
}

// MARK: Start

private struct StartView: View {
    let model: PanelModel
    let actions: DocumentActions
    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Text("Novrin Panel").font(.system(size: 34, weight: .light)).accessibilityAddTraits(.isHeader)
                Text("Plan the devices, circuits and labels of a distribution board. Begin with:").font(.system(size: 15)).foregroundStyle(Tone.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                ForEach(Template.allCases, id: \.self) { t in
                    Button { model.begin(t, date: Date.now.formatted(.iso8601.year().month().day())) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            BoardPicture(project: t.project).frame(height: 118).frame(maxWidth: .infinity)
                            Text(t.title).font(.system(size: 15, weight: .semibold))
                            Text(t.note).font(.system(size: 12)).foregroundStyle(Tone.secondary).multilineTextAlignment(.leading).lineLimit(2)
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white.opacity(0.1), in: .rect(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Tone.edge)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("\(t.title). \(t.note)")
                }
            }
            .frame(maxWidth: 900)
            Hint("The loads in the examples are invented. To open a board of yours, choose File, Open.").frame(maxWidth: 900)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
private struct BoardPicture: View {
    let project: Project
    var body: some View {
        SwiftUI.Canvas { context, size in
            let picture = Picture(project), s = picture.size, k = min(size.width / s.width, size.height / s.height)
            context.withCGContext { c in
                c.translateBy(x: (size.width - s.width * k) / 2, y: (size.height - s.height * k) / 2)
                c.scaleBy(x: k, y: k)
                picture.draw(in: c, look: .light)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Library

private struct Library: View {
    let model: PanelModel
    let holder: CanvasHolder
    @State private var width = 4
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                Heading("Devices").padding(.top, 6)
                row(.main, [1, 2, 3, 4]); row(.breaker, [1, 2, 3, 4]); row(.rcd, [2, 4]); row(.rcbo, [1, 2, 3, 4])
                Heading("Others").padding(.top, 8)
                ForEach([Device.Kind.surge, .contactor, .relay, .meter, .terminal, .blank], id: \.self) { single($0) }
                Heading("Own device").padding(.top, 8)
                ValueEntry(modules: "Width", width) { width = $0 }
                single(.own, width: width)
            }
            .padding(.bottom, 8)
        }
        .scrollIndicators(.never).accessibilityElement(children: .contain).accessibilityLabel("Devices")
    }
    private func row(_ k: Device.Kind, _ poles: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(k.title).font(.system(size: 12.5, weight: .medium))
            HStack(spacing: 4) { ForEach(poles, id: \.self) { n in tile(k, n, nil, "\(k.title), \(n == 1 ? "1 pole" : "\(n) poles")") { Text("\(n)P").font(.system(size: 12.5, weight: .semibold)).frame(maxWidth: .infinity) } } }
        }
        .padding(8).background(.white.opacity(0.07), in: .rect(cornerRadius: 10))
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(Color(cgColor: Look.accent(k))).frame(width: 3).padding(.vertical, 9) }
    }
    private func single(_ k: Device.Kind, width: Int? = nil) -> some View {
        tile(k, 1, width, k.title) { HStack { RoundedRectangle(cornerRadius: 2).fill(Color(cgColor: Look.accent(k))).frame(width: 3, height: 14); Text(k.title).font(.system(size: 12.5, weight: .medium)); Spacer(minLength: 0) } }
    }
    private func tile(_ k: Device.Kind, _ poles: Int, _ width: Int?, _ title: String, @ViewBuilder _ label: () -> some View) -> some View {
        Button { model.add(k, poles: poles, width: width); holder.focus() } label: {
            label().padding(.horizontal, 7).frame(height: 28).background(.white.opacity(0.14), in: .rect(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.14))).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Add \(title)").help("\(title): click, or drag it to its place")
        // Not in the way of a click
        .highPriorityGesture(DragGesture(minimumDistance: 4, coordinateSpace: .global).onChanged { g in
            if model.held == nil { model.hold(new: k, poles: poles, width: width) }
            holder.canvas?.carryNew(fromTop: g.location)
        }.onEnded { g in
            holder.canvas?.carryNew(fromTop: g.location)
            model.letGo()
            NSCursor.arrow.set()
            holder.focus()
        })
    }
}

// MARK: Bar

private struct Bar: View {
    let model: PanelModel
    let holder: CanvasHolder
    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(PanelModel.Page.allCases, id: \.self) { p in
                    let on = model.page == p
                    Button { model.page = p } label: { Text(p.rawValue).font(.system(size: 13, weight: .semibold)).fixedSize().padding(.horizontal, 12).frame(height: 28).background(.white.opacity(on ? 0.3 : 0), in: .rect(cornerRadius: 8)).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Page \(p.rawValue)").accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2).background(.white.opacity(0.1), in: .rect(cornerRadius: 10))
            Spacer(minLength: 4)
            icon("arrow.uturn.backward", "Undo" + (model.undoTitle.map { " \($0)" } ?? ""), model.undoTitle != nil) { model.undo() }
            icon("arrow.uturn.forward", "Redo" + (model.redoTitle.map { " \($0)" } ?? ""), model.redoTitle != nil) { model.redo() }
            if model.page == .board {
                icon("plus.square.on.square", "Duplicate (⌘D)", model.device != nil) { model.duplicate() }
                icon("trash", "Delete (⌫)", model.device != nil) { model.delete() }
                icon("minus.magnifyingglass", "Zoom out (⌘−)", true) { holder.canvas?.zoom(by: 0.8) }
                icon("plus.magnifyingglass", "Zoom in (⌘+)", true) { holder.canvas?.zoom(by: 1.25) }
                icon("arrow.up.left.and.down.right.and.arrow.up.right.and.down.left", "Whole board (⌘0)", true) { holder.canvas?.fit() }
            }
        }
    }
    private func icon(_ symbol: String, _ help: String, _ on: Bool, _ action: @escaping () -> Void) -> some View { IconButton(symbol: symbol, help: help) { action(); holder.focus() }.disabled(!on) }
}

// MARK: Right side

private struct Inspector: View {
    @Bindable var model: PanelModel
    let holder: CanvasHolder
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 2) {
                ForEach(PanelModel.Tab.allCases, id: \.self) { t in
                    let on = model.tab == t, n = model.mistakes + model.looks
                    Button { model.tab = t } label: {
                        HStack(spacing: 4) {
                            Text(t.rawValue).font(.system(size: 12, weight: on ? .semibold : .regular)).fixedSize()
                            if t == .checks, n > 0 { Text("\(n)").font(.system(size: 10, weight: .bold)).foregroundStyle(.black).padding(.horizontal, 5).padding(.vertical, 1).background(model.mistakes > 0 ? Color(hex: 0xFF9C8C) : Tone.warning, in: .capsule) }
                        }
                        .frame(maxWidth: .infinity).frame(height: 28).background(.white.opacity(on ? 0.24 : 0), in: .rect(cornerRadius: 8)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2).background(.white.opacity(0.08), in: .rect(cornerRadius: 10))
            switch model.tab {
            case .selected: ScrollView { SelectedView(model: model).padding(.bottom, 8) }.scrollIndicators(.never)
            case .board: ScrollView { SettingsView(model: model).padding(.bottom, 8) }.scrollIndicators(.never)
            case .checks: ChecksView(model: model)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct SelectedView: View {
    let model: PanelModel
    @FocusState private var focus: PanelModel.Field?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let d = model.device { device(d).id("device \(d.id)") }
            if let c = model.circuit { circuit(c).id("circuit \(c.id)") }
            if let d = model.device { if model.circuit != nil { Heading("For the parts list").padding(.top, 4) }; more(d).id("more \(d.id)") }
            if model.device == nil, model.circuit == nil { Hint("Nothing is selected. Click a device on the board or a line in the table.") }
        }
        .onChange(of: model.wants, initial: true) { take() }
    }
    private func take() {
        guard let w = model.wants else { return }
        // The field may be new and not there yet
        Task { focus = w; model.wants = nil }
    }
    @ViewBuilder private func device(_ d: Device) -> some View {
        let f = DeviceFields(model: model, device: d), p = model.project
        Pick("Device", d.kind, Device.Kind.allCases.map { ($0.title, $0) }) { k in model.change(d.id, "Kind of device", device: { $0.kind = k }) }
        HStack(alignment: .top, spacing: 8) {
            TextEntry(title: "Name", text: d.name) { t in model.change(d.id, "Name", key: "name", device: { $0.name = t }) }.focused($focus, equals: .deviceName)
            if d.kind.hasPoles { f.poles }
        }
        if d.kind.hasRating { HStack(alignment: .top, spacing: 8) { f.rating; if d.kind.hasCurve { f.curve } } }
        if d.kind.hasLeakage {
            HStack(alignment: .top, spacing: 8) {
                ValueEntry("Leakage current", d.leakage, in: 1...100_000, unit: "mA") { v in model.change(d.id, "Leakage current", key: "leakage", device: { $0.leakage = v }) }
                Pick("Type", d.leakageType, [("none", nil)] + Device.LeakageType.allCases.map { ($0.rawValue, Optional($0)) }) { v in model.change(d.id, "Type", device: { $0.leakageType = v }) }
            }
        }
        if p.board.kind == .rail || !d.kind.isAsWideAsItsPoles { ValueEntry(modules: "Width", d.width) { v in model.change(d.id, "Width", key: "width", device: { $0.width = v }) } }
        if d.place == nil { Hint("It lies in the tray. Drag it to a free place.") }
        if d.kind == .rcd { protects(d) }
        if d.kind.feedsCircuit, model.circuit == nil {
            Button("Add a Circuit") {
                var id = 0
                model.edit("Add circuit") { p in var c = Circuit(id: p.nextID); c.number = p.freeNumber; c.breaker = d.id; id = c.id; p.circuits.append(c) }
                model.pick(circuit: id)
            }.buttonStyle(.chip)
        }
    }
    @ViewBuilder private func more(_ d: Device) -> some View {
        TextEntry(title: d.kind == .own || d.kind == .blank ? "What it is" : "Text on the device", text: d.text) { t in model.change(d.id, "Text", key: "text", device: { $0.text = t }) }
        TextEntry(title: "Order number", text: d.order) { t in model.change(d.id, "Order number", key: "order", device: { $0.order = t }) }
    }
    @ViewBuilder private func protects(_ d: Device) -> some View {
        let p = model.project, behind = p.circuits(behindRCD: d.id), s = Sums(p, behind)
        Heading("Circuits behind it").padding(.top, 4)
        if !s.counted.isEmpty { Hint("Together at most \(Numbers.amps(s.highest)) in one line, with diversity" + (s.hasGaps ? ", without \(s.withoutLoad.count + s.withoutPhase.count) that cannot be counted." : ".")) }
        ForEach(p.sortedCircuits) { c in
            Toggle(p.title(c), isOn: Binding { c.rcd == d.id } set: { on in model.change(c.id, "RCD", circuit: { $0.rcd = on ? d.id : nil }); model.pick(device: d.id) }).toggleStyle(.checkbox).font(.system(size: 12)).lineLimit(1)
        }
        if p.circuits.isEmpty { Hint("There are no circuits yet.") }
    }
    @ViewBuilder private func circuit(_ c: Circuit) -> some View {
        let f = CircuitFields(model: model, circuit: c), p = model.project, l = p.load(c), isRail = p.board.kind == .rail
        Heading("Circuit").padding(.top, 4)
        if isRail { HStack(alignment: .top, spacing: 8) { f.number.frame(width: 70); f.name.focused($focus, equals: .circuitName) } } else { f.name.focused($focus, equals: .circuitName) }
        f.room
        Pick("Breaker", c.breaker, [("none", nil)] + p.devices.filter { $0.kind.feedsCircuit }.map { (p.title($0) + (p.circuit(behind: $0.id).map { $0.id == c.id ? "" : " (now \(p.title($0)))" } ?? ""), Optional($0.id)) }) { v in model.connect(c.id, to: v) }
        if c.breaker == nil { Button("Add a Breaker") { model.addBreaker(to: c.id) }.buttonStyle(.chip) }
        Pick("Kind", c.role, Circuit.Role.allCases.map { ($0.title, $0) }) { r in model.change(c.id, "Kind of circuit", circuit: { $0.role = r }) }
        if c.role == .dc { ValueEntry("Voltage", c.voltage, in: 1...2000, unit: "V") { v in model.change(c.id, "Voltage", key: "voltage", circuit: { $0.voltage = v }) } }
        else if isRail, p.supply.system != .one { f.phase }
        else { let t = p.supply.name(p.lines(c)); Hint(t.isEmpty ? "Phase: not known, the breaker has no place" + (p.device(c.breaker)?.place == nil ? "." : " with one line for each pole.") : "Phase: \(t)" + (isRail ? "" : ", from its space")) }
        f.load
        Text(l.amps.map { "Current: \(Numbers.amps($0))" } ?? (l.gap == .noLoad ? "Current: not known without a load" : l.gap == .noVoltage ? "Current: not known without a voltage" : "Current: not known without a phase")).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
        if c.role != .dc {
            HStack(alignment: .top, spacing: 8) {
                ValueEntry("Power factor", c.powerFactor, in: 0.01...1, hint: Numbers.plain(p.supply.powerFactor)) { v in model.change(c.id, "Power factor", key: "pf", circuit: { $0.powerFactor = v }) }
                ValueEntry(percent: "Diversity", c.diversity, hint: Numbers.plain(p.supply.diversity * 100)) { v in model.change(c.id, "Diversity", key: "diversity", circuit: { $0.diversity = v }) }
            }
        }
        HStack(alignment: .top, spacing: 8) {
            f.cable
            ValueEntry("Allowed current", c.allowed, in: 0.1...10_000, unit: "A", hint: c.cable.flatMap { s in p.cables.first { $0.size == s } }.map { Numbers.plain($0.allowed) } ?? "") { v in model.change(c.id, "Allowed current", key: "allowed", circuit: { $0.allowed = v }) }
        }
        TextEntry(title: "Cable", text: c.cableType) { t in model.change(c.id, "Cable", key: "cabletype", circuit: { $0.cableType = t }) }
        f.rcd
        f.notes
        if c.breaker == nil { Button("Delete Circuit") { model.deleteCircuit() }.buttonStyle(.chip) }
    }
}

private struct SettingsView: View {
    let model: PanelModel
    var body: some View {
        let p = model.project, b = p.board
        VStack(alignment: .leading, spacing: 11) {
            Choice("Kind of board", ["DIN rail", "American"], b.kind == .rail ? 0 : 1) { i in model.perform("Kind of board") { q -> String in q.change(board: { $0.kind = i == 0 ? .rail : .spaces }) } }
            if b.kind == .rail {
                Pick("Usual sizes", Size(b.rows, b.modules), Self.sizes(b)) { s in model.perform("Size of the board") { q -> String in q.change(board: { $0.rows = s.rows; $0.modules = s.modules }) } }
                HStack(alignment: .top, spacing: 8) {
                    ValueEntry("Rows", b.rows, in: Board.rowsRange) { v in model.perform("Rows", key: "rows") { q -> String in q.change(board: { $0.rows = v }) } }
                    ValueEntry("Modules in a row", b.modules, in: Board.modulesRange) { v in model.perform("Modules", key: "modules") { q -> String in q.change(board: { $0.modules = v }) } }
                }
                ValueEntry("From rail to rail", b.pitch, in: Board.pitchRange, unit: "mm", isNeeded: true) { v in if let v { model.edit("Distance of the rails", key: "pitch") { $0.board.pitch = v } } }
            } else {
                ValueEntry("Spaces", b.spaces, in: Board.spacesRange, isEven: true) { v in model.perform("Spaces", key: "spaces") { q -> String in q.change(board: { $0.spaces = v }) } }
                Toggle("Place for a main breaker", isOn: Binding { b.hasMain } set: { on in model.perform("Main breaker place") { q -> String in q.change(board: { $0.hasMain = on }) } }).toggleStyle(.checkbox).font(.system(size: 13))
            }
            Hint("\(p.roomText(p.room.free)) free of \(p.roomText(p.room.all)).")
            Heading("Supply").padding(.top, 6)
            SupplyFields(model: model)
            Heading("Title block, on all pages").padding(.top, 6)
            ForEach(TitleBlock.fields, id: \.key) { f in TextEntry(title: f.title, text: p.titleBlock[keyPath: f.path]) { t in model.edit(f.title, key: f.key) { $0.titleBlock[keyPath: f.path] = t } } }
        }
    }
    private struct Size: Hashable { let rows, modules: Int; init(_ r: Int, _ m: Int) { rows = r; modules = m } }
    private static func sizes(_ b: Board) -> [(String, Size)] {
        var all = [(1, 8), (1, 12), (2, 12), (3, 12), (4, 12), (2, 18), (3, 18), (4, 18), (3, 24), (4, 24), (6, 24)].map { Size($0.0, $0.1) }
        let now = Size(b.rows, b.modules)
        if !all.contains(now) { all.insert(now, at: 0) }
        return all.map { ("\($0.rows) × \($0.modules) modules", $0) }
    }
}
struct SupplyFields: View {
    let model: PanelModel
    var body: some View {
        let s = model.project.supply
        VStack(alignment: .leading, spacing: 10) {
            Pick("System", s.system, Supply.System.allCases.map { ($0.title, $0) }) { v in model.perform("System") { p -> String in p.change(system: v) } }
            HStack(alignment: .top, spacing: 8) {
                ValueEntry("Line to neutral", s.lineToNeutral, in: 1...2000, unit: "V", isNeeded: true) { v in if let v { model.edit("Voltage", key: "v1") { $0.supply.lineToNeutral = v } } }
                if s.system != .one { ValueEntry("Line to line", s.lineToLine, in: 1...2000, unit: "V", isNeeded: true) { v in if let v { model.edit("Voltage", key: "v2") { $0.supply.lineToLine = v } } } }
            }
        }
    }
}

private struct ChecksView: View {
    let model: PanelModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let m = model.mistakes, l = model.looks, empty = model.project.devices.isEmpty && model.project.circuits.isEmpty
            HStack(spacing: 7) {
                Text(!model.isChecked ? "Checking…" : empty ? "Nothing to check yet" : m + l == 0 ? "Nothing found by these checks" : [m > 0 ? "\(m) mistake\(m == 1 ? "" : "s")" : "", l > 0 ? "\(l) to look at" : ""].filter { !$0.isEmpty }.joined(separator: ", ")).font(.system(size: 16, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                if !model.isChecked { ProgressView().controlSize(.mini) }
            }
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(Array(model.findings.enumerated()), id: \.offset) { _, f in
                        Button { model.show(f) } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: f.kind == .mistake ? "xmark.octagon.fill" : f.kind == .look ? "exclamationmark.triangle.fill" : "info.circle").foregroundStyle(f.kind == .mistake ? Color(hex: 0xFF9C8C) : f.kind == .look ? Tone.warning : Tone.secondary).font(.system(size: 12)).padding(.top, 1)
                                Text(f.text).font(.system(size: 12)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(9).background(.white.opacity(0.08), in: .rect(cornerRadius: 9)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("\(f.kind == .mistake ? "Mistake" : f.kind == .look ? "To look at" : "To know"): \(f.text)").accessibilityHint("Shows the place")
                    }
                }
            }
        }
    }
}
