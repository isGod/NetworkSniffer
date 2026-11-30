//
//  NetworkSniffer.swift
//  NetworkSniffer
//
//  Intercept URLSession traffic via URLProtocol and keep an in-memory log.
//

import Foundation
import ObjectiveC

// MARK: - Category

/// Host-defined filter used by the debug panel segmented control.
public struct NetworkSnifferCategory {
    public let id: String
    public let title: String
    public let matches: (URL) -> Bool
    
    public init(id: String, title: String, matches: @escaping (URL) -> Bool) {
        self.id = id
        self.title = title
        self.matches = matches
    }
}

// MARK: - Record

public struct NetworkSnifferRecord {
    
    public struct Source: Equatable {
        public let id: String
        public let title: String
        
        public static let all = Source(id: "__all__", title: "全部")
        public static let other = Source(id: "__other__", title: "其他")
        
        public init(id: String, title: String) {
            self.id = id
            self.title = title
        }
        
        public var badgeTitle: String { title }
    }
    
    public let id: UUID
    public let startedAt: Date
    public var finishedAt: Date?
    public let method: String
    public var url: URL?
    public let requestHeaders: [String: String]
    public let requestBody: String
    public var statusCode: Int?
    public var responseHeaders: [String: String]
    public var responseBody: String
    public var errorDescription: String?
    public var byteCount: Int = 0
    
    public var duration: TimeInterval? {
        guard let finishedAt else { return nil }
        return finishedAt.timeIntervalSince(startedAt)
    }
    
    public var isPending: Bool { finishedAt == nil && errorDescription == nil }
    
    public var source: Source {
        Self.classify(url: url)
    }
    
    public var pathText: String {
        guard let url else { return "(无 URL)" }
        let path = url.path
        if path.isEmpty || path == "/" {
            return url.absoluteString
        }
        if let query = url.query, !query.isEmpty {
            return path + "?" + query
        }
        return path
    }
    
    public var hostText: String {
        url?.host ?? ""
    }
    
    public var statusText: String {
        if let errorDescription, !errorDescription.isEmpty {
            return "ERR"
        }
        if let statusCode {
            return "\(statusCode)"
        }
        return "…"
    }
    
    public var matchesMedia: Bool {
        NetworkSniffer.isMediaRequest(
            url: url,
            contentType: responseHeaders["Content-Type"] ?? responseHeaders["content-type"]
        )
    }
    
    public func matches(keyword: String) -> Bool {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return true }
        let haystacks = [
            method,
            url?.absoluteString ?? "",
            requestBody,
            responseBody,
            statusText,
            source.badgeTitle,
            errorDescription ?? "",
            requestHeaders.map { "\($0.key) \($0.value)" }.joined(separator: " "),
            responseHeaders.map { "\($0.key) \($0.value)" }.joined(separator: " ")
        ]
        return haystacks.contains { $0.localizedCaseInsensitiveContains(key) }
    }
    
    public var curlCommand: String {
        var parts = ["curl -X \(method)"]
        if let url {
            parts.append("'\(url.absoluteString)'")
        }
        for (key, value) in requestHeaders.sorted(by: { $0.key < $1.key }) {
            let escaped = value.replacingOccurrences(of: "'", with: "'\\''")
            parts.append("-H '\(key): \(escaped)'")
        }
        if !requestBody.isEmpty, requestBody != "(无 Body)" {
            let escaped = requestBody.replacingOccurrences(of: "'", with: "'\\''")
            parts.append("--data-binary '\(escaped)'")
        }
        return parts.joined(separator: " \\\n  ")
    }
    
    public static func classify(url: URL?) -> Source {
        guard let url else { return .other }
        for category in NetworkSniffer.shared.categories where category.matches(url) {
            return Source(id: category.id, title: category.title)
        }
        return .other
    }
}

/// Backward-compatible alias used by early host integrations.
public typealias NetworkLogRecord = NetworkSnifferRecord

// MARK: - Store

public final class NetworkSniffer {
    
    public static let shared = NetworkSniffer()
    public static let didUpdateNotification = Notification.Name("NetworkSnifferDidUpdate")
    
    private static let maxRecords = 200
    fileprivate static let handledKey = "NetworkSniffer.handled"
    
    private let storeQueue = DispatchQueue(label: "com.networksniffer.store")
    private var records: [NetworkSnifferRecord] = []
    private var started = false
    
    /// Custom filters shown in the panel (between「全部」and「其他」).
    public var categories: [NetworkSnifferCategory] = []
    
    /// Capture is on by default; media requests are hidden until toggled in the panel.
    public var isEnabled = true
    public var showsMedia = false
    
    private init() {}
    
    /// Filter titles for the segmented control: 全部 + categories + 其他.
    public var filterTitles: [String] {
        [NetworkSnifferRecord.Source.all.title]
            + categories.map(\.title)
            + [NetworkSnifferRecord.Source.other.title]
    }
    
    /// Filter sources aligned with `filterTitles`.
    public var filterSources: [NetworkSnifferRecord.Source] {
        [NetworkSnifferRecord.Source.all]
            + categories.map { NetworkSnifferRecord.Source(id: $0.id, title: $0.title) }
            + [NetworkSnifferRecord.Source.other]
    }
    
    /// Call as early as possible, before the first `URLSession` / Moya Provider is created.
    public static func start() {
        shared.installIfNeeded()
    }
    
    public func snapshot() -> [NetworkSnifferRecord] {
        storeQueue.sync { records }
    }
    
    public func filtered(source: NetworkSnifferRecord.Source, keyword: String) -> [NetworkSnifferRecord] {
        snapshot().filter { record in
            if !showsMedia, record.matchesMedia { return false }
            if source != .all, record.source != source { return false }
            return record.matches(keyword: keyword)
        }
    }
    
    public func clear() {
        storeQueue.async {
            self.records.removeAll()
            self.notify()
        }
    }
    
    fileprivate func upsert(_ record: NetworkSnifferRecord) {
        storeQueue.async {
            if let index = self.records.firstIndex(where: { $0.id == record.id }) {
                self.records[index] = record
            } else {
                self.records.insert(record, at: 0)
                if self.records.count > Self.maxRecords {
                    self.records.removeLast(self.records.count - Self.maxRecords)
                }
            }
            self.notify()
        }
    }
    
    private func notify() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didUpdateNotification, object: nil)
        }
    }
    
    private func installIfNeeded() {
        guard !started else { return }
        started = true
        URLProtocol.registerClass(NetworkSnifferProtocol.self)
        Self.swizzleProtocolClasses()
        #if DEBUG
        print("[NetworkSniffer] started")
        #endif
    }
    
    /// Same approach as Wormholy: swizzle the live configuration class so default / ephemeral sessions are covered.
    private static func swizzleProtocolClasses() {
        let config = URLSessionConfiguration.default
        let cls: AnyClass = object_getClass(config) ?? URLSessionConfiguration.self
        guard let original = class_getInstanceMethod(cls, #selector(getter: URLSessionConfiguration.protocolClasses)),
              let dummy = class_getInstanceMethod(URLSessionConfiguration.self, #selector(URLSessionConfiguration.networkSniffer_protocolClasses)) else {
            return
        }
        method_exchangeImplementations(original, dummy)
    }
    
    fileprivate static func isMediaRequest(url: URL?, contentType: String?) -> Bool {
        if let type = contentType?.lowercased() {
            if type.contains("image/") || type.contains("video/") || type.contains("audio/") {
                return true
            }
        }
        guard let url else { return false }
        let ext = url.pathExtension.lowercased()
        let mediaExt: Set<String> = [
            "png", "jpg", "jpeg", "gif", "webp", "bmp", "heic", "svg",
            "mp4", "m3u8", "ts", "m4s", "mov", "mp3", "aac", "m4a",
            "woff", "woff2", "ttf", "otf"
        ]
        return mediaExt.contains(ext)
    }
    
    fileprivate static func prettyBody(from data: Data?, contentType: String?) -> String {
        guard let data, !data.isEmpty else { return "(无 Body)" }
        if isMediaRequest(url: nil, contentType: contentType) {
            return "[二进制 \(data.count) 字节]"
        }
        if let object = try? JSONSerialization.jsonObject(with: data),
           let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: pretty, encoding: .utf8) {
            return truncate(text)
        }
        if let text = String(data: data, encoding: .utf8), !text.isEmpty {
            return truncate(text)
        }
        return "[无法解码 \(data.count) 字节]"
    }
    
    private static func truncate(_ text: String, limit: Int = 64_000) -> String {
        if text.count <= limit { return text }
        return String(text.prefix(limit)) + "\n…(已截断)"
    }
    
    /// URL Loading System may move `httpBody` into `httpBodyStream` before handing the request to URLProtocol.
    fileprivate static func readHTTPBody(from request: URLRequest) -> Data? {
        if let body = request.httpBody, !body.isEmpty {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        
        stream.open()
        var data = Data()
        let bufferSize = 16_384
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer {
            buffer.deallocate()
            if stream.streamStatus != .closed {
                stream.close()
            }
        }
        
        while true {
            let bytesRead = stream.read(buffer, maxLength: bufferSize)
            if bytesRead < 0 { break }
            if bytesRead == 0 { break }
            data.append(buffer, count: bytesRead)
        }
        
        return data.isEmpty ? nil : data
    }
}

private extension URLSessionConfiguration {
    
    @objc func networkSniffer_protocolClasses() -> [AnyClass]? {
        let original = networkSniffer_protocolClasses() ?? []
        let withoutSelf = original.filter { $0 != NetworkSnifferProtocol.self }
        return [NetworkSnifferProtocol.self] + withoutSelf
    }
}

// MARK: - URLProtocol

private final class NetworkSnifferProtocol: URLProtocol, URLSessionDataDelegate {
    
    private var session: URLSession?
    private var dataTask: URLSessionDataTask?
    private var received = Data()
    private var record: NetworkSnifferRecord?
    
    override class func canInit(with request: URLRequest) -> Bool {
        canCapture(request)
    }
    
    override class func canInit(with task: URLSessionTask) -> Bool {
        let request = task.currentRequest ?? task.originalRequest
        guard let request else { return false }
        return canCapture(request)
    }
    
    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }
    
    private class func canCapture(_ request: URLRequest) -> Bool {
        guard NetworkSniffer.shared.isEnabled else { return false }
        if URLProtocol.property(forKey: NetworkSniffer.handledKey, in: request) != nil {
            return false
        }
        let scheme = request.url?.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else { return false }
        // 抓包会读掉 body 再转发。multipart 和大文件这样转发后，服务端解析失败。
        let contentType = (request.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        if contentType.contains("multipart/form-data") {
            return false
        }
        if let body = request.httpBody, body.count > 1_000_000 {
            return false
        }
        return true
    }
    
    override func startLoading() {
        let bodyData = NetworkSniffer.readHTTPBody(from: request)
        
        guard let outgoing = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        
        if let bodyData {
            // 读流会把 httpBodyStream 耗尽。留下这条流时，URLSession 会忽略 httpBody，发出空正文。
            outgoing.httpBodyStream = nil
            outgoing.httpBody = nil
            outgoing.setValue("\(bodyData.count)", forHTTPHeaderField: "Content-Length")
            outgoing.setValue("", forHTTPHeaderField: "Expect")
        }
        URLProtocol.setProperty(true, forKey: NetworkSniffer.handledKey, in: outgoing)
        
        let headers = outgoing.allHTTPHeaderFields ?? [:]
        let contentType = headers["Content-Type"] ?? headers["content-type"]
        let method = outgoing.httpMethod.isEmpty ? "GET" : outgoing.httpMethod
        
        let rec = NetworkSnifferRecord(
            id: UUID(),
            startedAt: Date(),
            finishedAt: nil,
            method: method,
            url: outgoing.url,
            requestHeaders: headers,
            requestBody: NetworkSniffer.prettyBody(from: bodyData, contentType: contentType),
            statusCode: nil,
            responseHeaders: [:],
            responseBody: "",
            errorDescription: nil,
            byteCount: 0
        )
        record = rec
        NetworkSniffer.shared.upsert(rec)
        
        let config = URLSessionConfiguration.ephemeral
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session
        let task: URLSessionDataTask
        if let bodyData, bodyData.isEmpty == false {
            task = session.uploadTask(with: outgoing as URLRequest, from: bodyData)
        } else {
            task = session.dataTask(with: outgoing as URLRequest)
        }
        dataTask = task
        task.resume()
    }
    
    override func stopLoading() {
        dataTask?.cancel()
        session?.invalidateAndCancel()
        dataTask = nil
        session = nil
    }
    
    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        completionHandler(.allow)
    }
    
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        received.append(data)
        client?.urlProtocol(self, didLoad: data)
    }
    
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(task: task, error: error)
        if let error {
            client?.urlProtocol(self, didFailWithError: error)
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
        session.finishTasksAndInvalidate()
        self.session = nil
        dataTask = nil
    }
    
    private func finish(task: URLSessionTask, error: Error?) {
        guard var rec = record else { return }
        rec.finishedAt = Date()
        rec.byteCount = received.count
        if let http = task.response as? HTTPURLResponse {
            rec.statusCode = http.statusCode
            rec.responseHeaders = http.allHeaderFields.reduce(into: [String: String]()) { result, pair in
                result["\(pair.key)"] = "\(pair.value)"
            }
        }
        if let url = task.response?.url ?? task.currentRequest?.url {
            rec.url = url
        }
        let contentType = rec.responseHeaders["Content-Type"] ?? rec.responseHeaders["content-type"]
        rec.responseBody = NetworkSniffer.prettyBody(from: received, contentType: contentType)
        if let error, (error as NSError).code != NSURLErrorCancelled {
            rec.errorDescription = error.localizedDescription
        }
        record = rec
        NetworkSniffer.shared.upsert(rec)
    }
}
