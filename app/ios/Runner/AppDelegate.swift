import Flutter
import UIKit
import UniformTypeIdentifiers
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    NotificationCenter.default.addObserver(
      forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { _ in PushAlerts.shared.resumed() }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    PushAlerts.shared.registered(deviceToken)
  }

  override func application(
    _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    PushAlerts.shared.pushed(userInfo, done: completionHandler)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler(PushAlerts.shared.present(notification))
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    PushAlerts.shared.opened(response.notification.request.content.userInfo)
    completionHandler()
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let html = engineBridge.pluginRegistry.registrar(forPlugin: "ModoriHtml") {
      html.register(HtmlSpaceFactory(html.messenger()), withId: "modori/html")
    }
    let messenger = engineBridge.applicationRegistrar.messenger()
    let alerts = FlutterMethodChannel(name: "modori/alerts", binaryMessenger: messenger)
    PushAlerts.shared.channel = alerts
    alerts.setMethodCallHandler { [weak self] call, result in
      if !PushAlerts.shared.handle(call, result) { self?.handleShare(call, result: result) }
    }
    FlutterMethodChannel(name: "modori/composer", binaryMessenger: messenger).setMethodCallHandler(handleShare)
    // The chat saw a widget change. The rest of this channel is Android's widget list.
    FlutterMethodChannel(name: "modori/widgets", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "changed" else { return result(FlutterMethodNotImplemented) }
      HomeWidgetLink.changed()
      result(nil)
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
