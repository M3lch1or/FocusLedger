import SwiftUI

@main
struct FocusLedgerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("专注账本", id: "main") {
            RootView()
                .environmentObject(model)
                .tint(Color.brand)
                .preferredColorScheme(model.theme.colorScheme)
                .frame(minWidth: 780, minHeight: 520)
                .onAppear {
                    model.applyTheme()
                    appDelegate.configureStatusItem(with: model)
                }
        }
        .defaultSize(width: 940, height: 640)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("补录专注记录...") {
                    model.isShowingManualEntry = true
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }
    }
}
