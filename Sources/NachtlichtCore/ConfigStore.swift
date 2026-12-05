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
    /// left in place and copied to `config.json.corrupt`.
    public func load() -> (config: NachtlichtConfig, recovered: Bool) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return (.defaults, false) }
        guard let data = try? Data(contentsOf: fileURL) else {
            backUp()
            return (.defaults, true)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let header = try? decoder.decode(Header.self, from: data) else {
            backUp()
            return (.defaults, true)
        }
        var decoded: NachtlichtConfig?
        switch header.schemaVersion {
        case 1, 2: decoded = ConfigMigration.migrate(data: data, fromVersion: header.schemaVersion)
        case NachtlichtConfig.currentSchemaVersion: decoded = try? decoder.decode(NachtlichtConfig.self, from: data)
        default: decoded = nil
        }
        guard var config = decoded else {
            backUp()
            return (.defaults, true)
        }
        config.safetyFloor = SafetyFloor.clamp(config.safetyFloor)
        config.overrideExpiry = config.overrideExpiry.sanitized
        return (config, false)
    }

    public func save(_ config: NachtlichtConfig) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(config)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    private func backUp() {
        let fm = FileManager.default
        try? fm.removeItem(at: backupURL)
        try? fm.copyItem(at: fileURL, to: backupURL)
    }
}
