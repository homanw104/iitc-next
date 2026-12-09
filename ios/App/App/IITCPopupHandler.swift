import Foundation
import UIKit
import WebKit

final class IITCPopupHandler: NSObject {
    private weak var popupViewController: UIViewController?
    private weak var popupWebView: WKWebView?

    func isPopupWebView(_ webView: WKWebView) -> Bool {
        return webView == popupWebView
    }

    func createPopupWebView(
        from parentWebView: WKWebView,
        configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        fallbackUserAgent: String,
        presentingFrom hostViewController: UIViewController,
        uiDelegate: WKUIDelegate,
        navigationDelegate: WKNavigationDelegate
    ) -> WKWebView? {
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
            #if DEBUG
            print("Creating popup webview for URL: \(url.absoluteString)")
            #endif
        } else {
            #if DEBUG
            print("Creating popup webview with no initial URL (about:blank)")
            #endif
        }

        let previousPopup = popupViewController
        popupWebView?.navigationDelegate = nil
        popupWebView?.uiDelegate = nil
        popupWebView = nil
        popupViewController = nil

        IITCWebViewSettings.configurePopupWebViewConfiguration(configuration, from: parentWebView)

        let newPopupWebView = WKWebView(frame: .zero, configuration: configuration)
        newPopupWebView.uiDelegate = uiDelegate
        newPopupWebView.navigationDelegate = navigationDelegate
        IITCWebViewSettings.configurePopupWebView(newPopupWebView, from: parentWebView, fallbackUserAgent: fallbackUserAgent)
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

        DispatchQueue.main.async { [weak self, weak hostViewController] in
            let presentPopup = {
                guard let self = self,
                      let hostViewController = hostViewController,
                      self.popupViewController === navController else { return }
                self.topViewController(from: hostViewController).present(navController, animated: true, completion: nil)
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

    func closePopup(animated: Bool) {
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

    func publishInsets() {
        guard let popupWebView = popupWebView,
              let sourceView = popupWebView.superview ?? popupViewController?.view else { return }
        IITCWebViewSettings.publishSystemInsets(to: popupWebView, from: sourceView)
    }

    func handleDidFinish(in popupWebView: WKWebView, mainWebView: WKWebView?) {
        if let sourceView = popupWebView.superview ?? popupViewController?.view {
            IITCWebViewSettings.publishSystemInsets(to: popupWebView, from: sourceView)
        }
        if let url = popupWebView.url, IITCUrlPolicy.isIntelHost(url) {
            let targetURL = IITCUrlPolicy.isIntelSignInHandler(url) ? IITCUrlPolicy.intelMapURL : url
            mainWebView?.load(URLRequest(url: targetURL))
            closePopup(animated: true)
        }
    }

    func decidePolicy(
        for navigationAction: WKNavigationAction,
        in popupWebView: WKWebView,
        mainWebView: WKWebView?,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        if let redirectedURL = IITCUrlPolicy.unwrapGoogleRedirect(url) {
            if IITCUrlPolicy.shouldStayInAuthWebView(redirectedURL) {
                popupWebView.load(URLRequest(url: redirectedURL))
            } else {
                UIApplication.shared.open(redirectedURL, options: [:], completionHandler: nil)
                closePopup(animated: true)
            }
            decisionHandler(.cancel)
            return
        }

        let method = (navigationAction.request.httpMethod ?? "GET").uppercased()
        if IITCUrlPolicy.isIntelHost(url) && method == "GET" {
            mainWebView?.load(URLRequest(url: url))
            closePopup(animated: true)
            decisionHandler(.cancel)
            return
        }

        let scheme = (url.scheme ?? "").lowercased()
        if scheme == "about" || IITCUrlPolicy.shouldStayInAuthWebView(url) {
            if navigationAction.targetFrame == nil {
                popupWebView.load(navigationAction.request)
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
    }

    func topViewController(from root: UIViewController) -> UIViewController {
        var topController: UIViewController = root
        while let presented = topController.presentedViewController {
            topController = presented
        }
        return topController
    }
}
