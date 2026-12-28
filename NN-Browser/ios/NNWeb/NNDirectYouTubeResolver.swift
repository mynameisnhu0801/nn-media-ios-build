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
    private let configCacheKey = "nn_direct_edge_client_config_v1"

    private lazy var session: URLSession = {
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

        guard let url = URL(string: "https://sys.id.vn/api/client-config?v=618") else {
            lock.lock(); configSyncing = false; lock.unlock()
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 5.0)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        session.dataTask(with: req) { [weak self] data, resp, err in
            guard let self = self else { return }
            defer {
                self.lock.lock()
                self.configSyncing = false
                self.lastConfigSyncAt = Date().timeIntervalSince1970
                self.lock.unlock()
            }
            guard err == nil,
                  let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            UserDefaults.standard.set(data, forKey: self.configCacheKey)
            self.applyRemoteConfigJSON(json)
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
        } else {
            cache.removeValue(forKey: vid)
        }
        lock.unlock()
    }

    /// Resolve direct Google Edge CDN URLs for a YouTube videoId (0ms if cached, ~150-300ms live).
    func resolve(videoId: String, audioOnly: Bool = false, completion: @escaping ([String: Any]?) -> Void) {
        let vid = videoId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard vid.count == 11 else {
            completion(nil)
            return
        }
        refreshRemoteConfigIfNeeded(force: false)

        let now = Date().timeIntervalSince1970
        lock.lock()
        let enabled = directEnabled
        if let hit = cache[vid], hit.expiresAt > now {
            lock.unlock()
            completion(hit.payload)
            return
        }
        var ordered = profiles.filter { $0.healthy }
        if ordered.isEmpty { ordered = profiles }
        lock.unlock()

        guard enabled, !ordered.isEmpty else {
            completion(nil)
            return
        }

        // Prefer native Apple IOS profile first for HLS + M4A AAC on iPhone/iPad!
        if audioOnly {
            ordered.sort { a, b in
                if a.id == "ios" && b.id != "ios" { return true }
                if b.id == "ios" && a.id != "ios" { return false }
                return false
            }
        }

        let startedAt = Date().timeIntervalSince1970
        tryNextProfile(videoId: vid, profiles: ordered, index: 0, audioOnly: audioOnly, startedAt: startedAt, completion: completion)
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
            if err == nil,
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let data = data,
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let parsed = self.parsePlayerResponse(root, videoId: videoId, profile: prof, audioOnly: audioOnly, startedAt: startedAt) {
                self.lock.lock()
                if self.cache.count > 80 {
                    let cutoff = Date().timeIntervalSince1970
                    self.cache = self.cache.filter { $0.value.expiresAt > cutoff }
                }
                // Cache for 15 minutes (Google CDN URLs live ~6 hours)
                self.cache[videoId] = CacheEntry(payload: parsed, expiresAt: Date().timeIntervalSince1970 + 900)
                self.lock.unlock()
                completion(parsed)
                return
            }

            self.reportProfileFailure(prof.id)
            self.tryNextProfile(videoId: videoId, profiles: profiles, index: index + 1, audioOnly: audioOnly, startedAt: startedAt, completion: completion)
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
        let durSec = Int((vd?["lengthSeconds"] as? String) ?? "0") ?? 0
        let isLive = (vd?["isLiveContent"] as? Bool) ?? false
        let resolveMs = Int((Date().timeIntervalSince1970 - startedAt) * 1000.0)

        return [
            "ok": true,
            "directEdge": true,
            "videoId": videoId,
            "profileId": profile.id,
            "userAgent": profile.userAgent,
            "directHlsUrl": hlsUrl,
            "directAudioUrl": bestAudioUrl,
            "directAudioAbr": bestAudioAbr,
            "directProgressiveUrl": bestProgUrl,
            "title": title,
            "channel": channel,
            "durationSeconds": durSec,
            "isLive": isLive,
            "resolveMs": resolveMs
        ]
    }
}
