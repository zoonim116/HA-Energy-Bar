import Foundation
import HomeEnergyCore

/// Home Assistant REST (`/api/states`) + WebSocket (`auth` → `subscribe_entities`).
/// One instance = one connection attempt; the store recreates it on reconnect.
@MainActor
final class HAClient {
    enum Failure: LocalizedError {
        case unauthorized, http(Int), badResponse, closed, timeout, command(String)

        var errorDescription: String? {
            switch self {
            case .unauthorized: "Home Assistant rejected the token"
            case .http(let code): "HTTP \(code)"
            case .badResponse: "Unexpected response"
            case .closed: "Connection closed"
            case .timeout: "Timed out"
            case .command(let m): m
            }
        }
    }

    let baseURL: URL
    private let token: String
    private let headers: [String: String]
    private let session = URLSession(configuration: .ephemeral)

    private var ws: URLSessionWebSocketTask?
    private var authenticated = false
    private var nextId = 1
    private var pending: [Int: CheckedContinuation<Any?, Error>] = [:]
    private var lastMessage = Date()

    private(set) var entities: [String: HAEntity] = [:]
    var onEntities: (() -> Void)?
    var onAuthenticated: (() -> Void)?

    init(baseURL: URL, token: String, headers: [String: String]) {
        self.baseURL = baseURL
        self.token = token
        self.headers = headers
    }

    private func url(scheme: String? = nil, path: String) -> URL {
        var c = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        if let scheme { c.scheme = scheme }
        c.path = path
        c.query = nil
        return c.url!
    }

    /// `GET /api/states`: every entity (for auto-detection).
    func fetchStates() async throws -> [String: HAEntity] {
        var req = URLRequest(url: url(path: "/api/states"), timeoutInterval: 20)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw Failure.unauthorized }
        guard code == 200 else { throw Failure.http(code) }
        guard let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw Failure.badResponse
        }
        var out: [String: HAEntity] = [:]
        for item in list {
            guard let id = item["entity_id"] as? String else { continue }
            out[id] = HAEntity("\(item["state"] ?? "unknown")", item["attributes"] as? [String: Any] ?? [:])
        }
        return out
    }

    /// Runs the WebSocket session until it drops (throws) or [close] is called.
    func run(subscribe ids: [String]) async throws {
        let wsURL = url(scheme: baseURL.scheme == "https" ? "wss" : "ws", path: "/api/websocket")
        var req = URLRequest(url: wsURL)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let task = session.webSocketTask(with: req)
        task.maximumMessageSize = 32 * 1024 * 1024
        ws = task
        task.resume()
        lastMessage = Date()

        // HA ping every 30 s; a silent connection (sleep, Wi-Fi change) is dropped.
        let watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, !Task.isCancelled else { return }
                if Date().timeIntervalSince(self.lastMessage) > 75 {
                    task.cancel(with: .goingAway, reason: nil)
                    return
                }
                if self.authenticated { self.send(["type": "ping", "id": self.takeId()]) }
            }
        }
        defer {
            watchdog.cancel()
            authenticated = false
            ws = nil
            failPending()
            task.cancel(with: .normalClosure, reason: nil)
        }

        while true {
            let message = try await task.receive()
            lastMessage = Date()
            let data: Data
            switch message {
            case .string(let s): data = Data(s.utf8)
            case .data(let d): data = d
            @unknown default: continue
            }
            let json = try? JSONSerialization.jsonObject(with: data)
            let messages = (json as? [[String: Any]]) ?? [(json as? [String: Any]) ?? [:]]
            for msg in messages { try handle(msg, ids: ids) }
        }
    }

    private func handle(_ msg: [String: Any], ids: [String]) throws {
        switch msg["type"] as? String {
        case "auth_required":
            send(["type": "auth", "access_token": token])
        case "auth_invalid":
            throw Failure.unauthorized
        case "auth_ok":
            authenticated = true
            send(["id": takeId(), "type": "subscribe_entities", "entity_ids": ids])
            onAuthenticated?()
        case "result":
            guard let id = msg["id"] as? Int, let c = pending.removeValue(forKey: id) else { return }
            if msg["success"] as? Bool == true {
                c.resume(returning: msg["result"])
            } else {
                let error = msg["error"] as? [String: Any]
                c.resume(throwing: Failure.command("\(error?["code"] ?? "error"): \(error?["message"] ?? "")"))
            }
        case "event":
            if let event = msg["event"] as? [String: Any] {
                applyEntityEvent(&entities, event)
                onEntities?()
            }
        default:
            break // pong
        }
    }

    /// One WebSocket command (`{"type": …}`, the id is added) → its `result`.
    func call(_ command: [String: Any], timeout: Duration = .seconds(30)) async throws -> Any? {
        guard authenticated, ws != nil else { throw Failure.closed }
        let id = takeId()
        var cmd = command
        cmd["id"] = id
        return try await withCheckedThrowingContinuation { cont in
            pending[id] = cont
            send(cmd)
            Task { [weak self] in
                try? await Task.sleep(for: timeout)
                self?.pending.removeValue(forKey: id)?.resume(throwing: Failure.timeout)
            }
        }
    }

    func close() {
        ws?.cancel(with: .normalClosure, reason: nil)
    }

    private func takeId() -> Int {
        defer { nextId += 1 }
        return nextId
    }

    private func send(_ object: [String: Any]) {
        guard let ws, let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return }
        ws.send(.string(text)) { _ in }
    }

    private func failPending() {
        let all = pending
        pending.removeAll()
        for c in all.values { c.resume(throwing: Failure.closed) }
    }
}
