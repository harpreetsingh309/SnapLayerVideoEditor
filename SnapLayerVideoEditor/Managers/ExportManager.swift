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

    var errorDescription: String? {
        switch self {
        case .noCreditsRemaining: return "No export credits remaining. Upgrade for more."
        case .missingVideoTrack: return "The selected video has no video track."
        case .exportSessionFailed: return "Video export failed."
        case .exportCancelled: return "Export was cancelled."
        case .saveFailed: return "Could not save the video to Photos."
        case .invalidAsset: return "Invalid video asset."
        }
    }
}

enum ExportManager {
    static func exportVideo(
        assetURL: URL,
        overlays: [OverlayItem],
        filter: VideoFilter,
        creditManager: CreditManager,
        canvasSize: CGSize,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        guard creditManager.consumeCredit() else {
            throw ExportError.noCreditsRemaining
        }

        let sourceURL: URL
        if filter == .none {
            sourceURL = assetURL
        } else {
            sourceURL = try await exportFilteredVideo(assetURL: assetURL, filter: filter, progress: { value in
                progress?(value * 0.45)
            })
        }

        let burnedURL = try await burnOverlays(
            assetURL: sourceURL,
            overlays: overlays,
            canvasSize: canvasSize,
            progress: { value in
                let base = filter == .none ? 0.0 : 0.45
                let span = filter == .none ? 1.0 : 0.45
                progress?(base + value * span)
            }
        )

        try await saveToPhotoLibrary(url: burnedURL)
        progress?(1.0)
        return burnedURL
    }

    // MARK: - Filter pass

    private static func exportFilteredVideo(
        assetURL: URL,
        filter: VideoFilter,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> URL {
        let asset = AVURLAsset(url: assetURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.missingVideoTrack
        }

        let naturalSize = try await videoTrack.load(.naturalSize)
        let transform = try await videoTrack.load(.preferredTransform)
        let renderSize = renderedSize(naturalSize: naturalSize, transform: transform)

        let composition = AVMutableComposition()
        guard let compositionVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { throw ExportError.invalidAsset }

        let duration = try await asset.load(.duration)
        try compositionVideoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: videoTrack, at: .zero)
        compositionVideoTrack.preferredTransform = transform

        if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
           let compositionAudioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            try compositionAudioTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: audioTrack, at: .zero)
        }

        let videoComposition = AVVideoComposition(asset: composition) { request in
            let source = request.sourceImage.clampedToExtent()
            let filtered = FilterManager.applyFilter(filter, to: source).cropped(to: request.sourceImage.extent)
            request.finish(with: filtered, context: nil)
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapLayer_filtered_\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: outputURL)

        guard let exportSession = AVAssetExportSession(asset: composition, presetName: AVAssetExportPreset1920x1080) else {
            throw ExportError.exportSessionFailed
        }
        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        exportSession.videoComposition = videoComposition
        _ = renderSize

        try await runExport(exportSession, progress: progress)
        return outputURL
    }

    // MARK: - Overlay burn-in

    private static func burnOverlays(
        assetURL: URL,
        overlays: [OverlayItem],
        canvasSize: CGSize,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> URL {
        let asset = AVURLAsset(url: assetURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw ExportError.missingVideoTrack
        }

        let naturalSize = try await videoTrack.load(.naturalSize)
        let transform = try await videoTrack.load(.preferredTransform)
        let renderSize = renderedSize(naturalSize: naturalSize, transform: transform)
        let duration = try await asset.load(.duration)

        let composition = AVMutableComposition()
        guard let compositionVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { throw ExportError.invalidAsset }

        try compositionVideoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: videoTrack, at: .zero)

        if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
           let compositionAudioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            try compositionAudioTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: audioTrack, at: .zero)
        }

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: 30)

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)

        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compositionVideoTrack)
        layerInstruction.setTransform(transform, at: .zero)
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
            : renderSize

        for item in overlays {
            let layer = makeOverlayLayer(item: item, renderSize: renderSize, canvasSize: safeCanvas)
            overlayContainer.addSublayer(layer)
        }

        videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(
            postProcessingAsVideoLayer: videoLayer,
            in: parentLayer
        )

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapLayer_export_\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: outputURL)

        guard let exportSession = AVAssetExportSession(asset: composition, presetName: AVAssetExportPreset1920x1080) else {
            throw ExportError.exportSessionFailed
        }
        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        exportSession.videoComposition = videoComposition

        try await runExport(exportSession, progress: progress)
        return outputURL
    }

    private static func makeOverlayLayer(item: OverlayItem, renderSize: CGSize, canvasSize: CGSize) -> CALayer {
        let scaleX = renderSize.width / canvasSize.width
        let scaleY = renderSize.height / canvasSize.height
        let avgScale = (scaleX + scaleY) / 2

        // Positions are stored as normalized 0...1 relative to canvas
        let center = CGPoint(
            x: item.position.x * renderSize.width,
            y: item.position.y * renderSize.height
        )

        switch item.type {
        case .text(let string):
            let font = item.fontStyle.uiFont(size: item.fontSize * avgScale)
            let textLayer = CATextLayer()
            textLayer.string = string
            textLayer.font = font
            textLayer.fontSize = font.pointSize
            textLayer.foregroundColor = UIColor(item.textColor).withAlphaComponent(item.opacity).cgColor
            textLayer.alignmentMode = .center
            textLayer.contentsScale = UIScreen.main.scale
            textLayer.opacity = Float(item.opacity)
            textLayer.shadowOpacity = 0.55
            textLayer.shadowRadius = 4
            textLayer.shadowOffset = CGSize(width: 0, height: 2)

            let attrs: [NSAttributedString.Key: Any] = [.font: font]
            let textSize = (string as NSString).size(withAttributes: attrs)
            let padding: CGFloat = 12
            textLayer.bounds = CGRect(
                x: 0,
                y: 0,
                width: textSize.width + padding * 2,
                height: textSize.height + padding
            )
            textLayer.position = center
            textLayer.setAffineTransform(
                CGAffineTransform(rotationAngle: CGFloat(item.rotation.radians))
                    .scaledBy(x: item.scale, y: item.scale)
            )
            return textLayer

        case .sticker(let image):
            let layer = CALayer()
            layer.contents = image.cgImage
            layer.contentsGravity = .resizeAspect
            layer.opacity = Float(item.opacity)
            let base: CGFloat = 120 * avgScale
            layer.bounds = CGRect(x: 0, y: 0, width: base, height: base)
            layer.position = center
            layer.setAffineTransform(
                CGAffineTransform(rotationAngle: CGFloat(item.rotation.radians))
                    .scaledBy(x: item.scale, y: item.scale)
            )
            return layer
        }
    }

    // MARK: - Helpers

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
