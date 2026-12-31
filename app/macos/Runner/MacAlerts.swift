import Cocoa
import FlutterMacOS
import ImageIO
import Intents
import UniformTypeIdentifiers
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
  private var avatarId = "default"
  private var avatarData: Data?
  private var ready = false
  private var initialRoom: String?
  private var seen = [String: Int]()
  /// The message that the notification of a room shows.
  private var shown = [String: Int]()
  private var base = ""

  init(_ messenger: FlutterBinaryMessenger, _ window: MainFlutterWindow, _ status: NSStatusItem) {
    self.window = window
    self.status = status
    self.avatarData = Self.defaultAvatarData()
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
    case "avatar":
      updateAvatar(id: args["id"] as? String, typed: args["bytes"] as? FlutterStandardTypedData)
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

  private func updateAvatar(id: String?, typed: FlutterStandardTypedData?) {
    if let raw = typed?.data, !raw.isEmpty, let prepared = Self.prepareAvatarData(raw) {
      avatarData = prepared
      avatarId = (id?.isEmpty == false ? id : nil) ?? "custom"
    } else {
      avatarData = Self.defaultAvatarData()
      avatarId = "default"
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
    // Threads have no place in the badge, so their notifications go by what was read.
    for row in batch["threadReads"] as? [[String: Any]] ?? [] {
      guard let room = row["id"] as? String, let read = row["readSeq"] as? Int else { continue }
      seen[room] = max(seen[room] ?? 0, read)
      if let last = shown[room], last <= read {
        shown[room] = nil
        clear.append(room)
      }
    }
    status.button?.title = total == 0 ? "" : " \(total)"
    status.button?.toolTip = "\(productName) · 읽지 않은 메시지 \(total)"
    if !clear.isEmpty { center.removeDeliveredNotifications(withIdentifiers: clear) }
    guard enabled && !viewing else { return }
    var posted = Set<String>()
    for event in (batch["events"] as? [[String: Any]] ?? []).reversed() {
      // Said in a voice call, where the owner heard it.
      guard event["quiet"] as? Bool != true, let room = event["channelId"] as? String, let seq = event["messageSeq"] as? Int,
            seq > (seen[room] ?? 0), posted.insert(room).inserted else { continue }
      shown[room] = seq
      let title = assistantName ?? productName
      let body = (preview ? event["preview"] as? String : nil) ?? "새 메시지가 왔어요."
      let built = Self.buildNotification(
        room: room,
        title: title,
        body: body,
        base: base,
        avatarId: avatarId,
        avatarData: avatarData ?? Self.defaultAvatarData()
      )
      Self.deliverNotification(
        room: room,
        fallback: built.fallback,
        communication: built.communication,
        addRequest: { [weak self] request, done in
          self?.center.add(request, withCompletionHandler: done)
        }
      )
    }
  }

  struct BuiltNotification {
    let fallback: UNNotificationContent
    let communication: (content: UNNotificationContent, interaction: INInteraction)?
  }

  static func defaultAvatarURL() -> URL? {
    if let frameworks = Bundle.main.privateFrameworksURL {
      let bundled = frameworks.appendingPathComponent("App.framework/Resources/flutter_assets/assets/character/idle.png")
      if FileManager.default.isReadableFile(atPath: bundled.path) { return bundled }
    }
    return Bundle.main.url(forResource: "idle", withExtension: "png")
  }

  static func defaultAvatarData() -> Data? {
    guard let url = defaultAvatarURL(), let raw = try? Data(contentsOf: url) else { return nil }
    return prepareAvatarData(raw)
  }

  /// Validates arbitrary image bytes and normalizes them to a square 256px RGBA PNG
  /// with subtle padding so macOS circular avatar masks do not clip character ears.
  static func prepareAvatarData(_ raw: Data) -> Data? {
    guard !raw.isEmpty,
          let source = CGImageSourceCreateWithData(raw as CFData, nil),
          let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil),
          cgImage.width > 0, cgImage.height > 0 else { return nil }
    let side = 256
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
      data: nil,
      width: side,
      height: side,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    ctx.interpolationQuality = .high
    ctx.clear(CGRect(x: 0, y: 0, width: side, height: side))
    let inset = CGFloat(side) * 0.04
    let box = CGFloat(side) - inset * 2
    let scale = min(box / CGFloat(cgImage.width), box / CGFloat(cgImage.height))
    let drawW = CGFloat(cgImage.width) * scale
    let drawH = CGFloat(cgImage.height) * scale
    let rect = CGRect(
      x: (CGFloat(side) - drawW) / 2,
      y: (CGFloat(side) - drawH) / 2,
      width: drawW,
      height: drawH
    )
    ctx.draw(cgImage, in: rect)
    guard let rendered = ctx.makeImage() else { return nil }
    let out = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(dest, rendered, nil)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return out as Data
  }

  static func buildNotification(
    room: String,
    title: String,
    body: String,
    base: String,
    avatarId: String,
    avatarData: Data?,
    contentUpdater: (UNMutableNotificationContent, INSendMessageIntent) throws -> UNNotificationContent = {
      try $0.updating(from: $1)
    }
  ) -> BuiltNotification {
    let fallback = UNMutableNotificationContent()
    fallback.title = title
    fallback.body = body
    fallback.threadIdentifier = room
    fallback.userInfo = ["room": room, "base": base]
    fallback.sound = .default

    guard let imageData = avatarData, !imageData.isEmpty else {
      return BuiltNotification(fallback: fallback, communication: nil)
    }
    let senderKey = "modori-assistant:\(avatarId)"
    let sender = INPerson(
      personHandle: INPersonHandle(value: senderKey, type: .unknown),
      nameComponents: nil,
      displayName: title,
      image: INImage(imageData: imageData),
      contactIdentifier: nil,
      customIdentifier: senderKey,
      isMe: false,
      suggestionType: .none
    )
    let intent = INSendMessageIntent(
      recipients: nil,
      outgoingMessageType: .outgoingMessageText,
      content: body,
      speakableGroupName: nil,
      conversationIdentifier: room,
      serviceName: productName,
      sender: sender,
      attachments: nil
    )
    let interaction = INInteraction(intent: intent, response: nil)
    interaction.direction = .incoming
    do {
      let updated = try contentUpdater(fallback, intent)
      return BuiltNotification(fallback: fallback, communication: (updated, interaction))
    } catch {
      return BuiltNotification(fallback: fallback, communication: nil)
    }
  }

  static func deliverNotification(
    room: String,
    fallback: UNNotificationContent,
    communication: (content: UNNotificationContent, interaction: INInteraction)?,
    donateTimeout: TimeInterval = 1.0,
    addRequest: @escaping (UNNotificationRequest, ((Error?) -> Void)?) -> Void
  ) {
    guard let comm = communication else {
      addRequest(UNNotificationRequest(identifier: room, content: fallback, trigger: nil), nil)
      return
    }
    let lock = NSLock()
    var sent = false
    let sendOnce: () -> Void = {
      lock.lock()
      let proceed = !sent
      sent = true
      lock.unlock()
      guard proceed else { return }
      let request = UNNotificationRequest(identifier: room, content: comm.content, trigger: nil)
      addRequest(request) { error in
        if error != nil {
          let plain = UNNotificationRequest(identifier: room, content: fallback, trigger: nil)
          addRequest(plain, nil)
        }
      }
    }
    comm.interaction.donate { _ in sendOnce() }
    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + donateTimeout, execute: sendOnce)
  }

  /// Headless verification of communication notification construction and fallback guarantees.
  /// Never creates a window, requests focus, or triggers a system permission prompt.
  static func runSelfTest() -> Bool {
    NSApplication.shared.setActivationPolicy(.prohibited)

    func contentURL(of content: UNNotificationContent) -> String? {
      guard let ctx = (content as NSObject).value(forKey: "communicationContext") as? NSObject,
            ctx.responds(to: Selector(("contentURL"))),
            let url = ctx.value(forKey: "contentURL") as? URL else { return nil }
      return url.absoluteString
    }

    func makeTestPNG(red: CGFloat, green: CGFloat, blue: CGFloat) -> Data? {
      let side = 64
      guard let ctx = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else { return nil }
      ctx.setFillColor(red: red, green: green, blue: blue, alpha: 1.0)
      ctx.fillEllipse(in: CGRect(x: 4, y: 4, width: 56, height: 56))
      guard let img = ctx.makeImage() else { return nil }
      let out = NSMutableData()
      guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
      CGImageDestinationAddImage(dest, img, nil)
      guard CGImageDestinationFinalize(dest) else { return nil }
      return out as Data
    }

    var checks = [String: Bool]()

    // 1. Default idle.png loads from bundle and normalizes to valid PNG
    let defaultBytes = defaultAvatarData()
    checks["defaultIdleLoaded"] = (defaultBytes?.count ?? 0) > 0

    // 2. Communication notification with default idle.png succeeds and preserves fields
    let builtDefault = buildNotification(
      room: "chat", title: "모도리", body: "기본 캐릭터 테스트", base: "https://hub.test",
      avatarId: "default", avatarData: defaultBytes
    )
    let defaultURL = builtDefault.communication.flatMap { contentURL(of: $0.content) }
    let defaultFieldsOK: Bool = {
      guard let c = builtDefault.communication?.content else { return false }
      return c.title == "모도리"
        && c.body == "기본 캐릭터 테스트"
        && c.threadIdentifier == "chat"
        && (c.userInfo["room"] as? String) == "chat"
        && (c.userInfo["base"] as? String) == "https://hub.test"
        && c.sound != nil
    }()
    var donateOK = false
    if let interaction = builtDefault.communication?.interaction {
      let sem = DispatchSemaphore(value: 0)
      interaction.donate { err in
        donateOK = (err == nil)
        sem.signal()
      }
      _ = sem.wait(timeout: .now() + 5)
    }
    checks["defaultCommunicationOK"] = defaultURL?.hasPrefix("intents-remote-image-proxy:") == true && defaultFieldsOK && donateOK

    // 3. Switching to a custom character changes the bound avatar image URL
    let customPrepared = makeTestPNG(red: 0.9, green: 0.4, blue: 0.5).flatMap { prepareAvatarData($0) }
    let builtCustom = buildNotification(
      room: "chat", title: "모도리", body: "커스텀 캐릭터 테스트", base: "https://hub.test",
      avatarId: "11111111-2222-3333-4444-555555555555", avatarData: customPrepared
    )
    let customURL = builtCustom.communication.flatMap { contentURL(of: $0.content) }
    checks["customAvatarSwitches"] = customURL?.hasPrefix("intents-remote-image-proxy:") == true && customURL != defaultURL

    // 4. Hidden preview uses generic text in both notification and intent
    let masked = "새 메시지가 왔어요."
    let builtHidden = buildNotification(
      room: "chat", title: "모도리", body: masked, base: "https://hub.test",
      avatarId: "default", avatarData: defaultBytes
    )
    let hiddenIntentBody = (builtHidden.communication?.interaction.intent as? INSendMessageIntent)?.content
    checks["hiddenPreviewMasked"] = builtHidden.communication?.content.body == masked && hiddenIntentBody == masked

    // 5. Corrupt image bytes are rejected and fall back cleanly to standard notification
    let corruptPrepared = prepareAvatarData(Data("not-a-png".utf8))
    let builtNoAvatar = buildNotification(
      room: "chat", title: "모도리", body: "폴백1", base: "https://hub.test",
      avatarId: "default", avatarData: corruptPrepared
    )
    checks["corruptAvatarFallback"] = corruptPrepared == nil && builtNoAvatar.communication == nil && builtNoAvatar.fallback.body == "폴백1"

    // 6. updating(from:) failure falls back cleanly to standard notification
    enum SimError: Error { case denied }
    let builtUpdateError = buildNotification(
      room: "chat", title: "모도리", body: "폴백2", base: "https://hub.test",
      avatarId: "default", avatarData: defaultBytes,
      contentUpdater: { _, _ in throw SimError.denied }
    )
    checks["updatingErrorFallback"] = builtUpdateError.communication == nil && builtUpdateError.fallback.body == "폴백2"

    // 7. center.add failure on communication request retries with plain fallback notification
    let retrySem = DispatchSemaphore(value: 0)
    var calls = [UNNotificationRequest]()
    deliverNotification(
      room: "chat",
      fallback: builtDefault.fallback,
      communication: builtDefault.communication,
      donateTimeout: 1.0
    ) { req, done in
      calls.append(req)
      if calls.count == 1 {
        done?(SimError.denied)
      } else {
        done?(nil)
        retrySem.signal()
      }
    }
    _ = retrySem.wait(timeout: .now() + 5)
    checks["deliveryErrorRetriesFallback"] =
      calls.count == 2
      && contentURL(of: calls[0].content) != nil
      && contentURL(of: calls[1].content) == nil
      && calls[1].content.body == "기본 캐릭터 테스트"

    let allPassed = checks.values.allSatisfy { $0 }
    let summary: [String: Any] = [
      "passed": allPassed,
      "checks": checks,
      "defaultAvatarBytes": defaultBytes?.count ?? 0,
      "defaultProxyURL": defaultURL ?? "",
      "customProxyURL": customURL ?? "",
      "bundleId": Bundle.main.bundleIdentifier ?? "",
    ]
    if let json = try? JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys]),
       let str = String(data: json, encoding: .utf8) {
      print(str)
    }
    return allPassed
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
