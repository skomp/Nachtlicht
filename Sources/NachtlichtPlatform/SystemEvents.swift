import AppKit
import Foundation

public enum SystemEvent: Sendable {
    /// The machine or the displays go to sleep.
    case sleep
    case wake, sessionActive, displaysChanged, clockChanged
}

/// Observes sleep, wake, session, display and clock notifications and forwards them as `SystemEvent`s.
/// The caller must retain it; deinit removes the observers.
@MainActor
public final class SystemEvents {
    private var tokens: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    public init(handler: @escaping @MainActor (SystemEvent) -> Void) {
        let workspace = NSWorkspace.shared.notificationCenter
        let defaults = NotificationCenter.default
        observe(workspace, NSWorkspace.willSleepNotification, .sleep, handler)
        observe(workspace, NSWorkspace.screensDidSleepNotification, .sleep, handler)
        observe(workspace, NSWorkspace.didWakeNotification, .wake, handler)
        observe(workspace, NSWorkspace.screensDidWakeNotification, .wake, handler)
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification, .sessionActive, handler)
        observe(defaults, NSApplication.didChangeScreenParametersNotification, .displaysChanged, handler)
        observe(defaults, .NSSystemClockDidChange, .clockChanged, handler)
        observe(defaults, .NSSystemTimeZoneDidChange, .clockChanged, handler)
        observe(defaults, .NSCalendarDayChanged, .clockChanged, handler)
    }

    private func observe(
        _ center: NotificationCenter, _ name: Notification.Name, _ event: SystemEvent,
        _ handler: @escaping @MainActor (SystemEvent) -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler(event) }
        }
        tokens.append((center, token))
    }

    isolated deinit {
        for entry in tokens { entry.center.removeObserver(entry.token) }
    }
}
