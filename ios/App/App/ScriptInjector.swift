import Foundation

class ScriptInjector {
    private let defaultCesiumBaseUrl = "https://cdn.jsdelivr.net/npm/cesium@1.148.1/Build/Cesium/"
    private var scriptVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    private var scriptName = "iitc-next"

    private var requireUrls: [String] = []
    private var resourceUrls: [(name: String, url: String)] = []
    private var userScript: String?

    func loadUserScript() {
        if let path = Bundle.main.path(forResource: "public/iitc-next.user", ofType: "js") {
            do {
                let loaded = try String(contentsOfFile: path, encoding: .utf8)
                userScript = loaded
                parseMetadata(script: loaded)
                return
            } catch {
                #if DEBUG
                print("IITC-Next: Error loading userscript: \(error)")
                #endif
            }
        }

        // Fallback for Capacitor's public folder structure
        let alternatePath = "\(Bundle.main.bundlePath)/public/iitc-next.user.js"
        do {
            let loaded = try String(contentsOfFile: alternatePath, encoding: .utf8)
            userScript = loaded
            parseMetadata(script: loaded)
        } catch {
            #if DEBUG
            print("IITC-Next: Error loading userscript from alternate path: \(error)")
            #endif
        }
    }

    private func parseMetadata(script: String) {
        requireUrls.removeAll()
        resourceUrls.removeAll()

        let blockPattern = try? NSRegularExpression(pattern: "// ==UserScript==[\\s\\S]*?// ==/UserScript==", options: [])
        guard let match = blockPattern?.firstMatch(in: script, options: [], range: NSRange(location: 0, length: script.utf16.count)) else {
            return
        }
        let metadata = (script as NSString).substring(with: match.range)

        if let name = findTagValue(metadata: metadata, tag: "@name") {
            scriptName = name
        }
        if let version = findTagValue(metadata: metadata, tag: "@version") {
            scriptVersion = version
        }

        collectRequires(metadata: metadata)
        collectResources(metadata: metadata)
    }

    private func findTagValue(metadata: String, tag: String) -> String? {
        let pattern = "//\\s+" + NSRegularExpression.escapedPattern(for: tag) + "\\s+(.*)"
        let regex = try? NSRegularExpression(pattern: pattern, options: [])
        if let match = regex?.firstMatch(in: metadata, options: [], range: NSRange(location: 0, length: metadata.utf16.count)) {
            return (metadata as NSString).substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private func collectRequires(metadata: String) {
        let regex = try? NSRegularExpression(pattern: "//\\s+@require\\s+(\\S+)", options: [])
        let nsMetadata = metadata as NSString
        let matches = regex?.matches(in: metadata, options: [], range: NSRange(location: 0, length: metadata.utf16.count)) ?? []
        for match in matches {
            let value = nsMetadata.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                requireUrls.append(value)
            }
        }
    }

    private func collectResources(metadata: String) {
        let regex = try? NSRegularExpression(pattern: "//\\s+@resource\\s+(\\S+)\\s+(\\S+)", options: [])
        let nsMetadata = metadata as NSString
        let matches = regex?.matches(in: metadata, options: [], range: NSRange(location: 0, length: metadata.utf16.count)) ?? []
        for match in matches {
            let name = nsMetadata.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            let url = nsMetadata.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty && !url.isEmpty {
                resourceUrls.append((name: name, url: url))
            }
        }
    }

    private func findCesiumBaseUrl() -> String {
        for requireUrl in requireUrls {
            if let range = requireUrl.range(of: "/Cesium.js", options: .backwards) {
                return String(requireUrl[..<range.lowerBound]) + "/"
            }
        }
        return defaultCesiumBaseUrl
    }

    private func jsStringLiteral(_ value: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
           let literal = String(data: data, encoding: .utf8) {
            return literal
        }
        return "\"\""
    }

    private func toJsonArray(_ values: [String]) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: values, options: []),
           let json = String(data: data, encoding: .utf8) {
            return json
        }
        return "[]"
    }

    private func toJsonObject(_ values: [(name: String, url: String)]) -> String {
        let entries = values.map { "\(jsStringLiteral($0.name)):\(jsStringLiteral($0.url))" }
        return "{\(entries.joined(separator: ","))}"
    }

    private func getNativeXmlHttpRequestShimJs() -> String {
        // The bundled userscript snapshots GM_xmlhttpRequest during module startup, so install this before injecting it.
        return """
          function installNativeXmlHttpRequest() {
            if (!window.IITC_Native || typeof window.IITC_Native.xmlHttpRequest !== 'function') return;
            var nextNativeXhrId = 1;
            var nativeXhrCallbacks = {};
            function getHeadersObject(headers) {
              var result = {};
              if (!headers || typeof headers !== 'object') return result;
              Object.keys(headers).forEach(function(key) {
                var value = headers[key];
                if (value != null) result[key] = String(value);
              });
              return result;
            }
            function base64ToBytes(base64) {
              var binary = window.atob(base64 || '');
              var bytes = new Uint8Array(binary.length);
              for (var i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
              return bytes;
            }
            function bytesToText(bytes) {
              if (window.TextDecoder) return new TextDecoder('utf-8').decode(bytes);
              var text = '';
              for (var i = 0; i < bytes.length; i++) text += String.fromCharCode(bytes[i]);
              return text;
            }
            function createResponse(details, payload) {
              var bytes = base64ToBytes(payload.bodyBase64);
              var responseType = String(details.responseType || '').toLowerCase();
              var responseText = responseType === 'blob' || responseType === 'arraybuffer' ? '' : bytesToText(bytes);
              var response = responseText;
              if (responseType === 'blob') response = new Blob([bytes], { type: payload.mimeType || '' });
              if (responseType === 'arraybuffer') response = bytes.buffer;
              if (responseType === 'json') response = responseText ? JSON.parse(responseText) : null;
              return {
                finalUrl: payload.finalUrl || details.url || '',
                readyState: 4,
                response: response,
                responseHeaders: payload.responseHeaders || '',
                responseText: responseText,
                status: payload.status || 0,
                statusText: payload.statusText || ''
              };
            }
            window.IITC_NEXT_NATIVE_XHR_RESPONSE = function(id, eventName, payload) {
              var details = nativeXhrCallbacks[id];
              if (!details) return;
              delete nativeXhrCallbacks[id];
              try {
                var response = createResponse(details, payload || {});
                if (eventName === 'load' && typeof details.onload === 'function') details.onload(response);
                if (eventName === 'timeout' && typeof details.ontimeout === 'function') details.ontimeout(response);
                if (eventName === 'error' && typeof details.onerror === 'function') details.onerror(response);
              } catch (e) {
                if (typeof details.onerror === 'function') details.onerror({ status: 0, statusText: String(e), responseText: '' });
              }
            };
            window.GM_xmlhttpRequest = window.GM_xmlhttpRequest || function(details) {
              details = details || {};
              var id = 'native-xhr-' + (nextNativeXhrId++);
              nativeXhrCallbacks[id] = details;
              try {
                window.IITC_Native.xmlHttpRequest(JSON.stringify({
                  id: id,
                  method: details.method || 'GET',
                  url: String(details.url || ''),
                  responseType: details.responseType || '',
                  timeout: Number(details.timeout) || 0,
                  headers: getHeadersObject(details.headers),
                  data: typeof details.data === 'string' ? details.data : undefined
                }));
              } catch (e) {
                delete nativeXhrCallbacks[id];
                window.setTimeout(function() {
                  if (typeof details.onerror === 'function') details.onerror({ status: 0, statusText: String(e), responseText: '' });
                }, 0);
              }
              return {
                abort: function() {
                  if (!nativeXhrCallbacks[id]) return;
                  delete nativeXhrCallbacks[id];
                  try { window.IITC_Native.abortXmlHttpRequest(id); } catch (e) {}
                  if (typeof details.onabort === 'function') details.onabort({ status: 0, statusText: 'abort', responseText: '' });
                }
              };
            };
            window.GM = window.GM || {};
            window.GM.xmlHttpRequest = window.GM.xmlHttpRequest || window.GM_xmlhttpRequest;
          }
          installNativeXmlHttpRequest();
        """
    }

    func getInjectionJs() -> String {
        guard let script = userScript else { return "" }

        let requireUrlsLiteral = toJsonArray(requireUrls)
        let resourceUrlsLiteral = toJsonObject(resourceUrls)
        let cesiumBaseUrlLiteral = jsStringLiteral(findCesiumBaseUrl())
        let scriptNameLiteral = jsStringLiteral(scriptName)
        let scriptVersionLiteral = jsStringLiteral(scriptVersion)
        let scriptLiteral = jsStringLiteral(script)

        return """
        (function() {
          try {
            if (window.IITC_NEXT_INJECTED) return;
            if (window.IITC_NEXT_INJECTING) return;
            window.IITC_NEXT_INJECTING = true;
            window.unsafeWindow = window;

            window.IITC_Native = window.IITC_Native || {};
            window.navigator.geolocation.getCurrentPosition = function(success, error) {
              window.onIOSLocation = function(lat, lng, acc) {
                success({ coords: { latitude: lat, longitude: lng, accuracy: acc }, timestamp: Date.now() });
              };
              window.onIOSLocationError = function(code, message) {
                if (typeof error === 'function') {
                  error({ code: code, message: message });
                } else {
                  console.warn('IITC-Next: location unavailable:', message);
                }
              };
              window.webkit.messageHandlers.IITC_Native.postMessage({ command: 'getCurrentPosition' });
            };
            window.IITC_Native.saveFile = function(content, filename, mimeType) {
              window.webkit.messageHandlers.IITC_Native.postMessage({
                command: 'saveFile',
                content: content,
                filename: filename,
                mimeType: mimeType
              });
            };
            window.IITC_Native.xmlHttpRequest = function(requestJson) {
              window.webkit.messageHandlers.IITC_Native.postMessage({
                command: 'xmlHttpRequest',
                request: requestJson
              });
            };
            window.IITC_Native.abortXmlHttpRequest = function(id) {
              window.webkit.messageHandlers.IITC_Native.postMessage({
                command: 'abortXmlHttpRequest',
                id: id
              });
            };

            \(getNativeXmlHttpRequestShimJs())

            var resources = \(resourceUrlsLiteral);
            var head = document.head || document.documentElement;
            window.CESIUM_BASE_URL = \(cesiumBaseUrlLiteral);
            window.GM_info = { script: { name: \(scriptNameLiteral), version: \(scriptVersionLiteral) } };
            window.GM_addStyle = window.GM_addStyle || function(css) {
              var style = document.createElement('style');
              style.type = 'text/css';
              style.textContent = css || '';
              head.appendChild(style);
              return style;
            };
            window.GM_getResourceText = window.GM_getResourceText || function() { return ''; };
            window.GM_setValue = window.GM_setValue || function(key, value) {
              localStorage.setItem('GM_' + key, JSON.stringify(value));
            };
            window.GM_getValue = window.GM_getValue || function(key, defaultValue) {
              var val = localStorage.getItem('GM_' + key);
              if (val === null) return defaultValue;
              try { return JSON.parse(val); } catch (e) { return val; }
            };
            window.GM_deleteValue = window.GM_deleteValue || function(key) {
              localStorage.removeItem('GM_' + key);
            };
            window.GM_listValues = window.GM_listValues || function() {
              return Object.keys(localStorage)
                .filter(function(k) { return k.indexOf('GM_') === 0; })
                .map(function(k) { return k.substring(3); });
            };
            window.GM_setClipboard = window.GM_setClipboard || function(text) {
              var el = document.createElement('textarea');
              el.value = text;
              document.body.appendChild(el);
              el.select();
              document.execCommand('copy');
              document.body.removeChild(el);
            };
            Object.keys(resources).forEach(function(name) {
              var url = resources[name];
              if (/\\.css(?:[?#].*)?$/i.test(url)) {
                var link = document.createElement('link');
                link.rel = 'stylesheet';
                link.href = url;
                link.setAttribute('data-iitc-next-resource', name);
                head.appendChild(link);
              }
            });

            var requires = \(requireUrlsLiteral);
            function fail(message, detail) {
              window.IITC_NEXT_INJECTING = false;
              console.error(message, detail || '');
            }
            function addScript(src, cb) {
              var s = document.createElement('script');
              var done = false;
              var timeout = window.setTimeout(function() {
                if (done) return;
                done = true;
                fail('IITC-Next: Timed out loading dependency:', src);
              }, 15000);
              s.type = 'text/javascript';
              s.src = src;
              s.onload = function() {
                if (done) return;
                done = true;
                window.clearTimeout(timeout);
                if (cb) cb();
              };
              s.onerror = function() {
                if (done) return;
                done = true;
                window.clearTimeout(timeout);
                fail('IITC-Next: Failed to load dependency:', src);
              };
              head.appendChild(s);
            }
            function injectUserScript() {
              var s = document.createElement('script');
              s.type = 'text/javascript';
              s.textContent = \(scriptLiteral);
              head.appendChild(s);
              window.IITC_NEXT_INJECTED = true;
              window.IITC_NEXT_INJECTING = false;
            }
            function loadRequire(index) {
              if (index >= requires.length) { injectUserScript(); return; }
              addScript(requires[index], function() { loadRequire(index + 1); });
            }
            loadRequire(0);
          } catch (e) {
            window.IITC_NEXT_INJECTING = false;
            console.error('IITC-Next injection error:', e);
          }
        })();
        """
    }
}
