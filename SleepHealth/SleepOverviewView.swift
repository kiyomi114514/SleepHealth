import SwiftUI

struct SleepOverviewView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "暂无睡眠记录",
                systemImage: "bed.double",
                description: Text("接入 Apple 健康后，你可以在这里查看睡眠时长和变化趋势。")
            )
            .navigationTitle("睡眠概览")
        }
    }
}

#Preview {
    SleepOverviewView()
}
