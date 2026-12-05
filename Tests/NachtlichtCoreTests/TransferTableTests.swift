import Foundation
import Testing
@testable import NachtlichtCore

@Suite struct TransferTableTests {
    @Test func encodedAppliesPerceptualExponent() {
        let t = TransferTable.identity(count: 1024).encoded(base: .identity(count: 1024), gains: ChannelGains(r: 0.37, g: 0.37, b: 0.37))
        let scale = pow(0.37, 1 / 2.2)
        #expect(abs(Double(t.r[1023]) - 0.6363) < 1e-4)
        #expect(abs(Double(t.r[511]) - 511.0 / 1023.0 * scale) < 1e-4)
    }

    @Test func encodedZeroGain() {
        let base = TransferTable.identity(count: 256)
        let t = base.encoded(base: base, gains: ChannelGains(r: 1, g: 0, b: 0))
        #expect(t.g.allSatisfy { $0 == 0 } && t.b.allSatisfy { $0 == 0 })
        #expect(t.r == base.r)
    }

    @Test func encodedPreservesBaseShape() {
        let n = 1024
        let curve = (0..<n).map { Float(pow(Double($0) / Double(n - 1), 1.2)) }
        let base = TransferTable(r: curve, g: curve, b: curve)
        let t = TransferTable.identity(count: n).encoded(base: base, gains: ChannelGains(r: 0.74, g: 0.74, b: 0.74))
        let s = Float(pow(0.74, 1 / 2.2))
        for i in 0..<n { #expect(abs(t.r[i] - base.r[i] * s) < 1e-6) }
    }
}
