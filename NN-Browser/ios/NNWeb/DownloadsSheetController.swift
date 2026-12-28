import UIKit

/// Flagship Download Manager Bottom Sheet for iOS N&N Web.
/// Lists all downloaded videos, images, and files with direct playback, iOS Photos save status, share, and delete.
final class DownloadsSheetController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private var items: [DownloadItem]
    private let isLight: Bool
    private let onPlayOrOpen: (DownloadItem, URL) -> Void
    private let onSaveToPhotos: (DownloadItem, URL, @escaping (Bool) -> Void) -> Void
    private let onShare: (DownloadItem, URL) -> Void
    private let onDelete: (DownloadItem) -> Void
    private let onClearAll: () -> Void

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()

    init(
        items: [DownloadItem],
        isLight: Bool,
        onPlayOrOpen: @escaping (DownloadItem, URL) -> Void,
        onSaveToPhotos: @escaping (DownloadItem, URL, @escaping (Bool) -> Void) -> Void,
        onShare: @escaping (DownloadItem, URL) -> Void,
        onDelete: @escaping (DownloadItem) -> Void,
        onClearAll: @escaping () -> Void
    ) {
        self.items = items
        self.isLight = isLight
        self.onPlayOrOpen = onPlayOrOpen
        self.onSaveToPhotos = onSaveToPhotos
        self.onShare = onShare
        self.onDelete = onDelete
        self.onClearAll = onClearAll
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = isLight
            ? UIColor(red: 0.965, green: 0.973, blue: 0.985, alpha: 1)
            : UIColor(red: 0.04, green: 0.052, blue: 0.085, alpha: 1)

        if #available(iOS 15.0, *), let sheet = sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 24
        }

        let header = UIView()
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        let titleLbl = UILabel()
        titleLbl.text = "Quản lý tải xuống (\(items.count))"
        titleLbl.font = .boldSystemFont(ofSize: 17)
        titleLbl.textColor = isLight ? UIColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 1) : .white
        titleLbl.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLbl)

        let clearBtn = UIButton(type: .system)
        clearBtn.setTitle("Xoá tất cả", for: .normal)
        clearBtn.setTitleColor(UIColor(red: 0.94, green: 0.35, blue: 0.35, alpha: 1), for: .normal)
        clearBtn.titleLabel?.font = .boldSystemFont(ofSize: 13)
        clearBtn.isHidden = items.isEmpty
        clearBtn.translatesAutoresizingMaskIntoConstraints = false
        clearBtn.addTarget(self, action: #selector(clearAllTapped), for: .touchUpInside)
        header.addSubview(clearBtn)

        let closeBtn = UIButton(type: .system)
        closeBtn.setTitle("Đóng", for: .normal)
        closeBtn.setTitleColor(UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1), for: .normal)
        closeBtn.titleLabel?.font = .boldSystemFont(ofSize: 14)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        closeBtn.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        header.addSubview(closeBtn)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            header.heightAnchor.constraint(equalToConstant: 40),

            titleLbl.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            titleLbl.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            closeBtn.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            closeBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            clearBtn.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -14),
            clearBtn.centerYAnchor.constraint(equalTo: header.centerYAnchor)
        ])

        tableView.backgroundColor = .clear
        tableView.separatorColor = isLight ? UIColor(white: 0, alpha: 0.08) : UIColor(white: 1, alpha: 0.08)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 76
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        emptyLabel.text = "Chưa có tệp tải xuống nào.\nVideo và ảnh tải về sẽ tự động lưu thẳng vào ứng dụng Ảnh (Photos) và hiển thị tại đây."
        emptyLabel.font = .systemFont(ofSize: 13.5)
        emptyLabel.textColor = isLight ? UIColor(red: 0.4, green: 0.46, blue: 0.56, alpha: 1) : UIColor(red: 0.62, green: 0.68, blue: 0.78, alpha: 1)
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = !items.isEmpty
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32)
        ])
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    @objc private func clearAllTapped() {
        items.removeAll()
        onClearAll()
        tableView.reloadData()
        emptyLabel.isHidden = false
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "dlCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "dlCell")
        let item = items[indexPath.row]
        cell.backgroundColor = .clear
        cell.selectionStyle = .none

        let kind: NNIconKind = item.mediaType == "video" ? .videoDoc : (item.mediaType == "image" ? .imageDoc : .fileDoc)
        cell.imageView?.image = NNIconKit.image(kind, size: 20, strokeWidth: 1.9)
        cell.imageView?.tintColor = UIColor(red: 0.204, green: 0.827, blue: 0.6, alpha: 1)
        cell.textLabel?.text = item.title
        cell.textLabel?.font = .boldSystemFont(ofSize: 14)
        cell.textLabel?.textColor = isLight ? UIColor(red: 0.08, green: 0.12, blue: 0.2, alpha: 1) : .white
        cell.textLabel?.lineBreakMode = .byTruncatingTail

        let sizeStr = ByteCountFormatter.string(fromByteCount: item.sizeBytes, countStyle: .file)
        let photoTag = item.savedToPhotos ? "Đã lưu vào Ảnh" : "Tệp cục bộ"
        cell.detailTextLabel?.text = "\(sizeStr)  •  \(photoTag)"
        cell.detailTextLabel?.font = .systemFont(ofSize: 12)
        cell.detailTextLabel?.textColor = item.savedToPhotos
            ? UIColor(red: 0.063, green: 0.725, blue: 0.506, alpha: 1)
            : (isLight ? UIColor(red: 0.42, green: 0.48, blue: 0.58, alpha: 1) : UIColor(red: 0.65, green: 0.72, blue: 0.82, alpha: 1))
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let item = items[indexPath.row]
        let fileUrl = BrowserStore.downloadsDirectory().appendingPathComponent(item.fileName)
        let exists = FileManager.default.fileExists(atPath: fileUrl.path)

        let sheet = UIAlertController(title: item.title, message: exists ? nil : "Tệp cục bộ đã bị xoá", preferredStyle: .actionSheet)
        if exists {
            sheet.addAction(UIAlertAction(title: item.mediaType == "video" ? "Phát video ngay" : "Mở tệp", style: .default) { [weak self] _ in
                self?.dismiss(animated: true) {
                    self?.onPlayOrOpen(item, fileUrl)
                }
            })
            if item.mediaType == "video" || item.mediaType == "image" {
                sheet.addAction(UIAlertAction(title: "Lưu vào ứng dụng Ảnh (Photos)", style: .default) { [weak self] _ in
                    self?.onSaveToPhotos(item, fileUrl) { ok in
                        if ok {
                            DispatchQueue.main.async {
                                if let i = self?.items.firstIndex(where: { $0.id == item.id }) {
                                    self?.items[i].savedToPhotos = true
                                    self?.tableView.reloadData()
                                }
                            }
                        }
                    }
                })
            }
            sheet.addAction(UIAlertAction(title: "Chia sẻ / Lưu vào Tệp", style: .default) { [weak self] _ in
                self?.dismiss(animated: true) {
                    self?.onShare(item, fileUrl)
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "Xoá khỏi danh sách", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.onDelete(item)
            self.items.removeAll { $0.id == item.id }
            self.tableView.reloadData()
            self.emptyLabel.isHidden = !self.items.isEmpty
        })
        sheet.addAction(UIAlertAction(title: "Đóng", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = tableView
            pop.sourceRect = tableView.rectForRow(at: indexPath)
        }
        present(sheet, animated: true)
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            let item = items.remove(at: indexPath.row)
            onDelete(item)
            tableView.deleteRows(at: [indexPath], with: .automatic)
            emptyLabel.isHidden = !items.isEmpty
        }
    }
}
