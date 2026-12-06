import Foundation
import NachtlichtCore

/// Ambient light sensor read through the private IOHIDEventSystemClient API.
///
/// Symbols are resolved by name with `dlsym`, so the standard build never links them.
/// Function signatures, the matching dictionary and the event constants come from the
/// spike: see docs/spikes/2026-12-06-backlight.md. A read costs about 0.27 ms.
@MainActor
public final class HIDAmbientLightSource: AmbientLightSource {
    private typealias CreateFn = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias SetMatchingFn = @convention(c) (AnyObject, CFDictionary) -> Void
    private typealias CopyServicesFn = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias CopyEventFn = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias FloatFn = @convention(c) (AnyObject, Int32) -> Double

    /// kIOHIDEventTypeAmbientLightSensor
    private static let eventType: Int64 = 12
    /// IOHIDEventFieldBase(kIOHIDEventTypeAmbientLightSensor): the lux field.
    private static let luxField: Int32 = 12 << 16

    private let copyEvent: CopyEventFn
    private let getFloat: FloatFn
    // Kept alive: the service belongs to the client.
    private let client: AnyObject
    private let service: AnyObject

    public init?() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
              let pCreate = dlsym(handle, "IOHIDEventSystemClientCreate"),
              let pMatch = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
              let pServices = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
              let pEvent = dlsym(handle, "IOHIDServiceClientCopyEvent"),
              let pFloat = dlsym(handle, "IOHIDEventGetFloatValue")
        else { return nil }
        let create = unsafeBitCast(pCreate, to: CreateFn.self)
        let setMatching = unsafeBitCast(pMatch, to: SetMatchingFn.self)
        let copyServices = unsafeBitCast(pServices, to: CopyServicesFn.self)
        guard let client = create(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
        setMatching(client, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 4] as CFDictionary)
        guard let services = copyServices(client)?.takeRetainedValue() as? [AnyObject],
              let service = services.first
        else { return nil }
        self.client = client
        self.service = service
        self.copyEvent = unsafeBitCast(pEvent, to: CopyEventFn.self)
        self.getFloat = unsafeBitCast(pFloat, to: FloatFn.self)
    }

    public func readLux() -> Double? {
        guard let event = copyEvent(service, Self.eventType, 0, 0)?.takeRetainedValue() else { return nil }
        return getFloat(event, Self.luxField)
    }
}
