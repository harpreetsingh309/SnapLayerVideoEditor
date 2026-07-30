import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct MainEditorView: View {
    @Bindable var creditManager: CreditManager
    var onClose: (() -> Void)?

    @State private var pickerManager = VideoPickerManager()
    @State private var overlays: [OverlayItem] = []
    @State private var history = OverlayHistory()
    @State private var selectedOverlayID: UUID?
    @State private var selectedFilter: VideoFilter = .none
    @State private var selectedTool: EditorTool
    @State private var videoPickerItem: PhotosPickerItem?
    @State private var stickerPickerItem: PhotosPickerItem?
    @State private var showTextSheet = false
    @State private var showStickerSymbols = false
    @State private var showPaywall = false
    @State private var showExportReview = false
    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var alertMessage: String?
    @State private var canvasSize: CGSize = .zero
    @State private var isMuted = false
    @State private var playbackRate: PlaybackRate = .normal
    @State private var showGrid = false
    @State private var shareURL: URL?

    @State private var isLooping = true
    @State private var volume: Float = 1
    @State private var adjustments = ColorAdjustments.default
    @State private var aspectGuide: AspectGuide = .free
    @State private var trimStart: Double = 0
    @State private var trimEnd: Double = 0
    @State private var draftShowOutline = false
    @State private var confirmReset = false

    @State private var mirrorVideo = false
    @State private var videoRotation: VideoRotation = .deg0
    @State private var exportFade: ExportFade = .none
    @State private var reverseVideo = false
    @State private var exportQuality: ExportQuality = .high
    @State private var showOriginal = false
    @State private var clipboardOverlay: OverlayItem?
    @State private var showDrawingSheet = false
    @State private var drawingBackground: UIImage?
    @State private var draftHasBackground = false
    @State private var draftBackgroundColor: Color = .black.opacity(0.55)
    @State private var playbackTime: Double = 0
    @State private var filterIntensity: Double = 1

    @State private var musicURL: URL?
    @State private var musicVolume: Float = 0.8
    @State private var showMusicImporter = false
    @State private var projectID: UUID = UUID()
    @State private var projectTitle: String = ""
    @State private var didApplyProjectSnapshot = false
    @State private var preserveTrimOnNextDuration = false
    @State private var isDirty = false
    @State private var confirmDiscard = false
    @State private var showRenameOnSave = false
    @State private var renameDraft = ""
    @State private var autosaveTask: Task<Void, Never>?

    @State private var draftText = ""
    @State private var draftTextColor: Color = .white
    @State private var draftFontStyle: OverlayFontStyle = .rounded
    @State private var draftFontSize: CGFloat = 32
    @State private var editingExistingText = false

    private let initialProjectSnapshot: EditorProjectSnapshot?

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

    init(
        creditManager: CreditManager = CreditManager(),
        initialTool: EditorTool = .filters,
        projectSnapshot: EditorProjectSnapshot? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.creditManager = creditManager
        self.onClose = onClose
        self.initialProjectSnapshot = projectSnapshot
        _selectedTool = State(initialValue: initialTool)
        if let projectSnapshot {
            _projectID = State(initialValue: projectSnapshot.id)
        }
    }

    private var selectedOverlayIndex: Int? {
        overlays.firstIndex { $0.id == selectedOverlayID }
    }

    var body: some View {
        ZStack {
            EditorTheme.canvasBackground

            VStack(spacing: 0) {
                topBar
                editorCanvas
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomDock
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .navigationBarHidden(true)
        .ignoresSafeArea(.keyboard)
        .task {
            creditManager.checkAndResetCredits()
            await applyInitialProjectIfNeeded()
        }
        .onChange(of: videoPickerItem) { _, item in
            Task { await pickerManager.loadVideo(from: item) }
        }
        .onChange(of: pickerManager.duration) { _, duration in
            if preserveTrimOnNextDuration {
                preserveTrimOnNextDuration = false
                if trimEnd > duration {
                    trimEnd = duration
                    trimStart = min(trimStart, max(0, trimEnd - 0.2))
                }
                return
            }
            trimStart = 0
            trimEnd = duration
        }
        .onChange(of: stickerPickerItem) { _, item in
            Task { await addSticker(from: item) }
        }
        .fileImporter(
            isPresented: $showMusicImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: false
        ) { result in
            handleMusicImport(result)
        }
        .sheet(isPresented: $showTextSheet) { addTextSheet }
        .sheet(isPresented: $showStickerSymbols) { symbolStickerSheet }
        .sheet(isPresented: $showDrawingSheet) {
            DrawingCanvasView(
                backgroundImage: drawingBackground,
                onComplete: { image in
                    history.checkpoint(overlays)
                    let item = OverlayItem(type: .sticker(image), scale: drawingBackground == nil ? 1 : 1.35)
                    overlays.append(item)
                    selectedOverlayID = item.id
                    showDrawingSheet = false
                    drawingBackground = nil
                },
                onCancel: {
                    showDrawingSheet = false
                    drawingBackground = nil
                }
            )
        }
        .sheet(isPresented: $showPaywall) {
            PaywallSheet(creditManager: creditManager)
        }
        .fullScreenCover(isPresented: $showExportReview) {
            if let url = pickerManager.videoURL {
                ExportReviewView(
                    videoURL: url,
                    overlays: overlays,
                    filter: selectedFilter,
                    adjustments: adjustments,
                    filterIntensity: filterIntensity,
                    trimStart: trimStart,
                    trimEnd: trimEnd > 0 ? trimEnd : pickerManager.duration,
                    mirrorVideo: mirrorVideo,
                    videoRotation: videoRotation,
                    aspectGuide: aspectGuide,
                    fade: exportFade,
                    reverseVideo: reverseVideo,
                    playbackRate: playbackRate,
                    isMuted: isMuted,
                    volume: volume,
                    musicURL: musicURL,
                    musicVolume: musicVolume,
                    canvasSize: canvasSize,
                    creditManager: creditManager,
                    exportQuality: $exportQuality,
                    onFinished: { exported in
                        shareURL = exported
                        showExportReview = false
                    },
                    onNeedPaywall: {
                        showExportReview = false
                        showPaywall = true
                    }
                )
            }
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
        .alert("Reset editor?", isPresented: $confirmReset) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                performFullReset()
            }
        } message: {
            Text("This clears overlays, filters, adjustments, trim, and playback settings.")
        }
        .alert("Discard changes?", isPresented: $confirmDiscard) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard", role: .destructive) {
                isDirty = false
                onClose?()
            }
        } message: {
            Text("You have unsaved edits. Leave without saving?")
        }
        .alert("Save Project", isPresented: $showRenameOnSave) {
            TextField("Title", text: $renameDraft)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    projectTitle = trimmed
                }
                persistProject(showAlert: true)
            }
        } message: {
            Text("Name this edit, or leave blank for a date-based title.")
        }
        .animation(.easeInOut(duration: 0.25), value: selectedOverlayID)
        .animation(.easeInOut(duration: 0.25), value: selectedTool)
        .onChange(of: overlays) { _, _ in markDirty() }
        .onChange(of: selectedFilter) { _, _ in markDirty() }
        .onChange(of: filterIntensity) { _, _ in markDirty() }
        .onChange(of: adjustments) { _, _ in markDirty() }
        .onChange(of: trimStart) { _, _ in markDirty() }
        .onChange(of: trimEnd) { _, _ in markDirty() }
        .onChange(of: mirrorVideo) { _, _ in markDirty() }
        .onChange(of: videoRotation) { _, _ in markDirty() }
        .onChange(of: aspectGuide) { _, _ in markDirty() }
        .onChange(of: exportFade) { _, _ in markDirty() }
        .onChange(of: reverseVideo) { _, _ in markDirty() }
        .onChange(of: playbackRate) { _, _ in markDirty() }
        .onChange(of: isMuted) { _, _ in markDirty() }
        .onChange(of: volume) { _, _ in markDirty() }
        .onChange(of: musicURL) { _, _ in markDirty() }
        .onChange(of: musicVolume) { _, _ in markDirty() }
        .onChange(of: exportQuality) { _, _ in markDirty() }
        .onChange(of: pickerManager.videoURL) { _, _ in markDirty() }
        .onDisappear {
            autosaveTask?.cancel()
            autosaveTask = nil
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 10) {
            if onClose != nil {
                Button {
                    requestClose()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to home")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(projectTitle.isEmpty ? "SnapLayer" : projectTitle)
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(EditorTheme.cyan.opacity(0.85))
                    .lineLimit(1)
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

            if pickerManager.videoURL != nil {
                PhotosPicker(selection: $videoPickerItem, matching: .videos) {
                    Label("Replace", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.1), in: Capsule())
                        .foregroundStyle(.white)
                }

                Button {
                    beginSaveFlow()
                } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.1), in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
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
                openExportReview()
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(EditorTheme.cyan.gradient, in: Capsule())
                    .foregroundStyle(.black)
            }
            .disabled(pickerManager.videoURL == nil)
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
                } else if pickerManager.videoURL == nil {
                    importHeroCTA
                } else {
                    VideoPlayerView(
                        videoURL: pickerManager.videoURL,
                        selectedFilter: selectedFilter,
                        adjustments: adjustments,
                        filterIntensity: filterIntensity,
                        trimStart: trimStart,
                        trimEnd: trimEnd > 0 ? trimEnd : pickerManager.duration,
                        mirrorVideo: mirrorVideo,
                        videoRotation: videoRotation,
                        aspectGuide: aspectGuide,
                        exportFade: exportFade,
                        reverseVideo: reverseVideo,
                        showOriginal: showOriginal,
                        musicURL: musicURL,
                        musicVolume: musicVolume,
                        onTimeUpdate: { playbackTime = $0 },
                        isMuted: $isMuted,
                        playbackRate: $playbackRate,
                        isLooping: $isLooping,
                        volume: $volume
                    )

                    OverlayCanvasView(
                        overlays: $overlays,
                        selectedOverlayID: $selectedOverlayID,
                        showGrid: showGrid,
                        aspectGuide: aspectGuide,
                        playbackTime: playbackTime,
                        controlsBottomInset: VideoPlayerView.controlsReservedHeight,
                        onChanged: {
                            history.checkpoint(overlays)
                            markDirty()
                        }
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

    private var importHeroCTA: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(EditorTheme.amber.opacity(0.18))
                    .frame(width: 120, height: 120)
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 46, weight: .semibold))
                    .foregroundStyle(EditorTheme.amber)
            }

            VStack(spacing: 8) {
                Text("Import from Gallery")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Pick a video from Photos to start editing\nwith filters, text, and stickers.")
                    .multilineTextAlignment(.center)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
            }

            PhotosPicker(selection: $videoPickerItem, matching: .videos) {
                Label("Choose Video", systemImage: "plus.circle.fill")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 16)
                    .background(EditorTheme.amber.gradient, in: Capsule())
                    .shadow(color: EditorTheme.amber.opacity(0.35), radius: 16, y: 6)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Selection inspector (single horizontal strip)

    private var selectionInspector: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    selectionChip("Duplicate", systemImage: "plus.square.on.square", action: duplicateSelected)
                    selectionChip("Copy", systemImage: "doc.on.doc", action: copySelected)
                    if clipboardOverlay != nil {
                        selectionChip("Paste", systemImage: "doc.on.clipboard", action: pasteClipboard)
                    }
                    selectionChip("Center", systemImage: "dot.scope", action: centerSelected)
                    selectionChip("Front", systemImage: "square.2.layers.3d.top.filled", action: bringSelectedForward)
                    selectionChip("Back", systemImage: "square.2.layers.3d.bottom.filled", action: sendSelectedBackward)
                    selectionChip("Delete", systemImage: "trash", action: deleteSelected)
                    selectionChip("Reset Time", systemImage: "clock.arrow.circlepath", action: resetSelectedTiming)
                    selectionChip("Flip H", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right", action: toggleFlipHorizontal)
                    selectionChip("Flip V", systemImage: "arrow.up.and.down.righttriangle.up.righttriangle.down", action: toggleFlipVertical)
                    selectionChip("Rotate", systemImage: "rotate.right", action: rotateSelected90)
                    selectionChip(
                        selectedOverlay()?.isLocked == true ? "Unlock" : "Lock",
                        systemImage: selectedOverlay()?.isLocked == true ? "lock.open.fill" : "lock.fill",
                        action: toggleLockSelected
                    )
                    selectionChip("L", systemImage: "align.horizontal.left") { alignSelected(x: 0.18) }
                    selectionChip("R", systemImage: "align.horizontal.right") { alignSelected(x: 0.82) }
                    selectionChip("T", systemImage: "align.vertical.top") { alignSelected(y: 0.18) }
                    selectionChip("B", systemImage: "align.vertical.bottom") { alignSelected(y: 0.82) }

                    if case .text = selectedOverlay()?.type {
                        selectionChip("Edit", systemImage: "pencil", action: beginEditSelectedText)
                        selectionChip(
                            selectedOverlay()?.showOutline == true ? "Outline✓" : "Outline",
                            systemImage: "text.badge.checkmark",
                            action: toggleOutlineSelected
                        )
                        selectionChip(
                            selectedOverlay()?.hasBackground == true ? "BG✓" : "BG",
                            systemImage: "rectangle.fill.on.rectangle.fill",
                            action: toggleBackgroundSelected
                        )
                    }

                    if case .shape = selectedOverlay()?.type {
                        ForEach(EditorTheme.textPresets.prefix(6), id: \.self) { color in
                            Button {
                                setSelectedShapeColor(color)
                            } label: {
                                Circle()
                                    .fill(color)
                                    .frame(width: 28, height: 28)
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedOverlayID = nil
                        }
                    } label: {
                        Label("Done", systemImage: "xmark")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.14), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
            }

            if let index = selectedOverlayIndex {
                let clipStart = trimStart
                let clipEnd = trimEnd > trimStart ? trimEnd : max(pickerManager.duration, trimStart + 0.2)

                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        Text("Opacity")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(width: 44, alignment: .leading)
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
                        .controlSize(.small)
                    }

                    HStack(spacing: 10) {
                        Text("In")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(width: 44, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { overlays[index].visibleStart ?? clipStart },
                                set: { newValue in
                                    let end = overlays[index].visibleEnd ?? clipEnd
                                    overlays[index].visibleStart = min(newValue, end - 0.1)
                                }
                            ),
                            in: clipStart...clipEnd
                        ) { editing in
                            if !editing { history.checkpoint(overlays) }
                        }
                        .tint(EditorTheme.amber)
                        .controlSize(.small)
                        Text(formatTime(overlays[index].visibleStart ?? clipStart))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.55))
                            .frame(width: 40, alignment: .trailing)
                    }

                    HStack(spacing: 10) {
                        Text("Out")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(width: 44, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { overlays[index].visibleEnd ?? clipEnd },
                                set: { newValue in
                                    let start = overlays[index].visibleStart ?? clipStart
                                    overlays[index].visibleEnd = max(newValue, start + 0.1)
                                }
                            ),
                            in: clipStart...clipEnd
                        ) { editing in
                            if !editing { history.checkpoint(overlays) }
                        }
                        .tint(EditorTheme.coral)
                        .controlSize(.small)
                        Text(formatTime(overlays[index].visibleEnd ?? clipEnd))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.55))
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func selectionChip(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.1), in: Capsule())
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bottom dock

    private var bottomDock: some View {
        VStack(spacing: 10) {
            toolSwitcher

            // Only one content area at a time: selection tools OR active tool panel.
            Group {
                if selectedOverlayID != nil {
                    selectionInspector
                        .transition(.opacity)
                } else {
                    activeToolPanel
                        .transition(.opacity)
                }
            }
            .frame(maxHeight: 190, alignment: .top)
            .clipped()
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(
            EditorTheme.panel
                .overlay(alignment: .top) {
                    LinearGradient(colors: [EditorTheme.cyan.opacity(0.25), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(height: 1)
                }
                .ignoresSafeArea(edges: .bottom)
        )
    }

    @ViewBuilder
    private var activeToolPanel: some View {
        switch selectedTool {
        case .filters:
            filterStrip
        case .text:
            textToolPanel
        case .stickers:
            stickerToolPanel
        case .draw:
            drawToolPanel
        case .adjust:
            adjustPanel
        case .trim:
            trimPanel
        }
    }

    private var toolSwitcher: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(EditorTool.allCases) { tool in
                    let isSelected = selectedTool == tool
                    let needsVideo = toolRequiresVideo(tool)
                    let disabled = needsVideo && pickerManager.videoURL == nil

                    Button {
                        guard !disabled else { return }
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            selectedOverlayID = nil
                            selectedTool = tool
                        }
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: tool.systemImage)
                                .font(.body.weight(.semibold))
                            Text(tool.title)
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.7))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background {
                            if isSelected {
                                Capsule().fill(EditorTheme.cyan.gradient)
                            } else {
                                Capsule().fill(Color.white.opacity(0.07))
                            }
                        }
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    isSelected ? Color.clear : Color.white.opacity(0.1),
                                    lineWidth: 1
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(disabled)
                    .opacity(disabled ? 0.35 : 1)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 14)
        }
    }

    private var filterStrip: some View {
        VStack(spacing: 8) {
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

            if selectedFilter != .none {
                HStack(spacing: 10) {
                    Text("Intensity")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 58, alignment: .leading)
                    Slider(value: $filterIntensity, in: 0...1)
                        .tint(EditorTheme.cyan)
                        .controlSize(.small)
                    Text("\(Int(filterIntensity * 100))%")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 36, alignment: .trailing)
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var textToolPanel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button {
                    editingExistingText = false
                    draftText = ""
                    draftTextColor = .white
                    draftFontStyle = .rounded
                    draftFontSize = 32
                    draftShowOutline = false
                    draftHasBackground = false
                    draftBackgroundColor = .black.opacity(0.55)
                    showTextSheet = true
                } label: {
                    dockAction("Add Text", systemImage: "plus.bubble.fill", emphasized: true)
                }
                .frame(width: 88)

                ForEach(CaptionTemplate.all) { template in
                    Button {
                        applyCaptionTemplate(template)
                    } label: {
                        VStack(spacing: 6) {
                            Text(template.title)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                            Text(template.sampleText)
                                .font(.system(size: 11, weight: template.fontStyle.weight, design: template.fontStyle.design))
                                .foregroundStyle(template.textColor)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background {
                                    if template.hasBackground {
                                        Capsule().fill(template.backgroundColor)
                                    } else {
                                        Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 1)
                                    }
                                }
                        }
                        .frame(width: 86, height: 72)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                ForEach(EditorTheme.quickEmojis, id: \.self) { emoji in
                    Button {
                        addQuickEmoji(emoji)
                    } label: {
                        Text(emoji)
                            .font(.title2)
                            .frame(width: 52, height: 72)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    checkpointAndClearOverlays()
                } label: {
                    dockAction("Clear", systemImage: "trash")
                }
                .frame(width: 72)
                .disabled(overlays.isEmpty)
                .opacity(overlays.isEmpty ? 0.4 : 1)
            }
            .padding(.horizontal, 14)
        }
    }

    private var stickerToolPanel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button {
                    showStickerSymbols = true
                } label: {
                    dockAction("Symbols", systemImage: "face.smiling.fill", emphasized: true)
                }
                .frame(width: 88)

                PhotosPicker(selection: $stickerPickerItem, matching: .images) {
                    dockAction("Photo", systemImage: "photo.on.rectangle")
                }
                .frame(width: 72)

                Button {
                    Task { await captureFrameAsSticker() }
                } label: {
                    dockAction("Capture", systemImage: "camera.viewfinder")
                }
                .frame(width: 80)

                ForEach(OverlayShapeKind.allCases) { shape in
                    Button {
                        addShapeOverlay(shape)
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: shape.systemImage)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(EditorTheme.cyan)
                            Text(shape.title)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                        .frame(width: 64, height: 72)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                ForEach(EditorTheme.quickEmojis, id: \.self) { emoji in
                    Button {
                        addQuickEmoji(emoji)
                    } label: {
                        Text(emoji)
                            .font(.title2)
                            .frame(width: 52, height: 72)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    checkpointAndClearOverlays()
                } label: {
                    dockAction("Clear", systemImage: "trash")
                }
                .frame(width: 72)
                .disabled(overlays.isEmpty)
                .opacity(overlays.isEmpty ? 0.4 : 1)
            }
            .padding(.horizontal, 14)
        }
    }

    private var drawToolPanel: some View {
        HStack(spacing: 12) {
            Button {
                drawingBackground = nil
                showDrawingSheet = true
            } label: {
                dockAction("Blank", systemImage: "pencil.tip.crop.circle", emphasized: true)
            }
            Button {
                Task { await openDrawOnFrame() }
            } label: {
                dockAction("On Frame", systemImage: "paintbrush.pointed.fill")
            }
            .disabled(pickerManager.videoURL == nil)
            .opacity(pickerManager.videoURL == nil ? 0.4 : 1)
            Button {
                Task { await captureFrameAsSticker() }
            } label: {
                dockAction("Capture", systemImage: "camera.viewfinder")
            }
            .disabled(pickerManager.videoURL == nil)
            .opacity(pickerManager.videoURL == nil ? 0.4 : 1)
        }
        .padding(.horizontal, 16)
    }

    private var adjustPanel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                adjustCard(width: 200) {
                    labeledSlider("Brightness", value: $adjustments.brightness, range: -0.5...0.5)
                    labeledSlider("Contrast", value: $adjustments.contrast, range: 0.5...1.5)
                    labeledSlider("Saturation", value: $adjustments.saturation, range: 0...2)
                }

                adjustCard(width: 200) {
                    labeledSlider("Vignette", value: $adjustments.vignette, range: 0...1)
                    labeledSlider("Warmth", value: $adjustments.warmth, range: -1...1)
                }

                adjustCard(width: 170) {
                    Text("Aspect")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Picker("Aspect", selection: $aspectGuide) {
                        ForEach(AspectGuide.allCases) { guide in
                            Text(guide.title).tag(guide)
                        }
                    }
                    .pickerStyle(.segmented)

                    labeledSlider("Volume", value: Binding(
                        get: { Double(volume) },
                        set: { volume = Float($0) }
                    ), range: 0...1)
                }

                adjustCard(width: 180) {
                    Text("Music")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Button {
                        showMusicImporter = true
                    } label: {
                        Label(musicURL == nil ? "Add Audio" : "Replace", systemImage: "music.note")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(EditorTheme.cyan.opacity(0.9), in: Capsule())
                            .foregroundStyle(.black)
                    }
                    .buttonStyle(.plain)

                    if musicURL != nil {
                        labeledSlider("Bed", value: Binding(
                            get: { Double(musicVolume) },
                            set: { musicVolume = Float($0) }
                        ), range: 0...1)
                        Button {
                            musicURL = nil
                        } label: {
                            Label("Remove", systemImage: "xmark")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.1), in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                }

                adjustCard(width: 150) {
                    Text("Rotate")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Button {
                        videoRotation = videoRotation.next
                    } label: {
                        Label(videoRotation.label, systemImage: "rotate.right")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.1), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    Text("Fade")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Picker("Fade", selection: $exportFade) {
                        ForEach(ExportFade.allCases) { fade in
                            Text(fade.title).tag(fade)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                adjustCard(width: 150) {
                    Toggle(isOn: $isLooping) {
                        Text("Loop")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .tint(EditorTheme.cyan)

                    Toggle(isOn: $mirrorVideo) {
                        Text("Mirror")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .tint(EditorTheme.cyan)

                    Toggle(isOn: $reverseVideo) {
                        Text("Reverse")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .tint(EditorTheme.amber)

                    Button {
                        isMuted.toggle()
                    } label: {
                        Label(isMuted ? "Unmute" : "Mute", systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.1), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }

                adjustCard(width: 130) {
                    Text("Speed")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Picker("Speed", selection: $playbackRate) {
                        ForEach(PlaybackRate.allCases) { rate in
                            Text(rate.label).tag(rate)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text("Quality")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Picker("Quality", selection: $exportQuality) {
                        ForEach(ExportQuality.allCases) { quality in
                            Text(quality.title).tag(quality)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                adjustCard(width: 110) {
                    Button {} label: {
                        Label("Compare", systemImage: "eye")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(EditorTheme.cyan.opacity(0.9), in: Capsule())
                            .foregroundStyle(.black)
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in showOriginal = true }
                            .onEnded { _ in showOriginal = false }
                    )

                    Button {
                        adjustments = .default
                    } label: {
                        Label("Reset Adj", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.1), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    Button {
                        confirmReset = true
                    } label: {
                        Label("Reset All", systemImage: "arrow.counterclockwise")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.1), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
        }
    }

    private func adjustCard<Content: View>(width: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(10)
        .frame(width: width, alignment: .topLeading)
        .frame(height: 132, alignment: .top)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var trimPanel: some View {
        let duration = max(pickerManager.duration, 0.01)
        return VStack(spacing: 8) {
            HStack {
                Text("In \(formatTime(trimStart))")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .monospacedDigit()
                Spacer()
                Text(formatTime(max(trimEnd - trimStart, 0)))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(EditorTheme.cyan)
                    .monospacedDigit()
                Spacer()
                Text("Out \(formatTime(trimEnd))")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .monospacedDigit()
                Button {
                    trimStart = 0
                    trimEnd = pickerManager.duration
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(Color.white.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Button {
                    setTrimInAtPlayhead()
                } label: {
                    Text("Set In")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(EditorTheme.cyan.opacity(0.9), in: Capsule())
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)

                Button {
                    setTrimOutAtPlayhead()
                } label: {
                    Text("Set Out")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(EditorTheme.amber.opacity(0.95), in: Capsule())
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)

                Text("at \(formatTime(playbackTime))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Text("In")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(width: 22, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { trimStart },
                        set: { newValue in
                            trimStart = min(max(0, newValue), max(0, trimEnd - 0.2))
                        }
                    ),
                    in: 0...duration
                )
                .tint(EditorTheme.cyan)
            }

            HStack(spacing: 8) {
                Text("Out")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(width: 22, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { trimEnd },
                        set: { newValue in
                            trimEnd = max(min(newValue, duration), min(trimStart + 0.2, duration))
                        }
                    ),
                    in: 0...duration
                )
                .tint(EditorTheme.amber)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - HUD / sheets

    private func openExportReview() {
        creditManager.checkAndResetCredits()
        guard pickerManager.videoURL != nil else {
            alertMessage = "Import a video first."
            return
        }
        if !creditManager.hasUnlimitedPro && creditManager.remainingCredits == 0 {
            showPaywall = true
            return
        }
        showExportReview = true
    }

    private var addTextSheet: some View {
        NavigationStack {
            Form {
                Section("Content") {
                    TextField("Overlay text", text: $draftText, axis: .vertical)
                        .lineLimit(2...4)
                    ColorPicker("Color", selection: $draftTextColor)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(EditorTheme.textPresets.enumerated()), id: \.offset) { _, color in
                                Button {
                                    draftTextColor = color
                                } label: {
                                    Circle()
                                        .fill(color)
                                        .frame(width: 28, height: 28)
                                        .overlay {
                                            Circle()
                                                .strokeBorder(Color.primary.opacity(0.2), lineWidth: 1)
                                        }
                                        .overlay {
                                            if draftTextColor == color {
                                                Image(systemName: "checkmark")
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(color == .white || color == .black ? (color == .white ? .black : .white) : .white)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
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
                    Toggle("Outline", isOn: $draftShowOutline)
                    Toggle("Background", isOn: $draftHasBackground)
                    if draftHasBackground {
                        ColorPicker("Background Color", selection: $draftBackgroundColor)
                    }
                }
                Section {
                    Text(draftText.isEmpty ? "Preview" : draftText)
                        .font(.system(size: min(draftFontSize, 36), weight: draftFontStyle.weight, design: draftFontStyle.design))
                        .foregroundStyle(draftTextColor)
                        .shadow(color: draftShowOutline ? .black.opacity(0.85) : .clear, radius: draftShowOutline ? 1.5 : 0)
                        .padding(.horizontal, draftHasBackground ? 14 : 0)
                        .padding(.vertical, draftHasBackground ? 8 : 0)
                        .background {
                            if draftHasBackground {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(draftBackgroundColor)
                            }
                        }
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

    private func dockAction(_ title: String, systemImage: String, emphasized: Bool = false) -> some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
            Text(title)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(emphasized ? .black : .white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            emphasized ? AnyShapeStyle(EditorTheme.cyan.gradient) : AnyShapeStyle(Color.white.opacity(0.08)),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    private func labeledSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.7))
            Slider(value: value, in: range)
                .tint(EditorTheme.cyan)
                .controlSize(.small)
        }
    }

    private func toolRequiresVideo(_ tool: EditorTool) -> Bool {
        switch tool {
        case .filters:
            return false
        case .text, .stickers, .draw, .adjust, .trim:
            return true
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(Int(seconds.rounded(.down)), 0)
        let m = total / 60
        let s = total % 60
        let ms = Int((seconds - Double(total)) * 10)
        return String(format: "%d:%02d.%d", m, s, ms)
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

    private func performFullReset() {
        selectedFilter = .none
        overlays.removeAll()
        selectedOverlayID = nil
        adjustments = .default
        aspectGuide = .free
        trimStart = 0
        trimEnd = pickerManager.duration
        volume = 1
        isLooping = true
        isMuted = false
        playbackRate = .normal
        mirrorVideo = false
        videoRotation = .deg0
        exportFade = .none
        reverseVideo = false
        exportQuality = .high
        showOriginal = false
        filterIntensity = 1
        musicURL = nil
        musicVolume = 0.8
        clipboardOverlay = nil
        playbackTime = 0
        history.checkpoint(overlays)
    }

    private func setTrimInAtPlayhead() {
        let duration = max(pickerManager.duration, 0.2)
        let out = trimEnd > trimStart ? trimEnd : duration
        trimStart = min(max(0, playbackTime), max(0, out - 0.2))
    }

    private func setTrimOutAtPlayhead() {
        let duration = max(pickerManager.duration, 0.2)
        trimEnd = max(min(playbackTime, duration), min(trimStart + 0.2, duration))
    }

    private func requestClose() {
        if isDirty {
            confirmDiscard = true
        } else {
            onClose?()
        }
    }

    private func markDirty() {
        // Avoid marking dirty during initial project hydrate.
        if initialProjectSnapshot != nil && !didApplyProjectSnapshot { return }
        guard didApplyProjectSnapshot else { return }
        isDirty = true
        scheduleAutosave()
    }

    private func scheduleAutosave() {
        autosaveTask?.cancel()
        autosaveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, isDirty, pickerManager.videoURL != nil else { return }
            persistProject(showAlert: false)
        }
    }

    private func beginSaveFlow() {
        guard pickerManager.videoURL != nil else {
            alertMessage = "Import a video first."
            return
        }
        if projectTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            renameDraft = EditorProjectSnapshot.defaultTitle()
            showRenameOnSave = true
        } else {
            renameDraft = projectTitle
            showRenameOnSave = true
        }
    }

    private func handleMusicImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let temp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("SnapLayerMusic", isDirectory: true)
                try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
                let destination = temp
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(url.pathExtension.isEmpty ? "m4a" : url.pathExtension)
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.copyItem(at: url, to: destination)
                musicURL = destination
            } catch {
                alertMessage = "Couldn't import audio: \(error.localizedDescription)"
            }
        case .failure(let error):
            alertMessage = error.localizedDescription
        }
    }

    private func persistProject(showAlert: Bool) {
        guard let videoURL = pickerManager.videoURL else {
            if showAlert { alertMessage = "Import a video first." }
            return
        }
        let trimmed = projectTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? EditorProjectSnapshot.defaultTitle() : trimmed
        projectTitle = title

        let snapshot = EditorProjectSnapshot(
            id: projectID,
            title: title,
            updatedAt: Date(),
            videoURL: videoURL,
            overlays: overlays,
            filter: selectedFilter,
            filterIntensity: filterIntensity,
            adjustments: adjustments,
            trimStart: trimStart,
            trimEnd: trimEnd > 0 ? trimEnd : pickerManager.duration,
            mirrorVideo: mirrorVideo,
            videoRotation: videoRotation,
            aspectGuide: aspectGuide,
            exportFade: exportFade,
            reverseVideo: reverseVideo,
            playbackRate: playbackRate.rawValue,
            isMuted: isMuted,
            volume: volume,
            exportQuality: exportQuality,
            musicURL: musicURL,
            musicVolume: musicVolume
        )
        do {
            _ = try ProjectStore.save(snapshot)
            isDirty = false
            if showAlert {
                alertMessage = "Project saved."
            }
        } catch {
            if showAlert {
                alertMessage = error.localizedDescription
            }
        }
    }

    private func saveProjectCheckpoint() {
        beginSaveFlow()
    }

    @MainActor
    private func applyInitialProjectIfNeeded() async {
        guard !didApplyProjectSnapshot, let snapshot = initialProjectSnapshot else {
            didApplyProjectSnapshot = true
            return
        }
        projectID = snapshot.id
        projectTitle = snapshot.title
        overlays = snapshot.overlays
        selectedFilter = snapshot.filter
        filterIntensity = snapshot.filterIntensity
        adjustments = snapshot.adjustments
        trimStart = snapshot.trimStart
        trimEnd = snapshot.trimEnd
        preserveTrimOnNextDuration = true
        mirrorVideo = snapshot.mirrorVideo
        videoRotation = snapshot.videoRotation
        aspectGuide = snapshot.aspectGuide
        exportFade = snapshot.exportFade
        reverseVideo = snapshot.reverseVideo
        playbackRate = PlaybackRate(rawValue: snapshot.playbackRate) ?? .normal
        isMuted = snapshot.isMuted
        volume = snapshot.volume
        exportQuality = snapshot.exportQuality
        musicURL = snapshot.musicURL
        musicVolume = snapshot.musicVolume
        await pickerManager.loadVideo(url: snapshot.videoURL)
        history.checkpoint(overlays)
        didApplyProjectSnapshot = true
        isDirty = false
    }

    private func toggleFlipHorizontal() {
        guard let index = selectedOverlayIndex else { return }
        history.checkpoint(overlays)
        overlays[index].flipHorizontal.toggle()
    }

    private func toggleFlipVertical() {
        guard let index = selectedOverlayIndex else { return }
        history.checkpoint(overlays)
        overlays[index].flipVertical.toggle()
    }

    private func toggleLockSelected() {
        guard let index = selectedOverlayIndex else { return }
        history.checkpoint(overlays)
        overlays[index].isLocked.toggle()
    }

    private func toggleOutlineSelected() {
        guard let index = selectedOverlayIndex else { return }
        history.checkpoint(overlays)
        overlays[index].showOutline.toggle()
    }

    private func toggleBackgroundSelected() {
        guard let index = selectedOverlayIndex else { return }
        history.checkpoint(overlays)
        overlays[index].hasBackground.toggle()
    }

    private func rotateSelected90() {
        guard let index = selectedOverlayIndex else { return }
        history.checkpoint(overlays)
        overlays[index].rotation += .degrees(90)
    }

    private func alignSelected(x: CGFloat? = nil, y: CGFloat? = nil) {
        guard let index = selectedOverlayIndex else { return }
        history.checkpoint(overlays)
        if let x { overlays[index].position.x = x }
        if let y { overlays[index].position.y = y }
    }

    private func copySelected() {
        guard let item = selectedOverlay() else { return }
        clipboardOverlay = item.duplicated(offset: false)
    }

    private func pasteClipboard() {
        guard let clipboardOverlay else { return }
        history.checkpoint(overlays)
        let copy = clipboardOverlay.duplicated()
        overlays.append(copy)
        selectedOverlayID = copy.id
    }

    private func captureFrameAsSticker() async {
        guard let url = pickerManager.videoURL else { return }
        guard let image = await FrameCaptureManager.captureFrame(from: url, at: playbackTime) else {
            alertMessage = "Couldn't capture frame."
            return
        }
        history.checkpoint(overlays)
        let item = OverlayItem(type: .sticker(image))
        overlays.append(item)
        selectedOverlayID = item.id
    }

    private func openDrawOnFrame() async {
        guard let url = pickerManager.videoURL else { return }
        guard let image = await FrameCaptureManager.captureFrame(from: url, at: playbackTime) else {
            alertMessage = "Couldn't capture frame for drawing."
            return
        }
        drawingBackground = image
        showDrawingSheet = true
    }

    private func addQuickEmoji(_ emoji: String) {
        history.checkpoint(overlays)
        let item = OverlayItem(type: .text(emoji), fontSize: 48)
        overlays.append(item)
        selectedOverlayID = item.id
    }

    private func applyCaptionTemplate(_ template: CaptionTemplate) {
        history.checkpoint(overlays)
        let item = template.makeOverlay()
        overlays.append(item)
        selectedOverlayID = item.id
    }

    private func addShapeOverlay(_ kind: OverlayShapeKind) {
        history.checkpoint(overlays)
        let item = OverlayItem(
            type: .shape(kind),
            scale: 1.1,
            textColor: EditorTheme.cyan
        )
        overlays.append(item)
        selectedOverlayID = item.id
    }

    private func setSelectedShapeColor(_ color: Color) {
        guard let index = selectedOverlayIndex, case .shape = overlays[index].type else { return }
        history.checkpoint(overlays)
        overlays[index].textColor = color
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

    private func sendSelectedBackward() {
        guard let index = selectedOverlayIndex, index > 0 else { return }
        history.checkpoint(overlays)
        let item = overlays.remove(at: index)
        overlays.insert(item, at: index - 1)
        selectedOverlayID = item.id
    }

    private func deleteSelected() {
        guard let index = selectedOverlayIndex else { return }
        history.checkpoint(overlays)
        overlays.remove(at: index)
        selectedOverlayID = nil
    }

    private func resetSelectedTiming() {
        guard let index = selectedOverlayIndex else { return }
        history.checkpoint(overlays)
        overlays[index].visibleStart = nil
        overlays[index].visibleEnd = nil
    }

    private func beginEditSelectedText() {
        guard let item = selectedOverlay(), case .text(let string) = item.type else { return }
        editingExistingText = true
        draftText = string
        draftTextColor = item.textColor
        draftFontStyle = item.fontStyle
        draftFontSize = item.fontSize
        draftShowOutline = item.showOutline
        draftHasBackground = item.hasBackground
        draftBackgroundColor = item.backgroundColor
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
            overlays[index].showOutline = draftShowOutline
            overlays[index].hasBackground = draftHasBackground
            overlays[index].backgroundColor = draftBackgroundColor
        } else {
            let item = OverlayItem(
                type: .text(text),
                scale: 1.0,
                textColor: draftTextColor,
                fontSize: draftFontSize,
                fontStyle: draftFontStyle,
                showOutline: draftShowOutline,
                hasBackground: draftHasBackground,
                backgroundColor: draftBackgroundColor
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
        openExportReview()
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
