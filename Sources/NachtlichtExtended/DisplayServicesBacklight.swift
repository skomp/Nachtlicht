import CoreGraphics
import Foundation
import NachtlichtCore
import os

/// Process-lifetime target of the C notification callback; never released.
///
/// The callback ignores all its arguments (whether DisplayServices hands back the registered
/// observer was never measured) and reaches this holder through the global below. `@unchecked
/// Sendable` is safe: the only mutable state, `handler`, is `@MainActor`-isolated, and the
/// callback (a background thread) only hops to the main queue before touching it.
private final class BacklightCallbackHolder: @unchecked Sendable {
    @MainActor var handler: (@MainActor () -> Void)?
    @MainActor func fire() { handler?() }
}

private let backlightCallbackHolder = BacklightCallbackHolder()

private let backlightLog = Logger(subsystem: "local.nachtlicht.extended", category: "backlight")

/// Built-in display backlight through the private DisplayServices framework.
///
/// Symbols are resolved by name with `dlsym`, so the standard build never links them.
/// Signatures, the notification and its behaviour come from the spike: see
/// docs/spikes/2026-12-06-backlight.md. Only the display with `CGDisplayIsBuiltin` is touched,
/// and its ID is re-resolved on each call because display IDs can change.
@MainActor
public final class DisplayServicesBacklight: BacklightControl {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanFn = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias RegisterFn = @convention(c) (CGDirectDisplayID, UnsafeMutableRawPointer?, CFNotificationCallback) -> Int32
    // The unregister signature is inferred (same display and observer as register), not probed.
    private typealias UnregisterFn = @convention(c) (CGDirectDisplayID, UnsafeMutableRawPointer?) -> Int32

    private let getBrightness: GetFn
    private let setBrightness: SetFn
    private let register: RegisterFn?
    private let unregister: UnregisterFn?

    /// True while a registration is live, including after a failed unregister.
    private var isRegistered = false
    /// Display used at registration; unregistering needs the same one.
    private var registeredDisplay: CGDirectDisplayID = 0
    /// Identity token only, passed to register and unregister. Never dereferenced or released.
    private static let observerToken = UnsafeMutableRawPointer(Unmanaged.passUnretained(backlightCallbackHolder).toOpaque())

    public init?() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let pGet = dlsym(handle, "DisplayServicesGetBrightness"),
              let pSet = dlsym(handle, "DisplayServicesSetBrightness"),
              let pCan = dlsym(handle, "DisplayServicesCanChangeBrightness")
        else { return nil }
        guard let display = Self.builtInDisplay(),
              unsafeBitCast(pCan, to: CanFn.self)(display)
        else { return nil }
        getBrightness = unsafeBitCast(pGet, to: GetFn.self)
        setBrightness = unsafeBitCast(pSet, to: SetFn.self)
        // Optional: without them the caller polls.
        register = dlsym(handle, "DisplayServicesRegisterForBrightnessChangeNotifications")
            .map { unsafeBitCast($0, to: RegisterFn.self) }
        unregister = dlsym(handle, "DisplayServicesUnregisterForBrightnessChangeNotifications")
            .map { unsafeBitCast($0, to: UnregisterFn.self) }
    }

    isolated deinit {
        stopObservingChanges()
    }

    private static func builtInDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    public func level() -> Double? {
        guard let display = Self.builtInDisplay() else { return nil }
        var value: Float = -1
        guard getBrightness(display, &value) == 0, value.isFinite else { return nil }
        return Double(min(max(value, 0), 1))
    }

    @discardableResult
    public func setLevel(_ value: Double) -> Bool {
        guard value.isFinite, let display = Self.builtInDisplay() else { return false }
        return setBrightness(display, Float(min(max(value, 0), 1))) == 0
    }

    public func startObservingChanges(_ handler: @escaping @MainActor () -> Void) -> Bool {
        backlightCallbackHolder.handler = handler
        // A registration that is still live (for example after a failed unregister) is reused,
        // so registrations never stack.
        if isRegistered { return true }
        guard let register, unregister != nil, let display = Self.builtInDisplay() else {
            backlightCallbackHolder.handler = nil
            return false
        }
        // Runs on a background thread, up to ~60 times a second under auto-brightness.
        // Ignores every argument; only hops to the main actor.
        let callback: CFNotificationCallback = { _, _, _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { backlightCallbackHolder.fire() } }
        }
        guard register(display, Self.observerToken, callback) == 0 else {
            backlightCallbackHolder.handler = nil
            return false
        }
        isRegistered = true
        registeredDisplay = display
        return true
    }

    public func stopObservingChanges() {
        // Clear the handler first: a callback already in flight then finds nothing to call.
        backlightCallbackHolder.handler = nil
        guard isRegistered, let unregister else { return }
        let rc = unregister(registeredDisplay, Self.observerToken)
        if rc == 0 {
            isRegistered = false
        } else {
            // Signature is inferred, not probed. The registration is assumed live and reused.
            backlightLog.debug("DisplayServices unregister returned \(rc)")
        }
    }
}
