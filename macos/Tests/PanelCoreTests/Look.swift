import Foundation
import Testing
@testable import PanelCore
/// Writes example PDFs when `NOVRIN_PDFS` names a folder; for looking at them.
@Test(.enabled(if: ProcessInfo.processInfo.environment["NOVRIN_PDFS"] != nil)) func examplePages() throws {
    let f = URL(fileURLWithPath: ProcessInfo.processInfo.environment["NOVRIN_PDFS"]!)
    for t in Template.allCases { try Paper.pdf(t.project, .all).write(to: f.appendingPathComponent("\(t.rawValue).pdf")) }
    var p = Template.american.project
    var m = p.newDevice(.main, poles: 2); m.rating = 100; p.add(m)
    put(&p, "Dryer", Load(4800), poles: 2, rating: 30, space: 1); put(&p, "Lights upstairs", Load(900), rating: 15, space: 2); put(&p, "Kitchen counter", Load(1500), rating: 20, space: 4)
    try Paper.pdf(p, .all, .letter).write(to: f.appendingPathComponent("american2.pdf"))
}
