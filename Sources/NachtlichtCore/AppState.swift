import Foundation

public enum DisableDuration: Sendable {
    case minutes(Int)
    case untilTomorrow
    case indefinitely
}

public enum AppEvent: Sendable {
    case setKelvin(Double)
    case setBrightness(Double)
    case setDeepRed(Double)
    case setSafetyFloor(Double)
    case disable(DisableDuration)
    case enable
    case emergencyReset
    case evaluate
    case setAutomatic(Bool)
    case resumeSchedule
    case setProfile(ProfileKind, ProfileSettings)
    case setBedtime(TimeOfDay)
    case setWake(TimeOfDay)
    case setLocation(GeoLocation?)
    case setOverrideExpiry(OverrideExpiry)
}

public enum AppStatus: Equatable, Sendable {
    case disabled(until: Date?)
    case manual
    case override(until: Date?)
    case automatic(ScheduleTarget)
}

/// Pure app state. No clocks inside: `now` is always passed in.
public struct AppState: Equatable, Sendable {
    public var config: NachtlichtConfig

    public init(config: NachtlichtConfig) {
        self.config = config
    }

    public mutating func reduce(_ e: AppEvent, now: Date, calendar: Calendar) {
        clearExpiredDisable(now: now)
        if let until = config.override?.expiresAt, now >= until { config.override = nil }
        switch e {
        case .setKelvin(let k):
            guard k.isFinite else { return }
            editAdjustment(now: now, calendar: calendar) { $0.kelvin = min(max(k, 500), 6500) }
        case .setBrightness(let b):
            guard b.isFinite else { return }
            editAdjustment(now: now, calendar: calendar) { $0.brightness = min(max(b, 0), 1) }
        case .setDeepRed(let d):
            guard d.isFinite else { return }
            editAdjustment(now: now, calendar: calendar) { $0.deepRed = min(max(d, 0), 1) }
        case .setAutomatic(let on):
            config.automatic = on
            config.override = nil
        case .resumeSchedule:
            config.override = nil
        case .setProfile(let kind, let p):
            // Re-init so the clamps apply; direct assignment would keep the caller's values.
            config.schedule[kind] = ProfileSettings(
                adjustment: p.adjustment, start: p.start, transitionMinutes: p.transitionMinutes)
        case .setBedtime(let t):
            config.schedule.bedtime = TimeOfDay(hour: t.hour, minute: t.minute)
        case .setWake(let t):
            config.schedule.wake = TimeOfDay(hour: t.hour, minute: t.minute)
        case .setLocation(let l):
            config.schedule.location = l.map { GeoLocation(latitude: $0.latitude, longitude: $0.longitude) }
        case .setOverrideExpiry(let x):
            config.overrideExpiry = x.sanitized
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

    /// The override in force at `date`, if any (an expired one is ignored even before `reduce` clears it).
    private func activeOverride(at date: Date) -> ManualOverride? {
        guard let o = config.override else { return nil }
        if let until = o.expiresAt, date >= until { return nil }
        return o
    }

    /// nil when disabled. Disable beats override; override beats the schedule.
    public func effectiveAdjustment(at date: Date, calendar: Calendar) -> DisplayAdjustment? {
        if isDisabled(at: date) { return nil }
        guard config.automatic else { return config.manual }
        if let o = activeOverride(at: date) { return o.adjustment }
        return Schedule.target(at: date, schedule: config.schedule, calendar: calendar).adjustment
    }

    /// Identity when disabled; the safety floor is applied here, not baked into stored values.
    public func effectiveGains(at date: Date, calendar: Calendar) -> ChannelGains {
        effectiveAdjustment(at: date, calendar: calendar).map { gains(for: $0, floor: config.safetyFloor) }
            ?? .identity
    }

    public func status(at date: Date, calendar: Calendar) -> AppStatus {
        if isDisabled(at: date) {
            return .disabled(until: config.disabledIndefinitely ? nil : config.disabledUntil)
        }
        guard config.automatic else { return .manual }
        if let o = activeOverride(at: date) { return .override(until: o.expiresAt) }
        return .automatic(Schedule.target(at: date, schedule: config.schedule, calendar: calendar))
    }

    /// When the state next changes by itself, if ever.
    public func nextEvaluationDate(after date: Date, calendar: Calendar) -> Date? {
        if config.disabledIndefinitely { return nil }
        var candidates: [Date] = []
        let disabled = isDisabled(at: date)
        if let until = config.disabledUntil, until > date { candidates.append(until) }
        let override = config.automatic ? activeOverride(at: date) : nil
        if let until = override?.expiresAt, until > date { candidates.append(until) }
        if config.automatic, override == nil, !disabled {
            candidates.append(Schedule.target(at: date, schedule: config.schedule, calendar: calendar).nextUpdate)
        }
        return candidates.min()
    }

    /// Manual mode edits `config.manual`; automatic mode edits the override, creating it from the
    /// current schedule adjustment (including mid-fade) with an expiry from the policy.
    /// `.nextProfileChange` expires at the end of the next profile's fade (ADR 0002 rule 8).
    private mutating func editAdjustment(now: Date, calendar: Calendar, _ edit: (inout DisplayAdjustment) -> Void) {
        guard config.automatic else {
            edit(&config.manual)
            return
        }
        if var o = config.override {
            edit(&o.adjustment)
            config.override = o
            return
        }
        let target = Schedule.target(at: now, schedule: config.schedule, calendar: calendar)
        let expiresAt: Date?
        switch config.overrideExpiry {
        case .nextProfileChange: expiresAt = target.nextTransitionEnd
        case .afterMinutes(let n): expiresAt = now.addingTimeInterval(Double(max(n, 1)) * 60)
        case .never: expiresAt = nil
        }
        var o = ManualOverride(adjustment: target.adjustment, expiresAt: expiresAt)
        edit(&o.adjustment)
        config.override = o
    }

    private mutating func clearExpiredDisable(now: Date) {
        if let until = config.disabledUntil, now >= until {
            config.disabledUntil = nil
        }
    }
}
