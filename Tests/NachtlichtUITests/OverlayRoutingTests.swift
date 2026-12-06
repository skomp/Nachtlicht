import NachtlichtCore
import Testing

@testable import NachtlichtPlatform

private func info(_ key: DisplayKey, capable: Bool) -> DisplayInfo {
    DisplayInfo(key: key, id: 1, name: key, isBuiltIn: false, gammaCapable: capable)
}

struct OverlayPureTests {
    @Test func routeAutomaticCapableIsGamma() {
        #expect(route(for: info("A", capable: true), choice: .automatic) == .gamma)
    }
    @Test func routeAutomaticIncapableIsOverlay() {
        #expect(route(for: info("A", capable: false), choice: .automatic) == .overlay)
    }
    @Test func routeForcedOverlayIsOverlay() {
        #expect(route(for: info("A", capable: true), choice: .overlay) == .overlay)
    }
    @Test func routeForcedGammaOnIncapableFallsBackToOverlay() {
        #expect(route(for: info("A", capable: false), choice: .gamma) == .overlay)
        #expect(route(for: info("A", capable: true), choice: .gamma) == .gamma)
    }

    /// White and black as seen through the overlay, per channel.
    private func composites(_ c: OverlayColors) -> (white: [Double], black: [Double]) {
        let ch: [KeyPath<OverlayColors, Double>] = [\.r, \.g, \.b]
        return (ch.map { c.composite(1, channel: $0) }, ch.map { c.composite(0, channel: $0) })
    }

    @Test func identityGivesNoOverlay() {
        #expect(overlayColors(for: .identity).alpha == 0)
    }

    @Test func neutralSixtyPercentIsGreyDimWithNoBlackLift() {
        let g = gains(for: DisplayAdjustment(kelvin: 6500, deepRed: 0, brightness: 0.6), floor: 0.03)
        let c = overlayColors(for: g)
        let (white, black) = composites(c)
        for w in white { #expect(abs(w - 0.6) < 0.05) }
        #expect(abs(white[0] - white[2]) < 0.03)
        for b in black { #expect(b <= 0.15) }
        #expect(c.alpha <= 0.85)
    }

    /// Ruling M3-5 asked for blue/red <= 0.35 and red >= 0.45 at 1900 K / 0.6. Those cannot hold together
    /// under alpha <= 0.85 and black lift <= 0.15: white is in [1 - a, 1 - a + 0.15] per channel, so
    /// red <= 0.30 and blue >= 0.15 (blue/red >= 0.5). The mapping reaches that corner: red 0.30, blue 0.15.
    @Test func candleAtSixtyPercentReachesTheLimitCorner() {
        let g = gains(for: DisplayAdjustment(kelvin: 1900, deepRed: 0, brightness: 0.6), floor: 0.03)
        let c = overlayColors(for: g)
        let (white, black) = composites(c)
        #expect(c.alpha <= 0.85 + 1e-12)
        for b in black { #expect(b <= 0.15 + 1e-12) }
        #expect(white[0] >= white[1] && white[1] >= white[2])
        #expect(abs(white[0] - 0.30) < 0.011)
        #expect(white[2] / white[0] <= 0.5 + 0.03)
    }

    @Test func compositeMatchesGainsWhenLimitsAllow() {
        let g = ChannelGains(r: 0.8, g: 0.7, b: 0.65)
        let (white, black) = composites(overlayColors(for: g))
        #expect(abs(white[0] - 0.8) < 0.011 && abs(white[1] - 0.7) < 0.011 && abs(white[2] - 0.65) < 0.011)
        for b in black { #expect(b <= 0.15 + 1e-12) }
    }

    @Test func totalAlphaIsClampedForVeryDarkGains() {
        let c = overlayColors(for: ChannelGains(r: 0.031, g: 0.002, b: 0.001))
        #expect(c.alpha <= 0.85 + 1e-12)
    }

    @Test func nonFiniteGainsGiveNoOverlay() {
        #expect(overlayColors(for: ChannelGains(r: .nan, g: 0.5, b: 0.5)).alpha == 0)
    }
}

@MainActor
final class FakeOverlay: OverlayRendering {
    var shown: [(DisplayKey, ChannelGains)] = []
    var hidden: [DisplayKey] = []
    var hideAllCalls = 0
    var mapping: [DisplayKey: UInt32] = [:]
    func setDisplays(_ ids: [DisplayKey: UInt32]) { mapping = ids }
    func show(_ gains: ChannelGains, on key: DisplayKey) { shown.append((key, gains)) }
    func hide(_ key: DisplayKey) { hidden.append(key) }
    func hideAll() { hideAllCalls += 1 }
    func invalidate() {}
}

@MainActor
struct RoutedOutputTests {
    private func make(capableB: Bool = true) -> (RoutedOutput, FakeOutput, FakeOverlay) {
        let gamma = FakeOutput()
        gamma.displays = [info("A", capable: true), info("B", capable: capableB)]
        let overlay = FakeOverlay()
        return (RoutedOutput(gamma: gamma, overlay: overlay), gamma, overlay)
    }

    @Test func allGammaTouchesNoOverlay() {
        let (out, gamma, overlay) = make()
        let g = ChannelGains(r: 0.9, g: 0.6, b: 0.3)
        out.apply(["A": g, "B": g])
        #expect(gamma.plans == [["A": g, "B": g]])
        #expect(overlay.shown.isEmpty && overlay.hidden.isEmpty)
    }

    @Test func overlayDisplayGetsIdentityGammaAndOverlayGains() {
        let (out, gamma, overlay) = make()
        out.rendererChoices = ["B": .overlay]
        let g = ChannelGains(r: 0.9, g: 0.6, b: 0.3)
        out.apply(["A": g, "B": g])
        #expect(gamma.plans.last == ["A": g, "B": .identity])
        #expect(overlay.shown.count == 1 && overlay.shown[0].0 == "B" && overlay.shown[0].1 == g)
    }

    @Test func incapableDisplayAutomaticallyUsesOverlay() {
        let (out, _, overlay) = make(capableB: false)
        out.apply(["B": ChannelGains(r: 0.8, g: 0.5, b: 0.2)])
        #expect(overlay.shown.map(\.0) == ["B"])
    }

    @Test func switchingOverlayToGammaHidesWindow() {
        let (out, gamma, overlay) = make()
        out.rendererChoices = ["B": .overlay]
        let g = ChannelGains(r: 0.9, g: 0.6, b: 0.3)
        out.apply(["B": g])
        out.rendererChoices = [:]
        out.apply(["B": g])
        #expect(overlay.hidden == ["B"])
        #expect(gamma.plans.last?["B"] == g)
    }

    @Test func restoreAllHidesOverlaysAndRestoresGamma() {
        let (out, gamma, overlay) = make()
        out.restoreAll()
        #expect(gamma.restoreCalls == 1)
        #expect(overlay.hideAllCalls == 1)
    }

    @Test func reloadPassesNewDisplayIDsToOverlay() {
        let gamma = FakeOutput()
        gamma.displays = [DisplayInfo(key: "A", id: 11, name: "A", isBuiltIn: false, gammaCapable: true)]
        let overlay = FakeOverlay()
        let out = RoutedOutput(gamma: gamma, overlay: overlay)
        #expect(overlay.mapping == ["A": 11])
        gamma.displays = [
            DisplayInfo(key: "A", id: 21, name: "A", isBuiltIn: false, gammaCapable: true),
            DisplayInfo(key: "B", id: 22, name: "B", isBuiltIn: false, gammaCapable: false),
        ]
        out.reloadDisplays()
        #expect(gamma.reloadCalls == 1)
        #expect(overlay.mapping == ["A": 21, "B": 22])
    }

    @Test func vanishedOverlayDisplayIsHidden() {
        let (out, gamma, overlay) = make()
        out.rendererChoices = ["B": .overlay]
        out.apply(["B": ChannelGains(r: 0.9, g: 0.6, b: 0.3)])
        gamma.displays = [info("A", capable: true)]
        out.apply([:])
        #expect(overlay.hidden == ["B"])
    }

    @Test func overlayDisplayMissingFromPlanGetsIdentity() {
        let (out, _, overlay) = make()
        out.rendererChoices = ["B": .overlay]
        out.apply(["A": ChannelGains(r: 0.9, g: 0.6, b: 0.3)])
        #expect(overlay.shown.count == 1 && overlay.shown[0].0 == "B" && overlay.shown[0].1 == .identity)
    }

    @Test func applyAfterRestoreAllShowsOverlayAgain() {
        let (out, _, overlay) = make()
        out.rendererChoices = ["B": .overlay]
        let g = ChannelGains(r: 0.9, g: 0.6, b: 0.3)
        out.apply(["B": g])
        out.restoreAll()
        out.apply(["B": g])
        #expect(overlay.shown.count == 2)
    }
}
