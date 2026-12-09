import Foundation
import WebKit

final class IITCNativeHttpClient {
    private static let defaultTimeoutSeconds: TimeInterval = 15.0
    private static let maxTimeoutSeconds: TimeInterval = 30.0
    private static let maxResponseBytes = 8 * 1024 * 1024

    private weak var webView: WKWebView?
    private let session: URLSession
    private let lock = NSLock()
    private var activeTasks: [String: URLSessionDataTask] = [:]
    private var taskMetadata: [Int: (id: String, fallbackUrl: String)] = [:]
    private var cancelledIds: Set<String> = []

    init(webView: WKWebView) {
        self.webView = webView
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData

        let delegate = StreamingSessionDelegate(maxResponseBytes: Self.maxResponseBytes)
        // Use a dedicated delegate object so URLSession's strong delegate reference does not retain self.
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        delegate.onComplete = { [weak self] taskIdentifier, data, response, error in
            self?.handleTaskCompletion(taskIdentifier: taskIdentifier, data: data, response: response, error: error)
        }
    }

    deinit {
        session.invalidateAndCancel()
    }

    func request(_ requestJson: String) {
        let parsedRequest: NativeRequest
        do {
            parsedRequest = try parseAndValidateRequest(requestJson)
        } catch {
            #if DEBUG
            print("IITCNativeHttpClient: Rejected native HTTP request: \(error.localizedDescription)")
            #endif
            let fallbackId = extractRequestId(requestJson)
            if !fallbackId.isEmpty {
                dispatchError(id: fallbackId, eventName: "error", message: error.localizedDescription)
            }
            return
        }

        var urlRequest = URLRequest(
            url: parsedRequest.url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: parsedRequest.timeoutSeconds
        )
        urlRequest.httpMethod = parsedRequest.method
        for (key, value) in parsedRequest.headers {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }
        if let body = parsedRequest.body, !body.isEmpty {
            urlRequest.httpBody = body.data(using: .utf8)
        }

        let task = session.dataTask(with: urlRequest)
        registerTask(task, id: parsedRequest.id, fallbackUrl: parsedRequest.url.absoluteString)
        task.resume()
    }

    func abort(id: String) {
        guard !id.isEmpty else { return }
        lock.lock()
        cancelledIds.insert(id)
        let task = activeTasks.removeValue(forKey: id)
        lock.unlock()
        task?.cancel()
    }

    private func handleTaskCompletion(taskIdentifier: Int, data: Data?, response: URLResponse?, error: Error?) {
        guard let completionInfo = finishTask(taskIdentifier: taskIdentifier) else {
            return
        }
        if completionInfo.wasCancelled {
            return
        }

        let requestId = completionInfo.id
        if let nativeError = error as? IITCNativeHttpClientError {
            dispatchError(id: requestId, eventName: "error", message: nativeError.localizedDescription)
            return
        }

        if let error = error as NSError? {
            if error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled {
                return
            }
            let eventName = (error.domain == NSURLErrorDomain && error.code == NSURLErrorTimedOut) ? "timeout" : "error"
            dispatchError(id: requestId, eventName: eventName, message: error.localizedDescription)
            return
        }

        let responseData = data ?? Data()
        let httpResponse = response as? HTTPURLResponse
        let status = httpResponse?.statusCode ?? 0
        let statusText = httpResponse.map { HTTPURLResponse.localizedString(forStatusCode: $0.statusCode) } ?? ""
        let finalUrl = response?.url?.absoluteString ?? completionInfo.fallbackUrl
        let responseHeaders = Self.formatResponseHeaders(httpResponse?.allHeaderFields ?? [:])
        let mimeType = Self.extractMimeType(from: httpResponse)

        let payload: [String: Any] = [
            "status": status,
            "statusText": statusText,
            "finalUrl": finalUrl,
            "responseHeaders": responseHeaders,
            "mimeType": mimeType,
            "bodyBase64": responseData.base64EncodedString()
        ]
        dispatch(id: requestId, eventName: "load", payload: payload)
    }

    private func registerTask(_ task: URLSessionDataTask, id: String, fallbackUrl: String) {
        lock.lock()
        cancelledIds.remove(id)
        activeTasks[id] = task
        taskMetadata[task.taskIdentifier] = (id: id, fallbackUrl: fallbackUrl)
        lock.unlock()
    }

    private func finishTask(taskIdentifier: Int) -> (id: String, fallbackUrl: String, wasCancelled: Bool)? {
        lock.lock()
        defer { lock.unlock() }
        guard let metadata = taskMetadata.removeValue(forKey: taskIdentifier) else {
            return nil
        }
        if activeTasks[metadata.id]?.taskIdentifier == taskIdentifier {
            activeTasks.removeValue(forKey: metadata.id)
        }
        let wasCancelled = cancelledIds.remove(metadata.id) != nil
        return (id: metadata.id, fallbackUrl: metadata.fallbackUrl, wasCancelled: wasCancelled)
    }

    private func parseAndValidateRequest(_ requestJson: String) throws -> NativeRequest {
        guard let data = requestJson.data(using: .utf8),
              let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            throw NativeHttpError.invalidRequest("Invalid JSON request")
        }

        let id = (json["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw NativeHttpError.invalidRequest("Missing request id")
        }

        let method = (json["method"] as? String ?? "GET").uppercased()
        guard method == "GET" || method == "POST" else {
            throw NativeHttpError.invalidRequest("Unsupported request method")
        }

        let urlString = json["url"] as? String ?? ""
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" else {
            throw NativeHttpError.invalidRequest("Only HTTPS requests are allowed")
        }

        guard let host = url.host?.lowercased(), Self.isAllowedHost(host) else {
            throw NativeHttpError.invalidRequest("Host is not allowed")
        }

        let requestedTimeoutMs = (json["timeout"] as? NSNumber)?.doubleValue ?? 0
        let timeoutSeconds: TimeInterval
        if requestedTimeoutMs > 0 {
            timeoutSeconds = min(max(requestedTimeoutMs / 1000.0, 0.001), Self.maxTimeoutSeconds)
        } else {
            timeoutSeconds = Self.defaultTimeoutSeconds
        }

        var headers: [String: String] = [:]
        if let rawHeaders = json["headers"] as? [String: Any] {
            for (key, value) in rawHeaders {
                if let strValue = value as? String {
                    headers[key] = strValue
                } else if !(value is NSNull) {
                    headers[key] = String(describing: value)
                }
            }
        }

        let body = json["data"] as? String

        return NativeRequest(
            id: id,
            method: method,
            url: url,
            headers: headers,
            body: body,
            timeoutSeconds: timeoutSeconds
        )
    }

    private static func isAllowedHost(_ host: String) -> Bool {
        return host == "tm.amap.com"
            || host == "google.com"
            || host.hasSuffix(".google.com")
            || host == "googleapis.com"
            || host.hasSuffix(".googleapis.com")
    }

    private func dispatchError(id: String, eventName: String, message: String) {
        let payload: [String: Any] = [
            "status": 0,
            "statusText": message,
            "finalUrl": "",
            "responseHeaders": "",
            "mimeType": "",
            "bodyBase64": ""
        ]
        dispatch(id: id, eventName: eventName, payload: payload)
    }

    private func dispatch(id: String, eventName: String, payload: [String: Any]) {
        guard let idLiteral = Self.jsonLiteral(id),
              let eventLiteral = Self.jsonLiteral(eventName),
              let payloadData = try? JSONSerialization.data(withJSONObject: payload, options: []),
              let payloadJson = String(data: payloadData, encoding: .utf8) else {
            return
        }

        let js = "window.IITC_NEXT_NATIVE_XHR_RESPONSE && window.IITC_NEXT_NATIVE_XHR_RESPONSE(\(idLiteral),\(eventLiteral),\(payloadJson))"
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private static func jsonLiteral(_ value: String) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func formatResponseHeaders(_ allHeaderFields: [AnyHashable: Any]) -> String {
        var result = ""
        for (key, value) in allHeaderFields {
            result += "\(key): \(value)\r\n"
        }
        return result
    }

    private static func extractMimeType(from response: HTTPURLResponse?) -> String {
        if let contentType = response?.value(forHTTPHeaderField: "Content-Type") {
            if let semicolonIndex = contentType.firstIndex(of: ";") {
                return String(contentType[..<semicolonIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return contentType.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return response?.mimeType ?? ""
    }

    private func extractRequestId(_ requestJson: String) -> String {
        guard let data = requestJson.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
              let id = json["id"] as? String else {
            return ""
        }
        return id
    }

    private struct NativeRequest {
        let id: String
        let method: String
        let url: URL
        let headers: [String: String]
        let body: String?
        let timeoutSeconds: TimeInterval
    }

    private enum NativeHttpError: LocalizedError {
        case invalidRequest(String)

        var errorDescription: String? {
            switch self {
            case .invalidRequest(let message):
                return message
            }
        }
    }
}

private final class StreamingSessionDelegate: NSObject, URLSessionDataDelegate {
    private let maxResponseBytes: Int
    private let lock = NSLock()
    private var buffers: [Int: Data] = [:]
    private var responses: [Int: URLResponse] = [:]
    private var oversizedTasks: Set<Int> = []
    var onComplete: ((Int, Data?, URLResponse?, Error?) -> Void)?

    init(maxResponseBytes: Int) {
        self.maxResponseBytes = maxResponseBytes
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let taskId = dataTask.taskIdentifier
        var isOversized = false
        lock.lock()
        responses[taskId] = response
        if response.expectedContentLength > Int64(maxResponseBytes) {
            oversizedTasks.insert(taskId)
            isOversized = true
        }
        lock.unlock()

        completionHandler(isOversized ? .cancel : .allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let taskId = dataTask.taskIdentifier
        var exceededLimit = false

        lock.lock()
        if oversizedTasks.contains(taskId) {
            lock.unlock()
            return
        }
        let currentCount = buffers[taskId]?.count ?? 0
        if currentCount + data.count > maxResponseBytes {
            oversizedTasks.insert(taskId)
            buffers.removeValue(forKey: taskId)
            exceededLimit = true
        } else {
            if buffers[taskId] == nil {
                buffers[taskId] = data
            } else {
                buffers[taskId]?.append(data)
            }
        }
        lock.unlock()

        if exceededLimit {
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let taskId = task.taskIdentifier

        lock.lock()
        let buffer = buffers.removeValue(forKey: taskId)
        let response = responses.removeValue(forKey: taskId)
        let isOversized = oversizedTasks.remove(taskId) != nil
        let callback = onComplete
        lock.unlock()

        if isOversized {
            callback?(taskId, nil, response, IITCNativeHttpClientError.responseTooLarge)
        } else {
            callback?(taskId, buffer, response, error)
        }
    }
}

private enum IITCNativeHttpClientError: LocalizedError {
    case responseTooLarge

    var errorDescription: String? {
        return "Native HTTP response is too large"
    }
}
