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
    case cool
    case mono
    case fade
    case dramatic

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "Original"
        case .noir: return "Noir"
        case .chrome: return "Chrome"
        case .vintage: return "Vintage"
        case .warm: return "Warm"
        case .vivid: return "Vivid"
        case .cool: return "Cool"
        case .mono: return "Mono"
        case .fade: return "Fade"
        case .dramatic: return "Drama"
        }
    }

    var previewTint: Color {
        switch self {
        case .none: return .gray
        case .noir: return .black
        case .chrome: return EditorTheme.cyan
        case .vintage: return .brown
        case .warm: return .orange
        case .vivid: return EditorTheme.coral
        case .cool: return .blue
        case .mono: return .secondary
        case .fade: return Color(red: 0.55, green: 0.45, blue: 0.7)
        case .dramatic: return .red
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
        case .cool:
            let f = CIFilter.temperatureAndTint()
            f.inputImage = inputCIImage
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: 7800, y: -20)
            return f.outputImage ?? inputCIImage
        case .mono:
            let f = CIFilter.photoEffectMono()
            f.inputImage = inputCIImage
            return f.outputImage ?? inputCIImage
        case .fade:
            let f = CIFilter.photoEffectFade()
            f.inputImage = inputCIImage
            return f.outputImage ?? inputCIImage
        case .dramatic:
            let contrast = CIFilter.colorControls()
            contrast.inputImage = inputCIImage
            contrast.contrast = 1.25
            contrast.saturation = 1.15
            contrast.brightness = -0.02
            return contrast.outputImage ?? inputCIImage
        }
    }

    static func process(
        filter: VideoFilter,
        adjustments: ColorAdjustments,
        image: CIImage
    ) -> CIImage {
        var output = applyFilter(filter, to: image)
        guard !adjustments.isIdentity else { return output }

        let controls = CIFilter.colorControls()
        controls.inputImage = output
        controls.brightness = Float(adjustments.brightness)
        controls.contrast = Float(adjustments.contrast)
        controls.saturation = Float(adjustments.saturation)
        output = controls.outputImage ?? output
        return output
    }

    static func applyLook(
        filter: VideoFilter,
        adjustments: ColorAdjustments,
        to playerItem: AVPlayerItem
    ) {
        guard filter != .none || !adjustments.isIdentity else {
            playerItem.videoComposition = nil
            return
        }

        let composition = AVVideoComposition(asset: playerItem.asset) { request in
            let source = request.sourceImage.clampedToExtent()
            let filtered = process(filter: filter, adjustments: adjustments, image: source)
                .cropped(to: request.sourceImage.extent)
            request.finish(with: filtered, context: nil)
        }
        playerItem.videoComposition = composition
    }

    static func thumbnail(for filter: VideoFilter, size: CGSize = CGSize(width: 72, height: 72)) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        let base = renderer.image { ctx in
            let colors = [
                UIColor(red: 0.2, green: 0.55, blue: 0.95, alpha: 1),
                UIColor(red: 0.95, green: 0.45, blue: 0.25, alpha: 1)
            ]
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors.map(\.cgColor) as CFArray,
                locations: [0, 1]
            )!
            ctx.cgContext.drawLinearGradient(
                gradient,
                start: .zero,
                end: CGPoint(x: size.width, y: size.height),
                options: []
            )
            UIColor.white.withAlphaComponent(0.35).setFill()
            UIBezierPath(ovalIn: CGRect(x: 18, y: 18, width: 36, height: 36)).fill()
        }

        guard let ciImage = CIImage(image: base) else { return base }
        let filtered = applyFilter(filter, to: ciImage)
        guard let cgImage = context.createCGImage(filtered, from: filtered.extent) else { return base }
        return UIImage(cgImage: cgImage)
    }
}
