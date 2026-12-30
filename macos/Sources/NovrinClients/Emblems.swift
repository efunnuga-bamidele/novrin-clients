import ClientsCore
import NovrinUI
import SwiftUI

extension Emblem {
    /// The app itself: somebody, and a mark for what was agreed. Clear at 16 pixels too.
    static let app = Emblem(light: 0xBFE6FF, middle: 0x2A7FDC, dark: 0x123C8F, body: circle, marks: [
        .init("M104 62a24 24 0 1 0 .1 0Z", stroke: 15), .init("M62 172c0-30 18-46 42-46s42 16 42 46", stroke: 15), .init("M138 100l16 16 30-34", stroke: 15, opacity: 0.85),
    ])
    static let today = Emblem(light: 0xFFE3A5, middle: 0xD9711D, dark: 0x5C200B, body: circle, marks: [.init("M120 88a32 32 0 1 0 .1 0Z", stroke: 13), .init("M120 58v10M120 172v10M58 120h10M172 120h10M76 76l7 7M157 157l7 7M76 164l7-7M157 83l7-7", stroke: 11, opacity: 0.8)])
    static let customers = Emblem(light: 0xBFE6FF, middle: 0x2A7FDC, dark: 0x123C8F, body: square, marks: [.init("M104 72a20 20 0 1 0 .1 0Z", stroke: 12), .init("M68 164c0-26 15-38 36-38s36 12 36 38", stroke: 12), .init("M146 80a17 17 0 0 1 0 32M154 130c14 4 22 15 22 34", stroke: 11, opacity: 0.75)])
    static let work = Emblem(light: 0xCFFFB8, middle: 0x3F9A4A, dark: 0x123F22, body: square, marks: [.init("M68 74h28v88H68Z", stroke: 11), .init("M108 74h28v56h-28Z", stroke: 11, opacity: 0.85), .init("M148 74h28v32h-28Z", stroke: 11, opacity: 0.7)])
    static let touch = Emblem(light: 0xFFC4DC, middle: 0xC0286F, dark: 0x560E35, body: circle, marks: [.init("M70 80h100v64h-54l-26 22v-22H70Z", stroke: 12), .init("M94 112h.1M120 112h.1M146 112h.1", stroke: 13)])
    static let files = Emblem(light: 0xB8FFF2, middle: 0x1F9C90, dark: 0x0A4650, body: folded, marks: [.init("M120 66v64M94 106l26 26 26-26", stroke: 13), .init("M70 142v26h100v-26", stroke: 13, opacity: 0.8)])
}
extension Section {
    var emblem: Emblem { switch self { case .today: .today; case .customers: .customers; case .work: .work; case .touch: .touch; case .files: .files; case .settings: .settings } }
    var palette: Palette { switch self { case .today: .orange; case .customers: .blue; case .work: .green; case .touch: .pink; case .files: .teal; case .settings: .indigo } }
}
extension Entry.Kind {
    var title: String { rawValue.capitalized }
    var icon: String { switch self { case .call: "phone.fill"; case .visit: "figure.walk"; case .message: "bubble.left.fill"; case .letter: "envelope.fill"; case .job: "hammer.fill"; case .note: "note.text" } }
}
