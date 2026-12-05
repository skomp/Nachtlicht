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

    @ObservationIgnored private let store: ConfigStore
    @ObservationIgnored private let output: DisplayOutput
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var timer: DispatchSourceTimer?
    @ObservationIgnored private var pendingSave: DispatchWorkItem?
    @ObservationIgnored private var hotKey: EmergencyHotKey?
    @ObservationIgnored private var terminationObserver: (any NSObjectProtocol)?
    /// True once the live app has tried to register the emergency hotkey.
    @ObservationIgnored public private(set) var hotKeyAttempted = false
    /// True when the emergency hotkey is registered (false when none was attempted, e.g. in tests).
    public var hotKeyRegistered: Bool { hotKey?.isRegistered ?? false }
    /// The date the single evaluation timer is armed for, if any.
    @ObservationIgnored private(set) var scheduledEvaluation: Date?

    /// Applies nothing and installs no hooks: call `start()` once the emergency hotkey is in place.
    public init(
        store: ConfigStore,
        output: DisplayOutput,
        clock: @escaping () -> Date = Date.init,
        calendar: Calendar = .current,
        startDisabled: Bool
    ) {
        self.store = store
        self.output = output
        self.clock = clock
        self.calendar = calendar
        let loaded = store.load()
        if loaded.recovered {
            log.error("Config was unusable; started with defaults (original kept as config.json.corrupt)")
        }
        var initial = AppState(config: loaded.config)
        if startDisabled {
            initial.reduce(.disable(.indefinitely), now: clock(), calendar: calendar)
        }
        state = initial
        if startDisabled { flushPendingSave(force: true) }
    }

    /// Applies the current state and arms the evaluation timer.
    public func start() {
        applyAndSchedule(now: clock())
    }

    public func send(_ event: AppEvent) {
        let now = clock()
        state.reduce(event, now: now, calendar: calendar)
        applyAndSchedule(now: now)
        if case .emergencyReset = event {
            output.restoreAll()  // unconditional: restores ColorSync even if already disabled
            flushPendingSave(force: true)
        } else {
            scheduleSave()
        }
    }

    /// Restores default settings and applies them.
    public func resetAllSettings() {
        state = AppState(config: .defaults)
        applyAndSchedule(now: clock())
        flushPendingSave(force: true)
    }

    // MARK: Live wiring

    @MainActor public static let live = AppModel.makeLive()

    /// Order matters: the emergency hotkey is registered before the first adjustment is applied.
    @MainActor
    public static func makeLive() -> AppModel {
        let shift = Lifecycle.isShiftHeldNow
        let output = GammaTableOutput()
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Nachtlicht")
        let model = AppModel(
            store: ConfigStore(directory: directory), output: output, startDisabled: shift)
        model.hotKey = EmergencyHotKey { [weak model] in model?.send(.emergencyReset) }
        model.hotKeyAttempted = true
        Lifecycle.installTerminationRestore(output) { [weak model] in model?.flushPendingSave() }
        model.terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak model] _ in
            MainActor.assumeIsolated { model?.flushPendingSave() }
        }
        model.start()
        return model
    }

    // MARK: Internals

    private func applyAndSchedule(now: Date) {
        output.apply(state.effectiveGains(at: now, calendar: calendar))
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
