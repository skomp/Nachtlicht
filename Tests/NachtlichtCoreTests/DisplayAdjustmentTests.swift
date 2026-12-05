import Testing
@testable import NachtlichtCore

private func near(_ a: Double, _ b: Double, _ tol: Double = 1e-9) -> Bool { abs(a - b) <= tol }

@Suite struct DisplayAdjustmentTests {
    @Test func neutralIsIdentity() {
        let g = gains(for: .neutral, floor: 0.03)
        #expect(near(g.r, 1) && near(g.g, 1) && near(g.b, 1))
    }

    @Test func deepRedRemovesGreenBlue() {
        let g = gains(for: DisplayAdjustment(kelvin: 3400, deepRed: 1, brightness: 1), floor: 0.03)
        #expect(near(g.g, 0) && near(g.b, 0) && near(g.r, 1))
    }

    @Test func deepRedBlends() {
        let g = gains(for: DisplayAdjustment(kelvin: 6500, deepRed: 0.74, brightness: 1), floor: 0.03)
        #expect(near(g.g, 0.26))
    }

    @Test func brightnessScalesLinearLight() {
        let g = gains(for: DisplayAdjustment(kelvin: 6500, deepRed: 0, brightness: 0.37), floor: 0.03)
        #expect(near(g.r, 0.37) && near(g.g, 0.37) && near(g.b, 0.37))
    }

    @Test func floorNeverViolated() {
        for k in stride(from: 500.0, through: 6500.0, by: 250.0) {
            for d in [0.0, 0.37, 1.0] {
                for b in stride(from: 0.0, through: 1.0, by: 0.07) {
                    for f in [0.01, 0.03, 0.11] {
                        let g = gains(for: DisplayAdjustment(kelvin: k, deepRed: d, brightness: b), floor: f)
                        #expect(luminance(g) >= f - 1e-9)
                        #expect(g.r <= 1 + 1e-9 && g.g <= 1 + 1e-9 && g.b <= 1 + 1e-9)
                    }
                }
            }
        }
    }

    @Test func extremeHitsFloorExactly() {
        let g = gains(for: DisplayAdjustment(kelvin: 500, deepRed: 1, brightness: 0), floor: 0.03)
        #expect(near(luminance(g), 0.03))
        #expect(g.g == 0 && g.b == 0)
    }

    @Test func floorClamp() {
        #expect(SafetyFloor.clamp(0.002) == 0.01)
        #expect(SafetyFloor.clamp(0.74) == 0.2)
    }

    @Test func inputsClamped() {
        func g(_ d: Double, _ b: Double) -> ChannelGains {
            gains(for: DisplayAdjustment(kelvin: 3400, deepRed: d, brightness: b), floor: 0.03)
        }
        #expect(g(-0.3, 1.6) == g(0, 1))
        #expect(g(1.4, 1.6) == g(1, 1))
        let low = gains(for: DisplayAdjustment(kelvin: 100, deepRed: 0.37, brightness: 0.74), floor: 0.03)
        let min = gains(for: DisplayAdjustment(kelvin: 500, deepRed: 0.37, brightness: 0.74), floor: 0.03)
        #expect(low == min)
    }

    @Test func nonFiniteInputsAreNeutral() {
        let bad = DisplayAdjustment(kelvin: .nan, deepRed: .infinity, brightness: .nan)
        #expect(gains(for: bad, floor: 0.03) == gains(for: .neutral, floor: 0.03))
        let inf = DisplayAdjustment(kelvin: .infinity, deepRed: .nan, brightness: -.infinity)
        #expect(gains(for: inf, floor: .nan) == gains(for: .neutral, floor: SafetyFloor.default))
    }
}
