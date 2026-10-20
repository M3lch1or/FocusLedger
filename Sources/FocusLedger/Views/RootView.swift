import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationSplitView {
            LedgerSidebar(navigation: model.navigation)
        } detail: {
            LedgerPages(navigation: model.navigation)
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

/// Only the navigation hosts observe selection. Ledger pages keep their state
/// without subscribing to navigation changes through the shared app model.
private struct LedgerSidebar: View {
    @ObservedObject var navigation: PageNavigation

    var body: some View {
        List(selection: $navigation.selectedPage) {
            row("计时", image: "timer", color: .brand, page: .timer)
            row("统计", image: "chart.bar.xaxis", color: .purple, page: .statistics)
            row("领域", image: "square.grid.2x2", color: .orange, page: .areas)
            row("设置", image: "gearshape", color: .secondary, page: .settings)
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        .safeAreaInset(edge: .bottom) {
            SidebarFooterThemeView()
        }
    }

    private func row(_ title: String, image: String, color: Color, page: AppModel.Page) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: image).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        // Handle the row tap directly instead of waiting for List's selection
        // delivery. The binding still supports keyboard and accessibility input.
        .simultaneousGesture(TapGesture().onEnded {
            if navigation.selectedPage != page { navigation.selectedPage = page }
        })
        .tag(page)
    }
}

private struct LedgerPages: View {
    @ObservedObject var navigation: PageNavigation

    var body: some View {
        ZStack {
            TimerPageView()
                .opacity(navigation.selectedPage == .timer ? 1 : 0)
                .allowsHitTesting(navigation.selectedPage == .timer)

            StatisticsView()
                .opacity(navigation.selectedPage == .statistics ? 1 : 0)
                .allowsHitTesting(navigation.selectedPage == .statistics)

            AreasView()
                .opacity(navigation.selectedPage == .areas ? 1 : 0)
                .allowsHitTesting(navigation.selectedPage == .areas)

            SettingsPageView()
                .opacity(navigation.selectedPage == .settings ? 1 : 0)
                .allowsHitTesting(navigation.selectedPage == .settings)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(navigation.selectedPage.title)
        .overlay {
            LedgerCelebrationOverlay()
        }
    }
}

private struct LedgerCelebrationOverlay: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            ConfettiView(trigger: $model.confettiTrigger)
            ToastHUDView(toast: model.currentToast)
        }
    }
}
