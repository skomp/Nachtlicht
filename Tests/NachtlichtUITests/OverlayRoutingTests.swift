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

    @Test func identityGivesNoOverlay() {
        let c = overlayColors(for: .identity)
        #expect(c.dimAlpha == 0)
        #expect(c.tint.alpha == 0)
    }

    @Test func candleAtSixtyPercentIsCappedAndRedDominant() {
        let g = gains(for: DisplayAdjustment(kelvin: 1900, deepRed: 0, brightness: 0.6), floor: 0.03)
        let c = overlayColors(for: g)
        #expect(c.dimAlpha + c.tint.alpha <= 0.85)
        #expect(c.dimAlpha > 0)
        #expect(c.tint.alpha > 0)
        #expect(c.tint.r == 1)
        #expect(c.tint.r > c.tint.g && c.tint.r > c.tint.b)
    }

    @Test func dimUsesPerceivedLuminance() {
        let g = ChannelGains(r: 0.7, g: 0.7, b: 0.7)
        let c = overlayColors(for: g)
        #expect(abs(c.dimAlpha - 0.3) < 1e-9)
        #expect(c.tint.alpha == 0)
    }

    @Test func totalAlphaIsClampedForVeryDarkGains() {
        let c = overlayColors(for: ChannelGains(r: 0.031, g: 0.002, b: 0.001))
        #expect(c.dimAlpha + c.tint.alpha <= 0.85 + 1e-12)
        #expect(c.dimAlpha == 0.85)
    }

    @Test func nonFiniteGainsGiveNoOverlay() {
        let c = overlayColors(for: ChannelGains(r: .nan, g: 0.5, b: 0.5))
        #expect(c.dimAlpha == 0 && c.tint.alpha == 0)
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

    @Test func reloadPassesDisplayIDsToOverlay() {
        let (out, gamma, overlay) = make()
        out.reloadDisplays()
        #expect(gamma.reloadCalls == 1)
        #expect(overlay.mapping == ["A": 1, "B": 1])
    }
}
