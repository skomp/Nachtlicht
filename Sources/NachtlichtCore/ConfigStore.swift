import Foundation

/// Reads and writes `config.json` in a directory. Never throws on load: unusable files fall back to defaults.
public struct ConfigStore: Sendable {
    private struct Header: Decodable { var schemaVersion: Int }

    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private var fileURL: URL { directory.appendingPathComponent("config.json") }
    private var backupURL: URL { directory.appendingPathComponent("config.json.corrupt") }

    /// `recovered` is true when an existing file was unusable (corrupt or newer schema). The original file is
    /// copied to `config.json.corrupt`; if the copy fails (for example an unreadable file), it is moved there
    /// instead, so the bytes survive the next atomic save. `backupWritten` is true iff `config.json.corrupt`
    /// now exists with the original bytes. This supersedes Ruling P4 (no backup for an unreadable file).
    public func load() -> (config: NachtlichtConfig, recovered: Bool, backupWritten: Bool) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return (.defaults, false, false) }
        guard let data = try? Data(contentsOf: fileURL) else {
            return (.defaults, true, backUp())
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let header = try? decoder.decode(Header.self, from: data) else {
            return (.defaults, true, backUp())
        }
        var decoded: NachtlichtConfig?
        switch header.schemaVersion {
        case 1, 2: decoded = ConfigMigration.migrate(data: data, fromVersion: header.schemaVersion)
        case NachtlichtConfig.currentSchemaVersion: decoded = try? decoder.decode(NachtlichtConfig.self, from: data)
        default: decoded = nil
        }
        guard let decodedConfig = decoded else {
            return (.defaults, true, backUp())
        }
        return (decodedConfig.normalized(), false, false)
    }

    public func save(_ config: NachtlichtConfig) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(config)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    private func backUp() -> Bool {
        let fm = FileManager.default
        try? fm.removeItem(at: backupURL)
        if (try? fm.copyItem(at: fileURL, to: backupURL)) != nil { return true }
        // Copy failed (e.g. unreadable): move the file aside so the next atomic save cannot destroy it.
        try? fm.removeItem(at: backupURL)
        return (try? fm.moveItem(at: fileURL, to: backupURL)) != nil
    }
}
