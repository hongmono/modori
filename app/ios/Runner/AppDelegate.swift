import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    for name in ["modori/alerts", "modori/composer"] {
      FlutterMethodChannel(name: name, binaryMessenger: messenger).setMethodCallHandler(handleShare)
    }
    // Flutter reports increased contrast on iOS, but not reduced transparency.
    let surface = FlutterMethodChannel(name: "modori/surface", binaryMessenger: messenger)
    surface.setMethodCallHandler { call, result in
      call.method == "opaque" ? result(UIAccessibility.isReduceTransparencyEnabled) : result(FlutterMethodNotImplemented)
    }
    NotificationCenter.default.addObserver(
      forName: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil, queue: .main
    ) { _ in
      surface.invokeMethod("opaque", arguments: UIAccessibility.isReduceTransparencyEnabled)
    }
  }

  // Both files and text use the system activity sheet. iPad requires a popover anchor.
  private func handleShare(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let files = FileManager.default
    let shareDir = files.temporaryDirectory.appendingPathComponent("ModoriShares", isDirectory: true)
    let item: Any
    var temporary: URL?
    switch call.method {
    case "newShare":
      do {
        try files.createDirectory(at: shareDir, withIntermediateDirectories: true)
        let ext = UTType(mimeType: args?["type"] as? String ?? "")?.preferredFilenameExtension ?? "bin"
        result(shareDir.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext).path)
      } catch {
        result(FlutterError(code: "share", message: "Cannot prepare file", details: nil))
      }
      return
    case "share":
      guard let text = args?["text"] as? String else { result(FlutterMethodNotImplemented); return }
      item = text
    case "open", "shareImage":
      guard let path = args?["path"] as? String else { result(FlutterMethodNotImplemented); return }
      let url = URL(fileURLWithPath: path)
      item = url
      if url.deletingLastPathComponent().standardizedFileURL == shareDir.standardizedFileURL {
        temporary = url
      }
    default:
      result(FlutterMethodNotImplemented)
      return
    }
    guard let presenter = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
      .first(where: { $0.activationState == .foregroundActive })?.keyWindow?.rootViewController,
      presenter.presentedViewController == nil, let view = presenter.view else {
      result(FlutterError(code: "share", message: "No active window", details: nil))
      return
    }
    let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = view
    sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
    sheet.completionWithItemsHandler = { _, _, _, _ in
      if let temporary { try? files.removeItem(at: temporary) }
    }
    presenter.present(sheet, animated: true) { result(nil) }
  }
}
