import SwiftUI
import MapKit

// PDF-derived reference chart boundaries. Not for navigation.
struct FieldMapView: View {
    let items: [MapItem]
    let area: FishingRegion?
    let ground: FishingGround?
    @Binding var camera: MapCameraPosition
    @ObservedObject var ocean: OceanSnapshotStore
    let mapDepth: Int
    let chosenTime: Date?
    let choose: (String) -> Void

    private var mapTimes: [Date] { ocean.times(depth: mapDepth) }
    private var mapTime: Date? {
        OceanDate.selectedTime(in: mapTimes, preferred: chosenTime)
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $camera, interactionModes: [.pan, .zoom]) {
                ForEach(items) { item in
                    ForEach(item.rings.indices, id: \.self) { index in
                        MapPolygon(coordinates: item.rings[index])
                            .foregroundStyle(itemColor(item).opacity(ground?.id == item.id ? 0.30 : 0.12))
                            .stroke(itemColor(item), lineWidth: ground?.id == item.id ? 3 : 2)
                    }
                    Annotation(area == nil ? item.title : "", coordinate: item.representative ?? item.center) {
                        Button { choose(item.id) } label: {
                            if area == nil {
                                Text(item.label).font(.caption.bold())
                                    .lineLimit(1)
                                    .padding(.horizontal, 9).padding(.vertical, 6)
                                    .foregroundStyle(.white)
                                    .background(itemColor(item), in: Capsule())
                            } else {
                                currentMarker(item)
                            }
                        }.buttonStyle(.plain)
                            .accessibilityLabel(item.title)
                    }
                }
            }
            .mapStyle(.hybrid(elevation: .flat))
            .mapControls { MapCompass(); MapScaleView() }
            .onTapGesture { point in
                guard let coordinate = proxy.convert(point, from: .local) else { return }
                // Overlapping outlines: pick the smallest containing outline.
                // Every area/ground remains directly accessible from the sidebar.
                if let hit = items.filter({ $0.contains(coordinate) })
                    .min(by: { $0.size < $1.size }) { choose(hit.id) }
            }
        }
    }

    private func currentMarker(_ item: MapItem) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let valid = ocean.snapshot.map { $0.index.windowEnd > context.date } ?? false
            let layer = item.representative == nil || !valid
                ? nil : ocean.layer(id: item.id, depth: mapDepth, time: mapTime)
            VStack(spacing: 3) {
                Text(item.label).font(.caption.bold()).lineLimit(1)
                if let layer, let speed = layer.speedKt {
                    HStack(spacing: 4) {
                        if let direction = layer.directionDeg {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 20, weight: .bold))
                                .rotationEffect(.degrees(direction))
                        } else {
                            Image(systemName: "minus")
                        }
                        Text(String(format: "%.2f kt", speed))
                            .font(.caption.bold().monospacedDigit())
                    }
                } else {
                    Text(ocean.snapshot != nil && !valid ? "期限切れ" : "—")
                        .font(.caption2)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .foregroundStyle(.white)
            .background(itemColor(item), in: RoundedRectangle(cornerRadius: 9))
        }
    }
    private func itemColor(_ item: MapItem) -> Color {
        if ground?.id == item.id || item.caution { return .orange }
        return KinmeTheme.teal
    }
}
