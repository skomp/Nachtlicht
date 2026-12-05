import Foundation

/// Per-channel gamma transfer table.
public struct TransferTable: Sendable, Equatable {
    public var r: [Float]
    public var g: [Float]
    public var b: [Float]

    public init(r: [Float], g: [Float], b: [Float]) {
        self.r = r
        self.g = g
        self.b = b
    }

    public static func identity(count: Int) -> TransferTable {
        let n = max(count, 1)
        let ramp = (0..<n).map { n == 1 ? Float(0) : Float($0) / Float(n - 1) }
        return TransferTable(r: ramp, g: ramp, b: ramp)
    }

    /// Scales `base` per channel by (linear gain)^(1/2.2), i.e. gain applied to perceived light.
    public func encoded(base: TransferTable, gains: ChannelGains) -> TransferTable {
        func scale(_ table: [Float], _ gain: Double) -> [Float] {
            let s = Float(pow(max(gain, 0), 1 / 2.2))
            return table.map { $0 * s }
        }
        return TransferTable(r: scale(base.r, gains.r), g: scale(base.g, gains.g), b: scale(base.b, gains.b))
    }
}
