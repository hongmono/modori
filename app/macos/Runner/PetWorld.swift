import CoreGraphics
import Foundation

/// Coordinates are AppKit's global ones: the origin is at the bottom left.
struct PetWindow: Equatable {
  let id: Int
  let frame: CGRect
}

struct PetLedge: Equatable {
  enum Owner: Equatable { case floor(Int), window(Int) }
  let owner: Owner
  let y: CGFloat
  let minX: CGFloat
  let maxX: CGFloat

  var isFloor: Bool {
    if case .floor = owner { return true }
    return false
  }
  func contains(_ x: CGFloat) -> Bool { x >= minX && x <= maxX }

  /// `windows` runs from front to back. A top edge behind a nearer window cannot be stood on.
  static func all(windows: [PetWindow], screens: [CGRect], headroom: CGFloat, least: CGFloat = 60) -> [PetLedge] {
    var result = screens.enumerated().map {
      PetLedge(owner: .floor($0.offset), y: $0.element.minY, minX: $0.element.minX, maxX: $0.element.maxX)
    }
    for (index, window) in windows.enumerated() where window.frame.width >= 160 && window.frame.height >= 80 {
      let y = window.frame.maxY
      var spans: [(CGFloat, CGFloat)] = screens.compactMap { screen in
        guard y > screen.minY + 20, y + headroom <= screen.maxY else { return nil }
        let low = max(window.frame.minX, screen.minX), high = min(window.frame.maxX, screen.maxX)
        return low < high ? (low, high) : nil
      }
      for front in windows[..<index] where front.frame.minY <= y && front.frame.maxY > y {
        spans = spans.flatMap { span in
          [(span.0, min(span.1, front.frame.minX)), (max(span.0, front.frame.maxX), span.1)].filter { $0.0 < $0.1 }
        }
      }
      for span in spans where span.1 - span.0 >= least {
        result.append(PetLedge(owner: .window(window.id), y: y, minX: span.0, maxX: span.1))
      }
    }
    return result
  }
}

/// A fall from high up: flat on the ground for a moment, then slowly round again.
struct PetSplat: Equatable {
  /// Falls shorter than this end lightly.
  static let least: CGFloat = 220
  static let most: CGFloat = 900

  /// 0 for the lowest fall that flattens, 1 for the highest.
  let force: CGFloat
  var elapsed: CGFloat = 0

  init?(height: CGFloat) {
    guard height >= Self.least else { return nil }
    force = min((height - Self.least) / (Self.most - Self.least), 1)
  }
  var hold: CGFloat { 0.12 + 0.38 * force }
  var rise: CGFloat { 0.35 + 0.15 * force }
  var flat: CGFloat { 0.86 - 0.14 * force }
  var over: Bool { elapsed >= hold + rise }

  /// The body's height at this moment, as a part of its usual one.
  var height: CGFloat {
    // It keeps running out a little while it lies there, and ends a touch rounder than round.
    let lying = flat + 0.03 * exp(-3 * min(elapsed, hold))
    guard elapsed > hold else { return lying }
    let t = min((elapsed - hold) / rise, 1)
    return lying + (1 - lying) * t * t * (3 - 2 * t) + 0.02 * t * sin(.pi * t)
  }
}

enum PetEvent: Equatable {
  case landed(height: CGFloat)
  case popped, woke
}

/// Where the character stands and what it does next. Knows nothing of windows or pictures.
final class PetWorld {
  enum Mode: Equatable {
    case idle, sleep, air, held
    case walk(direction: CGFloat)
    case splat(PetSplat)
    /// The feet still stick and only the body is stretched, by the way from the grip to the pointer.
    case pulled(CGVector)
  }

  static let gravity: CGFloat = 2200
  /// At the usual size.
  static let popDistance: CGFloat = 90
  static let headroom: CGFloat = 100
  /// A window stands on whole points only. At 60 pictures a second this is one point for each,
  /// so the walk does not stutter.
  private static let walkSpeed: CGFloat = 60

  /// How large it is, 1 as a rule. A larger one needs more room and takes longer steps.
  var size: CGFloat = 1
  private(set) var x: CGFloat
  private(set) var y: CGFloat
  private(set) var vx: CGFloat = 0
  private(set) var vy: CGFloat = 0
  private(set) var mode: Mode = .air
  private(set) var ledges: [PetLedge] = []
  private(set) var support: PetLedge?
  /// Where in its step the walk is, in radians.
  private(set) var stride: CGFloat = 0

  /// Something happens in the conversation: stay where it can be seen.
  var attentive = false {
    didSet {
      guard attentive, !oldValue, support != nil else { return }
      switch mode {
      case .walk, .sleep: rest(for: 1)
      default: break
      }
    }
  }
  /// The hub is out of reach.
  var dozing = false {
    didSet {
      guard dozing != oldValue, support != nil else { return }
      if !dozing, mode == .sleep { rest(for: 1) }
    }
  }
  /// Reduced motion: only where the owner puts it, without a walk or a fall to watch.
  var still = false {
    didSet {
      guard still, !oldValue else { return }
      switch mode {
      case .walk, .splat: rest(for: 1)
      case .air: settle()
      default: break
      }
    }
  }

  private var screens: [CGRect] = []
  private var frames: [Int: CGRect] = [:]
  private var timer: CGFloat = 0
  /// Seconds it stays up after the owner's hand, so that a press is seen to have worked.
  private var awake: CGFloat = 0
  private var grip = CGVector.zero
  private var events: [PetEvent] = []
  private let random: () -> CGFloat

  init(x: CGFloat, y: CGFloat, random: @escaping () -> CGFloat = { .random(in: 0..<1) }) {
    self.x = x
    self.y = y
    self.random = random
  }

  func drainEvents() -> [PetEvent] {
    defer { events = [] }
    return events
  }

  /// Rides on a window that moves, and falls from one that closes or gets covered.
  func observe(windows: [PetWindow], screens: [CGRect]) {
    self.screens = screens
    let now = Dictionary(windows.map { ($0.id, $0.frame) }, uniquingKeysWith: { first, _ in first })
    ledges = PetLedge.all(windows: windows, screens: screens, headroom: Self.headroom * size, least: 60 * max(size, 0.5))
    if let current = support {
      if case .window(let id) = current.owner, let old = frames[id], let new = now[id] { x += new.minX - old.minX }
      if let next = ledges.first(where: { $0.owner == current.owner && $0.contains(x) }) {
        support = next
        y = next.y
      } else if case .pulled = mode {
        // The hand still has it.
        support = nil
        mode = .held
        events.append(.popped)
      } else {
        leaveGround()
        if still { settle() }
      }
    }
    frames = now
  }

  // MARK: The owner's hand

  func grab(at point: CGPoint) {
    if mode == .sleep { events.append(.woke) }
    grip = CGVector(dx: point.x - x, dy: point.y - y)
    if support != nil {
      mode = .pulled(.zero)
    } else {
      vx = 0
      vy = 0
      mode = .held
    }
  }

  func drag(to point: CGPoint) {
    let pull = CGVector(dx: point.x - x - grip.dx, dy: point.y - y - grip.dy)
    switch mode {
    case .pulled where hypot(pull.dx, pull.dy) > Self.popDistance * size:
      support = nil
      mode = .held
      events.append(.popped)
      fallthrough
    case .held:
      x = point.x - grip.dx
      y = point.y - grip.dy
    case .pulled:
      mode = .pulled(pull)
    default:
      break
    }
  }

  func release(velocity: CGVector) {
    stayUp()
    switch mode {
    case .held:
      leaveGround()
      if still { return settle() }
      vx = min(max(velocity.dx, -1600), 1600)
      vy = min(max(velocity.dy, -1600), 1600)
    case .pulled:
      rest(for: 1.5)
    default:
      break
    }
  }

  func toggleSleep() {
    guard support != nil else { return }
    if mode == .sleep {
      events.append(.woke)
      stayUp()
      rest(for: 2)
    } else {
      awake = 0
      sleep(for: 600)
    }
  }

  // MARK: Time

  func step(_ dt: CGFloat) {
    awake = max(awake - dt, 0)
    switch mode {
    case .air:
      // A long frame must not carry a fall through a ledge's rules in one leap.
      var left = dt
      while left > 0, mode == .air {
        fly(min(left, 1 / 60))
        left -= 1 / 60
      }
    case .pulled, .held:
      break
    case .splat(var splat):
      splat.elapsed += dt
      if splat.over { rest(for: 1 + random()) } else { mode = .splat(splat) }
    default:
      if support != nil { behave(dt) }
    }
  }

  private func behave(_ dt: CGFloat) {
    timer -= dt
    if case .walk(let direction) = mode {
      walk(direction, dt)
      if timer <= 0, support != nil { rest(for: 1.5 + 3 * random()) }
    } else if timer <= 0 {
      chooseNext()
    }
  }

  private func chooseNext() {
    if dozing, awake > 0 { return rest(for: awake) }
    if dozing {
      if mode != .sleep { sleep(for: 600) }
      return
    }
    if attentive || still { return rest(for: 1) }
    if mode == .sleep {
      events.append(.woke)
      return rest(for: 2)
    }
    let dice = random()
    if dice < 0.14 {
      if awake > 0 { return rest(for: 2 + 3 * random()) }
      sleep(for: 25 + 30 * random())
    } else if dice < 0.34, jump() {
      return
    } else if dice < 0.8 {
      timer = 2 + 5 * random()
      stride = 0
      mode = .walk(direction: random() < 0.5 ? -1 : 1)
    } else {
      rest(for: 2 + 3 * random())
    }
  }

  private func walk(_ direction: CGFloat, _ dt: CGFloat) {
    guard let ground = support else { return }
    stride += dt * 6
    x += direction * Self.walkSpeed * size * dt
    guard !ground.contains(x) else { return }
    let outside = x + direction * 2
    if isOpen(x: outside, y: y), ground.isFloor || random() < 0.5 {
      x = outside
      leaveGround()
      vx = direction * Self.walkSpeed * size
    } else {
      x = min(max(x, ground.minX), ground.maxX)
      mode = .walk(direction: -direction)
    }
  }

  private func jump() -> Bool {
    let targets = ledges.filter { ledge in
      let nearest = min(max(x, ledge.minX), ledge.maxX)
      return ledge.y - y > 60 && ledge.y - y < 900 && abs(nearest - x) < 450
    }
    guard !targets.isEmpty else { return false }
    let target = targets[Int(random() * CGFloat(targets.count))]
    let inset = min(50, (target.maxX - target.minX) / 2)
    let landing = min(max(x, target.minX + inset), target.maxX - inset)
    let clearance: CGFloat = 40
    let speed = (2 * Self.gravity * (target.y - y + clearance)).squareRoot()
    let time = speed / Self.gravity + (2 * clearance / Self.gravity).squareRoot()
    leaveGround()
    vy = speed
    vx = (landing - x) / time
    return true
  }

  private func isOpen(x: CGFloat, y: CGFloat) -> Bool {
    screens.contains { x >= $0.minX && x <= $0.maxX && y >= $0.minY - 1 }
  }

  private func fly(_ dt: CGFloat) {
    guard !screens.isEmpty else { return }
    let before = y
    vy -= Self.gravity * dt
    y += vy * dt
    let nextX = x + vx * dt
    if isOpen(x: nextX, y: before) { x = nextX } else { vx *= -0.5 }

    if !screens.contains(where: { x >= $0.minX && x <= $0.maxX }) {
      let nearest = screens.min { distance(to: $0) < distance(to: $1) }!
      x = min(max(x, nearest.minX), nearest.maxX)
    }
    let landing = ledges.filter { vy <= 0 && $0.contains(x) && $0.y <= before && $0.y >= y }.max { $0.y < $1.y }
    let floor = ledges.filter { $0.isFloor && $0.contains(x) }.min { $0.y < $1.y }
    guard let ground = landing ?? floor.flatMap({ y < $0.y ? $0 : nil }) else { return }
    let height = vy * vy / (2 * Self.gravity)
    events.append(.landed(height: height))
    support = ground
    y = ground.y
    if let splat = PetSplat(height: height) { mode = .splat(splat) } else { rest(for: 0.8 + random()) }
  }

  /// Straight down to what is below, in one step.
  private func settle() {
    guard mode == .air, !screens.isEmpty else { return }
    vx = 0
    vy = 0
    for _ in 0..<600 where mode == .air { fly(1 / 60) }
    if support != nil { rest(for: 1) }
    events = []
  }

  private func distance(to screen: CGRect) -> CGFloat { max(screen.minX - x, x - screen.maxX, 0) }

  private func rest(for seconds: CGFloat) {
    mode = .idle
    timer = seconds
  }

  private func stayUp() { awake = dozing ? 6 : 20 }

  private func sleep(for seconds: CGFloat) {
    mode = .sleep
    timer = seconds
  }

  private func leaveGround() {
    support = nil
    vx = 0
    vy = 0
    mode = .air
  }
}
