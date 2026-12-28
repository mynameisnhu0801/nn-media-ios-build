import UIKit

/// Obsidian Emerald Glass Sheet for Browsing History & Bookmarks on iOS.
final class SavedPagesSheetController: UIViewController {
    private let sheetTitle: String
    private var items: [SavedPageItem]
    private let allowClear: Bool
    private let onSelectUrl: (String) -> Void
    private let onClearAll: (() -> Void)?

    private let headerTitle = UILabel()
    private let listStack = UIStackView()

    init(
        title: String,
        items: [SavedPageItem],
        allowClear: Bool,
        onSelectUrl: @escaping (String) -> Void,
        onClearAll: (() -> Void)? = nil
    ) {
        self.sheetTitle = title
        self.items = items
        self.allowClear = allowClear
        self.onSelectUrl = onSelectUrl
        self.onClearAll = onClearAll
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.047, blue: 0.075, alpha: 1)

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

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        listStack.axis = .vertical
        listStack.spacing = 8
        listStack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(listStack)

        var bottomAnchorTarget = view.safeAreaLayoutGuide.bottomAnchor
        if allowClear {
            let clearBtn = UIButton(type: .system)
            clearBtn.setTitle("Xóa toàn bộ lịch sử", for: .normal)
            clearBtn.setTitleColor(UIColor(red: 0.97, green: 0.44, blue: 0.44, alpha: 1), for: .normal)
            clearBtn.titleLabel?.font = .boldSystemFont(ofSize: 14.5)
            clearBtn.backgroundColor = UIColor(red: 0.93, green: 0.27, blue: 0.27, alpha: 0.14)
            clearBtn.layer.cornerRadius = 12
            clearBtn.layer.borderWidth = 1
            clearBtn.layer.borderColor = UIColor(red: 0.93, green: 0.27, blue: 0.27, alpha: 0.32).cgColor
            clearBtn.addTarget(self, action: #selector(clearTapped), for: .touchUpInside)
            clearBtn.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(clearBtn)
            NSLayoutConstraint.activate([
                clearBtn.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
                clearBtn.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
                clearBtn.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
                clearBtn.heightAnchor.constraint(equalToConstant: 44)
            ])
            bottomAnchorTarget = clearBtn.topAnchor
        }

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 54),

            headerTitle.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 18),
            headerTitle.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            doneBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            doneBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchorTarget, constant: -10),

            listStack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 4),
            listStack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -10),
            listStack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 14),
            listStack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -14),
            listStack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -28)
        ])

        renderItems()
    }

    private func renderItems() {
        headerTitle.text = "\(sheetTitle) (\(items.count))"
        listStack.arrangedSubviews.forEach {
            listStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        if items.isEmpty {
            let empty = UILabel()
            empty.text = "Chưa có mục nào được lưu."
            empty.font = .systemFont(ofSize: 14)
            empty.textColor = UIColor(red: 0.58, green: 0.64, blue: 0.72, alpha: 1)
            empty.textAlignment = .center
            empty.heightAnchor.constraint(equalToConstant: 120).isActive = true
            listStack.addArrangedSubview(empty)
            return
        }

        let df = DateFormatter()
        df.dateFormat = "HH:mm • dd/MM"

        for (idx, item) in items.enumerated() {
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.backgroundColor = UIColor(red: 0.067, green: 0.09, blue: 0.145, alpha: 1)
            btn.layer.cornerRadius = 12
            btn.layer.borderWidth = 1
            btn.layer.borderColor = UIColor(white: 1, alpha: 0.1).cgColor
            btn.addTarget(self, action: #selector(itemTapped(_:)), for: .touchUpInside)
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.heightAnchor.constraint(equalToConstant: 58).isActive = true

            let titleLbl = UILabel()
            titleLbl.text = item.title.isEmpty ? item.url : item.title
            titleLbl.font = .boldSystemFont(ofSize: 13.5)
            titleLbl.textColor = .white
            titleLbl.lineBreakMode = .byTruncatingTail
            titleLbl.isUserInteractionEnabled = false

            let host = URL(string: item.url)?.host ?? item.url
            let timeStr = item.ts > 0 ? " • \(df.string(from: Date(timeIntervalSince1970: item.ts)))" : ""
            let subLbl = UILabel()
            subLbl.text = "\(host)\(timeStr)"
            subLbl.font = .systemFont(ofSize: 11.5)
            subLbl.textColor = UIColor(red: 0.58, green: 0.64, blue: 0.72, alpha: 1)
            subLbl.lineBreakMode = .byTruncatingTail
            subLbl.isUserInteractionEnabled = false

            let col = UIStackView(arrangedSubviews: [titleLbl, subLbl])
            col.axis = .vertical
            col.spacing = 2
            col.isUserInteractionEnabled = false
            col.translatesAutoresizingMaskIntoConstraints = false
            btn.addSubview(col)

            NSLayoutConstraint.activate([
                col.leadingAnchor.constraint(equalTo: btn.leadingAnchor, constant: 14),
                col.trailingAnchor.constraint(equalTo: btn.trailingAnchor, constant: -14),
                col.centerYAnchor.constraint(equalTo: btn.centerYAnchor)
            ])
            listStack.addArrangedSubview(btn)
        }
    }

    @objc private func itemTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < items.count else { return }
        let url = items[idx].url
        dismiss(animated: true) { [onSelectUrl] in
            onSelectUrl(url)
        }
    }

    @objc private func clearTapped() {
        onClearAll?()
        items.removeAll()
        renderItems()
    }

    @objc private func doneTapped() {
        dismiss(animated: true)
    }
}
