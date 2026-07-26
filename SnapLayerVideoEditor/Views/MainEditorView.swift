import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct MainEditorView: View {
    @Bindable var creditManager: CreditManager
    @State private var pickerManager = VideoPickerManager()
    @State private var overlays: [OverlayItem] = []
    @State private var history = OverlayHistory()
    @State private var selectedOverlayID: UUID?
    @State private var selectedFilter: VideoFilter = .none
    @State private var selectedTool: EditorTool = .filters
    @State private var videoPickerItem: PhotosPickerItem?
    @State private var stickerPickerItem: PhotosPickerItem?
    @State private var showTextSheet = false
    @State private var showStickerSymbols = false
    @State private var showPaywall = false
    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var alertMessage: String?
    @State private var canvasSize: CGSize = .zero
    @State private var isMuted = false
    @State private var playbackRate: PlaybackRate = .normal
    @State private var showGrid = false
    @State private var shareURL: URL?

    @State private var draftText = ""
    @State private var draftTextColor: Color = .white
    @State private var draftFontStyle: OverlayFontStyle = .rounded
    @State private var draftFontSize: CGFloat = 32
    @State private var editingExistingText = false

    private let symbolStickers: [(name: String, tint: Color)] = [
        ("star.fill", .yellow),
        ("heart.fill", .pink),
        ("flame.fill", .orange),
        ("bolt.fill", EditorTheme.amber),
        ("sparkles", EditorTheme.cyan),
        ("hand.thumbsup.fill", .mint),
        ("party.popper.fill", .purple),
        ("camera.fill", .white),
        ("sun.max.fill", .yellow),
        ("moon.stars.fill", .indigo),
        ("leaf.fill", .green),
        ("music.note", .cyan)
    ]

    init(creditManager: CreditManager = CreditManager()) {
        self.creditManager = creditManager
    }

    private var selectedOverlayIndex: Int? {
        overlays.firstIndex { $0.id == selectedOverlayID }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                EditorTheme.canvasBackground

                VStack(spacing: 0) {
                    topBar
                    editorCanvas
                    if selectedOverlayID != nil {
                        selectionInspector
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    bottomDock
                }
            }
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
        .sheet(item: Binding(
            get: { shareURL.map(IdentifiableURL.init) },
            set: { shareURL = $0?.url }
        )) { item in
            ShareSheet(url: item.url)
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
                exportHUD
            }
        }
        .animation(.easeInOut(duration: 0.25), value: selectedOverlayID)
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SnapLayer")
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(EditorTheme.cyan.opacity(0.85))
                Label(creditManager.creditsLabel, systemImage: "bolt.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(EditorTheme.amber)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                iconButton("arrow.uturn.backward", disabled: !history.canUndo) {
                    if let previous = history.undo(current: overlays) {
                        overlays = previous
                        selectedOverlayID = nil
                    }
                }
                iconButton("arrow.uturn.forward", disabled: !history.canRedo) {
                    if let next = history.redo(current: overlays) {
                        overlays = next
                        selectedOverlayID = nil
                    }
                }
                iconButton(showGrid ? "grid" : "grid", tint: showGrid ? EditorTheme.cyan : .white) {
                    showGrid.toggle()
                }
            }

            if !creditManager.hasUnlimitedPro && creditManager.remainingCredits == 0 {
                Button {
                    showPaywall = true
                } label: {
                    Text("Upgrade")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(EditorTheme.coral.gradient, in: Capsule())
                        .foregroundStyle(.white)
                }
            }

            Button {
                Task { await exportTapped() }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(EditorTheme.cyan.gradient, in: Capsule())
                    .foregroundStyle(.black)
            }
            .disabled(pickerManager.videoURL == nil || isExporting)
            .opacity(pickerManager.videoURL == nil ? 0.45 : 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(EditorTheme.panel)
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [EditorTheme.cyan.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1)
        }
    }

    // MARK: - Canvas

    private var editorCanvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.black.opacity(0.55))
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [EditorTheme.cyan.opacity(0.45), .white.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                }
                .shadow(color: EditorTheme.cyan.opacity(0.12), radius: 24, y: 8)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

            Group {
                if pickerManager.isLoading {
                    ProgressView("Loading video…")
                        .tint(EditorTheme.cyan)
                        .foregroundStyle(.white)
                } else {
                    VideoPlayerView(
                        videoURL: pickerManager.videoURL,
                        selectedFilter: selectedFilter,
                        isMuted: $isMuted,
                        playbackRate: $playbackRate
                    )

                    OverlayCanvasView(
                        overlays: $overlays,
                        selectedOverlayID: $selectedOverlayID,
                        showGrid: showGrid,
                        onChanged: { history.checkpoint(overlays) }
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
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Selection inspector

    private var selectionInspector: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    duplicateSelected()
                } label: {
                    inspectorChip("Duplicate", systemImage: "plus.square.on.square")
                }
                Button {
                    centerSelected()
                } label: {
                    inspectorChip("Center", systemImage: "dot.scope")
                }
                Button {
                    bringSelectedForward()
                } label: {
                    inspectorChip("Front", systemImage: "square.2.layers.3d.top.filled")
                }
                if case .text = selectedOverlay()?.type {
                    Button {
                        beginEditSelectedText()
                    } label: {
                        inspectorChip("Edit", systemImage: "pencil")
                    }
                }
                Spacer(minLength: 0)
            }

            if let index = selectedOverlayIndex {
                HStack {
                    Text("Opacity")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Slider(
                        value: Binding(
                            get: { overlays[index].opacity },
                            set: { overlays[index].opacity = $0 }
                        ),
                        in: 0.15...1
                    ) { editing in
                        if !editing { history.checkpoint(overlays) }
                    }
                    .tint(EditorTheme.cyan)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(EditorTheme.panel)
    }

    // MARK: - Bottom dock

    private var bottomDock: some View {
        VStack(spacing: 12) {
            toolSwitcher

            Group {
                switch selectedTool {
                case .filters:
                    filterStrip
                case .text:
                    textToolPanel
                case .stickers:
                    stickerToolPanel
                case .adjust:
                    adjustPanel
                }
            }
            .frame(minHeight: 86)
        }
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(
            EditorTheme.panel
                .overlay(alignment: .top) {
                    LinearGradient(colors: [EditorTheme.cyan.opacity(0.25), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(height: 1)
                }
        )
    }

    private var toolSwitcher: some View {
        HStack(spacing: 8) {
            ForEach(EditorTool.allCases) { tool in
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                        selectedTool = tool
                    }
                    if tool == .text, pickerManager.videoURL != nil {
                        // keep panel; user taps Add
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tool.systemImage)
                            .font(.body.weight(.semibold))
                        Text(tool.title)
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(selectedTool == tool ? .black : .white.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        selectedTool == tool ? AnyShapeStyle(EditorTheme.cyan.gradient) : AnyShapeStyle(Color.white.opacity(0.08)),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(tool != .filters && tool != .adjust && pickerManager.videoURL == nil)
                .opacity((tool != .filters && tool != .adjust && pickerManager.videoURL == nil) ? 0.4 : 1)
            }
        }
        .padding(.horizontal, 14)
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(VideoFilter.allCases) { filter in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedFilter = filter
                        }
                    } label: {
                        VStack(spacing: 7) {
                            Image(uiImage: FilterManager.thumbnail(for: filter))
                                .resizable()
                                .scaledToFill()
                                .frame(width: 58, height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(
                                            selectedFilter == filter ? EditorTheme.cyan : .white.opacity(0.12),
                                            lineWidth: selectedFilter == filter ? 2.5 : 1
                                        )
                                }
                                .shadow(color: selectedFilter == filter ? EditorTheme.cyan.opacity(0.45) : .clear, radius: 8)
                            Text(filter.displayName)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(selectedFilter == filter ? EditorTheme.cyan : .white.opacity(0.75))
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var textToolPanel: some View {
        HStack(spacing: 12) {
            PhotosPicker(selection: $videoPickerItem, matching: .videos) {
                dockAction("Import", systemImage: "video.badge.plus")
            }
            Button {
                editingExistingText = false
                draftText = ""
                draftTextColor = .white
                draftFontStyle = .rounded
                draftFontSize = 32
                showTextSheet = true
            } label: {
                dockAction("Add Text", systemImage: "plus.bubble.fill", emphasized: true)
            }
            Button {
                checkpointAndClearOverlays()
            } label: {
                dockAction("Clear", systemImage: "trash")
            }
            .disabled(overlays.isEmpty)
            .opacity(overlays.isEmpty ? 0.4 : 1)
        }
        .padding(.horizontal, 16)
    }

    private var stickerToolPanel: some View {
        HStack(spacing: 12) {
            Button {
                showStickerSymbols = true
            } label: {
                dockAction("Symbols", systemImage: "face.smiling.fill", emphasized: true)
            }
            PhotosPicker(selection: $stickerPickerItem, matching: .images) {
                dockAction("Photo", systemImage: "photo.on.rectangle")
            }
            Button {
                checkpointAndClearOverlays()
            } label: {
                dockAction("Clear", systemImage: "trash")
            }
            .disabled(overlays.isEmpty)
            .opacity(overlays.isEmpty ? 0.4 : 1)
        }
        .padding(.horizontal, 16)
    }

    private var adjustPanel: some View {
        HStack(spacing: 12) {
            PhotosPicker(selection: $videoPickerItem, matching: .videos) {
                dockAction("Import", systemImage: "video.badge.plus", emphasized: true)
            }
            Button {
                isMuted.toggle()
            } label: {
                dockAction(isMuted ? "Unmute" : "Mute", systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            }
            Menu {
                ForEach(PlaybackRate.allCases) { rate in
                    Button(rate.label) { playbackRate = rate }
                }
            } label: {
                dockAction(playbackRate.label, systemImage: "gauge.with.dots.needle.33percent")
            }
            Button {
                selectedFilter = .none
                overlays.removeAll()
                selectedOverlayID = nil
                history.checkpoint(overlays)
            } label: {
                dockAction("Reset", systemImage: "arrow.counterclockwise")
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - HUD / sheets

    private var exportHUD: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView(value: exportProgress)
                    .progressViewStyle(.linear)
                    .tint(EditorTheme.cyan)
                    .frame(width: 210)
                Text("Exporting… \(Int(exportProgress * 100))%")
                    .foregroundStyle(.white)
                    .font(.headline)
            }
            .padding(26)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(EditorTheme.cyan.opacity(0.35), lineWidth: 1)
            }
        }
    }

    private var addTextSheet: some View {
        NavigationStack {
            Form {
                Section("Content") {
                    TextField("Overlay text", text: $draftText, axis: .vertical)
                        .lineLimit(2...4)
                    ColorPicker("Color", selection: $draftTextColor)
                }
                Section("Style") {
                    Picker("Font", selection: $draftFontStyle) {
                        ForEach(OverlayFontStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Text("Size")
                        Slider(value: $draftFontSize, in: 18...64)
                        Text("\(Int(draftFontSize))")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    Text(draftText.isEmpty ? "Preview" : draftText)
                        .font(.system(size: min(draftFontSize, 36), weight: draftFontStyle.weight, design: draftFontStyle.design))
                        .foregroundStyle(draftTextColor)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .navigationTitle(editingExistingText ? "Edit Text" : "Add Text")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showTextSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingExistingText ? "Save" : "Add") {
                        applyTextDraft()
                    }
                    .disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var symbolStickerSheet: some View {
        NavigationStack {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 16) {
                ForEach(symbolStickers, id: \.name) { sticker in
                    Button {
                        addSymbolSticker(name: sticker.name, tint: sticker.tint)
                    } label: {
                        Image(systemName: sticker.name)
                            .font(.largeTitle)
                            .foregroundStyle(sticker.tint)
                            .frame(width: 68, height: 68)
                            .background(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.12), Color.white.opacity(0.04)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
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
        .presentationDetents([.medium, .large])
    }

    // MARK: - Helpers

    private func iconButton(_ systemImage: String, disabled: Bool = false, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(disabled ? tint.opacity(0.28) : tint)
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(0.08), in: Circle())
        }
        .disabled(disabled)
        .buttonStyle(.plain)
    }

    private func inspectorChip(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.1), in: Capsule())
            .foregroundStyle(.white)
    }

    private func dockAction(_ title: String, systemImage: String, emphasized: Bool = false) -> some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
            Text(title)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(emphasized ? .black : .white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(
            emphasized ? AnyShapeStyle(EditorTheme.cyan.gradient) : AnyShapeStyle(Color.white.opacity(0.08)),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }

    private func selectedOverlay() -> OverlayItem? {
        guard let selectedOverlayID else { return nil }
        return overlays.first { $0.id == selectedOverlayID }
    }

    private func checkpointAndClearOverlays() {
        history.checkpoint(overlays)
        overlays.removeAll()
        selectedOverlayID = nil
    }

    private func duplicateSelected() {
        guard let item = selectedOverlay() else { return }
        history.checkpoint(overlays)
        let copy = item.duplicated()
        overlays.append(copy)
        selectedOverlayID = copy.id
    }

    private func centerSelected() {
        guard let index = selectedOverlayIndex else { return }
        history.checkpoint(overlays)
        overlays[index].position = CGPoint(x: 0.5, y: 0.5)
    }

    private func bringSelectedForward() {
        guard let index = selectedOverlayIndex else { return }
        history.checkpoint(overlays)
        let item = overlays.remove(at: index)
        overlays.append(item)
        selectedOverlayID = item.id
    }

    private func beginEditSelectedText() {
        guard let item = selectedOverlay(), case .text(let string) = item.type else { return }
        editingExistingText = true
        draftText = string
        draftTextColor = item.textColor
        draftFontStyle = item.fontStyle
        draftFontSize = item.fontSize
        showTextSheet = true
    }

    private func applyTextDraft() {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        history.checkpoint(overlays)

        if editingExistingText, let index = selectedOverlayIndex {
            overlays[index].type = .text(text)
            overlays[index].textColor = draftTextColor
            overlays[index].fontStyle = draftFontStyle
            overlays[index].fontSize = draftFontSize
        } else {
            let item = OverlayItem(
                type: .text(text),
                textColor: draftTextColor,
                fontSize: draftFontSize,
                fontStyle: draftFontStyle
            )
            overlays.append(item)
            selectedOverlayID = item.id
        }
        showTextSheet = false
        editingExistingText = false
    }

    private func addSymbolSticker(name: String, tint: Color) {
        let config = UIImage.SymbolConfiguration(pointSize: 140, weight: .bold)
        guard let image = UIImage(systemName: name, withConfiguration: config)?
            .withTintColor(UIColor(tint), renderingMode: .alwaysOriginal) else { return }
        history.checkpoint(overlays)
        let item = OverlayItem(type: .sticker(renderSymbol(image)))
        overlays.append(item)
        selectedOverlayID = item.id
        showStickerSymbols = false
    }

    private func addSticker(from item: PhotosPickerItem?) async {
        guard let item else { return }
        if let picked = try? await item.loadTransferable(type: StickerImage.self) {
            history.checkpoint(overlays)
            let overlay = OverlayItem(type: .sticker(picked.image))
            overlays.append(overlay)
            selectedOverlayID = overlay.id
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
            let exported = try await ExportManager.exportVideo(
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
            shareURL = exported
            alertMessage = nil
        } catch ExportError.noCreditsRemaining {
            showPaywall = true
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}

private struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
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
