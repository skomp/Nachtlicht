import Testing
@testable import NachtlichtCore

private func near(_ a: Double, _ b: Double, _ tol: Double) -> Bool { abs(a - b) <= tol }

@Suite struct ColorScienceTests {
    @Test func cmfMatchesCIE1931() {
        #expect(near(ColorScience.cmf(600).x, 1.0622, 0.05))
        #expect(near(ColorScience.cmf(555).y, 1.0000, 0.05))
        #expect(near(ColorScience.cmf(450).z, 1.7471, 0.05))
        #expect(near(ColorScience.cmf(450).x, 0.3362, 0.05))
        #expect(near(ColorScience.cmf(450).y, 0.0380, 0.05))
    }

    @Test func planckChromaticityMatchesReference() {
        let a = ColorScience.chromaticity(kelvin: 2856)
        #expect(near(a.x, 0.4476, 0.003) && near(a.y, 0.4074, 0.003))
        let d = ColorScience.chromaticity(kelvin: 6500)
        #expect(near(d.x, 0.3135, 0.003) && near(d.y, 0.3237, 0.003))
    }

    @Test func neutralAt6500() {
        let g = ColorScience.kelvinGains(6500)
        #expect(near(g.r, 1, 1e-9) && near(g.g, 1, 1e-9) && near(g.b, 1, 1e-9))
    }

    @Test func redIsMaxBelow6500() {
        for k in stride(from: 500.0, through: 6500.0, by: 137) {
            let g = ColorScience.kelvinGains(k)
            #expect(g.r == 1)
            #expect(g.g <= 1 && g.b <= 1)
        }
    }

    @Test func monotonicWarming() {
        var prev = ColorScience.kelvinGains(6500)
        for k in stride(from: 6500.0, through: 500.0, by: -137) {
            let g = ColorScience.kelvinGains(k)
            #expect(g.g <= prev.g + 1e-12 && g.b <= prev.b + 1e-12)
            prev = g
        }
    }

    @Test func blueGoneByCandle() {
        #expect(ColorScience.kelvinGains(1900).b < 0.1)
    }

    @Test func matchesReferenceComputation() {
        let refs: [(Double, Double, Double)] = [
            (4500, 0.775, 0.507), (3400, 0.592, 0.240), (2700, 0.448, 0.100),
            (1200, 0.077, 0), (1000, 0.030, 0),
        ]
        for (k, g, b) in refs {
            let v = ColorScience.kelvinGains(k)
            #expect(near(v.r, 1, 0.005), "r at \(k)")
            #expect(near(v.g, g, 0.005), "g at \(k)")
            #expect(near(v.b, b, 0.005), "b at \(k)")
        }
    }

    @Test func extrapolationReachesRed() {
        let g = ColorScience.kelvinGains(500)
        #expect(g.r == 1 && g.g == 0 && g.b == 0)
        let mid = ColorScience.kelvinGains(740).g
        #expect(mid > 0 && mid < ColorScience.kelvinGains(1000).g)
    }

    @Test func clampsOutOfRange() {
        #expect(ColorScience.kelvinGains(200) == ColorScience.kelvinGains(500))
        #expect(ColorScience.kelvinGains(9000) == ColorScience.kelvinGains(6500))
    }
}
