import AppKit
import Foundation
import os

private let log = Logger(subsystem: "local.nachtlicht", category: "Lifecycle")

@MainActor
public enum Lifecycle {
    private static var signalSources: [any DispatchSourceSignal] = []
    private static var terminationObserver: (any NSObjectProtocol)?

    /// Restores gamma on SIGTERM/SIGINT (then exits) and on normal app termination.
    public static func installTerminationRestore(_ output: DisplayOutput) {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated {
                    log.notice("Caught signal \(sig); restoring display settings")
                    output.restoreAll()
                    exit(0)
                }
            }
            source.resume()
            signalSources.append(source)
        }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { output.restoreAll() }
        }
    }

    /// True when Shift is held at the time of reading (call at startup).
    public static var launchedWithShift: Bool {
        NSEvent.modifierFlags.contains(.shift)
    }
}
