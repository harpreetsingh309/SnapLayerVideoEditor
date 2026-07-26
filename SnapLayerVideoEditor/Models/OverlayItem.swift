import Foundation
import SwiftUI
import UIKit

enum OverlayType: Equatable {
    case text(String)
    case sticker(UIImage)

    static func == (lhs: OverlayType, rhs: OverlayType) -> Bool {
        switch (lhs, rhs) {
        case (.text(let a), .text(let b)):
            return a == b
        case (.sticker(let a), .sticker(let b)):
            return a.pngData() == b.pngData()
        default:
            return false
        }
    }
}

enum OverlayFontStyle: String, CaseIterable, Identifiable {
    case rounded
    case serif
    case mono
    case bold

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rounded: return "Rounded"
        case .serif: return "Serif"
        case .mono: return "Mono"
        case .bold: return "Bold"
        }
    }

    var design: Font.Design {
        switch self {
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        case .bold: return .default
        }
    }

    var weight: Font.Weight {
        switch self {
        case .bold: return .black
        default: return .bold
        }
    }

    func uiFont(size: CGFloat) -> UIFont {
        let weight: UIFont.Weight = self == .bold ? .black : .bold
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        let design: UIFontDescriptor.SystemDesign = {
            switch self {
            case .rounded: return .rounded
            case .serif: return .serif
            case .mono: return .monospaced
            case .bold: return .default
            }
        }()
        if let descriptor = base.fontDescriptor.withDesign(design) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
    }
}

struct OverlayItem: Identifiable, Equatable {
    let id: UUID
    var type: OverlayType
    var position: CGPoint
    var scale: CGFloat
    var rotation: Angle
    var textColor: Color
    var fontSize: CGFloat
    var opacity: Double
    var fontStyle: OverlayFontStyle

    init(
        id: UUID = UUID(),
        type: OverlayType,
        position: CGPoint = CGPoint(x: 0.5, y: 0.5),
        scale: CGFloat = 1.0,
        rotation: Angle = .zero,
        textColor: Color = .white,
        fontSize: CGFloat = 28,
        opacity: Double = 1.0,
        fontStyle: OverlayFontStyle = .rounded
    ) {
        self.id = id
        self.type = type
        self.position = position
        self.scale = scale
        self.rotation = rotation
        self.textColor = textColor
        self.fontSize = fontSize
        self.opacity = opacity
        self.fontStyle = fontStyle
    }

    func duplicated() -> OverlayItem {
        OverlayItem(
            type: type,
            position: CGPoint(x: min(position.x + 0.04, 0.9), y: min(position.y + 0.04, 0.9)),
            scale: scale,
            rotation: rotation,
            textColor: textColor,
            fontSize: fontSize,
            opacity: opacity,
            fontStyle: fontStyle
        )
    }

    static func == (lhs: OverlayItem, rhs: OverlayItem) -> Bool {
        lhs.id == rhs.id
            && lhs.type == rhs.type
            && lhs.position == rhs.position
            && lhs.scale == rhs.scale
            && lhs.rotation == rhs.rotation
            && lhs.textColor == rhs.textColor
            && lhs.fontSize == rhs.fontSize
            && lhs.opacity == rhs.opacity
            && lhs.fontStyle == rhs.fontStyle
    }
}

@Observable
final class OverlayHistory {
    private(set) var canUndo = false
    private(set) var canRedo = false

    private var undoStack: [[OverlayItem]] = []
    private var redoStack: [[OverlayItem]] = []

    func checkpoint(_ overlays: [OverlayItem]) {
        undoStack.append(overlays)
        if undoStack.count > 30 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
        refreshFlags()
    }

    func undo(current: [OverlayItem]) -> [OverlayItem]? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        refreshFlags()
        return previous
    }

    func redo(current: [OverlayItem]) -> [OverlayItem]? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        refreshFlags()
        return next
    }

    private func refreshFlags() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }
}
