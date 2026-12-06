import CoreGraphics
import Foundation
import NachtlichtCore
import os

/// Process-lifetime target of the C notification callback; never released.
///
/// The callback never dereferences its observer argument (whether DisplayServices hands back the
/// registered observer was never measured) and reaches this holder through the global below. It reads
/// only `userInfo["value"]`, after checking the CF types (Ruling R8). `@unchecked Sendable` is safe:
/// the only mutable state, `handler`, is `@MainActor`-isolated, and the callback (a background
/// thread) only hops to the main queue before touching it.
private final class BacklightCallbackHolder: @unchecked Sendable {
    @MainActor var handler: (@MainActor (Double?) -> Void)?
    @MainActor func fire(_ value: Double?) { handler?(value) }
}

/// `userInfo["value"]` as a Double, only if userInfo is a CFDictionary and the value a finite CFNumber.
/// Measured: a key press carries the key's target level there. Runs on the callback's thread.
private func notifiedLevel(_ userInfo: CFDictionary?) -> Double? {
    guard let userInfo, CFGetTypeID(userInfo) == CFDictionaryGetTypeID() else { return nil }
    let key = "value" as CFString
    guard let raw = CFDictionaryGetValue(userInfo, Unmanaged.passUnretained(key).toOpaque()) else { return nil }
    let object = Unmanaged<CFTypeRef>.fromOpaque(raw).takeUnretainedValue()
    guard CFGetTypeID(object) == CFNumberGetTypeID() else { return nil }
    var value = 0.0
    guard CFNumberGetValue(unsafeDowncast(object, to: CFNumber.self), .doubleType, &value), value.isFinite else {
        return nil
    }
    return value
}

private let backlightCallbackHolder = BacklightCallbackHolder()

private let backlightLog = Logger(subsystem: "io.github.skomp.nachtlicht.extended", category: "backlight")

/// Built-in display backlight through the private DisplayServices framework.
///
/// Symbols are resolved by name with `dlsym`, so the standard build never links them.
/// Signatures, the notification and its behaviour come from the spike: see
/// docs/spikes/2026-12-06-backlight.md. Only the display with `CGDisplayIsBuiltin` is touched,
/// and its ID is re-resolved on each call because display IDs can change. The init needs only the
/// symbols: a launch with the lid closed still gets a provider, and each call checks that the
/// built-in display is online and can change brightness.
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
    private let canChangeBrightness: CanFn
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
        canChangeBrightness = unsafeBitCast(pCan, to: CanFn.self)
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

    /// The online built-in display, if it can change brightness now.
    private func usableDisplay() -> CGDirectDisplayID? {
        guard let display = Self.builtInDisplay(), canChangeBrightness(display) else { return nil }
        return display
    }

    private static func builtInDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    public func level() -> Double? {
        guard let display = usableDisplay() else { return nil }
        var value: Float = -1
        guard getBrightness(display, &value) == 0, value.isFinite else { return nil }
        return Double(min(max(value, 0), 1))
    }

    @discardableResult
    public func setLevel(_ value: Double) -> Bool {
        guard value.isFinite, let display = usableDisplay() else { return false }
        return setBrightness(display, Float(min(max(value, 0), 1))) == 0
    }

    public func startObservingChanges(_ handler: @escaping @MainActor (Double?) -> Void) -> Bool {
        backlightCallbackHolder.handler = handler
        // A registration that is still live (for example after a failed unregister) is reused,
        // so registrations never stack.
        if isRegistered { return true }
        guard let register, unregister != nil, let display = usableDisplay() else {
            backlightCallbackHolder.handler = nil
            return false
        }
        // Runs on a background thread, up to ~60 times a second under auto-brightness. Never touches
        // the observer; reads the level from userInfo here (it is only valid during the call), then
        // only hops to the main actor.
        let callback: CFNotificationCallback = { _, _, _, _, userInfo in
            let value = notifiedLevel(userInfo)
            DispatchQueue.main.async { MainActor.assumeIsolated { backlightCallbackHolder.fire(value) } }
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
