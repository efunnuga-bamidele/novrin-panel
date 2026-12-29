import NovrinUI
import PanelCore
import PDFKit
import SwiftUI

// MARK: Circuits

/// The same circuits as on the board, as a table. The picked line has fields.
struct CircuitsPage: View {
    let model: PanelModel
    private struct Column { let title: String, width: Double }
    private static let columns = [Column(title: "No.", width: 54), Column(title: "Name", width: 150), Column(title: "Room", width: 112), Column(title: "Rating (A)", width: 66), Column(title: "Curve", width: 58), Column(title: "Poles", width: 46), Column(title: "Phase", width: 88),
                                  Column(title: "Cable size", width: 82), Column(title: "Load", width: 82), Column(title: "Current", width: 62), Column(title: "RCD", width: 82), Column(title: "Notes", width: 150)]
    private static let all = columns.reduce(0) { $0 + $1.width } + Double(columns.count - 1) * 8 + 28

    var body: some View {
        let p = model.project, wrong = model.badCircuits
        PaperPanel {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(p.circuits.count == 1 ? "1 circuit" : "\(p.circuits.count) circuits").font(.system(size: 16, weight: .medium))
                    Spacer()
                    if p.board.kind == .rail { Button("Number in Order") { model.renumber() }.disabled(p.circuits.isEmpty) }
                    Button("Delete") { model.deleteCircuit() }.disabled(model.circuit == nil)
                    Button("Add Circuit") { model.addCircuit() }
                }
                .buttonStyle(PaperButton()).padding(.horizontal, 14).padding(.vertical, 10)
                GeometryReader { g in
                    ScrollView(.horizontal) {
                        VStack(spacing: 0) {
                            HStack(spacing: 8) { ForEach(Array(Self.columns.enumerated()), id: \.offset) { i, c in cell(i) { Text(c.title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Tone.inkSecondary) } } }
                                .padding(.horizontal, 14).frame(height: 26).background(Tone.rule)
                            ScrollView {
                                LazyVStack(spacing: 0) { ForEach(p.sortedCircuits) { c in line(p, c, wrong) } }
                                if p.circuits.isEmpty { Hint("No circuits yet. A breaker on the board brings a circuit with it.").padding(20) }
                            }
                        }
                        .frame(width: max(Self.all, g.size.width))
                    }
                }
            }
        }
    }
    private func cell(_ i: Int, @ViewBuilder _ content: () -> some View) -> some View {
        content().frame(minWidth: Self.columns[i].width, maxWidth: i == 11 ? .infinity : Self.columns[i].width, alignment: .leading)
    }
    @ViewBuilder private func line(_ p: Project, _ c: Circuit, _ wrong: Set<Int>) -> some View {
        let on = model.pickedCircuit == c.id, d = p.device(c.breaker), l = p.load(c), bad = !on && wrong.contains(c.id)
        Group {
            if on {
                let f = CircuitFields(model: model, circuit: c, inTable: true)
                HStack(spacing: 8) {
                    cell(0) { if p.board.kind == .rail { f.number } else { words(p.number(c)) } }
                    cell(1) { f.name }; cell(2) { f.room }
                    if let d { let g = DeviceFields(model: model, device: d, inTable: true); cell(3) { g.rating }; cell(4) { if d.kind.hasCurve { g.curve } else { words("") } }; cell(5) { g.poles } } else { cell(3) { words("none") }; cell(4) { words("") }; cell(5) { words("") } }
                    cell(6) { if c.role != .dc, p.board.kind == .rail, p.supply.system != .one { f.phase } else { words(Lists.phase(p, c)) } }
                    cell(7) { f.cable }; cell(8) { f.load }
                    cell(9) { words(l.amps.map { Numbers.amps($0) } ?? "?") }
                    cell(10) { f.rcd }; cell(11) { f.notes }
                }
                .id(c.id)
            } else {
                Button { model.pick(circuit: c.id); model.tab = .selected } label: {
                    HStack(spacing: 8) {
                        cell(0) { HStack(spacing: 4) { if bad { Circle().fill(Color(hex: 0xC22B20)).frame(width: 7, height: 7) }; words(p.number(c), bold: true) } }
                        cell(1) { words(c.name) }; cell(2) { words(c.room) }
                        cell(3) { words(d == nil ? "none" : d?.rating.map { Numbers.plain($0) } ?? "?") }; cell(4) { words(d?.curve?.rawValue ?? "") }; cell(5) { words(d.map { "\($0.poles)" } ?? "") }
                        cell(6) { words(Lists.phase(p, c)) }; cell(7) { words(c.cable.map { CableSize.shown($0) } ?? "") }; cell(8) { words(c.load.map { Numbers.text($0) } ?? "") }
                        cell(9) { words(l.amps.map { Numbers.amps($0) } ?? "?") }; cell(10) { words(Lists.rcd(p, c)) }; cell(11) { words(c.notes.replacingOccurrences(of: "\n", with: " ")) }
                    }
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel([p.title(c), c.room, Lists.breaker(p, c), Lists.phase(p, c), bad ? "has a mistake" : ""].filter { !$0.isEmpty }.joined(separator: ", "))
            }
        }
        .padding(.horizontal, 14).frame(height: 36).background(on ? Color(hex: 0xFFE9DF) : .clear).overlay(alignment: .bottom) { Tone.rule.frame(height: 1) }
    }
    private func words(_ s: String, bold: Bool = false) -> some View { Text(s).font(.system(size: 12.5, weight: bold ? .semibold : .regular)).monospacedDigit().lineLimit(1).truncationMode(.tail).help(s) }
}

// MARK: Loads

struct LoadsPage: View {
    let model: PanelModel
    @State private var size: String?
    @State private var amps: Double?
    /// Makes the two fields new after a line was added.
    @State private var round = 0
    var body: some View {
        let p = model.project, s = model.sums
        PaperPanel {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let o = model.offer { offer(o) } else {
                        table(p, s)
                        HStack(spacing: 12) {
                            Text(evenness(p, s)).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            if p.supply.system != .one { Button("Spread the Circuits Better…") { model.makeOffer() }.buttonStyle(PaperButton()) }
                        }
                        VStack(alignment: .leading, spacing: 4) { ForEach(Paper.remarks(p, s), id: \.self) { Hint($0) } }
                        HStack(alignment: .top, spacing: 26) {
                            VStack(alignment: .leading, spacing: 10) {
                                Heading("Supply")
                                SupplyFields(model: model)
                                HStack(alignment: .top, spacing: 8) {
                                    ValueEntry("Usual power factor", p.supply.powerFactor, in: 0.01...1, isNeeded: true) { v in if let v { model.edit("Power factor", key: "pf") { $0.supply.powerFactor = v } } }
                                    ValueEntry(percent: "Usual diversity", p.supply.diversity, isNeeded: true) { v in if let v { model.edit("Diversity", key: "div") { $0.supply.diversity = v } } }
                                }
                                ValueEntry(percent: "Called uneven above", p.supply.unevenLimit, isNeeded: true) { v in if let v { model.edit("Limit", key: "limit") { $0.supply.unevenLimit = v } } }
                                Hint("Diversity is the part of the load that you expect at the same time. A circuit can have its own.")
                            }
                            .frame(maxWidth: 300)
                            cables(p)
                        }
                    }
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    private func evenness(_ p: Project, _ s: Sums) -> String {
        guard p.supply.system != .one else { return "With one phase there is nothing to spread." }
        return s.unevenness.map { "The lowest phase has \(Numbers.percent($0)) less than the highest." } ?? "No circuit with a load and a phase yet."
    }
    private func table(_ p: Project, _ s: Sums) -> some View {
        let rows = Paper.sumRows(p, s), most = max(s.lines.map(\.connectedAmps).max() ?? 0, 1)
        return VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                HStack(spacing: 8) {
                    ForEach(Array(r.enumerated()), id: \.offset) { j, t in Text(t).font(.system(size: i == 0 ? 11.5 : 14, weight: i == 0 || j == 0 || j == 4 ? .semibold : .regular)).foregroundStyle(i == 0 ? Tone.inkSecondary : Tone.ink).monospacedDigit().frame(width: j == 0 ? 74 : 98, alignment: .leading) }
                    if i > 0, i <= s.lines.count {
                        let l = s.lines[i - 1]
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4).fill(Tone.rule)
                                RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xF0B9A6)).frame(width: g.size.width * l.connectedAmps / most)
                                RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xB5452F)).frame(width: g.size.width * l.amps / most)
                            }
                        }
                        .frame(height: 14).accessibilityHidden(true)
                    } else { Spacer(minLength: 0) }
                }
                .frame(height: i == 0 ? 24 : 32).accessibilityElement(children: .combine)
                Tone.rule.frame(height: 1)
            }
        }
    }
    @ViewBuilder private func offer(_ o: Balance) -> some View {
        Text("Spread the circuits better?").font(.system(size: 18, weight: .medium)).accessibilityAddTraits(.isHeader)
        Text("Lowest phase below the highest: \(Numbers.percent(o.before)) now, \(Numbers.percent(o.after)) then.").font(.system(size: 14, weight: .medium))
        Text("Now: \(o.ampsBefore.map { Numbers.amps($0) }.joined(separator: " · "))\nThen: \(o.ampsAfter.map { Numbers.amps($0) }.joined(separator: " · "))").font(.system(size: 13)).monospacedDigit()
        VStack(spacing: 0) {
            ForEach(o.changes) { c in
                HStack { Text(c.title).font(.system(size: 13, weight: .medium)).lineLimit(1); Spacer(); Text("\(c.from)  →  \(c.to)").font(.system(size: 13)).monospacedDigit() }.padding(.horizontal, 10).frame(height: 30).accessibilityElement(children: .combine)
                Tone.rule.frame(height: 1)
            }
        }
        Hint("Nothing has changed yet. It counts only the loads you typed. On a real rail the busbar decides the phase of a breaker, so a qualified electrician must check whether these changes are possible.")
        HStack(spacing: 10) {
            Button("Make These Changes") { model.takeOffer() }
            Button("Leave It as It Is") { model.refuseOffer() }
        }
        .buttonStyle(PaperButton())
    }
    private func cables(_ p: Project) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading("Allowed current of cables")
            Hint("Type what your rules, the data sheet or your electrician allow for the way the cable is laid. The app knows no values of its own. A circuit can have its own value.")
            ForEach(p.cables, id: \.size) { l in
                HStack(spacing: 8) {
                    Text(CableSize.shown(l.size)).font(.system(size: 13, weight: .medium)).frame(width: 90, alignment: .leading)
                    ValueEntry("Allowed current for \(l.size)", l.allowed, in: 0.1...10_000, unit: "A", inTable: true, isNeeded: true, tell: { model.say($0) }) { v in model.edit("Allowed current", key: "cable \(l.size)") { $0.setAllowed(l.size, v ?? l.allowed) } }.frame(width: 100)
                    Button { model.edit("Remove cable size") { $0.setAllowed(l.size, nil) } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).accessibilityLabel("Remove \(l.size)")
                }
            }
            let open = Set(p.circuits.compactMap(\.cable)).subtracting(p.cables.map(\.size)).sorted { $0.compare($1, options: .numeric) == .orderedAscending }
            if !open.isEmpty { Hint("Without a value: " + open.map { CableSize.shown($0) }.joined(separator: ", ")) }
            HStack(alignment: .bottom, spacing: 8) {
                ValueEntry(title: "Cable size", value: size, hint: open.first.map { CableSize.shown($0) } ?? "", show: { CableSize.shown($0) }, read: { CableSize.read($0, american: p.supply.system == .two) }, set: { size = $0 }).frame(width: 110)
                ValueEntry("Allowed", amps, in: 0.1...10_000, unit: "A") { amps = $0 }.frame(width: 100)
                Button("Add") { if let size, let amps { model.edit("Add cable size") { $0.setAllowed(size, amps) }; self.size = nil; self.amps = nil; round += 1 } }.buttonStyle(PaperButton()).disabled(size == nil || amps == nil)
            }
            .id(round)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Print

struct PrintPage: View {
    @Bindable var model: PanelModel
    let actions: DocumentActions
    @State private var pdf: PDFDocument?
    @State private var number = 0
    @State private var isOld = true
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PaperPanel { ScrollView { options.padding(14) } }.frame(width: 236)
            VStack(spacing: 8) {
                Group {
                    if let pdf, let page = pdf.page(at: min(number, pdf.pageCount - 1)) {
                        Image(nsImage: page.thumbnail(of: NSSize(width: 1600, height: 1600), for: .mediaBox)).resizable().interpolation(.high).scaledToFit().shadow(color: .black.opacity(0.35), radius: 12, y: 5).opacity(isOld ? 0.5 : 1)
                            .accessibilityLabel("Page \(min(number, pdf.pageCount - 1) + 1): \(page.string?.prefix(300) ?? "")")
                    } else { ProgressView() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let n = pdf?.pageCount, n > 1 {
                    let now = min(number, n - 1)
                    HStack(spacing: 12) {
                        Button { number = max(0, now - 1) } label: { Image(systemName: "chevron.left") }.disabled(now == 0).accessibilityLabel("Page before")
                        Text("Page \(now + 1) of \(n)").monospacedDigit().font(.system(size: 13))
                        Button { number = min(n - 1, now + 1) } label: { Image(systemName: "chevron.right") }.disabled(now >= n - 1).accessibilityLabel("Next page")
                    }
                    .buttonStyle(.chip)
                }
            }
        }
        .task(id: Key(revision: model.revision, kind: model.paperKind, size: model.paperSize)) {
            isOld = true
            // Not for every key press
            if pdf != nil { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            let p = model.project, k = model.paperKind, s = model.paperSize
            let data = await Task.detached(priority: .userInitiated) { Paper.pdf(p, k, s) }.value
            guard !Task.isCancelled else { return }
            pdf = PDFDocument(data: data)
            isOld = false
        }
        .onChange(of: model.paperKind) { number = 0 }
    }
    private struct Key: Hashable { let revision: Int, kind: PaperKind, size: PaperSize }
    private var options: some View {
        let l = model.project.labels, rail = model.project.board.kind == .rail
        return VStack(alignment: .leading, spacing: 11) {
            Pick("Pages", model.paperKind, PaperKind.allCases.map { ($0.title, $0) }) { model.paperKind = $0 }
            Choice("Paper", PaperSize.allCases.map(\.title), PaperSize.allCases.firstIndex(of: model.paperSize)) { model.paperSize = PaperSize.allCases[$0] }
            VStack(spacing: 7) {
                Button { actions.print() } label: { Text("Print…").frame(maxWidth: .infinity) }
                Button { actions.export(.pdf) } label: { Text("Save as PDF…").frame(maxWidth: .infinity) }
                if model.paperKind == .all || model.paperKind == .circuits { Button { actions.export(.circuits) } label: { Text("Circuits as CSV…").frame(maxWidth: .infinity) } }
                if model.paperKind == .all || model.paperKind == .parts { Button { actions.export(.parts) } label: { Text("Parts as CSV…").frame(maxWidth: .infinity) } }
            }
            .buttonStyle(PaperButton())
            if model.paperKind == .all || model.paperKind.isTrueSize { Hint("Labels have their true size only at 100 %, without “fit to page”. Measure the ruler on the paper before you cut.") }
            if model.paperKind == .all || model.paperKind == .strips {
                Heading("Device labels").padding(.top, 4)
                if rail {
                    ValueEntry("Width of a module", l.moduleWidth, in: LabelSettings.moduleRange, unit: "mm", isNeeded: true) { v in if let v { model.edit("Width of a module", key: "mw") { $0.labels.moduleWidth = v } } }
                    ValueEntry("Height", l.height, in: LabelSettings.heightRange, unit: "mm", isNeeded: true) { v in if let v { model.edit("Height of labels", key: "lh") { $0.labels.height = v } } }
                    Hint("Many devices are 17.5 mm wide and not 18. Measure ten of them.")
                } else { ValueEntry("Width", l.spaceWidth, in: LabelSettings.spaceWidthRange, unit: "mm", isNeeded: true) { v in if let v { model.edit("Width of labels", key: "sw") { $0.labels.spaceWidth = v } } } }
            }
            if model.paperKind == .all || model.paperKind == .warnings { warnings(l) }
        }
    }
    @ViewBuilder private func warnings(_ l: LabelSettings) -> some View {
        Heading("Warning labels").padding(.top, 4)
        HStack(alignment: .top, spacing: 8) {
            ValueEntry("Width", l.warningWidth, in: LabelSettings.warningWidthRange, unit: "mm", isNeeded: true) { v in if let v { model.edit("Width of warnings", key: "ww") { $0.labels.warningWidth = v } } }
            ValueEntry("Height", l.warningHeight, in: LabelSettings.warningHeightRange, unit: "mm", isNeeded: true) { v in if let v { model.edit("Height of warnings", key: "wh") { $0.labels.warningHeight = v } } }
        }
        ForEach(Array(l.warnings.enumerated()), id: \.offset) { i, t in
            HStack(alignment: .top, spacing: 6) {
                TextEntry(title: "Warning \(i + 1)", text: t, lines: 1...4) { new in model.edit("Warning", key: "warning \(i)") { if $0.labels.warnings.indices.contains(i) { $0.labels.warnings[i] = Texts.line(new) } } }
                Button { model.edit("Remove warning") { if $0.labels.warnings.indices.contains(i) { $0.labels.warnings.remove(at: i) } } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).padding(.top, 22).accessibilityLabel("Remove warning \(i + 1)")
            }
        }
        Menu("Add a Warning") {
            ForEach(Labels.proposals.filter { !l.warnings.contains($0) }, id: \.self) { t in Button(t) { model.edit("Add warning") { $0.labels.warnings.append(t) } } }
            Divider()
            Button("Own text") { model.edit("Add warning") { $0.labels.warnings.append("Warning") } }
        }
        .fixedSize()
        Hint("The words are general. Your rules may ask for certain ones.")
    }
}
