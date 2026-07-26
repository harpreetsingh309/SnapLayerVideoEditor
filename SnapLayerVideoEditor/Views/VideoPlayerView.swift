import AVKit
import SwiftUI

struct VideoPlayerView: View {
    let videoURL: URL?
    var selectedFilter: VideoFilter = .none
    var adjustments: ColorAdjustments = .default
    var trimStart: Double = 0
    var trimEnd: Double = 0
    @Binding var isMuted: Bool
    @Binding var playbackRate: PlaybackRate
    @Binding var isLooping: Bool
    @Binding var volume: Float

    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var duration: Double = 0
    @State private var currentTime: Double = 0
    @State private var isSeeking = false
    @State private var timeObserver: Any?
    @State private var endObserver: NSObjectProtocol?
    @State private var controlsVisible = true

    private var effectiveTrimEnd: Double {
        trimEnd > 0 ? trimEnd : max(duration, 0.01)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)

            if let player {
                VideoPlayerContainer(player: player)
                    .onAppear { applyLook(); applyAudio() }
                    .onChange(of: selectedFilter) { _, _ in applyLook() }
                    .onChange(of: adjustments) { _, _ in applyLook() }
                    .onChange(of: isMuted) { _, _ in applyAudio() }
                    .onChange(of: volume) { _, _ in applyAudio() }
                    .onChange(of: playbackRate) { _, _ in applyRateIfPlaying() }
                    .onChange(of: isLooping) { _, _ in }
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            controlsVisible.toggle()
                        }
                    }

                VStack {
                    Spacer()
                    if controlsVisible {
                        playbackControls
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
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
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.15))
                    .frame(height: 4)
                GeometryReader { geo in
                    let width = geo.size.width
                    let startX = width * CGFloat(trimStart / max(duration, 0.01))
                    let endX = width * CGFloat(effectiveTrimEnd / max(duration, 0.01))
                    Capsule()
                        .fill(EditorTheme.cyan.opacity(0.35))
                        .frame(width: max(endX - startX, 2))
                        .offset(x: startX)
                }
                .frame(height: 4)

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
            }
            .frame(height: 28)

            HStack(spacing: 16) {
                Text(formatTime(currentTime))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 44, alignment: .leading)

                Spacer()

                Button { seek(to: max(currentTime - 5, 0)) } label: {
                    Image(systemName: "gobackward.5")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                }

                Button { togglePlayPause() } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.white)
                        .shadow(color: EditorTheme.cyan.opacity(0.45), radius: 10)
                }

                Button { seek(to: min(currentTime + 5, duration)) } label: {
                    Image(systemName: "goforward.5")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                }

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

                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            LinearGradient(
                colors: [.clear, .black.opacity(0.72)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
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
        player = newPlayer
        isPlaying = false
        currentTime = 0
        controlsVisible = true

        Task {
            let asset = item.asset
            if let loaded = try? await asset.load(.duration) {
                duration = loaded.seconds.isFinite ? loaded.seconds : 0
            }
        }

        timeObserver = newPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.05, preferredTimescale: 600),
            queue: .main
        ) { time in
            guard !isSeeking else { return }
            currentTime = time.seconds
            isPlaying = newPlayer.rate > 0

            if time.seconds >= effectiveTrimEnd - 0.05 {
                if isLooping {
                    seek(to: trimStart)
                    newPlayer.rate = Float(playbackRate.rawValue)
                } else {
                    newPlayer.pause()
                    isPlaying = false
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { _ in
            if isLooping {
                newPlayer.seek(to: CMTime(seconds: trimStart, preferredTimescale: 600))
                newPlayer.rate = Float(playbackRate.rawValue)
                isPlaying = true
            } else {
                isPlaying = false
            }
        }

        applyLook()
        applyAudio()
    }

    private func applyLook() {
        guard let item = player?.currentItem else { return }
        FilterManager.applyLook(filter: selectedFilter, adjustments: adjustments, to: item)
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
            if currentTime < trimStart || currentTime >= effectiveTrimEnd {
                seek(to: trimStart)
            }
            player.rate = Float(playbackRate.rawValue)
            isPlaying = true
        }
    }

    private func seek(to seconds: Double) {
        let clamped = min(max(seconds, 0), max(duration, 0))
        let time = CMTime(seconds: clamped, preferredTimescale: 600)
        player?.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func tearDownPlayer() {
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
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
    }
}
