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
    private var cancelledIds: Set<String> = []

    init(webView: WKWebView) {
        self.webView = webView
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: configuration)
    }

    func request(_ requestJson: String) {
        let parsedRequest: NativeRequest
        do {
            parsedRequest = try parseAndValidateRequest(requestJson)
        } catch {
            print("IITCNativeHttpClient: Rejected native HTTP request: \(error.localizedDescription)")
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

        let requestId = parsedRequest.id
        let task = session.dataTask(with: urlRequest) { [weak self] data, response, error in
            guard let self = self else { return }

            let wasCancelled = self.finishTask(id: requestId)
            if wasCancelled {
                return
            }

            if let error = error as NSError? {
                if error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled {
                    return
                }
                let eventName = (error.domain == NSURLErrorDomain && error.code == NSURLErrorTimedOut) ? "timeout" : "error"
                self.dispatchError(id: requestId, eventName: eventName, message: error.localizedDescription)
                return
            }

            let responseData = data ?? Data()
            if responseData.count > Self.maxResponseBytes {
                self.dispatchError(id: requestId, eventName: "error", message: "Native HTTP response is too large")
                return
            }

            let httpResponse = response as? HTTPURLResponse
            let status = httpResponse?.statusCode ?? 0
            let statusText = httpResponse.map { HTTPURLResponse.localizedString(forStatusCode: $0.statusCode) } ?? ""
            let finalUrl = response?.url?.absoluteString ?? parsedRequest.url.absoluteString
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
            self.dispatch(id: requestId, eventName: "load", payload: payload)
        }

        registerTask(task, id: requestId)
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

    private func registerTask(_ task: URLSessionDataTask, id: String) {
        lock.lock()
        cancelledIds.remove(id)
        activeTasks[id] = task
        lock.unlock()
    }

    private func finishTask(id: String) -> Bool {
        lock.lock()
        activeTasks.removeValue(forKey: id)
        let wasCancelled = cancelledIds.remove(id) != nil
        lock.unlock()
        return wasCancelled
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
