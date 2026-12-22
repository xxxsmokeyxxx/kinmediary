import Foundation
import CoreLocation

// Bundled master: intentionally no URLSession, remote version check, or downloads.
struct FishingMaster: Decodable {
    let schemaVersion: Int
    let dataVersion: String
    let regions: [FishingRegion]
    let grounds: [FishingGround]

    static func load(bundle: Bundle = .main) throws -> FishingMaster {
        guard let url = bundle.url(forResource: "FishingMaster", withExtension: "json") else {
            throw MasterError.missingResource
        }
        let master = try JSONDecoder().decode(FishingMaster.self, from: Data(contentsOf: url))
        guard master.schemaVersion == 1 else { throw MasterError.unsupportedSchema }
        guard Set(master.regions.map(\.id)).count == master.regions.count,
              Set(master.grounds.map(\.id)).count == master.grounds.count else {
            throw MasterError.duplicateID
        }
        let ids = Set(master.grounds.map(\.id))
        guard master.regions.allSatisfy({ Set($0.groundIds).isSubset(of: ids) }) else {
            throw MasterError.invalidReference
        }
        return master
    }

    func grounds(in region: FishingRegion) -> [FishingGround] {
        region.groundIds.compactMap { id in grounds.first(where: { $0.id == id }) }
    }

    var unassignedGrounds: [FishingGround] { grounds.filter { $0.regionIds.isEmpty } }

    enum MasterError: LocalizedError {
        case missingResource, unsupportedSchema, duplicateID, invalidReference
        var errorDescription: String? {
            switch self {
            case .missingResource: return "漁場マスターがアプリに含まれていません。"
            case .unsupportedSchema: return "漁場マスターの形式が未対応です。"
            case .duplicateID: return "漁場マスターに重複したIDがあります。"
            case .invalidReference: return "漁場マスターに不正なエリア参照があります。"
            }
        }
    }
}

struct FishingRegion: Decodable, Identifiable {
    let id: String
    let name: String
    let groundIds: [String]
    let geometry: FishingPolygon?
    let coordinateStatus: String
    var displayBoundary: [CLLocationCoordinate2D]? { geometry?.outerRing }
    var verifiedBoundary: [CLLocationCoordinate2D]? {
        coordinateStatus == "verified" ? geometry?.outerRing : nil
    }
}

struct FishingGround: Decodable, Identifiable {
    let id: String
    let name: String
    let regionIds: [String]
    let geometry: FishingPolygon?
    let representativePoint: FishingPoint?
    let coordinateSource: String?
    let note: String?
    let displayParts: [FishingPolygon]?
    var displayBoundaries: [[CLLocationCoordinate2D]] {
        let parts = (displayParts ?? []).compactMap { $0.outerRing }
        if !parts.isEmpty { return parts }
        guard let ring = geometry?.outerRing else { return [] }
        return [ring]
    }
    var displayRepresentative: CLLocationCoordinate2D? { representativePoint?.coordinate }
    let coordinateStatus: String
    var displayBoundary: [CLLocationCoordinate2D]? { geometry?.outerRing }
    var verifiedBoundary: [CLLocationCoordinate2D]? {
        coordinateStatus == "verified" ? geometry?.outerRing : nil
    }
    var verifiedRepresentative: CLLocationCoordinate2D? {
        coordinateStatus == "verified" ? representativePoint?.coordinate : nil
    }
}

// GeoJSON WGS84 coordinate order: longitude, latitude.
struct FishingPolygon: Decodable {
    let type: String
    let coordinates: [[[Double]]]
    var outerRing: [CLLocationCoordinate2D]? {
        guard type == "Polygon", let ring = coordinates.first, ring.count >= 4,
              ring.first == ring.last else { return nil }
        let points = ring.compactMap { validCoordinate($0) }
        let vertices = ring.dropLast().map { "\($0)" }
        return points.count == ring.count && Set(vertices).count >= 3 ? points : nil
    }
}

struct FishingPoint: Decodable {
    let type: String
    let coordinates: [Double]
    var coordinate: CLLocationCoordinate2D? {
        type == "Point" ? validCoordinate(coordinates) : nil
    }
}

private func validCoordinate(_ values: [Double]) -> CLLocationCoordinate2D? {
    guard values.count == 2, values.allSatisfy({ $0.isFinite }) else { return nil }
    let c = CLLocationCoordinate2D(latitude: values[1], longitude: values[0])
    return CLLocationCoordinate2DIsValid(c) ? c : nil
}
