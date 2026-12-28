import Foundation
import Network

/// Embedded 127.0.0.1 HTTP CONNECT Proxy for iOS 17+ WKWebView (`WKWebsiteDataStore.proxyConfigurations`).
/// Pipes real end-to-end WebKit TLS traffic through wss://web.sys.id.vn/api/tunnel (Cloudflare WARP)
/// without requiring any paid Apple NetworkExtension entitlement.
final class LocalWarpProxy {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "vn.id.sys.nnweb.warp-proxy", qos: .userInitiated)
    private let wsDelegate = TunnelWSDelegate()
    private lazy var wsSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpCookieStorage = nil
        cfg.httpMaximumConnectionsPerHost = 64
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 300
        return URLSession(configuration: cfg, delegate: wsDelegate, delegateQueue: nil)
    }()
    private(set) var port: UInt16 = 0
    var adblockEnabled: Bool = true
    var cookieHeaderProvider: (() -> String)?
    var onAdBlocked: (() -> Void)?

    func start(completion: @escaping (UInt16?) -> Void) {
        if listener != nil && port > 0 {
            completion(port)
            return
        }
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
            let nwListener = try NWListener(using: params)
            nwListener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    let bound = nwListener.port?.rawValue ?? 0
                    self?.port = bound
                    DispatchQueue.main.async { completion(bound > 0 ? bound : nil) }
                case .failed:
                    self?.stop()
                    DispatchQueue.main.async { completion(nil) }
                default:
                    break
                }
            }
            nwListener.newConnectionHandler = { [weak self] conn in
                self?.handle(connection: conn)
            }
            self.listener = nwListener
            nwListener.start(queue: queue)
        } catch {
            completion(nil)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        port = 0
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        readConnectRequest(connection: connection, buffer: Data())
    }

    private func readConnectRequest(connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if error != nil || (isComplete && (data == nil || data!.isEmpty)) {
                connection.cancel()
                return
            }
            var acc = buffer
            if let d = data { acc.append(d) }
            guard let headerEnd = acc.range(of: Data("\r\n\r\n".utf8)) else {
                if acc.count < 16384 {
                    self.readConnectRequest(connection: connection, buffer: acc)
                } else {
                    connection.cancel()
                }
                return
            }
            let headStr = String(data: acc.subdata(in: 0..<headerEnd.lowerBound), encoding: .utf8) ?? ""
            let lines = headStr.components(separatedBy: "\r\n")
            let firstLine = lines.first ?? ""
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2 else {
                self.sendAndClose(connection, "HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n")
                return
            }

            let method = String(parts[0]).uppercased()
            let leftover = acc.subdata(in: headerEnd.upperBound..<acc.count)
            let isConnect = (method == "CONNECT")
            var targetHost = ""
            var targetPort = isConnect ? 443 : 80
            var initialPayload = leftover

            if isConnect {
                let hostPort = String(parts[1])
                let hp = hostPort.split(separator: ":", maxSplits: 1)
                targetHost = String(hp[0]).lowercased()
                targetPort = hp.count > 1 ? (Int(hp[1]) ?? 443) : 443
            } else {
                // Plain HTTP proxy request (e.g. GET http://example.com/path HTTP/1.1)
                let rawTarget = String(parts[1])
                let httpVer = parts.count >= 3 ? String(parts[2]) : "HTTP/1.1"
                var reqPath = rawTarget
                if let url = URL(string: rawTarget), let h = url.host {
                    targetHost = h.lowercased()
                    targetPort = url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80)
                    let p = url.path.isEmpty ? "/" : url.path
                    reqPath = url.query != nil ? "\(p)?\(url.query!)" : p
                } else if let hostLine = lines.dropFirst().first(where: { $0.lowercased().hasPrefix("host:") }) {
                    let hVal = hostLine.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    let hp = hVal.split(separator: ":", maxSplits: 1)
                    targetHost = String(hp[0]).lowercased()
                    targetPort = hp.count > 1 ? (Int(hp[1]) ?? 80) : 80
                }
                guard !targetHost.isEmpty else {
                    self.sendAndClose(connection, "HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n")
                    return
                }
                var rebuilt = "\(method) \(reqPath) \(httpVer)\r\n"
                for l in lines.dropFirst() {
                    let low = l.lowercased()
                    if low.hasPrefix("proxy-connection:") || low.hasPrefix("proxy-authorization:") { continue }
                    rebuilt += "\(l)\r\n"
                }
                rebuilt += "\r\n"
                var fullData = Data(rebuilt.utf8)
                fullData.append(leftover)
                initialPayload = fullData
            }

            // Bypass tunnel for sys.id.vn itself so auth/media/cloud never loop
            if targetHost == "sys.id.vn" || targetHost.hasSuffix(".sys.id.vn") {
                self.openDirectTcp(client: connection, host: targetHost, port: targetPort, isConnect: isConnect, initialClientData: initialPayload)
                return
            }

            if self.adblockEnabled && AdBlockRules.shouldBlock(host: targetHost) {
                DispatchQueue.main.async { self.onAdBlocked?() }
                self.sendAndClose(connection, "HTTP/1.1 403 Ad Blocked\r\nConnection: close\r\n\r\n")
                return
            }

            self.openWarpWebSocketTunnel(
                client: connection,
                host: targetHost,
                port: targetPort,
                isConnect: isConnect,
                initialClientData: initialPayload
            )
        }
    }

    private func openWarpWebSocketTunnel(client: NWConnection, host: String, port: Int, isConnect: Bool, initialClientData: Data) {
        var comps = URLComponents(string: "wss://web.sys.id.vn/api/tunnel")!
        comps.queryItems = [
            URLQueryItem(name: "host", value: host),
            URLQueryItem(name: "port", value: String(port)),
            URLQueryItem(name: "ab", value: adblockEnabled ? "1" : "0")
        ]
        guard let url = comps.url else {
            sendAndClose(client, "HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n")
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 25)
        req.httpShouldHandleCookies = false
        if let cookie = cookieHeaderProvider?(), !cookie.isEmpty {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        let wsTask = wsSession.webSocketTask(with: req)
        wsTask.maximumMessageSize = 8 * 1024 * 1024

        // Wait for real 101 Switching Protocols before confirming CONNECT 200 to WebKit
        wsDelegate.register(task: wsTask) { [weak self] opened in
            guard let self = self else { return }
            guard opened else {
                self.sendAndClose(client, "HTTP/1.1 502 Tunnel Rejected\r\nConnection: close\r\n\r\n")
                wsTask.cancel(with: .goingAway, reason: nil)
                return
            }
            if isConnect {
                let okResp = Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8)
                client.send(content: okResp, completion: .contentProcessed { [weak self] err in
                    guard let self = self, err == nil else {
                        wsTask.cancel(with: .goingAway, reason: nil)
                        client.cancel()
                        return
                    }
                    if !initialClientData.isEmpty {
                        wsTask.send(.data(initialClientData)) { _ in }
                    }
                    self.pumpClientToWs(client: client, wsTask: wsTask)
                    self.pumpWsToClient(client: client, wsTask: wsTask)
                })
            } else {
                if !initialClientData.isEmpty {
                    wsTask.send(.data(initialClientData)) { _ in }
                }
                self.pumpClientToWs(client: client, wsTask: wsTask)
                self.pumpWsToClient(client: client, wsTask: wsTask)
            }
        }
        wsTask.resume()
    }

    private func openDirectTcp(client: NWConnection, host: String, port: Int, isConnect: Bool, initialClientData: Data) {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            sendAndClose(client, "HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n")
            return
        }
        let upstream = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        var settled = false
        upstream.stateUpdateHandler = { [weak self] state in
            guard let self = self, !settled else { return }
            switch state {
            case .ready:
                settled = true
                if isConnect {
                    let okResp = Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8)
                    client.send(content: okResp, completion: .contentProcessed { err in
                        guard err == nil else {
                            upstream.cancel()
                            client.cancel()
                            return
                        }
                        if !initialClientData.isEmpty {
                            upstream.send(content: initialClientData, completion: .contentProcessed { _ in })
                        }
                        self.pipeRaw(from: client, to: upstream)
                        self.pipeRaw(from: upstream, to: client)
                    })
                } else {
                    if !initialClientData.isEmpty {
                        upstream.send(content: initialClientData, completion: .contentProcessed { _ in })
                    }
                    self.pipeRaw(from: client, to: upstream)
                    self.pipeRaw(from: upstream, to: client)
                }
            case .failed, .cancelled:
                settled = true
                self.sendAndClose(client, "HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n")
                upstream.cancel()
            default:
                break
            }
        }
        upstream.start(queue: queue)
    }

    private func pipeRaw(from src: NWConnection, to dst: NWConnection) {
        src.receive(minimumIncompleteLength: 1, maximumLength: 32768) { [weak self] data, _, isComplete, error in
            if let d = data, !d.isEmpty {
                dst.send(content: d, completion: .contentProcessed { err in
                    if err != nil || isComplete || error != nil {
                        src.cancel()
                        dst.cancel()
                    } else {
                        self?.pipeRaw(from: src, to: dst)
                    }
                })
            } else {
                src.cancel()
                dst.cancel()
            }
        }
    }

    private func pumpClientToWs(client: NWConnection, wsTask: URLSessionWebSocketTask) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 32768) { [weak self] data, _, isComplete, error in
            if let d = data, !d.isEmpty {
                wsTask.send(.data(d)) { sendErr in
                    if sendErr != nil {
                        client.cancel()
                        wsTask.cancel(with: .goingAway, reason: nil)
                        return
                    }
                    if isComplete || error != nil {
                        wsTask.cancel(with: .normalClosure, reason: nil)
                        client.cancel()
                    } else {
                        self?.pumpClientToWs(client: client, wsTask: wsTask)
                    }
                }
            } else {
                wsTask.cancel(with: .normalClosure, reason: nil)
                client.cancel()
            }
        }
    }

    private func pumpWsToClient(client: NWConnection, wsTask: URLSessionWebSocketTask) {
        wsTask.receive { [weak self] result in
            switch result {
            case .success(let message):
                let payload: Data?
                switch message {
                case .data(let d): payload = d
                case .string(let s): payload = Data(s.utf8)
                @unknown default: payload = nil
                }
                if let p = payload, !p.isEmpty {
                    client.send(content: p, completion: .contentProcessed { err in
                        if err != nil {
                            wsTask.cancel(with: .goingAway, reason: nil)
                            client.cancel()
                        } else {
                            self?.pumpWsToClient(client: client, wsTask: wsTask)
                        }
                    })
                } else {
                    self?.pumpWsToClient(client: client, wsTask: wsTask)
                }
            case .failure:
                client.cancel()
                wsTask.cancel(with: .goingAway, reason: nil)
            }
        }
    }

    private func sendAndClose(_ conn: NWConnection, _ text: String) {
        conn.send(content: Data(text.utf8), completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}

private final class TunnelWSDelegate: NSObject, URLSessionWebSocketDelegate, URLSessionTaskDelegate {
    private let lock = NSLock()
    private var pending: [Int: (Bool) -> Void] = [:]

    func register(task: URLSessionWebSocketTask, onResult: @escaping (Bool) -> Void) {
        lock.lock()
        pending[task.taskIdentifier] = onResult
        lock.unlock()
    }

    private func complete(taskId: Int, opened: Bool) {
        lock.lock()
        let cb = pending.removeValue(forKey: taskId)
        lock.unlock()
        cb?(opened)
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        complete(taskId: webSocketTask.taskIdentifier, opened: true)
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        complete(taskId: webSocketTask.taskIdentifier, opened: false)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        complete(taskId: task.taskIdentifier, opened: false)
    }
}
