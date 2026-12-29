import Foundation
import Testing
@testable import PanelCore

struct FileTests {
    /// A number that changes on the way would make saving fail.
    @Test func everyNumberComesBack() throws {
        var g = Seeded(3)
        for _ in 0..<40 {
            var p = Template.house.project
            for i in p.circuits.indices {
                p.circuits[i].load = Load(Double.random(in: 0...1, using: &g) * pow(10, Double(Int.random(in: -9...7, using: &g))), .W)
                p.circuits[i].powerFactor = Double.random(in: 0.01...1, using: &g); p.circuits[i].diversity = Double.random(in: 0.01...1, using: &g); p.circuits[i].allowed = Double.random(in: 0.1...10_000, using: &g)
            }
            p.supply.lineToNeutral = Double.random(in: 1...2000, using: &g); p.labels.moduleWidth = Double.random(in: 17...18.5, using: &g)
            let data = FileFormat.write(p), again = try FileFormat.read(data)
            #expect(p.problem == nil && FileFormat.write(again) == data && FileFormat.same(again, p))
            for (a, b) in zip(p.circuits, again.circuits) { #expect(abs(a.load!.value - b.load!.value) <= 1e-14 * a.load!.value && abs(a.allowed! - b.allowed!) <= 1e-14 * a.allowed!) }
        }
    }
    @Test func theLargestIdLeavesRoomForMore() {
        var p = Project()
        p.add(Device(id: 1_000_000_000, kind: .breaker, poles: 1, width: 2)); p.add(p.newDevice(.breaker))
        #expect(p.problem == nil && p.devices.count == 2)
    }
    @Test func roundTrip() throws {
        for t in Template.allCases {
            var p = t.project
            p.circuits.append(Circuit(id: p.nextID))
            p.circuits[0].notes = "two\nlines “x” \\ 👩‍🔧"; p.circuits[0].powerFactor = 0.95; p.circuits[0].diversity = 0.3; p.circuits[0].allowed = 0.333333333333333; p.titleBlock.title = "Ä \"q\""
            p.setAllowed("2.5 mm²", 21); p.setAllowed("12 AWG", 20.5)
            let data = FileFormat.write(p)
            #expect(try FileFormat.read(data) == p && FileFormat.write(FileFormat.read(data)) == data)
        }
    }
    private func trouble(_ s: String) -> Trouble? { do { _ = try FileFormat.read(Data(s.utf8)); return nil } catch { return error } }

    @Test func refusesWhatItDoesNotUnderstand() {
        let good = String(decoding: FileFormat.write(Template.flat.project), as: UTF8.self)
        #expect(trouble(good) == nil)
        func with(_ a: String, _ b: String) -> Trouble? { #expect(good.contains(a), "\(a)"); return trouble(good.replacingOccurrences(of: a, with: b)) }
        #expect(with("\"version\": 1", "\"version\": 2")?.kind == .newer)
        #expect(with("novrin-panel", "other")?.kind == .notOurs)
        for (a, b) in [("\"rating\": 10,", "\"rating\": 1e999,"), ("\"rating\": 10,", "\"rating\": -1,"), ("\"rating\": 10,", "\"rating\": true,"), ("\"rating\": 10,", "\"rating\": \"10\","), ("\"rating\": 10,", "\"rating\": NaN,"), ("\"rating\": 10,", "\"rating\": null,"),
                       ("\"kind\": \"breaker\"", "\"kind\": \"laser\""), ("\"at\": 8", "\"at\": 7"), ("\"at\": 8", "\"at\": 800"), ("\"at\": 8", "\"at\": 8.5"), ("\"width\": 2", "\"width\": 0"), ("\"width\": 2", "\"width\": 99999999999999999999"), ("\"id\": 3", "\"id\": 1"),
                       ("\"breaker\": 3", "\"breaker\": 77"), ("\"breaker\": 3", "\"breaker\": 2"), ("\"rcd\": 2", "\"rcd\": 1"), ("[\"L1\"]", "[\"L2\"]"), ("[\"L1\"]", "[\"L1\", \"L1\"]"), ("2.5 mm²", "2.50 mm²"), ("\"load\": 400,", ""), ("\"diversity\": 0.5", "\"diversity\": 6"),
                       ("\"rows\": 2", "\"rows\": 2000000"), ("\"titleBlock\"", "\"other\""), ("Kitchen", String(repeating: "x", count: 301)), ("Kitchen", "a\\u202eb"), ("\"moduleWidth\": 18", "\"moduleWidth\": 1")] {
            #expect(with(a, b)?.kind == .damaged, "\(a) → \(b.prefix(40))")
        }
        #expect(trouble("")?.kind == .damaged && trouble("[]")?.kind == .notOurs && trouble(String(repeating: "[", count: 100_000))?.kind == .damaged)
    }
    @Test func tooManyThings() {
        var p = Project()
        for i in 1...1501 { p.devices.append(Device(id: i, kind: .blank)) }
        #expect(p.problem != nil && trouble(String(decoding: FileFormat.write(p), as: UTF8.self))?.kind == .damaged)
        p.devices.removeLast()
        #expect(p.problem == nil && trouble(String(decoding: FileFormat.write(p), as: UTF8.self)) == nil)
    }
    /// Cut or changed anywhere, a file is refused or read as something sound; it never stops the app.
    @Test func damagedFilesNeverStopTheApp() {
        let data = FileFormat.write(Template.solar.project)
        for n in stride(from: 0, to: data.count - 3, by: 61) { #expect(throws: Trouble.self) { try FileFormat.read(data.prefix(n)) } }
        var g = Seeded(3)
        for _ in 0..<1500 {
            var d = data
            for _ in 0..<Int.random(in: 1...3, using: &g) { d[Int.random(in: 0..<d.count, using: &g)] = UInt8.random(in: 32...126, using: &g) }
            if let p = try? FileFormat.read(d) { #expect(p.problem == nil && (try? FileFormat.read(FileFormat.write(p))) == p) }
        }
    }
}

struct StoreTests {
    /// A folder of its own, taken away at the end.
    private final class Box { let url = FileManager.default.temporaryDirectory.appendingPathComponent("panel-test-\(UUID().uuidString)"); init() { try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }; deinit { try? FileManager.default.removeItem(at: url) }
        var names: [String] { try! FileManager.default.contentsOfDirectory(atPath: url.path).sorted() } }
    private func project(_ t: String) -> Project { var d = Project(); d.titleBlock.title = t; return d }

    @Test func savesAndLoads() throws {
        let b = Box(), f = b.url.appendingPathComponent("a.npanel")
        var stamp = try Store.save(project("one"), to: f, over: .anything)
        let loaded = try Store.load(f)
        #expect(loaded.0.titleBlock.title == "one" && loaded.1 == stamp)
        stamp = try Store.save(project("two"), to: f, over: .known(stamp))
        #expect(try Store.load(f).0.titleBlock.title == "two" && b.names == ["a.npanel"])
    }
    @Test func neverOverWhatSomethingElseWrote() throws {
        let b = Box(), f = b.url.appendingPathComponent("a.npanel"), stamp = try Store.save(project("one"), to: f, over: .anything)
        for foreign in ["{\"format\":\"novrin-panel\",\"version\":9}", "broken", ""] {
            try Data(foreign.utf8).write(to: f)
            #expect { try Store.save(project("two"), to: f, over: .known(stamp)) } throws: { ($0 as? Trouble)?.kind == .changedOutside }
            #expect(try Data(contentsOf: f) == Data(foreign.utf8) && b.names == ["a.npanel"])
        }
        try FileManager.default.removeItem(at: f)
        #expect { try Store.save(project("two"), to: f, over: .known(stamp)) } throws: { ($0 as? Trouble)?.kind == .gone }
        #expect(b.names.isEmpty)
    }
    @Test func aFailedSaveLeavesTheOldFile() throws {
        let b = Box(), f = b.url.appendingPathComponent("a.npanel"), stamp = try Store.save(project("one"), to: f, over: .anything), before = try Data(contentsOf: f)
        chmod(b.url.path, 0o500)
        #expect { try Store.save(project("two"), to: f, over: .known(stamp)) } throws: { ($0 as? Trouble)?.kind == .disk }
        chmod(b.url.path, 0o700)
        chmod(f.path, 0o400)
        #expect(throws: Trouble.self) { try Store.save(project("two"), to: f, over: .known(stamp)) }
        #expect(throws: Trouble.self) { try Store.save(project("two"), to: b.url, over: .anything) }
        #expect(try Data(contentsOf: f) == before && b.names == ["a.npanel"])
    }
    @Test func keepsTagsRightsAndLinks() throws {
        let b = Box(), f = b.url.appendingPathComponent("a.npanel"), link = b.url.appendingPathComponent("link.npanel"), stamp = try Store.save(project("one"), to: f, over: .anything)
        setxattr(f.path, "org.novrin.test", "x", 1, 0, 0); chmod(f.path, 0o640)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: f)
        try Store.save(project("two"), to: link, over: .known(stamp))
        var info = stat(); stat(f.path, &info)
        #expect(getxattr(f.path, "org.novrin.test", nil, 0, 0, 0) == 1 && info.st_mode & 0o777 == 0o640)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == f.path && Store.load(f).0.titleBlock.title == "two")
    }
    @Test func recoveryKeepsAndForgets() throws {
        let b = Box(), folder = b.url.appendingPathComponent("r")
        do {
            let r = try #require(Recovery(folder))
            #expect(Recovery(folder) == nil, "a second copy of the app keeps away")
            try r.keep(project("one"), path: nil, slot: "a"); try r.keep(project("two"), path: "/x/y.npanel", slot: "b"); try r.keep(project("three"), path: nil, slot: "c")
            r.forget("c")
            try Data("half".utf8).write(to: folder.appendingPathComponent("d.npanel"))
        }
        let r = try #require(Recovery(folder)), left = r.left()
        #expect(Set(left.kept.map(\.project.titleBlock.title)) == ["one", "two"] && left.kept.first { $0.slot == "b" }?.path == "/x/y.npanel")
        #expect(left.unreadable.count == 1 && FileManager.default.contents(atPath: left.unreadable[0].path) == Data("half".utf8))
        #expect(r.left().unreadable.isEmpty)
    }
}
