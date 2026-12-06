import Foundation
import Testing

@testable import NachtlichtUI

struct LightSettingsTests {
    @Test func readoutFormats() {
        #expect(lightReadout(lux: 9.0, factor: 0.617) == "Now: 9 lux → 62 %")
        #expect(lightReadout(lux: nil, factor: 0.617) == "Now: — → 62 %")
        #expect(lightReadout(lux: 8.6, factor: 0.554) == "Now: 9 lux → 55 %")
    }

    @Test func readoutClampsHugeLux() {
        #expect(lightReadout(lux: 1e30, factor: 0.617) == "Now: 100000 lux → 62 %")
        #expect(lightReadout(lux: -4.3, factor: 0.617) == "Now: 0 lux → 62 %")
        #expect(lightReadout(lux: .nan, factor: 0.617) == "Now: — → 62 %")
    }

    @Test func tabHiddenWithoutProviders() {
        #expect(!lightTabVisible(hasAmbient: false, hasBacklight: false))
        #expect(lightTabVisible(hasAmbient: true, hasBacklight: false))
        #expect(lightTabVisible(hasAmbient: false, hasBacklight: true))
        #expect(lightTabVisible(hasAmbient: true, hasBacklight: true))
    }

    @Test func sensitivityScaleRoundTrips() {
        for lux in [70.0, 430.0] {
            let back = brightLux(sliderValue: sensitivitySliderValue(brightLux: lux))
            #expect(abs(back - lux) < 1e-9)
        }
        #expect(abs(brightLux(sliderValue: 0) - 50) < 1e-9)
        #expect(abs(brightLux(sliderValue: 1) - 1000) < 1e-9)
        #expect(abs(sensitivitySliderValue(brightLux: 50)) < 1e-9)
        #expect(abs(sensitivitySliderValue(brightLux: 1000) - 1) < 1e-9)
    }
}
