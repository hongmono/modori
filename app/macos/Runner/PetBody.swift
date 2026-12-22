import CoreGraphics
import Foundation

/// How soft rice cake gives way: springs for its height and lean, and a warp that
/// spreads the belly while it keeps the face readable.
struct PetBody {
  /// Height as a part of the usual one.
  private(set) var height: CGFloat = 1
  /// How far the top is pushed sideways, in points.
  private(set) var lean: CGFloat = 0
  /// 1 while the feet stick to something.
  private(set) var stuck: CGFloat = 1
  private var heightSpeed: CGFloat = 0
  private var leanSpeed: CGFloat = 0
  private var target: CGFloat = 1
  private var leanTarget: CGFloat = 0
  private var stiffness: CGFloat = 170
  private var damping: CGFloat = 7

  /// Nothing left to move: the picture can be shown as it is.
  var calm: Bool {
    abs(height - target) < 0.004 && abs(heightSpeed) < 0.03 && abs(lean - leanTarget) < 0.3 && abs(leanSpeed) < 3
  }
  var plain: Bool { height == 1 && lean == 0 }

  mutating func land(from drop: CGFloat) { heightSpeed -= min(0.6 + drop / 70, 4.2) }
  mutating func pop() { heightSpeed += 5 }
  mutating func poke() { heightSpeed -= 3.4 }

  mutating func reset() { self = PetBody() }

  mutating func step(_ dt: CGFloat, mode: PetWorld.Mode, stride: CGFloat, speed: CGVector, bodyHeight: CGFloat) {
    target = 1
    leanTarget = 0
    // Slow and wobbly by default.
    stiffness = 170
    damping = 7
    var grounded: CGFloat = 1
    switch mode {
    case .idle, .sleep:
      break
    case .walk(let direction):
      target = 1 + 0.10 * sin(stride + 0.9)
      leanTarget = direction * (4 + 9 * sin(stride))
    case .splat(let splat):
      // Hits the ground at once, then follows the slow rise.
      target = splat.height
      stiffness = 700
      damping = 34
    case .air:
      target = 1 + min(abs(speed.dy) / 3200, 0.42)
      leanTarget = -min(max(speed.dx * 0.03, -24), 24)
      grounded = 0
    case .pulled(let pull):
      target = min(max(1 + pull.dy / bodyHeight, 0.5), 2)
      leanTarget = min(max(pull.dx, -100), 100)
      // The hand leads and the dough follows close behind.
      stiffness = 900
      damping = 44
    case .held:
      target = 1.24 + min(abs(speed.dy) / 5000, 0.25)
      leanTarget = min(max(speed.dx * 0.05, -44), 44)
      stiffness = 110
      damping = 6.5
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

/// Premultiplied pixels with the alpha in the fourth byte. Row 0 is the top.
struct PetPixels {
  let width: Int
  let height: Int
  private(set) var bytes: Data
  private static let standard = CGColorSpace(name: CGColorSpace.sRGB)!
  private var space = PetPixels.standard
  private var info = CGImageAlphaInfo.premultipliedLast.rawValue
  /// The part of the picture that is not empty.
  private(set) var used: (minX: Int, maxX: Int, minY: Int, maxY: Int) = (0, -1, 0, -1)

  /// A square frame from the app.
  init?(square bytes: Data) {
    let side = Int(Double(bytes.count / 4).squareRoot().rounded())
    guard side > 8, side * side * 4 == bytes.count else { return nil }
    width = side
    height = side
    self.bytes = bytes
    var minX = side, maxX = -1, minY = side, maxY = -1
    bytes.withUnsafeBytes { raw in
      let pixels = raw.bindMemory(to: UInt32.self)
      for y in 0..<side {
        let row = y * side
        guard let first = (0..<side).first(where: { pixels[row + $0] != 0 }) else { continue }
        let last = (first..<side).last { pixels[row + $0] != 0 }!
        minX = min(minX, first)
        maxX = max(maxX, last)
        minY = min(minY, y)
        maxY = y
      }
    }
    used = (minX, maxX, minY, maxY)
  }

  private init(width: Int, height: Int) {
    self.width = width
    self.height = height
    bytes = Data(count: width * height * 4)
  }

  /// In the screen's own colors and byte order. Without this the system converts every picture
  /// that is shown, which costs more than the drawing.
  func ready(for screen: CGColorSpace?) -> PetPixels {
    let native = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    guard let screen, screen.model == .rgb, let image else { return self }
    var out = self
    let drawn = out.bytes.withUnsafeMutableBytes { raw -> Bool in
      guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: screen, bitmapInfo: native) else { return false }
      context.setBlendMode(.copy)
      context.interpolationQuality = .none
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drawn else { return self }
    out.space = screen
    out.info = native
    return out
  }

  func alpha(x: Int, y: Int) -> UInt8 {
    guard x >= 0, y >= 0, x < width, y < height else { return 0 }
    return bytes[bytes.startIndex + (y * width + x) * 4 + 3]
  }

  /// The frame bent into the body's shape. `foot` and `head` are parts of the frame's side;
  /// `scale` is pixels per point. The feet keep their place at (`width / 2`, `ground`) of the result.
  func warped(by body: PetBody, width: Int, height: Int, ground: Int, foot: CGFloat, head: CGFloat, scale: CGFloat) -> PetPixels {
    var out = PetPixels(width: width, height: height)
    out.space = space
    out.info = info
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

  var image: CGImage? {
    guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: space, bitmapInfo: CGBitmapInfo(rawValue: info),
      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}
