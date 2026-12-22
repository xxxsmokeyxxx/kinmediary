import Foundation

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
