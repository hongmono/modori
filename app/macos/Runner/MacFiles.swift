import AVFoundation
import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers

enum MacFiles {
  static func urls(_ board: NSPasteboard) -> [URL] {
    let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    return files.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
  }

  static func temporary(_ ext: String) -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
  }

  static func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let failure = FlutterError(code: "file", message: "파일을 열 수 없어요.", details: nil)
    switch call.method {
    case "restartInput":
      NSTextInputContext.current?.discardMarkedText()
      result(nil)
    case "paste":
      let board = NSPasteboard.general
      var files = urls(board)
      if files.isEmpty, let image = NSImage(pasteboard: board),
         let tiff = image.tiffRepresentation,
         let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
        let url = temporary("png")
        do { try data.write(to: url, options: .atomic); files.append(url) }
        catch { return result(failure) }
      }
      result(files.map { ["name": $0.lastPathComponent, "path": $0.path] })
    case "open":
      guard let path = args["path"] as? String else { return result(failure) }
      let url = URL(fileURLWithPath: path)
      guard !NSWorkspace.shared.isFilePackage(atPath: path),
            !FileManager.default.isExecutableFile(atPath: path),
            NSWorkspace.shared.open(url) else { return result(failure) }
      result(nil)
    case "videoThumbnail":
      guard let raw = args["url"] as? String, let url = URL(string: raw), url.scheme == "https" else { return result(nil) }
      DispatchQueue.global(qos: .utility).async {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 800, height: 800)
        let image = try? generator.copyCGImage(at: .zero, actualTime: nil)
        let bytes = image.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .jpeg, properties: [:]) }
        DispatchQueue.main.async { result(bytes.map(FlutterStandardTypedData.init(bytes:))) }
      }
    default: result(FlutterMethodNotImplemented)
    }
  }

  static func share(_ call: FlutterMethodCall, _ view: NSView, _ result: FlutterResult) {
    let args = call.arguments as? [String: String] ?? [:]
    if call.method == "newShare" {
      let ext = UTType(mimeType: args["type"] ?? "")?.preferredFilenameExtension ?? "bin"
      return result(temporary(ext).path)
    }
    let items: [Any]
    if let path = args["path"] { items = [URL(fileURLWithPath: path)] }
    else if let text = args["text"] { items = [text] }
    else { return result(FlutterMethodNotImplemented) }
    NSSharingServicePicker(items: items).show(relativeTo: .zero, of: view, preferredEdge: .minY)
    result(nil)
  }
}
