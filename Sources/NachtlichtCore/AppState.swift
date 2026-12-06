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
    case frontmostAppChanged(String?)
    /// The popover's target display when sync is off. Runtime only.
    case selectDisplay(DisplayKey?)
    case setSyncDisplays(Bool)
    case setDisplayExcluded(DisplayKey, Bool)
    case setDisplayRenderer(DisplayKey, RendererChoice)
    /// Creates the entry or updates its name; changes nothing else.
    case rememberDisplay(DisplayKey, name: String)
    /// Drops everything remembered about a display. The UI offers it only for offline displays.
    case forgetDisplay(DisplayKey)
    /// Ignored if an exception with the same bundle ID exists.
    case addException(AppException)
    case removeException(bundleID: String)
    /// nil removes the binding. The emergency reset cannot be unbound.
    case setShortcut(ShortcutAction, KeyCombo?)
    case stepWarmer
    case stepCooler
    case stepBrighter
    case stepDimmer
    case toggleDeepRed
}

public enum AppStatus: Equatable, Sendable {
    case disabled(until: Date?)
    case exception(appName: String)
    case manual
    case override(until: Date?)
    case automatic(ScheduleTarget)
}

/// Pure app state. No clocks inside: `now` is always passed in.
/// Only `config` is saved; `frontmostBundleID` and `selectedDisplay` are runtime state.
public struct AppState: Equatable, Sendable {
    public var config: NachtlichtConfig
    public var frontmostBundleID: String?
    /// The display the popover edits when sync is off.
    public var selectedDisplay: DisplayKey?

    public init(config: NachtlichtConfig, frontmostBundleID: String? = nil, selectedDisplay: DisplayKey? = nil) {
        self.config = config
        self.frontmostBundleID = frontmostBundleID
        self.selectedDisplay = selectedDisplay
    }

    public mutating func reduce(_ e: AppEvent, now: Date, calendar: Calendar) {
        clearExpiredDisable(now: now)
        if config.override?.isActive(at: now) == false { config.override = nil }
        for (key, settings) in config.displays where settings.override?.isActive(at: now) == false {
            config.displays[key]?.override = nil
        }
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
            clearAllOverrides()
        case .resumeSchedule:
            clearAllOverrides()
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
        case .frontmostAppChanged(let id):
            frontmostBundleID = id
        case .selectDisplay(let key):
            selectedDisplay = key
        case .setSyncDisplays(let on):
            // Both ways: on, per-display overrides no longer apply; off, a stale one must not come back.
            config.syncDisplays = on
            clearDisplayOverrides()
        case .setDisplayExcluded(let key, let excluded):
            editDisplay(key) { $0.excluded = excluded }
        case .setDisplayRenderer(let key, let renderer):
            editDisplay(key) { $0.renderer = renderer }
        case .rememberDisplay(let key, let name):
            editDisplay(key) { $0.name = name }
        case .forgetDisplay(let key):
            config.displays[key] = nil
            if selectedDisplay == key { selectedDisplay = nil }
        case .addException(let x):
            guard !config.exceptions.contains(where: { $0.bundleID == x.bundleID }) else { return }
            config.exceptions.append(x)
        case .removeException(let id):
            config.exceptions.removeAll { $0.bundleID == id }
        case .setShortcut(let action, let combo):
            if combo == nil, action == .emergencyReset { return }
            config.shortcuts[action] = combo
        case .stepWarmer:
            editAdjustment(now: now, calendar: calendar) { $0.kelvin = Self.stepKelvin($0.kelvin, mired: Shortcuts.warmerStepMired) }
        case .stepCooler:
            editAdjustment(now: now, calendar: calendar) { $0.kelvin = Self.stepKelvin($0.kelvin, mired: -Shortcuts.warmerStepMired) }
        case .stepBrighter:
            editAdjustment(now: now, calendar: calendar) { $0.brightness = Self.stepUnit($0.brightness, by: Shortcuts.brightnessStep) }
        case .stepDimmer:
            editAdjustment(now: now, calendar: calendar) { $0.brightness = Self.stepUnit($0.brightness, by: -Shortcuts.brightnessStep) }
        case .toggleDeepRed:
            // NaN counts as 0 (NaN > 0 is false), so the toggle turns it on.
            editAdjustment(now: now, calendar: calendar) { $0.deepRed = $0.deepRed > 0 ? 0 : 1 }
        }
    }

    /// `kelvin` moved by `mired` (positive is warmer), clamped to 500…6500. Bad values from a hand-edited
    /// config are repaired first: non-finite becomes the M1 default 3400 K, out of range is clamped.
    private static func stepKelvin(_ kelvin: Double, mired: Double) -> Double {
        let start = kelvin.isFinite ? min(max(kelvin, 500), 6500) : NachtlichtConfig.defaults.manual.kelvin
        // 1e6/6500 ≈ 153.8 mired, so one 25 mired step never makes the mired value ≤ 0.
        return min(max(1e6 / (1e6 / start + mired), 500), 6500)
    }

    /// A 0…1 value moved by `delta`, clamped. Non-finite becomes the M1 default brightness 1.0, out of range is clamped first.
    private static func stepUnit(_ v: Double, by delta: Double) -> Double {
        let start = v.isFinite ? min(max(v, 0), 1) : NachtlichtConfig.defaults.manual.brightness
        return min(max(start + delta, 0), 1)
    }

    public func isDisabled(at date: Date) -> Bool {
        if config.disabledIndefinitely { return true }
        if let until = config.disabledUntil { return date < until }
        return false
    }

    /// The override in force at `date`, if any (an expired one is ignored even before `reduce` clears it).
    private func activeOverride(at date: Date) -> ManualOverride? {
        guard let o = config.override, o.isActive(at: date) else { return nil }
        return o
    }

    /// A display's own override in force at `date`. Only used while sync is off.
    private func activeDisplayOverride(_ key: DisplayKey, at date: Date) -> ManualOverride? {
        guard !config.syncDisplays, let o = config.displays[key]?.override, o.isActive(at: date) else { return nil }
        return o
    }

    /// The exception whose app is in front, if any. Bundle IDs are compared exactly.
    public var activeException: AppException? {
        guard let id = frontmostBundleID else { return nil }
        return config.exceptions.first { $0.bundleID == id }
    }

    /// The global result ignoring the disabled state: manual mode, else the global override, else the schedule.
    private func globalAdjustment(at date: Date, calendar: Calendar) -> DisplayAdjustment {
        guard config.automatic else { return config.manual }
        if let o = activeOverride(at: date) { return o.adjustment }
        return Schedule.target(at: date, schedule: config.schedule, calendar: calendar).adjustment
    }

    /// A display's adjustment ignoring disabled, exceptions and exclusion: its own override, else the global result.
    private func displayAdjustment(_ key: DisplayKey, at date: Date, calendar: Calendar) -> DisplayAdjustment {
        activeDisplayOverride(key, at: date)?.adjustment ?? globalAdjustment(at: date, calendar: calendar)
    }

    /// Global and M2-compatible: ignores per-display settings and app exceptions. nil when disabled.
    /// Disable beats override; override beats the schedule.
    public func effectiveAdjustment(at date: Date, calendar: Calendar) -> DisplayAdjustment? {
        if isDisabled(at: date) { return nil }
        return globalAdjustment(at: date, calendar: calendar)
    }

    /// nil (neutral) when disabled, while an exception app is in front, or when the display is excluded.
    /// Otherwise the display's own override (sync off), else the global result. An unknown key resolves
    /// like a display with default settings.
    public func effectiveAdjustment(for key: DisplayKey, at date: Date, calendar: Calendar) -> DisplayAdjustment? {
        if isDisabled(at: date) { return nil }
        if activeException != nil { return nil }
        if config.displays[key]?.excluded == true { return nil }
        return displayAdjustment(key, at: date, calendar: calendar)
    }

    /// Identity when neutral; otherwise the gains with the safety floor applied.
    public func effectiveGains(for key: DisplayKey, at date: Date, calendar: Calendar) -> ChannelGains {
        effectiveAdjustment(for: key, at: date, calendar: calendar).map { gains(for: $0, floor: config.safetyFloor) }
            ?? .identity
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
        if let x = activeException { return .exception(appName: x.name) }
        guard config.automatic else { return .manual }
        // With sync off the popover shows the selected display, so its own override is the status.
        // An excluded display is neutral, so its override is not what the user sees.
        if let key = selectedDisplay, config.displays[key]?.excluded != true, let o = activeDisplayOverride(key, at: date) {
            return .override(until: o.expiresAt)
        }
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
        for key in config.displays.keys {
            if let until = activeDisplayOverride(key, at: date)?.expiresAt, until > date { candidates.append(until) }
        }
        if config.automatic, override == nil, !disabled {
            candidates.append(Schedule.target(at: date, schedule: config.schedule, calendar: calendar).nextUpdate)
        }
        return candidates.min()
    }

    /// Sliders and steps. With sync off and a display selected, they edit that display's override,
    /// created from the display's current adjustment (ignoring exceptions and exclusion); it expires
    /// by the policy in automatic mode and never in manual mode.
    /// Otherwise manual mode edits `config.manual`, and automatic mode edits the global override,
    /// creating it from the current schedule adjustment (including mid-fade) with an expiry from the policy.
    /// `.nextProfileChange` expires at the end of the next profile's fade (ADR 0002 rule 8).
    private mutating func editAdjustment(now: Date, calendar: Calendar, _ edit: (inout DisplayAdjustment) -> Void) {
        if !config.syncDisplays, let key = selectedDisplay {
            // Expired overrides were cleared at the start of `reduce`, so a stored one is active.
            var o = config.displays[key]?.override ?? ManualOverride(
                adjustment: displayAdjustment(key, at: now, calendar: calendar),
                expiresAt: config.automatic
                    ? overrideExpiry(now: now, target: Schedule.target(at: now, schedule: config.schedule, calendar: calendar))
                    : nil)
            edit(&o.adjustment)
            editDisplay(key) { $0.override = o }
            return
        }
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
        var o = ManualOverride(adjustment: target.adjustment, expiresAt: overrideExpiry(now: now, target: target))
        edit(&o.adjustment)
        config.override = o
    }

    /// When an override created at `now` expires under the policy; `target` is the schedule at `now`.
    private func overrideExpiry(now: Date, target: ScheduleTarget) -> Date? {
        switch config.overrideExpiry {
        case .nextProfileChange:
            return target.nextTransitionEnd
        case .afterMinutes(let n): return now.addingTimeInterval(Double(max(n, 1)) * 60)
        case .never: return nil
        }
    }

    /// Edits a display's settings, creating the entry (named by its key until `rememberDisplay`) if needed.
    private mutating func editDisplay(_ key: DisplayKey, _ edit: (inout DisplaySettings) -> Void) {
        var settings = config.displays[key] ?? DisplaySettings(name: key)
        edit(&settings)
        config.displays[key] = settings
    }

    private mutating func clearDisplayOverrides() {
        for key in config.displays.keys { config.displays[key]?.override = nil }
    }

    /// Mode changes and "resume schedule" end every override, global and per display.
    private mutating func clearAllOverrides() {
        config.override = nil
        clearDisplayOverrides()
    }

    private mutating func clearExpiredDisable(now: Date) {
        if let until = config.disabledUntil, now >= until {
            config.disabledUntil = nil
        }
    }
}
