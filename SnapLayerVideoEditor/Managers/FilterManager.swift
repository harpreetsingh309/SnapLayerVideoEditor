import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

enum VideoFilter: String, CaseIterable, Identifiable {
    case none
    case noir
    case chrome
    case vintage
    case warm
    case vivid

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "Original"
        case .noir: return "Noir"
        case .chrome: return "Chrome"
        case .vintage: return "Vintage"
        case .warm: return "Warm"
        case .vivid: return "Vivid"
        }
    }

    var previewSystemImage: String {
        switch self {
        case .none: return "circle"
        case .noir: return "circle.fill"
        case .chrome: return "sparkles"
        case .vintage: return "clock"
        case .warm: return "sun.max.fill"
        case .vivid: return "paintpalette.fill"
        }
    }

    var previewTint: Color {
        switch self {
        case .none: return .gray
        case .noir: return .black
        case .chrome: return .cyan
        case .vintage: return .brown
        case .warm: return .orange
        case .vivid: return .pink
        }
    }
}

enum FilterManager {
    private static let context = CIContext(options: nil)

    static func applyFilter(_ filter: VideoFilter, to inputCIImage: CIImage) -> CIImage {
        switch filter {
        case .none:
            return inputCIImage
        case .noir:
            let f = CIFilter.photoEffectNoir()
            f.inputImage = inputCIImage
            return f.outputImage ?? inputCIImage
        case .chrome:
            let f = CIFilter.photoEffectChrome()
            f.inputImage = inputCIImage
            return f.outputImage ?? inputCIImage
        case .vintage:
            let f = CIFilter.photoEffectTransfer()
            f.inputImage = inputCIImage
            return f.outputImage ?? inputCIImage
        case .warm:
            let f = CIFilter.temperatureAndTint()
            f.inputImage = inputCIImage
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: 5200, y: 20)
            return f.outputImage ?? inputCIImage
        case .vivid:
            let f = CIFilter.vibrance()
            f.inputImage = inputCIImage
            f.amount = 0.85
            return f.outputImage ?? inputCIImage
        }
    }

    static func applyFilter(_ filter: VideoFilter, to playerItem: AVPlayerItem) {
        guard filter != .none else {
            playerItem.videoComposition = nil
            return
        }

        let composition = AVVideoComposition(asset: playerItem.asset) { request in
            let source = request.sourceImage.clampedToExtent()
            let filtered = applyFilter(filter, to: source).cropped(to: request.sourceImage.extent)
            request.finish(with: filtered, context: nil)
        }
        playerItem.videoComposition = composition
    }

    static func thumbnail(for filter: VideoFilter, size: CGSize = CGSize(width: 64, height: 64)) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        let base = renderer.image { ctx in
            UIColor.systemGray5.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor.systemBlue.setFill()
            UIBezierPath(ovalIn: CGRect(x: 14, y: 14, width: 36, height: 36)).fill()
        }

        guard let ciImage = CIImage(image: base) else { return base }
        let filtered = applyFilter(filter, to: ciImage)
        guard let cgImage = context.createCGImage(filtered, from: filtered.extent) else { return base }
        return UIImage(cgImage: cgImage)
    }
}
