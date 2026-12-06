import Foundation
import Testing

@testable import NachtlichtExtended

@Suite struct BuiltInPanelTests {
    @Test func internalPanelWithoutExternalKeyCounts() {
        #expect(builtInPanelPresent(framebuffers: [["IONameMatched": "disp0,t8142"], ["external": true]]))
    }

    @Test func onlyExternalFramebuffersMeanNoPanel() {
        #expect(!builtInPanelPresent(framebuffers: [["external": true], ["external": NSNumber(value: true)]]))
    }

    @Test func emptyListMeansNoPanel() {
        #expect(!builtInPanelPresent(framebuffers: []))
    }

    @Test func explicitFalseCounts() {
        #expect(builtInPanelPresent(framebuffers: [["external": false]]))
    }
}
