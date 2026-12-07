// The MagSafe LED helper: a root launch daemon (installed by the Extended pkg's optional
// "MagSafe LED control" component) that writes the SMC key ACLC for Nachtlicht Extended.
// It writes only 0x01 (off) and 0x00 (system), keeps the LED off only while some connected app wants it off,
// hands it back when the last such connection ends (quit or crash), and re-applies "off" after power-source
// changes, because macOS resets the LED on replug.
import CSMC
import Foundation
import IOKit.ps
import NachtlichtLEDShared
import Synchronization
import os

private let log = Logger(subsystem: "io.github.skomp.nachtlicht", category: "LEDHelper")

final class LEDController: Sendable {
    static let shared = LEDController()

    private struct State {
        var aggregator = LEDAggregator()
        var nextConnection = 0
    }

    private let state = Mutex(State())

    func newConnectionID() -> Int {
        state.withLock { s in
            s.nextConnection += 1
            return s.nextConnection
        }
    }

    /// Records a connection's wish and writes if the LED must change. True when the write succeeded or
    /// none was needed.
    func set(_ connection: Int, off: Bool) -> Bool {
        state.withLock { s in
            s.aggregator.set(connection, off: off)
            log.info("connection \(connection) wants \(off ? "off" : "system", privacy: .public)")
            return Self.flush(&s.aggregator)
        }
    }

    func remove(_ connection: Int) {
        state.withLock { s in
            s.aggregator.remove(connection)
            log.info("connection \(connection) ended")
            _ = Self.flush(&s.aggregator)
        }
    }

    /// Hands the LED back to macOS, whatever was written before. At start (a previous run may have died
    /// with the LED off) and on SIGTERM (launchctl bootout during an upgrade or uninstall).
    func handBack(reason: String) {
        state.withLock { s in
            if Self.write(.system) { s.aggregator.didWrite(.system) }
            log.info("handed back to system (\(reason, privacy: .public))")
        }
    }

    /// After a power-source change: macOS may have reset the LED (it does on replug), so write "off"
    /// again now, after 1 s and after 5 s, but only while some connection wants it off.
    func powerSourceChanged() {
        for delay in LEDAggregator.reapplyDelays {
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) {
                LEDController.shared.reapply(after: delay)
            }
        }
    }

    private func reapply(after delay: Double) {
        state.withLock { s in
            guard s.aggregator.reappliesAfterPowerChange else { return }
            var value: UInt8 = 0
            var kr: Int32 = 0
            var result: UInt8 = 0
            if nl_smc_read_aclc(&value, &kr, &result) == 0, value == LEDValue.off.rawValue { return }
            log.info("power change +\(delay, privacy: .public) s: ACLC read \(value, privacy: .public), writing off")
            if Self.write(.off) { s.aggregator.didWrite(.off) }
        }
    }

    /// Writes the pending value, if any.
    private static func flush(_ a: inout LEDAggregator) -> Bool {
        guard let value = a.pendingWrite else { return true }
        guard write(value) else { return false }
        a.didWrite(value)
        return true
    }

    private static func write(_ value: LEDValue) -> Bool {
        var kr: Int32 = 0
        var result: UInt8 = 0
        let ok = nl_smc_write_aclc(value.rawValue, &kr, &result) == 0
        if ok {
            log.info("wrote ACLC=\(value.rawValue, privacy: .public)")
        } else {
            log.error(
                "write ACLC=\(value.rawValue, privacy: .public) failed: kr=\(kr, privacy: .public) result=\(result, privacy: .public)"
            )
        }
        return ok
    }
}

/// One per connection; the connection's ID keys its wish.
final class LEDSession: NSObject, LEDHelperProtocol {
    private let connection: Int

    init(connection: Int) { self.connection = connection }

    func ping(reply: @escaping (Bool) -> Void) { reply(true) }

    func setLEDOff(_ off: Bool, reply: @escaping (Bool) -> Void) {
        reply(LEDController.shared.set(connection, off: off))
    }
}

/// Accepts every caller (spec: with ad-hoc signing there is no team ID to check, and the worst a local
/// process can do is darken or restore an LED).
final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let id = LEDController.shared.newConnectionID()
        connection.exportedInterface = NSXPCInterface(with: LEDHelperProtocol.self)
        connection.exportedObject = LEDSession(connection: id)
        connection.invalidationHandler = { LEDController.shared.remove(id) }
        connection.interruptionHandler = { LEDController.shared.remove(id) }
        connection.resume()
        log.info("connection \(id) accepted from pid \(connection.processIdentifier, privacy: .public)")
        return true
    }
}

LEDController.shared.handBack(reason: "start")

signal(SIGTERM, SIG_IGN)
let sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
sigterm.setEventHandler {
    LEDController.shared.handBack(reason: "SIGTERM")
    exit(0)
}
sigterm.resume()

if let source = IOPSNotificationCreateRunLoopSource({ _ in LEDController.shared.powerSourceChanged() }, nil)?
    .takeRetainedValue()
{
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
} else {
    log.error("no power-source notifications; replug will leave the LED to macOS")
}

let delegate = ListenerDelegate()
let listener = NSXPCListener(machServiceName: LEDHelper.machServiceName)
listener.delegate = delegate
listener.resume()
log.info("listening on \(LEDHelper.machServiceName, privacy: .public)")
RunLoop.main.run()
