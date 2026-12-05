import AppKit
import Foundation
import NachtlichtCore
import NachtlichtPlatform
import Observation
import os

private let log = Logger(subsystem: "local.nachtlicht", category: "AppModel")

@MainActor @Observable
public final class AppModel {
    public private(set) var state: AppState
    /// When the state was last re-evaluated. The evaluation timer updates it, so observers refresh.
    public private(set) var lastEvaluated: Date

    @ObservationIgnored private let store: ConfigStore
    @ObservationIgnored private let output: DisplayOutput
    @ObservationIgnored let clock: () -> Date
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored private let animationDuration: TimeInterval
    @ObservationIgnored private var timer: DispatchSourceTimer?
    @ObservationIgnored private var pendingSave: DispatchWorkItem?
    @ObservationIgnored private var systemEvents: SystemEvents?
    @ObservationIgnored private var frontmostObserver: FrontmostAppObserver?
    @ObservationIgnored private var terminationObserver: (any NSObjectProtocol)?
    /// True once the live app has tried to register the hotkeys. Observable, so `hotKeyRegistered` refreshes.
    public private(set) var hotKeyAttempted = false
    /// Actions whose hotkey failed to register in the last attempt. Observable, so Settings refreshes.
    public private(set) var shortcutFailures: Set<ShortcutAction> = []
    /// True when the emergency reset runs on the default combo instead of the bound one.
    public private(set) var emergencyFellBack = false
    /// True when the emergency hotkey is registered (false when none was attempted, e.g. in tests).
    public var hotKeyRegistered: Bool { hotKeyAttempted && !shortcutFailures.contains(.emergencyReset) }

    /// The outcome of one hotkey registration.
    struct ShortcutRegistration: Equatable {
        var failed: Set<ShortcutAction>
        var emergencyFellBack: Bool
    }

    /// Registers the given bindings (replacing all earlier ones). `makeLive` sets it; nil in tests.
    @ObservationIgnored var shortcutRegistrar: (([ShortcutAction: KeyCombo]) -> ShortcutRegistration)?
    /// False until `start()`: events before it (the frontmost-app observer reports inside its init)
    /// only update the state.
    @ObservationIgnored private var started = false
    /// The date the single evaluation timer is armed for, if any.
    @ObservationIgnored private(set) var scheduledEvaluation: Date?
    /// 1 while the evaluation timer is armed, else 0. There is never more than one.
    var armedEvaluationTimers: Int { timer == nil ? 0 : 1 }
    /// True while a debounced save is pending.
    var saveIsPending: Bool { pendingSave != nil }

    // MARK: Animation state

    /// The gains on screen per display. nil means identity everywhere: nothing applied yet, or after `restoreAll`.
    @ObservationIgnored private var shownPlan: [DisplayKey: ChannelGains]?
    @ObservationIgnored private var animation: Animation?
    @ObservationIgnored private var frameTimer: DispatchSourceTimer?
    /// Monotonic time source for animation frames. Tests replace it.
    @ObservationIgnored var frameClock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var isAnimating: Bool { animation != nil }
    /// The `AppStatus` case of the last apply. An `.evaluate` that changes it is animated.
    @ObservationIgnored private var appliedStatusCase: StatusCase?

    // MARK: Wake state

    @ObservationIgnored private var wakeReapply: DispatchWorkItem?
    @ObservationIgnored var wakeReapplyDelay: TimeInterval = 2
    var wakeReapplyPending: Bool { wakeReapply != nil }

    /// `from` holds every key of `to` it started with; a key missing from `from` shows its target at once.
    private struct Animation {
        var from: [DisplayKey: ChannelGains]
        var to: [DisplayKey: ChannelGains]
        var startTime: TimeInterval
    }

    private enum StatusCase { case disabled, exception, manual, override, automatic }

    /// `immediate`: cancel any jump and show the target. `animated`: jump to the target.
    /// `evaluate`: jump if the status case changed, else like `followAnimation`.
    /// `followAnimation`: retarget a running jump, else show the target.
    private enum ApplyMode { case immediate, animated, evaluate, followAnimation }

    /// Applies nothing and installs no hooks: call `start()` once the emergency hotkey is in place.
    public init(
        store: ConfigStore,
        output: DisplayOutput,
        clock: @escaping () -> Date = Date.init,
        calendar: Calendar = .current,
        startDisabled: Bool,
        animationDuration: TimeInterval = 0.6
    ) {
        self.store = store
        self.output = output
        self.clock = clock
        self.calendar = calendar
        self.animationDuration = max(animationDuration, 0)
        let loaded = store.load()
        if loaded.recovered {
            log.error("Config was unusable; started with defaults (original kept as config.json.corrupt)")
        }
        let now = clock()
        var initial = AppState(config: loaded.config)
        if startDisabled {
            initial.reduce(.disable(.indefinitely), now: now, calendar: calendar)
        }
        state = initial
        lastEvaluated = now
        if startDisabled { flushPendingSave(force: true) }
    }

    isolated deinit {
        timer?.cancel()
        frameTimer?.cancel()
        wakeReapply?.cancel()
    }

    /// The status at the injected clock, for the popover.
    public var status: AppStatus {
        _ = lastEvaluated  // observe timer refreshes explicitly
        return state.status(at: clock(), calendar: calendar)
    }

    /// Whether the app is disabled at the injected clock, for the popover and the menu bar icon.
    public var isDisabledNow: Bool {
        _ = lastEvaluated  // observe timer refreshes explicitly
        return state.isDisabled(at: clock())
    }

    /// The values for the sliders: the effective adjustment (during a fade, the interpolated schedule
    /// value). While disabled: the values that would apply if enabled.
    public var displayedAdjustment: DisplayAdjustment {
        _ = lastEvaluated  // observe timer refreshes explicitly
        var enabled = state
        enabled.config.disabledUntil = nil
        enabled.config.disabledIndefinitely = false
        return enabled.effectiveAdjustment(at: clock(), calendar: calendar) ?? state.config.manual
    }

    /// The gains for each online display at `date`.
    func plan(at date: Date) -> [DisplayKey: ChannelGains] {
        var result: [DisplayKey: ChannelGains] = [:]
        for d in output.displays {
            result[d.key] = state.effectiveGains(for: d.key, at: date, calendar: calendar)
        }
        return result
    }

    /// Applies the current state and arms the evaluation timer.
    public func start() {
        started = true
        applyAndSchedule(now: clock(), mode: .immediate)
    }

    /// An `.evaluate` this much later than the timer's date is treated as immediate: after sleep the
    /// wall-clock timer can fire before `didWake`, and the gains on screen may be stale.
    static let lateEvaluationTolerance: TimeInterval = 5

    public func send(_ event: AppEvent) {
        let now = clock()
        let before = state
        state.reduce(event, now: now, calendar: calendar)
        if state.config.shortcuts != before.config.shortcuts { registerShortcuts() }
        switch event {
        case .emergencyReset:
            cancelAnimation()  // before restoreAll, so that no later frame tints the screen again
            applyAndSchedule(now: now, mode: .immediate)
            output.restoreAll()  // unconditional: restores ColorSync (and hides overlays) even if already disabled
            shownPlan = nil
            flushPendingSave(force: true)
            return
        case .enable, .disable, .resumeSchedule, .setAutomatic, .stepWarmer, .stepCooler, .stepBrighter,
            .stepDimmer, .toggleDeepRed:
            applyAndSchedule(now: now, mode: .animated)
        case .frontmostAppChanged:
            // Entering or leaving an exception is a jump. Switching between other apps (or between two
            // excepted apps) changes no gains: apply nothing, keep the timer. `status` is computed from
            // `state`, so it still names the new app. The reduce may have cleared an expired disable or
            // override; then re-apply as before.
            let changed = (before.activeException != nil) != (state.activeException != nil)
            if changed {
                applyAndSchedule(now: now, mode: .animated)
            } else if state.config != before.config {
                applyAndSchedule(now: now, mode: .followAnimation)
            } else {
                return
            }
        case .evaluate:
            lastEvaluated = now
            let late = scheduledEvaluation.map { now.timeIntervalSince($0) > Self.lateEvaluationTolerance } ?? false
            applyAndSchedule(now: now, mode: late ? .immediate : .evaluate)
        case .setKelvin, .setBrightness, .setDeepRed, .setSafetyFloor, .setProfile, .setBedtime, .setWake,
            .setLocation, .setOverrideExpiry, .setSyncDisplays, .setDisplayExcluded,
            .setDisplayRenderer, .rememberDisplay, .addException, .removeException:
            applyAndSchedule(now: now, mode: .immediate)
        case .selectDisplay, .setShortcut:
            // No gains change (Ruling M3-10 for selectDisplay): re-apply without cutting a running jump short.
            applyAndSchedule(now: now, mode: .followAnimation)
        }
        // Fade steps change nothing persistent; only a changed config is written.
        if state.config != before.config { scheduleSave() }
    }

    /// The event for a global shortcut (pure). `disabledNow` decides which way the toggle goes.
    static func event(for action: ShortcutAction, disabledNow: Bool) -> AppEvent {
        switch action {
        case .emergencyReset: .emergencyReset
        case .toggleDisable: disabledNow ? .enable : .disable(.indefinitely)
        case .warmer: .stepWarmer
        case .cooler: .stepCooler
        case .brighter: .stepBrighter
        case .dimmer: .stepDimmer
        case .toggleDeepRed: .toggleDeepRed
        }
    }

    /// Handles a pressed global shortcut.
    func handleShortcut(_ action: ShortcutAction) {
        send(Self.event(for: action, disabledNow: state.isDisabled(at: clock())))
    }

    /// Registers `config.shortcuts` through `shortcutRegistrar` and records the outcome. No-op without one.
    func registerShortcuts() {
        guard let registrar = shortcutRegistrar else { return }
        let result = registrar(state.config.shortcuts)
        if !hotKeyAttempted { hotKeyAttempted = true }
        if shortcutFailures != result.failed { shortcutFailures = result.failed }
        if emergencyFellBack != result.emergencyFellBack { emergencyFellBack = result.emergencyFellBack }
    }

    /// Re-applies after a system event. Never animated: the screen may be untinted right now.
    /// Idempotent: repeated events re-arm the same single timer and keep at most one wake re-apply.
    public func handle(_ event: SystemEvent) {
        switch event {
        case .displaysChanged:
            output.reloadDisplays()
            rememberDisplays()
        case .wake, .sessionActive: output.invalidate()
        case .clockChanged: break
        }
        reevaluateNow()
        if case .wake = event { scheduleWakeReapply() }
    }

    /// Restores default settings and applies them.
    public func resetAllSettings() {
        let shortcutsBefore = state.config.shortcuts
        state = AppState(config: .defaults)
        if state.config.shortcuts != shortcutsBefore { registerShortcuts() }
        applyAndSchedule(now: clock(), mode: .immediate)
        flushPendingSave(force: true)
    }

    // MARK: Live wiring

    @MainActor public static let live = AppModel.makeLive()

    /// Order matters: the emergency hotkey is registered before the first adjustment is applied.
    @MainActor
    public static func makeLive() -> AppModel {
        let shift = Lifecycle.isShiftHeldNow
        // With every display on gamma, RoutedOutput only forwards to the gamma output and creates no window.
        let output = RoutedOutput(gamma: GammaTableOutput(), overlay: OverlayOutput())
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Nachtlicht")
        let model = AppModel(
            store: ConfigStore(directory: directory), output: output,
            calendar: .autoupdatingCurrent, startDisabled: shift)
        let center = HotKeyCenter { [weak model] action in model?.handleShortcut(action) }
        // The registrar owns the centre for the app's lifetime; the centre holds the model weakly.
        model.shortcutRegistrar = { bindings in
            center.register(bindings)  // the emergency reset first
            return ShortcutRegistration(failed: center.failed, emergencyFellBack: center.emergencyFellBack)
        }
        model.registerShortcuts()
        Lifecycle.installTerminationRestore(output) { [weak model] in model?.flushPendingSave() }
        model.terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak model] _ in
            MainActor.assumeIsolated { model?.flushPendingSave() }
        }
        model.systemEvents = SystemEvents { [weak model] in model?.handle($0) }
        // Reports the current app synchronously here; before `start()` that only updates the state.
        model.frontmostObserver = FrontmostAppObserver { [weak model] id, _ in
            model?.send(.frontmostAppChanged(id))
        }
        model.start()
        return model
    }

    // MARK: Internals

    /// Records every online display's name through the reducer. Saves only if the config changed.
    private func rememberDisplays() {
        let now = clock()
        let before = state.config
        for d in output.displays {
            state.reduce(.rememberDisplay(d.key, name: d.name), now: now, calendar: calendar)
        }
        if state.config != before { scheduleSave() }
    }

    /// Hands the configured renderer per display to the output, before the apply that follows.
    private func syncRendererChoices() {
        let choices = state.config.displays.mapValues(\.renderer)
        if output.rendererChoices != choices { output.rendererChoices = choices }
    }

    private func reevaluateNow(mode: ApplyMode = .immediate) {
        let now = clock()
        let before = state.config
        state.reduce(.evaluate, now: now, calendar: calendar)
        if state.config != before { scheduleSave() }
        lastEvaluated = now
        applyAndSchedule(now: now, mode: mode)
    }

    /// One delayed re-apply after wake. A later wake replaces a pending one.
    private func scheduleWakeReapply() {
        wakeReapply?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.performWakeReapply() }
        }
        wakeReapply = item
        DispatchQueue.main.asyncAfter(deadline: .now() + wakeReapplyDelay, execute: item)
    }

    /// The delayed re-apply after wake. A jump the user started meanwhile is retargeted, not cut short.
    func performWakeReapply() {
        wakeReapply?.cancel()
        wakeReapply = nil
        output.invalidate()
        reevaluateNow(mode: .followAnimation)
    }

    private func applyAndSchedule(now: Date, mode: ApplyMode) {
        guard started else { return }
        syncRendererChoices()
        let target = plan(at: now)
        let statusCase = Self.statusCase(state.status(at: now, calendar: calendar))
        let caseChanged = appliedStatusCase.map { $0 != statusCase } ?? false
        appliedStatusCase = statusCase
        switch mode {
        case .animated:
            animate(to: target)
        case .evaluate where caseChanged:
            animate(to: target)
        case .evaluate where animation != nil, .followAnimation where animation != nil:
            animation?.to = target  // during a jump: retarget; the next frame follows
        case .evaluate, .followAnimation, .immediate:
            cancelAnimation()
            show(target)
        }
        armEvaluationTimer(now: now)
    }

    private func armEvaluationTimer(now: Date) {
        timer?.cancel()
        timer = nil
        scheduledEvaluation = nil
        guard let next = state.nextEvaluationDate(after: now, calendar: calendar) else { return }
        scheduledEvaluation = next
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(wallDeadline: .now() + max(next.timeIntervalSince(now), 0))
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.send(.evaluate) }
        }
        source.resume()
        timer = source
    }

    private func show(_ plan: [DisplayKey: ChannelGains]) {
        output.apply(plan)
        shownPlan = plan
    }

    /// Starts a jump from the gains on screen to `target`, replacing a running one. Each display fades
    /// from its own shown gains; a display with none shown yet (new since the last apply) jumps.
    private func animate(to target: [DisplayKey: ChannelGains]) {
        var from: [DisplayKey: ChannelGains] = [:]
        for (key, to) in target {
            from[key] = shownPlan.map { $0[key] ?? to } ?? .identity
        }
        guard animationDuration > 0, from != target else {
            cancelAnimation()
            show(target)
            return
        }
        animation = Animation(from: from, to: target, startTime: frameClock())
        show(from)
        guard frameTimer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + 1.0 / 30, repeating: 1.0 / 30)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.stepAnimation(now: self.frameClock())
            }
        }
        source.resume()
        frameTimer = source
    }

    /// Applies the frame for `now` and ends the animation at its last frame. Does nothing when idle.
    func stepAnimation(now: TimeInterval) {
        guard let a = animation else { return }
        let t = min(max((now - a.startTime) / animationDuration, 0), 1)
        if t >= 1 {
            cancelAnimation()
            show(a.to)
            return
        }
        var frame: [DisplayKey: ChannelGains] = [:]
        for (key, to) in a.to {
            guard let from = a.from[key] else {
                frame[key] = to  // appeared during the jump
                continue
            }
            frame[key] = ChannelGains(
                r: from.r + (to.r - from.r) * t,
                g: from.g + (to.g - from.g) * t,
                b: from.b + (to.b - from.b) * t)
        }
        show(frame)
    }

    private func cancelAnimation() {
        animation = nil
        frameTimer?.cancel()
        frameTimer = nil
    }

    private static func statusCase(_ s: AppStatus) -> StatusCase {
        switch s {
        case .disabled: .disabled
        case .exception: .exception
        case .manual: .manual
        case .override: .override
        case .automatic: .automatic
        }
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.flushPendingSave(force: true) }
        }
        pendingSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    /// Saves now if a debounced save is pending (or `force`).
    func flushPendingSave(force: Bool = false) {
        guard pendingSave != nil || force else { return }
        pendingSave?.cancel()
        pendingSave = nil
        do {
            try store.save(state.config)
        } catch {
            log.error("Saving config failed: \(error.localizedDescription)")
        }
    }
}
