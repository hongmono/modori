import Flutter
import UIKit
import UserNotifications

/// The iPhone side of alerts, like Android's HubAlerts and PushRelay. The relay seals the APNs token
/// into a handle, and the hub gets only that handle. A wake carries no text: NotificationService
/// fetches it from the hub. See relay/README.md. An empty push_relay in branding.json turns this off.
final class PushAlerts {
  static let shared = PushAlerts()
  private static let renew: TimeInterval = 30 * 86_400
  /// One registration or revocation at a time: a late revocation would end a newer handle too.
  private let network = DispatchQueue(label: "modori.push")
  // Only the app reads these. What the notification service needs is in SharedStore.
  private let local = UserDefaults.standard
  var channel: FlutterMethodChannel?
  /// Dart asked for the room it starts in, so a tapped room can go straight to it.
  private var started = false
  private var pending: String?

  private var config: [String: Any] { SharedStore.read("config") ?? [:] }
  private var enabled: Bool { config["enabled"] as? Bool ?? false }
  private var base: String { config["base"] as? String ?? "" }
  private var relay: String { config["relay"] as? String ?? "" }
  private func change(_ edit: (inout [String: Any]) -> Void) {
    var value = config
    edit(&value)
    SharedStore.write("config", value)
  }

  private var device: String {
    if let id = local.string(forKey: "push.device") { return id }
    let id = UUID().uuidString.lowercased()
    local.set(id, forKey: "push.device")
    return id
  }

  /// Debug builds from Xcode get tokens from the APNs development environment.
  private var sandbox: Bool { Bundle.main.object(forInfoDictionaryKey: "ModoriAPSEnvironment") as? String == "development" }

  /// False when the call is not about alerts.
  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) -> Bool {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "configure":
      configure(
        base: args["base"] as? String ?? "", enable: args["enable"] as? Bool == true,
        preview: args["preview"] as? Bool != false, relay: args["relay"] as? String ?? "", result: result)
    case "preview":
      setPreview(args["show"] as? Bool == true)
      result(nil)
    case "profile":
      change { $0["name"] = args["name"] as? String }
      result(nil)
    case "initialRoom":
      started = true
      result(pending)
      pending = nil
    case "readThrough":
      if trim(args["base"] as? String ?? "") == base, let room = args["room"] as? String {
        let seq = (args["seq"] as? NSNumber)?.int64Value ?? 0
        dismiss { $0["room"] as? String == room && (($0["seq"] as? NSNumber)?.int64Value ?? 0) <= seq }
      }
      result(nil)
    case "relay":
      network.async {
        let state = self.state()
        DispatchQueue.main.async { result(state) }
      }
    default:
      return false
    }
    return true
  }

  private func trim(_ base: String) -> String {
    var value = base
    while value.hasSuffix("/") { value.removeLast() }
    return value
  }

  private func configure(base: String, enable: Bool, preview: Bool, relay: String, result: @escaping FlutterResult) {
    setPreview(preview)
    let base = trim(base)
    HomeWidgetLink.connect(base)
    if self.base != base {
      setEnabled(false)
      change { $0["base"] = base }
      SharedStore.write("cursor", nil)
    }
    change { $0["relay"] = relay }
    // Without a relay nothing could wake the phone, so the app does not ask.
    guard enable, !relay.isEmpty, !base.isEmpty else {
      setEnabled(false)
      result(false)
      return
    }
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
      DispatchQueue.main.async {
        self.setEnabled(granted)
        result(granted)
      }
    }
  }

  private func setPreview(_ show: Bool) {
    let visible = config["preview"] as? Bool ?? true
    change { $0["preview"] = show }
    if visible && !show { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }
  }

  private func setEnabled(_ on: Bool) {
    change { $0["enabled"] = on }
    if on {
      UIApplication.shared.registerForRemoteNotifications()
    } else {
      end()
    }
  }

  /// The app came to the front. iOS answers with the current token, which also catches a changed one.
  func resumed() {
    if enabled { UIApplication.shared.registerForRemoteNotifications() }
    network.async { self.finish() }
  }

  func registered(_ token: Data) {
    guard enabled else { return }
    let hex = token.map { String(format: "%02x", $0) }.joined()
    let base = self.base, relay = self.relay
    network.async { self.register(base: base, relay: relay, token: (self.sandbox ? "sandbox:" : "") + hex) }
  }

  // MARK: Relay

  private func register(base: String, relay: String, token: String) {
    finish()
    guard wanted(base), !relay.isEmpty, let push = HubRequest.json(base, "push"),
      push["enabled"] as? Bool == true, push["relay"] as? String == relay
    else { return }
    if (SharedStore.read("cursor")?["base"] as? String) != base,
      let cursor = HubRequest.json(base, "deliveries")?["cursor"] as? NSNumber
    {
      SharedStore.write("cursor", ["base": base, "cursor": cursor])
    }
    let now = Date().timeIntervalSince1970
    let saved = local.dictionary(forKey: "push.relay").flatMap { entry -> [String: Any]? in
      guard entry["token"] as? String == token, entry["url"] as? String == relay,
        let at = entry["at"] as? Double, (0..<Self.renew).contains(now - at)
      else { return nil }
      return entry
    }
    // The hub already has it. Android gives it at every start; a day is enough here.
    if let saved, saved["given"] as? String == base, let given = saved["givenAt"] as? Double, now - given < 86_400 {
      return
    }
    if let saved, give(base, saved) != false { return }
    guard let fresh = obtain(base: base, relay: relay, token: token) else { return }
    _ = give(base, fresh)
  }

  /// False when the hub knows that this handle has ended. Nil when it did not answer.
  private func give(_ base: String, _ entry: [String: Any]) -> Bool? {
    guard wanted(base) else { return true }
    guard let answer = HubRequest.json(base, "devices", body: ["device": device, "handle": entry["handle"] ?? ""]) else {
      return nil
    }
    if answer["renew"] as? Bool == true { return false }
    var given = entry
    given["given"] = base
    given["givenAt"] = Date().timeIntervalSince1970
    if local.dictionary(forKey: "push.relay")?["handle"] as? String == entry["handle"] as? String {
      local.set(given, forKey: "push.relay")
    }
    return true
  }

  private func wanted(_ base: String) -> Bool { enabled && self.base == base && !base.isEmpty }

  private func obtain(base: String, relay: String, token: String) -> [String: Any]? {
    if local.double(forKey: "push.retryAt") > Date().timeIntervalSince1970 { return nil }
    let (status, text, response) = post(relay + "/v1/register/ios", token)
    if status == 429 {
      let wait = Double(response?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
      local.set(Date().timeIntervalSince1970 + min(max(wait, 1), 86_400), forKey: "push.retryAt")
    }
    guard status == 201, text.range(of: "^[A-Za-z0-9_-]{1,2048}$", options: .regularExpression) != nil else {
      return nil
    }
    let entry: [String: Any] = ["handle": text, "token": token, "url": relay, "at": Date().timeIntervalSince1970]
    local.set(entry, forKey: "push.relay")
    // Alerts were turned off, or the hub changed, while the relay was answering.
    if wanted(base) { return entry }
    DispatchQueue.main.async { self.end() }
    return nil
  }

  /// Alerts are off or the hub changes. The network part runs later if it fails now.
  private func end() {
    if let entry = local.dictionary(forKey: "push.relay") {
      var ended = entry
      ended["base"] = entry["given"] as? String ?? base
      local.set(ended, forKey: "push.ended")
      local.removeObject(forKey: "push.relay")
    }
    if local.dictionary(forKey: "push.ended") != nil { network.async { self.finish() } }
  }

  /// Ends the handle at the relay, which matters most, then at the hub it was given to.
  private func finish() {
    guard let ended = local.dictionary(forKey: "push.ended"), let url = ended["url"] as? String,
      let handle = ended["handle"] as? String
    else { return }
    let (status, _, _) = post(url + "/v1/revoke", handle)
    // 400 and 410: it had already ended.
    guard [204, 400, 410].contains(status) else { return }
    // An old hub may be gone for good. Its next signal then gets 410, and it stops by itself.
    if let base = ended["base"] as? String, !base.isEmpty {
      _ = HubRequest.json(base, "devices", body: ["device": device, "handle": NSNull()])
    }
    if local.dictionary(forKey: "push.ended")?["handle"] as? String == handle { local.removeObject(forKey: "push.ended") }
  }

  /// For the settings screen: "direct" without a relay, "ok", or what is wrong. See PushRelay.state.
  private func state() -> String {
    if relay.isEmpty { return "direct" }
    if !enabled { return "off" }
    guard let push = HubRequest.json(base, "push") else { return "offline" }
    if push["relay"] as? String != relay { return "unsupported" }
    guard local.dictionary(forKey: "push.relay") != nil, let phones = push["phones"] as? [[String: Any]],
      let mine = phones.first(where: { $0["device"] as? String == device })
    else { return "unregistered" }
    return mine["problem"] as? String ?? "ok"
  }

  private func post(_ url: String, _ body: String) -> (Int, String, HTTPURLResponse?) {
    guard let address = URL(string: url), address.scheme == "https" else { return (0, "", nil) }
    var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
    request.httpMethod = "POST"
    request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
    // iOS would name the app and its version here.
    request.setValue("app", forHTTPHeaderField: "User-Agent")
    request.httpBody = Data(body.utf8)
    let (status, data, response) = HubRequest.send(request, seconds: 10)
    return (status, data.flatMap { String(data: $0, encoding: .utf8) } ?? "", response)
  }

  // MARK: Notifications

  /// Another device read a room, or widget values changed. Clears what was read here too.
  func pushed(_ info: [AnyHashable: Any], done: @escaping (UIBackgroundFetchResult) -> Void) {
    // Home-screen widget values changed. The widget extension fetches them itself.
    if info["syncWidgets"] as? String == "1" {
      HomeWidgetLink.changed()
      return done(.newData)
    }
    guard info["syncReads"] as? String == "1", enabled else { return done(.noData) }
    let base = self.base
    network.async {
      let batch = HubRequest.json(base, "deliveries")
      guard let reads = batch?["reads"] as? [[String: Any]] else {
        return DispatchQueue.main.async { done(.failed) }
      }
      var seen: [String: Int64] = [:]
      for read in reads + (batch?["threadReads"] as? [[String: Any]] ?? []) {
        if let room = read["id"] as? String { seen[room] = (read["readSeq"] as? NSNumber)?.int64Value ?? 0 }
      }
      self.dismiss({ info in
        guard let room = info["room"] as? String, let read = seen[room], let seq = info["seq"] as? NSNumber else { return false }
        return seq.int64Value <= read
      }) { done(.newData) }
    }
  }

  private func dismiss(_ match: @escaping ([AnyHashable: Any]) -> Bool, then: (() -> Void)? = nil) {
    let center = UNUserNotificationCenter.current()
    center.getDeliveredNotifications { list in
      let ids = list.filter { match($0.request.content.userInfo) }.map(\.request.identifier)
      if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
      DispatchQueue.main.async { then?() }
    }
  }

  /// The app is open: the chat refreshes instead of a banner, as on Android.
  func present(_ notification: UNNotification) -> UNNotificationPresentationOptions {
    let info = notification.request.content.userInfo
    guard started, info["messageId"] != nil else { return [.banner, .list, .sound] }
    DispatchQueue.main.async { self.channel?.invokeMethod("foregroundMessage", arguments: info["room"] as? String) }
    return []
  }

  func opened(_ info: [AnyHashable: Any]) {
    guard let room = info["room"] as? String, !room.isEmpty else { return }
    if started, let channel {
      channel.invokeMethod("openRoom", arguments: room)
    } else {
      pending = room
    }
  }
}
