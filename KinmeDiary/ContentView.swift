import SwiftUI
import MapKit
import Combine

// PDF-derived reference chart boundaries. Not for navigation.
private let navy = Color(red: 0.05, green: 0.16, blue: 0.23)
private let teal = Color(red: 0.06, green: 0.50, blue: 0.53)

struct ContentView: View {
    @AppStorage("demoVessel") private var vessel = "第88鷹丸"
    @State private var page = 0
    @State private var selectedGround: String?
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { page = 0 } label: {
                    Label("KinmeField", systemImage: "house.fill")
                        .font(.title2.bold())
                }.buttonStyle(.plain)
                Spacer()
                Text("漁場図・確認版").font(.caption.bold())
                    .padding(8).background(.orange.opacity(0.20), in: Capsule())
                Picker("船", selection: $vessel) {
                    ForEach(["第88鷹丸", "第55鷹丸", "第5朝潮丸"], id: \.self) { Text($0).tag($0) }
                }.tint(.white)
            }.padding(20).foregroundStyle(.white).background(navy)
            switch page {
            case 1:
                FieldScreen { name in selectedGround = name; page = 2 }
            case 2:
                JournalDemo(vessel: vessel, ground: selectedGround)
            default:
                VStack(alignment: .leading, spacing: 24) {
                    Text("操業をサポート").font(.largeTitle.bold())
                    Text("漁場の海況を確認し、操業を記録する").foregroundStyle(.secondary)
                    HStack(spacing: 20) {
                        menu("漁場データを見る", "水深別の潮向・流速予測", "map.fill", navy) { page = 1 }
                        menu("漁労日誌をつける", "投縄・揚縄・漁獲量", "book.closed.fill", teal) {
                            selectedGround = nil; page = 2
                        }
                    }
                    Spacer(minLength: 0)
                }.padding(40).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Color(uiColor: .systemGroupedBackground))
            }
        }
        .preferredColorScheme(.light)
    }
    private func menu(_ title: String, _ subtitle: String, _ icon: String, _ color: Color,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: icon).font(.system(size: 44, weight: .medium))
                Text(title).font(.title.bold())
                Text(subtitle).font(.headline).opacity(0.8)
                Spacer(minLength: 0)
                Image(systemName: "arrow.right").font(.title2)
            }.padding(28).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 240, alignment: .leading)
                .background(color, in: RoundedRectangle(cornerRadius: 24))
        }.buttonStyle(.plain)
    }
}

private struct FieldScreen: View {
    var startJournal: (String) -> Void
    @State private var master: FishingMaster?
    @StateObject private var ocean = OceanSnapshotStore()
    @State private var mapDepth = 300
    @State private var chosenTime: Date?
    @State private var keyEditor = false
    @Environment(\.scenePhase) private var scenePhase
    private let refreshClock = Timer.publish(every: 600, on: .main, in: .common).autoconnect()
    private var mapTimes: [Date] { ocean.times(depth: mapDepth) }
    private var mapTime: Date? {
        if let chosenTime, mapTimes.contains(chosenTime) { return chosenTime }
        return mapTimes.first(where: { $0 >= Date() }) ?? mapTimes.last
    }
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
            oceanBar
            HStack(spacing: 0) {
                mapView
                Divider()
                sidebar.frame(width: ground == nil ? 300 : 380)
            }
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text("海図から読み取った参考範囲です。原図・測地系未照合／航海用不可")
                Spacer()
                Text("漁場図：端末内蔵／海況：Copernicus")
            }.font(.caption.weight(.medium)).foregroundStyle(.orange)
                .padding(10).background(Color(uiColor: .secondarySystemGroupedBackground))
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
    private var mapView: some View {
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
    private var oceanBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                if ocean.loading { ProgressView().controlSize(.small) }
                if let snapshot = ocean.snapshot {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text(snapshot.index.windowEnd <= context.date
                             ? "予測期限切れ"
                             : "海況：\(snapshot.index.groundCount)漁場")
                            .font(.caption.bold())
                            .foregroundStyle(snapshot.index.windowEnd <= context.date ? Color.orange : Color.secondary)
                    }
                } else {
                    Text(ocean.keyExists ? "海況未取得" : "鍵ボタンで閲覧キーを設定")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let checked = ocean.checkedAt {
                    Text("最終確認：\(OceanDate.full(checked)) JST").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if area != nil {
                    Picker("水深", selection: $mapDepth) {
                        Text("表層").tag(0)
                        ForEach(Array(stride(from: 100, through: 800, by: 100)), id: \.self) { d in
                            Text("\(d)m").tag(d)
                        }
                    }.pickerStyle(.segmented)
                    if !mapTimes.isEmpty {
                        Picker("予測時刻", selection: Binding<Date?>(
                            get: { mapTime }, set: { chosenTime = $0 })) {
                            ForEach(mapTimes, id: \.self) { t in
                                Text(OceanDate.full(t)).tag(Optional(t))
                            }
                        }.pickerStyle(.menu)
                        Text("JST").font(.caption2)
                    }
                }
            }
            if let message = ocean.message {
                Text(message).font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .onChange(of: mapDepth) { _, _ in chosenTime = mapTimes.first(where: { $0 >= Date() }) ?? mapTimes.last }
        .onChange(of: mapTimes) { _, times in
            if let chosenTime, times.contains(chosenTime) { return }
            chosenTime = times.first(where: { $0 >= Date() }) ?? times.last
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
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let loadError {
                Text("漁場マスターを読み込めません").font(.headline)
                Text(loadError).font(.caption).foregroundStyle(.secondary)
            } else if let ground {
                ScrollView { groundDetail(ground) }
            } else if let master {
                Text(area == nil ? "エリアを選択" : "個別漁場を選択")
                    .font(.title2.bold())
                Text("地図の枠・漁場名、または一覧をタップ")
                    .font(.subheadline).foregroundStyle(.secondary)
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if let area {
                            ForEach(master.grounds(in: area)) { g in
                                listButton(groundLabel(g.id), g.name,
                                           g.coordinateStatus == "pdf_approximate" ? nil : "座標要確認") { choose(g.id) }
                            }
                        } else {
                            ForEach(master.regions) { r in
                                listButton(r.id, r.name, "\(r.groundIds.count)漁場") { choose(r.id) }
                            }
                            if !master.unassignedGrounds.isEmpty {
                                Section {
                                    ForEach(master.unassignedGrounds) { g in
                                        VStack(alignment: .leading) {
                                            Text("\(groundLabel(g.id))　\(g.name)").font(.subheadline.bold())
                                            Text("所属・座標要確認（地図未表示）").font(.caption).foregroundStyle(.orange)
                                        }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                                    }
                                } header: { Text("未分類").font(.headline) }
                            }
                        }
                    }
                }
            } else {
                ProgressView("漁場マスターを読み込み中")
            }
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
    }
    private func listButton(_ id: String, _ name: String, _ detail: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(id).font(.caption.bold()).foregroundStyle(teal)
                    Text(name).font(.headline).foregroundStyle(.primary)
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }.padding(12).background(.white, in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain)
    }
    private func groundDetail(_ g: FishingGround) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(groundLabel(g.id)).font(.caption.bold()).foregroundStyle(teal)
            Text(g.name).font(.title2.bold())
            Button { openChart = g } label: {
                Label("海図PDFを見る", systemImage: "doc.richtext")
                    .font(.headline).frame(maxWidth: .infinity).padding(10)
            }
            .buttonStyle(.borderedProminent)
            .tint(navy)
            if let c = g.displayRepresentative {
                Text("図郭の参考中心").font(.caption).foregroundStyle(.secondary)
                Text(String(format: "%.5f°N  %.5f°E", c.latitude, c.longitude))
                    .font(.subheadline.monospacedDigit())
            }
            Text(g.note ?? "原図未照合").font(.caption).foregroundStyle(.orange)
            Divider()
            if g.displayRepresentative != nil {
                OceanForecastPanel(groundID: g.id, groundName: g.name, store: ocean)
                    .id(g.id)
            } else {
                Label("座標未確定のため海況データなし", systemImage: "exclamationmark.circle")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Button { startJournal(g.name) } label: {
                Label("この漁場で日誌を開始", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity).padding(8)
            }.buttonStyle(.borderedProminent).tint(teal)
        }
    }
    private func itemColor(_ item: MapItem) -> Color {
        if ground?.id == item.id || item.caution { return .orange }
        return teal
    }
    private func groundLabel(_ id: String) -> String { "南" + id.replacingOccurrences(of: "_", with: "-") }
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
private struct MapItem: Identifiable {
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

private struct JournalDemo: View {
    let vessel: String
    let ground: String?
    @State private var name = ""
    @State private var amount = ""
    @State private var line = 1
    @State private var status = 0
    @State private var records: [String] = []
    var body: some View {
        Form {
            Section("操業情報") {
                LabeledContent("船", value: vessel)
                TextField("漁場名", text: $name)
                Picker("縄", selection: $line) {
                    ForEach(1...3, id: \.self) { Text("\($0)本目").tag($0) }
                }.disabled(status != 0)
            }
            Section("操業記録（デモ）") {
                Button("投縄開始") { status = 1; records.append("\(line)本目 投縄開始") }.disabled(status != 0 || name.isEmpty)
                Button("揚縄開始") { status = 2; records.append("\(line)本目 揚縄開始") }.disabled(status != 1)
                HStack {
                    TextField("漁獲量 kg", text: $amount).keyboardType(.decimalPad)
                    Button("区間漁獲を記録") {
                        records.append("\(line)本目 漁獲 \(amount) kg"); amount = ""
                    }.disabled(status != 2 || (Double(amount) ?? -1) < 0)
                }
                Button("揚縄終了") { records.append("\(line)本目 揚縄終了"); status = 0 }.disabled(status != 2)
            }
            Section("この画面での仮記録") {
                ForEach(Array(records.enumerated()), id: \.offset) { item in Text(item.element) }
                Text("デモではGPS・音声入力・サーバー保存は未接続。画面を離れると記録は消えます。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.onAppear { name = ground ?? "" }
    }
}
