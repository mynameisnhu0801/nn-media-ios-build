import Foundation

struct SavedPageItem: Codable, Equatable {
    let title: String
    let url: String
    let ts: Double
}

struct SavedTabItem: Codable, Equatable {
    let title: String
    let url: String
}

struct DownloadItem: Codable, Equatable {
    let id: String
    let title: String
    let url: String
    let fileName: String
    let mediaType: String // "video", "image", "file"
    let sizeBytes: Int64
    var savedToPhotos: Bool
    let ts: Double
}

struct SavedTabsSnapshot: Codable, Equatable {
    let tabs: [SavedTabItem]
    let activeIndex: Int
}

/// Strict Per-Email Isolated Local Storage for iOS N&N Web.
/// Uses atomic disk files + UserDefaults sync so open tabs NEVER get lost on force-kill!
final class BrowserStore {
    private let defaults = UserDefaults.standard
    private let activeEmailKey = "nn_web_ios_active_email_v1"

    var activeEmail: String {
        get { (defaults.string(forKey: activeEmailKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        set {
            let norm = newValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            defaults.set(norm, forKey: activeEmailKey)
            defaults.synchronize()
        }
    }

    private var effectiveScope: String {
        let e = activeEmail
        return e.isEmpty ? "default" : e
    }

    private func scopedKey(_ base: String) -> String {
        return "nn_web_ios_acct:\(effectiveScope):\(base)"
    }

    private func tabsFileURL(scope: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = scope.replacingOccurrences(of: "[^a-z0-9._-]", with: "_", options: .regularExpression)
        return dir.appendingPathComponent("nn_open_tabs_\(safe).json")
    }

    var adblockEnabled: Bool {
        get {
            let k = scopedKey("adblock")
            guard defaults.object(forKey: k) != nil else { return true }
            return defaults.bool(forKey: k)
        }
        set { defaults.set(newValue, forKey: scopedKey("adblock")) }
    }

    var darkWebEnabled: Bool {
        get { defaults.bool(forKey: scopedKey("dark_web")) }
        set { defaults.set(newValue, forKey: scopedKey("dark_web")) }
    }

    var lightThemeEnabled: Bool {
        get { defaults.bool(forKey: scopedKey("light_theme")) }
        set {
            defaults.set(newValue, forKey: scopedKey("light_theme"))
            defaults.synchronize()
        }
    }

    var warpEnabled: Bool {
        get {
            let k = scopedKey("warp_v2")
            guard defaults.object(forKey: k) != nil else { return false }
            return defaults.bool(forKey: k)
        }
        set { defaults.set(newValue, forKey: scopedKey("warp_v2")) }
    }

    func getHistory() -> [SavedPageItem] {
        guard let data = defaults.data(forKey: scopedKey("history")),
              let items = try? JSONDecoder().decode([SavedPageItem].self, from: data) else { return [] }
        return items
    }

    func addHistory(title: String, url: String) {
        guard !url.isEmpty else { return }
        var list = getHistory().filter { $0.url != url }
        list.insert(SavedPageItem(title: title.isEmpty ? url : title, url: url, ts: Date().timeIntervalSince1970), at: 0)
        if list.count > 120 { list = Array(list.prefix(120)) }
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: scopedKey("history"))
        }
    }

    func clearHistory() {
        defaults.removeObject(forKey: scopedKey("history"))
    }

    func getBookmarks() -> [SavedPageItem] {
        guard let data = defaults.data(forKey: scopedKey("bookmarks")),
              let items = try? JSONDecoder().decode([SavedPageItem].self, from: data) else { return [] }
        return items
    }

    @discardableResult
    func toggleBookmark(title: String, url: String) -> Bool {
        guard !url.isEmpty else { return false }
        var list = getBookmarks()
        if let idx = list.firstIndex(where: { $0.url == url }) {
            list.remove(at: idx)
            if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: scopedKey("bookmarks")) }
            return false
        }
        list.insert(SavedPageItem(title: title.isEmpty ? url : title, url: url, ts: Date().timeIntervalSince1970), at: 0)
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: scopedKey("bookmarks")) }
        return true
    }

    func saveOpenTabs(_ tabs: [SavedTabItem], activeIndex: Int) {
        let snap = SavedTabsSnapshot(tabs: tabs, activeIndex: max(0, min(activeIndex, max(0, tabs.count - 1))))
        guard let data = try? JSONEncoder().encode(snap) else { return }
        let scope = effectiveScope
        if let fileUrl = tabsFileURL(scope: scope) {
            try? data.write(to: fileUrl, options: .atomic)
        }
        defaults.set(data, forKey: scopedKey("open_tabs_v1"))
        defaults.synchronize()
    }

    func loadOpenTabs() -> SavedTabsSnapshot? {
        let scopesToTry = effectiveScope == "default" ? ["default"] : [effectiveScope, "default"]
        for scope in scopesToTry {
            if let fileUrl = tabsFileURL(scope: scope),
               let data = try? Data(contentsOf: fileUrl),
               let snap = try? JSONDecoder().decode(SavedTabsSnapshot.self, from: data),
               !snap.tabs.isEmpty {
                return snap
            }
            let key = "nn_web_ios_acct:\(scope):open_tabs_v1"
            if let data = defaults.data(forKey: key),
               let snap = try? JSONDecoder().decode(SavedTabsSnapshot.self, from: data),
               !snap.tabs.isEmpty {
                return snap
            }
        }
        return nil
    }

    // MARK: - Download Manager Storage (Per-Email Isolated)
    static func downloadsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("NNDownloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func getDownloads() -> [DownloadItem] {
        guard let data = defaults.data(forKey: scopedKey("downloads_v1")),
              let items = try? JSONDecoder().decode([DownloadItem].self, from: data) else { return [] }
        return items
    }

    func addDownload(_ item: DownloadItem) {
        var list = getDownloads().filter { $0.id != item.id }
        list.insert(item, at: 0)
        if list.count > 100 { list = Array(list.prefix(100)) }
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: scopedKey("downloads_v1"))
            defaults.synchronize()
        }
    }

    func markDownloadSavedToPhotos(id: String) {
        var list = getDownloads()
        if let idx = list.firstIndex(where: { $0.id == id }) {
            list[idx].savedToPhotos = true
            if let data = try? JSONEncoder().encode(list) {
                defaults.set(data, forKey: scopedKey("downloads_v1"))
                defaults.synchronize()
            }
        }
    }

    func removeDownload(id: String) {
        var list = getDownloads()
        if let idx = list.firstIndex(where: { $0.id == id }) {
            let item = list.remove(at: idx)
            let fileUrl = Self.downloadsDirectory().appendingPathComponent(item.fileName)
            try? FileManager.default.removeItem(at: fileUrl)
            if let data = try? JSONEncoder().encode(list) {
                defaults.set(data, forKey: scopedKey("downloads_v1"))
                defaults.synchronize()
            }
        }
    }

    func clearDownloads() {
        let list = getDownloads()
        for item in list {
            let fileUrl = Self.downloadsDirectory().appendingPathComponent(item.fileName)
            try? FileManager.default.removeItem(at: fileUrl)
        }
        defaults.removeObject(forKey: scopedKey("downloads_v1"))
        defaults.synchronize()
    }
}
