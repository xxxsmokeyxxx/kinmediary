import SwiftUI

struct ContentView: View {
    @AppStorage("demoVessel") private var vessel = "第88鷹丸"
    @State private var page = 0
    @State private var selectedGround: String?
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { page = 0 } label: {
                    Label("きんめ日誌", systemImage: "house.fill")
                        .font(.title2.bold())
                }.buttonStyle(.plain)
                Spacer()
                Text("漁場図・確認版").font(.caption.bold())
                    .padding(8).background(.orange.opacity(0.20), in: Capsule())
                Picker("船", selection: $vessel) {
                    ForEach(["第88鷹丸", "第55鷹丸", "第5朝潮丸"], id: \.self) { Text($0).tag($0) }
                }.tint(.white)
            }.padding(20).foregroundStyle(.white).background(KinmeTheme.navy)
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
                        menu("漁場データを見る", "水深別の潮向・流速予測", "map.fill", KinmeTheme.navy) { page = 1 }
                        menu("漁労日誌をつける", "投縄・揚縄・漁獲量", "book.closed.fill", KinmeTheme.teal) {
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
