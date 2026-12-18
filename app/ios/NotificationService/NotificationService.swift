import UserNotifications

/// A wake from the relay carries no text. This fetches the newest message from the hub over the
/// tailnet, like Android's HubAlerts.receive, and keeps "새 소식이 있어요" when the hub cannot answer.
final class NotificationService: UNNotificationServiceExtension {
  private let lock = NSLock()
  private var deliver: ((UNNotificationContent) -> Void)?
  private var fallback: UNNotificationContent?

  override func didReceive(
    _ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    let config = SharedStore.read("config") ?? [:]
    let content = request.content.mutableCopy() as! UNMutableNotificationContent
    if let name = config["name"] as? String, !name.isEmpty { content.title = name }
    if content.body.isEmpty { content.body = "새 소식이 있어요" }
    lock.lock()
    deliver = contentHandler
    fallback = content.copy() as? UNNotificationContent
    lock.unlock()
    DispatchQueue.global(qos: .userInitiated).async {
      let filled = Self.fill(content, config) ? content : nil
      self.finish(filled)
    }
  }

  override func serviceExtensionTimeWillExpire() { finish(nil) }

  private func finish(_ content: UNNotificationContent?) {
    lock.lock()
    let handler = deliver, shown = content ?? fallback
    deliver = nil
    lock.unlock()
    if let handler, let shown { handler(shown) }
  }

  /// False when the hub gave nothing to show.
  private static func fill(_ content: UNMutableNotificationContent, _ config: [String: Any]) -> Bool {
    guard config["enabled"] as? Bool == true, let base = config["base"] as? String, !base.isEmpty else { return false }
    let saved = SharedStore.read("cursor")
    guard saved?["base"] as? String == base, let since = (saved?["cursor"] as? NSNumber)?.int64Value else {
      // Nothing to count from yet. The next message has a starting point.
      if let cursor = HubRequest.json(base, "deliveries", seconds: 10)?["cursor"] as? NSNumber {
        SharedStore.write("cursor", ["base": base, "cursor": cursor])
      }
      return false
    }
    guard let batch = HubRequest.json(base, "deliveries?since=\(since)&preview=1", seconds: 12),
      let events = batch["events"] as? [[String: Any]]
    else { return false }
    let cursor = max(since, (batch["cursor"] as? NSNumber)?.int64Value ?? since)
    var shown: [String: Any]
    if let event = events.last(where: { (($0["seq"] as? NSNumber)?.int64Value ?? 0) > since }),
      let room = event["channelId"] as? String
    {
      // A delayed batch shows only the newest message, like Android's one alert per room.
      let generic = event["question"] as? Bool == true ? "답변이 필요한 질문이 있어요." : "새 메시지가 왔어요."
      let preview = (event["preview"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let text = config["preview"] as? Bool != false && !preview.isEmpty ? preview : generic
      shown = ["room": room, "text": text, "seq": event["messageSeq"] ?? 0]
    } else if let last = saved?["last"] as? [String: Any] {
      // An earlier wake already showed this one. Repeat it quietly.
      shown = last
      content.sound = nil
      content.interruptionLevel = .passive
    } else {
      return false
    }
    SharedStore.write("cursor", ["base": base, "cursor": cursor, "last": shown])
    guard let room = shown["room"] as? String, let text = shown["text"] as? String else { return false }
    content.body = text
    content.threadIdentifier = room
    var info = content.userInfo
    info["room"] = room
    info["seq"] = shown["seq"]
    content.userInfo = info
    // The phone already rang for these without knowing what they were.
    let center = UNUserNotificationCenter.current()
    center.getDeliveredNotifications { list in
      let unknown = list.filter { $0.request.content.userInfo["room"] == nil }.map(\.request.identifier)
      center.removeDeliveredNotifications(withIdentifiers: unknown)
    }
    return true
  }
}
