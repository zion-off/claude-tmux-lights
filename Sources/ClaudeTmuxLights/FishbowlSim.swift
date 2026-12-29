import CoreGraphics
import Foundation

// What happens inside a fishbowl: the water, the fish and everything drifting about with them. Nothing here
// draws or reads the mouse, so it can be driven by a test or a demo clock as easily as by the app.

/// The shape of a bowl, in points from the top left of the lamp: a sphere of glass cut open near the top and
/// flattened underneath.
enum Bowl {
    static let diameter = Metrics.lampSize
    static let center = CGPoint(x: diameter / 2, y: diameter / 2 + 0.5)
    static let radius = diameter / 2 - 0.5
    /// Where the glass is cut open.
    static let lipY: CGFloat = 4.6
    /// Where the water rests in a full bowl.
    static let waterY: CGFloat = 10
    /// The flat bottom.
    static let floorY: CGFloat = 31.6

    /// How far the glass is from the middle line at height `y`.
    static func halfWidth(atY y: CGFloat) -> CGFloat {
        let dy = y - center.y
        return sqrt(max(0, radius * radius - dy * dy))
    }

    /// Whether a click at `point` is meant for this bowl: on the glass, or just above its open top.
    static func reaches(_ point: CGPoint) -> Bool {
        if hypot(point.x - center.x, point.y - center.y) <= radius + 1 { return true }
        return abs(point.x - center.x) <= halfWidth(atY: lipY) && point.y >= -4 && point.y < center.y
    }
}

/// A random stream that replays exactly from its seed, so a demo draws the same bowl every time.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func between(_ low: Double, _ high: Double) -> Double {
        .random(in: low...high, using: &self)
    }
}

/// The water's surface. Small ripples travel across a row of columns and bounce off the glass, while the
/// whole surface rocks and heaves as one body when the bowl is carried about. Offsets are in points, and
/// positive is down, as on screen.
struct Water {
    private static let columns = 32
    private static let left = Double(Bowl.center.x - Bowl.radius)
    private static let spacing = Double(Bowl.radius) * 2 / Double(columns - 1)

    private var height = [Double](repeating: 0, count: columns)
    private var speed = [Double](repeating: 0, count: columns)
    /// The slope of the surface as it rocks from side to side.
    private(set) var tilt = 0.0
    var tiltSpeed = 0.0
    private(set) var heave = 0.0
    var heaveSpeed = 0.0
    /// From 0, empty, to 1, full.
    var fill = 1.0

    var level: Double { Double(Bowl.floorY) - Double(Bowl.floorY - Bowl.waterY) * fill }

    /// The height of the surface at `x`.
    func surface(at x: Double) -> Double {
        let position = min(max((x - Self.left) / Self.spacing, 0), Double(Self.columns - 1))
        let i = min(Int(position), Self.columns - 2)
        let t = position - Double(i)
        let ripple = height[i] * (1 - t) + height[i + 1] * t
        return level + heave + tilt * (x - Double(Bowl.center.x)) + ripple
    }

    /// Roughly how much the water is still moving.
    var energy: Double {
        speed.reduce(0) { $0 + abs($1) } / Double(Self.columns) + abs(tiltSpeed) + abs(heaveSpeed)
    }

    /// Pushes the surface near `x`, downward for a positive `impulse`.
    mutating func disturb(at x: Double, by impulse: Double, width: Double = 2) {
        for i in 0..<Self.columns {
            let distance = (Self.left + Double(i) * Self.spacing - x) / width
            speed[i] += impulse * exp(-distance * distance)
        }
    }

    mutating func step(_ dt: Double) {
        let stiffness = pow(22 / Self.spacing, 2)
        for i in 0..<Self.columns {
            let neighbors = height[max(i - 1, 0)] + height[min(i + 1, Self.columns - 1)]
            speed[i] += (stiffness * (neighbors - 2 * height[i]) - 6 * height[i] - 2.4 * speed[i]) * dt
        }
        for i in 0..<Self.columns { height[i] += speed[i] * dt }
        // Water is neither made nor lost by rippling.
        let mean = height.reduce(0, +) / Double(Self.columns)
        for i in 0..<Self.columns { height[i] = min(max(height[i] - mean, -3.5), 3.5) }

        let rock = 2 * Double.pi / 0.85
        tiltSpeed += (-rock * rock * tilt - 2 * 0.1 * rock * tiltSpeed) * dt
        tilt = min(max(tilt + tiltSpeed * dt, -0.42), 0.42)
        let bounce = 2 * Double.pi / 0.55
        heaveSpeed += (-bounce * bounce * heave - 2 * 0.16 * bounce * heaveSpeed) * dt
        heave = min(max(heave + heaveSpeed * dt, -3), 3)
    }
}

struct Fish {
    enum Coat: CaseIterable { case orange, sarasa, ruby }

    var x: Double
    var y: Double
    /// Distance from the middle of the bowl toward the viewer.
    var z = 0.0
    /// The compass heading seen from above: 0 swims right, a quarter turn comes toward the viewer.
    var yaw = 0.0
    /// Positive is nose down.
    var pitch = 0.0
    var roll = 0.0
    var speed = 0.0
    /// Vertical speed, positive downward.
    var rise = 0.0
    /// Sideways speed while out of the water.
    var drift = 0.0
    /// Where the tail is in its beat.
    var tail = 0.0
    /// From 0, shut, to 1, gulping.
    var mouth = 0.0
    var airborne = false
    let length: Double
    let coat: Coat
}

struct BowlSim {
    /// What a bowl can sense at one moment.
    struct Input {
        var look: Look
        /// The pointer, relative to the bowl.
        var pointer: CGPoint?
        var pointerStillFor = Double.infinity
        /// How fast the panel is being carried, in screen points a second with y pointing up.
        var velocity = CGVector.zero
        /// Clicks since the last moment, relative to the bowl.
        var taps: [CGPoint] = []
    }

    struct Flake {
        var x, y, fall, age: Double
        var inWater = false
        let phase: Double
        let shade: Int
    }

    struct Bubble {
        var x, y: Double
        let radius, phase: Double
    }

    struct Droplet {
        var x, y, vx, vy: Double
        var age = 0.0
        let radius: Double
    }

    /// The mark a knuckle leaves on the glass for an instant.
    struct Ring {
        let x, y: Double
        var age = 0.0
        static let life = 0.55
    }

    let seed: UInt64
    /// 1 when the plant grows on the right and the bubbles rise on the left, -1 the other way round.
    let plantSide: Double

    private(set) var time = 0.0
    private(set) var look: Look
    private(set) var water = Water()
    private(set) var fish: Fish?
    private(set) var flakes: [Flake] = []
    private(set) var bubbles: [Bubble] = []
    private(set) var droplets: [Droplet] = []
    private(set) var rings: [Ring] = []
    /// Which way the pointer is from the bowl, eased, with each part from -1 to 1. Eyes and reflections follow it.
    private(set) var gaze = CGVector.zero

    private var random: SeededRandom
    private var pouring: Bool
    private let phase: Double
    private var goal = SIMD3<Double>(0, 0, 0)
    private var nextGoal = 0.0
    private var nextBubble = 1.0
    private var nextJump = Double.infinity
    /// Set while the fish is racing for the surface to leap out of it.
    private var leapUntil = 0.0
    private var startledUntil = 0.0
    private var dizzyUntil = 0.0
    private var hideout = SIMD3<Double>(0, 0, 0)
    private var knocks: [Double] = []
    private var shake = 0.0
    private var busyFor = 0.0
    private var lastVelocity: CGVector?
    private var lastPointer: CGPoint?

    private static let cx = Double(Bowl.center.x)
    private static let floor = Double(Bowl.floorY)

    var isStartled: Bool { time < startledUntil }
    var isDizzy: Bool { time < dizzyUntil }

    /// A new bowl. With `pouring`, it starts empty, fills, and then the fish drops in.
    init(seed: UInt64, look: Look, pouring: Bool) {
        self.seed = seed
        self.look = look
        self.pouring = pouring
        var random = SeededRandom(seed: seed)
        plantSide = random.between(0, 1) < 0.5 ? -1 : 1
        phase = random.between(0, 2 * .pi)
        nextBubble = random.between(0.3, 3)
        self.random = random
        if look == .waiting { nextJump = random.between(0.5, 1.5) }
        if pouring {
            water.fill = 0.04
        } else if look != .down {
            fish = newFish()
        }
    }

    mutating func advance(by elapsed: Double, input: Input) {
        let elapsed = min(max(elapsed, 0), 0.1)
        react(to: input, elapsed: elapsed)
        var remaining = elapsed
        while remaining > 1e-9 {
            let dt = min(remaining, 1.0 / 60)
            step(dt, input: input)
            remaining -= dt
        }
    }

    // MARK: Things that happen to the bowl

    private mutating func react(to input: Input, elapsed: Double) {
        if input.look != look { change(to: input.look) }
        for tap in input.taps {
            if tap.y < water.surface(at: tap.x) + 0.5 { feed(at: tap.x) } else { knock(at: tap) }
        }
        carry(at: input.velocity)
        stir(with: input.pointer)
    }

    private mutating func change(to new: Look) {
        let old = look
        look = new
        nextGoal = time
        if new == .waiting { nextJump = time + 0.35 }
        // A job well done earns supper.
        if old == .busy, new == .idle, busyFor >= 5 { feed(at: Self.cx + random.between(-5, 5)) }
        if new != .busy { busyFor = 0 }
        if new == .down {
            fish = nil
        } else if old == .down, fish == nil, !pouring {
            fish = newFish()
        }
    }

    mutating func feed(at x: Double) {
        let x = min(max(x, Self.cx - 7), Self.cx + 7)
        for _ in 0..<4 {
            flakes.append(Flake(
                x: x + random.between(-2.5, 2.5),
                y: Double(Bowl.lipY) - random.between(0, 4),
                fall: 0,
                age: 0,
                phase: random.between(0, 6.28),
                shade: Int(random.between(0, 2.99))
            ))
        }
        if flakes.count > 12 { flakes.removeFirst(flakes.count - 12) }
    }

    /// A knock on the glass sends the fish darting to the far side. Keep knocking and it stays there.
    mutating func knock(at point: CGPoint) {
        rings.append(Ring(x: point.x, y: point.y))
        water.disturb(at: point.x, by: 18)
        knocks = knocks.filter { time - $0 < 4 } + [time]
        let away = point.x < Bowl.center.x ? 1.0 : -1.0
        hideout = SIMD3(Self.cx + away * 8, Self.floor - 8, -5.5)
        startledUntil = time + (knocks.count >= 4 ? 5 : 1.6)
        leapUntil = 0
        if fish?.airborne == false { fish?.speed = 20 }
    }

    /// Water has weight: it lags when the panel sets off and runs on when the panel stops.
    private mutating func carry(at velocity: CGVector) {
        defer { lastVelocity = velocity }
        guard let last = lastVelocity else { return }
        let dx = min(max(velocity.dx - last.dx, -1500), 1500)
        let dy = min(max(velocity.dy - last.dy, -1500), 1500)
        let size = hypot(dx, dy)
        guard size > 1 else { return }
        water.tiltSpeed += dx * 0.0028
        water.heaveSpeed += dy * 0.008
        if size > 40 { water.disturb(at: Self.cx + random.between(-10, 10), by: size * 0.012) }
        // Only real jolts count toward dizziness, not the jitter in the speed of an ordinary drag.
        shake += Double(max(0, size - 250)) / 1000
    }

    /// Running the pointer through the surface drags the water with it.
    private mutating func stir(with pointer: CGPoint?) {
        defer { lastPointer = pointer }
        guard let pointer, let last = lastPointer else { return }
        let move = hypot(pointer.x - last.x, pointer.y - last.y)
        guard move > 0.5,
              abs(pointer.y - water.surface(at: pointer.x)) < 4,
              abs(pointer.x - Bowl.center.x) < Bowl.radius
        else { return }
        let direction = pointer.y >= last.y ? 1.0 : -1.0
        water.disturb(at: pointer.x, by: direction * min(move, 12) * 2.2, width: 1.8)
        if move > 7 { spray(at: pointer.x, strength: 0.4) }
    }

    private mutating func spray(at x: Double, strength: Double) {
        for _ in 0..<max(1, Int(7 * strength)) {
            droplets.append(Droplet(
                x: x + random.between(-2, 2),
                y: water.surface(at: x) - 0.5,
                vx: random.between(-18, 18),
                vy: -random.between(18, 46) * min(1, 0.4 + strength * 0.6),
                radius: random.between(0.45, 0.95)
            ))
        }
    }

    private mutating func splash(at x: Double, strength: Double) {
        water.disturb(at: x, by: 24 * strength)
        spray(at: x, strength: strength)
    }

    // MARK: Time passing

    private mutating func step(_ dt: Double, input: Input) {
        time += dt
        if look == .busy { busyFor += dt }
        pour(dt)
        water.step(dt)
        spill(dt)
        swim(dt, input: input)
        sink(dt)
        bubble(dt)
        fly(dt)
        for i in rings.indices { rings[i].age += dt }
        rings.removeAll { $0.age >= Ring.life }
        look(toward: input, dt)

        shake *= exp(-dt * 1.2)
        if shake > 5, !isDizzy, fish != nil {
            dizzyUntil = time + 3
            shake = 0
        }
    }

    private mutating func pour(_ dt: Double) {
        guard water.fill < 1 else {
            pouring = false
            return
        }
        water.fill = min(1, water.fill + dt * (pouring ? 0.9 : 0.06))
        guard pouring else { return }
        water.disturb(at: Self.cx + 2 * sin(time * 9), by: 90 * dt)
        if water.fill > 0.6, fish == nil, look != .down {
            var arrival = newFish()
            arrival.x = Self.cx + 3
            arrival.y = -5
            arrival.airborne = true
            fish = arrival
        }
    }

    /// Rock the bowl hard enough and some of the water goes over the side. It tops itself up slowly.
    private mutating func spill(_ dt: Double) {
        guard abs(water.tilt) > 0.3, abs(water.tiltSpeed) > 1.2 else { return }
        water.fill = max(0.72, water.fill - 0.3 * dt)
        guard random.between(0, 1) < dt * 30, droplets.count < 40 else { return }
        let side = water.tilt > 0 ? -1.0 : 1.0
        let x = Self.cx + side * Double(Bowl.halfWidth(atY: water.level)) * 0.85
        droplets.append(Droplet(
            x: x,
            y: water.surface(at: x) - 1,
            vx: side * random.between(8, 24),
            vy: -random.between(30, 60),
            radius: random.between(0.55, 1)
        ))
    }

    private mutating func sink(_ dt: Double) {
        var kept: [Flake] = []
        for var flake in flakes {
            flake.age += dt
            if flake.inWater {
                let bed = Self.floor - 3.5
                if flake.y < bed {
                    flake.y = max(flake.y + 2.2 * dt, water.surface(at: flake.x) + 0.3)
                    flake.x += sin(time * 2.3 + flake.phase) * 1.4 * dt
                }
            } else {
                flake.fall += 70 * dt
                flake.y += flake.fall * dt
                if flake.y >= water.surface(at: flake.x) {
                    flake.inWater = true
                    water.disturb(at: flake.x, by: 4, width: 1)
                }
            }
            let reach = max(0, Double(Bowl.halfWidth(atY: flake.y)) - 1.5)
            flake.x = min(max(flake.x, Self.cx - reach), Self.cx + reach)
            if flake.age < 12 { kept.append(flake) }
        }
        flakes = kept
    }

    private mutating func bubble(_ dt: Double) {
        if look != .down, !pouring, time >= nextBubble, bubbles.count < 14 {
            bubbles.append(Bubble(
                x: Self.cx - plantSide * 7 + random.between(-1, 1),
                y: Self.floor - 4,
                radius: random.between(0.5, look == .busy ? 1.05 : 1.3),
                phase: random.between(0, 6.28)
            ))
            // Work stirs up a steady stream; otherwise there's one now and then.
            nextBubble = time + (look == .busy ? random.between(0.14, 0.34) : random.between(2.5, 7))
        }
        var kept: [Bubble] = []
        for var bubble in bubbles {
            bubble.y -= (6 + bubble.radius * 6) * dt
            bubble.x += sin(time * 9 + bubble.phase) * 3 * dt
            if bubble.y - bubble.radius <= water.surface(at: bubble.x) {
                water.disturb(at: bubble.x, by: -bubble.radius * 3, width: 1)
            } else {
                kept.append(bubble)
            }
        }
        bubbles = kept
    }

    private mutating func fly(_ dt: Double) {
        var kept: [Droplet] = []
        for var drop in droplets {
            drop.age += dt
            drop.vy += 130 * dt
            drop.x += drop.vx * dt
            drop.y += drop.vy * dt
            let insideGlass = abs(drop.x - Self.cx) < Double(Bowl.halfWidth(atY: drop.y))
            if drop.vy > 0, insideGlass, drop.y >= water.surface(at: drop.x) {
                water.disturb(at: drop.x, by: 3.5, width: 0.9)
            } else if drop.age < 1.3, drop.y < Double(Bowl.diameter) + 3 {
                kept.append(drop)
            }
        }
        droplets = kept
    }

    private mutating func look(toward input: Input, _ dt: Double) {
        var target = CGVector.zero
        if let pointer = attention(input) {
            target.dx = min(max((pointer.x - Bowl.center.x) / 40, -1), 1)
            target.dy = min(max((pointer.y - Bowl.center.y) / 40, -1), 1)
        }
        let ease = 1 - exp(-dt * 7)
        gaze.dx += (target.dx - gaze.dx) * ease
        gaze.dy += (target.dy - gaze.dy) * ease
    }

    // MARK: The fish

    private mutating func newFish() -> Fish {
        let coats = Fish.Coat.allCases
        var fish = Fish(
            x: Self.cx + random.between(-6, 6),
            y: look == .idle ? Self.floor - 6 : look == .waiting ? Double(Bowl.waterY) + 6 : random.between(18, 25),
            length: random.between(9.6, 11),
            coat: coats[Int(random.between(0, Double(coats.count) - 0.01))]
        )
        fish.yaw = random.between(0, 1) < 0.5 ? 0 : .pi
        fish.tail = random.between(0, 6.28)
        fish.z = random.between(-3, 3)
        goal = SIMD3(fish.x, fish.y, fish.z)
        return fish
    }

    /// The pointer, if it's close by and moving enough to be worth watching.
    private func attention(_ input: Input) -> CGPoint? {
        guard let pointer = input.pointer, input.pointerStillFor < 5,
              hypot(pointer.x - Bowl.center.x, pointer.y - Bowl.center.y) < 55
        else { return nil }
        return pointer
    }

    private mutating func swim(_ dt: Double, input: Input) {
        guard var fish else { return }
        defer { self.fish = fish }
        fish.mouth = max(0, fish.mouth - dt * 3.5)
        fish.tail += dt * (4.5 + fish.speed * 1.1)

        if fish.airborne {
            soar(&fish, dt)
            return
        }
        if isDizzy {
            tumble(&fish, dt)
            contain(&fish)
            return
        }
        fish.roll *= exp(-dt * 5)

        if look == .waiting, time >= nextJump, !isStartled, water.fill > 0.9 {
            leapUntil = time + 1.5
            nextJump = time + random.between(3.5, 6.5)
        }

        if isStartled {
            steer(&fish, toward: hideout, speed: 30, turn: 13, dt: dt)
        } else if time < leapUntil {
            let surface = water.surface(at: fish.x)
            steer(&fish, toward: SIMD3(fish.x + cos(fish.yaw) * 4, surface - 4, 0), speed: 22, turn: 8, dt: dt)
            if fish.y < surface + 5 { launch(&fish) }
        } else if let flake = nearestFlake(to: fish) {
            hunt(&fish, flake, dt)
        } else if let pointer = attention(input) {
            let surface = water.surface(at: Self.cx)
            let spot = SIMD3(
                min(max(pointer.x, Self.cx - 10), Self.cx + 10),
                min(max(pointer.y, surface + 4), Self.floor - 5),
                5.5
            )
            let facing: Double = abs(pointer.x - fish.x) < 4 ? .pi / 2 : pointer.x > fish.x ? 0 : .pi
            steer(&fish, toward: spot, speed: 15, turn: 7, facing: facing, dt: dt)
        } else {
            idle(&fish, dt)
        }
        contain(&fish)
    }

    /// What the fish gets up to when nothing in particular has its attention.
    private mutating func idle(_ fish: inout Fish, _ dt: Double) {
        switch look {
        case .busy:
            // Laps of the bowl, rounding the far side and coming past the front.
            let a = time * 1.3 + phase
            let spot = SIMD3(Self.cx + cos(a) * 9, Double(Bowl.center.y) + 4 + sin(2 * a) * 3, sin(a) * 5.5)
            steer(&fish, toward: spot, speed: 15, turn: 6, dt: dt)
        case .waiting:
            // Up near the top, face to the glass, asking for you.
            let spot = SIMD3(Self.cx + sin(time * 0.8 + phase) * 7, water.surface(at: fish.x) + 3.5, 5)
            steer(&fish, toward: spot, speed: 9, turn: 5, facing: .pi / 2, dt: dt)
            if sin(time * 5 + phase) > 0.85 { fish.mouth = max(fish.mouth, 0.8) }
        case .idle, .shell, .unknown, .down:
            let resting = look == .idle
            if time >= nextGoal {
                let low = resting && random.between(0, 1) < 0.8
                goal = SIMD3(
                    Self.cx + random.between(-10, 10),
                    // Mostly below the number on the glass.
                    low ? Self.floor - random.between(4, 6) : random.between(20, 26),
                    random.between(-5, 5)
                )
                nextGoal = time + (resting ? random.between(4, 10) : random.between(2, 5))
            }
            // Once it has arrived it settles side-on and hangs there, fins stirring.
            let side = cos(fish.yaw) >= 0 ? 0 : Double.pi
            var spot = goal
            spot.y += sin(time * 1.6 + phase) * 0.7
            steer(&fish, toward: spot, speed: resting ? 3 : 7, turn: resting ? 2.2 : 3.5, facing: side, dt: dt)
        }
    }

    /// Fish push off with their tails and then glide, so speed builds quickly and fades slowly.
    private func steer(_ fish: inout Fish, toward spot: SIMD3<Double>, speed: Double, turn: Double, facing: Double? = nil, dt: Double) {
        let dx = spot.x - fish.x, dz = spot.z - fish.z
        let distance = hypot(dx, dz)
        let arrived = distance < 1.5
        let heading = arrived ? facing ?? fish.yaw : atan2(dz, dx)
        let error = atan2(sin(heading - fish.yaw), cos(heading - fish.yaw))
        fish.yaw += min(max(error, -turn * dt), turn * dt)

        let wanted = arrived ? 0 : min(speed, distance * 1.8) * max(0.15, cos(error))
        fish.speed += (wanted - fish.speed) * (1 - exp(-dt * (wanted > fish.speed ? 6 : 2.2)))
        fish.x += cos(fish.yaw) * fish.speed * dt
        fish.z += sin(fish.yaw) * fish.speed * dt

        let climb = min(max((spot.y - fish.y) * 1.8, -speed * 0.7), speed * 0.7)
        fish.rise += (climb - fish.rise) * (1 - exp(-dt * 5))
        fish.y += fish.rise * dt
        let pitch = min(max(atan2(fish.rise, max(fish.speed, 4)), -0.7), 0.7)
        fish.pitch += (pitch - fish.pitch) * (1 - exp(-dt * 8))
    }

    private func contain(_ fish: inout Fish) {
        let bottom = Self.floor - 4
        let top = min(water.surface(at: fish.x) + fish.length * 0.3, bottom)
        fish.y = min(max(fish.y, top), bottom)
        let reach = max(0, Double(Bowl.halfWidth(atY: fish.y)) - 1.5 - abs(cos(fish.yaw)) * fish.length * 0.45)
        fish.x = min(max(fish.x, Self.cx - reach), Self.cx + reach)
        fish.z = min(max(fish.z, -6), 6)
    }

    private mutating func launch(_ fish: inout Fish) {
        leapUntil = 0
        fish.airborne = true
        fish.rise = -random.between(54, 64)
        fish.drift = (fish.x > Self.cx ? -1 : 1) * random.between(5, 10)
        fish.yaw = fish.drift > 0 ? 0 : .pi
        splash(at: fish.x, strength: 0.8)
    }

    private mutating func soar(_ fish: inout Fish, _ dt: Double) {
        fish.rise += 130 * dt
        fish.y += fish.rise * dt
        fish.x = min(max(fish.x + fish.drift * dt, Self.cx - 8), Self.cx + 8)
        fish.z *= exp(-dt * 4)
        fish.pitch = atan2(fish.rise, abs(fish.drift) + 16)
        fish.tail += dt * 16
        guard fish.rise > 0, fish.y >= water.surface(at: fish.x) + 1 else { return }
        fish.airborne = false
        fish.rise *= 0.35
        fish.speed = 7
        splash(at: fish.x, strength: 1.1)
    }

    /// Shaken until it can't tell which way is up.
    private func tumble(_ fish: inout Fish, _ dt: Double) {
        fish.yaw += dt * 2.4
        fish.roll = sin(time * 2.6 + phase) * 1.3
        fish.pitch *= exp(-dt * 3)
        fish.speed *= exp(-dt * 2)
        fish.x += water.tiltSpeed * dt * 3
        fish.y += sin(time * 1.9) * 3 * dt
    }

    private func nearestFlake(to fish: Fish) -> Int? {
        flakes.indices.filter { flakes[$0].inWater }.min {
            hypot(flakes[$0].x - fish.x, flakes[$0].y - fish.y) < hypot(flakes[$1].x - fish.x, flakes[$1].y - fish.y)
        }
    }

    private mutating func hunt(_ fish: inout Fish, _ index: Int, _ dt: Double) {
        let flake = flakes[index]
        // Aim so the mouth, not the middle of the fish, ends up on the food.
        let side = flake.x >= fish.x ? 1.0 : -1.0
        let spot = SIMD3(flake.x - side * fish.length * 0.34, flake.y, 3)
        steer(&fish, toward: spot, speed: 17, turn: 8, facing: side > 0 ? 0 : .pi, dt: dt)
        let nose = fish.length * 0.4
        let mouthX = fish.x + cos(fish.yaw) * cos(fish.pitch) * nose
        let mouthY = fish.y + sin(fish.pitch) * nose
        if hypot(flake.x - mouthX, flake.y - mouthY) < 3 || hypot(flake.x - fish.x, flake.y - fish.y) < 2.5 {
            flakes.remove(at: index)
            fish.mouth = 1
        }
    }
}
