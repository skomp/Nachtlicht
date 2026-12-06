import Carbon.HIToolbox
import Foundation
import NachtlichtCore
import os

private let log = Logger(subsystem: "io.github.skomp.nachtlicht", category: "HotKeyCenter")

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
    /// The subset of `failed` whose combo the emergency reset holds (for example its ⌃⌥⌘0 fallback).
    public private(set) var conflictsWithEmergency: Set<ShortcutAction> = []
    private var refs: [(ref: EventHotKeyRef, id: UInt32)] = []
    private let handler: @MainActor (ShortcutAction) -> Void

    public init(handler: @escaping @MainActor (ShortcutAction) -> Void) {
        self.handler = handler
        #if DEBUG
            Self.assertCoreConstantsMatchCarbon()
        #endif
        Self.installEventHandlerIfNeeded()
    }

    /// True when the emergency reset runs on the default combo because the bound one was missing,
    /// unusable or failed to register.
    public private(set) var emergencyFellBack = false

    /// Unregisters everything, then registers `emergencyReset` first and the rest in `allCases` order.
    /// A failed registration is recorded in `failed` and the rest carry on. The emergency reset falls
    /// back once to the default combo, so it is only in `failed` when the default fails too.
    public func register(_ bindings: [ShortcutAction: KeyCombo]) {
        unregisterAll()
        let plan = HotKeyPlan.make(bindings)
        failed = plan.preFailed
        conflictsWithEmergency = plan.conflictsWithEmergency
        emergencyFellBack = plan.emergencyFellBack
        Self.installEventHandlerIfNeeded()  // retries a failed install
        guard Self.handlerInstalled else {
            // Hotkeys would register but never be delivered: report every one as unavailable.
            log.error("No hotkey event handler; every shortcut is unavailable")
            failed = Set(bindings.keys).union([.emergencyReset])
            return
        }
        var resetCombo: KeyCombo?
        for (action, combo) in plan.attempts {
            if combo == resetCombo {  // the reset took this combo in its Carbon-level fallback
                failed.insert(action)
                conflictsWithEmergency.insert(action)
                continue
            }
            if tryRegister(action, combo) {
                if action == .emergencyReset { resetCombo = combo }
                continue
            }
            if action == .emergencyReset, let retry = plan.retryCombo, retry != combo,
                tryRegister(action, retry)
            {
                resetCombo = retry
                emergencyFellBack = true
                continue
            }
            failed.insert(action)
        }
    }

    private func tryRegister(_ action: ShortcutAction, _ combo: KeyCombo) -> Bool {
        let id = Self.nextID
        Self.nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode, combo.modifiers, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            log.error("RegisterEventHotKey failed for \(action.rawValue) (OSStatus \(status)); key may be taken")
            return false
        }
        refs.append((ref, id))
        let handler = self.handler
        Self.routes[id] = { handler(action) }
        return true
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

/// The pure decision logic of `HotKeyCenter.register`. It makes no Carbon calls.
struct HotKeyPlan {
    var attempts: [(action: ShortcutAction, combo: KeyCombo)] = []
    /// Actions rejected before reaching Carbon: weak modifiers or a combo already in use.
    var preFailed: Set<ShortcutAction> = []
    /// The subset of `preFailed` rejected because the emergency reset uses the combo.
    var conflictsWithEmergency: Set<ShortcutAction> = []
    /// Set when the reset already uses the default because the bound combo was missing or unusable.
    var emergencyFellBack = false
    /// The default reset combo to retry once if the first reset registration fails at Carbon.
    var retryCombo: KeyCombo?

    /// A global hotkey needs at least one of control, option or command. Shift alone would grab typing.
    static func isUsable(_ combo: KeyCombo) -> Bool {
        combo.modifiers & (KeyCombo.controlKey | KeyCombo.optionKey | KeyCombo.cmdKey) != 0
    }

    static func make(_ bindings: [ShortcutAction: KeyCombo]) -> HotKeyPlan {
        var plan = HotKeyPlan()
        let fallback = Shortcuts.defaults[.emergencyReset]!
        var used = Set<KeyCombo>()
        var reset = bindings[.emergencyReset] ?? fallback
        if !isUsable(reset) || bindings[.emergencyReset] == nil {
            reset = fallback
            plan.emergencyFellBack = true
        }
        plan.retryCombo = fallback
        plan.attempts.append((.emergencyReset, reset))
        used.insert(reset)
        for action in ShortcutAction.allCases where action != .emergencyReset {
            guard let combo = bindings[action] else { continue }
            if !isUsable(combo) || !used.insert(combo).inserted {
                plan.preFailed.insert(action)
                if combo == reset { plan.conflictsWithEmergency.insert(action) }
                continue
            }
            plan.attempts.append((action, combo))
        }
        return plan
    }
}
