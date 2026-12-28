import UIKit

/// Flagship Frosted Obsidian Glass Tools Bottom Sheet (UI/UX Pro Max)
/// Compact 4-Icon Quick Control Row + Minimal Grouped List + Slim Account Footer.
final class ToolsMenuSheetController: UIViewController {
    struct State {
        var email: String
        var warpEnabled: Bool
        var adblockEnabled: Bool
        var darkWebEnabled: Bool
        var lightThemeEnabled: Bool
        var incognitoEnabled: Bool
        var desktopSiteEnabled: Bool
        var cloudLockEnabled: Bool
        var historyCount: Int
        var bookmarkCount: Int
        var downloadCount: Int
        var hasCurrentUrl: Bool
    }

    enum Action {
        case toggleVpn
        case toggleAdblock
        case toggleDarkWeb
        case toggleLightTheme
        case toggleIncognito
        case toggleReaderMode
        case findInPage
        case toggleDesktopSite
        case shareCurrentPage
        case openCloudVaultSettings
        case openHistory
        case openBookmarks
        case openDownloads
        case toggleBookmarkCurrent
        case logout
    }

    private let state: State
    private let onAction: (Action) -> Void

    init(state: State, onAction: @escaping (Action) -> Void) {
        self.state = state
        self.onAction = onAction
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        state.lightThemeEnabled ? .darkContent : .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let isLight = state.lightThemeEnabled
        view.backgroundColor = isLight
            ? UIColor(red: 0.965, green: 0.973, blue: 0.985, alpha: 0.96)
            : UIColor(red: 0.04, green: 0.052, blue: 0.085, alpha: 0.94)

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: isLight ? .systemChromeMaterialLight : .systemChromeMaterialDark))
        blur.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(blur)
        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: view.topAnchor),
            blur.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            blur.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        if #available(iOS 16.0, *), let sheet = sheetPresentationController {
            let compactDetent = UISheetPresentationController.Detent.custom(identifier: .init("compactTools")) { _ in
                return self.state.hasCurrentUrl ? 620 : 510
            }
            sheet.detents = [compactDetent, .large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 24
        } else if #available(iOS 15.0, *), let sheet = sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 24
        }

        let scroll = UIScrollView()
        scroll.showsVerticalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        // 4-Column Quick Control Icon Row (Flagship Compact Design)
        let quickRow = UIStackView(arrangedSubviews: [
            makeQuickCircle(kind: .vpnShield, title: "VPN", active: state.warpEnabled, tag: 1),
            makeQuickCircle(kind: .adblockShield, title: "Chặn QC", active: state.adblockEnabled, tag: 2),
            makeQuickCircle(kind: .nightMoon, title: "Đọc Tối", active: state.darkWebEnabled, tag: 3),
            makeQuickCircle(kind: .incognitoMask, title: "Ẩn danh", active: state.incognitoEnabled, tag: 4)
        ])
        quickRow.axis = .horizontal
        quickRow.spacing = 8
        quickRow.distribution = .fillEqually
        stack.addArrangedSubview(quickRow)

        // Grouped Action Card
        let groupCard = UIStackView()
        groupCard.axis = .vertical
        groupCard.spacing = 0
        groupCard.backgroundColor = isLight ? .white : UIColor(white: 1, alpha: 0.06)
        groupCard.layer.cornerRadius = 16
        groupCard.layer.masksToBounds = true
        groupCard.layer.borderWidth = 0.8
        groupCard.layer.borderColor = (isLight ? UIColor(red: 0.85, green: 0.88, blue: 0.93, alpha: 1) : UIColor(white: 1, alpha: 0.1)).cgColor

        groupCard.addArrangedSubview(makeActionRow(
            kind: .lock,
            title: "Bảo mật Cloud (Face ID / PIN)",
            badge: state.cloudLockEnabled ? "Đang bật" : "Tắt",
            tag: 11
        ))
        groupCard.addArrangedSubview(makeDivider())
        groupCard.addArrangedSubview(makeActionRow(
            kind: isLight ? .sunLight : .nightMoon,
            title: "Giao diện trình duyệt",
            badge: isLight ? "Sáng" : "Tối",
            tag: 9
        ))
        groupCard.addArrangedSubview(makeDivider())
        groupCard.addArrangedSubview(makeActionRow(
            kind: .historyClock,
            title: "Lịch sử duyệt web",
            badge: "\(state.historyCount)",
            tag: 5
        ))
        groupCard.addArrangedSubview(makeDivider())
        groupCard.addArrangedSubview(makeActionRow(
            kind: .bookmarkRibbon,
            title: "Dấu trang đã lưu",
            badge: "\(state.bookmarkCount)",
            tag: 6
        ))
        groupCard.addArrangedSubview(makeDivider())
        groupCard.addArrangedSubview(makeActionRow(
            kind: .downloadTray,
            title: "Quản lý tải xuống",
            badge: "\(state.downloadCount)",
            tag: 10
        ))
        if state.hasCurrentUrl {
            groupCard.addArrangedSubview(makeDivider())
            groupCard.addArrangedSubview(makeActionRow(
                kind: .fileDoc,
                title: "Chế độ Đọc báo (Reader)",
                badge: nil,
                tag: 12
            ))
            groupCard.addArrangedSubview(makeDivider())
            groupCard.addArrangedSubview(makeActionRow(
                kind: .web,
                title: "Trang cho máy tính (Desktop)",
                badge: state.desktopSiteEnabled ? "Bật" : "Tắt",
                tag: 13
            ))
            groupCard.addArrangedSubview(makeDivider())
            groupCard.addArrangedSubview(makeActionRow(
                kind: .seekForward,
                title: "Tìm từ khóa trong trang",
                badge: nil,
                tag: 14
            ))
            groupCard.addArrangedSubview(makeDivider())
            groupCard.addArrangedSubview(makeActionRow(
                kind: .starSave,
                title: "Lưu / Bỏ lưu trang này",
                badge: nil,
                tag: 7
            ))
            groupCard.addArrangedSubview(makeDivider())
            groupCard.addArrangedSubview(makeActionRow(
                kind: .forward,
                title: "Chia sẻ liên kết trang",
                badge: nil,
                tag: 15
            ))
        }
        stack.addArrangedSubview(groupCard)

        // Slim Account & Logout Footer
        let footer = UIView()
        footer.backgroundColor = isLight ? .white : UIColor(white: 1, alpha: 0.05)
        footer.layer.cornerRadius = 14
        footer.layer.borderWidth = 0.8
        footer.layer.borderColor = (isLight ? UIColor(red: 0.85, green: 0.88, blue: 0.93, alpha: 1) : UIColor(white: 1, alpha: 0.09)).cgColor
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let acctIcon = UIImageView(image: NNIconKit.image(.userCircle, size: 18, strokeWidth: 1.9))
        acctIcon.tintColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1)
        acctIcon.translatesAutoresizingMaskIntoConstraints = false

        let emailLbl = UILabel()
        emailLbl.text = state.email.isEmpty ? "Tài khoản N&N" : state.email
        emailLbl.font = .systemFont(ofSize: 12.5, weight: .medium)
        emailLbl.textColor = isLight ? UIColor(red: 0.12, green: 0.16, blue: 0.24, alpha: 1) : UIColor(red: 0.82, green: 0.87, blue: 0.93, alpha: 1)
        emailLbl.lineBreakMode = .byTruncatingMiddle
        emailLbl.translatesAutoresizingMaskIntoConstraints = false

        let logoutBtn = UIButton(type: .system)
        logoutBtn.tag = 8
        logoutBtn.setTitle("Đăng xuất", for: .normal)
        logoutBtn.setTitleColor(isLight ? UIColor(red: 0.86, green: 0.18, blue: 0.18, alpha: 1) : UIColor(red: 0.98, green: 0.48, blue: 0.48, alpha: 1), for: .normal)
        logoutBtn.titleLabel?.font = .boldSystemFont(ofSize: 12)
        logoutBtn.backgroundColor = UIColor(red: 0.93, green: 0.27, blue: 0.27, alpha: isLight ? 0.12 : 0.16)
        logoutBtn.layer.cornerRadius = 9
        logoutBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        logoutBtn.addTarget(self, action: #selector(itemTapped(_:)), for: .touchUpInside)
        logoutBtn.translatesAutoresizingMaskIntoConstraints = false

        footer.addSubview(acctIcon)
        footer.addSubview(emailLbl)
        footer.addSubview(logoutBtn)
        NSLayoutConstraint.activate([
            acctIcon.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 12),
            acctIcon.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            acctIcon.widthAnchor.constraint(equalToConstant: 18),
            acctIcon.heightAnchor.constraint(equalToConstant: 18),

            emailLbl.leadingAnchor.constraint(equalTo: acctIcon.trailingAnchor, constant: 8),
            emailLbl.trailingAnchor.constraint(lessThanOrEqualTo: logoutBtn.leadingAnchor, constant: -8),
            emailLbl.centerYAnchor.constraint(equalTo: footer.centerYAnchor),

            logoutBtn.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -8),
            logoutBtn.centerYAnchor.constraint(equalTo: footer.centerYAnchor)
        ])
        stack.addArrangedSubview(footer)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -16)
        ])
    }

    private func makeQuickCircle(kind: NNIconKind, title: String, active: Bool, tag: Int) -> UIView {
        let isLight = state.lightThemeEnabled
        let wrap = UIButton(type: .system)
        wrap.tag = tag
        wrap.translatesAutoresizingMaskIntoConstraints = false
        wrap.heightAnchor.constraint(equalToConstant: 72).isActive = true
        wrap.addTarget(self, action: #selector(itemTapped(_:)), for: .touchUpInside)

        let circle = UIView()
        circle.backgroundColor = active
            ? UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1)
            : (isLight ? .white : UIColor(white: 1, alpha: 0.09))
        circle.layer.cornerRadius = 23
        circle.layer.borderWidth = active ? 0 : 0.8
        circle.layer.borderColor = (isLight ? UIColor(red: 0.84, green: 0.87, blue: 0.92, alpha: 1) : UIColor(white: 1, alpha: 0.14)).cgColor
        circle.isUserInteractionEnabled = false
        circle.translatesAutoresizingMaskIntoConstraints = false

        let iv = UIImageView(image: NNIconKit.image(kind, size: 20, strokeWidth: 1.9))
        iv.tintColor = active ? .white : (isLight ? UIColor(red: 0.2, green: 0.25, blue: 0.34, alpha: 1) : UIColor(red: 0.78, green: 0.84, blue: 0.92, alpha: 1))
        iv.contentMode = .scaleAspectFit
        iv.translatesAutoresizingMaskIntoConstraints = false
        circle.addSubview(iv)

        let lbl = UILabel()
        lbl.text = title
        lbl.font = .systemFont(ofSize: 11.5, weight: .semibold)
        lbl.textColor = active
            ? (isLight ? UIColor(red: 0.02, green: 0.59, blue: 0.41, alpha: 1) : UIColor(red: 0.43, green: 0.91, blue: 0.72, alpha: 1))
            : (isLight ? UIColor(red: 0.28, green: 0.33, blue: 0.42, alpha: 1) : UIColor(red: 0.7, green: 0.76, blue: 0.84, alpha: 1))
        lbl.textAlignment = .center
        lbl.isUserInteractionEnabled = false
        lbl.translatesAutoresizingMaskIntoConstraints = false

        wrap.addSubview(circle)
        wrap.addSubview(lbl)
        NSLayoutConstraint.activate([
            circle.topAnchor.constraint(equalTo: wrap.topAnchor),
            circle.centerXAnchor.constraint(equalTo: wrap.centerXAnchor),
            circle.widthAnchor.constraint(equalToConstant: 46),
            circle.heightAnchor.constraint(equalToConstant: 46),

            iv.centerXAnchor.constraint(equalTo: circle.centerXAnchor),
            iv.centerYAnchor.constraint(equalTo: circle.centerYAnchor),

            lbl.topAnchor.constraint(equalTo: circle.bottomAnchor, constant: 6),
            lbl.leadingAnchor.constraint(equalTo: wrap.leadingAnchor),
            lbl.trailingAnchor.constraint(equalTo: wrap.trailingAnchor)
        ])
        return wrap
    }

    private func makeActionRow(kind: NNIconKind, title: String, badge: String?, tag: Int) -> UIView {
        let btn = UIButton(type: .system)
        btn.tag = tag
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(equalToConstant: 46).isActive = true
        btn.addTarget(self, action: #selector(itemTapped(_:)), for: .touchUpInside)

        let iv = UIImageView(image: NNIconKit.image(kind, size: 18, strokeWidth: 1.9))
        iv.tintColor = UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1)
        iv.contentMode = .scaleAspectFit
        iv.isUserInteractionEnabled = false
        iv.translatesAutoresizingMaskIntoConstraints = false

        let isLight = state.lightThemeEnabled
        let lbl = UILabel()
        lbl.text = title
        lbl.font = .systemFont(ofSize: 14, weight: .medium)
        lbl.textColor = isLight ? UIColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 1) : .white
        lbl.isUserInteractionEnabled = false
        lbl.translatesAutoresizingMaskIntoConstraints = false

        let chev = UIImageView(image: NNIconKit.image(.chevronRight, size: 13, strokeWidth: 2.1))
        chev.tintColor = isLight ? UIColor(red: 0.58, green: 0.64, blue: 0.72, alpha: 1) : UIColor(red: 0.5, green: 0.57, blue: 0.68, alpha: 1)
        chev.isUserInteractionEnabled = false
        chev.translatesAutoresizingMaskIntoConstraints = false

        btn.addSubview(iv)
        btn.addSubview(lbl)
        btn.addSubview(chev)

        NSLayoutConstraint.activate([
            iv.leadingAnchor.constraint(equalTo: btn.leadingAnchor, constant: 14),
            iv.centerYAnchor.constraint(equalTo: btn.centerYAnchor),
            iv.widthAnchor.constraint(equalToConstant: 19),
            iv.heightAnchor.constraint(equalToConstant: 19),

            lbl.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 12),
            lbl.centerYAnchor.constraint(equalTo: btn.centerYAnchor),

            chev.trailingAnchor.constraint(equalTo: btn.trailingAnchor, constant: -14),
            chev.centerYAnchor.constraint(equalTo: btn.centerYAnchor)
        ])

        if let b = badge {
            let bLbl = UILabel()
            bLbl.text = "  \(b)  "
            bLbl.font = .boldSystemFont(ofSize: 11)
            bLbl.textColor = isLight ? UIColor(red: 0.15, green: 0.22, blue: 0.32, alpha: 1) : UIColor(red: 0.82, green: 0.88, blue: 0.95, alpha: 1)
            bLbl.backgroundColor = isLight ? UIColor(red: 0.93, green: 0.95, blue: 0.98, alpha: 1) : UIColor(white: 1, alpha: 0.09)
            bLbl.layer.cornerRadius = 9
            bLbl.layer.masksToBounds = true
            bLbl.isUserInteractionEnabled = false
            bLbl.translatesAutoresizingMaskIntoConstraints = false
            btn.addSubview(bLbl)
            NSLayoutConstraint.activate([
                bLbl.trailingAnchor.constraint(equalTo: chev.leadingAnchor, constant: -8),
                bLbl.centerYAnchor.constraint(equalTo: btn.centerYAnchor),
                bLbl.heightAnchor.constraint(equalToConstant: 19)
            ])
        }
        return btn
    }

    private func makeDivider() -> UIView {
        let d = UIView()
        d.backgroundColor = state.lightThemeEnabled ? UIColor(red: 0.89, green: 0.91, blue: 0.94, alpha: 1) : UIColor(white: 1, alpha: 0.08)
        d.translatesAutoresizingMaskIntoConstraints = false
        d.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        return d
    }

    @objc private func itemTapped(_ sender: UIButton) {
        let map: [Int: Action] = [
            1: .toggleVpn,
            2: .toggleAdblock,
            3: .toggleDarkWeb,
            4: .toggleIncognito,
            5: .openHistory,
            6: .openBookmarks,
            7: .toggleBookmarkCurrent,
            8: .logout,
            9: .toggleLightTheme,
            10: .openDownloads,
            11: .openCloudVaultSettings,
            12: .toggleReaderMode,
            13: .toggleDesktopSite,
            14: .findInPage,
            15: .shareCurrentPage
        ]
        guard let act = map[sender.tag] else { return }
        dismiss(animated: true) { [onAction] in
            onAction(act)
        }
    }
}
