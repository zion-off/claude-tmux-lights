import CoreGraphics
import Testing
@testable import ClaudeTmuxLights

struct BowlSimTests {
    private let cx = Double(Bowl.center.x)

    /// Lets a bowl live for `seconds`, at the frame rate the app uses.
    private func run(_ sim: inout BowlSim, _ seconds: Double, input: (Double) -> BowlSim.Input, each: (BowlSim) -> Void = { _ in }) {
        let dt = 1.0 / 30
        var t = 0.0
        while t < seconds {
            sim.advance(by: dt, input: input(t))
            each(sim)
            t += dt
        }
    }

    private func run(_ sim: inout BowlSim, _ seconds: Double, _ look: Look) {
        run(&sim, seconds, input: { _ in .init(look: look) })
    }

    @Test(arguments: [Look.busy, .waiting, .idle, .shell, .unknown])
    func theFishStaysInTheBowl(look: Look) {
        for seed in UInt64(1)...6 {
            var sim = BowlSim(seed: seed, look: look, pouring: false)
            var random = SeededRandom(seed: seed)
            run(&sim, 40, input: { t in
                var input = BowlSim.Input(look: look)
                input.pointer = CGPoint(x: random.between(-20, 54), y: random.between(-10, 44))
                input.pointerStillFor = 0
                if Int(t * 30) % 90 == 0 { input.taps = [CGPoint(x: random.between(2, 32), y: random.between(0, 30))] }
                if t > 20, t < 22 { input.velocity = CGVector(dx: 1800 * sin(t * 18), dy: 900 * cos(t * 23)) }
                return input
            }, each: { sim in
                guard let fish = sim.fish else { return }
                #expect(abs(fish.x - cx) <= Double(Bowl.radius))
                #expect(fish.y <= Double(Bowl.floorY))
                if !fish.airborne { #expect(fish.y >= Double(Bowl.lipY)) }
                #expect(fish.x.isFinite && fish.y.isFinite && fish.yaw.isFinite)
            })
        }
    }

    @Test func aNewBowlFillsAndThenTheFishDropsIn() {
        var sim = BowlSim(seed: 1, look: .busy, pouring: true)
        #expect(sim.fish == nil)
        #expect(sim.water.fill < 0.1)
        run(&sim, 3, .busy)
        #expect(sim.water.fill == 1)
        #expect(sim.fish?.airborne == false)
    }

    @Test func aWaitingFishLeapsOutOfTheWaterAndLandsAgain() {
        var sim = BowlSim(seed: 4, look: .busy, pouring: false)
        run(&sim, 2, .busy)
        var highest = Double.infinity
        run(&sim, 3, input: { _ in .init(look: .waiting) }, each: { highest = min(highest, $0.fish!.y) })
        #expect(highest < Double(Bowl.lipY))
        #expect(sim.fish?.airborne == false)
    }

    @Test func aBusyFishNeverLeaps() {
        var sim = BowlSim(seed: 4, look: .busy, pouring: false)
        run(&sim, 30, input: { _ in .init(look: .busy) }, each: { #expect($0.fish?.airborne == false) })
    }

    @Test(arguments: 1...8)
    func foodDroppedInTheTopGetsEaten(seed: Int) {
        var sim = BowlSim(seed: UInt64(seed), look: .idle, pouring: false)
        var input = BowlSim.Input(look: .idle)
        input.taps = [CGPoint(x: 13, y: 5)]
        sim.advance(by: 1.0 / 30, input: input)
        #expect(sim.flakes.count == 4)
        // Flakes dissolve after 12 seconds, so an empty bowl before then means they were eaten.
        run(&sim, 9, .idle)
        #expect(sim.flakes.isEmpty)
    }

    @Test func knockingOnTheGlassSendsTheFishToTheFarSide() {
        for x in [4.0, 30.0] {
            var sim = BowlSim(seed: 2, look: .busy, pouring: false)
            run(&sim, 2, .busy)
            var input = BowlSim.Input(look: .busy)
            input.taps = [CGPoint(x: x, y: 20)]
            sim.advance(by: 1.0 / 30, input: input)
            #expect(sim.isStartled)
            run(&sim, 1.3, .busy)
            #expect((sim.fish!.x - cx) * (x - cx) < 0)
        }
    }

    @Test func shakingMakesTheFishDizzyButCarryingThePanelDoesNot() {
        var carried = BowlSim(seed: 3, look: .busy, pouring: false)
        var random = SeededRandom(seed: 3)
        run(&carried, 8, input: { _ in
            var input = BowlSim.Input(look: .busy)
            input.velocity = CGVector(dx: 600 + random.between(-100, 100), dy: random.between(-60, 60))
            return input
        }, each: { #expect(!$0.isDizzy) })

        var shaken = BowlSim(seed: 3, look: .busy, pouring: false)
        var dizzy = false
        run(&shaken, 1.5, input: { t in
            var input = BowlSim.Input(look: .busy)
            input.velocity = CGVector(dx: 1500 * sin(t * 19), dy: 0)
            return input
        }, each: { dizzy = dizzy || $0.isDizzy })
        #expect(dizzy)
    }

    @Test func shakenWaterSpillsThenSettlesAndTopsUp() {
        var sim = BowlSim(seed: 5, look: .idle, pouring: false)
        var lowest = 1.0
        var splashed = false
        run(&sim, 1.5, input: { t in
            var input = BowlSim.Input(look: .idle)
            input.velocity = CGVector(dx: 1500 * sin(t * 8), dy: 0)
            return input
        }, each: {
            lowest = min(lowest, $0.water.fill)
            splashed = splashed || !$0.droplets.isEmpty
        })
        #expect(splashed)
        #expect(lowest < 1)
        run(&sim, 15, .idle)
        #expect(sim.water.fill == 1)
        #expect(sim.water.energy < 0.5)
        #expect(sim.droplets.isEmpty)
    }

    @Test func finishingARealJobBringsSupperButAQuickOneDoesNot() {
        for (worked, fed) in [(8.0, true), (2.0, false)] {
            var sim = BowlSim(seed: 6, look: .busy, pouring: false)
            run(&sim, worked, .busy)
            sim.advance(by: 1.0 / 30, input: .init(look: .idle))
            #expect(sim.flakes.isEmpty != fed)
        }
    }

    @Test func aDisconnectedBowlHasNoFish() {
        var sim = BowlSim(seed: 7, look: .down, pouring: true)
        run(&sim, 5, .down)
        #expect(sim.fish == nil)
        #expect(sim.bubbles.isEmpty)
    }

    @Test func theSameSeedReplaysTheSameBowl() {
        var a = BowlSim(seed: 9, look: .waiting, pouring: false)
        var b = BowlSim(seed: 9, look: .waiting, pouring: false)
        run(&a, 5, .waiting)
        run(&b, 5, .waiting)
        #expect(a.fish?.x == b.fish?.x)
        #expect(a.fish?.y == b.fish?.y)
    }

    @Test func aClickReachesOnlyTheBowlUnderIt() {
        #expect(Bowl.reaches(Bowl.center))
        #expect(Bowl.reaches(CGPoint(x: Bowl.center.x, y: 0)))
        let neighbor = Metrics.socketSize + Metrics.spacing
        #expect(!Bowl.reaches(CGPoint(x: Bowl.center.x + neighbor, y: Bowl.center.y)))
        #expect(!Bowl.reaches(CGPoint(x: Bowl.center.x - neighbor, y: Bowl.center.y)))
    }
}

@MainActor
struct BowlSensesTests {
    private let at = CGPoint(x: 100, y: 100)
    private let corner = CGPoint(x: 50, y: 150)

    @Test func aQuickClickIsATap() {
        let senses = BowlSenses()
        senses.press(at: at, corner: corner, time: 1)
        senses.release(at: at, corner: corner, time: 1.1)
        #expect(senses.taps.map(\.point) == [at])
        #expect(senses.tapCount == 1)
    }

    @Test func draggingOrHoldingIsNotATap() {
        let senses = BowlSenses()
        senses.press(at: at, corner: corner, time: 1)
        senses.release(at: CGPoint(x: 140, y: 100), corner: corner, time: 1.1)
        senses.press(at: at, corner: corner, time: 2)
        senses.release(at: at, corner: CGPoint(x: 90, y: 150), time: 2.1)
        senses.press(at: at, corner: corner, time: 3)
        senses.release(at: at, corner: corner, time: 4)
        #expect(senses.taps.isEmpty)
    }

    @Test func oneClickIsCountedOnce() {
        let senses = BowlSenses()
        senses.press(at: at, corner: corner, time: 1)
        senses.release(at: at, corner: corner, time: 1.1)
        senses.release(at: at, corner: corner, time: 1.2)
        #expect(senses.tapCount == 1)
    }
}
