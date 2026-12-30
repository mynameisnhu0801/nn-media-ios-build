import Foundation

/// Direct-to-Edge Hybrid YouTube Resolver for iOS Native (v5.4.0)
/// - Resolves ad-free direct Google Edge CDN URLs (`*.googlevideo.com`) directly from the iPhone's own IP
///   so video & audio stream at Gigabit VN peering speed (~150-300ms start, 0 MB server bandwidth!).
/// - Syncs Self-Healing Remote Config from `https://sys.id.vn/api/client-config` automatically so if
///   YouTube ever changes InnerTube client versions, all installed iPhones self-heal with zero reinstall.
/// - Automatically reports failed profiles to server and falls back seamlessly to Rust server if blocked.
final class NNDirectYouTubeResolver {
    static let shared = NNDirectYouTubeResolver()

    struct ClientProfile {
        let id: String
        let endpoint: String
        let clientId: String
        let clientName: String
        let clientVersion: String
        let userAgent: String
        let clientContext: [String: Any]
        let healthy: Bool
    }

    private struct CacheEntry {
        let payload: [String: Any]
        let expiresAt: TimeInterval
    }

    private let lock = NSLock()
    private var profiles: [ClientProfile] = NNDirectYouTubeResolver.defaultProfiles()
    private var directEnabled: Bool = true
    private var lastConfigSyncAt: TimeInterval = 0
    private var configSyncing: Bool = false
    private var cache: [String: CacheEntry] = [:]
    private var cacheOrder: [String] = []
    private var inflight: [String: [([String: Any]?) -> Void]] = [:]
    private let configCacheKey = "nn_direct_edge_client_config_v1"

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 4.5
        cfg.timeoutIntervalForResource = 7.0
        cfg.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: cfg)
    }()

    private init() {
        restoreCachedConfig()
        refreshRemoteConfigIfNeeded(force: false)
    }

    private static func defaultProfiles() -> [ClientProfile] {
        let iosUA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
        let vrUA = "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"
        let androidUA = "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip"
        return [
            ClientProfile(
                id: "ios",
                endpoint: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false",
                clientId: "5",
                clientName: "IOS",
                clientVersion: "20.10.4",
                userAgent: iosUA,
                clientContext: [
                    "clientName": "IOS",
                    "clientVersion": "20.10.4",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.3.2.22D82",
                    "hl": "vi",
                    "gl": "VN"
                ],
                healthy: true
            ),
            ClientProfile(
                id: "android_vr",
                endpoint: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false",
                clientId: "28",
                clientName: "ANDROID_VR",
                clientVersion: "1.60.19",
                userAgent: vrUA,
                clientContext: [
                    "clientName": "ANDROID_VR",
                    "clientVersion": "1.60.19",
                    "deviceMake": "Oculus",
                    "deviceModel": "Quest 3",
                    "androidSdkVersion": 32,
                    "osName": "Android",
                    "osVersion": "12L",
                    "hl": "vi",
                    "gl": "VN"
                ],
                healthy: true
            ),
            ClientProfile(
                id: "android",
                endpoint: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false",
                clientId: "3",
                clientName: "ANDROID",
                clientVersion: "20.10.38",
                userAgent: androidUA,
                clientContext: [
                    "clientName": "ANDROID",
                    "clientVersion": "20.10.38",
                    "androidSdkVersion": 34,
                    "osName": "Android",
                    "osVersion": "14",
                    "hl": "vi",
                    "gl": "VN"
                ],
                healthy: true
            )
        ]
    }

    private func restoreCachedConfig() {
        guard let data = UserDefaults.standard.data(forKey: configCacheKey),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        applyRemoteConfigJSON(json)
    }

    private func applyRemoteConfigJSON(_ json: [String: Any]) {
        let enabled = (json["directEnabled"] as? Bool) ?? true
        guard let rawArr = json["profiles"] as? [[String: Any]], !rawArr.isEmpty else {
            lock.lock()
            directEnabled = enabled
            lock.unlock()
            return
        }
        var parsed: [ClientProfile] = []
        for item in rawArr {
            guard let id = item["id"] as? String,
                  let endpoint = item["endpoint"] as? String,
                  let clientId = item["clientId"] as? String,
                  let clientName = item["clientName"] as? String,
                  let clientVersion = item["clientVersion"] as? String,
                  let ua = item["userAgent"] as? String,
                  let ctx = item["clientContext"] as? [String: Any] else { continue }
            let healthy = (item["healthy"] as? Bool) ?? true
            parsed.append(ClientProfile(
                id: id,
                endpoint: endpoint,
                clientId: clientId,
                clientName: clientName,
                clientVersion: clientVersion,
                userAgent: ua,
                clientContext: ctx,
                healthy: healthy
            ))
        }
        if !parsed.isEmpty {
            lock.lock()
            directEnabled = enabled
            profiles = parsed
            lock.unlock()
        }
    }

    func refreshRemoteConfigIfNeeded(force: Bool = false) {
        let now = Date().timeIntervalSince1970
        lock.lock()
        if configSyncing || (!force && (now - lastConfigSyncAt) < 900) {
            lock.unlock()
            return
        }
        configSyncing = true
        lock.unlock()

        fetchRemoteConfigFrom(urls: [
            "https://sys.id.vn/api/client-config?v=680",
            "https://cobiint.github.io/nn-media-edge/client-config.json"
        ], index: 0)
    }

    private func fetchRemoteConfigFrom(urls: [String], index: Int) {
        guard index < urls.count, let url = URL(string: urls[index]) else {
            let doneNow = Date().timeIntervalSince1970
            lock.lock()
            configSyncing = false
            lastConfigSyncAt = doneNow - 870
            lock.unlock()
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 4.0)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        session.dataTask(with: req) { [weak self] data, resp, err in
            guard let self = self else { return }
            if err == nil,
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                UserDefaults.standard.set(data, forKey: self.configCacheKey)
                self.applyRemoteConfigJSON(json)
                let doneNow = Date().timeIntervalSince1970
                self.lock.lock()
                self.configSyncing = false
                self.lastConfigSyncAt = doneNow
                self.lock.unlock()
                return
            }
            self.fetchRemoteConfigFrom(urls: urls, index: index + 1)
        }.resume()
    }

    private func reportProfileFailure(_ profileId: String) {
        guard let url = URL(string: "https://sys.id.vn/api/client-config/report-failure") else { return }
        var req = URLRequest(url: url, timeoutInterval: 4.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["profileId": profileId])
        session.dataTask(with: req) { _, _, _ in }.resume()
    }

    /// Invalidate cached Direct-to-Edge entry (used by Smart ErrorFixer when a link expires mid-stream).
    func invalidateCache(videoId: String) {
        let vid = videoId.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock()
        if vid.isEmpty {
            cache.removeAll()
            cacheOrder.removeAll()
        } else {
            cache.removeValue(forKey: vid)
            cacheOrder.removeAll { $0 == vid }
        }
        lock.unlock()
    }

    private func storeCacheLocked(videoId: String, payload: [String: Any]) {
        cache[videoId] = CacheEntry(payload: payload, expiresAt: Date().timeIntervalSince1970 + 900)
        cacheOrder.removeAll { $0 == videoId }
        cacheOrder.append(videoId)
        while cacheOrder.count > 80 {
            let victim = cacheOrder.removeFirst()
            cache.removeValue(forKey: victim)
        }
    }

    private func finishInflight(flightKey: String, payload: [String: Any]?) {
        lock.lock()
        let waiters = inflight.removeValue(forKey: flightKey) ?? []
        lock.unlock()
        for cb in waiters {
            cb(payload)
        }
    }

    /// Resolve direct Google Edge CDN URLs for a YouTube videoId (0ms if cached, ~150-300ms live, singleflight-coalesced).
    func resolve(videoId: String, audioOnly: Bool = false, completion: @escaping ([String: Any]?) -> Void) {
        let vid = videoId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard vid.count == 11 else {
            completion(nil)
            return
        }
        refreshRemoteConfigIfNeeded(force: false)

        let now = Date().timeIntervalSince1970
        let flightKey = "\(vid):\(audioOnly ? 1 : 0)"
        lock.lock()
        let enabled = directEnabled
        if let hit = cache[vid], hit.expiresAt > now {
            cacheOrder.removeAll { $0 == vid }
            cacheOrder.append(vid)
            if !audioOnly || !((hit.payload["directAudioHlsUrl"] as? String) ?? "").isEmpty {
                lock.unlock()
                completion(hit.payload)
                return
            }
            let hlsMaster = (hit.payload["directHlsUrl"] as? String) ?? ""
            let ua = (hit.payload["userAgent"] as? String) ?? ""
            let basePayload = hit.payload
            if var waiters = inflight[flightKey] {
                waiters.append(completion)
                inflight[flightKey] = waiters
                lock.unlock()
                return
            }
            inflight[flightKey] = [completion]
            lock.unlock()
            if !hlsMaster.isEmpty {
                fetchBestAudioHlsTrackUri(masterUrl: hlsMaster, userAgent: ua) { [weak self] audioHls in
                    guard let self = self else { return }
                    var upgraded = basePayload
                    if !audioHls.isEmpty {
                        upgraded["directAudioHlsUrl"] = audioHls
                        self.lock.lock()
                        self.storeCacheLocked(videoId: vid, payload: upgraded)
                        self.lock.unlock()
                    }
                    self.finishInflight(flightKey: flightKey, payload: upgraded)
                }
                return
            }
            finishInflight(flightKey: flightKey, payload: basePayload)
            return
        }
        guard enabled else {
            lock.unlock()
            completion(nil)
            return
        }
        if var waiters = inflight[flightKey] {
            waiters.append(completion)
            inflight[flightKey] = waiters
            lock.unlock()
            return
        }
        inflight[flightKey] = [completion]
        var ordered = profiles.filter { $0.healthy }
        if ordered.isEmpty { ordered = profiles }
        lock.unlock()

        guard !ordered.isEmpty else {
            finishInflight(flightKey: flightKey, payload: nil)
            return
        }

        // Always prefer native Apple IOS profile first for full HLS (144p-4K) + M4A AAC on iPhone/iPad!
        ordered.sort { a, b in
            if a.id == "ios" && b.id != "ios" { return true }
            if b.id == "ios" && a.id != "ios" { return false }
            return false
        }

        let startedAt = Date().timeIntervalSince1970
        tryNextProfile(videoId: vid, profiles: ordered, index: 0, audioOnly: audioOnly, startedAt: startedAt) { [weak self] res in
            self?.finishInflight(flightKey: flightKey, payload: res)
        }
    }

    /// Convenience helper for NNNativeAudioEngine DAC cache downloads (returns direct M4A AAC URL + User-Agent).
    func resolveDirectAudio(videoId: String, completion: @escaping (String?, String?) -> Void) {
        resolve(videoId: videoId, audioOnly: true) { result in
            if let url = result?["directAudioUrl"] as? String, !url.isEmpty {
                let ua = (result?["userAgent"] as? String) ?? ""
                completion(url, ua)
            } else {
                completion(nil, nil)
            }
        }
    }

    private func tryNextProfile(
        videoId: String,
        profiles: [ClientProfile],
        index: Int,
        audioOnly: Bool,
        startedAt: TimeInterval,
        completion: @escaping ([String: Any]?) -> Void
    ) {
        guard index < profiles.count else {
            completion(nil)
            return
        }
        let prof = profiles[index]
        guard let url = URL(string: prof.endpoint) else {
            tryNextProfile(videoId: videoId, profiles: profiles, index: index + 1, audioOnly: audioOnly, startedAt: startedAt, completion: completion)
            return
        }

        let bodyObj: [String: Any] = [
            "videoId": videoId,
            "context": [
                "client": prof.clientContext,
                "thirdParty": ["embedUrl": "https://www.youtube.com/"]
            ],
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        var req = URLRequest(url: url, timeoutInterval: 4.5)
        req.httpMethod = "POST"
        req.setValue(prof.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(prof.clientId, forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(prof.clientVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)

        session.dataTask(with: req) { [weak self] data, resp, err in
            guard let self = self else { return }
            var shouldReportFailure = false
            if err == nil, let http = resp as? HTTPURLResponse {
                if (200...299).contains(http.statusCode),
                   let data = data,
                   let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if var parsed = self.parsePlayerResponse(root, videoId: videoId, profile: prof, audioOnly: audioOnly, startedAt: startedAt) {
                        let hlsMaster = (parsed["directHlsUrl"] as? String) ?? ""
                        let finishSaveAndReply: ([String: Any]) -> Void = { finalPayload in
                            self.lock.lock()
                            self.storeCacheLocked(videoId: videoId, payload: finalPayload)
                            self.lock.unlock()
                            completion(finalPayload)
                        }
                        if audioOnly && !hlsMaster.isEmpty {
                            self.fetchBestAudioHlsTrackUri(masterUrl: hlsMaster, userAgent: prof.userAgent) { audioHls in
                                if !audioHls.isEmpty {
                                    parsed["directAudioHlsUrl"] = audioHls
                                }
                                finishSaveAndReply(parsed)
                            }
                            return
                        }
                        finishSaveAndReply(parsed)
                        return
                    }
                    let ps = root["playabilityStatus"] as? [String: Any]
                    let reason = ((ps?["reason"] as? String) ?? "").lowercased()
                    if reason.contains("not a bot") || reason.contains("client") || reason.contains("update") {
                        shouldReportFailure = true
                    }
                } else if http.statusCode == 400 || http.statusCode == 403 {
                    shouldReportFailure = true
                }
            }

            if shouldReportFailure {
                self.reportProfileFailure(prof.id)
            }
            self.tryNextProfile(videoId: videoId, profiles: profiles, index: index + 1, audioOnly: audioOnly, startedAt: startedAt, completion: completion)
        }.resume()
    }

    /// Extracts pure Audio-Only HLS sub-playlist (`#EXT-X-MEDIA:TYPE=AUDIO`) from YouTube's master HLS manifest
    /// so iOS Music & Nhạc nền NEVER download video segments (0 video bytes, 0 server bandwidth!).
    private func fetchBestAudioHlsTrackUri(masterUrl: String, userAgent: String, completion: @escaping (String) -> Void) {
        guard let url = URL(string: masterUrl), url.scheme?.lowercased() == "https" else {
            completion("")
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 3.5)
        if !userAgent.isEmpty {
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        session.dataTask(with: req) { data, resp, err in
            guard err == nil,
                  let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let text = String(data: data, encoding: .utf8),
                  text.contains("#EXTM3U") else {
                completion("")
                return
            }
            if text.contains("#EXTINF:") {
                completion(masterUrl)
                return
            }
            var bestUri = ""
            var bestScore = Int.min
            for rawLine in text.components(separatedBy: .newlines) {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard line.hasPrefix("#EXT-X-MEDIA:"), line.contains("TYPE=AUDIO") else { continue }
                guard let uriRange = line.range(of: "URI=\""),
                      let endQuote = line[uriRange.upperBound...].firstIndex(of: "\"") else { continue }
                let rel = String(line[uriRange.upperBound..<endQuote])
                guard let resolved = URL(string: rel, relativeTo: url)?.absoluteURL,
                      let h = resolved.host?.lowercased(),
                      (h == "googlevideo.com" || h.hasSuffix(".googlevideo.com")) else { continue }
                let uriStr = resolved.absoluteString
                let upper = line.uppercased()
                var score = 0
                if upper.contains("DEFAULT=YES") { score += 500 }
                if upper.contains("AUTOSELECT=YES") { score += 80 }
                if upper.contains("ORIGINAL") { score += 200 }
                if upper.contains("DESCRIPTIVE") || upper.contains("DUBBED") { score -= 400 }
                if uriStr.contains("/itag/234/") || uriStr.contains("/itag/140/") || upper.contains("GROUP-ID=\"234") { score += 150 }
                else if uriStr.contains("/itag/233/") || uriStr.contains("/itag/139/") { score += 40 }
                if score >= bestScore {
                    bestScore = score
                    bestUri = uriStr
                }
            }
            completion(bestUri)
        }.resume()
    }

    private func parsePlayerResponse(
        _ root: [String: Any],
        videoId: String,
        profile: ClientProfile,
        audioOnly: Bool,
        startedAt: TimeInterval
    ) -> [String: Any]? {
        let playability = root["playabilityStatus"] as? [String: Any]
        let status = (playability?["status"] as? String) ?? ""
        guard status == "OK" else { return nil }

        guard let sd = root["streamingData"] as? [String: Any] else { return nil }
        let hlsUrl = (sd["hlsManifestUrl"] as? String) ?? ""
        let adaptive = (sd["adaptiveFormats"] as? [[String: Any]]) ?? []
        let formats = (sd["formats"] as? [[String: Any]]) ?? []

        // Pick best Apple-native AAC M4A audio-only stream (itag 140/141/audio/mp4 — NEVER Opus/WebM on iOS!)
        var bestAudioUrl = ""
        var bestAudioAbr = 0
        for f in adaptive {
            guard let u = f["url"] as? String, u.hasPrefix("https://") else { continue }
            let mime = ((f["mimeType"] as? String) ?? "").lowercased()
            guard mime.contains("audio/mp4") || mime.contains("mp4a") else { continue }
            let br = (f["averageBitrate"] as? Int) ?? (f["bitrate"] as? Int) ?? 0
            let abr = br > 1000 ? br / 1000 : br
            if abr >= bestAudioAbr {
                bestAudioAbr = abr
                bestAudioUrl = u
            }
        }

        // Pick best progressive MP4 (fallback if no HLS)
        var bestProgUrl = ""
        var bestProgHeight = 0
        for f in formats {
            guard let u = f["url"] as? String, u.hasPrefix("https://") else { continue }
            let mime = ((f["mimeType"] as? String) ?? "").lowercased()
            guard mime.contains("video/mp4") else { continue }
            let h = (f["height"] as? Int) ?? 0
            if h >= bestProgHeight {
                bestProgHeight = h
                bestProgUrl = u
            }
        }

        if audioOnly && bestAudioUrl.isEmpty && hlsUrl.isEmpty {
            return nil
        }
        if !audioOnly && hlsUrl.isEmpty && bestProgUrl.isEmpty && bestAudioUrl.isEmpty {
            return nil
        }

        let vd = root["videoDetails"] as? [String: Any]
        let title = (vd?["title"] as? String) ?? ""
        let channel = (vd?["author"] as? String) ?? ""
        let channelId = (vd?["channelId"] as? String) ?? ""
        let durSec = Int((vd?["lengthSeconds"] as? String) ?? "0") ?? 0
        let viewCount = Int64((vd?["viewCount"] as? String) ?? "0") ?? 0
        let description = (vd?["shortDescription"] as? String) ?? ""
        let isLive = (vd?["isLiveContent"] as? Bool) ?? false
        let mf = (root["microformat"] as? [String: Any])?["playerMicroformatRenderer"] as? [String: Any]
        let uploadDate = (mf?["publishDate"] as? String) ?? (mf?["uploadDate"] as? String) ?? ""
        let category = (mf?["category"] as? String) ?? ""
        let isAiGenerated = ((mf?["isAlteredOrSynthetic"] as? Bool) == true) || ((mf?["containsSyntheticMedia"] as? Bool) == true)
        var captionTracks: [[String: Any]] = []
        if let caps = ((root["captions"] as? [String: Any])?["playerCaptionsTracklistRenderer"] as? [String: Any])?["captionTracks"] as? [[String: Any]] {
            for c in caps.prefix(12) {
                if let baseUrl = c["baseUrl"] as? String, !baseUrl.isEmpty {
                    let lang = (c["languageCode"] as? String) ?? ""
                    let nameObj = c["name"] as? [String: Any]
                    let simpleName = (nameObj?["simpleText"] as? String) ?? (((nameObj?["runs"] as? [[String: Any]])?.first?["text"] as? String) ?? lang)
                    captionTracks.append(["lang": lang, "name": simpleName, "baseUrl": baseUrl])
                }
            }
        }
        var heightsSet = Set<Int>()
        for f in adaptive {
            if let h = f["height"] as? Int, h >= 144 { heightsSet.insert(h) }
        }
        for f in formats {
            if let h = f["height"] as? Int, h >= 144 { heightsSet.insert(h) }
        }
        let availableHeights = Array(heightsSet).sorted(by: >)
        let resolveMs = Int((Date().timeIntervalSince1970 - startedAt) * 1000.0)

        return [
            "ok": true,
            "directEdge": true,
            "hasRichMeta": true,
            "videoId": videoId,
            "profileId": profile.id,
            "userAgent": profile.userAgent,
            "directHlsUrl": hlsUrl,
            "directAudioUrl": bestAudioUrl,
            "directAudioAbr": bestAudioAbr,
            "directProgressiveUrl": bestProgUrl,
            "title": title,
            "channel": channel,
            "channelId": channelId,
            "durationSeconds": durSec,
            "viewCount": viewCount,
            "description": description,
            "uploadDate": uploadDate,
            "category": category,
            "isAiGenerated": isAiGenerated,
            "captionTracks": captionTracks,
            "availableHeights": availableHeights,
            "isLive": isLive,
            "resolveMs": resolveMs
        ]
    }

    /// Direct-to-Edge Client Browse/Search/Related/Suggest Relay (Tier-2 Capacity Scaling).
    /// Strictly allowlisted to YouTube InnerTube public browse/search/next + Google YT autocomplete.
    func directYouTubeApi(kind: String, payloadJson: String, completion: @escaping (Bool, Int, String) -> Void) {
        guard payloadJson.utf8.count <= 65536 else {
            completion(false, 413, "")
            return
        }
        let k = kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let urlStr: String
        let isGet: Bool
        switch k {
        case "search":
            urlStr = "https://www.youtube.com/youtubei/v1/search?prettyPrint=false"
            isGet = false
        case "next":
            urlStr = "https://www.youtube.com/youtubei/v1/next?prettyPrint=false"
            isGet = false
        case "browse":
            urlStr = "https://www.youtube.com/youtubei/v1/browse?prettyPrint=false"
            isGet = false
        case "suggest":
            let q = String(payloadJson.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
            guard !q.isEmpty,
                  let encoded = q.addingPercentEncoding(withAllowedCharacters: allowed) else {
                completion(false, 400, "")
                return
            }
            urlStr = "https://suggestqueries.google.com/complete/search?client=firefox&ds=yt&hl=vi&gl=VN&q=\(encoded)"
            isGet = true
        default:
            completion(false, 400, "")
            return
        }

        guard let url = URL(string: urlStr) else {
            completion(false, 400, "")
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 4.5)
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        req.setValue("vi-VN,vi;q=0.9,en-US;q=0.8", forHTTPHeaderField: "Accept-Language")
        if isGet {
            req.httpMethod = "GET"
        } else {
            req.httpMethod = "POST"
            req.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
            req.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")
            req.setValue("1", forHTTPHeaderField: "X-YouTube-Client-Name")
            req.setValue("2.20250101.00.00", forHTTPHeaderField: "X-YouTube-Client-Version")
            let bodyStr = payloadJson.isEmpty ? "{}" : payloadJson
            req.httpBody = bodyStr.data(using: .utf8)
        }
        session.dataTask(with: req) { data, resp, err in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard err == nil,
                  (200...299).contains(code),
                  let data = data,
                  !data.isEmpty,
                  data.count <= 3 * 1024 * 1024,
                  let text = String(data: data, encoding: .utf8) else {
                completion(false, code, "")
                return
            }
            completion(true, code, text)
        }.resume()
    }
}
