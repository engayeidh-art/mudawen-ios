import Foundation

/// Photos and voice notes as files inside the app, from the moment they are taken until the page says
/// the server has them. Uploads belong to iOS (a background URLSession): they go on with the phone
/// locked or the app closed, and wait by themselves for a network.
@MainActor
final class MediaStore: NSObject {
    static let shared = MediaStore()
    static let sessionID = "app.mudawen.media"

    enum Failure: String, LocalizedError {
        case badInput = "bad_input", notAllowed = "host_not_allowed", unauthorized = "unauthorized", upload = "upload_failed"
        var errorDescription: String? { rawValue }
    }

    private struct Item: Codable {
        var meta: [String: String]
        var createdAt: Double
        var mime: String
        var url: URL
        var uploaded = false
    }

    /// A file reached the server.
    var onUploaded: (() -> Void)?
    /// iOS woke the app only to hear that uploads ended.
    var backgroundDone: (() -> Void)?

    private var items: [String: Item] = [:]
    private var running: Set<String> = []
    private var waiters: [String: [CheckedContinuation<Void, Error>]] = [:]
    private var replies: [Int: Data] = [:]
    private var session: URLSession!
    private var ready: Task<Void, Never>!

    private let dir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("media", isDirectory: true)
        // Readable while the phone is locked, so uploads can go on
        try? FileManager.default.createDirectory(
            at: d, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return d
    }()

    private override init() {
        super.init()
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.pathExtension == "json" {
            if let d = try? Data(contentsOf: f), let item = try? JSONDecoder().decode(Item.self, from: d) {
                items[f.deletingPathExtension().lastPathComponent] = item
            }
        }
        let cfg = URLSessionConfiguration.background(withIdentifier: Self.sessionID)
        cfg.isDiscretionary = false
        cfg.sessionSendsLaunchEvents = true
        cfg.httpMaximumConnectionsPerHost = 3
        cfg.timeoutIntervalForResource = 7 * 24 * 3600
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: .main)
        ready = Task { [weak self] in
            guard let self else { return }
            // Uploads iOS kept going while the app was closed
            for t in await self.session.allTasks where t.state == .running || t.state == .suspended {
                if let id = t.taskDescription { self.running.insert(id) }
            }
        }
    }

    // MARK: Calls from the page

    func save(meta raw: [String: Any], dataUrl: String, url: String, token: String?) async throws {
        guard let id = raw["id"] as? String, Self.validID(id),
              let target = URL(string: url), let (mime, data) = Self.decode(dataUrl) else { throw Failure.badInput }
        guard Config.isOwnServer(target) else { throw Failure.notAllowed }
        var meta: [String: String] = [:]
        for (k, v) in raw { if let s = v as? String { meta[k] = s } }
        try data.write(to: file(id), options: .atomic)
        let item = Item(meta: meta, createdAt: (raw["createdAt"] as? NSNumber)?.doubleValue ?? 0, mime: mime, url: target)
        do { try write(id, item) } catch {
            try? FileManager.default.removeItem(at: file(id))
            throw error
        }
        items[id] = item
        if let token { await begin(id, token) }
    }

    /// True once the server has the file, false when there is no such file here.
    func upload(id: String, token: String) async throws -> Bool {
        await ready.value
        guard let item = items[id] else { return false }
        if item.uploaded { return true }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            waiters[id, default: []].append(c)
            Task { await begin(id, token) }
        }
        return true
    }

    func update(id: String, patch: [String: Any]) throws {
        guard var item = items[id] else { return }
        for (k, v) in patch where k == "defectId" || k == "slot" { if let s = v as? String { item.meta[k] = s } }
        try write(id, item)
        items[id] = item
    }

    func list() -> [[String: Any]] {
        items.values.sorted { $0.createdAt < $1.createdAt }.map { i in
            var m: [String: Any] = i.meta
            m["createdAt"] = i.createdAt
            return m
        }
    }

    func read(id: String) async -> String? {
        guard let item = items[id] else { return nil }
        let f = file(id)
        return await Task.detached { (try? Data(contentsOf: f)).map { "data:\(item.mime);base64,\($0.base64EncodedString())" } }.value
    }

    func remove(ids: [String]?, reportId: String?, all: Bool) async {
        await ready.value
        let gone = items.filter { id, item in
            all || ids?.contains(id) == true || (reportId != nil && item.meta["reportId"] == reportId)
        }.keys
        guard !gone.isEmpty else { return }
        let set = Set(gone)
        for id in set {
            items[id] = nil
            try? FileManager.default.removeItem(at: note(id))
            try? FileManager.default.removeItem(at: file(id))
        }
        for t in await session.allTasks where set.contains(t.taskDescription ?? "") { t.cancel() }
    }

    // MARK: Uploading

    private func begin(_ id: String, _ token: String) async {
        await ready.value
        guard let item = items[id], !item.uploaded, !running.contains(id) else { return }
        running.insert(id)
        var r = URLRequest(url: item.url)
        r.httpMethod = "PUT"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue(item.mime, forHTTPHeaderField: "Content-Type")
        let t = session.uploadTask(with: r, fromFile: file(id))
        t.taskDescription = id
        t.resume()
    }

    private func finish(_ id: String, _ result: Result<Void, Error>) {
        running.remove(id)
        if case .success = result, var item = items[id] {
            item.uploaded = true
            items[id] = item
            try? write(id, item)
        }
        let list = waiters.removeValue(forKey: id) ?? []
        list.forEach { $0.resume(with: result) }
        if case .success = result { onUploaded?() }
    }

    fileprivate func completed(_ task: URLSessionTask, error: Error?) {
        guard let id = task.taskDescription else { return }
        let body = replies.removeValue(forKey: task.taskIdentifier)
        if let error { return finish(id, .failure(error)) }
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        // The site answers unknown paths with a page and 200, so the reply itself has to say ok
        let ok = (body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any])?["ok"] as? Bool == true
        if status == 200, ok { return finish(id, .success(())) }
        finish(id, .failure(status == 401 ? Failure.unauthorized : Failure.upload))
    }

    fileprivate func received(_ data: Data, _ task: URLSessionTask) {
        var d = replies[task.taskIdentifier] ?? Data()
        if d.count < 64_000 { d.append(data) }
        replies[task.taskIdentifier] = d
    }

    fileprivate func eventsDelivered() {
        backgroundDone?()
        backgroundDone = nil
    }

    // MARK: Files

    private func file(_ id: String) -> URL { dir.appendingPathComponent(id + ".bin") }
    private func note(_ id: String) -> URL { dir.appendingPathComponent(id + ".json") }
    private func write(_ id: String, _ item: Item) throws { try JSONEncoder().encode(item).write(to: note(id), options: .atomic) }

    private static func validID(_ s: String) -> Bool {
        s.range(of: "^[A-Za-z0-9_-]{1,128}$", options: .regularExpression) != nil
    }

    private static func decode(_ dataUrl: String) -> (String, Data)? {
        guard dataUrl.hasPrefix("data:"), let comma = dataUrl.firstIndex(of: ",") else { return nil }
        let head = dataUrl[dataUrl.index(dataUrl.startIndex, offsetBy: 5)..<comma]
        guard head.hasSuffix(";base64"), let data = Data(base64Encoded: String(dataUrl[dataUrl.index(after: comma)...])), !data.isEmpty
        else { return nil }
        let mime = String(head.split(separator: ";").first ?? "")
        guard mime.hasPrefix("image/") || mime.hasPrefix("audio/") else { return nil }
        return (mime, data)
    }
}

// The session's delegate queue is the main queue
extension MediaStore: URLSessionDataDelegate {
    nonisolated func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        MainActor.assumeIsolated { received(data, dataTask) }
    }

    nonisolated func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        MainActor.assumeIsolated { completed(task, error: error) }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated { eventsDelivered() }
    }
}
