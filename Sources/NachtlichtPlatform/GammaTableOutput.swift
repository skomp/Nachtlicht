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
    /// Re-reads the display list (base tables only for new displays), then invalidates
    /// (call after a display change).
    func reloadDisplays()
}

/// Drives per-display gamma via `CGSetDisplayTransferByTable`.
/// The display list is read at init and again on `reloadDisplays()`.
///
/// Base tables are cached per display ID and read once, right after a ColorSync restore. A display
/// change never re-reads the base of a display that may be tinted: if the restore had not taken
/// effect yet, the tinted table would become the base, the tint would compound, and the safety floor
/// would no longer hold (ruling M2-12).
@MainActor
public final class GammaTableOutput: DisplayOutput {
    private struct Display {
        let id: CGDirectDisplayID
        let base: TransferTable
    }

    /// Online, usable displays in the order CoreGraphics lists them.
    private var displays: [Display] = []
    /// Base tables by display ID, for every usable display seen that is still online.
    private var bases: [CGDirectDisplayID: TransferTable] = [:]
    private var lastApplied: ChannelGains?

    public init() {
        loadDisplays()
    }

    /// Reads the online display list. Bases are kept for every display ever seen, including displays
    /// that went away: one that comes back (lid closed, KVM switch) may still carry our tint, and
    /// re-reading it could compound the tint past the safety floor. Only displays never seen before
    /// get their base table read, after a ColorSync restore, and that restore happens only when there
    /// is at least one such display. Unusable displays are skipped and retried next time.
    private func loadDisplays() {
        // On an API error, keep what is known rather than forget bases that are still valid.
        guard let ids = onlineDisplayIDs() else { return }
        let new = ids.filter { bases[$0] == nil }
        if !new.isEmpty {
            CGDisplayRestoreColorSyncSettings()
            for id in new {
                if let base = readBase(id) { bases[id] = base }
            }
        }
        displays = ids.compactMap { id in bases[id].map { Display(id: id, base: $0) } }
    }

    /// The online display IDs; empty when there are none, nil when CoreGraphics reports an error.
    private func onlineDisplayIDs() -> [CGDirectDisplayID]? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else {
            log.error("CGGetOnlineDisplayList failed")
            return nil
        }
        guard count > 0 else {
            log.error("No online displays found")
            return []
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else {
            log.error("CGGetOnlineDisplayList failed")
            return nil
        }
        return Array(ids.prefix(Int(count)))
    }

    /// The display's current table, or nil when it is unusable (capacity 0, read error, black table).
    private func readBase(_ id: CGDirectDisplayID) -> TransferTable? {
        let capacity = CGDisplayGammaTableCapacity(id)
        guard capacity > 0 else {
            log.notice("Skipping display \(id): gamma capacity 0")
            return nil
        }
        var r = [Float](repeating: 0, count: Int(capacity))
        var g = r
        var b = r
        var samples: UInt32 = 0
        let err = CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &samples)
        guard err == .success, samples > 0 else {
            log.error("Skipping display \(id): base table read failed (CGError \(err.rawValue))")
            return nil
        }
        let n = Int(samples)
        let maxEntry = (r.prefix(n) + g.prefix(n) + b.prefix(n)).max() ?? 0
        guard maxEntry > 0.01 else {
            log.error("Skipping display \(id): base table is black (max entry \(maxEntry))")
            return nil
        }
        return TransferTable(r: Array(r.prefix(n)), g: Array(g.prefix(n)), b: Array(b.prefix(n)))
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
