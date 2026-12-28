import UIKit

/// Obsidian Emerald Glass 2-Column Square Grid Tab Manager
/// with live thumbnail snapshots, crisp title bar, and individual close (✕) buttons.
final class TabManagerSheetController: UIViewController {
    typealias TabItem = (title: String, url: String, incognito: Bool, thumbnail: UIImage?)

    private var items: [TabItem]
    private var activeIndex: Int
    private let onSelect: (Int) -> Void
    private let onCloseTab: (Int) -> Void
    private let onNewTab: () -> Void
    private let onCloseAll: () -> Void

    private let headerTitle = UILabel()
    private let gridStack = UIStackView()

    init(
        items: [TabItem],
        activeIndex: Int,
        onSelect: @escaping (Int) -> Void,
        onCloseTab: @escaping (Int) -> Void,
        onNewTab: @escaping () -> Void,
        onCloseAll: @escaping () -> Void
    ) {
        self.items = items
        self.activeIndex = activeIndex
        self.onSelect = onSelect
        self.onCloseTab = onCloseTab
        self.onNewTab = onNewTab
        self.onCloseAll = onCloseAll
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.047, blue: 0.075, alpha: 1)

        // Header
        let header = UIView()
        header.backgroundColor = UIColor(red: 0.055, green: 0.075, blue: 0.125, alpha: 1)
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        headerTitle.font = .boldSystemFont(ofSize: 16)
        headerTitle.textColor = .white
        headerTitle.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headerTitle)

        let doneBtn = UIButton(type: .system)
        doneBtn.setTitle("Xong", for: .normal)
        doneBtn.setTitleColor(UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1), for: .normal)
        doneBtn.titleLabel?.font = .boldSystemFont(ofSize: 15)
        doneBtn.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
        doneBtn.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(doneBtn)

        // Scrollable 2-Column Grid
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        gridStack.axis = .vertical
        gridStack.spacing = 12
        gridStack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(gridStack)

        // Bottom Bar
        let footer = UIStackView()
        footer.axis = .horizontal
        footer.spacing = 10
        footer.distribution = .fillEqually
        footer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(footer)

        let newTabBtn = UIButton(type: .system)
        newTabBtn.setTitle("+ Thẻ mới", for: .normal)
        newTabBtn.setTitleColor(.white, for: .normal)
        newTabBtn.titleLabel?.font = .boldSystemFont(ofSize: 14.5)
        newTabBtn.backgroundColor = UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1)
        newTabBtn.layer.cornerRadius = 12
        newTabBtn.addTarget(self, action: #selector(newTabTapped), for: .touchUpInside)

        let closeAllBtn = UIButton(type: .system)
        closeAllBtn.setTitle("Đóng tất cả", for: .normal)
        closeAllBtn.setTitleColor(UIColor(red: 0.97, green: 0.44, blue: 0.44, alpha: 1), for: .normal)
        closeAllBtn.titleLabel?.font = .boldSystemFont(ofSize: 14.5)
        closeAllBtn.backgroundColor = UIColor(red: 0.93, green: 0.27, blue: 0.27, alpha: 0.14)
        closeAllBtn.layer.cornerRadius = 12
        closeAllBtn.layer.borderWidth = 1
        closeAllBtn.layer.borderColor = UIColor(red: 0.93, green: 0.27, blue: 0.27, alpha: 0.32).cgColor
        closeAllBtn.addTarget(self, action: #selector(closeAllTapped), for: .touchUpInside)

        footer.addArrangedSubview(closeAllBtn)
        footer.addArrangedSubview(newTabBtn)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 54),

            headerTitle.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 18),
            headerTitle.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            doneBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            doneBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            footer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            footer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            footer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            footer.heightAnchor.constraint(equalToConstant: 44),

            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -10),

            gridStack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 4),
            gridStack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -10),
            gridStack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 14),
            gridStack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -14),
            gridStack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -28)
        ])

        renderGrid()
    }

    private func renderGrid() {
        headerTitle.text = "Thẻ đang mở (\(items.count))"
        gridStack.arrangedSubviews.forEach {
            gridStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        for rowStart in stride(from: 0, to: items.count, by: 2) {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = 12
            row.distribution = .fillEqually

            let leftCard = makeSquareTabCard(index: rowStart, item: items[rowStart])
            row.addArrangedSubview(leftCard)

            if rowStart + 1 < items.count {
                let rightCard = makeSquareTabCard(index: rowStart + 1, item: items[rowStart + 1])
                row.addArrangedSubview(rightCard)
            } else {
                let spacer = UIView()
                spacer.isUserInteractionEnabled = false
                row.addArrangedSubview(spacer)
            }

            gridStack.addArrangedSubview(row)
        }
    }

    private func makeSquareTabCard(index: Int, item: TabItem) -> UIView {
        let isActive = (index == activeIndex)
        let card = UIView()
        card.backgroundColor = UIColor(red: 0.067, green: 0.09, blue: 0.145, alpha: 1)
        card.layer.cornerRadius = 16
        card.layer.masksToBounds = true
        card.layer.borderWidth = isActive ? 2.0 : 1.0
        card.layer.borderColor = isActive
            ? UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1).cgColor
            : UIColor(white: 1, alpha: 0.12).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false
        // Neat square-ish proportion (aspect ratio ~1:1.05)
        card.heightAnchor.constraint(equalTo: card.widthAnchor, multiplier: 1.06).isActive = true

        // Top Title Bar inside the card
        let topStrip = UIView()
        topStrip.backgroundColor = isActive
            ? UIColor(red: 0.063, green: 0.25, blue: 0.22, alpha: 1)
            : UIColor(red: 0.086, green: 0.114, blue: 0.18, alpha: 1)
        topStrip.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(topStrip)

        let titleLbl = UILabel()
        let prefix = item.incognito ? "[Ẩn danh] " : (isActive ? "● " : "")
        let cleanTitle = item.title.isEmpty ? "Thẻ mới" : item.title
        titleLbl.text = prefix + cleanTitle
        titleLbl.font = .boldSystemFont(ofSize: 12.5)
        titleLbl.textColor = .white
        titleLbl.lineBreakMode = .byTruncatingTail
        titleLbl.translatesAutoresizingMaskIntoConstraints = false
        topStrip.addSubview(titleLbl)

        let closeBtn = UIButton(type: .system)
        closeBtn.tag = index
        closeBtn.setImage(NNIconKit.image(.closeX, size: 12, strokeWidth: 2.2), for: .normal)
        closeBtn.tintColor = UIColor(red: 0.98, green: 0.5, blue: 0.5, alpha: 1)
        closeBtn.backgroundColor = UIColor(red: 0.93, green: 0.27, blue: 0.27, alpha: 0.18)
        closeBtn.layer.cornerRadius = 12
        closeBtn.addTarget(self, action: #selector(closeOneTabTapped(_:)), for: .touchUpInside)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        topStrip.addSubview(closeBtn)

        // Thumbnail Preview Container
        let thumbBox = UIView()
        thumbBox.backgroundColor = UIColor(red: 0.043, green: 0.055, blue: 0.09, alpha: 1)
        thumbBox.clipsToBounds = true
        thumbBox.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(thumbBox)

        if let thumb = item.thumbnail {
            let iv = UIImageView(image: thumb)
            iv.contentMode = .scaleAspectFill
            iv.clipsToBounds = true
            iv.translatesAutoresizingMaskIntoConstraints = false
            thumbBox.addSubview(iv)
            NSLayoutConstraint.activate([
                iv.topAnchor.constraint(equalTo: thumbBox.topAnchor),
                iv.bottomAnchor.constraint(equalTo: thumbBox.bottomAnchor),
                iv.leadingAnchor.constraint(equalTo: thumbBox.leadingAnchor),
                iv.trailingAnchor.constraint(equalTo: thumbBox.trailingAnchor)
            ])
        } else {
            // Sleek placeholder for Start Page or unrendered tab
            let phStack = UIStackView()
            phStack.axis = .vertical
            phStack.alignment = .center
            phStack.spacing = 4
            phStack.translatesAutoresizingMaskIntoConstraints = false

            let badge = UILabel()
            badge.text = item.url.isEmpty ? "N&N" : String((URL(string: item.url)?.host ?? "W").prefix(1)).uppercased()
            badge.font = .boldSystemFont(ofSize: 22)
            badge.textColor = UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1)

            let hostLbl = UILabel()
            hostLbl.text = URL(string: item.url)?.host ?? "Trang bắt đầu"
            hostLbl.font = .systemFont(ofSize: 11, weight: .medium)
            hostLbl.textColor = UIColor(red: 0.6, green: 0.66, blue: 0.74, alpha: 1)
            hostLbl.lineBreakMode = .byTruncatingTail

            phStack.addArrangedSubview(badge)
            phStack.addArrangedSubview(hostLbl)
            thumbBox.addSubview(phStack)
            NSLayoutConstraint.activate([
                phStack.centerXAnchor.constraint(equalTo: thumbBox.centerXAnchor),
                phStack.centerYAnchor.constraint(equalTo: thumbBox.centerYAnchor),
                phStack.leadingAnchor.constraint(greaterThanOrEqualTo: thumbBox.leadingAnchor, constant: 8),
                phStack.trailingAnchor.constraint(lessThanOrEqualTo: thumbBox.trailingAnchor, constant: -8)
            ])
        }

        // Bottom Domain Pill Overlay for extra clarity
        let hostPill = UILabel()
        hostPill.text = "  \(URL(string: item.url)?.host ?? "Trang bắt đầu")  "
        hostPill.font = .systemFont(ofSize: 10.5, weight: .semibold)
        hostPill.textColor = UIColor(white: 1, alpha: 0.9)
        hostPill.backgroundColor = UIColor(red: 0.03, green: 0.05, blue: 0.09, alpha: 0.78)
        hostPill.layer.cornerRadius = 8
        hostPill.layer.masksToBounds = true
        hostPill.translatesAutoresizingMaskIntoConstraints = false
        thumbBox.addSubview(hostPill)

        // Tap overlay to select tab (below closeBtn)
        let selectBtn = UIButton(type: .system)
        selectBtn.tag = index
        selectBtn.addTarget(self, action: #selector(selectTabTapped(_:)), for: .touchUpInside)
        selectBtn.translatesAutoresizingMaskIntoConstraints = false
        thumbBox.addSubview(selectBtn)

        let titleTap = UIButton(type: .system)
        titleTap.tag = index
        titleTap.addTarget(self, action: #selector(selectTabTapped(_:)), for: .touchUpInside)
        titleTap.translatesAutoresizingMaskIntoConstraints = false
        topStrip.insertSubview(titleTap, belowSubview: closeBtn)

        NSLayoutConstraint.activate([
            topStrip.topAnchor.constraint(equalTo: card.topAnchor),
            topStrip.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            topStrip.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            topStrip.heightAnchor.constraint(equalToConstant: 36),

            closeBtn.trailingAnchor.constraint(equalTo: topStrip.trailingAnchor, constant: -6),
            closeBtn.centerYAnchor.constraint(equalTo: topStrip.centerYAnchor),
            closeBtn.widthAnchor.constraint(equalToConstant: 24),
            closeBtn.heightAnchor.constraint(equalToConstant: 24),

            titleLbl.leadingAnchor.constraint(equalTo: topStrip.leadingAnchor, constant: 10),
            titleLbl.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -6),
            titleLbl.centerYAnchor.constraint(equalTo: topStrip.centerYAnchor),

            titleTap.topAnchor.constraint(equalTo: topStrip.topAnchor),
            titleTap.bottomAnchor.constraint(equalTo: topStrip.bottomAnchor),
            titleTap.leadingAnchor.constraint(equalTo: topStrip.leadingAnchor),
            titleTap.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor),

            thumbBox.topAnchor.constraint(equalTo: topStrip.bottomAnchor),
            thumbBox.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            thumbBox.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            thumbBox.trailingAnchor.constraint(equalTo: card.trailingAnchor),

            hostPill.leadingAnchor.constraint(equalTo: thumbBox.leadingAnchor, constant: 8),
            hostPill.bottomAnchor.constraint(equalTo: thumbBox.bottomAnchor, constant: -8),
            hostPill.trailingAnchor.constraint(lessThanOrEqualTo: thumbBox.trailingAnchor, constant: -8),
            hostPill.heightAnchor.constraint(equalToConstant: 20),

            selectBtn.topAnchor.constraint(equalTo: thumbBox.topAnchor),
            selectBtn.bottomAnchor.constraint(equalTo: thumbBox.bottomAnchor),
            selectBtn.leadingAnchor.constraint(equalTo: thumbBox.leadingAnchor),
            selectBtn.trailingAnchor.constraint(equalTo: thumbBox.trailingAnchor)
        ])

        return card
    }

    @objc private func selectTabTapped(_ sender: UIButton) {
        let idx = sender.tag
        dismiss(animated: true) { [onSelect] in
            onSelect(idx)
        }
    }

    @objc private func closeOneTabTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < items.count else { return }
        onCloseTab(idx)
        items.remove(at: idx)
        if items.isEmpty {
            dismiss(animated: true)
            return
        }
        if activeIndex >= items.count {
            activeIndex = items.count - 1
        }
        renderGrid()
    }

    @objc private func newTabTapped() {
        dismiss(animated: true) { [onNewTab] in
            onNewTab()
        }
    }

    @objc private func closeAllTapped() {
        let count = items.count
        let ac = UIAlertController(
            title: "Đóng tất cả thẻ?",
            message: "Bạn có chắc muốn đóng toàn bộ \(count) thẻ đang mở không?",
            preferredStyle: .alert
        )
        ac.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        ac.addAction(UIAlertAction(title: "Đóng tất cả", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.dismiss(animated: true) { [onCloseAll] in
                onCloseAll()
            }
        })
        present(ac, animated: true)
    }

    @objc private func doneTapped() {
        dismiss(animated: true)
    }
}
