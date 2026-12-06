import CoreGraphics
import Testing

@testable import NachtlichtPlatform

struct GammaBaseReadTests {
    @Test func failedDisplayIsNotReReadWhileOnline() {
        #expect(GammaTableOutput.idsNeedingBaseRead(online: [1, 2], cached: [1], failed: [2]) == [])
    }

    @Test func newDisplayIsRead() {
        #expect(GammaTableOutput.idsNeedingBaseRead(online: [1, 3], cached: [1], failed: [2]) == [3])
    }

    @Test func failureForgottenWhenOffline() {
        #expect(GammaTableOutput.nextFailed(previous: [2], online: [1], readFailed: []) == [])
    }

    @Test func failureKeptWhileOnline() {
        #expect(GammaTableOutput.nextFailed(previous: [2], online: [1, 2], readFailed: []) == [2])
    }

    @Test func newFailureAdded() {
        #expect(GammaTableOutput.nextFailed(previous: [], online: [1, 4], readFailed: [4]) == [4])
    }

    @Test func reconnectedDisplayIsReadAgain() {
        // Display 2 fails its first read, goes offline, then comes back.
        var failed: Set<CGDirectDisplayID> = []
        var cached: Set<CGDirectDisplayID> = [1]

        let first = GammaTableOutput.idsNeedingBaseRead(online: [1, 2], cached: cached, failed: failed)
        #expect(first == [2])
        failed = GammaTableOutput.nextFailed(previous: failed, online: [1, 2], readFailed: [2])

        let offline = GammaTableOutput.idsNeedingBaseRead(online: [1], cached: cached, failed: failed)
        #expect(offline == [])
        failed = GammaTableOutput.nextFailed(previous: failed, online: [1], readFailed: [])

        let back = GammaTableOutput.idsNeedingBaseRead(online: [1, 2], cached: cached, failed: failed)
        #expect(back == [2])
        cached.insert(2)
    }
}
