import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct MainEditorView: View {
    @Bindable var creditManager: CreditManager
    @State private var pickerManager = VideoPickerManager()
    @State private var overlays: [OverlayItem] = []
    @State private var selectedOverlayID: UUID?
    @State private var selectedFilter: VideoFilter = .none
    @State private var videoPickerItem: PhotosPickerItem?
    @State private var stickerPickerItem: PhotosPickerItem?
    @State private var showTextSheet = false
    @State private var showStickerSymbols = false
    @State private var showPaywall = false
    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var alertMessage: String?
    @State private var canvasSize: CGSize = .zero

    @State private var draftText = ""
    @State private var draftTextColor: Color = .white

    private let symbolStickers = [
        "star.fill", "heart.fill", "flame.fill", "bolt.fill",
        "sparkles", "hand.thumbsup.fill", "party.popper.fill", "camera.fill"
    ]

    init(creditManager: CreditManager = CreditManager()) {
        self.creditManager = creditManager
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topBar
                editorCanvas
                bottomToolbar
            }
            .background(Color.black.ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .task { creditManager.checkAndResetCredits() }
        .onChange(of: videoPickerItem) { _, item in
            Task { await pickerManager.loadVideo(from: item) }
        }
        .onChange(of: stickerPickerItem) { _, item in
            Task { await addSticker(from: item) }
        }
        .sheet(isPresented: $showTextSheet) { addTextSheet }
        .sheet(isPresented: $showStickerSymbols) { symbolStickerSheet }
        .sheet(isPresented: $showPaywall) {
            PaywallSheet(creditManager: creditManager)
        }
        .alert("SnapLayer", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .overlay {
            if isExporting {
                ZStack {
                    Color.black.opacity(0.55).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView(value: exportProgress)
                            .progressViewStyle(.linear)
                            .frame(width: 200)
                        Text("Exporting… \(Int(exportProgress * 100))%")
                            .foregroundStyle(.white)
                            .font(.headline)
                    }
                    .padding(24)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("SnapLayer")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.55))
                Label(creditManager.creditsLabel, systemImage: "bolt.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.yellow)
                    .lineLimit(1)
            }

            Spacer()

            if !creditManager.hasUnlimitedPro && creditManager.remainingCredits == 0 {
                Button {
                    showPaywall = true
                } label: {
                    Text("Upgrade")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.orange, in: Capsule())
                        .foregroundStyle(.white)
                }
            }

            Button {
                Task { await exportTapped() }
            } label: {
                Text("Export")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.accentColor, in: Capsule())
                    .foregroundStyle(.white)
            }
            .disabled(pickerManager.videoURL == nil || isExporting)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    // MARK: - Canvas

    private var editorCanvas: some View {
        ZStack {
            if pickerManager.isLoading {
                ProgressView("Loading video…")
                    .tint(.white)
                    .foregroundStyle(.white)
            } else {
                VideoPlayerView(videoURL: pickerManager.videoURL, selectedFilter: selectedFilter)

                OverlayCanvasView(
                    overlays: $overlays,
                    selectedOverlayID: $selectedOverlayID
                )
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { canvasSize = geo.size }
                            .onChange(of: geo.size) { _, size in canvasSize = size }
                    }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    // MARK: - Bottom toolbar

    private var bottomToolbar: some View {
        VStack(spacing: 12) {
            filterStrip

            HStack(spacing: 18) {
                PhotosPicker(selection: $videoPickerItem, matching: .videos) {
                    toolbarLabel("Import", systemImage: "video.badge.plus")
                }

                Button {
                    draftText = ""
                    draftTextColor = .white
                    showTextSheet = true
                } label: {
                    toolbarLabel("Text", systemImage: "textformat")
                }
                .disabled(pickerManager.videoURL == nil)

                Menu {
                    Button("SF Symbols") { showStickerSymbols = true }
                    PhotosPicker(selection: $stickerPickerItem, matching: .images) {
                        Label("Photo Library", systemImage: "photo")
                    }
                } label: {
                    toolbarLabel("Sticker", systemImage: "face.smiling")
                }
                .disabled(pickerManager.videoURL == nil)

                Button {
                    if !overlays.isEmpty {
                        overlays.removeAll()
                        selectedOverlayID = nil
                    }
                } label: {
                    toolbarLabel(overlays.isEmpty ? "Clear" : "Clear", systemImage: "trash")
                }
                .disabled(overlays.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .padding(.top, 10)
        .background(.ultraThinMaterial)
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(VideoFilter.allCases) { filter in
                    Button {
                        selectedFilter = filter
                    } label: {
                        VStack(spacing: 6) {
                            Image(uiImage: FilterManager.thumbnail(for: filter))
                                .resizable()
                                .scaledToFill()
                                .frame(width: 52, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(selectedFilter == filter ? Color.accentColor : .clear, lineWidth: 2)
                                }
                            Text(filter.displayName)
                                .font(.caption2)
                                .foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func toolbarLabel(_ title: String, systemImage: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.title3)
            Text(title)
                .font(.caption2)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Sheets

    private var addTextSheet: some View {
        NavigationStack {
            Form {
                TextField("Overlay text", text: $draftText)
                ColorPicker("Text color", selection: $draftTextColor)
            }
            .navigationTitle("Add Text")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showTextSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        overlays.append(
                            OverlayItem(type: .text(text), textColor: draftTextColor)
                        )
                        showTextSheet = false
                    }
                    .disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var symbolStickerSheet: some View {
        NavigationStack {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 16) {
                ForEach(symbolStickers, id: \.self) { name in
                    Button {
                        let config = UIImage.SymbolConfiguration(pointSize: 140, weight: .bold)
                        if let image = UIImage(systemName: name, withConfiguration: config)?
                            .withTintColor(.white, renderingMode: .alwaysOriginal) {
                            overlays.append(OverlayItem(type: .sticker(renderSymbol(image))))
                            showStickerSymbols = false
                        }
                    } label: {
                        Image(systemName: name)
                            .font(.largeTitle)
                            .frame(width: 64, height: 64)
                            .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding()
            .navigationTitle("Stickers")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { showStickerSymbols = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Actions

    private func addSticker(from item: PhotosPickerItem?) async {
        guard let item else { return }
        if let picked = try? await item.loadTransferable(type: StickerImage.self) {
            overlays.append(OverlayItem(type: .sticker(picked.image)))
        }
    }

    private func renderSymbol(_ image: UIImage) -> UIImage {
        let size = CGSize(width: 256, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            UIColor.clear.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            let aspect = image.size.width / max(image.size.height, 1)
            let drawSize = CGSize(width: 180 * aspect, height: 180)
            let origin = CGPoint(x: (size.width - drawSize.width) / 2, y: (size.height - drawSize.height) / 2)
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }
    }

    @MainActor
    private func exportTapped() async {
        creditManager.checkAndResetCredits()

        if !creditManager.hasUnlimitedPro && creditManager.remainingCredits == 0 {
            showPaywall = true
            return
        }

        guard let url = pickerManager.videoURL else {
            alertMessage = "Import a video first."
            return
        }

        isExporting = true
        exportProgress = 0
        defer { isExporting = false }

        do {
            _ = try await ExportManager.exportVideo(
                assetURL: url,
                overlays: overlays,
                filter: selectedFilter,
                creditManager: creditManager,
                canvasSize: canvasSize,
                progress: { value in
                    Task { @MainActor in
                        exportProgress = value
                    }
                }
            )
            alertMessage = "Saved to Photos. \(creditManager.creditsLabel)"
        } catch ExportError.noCreditsRemaining {
            showPaywall = true
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}

private struct StickerImage: Transferable {
    let image: UIImage

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { data in
            guard let image = UIImage(data: data) else {
                throw ExportError.invalidAsset
            }
            return StickerImage(image: image)
        }
    }
}

