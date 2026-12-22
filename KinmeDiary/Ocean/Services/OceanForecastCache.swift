import Foundation

// Store only forecast JSON, never API keys, so a previous forecast can be viewed without communication.
enum OceanForecastCache {
    struct Entry {
        let forecast: OceanForecast
        let receivedAt: Date
    }
    private static func folder() -> URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: true)
            .appendingPathComponent("KinmeOceanForecastCache", isDirectory: true)
    }
    private static func file(_ groundID: String) -> URL? {
        guard !groundID.isEmpty, groundID.allSatisfy({ "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_-".contains($0) })
        else { return nil }
        return folder()?.appendingPathComponent(groundID).appendingPathExtension("json")
    }
    static func load(_ groundID: String, masterVersion: String) -> Entry? {
        guard let file = file(groundID),
              let data = try? Data(contentsOf: file), data.count <= 5 * 1024 * 1024,
              let forecast = try? OceanForecast.read(data, groundID: groundID, masterVersion: masterVersion),
              let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
              let receivedAt = attrs[.modificationDate] as? Date else { return nil }
        return Entry(forecast: forecast, receivedAt: receivedAt)
    }
    static func store(_ data: Data, for groundID: String) {
        guard let file = file(groundID), let base = folder() else { return }
        do {
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            var dir = base
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? dir.setResourceValues(values)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { /* Network result remains visible even if caching fails. */ }
    }
    static func clear() {
        if let base = folder() { try? FileManager.default.removeItem(at: base) }
    }
}

struct OceanSnapshotDisk: Codable {
    let data: Data
    let etag: String?
    let checkedAt: Date
    static var url: URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true).appendingPathComponent("KinmeOceanSnapshot.json")
    }
    static func load() -> Self? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
    func save() throws {
        guard let url = Self.url else { throw OceanForecastError.invalidData }
        try JSONEncoder().encode(self).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var file = url
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? file.setResourceValues(v)
    }
    static func clear() { if let url { try? FileManager.default.removeItem(at: url) } }
}
