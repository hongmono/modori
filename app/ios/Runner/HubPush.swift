import Foundation
import Security

// Built into the app and its notification service. Both reach the hub with the same small requests
// that Android's BackgroundCore makes, and share their settings through one Keychain access group.

/// Values the notification service needs. The first group in keychain-access-groups is the shared
/// one in both targets, so items land there without naming the team prefix at run time.
enum SharedStore {
  private static let service = "modori.push"

  static func read(_ key: String) -> [String: Any]? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
      kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
  }

  static func write(_ key: String, _ value: [String: Any]?) {
    let match: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key,
    ]
    guard let value, let data = try? JSONSerialization.data(withJSONObject: value) else {
      SecItemDelete(match as CFDictionary)
      return
    }
    // The service runs while the phone is locked.
    let fields: [String: Any] = [
      kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    if SecItemUpdate(match as CFDictionary, fields as CFDictionary) == errSecItemNotFound {
      SecItemAdd(match.merging(fields) { $1 } as CFDictionary, nil)
    }
  }
}

enum HubRequest {
  /// Like the app core's background requests: only a hub inside the tailnet.
  static func url(_ base: String, _ path: String) -> URL? {
    guard let root = URLComponents(string: base), root.user == nil, root.password == nil, root.query == nil,
      let host = root.host?.lowercased()
    else { return nil }
    #if MODORI_LOCAL_HUB
      // Only the widget extension's Debug build sets this, for a test hub on the same Mac.
      let local = root.scheme == "http" && ["127.0.0.1", "localhost"].contains(host)
    #else
      let local = false
    #endif
    guard local || root.scheme == "https", local || host.hasSuffix(".ts.net") else { return nil }
    let trimmed = base.hasSuffix("/") ? String(base.dropLast()) : base
    return URL(string: trimmed + "/v1/" + path)
  }

  /// Blocks the calling thread. Nil when the hub cannot be reached or does not answer 200.
  static func json(_ base: String, _ path: String, body: [String: Any]? = nil, seconds: TimeInterval = 8)
    -> [String: Any]?
  {
    guard let url = url(base, path) else { return nil }
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: seconds)
    request.setValue("1", forHTTPHeaderField: "X-Modori-App")
    if let body {
      request.httpMethod = "POST"
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    }
    let (status, data, _) = send(request, seconds: seconds)
    guard status == 200, let data else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
  }

  static func send(_ request: URLRequest, seconds: TimeInterval) -> (Int, Data?, HTTPURLResponse?) {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = seconds
    config.timeoutIntervalForResource = seconds + 2
    config.httpShouldSetCookies = false
    config.urlCache = nil
    let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    let done = DispatchSemaphore(value: 0)
    var answer: (Int, Data?, HTTPURLResponse?) = (0, nil, nil)
    session.dataTask(with: request) { data, response, _ in
      let http = response as? HTTPURLResponse
      answer = (http?.statusCode ?? 0, data, http)
      done.signal()
    }.resume()
    if done.wait(timeout: .now() + seconds + 3) == .timedOut { return (0, nil, nil) }
    return answer
  }

  private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
      newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
      completionHandler(nil)
    }
  }
}
