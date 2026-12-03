import Foundation

public final class StorageService: Sendable {
    public let appSupportDirectory: URL

    public init(appSupportDirectory: URL? = nil) {
        if let appSupportDirectory {
            self.appSupportDirectory = appSupportDirectory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.appSupportDirectory = base.appendingPathComponent("tCosmos", isDirectory: true)
        }
    }

    private var encoder: JSONEncoder {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    private var decoder: JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }

    public func loadSettings() -> AppSettings {
        load(filename: "settings.json", fallback: AppSettings())
    }

    public func saveSettings(_ settings: AppSettings) {
        save(settings, filename: "settings.json")
    }

    public func loadProfiles() -> ProfilesDocument {
        load(filename: "profiles.json", fallback: ProfilesDocument())
    }

    public func saveProfiles(_ doc: ProfilesDocument) {
        save(doc, filename: "profiles.json")
    }

    public func loadWorkspaces() -> WorkspacesDocument {
        load(filename: "workspaces.json", fallback: WorkspacesDocument())
    }

    public func saveWorkspaces(_ doc: WorkspacesDocument) {
        save(doc, filename: "workspaces.json")
    }

    private func load<T: Decodable>(filename: String, fallback: T) -> T {
        let url = appSupportDirectory.appendingPathComponent(filename)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return fallback
        }
        do {
            let data = try Data(contentsOf: url)
            return try decoder.decode(T.self, from: data)
        } catch {
            // Preserve corrupt file for inspection rather than silently discarding it.
            let backup = appSupportDirectory.appendingPathComponent("\(filename).corrupt.\(Int(Date().timeIntervalSince1970))")
            try? FileManager.default.moveItem(at: url, to: backup)
            return fallback
        }
    }

    private func save<T: Encodable>(_ value: T, filename: String) {
        do {
            try FileManager.default.createDirectory(at: appSupportDirectory, withIntermediateDirectories: true)
            let url = appSupportDirectory.appendingPathComponent(filename)
            let data = try encoder.encode(value)
            try data.write(to: url, options: .atomic)
        } catch {
            // Best-effort persistence on macOS storage write.
        }
    }
}
