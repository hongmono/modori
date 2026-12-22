import Accelerate
import Cocoa
import FlutterMacOS
import IOSurface

/// The character on the desktop: a clear window that walks over the others.
/// The app draws the character itself and sends its pixels, so both always look the same.
final class DesktopPet: NSObject {
  private let channel: FlutterMethodChannel
  private let frames: FlutterBasicMessageChannel
  private weak var window: MainFlutterWindow?
  private var walk: PetWalk?

  init(_ messenger: FlutterBinaryMessenger, _ window: MainFlutterWindow) {
    self.window = window
    channel = FlutterMethodChannel(name: "modori/pet", binaryMessenger: messenger)
    frames = FlutterBasicMessageChannel(name: "modori/pet/frame", binaryMessenger: messenger, codec: FlutterBinaryCodec.sharedInstance())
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
      let next = PetWalk(pixels, on: screen, still: args["still"] as? Bool ?? false, size: args["size"] as? Double ?? 1,
                         rounds: args["rounds"] as? [String: Double] ?? [:])
      next.ask = { [weak self] mood, seconds, side, part, done in
        var ask = withUnsafeBytes(of: seconds.bitPattern.littleEndian) { Data($0) }
        for number in [side, part.x, part.y, part.width, part.height] {
          withUnsafeBytes(of: Int32(number).littleEndian) { ask.append(contentsOf: $0) }
        }
        ask.append(contentsOf: mood.utf8)
        self?.frames.sendMessage(ask) { reply in done((reply as? Data).flatMap { PetPixels(square: side, part: part, bytes: $0) }) }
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
    case "size":
      walk?.resize(args["size"] as? Double ?? 1)
      result(nil)
    case "look":
      walk?.change(rounds: args["rounds"] as? [String: Double] ?? [:])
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

/// Beats in step with the screen. A timer that is set again after each picture always
/// comes a little late, and then shows some pictures twice as long as others.
private final class PetClock: NSObject {
  var beat: (_ now: TimeInterval) -> Void = { _ in }
  private var link: AnyObject?
  private var timer: Timer?
  private var rate: Double = 0

  func run(at next: Double, in view: NSView) {
    guard next != rate else { return }
    let linked = link != nil
    rate = next
    if #available(macOS 14, *), next > 5 {
      timer?.invalidate()
      timer = nil
      let link = linked ? self.link as! CADisplayLink : view.displayLink(target: self, selector: #selector(turn))
      let wanted = Float(next)
      link.preferredFrameRateRange = CAFrameRateRange(minimum: wanted, maximum: wanted, preferred: wanted)
      if !linked { link.add(to: .main, forMode: .common) }
      self.link = link
      return
    }
    drop()
    let timer = Timer(timeInterval: 1 / next, repeats: true) { [weak self] _ in self?.beat(CACurrentMediaTime()) }
    timer.tolerance = next > 5 ? 0 : 0.2 / next
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func stop() {
    drop()
    rate = 0
  }

  private func drop() {
    timer?.invalidate()
    timer = nil
    if #available(macOS 14, *) { (link as? CADisplayLink)?.invalidate() }
    link = nil
  }

  @available(macOS 14, *)
  @objc private func turn(_ link: CADisplayLink) { beat(link.timestamp) }
}

/// Pictures the window server reads where they are. They name their color space, so it
/// converts them while drawing and the app does not have to.
private final class PetSurfaces {
  private var pool: [IOSurface] = []
  private var shown: IOSurface?

  func picture(of pixels: PetPixels) -> IOSurface? {
    if pool.first.map({ $0.width != pixels.width || $0.height != pixels.height }) ?? false { pool = [] }
    guard let surface = pool.first(where: { $0 !== shown && !$0.isInUse }) ?? make(pixels.width, pixels.height) else { return nil }
    surface.lock(options: [], seed: nil)
    defer { surface.unlock(options: [], seed: nil) }
    let done = pixels.bytes.withUnsafeBytes { raw -> Bool in
      var from = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: raw.baseAddress), height: vImagePixelCount(pixels.height),
                               width: vImagePixelCount(pixels.width), rowBytes: pixels.width * 4)
      var to = vImage_Buffer(data: surface.baseAddress, height: from.height, width: from.width, rowBytes: surface.bytesPerRow)
      // RGBA to BGRA.
      return vImagePermuteChannels_ARGB8888(&from, &to, [2, 1, 0, 3], vImage_Flags(kvImageDoNotTile)) == kvImageNoError
    }
    guard done else { return nil }
    shown = surface
    return surface
  }

  private func make(_ width: Int, _ height: Int) -> IOSurface? {
    guard let made = Self.blank(width, height) else { return nil }
    if pool.count < 4 { pool.append(made) }
    return made
  }

  static func blank(_ width: Int, _ height: Int) -> IOSurface? {
    let made = IOSurface(properties: [
      .width: width, .height: height, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA,
    ])
    guard let made else { return nil }
    if let space = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() {
      IOSurfaceSetValue(unsafeBitCast(made, to: IOSurfaceRef.self), kIOSurfaceColorSpace, space)
    }
    return made
  }
}

/// A picture that is kept: only the character without the empty room around it, ready for the window server.
private final class PetStill {
  let surface: IOSurface
  let part: PetPart
  private let side: Int

  init?(_ pixels: PetPixels) {
    let used = pixels.used
    guard used.maxX >= used.minX, pixels.width == pixels.height else { return nil }
    let x = max(used.minX - 1, 0), y = max(used.minY - 1, 0)
    part = PetPart(x: x, y: y, width: min(used.maxX + 2, pixels.width) - x, height: min(used.maxY + 2, pixels.height) - y)
    side = pixels.width
    guard let surface = PetSurfaces.blank(part.width, part.height) else { return nil }
    self.surface = surface
    surface.lock(options: [], seed: nil)
    defer { surface.unlock(options: [], seed: nil) }
    let (part, side) = (part, side)
    let done = pixels.bytes.withUnsafeBytes {
      Self.swap($0.baseAddress! + (part.y * side + part.x) * 4, side * 4, surface.baseAddress, surface.bytesPerRow, part)
    }
    guard done else { return nil }
  }

  /// The whole frame again, to bend it.
  var pixels: PetPixels? {
    surface.lock(options: .readOnly, seed: nil)
    defer { surface.unlock(options: .readOnly, seed: nil) }
    var bytes = Data(count: part.width * part.height * 4)
    let done = bytes.withUnsafeMutableBytes { Self.swap(surface.baseAddress, surface.bytesPerRow, $0.baseAddress!, part.width * 4, part) }
    return done ? PetPixels(square: side, part: part, bytes: bytes) : nil
  }

  func alpha(x: Int, y: Int) -> UInt8 {
    guard x >= 0, y >= 0, x < part.width, y < part.height else { return 0 }
    surface.lock(options: .readOnly, seed: nil)
    defer { surface.unlock(options: .readOnly, seed: nil) }
    return surface.baseAddress.load(fromByteOffset: y * surface.bytesPerRow + x * 4 + 3, as: UInt8.self)
  }

  /// RGBA to BGRA and back.
  private static func swap(_ from: UnsafeRawPointer, _ fromRow: Int, _ to: UnsafeMutableRawPointer, _ toRow: Int, _ part: PetPart) -> Bool {
    var source = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: from), height: vImagePixelCount(part.height),
                               width: vImagePixelCount(part.width), rowBytes: fromRow)
    var target = vImage_Buffer(data: to, height: source.height, width: source.width, rowBytes: toRow)
    return vImagePermuteChannels_ARGB8888(&source, &target, [2, 1, 0, 3], vImage_Flags(kvImageDoNotTile)) == kvImageNoError
  }
}

/// Runs the window: with the screen while something moves, and less often while it only breathes.
private final class PetWalk: NSObject {
  /// Points at the usual size. A frame is the character with room around it for props.
  private static let frame: CGFloat = 175
  private static let foot: CGFloat = 0.78, head: CGFloat = 0.26
  private static let art = CGRect(x: 0, y: 20, width: 300, height: 290)

  /// The chosen size, 1 as a rule. The bubble keeps the size of its words.
  private var size: CGFloat
  private var side: CGFloat { Self.frame * size }
  private var bodyHeight: CGFloat { side * (Self.foot - Self.head) }
  private var ground: CGFloat { 60 * size }
  private var area: NSSize { NSSize(width: max(340 * size, 300).rounded(), height: (Self.art.maxY * size + 90).rounded()) }

  var ask: (_ mood: String, _ seconds: Double, _ side: Int, _ part: PetPart, _ done: @escaping (PetPixels?) -> Void) -> Void = { $4(nil) }
  var open: (_ reply: Bool) -> Void = { _ in }
  var home: () -> Void = {}

  private let world: PetWorld
  private var body = PetBody()
  private let panel: PetPanel
  private let view: PetView
  private let picture = CALayer(), shadow = CALayer(), bubble = CALayer()
  private var pixels: PetPixels
  private var fresh = true
  private var drawn: PetPixels?
  private let surfaces = PetSurfaces()

  private var breath: PetBreath
  /// One round of the pose at rest, drawn once and then shown again and again.
  private var round: (pose: String, side: Int, stills: [PetStill?]) = ("", 0, [])
  /// The step of the round it is at, while it rests.
  private var turn: Int?
  private var coming: PetStill?, shown: PetStill?

  private let beats = PetClock()
  private var called = false
  private var closed = false
  private var last = CACurrentMediaTime()
  private var clock: TimeInterval = 0
  private var before: CGPoint
  /// In points of the usual size.
  private var speed = CGVector.zero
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

  init(_ pixels: PetPixels, on screen: NSScreen, still: Bool, size: CGFloat, rounds: [String: Double]) {
    self.pixels = pixels
    breath = PetBreath(rounds: rounds)
    self.size = size
    let visible = screen.visibleFrame
    world = PetWorld(x: visible.midX, y: visible.maxY - 160 * size)
    world.size = size
    before = CGPoint(x: world.x, y: world.y)
    panel = PetPanel(size: .zero)
    view = PetView(frame: .zero)
    super.init()
    world.still = still || Self.reducesMotion
    view.wantsLayer = true
    for layer in [shadow, picture, bubble] {
      layer.contentsGravity = .resize
      view.layer?.addSublayer(layer)
    }
    shadow.contents = Self.shadowImage
    panel.contentView = view
    panel.setContentSize(area)
    beats.beat = { [weak self] now in self?.tick(now) }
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
    NotificationCenter.default.addObserver(
      self, selector: #selector(sharpen), name: NSWindow.didChangeBackingPropertiesNotification, object: panel)
  }

  private static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  func start() -> Bool {
    see(Self.visibleWindows(), at: CACurrentMediaTime())
    tick(CACurrentMediaTime())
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
    beats.stop()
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

  /// The screen under it has other pixels.
  @objc private func sharpen() {
    words = nil
    redraw()
  }

  func redraw() {
    thaw()
    round = ("", 0, [])
    stale = true
    soon()
  }

  /// Another character, whose file starts from its beginning.
  func change(rounds: [String: Double]) {
    redraw()
    turn = nil
    breath = PetBreath(rounds: rounds)
  }

  /// It stays on its feet and shows the old picture larger or smaller until the new one comes.
  func resize(_ next: CGFloat) {
    guard next != size else { return }
    size = next
    world.size = next
    words = nil
    panel.setContentSize(area)
    redraw()
    drawn = nil
  }

  private func press() {
    let answered = reply != nil
    reply = nil
    open(answered)
  }

  // MARK: Time

  @objc private func soon() {
    guard !closed, !called else { return }
    called = true
    DispatchQueue.main.async { [weak self] in
      self?.called = false
      self?.tick(CACurrentMediaTime())
    }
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

  private func tick(_ now: TimeInterval) {
    guard !closed else { return }
    let dt = min(max(now - last, 0), 0.25)
    last = max(now, last)
    clock += dt
    // Behind a locked or dark screen nobody watches.
    if panel.isVisible, !panel.occlusionState.contains(.visible), !held {
      return beats.run(at: 1, in: view)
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
    if dt > 0.004 {
      speed = CGVector(dx: (position.x - before.x) / dt / size, dy: (position.y - before.y) / dt / size)
      before = position
    }
    let wasPlain = body.plain
    if world.still, !held {
      body.rest()
    } else if moving || !body.plain {
      body.step(CGFloat(dt), mode: world.mode, stride: world.stride, speed: speed, bodyHeight: bodyHeight, size: size)
    }

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if !body.plain { thaw() }
    if let next = coming {
      show(next)
    } else if fresh || drawn == nil || !body.plain || !wasPlain {
      draw()
    }
    place(words: line())
    CATransaction.commit()

    // After the commit: a window that moves inside one can hold it up for half a second.
    let origin = NSPoint(x: (position.x - area.width / 2).rounded(), y: (position.y - ground).rounded())
    if panel.frame.origin != origin { panel.setFrameOrigin(origin) }

    let pointer = NSEvent.mouseLocation
    meet(pointer)
    // A dragged window must carry it along.
    let ridden = pressed && world.support?.isFloor == false || now - windowsMoved < 0.6
    if moving || ridden || !rests() { request() }
    beats.run(at: moving || ridden ? 60 : rate, in: view)
  }

  /// Pictures a second while it stays in place. Breath is slow and needs fewer.
  private var rate: Double {
    if world.still { return 2 }
    switch pose {
    case "sleeping": return 20
    case "idle": return 30
    default: return 60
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

  /// The next picture of its breath, from the kept ones if it was drawn before.
  /// False when there is no round to follow.
  private func rests() -> Bool {
    let pose = pose
    guard !world.still, body.plain, pose == askedMood, !stale, let steps = breath.steps(of: pose, rate: rate) else { return false }
    // A press or a message calls between the beats.
    let since = (clock - asked) * rate
    guard !asking, since > 0.6 else { return true }
    asked = clock
    let side = wanted
    if round.pose != pose || round.side != side || round.stills.count != steps {
      round = (pose, side, Array(repeating: nil, count: steps))
      turn = nil
    }
    let step = turn.map { ($0 + max(Int(since.rounded()), 1)) % steps } ?? breath.next(of: pose, steps: steps)
    turn = step
    if let still = round.stills[step] {
      coming = still
      return true
    }
    let seconds = breath.seconds(to: step, of: steps, in: pose)
    let part = pixels.width == side ? pixels.next : PetPart(side: side)
    asking = true
    breath.drew(pose, seconds)
    ask(pose, seconds, side, part) { [weak self] next in
      guard let self, !self.closed else { return }
      self.asking = false
      guard let next else {
        self.stale = true
        return
      }
      self.pixels = next
      self.fresh = true
      guard self.round.pose == pose, self.round.side == side, self.round.stills.count == steps else { return }
      self.round.stills[step] = PetStill(next)
    }
    return true
  }

  /// Takes the picture on the screen as the one to go on from.
  private func thaw() {
    if let pixels = (coming ?? shown)?.pixels {
      self.pixels = pixels
      fresh = true
    }
    coming = nil
    shown = nil
  }

  private var wanted: Int { Int((side * (panel.screen?.backingScaleFactor ?? 2)).rounded()) }

  private func request() {
    let pose = pose
    let changed = pose != askedMood || stale
    guard !asking, changed || !world.still else { return }
    // Standing still it shows the settled pose at once.
    var seconds = changed ? (world.still ? 1.2 : 0.02) : min(clock - asked, 0.2)
    // The app did not hear of the pictures that were shown again.
    if let turn, breath.continues(in: pose) {
      let missed = breath.seconds(to: turn, of: round.stills.count, in: round.pose)
      if missed < breath.rounds[round.pose, default: 0] - 0.0001 { seconds += missed }
    }
    turn = nil
    let settling = world.still && changed && pose != askedMood
    asking = true
    stale = false
    asked = clock
    askedMood = pose
    let wanted = wanted
    breath.drew(pose, seconds)
    let part = changed || pixels.width != wanted ? PetPart(side: wanted) : pixels.next
    ask(pose, seconds, wanted, part) { [weak self] next in
      guard let self, !self.closed else { return }
      self.asking = false
      guard let next else {
        // It moved out of the part that was asked for, or could not be drawn. Ask for all of it.
        self.stale = part != PetPart(side: wanted)
        return
      }
      self.pixels = next
      // The next beat shows it together with the body.
      self.fresh = true
      // The first frame of a pose starts it, the second is where it leads.
      if settling { self.stale = true }
      if self.world.still { self.soon() }
    }
  }

  private func scan(_ now: TimeInterval, pressed: Bool) {
    // Windows are moved with a button held, or by a program now and then. The question may take
    // half of a picture's time, and asked beside the main thread it stops the window for half a second.
    let ridden = pressed && world.support?.isFloor == false || now - windowsMoved < 0.6
    let every = ridden ? 1.0 / 60 : world.mode == .air ? 0.2 : 0.5
    guard now - scanned >= every * 0.9 else { return }
    see(Self.visibleWindows(), at: now)
  }

  private func see(_ next: [PetWindow], at now: TimeInterval) {
    scanned = now
    if next != windows {
      windows = next
      windowsMoved = now
    }
    world.observe(windows: next, screens: NSScreen.screens.map(\.visibleFrame))
  }

  private static func visibleWindows() -> [PetWindow] {
    guard let top = NSScreen.screens.first?.frame.maxY,
          let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return [] }
    return list.compactMap { info in
      // The pet's own window floats on another layer.
      guard info[kCGWindowLayer as String] as? Int == 0, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
            let id = info[kCGWindowNumber as String] as? Int, let bounds = info[kCGWindowBounds as String] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
      return PetWindow(id: id, frame: CGRect(x: frame.minX, y: top - frame.maxY,
                                             width: frame.width, height: frame.height))
    }
  }

  // MARK: Picture

  private var artFrame: CGRect {
    let art = Self.art
    return CGRect(x: (area.width - art.width * size) / 2, y: art.minY * size, width: art.width * size, height: art.height * size)
  }

  private func draw() {
    let shape: PetPixels, frame: CGRect
    if body.plain {
      shape = pixels
      frame = CGRect(x: (area.width - side) / 2, y: ground - side * (1 - Self.foot), width: side, height: side)
    } else {
      frame = artFrame
      let scale = CGFloat(pixels.width) / side
      shape = pixels.warped(
        by: body, width: Int(frame.width * scale), height: Int(frame.height * scale),
        ground: Int((frame.maxY - ground) * scale), foot: Self.foot, head: Self.head, scale: scale * size)
    }
    guard let image = surfaces.picture(of: shape) else { return }
    fresh = false
    shown = nil
    drawn = shape
    picture.contents = image
    picture.frame = frame
  }

  private func show(_ still: PetStill) {
    coming = nil
    fresh = false
    shown = still
    let scale = side / CGFloat(round.side), part = still.part
    let left = (area.width - side) / 2, top = ground + side * Self.foot
    picture.contents = still.surface
    picture.frame = CGRect(x: left + CGFloat(part.x) * scale, y: top - CGFloat(part.y + part.height) * scale,
                           width: CGFloat(part.width) * scale, height: CGFloat(part.height) * scale)
  }

  private func place(words next: (text: String, reply: Bool)?) {
    let width = 104 * size * body.width(at: 0)
    shadow.isHidden = world.support == nil
    shadow.frame = CGRect(x: area.width / 2 - width / 2, y: ground - 7 * size, width: width, height: 14 * size)
    if next?.text != words?.text {
      words = next
      if let next {
        let image = Self.bubbleImage(next.text, letters: letters)
        // Drawn for the pixels of this screen: an image left to the layer comes at half of them and is blown up.
        let scale = panel.screen?.backingScaleFactor ?? 2
        bubble.contentsScale = scale
        bubble.contents = image.layerContents(forContentsScale: scale)
        bubble.bounds.size = image.size
      }
      bubble.isHidden = next == nil
    }
    guard words != nil else {
      bubble.isHidden = true
      return
    }
    let box = bubble.bounds.size
    let top = ground + bodyHeight * body.height + 8 * size
    // Under the top of a screen the bubble stands beside the head instead of outside.
    // Whole points keep the letters sharp. The size stays: rounding that too made it grow with each beat.
    let x = min(max(area.width / 2 + body.lean * size - box.width / 2, 2), area.width - box.width - 2)
    bubble.frame = CGRect(origin: CGPoint(x: x.rounded(), y: min(top, area.height - box.height).rounded()), size: box)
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
    let frame = picture.frame
    guard let drawn, frame.contains(point) else { return false }
    let scale = CGFloat(shown?.part.width ?? drawn.width) / frame.width
    let x = Int((point.x - frame.minX) * scale), y = Int((frame.maxY - point.y) * scale)
    return (shown?.alpha(x: x, y: y) ?? drawn.alpha(x: x, y: y)) > 60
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

  /// Letters stay readable on a small character and do not grow with a large one.
  private var letters: CGFloat { 10 + 2 * size }

  private static func bubbleImage(_ words: String, letters: CGFloat) -> NSImage {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineBreakStrategy = .hangulWordPriority
    let text = NSAttributedString(string: words, attributes: [
      .font: NSFont.systemFont(ofSize: letters, weight: .medium),
      .foregroundColor: NSColor(srgbRed: 0.106, green: 0.106, blue: 0.106, alpha: 1), .paragraphStyle: style,
    ])
    let fit = text.boundingRect(with: NSSize(width: 15 * letters, height: 120), options: [.usesLineFragmentOrigin])
    let margin: CGFloat = 8, tail: CGFloat = 5
    let box = NSRect(x: margin, y: margin + tail, width: ceil(fit.width) + 18, height: ceil(fit.height) + 10)
    return NSImage(size: NSSize(width: box.maxX + margin, height: box.maxY + margin), flipped: false) { area in
      let shape = NSBezierPath(roundedRect: box, xRadius: 11, yRadius: 11)
      let point = NSBezierPath()
      point.move(to: NSPoint(x: area.midX - 5, y: box.minY + 1))
      point.line(to: NSPoint(x: area.midX, y: box.minY - tail))
      point.line(to: NSPoint(x: area.midX + 5, y: box.minY + 1))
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
      text.draw(with: box.insetBy(dx: 9, dy: 5), options: [.usesLineFragmentOrigin])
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
