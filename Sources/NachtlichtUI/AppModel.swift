import AppKit
import CoreGraphics
import Foundation
import NachtlichtCore
import NachtlichtPlatform
import Observation
import os

private let log = Logger(subsystem: "io.github.skomp.nachtlicht", category: "AppModel")

@MainActor @Observable
public final class AppModel {
    public internal(set) var state: AppState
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
    /// True when the config file was unusable at launch and the app started with defaults. Observable.
    public private(set) var configRecovered = false
    public private(set) var configBackupWritten = false
    /// True when the emergency reset runs on the default combo instead of the bound one.
    public private(set) var emergencyFellBack = false
    /// The subset of `shortcutFailures` whose combo the emergency reset holds. Observable.
    public private(set) var shortcutConflicts: Set<ShortcutAction> = []
    /// True when the emergency hotkey is registered (false when none was attempted, e.g. in tests).
    public var hotKeyRegistered: Bool { hotKeyAttempted && !shortcutFailures.contains(.emergencyReset) }

    /// The outcome of one hotkey registration.
    struct ShortcutRegistration: Equatable {
        var failed: Set<ShortcutAction>
        var emergencyFellBack: Bool
        var conflictsWithEmergency: Set<ShortcutAction> = []
    }

    /// Registers the given bindings (replacing all earlier ones). `makeLive` sets it; nil in tests.
    @ObservationIgnored var shortcutRegistrar: (([ShortcutAction: KeyCombo]) -> ShortcutRegistration)?
    /// True while a shortcut recorder is recording: only the emergency reset stays registered.
    @ObservationIgnored private var shortcutsSuspended = false
    /// The online displays, refreshed at init, `start()` and after a display change. Observable.
    public private(set) var onlineDisplays: [DisplayInfo]
    /// The display that holds the menu bar. `makeLive` sets it; tests never look at NSScreen.
    @ObservationIgnored var menuBarDisplayID: () -> CGDirectDisplayID? = { nil }
    /// False until `start()`: events before it (the frontmost-app observer reports inside its init)
    /// only update the state.
    @ObservationIgnored private(set) var started = false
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

    // MARK: Extended controllers (ExtendedControllers.swift)

    /// nil in the standard build: no ambient UI and no sensor polling.
    @ObservationIgnored let ambient: AmbientLightSource?
    /// nil in the standard build: no flicker mode and no backlight watching.
    @ObservationIgnored let backlight: BacklightControl?
    /// nil in the standard build, and in the Extended build it may be unavailable (helper not installed).
    @ObservationIgnored let magSafeLED: MagSafeLEDControl?
    /// The LED value last sent to the helper; nil before the first apply.
    @ObservationIgnored var lastSentMagSafeLEDOff: Bool?
    /// Arms the ambient, fade, settle and polling timers. Tests replace it before `start()`.
    @ObservationIgnored var scheduler: any TimerScheduler = DispatchTimerScheduler()
    /// The last finite sensor reading, for the readout. Observable.
    public internal(set) var lastLux: Double?
    /// True while the backlight is pinned or fading towards the pin. Observable.
    public internal(set) var pinActive = false
    @ObservationIgnored var ambientFilter = AmbientFilter()
    @ObservationIgnored var ambientTimer: (any ScheduledTimer)?
    @ObservationIgnored var pinPhase: PinPhase = .idle
    @ObservationIgnored var pinner = BacklightPinner(target: FlickerSettings.defaultBacklightLevel)
    @ObservationIgnored var backlightFadeSteps: [Double] = []
    @ObservationIgnored var backlightFadeIndex = 0
    /// The level of the last fade step, and whether that set succeeded.
    @ObservationIgnored var lastFadeSet: (level: Double, ok: Bool)?
    @ObservationIgnored var backlightFadeTimer: (any ScheduledTimer)?
    @ObservationIgnored var settleTimer: (any ScheduledTimer)?
    @ObservationIgnored var backlightPollTimer: (any ScheduledTimer)?
    /// Ends the Schedule settings preview `previewDuration` after the last slider change.
    @ObservationIgnored var previewTimer: (any ScheduledTimer)?
    var previewTimerArmed: Bool { previewTimer != nil }
    /// When the running preview ends by itself, for the Schedule tab's countdown; nil without a preview.
    public private(set) var previewEndsAt: Date?
    /// True while `startObservingChanges` is in force.
    @ObservationIgnored var observingBacklight = false
    /// True from a sleep event until the delayed re-apply after wake: the backlight is not watched.
    @ObservationIgnored var backlightAsleep = false
    /// True from a sleep event until wake or session activation: the ambient sensor is not polled.
    /// Independent of the backlight provider.
    @ObservationIgnored var displaysAsleep = false
    /// Set by `prepareForExit`: nothing pins again while the process ends.
    @ObservationIgnored var isExiting = false

    /// `from` holds every key of `to` it started with; a key missing from `from` shows its target at once.
    private struct Animation {
        var from: [DisplayKey: ChannelGains]
        var to: [DisplayKey: ChannelGains]
        var startTime: TimeInterval
    }

    private enum StatusCase { case disabled, exception, manual, override, earlyStart, automatic }

    /// `immediate`: cancel any jump and show the target. `animated`: jump to the target.
    /// `evaluate`: jump if the status case changed, else like `followAnimation`.
    /// `followAnimation`: retarget a running jump, else show the target.
    enum ApplyMode { case immediate, animated, evaluate, followAnimation }

    /// Applies nothing and installs no hooks: call `start()` once the emergency hotkey is in place.
    public init(
        store: ConfigStore,
        output: DisplayOutput,
        clock: @escaping () -> Date = Date.init,
        calendar: Calendar = .current,
        startDisabled: Bool,
        animationDuration: TimeInterval = 0.6,
        ambient: AmbientLightSource? = nil,
        backlight: BacklightControl? = nil,
        magSafeLED: MagSafeLEDControl? = nil
    ) {
        self.magSafeLED = magSafeLED
        self.store = store
        self.output = output
        self.clock = clock
        self.calendar = calendar
        self.ambient = ambient
        self.backlight = backlight
        self.animationDuration = max(animationDuration, 0)
        let loaded = store.load()
        configRecovered = loaded.recovered
        configBackupWritten = loaded.backupWritten
        if loaded.recovered {
            log.error("Config was unusable; started with defaults (backup written: \(loaded.backupWritten))")
        }
        let now = clock()
        var initial = AppState(config: loaded.config)
        if startDisabled {
            initial.reduce(.disable(.indefinitely), now: now, calendar: calendar)
        }
        state = initial
        lastEvaluated = now
        onlineDisplays = output.displays
        if startDisabled { flushPendingSave(force: true) }
    }

    isolated deinit {
        timer?.cancel()
        frameTimer?.cancel()
        wakeReapply?.cancel()
        ambientTimer?.cancel()
        backlightFadeTimer?.cancel()
        settleTimer?.cancel()
        backlightPollTimer?.cancel()
        if observingBacklight { backlight?.stopObservingChanges() }
    }

    /// The status at the injected clock, for the popover.
    public var status: AppStatus {
        _ = lastEvaluated  // observe timer refreshes explicitly
        return state.status(at: clock(), calendar: calendar)
    }

    /// The schedule phase that is "now" (inside a fade, the phase faded into), for the Schedule tabs.
    public var nowProfile: ProfileKind {
        _ = lastEvaluated  // observe timer refreshes explicitly
        return state.nowProfile(at: clock(), calendar: calendar)
    }

    /// The hand-made look "Use current settings" would copy, or nil when there is none.
    public var keepableAdjustment: DisplayAdjustment? {
        _ = lastEvaluated  // observe timer refreshes explicitly
        return state.keepableAdjustment(at: clock(), calendar: calendar)
    }

    /// Whether the app is disabled at the injected clock, for the popover and the menu bar icon.
    public var isDisabledNow: Bool {
        _ = lastEvaluated  // observe timer refreshes explicitly
        return state.isDisabled(at: clock())
    }

    /// The values for the sliders: the effective adjustment (during a fade, the interpolated schedule
    /// value). While disabled: the values that would apply if enabled. With sync off: the selected
    /// display's adjustment, ignoring disabled, an exception app and exclusion, which is the value its
    /// slider edits start from.
    public var displayedAdjustment: DisplayAdjustment {
        _ = lastEvaluated  // observe timer refreshes explicitly
        var enabled = state
        enabled.config.disabledUntil = nil
        enabled.config.disabledIndefinitely = false
        if !state.config.syncDisplays, let key = state.selectedDisplay {
            enabled.frontmostBundleID = nil
            enabled.config.displays[key]?.excluded = false
            if let a = enabled.effectiveAdjustment(for: key, at: clock(), calendar: calendar) { return a }
        }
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
        refreshOnlineDisplays()
        refreshMagSafeLEDAvailability()  // the launch ping
        applyAndSchedule(now: clock(), mode: .immediate)
    }

    /// An `.evaluate` this much later than the timer's date is treated as immediate: after sleep the
    /// wall-clock timer can fire before `didWake`, and the gains on screen may be stale.
    static let lateEvaluationTolerance: TimeInterval = 5

    /// Hides the recovery notice.
    public func dismissRecoveryNotice() { configRecovered = false }

    /// How long the Schedule settings preview stays after the last slider change.
    static let previewDuration: TimeInterval = 6

    /// Shows `kind`'s look on screen and (re)starts the countdown that ends the preview.
    public func previewProfile(_ kind: ProfileKind) {
        send(.startPreview(kind))
        previewTimer?.cancel()
        previewEndsAt = clock().addingTimeInterval(Self.previewDuration)
        previewTimer = scheduler.schedule(after: Self.previewDuration, repeating: nil) { [weak self] in
            self?.endPreview()
        }
    }

    /// Ends the preview at once. Does nothing when no preview is on.
    public func endPreview() {
        cancelPreviewTimer()
        guard state.preview != nil else { return }
        send(.endPreview)
    }

    /// After a Schedule slider edit: a profile on screen changes live (any preview ends); any other
    /// profile is previewed. A manual adjustment, a disable or an exception app means no profile is
    /// on screen, so the edit is previewed and the screen goes back to them afterwards.
    public func editedProfileLook(_ kind: ProfileKind) {
        if profilesOnScreen(status).contains(kind) {
            endPreview()
        } else {
            previewProfile(kind)
        }
    }

    func cancelPreviewTimer() {
        previewTimer?.cancel()
        previewTimer = nil
        previewEndsAt = nil
    }

    public func send(_ event: AppEvent) {
        let now = clock()
        let before = state
        normalizeSelection()  // slider and step edits go to an online display
        rememberBeforeEdit(event, now: now)
        state.reduce(event, now: now, calendar: calendar)
        normalizeSelection()  // a `selectDisplay` naming an offline display falls back
        if state.config.shortcuts != before.config.shortcuts { registerShortcuts() }
        switch event {
        case .emergencyReset:
            cancelPreviewTimer()  // the reduce already cleared the preview
            endPinImmediately()  // one set back to the user's level, no fade; before the apply re-evaluates the pin
            cancelAnimation()  // before restoreAll, so that no later frame tints the screen again
            applyAndSchedule(now: now, mode: .immediate)
            output.restoreAll()  // unconditional: restores ColorSync (and hides overlays) even if already disabled
            shownPlan = nil
            flushPendingSave(force: true)
            return
        case .enable, .disable, .resumeSchedule, .setAutomatic, .stepWarmer, .stepCooler, .stepBrighter,
            .stepDimmer, .toggleDeepRed, .startNextPhase:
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
        case .setProfile:
            // A slider drag must never cut a running jump short (a preview fading in, or the fade back
            // after one): retarget it. Without a running jump this applies at once, like `.immediate`.
            applyAndSchedule(now: now, mode: .followAnimation)
        case .setKelvin, .setBrightness, .setDeepRed, .setSafetyFloor, .setBedtime, .setWake,
            .setLocation, .setOverrideExpiry, .setSyncDisplays, .setDisplayExcluded,
            .setDisplayRenderer, .rememberDisplay, .forgetDisplay, .addException, .removeException,
            .setAmbientLimits, .setAmbientSensitivity:
            applyAndSchedule(now: now, mode: .immediate)
        case .saveCurrentToProfile:
            // The display that supplied the look keeps it; displays following the schedule may jump to
            // the saved phase values (spec 2026-12-07-schedule-tabs): animate, never flash.
            applyAndSchedule(now: now, mode: .animated)
        case .setAmbientEnabled, .ambientFactorChanged:
            // A jump from the gains on screen: a running jump or schedule fade is replaced from its current
            // frame, so nothing is cut short visibly.
            applyAndSchedule(now: now, mode: .animated)
        case .setMagSafeLEDOff:
            // The screen look does not change; never cut a running jump short.
            applyAndSchedule(now: now, mode: .followAnimation)
        case .setFlickerEnabled, .setFlickerLevel, .backlightRestoreLevel, .backlightCompensationChanged:
            // The backlight controller fades and compensates; the gamma is re-applied without cutting a jump.
            applyAndSchedule(now: now, mode: .followAnimation)
        case .startPreview, .endPreview:
            // Entering, switching or leaving a preview is a jump; a repeated start for the same profile
            // changes no gains beyond the edit `.setProfile` already applied.
            applyAndSchedule(now: now, mode: state.preview != before.preview ? .animated : .followAnimation)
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
        case .startNextPhase: .startNextPhase
        }
    }

    /// Handles a pressed global shortcut.
    func handleShortcut(_ action: ShortcutAction) {
        send(Self.event(for: action, disabledNow: state.isDisabled(at: clock())))
    }

    /// Registers `config.shortcuts` through `shortcutRegistrar` and records the outcome. No-op without one.
    /// While suspended, only the emergency reset is registered; failures of the others stay as they were.
    func registerShortcuts() {
        guard let registrar = shortcutRegistrar else { return }
        let bindings = shortcutsSuspended
            ? state.config.shortcuts.filter { $0.key == .emergencyReset } : state.config.shortcuts
        let result = registrar(bindings)
        let failed = shortcutsSuspended
            ? shortcutFailures.subtracting([.emergencyReset]).union(result.failed.intersection([.emergencyReset]))
            : result.failed
        // While suspended only the reset is attempted, and it never conflicts with itself: keep the rest.
        let conflicts = shortcutsSuspended ? shortcutConflicts : result.conflictsWithEmergency
        if !hotKeyAttempted { hotKeyAttempted = true }
        if shortcutFailures != failed { shortcutFailures = failed }
        if shortcutConflicts != conflicts { shortcutConflicts = conflicts }
        if emergencyFellBack != result.emergencyFellBack { emergencyFellBack = result.emergencyFellBack }
    }

    /// A registered Carbon hotkey takes its combo before the recorder's key monitor sees it. While a
    /// recorder records, every hotkey but the emergency reset is unregistered. Idempotent.
    func beginShortcutRecording() {
        guard !shortcutsSuspended else { return }
        shortcutsSuspended = true
        registerShortcuts()
    }

    /// Restores all hotkeys after a commit or a cancel. Idempotent.
    func endShortcutRecording() {
        guard shortcutsSuspended else { return }
        shortcutsSuspended = false
        registerShortcuts()
    }

    /// Re-applies after a system event. Never animated: the screen may be untinted right now.
    /// Idempotent: repeated events re-arm the same single timer and keep at most one wake re-apply.
    public func handle(_ event: SystemEvent) {
        switch event {
        case .sleep:
            // A re-apply still pending from an earlier wake must not run (and resume the pin) while asleep.
            wakeReapply?.cancel()
            wakeReapply = nil
            pauseBacklightForSleep()  // nothing else: the gains stay as they are
            displaysAsleep = true
            updateAmbientTimer()
            return
        case .displaysChanged:
            output.reloadDisplays()
            refreshOnlineDisplays()
            rememberDisplays()
        case .wake, .sessionActive:
            output.invalidate()
            displaysAsleep = false
        case .clockChanged: break
        }
        reevaluateNow()
        if case .wake = event { scheduleWakeReapply() }
    }

    /// Restores default settings and applies them. The runtime state (frontmost app, selected display)
    /// is kept: it describes the machine, not the settings.
    public func resetAllSettings() {
        let shortcutsBefore = state.config.shortcuts
        var config = NachtlichtConfig.defaults
        // The user's backlight level is machine state too: the pin ends with a fade back to it.
        config.flicker.restoreLevel = state.config.flicker.restoreLevel
        cancelPreviewTimer()  // the new state has no preview
        state = AppState(
            config: config, frontmostBundleID: state.frontmostBundleID, selectedDisplay: state.selectedDisplay,
            backlightCompensation: state.backlightCompensation)
        normalizeSelection()
        if state.config.shortcuts != shortcutsBefore { registerShortcuts() }
        applyAndSchedule(now: clock(), mode: .immediate)
        flushPendingSave(force: true)
    }

    // MARK: Live wiring

    @MainActor public static let live = AppModel.makeLive()

    /// Order matters: the emergency hotkey is registered before the first adjustment is applied.
    /// The Extended app passes its providers; it must create at most one `DisplayServicesBacklight`.
    @MainActor
    public static func makeLive(
        ambient: AmbientLightSource? = nil, backlight: BacklightControl? = nil, magSafeLED: MagSafeLEDControl? = nil
    ) -> AppModel {
        let shift = Lifecycle.isShiftHeldNow
        // With every display on gamma, RoutedOutput only forwards to the gamma output and creates no window.
        let output = RoutedOutput(gamma: GammaTableOutput(), overlay: OverlayOutput())
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Nachtlicht")
        let model = AppModel(
            store: ConfigStore(directory: directory), output: output,
            calendar: .autoupdatingCurrent, startDisabled: shift, ambient: ambient, backlight: backlight,
            magSafeLED: magSafeLED)
        model.menuBarDisplayID = { DisplayRegistry.menuBarDisplayID() }
        let center = HotKeyCenter { [weak model] action in model?.handleShortcut(action) }
        // The registrar owns the centre for the app's lifetime; the centre holds the model weakly.
        model.shortcutRegistrar = { bindings in
            center.register(bindings)  // the emergency reset first
            return ShortcutRegistration(
                failed: center.failed, emergencyFellBack: center.emergencyFellBack,
                conflictsWithEmergency: center.conflictsWithEmergency)
        }
        model.registerShortcuts()
        // Quit restores the backlight at once and saves the cleared restore level before exit.
        Lifecycle.installTerminationRestore(output) { [weak model] in model?.prepareForExit() }
        model.terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak model] _ in
            MainActor.assumeIsolated { model?.prepareForExit() }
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

    /// Ruling M3-12: an online display that is not remembered yet is remembered (with its live name)
    /// just before an event edits its settings, so the entry is never named by its key. Start still
    /// remembers nothing (M3-9).
    private func rememberBeforeEdit(_ event: AppEvent, now: Date) {
        let key: DisplayKey?
        switch event {
        case .setDisplayRenderer(let k, _), .setDisplayExcluded(let k, _):
            key = k
        case .setKelvin, .setBrightness, .setDeepRed, .stepWarmer, .stepCooler, .stepBrighter, .stepDimmer,
            .toggleDeepRed, .setMagSafeLEDOff:
            key = state.config.syncDisplays ? nil : state.selectedDisplay  // per-display override
        default:
            key = nil
        }
        guard let key, state.config.displays[key] == nil,
            let info = onlineDisplays.first(where: { $0.key == key })
        else { return }
        state.reduce(.rememberDisplay(key, name: info.name), now: now, calendar: calendar)
    }

    private func refreshOnlineDisplays() {
        let displays = output.displays
        if onlineDisplays != displays { onlineDisplays = displays }
        normalizeSelection()
    }

    /// Keeps `selectedDisplay` on an online display: the menu bar display by default, else the first.
    private func normalizeSelection() {
        let resolved = resolvedDisplaySelection(selected: state.selectedDisplay, online: onlineDisplays.map(\.key)) {
            [onlineDisplays, menuBarDisplayID] in
            guard let id = menuBarDisplayID() else { return nil }
            return onlineDisplays.first { $0.id == id }?.key
        }
        if state.selectedDisplay != resolved { state.selectedDisplay = resolved }
    }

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
        resumeBacklightAfterSleep()  // after the system's own wake glide, which overrides a set
    }

    private func applyAndSchedule(now: Date, mode: ApplyMode) {
        guard started else { return }
        applyGains(now: now, mode: mode)
        armEvaluationTimer(now: now)
        updateExtendedControllers(now: now)  // the pin rule after every apply
    }

    /// Shows the plan for `now` in `mode`. Arms no timer.
    func applyGains(now: Date, mode: ApplyMode) {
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
        case .earlyStart: .earlyStart
        case .automatic: .automatic
        }
    }

    /// Never before `start()`: the frontmost observer reports inside its init, and a reduce that clears an
    /// expired disable or override must not rewrite an M2 file as v3 at launch (I-1). The change stays in
    /// memory and is saved with the first change after start.
    func scheduleSave() {
        guard started else { return }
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

/// The display the popover edits: `selected` while it is online, else the menu bar display, else the
/// first online display; nil when none is online. `menuBar` is only asked when needed.
func resolvedDisplaySelection(
    selected: DisplayKey?, online: [DisplayKey], menuBar: () -> DisplayKey?
) -> DisplayKey? {
    if let selected, online.contains(selected) { return selected }
    if let m = menuBar(), online.contains(m) { return m }
    return online.first
}
