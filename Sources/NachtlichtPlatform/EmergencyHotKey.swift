import Carbon.HIToolbox
import Foundation
import os

private let log = Logger(subsystem: "local.nachtlicht", category: "EmergencyHotKey")

/// Global hotkey (default control-option-command-0) that invokes `handler` on the main actor.
/// The caller must retain it for the app's lifetime; deallocation unregisters the hotkey.
@MainActor
public final class EmergencyHotKey {
    private static var handlers: [UInt32: @MainActor () -> Void] = [:]
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false
    fileprivate static let signature: OSType = 0x4E4C_4B59  // 'NLKY'

    /// False when registration failed (for example the key is taken).
    public private(set) var isRegistered = false
    private var hotKeyRef: EventHotKeyRef?
    private let id: UInt32

    public init(handler: @escaping @MainActor () -> Void) {
        id = Self.nextID
        Self.nextID += 1
        Self.installEventHandlerIfNeeded()

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_0),
            UInt32(controlKey | optionKey | cmdKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref)
        if status == noErr, let ref {
            hotKeyRef = ref
            isRegistered = true
            Self.handlers[id] = handler
        } else {
            log.error("RegisterEventHotKey failed (OSStatus \(status)); key may be taken")
        }
    }

    isolated deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        Self.handlers[id] = nil
    }

    private static func installEventHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // C callback: no captured context. Routes by hotkey id through the static registry.
        let callback: EventHandlerUPP = { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr, hotKeyID.signature == EmergencyHotKey.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let id = hotKeyID.id
            DispatchQueue.main.async {
                MainActor.assumeIsolated { EmergencyHotKey.handlers[id]?() }
            }
            return noErr
        }
        let status = InstallEventHandler(GetApplicationEventTarget(), callback, 1, &spec, nil, nil)
        if status == noErr {
            handlerInstalled = true
        } else {
            log.error("InstallEventHandler failed (OSStatus \(status))")
        }
    }
}
