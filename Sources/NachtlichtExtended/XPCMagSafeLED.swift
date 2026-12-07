import Foundation
import NachtlichtCore
import NachtlichtLEDShared
import Observation
import os

private let log = Logger(subsystem: "io.github.skomp.nachtlicht", category: "MagSafeLED")

/// The Extended app's client of the MagSafe LED helper (`io.github.skomp.nachtlicht.led-helper`, a root
/// launch daemon the pkg installs only when "MagSafe LED control" is chosen). Without the helper every
/// message fails and `isAvailable` stays false, so no MagSafe UI appears.
/// The helper forgets this app's wish when the connection ends, so the wish is sent again after the
/// connection was interrupted (helper restarted) or re-created.
@MainActor @Observable
public final class XPCMagSafeLED: MagSafeLEDControl {
    public private(set) var isAvailable = false
    @ObservationIgnored private var connection: NSXPCConnection?
    /// The last wish; re-sent on a new or interrupted connection.
    @ObservationIgnored private var wantedOff = false
    /// True when the helper may have lost the wish (new connection, interruption).
    @ObservationIgnored private var needsResend = false

    public init() {}

    public func refreshAvailability() {
        let wasAvailable = isAvailable
        let proxy = helper { [weak self] error in
            log.info("helper not answering: \(error.localizedDescription, privacy: .public)")
            Task { @MainActor in self?.isAvailable = false }
        }
        let reply: @Sendable (Bool) -> Void = { [weak self] ok in
            Task { @MainActor in
                guard let self else { return }
                self.isAvailable = ok
                if ok, !wasAvailable { log.info("helper available") }
                if ok, self.needsResend { self.send() }
            }
        }
        proxy?.ping(reply: reply)
    }

    public func setOff(_ off: Bool) {
        wantedOff = off
        send()
    }

    private func send() {
        let off = wantedOff
        let proxy = helper { error in
            log.info("setLEDOff(\(off, privacy: .public)) not delivered: \(error.localizedDescription, privacy: .public)")
        }
        needsResend = false  // after `helper`, which flags a new connection
        let reply: @Sendable (Bool) -> Void = { ok in
            if !ok { log.error("helper could not write the LED (off: \(off, privacy: .public))") }
        }
        proxy?.setLEDOff(off, reply: reply)
    }

    /// The remote proxy, creating the connection if needed.
    private func helper(onError: @escaping @Sendable (any Error) -> Void) -> LEDHelperProtocol? {
        let c = connection ?? makeConnection()
        return c.remoteObjectProxyWithErrorHandler(onError) as? LEDHelperProtocol
    }

    private func makeConnection() -> NSXPCConnection {
        let c = NSXPCConnection(machServiceName: LEDHelper.machServiceName, options: .privileged)
        c.remoteObjectInterface = NSXPCInterface(with: LEDHelperProtocol.self)
        c.interruptionHandler = { [weak self] in
            // The helper exited (crash or restart) and forgot the wish; launchd starts it again on the
            // next message, so send the wish again if it was "off".
            Task { @MainActor in
                guard let self else { return }
                log.info("helper connection interrupted")
                self.needsResend = true
                if self.wantedOff { self.send() }
            }
        }
        c.invalidationHandler = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.connection = nil
                self.needsResend = true
                self.isAvailable = false
            }
        }
        c.resume()
        connection = c
        needsResend = needsResend || wantedOff
        return c
    }
}
