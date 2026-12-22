import MapKit

struct MapItem: Identifiable {
    let id: String
    let title: String
    let label: String
    let rings: [[CLLocationCoordinate2D]]
    let representative: CLLocationCoordinate2D?
    let caution: Bool
    private var extent: MKCoordinateRegion { Self.region(rings.flatMap { $0 }, padding: 1) }
    var center: CLLocationCoordinate2D { extent.center }
    var size: Double { extent.span.latitudeDelta * extent.span.longitudeDelta }
    static func region(_ points: [CLLocationCoordinate2D], padding: Double = 1.24) -> MKCoordinateRegion {
        let lats = points.map(\.latitude), lons = points.map(\.longitude)
        let s = lats.min() ?? 32.65, n = lats.max() ?? 32.65
        let w = lons.min() ?? 139.4, e = lons.max() ?? 139.4
        return MKCoordinateRegion(center: .init(latitude: (s+n)/2, longitude: (w+e)/2),
           span: .init(latitudeDelta: max(0.018,(n-s)*padding), longitudeDelta: max(0.018,(e-w)*padding)))
    }
    func contains(_ p: CLLocationCoordinate2D) -> Bool {
        rings.contains { ring in
            guard ring.count >= 4 else { return false }
            var inside = false
            var j = ring.count - 1
            for i in ring.indices {
                let a = ring[i], b = ring[j]
                if (a.latitude > p.latitude) != (b.latitude > p.latitude) {
                    let x = (b.longitude-a.longitude)*(p.latitude-a.latitude)/(b.latitude-a.latitude)+a.longitude
                    if p.longitude < x { inside.toggle() }
                }
                j = i
            }
            return inside
        }
    }
}
