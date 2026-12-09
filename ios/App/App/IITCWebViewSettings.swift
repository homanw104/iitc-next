import Foundation
import UIKit
import WebKit

enum IITCWebViewSettings {
    static func safariApplicationNameForUserAgent() -> String {
        let osVersion = UIDevice.current.systemVersion
        return "Version/\(osVersion) Mobile/15E148 Safari/604.1"
    }

    static func buildSafariUserAgent() -> String {
        let osVersion = UIDevice.current.systemVersion
        let underscoreVersion = osVersion.replacingOccurrences(of: ".", with: "_")
        let deviceSection = UIDevice.current.userInterfaceIdiom == .pad
            ? "iPad; CPU OS \(underscoreVersion) like Mac OS X"
            : "iPhone; CPU iPhone OS \(underscoreVersion) like Mac OS X"
        return "Mozilla/5.0 (\(deviceSection)) AppleWebKit/605.1.15 (KHTML, like Gecko) \(safariApplicationNameForUserAgent())"
    }

    static func configureNianticCookies(in dataStore: WKWebsiteDataStore) {
        let cookieProperties: [HTTPCookiePropertyKey: Any] = [
            .domain: ".nianticspatial.com",
            .path: "/",
            .name: "_ncc",
            .value: "0",
            .secure: true,
            .expires: Date(timeIntervalSinceNow: 31536000)
        ]

        if let cookie = HTTPCookie(properties: cookieProperties) {
            dataStore.httpCookieStore.setCookie(cookie, completionHandler: nil)
        }

        var nianticLabsProperties = cookieProperties
        nianticLabsProperties[.domain] = ".nianticlabs.com"
        if let cookie = HTTPCookie(properties: nianticLabsProperties) {
            dataStore.httpCookieStore.setCookie(cookie, completionHandler: nil)
        }
    }

    static func configureMainWebViewConfiguration(_ configuration: WKWebViewConfiguration) {
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.allowsInlineMediaPlayback = true
        configuration.websiteDataStore = .default()
        configuration.applicationNameForUserAgent = safariApplicationNameForUserAgent()
    }

    static func configureMainWebView(_ webView: WKWebView, userAgent: String) {
        webView.allowsBackForwardNavigationGestures = true
        #if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        #endif

        let interceptorScript = WKUserScript(source: """
            (function() {
                if (window.IITC_POPUP_INTERCEPTOR_INJECTED) return;
                window.IITC_POPUP_INTERCEPTOR_INJECTED = true;

                var originalOpen = window.open;
                window.open = function(url, target, features) {
                    console.log("window.open called for: " + url + " target: " + target);
                    var result = originalOpen.apply(this, arguments);

                    if (result === null && (url === '' || url === 'about:blank' || (url && url.indexOf('google.com') !== -1))) {
                        console.log("window.open returned null for Google-related URL, possible block.");
                    }
                    return result;
                };

                window.open.toString = function() { return "function open() { [native code] }"; };
            })();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        webView.configuration.userContentController.addUserScript(interceptorScript)

        // Keep auth pages on the mobile Safari code path instead of the embedded-webview code path.
        webView.customUserAgent = userAgent
        configureNianticCookies(in: webView.configuration.websiteDataStore)
    }

    static func configurePopupWebViewConfiguration(_ configuration: WKWebViewConfiguration, from parentWebView: WKWebView) {
        configuration.websiteDataStore = parentWebView.configuration.websiteDataStore
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.isTextInteractionEnabled = true
        configuration.allowsInlineMediaPlayback = true
        configuration.applicationNameForUserAgent = parentWebView.configuration.applicationNameForUserAgent
        configureNianticCookies(in: configuration.websiteDataStore)
    }

    static func configurePopupWebView(_ popupWebView: WKWebView, from parentWebView: WKWebView, fallbackUserAgent: String) {
        popupWebView.customUserAgent = parentWebView.customUserAgent ?? fallbackUserAgent
        popupWebView.allowsBackForwardNavigationGestures = true
        #if DEBUG
        if #available(iOS 16.4, *) {
            popupWebView.isInspectable = true
        }
        #endif
    }

    static func publishSystemInsets(to targetWebView: WKWebView, from sourceView: UIView) {
        let insets = sourceView.safeAreaInsets
        let script = """
            document.documentElement.style.setProperty('--iitc-system-top-inset', '\(Int(round(insets.top)))px');
            document.documentElement.style.setProperty('--iitc-system-right-inset', '\(Int(round(insets.right)))px');
            document.documentElement.style.setProperty('--iitc-system-bottom-inset', '\(Int(round(insets.bottom)))px');
            document.documentElement.style.setProperty('--iitc-system-left-inset', '\(Int(round(insets.left)))px');
        """
        DispatchQueue.main.async {
            targetWebView.evaluateJavaScript(script, completionHandler: nil)
        }
    }
}
