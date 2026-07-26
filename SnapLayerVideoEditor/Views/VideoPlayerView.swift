import AVKit
import SwiftUI

struct VideoPlayerView: View {
    let videoURL: URL?
    var selectedFilter: VideoFilter = .none
    @Binding var isMuted: Bool
    @Binding var playbackRate: PlaybackRate

    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var duration: Double = 0
    @State private var currentTime: Double = 0
    @State private var isSeeking = false
    @State private var timeObserver: Any?
    @State private var endObserver: NSObjectProtocol?
    @State private var controlsVisible = true

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)

            if let player {
                VideoPlayerContainer(player: player)
                    .onAppear { applyFilter(); applyMuteAndRate() }
                    .onChange(of: selectedFilter) { _, _ in applyFilter() }
                    .onChange(of: isMuted) { _, _ in applyMuteAndRate() }
                    .onChange(of: playbackRate) { _, _ in applyMuteAndRate() }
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

            HStack(spacing: 16) {
                Text(formatTime(currentTime))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 44, alignment: .leading)

                Spacer()

                Button {
                    seek(to: max(currentTime - 5, 0))
                } label: {
                    Image(systemName: "gobackward.5")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                }

                Button {
                    togglePlayPause()
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.white)
                        .shadow(color: EditorTheme.cyan.opacity(0.45), radius: 10)
                }

                Button {
                    seek(to: min(currentTime + 5, duration))
                } label: {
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
                Button {
                    isMuted.toggle()
                } label: {
                    Label(isMuted ? "Muted" : "Sound", systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.white.opacity(0.12), in: Capsule())
                        .foregroundStyle(.white)
                }

                Menu {
                    ForEach(PlaybackRate.allCases) { rate in
                        Button(rate.label) { playbackRate = rate }
                    }
                } label: {
                    Label(playbackRate.label, systemImage: "gauge.with.dots.needle.33percent")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.white.opacity(0.12), in: Capsule())
                        .foregroundStyle(.white)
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
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { _ in
            newPlayer.seek(to: .zero)
            newPlayer.rate = Float(playbackRate.rawValue)
            isPlaying = true
        }

        applyFilter()
        applyMuteAndRate()
    }

    private func applyFilter() {
        guard let item = player?.currentItem else { return }
        FilterManager.applyFilter(selectedFilter, to: item)
    }

    private func applyMuteAndRate() {
        player?.isMuted = isMuted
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
            player.rate = Float(playbackRate.rawValue)
            isPlaying = true
        }
    }

    private func seek(to seconds: Double) {
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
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
