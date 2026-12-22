import SwiftUI
import MapKit
import Combine

struct FieldScreen: View {
    let startJournal: (String) -> Void

    init(startJournal: @escaping (String) -> Void) {
        self.startJournal = startJournal
    }
    @State private var master: FishingMaster?
    @StateObject private var ocean = OceanSnapshotStore()
    @State private var mapDepth = 300
    @State private var chosenTime: Date?
    @State private var keyEditor = false
    @Environment(\.scenePhase) private var scenePhase
    private let refreshClock = Timer.publish(every: 600, on: .main, in: .common).autoconnect()
    private func refreshOcean(force: Bool = false) async {
        guard let master else { return }
        let ids = Set(master.grounds.filter { $0.displayRepresentative != nil }.map(\.id))
        await ocean.refresh(version: master.dataVersion, expectedIDs: ids, force: force)
    }
    @State private var loadError: String?
    @State private var area: FishingRegion?
    @State private var ground: FishingGround?
    @State private var openChart: FishingGround?
    @State private var camera: MapCameraPosition = .region(FieldScreen.whole)
    private static let whole = MKCoordinateRegion(
        center: .init(latitude: 32.65, longitude: 139.40),
        span: .init(latitudeDelta: 5.8, longitudeDelta: 4.0))

    private var items: [MapItem] {
        guard let master else { return [] }
        if let area {
            return master.grounds(in: area).compactMap { g in
                guard !g.displayBoundaries.isEmpty else { return nil }
                return MapItem(id: g.id, title: g.name, label: g.name,
                               rings: g.displayBoundaries, representative: g.displayRepresentative, caution: g.coordinateStatus != "pdf_approximate")
            }
        }
        return master.regions.compactMap { r in
            guard let ring = r.displayBoundary else { return nil }
            return MapItem(id: r.id, title: r.name, label: r.id, rings: [ring], representative: nil, caution: false)
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: back) { Label("戻る", systemImage: "chevron.left") }
                    .disabled(area == nil)
                Spacer()
                Text(ground?.name ?? area?.name ?? "伊豆諸島・全体図")
                    .font(.headline).lineLimit(1)
                Spacer()
                Button { keyEditor = true } label: {
                    Image(systemName: "key.horizontal").frame(minWidth: 32, minHeight: 32)
                }.accessibilityLabel("海況閲覧キー")
                Button { Task { await refreshOcean(force: true) } } label: {
                    Image(systemName: "arrow.clockwise").frame(minWidth: 32, minHeight: 32)
                }.disabled(ocean.loading || !ocean.keyExists).accessibilityLabel("全漁場の海況を更新")
                Button("全体図", action: reset)
            }.padding(14)
            FieldOceanBar(area: area, ocean: ocean, mapDepth: $mapDepth, chosenTime: $chosenTime)
            HStack(spacing: 0) {
                FieldMapView(items: items, area: area, ground: ground,
                             camera: $camera, ocean: ocean, mapDepth: mapDepth,
                             chosenTime: chosenTime, choose: choose)
                Divider()
                FieldSidebar(master: master, loadError: loadError, area: area, ground: ground,
                             ocean: ocean, openChart: $openChart, choose: choose,
                             startJournal: startJournal)
                    .frame(width: ground == nil ? 300 : 380)
            }.frame(maxHeight: .infinity)
        }.fullScreenCover(item: $openChart) { selected in
            FishingChartScreen(groundID: selected.id, groundName: selected.name)
        }.task {
            guard master == nil else { return }
            do { master = try FishingMaster.load() }
            catch { loadError = error.localizedDescription }
            await refreshOcean()
        }
        .onReceive(refreshClock) { _ in
            guard scenePhase == .active else { return }
            Task { await refreshOcean() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshOcean() } }
        }
        .sheet(isPresented: $keyEditor) {
            OceanKeyEditor(keyExists: ocean.keyExists) { _ in
                ocean.clear()
                Task { await refreshOcean(force: true) }
            }
        }
    }
    private func choose(_ id: String) {
        guard let master else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            if area == nil, let r = master.regions.first(where: { $0.id == id }) {
                area = r; ground = nil
                let all = (r.displayBoundary ?? []) + master.grounds(in: r).flatMap { $0.displayBoundaries.flatMap { $0 } }
                if !all.isEmpty { camera = .region(MapItem.region(all)) }
            } else if let r = area, let g = master.grounds(in: r).first(where: { $0.id == id }) {
                ground = g
                let all = g.displayBoundaries.flatMap { $0 }
                if !all.isEmpty { camera = .region(MapItem.region(all)) }
            }
        }
    }
    private func reset() {
        withAnimation { area = nil; ground = nil; camera = .region(Self.whole) }
    }
    private func back() {
        if ground != nil, let area {
            withAnimation {
                ground = nil
                let all = (area.displayBoundary ?? []) + (master?.grounds(in: area) ?? []).flatMap { $0.displayBoundaries.flatMap { $0 } }
                if !all.isEmpty { camera = .region(MapItem.region(all)) }
            }
        } else { reset() }
    }
}
