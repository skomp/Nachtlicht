import Foundation

/// User-facing display adjustment: colour temperature, deep-red blend and perceived brightness.
public struct DisplayAdjustment: Sendable, Equatable, Codable {
    public var kelvin: Double
    public var deepRed: Double
    public var brightness: Double

    public init(kelvin: Double, deepRed: Double, brightness: Double) {
        self.kelvin = kelvin
        self.deepRed = deepRed
        self.brightness = brightness
    }

    public static let neutral = DisplayAdjustment(kelvin: 6500, deepRed: 0, brightness: 1)
}

/// Linear-light per-channel gains.
public struct ChannelGains: Sendable, Equatable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public static let identity = ChannelGains(r: 1, g: 1, b: 1)
}

/// Rec. 709 relative luminance of linear gains.
public func luminance(_ g: ChannelGains) -> Double {
    0.2126 * g.r + 0.7152 * g.g + 0.0722 * g.b
}

/// Minimum effective luminance the display may be driven to.
public enum SafetyFloor {
    public static let `default` = 0.03
    public static let hardMinimum = 0.01
    /// Below the luminance of pure red (0.2126), so the floor is always reachable with gains <= 1.
    public static let maximum = 0.2

    public static func clamp(_ v: Double) -> Double {
        guard v.isFinite else { return `default` }
        return min(max(v, hardMinimum), maximum)
    }
}

/// Linear channel gains for an adjustment, never darker than `floor` (itself clamped by `SafetyFloor`).
public func gains(for a: DisplayAdjustment, floor: Double) -> ChannelGains {
    let kelvin = a.kelvin.isFinite ? a.kelvin : 6500
    let deepRed = a.deepRed.isFinite ? min(max(a.deepRed, 0), 1) : 0
    let brightness = a.brightness.isFinite ? min(max(a.brightness, 0), 1) : 1
    let floor = SafetyFloor.clamp(floor)

    let k = ColorScience.kelvinGains(kelvin)
    let colour = ChannelGains(
        r: k.r * (1 - deepRed) + deepRed,
        g: k.g * (1 - deepRed),
        b: k.b * (1 - deepRed))
    // Colour luminance >= 0.2126 > SafetyFloor.maximum, so no division by zero and no channel exceeds 1.
    let effective = max(brightness, floor / luminance(colour))
    return ChannelGains(r: colour.r * effective, g: colour.g * effective, b: colour.b * effective)
}
