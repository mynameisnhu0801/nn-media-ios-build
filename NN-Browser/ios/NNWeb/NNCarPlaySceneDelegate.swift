import CarPlay
import MediaPlayer
import UIKit

/// Native Apple CarPlay Audio Experience for N&N Media (v6.2.7).
/// - 4 Distraction-Free Tabs: Dành cho bạn (AI Music), BXH & Mix, Thể loại, Offline (0-network tunnel proof!)
/// - Full CPNowPlayingTemplate with Up Next queue, Shuffle, Repeat, and 1-tap DAC Preset cycler
/// - Powered 100% by NNNativeAudioEngine.shared (48kHz Hardware CoreAudio DAC, zero video bandwidth!)
final class NNCarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPNowPlayingTemplateObserver {
    private struct CarTrack {
        let id: String
        let title: String
        let artist: String
        let thumbnail: String
        let duration: String
        let isOffline: Bool
    }

    private struct CarGenre {
        let title: String
        let subtitle: String
        let query: String
        let sfSymbol: String
    }

    private var interfaceController: CPInterfaceController?
    private var tabBarTemplate: CPTabBarTemplate?

    private var forYouTemplate: CPListTemplate?
    private var chartsTemplate: CPListTemplate?
    private var genresTemplate: CPListTemplate?
    private var offlineTemplate: CPListTemplate?
    private var upNextTemplate: CPListTemplate?

    private var queue: [CarTrack] = []
    private var currentIndex: Int = -1
    private var isShuffleOn: Bool = false
    private var repeatMode: String = "off" // "off" | "all" | "one"
    private var activeDacIndex: Int = 0
    private var mediaToken: String = ""
    private var serverOfflineMode: Bool = false

    private let imageCache = NSCache<NSString, UIImage>()
    private let apiSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 20
        return URLSession(configuration: cfg)
    }()

    // Safe preset payloads mirroring N&N Media's proven DAC presets (NEVER mutates NNNativeDacProcessor DSP logic!)
    private let carDacPresets: [(id: String, label: String, bands: [Double], boost: Double, drc: Bool, width: Double)] = [
        ("flat", "Nguyên bản", [0, 0, 0, 0, 0], 100, false, 1.0),
        ("hifi", "Hi-Fi", [3.2, 0.8, 0.5, 2.2, 3.6], 108, false, 1.12),
        ("deep_bass", "Deep Bass", [6.2, 2.8, -0.5, 1.2, 2.0], 112, true, 1.08),
        ("vocal", "Vocal", [-1.2, 1.0, 3.6, 2.4, 1.2], 106, false, 1.05),
        ("apple_spatial", "Spatial 3D", [2.6, 0.6, 1.2, 2.6, 3.4], 110, false, 1.32)
    ]

    private let carGenres: [CarGenre] = [
        CarGenre(title: "V-Pop Thịnh Hành", subtitle: "Hit Việt triệu view", query: "vpop nhạc trẻ việt nam hot nhất 2026 official mv", sfSymbol: "sparkles"),
        CarGenre(title: "House / Nhạc Trôi", subtitle: "Deep House lái xe cực cuốn", query: "house in the trôi deep house chill mixset", sfSymbol: "waveform"),
        CarGenre(title: "Bolero Trữ Tình", subtitle: "Giọng ca vàng Hi-Fi", query: "nhạc bolero trữ tình hải ngoại hay nhất chất lượng cao", sfSymbol: "opticaldisc"),
        CarGenre(title: "Lofi & Deep Chill", subtitle: "Nhẹ nhàng đường dài", query: "nhạc lofi việt chill buồn nhẹ nhàng", sfSymbol: "headphones"),
        CarGenre(title: "Remix & Vinahouse", subtitle: "Sôi động, chống buồn ngủ", query: "nhạc trẻ remix vinahouse nonstop 2026", sfSymbol: "bolt.fill"),
        CarGenre(title: "Acoustic & Phòng Trà", subtitle: "Âm mộc không tạp âm", query: "nhạc acoustic việt nam live session phòng trà", sfSymbol: "music.mic"),
        CarGenre(title: "Indie Việt", subtitle: "Giai điệu trẻ tinh tế", query: "indie việt nam chill hay nhất official audio", sfSymbol: "guitars"),
        CarGenre(title: "Ballad Đêm Khuya", subtitle: "Lái xe ban đêm êm ái", query: "nhạc ballad buồn việt nam triệu view official audio", sfSymbol: "moon.stars"),
        CarGenre(title: "US-UK Top Hits", subtitle: "Billboard quốc tế", query: "us uk top hits billboard 2026 official audio", sfSymbol: "globe"),
        CarGenre(title: "Nhạc Hoa Lời Việt", subtitle: "Cổ phong sâu lắng", query: "nhạc hoa lời việt chill hay nhất official audio", sfSymbol: "music.note")
    ]

    // MARK: - CPTemplateApplicationSceneDelegate
    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController
        imageCache.countLimit = 80
        NNNativeAudioEngine.shared.loadPersistedAuthContextIfNeeded()

        NNCarPlayBridge.shared.isCarPlayConnected = true
        NNCarPlayBridge.shared.onRemoteNext = { [weak self] in
            self?.playNextTrack(manual: true) ?? false
        }
        NNCarPlayBridge.shared.onRemotePrev = { [weak self] in
            self?.playPrevTrack() ?? false
        }

        setupCarPlayAudioCallbacks()
        configureNowPlayingTemplate()
        ensureHeadlessRemoteCommandsIfNeeded()

        let forYou = CPListTemplate(title: "Dành cho bạn", sections: [])
        forYou.tabTitle = "Dành cho bạn"
        forYou.tabImage = UIImage(systemName: "sparkles")
        forYou.emptyViewTitleVariants = ["Đang tải N&N Music..."]
        forYou.emptyViewSubtitleVariants = ["Mở ứng dụng N&N trên iPhone để đăng nhập nếu lần đầu dùng CarPlay"]
        self.forYouTemplate = forYou

        let charts = CPListTemplate(title: "BXH & Mix", sections: [])
        charts.tabTitle = "BXH & Mix"
        charts.tabImage = UIImage(systemName: "chart.line.uptrend.xyaxis")
        charts.emptyViewTitleVariants = ["Đang tải bảng xếp hạng..."]
        self.chartsTemplate = charts

        let genres = CPListTemplate(title: "Thể loại", sections: [buildGenreSection()])
        genres.tabTitle = "Thể loại"
        genres.tabImage = UIImage(systemName: "music.note.list")
        self.genresTemplate = genres

        let offline = CPListTemplate(title: "Offline", sections: [])
        offline.tabTitle = "Offline"
        offline.tabImage = UIImage(systemName: "arrow.down.circle")
        offline.emptyViewTitleVariants = ["Chưa có bài hát Offline"]
        offline.emptyViewSubtitleVariants = ["Tải nhạc trên N&N Music iPhone để nghe không cần mạng trên xe"]
        self.offlineTemplate = offline

        let tabBar = CPTabBarTemplate(templates: [forYou, charts, genres, offline])
        self.tabBarTemplate = tabBar
        interfaceController.setRootTemplate(tabBar, animated: true, completion: nil)

        refreshOfflineTab()
        loadMusicHomeFromServer()
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        CPNowPlayingTemplate.shared.remove(self)
        let rcc = MPRemoteCommandCenter.shared()
        for (cmd, tok) in headlessRemoteTokens {
            cmd.removeTarget(tok)
        }
        headlessRemoteTokens.removeAll()
        NNCarPlayBridge.shared.isCarPlayConnected = false
        NNCarPlayBridge.shared.hasActiveCarPlayQueue = false
        NNCarPlayBridge.shared.onRemoteNext = nil
        NNCarPlayBridge.shared.onRemotePrev = nil
        NNNativeAudioEngine.shared.onCarPlayAudioEvent = nil
        self.interfaceController = nil
        self.tabBarTemplate = nil
        self.upNextTemplate = nil
    }

    // MARK: - Now Playing Template & Steering Wheel Controls
    private func configureNowPlayingTemplate() {
        let np = CPNowPlayingTemplate.shared
        np.add(self)
        np.isUpNextButtonEnabled = true
        np.upNextTitle = "Tiếp theo"
        np.isAlbumArtistButtonEnabled = false
        updateNowPlayingButtons()
    }

    private func updateNowPlayingButtons() {
        let np = CPNowPlayingTemplate.shared
        let shuffleBtn = CPNowPlayingShuffleButton { [weak self] btn in
            guard let self = self else { return }
            self.isShuffleOn.toggle()
            btn.isSelected = self.isShuffleOn
        }
        shuffleBtn.isSelected = isShuffleOn

        let repeatBtn = CPNowPlayingRepeatButton { [weak self] btn in
            guard let self = self else { return }
            switch self.repeatMode {
            case "off": self.repeatMode = "all"
            case "all": self.repeatMode = "one"
            default: self.repeatMode = "off"
            }
            NNNativeAudioEngine.shared.setLoopMode(self.repeatMode)
            btn.isSelected = (self.repeatMode != "off")
        }
        repeatBtn.isSelected = (repeatMode != "off")

        let dacIcon = UIImage(systemName: activeDacIndex == 0 ? "slider.horizontal.3" : "hifispeaker.fill")
            ?? UIImage(systemName: "waveform")
            ?? UIImage()
        let dacBtn = CPNowPlayingImageButton(image: dacIcon) { [weak self] _ in
            guard let self = self else { return }
            self.activeDacIndex = (self.activeDacIndex + 1) % self.carDacPresets.count
            let p = self.carDacPresets[self.activeDacIndex]
            NNNativeAudioEngine.shared.setDac([
                "preset": p.id,
                "enabled": p.id != "flat",
                "bands": p.bands,
                "boost": p.boost,
                "drc": p.drc,
                "stereoWidth": p.width
            ])
            self.updateNowPlayingButtons()
        }
        dacBtn.isSelected = (activeDacIndex != 0)
        np.updateNowPlayingButtons([shuffleBtn, repeatBtn, dacBtn])
    }

    func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        let upNext = buildUpNextTemplate()
        self.upNextTemplate = upNext
        interfaceController?.pushTemplate(upNext, animated: true, completion: nil)
    }

    private func buildUpNextTemplate() -> CPListTemplate {
        let upcoming: [CarTrack]
        if currentIndex >= 0 && currentIndex + 1 < queue.count {
            upcoming = Array(queue[(currentIndex + 1)...])
        } else {
            upcoming = queue
        }
        let items: [CPListItem] = upcoming.prefix(24).map { track in
            let item = CPListItem(text: track.title, detailText: track.artist)
            item.isPlaying = (track.id == NNNativeAudioEngine.shared.currentTrackId)
            loadThumb(track.thumbnail, into: item)
            item.handler = { [weak self] _, completion in
                guard let self = self else { completion(); return }
                if let idx = self.queue.firstIndex(where: { $0.id == track.id }) {
                    self.playTrack(at: idx, pushNowPlaying: false)
                }
                self.interfaceController?.popTemplate(animated: true, completion: nil)
                completion()
            }
            return item
        }
        let tpl = CPListTemplate(title: "Tiếp theo", sections: [CPListSection(items: items, header: "Hàng đợi phát trên xe", sectionIndexTitle: nil)])
        tpl.emptyViewTitleVariants = ["Hàng đợi đang trống"]
        return tpl
    }

    // MARK: - Playback Engine Wiring (100% Native CoreAudio Hardware DAC)
    private func setupCarPlayAudioCallbacks() {
        NNNativeAudioEngine.shared.onCarPlayAudioEvent = { [weak self] evt in
            guard let self = self, let type = evt["type"] as? String else { return }
            if type == "ended" && NNCarPlayBridge.shared.hasActiveCarPlayQueue {
                _ = self.playNextTrack(manual: false)
            }
        }
    }

    private var headlessRemoteTokens: [(MPRemoteCommand, Any)] = []

    private func ensureHeadlessRemoteCommandsIfNeeded() {
        guard headlessRemoteTokens.isEmpty else { return }
        // When user plugs into CarPlay while iPhone stays locked (BrowserViewController not loaded yet),
        // register clean MPRemoteCommandCenter targets so steering wheel buttons always respond!
        let rcc = MPRemoteCommandCenter.shared()
        if !rcc.playCommand.isEnabled {
            rcc.playCommand.isEnabled = true
            let tok = rcc.playCommand.addTarget { _ in
                if NNNativeAudioEngine.shared.isActive {
                    NNNativeAudioEngine.shared.resume()
                    return .success
                }
                return .commandFailed
            }
            headlessRemoteTokens.append((rcc.playCommand, tok))
        }
        if !rcc.pauseCommand.isEnabled {
            rcc.pauseCommand.isEnabled = true
            let tok = rcc.pauseCommand.addTarget { _ in
                if NNNativeAudioEngine.shared.isActive {
                    NNNativeAudioEngine.shared.pause()
                    return .success
                }
                return .commandFailed
            }
            headlessRemoteTokens.append((rcc.pauseCommand, tok))
        }
        if !rcc.nextTrackCommand.isEnabled {
            rcc.nextTrackCommand.isEnabled = true
            let tok = rcc.nextTrackCommand.addTarget { [weak self] _ in
                return (self?.playNextTrack(manual: true) == true) ? .success : .commandFailed
            }
            headlessRemoteTokens.append((rcc.nextTrackCommand, tok))
        }
        if !rcc.previousTrackCommand.isEnabled {
            rcc.previousTrackCommand.isEnabled = true
            let tok = rcc.previousTrackCommand.addTarget { [weak self] _ in
                return (self?.playPrevTrack() == true) ? .success : .commandFailed
            }
            headlessRemoteTokens.append((rcc.previousTrackCommand, tok))
        }
    }

    private func startQueue(_ tracks: [CarTrack], startIndex: Int) {
        guard !tracks.isEmpty, startIndex >= 0, startIndex < tracks.count else { return }
        self.queue = tracks
        NNCarPlayBridge.shared.hasActiveCarPlayQueue = true
        playTrack(at: startIndex, pushNowPlaying: true)
    }

    private func playTrack(at index: Int, pushNowPlaying: Bool) {
        guard index >= 0, index < queue.count else { return }
        currentIndex = index
        let tr = queue[index]
        let p = carDacPresets[activeDacIndex]
        let dacPayload: [String: Any] = [
            "preset": p.id,
            "enabled": p.id != "flat",
            "bands": p.bands,
            "boost": p.boost,
            "drc": p.drc,
            "stereoWidth": p.width
        ]

        if pushNowPlaying {
            let np = CPNowPlayingTemplate.shared
            if interfaceController?.topTemplate !== np {
                interfaceController?.pushTemplate(np, animated: true, completion: nil)
            }
        }

        if tr.isOffline {
            NNNativeAudioEngine.shared.playTrack([
                "videoId": tr.id,
                "url": "",
                "fallbackUrl": "",
                "title": tr.title,
                "artist": tr.artist,
                "artwork": tr.thumbnail,
                "position": 0.0,
                "duration": 0.0,
                "rate": 1.0,
                "dac": dacPayload
            ])
            return
        }

        // Zero-Server Direct-to-Edge CarPlay Playback (v6.8.3):
        // When home server is offline, resolve Direct M4A / Audio HLS straight from Google Edge CDN
        // with full 48kHz Hardware CoreAudio DAC intact (0% server dependency while driving!).
        if serverOfflineMode {
            let reqIdx = index
            NNDirectYouTubeResolver.shared.resolve(videoId: tr.id, audioOnly: true) { [weak self] res in
                DispatchQueue.main.async {
                    guard let self = self, self.currentIndex == reqIdx else { return }
                    let directM4a = (res?["directAudioUrl"] as? String) ?? ""
                    let directHls = (res?["directAudioHlsUrl"] as? String) ?? ""
                    let directMaster = (res?["directHlsUrl"] as? String) ?? ""
                    let primary = (p.id != "flat" && !directM4a.isEmpty)
                        ? directM4a
                        : (!directHls.isEmpty ? directHls : (!directM4a.isEmpty ? directM4a : directMaster))
                    let fallback = !directHls.isEmpty ? directHls : (!directM4a.isEmpty ? directM4a : directMaster)
                    let durSec = Double((res?["durationSeconds"] as? Int) ?? 0)
                    NNNativeAudioEngine.shared.playTrack([
                        "videoId": tr.id,
                        "url": primary,
                        "fallbackUrl": fallback,
                        "title": tr.title,
                        "artist": tr.artist,
                        "artwork": tr.thumbnail,
                        "position": 0.0,
                        "duration": durSec,
                        "rate": 1.0,
                        "forceDirectEdge": true,
                        "dac": dacPayload
                    ])
                }
            }
            if index + 1 < queue.count, !queue[index + 1].isOffline {
                NNDirectYouTubeResolver.shared.resolve(videoId: queue[index + 1].id, audioOnly: true) { _ in }
            }
            return
        }

        let passTok = NNNativeAudioEngine.shared.persistedPassToken
        var qParts = ["quality=192"]
        if !mediaToken.isEmpty {
            qParts.append("mt=\(mediaToken.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? mediaToken)")
        } else if !passTok.isEmpty {
            qParts.append("pass=\(passTok.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? passTok)")
        }
        let qStr = qParts.joined(separator: "&")
        let primaryUrl = "https://sys.id.vn/api/music/download/\(tr.id)?\(qStr)"
        let fallbackUrl = "https://sys.id.vn/api/hls-master/\(tr.id)?audio_only=1&\(qStr)"

        NNNativeAudioEngine.shared.playTrack([
            "videoId": tr.id,
            "url": primaryUrl,
            "fallbackUrl": fallbackUrl,
            "title": tr.title,
            "artist": tr.artist,
            "artwork": tr.thumbnail,
            "position": 0.0,
            "duration": 0.0,
            "rate": 1.0,
            "dac": dacPayload
        ])

        // Pre-warm next track on server so transitions while driving are 0ms instant!
        if index + 1 < queue.count, !queue[index + 1].isOffline {
            prewarmTrackOnServer(videoId: queue[index + 1].id)
        }
    }

    @discardableResult
    private func playNextTrack(manual: Bool) -> Bool {
        guard !queue.isEmpty else { return false }
        if !manual && repeatMode == "one" && currentIndex >= 0 {
            playTrack(at: currentIndex, pushNowPlaying: false)
            return true
        }
        let nextIdx: Int
        if isShuffleOn && queue.count > 1 {
            var candidate = Int.random(in: 0..<queue.count)
            if candidate == currentIndex { candidate = (currentIndex + 1) % queue.count }
            nextIdx = candidate
        } else if currentIndex + 1 < queue.count {
            nextIdx = currentIndex + 1
        } else if repeatMode == "all" || manual {
            nextIdx = 0
        } else {
            return false
        }
        playTrack(at: nextIdx, pushNowPlaying: false)
        return true
    }

    @discardableResult
    private func playPrevTrack() -> Bool {
        guard !queue.isEmpty else { return false }
        let prevIdx = currentIndex > 0 ? currentIndex - 1 : max(0, queue.count - 1)
        playTrack(at: prevIdx, pushNowPlaying: false)
        return true
    }

    // MARK: - Server API Data Loading (Authenticated via Shared Cookies / Access Pass)
    private func makeAuthedRequest(_ urlStr: String) -> URLRequest? {
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 14)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 NNCarPlay/6.4.0", forHTTPHeaderField: "User-Agent")
        let ck = NNNativeAudioEngine.shared.persistedCookiesHeader
        let pt = NNNativeAudioEngine.shared.persistedPassToken
        if !ck.isEmpty { req.setValue(ck, forHTTPHeaderField: "Cookie") }
        if !pt.isEmpty { req.setValue(pt, forHTTPHeaderField: "x-access-pass") }
        return req
    }

    private func prewarmTrackOnServer(videoId: String) {
        guard let req = makeAuthedRequest("https://sys.id.vn/api/music/prewarm/\(videoId)?quality=192") else { return }
        apiSession.dataTask(with: req) { _, _, _ in }.resume()
    }

    private func parseTracks(from array: [[String: Any]]?) -> [CarTrack] {
        guard let arr = array else { return [] }
        return arr.compactMap { obj in
            guard let id = obj["id"] as? String, id.count == 11 else { return nil }
            let title = (obj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Untitled"
            let artist = (obj["channel"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "N&N Music"
            let thumb = (obj["thumbnail"] as? String) ?? "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"
            let dur = (obj["duration"] as? String) ?? ""
            return CarTrack(id: id, title: title, artist: artist, thumbnail: thumb, duration: dur, isOffline: false)
        }
    }

    // MARK: - Direct-to-Edge Zero-Server CarPlay Music Search (100% Server-Independent!)
    private func extractYtText(_ obj: Any?) -> String {
        if let s = obj as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let d = obj as? [String: Any] {
            if let st = d["simpleText"] as? String { return st.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let runs = d["runs"] as? [[String: Any]] {
                return runs.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }

    private func walkExtractCarTracks(_ node: Any?, seen: inout Set<String>, out: inout [CarTrack], limit: Int) {
        if out.count >= limit { return }
        if let dict = node as? [String: Any] {
            if let vr = dict["videoRenderer"] as? [String: Any],
               let vid = vr["videoId"] as? String, vid.count == 11, !seen.contains(vid) {
                let title = extractYtText(vr["title"])
                if !title.isEmpty {
                    let artist = extractYtText(vr["ownerText"]).isEmpty
                        ? (extractYtText(vr["longBylineText"]).isEmpty ? "N&N Music" : extractYtText(vr["longBylineText"]))
                        : extractYtText(vr["ownerText"])
                    let dur = extractYtText(vr["lengthText"])
                    var thumb = "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
                    if let thumbs = (vr["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]],
                       let u = (thumbs.last?["url"] as? String) ?? (thumbs.first?["url"] as? String), !u.isEmpty {
                        thumb = u.hasPrefix("//") ? "https:\(u)" : u
                    }
                    seen.insert(vid)
                    out.append(CarTrack(id: vid, title: title, artist: artist, thumbnail: thumb, duration: dur, isOffline: false))
                }
            }
            for (_, v) in dict {
                if out.count >= limit { break }
                walkExtractCarTracks(v, seen: &seen, out: &out, limit: limit)
            }
        } else if let arr = node as? [Any] {
            for el in arr {
                if out.count >= limit { break }
                walkExtractCarTracks(el, seen: &seen, out: &out, limit: limit)
            }
        }
    }

    private func directSearchCarTracks(query: String, limit: Int = 20, completion: @escaping ([CarTrack]) -> Void) {
        let payload: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20250101.00.00",
                    "hl": "vi",
                    "gl": "VN"
                ]
            ],
            "query": "\(query) official audio music"
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let bodyStr = String(data: data, encoding: .utf8) else {
            completion([])
            return
        }
        NNDirectYouTubeResolver.shared.directYouTubeApi(kind: "search", payloadJson: bodyStr) { [weak self] ok, _, text in
            guard let self = self, ok,
                  let raw = text.data(using: .utf8),
                  let root = try? JSONSerialization.jsonObject(with: raw) else {
                completion([])
                return
            }
            var seen = Set<String>()
            var out: [CarTrack] = []
            self.walkExtractCarTracks(root, seen: &seen, out: &out, limit: limit)
            completion(out)
        }
    }

    private func loadMusicHomeDirectEdge() {
        serverOfflineMode = true
        let hasAuth = !NNNativeAudioEngine.shared.persistedPassToken.isEmpty || !NNNativeAudioEngine.shared.persistedCookiesHeader.isEmpty
        guard hasAuth else {
            DispatchQueue.main.async {
                self.forYouTemplate?.emptyViewTitleVariants = ["Cần đăng nhập N&N trên iPhone"]
                self.forYouTemplate?.emptyViewSubtitleVariants = ["Mở app N&N trên iPhone để đồng bộ tài khoản, hoặc chọn tab Offline"]
            }
            return
        }
        directSearchCarTracks(query: "nhạc trẻ việt nam hot nhất 2026", limit: 18) { [weak self] picks in
            guard let self = self else { return }
            DispatchQueue.main.async {
                if !picks.isEmpty {
                    self.forYouTemplate?.updateSections([
                        self.makeTrackSection(header: "N&N Edge Độc Lập • Nghe trực tiếp", tracks: picks, includePlayAll: true)
                    ])
                } else {
                    self.forYouTemplate?.emptyViewTitleVariants = ["Mất kết nối mạng"]
                    self.forYouTemplate?.emptyViewSubtitleVariants = ["Hãy chọn tab Offline để nghe nhạc đã tải trên máy"]
                }
            }
        }
        directSearchCarTracks(query: "house in the trôi remix nonstop lái xe 2026", limit: 16) { [weak self] mixes in
            guard let self = self else { return }
            DispatchQueue.main.async {
                if !mixes.isEmpty {
                    self.chartsTemplate?.updateSections([
                        self.makeTrackSection(header: "Mixset & Nonstop Lái Xe • Edge", tracks: mixes, includePlayAll: true)
                    ])
                }
            }
        }
    }

    private func loadMusicHomeFromServer() {
        guard let req = makeAuthedRequest("https://sys.id.vn/api/music/home?mood=all") else { return }
        apiSession.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self else { return }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 || code == 403 {
                DispatchQueue.main.async {
                    self.forYouTemplate?.emptyViewTitleVariants = ["Cần đăng nhập N&N trên iPhone"]
                    self.forYouTemplate?.emptyViewSubtitleVariants = ["Mở app N&N trên iPhone để đồng bộ tài khoản, hoặc chọn tab Offline"]
                }
                return
            }
            guard (200...299).contains(code),
                  let data = data,
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                // Home server offline / 502 / 503 -> seamlessly switch CarPlay to 100% Direct-to-Edge!
                self.loadMusicHomeDirectEdge()
                return
            }
            self.serverOfflineMode = false

            if let mt = json["mediaToken"] as? String, !mt.isEmpty {
                self.mediaToken = mt
            }

            var aiForYou: [CarTrack] = []
            if let aiMusic = json["aiMusic"] as? [String: Any],
               let mixes = aiMusic["mixes"] as? [[String: Any]],
               let firstMix = mixes.first {
                aiForYou = self.parseTracks(from: firstMix["items"] as? [[String: Any]])
            }
            let quickPicks = self.parseTracks(from: json["quickPicks"] as? [[String: Any]])
            let charts = self.parseTracks(from: json["charts"] as? [[String: Any]])
            let mixsets = self.parseTracks(from: json["mixsets"] as? [[String: Any]])

            DispatchQueue.main.async {
                var fySections: [CPListSection] = []
                if !aiForYou.isEmpty {
                    fySections.append(self.makeTrackSection(header: "N&N AI • Dành riêng cho bạn", tracks: aiForYou, includePlayAll: true))
                }
                if !quickPicks.isEmpty {
                    fySections.append(self.makeTrackSection(header: "Nghe nhanh", tracks: quickPicks, includePlayAll: true))
                }
                self.forYouTemplate?.updateSections(fySections)

                var chSections: [CPListSection] = []
                if !charts.isEmpty {
                    chSections.append(self.makeTrackSection(header: "Top Hit Việt Nam", tracks: Array(charts.prefix(15)), includePlayAll: true))
                }
                if !mixsets.isEmpty {
                    chSections.append(self.makeTrackSection(header: "Mixset & Nonstop Lái xe", tracks: Array(mixsets.prefix(12)), includePlayAll: false))
                }
                self.chartsTemplate?.updateSections(chSections)
            }
        }.resume()
    }

    private func refreshOfflineTab() {
        let rawList = NNNativeAudioEngine.shared.listOfflineMetadata()
        let tracks: [CarTrack] = rawList.compactMap { rec in
            guard let id = rec["id"] as? String, id.count == 11 else { return nil }
            let title = (rec["title"] as? String) ?? "Untitled"
            let artist = (rec["channel"] as? String) ?? "N&N Music"
            let thumb = (rec["thumbnail"] as? String) ?? "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"
            let dur = (rec["duration"] as? String) ?? ""
            return CarTrack(id: id, title: title, artist: artist, thumbnail: thumb, duration: dur, isOffline: true)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if tracks.isEmpty {
                self.offlineTemplate?.updateSections([])
            } else {
                self.offlineTemplate?.updateSections([
                    self.makeTrackSection(header: "Nhạc đã tải trên máy (\(tracks.count) bài)", tracks: tracks, includePlayAll: true)
                ])
            }
        }
    }

    private func buildGenreSection() -> CPListSection {
        let items: [CPListItem] = carGenres.map { genre in
            let icon = UIImage(systemName: genre.sfSymbol)?.withTintColor(.white, renderingMode: .alwaysOriginal)
            let item = CPListItem(text: genre.title, detailText: genre.subtitle, image: icon)
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, completion in
                self?.openGenreTracks(genre)
                completion()
            }
            return item
        }
        return CPListSection(items: items, header: "Chọn nhanh thể loại lái xe", sectionIndexTitle: nil)
    }

    private func openGenreTracks(_ genre: CarGenre) {
        let detail = CPListTemplate(title: genre.title, sections: [])
        detail.emptyViewTitleVariants = ["Đang tải \(genre.title)..."]
        interfaceController?.pushTemplate(detail, animated: true, completion: nil)

        let loadDirectGenre = { [weak self] in
            guard let self = self else { return }
            self.serverOfflineMode = true
            self.directSearchCarTracks(query: genre.query, limit: 20) { tracks in
                DispatchQueue.main.async {
                    if tracks.isEmpty {
                        detail.emptyViewTitleVariants = ["Không tải được danh sách"]
                    } else {
                        detail.updateSections([self.makeTrackSection(header: "\(genre.subtitle) • Direct Edge", tracks: tracks, includePlayAll: true)])
                    }
                }
            }
        }
        if serverOfflineMode {
            loadDirectGenre()
            return
        }
        let qEnc = genre.query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let req = makeAuthedRequest("https://sys.id.vn/api/music/mix?q=\(qEnc)") else {
            loadDirectGenre()
            return
        }
        apiSession.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self,
                  let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                loadDirectGenre()
                return
            }
            let tracks = self.parseTracks(from: json["items"] as? [[String: Any]])
            DispatchQueue.main.async {
                if tracks.isEmpty {
                    loadDirectGenre()
                } else {
                    detail.updateSections([self.makeTrackSection(header: genre.subtitle, tracks: tracks, includePlayAll: true)])
                }
            }
        }.resume()
    }

    private func makeTrackSection(header: String, tracks: [CarTrack], includePlayAll: Bool) -> CPListSection {
        var items: [CPListItem] = []
        if includePlayAll && tracks.count >= 2 {
            let playIcon = UIImage(systemName: "play.circle.fill")?.withTintColor(.white, renderingMode: .alwaysOriginal)
            let playAll = CPListItem(text: "Nghe tất cả (\(tracks.count) bài)", detailText: "Phát nối tiếp toàn bộ danh sách", image: playIcon)
            playAll.handler = { [weak self] _, completion in
                self?.startQueue(tracks, startIndex: 0)
                completion()
            }
            items.append(playAll)
        }
        for (idx, tr) in tracks.prefix(20).enumerated() {
            let detail = tr.duration.isEmpty ? tr.artist : "\(tr.artist) • \(tr.duration)"
            let item = CPListItem(text: tr.title, detailText: detail)
            item.isPlaying = (tr.id == NNNativeAudioEngine.shared.currentTrackId)
            loadThumb(tr.thumbnail, into: item)
            item.handler = { [weak self] _, completion in
                self?.startQueue(tracks, startIndex: idx)
                completion()
            }
            items.append(item)
        }
        return CPListSection(items: items, header: header, sectionIndexTitle: nil)
    }

    private func loadThumb(_ urlStr: String, into item: CPListItem) {
        let key = urlStr as NSString
        if let cached = imageCache.object(forKey: key) {
            item.setImage(cached)
            return
        }
        guard let url = URL(string: urlStr) else { return }
        apiSession.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let img = UIImage(data: data) else { return }
            self?.imageCache.setObject(img, forKey: key)
            DispatchQueue.main.async {
                item.setImage(img)
            }
        }.resume()
    }
}
