import UIKit

/// The picture layer. The SVG stays on the phone and is drawn by the same Rust renderer as on
/// Android (crates/modori-art through crates/modori-art-ffi) at the exact size of the widget, so
/// it also works offline and in a dark theme. The renderer runs no script and reads no file or
/// address. Drawn pictures are kept as PNG files in the App Group, one per size and theme.
enum WidgetArt {
  /// The colors a phone fills in for `{{surface}}`, `{{text}}`, `{{muted}}`, `{{accent}}` and `{{line}}`.
  static let colors: [Bool: [String: String]] = [
    false: ["surface": "#FCFAF7", "text": "#141414", "muted": "#6B6862", "accent": "#D97757", "line": "#E5E2DC"],
    true: ["surface": "#151515", "text": "#F0EFEC", "muted": "#96958D", "accent": "#D97757", "line": "#292929"],
  ]
  /// A widget extension may use about 30 MB. One picture stays well below that.
  private static let budget: CGFloat = 6 * 1024 * 1024

  /// The first picture whose `when` fits this size.
  static func pick(_ widget: Json, _ size: CGSize) -> Json? {
    (widget["art"] as? [Json] ?? []).first { fits($0["when"] as? Json, size) }
  }

  static func image(_ art: Json, size: CGSize, scale: CGFloat, dark: Bool) -> UIImage? {
    let source = WidgetStore.svgFile(art["key"] as? String ?? "")
    guard size.width >= 1, size.height >= 1, let svg = try? String(contentsOf: source, encoding: .utf8) else {
      return nil
    }
    // A picture without theme colors looks the same in both themes.
    let themed = colors[false]!.keys.contains { svg.contains("{{\($0)}}") }
    let dark = themed && dark
    let scale = min(scale, sqrt(budget / (4 * size.width * size.height)))
    let stem = source.deletingPathExtension().lastPathComponent
    let name = String(format: "%@@%.0fx%.0f-%.2f-%@.png", stem, size.width, size.height, scale, dark ? "dark" : "light")
    let file = WidgetStore.artFolder.appendingPathComponent(name)
    if let saved = UIImage(contentsOfFile: file.path) { return UIImage(cgImage: saved.cgImage!, scale: scale, orientation: .up) }
    var filled = svg
    for (token, color) in colors[dark]! { filled = filled.replacingOccurrences(of: "{{\(token)}}", with: color) }
    guard let png = render(filled, size, scale) else { return nil }
    try? png.write(to: file, options: .atomic)
    return UIImage(data: png, scale: scale)
  }

  /// The app's own font, so text in a picture looks the same on every platform.
  private static func fonts(_ svg: String) -> [Data] {
    guard svg.contains("<text") else { return [] }
    return ["Regular", "Medium", "SemiBold", "Bold"].compactMap { weight in
      Bundle.main.url(forResource: "Pretendard-\(weight)", withExtension: "otf").flatMap { try? Data(contentsOf: $0) }
    }
  }

  static func render(_ svg: String, _ size: CGSize, _ scale: CGFloat) -> Data? {
    let svg = Data(svg.utf8)
    let fonts = fonts(String(decoding: svg, as: UTF8.self))
    var length = 0
    let out: UnsafeMutablePointer<UInt8>? = svg.withUnsafeBytes { source in
      withFonts(fonts, []) { list in
        modori_art_render(
          source.bindMemory(to: UInt8.self).baseAddress, source.count, Float(size.width), Float(size.height),
          Float(scale), list, list.count, &length)
      }
    }
    guard let out else { return nil }
    defer { modori_art_free(out, length) }
    return Data(bytes: out, count: length)
  }

  /// Keeps every font's bytes alive while Rust reads them.
  private static func withFonts<T>(_ rest: [Data], _ done: [ModoriBytes], _ body: ([ModoriBytes]) -> T) -> T {
    guard let first = rest.first else { return body(done) }
    return first.withUnsafeBytes { bytes in
      let entry = ModoriBytes(data: bytes.bindMemory(to: UInt8.self).baseAddress, len: bytes.count)
      return withFonts(Array(rest.dropFirst()), done + [entry], body)
    }
  }
}

/// `when:{"minWidth":240,"maxHeight":120}` in points, the iOS counterpart of Android's dp.
func fits(_ when: Json?, _ size: CGSize) -> Bool {
  guard let when else { return true }
  func at(_ key: String, _ or: Double) -> Double { (when[key] as? NSNumber)?.doubleValue ?? or }
  return size.width >= at("minWidth", 0) && size.width <= at("maxWidth", 9999) && size.height >= at("minHeight", 0)
    && size.height <= at("maxHeight", 9999)
}
