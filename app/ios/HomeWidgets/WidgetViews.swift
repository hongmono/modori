import AppIntents
import SwiftUI
import UIKit
import WidgetKit

extension Color {
  init(hex: UInt32) {
    self.init(
      .sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255,
      opacity: Double(hex >> 24 & 0xFF) / 255)
  }
  /// `#RRGGBB` from a definition.
  init?(definition: Any?) {
    guard let hex = definition as? String, hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16)
    else { return nil }
    self.init(hex: 0xFF00_0000 | value)
  }
}

/// The colors of the Android widget resources, for the card and for light text over a photo.
struct WidgetLook {
  var card, text, muted, accent, line, off, on, onIcon, onWord, danger, action, onAction, backing: Color
  var shadow = false

  static let day = WidgetLook(
    card: Color(hex: 0xFFFC_FAF7), text: Color(hex: 0xFF14_1414), muted: Color(hex: 0xFF6B_6862),
    accent: Color(hex: 0xFFD9_7757), line: Color(hex: 0xFFE5_E2DC), off: Color(hex: 0xFFEF_EDE9), on: Color(hex: 0xFFFF_E388),
    onIcon: Color(hex: 0xFF14_1414), onWord: Color(hex: 0xFFD9_7757), danger: Color(hex: 0xFFC0_453A),
    action: Color(hex: 0xFF14_1414), onAction: Color(hex: 0xFFFF_FFFF), backing: Color(hex: 0x80FF_FFFF))
  static let night = WidgetLook(
    card: Color(hex: 0xFF15_1515), text: Color(hex: 0xFFF0_EFEC), muted: Color(hex: 0xFF96_958D),
    accent: Color(hex: 0xFFD9_7757), line: Color(hex: 0xFF29_2929), off: Color(hex: 0xFF24_2424), on: Color(hex: 0xFFF6_D56E),
    onIcon: Color(hex: 0xFF14_1414), onWord: Color(hex: 0xFF96_958D), danger: Color(hex: 0xFFE5_7367),
    action: Color(hex: 0xFFF0_EFEC), onAction: Color(hex: 0xFF0B_0B0B), backing: Color(hex: 0x5900_0000))
  static let over = WidgetLook(
    card: Color(hex: 0xFF15_1515), text: Color(hex: 0xFFFF_FFFF), muted: Color(hex: 0xE6FF_FFFF),
    accent: Color(hex: 0xFFFF_FFFF), line: Color(hex: 0x4DFF_FFFF), off: Color(hex: 0x7314_1414), on: Color(hex: 0xFFFF_E388),
    onIcon: Color(hex: 0xFF14_1414), onWord: Color(hex: 0xE6FF_FFFF), danger: Color(hex: 0xFFFF_D0C9),
    action: Color(hex: 0xFF14_1414), onAction: Color(hex: 0xFFFF_FFFF), backing: Color(hex: 0x5900_0000), shadow: true)

  /// `text` is auto, light or dark. Over a photo the quieter colors would be too faint.
  static func of(_ style: Json, dark: Bool) -> WidgetLook {
    let tone = style["text"] as? String ?? "auto"
    if tone == "light" { return over }
    if tone == "dark" {
      var look = day
      look.muted = Color(hex: 0xFF5A_5751)
      return look
    }
    var look = dark ? night : day
    if background(style) < 100 {
      look.muted = look.text
      look.onWord = look.text
    }
    return look
  }
  static func background(_ style: Json) -> Int { min(max((style["background"] as? NSNumber)?.intValue ?? 100, 0), 100) }
}

/// The Android font scale for the iPhone text size setting, kept within 0.85 and 2 like Android.
func fontScale(_ size: DynamicTypeSize) -> CGFloat {
  let scale: CGFloat =
    switch size {
    case .xSmall: 0.82
    case .small: 0.88
    case .medium: 0.94
    case .large: 1
    case .xLarge: 1.12
    case .xxLarge: 1.24
    case .xxxLarge: 1.35
    case .accessibility1: 1.6
    case .accessibility2: 1.9
    default: 2
    }
  return min(max(scale, 0.85), 2)
}

/// Draws one widget from the hub's feed at the size of the home-screen widget. The layout rules
/// are Android's HomeWidgetViews.kt, by way of the Flutter copy in hub_widget.dart.
struct HubWidgetView: View {
  let widget: Json
  let size: CGSize
  let now: Date
  let note: String?
  let dim: Bool
  let art: UIImage?
  let look: WidgetLook
  let scale: CGFloat

  var body: some View {
    let layout = WidgetLayout(widget: widget, width: size.width, height: size.height, now: now, look: look, scale: scale)
    let space = size.height - (note == nil ? 0 : 10 + 16 * scale)
    let first = layout.nodes[widget["root"] as? String ?? "root"]
    ZStack(alignment: .top) {
      if let art {
        Image(uiImage: art).resizable().frame(width: size.width, height: size.height)
          .accessibilityLabel(text(WidgetArt.pick(widget, size) ?? [:], "alt"))
          .accessibilityHidden(text(WidgetArt.pick(widget, size) ?? [:], "alt").isEmpty)
      }
      VStack(spacing: 0) {
        Group {
          if let first {
            if text(first, "component") == "Canvas" { layout.canvas(first, space) } else { layout.body(first, space) }
          }
        }
        .frame(width: size.width, height: space)
        .opacity(dim ? 0.5 : 1)
        if let note {
          // Tapping the note tries again, as on Android.
          Button(intent: RefreshWidgets()) {
            layout.say(note, 12, look.muted, align: .center)
          }
          .buttonStyle(.plain)
          .padding(.horizontal, 16)
          .padding(.bottom, 10)
        }
      }
    }
    .frame(width: size.width, height: size.height, alignment: .top)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(text(widget, "title"))
  }
}

/// Uses the small look first, then leaves out titles and extras that do not fit.
final class WidgetLayout {
  static let backed: Set<String> = ["Heading", "Text", "KeyValue", "Progress", "List", "Countdown"]
  static let row: CGFloat = 32
  static let minClock: CGFloat = 14

  let widget: Json
  let id: String
  let nodes: [String: Json]
  let look: WidgetLook
  let scale: CGFloat
  let backing: Bool
  let now: Date
  var width: CGFloat
  var height: CGFloat
  /// Small sizes put a toggle's words beside its icon and use a smaller countdown.
  var tight = false

  init(widget: Json, width: CGFloat, height: CGFloat, now: Date, look: WidgetLook, scale: CGFloat) {
    self.widget = widget
    id = text(widget, "id")
    var nodes: [String: Json] = [:]
    for node in WidgetStore.components(widget) { nodes[text(node, "id")] = node }
    self.nodes = nodes
    self.width = width
    self.height = height
    self.now = now
    self.look = look
    self.scale = scale
    backing = (widget["style"] as? Json)?["backing"] as? Bool == true
  }

  func kind(_ node: Json) -> String { text(node, "component") }
  func number(_ node: Json, _ key: String, _ or: CGFloat) -> CGFloat {
    (node[key] as? NSNumber).map { CGFloat($0.doubleValue) } ?? or
  }
  func items(_ node: Json) -> [Json] { node["items"] as? [Json] ?? [] }

  func children(_ node: Json) -> [Json] {
    (node["children"] as? [Any] ?? []).compactMap { nodes["\($0)"] }
      .filter { fits($0["when"] as? Json, CGSize(width: width, height: height)) }
      // Without words for an empty list, a list that has nothing left takes no space.
      .filter { !(kind($0) == "List" && text($0, "empty").isEmpty && $0["skip"] != nil && rows($0).isEmpty) }
  }

  func padding(_ node: Json) -> CGFloat { backing && Self.backed.contains(kind(node)) ? 16 : 0 }
  func beside(_ list: [Json], _ width: CGFloat) -> Bool { width >= CGFloat(list.count) * (tight ? 96 : 60) }

  func cost(_ node: Json, _ width: CGFloat) -> CGFloat {
    let s = scale
    let value: CGFloat
    switch kind(node) {
    case "Column": value = children(node).reduce(0) { $0 + cost($1, width) }
    case "Row":
      let list = children(node)
      let each = list.map { cost($0, width / CGFloat(max(list.count, 1))) }
      value = each.isEmpty ? 0 : beside(list, width) ? each.max()! : each.reduce(0, +)
    case "Heading": value = 6 + 17 * s * number(node, "size", 13) / 13
    case "KeyValue": value = 8 + 20 * s
    case "Progress": value = 20 + 18 * s
    case "Countdown":
      value =
        (tight ? 28 : 35) * s * number(node, "size", 28) / 28 + (text(node, "label").isEmpty ? 0 : 17 * s)
        + (stacked(node, width) ? 21 * s : 0) + (tight ? 0 : 15)
    case "Toggle":
      value =
        text(node, "look") == "area"
        ? 24 : (tight ? max(48, 35 * s) : 62 + 35 * s) + (wraps(node, width) ? 16 * s : 0)
    case "Button": value = text(node, "look") == "area" ? 24 : 50
    case "List": value = Self.row * s
    default: value = 4 + 20 * s * number(node, "size", 15) / 15
    }
    return padding(node) + value
  }

  func state(_ node: Json) -> String { WidgetStore.state(id, node, now: now) }
  func wraps(_ node: Json, _ width: CGFloat) -> Bool {
    node["enabled"] as? Bool != false && width - (tight ? 48 : 0) < 90 * scale && state(node) == "failed"
  }

  /// The event goes below the time left when there is no room for both side by side.
  func stacked(_ node: Json, _ width: CGFloat) -> Bool {
    guard node["items"] != nil else { return false }
    guard let next = upcoming(node) else { return width < 240 }
    return width < 240 || measure(WidgetTime.left(next.1, now), Self.minClock + 4) > width - besideEvent(next.0)
  }
  func besideEvent(_ event: Json) -> CGFloat {
    16 + measure(WidgetTime.label(event, now), 14) + min(measure(text(event, "title"), 16), 150)
  }
  /// Width in points. The margin covers small differences in how text is drawn.
  func measure(_ value: String, _ size: CGFloat, _ weight: UIFont.Weight = .bold) -> CGFloat {
    let font = UIFont.systemFont(ofSize: size * scale, weight: weight)
    return (value as NSString).size(withAttributes: [.font: font]).width * 1.06
  }

  func select(_ all: [Json], _ width: CGFloat, _ height: CGFloat) -> [Json] {
    var shown = all
    func total() -> CGFloat { shown.reduce(0) { $0 + cost($1, width) } }
    if total() > height { tight = true }
    while total() > height && shown.count > 1 {
      guard
        let extra = shown.firstIndex(where: { ["Heading", "Text"].contains(kind($0)) })
          ?? shown.lastIndex(where: { ["List", "KeyValue", "Progress"].contains(kind($0)) })
      else { break }
      shown.remove(at: extra)
    }
    return shown
  }

  func body(_ first: Json, _ space: CGFloat) -> AnyView {
    let all = kind(first) == "Column" ? children(first) : [first]
    let inner = width - 32
    let shown = select(all, inner, space - 24)
    // A title stays at the top. Buttons sit in the middle of the rest and a list starts right below.
    let title = shown.count > 1 && kind(shown[0]) == "Heading" ? shown[0] : nil
    let rest = title == nil ? shown : Array(shown.dropFirst())
    let top = title != nil && rest.contains { ["List", "Countdown"].contains(kind($0)) }
    let left = space - 24 - (title.map { cost($0, inner) } ?? 0)
    let titleViews = title.map { views($0, inner, 0) } ?? []
    let restViews = column(rest, inner, left)
    return AnyView(
      VStack(alignment: .leading, spacing: 0) {
        stack(titleViews)
        fill(restViews, top ? .top : .center)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
    )
  }

  func canvas(_ first: Json, _ space: CGFloat) -> AnyView {
    var boxes: [(CGRect, [AnyView])] = []
    for child in children(first) {
      guard let box = child["box"] as? [Any], box.count == 4 else { continue }
      func at(_ i: Int) -> CGFloat { CGFloat((box[i] as? NSNumber)?.doubleValue ?? 0) / 100 }
      let frame = CGRect(x: width * at(0), y: space * at(1), width: width * at(2), height: space * at(3))
      tight = false
      boxes.append((frame, column(select([child], frame.width, frame.height), frame.width, frame.height)))
    }
    return AnyView(
      ZStack(alignment: .topLeading) {
        ForEach(Array(boxes.enumerated()), id: \.offset) { _, box in
          self.fill(box.1, .center)
            .frame(width: box.0.width, height: box.0.height)
            .offset(x: box.0.minX, y: box.0.minY)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    )
  }

  func stack(_ list: [AnyView]) -> some View {
    VStack(alignment: .leading, spacing: 0) { ForEach(Array(list.enumerated()), id: \.offset) { $0.element } }
  }

  /// Content that does not fit is cut off at the edge.
  func fill(_ list: [AnyView], _ alignment: Alignment) -> some View {
    stack(list)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
      .clipped()
  }

  /// Lists take the space that is left.
  func column(_ shown: [Json], _ width: CGFloat, _ height: CGFloat) -> [AnyView] {
    let total = shown.reduce(0) { $0 + cost($1, width) }
    let lists = shown.filter { kind($0) == "List" }.count
    let spare = max(height - total, 0) / CGFloat(max(lists, 1))
    var out: [AnyView] = []
    for (i, node) in shown.enumerated() {
      let space = cost(node, width) - padding(node) + (kind(node) == "List" ? spare : 0)
      let parts =
        kind(node) == "Countdown" ? [countdown(node, width, i < shown.count - 1 && !tight)] : views(node, width, space)
      if !backing || !Self.backed.contains(kind(node)) {
        out += parts
      } else {
        out.append(
          AnyView(
            stack(parts).padding(8).frame(maxWidth: .infinity, alignment: .leading)
              .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(look.backing))))
      }
    }
    return out
  }

  func say(
    _ value: String, _ size: CGFloat, _ color: Color, weight: Font.Weight = .regular, align: TextAlignment = .leading,
    lines: Int = 1, node: Json? = nil, grow: Bool = true
  ) -> AnyView {
    var size = size, color = color, align = align
    if let node {
      if let s = node["size"] as? NSNumber { size = CGFloat(s.doubleValue) }
      if let c = Color(definition: node["color"]) { color = c }
      switch node["align"] as? String {
      case "center": align = .center
      case "end": align = .trailing
      default: break
      }
    }
    let frame: Alignment = align == .center ? .center : align == .trailing ? .trailing : .leading
    let words = Text(value)
        .font(.system(size: size * scale, weight: weight))
        .foregroundStyle(color)
        .lineLimit(lines)
        .truncationMode(.tail)
        .multilineTextAlignment(align)
        .shadow(color: look.shadow ? .black.opacity(0.5) : .clear, radius: 4, x: 0, y: 2)
    return grow ? AnyView(words.frame(maxWidth: .infinity, alignment: frame)) : AnyView(words)
  }

  func views(_ node: Json, _ width: CGFloat, _ space: CGFloat) -> [AnyView] {
    switch kind(node) {
    case "Column": return column(children(node), width, space)
    case "Row":
      let list = children(node)
      // Buttons stay side by side when stacking them would cut one off.
      if !beside(list, width) && list.reduce(0, { $0 + cost($1, width) }) <= space { return column(list, width, space) }
      let cells = list.map { stack(column([$0], width / CGFloat(list.count), space)) }
      return [
        AnyView(
          HStack(alignment: .center, spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { $0.element.frame(maxWidth: .infinity) }
          })
      ]
    case "Heading":
      return [AnyView(say(text(node, "text"), 13, look.muted, weight: .medium, node: node).padding(.bottom, 6))]
    case "Text":
      return [
        AnyView(
          say(text(node, "text"), 15, look.text, weight: look.shadow ? .medium : .regular, node: node).padding(.vertical, 2))
      ]
    case "KeyValue":
      return [
        AnyView(
          HStack(spacing: 8) {
            say(text(node, "key"), 14, look.muted)
            say(text(node, "value"), 15, look.text, weight: .medium, align: .trailing, grow: false).layoutPriority(1)
          }
          .padding(.vertical, 4))
      ]
    case "Progress":
      let raw = (node["value"] as? NSNumber)?.doubleValue ?? Double(text(node, "value")) ?? 0
      let value = min(max(raw, 0), 100)
      let (bar, track) = (look.accent, look.line)
      return [
        AnyView(
          VStack(spacing: 6) {
            HStack(spacing: 0) {
              say(text(node, "label"), 13, look.muted)
              say("\(Int(value))%", 13, look.text, weight: .medium, grow: false).fixedSize()
            }
            GeometryReader { box in
              ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(bar).frame(width: box.size.width * value / 100)
              }
            }
            .frame(height: 6)
          }
          .padding(.vertical, 4))
      ]
    case "List": return list(node, width, space)
    case "Countdown": return [countdown(node, width, false)]
    case "Toggle": return [toggle(node, width)]
    case "Button": return [button(node)]
    default: return []
    }
  }

  func rows(_ node: Json) -> [Json] {
    let today = text(node, "day") == "today"
    var coming = items(node).filter {
      (WidgetTime.end($0).map { $0 > now } ?? true) && (!today || WidgetTime.today($0, now))
    }
    // A stable sort keeps the hub's order for rows without a time.
    func at(_ r: Json) -> Date { WidgetTime.parse(text(r, "start"))?.at ?? .distantFuture }
    coming = coming.enumerated().sorted { a, b in
      let (x, y) = (at(a.element), at(b.element))
      return x != y ? x < y : a.offset < b.offset
    }.map(\.element)
    // The event already shown by a countdown does not appear twice.
    guard text(node, "skip") == "next" else { return coming }
    var next: (Int, Date)?
    for (i, row) in coming.enumerated() {
      guard let start = WidgetTime.parse(text(row, "start")), !start.allDay, start.at > now else { continue }
      if next == nil || start.at < next!.1 { next = (i, start.at) }
    }
    if let next { coming.remove(at: next.0) }
    return coming
  }

  func list(_ node: Json, _ width: CGFloat, _ space: CGFloat) -> [AnyView] {
    let shown = rows(node)
    if shown.isEmpty {
      return [say(text(node, "empty").isEmpty ? "표시할 내용이 없어요" : text(node, "empty"), 15, look.muted, lines: 3)]
    }
    let wanted = min(shown.count, (node["max"] as? NSNumber)?.intValue ?? 20)
    let roomy = CGFloat(wanted) * 44 * scale <= space
    let count = roomy ? wanted : min(max(Int((space / (Self.row * scale)).rounded(.down)), 1), wanted)
    return shown.prefix(count).map { row in
      let time = WidgetTime.label(row, now)
      let detail = text(row, "detail")
      return AnyView(
        HStack(spacing: 0) {
          if !time.isEmpty {
            say(time, 14, look.muted, grow: false).fixedSize().frame(minWidth: 56, alignment: .leading).padding(.trailing, 8)
          }
          say(text(row, "title"), 15, look.text)
          if width >= 240 && !detail.isEmpty {
            say(detail, 13, look.muted, grow: false).frame(width: min(measure(detail, 13, .regular), 120), alignment: .trailing)
              .padding(.leading, 8)
          }
        }
        .frame(height: (roomy ? 44 : Self.row) * scale))
    }
  }

  func upcoming(_ node: Json) -> (Json, Date)? {
    if node["items"] != nil {
      return WidgetTime.next(items(node).filter { text(node, "day") != "today" || WidgetTime.today($0, now) }, now)
    }
    guard let at = WidgetTime.parse(text(node, "value"))?.at, at > now else { return nil }
    return ([:], at)
  }

  func countdown(_ node: Json, _ width: CGFloat, _ divider: Bool) -> AnyView {
    guard let next = upcoming(node) else {
      return say(text(node, "empty").isEmpty ? "—" : text(node, "empty"), 15, look.muted, lines: 3)
    }
    let isStacked = stacked(node, width)
    let left = WidgetTime.left(next.1, now)
    let room = width - (padding(node) > 0 ? 24 : 0) - (isStacked || node["items"] == nil ? 0 : besideEvent(next.0))
    // The time left is never cut off. It gets smaller instead.
    var size = number(node, "size", 28) * (tight ? 20.0 / 28 : 1)
    while size > Self.minClock && measure(left, size) > room { size -= 1 }
    let title = text(next.0, "title")
    let time = WidgetTime.label(next.0, now)
    var clockNode = node
    clockNode["size"] = size
    let beside = !isStacked && !title.isEmpty
    // Alone on its line the time left keeps its alignment. Beside an event it is as wide as its text.
    let clock = beside ? AnyView(say(left, size, look.text, weight: .bold, node: clockNode, grow: false).fixedSize())
      : say(left, size, look.text, weight: .bold, node: clockNode)
    return AnyView(
      VStack(alignment: .leading, spacing: 0) {
        if !text(node, "label").isEmpty { say(text(node, "label"), 13, look.muted) }
        HStack(alignment: .firstTextBaseline, spacing: 0) {
          clock
          if beside {
            Spacer(minLength: 0)
            say(time, 14, look.shadow ? look.text : look.accent, weight: .medium, grow: false).fixedSize().padding(.leading, 8)
            say(title, 16, look.text, weight: .medium, grow: false)
              .frame(width: min(measure(title, 16, .medium), 150), alignment: .leading).padding(.leading, 8)
          }
        }
        if isStacked && !title.isEmpty {
          say("\(time) \(title)".trimmingCharacters(in: .whitespaces), 16, look.text, weight: .medium)
        }
        if divider { Rectangle().fill(look.line).frame(height: 1).padding(.top, 10).padding(.bottom, 4) }
      })
  }

  func toggle(_ node: Json, _ width: CGFloat) -> AnyView {
    let on = node["value"] as? Bool == true
    let current = state(node)
    let words = on ? "켜짐" : "꺼짐"
    let enabled = node["enabled"] as? Bool != false
    let detail =
      current == "pending" ? "바꾸는 중" : !enabled ? "연결 끊김" : current == "failed" ? "바꾸지 못했어요" : words
    let spoken = current == "failed" && enabled ? "\(words), \(detail)" : detail
    let action = enabled && current != "pending" ? node[on ? "off" : "on"] as? String : nil
    if text(node, "look") == "area" { return area(node, detail == words ? "" : detail, spoken, action) }
    let lit = on && enabled
    let failed = current == "failed" && enabled
    let detailColor = failed ? look.danger : lit && current == "idle" && !look.shadow ? look.onWord : look.muted
    let side: CGFloat = tight ? 40 : 52
    let icon = ZStack {
      Circle().fill(lit ? look.on : look.off)
      Image(systemName: text(node, "icon") == "light" ? "lightbulb" : "power")
        .font(.system(size: tight ? 18 : 22, weight: .medium))
        .foregroundStyle((lit ? look.onIcon : look.shadow ? look.text : look.muted).opacity(enabled ? 1 : 0.43))
    }
    .frame(width: side, height: side)
    // Split at the space, so that a narrow or enlarged label never loses its end.
    let narrow = width - (tight ? 48 : 0) < 90 * scale
    let shown =
      !narrow || current != "failed" || !enabled
      ? detail : 4 * 12 * scale * 0.83 > width - 6 - (tight ? 48 : 0) ? "실패" : detail.replacingOccurrences(of: " ", with: "\n")
    let label = say(text(node, "label"), 14, look.text, weight: .medium, align: tight ? .leading : .center)
    let status = say(shown, 12, detailColor, align: tight ? .leading : .center, lines: 2)
    let body: AnyView =
      tight
      ? AnyView(
        HStack(spacing: 8) {
          icon
          VStack(alignment: .leading, spacing: 0) {
            label
            status
          }
        }
        .frame(minHeight: 48))
      : AnyView(
        VStack(spacing: 0) {
          icon
          Spacer().frame(height: 6)
          label
          status
        }
        .padding(.vertical, 2))
    return press(node, spoken, action, body)
  }

  func button(_ node: Json) -> AnyView {
    let current = state(node)
    let detail = current == "pending" ? "처리하는 중" : current == "failed" ? "처리하지 못했어요" : ""
    let action = current != "pending" ? node["action"] as? String : nil
    if text(node, "look") == "area" { return area(node, detail, detail, action) }
    let primary = node["primary"] as? Bool == true
    return press(
      node, detail, action,
      AnyView(
        say(detail.isEmpty ? text(node, "label") : detail, 14, primary ? look.onAction : look.text, weight: .medium, align: .center)
          .padding(.horizontal, 14)
          .frame(maxWidth: .infinity, minHeight: 44)
          .background(Capsule().fill(primary ? look.action : look.off))
          .padding(.vertical, 3)))
  }

  /// Only a touch target, for a button that the picture already shows. A result still appears in words.
  func area(_ node: Json, _ detail: String, _ spoken: String, _ action: String?) -> AnyView {
    press(
      node, spoken, action,
      AnyView(
        ZStack {
          if !detail.isEmpty {
            say(detail, 12, look.muted, grow: false).fixedSize()
              .padding(.horizontal, 8).padding(.vertical, 3)
              .background(Capsule().fill(look.backing))
          }
        }
        .frame(maxWidth: .infinity, minHeight: 24)
        .contentShape(Rectangle())))
  }

  func press(_ node: Json, _ detail: String, _ action: String?, _ child: AnyView) -> AnyView {
    let label = [text(node, "label"), detail].filter { !$0.isEmpty }.joined(separator: ", ")
    let control = text(node, "id")
    // A pending control still swallows the touch so that the app does not open by accident.
    let button: AnyView =
      if let action {
        AnyView(
          Button(intent: PressControl(widget: id, control: control, action: action)) { child.contentShape(Rectangle()) }
            .buttonStyle(.plain))
      } else {
        AnyView(Button(intent: RefreshWidgets()) { child.contentShape(Rectangle()) }.buttonStyle(.plain))
      }
    return AnyView(button.accessibilityLabel(label))
  }
}
