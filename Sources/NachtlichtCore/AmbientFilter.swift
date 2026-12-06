import Foundation

private let maximumLux = 100_000.0

/// Maps a lux reading to a brightness factor within the user's limits. Non-finite or negative
/// readings count as darkness; a reading above 100 000 lux is clamped.
public func ambientFactor(lux: Double, limits: AmbientSettings) -> Double {
    ambientFactor(logLux: log(clampedLux(lux) + 1), limits: limits)
}

private func clampedLux(_ lux: Double) -> Double {
    guard lux.isFinite else { return lux > 0 ? maximumLux : 0 }
    return min(max(lux, 0), maximumLux)
}

private func ambientFactor(logLux: Double, limits: AmbientSettings) -> Double {
    let low = log(AmbientSettings.darkLux + 1)
    let span = log(limits.brightLux + 1) - low
    let t = span > 0 ? min(max((logLux - low) / span, 0), 1) : (logLux > low ? 1 : 0)
    return limits.darkFactor + (limits.brightFactor - limits.darkFactor) * t
}

/// Smooths ambient-light readings into a factor that changes rarely and gently.
/// Pure: the caller passes the dates.
public struct AmbientFilter: Sendable {
    /// Time constant of the moving average over ln(lux + 1).
    public static let timeConstant: TimeInterval = 8
    /// Hysteresis on the published factor.
    public static let minimumStep = 0.04
    /// Shortest time between published changes.
    public static let minimumInterval: TimeInterval = 10
    private static let maximumGap: TimeInterval = 60

    private var smoothed: Double?
    private var lastSample: Date?
    private var lastPublished: Double?
    private var lastPublishDate: Date?
    private var lastLimits: AmbientSettings?

    public init() {}

    /// Feeds one reading; returns a new factor to publish, or nil to keep the last one.
    public mutating func add(lux: Double?, at date: Date, limits: AmbientSettings) -> Double? {
        let limitsChanged = lastLimits != nil && lastLimits != limits
        lastLimits = limits

        if let lux, lux.isFinite, lux >= 0 {
            let x = log(min(lux, maximumLux) + 1)
            if let s = smoothed, let last = lastSample {
                let dt = date.timeIntervalSince(last)
                if dt <= 0 || dt > Self.maximumGap {
                    smoothed = x
                } else {
                    smoothed = s + (1 - exp(-dt / Self.timeConstant)) * (x - s)
                }
            } else {
                smoothed = x
            }
            lastSample = date
        }
        guard let smoothed else { return nil }
        let factor = ambientFactor(logLux: smoothed, limits: limits)

        guard let published = lastPublished, let publishDate = lastPublishDate else {
            return publish(factor, at: date)
        }
        // Changed limits: the published factor may be outside them or stale, so republish at once.
        if limitsChanged, abs(factor - published) > 1e-9 {
            return publish(factor, at: date)
        }
        guard abs(factor - published) >= Self.minimumStep,
              date.timeIntervalSince(publishDate) >= Self.minimumInterval
        else { return nil }
        return publish(factor, at: date)
    }

    private mutating func publish(_ factor: Double, at date: Date) -> Double {
        lastPublished = factor
        lastPublishDate = date
        return factor
    }
}
