import Foundation
import IOKit

/// True if some framebuffer is not marked external: its dictionary lacks `external` or has it false.
/// Decided from the IORegistry, not `hw.model` (Ruling P1: Apple Silicon laptops report `MacNN,N`).
public func builtInPanelPresent(framebuffers: [[String: Any]]) -> Bool {
    framebuffers.contains { framebuffer in
        switch framebuffer["external"] {
        case nil: return true
        case let flag as Bool: return !flag
        case let number as NSNumber: return !number.boolValue
        default: return false
        }
    }
}

/// Whether this Mac has a built-in panel, from the `external` property of each
/// `IOMobileFramebuffer` service. The framebuffer stays registered with the lid closed.
public func hasBuiltInPanel() -> Bool {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching("IOMobileFramebuffer"), &iterator) == KERN_SUCCESS
    else { return false }
    defer { IOObjectRelease(iterator) }

    var framebuffers: [[String: Any]] = []
    while case let service = IOIteratorNext(iterator), service != 0 {
        defer { IOObjectRelease(service) }
        var entry: [String: Any] = [:]
        if let value = IORegistryEntryCreateCFProperty(
            service, "external" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        {
            entry["external"] = value
        }
        framebuffers.append(entry)
    }
    return builtInPanelPresent(framebuffers: framebuffers)
}
