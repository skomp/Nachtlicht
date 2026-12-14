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
    /// Turning it off resets the runtime factor to 1.
    case setAmbientEnabled(Bool)
    case setAmbientLimits(dark: Double, bright: Double)
    case setAmbientSensitivity(brightLux: Double)
    /// From the sensor controller; clamped to the user's limits. Runtime only.
    case ambientFactorChanged(Double)
    case setFlickerEnabled(Bool)
    case setFlickerLevel(Double)
    /// The user's level before the pin; nil when not pinned.
    case backlightRestoreLevel(Double?)
    /// Runtime only: nil when not pinned.
    case backlightCompensationChanged(BacklightCompensation?)
    /// Runtime only: shows the profile's look on every display that is not excluded, over the schedule,
    /// a disable and an exception app. Never saved.
    case startPreview(ProfileKind)
    case endPreview
    /// Copies the hand-made look (`keepableAdjustment`) into the profile's temperature, brightness and
    /// deep red; never its start or transition. No-op when nothing is keepable. In automatic mode, saving
    /// into the phase that is "now" ends the override that supplied the look, or, during that phase's
    /// fade, keeps it until the fade ends so the screen does not jump.
    case saveCurrentToProfile(ProfileKind)
    /// The popover's MagSafe LED switch. Automatic: creates or edits the override exactly as a slider
    /// does (same target, same expiry, the look unchanged) and sets its LED value. Manual: sets
    /// `manualMagSafeLEDOff`.
    case setMagSafeLEDOff(Bool)
    /// Starts the next schedule phase now: a fade over that phase's own transition time from the look on
    /// screen, then the phase's look until its normal fade has ended (`EarlyStart`). Acts only while the
    /// status is `.automatic` and no early start runs; otherwise a no-op.
    case startNextPhase
}

public enum AppStatus: Equatable, Sendable {
    case disabled(until: Date?)
    case exception(appName: String)
    case manual
    case override(until: Date?)
    case earlyStart(EarlyStartStatus)
    case automatic(ScheduleTarget)
}

/// Pure app state. No clocks inside: `now` is always passed in.
/// Only `config` is saved; `frontmostBundleID` and `selectedDisplay` are runtime state.
public struct AppState: Equatable, Sendable {
    public var config: NachtlichtConfig
    public var frontmostBundleID: String?
    /// The display the popover edits when sync is off.
    public var selectedDisplay: DisplayKey?
    /// Runtime only: scales brightness on every display when ambient adaptation is on.
    public var ambientFactor: Double
    /// Runtime only: the pinned built-in display's gamma make-up.
    public var backlightCompensation: BacklightCompensation?
    /// Runtime only: the profile the Schedule settings preview on screen. Only `effectiveGains(for:)`
    /// reads it; the status, the popover and the backlight pin keep following the real state.
    public var preview: ProfileKind?

    public init(
        config: NachtlichtConfig, frontmostBundleID: String? = nil, selectedDisplay: DisplayKey? = nil,
        ambientFactor: Double = 1, backlightCompensation: BacklightCompensation? = nil, preview: ProfileKind? = nil
    ) {
        self.preview = preview
        self.config = config
        self.frontmostBundleID = frontmostBundleID
        self.selectedDisplay = selectedDisplay
        self.ambientFactor = ambientFactor
        self.backlightCompensation = backlightCompensation
    }

    public mutating func reduce(_ e: AppEvent, now: Date, calendar: Calendar) {
        clearExpiredDisable(now: now)
        if config.override?.isActive(at: now) == false { config.override = nil }
        if config.earlyStart?.isActive(at: now) == false { config.earlyStart = nil }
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
                adjustment: p.adjustment, start: p.start, transitionMinutes: p.transitionMinutes,
                magSafeLEDOff: p.magSafeLEDOff)
        case .setMagSafeLEDOff(let off):
            guard config.automatic else {
                config.manualMagSafeLEDOff = off
                return
            }
            editOverride(now: now, calendar: calendar) { $0.magSafeLEDOff = off }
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
            preview = nil
        case .startPreview(let kind):
            preview = kind
        case .endPreview:
            preview = nil
        case .saveCurrentToProfile(let kind):
            saveCurrent(to: kind, now: now, calendar: calendar)
        case .startNextPhase:
            startNextPhase(now: now, calendar: calendar)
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
        case .setAmbientEnabled(let on):
            config.ambient.enabled = on
            if !on { ambientFactor = 1 }
        case .setAmbientLimits(let dark, let bright):
            guard dark.isFinite, bright.isFinite else { return }
            config.ambient.darkFactor = min(max(dark, 0.2), 1)
            config.ambient.brightFactor = min(max(bright, config.ambient.darkFactor), 1)
            ambientFactor = min(max(ambientFactor, config.ambient.darkFactor), config.ambient.brightFactor)
        case .setAmbientSensitivity(let lux):
            guard lux.isFinite else { return }
            config.ambient.brightLux = min(max(lux, 50), 1000)
        case .ambientFactorChanged(let f):
            guard f.isFinite else { return }
            ambientFactor = min(max(f, config.ambient.darkFactor), config.ambient.brightFactor)
        case .setFlickerEnabled(let on):
            config.flicker.enabled = on
        case .setFlickerLevel(let l):
            guard l.isFinite else { return }
            config.flicker.backlightLevel = min(max(l, FlickerSettings.levelRange.lowerBound), FlickerSettings.levelRange.upperBound)
        case .backlightRestoreLevel(let l):
            if let l, !l.isFinite { return }
            config.flicker.restoreLevel = l.map { min(max($0, 0), 1) }
        case .backlightCompensationChanged(let c):
            if let c {
                guard c.factor.isFinite else { return }
                backlightCompensation = BacklightCompensation(display: c.display, factor: min(max(c.factor, 0), 1))
            } else {
                backlightCompensation = nil
            }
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

    /// The early start in force at `date` in automatic mode, if any (an expired one is ignored).
    private func activeEarlyStart(at date: Date) -> EarlyStart? {
        guard config.automatic, let e = config.earlyStart, e.isActive(at: date) else { return nil }
        return e
    }

    /// The global result ignoring the disabled state: manual mode, else the global override, else an early
    /// start, else the schedule.
    private func globalAdjustment(at date: Date, calendar: Calendar) -> DisplayAdjustment {
        guard config.automatic else { return config.manual }
        if let o = activeOverride(at: date) { return o.adjustment }
        if let e = activeEarlyStart(at: date) { return e.adjustment(at: date, to: config.schedule[e.profile].adjustment) }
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

    /// Identity when neutral; otherwise the gains with the safety floor applied. The ambient factor
    /// (every display) and the backlight compensation (its display) scale the brightness first, so the
    /// floor still holds. The sliders keep showing the user's own values.
    /// When the adjustment is nil (disabled, exception, excluded) but a compensation below 1 is still set
    /// for this display (the backlight is fading back from the pin), the result is neutral colour at
    /// brightness `c`, so the perceived brightness does not overshoot during the fade.
    /// A preview replaces the adjustment on every display that is not excluded.
    public func effectiveGains(for key: DisplayKey, at date: Date, calendar: Calendar) -> ChannelGains {
        guard var a = previewAdjustment(for: key) ?? effectiveAdjustment(for: key, at: date, calendar: calendar) else {
            if let c = backlightCompensation, c.display == key, c.factor < 1 {
                var neutral = DisplayAdjustment.neutral
                neutral.brightness = c.factor
                return gains(for: neutral, floor: config.safetyFloor)
            }
            return .identity
        }
        if config.ambient.enabled { a.brightness *= ambientFactor }
        if let c = backlightCompensation, c.display == key { a.brightness *= c.factor }
        return gains(for: a, floor: config.safetyFloor)
    }

    private func previewAdjustment(for key: DisplayKey) -> DisplayAdjustment? {
        guard let preview, config.displays[key]?.excluded != true else { return nil }
        return config.schedule[preview].adjustment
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
        if let e = activeEarlyStart(at: date) {
            return .earlyStart(EarlyStartStatus(
                profile: e.profile, fromProfile: e.fromProfile, fading: e.isFading(at: date), until: e.expiresAt))
        }
        return .automatic(Schedule.target(at: date, schedule: config.schedule, calendar: calendar))
    }

    /// The phase that is "now": inside a fade the phase faded into, otherwise the active one.
    /// An early start in force makes its phase "now".
    public func nowProfile(at date: Date, calendar: Calendar) -> ProfileKind {
        if let e = activeEarlyStart(at: date) { return e.profile }
        let target = Schedule.target(at: date, schedule: config.schedule, calendar: calendar)
        return target.transitioningTo ?? target.activeProfile
    }

    /// The hand-made look a schedule phase can keep, as the popover's faders show it (never the
    /// ambient-scaled or floor-limited result). Automatic: the override that is the status, if any.
    /// Manual mode: the selected display's own override (sync off), else `config.manual`.
    public func keepableAdjustment(at date: Date, calendar: Calendar) -> DisplayAdjustment? {
        guard config.automatic else {
            if let key = selectedDisplay, let o = activeDisplayOverride(key, at: date) { return o.adjustment }
            return config.manual
        }
        switch overrideSource(at: date, calendar: calendar) {
        case .global: return activeOverride(at: date)?.adjustment
        case .display(let key): return activeDisplayOverride(key, at: date)?.adjustment
        case nil: return nil
        }
    }

    private enum OverrideSource: Equatable {
        case global
        case display(DisplayKey)
    }

    /// Which override supplies the `.override` status in automatic mode; nil when the status is not
    /// `.override`. Mirrors `status(at:calendar:)`.
    private func overrideSource(at date: Date, calendar: Calendar) -> OverrideSource? {
        guard config.automatic, !isDisabled(at: date), activeException == nil else { return nil }
        if let key = selectedDisplay, config.displays[key]?.excluded != true, activeDisplayOverride(key, at: date) != nil {
            return .display(key)
        }
        return activeOverride(at: date) != nil ? .global : nil
    }

    private mutating func saveCurrent(to kind: ProfileKind, now: Date, calendar: Calendar) {
        guard let a = keepableAdjustment(at: now, calendar: calendar) else { return }
        let led = keepableMagSafeLEDOff(at: now, calendar: calendar) ?? config.schedule[kind].magSafeLEDOff
        let source = overrideSource(at: now, calendar: calendar)
        let target = Schedule.target(at: now, schedule: config.schedule, calendar: calendar)
        let isNow = (target.transitioningTo ?? target.activeProfile) == kind
        let p = config.schedule[kind]
        config.schedule[kind] = ProfileSettings(
            adjustment: a, start: p.start, transitionMinutes: p.transitionMinutes, magSafeLEDOff: led)
        guard let source, isNow else { return }
        func settle(_ o: ManualOverride) -> ManualOverride? {
            guard target.transitioningTo == kind, let fadeEnd = target.currentFadeEnd else { return nil }
            var o = o
            o.expiresAt = min(o.expiresAt ?? .distantFuture, fadeEnd)
            return o
        }
        switch source {
        case .global:
            config.override = config.override.flatMap(settle)
        case .display(let key):
            let o = config.displays[key]?.override.flatMap(settle)
            editDisplay(key) { $0.override = o }
        }
    }

    // MARK: - MagSafe LED

    /// Whether Nachtlicht wants the MagSafe LED off at `date`. False (macOS decides) while disabled.
    /// An exception app in front and a Schedule preview do not change it.
    public func magSafeLEDOff(at date: Date, calendar: Calendar) -> Bool {
        if isDisabled(at: date) { return false }
        return shownMagSafeLEDOff(at: date, calendar: calendar)
    }

    /// The LED value the popover's switch shows, ignoring the disabled state. Manual: `manualMagSafeLEDOff`.
    /// Automatic: the LED value of an active override (the one that is the status first, then the global
    /// one, then other displays' in key order), else the schedule: during a fade, off if either side is off,
    /// so the LED goes off at the start of a fade into an "off" profile and comes back at the end of a
    /// fade out of one.
    private func shownMagSafeLEDOff(at date: Date, calendar: Calendar) -> Bool {
        guard config.automatic else { return config.manualMagSafeLEDOff }
        if let v = overrideMagSafeLEDOff(at: date) { return v }
        if let e = activeEarlyStart(at: date) {
            let into = config.schedule[e.profile].magSafeLEDOff
            return e.isFading(at: date) ? (e.fromMagSafeLEDOff || into) : into
        }
        let target = Schedule.target(at: date, schedule: config.schedule, calendar: calendar)
        let active = config.schedule[target.activeProfile].magSafeLEDOff
        guard let into = target.transitioningTo else { return active }
        return active || config.schedule[into].magSafeLEDOff
    }

    /// The LED value of an active override, if any sets one. The LED is one per machine, so the popover's
    /// display selection decides only which override wins when several set it.
    private func overrideMagSafeLEDOff(at date: Date) -> Bool? {
        var candidates: [ManualOverride?] = []
        if let key = selectedDisplay, config.displays[key]?.excluded != true {
            candidates.append(activeDisplayOverride(key, at: date))
        }
        candidates.append(activeOverride(at: date))
        for key in config.displays.keys.sorted() where config.displays[key]?.excluded != true {
            candidates.append(activeDisplayOverride(key, at: date))
        }
        return candidates.lazy.compactMap { $0?.magSafeLEDOff }.first
    }

    /// While a global override hides the schedule's updates, the LED may still follow the schedule (an
    /// override without an LED value): the next fade start or fade end at which the shown LED changes.
    private func nextScheduledLEDChange(after date: Date, calendar: Calendar) -> Date? {
        let target = Schedule.target(at: date, schedule: config.schedule, calendar: calendar)
        let next = target.currentFadeEnd ?? target.nextTransitionStart
        guard next > date,
            shownMagSafeLEDOff(at: next, calendar: calendar) != shownMagSafeLEDOff(at: date, calendar: calendar)
        else { return nil }
        return next
    }

    /// The LED value "Save to <phase>" copies: in manual mode `manualMagSafeLEDOff`; in automatic mode the
    /// LED value an active override sets (as the switch shows it), nil when nothing is keepable or no
    /// override sets one. A slider-only override keeps nothing LED-wise, so a Save during the fade out of
    /// Night (LED still off) does not copy "off" into the next phase. Save leaves the phase's LED on nil.
    public func keepableMagSafeLEDOff(at date: Date, calendar: Calendar) -> Bool? {
        guard keepableAdjustment(at: date, calendar: calendar) != nil else { return nil }
        guard config.automatic else { return config.manualMagSafeLEDOff }
        return overrideMagSafeLEDOff(at: date)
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
        let early = activeEarlyStart(at: date)
        if let early, override == nil, !disabled {
            // The early start replaces the schedule's updates: 15 s steps in its fade, then its end.
            candidates.append(
                early.isFading(at: date)
                    ? min(date.addingTimeInterval(Schedule.transitionStep), early.fadeEnd) : early.expiresAt)
        } else if let early {
            candidates.append(early.expiresAt)
        }
        if config.automatic, override == nil, early == nil, !disabled {
            candidates.append(Schedule.target(at: date, schedule: config.schedule, calendar: calendar).nextUpdate)
        } else if config.automatic, override != nil, !disabled,
            let change = nextScheduledLEDChange(after: date, calendar: calendar)
        {
            candidates.append(change)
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
        if config.syncDisplays || selectedDisplay == nil, !config.automatic {
            edit(&config.manual)
            return
        }
        editOverride(now: now, calendar: calendar) { edit(&$0.adjustment) }
    }

    /// The override a slider edits (see `editAdjustment`), created if needed. Not for manual mode with
    /// sync on, where sliders edit `config.manual` and no override exists.
    private mutating func editOverride(now: Date, calendar: Calendar, _ edit: (inout ManualOverride) -> Void) {
        if !config.syncDisplays, let key = selectedDisplay {
            // Expired overrides were cleared at the start of `reduce`, so a stored one is active.
            var o = config.displays[key]?.override ?? ManualOverride(
                adjustment: displayAdjustment(key, at: now, calendar: calendar),
                expiresAt: config.automatic
                    ? overrideExpiry(now: now, target: Schedule.target(at: now, schedule: config.schedule, calendar: calendar))
                    : nil)
            edit(&o)
            editDisplay(key) { $0.override = o }
            return
        }
        if var o = config.override {
            edit(&o)
            config.override = o
            return
        }
        // Created from the look on screen (an early start's fade included), which the override then ends.
        let target = Schedule.target(at: now, schedule: config.schedule, calendar: calendar)
        var o = ManualOverride(
            adjustment: globalAdjustment(at: now, calendar: calendar), expiresAt: overrideExpiry(now: now, target: target))
        edit(&o)
        config.override = o
        config.earlyStart = nil
    }

    /// See `AppEvent.startNextPhase`.
    private mutating func startNextPhase(now: Date, calendar: Calendar) {
        guard config.earlyStart == nil, case .automatic(let target) = status(at: now, calendar: calendar) else { return }
        let kind = target.nextProfile
        let expiresAt = target.nextTransitionEnd
        let fadeEnd = min(now.addingTimeInterval(Double(config.schedule[kind].transitionMinutes) * 60), expiresAt)
        config.earlyStart = EarlyStart(
            profile: kind, fromProfile: target.transitioningTo ?? target.activeProfile, from: target.adjustment,
            fromMagSafeLEDOff: shownMagSafeLEDOff(at: now, calendar: calendar),
            startedAt: now, fadeEnd: fadeEnd, expiresAt: expiresAt)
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

    /// Mode changes and "resume schedule" end every override, global and per display, and an early start.
    private mutating func clearAllOverrides() {
        config.override = nil
        config.earlyStart = nil
        clearDisplayOverrides()
    }

    private mutating func clearExpiredDisable(now: Date) {
        if let until = config.disabledUntil, now >= until {
            config.disabledUntil = nil
        }
    }
}
