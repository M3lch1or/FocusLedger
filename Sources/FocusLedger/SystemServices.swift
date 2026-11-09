import AppKit
import Combine
import FocusLedgerCore
import Foundation
import UserNotifications

enum NotificationService {
    private static let timerIdentifier = "focus-ledger-current-timer"

    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func schedule(at date: Date, title: String, body: String) {
        cancelTimerNotification()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let interval = max(1, date.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(
            identifier: timerIdentifier,
            content: content,
            trigger: trigger
        )
        UNUserNotificationCenter.current().add(request)
    }

    static func cancelTimerNotification() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [timerIdentifier]
        )
    }
}

@MainActor
enum WindowCoordinator {
    static func hideMainWindow() {
        NSApp.windows.first(where: isMainWindow)?.orderOut(nil)
    }

    static func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: isMainWindow) {
            window.makeKeyAndOrderFront(nil)
        }
    }

    private static func isMainWindow(_ window: NSWindow) -> Bool {
        window.level == .normal && !window.title.isEmpty
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var statusBarController: StatusBarController?
    private weak var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }

    func configureStatusItem(with model: AppModel) {
        self.model = model
        guard statusBarController == nil else { return }
        statusBarController = StatusBarController(model: model)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model?.flushPendingSaves() != false else {
            WindowCoordinator.showMainWindow()
            return .terminateCancel
        }
        return .terminateNow
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

@MainActor
private final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private weak var model: AppModel?
    private var cancellable: AnyCancellable?
    private var clockCancellable: AnyCancellable?
    /// Skips refreshes that would not change a pixel (e.g. model noise while
    /// a countdown is not moving).
    private var lastRenderedKey: String?
    /// Rebuilding a symbol image on every countdown tick is wasteful; the
    /// (name, phase) pair fully determines it.
    private var cachedSymbol: (key: String, image: NSImage)?

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        cancellable = model.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in
                self?.refreshButton()
            }
        }
        clockCancellable = model.clock.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in
                self?.refreshButton()
            }
        }
        refreshButton()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let model else { return }
        menu.removeAllItems()

        if let run = model.activeRun {
            let areaItem = NSMenuItem(title: run.areaName, action: nil, keyEquivalent: "")
            areaItem.isEnabled = false
            menu.addItem(areaItem)

            if model.isRunning {
                let timeItem = NSMenuItem(
                    title: DurationText.timer(model.remainingSeconds),
                    action: nil,
                    keyEquivalent: ""
                )
                timeItem.isEnabled = false
                menu.addItem(timeItem)
            }

            menu.addItem(.separator())
            if model.phase == .focusing || model.phase == .resting {
                menu.addItem(item(title: "暂停", action: #selector(pause)))
            } else if model.phase == .focusPaused || model.phase == .restPaused {
                menu.addItem(item(title: "继续", action: #selector(resume)))
            }
            menu.addItem(item(title: "打开专注账本", action: #selector(showMainWindow)))
            let stopTitle: String
            switch model.phase {
            case .focusing, .focusPaused:
                stopTitle = model.isExtraFocus ? "结束额外专注" : "停止专注(开始休息)"
            case .awaitingFocusDecision:
                stopTitle = "开始休息"
            case .resting, .restPaused:
                stopTitle = "结束休息"
            case .awaitingRestDecision, .idle:
                stopTitle = "结束本轮"
            }
            menu.addItem(item(title: stopTitle, action: #selector(interruptCurrentPhase)))
            if model.phase == .focusing || model.phase == .focusPaused || model.phase == .awaitingFocusDecision {
                menu.addItem(item(title: "停止专注(不休息)", action: #selector(stopFocusWithoutRest)))
            }
        } else {
            menu.addItem(item(title: "打开专注账本", action: #selector(showMainWindow)))
        }

        menu.addItem(.separator())
        menu.addItem(item(title: "退出专注账本", action: #selector(quit)))
    }

    private func refreshButton() {
        guard let button = statusItem.button, let model else { return }
        let text = "  \(model.menuBarText)"
        let symbolName = model.menuBarSystemImage
        let phase = model.phase
        let key = "\(text)|\(symbolName)|\(phase.rawValue)"
        guard key != lastRenderedKey else { return }
        lastRenderedKey = key

        button.title = text
        button.imagePosition = .imageLeading
        button.image = symbolImage(named: symbolName, phase: phase)
        button.toolTip = model.activeRun.map { "\($0.areaName) · \(model.menuBarText)" } ?? "专注账本"
    }

    private func symbolImage(named name: String, phase: TimerPhase) -> NSImage? {
        let key = "\(name)-\(phase.rawValue)"
        if let cachedSymbol, cachedSymbol.key == key {
            return cachedSymbol.image
        }
        let sizeConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        let colorConfiguration = NSImage.SymbolConfiguration(paletteColors: [statusColor(for: phase)])
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(sizeConfiguration.applying(colorConfiguration)) else {
            return nil
        }
        image.isTemplate = false
        cachedSymbol = (key, image)
        return image
    }

    private func statusColor(for phase: TimerPhase) -> NSColor {
        switch phase {
        case .focusing, .awaitingFocusDecision:
            return .systemRed
        case .resting, .awaitingRestDecision:
            return .systemGreen
        case .focusPaused, .restPaused:
            return .systemOrange
        case .idle:
            return .secondaryLabelColor
        }
    }

    private func item(title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func showMainWindow() {
        WindowCoordinator.showMainWindow()
    }

    @objc private func pause() {
        model?.pause()
    }

    @objc private func resume() {
        model?.resume()
    }

    @objc private func interruptCurrentPhase() {
        model?.interruptCurrentPhase()
    }

    @objc private func stopFocusWithoutRest() {
        model?.stopFocusWithoutRest()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
