import Foundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import AVFoundation

@MainActor
@Observable
final class VideoPickerManager {
    var videoURL: URL?
    var duration: Double = 0
    var isLoading = false
    var errorMessage: String?

    func loadVideo(from item: PhotosPickerItem?) async {
        guard let item else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            guard let movie = try await item.loadTransferable(type: VideoFileTransferable.self) else {
                errorMessage = "Could not load the selected video."
                return
            }
            await applyVideoURL(movie.url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadVideo(url: URL) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        await applyVideoURL(url)
    }

    private func applyVideoURL(_ url: URL) async {
        videoURL = url
        let asset = AVURLAsset(url: url)
        if let loaded = try? await asset.load(.duration), loaded.seconds.isFinite {
            duration = loaded.seconds
        } else {
            duration = 0
        }
    }
}

struct VideoFileTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let tempDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent("SnapLayerVideos", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)

            let destination = tempDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension.isEmpty ? "mp4" : received.file.pathExtension)

            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: received.file, to: destination)
            return Self(url: destination)
        }
    }
}
