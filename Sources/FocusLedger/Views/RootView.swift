import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selectedPage) {
                Label {
                    Text("计时")
                } icon: {
                    Image(systemName: "timer").foregroundStyle(Color.brand)
                }
                .tag(AppModel.Page.timer)
                Label {
                    Text("每日统计")
                } icon: {
                    Image(systemName: "chart.bar.xaxis").foregroundStyle(.purple)
                }
                .tag(AppModel.Page.statistics)
                Label {
                    Text("领域")
                } icon: {
                    Image(systemName: "square.grid.2x2").foregroundStyle(.orange)
                }
                .tag(AppModel.Page.areas)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .safeAreaInset(edge: .bottom) {
                SidebarFooterThemeView()
            }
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
        .sheet(isPresented: $model.isShowingManualEntry) {
            ManualSessionSheet(initialDate: model.statisticsDate)
                .environmentObject(model)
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
