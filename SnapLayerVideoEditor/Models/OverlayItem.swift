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

struct OverlayItem: Identifiable, Equatable {
    let id: UUID
    var type: OverlayType
    var position: CGPoint
    var scale: CGFloat
    var rotation: Angle
    var textColor: Color
    var fontSize: CGFloat

    init(
        id: UUID = UUID(),
        type: OverlayType,
        position: CGPoint = CGPoint(x: 0.5, y: 0.5),
        scale: CGFloat = 1.0,
        rotation: Angle = .zero,
        textColor: Color = .white,
        fontSize: CGFloat = 28
    ) {
        self.id = id
        self.type = type
        self.position = position
        self.scale = scale
        self.rotation = rotation
        self.textColor = textColor
        self.fontSize = fontSize
    }

    static func == (lhs: OverlayItem, rhs: OverlayItem) -> Bool {
        lhs.id == rhs.id
            && lhs.type == rhs.type
            && lhs.position == rhs.position
            && lhs.scale == rhs.scale
            && lhs.rotation == rhs.rotation
            && lhs.textColor == rhs.textColor
            && lhs.fontSize == rhs.fontSize
    }
}
