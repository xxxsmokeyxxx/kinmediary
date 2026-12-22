import Foundation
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
