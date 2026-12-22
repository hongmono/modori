// Checks the desktop character's rules without a window:
// swiftc -parse-as-library app/tool/pet_world_check.swift app/macos/Runner/Pet{World,Body}.swift -o /tmp/pet-check && /tmp/pet-check
import CoreGraphics
import Foundation

@main
enum Check {
  static var failures = 0
  static func check(_ ok: Bool, _ name: String) {
    print(ok ? "ok   \(name)" : "FAIL \(name)")
    if !ok { failures += 1 }
  }
  static let screen = CGRect(x: 0, y: 50, width: 1600, height: 950)

  static func world(x: CGFloat = 800, y: CGFloat = 60, windows: [PetWindow] = [], random: @escaping () -> CGFloat = { 0.99 }) -> PetWorld {
    let world = PetWorld(x: x, y: y, random: random)
    world.observe(windows: windows, screens: [screen])
    return world
  }
  static func run(_ world: PetWorld, _ seconds: CGFloat, dt: CGFloat = 1 / 60, _ each: () -> Void = {}) {
    var left = seconds
    while left > 0 {
      world.step(dt)
      each()
      left -= dt
    }
  }
  static func fall(from height: CGFloat) -> (world: PetWorld, splat: PetSplat?) {
    let world = world(y: screen.minY + height)
    var splat: PetSplat?
    run(world, 1.5) { if case .splat(let now) = world.mode, splat == nil { splat = now } }
    return (world, splat)
  }

  static func main() {
    let ledge = PetWindow(id: 7, frame: CGRect(x: 400, y: 200, width: 600, height: 300))
    let front = PetWindow(id: 8, frame: CGRect(x: 600, y: 450, width: 200, height: 300))
    let spans = PetLedge.all(windows: [front, ledge], screens: [screen], headroom: 100).filter { $0.owner == .window(7) }
    check(spans.map(\.minX) == [400, 800] && spans.map(\.maxX) == [600, 1000], "a nearer window cuts the ledge behind it")
    check(PetLedge.all(windows: [PetWindow(id: 9, frame: screen)], screens: [screen], headroom: 100).count == 1, "no ledge without room above")

    let rider = world(y: 560, windows: [ledge])
    run(rider, 1)
    check(rider.support?.owner == .window(7) && rider.y == 500, "stands on a window")
    rider.observe(windows: [PetWindow(id: 7, frame: ledge.frame.offsetBy(dx: 90, dy: -40))], screens: [screen])
    check(rider.x == 890 && rider.y == 460, "rides on a window that moves")
    rider.observe(windows: [], screens: [screen])
    check(rider.mode == .air, "falls when the window closes")
    run(rider, 2, dt: 0.25)
    check(rider.support?.isFloor == true && rider.y == screen.minY, "never falls through the floor, also at a low rate")

    let low = fall(from: 150), middle = fall(from: 450), high = fall(from: 940)
    check(low.splat == nil && low.world.mode == .idle, "a low fall ends lightly")
    check(middle.splat != nil && high.splat != nil, "a high fall flattens")
    if let a = middle.splat, let b = high.splat {
      check(b.flat < a.flat && b.hold > a.hold, "higher is flatter and longer")
      check(abs(b.hold - 0.5) < 0.01 && abs(b.rise - 0.5) < 0.06, "the highest lies and rises for about half a second each")
    }
    if case .splat = high.world.mode {
      high.world.grab(at: CGPoint(x: 800, y: 80))
      check(high.world.mode == .pulled(.zero), "can be grabbed while flat")
    } else { check(false, "still flat shortly after landing") }

    let hand = world()
    run(hand, 0.5)
    hand.grab(at: CGPoint(x: 800, y: 90))
    hand.drag(to: CGPoint(x: 800, y: 150))
    check(hand.mode == .pulled(CGVector(dx: 0, dy: 60)) && hand.y == screen.minY, "stretches with its feet on the ground")
    hand.drag(to: CGPoint(x: 800, y: 260))
    check(hand.mode == .held && hand.drainEvents().contains(.popped), "comes off when pulled far")
    hand.release(velocity: CGVector(dx: 600, dy: 500))
    let from = hand.x
    run(hand, 0.2)
    check(hand.x > from && hand.mode == .air, "can be thrown")

    let under = world(y: 600, windows: [PetWindow(id: 1, frame: CGRect(x: 600, y: 100, width: 400, height: 300))])
    run(under, 2)
    under.grab(at: CGPoint(x: under.x, y: under.y + 40))
    under.observe(windows: [], screens: [screen])
    check(under.mode == .held && under.support == nil, "stays in the hand when its window closes")

    let sleeper = world { 0.05 }
    run(sleeper, 4)
    check(sleeper.mode == .sleep, "falls asleep by itself")
    let watcher = world { 0.6 }
    watcher.attentive = true
    run(watcher, 20)
    check(watcher.mode == .idle && watcher.x == 800, "stays in place while something happens in the conversation")
    watcher.attentive = false
    var walked = false
    run(watcher, 6) { if case .walk = watcher.mode { walked = true } }
    check(walked && watcher.x != 800, "walks again afterwards")
    let away = world()
    away.dozing = true
    run(away, 6)
    check(away.mode == .sleep, "sleeps while the hub is out of reach")

    // The lowest dice always choose sleep.
    for (name, lost, least) in [("", false, CGFloat(15)), (" also without the hub", true, 4)] {
      let pressed = world { 0.05 }
      pressed.dozing = lost
      run(pressed, 8)
      pressed.grab(at: CGPoint(x: 800, y: 90))
      run(pressed, 0.12)
      pressed.release(velocity: .zero)
      var awake: CGFloat = 0
      while pressed.mode != .sleep, awake < 60 {
        run(pressed, 0.1)
        awake += 0.1
      }
      check(awake >= least && awake < 60, "stays awake after a press\(name): \(awake.rounded()) s")
      pressed.toggleSleep()
      run(pressed, least)
      check(pressed.mode != .sleep, "stays awake when woken from the menu\(name)")
      pressed.toggleSleep()
      check(pressed.mode == .sleep, "sleeps at once when told to\(name)")
    }

    let calm = world(y: 900) { 0.6 }
    calm.still = true
    check(calm.support != nil && calm.y == screen.minY, "reduced motion: no fall to watch")
    run(calm, 30)
    check(calm.mode == .idle && calm.x == 800, "reduced motion: no walk")
    calm.grab(at: CGPoint(x: 800, y: 90))
    calm.drag(to: CGPoint(x: 700, y: 900))
    calm.release(velocity: CGVector(dx: 900, dy: 900))
    check(calm.mode == .idle && calm.y == screen.minY && calm.x == 700, "reduced motion: put down without flying or flattening")

    // The shape.
    let side = 350, foot = 273
    var bytes = Data(count: side * side * 4)
    for y in 91..<foot { for x in 65..<285 { for c in 0..<4 { bytes[(y * side + x) * 4 + c] = 255 } } }
    let square = PetPixels(square: bytes)!
    func shape(_ body: PetBody) -> PetPixels {
      square.warped(by: body, width: 600, height: 580, ground: 500, foot: 0.78, head: 0.26, scale: 2)
    }
    let next = square.next
    check(next.width < side && next.x < 65 && next.y < 91 && next.x + next.width > 285 && next.y + next.height > foot, "asks only for where it is")
    func cut(_ part: PetPart) -> Data {
      var out = Data()
      for y in part.y..<part.y + part.height { out.append(bytes[(y * side + part.x) * 4..<(y * side + part.x + part.width) * 4]) }
      return out
    }
    check(PetPixels(square: side, part: next, bytes: cut(next))?.bytes == square.bytes, "a part is put back in its place")
    let short = PetPart(x: 0, y: 0, width: 200, height: side)
    check(PetPixels(square: side, part: short, bytes: cut(short)) == nil, "a part that cuts it off is not shown")
    let plain = shape(PetBody())
    check(plain.alpha(x: 300, y: 499) == 255 && plain.alpha(x: 300, y: 501) == 0, "at rest it stands on the ground line")
    var body = PetBody()
    for _ in 0..<90 { body.step(1 / 60, mode: .splat(high.splat!), stride: 0, speed: .zero, bodyHeight: 91) }
    let flat = shape(body)
    let rows = (0..<580).filter { flat.alpha(x: 300, y: $0) > 128 }
    check(rows.last == 499 && flat.alpha(x: 300, y: 502) == 0, "flat, it neither floats nor sinks")
    check(CGFloat(rows.count) < 182 * 0.8, "flat, it is low: \(rows.count) of 182 rows")
    let faceTall = body.stretch(at: 0.55), faceWide = body.width(at: 0.55)
    check(faceTall > 0.75 && faceTall / faceWide > 0.5, "flat, the face stays readable: \(faceTall) by \(faceWide)")
    let mean = (0..<200).reduce(CGFloat(0)) { $0 + body.stretch(at: (CGFloat($1) + 0.5) / 200) } / 200
    check(abs(mean - body.height) < 0.01, "the parts add up to the height")
    for _ in 0..<600 { body.step(1 / 60, mode: .idle, stride: 0, speed: .zero, bodyHeight: 91) }
    check(body.plain && body.calm, "comes to rest")

    // It gives a little and is soon still again.
    func swing(_ start: (inout PetBody) -> Void) -> (least: CGFloat, most: CGFloat, seconds: CGFloat) {
      var body = PetBody()
      start(&body)
      var least: CGFloat = 1, most: CGFloat = 1, seconds: CGFloat = 0
      repeat {
        body.step(1 / 60, mode: .idle, stride: 0, speed: .zero, bodyHeight: 91)
        least = min(least, body.height)
        most = max(most, body.height)
        seconds += 1 / 60
      } while !body.plain && seconds < 5
      return (least, most, seconds)
    }
    for (name, one) in [("a press", swing { $0.poke() }), ("a landing", swing { $0.land(from: 200) }), ("coming off", swing { $0.pop() })] {
      check(one.most - one.least > 0.03 && one.most - one.least < 0.12 && one.seconds < 0.8,
            "\(name) is soft and short: \(Int((one.most - one.least) * 100))% for \((one.seconds * 100).rounded() / 100) s")
    }
    var lowest: CGFloat = 2, tall: CGFloat = 0, bend: CGFloat = 0
    var walker = PetBody()
    for i in 0..<240 {
      walker.step(1 / 60, mode: .walk(direction: 1), stride: CGFloat(i) / 10, speed: .zero, bodyHeight: 91)
      if i > 60 { lowest = min(lowest, walker.height); tall = max(tall, walker.height); bend = max(bend, abs(walker.lean)) }
    }
    check(tall - lowest > 0.02 && tall - lowest < 0.08 && bend < 6, "a walk rocks a little: \(((tall - lowest) * 100).rounded())% and \(bend.rounded()) pt")

    // Sizes.
    for size in [CGFloat(0.5), 1.5] {
      let sized = world(y: 560, windows: [ledge])
      sized.size = size
      run(sized, 1)
      check(sized.y == 500, "stands on a window at \(size)")
      sized.grab(at: CGPoint(x: 800, y: 520))
      sized.drag(to: CGPoint(x: 800, y: 520 + PetWorld.popDistance * size - 2))
      let stuck = sized.support != nil
      sized.drag(to: CGPoint(x: 800, y: 520 + PetWorld.popDistance * size + 2))
      check(stuck && sized.mode == .held, "comes off after its own length at \(size)")
      let part = PetWindow(id: 3, frame: CGRect(x: 100, y: 200, width: 400, height: 300 + 380))
      let roomy = PetWorld(x: 200, y: 890)
      roomy.size = size
      roomy.observe(windows: [part], screens: [screen])
      check(roomy.ledges.contains { !$0.isFloor } == (size < 1), "needs its own room under the top of the screen at \(size)")
    }
    // At rest one round of pictures is drawn once and shown again.
    var breath = PetBreath(rounds: ["idle": 2.8, "sleeping": 4.4])
    breath.drew("idle", 0.5)
    check(breath.steps(of: "idle", rate: 30) == nil, "a round waits until the pose has settled")
    breath.drew("greeting", 0.9)
    check(breath.steps(of: "idle", rate: 30) == 84 && breath.steps(of: "sleeping", rate: 20) == nil, "a greeting carries the breath on")
    let first = breath.next(of: "idle", steps: 84)
    check(first == 43 && abs(breath.seconds(to: first, of: 84, in: "idle") - 1.0 / 30) < 1e-6, "the next step follows what was drawn")
    var visited = Set<Int>(), at = first, passed = 0.0
    for _ in 0..<84 {
      let seconds = breath.seconds(to: at, of: 84, in: "idle")
      breath.drew("idle", seconds)
      visited.insert(at)
      passed += seconds
      at = (at + 1) % 84
    }
    check(visited.count == 84 && at == first && abs(passed - 2.8) < 1e-6, "a round has every step once and ends where it began")
    check(abs(breath.seconds(to: (first + 29) % 84, of: 84, in: "idle") - 1) < 1e-6, "after kept pictures it catches up with what was missed")
    breath.drew("sleeping", 0.02)
    check(breath.steps(of: "sleeping", rate: 20) == nil && !breath.continues(in: "idle"), "sleep begins its own round")
    check(PetBreath().steps(of: "idle", rate: 30) == nil, "a file without rounds is drawn as before")

    print(failures == 0 ? "all passed" : "\(failures) failed")
    exit(failures == 0 ? 0 : 1)
  }
}
