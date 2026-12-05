import Carbon.HIToolbox
import Foundation
import NachtlichtCore
import os

private let log = Logger(subsystem: "local.nachtlicht", category: "HotKeyCenter")

/// Registers the global hotkeys for every `ShortcutAction` and invokes `handler` on the main actor.
/// The caller must retain it for the app's lifetime; deallocation unregisters all hotkeys.
@MainActor
public final class HotKeyCenter {
    private static var routes: [UInt32: @MainActor () -> Void] = [:]
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false
    fileprivate static let signature: OSType = 0x4E4C_4B59  // 'NLKY'

    /// Actions whose registration failed (for example the key is taken) in the last `register`.
    public private(set) var failed: Set<ShortcutAction> = []
    private var refs: [(ref: EventHotKeyRef, id: UInt32)] = []
    private let handler: @MainActor (ShortcutAction) -> Void

    public init(handler: @escaping @MainActor (ShortcutAction) -> Void) {
        self.handler = handler
        #if DEBUG
            Self.assertCoreConstantsMatchCarbon()
        #endif
        Self.installEventHandlerIfNeeded()
    }

    /// Unregisters everything, then registers `emergencyReset` first and the rest in `allCases` order.
    /// A failed registration is recorded in `failed` and the rest carry on.
    public func register(_ bindings: [ShortcutAction: KeyCombo]) {
        unregisterAll()
        failed = []
        let ordered = [ShortcutAction.emergencyReset] + ShortcutAction.allCases.filter { $0 != .emergencyReset }
        for action in ordered {
            guard let combo = bindings[action] else { continue }
            let id = Self.nextID
            Self.nextID += 1
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                combo.keyCode, combo.modifiers, EventHotKeyID(signature: Self.signature, id: id),
                GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append((ref, id))
                let handler = self.handler
                Self.routes[id] = { handler(action) }
            } else {
                failed.insert(action)
                log.error("RegisterEventHotKey failed for \(action.rawValue) (OSStatus \(status)); key may be taken")
            }
        }
    }

    private func unregisterAll() {
        for entry in refs {
            UnregisterEventHotKey(entry.ref)
            Self.routes[entry.id] = nil
        }
        refs = []
    }

    isolated deinit {
        unregisterAll()
    }

    #if DEBUG
        private static func assertCoreConstantsMatchCarbon() {
            assert(KeyCombo.cmdKey == UInt32(cmdKey))
            assert(KeyCombo.shiftKey == UInt32(shiftKey))
            assert(KeyCombo.optionKey == UInt32(optionKey))
            assert(KeyCombo.controlKey == UInt32(controlKey))
            let expected: [ShortcutAction: Int] = [
                .emergencyReset: kVK_ANSI_0, .toggleDisable: kVK_ANSI_P, .warmer: kVK_LeftArrow,
                .cooler: kVK_RightArrow, .brighter: kVK_UpArrow, .dimmer: kVK_DownArrow,
                .toggleDeepRed: kVK_ANSI_D,
            ]
            for (action, code) in expected {
                assert(Shortcuts.defaults[action]?.keyCode == UInt32(code), "default key code for \(action)")
            }
        }
    #endif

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
            guard status == noErr, hotKeyID.signature == HotKeyCenter.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let id = hotKeyID.id
            DispatchQueue.main.async {
                MainActor.assumeIsolated { HotKeyCenter.routes[id]?() }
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
