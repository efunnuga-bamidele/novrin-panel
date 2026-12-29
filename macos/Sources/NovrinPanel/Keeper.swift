import Foundation
import Observation
import PanelCore

/// Keeps one board safe: in its file, or in the app's own folder while it has none or the file cannot be written.
@MainActor @Observable final class Keeper {
    /// Something the user has to decide.
    struct Problem: Equatable { let kind: Trouble.Kind; let text: String }

    private(set) var url: URL?
    private(set) var problem: Problem?
    /// Changes since the last safe copy anywhere.
    private(set) var isWaiting = false
    /// Changes that are not in a file.
    private(set) var hasUnsaved: Bool
    let slot: String
    /// Proposed when there is no file yet.
    var proposal: String
    private let model: PanelModel
    private let disk: Disk
    private var timer: Task<Void, Never>?
    /// The first and the last change that are not kept yet.
    private var first: Date?
    private var last = Date()
    private var revision = 0
    /// Saves asked for, and the newest one with an answer: an older answer says nothing any more.
    private var asked = 0
    private var answered = 0
    @ObservationIgnored var pause = 2.0
    @ObservationIgnored var latest = 5.0

    init(_ model: PanelModel, url: URL? = nil, stamp: Store.Stamp? = nil, recovery: Recovery?, slot: String = Recovery.newSlot(), proposal: String = "Board", unsaved: Bool = false) {
        self.model = model
        self.url = url
        self.slot = slot
        self.proposal = proposal
        hasUnsaved = unsaved
        disk = Disk(url: url, stamp: stamp, recovery: recovery, slot: slot)
        model.onChange = { [weak self] in self?.changed() }
    }
    var name: String { url?.deletingPathExtension().lastPathComponent ?? proposal }

    // MARK: By itself

    func changed() {
        hasUnsaved = true
        isWaiting = true
        revision += 1
        last = Date()
        guard first == nil else { return }
        first = last
        // One timer until the save; a new change moves its end but never stops it
        timer = Task { [weak self] in
            while true {
                guard !Task.isCancelled, let self, let first else { return }
                let wait = min(last.addingTimeInterval(pause), first.addingTimeInterval(latest)).timeIntervalSinceNow
                guard wait > 0 else { break }
                try? await Task.sleep(for: .seconds(wait))
            }
            guard let self else { return }
            let d = model.project, n = revision
            first = nil
            asked += 1
            let number = asked
            // Once something is wrong with the file, only the user can decide about it
            let toFile = url != nil && !(problem.map { $0.kind == .changedOutside || $0.kind == .gone } ?? false)
            disk.queue.async { [weak self, disk] in
                let r = toFile ? disk.save(d) : disk.keep(d, because: nil)
                Task { @MainActor in self?.done(r, n, number, toFile: toFile) }
            }
        }
    }
    private func done(_ r: Disk.Result, _ n: Int, _ number: Int, toFile: Bool) {
        guard number > answered else { return }
        answered = number
        if toFile { problem = r.problem.map { Problem(kind: $0.kind, text: $0.text) } } else if let p = r.problem { problem = problem ?? Problem(kind: p.kind, text: p.text) } else if url == nil { problem = nil }
        guard n == revision else { return }
        isWaiting = !r.isSafe
        if toFile, r.problem == nil { hasUnsaved = false }
    }

    // MARK: Asked for

    /// Saves now and waits for it. True when the board is in its file.
    @discardableResult func saveNow() -> Bool {
        guard url != nil else { return false }
        timer?.cancel()
        first = nil
        let d = model.project, n = revision
        // Without its file, what is in the window is the only copy
        if !hasUnsaved, !disk.queue.sync(execute: { disk.isThere }) { hasUnsaved = true }
        guard hasUnsaved || problem != nil else { return true }
        asked += 1
        done(disk.queue.sync { disk.save(d) }, n, asked, toFile: true)
        return !hasUnsaved
    }
    /// The user has chosen this place, and agreed to replace what is there.
    @discardableResult func save(as new: URL) -> Bool {
        timer?.cancel()
        first = nil
        let d = model.project, n = revision
        let r = disk.queue.sync { disk.save(d, as: new) }
        if r.problem == nil { url = new }
        // A failed new place says nothing about the old one, but the user must see it
        asked += 1
        done(r, n, asked, toFile: true)
        return r.problem == nil
    }
    /// Takes the version in the file; what was here can be brought back with undo.
    func readAgain() throws(Trouble) {
        guard let url else { return }
        let (d, stamp) = try Store.load(url)
        timer?.cancel()
        disk.queue.sync { disk.stamp = stamp }
        model.replace(d)
        timer?.cancel()
        answered = asked
        first = nil
        problem = nil
        hasUnsaved = false
        isWaiting = false
        disk.queue.sync { disk.forget() }
    }
    /// The window closes: nothing is needed any more after a crash.
    func finish() {
        timer?.cancel()
        disk.queue.sync { disk.forget() }
    }
    func waitForDisk() { disk.queue.sync {} }

    /// Everything that touches the disk, one after another on its own queue.
    private final class Disk: @unchecked Sendable {
        struct Result: Sendable { var problem: Trouble?; var isSafe: Bool }
        let queue = DispatchQueue(label: "org.novrin.panel.save", qos: .userInitiated)
        private var url: URL?
        var stamp: Store.Stamp?
        private let recovery: Recovery?, slot: String
        init(url: URL?, stamp: Store.Stamp?, recovery: Recovery?, slot: String) { self.url = url; self.stamp = stamp; self.recovery = recovery; self.slot = slot }

        var isThere: Bool { url.map { FileManager.default.fileExists(atPath: $0.path) } ?? true }
        func save(_ d: Project) -> Result {
            guard let url, let old = stamp else { return keep(d, because: nil) }
            do throws(Trouble) {
                stamp = try Store.save(d, to: url, over: .known(old))
                forget()
                return Result(problem: nil, isSafe: true)
            } catch { return keep(d, because: error) }
        }
        func save(_ d: Project, as new: URL) -> Result {
            do throws(Trouble) {
                stamp = try Store.save(d, to: new, over: .anything)
                url = new
                forget()
                return Result(problem: nil, isSafe: true)
            } catch { return keep(d, because: error) }
        }
        func keep(_ d: Project, because problem: Trouble?) -> Result {
            guard let recovery else { return Result(problem: problem ?? Trouble(.disk, "This board is not kept safe by itself, because Novrin Panel is running twice or cannot use its own folder. Please save it in a file."), isSafe: false) }
            do throws(Trouble) { try recovery.keep(d, path: url?.path, slot: slot); return Result(problem: problem, isSafe: true) }
            catch { return Result(problem: problem ?? Trouble(.disk, "The board could not be kept safe. \(error.text) Please save it now."), isSafe: false) }
        }
        func forget() { recovery?.forget(slot) }
    }
}
