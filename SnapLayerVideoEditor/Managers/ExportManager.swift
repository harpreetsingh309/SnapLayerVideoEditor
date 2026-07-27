import AVFoundation
import CoreImage
import Photos
import UIKit
import SwiftUI

enum ExportError: LocalizedError {
    case noCreditsRemaining
    case missingVideoTrack
    case exportSessionFailed
    case exportCancelled
    case saveFailed
    case invalidAsset
    case invalidTrim

    var errorDescription: String? {
        switch self {
        case .noCreditsRemaining: return "No export credits remaining. Upgrade for more."
        case .missingVideoTrack: return "The selected video has no video track."
        case .exportSessionFailed: return "Video export failed."
        case .exportCancelled: return "Export was cancelled."
        case .saveFailed: return "Could not save the video to Photos."
        case .invalidAsset: return "Invalid video asset."
        case .invalidTrim: return "Trim range is too short."
        }
    }
}

enum ExportManager {
    static func exportVideo(
        assetURL: URL,
        overlays: [OverlayItem],
        filter: VideoFilter,
        adjustments: ColorAdjustments = .default,
        trimStart: Double = 0,
        trimEnd: Double? = nil,
        mirrorVideo: Bool = false,
        videoRotation: VideoRotation = .deg0,
        aspectGuide: AspectGuide = .free,
        fade: ExportFade = .none,
        playbackRate: Double = 1.0,
        isMuted: Bool = false,
        volume: Float = 1.0,
        quality: ExportQuality = .high,
        creditManager: CreditManager,
        canvasSize: CGSize,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        guard creditManager.consumeCredit() else {
            throw ExportError.noCreditsRemaining
        }

        let asset = AVURLAsset(url: assetURL)
        let fullDuration = try await asset.load(.duration).seconds
        let end = min(trimEnd ?? fullDuration, fullDuration)
        let start = max(0, min(trimStart, end - 0.2))
        guard end - start >= 0.2 else { throw ExportError.invalidTrim }

        let needsProcess = filter != .none || !adjustments.isIdentity
        let sourceURL: URL
        if needsProcess {
            sourceURL = try await exportProcessedVideo(
                assetURL: assetURL,
                filter: filter,
                adjustments: adjustments,
                trimStart: start,
                trimEnd: end,
                quality: quality,
                progress: { value in progress?(value * 0.45) }
            )
        } else if abs(start) > 0.01 || abs(end - fullDuration) > 0.01 {
            sourceURL = try await exportTrimmedCopy(
                assetURL: assetURL,
                trimStart: start,
                trimEnd: end,
                quality: quality,
                progress: { value in progress?(value * 0.45) }
            )
        } else {
            sourceURL = assetURL
        }

        let burnedURL = try await burnOverlays(
            assetURL: sourceURL,
            overlays: overlays,
            canvasSize: canvasSize,
            mirrorVideo: mirrorVideo,
            videoRotation: videoRotation,
            aspectGuide: aspectGuide,
            fade: fade,
            playbackRate: playbackRate,
            isMuted: isMuted,
            volume: volume,
            quality: quality,
            progress: { value in
                let base: Double = (needsProcess || abs(start) > 0.01 || abs(end - fullDuration) > 0.01) ? 0.45 : 0
                let span = 1 - base
                progress?(base + value * span)
            }
        )

        try await saveToPhotoLibrary(url: burnedURL)
        progress?(1.0)
        return burnedURL
    }

    // MARK: - Process / trim passes

    private static func exportProcessedVideo(
        assetURL: URL,
        filter: VideoFilter,
        adjustments: ColorAdjustments,
        trimStart: Double,
        trimEnd: Double,
        quality: ExportQuality,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> URL {
        let asset = AVURLAsset(url: assetURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.missingVideoTrack
        }

        let naturalSize = try await videoTrack.load(.naturalSize)
        let transform = try await videoTrack.load(.preferredTransform)
        _ = renderedSize(naturalSize: naturalSize, transform: transform)

        let composition = AVMutableComposition()
        guard let compositionVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { throw ExportError.invalidAsset }

        let timeRange = trimRange(start: trimStart, end: trimEnd)
        try compositionVideoTrack.insertTimeRange(timeRange, of: videoTrack, at: .zero)
        compositionVideoTrack.preferredTransform = transform

        if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
           let compositionAudioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            try? compositionAudioTrack.insertTimeRange(timeRange, of: audioTrack, at: .zero)
        }

        let videoComposition = AVVideoComposition(asset: composition) { request in
            let source = request.sourceImage.clampedToExtent()
            let filtered = FilterManager.process(filter: filter, adjustments: adjustments, image: source)
                .cropped(to: request.sourceImage.extent)
            request.finish(with: filtered, context: nil)
        }

        return try await exportSession(
            asset: composition,
            videoComposition: videoComposition,
            quality: quality,
            progress: progress
        )
    }

    private static func exportTrimmedCopy(
        assetURL: URL,
        trimStart: Double,
        trimEnd: Double,
        quality: ExportQuality,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> URL {
        let asset = AVURLAsset(url: assetURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.missingVideoTrack
        }

        let composition = AVMutableComposition()
        guard let compositionVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { throw ExportError.invalidAsset }

        let timeRange = trimRange(start: trimStart, end: trimEnd)
        try compositionVideoTrack.insertTimeRange(timeRange, of: videoTrack, at: .zero)
        compositionVideoTrack.preferredTransform = try await videoTrack.load(.preferredTransform)

        if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
           let compositionAudioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            try? compositionAudioTrack.insertTimeRange(timeRange, of: audioTrack, at: .zero)
        }

        return try await exportSession(asset: composition, videoComposition: nil, quality: quality, progress: progress)
    }

    // MARK: - Overlay burn-in

    private static func burnOverlays(
        assetURL: URL,
        overlays: [OverlayItem],
        canvasSize: CGSize,
        mirrorVideo: Bool,
        videoRotation: VideoRotation,
        aspectGuide: AspectGuide,
        fade: ExportFade,
        playbackRate: Double,
        isMuted: Bool,
        volume: Float,
        quality: ExportQuality,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> URL {
        let asset = AVURLAsset(url: assetURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.missingVideoTrack
        }

        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let uprightSize = renderedSize(naturalSize: naturalSize, transform: preferredTransform)
        let sourceDuration = try await asset.load(.duration)

        let composition = AVMutableComposition()
        guard let compositionVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { throw ExportError.invalidAsset }

        try compositionVideoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: sourceDuration), of: videoTrack, at: .zero)

        var compositionAudioTrack: AVMutableCompositionTrack?
        if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
           let mutableAudio = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            try mutableAudio.insertTimeRange(CMTimeRange(start: .zero, duration: sourceDuration), of: audioTrack, at: .zero)
            compositionAudioTrack = mutableAudio
        }

        let clampedRate = min(max(playbackRate, 0.25), 4.0)
        if abs(clampedRate - 1.0) > 0.01 {
            let scaledDuration = CMTime(
                seconds: sourceDuration.seconds / clampedRate,
                preferredTimescale: 600
            )
            let scaleRange = CMTimeRange(start: .zero, duration: sourceDuration)
            compositionVideoTrack.scaleTimeRange(scaleRange, toDuration: scaledDuration)
            compositionAudioTrack?.scaleTimeRange(scaleRange, toDuration: scaledDuration)
        }

        let outputDuration = composition.duration
        let oriented = orientedTransform(
            preferred: preferredTransform,
            uprightSize: uprightSize,
            mirror: mirrorVideo,
            rotation: videoRotation
        )
        let crop = cropRect(for: aspectGuide, in: oriented.size)
        let finalTransform = oriented.transform
            .concatenating(CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
        let renderSize = crop.size

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: 30)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: outputDuration)

        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compositionVideoTrack)
        layerInstruction.setTransform(finalTransform, at: .zero)
        instruction.layerInstructions = [layerInstruction]
        videoComposition.instructions = [instruction]

        let parentLayer = CALayer()
        parentLayer.frame = CGRect(origin: .zero, size: renderSize)
        parentLayer.isGeometryFlipped = true

        let videoLayer = CALayer()
        videoLayer.frame = parentLayer.bounds
        parentLayer.addSublayer(videoLayer)

        let overlayContainer = CALayer()
        overlayContainer.frame = parentLayer.bounds
        parentLayer.addSublayer(overlayContainer)

        let safeCanvas = canvasSize.width > 0 && canvasSize.height > 0
            ? canvasSize
            : oriented.size

        for item in overlays {
            overlayContainer.addSublayer(
                makeOverlayLayer(
                    item: item,
                    layoutSize: oriented.size,
                    cropOrigin: crop.origin,
                    canvasSize: safeCanvas
                )
            )
        }

        if fade.duration > 0 {
            parentLayer.addSublayer(
                makeFadeLayer(size: renderSize, duration: outputDuration.seconds, fade: fade.duration)
            )
        }

        videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(
            postProcessingAsVideoLayer: videoLayer,
            in: parentLayer
        )

        let audioMix = makeAudioMix(
            track: compositionAudioTrack,
            isMuted: isMuted,
            volume: volume
        )

        return try await exportSession(
            asset: composition,
            videoComposition: videoComposition,
            audioMix: audioMix,
            quality: quality,
            progress: progress
        )
    }

    private static func orientedTransform(
        preferred: CGAffineTransform,
        uprightSize: CGSize,
        mirror: Bool,
        rotation: VideoRotation
    ) -> (transform: CGAffineTransform, size: CGSize) {
        var transform = preferred
        var size = uprightSize

        if mirror {
            transform = transform
                .concatenating(CGAffineTransform(scaleX: -1, y: 1))
                .concatenating(CGAffineTransform(translationX: size.width, y: 0))
        }

        switch rotation {
        case .deg0:
            break
        case .deg90:
            transform = transform
                .concatenating(CGAffineTransform(rotationAngle: .pi / 2))
                .concatenating(CGAffineTransform(translationX: size.height, y: 0))
            size = CGSize(width: size.height, height: size.width)
        case .deg180:
            transform = transform
                .concatenating(CGAffineTransform(scaleX: -1, y: -1))
                .concatenating(CGAffineTransform(translationX: size.width, y: size.height))
        case .deg270:
            transform = transform
                .concatenating(CGAffineTransform(rotationAngle: -.pi / 2))
                .concatenating(CGAffineTransform(translationX: 0, y: size.width))
            size = CGSize(width: size.height, height: size.width)
        }

        return (transform, size)
    }

    private static func cropRect(for guide: AspectGuide, in size: CGSize) -> CGRect {
        guard let ratio = guide.ratio else {
            return CGRect(origin: .zero, size: size)
        }
        return fittedRect(ratio: ratio, in: size)
    }

    private static func fittedRect(ratio: CGFloat, in size: CGSize) -> CGRect {
        let canvasRatio = size.width / max(size.height, 1)
        if canvasRatio > ratio {
            let height = size.height
            let width = height * ratio
            return CGRect(x: (size.width - width) / 2, y: 0, width: width, height: height)
        } else {
            let width = size.width
            let height = width / ratio
            return CGRect(x: 0, y: (size.height - height) / 2, width: width, height: height)
        }
    }

    private static func makeFadeLayer(size: CGSize, duration: Double, fade: Double) -> CALayer {
        let layer = CALayer()
        layer.backgroundColor = UIColor.black.cgColor
        layer.frame = CGRect(origin: .zero, size: size)
        layer.opacity = 0

        let safeFade = min(fade, max(duration / 2 - 0.05, 0.05))
        let fadeIn = CABasicAnimation(keyPath: "opacity")
        fadeIn.fromValue = 1
        fadeIn.toValue = 0
        fadeIn.beginTime = AVCoreAnimationBeginTimeAtZero
        fadeIn.duration = safeFade
        fadeIn.fillMode = .forwards
        fadeIn.isRemovedOnCompletion = false

        let fadeOut = CABasicAnimation(keyPath: "opacity")
        fadeOut.fromValue = 0
        fadeOut.toValue = 1
        fadeOut.beginTime = AVCoreAnimationBeginTimeAtZero + max(duration - safeFade, 0)
        fadeOut.duration = safeFade
        fadeOut.fillMode = .forwards
        fadeOut.isRemovedOnCompletion = false

        layer.add(fadeIn, forKey: "fadeIn")
        layer.add(fadeOut, forKey: "fadeOut")
        return layer
    }

    private static func makeAudioMix(
        track: AVMutableCompositionTrack?,
        isMuted: Bool,
        volume: Float
    ) -> AVAudioMix? {
        guard let track else { return nil }
        let params = AVMutableAudioMixInputParameters(track: track)
        let level = isMuted ? 0 : max(0, min(volume, 1))
        params.setVolume(level, at: .zero)
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return mix
    }

    private static func makeOverlayLayer(
        item: OverlayItem,
        layoutSize: CGSize,
        cropOrigin: CGPoint,
        canvasSize: CGSize
    ) -> CALayer {
        let scaleX = layoutSize.width / max(canvasSize.width, 1)
        let scaleY = layoutSize.height / max(canvasSize.height, 1)
        let avgScale = (scaleX + scaleY) / 2

        let center = CGPoint(
            x: item.position.x * layoutSize.width - cropOrigin.x,
            y: item.position.y * layoutSize.height - cropOrigin.y
        )

        let flipX: CGFloat = item.flipHorizontal ? -1 : 1
        let flipY: CGFloat = item.flipVertical ? -1 : 1
        let transform = CGAffineTransform(rotationAngle: CGFloat(item.rotation.radians))
            .scaledBy(x: item.scale * flipX, y: item.scale * flipY)

        switch item.type {
        case .text(let string):
            let font = item.fontStyle.uiFont(size: item.fontSize * avgScale)
            let measureAttrs: [NSAttributedString.Key: Any] = [.font: font]
            let textSize = (string as NSString).size(withAttributes: measureAttrs)
            let padding: CGFloat = item.hasBackground ? 18 : 12
            let bounds = CGRect(
                x: 0,
                y: 0,
                width: textSize.width + padding * 2,
                height: textSize.height + padding
            )

            let container = CALayer()
            container.bounds = bounds
            container.position = center
            container.opacity = Float(item.opacity)
            container.setAffineTransform(transform)

            if item.hasBackground {
                let background = CALayer()
                background.backgroundColor = UIColor(item.backgroundColor).cgColor
                background.cornerRadius = 10 * avgScale
                background.frame = bounds
                container.addSublayer(background)
            }

            let textLayer = CATextLayer()
            textLayer.frame = bounds
            textLayer.alignmentMode = .center
            textLayer.contentsScale = UIScreen.main.scale
            textLayer.shadowOpacity = 0.55
            textLayer.shadowRadius = 4
            textLayer.shadowOffset = CGSize(width: 0, height: 2)

            if item.showOutline {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: UIColor(item.textColor),
                    .strokeColor: UIColor.black,
                    .strokeWidth: -3.0
                ]
                textLayer.string = NSAttributedString(string: string, attributes: attrs)
            } else {
                textLayer.string = string
                textLayer.font = font
                textLayer.fontSize = font.pointSize
                textLayer.foregroundColor = UIColor(item.textColor).cgColor
            }
            container.addSublayer(textLayer)
            return container

        case .sticker(let image):
            let layer = CALayer()
            layer.contents = image.cgImage
            layer.contentsGravity = .resizeAspect
            layer.opacity = Float(item.opacity)
            let base: CGFloat = 120 * avgScale
            layer.bounds = CGRect(x: 0, y: 0, width: base, height: base)
            layer.position = center
            layer.setAffineTransform(transform)
            return layer
        }
    }

    // MARK: - Helpers

    private static func trimRange(start: Double, end: Double) -> CMTimeRange {
        let startTime = CMTime(seconds: start, preferredTimescale: 600)
        let duration = CMTime(seconds: end - start, preferredTimescale: 600)
        return CMTimeRange(start: startTime, duration: duration)
    }

    private static func exportSession(
        asset: AVAsset,
        videoComposition: AVVideoComposition?,
        audioMix: AVAudioMix? = nil,
        quality: ExportQuality,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> URL {
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapLayer_export_\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: outputURL)

        guard let exportSession = AVAssetExportSession(asset: asset, presetName: quality.presetName) else {
            throw ExportError.exportSessionFailed
        }
        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        exportSession.videoComposition = videoComposition
        exportSession.audioMix = audioMix
        try await runExport(exportSession, progress: progress)
        return outputURL
    }

    private static func renderedSize(naturalSize: CGSize, transform: CGAffineTransform) -> CGSize {
        let rect = CGRect(origin: .zero, size: naturalSize).applying(transform)
        return CGSize(width: abs(rect.width), height: abs(rect.height))
    }

    private static func runExport(
        _ session: AVAssetExportSession,
        progress: (@Sendable (Double) -> Void)?
    ) async throws {
        final class SessionBox: @unchecked Sendable {
            let session: AVAssetExportSession
            init(_ session: AVAssetExportSession) { self.session = session }
        }
        let box = SessionBox(session)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now(), repeating: 0.15)
            timer.setEventHandler {
                progress?(Double(box.session.progress))
            }
            timer.resume()

            box.session.exportAsynchronously {
                timer.cancel()
                switch box.session.status {
                case .completed:
                    continuation.resume()
                case .cancelled:
                    continuation.resume(throwing: ExportError.exportCancelled)
                default:
                    continuation.resume(throwing: box.session.error ?? ExportError.exportSessionFailed)
                }
            }
        }
    }

    private static func saveToPhotoLibrary(url: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}
