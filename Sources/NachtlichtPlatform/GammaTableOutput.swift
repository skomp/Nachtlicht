import CoreGraphics
import Foundation
import NachtlichtCore
import os

private let log = Logger(subsystem: "local.nachtlicht", category: "GammaTableOutput")

@MainActor
public protocol DisplayOutput: AnyObject, Sendable {
    func apply(_ gains: ChannelGains)
    func restoreAll()
    /// Forgets the last applied gains so the next `apply` always writes (call after wake).
    func invalidate()
    /// Restores ColorSync, re-reads displays and base tables, then invalidates (call after a display change).
    func reloadDisplays()
}

/// Drives per-display gamma via `CGSetDisplayTransferByTable`.
/// The display list is read at init and again on `reloadDisplays()`.
@MainActor
public final class GammaTableOutput: DisplayOutput {
    private struct Display {
        let id: CGDirectDisplayID
        let base: TransferTable
    }

    private var displays: [Display] = []
    private var lastApplied: ChannelGains?

    public init() {
        loadDisplays()
    }

    /// Restores ColorSync, then reads every online display and its base table (skipping unusable ones).
    private func loadDisplays() {
        CGDisplayRestoreColorSyncSettings()
        displays = []

        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else {
            log.error("No online displays found")
            return
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else {
            log.error("CGGetOnlineDisplayList failed")
            return
        }
        for id in ids.prefix(Int(count)) {
            let capacity = CGDisplayGammaTableCapacity(id)
            guard capacity > 0 else {
                log.notice("Skipping display \(id): gamma capacity 0")
                continue
            }
            var r = [Float](repeating: 0, count: Int(capacity))
            var g = r
            var b = r
            var samples: UInt32 = 0
            let err = CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &samples)
            guard err == .success, samples > 0 else {
                log.error("Skipping display \(id): base table read failed (CGError \(err.rawValue))")
                continue
            }
            let n = Int(samples)
            let maxEntry = (r.prefix(n) + g.prefix(n) + b.prefix(n)).max() ?? 0
            guard maxEntry > 0.01 else {
                log.error("Skipping display \(id): base table is black (max entry \(maxEntry))")
                continue
            }
            displays.append(Display(id: id, base: TransferTable(
                r: Array(r.prefix(n)), g: Array(g.prefix(n)), b: Array(b.prefix(n)))))
        }
    }

    public func apply(_ gains: ChannelGains) {
        guard gains.r.isFinite, gains.g.isFinite, gains.b.isFinite else {
            log.error("Ignoring non-finite gains")
            return
        }
        guard gains != lastApplied else { return }
        if gains == .identity {
            // Identity means "no adjustment": hand control back to ColorSync rather than writing a cached table.
            restoreAll()
            lastApplied = .identity
            return
        }
        var allSucceeded = true
        for display in displays {
            let t = encoded(base: display.base, gains: gains)
            let err = CGSetDisplayTransferByTable(display.id, UInt32(t.r.count), t.r, t.g, t.b)
            if err != .success {
                allSucceeded = false
                log.error("CGSetDisplayTransferByTable failed for display \(display.id): CGError \(err.rawValue)")
            }
        }
        if allSucceeded { lastApplied = gains }
    }

    public func invalidate() {
        lastApplied = nil
    }

    public func reloadDisplays() {
        loadDisplays()
        invalidate()
    }

    public func restoreAll() {
        CGDisplayRestoreColorSyncSettings()
        lastApplied = nil
    }
}
