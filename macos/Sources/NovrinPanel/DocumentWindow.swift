import AppKit
import NovrinUI
import PDFKit
import PanelCore
import UniformTypeIdentifiers

/// A window with one board.
@MainActor final class DocumentWindow: NSObject, NSWindowDelegate {
    let model: PanelModel
    let keeper: Keeper
    let holder = CanvasHolder()
    let window: NSWindow
    var onClose: (DocumentWindow) -> Void = { _ in }
    /// Asks for a place. Tests answer by themselves.
    var askPlace: (NSSavePanel) -> URL? = { $0.runModal() == .OK ? $0.url : nil }
    var ask: (NSAlert) -> NSApplication.ModalResponse = { $0.runModal() }
    /// Is this file open in another window?
    var isOpenElsewhere: (URL) -> Bool = { _ in false }
    static let type = UTType(filenameExtension: FileFormat.ending) ?? .json

    init(_ model: PanelModel, _ keeper: Keeper) {
        self.model = model
        self.keeper = keeper
        let actions = DocumentActions()
        window = AppWindow.make(title: "Novrin Panel", minimum: NSSize(width: 1080, height: 660), content: RootView(model: model, keeper: keeper, holder: holder, actions: actions))
        super.init()
        window.delegate = self
        window.tabbingMode = .disallowed
        actions.save = { [weak self] in self?.save() }
        actions.saveAs = { [weak self] in self?.saveAs() }
        actions.replace = { [weak self] in guard let self, let url = keeper.url else { return }; keeper.save(as: url); named() }
        actions.readAgain = { [weak self] in self?.readAgain() }
        actions.export = { [weak self] in self?.export($0) }
        actions.print = { [weak self] in self?.printPages() }
        named()
    }
    func show(after other: NSWindow? = nil) {
        if let other { window.setFrameOrigin(NSPoint(x: other.frame.minX + 26, y: other.frame.minY - 26)) }
        window.makeKeyAndOrderFront(nil)
        ready()
    }
    func ready() {
        window.contentView?.layoutSubtreeIfNeeded()
        holder.canvas?.fit()
        holder.focus()
    }
    private func named() {
        window.title = keeper.name
        window.representedURL = keeper.url
        if let url = keeper.url { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
    }

    // MARK: Saving

    /// Text that is still being composed goes into the board first.
    private func endTyping() { if window.firstResponder is NSText { window.makeFirstResponder(nil) } }
    @discardableResult func save() -> Bool {
        endTyping()
        if keeper.url == nil || keeper.problem?.kind == .gone { return saveAs() }
        return keeper.saveNow()
    }
    @discardableResult func saveAs() -> Bool {
        endTyping()
        let p = NSSavePanel()
        p.allowedContentTypes = [Self.type]
        p.nameFieldStringValue = keeper.name
        if let url = keeper.url { p.directoryURL = url.deletingLastPathComponent() }
        guard let url = askPlace(p) else { return false }
        guard !isOpenElsewhere(url) else { alert("“\(url.lastPathComponent)” is open in another window.", "Choose another name, or close that window first."); return false }
        let done = keeper.save(as: url)
        if done { named() }
        return done
    }
    private func readAgain() {
        do throws(Trouble) { try keeper.readAgain() } catch { alert("The file cannot be opened.", error.text + " Your board is still here.") }
    }
    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        _ = ask(a)
    }

    /// True when the window may go: everything is in a file, or the user does not want it.
    func mayClose() -> Bool {
        endTyping()
        model.drop()
        if keeper.url != nil, keeper.saveNow() { return true }
        guard keeper.hasUnsaved else { return true }
        let a = NSAlert()
        a.messageText = "Save “\(keeper.name)”?"
        a.informativeText = keeper.problem?.text ?? "The board is not in a file yet. If you do not save it, it will be lost."
        a.addButton(withTitle: "Save…")
        a.addButton(withTitle: "Cancel")
        a.addButton(withTitle: "Delete Changes").hasDestructiveAction = true
        window.deminiaturize(nil)
        return switch ask(a) { case .alertFirstButtonReturn: saveAs(); case .alertThirdButtonReturn: true; default: false }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { mayClose() }
    func windowWillClose(_ notification: Notification) { keeper.finish(); onClose(self) }

    // MARK: Export

    enum Kind { case pdf, circuits, parts }
    func data(_ k: Kind) -> Data {
        let p = model.project
        return switch k { case .pdf: Paper.pdf(p, model.paperKind, model.paperSize); case .circuits: Lists.csv(Lists.circuitRows(p)); case .parts: Lists.csv(Lists.partRows(p)) }
    }
    func export(_ k: Kind) {
        endTyping()
        let p = NSSavePanel()
        p.allowedContentTypes = [k == .pdf ? .pdf : .commaSeparatedText]
        p.nameFieldStringValue = keeper.name + (k == .circuits ? " circuits" : k == .parts ? " parts" : model.paperKind == .all ? "" : " " + model.paperKind.title.lowercased())
        guard let url = askPlace(p) else { return }
        do { try data(k).write(to: url, options: .atomic); model.say("Saved as “\(url.lastPathComponent)”.") } catch { alert("“\(url.lastPathComponent)” could not be saved.", error.localizedDescription) }
    }
    /// Labels are never scaled, or they would not fit the devices.
    func printing(_ info: NSPrintInfo = .shared) -> NSPrintOperation? {
        guard let pages = PDFDocument(data: data(.pdf)), let first = pages.page(at: 0)?.bounds(for: .mediaBox).size else { return nil }
        let info = info.copy() as! NSPrintInfo
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        info.scalingFactor = 1
        // Upright paper; lying pages are turned
        info.orientation = .portrait
        info.paperSize = NSSize(width: min(first.width, first.height), height: max(first.width, first.height))
        let op = pages.printOperation(for: info, scalingMode: model.paperKind == .all || model.paperKind.isTrueSize ? .pageScaleNone : .pageScaleDownToFit, autoRotate: true)
        op?.jobTitle = keeper.name
        return op
    }
    func printPages() { endTyping(); printing()?.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil) }
}
