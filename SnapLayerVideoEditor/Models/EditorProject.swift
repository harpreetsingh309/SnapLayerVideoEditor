import Foundation
import SwiftUI
import UIKit

/// Lightweight in-memory editor checkpoint used for save / reopen.
struct EditorProjectSnapshot: Identifiable, Equatable {
    var id: UUID
    var title: String
    var updatedAt: Date
    var videoURL: URL
    var overlays: [OverlayItem]
    var filter: VideoFilter
    var filterIntensity: Double
    var adjustments: ColorAdjustments
    var trimStart: Double
    var trimEnd: Double
    var mirrorVideo: Bool
    var videoRotation: VideoRotation
    var aspectGuide: AspectGuide
    var exportFade: ExportFade
    var reverseVideo: Bool
    var playbackRate: Double
    var isMuted: Bool
    var volume: Float
    var exportQuality: ExportQuality
    var musicURL: URL?
    var musicVolume: Float

    static func defaultTitle(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return "Edit · \(formatter.string(from: date))"
    }
}

// MARK: - Codable persistence DTOs

struct PersistedColor: Codable, Equatable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double

    init(_ color: Color) {
        let ui = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        if ui.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            r = Double(red)
            g = Double(green)
            b = Double(blue)
            a = Double(alpha)
        } else {
            r = 1; g = 1; b = 1; a = 1
        }
    }

    var color: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

struct PersistedAdjustments: Codable, Equatable {
    var brightness: Double
    var contrast: Double
    var saturation: Double
    var vignette: Double
    var warmth: Double

    init(_ value: ColorAdjustments) {
        brightness = value.brightness
        contrast = value.contrast
        saturation = value.saturation
        vignette = value.vignette
        warmth = value.warmth
    }

    var adjustments: ColorAdjustments {
        ColorAdjustments(
            brightness: brightness,
            contrast: contrast,
            saturation: saturation,
            vignette: vignette,
            warmth: warmth
        )
    }
}

struct PersistedOverlay: Codable, Equatable {
    enum Kind: String, Codable {
        case text
        case sticker
        case shape
    }

    var id: UUID
    var kind: Kind
    var text: String?
    var shapeRaw: String?
    var stickerRelativePath: String?
    var positionX: Double
    var positionY: Double
    var scale: Double
    var rotationDegrees: Double
    var textColor: PersistedColor
    var fontSize: Double
    var opacity: Double
    var fontStyleRaw: String
    var flipHorizontal: Bool
    var flipVertical: Bool
    var isLocked: Bool
    var showOutline: Bool
    var hasBackground: Bool
    var backgroundColor: PersistedColor
    var visibleStart: Double?
    var visibleEnd: Double?

    init(from item: OverlayItem, stickerRelativePath: String?) {
        id = item.id
        positionX = item.position.x
        positionY = item.position.y
        scale = item.scale
        rotationDegrees = item.rotation.degrees
        textColor = PersistedColor(item.textColor)
        fontSize = item.fontSize
        opacity = item.opacity
        fontStyleRaw = item.fontStyle.rawValue
        flipHorizontal = item.flipHorizontal
        flipVertical = item.flipVertical
        isLocked = item.isLocked
        showOutline = item.showOutline
        hasBackground = item.hasBackground
        backgroundColor = PersistedColor(item.backgroundColor)
        visibleStart = item.visibleStart
        visibleEnd = item.visibleEnd
        self.stickerRelativePath = stickerRelativePath

        switch item.type {
        case .text(let string):
            kind = .text
            text = string
            shapeRaw = nil
        case .sticker:
            kind = .sticker
            text = nil
            shapeRaw = nil
        case .shape(let shape):
            kind = .shape
            text = nil
            shapeRaw = shape.rawValue
        }
    }

    func makeOverlay(projectDirectory: URL) -> OverlayItem? {
        let type: OverlayType
        switch kind {
        case .text:
            type = .text(text ?? "")
        case .shape:
            guard let shapeRaw, let shape = OverlayShapeKind(rawValue: shapeRaw) else { return nil }
            type = .shape(shape)
        case .sticker:
            guard let stickerRelativePath else { return nil }
            let url = projectDirectory.appendingPathComponent(stickerRelativePath)
            guard let data = try? Data(contentsOf: url),
                  let image = UIImage(data: data) else { return nil }
            type = .sticker(image)
        }

        return OverlayItem(
            id: id,
            type: type,
            position: CGPoint(x: positionX, y: positionY),
            scale: scale,
            rotation: .degrees(rotationDegrees),
            textColor: textColor.color,
            fontSize: fontSize,
            opacity: opacity,
            fontStyle: OverlayFontStyle(rawValue: fontStyleRaw) ?? .rounded,
            flipHorizontal: flipHorizontal,
            flipVertical: flipVertical,
            isLocked: isLocked,
            showOutline: showOutline,
            hasBackground: hasBackground,
            backgroundColor: backgroundColor.color,
            visibleStart: visibleStart,
            visibleEnd: visibleEnd
        )
    }
}

struct PersistedProject: Codable, Equatable {
    var id: UUID
    var title: String?
    var updatedAt: Date
    var videoBookmark: Data
    var musicBookmark: Data?
    var overlays: [PersistedOverlay]
    var filterRaw: String
    var filterIntensity: Double
    var adjustments: PersistedAdjustments
    var trimStart: Double
    var trimEnd: Double
    var mirrorVideo: Bool
    var videoRotationRaw: Int
    var aspectGuideRaw: String
    var exportFadeRaw: String
    var reverseVideo: Bool
    var playbackRate: Double
    var isMuted: Bool
    var volume: Float
    var exportQualityRaw: String
    var musicVolume: Float
}

struct ProjectSummary: Identifiable, Equatable {
    var id: UUID
    var title: String
    var updatedAt: Date
}
