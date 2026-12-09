import Foundation
import UIKit
import WebKit
import CoreLocation

@objc(IITCNativeInterface)
class IITCNativeInterface: NSObject, WKScriptMessageHandler, CLLocationManagerDelegate {
    private static let geolocationPermissionDenied = 1
    private static let geolocationPositionUnavailable = 2

    private weak var webView: WKWebView?
    private let locationManager = CLLocationManager()
    private let nativeHttpClient: IITCNativeHttpClient
    private var pendingLocationRequest = false

    init(webView: WKWebView) {
        self.webView = webView
        self.nativeHttpClient = IITCNativeHttpClient(webView: webView)
        super.init()
        self.locationManager.delegate = self
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let command = body["command"] as? String else { return }

        switch command {
        case "log":
            #if DEBUG
            if let msg = body["msg"] as? String {
                print("IITC-Next JS Log: \(msg)")
            }
            #endif
        case "getCurrentPosition":
            getCurrentPosition()
        case "saveFile":
            if let content = body["content"] as? String,
               let filename = body["filename"] as? String,
               let mimeType = body["mimeType"] as? String {
                saveFile(content: content, filename: filename, mimeType: mimeType)
            }
        case "xmlHttpRequest":
            if let requestJson = body["request"] as? String {
                nativeHttpClient.request(requestJson)
            }
        case "abortXmlHttpRequest":
            if let id = body["id"] as? String {
                nativeHttpClient.abort(id: id)
            }
        default:
            break
        }
    }

    private func getCurrentPosition() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            pendingLocationRequest = true
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            pendingLocationRequest = false
            locationManager.startUpdatingLocation()
        case .denied, .restricted:
            pendingLocationRequest = false
            sendLocationErrorToJs(
                code: Self.geolocationPermissionDenied,
                message: "Location permission was denied. Enable location access in iOS Settings."
            )
        @unknown default:
            pendingLocationRequest = false
            sendLocationErrorToJs(
                code: Self.geolocationPermissionDenied,
                message: "Location permission was denied. Enable location access in iOS Settings."
            )
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard pendingLocationRequest else { return }

        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            pendingLocationRequest = false
            manager.startUpdatingLocation()
        case .denied, .restricted:
            pendingLocationRequest = false
            sendLocationErrorToJs(
                code: Self.geolocationPermissionDenied,
                message: "Location permission was denied. Enable location access in iOS Settings."
            )
        case .notDetermined:
            break
        @unknown default:
            pendingLocationRequest = false
            sendLocationErrorToJs(
                code: Self.geolocationPermissionDenied,
                message: "Location permission was denied. Enable location access in iOS Settings."
            )
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        locationManager.stopUpdatingLocation()

        let js = "if (window.onIOSLocation) window.onIOSLocation(\(location.coordinate.latitude), \(location.coordinate.longitude), \(location.horizontalAccuracy))"
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        locationManager.stopUpdatingLocation()
        #if DEBUG
        print("IITC-Next: Location error: \(error)")
        #endif

        let nsError = error as NSError
        let code = (nsError.domain == kCLErrorDomain && nsError.code == CLError.denied.rawValue)
            ? Self.geolocationPermissionDenied
            : Self.geolocationPositionUnavailable
        sendLocationErrorToJs(code: code, message: error.localizedDescription)
    }

    private func sendLocationErrorToJs(code: Int, message: String) {
        let messageLiteral: String
        if let data = try? JSONSerialization.data(withJSONObject: message, options: [.fragmentsAllowed]),
           let encoded = String(data: data, encoding: .utf8) {
            messageLiteral = encoded
        } else {
            messageLiteral = "\"Unable to get current location\""
        }

        let js = "if (window.onIOSLocationError) window.onIOSLocationError(\(code), \(messageLiteral))"
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func saveFile(content: String, filename: String, mimeType: String) {
        DispatchQueue.main.async { [weak self] in
            guard let webView = self?.webView else { return }
            let safeFilename = Self.safeExportFileName(filename)
            let tempDir = FileManager.default.temporaryDirectory
            let fileURL = tempDir.appendingPathComponent(safeFilename)

            do {
                try content.write(to: fileURL, atomically: true, encoding: .utf8)

                let activityViewController = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)

                if let popoverController = activityViewController.popoverPresentationController {
                    popoverController.sourceView = webView
                    popoverController.sourceRect = CGRect(x: webView.bounds.midX, y: webView.bounds.midY, width: 0, height: 0)
                    popoverController.permittedArrowDirections = []
                }

                Self.topmostViewController()?.present(activityViewController, animated: true, completion: nil)
            } catch {
                #if DEBUG
                print("IITC-Next: Error saving file: \(error)")
                #endif
            }
        }
    }

    private static func safeExportFileName(_ filename: String) -> String {
        let trimmed = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "iitc-next-export" }

        let lastComponent = URL(fileURLWithPath: trimmed).lastPathComponent
        if lastComponent.isEmpty || lastComponent == "." || lastComponent == ".." || lastComponent == "/" {
            return "iitc-next-export"
        }
        return lastComponent
    }

    private static func topmostViewController() -> UIViewController? {
        let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = windowScenes.first(where: { $0.activationState == .foregroundActive })
            ?? windowScenes.first(where: { $0.activationState == .foregroundInactive })
            ?? windowScenes.first

        guard let window = activeScene?.windows.first(where: { $0.isKeyWindow }) ?? activeScene?.windows.first,
              var topController = window.rootViewController else {
            return nil
        }

        while let presented = topController.presentedViewController {
            topController = presented
        }
        return topController
    }
}
