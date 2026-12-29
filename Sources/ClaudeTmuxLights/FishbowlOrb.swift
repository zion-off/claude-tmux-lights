import SwiftUI

/// Lets the demo generator drive the water from its own clock, so a rendered frame shows the fish and
/// waves where they would be at that moment. The app itself never sets it.
private struct WaterClockKey: EnvironmentKey {
    static let defaultValue: Double? = nil
}

extension EnvironmentValues {
    var waterClock: Double? {
        get { self[WaterClockKey.self] }
        set { self[WaterClockKey.self] = newValue }
    }
}

/// One lamp's bowl, kept for as long as the lamp is on screen.
@MainActor
private final class BowlBox {
    private var sim: BowlSim?
    private var last: Date?
    private var seenTaps = 0
    /// Every bowl gets its own fish, gravel and timing.
    let seed = UInt64.random(in: .min ... .max)
    /// Where the lamp is within the panel, measured from its top left.
    var frame = CGRect.zero

    /// Lets the bowl live up to `date`, feeling whatever has happened around it.
    func advance(to date: Date, look: Look, senses: BowlSenses) -> BowlSim {
        var sim = sim ?? {
            seenTaps = senses.tapCount
            return BowlSim(seed: seed, look: look, pouring: true)
        }()
        let elapsed = last.map { date.timeIntervalSince($0) } ?? 0
        last = date

        var input = BowlSim.Input(look: look)
        let reading = senses.read(at: date.timeIntervalSinceReferenceDate)
        input.velocity = reading.velocity
        if let window = senses.window, frame != .zero {
            // The bowl's top left corner on screen, where y points up.
            let origin = CGPoint(x: window.frame.minX + frame.minX, y: window.frame.maxY - frame.minY)
            func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - origin.x, y: origin.y - point.y) }
            input.pointer = local(reading.pointer)
            input.pointerStillFor = reading.pointerStillFor
            input.taps = senses.taps.filter { $0.serial > seenTaps }.map { local($0.point) }.filter(Bowl.reaches)
        }
        seenTaps = senses.tapCount

        sim.advance(by: elapsed, input: input)
        self.sim = sim
        return sim
    }
}

/// Bowls for the demo generator, which draws every frame from scratch. Each is replayed from its lamp's
/// name, so it's the same bowl in every frame.
@MainActor
private enum DemoBowls {
    private static var bowls: [String: BowlSim] = [:]

    static func seed(_ salt: String) -> UInt64 {
        salt.unicodeScalars.reduce(5381) { $0 &* 33 &+ UInt64($1.value) }
    }

    static func sim(_ salt: String, look: Look, at time: Double) -> BowlSim {
        var sim = bowls[salt].flatMap { $0.time <= time + 1e-6 ? $0 : nil }
            ?? BowlSim(seed: seed(salt), look: look, pouring: false)
        while time - sim.time > 1e-6 {
            sim.advance(by: min(1.0 / 30, time - sim.time), input: BowlSim.Input(look: look))
        }
        bowls[salt] = sim
        return sim
    }
}

struct FishbowlBloom: View {
    let look: Look
    let lit: LampPalette?
    let rim: LampPalette?
    let pulse: Double

    private let reach = Throb(steady: 21, base: 21, swing: 7)
    private let opacity = Throb(steady: 0.36, base: 0.24, swing: 0.36)

    var body: some View {
        // Only a waiting lamp throws light. A busy one is just blue water.
        if let lit, look == .waiting {
            let waiting = true
            let radius = CGFloat(reach.value(waiting: waiting, pulse: pulse))
            Circle()
                .fill(RadialGradient(stops: falloffStops(lit.bloom), center: .center, startRadius: Bowl.diameter * 0.42, endRadius: radius))
                .frame(width: radius * 2, height: radius * 2)
                .offset(y: 1)
                .opacity(opacity.value(waiting: waiting, pulse: pulse))
        } else if let rim {
            RimHalo(rim: rim)
        }
    }
}

/// A glass bowl with a fish that lives its own life: it watches the pointer, startles when you tap the
/// glass, eats what you drop in the top, and gets thrown about when you shake the panel.
struct FishbowlLens: View {
    let look: Look
    let lit: LampPalette?
    let rim: LampPalette?
    let theme: PanelTheme
    let pulse: Double
    /// Tells this lamp from its neighbors when the bowl has to be the same every time it is drawn.
    let salt: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pulseOverride) private var pulseOverride
    @Environment(\.waterClock) private var waterClock

    @ObservedObject private var senses = BowlSenses.shared
    @State private var box = BowlBox()

    /// Room around the bowl for a leaping fish and whatever splashes out with it.
    private static let margin = EdgeInsets(top: 18, leading: 10, bottom: 8, trailing: 10)

    var body: some View {
        // The bowl is always alive, unless motion is reduced or a frame is being held for a still.
        let still = reduceMotion || (pulseOverride != nil && waterClock == nil)
        // A calm bowl redraws a little less often than one with something going on.
        let frameRate: Double = look == .busy || look == .waiting ? 30 : 24
        TimelineView(.animation(minimumInterval: 1 / frameRate, paused: still || waterClock != nil || !senses.isVisible)) { context in
            canvas(sim(at: context.date, still: still))
        }
        .frame(width: Bowl.diameter, height: Bowl.diameter)
        .contentShape(Circle())
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.frame = $0 }
    }

    private func sim(at date: Date, still: Bool) -> BowlSim {
        if let waterClock { return DemoBowls.sim(salt, look: look, at: waterClock) }
        if still { return BowlSim(seed: box.seed, look: look, pouring: false) }
        return box.advance(to: date, look: look, senses: senses)
    }

    private func canvas(_ sim: BowlSim) -> some View {
        let painter = BowlPainter(sim: sim, look: look, lit: lit, rim: rim, theme: theme, breath: burn(look, pulse: pulse))
        let margin = Self.margin
        return Color.clear
            .overlay(alignment: .topLeading) {
                Canvas { context, _ in
                    context.translateBy(x: margin.leading, y: margin.top)
                    painter.paint(&context)
                }
                .frame(
                    width: Bowl.diameter + margin.leading + margin.trailing,
                    height: Bowl.diameter + margin.top + margin.bottom
                )
                .offset(x: -margin.leading, y: -margin.top)
                .allowsHitTesting(false)
            }
    }
}
