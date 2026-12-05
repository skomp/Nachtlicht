import Foundation
import NachtlichtCore
import NachtlichtPlatform
import Testing

@testable import NachtlichtUI

@MainActor
final class FakeOutput: DisplayOutput {
    var applied: [ChannelGains] = []
    var restoreCalls = 0
    func apply(_ gains: ChannelGains) { applied.append(gains) }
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
    private func tempStore() -> ConfigStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nachtlicht-ui-\(UUID().uuidString)")
        TempDirs.shared.add(dir)
        return ConfigStore(directory: dir)
    }

    @Test func appliesOnSend() {
        let out = FakeOutput()
        let model = AppModel(store: tempStore(), output: out, startDisabled: false)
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
        let model = AppModel(store: store, output: out, startDisabled: true)
        #expect(store.load().config.disabledIndefinitely)
        #expect(out.applied.isEmpty)
        model.start()
        #expect(out.applied.first == .identity)
        #expect(model.state.isDisabled(at: Date()))
    }

    @Test func emergencyResetSavesImmediately() {
        let store = tempStore()
        let model = AppModel(store: store, output: FakeOutput(), startDisabled: false)
        model.start()
        model.send(.emergencyReset)
        #expect(store.load().config.disabledIndefinitely)
    }

    @Test func emergencyResetRestoresEvenWhenAlreadyDisabled() {
        let out = FakeOutput()
        let model = AppModel(store: tempStore(), output: out, startDisabled: true)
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
            store: tempStore(), output: FakeOutput(), clock: { now }, startDisabled: false)
        model.start()
        model.send(.setAutomatic(false))
        #expect(model.scheduledEvaluation == nil)
        model.send(.disable(.minutes(15)))
        #expect(model.scheduledEvaluation == now.addingTimeInterval(15 * 60))
    }

    @Test func resetAllSettingsRestoresDefaults() {
        let store = tempStore()
        let out = FakeOutput()
        let model = AppModel(store: store, output: out, startDisabled: false)
        model.start()
        model.send(.setKelvin(2700))
        model.send(.setBrightness(0.74))
        model.send(.emergencyReset)
        model.resetAllSettings()
        #expect(model.state.config == .defaults)
        #expect(store.load().config == .defaults)
        #expect(out.applied.last == AppState(config: .defaults).effectiveGains(at: Date(), calendar: .current))
    }

    @Test func debouncedSaveFlushes() {
        let store = tempStore()
        let model = AppModel(store: store, output: FakeOutput(), startDisabled: false)
        model.start()
        model.send(.setAutomatic(false))
        model.send(.setBrightness(0.74))
        model.flushPendingSave()
        #expect(store.load().config.manual.brightness == 0.74)
    }
}
