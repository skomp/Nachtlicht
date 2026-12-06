import Foundation
import NachtlichtCore
import NachtlichtPlatform
import Testing

@testable import NachtlichtUI

/// Returns scripted lux values, one per read; the last one repeats.
@MainActor
final class FakeAmbient: AmbientLightSource {
    var script: [Double?]
    var reads = 0
    init(_ script: [Double?]) { self.script = script }
    func readLux() -> Double? {
        defer { reads += 1 }
        guard !script.isEmpty else { return nil }
        return script[min(reads, script.count - 1)]
    }
}

/// Records sets and returns a scripted level. Like the real backlight, a set notifies while observed.
@MainActor
final class FakeBacklight: BacklightControl {
    var current: Double?
    var sets: [Double] = []
    let notifies: Bool
    var setSucceeds = true
    /// Like the real provider with the built-in display offline: unreadable, and sets fail.
    var offline = false
    private(set) var handler: (@MainActor (Double?) -> Void)?
    private(set) var startCalls = 0
    private(set) var stopCalls = 0
    var observing: Bool { handler != nil }

    init(level: Double?, notifies: Bool = true) {
        current = level
        self.notifies = notifies
    }

    func level() -> Double? { offline ? nil : current }

    func setLevel(_ value: Double) -> Bool {
        sets.append(value)
        guard setSucceeds, !offline else { return false }
        current = value
        handler?(value)
        return true
    }

    func startObservingChanges(_ handler: @escaping @MainActor (Double?) -> Void) -> Bool {
        startCalls += 1
        guard notifies else { return false }
        self.handler = handler
        return true
    }

    func stopObservingChanges() {
        stopCalls += 1
        handler = nil
    }

    /// A change made outside the app (a key press or auto-brightness), with its notification, which
    /// carries the new level like the real one.
    func simulate(_ level: Double) {
        current = level
        handler?(level)
    }

    /// A notification whose payload differs from what `level()` reads now (mid-glide), or has none.
    func notify(payload: Double?, levelNow: Double?) {
        current = levelNow
        handler?(payload)
    }
}

@MainActor
final class FakeTimer: ScheduledTimer {
    var fireDate: Date
    let interval: TimeInterval?
    let action: @MainActor () -> Void
    var cancelled = false
    init(fireDate: Date, interval: TimeInterval?, action: @escaping @MainActor () -> Void) {
        self.fireDate = fireDate
        self.interval = interval
        self.action = action
    }
    func cancel() { cancelled = true }
}

/// Manual time: `advance` moves the shared clock and fires due timers in order.
@MainActor
final class FakeScheduler: TimerScheduler {
    let clock: Box<Date>
    private(set) var timers: [FakeTimer] = []
    init(clock: Box<Date>) { self.clock = clock }

    var active: [FakeTimer] { timers.filter { !$0.cancelled } }
    var activeRepeating: [FakeTimer] { active.filter { $0.interval != nil } }

    func schedule(
        after delay: TimeInterval, repeating interval: TimeInterval?, _ action: @escaping @MainActor () -> Void
    ) -> any ScheduledTimer {
        let t = FakeTimer(fireDate: clock.value.addingTimeInterval(delay), interval: interval, action: action)
        timers.append(t)
        return t
    }

    func advance(by dt: TimeInterval) {
        let end = clock.value.addingTimeInterval(dt)
        while let next = active.filter({ $0.fireDate <= end }).min(by: { $0.fireDate < $1.fireDate }) {
            clock.value = max(clock.value, next.fireDate)
            if let i = next.interval { next.fireDate = next.fireDate.addingTimeInterval(i) } else { next.cancelled = true }
            next.action()
        }
        clock.value = end
    }
}

@MainActor
struct ExtendedControllerTests {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    static let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!
    static let photoshop = AppException(bundleID: "com.adobe.Photoshop", name: "Photoshop")

    struct Rig {
        let model: AppModel
        let out: FakeOutput
        let backlight: FakeBacklight?
        let ambient: FakeAmbient?
        let scheduler: FakeScheduler
        let store: ConfigStore
        let clock: Box<Date>
    }

    /// Manual mode at 2740 K and brightness 0.63; display "A" is built in, "B" external.
    func rig(
        level: Double? = 0.577, notifies: Bool = true, withBacklight: Bool = true, lux: [Double?]? = nil,
        startDisabled: Bool = false, animationDuration: TimeInterval = 0, start: Bool = true,
        _ edit: (inout NachtlichtConfig) -> Void = { _ in }
    ) throws -> Rig {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nachtlicht-ext-\(UUID().uuidString)")
        TempDirs.shared.add(dir)
        let store = ConfigStore(directory: dir)
        var config = NachtlichtConfig.defaults
        config.automatic = false
        config.manual = DisplayAdjustment(kelvin: 2740, deepRed: 0, brightness: 0.63)
        edit(&config)
        try store.save(config)
        let out = FakeOutput()
        out.displays.append(DisplayInfo(key: "B", id: 2, name: "Fake B", isBuiltIn: false, gammaCapable: true))
        let clock = Box(Self.noon)
        let backlight = withBacklight ? FakeBacklight(level: level, notifies: notifies) : nil
        let ambient = lux.map { FakeAmbient($0) }
        let model = AppModel(
            store: store, output: out, clock: { clock.value }, calendar: Self.calendar, startDisabled: startDisabled,
            animationDuration: animationDuration, ambient: ambient, backlight: backlight)
        let scheduler = FakeScheduler(clock: clock)
        model.scheduler = scheduler
        if start { model.start() }
        return Rig(
            model: model, out: out, backlight: backlight, ambient: ambient, scheduler: scheduler, store: store,
            clock: clock)
    }

    /// Flicker on at 0.85, the user's level 0.577, the start fade finished.
    func pinnedRig(
        level: Double = 0.577, notifies: Bool = true, _ edit: (inout NachtlichtConfig) -> Void = { _ in }
    ) throws -> Rig {
        let r = try rig(level: level, notifies: notifies) {
            $0.flicker.enabled = true
            $0.flicker.backlightLevel = 0.85
            edit(&$0)
        }
        r.scheduler.advance(by: 1.1)
        #expect(r.model.pinActive)
        #expect(r.backlight?.current == 0.85)
        return r
    }

    // MARK: Providers and timers

    @Test func nilProvidersRunNoPolling() throws {
        let r = try rig(withBacklight: false) {
            $0.ambient.enabled = true
            $0.flicker.enabled = true
        }
        #expect(!r.model.hasAmbient)
        #expect(!r.model.hasBacklight)
        #expect(r.scheduler.timers.isEmpty)
        r.model.send(.setFlickerLevel(0.74))
        r.model.send(.setAmbientEnabled(true))
        #expect(r.scheduler.timers.isEmpty)
        #expect(!r.model.pinActive)
        #expect(r.model.state.backlightCompensation == nil)
    }

    @Test func nilProvidersKeepLeftoverRestoreLevel() throws {
        let r = try rig(withBacklight: false) { $0.flicker.restoreLevel = 0.62 }
        r.model.flushPendingSave()
        #expect(r.model.state.config.flicker.restoreLevel == 0.62)
        #expect(r.store.load().config.flicker.restoreLevel == 0.62)
    }

    @Test func backlightPollsOnlyWithoutNotification() throws {
        let notified = try pinnedRig(notifies: true)
        #expect(notified.scheduler.activeRepeating.isEmpty)
        #expect(notified.backlight?.observing == true)

        let polled = try pinnedRig(notifies: false)
        let repeating = polled.scheduler.activeRepeating
        #expect(repeating.count == 1)
        #expect(repeating.first?.interval == 1.0)
        // The poll feeds the pinner: drift is re-pinned once it settles.
        let before = polled.backlight!.sets.count
        polled.backlight!.current = 0.853
        polled.scheduler.advance(by: 2.05)
        #expect(Array(polled.backlight!.sets.dropFirst(before)) == [0.85])
    }

    @Test func notificationTriggersSettleCheck() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        b.simulate(0.853)  // auto-brightness drift, below the key threshold
        #expect(b.sets.count == before)
        #expect(r.scheduler.active.count == 1)  // the one-shot settle check
        #expect(r.scheduler.active.first?.interval == nil)
        r.scheduler.advance(by: BacklightPinner.settleTime + 0.06)
        #expect(Array(b.sets.dropFirst(before)) == [0.85])
        r.scheduler.advance(by: 5)
        #expect(Array(b.sets.dropFirst(before)) == [0.85])
        #expect(r.scheduler.active.isEmpty)  // stable: nothing runs
    }

    @Test func settleCheckIsRearmedByEveryNotification() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        for i in 1...10 {  // drift continues for 0.3 s
            b.simulate(0.85 + 0.0031 * Double(i))
            r.scheduler.advance(by: 0.03)
        }
        #expect(b.sets.count == before)
        #expect(r.scheduler.active.count == 1)
        r.scheduler.advance(by: 0.3)
        #expect(b.sets.count == before)  // not yet settled
        r.scheduler.advance(by: 0.3)
        #expect(Array(b.sets.dropFirst(before)) == [0.85])
    }

    // MARK: Ambient

    @Test func ambientTimerOnlyWhileEnabled() throws {
        let r = try rig(lux: [37])
        #expect(r.model.hasAmbient)
        #expect(r.scheduler.active.isEmpty)
        r.model.send(.setAmbientEnabled(true))
        #expect(r.scheduler.activeRepeating.count == 1)
        #expect(r.scheduler.activeRepeating.first?.interval == 1.5)
        r.scheduler.advance(by: 1.6)
        #expect(r.ambient?.reads == 1)
        #expect(r.model.lastLux == 37)
        r.model.send(.setAmbientEnabled(false))
        #expect(r.scheduler.active.isEmpty)
        r.scheduler.advance(by: 10)
        #expect(r.ambient?.reads == 1)
    }

    @Test func ambientTimerNotBeforeStart() throws {
        let r = try rig(lux: [37], start: false) { $0.ambient.enabled = true }
        #expect(r.scheduler.active.isEmpty)
        r.model.start()
        #expect(r.scheduler.activeRepeating.count == 1)
    }

    @Test func ambientPausesWhileAsleep() throws {
        let r = try rig(lux: [37, 37, 37]) { $0.ambient.enabled = true }
        #expect(r.scheduler.activeRepeating.count == 1)
        r.model.handle(.sleep)
        #expect(r.scheduler.activeRepeating.isEmpty)
        r.scheduler.advance(by: 10)
        #expect(r.ambient?.reads == 0)
        r.model.handle(.wake)
        #expect(r.scheduler.activeRepeating.count == 1)
        r.scheduler.advance(by: 1.6)
        #expect(r.ambient?.reads == 1)
    }

    @Test func ambientPausesWhileDisabled() throws {
        let r = try rig(lux: [37]) { $0.ambient.enabled = true }
        #expect(r.scheduler.activeRepeating.count == 1)
        r.model.send(.disable(.indefinitely))
        #expect(r.scheduler.activeRepeating.isEmpty)
        r.model.send(.enable)
        #expect(r.scheduler.activeRepeating.count == 1)
    }

    @Test func ambientResumesWhenTimedDisableExpires() throws {
        let r = try rig(lux: [37]) { $0.ambient.enabled = true }
        r.model.send(.disable(.minutes(15)))
        #expect(r.scheduler.activeRepeating.isEmpty)
        // The evaluation timer is a real DispatchSource: assert its date, then do what it does at expiry.
        let expiry = r.clock.value.addingTimeInterval(15 * 60)
        #expect(r.model.scheduledEvaluation == expiry)
        r.clock.value = expiry.addingTimeInterval(1)
        r.model.send(.evaluate)
        #expect(r.scheduler.activeRepeating.count == 1)
    }

    @Test func ambientPausesWithoutBacklight() throws {
        let r = try rig(withBacklight: false, lux: [37]) { $0.ambient.enabled = true }
        #expect(r.scheduler.activeRepeating.count == 1)
        r.model.handle(.sleep)
        #expect(r.scheduler.activeRepeating.isEmpty)
        r.model.handle(.sessionActive)
        #expect(r.scheduler.activeRepeating.count == 1)
    }

    @Test func ambientChangeAnimates() throws {
        let r = try rig(lux: [2.3], animationDuration: 0.6) { $0.ambient.enabled = true }
        #expect(!r.model.isAnimating)
        r.scheduler.advance(by: 1.5)
        let expected = ambientFactor(lux: 2.3, limits: r.model.state.config.ambient)
        #expect(abs(r.model.state.ambientFactor - expected) < 1e-9)
        #expect(r.model.isAnimating)
    }

    // MARK: Pin start and end

    @Test func pinStartsSavesRestoreLevelAndFades() throws {
        let r = try rig {
            $0.flicker.enabled = true
            $0.flicker.backlightLevel = 0.85
        }
        let b = r.backlight!
        // Saved before the first set.
        #expect(b.sets.isEmpty)
        #expect(r.store.load().config.flicker.restoreLevel == 0.577)
        var steps = 0
        while r.scheduler.active.contains(where: { $0.interval != nil }), steps < 100 {
            r.scheduler.advance(by: 1.0 / 30)
            steps += 1
            guard let level = b.sets.last else { continue }
            let c = try #require(r.model.state.backlightCompensation)
            #expect(c.display == "A")
            #expect(abs(c.factor - min(1, 0.577 / level)) < 1e-9)
            // Applied at once: the plan on screen carries this step's compensation.
            #expect(r.out.plans.last?["A"] == r.model.state.effectiveGains(for: "A", at: r.clock.value, calendar: Self.calendar))
        }
        #expect(b.sets.count > 10)
        #expect(b.sets.last == 0.85)
        #expect(zip(b.sets, b.sets.dropFirst()).allSatisfy { $0 < $1 })
        let c = try #require(r.model.state.backlightCompensation)
        #expect(c.display == "A")
        #expect(abs(c.factor - 0.577 / 0.85) < 1e-9)
        #expect(r.model.pinActive)
        #expect(b.observing)
        // The external display is not compensated.
        let manual = r.model.state.config.manual
        #expect(r.out.plans.last?["B"] == gains(for: manual, floor: r.model.state.config.safetyFloor))
        #expect(r.store.load().config.flicker.restoreLevel == 0.577)
    }

    @Test func compensationNeverAboveOne() throws {
        let r = try rig(level: 0.93) {
            $0.flicker.enabled = true
            $0.flicker.backlightLevel = 0.71
        }
        r.scheduler.advance(by: 1.1)
        #expect(r.backlight?.current == 0.71)
        #expect(r.model.state.backlightCompensation?.factor == 1)
    }

    @Test func enablingFlickerPins() throws {
        let r = try rig { $0.flicker.backlightLevel = 0.85 }
        #expect(!r.model.pinActive)
        #expect(r.scheduler.active.isEmpty)
        r.model.send(.setFlickerEnabled(true))
        #expect(r.model.pinActive)
        r.scheduler.advance(by: 1.1)
        #expect(r.backlight?.current == 0.85)
    }

    @Test func disableEndsPinWithFade() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        r.model.send(.disable(.indefinitely))
        #expect(!b.observing)
        r.scheduler.advance(by: 1.1)
        let fade = Array(b.sets.dropFirst(before))
        #expect(fade.count > 10)
        #expect(fade.last == 0.577)
        #expect(zip(fade, fade.dropFirst()).allSatisfy { $0 > $1 })
        #expect(r.model.state.backlightCompensation == nil)
        #expect(r.model.state.config.flicker.restoreLevel == nil)
        r.model.flushPendingSave()
        #expect(r.store.load().config.flicker.restoreLevel == nil)
        #expect(!r.model.pinActive)
        #expect(r.scheduler.active.isEmpty)
    }

    @Test func fadeOutUpdatesCompensationAtEveryStep() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        r.model.send(.setFlickerEnabled(false))
        var checked = 0
        for _ in 0..<29 {
            r.scheduler.advance(by: 1.0 / 30)
            let level = try #require(b.sets.last)
            let c = try #require(r.model.state.backlightCompensation)
            #expect(abs(c.factor - min(1, 0.577 / level)) < 1e-9)
            checked += 1
        }
        #expect(checked == 29)
        r.scheduler.advance(by: 0.1)
        #expect(b.current == 0.577)
        #expect(r.model.state.backlightCompensation == nil)
    }

    @Test func emergencyResetRestoresBacklightImmediately() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        r.model.send(.emergencyReset)
        #expect(Array(b.sets.dropFirst(before)) == [0.577])
        #expect(r.model.state.config.flicker.restoreLevel == nil)
        #expect(r.store.load().config.flicker.restoreLevel == nil)
        #expect(r.model.state.backlightCompensation == nil)
        #expect(!b.observing)
        #expect(!r.model.pinActive)
        r.scheduler.advance(by: 5)
        #expect(Array(b.sets.dropFirst(before)) == [0.577])
    }

    @Test func emergencyResetDuringStartFadeWins() throws {
        let r = try rig {
            $0.flicker.enabled = true
            $0.flicker.backlightLevel = 0.85
        }
        let b = r.backlight!
        r.scheduler.advance(by: 0.35)
        #expect(!b.sets.isEmpty)
        let before = b.sets.count
        r.model.send(.emergencyReset)
        r.scheduler.advance(by: 5)
        #expect(Array(b.sets.dropFirst(before)) == [0.577])
        #expect(r.model.state.backlightCompensation == nil)
        #expect(r.store.load().config.flicker.restoreLevel == nil)
        #expect(r.scheduler.active.isEmpty)
    }

    @Test func disableDuringStartFadeReversesFromCurrentStep() throws {
        let r = try rig {
            $0.flicker.enabled = true
            $0.flicker.backlightLevel = 0.85
        }
        let b = r.backlight!
        r.scheduler.advance(by: 0.35)
        let reached = try #require(b.sets.last)
        #expect(reached > 0.577 && reached < 0.85)
        let before = b.sets.count
        r.model.send(.disable(.indefinitely))
        r.scheduler.advance(by: 1.5)
        let back = Array(b.sets.dropFirst(before))
        #expect(back.count > 10)
        #expect(back.allSatisfy { $0 <= reached + 1e-12 })
        #expect(back.last == 0.577)
        #expect(r.model.state.backlightCompensation == nil)
        #expect(r.model.state.config.flicker.restoreLevel == nil)
        #expect(!r.model.pinActive)
        #expect(r.scheduler.active.isEmpty)
        // Enabling again pins again from the user's level.
        r.model.send(.enable)
        r.scheduler.advance(by: 1.1)
        #expect(b.current == 0.85)
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
    }

    @Test func quitRestoresBacklightImmediatelyAndSaves() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        r.model.prepareForExit()
        #expect(Array(b.sets.dropFirst(before)) == [0.577])
        #expect(r.store.load().config.flicker.restoreLevel == nil)
        #expect(r.model.state.backlightCompensation == nil)
        #expect(!b.observing)
    }

    @Test func exceptionSuspendsPin() throws {
        let r = try pinnedRig { $0.exceptions = [Self.photoshop] }
        let b = r.backlight!
        let before = b.sets.count
        r.model.send(.frontmostAppChanged(Self.photoshop.bundleID))
        r.scheduler.advance(by: 1.1)
        #expect(b.sets.count > before + 10)
        #expect(b.current == 0.577)
        #expect(!r.model.pinActive)
        #expect(r.model.state.backlightCompensation == nil)
        #expect(r.model.state.config.flicker.restoreLevel == nil)
        r.model.send(.frontmostAppChanged("com.apple.Safari"))
        #expect(r.model.pinActive)
        #expect(r.store.load().config.flicker.restoreLevel == 0.577)
        r.scheduler.advance(by: 1.1)
        #expect(b.current == 0.85)
    }

    @Test func excludedBuiltInSuspendsPin() throws {
        let r = try pinnedRig()
        r.model.send(.setDisplayExcluded("A", true))
        r.scheduler.advance(by: 1.1)
        #expect(r.backlight?.current == 0.577)
        #expect(!r.model.pinActive)
    }

    /// Lid closed with an external display: the built-in display goes offline, the provider cannot read
    /// or set. The pin ends without a fade and the user's level stays saved.
    private func takeBuiltInOffline(_ r: Rig) {
        r.out.displays.removeAll { $0.key == "A" }
        r.backlight!.offline = true
        r.model.handle(.displaysChanged)
    }

    private func bringBuiltInBack(_ r: Rig) {
        r.out.displays.insert(
            DisplayInfo(key: "A", id: 1, name: "Fake A", isBuiltIn: true, gammaCapable: true), at: 0)
        r.backlight!.offline = false
        r.model.handle(.displaysChanged)
    }

    @Test func builtInOfflineSuspendsPin() throws {
        let r = try pinnedRig()
        takeBuiltInOffline(r)
        r.scheduler.advance(by: 1.1)
        #expect(!r.model.pinActive)
        #expect(r.model.state.backlightCompensation == nil)
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
        r.model.flushPendingSave()
        #expect(r.store.load().config.flicker.restoreLevel == 0.577)
        #expect(r.backlight?.current == 0.85)  // nothing could be set
        #expect(r.scheduler.active.isEmpty)
    }

    @Test func builtInBackWithFlickerOffRestoresLevel() throws {
        let r = try pinnedRig()
        takeBuiltInOffline(r)
        r.model.send(.setFlickerEnabled(false))
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
        let before = r.backlight!.sets.count
        bringBuiltInBack(r)
        #expect(Array(r.backlight!.sets.dropFirst(before)) == [0.577])
        #expect(r.backlight?.current == 0.577)
        #expect(r.model.state.config.flicker.restoreLevel == nil)
    }

    @Test func builtInBackWithFlickerOnKeepsRestoreLevel() throws {
        let r = try pinnedRig()
        takeBuiltInOffline(r)
        bringBuiltInBack(r)
        r.scheduler.advance(by: 1.1)
        #expect(r.model.pinActive)
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)  // not the pinned 0.85
        #expect(r.store.load().config.flicker.restoreLevel == 0.577)
        #expect(abs((r.model.state.backlightCompensation?.factor ?? 0) - 0.577 / 0.85) < 1e-9)
        // Ending the pin now returns to the user's level.
        r.model.send(.setFlickerEnabled(false))
        r.scheduler.advance(by: 1.1)
        #expect(r.backlight?.current == 0.577)
    }

    @Test func unreadableLevelAtPinEndKeepsRestoreLevel() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        b.current = nil  // momentarily unreadable
        let before = b.sets.count
        r.model.send(.disable(.indefinitely))
        r.scheduler.advance(by: 1.1)
        #expect(b.sets.count == before)  // no fade from a guessed level
        #expect(!r.model.pinActive)
        #expect(r.model.state.backlightCompensation == nil)
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
        b.current = 0.85
        r.model.send(.evaluate)  // the next apply restores the leftover
        #expect(Array(b.sets.dropFirst(before)) == [0.577])
        #expect(r.model.state.config.flicker.restoreLevel == nil)
    }

    @Test func pinDoesNotCaptureUnusableLevel() throws {
        for level in [0.0, -0.31, Double.nan] {
            let r = try rig(level: level) {
                $0.flicker.enabled = true
                $0.flicker.backlightLevel = 0.85
            }
            r.scheduler.advance(by: 1.1)
            #expect(!r.model.pinActive)
            #expect(r.model.state.config.flicker.restoreLevel == nil)
            #expect(r.backlight!.sets.isEmpty)
        }
    }

    @Test func levelChangeWhilePinnedFades() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        r.model.send(.setFlickerLevel(0.74))
        #expect(!b.observing)  // paused during the fade
        r.scheduler.advance(by: 1.1)
        #expect(b.sets.count > before + 10)
        #expect(b.current == 0.74)
        #expect(b.observing)
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
        #expect(abs((r.model.state.backlightCompensation?.factor ?? 0) - 0.577 / 0.74) < 1e-9)
    }

    @Test func fadeNotificationsDoNotFeedThePinner() throws {
        let r = try rig {
            $0.flicker.enabled = true
            $0.flicker.backlightLevel = 0.85
        }
        r.scheduler.advance(by: 1.1)
        let before = r.backlight!.sets.count
        r.scheduler.advance(by: 5)
        #expect(r.backlight!.sets.count == before)
        #expect(r.model.state.config.flicker.backlightLevel == 0.85)
    }

    /// Reset all settings turns flicker off; the saved user level must survive it so the pin can fade back.
    @Test func resetAllSettingsWhilePinnedFadesBack() throws {
        let r = try pinnedRig()
        r.model.resetAllSettings()
        r.scheduler.advance(by: 1.1)
        #expect(r.backlight?.current == 0.577)
        #expect(!r.model.pinActive)
        #expect(r.model.state.backlightCompensation == nil)
        r.model.flushPendingSave()
        #expect(r.store.load().config == .defaults)
    }

    @Test func levelChangeDuringStartFadeRetargets() throws {
        let r = try rig {
            $0.flicker.enabled = true
            $0.flicker.backlightLevel = 0.85
        }
        r.scheduler.advance(by: 0.35)
        r.model.send(.setFlickerLevel(0.74))
        r.scheduler.advance(by: 1.1)
        #expect(r.backlight?.current == 0.74)
        #expect(r.model.pinActive)
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
        #expect(abs((r.model.state.backlightCompensation?.factor ?? 0) - 0.577 / 0.74) < 1e-9)
    }

    @Test func nothingPinsAfterQuit() throws {
        let r = try pinnedRig()
        r.model.prepareForExit()
        let sets = r.backlight!.sets.count
        r.model.send(.setFlickerLevel(0.74))
        r.scheduler.advance(by: 2)
        #expect(r.backlight!.sets.count == sets)
        #expect(!r.model.pinActive)
    }

    // MARK: Keys

    @Test func keyAdoptionSavesLevel() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        b.simulate(0.79)  // a key press, after its glide
        r.scheduler.advance(by: BacklightPinner.settleTime + 0.06)
        #expect(b.sets.count == before)  // never fought
        #expect(r.model.state.config.flicker.backlightLevel == 0.79)
        #expect(r.store.load().config.flicker.backlightLevel == 0.79)
        #expect(r.model.pinActive)
        #expect(b.observing)
    }

    @Test func adoptKeepsCompensation() throws {
        let r = try pinnedRig()
        let cBefore = try #require(r.model.state.backlightCompensation?.factor)
        r.backlight!.simulate(0.79)
        r.scheduler.advance(by: BacklightPinner.settleTime + 0.06)
        let saved = r.store.load().config.flicker
        #expect(saved.backlightLevel == 0.79)
        #expect(abs((saved.restoreLevel ?? 0) - 0.577 * 0.79 / 0.85) < 1e-9)
        let c = try #require(r.model.state.backlightCompensation?.factor)
        #expect(abs(c - cBefore) < 1e-9)
        #expect(abs(c - 0.577 / 0.85) < 1e-9)
    }

    @Test func adoptClampsRestoreLevelAtOne() throws {
        let r = try pinnedRig(level: 0.96)  // the user's level is above the pin
        #expect(r.model.state.backlightCompensation?.factor == 1)
        r.backlight!.simulate(0.92)
        r.scheduler.advance(by: BacklightPinner.settleTime + 0.06)
        #expect(r.model.state.config.flicker.backlightLevel == 0.92)
        #expect(r.model.state.config.flicker.restoreLevel == 1)  // 0.96 · 0.92 / 0.85 clamped
        #expect(r.model.state.backlightCompensation?.factor == 1)
    }

    @Test func levelBelowRangeIsRepinnedNotAdopted() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        b.simulate(0.0625)  // the lowest key step, below FlickerSettings.levelRange
        r.scheduler.advance(by: BacklightPinner.settleTime + 0.06)
        #expect(Array(b.sets.dropFirst(before)) == [0.85])
        #expect(r.model.state.config.flicker.backlightLevel == 0.85)
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
        #expect(r.store.load().config.flicker.backlightLevel == 0.85)
    }

    // MARK: Notification payload (final review I3, ruling R8)

    @Test func keyAdoptedFromPayloadWhileLevelReadIsMidGlide() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        b.notify(payload: 0.7875, levelNow: 0.83)  // one key step down; the glide has just begun
        r.clock.value = r.clock.value.addingTimeInterval(0.4)
        b.current = 0.7875  // glide over, no further notification
        r.scheduler.advance(by: 1)
        #expect(b.sets.count == before)  // not fought
        #expect(r.model.state.config.flicker.backlightLevel == 0.7875)
        #expect(abs((r.model.state.config.flicker.restoreLevel ?? 0) - 0.577 * 0.7875 / 0.85) < 1e-9)
        r.scheduler.advance(by: 5)
        #expect(r.model.state.config.flicker.backlightLevel == 0.7875)
        #expect(b.sets.count == before)
        #expect(r.scheduler.active.isEmpty)
    }

    @Test func windowOpenedAtSettleCheckResolvesWithoutNotification() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        b.notify(payload: nil, levelNow: 0.853)  // no payload: falls back to level()
        b.current = 0.857  // still drifting when the settle check reads it, then calm
        r.scheduler.advance(by: BacklightPinner.settleTime + 0.06)
        #expect(b.sets.count == before)
        #expect(r.scheduler.active.count == 1)  // re-armed: the window is still open
        r.scheduler.advance(by: BacklightPinner.settleTime + 0.06)
        #expect(Array(b.sets.dropFirst(before)) == [0.85])
        r.scheduler.advance(by: 5)
        #expect(Array(b.sets.dropFirst(before)) == [0.85])
        #expect(r.scheduler.active.isEmpty)  // no timer once calm
    }

    @Test func driftStreamStillRepins() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        var level = 0.85
        for _ in 0..<120 {  // ~2 s of auto-brightness at 60/s, steps of 0.00005 up to ~0.006
            level += 0.00005
            b.simulate(level)
            r.scheduler.advance(by: 1.0 / 60)
        }
        r.scheduler.advance(by: 1)
        // Slow drift (0.002 per ~0.67 s) counts as settled and is re-pinned, during and after the stream;
        // it is never adopted.
        let repins = Array(b.sets.dropFirst(before))
        #expect(!repins.isEmpty)
        #expect(repins.allSatisfy { $0 == 0.85 })
        #expect(b.current == 0.85)
        #expect(r.model.state.config.flicker.backlightLevel == 0.85)
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
    }

    // MARK: Gamma during the fade-out (final review I2)

    /// Perceived light on the built-in display: backlight × gamma luminance, per fade step.
    private func expectPerceivedStaysAtUserLevel(_ r: Rig, before: Int) {
        var steps = 0
        for _ in 0..<40 {
            r.scheduler.advance(by: 1.0 / 30)
            guard r.backlight!.sets.count > before + steps, let level = r.backlight!.sets.last,
                let g = r.out.plans.last?["A"]
            else { continue }
            steps = r.backlight!.sets.count - before
            #expect(abs(level * luminance(g) - 0.577) < 1e-6)
        }
        #expect(steps > 10)
        #expect(r.out.plans.last?["A"] == .identity)
    }

    @Test func disableFadeKeepsPerceivedBrightness() throws {
        let r = try pinnedRig()
        let before = r.backlight!.sets.count
        r.model.send(.disable(.indefinitely))
        expectPerceivedStaysAtUserLevel(r, before: before)
    }

    @Test func exceptionFadeKeepsPerceivedBrightness() throws {
        let r = try pinnedRig { $0.exceptions = [Self.photoshop] }
        let before = r.backlight!.sets.count
        r.model.send(.frontmostAppChanged(Self.photoshop.bundleID))
        expectPerceivedStaysAtUserLevel(r, before: before)
    }

    // MARK: Sleep

    @Test func resleepBeforeResumeCancelsTheResume() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        r.model.handle(.sleep)
        r.model.handle(.wake)
        #expect(r.model.wakeReapplyPending)
        r.model.handle(.sleep)
        #expect(!r.model.wakeReapplyPending)
        #expect(b.sets.count == before)
        #expect(!b.observing)
    }


    @Test func sleepPausesWatchingAndWakeRepins() throws {
        let r = try pinnedRig(notifies: true)
        let b = r.backlight!
        let before = b.sets.count
        r.model.handle(.sleep)
        #expect(!b.observing)
        #expect(r.scheduler.active.isEmpty)
        #expect(r.model.pinActive)  // pin state untouched
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
        b.current = 0  // the panel during sleep
        r.model.backlightTick(now: r.clock.value)  // a stray notification of level 0
        r.scheduler.advance(by: 5)
        #expect(b.sets.count == before)
        #expect(r.model.state.config.flicker.backlightLevel == 0.85)
        #expect(abs((r.model.state.backlightCompensation?.factor ?? 0) - 0.577 / 0.85) < 1e-9)
        r.model.handle(.wake)
        #expect(b.sets.count == before)  // not during the system's own wake glide
        r.model.performWakeReapply()
        #expect(Array(b.sets.dropFirst(before)) == [0.85])
        #expect(b.observing)
        r.model.handle(.wake)  // didWake and screensDidWake both arrive
        r.model.performWakeReapply()
        #expect(Array(b.sets.dropFirst(before)) == [0.85])
        // Watching works again: drift is re-pinned.
        b.simulate(0.853)
        r.scheduler.advance(by: BacklightPinner.settleTime + 0.06)
        #expect(Array(b.sets.dropFirst(before)) == [0.85, 0.85])
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
    }

    @Test func sleepPausesPollingToo() throws {
        let r = try pinnedRig(notifies: false)
        r.model.handle(.sleep)
        #expect(r.scheduler.active.isEmpty)
        r.model.handle(.wake)
        r.model.performWakeReapply()
        #expect(r.scheduler.activeRepeating.count == 1)
    }

    @Test func wakeWhenPinNoLongerHoldsFadesBack() throws {
        let r = try pinnedRig()
        let b = r.backlight!
        let before = b.sets.count
        r.model.handle(.sleep)
        r.model.send(.setFlickerEnabled(false))  // e.g. a timed change while asleep
        r.scheduler.advance(by: 1.1)
        #expect(b.sets.count == before)  // held while asleep
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
        r.model.handle(.wake)
        #expect(b.sets.count == before)  // held during the wake glide too
        r.model.performWakeReapply()
        r.scheduler.advance(by: 1.1)
        #expect(b.current == 0.577)
        #expect(!b.observing)
        #expect(!r.model.pinActive)
        #expect(r.model.state.config.flicker.restoreLevel == nil)
    }

    @Test func pinStartHeldWhileAsleep() throws {
        let r = try rig { $0.flicker.backlightLevel = 0.85 }
        let b = r.backlight!
        r.model.handle(.sleep)
        b.current = 0  // the panel while the displays sleep
        r.model.send(.setFlickerEnabled(true))
        r.scheduler.advance(by: 1.1)
        #expect(b.sets.isEmpty)
        #expect(r.model.state.config.flicker.restoreLevel == nil)
        b.current = 0.4  // mid-glide on wake
        r.model.handle(.wake)
        #expect(r.model.state.config.flicker.restoreLevel == nil)
        b.current = 0.577  // glide over
        r.model.performWakeReapply()
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
        r.scheduler.advance(by: 1.1)
        #expect(b.current == 0.85)
        #expect(r.model.pinActive)
        #expect(b.observing)
    }

    @Test func fadeInterruptedBySleepContinuesAfterWake() throws {
        let r = try rig {
            $0.flicker.enabled = true
            $0.flicker.backlightLevel = 0.85
        }
        let b = r.backlight!
        r.scheduler.advance(by: 0.35)
        r.model.handle(.sleep)
        let before = b.sets.count
        r.scheduler.advance(by: 3)
        #expect(b.sets.count == before)
        r.model.handle(.wake)
        r.model.performWakeReapply()
        r.scheduler.advance(by: 1.1)
        #expect(b.current == 0.85)
        #expect(r.model.pinActive)
        #expect(b.observing)
        #expect(r.model.state.config.flicker.restoreLevel == 0.577)
    }

    // MARK: Launch

    @Test func launchWithLeftoverRestoreLevelRestoresIt() throws {
        let r = try rig(level: 0.85) { $0.flicker.restoreLevel = 0.62 }
        #expect(r.backlight?.sets == [0.62])
        #expect(r.model.state.config.flicker.restoreLevel == nil)
        r.model.flushPendingSave()
        #expect(r.store.load().config.flicker.restoreLevel == nil)
        r.scheduler.advance(by: 5)
        #expect(r.backlight?.sets == [0.62])
        #expect(!r.model.pinActive)
    }

    @Test func shiftAtLaunchRestoresLeftoverImmediately() throws {
        let r = try rig(level: 0.85, startDisabled: true) {
            $0.flicker.enabled = true
            $0.flicker.restoreLevel = 0.62
        }
        #expect(r.backlight?.sets == [0.62])
        #expect(r.model.state.config.flicker.restoreLevel == nil)
        #expect(!r.model.pinActive)
        #expect(r.model.state.backlightCompensation == nil)
    }

    @Test func failedRestoreKeepsLeftover() throws {
        let r = try rig(level: 0.85, start: false) { $0.flicker.restoreLevel = 0.62 }
        r.backlight!.setSucceeds = false
        r.model.start()
        #expect(r.model.state.config.flicker.restoreLevel == 0.62)
    }

    @Test func launchWhilePinnedKeepsRestoreLevel() throws {
        let r = try rig(level: 0.8) {
            $0.flicker.enabled = true
            $0.flicker.backlightLevel = 0.85
            $0.flicker.restoreLevel = 0.62
        }
        #expect(r.model.pinActive)
        // Compensated from the first frame, at the level the backlight has now.
        #expect(abs((r.model.state.backlightCompensation?.factor ?? 0) - 0.62 / 0.8) < 1e-9)
        r.scheduler.advance(by: 1.1)
        #expect(r.backlight?.current == 0.85)
        #expect(r.model.state.config.flicker.restoreLevel == 0.62)
        #expect(r.store.load().config.flicker.restoreLevel == 0.62)
        #expect(abs((r.model.state.backlightCompensation?.factor ?? 0) - 0.62 / 0.85) < 1e-9)
    }
}
