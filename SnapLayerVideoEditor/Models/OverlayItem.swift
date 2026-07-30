import AVFoundation
import Foundation
import SwiftUI
import UIKit

enum OverlayShapeKind: String, CaseIterable, Identifiable {
    case circle
    case rect
    case arrow
    case line

    var id: String { rawValue }

    var title: String {
        switch self {
        case .circle: return "Circle"
        case .rect: return "Rect"
        case .arrow: return "Arrow"
        case .line: return "Line"
        }
    }

    var systemImage: String {
        switch self {
        case .circle: return "circle"
        case .rect: return "rectangle"
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        }
    }
}

enum OverlayType: Equatable {
    case text(String)
    case sticker(UIImage)
    case shape(OverlayShapeKind)

    static func == (lhs: OverlayType, rhs: OverlayType) -> Bool {
        switch (lhs, rhs) {
        case (.text(let a), .text(let b)):
            return a == b
        case (.sticker(let a), .sticker(let b)):
            return a.pngData() == b.pngData()
        case (.shape(let a), .shape(let b)):
            return a == b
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
    var flipHorizontal: Bool
    var flipVertical: Bool
    var isLocked: Bool
    var showOutline: Bool
    var hasBackground: Bool
    var backgroundColor: Color
    /// Absolute source timeline seconds; nil means visible for the full exported clip.
    var visibleStart: Double?
    var visibleEnd: Double?

    init(
        id: UUID = UUID(),
        type: OverlayType,
        position: CGPoint = CGPoint(x: 0.5, y: 0.5),
        scale: CGFloat = 1.0,
        rotation: Angle = .zero,
        textColor: Color = .white,
        fontSize: CGFloat = 28,
        opacity: Double = 1.0,
        fontStyle: OverlayFontStyle = .rounded,
        flipHorizontal: Bool = false,
        flipVertical: Bool = false,
        isLocked: Bool = false,
        showOutline: Bool = false,
        hasBackground: Bool = false,
        backgroundColor: Color = .black.opacity(0.55),
        visibleStart: Double? = nil,
        visibleEnd: Double? = nil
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
        self.flipHorizontal = flipHorizontal
        self.flipVertical = flipVertical
        self.isLocked = isLocked
        self.showOutline = showOutline
        self.hasBackground = hasBackground
        self.backgroundColor = backgroundColor
        self.visibleStart = visibleStart
        self.visibleEnd = visibleEnd
    }

    func isVisible(at time: Double) -> Bool {
        if let visibleStart, time + 0.001 < visibleStart { return false }
        if let visibleEnd, time > visibleEnd + 0.001 { return false }
        return true
    }

    /// Soft fade multiplier matching `ExportManager.applyVisibility` (~0.25s ramps).
    func visibilityOpacity(at time: Double, fadeWindow: Double = 0.25) -> Double {
        guard visibleStart != nil || visibleEnd != nil else { return 1 }

        let start = visibleStart ?? (-.greatestFiniteMagnitude)
        let end = visibleEnd ?? .greatestFiniteMagnitude
        guard end > start else { return 0 }

        let window = max(end - start, 0.05)
        let fade = min(max(fadeWindow, 0.01), window / 4)

        if time < start || time > end { return 0 }

        var opacity = 1.0
        if time < start + fade {
            opacity = min(opacity, max(0, (time - start) / fade))
        }
        if time > end - fade {
            opacity = min(opacity, max(0, (end - time) / fade))
        }
        return opacity
    }

    func duplicated(offset: Bool = true) -> OverlayItem {
        OverlayItem(
            type: type,
            position: offset
                ? CGPoint(x: min(position.x + 0.04, 0.9), y: min(position.y + 0.04, 0.9))
                : position,
            scale: scale,
            rotation: rotation,
            textColor: textColor,
            fontSize: fontSize,
            opacity: opacity,
            fontStyle: fontStyle,
            flipHorizontal: flipHorizontal,
            flipVertical: flipVertical,
            isLocked: false,
            showOutline: showOutline,
            hasBackground: hasBackground,
            backgroundColor: backgroundColor,
            visibleStart: visibleStart,
            visibleEnd: visibleEnd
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
            && lhs.flipHorizontal == rhs.flipHorizontal
            && lhs.flipVertical == rhs.flipVertical
            && lhs.isLocked == rhs.isLocked
            && lhs.showOutline == rhs.showOutline
            && lhs.hasBackground == rhs.hasBackground
            && lhs.backgroundColor == rhs.backgroundColor
            && lhs.visibleStart == rhs.visibleStart
            && lhs.visibleEnd == rhs.visibleEnd
    }
}

struct ColorAdjustments: Equatable {
    var brightness: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var vignette: Double = 0
    var warmth: Double = 0

    var isIdentity: Bool {
        abs(brightness) < 0.001
            && abs(contrast - 1) < 0.001
            && abs(saturation - 1) < 0.001
            && abs(vignette) < 0.001
            && abs(warmth) < 0.001
    }

    static let `default` = ColorAdjustments()
}

enum AspectGuide: String, CaseIterable, Identifiable {
    case free
    case vertical
    case square
    case widescreen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .free: return "Free"
        case .vertical: return "9:16"
        case .square: return "1:1"
        case .widescreen: return "16:9"
        }
    }

    var ratio: CGFloat? {
        switch self {
        case .free: return nil
        case .vertical: return 9.0 / 16.0
        case .square: return 1
        case .widescreen: return 16.0 / 9.0
        }
    }
}

enum VideoRotation: Int, CaseIterable, Identifiable {
    case deg0 = 0
    case deg90 = 90
    case deg180 = 180
    case deg270 = 270

    var id: Int { rawValue }

    var label: String {
        "\(rawValue)°"
    }

    var radians: CGFloat {
        CGFloat(rawValue) * .pi / 180
    }

    var next: VideoRotation {
        switch self {
        case .deg0: return .deg90
        case .deg90: return .deg180
        case .deg180: return .deg270
        case .deg270: return .deg0
        }
    }

    var swapsDimensions: Bool {
        self == .deg90 || self == .deg270
    }
}

enum ExportFade: String, CaseIterable, Identifiable {
    case none
    case short
    case medium

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Off"
        case .short: return "0.5s"
        case .medium: return "1s"
        }
    }

    var duration: Double {
        switch self {
        case .none: return 0
        case .short: return 0.5
        case .medium: return 1.0
        }
    }
}

enum ExportQuality: String, CaseIterable, Identifiable {
    case high
    case medium

    var id: String { rawValue }

    var title: String {
        switch self {
        case .high: return "1080p"
        case .medium: return "720p"
        }
    }

    var presetName: String {
        switch self {
        case .high: return AVAssetExportPreset1920x1080
        case .medium: return AVAssetExportPreset1280x720
        }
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
