import FocusLedgerCore
import SwiftUI

struct TimerPageView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                switch model.phase {
                case .idle:
                    idleContent
                case .focusing, .focusPaused:
                    activeFocusContent
                case .awaitingFocusDecision:
                    focusDecisionContent
                case .resting, .restPaused:
                    activeRestContent
                case .awaitingRestDecision:
                    restDecisionContent
                }
            }
            .frame(maxWidth: 620)
            .padding(40)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("计时")
    }

    private var idleContent: some View {
        VStack(spacing: 28) {
            PageHeading(
                icon: "timer",
                title: "开始一轮专注",
                subtitle: "选择领域和时长，开始后窗口会自动隐藏。"
            )

            if model.areas.isEmpty {
                ContentUnavailableView {
                    Label("还没有领域", systemImage: "square.grid.2x2")
                } description: {
                    Text("先创建一个领域，之后每轮专注都会归入相应领域。")
                } actions: {
                    Button("创建领域") { model.selectedPage = .areas }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                TimerConfigurationView()
                Button {
                    model.startFocus()
                    WindowCoordinator.hideMainWindow()
                } label: {
                    Label("开始专注", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
    }

    private var activeFocusContent: some View {
        VStack(spacing: 26) {
            PageHeading(
                icon: "brain.head.profile",
                title: model.activeRun?.areaName ?? "专注中",
                subtitle: model.phase == .focusPaused ? "专注已暂停" : "保持专注，完成眼前这一件事。"
            )
            CountdownCard(
                text: DurationText.timer(model.remainingSeconds),
                tint: .red,
                caption: "已专注 \(DurationText.readable(model.currentFocusedSeconds))"
            )
            HStack {
                if model.phase == .focusPaused {
                    Button("继续", systemImage: "play.fill") { model.resume() }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("暂停", systemImage: "pause.fill") { model.pause() }
                        .buttonStyle(.bordered)
                }
                Button("提前结束", systemImage: "stop.fill", role: .destructive) {
                    model.interruptCurrentPhase()
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var focusDecisionContent: some View {
        VStack(spacing: 26) {
            PageHeading(
                icon: "checkmark.circle.fill",
                title: "专注时间已到",
                subtitle: "\(model.activeRun?.areaName ?? "本轮")已专注 \(DurationText.readable(model.currentFocusedSeconds))。"
            )
            HStack(spacing: 12) {
                Button("再专注 5 分钟", systemImage: "plus.circle") {
                    model.extendFocusByFiveMinutes()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button("开始休息", systemImage: "cup.and.saucer.fill") {
                    model.beginRest()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            Button("结束本轮，不休息") { model.finishWithoutRest() }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
    }

    private var activeRestContent: some View {
        VStack(spacing: 26) {
            PageHeading(
                icon: "cup.and.saucer.fill",
                title: "休息一下",
                subtitle: model.phase == .restPaused ? "休息已暂停" : "离开屏幕、活动一下身体。"
            )
            CountdownCard(
                text: DurationText.timer(model.remainingSeconds),
                tint: .green,
                caption: "休息时间不计入专注统计"
            )
            HStack {
                if model.phase == .restPaused {
                    Button("继续", systemImage: "play.fill") { model.resume() }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("暂停", systemImage: "pause.fill") { model.pause() }
                        .buttonStyle(.bordered)
                }
                Button("结束休息", systemImage: "stop.fill") {
                    model.interruptCurrentPhase()
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var restDecisionContent: some View {
        VStack(spacing: 24) {
            PageHeading(
                icon: "sparkles",
                title: "休息时间已到",
                subtitle: "可以调整下面的设置，也可以直接沿用上一轮。"
            )
            if model.areas.isEmpty {
                Text("请先创建一个领域。")
            } else {
                TimerConfigurationView()
                Button {
                    model.startNextFocus()
                } label: {
                    Label("开始下一轮专注", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            Button("稍后再开始") { model.finishRest() }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
    }
}

private struct TimerConfigurationView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 18) {
            GridRow(alignment: .firstTextBaseline) {
                ConfigurationLabel(title: "专注领域", systemImage: "tag")
                Picker("专注领域", selection: Binding(
                    get: { model.selectedAreaID },
                    set: { model.selectedAreaID = $0 }
                )) {
                    ForEach(model.areas) { area in
                        HStack {
                            Circle().fill(Color(hex: area.colorHex)).frame(width: 8, height: 8)
                            Text(area.name)
                        }
                        .tag(Optional(area.id))
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }
            Divider().gridCellColumns(2)
            GridRow(alignment: .firstTextBaseline) {
                ConfigurationLabel(title: "专注时间", systemImage: "hourglass")
                DurationInput(
                    minutes: Binding(
                        get: { model.focusMinutes },
                        set: { model.focusMinutes = $0 }
                    ),
                    range: 1...240
                )
            }
            GridRow(alignment: .firstTextBaseline) {
                ConfigurationLabel(title: "休息时间", systemImage: "cup.and.saucer")
                DurationInput(
                    minutes: Binding(
                        get: { model.restMinutes },
                        set: { model.restMinutes = $0 }
                    ),
                    range: 1...120
                )
            }
        }
        .padding(22)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct ConfigurationLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .frame(width: 18, alignment: .center)
            Text(title)
        }
        .frame(minWidth: 102, alignment: .leading)
    }
}

private struct DurationInput: View {
    @Binding var minutes: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack(spacing: 8) {
            TextField(
                "分钟",
                value: $minutes,
                format: .number.grouping(.never)
            )
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 86)
            .onSubmit { minutes = min(range.upperBound, max(range.lowerBound, minutes)) }

            Text("分钟")
                .foregroundStyle(.secondary)

            Stepper("", onIncrement: increment, onDecrement: decrement)
            .labelsHidden()
        }
    }

    private func increment() {
        if minutes == 1 {
            minutes = min(5, range.upperBound)
        } else {
            minutes = min(range.upperBound, minutes + 5)
        }
    }

    private func decrement() {
        if minutes <= 5 {
            minutes = range.lowerBound
        } else {
            minutes = max(range.lowerBound, minutes - 5)
        }
    }
}

private struct PageHeading: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 36))
                .foregroundStyle(.tint)
            Text(title).font(.largeTitle.bold())
            Text(subtitle)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}

private struct CountdownCard: View {
    let text: String
    let tint: Color
    let caption: String

    var body: some View {
        VStack(spacing: 12) {
            Text(text)
                .font(.system(size: 66, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
            Text(caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 30)
        .frame(maxWidth: .infinity)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 20))
    }
}
