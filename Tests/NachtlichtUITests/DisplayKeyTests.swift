import Testing

@testable import NachtlichtPlatform

struct DisplayKeyTests {
    @Test func uniqueUUIDsAreKept() {
        let k = DisplayRegistry.assignKeys([(1, "U1"), (2, "U2")])
        #expect(k == [1: "U1", 2: "U2"])
    }

    @Test func sharedUUIDGivesIDKeysInAnyOrder() {
        let a = DisplayRegistry.assignKeys([(7, "X"), (9, "X"), (3, "Y")])
        let b = DisplayRegistry.assignKeys([(3, "Y"), (9, "X"), (7, "X")])
        #expect(a == [7: "id-7", 9: "id-9", 3: "Y"])
        #expect(a == b)
    }

    @Test func missingUUIDGivesIDKey() {
        #expect(DisplayRegistry.assignKeys([(5, nil), (6, "U")]) == [5: "id-5", 6: "U"])
    }
}
