import Foundation

enum EditorLaunchIntent: String, CaseIterable, Identifiable, Hashable {
    case editVideo
    case filters
    case textStickers
    case draw
    case trim
    case adjust

    var id: String { rawValue }

    var title: String {
        switch self {
        case .editVideo: return "Edit Video"
        case .filters: return "Filters"
        case .textStickers: return "Captions"
        case .draw: return "Draw"
        case .trim: return "Trim"
        case .adjust: return "Adjust"
        }
    }

    var subtitle: String {
        switch self {
        case .editVideo: return "Full editor with every tool"
        case .filters: return "Looks, tones, and vibes"
        case .textStickers: return "Templates, text, and stickers"
        case .draw: return "Sketch over your clip"
        case .trim: return "Cut the start and end"
        case .adjust: return "Crop, reverse, color grade"
        }
    }

    var systemImage: String {
        switch self {
        case .editVideo: return "film.stack"
        case .filters: return "camera.filters"
        case .textStickers: return "textformat"
        case .draw: return "pencil.tip"
        case .trim: return "timeline.selection"
        case .adjust: return "slider.horizontal.3"
        }
    }

    var initialTool: EditorTool {
        switch self {
        case .editVideo, .filters: return .filters
        case .textStickers: return .text
        case .draw: return .draw
        case .trim: return .trim
        case .adjust: return .adjust
        }
    }

    var isPrimary: Bool {
        self == .editVideo
    }
}

enum EditorRoute: Hashable {
    case launch(EditorLaunchIntent)
    case project(UUID)
}
