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
    private static var thumbnailCache: [VideoFilter: UIImage] = [:]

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

    static func thumbnail(for filter: VideoFilter, size: CGSize = CGSize(width: 96, height: 96)) -> UIImage {
        if let cached = thumbnailCache[filter], cached.size == size {
            return cached
        }

        let base = samplePhoto(size: size)
        guard let ciImage = CIImage(image: base) else { return base }
        let filtered = applyFilter(filter, to: ciImage)
        let extent = filtered.extent.isInfinite ? CGRect(origin: .zero, size: size) : filtered.extent
        guard let cgImage = context.createCGImage(filtered, from: extent) else { return base }
        let image = UIImage(cgImage: cgImage)
        thumbnailCache[filter] = image
        return image
    }

    /// Photo-like preview used under every filter chip.
    private static func samplePhoto(size: CGSize) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size)

            // Sky
            let sky = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    UIColor(red: 0.45, green: 0.72, blue: 0.98, alpha: 1).cgColor,
                    UIColor(red: 0.95, green: 0.78, blue: 0.55, alpha: 1).cgColor
                ] as CFArray,
                locations: [0, 1]
            )!
            ctx.cgContext.drawLinearGradient(
                sky,
                start: .zero,
                end: CGPoint(x: 0, y: size.height * 0.62),
                options: []
            )

            // Water / ground
            UIColor(red: 0.18, green: 0.42, blue: 0.55, alpha: 1).setFill()
            UIBezierPath(rect: CGRect(x: 0, y: size.height * 0.55, width: size.width, height: size.height * 0.45)).fill()

            UIColor(red: 0.22, green: 0.55, blue: 0.38, alpha: 1).setFill()
            let hill = UIBezierPath()
            hill.move(to: CGPoint(x: 0, y: size.height * 0.62))
            hill.addCurve(
                to: CGPoint(x: size.width, y: size.height * 0.58),
                controlPoint1: CGPoint(x: size.width * 0.3, y: size.height * 0.48),
                controlPoint2: CGPoint(x: size.width * 0.7, y: size.height * 0.7)
            )
            hill.addLine(to: CGPoint(x: size.width, y: size.height))
            hill.addLine(to: CGPoint(x: 0, y: size.height))
            hill.close()
            hill.fill()

            // Sun
            UIColor(red: 1.0, green: 0.85, blue: 0.35, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: size.width * 0.62, y: size.height * 0.12, width: size.width * 0.22, height: size.width * 0.22)).fill()

            // Subject silhouette (person-ish)
            UIColor(red: 0.12, green: 0.14, blue: 0.2, alpha: 0.85).setFill()
            let head = CGRect(x: size.width * 0.28, y: size.height * 0.38, width: size.width * 0.18, height: size.width * 0.18)
            UIBezierPath(ovalIn: head).fill()
            let body = UIBezierPath(
                roundedRect: CGRect(x: size.width * 0.24, y: size.height * 0.52, width: size.width * 0.26, height: size.height * 0.38),
                cornerRadius: size.width * 0.08
            )
            body.fill()

            // Soft vignette
            UIColor.black.withAlphaComponent(0.12).setFill()
            UIBezierPath(rect: rect).fill()
        }
    }
}
