import Foundation

/// Local sunrise and sunset using NOAA's general solar position algorithm.
public enum Solar {
    /// Solar zenith at sunrise/sunset: 90 degrees plus refraction and the sun's radius.
    private static let zenith = 90.833

    /// Sunrise and sunset on the local calendar day containing `day`.
    /// Returns nil during polar day or polar night.
    public static func times(on day: Date, at location: GeoLocation, calendar: Calendar) -> (sunrise: Date, sunset: Date)? {
        let ymd = calendar.dateComponents([.year, .month, .day], from: calendar.startOfDay(for: day))
        guard let year = ymd.year, let month = ymd.month, let dayOfMonth = ymd.day else { return nil }

        // Julian day number at 00:00 UTC of the local calendar date.
        let jd0 = julianDayAtUTCMidnight(year: year, month: month, day: dayOfMonth)
        let lat = location.latitude
        let lon = location.longitude

        // Solar position at the local solar noon of that date.
        let jdNoon = jd0 + 0.5 - lon / 360
        let t = (jdNoon - 2451545.0) / 36525.0

        let l0 = (280.46646 + t * (36000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
        let e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let mRad = rad(m)
        let c = sin(mRad) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(2 * mRad) * (0.019993 - 0.000101 * t)
            + sin(3 * mRad) * 0.000289
        let trueLong = l0 + c
        let omega = 125.04 - 1934.136 * t
        let lambda = trueLong - 0.00569 - 0.00478 * sin(rad(omega))
        let meanObliq = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
        let obliq = meanObliq + 0.00256 * cos(rad(omega))
        let decl = asin(sin(rad(obliq)) * sin(rad(lambda)))

        let y = pow(tan(rad(obliq) / 2), 2)
        let l0Rad = rad(l0)
        let eqTime = 4 * deg(
            y * sin(2 * l0Rad) - 2 * e * sin(mRad)
                + 4 * e * y * sin(mRad) * cos(2 * l0Rad)
                - 0.5 * y * y * sin(4 * l0Rad)
                - 1.25 * e * e * sin(2 * mRad))

        let cosHA = cos(rad(zenith)) / (cos(rad(lat)) * cos(decl)) - tan(rad(lat)) * tan(decl)
        guard cosHA.isFinite, cosHA >= -1, cosHA <= 1 else { return nil }
        let ha = deg(acos(cosHA))

        // Minutes after 00:00 UTC of the date.
        let sunriseMin = 720 - 4 * (lon + ha) - eqTime
        let sunsetMin = 720 - 4 * (lon - ha) - eqTime

        let utcMidnight = Date(timeIntervalSince1970: (jd0 - 2440587.5) * 86400)
        return (utcMidnight.addingTimeInterval(sunriseMin * 60), utcMidnight.addingTimeInterval(sunsetMin * 60))
    }

    private static func julianDayAtUTCMidnight(year: Int, month: Int, day: Int) -> Double {
        var y = year
        var m = month
        if m <= 2 {
            y -= 1
            m += 12
        }
        let a = floor(Double(y) / 100)
        let b = 2 - a + floor(a / 4)
        return floor(365.25 * Double(y + 4716)) + floor(30.6001 * Double(m + 1)) + Double(day) + b - 1524.5
    }

    private static func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }
    private static func deg(_ radians: Double) -> Double { radians * 180 / .pi }
}
