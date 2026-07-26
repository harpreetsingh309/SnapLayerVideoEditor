import SwiftUI

enum EditorTheme {
    static let cyan = Color(red: 0.18, green: 0.85, blue: 0.92)
    static let amber = Color(red: 1.0, green: 0.78, blue: 0.22)
    static let coral = Color(red: 1.0, green: 0.45, blue: 0.32)
    static let ink = Color(red: 0.04, green: 0.06, blue: 0.1)
    static let panel = Color(red: 0.09, green: 0.12, blue: 0.18).opacity(0.92)

    static let textPresets: [Color] = [
        .white, .black, cyan, amber, coral,
        Color(red: 0.4, green: 0.95, blue: 0.55),
        Color(red: 0.55, green: 0.7, blue: 1.0),
        Color(red: 1.0, green: 0.55, blue: 0.75)
    ]

    static let quickEmojis = ["🔥", "✨", "❤️", "😂", "🎉", "👍", "⭐️", "💯", "😎", "🙌", "💥", "🎵"]

    static var canvasBackground: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.1, blue: 0.16),
                    ink,
                    .black
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [cyan.opacity(0.14), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )
        }
        .ignoresSafeArea()
    }
}

enum EditorTool: String, CaseIterable, Identifiable {
    case filters
    case text
    case stickers
    case draw
    case adjust
    case trim

    var id: String { rawValue }

    var title: String {
        switch self {
        case .filters: return "Filters"
        case .text: return "Text"
        case .stickers: return "Stickers"
        case .draw: return "Draw"
        case .adjust: return "Adjust"
        case .trim: return "Trim"
        }
    }

    var systemImage: String {
        switch self {
        case .filters: return "camera.filters"
        case .text: return "textformat"
        case .stickers: return "face.smiling"
        case .draw: return "pencil.tip"
        case .adjust: return "slider.horizontal.3"
        case .trim: return "timeline.selection"
        }
    }
}

enum PlaybackRate: Double, CaseIterable, Identifiable {
    case half = 0.5
    case normal = 1.0
    case oneHalf = 1.5
    case double = 2.0

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .half: return "0.5×"
        case .normal: return "1×"
        case .oneHalf: return "1.5×"
        case .double: return "2×"
        }
    }
}
