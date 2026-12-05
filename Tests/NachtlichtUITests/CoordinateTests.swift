import NachtlichtCore
import Testing

@testable import NachtlichtUI

struct CoordinateTests {
    @Test func roundsToTwoDecimals() {
        #expect(roundedCoordinate(51.5074) == 51.51)
        #expect(roundedCoordinate(-0.1278) == -0.13)
        #expect(roundedCoordinate(12.344) == 12.34)
    }

    @Test func locationRoundsBothAxes() {
        let l = roundedLocation(latitude: 51.5074, longitude: -0.1278)
        #expect(l == GeoLocation(latitude: 51.51, longitude: -0.13))
    }
}
