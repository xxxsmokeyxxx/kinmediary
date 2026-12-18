import Foundation
import Security

struct OceanLayer: Decodable, Sendable {
    let depthM: Int
    let speedKt: Double?
    let directionDeg: Double?
    let direction: String?
    let temperatureC: Double?
}
struct SurfaceOceanForecast: Decodable, Sendable, Identifiable {
    let datetime: Date
    let depthM: Int
    let speedKt: Double?
    let directionDeg: Double?
    let direction: String?
    let temperatureC: Double?

    var id: Date { datetime }
    var layer: OceanLayer {
        OceanLayer(depthM: depthM, speedKt: speedKt, directionDeg: directionDeg,
                   direction: direction, temperatureC: temperatureC)
    }
}
struct DeepOceanForecast: Decodable, Sendable, Identifiable {
    let datetime: Date
    let depths: [OceanLayer]
    var id: Date { datetime }
}
// Match the server: 24–240 hours, in six-hour increments.
private enum OceanValidation {
    static func hours(start: Date, end: Date) -> Int? {
        let duration = end.timeIntervalSince(start)
        guard duration >= 86400, duration <= 864000,
              duration.truncatingRemainder(dividingBy: 21600) == 0 else { return nil }
        return Int(duration / 3600)
    }
    static func times(_ dates: [Date], start: Date, end: Date, step: Int, count: Int) -> Bool {
        guard dates.count == count, dates.allSatisfy({ $0 >= start && $0 < end }) else { return false }
        return zip(dates, dates.dropFirst()).allSatisfy { pair in
            pair.1.timeIntervalSince(pair.0) == Double(step * 3600)
        }
    }
    static func depths(_ forecasts: [DeepOceanForecast]) -> Bool {
        guard let first = forecasts.first else { return false }
        let depths = first.depths.map(\.depthM)
        guard depths == Array(stride(from: 100, through: 700, by: 100)) ||
              depths == Array(stride(from: 100, through: 800, by: 100)) else { return false }
        return forecasts.allSatisfy { $0.depths.map(\.depthM) == depths }
    }
}

struct OceanForecast: Decodable, Sendable {
    struct Availability: Decodable, Sendable {
        let currentValues: Int
        let temperatureValues: Int
        let expectedValues: Int
    }
    struct Location: Decodable, Sendable {
        let name: String
        let latitude: Double
        let longitude: Double
        let coordinateStatus: String
    }
    let schemaVersion: Int
    let masterVersion: String
    let groundId: String
    let location: Location
    let generatedAt: Date
    let windowStart: Date
    let windowEnd: Date
    let surfaceDepthM: Double?
    let surfaceIntervalHours: Int
    let intervalHours: Int
    let surfaceForecasts: [SurfaceOceanForecast]
    let forecasts: [DeepOceanForecast]
    let availability: Availability
    let status: String

    static func read(_ data: Data, groundID: String, masterVersion: String) throws -> OceanForecast {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: value) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: value) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date")
        }
        let forecast = try decoder.decode(OceanForecast.self, from: data)
        guard forecast.schemaVersion == 1,
              forecast.groundId == groundID,
              forecast.masterVersion == masterVersion,
              forecast.surfaceIntervalHours == 3, forecast.intervalHours == 6,
              let hours = OceanValidation.hours(start: forecast.windowStart, end: forecast.windowEnd),
              OceanValidation.times(forecast.surfaceForecasts.map(\.datetime), start: forecast.windowStart, end: forecast.windowEnd, step: 3, count: hours / 3),
              OceanValidation.times(forecast.forecasts.map(\.datetime), start: forecast.windowStart, end: forecast.windowEnd, step: 6, count: hours / 6),
              forecast.surfaceForecasts.allSatisfy({ $0.depthM == 0 }),
              OceanValidation.depths(forecast.forecasts)
        else { throw OceanForecastError.invalidData }
        return forecast
    }
}

enum OceanForecastError: LocalizedError {
    case noKey, invalidKey, keychain(OSStatus)
    case invalidData, http(Int)
    var errorDescription: String? {
        switch self {
        case .noKey: return "海況APIの閲覧用キーを設定してください。"
        case .invalidKey: return "閲覧用キーは64桁の16進数です。"
        case .keychain(let code): return "閲覧用キーを保存・取得できません（\(code)）。"
        case .invalidData: return "漁場ID・マスター版または海況データ形式が一致しません。"
        case .http(let code):
            switch code {
            case 401, 403: return "閲覧用キーを確認してください。"
            case 404: return "この漁場の海況データは未配信です。"
            case 503: return "海況データの準備中です。"
            default: return "海況APIに接続できません（HTTP \(code)）。"
            }
        }
    }
}

// Only the read key is accepted in the UI; never embed the upload key or Copernicus password.
enum OceanReadKey {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "jp.kinmediary.forecast",
            kSecAttrAccount as String: "heteml-read-key"
        ]
    }

    static func load() throws -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw OceanForecastError.keychain(status) }
        guard let data = result as? Data, let text = String(data: data, encoding: .utf8) else {
            throw OceanForecastError.invalidKey
        }
        return text
    }
    static func save(_ input: String) throws {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.utf8.count == 64, key.allSatisfy({ "0123456789abcdef".contains($0) })
        else { throw OceanForecastError.invalidKey }
        let attrs: [String: Any] = [
            kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var newItem = query
            attrs.forEach { newItem[$0.key] = $0.value }
            let added = SecItemAdd(newItem as CFDictionary, nil)
            guard added == errSecSuccess else { throw OceanForecastError.keychain(added) }
        } else if status != errSecSuccess {
            throw OceanForecastError.keychain(status)
        }
    }
    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw OceanForecastError.keychain(status)
        }
    }
}

private final class OceanNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum OceanForecastAPI {
    static let endpoint = "https://xesta.heteml.net/kinmediary-api/api.php"

    static func fetch(groundID: String, masterVersion: String, key: String) async throws -> (OceanForecast, Data) {
        guard var parts = URLComponents(string: endpoint) else { throw OceanForecastError.invalidData }
        parts.queryItems = [URLQueryItem(name: "action", value: "ground"),
                            URLQueryItem(name: "id", value: groundID)]
        guard let url = parts.url else { throw OceanForecastError.invalidData }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue(key, forHTTPHeaderField: "X-Kinme-Key")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config, delegate: OceanNoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw OceanForecastError.invalidData }
        guard http.statusCode == 200 else { throw OceanForecastError.http(http.statusCode) }
        guard data.count <= 5 * 1024 * 1024 else { throw OceanForecastError.invalidData }
        return (try OceanForecast.read(data, groundID: groundID, masterVersion: masterVersion), data)
    }
}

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

// One atomic snapshot for every ground; no request per ground or depth.
struct OceanSnapshot: Decodable, Sendable {
    struct Index: Decodable, Sendable {
        let masterVersion: String
        let groundCount: Int
        let windowStart: Date
        let windowEnd: Date
        let surfaceTimes: [Date]
        let deepTimes: [Date]
    }
    let schemaVersion: Int
    let index: Index
    let grounds: [OceanForecast]
    static func read(_ data: Data, version: String, expectedIDs: Set<String>) throws -> OceanSnapshot {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = f.date(from: s) { return date }
            f.formatOptions = [.withInternetDateTime]
            if let date = f.date(from: s) { return date }
            throw OceanForecastError.invalidData
        }
        guard data.count <= 5 * 1024 * 1024 else { throw OceanForecastError.invalidData }
        let s = try d.decode(Self.self, from: data)
        guard s.schemaVersion == 1, s.index.masterVersion == version,
              let hours = OceanValidation.hours(start: s.index.windowStart, end: s.index.windowEnd),
              s.index.groundCount == s.grounds.count,
              s.grounds.count == expectedIDs.count,
              Set(s.grounds.map(\.groundId)) == expectedIDs,
              OceanValidation.times(s.index.surfaceTimes, start: s.index.windowStart, end: s.index.windowEnd, step: 3, count: hours / 3),
              OceanValidation.times(s.index.deepTimes, start: s.index.windowStart, end: s.index.windowEnd, step: 6, count: hours / 6),
              s.grounds.allSatisfy({ g in
                  g.schemaVersion == 1 && g.masterVersion == version &&
                  g.windowStart == s.index.windowStart && g.windowEnd == s.index.windowEnd &&
                  g.surfaceIntervalHours == 3 && g.intervalHours == 6 &&
                  g.surfaceForecasts.map(\.datetime) == s.index.surfaceTimes &&
                  g.forecasts.map(\.datetime) == s.index.deepTimes &&
                  g.surfaceForecasts.allSatisfy { $0.depthM == 0 } &&
                  OceanValidation.depths(g.forecasts) &&
                  g.forecasts.first?.depths.map(\.depthM) == s.grounds.first?.forecasts.first?.depths.map(\.depthM)
              }) else { throw OceanForecastError.invalidData }
        return s
    }
}

private struct OceanSnapshotDisk: Codable {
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

import Combine

@MainActor final class OceanSnapshotStore: ObservableObject {
    @Published private(set) var snapshot: OceanSnapshot?
    @Published private(set) var byID: [String: OceanForecast] = [:]
    @Published private(set) var loading = false
    @Published private(set) var message: String?
    @Published private(set) var fromCache = false
    @Published private(set) var keyExists = false
    @Published private(set) var checkedAt: Date?
    private var entry: OceanSnapshotDisk?
    private var generation = 0

    func clear() {
        generation += 1
        loading = false
        snapshot = nil; byID = [:]; entry = nil; checkedAt = nil
        fromCache = false; message = nil
        OceanSnapshotDisk.clear()
    }
    private func install(_ s: OceanSnapshot, entry: OceanSnapshotDisk, cached: Bool) {
        snapshot = s
        byID = Dictionary(uniqueKeysWithValues: s.grounds.map { ($0.groundId, $0) })
        self.entry = entry
        checkedAt = entry.checkedAt
        fromCache = cached
    }
    func refresh(version: String, expectedIDs: Set<String>, force: Bool = false) async {
        guard !loading else { return }
        message = nil
        let key: String
        do {
            guard let saved = try OceanReadKey.load() else {
                clear(); keyExists = false; return
            }
            key = saved; keyExists = true
        } catch { keyExists = false; message = error.localizedDescription; return }
        if snapshot == nil, let disk = OceanSnapshotDisk.load(),
           let s = try? OceanSnapshot.read(disk.data, version: version, expectedIDs: expectedIDs) {
            install(s, entry: disk, cached: true)
        }
        if !force, let checkedAt, let snapshot,
           Date().timeIntervalSince(checkedAt) >= 0,
           Date().timeIntervalSince(checkedAt) < 600, snapshot.index.windowEnd >= Date().addingTimeInterval(86400) { return }
        loading = true
        let token = generation
        defer { if token == generation { loading = false } }
        do {
            guard var parts = URLComponents(string: OceanForecastAPI.endpoint) else { throw OceanForecastError.invalidData }
            parts.queryItems = [URLQueryItem(name: "action", value: "all")]
            guard let url = parts.url else { throw OceanForecastError.invalidData }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            req.setValue(key, forHTTPHeaderField: "X-Kinme-Key")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if let etag = entry?.etag { req.setValue(etag, forHTTPHeaderField: "If-None-Match") }
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.httpCookieStorage = nil
            let session = URLSession(configuration: config, delegate: OceanNoRedirect(), delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            let (data, response) = try await session.data(for: req)
            try Task.checkCancellation()
            guard token == generation else { return }
            guard let http = response as? HTTPURLResponse else { throw OceanForecastError.invalidData }
            let newEntry: OceanSnapshotDisk
            let s: OceanSnapshot
            if http.statusCode == 304, let old = entry, let current = snapshot {
                s = current
                newEntry = OceanSnapshotDisk(data: old.data, etag: old.etag, checkedAt: Date())
            } else {
                guard http.statusCode == 200 else { throw OceanForecastError.http(http.statusCode) }
                s = try OceanSnapshot.read(data, version: version, expectedIDs: expectedIDs)
                newEntry = OceanSnapshotDisk(data: data, etag: http.value(forHTTPHeaderField: "ETag"), checkedAt: Date())
            }
            install(s, entry: newEntry, cached: http.statusCode == 304)
            do { try newEntry.save() } catch { message = "端末への保存に失敗しました。" }
        } catch {
            guard token == generation, !Task.isCancelled else { return }
            if let e = error as? OceanForecastError, case .http(let code) = e, code == 401 || code == 403 {
                clear(); keyExists = true; message = e.localizedDescription
            } else {
                fromCache = snapshot != nil
                message = snapshot == nil ? error.localizedDescription : "更新できません。保存済みの予測を表示中。"
            }
        }
    }
    func times(depth: Int) -> [Date] {
        guard let snapshot else { return [] }
        return depth == 0 ? snapshot.index.surfaceTimes : snapshot.index.deepTimes
    }
    func layer(id: String, depth: Int, time: Date?) -> OceanLayer? {
        guard let forecast = byID[id], let time else { return nil }
        if depth == 0 { return forecast.surfaceForecasts.first { $0.datetime == time }?.layer }
        return forecast.forecasts.first { $0.datetime == time }?.depths.first { $0.depthM == depth }
    }
}
