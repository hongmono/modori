import Cocoa
import FlutterMacOS
import WebKit

final class HtmlSpaceFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  init(_ messenger: FlutterBinaryMessenger) { self.messenger = messenger }
  func create(withViewIdentifier id: Int64, arguments args: Any?) -> NSView {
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

private final class HtmlSpace: WKWebView, WKNavigationDelegate, WKUIDelegate {
  let channel: FlutterMethodChannel
  // A document over the conversation closes with Escape. A space keeps the key for its page.
  private var escapes = false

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
    let port = Port()
    config.userContentController.add(port, name: "modori")
    super.init(frame: .zero, configuration: config)
    port.owner = self
    navigationDelegate = self
    uiDelegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "start":
        self.escapes = (call.arguments as? [String: Any])?["escape"] as? Bool ?? false
        self.start(result)
      case "update":
        guard let text = call.arguments as? String else { return result(FlutterMethodNotImplemented) }
        self.callAsyncJavaScript("window.modoriPort.postMessage(text)", arguments: ["text": text], in: nil, in: .page) { outcome in
          if case .failure = outcome { result(Self.failure) } else { result(nil) }
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  required init?(coder: NSCoder) { fatalError() }
  deinit {
    channel.setMethodCallHandler(nil)
    stopLoading()
    configuration.userContentController.removeScriptMessageHandler(forName: "modori")
    configuration.userContentController.removeAllUserScripts()
  }
  private static var failure: FlutterError { FlutterError(code: "html", message: "HTML을 열 수 없어요.", details: nil) }

  override func keyDown(with event: NSEvent) {
    guard escapes, event.keyCode == 53 else { return super.keyDown(with: event) }
    if !event.isARepeat { channel.invokeMethod("escape", arguments: nil) }
  }

  private func start(_ result: @escaping FlutterResult) {
    guard let file = Bundle.main.url(forResource: "space-host", withExtension: "html"),
          let host = try? String(contentsOf: file, encoding: .utf8) else { return result(Self.failure) }
    let rules = #"[{"trigger":{"url-filter":"^[a-z]+://"},"action":{"type":"block"}}]"#
    WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "modori-offline", encodedContentRuleList: rules) { [weak self] list, _ in
      guard let self, let list else { return result(Self.failure) }
      self.configuration.userContentController.add(list)
      self.loadHTMLString(host, baseURL: nil)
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
    evaluateJavaScript("""
      const pipe = new MessageChannel();
      window.modoriPort = pipe.port1;
      pipe.port1.onmessage = event => window.webkit.messageHandlers.modori.postMessage(event.data);
      window.postMessage('bind', '*', [pipe.port2]);
      """) { [weak self] _, error in
        self?.channel.invokeMethod(error == nil ? "ready" : "failed", arguments: nil)
      }
  }

  func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
               initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
    completionHandler(nil)
  }
}
