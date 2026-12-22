import Cocoa
import FlutterMacOS

/// The character on the desktop: a clear window that walks over the others.
/// The app draws the character itself and sends its pixels, so both always look the same.
final class DesktopPet: NSObject {
  private let channel: FlutterMethodChannel
  private weak var window: MainFlutterWindow?
  private var walk: PetWalk?

  init(_ messenger: FlutterBinaryMessenger, _ window: MainFlutterWindow) {
    self.window = window
    channel = FlutterMethodChannel(name: "modori/pet", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "supported":
      result(true)
    case "show":
      walk?.close()
      walk = nil
      guard let bytes = (args["frame"] as? FlutterStandardTypedData)?.data, let pixels = PetPixels(square: bytes),
            let screen = window?.screen ?? NSScreen.main ?? NSScreen.screens.first else { return result(false) }
      let next = PetWalk(pixels, on: screen, still: args["still"] as? Bool ?? false)
      next.ask = { [weak self] mood, seconds, side, done in
        self?.channel.invokeMethod("frame", arguments: ["mood": mood, "seconds": seconds, "side": side]) { reply in
          done((reply as? FlutterStandardTypedData).flatMap { PetPixels(square: $0.data) })
        }
      }
      next.open = { [weak self] reply in
        self?.window?.reveal()
        self?.channel.invokeMethod("open", arguments: reply)
      }
      next.home = { [weak self] in self?.channel.invokeMethod("home", arguments: nil) }
      guard next.start() else {
        next.close()
        return result(false)
      }
      walk = next
      result(true)
    case "hide":
      walk?.close()
      walk = nil
      result(nil)
    case "mood":
      walk?.tell(args["mood"] as? String ?? "idle", still: args["still"] as? Bool ?? false)
      result(nil)
    case "say":
      walk?.say(args["text"] as? String ?? "")
      result(nil)
    case "redraw":
      walk?.redraw()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

private final class PetPanel: NSPanel {
  init(size: NSSize) {
    super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
               backing: .buffered, defer: false)
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    level = .floating
    hidesOnDeactivate = false
    canHide = false
    ignoresMouseEvents = true
    isReleasedWhenClosed = false
    isExcludedFromWindowsMenu = true
    animationBehavior = .none
    collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
  }
  override var canBecomeKey: Bool { false }
  // It may stand partly above the top or beside the edge of a screen.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class PetView: NSView {
  var grab: (CGPoint) -> Void = { _ in }
  var drag: (CGPoint) -> Void = { _ in }
  var release: (CGVector, _ click: Bool) -> Void = { _, _ in }
  var press: () -> Void = {}
  var makeMenu: () -> NSMenu = { NSMenu() }

  private var start = CGPoint.zero
  private var moved = false
  private var trail: [(time: TimeInterval, point: CGPoint)] = []

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func menu(for event: NSEvent) -> NSMenu? { makeMenu() }

  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .button }
  override func accessibilityLabel() -> String? { productName }
  override func accessibilityHelp() -> String? { "대화 열기" }
  override func accessibilityPerformPress() -> Bool {
    press()
    return true
  }

  private func point(_ event: NSEvent) -> CGPoint { window?.convertPoint(toScreen: event.locationInWindow) ?? .zero }

  override func mouseDown(with event: NSEvent) {
    if event.modifierFlags.contains(.control) { return NSMenu.popUpContextMenu(makeMenu(), with: event, for: self) }
    start = point(event)
    moved = false
    trail = [(event.timestamp, start)]
    grab(start)
  }

  override func mouseDragged(with event: NSEvent) {
    guard !trail.isEmpty else { return }
    let point = point(event)
    if hypot(point.x - start.x, point.y - start.y) > 4 { moved = true }
    trail.append((event.timestamp, point))
    trail.removeAll { event.timestamp - $0.time > 0.1 }
    if moved { drag(point) }
  }

  override func mouseUp(with event: NSEvent) {
    guard !trail.isEmpty else { return }
    let first = trail.first { event.timestamp - $0.time <= 0.1 }
    trail = []
    guard let first else { return release(.zero, !moved) }
    let point = point(event)
    let time = max(event.timestamp - first.time, 1 / 120)
    release(CGVector(dx: (point.x - first.point.x) / time, dy: (point.y - first.point.y) / time), !moved)
  }
}

/// Runs the window: as often as something moves, and rarely while nothing does.
private final class PetWalk: NSObject {
  /// Points. A frame is the character with room around it for props.
  private static let frame: CGFloat = 175
  private static let foot: CGFloat = 0.78, head: CGFloat = 0.26
  private static let bodyHeight = frame * (foot - head)
  private static let size = NSSize(width: 340, height: 400)
  private static let ground: CGFloat = 60
  private static let art = NSSize(width: 300, height: 290)

  var ask: (_ mood: String, _ seconds: Double, _ side: Int, _ done: @escaping (PetPixels?) -> Void) -> Void = { $3(nil) }
  var open: (_ reply: Bool) -> Void = { _ in }
  var home: () -> Void = {}

  private let world: PetWorld
  private var body = PetBody()
  private let panel = PetPanel(size: size)
  private let view = PetView(frame: NSRect(origin: .zero, size: size))
  private let picture = CALayer(), shadow = CALayer(), bubble = CALayer()
  private var pixels: PetPixels
  private var drawn: PetPixels?
  /// Of the screen it stands on. Kept, because asking reads the profile's file.
  private var colors: CGColorSpace?

  private var timer: Timer?
  private var closed = false
  private var last = CACurrentMediaTime()
  private var clock: TimeInterval = 0
  private var before: CGPoint
  private var scanned: TimeInterval = -1, windowsMoved: TimeInterval = -1
  private var windows: [PetWindow] = []

  private var mood = "idle"
  private var asking = false, stale = true
  private var asked: TimeInterval = 0
  private var askedMood = ""
  private var greetUntil: TimeInterval = 1.8
  private var wokenByHand = false
  private var monitors: [Any] = []
  private var words: (text: String, reply: Bool)?
  private var reply: (text: String, until: TimeInterval)?

  init(_ pixels: PetPixels, on screen: NSScreen, still: Bool) {
    colors = screen.colorSpace?.cgColorSpace
    self.pixels = pixels.ready(for: colors)
    let area = screen.visibleFrame
    world = PetWorld(x: area.midX, y: area.maxY - 160)
    before = CGPoint(x: world.x, y: world.y)
    super.init()
    world.still = still || Self.reducesMotion
    view.wantsLayer = true
    for layer in [shadow, picture, bubble] {
      layer.contentsGravity = .resize
      view.layer?.addSublayer(layer)
    }
    shadow.contents = Self.shadowImage
    panel.contentView = view
    view.grab = { [weak self] point in
      guard let self else { return }
      self.wokenByHand = self.world.mode == .sleep
      self.world.grab(at: point)
      self.soon()
    }
    view.drag = { [weak self] point in self?.world.drag(to: point) }
    view.release = { [weak self] velocity, click in
      guard let self else { return }
      self.world.release(velocity: velocity)
      if self.wokenByHand { self.greetUntil = self.clock + 1.8 }
      self.wokenByHand = false
      if click {
        if !self.world.still { self.body.poke() }
        self.press()
      }
    }
    view.press = { [weak self] in
      guard let self else { return }
      if self.world.mode == .sleep { self.toggleSleep() }
      self.press()
    }
    view.makeMenu = { [weak self] in self?.menu() ?? NSMenu() }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(soon), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(soon), name: NSWindow.didChangeOcclusionStateNotification, object: panel)
    for name in [NSWindow.didChangeScreenNotification, NSWindow.didChangeScreenProfileNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(changeScreen), name: name, object: panel)
    }
  }

  private static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  func start() -> Bool {
    tick()
    // At rest it looks at the pointer only a few times a second: a quick press would go to the
    // window behind it. Watching the pointer move needs no permission, unlike watching keys.
    let moves: NSEvent.EventTypeMask = [.mouseMoved]
    monitors = [
      NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in self?.meet(NSEvent.mouseLocation) },
      NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] event in
        self?.meet(NSEvent.mouseLocation)
        return event
      },
    ].compactMap { $0 }
    panel.orderFrontRegardless()
    return panel.isVisible && drawn != nil
  }

  func close() {
    closed = true
    timer?.invalidate()
    timer = nil
    monitors.forEach(NSEvent.removeMonitor)
    monitors = []
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    NotificationCenter.default.removeObserver(self)
    panel.orderOut(nil)
  }

  // MARK: From the app

  private var asksStill = false

  func tell(_ mood: String, still: Bool) {
    self.mood = mood
    asksStill = still
    // Out of reach of the hub it sleeps; everything else but long waits keeps it in place to be seen.
    world.dozing = mood == "sleeping"
    world.attentive = !["idle", "sleeping", "supervising", "waiting"].contains(mood)
    soon()
  }

  func say(_ text: String) {
    guard !text.isEmpty else { return }
    reply = (text, clock + 7)
    if world.mode == .sleep { world.toggleSleep() }
    soon()
  }

  @objc private func changeScreen() {
    colors = panel.screen?.colorSpace?.cgColorSpace
    redraw()
  }

  func redraw() {
    stale = true
    soon()
  }

  private func press() {
    let answered = reply != nil
    reply = nil
    open(answered)
  }

  // MARK: Time

  @objc private func soon() { schedule(0) }

  private func schedule(_ delay: TimeInterval) {
    guard !closed else { return }
    timer?.invalidate()
    let timer = Timer(timeInterval: max(delay, 0.001), repeats: false) { [weak self] _ in self?.tick() }
    timer.tolerance = delay > 0.05 ? delay * 0.2 : 0
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  private var held: Bool {
    switch world.mode {
    case .held, .pulled: return true
    default: return false
    }
  }

  private var moving: Bool {
    switch world.mode {
    case .idle, .sleep: return !body.calm
    default: return true
    }
  }

  private func tick() {
    let now = CACurrentMediaTime()
    let dt = min(now - last, 0.25)
    last = now
    clock += dt
    // Behind a locked or dark screen nobody watches.
    if panel.isVisible, !panel.occlusionState.contains(.visible), !held {
      return schedule(1)
    }
    world.still = asksStill || Self.reducesMotion
    let pressed = NSEvent.pressedMouseButtons != 0
    scan(now, pressed: pressed)
    world.step(CGFloat(dt))
    for event in world.drainEvents() {
      switch event {
      case .landed(let height): body.land(from: height)
      case .popped: body.pop()
      case .woke: break
      }
    }
    let position = CGPoint(x: world.x, y: world.y)
    let speed = CGVector(dx: (position.x - before.x) / max(dt, 0.001), dy: (position.y - before.y) / max(dt, 0.001))
    before = position
    let wasPlain = body.plain
    if world.still, !held {
      body.rest()
    } else if moving || !body.plain {
      body.step(CGFloat(dt), mode: world.mode, stride: world.stride, speed: speed, bodyHeight: Self.bodyHeight)
    }

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if drawn == nil || !body.plain || !wasPlain { draw() }
    place(words: line())
    CATransaction.commit()

    let origin = NSPoint(x: position.x - Self.size.width / 2, y: position.y - Self.ground)
    if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    let pointer = NSEvent.mouseLocation
    meet(pointer)
    request()

    // The pointer must find it ready to be pressed, and a dragged window must carry it along.
    let near = panel.frame.insetBy(dx: -60, dy: -60).contains(pointer)
    if case .walk = world.mode { return schedule(1.0 / 30) }
    schedule(moving || pressed && world.support?.isFloor == false || now - windowsMoved < 0.6 ? 1.0 / 60
             : near ? 1.0 / 20 : 1 / rate)
  }

  /// How often the face changes. The slow breath of rest needs little.
  private var rate: Double {
    if world.still { return 2 }
    switch pose {
    case "sleeping": return 3
    case "idle": return 7
    default: return 20
    }
  }

  private var pose: String {
    if held { return world.mode == .held ? "embarrassed" : "idle" }
    if world.mode == .sleep { return "sleeping" }
    if case .splat = world.mode { return "idle" }
    if ["idle", "sleeping"].contains(mood), clock < greetUntil { return "greeting" }
    if mood == "sleeping" { return "idle" }
    return mood
  }

  private func request() {
    let pose = pose
    let changed = pose != askedMood || stale
    guard !asking, changed || !world.still && clock - asked >= 0.8 / rate else { return }
    // Standing still it shows the settled pose at once.
    let seconds = changed ? (world.still ? 1.2 : 0.02) : min(clock - asked, 0.2)
    let settling = world.still && changed && pose != askedMood
    asking = true
    stale = false
    asked = clock
    askedMood = pose
    let scale = panel.screen?.backingScaleFactor ?? 2
    ask(pose, seconds, Int((Self.frame * scale).rounded())) { [weak self] next in
      guard let self, !self.closed else { return }
      self.asking = false
      guard let next else { return }
      self.pixels = next.ready(for: self.colors)
      // The first frame of a pose starts it, the second is where it leads.
      if settling { self.stale = true }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      self.draw()
      CATransaction.commit()
      if settling { self.soon() }
    }
  }

  private func scan(_ now: TimeInterval, pressed: Bool) {
    // Windows are moved with a button held, or by a program now and then.
    let every = pressed && world.support?.isFloor == false || now - windowsMoved < 0.6 ? 1.0 / 60 : moving ? 0.2 : 0.5
    guard now - scanned >= every * 0.9 else { return }
    scanned = now
    let next = Self.visibleWindows()
    if next != windows {
      windows = next
      windowsMoved = now
    }
    world.observe(windows: next, screens: NSScreen.screens.map(\.visibleFrame))
  }

  private static func visibleWindows() -> [PetWindow] {
    guard let primary = NSScreen.screens.first,
          let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return [] }
    return list.compactMap { info in
      // The pet's own window floats on another layer.
      guard info[kCGWindowLayer as String] as? Int == 0, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
            let id = info[kCGWindowNumber as String] as? Int, let bounds = info[kCGWindowBounds as String] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
      return PetWindow(id: id, frame: CGRect(x: frame.minX, y: primary.frame.maxY - frame.maxY,
                                             width: frame.width, height: frame.height))
    }
  }

  // MARK: Picture

  private var artFrame: CGRect {
    CGRect(x: (Self.size.width - Self.art.width) / 2, y: 20, width: Self.art.width, height: Self.art.height)
  }

  private func draw() {
    if body.plain, let image = pixels.image {
      let side = Self.frame
      drawn = pixels
      picture.contents = image
      picture.frame = CGRect(x: (Self.size.width - side) / 2, y: Self.ground - side * (1 - Self.foot), width: side, height: side)
      return
    }
    let scale = CGFloat(pixels.width) / Self.frame
    let next = pixels.warped(
      by: body, width: Int(Self.art.width * scale), height: Int(Self.art.height * scale),
      ground: Int((artFrame.maxY - Self.ground) * scale), foot: Self.foot, head: Self.head, scale: scale)
    guard let image = next.image else { return }
    drawn = next
    picture.contents = image
    picture.frame = artFrame
  }

  private func place(words next: (text: String, reply: Bool)?) {
    let width = 104 * body.width(at: 0)
    shadow.isHidden = world.support == nil
    shadow.frame = CGRect(x: Self.size.width / 2 - width / 2, y: Self.ground - 7, width: width, height: 14)
    if next?.text != words?.text {
      words = next
      if let next {
        let image = Self.bubbleImage(next.text)
        bubble.contents = image
        bubble.bounds.size = image.size
      }
      bubble.isHidden = next == nil
    }
    guard words != nil else {
      bubble.isHidden = true
      return
    }
    let size = bubble.bounds.size
    let top = Self.ground + Self.bodyHeight * body.height + 14
    // Under the top of a screen the bubble stands beside the head instead of outside.
    bubble.frame = CGRect(x: min(max(Self.size.width / 2 + body.lean - size.width / 2, 2), Self.size.width - size.width - 2),
                          y: min(top, Self.size.height - size.height), width: size.width, height: size.height).integral
  }

  private func line() -> (text: String, reply: Bool)? {
    if let reply {
      if clock < reply.until { return (reply.text, true) }
      self.reply = nil
    }
    return mood == "thinking" ? ("생각 중", false) : nil
  }

  private func meet(_ pointer: CGPoint) {
    guard !held else { return }
    let through = !covers(pointer)
    if panel.ignoresMouseEvents != through { panel.ignoresMouseEvents = through }
  }

  /// Only the body and its bubble take the pointer. Everything around belongs to what is behind.
  private func covers(_ screen: CGPoint) -> Bool {
    let point = CGPoint(x: screen.x - panel.frame.minX, y: screen.y - panel.frame.minY)
    if words != nil, bubble.frame.insetBy(dx: 6, dy: 6).contains(point) { return true }
    let shown = picture.frame
    guard let drawn, shown.contains(point) else { return false }
    let scale = CGFloat(drawn.width) / shown.width
    return drawn.alpha(x: Int((point.x - shown.minX) * scale), y: Int((shown.maxY - point.y) * scale)) > 60
  }

  private static let shadowImage = NSImage(size: NSSize(width: 104, height: 14), flipped: false) { area in
    guard let context = NSGraphicsContext.current?.cgContext,
          let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                    colors: [NSColor.black.withAlphaComponent(0.34).cgColor, NSColor.black.withAlphaComponent(0).cgColor] as CFArray,
                                    locations: [0, 1]) else { return false }
    context.translateBy(x: area.midX, y: area.midY)
    context.scaleBy(x: 1, y: area.height / area.width)
    context.drawRadialGradient(gradient, startCenter: .zero, startRadius: area.width * 0.2, endCenter: .zero,
                               endRadius: area.width / 2, options: .drawsBeforeStartLocation)
    return true
  }

  private static func bubbleImage(_ words: String) -> NSImage {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineBreakStrategy = .hangulWordPriority
    let text = NSAttributedString(string: words, attributes: [
      .font: NSFont.systemFont(ofSize: 13, weight: .medium),
      .foregroundColor: NSColor(srgbRed: 0.106, green: 0.106, blue: 0.106, alpha: 1), .paragraphStyle: style,
    ])
    let fit = text.boundingRect(with: NSSize(width: 220, height: 80), options: [.usesLineFragmentOrigin])
    let margin: CGFloat = 8, tail: CGFloat = 7
    let box = NSRect(x: margin, y: margin + tail, width: ceil(fit.width) + 26, height: ceil(fit.height) + 16)
    return NSImage(size: NSSize(width: box.maxX + margin, height: box.maxY + margin), flipped: false) { area in
      let shape = NSBezierPath(roundedRect: box, xRadius: 15, yRadius: 15)
      let point = NSBezierPath()
      point.move(to: NSPoint(x: area.midX - 7, y: box.minY + 1))
      point.line(to: NSPoint(x: area.midX, y: box.minY - tail))
      point.line(to: NSPoint(x: area.midX + 7, y: box.minY + 1))
      point.close()
      shape.append(point)
      shape.windingRule = .nonZero
      NSGraphicsContext.saveGraphicsState()
      let soft = NSShadow()
      soft.shadowColor = .black.withAlphaComponent(0.22)
      soft.shadowBlurRadius = 6
      soft.shadowOffset = NSSize(width: 0, height: -2)
      soft.set()
      NSColor.white.setFill()
      shape.fill()
      NSGraphicsContext.restoreGraphicsState()
      text.draw(with: box.insetBy(dx: 13, dy: 8), options: [.usesLineFragmentOrigin])
      return true
    }
  }

  // MARK: Menu

  private func menu() -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    func add(_ title: String, _ action: Selector) -> NSMenuItem {
      let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
      item.target = self
      return item
    }
    _ = add("대화 열기", #selector(openChat))
    add(world.mode == .sleep ? "깨우기" : "재우기", #selector(toggleSleep)).isEnabled = world.support != nil
    menu.addItem(.separator())
    _ = add("앱으로 들여보내기", #selector(goHome))
    return menu
  }

  @objc private func openChat() { press() }
  @objc private func toggleSleep() {
    if world.mode == .sleep { greetUntil = clock + 1.8 }
    world.toggleSleep()
    soon()
  }
  @objc private func goHome() { home() }
}
