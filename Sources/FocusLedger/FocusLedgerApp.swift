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
                .frame(minWidth: 780, minHeight: 520)
                .onAppear {
                    appDelegate.configureStatusItem(with: model)
                }
        }
        .defaultSize(width: 940, height: 640)
    }
}
