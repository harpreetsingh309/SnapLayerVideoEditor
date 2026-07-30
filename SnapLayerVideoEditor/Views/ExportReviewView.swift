import SwiftUI

struct ExportReviewView: View {
    let videoURL: URL
    let overlays: [OverlayItem]
    let filter: VideoFilter
    let adjustments: ColorAdjustments
    var filterIntensity: Double = 1
    let trimStart: Double
    let trimEnd: Double
    let mirrorVideo: Bool
    let videoRotation: VideoRotation
    let aspectGuide: AspectGuide
    let fade: ExportFade
    let reverseVideo: Bool
    let playbackRate: PlaybackRate
    let isMuted: Bool
    let volume: Float
    var musicURL: URL? = nil
    var musicVolume: Float = 0.8
    let canvasSize: CGSize
    @Bindable var creditManager: CreditManager
    @Binding var exportQuality: ExportQuality

    var onFinished: (URL) -> Void
    var onNeedPaywall: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isExporting = false
    @State private var progress: Double = 0
    @State private var exportPhase: ExportSessionController.Phase = .idle
    @State private var errorMessage: String?
    @State private var exportedURL: URL?
    @State private var exportController = ExportSessionController()

    private var trimLength: Double {
        max(trimEnd - trimStart, 0)
    }

    private var exportStageLabel: String {
        switch exportPhase {
        case .idle:
            return "Preparing…"
        case .processingLook:
            return "Processing look…"
        case .burningOverlays:
            return "Burning overlays…"
        case .saving:
            return "Saving to Photos…"
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                EditorTheme.canvasBackground

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        headerCard
                        summaryCard
                        qualityCard
                        creditsCard

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(EditorTheme.coral)
                        }

                        if let exportedURL {
                            successCard(url: exportedURL)
                        } else {
                            exportButton
                        }
                    }
                    .padding(20)
                    .padding(.bottom, 28)
                }

                if isExporting {
                    Color.black.opacity(0.55).ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView(value: progress)
                            .tint(EditorTheme.cyan)
                            .frame(width: 220)
                        Text(exportStageLabel)
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text("\(Int(progress * 100))%")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white.opacity(0.75))

                        Button {
                            exportController.cancel()
                        } label: {
                            Text("Cancel")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                    .padding(24)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back") { dismiss() }
                        .disabled(isExporting)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ready to export")
                .font(.title2.bold())
                .foregroundStyle(.white)
            Text("Review your edit, pick quality, then save a polished MP4 to Photos.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(EditorTheme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit summary")
                .font(.headline)
                .foregroundStyle(.white)

            summaryRow("Filter", filter.displayName)
            summaryRow("Overlays", "\(overlays.count)")
            summaryRow("Trim", String(format: "%.1fs", trimLength))
            summaryRow("Speed", playbackRate.label)
            summaryRow("Audio", isMuted ? "Muted" : String(format: "%.0f%%", volume * 100))
            summaryRow(
                "Music",
                musicURL == nil ? "None" : String(format: "%.0f%%", musicVolume * 100)
            )
            summaryRow("Aspect", aspectGuide.title)
            summaryRow("Rotate", videoRotation.label)
            summaryRow("Fade", fade.title)
            summaryRow("Reverse", reverseVideo ? "On" : "Off")
            summaryRow("Mirror", mirrorVideo ? "On" : "Off")
            summaryRow(
                "Adjust",
                adjustments.isIdentity ? "Default" : "Custom"
            )
        }
        .padding(18)
        .background(EditorTheme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var qualityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Quality")
                .font(.headline)
                .foregroundStyle(.white)

            HStack(spacing: 10) {
                ForEach(ExportQuality.allCases) { quality in
                    Button {
                        exportQuality = quality
                    } label: {
                        Text(quality.title)
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .foregroundStyle(exportQuality == quality ? .black : .white)
                            .background(
                                exportQuality == quality
                                    ? AnyShapeStyle(EditorTheme.cyan.gradient)
                                    : AnyShapeStyle(Color.white.opacity(0.08)),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .background(EditorTheme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var creditsCard: some View {
        HStack {
            Image(systemName: "bolt.fill")
                .foregroundStyle(EditorTheme.amber)
            Text(creditManager.creditsLabel)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            Spacer()
        }
        .padding(18)
        .background(EditorTheme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var exportButton: some View {
        Button {
            Task { await runExport() }
        } label: {
            Label("Export to Photos", systemImage: "square.and.arrow.down.fill")
                .font(.headline.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .foregroundStyle(.black)
                .background(EditorTheme.cyan.gradient, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isExporting)
    }

    private func successCard(url: URL) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(EditorTheme.cyan)
            Text("Saved to Photos")
                .font(.title3.bold())
                .foregroundStyle(.white)
            Text(creditManager.creditsLabel)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))

            ShareLink(item: url) {
                Label("Share video", systemImage: "square.and.arrow.up")
                    .font(.headline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(.black)
                    .background(EditorTheme.amber.gradient, in: Capsule())
            }

            Button("Done") {
                onFinished(url)
                dismiss()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white.opacity(0.85))
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background(EditorTheme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func summaryRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.white.opacity(0.65))
            Spacer()
            Text(value)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
        }
        .font(.subheadline)
    }

    @MainActor
    private func runExport() async {
        creditManager.checkAndResetCredits()
        if !creditManager.hasUnlimitedPro && creditManager.remainingCredits == 0 {
            onNeedPaywall()
            return
        }

        isExporting = true
        progress = 0
        exportPhase = .idle
        errorMessage = nil
        exportController.reset()
        defer { isExporting = false }

        do {
            let url = try await ExportManager.exportVideo(
                assetURL: videoURL,
                overlays: overlays,
                filter: filter,
                adjustments: adjustments,
                filterIntensity: filterIntensity,
                trimStart: trimStart,
                trimEnd: trimEnd > 0 ? trimEnd : nil,
                mirrorVideo: mirrorVideo,
                videoRotation: videoRotation,
                aspectGuide: aspectGuide,
                fade: fade,
                reverseVideo: reverseVideo,
                playbackRate: playbackRate.rawValue,
                isMuted: isMuted,
                volume: volume,
                musicURL: musicURL,
                musicVolume: musicVolume,
                quality: exportQuality,
                creditManager: creditManager,
                canvasSize: canvasSize,
                exportController: exportController,
                progress: { value in
                    Task { @MainActor in
                        progress = value
                        exportPhase = exportController.phase
                    }
                }
            )
            exportPhase = .idle
            exportedURL = url
        } catch ExportError.noCreditsRemaining {
            onNeedPaywall()
        } catch ExportError.exportCancelled {
            errorMessage = ExportError.exportCancelled.localizedDescription
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
