import Foundation
import Testing
@testable import NachtlichtCore

private final class TempDirs: @unchecked Sendable {
    static let shared = TempDirs()
    private let lock = NSLock()
    private var urls: [URL] = []
    private init() { atexit { TempDirs.shared.cleanUp() } }
    func add(_ url: URL) { lock.lock(); urls.append(url); lock.unlock() }
    func cleanUp() {
        lock.lock(); defer { lock.unlock() }
        for url in urls { try? FileManager.default.removeItem(at: url) }
        urls = []
    }
}

private func freshDirectory() -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nachtlicht-\(UUID().uuidString)")
    TempDirs.shared.add(dir)
    return dir
}

private func write(_ text: String, to dir: URL) throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: dir.appendingPathComponent("config.json"))
}

@Suite struct ConfigStoreTests {
    @Test func missingFileGivesDefaults() {
        let result = ConfigStore(directory: freshDirectory()).load()
        #expect(result.config == .defaults)
        #expect(!result.recovered)
        #expect(result.config.manual == DisplayAdjustment(kelvin: 3400, deepRed: 0, brightness: 1))
        #expect(result.config.safetyFloor == 0.03)
    }

    @Test func roundTrip() throws {
        let store = ConfigStore(directory: freshDirectory())
        var config = NachtlichtConfig.defaults
        config.manual = DisplayAdjustment(kelvin: 2740, deepRed: 0, brightness: 0.37)
        config.disabledUntil = Date(timeIntervalSince1970: 1_800_000_000)
        try store.save(config)
        let result = store.load()
        #expect(result.config == config)
        #expect(!result.recovered)
    }

    @Test func corruptFileRecovered() throws {
        let dir = freshDirectory()
        try write("{not json", to: dir)
        let result = ConfigStore(directory: dir).load()
        #expect(result.config == .defaults)
        #expect(result.recovered)
        #expect(try Data(contentsOf: dir.appendingPathComponent("config.json.corrupt")) == Data("{not json".utf8))
        #expect(try Data(contentsOf: dir.appendingPathComponent("config.json")) == Data("{not json".utf8))
    }

    @Test func truncatedFileRecovered() throws {
        let dir = freshDirectory()
        try ConfigStore(directory: dir).save(.defaults)
        let url = dir.appendingPathComponent("config.json")
        let full = try Data(contentsOf: url)
        let half = full.prefix(full.count / 2)
        try Data(half).write(to: url)
        let result = ConfigStore(directory: dir).load()
        #expect(result.config == .defaults)
        #expect(result.recovered)
        #expect(try Data(contentsOf: url) == Data(half))
        #expect(try Data(contentsOf: dir.appendingPathComponent("config.json.corrupt")) == Data(half))
    }

    @Test func wrongTypesRecovered() throws {
        let dir = freshDirectory()
        let text = #"{"schemaVersion":3,"manual":{"kelvin":"warm","deepRed":0,"brightness":1}}"#
        try write(text, to: dir)
        let result = ConfigStore(directory: dir).load()
        #expect(result.config == .defaults)
        #expect(result.recovered)
        #expect(try Data(contentsOf: dir.appendingPathComponent("config.json")) == Data(text.utf8))
        #expect(try Data(contentsOf: dir.appendingPathComponent("config.json.corrupt")) == Data(text.utf8))
    }

    @Test(.enabled(if: getuid() != 0)) func unreadableFileRecovered() throws {
        let dir = freshDirectory()
        try write("{}", to: dir)
        let url = dir.appendingPathComponent("config.json")
        let backup = dir.appendingPathComponent("config.json.corrupt")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        defer {
            for path in [url.path, backup.path] where FileManager.default.fileExists(atPath: path) {
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
            }
        }
        let result = ConfigStore(directory: dir).load()
        #expect(result.config == .defaults)
        #expect(result.recovered)
        // The copy fails, so the file is moved aside; the bytes survive the next atomic save.
        #expect(result.backupWritten)
        #expect(FileManager.default.fileExists(atPath: backup.path))
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let mode = try FileManager.default.attributesOfItem(atPath: backup.path)[.posixPermissions] as? Int
        #expect(mode == 0o000)
    }

    @Test func backupWrittenReportedOnCorruptFile() throws {
        let dir = freshDirectory()
        try write("not json", to: dir)
        let result = ConfigStore(directory: dir).load()
        #expect(result.recovered)
        #expect(result.backupWritten)
    }

    @Test func backupNotWrittenWhenNothingRecovered() throws {
        let result = ConfigStore(directory: freshDirectory()).load()
        #expect(!result.recovered)
        #expect(!result.backupWritten)
    }

    @Test func newerSchemaNotOverwritten() throws {
        let dir = freshDirectory()
        let store = ConfigStore(directory: dir)
        try store.save(.defaults)
        let url = dir.appendingPathComponent("config.json")
        let text = try String(contentsOf: url, encoding: .utf8)
            .replacingOccurrences(of: "\"schemaVersion\" : 3", with: "\"schemaVersion\" : 4")
        try write(text, to: dir)
        try Data("stale".utf8).write(to: dir.appendingPathComponent("config.json.corrupt"))
        let result = store.load()
        #expect(result.config == .defaults)
        #expect(result.recovered)
        #expect(try Data(contentsOf: url) == Data(text.utf8))
        #expect(try Data(contentsOf: dir.appendingPathComponent("config.json.corrupt")) == Data(text.utf8))
    }

    @Test func floorClampedOnLoad() throws {
        for (stored, expected) in [(0.002, 0.01), (0.74, 0.2)] {
            let store = ConfigStore(directory: freshDirectory())
            var config = NachtlichtConfig.defaults
            config.safetyFloor = stored
            try store.save(config)
            #expect(store.load().config.safetyFloor == expected)
        }
    }

    @Test func missingDisabledUntilDecodes() throws {
        let dir = freshDirectory()
        try write("""
        {"schemaVersion":1,"manual":{"kelvin":2740,"deepRed":0,"brightness":0.37},\
        "safetyFloor":0.05,"disabledIndefinitely":false}
        """, to: dir)
        let result = ConfigStore(directory: dir).load()
        #expect(!result.recovered)
        #expect(result.config.disabledUntil == nil)
        #expect(result.config.manual.kelvin == 2740)
    }

    @Test func atomicSave() throws {
        let dir = freshDirectory()
        let store = ConfigStore(directory: dir)
        try store.save(.defaults)
        var config = NachtlichtConfig.defaults
        config.manual.brightness = 0.74
        try store.save(config)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == ["config.json"])
        #expect(store.load().config == config)
    }
}
