import Cocoa
import FlutterMacOS
import UserNotifications

final class MacAlerts: NSObject, UNUserNotificationCenterDelegate {
  private let center = UNUserNotificationCenter.current()
  private let window: MainFlutterWindow
  private let status: NSStatusItem
  private let channel: FlutterMethodChannel
  private var preview = true {
    didSet { if oldValue && !preview { center.removeAllDeliveredNotifications() } }
  }
  private var enabled = false
  private var assistantName: String?
  private var ready = false
  private var initialRoom: String?
  private var seen = [String: Int]()
  private var base = ""

  init(_ messenger: FlutterBinaryMessenger, _ window: MainFlutterWindow, _ status: NSStatusItem) {
    self.window = window
    self.status = status
    channel = FlutterMethodChannel(name: "modori/alerts", binaryMessenger: messenger)
    super.init()
    center.delegate = self
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "initialRoom":
      ready = true
      result(initialRoom)
      initialRoom = nil
    case "profile":
      assistantName = args["name"] as? String
      result(nil)
    case "preview":
      preview = args["show"] as? Bool == true
      result(nil)
    case "configure":
      preview = args["preview"] as? Bool ?? true
      if let server = args["base"] as? String, base != server {
        base = server
        seen.removeAll()
        status.button?.title = ""
      }
      enabled = false
      guard args["enable"] as? Bool == true else {
        center.removeAllDeliveredNotifications()
        return result(false)
      }
      center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
        DispatchQueue.main.async { self.enabled = allowed; result(allowed) }
      }
    case "batch":
      apply(args)
      result(nil)
    case "readThrough":
      if let room = args["room"] as? String, let seq = args["seq"] as? Int {
        seen[room] = max(seen[room] ?? 0, seq)
        if args["count"] as? Int == 0 { center.removeDeliveredNotifications(withIdentifiers: [room]) }
      }
      result(nil)
    case "share", "shareImage", "newShare":
      MacFiles.share(call, window.contentView!, result)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private var viewing: Bool {
    NSApp.isActive && window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
  }

  private func apply(_ batch: [String: Any]) {
    var total = 0
    var clear = [String]()
    for row in batch["reads"] as? [[String: Any]] ?? [] {
      guard let room = row["id"] as? String else { continue }
      let count = row["badgeCount"] as? Int ?? 0
      seen[room] = max(seen[room] ?? 0, row["readSeq"] as? Int ?? 0)
      total += count
      if count == 0 { clear.append(room) }
    }
    status.button?.title = total == 0 ? "" : " \(total)"
    status.button?.toolTip = "\(productName) · 읽지 않은 메시지 \(total)"
    if !clear.isEmpty { center.removeDeliveredNotifications(withIdentifiers: clear) }
    guard enabled && !viewing else { return }
    var posted = Set<String>()
    for event in (batch["events"] as? [[String: Any]] ?? []).reversed() {
      guard let room = event["channelId"] as? String, let seq = event["messageSeq"] as? Int,
            seq > (seen[room] ?? 0), posted.insert(room).inserted else { continue }
      let content = UNMutableNotificationContent()
      content.title = assistantName ?? productName
      content.body = (preview ? event["preview"] as? String : nil) ?? "새 메시지가 왔어요."
      content.userInfo = ["room": room, "base": base]
      content.sound = .default
      center.add(UNNotificationRequest(identifier: room, content: content, trigger: nil))
    }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                              withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
    DispatchQueue.main.async { completion(self.viewing ? [] : [.banner, .sound]) }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                              withCompletionHandler completion: @escaping () -> Void) {
    let info = response.notification.request.content.userInfo
    DispatchQueue.main.async {
      self.window.reveal()
      if let room = info["room"] as? String, self.base.isEmpty || info["base"] as? String == self.base {
        if self.ready { self.channel.invokeMethod("openRoom", arguments: room) }
        else { self.initialRoom = room }
      }
      completion()
    }
  }
}
