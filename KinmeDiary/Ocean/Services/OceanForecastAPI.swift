import Foundation

final class OceanNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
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
