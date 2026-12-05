import AppKit
import CoreGraphics
import Foundation
import NachtlichtCore

/// One window colour at one alpha. Over an encoded pixel x, each channel shows `(1 - alpha) * x + alpha * colour`.
public struct OverlayColors: Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var alpha: Double

    /// What a pixel with encoded channel value `x` looks like under the overlay (alpha blending, encoded space).
    public func composite(_ x: Double, channel: KeyPath<OverlayColors, Double>) -> Double {
        (1 - alpha) * x + alpha * self[keyPath: channel]
    }
}

/// The most opaque an overlay may become, so the screen stays readable.
public let overlayMaxAlpha = 0.85
/// The most the overlay may lift black, per channel (`alpha * colour`).
public let overlayMaxBlackLift = 0.15

/// Maps gamma-table gains to one overlay colour and alpha (pure). Ruling M3-5.
///
/// The gamma table and alpha blending both act on encoded values, and the gains are the factors the table
/// applies to encoded white, so the target is a composite white of `gains`. A window with colour C at alpha a
/// shows white as `(1 - a) + a*C` and black as `a*C`. Per channel, white `w = (1 - a) + lift`, with the black
/// lift `a*C` in [0, 0.15] and a <= 0.85. So white can only be in [1 - a, 1 - a + 0.15]: an exact match needs
/// `a >= 1 - min(gains)`, which the limits forbid for deep warm tints. Where they bind, alpha is the
/// cap and the lifts are clamped, which keeps red >= green >= blue because every step is monotonic in the gains
/// and warmth is kept over brightness (the weakest channel sets the alpha). Identity gives alpha 0; non-finite gains give no overlay.
public func overlayColors(for gains: ChannelGains) -> OverlayColors {
    let none = OverlayColors(r: 0, g: 0, b: 0, alpha: 0)
    guard gains.r.isFinite, gains.g.isFinite, gains.b.isFinite else { return none }
    let t = [gains.r, gains.g, gains.b].map { min(max($0, 0), 1) }
    // Alpha just deep enough to darken the weakest channel to its target; the cap wins for deep warm tints.
    let a = min(max(1 - (t.min() ?? 1), 0), overlayMaxAlpha)
    guard a > 1e-9 else { return none }
    let lift = t.map { min(max($0 - (1 - a), 0), overlayMaxBlackLift) }
    return OverlayColors(r: lift[0] / a, g: lift[1] / a, b: lift[2] / a, alpha: a)
}

/// What `RoutedOutput` needs from the overlay renderer, so tests can use a fake without windows.
@MainActor
public protocol OverlayRendering: AnyObject {
    /// Tells the renderer which display ID each key has now; repositions or hides existing windows.
    func setDisplays(_ ids: [DisplayKey: CGDirectDisplayID])
    /// Shows the overlay for the gains; identity hides it. Creates the window on first need.
    func show(_ gains: ChannelGains, on key: DisplayKey)
    func hide(_ key: DisplayKey)
    func hideAll()
    /// Forgets the last shown gains so the next `show` always writes.
    func invalidate()
}

/// Borderless click-through windows that dim and tint a display, for displays gamma cannot drive.
/// Windows are created lazily, on the first non-identity `show` for a display.
@MainActor
public final class OverlayOutput: OverlayRendering {
    private final class Entry {
        let window: NSWindow
        let layer: NSView
        var last: ChannelGains?
        init(window: NSWindow, layer: NSView) {
            self.window = window
            self.layer = layer
        }
    }

    private var ids: [DisplayKey: CGDirectDisplayID] = [:]
    private var entries: [DisplayKey: Entry] = [:]

    public init() {}

    public func setDisplays(_ ids: [DisplayKey: CGDirectDisplayID]) {
        self.ids = ids
        for (key, entry) in entries {
            if let screen = screen(for: key) {
                entry.window.setFrame(screen.frame, display: false)
            } else {
                entry.window.orderOut(nil)
                entry.last = nil
            }
        }
    }

    public func show(_ gains: ChannelGains, on key: DisplayKey) {
        let colors = overlayColors(for: gains)
        if colors.alpha == 0 {
            hide(key)
            return
        }
        guard let screen = screen(for: key) else { return }
        let entry = entries[key] ?? makeEntry(for: key, screen: screen)
        if entry.last == gains, entry.window.isVisible { return }
        entry.window.setFrame(screen.frame, display: false)
        entry.layer.layer?.backgroundColor =
            NSColor(red: colors.r, green: colors.g, blue: colors.b, alpha: colors.alpha).cgColor
        entry.window.orderFrontRegardless()
        entry.last = gains
    }

    public func hide(_ key: DisplayKey) {
        guard let entry = entries[key] else { return }
        entry.window.orderOut(nil)
        entry.last = nil
    }

    public func hideAll() {
        for key in entries.keys { hide(key) }
    }

    public func invalidate() {
        for entry in entries.values { entry.last = nil }
    }

    private func screen(for key: DisplayKey) -> NSScreen? {
        guard let id = ids[key] else { return nil }
        let number = NSDeviceDescriptionKey("NSScreenNumber")
        return NSScreen.screens.first { ($0.deviceDescription[number] as? NSNumber)?.uint32Value == id }
    }

    private func makeEntry(for key: DisplayKey, screen: NSScreen) -> Entry {
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .screenSaver
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.sharingType = .none
        window.isOpaque = false
        window.hasShadow = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        root.autoresizingMask = [.width, .height]
        let layer = NSView(frame: root.bounds)
        layer.wantsLayer = true
        layer.autoresizingMask = [.width, .height]
        root.addSubview(layer)
        window.contentView = root
        window.canHide = false
        window.animationBehavior = .none
        let entry = Entry(window: window, layer: layer)
        entries[key] = entry
        return entry
    }
}
