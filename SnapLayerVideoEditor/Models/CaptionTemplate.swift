import SwiftUI

struct CaptionTemplate: Identifiable, Hashable {
    let id: String
    let title: String
    let sampleText: String
    let fontStyle: OverlayFontStyle
    let fontSize: CGFloat
    let textColor: Color
    let showOutline: Bool
    let hasBackground: Bool
    let backgroundColor: Color
    let position: CGPoint
    let scale: CGFloat

    static let all: [CaptionTemplate] = [
        CaptionTemplate(
            id: "bold-bottom",
            title: "Bold",
            sampleText: "Your caption",
            fontStyle: .bold,
            fontSize: 34,
            textColor: .white,
            showOutline: true,
            hasBackground: false,
            backgroundColor: .black.opacity(0.55),
            position: CGPoint(x: 0.5, y: 0.82),
            scale: 1
        ),
        CaptionTemplate(
            id: "boxed",
            title: "Boxed",
            sampleText: "Key moment",
            fontStyle: .rounded,
            fontSize: 30,
            textColor: .white,
            showOutline: false,
            hasBackground: true,
            backgroundColor: .black.opacity(0.65),
            position: CGPoint(x: 0.5, y: 0.78),
            scale: 1
        ),
        CaptionTemplate(
            id: "neon",
            title: "Neon",
            sampleText: "Glow up",
            fontStyle: .rounded,
            fontSize: 36,
            textColor: EditorTheme.cyan,
            showOutline: true,
            hasBackground: false,
            backgroundColor: .black.opacity(0.55),
            position: CGPoint(x: 0.5, y: 0.5),
            scale: 1.05
        ),
        CaptionTemplate(
            id: "serif-title",
            title: "Title",
            sampleText: "Chapter One",
            fontStyle: .serif,
            fontSize: 40,
            textColor: .white,
            showOutline: false,
            hasBackground: false,
            backgroundColor: .black.opacity(0.55),
            position: CGPoint(x: 0.5, y: 0.28),
            scale: 1.1
        ),
        CaptionTemplate(
            id: "amber-tag",
            title: "Tag",
            sampleText: "NEW",
            fontStyle: .bold,
            fontSize: 26,
            textColor: .black,
            showOutline: false,
            hasBackground: true,
            backgroundColor: EditorTheme.amber,
            position: CGPoint(x: 0.22, y: 0.18),
            scale: 0.95
        ),
        CaptionTemplate(
            id: "mono-lower",
            title: "Mono",
            sampleText: "lower third",
            fontStyle: .mono,
            fontSize: 24,
            textColor: .white,
            showOutline: false,
            hasBackground: true,
            backgroundColor: Color(red: 0.05, green: 0.08, blue: 0.12).opacity(0.85),
            position: CGPoint(x: 0.5, y: 0.88),
            scale: 1
        )
    ]

    func makeOverlay() -> OverlayItem {
        OverlayItem(
            type: .text(sampleText),
            position: position,
            scale: scale,
            textColor: textColor,
            fontSize: fontSize,
            fontStyle: fontStyle,
            showOutline: showOutline,
            hasBackground: hasBackground,
            backgroundColor: backgroundColor
        )
    }
}
