import Foundation

/// Lightweight zero-dependency bridge so BrowserViewController & AppDelegate can cooperate
/// cleanly with NNCarPlaySceneDelegate when running in the CarPlay Edition target,
/// while keeping the standard NNWeb target 100% free of CarPlay.framework linkage.
final class NNCarPlayBridge {
    static let shared = NNCarPlayBridge()

    var isCarPlayConnected: Bool = false
    var hasActiveCarPlayQueue: Bool = false
    var onRemoteNext: (() -> Bool)?
    var onRemotePrev: (() -> Bool)?

    private init() {}
}
