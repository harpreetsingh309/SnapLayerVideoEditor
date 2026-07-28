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
    case sepia
    case soft
    case bloom
    case haze
    case punch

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
        case .sepia: return "Sepia"
        case .soft: return "Soft"
        case .bloom: return "Bloom"
        case .haze: return "Haze"
        case .punch: return "Punch"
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
        case .sepia: return Color(red: 0.72, green: 0.55, blue: 0.3)
        case .soft: return Color(red: 0.85, green: 0.75, blue: 0.9)
        case .bloom: return EditorTheme.amber
        case .haze: return Color(red: 0.7, green: 0.8, blue: 0.85)
        case .punch: return EditorTheme.coral
        }
    }
}

enum FilterManager {
    private static let context = CIContext(options: nil)
    private static var thumbnailCache: [VideoFilter: UIImage] = [:]

    static func applyFilter(_ filter: VideoFilter, to inputCIImage: CIImage, intensity: Double = 1) -> CIImage {
        let filtered: CIImage
        switch filter {
        case .none:
            return inputCIImage
        case .noir:
            let f = CIFilter.photoEffectNoir()
            f.inputImage = inputCIImage
            filtered = f.outputImage ?? inputCIImage
        case .chrome:
            let f = CIFilter.photoEffectChrome()
            f.inputImage = inputCIImage
            filtered = f.outputImage ?? inputCIImage
        case .vintage:
            let f = CIFilter.photoEffectTransfer()
            f.inputImage = inputCIImage
            filtered = f.outputImage ?? inputCIImage
        case .warm:
            let f = CIFilter.temperatureAndTint()
            f.inputImage = inputCIImage
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: 5200, y: 20)
            filtered = f.outputImage ?? inputCIImage
        case .vivid:
            let f = CIFilter.vibrance()
            f.inputImage = inputCIImage
            f.amount = 0.85
            filtered = f.outputImage ?? inputCIImage
        case .cool:
            let f = CIFilter.temperatureAndTint()
            f.inputImage = inputCIImage
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: 7800, y: -20)
            filtered = f.outputImage ?? inputCIImage
        case .mono:
            let f = CIFilter.photoEffectMono()
            f.inputImage = inputCIImage
            filtered = f.outputImage ?? inputCIImage
        case .fade:
            let f = CIFilter.photoEffectFade()
            f.inputImage = inputCIImage
            filtered = f.outputImage ?? inputCIImage
        case .dramatic:
            let contrast = CIFilter.colorControls()
            contrast.inputImage = inputCIImage
            contrast.contrast = 1.25
            contrast.saturation = 1.15
            contrast.brightness = -0.02
            filtered = contrast.outputImage ?? inputCIImage
        case .sepia:
            let f = CIFilter.sepiaTone()
            f.inputImage = inputCIImage
            f.intensity = 0.75
            filtered = f.outputImage ?? inputCIImage
        case .soft:
            let controls = CIFilter.colorControls()
            controls.inputImage = inputCIImage
            controls.contrast = 0.92
            controls.saturation = 0.9
            controls.brightness = 0.04
            let softened = controls.outputImage ?? inputCIImage
            let bloom = CIFilter.bloom()
            bloom.inputImage = softened
            bloom.intensity = 0.35
            bloom.radius = 6
            filtered = bloom.outputImage?.cropped(to: inputCIImage.extent) ?? softened
        case .bloom:
            let f = CIFilter.bloom()
            f.inputImage = inputCIImage
            f.intensity = 0.7
            f.radius = 10
            filtered = f.outputImage?.cropped(to: inputCIImage.extent) ?? inputCIImage
        case .haze:
            let f = CIFilter.highlightShadowAdjust()
            f.inputImage = inputCIImage
            f.highlightAmount = 0.85
            f.shadowAmount = 0.35
            let hazed = f.outputImage ?? inputCIImage
            let controls = CIFilter.colorControls()
            controls.inputImage = hazed
            controls.saturation = 0.85
            controls.brightness = 0.03
            filtered = controls.outputImage ?? hazed
        case .punch:
            let vibrance = CIFilter.vibrance()
            vibrance.inputImage = inputCIImage
            vibrance.amount = 0.55
            let punched = vibrance.outputImage ?? inputCIImage
            let controls = CIFilter.colorControls()
            controls.inputImage = punched
            controls.contrast = 1.2
            controls.saturation = 1.2
            filtered = controls.outputImage ?? punched
        }
        return blend(original: inputCIImage, filtered: filtered, intensity: intensity)
    }

    static func process(
        filter: VideoFilter,
        adjustments: ColorAdjustments,
        image: CIImage,
        intensity: Double = 1
    ) -> CIImage {
        var output = applyFilter(filter, to: image, intensity: 1)
        if !adjustments.isIdentity {
            let controls = CIFilter.colorControls()
            controls.inputImage = output
            controls.brightness = Float(adjustments.brightness)
            controls.contrast = Float(adjustments.contrast)
            controls.saturation = Float(adjustments.saturation)
            output = controls.outputImage ?? output

            if abs(adjustments.warmth) > 0.001 {
                let temp = CIFilter.temperatureAndTint()
                temp.inputImage = output
                temp.neutral = CIVector(x: 6500, y: 0)
                let target = 6500 - adjustments.warmth * 1800
                temp.targetNeutral = CIVector(x: CGFloat(target), y: CGFloat(adjustments.warmth * 20))
                output = temp.outputImage ?? output
            }

            if adjustments.vignette > 0.001 {
                let vignette = CIFilter.vignette()
                vignette.inputImage = output
                vignette.intensity = Float(adjustments.vignette * 1.4)
                vignette.radius = Float(1.2 + adjustments.vignette)
                output = vignette.outputImage?.cropped(to: image.extent) ?? output
            }
        }
        return blend(original: image, filtered: output, intensity: intensity)
    }

    static func applyLook(
        filter: VideoFilter,
        adjustments: ColorAdjustments,
        intensity: Double = 1,
        to playerItem: AVPlayerItem
    ) {
        let clamped = min(max(intensity, 0), 1)
        guard filter != .none || !adjustments.isIdentity, clamped > 0.001 else {
            playerItem.videoComposition = nil
            return
        }

        let composition = AVVideoComposition(asset: playerItem.asset) { request in
            let source = request.sourceImage.clampedToExtent()
            let filtered = process(
                filter: filter,
                adjustments: adjustments,
                image: source,
                intensity: clamped
            )
            .cropped(to: request.sourceImage.extent)
            request.finish(with: filtered, context: nil)
        }
        playerItem.videoComposition = composition
    }

    /// `output = original * (1 - i) + filtered * i`
    private static func blend(original: CIImage, filtered: CIImage, intensity: Double) -> CIImage {
        let i = min(max(intensity, 0), 1)
        if i >= 0.999 { return filtered }
        if i <= 0.001 { return original }
        let dissolve = CIFilter.dissolveTransition()
        dissolve.inputImage = original
        dissolve.targetImage = filtered
        dissolve.time = Float(i)
        return dissolve.outputImage?.cropped(to: original.extent) ?? filtered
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
