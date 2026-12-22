import SwiftUI
import CoreLocation

struct FieldSidebar: View {
    let master: FishingMaster?
    let loadError: String?
    let area: FishingRegion?
    let ground: FishingGround?
    @ObservedObject var ocean: OceanSnapshotStore
    @Binding var openChart: FishingGround?
    let choose: (String) -> Void
    let startJournal: (String) -> Void

    var body: some View {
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
                    Text(id).font(.caption.bold()).foregroundStyle(KinmeTheme.teal)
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
            Text(groundLabel(g.id)).font(.caption.bold()).foregroundStyle(KinmeTheme.teal)
            Text(g.name).font(.title2.bold())
            Button { openChart = g } label: {
                Label("海図PDFを見る", systemImage: "doc.richtext")
                    .font(.headline).frame(maxWidth: .infinity).padding(10)
            }
            .buttonStyle(.borderedProminent)
            .tint(KinmeTheme.navy)
            if let c = g.displayRepresentative {
                Text("図郭の参考中心").font(.caption).foregroundStyle(.secondary)
                Text(String(format: "%.5f°N  %.5f°E", c.latitude, c.longitude))
                    .font(.subheadline.monospacedDigit())
            }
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
            }.buttonStyle(.borderedProminent).tint(KinmeTheme.teal)
        }
    }
    private func groundLabel(_ id: String) -> String { "南" + id.replacingOccurrences(of: "_", with: "-") }
}
