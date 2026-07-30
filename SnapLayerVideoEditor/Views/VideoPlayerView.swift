import AVKit
import SwiftUI

struct VideoPlayerView: View {
    let videoURL: URL?
    var selectedFilter: VideoFilter = .none
    var adjustments: ColorAdjustments = .default
    var filterIntensity: Double = 1
    var trimStart: Double = 0
    var trimEnd: Double = 0
    var mirrorVideo: Bool = false
    var videoRotation: VideoRotation = .deg0
    var aspectGuide: AspectGuide = .free
    var exportFade: ExportFade = .none
    var reverseVideo: Bool = false
    var showOriginal: Bool = false
    var musicURL: URL? = nil
    var musicVolume: Float = 0.8
    var onTimeUpdate: ((Double) -> Void)? = nil
    @Binding var isMuted: Bool
    @Binding var playbackRate: PlaybackRate
    @Binding var isLooping: Bool
    @Binding var volume: Float

    @State private var player: AVPlayer?
    @State private var musicPlayer: AVPlayer?
    @State private var isPlaying = false
    @State private var duration: Double = 0
    @State private var currentTime: Double = 0
    @State private var isSeeking = false
    @State private var isHandlingBoundary = false
    @State private var timeObserver: Any?
    @State private var endObserver: NSObjectProtocol?
    @State private var musicEndObserver: NSObjectProtocol?
    @State private var statusObserver: NSKeyValueObservation?
    @State private var controlsVisible = true
    @State private var loadGeneration = UUID()
    @State private var reverseSourceEnd: Double = 0
    @State private var reverseCacheKey: ReverseCacheKey?
    @State private var reverseCachedItem: AVPlayerItem?
    @State private var reverseCachedSourceEnd: Double = 0

    /// Bottom inset reserved so overlay canvas can leave controls tappable.
    static let controlsReservedHeight: CGFloat = 168

    private var effectiveTrimEnd: Double {
        let candidate = trimEnd > 0.2 ? trimEnd : duration
        // Until duration/trim are known, never treat "end" as reached.
        guard candidate > 0.2 else { return .greatestFiniteMagnitude }
        return candidate
    }

    private var timelineStart: Double {
        reverseVideo ? 0 : trimStart
    }

    private var timelineEnd: Double {
        if reverseVideo {
            guard duration > 0.2 else { return .greatestFiniteMagnitude }
            return duration
        }
        return effectiveTrimEnd
    }

    private var fadeOverlayOpacity: Double {
        let fade = exportFade.duration
        guard fade > 0 else { return 0 }

        if reverseVideo {
            let dur = max(duration, 0.01)
            let safeFade = min(fade, max(dur / 2 - 0.05, 0.05))
            let t = currentTime
            if t < safeFade {
                return max(0, 1 - (t / safeFade))
            }
            if t > dur - safeFade {
                return min(1, max(0, (t - (dur - safeFade)) / safeFade))
            }
            return 0
        }

        let start = trimStart
        let end = effectiveTrimEnd
        guard end.isFinite else { return 0 }
        let window = max(end - start, 0.01)
        let safeFade = min(fade, max(window / 2 - 0.05, 0.05))
        let t = currentTime
        if t < start + safeFade {
            return max(0, 1 - max(0, (t - start) / safeFade))
        }
        if t > end - safeFade {
            return min(1, max(0, (t - (end - safeFade)) / safeFade))
        }
        return 0
    }

    var body: some View {
        ZStack {
            Color.black

            if let player {
                GeometryReader { geo in
                    let video = VideoPlayerContainer(player: player)
                        .scaleEffect(x: mirrorVideo ? -1 : 1, y: 1)
                        .rotationEffect(.degrees(Double(videoRotation.rawValue)))
                        .frame(width: geo.size.width, height: geo.size.height)

                    ZStack {
                        if let ratio = aspectGuide.ratio {
                            let frame = fittedRect(ratio: ratio, in: geo.size)
                            video
                                .mask(
                                    Rectangle()
                                        .frame(width: frame.width, height: frame.height)
                                        .position(x: frame.midX, y: frame.midY)
                                )
                        } else {
                            video
                        }

                        Color.black
                            .opacity(fadeOverlayOpacity)
                            .allowsHitTesting(false)

                        VStack {
                            Spacer()
                            if controlsVisible {
                                playbackControls
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                        .zIndex(2)
                    }
                }
                .onAppear { applyLook(); applyAudio(); syncMusicPlayer() }
                .onChange(of: selectedFilter) { _, _ in applyLook() }
                .onChange(of: adjustments) { _, _ in applyLook() }
                .onChange(of: filterIntensity) { _, _ in applyLook() }
                .onChange(of: showOriginal) { _, _ in applyLook() }
                .onChange(of: isMuted) { _, _ in applyAudio() }
                .onChange(of: volume) { _, _ in applyAudio() }
                .onChange(of: musicVolume) { _, _ in applyMusicAudio() }
                .onChange(of: playbackRate) { _, _ in applyRateIfPlaying() }
            } else {
                emptyState
            }
        }
        .onChange(of: videoURL) { _, newURL in
            reverseCacheKey = nil
            reverseCachedItem = nil
            reverseCachedSourceEnd = 0
            reloadPlayer(with: newURL)
        }
        .onChange(of: musicURL) { _, _ in
            syncMusicPlayer()
        }
        .onChange(of: reverseVideo) { _, _ in
            reloadPlayer(with: videoURL)
            syncMusicPlayer()
        }
        .onChange(of: trimStart) { oldValue, newValue in
            guard abs(oldValue - newValue) > 0.05 else { return }
            if reverseVideo {
                reloadPlayer(with: videoURL)
            } else if let player, !isSeeking {
                seek(to: max(newValue, currentTime < newValue ? newValue : currentTime))
            }
        }
        .onChange(of: trimEnd) { oldValue, newValue in
            guard abs(oldValue - newValue) > 0.05 else { return }
            if reverseVideo {
                reloadPlayer(with: videoURL)
            }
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
                    let startX: CGFloat
                    let endX: CGFloat
                    if reverseVideo {
                        startX = 0
                        endX = width
                    } else {
                        startX = width * CGFloat(trimStart / total)
                        endX = width * CGFloat(min(effectiveTrimEnd, total) / total)
                    }
                    Capsule()
                        .fill(EditorTheme.cyan.opacity(0.28))
                        .frame(width: max(endX - startX, 2), height: 4)
                        .offset(x: startX, y: 16)
                }
                .allowsHitTesting(false)
            }

            HStack(spacing: 16) {
                Text(formatTime(displayTime))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 44, alignment: .leading)

                Spacer()

                Button { seek(to: max(currentTime - 5, timelineStart)) } label: {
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

                Button { seek(to: min(currentTime + 5, timelineEnd.isFinite ? timelineEnd : currentTime + 5)) } label: {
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

    private var displayTime: Double {
        if reverseVideo {
            return max(0, reverseSourceEnd - currentTime)
        }
        return currentTime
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

        let generation = UUID()
        loadGeneration = generation

        Task { @MainActor in
            let item: AVPlayerItem
            if reverseVideo {
                let key = ReverseCacheKey(
                    url: url,
                    trimStart: trimStart,
                    trimEnd: trimEnd
                )
                if let cached = reverseCachedItem,
                   reverseCacheKey == key,
                   cached.status != .failed {
                    reverseSourceEnd = reverseCachedSourceEnd
                    // Fresh player item from the same composition asset.
                    item = AVPlayerItem(asset: cached.asset)
                } else {
                    guard let reversed = await buildReversedPlayerItem(url: url) else { return }
                    guard loadGeneration == generation else { return }
                    reverseCacheKey = key
                    reverseCachedItem = reversed
                    reverseCachedSourceEnd = reverseSourceEnd
                    item = reversed
                }
            } else {
                reverseSourceEnd = 0
                item = AVPlayerItem(url: url)
            }
            guard loadGeneration == generation else { return }
            attachPlayer(item: item)
        }
    }

    private func attachPlayer(item: AVPlayerItem) {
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
            reportTime(time.seconds)
            isPlaying = newPlayer.rate > 0

            // Only enforce trim once we know a real end time and playback is active.
            guard duration > 0.2, newPlayer.rate > 0 else { return }
            let end = timelineEnd
            guard end.isFinite, time.seconds >= end - 0.08 else { return }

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
        syncMusicPlayer()

        // Fallback if KVO is delayed
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            if player === newPlayer, item.status == .readyToPlay, newPlayer.rate == 0, !isPlaying {
                await finishSetupAndPlay(player: newPlayer, item: item)
            }
        }
    }

    private func buildReversedPlayerItem(url: URL) async -> AVPlayerItem? {
        let asset = AVURLAsset(url: url)
        guard let videoTrack = try? await asset.loadTracks(withMediaType: .video).first else {
            return nil
        }

        let fullDuration = (try? await asset.load(.duration).seconds) ?? 0
        let end = min(trimEnd > 0.2 ? trimEnd : fullDuration, fullDuration)
        let start = max(0, min(trimStart, end - 0.2))
        guard end - start >= 0.2 else { return nil }

        reverseSourceEnd = end

        let composition = AVMutableComposition()
        guard let compositionVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { return nil }

        let range = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            duration: CMTime(seconds: end - start, preferredTimescale: 600)
        )

        do {
            try ExportManager.insertReversed(track: videoTrack, into: compositionVideoTrack, timeRange: range)
            if let preferred = try? await videoTrack.load(.preferredTransform) {
                compositionVideoTrack.preferredTransform = preferred
            }
            if let audioTrack = try? await asset.loadTracks(withMediaType: .audio).first,
               let compositionAudioTrack = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
               ) {
                try? ExportManager.insertReversed(track: audioTrack, into: compositionAudioTrack, timeRange: range)
            }
        } catch {
            return nil
        }

        return AVPlayerItem(asset: composition)
    }

    @MainActor
    private func finishSetupAndPlay(player: AVPlayer, item: AVPlayerItem) async {
        if let loaded = try? await item.asset.load(.duration), loaded.seconds.isFinite {
            duration = max(loaded.seconds, 0)
        }
        applyLook()
        applyAudio()

        let start = timelineStart
        await seekAsync(player: player, to: start)
        player.play()
        player.rate = Float(playbackRate.rawValue)
        isPlaying = player.rate > 0
        syncMusicPlayback(play: isPlaying)
    }

    private func handleReachedTrimEnd(player: AVPlayer) {
        guard !isHandlingBoundary else { return }
        isHandlingBoundary = true

        if isLooping {
            let start = timelineStart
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
                    reportTime(start)
                    player.play()
                    player.rate = Float(playbackRate.rawValue)
                    isPlaying = true
                    syncMusicPlayback(play: true)
                }
            }
        } else {
            player.pause()
            musicPlayer?.pause()
            isPlaying = false
            isHandlingBoundary = false
        }
    }

    private func reportTime(_ playerTime: Double) {
        if reverseVideo {
            onTimeUpdate?(max(0, reverseSourceEnd - playerTime))
        } else {
            onTimeUpdate?(playerTime)
        }
    }

    private func applyLook() {
        guard let item = player?.currentItem else { return }
        if showOriginal {
            FilterManager.applyLook(filter: .none, adjustments: .default, intensity: 1, to: item)
        } else {
            FilterManager.applyLook(
                filter: selectedFilter,
                adjustments: adjustments,
                intensity: filterIntensity,
                to: item
            )
        }
    }

    private func applyAudio() {
        player?.isMuted = isMuted
        player?.volume = volume
        applyMusicAudio()
    }

    private func applyMusicAudio() {
        musicPlayer?.volume = max(0, min(musicVolume, 1))
        musicPlayer?.isMuted = musicURL == nil
    }

    private func musicOffset(forPlayerTime playerTime: Double) -> Double {
        if reverseVideo {
            // Same clock as reverse composition: 0…duration.
            return max(0, playerTime)
        }
        return max(0, playerTime - trimStart)
    }

    private func syncMusicPlayer() {
        if let musicEndObserver {
            NotificationCenter.default.removeObserver(musicEndObserver)
            self.musicEndObserver = nil
        }
        musicPlayer?.pause()
        musicPlayer = nil
        guard let musicURL else { return }

        let item = AVPlayerItem(url: musicURL)
        let bed = AVPlayer(playerItem: item)
        bed.volume = max(0, min(musicVolume, 1))
        bed.actionAtItemEnd = .none
        musicPlayer = bed

        musicEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak bed] _ in
            guard let bed else { return }
            // Loop bed while video is still playing (matches export looped music).
            guard isPlaying || (player?.rate ?? 0) > 0 else { return }
            bed.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { finished in
                DispatchQueue.main.async {
                    guard finished, isPlaying || (player?.rate ?? 0) > 0 else { return }
                    bed.play()
                    bed.rate = 1.0
                }
            }
        }

        seekMusic(to: musicOffset(forPlayerTime: currentTime), play: isPlaying)
    }

    private func seekMusic(to offset: Double, play: Bool) {
        guard let musicPlayer else { return }
        var seconds = max(0, offset)
        if let musicDuration = musicPlayer.currentItem?.duration.seconds,
           musicDuration.isFinite,
           musicDuration > 0.05 {
            seconds = seconds.truncatingRemainder(dividingBy: musicDuration)
        }
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        musicPlayer.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak musicPlayer] _ in
            DispatchQueue.main.async {
                guard let musicPlayer else { return }
                if play {
                    musicPlayer.play()
                    // Music always at 1× — export scales video/audio then lays bed at 1×.
                    musicPlayer.rate = 1.0
                } else {
                    musicPlayer.pause()
                }
            }
        }
    }

    private func syncMusicPlayback(play: Bool) {
        guard musicPlayer != nil else {
            musicPlayer?.pause()
            return
        }
        seekMusic(to: musicOffset(forPlayerTime: currentTime), play: play)
    }

    private func applyRateIfPlaying() {
        if let player, player.rate > 0 {
            player.rate = Float(playbackRate.rawValue)
            // Music stays at 1.0 regardless of video playback rate.
            if let musicPlayer, musicPlayer.rate > 0 {
                musicPlayer.rate = 1.0
            }
        }
    }

    private func togglePlayPause() {
        guard let player else { return }
        if player.rate > 0 {
            player.pause()
            musicPlayer?.pause()
            isPlaying = false
        } else {
            let end = timelineEnd
            if duration > 0.2, currentTime < timelineStart || (end.isFinite && currentTime >= end - 0.05) {
                seek(to: timelineStart)
            }
            player.play()
            player.rate = Float(playbackRate.rawValue)
            isPlaying = true
            syncMusicPlayback(play: true)
        }
    }

    private func seek(to seconds: Double) {
        guard let player else { return }
        let upper = duration > 0 ? duration : seconds
        let clamped = min(max(seconds, 0), max(upper, 0))
        let time = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = clamped
        reportTime(clamped)
        syncMusicPlayback(play: isPlaying)
    }

    private func seekAsync(player: AVPlayer, to seconds: Double) async {
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                continuation.resume()
            }
        }
        currentTime = max(0, seconds)
        reportTime(max(0, seconds))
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
        if let musicEndObserver {
            NotificationCenter.default.removeObserver(musicEndObserver)
        }
        musicEndObserver = nil
        player?.pause()
        player = nil
        musicPlayer?.pause()
        musicPlayer = nil
        isPlaying = false
        isHandlingBoundary = false
    }

    private func fittedRect(ratio: CGFloat, in size: CGSize) -> CGRect {
        let canvasRatio = size.width / max(size.height, 1)
        if canvasRatio > ratio {
            let height = size.height
            let width = height * ratio
            return CGRect(x: (size.width - width) / 2, y: 0, width: width, height: height)
        } else {
            let width = size.width
            let height = width / ratio
            return CGRect(x: 0, y: (size.height - height) / 2, width: width, height: height)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct ReverseCacheKey: Equatable {
    let path: String
    let trimStart: Double
    let trimEnd: Double

    init(url: URL, trimStart: Double, trimEnd: Double) {
        self.path = url.standardizedFileURL.path
        // Quantize so tiny scrub jitter doesn't bust the cache.
        self.trimStart = (trimStart * 20).rounded() / 20
        self.trimEnd = (trimEnd * 20).rounded() / 20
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
