import Foundation

public enum DisableDuration: Sendable {
    case minutes(Int)
    case untilTomorrow
    case indefinitely
}

public enum AppEvent: Sendable {
    case setKelvin(Double)
    case setBrightness(Double)
    case setDeepRed(Bool)
    case setSafetyFloor(Double)
    case disable(DisableDuration)
    case enable
    case emergencyReset
    case evaluate
}

/// Pure app state. No clocks inside: `now` is always passed in.
public struct AppState: Equatable, Sendable {
    public var config: NachtlichtConfig

    public init(config: NachtlichtConfig) {
        self.config = config
    }

    public mutating func reduce(_ e: AppEvent, now: Date, calendar: Calendar) {
        clearExpiredDisable(now: now)
        switch e {
        case .setKelvin(let k):
            guard k.isFinite else { return }
            config.manual.kelvin = min(max(k, 500), 6500)
        case .setBrightness(let b):
            guard b.isFinite else { return }
            config.manual.brightness = min(max(b, 0), 1)
        case .setDeepRed(let on):
            config.manual.deepRed = on ? 1 : 0
        case .setSafetyFloor(let f):
            guard f.isFinite else { return }
            config.safetyFloor = SafetyFloor.clamp(f)
        case .disable(let duration):
            switch duration {
            case .minutes(let n):
                config.disabledUntil = now.addingTimeInterval(Double(max(n, 0)) * 60)
                config.disabledIndefinitely = false
            case .untilTomorrow:
                let sixAM = DateComponents(hour: 6, minute: 0, second: 0)
                config.disabledUntil = calendar.nextDate(
                    after: now, matching: sixAM, matchingPolicy: .nextTime)
                    ?? now.addingTimeInterval(24 * 3600)
                config.disabledIndefinitely = false
            case .indefinitely:
                config.disabledUntil = nil
                config.disabledIndefinitely = true
            }
        case .enable:
            config.disabledUntil = nil
            config.disabledIndefinitely = false
        case .emergencyReset:
            config.disabledUntil = nil
            config.disabledIndefinitely = true
        case .evaluate:
            break
        }
    }

    public func isDisabled(at date: Date) -> Bool {
        if config.disabledIndefinitely { return true }
        if let until = config.disabledUntil { return date < until }
        return false
    }

    /// Identity when disabled; the safety floor is applied here, not baked into stored values.
    public func effectiveGains(at date: Date) -> ChannelGains {
        isDisabled(at: date)
            ? .identity
            : gains(for: config.manual, floor: config.safetyFloor)
    }

    /// When the state next changes by itself (a timed disable ending), if ever.
    public func nextEvaluationDate(after date: Date) -> Date? {
        guard !config.disabledIndefinitely, let until = config.disabledUntil, until > date else {
            return nil
        }
        return until
    }

    private mutating func clearExpiredDisable(now: Date) {
        if let until = config.disabledUntil, now >= until {
            config.disabledUntil = nil
        }
    }
}
