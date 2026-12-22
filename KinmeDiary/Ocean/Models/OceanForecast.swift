import Foundation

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
enum OceanValidation {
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
