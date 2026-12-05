import Foundation
import NachtlichtCore
import NachtlichtPlatform
import Testing

@testable import NachtlichtUI

@MainActor
final class FakeOutput: DisplayOutput {
    var displays: [DisplayInfo] = [
        DisplayInfo(key: "A", id: 1, name: "Fake A", isBuiltIn: true, gammaCapable: true)
    ]
    var rendererChoices: [DisplayKey: RendererChoice] = [:]
    var plans: [[DisplayKey: ChannelGains]] = []
    /// The gains sent for display "A", one per apply.
    var applied: [ChannelGains] { plans.compactMap { $0["A"] } }
    var restoreCalls = 0
    func apply(_ plan: [DisplayKey: ChannelGains]) { plans.append(plan) }
    func restoreAll() { restoreCalls += 1 }
    var invalidateCalls = 0
    var reloadCalls = 0
    func invalidate() { invalidateCalls += 1 }
    func reloadDisplays() { reloadCalls += 1 }
}

/// Collects temp directories and removes them at process exit.
final class TempDirs: @unchecked Sendable {
    static let shared = TempDirs()
    private let lock = NSLock()
    private var urls: [URL] = []
    private init() { atexit { TempDirs.shared.cleanUp() } }
    func add(_ url: URL) { lock.lock(); urls.append(url); lock.unlock() }
    func cleanUp() {
        lock.lock(); defer { lock.unlock() }
        for url in urls { try? FileManager.default.removeItem(at: url) }
        urls = []
    }
}

@MainActor
struct AppModelTests {
    @Test func everyApplyPlansAllDisplaysWithTheSameGains() {
        let out = FakeOutput()
        out.displays.append(DisplayInfo(key: "B", id: 2, name: "Fake B", isBuiltIn: false, gammaCapable: false))
        let model = AppModel(store: tempStore(), output: out, startDisabled: false, animationDuration: 0)
        model.start()
        let plan = out.plans.last!
        #expect(Set(plan.keys) == ["A", "B"])
        #expect(plan["A"] == plan["B"])
    }

    private func tempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nachtlicht-ui-\(UUID().uuidString)")
        TempDirs.shared.add(dir)
        return dir
    }

    private func tempStore() -> ConfigStore {
        ConfigStore(directory: tempDir())
    }

    /// The bytes and file number of config.json; an atomic rewrite changes the file number.
    private func fileSnapshot(_ dir: URL) throws -> (data: Data, fileNumber: Int) {
        let url = dir.appendingPathComponent("config.json")
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let number = try #require(attrs[.systemFileNumber] as? Int)
        return (try Data(contentsOf: url), number)
    }

    @Test func appliesOnSend() {
        let out = FakeOutput()
        let model = AppModel(store: tempStore(), output: out, startDisabled: false, animationDuration: 0)
        model.start()
        model.send(.setAutomatic(false))
        model.send(.setKelvin(6500))
        model.send(.setBrightness(0.37))
        let g = out.applied.last!
        #expect(abs(g.r - 0.37) < 1e-6)
        #expect(abs(g.g - 0.37) < 1e-6)
        #expect(abs(g.b - 0.37) < 1e-6)
    }

    @Test func startDisabledAppliesIdentity() {
        let out = FakeOutput()
        let store = tempStore()
        let model = AppModel(store: store, output: out, startDisabled: true, animationDuration: 0)
        #expect(store.load().config.disabledIndefinitely)
        #expect(out.applied.isEmpty)
        model.start()
        #expect(out.applied.first == .identity)
        #expect(model.state.isDisabled(at: Date()))
    }

    @Test func emergencyResetSavesImmediately() {
        let store = tempStore()
        let model = AppModel(store: store, output: FakeOutput(), startDisabled: false, animationDuration: 0)
        model.start()
        model.send(.emergencyReset)
        #expect(store.load().config.disabledIndefinitely)
    }

    @Test func emergencyResetRestoresEvenWhenAlreadyDisabled() {
        let out = FakeOutput()
        let model = AppModel(store: tempStore(), output: out, startDisabled: true, animationDuration: 0)
        model.start()
        let before = out.restoreCalls
        model.send(.emergencyReset)
        #expect(out.restoreCalls >= before + 1)
        #expect(!model.hotKeyRegistered)
        #expect(!model.hotKeyAttempted)
    }

    @Test func timerRequestedForExpiry() {
        let now = Date(timeIntervalSince1970: 1_800_000_000.7)
        let model = AppModel(
            store: tempStore(), output: FakeOutput(), clock: { now }, startDisabled: false, animationDuration: 0)
        model.start()
        model.send(.setAutomatic(false))
        #expect(model.scheduledEvaluation == nil)
        model.send(.disable(.minutes(15)))
        #expect(model.scheduledEvaluation == now.addingTimeInterval(15 * 60))
    }

    @Test func resetAllSettingsRestoresDefaults() {
        let store = tempStore()
        let out = FakeOutput()
        // A fixed clock outside any fade of the default schedule, so the expected gains do not drift.
        let noon = Self.date(12, 7)
        let model = AppModel(
            store: store, output: out, clock: { noon }, calendar: Self.berlinCal, startDisabled: false,
            animationDuration: 0)
        model.start()
        model.send(.setKelvin(2700))
        model.send(.setBrightness(0.74))
        model.send(.emergencyReset)
        model.resetAllSettings()
        #expect(model.state.config == .defaults)
        #expect(store.load().config == .defaults)
        #expect(out.applied.last == AppState(config: .defaults).effectiveGains(at: noon, calendar: Self.berlinCal))
    }

    @Test func debouncedSaveFlushes() {
        let store = tempStore()
        let model = AppModel(store: store, output: FakeOutput(), startDisabled: false, animationDuration: 0)
        model.start()
        model.send(.setAutomatic(false))
        model.send(.setBrightness(0.74))
        model.flushPendingSave()
        #expect(store.load().config.manual.brightness == 0.74)
    }

    // MARK: - M2: schedule timer, animation, system events

    static let berlinCal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    static func date(_ h: Int, _ min: Int = 0, _ s: Int = 0) -> Date {
        berlinCal.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: h, minute: min, second: s))!
    }

    /// Automatic mode with Berlin location, saved before the model loads it.
    private func berlinModel(
        _ clock: Box<Date>, _ out: FakeOutput, animationDuration: TimeInterval, directory: URL? = nil
    ) throws -> AppModel {
        let store = ConfigStore(directory: directory ?? tempDir())
        var config = NachtlichtConfig.defaults
        config.automatic = true
        config.schedule.location = GeoLocation(latitude: 52.52, longitude: 13.405)
        try store.save(config)
        return AppModel(
            store: store, output: out, clock: { clock.value }, calendar: Self.berlinCal,
            startDisabled: false, animationDuration: animationDuration)
    }

    private func target(_ model: AppModel, _ t: Date) -> ScheduleTarget {
        Schedule.target(at: t, schedule: model.state.config.schedule, calendar: Self.berlinCal)
    }

    private func close(_ a: ChannelGains, _ b: ChannelGains, _ eps: Double = 1e-9) -> Bool {
        abs(a.r - b.r) < eps && abs(a.g - b.g) < eps && abs(a.b - b.b) < eps
    }

    @Test func wakeAppliesCurrentImmediately() throws {
        let clock = Box(Self.date(12))
        let out = FakeOutput()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.start()
        let night = gains(for: model.state.config.schedule.night.adjustment, floor: model.state.config.safetyFloor)
        #expect(!close(out.applied.last!, night))
        clock.value = Self.date(23, 30)
        let before = out.applied.count
        model.handle(.wake)
        #expect(out.invalidateCalls == 1)
        #expect(out.applied.count == before + 1)  // no intermediate frames
        #expect(close(out.applied.last!, night))
        #expect(!model.isAnimating)
        #expect(model.wakeReapplyPending)
    }

    @Test func repeatedWakeKeepsOnePendingReapply() async throws {
        let clock = Box(Self.date(12))
        let out = FakeOutput()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.wakeReapplyDelay = 0.1
        model.start()
        model.handle(.wake)
        model.handle(.wake)  // didWake and screensDidWake both arrive
        #expect(out.invalidateCalls == 2)
        #expect(model.wakeReapplyPending)
        let applied = out.applied.count
        try await Task.sleep(for: .milliseconds(400))
        #expect(out.invalidateCalls == 3)  // exactly one delayed re-apply
        #expect(out.applied.count == applied + 1)
        #expect(!model.wakeReapplyPending)
    }

    @Test func wakeReapplyDoesNotCutShortAJump() throws {
        let clock = Box(Self.date(12))
        let out = FakeOutput()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        model.handle(.wake)
        model.send(.setAutomatic(false))  // the user starts a jump inside the 2 s window (day → manual 3400 K)
        #expect(model.isAnimating)
        let target = model.state.effectiveGains(at: clock.value, calendar: Self.berlinCal)
        model.stepAnimation(now: 100.3)
        let mid = out.applied.last!
        let applied = out.applied.count
        model.performWakeReapply()
        #expect(out.invalidateCalls == 2)
        #expect(model.isAnimating)  // the jump continues
        #expect(out.applied.count == applied)  // no jump to the final value
        #expect(out.applied.last == mid)
        #expect(!model.wakeReapplyPending)
        model.stepAnimation(now: 100.7)
        #expect(out.applied.last == target)
        #expect(!model.isAnimating)
    }

    @Test func displaysChangedReloads() throws {
        let clock = Box(Self.date(12))
        let out = FakeOutput()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.start()
        clock.value = Self.date(23, 30)
        let before = out.applied.count
        model.handle(.displaysChanged)
        #expect(out.reloadCalls == 1)
        #expect(out.applied.count == before + 1)  // applied in the same call, not animated
        #expect(out.applied.last == model.state.effectiveGains(at: clock.value, calendar: Self.berlinCal))
        #expect(!model.isAnimating)
    }

    @Test func clockChangedIsIdempotent() throws {
        let clock = Box(Self.date(12))
        let out = FakeOutput()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.start()
        clock.value = Self.date(22, 22, 30)
        for _ in 0..<3 { model.handle(.clockChanged) }
        #expect(model.scheduledEvaluation == target(model, clock.value).nextUpdate)
        #expect(model.armedEvaluationTimers == 1)
        #expect(out.invalidateCalls == 0)
        #expect(out.reloadCalls == 0)
        #expect(model.lastEvaluated == clock.value)
    }

    /// Runs the real 30 fps timer.
    @Test func toggleAnimates() async throws {
        let out = FakeOutput()
        let model = AppModel(store: tempStore(), output: out, startDisabled: false, animationDuration: 0.6)
        model.start()
        model.send(.setAutomatic(false))
        try await Task.sleep(for: .milliseconds(800))  // let any mode-switch animation finish
        let before = out.applied.count
        model.send(.disable(.indefinitely))
        let final = model.state.effectiveGains(at: Date(), calendar: .current)
        #expect(model.isAnimating)
        #expect(out.applied.count > before)
        #expect(out.applied[before] != final)
        try await Task.sleep(for: .milliseconds(800))
        #expect(out.applied.last == final)
        #expect(!model.isAnimating)
        #expect(out.applied.count - before < 40)  // about 30 fps for 0.6 s, then it stops
        let settled = out.applied.count
        try await Task.sleep(for: .milliseconds(100))
        #expect(out.applied.count == settled)  // no polling once the jump ends
    }

    @Test func sliderDoesNotAnimate() {
        let out = FakeOutput()
        let model = AppModel(store: tempStore(), output: out, startDisabled: false, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        model.send(.setAutomatic(false))
        model.stepAnimation(now: 101)  // finish the mode-switch animation, if any
        let before = out.applied.count
        model.send(.setKelvin(3100))
        #expect(out.applied.count == before + 1)
        #expect(out.applied.last == gains(for: model.state.config.manual, floor: model.state.config.safetyFloor))
        #expect(!model.isAnimating)
    }

    @Test func deepRedSliderDoesNotAnimate() {
        let out = FakeOutput()
        let model = AppModel(store: tempStore(), output: out, startDisabled: false, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        model.send(.setAutomatic(false))
        model.stepAnimation(now: 101)
        let before = out.applied.count
        model.send(.setDeepRed(0.43))
        #expect(model.state.config.manual.deepRed == 0.43)
        #expect(out.applied.count == before + 1)
        #expect(out.applied.last == gains(for: model.state.config.manual, floor: model.state.config.safetyFloor))
        #expect(!model.isAnimating)
    }

    @Test func sliderDuringAnimationCancelsIt() {
        let out = FakeOutput()
        let model = AppModel(store: tempStore(), output: out, startDisabled: false, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        model.send(.setAutomatic(false))
        model.stepAnimation(now: 101)
        model.send(.disable(.indefinitely))
        #expect(model.isAnimating)
        model.send(.setBrightness(0.63))
        #expect(!model.isAnimating)
        #expect(out.applied.last == .identity)  // disabled: the edit is stored, identity stays applied
    }

    @Test func timerArmedForTransition() throws {
        let clock = Box(Self.date(22, 22, 30))
        let model = try berlinModel(clock, FakeOutput(), animationDuration: 0)
        model.start()
        let inFade = target(model, clock.value)
        #expect(inFade.transitioningTo == .night)
        #expect(model.scheduledEvaluation == clock.value.addingTimeInterval(15))
        #expect(model.scheduledEvaluation == inFade.nextUpdate)

        clock.value = Self.date(12)
        model.handle(.clockChanged)
        let noon = target(model, clock.value)
        #expect(noon.activeProfile == .day && noon.nextProfile == .evening)
        #expect(model.scheduledEvaluation == noon.nextUpdate)
        #expect(model.scheduledEvaluation == noon.nextTransitionStart)  // evening start = sunset
        let sunset = try #require(model.scheduledEvaluation)
        #expect(sunset > Self.date(15, 40) && sunset < Self.date(16, 5))
    }

    @Test func animationStartsFromShownGains() {
        let out = FakeOutput()
        let model = AppModel(store: tempStore(), output: out, startDisabled: false, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        model.send(.setAutomatic(false))
        model.stepAnimation(now: 101)
        let a = out.applied.last!
        model.send(.disable(.indefinitely))
        let b = model.state.effectiveGains(at: Date(), calendar: .current)
        #expect(a != b)
        model.stepAnimation(now: 100.3)
        let mid = out.applied.last!
        #expect(close(mid, ChannelGains(r: (a.r + b.r) / 2, g: (a.g + b.g) / 2, b: (a.b + b.b) / 2), 1e-6))
        // A new animation starts from the intermediate gains, not from either end.
        model.frameClock = { 100.3 }
        model.send(.enable)
        #expect(model.isAnimating)
        #expect(close(out.applied.last!, mid))
        model.stepAnimation(now: 100.9)
        #expect(close(out.applied.last!, a))
        #expect(!model.isAnimating)
    }

    @Test func emergencyResetCancelsAnimationAndNextStartsFromIdentity() {
        let out = FakeOutput()
        let model = AppModel(store: tempStore(), output: out, startDisabled: false, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        model.send(.setAutomatic(false))
        model.stepAnimation(now: 101)
        model.send(.disable(.indefinitely))
        #expect(model.isAnimating)
        let restores = out.restoreCalls
        model.send(.emergencyReset)
        #expect(!model.isAnimating)  // cancelled before restoreAll
        #expect(out.restoreCalls == restores + 1)
        let afterReset = out.applied.count
        model.stepAnimation(now: 100.3)  // a stale frame must not write anything
        #expect(out.applied.count == afterReset)
        model.send(.enable)
        #expect(model.isAnimating)
        #expect(out.applied.last == .identity)
    }

    @Test func evaluateDuringAnimationRetargets() throws {
        let clock = Box(Self.date(22, 22, 30))
        let out = FakeOutput()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        model.send(.disable(.indefinitely))
        model.stepAnimation(now: 101)
        model.send(.enable)  // animates from identity to the fade value
        #expect(model.isAnimating)
        model.stepAnimation(now: 100.3)
        clock.value = Self.date(22, 22, 45)
        let applied = out.applied.count
        model.send(.evaluate)  // a fade step during the animation
        #expect(model.isAnimating)
        #expect(out.applied.count == applied)  // no jump; the animation carries on
        #expect(model.armedEvaluationTimers == 1)
        #expect(model.scheduledEvaluation == Self.date(22, 23))
        model.stepAnimation(now: 100.7)
        #expect(out.applied.last == model.state.effectiveGains(at: clock.value, calendar: Self.berlinCal))
        #expect(!model.isAnimating)
    }

    @Test func evaluateAnimatesOnlyWhenStatusCaseChanges() throws {
        let clock = Box(Self.date(22, 22, 30))
        let out = FakeOutput()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        clock.value = Self.date(22, 22, 45)
        let before = out.applied.count
        model.send(.evaluate)  // fade step: not animated
        #expect(!model.isAnimating)
        #expect(out.applied.count == before + 1)
        #expect(model.lastEvaluated == clock.value)

        model.send(.disable(.minutes(15)))
        model.stepAnimation(now: 101)
        clock.value = Self.date(22, 37, 45)
        model.send(.evaluate)  // the disable expired: disabled -> automatic
        #expect(model.isAnimating)
        model.stepAnimation(now: 101)
        #expect(out.applied.last == model.state.effectiveGains(at: clock.value, calendar: Self.berlinCal))
    }

    // MARK: - Final-review fixes

    /// I-1: a fade step changes no config, so it must not rewrite config.json every 15 s.
    @Test func evaluateInsideFadeDoesNotSave() async throws {
        let dir = tempDir()
        let clock = Box(Self.date(22, 22, 30))
        let model = try berlinModel(clock, FakeOutput(), animationDuration: 0, directory: dir)
        model.start()
        let before = try fileSnapshot(dir)
        clock.value = Self.date(22, 22, 45)
        model.send(.evaluate)
        #expect(target(model, clock.value).transitioningTo == .night)
        #expect(!model.saveIsPending)
        try await Task.sleep(for: .milliseconds(700))  // past the 0.5 s debounce
        let after = try fileSnapshot(dir)
        #expect(after.data == before.data)
        #expect(after.fileNumber == before.fileNumber)  // not rewritten
    }

    /// I-1: an evaluate that does change the config (an expired disable is cleared) still saves.
    @Test func evaluateThatChangesConfigSaves() throws {
        let dir = tempDir()
        let clock = Box(Self.date(12))
        let model = try berlinModel(clock, FakeOutput(), animationDuration: 0, directory: dir)
        model.start()
        model.send(.disable(.minutes(15)))
        model.flushPendingSave()
        clock.value = Self.date(12, 15)
        model.send(.evaluate)
        #expect(model.saveIsPending)
        model.flushPendingSave()
        #expect(ConfigStore(directory: dir).load().config.disabledUntil == nil)
    }

    /// M-1: after sleep the wall-clock timer can fire before didWake. A late evaluate is not animated,
    /// because the gains on screen are stale.
    @Test func lateEvaluateIsImmediate() throws {
        let clock = Box(Self.date(22, 22, 30))  // in the night fade: gains are not identity
        let out = FakeOutput()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        model.send(.disable(.minutes(15)))
        model.stepAnimation(now: 101)
        #expect(model.scheduledEvaluation == Self.date(22, 37, 30))
        clock.value = Self.date(23, 30)  // woke hours later: disabled -> automatic
        let before = out.applied.count
        model.send(.evaluate)
        #expect(!model.isAnimating)
        #expect(out.applied.count == before + 1)
        #expect(out.applied.last == model.state.effectiveGains(at: clock.value, calendar: Self.berlinCal))
    }

    /// M-1: up to 5 s late still counts as on time, so a status change is animated.
    @Test func slightlyLateEvaluateStillAnimates() throws {
        let clock = Box(Self.date(22, 22, 30))  // in the night fade: gains are not identity
        let out = FakeOutput()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        model.send(.disable(.minutes(15)))
        model.stepAnimation(now: 101)
        clock.value = Self.date(22, 37, 34)
        model.send(.evaluate)
        #expect(model.isAnimating)
    }

    /// M-3: the owner's real M1 file loads as Manual mode, is applied once, and is not rewritten.
    @Test func ownersM1FileStartsUnchanged() throws {
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let json = #"{"disabledIndefinitely":false,"disabledUntil":"2026-12-05T16:34:17Z","manual":{"brightness":0.34721403301886794,"deepRed":0,"kelvin":1344.3722345132742},"safetyFloor":0.03,"schemaVersion":1}"#
        try Data(json.utf8).write(to: dir.appendingPathComponent("config.json"))
        let before = try fileSnapshot(dir)
        let now = Date(timeIntervalSince1970: 1_796_490_000.3)  // 2026-12-05 17:00:00.3 UTC, after disabledUntil
        let out = FakeOutput()
        let model = AppModel(
            store: ConfigStore(directory: dir), output: out, clock: { now }, calendar: Self.berlinCal,
            startDisabled: false)
        #expect(!model.state.config.automatic)
        model.start()
        let expected = gains(
            for: DisplayAdjustment(kelvin: 1344.3722345132742, deepRed: 0, brightness: 0.34721403301886794),
            floor: 0.03)
        #expect(out.applied == [expected])
        #expect(model.armedEvaluationTimers == 0)
        #expect(!model.saveIsPending)
        let after = try fileSnapshot(dir)
        #expect(after.data == before.data)
        #expect(after.fileNumber == before.fileNumber)
    }

    /// M-4: the popover and menu bar icon read "disabled" at the model clock, not the wall clock.
    @Test func isDisabledNowUsesModelClock() {
        let start = Date(timeIntervalSince1970: 1_800_000_000.7)
        let clock = Box(start)
        let model = AppModel(
            store: tempStore(), output: FakeOutput(), clock: { clock.value }, startDisabled: false,
            animationDuration: 0)
        model.start()
        model.send(.disable(.minutes(15)))
        #expect(model.isDisabledNow)
        clock.value = start.addingTimeInterval(16 * 60)
        #expect(!model.isDisabledNow)
    }

    @Test func statusAndDisplayedAdjustment() throws {
        let clock = Box(Self.date(22, 22, 30))
        let model = try berlinModel(clock, FakeOutput(), animationDuration: 0)
        model.start()
        let t = target(model, clock.value)
        #expect(model.status == .automatic(t))
        #expect(model.displayedAdjustment == t.adjustment)  // the interpolated fade value
        model.send(.disable(.indefinitely))
        #expect(model.status == .disabled(until: nil))
        #expect(model.displayedAdjustment == t.adjustment)  // current values while disabled
        model.send(.enable)
        model.send(.setAutomatic(false))
        #expect(model.status == .manual)
        #expect(model.displayedAdjustment == model.state.config.manual)
    }
}

final class Box<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}
