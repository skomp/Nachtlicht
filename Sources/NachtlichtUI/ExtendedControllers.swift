import Foundation
import NachtlichtCore
import os

private let log = Logger(subsystem: "io.github.skomp.nachtlicht", category: "ExtendedControllers")

/// A timer the model can cancel. Tests supply fakes and drive time by hand.
@MainActor
protocol ScheduledTimer: AnyObject {
    func cancel()
}

/// Arms the extended controllers' timers (ambient, fade, settle, polling) on the main queue.
@MainActor
protocol TimerScheduler: AnyObject {
    /// Fires once after `delay`, or every `interval` from then on when given.
    func schedule(
        after delay: TimeInterval, repeating interval: TimeInterval?, _ action: @escaping @MainActor () -> Void
    ) -> any ScheduledTimer
}

/// The live scheduler: a `DispatchSourceTimer` on the main queue per timer.
@MainActor
final class DispatchTimerScheduler: TimerScheduler {
    private final class Timer: ScheduledTimer {
        let source: DispatchSourceTimer
        init(_ source: DispatchSourceTimer) { self.source = source }
        func cancel() { source.cancel() }
    }

    func schedule(
        after delay: TimeInterval, repeating interval: TimeInterval?, _ action: @escaping @MainActor () -> Void
    ) -> any ScheduledTimer {
        let source = DispatchSource.makeTimerSource(queue: .main)
        if let interval {
            // 10 % leeway lets the system coalesce the slow polls; the 30 fps fade gets about 3 ms.
            source.schedule(
                deadline: .now() + delay, repeating: interval, leeway: .microseconds(Int(interval * 100_000)))
        } else {
            source.schedule(deadline: .now() + delay)
        }
        source.setEventHandler { MainActor.assumeIsolated { action() } }
        source.resume()
        return Timer(source)
    }
}

/// Where the backlight pin is. `fading` pauses the pinner; `endsPinned` says where the fade goes.
enum PinPhase: Equatable {
    case idle
    case fading(endsPinned: Bool, to: Double)
    case pinned
}

extension AppModel {
    static let ambientInterval: TimeInterval = 1.5
    static let backlightPollInterval: TimeInterval = 1.0
    static let backlightFadeDuration: TimeInterval = 1.0
    static let backlightFadeFrame: TimeInterval = 1.0 / 30
    /// The one-shot check after the last notification, once the pinner's settle time has passed.
    static let settleCheckDelay: TimeInterval = BacklightPinner.settleTime + 0.05

    public var hasAmbient: Bool { ambient != nil }
    public var hasBacklight: Bool { backlight != nil }

    /// The online built-in display: the key of the backlight compensation.
    var builtInKey: DisplayKey? { onlineDisplays.first(where: \.isBuiltIn)?.key }

    /// Called after every apply.
    func updateExtendedControllers(now: Date) {
        guard !isExiting else { return }
        updateAmbientTimer()
        updatePin(now: now)
        updateMagSafeLED(now: now)
    }

    /// Ends the pin at once and saves. Called on quit (signal or normal termination). Idempotent.
    func prepareForExit() {
        isExiting = true
        ambientTimer?.cancel()
        ambientTimer = nil
        // The quit restore that follows resets the screen; only the runtime preview is dropped here.
        cancelPreviewTimer()
        state.preview = nil
        endPinImmediately()
        sendMagSafeLEDOff(false)  // the helper also hands back when this process's connection ends
        flushPendingSave()
    }

    // MARK: MagSafe LED

    /// True while the helper answers: the popover and Settings show the MagSafe controls only then.
    public var magSafeLEDAvailable: Bool { magSafeLED?.isAvailable ?? false }

    /// Pings the helper. Called at launch and whenever the popover or Settings opens.
    public func refreshMagSafeLEDAvailability() { magSafeLED?.refreshAvailability() }

    /// The popover switch's value (true = off): what applies when enabled, like the sliders while disabled.
    public var displayedMagSafeLEDOff: Bool {
        _ = lastEvaluated  // observe timer refreshes explicitly
        var enabled = state
        enabled.config.disabledUntil = nil
        enabled.config.disabledIndefinitely = false
        return enabled.magSafeLEDOff(at: clock(), calendar: calendar)
    }

    /// The LED value "Save to <phase>" would copy; nil when it would keep the phase's.
    public var keepableMagSafeLEDOff: Bool? {
        _ = lastEvaluated  // observe timer refreshes explicitly
        return state.keepableMagSafeLEDOff(at: clock(), calendar: calendar)
    }

    /// Sends the wanted LED state when it changed. Called after every apply.
    func updateMagSafeLED(now: Date) {
        sendMagSafeLEDOff(state.magSafeLEDOff(at: now, calendar: calendar))
    }

    private func sendMagSafeLEDOff(_ off: Bool) {
        guard let magSafeLED, lastSentMagSafeLEDOff != off else { return }
        lastSentMagSafeLEDOff = off
        magSafeLED.setOff(off)
    }

    // MARK: Ambient light

    /// Runs exactly while `started && hasAmbient && config.ambient.enabled && !displaysAsleep && !disabled`.
    func updateAmbientTimer() {
        let wanted =
            started && ambient != nil && state.config.ambient.enabled && !displaysAsleep
            && !state.isDisabled(at: clock())
        if wanted, ambientTimer == nil {
            ambientFilter = AmbientFilter()  // no stale average from an earlier session
            ambientTimer = scheduler.schedule(after: Self.ambientInterval, repeating: Self.ambientInterval) {
                [weak self] in
                guard let self else { return }
                self.ambientTick(now: self.clock())
            }
        } else if !wanted, let t = ambientTimer {
            t.cancel()
            ambientTimer = nil
        }
    }

    /// One sensor read: updates the readout and sends a published factor.
    func ambientTick(now: Date) {
        guard let ambient, state.config.ambient.enabled else { return }
        let lux = ambient.readLux()
        let shown = lux.flatMap { $0.isFinite ? $0 : nil }
        if lastLux != shown { lastLux = shown }
        if let factor = ambientFilter.add(lux: lux, at: now, limits: state.config.ambient) {
            send(.ambientFactorChanged(factor))
        }
    }

    // MARK: Backlight pin

    /// The pin rule (Global Constraints): flicker on, a backlight provider, the built-in display online,
    /// and its effective adjustment non-nil (not disabled, no exception, not excluded).
    func pinRuleHolds(now: Date) -> Bool {
        guard started, !isExiting, backlight != nil, state.config.flicker.enabled, let key = builtInKey else {
            return false
        }
        return state.effectiveAdjustment(for: key, at: now, calendar: calendar) != nil
    }

    /// Moves the pin towards the latest intent. Idempotent: a fade already heading there continues.
    /// Held while the panel sleeps and until the delayed re-apply after wake: a level read then may be 0
    /// or mid-glide, and sets may be overridden. `resumeBacklightAfterSleep` runs it again.
    func updatePin(now: Date) {
        guard backlight != nil, started, !isExiting, !backlightAsleep else { return }
        let wanted = pinRuleHolds(now: now)
        let target = state.config.flicker.backlightLevel
        switch pinPhase {
        case .idle:
            if wanted {
                beginPin()
            } else if state.config.flicker.restoreLevel != nil, builtInKey != nil {
                // A level left by a crash, a kill or a failed restore: put it back at once (launch rule).
                endPinImmediately()
                applyGains(now: now, mode: .followAnimation)
            }
        case .pinned:
            if !wanted {
                endPinWithFade()
            } else if abs(pinner.target - target) > 1e-9 {
                fadeBacklight(to: target, endsPinned: true)  // the level slider moved
            }
        case .fading(let endsPinned, let to):
            if wanted, !endsPinned || abs(to - target) > 1e-9 {
                fadeBacklight(to: target, endsPinned: true)  // reverses from the current step
            } else if !wanted, endsPinned {
                endPinWithFade()
            }
        }
    }

    /// Pin start: save the user's level (unless a leftover from a crash is kept), then fade to the pin.
    private func beginPin() {
        if state.config.flicker.restoreLevel == nil {
            // Only a usable level becomes the user's reference: never nil, NaN, 0 or below.
            guard let current = readPanelLevel(), current > 0 else {
                log.error("Backlight level unreadable or 0; not pinning")
                return
            }
            reduceExtended(.backlightRestoreLevel(current))
            flushPendingSave(force: true)  // persisted before the first set, so a crash can be undone
        }
        fadeBacklight(to: state.config.flicker.backlightLevel, endsPinned: true)
    }

    /// The backlight level read from the panel; nil when unknown (no provider, the built-in display
    /// offline, an unreadable or non-finite value).
    private func readPanelLevel() -> Double? {
        guard builtInKey != nil, let level = backlight?.level(), level.isFinite else { return nil }
        return level
    }

    /// Where a new fade starts: the last successful step of an interrupted fade, else a fresh read.
    /// nil when the level on the panel is unknown.
    private func fadeStartLevel() -> Double? {
        if case .fading = pinPhase, let last = lastFadeSet, last.ok { return last.level }
        return readPanelLevel()
    }

    private func endPinWithFade() {
        guard let restore = state.config.flicker.restoreLevel else {
            log.error("Pin ended without a saved backlight level; leaving the backlight as it is")
            endPinImmediately()
            applyGains(now: clock(), mode: .followAnimation)
            return
        }
        fadeBacklight(to: restore, endsPinned: false)
    }

    /// Starts a 1.0 s fade from the level on the panel now, replacing any running fade.
    /// The pinner is paused (watching stops) until the fade ends.
    private func fadeBacklight(to target: Double, endsPinned: Bool) {
        guard let start = fadeStartLevel() else {
            // Unknown level (e.g. the lid closed with an external display): never assume it is at the
            // target. Stop the pin without a fade and keep restoreLevel saved; the leftover rule restores
            // it, or the next pin start keeps it, once the panel is readable again.
            suspendPinWithUnknownLevel()
            return
        }
        stopWatchingBacklight()
        cancelBacklightFade()
        setPinPhase(.fading(endsPinned: endsPinned, to: target))
        applyCompensation(forLevel: start)  // right for the level on the panel from the first frame
        lastFadeSet = (start, true)
        backlightFadeSteps = backlightFade(from: start, to: target, duration: Self.backlightFadeDuration)
        backlightFadeIndex = 0
        guard abs(start - target) > 1e-9 else {
            finishBacklightFade()
            return
        }
        backlightFadeTimer = scheduler.schedule(after: Self.backlightFadeFrame, repeating: Self.backlightFadeFrame) {
            [weak self] in self?.stepBacklightFade()
        }
    }

    /// One fade step: set the backlight, then apply the matching compensation at once.
    func stepBacklightFade() {
        guard case .fading = pinPhase, let backlight, backlightFadeIndex < backlightFadeSteps.count else { return }
        let level = backlightFadeSteps[backlightFadeIndex]
        backlightFadeIndex += 1
        let ok = backlight.setLevel(level)
        lastFadeSet = (level, ok)
        applyCompensation(forLevel: level)
        if backlightFadeIndex == backlightFadeSteps.count { finishBacklightFade() }
    }

    private func finishBacklightFade() {
        cancelBacklightFade()
        guard case .fading(let endsPinned, let to) = pinPhase else { return }
        if endsPinned {
            pinner = BacklightPinner(target: to)  // the retarget after the app's own fade
            setPinPhase(.pinned)
            startWatchingBacklight()
        } else {
            setPinPhase(.idle)
            // A failed last set keeps the level, so the next launch (or apply) restores it.
            if lastFadeSet?.ok != false { reduceExtended(.backlightRestoreLevel(nil)) }
            if state.backlightCompensation != nil { reduceExtended(.backlightCompensationChanged(nil)) }
            applyGains(now: clock(), mode: .followAnimation)
            flushPendingSave()
        }
        lastFadeSet = nil
    }

    private func suspendPinWithUnknownLevel() {
        log.error("Backlight level unknown; pin suspended, the user's level is kept")
        cancelBacklightFade()
        stopWatchingBacklight()
        setPinPhase(.idle)
        lastFadeSet = nil
        if state.backlightCompensation != nil { reduceExtended(.backlightCompensationChanged(nil)) }
        applyGains(now: clock(), mode: .followAnimation)
        flushPendingSave()
    }

    private func cancelBacklightFade() {
        backlightFadeTimer?.cancel()
        backlightFadeTimer = nil
    }

    /// Ruling R5: the machine or the displays sleep. Watching stops (with its timers) and a running fade
    /// is paused; the pin phase, the compensation and restoreLevel stay as they are. Pin changes are held
    /// until `resumeBacklightAfterSleep`.
    func pauseBacklightForSleep() {
        guard backlight != nil else { return }
        backlightAsleep = true
        stopWatchingBacklight()
        cancelBacklightFade()
        lastFadeSet = nil  // the fade continues from a fresh read after wake
    }

    /// Ruling R5, at the delayed re-apply after wake: a paused fade continues from a fresh read, then the
    /// pin rule runs again (held while asleep). If still pinned: a fresh pinner on the pinned level, one
    /// set to it, and watching again. Does nothing without an earlier sleep.
    func resumeBacklightAfterSleep() {
        guard backlightAsleep else { return }
        backlightAsleep = false
        guard !isExiting, let backlight else { return }
        if case .fading(let endsPinned, let to) = pinPhase { fadeBacklight(to: to, endsPinned: endsPinned) }
        updatePin(now: clock())
        guard case .pinned = pinPhase else { return }
        let level = pinner.target
        pinner = BacklightPinner(target: level)
        backlight.setLevel(level)
        startWatchingBacklight()
    }

    /// The emergency reset, quit, Shift at launch and a leftover level: one set back to the user's level,
    /// no fade; the compensation is cleared. Callers apply the gains. Safe in any phase.
    func endPinImmediately() {
        cancelBacklightFade()
        stopWatchingBacklight()
        setPinPhase(.idle)
        lastFadeSet = nil
        if let restore = state.config.flicker.restoreLevel, let backlight {
            if backlight.setLevel(restore) {
                reduceExtended(.backlightRestoreLevel(nil))
            } else {
                log.error("Restoring the backlight failed; the level is kept for the next launch")
            }
        }
        if state.backlightCompensation != nil { reduceExtended(.backlightCompensationChanged(nil)) }
    }

    private func startWatchingBacklight() {
        guard let backlight, !backlightAsleep else { return }  // resumed after wake
        if backlight.startObservingChanges({ [weak self] value in self?.backlightNotified(value) }) {
            observingBacklight = true
        } else {
            // No change notification: poll, only while pinned.
            backlightPollTimer = scheduler.schedule(
                after: Self.backlightPollInterval, repeating: Self.backlightPollInterval
            ) { [weak self] in
                guard let self else { return }
                self.backlightTick(now: self.clock())
            }
        }
    }

    private func stopWatchingBacklight() {
        if observingBacklight {
            backlight?.stopObservingChanges()
            observingBacklight = false
        }
        settleTimer?.cancel()
        settleTimer = nil
        backlightPollTimer?.cancel()
        backlightPollTimer = nil
    }

    /// Ruling R1: per notification (up to ~60/s) only a tick. Ruling R8: the notification's own level
    /// (for a key press, the key's target) is fed to the pinner; a read can be mid-glide.
    private func backlightNotified(_ value: Double?) {
        backlightTick(now: clock(), notified: value)
    }

    /// Feeds the pinner the notified level, else a fresh read: re-pins drift, adopts a key press.
    /// Then a one-shot settle check is armed while the pinner's window is open (re-armed by every
    /// observation, also the check itself), and none when it is closed, so a calm backlight runs no timer.
    func backlightTick(now: Date, notified: Double? = nil) {
        guard case .pinned = pinPhase, !backlightAsleep, let backlight else { return }
        let level = notified ?? backlight.level()
        switch pinner.observe(level: level, at: now) {
        case .none: break
        case .set(let target): backlight.setLevel(target)
        case .adopt(let adopted): adoptBacklightLevel(adopted)
        }
        settleTimer?.cancel()
        settleTimer = nil
        // An unreadable level leaves the window as it was; re-arming then would poll while unreadable.
        guard case .pinned = pinPhase, !backlightAsleep, level != nil, pinner.isSettling else { return }
        settleTimer = scheduler.schedule(after: Self.settleCheckDelay, repeating: nil) { [weak self] in
            guard let self else { return }
            self.settleTimer = nil
            self.backlightTick(now: self.clock())
        }
    }

    /// A brightness key moved the backlight: keep it as the new pin and move the user's reference level
    /// by the same ratio, so the key has its normal visible effect and the compensation stays.
    private func adoptBacklightLevel(_ level: Double) {
        let old = state.config.flicker.backlightLevel
        reduceExtended(.setFlickerLevel(level))
        let saved = state.config.flicker.backlightLevel  // clamped to 0.1…1; a fade follows if it differs
        if let restore = state.config.flicker.restoreLevel, old > 0 {
            reduceExtended(.backlightRestoreLevel(min(1, restore * saved / old)))
        }
        applyCompensation(forLevel: level)
        flushPendingSave()
        updatePin(now: clock())
    }

    /// Sets `c = min(1, restoreLevel / level)` on the built-in display and shows it at once (a running
    /// gamma jump is retargeted instead of cut short).
    private func applyCompensation(forLevel level: Double) {
        guard let key = builtInKey, let restore = state.config.flicker.restoreLevel else { return }
        let factor = level > 0 ? min(1, restore / level) : 1
        let c = BacklightCompensation(display: key, factor: factor)
        guard state.backlightCompensation != c else { return }
        reduceExtended(.backlightCompensationChanged(c))
        applyGains(now: clock(), mode: .followAnimation)
    }

    /// The controllers' own events: reduced and saved like `send`, without re-entering the pin rule.
    private func reduceExtended(_ event: AppEvent) {
        let before = state.config
        state.reduce(event, now: clock(), calendar: calendar)
        if state.config != before { scheduleSave() }
    }

    private func setPinPhase(_ phase: PinPhase) {
        pinPhase = phase
        let active: Bool
        switch phase {
        case .idle, .fading(endsPinned: false, _): active = false
        case .pinned, .fading(endsPinned: true, _): active = true
        }
        if pinActive != active { pinActive = active }
    }
}
