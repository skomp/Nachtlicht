import Foundation
import Testing
@testable import NachtlichtCore

private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
private let limits = AmbientSettings(enabled: true, darkFactor: 0.55, brightFactor: 1.0, brightLux: 200)

@Suite struct AmbientFilterTests {
    @Test func mappingEndpointsAndMiddle() {
        #expect(abs(ambientFactor(lux: 2.7, limits: limits) - 0.55) < 1e-12)
        #expect(abs(ambientFactor(lux: 230, limits: limits) - 1.0) < 1e-12)
        let mid = ambientFactor(lux: 31.6, limits: limits)
        let t = (log(32.6) - log(6.0)) / (log(201.0) - log(6.0))
        #expect(mid > 0.55 && mid < 1.0)
        #expect(abs(mid - (0.55 + 0.45 * t)) < 1e-9)
    }

    @Test func sensitivityMovesFullBrightnessPoint() {
        var a = limits; a.brightLux = 70
        var b = limits; b.brightLux = 700
        #expect(ambientFactor(lux: 70, limits: a) == 1.0)
        #expect(ambientFactor(lux: 70, limits: b) < 1.0)
    }

    @Test func firstSamplePublishesAtOnce() {
        var f = AmbientFilter()
        let v = f.add(lux: 31.6, at: at(0), limits: limits)
        #expect(v != nil)
        #expect(abs(v! - ambientFactor(lux: 31.6, limits: limits)) < 1e-12)
    }

    @Test func smallChangesAreHeld() {
        var f = AmbientFilter()
        _ = f.add(lux: 31.6, at: at(0), limits: limits)
        for i in 1...40 {
            #expect(f.add(lux: 33.1, at: at(Double(i) * 1.5), limits: limits) == nil)
        }
    }

    @Test func stepAfterIntervalPublishes() {
        var f = AmbientFilter()
        var last = f.add(lux: 9, at: at(0), limits: limits)!
        var published: [(Double, Double)] = []
        for i in 1...40 {
            let s = Double(i) * 1.5
            if let v = f.add(lux: 150, at: at(s), limits: limits) {
                published.append((s, v))
                #expect(v - last >= AmbientFilter.minimumStep)
                last = v
            }
        }
        #expect(!published.isEmpty)
        #expect(published[0].0 >= AmbientFilter.minimumInterval)
    }

    @Test func badReadingsAreIgnoredOrClamped() {
        var f = AmbientFilter()
        _ = f.add(lux: 31.6, at: at(0), limits: limits)
        #expect(f.add(lux: nil, at: at(1.5), limits: limits) == nil)
        #expect(f.add(lux: .nan, at: at(3), limits: limits) == nil)
        #expect(f.add(lux: -3, at: at(4.5), limits: limits) == nil)
        #expect(ambientFactor(lux: 0, limits: limits) == limits.darkFactor)
        #expect(ambientFactor(lux: 100_000, limits: limits) <= limits.brightFactor)
        #expect(ambientFactor(lux: .infinity, limits: limits) <= limits.brightFactor)
        var g = AmbientFilter()
        let v = g.add(lux: 5_000_000, at: at(0), limits: limits)!
        #expect(v <= limits.brightFactor && v >= limits.darkFactor)
        var h = AmbientFilter()
        #expect(h.add(lux: .infinity, at: at(0), limits: limits) == nil)
        #expect(h.add(lux: -3, at: at(1.5), limits: limits) == nil)
    }

    @Test func gapResetsSmoothing() {
        var f = AmbientFilter()
        _ = f.add(lux: 3, at: at(0), limits: limits)
        let v = f.add(lux: 150, at: at(90), limits: limits)
        #expect(v != nil)
        #expect(abs(v! - ambientFactor(lux: 150, limits: limits)) < 1e-12)
    }

    @Test func limitChangeRepublishes() {
        var f = AmbientFilter()
        _ = f.add(lux: 150, at: at(0), limits: limits)
        var tight = limits; tight.brightFactor = 0.74
        let v = f.add(lux: 150, at: at(1.5), limits: tight)
        #expect(v != nil)
        #expect(v! <= 0.74 + 1e-12)

        var g = AmbientFilter()
        var a = limits; a.brightLux = 70
        let first = g.add(lux: 70, at: at(0), limits: a)
        #expect(first == 1.0)
        var b = limits; b.brightLux = 700
        let w = g.add(lux: 70, at: at(1.5), limits: b)
        #expect(w != nil)
        #expect(w! < 1.0)
    }

    @Test func publishedFactorFollowsTheMovingAverage() {
        var f = AmbientFilter()
        _ = f.add(lux: 9, at: at(0), limits: limits)
        var ema = log(10.0)
        var count = 0
        for i in 1...12 {
            let dt = 1.5
            ema += (1 - exp(-dt / AmbientFilter.timeConstant)) * (log(151.0) - ema)
            let expected = limits.darkFactor + (limits.brightFactor - limits.darkFactor)
                * min(max((ema - log(6.0)) / (log(201.0) - log(6.0)), 0), 1)
            if let v = f.add(lux: 150, at: at(Double(i) * dt), limits: limits) {
                count += 1
                #expect(abs(v - expected) < 1e-9)
                break
            }
        }
        #expect(count == 1)
    }

    @Test func nonIncreasingDateResetsSmoothing() {
        for second in [120.0, 115.0] {
            var f = AmbientFilter()
            _ = f.add(lux: 9, at: at(100), limits: limits)
            #expect(f.add(lux: 9, at: at(120), limits: limits) == nil)
            let v = f.add(lux: 150, at: at(second), limits: limits)
            #expect(v != nil)
            #expect(abs(v! - ambientFactor(lux: 150, limits: limits)) < 1e-12)
        }
    }
}
