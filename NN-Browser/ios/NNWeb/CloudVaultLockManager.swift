import UIKit
import LocalAuthentication
import Security
import CryptoKit

/// Native iOS Cloud Vault Security Manager (Face ID / Touch ID + 6-Digit Keychain PIN + App Switcher Blur Shield).
/// Protects access to the private N&N Cloud (Nextcloud) workspace with immediate auto-lock & exponential brute-force lockout.
final class CloudVaultLockManager {
    static let shared = CloudVaultLockManager()

    private let defaults = UserDefaults.standard
    private let kEnabled = "nn_cloud_vault_lock_enabled_v1"
    private let kUseBio = "nn_cloud_vault_use_bio_v1"
    private let kAutoLockSec = "nn_cloud_vault_autolock_sec_v1"
    private let kFailCount = "nn_cloud_vault_fail_count_v1"
    private let kLockedUntil = "nn_cloud_vault_locked_until_v1"

    private let keychainService = "vn.id.sys.nnweb.cloudvault"
    private let pinSaltAccount = "pin_salt_v1"
    private let pinHashAccount = "pin_hash_v1"

    private(set) var isUnlocked = false
    private var unlockedAt: Date?
    private var isPresentingGate = false

    private init() {
        if defaults.object(forKey: kEnabled) == nil {
            defaults.set(true, forKey: kEnabled)
        }
        if defaults.object(forKey: kUseBio) == nil {
            defaults.set(true, forKey: kUseBio)
        }
        if defaults.object(forKey: kAutoLockSec) == nil {
            defaults.set(0, forKey: kAutoLockSec) // Default: Immediate lock when leaving Cloud or locking screen
        }
    }

    var isLockEnabled: Bool {
        get { defaults.bool(forKey: kEnabled) }
        set {
            defaults.set(newValue, forKey: kEnabled)
            if !newValue { isUnlocked = true }
        }
    }

    var useBiometrics: Bool {
        get { defaults.bool(forKey: kUseBio) }
        set { defaults.set(newValue, forKey: kUseBio) }
    }

    /// 0 = Ngay lập tức, 60 = 1 phút, 300 = 5 phút
    var autoLockSeconds: Int {
        get { defaults.integer(forKey: kAutoLockSec) }
        set { defaults.set(max(0, newValue), forKey: kAutoLockSec) }
    }

    var autoLockLabel: String {
        switch autoLockSeconds {
        case 0: return "Ngay lập tức"
        case 60: return "Sau 1 phút"
        case 300: return "Sau 5 phút"
        default: return "Sau \(autoLockSeconds)s"
        }
    }

    var hasCustomPin: Bool {
        return readKeychainString(account: pinHashAccount) != nil
    }

    var biometricLabel: String {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) else {
            return "Mật mã thiết bị"
        }
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "Sinh trắc học"
        }
    }

    func canUseBiometrics() -> Bool {
        let ctx = LAContext()
        var err: NSError?
        return ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
    }

    func needsAuthentication() -> Bool {
        guard isLockEnabled else { return false }
        guard isUnlocked, let ts = unlockedAt else { return true }
        let limit = autoLockSeconds
        if limit <= 0 {
            return false // Still inside active unlocked Cloud session until lockNow() is called on leave/background
        }
        return Date().timeIntervalSince(ts) >= Double(limit)
    }

    func lockNow() {
        isUnlocked = false
        unlockedAt = nil
    }

    func markUnlocked() {
        isUnlocked = true
        unlockedAt = Date()
        defaults.set(0, forKey: kFailCount)
        defaults.set(0.0, forKey: kLockedUntil)
    }

    func remainingLockoutSeconds() -> Int {
        let until = defaults.double(forKey: kLockedUntil)
        let diff = until - Date().timeIntervalSince1970
        return diff > 0 ? Int(ceil(diff)) : 0
    }

    func saveCustomPin(_ pin: String) -> Bool {
        guard pin.count == 6, pin.allSatisfy({ $0.isNumber }) else { return false }
        var bytes = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return false }
        let salt = Data(bytes).base64EncodedString()
        let digest = sha256Hex("\(salt):nn-cloud-pin:\(pin)")
        guard writeKeychainString(salt, account: pinSaltAccount),
              writeKeychainString(digest, account: pinHashAccount) else {
            return false
        }
        isLockEnabled = true
        markUnlocked()
        return true
    }

    func clearCustomPin() {
        deleteKeychainItem(account: pinSaltAccount)
        deleteKeychainItem(account: pinHashAccount)
    }

    func verifyCustomPin(_ pin: String) -> (ok: Bool, lockedSecs: Int, fails: Int) {
        let rem = remainingLockoutSeconds()
        if rem > 0 {
            return (false, rem, defaults.integer(forKey: kFailCount))
        }
        guard let salt = readKeychainString(account: pinSaltAccount),
              let expected = readKeychainString(account: pinHashAccount) else {
            return (false, 0, 0)
        }
        let actual = sha256Hex("\(salt):nn-cloud-pin:\(pin)")
        if constantTimeEqual(actual, expected) {
            markUnlocked()
            return (true, 0, 0)
        }
        let fails = defaults.integer(forKey: kFailCount) + 1
        defaults.set(fails, forKey: kFailCount)
        let penalty: Double
        if fails < 5 { penalty = 0 }
        else if fails < 8 { penalty = 30 }
        else if fails < 11 { penalty = 120 }
        else { penalty = 300 }
        if penalty > 0 {
            defaults.set(Date().timeIntervalSince1970 + penalty, forKey: kLockedUntil)
        }
        return (false, Int(penalty), fails)
    }

    /// Presents Face ID / Touch ID / 6-digit PIN gate. Completion is always called on main queue.
    func authenticateForCloud(from presenter: UIViewController, completion: @escaping (Bool) -> Void) {
        if !needsAuthentication() {
            completion(true)
            return
        }
        if isPresentingGate {
            completion(false)
            return
        }
        isPresentingGate = true

        // If user has a custom 6-digit PIN configured, present our unified Vault PIN screen
        // (which also auto-triggers Face ID / Touch ID immediately when enabled!).
        if hasCustomPin {
            let vc = CloudVaultPinController(mode: .unlock) { [weak self] ok in
                self?.isPresentingGate = false
                completion(ok)
            }
            presenter.present(vc, animated: true)
            return
        }

        // No custom 6-digit PIN yet: authenticate directly via Face ID / Touch ID / iPhone Passcode!
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "Dùng mật mã"
        var authErr: NSError?
        let policy: LAPolicy = (useBiometrics && ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authErr))
            ? .deviceOwnerAuthentication
            : .deviceOwnerAuthentication

        if ctx.canEvaluatePolicy(policy, error: &authErr) {
            ctx.evaluatePolicy(policy, localizedReason: "Xác thực \(biometricLabel) để mở khu vực lưu trữ riêng tư N&N Cloud") { [weak self] success, _ in
                DispatchQueue.main.async {
                    self?.isPresentingGate = false
                    if success {
                        self?.markUnlocked()
                        completion(true)
                    } else {
                        completion(false)
                    }
                }
            }
        } else {
            // Device has no biometric or iPhone passcode: prompt user to create a 6-digit Cloud Vault PIN!
            let vc = CloudVaultPinController(mode: .setupNewPin) { [weak self] ok in
                self?.isPresentingGate = false
                completion(ok)
            }
            presenter.present(vc, animated: true)
        }
    }

    func presentPinSetup(from presenter: UIViewController, completion: ((Bool) -> Void)? = nil) {
        let vc = CloudVaultPinController(mode: .setupNewPin) { ok in
            completion?(ok)
        }
        presenter.present(vc, animated: true)
    }

    func makePrivacyShieldView(frame: CGRect) -> UIView {
        let container = UIView(frame: frame)
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
        blur.frame = container.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(blur)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let badge = UIView()
        badge.backgroundColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.18)
        badge.layer.cornerRadius = 28
        badge.layer.borderWidth = 1
        badge.layer.borderColor = UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 0.45).cgColor
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.widthAnchor.constraint(equalToConstant: 56).isActive = true
        badge.heightAnchor.constraint(equalToConstant: 56).isActive = true

        let lockIv = UIImageView(image: NNIconKit.image(.lock, size: 24, strokeWidth: 2.0))
        lockIv.tintColor = UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1)
        lockIv.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(lockIv)
        NSLayoutConstraint.activate([
            lockIv.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            lockIv.centerYAnchor.constraint(equalTo: badge.centerYAnchor)
        ])

        let title = UILabel()
        title.text = "N&N Cloud Vault"
        title.font = .boldSystemFont(ofSize: 18)
        title.textColor = .white

        let sub = UILabel()
        sub.text = "Dữ liệu Cloud được bảo vệ riêng tư"
        sub.font = .systemFont(ofSize: 13)
        sub.textColor = UIColor(red: 0.62, green: 0.69, blue: 0.79, alpha: 1)

        stack.addArrangedSubview(badge)
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(sub)
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        return container
    }

    // MARK: - Keychain & Crypto Helpers
    private func sha256Hex(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.utf8)
        let bb = Array(b.utf8)
        guard ab.count == bb.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<ab.count { diff |= ab[i] ^ bb[i] }
        return diff == 0
    }

    private func writeKeychainString(_ value: String, account: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        deleteKeychainItem(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    private func readKeychainString(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private func deleteKeychainItem(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Tactile 6-Digit PIN & Biometric Modal Controller for N&N Cloud Vault.
final class CloudVaultPinController: UIViewController {
    enum Mode {
        case unlock
        case setupNewPin
    }

    private let mode: Mode
    private let onComplete: (Bool) -> Void
    private var enteredPin = ""
    private var firstSetupPin = ""
    private var isConfirmStep = false
    private var lockTimer: Timer?
    private var didAutoTryBio = false

    private let titleLbl = UILabel()
    private let subLbl = UILabel()
    private let msgLbl = UILabel()
    private let dotsStack = UIStackView()
    private var dotViews: [UIView] = []
    private let impactGen = UIImpactFeedbackGenerator(style: .light)

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    init(mode: Mode, onComplete: @escaping (Bool) -> Void) {
        self.mode = mode
        self.onComplete = onComplete
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        lockTimer?.invalidate()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.031, green: 0.039, blue: 0.059, alpha: 0.96)
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
        blur.frame = view.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(blur)

        let closeBtn = UIButton(type: .system)
        closeBtn.setTitle("Hủy", for: .normal)
        closeBtn.setTitleColor(UIColor(red: 0.65, green: 0.72, blue: 0.82, alpha: 1), for: .normal)
        closeBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        closeBtn.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(closeBtn)

        let iconWrap = UIView()
        iconWrap.backgroundColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.16)
        iconWrap.layer.cornerRadius = 28
        iconWrap.layer.borderWidth = 1
        iconWrap.layer.borderColor = UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 0.4).cgColor
        iconWrap.translatesAutoresizingMaskIntoConstraints = false
        let lockIv = UIImageView(image: NNIconKit.image(.lock, size: 24, strokeWidth: 2.0))
        lockIv.tintColor = UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1)
        lockIv.translatesAutoresizingMaskIntoConstraints = false
        iconWrap.addSubview(lockIv)
        NSLayoutConstraint.activate([
            iconWrap.widthAnchor.constraint(equalToConstant: 56),
            iconWrap.heightAnchor.constraint(equalToConstant: 56),
            lockIv.centerXAnchor.constraint(equalTo: iconWrap.centerXAnchor),
            lockIv.centerYAnchor.constraint(equalTo: iconWrap.centerYAnchor)
        ])

        titleLbl.text = mode == .unlock ? "Mở khoá N&N Cloud" : "Tạo mã PIN 6 số"
        titleLbl.font = .boldSystemFont(ofSize: 20)
        titleLbl.textColor = .white
        titleLbl.textAlignment = .center

        subLbl.text = mode == .unlock
            ? "Nhập mã PIN 6 số hoặc dùng \(CloudVaultLockManager.shared.biometricLabel)"
            : "Thiết lập mã PIN 6 số để bảo vệ dữ liệu N&N Cloud trên thiết bị này"
        subLbl.font = .systemFont(ofSize: 13)
        subLbl.textColor = UIColor(red: 0.62, green: 0.69, blue: 0.79, alpha: 1)
        subLbl.textAlignment = .center
        subLbl.numberOfLines = 2

        dotsStack.axis = .horizontal
        dotsStack.spacing = 14
        dotsStack.alignment = .center
        for _ in 0..<6 {
            let d = UIView()
            d.layer.cornerRadius = 7
            d.layer.borderWidth = 2
            d.layer.borderColor = UIColor(red: 0.38, green: 0.45, blue: 0.56, alpha: 1).cgColor
            d.backgroundColor = .clear
            d.translatesAutoresizingMaskIntoConstraints = false
            d.widthAnchor.constraint(equalToConstant: 14).isActive = true
            d.heightAnchor.constraint(equalToConstant: 14).isActive = true
            dotViews.append(d)
            dotsStack.addArrangedSubview(d)
        }

        msgLbl.font = .systemFont(ofSize: 12.5, weight: .medium)
        msgLbl.textColor = UIColor(red: 0.98, green: 0.56, blue: 0.56, alpha: 1)
        msgLbl.textAlignment = .center
        msgLbl.numberOfLines = 2
        msgLbl.translatesAutoresizingMaskIntoConstraints = false
        msgLbl.heightAnchor.constraint(greaterThanOrEqualToConstant: 20).isActive = true

        let padStack = UIStackView()
        padStack.axis = .vertical
        padStack.spacing = 14
        let rows: [[String]] = [
            ["1", "2", "3"],
            ["4", "5", "6"],
            ["7", "8", "9"],
            [mode == .unlock && CloudVaultLockManager.shared.useBiometrics ? "bio" : "", "0", "back"]
        ]
        for row in rows {
            let rStack = UIStackView()
            rStack.axis = .horizontal
            rStack.spacing = 18
            rStack.distribution = .fillEqually
            for item in row {
                rStack.addArrangedSubview(makeKeyButton(item))
            }
            padStack.addArrangedSubview(rStack)
        }

        let mainStack = UIStackView(arrangedSubviews: [iconWrap, titleLbl, subLbl, dotsStack, msgLbl, padStack])
        mainStack.axis = .vertical
        mainStack.alignment = .center
        mainStack.spacing = 14
        mainStack.setCustomSpacing(20, after: subLbl)
        mainStack.setCustomSpacing(16, after: msgLbl)
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mainStack)

        NSLayoutConstraint.activate([
            closeBtn.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            closeBtn.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            mainStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            mainStack.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 10),
            mainStack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            mainStack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24)
        ])

        refreshLockoutBanner()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if mode == .unlock && !didAutoTryBio && CloudVaultLockManager.shared.useBiometrics && CloudVaultLockManager.shared.canUseBiometrics() {
            didAutoTryBio = true
            triggerBiometricUnlock()
        }
    }

    private func makeKeyButton(_ key: String) -> UIView {
        if key.isEmpty {
            let spacer = UIView()
            spacer.translatesAutoresizingMaskIntoConstraints = false
            spacer.widthAnchor.constraint(equalToConstant: 72).isActive = true
            spacer.heightAnchor.constraint(equalToConstant: 72).isActive = true
            return spacer
        }
        let btn = UIButton(type: .system)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.widthAnchor.constraint(equalToConstant: 72).isActive = true
        btn.heightAnchor.constraint(equalToConstant: 72).isActive = true
        btn.layer.cornerRadius = 36
        if key == "bio" {
            btn.setTitle(CloudVaultLockManager.shared.biometricLabel == "Face ID" ? "Face" : "ID", for: .normal)
            btn.titleLabel?.font = .boldSystemFont(ofSize: 13)
            btn.setTitleColor(UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1), for: .normal)
            btn.backgroundColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 0.14)
            btn.addTarget(self, action: #selector(bioTapped), for: .touchUpInside)
        } else if key == "back" {
            btn.setTitle("⌫", for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 22, weight: .medium)
            btn.setTitleColor(UIColor(red: 0.78, green: 0.84, blue: 0.92, alpha: 1), for: .normal)
            btn.backgroundColor = UIColor(white: 1, alpha: 0.05)
            btn.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        } else {
            btn.setTitle(key, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 26, weight: .semibold)
            btn.setTitleColor(.white, for: .normal)
            btn.backgroundColor = UIColor(white: 1, alpha: 0.1)
            btn.layer.borderWidth = 0.8
            btn.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
            btn.accessibilityIdentifier = key
            btn.addTarget(self, action: #selector(digitTapped(_:)), for: .touchUpInside)
        }
        return btn
    }

    private func updateDots() {
        for (idx, dot) in dotViews.enumerated() {
            let filled = idx < enteredPin.count
            dot.backgroundColor = filled ? UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1) : .clear
            dot.layer.borderColor = filled
                ? UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1).cgColor
                : UIColor(red: 0.38, green: 0.45, blue: 0.56, alpha: 1).cgColor
            dot.transform = filled ? CGAffineTransform(scaleX: 1.15, y: 1.15) : .identity
        }
    }

    private func shakeDots() {
        let anim = CAKeyframeAnimation(keyPath: "transform.translation.x")
        anim.timingFunction = CAMediaTimingFunction(name: .linear)
        anim.duration = 0.36
        anim.values = [-10, 10, -8, 8, -4, 4, 0]
        dotsStack.layer.add(anim, forKey: "shake")
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    private func refreshLockoutBanner() {
        guard mode == .unlock else { return }
        let rem = CloudVaultLockManager.shared.remainingLockoutSeconds()
        if rem > 0 {
            msgLbl.text = "Sai mã PIN quá nhiều lần. Thử lại sau \(rem)s."
            if lockTimer == nil {
                lockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                    self?.refreshLockoutBanner()
                }
            }
        } else {
            lockTimer?.invalidate()
            lockTimer = nil
            if (msgLbl.text ?? "").contains("Thử lại sau") {
                msgLbl.text = ""
            }
        }
    }

    @objc private func digitTapped(_ sender: UIButton) {
        if mode == .unlock && CloudVaultLockManager.shared.remainingLockoutSeconds() > 0 {
            shakeDots()
            return
        }
        guard let d = sender.accessibilityIdentifier, enteredPin.count < 6 else { return }
        impactGen.impactOccurred()
        enteredPin.append(d)
        msgLbl.text = ""
        updateDots()
        if enteredPin.count == 6 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.evaluateEnteredPin()
            }
        }
    }

    @objc private func backTapped() {
        guard !enteredPin.isEmpty else { return }
        enteredPin.removeLast()
        updateDots()
    }

    @objc private func bioTapped() {
        triggerBiometricUnlock()
    }

    private func triggerBiometricUnlock() {
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "Nhập mã PIN"
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) else { return }
        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Mở khoá N&N Cloud Vault") { [weak self] ok, _ in
            DispatchQueue.main.async {
                if ok {
                    CloudVaultLockManager.shared.markUnlocked()
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    self?.dismiss(animated: true) { self?.onComplete(true) }
                }
            }
        }
    }

    private func evaluateEnteredPin() {
        switch mode {
        case .unlock:
            let res = CloudVaultLockManager.shared.verifyCustomPin(enteredPin)
            if res.ok {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss(animated: true) { [onComplete] in onComplete(true) }
            } else {
                enteredPin = ""
                updateDots()
                shakeDots()
                if res.lockedSecs > 0 {
                    refreshLockoutBanner()
                } else {
                    let left = max(0, 5 - res.fails)
                    msgLbl.text = "Mã PIN không đúng (còn \(left) lần thử)."
                }
            }
        case .setupNewPin:
            if !isConfirmStep {
                firstSetupPin = enteredPin
                enteredPin = ""
                isConfirmStep = true
                titleLbl.text = "Xác nhận mã PIN 6 số"
                subLbl.text = "Nhập lại mã PIN vừa tạo để xác nhận"
                updateDots()
            } else if enteredPin == firstSetupPin {
                if CloudVaultLockManager.shared.saveCustomPin(enteredPin) {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    dismiss(animated: true) { [onComplete] in onComplete(true) }
                } else {
                    enteredPin = ""
                    updateDots()
                    msgLbl.text = "Không thể lưu vào Keychain thiết bị."
                }
            } else {
                firstSetupPin = ""
                enteredPin = ""
                isConfirmStep = false
                titleLbl.text = "Tạo mã PIN 6 số"
                subLbl.text = "Mã PIN không khớp — hãy nhập lại từ đầu"
                msgLbl.text = "Hai lần nhập PIN không trùng khớp."
                updateDots()
                shakeDots()
            }
        }
    }

    @objc private func cancelTapped() {
        dismiss(animated: true) { [onComplete] in onComplete(false) }
    }
}
