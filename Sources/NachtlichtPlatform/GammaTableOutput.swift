import CoreGraphics
import Foundation
import NachtlichtCore
import os

private let log = Logger(subsystem: "io.github.skomp.nachtlicht", category: "GammaTableOutput")

@MainActor
public protocol DisplayOutput: AnyObject, Sendable {
    /// Applies per-display gains. A display missing from the plan gets identity; unknown keys are ignored.
    func apply(_ plan: [DisplayKey: ChannelGains])
    /// The online displays, including those that gamma cannot drive (`gammaCapable == false`).
    var displays: [DisplayInfo] { get }
    func restoreAll()
    /// Forgets the last applied gains so the next `apply` always writes (call after wake).
    func invalidate()
    /// Re-reads the display list (base tables only for new displays), then invalidates
    /// (call after a display change).
    func reloadDisplays()
    /// The user's renderer choice per display. Plain gamma output ignores it; `RoutedOutput` routes by it.
    var rendererChoices: [DisplayKey: RendererChoice] { get set }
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
    /// Online displays in the order CoreGraphics lists them, keyed by UUID.
    public private(set) var displays: [DisplayInfo] = []
    /// Base tables by display ID, for every usable display seen, including ones that went away.
    private var bases: [CGDirectDisplayID: TransferTable] = [:]
    /// Displays whose base read failed while online. Not retried until they go offline and come back.
    private var failedReads: Set<CGDirectDisplayID> = []
    /// The gains last written successfully, per display key.
    private var lastApplied: [DisplayKey: ChannelGains] = [:]
    public var rendererChoices: [DisplayKey: RendererChoice] = [:]

    public init() {
        loadDisplays()
    }

    /// Reads the online display list. Bases are kept for every display ever seen, including displays
    /// that went away: one that comes back (lid closed, KVM switch) may still carry our tint, and
    /// re-reading it could compound the tint past the safety floor. Only displays never seen before
    /// get their base table read, after a ColorSync restore, and that restore happens only when there
    /// is at least one such display. Unusable displays are skipped and retried after they reconnect:
    /// a display whose read failed while online is not read again until it goes offline and comes back.
    private func loadDisplays() {
        // On an API error, keep what is known rather than forget bases that are still valid.
        guard let ids = onlineDisplayIDs() else { return }
        let toRead = Self.idsNeedingBaseRead(
            online: ids, cached: Set(bases.keys), failed: failedReads)
        var readFailed: Set<CGDirectDisplayID> = []
        if !toRead.isEmpty {
            CGDisplayRestoreColorSyncSettings()
            for id in toRead {
                if let base = readBase(id) { bases[id] = base } else { readFailed.insert(id) }
            }
        }
        failedReads = Self.nextFailed(previous: failedReads, online: ids, readFailed: readFailed)
        let keys = DisplayRegistry.assignKeys(ids.map { ($0, DisplayRegistry.stableKey(for: $0)) })
        displays = ids.map { id in
            let key = keys[id] ?? "id-\(id)"
            return DisplayInfo(
                key: key, id: id, name: DisplayRegistry.name(for: id),
                isBuiltIn: CGDisplayIsBuiltin(id) != 0, gammaCapable: bases[id] != nil)
        }
    }

    /// Online display IDs whose base table must be read: neither cached nor failed while online, in order.
    nonisolated static func idsNeedingBaseRead(
        online: [CGDirectDisplayID], cached: Set<CGDirectDisplayID>, failed: Set<CGDirectDisplayID>
    ) -> [CGDirectDisplayID] {
        online.filter { !cached.contains($0) && !failed.contains($0) }
    }

    /// The failed set after a reload: failures of displays still online, plus this reload's new failures.
    nonisolated static func nextFailed(
        previous: Set<CGDirectDisplayID>, online: [CGDirectDisplayID], readFailed: Set<CGDirectDisplayID>
    ) -> Set<CGDirectDisplayID> {
        previous.intersection(online).union(readFailed)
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

    public func apply(_ plan: [DisplayKey: ChannelGains]) {
        let capable = displays.filter(\.gammaCapable)
        var skippedNonFinite = false
        var targets: [(display: DisplayInfo, gains: ChannelGains)] = []
        for display in capable {
            let gains = plan[display.key] ?? .identity
            guard gains.r.isFinite, gains.g.isFinite, gains.b.isFinite else {
                log.error("Ignoring non-finite gains for display \(display.id)")
                skippedNonFinite = true
                continue
            }
            targets.append((display, gains))
        }
        let changed = targets.filter { lastApplied[$0.display.key] != $0.gains }
        guard !changed.isEmpty else { return }
        if !skippedNonFinite, targets.allSatisfy({ $0.gains == .identity }) {
            // Identity everywhere means "no adjustment": hand control back to ColorSync rather than writing cached tables.
            CGDisplayRestoreColorSyncSettings()
            lastApplied = [:]
            for t in targets { lastApplied[t.display.key] = .identity }
            return
        }
        for (display, gains) in changed {
            guard let base = bases[display.id] else { continue }
            let t = encoded(base: base, gains: gains)
            let err = CGSetDisplayTransferByTable(display.id, UInt32(t.r.count), t.r, t.g, t.b)
            if err == .success {
                lastApplied[display.key] = gains
            } else {
                lastApplied[display.key] = nil  // retry on the next apply
                log.error("CGSetDisplayTransferByTable failed for display \(display.id): CGError \(err.rawValue)")
            }
        }
    }

    public func invalidate() {
        lastApplied = [:]
    }

    public func reloadDisplays() {
        loadDisplays()
        invalidate()
    }

    public func restoreAll() {
        CGDisplayRestoreColorSyncSettings()
        lastApplied = [:]
    }
}
