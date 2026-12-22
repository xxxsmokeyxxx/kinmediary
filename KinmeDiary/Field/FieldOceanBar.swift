import SwiftUI

struct FieldOceanBar: View {
    let area: FishingRegion?
    @ObservedObject var ocean: OceanSnapshotStore
    @Binding var mapDepth: Int
    @Binding var chosenTime: Date?

    private var mapTimes: [Date] { ocean.times(depth: mapDepth) }
    private var mapTime: Date? {
        OceanDate.selectedTime(in: mapTimes, preferred: chosenTime)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if area != nil {
                HStack(spacing: 12) {
                    Picker("水深", selection: $mapDepth) {
                        Text("表層").tag(0)
                        ForEach(Array(stride(from: 100, through: 800, by: 100)), id: \.self) { d in
                            Text("\(d)m").tag(d)
                        }
                    }.pickerStyle(.segmented)
                        .frame(maxWidth: .infinity)
                    if !mapTimes.isEmpty {
                        Picker("予測時刻", selection: Binding<Date?>(
                            get: { mapTime }, set: { chosenTime = $0 })) {
                            ForEach(mapTimes, id: \.self) { t in
                                Text(OceanDate.full(t)).tag(Optional(t))
                            }
                        }.pickerStyle(.menu)
                    }
                }
            }
            if ocean.loading { ProgressView().controlSize(.small) }
            if let snapshot = ocean.snapshot {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    if snapshot.index.windowEnd <= context.date {
                        Text("予測期限切れ").font(.caption.bold()).foregroundStyle(.orange)
                    }
                }
            } else {
                Text(ocean.keyExists ? "海況未取得" : "鍵ボタンで閲覧キーを設定")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message = ocean.message {
                Text(message).font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, area != nil || ocean.loading || ocean.snapshot == nil || ocean.message != nil ? 8 : 0)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .onChange(of: mapDepth) { _, _ in chosenTime = mapTimes.first(where: { $0 >= Date() }) ?? mapTimes.last }
        .onChange(of: mapTimes) { _, times in
            if let chosenTime, times.contains(chosenTime) { return }
            chosenTime = times.first(where: { $0 >= Date() }) ?? times.last
        }
    }
}
