import Foundation
import UIKit
import WebKit
import Capacitor

@objc(IITCViewController)
class IITCViewController: CAPBridgeViewController, WKUIDelegate {
    private let scriptInjector = ScriptInjector()
    private var nativeInterface: IITCNativeInterface?
    private weak var capacitorUIDelegate: WKUIDelegate?
    private weak var capacitorNavigationDelegate: WKNavigationDelegate?
    private weak var popupViewController: UIViewController?
    private weak var popupWebView: WKWebView?
    private lazy var safariUserAgent: String = Self.buildSafariUserAgent()

    deinit {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "IITC_Native")
    }

    override func viewDidLoad() {
        scriptInjector.loadUserScript()
        super.viewDidLoad()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        publishSystemInsets()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        publishSystemInsets()
    }

    override func capacitorDidLoad() {
        super.capacitorDidLoad()

        // Capacitor installs its own WKUIDelegate after webView(with:) returns.
        // Replace it here so window.open creates an in-app popup instead of Safari.
        if let webView = webView {
            capacitorUIDelegate = webView.uiDelegate
            capacitorNavigationDelegate = webView.navigationDelegate
            webView.uiDelegate = self
            webView.navigationDelegate = self
            publishSystemInsets(to: webView)
        }
    }

    override func webView(with frame: CGRect, configuration: WKWebViewConfiguration) -> WKWebView {
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.allowsInlineMediaPlayback = true
        configuration.websiteDataStore = .default()
        configuration.applicationNameForUserAgent = Self.safariApplicationNameForUserAgent()

        let webView = super.webView(with: frame, configuration: configuration)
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

        let native = IITCNativeInterface(webView: webView)
        self.nativeInterface = native
        webView.configuration.userContentController.add(native, name: "IITC_Native")

        // Keep auth pages on the mobile Safari code path instead of the embedded-webview code path.
        webView.customUserAgent = safariUserAgent
        UserDefaults.standard.register(defaults: ["UserAgent": safariUserAgent])
        setNianticCookie(in: webView.configuration.websiteDataStore)

        return webView
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        if webView == self.webView,
           capacitorUIDelegate !== self,
           let handledDelegate = capacitorUIDelegate,
           handledDelegate.responds(to: #selector(webView(_:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:))) {
            handledDelegate.webView?(webView, runJavaScriptAlertPanelWithMessage: message, initiatedByFrame: frame, completionHandler: completionHandler)
            return
        }

        let alertController = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alertController.addAction(UIAlertAction(title: "Ok", style: .default) { _ in
            completionHandler()
        })
        topViewController().present(alertController, animated: true, completion: nil)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        if webView == self.webView,
           capacitorUIDelegate !== self,
           let handledDelegate = capacitorUIDelegate,
           handledDelegate.responds(to: #selector(webView(_:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:))) {
            handledDelegate.webView?(webView, runJavaScriptConfirmPanelWithMessage: message, initiatedByFrame: frame, completionHandler: completionHandler)
            return
        }

        let alertController = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alertController.addAction(UIAlertAction(title: "Cancel", style: .default) { _ in
            completionHandler(false)
        })
        alertController.addAction(UIAlertAction(title: "Ok", style: .default) { _ in
            completionHandler(true)
        })
        topViewController().present(alertController, animated: true, completion: nil)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        if webView == self.webView,
           capacitorUIDelegate !== self,
           let handledDelegate = capacitorUIDelegate,
           handledDelegate.responds(to: #selector(webView(_:runJavaScriptTextInputPanelWithPrompt:defaultText:initiatedByFrame:completionHandler:))) {
            handledDelegate.webView?(webView, runJavaScriptTextInputPanelWithPrompt: prompt, defaultText: defaultText, initiatedByFrame: frame, completionHandler: completionHandler)
            return
        }

        let alertController = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alertController.addTextField { textField in
            textField.text = defaultText
        }
        alertController.addAction(UIAlertAction(title: "Cancel", style: .default) { _ in
            completionHandler(nil)
        })
        alertController.addAction(UIAlertAction(title: "Ok", style: .default) { _ in
            completionHandler(alertController.textFields?.first?.text ?? defaultText)
        })
        topViewController().present(alertController, animated: true, completion: nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            if !IITCUrlPolicy.isWebURL(url) {
                if UIApplication.shared.canOpenURL(url) {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
                return nil
            }
            if IITCUrlPolicy.isIngressLink(url) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                return nil
            }
            let scheme = (url.scheme ?? "").lowercased()
            if scheme != "about" && !IITCUrlPolicy.shouldStayInAuthWebView(url) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                return nil
            }
            print("Creating popup webview for URL: \(url.absoluteString)")
        } else {
            print("Creating popup webview with no initial URL (about:blank)")
        }

        let previousPopup = popupViewController
        self.popupWebView = nil
        self.popupViewController = nil

        configuration.websiteDataStore = webView.configuration.websiteDataStore
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.isTextInteractionEnabled = true
        configuration.allowsInlineMediaPlayback = true
        configuration.applicationNameForUserAgent = webView.configuration.applicationNameForUserAgent
        setNianticCookie(in: configuration.websiteDataStore)

        let newPopupWebView = WKWebView(frame: .zero, configuration: configuration)
        newPopupWebView.uiDelegate = self
        newPopupWebView.navigationDelegate = self
        newPopupWebView.customUserAgent = webView.customUserAgent ?? safariUserAgent
        newPopupWebView.allowsBackForwardNavigationGestures = true
        #if DEBUG
        if #available(iOS 16.4, *) {
            newPopupWebView.isInspectable = true
        }
        #endif
        self.popupWebView = newPopupWebView

        let contentController = UIViewController()
        contentController.view.backgroundColor = .systemBackground
        contentController.navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: self,
            action: #selector(closePopupFromButton)
        )

        contentController.view.addSubview(newPopupWebView)
        newPopupWebView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            newPopupWebView.topAnchor.constraint(equalTo: contentController.view.safeAreaLayoutGuide.topAnchor),
            newPopupWebView.bottomAnchor.constraint(equalTo: contentController.view.bottomAnchor),
            newPopupWebView.leadingAnchor.constraint(equalTo: contentController.view.leadingAnchor),
            newPopupWebView.trailingAnchor.constraint(equalTo: contentController.view.trailingAnchor)
        ])

        let navController = UINavigationController(rootViewController: contentController)
        navController.modalPresentationStyle = .fullScreen
        self.popupViewController = navController

        DispatchQueue.main.async { [weak self] in
            let presentPopup = {
                guard let self = self, self.popupViewController === navController else { return }
                self.topViewController().present(navController, animated: true, completion: nil)
            }

            if let previousPopup = previousPopup, previousPopup.presentingViewController != nil {
                previousPopup.dismiss(animated: false, completion: presentPopup)
            } else {
                presentPopup()
            }
        }

        return newPopupWebView
    }

    @objc private func closePopupFromButton() {
        closePopup(animated: true)
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView == popupWebView {
            closePopup(animated: true)
        }
    }

    private func closePopup(animated: Bool) {
        popupWebView?.navigationDelegate = nil
        popupWebView?.uiDelegate = nil
        if let popupViewController = popupViewController {
            popupViewController.dismiss(animated: animated, completion: nil)
        } else {
            popupWebView?.removeFromSuperview()
        }
        popupWebView = nil
        popupViewController = nil
    }

    private func topViewController() -> UIViewController {
        var topController: UIViewController = self
        while let presented = topController.presentedViewController {
            topController = presented
        }
        return topController
    }

    private func setNianticCookie(in dataStore: WKWebsiteDataStore) {
        let cookieProperties: [HTTPCookiePropertyKey: Any] = [
            .domain: ".nianticspatial.com",
            .path: "/",
            .name: "_ncc",
            .value: "0",
            .secure: "TRUE",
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

    private func publishSystemInsets() {
        if let webView = webView {
            publishSystemInsets(to: webView)
        }
        if let popupWebView = popupWebView {
            publishSystemInsets(to: popupWebView, from: popupWebView.superview ?? popupViewController?.view)
        }
    }

    private func publishSystemInsets(to targetWebView: WKWebView, from sourceView: UIView? = nil) {
        let insets = (sourceView ?? view).safeAreaInsets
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

    private static func safariApplicationNameForUserAgent() -> String {
        let osVersion = UIDevice.current.systemVersion
        return "Version/\(osVersion) Mobile/15E148 Safari/604.1"
    }

    private static func buildSafariUserAgent() -> String {
        let osVersion = UIDevice.current.systemVersion
        let underscoreVersion = osVersion.replacingOccurrences(of: ".", with: "_")
        let deviceSection = UIDevice.current.userInterfaceIdiom == .pad
            ? "iPad; CPU OS \(underscoreVersion) like Mac OS X"
            : "iPhone; CPU iPhone OS \(underscoreVersion) like Mac OS X"
        return "Mozilla/5.0 (\(deviceSection)) AppleWebKit/605.1.15 (KHTML, like Gecko) \(safariApplicationNameForUserAgent())"
    }
}

extension IITCViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webView(_:didStartProvisionalNavigation:))) {
            handledDelegate.webView?(webView, didStartProvisionalNavigation: navigation)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webView(_:didFinish:))) {
            handledDelegate.webView?(webView, didFinish: navigation)
        }

        if webView == popupWebView {
            publishSystemInsets(to: webView, from: webView.superview ?? popupViewController?.view)
            if let url = webView.url, IITCUrlPolicy.isIntelHost(url) {
                let targetURL = IITCUrlPolicy.isIntelSignInHandler(url) ? IITCUrlPolicy.intelMapURL : url
                self.webView?.load(URLRequest(url: targetURL))
                closePopup(animated: true)
            }
            return
        }

        publishSystemInsets(to: webView)

        guard let url = webView.url else { return }

        if IITCUrlPolicy.isIntelSignInHandler(url) {
            webView.load(URLRequest(url: IITCUrlPolicy.intelMapURL))
            return
        }

        if IITCUrlPolicy.isInjectableIntelPage(url) {
            webView.evaluateJavaScript(scriptInjector.getInjectionJs(), completionHandler: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self, weak webView] in
                guard let self = self, let webView = webView else { return }
                self.publishSystemInsets(to: webView)
                if let currentUrl = webView.url, IITCUrlPolicy.isInjectableIntelPage(currentUrl) {
                    webView.evaluateJavaScript(self.scriptInjector.getInjectionJs(), completionHandler: nil)
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webView(_:didFail:withError:))) {
            handledDelegate.webView?(webView, didFail: navigation, withError: error)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webView(_:didFailProvisionalNavigation:withError:))) {
            handledDelegate.webView?(webView, didFailProvisionalNavigation: navigation, withError: error)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webViewWebContentProcessDidTerminate(_:))) {
            handledDelegate.webViewWebContentProcessDidTerminate?(webView)
        }
    }

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webView(_:didReceive:completionHandler:))) {
            handledDelegate.webView?(webView, didReceive: challenge, completionHandler: completionHandler)
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let scheme = (url.scheme ?? "").lowercased()
        let isMainFrame = navigationAction.targetFrame == nil || navigationAction.targetFrame?.isMainFrame == true
        print("Deciding policy for URL: \(url.absoluteString)")

        if !IITCUrlPolicy.isWebURL(url) {
            if isMainFrame {
                if UIApplication.shared.canOpenURL(url) {
                    print("Opening external app for scheme: \(scheme)")
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
                if webView == popupWebView {
                    closePopup(animated: true)
                }
            }
            decisionHandler(.cancel)
            return
        }

        if IITCUrlPolicy.isIngressLink(url) {
            if isMainFrame {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                if webView == popupWebView {
                    closePopup(animated: true)
                }
            }
            decisionHandler(.cancel)
            return
        }

        if webView == popupWebView {
            if let redirectedURL = IITCUrlPolicy.unwrapGoogleRedirect(url) {
                if IITCUrlPolicy.shouldStayInAuthWebView(redirectedURL) {
                    webView.load(URLRequest(url: redirectedURL))
                } else {
                    UIApplication.shared.open(redirectedURL, options: [:], completionHandler: nil)
                    closePopup(animated: true)
                }
                decisionHandler(.cancel)
                return
            }

            let method = (navigationAction.request.httpMethod ?? "GET").uppercased()
            if IITCUrlPolicy.isIntelHost(url) && method == "GET" {
                self.webView?.load(URLRequest(url: url))
                closePopup(animated: true)
                decisionHandler(.cancel)
                return
            }

            if scheme == "about" || IITCUrlPolicy.shouldStayInAuthWebView(url) {
                if navigationAction.targetFrame == nil {
                    webView.load(navigationAction.request)
                    decisionHandler(.cancel)
                    return
                }
                decisionHandler(.allow)
                return
            }

            if navigationAction.targetFrame == nil || navigationAction.targetFrame?.isMainFrame == true {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                closePopup(animated: true)
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.allow)
            return
        }

        if scheme == "about" || scheme == "data" || IITCUrlPolicy.shouldStayInAuthWebView(url) {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
            return
        }

        if navigationAction.targetFrame == nil || navigationAction.targetFrame?.isMainFrame == true {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.allow)
    }
}
