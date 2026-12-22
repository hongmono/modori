import CoreGraphics
import Foundation

/// How soft rice cake gives way: springs for its height and lean, and a warp that
/// spreads the belly while it keeps the face readable.
struct PetBody {
  /// Height as a part of the usual one.
  private(set) var height: CGFloat = 1
  /// How far the top is pushed sideways, in points at the usual size.
  private(set) var lean: CGFloat = 0
  /// 1 while the feet stick to something.
  private(set) var stuck: CGFloat = 1
  private var heightSpeed: CGFloat = 0
  private var leanSpeed: CGFloat = 0
  private var target: CGFloat = 1
  private var leanTarget: CGFloat = 0
  private var stiffness: CGFloat = 170
  private var damping: CGFloat = 16

  /// Nothing left to move: the picture can be shown as it is.
  var calm: Bool {
    abs(height - target) < 0.004 && abs(heightSpeed) < 0.03 && abs(lean - leanTarget) < 0.3 && abs(leanSpeed) < 3
  }
  var plain: Bool { height == 1 && lean == 0 }

  mutating func land(from drop: CGFloat) { heightSpeed -= min(0.4 + drop / 140, 2) }
  mutating func pop() { heightSpeed += 1.8 }
  mutating func poke() { heightSpeed -= 1.8 }

  mutating func reset() { self = PetBody() }

  /// `bodyHeight` is the usual height in points and `size` how large that is, 1 as a rule.
  mutating func step(_ dt: CGFloat, mode: PetWorld.Mode, stride: CGFloat, speed: CGVector, bodyHeight: CGFloat, size: CGFloat = 1) {
    target = 1
    leanTarget = 0
    // Soft, but it swings back only once.
    stiffness = 170
    damping = 16
    var grounded: CGFloat = 1
    switch mode {
    case .idle, .sleep:
      break
    case .walk(let direction):
      target = 1 + 0.03 * sin(stride + 0.9)
      leanTarget = direction * (2 + 2.5 * sin(stride))
    case .splat(let splat):
      // Hits the ground at once, then follows the slow rise.
      target = splat.height
      stiffness = 700
      damping = 34
    case .air:
      target = 1 + min(abs(speed.dy) / 7000, 0.18)
      leanTarget = -min(max(speed.dx * 0.015, -10), 10)
      grounded = 0
    case .pulled(let pull):
      target = min(max(1 + 0.6 * pull.dy / bodyHeight, 0.7), 1.6)
      leanTarget = min(max(0.6 * pull.dx / size, -50), 50)
      // The hand leads and the dough follows close behind.
      stiffness = 900
      damping = 44
    case .held:
      target = 1.08 + min(abs(speed.dy) / 10000, 0.10)
      leanTarget = min(max(speed.dx * 0.02, -18), 18)
      stiffness = 140
      damping = 15
      grounded = 0
    }
    let slices = max(Int((dt * 240).rounded(.up)), 1)
    let slice = dt / CGFloat(slices)
    for _ in 0..<slices {
      heightSpeed += ((target - height) * stiffness - heightSpeed * damping) * slice
      height += heightSpeed * slice
      leanSpeed += ((leanTarget - lean) * stiffness - leanSpeed * damping) * slice
      lean += leanSpeed * slice
    }
    if height < 0.44 || height > 2.05 {
      height = min(max(height, 0.44), 2.05)
      heightSpeed = 0
    }
    stuck += (grounded - stuck) * (1 - exp(-16 * dt))
    if case .idle = mode, calm { rest() }
    if case .sleep = mode, calm { rest() }
  }

  mutating func rest() {
    height = 1
    lean = 0
    stuck = 1
    heightSpeed = 0
    leanSpeed = 0
  }

  // MARK: Shape

  /// 0 at the feet, 1 at the top of the head. The face lies in the middle.
  private static func face(_ u: CGFloat) -> CGFloat {
    func ramp(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
      let t = min(max((u - a) / (b - a), 0), 1)
      return t * t * (3 - 2 * t)
    }
    return ramp(0.24, 0.42) * (1 - ramp(0.68, 0.86))
  }
  private static let faceShare: CGFloat = (0..<100).reduce(0) { $0 + face((CGFloat($1) + 0.5) / 100) } / 100

  /// How much taller or lower the body is at `u`. The mean over the body is `height`.
  func stretch(at u: CGFloat) -> CGFloat {
    let face = height < 1 ? height + (1 - height) * 0.62 : 1 + (height - 1) * 0.4
    let rest = max((height - face * Self.faceShare) / (1 - Self.faceShare), 0.08)
    return rest + (face - rest) * Self.face(u)
  }

  /// How much wider or narrower the body is at `u`.
  func width(at u: CGFloat) -> CGFloat {
    let u = min(max(u, 0), 1)
    if height < 1 {
      // Dough runs out at the bottom.
      let spread = min((1 / height - 1) * 0.62, 0.72)
      return 1 + spread * (1.12 - 0.62 * u)
    }
    let even = 1 / height.squareRoot()
    // Feet that stick stay broad, the thin part is above the face, and the pinched top is round again.
    let thin = 1 - (1 - 1 / height) * 0.62
    let stretched = u < 0.62 ? 1.04 + (thin - 1.04) * Self.ease(u / 0.62) : thin + (0.86 - thin) * Self.ease((u - 0.62) / 0.38)
    return even + (min(stretched, 1.04) - even) * stuck
  }

  private static func ease(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }

  /// Bends more towards the top.
  func shift(at u: CGFloat) -> CGFloat {
    let u = max(u, 0)
    return lean * (u > 1 ? 1 : u * (0.35 + 0.65 * u))
  }
}

/// Where the character's file is in its breathing. At rest it does the same thing again and
/// again, so a picture of each step of one round is all there is to draw.
struct PetBreath {
  /// Seconds of one round, by the pose.
  var rounds: [String: Double] = [:]
  private var track = 0
  /// Since the track began. The app has drawn it up to here.
  private var time: Double = 0

  /// Poses share the timelines of the file, as in `CharacterMood.track`. A greeting does not start the breath anew.
  static func track(of pose: String) -> Int {
    switch pose {
    case "thinking": return 1
    case "answering", "happy", "celebrating": return 2
    case "sleeping": return 3
    default: return 0
    }
  }

  init(rounds: [String: Double] = [:]) { self.rounds = rounds }

  func continues(in pose: String) -> Bool { Self.track(of: pose) == track }

  mutating func drew(_ pose: String, _ seconds: Double) {
    if !continues(in: pose) {
      track = Self.track(of: pose)
      time = 0
    }
    time += seconds
  }

  /// Pictures in one round at about `rate` a second. Nothing while the pose before still fades out.
  func steps(of pose: String, rate: Double) -> Int? {
    guard continues(in: pose), time >= 1, let round = rounds[pose], round > 0.5, round < 10 else { return nil }
    return Int((round * rate).rounded())
  }

  /// The first step that comes after what the app drew last.
  func next(of pose: String, steps: Int) -> Int {
    guard let round = rounds[pose] else { return 0 }
    return (Int((time.truncatingRemainder(dividingBy: round) / round * Double(steps) + 0.001).rounded(.down)) + 1) % steps
  }

  /// How far the app must move on to stand at `step`, up to a whole round.
  func seconds(to step: Int, of steps: Int, in pose: String) -> Double {
    guard let round = rounds[pose] else { return 0 }
    let left = (Double(step) / Double(steps) * round - time).truncatingRemainder(dividingBy: round)
    return left < 0.0001 ? left + round : left
  }
}

/// A part of a frame, in pixels from its top left.
struct PetPart: Equatable {
  let x: Int, y: Int, width: Int, height: Int
  init(x: Int, y: Int, width: Int, height: Int) { (self.x, self.y, self.width, self.height) = (x, y, width, height) }
  init(side: Int) { self.init(x: 0, y: 0, width: side, height: side) }
}

/// Premultiplied pixels with the alpha in the fourth byte. Row 0 is the top.
struct PetPixels {
  let width: Int
  let height: Int
  private(set) var bytes: Data
  /// The part of the picture that is not empty.
  private(set) var used: (minX: Int, maxX: Int, minY: Int, maxY: Int) = (0, -1, 0, -1)

  /// A square frame of `side` pixels from the app, which sent only `part` of it.
  /// Nothing comes back when the character reaches an edge where the frame goes on.
  init?(square side: Int, part: PetPart, bytes sent: Data) {
    guard side > 8, part.x >= 0, part.y >= 0, part.width > 0, part.height > 0, part.x + part.width <= side,
          part.y + part.height <= side, sent.count == part.width * part.height * 4 else { return nil }
    self.init(width: side, height: side)
    var minX = side, maxX = -1, minY = side, maxY = -1
    bytes.withUnsafeMutableBytes { target in
      sent.withUnsafeBytes { raw in
        let from = raw.bindMemory(to: UInt32.self), to = target.bindMemory(to: UInt32.self)
        for y in 0..<part.height {
          let row = y * part.width
          guard let first = (0..<part.width).first(where: { from[row + $0] != 0 }) else { continue }
          let last = (first..<part.width).last { from[row + $0] != 0 }!
          minX = min(minX, first)
          maxX = max(maxX, last)
          minY = min(minY, y)
          maxY = y
          (to.baseAddress! + (part.y + y) * side + part.x + first).update(from: from.baseAddress! + row + first, count: last - first + 1)
        }
      }
    }
    guard maxX >= 0 else { return }
    if minX == 0 && part.x > 0 || minY == 0 && part.y > 0 || maxX == part.width - 1 && part.x + part.width < side
      || maxY == part.height - 1 && part.y + part.height < side { return nil }
    used = (part.x + minX, part.x + maxX, part.y + minY, part.y + maxY)
  }

  init?(square bytes: Data) {
    let side = Int(Double(bytes.count / 4).squareRoot().rounded())
    self.init(square: side, part: PetPart(side: side), bytes: bytes)
  }

  /// Where the next frame is, if it does not jump: the rest need not be drawn, read and sent.
  var next: PetPart {
    guard used.maxX >= used.minX else { return PetPart(side: width) }
    let room = max(width / 16, 6)
    let x = max(used.minX - room, 0), y = max(used.minY - room, 0)
    return PetPart(x: x, y: y, width: min(used.maxX + room + 1, width) - x, height: min(used.maxY + room + 1, height) - y)
  }

  private init(width: Int, height: Int) {
    self.width = width
    self.height = height
    bytes = Data(count: width * height * 4)
  }

  func alpha(x: Int, y: Int) -> UInt8 {
    guard x >= 0, y >= 0, x < width, y < height else { return 0 }
    return bytes[bytes.startIndex + (y * width + x) * 4 + 3]
  }

  /// The frame bent into the body's shape. `foot` and `head` are parts of the frame's side;
  /// `scale` is pixels per point. The feet keep their place at (`width / 2`, `ground`) of the result.
  func warped(by body: PetBody, width: Int, height: Int, ground: Int, foot: CGFloat, head: CGFloat, scale: CGFloat) -> PetPixels {
    var out = PetPixels(width: width, height: height)
    guard used.maxX >= used.minX else { return out }
    let side = CGFloat(self.width)
    let footRow = foot * side, tall = (foot - head) * side
    let middle = side / 2
    let (source, sourceWidth, sourceHeight) = (bytes, self.width, self.height)
    let bounds = used
    out.bytes.withUnsafeMutableBytes { target in
      source.withUnsafeBytes { raw in
        let from = raw.bindMemory(to: UInt32.self), to = target.bindMemory(to: UInt32.self)
        // Below the feet hang only props; they keep their size. Above the head too.
        func row(_ y: Int, _ sourceY: CGFloat, _ u: CGFloat) {
          guard y >= 0, y < height, sourceY >= CGFloat(bounds.minY) - 1, sourceY <= CGFloat(bounds.maxY) + 1 else { return }
          let wide = body.width(at: u)
          let left = CGFloat(width) / 2 + body.shift(at: u) * scale
          let first = max(Int((left + (CGFloat(bounds.minX) - 1 - middle) * wide).rounded(.down)), 0)
          let last = min(Int((left + (CGFloat(bounds.maxX) + 1 - middle) * wide).rounded(.up)), width - 1)
          guard first <= last else { return }
          let top = Int(sourceY.rounded(.down))
          let down = UInt32((sourceY - CGFloat(top)) * 256)
          let step = Int((65536 / wide).rounded())
          var at = Int(((CGFloat(first) + 0.5 - left) / wide + middle - 0.5) * 65536)
          let a = max(min(top, sourceHeight - 1), 0) * sourceWidth, b = max(min(top + 1, sourceHeight - 1), 0) * sourceWidth
          let line = y * width
          for x in first...last {
            let sx = at >> 16
            if sx >= 0, sx + 1 < sourceWidth {
              let right = UInt32((at & 0xffff) >> 8)
              to[line + x] = Self.mix(
                Self.mix(from[a + sx], from[a + sx + 1], right), Self.mix(from[b + sx], from[b + sx + 1], right), down)
            }
            at += step
          }
        }
        for y in max(ground, 0)..<max(height, ground) { row(y, footRow + CGFloat(y - ground), 0) }
        // Up the body: a pixel of the screen covers more of the picture where it is squeezed.
        var climbed: CGFloat = 0
        for y in stride(from: ground - 1, through: 0, by: -1) {
          let u = climbed / tall
          let next = 1 / (u < 1 ? body.stretch(at: u) : 1)
          let sourceY = footRow - climbed - next / 2 - 0.5
          if sourceY < CGFloat(bounds.minY) - 1 { break }
          row(y, sourceY, u)
          climbed += next
        }
      }
    }
    return out
  }

  /// Two channels at a time; `weight` goes from 0 to 256.
  @inline(__always)
  private static func mix(_ a: UInt32, _ b: UInt32, _ weight: UInt32) -> UInt32 {
    let keep = 256 - weight
    let low = (((a & 0x00ff00ff) * keep + (b & 0x00ff00ff) * weight) >> 8) & 0x00ff00ff
    let high = (((a >> 8) & 0x00ff00ff) * keep + ((b >> 8) & 0x00ff00ff) * weight) & 0xff00ff00
    return low | high
  }
}
