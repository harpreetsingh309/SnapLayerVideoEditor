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

/// Holds the active `AVAssetExportSession` so the UI can cancel mid-export.
@MainActor
final class ExportSessionController {
    enum Phase: Equatable {
        case idle
        case processingLook
        case burningOverlays
        case saving
    }

    private weak var session: AVAssetExportSession?
    private(set) var isCancelled = false
    private(set) var phase: Phase = .idle

    func attach(_ session: AVAssetExportSession) {
        self.session = session
        if isCancelled {
            session.cancelExport()
        }
    }

    func setPhase(_ phase: Phase) {
        self.phase = phase
    }

    func cancel() {
        isCancelled = true
        session?.cancelExport()
    }

    func reset() {
        isCancelled = false
        session = nil
        phase = .idle
    }
}

enum ExportManager {
    static func exportVideo(
        assetURL: URL,
        overlays: [OverlayItem],
        filter: VideoFilter,
        adjustments: ColorAdjustments = .default,
        filterIntensity: Double = 1,
        trimStart: Double = 0,
        trimEnd: Double? = nil,
        mirrorVideo: Bool = false,
        videoRotation: VideoRotation = .deg0,
        aspectGuide: AspectGuide = .free,
        fade: ExportFade = .none,
        reverseVideo: Bool = false,
        playbackRate: Double = 1.0,
        isMuted: Bool = false,
        volume: Float = 1.0,
        musicURL: URL? = nil,
        musicVolume: Float = 0.8,
        quality: ExportQuality = .high,
        creditManager: CreditManager,
        canvasSize: CGSize,
        exportController: ExportSessionController? = nil,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        await MainActor.run { exportController?.reset() }

        // Check without consuming — debit only after a successful Photos save.
        let hasCredit = await MainActor.run { creditManager.hasAvailableCredit() }
        guard hasCredit else {
            throw ExportError.noCreditsRemaining
        }

        let asset = AVURLAsset(url: assetURL)
        let fullDuration = try await asset.load(.duration).seconds
        let end = min(trimEnd ?? fullDuration, fullDuration)
        let start = max(0, min(trimStart, end - 0.2))
        guard end - start >= 0.2 else { throw ExportError.invalidTrim }

        let intensity = min(max(filterIntensity, 0), 1)
        let needsProcess = filter != .none || !adjustments.isIdentity
        let needsPrepPass = needsProcess || abs(start) > 0.01 || abs(end - fullDuration) > 0.01
        let sourceURL: URL
        if needsProcess {
            await MainActor.run { exportController?.setPhase(.processingLook) }
            sourceURL = try await exportProcessedVideo(
                assetURL: assetURL,
                filter: filter,
                adjustments: adjustments,
                intensity: intensity,
                trimStart: start,
                trimEnd: end,
                quality: quality,
                exportController: exportController,
                progress: { value in progress?(value * 0.45) }
            )
        } else if abs(start) > 0.01 || abs(end - fullDuration) > 0.01 {
            await MainActor.run { exportController?.setPhase(.processingLook) }
            sourceURL = try await exportTrimmedCopy(
                assetURL: assetURL,
                trimStart: start,
                trimEnd: end,
                quality: quality,
                exportController: exportController,
                progress: { value in progress?(value * 0.45) }
            )
        } else {
            sourceURL = assetURL
        }

        if await MainActor.run(body: { exportController?.isCancelled == true }) {
            throw ExportError.exportCancelled
        }

        await MainActor.run { exportController?.setPhase(.burningOverlays) }
        let burnedURL = try await burnOverlays(
            assetURL: sourceURL,
            overlays: overlays,
            canvasSize: canvasSize,
            mirrorVideo: mirrorVideo,
            videoRotation: videoRotation,
            aspectGuide: aspectGuide,
            fade: fade,
            reverseVideo: reverseVideo,
            trimStart: start,
            playbackRate: playbackRate,
            isMuted: isMuted,
            volume: volume,
            musicURL: musicURL,
            musicVolume: musicVolume,
            quality: quality,
            exportController: exportController,
            progress: { value in
                let base: Double = needsPrepPass ? 0.45 : 0
                let span = 1 - base
                // Leave a sliver for the Photos save stage.
                progress?(base + value * span * 0.95)
            }
        )

        if await MainActor.run(body: { exportController?.isCancelled == true }) {
            throw ExportError.exportCancelled
        }

        await MainActor.run { exportController?.setPhase(.saving) }
        progress?(0.97)
        try await saveToPhotoLibrary(url: burnedURL)

        let consumed = await MainActor.run { creditManager.consumeCredit() }
        guard consumed else {
            throw ExportError.noCreditsRemaining
        }

        await MainActor.run { exportController?.setPhase(.idle) }
        progress?(1.0)
        return burnedURL
    }

    // MARK: - Process / trim passes

    private static func exportProcessedVideo(
        assetURL: URL,
        filter: VideoFilter,
        adjustments: ColorAdjustments,
        intensity: Double,
        trimStart: Double,
        trimEnd: Double,
        quality: ExportQuality,
        exportController: ExportSessionController?,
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
            let filtered = FilterManager.process(
                filter: filter,
                adjustments: adjustments,
                image: source,
                intensity: intensity
            )
            .cropped(to: request.sourceImage.extent)
            request.finish(with: filtered, context: nil)
        }

        return try await exportSession(
            asset: composition,
            videoComposition: videoComposition,
            quality: quality,
            exportController: exportController,
            progress: progress
        )
    }

    private static func exportTrimmedCopy(
        assetURL: URL,
        trimStart: Double,
        trimEnd: Double,
        quality: ExportQuality,
        exportController: ExportSessionController?,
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

        return try await exportSession(
            asset: composition,
            videoComposition: nil,
            quality: quality,
            exportController: exportController,
            progress: progress
        )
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
        reverseVideo: Bool,
        trimStart: Double,
        playbackRate: Double,
        isMuted: Bool,
        volume: Float,
        musicURL: URL?,
        musicVolume: Float,
        quality: ExportQuality,
        exportController: ExportSessionController?,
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

        let fullRange = CMTimeRange(start: .zero, duration: sourceDuration)
        if reverseVideo {
            try insertReversed(track: videoTrack, into: compositionVideoTrack, timeRange: fullRange)
        } else {
            try compositionVideoTrack.insertTimeRange(fullRange, of: videoTrack, at: .zero)
        }

        var compositionAudioTrack: AVMutableCompositionTrack?
        if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
           let mutableAudio = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            if reverseVideo {
                try? insertReversed(track: audioTrack, into: mutableAudio, timeRange: fullRange)
            } else {
                try? mutableAudio.insertTimeRange(fullRange, of: audioTrack, at: .zero)
            }
            compositionAudioTrack = mutableAudio
        }

        let clampedRate = min(max(playbackRate, 0.25), 4.0)
        let preScaleDuration = composition.duration
        if abs(clampedRate - 1.0) > 0.01 {
            let scaledDuration = CMTime(
                seconds: preScaleDuration.seconds / clampedRate,
                preferredTimescale: 600
            )
            let scaleRange = CMTimeRange(start: .zero, duration: preScaleDuration)
            compositionVideoTrack.scaleTimeRange(scaleRange, toDuration: scaledDuration)
            compositionAudioTrack?.scaleTimeRange(scaleRange, toDuration: scaledDuration)
        }

        let outputDuration = composition.duration

        var musicCompositionTrack: AVMutableCompositionTrack?
        if let musicURL {
            musicCompositionTrack = try await insertLoopedMusic(
                from: musicURL,
                into: composition,
                duration: outputDuration
            )
        }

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

        let exportSeconds = max(outputDuration.seconds, 0.01)
        for item in overlays {
            let layer = makeOverlayLayer(
                item: item,
                layoutSize: oriented.size,
                cropOrigin: crop.origin,
                canvasSize: safeCanvas
            )
            applyVisibility(
                to: layer,
                item: item,
                trimStart: trimStart,
                exportDuration: exportSeconds,
                playbackRate: clampedRate,
                reversed: reverseVideo
            )
            overlayContainer.addSublayer(layer)
        }

        if fade.duration > 0 {
            parentLayer.addSublayer(
                makeFadeLayer(size: renderSize, duration: exportSeconds, fade: fade.duration)
            )
        }

        videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(
            postProcessingAsVideoLayer: videoLayer,
            in: parentLayer
        )

        let audioMix = makeAudioMix(
            videoTrack: compositionAudioTrack,
            isMuted: isMuted,
            volume: volume,
            musicTrack: musicCompositionTrack,
            musicVolume: musicVolume
        )

        return try await exportSession(
            asset: composition,
            videoComposition: videoComposition,
            audioMix: audioMix,
            quality: quality,
            exportController: exportController,
            progress: progress
        )
    }

    private static func insertLoopedMusic(
        from musicURL: URL,
        into composition: AVMutableComposition,
        duration: CMTime
    ) async throws -> AVMutableCompositionTrack? {
        let musicAsset = AVURLAsset(url: musicURL)
        guard let musicTrack = try await musicAsset.loadTracks(withMediaType: .audio).first else {
            return nil
        }
        guard let compositionMusic = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { return nil }

        let musicDuration = try await musicAsset.load(.duration)
        let loopDuration = CMTime(
            seconds: max(musicDuration.seconds, 0.05),
            preferredTimescale: 600
        )
        guard loopDuration.seconds > 0.05 else { return nil }

        var cursor = CMTime.zero
        while CMTimeCompare(cursor, duration) < 0 {
            let remaining = CMTimeSubtract(duration, cursor)
            let slice = CMTimeMinimum(loopDuration, remaining)
            guard slice.seconds > 0.001 else { break }
            let range = CMTimeRange(start: .zero, duration: slice)
            try compositionMusic.insertTimeRange(range, of: musicTrack, at: cursor)
            cursor = CMTimeAdd(cursor, slice)
        }
        return compositionMusic
    }

    static func insertReversed(
        track: AVAssetTrack,
        into compositionTrack: AVMutableCompositionTrack,
        timeRange: CMTimeRange
    ) throws {
        let step = CMTime(value: 1, timescale: 30)
        var cursor = timeRange.end
        var insertAt = CMTime.zero
        while cursor > timeRange.start {
            let start = CMTimeMaximum(timeRange.start, CMTimeSubtract(cursor, step))
            let segment = CMTimeRange(start: start, end: cursor)
            guard segment.duration.seconds > 0 else { break }
            try compositionTrack.insertTimeRange(segment, of: track, at: insertAt)
            insertAt = CMTimeAdd(insertAt, segment.duration)
            cursor = start
        }
    }

    private static func applyVisibility(
        to layer: CALayer,
        item: OverlayItem,
        trimStart: Double,
        exportDuration: Double,
        playbackRate: Double,
        reversed: Bool
    ) {
        let rate = max(playbackRate, 0.25)
        func mapSourceTime(_ sourceTime: Double) -> Double {
            let relative = max(0, (sourceTime - trimStart) / rate)
            if reversed {
                return max(0, exportDuration - relative)
            }
            return min(exportDuration, relative)
        }

        let start: Double
        let end: Double
        if reversed {
            // Source window [s,e] maps to reversed export window.
            let mappedStart = item.visibleStart.map(mapSourceTime) ?? exportDuration
            let mappedEnd = item.visibleEnd.map(mapSourceTime) ?? 0
            start = min(mappedEnd, mappedStart)
            end = max(mappedEnd, mappedStart)
        } else {
            start = item.visibleStart.map(mapSourceTime) ?? 0
            end = item.visibleEnd.map(mapSourceTime) ?? exportDuration
        }

        let visibleStart = min(max(0, start), exportDuration)
        let visibleEnd = min(max(visibleStart + 0.05, end), exportDuration)
        if abs(visibleStart) < 0.01 && abs(visibleEnd - exportDuration) < 0.01 {
            return
        }

        let window = max(visibleEnd - visibleStart, 0.05)
        let fadeDuration = min(0.25, window / 4)

        layer.opacity = 0
        let show = CABasicAnimation(keyPath: "opacity")
        show.fromValue = 0
        show.toValue = Float(item.opacity)
        show.beginTime = AVCoreAnimationBeginTimeAtZero + visibleStart
        show.duration = fadeDuration
        show.fillMode = .forwards
        show.isRemovedOnCompletion = false

        let hide = CABasicAnimation(keyPath: "opacity")
        hide.fromValue = Float(item.opacity)
        hide.toValue = 0
        hide.beginTime = AVCoreAnimationBeginTimeAtZero + max(visibleEnd - fadeDuration, visibleStart)
        hide.duration = fadeDuration
        hide.fillMode = .forwards
        hide.isRemovedOnCompletion = false

        layer.add(show, forKey: "show")
        layer.add(hide, forKey: "hide")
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
        videoTrack: AVMutableCompositionTrack?,
        isMuted: Bool,
        volume: Float,
        musicTrack: AVMutableCompositionTrack?,
        musicVolume: Float
    ) -> AVAudioMix? {
        var params: [AVAudioMixInputParameters] = []

        if let videoTrack {
            let videoParams = AVMutableAudioMixInputParameters(track: videoTrack)
            let level = isMuted ? 0 : max(0, min(volume, 1))
            videoParams.setVolume(level, at: .zero)
            params.append(videoParams)
        }

        if let musicTrack {
            let musicParams = AVMutableAudioMixInputParameters(track: musicTrack)
            musicParams.setVolume(max(0, min(musicVolume, 1)), at: .zero)
            params.append(musicParams)
        }

        guard !params.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = params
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

        case .shape(let kind):
            let base: CGFloat = 120 * avgScale
            let bounds = CGRect(x: 0, y: 0, width: base, height: base)
            let shape = CAShapeLayer()
            shape.bounds = bounds
            shape.position = center
            shape.opacity = Float(item.opacity)
            shape.setAffineTransform(transform)
            shape.fillColor = UIColor(item.textColor).withAlphaComponent(0.18).cgColor
            shape.strokeColor = UIColor(item.textColor).cgColor
            shape.lineWidth = (kind == .line ? 8 : 5) * avgScale
            shape.lineCap = .round
            shape.lineJoin = .round
            shape.path = shapePath(kind: kind, in: bounds.insetBy(dx: 10 * avgScale, dy: 10 * avgScale)).cgPath
            if kind == .line || kind == .arrow {
                shape.fillColor = UIColor.clear.cgColor
            }
            return shape
        }
    }

    private static func shapePath(kind: OverlayShapeKind, in rect: CGRect) -> UIBezierPath {
        let path = UIBezierPath()
        switch kind {
        case .circle:
            path.append(UIBezierPath(ovalIn: rect))
        case .rect:
            path.append(UIBezierPath(roundedRect: rect, cornerRadius: 14))
        case .line:
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        case .arrow:
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY - 8))
            path.addLine(to: CGPoint(x: rect.maxX - 18, y: rect.minY + 18))
            path.addLine(to: CGPoint(x: rect.maxX - 18, y: rect.minY + 36))
            path.move(to: CGPoint(x: rect.maxX - 18, y: rect.minY + 18))
            path.addLine(to: CGPoint(x: rect.maxX - 36, y: rect.minY + 18))
        }
        return path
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
        exportController: ExportSessionController? = nil,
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
        await MainActor.run { exportController?.attach(exportSession) }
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
