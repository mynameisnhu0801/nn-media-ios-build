import UIKit
import Darwin
import WebKit
import Network
import AuthenticationServices
import AVKit
import AVFoundation
import MediaPlayer
import Photos
import Speech

/// Breaks WKUserContentController's strong retain cycle on script message handlers.
private final class NNWeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

/// N&N Web Native iOS Browser (UI/UX Pro Max — Obsidian Emerald Glass).
/// Real WebKit Engine + iOS 17+ Per-WebView WARP Proxy + Apple Native WKContentRuleList AdBlock +
/// Full Cốc Cốc Feature Parity (Default Search, Video PiP, Media Sniffer, Dark Web, Smart Tab Manager).
final class BrowserViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, UITextFieldDelegate, ASWebAuthenticationPresentationContextProviding {
    deinit {
        NotificationCenter.default.removeObserver(self)
        netMonitor.cancel()
        nativeVideoView?.stop()
        mediaWebView?.configuration.userContentController.removeAllScriptMessageHandlers()
        for tab in tabs {
            tab.webView.configuration.userContentController.removeAllScriptMessageHandlers()
        }
    }
    private let sysBase = "https://sys.id.vn"
    private let cloudBase = "https://sys.id.vn/cloud"
    private let store = BrowserStore()
    private let warpProxy = LocalWarpProxy()
    private let netMonitor = NWPathMonitor()
    private var lastNetworkOnline: Bool = true
    private let sharedProcessPool = WKProcessPool()
    private static let warpPersistentStoreUUID = UUID(uuidString: "A7B4C9E2-5F1D-4E8A-9C3B-2D6E8F1A4C5D")!
    private var compiledRuleList: WKContentRuleList?
    private var cachedSysCookies: String = ""

    private enum Workspace: Int {
        case media = 0
        case web = 1
        case cloud = 2
    }

    private var activeWorkspace: Workspace = .media
    private var mediaLoaded = false
    private var cloudLoaded = false
    private var usingEdgeMirrorShell = false
    private let edgeMirrorBase = "https://sys.id.vn"
    private let edgeOfflineCertKey = "nn_edge_offline_cert_v2"
    private var lastCloudAutoSsoAt: TimeInterval = 0

    private let superStack = UIStackView()
    private let edgeHandleBtn = UIButton(type: .system)
    private let edgeBackdrop = UIButton(type: .custom)
    private let edgePanelView = UIView()
    private var edgePanelTrailingConstraint: NSLayoutConstraint?
    private var isEdgePanelOpen = false
    private var ecoButtons: [UIButton] = []
    private let workspaceHost = UIView()
    private var nativeVideoView: NNNativeVideoPlayerView?
    private var nativeVideoVisualRequested: Bool = false
    private var mediaWebView: WKWebView!
    private var cloudWebView: WKWebView!
    private weak var authWebView: WKWebView?
    private var authSession: ASWebAuthenticationSession?

    private final class BrowserTab {
        let id: String
        var webView: WKWebView
        var title: String = "Thẻ mới"
        var url: String = ""
        let incognito: Bool
        var media: [(url: String, label: String, referer: String)] = []
        var mediaPageUrl: String = ""
        var thumbnail: UIImage?
        var needsInitialLoad: Bool = false

        init(id: String, webView: WKWebView, incognito: Bool) {
            self.id = id
            self.webView = webView
            self.incognito = incognito
        }
    }

    private var tabs: [BrowserTab] = []
    private var activeTabIdx: Int = -1
    private var nextTabSeq: Int = 1
    private var incognitoMode: Bool = false
    private var lastUserNavigateTime: TimeInterval = 0
    private var lastUserLinkTapTime: TimeInterval = 0
    private var lastUserLinkTapHost: String = ""
    private let hiddenVolumeView = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    private var systemVolumeSlider: UISlider?
    private var ccStartBri: CGFloat = 0.65
    private var ccStartVol: Float = 0.8
    private let ccHudBox = UIView()
    private let ccHudIconView = UIImageView()
    private let ccHudText = UILabel()
    private let ccHudBarBg = UIView()
    private let ccHudBarFill = UIView()
    private var ccHudBarWidth: NSLayoutConstraint?
    private var ccHudHideWork: DispatchWorkItem?
    private var isWebFullscreen = false
    private var webFullscreenPortrait = false
    private var superStackSafeConstraints: [NSLayoutConstraint] = []
    private var superStackFullConstraints: [NSLayoutConstraint] = []
    private var bgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var transitionBgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var wasPlayingBeforeInterruption = false
    private var cachedSysHTTPCookies: [HTTPCookie] = []
    private var bgAudioPlayer: AVPlayer?
    private var bgAudioTimeObserver: Any?
    private var bgAudioEndObserver: NSObjectProtocol?
    private var bgAudioFailObserver: NSObjectProtocol?
    private var bgAudioStatusObs: NSKeyValueObservation?
    private var bgAudioTimeControlObs: NSKeyValueObservation?
    private var bgAudioSeekTarget: Double?
    private var bgAudioSeekStartedAt: TimeInterval = 0
    private var pendingForegroundSyncTarget: Double?
    private var pendingForegroundSyncStartedAt: TimeInterval = 0
    private var pendingForegroundSyncWasPlaying = false
    private var pendingForegroundSyncRate: Float = 1.0
    private var pendingForegroundSyncId: Int = 0
    private var bgAudioRetryCount = 0
    private var bgAudioUsedFallback = false
    private var bgAudioStartedAt: TimeInterval = 0
    private var bgAudioActive = false
    private var audioSessionPrepared = false
    private var remoteCommandsConfigured = false
    private var currentMediaVideoId = ""
    private var currentMediaTitle = "N&N"
    private var currentMediaArtist = "N&N Media"
    private var currentMediaThumbUrl = ""
    private var currentMediaArtwork: MPMediaItemArtwork?
    private var currentMediaArtworkUrl = ""
    private var currentMediaAudioUrl = ""
    private var currentMediaFallbackAudioUrl = ""
    private var currentMediaPassToken = ""
    private var currentMediaToken = ""
    private var desktopSiteEnabled = false
    private var cloudPrivacyShield: UIView?
    // Native Vietnamese Voice Search (triggers real iOS Mic + Speech Recognition permission popups!)
    private var speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "vi-VN"))
    private var speechAudioEngine: AVAudioEngine?
    private var speechRecognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var speechRecognitionTask: SFSpeechRecognitionTask?
    private var lastVoiceTranscript = ""
    private var voiceStopWork: DispatchWorkItem?
    private var voiceRouteRestoreWork: DispatchWorkItem?
    private var voiceHadNativePlaying = false
    private var voiceHadWebPlaying = false
    private var currentMediaPosition: Double = 0
    private var currentMediaPositionUpdatedAt: TimeInterval = 0
    private var currentMediaDuration: Double = 0
    private var currentMediaRate: Float = 1.0
    private var currentMediaPlaying = false
    private var currentMediaWantPlay = false
    private var currentLoopMode: String = "off"
    private var lastNowPlayingSig: String = ""
    private var lastNowPlayingElapsed: Double = -1
    private var lastNowPlayingPushedAt: TimeInterval = 0
    private let shieldToast = UILabel()
    private var toastHideWork: DispatchWorkItem?

    // Server-outage & Airplane Mode Offline Hub (Obsidian & Liquid Platinum Glass + Native Offline Music Player)
    private let serverOutageOverlay = UIView()
    private let outageSpinner = UIActivityIndicatorView(style: .medium)
    private let outageTitleLabel = UILabel()
    private let outageDescLabel = UILabel()
    private let outageCountdownLabel = UILabel()
    private let outageRetryNowBtn = UIButton(type: .system)
    private let outageYouTubeBtn = UIButton(type: .system)
    private let outageOfflineCard = UIView()
    private let outageOfflineHeaderLabel = UILabel()
    private let outagePlayAllBtn = UIButton(type: .system)
    private let outageOfflineNowPlayingBar = UIView()
    private let outageNowTitleLabel = UILabel()
    private let outageNowArtistLabel = UILabel()
    private let outagePlayPauseBtn = UIButton(type: .system)
    private let outageNextBtn = UIButton(type: .system)
    private let outageDacScroll = UIScrollView()
    private let outageDacStack = UIStackView()
    private var outageDacButtons: [(key: String, btn: UIButton)] = []
    private let outageOfflineScroll = UIScrollView()
    private let outageOfflineStack = UIStackView()
    private var outageOfflineTracks: [[String: Any]] = []
    private var outageCurrentOfflineIndex: Int = -1
    private let youtubeReturnPill = UIButton(type: .system)
    private var outageTimer: Timer?
    private var outageSecondsLeft: Int = 30
    private var outageInProgress = false
    private var outageProbeInFlight = false
    private var usingStandaloneYouTube = false
    private var youtubeRecoveryTimer: Timer?
    private var youtubeStandaloneRulesInjected = false

    // UI Components
    private let shellStack = UIStackView()
    private let topBar = UIView()
    private let topBarBorder = UIView()
    private let vpnPill = UIButton(type: .system)
    private let omnibox = UITextField()
    private let reloadBtn = UIButton(type: .system)
    private let progressBar = UIProgressView(progressViewStyle: .bar)
    private let stageView = UIView()
    private let newTabView = UIScrollView()
    private let homeTitleLabel = UILabel()
    private let homeSubtitleLabel = UILabel()
    private let homeSearchField = UITextField()
    private var homeDialButtons: [UIButton] = []
    private let floatingMediaBtn = UIButton(type: .system)
    private let dockStack = UIStackView()
    private let dockBorder = UIView()
    private var dockIconButtons: [UIButton] = []
    private let tabCountBtn = UIButton(type: .system)
    private let authOverlay = UIView()

    override var preferredStatusBarStyle: UIStatusBarStyle {
        if isWebFullscreen { return .lightContent }
        return (activeWorkspace == .web && store.lightThemeEnabled) ? .darkContent : .lightContent
    }
    override var prefersStatusBarHidden: Bool { isWebFullscreen }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
    override var prefersHomeIndicatorAutoHidden: Bool { isWebFullscreen }
    override var childForStatusBarHidden: UIViewController? { nil }
    override var childForStatusBarStyle: UIViewController? { nil }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        if isWebFullscreen {
            return webFullscreenPortrait ? .portrait : .landscape
        }
        return AppDelegate.orientationMask
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        injectIOSCutoutInfoIntoMediaWebView()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.injectIOSCutoutInfoIntoMediaWebView()
        }
    }

    private func hardwareModelIdentifier() -> String {
        var sysinfo = utsname()
        uname(&sysinfo)
        let mirror = Mirror(reflecting: sysinfo.machine)
        return mirror.children.reduce(into: "") { acc, elem in
            if let v = elem.value as? Int8, v != 0 {
                acc.append(Character(UnicodeScalar(UInt8(v))))
            }
        }
    }

    /// Detects exact iPhone hardware display cutout (Large Dynamic Island, Compact Dynamic Island,
    /// Wide/Narrow Notch, or Full-Screen None) and injects `window.__NN_CUTOUT_INFO` into `mediaWebView`.
    private func injectIOSCutoutInfoIntoMediaWebView() {
        guard let wv = mediaWebView else { return }
        let safeTop = Int(round(view.safeAreaInsets.top))
        let vw = Int(round(view.bounds.width))
        let vh = Int(round(view.bounds.height))
        let isPortraitPhone = UIDevice.current.userInterfaceIdiom == .phone && vh >= vw && !isWebFullscreen

        var cutoutType = "none"
        var widthPt = 0
        var heightPt = 0
        var yPt = 0

        if isPortraitPhone && safeTop >= 36 {
            let model = hardwareModelIdentifier()
            // Future compact-pill iPhone models (e.g. iPhone18,x / iPhone19,x)
            let isFutureCompactIsland = model.hasPrefix("iPhone18,") || model.hasPrefix("iPhone19,")
            // Exclude iPhone17,5 (iPhone 16e — physically has a narrow Notch with safeTop=47, NOT a Dynamic Island!)
            let isStandardIslandModel =
                model == "iPhone15,2" || model == "iPhone15,3" ||
                model == "iPhone15,4" || model == "iPhone15,5" ||
                model.hasPrefix("iPhone16,") ||
                (model.hasPrefix("iPhone17,") && model != "iPhone17,5")

            if isFutureCompactIsland && safeTop >= 50 {
                cutoutType = "island-compact"
                widthPt = 104
                heightPt = 32
                yPt = 11
            } else if (isStandardIslandModel && safeTop >= 52) || safeTop >= 54 {
                cutoutType = "island"
                widthPt = 126
                heightPt = 37
                yPt = 11
            } else if safeTop >= 40 {
                // Wide notch (iPhone X/XS/XR/11/12) vs narrower notch (iPhone 13/14/16e)
                let isNarrowNotch = model.hasPrefix("iPhone14,") || model == "iPhone17,5"
                cutoutType = "notch"
                widthPt = isNarrowNotch ? 162 : 206
                heightPt = isNarrowNotch ? 32 : 30
                yPt = 0
            }
        }

        let xPt = cutoutType == "none" ? 0 : max(0, (vw - widthPt) / 2)
        let payload = "{\"type\":\"\(cutoutType)\",\"source\":\"ios-native\",\"x\":\(xPt),\"y\":\(yPt),\"width\":\(widthPt),\"height\":\(heightPt),\"align\":\"center\",\"safeTop\":\(safeTop)}"
        let js = "window.__NN_CUTOUT_INFO=\(payload);window.__nnSetNativeCutout&&window.__nnSetNativeCutout(window.__NN_CUTOUT_INFO);"
        DispatchQueue.main.async {
            wv.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        // Smart URLCache sizing: fast thumbnail/API reuse without triggering iOS memory jetsam
        URLCache.shared.memoryCapacity = 32 * 1024 * 1024
        URLCache.shared.diskCapacity = 160 * 1024 * 1024
        prewarmBundledStaticCache()

        warpProxy.cookieHeaderProvider = { [weak self] in self?.cachedSysCookies ?? "" }

        buildUI()
        // Instant first-launch: start loading N&N Media in parallel while the Brand Splash plays!
        if !mediaLoaded, let startUrl = URL(string: "\(sysBase)/") {
            mediaLoaded = true
            mediaWebView.load(URLRequest(url: startUrl))
        }
        let brandSplash = NNBrandSplashView(frame: view.bounds)
        brandSplash.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(brandSplash)
        brandSplash.playAndDismiss()
        applyWebTheme()
        // Defer AdBlock rule compilation until after initial splash/first paint so cold launch stays instant
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            self?.compileAdBlockRules()
        }
        setupRemoteMediaCommands()
        setupNativeAudioEngineCallbacks()
        startNetworkPathMonitor()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appWillResignActive),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appWillTerminate),
            name: UIApplication.willTerminateNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDeepLinkOpenUrl(_:)),
            name: Notification.Name("nnDeepLinkOpenUrl"),
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruptionBegan(_:)),
            name: Notification.Name("nnAudioInterruptionBegan"),
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruptionEnded(_:)),
            name: Notification.Name("nnAudioInterruptionEnded"),
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleGlobalAudioRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
        verifyAccessSession()
    }

    private func startNetworkPathMonitor() {
        netMonitor.pathUpdateHandler = { [weak self] path in
            let online = (path.status == .satisfied)
            let iface = path.usesInterfaceType(.wifi) ? "wifi"
                : path.usesInterfaceType(.cellular) ? "cellular"
                : path.usesInterfaceType(.wiredEthernet) ? "ethernet" : "other"
            DispatchQueue.main.async {
                guard let self = self else { return }
                let wasOffline = !self.lastNetworkOnline
                self.lastNetworkOnline = online
                let js = "window.__nnNetworkStatus && window.__nnNetworkStatus({online:\(online ? "true" : "false"),type:'\(iface)',reconnected:\(wasOffline && online ? "true" : "false")});"
                self.mediaWebView?.evaluateJavaScript(js, completionHandler: nil)
                if online && wasOffline {
                    NNNativeAudioEngine.shared.recoverAfterNetworkReconnect()
                    if self.outageInProgress {
                        self.probeServerHealthNow()
                    }
                }
            }
        }
        netMonitor.start(queue: DispatchQueue(label: "vn.id.sys.nnweb.netmonitor", qos: .utility))
    }

    private func ensureHiddenVolumeSlider() -> UISlider? {
        if let existing = systemVolumeSlider {
            return existing
        }
        if hiddenVolumeView.superview == nil {
            hiddenVolumeView.frame = CGRect(x: -1000, y: -1000, width: 100, height: 30)
            hiddenVolumeView.alpha = 0.01
            hiddenVolumeView.isUserInteractionEnabled = false
            view.addSubview(hiddenVolumeView)
        }
        if let slider = hiddenVolumeView.subviews.first(where: { $0 is UISlider }) as? UISlider {
            systemVolumeSlider = slider
            return slider
        }
        return nil
    }

    private func setMediaWebViewTransparent(_ transparent: Bool) {
        let darkBg = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        let targetBg: UIColor = (transparent && activeWorkspace == .media) ? .clear : darkBg
        mediaWebView?.isOpaque = false
        mediaWebView?.backgroundColor = targetBg
        mediaWebView?.scrollView.backgroundColor = targetBg
    }

    private func isAllowedNativeVideoUrl(_ raw: String) -> Bool {
        return NNNativeVideoPlayerView.isAllowedUrl(raw)
    }

    private func escapeJsonForJsEval(_ raw: String) -> String {
        return raw
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    private func handleNativeVideoMessage(_ dict: [String: Any]) {
        let action = (dict["action"] as? String) ?? ""
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let nv = self.nativeVideoView else { return }
            switch action {
            case "load":
                let vid = (dict["videoId"] as? String) ?? ""
                let url = (dict["url"] as? String) ?? ""
                let startSec = (dict["startSec"] as? Double) ?? Double((dict["startSec"] as? Int) ?? 0)
                let autoPlay = (dict["autoPlay"] as? Bool) ?? true
                let rate = Float((dict["rate"] as? Double) ?? 1.0)
                let maxH = (dict["maxHeight"] as? Int) ?? Int((dict["maxHeight"] as? Double) ?? 0)
                let muted = (dict["muted"] as? Bool) ?? false
                let vol = Float((dict["volume"] as? Double) ?? 1.0)
                let r = dict["rect"] as? [String: Any]
                let rectVis = (r?["visible"] as? Bool) ?? true
                let showNow = rectVis && self.activeWorkspace == .media
                self.nativeVideoVisualRequested = rectVis
                nv.load(
                    videoId: vid,
                    urlString: url,
                    startSec: startSec,
                    autoPlay: autoPlay,
                    rate: rate,
                    maxHeight: maxH,
                    muted: muted,
                    volume: vol,
                    initiallyVisible: showNow
                )
                if let r = r, nv.isActive {
                    let rx = CGFloat((r["x"] as? Double) ?? 0)
                    let ry = CGFloat((r["y"] as? Double) ?? 0)
                    let rw = CGFloat((r["w"] as? Double) ?? 0)
                    let rh = CGFloat((r["h"] as? Double) ?? 0)
                    let rad = CGFloat((r["radius"] as? Double) ?? 0)
                    let fill = (r["fill"] as? Bool) ?? false
                    nv.setRect(x: rx, y: ry, width: rw, height: rh, cornerRadius: rad, fill: fill, visible: showNow)
                }
                self.setMediaWebViewTransparent(showNow && nv.isVideoActive)
            case "play":
                nv.play()
            case "pause":
                nv.pause()
            case "seek":
                let pos = (dict["position"] as? Double) ?? Double((dict["position"] as? Int) ?? 0)
                nv.seek(to: pos)
            case "setRate":
                let rate = Float((dict["rate"] as? Double) ?? 1.0)
                nv.setRate(rate)
            case "setVolume":
                let vol = Float((dict["volume"] as? Double) ?? 1.0)
                let muted = (dict["muted"] as? Bool) ?? false
                nv.setVolume(vol, muted: muted)
            case "setMaxHeight":
                let maxH = (dict["maxHeight"] as? Int) ?? Int((dict["maxHeight"] as? Double) ?? 0)
                nv.setMaxHeight(maxH)
            case "setRect":
                let rx = CGFloat((dict["x"] as? Double) ?? 0)
                let ry = CGFloat((dict["y"] as? Double) ?? 0)
                let rw = CGFloat((dict["w"] as? Double) ?? 0)
                let rh = CGFloat((dict["h"] as? Double) ?? 0)
                let rad = CGFloat((dict["radius"] as? Double) ?? 0)
                let fill = (dict["fill"] as? Bool) ?? false
                let vis = (dict["visible"] as? Bool) ?? true
                self.nativeVideoVisualRequested = vis
                nv.setRect(x: rx, y: ry, width: rw, height: rh, cornerRadius: rad, fill: fill, visible: vis && self.activeWorkspace == .media)
                self.setMediaWebViewTransparent(vis && nv.isVideoActive)
            case "setVisible":
                let vis = (dict["visible"] as? Bool) ?? false
                self.nativeVideoVisualRequested = vis
                nv.setVisualVisible(vis && self.activeWorkspace == .media)
                self.setMediaWebViewTransparent(vis && nv.isVideoActive)
            case "stop":
                self.nativeVideoVisualRequested = false
                nv.stop()
                self.setMediaWebViewTransparent(false)
            default:
                break
            }
        }
    }

    private func handleNativePlayerControl(_ dict: [String: Any]) {
        let action = (dict["action"] as? String) ?? ""
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if action == "setBrightness", let raw = dict["value"] as? Double {
                let clamped = CGFloat(max(0.05, min(1.0, raw)))
                UIScreen.main.brightness = clamped
            } else if action == "setVolume", let raw = dict["value"] as? Double {
                let clamped = Float(max(0.0, min(1.0, raw)))
                if let slider = self.ensureHiddenVolumeSlider() {
                    slider.setValue(clamped, animated: false)
                    slider.sendActions(for: .touchUpInside)
                }
            } else if action == "getDeviceLevels" {
                let b = Double(UIScreen.main.brightness)
                let v = Double(AVAudioSession.sharedInstance().outputVolume)
                let js = String(format: "window.__nnDeviceLevels && window.__nnDeviceLevels({brightness:%.3f,volume:%.3f});", b, v)
                self.mediaWebView?.evaluateJavaScript(js, completionHandler: nil)
            }
        }
    }

    @objc private func appWillTerminate() {
        netMonitor.cancel()
        persistOpenTabs()
    }

    @objc private func handleDeepLinkOpenUrl(_ note: Notification) {
        guard let urlStr = note.userInfo?["url"] as? String,
              let targetUrl = URL(string: urlStr) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.mediaWebView?.load(URLRequest(url: targetUrl))
        }
    }

    private func clampMediaPosition(_ raw: Double) -> Double {
        let pos = (raw.isFinite && raw >= 0) ? raw : 0
        if currentMediaDuration > 0 {
            return min(currentMediaDuration, pos)
        }
        return pos
    }

    private func effectiveCurrentMediaPosition() -> Double {
        let now = Date().timeIntervalSince1970
        if bgAudioActive, let p = bgAudioPlayer {
            if let target = bgAudioSeekTarget, (now - bgAudioSeekStartedAt) < 4.0 {
                return clampMediaPosition(target)
            }
            let sec = CMTimeGetSeconds(p.currentTime())
            if sec.isFinite && sec >= 0 {
                if sec <= 0.05 && currentMediaPosition > 0.5 {
                    return clampMediaPosition(currentMediaPosition)
                }
                return clampMediaPosition(sec)
            }
            return clampMediaPosition(currentMediaPosition)
        }
        if let pending = pendingForegroundSyncTarget, (now - pendingForegroundSyncStartedAt) < 10.0 {
            return clampMediaPosition(pending)
        }
        if currentMediaPlaying && currentMediaPositionUpdatedAt > 0 {
            let age = now - currentMediaPositionUpdatedAt
            if age > 0 && age < 1.8 {
                let est = currentMediaPosition + age * Double(max(0.25, min(4.0, currentMediaRate)))
                return clampMediaPosition(est)
            }
        }
        return clampMediaPosition(currentMediaPosition)
    }

    private func acquireMediaBackgroundTask(seconds: TimeInterval = 24.0) {
        if bgTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskId)
            bgTaskId = .invalid
        }
        let token = UIApplication.shared.beginBackgroundTask(withName: "NNMediaBgAudio") { [weak self] in
            if let self = self, self.bgTaskId != .invalid {
                UIApplication.shared.endBackgroundTask(self.bgTaskId)
                self.bgTaskId = .invalid
            }
        }
        bgTaskId = token
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self = self, self.bgTaskId == token, self.bgTaskId != .invalid else { return }
            UIApplication.shared.endBackgroundTask(self.bgTaskId)
            self.bgTaskId = .invalid
        }
    }

    private func handoffToNativeBgAudioIfNeeded(afterCookieSync: Bool = false) {
        // v6.2.0 Native Hardware CoreAudio Engine runs continuously across lock/unlock with 0ms handoff!
        if NNNativeAudioEngine.shared.isActive {
            mediaWebView?.evaluateJavaScript("window.__nnFinalizeVideoTeardownForLock&&window.__nnFinalizeVideoTeardownForLock();")
            NNNativeAudioEngine.shared.ensureRunningForBackground()
            return
        }
        // v6.6.0 Native Hardware AVPlayer Under-Glass runs natively in background when videoLayer is detached (zero double audio!)
        if let nv = nativeVideoView, nv.isActive {
            updateNowPlayingCenter()
            return
        }
        let shouldPlay = currentMediaPlaying || currentMediaWantPlay
        let primaryUrl = !currentMediaAudioUrl.isEmpty ? currentMediaAudioUrl : currentMediaFallbackAudioUrl
        guard shouldPlay, !primaryUrl.isEmpty, !bgAudioActive else { return }

        // CRITICAL FIX: If auth cookies are not yet cached AND URL lacks a short-lived ?mt= token,
        // wait ~10ms for WKHTTPCookieStore sync BEFORE starting AVPlayer (prevents 403 + bgAudioActive lock-out!).
        if !afterCookieSync && !hasValidSysAuthCookies() && !primaryUrl.contains("mt=") {
            acquireMediaBackgroundTask(seconds: 24.0)
            syncCookiesCache { [weak self] in
                DispatchQueue.main.async {
                    guard let self = self, (self.currentMediaWantPlay || self.currentMediaPlaying) else { return }
                    self.handoffToNativeBgAudioIfNeeded(afterCookieSync: true)
                }
            }
            return
        }

        let livePos = effectiveCurrentMediaPosition()
        pendingForegroundSyncTarget = nil
        currentMediaPosition = livePos
        currentMediaPositionUpdatedAt = Date().timeIntervalSince1970
        bgAudioRetryCount = 0
        bgAudioUsedFallback = false
        ensurePlaybackAudioSession(force: false)
        // Seamless YouTube-native handoff: start native AVPlayer FIRST and ONLY pause WKWebView
        // inside timeControlStatus == .playing (prevents silent gap & iOS suspending lock-screen playback!)
        startNativeBgAudio(
            urlStr: primaryUrl,
            position: livePos,
            rate: currentMediaRate,
            isFallback: primaryUrl == currentMediaFallbackAudioUrl
        )
    }

    @objc private func appWillResignActive() {
        persistOpenTabs()
        // Protect Cloud Vault contents from leaking into iOS App Switcher preview!
        if activeWorkspace == .cloud && CloudVaultLockManager.shared.isLockEnabled {
            showCloudPrivacyShield()
            if CloudVaultLockManager.shared.autoLockSeconds == 0 {
                CloudVaultLockManager.shared.lockNow()
            }
        }
        // Hold a 24s iOS background execution assertion IMMEDIATELY on Lock button press so AVPlayer / CoreAudio
        // finishes buffering & asserting Lock-Screen playback even on slow 4G connections!
        if NNNativeAudioEngine.shared.isActive || currentMediaPlaying || currentMediaWantPlay || bgAudioActive {
            acquireMediaBackgroundTask(seconds: 24.0)
        }
        handoffToNativeBgAudioIfNeeded()
    }

    @objc private func appDidBecomeActive() {
        if bgAudioActive {
            appWillEnterForeground()
        } else if let target = pendingForegroundSyncTarget, (Date().timeIntervalSince1970 - pendingForegroundSyncStartedAt) < 6.0 {
            let syncId = pendingForegroundSyncId
            let retryJs = "window.__nnNativeBgResumeForeground&&window.__nnNativeBgResumeForeground(\(target), \(pendingForegroundSyncWasPlaying ? "true" : "false"), \(pendingForegroundSyncRate), \(syncId));"
            mediaWebView?.evaluateJavaScript(retryJs)
        }
        if activeWorkspace == .cloud && CloudVaultLockManager.shared.needsAuthentication() {
            cloudWebView.isHidden = true
            CloudVaultLockManager.shared.authenticateForCloud(from: self) { [weak self] ok in
                guard let self = self else { return }
                self.removeCloudPrivacyShield()
                if ok {
                    self.cloudWebView.isHidden = false
                } else {
                    self.switchWorkspace(.media)
                }
            }
        } else {
            removeCloudPrivacyShield()
        }
    }

    private func showCloudPrivacyShield() {
        guard cloudPrivacyShield == nil else { return }
        let shield = CloudVaultLockManager.shared.makePrivacyShieldView(frame: view.bounds)
        view.addSubview(shield)
        cloudPrivacyShield = shield
    }

    private func removeCloudPrivacyShield() {
        cloudPrivacyShield?.removeFromSuperview()
        cloudPrivacyShield = nil
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        for (i, tab) in tabs.enumerated() where i != activeTabIdx {
            tab.thumbnail = nil
        }
    }

    private func ensurePlaybackAudioSession(force: Bool = false) {
        if audioSessionPrepared && !force { return }
        do {
            let s = AVAudioSession.sharedInstance()
            if s.category != .playback || s.mode != .default || !s.categoryOptions.isEmpty {
                try s.setCategory(.playback, mode: .default, options: [])
            }
            try s.setActive(true)
            audioSessionPrepared = true
        } catch {
            // Keep running even if OS temporarily rejects activation
        }
    }

    private func pauseAllActivePlayersForRouteOrInterruption() {
        currentMediaWantPlay = false
        currentMediaPlaying = false
        if NNNativeAudioEngine.shared.isActive {
            NNNativeAudioEngine.shared.pause()
        }
        if let nv = nativeVideoView, nv.isActive {
            nv.pause()
        }
        if bgAudioActive, let p = bgAudioPlayer {
            p.pause()
        }
        let js = "(function(){try{if(typeof window.__nnRemoteCmd==='function')window.__nnRemoteCmd('pause');document.querySelectorAll('audio,video').forEach(function(m){try{m.pause();}catch(_){}});}catch(_){}})();"
        mediaWebView?.evaluateJavaScript(js, completionHandler: nil)
        updateNowPlayingCenter()
    }

    @objc private func handleGlobalAudioRouteChange(_ note: Notification) {
        guard let info = note.userInfo,
              let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw),
              reason == .oldDeviceUnavailable else { return }
        DispatchQueue.main.async { [weak self] in
            self?.pauseAllActivePlayersForRouteOrInterruption()
        }
    }

    @objc private func handleAudioInterruptionBegan(_ note: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.wasPlayingBeforeInterruption = NNNativeAudioEngine.shared.isPlaying
                || self.currentMediaPlaying
                || self.currentMediaWantPlay
                || (self.bgAudioPlayer?.timeControlStatus == .playing)
            if self.wasPlayingBeforeInterruption {
                self.pauseAllActivePlayersForRouteOrInterruption()
            }
        }
    }

    @objc private func handleAudioInterruptionEnded(_ note: Notification) {
        let shouldResume = (note.userInfo?["shouldResume"] as? Bool) ?? false
        guard shouldResume && wasPlayingBeforeInterruption else {
            wasPlayingBeforeInterruption = false
            return
        }
        wasPlayingBeforeInterruption = false
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if NNNativeAudioEngine.shared.isActive {
                NNNativeAudioEngine.shared.resume()
                return
            }
            if let nv = self.nativeVideoView, nv.isActive {
                if self.currentMediaWantPlay || self.currentMediaPlaying {
                    nv.play()
                    self.currentMediaPlaying = true
                    self.updateNowPlayingCenter()
                }
                return
            }
            self.ensurePlaybackAudioSession(force: true)
            if self.bgAudioActive, let p = self.bgAudioPlayer {
                p.play()
                let spd = max(0.5, min(2.0, self.currentMediaRate))
                if abs(spd - 1.0) > 0.05 { p.rate = spd }
                self.currentMediaPlaying = true
                self.updateNowPlayingCenter()
            } else if self.currentMediaPlaying {
                self.mediaWebView?.evaluateJavaScript("window.__nnRemoteCmd&&window.__nnRemoteCmd('play');")
            }
        }
    }

    @objc private func appDidEnterBackground() {
        persistOpenTabs()
        NNNativeAudioEngine.shared.setAppBackgrounded(true)
        let hasActiveMedia = NNNativeAudioEngine.shared.isActive
            || (nativeVideoView?.isActive == true)
            || bgAudioActive
            || currentMediaPlaying
            || currentMediaWantPlay
        if hasActiveMedia {
            acquireMediaBackgroundTask(seconds: 24.0)
        }
        // Always suspend WebView UI animations, timers & SSE immediately when locked to prevent WKWebView thermal drain!
        mediaWebView?.evaluateJavaScript("window.__nnOnAppBackground&&window.__nnOnAppBackground();")
        if NNNativeAudioEngine.shared.isActive {
            mediaWebView?.evaluateJavaScript("window.__nnFinalizeVideoTeardownForLock&&window.__nnFinalizeVideoTeardownForLock();")
            NNNativeAudioEngine.shared.ensureRunningForBackground()
        } else if let nv = nativeVideoView, nv.isActive {
            if !nv.shouldPreserveLayerForPip() {
                nv.detachLayerForBackground()
            }
            updateNowPlayingCenter(force: true)
        } else if bgAudioActive {
            ensurePlaybackAudioSession(force: false)
            if let p = bgAudioPlayer, currentMediaWantPlay, p.timeControlStatus == .paused {
                p.play()
                if abs(currentMediaRate - 1.0) > 0.05 { p.rate = currentMediaRate }
            }
            updateNowPlayingCenter(force: true)
        } else if (currentMediaPlaying || currentMediaWantPlay) && (!currentMediaAudioUrl.isEmpty || !currentMediaFallbackAudioUrl.isEmpty) {
            handoffToNativeBgAudioIfNeeded()
        }
    }

    @objc private func appWillEnterForeground() {
        NNNativeAudioEngine.shared.setAppBackgrounded(false)
        if NNNativeAudioEngine.shared.isActive {
            // Push atomic live snapshot (pos + playing + title/artist/artwork) synchronously BEFORE __nnOnAppForeground
            let snap = NNNativeAudioEngine.shared.currentSnapshotEvent()
            if let data = try? JSONSerialization.data(withJSONObject: snap),
               let json = String(data: data, encoding: .utf8) {
                mediaWebView?.evaluateJavaScript("window.__nnNativeAudioEvent&&window.__nnNativeAudioEvent(\(json));")
            }
            mediaWebView?.evaluateJavaScript("window.__nnOnAppForeground&&window.__nnOnAppForeground();")
            return
        }
        if let nv = nativeVideoView, nv.isActive {
            nv.reattachLayerForForeground()
            mediaWebView?.evaluateJavaScript("window.__nnOnAppForeground&&window.__nnOnAppForeground();")
            return
        }
        if bgAudioActive, let player = bgAudioPlayer {
            let pos = effectiveCurrentMediaPosition()
            let wasPlaying = currentMediaWantPlay || player.rate > 0 || player.timeControlStatus == .playing || player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            let rateNow = currentMediaRate
            stopNativeBgAudio()
            bgAudioRetryCount = 0
            pendingForegroundSyncId += 1
            let syncId = pendingForegroundSyncId
            currentMediaPosition = pos
            currentMediaPositionUpdatedAt = Date().timeIntervalSince1970
            currentMediaPlaying = wasPlaying
            pendingForegroundSyncTarget = pos
            pendingForegroundSyncStartedAt = Date().timeIntervalSince1970
            pendingForegroundSyncWasPlaying = wasPlaying
            pendingForegroundSyncRate = rateNow
            let sendResume: () -> Void = { [weak self] in
                guard let self = self,
                      !self.bgAudioActive,
                      self.pendingForegroundSyncId == syncId,
                      let target = self.pendingForegroundSyncTarget else { return }
                let now = Date().timeIntervalSince1970
                if now - self.pendingForegroundSyncStartedAt < 8.0 {
                    let retryJs = "window.__nnNativeBgResumeForeground&&window.__nnNativeBgResumeForeground(\(target), \(self.pendingForegroundSyncWasPlaying ? "true" : "false"), \(self.pendingForegroundSyncRate), \(syncId));"
                    self.mediaWebView?.evaluateJavaScript(retryJs)
                }
            }
            sendResume()
            // Re-assert across WKWebView unlock wake-up windows until JS explicitly confirms landing on target
            for delay in [0.35, 0.9, 1.6] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: sendResume)
            }
            updateNowPlayingCenter()
        } else {
            mediaWebView?.evaluateJavaScript("window.__nnOnAppForeground&&window.__nnOnAppForeground();")
        }
    }

    private func setupRemoteMediaCommands() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        let rcc = MPRemoteCommandCenter.shared()
        rcc.playCommand.isEnabled = true
        rcc.playCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if NNNativeAudioEngine.shared.isActive {
                NNNativeAudioEngine.shared.resume()
                return .success
            }
            self.currentMediaWantPlay = true
            self.currentMediaPlaying = true
            self.ensurePlaybackAudioSession(force: true)
            if let nv = self.nativeVideoView, nv.isActive {
                nv.play()
                self.updateNowPlayingCenter()
            } else if self.bgAudioActive, let p = self.bgAudioPlayer {
                p.play()
                let spd = max(0.5, min(2.0, self.currentMediaRate))
                if abs(spd - 1.0) > 0.05 { p.rate = spd }
                self.updateNowPlayingCenter()
            } else {
                self.mediaWebView?.evaluateJavaScript("window.__nnRemoteCmd&&window.__nnRemoteCmd('play');")
            }
            return .success
        }
        rcc.pauseCommand.isEnabled = true
        rcc.pauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if NNNativeAudioEngine.shared.isActive {
                NNNativeAudioEngine.shared.pause()
                return .success
            }
            self.currentMediaWantPlay = false
            self.currentMediaPlaying = false
            if let nv = self.nativeVideoView, nv.isActive {
                nv.pause()
                self.updateNowPlayingCenter()
            } else if self.bgAudioActive, let p = self.bgAudioPlayer {
                p.pause()
                self.updateNowPlayingCenter()
            } else {
                self.mediaWebView?.evaluateJavaScript("window.__nnRemoteCmd&&window.__nnRemoteCmd('pause');")
            }
            return .success
        }
        rcc.togglePlayPauseCommand.isEnabled = true
        rcc.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if NNNativeAudioEngine.shared.isActive {
                if NNNativeAudioEngine.shared.isPlaying {
                    NNNativeAudioEngine.shared.pause()
                } else {
                    NNNativeAudioEngine.shared.resume()
                }
                return .success
            }
            if let nv = self.nativeVideoView, nv.isActive {
                if nv.isPlaying {
                    nv.pause()
                    self.currentMediaPlaying = false
                    self.currentMediaWantPlay = false
                } else {
                    self.ensurePlaybackAudioSession(force: true)
                    nv.play()
                    self.currentMediaPlaying = true
                    self.currentMediaWantPlay = true
                }
                self.updateNowPlayingCenter()
                return .success
            }
            if self.bgAudioActive, let p = self.bgAudioPlayer {
                if p.rate > 0 {
                    p.pause()
                    self.currentMediaPlaying = false
                    self.currentMediaWantPlay = false
                } else {
                    self.ensurePlaybackAudioSession(force: true)
                    p.play()
                    let spd = max(0.5, min(2.0, self.currentMediaRate))
                    if abs(spd - 1.0) > 0.05 { p.rate = spd }
                    self.currentMediaPlaying = true
                    self.currentMediaWantPlay = true
                }
                self.updateNowPlayingCenter()
            } else {
                self.mediaWebView?.evaluateJavaScript("window.__nnRemoteCmd&&window.__nnRemoteCmd('toggle');")
            }
            return .success
        }
        // Lock Screen layout: clean [|<< Previous]  [Play/Pause]  [>>| Next] + seekable Timeline + AirPlay.
        // Disable ±10s skip, Repeat, and auxiliary buttons to keep controls clean & conflict-free.
        rcc.skipForwardCommand.removeTarget(nil)
        rcc.skipForwardCommand.isEnabled = false
        rcc.skipBackwardCommand.removeTarget(nil)
        rcc.skipBackwardCommand.isEnabled = false
        rcc.changeRepeatModeCommand.removeTarget(nil)
        rcc.changeRepeatModeCommand.isEnabled = false
        rcc.likeCommand.isEnabled = false
        rcc.dislikeCommand.isEnabled = false
        rcc.bookmarkCommand.isEnabled = false
        rcc.changeShuffleModeCommand.isEnabled = false

        rcc.nextTrackCommand.isEnabled = true
        rcc.nextTrackCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            self.ensurePlaybackAudioSession(force: false)
            self.beginShortRemoteBgTask(name: "NNMediaNextTrack")
            if NNCarPlayBridge.shared.hasActiveCarPlayQueue, NNCarPlayBridge.shared.onRemoteNext?() == true {
                return .success
            }
            if NNNativeAudioEngine.shared.isActive {
                self.mediaWebView?.evaluateJavaScript("window.__nnRemoteCmd&&window.__nnRemoteCmd('next');")
                return .success
            }
            if self.bgAudioActive {
                self.handleNativeBgTrackEnded(ignoreRepeatOne: true)
            } else {
                self.mediaWebView?.evaluateJavaScript("window.__nnRemoteCmd&&window.__nnRemoteCmd('next');")
            }
            return .success
        }
        rcc.previousTrackCommand.isEnabled = true
        rcc.previousTrackCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            self.ensurePlaybackAudioSession(force: false)
            self.beginShortRemoteBgTask(name: "NNMediaPrevTrack")
            if NNCarPlayBridge.shared.hasActiveCarPlayQueue, NNCarPlayBridge.shared.onRemotePrev?() == true {
                return .success
            }
            if NNNativeAudioEngine.shared.isActive {
                self.mediaWebView?.evaluateJavaScript("window.__nnRemoteCmd&&window.__nnRemoteCmd('prev');")
                return .success
            }
            if self.bgAudioActive {
                if self.effectiveCurrentMediaPosition() > 4.0, let p = self.bgAudioPlayer {
                    self.seekBgAudio(player: p, to: 0)
                } else {
                    self.stopNativeBgAudio()
                    self.mediaWebView?.evaluateJavaScript("window.__nnRemoteCmd&&window.__nnRemoteCmd('prev');")
                }
            } else {
                self.mediaWebView?.evaluateJavaScript("window.__nnRemoteCmd&&window.__nnRemoteCmd('prev');")
            }
            return .success
        }
        rcc.changePlaybackPositionCommand.isEnabled = true
        rcc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self = self, let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self.beginShortRemoteBgTask(name: "NNMediaSeek")
            if NNNativeAudioEngine.shared.isActive {
                NNNativeAudioEngine.shared.seek(to: posEvent.positionTime)
                return .success
            }
            let target = self.clampMediaPosition(posEvent.positionTime)
            if let nv = self.nativeVideoView, nv.isActive {
                nv.seek(to: target)
                self.currentMediaPosition = target
                self.currentMediaPositionUpdatedAt = Date().timeIntervalSince1970
                self.updateNowPlayingCenter(force: true)
                return .success
            }
            if self.bgAudioActive, let p = self.bgAudioPlayer {
                self.seekBgAudio(player: p, to: target)
            } else {
                self.currentMediaPosition = target
                self.currentMediaPositionUpdatedAt = Date().timeIntervalSince1970
                self.updateNowPlayingCenter(force: true)
                self.mediaWebView?.evaluateJavaScript("window.__nnRemoteCmd&&window.__nnRemoteCmd('seekTo', \(target));")
            }
            return .success
        }
    }

    private func applyRepeatMode(_ mode: String, notifyWeb: Bool) {
        let safe = (mode == "one" || mode == "all") ? mode : "off"
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.currentLoopMode = safe
            NNNativeAudioEngine.shared.setLoopMode(safe)
            if notifyWeb {
                self.mediaWebView?.evaluateJavaScript("window.__nnRemoteCmd&&window.__nnRemoteCmd('setRepeat','\(safe)');")
            }
        }
    }

    private func beginShortRemoteBgTask(name: String) {
        if bgTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskId)
            bgTaskId = .invalid
        }
        bgTaskId = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            if let self = self, self.bgTaskId != .invalid {
                UIApplication.shared.endBackgroundTask(self.bgTaskId)
                self.bgTaskId = .invalid
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.0) { [weak self] in
            if let self = self, self.bgTaskId != .invalid {
                UIApplication.shared.endBackgroundTask(self.bgTaskId)
                self.bgTaskId = .invalid
            }
        }
    }

    private func seekBgAudio(player: AVPlayer, to target: Double) {
        let clamped = clampMediaPosition(target)
        bgAudioSeekTarget = clamped
        bgAudioSeekStartedAt = Date().timeIntervalSince1970
        currentMediaPosition = clamped
        currentMediaPositionUpdatedAt = bgAudioSeekStartedAt
        updateNowPlayingCenter(force: true)
        let tol = CMTime(seconds: 0.1, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: tol, toleranceAfter: tol) { [weak self, weak player] _ in
            guard let self = self, self.bgAudioActive, let p = player else { return }
            let actual = CMTimeGetSeconds(p.currentTime())
            self.bgAudioSeekTarget = nil
            if actual.isFinite && actual >= 0 {
                self.currentMediaPosition = self.clampMediaPosition(actual)
                self.currentMediaPositionUpdatedAt = Date().timeIntervalSince1970
            }
            self.updateNowPlayingCenter(force: true)
        }
    }

    private func retryNativeBgAudioWithFallback() {
        let canUseFallback = !bgAudioUsedFallback && !currentMediaFallbackAudioUrl.isEmpty && currentMediaFallbackAudioUrl != currentMediaAudioUrl
        let nextUrl: String
        let nextIsFallback: Bool
        if canUseFallback {
            bgAudioUsedFallback = true
            nextUrl = currentMediaFallbackAudioUrl
            nextIsFallback = true
        } else if bgAudioRetryCount < 2 {
            bgAudioRetryCount += 1
            nextUrl = bgAudioUsedFallback && !currentMediaFallbackAudioUrl.isEmpty ? currentMediaFallbackAudioUrl : currentMediaAudioUrl
            nextIsFallback = bgAudioUsedFallback
        } else {
            return
        }
        guard !nextUrl.isEmpty else { return }
        let resumeAt = currentMediaPosition
        let retryRate = currentMediaRate
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, self.bgAudioActive, self.currentMediaWantPlay else { return }
            self.startNativeBgAudio(urlStr: nextUrl, position: resumeAt, rate: retryRate, isFallback: nextIsFallback)
        }
    }

    private func prewarmBundledStaticCache() {
        let bundledVersion = "20261230m"
        let items: [(String, String, String)] = [
            ("app.min", "js", "https://sys.id.vn/app.min.js?v=\(bundledVersion)"),
            ("styles.min", "css", "https://sys.id.vn/styles.min.css?v=\(bundledVersion)"),
            ("nn-brand-splash", "js", "https://sys.id.vn/nn-brand-splash.js?v=20261228b"),
            ("nn_brand_sonic", "m4a", "https://sys.id.vn/nn_brand_sonic.m4a?v=20261227a"),
            ("hls.min", "js", "https://sys.id.vn/vendor/hls.min.js?v=1"),
            ("hls.min", "js", "https://sys.id.vn/vendor/hls.min.js"),
            ("qrcode.min", "js", "https://sys.id.vn/vendor/qrcode.min.js"),
            ("manifest", "json", "https://sys.id.vn/manifest.json"),
            ("icon-96", "webp", "https://sys.id.vn/icons/icon-96.webp?v=1"),
            ("icon-96", "png", "https://sys.id.vn/icons/icon-96.png?v=1"),
            ("icon-192", "png", "https://sys.id.vn/icons/icon-192.png"),
            ("icon-512", "png", "https://sys.id.vn/icons/icon-512.png?v=2")
        ]
        DispatchQueue.global(qos: .utility).async {
            for (name, ext, urlStr) in items {
                guard let url = URL(string: urlStr) else { continue }
                let req = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 5)
                if URLCache.shared.cachedResponse(for: req) != nil { continue }
                let fileUrl = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "LocalStatic")
                    ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "LocalStatic/vendor")
                    ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "LocalStatic/icons")
                    ?? Bundle.main.url(forResource: name, withExtension: ext)
                guard let local = fileUrl, let data = try? Data(contentsOf: local) else { continue }
                let mime: String
                switch ext {
                case "js": mime = "application/javascript; charset=utf-8"
                case "css": mime = "text/css; charset=utf-8"
                case "json": mime = "application/json; charset=utf-8"
                case "webp": mime = "image/webp"
                case "m4a": mime = "audio/mp4"
                default: mime = "image/png"
                }
                let isVersioned = urlStr.contains("?v=")
                let hdrs = [
                    "Content-Type": mime,
                    "Cache-Control": isVersioned ? "public, max-age=31536000, immutable" : "public, max-age=86400",
                    "Content-Length": "\(data.count)"
                ]
                if let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: hdrs) {
                    URLCache.shared.storeCachedResponse(CachedURLResponse(response: resp, data: data), for: req)
                }
            }
        }
    }

    private func setupNativeAudioEngineCallbacks() {
        NNNativeAudioEngine.shared.onAudioEvent = { [weak self] evt in
            guard let self = self else { return }
            let evType = (evt["type"] as? String) ?? ""
            DispatchQueue.main.async {
                if self.outageInProgress, evType == "ended", !self.outageOfflineTracks.isEmpty {
                    self.outagePlayNextOfflineTapped()
                }
                // Never wake WKWebView/WebContent in background for periodic "state" ticks!
                if UIApplication.shared.applicationState == .background && evType == "state" {
                    return
                }
                // Keep iOS awake during background track transitions (`ended` / `error`) so WKWebView JS can load the next track!
                if evType == "ended" || evType == "error" {
                    if self.transitionBgTaskId != .invalid {
                        UIApplication.shared.endBackgroundTask(self.transitionBgTaskId)
                        self.transitionBgTaskId = .invalid
                    }
                    let task = UIApplication.shared.beginBackgroundTask(withName: "nn-track-transition") { [weak self] in
                        guard let self = self else { return }
                        if self.transitionBgTaskId != .invalid {
                            UIApplication.shared.endBackgroundTask(self.transitionBgTaskId)
                            self.transitionBgTaskId = .invalid
                        }
                    }
                    self.transitionBgTaskId = task
                    DispatchQueue.main.asyncAfter(deadline: .now() + 20.0) { [weak self] in
                        guard let self = self, self.transitionBgTaskId == task, task != .invalid else { return }
                        UIApplication.shared.endBackgroundTask(task)
                        self.transitionBgTaskId = .invalid
                    }
                }
                guard let data = try? JSONSerialization.data(withJSONObject: evt),
                      let json = String(data: data, encoding: .utf8) else { return }
                self.mediaWebView?.evaluateJavaScript("window.__nnNativeAudioEvent&&window.__nnNativeAudioEvent(\(json));")
            }
        }
        NNNativeAudioEngine.shared.onOfflineEvent = { [weak self] evt in
            guard let self = self,
                  let data = try? JSONSerialization.data(withJSONObject: evt),
                  let json = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async {
                self.mediaWebView?.evaluateJavaScript("window.__nnNativeOfflineEvent&&window.__nnNativeOfflineEvent(\(json));")
            }
        }
    }

    private func handleNativeOfflineMusicMessage(_ dict: [String: Any]) {
        let action = (dict["action"] as? String) ?? ""
        let videoId = (dict["videoId"] as? String) ?? ""
        if let pt = dict["passToken"] as? String, !pt.isEmpty {
            currentMediaPassToken = pt
        }
        if action == "list" {
            let list = NNNativeAudioEngine.shared.listOfflineMetadata()
            if let data = try? JSONSerialization.data(withJSONObject: list),
               let json = String(data: data, encoding: .utf8) {
                mediaWebView?.evaluateJavaScript("window.__nnNativeOfflineList&&window.__nnNativeOfflineList(\(json));")
            }
            return
        }
        if action == "delete" {
            NNNativeAudioEngine.shared.deleteOffline(videoId: videoId)
            return
        }
        if action == "cancel" {
            NNNativeAudioEngine.shared.cancelOffline(videoId: videoId)
            return
        }
        if action == "export" {
            let reqExt = ((dict["ext"] as? String) ?? "m4a").lowercased() == "flac" ? "flac" : "m4a"
            let rawTitle = ((dict["title"] as? String) ?? videoId)
                .components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>"))
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let customName = (dict["fileName"] as? String)?
                .components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>"))
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let fileName = !customName.isEmpty ? customName : ((rawTitle.isEmpty ? videoId : String(rawTitle.prefix(48))) + "." + reqExt)
            let presentShare: (URL) -> Void = { [weak self] sourceUrl in
                guard let self = self else { return }
                let tmpUrl = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
                try? FileManager.default.removeItem(at: tmpUrl)
                do {
                    try FileManager.default.copyItem(at: sourceUrl, to: tmpUrl)
                } catch {
                    DispatchQueue.main.async { self.showShieldToast("Không thể chuẩn bị tệp nhạc") }
                    return
                }
                DispatchQueue.main.async {
                    let avc = UIActivityViewController(activityItems: [tmpUrl], applicationActivities: nil)
                    if let pop = avc.popoverPresentationController {
                        pop.sourceView = self.view
                        pop.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.maxY - 80, width: 1, height: 1)
                    }
                    self.present(avc, animated: true)
                }
            }
            let urlStr = (dict["url"] as? String) ?? "https://sys.id.vn/api/music/download/\(videoId)?dl=1"
            let runExportDownload = { [weak self] in
                guard let self = self, let reqUrl = URL(string: urlStr) else { return }
                var req = URLRequest(url: reqUrl, timeoutInterval: 90)
                req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                if !self.cachedSysCookies.isEmpty { req.setValue(self.cachedSysCookies, forHTTPHeaderField: "Cookie") }
                if !self.currentMediaPassToken.isEmpty { req.setValue(self.currentMediaPassToken, forHTTPHeaderField: "x-access-pass") }
                URLSession.shared.downloadTask(with: req) { [weak self] tmp, resp, err in
                    guard err == nil, let tmp = tmp,
                          let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                        DispatchQueue.main.async {
                            self?.showShieldToast("Tải tệp nhạc thất bại, vui lòng thử lại")
                        }
                        return
                    }
                    presentShare(tmp)
                }.resume()
            }
            if !hasValidSysAuthCookies() {
                syncCookiesCache { DispatchQueue.main.async { runExportDownload() } }
            } else {
                runExportDownload()
            }
            return
        }
        if action == "download" {
            let startDownload = { [weak self] in
                guard let self = self else { return }
                NNNativeAudioEngine.shared.updateAuthContext(
                    cookiesHeader: self.cachedSysCookies,
                    httpCookies: self.cachedSysHTTPCookies,
                    passToken: self.currentMediaPassToken
                )
                NNNativeAudioEngine.shared.downloadOffline(dict)
            }
            if !hasValidSysAuthCookies() {
                syncCookiesCache { DispatchQueue.main.async { startDownload() } }
            } else {
                startDownload()
            }
        }
    }

    private func hasValidSysAuthCookies() -> Bool {
        return !cachedSysCookies.isEmpty && cachedSysCookies.contains("nn_session=")
    }

    private func handleNativeAudioMessage(_ dict: [String: Any]) {
        // Dispatch immediately off the WKScriptMessageHandler IPC stack so WebKit touch handlers return in <0.1ms!
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let action = (dict["action"] as? String) ?? ""
            if let pt = dict["passToken"] as? String, !pt.isEmpty {
                self.currentMediaPassToken = pt
            }
            switch action {
            case "play":
                self.stopNativeBgAudio()
                let startPlay = { [weak self] in
                    guard let self = self else { return }
                    NNNativeAudioEngine.shared.updateAuthContext(
                        cookiesHeader: self.cachedSysCookies,
                        httpCookies: self.cachedSysHTTPCookies,
                        passToken: self.currentMediaPassToken
                    )
                    NNCarPlayBridge.shared.hasActiveCarPlayQueue = false
                    NNNativeAudioEngine.shared.playTrack(dict)
                }
                if !self.hasValidSysAuthCookies() {
                    self.syncCookiesCache { DispatchQueue.main.async { startPlay() } }
                } else {
                    startPlay()
                }
            case "pause":
                NNNativeAudioEngine.shared.pause()
            case "resume":
                NNNativeAudioEngine.shared.resume()
            case "seek":
                let pos = (dict["position"] as? Double) ?? 0
                NNNativeAudioEngine.shared.seek(to: pos)
            case "setRate":
                let rate = Float((dict["rate"] as? Double) ?? 1.0)
                NNNativeAudioEngine.shared.setRate(rate)
            case "setDac":
                if !self.hasValidSysAuthCookies() {
                    self.syncCookiesCache { [weak self] in
                        guard let self = self else { return }
                        NNNativeAudioEngine.shared.updateAuthContext(
                            cookiesHeader: self.cachedSysCookies,
                            httpCookies: self.cachedSysHTTPCookies,
                            passToken: self.currentMediaPassToken
                        )
                    }
                } else {
                    NNNativeAudioEngine.shared.updateAuthContext(
                        cookiesHeader: self.cachedSysCookies,
                        httpCookies: self.cachedSysHTTPCookies,
                        passToken: self.currentMediaPassToken
                    )
                }
                NNNativeAudioEngine.shared.setDac(dict)
            case "preload":
                let vid = (dict["videoId"] as? String) ?? ""
                let urlStr = (dict["url"] as? String) ?? ""
                NNNativeAudioEngine.shared.updateAuthContext(
                    cookiesHeader: self.cachedSysCookies,
                    httpCookies: self.cachedSysHTTPCookies,
                    passToken: self.currentMediaPassToken
                )
                NNNativeAudioEngine.shared.preloadTrack(videoId: vid, urlStr: urlStr)
            case "setLoopMode":
                let mode = (dict["loopMode"] as? String) ?? "off"
                self.applyRepeatMode(mode, notifyWeb: false)
            case "stop":
                NNNativeAudioEngine.shared.stop()
            default:
                break
            }
        }
    }

    private func startNativeBgAudio(urlStr: String, position: Double, rate: Float, isFallback: Bool = false) {
        let localFile = NNNativeAudioEngine.shared.localFileURL(for: currentMediaVideoId)
        let useLocalFile = localFile.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        guard let url = useLocalFile ? localFile : URL(string: urlStr) else { return }
        stopNativeBgAudio()
        ensurePlaybackAudioSession(force: true)

        let asset: AVURLAsset
        if useLocalFile {
            asset = AVURLAsset(url: url)
        } else {
            for c in cachedSysHTTPCookies {
                HTTPCookieStorage.shared.setCookie(c)
            }
            var hdrs: [String: String] = [
                "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15"
            ]
            // CRITICAL: AVURLAssetHTTPCookiesKey does NOT reliably forward HttpOnly nn_session cookies on iOS 16-18!
            // Always pass Cookie header explicitly so /api/stream & /api/hls NEVER return 403 GOOGLE_VERIFY_REQUIRED!
            if !cachedSysCookies.isEmpty {
                hdrs["Cookie"] = cachedSysCookies
            }
            if !currentMediaPassToken.isEmpty {
                hdrs["x-access-pass"] = currentMediaPassToken
            }
            asset = AVURLAsset(url: url, options: [
                AVURLAssetHTTPCookiesKey: cachedSysHTTPCookies,
                "AVURLAssetHTTPHeaderFieldsKey": hdrs
            ])
        }
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 20
        item.audioTimePitchAlgorithm = .spectral
        let player = AVPlayer(playerItem: item)
        player.isMuted = false
        player.volume = 1.0
        // CRITICAL: Must be true so AVPlayer NEVER fakes .playing / ticks Lock-Screen timeline silently before buffering!
        player.automaticallyWaitsToMinimizeStalling = true
        player.allowsExternalPlayback = true
        bgAudioPlayer = player
        bgAudioActive = true
        bgAudioUsedFallback = isFallback
        bgAudioStartedAt = Date().timeIntervalSince1970
        currentMediaPlaying = true

        let targetRate = max(0.5, min(2.0, rate))
        var didStartPlayback = false
        let startAtRate = { [weak self, weak player] in
            guard let self = self, self.bgAudioActive, let player = player, player === self.bgAudioPlayer else { return }
            didStartPlayback = true
            player.play()
            if abs(targetRate - 1.0) > 0.05 {
                player.rate = targetRate
            }
        }
        if position > 0.2 {
            let clamped = clampMediaPosition(position)
            bgAudioSeekTarget = clamped
            bgAudioSeekStartedAt = Date().timeIntervalSince1970
            currentMediaPosition = clamped
            currentMediaPositionUpdatedAt = bgAudioSeekStartedAt
            let tol = CMTime(seconds: 0.05, preferredTimescale: 600)
            player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: tol, toleranceAfter: tol) { [weak self, weak player] finished in
                guard let self = self, self.bgAudioActive, let p = player, p === self.bgAudioPlayer else { return }
                if finished {
                    self.bgAudioSeekTarget = nil
                    let actual = CMTimeGetSeconds(p.currentTime())
                    if actual.isFinite && (actual > 0.05 || clamped <= 0.5) {
                        self.currentMediaPosition = self.clampMediaPosition(actual)
                        self.currentMediaPositionUpdatedAt = Date().timeIntervalSince1970
                    }
                }
                startAtRate()
                self.updateNowPlayingCenter()
            }
            // Fallback start only if seek completion hangs on a slow HLS server
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self, weak player] in
                guard let self = self, self.bgAudioActive, !didStartPlayback, let p = player, p === self.bgAudioPlayer else { return }
                startAtRate()
            }
        } else {
            bgAudioSeekTarget = nil
            currentMediaPosition = 0
            currentMediaPositionUpdatedAt = Date().timeIntervalSince1970
            startAtRate()
        }

        bgAudioTimeControlObs = player.observe(\.timeControlStatus, options: [.new]) { [weak self, weak player] _, _ in
            guard let self = self, self.bgAudioActive, let p = player else { return }
            DispatchQueue.main.async {
                if p.timeControlStatus == .playing {
                    // Pause WKWebView immediately the instant native AVPlayer outputs audio (0ms overlap!)
                    self.mediaWebView?.evaluateJavaScript("window.__nnPauseForNativeBg&&window.__nnPauseForNativeBg();")
                    let sec = CMTimeGetSeconds(p.currentTime())
                    if sec.isFinite && sec >= 0 && self.bgAudioSeekTarget == nil && !(sec <= 0.05 && self.currentMediaPosition > 0.5) {
                        self.currentMediaPosition = self.clampMediaPosition(sec)
                        self.currentMediaPositionUpdatedAt = Date().timeIntervalSince1970
                    }
                    self.currentMediaPlaying = true
                }
                self.updateNowPlayingCenter()
            }
        }

        bgAudioStatusObs = item.observe(\.status, options: [.new]) { [weak self] itm, _ in
            guard let self = self, self.bgAudioActive else { return }
            DispatchQueue.main.async {
                if itm.status == .failed {
                    self.retryNativeBgAudioWithFallback()
                } else if itm.status == .readyToPlay && self.currentMediaWantPlay && self.bgAudioSeekTarget == nil {
                    startAtRate()
                    self.updateNowPlayingCenter()
                }
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        bgAudioTimeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] t in
            guard let self = self, self.bgAudioActive else { return }
            let now = Date().timeIntervalSince1970
            let sec = CMTimeGetSeconds(t)
            if sec.isFinite && sec >= 0 {
                if let target = self.bgAudioSeekTarget {
                    if abs(sec - target) <= 0.6 || (now - self.bgAudioSeekStartedAt) >= 3.5 {
                        self.bgAudioSeekTarget = nil
                        if !(sec <= 0.05 && target > 0.5) {
                            self.currentMediaPosition = self.clampMediaPosition(sec)
                            self.currentMediaPositionUpdatedAt = now
                        }
                    }
                } else if !(sec <= 0.05 && self.currentMediaPosition > 0.5) {
                    self.currentMediaPosition = self.clampMediaPosition(sec)
                    self.currentMediaPositionUpdatedAt = now
                }
            }
            if let durItem = player.currentItem {
                let d = CMTimeGetSeconds(durItem.duration)
                if d.isFinite && d > 0 { self.currentMediaDuration = d }
            }
            let elapsedSinceStart = now - self.bgAudioStartedAt
            if player.timeControlStatus == .playing {
                self.bgAudioRetryCount = 0
                self.currentMediaPlaying = true
            } else if player.timeControlStatus == .paused && elapsedSinceStart > 3.0 && player.currentItem?.status == .readyToPlay && !self.currentMediaWantPlay {
                self.currentMediaPlaying = false
            }
            self.updateNowPlayingCenter()
        }
        bgAudioEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.handleNativeBgTrackEnded()
        }
        bgAudioFailObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.retryNativeBgAudioWithFallback()
        }
        updateNowPlayingCenter()
    }

    private func handleNativeBgTrackEnded(ignoreRepeatOne: Bool = false) {
        if !ignoreRepeatOne && currentLoopMode == "one", let p = bgAudioPlayer {
            bgAudioSeekTarget = 0
            bgAudioSeekStartedAt = Date().timeIntervalSince1970
            currentMediaPosition = 0
            currentMediaPositionUpdatedAt = bgAudioSeekStartedAt
            let tol = CMTime(seconds: 0.05, preferredTimescale: 600)
            p.seek(to: .zero, toleranceBefore: tol, toleranceAfter: tol) { [weak self, weak p] _ in
                guard let self = self, self.bgAudioActive, let pl = p else { return }
                self.ensurePlaybackAudioSession(force: true)
                pl.play()
                let spd = max(0.5, min(2.0, self.currentMediaRate))
                if abs(spd - 1.0) > 0.05 { pl.rate = spd }
                self.currentMediaPlaying = true
                self.bgAudioSeekTarget = nil
                self.updateNowPlayingCenter()
            }
            updateNowPlayingCenter()
            return
        }
        stopNativeBgAudio()
        beginShortRemoteBgTask(name: "NNMediaNextTrack")
        mediaWebView?.evaluateJavaScript("window.__nnNativeBgEnded&&window.__nnNativeBgEnded();")
    }

    private func stopNativeBgAudio() {
        bgAudioStatusObs?.invalidate()
        bgAudioStatusObs = nil
        bgAudioTimeControlObs?.invalidate()
        bgAudioTimeControlObs = nil
        bgAudioSeekTarget = nil
        if let obs = bgAudioTimeObserver, let p = bgAudioPlayer {
            p.removeTimeObserver(obs)
        }
        bgAudioTimeObserver = nil
        if let endObs = bgAudioEndObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        bgAudioEndObserver = nil
        if let failObs = bgAudioFailObserver {
            NotificationCenter.default.removeObserver(failObs)
        }
        bgAudioFailObserver = nil
        bgAudioPlayer?.pause()
        bgAudioPlayer?.replaceCurrentItem(with: nil)
        bgAudioPlayer = nil
        bgAudioActive = false
    }

    private func refreshArtworkIfNeeded(_ urlStr: String) {
        guard !urlStr.isEmpty, urlStr != currentMediaArtworkUrl, let u = URL(string: urlStr) else { return }
        currentMediaArtworkUrl = urlStr
        URLSession.shared.dataTask(with: u) { [weak self] data, _, _ in
            guard let self = self, let d = data, let img = UIImage(data: d) else { return }
            let art = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            DispatchQueue.main.async {
                if self.currentMediaArtworkUrl == urlStr {
                    self.currentMediaArtwork = art
                    self.updateNowPlayingCenter()
                }
            }
        }.resume()
    }

    private func updateNowPlayingCenter(force: Bool = false) {
        // CRITICAL LOCK-SCREEN FIX: Never let BrowserViewController's video state overwrite
        // MPNowPlayingInfoCenter to .paused while NNNativeAudioEngine is driving Music / Nhạc nền!
        if NNNativeAudioEngine.shared.isActive {
            NNNativeAudioEngine.shared.refreshNowPlaying()
            return
        }
        let livePos = effectiveCurrentMediaPosition()
        let effectiveRate: Double
        if bgAudioActive, let p = bgAudioPlayer {
            effectiveRate = (p.timeControlStatus == .playing && p.rate > 0) ? Double(p.rate) : 0.0
        } else {
            effectiveRate = currentMediaPlaying ? Double(currentMediaRate) : 0.0
        }
        // Throttle MPNowPlayingInfoCenter updates so SpringBoard smoothly interpolates elapsed time
        // and Lock Screen timeline scrubbing NEVER gets cancelled/reset by 2Hz-3Hz writes!
        let now = Date().timeIntervalSince1970
        let sig = "\(currentMediaVideoId)|\(currentMediaTitle)|\(currentMediaArtist)|\(currentMediaArtworkUrl)|\(Int(currentMediaDuration.rounded()))|\(effectiveRate)"
        let expectedElapsed: Double = (lastNowPlayingElapsed >= 0 && lastNowPlayingPushedAt > 0 && effectiveRate > 0)
            ? lastNowPlayingElapsed + (now - lastNowPlayingPushedAt) * effectiveRate
            : lastNowPlayingElapsed
        let drift = abs(livePos - expectedElapsed)
        if !force && sig == lastNowPlayingSig && drift < 2.2 {
            return
        }
        lastNowPlayingSig = sig
        lastNowPlayingElapsed = livePos
        lastNowPlayingPushedAt = now

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentMediaTitle,
            MPMediaItemPropertyArtist: currentMediaArtist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: livePos,
            MPNowPlayingInfoPropertyPlaybackRate: effectiveRate,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(currentMediaRate)
        ]
        if currentMediaDuration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = currentMediaDuration
            info[MPNowPlayingInfoPropertyIsLiveStream] = false
        }
        if let art = currentMediaArtwork {
            info[MPMediaItemPropertyArtwork] = art
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        if #available(iOS 13.0, *) {
            MPNowPlayingInfoCenter.default().playbackState = effectiveRate > 0 ? .playing : .paused
        }
    }

    private func compileAdBlockRules() {
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "vn.id.sys.nnweb.adblock.v4",
            encodedContentRuleList: AdBlockRules.contentRuleListJSON
        ) { [weak self] list, _ in
            guard let self = self, let list = list else { return }
            self.compiledRuleList = list
            if self.store.adblockEnabled {
                DispatchQueue.main.async {
                    for t in self.tabs {
                        t.webView.configuration.userContentController.add(list)
                    }
                }
            }
        }
    }

    private func syncCookiesCache(completion: @escaping () -> Void) {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            let now = Date()
            let sys = cookies.filter {
                $0.domain.contains("sys.id.vn")
                    && !$0.value.isEmpty
                    && ($0.expiresDate == nil || $0.expiresDate! > now)
            }
            var byName: [String: String] = [:]
            for c in sys where c.domain != ".sys.id.vn" && c.domain != "sys.id.vn" {
                byName[c.name] = c.value
            }
            for c in sys where c.domain == "sys.id.vn" {
                byName[c.name] = c.value
            }
            for c in sys where c.domain == ".sys.id.vn" {
                byName[c.name] = c.value
            }
            self?.cachedSysHTTPCookies = sys
            self?.cachedSysCookies = byName.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
            completion()
        }
    }

    private func verifyAccessSession(explicitPassToken: String? = nil, retryOnPostAuth: Bool = true) {
        syncCookiesCache { [weak self] in
            guard let self = self else { return }
            guard let url = URL(string: "\(self.sysBase)/api/access/status") else { return }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 8)
            req.httpShouldHandleCookies = false
            if !self.cachedSysCookies.isEmpty {
                req.setValue(self.cachedSysCookies, forHTTPHeaderField: "Cookie")
            }
            if let passTok = explicitPassToken?.trimmingCharacters(in: .whitespacesAndNewlines), !passTok.isEmpty {
                req.setValue(passTok, forHTTPHeaderField: "x-access-pass")
            }
            URLSession.shared.dataTask(with: req) { data, resp, _ in
                let httpCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let serverUnreachable = (data == nil) || (httpCode >= 500 && httpCode <= 599)
                var ok = false
                var email = ""
                var offlineCert = ""
                if !serverUnreachable,
                   let d = data,
                   let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    let authorized = (j["authorized"] as? Bool) == true
                    let gVerified = (j["googleVerified"] as? Bool) == true || (j["googleSignedIn"] as? Bool) == true
                    let blocked = (j["blocked"] as? Bool) == true
                    let revoked = (j["revoked"] as? Bool) == true
                    ok = authorized && gVerified && !blocked && !revoked
                    email = (j["email"] as? String)
                        ?? ((j["user"] as? [String: Any])?["email"] as? String)
                        ?? ""
                    offlineCert = (j["offlineCert"] as? String) ?? ""
                }
                DispatchQueue.main.async {
                    if ok {
                        self.usingEdgeMirrorShell = false
                        self.exitServerOutageMode()
                        if !email.isEmpty { self.store.activeEmail = email }
                        if !offlineCert.isEmpty {
                            UserDefaults.standard.set(offlineCert, forKey: self.edgeOfflineCertKey)
                        }
                        self.unlockBrowser()
                    } else if retryOnPostAuth,
                              let curUrl = self.authWebView?.url?.absoluteString,
                              curUrl.contains("auth_success=google") {
                        // Allow WKWebView cookie store a brief moment to commit Set-Cookie from 302
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                            self?.verifyAccessSession(explicitPassToken: explicitPassToken, retryOnPostAuth: false)
                        }
                    } else if serverUnreachable {
                        if self.lastNetworkOnline && self.hasStoredAuthorizedSession() {
                            self.launchZeroServerEdgeMirror()
                        } else {
                            self.enterServerOutageMode(reason: httpCode >= 500 ? "Máy chủ tạm gián đoạn (\(httpCode))" : "Không thể kết nối tới máy chủ N&N")
                        }
                    } else {
                        UserDefaults.standard.removeObject(forKey: self.edgeOfflineCertKey)
                        self.exitServerOutageMode()
                        self.showAuthOverlay()
                    }
                }
            }.resume()
        }
    }

    private func hasStoredAuthorizedSession() -> Bool {
        if !store.activeEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if let cert = UserDefaults.standard.string(forKey: edgeOfflineCertKey), !cert.isEmpty { return true }
        if cachedSysCookies.contains("nn_access_pass=") { return true }
        return false
    }

    private func jsQuoted(_ s: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [s]),
              let arr = String(data: data, encoding: .utf8),
              arr.count >= 2 else { return "\"\"" }
        return String(arr.dropFirst().dropLast())
    }

    /// Zero-Server Edge Mirror Boot: When home server (sys.id.vn) is offline/502 while device has Internet,
    /// loads the complete N&N shell directly from GitHub Fastly CDN (or bundled LocalStatic) inside the
    /// https://sys.id.vn origin so localStorage, ECDSA P-256 certs, and Direct-to-Edge work with 0% interruption!
    private func launchZeroServerEdgeMirror() {
        exitServerOutageMode()
        usingEdgeMirrorShell = true
        authWebView?.removeFromSuperview()
        authWebView = nil
        authOverlay.subviews.forEach { $0.removeFromSuperview() }
        authOverlay.isHidden = true
        superStack.isHidden = false
        edgeHandleBtn.isHidden = false
        mediaWebView.isHidden = false
        shellStack.isHidden = true
        cloudWebView.isHidden = true
        activeWorkspace = .media
        mediaLoaded = true

        let savedEmail = store.activeEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        let savedCert = UserDefaults.standard.string(forKey: edgeOfflineCertKey) ?? ""
        let mirrorBase = edgeMirrorBase
        let applyHtml: (String, Bool) -> Void = { [weak self] rawHtml, fromBundle in
            guard let self = self else { return }
            let cdnBase = ""
            let bootScript = """
            <script>
            window.__NN_EDGE_MIRROR_BOOT=true;
            window.__NN_EDGE_CDN_BASE=\(jsQuoted(cdnBase));
            window.__NN_NATIVE_TRUSTED_EMAIL=\(jsQuoted(savedEmail));
            window.__nnEagerBoot=true;
            try{
              var _c=\(jsQuoted(savedCert));
              if(_c && !localStorage.getItem("nn_offline_cert_v2")) localStorage.setItem("nn_offline_cert_v2", _c);
            }catch(e){}
            </script>
            """
            var patched = rawHtml
            if let range = patched.range(of: "</head>", options: .caseInsensitive) {
                patched.insert(contentsOf: bootScript, at: range.lowerBound)
            } else {
                patched = bootScript + patched
            }
            DispatchQueue.main.async {
                self.mediaWebView.loadHTMLString(patched, baseURL: URL(string: "\(self.sysBase)/"))
            }
        }

        let loadBundledFallback = { [weak self] in
            guard let self = self else { return }
            if let fileUrl = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "LocalStatic")
                ?? Bundle.main.url(forResource: "index", withExtension: "html"),
               let localHtml = try? String(contentsOf: fileUrl, encoding: .utf8), !localHtml.isEmpty {
                applyHtml(localHtml, true)
            } else {
                DispatchQueue.main.async {
                    self.usingEdgeMirrorShell = false
                    self.enterServerOutageMode(reason: "Máy chủ tạm gián đoạn")
                }
            }
        }

        guard let mirrorUrl = URL(string: "\(mirrorBase)/index.html") else {
            loadBundledFallback()
            return
        }
        let req = URLRequest(url: mirrorUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.0)
        URLSession.shared.dataTask(with: req) { data, resp, err in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if err == nil, (200...299).contains(code),
               let d = data,
               let html = String(data: d, encoding: .utf8),
               html.contains("nnLoadFullApp") || html.contains("accessGate") {
                applyHtml(html, false)
            } else {
                loadBundledFallback()
            }
        }.resume()
    }

    private func unlockBrowser() {
        self.usingEdgeMirrorShell = false
        guard superStack.isHidden || !authOverlay.isHidden else { return }
        let cameFromAuthOverlay = (authWebView != nil) || !authOverlay.isHidden
        authWebView?.removeFromSuperview()
        authWebView = nil
        authOverlay.subviews.forEach { $0.removeFromSuperview() }
        authOverlay.isHidden = true
        superStack.isHidden = false
        edgeHandleBtn.isHidden = false
        self.switchWorkspace(.media)
        syncWarpProxyState { [weak self] in
            guard let self = self else { return }
            if cameFromAuthOverlay, let url = URL(string: "\(self.sysBase)/") {
                self.mediaLoaded = true
                self.mediaWebView.load(URLRequest(url: url))
            }
        }
    }

    private func switchWorkspace(_ ws: Workspace) {
        if isWebFullscreen { setWebVideoFullscreen(false) }

        // Immediate auto-lock when leaving Cloud Vault (configurable in Tools -> Bảo mật Cloud)
        if activeWorkspace == .cloud && ws != .cloud && CloudVaultLockManager.shared.autoLockSeconds == 0 {
            CloudVaultLockManager.shared.lockNow()
        }

        // Gate Cloud Vault behind Face ID / Touch ID / 6-digit PIN before exposing cloudWebView!
        if ws == .cloud && CloudVaultLockManager.shared.needsAuthentication() {
            let previousWs = activeWorkspace
            cloudWebView.isHidden = true
            CloudVaultLockManager.shared.authenticateForCloud(from: self) { [weak self] ok in
                guard let self = self else { return }
                if ok {
                    self.applyWorkspaceSwitch(.cloud)
                } else {
                    self.showShieldToast("Cần xác thực để mở N&N Cloud")
                    if self.activeWorkspace == .cloud {
                        self.applyWorkspaceSwitch(previousWs == .cloud ? .media : previousWs)
                    }
                }
            }
            return
        }

        applyWorkspaceSwitch(ws)
    }

    private func applyWorkspaceSwitch(_ ws: Workspace) {
        activeWorkspace = ws
        mediaWebView.isHidden = (ws != .media)
        shellStack.isHidden = (ws != .web)
        cloudWebView.isHidden = (ws != .cloud)
        if ws != .media {
            nativeVideoView?.setVisualVisible(false)
            setMediaWebViewTransparent(false)
        } else if nativeVideoVisualRequested {
            nativeVideoView?.setVisualVisible(true)
            setMediaWebViewTransparent(nativeVideoView?.isVideoActive == true)
        }
        if !isWebFullscreen {
            if ws == .media {
                NSLayoutConstraint.deactivate(superStackSafeConstraints)
                NSLayoutConstraint.activate(superStackFullConstraints)
                mediaWebView?.scrollView.contentInsetAdjustmentBehavior = .never
            } else {
                NSLayoutConstraint.deactivate(superStackFullConstraints)
                NSLayoutConstraint.activate(superStackSafeConstraints)
            }
        }
        applyWebTheme()

        for (idx, btn) in ecoButtons.enumerated() {
            let active = (idx == ws.rawValue)
            btn.backgroundColor = active
                ? UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 0.96)
                : UIColor(white: 1, alpha: 0.07)
            btn.layer.borderWidth = active ? 0 : 0.6
            btn.layer.borderColor = UIColor(white: 1, alpha: 0.10).cgColor
            let fg = active
                ? UIColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1)
                : UIColor(red: 0.796, green: 0.835, blue: 0.882, alpha: 1)
            for sub in btn.subviews {
                if let iv = sub as? UIImageView {
                    iv.tintColor = fg
                } else if let lbl = sub as? UILabel {
                    lbl.textColor = fg
                }
            }
        }

        switch ws {
        case .media:
            if !mediaLoaded, let url = URL(string: "\(sysBase)/") {
                mediaLoaded = true
                mediaWebView.load(URLRequest(url: url))
            }
        case .web:
            if tabs.isEmpty {
                restoreOrInitTabs()
            }
        case .cloud:
            let curCloudUrl = cloudWebView.url?.absoluteString.lowercased() ?? ""
            let isStuckOnCloudLogin = curCloudUrl.isEmpty
                || curCloudUrl == "about:blank"
                || (curCloudUrl.contains("cloud.sys.id.vn") && curCloudUrl.contains("/login") && !curCloudUrl.contains("direct=1"))
            let nowTs = Date().timeIntervalSince1970
            if !cloudLoaded {
                if let url = URL(string: cloudBase) {
                    cloudLoaded = true
                    lastCloudAutoSsoAt = nowTs
                    cloudWebView.load(URLRequest(url: url))
                }
            } else if isStuckOnCloudLogin && (nowTs - lastCloudAutoSsoAt) > 10.0 {
                // Auto-recover expired Nextcloud session via Smart SSO without forcing user to restart app!
                if let url = URL(string: cloudBase) {
                    lastCloudAutoSsoAt = nowTs
                    cloudWebView.load(URLRequest(url: url))
                }
            }
        }
    }

    private func makeDirectEcoWebView() -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        // Always keep default dataStore direct (zero proxy) so Media & Cloud never get blocked or black-screened!
        let directStore = WKWebsiteDataStore.default()
        if #available(iOS 17.0, *) {
            directStore.proxyConfigurations = []
        }
        cfg.websiteDataStore = directStore
        let ucc = WKUserContentController()
        let weakBridge = NNWeakScriptMessageHandler(delegate: self)
        ucc.add(weakBridge, name: "nnMediaBg")
        ucc.add(weakBridge, name: "nnNativeAudio")
        ucc.add(weakBridge, name: "nnDirectEdge")
        ucc.add(weakBridge, name: "nnNativeVideo")
        ucc.add(weakBridge, name: "nnPlayerControl")
        ucc.add(weakBridge, name: "nnOfflineMusic")
        ucc.add(weakBridge, name: "nnVoice")
        ucc.add(weakBridge, name: "nnHaptic")
        let nativeFlagScript = WKUserScript(
            source: "window.__nnNativeAudioEngineV5 = true; window.__nnNativeExportV51 = true; window.__nnNativeHaptics = true; window.__nnDirectEdgeV54 = true; window.__nnDirectBrowseV68 = true; window.__nnNativeVideoV66 = true; window.__nnNativePlayerCtrl = true;",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        ucc.addUserScript(nativeFlagScript)
        cfg.userContentController = ucc
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.translatesAutoresizingMaskIntoConstraints = false
        wv.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        wv.isOpaque = false
        wv.scrollView.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        // Edge-to-edge flush bottom safe-area: CSS env(safe-area-inset-bottom) controls bottom bar with ZERO UIKit double-inset gap!
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.bounces = false
        wv.allowsBackForwardNavigationGestures = true
        wv.navigationDelegate = self
        wv.uiDelegate = self
        return wv
    }

    @objc private func ecoPillTapped(_ sender: UIButton) {
        if let ws = Workspace(rawValue: sender.tag) {
            setEdgePanelOpen(false)
            switchWorkspace(ws)
        }
    }

    @objc private func edgeHandleTapped() {
        setEdgePanelOpen(!isEdgePanelOpen)
    }

    @objc private func edgeBackdropTapped() {
        setEdgePanelOpen(false)
    }

    private func setEdgePanelOpen(_ open: Bool) {
        isEdgePanelOpen = open
        if open {
            edgeBackdrop.isHidden = false
            edgeBackdrop.alpha = 0
            edgePanelView.isHidden = false
        }
        edgePanelTrailingConstraint?.constant = open ? -10 : 96
        UIView.animate(
            withDuration: 0.26,
            delay: 0,
            usingSpringWithDamping: 0.84,
            initialSpringVelocity: 0.5,
            options: [.curveEaseOut],
            animations: {
                self.edgeBackdrop.alpha = open ? 1 : 0
                self.edgeHandleBtn.alpha = open ? 0.0 : 1.0
                self.view.layoutIfNeeded()
            }
        ) { _ in
            if !open {
                self.edgeBackdrop.isHidden = true
                self.edgePanelView.isHidden = true
            }
        }
    }

    private func syncWarpProxyState(completion: (() -> Void)? = nil) {
        warpProxy.adblockEnabled = store.adblockEnabled
        if store.warpEnabled {
            if #available(iOS 17.0, *) {
                warpProxy.start { [weak self] boundPort in
                    guard let self = self else { return }
                    if boundPort != nil {
                        self.vpnPill.setTitle("● VPN Bật", for: .normal)
                        self.vpnPill.setTitleColor(UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1), for: .normal)
                        self.vpnPill.backgroundColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.22)
                        self.vpnPill.layer.borderWidth = 1
                        self.vpnPill.layer.borderColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.55).cgColor
                    } else {
                        self.vpnPill.setTitle("● Lỗi VPN", for: .normal)
                        self.vpnPill.setTitleColor(.systemOrange, for: .normal)
                        self.vpnPill.backgroundColor = UIColor(white: 1, alpha: 0.08)
                        self.vpnPill.layer.borderWidth = 0
                    }
                    completion?()
                }
            } else {
                store.warpEnabled = false
                warpProxy.stop()
                vpnPill.setTitle("○ iOS 17+", for: .normal)
                vpnPill.setTitleColor(.systemOrange, for: .normal)
                vpnPill.backgroundColor = UIColor(white: 1, alpha: 0.08)
                vpnPill.layer.borderWidth = 0
                showShieldToast("VPN trong app yêu cầu iOS 17 trở lên")
                completion?()
            }
        } else {
            warpProxy.stop()
            vpnPill.setTitle("○ VPN Tắt", for: .normal)
            let isLight = store.lightThemeEnabled
            vpnPill.setTitleColor(isLight ? UIColor(red: 0.28, green: 0.34, blue: 0.43, alpha: 1) : UIColor(red: 0.65, green: 0.7, blue: 0.78, alpha: 1), for: .normal)
            vpnPill.backgroundColor = isLight ? UIColor(red: 0.93, green: 0.95, blue: 0.97, alpha: 1) : UIColor(red: 0.082, green: 0.11, blue: 0.173, alpha: 1)
            vpnPill.layer.borderWidth = 1
            vpnPill.layer.borderColor = (isLight ? UIColor(red: 0.82, green: 0.86, blue: 0.91, alpha: 1) : UIColor(white: 1, alpha: 0.12)).cgColor
            completion?()
        }
    }

    private func makeWebViewConfiguration(incognito: Bool) -> WKWebViewConfiguration {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.defaultWebpagePreferences.preferredContentMode = .mobile

        // Never mutate WKWebsiteDataStore.default().proxyConfigurations (keeps Media & Cloud 100% direct!)
        // Use a persistent named WKWebsiteDataStore (iOS 17+) for normal WARP tabs so YouTube/Google logins persist across app restarts!
        let dataStore: WKWebsiteDataStore
        if #available(iOS 17.0, *), store.warpEnabled, warpProxy.port > 0, !cachedSysCookies.isEmpty, let nwPort = NWEndpoint.Port(rawValue: warpProxy.port) {
            dataStore = incognito
                ? WKWebsiteDataStore.nonPersistent()
                : WKWebsiteDataStore(forIdentifier: Self.warpPersistentStoreUUID)
            let endpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)
            let proxyCfg = ProxyConfiguration(httpCONNECTProxy: endpoint)
            dataStore.proxyConfigurations = [proxyCfg]
        } else {
            dataStore = incognito ? WKWebsiteDataStore.nonPersistent() : WKWebsiteDataStore.default()
            if #available(iOS 17.0, *) {
                // Explicitly clear any stale proxy configuration when VPN is OFF!
                dataStore.proxyConfigurations = []
            }
        }
        cfg.websiteDataStore = dataStore
        cfg.processPool = sharedProcessPool

        let ucc = WKUserContentController()
        if store.adblockEnabled, let rules = compiledRuleList {
            ucc.add(rules)
        }
        let earlySrc = AdBlockRules.earlyShieldScript(adblock: store.adblockEnabled)
        if !earlySrc.isEmpty {
            let earlyScript = WKUserScript(
                source: earlySrc,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
            ucc.addUserScript(earlyScript)
        }
        let script = WKUserScript(
            source: AdBlockRules.userScript(adblock: store.adblockEnabled, darkWeb: store.darkWebEnabled),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
        ucc.addUserScript(script)
        ucc.add(NNWeakScriptMessageHandler(delegate: self), name: "nnBridge")
        cfg.userContentController = ucc
        return cfg
    }

    private func createTab(initialUrl: String?, incognito: Bool) {
        let id = "tab_\(nextTabSeq)"
        nextTabSeq += 1
        let wv = WKWebView(frame: stageView.bounds, configuration: makeWebViewConfiguration(incognito: incognito))
        wv.translatesAutoresizingMaskIntoConstraints = false
        wv.backgroundColor = .white
        wv.scrollView.backgroundColor = .white
        wv.isOpaque = true
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true

        stageView.insertSubview(wv, belowSubview: newTabView)
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: stageView.topAnchor),
            wv.bottomAnchor.constraint(equalTo: stageView.bottomAnchor),
            wv.leadingAnchor.constraint(equalTo: stageView.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: stageView.trailingAnchor)
        ])

        let tab = BrowserTab(id: id, webView: wv, incognito: incognito)
        tabs.append(tab)
        switchToTab(tabs.count - 1)
        if let u = initialUrl, !u.isEmpty {
            navigateCurrentTab(raw: u)
        } else {
            persistOpenTabs()
        }
    }

    private func restoreOrInitTabs() {
        guard let snap = store.loadOpenTabs(), !snap.tabs.isEmpty else {
            createTab(initialUrl: nil, incognito: false)
            return
        }
        for saved in snap.tabs {
            let id = "tab_\(nextTabSeq)"
            nextTabSeq += 1
            let wv = WKWebView(frame: stageView.bounds, configuration: makeWebViewConfiguration(incognito: false))
            wv.translatesAutoresizingMaskIntoConstraints = false
            wv.backgroundColor = .white
            wv.scrollView.backgroundColor = .white
            wv.isOpaque = true
            wv.navigationDelegate = self
            wv.uiDelegate = self
            wv.allowsBackForwardNavigationGestures = true
            stageView.insertSubview(wv, belowSubview: newTabView)
            NSLayoutConstraint.activate([
                wv.topAnchor.constraint(equalTo: stageView.topAnchor),
                wv.bottomAnchor.constraint(equalTo: stageView.bottomAnchor),
                wv.leadingAnchor.constraint(equalTo: stageView.leadingAnchor),
                wv.trailingAnchor.constraint(equalTo: stageView.trailingAnchor)
            ])
            let tab = BrowserTab(id: id, webView: wv, incognito: false)
            tab.title = saved.title.isEmpty ? "Thẻ mới" : saved.title
            tab.url = saved.url
            tab.needsInitialLoad = !saved.url.isEmpty
            tabs.append(tab)
        }
        let targetIdx = max(0, min(snap.activeIndex, tabs.count - 1))
        switchToTab(targetIdx)
    }

    private func persistOpenTabs() {
        guard !tabs.isEmpty else { return }
        let saved: [SavedTabItem] = tabs.compactMap { tab in
            if tab.incognito { return nil }
            return SavedTabItem(title: tab.title, url: tab.url)
        }
        guard !saved.isEmpty else { return }
        store.saveOpenTabs(saved, activeIndex: activeTabIdx)
    }

    private func switchToTab(_ idx: Int) {
        guard idx >= 0 && idx < tabs.count else { return }
        if activeTabIdx >= 0 && activeTabIdx < tabs.count && activeTabIdx != idx {
            captureSnapshot(for: tabs[activeTabIdx])
        }
        activeTabIdx = idx
        for (i, t) in tabs.enumerated() {
            t.webView.isHidden = (i != idx)
        }
        let t = tabs[idx]
        let isNew = t.url.isEmpty
        t.webView.isHidden = isNew
        newTabView.isHidden = !isNew
        omnibox.text = isNew ? "" : t.url
        floatingMediaBtn.isHidden = isNew || t.media.isEmpty
        if !t.media.isEmpty {
            floatingMediaBtn.setTitle("▶ Xem / Tải video (\(t.media.count))", for: .normal)
        }
        tabCountBtn.setTitle("[ \(tabs.count) ]", for: .normal)
        if t.needsInitialLoad, let u = URL(string: t.url) {
            t.needsInitialLoad = false
            lastUserNavigateTime = Date().timeIntervalSince1970
            t.webView.load(URLRequest(url: u))
        }
        persistOpenTabs()
    }

    private func captureSnapshot(for tab: BrowserTab, completion: (() -> Void)? = nil) {
        guard !tab.url.isEmpty, !tab.webView.isHidden, tab.webView.bounds.width > 10, tab.webView.bounds.height > 10 else {
            completion?()
            return
        }
        let cfg = WKSnapshotConfiguration()
        cfg.snapshotWidth = NSNumber(value: 320)
        tab.webView.takeSnapshot(with: cfg) { image, _ in
            if let img = image {
                tab.thumbnail = img
            }
            completion?()
        }
    }

    private func navigateCurrentTab(raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if activeTabIdx < 0 || activeTabIdx >= tabs.count {
            createTab(initialUrl: nil, incognito: incognitoMode)
        }
        let resolved: String
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            resolved = trimmed
        } else if trimmed.range(of: #"^([a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}(:[0-9]{1,5})?([/?#].*)?$"#, options: .regularExpression) != nil {
            resolved = "https://\(trimmed)"
        } else {
            let q = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
            resolved = "https://coccoc.com/search?query=\(q)"
        }
        guard let url = URL(string: resolved) else { return }
        let tab = tabs[activeTabIdx]
        tab.url = resolved
        tab.mediaPageUrl = normalizedMediaPage(resolved)
        tab.needsInitialLoad = false
        tab.media.removeAll()
        tab.webView.isHidden = false
        newTabView.isHidden = true
        floatingMediaBtn.isHidden = true
        omnibox.text = resolved
        lastUserNavigateTime = Date().timeIntervalSince1970
        persistOpenTabs()
        tab.webView.load(URLRequest(url: url))
    }

    private func closeTab(at idx: Int) {
        guard idx >= 0 && idx < tabs.count else { return }
        let removed = tabs.remove(at: idx)
        removed.webView.stopLoading()
        removed.webView.removeFromSuperview()
        if tabs.isEmpty {
            activeTabIdx = -1
            createTab(initialUrl: nil, incognito: false)
        } else {
            let nextIdx = min(idx, tabs.count - 1)
            switchToTab(nextIdx)
        }
        persistOpenTabs()
    }

    private func showShieldToast(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.shieldToast.text = "  \(text)  "
            self.shieldToast.isHidden = false
            self.shieldToast.alpha = 1
            self.toastHideWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                UIView.animate(withDuration: 0.25, animations: {
                    self?.shieldToast.alpha = 0
                }) { _ in
                    self?.shieldToast.isHidden = true
                }
            }
            self.toastHideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        return view.window ?? ASPresentationAnchor()
    }

    private func startNativeGoogleOAuth(from rawUrl: String) {
        let launchWithPass: (String) -> Void = { [weak self] passTok in
            guard let self = self else { return }
            var finalStr = rawUrl
            if !finalStr.contains("pass="), !passTok.isEmpty,
               let encPass = passTok.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                let sep = finalStr.contains("?") ? "&" : "?"
                finalStr += "\(sep)pass=\(encPass)"
            }
            if !finalStr.contains("client=") {
                let sep = finalStr.contains("?") ? "&" : "?"
                finalStr += "\(sep)client=android"
            }
            guard let url = URL(string: finalStr) else { return }
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "nnmedia") { [weak self] callbackURL, _ in
                guard let self = self else { return }
                if let cb = callbackURL, let comps = URLComponents(url: cb, resolvingAgainstBaseURL: false) {
                    let items = comps.queryItems ?? []
                    if let code = items.first(where: { $0.name == "code" })?.value,
                       !code.isEmpty,
                       let encCode = code.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                       let exchUrl = URL(string: "\(self.sysBase)/api/auth/android-exchange?code=\(encCode)") {
                        DispatchQueue.main.async {
                            (self.authWebView ?? self.mediaWebView)?.load(URLRequest(url: exchUrl))
                        }
                        return
                    }
                    if let err = items.first(where: { $0.name == "error" })?.value, !err.isEmpty {
                        var errComps = URLComponents(string: "\(self.sysBase)/")
                        var qItems = [URLQueryItem(name: "auth_error", value: err)]
                        for key in ["attempts", "max", "expected", "got"] {
                            if let val = items.first(where: { $0.name == key })?.value, !val.isEmpty {
                                qItems.append(URLQueryItem(name: key, value: val))
                            }
                        }
                        errComps?.queryItems = qItems
                        if let errUrl = errComps?.url {
                            DispatchQueue.main.async {
                                (self.authWebView ?? self.mediaWebView)?.load(URLRequest(url: errUrl))
                            }
                            return
                        }
                    }
                }
                DispatchQueue.main.async {
                    self.verifyAccessSession()
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session
            session.start()
        }

        if rawUrl.contains("pass=") {
            launchWithPass("")
            return
        }
        let targetWv = authWebView ?? mediaWebView
        targetWv?.evaluateJavaScript("try{localStorage.getItem('nn_access_pass_v1')||''}catch(e){''}") { [weak self] res, _ in
            if let tok = res as? String, !tok.isEmpty {
                launchWithPass(tok)
                return
            }
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                let passCookie = cookies.first(where: {
                    $0.domain.contains("sys.id.vn") && $0.name == "nn_access_pass" && !$0.value.isEmpty
                })?.value ?? ""
                DispatchQueue.main.async {
                    launchWithPass(passCookie)
                }
            }
        }
    }

    // MARK: - WKNavigationDelegate & WKScriptMessageHandler
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if let u = navigationAction.request.url?.absoluteString {
            if (webView === authWebView || webView === mediaWebView) && u.contains("/api/auth/google") {
                startNativeGoogleOAuth(from: u)
                decisionHandler(.cancel)
                return
            }
            if webView === mediaWebView {
                let lowerU = u.lowercased()
                if let url = navigationAction.request.url,
                   (lowerU.contains("/download/") || lowerU.contains("/downloads/")),
                   (lowerU.contains(".mobileconfig") || lowerU.contains(".ipa") || lowerU.contains(".apk")) {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                    decisionHandler(.cancel)
                    return
                }
                if u.contains("/api/auth/browser-sso") {
                    switchWorkspace(.web)
                    decisionHandler(.cancel)
                    return
                }
                if u.hasPrefix(cloudBase) || u.hasPrefix("https://cloud.sys.id.vn") {
                    if u.contains("reset=1"), let ru = URL(string: u) {
                        cloudLoaded = true
                        cloudWebView.load(URLRequest(url: ru))
                    }
                    switchWorkspace(.cloud)
                    decisionHandler(.cancel)
                    return
                }
            }
            // Smart Anti-Ad & Anti-Auto-Redirect Shield (NEVER blocks real user link taps!)
            if store.adblockEnabled && webView !== authWebView && webView !== mediaWebView && webView !== cloudWebView {
                if AdBlockRules.isSuspiciousAdRedirect(urlString: u) {
                    if navigationAction.targetFrame?.isMainFrame == true {
                        showShieldToast("Đã chặn chuyển trang quảng cáo")
                    }
                    decisionHandler(.cancel)
                    return
                }
                if navigationAction.targetFrame?.isMainFrame == true,
                   navigationAction.navigationType == .other,
                   let destHost = navigationAction.request.url?.host,
                   let curHost = webView.url?.host,
                   !curHost.isEmpty,
                   !AdBlockRules.isSameSite(curHost, destHost),
                   !AdBlockRules.isTrustedSearchOrPortal(host: curHost),
                   !AdBlockRules.isTrustedSearchOrPortal(host: destHost) {
                    let now = Date().timeIntervalSince1970
                    let sinceUserNav = now - lastUserNavigateTime
                    let tappedSameDest = (now - lastUserLinkTapTime < 1.8) && AdBlockRules.isSameSite(lastUserLinkTapHost, destHost)
                    // Block script-initiated cross-origin auto-redirects unless user explicitly typed URL or tapped a visible link to this host!
                    if sinceUserNav > 1.2 && !tappedSameDest {
                        showShieldToast("Đã chặn tự chuyển trang quảng cáo")
                        decisionHandler(.cancel)
                        return
                    }
                }
            }
        }
        decisionHandler(.allow)
        if navigationAction.targetFrame?.isMainFrame == true,
           let u = navigationAction.request.url?.absoluteString,
           u.hasPrefix("http"),
           let tab = tabs.first(where: { $0.webView === webView }) {
            let nextPage = normalizedMediaPage(u)
            if !nextPage.isEmpty && nextPage != tab.mediaPageUrl {
                clearMedia(for: tab, nextPageUrl: nextPage)
            }
        }
    }

    private func normalizedMediaPage(_ raw: String) -> String {
        return raw.components(separatedBy: "#").first?.lowercased() ?? ""
    }

    private func clearMedia(for tab: BrowserTab, nextPageUrl: String = "") {
        tab.media.removeAll()
        if !nextPageUrl.isEmpty { tab.mediaPageUrl = nextPageUrl }
        if activeTabIdx >= 0 && activeTabIdx < tabs.count && tabs[activeTabIdx] === tab {
            floatingMediaBtn.isHidden = true
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if let tab = tabs.first(where: { $0.webView === webView }),
           let cur = webView.url?.absoluteString, cur.hasPrefix("http") {
            let base = normalizedMediaPage(cur)
            if base != tab.mediaPageUrl {
                clearMedia(for: tab, nextPageUrl: base)
            }
            tab.url = cur
            if activeTabIdx >= 0 && tabs[activeTabIdx].webView === webView {
                omnibox.text = cur
            }
            persistOpenTabs()
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        progressBar.isHidden = false
        progressBar.setProgress(0.35, animated: true)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // Auto-recover immediately if iOS jetsams the WKWebView WebContent process under memory pressure
        // (eliminates permanent blank black/white screens while keeping NNNativeAudioEngine playing seamlessly!)
        if webView === mediaWebView {
            nativeVideoVisualRequested = false
            nativeVideoView?.stop()
            setMediaWebViewTransparent(false)
            if let u = webView.url {
                webView.load(URLRequest(url: u))
            } else if let u = URL(string: sysBase + "/") {
                webView.load(URLRequest(url: u))
            }
        } else if webView === cloudWebView {
            if let u = webView.url ?? URL(string: cloudBase) {
                webView.load(URLRequest(url: u))
            }
        } else {
            webView.reload()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        progressBar.isHidden = true
        progressBar.setProgress(0, animated: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        progressBar.isHidden = true
        progressBar.setProgress(0, animated: false)
        let nsErr = error as NSError
        if nsErr.code == NSURLErrorCancelled || nsErr.code == 102 { return }
        if (webView === authWebView || webView === mediaWebView) && !usingStandaloneYouTube {
            let failingHost = (nsErr.userInfo[NSURLErrorFailingURLStringErrorKey] as? String) ?? webView.url?.absoluteString ?? ""
            if failingHost.isEmpty || failingHost.contains("sys.id.vn") {
                if lastNetworkOnline && hasStoredAuthorizedSession() && !usingEdgeMirrorShell {
                    launchZeroServerEdgeMirror()
                } else {
                    enterServerOutageMode(reason: "Mất kết nối tới máy chủ N&N")
                }
                return
            }
        }
        if webView !== authWebView && webView !== mediaWebView && webView !== cloudWebView {
            if store.warpEnabled {
                showShieldToast("Kết nối VPN tạm gián đoạn — thử tải lại hoặc tắt VPN")
            } else {
                showShieldToast("Không thể truy cập trực tiếp — hãy bật VPN")
            }
        }
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            let urlStr = url.absoluteString
            if webView === mediaWebView || webView === cloudWebView {
                if urlStr.contains("/api/auth/google") {
                    startNativeGoogleOAuth(from: urlStr)
                    return nil
                }
                if webView === mediaWebView && urlStr.contains("/api/auth/browser-sso") {
                    switchWorkspace(.web)
                    return nil
                }
                if webView === mediaWebView && (urlStr.hasPrefix(cloudBase) || urlStr.hasPrefix("https://cloud.sys.id.vn")) {
                    if urlStr.contains("reset=1") || urlStr.contains("pin_settings=1") {
                        cloudLoaded = true
                        cloudWebView.load(URLRequest(url: url))
                    }
                    switchWorkspace(.cloud)
                    return nil
                }
                let lowerU = urlStr.lowercased()
                if (lowerU.contains("/download/") || lowerU.contains("/downloads/")),
                   (lowerU.contains(".mobileconfig") || lowerU.contains(".ipa") || lowerU.contains(".apk")) {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                    return nil
                }
                if urlStr.hasPrefix(sysBase) || urlStr.hasPrefix(cloudBase) || urlStr.hasPrefix("https://cloud.sys.id.vn") {
                    webView.load(URLRequest(url: url))
                    return nil
                }
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                return nil
            }
            if store.adblockEnabled {
                if AdBlockRules.isSuspiciousAdRedirect(urlString: urlStr) {
                    showShieldToast("Đã chặn trang quảng cáo")
                    return nil
                }
                let isUserLinkTap = (navigationAction.navigationType == .linkActivated)
                let curHost = webView.url?.host
                let destHost = url.host
                let allowPopup = isUserLinkTap
                    || AdBlockRules.isTrustedSearchOrPortal(host: curHost)
                    || AdBlockRules.isSameSite(curHost, destHost)
                if !allowPopup {
                    showShieldToast("Đã chặn bật tab quảng cáo")
                    return nil
                }
            }
            lastUserNavigateTime = Date().timeIntervalSince1970
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    private func recreateAllTabWebViewsForProxyChange() {
        for i in 0..<tabs.count {
            let old = tabs[i]
            old.webView.stopLoading()
            old.webView.removeFromSuperview()
            let wv = WKWebView(frame: stageView.bounds, configuration: makeWebViewConfiguration(incognito: old.incognito))
            wv.translatesAutoresizingMaskIntoConstraints = false
            wv.backgroundColor = .white
            wv.scrollView.backgroundColor = .white
            wv.isOpaque = true
            wv.navigationDelegate = self
            wv.uiDelegate = self
            wv.allowsBackForwardNavigationGestures = true
            let shouldShow = (i == activeTabIdx) && !old.url.isEmpty
            wv.isHidden = !shouldShow
            stageView.insertSubview(wv, belowSubview: newTabView)
            NSLayoutConstraint.activate([
                wv.topAnchor.constraint(equalTo: stageView.topAnchor),
                wv.bottomAnchor.constraint(equalTo: stageView.bottomAnchor),
                wv.leadingAnchor.constraint(equalTo: stageView.leadingAnchor),
                wv.trailingAnchor.constraint(equalTo: stageView.trailingAnchor)
            ])
            old.webView = wv
            if i == activeTabIdx {
                if let u = URL(string: old.url), !old.url.isEmpty {
                    old.needsInitialLoad = false
                    newTabView.isHidden = true
                    lastUserNavigateTime = Date().timeIntervalSince1970
                    let req = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
                    wv.load(req)
                } else {
                    newTabView.isHidden = false
                }
            } else if !old.url.isEmpty {
                old.needsInitialLoad = true
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === authWebView {
            verifyAccessSession()
            return
        }
        if webView === cloudWebView {
            let low = webView.url?.absoluteString.lowercased() ?? ""
            let nowTs = Date().timeIntervalSince1970
            if low.contains("cloud.sys.id.vn") && low.contains("/login") && !low.contains("direct=1") && (nowTs - lastCloudAutoSsoAt) > 12.0 {
                if let u = URL(string: cloudBase) {
                    lastCloudAutoSsoAt = nowTs
                    webView.load(URLRequest(url: u))
                }
            }
            return
        }
        if webView === mediaWebView {
            syncCookiesCache { }
            injectIOSCutoutInfoIntoMediaWebView()
            if usingStandaloneYouTube {
                injectStandaloneYouTubeRuntime(into: webView)
                return
            }
        }
        progressBar.setProgress(1.0, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.progressBar.isHidden = true
            self?.progressBar.setProgress(0, animated: false)
        }
        if let tab = tabs.first(where: { $0.webView === webView }) {
            tab.url = webView.url?.absoluteString ?? tab.url
            tab.title = (webView.title?.isEmpty == false) ? webView.title! : tab.url
            if !tab.incognito && !incognitoMode && tab.url.hasPrefix("http") {
                store.addHistory(title: tab.title, url: tab.url)
            }
            persistOpenTabs()
            if activeTabIdx >= 0 && tabs[activeTabIdx].webView === webView {
                omnibox.text = tab.url
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.captureSnapshot(for: tab)
                }
            }
        }
    }

    @available(iOS 15.0, *)
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        if type == .microphone && (origin.host == "sys.id.vn" || origin.host.hasSuffix(".sys.id.vn")) {
            decisionHandler(.grant)
            return
        }
        decisionHandler(.prompt)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "nnVoice" {
            let body = message.body as? [String: Any]
            let action = (body?["action"] as? String) ?? "start"
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if action == "start" {
                    self.startNativeVoiceSearch()
                } else if action == "stop" {
                    self.stopNativeVoiceSearch(execute: true)
                } else {
                    self.stopNativeVoiceSearch(execute: false)
                }
            }
            return
        }
        if message.name == "nnHaptic" {
            let style = (message.body as? [String: Any])?["style"] as? String ?? "light"
            DispatchQueue.main.async {
                switch style {
                case "selection":
                    let g = UISelectionFeedbackGenerator()
                    g.selectionChanged()
                case "medium":
                    let g = UIImpactFeedbackGenerator(style: .medium)
                    g.impactOccurred()
                case "success":
                    let g = UINotificationFeedbackGenerator()
                    g.notificationOccurred(.success)
                default:
                    let g = UIImpactFeedbackGenerator(style: .light)
                    g.impactOccurred()
                }
            }
            return
        }
        if message.name == "nnNativeAudio" {
            if let dict = message.body as? [String: Any] {
                handleNativeAudioMessage(dict)
            }
            return
        }
        if message.name == "nnPlayerControl" {
            if let dict = message.body as? [String: Any] {
                handleNativePlayerControl(dict)
            }
            return
        }
        if message.name == "nnNativeVideo" {
            let origin = message.frameInfo.securityOrigin
            guard message.webView === mediaWebView,
                  message.frameInfo.isMainFrame,
                  origin.`protocol` == "https",
                  origin.host == "sys.id.vn" else {
                return
            }
            if let dict = message.body as? [String: Any] {
                handleNativeVideoMessage(dict)
            }
            return
        }
        if message.name == "nnDirectEdge" {
            let origin = message.frameInfo.securityOrigin
            guard message.webView === mediaWebView,
                  message.frameInfo.isMainFrame,
                  origin.`protocol` == "https",
                  (origin.host == "sys.id.vn" || origin.host == "cobiint.github.io") else {
                return
            }
            if let dict = message.body as? [String: Any] {
                let action = (dict["action"] as? String) ?? "resolve"
                let vid = (dict["videoId"] as? String) ?? ""
                if action == "invalidate" {
                    NNDirectYouTubeResolver.shared.invalidateCache(videoId: vid)
                    return
                }
                if action == "directApi" {
                    let reqId = (dict["requestId"] as? String) ?? ""
                    let kind = (dict["kind"] as? String) ?? ""
                    let payloadJson = (dict["payloadJson"] as? String) ?? ""
                    NNDirectYouTubeResolver.shared.directYouTubeApi(kind: kind, payloadJson: payloadJson) { [weak self] ok, status, text in
                        let respObj: [String: Any] = [
                            "ok": ok,
                            "requestId": reqId,
                            "status": status,
                            "text": text
                        ]
                        guard let data = try? JSONSerialization.data(withJSONObject: respObj),
                              let rawJson = String(data: data, encoding: .utf8) else { return }
                        let jsonStr = self?.escapeJsonForJsEval(rawJson) ?? rawJson
                        DispatchQueue.main.async {
                            self?.mediaWebView?.evaluateJavaScript("window.__nnDirectApiResult && window.__nnDirectApiResult(\(jsonStr));", completionHandler: nil)
                        }
                    }
                    return
                }
                let reqId = (dict["requestId"] as? String) ?? ""
                let audioOnly = (dict["audioOnly"] as? Bool) ?? false
                NNDirectYouTubeResolver.shared.resolve(videoId: vid, audioOnly: audioOnly) { [weak self] result in
                    var payload: [String: Any] = result ?? ["ok": false, "videoId": vid]
                    payload["requestId"] = reqId
                    guard let data = try? JSONSerialization.data(withJSONObject: payload),
                          let rawJson = String(data: data, encoding: .utf8) else { return }
                    let jsonStr = self?.escapeJsonForJsEval(rawJson) ?? rawJson
                    DispatchQueue.main.async {
                        self?.mediaWebView?.evaluateJavaScript("window.__nnDirectEdgeResult && window.__nnDirectEdgeResult(\(jsonStr));", completionHandler: nil)
                    }
                }
            }
            return
        }
        if message.name == "nnOfflineMusic" {
            if let dict = message.body as? [String: Any] {
                handleNativeOfflineMusicMessage(dict)
            }
            return
        }
        if message.name == "nnMediaBg" {
            if let dict = message.body as? [String: Any] {
                if let action = dict["action"] as? String, action == "openInNativeWeb",
                   let rawUrl = dict["url"] as? String {
                    let targetUrl = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                    if targetUrl.hasPrefix("http://") || targetUrl.hasPrefix("https://") {
                        DispatchQueue.main.async {
                            self.switchWorkspace(.web)
                            self.createTab(initialUrl: targetUrl, incognito: false)
                        }
                        return
                    }
                }
                if (dict["authUnlocked"] as? Bool) == true {
                    let passTok = dict["passToken"] as? String
                    if let em = dict["email"] as? String, !em.isEmpty {
                        self.store.activeEmail = em
                    }
                    if let cert = dict["offlineCert"] as? String, !cert.isEmpty {
                        UserDefaults.standard.set(cert, forKey: self.edgeOfflineCertKey)
                    }
                    let isEdgeStandalone = (dict["edgeStandalone"] as? Bool) == true
                    if !isEdgeStandalone {
                        DispatchQueue.main.async {
                            self.verifyAccessSession(explicitPassToken: passTok)
                        }
                    }
                    return
                }
                var videoChanged = false
                if let vid = dict["videoId"] as? String, !vid.isEmpty, vid != currentMediaVideoId {
                    currentMediaVideoId = vid
                    currentMediaPosition = 0
                    currentMediaPositionUpdatedAt = Date().timeIntervalSince1970
                    currentMediaDuration = 0
                    currentMediaArtwork = nil
                    currentMediaArtworkUrl = ""
                    bgAudioSeekTarget = nil
                    pendingForegroundSyncTarget = nil
                    videoChanged = true
                }
                if let title = dict["title"] as? String, !title.isEmpty {
                    currentMediaTitle = title
                }
                if let artist = dict["artist"] as? String, !artist.isEmpty {
                    currentMediaArtist = artist
                }
                if let artUrl = dict["artwork"] as? String, !artUrl.isEmpty {
                    currentMediaThumbUrl = artUrl
                    refreshArtworkIfNeeded(artUrl)
                }
                if let aud = dict["audioUrl"] as? String {
                    let changed = (aud != currentMediaAudioUrl) && !aud.isEmpty
                    currentMediaAudioUrl = aud
                    if changed {
                        syncCookiesCache { }
                    }
                }
                if let fb = dict["fallbackAudioUrl"] as? String {
                    currentMediaFallbackAudioUrl = fb
                }
                if let wp = dict["wantPlay"] as? Bool {
                    if UIApplication.shared.applicationState == .active || wp {
                        currentMediaWantPlay = wp
                    }
                }
                if let mt = dict["mediaToken"] as? String, !mt.isEmpty {
                    currentMediaToken = mt
                }
                if let pt = dict["passToken"] as? String, !pt.isEmpty {
                    currentMediaPassToken = pt
                }
                if let dur = dict["duration"] as? Double, dur.isFinite {
                    if dur > 0 {
                        currentMediaDuration = dur
                    } else if videoChanged {
                        currentMediaDuration = 0
                    }
                }
                let resumeConfirmed = (dict["resumeConfirmed"] as? Bool) ?? false
                let msgSyncId = (dict["syncId"] as? Int) ?? (dict["syncId"] as? Double).map { Int($0) } ?? 0
                if let pos = dict["currentTime"] as? Double, pos.isFinite {
                    let now = Date().timeIntervalSince1970
                    if let target = pendingForegroundSyncTarget, (now - pendingForegroundSyncStartedAt) < 10.0 {
                        let idMatches = (msgSyncId == pendingForegroundSyncId)
                        let closeToTarget = abs(pos - target) <= 2.2
                        if (resumeConfirmed && idMatches && abs(pos - target) <= 3.0) || closeToTarget {
                            pendingForegroundSyncTarget = nil
                            currentMediaPosition = clampMediaPosition(pos)
                            currentMediaPositionUpdatedAt = now
                        }
                        // Otherwise strictly ignore stale pre-seek timestamps from WKWebView right after unlocking!
                    } else if !bgAudioActive || UIApplication.shared.applicationState == .active {
                        pendingForegroundSyncTarget = nil
                        currentMediaPosition = clampMediaPosition(pos)
                        currentMediaPositionUpdatedAt = now
                    }
                }
                if let rt = dict["rate"] as? Double, rt.isFinite, rt > 0 {
                    currentMediaRate = Float(rt)
                }
                if let pl = dict["playing"] as? Bool {
                    // NEVER allow WKWebView auto-pause during lock-screen transition to clobber native playback state!
                    if !pl && (UIApplication.shared.applicationState != .active || bgAudioActive) {
                        // ignore transient background pause from WKWebView
                    } else {
                        let wasPlaying = currentMediaPlaying
                        currentMediaPlaying = pl
                        if dict["wantPlay"] == nil {
                            currentMediaWantPlay = pl
                        }
                        if pl && !wasPlaying && !bgAudioActive {
                            ensurePlaybackAudioSession(force: false)
                        } else if !pl && UIApplication.shared.applicationState == .active && currentMediaAudioUrl.isEmpty {
                            stopNativeBgAudio()
                        }
                        updateNowPlayingCenter()
                    }
                }
                if (dict["forceNativeStart"] as? Bool) == true,
                   UIApplication.shared.applicationState != .active,
                   (currentMediaPlaying || currentMediaWantPlay),
                   (!currentMediaAudioUrl.isEmpty || !currentMediaFallbackAudioUrl.isEmpty),
                   !bgAudioActive {
                    handoffToNativeBgAudioIfNeeded()
                }
                if let lm = dict["loopMode"] as? String {
                    applyRepeatMode(lm, notifyWeb: false)
                }
                if let fs = dict["fullscreen"] as? Bool {
                    let isVert = (dict["vertical"] as? Bool) ?? false
                    setWebVideoFullscreen(fs, portrait: isVert)
                }
            }
            return
        }
        guard let dict = message.body as? [String: Any], let type = dict["type"] as? String else { return }
        if type == "cc_fullscreen_change", let fs = dict["active"] as? Bool {
            let isVert = (dict["vertical"] as? Bool) ?? false
            setWebVideoFullscreen(fs, portrait: isVert)
            return
        }
        if type == "user_link_tap", let host = dict["host"] as? String {
            lastUserLinkTapTime = Date().timeIntervalSince1970
            lastUserLinkTapHost = host
            return
        }
        if type == "clear_media", let pageUrl = dict["url"] as? String {
            if let tab = tabs.first(where: { $0.webView === message.webView }) {
                clearMedia(for: tab, nextPageUrl: normalizedMediaPage(pageUrl))
            }
            return
        }
        if type == "cc_gesture_start" {
            ccStartBri = UIScreen.main.brightness
            findSystemVolumeSlider()
            ccStartVol = systemVolumeSlider?.value ?? AVAudioSession.sharedInstance().outputVolume
            return
        }
        if type == "cc_brightness_delta", let delta = dict["delta"] as? Double {
            let nextBri = max(0.02, min(1.0, ccStartBri + CGFloat(delta)))
            UIScreen.main.brightness = nextBri
            showCcHud(icon: "sun", text: "Ánh sáng \(Int(round(nextBri * 100)))%", progress: Float(nextBri), autoHide: false)
            return
        }
        if type == "cc_volume_delta", let delta = dict["delta"] as? Double {
            let nextVol = max(0.0, min(1.0, ccStartVol + Float(delta)))
            findSystemVolumeSlider()
            if let slider = systemVolumeSlider {
                slider.setValue(nextVol, animated: false)
                slider.sendActions(for: .valueChanged)
            }
            let icon = nextVol <= 0.01 ? "mute" : "vol"
            showCcHud(icon: icon, text: "Âm lượng \(Int(round(nextVol * 100)))%", progress: nextVol, autoHide: false)
            return
        }
        if type == "cc_hud_show" {
            let icon = (dict["icon"] as? String) ?? "ff"
            let text = (dict["text"] as? String) ?? ""
            let prog = (dict["progress"] as? Double).map { Float($0) }
            showCcHud(icon: icon, text: text, progress: prog, autoHide: false)
            return
        }
        if type == "cc_hud_flash" {
            let icon = (dict["icon"] as? String) ?? "ff"
            let text = (dict["text"] as? String) ?? ""
            showCcHud(icon: icon, text: text, progress: nil, autoHide: true)
            return
        }
        if type == "cc_hud_hide" {
            scheduleCcHudHide()
            return
        }
        if type == "set_brightness", let val = dict["value"] as? Double {
            UIScreen.main.brightness = CGFloat(max(0.02, min(1.0, val)))
            return
        }
        if type == "set_volume", let val = dict["value"] as? Double {
            findSystemVolumeSlider()
            if let slider = systemVolumeSlider {
                slider.setValue(Float(max(0.0, min(1.0, val))), animated: false)
                slider.sendActions(for: .valueChanged)
            }
            return
        }
        if type == "media_found", let url = dict["url"] as? String {
            if AdBlockRules.shouldBlock(urlString: url) { return }
            let label = (dict["label"] as? String) ?? "Video"
            let referer = (dict["referer"] as? String) ?? ""
            if let tab = tabs.first(where: { $0.webView === message.webView })
                ?? (activeTabIdx >= 0 && activeTabIdx < tabs.count ? tabs[activeTabIdx] : nil) {
                let effectiveRef = referer.isEmpty ? tab.url : referer
                if !tab.media.contains(where: { $0.url == url }) {
                    // Prioritize HLS (.m3u8) streams at the top of the list
                    if url.lowercased().contains(".m3u8") {
                        tab.media.insert((url: url, label: label, referer: effectiveRef), at: 0)
                    } else {
                        tab.media.append((url: url, label: label, referer: effectiveRef))
                    }
                    if activeTabIdx >= 0 && activeTabIdx < tabs.count && tabs[activeTabIdx] === tab {
                        floatingMediaBtn.setTitle("▶ Xem / Tải video (\(tab.media.count))", for: .normal)
                        floatingMediaBtn.isHidden = false
                    }
                }
            }
        }
    }

    private func findSystemVolumeSlider() {
        if systemVolumeSlider == nil {
            hiddenVolumeView.showsRouteButton = false
            hiddenVolumeView.clipsToBounds = true
            hiddenVolumeView.isUserInteractionEnabled = false
            hiddenVolumeView.alpha = 0.01
            if hiddenVolumeView.superview == nil {
                view.addSubview(hiddenVolumeView)
                view.layoutIfNeeded()
            }
            systemVolumeSlider = hiddenVolumeView.subviews.first(where: { $0 is UISlider }) as? UISlider
        }
    }

    private func showCcHud(icon: String, text: String, progress: Float?, autoHide: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.ccHudHideWork?.cancel()
            self.ccHudIconView.image = Self.hudVectorIcon(for: icon)
            self.ccHudText.text = text
            if let p = progress {
                self.ccHudBarBg.isHidden = false
                self.ccHudBarWidth?.constant = CGFloat(max(0, min(1, p))) * 130.0
            } else {
                self.ccHudBarBg.isHidden = true
            }
            self.ccHudBox.isHidden = false
            self.ccHudBox.alpha = 1
            if autoHide { self.scheduleCcHudHide() }
        }
    }

    private func scheduleCcHudHide() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.ccHudHideWork?.cancel()
            let w = DispatchWorkItem { [weak self] in
                UIView.animate(withDuration: 0.22, animations: {
                    self?.ccHudBox.alpha = 0
                }) { _ in
                    self?.ccHudBox.isHidden = true
                }
            }
            self.ccHudHideWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: w)
        }
    }

    private func setWebVideoFullscreen(_ active: Bool, portrait: Bool = false) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.isWebFullscreen = active
            self.webFullscreenPortrait = portrait

            if active {
                NSLayoutConstraint.deactivate(self.superStackSafeConstraints)
                NSLayoutConstraint.activate(self.superStackFullConstraints)
                self.topBar.isHidden = true
                self.progressBar.isHidden = true
                self.dockStack.isHidden = true
                self.floatingMediaBtn.isHidden = true
                self.edgeHandleBtn.isHidden = true
                self.view.backgroundColor = .black
                self.workspaceHost.backgroundColor = .black
                self.mediaWebView?.scrollView.contentInsetAdjustmentBehavior = .never
                if self.activeTabIdx >= 0 && self.activeTabIdx < self.tabs.count {
                    self.tabs[self.activeTabIdx].webView.scrollView.contentInsetAdjustmentBehavior = .never
                }
                AppDelegate.orientationMask = portrait ? .portrait : .landscape
                if #available(iOS 16.0, *) {
                    self.setNeedsUpdateOfSupportedInterfaceOrientations()
                }
                AppDelegate.applyOrientation(portrait ? .portrait : .landscape, preferred: portrait ? .portrait : .landscapeRight)
            } else {
                if self.activeWorkspace == .media {
                    NSLayoutConstraint.deactivate(self.superStackSafeConstraints)
                    NSLayoutConstraint.activate(self.superStackFullConstraints)
                } else {
                    NSLayoutConstraint.deactivate(self.superStackFullConstraints)
                    NSLayoutConstraint.activate(self.superStackSafeConstraints)
                }
                self.topBar.isHidden = false
                self.dockStack.isHidden = false
                self.edgeHandleBtn.isHidden = false
                if self.activeTabIdx >= 0 && self.activeTabIdx < self.tabs.count {
                    let t = self.tabs[self.activeTabIdx]
                    t.webView.scrollView.contentInsetAdjustmentBehavior = .automatic
                    self.floatingMediaBtn.isHidden = t.url.isEmpty || t.media.isEmpty
                }
                self.mediaWebView?.scrollView.contentInsetAdjustmentBehavior = .never
                self.applyWebTheme()
                AppDelegate.orientationMask = .portrait
                if #available(iOS 16.0, *) {
                    self.setNeedsUpdateOfSupportedInterfaceOrientations()
                }
                AppDelegate.applyOrientation(.portrait, preferred: .portrait)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    if !self.isWebFullscreen {
                        AppDelegate.orientationMask = .allButUpsideDown
                        if #available(iOS 16.0, *) {
                            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.windows.forEach {
                                $0.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                            }
                        }
                    }
                }
            }
            if #available(iOS 11.0, *) { self.setNeedsUpdateOfHomeIndicatorAutoHidden() }
            UIView.animate(withDuration: 0.18) {
                self.setNeedsStatusBarAppearanceUpdate()
                self.view.layoutIfNeeded()
            }
            // Re-assert status bar hiding after geometry update completes (critical when Portrait Lock is ON on iOS 16-18!)
            for delay in [0.18, 0.42] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self = self, self.isWebFullscreen == active else { return }
                    self.setNeedsStatusBarAppearanceUpdate()
                    if #available(iOS 11.0, *) { self.setNeedsUpdateOfHomeIndicatorAutoHidden() }
                    self.view.layoutIfNeeded()
                }
            }
        }
    }

    // MARK: - UI Construction (Obsidian Emerald Glass Super-App)
    private func buildUI() {
        superStack.axis = .vertical
        superStack.translatesAutoresizingMaskIntoConstraints = false
        superStack.isHidden = true
        view.addSubview(superStack)
        superStackSafeConstraints = [
            superStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            superStack.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ]
        superStackFullConstraints = [
            superStack.topAnchor.constraint(equalTo: view.topAnchor),
            superStack.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ]
        NSLayoutConstraint.activate(superStackFullConstraints + [
            superStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            superStack.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        // Full-height workspaceHost (top bar removed -> replaced by retractable Right Edge Panel!)
        workspaceHost.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        superStack.addArrangedSubview(workspaceHost)

        let nv = NNNativeVideoPlayerView(frame: .zero)
        nv.translatesAutoresizingMaskIntoConstraints = false
        nv.onEvent = { [weak self] evt in
            guard let self = self else { return }
            let evType = (evt["type"] as? String) ?? ""
            if evType == "error" {
                self.nativeVideoVisualRequested = false
                self.setMediaWebViewTransparent(false)
            }
            DispatchQueue.main.async {
                if UIApplication.shared.applicationState == .background && evType == "timeupdate" {
                    return
                }
                guard let data = try? JSONSerialization.data(withJSONObject: evt),
                      let rawJson = String(data: data, encoding: .utf8) else { return }
                let jsonStr = self.escapeJsonForJsEval(rawJson)
                self.mediaWebView?.evaluateJavaScript("window.__nnNativeVideoEvent && window.__nnNativeVideoEvent(\(jsonStr));", completionHandler: nil)
            }
        }
        self.nativeVideoView = nv

        mediaWebView = makeDirectEcoWebView()
        cloudWebView = makeDirectEcoWebView()
        cloudWebView.isHidden = true

        shellStack.axis = .vertical
        shellStack.translatesAutoresizingMaskIntoConstraints = false
        shellStack.isHidden = true

        [nv, mediaWebView!, shellStack, cloudWebView!].forEach { sub in
            workspaceHost.addSubview(sub)
            NSLayoutConstraint.activate([
                sub.topAnchor.constraint(equalTo: workspaceHost.topAnchor),
                sub.bottomAnchor.constraint(equalTo: workspaceHost.bottomAnchor),
                sub.leadingAnchor.constraint(equalTo: workspaceHost.leadingAnchor),
                sub.trailingAnchor.constraint(equalTo: workspaceHost.trailingAnchor)
            ])
        }

        // Top Bar
        topBar.backgroundColor = UIColor(red: 0.047, green: 0.067, blue: 0.11, alpha: 1)
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.heightAnchor.constraint(equalToConstant: 52).isActive = true

        vpnPill.setTitle("● VPN", for: .normal)
        vpnPill.titleLabel?.font = .boldSystemFont(ofSize: 11.5)
        vpnPill.backgroundColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.14)
        vpnPill.layer.cornerRadius = 14
        vpnPill.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        vpnPill.addTarget(self, action: #selector(toggleVpnTapped), for: .touchUpInside)

        omnibox.placeholder = "Tìm Cốc Cốc hoặc nhập địa chỉ web..."
        omnibox.textColor = .white
        omnibox.font = .systemFont(ofSize: 14)
        omnibox.backgroundColor = UIColor(red: 0.082, green: 0.11, blue: 0.173, alpha: 1)
        omnibox.layer.cornerRadius = 18
        omnibox.layer.borderWidth = 1
        omnibox.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
        omnibox.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        omnibox.leftViewMode = .always
        omnibox.clearButtonMode = .whileEditing
        omnibox.keyboardType = .webSearch
        omnibox.returnKeyType = .go
        omnibox.autocapitalizationType = .none
        omnibox.autocorrectionType = .no
        omnibox.delegate = self

        reloadBtn.setImage(NNIconKit.image(.reload, size: 18, strokeWidth: 2.0), for: .normal)
        reloadBtn.tintColor = .lightGray
        reloadBtn.addTarget(self, action: #selector(reloadTapped), for: .touchUpInside)

        let topRow = UIStackView(arrangedSubviews: [vpnPill, omnibox, reloadBtn])
        topRow.axis = .horizontal
        topRow.spacing = 8
        topRow.alignment = .center
        topRow.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(topRow)
        NSLayoutConstraint.activate([
            topRow.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 10),
            topRow.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -10),
            topRow.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            omnibox.heightAnchor.constraint(equalToConstant: 36),
            reloadBtn.widthAnchor.constraint(equalToConstant: 34)
        ])
        shellStack.addArrangedSubview(topBar)

        progressBar.progressTintColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1)
        progressBar.trackTintColor = .clear
        progressBar.isHidden = true
        shellStack.addArrangedSubview(progressBar)

        // Stage
        stageView.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        shellStack.addArrangedSubview(stageView)

        buildNewTabDashboard()
        newTabView.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        newTabView.isOpaque = true
        stageView.addSubview(newTabView)
        newTabView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            newTabView.topAnchor.constraint(equalTo: stageView.topAnchor),
            newTabView.bottomAnchor.constraint(equalTo: stageView.bottomAnchor),
            newTabView.leadingAnchor.constraint(equalTo: stageView.leadingAnchor),
            newTabView.trailingAnchor.constraint(equalTo: stageView.trailingAnchor)
        ])

        floatingMediaBtn.setTitle("▶ Xem / Tải video", for: .normal)
        floatingMediaBtn.setTitleColor(.white, for: .normal)
        floatingMediaBtn.titleLabel?.font = .boldSystemFont(ofSize: 13)
        floatingMediaBtn.backgroundColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.96)
        floatingMediaBtn.layer.cornerRadius = 18
        floatingMediaBtn.contentEdgeInsets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)
        floatingMediaBtn.isHidden = true
        floatingMediaBtn.translatesAutoresizingMaskIntoConstraints = false
        floatingMediaBtn.addTarget(self, action: #selector(showMediaSheet), for: .touchUpInside)
        stageView.addSubview(floatingMediaBtn)
        NSLayoutConstraint.activate([
            floatingMediaBtn.trailingAnchor.constraint(equalTo: stageView.trailingAnchor, constant: -14),
            floatingMediaBtn.bottomAnchor.constraint(equalTo: stageView.bottomAnchor, constant: -14)
        ])

        shieldToast.font = .boldSystemFont(ofSize: 12)
        shieldToast.textColor = UIColor(red: 0.43, green: 0.91, blue: 0.72, alpha: 1)
        shieldToast.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 0.94)
        shieldToast.layer.cornerRadius = 14
        shieldToast.layer.masksToBounds = true
        shieldToast.layer.borderWidth = 1
        shieldToast.layer.borderColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.45).cgColor
        shieldToast.textAlignment = .center
        shieldToast.isHidden = true
        shieldToast.translatesAutoresizingMaskIntoConstraints = false
        stageView.addSubview(shieldToast)
        NSLayoutConstraint.activate([
            shieldToast.centerXAnchor.constraint(equalTo: stageView.centerXAnchor),
            shieldToast.topAnchor.constraint(equalTo: stageView.topAnchor, constant: 10),
            shieldToast.heightAnchor.constraint(equalToConstant: 28)
        ])

        // Bottom Dock
        dockStack.axis = .horizontal
        dockStack.distribution = .fillEqually
        dockStack.backgroundColor = UIColor(red: 0.043, green: 0.059, blue: 0.098, alpha: 1)
        dockStack.heightAnchor.constraint(equalToConstant: 50).isActive = true

        let backBtn = makeDockSymbolButton(.back, action: #selector(backTapped))
        let fwdBtn = makeDockSymbolButton(.forward, action: #selector(fwdTapped))
        let homeBtn = makeDockSymbolButton(.home, action: #selector(homeTapped))

        tabCountBtn.setTitle("[ 1 ]", for: .normal)
        tabCountBtn.setTitleColor(.white, for: .normal)
        tabCountBtn.titleLabel?.font = .boldSystemFont(ofSize: 13.5)
        tabCountBtn.addTarget(self, action: #selector(showTabManager), for: .touchUpInside)

        let menuBtn = makeDockSymbolButton(.menu, action: #selector(showToolsMenu))
        dockIconButtons = [backBtn, fwdBtn, homeBtn, menuBtn]
        [backBtn, fwdBtn, homeBtn, tabCountBtn, menuBtn].forEach { dockStack.addArrangedSubview($0) }
        shellStack.addArrangedSubview(dockStack)

        topBarBorder.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(topBarBorder)
        NSLayoutConstraint.activate([
            topBarBorder.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
            topBarBorder.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            topBarBorder.bottomAnchor.constraint(equalTo: topBar.bottomAnchor),
            topBarBorder.heightAnchor.constraint(equalToConstant: 0.5)
        ])

        dockBorder.translatesAutoresizingMaskIntoConstraints = false
        dockStack.addSubview(dockBorder)
        NSLayoutConstraint.activate([
            dockBorder.leadingAnchor.constraint(equalTo: dockStack.leadingAnchor),
            dockBorder.trailingAnchor.constraint(equalTo: dockStack.trailingAnchor),
            dockBorder.topAnchor.constraint(equalTo: dockStack.topAnchor),
            dockBorder.heightAnchor.constraint(equalToConstant: 0.5)
        ])

        // Retractable Right-Edge Ecosystem Panel (tucked neatly into right screen edge)
        buildRightEdgePanel()

        // Native Cốc Cốc Gesture HUD (floats cleanly above all WebViews/iframes)
        ccHudBox.backgroundColor = UIColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 0.9)
        ccHudBox.layer.cornerRadius = 16
        ccHudBox.layer.borderWidth = 1
        ccHudBox.layer.borderColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.55).cgColor
        ccHudBox.isHidden = true
        ccHudBox.isUserInteractionEnabled = false
        ccHudBox.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(ccHudBox)

        ccHudIconView.contentMode = .scaleAspectFit
        ccHudIconView.tintColor = UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1)
        ccHudIconView.translatesAutoresizingMaskIntoConstraints = false
        ccHudIconView.heightAnchor.constraint(equalToConstant: 24).isActive = true
        ccHudText.font = .monospacedDigitSystemFont(ofSize: 13.5, weight: .bold)
        ccHudText.textColor = .white
        ccHudText.textAlignment = .center
        ccHudBarBg.backgroundColor = UIColor(white: 1, alpha: 0.18)
        ccHudBarBg.layer.cornerRadius = 2.5
        ccHudBarBg.translatesAutoresizingMaskIntoConstraints = false
        ccHudBarBg.heightAnchor.constraint(equalToConstant: 5).isActive = true
        ccHudBarBg.widthAnchor.constraint(equalToConstant: 130).isActive = true
        ccHudBarFill.backgroundColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1)
        ccHudBarFill.layer.cornerRadius = 2.5
        ccHudBarFill.translatesAutoresizingMaskIntoConstraints = false
        ccHudBarBg.addSubview(ccHudBarFill)
        let wCon = ccHudBarFill.widthAnchor.constraint(equalToConstant: 65)
        ccHudBarWidth = wCon
        NSLayoutConstraint.activate([
            ccHudBarFill.leadingAnchor.constraint(equalTo: ccHudBarBg.leadingAnchor),
            ccHudBarFill.topAnchor.constraint(equalTo: ccHudBarBg.topAnchor),
            ccHudBarFill.bottomAnchor.constraint(equalTo: ccHudBarBg.bottomAnchor),
            wCon
        ])
        let ccStack = UIStackView(arrangedSubviews: [ccHudIconView, ccHudText, ccHudBarBg])
        ccStack.axis = .vertical
        ccStack.spacing = 6
        ccStack.alignment = .fill
        ccStack.translatesAutoresizingMaskIntoConstraints = false
        ccHudBox.addSubview(ccStack)
        NSLayoutConstraint.activate([
            ccHudBox.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            ccHudBox.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -36),
            ccHudBox.widthAnchor.constraint(greaterThanOrEqualToConstant: 162),
            ccStack.topAnchor.constraint(equalTo: ccHudBox.topAnchor, constant: 12),
            ccStack.bottomAnchor.constraint(equalTo: ccHudBox.bottomAnchor, constant: -12),
            ccStack.leadingAnchor.constraint(equalTo: ccHudBox.leadingAnchor, constant: 16),
            ccStack.trailingAnchor.constraint(equalTo: ccHudBox.trailingAnchor, constant: -16)
        ])
        findSystemVolumeSlider()

        // Auth Overlay
        authOverlay.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        authOverlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(authOverlay)
        NSLayoutConstraint.activate([
            authOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            authOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            authOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            authOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    private func buildRightEdgePanel() {
        // Subtle dim backdrop when panel is open
        edgeBackdrop.backgroundColor = UIColor(white: 0, alpha: 0.32)
        edgeBackdrop.isHidden = true
        edgeBackdrop.translatesAutoresizingMaskIntoConstraints = false
        edgeBackdrop.addTarget(self, action: #selector(edgeBackdropTapped), for: .touchUpInside)
        view.addSubview(edgeBackdrop)
        NSLayoutConstraint.activate([
            edgeBackdrop.topAnchor.constraint(equalTo: view.topAnchor),
            edgeBackdrop.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            edgeBackdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            edgeBackdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        // Sleek Floating Vertical Liquid Glass Edge Capsule (62pt wide — 100% parity with Android)
        edgePanelView.backgroundColor = UIColor(red: 0.055, green: 0.063, blue: 0.086, alpha: 0.54)
        edgePanelView.layer.cornerRadius = 22
        edgePanelView.layer.masksToBounds = true
        edgePanelView.layer.borderWidth = 0.9
        edgePanelView.layer.borderColor = UIColor(white: 1, alpha: 0.18).cgColor
        edgePanelView.isHidden = true
        edgePanelView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(edgePanelView)

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        blur.translatesAutoresizingMaskIntoConstraints = false
        edgePanelView.addSubview(blur)
        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: edgePanelView.topAnchor),
            blur.bottomAnchor.constraint(equalTo: edgePanelView.bottomAnchor),
            blur.leadingAnchor.constraint(equalTo: edgePanelView.leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: edgePanelView.trailingAnchor)
        ])

        let panelStack = UIStackView()
        panelStack.axis = .vertical
        panelStack.spacing = 6
        panelStack.translatesAutoresizingMaskIntoConstraints = false
        edgePanelView.addSubview(panelStack)

        let ecoSpecs: [(String, NNIconKind)] = [
            ("Media", .media),
            ("Web", .web),
            ("Cloud", .cloud)
        ]
        for (idx, item) in ecoSpecs.enumerated() {
            let b = UIButton(type: .system)
            b.tag = idx
            b.layer.cornerRadius = 15
            b.translatesAutoresizingMaskIntoConstraints = false
            b.heightAnchor.constraint(equalToConstant: 48).isActive = true
            b.addTarget(self, action: #selector(ecoPillTapped(_:)), for: .touchUpInside)

            let iv = UIImageView(image: NNIconKit.image(item.1, size: 19, strokeWidth: 1.85))
            iv.contentMode = .scaleAspectFit
            iv.isUserInteractionEnabled = false
            iv.translatesAutoresizingMaskIntoConstraints = false

            let lbl = UILabel()
            lbl.text = item.0
            lbl.font = .boldSystemFont(ofSize: 9.5)
            lbl.textAlignment = .center
            lbl.isUserInteractionEnabled = false
            lbl.translatesAutoresizingMaskIntoConstraints = false

            b.addSubview(iv)
            b.addSubview(lbl)
            NSLayoutConstraint.activate([
                iv.topAnchor.constraint(equalTo: b.topAnchor, constant: 7),
                iv.centerXAnchor.constraint(equalTo: b.centerXAnchor),
                iv.widthAnchor.constraint(equalToConstant: 20),
                iv.heightAnchor.constraint(equalToConstant: 19),

                lbl.topAnchor.constraint(equalTo: iv.bottomAnchor, constant: 3),
                lbl.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: 2),
                lbl.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -2)
            ])
            panelStack.addArrangedSubview(b)
            ecoButtons.append(b)
        }

        let trailingCon = edgePanelView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: 96)
        self.edgePanelTrailingConstraint = trailingCon
        NSLayoutConstraint.activate([
            trailingCon,
            edgePanelView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            edgePanelView.widthAnchor.constraint(equalToConstant: 62),
            panelStack.topAnchor.constraint(equalTo: edgePanelView.topAnchor, constant: 6),
            panelStack.bottomAnchor.constraint(equalTo: edgePanelView.bottomAnchor, constant: -6),
            panelStack.leadingAnchor.constraint(equalTo: edgePanelView.leadingAnchor, constant: 6),
            panelStack.trailingAnchor.constraint(equalTo: edgePanelView.trailingAnchor, constant: -6)
        ])

        // Ultra-subtle translucent Liquid Platinum Right-Edge Handle Pill (tap OR swipe left to open!)
        edgeHandleBtn.isHidden = true
        edgeHandleBtn.backgroundColor = .clear
        edgeHandleBtn.translatesAutoresizingMaskIntoConstraints = false
        edgeHandleBtn.addTarget(self, action: #selector(edgeHandleTapped), for: .touchUpInside)
        let swipeLeft = UISwipeGestureRecognizer(target: self, action: #selector(edgeHandleTapped))
        swipeLeft.direction = .left
        edgeHandleBtn.addGestureRecognizer(swipeLeft)
        view.addSubview(edgeHandleBtn)

        let visibleBar = UIView()
        visibleBar.backgroundColor = UIColor(red: 0.886, green: 0.910, blue: 0.941, alpha: 0.62)
        visibleBar.layer.cornerRadius = 2
        visibleBar.layer.borderWidth = 0.5
        visibleBar.layer.borderColor = UIColor(white: 1, alpha: 0.35).cgColor
        visibleBar.layer.shadowColor = UIColor(white: 1, alpha: 0.45).cgColor
        visibleBar.layer.shadowOpacity = 0.55
        visibleBar.layer.shadowRadius = 3
        visibleBar.isUserInteractionEnabled = false
        visibleBar.translatesAutoresizingMaskIntoConstraints = false
        edgeHandleBtn.addSubview(visibleBar)

        NSLayoutConstraint.activate([
            edgeHandleBtn.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            edgeHandleBtn.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            edgeHandleBtn.widthAnchor.constraint(equalToConstant: 22),
            edgeHandleBtn.heightAnchor.constraint(equalToConstant: 80),

            visibleBar.trailingAnchor.constraint(equalTo: edgeHandleBtn.trailingAnchor, constant: -2),
            visibleBar.centerYAnchor.constraint(equalTo: edgeHandleBtn.centerYAnchor),
            visibleBar.widthAnchor.constraint(equalToConstant: 4),
            visibleBar.heightAnchor.constraint(equalToConstant: 48)
        ])

        buildServerOutageOverlay()
    }

    // MARK: - Unified Obsidian & Liquid Platinum Offline Hub + Native Offline Music Player
    private func buildServerOutageOverlay() {
        serverOutageOverlay.isHidden = true
        serverOutageOverlay.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 0.99)
        serverOutageOverlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(serverOutageOverlay)

        let rootScroll = UIScrollView()
        rootScroll.showsVerticalScrollIndicator = false
        rootScroll.alwaysBounceVertical = true
        rootScroll.translatesAutoresizingMaskIntoConstraints = false
        serverOutageOverlay.addSubview(rootScroll)

        let rootStack = UIStackView()
        rootStack.axis = .vertical
        rootStack.spacing = 14
        rootStack.alignment = .fill
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootScroll.addSubview(rootStack)

        // 1. Top Obsidian Frosted Glass Status Card
        let card = UIView()
        card.backgroundColor = UIColor(red: 0.071, green: 0.086, blue: 0.118, alpha: 0.92)
        card.layer.cornerRadius = 22
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor(white: 1, alpha: 0.13).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        let headerRow = UIStackView()
        headerRow.axis = .horizontal
        headerRow.spacing = 12
        headerRow.alignment = .center

        let badgeBox = UIView()
        badgeBox.backgroundColor = UIColor(white: 1, alpha: 0.08)
        badgeBox.layer.cornerRadius = 14
        badgeBox.layer.borderWidth = 0.8
        badgeBox.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
        badgeBox.translatesAutoresizingMaskIntoConstraints = false
        badgeBox.widthAnchor.constraint(equalToConstant: 42).isActive = true
        badgeBox.heightAnchor.constraint(equalToConstant: 42).isActive = true

        outageSpinner.color = UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1.0)
        outageSpinner.hidesWhenStopped = false
        outageSpinner.translatesAutoresizingMaskIntoConstraints = false
        badgeBox.addSubview(outageSpinner)
        NSLayoutConstraint.activate([
            outageSpinner.centerXAnchor.constraint(equalTo: badgeBox.centerXAnchor),
            outageSpinner.centerYAnchor.constraint(equalTo: badgeBox.centerYAnchor)
        ])

        let titleCol = UIStackView()
        titleCol.axis = .vertical
        titleCol.spacing = 3

        outageTitleLabel.text = "Chế độ Ngoại tuyến"
        outageTitleLabel.font = .systemFont(ofSize: 17, weight: .bold)
        outageTitleLabel.textColor = UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 1.0)
        outageTitleLabel.textAlignment = .left
        outageTitleLabel.numberOfLines = 2

        outageDescLabel.text = "Không có kết nối Internet. Bạn vẫn có thể phát toàn bộ nhạc đã tải bên dưới."
        outageDescLabel.font = .systemFont(ofSize: 12.5, weight: .regular)
        outageDescLabel.textColor = UIColor(red: 0.580, green: 0.639, blue: 0.722, alpha: 1.0)
        outageDescLabel.textAlignment = .left
        outageDescLabel.numberOfLines = 0

        titleCol.addArrangedSubview(outageTitleLabel)
        titleCol.addArrangedSubview(outageDescLabel)
        headerRow.addArrangedSubview(badgeBox)
        headerRow.addArrangedSubview(titleCol)

        outageCountdownLabel.text = "Tự động kết nối lại khi có mạng • 30s"
        outageCountdownLabel.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        outageCountdownLabel.textColor = UIColor(red: 0.796, green: 0.835, blue: 0.882, alpha: 1.0)
        outageCountdownLabel.textAlignment = .center
        outageCountdownLabel.backgroundColor = UIColor(white: 1, alpha: 0.06)
        outageCountdownLabel.layer.cornerRadius = 11
        outageCountdownLabel.layer.borderWidth = 0.7
        outageCountdownLabel.layer.borderColor = UIColor(white: 1, alpha: 0.10).cgColor
        outageCountdownLabel.clipsToBounds = true
        outageCountdownLabel.translatesAutoresizingMaskIntoConstraints = false

        outageRetryNowBtn.setTitle("  Thử kết nối lại", for: .normal)
        outageRetryNowBtn.setImage(NNIconKit.image(.reload, size: 15, strokeWidth: 2.0), for: .normal)
        outageRetryNowBtn.tintColor = UIColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1.0)
        outageRetryNowBtn.setTitleColor(UIColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1.0), for: .normal)
        outageRetryNowBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        outageRetryNowBtn.backgroundColor = UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 0.96)
        outageRetryNowBtn.layer.cornerRadius = 13
        outageRetryNowBtn.addTarget(self, action: #selector(outageRetryNowTapped), for: .touchUpInside)

        outageYouTubeBtn.setTitle("  Mở YouTube gốc", for: .normal)
        outageYouTubeBtn.setImage(NNIconKit.image(.play, size: 14, strokeWidth: 2.0), for: .normal)
        outageYouTubeBtn.tintColor = UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1.0)
        outageYouTubeBtn.setTitleColor(UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1.0), for: .normal)
        outageYouTubeBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        outageYouTubeBtn.backgroundColor = UIColor(white: 1, alpha: 0.08)
        outageYouTubeBtn.layer.cornerRadius = 13
        outageYouTubeBtn.layer.borderWidth = 1
        outageYouTubeBtn.layer.borderColor = UIColor(white: 1, alpha: 0.15).cgColor
        outageYouTubeBtn.isHidden = true
        outageYouTubeBtn.addTarget(self, action: #selector(switchToStandaloneYouTubeTapped), for: .touchUpInside)

        let cardStack = UIStackView(arrangedSubviews: [
            headerRow,
            outageCountdownLabel,
            outageRetryNowBtn,
            outageYouTubeBtn
        ])
        cardStack.axis = .vertical
        cardStack.spacing = 12
        cardStack.alignment = .fill
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(cardStack)
        NSLayoutConstraint.activate([
            cardStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            cardStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18),
            cardStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            cardStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            outageCountdownLabel.heightAnchor.constraint(equalToConstant: 34),
            outageRetryNowBtn.heightAnchor.constraint(equalToConstant: 44),
            outageYouTubeBtn.heightAnchor.constraint(equalToConstant: 44)
        ])

        // 2. Native Offline Music Player Card (100% Airplane Mode playback via NNNativeAudioEngine!)
        outageOfflineCard.backgroundColor = UIColor(red: 0.071, green: 0.086, blue: 0.118, alpha: 0.92)
        outageOfflineCard.layer.cornerRadius = 22
        outageOfflineCard.layer.borderWidth = 1
        outageOfflineCard.layer.borderColor = UIColor(white: 1, alpha: 0.13).cgColor
        outageOfflineCard.isHidden = true
        outageOfflineCard.translatesAutoresizingMaskIntoConstraints = false

        let offHeadRow = UIStackView()
        offHeadRow.axis = .horizontal
        offHeadRow.spacing = 8
        offHeadRow.alignment = .center

        let offIcon = UIImageView(image: NNIconKit.image(.downloadTray, size: 16, strokeWidth: 1.9))
        offIcon.tintColor = UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1.0)
        offIcon.translatesAutoresizingMaskIntoConstraints = false
        offIcon.widthAnchor.constraint(equalToConstant: 18).isActive = true
        offIcon.heightAnchor.constraint(equalToConstant: 18).isActive = true

        outageOfflineHeaderLabel.text = "NHẠC ĐÃ TẢI TRÊN MÁY"
        outageOfflineHeaderLabel.font = .systemFont(ofSize: 12, weight: .bold)
        outageOfflineHeaderLabel.textColor = UIColor(red: 0.886, green: 0.910, blue: 0.941, alpha: 1.0)

        outagePlayAllBtn.setTitle("Phát tất cả", for: .normal)
        outagePlayAllBtn.setTitleColor(UIColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1.0), for: .normal)
        outagePlayAllBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        outagePlayAllBtn.backgroundColor = UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 0.96)
        outagePlayAllBtn.layer.cornerRadius = 14
        outagePlayAllBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        outagePlayAllBtn.addTarget(self, action: #selector(outagePlayAllOfflineTapped), for: .touchUpInside)

        offHeadRow.addArrangedSubview(offIcon)
        offHeadRow.addArrangedSubview(outageOfflineHeaderLabel)
        offHeadRow.addArrangedSubview(UIView())
        offHeadRow.addArrangedSubview(outagePlayAllBtn)

        // Compact Now Playing Bar inside Offline Card
        outageOfflineNowPlayingBar.backgroundColor = UIColor(white: 1, alpha: 0.08)
        outageOfflineNowPlayingBar.layer.cornerRadius = 15
        outageOfflineNowPlayingBar.layer.borderWidth = 0.8
        outageOfflineNowPlayingBar.layer.borderColor = UIColor(white: 1, alpha: 0.16).cgColor
        outageOfflineNowPlayingBar.isHidden = true

        outageNowTitleLabel.font = .systemFont(ofSize: 13.5, weight: .bold)
        outageNowTitleLabel.textColor = .white
        outageNowTitleLabel.lineBreakMode = .byTruncatingTail

        outageNowArtistLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        outageNowArtistLabel.textColor = UIColor(red: 0.64, green: 0.71, blue: 0.80, alpha: 1.0)
        outageNowArtistLabel.lineBreakMode = .byTruncatingTail

        let nowTextCol = UIStackView(arrangedSubviews: [outageNowTitleLabel, outageNowArtistLabel])
        nowTextCol.axis = .vertical
        nowTextCol.spacing = 2

        outagePlayPauseBtn.setImage(NNIconKit.image(.pause, size: 16, strokeWidth: 2.0), for: .normal)
        outagePlayPauseBtn.tintColor = UIColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1.0)
        outagePlayPauseBtn.backgroundColor = UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 0.96)
        outagePlayPauseBtn.layer.cornerRadius = 17
        outagePlayPauseBtn.translatesAutoresizingMaskIntoConstraints = false
        outagePlayPauseBtn.widthAnchor.constraint(equalToConstant: 34).isActive = true
        outagePlayPauseBtn.heightAnchor.constraint(equalToConstant: 34).isActive = true
        outagePlayPauseBtn.addTarget(self, action: #selector(outageTogglePlayPauseTapped), for: .touchUpInside)

        outageNextBtn.setImage(NNIconKit.image(.seekForward, size: 15, strokeWidth: 2.0), for: .normal)
        outageNextBtn.tintColor = .white
        outageNextBtn.backgroundColor = UIColor(white: 1, alpha: 0.10)
        outageNextBtn.layer.cornerRadius = 17
        outageNextBtn.translatesAutoresizingMaskIntoConstraints = false
        outageNextBtn.widthAnchor.constraint(equalToConstant: 34).isActive = true
        outageNextBtn.heightAnchor.constraint(equalToConstant: 34).isActive = true
        outageNextBtn.addTarget(self, action: #selector(outagePlayNextOfflineTapped), for: .touchUpInside)

        let nowRow = UIStackView(arrangedSubviews: [nowTextCol, outagePlayPauseBtn, outageNextBtn])
        nowRow.axis = .horizontal
        nowRow.spacing = 8
        nowRow.alignment = .center
        nowRow.translatesAutoresizingMaskIntoConstraints = false
        outageOfflineNowPlayingBar.addSubview(nowRow)
        NSLayoutConstraint.activate([
            nowRow.topAnchor.constraint(equalTo: outageOfflineNowPlayingBar.topAnchor, constant: 10),
            nowRow.bottomAnchor.constraint(equalTo: outageOfflineNowPlayingBar.bottomAnchor, constant: -10),
            nowRow.leadingAnchor.constraint(equalTo: outageOfflineNowPlayingBar.leadingAnchor, constant: 12),
            nowRow.trailingAnchor.constraint(equalTo: outageOfflineNowPlayingBar.trailingAnchor, constant: -10)
        ])

        // Built-in 48kHz Hardware DAC Preset Bar (all 12 presets, instant 0ms switch in Offline/Airplane Mode!)
        outageDacScroll.showsHorizontalScrollIndicator = false
        outageDacScroll.translatesAutoresizingMaskIntoConstraints = false
        outageDacStack.axis = .horizontal
        outageDacStack.spacing = 6
        outageDacStack.alignment = .center
        outageDacStack.translatesAutoresizingMaskIntoConstraints = false
        outageDacScroll.addSubview(outageDacStack)
        NSLayoutConstraint.activate([
            outageDacScroll.heightAnchor.constraint(equalToConstant: 34),
            outageDacStack.topAnchor.constraint(equalTo: outageDacScroll.contentLayoutGuide.topAnchor),
            outageDacStack.bottomAnchor.constraint(equalTo: outageDacScroll.contentLayoutGuide.bottomAnchor),
            outageDacStack.leadingAnchor.constraint(equalTo: outageDacScroll.contentLayoutGuide.leadingAnchor),
            outageDacStack.trailingAnchor.constraint(equalTo: outageDacScroll.contentLayoutGuide.trailingAnchor),
            outageDacStack.heightAnchor.constraint(equalTo: outageDacScroll.frameLayoutGuide.heightAnchor)
        ])
        let dacOrder: [(String, String)] = [
            ("hifi", "DAC: Hi-Fi"),
            ("apple_lossless", "Apple Lossless"),
            ("apple_spatial", "Spatial 3D"),
            ("studio", "Studio"),
            ("vocal", "Vocal"),
            ("bass", "Deep Bass"),
            ("edm", "EDM / Club"),
            ("acoustic", "Acoustic"),
            ("lofi", "Lofi"),
            ("concert", "Concert 3D"),
            ("night", "Night"),
            ("flat", "Nguyên bản")
        ]
        outageDacButtons.removeAll()
        for (idx, item) in dacOrder.enumerated() {
            let db = UIButton(type: .system)
            db.tag = idx
            db.setTitle(item.1, for: .normal)
            db.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .bold)
            db.layer.cornerRadius = 15
            db.layer.borderWidth = 0.8
            db.contentEdgeInsets = UIEdgeInsets(top: 6, left: 11, bottom: 6, right: 11)
            db.addTarget(self, action: #selector(outageDacPresetTapped(_:)), for: .touchUpInside)
            outageDacStack.addArrangedSubview(db)
            outageDacButtons.append((key: item.0, btn: db))
        }

        outageOfflineStack.axis = .vertical
        outageOfflineStack.spacing = 6
        outageOfflineStack.alignment = .fill
        outageOfflineStack.translatesAutoresizingMaskIntoConstraints = false

        let offCardStack = UIStackView(arrangedSubviews: [offHeadRow, outageDacScroll, outageOfflineNowPlayingBar, outageOfflineStack])
        offCardStack.axis = .vertical
        offCardStack.spacing = 12
        offCardStack.alignment = .fill
        offCardStack.translatesAutoresizingMaskIntoConstraints = false
        outageOfflineCard.addSubview(offCardStack)
        NSLayoutConstraint.activate([
            offCardStack.topAnchor.constraint(equalTo: outageOfflineCard.topAnchor, constant: 16),
            offCardStack.bottomAnchor.constraint(equalTo: outageOfflineCard.bottomAnchor, constant: -16),
            offCardStack.leadingAnchor.constraint(equalTo: outageOfflineCard.leadingAnchor, constant: 14),
            offCardStack.trailingAnchor.constraint(equalTo: outageOfflineCard.trailingAnchor, constant: -14)
        ])

        rootStack.addArrangedSubview(card)
        rootStack.addArrangedSubview(outageOfflineCard)

        // Compact floating pill while browsing standalone YouTube to jump back to N&N / Offline Music anytime
        youtubeReturnPill.isHidden = true
        youtubeReturnPill.setTitle("  N&N • Nhạc Offline", for: .normal)
        youtubeReturnPill.setImage(NNIconKit.image(.reload, size: 13, strokeWidth: 2.0), for: .normal)
        youtubeReturnPill.tintColor = .white
        youtubeReturnPill.setTitleColor(.white, for: .normal)
        youtubeReturnPill.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .bold)
        youtubeReturnPill.backgroundColor = UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 0.90)
        youtubeReturnPill.layer.cornerRadius = 18
        youtubeReturnPill.layer.borderWidth = 1
        youtubeReturnPill.layer.borderColor = UIColor(white: 1, alpha: 0.20).cgColor
        youtubeReturnPill.contentEdgeInsets = UIEdgeInsets(top: 7, left: 13, bottom: 7, right: 13)
        youtubeReturnPill.translatesAutoresizingMaskIntoConstraints = false
        youtubeReturnPill.addTarget(self, action: #selector(returnFromStandaloneYouTubeTapped), for: .touchUpInside)
        view.addSubview(youtubeReturnPill)

        NSLayoutConstraint.activate([
            serverOutageOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            serverOutageOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            serverOutageOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            serverOutageOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            rootScroll.topAnchor.constraint(equalTo: serverOutageOverlay.safeAreaLayoutGuide.topAnchor),
            rootScroll.bottomAnchor.constraint(equalTo: serverOutageOverlay.safeAreaLayoutGuide.bottomAnchor),
            rootScroll.leadingAnchor.constraint(equalTo: serverOutageOverlay.leadingAnchor),
            rootScroll.trailingAnchor.constraint(equalTo: serverOutageOverlay.trailingAnchor),

            rootStack.topAnchor.constraint(equalTo: rootScroll.contentLayoutGuide.topAnchor, constant: 24),
            rootStack.bottomAnchor.constraint(equalTo: rootScroll.contentLayoutGuide.bottomAnchor, constant: -28),
            rootStack.leadingAnchor.constraint(equalTo: rootScroll.frameLayoutGuide.leadingAnchor, constant: 18),
            rootStack.trailingAnchor.constraint(equalTo: rootScroll.frameLayoutGuide.trailingAnchor, constant: -18),

            youtubeReturnPill.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -14),
            youtubeReturnPill.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -62)
        ])
    }

    private func reloadOutageOfflineTracksUI() {
        outageOfflineTracks = NNNativeAudioEngine.shared.listOfflineMetadata()
        for sub in outageOfflineStack.arrangedSubviews {
            outageOfflineStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        guard !outageOfflineTracks.isEmpty else {
            outageOfflineCard.isHidden = true
            return
        }
        outageOfflineCard.isHidden = false
        outageOfflineHeaderLabel.text = "NHẠC ĐÃ TẢI TRÊN MÁY (\(outageOfflineTracks.count))"
        let activeVid = NNNativeAudioEngine.shared.isActive ? NNNativeAudioEngine.shared.currentVideoId : ""

        for (idx, rec) in outageOfflineTracks.enumerated() {
            let vid = (rec["id"] as? String) ?? ""
            let title = (rec["title"] as? String) ?? "Untitled"
            let artist = (rec["channel"] as? String) ?? "N&N Music"
            let abr = (rec["abr"] as? Int) ?? 128
            let bytes = (rec["sizeBytes"] as? Int64) ?? Int64((rec["sizeBytes"] as? Int) ?? 0)
            let mbStr = bytes > 0 ? String(format: " • %.1f MB", Double(bytes) / 1_048_576.0) : ""
            let isCurrent = !activeVid.isEmpty && activeVid == vid

            let rowBtn = UIButton(type: .system)
            rowBtn.tag = idx
            rowBtn.backgroundColor = isCurrent ? UIColor(white: 1, alpha: 0.14) : UIColor(white: 1, alpha: 0.045)
            rowBtn.layer.cornerRadius = 13
            rowBtn.layer.borderWidth = 0.7
            rowBtn.layer.borderColor = isCurrent
                ? UIColor(white: 1, alpha: 0.34).cgColor
                : UIColor(white: 1, alpha: 0.08).cgColor
            rowBtn.addTarget(self, action: #selector(outageOfflineTrackTapped(_:)), for: .touchUpInside)

            let playBadge = UIImageView(image: NNIconKit.image(isCurrent ? .pause : .play, size: 14, strokeWidth: 2.0))
            playBadge.tintColor = isCurrent ? UIColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1.0) : UIColor(red: 0.886, green: 0.910, blue: 0.941, alpha: 1.0)
            playBadge.contentMode = .center
            playBadge.backgroundColor = isCurrent ? UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 0.96) : UIColor(white: 1, alpha: 0.08)
            playBadge.layer.cornerRadius = 15
            playBadge.isUserInteractionEnabled = false
            playBadge.translatesAutoresizingMaskIntoConstraints = false
            playBadge.widthAnchor.constraint(equalToConstant: 30).isActive = true
            playBadge.heightAnchor.constraint(equalToConstant: 30).isActive = true

            let tLbl = UILabel()
            tLbl.text = title
            tLbl.font = .systemFont(ofSize: 13.5, weight: .semibold)
            tLbl.textColor = .white
            tLbl.lineBreakMode = .byTruncatingTail
            tLbl.isUserInteractionEnabled = false

            let sLbl = UILabel()
            sLbl.text = "\(artist) • \(abr)kbps\(mbStr)"
            sLbl.font = .systemFont(ofSize: 11.5, weight: .regular)
            sLbl.textColor = UIColor(red: 0.580, green: 0.639, blue: 0.722, alpha: 1.0)
            sLbl.lineBreakMode = .byTruncatingTail
            sLbl.isUserInteractionEnabled = false

            let textCol = UIStackView(arrangedSubviews: [tLbl, sLbl])
            textCol.axis = .vertical
            textCol.spacing = 2
            textCol.isUserInteractionEnabled = false

            let rowStack = UIStackView(arrangedSubviews: [playBadge, textCol])
            rowStack.axis = .horizontal
            rowStack.spacing = 10
            rowStack.alignment = .center
            rowStack.isUserInteractionEnabled = false
            rowStack.translatesAutoresizingMaskIntoConstraints = false
            rowBtn.addSubview(rowStack)
            NSLayoutConstraint.activate([
                rowStack.topAnchor.constraint(equalTo: rowBtn.topAnchor, constant: 9),
                rowStack.bottomAnchor.constraint(equalTo: rowBtn.bottomAnchor, constant: -9),
                rowStack.leadingAnchor.constraint(equalTo: rowBtn.leadingAnchor, constant: 10),
                rowStack.trailingAnchor.constraint(equalTo: rowBtn.trailingAnchor, constant: -10)
            ])
            outageOfflineStack.addArrangedSubview(rowBtn)
        }
        syncOutageNowPlayingBar()
    }

    private func syncOutageDacButtons() {
        NNNativeAudioEngine.shared.restorePersistedDacIfNeeded()
        let snap = NNNativeDacProcessor.shared.snapshot()
        let activeKey = snap.enabled ? snap.preset : "flat"
        for item in outageDacButtons {
            let active = (item.key == activeKey)
            item.btn.backgroundColor = active
                ? UIColor(red: 0.973, green: 0.980, blue: 0.988, alpha: 0.96)
                : UIColor(white: 1, alpha: 0.06)
            item.btn.setTitleColor(
                active
                    ? UIColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1.0)
                    : UIColor(red: 0.796, green: 0.835, blue: 0.882, alpha: 1.0),
                for: .normal
            )
            item.btn.layer.borderColor = active
                ? UIColor.white.cgColor
                : UIColor(white: 1, alpha: 0.12).cgColor
        }
    }

    @objc private func outageDacPresetTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0, idx < outageDacButtons.count else { return }
        let key = outageDacButtons[idx].key
        NNNativeAudioEngine.shared.setBuiltInDacPreset(key)
        syncOutageDacButtons()
        syncOutageNowPlayingBar()
        let label = NNNativeDacProcessor.builtInPresets[key]?.label ?? key
        showShieldToast("DAC 48kHz: \(label)")
    }

    private func syncOutageNowPlayingBar() {
        syncOutageDacButtons()
        let eng = NNNativeAudioEngine.shared
        if eng.isActive && !eng.currentVideoId.isEmpty {
            outageOfflineNowPlayingBar.isHidden = false
            outageNowTitleLabel.text = eng.currentTitle.isEmpty ? "N&N Music Offline" : eng.currentTitle
            let snap = NNNativeDacProcessor.shared.snapshot()
            let dacLabel = snap.enabled ? (NNNativeDacProcessor.builtInPresets[snap.preset]?.label ?? snap.preset) : "Nguyên bản"
            let kbps = eng.detectedOfflineBitrateKbps
            let srKhz = String(format: "%.1fkHz", Double(eng.detectedOfflineSampleRateHz) / 1000.0)
            let specStr = kbps > 0 ? "\(kbps)kbps • \(srKhz) • DAC \(dacLabel)" : "48kHz • DAC \(dacLabel)"
            outageNowArtistLabel.text = eng.currentArtist.isEmpty ? specStr : "\(eng.currentArtist) • \(specStr)"
            let icon: NNIconKind = eng.isPlaying ? .pause : .play
            outagePlayPauseBtn.setImage(NNIconKit.image(icon, size: 16, strokeWidth: 2.0), for: .normal)
        } else {
            outageOfflineNowPlayingBar.isHidden = true
        }
    }

    private func playOutageOfflineTrack(at index: Int) {
        guard index >= 0, index < outageOfflineTracks.count else { return }
        outageCurrentOfflineIndex = index
        let rec = outageOfflineTracks[index]
        guard let vid = rec["id"] as? String, !vid.isEmpty else { return }
        let title = (rec["title"] as? String) ?? "Untitled"
        let artist = (rec["channel"] as? String) ?? "N&N Music"
        let thumb = (rec["thumbnail"] as? String) ?? ""
        NNNativeAudioEngine.shared.playTrack([
            "videoId": vid,
            "url": "",
            "fallbackUrl": "",
            "title": title,
            "artist": artist,
            "artwork": thumb,
            "position": 0.0,
            "duration": 0.0,
            "rate": 1.0
        ])
        reloadOutageOfflineTracksUI()
    }

    @objc private func outageOfflineTrackTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0, idx < outageOfflineTracks.count else { return }
        let vid = (outageOfflineTracks[idx]["id"] as? String) ?? ""
        if NNNativeAudioEngine.shared.isActive && NNNativeAudioEngine.shared.currentVideoId == vid {
            outageTogglePlayPauseTapped()
            return
        }
        playOutageOfflineTrack(at: idx)
    }

    @objc private func outagePlayAllOfflineTapped() {
        guard !outageOfflineTracks.isEmpty else { return }
        playOutageOfflineTrack(at: 0)
    }

    @objc private func outageTogglePlayPauseTapped() {
        let eng = NNNativeAudioEngine.shared
        if eng.isPlaying {
            eng.pause()
        } else {
            eng.resume()
        }
        syncOutageNowPlayingBar()
        reloadOutageOfflineTracksUI()
    }

    @objc private func outagePlayNextOfflineTapped() {
        guard !outageOfflineTracks.isEmpty else { return }
        let nextIdx = (outageCurrentOfflineIndex + 1) % outageOfflineTracks.count
        playOutageOfflineTrack(at: nextIdx)
    }

    private func enterServerOutageMode(reason: String) {
        if usingStandaloneYouTube { return }
        reloadOutageOfflineTracksUI()
        let hasOffline = !outageOfflineTracks.isEmpty
        if !lastNetworkOnline {
            outageTitleLabel.text = "Chế độ Ngoại tuyến"
            outageDescLabel.text = hasOffline
                ? "Không có kết nối Internet. Bạn có thể nghe toàn bộ nhạc đã tải bên dưới."
                : "Không có kết nối Internet. Hãy kiểm tra Wi-Fi / 4G hoặc tắt Chế độ máy bay."
        } else {
            outageTitleLabel.text = "Đang kết nối lại N&N"
            outageDescLabel.text = !reason.isEmpty
                ? "\(reason). Đang tự động thử kết nối lại liên tục."
                : "Đang tự động thử kết nối lại máy chủ N&N."
        }
        serverOutageOverlay.isHidden = false
        view.bringSubviewToFront(serverOutageOverlay)
        outageSpinner.startAnimating()

        if outageInProgress {
            outageYouTubeBtn.isHidden = !lastNetworkOnline
            return
        }
        outageInProgress = true
        outageSecondsLeft = 30
        // Show "Mở YouTube gốc" immediately (0s wait) whenever device has Internet while server is off!
        outageYouTubeBtn.isHidden = !lastNetworkOnline
        outageCountdownLabel.text = lastNetworkOnline
            ? "Máy chủ tạm nghỉ • Có thể mở YouTube gốc hoặc nghe Nhạc Offline"
            : "Tự động vào lại khi có Internet"
        probeServerHealthNow()

        outageTimer?.invalidate()
        outageTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self, self.outageInProgress else { return }
            self.syncOutageNowPlayingBar()
            self.outageYouTubeBtn.isHidden = !self.lastNetworkOnline
            if !self.lastNetworkOnline {
                self.outageCountdownLabel.text = "Tự động vào lại khi có Internet"
                return
            }
            self.outageCountdownLabel.text = "Đang tự động chờ máy chủ N&N kết nối lại..."
            if Int(Date().timeIntervalSince1970) % 5 == 0 {
                self.probeServerHealthNow()
            }
        }
    }

    private func exitServerOutageMode() {
        outageInProgress = false
        outageTimer?.invalidate()
        outageTimer = nil
        outageSpinner.stopAnimating()
        serverOutageOverlay.isHidden = true
        outageYouTubeBtn.isHidden = true
    }

    private func probeServerHealthNow(onHealthy: (() -> Void)? = nil) {
        guard !outageProbeInFlight else { return }
        guard let url = URL(string: "\(sysBase)/api/health") else { return }
        outageProbeInFlight = true
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 4.5)
        req.httpShouldHandleCookies = false
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self else { return }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            var healthy = false
            if code == 200,
               let d = data,
               let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               (j["ok"] as? Bool) == true {
                healthy = true
            }
            DispatchQueue.main.async {
                self.outageProbeInFlight = false
                guard healthy else { return }
                if let cb = onHealthy {
                    cb()
                    return
                }
                if self.outageInProgress {
                    self.exitServerOutageMode()
                    self.showShieldToast("Đã kết nối lại máy chủ N&N")
                    self.verifyAccessSession()
                }
            }
        }.resume()
    }

    @objc private func outageRetryNowTapped() {
        outageRetryNowBtn.alpha = 0.6
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.outageRetryNowBtn.alpha = 1.0
        }
        probeServerHealthNow()
        showShieldToast("Đang thử kết nối lại...")
    }

    @objc private func switchToStandaloneYouTubeTapped() {
        usingStandaloneYouTube = true
        exitServerOutageMode()
        authWebView?.removeFromSuperview()
        authWebView = nil
        authOverlay.isHidden = true
        superStack.isHidden = false
        edgeHandleBtn.isHidden = false
        mediaWebView.isHidden = false
        shellStack.isHidden = true
        cloudWebView.isHidden = true
        activeWorkspace = .media
        mediaLoaded = true

        // Inject lightweight built-in client-side ad-skip & background helper directly inside app binary
        if !youtubeStandaloneRulesInjected {
            youtubeStandaloneRulesInjected = true
            let adSkipJs = """
            (function(){
              if(window.__nnStandaloneYtInit)return;window.__nnStandaloneYtInit=true;
              try{
                var st=document.createElement('style');
                st.textContent='ytm-promoted-sparkles-web-renderer,ytm-ad-slot-renderer,ytm-mealbar-promo-renderer,ytm-upsell-dialog-renderer,ytm-companion-ad-renderer,.ytp-ad-overlay-container,.ad-showing .ytp-ad-module{display:none!important;height:0!important;opacity:0!important;pointer-events:none!important;}';
                (document.head||document.documentElement).appendChild(st);
              }catch(e){}
              setInterval(function(){
                try{
                  var skip=document.querySelector('.ytp-ad-skip-button,.ytp-skip-ad-button,.ytp-ad-skip-button-modern');
                  if(skip)skip.click();
                  var p=document.querySelector('.html5-video-player.ad-showing');
                  var v=document.querySelector('video');
                  if(p&&v&&isFinite(v.duration)&&v.duration>0){v.currentTime=v.duration;v.muted=true;}
                }catch(e){}
              },450);
            })();
            """
            let scr = WKUserScript(source: adSkipJs, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
            mediaWebView.configuration.userContentController.addUserScript(scr)
        }
        if let ytUrl = URL(string: "https://m.youtube.com") {
            mediaWebView.load(URLRequest(url: ytUrl))
        }

        youtubeReturnPill.setTitle("↺ Thử về N&N", for: .normal)
        youtubeReturnPill.backgroundColor = UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 0.90)
        youtubeReturnPill.isHidden = false
        view.bringSubviewToFront(youtubeReturnPill)

        // Quietly probe server every 30s so user can jump back as soon as server recovers
        youtubeRecoveryTimer?.invalidate()
        youtubeRecoveryTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            guard let self = self, self.usingStandaloneYouTube else { return }
            self.probeServerHealthNow {
                self.youtubeReturnPill.setTitle("● N&N online — Quay lại", for: .normal)
                self.youtubeReturnPill.backgroundColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.95)
            }
        }
    }

    private func injectStandaloneYouTubeRuntime(into wv: WKWebView) {
        let js = """
        try{
          var skip=document.querySelector('.ytp-ad-skip-button,.ytp-skip-ad-button,.ytp-ad-skip-button-modern');
          if(skip)skip.click();
        }catch(e){}
        """
        wv.evaluateJavaScript(js, completionHandler: nil)
    }

    @objc private func returnFromStandaloneYouTubeTapped() {
        youtubeRecoveryTimer?.invalidate()
        youtubeRecoveryTimer = nil
        usingStandaloneYouTube = false
        youtubeReturnPill.isHidden = true
        mediaLoaded = false
        verifyAccessSession()
    }

    private func buildNewTabDashboard() {
        let content = UIStackView()
        content.axis = .vertical
        content.spacing = 16
        content.alignment = .center
        content.translatesAutoresizingMaskIntoConstraints = false
        newTabView.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: newTabView.topAnchor, constant: 36),
            content.bottomAnchor.constraint(equalTo: newTabView.bottomAnchor, constant: -24),
            content.leadingAnchor.constraint(equalTo: newTabView.leadingAnchor, constant: 18),
            content.trailingAnchor.constraint(equalTo: newTabView.trailingAnchor, constant: -18),
            content.widthAnchor.constraint(equalTo: newTabView.widthAnchor, constant: -36)
        ])

        homeTitleLabel.text = "N&N Web"
        homeTitleLabel.font = .boldSystemFont(ofSize: 30)
        homeTitleLabel.textColor = .white
        content.addArrangedSubview(homeTitleLabel)

        homeSubtitleLabel.text = "WebKit Native • VPN Bảo mật • Chặn quảng cáo tận gốc"
        homeSubtitleLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        homeSubtitleLabel.textColor = UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1)
        content.addArrangedSubview(homeSubtitleLabel)

        // Direct Home Search / URL Input Field
        let homeSearch = homeSearchField
        homeSearch.attributedPlaceholder = NSAttributedString(
            string: "Nhập địa chỉ web hoặc tìm Cốc Cốc...",
            attributes: [.foregroundColor: UIColor(red: 0.45, green: 0.52, blue: 0.62, alpha: 1)]
        )
        homeSearch.textColor = .white
        homeSearch.font = .systemFont(ofSize: 14.5)
        homeSearch.backgroundColor = UIColor(red: 0.071, green: 0.098, blue: 0.16, alpha: 1)
        homeSearch.layer.cornerRadius = 22
        homeSearch.layer.borderWidth = 1.2
        homeSearch.layer.borderColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.35).cgColor
        homeSearch.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 16, height: 1))
        homeSearch.leftViewMode = .always
        homeSearch.clearButtonMode = .whileEditing
        homeSearch.keyboardType = .webSearch
        homeSearch.returnKeyType = .go
        homeSearch.autocapitalizationType = .none
        homeSearch.autocorrectionType = .no
        homeSearch.delegate = self
        homeSearch.translatesAutoresizingMaskIntoConstraints = false
        homeSearch.widthAnchor.constraint(equalToConstant: UIScreen.main.bounds.width - 36).isActive = true
        homeSearch.heightAnchor.constraint(equalToConstant: 44).isActive = true
        content.addArrangedSubview(homeSearch)

        let dials: [(String, String)] = [
            ("Cốc Cốc", "https://coccoc.com/search"),
            ("Google", "https://www.google.com"),
            ("VnExpress", "https://vnexpress.net"),
            ("BBC News", "https://www.bbc.com"),
            ("Medium", "https://medium.com"),
            ("Reddit", "https://www.reddit.com"),
            ("Wikipedia", "https://vi.wikipedia.org"),
            ("N&N Media", "https://sys.id.vn")
        ]
        homeDialButtons.removeAll()
        for rowIdx in stride(from: 0, to: dials.count, by: 2) {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = 10
            row.distribution = .fillEqually
            row.widthAnchor.constraint(equalToConstant: UIScreen.main.bounds.width - 36).isActive = true
            for col in 0..<2 where rowIdx + col < dials.count {
                let item = dials[rowIdx + col]
                let btn = UIButton(type: .system)
                btn.setTitle(item.0, for: .normal)
                btn.setTitleColor(.white, for: .normal)
                btn.titleLabel?.font = .boldSystemFont(ofSize: 14)
                btn.backgroundColor = UIColor(red: 0.067, green: 0.09, blue: 0.149, alpha: 1)
                btn.layer.cornerRadius = 12
                btn.layer.borderWidth = 1
                btn.layer.borderColor = UIColor(white: 1, alpha: 0.1).cgColor
                btn.heightAnchor.constraint(equalToConstant: 48).isActive = true
                btn.accessibilityHint = item.1
                btn.addTarget(self, action: #selector(dialTapped(_:)), for: .touchUpInside)
                homeDialButtons.append(btn)
                row.addArrangedSubview(btn)
            }
            content.addArrangedSubview(row)
        }
    }

    private func applyWebTheme() {
        let isLight = store.lightThemeEnabled
        let inWeb = (activeWorkspace == .web)
        let rootBg = (inWeb && isLight) ? UIColor(red: 0.973, green: 0.98, blue: 0.988, alpha: 1) : UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        view.backgroundColor = rootBg
        workspaceHost.backgroundColor = rootBg

        let barBg = isLight ? UIColor.white : UIColor(red: 0.047, green: 0.067, blue: 0.11, alpha: 1)
        let dockBg = isLight ? UIColor.white : UIColor(red: 0.043, green: 0.059, blue: 0.098, alpha: 1)
        let hairline = isLight ? UIColor(red: 0.88, green: 0.91, blue: 0.94, alpha: 1) : UIColor(white: 1, alpha: 0.08)
        let primaryText = isLight ? UIColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 1) : UIColor.white
        let placeholderColor = isLight ? UIColor(red: 0.45, green: 0.52, blue: 0.62, alpha: 1) : UIColor(red: 0.5, green: 0.56, blue: 0.66, alpha: 1)

        topBar.backgroundColor = barBg
        topBarBorder.backgroundColor = hairline
        dockStack.backgroundColor = dockBg
        dockBorder.backgroundColor = hairline

        omnibox.textColor = primaryText
        omnibox.backgroundColor = isLight ? UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1) : UIColor(red: 0.082, green: 0.11, blue: 0.173, alpha: 1)
        omnibox.layer.borderColor = (isLight ? UIColor(red: 0.82, green: 0.86, blue: 0.91, alpha: 1) : UIColor(white: 1, alpha: 0.14)).cgColor
        omnibox.attributedPlaceholder = NSAttributedString(
            string: "Tìm Cốc Cốc hoặc nhập địa chỉ web...",
            attributes: [.foregroundColor: placeholderColor]
        )

        reloadBtn.tintColor = isLight ? UIColor(red: 0.25, green: 0.31, blue: 0.4, alpha: 1) : .lightGray
        tabCountBtn.setTitleColor(primaryText, for: .normal)
        let iconTint = isLight ? UIColor(red: 0.14, green: 0.2, blue: 0.3, alpha: 1) : UIColor(red: 0.9, green: 0.94, blue: 0.98, alpha: 1)
        for b in dockIconButtons { b.tintColor = iconTint }

        // Home Dashboard
        let homeBg = isLight ? UIColor(red: 0.973, green: 0.98, blue: 0.988, alpha: 1) : UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        stageView.backgroundColor = homeBg
        newTabView.backgroundColor = homeBg
        homeTitleLabel.textColor = primaryText
        homeSubtitleLabel.textColor = isLight ? UIColor(red: 0.02, green: 0.59, blue: 0.41, alpha: 1) : UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1)

        homeSearchField.textColor = primaryText
        homeSearchField.backgroundColor = isLight ? .white : UIColor(red: 0.071, green: 0.098, blue: 0.16, alpha: 1)
        homeSearchField.layer.borderColor = (isLight ? UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.45) : UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.35)).cgColor
        homeSearchField.attributedPlaceholder = NSAttributedString(
            string: "Nhập địa chỉ web hoặc tìm Cốc Cốc...",
            attributes: [.foregroundColor: placeholderColor]
        )

        for btn in homeDialButtons {
            btn.setTitleColor(primaryText, for: .normal)
            btn.backgroundColor = isLight ? .white : UIColor(red: 0.067, green: 0.09, blue: 0.149, alpha: 1)
            btn.layer.borderColor = (isLight ? UIColor(red: 0.86, green: 0.89, blue: 0.93, alpha: 1) : UIColor(white: 1, alpha: 0.1)).cgColor
        }

        if !store.warpEnabled {
            vpnPill.setTitleColor(isLight ? UIColor(red: 0.28, green: 0.34, blue: 0.43, alpha: 1) : UIColor(red: 0.65, green: 0.7, blue: 0.78, alpha: 1), for: .normal)
            vpnPill.backgroundColor = isLight ? UIColor(red: 0.93, green: 0.95, blue: 0.97, alpha: 1) : UIColor(red: 0.082, green: 0.11, blue: 0.173, alpha: 1)
            vpnPill.layer.borderColor = (isLight ? UIColor(red: 0.82, green: 0.86, blue: 0.91, alpha: 1) : UIColor(white: 1, alpha: 0.12)).cgColor
        }

        setNeedsStatusBarAppearanceUpdate()
    }

    private func showAuthOverlay() {
        superStack.isHidden = true
        authOverlay.isHidden = false
        // Prevent infinite reload/flash loop if the auth WebView is already mounted!
        if authWebView != nil && !authOverlay.subviews.isEmpty {
            return
        }
        authOverlay.subviews.forEach { $0.removeFromSuperview() }

        let wv = makeDirectEcoWebView()
        self.authWebView = wv
        authOverlay.addSubview(wv)
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: authOverlay.safeAreaLayoutGuide.topAnchor),
            wv.bottomAnchor.constraint(equalTo: authOverlay.bottomAnchor),
            wv.leadingAnchor.constraint(equalTo: authOverlay.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: authOverlay.trailingAnchor)
        ])
        if let url = URL(string: "\(sysBase)/") {
            wv.load(URLRequest(url: url))
        }
    }

    private func makeDockSymbolButton(_ kind: NNIconKind, action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(NNIconKit.image(kind, size: 19, strokeWidth: 1.95), for: .normal)
        b.tintColor = UIColor(red: 0.9, green: 0.94, blue: 0.98, alpha: 1)
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }

    private static func hudVectorIcon(for raw: String) -> UIImage {
        switch raw.lowercased() {
        case "sun", "brightness": return NNIconKit.image(.sunLight, size: 22, strokeWidth: 1.95)
        case "mute", "volume_mute": return NNIconKit.image(.volumeMute, size: 22, strokeWidth: 1.95)
        case "vol", "volume": return NNIconKit.image(.volumeUp, size: 22, strokeWidth: 1.95)
        case "speed", "bolt": return NNIconKit.image(.speedBolt, size: 22, strokeWidth: 1.95)
        case "unlock": return NNIconKit.image(.unlock, size: 22, strokeWidth: 1.95)
        case "lock": return NNIconKit.image(.lock, size: 22, strokeWidth: 1.95)
        case "rw", "rewind": return NNIconKit.image(.seekBackward, size: 22, strokeWidth: 1.95)
        case "play": return NNIconKit.image(.play, size: 22, strokeWidth: 1.95)
        case "pause": return NNIconKit.image(.pause, size: 22, strokeWidth: 1.95)
        default: return NNIconKit.image(.seekForward, size: 22, strokeWidth: 1.95)
        }
    }

    // MARK: - Actions
    func textFieldDidBeginEditing(_ textField: UITextField) {
        DispatchQueue.main.async {
            textField.selectedTextRange = textField.textRange(
                from: textField.beginningOfDocument,
                to: textField.endOfDocument
            )
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        if let txt = textField.text {
            navigateCurrentTab(raw: txt)
            if textField !== omnibox {
                textField.text = ""
            }
        }
        return true
    }

    @objc private func dialTapped(_ sender: UIButton) {
        if let u = sender.accessibilityHint { navigateCurrentTab(raw: u) }
    }
    @objc private func backTapped() {
        if activeTabIdx >= 0 && tabs[activeTabIdx].webView.canGoBack { tabs[activeTabIdx].webView.goBack() }
        else { homeTapped() }
    }
    @objc private func fwdTapped() {
        if activeTabIdx >= 0 && tabs[activeTabIdx].webView.canGoForward { tabs[activeTabIdx].webView.goForward() }
    }
    @objc private func reloadTapped() {
        if activeTabIdx >= 0 && !tabs[activeTabIdx].url.isEmpty { tabs[activeTabIdx].webView.reload() }
    }
    @objc private func homeTapped() {
        guard activeTabIdx >= 0 && activeTabIdx < tabs.count else { return }
        let tab = tabs[activeTabIdx]
        tab.url = ""
        tab.title = "Thẻ mới"
        tab.media.removeAll()
        tab.thumbnail = nil
        tab.webView.stopLoading()
        tab.webView.isHidden = true
        tab.webView.loadHTMLString("", baseURL: nil)
        progressBar.isHidden = true
        newTabView.isHidden = false
        floatingMediaBtn.isHidden = true
        omnibox.text = ""
        persistOpenTabs()
    }
    @objc private func toggleVpnTapped() {
        store.warpEnabled.toggle()
        let isOn = store.warpEnabled
        syncCookiesCache { [weak self] in
            guard let self = self else { return }
            self.syncWarpProxyState { [weak self] in
                guard let self = self else { return }
                self.recreateAllTabWebViewsForProxyChange()
                if self.store.warpEnabled && isOn {
                    self.showShieldToast("● Đã bật VPN Bảo mật (WARP)")
                } else if !isOn {
                    self.showShieldToast("○ Đã tắt VPN (Kết nối trực tiếp)")
                }
            }
        }
    }
    @objc private func toggleAdblockTapped() {
        store.adblockEnabled.toggle()
        warpProxy.adblockEnabled = store.adblockEnabled
        recreateAllTabWebViewsForProxyChange()
        showShieldToast(store.adblockEnabled ? "Đã bật chặn quảng cáo" : "Đã tạm tắt chặn quảng cáo")
    }
    @objc private func showTabManager() {
        let presentManager: () -> Void = { [weak self] in
            guard let self = self else { return }
            let items = self.tabs.map { (title: $0.title, url: $0.url, incognito: $0.incognito, thumbnail: $0.thumbnail) }
            let manager = TabManagerSheetController(
                items: items,
                activeIndex: self.activeTabIdx,
                onSelect: { [weak self] idx in
                    self?.switchToTab(idx)
                },
                onCloseTab: { [weak self] idx in
                    self?.closeTab(at: idx)
                },
                onNewTab: { [weak self] in
                    guard let self = self else { return }
                    self.createTab(initialUrl: nil, incognito: self.incognitoMode)
                },
                onCloseAll: { [weak self] in
                    guard let self = self else { return }
                    self.tabs.forEach {
                        $0.webView.stopLoading()
                        $0.webView.removeFromSuperview()
                    }
                    self.tabs.removeAll()
                    self.createTab(initialUrl: nil, incognito: false)
                }
            )
            manager.modalPresentationStyle = .pageSheet
            self.present(manager, animated: true)
        }

        if activeTabIdx >= 0 && activeTabIdx < tabs.count && !tabs[activeTabIdx].url.isEmpty {
            captureSnapshot(for: tabs[activeTabIdx]) {
                presentManager()
            }
        } else {
            presentManager()
        }
    }

    @objc private func showMediaSheet() {
        guard activeTabIdx >= 0 && activeTabIdx < tabs.count else { return }
        let items = tabs[activeTabIdx].media
        let sheet = UIAlertController(
            title: "Video phát hiện (\(items.count))",
            message: "Phát bằng trình phát gốc (Không QC, hỗ trợ PiP & kèm Referer)",
            preferredStyle: .actionSheet
        )
        for item in items {
            let shortLabel = String(item.label.prefix(52))
            sheet.addAction(UIAlertAction(title: "Xem: \(shortLabel)", style: .default) { [weak self] _ in
                self?.playMediaInNativePlayer(urlString: item.url, referer: item.referer, title: item.label)
            })
            if !item.url.lowercased().contains(".m3u8") {
                sheet.addAction(UIAlertAction(title: "Tải về (Lưu Ảnh): \(shortLabel)", style: .default) { [weak self] _ in
                    self?.downloadMediaWithReferer(urlString: item.url, referer: item.referer, title: item.label)
                })
            }
        }
        sheet.addAction(UIAlertAction(title: "Đóng", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = floatingMediaBtn
            pop.sourceRect = floatingMediaBtn.bounds
        }
        present(sheet, animated: true)
    }

    private func playMediaInNativePlayer(urlString: String, referer: String, title: String = "Trình phát N&N") {
        guard let videoURL = URL(string: urlString) else { return }
        let playerVC = CocCocVideoPlayerController(url: videoURL, referer: referer, title: title)
        present(playerVC, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.isForMainFrame,
           (webView === mediaWebView || webView === authWebView),
           !usingStandaloneYouTube,
           let httpResp = navigationResponse.response as? HTTPURLResponse,
           httpResp.statusCode >= 500,
           let host = httpResp.url?.host?.lowercased(),
           host == "sys.id.vn" {
            decisionHandler(.cancel)
            DispatchQueue.main.async {
                if self.lastNetworkOnline && self.hasStoredAuthorizedSession() {
                    self.launchZeroServerEdgeMirror()
                } else {
                    self.enterServerOutageMode(reason: "Máy chủ tạm gián đoạn (\(httpResp.statusCode))")
                }
            }
            return
        }
        if !navigationResponse.canShowMIMEType,
           webView !== authWebView && webView !== mediaWebView && webView !== cloudWebView,
           let url = navigationResponse.response.url {
            let mime = navigationResponse.response.mimeType?.lowercased() ?? ""
            let suggested = navigationResponse.response.suggestedFilename ?? url.lastPathComponent
            let ref = webView.url?.absoluteString ?? ""
            downloadMediaWithReferer(urlString: url.absoluteString, referer: ref, title: suggested, mimeHint: mime)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    private func detectMediaType(ext: String, mime: String) -> String {
        let e = ext.lowercased()
        let m = mime.lowercased()
        if m.hasPrefix("video/") || ["mp4", "mov", "m4v", "webm", "mkv", "avi"].contains(e) {
            return "video"
        }
        if m.hasPrefix("image/") || ["jpg", "jpeg", "png", "gif", "webp", "heic", "bmp"].contains(e) {
            return "image"
        }
        return "file"
    }

    private func saveFileToPhotosLibrary(fileUrl: URL, mediaType: String, completion: @escaping (Bool) -> Void) {
        guard mediaType == "video" || mediaType == "image" else {
            completion(false)
            return
        }
        let performSave = {
            PHPhotoLibrary.shared().performChanges({
                if mediaType == "video" {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileUrl)
                } else {
                    PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: fileUrl)
                }
            }) { success, _ in
                DispatchQueue.main.async {
                    completion(success)
                }
            }
        }
        if #available(iOS 14, *) {
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                if status == .authorized || status == .limited {
                    performSave()
                } else {
                    DispatchQueue.main.async { completion(false) }
                }
            }
        } else {
            PHPhotoLibrary.requestAuthorization { status in
                if status == .authorized {
                    performSave()
                } else {
                    DispatchQueue.main.async { completion(false) }
                }
            }
        }
    }

    private func downloadMediaWithReferer(urlString: String, referer: String, title: String = "", mimeHint: String = "") {
        guard let url = URL(string: urlString) else { return }
        showShieldToast("Đang tải xuống...")
        var req = URLRequest(url: url, timeoutInterval: 120)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        if !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        URLSession.shared.downloadTask(with: req) { [weak self] tmpUrl, response, err in
            guard let self = self else { return }
            if let err = err {
                self.showShieldToast("Lỗi tải: \(err.localizedDescription)")
                return
            }
            guard let tmpUrl = tmpUrl else { return }
            let respMime = (response?.mimeType ?? mimeHint).lowercased()
            var ext = url.pathExtension.lowercased()
            if ext.isEmpty || ext.count > 5 {
                if respMime.contains("mp4") { ext = "mp4" }
                else if respMime.contains("quicktime") { ext = "mov" }
                else if respMime.contains("jpeg") { ext = "jpg" }
                else if respMime.contains("png") { ext = "png" }
                else if respMime.contains("webp") { ext = "webp" }
                else if respMime.contains("gif") { ext = "gif" }
                else if respMime.contains("pdf") { ext = "pdf" }
                else { ext = "mp4" }
            }
            let mediaType = self.detectMediaType(ext: ext, mime: respMime)
            let ts = Int(Date().timeIntervalSince1970)
            let dlId = "dl_\(ts)_\(Int.random(in: 100...999))"
            let fileName = "NN-\(ts).\(ext)"
            let dest = BrowserStore.downloadsDirectory().appendingPathComponent(fileName)
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.moveItem(at: tmpUrl, to: dest)
                let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path)
                let sizeBytes = (attrs?[.size] as? Int64) ?? 0
                let cleanTitle = title.isEmpty ? (url.lastPathComponent.isEmpty ? fileName : url.lastPathComponent) : title
                let item = DownloadItem(
                    id: dlId,
                    title: cleanTitle,
                    url: urlString,
                    fileName: fileName,
                    mediaType: mediaType,
                    sizeBytes: sizeBytes,
                    savedToPhotos: false,
                    ts: Date().timeIntervalSince1970
                )
                DispatchQueue.main.async {
                    self.store.addDownload(item)
                }
                if mediaType == "video" || mediaType == "image" {
                    self.saveFileToPhotosLibrary(fileUrl: dest, mediaType: mediaType) { saved in
                        if saved {
                            self.store.markDownloadSavedToPhotos(id: dlId)
                            self.showShieldToast("✓ Đã lưu thẳng vào ứng dụng Ảnh (Photos)")
                        } else {
                            self.showShieldToast("✓ Đã lưu vào Quản lý tải xuống (cấp quyền Ảnh để tự lưu)")
                        }
                    }
                } else {
                    self.showShieldToast("✓ Đã lưu vào Quản lý tải xuống")
                }
            } catch {
                self.showShieldToast("Không thể lưu tệp tải xuống")
            }
        }.resume()
    }
    @objc private func showToolsMenu() {
        let historyList = store.getHistory()
        let bookmarkList = store.getBookmarks()
        let downloadList = store.getDownloads()
        let hasUrl = activeTabIdx >= 0 && activeTabIdx < tabs.count && !tabs[activeTabIdx].url.isEmpty
        let menuState = ToolsMenuSheetController.State(
            email: store.activeEmail,
            warpEnabled: store.warpEnabled,
            adblockEnabled: store.adblockEnabled,
            darkWebEnabled: store.darkWebEnabled,
            lightThemeEnabled: store.lightThemeEnabled,
            incognitoEnabled: incognitoMode,
            desktopSiteEnabled: desktopSiteEnabled,
            cloudLockEnabled: CloudVaultLockManager.shared.isLockEnabled,
            historyCount: historyList.count,
            bookmarkCount: bookmarkList.count,
            downloadCount: downloadList.count,
            hasCurrentUrl: hasUrl
        )
        let sheet = ToolsMenuSheetController(state: menuState) { [weak self] action in
            guard let self = self else { return }
            switch action {
            case .toggleVpn:
                self.toggleVpnTapped()
            case .toggleAdblock:
                self.toggleAdblockTapped()
            case .toggleDarkWeb:
                self.store.darkWebEnabled.toggle()
                if self.activeTabIdx >= 0 {
                    self.tabs[self.activeTabIdx].webView.evaluateJavaScript("window.__nnSetDarkWeb&&window.__nnSetDarkWeb(\(self.store.darkWebEnabled))")
                }
                self.showShieldToast(self.store.darkWebEnabled ? "Đã bật chế độ Đọc Tối" : "Đã tắt chế độ Đọc Tối")
            case .toggleLightTheme:
                self.store.lightThemeEnabled.toggle()
                self.applyWebTheme()
                self.showShieldToast(self.store.lightThemeEnabled ? "Đã chuyển sang Giao diện Sáng" : "Đã chuyển sang Giao diện Tối")
            case .toggleIncognito:
                self.incognitoMode.toggle()
                self.showShieldToast(self.incognitoMode ? "Đã bật chế độ Ẩn danh" : "Đã tắt chế độ Ẩn danh")
            case .toggleReaderMode:
                self.toggleCurrentTabReaderMode()
            case .findInPage:
                self.promptFindInCurrentTab()
            case .toggleDesktopSite:
                self.toggleDesktopSiteForCurrentTab()
            case .shareCurrentPage:
                if self.activeTabIdx >= 0 && self.activeTabIdx < self.tabs.count {
                    let t = self.tabs[self.activeTabIdx]
                    if let u = URL(string: t.url) {
                        let act = UIActivityViewController(activityItems: [t.title, u], applicationActivities: nil)
                        self.present(act, animated: true)
                    }
                }
            case .openCloudVaultSettings:
                self.authenticateAndOpenCloudVaultSettings()
            case .openHistory:
                let vc = SavedPagesSheetController(
                    title: "Lịch sử duyệt web",
                    items: self.store.getHistory(),
                    allowClear: true,
                    onSelectUrl: { [weak self] u in self?.navigateCurrentTab(raw: u) },
                    onClearAll: { [weak self] in self?.store.clearHistory() }
                )
                vc.modalPresentationStyle = .pageSheet
                self.present(vc, animated: true)
            case .openBookmarks:
                let vc = SavedPagesSheetController(
                    title: "Dấu trang đã lưu",
                    items: self.store.getBookmarks(),
                    allowClear: false,
                    onSelectUrl: { [weak self] u in self?.navigateCurrentTab(raw: u) }
                )
                vc.modalPresentationStyle = .pageSheet
                self.present(vc, animated: true)
            case .openDownloads:
                let vc = DownloadsSheetController(
                    items: self.store.getDownloads(),
                    isLight: self.store.lightThemeEnabled,
                    onPlayOrOpen: { [weak self] item, fileUrl in
                        guard let self = self else { return }
                        if item.mediaType == "video" {
                            let playerVC = CocCocVideoPlayerController(url: fileUrl, referer: "", title: item.title)
                            self.present(playerVC, animated: true)
                        } else {
                            let act = UIActivityViewController(activityItems: [fileUrl], applicationActivities: nil)
                            self.present(act, animated: true)
                        }
                    },
                    onSaveToPhotos: { [weak self] item, fileUrl, done in
                        guard let self = self else { return }
                        self.saveFileToPhotosLibrary(fileUrl: fileUrl, mediaType: item.mediaType) { ok in
                            if ok {
                                self.store.markDownloadSavedToPhotos(id: item.id)
                                self.showShieldToast("✓ Đã lưu vào ứng dụng Ảnh (Photos)")
                            } else {
                                self.showShieldToast("Chưa có quyền lưu Ảnh — hãy bật trong Cài đặt iPhone")
                            }
                            done(ok)
                        }
                    },
                    onShare: { [weak self] _, fileUrl in
                        guard let self = self else { return }
                        let act = UIActivityViewController(activityItems: [fileUrl], applicationActivities: nil)
                        self.present(act, animated: true)
                    },
                    onDelete: { [weak self] item in
                        self?.store.removeDownload(id: item.id)
                    },
                    onClearAll: { [weak self] in
                        self?.store.clearDownloads()
                    }
                )
                vc.modalPresentationStyle = .pageSheet
                self.present(vc, animated: true)
            case .toggleBookmarkCurrent:
                if self.activeTabIdx >= 0 && self.activeTabIdx < self.tabs.count {
                    let t = self.tabs[self.activeTabIdx]
                    if !t.url.isEmpty {
                        let added = self.store.toggleBookmark(title: t.title, url: t.url)
                        self.showShieldToast(added ? "Đã lưu dấu trang" : "Đã bỏ lưu dấu trang")
                    }
                }
            case .logout:
                self.store.activeEmail = ""
                self.mediaLoaded = false
                self.cloudLoaded = false
                self.warpProxy.stop()
                if #available(iOS 17.0, *) {
                    WKWebsiteDataStore(forIdentifier: Self.warpPersistentStoreUUID)
                        .removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
                }
                WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {
                    self.showAuthOverlay()
                }
            }
        }
        sheet.modalPresentationStyle = .pageSheet
        present(sheet, animated: true)
    }

    // MARK: - Cốc Cốc Pro Browser Tools & Cloud Vault Security Settings

    private func toggleCurrentTabReaderMode() {
        guard activeTabIdx >= 0 && activeTabIdx < tabs.count else { return }
        let js = """
        (function(){
          var el = document.getElementById('__nn_reader_css');
          if (el) { el.remove(); return 'off'; }
          var s = document.createElement('style');
          s.id = '__nn_reader_css';
          s.textContent = 'header,nav,aside,footer,[class*="sidebar"],[class*="banner"],[class*="ad-"],[id*="ads"]{display:none!important}body{max-width:720px!important;margin:0 auto!important;padding:20px 16px!important;font-size:18px!important;line-height:1.75!important;background:#0e121b!important;color:#e2e8f0!important}img{max-width:100%!important;height:auto!important;border-radius:10px!important}';
          document.head.appendChild(s);
          return 'on';
        })();
        """
        tabs[activeTabIdx].webView.evaluateJavaScript(js) { [weak self] res, _ in
            let on = (res as? String) == "on"
            self?.showShieldToast(on ? "Đã bật Chế độ Đọc báo (Reader)" : "Đã tắt Chế độ Đọc báo")
        }
    }

    private func promptFindInCurrentTab() {
        guard activeTabIdx >= 0 && activeTabIdx < tabs.count else { return }
        let ac = UIAlertController(title: "Tìm trong trang", message: "Nhập từ khóa cần tìm trên trang hiện tại", preferredStyle: .alert)
        ac.addTextField { tf in
            tf.placeholder = "Từ khóa..."
            tf.clearButtonMode = .whileEditing
        }
        ac.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        ac.addAction(UIAlertAction(title: "Tìm", style: .default) { [weak self] _ in
            guard let self = self, self.activeTabIdx >= 0 && self.activeTabIdx < self.tabs.count else { return }
            let raw = (ac.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return }
            let escaped = raw
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
            let js = "window.find('\(escaped)', false, false, true)"
            self.tabs[self.activeTabIdx].webView.evaluateJavaScript(js) { [weak self] res, _ in
                let found = (res as? Bool) ?? false
                self?.showShieldToast(found ? "Đã tìm thấy \"\(raw)\"" : "Không tìm thấy \"\(raw)\"")
            }
        })
        present(ac, animated: true)
    }

    private func toggleDesktopSiteForCurrentTab() {
        desktopSiteEnabled.toggle()
        guard activeTabIdx >= 0 && activeTabIdx < tabs.count else { return }
        let wv = tabs[activeTabIdx].webView
        wv.customUserAgent = desktopSiteEnabled
            ? "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"
            : nil
        wv.reload()
        showShieldToast(desktopSiteEnabled ? "Đang tải phiên bản Máy tính (Desktop)" : "Đã quay lại giao diện Di động")
    }

    // MARK: - Native iOS Microphone & Speech Recognition Bridge (vi-VN)

    private func emitVoiceEvent(_ type: String, text: String = "", error: String = "") {
        let payload: [String: Any] = ["type": type, "text": text, "error": error]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let jsonStr = String(data: data, encoding: .utf8) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.mediaWebView?.evaluateJavaScript("window.__nnNativeVoiceEvent&&window.__nnNativeVoiceEvent(\(jsonStr));")
        }
    }

    private func promptOpenAppSettings(title: String, message: String) {
        let ac = UIAlertController(title: title, message: message, preferredStyle: .alert)
        ac.addAction(UIAlertAction(title: "Đóng", style: .cancel))
        ac.addAction(UIAlertAction(title: "Mở Cài đặt", style: .default) { _ in
            if let u = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(u, options: [:], completionHandler: nil)
            }
        })
        present(ac, animated: true)
    }

    private func startNativeVoiceSearch() {
        let audioSession = AVAudioSession.sharedInstance()
        audioSession.requestRecordPermission { [weak self] micGranted in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard micGranted else {
                    self.emitVoiceEvent("error", error: "mic-denied")
                    self.promptOpenAppSettings(
                        title: "Cần quyền truy cập Micro",
                        message: "Hãy bật quyền Micro cho N&N trong Cài đặt iPhone để sử dụng tìm kiếm bằng giọng nói."
                    )
                    return
                }
                SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        switch authStatus {
                        case .authorized:
                            self.beginSpeechCapture()
                        case .denied, .restricted:
                            self.emitVoiceEvent("error", error: "speech-denied")
                            self.promptOpenAppSettings(
                                title: "Cần quyền Nhận diện giọng nói",
                                message: "Hãy bật quyền Nhận diện giọng nói (Speech Recognition) cho N&N trong Cài đặt iPhone."
                            )
                        case .notDetermined:
                            self.emitVoiceEvent("error", error: "speech-undetermined")
                        @unknown default:
                            self.emitVoiceEvent("error", error: "speech-unknown")
                        }
                    }
                }
            }
        }
    }

    /// Smart Peripheral Microphone Routing:
    /// - Wired headset/USB mic -> uses headset mic cleanly (zero BT quality drop)
    /// - Bluetooth headset WITH mic (AirPods/earbuds .bluetoothHFP) -> uses headset mic instead of iPhone mic!
    /// - Mic-less Bluetooth speaker (JBL/Marshall/Car A2DP) -> uses iPhone built-in mic without triggering broken HFP!
    private func configureSmartVoiceAudioSession(_ audioSession: AVAudioSession) throws -> String {
        // Step 1: Probe available inputs with .allowBluetooth + .allowBluetoothA2DP enabled
        try audioSession.setCategory(
            .playAndRecord,
            mode: .default,
            options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker]
        )
        let inputs = audioSession.availableInputs ?? []
        let wiredMic = inputs.first(where: { $0.portType == .headsetMic || $0.portType == .usbAudio })
        let btHfpMic = inputs.first(where: { $0.portType == .bluetoothHFP })
        let builtInMic = inputs.first(where: { $0.portType == .builtInMic })

        let routeLabel: String
        if let wm = wiredMic {
            try? audioSession.setPreferredInput(wm)
            routeLabel = "Tai nghe có dây"
        } else if let bt = btHfpMic {
            try? audioSession.setPreferredInput(bt)
            routeLabel = bt.portName.isEmpty ? "Tai nghe Bluetooth" : bt.portName
        } else {
            // Mic-less speaker (A2DP only) or no headset: omit .allowBluetooth so iOS NEVER stalls on non-existent HFP!
            try? audioSession.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.allowBluetoothA2DP, .defaultToSpeaker]
            )
            if let bi = builtInMic {
                try? audioSession.setPreferredInput(bi)
            } else {
                try? audioSession.setPreferredInput(nil)
            }
            let hasExternalA2dp = audioSession.currentRoute.outputs.contains(where: {
                $0.portType == .bluetoothA2DP || $0.portType == .airPlay || $0.portType == .lineOut
            })
            routeLabel = hasExternalA2dp ? "Micro điện thoại" : "Micro"
        }

        try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        if audioSession.isInputGainSettable {
            try? audioSession.setInputGain(1.0)
        }
        return routeLabel
    }

    private func beginSpeechCapture(retryAttempt: Int = 0) {
        voiceRouteRestoreWork?.cancel()
        voiceRouteRestoreWork = nil
        if retryAttempt == 0 {
            let hadNative = NNNativeAudioEngine.shared.isPlaying
            finishVoiceSessionNow(execute: false, restoreRoute: false)
            voiceHadNativePlaying = hadNative
            // Pause active native audio so speaker output NEVER bleeds into the microphone!
            if hadNative {
                NNNativeAudioEngine.shared.pause()
            }
        }
        if speechRecognizer == nil || speechRecognizer?.isAvailable == false {
            speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "vi-VN")) ?? SFSpeechRecognizer()
        }
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            emitVoiceEvent("error", error: "recognizer-unavailable")
            showShieldToast("Nhận diện giọng nói tạm thời không khả dụng")
            restoreAudioAfterVoice(shouldResumeNative: voiceHadNativePlaying)
            return
        }

        let audioSession = AVAudioSession.sharedInstance()
        let routeLabel: String
        do {
            routeLabel = try configureSmartVoiceAudioSession(audioSession)
        } catch {
            // Graceful fallback to built-in mic if an external peripheral rejected .playAndRecord
            do {
                try audioSession.setCategory(.record, mode: .measurement, options: [])
                if let bi = audioSession.availableInputs?.first(where: { $0.portType == .builtInMic }) {
                    try? audioSession.setPreferredInput(bi)
                }
                try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
                routeLabel = "Micro điện thoại"
            } catch {
                emitVoiceEvent("error", error: "audio-session")
                restoreAudioAfterVoice(shouldResumeNative: voiceHadNativePlaying)
                return
            }
        }

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let hwFmt = inputNode.outputFormat(forBus: 0)
        // Bluetooth HFP negotiation can take ~150-220ms before sampleRate becomes non-zero
        if (hwFmt.sampleRate <= 0 || hwFmt.channelCount == 0) && retryAttempt < 2 {
            if retryAttempt == 1, let bi = audioSession.availableInputs?.first(where: { $0.portType == .builtInMic }) {
                try? audioSession.setPreferredInput(bi)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
                self?.beginSpeechCapture(retryAttempt: retryAttempt + 1)
            }
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // Use Apple's full server-side neural Vietnamese ASR + search query optimization!
        request.requiresOnDeviceRecognition = false
        request.taskHint = .search
        if #available(iOS 16.0, *) {
            request.addsPunctuation = false
        }
        request.contextualStrings = [
            "nhạc trẻ", "bolero", "remix", "lofi", "mixset", "liên khúc", "album", "karaoke",
            "Sơn Tùng", "HIEUTHUHAI", "SOOBIN", "Đen Vâu", "Mỹ Tâm", "Hà Anh Tuấn", "Wren Evans",
            "phim xuyên không", "phim bộ", "YouTube", "Music", "Shorts", "tập mới nhất"
        ]
        speechAudioEngine = engine
        speechRecognitionRequest = request
        lastVoiceTranscript = ""

        inputNode.removeTap(onBus: 0)
        // Pass format: nil so AVAudioEngine binds the exact active mic hardware format (HFP 16kHz OR Built-in 48kHz)
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak request] buffer, _ in
            request?.append(buffer)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            if retryAttempt == 0 {
                // Retry once on built-in mic if Bluetooth HFP hardware refused start
                if let bi = audioSession.availableInputs?.first(where: { $0.portType == .builtInMic }) {
                    try? audioSession.setPreferredInput(bi)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
                    self?.beginSpeechCapture(retryAttempt: 1)
                }
                return
            }
            finishVoiceSessionNow(execute: false)
            emitVoiceEvent("error", error: "engine-start")
            return
        }

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        emitVoiceEvent("start", text: routeLabel == "Micro" ? "Đang nói..." : "Đang nghe (\(routeLabel))...")
        speechRecognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self = self else { return }
            if let res = result {
                let text = res.bestTranscription.formattedString
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:"))
                if !text.isEmpty {
                    self.lastVoiceTranscript = text
                    self.emitVoiceEvent("partial", text: text)
                }
                self.voiceStopWork?.cancel()
                if res.isFinal {
                    self.finishVoiceSessionNow(execute: true)
                    return
                }
                let stopWork = DispatchWorkItem { [weak self] in
                    self?.stopNativeVoiceSearch(execute: true)
                }
                self.voiceStopWork = stopWork
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: stopWork)
            }
            if error != nil && (self.speechAudioEngine != nil || self.speechRecognitionTask != nil) {
                self.finishVoiceSessionNow(execute: !self.lastVoiceTranscript.isEmpty)
            }
        }
    }

    private func restoreAudioAfterVoice(shouldResumeNative: Bool) {
        voiceRouteRestoreWork?.cancel()
        let session = AVAudioSession.sharedInstance()
        audioSessionPrepared = false
        // Step 1: Clear preferred input & deactivate recording session so Bluetooth IMMEDIATELY drops 16kHz HFP!
        try? session.setPreferredInput(nil)
        try? session.setActive(false, options: .notifyOthersOnDeactivation)

        // Step 2: Wait 220ms for Bluetooth A2DP 48kHz stereo renegotiation, then restore pristine `.playback` + DAC engine!
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let s = AVAudioSession.sharedInstance()
            try? s.setCategory(.playback, mode: .default, options: [])
            try? s.setPreferredSampleRate(48000)
            try? s.setActive(true)
            self.audioSessionPrepared = true
            NNNativeAudioEngine.shared.restorePlaybackAfterVoice(shouldResume: shouldResumeNative)
        }
        voiceRouteRestoreWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    private func stopNativeVoiceSearch(execute: Bool) {
        voiceStopWork?.cancel()
        voiceStopWork = nil
        if let engine = speechAudioEngine {
            if engine.isRunning { engine.stop() }
            engine.inputNode.removeTap(onBus: 0)
        }
        speechAudioEngine = nil
        speechRecognitionRequest?.endAudio()
        speechRecognitionRequest = nil

        // Wait up to 0.85s for Apple's cloud neural ASR to deliver the final rescored Vietnamese transcript
        if execute, let task = speechRecognitionTask {
            task.finish()
            let fallbackWork = DispatchWorkItem { [weak self] in
                self?.finishVoiceSessionNow(execute: true)
            }
            voiceStopWork = fallbackWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: fallbackWork)
            return
        }
        finishVoiceSessionNow(execute: false)
    }

    private func finishVoiceSessionNow(execute: Bool, restoreRoute: Bool = true) {
        voiceStopWork?.cancel()
        voiceStopWork = nil
        let captured = lastVoiceTranscript
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:"))
        let hadSession = (speechAudioEngine != nil || speechRecognitionTask != nil || !captured.isEmpty)

        if let engine = speechAudioEngine {
            if engine.isRunning { engine.stop() }
            engine.inputNode.removeTap(onBus: 0)
        }
        speechAudioEngine = nil
        speechRecognitionRequest?.endAudio()
        speechRecognitionRequest = nil
        speechRecognitionTask?.cancel()
        speechRecognitionTask = nil
        lastVoiceTranscript = ""

        let shouldResumeNative = voiceHadNativePlaying && !(execute && !captured.isEmpty)
        if restoreRoute {
            voiceHadNativePlaying = false
            restoreAudioAfterVoice(shouldResumeNative: shouldResumeNative)
        }

        if hadSession {
            if execute && !captured.isEmpty {
                emitVoiceEvent("final", text: captured)
            } else {
                emitVoiceEvent("end", text: "")
            }
        }
    }

    // MARK: - Cloud Security Authentication Gate (Face ID / PIN / Cloud Password / Reset Mail)

    private func authenticateAndOpenCloudVaultSettings() {
        let mgr = CloudVaultLockManager.shared
        // If custom 6-digit PIN or Face ID / Touch ID is enabled, offer seamless biometric/PIN unlock first,
        // and fall back to Cloud account password (with Admin reset email request) if unavailable or failed!
        if mgr.hasCustomPin || (mgr.useBiometrics && mgr.canUseBiometrics()) {
            mgr.authenticateForCloud(from: self) { [weak self] ok in
                guard let self = self else { return }
                if ok {
                    self.presentCloudVaultSettingsAlert()
                } else {
                    self.promptCloudPasswordForSecuritySettings()
                }
            }
            return
        }
        promptCloudPasswordForSecuritySettings()
    }

    private func promptCloudPasswordForSecuritySettings() {
        let ac = UIAlertController(
            title: "Xác thực Bảo mật Cloud",
            message: "Bắt buộc nhập mật khẩu tài khoản Cloud (hoặc xác thực Face ID / PIN) để truy cập mục bảo mật Cloud.",
            preferredStyle: .alert
        )
        ac.addTextField { tf in
            tf.placeholder = "Mật khẩu tài khoản Cloud"
            tf.isSecureTextEntry = true
            tf.textContentType = .password
        }
        ac.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        ac.addAction(UIAlertAction(title: "Quên mật khẩu? Gửi yêu cầu", style: .default) { [weak self] _ in
            self?.sendCloudPasswordResetRequestFromNative()
        })
        ac.addAction(UIAlertAction(title: "Xác thực", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let pw = ac.textFields?.first?.text ?? ""
            guard !pw.isEmpty else {
                self.showShieldToast("Vui lòng nhập mật khẩu Cloud")
                return
            }
            self.verifyCloudPasswordWithServer(pw) { ok, errMsg in
                if ok {
                    CloudVaultLockManager.shared.markUnlocked()
                    self.presentCloudVaultSettingsAlert()
                } else {
                    let fail = UIAlertController(
                        title: "Không thể xác thực",
                        message: errMsg ?? "Mật khẩu tài khoản Cloud không chính xác.",
                        preferredStyle: .alert
                    )
                    fail.addAction(UIAlertAction(title: "Đóng", style: .cancel))
                    fail.addAction(UIAlertAction(title: "Gửi yêu cầu cấp lại", style: .default) { [weak self] _ in
                        self?.sendCloudPasswordResetRequestFromNative()
                    })
                    self.present(fail, animated: true)
                }
            }
        })
        present(ac, animated: true)
    }

    private func verifyCloudPasswordWithServer(_ password: String, done: @escaping (Bool, String?) -> Void) {
        guard let url = URL(string: "\(sysBase)/api/cloud/verify-password") else {
            done(false, "URL không hợp lệ")
            return
        }
        syncCookiesCache { [weak self] in
            guard let self = self else { return }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(self.sysBase, forHTTPHeaderField: "Origin")
            if !self.cachedSysCookies.isEmpty {
                req.setValue(self.cachedSysCookies, forHTTPHeaderField: "Cookie")
            }
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["password": password])
            URLSession.shared.dataTask(with: req) { data, resp, err in
                DispatchQueue.main.async {
                    if let err = err {
                        done(false, err.localizedDescription)
                        return
                    }
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    let obj = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                    let ok = (code == 200) && ((obj?["ok"] as? Bool) == true)
                    done(ok, obj?["error"] as? String)
                }
            }.resume()
        }
    }

    private func sendCloudPasswordResetRequestFromNative() {
        guard let url = URL(string: "\(sysBase)/api/cloud/request-password-reset") else { return }
        showShieldToast("Đang gửi yêu cầu cấp lại mật khẩu tới Admin...")
        syncCookiesCache { [weak self] in
            guard let self = self else { return }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(self.sysBase, forHTTPHeaderField: "Origin")
            if !self.cachedSysCookies.isEmpty {
                req.setValue(self.cachedSysCookies, forHTTPHeaderField: "Cookie")
            }
            URLSession.shared.dataTask(with: req) { data, resp, _ in
                DispatchQueue.main.async {
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    let obj = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                    if code == 200 && (obj?["ok"] as? Bool) == true {
                        let okAlert = UIAlertController(
                            title: "Đã gửi yêu cầu hỗ trợ",
                            message: (obj?["message"] as? String) ?? "Đã gửi mail tới Admin! Sau khi Admin duyệt 1 chạm, bạn có thể đặt lại mật khẩu Cloud mới.",
                            preferredStyle: .alert
                        )
                        okAlert.addAction(UIAlertAction(title: "Đã hiểu", style: .default))
                        self.present(okAlert, animated: true)
                    } else {
                        self.showShieldToast((obj?["error"] as? String) ?? "Không gửi được yêu cầu lúc này")
                    }
                }
            }.resume()
        }
    }

    private func presentCloudVaultSettingsAlert() {
        let mgr = CloudVaultLockManager.shared
        let pinState = mgr.hasCustomPin ? "Đã cài PIN 6 số" : "Dùng \(mgr.biometricLabel)"
        let ac = UIAlertController(
            title: "Bảo mật N&N Cloud Vault",
            message: "Trạng thái: \(mgr.isLockEnabled ? "Đang bật" : "Đang tắt") • \(pinState)\nTự động khoá: \(mgr.autoLockLabel)",
            preferredStyle: .actionSheet
        )
        ac.addAction(UIAlertAction(title: mgr.isLockEnabled ? "Tắt khoá bảo mật Cloud" : "Bật khoá bảo mật Cloud", style: .default) { [weak self] _ in
            guard let self = self else { return }
            if mgr.isLockEnabled {
                mgr.authenticateForCloud(from: self) { ok in
                    if ok {
                        mgr.isLockEnabled = false
                        self.showShieldToast("Đã tắt khoá bảo mật Cloud")
                    }
                }
            } else {
                mgr.isLockEnabled = true
                mgr.lockNow()
                self.showShieldToast("Đã bật khoá bảo mật Cloud")
            }
        })
        ac.addAction(UIAlertAction(title: mgr.hasCustomPin ? "Đổi mã PIN 6 số" : "Tạo mã PIN 6 số riêng", style: .default) { [weak self] _ in
            guard let self = self else { return }
            mgr.presentPinSetup(from: self) { ok in
                if ok { self.showShieldToast("✓ Đã lưu mã PIN 6 số cho Cloud Vault") }
            }
        })
        if mgr.canUseBiometrics() {
            ac.addAction(UIAlertAction(title: mgr.useBiometrics ? "Tắt mở khoá bằng \(mgr.biometricLabel)" : "Bật mở khoá bằng \(mgr.biometricLabel)", style: .default) { [weak self] _ in
                mgr.useBiometrics.toggle()
                self?.showShieldToast(mgr.useBiometrics ? "✓ Đã bật \(mgr.biometricLabel) cho Cloud" : "Đã tắt \(mgr.biometricLabel) cho Cloud")
            })
        }
        ac.addAction(UIAlertAction(title: "Tự khoá: Ngay lập tức (Mặc định)", style: .default) { [weak self] _ in
            mgr.autoLockSeconds = 0
            self?.showShieldToast("Tự khoá Cloud: Ngay lập tức khi rời tab")
        })
        ac.addAction(UIAlertAction(title: "Tự khoá: Sau 1 phút", style: .default) { [weak self] _ in
            mgr.autoLockSeconds = 60
            self?.showShieldToast("Tự khoá Cloud: Sau 1 phút")
        })
        ac.addAction(UIAlertAction(title: "Tự khoá: Sau 5 phút", style: .default) { [weak self] _ in
            mgr.autoLockSeconds = 300
            self?.showShieldToast("Tự khoá Cloud: Sau 5 phút")
        })
        ac.addAction(UIAlertAction(title: "Khoá Cloud ngay bây giờ", style: .destructive) { [weak self] _ in
            mgr.lockNow()
            if self?.activeWorkspace == .cloud {
                self?.switchWorkspace(.media)
            }
            self?.showShieldToast("Đã khoá N&N Cloud Vault")
        })
        ac.addAction(UIAlertAction(title: "Đóng", style: .cancel))
        if let pop = ac.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(ac, animated: true)
    }
}
