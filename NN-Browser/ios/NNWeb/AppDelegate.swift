import UIKit
import AVFoundation

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    static var orientationMask: UIInterfaceOrientationMask = .allButUpsideDown
    var window: UIWindow?

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return Self.orientationMask
    }

    static func applyOrientation(_ mask: UIInterfaceOrientationMask, preferred: UIInterfaceOrientationMask? = nil) {
        orientationMask = mask
        DispatchQueue.main.async {
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
            if #available(iOS 16.0, *) {
                scene.windows.forEach { $0.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
                let target = preferred ?? mask
                let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: target)
                scene.requestGeometryUpdate(prefs) { _ in }
            } else {
                let rawOrient: Int
                if mask == .landscape || mask == .landscapeRight {
                    rawOrient = UIInterfaceOrientation.landscapeRight.rawValue
                } else if mask == .portrait {
                    rawOrient = UIInterfaceOrientation.portrait.rawValue
                } else {
                    rawOrient = UIInterfaceOrientation.unknown.rawValue
                }
                if rawOrient != UIInterfaceOrientation.unknown.rawValue {
                    UIDevice.current.setValue(rawOrient, forKey: "orientation")
                }
                UIViewController.attemptRotationToDeviceOrientation()
            }
        }
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // Configure category lazily without activating hardware audio session until playback begins
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        application.beginReceivingRemoteControlEvents()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )

        // Multi-scene CarPlay Edition creates its windows via NNPhoneSceneDelegate & NNCarPlaySceneDelegate;
        // standard NNWeb target creates its single UIWindow directly here.
        if Bundle.main.object(forInfoDictionaryKey: "UIApplicationSceneManifest") == nil {
            let win = UIWindow(frame: UIScreen.main.bounds)
            win.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
            win.rootViewController = BrowserViewController()
            win.makeKeyAndVisible()
            self.window = win
            if let launchUrl = launchOptions?[.url] as? URL {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    self.dispatchDeepLink(launchUrl)
                }
            }
        }
        return true
    }

    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        dispatchDeepLink(url)
        return true
    }

    private func dispatchDeepLink(_ url: URL) {
        let target = Self.extractTargetMediaUrl(from: url)
        guard !target.isEmpty else { return }
        NotificationCenter.default.post(
            name: Notification.Name("nnDeepLinkOpenUrl"),
            object: nil,
            userInfo: ["url": target]
        )
    }

    static func extractTargetMediaUrl(from url: URL) -> String {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []
        if let v = items.first(where: { $0.name == "v" })?.value, v.count == 11 {
            return "https://sys.id.vn/watch?v=\(v)"
        }
        let raw = items.first(where: { $0.name == "url" || $0.name == "u" })?.value ?? url.absoluteString
        let patterns = [
            "(?:youtube\\.com/watch\\?[^\\s]*v=|youtu\\.be/|youtube\\.com/shorts/|youtube\\.com/live/|youtube\\.com/embed/)([A-Za-z0-9_-]{11})"
        ]
        for pat in patterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
               let m = rx.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
               let r = Range(m.range(at: 1), in: raw) {
                return "https://sys.id.vn/watch?v=\(raw[r])"
            }
        }
        if url.host == "music" { return "https://sys.id.vn/music" }
        return ""
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        if NNNativeAudioEngine.shared.isActive {
            NNNativeAudioEngine.shared.ensureRunningForBackground()
        }
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        if NNNativeAudioEngine.shared.isActive {
            NNNativeAudioEngine.shared.ensureRunningForBackground()
        }
    }

    func configureBackgroundAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            if session.category != .playback || session.mode != .default || !session.categoryOptions.isEmpty {
                try session.setCategory(.playback, mode: .default, options: [])
            }
            let isBluetooth = session.currentRoute.outputs.contains {
                $0.portType == .bluetoothA2DP || $0.portType == .bluetoothHFP || $0.portType == .bluetoothLE
            }
            if !isBluetooth && abs(session.sampleRate - 48000.0) > 100.0 {
                try? session.setPreferredSampleRate(48000)
            }
            try session.setActive(true)
        } catch {
            // Keep app running even if another call temporarily holds audio focus
        }
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeVal = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
        if type == .began {
            NotificationCenter.default.post(name: Notification.Name("nnAudioInterruptionBegan"), object: nil)
            return
        }
        if type == .ended {
            let optsVal = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optsVal).contains(.shouldResume)
            if shouldResume {
                configureBackgroundAudioSession()
            }
            NotificationCenter.default.post(
                name: Notification.Name("nnAudioInterruptionEnded"),
                object: nil,
                userInfo: ["shouldResume": shouldResume]
            )
        }
    }
}
