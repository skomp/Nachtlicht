import Testing

@testable import NachtlichtUI

@Suite struct AccessibilityTextTests {
    @Test func kelvin() {
        #expect(spokenKelvin(3399.6) == "3400 kelvin")
        #expect(spokenKelvin(500) == "500 kelvin")
        #expect(spokenKelvin(.nan) == "0 kelvin")
    }

    @Test func percentFromFraction() {
        #expect(spokenPercent(0.374) == "37 percent")
        #expect(spokenPercent(1) == "100 percent")
        #expect(spokenPercent(0) == "0 percent")
        #expect(spokenPercent(.infinity) == "0 percent")
    }

    @Test func lux() {
        #expect(spokenLux(299.5) == "300 lux")
        #expect(spokenLux(50) == "50 lux")
    }

    @Test func minutes() {
        #expect(spokenMinutes(5) == "5 minutes")
        #expect(spokenMinutes(1) == "1 minute")
        #expect(spokenMinutes(-30) == "-30 minutes")
        #expect(spokenMinutes(0) == "0 minutes")
    }

    @Test func floorLimitedBrightness() {
        #expect(spokenBrightness(0.1, effective: 0.1) == "10 percent")
        #expect(spokenBrightness(0.1, effective: 0.25) == "10 percent, floor-limited 25 percent")
    }

    @Test func lightReadoutSpoken() {
        #expect(spokenLightReadout(lux: 9, factor: 0.62) == "Now: 9 lux, brightness 62 percent")
        #expect(spokenLightReadout(lux: nil, factor: 0.62) == "Now: no reading, brightness 62 percent")
        #expect(spokenLightReadout(lux: .nan, factor: 1) == "Now: no reading, brightness 100 percent")
    }
}
