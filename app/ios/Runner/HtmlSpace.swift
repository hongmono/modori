import Flutter
import UIKit
import WebKit

// The iPhone port of app/macos/Runner/HtmlSpace.swift. Keep the two in step:
// same host page, bridge, content rules and navigation policy.
final class HtmlSpaceFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  init(_ messenger: FlutterBinaryMessenger) { self.messenger = messenger }
  func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments args: Any?) -> FlutterPlatformView {
    HtmlSpace(channel: FlutterMethodChannel(name: "modori/html/\(id)", binaryMessenger: messenger))
  }
}

// Only the packaged shell can bridge messages. Uploaded HTML stays in its
// opaque sandboxed srcdoc frame and never receives a hub URL or credentials.
private final class Port: NSObject, WKScriptMessageHandler {
  weak var owner: HtmlSpace?
  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    guard message.frameInfo.isMainFrame, let text = message.body as? String, text.utf16.count <= 131200 else { return }
    owner?.channel.invokeMethod("request", arguments: text)
  }
}

private final class HtmlSpace: NSObject, FlutterPlatformView, WKNavigationDelegate, WKUIDelegate {
  let channel: FlutterMethodChannel
  private let web: WKWebView
  private var host: String?

  init(channel: FlutterMethodChannel) {
    self.channel = channel
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.preferences.javaScriptCanOpenWindowsAutomatically = false
    let hideBars = """
      const style = document.createElement('style');
      style.textContent = '*{scrollbar-width:none!important}::-webkit-scrollbar{display:none!important}';
      document.documentElement.appendChild(style);
      """
    config.userContentController.addUserScript(WKUserScript(source: hideBars, injectionTime: .atDocumentEnd,
                                                           forMainFrameOnly: false, in: .defaultClient))
    // macOS and Android refuse file pickers through their delegates. iOS shows
    // its picker (and camera) without asking one, so stop it in the page.
    // The page world runs first, so the page cannot keep a copy of the original.
    let noFiles = """
      (() => {
        const show = HTMLInputElement.prototype.showPicker;
        if (show) Object.defineProperty(HTMLInputElement.prototype, 'showPicker', {configurable: false, writable: false,
          value() { if (String(this.type).toLowerCase() === 'file') throw new DOMException('blocked', 'NotAllowedError'); return show.call(this); }});
      })();
      """
    config.userContentController.addUserScript(WKUserScript(source: noFiles, injectionTime: .atDocumentStart,
                                                           forMainFrameOnly: false, in: .page))
    let noFileClicks = """
      addEventListener('click', e => { if (e.target instanceof HTMLInputElement && e.target.type === 'file') e.preventDefault(); }, true);
      """
    config.userContentController.addUserScript(WKUserScript(source: noFileClicks, injectionTime: .atDocumentStart,
                                                           forMainFrameOnly: false, in: .defaultClient))
    let port = Port()
    config.userContentController.add(port, name: "modori")
    web = WKWebView(frame: .zero, configuration: config)
    super.init()
    port.owner = self
    web.navigationDelegate = self
    web.uiDelegate = self
    // No long-press previews, menus or drag-outs of page links and images.
    web.allowsLinkPreview = false
    if #available(iOS 16.0, *) { web.isFindInteractionEnabled = false }
    // The app paints its own background and safe areas around the view.
    web.isOpaque = false
    web.backgroundColor = .clear
    web.scrollView.backgroundColor = .clear
    web.scrollView.contentInsetAdjustmentBehavior = .never
    web.scrollView.bounces = false
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "start":
        self.start(result)
      case "update":
        guard let text = call.arguments as? String else { return result(FlutterMethodNotImplemented) }
        self.web.callAsyncJavaScript("window.modoriPort.postMessage(text)", arguments: ["text": text], in: nil, in: .page) { outcome in
          if case .failure = outcome { result(Self.failure) } else { result(nil) }
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
    web.stopLoading()
    web.navigationDelegate = nil
    web.uiDelegate = nil
    web.configuration.userContentController.removeScriptMessageHandler(forName: "modori")
    web.configuration.userContentController.removeAllUserScripts()
  }

  func view() -> UIView { web }

  private static var failure: FlutterError { FlutterError(code: "html", message: "HTML을 열 수 없어요.", details: nil) }

  private func start(_ result: @escaping FlutterResult) {
    guard let file = Bundle.main.url(forResource: "space-host", withExtension: "html"),
          let host = try? String(contentsOf: file, encoding: .utf8) else { return result(Self.failure) }
    let rules = #"[{"trigger":{"url-filter":"^[a-z]+://"},"action":{"type":"block"}}]"#
    WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "modori-offline", encodedContentRuleList: rules) { [weak self] list, _ in
      guard let self, let list else { return result(Self.failure) }
      self.web.configuration.userContentController.add(list)
      self.host = host
      self.web.loadHTMLString(host, baseURL: nil)
      result(nil)
    }
  }

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
               decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    let url = action.request.url?.absoluteString
    let allowed = action.targetFrame?.isMainFrame == true ? url == "about:blank" : url == "about:srcdoc"
    decisionHandler(allowed ? .allow : .cancel)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    webView.evaluateJavaScript("""
      const pipe = new MessageChannel();
      window.modoriPort = pipe.port1;
      pipe.port1.onmessage = event => window.webkit.messageHandlers.modori.postMessage(event.data);
      window.postMessage('bind', '*', [pipe.port2]);
      """) { [weak self] _, error in
        self?.channel.invokeMethod(error == nil ? "ready" : "failed", arguments: nil)
      }
  }

  // iOS ends a page process in the background more often than macOS. Load the
  // shell again; its new "ready" makes the app send the HTML and data again.
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    guard let host else { return }
    webView.loadHTMLString(host, baseURL: nil)
  }

  func webView(_ webView: WKWebView, contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo,
               completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
    completionHandler(nil)
  }
}
