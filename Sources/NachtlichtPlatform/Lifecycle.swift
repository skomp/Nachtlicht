import AppKit
import Foundation
import os

private let log = Logger(subsystem: "io.github.skomp.nachtlicht", category: "Lifecycle")

@MainActor
public enum Lifecycle {
    private static var signalSources: [any DispatchSourceSignal] = []
    private static var installed = false
    private static var terminationObserver: (any NSObjectProtocol)?

    /// Restores gamma on SIGTERM/SIGINT (then exits) and on normal app termination.
    public static func installTerminationRestore(
        _ output: DisplayOutput, beforeExit: (@MainActor () -> Void)? = nil
    ) {
        guard !installed else { return }
        installed = true
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated {
                    log.notice("Caught signal \(sig); restoring display settings")
                    beforeExit?()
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

    /// Live state: true while Shift is held right now. The app must read it once during launch
    /// to decide whether it was launched with Shift held.
    public static var isShiftHeldNow: Bool {
        NSEvent.modifierFlags.contains(.shift)
    }
}
