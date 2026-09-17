import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selectedPage) {
                Label("计时", systemImage: "timer")
                    .tag(AppModel.Page.timer)
                Label("每日统计", systemImage: "chart.bar.xaxis")
                    .tag(AppModel.Page.statistics)
                Label("领域", systemImage: "square.grid.2x2")
                    .tag(AppModel.Page.areas)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            Group {
                switch model.selectedPage {
                case .timer:
                    TimerPageView()
                case .statistics:
                    StatisticsView()
                case .areas:
                    AreasView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .alert("出现问题", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("好") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "未知错误")
        }
    }
}
