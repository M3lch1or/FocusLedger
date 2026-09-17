import FocusLedgerCore
import SwiftUI

struct MenuBarContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if let run = model.activeRun {
                Text(run.areaName).font(.headline)
                if model.isRunning {
                    Text(DurationText.timer(model.remainingSeconds))
                        .font(.title2.monospacedDigit())
                }
                Divider()
                if model.phase == .focusing || model.phase == .resting {
                    Button("暂停") { model.pause() }
                } else if model.phase == .focusPaused || model.phase == .restPaused {
                    Button("继续") { model.resume() }
                }
                Button("打开专注账本") { WindowCoordinator.showMainWindow() }
                Button("中断当前阶段", role: .destructive) {
                    model.interruptCurrentPhase()
                }
            } else {
                Button("打开专注账本") { WindowCoordinator.showMainWindow() }
            }
            Divider()
            Button("退出专注账本") { NSApp.terminate(nil) }
        }
    }
}
