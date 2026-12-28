import UIKit

/// Phone/iPad UIWindowSceneDelegate for the multi-scene CarPlay Edition target.
/// Mounts the exact same full-featured BrowserViewController on the iPhone screen
/// while NNCarPlaySceneDelegate simultaneously drives the vehicle's CarPlay display.
final class NNPhoneSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: windowScene)
        win.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 1)
        win.rootViewController = BrowserViewController()
        win.makeKeyAndVisible()
        self.window = win

        if let url = connectionOptions.urlContexts.first?.url {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                let target = AppDelegate.extractTargetMediaUrl(from: url)
                guard !target.isEmpty else { return }
                NotificationCenter.default.post(
                    name: Notification.Name("nnDeepLinkOpenUrl"),
                    object: nil,
                    userInfo: ["url": target]
                )
            }
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let url = URLContexts.first?.url else { return }
        let target = AppDelegate.extractTargetMediaUrl(from: url)
        guard !target.isEmpty else { return }
        NotificationCenter.default.post(
            name: Notification.Name("nnDeepLinkOpenUrl"),
            object: nil,
            userInfo: ["url": target]
        )
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        if NNNativeAudioEngine.shared.isActive {
            NNNativeAudioEngine.shared.ensureRunningForBackground()
        }
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        if NNNativeAudioEngine.shared.isActive {
            NNNativeAudioEngine.shared.ensureRunningForBackground()
        }
    }
}
