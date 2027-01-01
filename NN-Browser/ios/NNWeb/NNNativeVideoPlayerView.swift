import UIKit
import AVFoundation
import AVKit

/// Hardware-Accelerated Native AVPlayer Under-Glass Video Engine for iOS (v6.9.0).
/// - Renders directly behind a transparent WKWebView (`mediaWebView`) inside `workspaceHost` so
///   100% of N&N's proprietary Liquid Glass UI, gestures, SponsorBlock, chapters, and overlays stay untouched on top.
/// - Connects DIRECTLY from iPhone -> Google Edge CDN (`*.googlevideo.com`) with 0 bytes through `sys.id.vn`!
/// - Supports automatic system Picture-in-Picture when swiping home (iOS 14.2+) + zero-leak lifecycle!
final class NNNativeVideoPlayerView: UIView, AVPictureInPictureControllerDelegate {

    var onEvent: (([String: Any]) -> Void)?

    private var player: AVPlayer?
    private var playerItem: AVPlayerItem?
    private let videoLayer = AVPlayerLayer()
    private let videoContainer = UIView()
    private var pipController: AVPictureInPictureController?
    private(set) var isPipActive: Bool = false

    private var timeObserver: Any?
    private var statusObs: NSKeyValueObservation?
    private var timeControlObs: NSKeyValueObservation?
    private var presentationSizeObs: NSKeyValueObservation?
    private var endObs: NSObjectProtocol?
    private var failObs: NSObjectProtocol?
    private var stallObs: NSObjectProtocol?

    private var startupWatchdog: DispatchWorkItem?
    private var activeVideoId: String = ""
    private var activeSessionToken: Int = 0
    private var desiredRate: Float = 1.0
    private var desiredMuted: Bool = false
    private var desiredVolume: Float = 1.0
    private var pendingSeekSec: Double = 0
    private var pendingAutoPlay: Bool = true
    private var hasEmittedReady: Bool = false
    private var isActiveSession: Bool = false
    private var lastTickEmitAt: TimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    deinit {
        teardownPlayer()
    }

    private func setupView() {
        backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        isUserInteractionEnabled = false
        isHidden = true

        videoContainer.backgroundColor = .black
        videoContainer.clipsToBounds = true
        videoContainer.isUserInteractionEnabled = false
        addSubview(videoContainer)

        videoLayer.videoGravity = .resizeAspect
        videoLayer.backgroundColor = UIColor.black.cgColor
        videoContainer.layer.addSublayer(videoLayer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer.frame = videoContainer.bounds
        CATransaction.commit()
    }

    var isActive: Bool {
        return isActiveSession
    }

    var isVideoActive: Bool {
        return isActiveSession && !isHidden
    }

    var isPlaying: Bool {
        guard let p = player else { return false }
        return p.timeControlStatus == .playing || p.rate > 0.01
    }

    func shouldPreserveLayerForPip() -> Bool {
        if isPipActive { return true }
        return isActiveSession && !isHidden && isPlaying && pipController != nil && AVPictureInPictureController.isPictureInPictureSupported()
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isPipActive = true
        emitState(eventType: "pip_start")
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isPipActive = false
        emitState(eventType: "pip_stop")
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        completionHandler(true)
    }

    static func isAllowedUrl(_ raw: String) -> Bool {
        if raw.isEmpty || raw.contains("\\") { return false }
        if raw.unicodeScalars.contains(where: { $0.value <= 0x20 }) { return false }
        guard let comps = URLComponents(string: raw),
              comps.scheme?.lowercased() == "https",
              comps.user == nil,
              comps.password == nil,
              (comps.port == nil || comps.port == 443),
              let host = comps.host?.lowercased(), !host.isEmpty else {
            return false
        }
        return host == "googlevideo.com" || host.hasSuffix(".googlevideo.com")
            || host == "youtube.com" || host.hasSuffix(".youtube.com")
            || host == "sys.id.vn"
    }

    private var savedMaxHeight: Int = 1080
    private var isBackgrounded: Bool = false

    func detachLayerForBackground() {
        guard isActiveSession, let p = player else { return }
        if shouldPreserveLayerForPip() {
            // Keep AVPlayerLayer & video tracks 100% alive so iOS smoothly auto-starts floating PiP on Home swipe!
            configureAudioSession()
            isBackgrounded = true
            return
        }
        isBackgrounded = true
        configureAudioSession()
        if let itm = playerItem {
            itm.preferredMaximumResolution = CGSize(width: 1, height: 1)
            itm.preferredPeakBitRate = 192_000
            itm.preferredForwardBufferDuration = 120.0
            for tr in itm.tracks where tr.assetTrack?.mediaType == .video {
                tr.isEnabled = false
            }
        }
        videoLayer.player = nil
        if pendingAutoPlay && p.timeControlStatus == .paused {
            p.playImmediately(atRate: desiredRate)
        }
    }

    func reattachLayerForForeground() {
        guard isActiveSession, let p = player else { return }
        isBackgrounded = false
        if let itm = playerItem {
            for tr in itm.tracks where tr.assetTrack?.mediaType == .video {
                tr.isEnabled = true
            }
            itm.preferredPeakBitRate = 0
            applyResolutionCap(to: itm, maxHeight: savedMaxHeight)
            itm.preferredForwardBufferDuration = 15.0
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer.player = p
        CATransaction.commit()
        emitState(eventType: "timeupdate")
    }

    func load(
        videoId: String,
        urlString: String,
        startSec: Double,
        autoPlay: Bool,
        rate: Float,
        maxHeight: Int,
        muted: Bool,
        volume: Float,
        initiallyVisible: Bool = true
    ) {
        guard Self.isAllowedUrl(urlString), let url = URL(string: urlString) else {
            emitError(videoId: videoId, reason: "invalid_url", fallback: true)
            return
        }

        teardownPlayer()
        activeSessionToken += 1
        let token = activeSessionToken
        activeVideoId = videoId
        desiredRate = rate.isFinite && rate > 0 ? max(0.25, min(4.0, rate)) : 1.0
        desiredMuted = muted
        desiredVolume = volume.isFinite ? max(0.0, min(1.0, volume)) : 1.0
        pendingSeekSec = startSec.isFinite ? max(0, startSec) : 0
        pendingAutoPlay = autoPlay
        hasEmittedReady = false
        isActiveSession = true

        configureAudioSession()

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 15.0
        item.audioTimePitchAlgorithm = abs(desiredRate - 1.0) > 0.05 ? .spectral : .timeDomain
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
        savedMaxHeight = maxHeight
        applyResolutionCap(to: item, maxHeight: maxHeight)

        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = true
        p.isMuted = desiredMuted
        p.volume = desiredVolume
        p.actionAtItemEnd = .pause
        if #available(iOS 16.0, *) {
            p.defaultRate = desiredRate
        }

        self.playerItem = item
        self.player = p
        videoLayer.player = p
        if AVPictureInPictureController.isPictureInPictureSupported() {
            let pip = AVPictureInPictureController(playerLayer: videoLayer)
            pip?.delegate = self
            if #available(iOS 14.2, *) {
                pip?.canStartPictureInPictureAutomaticallyFromInline = true
            }
            pipController = pip
        }
        videoContainer.isHidden = !initiallyVisible
        isHidden = !initiallyVisible

        statusObs = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            DispatchQueue.main.async {
                guard let self = self, self.activeSessionToken == token else { return }
                switch observedItem.status {
                case .readyToPlay:
                    self.cancelWatchdog()
                    self.handleReadyToPlay(token: token)
                case .failed:
                    self.cancelWatchdog()
                    let msg = observedItem.error?.localizedDescription ?? "item_failed"
                    self.emitError(videoId: videoId, reason: msg, fallback: true)
                default:
                    break
                }
            }
        }

        timeControlObs = p.observe(\.timeControlStatus, options: [.new]) { [weak self] observedPlayer, _ in
            DispatchQueue.main.async {
                guard let self = self, self.activeSessionToken == token else { return }
                let playing = observedPlayer.timeControlStatus == .playing
                let buffering = observedPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate
                if playing {
                    self.cancelWatchdog()
                }
                self.emitState(eventType: playing ? "playing" : (buffering ? "waiting" : "pause"))
            }
        }

        presentationSizeObs = item.observe(\.presentationSize, options: [.new]) { [weak self] observedItem, _ in
            DispatchQueue.main.async {
                guard let self = self, self.activeSessionToken == token else { return }
                let sz = observedItem.presentationSize
                if sz.width > 0 && sz.height > 0 {
                    self.emit([
                        "type": "resize",
                        "videoId": self.activeVideoId,
                        "videoWidth": Int(sz.width),
                        "videoHeight": Int(sz.height)
                    ])
                }
            }
        }

        endObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.activeSessionToken == token else { return }
            self.emit([
                "type": "ended",
                "videoId": self.activeVideoId,
                "currentTime": self.currentTimeSeconds(),
                "duration": self.durationSeconds()
            ])
        }

        failObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] note in
            guard let self = self, self.activeSessionToken == token else { return }
            let err = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "failed_to_end"
            self.emitError(videoId: videoId, reason: err, fallback: true)
        }

        stallObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.activeSessionToken == token else { return }
            self.emitState(eventType: "waiting")
        }

        let interval = CMTime(seconds: 0.35, preferredTimescale: 600)
        timeObserver = p.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] _ in
            guard let self = self, self.activeSessionToken == token, !self.isBackgrounded else { return }
            let now = Date().timeIntervalSince1970
            if now - self.lastTickEmitAt < 0.25 { return }
            self.lastTickEmitAt = now
            self.emitState(eventType: "timeupdate")
        }

        // Strict 8.0s startup watchdog (4G-safe): if AVPlayer fails to reach readyToPlay, fall back seamlessly!
        let wd = DispatchWorkItem { [weak self] in
            guard let self = self, self.activeSessionToken == token, !self.hasEmittedReady else { return }
            self.emitError(videoId: videoId, reason: "startup_timeout", fallback: true)
        }
        startupWatchdog = wd
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0, execute: wd)

        emitState(eventType: "waiting")
    }

    private func handleReadyToPlay(token: Int) {
        guard activeSessionToken == token, let p = player else { return }
        if !hasEmittedReady {
            hasEmittedReady = true
            let start = pendingSeekSec
            pendingSeekSec = 0
            if start > 1.0 {
                let target = CMTime(seconds: start, preferredTimescale: 600)
                p.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                    DispatchQueue.main.async {
                        guard let self = self, self.activeSessionToken == token else { return }
                        if self.pendingAutoPlay {
                            self.play()
                        }
                        self.emitState(eventType: "loadedmetadata")
                    }
                }
            } else {
                if pendingAutoPlay {
                    play()
                }
                emitState(eventType: "loadedmetadata")
            }
        }
    }

    func play() {
        pendingAutoPlay = true
        guard let p = player else { return }
        configureAudioSession()
        p.isMuted = desiredMuted
        p.volume = desiredVolume
        if #available(iOS 16.0, *) {
            p.defaultRate = desiredRate
        }
        p.playImmediately(atRate: desiredRate)
        emitState(eventType: "playing")
    }

    func pause() {
        pendingAutoPlay = false
        player?.pause()
        emitState(eventType: "pause")
    }

    func seek(to seconds: Double) {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        if !hasEmittedReady {
            pendingSeekSec = safe
            return
        }
        guard let p = player else { return }
        let token = activeSessionToken
        let target = CMTime(seconds: safe, preferredTimescale: 600)
        p.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self, self.activeSessionToken == token else { return }
                self.emitState(eventType: "seeked")
            }
        }
    }

    func setRate(_ rate: Float) {
        desiredRate = max(0.25, min(4.0, rate))
        guard let p = player else { return }
        if #available(iOS 16.0, *) {
            p.defaultRate = desiredRate
        }
        if p.timeControlStatus == .playing || p.rate > 0 {
            p.rate = desiredRate
        }
    }

    func setVolume(_ volume: Float, muted: Bool) {
        desiredVolume = max(0.0, min(1.0, volume))
        desiredMuted = muted
        player?.volume = desiredVolume
        player?.isMuted = desiredMuted
    }

    func setMaxHeight(_ maxHeight: Int) {
        savedMaxHeight = maxHeight
        guard let item = playerItem else { return }
        applyResolutionCap(to: item, maxHeight: maxHeight)
    }

    func setRect(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, cornerRadius: CGFloat, fill: Bool, visible: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if visible && isActiveSession && width > 2 && height > 2 {
            videoContainer.frame = CGRect(x: x, y: y, width: width, height: height)
            videoContainer.layer.cornerRadius = max(0, cornerRadius)
            videoLayer.frame = videoContainer.bounds
            videoLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
            videoContainer.isHidden = false
            isHidden = false
        } else {
            // Keep audio playing cleanly when minimized/hidden without any visual bleed!
            videoContainer.isHidden = true
            isHidden = true
        }
        CATransaction.commit()
    }

    func setVisualVisible(_ visible: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let show = visible && isActiveSession
        videoContainer.isHidden = !show
        isHidden = !show
        CATransaction.commit()
    }

    func stop() {
        activeSessionToken += 1
        activeVideoId = ""
        isActiveSession = false
        teardownPlayer()
        isHidden = true
        videoContainer.isHidden = true
    }

    private func teardownPlayer() {
        cancelWatchdog()
        if let obs = timeObserver, let p = player {
            p.removeTimeObserver(obs)
        }
        timeObserver = nil
        statusObs?.invalidate()
        statusObs = nil
        timeControlObs?.invalidate()
        timeControlObs = nil
        presentationSizeObs?.invalidate()
        presentationSizeObs = nil
        if let o = endObs { NotificationCenter.default.removeObserver(o) }
        endObs = nil
        if let o = failObs { NotificationCenter.default.removeObserver(o) }
        failObs = nil
        if let o = stallObs { NotificationCenter.default.removeObserver(o) }
        stallObs = nil
        pipController?.delegate = nil
        pipController = nil
        isPipActive = false
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        videoLayer.player = nil
        playerItem = nil
        player = nil
    }

    private func cancelWatchdog() {
        startupWatchdog?.cancel()
        startupWatchdog = nil
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback || session.mode != .default || !session.categoryOptions.isEmpty {
            try? session.setCategory(.playback, mode: .default, options: [])
        }
        try? session.setActive(true)
    }

    private func applyResolutionCap(to item: AVPlayerItem, maxHeight: Int) {
        if maxHeight <= 0 {
            item.preferredMaximumResolution = .zero
            item.preferredPeakBitRate = 0
            return
        }
        let w = CGFloat(maxHeight) * 16.0 / 9.0
        item.preferredMaximumResolution = CGSize(width: ceil(w), height: CGFloat(maxHeight))
        switch maxHeight {
        case ...360: item.preferredPeakBitRate = 1_200_000
        case ...480: item.preferredPeakBitRate = 2_200_000
        case ...720: item.preferredPeakBitRate = 4_800_000
        case ...1080: item.preferredPeakBitRate = 9_500_000
        case ...1440: item.preferredPeakBitRate = 18_000_000
        default: item.preferredPeakBitRate = 0
        }
    }

    private func currentTimeSeconds() -> Double {
        guard let t = player?.currentTime(), t.isNumeric && !t.isIndefinite else { return 0 }
        let s = CMTimeGetSeconds(t)
        return s.isFinite ? max(0, s) : 0
    }

    private func durationSeconds() -> Double {
        guard let d = playerItem?.duration, d.isNumeric && !d.isIndefinite else { return 0 }
        let s = CMTimeGetSeconds(d)
        return s.isFinite ? max(0, s) : 0
    }

    private func bufferedEndSeconds() -> Double {
        guard let ranges = playerItem?.loadedTimeRanges, let first = ranges.first?.timeRangeValue else { return 0 }
        let end = CMTimeGetSeconds(CMTimeAdd(first.start, first.duration))
        return end.isFinite ? max(0, end) : 0
    }

    private func emitState(eventType: String) {
        let p = player
        let sz = playerItem?.presentationSize ?? .zero
        emit([
            "type": eventType,
            "videoId": activeVideoId,
            "currentTime": currentTimeSeconds(),
            "duration": durationSeconds(),
            "bufferedEnd": bufferedEndSeconds(),
            "playing": (p?.timeControlStatus == .playing),
            "buffering": (p?.timeControlStatus == .waitingToPlayAtSpecifiedRate),
            "rate": desiredRate,
            "muted": desiredMuted,
            "volume": desiredVolume,
            "videoWidth": Int(sz.width),
            "videoHeight": Int(sz.height)
        ])
    }

    private func emitError(videoId: String, reason: String, fallback: Bool) {
        teardownPlayer()
        isActiveSession = false
        isHidden = true
        emit([
            "type": "error",
            "videoId": videoId,
            "reason": reason,
            "fallback": fallback
        ])
    }

    private func emit(_ payload: [String: Any]) {
        onEvent?(payload)
    }
}
