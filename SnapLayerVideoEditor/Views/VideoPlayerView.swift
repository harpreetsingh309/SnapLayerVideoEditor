import AVKit
import SwiftUI

struct VideoPlayerView: View {
    let videoURL: URL?
    var selectedFilter: VideoFilter = .none
    var adjustments: ColorAdjustments = .default
    var trimStart: Double = 0
    var trimEnd: Double = 0
    var mirrorVideo: Bool = false
    var videoRotation: VideoRotation = .deg0
    var showOriginal: Bool = false
    var onTimeUpdate: ((Double) -> Void)? = nil
    @Binding var isMuted: Bool
    @Binding var playbackRate: PlaybackRate
    @Binding var isLooping: Bool
    @Binding var volume: Float

    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var duration: Double = 0
    @State private var currentTime: Double = 0
    @State private var isSeeking = false
    @State private var isHandlingBoundary = false
    @State private var timeObserver: Any?
    @State private var endObserver: NSObjectProtocol?
    @State private var statusObserver: NSKeyValueObservation?
    @State private var controlsVisible = true

    /// Bottom inset reserved so overlay canvas can leave controls tappable.
    static let controlsReservedHeight: CGFloat = 168

    private var effectiveTrimEnd: Double {
        let candidate = trimEnd > 0.2 ? trimEnd : duration
        // Until duration/trim are known, never treat "end" as reached.
        guard candidate > 0.2 else { return .greatestFiniteMagnitude }
        return candidate
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)

            if let player {
                VideoPlayerContainer(player: player)
                    .scaleEffect(x: mirrorVideo ? -1 : 1, y: 1)
                    .rotationEffect(.degrees(Double(videoRotation.rawValue)))
                    .onAppear { applyLook(); applyAudio() }
                    .onChange(of: selectedFilter) { _, _ in applyLook() }
                    .onChange(of: adjustments) { _, _ in applyLook() }
                    .onChange(of: showOriginal) { _, _ in applyLook() }
                    .onChange(of: isMuted) { _, _ in applyAudio() }
                    .onChange(of: volume) { _, _ in applyAudio() }
                    .onChange(of: playbackRate) { _, _ in applyRateIfPlaying() }

                VStack {
                    Spacer()
                    if controlsVisible {
                        playbackControls
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .zIndex(2)
            } else {
                emptyState
            }
        }
        .onChange(of: videoURL) { _, newURL in
            reloadPlayer(with: newURL)
        }
        .onAppear {
            reloadPlayer(with: videoURL)
        }
        .onDisappear {
            tearDownPlayer()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(EditorTheme.cyan.opacity(0.15))
                    .frame(width: 110, height: 110)
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(EditorTheme.cyan)
            }
            Text("SnapLayer")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Import a clip to start layering text,\nstickers, and cinematic filters.")
                .multilineTextAlignment(.center)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.68))
        }
        .padding()
    }

    private var playbackControls: some View {
        VStack(spacing: 12) {
            Slider(
                value: Binding(
                    get: { currentTime },
                    set: { newValue in
                        currentTime = newValue
                        seek(to: newValue)
                    }
                ),
                in: 0...max(duration, 0.01),
                onEditingChanged: { editing in
                    isSeeking = editing
                    if !editing {
                        seek(to: currentTime)
                    }
                }
            )
            .tint(EditorTheme.cyan)
            .background(alignment: .center) {
                GeometryReader { geo in
                    let width = geo.size.width
                    let total = max(duration, 0.01)
                    let startX = width * CGFloat(trimStart / total)
                    let endX = width * CGFloat(min(effectiveTrimEnd, total) / total)
                    Capsule()
                        .fill(EditorTheme.cyan.opacity(0.28))
                        .frame(width: max(endX - startX, 2), height: 4)
                        .offset(x: startX, y: 16)
                }
                .allowsHitTesting(false)
            }

            HStack(spacing: 16) {
                Text(formatTime(currentTime))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 44, alignment: .leading)

                Spacer()

                Button { seek(to: max(currentTime - 5, trimStart)) } label: {
                    Image(systemName: "gobackward.5")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button { togglePlayPause() } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.white)
                        .shadow(color: EditorTheme.cyan.opacity(0.45), radius: 10)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)

                Button { seek(to: min(currentTime + 5, effectiveTrimEnd)) } label: {
                    Image(systemName: "goforward.5")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Spacer()

                Text(formatTime(duration))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 44, alignment: .trailing)
            }

            HStack(spacing: 10) {
                Button { isMuted.toggle() } label: {
                    chip(isMuted ? "Muted" : "Sound", systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                .buttonStyle(.plain)

                Menu {
                    ForEach(PlaybackRate.allCases) { rate in
                        Button(rate.label) { playbackRate = rate }
                    }
                } label: {
                    chip(playbackRate.label, systemImage: "gauge.with.dots.needle.33percent")
                }

                Button { isLooping.toggle() } label: {
                    chip(isLooping ? "Loop On" : "Loop Off", systemImage: "repeat")
                }
                .buttonStyle(.plain)

                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(minHeight: Self.controlsReservedHeight - 8)
        .background(
            LinearGradient(
                colors: [.clear, .black.opacity(0.78)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .contentShape(Rectangle())
    }

    private func chip(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.white.opacity(0.12), in: Capsule())
            .foregroundStyle(.white)
    }

    private func reloadPlayer(with url: URL?) {
        tearDownPlayer()
        guard let url else { return }

        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.actionAtItemEnd = .pause
        player = newPlayer
        isPlaying = false
        currentTime = 0
        duration = 0
        isHandlingBoundary = false
        controlsVisible = true

        statusObserver = item.observe(\.status, options: [.new]) { observed, _ in
            DispatchQueue.main.async {
                guard observed.status == .readyToPlay else { return }
                Task { @MainActor in
                    await finishSetupAndPlay(player: newPlayer, item: item)
                }
            }
        }

        timeObserver = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak newPlayer] time in
            guard let newPlayer, !isSeeking, !isHandlingBoundary else { return }
            currentTime = time.seconds
            onTimeUpdate?(time.seconds)
            isPlaying = newPlayer.rate > 0

            // Only enforce trim once we know a real end time and playback is active.
            guard duration > 0.2, newPlayer.rate > 0 else { return }
            guard time.seconds >= effectiveTrimEnd - 0.08 else { return }

            handleReachedTrimEnd(player: newPlayer)
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak newPlayer] _ in
            guard let newPlayer else { return }
            handleReachedTrimEnd(player: newPlayer)
        }

        applyLook()
        applyAudio()

        // Fallback if KVO is delayed
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            if player === newPlayer, item.status == .readyToPlay, newPlayer.rate == 0, !isPlaying {
                await finishSetupAndPlay(player: newPlayer, item: item)
            }
        }
    }

    @MainActor
    private func finishSetupAndPlay(player: AVPlayer, item: AVPlayerItem) async {
        if let loaded = try? await item.asset.load(.duration), loaded.seconds.isFinite {
            duration = max(loaded.seconds, 0)
        }
        applyLook()
        applyAudio()

        let start = max(0, trimStart)
        await seekAsync(player: player, to: start)
        player.play()
        player.rate = Float(playbackRate.rawValue)
        isPlaying = player.rate > 0
    }

    private func handleReachedTrimEnd(player: AVPlayer) {
        guard !isHandlingBoundary else { return }
        isHandlingBoundary = true

        if isLooping {
            let start = max(0, trimStart)
            player.pause()
            player.seek(
                to: CMTime(seconds: start, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            ) { [weak player] finished in
                DispatchQueue.main.async {
                    defer { isHandlingBoundary = false }
                    guard finished, let player else { return }
                    currentTime = start
                    onTimeUpdate?(start)
                    player.play()
                    player.rate = Float(playbackRate.rawValue)
                    isPlaying = true
                }
            }
        } else {
            player.pause()
            isPlaying = false
            isHandlingBoundary = false
        }
    }

    private func applyLook() {
        guard let item = player?.currentItem else { return }
        if showOriginal {
            FilterManager.applyLook(filter: .none, adjustments: .default, to: item)
        } else {
            FilterManager.applyLook(filter: selectedFilter, adjustments: adjustments, to: item)
        }
    }

    private func applyAudio() {
        player?.isMuted = isMuted
        player?.volume = volume
    }

    private func applyRateIfPlaying() {
        if let player, player.rate > 0 {
            player.rate = Float(playbackRate.rawValue)
        }
    }

    private func togglePlayPause() {
        guard let player else { return }
        if player.rate > 0 {
            player.pause()
            isPlaying = false
        } else {
            if duration > 0.2, currentTime < trimStart || currentTime >= effectiveTrimEnd - 0.05 {
                seek(to: trimStart)
            }
            player.play()
            player.rate = Float(playbackRate.rawValue)
            isPlaying = true
        }
    }

    private func seek(to seconds: Double) {
        guard let player else { return }
        let upper = duration > 0 ? duration : seconds
        let clamped = min(max(seconds, 0), max(upper, 0))
        let time = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = clamped
        onTimeUpdate?(clamped)
    }

    private func seekAsync(player: AVPlayer, to seconds: Double) async {
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                continuation.resume()
            }
        }
        currentTime = max(0, seconds)
        onTimeUpdate?(max(0, seconds))
    }

    private func tearDownPlayer() {
        statusObserver?.invalidate()
        statusObserver = nil
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        player?.pause()
        player = nil
        isPlaying = false
        isHandlingBoundary = false
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct VideoPlayerContainer: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = false
        controller.videoGravity = .resizeAspect
        controller.view.backgroundColor = .black
        // Prevent the player view from stealing taps meant for SwiftUI controls above it.
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
    }
}
