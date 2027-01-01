import UIKit
import AVFoundation
import AVKit
import MediaPlayer

/// 100% Cốc Cốc-Style Native Gesture Video Player for iOS.
/// - Left vertical swipe: Adjusts screen brightness (UIScreen.main.brightness)
/// - Right vertical swipe: Adjusts system volume (MPVolumeView slider)
/// - Horizontal swipe (especially bottom/anywhere horizontal): Smooth video scrub/seek
/// - Double-tap Left / Right / Center: -10s / +10s / Play-Pause
/// - Supports HLS (.m3u8), MP4, Custom Referer/Origin headers, PiP, Speed (0.5x–2x), Aspect Fill/Fit, Lock.
final class CocCocVideoPlayerController: UIViewController {
    private let videoURL: URL
    private let referer: String
    private let videoTitle: String

    private var player: AVPlayer!
    private var playerLayer: AVPlayerLayer!
    private var pipController: AVPictureInPictureController?
    private var timeObserver: Any?

    // Hidden system volume slider (MUST stay inside visible window bounds with >=0.01 alpha so UIKit updates system volume!)
    private let hiddenVolumeView = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    private var volumeSlider: UISlider?

    // Gesture state
    private enum GestureMode { case none, brightness, volume, seek }
    private var gestureMode: GestureMode = .none
    private var panStartBrightness: CGFloat = 0.5
    private var panStartVolume: Float = 0.5
    private var panStartTimeSec: Double = 0
    private var pendingSeekSec: Double = 0

    // Controls Overlay
    private let controlsOverlay = UIView()
    private let topBar = UIView()
    private let bottomBar = UIView()
    private let titleLabel = UILabel()
    private let closeBtn = UIButton(type: .system)
    private let pipBtn = UIButton(type: .system)
    private let speedBtn = UIButton(type: .system)
    private let aspectBtn = UIButton(type: .system)
    private let lockBtn = UIButton(type: .system)
    private let playPauseBtn = UIButton(type: .system)
    private let curTimeLabel = UILabel()
    private let durTimeLabel = UILabel()
    private let seekSlider = UISlider()
    private let spinner = UIActivityIndicatorView(style: .large)

    // Floating Cốc Cốc Gesture HUD
    private let hudBox = UIView()
    private let hudIconView = UIImageView()
    private let hudTextLabel = UILabel()
    private let hudProgressBg = UIView()
    private let hudProgressFill = UIView()
    private var hudProgressWidthConstraint: NSLayoutConstraint?

    // Double-tap ripple HUDs
    private let leftSeekHud = UILabel()
    private let rightSeekHud = UILabel()

    private var controlsVisible = true
    private var isLocked = false
    private var isScrubbingSlider = false
    private var hideControlsWork: DispatchWorkItem?
    private var hideHudWork: DispatchWorkItem?
    private let playbackRates: [Float] = [1.0, 1.25, 1.5, 2.0, 0.75]
    private var rateIndex = 0
    private var isAspectFill = false
    private var forcePortrait = false
    private var isRepeatEnabled = false
    private let sleepMinutesOptions = [0, 15, 30, 60]
    private var sleepIndex = 0
    private var sleepWork: DispatchWorkItem?
    private var didRestoreSavedProgress = false
    private let rotateBtn = UIButton(type: .system)
    private let repeatBtn = UIButton(type: .system)
    private let sleepBtn = UIButton(type: .system)

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        forcePortrait ? .portrait : .landscape
    }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation {
        forcePortrait ? .portrait : .landscapeRight
    }

    init(url: URL, referer: String, title: String) {
        self.videoURL = url
        self.referer = referer
        self.videoTitle = title.isEmpty ? "Trình phát N&N" : title
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalPresentationCapturesStatusBarAppearance = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        setupHiddenVolumeControl()
        setupPlayer()
        setupControlsUI()
        setupGestureHUDs()
        setupGestures()
        scheduleAutoHideControls()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let mask: UIInterfaceOrientationMask = forcePortrait ? .portrait : .landscape
        AppDelegate.orientationMask = mask
        if #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        AppDelegate.applyOrientation(mask, preferred: forcePortrait ? .portrait : .landscapeRight)
        setNeedsStatusBarAppearanceUpdate()
        if #available(iOS 11.0, *) { setNeedsUpdateOfHomeIndicatorAutoHidden() }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        playerLayer?.frame = view.bounds
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed {
            cleanupPlayer()
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
            AppDelegate.applyOrientation(.portrait, preferred: .portrait)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                AppDelegate.orientationMask = .allButUpsideDown
                if #available(iOS 16.0, *) {
                    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.windows.forEach {
                        $0.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                    }
                }
            }
        }
    }

    deinit {
        cleanupPlayer()
    }

    private func cleanupPlayer() {
        savePlaybackProgress()
        hideControlsWork?.cancel()
        hideHudWork?.cancel()
        sleepWork?.cancel()
        NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: nil)
        if let obs = timeObserver {
            player?.removeTimeObserver(obs)
            timeObserver = nil
        }
        player?.pause()
    }

    private func progressKey() -> String {
        return String(videoURL.absoluteString.prefix(240))
    }

    private func savePlaybackProgress() {
        guard let p = player else { return }
        let cur = CMTimeGetSeconds(p.currentTime())
        let dur = CMTimeGetSeconds(p.currentItem?.duration ?? .zero)
        guard cur.isFinite && dur.isFinite && dur > 15 && cur >= 5 else { return }
        var map = (UserDefaults.standard.dictionary(forKey: "nn_ios_cc_vprog_v1") as? [String: Double]) ?? [:]
        if cur / dur > 0.95 {
            map.removeValue(forKey: progressKey())
        } else {
            map[progressKey()] = cur
        }
        if map.count > 40, let first = map.keys.first {
            map.removeValue(forKey: first)
        }
        UserDefaults.standard.set(map, forKey: "nn_ios_cc_vprog_v1")
    }

    private func loadSavedProgressSec() -> Double {
        let map = (UserDefaults.standard.dictionary(forKey: "nn_ios_cc_vprog_v1") as? [String: Double]) ?? [:]
        return map[progressKey()] ?? 0
    }

    private func setupHiddenVolumeControl() {
        hiddenVolumeView.showsRouteButton = false
        hiddenVolumeView.clipsToBounds = true
        hiddenVolumeView.isUserInteractionEnabled = false
        hiddenVolumeView.alpha = 0.01
        view.addSubview(hiddenVolumeView)
        view.layoutIfNeeded()
        findVolumeSlider()
    }

    private func findVolumeSlider() {
        if volumeSlider != nil { return }
        for sub in hiddenVolumeView.subviews {
            if let slider = sub as? UISlider {
                volumeSlider = slider
                break
            }
        }
    }

    private func setupPlayer() {
        var headers: [String: String] = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
        ]
        if !referer.isEmpty {
            headers["Referer"] = referer
            if let refUrl = URL(string: referer), let scheme = refUrl.scheme, let host = refUrl.host {
                headers["Origin"] = "\(scheme)://\(host)"
            }
        }
        let asset = AVURLAsset(url: videoURL, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .spectral
        player = AVPlayer(playerItem: item)
        NotificationCenter.default.addObserver(self, selector: #selector(itemDidFinishPlaying), name: .AVPlayerItemDidPlayToEndTime, object: item)
        NotificationCenter.default.addObserver(self, selector: #selector(handleAudioRouteChange(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
        playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = .resizeAspect
        playerLayer.frame = view.bounds
        view.layer.addSublayer(playerLayer)

        if AVPictureInPictureController.isPictureInPictureSupported() {
            pipController = AVPictureInPictureController(playerLayer: playerLayer)
            pipController?.delegate = self
            if #available(iOS 14.2, *) {
                pipController?.canStartPictureInPictureAutomaticallyFromInline = true
            }
        }

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)

        let savedSec = loadSavedProgressSec()
        let interval = CMTime(seconds: 0.4, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self else { return }
            let cur = CMTimeGetSeconds(time)
            let dur = CMTimeGetSeconds(self.player.currentItem?.duration ?? .zero)
            if cur.isFinite && dur.isFinite && dur > 0 {
                self.spinner.stopAnimating()
                if !self.didRestoreSavedProgress && savedSec >= 5 && savedSec < dur - 5 {
                    self.didRestoreSavedProgress = true
                    self.player.seek(to: CMTime(seconds: savedSec, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                    self.showGestureHUD(icon: "⏩", text: "Tiếp tục từ \(self.formatTime(savedSec))", progress: Float(savedSec / dur))
                    self.scheduleHideHUD()
                }
                if !self.isScrubbingSlider && self.gestureMode != .seek {
                    self.seekSlider.value = Float(cur / dur)
                    self.curTimeLabel.text = self.formatTime(cur)
                    self.durTimeLabel.text = self.formatTime(dur)
                }
            }
            self.syncPlayPauseIcon()
        }

        player.play()
    }

    private func setupControlsUI() {
        spinner.color = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])

        controlsOverlay.backgroundColor = UIColor(white: 0, alpha: 0.25)
        controlsOverlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controlsOverlay)
        NSLayoutConstraint.activate([
            controlsOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            controlsOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            controlsOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controlsOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        // Top Bar
        topBar.backgroundColor = UIColor(white: 0, alpha: 0.58)
        topBar.translatesAutoresizingMaskIntoConstraints = false
        controlsOverlay.addSubview(topBar)

        closeBtn.setImage(NNIconKit.image(.closeX, size: 18, strokeWidth: 2.1), for: .normal)
        closeBtn.tintColor = .white
        closeBtn.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        titleLabel.text = videoTitle
        titleLabel.font = .boldSystemFont(ofSize: 14)
        titleLabel.textColor = .white
        titleLabel.lineBreakMode = .byTruncatingTail

        speedBtn.setTitle("1x", for: .normal)
        speedBtn.setTitleColor(.white, for: .normal)
        speedBtn.titleLabel?.font = .boldSystemFont(ofSize: 12.5)
        speedBtn.backgroundColor = UIColor(white: 1, alpha: 0.14)
        speedBtn.layer.cornerRadius = 10
        speedBtn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 9, bottom: 4, right: 9)
        speedBtn.addTarget(self, action: #selector(speedTapped), for: .touchUpInside)

        repeatBtn.setTitle("Lặp", for: .normal)
        repeatBtn.setTitleColor(UIColor(white: 0.85, alpha: 1), for: .normal)
        repeatBtn.titleLabel?.font = .boldSystemFont(ofSize: 12)
        repeatBtn.backgroundColor = UIColor(white: 1, alpha: 0.14)
        repeatBtn.layer.cornerRadius = 10
        repeatBtn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        repeatBtn.addTarget(self, action: #selector(repeatTapped), for: .touchUpInside)

        sleepBtn.setTitle("Hẹn giờ", for: .normal)
        sleepBtn.setTitleColor(UIColor(white: 0.85, alpha: 1), for: .normal)
        sleepBtn.titleLabel?.font = .boldSystemFont(ofSize: 12)
        sleepBtn.backgroundColor = UIColor(white: 1, alpha: 0.14)
        sleepBtn.layer.cornerRadius = 10
        sleepBtn.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        sleepBtn.addTarget(self, action: #selector(sleepTapped), for: .touchUpInside)

        aspectBtn.setImage(NNIconKit.image(.aspectExpand, size: 18, strokeWidth: 2.0), for: .normal)
        aspectBtn.tintColor = .white
        aspectBtn.addTarget(self, action: #selector(aspectTapped), for: .touchUpInside)

        rotateBtn.setImage(NNIconKit.image(.rotateArrow, size: 18, strokeWidth: 2.0), for: .normal)
        rotateBtn.tintColor = .white
        rotateBtn.addTarget(self, action: #selector(rotateTapped), for: .touchUpInside)

        pipBtn.setImage(NNIconKit.image(.pipWindow, size: 18, strokeWidth: 1.9), for: .normal)
        pipBtn.tintColor = .white
        pipBtn.isHidden = !AVPictureInPictureController.isPictureInPictureSupported()
        pipBtn.addTarget(self, action: #selector(pipTapped), for: .touchUpInside)

        let topStack = UIStackView(arrangedSubviews: [closeBtn, titleLabel, repeatBtn, sleepBtn, speedBtn, rotateBtn, aspectBtn, pipBtn])
        topStack.axis = .horizontal
        topStack.spacing = 8
        topStack.alignment = .center
        topStack.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(topStack)
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: controlsOverlay.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: controlsOverlay.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: controlsOverlay.trailingAnchor),

            topStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            topStack.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -10),
            topStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 14),
            topStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -14),
            closeBtn.widthAnchor.constraint(equalToConstant: 34),
            closeBtn.heightAnchor.constraint(equalToConstant: 34)
        ])

        // Center Play/Pause Button
        playPauseBtn.setImage(NNIconKit.image(.pause, size: 30, strokeWidth: 2.3), for: .normal)
        playPauseBtn.tintColor = .white
        playPauseBtn.backgroundColor = UIColor(white: 0, alpha: 0.48)
        playPauseBtn.layer.cornerRadius = 34
        playPauseBtn.translatesAutoresizingMaskIntoConstraints = false
        playPauseBtn.addTarget(self, action: #selector(playPauseTapped), for: .touchUpInside)
        controlsOverlay.addSubview(playPauseBtn)
        NSLayoutConstraint.activate([
            playPauseBtn.centerXAnchor.constraint(equalTo: controlsOverlay.centerXAnchor),
            playPauseBtn.centerYAnchor.constraint(equalTo: controlsOverlay.centerYAnchor),
            playPauseBtn.widthAnchor.constraint(equalToConstant: 68),
            playPauseBtn.heightAnchor.constraint(equalToConstant: 68)
        ])

        // Lock button on left middle
        lockBtn.setImage(NNIconKit.image(.unlock, size: 18, strokeWidth: 1.95), for: .normal)
        lockBtn.tintColor = .white
        lockBtn.backgroundColor = UIColor(white: 0, alpha: 0.48)
        lockBtn.layer.cornerRadius = 20
        lockBtn.translatesAutoresizingMaskIntoConstraints = false
        lockBtn.addTarget(self, action: #selector(lockTapped), for: .touchUpInside)
        view.addSubview(lockBtn)
        NSLayoutConstraint.activate([
            lockBtn.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            lockBtn.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            lockBtn.widthAnchor.constraint(equalToConstant: 40),
            lockBtn.heightAnchor.constraint(equalToConstant: 40)
        ])

        // Bottom Bar with Scrubber & Gesture Hint
        bottomBar.backgroundColor = UIColor(white: 0, alpha: 0.58)
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        controlsOverlay.addSubview(bottomBar)

        curTimeLabel.text = "00:00"
        curTimeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        curTimeLabel.textColor = .white

        durTimeLabel.text = "00:00"
        durTimeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        durTimeLabel.textColor = UIColor(white: 0.8, alpha: 1)

        seekSlider.minimumTrackTintColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1)
        seekSlider.maximumTrackTintColor = UIColor(white: 1, alpha: 0.28)
        seekSlider.addTarget(self, action: #selector(sliderDown), for: .touchDown)
        seekSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        seekSlider.addTarget(self, action: #selector(sliderUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])

        let timeRow = UIStackView(arrangedSubviews: [curTimeLabel, seekSlider, durTimeLabel])
        timeRow.axis = .horizontal
        timeRow.spacing = 10
        timeRow.alignment = .center

        let hintLbl = UILabel()
        hintLbl.text = "Vuốt trái: Ánh sáng  •  Vuốt phải: Âm lượng  •  Vuốt ngang / Đúp chạm: Tua"
        hintLbl.font = .systemFont(ofSize: 10.5, weight: .medium)
        hintLbl.textColor = UIColor(white: 0.78, alpha: 1)
        hintLbl.textAlignment = .center

        let botStack = UIStackView(arrangedSubviews: [timeRow, hintLbl])
        botStack.axis = .vertical
        botStack.spacing = 6
        botStack.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(botStack)

        NSLayoutConstraint.activate([
            bottomBar.bottomAnchor.constraint(equalTo: controlsOverlay.bottomAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: controlsOverlay.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: controlsOverlay.trailingAnchor),

            botStack.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 10),
            botStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),
            botStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 14),
            botStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -14)
        ])
    }

    private func setupGestureHUDs() {
        // Center Gesture HUD (Brightness / Volume / Scrub)
        hudBox.backgroundColor = UIColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 0.88)
        hudBox.layer.cornerRadius = 16
        hudBox.layer.borderWidth = 1
        hudBox.layer.borderColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.5).cgColor
        hudBox.alpha = 0
        hudBox.isUserInteractionEnabled = false
        hudBox.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hudBox)

        hudIconView.contentMode = .scaleAspectFit
        hudIconView.tintColor = UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1)
        hudIconView.translatesAutoresizingMaskIntoConstraints = false
        hudIconView.heightAnchor.constraint(equalToConstant: 24).isActive = true

        hudTextLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .bold)
        hudTextLabel.textColor = .white
        hudTextLabel.textAlignment = .center

        hudProgressBg.backgroundColor = UIColor(white: 1, alpha: 0.18)
        hudProgressBg.layer.cornerRadius = 2.5
        hudProgressBg.translatesAutoresizingMaskIntoConstraints = false
        hudProgressBg.heightAnchor.constraint(equalToConstant: 5).isActive = true

        hudProgressFill.backgroundColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1)
        hudProgressFill.layer.cornerRadius = 2.5
        hudProgressFill.translatesAutoresizingMaskIntoConstraints = false
        hudProgressBg.addSubview(hudProgressFill)
        let wCon = hudProgressFill.widthAnchor.constraint(equalToConstant: 70)
        hudProgressWidthConstraint = wCon
        NSLayoutConstraint.activate([
            hudProgressFill.leadingAnchor.constraint(equalTo: hudProgressBg.leadingAnchor),
            hudProgressFill.topAnchor.constraint(equalTo: hudProgressBg.topAnchor),
            hudProgressFill.bottomAnchor.constraint(equalTo: hudProgressBg.bottomAnchor),
            wCon
        ])

        let hudStack = UIStackView(arrangedSubviews: [hudIconView, hudTextLabel, hudProgressBg])
        hudStack.axis = .vertical
        hudStack.spacing = 6
        hudStack.alignment = .fill
        hudStack.translatesAutoresizingMaskIntoConstraints = false
        hudBox.addSubview(hudStack)

        NSLayoutConstraint.activate([
            hudBox.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hudBox.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -30),
            hudBox.widthAnchor.constraint(greaterThanOrEqualToConstant: 164),

            hudStack.topAnchor.constraint(equalTo: hudBox.topAnchor, constant: 12),
            hudStack.bottomAnchor.constraint(equalTo: hudBox.bottomAnchor, constant: -12),
            hudStack.leadingAnchor.constraint(equalTo: hudBox.leadingAnchor, constant: 16),
            hudStack.trailingAnchor.constraint(equalTo: hudBox.trailingAnchor, constant: -16),
            hudProgressBg.widthAnchor.constraint(equalToConstant: 132)
        ])

        // Double-Tap Left & Right Seek Pills (crisp monochrome NNIconKit vector attachment, zero emojis)
        for (lbl, kind, text) in [(leftSeekHud, NNIconKind.seekBackward, "-10s"), (rightSeekHud, NNIconKind.seekForward, "+10s")] {
            lbl.attributedText = Self.makeSeekBadgeAttributed(kind: kind, label: text)
            lbl.font = .boldSystemFont(ofSize: 16)
            lbl.textColor = .white
            lbl.backgroundColor = UIColor(white: 0, alpha: 0.65)
            lbl.layer.cornerRadius = 22
            lbl.layer.masksToBounds = true
            lbl.textAlignment = .center
            lbl.alpha = 0
            lbl.isUserInteractionEnabled = false
            lbl.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(lbl)
        }
        NSLayoutConstraint.activate([
            leftSeekHud.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            leftSeekHud.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 44),
            leftSeekHud.heightAnchor.constraint(equalToConstant: 44),

            rightSeekHud.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            rightSeekHud.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -44),
            rightSeekHud.heightAnchor.constraint(equalToConstant: 44)
        ])
    }

    private func setupGestures() {
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        view.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        view.addGestureRecognizer(singleTap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
    }

    @objc private func handleSingleTap() {
        if isLocked {
            lockBtn.alpha = 1
            scheduleAutoHideControls()
            return
        }
        setControlsVisible(!controlsVisible)
    }

    @objc private func handleDoubleTap(_ gr: UITapGestureRecognizer) {
        if isLocked { return }
        let x = gr.location(in: view).x
        let w = max(view.bounds.width, 1)
        let ratio = x / w
        if ratio < 0.38 {
            seekBy(deltaSec: -10)
            flashDoubleTapHud(leftSeekHud, kind: .seekBackward, text: "-10s")
        } else if ratio > 0.62 {
            seekBy(deltaSec: 10)
            flashDoubleTapHud(rightSeekHud, kind: .seekForward, text: "+10s")
        } else {
            playPauseTapped()
        }
    }

    @objc private func handlePan(_ gr: UIPanGestureRecognizer) {
        if isLocked { return }
        let loc = gr.location(in: view)
        let trans = gr.translation(in: view)
        let w = max(view.bounds.width, 1)
        let h = max(view.bounds.height, 1)

        switch gr.state {
        case .began:
            gestureMode = .none
            panStartBrightness = UIScreen.main.brightness
            panStartVolume = volumeSlider?.value ?? AVAudioSession.sharedInstance().outputVolume
            panStartTimeSec = CMTimeGetSeconds(player.currentTime())
            if !panStartTimeSec.isFinite { panStartTimeSec = 0 }
            pendingSeekSec = panStartTimeSec

        case .changed:
            if gestureMode == .none {
                let ax = abs(trans.x), ay = abs(trans.y)
                if max(ax, ay) < 10 { return }
                // Bottom 28% zone favors horizontal seek; anywhere else horizontal wins if ax > ay
                if ax > ay || (loc.y > h * 0.72 && ax > 8) {
                    gestureMode = .seek
                } else if loc.x < w * 0.5 {
                    gestureMode = .brightness
                } else {
                    gestureMode = .volume
                }
            }

            switch gestureMode {
            case .brightness:
                let delta = -trans.y / (h * 0.55)
                let nextVal = max(0.02, min(1.0, panStartBrightness + delta))
                UIScreen.main.brightness = nextVal
                showGestureHUD(icon: "☀", text: "Ánh sáng \(Int(round(nextVal * 100)))%", progress: Float(nextVal))

            case .volume:
                let delta = Float(-trans.y / (h * 0.55))
                let nextVol = max(0.0, min(1.0, panStartVolume + delta))
                findVolumeSlider()
                if let slider = volumeSlider {
                    slider.setValue(nextVol, animated: false)
                    slider.sendActions(for: .valueChanged)
                }
                player.volume = nextVol
                let icon = nextVol <= 0.01 ? "🔇" : (nextVol < 0.45 ? "🔉" : "🔊")
                showGestureHUD(icon: icon, text: "Âm lượng \(Int(round(nextVol * 100)))%", progress: nextVol)

            case .seek:
                let dur = CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
                let maxDur = (dur.isFinite && dur > 0) ? dur : 3600
                // Scale seek speed smartly (full screen width = ~90s or 35% of short clips)
                let span = min(120.0, max(30.0, maxDur * 0.35))
                let deltaSec = Double(trans.x / w) * span
                pendingSeekSec = max(0, min(maxDur, panStartTimeSec + deltaSec))
                let diff = Int(round(pendingSeekSec - panStartTimeSec))
                let sign = diff >= 0 ? "+" : ""
                let icon = diff >= 0 ? "ff" : "rw"
                let pct = maxDur > 0 ? Float(pendingSeekSec / maxDur) : 0
                seekSlider.value = pct
                curTimeLabel.text = formatTime(pendingSeekSec)
                showGestureHUD(
                    icon: icon,
                    text: "\(sign)\(diff)s  •  \(formatTime(pendingSeekSec)) / \(formatTime(maxDur))",
                    progress: pct
                )

            case .none:
                break
            }

        case .ended, .cancelled:
            if gestureMode == .seek {
                let target = CMTime(seconds: pendingSeekSec, preferredTimescale: 600)
                player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
            }
            gestureMode = .none
            scheduleHideHUD()

        default:
            break
        }
    }

    private func seekBy(deltaSec: Double) {
        let cur = CMTimeGetSeconds(player.currentTime())
        let dur = CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
        let base = cur.isFinite ? cur : 0
        let maxDur = (dur.isFinite && dur > 0) ? dur : base + 600
        let nextSec = max(0, min(maxDur, base + deltaSec))
        player.seek(to: CMTime(seconds: nextSec, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func showGestureHUD(icon: String, text: String, progress: Float) {
        hideHudWork?.cancel()
        let kind: NNIconKind
        if icon.contains("☀") || icon == "sun" { kind = .sunLight }
        else if icon.contains("🔇") || icon == "mute" { kind = .volumeMute }
        else if icon.contains("🔊") || icon.contains("🔉") || icon == "vol" { kind = .volumeUp }
        else if icon.contains("⚡") || icon == "speed" { kind = .speedBolt }
        else if icon.contains("⛶") || icon == "aspect" { kind = .aspectExpand }
        else if icon.contains("↻") || icon == "rotate" { kind = .rotateArrow }
        else if icon.contains("🔓") || icon == "unlock" { kind = .unlock }
        else if icon.contains("🔒") || icon == "lock" { kind = .lock }
        else if icon.contains("⏪") || icon == "rw" { kind = .seekBackward }
        else { kind = .seekForward }
        hudIconView.image = NNIconKit.image(kind, size: 22, strokeWidth: 1.95)
        hudTextLabel.text = text
        hudProgressWidthConstraint?.constant = CGFloat(max(0, min(1, progress))) * 132.0
        if hudBox.alpha < 1 {
            UIView.animate(withDuration: 0.12) { self.hudBox.alpha = 1 }
        }
    }

    private func scheduleHideHUD() {
        hideHudWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.25) { self?.hudBox.alpha = 0 }
        }
        hideHudWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: w)
    }

    private static func makeSeekBadgeAttributed(kind: NNIconKind, label: String) -> NSAttributedString {
        let out = NSMutableAttributedString(string: "   ")
        let att = NSTextAttachment()
        let img = NNIconKit.image(kind, size: 17, strokeWidth: 2.0)
        att.image = img.withTintColor(.white, renderingMode: .alwaysOriginal)
        att.bounds = CGRect(x: 0, y: -3, width: 17, height: 17)
        out.append(NSAttributedString(attachment: att))
        out.append(NSAttributedString(
            string: " \(label)   ",
            attributes: [.font: UIFont.boldSystemFont(ofSize: 16), .foregroundColor: UIColor.white]
        ))
        return out
    }

    private func flashDoubleTapHud(_ lbl: UILabel, kind: NNIconKind, text: String) {
        lbl.attributedText = Self.makeSeekBadgeAttributed(kind: kind, label: text)
        lbl.alpha = 1
        lbl.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
        UIView.animate(withDuration: 0.16, animations: {
            lbl.transform = .identity
        }) { _ in
            UIView.animate(withDuration: 0.35, delay: 0.35, options: [], animations: {
                lbl.alpha = 0
            })
        }
    }

    private func setControlsVisible(_ visible: Bool) {
        controlsVisible = visible
        UIView.animate(withDuration: 0.2) {
            self.controlsOverlay.alpha = visible ? 1 : 0
            self.lockBtn.alpha = visible ? 1 : 0
        }
        if visible { scheduleAutoHideControls() }
    }

    private func scheduleAutoHideControls() {
        hideControlsWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isScrubbingSlider else { return }
            UIView.animate(withDuration: 0.25) {
                self.controlsOverlay.alpha = 0
                self.lockBtn.alpha = 0
            }
            self.controlsVisible = false
        }
        hideControlsWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: w)
    }

    private func syncPlayPauseIcon() {
        let playing = player.rate > 0
        playPauseBtn.setImage(NNIconKit.image(playing ? .pause : .play, size: 30, strokeWidth: 2.3), for: .normal)
    }

    @objc private func playPauseTapped() {
        if player.rate > 0 {
            player.pause()
        } else {
            player.play()
            player.rate = playbackRates[rateIndex]
        }
        syncPlayPauseIcon()
        scheduleAutoHideControls()
    }

    @objc private func closeTapped() {
        dismiss(animated: true)
    }

    @objc private func handleAudioRouteChange(_ note: Notification) {
        guard let info = note.userInfo,
              let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw),
              reason == .oldDeviceUnavailable else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.player?.pause()
            self.playPauseBtn.setImage(NNIconKit.image(.play, size: 30, strokeWidth: 2.3), for: .normal)
        }
    }

    @objc private func itemDidFinishPlaying() {
        if isRepeatEnabled {
            player.seek(to: .zero) { [weak self] _ in
                guard let self = self else { return }
                self.player.play()
                self.player.rate = self.playbackRates[self.rateIndex]
            }
        }
    }

    @objc private func repeatTapped() {
        isRepeatEnabled.toggle()
        repeatBtn.backgroundColor = isRepeatEnabled
            ? UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.85)
            : UIColor(white: 1, alpha: 0.14)
        repeatBtn.setTitleColor(.white, for: .normal)
        showGestureHUD(icon: "↻", text: isRepeatEnabled ? "Lặp lại: Bật" : "Lặp lại: Tắt", progress: isRepeatEnabled ? 1 : 0)
        scheduleHideHUD()
    }

    @objc private func sleepTapped() {
        sleepIndex = (sleepIndex + 1) % sleepMinutesOptions.count
        let mins = sleepMinutesOptions[sleepIndex]
        sleepWork?.cancel()
        sleepWork = nil
        if mins > 0 {
            sleepBtn.setTitle("\(mins)p", for: .normal)
            sleepBtn.backgroundColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.85)
            sleepBtn.setTitleColor(.white, for: .normal)
            let work = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.player.pause()
                self.syncPlayPauseIcon()
                self.sleepIndex = 0
                self.sleepBtn.setTitle("Hẹn giờ", for: .normal)
                self.sleepBtn.backgroundColor = UIColor(white: 1, alpha: 0.14)
                self.showGestureHUD(icon: "🔒", text: "Đã dừng theo hẹn giờ ngủ", progress: 0)
                self.scheduleHideHUD()
            }
            sleepWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(mins * 60), execute: work)
            showGestureHUD(icon: "⚡", text: "Hẹn giờ tắt: \(mins) phút", progress: Float(sleepIndex) / 3.0)
        } else {
            sleepBtn.setTitle("Hẹn giờ", for: .normal)
            sleepBtn.backgroundColor = UIColor(white: 1, alpha: 0.14)
            showGestureHUD(icon: "⚡", text: "Đã tắt hẹn giờ ngủ", progress: 0)
        }
        scheduleHideHUD()
    }

    @objc private func speedTapped() {
        rateIndex = (rateIndex + 1) % playbackRates.count
        let r = playbackRates[rateIndex]
        speedBtn.setTitle(r == 1.0 ? "1x" : "\(r)x", for: .normal)
        if player.rate > 0 { player.rate = r }
        showGestureHUD(icon: "⚡", text: "Tốc độ \(r)x", progress: Float(rateIndex + 1) / Float(playbackRates.count))
        scheduleHideHUD()
    }

    @objc private func aspectTapped() {
        isAspectFill.toggle()
        playerLayer.videoGravity = isAspectFill ? .resizeAspectFill : .resizeAspect
        showGestureHUD(icon: "⛶", text: isAspectFill ? "Toàn màn hình" : "Vừa khung hình", progress: isAspectFill ? 1 : 0.5)
        scheduleHideHUD()
    }

    @objc private func rotateTapped() {
        forcePortrait.toggle()
        let mask: UIInterfaceOrientationMask = forcePortrait ? .portrait : .landscape
        AppDelegate.orientationMask = mask
        if #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        AppDelegate.applyOrientation(mask, preferred: forcePortrait ? .portrait : .landscapeRight)
        showGestureHUD(icon: "↻", text: forcePortrait ? "Chế độ Dọc" : "Chế độ Ngang", progress: forcePortrait ? 0 : 1)
        scheduleHideHUD()
    }

    @objc private func pipTapped() {
        guard let pip = pipController else { return }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else {
            pip.startPictureInPicture()
        }
    }
}

extension CocCocVideoPlayerController: AVPictureInPictureControllerDelegate {
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        completionHandler(true)
    }
}

    @objc private func lockTapped() {
        isLocked.toggle()
        lockBtn.setImage(NNIconKit.image(isLocked ? .lock : .unlock, size: 18, strokeWidth: 1.95), for: .normal)
        lockBtn.tintColor = isLocked ? UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1) : .white
        if isLocked {
            controlsOverlay.alpha = 0
            controlsVisible = false
            showGestureHUD(icon: "🔒", text: "Đã khóa thao tác", progress: 1)
            scheduleHideHUD()
        } else {
            setControlsVisible(true)
            showGestureHUD(icon: "🔓", text: "Đã mở khóa", progress: 0)
            scheduleHideHUD()
        }
    }

    @objc private func sliderDown() {
        isScrubbingSlider = true
        hideControlsWork?.cancel()
    }

    @objc private func sliderChanged() {
        let dur = CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
        if dur.isFinite && dur > 0 {
            curTimeLabel.text = formatTime(Double(seekSlider.value) * dur)
        }
    }

    @objc private func sliderUp() {
        isScrubbingSlider = false
        let dur = CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
        if dur.isFinite && dur > 0 {
            let target = CMTime(seconds: Double(seekSlider.value) * dur, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        scheduleAutoHideControls()
    }

    private func formatTime(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "00:00" }
        let total = Int(sec)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
