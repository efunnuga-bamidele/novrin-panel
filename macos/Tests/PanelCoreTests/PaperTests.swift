import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import PanelCore

struct PaperTests {
    @Test func rowsWithoutDevicesHaveNoStrip() {
        var p = Project()
        p.board.rows = 3
        #expect(Labels.strips(p).isEmpty && PDFDocument(data: Paper.pdf(p, .strips))?.pageCount == 1)
        p.add(p.newDevice(.breaker), at: .rail(row: 1, at: 0))
        #expect(Labels.strips(p).map(\.title) == ["Row 2"])
    }
    @Test func stripsAreExactlyAsWideAsTheDevices() {
        var p = Project()
        p.board.rows = 1; p.board.modules = 24; p.labels.moduleWidth = 17.5
        put(&p, "a", nil); put(&p, "b", nil, poles: 3); p.add(p.newDevice(.own, width: 3), at: .rail(row: 0, at: 20))
        let s = Labels.strips(p)
        #expect(s.count == 1 && s[0].fields.map(\.length) == [17.5, 52.5, 105, 26.25, 218.75] && near(s[0].length, 24 * 17.5))
        #expect(s[0].fields.map(\.number) == ["1", "2", "", "", ""] && s[0].fields.map(\.text) == ["a", "b", "", "A1 Own device", ""])
        let pieces = Labels.pieces(p, longest: 200)
        #expect(pieces.count == 4 && pieces.allSatisfy { $0.length <= 200.001 } && near(pieces.reduce(0) { $0 + $1.length }, 420))
        #expect(pieces.flatMap(\.fields).compactMap(\.device) == s[0].fields.compactMap(\.device), "no label twice or missing")
    }
    @Test func americanStripsHaveEverySpace() {
        var p = Template.american.project
        put(&p, "Dryer", nil, poles: 2, space: 2); put(&p, "Light", nil, space: 1)
        let s = Labels.strips(p)
        #expect(s.map { $0.length }.allSatisfy { near($0, 12 * 25.4) } && s[1].fields[0].number == "2,4" && near(s[1].fields[0].length, 50.8) && s[1].fields[1].number == "6" && s[0].fields[0].text == "Light")
        p.add(p.newDevice(.main, poles: 2))
        #expect(p.devices.last?.place == .main && Labels.strips(p).last?.fields.map(\.device) == [p.devices.last?.id])
    }
    /// Draws the page as large as a printer would and measures the strip's edges and the ruler.
    @Test func trueSizeOnThePage() throws {
        var p = Project()
        p.board.rows = 1; p.board.modules = 4
        p.add(p.newDevice(.blank)); p.devices[0].width = 8
        let page = try #require(PDFDocument(data: Paper.pdf(p, .strips))?.page(at: 0)?.pageRef), box = page.getBoxRect(.mediaBox)
        #expect(near(box.width, 297 * 72 / 25.4, 0.01) && near(box.height, 210 * 72 / 25.4, 0.01))
        // 20 dots for a millimetre
        let k = 20 * 25.4 / 72, w = Int(297 * 20), h = Int(210 * 20)
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.scaleBy(x: k, y: k); c.drawPDFPage(page)
        let bytes = c.data!.assumingMemoryBound(to: UInt8.self)
        func dark(row mm: Double) -> [Int] { let y = Int(mm * 20); return (0..<w).filter { bytes[y * w + $0] < 128 } }
        // The strip begins 12 + 9 + 4 mm from the top and is 12 mm high; nothing is written on it
        let strip = dark(row: 31)
        #expect(near(Double(strip.last! - strip.first!) / 20, 72, 0.2), "4 modules of 18 mm")
        let rulerRow = 210.0 - 12 - 27 - 1, ruler = dark(row: rulerRow - 0.5).filter { $0 < 115 * 20 }
        #expect(near(Double(ruler.last! - ruler.first!) / 20, 100, 0.25))
    }
    @Test func everyCircuitIsOnTheDoorList() throws {
        var p = Project()
        p.board.rows = 1; p.board.modules = 20
        for i in 1...60 { put(&p, "Room\(i)x", nil) }
        p.circuits[4].breaker = nil
        let text = try #require(PDFDocument(data: Paper.pdf(p, .door))?.string)
        for i in 1...60 { #expect(text.contains("Room\(i)x")) }
        #expect(text.contains("none"))
    }
    @Test func everyPageHasTheCautionAndTheTitle() throws {
        for t in Template.allCases {
            for paper in PaperSize.allCases {
                let d = try #require(PDFDocument(data: Paper.pdf(t.project, .all, paper)))
                #expect(d.pageCount >= 6)
                for i in 0..<d.pageCount { let s = (d.page(at: i)!.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " "), title = t.project.titleBlock.title; #expect(s.contains("do not prove") && s.contains("Page \(i + 1) of \(d.pageCount)") && (title.isEmpty || s.contains(title)), "\(t) \(i)") }
            }
        }
    }
    @Test func longCellsGoOnOnTheNextPage() throws {
        var p = Project()
        put(&p, "a", nil)
        p.circuits[0].notes = Texts.note((1...330).map { "w\($0)" }.joined(separator: " "))
        let d = try #require(PDFDocument(data: Paper.pdf(p, .circuits))), words = Set((d.string ?? "").split(whereSeparator: \.isWhitespace).map(String.init))
        #expect(d.pageCount > 1 && (1...330).allSatisfy { words.contains("w\($0)") })
    }
    @Test func csvIsHarmless() {
        var p = Project()
        put(&p, "=1+1", Load(1500)); p.circuits[0].room = "a;b\"c"; p.circuits[0].cable = "2.5 mm²"
        let s = String(decoding: Lists.csv(Lists.circuitRows(p, comma: true), comma: true), as: UTF8.self)
        #expect(s.contains("1500 W;1;;\"6,6\";"), "\(s)")
        #expect(s.hasPrefix("\u{FEFF}No.;Name") && s.contains("'=1+1") && s.contains("\"a;b\"\"c\"") && s.contains("2,5 mm²"))
        #expect(Lists.parts(Template.flat.project).first { $0.title.contains("B16") }?.count == 4)
    }
    @Test func textsAreFitted() {
        let f = Letters.shared.fit("Living room sockets", width: 16, height: 8, largest: 4, smallest: 1)
        #expect(!f.isCut && f.lines.joined(separator: " ") == "Living room sockets" && f.lines.allSatisfy { Letters.width($0, f.size) <= 16.01 } && Double(f.lines.count) * f.size * 1.15 <= 8.01)
        let g = Letters.shared.fit(String(repeating: "word ", count: 80), width: 16, height: 8, largest: 4, smallest: 1.6)
        #expect(g.isCut && g.lines.last?.hasSuffix("…") == true)
        #expect(Letters.shared.fit("", width: 0, height: 0, largest: 1, smallest: 1).lines.isEmpty && Letters.shared.fit("👩‍🔧👩‍🔧", width: 0.1, height: 0.1, largest: 1, smallest: 1).lines.count == 1)
    }
}
