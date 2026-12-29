import SwiftUI

/// Draws one moment of a `BowlSim`, back to front: the table's shadow, the far side of the glass, the water
/// and everything in it, whatever has leapt or splashed out, and the near side of the glass.
struct BowlPainter {
    let sim: BowlSim
    let look: Look
    let lit: LampPalette?
    let rim: LampPalette?
    let theme: PanelTheme
    /// How brightly the water is lit from within.
    let breath: Double

    private static let cx = Bowl.center.x
    private static let lipHalf = Bowl.halfWidth(atY: Bowl.lipY) + 0.5
    private static let lipDepth: CGFloat = 2.3

    /// The glass wall and base, left open at the top.
    private static let wall = bowlPath(closed: false)
    /// Everything inside the glass.
    private static let interior = bowlPath(closed: true)

    private static func bowlPath(closed: Bool) -> Path {
        let r = Bowl.radius, center = Bowl.center
        // Angles run clockwise from the right with y pointing down, so straight down is a quarter turn.
        let lip = asin(Double((Bowl.lipY - center.y) / r))
        let foot = asin(Double((Bowl.floorY - center.y) / r))
        func point(_ angle: Double) -> CGPoint {
            CGPoint(x: center.x + r * CGFloat(cos(angle)), y: center.y + r * CGFloat(sin(angle)))
        }
        var path = Path()
        func walk(_ from: Double, _ to: Double) {
            for i in 0...32 {
                let p = point(from + (to - from) * Double(i) / 32)
                if path.isEmpty { path.move(to: p) } else { path.addLine(to: p) }
            }
        }
        // The corners where wall meets base are rounded off.
        let ease = 0.22, round: CGFloat = 3.6
        let leftCorner = point(.pi - foot), rightCorner = point(foot)
        walk(.pi - lip, .pi - foot + ease)
        path.addQuadCurve(to: CGPoint(x: leftCorner.x + round, y: leftCorner.y), control: leftCorner)
        path.addLine(to: CGPoint(x: rightCorner.x - round, y: rightCorner.y))
        path.addQuadCurve(to: point(foot - ease), control: rightCorner)
        walk(foot - ease, lip)
        if closed { path.closeSubpath() }
        return path
    }

    func paint(_ context: inout GraphicsContext) {
        table(&context)
        backGlass(&context)

        var inside = context
        inside.clip(to: Self.interior)
        water(&inside)

        outside(&context)
        knocks(&context)
        frontGlass(&context)
    }

    // MARK: Around the bowl

    /// A soft shadow, and the pool of colored light a lit bowl focuses onto whatever it stands on.
    private func table(_ context: inout GraphicsContext) {
        var flat = context
        flat.translateBy(x: Self.cx, y: Bowl.floorY + 1.2)
        flat.scaleBy(x: 1, y: 0.2)
        ellipseGlow(&flat, radius: 14, color: .black, opacity: 0.45)
        if let lit {
            flat.translateBy(x: -sim.gaze.dx * 3, y: 4)
            ellipseGlow(&flat, radius: 12, color: lit.bloom, opacity: 0.6 * breath)
        }
    }

    private func ellipseGlow(_ context: inout GraphicsContext, radius: CGFloat, color: Color, opacity: Double) {
        context.fill(
            Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)),
            with: .radialGradient(
                Gradient(colors: [color.opacity(opacity), color.opacity(0)]),
                center: .zero, startRadius: radius * 0.2, endRadius: radius
            )
        )
    }

    /// Half of the rim of the opening, seen a little from above: the far half, or the near one.
    private func lip(near: Bool) -> Path {
        var path = Path()
        for i in 0...24 {
            let angle = (near ? 0 : Double.pi) + Double.pi * Double(i) / 24
            let p = CGPoint(x: Self.cx + Self.lipHalf * CGFloat(cos(angle)), y: Bowl.lipY + Self.lipDepth * CGFloat(sin(angle)))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }

    private func backGlass(_ context: inout GraphicsContext) {
        context.fill(Self.interior, with: .color(.white.opacity(0.06)))
        context.stroke(lip(near: false), with: .color((rim?.top ?? .white).opacity(rim == nil ? 0.38 : 0.8)), lineWidth: 0.8)
    }

    // MARK: Water

    /// One edge of the water's surface. Seen a little from above it's an ellipse, with a near edge and a far one.
    private func surfaceEdge(near: Bool) -> [CGPoint] {
        let half = Bowl.halfWidth(atY: sim.water.level)
        let depth = half * 0.16 * (near ? 1 : -1)
        return stride(from: Self.cx - Bowl.radius - 1, through: Self.cx + Bowl.radius + 1, by: 1).map { x in
            let across = half > 0 ? (x - Self.cx) / half : 1
            return CGPoint(x: x, y: sim.water.surface(at: x) + depth * sqrt(max(0, 1 - across * across)))
        }
    }

    private func water(_ context: inout GraphicsContext) {
        let near = surfaceEdge(near: true), far = surfaceEdge(near: false)
        let level = sim.water.level
        let top = lit?.top ?? Color(hex: 0x3A5D69)
        let bottom = lit?.bottom ?? Color(hex: 0x15262F)

        var face = Path()
        face.addLines(far + near.reversed())
        face.closeSubpath()
        var body = Path()
        body.addLines(near + [CGPoint(x: Bowl.diameter + 2, y: Bowl.diameter), CGPoint(x: -2, y: Bowl.diameter)])
        body.closeSubpath()

        context.fill(face, with: .color(top))
        context.fill(face, with: .linearGradient(
            Gradient(colors: [.white.opacity(lit == nil ? 0.04 : 0.12), .white.opacity(lit == nil ? 0.18 : 0.45)]),
            startPoint: CGPoint(x: 0, y: level - 3),
            endPoint: CGPoint(x: 0, y: level + 3)
        ))
        context.fill(body, with: .linearGradient(
            Gradient(colors: [top, bottom]),
            startPoint: CGPoint(x: 0, y: level),
            endPoint: CGPoint(x: 0, y: Bowl.floorY)
        ))

        var wet = context
        wet.clip(to: body)
        // A ball of water is darkest round its edges, where you look through the most glass.
        wet.fill(Self.interior, with: .radialGradient(
            Gradient(stops: [.init(color: .black.opacity(0), location: 0.55), .init(color: .black.opacity(0.28), location: 1)]),
            center: CGPoint(x: Self.cx, y: Bowl.center.y - 1), startRadius: 0, endRadius: Bowl.radius + 1
        ))
        rays(&wet)
        if look == .waiting, let lit {
            // The lamp behind the bowl swells and fades with the pulse.
            var glow = wet
            glow.blendMode = .screen
            glow.fill(Self.interior, with: .radialGradient(
                Gradient(stops: [
                    .init(color: .white.opacity(0.35 * breath), location: 0),
                    .init(color: lit.top.opacity(0.4 * breath), location: 0.35),
                    .init(color: lit.top.opacity(0), location: 1),
                ]),
                center: CGPoint(x: Self.cx, y: Bowl.center.y + 3), startRadius: 0, endRadius: Bowl.radius + 2
            ))
        }

        if let fish = sim.fish, !fish.airborne, fish.y - sim.water.surface(at: fish.x) < 7 {
            // Seen from below, the surface is a mirror.
            var mirror = context
            mirror.clip(to: face)
            let surface = sim.water.surface(at: fish.x)
            mirror.translateBy(x: 0, y: 2 * surface - 1)
            mirror.scaleBy(x: 1, y: -1)
            mirror.opacity = 0.3
            draw(fish, in: &mirror)
        }

        plant(&context, front: false)
        gravel(&context)
        if let fish = sim.fish, !fish.airborne { draw(fish, in: &context) }
        flakes(&context, inWater: true)
        bubbles(&context)
        plant(&context, front: true)

        context.stroke(line(far), with: .color(.white.opacity(lit == nil ? 0.2 : 0.4)), lineWidth: 0.5)
        context.stroke(
            line(near),
            with: .color(.white.opacity(lit == nil ? 0.42 : 0.8)),
            style: StrokeStyle(lineWidth: 0.8, lineCap: .round, lineJoin: .round)
        )
    }

    private func line(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        return path
    }

    /// Shafts of light slanting down from the moving surface.
    private func rays(_ context: inout GraphicsContext) {
        let strength = lit == nil ? 0.06 : 0.17
        var light = context
        light.blendMode = .plusLighter
        for i in 0..<3 {
            let drift = sin(sim.time * (0.5 + 0.17 * Double(i)) + Double(i) * 2.4 + Double(sim.seed % 100))
            let x = Self.cx - 8 + CGFloat(i) * 8 + drift * 2.5
            var ray = Path()
            ray.addLines([
                CGPoint(x: x - 1, y: sim.water.level - 2),
                CGPoint(x: x + 1.5, y: sim.water.level - 2),
                CGPoint(x: x + 7, y: Bowl.floorY),
                CGPoint(x: x + 1, y: Bowl.floorY),
            ])
            ray.closeSubpath()
            light.fill(ray, with: .linearGradient(
                Gradient(colors: [.white.opacity(strength * (0.7 + 0.3 * drift)), .white.opacity(0)]),
                startPoint: CGPoint(x: x, y: sim.water.level),
                endPoint: CGPoint(x: x + 4, y: Bowl.floorY)
            ))
        }
    }

    private func gravel(_ context: inout GraphicsContext) {
        var random = SeededRandom(seed: sim.seed &+ 0x6772_6176)
        var bed = Path()
        bed.move(to: CGPoint(x: Self.cx - 13, y: Bowl.floorY - 1.5))
        bed.addQuadCurve(to: CGPoint(x: Self.cx + 13, y: Bowl.floorY - 1.5), control: CGPoint(x: Self.cx, y: Bowl.floorY - 5))
        bed.addLine(to: CGPoint(x: Self.cx + 13, y: Bowl.floorY + 1))
        bed.addLine(to: CGPoint(x: Self.cx - 13, y: Bowl.floorY + 1))
        bed.closeSubpath()
        var ground = context
        ground.opacity = lit == nil ? 0.6 : 0.95
        ground.fill(bed, with: .color(Color(hex: 0x5C4C3C)))

        let stones: [UInt32] = [0x9C8A72, 0xC9B89C, 0x6E5F52, 0xAE9A80, 0x7F8C91, 0xB5654A]
        for i in 0..<24 {
            let across = (Double(i) + random.between(-0.4, 0.4)) / 23 * 2 - 1
            let heap = 2.6 * (1 - across * across)
            let x = Self.cx + across * 11.5
            let y = Bowl.floorY - 0.9 - heap * random.between(0.1, 1)
            let w = random.between(1.7, 3.1), h = w * random.between(0.6, 0.8)
            let stone = Path(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
            ground.fill(stone, with: .color(Color(hex: stones[Int(random.between(0, 5.99))])))
            ground.fill(
                Path(ellipseIn: CGRect(x: x - w * 0.3, y: y - h * 0.4, width: w * 0.45, height: h * 0.3)),
                with: .color(.white.opacity(0.35))
            )
        }

        // Ripples overhead act as lenses, and throw wandering bright lines onto the bottom.
        guard lit != nil else { return }
        var light = context
        light.clip(to: bed)
        light.blendMode = .plusLighter
        for i in 0..<3 {
            var caustic = Path()
            let base = Bowl.floorY - 2 - CGFloat(i) * 0.9
            for x in stride(from: Self.cx - 9, through: Self.cx + 9, by: 1) {
                let wave = sin(Double(x) * 0.8 + sim.time * (1.4 + 0.3 * Double(i)) + Double(i) * 2)
                    + sin(Double(x) * 0.45 - sim.time * 1.1 + Double(i))
                let p = CGPoint(x: x, y: base + wave * 0.6)
                if caustic.isEmpty { caustic.move(to: p) } else { caustic.addLine(to: p) }
            }
            light.stroke(caustic, with: .color(.white.opacity(0.22)), lineWidth: 0.8)
        }
    }

    /// Blades of water weed, swaying with the current and leaning when the water rocks.
    private func plant(_ context: inout GraphicsContext, front: Bool) {
        let base = CGPoint(x: Self.cx + sim.plantSide * 9.5, y: Bowl.floorY - 2)
        let blades: [(lean: Double, height: Double, front: Bool)] = [
            (-1.4, 12.5, false), (0.6, 16, false), (1.8, 9, false), (-0.4, 7.5, true), (2.4, 6, true),
        ]
        var leaf = context
        leaf.opacity = lit == nil ? 0.62 : 0.92
        for (i, blade) in blades.enumerated() where blade.front == front {
            let sway = sin(sim.time * 1.15 + Double(i) * 1.9 + Double(sim.seed % 37)) * 1.2 - sim.water.tilt * 10
            let lean = blade.lean * sim.plantSide
            let tip = CGPoint(x: base.x + lean * 1.3 + sway, y: base.y - blade.height)
            let bend = CGPoint(x: base.x + lean - sway * 0.35, y: base.y - blade.height * 0.55)
            var path = Path()
            path.move(to: CGPoint(x: base.x + lean * 0.4 - 0.8, y: base.y))
            path.addQuadCurve(to: tip, control: CGPoint(x: bend.x - 1.1, y: bend.y))
            path.addQuadCurve(to: CGPoint(x: base.x + lean * 0.4 + 0.8, y: base.y), control: CGPoint(x: bend.x + 1.1, y: bend.y))
            path.closeSubpath()
            leaf.fill(path, with: .linearGradient(
                Gradient(colors: [Color(hex: 0x15522C), Color(hex: front ? 0x74C95A : 0x3F9A4C)]),
                startPoint: base, endPoint: tip
            ))
        }
    }

    // MARK: Fish

    private func draw(_ fish: Fish, in context: inout GraphicsContext) {
        var layer = context
        if fish.roll != 0 {
            layer.translateBy(x: fish.x, y: fish.y)
            layer.rotate(by: .radians(fish.roll))
            layer.translateBy(x: -fish.x, y: -fish.y)
        }
        // Water fades what is further back.
        layer.opacity *= (lit == nil ? 0.82 : 1) * (0.86 + 0.14 * min(max((fish.z + 6) / 12, 0), 1))
        FishArt(fish: fish, gaze: sim.gaze).draw(&layer)
    }

    // MARK: Loose things

    private func flakes(_ context: inout GraphicsContext, inWater: Bool) {
        let shades: [UInt32] = [0xF08A2E, 0xD9482A, 0xF2C14E]
        for flake in sim.flakes where flake.inWater == inWater {
            var bit = context
            bit.opacity = min(1, (12 - flake.age) / 2)
            bit.translateBy(x: flake.x, y: flake.y)
            bit.rotate(by: .radians(flake.phase + (flake.inWater ? sin(flake.age * 2) * 0.6 : flake.age * 9)))
            let chip = Path(roundedRect: CGRect(x: -0.8, y: -0.55, width: 1.6, height: 1.1), cornerRadius: 0.3)
            bit.fill(chip, with: .color(Color(hex: shades[flake.shade])))
            bit.stroke(chip, with: .color(.black.opacity(0.25)), lineWidth: 0.25)
        }
    }

    private func bubbles(_ context: inout GraphicsContext) {
        for bubble in sim.bubbles {
            let r = bubble.radius
            let rect = CGRect(x: bubble.x - r, y: bubble.y - r, width: r * 2, height: r * 2)
            context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.16)))
            context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.75)), lineWidth: 0.4)
            context.fill(
                Path(ellipseIn: CGRect(x: bubble.x - r * 0.55, y: bubble.y - r * 0.6, width: r * 0.6, height: r * 0.6)),
                with: .color(.white.opacity(0.95))
            )
        }
    }

    /// Whatever is in the air: a leaping fish, splashes, and food on its way down.
    private func outside(_ context: inout GraphicsContext) {
        if let fish = sim.fish, fish.airborne { draw(fish, in: &context) }
        flakes(&context, inWater: false)
        let color = lit?.top ?? Color(hex: 0x9CC7D6)
        for drop in sim.droplets {
            var bead = context
            bead.opacity = min(1, (1.3 - drop.age) * 2.5)
            bead.translateBy(x: drop.x, y: drop.y)
            // A falling drop is drawn out along the way it's going.
            bead.rotate(by: .radians(atan2(drop.vy, drop.vx)))
            let stretch = min(2, 1 + hypot(drop.vx, drop.vy) / 70)
            let shape = Path(ellipseIn: CGRect(x: -drop.radius * stretch, y: -drop.radius, width: drop.radius * 2 * stretch, height: drop.radius * 2))
            bead.fill(shape, with: .color(color))
            bead.stroke(shape, with: .color(.white.opacity(0.75)), lineWidth: 0.3)
        }
    }

    private func knocks(_ context: inout GraphicsContext) {
        var glass = context
        glass.clip(to: Self.interior)
        for ring in sim.rings {
            let p = ring.age / BowlSim.Ring.life
            for (delay, width) in [(0.0, 0.9), (0.25, 0.5)] where p > delay {
                let r = 1 + (p - delay) * 13
                glass.stroke(
                    Path(ellipseIn: CGRect(x: ring.x - r, y: ring.y - r, width: r * 2, height: r * 2)),
                    with: .color(.white.opacity(0.85 * (1 - p))),
                    lineWidth: width
                )
            }
        }
    }

    // MARK: Glass

    private func frontGlass(_ context: inout GraphicsContext) {
        context.fill(Self.interior, with: .radialGradient(
            Gradient(stops: [
                .init(color: .white.opacity(0), location: 0.74),
                .init(color: .white.opacity(0.09), location: 0.9),
                .init(color: .white.opacity(0.3), location: 1),
            ]),
            center: Bowl.center, startRadius: 0, endRadius: Bowl.radius
        ))

        if let rim {
            var glow = context
            glow.clip(to: Self.interior)
            glow.stroke(Self.wall, with: .color(rim.bloom.opacity(0.16)), lineWidth: 7)
            glow.stroke(Self.wall, with: .color(rim.bloom.opacity(0.22)), lineWidth: 4)
            let shading = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [rim.top, rim.bottom]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: Bowl.diameter)
            )
            context.stroke(Self.wall, with: shading, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            context.stroke(lip(near: true), with: shading, style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        } else {
            let dashed = look == .unknown
            context.stroke(
                Self.wall,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: .white.opacity(0.8), location: 0),
                        .init(color: .white.opacity(0.18), location: 0.5),
                        .init(color: .white.opacity(0.5), location: 1),
                    ]),
                    startPoint: .zero, endPoint: CGPoint(x: Bowl.diameter, y: Bowl.diameter)
                ),
                style: StrokeStyle(lineWidth: dashed ? 1.2 : 0.9, lineCap: .round, dash: dashed ? [2.5, 2.5] : [])
            )
            context.stroke(lip(near: true), with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
        var under = context
        under.translateBy(x: 0, y: 0.95)
        under.stroke(lip(near: true), with: .color(.white.opacity(0.2)), lineWidth: 0.5)

        reflections(&context)
    }

    /// The room mirrored in the glass. The highlights slide a little as you move, as they would on a real curve.
    private func reflections(_ context: inout GraphicsContext) {
        var shine = context
        shine.translateBy(x: sim.gaze.dx * 1.1, y: sim.gaze.dy * 0.8)

        func arc(_ radius: CGFloat, _ from: Double, _ to: Double) -> Path {
            var path = Path()
            for i in 0...10 {
                let angle = (from + (to - from) * Double(i) / 10) * .pi / 180
                let p = CGPoint(x: Self.cx + radius * CGFloat(cos(angle)), y: Bowl.center.y + radius * CGFloat(sin(angle)))
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            return path
        }

        shine.stroke(
            arc(Bowl.radius - 2.6, 184, 228),
            with: .linearGradient(
                Gradient(colors: [.white.opacity(0.85), .white.opacity(0.15)]),
                startPoint: CGPoint(x: 4, y: 7), endPoint: CGPoint(x: 3, y: 17)
            ),
            style: StrokeStyle(lineWidth: 1.7, lineCap: .round)
        )
        shine.stroke(arc(Bowl.radius - 2.5, 170, 174), with: .color(.white.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        shine.stroke(arc(Bowl.radius - 2.2, 20, 46), with: .color(.white.opacity(0.38)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
        shine.stroke(arc(Bowl.radius - 1.3, 312, 328), with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
    }
}

/// A goldfish modeled along its spine in three dimensions and flattened onto the glass, so it can turn toward
/// you, show both eyes, and swing its tail out of the page.
private struct FishArt {
    let fish: Fish
    let gaze: CGVector

    private struct Palette {
        let back, belly, fin: Color

        init(_ coat: Fish.Coat) {
            let (back, belly, fin): (UInt32, UInt32, UInt32) = switch coat {
            case .orange: (0xE8500E, 0xFFBA4C, 0xFF7426)
            case .sarasa: (0xFFEBDD, 0xFFFFFF, 0xFFC4AC)
            case .ruby: (0xC01C0C, 0xFF7E40, 0xF0421C)
            }
            self.back = Color(hex: back)
            self.belly = Color(hex: belly)
            self.fin = Color(hex: fin)
        }
    }

    /// Half the height of the body from nose to tail, for a fish ten points long.
    private static let profile: [(s: Double, half: Double)] = [
        (0, 0.85), (0.12, 1.75), (0.26, 2.3), (0.42, 2.45), (0.58, 2.1), (0.72, 1.45), (0.86, 0.9), (1, 0.75),
    ]

    private var size: Double { fish.length / 10 }

    private func half(_ s: Double) -> Double {
        let i = Self.profile.lastIndex { $0.s <= s } ?? 0
        guard i + 1 < Self.profile.count else { return Self.profile[i].half * size }
        let a = Self.profile[i], b = Self.profile[i + 1]
        return (a.half + (b.half - a.half) * (s - a.s) / (b.s - a.s)) * size
    }

    private func along(_ s: Double) -> Double { fish.length * (0.42 - 0.7 * s) }

    /// How far the spine swings sideways. The head barely moves and the tail sweeps widest.
    private func swing(_ s: Double) -> Double {
        fish.length * 0.085 * (0.45 + min(1, fish.speed / 12)) * s * s * sin(fish.tail - 3.2 * s)
    }

    /// A point on the fish, `forward` along its length, `down` from its spine and `side` out to its flank,
    /// as it lands on the glass.
    private func point(_ forward: Double, _ down: Double, _ side: Double) -> CGPoint {
        let ahead = forward * cos(fish.pitch) - down * sin(fish.pitch)
        let below = forward * sin(fish.pitch) + down * cos(fish.pitch)
        let across = cos(fish.yaw) * ahead - sin(fish.yaw) * side
        let depth = fish.z + sin(fish.yaw) * ahead + cos(fish.yaw) * side
        let scale = 1 + depth * 0.014
        return CGPoint(x: fish.x + across * scale, y: fish.y + below * scale + depth * 0.08)
    }

    func draw(_ context: inout GraphicsContext) {
        let colors = Palette(fish.coat)
        // Swimming away, the tail is the nearest part of it.
        if sin(fish.yaw) < -0.35 {
            body(&context, colors)
            tail(&context, colors)
            dorsal(&context, colors)
        } else {
            tail(&context, colors)
            dorsal(&context, colors)
            body(&context, colors)
        }
        pectoral(&context, colors)
        face(&context)
    }

    private func silhouette(grownBy grow: Double) -> Path {
        var path = Path()
        // Slices close enough together that their union has a smooth edge.
        for slice in 0...18 {
            let s = Double(slice) / 18
            let center = point(along(s), 0, swing(s))
            // Side on, neighboring slices overlap along the length; head on, the body's own thickness shows.
            let wide = max(0.4, abs(cos(fish.yaw)) * fish.length * 0.075 + abs(sin(fish.yaw)) * half(s) * 0.66)
            let tall = half(s)
            path.addEllipse(in: CGRect(x: center.x - wide - grow, y: center.y - tall - grow, width: (wide + grow) * 2, height: (tall + grow) * 2))
        }
        return path
    }

    private func body(_ context: inout GraphicsContext, _ colors: Palette) {
        context.fill(silhouette(grownBy: 0.35), with: .color(Color(hex: 0x4A1000).opacity(0.6)))
        let shape = silhouette(grownBy: 0)
        context.fill(shape, with: .linearGradient(
            Gradient(colors: [colors.back, colors.belly]),
            startPoint: CGPoint(x: fish.x, y: fish.y - 1.8 * size),
            endPoint: CGPoint(x: fish.x, y: fish.y + 2.2 * size)
        ))

        var skin = context
        skin.clip(to: shape)
        if fish.coat == .sarasa {
            for (s, down, radius) in [(0.14, -1.7, 1.7), (0.56, -1.0, 1.9), (0.9, 0.3, 1.1)] {
                let p = point(along(s), down * size, swing(s))
                let r = radius * size
                skin.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r * 0.8, width: r * 2, height: r * 1.6)), with: .color(Color(hex: 0xE5340F)))
            }
        }
        // A wet sheen along the back, and the curve of the gill.
        let shine = point(along(0.36), -1.25 * size, swing(0.36))
        let length = max(1, abs(cos(fish.yaw)) * 3.6) * size
        skin.fill(
            Path(ellipseIn: CGRect(x: shine.x - length / 2, y: shine.y - 0.45 * size, width: length, height: 0.9 * size)),
            with: .color(.white.opacity(0.5))
        )
        if abs(cos(fish.yaw)) > 0.45 {
            let near = cos(fish.yaw) >= 0 ? 1.0 : -1.0
            var gill = Path()
            gill.move(to: point(along(0.24), -1.4 * size, near * 1.4 * size))
            gill.addQuadCurve(to: point(along(0.25), 1.5 * size, near * 1.4 * size), control: point(along(0.38), 0.1, near * 1.5 * size))
            skin.stroke(gill, with: .color(Color(hex: 0x7A1C00).opacity(0.4)), lineWidth: 0.35)
        }
    }

    private func tail(_ context: inout GraphicsContext, _ colors: Palette) {
        let l = fish.length
        let root = along(0.94)
        let flutter = sin(fish.tail - 4) * 0.035 * l
        let base = point(root, 0, swing(0.94))
        let upper = point(root - 0.36 * l, -0.27 * l + flutter, swing(1.45))
        let notch = point(root - 0.22 * l, flutter * 0.5, swing(1.3))
        let lower = point(root - 0.34 * l, 0.3 * l + flutter, swing(1.42))

        var fan = Path()
        fan.move(to: base)
        fan.addQuadCurve(to: upper, control: point(root - 0.08 * l, -0.27 * l, swing(1.1)))
        fan.addQuadCurve(to: notch, control: point(root - 0.3 * l, -0.07 * l, swing(1.35)))
        fan.addQuadCurve(to: lower, control: point(root - 0.3 * l, 0.1 * l, swing(1.35)))
        fan.addQuadCurve(to: base, control: point(root - 0.08 * l, 0.27 * l, swing(1.1)))
        context.fill(fan, with: .linearGradient(
            Gradient(colors: [colors.fin.opacity(0.95), colors.fin.opacity(0.55)]),
            startPoint: base, endPoint: notch
        ))

        var rays = Path()
        for tip in [upper, notch, lower] {
            rays.move(to: base)
            rays.addLine(to: CGPoint(x: base.x + (tip.x - base.x) * 0.85, y: base.y + (tip.y - base.y) * 0.85))
        }
        context.stroke(rays, with: .color(.white.opacity(0.35)), lineWidth: 0.25)
    }

    private func dorsal(_ context: inout GraphicsContext, _ colors: Palette) {
        let l = fish.length
        var fin = Path()
        fin.move(to: point(along(0.28), -half(0.28) * 0.85, swing(0.28)))
        fin.addQuadCurve(
            to: point(along(0.66), -half(0.5) - 0.18 * l, swing(0.95)),
            control: point(along(0.34), -half(0.34) - 0.2 * l, swing(0.5))
        )
        fin.addQuadCurve(
            to: point(along(0.72), -half(0.72) * 0.7, swing(0.72)),
            control: point(along(0.56), -half(0.56) - 0.05 * l, swing(0.7))
        )
        fin.closeSubpath()
        context.fill(fin, with: .color(colors.fin.opacity(0.85)))

        var anal = Path()
        anal.addLines([
            point(along(0.66), half(0.66) * 0.7, swing(0.66)),
            point(along(0.92), half(0.7) + 0.11 * l, swing(1.1)),
            point(along(0.86), half(0.86) * 0.6, swing(0.86)),
        ])
        anal.closeSubpath()
        context.fill(anal, with: .color(colors.fin.opacity(0.75)))
    }

    /// The paddle fin on the flank facing you, sculling even when the fish is still.
    private func pectoral(_ context: inout GraphicsContext, _ colors: Palette) {
        let l = fish.length
        let flap = sin(fish.tail * 0.8 + 1) * 0.07 * l
        let flank = half(0.3) * 0.62
        let sides: [Double] = abs(cos(fish.yaw)) < 0.35 ? [-1, 1] : [cos(fish.yaw) >= 0 ? 1 : -1]
        for near in sides {
            var fin = Path()
            fin.move(to: point(along(0.3), half(0.3) * 0.3, near * flank))
            fin.addQuadCurve(
                to: point(along(0.58), half(0.3) * 0.75 + 0.07 * l + flap, near * (flank + 0.13 * l)),
                control: point(along(0.34), half(0.3) + 0.08 * l, near * (flank + 0.08 * l))
            )
            fin.addQuadCurve(to: point(along(0.36), half(0.36) * 0.3, near * flank), control: point(along(0.5), half(0.3) * 0.4, near * flank))
            context.fill(fin, with: .color(colors.fin.opacity(0.8)))
            context.stroke(fin, with: .color(.white.opacity(0.35)), lineWidth: 0.25)
        }
    }

    private func face(_ context: inout GraphicsContext) {
        for side in [-1.0, 1.0] {
            // An eye shows while its side of the head is toward the glass; head on, both do.
            guard side * cos(fish.yaw) + sin(fish.yaw) * 0.4 > -0.05 else { continue }
            let center = point(along(0.13), -0.4 * size, side * half(0.13) * 0.7)
            let white = 0.95 * size, pupil = 0.6 * size
            context.fill(Path(ellipseIn: CGRect(x: center.x - white, y: center.y - white, width: white * 2, height: white * 2)), with: .color(.white))
            let look = CGPoint(x: center.x + gaze.dx * 0.35, y: center.y + gaze.dy * 0.3)
            context.fill(Path(ellipseIn: CGRect(x: look.x - pupil, y: look.y - pupil, width: pupil * 2, height: pupil * 2)), with: .color(.black))
            context.fill(Path(ellipseIn: CGRect(x: look.x - pupil * 0.6, y: look.y - pupil * 0.7, width: pupil * 0.7, height: pupil * 0.7)), with: .color(.white))
        }
        guard fish.mouth > 0.1 else { return }
        let lips = point(along(0) + 0.05 * fish.length, 0.45 * size, swing(0))
        let r = (0.25 + 0.55 * fish.mouth) * size
        context.fill(Path(ellipseIn: CGRect(x: lips.x - r, y: lips.y - r, width: r * 2, height: r * 2)), with: .color(Color(hex: 0x3A0A00)))
    }
}
