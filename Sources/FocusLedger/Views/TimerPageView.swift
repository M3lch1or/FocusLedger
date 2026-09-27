import FocusLedgerCore
import SwiftUI

struct TimerPageView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                switch model.phase {
                case .idle:
                    idleContent.transition(pageTransition)
                case .focusing, .focusPaused:
                    activeFocusContent.transition(pageTransition)
                case .awaitingFocusDecision:
                    focusDecisionContent.transition(pageTransition)
                case .resting, .restPaused:
                    activeRestContent.transition(pageTransition)
                case .awaitingRestDecision:
                    restDecisionContent.transition(pageTransition)
                }
            }
            .frame(maxWidth: 600)
            .padding(.horizontal, 32)
            .padding(.vertical, 36)
            .frame(maxWidth: .infinity)
            .animation(.snappy(duration: 0.35), value: model.phase)
        }
        .navigationTitle("计时")
    }

    private var pageTransition: AnyTransition {
        .opacity.combined(with: .scale(scale: 0.98))
    }

    // MARK: - Idle Phase
    private var idleContent: some View {
        VStack(spacing: 28) {
            PageHeading(
                icon: "timer",
                title: "开始一轮专注",
                subtitle: "选择领域与时长，进入沉浸心流状态"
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
                TimerConfigurationCard()

                VStack(spacing: 8) {
                    Button {
                        model.startFocus()
                        WindowCoordinator.hideMainWindow()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 13, weight: .bold))
                            Text("开始专注")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.return, modifiers: .command)

                    Text("快捷键：⌘ + Return · 开始后窗口将自动隐藏")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Active Focus Phase
    private var activeFocusContent: some View {
        VStack(spacing: 26) {
            PageHeading(
                icon: "brain.head.profile",
                title: model.activeRun?.areaName ?? "专注中",
                subtitle: model.phase == .focusPaused ? "专注已暂停，点击继续回到心流" : "保持专注，完成眼前这一件事"
            )

            ProgressRingCard(clock: model.clock, mode: .focus)

            HStack(spacing: 16) {
                if model.phase == .focusPaused {
                    Button("继续专注", systemImage: "play.fill") { model.resume() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                } else {
                    Button("暂停", systemImage: "pause.fill") { model.pause() }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }

                Button("中断专注", systemImage: "stop.fill", role: .destructive) {
                    model.interruptCurrentPhase()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    // MARK: - Focus Decision Phase
    private var focusDecisionContent: some View {
        VStack(spacing: 26) {
            PageHeading(
                icon: "checkmark.circle.fill",
                title: "专注时间已到",
                subtitle: "\(model.activeRun?.areaName ?? "本轮")已专注 \(DurationText.readable(model.currentFocusedSeconds))，稍作调整让大脑恢复精力。",
                pulsesIcon: true
            )

            HStack(spacing: 14) {
                Button("开始休息 (\(model.restMinutes) 分钟)", systemImage: "cup.and.saucer.fill") {
                    model.beginRest()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button("再专注 5 分钟", systemImage: "plus.circle") {
                    model.extendFocusByFiveMinutes()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            Button("结束本轮，不休息") { model.finishWithoutRest() }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        }
    }

    // MARK: - Active Rest Phase
    private var activeRestContent: some View {
        VStack(spacing: 26) {
            PageHeading(
                icon: "cup.and.saucer.fill",
                title: "休息调节中",
                subtitle: model.phase == .restPaused ? "休息已暂停" : "离开屏幕、喝杯水、眺望远方放松身体"
            )

            ProgressRingCard(clock: model.clock, mode: .rest)

            HStack(spacing: 16) {
                if model.phase == .restPaused {
                    Button("继续休息", systemImage: "play.fill") { model.resume() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                } else {
                    Button("暂停", systemImage: "pause.fill") { model.pause() }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }

                Button("提前结束休息", systemImage: "stop.fill") {
                    model.interruptCurrentPhase()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    // MARK: - Rest Decision Phase
    private var restDecisionContent: some View {
        VStack(spacing: 26) {
            PageHeading(
                icon: "sparkles",
                title: "休息结束，精力充沛",
                subtitle: "可以微调下面的设置，也可以直接开始下一轮专注。",
                pulsesIcon: true
            )

            if model.areas.isEmpty {
                Text("请先创建一个领域。")
            } else {
                TimerConfigurationCard()

                Button {
                    model.startNextFocus()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text("开始下一轮专注")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            Button("稍后再开始") { model.finishRest() }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        }
    }
}

// MARK: - Configuration Card with Visual Area Chips & Presets
private struct TimerConfigurationCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Area Selector
            VStack(alignment: .leading, spacing: 10) {
                ConfigurationLabel(title: "专注领域", systemImage: "tag")

                FlowLayout(spacing: 8) {
                    ForEach(model.areas) { area in
                        let isSelected = model.selectedAreaID == area.id
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                model.selectedAreaID = area.id
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color(hex: area.colorHex))
                                    .frame(width: 8, height: 8)
                                Text(area.name)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                isSelected
                                    ? Color(hex: area.colorHex).opacity(0.18)
                                    : Color.primary.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(
                                        isSelected ? Color(hex: area.colorHex).opacity(0.6) : Color.clear,
                                        lineWidth: 1
                                    )
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            // Focus Minutes with Presets
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    ConfigurationLabel(title: "专注时长", systemImage: "hourglass")
                    Spacer()
                    DurationInput(
                        minutes: Binding(
                            get: { model.focusMinutes },
                            set: { model.focusMinutes = $0 }
                        ),
                        range: 1...240
                    )
                }

                HStack(spacing: 6) {
                    ForEach([25, 45, 50, 60, 90], id: \.self) { mins in
                        let isSelected = model.focusMinutes == mins
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                model.focusMinutes = mins
                            }
                        } label: {
                            Text("\(mins) 分钟")
                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(
                                    isSelected
                                        ? Color.accentColor.opacity(0.16)
                                        : Color.primary.opacity(0.04),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            isSelected ? Color.accentColor.opacity(0.5) : Color.clear,
                                            lineWidth: 1
                                        )
                                    )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            // Rest Minutes with Presets
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    ConfigurationLabel(title: "休息时长", systemImage: "cup.and.saucer")
                    Spacer()
                    DurationInput(
                        minutes: Binding(
                            get: { model.restMinutes },
                            set: { model.restMinutes = $0 }
                        ),
                        range: 1...120
                    )
                }

                HStack(spacing: 6) {
                    ForEach([5, 10, 15, 20], id: \.self) { mins in
                        let isSelected = model.restMinutes == mins
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                model.restMinutes = mins
                            }
                        } label: {
                            Text("\(mins) 分钟")
                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(
                                    isSelected
                                        ? Color.green.opacity(0.18)
                                        : Color.primary.opacity(0.04),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            isSelected ? Color.green.opacity(0.5) : Color.clear,
                                            lineWidth: 1
                                        )
                                    )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(22)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .hoverLift()
    }
}

private struct ConfigurationLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 13))
                .foregroundStyle(Color.accentColor)
                .frame(width: 18, alignment: .center)
            Text(title)
                .font(.headline)
        }
        .frame(minWidth: 100, alignment: .leading)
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
            .frame(width: 64)

            Text("分钟")
                .font(.subheadline)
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
    var pulsesIcon = false

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 38))
                .foregroundStyle(Color.accentColor)
                .symbolEffect(.pulse, options: .repeat(3), isActive: pulsesIcon)

            Text(title)
                .font(.largeTitle.bold())

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}

/// The live countdown ring with custom glowing tracks and area color matching.
private struct ProgressRingCard: View {
    enum Mode { case focus, rest }

    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: Clock
    let mode: Mode

    private var tint: Color {
        if mode == .rest {
            return .green
        }
        if let hex = model.activeRun?.areaColorHex {
            return Color(hex: hex)
        }
        return Color.brand
    }

    private var isPaused: Bool {
        model.phase == .focusPaused || model.phase == .restPaused
    }

    private var caption: String {
        mode == .focus
            ? "已专注 \(DurationText.readable(model.currentFocusedSeconds)) · 保持心流"
            : "身心调节中 · 休息时间不计入专注统计"
    }

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                // Subtle ambient glow
                RadialGradient(
                    colors: [tint.opacity(0.12), .clear],
                    center: .center,
                    startRadius: 50,
                    endRadius: 140
                )

                // Background track
                Circle()
                    .stroke(tint.opacity(0.12), lineWidth: 14)

                // Progress stroke
                Circle()
                    .trim(from: 0, to: model.timerProgress)
                    .stroke(
                        LinearGradient(
                            colors: [tint.opacity(0.75), tint],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1.0), value: model.timerProgress)

                // Inside center content
                VStack(spacing: 6) {
                    if isPaused {
                        HStack(spacing: 4) {
                            Image(systemName: "pause.fill")
                                .font(.system(size: 10))
                            Text("已暂停")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.12), in: Capsule())
                        .transition(.scale.combined(with: .opacity))
                    }

                    Text(DurationText.timer(model.remainingSeconds))
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(
                            LinearGradient(
                                colors: [tint, tint.opacity(0.85)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    Text(mode == .focus ? (model.activeRun?.areaName ?? "专注中") : "休息调节")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 256, height: 256)

            HStack(spacing: 6) {
                Image(systemName: mode == .focus ? "brain.head.profile" : "cup.and.saucer.fill")
                    .font(.caption)
                    .foregroundStyle(tint)
                Text(caption)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 32)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(tint.opacity(0.14), lineWidth: 1)
        )
        .hoverLift()
    }
}
