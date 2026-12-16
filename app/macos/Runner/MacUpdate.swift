import Cocoa
import FlutterMacOS

enum MacUpdate {
  private static let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    .appendingPathComponent((Bundle.main.bundleIdentifier ?? "modori") + "/updates", isDirectory: true)
  // The folder inside the update archive, from macUpdateBundle in branding.json. Installed apps expect it.
  private static let updateBundle = "Modori.app"
  private static let current = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
  private static var installing = false
  private enum Failure: Error { case invalid }

  static func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "modori/update", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "versionLabel": result(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
      case "versionCode": result(current)
      case "cacheDir":
        do {
          try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
          result(cache.path)
        } catch { result(failure("업데이트 저장 폴더를 열 수 없어요.")) }
      case "install":
        guard !installing, let args = call.arguments as? [String: String], let path = args["path"] else {
          return result(false)
        }
        let alert = NSAlert()
        alert.messageText = "\(productName) 앱을 업데이트할까요?"
        alert.informativeText = "서명을 확인한 뒤 앱을 교체하고 다시 열어요. 보내지 않은 첨부 파일은 사라져요."
        alert.addButton(withTitle: "교체하고 다시 열기")
        alert.addButton(withTitle: "취소")
        guard alert.runModal() == .alertFirstButtonReturn else { return result("cancelled") }
        installing = true
        let zip = URL(fileURLWithPath: path)
        DispatchQueue.global(qos: .userInitiated).async {
          do {
            let stage = try prepare(zip)
            DispatchQueue.main.async { replace(stage, zip, result) }
          } catch {
            DispatchQueue.main.async {
              installing = false
              result(failure("업데이트의 서명이나 버전을 확인할 수 없어요. 앱을 쓰기 가능한 응용 프로그램 폴더에 두고 다시 시도해 주세요."))
            }
          }
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func failure(_ text: String) -> FlutterError {
    FlutterError(code: "update", message: text, details: nil)
  }

  private static func run(_ command: String, _ args: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: command)
    process.arguments = args
    try process.run()
    process.waitUntilExit()
    if process.terminationStatus != 0 { throw Failure.invalid }
  }

  private static func prepare(_ zip: URL) throws -> URL {
    let parent = Bundle.main.bundleURL.deletingLastPathComponent()
    guard zip.deletingLastPathComponent().standardizedFileURL == cache.standardizedFileURL,
          zip.pathExtension == "zip" else { throw Failure.invalid }
    let stage = parent.appendingPathComponent(".modori-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    do {
      try run("/usr/bin/ditto", ["-x", "-k", zip.path, stage.path])
      let next = stage.appendingPathComponent(updateBundle)
      guard try next.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { throw Failure.invalid }
      let requirement = #"anchor apple generic and identifier "org.example.modori" and certificate leaf[subject.OU] = "0000000000" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"#
      try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R=" + requirement, next.path])
      try run("/usr/sbin/spctl", ["--assess", "--type", "execute", next.path])
      guard let version = Bundle(url: next)?.infoDictionary?["CFBundleVersion"] as? String,
            let build = Int(version), build > current, zip.lastPathComponent == "modori-\(build).zip" else { throw Failure.invalid }
      return stage
    } catch {
      try? FileManager.default.removeItem(at: stage)
      throw error
    }
  }

  private static func refreshLaunchServices(_ bundle: URL) {
    let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    guard FileManager.default.isExecutableFile(atPath: lsregister) else { return }
    try? run(lsregister, ["-f", bundle.path])
  }

  // Both bundles are on the same volume. Keep the previous one until Launch Services succeeds.
  private static func replace(_ stage: URL, _ zip: URL, _ result: @escaping FlutterResult) {
    let next = stage.appendingPathComponent(updateBundle)
    let old = Bundle.main.bundleURL
    func swap() -> Bool { renamex_np(old.path, next.path, UInt32(RENAME_SWAP)) == 0 }
    guard swap() else {
      installing = false
      try? FileManager.default.removeItem(at: stage)
      return result(failure("앱을 교체할 권한이 없어요. 응용 프로그램 폴더를 확인해 주세요."))
    }
    refreshLaunchServices(old)
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: old, configuration: config) { app, error in
      DispatchQueue.main.async {
        if error != nil || app == nil {
          installing = false
          if swap() {
            refreshLaunchServices(old)
            try? FileManager.default.removeItem(at: stage)
          }
          return result(failure("새 앱을 열지 못했어요."))
        }
        try? FileManager.default.removeItem(at: stage)
        try? FileManager.default.removeItem(at: zip)
        result("opened")
        NSApp.terminate(nil)
      }
    }
  }
}
