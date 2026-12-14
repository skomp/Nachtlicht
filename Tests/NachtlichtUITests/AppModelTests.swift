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
    /// `rendererChoices` as they were at each apply.
    var choicesAtApply: [[DisplayKey: RendererChoice]] = []
    /// The gains sent for display "A", one per apply.
    var applied: [ChannelGains] { plans.compactMap { $0["A"] } }
    var restoreCalls = 0
    func apply(_ plan: [DisplayKey: ChannelGains]) {
        plans.append(plan)
        choicesAtApply.append(rendererChoices)
    }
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

    @Test func recoveredConfigRaisesNotice() throws {
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: dir.appendingPathComponent("config.json"))
        let model = AppModel(store: ConfigStore(directory: dir), output: FakeOutput(), startDisabled: false, animationDuration: 0)
        #expect(model.configRecovered)
        #expect(model.configBackupWritten)
        model.dismissRecoveryNotice()
        #expect(!model.configRecovered)
    }

    @Test func recoveryNoticeTextDependsOnBackup() {
        #expect(recoveryNoticeText(backupWritten: true)
            == "Your settings could not be read, so Nachtlicht started with defaults. The old file was kept as config.json.corrupt.")
        #expect(recoveryNoticeText(backupWritten: false)
            == "Your settings could not be read, so Nachtlicht started with defaults. The old file could not be kept.")
    }

    @Test func cleanConfigHasNoNotice() {
        let model = AppModel(store: tempStore(), output: FakeOutput(), startDisabled: false, animationDuration: 0)
        #expect(!model.configRecovered)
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

    /// M-5: reset restores the config only. The frontmost app and the popover's display are runtime
    /// state and survive, so an exception app in front still counts after a reset.
    @Test func resetAllSettingsKeepsRuntimeState() throws {
        let model = try manualModel(twoDisplays())
        model.start()
        model.send(.selectDisplay("B"))
        model.send(.frontmostAppChanged("com.apple.Safari"))
        model.resetAllSettings()
        #expect(model.state.config == .defaults)
        #expect(model.state.frontmostBundleID == "com.apple.Safari")
        #expect(model.state.selectedDisplay == "B")
    }

    /// M-5: a kept selection still falls back when its display is offline.
    @Test func resetAllSettingsNormalisesKeptSelection() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.start()
        model.send(.selectDisplay("B"))
        out.displays.removeLast()
        model.handle(.displaysChanged)
        model.resetAllSettings()
        #expect(model.state.selectedDisplay == "A")
    }

    /// M-4: an action the emergency reset holds is reported apart from other failures.
    @Test func shortcutConflictsWithEmergencyAreObservable() throws {
        let model = try manualModel(twoDisplays())
        model.shortcutRegistrar = { _ in
            AppModel.ShortcutRegistration(failed: [.warmer], emergencyFellBack: true, conflictsWithEmergency: [.warmer])
        }
        model.registerShortcuts()
        #expect(model.shortcutFailures == [.warmer])
        #expect(model.shortcutConflicts == [.warmer])
        #expect(model.hotKeyRegistered)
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

    /// I-1: M2 cannot read v3. The frontmost observer reports before `start()` and the reduce clears an
    /// expired disable and override; launch must still leave the M2 file untouched.
    @Test func m2FileWithExpiredStateStartsUnchanged() throws {
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let json = """
        {"automatic":true,"disabledIndefinitely":false,"disabledUntil":"2026-12-06T20:30:00Z",\
        "manual":{"brightness":0.81,"deepRed":0.13,"kelvin":2711},\
        "override":{"adjustment":{"brightness":0.43,"deepRed":0.27,"kelvin":2711},"expiresAt":"2026-12-06T21:00:00Z"},\
        "overrideExpiry":{"nextProfileChange":{}},"safetyFloor":0.04,"schedule":{"bedtime":{"hour":23,"minute":0},\
        "day":{"adjustment":{"brightness":1,"deepRed":0,"kelvin":6500},"start":{"sunrise":{"offsetMinutes":0}},"transitionMinutes":60},\
        "evening":{"adjustment":{"brightness":0.9,"deepRed":0,"kelvin":3400},"start":{"sunset":{"offsetMinutes":0}},"transitionMinutes":60},\
        "location":{"latitude":52.52,"longitude":13.405},\
        "morning":{"adjustment":{"brightness":0.9,"deepRed":0,"kelvin":4500},"start":{"wake":{"offsetMinutes":0}},"transitionMinutes":30},\
        "night":{"adjustment":{"brightness":0.6,"deepRed":0,"kelvin":1900},"start":{"bedtime":{"offsetMinutes":-60}},"transitionMinutes":45},\
        "wake":{"hour":7,"minute":0}},"schemaVersion":2}
        """
        try Data(json.utf8).write(to: dir.appendingPathComponent("config.json"))
        let before = try fileSnapshot(dir)
        let now = Date(timeIntervalSince1970: 1_796_598_000.3)  // 2026-12-06 23:00:00.3 UTC, after both expiries
        let out = FakeOutput()
        let model = AppModel(
            store: ConfigStore(directory: dir), output: out, clock: { now }, calendar: Self.berlinCal,
            startDisabled: false)
        model.send(.frontmostAppChanged("com.apple.finder"))  // as FrontmostAppObserver does in its init
        model.start()
        #expect(model.state.config.override == nil)
        #expect(model.state.config.disabledUntil == nil)
        #expect(!model.saveIsPending)
        let after = try fileSnapshot(dir)
        #expect(after.data == before.data)
        #expect(after.fileNumber == before.fileNumber)
        // The cleared expiry is saved together with the first real change.
        model.send(.setSafetyFloor(0.07))
        model.flushPendingSave()
        let saved = try #require(String(data: Data(contentsOf: dir.appendingPathComponent("config.json")), encoding: .utf8))
        #expect(!saved.contains("disabledUntil"))
        #expect(!saved.contains("expiresAt"))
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

    // MARK: - M3a: per-display plans, exceptions, shortcuts

    private static let photoshop = AppException(bundleID: "com.adobe.Photoshop", name: "Photoshop")

    private func twoDisplays() -> FakeOutput {
        let out = FakeOutput()
        out.displays.append(DisplayInfo(key: "B", id: 2, name: "Fake B", isBuiltIn: false, gammaCapable: true))
        return out
    }

    /// Manual mode at 2740 K and brightness 0.63, saved before the model loads it.
    private func manualModel(_ out: FakeOutput, clock: Box<Date> = Box(AppModelTests.date(12)), directory: URL? = nil)
        throws -> AppModel
    {
        let store = ConfigStore(directory: directory ?? tempDir())
        var config = NachtlichtConfig.defaults
        config.automatic = false
        config.manual = DisplayAdjustment(kelvin: 2740, deepRed: 0, brightness: 0.63)
        try store.save(config)
        return AppModel(
            store: store, output: out, clock: { clock.value }, calendar: Self.berlinCal, startDisabled: false,
            animationDuration: 0.6)
    }

    private func expectedPlan(_ model: AppModel, _ out: FakeOutput, at t: Date) -> [DisplayKey: ChannelGains] {
        Dictionary(uniqueKeysWithValues: out.displays.map {
            ($0.key, model.state.effectiveGains(for: $0.key, at: t, calendar: Self.berlinCal))
        })
    }

    /// Review Focus 2: the profile changes while an exception app is in front; leaving it fades in the
    /// current profile, not the one that was active when the app came to the front.
    @Test func exceptionFadesBackToCurrentProfile() throws {
        let clock = Box(Self.date(15))
        let out = twoDisplays()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        // The default day profile is identity; give it a tint so that every step is visible.
        var daySettings = model.state.config.schedule.day
        daySettings.adjustment = DisplayAdjustment(kelvin: 5230, deepRed: 0, brightness: 0.83)
        model.send(.setProfile(.day, daySettings))
        let day = gains(for: daySettings.adjustment, floor: model.state.config.safetyFloor)
        #expect(day != .identity)
        #expect(out.plans.last == ["A": day, "B": day])
        model.send(.addException(Self.photoshop))
        model.send(.frontmostAppChanged(Self.photoshop.bundleID))
        #expect(model.isAnimating)  // entering an exception is a jump
        model.stepAnimation(now: 101)
        #expect(out.plans.last == ["A": .identity, "B": .identity])
        #expect(model.status == .exception(appName: "Photoshop"))

        clock.value = Self.date(23, 10)  // night, after the fade
        model.send(.evaluate)
        #expect(out.plans.last == ["A": .identity, "B": .identity])
        #expect(target(model, clock.value).activeProfile == .night)

        model.frameClock = { 200 }
        model.send(.frontmostAppChanged("com.apple.finder"))
        #expect(model.isAnimating)
        let night = gains(for: model.state.config.schedule.night.adjustment, floor: model.state.config.safetyFloor)
        model.stepAnimation(now: 200.3)
        let half = ChannelGains(r: (1 + night.r) / 2, g: (1 + night.g) / 2, b: (1 + night.b) / 2)
        #expect(close(out.plans.last!["A"]!, half, 1e-6))
        #expect(close(out.plans.last!["B"]!, half, 1e-6))
        model.stepAnimation(now: 200.7)
        #expect(out.plans.last == ["A": night, "B": night])
        #expect(night != day)
        #expect(!model.isAnimating)
    }

    /// Review Focus 1: a display's own settings come back with it; the other display does not jump.
    @Test func replugRestoresOwnSettings() throws {
        let dir = tempDir()
        let out = twoDisplays()
        let model = try manualModel(out, directory: dir)
        model.frameClock = { 100 }
        model.start()
        model.send(.setSyncDisplays(false))
        model.send(.selectDisplay("B"))
        model.send(.setKelvin(2740.5))
        model.send(.setBrightness(0.47))
        let floor = model.state.config.safetyFloor
        let a = gains(for: DisplayAdjustment(kelvin: 2740, deepRed: 0, brightness: 0.63), floor: floor)
        let b = gains(for: DisplayAdjustment(kelvin: 2740.5, deepRed: 0, brightness: 0.47), floor: floor)
        #expect(out.plans.last == ["A": a, "B": b])

        let removed = out.displays.removeLast()
        var plansBefore = out.plans.count
        model.handle(.displaysChanged)
        #expect(out.plans.count == plansBefore + 1)  // immediate, no frames
        #expect(out.plans.last == ["A": a])
        #expect(!model.isAnimating)
        #expect(model.state.config.displays["B"]?.override?.adjustment.kelvin == 2740.5)

        out.displays.append(removed)
        plansBefore = out.plans.count
        model.handle(.displaysChanged)
        #expect(out.plans.count == plansBefore + 1)
        #expect(out.plans.last == ["A": a, "B": b])
        #expect(!model.isAnimating)
        #expect(out.plans.allSatisfy { $0["A"] == a })  // A never jumped
        #expect(model.state.config.displays["A"]?.name == "Fake A")  // remembered through the reducer
        #expect(model.state.config.displays["B"]?.name == "Fake B")
    }

    /// The M2 save rule holds for remembered displays: only a changed config is saved.
    @Test func rememberDisplaySavesOnlyWhenChanged() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.start()
        #expect(model.state.config.displays.isEmpty)  // start remembers nothing, so an M2 file is not rewritten
        model.handle(.displaysChanged)
        #expect(model.saveIsPending)
        model.flushPendingSave()
        model.handle(.displaysChanged)
        #expect(!model.saveIsPending)
        out.displays[1].name = "Renamed B"
        model.handle(.displaysChanged)
        #expect(model.saveIsPending)
        #expect(model.state.config.displays["B"]?.name == "Renamed B")
    }

    @Test func excludedDisplayIdentity() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.frameClock = { 100 }
        model.start()
        let tinted = gains(for: model.state.config.manual, floor: model.state.config.safetyFloor)
        #expect(out.plans.last == ["A": tinted, "B": tinted])
        let before = out.plans.count
        model.send(.setDisplayExcluded("B", true))
        #expect(out.plans.count == before + 1)  // not animated
        #expect(!model.isAnimating)
        #expect(out.plans.last == ["A": tinted, "B": .identity])
        model.send(.setDisplayExcluded("B", false))
        #expect(out.plans.last == ["A": tinted, "B": tinted])
    }

    @Test func perDisplayPlanApplied() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.frameClock = { 100 }
        model.start()
        model.send(.setSyncDisplays(false))
        model.send(.selectDisplay("A"))
        let before = out.plans.count
        model.send(.setDeepRed(0.37))
        #expect(out.plans.count == before + 1)
        #expect(!model.isAnimating)
        let floor = model.state.config.safetyFloor
        let a = gains(for: DisplayAdjustment(kelvin: 2740, deepRed: 0.37, brightness: 0.63), floor: floor)
        let b = gains(for: model.state.config.manual, floor: floor)
        #expect(a != b)
        #expect(out.plans.last == ["A": a, "B": b])
        #expect(out.plans.last == expectedPlan(model, out, at: Self.date(12)))
        #expect(model.plan(at: Self.date(12)) == ["A": a, "B": b])
        // Sync on again: the per-display override is dropped and both show the manual value.
        model.send(.setSyncDisplays(true))
        #expect(out.plans.last == ["A": b, "B": b])
    }

    @Test func stepAnimates() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.frameClock = { 100 }
        model.start()
        let from = out.plans.last!["A"]!
        let steps: [(AppEvent, (AppModel) -> Bool)] = [
            (.stepWarmer, { $0.state.config.manual.kelvin < 2740 }),
            (.stepCooler, { $0.state.config.manual.kelvin > 2739.9 }),
            (.stepDimmer, { abs($0.state.config.manual.brightness - 0.58) < 1e-9 }),
            (.stepBrighter, { abs($0.state.config.manual.brightness - 0.63) < 1e-9 }),
            (.toggleDeepRed, { $0.state.config.manual.deepRed == 1 }),
        ]
        for (event, check) in steps {
            let shown = out.plans.last!["A"]!
            model.send(event)
            #expect(check(model), "\(event)")
            #expect(model.isAnimating, "\(event)")
            let to = model.state.effectiveGains(for: "A", at: Self.date(12), calendar: Self.berlinCal)
            model.stepAnimation(now: 100.3)
            let mid = ChannelGains(r: (shown.r + to.r) / 2, g: (shown.g + to.g) / 2, b: (shown.b + to.b) / 2)
            #expect(close(out.plans.last!["A"]!, mid, 1e-6), "\(event)")
            #expect(out.plans.last!["A"] == out.plans.last!["B"])
            model.stepAnimation(now: 100.7)
            #expect(out.plans.last == ["A": to, "B": to], "\(event)")
            #expect(!model.isAnimating)
        }
        #expect(out.plans.last!["A"] != from)
    }

    /// Switching between apps that are not exceptions changes no gains and does not cut a jump short.
    @Test func frontmostChangeWithoutExceptionChangeFollowsAnimation() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.frameClock = { 100 }
        model.start()
        model.send(.disable(.indefinitely))
        #expect(model.isAnimating)
        model.stepAnimation(now: 100.3)
        let mid = out.plans.last!
        let count = out.plans.count
        model.send(.frontmostAppChanged("com.apple.finder"))
        model.send(.frontmostAppChanged("com.apple.Safari"))
        #expect(model.isAnimating)
        #expect(out.plans.count == count)
        #expect(out.plans.last == mid)
        model.stepAnimation(now: 100.7)
        #expect(out.plans.last == ["A": .identity, "B": .identity])
    }

    @Test func exceptionListEditsApplyImmediately() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.frameClock = { 100 }
        model.start()
        let tinted = out.plans.last!
        model.send(.frontmostAppChanged(Self.photoshop.bundleID))
        #expect(!model.isAnimating)
        model.send(.addException(Self.photoshop))
        #expect(!model.isAnimating)
        #expect(out.plans.last == ["A": .identity, "B": .identity])
        model.send(.removeException(bundleID: Self.photoshop.bundleID))
        #expect(!model.isAnimating)
        #expect(out.plans.last == tinted)
    }

    @Test func selectDisplayDoesNotAnimate() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.frameClock = { 100 }
        model.start()
        model.send(.setSyncDisplays(false))
        let count = out.plans.count
        model.send(.selectDisplay("B"))
        #expect(!model.isAnimating)
        #expect(out.plans.count == count + 1)  // idle: applied once, no frames
        #expect(model.state.selectedDisplay == "B")
    }

    /// A display that appears during a jump gets its target at once; one that disappears is dropped.
    @Test func keyAppearingOrDisappearingMidAnimationJumps() throws {
        let clock = Box(Self.date(22, 22, 30))  // in the night fade, so evaluate retargets
        let out = twoDisplays()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.frameClock = { 100 }
        model.start()
        model.send(.disable(.indefinitely))
        model.stepAnimation(now: 101)
        model.send(.enable)
        model.stepAnimation(now: 100.3)
        out.displays.removeLast()
        out.displays.append(DisplayInfo(key: "C", id: 3, name: "Fake C", isBuiltIn: false, gammaCapable: true))
        clock.value = Self.date(22, 22, 45)
        model.send(.evaluate)
        #expect(model.isAnimating)
        model.stepAnimation(now: 100.45)
        let frame = out.plans.last!
        #expect(Set(frame.keys) == ["A", "C"])
        let target = expectedPlan(model, out, at: clock.value)
        #expect(frame["C"] == target["C"])  // jumped
        #expect(frame["A"] != target["A"])  // still fading
        model.stepAnimation(now: 100.7)
        #expect(out.plans.last == target)
    }

    @Test func emergencyResetRestoresAllAndNextJumpStartsFromIdentityEverywhere() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.frameClock = { 100 }
        model.start()
        model.send(.stepWarmer)
        #expect(model.isAnimating)
        model.send(.emergencyReset)
        #expect(!model.isAnimating)
        #expect(out.restoreCalls == 1)
        model.send(.enable)
        #expect(model.isAnimating)
        #expect(out.plans.last == ["A": .identity, "B": .identity])
    }

    @Test func rendererChoicesReachOutputBeforeApply() throws {
        let dir = tempDir()
        let store = ConfigStore(directory: dir)
        var config = NachtlichtConfig.defaults
        config.displays["B"] = DisplaySettings(name: "Fake B", renderer: .overlay)
        try store.save(config)
        let out = twoDisplays()
        let model = AppModel(store: store, output: out, startDisabled: false, animationDuration: 0)
        model.start()
        #expect(out.choicesAtApply.first?["B"] == .overlay)
        model.send(.setDisplayRenderer("A", .gamma))
        #expect(out.choicesAtApply.last?["A"] == .gamma)
        #expect(out.choicesAtApply.last?["B"] == .overlay)
        model.send(.setDisplayRenderer("B", .automatic))
        #expect(out.choicesAtApply.last?["B"] ?? .automatic == .automatic)
    }

    @Test func shortcutActionsMapToEvents() {
        func name(_ e: AppEvent) -> String { String(describing: e) }
        #expect(name(AppModel.event(for: .emergencyReset, disabledNow: false)) == name(.emergencyReset))
        #expect(name(AppModel.event(for: .emergencyReset, disabledNow: true)) == name(.emergencyReset))
        #expect(name(AppModel.event(for: .toggleDisable, disabledNow: false)) == name(.disable(.indefinitely)))
        #expect(name(AppModel.event(for: .toggleDisable, disabledNow: true)) == name(.enable))
        #expect(name(AppModel.event(for: .warmer, disabledNow: false)) == name(.stepWarmer))
        #expect(name(AppModel.event(for: .cooler, disabledNow: false)) == name(.stepCooler))
        #expect(name(AppModel.event(for: .brighter, disabledNow: false)) == name(.stepBrighter))
        #expect(name(AppModel.event(for: .dimmer, disabledNow: false)) == name(.stepDimmer))
        #expect(name(AppModel.event(for: .toggleDeepRed, disabledNow: false)) == name(.toggleDeepRed))
        #expect(name(AppModel.event(for: .startNextPhase, disabledNow: false)) == name(.startNextPhase))
    }

    @Test func shortcutTogglesDisable() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.start()
        model.handleShortcut(.toggleDisable)
        #expect(model.state.config.disabledIndefinitely)
        model.handleShortcut(.toggleDisable)
        #expect(!model.isDisabledNow)
        model.handleShortcut(.emergencyReset)
        #expect(out.restoreCalls == 1)
    }

    @Test func reRegistersOnlyWhenShortcutsChange() throws {
        let model = try manualModel(twoDisplays())
        #expect(!model.hotKeyRegistered)  // M1: nothing attempted
        let calls = Box<[[ShortcutAction: KeyCombo]]>([])
        let result = Box(AppModel.ShortcutRegistration(failed: [.warmer], emergencyFellBack: false))
        model.shortcutRegistrar = { bindings in
            calls.value.append(bindings)
            return result.value
        }
        model.registerShortcuts()
        model.start()
        #expect(model.hotKeyAttempted)
        #expect(model.hotKeyRegistered)
        #expect(model.shortcutFailures == [.warmer])
        #expect(calls.value == [Shortcuts.defaults])

        let k = KeyCombo(keyCode: 0x28, modifiers: KeyCombo.controlKey | KeyCombo.optionKey | KeyCombo.cmdKey)
        let changed = Box(false)
        withObservationTracking {
            _ = model.shortcutFailures
            _ = model.emergencyFellBack
        } onChange: { changed.value = true }
        result.value = AppModel.ShortcutRegistration(failed: [.emergencyReset], emergencyFellBack: true)
        model.send(.setShortcut(.warmer, k))
        #expect(calls.value.count == 2)
        #expect(calls.value.last?[.warmer] == k)
        #expect(changed.value)  // observable, so Settings refreshes
        #expect(model.shortcutFailures == [.emergencyReset])
        #expect(model.emergencyFellBack)
        #expect(!model.hotKeyRegistered)

        model.send(.setShortcut(.warmer, k))  // unchanged
        model.send(.setShortcut(.emergencyReset, nil))  // refused by the reducer
        model.send(.setKelvin(3100))
        #expect(calls.value.count == 2)

        model.resetAllSettings()  // back to the default bindings
        #expect(calls.value.count == 3)
        #expect(calls.value.last == Shortcuts.defaults)
    }

    /// The frontmost-app observer reports synchronously inside its init, before `start()`.
    @Test func eventsBeforeStartApplyNothing() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.send(.addException(Self.photoshop))
        model.send(.frontmostAppChanged(Self.photoshop.bundleID))
        #expect(out.plans.isEmpty)
        #expect(model.armedEvaluationTimers == 0)
        model.start()
        #expect(out.plans == [["A": .identity, "B": .identity]])
        #expect(model.status == .exception(appName: "Photoshop"))
        #expect(!model.isAnimating)
    }

    /// Switching between apps that are not exceptions does nothing while idle: no apply, no timer re-arm.
    @Test func frontmostChangeWithoutExceptionChangeIsIdleNoOp() throws {
        let clock = Box(Self.date(22, 22, 30))  // in a fade, so an evaluation timer is armed
        let out = twoDisplays()
        let model = try berlinModel(clock, out, animationDuration: 0.6)
        model.start()
        let plans = out.plans.count
        let scheduled = model.scheduledEvaluation
        #expect(scheduled != nil)
        #expect(model.armedEvaluationTimers == 1)
        clock.value = Self.date(22, 22, 37)
        model.send(.frontmostAppChanged("com.apple.finder"))
        model.send(.frontmostAppChanged("com.apple.Safari"))
        #expect(out.plans.count == plans)
        #expect(model.scheduledEvaluation == scheduled)
        #expect(model.armedEvaluationTimers == 1)
        #expect(model.state.frontmostBundleID == "com.apple.Safari")
    }

    /// Switching between two excepted apps applies nothing, but the status names the new app.
    @Test func switchingBetweenExceptedAppsUpdatesStatus() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.start()
        let lightroom = AppException(bundleID: "com.adobe.Lightroom", name: "Lightroom")
        model.send(.addException(Self.photoshop))
        model.send(.addException(lightroom))
        model.send(.frontmostAppChanged(Self.photoshop.bundleID))
        model.stepAnimation(now: .infinity)
        #expect(model.status == .exception(appName: "Photoshop"))
        let plans = out.plans.count
        model.send(.frontmostAppChanged(lightroom.bundleID))
        #expect(model.status == .exception(appName: "Lightroom"))
        #expect(out.plans.count == plans)
        #expect(!model.isAnimating)
    }

    /// Ruling M3-10: selecting a display changes no gains, so it does not cut a running fade short.
    @Test func selectDisplayDoesNotCutAFadeShort() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.frameClock = { 100 }
        model.start()
        model.send(.setSyncDisplays(false))
        model.send(.disable(.indefinitely))
        model.stepAnimation(now: 100.3)
        let mid = out.plans.last!
        model.send(.selectDisplay("B"))
        #expect(model.isAnimating)
        #expect(out.plans.last == mid)
        model.stepAnimation(now: 100.7)
        #expect(out.plans.last == ["A": .identity, "B": .identity])
    }

    /// `hotKeyRegistered` refreshes observers even when the first attempt has no failures.
    @Test func hotKeyRegisteredIsObservable() throws {
        let model = try manualModel(twoDisplays())
        model.shortcutRegistrar = { _ in AppModel.ShortcutRegistration(failed: [], emergencyFellBack: false) }
        let changed = Box(false)
        withObservationTracking { _ = model.hotKeyRegistered } onChange: { changed.value = true }
        model.registerShortcuts()
        #expect(changed.value)
        #expect(model.hotKeyRegistered)
    }

    // MARK: - M3a Task 7: selected display, recording shortcuts

    /// With sync off the sliders show the selected display's adjustment, the value its edits start from.
    @Test func displayedAdjustmentFollowsSelectedDisplay() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.start()
        let manual = model.state.config.manual
        model.send(.setSyncDisplays(false))
        model.send(.selectDisplay("B"))
        model.send(.setKelvin(2810.5))
        let b = DisplayAdjustment(kelvin: 2810.5, deepRed: 0, brightness: 0.63)
        #expect(model.displayedAdjustment == b)
        model.send(.selectDisplay("A"))
        #expect(model.displayedAdjustment == manual)
        // Excluded, disabled or paused by an exception: still the value the sliders edit.
        model.send(.selectDisplay("B"))
        model.send(.setDisplayExcluded("B", true))
        #expect(model.displayedAdjustment == b)
        model.send(.addException(Self.photoshop))
        model.send(.frontmostAppChanged(Self.photoshop.bundleID))
        #expect(model.displayedAdjustment == b)
        model.send(.disable(.indefinitely))
        #expect(model.displayedAdjustment == b)
        // Sync on: the global value again.
        model.send(.setSyncDisplays(true))
        #expect(model.displayedAdjustment == manual)
    }

    /// The default selection is the menu bar display. An offline selection falls back to it, else to
    /// the first online display, so the sliders never edit a display that is not connected.
    @Test func selectionFallsBackFromOfflineDisplay() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.menuBarDisplayID = { 2 }
        model.start()
        #expect(model.state.selectedDisplay == "B")
        #expect(model.onlineDisplays.map(\.key) == ["A", "B"])
        model.send(.setSyncDisplays(false))
        model.send(.setKelvin(2810.5))
        #expect(model.state.config.displays["B"]?.override?.adjustment.kelvin == 2810.5)

        let removed = out.displays.removeLast()
        model.handle(.displaysChanged)
        #expect(model.onlineDisplays.map(\.key) == ["A"])
        #expect(model.state.selectedDisplay == "A")  // the menu bar display is offline: first online
        #expect(model.displayedAdjustment == model.state.config.manual)
        model.send(.setBrightness(0.41))
        #expect(model.state.config.displays["A"]?.override?.adjustment.brightness == 0.41)
        #expect(model.state.config.displays["B"]?.override?.adjustment == DisplayAdjustment(kelvin: 2810.5, deepRed: 0, brightness: 0.63))

        model.send(.selectDisplay("B"))  // offline
        #expect(model.state.selectedDisplay == "A")

        model.send(.forgetDisplay("B"))
        #expect(model.state.config.displays["B"] == nil)
        #expect(model.saveIsPending)

        out.displays.append(removed)
        model.handle(.displaysChanged)
        #expect(model.state.selectedDisplay == "A")  // an online selection is kept
    }

    /// Ruling M3-12: a display edited before it was remembered is stored with its live name, not its key.
    /// Start still remembers nothing (M3-9).
    @Test func editingAnUnrememberedDisplayRemembersItsName() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.start()
        #expect(model.state.config.displays.isEmpty)
        model.send(.setDisplayRenderer("B", .overlay))
        #expect(model.state.config.displays["B"] == DisplaySettings(name: "Fake B", renderer: .overlay))
        model.send(.setDisplayExcluded("A", true))
        #expect(model.state.config.displays["A"] == DisplaySettings(name: "Fake A", excluded: true))
    }

    @Test func perDisplayEditRemembersTheSelectedDisplay() throws {
        let out = twoDisplays()
        let model = try manualModel(out)
        model.menuBarDisplayID = { 2 }
        model.start()
        model.send(.setSyncDisplays(false))
        model.send(.stepWarmer)
        #expect(model.state.config.displays["B"]?.name == "Fake B")
        #expect(model.state.config.displays["B"]?.override != nil)
        #expect(model.state.config.displays["A"] == nil)  // not edited, not remembered
        // An offline, unknown display is not online, so nothing is invented for it.
        model.send(.setDisplayExcluded("Z", true))
        #expect(model.state.config.displays["Z"]?.name == "Z")
    }

    /// Carbon hotkeys see a combo before the recorder does, so recording suspends all but the reset.
    @Test func recordingSuspendsShortcutsButTheReset() throws {
        let model = try manualModel(twoDisplays())
        model.beginShortcutRecording()  // no registrar (tests, M1): nothing happens
        model.endShortcutRecording()
        let calls = Box<[[ShortcutAction: KeyCombo]]>([])
        model.shortcutRegistrar = { bindings in
            calls.value.append(bindings)
            return AppModel.ShortcutRegistration(
                failed: Set(bindings.keys).intersection([.warmer, .emergencyReset]).subtracting([.emergencyReset]),
                emergencyFellBack: false)
        }
        model.registerShortcuts()
        model.start()
        #expect(model.shortcutFailures == [.warmer])

        model.beginShortcutRecording()
        #expect(calls.value.count == 2)
        #expect(calls.value.last == [.emergencyReset: Shortcuts.defaults[.emergencyReset]!])
        #expect(model.shortcutFailures == [.warmer])  // not attempted, so still reported
        model.beginShortcutRecording()
        #expect(calls.value.count == 2)

        let k = KeyCombo(keyCode: 0x28, modifiers: KeyCombo.controlKey | KeyCombo.cmdKey)
        model.send(.setShortcut(.cooler, k))  // committed while still recording
        #expect(calls.value.count == 3)
        #expect(calls.value.last == [.emergencyReset: Shortcuts.defaults[.emergencyReset]!])

        model.endShortcutRecording()
        #expect(calls.value.count == 4)
        var expected = Shortcuts.defaults
        expected[.cooler] = k
        #expect(calls.value.last == expected)
        model.endShortcutRecording()
        #expect(calls.value.count == 4)
    }
}

final class Box<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}
