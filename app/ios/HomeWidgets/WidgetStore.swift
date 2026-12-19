import Foundation
import WidgetKit

typealias Json = [String: Any]

/// What the app and this extension share through the App Group: the hub address from the app, and
/// the last widget list, picture sources and taps from here. The hub sends finished values, so
/// everything also works from the last copy when the hub cannot be reached. Nothing here starts
/// the AI. The same rules as Android's HomeWidgets.kt.
enum WidgetStore {
  /// The hub withdraws an unfinished command after 20 seconds.
  static let tapSeconds: TimeInterval = 30
  static let failedSeconds: TimeInterval = 60

  static let group = Bundle.main.object(forInfoDictionaryKey: "ModoriAppGroup") as? String ?? ""
  static var shared: UserDefaults { UserDefaults(suiteName: group) ?? .standard }
  static var folder: URL {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
      ?? FileManager.default.temporaryDirectory
  }
  private static var feedFile: URL { folder.appendingPathComponent("widget-feed.json") }
  static var artFolder: URL { folder.appendingPathComponent("widget-art", isDirectory: true) }

  /// Set by the app when it connects. Empty before the first connection.
  static var base: String { shared.string(forKey: "base") ?? "" }
  static var offline: Bool { shared.bool(forKey: "offline") }
  static var fetched: Date? {
    let at = shared.double(forKey: "fetched")
    return at > 0 ? Date(timeIntervalSince1970: at) : nil
  }
  static var failures: Int { shared.integer(forKey: "failures") }

  /// The last list from the current hub only.
  static func feed() -> Json? {
    guard shared.string(forKey: "feedBase") == base, let data = try? Data(contentsOf: feedFile) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? Json
  }
  static func list(_ feed: Json?) -> [Json] { feed?["widgets"] as? [Json] ?? [] }
  static func find(_ feed: Json?, _ id: String?) -> Json? {
    guard let id else { return nil }
    return list(feed).first { $0["id"] as? String == id }
  }
  static func components(_ widget: Json?) -> [Json] { widget?["components"] as? [Json] ?? [] }

  // MARK: Hub

  /// Nil when the hub cannot be reached or does not answer 200.
  static func request(_ path: String, body: Json? = nil, base: String = WidgetStore.base) async -> Json? {
    await withCheckedContinuation { done in
      DispatchQueue.global(qos: .utility).async { done.resume(returning: HubRequest.json(base, path, body: body)) }
    }
  }
  static func segment(_ text: String) -> String {
    var allowed = CharacterSet.urlPathAllowed
    allowed.remove(charactersIn: "/?#")
    return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
  }

  /// Keeps a slow old answer from replacing a newer one.
  private static let lock = FetchLock()

  /// Gets the list and any new pictures. Nil and marked offline when the hub cannot be reached.
  @discardableResult
  static func fetch(ask: Bool = false) async -> Json? {
    await lock.run {
      let base = self.base
      guard !base.isEmpty, var next = await request(ask ? "widgets?refresh=1" : "widgets", base: base),
        next["widgets"] is [Any], base == self.base
      else {
        shared.set(true, forKey: "offline")
        return nil
      }
      await fetchArt(base: base, old: feed(), next: &next)
      guard let data = try? JSONSerialization.data(withJSONObject: next) else { return nil }
      try? data.write(to: feedFile, options: .atomic)
      shared.set(base, forKey: "feedBase")
      shared.set(Date().timeIntervalSince1970, forKey: "fetched")
      shared.set(false, forKey: "offline")
      settle(next)
      return next
    }
  }

  /// Gets new pictures before the list that names them is saved. A missing one keeps the old picture.
  private static func fetchArt(base: String, old: Json?, next: inout Json) async {
    let files = FileManager.default
    try? files.createDirectory(at: artFolder, withIntermediateDirectories: true)
    var used = Set<String>()
    var widgets = list(next)
    for (w, widget) in widgets.enumerated() {
      guard var arts = widget["art"] as? [Json] else { continue }
      let before = find(old, widget["id"] as? String)?["art"] as? [Json] ?? []
      for (at, art) in arts.enumerated() {
        let key = art["key"] as? String ?? ""
        let target = svgFile(key)
        if !files.fileExists(atPath: target.path) {
          let path = "widgets/\(segment(widget["id"] as? String ?? ""))/art/\(segment(key))"
          if let svg = await request(path, base: base)?["svg"] as? String {
            try? Data(svg.utf8).write(to: target, options: .atomic)
          } else if at < before.count, let previous = before[at]["key"] as? String {
            arts[at]["key"] = previous
          }
        }
        used.insert(svgFile(arts[at]["key"] as? String ?? "").deletingPathExtension().lastPathComponent)
      }
      widgets[w]["art"] = arts
    }
    next["widgets"] = widgets
    // Drawn pictures are named after their source, so both go when the source is no longer used.
    for name in (try? files.contentsOfDirectory(atPath: artFolder.path)) ?? [] {
      let stem = String(name.prefix { $0 != "." && $0 != "@" })
      if !used.contains(stem) { try? files.removeItem(at: artFolder.appendingPathComponent(name)) }
    }
  }
  static func svgFile(_ key: String) -> URL {
    artFolder.appendingPathComponent(String(key.unicodeScalars.filter(CharacterSet.alphanumerics.contains)) + ".svg")
  }

  /// Returns false when the hub could not be reached. The widgets then show the last time.
  @discardableResult
  static func refresh(ask: Bool) async -> Bool {
    var ok = false
    if let first = await fetch(ask: ask) {
      ok = true
      // Extensions asked for fresh values. Give them a moment, as Android does.
      if first["refreshing"] as? Bool == true {
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        await fetch()
      }
    }
    shared.set(ok ? 0 : failures + 1, forKey: "failures")
    return ok
  }

  /// Asking changes the source, which signals again, so a refresh right after a change signal does not ask.
  static var shouldAsk: Bool { Date().timeIntervalSince1970 >= shared.double(forKey: "quietUntil") }

  // MARK: Taps

  private static func tapKey(_ widget: String, _ control: String) -> String { "tap.\(widget)/\(control)" }

  /// pending, failed or idle. A local tap wins until the hub has answered it.
  static func state(_ widget: String, _ node: Json, now: Date = Date()) -> String {
    let id = node["id"] as? String ?? ""
    if let tap = shared.dictionary(forKey: tapKey(widget, id)), let at = tap["at"] as? Double {
      let age = now.timeIntervalSince1970 - at
      if tap["failed"] as? Bool == true {
        if (0..<failedSeconds).contains(age) { return "failed" }
      } else if (0..<tapSeconds).contains(age) {
        return "pending"
      } else if (tapSeconds..<tapSeconds + failedSeconds).contains(age) {
        return "failed"
      }
    }
    let saved = node["state"] as? String ?? "idle"
    let fetched = shared.double(forKey: "fetched")
    return ["pending", "failed"].contains(saved) && now.timeIntervalSince1970 - fetched < failedSeconds ? saved : "idle"
  }

  /// When a tap shown on the widget expires.
  static func tapEnds(_ widget: String) -> [Date] {
    shared.dictionaryRepresentation().compactMap { key, value in
      guard key.hasPrefix("tap.\(widget)/"), let tap = value as? [String: Any], let at = tap["at"] as? Double else {
        return nil
      }
      return Date(timeIntervalSince1970: at + (tap["failed"] as? Bool == true ? failedSeconds : tapSeconds))
    }
  }

  /// Sends once, then follows the state reported by the source. Never repeats a command.
  /// WidgetKit redraws only after the intent returns and may stop this process right after,
  /// so the intent waits a few seconds for a quick device. A slower answer is picked up by
  /// `settle` at the next refresh; without one the tap turns into a failure after 30 seconds.
  static func press(widget: String, control: String, action: String) async {
    let at = Date()
    let key = tapKey(widget, control)
    guard let node = components(find(feed(), widget)).first(where: { $0["id"] as? String == control }),
      state(widget, node, now: at) != "pending"
    else { return }
    shared.set(["at": at.timeIntervalSince1970], forKey: key)
    guard await request("widgets/\(segment(widget))/actions", body: ["action": action]) != nil else {
      return finish(key, at, ok: false)
    }
    shared.set(["at": at.timeIntervalSince1970, "sent": true], forKey: key)
    while Date().timeIntervalSince(at) < 8 {
      try? await Task.sleep(nanoseconds: 700_000_000)
      if await fetch() != nil, shared.dictionary(forKey: key)?["sent"] == nil { return }
    }
  }

  /// A sent tap ends when the source no longer reports its command as pending.
  private static func settle(_ feed: Json) {
    for (key, value) in shared.dictionaryRepresentation() where key.hasPrefix("tap.") {
      guard let tap = value as? [String: Any], tap["sent"] as? Bool == true, let at = tap["at"] as? Double else { continue }
      let parts = key.dropFirst(4).split(separator: "/", maxSplits: 1).map(String.init)
      guard parts.count == 2,
        let now = components(find(feed, parts[0])).first(where: { $0["id"] as? String == parts[1] })?["state"] as? String,
        now != "pending"
      else { continue }
      finish(key, Date(timeIntervalSince1970: at), ok: now == "idle")
    }
  }

  private static func finish(_ key: String, _ at: Date, ok: Bool) {
    guard (shared.dictionary(forKey: key)?["at"] as? Double) == at.timeIntervalSince1970 else { return }
    if ok {
      shared.removeObject(forKey: key)
    } else {
      shared.set(["at": Date().timeIntervalSince1970, "failed": true], forKey: key)
    }
  }

  /// A tap still waiting for its answer. The timeline then looks again soon.
  static func waiting(_ widget: String?) -> Bool {
    guard let widget else { return false }
    let now = Date()
    return components(find(feed(), widget)).contains { state(widget, $0, now: now) == "pending" }
  }
}

/// One fetch at a time inside this process.
actor FetchLock {
  private var busy = false
  private var waiting: [CheckedContinuation<Void, Never>] = []
  func run<T>(_ body: () async -> T) async -> T {
    while busy { await withCheckedContinuation { waiting.append($0) } }
    busy = true
    defer {
      busy = false
      if !waiting.isEmpty { waiting.removeFirst().resume() }
    }
    return await body()
  }
}
