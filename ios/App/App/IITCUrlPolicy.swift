import Foundation

enum IITCUrlPolicy {
    static let intelMapURL = URL(string: "https://intel.ingress.com/intel")!

    private static let intelHost = "intel.ingress.com"
    private static let ingressLinkHost = "link.ingress.com"
    private static let googleHostnameRegex = try? NSRegularExpression(
        pattern: #"(^|\.)google(\.com|\.co)?\.\w+$"#,
        options: []
    )

    static func isWebURL(_ url: URL) -> Bool {
        let scheme = (url.scheme ?? "").lowercased()
        return scheme == "http" || scheme == "https" || scheme == "about" || scheme == "data" || scheme == "blob"
    }

    static func isIntelHost(_ url: URL) -> Bool {
        return normalizedHost(url) == intelHost
    }

    static func isIngressLink(_ url: URL) -> Bool {
        return normalizedHost(url) == ingressLinkHost
    }

    static func isIntelSignInHandler(_ url: URL) -> Bool {
        return isIntelHost(url) && url.path.hasPrefix("/signinhandler")
    }

    static func isInjectableIntelPage(_ url: URL) -> Bool {
        guard isIntelHost(url) else { return false }
        let path = url.path
        return !path.hasPrefix("/login") && !path.hasPrefix("/signinhandler")
    }

    static func shouldStayInAuthWebView(_ url: URL) -> Bool {
        guard let host = normalizedHost(url) else { return false }

        return isIntelHost(url)
            || isGoogleHost(host)
            || host == "login.ingress.com"
            || host == "googleusercontent.com"
            || host.hasSuffix(".googleusercontent.com")
            || host == "gstatic.com"
            || host.hasSuffix(".gstatic.com")
            || host == "googleapis.com"
            || host.hasSuffix(".googleapis.com")
            || host == "appleid.apple.com"
            || host == "idmsa.apple.com"
            || host == "nianticspatial.com"
            || host.hasSuffix(".nianticspatial.com")
            || host == "nianticlabs.com"
            || host.hasSuffix(".nianticlabs.com")
    }

    static func unwrapGoogleRedirect(_ url: URL) -> URL? {
        guard let host = normalizedHost(url), isGoogleHost(host), url.path == "/url" else {
            return nil
        }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let target = components.queryItems?.first(where: { $0.name == "q" })?.value,
              let targetURL = URL(string: target) else {
            return nil
        }
        return targetURL
    }

    private static func isGoogleHost(_ host: String) -> Bool {
        if let regex = googleHostnameRegex {
            let range = NSRange(location: 0, length: host.utf16.count)
            if regex.firstMatch(in: host, options: [], range: range) != nil {
                return true
            }
        }
        return host == "youtube.com"
            || host.hasSuffix(".youtube.com")
            || host == "googleusercontent.com"
            || host.hasSuffix(".googleusercontent.com")
    }

    private static func normalizedHost(_ url: URL) -> String? {
        return url.host?.lowercased()
    }
}
