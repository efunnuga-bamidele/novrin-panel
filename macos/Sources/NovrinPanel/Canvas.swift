import AppKit
import NovrinUI
import PanelCore
import SwiftUI

/// macOS has an old type with this name.
typealias Picture = PanelCore.Picture

struct CanvasView: NSViewRepresentable {
    let model: PanelModel
    let holder: CanvasHolder
    func makeNSView(context: Context) -> Canvas { let c = Canvas(model); holder.canvas = c; return c }
    func updateNSView(_ view: Canvas, context: Context) { holder.canvas = view }
}
/// Lets buttons, menus and the library reach the canvas.
@MainActor final class CanvasHolder {
    weak var canvas: Canvas?
    func focus() { if let canvas { canvas.window?.makeFirstResponder(canvas) } }
}

/// The board to scale, and below it the tray with the devices that have no place.
final class Canvas: NSView, NSMenuItemValidation {
    let model: PanelModel
    /// Points for a millimetre, and where the corner of the board is.
    private(set) var scale = 1.0
    private(set) var corner = CGPoint(x: 20, y: 20)
    private var isFitted = true
    /// The pointer and where it holds the device, in millimetres from its corner.
    private var grip = CGPoint.zero
    private var pressed: (id: Int, at: CGPoint)?

    init(_ model: PanelModel) {
        self.model = model
        super.init(frame: .zero)
        clipsToBounds = true
        watch()
    }
    required init?(coder: NSCoder) { fatalError("made in code only") }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    /// Draws again when anything it shows has changed.
    private func watch() {
        let size = Picture(model.project).size
        withObservationTracking {
            _ = (model.revision, model.pickedDevice, model.held, model.isLight, model.findings.count, model.isChecked)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.needsDisplay = true
                // The board has another size
                if Picture(self.model.project).size != size { if self.isFitted { self.fit() } else { self.settle() } }
                self.watch()
            }
        }
    }
    private var look: Look { model.isLight ? .light : .dark }

    // MARK: Zoom

    static let zooms = 0.15...8.0, trayHeight = 74.0
    /// The part of the view for the board.
    var field: CGRect { CGRect(x: 0, y: 0, width: bounds.width, height: max(40, bounds.height - Self.trayHeight)) }
    var trayRect: CGRect { CGRect(x: 0, y: bounds.height - Self.trayHeight, width: bounds.width, height: Self.trayHeight) }
    func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: corner.x + p.x * scale, y: corner.y + p.y * scale) }
    func toBoard(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - corner.x) / scale, y: (p.y - corner.y) / scale) }

    func zoom(to new: Double, around p: CGPoint? = nil) {
        let p = p ?? CGPoint(x: field.midX, y: field.midY), v = toBoard(p)
        scale = min(Self.zooms.upperBound, max(Self.zooms.lowerBound, new))
        corner = CGPoint(x: p.x - v.x * scale, y: p.y - v.y * scale)
        isFitted = false
        settle()
    }
    func zoom(by f: Double) { zoom(to: scale * f) }
    func fit() {
        let s = Picture(model.project).size, f = field
        isFitted = true
        guard f.width > 60, f.height > 60 else { return }
        scale = min(3, max(Self.zooms.lowerBound, min((f.width - 28) / s.width, (f.height - 28) / s.height)))
        corner = CGPoint(x: f.midX - s.width * scale / 2, y: f.midY - s.height * scale / 2)
        needsDisplay = true
    }
    /// A part of the board stays in sight.
    private func settle() {
        let s = Picture(model.project).size, f = field, edge = 80.0
        corner.x = min(f.width - edge, max(edge - s.width * scale, corner.x))
        corner.y = min(f.height - edge, max(edge - s.height * scale, corner.y))
        needsDisplay = true
    }
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        if isFitted { fit() } else { settle() }
    }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let p = model.project, picture = Picture(p), held = model.held
        c.setFillColor(look.ground)
        c.fill(bounds)
        c.saveGState()
        c.clip(to: field)
        c.translateBy(x: corner.x, y: corner.y)
        c.scaleBy(x: scale, y: scale)
        picture.draw(in: c, look: look, picked: Set([model.pickedDevice].compactMap { $0 }), hidden: held?.device.id, bad: model.bad)
        if let h = held {
            if let place = h.place { picture.draw(h.device, at: place, in: c, look: look, isPicked: true) }
        }
        c.restoreGState()
        drawTray(c, picture)
        if let h = held, h.place == nil || h.isOverTray {
            // Hangs at the pointer where it cannot be put down
            c.saveGState()
            c.setAlpha(0.6)
            let from = picture.rect(h.device, at: usual(h.device)).origin, at = toView(h.corner)
            c.translateBy(x: at.x - from.x * scale, y: at.y - from.y * scale)
            c.scaleBy(x: scale, y: scale)
            picture.draw(h.device, at: usual(h.device), in: c, look: look, isPicked: true)
            c.restoreGState()
        }
    }
    /// Some place, only to draw a device that has none.
    private func usual(_ d: Device) -> Place { model.project.board.kind == .rail ? .rail(row: 0, at: 0) : .space(1) }
    /// The part of a drawn device that counts: its body.
    private func body(_ d: Device) -> CGSize { Picture(model.project).rect(d, at: usual(d)).size }

    func trayRects() -> [(Device, CGRect)] {
        var x = 100.0
        return model.tray.filter { $0.id != model.held?.device.id }.map { d in
            let s = body(d), k = min(54 / s.height, 0.9), r = CGRect(x: x, y: trayRect.minY + 10, width: s.width * k + 5 + Letters.width(model.project.title(d), 12), height: s.height * k)
            x = r.maxX + 14
            return (d, r)
        }
    }
    private func drawTray(_ c: CGContext, _ picture: Picture) {
        let t = trayRect, over = model.held?.isOverTray == true
        c.setFillColor(look.plate); c.fill(t)
        c.setFillColor(over ? look.mark : look.edge); c.fill(CGRect(x: t.minX, y: t.minY, width: t.width, height: over ? 3 : 1))
        let isEmpty = model.tray.isEmpty
        Letters.draw(isEmpty ? "Tray. Drag a device here to take it off the board." : "Tray: not on the board", in: c, box: CGRect(x: 14, y: t.minY + 8, width: isEmpty ? min(400, t.width - 28) : 78, height: t.height - 16), largest: 12.5, smallest: 11, side: .left, bold: !isEmpty, colour: isEmpty ? look.faint : look.ink)
        for (d, r) in trayRects() where r.minX < t.maxX {
            let from = picture.rect(d, at: usual(d)), k = r.height / from.height
            Letters.draw(model.project.title(d), in: c, at: CGPoint(x: r.minX + from.width * k + 5, y: r.midY + 4), size: 12, colour: look.ink)
            c.saveGState()
            // Without its label
            c.clip(to: CGRect(x: r.minX - 2, y: r.minY - 2, width: from.width * k + 4, height: r.height + 4))
            c.translateBy(x: r.minX - from.minX * k, y: r.minY - from.minY * k)
            c.scaleBy(x: k, y: k)
            picture.draw(d, at: usual(d), in: c, look: look, isPicked: d.id == model.pickedDevice, isBad: true)
            c.restoreGState()
        }
    }

    // MARK: Mouse

    private func place(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    private func hit(_ p: CGPoint) -> Device? {
        if trayRect.contains(p) { return trayRects().first { $0.1.contains(p) }?.0 }
        return Picture(model.project).device(at: toBoard(p))
    }
    /// A device hangs with its middle at the pointer.
    func carry(_ p: CGPoint) {
        model.carry(to: CGPoint(x: toBoard(p).x - grip.x, y: toBoard(p).y - grip.y), overTray: bounds.contains(p) && trayRect.contains(p))
        NSCursor.closedHand.set()
    }
    /// From the library: `p` is in the window's coordinates.
    func carryNew(fromWindow p: CGPoint) {
        guard let d = model.held?.device else { return }
        let s = body(d)
        grip = CGPoint(x: s.width / 2, y: s.height / 2)
        carry(convert(p, from: nil))
    }
    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        let p = place(e), d = hit(p)
        model.pick(device: d?.id)
        if d != nil { model.tab = .selected }
        if e.clickCount == 2, d != nil { model.wants = model.circuit == nil ? .deviceName : .circuitName; return }
        pressed = d.map { ($0.id, p) }
    }
    override func mouseDragged(with e: NSEvent) {
        let p = place(e)
        if model.held == nil, let (id, from) = pressed, hypot(p.x - from.x, p.y - from.y) > 3, let d = model.project.device(id) {
            let s = body(d)
            if let place = d.place {
                let r = Picture(model.project).rect(d, at: place), at = toBoard(from)
                grip = CGPoint(x: min(max(0, at.x - r.minX), r.width), y: min(max(0, at.y - r.minY), r.height))
            } else { grip = CGPoint(x: s.width / 2, y: s.height / 2) }
            model.hold(id, corner: CGPoint(x: toBoard(p).x - grip.x, y: toBoard(p).y - grip.y))
        }
        if model.held != nil { carry(p) }
    }
    override func mouseUp(with e: NSEvent) {
        pressed = nil
        guard model.held != nil else { return }
        carry(place(e))
        model.letGo()
        NSCursor.arrow.set()
    }
    override func otherMouseDragged(with e: NSEvent) { corner.x += e.deltaX; corner.y += e.deltaY; isFitted = false; settle() }
    override func scrollWheel(with e: NSEvent) {
        let k = e.hasPreciseScrollingDeltas ? 1.0 : 12
        if e.modifierFlags.contains(.command) { return zoom(to: scale * exp(e.scrollingDeltaY * k * 0.006), around: place(e)) }
        corner.x += e.scrollingDeltaX * k
        corner.y += e.scrollingDeltaY * k
        isFitted = false
        settle()
    }
    override func magnify(with e: NSEvent) { zoom(to: scale * (1 + e.magnification), around: place(e)) }
    override func menu(for e: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        guard model.held == nil, let d = hit(place(e)) else { return nil }
        model.pick(device: d.id)
        let m = NSMenu()
        for c in [Command.duplicate, .takeOff, .closeGaps, .delete] where c.isPossible(model, typing: false) { m.addItem(c.item()) }
        return m
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool { true }

    // MARK: Keys

    override func keyDown(with e: NSEvent) {
        guard e.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: e) }
        switch e.keyCode {
        case 123: model.nudge(-1, 0)
        case 124: model.nudge(1, 0)
        case 125: model.nudge(0, 1)
        case 126: model.nudge(0, -1)
        case 53: model.escape()
        case 36, 76: if model.device != nil { model.tab = .selected; model.wants = model.circuit == nil ? .deviceName : .circuitName }
        case 51, 117: model.delete()
        default: super.keyDown(with: e)
        }
    }

    // MARK: VoiceOver

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? {
        let p = model.project
        return "\(Lists.boardTitle(p)). \(p.devices.count) devices, \(p.roomText(p.room.free)) free."
    }
    override func accessibilityChildren() -> [Any]? {
        guard let window else { return nil }
        let p = model.project, picture = Picture(p), tray = Dictionary(trayRects().map { ($0.0.id, $0.1) }, uniquingKeysWith: { a, _ in a })
        return p.devices.map { d in
            var r = tray[d.id] ?? .zero
            if let place = d.place { let b = picture.rect(d, at: place); r = CGRect(origin: toView(b.origin), size: CGSize(width: b.width * scale, height: b.height * scale)) }
            let where_ = switch d.place { case .rail(let row, let at)?: "row \(row + 1), module \(Numbers.plain(Double(at) / 2 + 1))"; case .space?: "space " + p.spaces(d).map(String.init).joined(separator: ", "); case .main?: "main breaker place"; case nil: "not on the board" }
            let e = DeviceElement()
            e.setAccessibilityParent(self)
            e.setAccessibilityRole(.button)
            e.setAccessibilityLabel([d.name, d.summary, where_, p.circuit(behind: d.id).map(p.title) ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
            e.setAccessibilityFrame(window.convertToScreen(convert(r, to: nil)))
            e.press = { [weak model] in model?.pick(device: d.id); model?.tab = .selected }
            return e
        }
    }
    private final class DeviceElement: NSAccessibilityElement {
        var press: () -> Void = {}
        override func accessibilityPerformPress() -> Bool { press(); return true }
    }
}
extension Canvas {
    /// From SwiftUI, whose window coordinates begin at the top.
    func carryNew(fromTop p: CGPoint) { if let h = window?.contentView?.bounds.height { carryNew(fromWindow: CGPoint(x: p.x, y: h - p.y)) } }
}
