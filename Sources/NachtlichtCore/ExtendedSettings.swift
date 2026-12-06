import Foundation

private func clampFinite(_ v: Double, _ range: ClosedRange<Double>, default d: Double) -> Double {
    guard v.isFinite else { return d }
    return min(max(v, range.lowerBound), range.upperBound)
}

/// Ambient light adaptation: the screen dims in a dark room. The factor scales perceived brightness.
public struct AmbientSettings: Codable, Equatable, Sendable {
    public static let darkLux = 5.0
    public static let defaultDarkFactor = 0.55
    public static let defaultBrightFactor = 1.0
    public static let defaultBrightLux = 200.0

    public var enabled: Bool
    /// Factor at or below `darkLux`. Clamped to 0.2...1.
    public var darkFactor: Double
    /// Factor at or above `brightLux`. Clamped to `darkFactor`...1.
    public var brightFactor: Double
    /// Sensitivity: the lux at which `brightFactor` is reached. Clamped to 50...1000.
    public var brightLux: Double

    public init(
        enabled: Bool = false, darkFactor: Double = AmbientSettings.defaultDarkFactor,
        brightFactor: Double = AmbientSettings.defaultBrightFactor,
        brightLux: Double = AmbientSettings.defaultBrightLux
    ) {
        self.enabled = enabled
        self.darkFactor = darkFactor
        self.brightFactor = brightFactor
        self.brightLux = brightLux
    }

    /// Every value in range; a non-finite value becomes its default.
    public func normalized() -> AmbientSettings {
        var s = self
        s.darkFactor = clampFinite(darkFactor, 0.2...1, default: Self.defaultDarkFactor)
        s.brightFactor = clampFinite(brightFactor, s.darkFactor...1, default: max(Self.defaultBrightFactor, s.darkFactor))
        s.brightLux = clampFinite(brightLux, 50...1000, default: Self.defaultBrightLux)
        return s
    }

    private enum CodingKeys: String, CodingKey { case enabled, darkFactor, brightFactor, brightLux }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        darkFactor = try c.decodeIfPresent(Double.self, forKey: .darkFactor) ?? Self.defaultDarkFactor
        brightFactor = try c.decodeIfPresent(Double.self, forKey: .brightFactor) ?? Self.defaultBrightFactor
        brightLux = try c.decodeIfPresent(Double.self, forKey: .brightLux) ?? Self.defaultBrightLux
    }
}

/// Flicker-reduction mode: the built-in backlight is pinned to a fixed level.
public struct FlickerSettings: Codable, Equatable, Sendable {
    public static let defaultBacklightLevel = 0.8
    /// The range of the pinned level. A settled level outside it is never adopted from the panel.
    public static let levelRange: ClosedRange<Double> = 0.1...1

    public var enabled: Bool
    /// The pinned level. Clamped to 0.1...1.
    public var backlightLevel: Double
    /// The user's level before the pin; non-nil only while pinned. Persisted so a crash can be undone.
    public var restoreLevel: Double?

    public init(
        enabled: Bool = false, backlightLevel: Double = FlickerSettings.defaultBacklightLevel,
        restoreLevel: Double? = nil
    ) {
        self.enabled = enabled
        self.backlightLevel = backlightLevel
        self.restoreLevel = restoreLevel
    }

    public func normalized() -> FlickerSettings {
        var s = self
        s.backlightLevel = clampFinite(backlightLevel, Self.levelRange, default: Self.defaultBacklightLevel)
        if let r = restoreLevel { s.restoreLevel = r.isFinite ? min(max(r, 0), 1) : nil }
        return s
    }

    private enum CodingKeys: String, CodingKey { case enabled, backlightLevel, restoreLevel }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        backlightLevel = try c.decodeIfPresent(Double.self, forKey: .backlightLevel) ?? Self.defaultBacklightLevel
        restoreLevel = try c.decodeIfPresent(Double.self, forKey: .restoreLevel)
    }
}

/// Runtime only: the gamma table makes up for the pinned backlight so the perceived brightness stays put.
public struct BacklightCompensation: Equatable, Sendable {
    /// The built-in display.
    public var display: DisplayKey
    /// Clamped to 0...1.
    public var factor: Double

    public init(display: DisplayKey, factor: Double) {
        self.display = display
        self.factor = factor
    }
}

/// Reads the ambient light sensor. Nil when there is no reading.
@MainActor public protocol AmbientLightSource: AnyObject {
    func readLux() -> Double?
}

/// The built-in display's backlight.
@MainActor public protocol BacklightControl: AnyObject {
    /// 0...1, nil when unreadable.
    func level() -> Double?
    @discardableResult func setLevel(_ value: Double) -> Bool
    /// Calls `handler` when the level changes, with the level the notification carries (for a key press,
    /// the key's target), or nil when it carries none. Returns false if the platform offers no change
    /// notification; the caller then polls.
    func startObservingChanges(_ handler: @escaping @MainActor (Double?) -> Void) -> Bool
    func stopObservingChanges()
}
