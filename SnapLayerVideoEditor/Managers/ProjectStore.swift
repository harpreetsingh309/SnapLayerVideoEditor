import Foundation
import UIKit

enum ProjectStoreError: LocalizedError {
    case missingApplicationSupport
    case encodeFailed
    case decodeFailed
    case videoBookmarkFailed
    case videoResolveFailed
    case projectNotFound

    var errorDescription: String? {
        switch self {
        case .missingApplicationSupport: return "Could not access Application Support."
        case .encodeFailed: return "Could not encode the project."
        case .decodeFailed: return "Could not decode the project."
        case .videoBookmarkFailed: return "Could not bookmark the video file."
        case .videoResolveFailed: return "Could not reopen the saved video."
        case .projectNotFound: return "Saved project not found."
        }
    }
}

enum ProjectStore {
    private static let rootFolderName = "SnapLayer"
    private static let projectsFolderName = "Projects"
    private static let manifestName = "project.json"
    private static let videoFileName = "source.mp4"
    private static let musicFileName = "music"
    private static let stickersFolderName = "stickers"

    // MARK: - Public API

    @discardableResult
    static func save(_ snapshot: EditorProjectSnapshot) throws -> URL {
        let projectID = snapshot.id
        let directory = try projectDirectory(for: projectID)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let videoURL = try materializeVideo(from: snapshot.videoURL, into: directory)
        let videoBookmark = try makeBookmark(for: videoURL)

        var musicBookmark: Data?
        if let musicURL = snapshot.musicURL {
            let copied = try materializeMusic(from: musicURL, into: directory)
            musicBookmark = try? makeBookmark(for: copied)
        } else {
            removeMusicArtifacts(in: directory)
        }

        let stickersDir = directory.appendingPathComponent(stickersFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: stickersDir, withIntermediateDirectories: true)
        // Clear previous sticker files so deleted overlays don't linger.
        if let existing = try? FileManager.default.contentsOfDirectory(
            at: stickersDir,
            includingPropertiesForKeys: nil
        ) {
            for url in existing {
                try? FileManager.default.removeItem(at: url)
            }
        }

        var persistedOverlays: [PersistedOverlay] = []
        for item in snapshot.overlays {
            var stickerPath: String?
            if case .sticker(let image) = item.type {
                let relative = "\(stickersFolderName)/\(item.id.uuidString).png"
                let fileURL = directory.appendingPathComponent(relative)
                guard let data = image.pngData() else { continue }
                try data.write(to: fileURL, options: .atomic)
                stickerPath = relative
            }
            persistedOverlays.append(PersistedOverlay(from: item, stickerRelativePath: stickerPath))
        }

        let resolvedTitle: String = {
            let trimmed = snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? EditorProjectSnapshot.defaultTitle(for: Date()) : trimmed
        }()

        let persisted = PersistedProject(
            id: projectID,
            title: resolvedTitle,
            updatedAt: Date(),
            videoBookmark: videoBookmark,
            musicBookmark: musicBookmark,
            overlays: persistedOverlays,
            filterRaw: snapshot.filter.rawValue,
            filterIntensity: snapshot.filterIntensity,
            adjustments: PersistedAdjustments(snapshot.adjustments),
            trimStart: snapshot.trimStart,
            trimEnd: snapshot.trimEnd,
            mirrorVideo: snapshot.mirrorVideo,
            videoRotationRaw: snapshot.videoRotation.rawValue,
            aspectGuideRaw: snapshot.aspectGuide.rawValue,
            exportFadeRaw: snapshot.exportFade.rawValue,
            reverseVideo: snapshot.reverseVideo,
            playbackRate: snapshot.playbackRate,
            isMuted: snapshot.isMuted,
            volume: snapshot.volume,
            exportQualityRaw: snapshot.exportQuality.rawValue,
            musicVolume: snapshot.musicVolume
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(persisted) else {
            throw ProjectStoreError.encodeFailed
        }
        let manifestURL = directory.appendingPathComponent(manifestName)
        try data.write(to: manifestURL, options: .atomic)

        writeLatestPointer(projectID)
        return directory
    }

    static func loadLatest() -> EditorProjectSnapshot? {
        guard let id = latestProjectID() else { return nil }
        return try? load(id: id)
    }

    static func load(id: UUID) throws -> EditorProjectSnapshot {
        let directory = try projectDirectory(for: id)
        let manifestURL = directory.appendingPathComponent(manifestName)
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw ProjectStoreError.projectNotFound
        }
        let data = try Data(contentsOf: manifestURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let persisted = try? decoder.decode(PersistedProject.self, from: data) else {
            throw ProjectStoreError.decodeFailed
        }

        guard let videoURL = resolveBookmark(persisted.videoBookmark)
                ?? fallbackVideoURL(in: directory) else {
            throw ProjectStoreError.videoResolveFailed
        }

        let musicURL = persisted.musicBookmark.flatMap(resolveBookmark)
            ?? fallbackMusicURL(in: directory)

        let overlays = persisted.overlays.compactMap { $0.makeOverlay(projectDirectory: directory) }

        return EditorProjectSnapshot(
            id: persisted.id,
            title: {
                let trimmed = (persisted.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty
                    ? EditorProjectSnapshot.defaultTitle(for: persisted.updatedAt)
                    : trimmed
            }(),
            updatedAt: persisted.updatedAt,
            videoURL: videoURL,
            overlays: overlays,
            filter: VideoFilter(rawValue: persisted.filterRaw) ?? .none,
            filterIntensity: persisted.filterIntensity,
            adjustments: persisted.adjustments.adjustments,
            trimStart: persisted.trimStart,
            trimEnd: persisted.trimEnd,
            mirrorVideo: persisted.mirrorVideo,
            videoRotation: VideoRotation(rawValue: persisted.videoRotationRaw) ?? .deg0,
            aspectGuide: AspectGuide(rawValue: persisted.aspectGuideRaw) ?? .free,
            exportFade: ExportFade(rawValue: persisted.exportFadeRaw) ?? .none,
            reverseVideo: persisted.reverseVideo,
            playbackRate: persisted.playbackRate,
            isMuted: persisted.isMuted,
            volume: persisted.volume,
            exportQuality: ExportQuality(rawValue: persisted.exportQualityRaw) ?? .high,
            musicURL: musicURL,
            musicVolume: persisted.musicVolume
        )
    }

    static func list() -> [ProjectSummary] {
        guard let root = try? projectsRoot() else { return [] }
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        var summaries: [ProjectSummary] = []
        for folder in contents where folder.hasDirectoryPath {
            let manifest = folder.appendingPathComponent(manifestName)
            guard let data = try? Data(contentsOf: manifest) else { continue }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            guard let persisted = try? decoder.decode(PersistedProject.self, from: data) else { continue }
            let trimmed = (persisted.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = trimmed.isEmpty
                ? EditorProjectSnapshot.defaultTitle(for: persisted.updatedAt)
                : trimmed
            summaries.append(ProjectSummary(id: persisted.id, title: title, updatedAt: persisted.updatedAt))
        }
        return summaries.sorted { $0.updatedAt > $1.updatedAt }
    }

    static func delete(id: UUID) throws {
        let directory = try projectDirectory(for: id)
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        if latestProjectID() == id {
            clearLatestPointer()
        }
    }

    static func hasSavedProject() -> Bool {
        loadLatest() != nil
    }

    // MARK: - Paths

    private static func applicationSupport() throws -> URL {
        guard let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw ProjectStoreError.missingApplicationSupport
        }
        return url
    }

    private static func projectsRoot() throws -> URL {
        let root = try applicationSupport()
            .appendingPathComponent(rootFolderName, isDirectory: true)
            .appendingPathComponent(projectsFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private static func projectDirectory(for id: UUID) throws -> URL {
        try projectsRoot().appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private static var latestPointerURL: URL? {
        guard let root = try? applicationSupport()
            .appendingPathComponent(rootFolderName, isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent("latest_project_id.txt")
    }

    private static func writeLatestPointer(_ id: UUID) {
        guard let url = latestPointerURL else { return }
        try? id.uuidString.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func latestProjectID() -> UUID? {
        guard let url = latestPointerURL,
              let string = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              let id = UUID(uuidString: string) else {
            return list().first?.id
        }
        return id
    }

    private static func clearLatestPointer() {
        guard let url = latestPointerURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - File helpers

    private static func makeBookmark(for url: URL) throws -> Data {
        do {
            return try url.bookmarkData(
                options: [.minimalBookmark],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } catch {
            throw ProjectStoreError.videoBookmarkFailed
        }
    }

    private static func resolveBookmark(_ data: Data) -> URL? {
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else { return nil }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func materializeVideo(from source: URL, into directory: URL) throws -> URL {
        let destination = directory.appendingPathComponent(videoFileName)
        if source.standardizedFileURL == destination.standardizedFileURL {
            return destination
        }

        // Skip re-copy when the project already holds this exact file (same path or same size+mtime).
        if FileManager.default.fileExists(atPath: destination.path),
           sameVideoFile(source, destination) {
            return destination
        }

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    private static func sameVideoFile(_ a: URL, _ b: URL) -> Bool {
        if a.standardizedFileURL == b.standardizedFileURL { return true }
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard
            let aVals = try? a.resourceValues(forKeys: keys),
            let bVals = try? b.resourceValues(forKeys: keys),
            let aSize = aVals.fileSize,
            let bSize = bVals.fileSize,
            aSize == bSize,
            let aDate = aVals.contentModificationDate,
            let bDate = bVals.contentModificationDate
        else {
            return false
        }
        return abs(aDate.timeIntervalSince(bDate)) < 1
    }

    private static func materializeMusic(from source: URL, into directory: URL) throws -> URL {
        let ext = source.pathExtension.isEmpty ? "m4a" : source.pathExtension
        let destination = directory.appendingPathComponent("\(musicFileName).\(ext)")
        if source.standardizedFileURL == destination.standardizedFileURL {
            return destination
        }
        removeMusicArtifacts(in: directory)
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    private static func removeMusicArtifacts(in directory: URL) {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []
        for url in contents where url.lastPathComponent.hasPrefix(musicFileName) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func fallbackVideoURL(in directory: URL) -> URL? {
        let url = directory.appendingPathComponent(videoFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func fallbackMusicURL(in directory: URL) -> URL? {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []
        return contents.first { $0.lastPathComponent.hasPrefix(musicFileName) }
    }
}
