import NovrinUI

extension Emblem {
    /// Three breakers on a rail, one of them off.
    static let panel = Emblem(light: 0xFFC9B0, middle: 0xC6503A, dark: 0x56140F, body: square, marks: [
        .init("M46 120h148", stroke: 9, opacity: 0.6),
        .init("M56 66h38v108H56Z", stroke: 10), .init("M101 66h38v108h-38Z", stroke: 10), .init("M146 66h38v108h-38Z", stroke: 10),
        .init("M68 92h14v26H68Z"), .init("M113 92h14v26h-14Z"), .init("M158 122h14v26h-14Z"),
    ])
}
extension Palette { static let ember = Palette(main: 0xB5452F, deep: 0x651F1C, dark: 0x210B0C, bright: 0xFFB69C) }
