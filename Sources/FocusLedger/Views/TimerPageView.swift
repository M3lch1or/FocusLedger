import FocusLedgerCore
import SwiftUI

struct TimerPageView: View {
    @EnvironmentObject private var model: AppModel
    @State private var extraFocusMinutes = 5

    private var selectedExtraFocusMinutes: Int? {
        model.extraFocusMinutePresets.contains(extraFocusMinutes)
            ? extraFocusMinutes : model.extraFocusMinutePresets.first
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                HStack {
                    Spacer()
                    Button {
                        model.isShowingManualEntry = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Text("补录专注")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .help("手动补录一条已完成的专注记录 (⌘N)")
                }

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
        .onChange(of: model.extraFocusMinutePresets) { _, presets in
            if !presets.contains(extraFocusMinutes) {
                extraFocusMinutes = presets.first ?? 0
            }
        }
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
                    .disabled(!canStartFocus)
                    .keyboardShortcut(.return, modifiers: .command)

                    if !canStartFocus {
                        if let areaID = model.selectedAreaID, let area = model.areas.first(where: { $0.id == areaID }) {
                            if area.projects.filter({ !$0.isArchived }).isEmpty {
                                Text("提示：请先在“\(area.name)”下添加一个阶段性子项目（如：实验 A、刷题）")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            } else {
                                Text("提示：请选择该领域下的一个阶段性子项目后再开始")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        } else {
                            Text("提示：请先选择一个大类领域")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    } else {
                        Text("快捷键：⌘ + Return · 开始后窗口将自动隐藏")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    private var canStartFocus: Bool {
        guard let areaID = model.selectedAreaID,
              let area = model.areas.first(where: { $0.id == areaID }),
              let projectID = model.selectedProjectID,
              area.projects.contains(where: { $0.id == projectID && !$0.isArchived }) else {
            return false
        }
        return true
    }

    // MARK: - Active Focus Phase
    private var activeFocusContent: some View {
        VStack(spacing: 26) {
            VStack(spacing: 10) {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 38))
                    .foregroundStyle(Color.accentColor)

                Menu {
                    Section("切换专注领域与子项目") {
                        ForEach(model.areas) { area in
                            let activeProjects = area.projects.filter { !$0.isArchived }
                            if !activeProjects.isEmpty {
                                Section(area.name) {
                                    ForEach(activeProjects) { project in
                                        Button {
                                            withAnimation(.snappy(duration: 0.2)) {
                                                model.updateActiveRun(area: area, project: project)
                                            }
                                        } label: {
                                            let isCurrent = (area.id == model.activeRun?.areaID && project.id == model.activeRun?.projectID)
                                            if isCurrent {
                                                Label("\(area.name) · \(project.name)", systemImage: "checkmark")
                                            } else {
                                                Text("\(area.name) · \(project.name)")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        let areaName = model.activeRun?.areaName ?? "专注中"
                        let projectName = model.activeRun?.projectName
                        if let projectName, !projectName.isEmpty {
                            Text("\(areaName) · \(projectName)")
                                .font(.largeTitle.bold())
                                .foregroundStyle(.primary)
                        } else {
                            Text(areaName)
                                .font(.largeTitle.bold())
                                .foregroundStyle(.primary)
                        }

                        Image(systemName: "chevron.up.chevron.down")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("点击更换当前专注领域或子项目")

                Text(model.phase == .focusPaused ? "专注已暂停，点击继续回到心流" : "保持专注，完成眼前这一件事")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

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

                Button(model.isExtraFocus ? "结束额外专注" : "中断专注", systemImage: "stop.fill", role: model.isExtraFocus ? nil : .destructive) {
                    model.interruptCurrentPhase()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    // MARK: - Focus Decision Phase
    private var focusDecisionContent: some View {
        VStack(spacing: 24) {
            let areaName = model.activeRun?.areaName ?? "本轮"
            let projectName = model.activeRun?.projectName ?? ""
            let fullTitle = projectName.isEmpty ? areaName : "\(areaName) · \(projectName)"
            let areaColorHex = model.activeRun?.areaColorHex ?? "#0A84FF"

            // Celebration Badge & Glowing Halo
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color(hex: areaColorHex).opacity(0.18))
                        .frame(width: 86, height: 86)
                        .blur(radius: 8)

                    Circle()
                        .fill(Color(hex: areaColorHex).opacity(0.12))
                        .frame(width: 72, height: 72)

                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(Color(hex: areaColorHex))
                        .symbolEffect(.bounce, value: model.confettiTrigger)
                }

                HStack(spacing: 10) {
                    Text("🎉 专注达成！太棒了")
                        .font(.system(size: 25, weight: .bold))
                        .multilineTextAlignment(.center)

                    Button {
                        model.triggerCelebration()
                    } label: {
                        Image(systemName: "sparkles")
                            .font(.title3)
                            .foregroundStyle(.orange)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("放彩带")
                    .help("点击再次播放粒子庆祝彩带")
                }
            }
            .frame(maxWidth: .infinity)

            // Quick Achievement Stats Cards
            let now = Date()
            let today = FocusStatistics.ledgerDay(of: now, dayStartHour: model.dayStartHour)
            let pendingStart = model.currentFocusedSeconds > 0 ? model.activeRun?.sessionStartedAt : nil
            let todaySessions = FocusStatistics.sessions(
                on: today,
                from: model.sessions,
                dayStartHour: model.dayStartHour
            )
            let pendingIsToday = pendingStart.map {
                FocusStatistics.ledgerDay(of: $0, dayStartHour: model.dayStartHour) == today
            } ?? false
            let todayFocusSeconds = FocusStatistics.total(fromDaySessions: todaySessions)
                + (pendingIsToday ? model.currentFocusedSeconds : 0)
            let streak = FocusStatistics.currentStreak(
                from: model.sessions,
                dayStartHour: model.dayStartHour,
                includingFocusStartedAt: pendingStart,
                today: now
            )

            FlowLayout(spacing: 12, alignment: .center) {
                celebrationStatPill(icon: "checkmark.circle.fill", title: "今日累计", value: DurationText.readable(todayFocusSeconds), color: .green)
                celebrationStatPill(icon: "flame.fill", title: "连续打卡", value: "\(streak) 天", color: .orange)
                celebrationStatPill(icon: "hourglass", title: "本次投入", value: DurationText.readable(model.currentFocusedSeconds), color: Color(hex: areaColorHex))
                if model.currentExtraFocusedSeconds > 0 {
                    celebrationStatPill(icon: "plus.circle.fill", title: "额外完成", value: DurationText.readable(model.currentExtraFocusedSeconds), color: .green)
                }
            }

            // Area attribution menu
            Menu {
                Section("更改本轮记录归属") {
                    ForEach(model.areas) { area in
                        let activeProjects = area.projects.filter { !$0.isArchived }
                        if !activeProjects.isEmpty {
                            Section(area.name) {
                                ForEach(activeProjects) { project in
                                    Button {
                                        withAnimation(.snappy(duration: 0.2)) {
                                            model.updateActiveRun(area: area, project: project)
                                        }
                                    } label: {
                                        let isCurrent = (area.id == model.activeRun?.areaID && project.id == model.activeRun?.projectID)
                                        if isCurrent {
                                            Label("\(area.name) · \(project.name)", systemImage: "checkmark")
                                        } else {
                                            Text("\(area.name) · \(project.name)")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(hex: areaColorHex))
                        .frame(width: 8, height: 8)
                    Text("当前记录：\(fullTitle)")
                        .font(.subheadline.weight(.medium))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.06), in: Capsule())
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("若选错领域或子项目，可在此更正")

            VStack(spacing: 16) {
                HStack(alignment: .top, spacing: 20) {
                    completionRestAction
                    completionFocusAction
                }

                Button("结束本轮，不休息") { model.finishWithoutRest() }
                    .buttonStyle(.plain)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .onAppear {
            model.triggerCelebration()
        }
    }

    private var completionRestAction: some View {
        VStack(spacing: 14) {
            Text("本次休息时长")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                model.beginRest()
            } label: {
                Label("开始休息", systemImage: "cup.and.saucer.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .help("开始休息 \(model.restMinutes) 分钟")

            EditablePresetPills(
                selectedMinutes: Binding(get: { model.restMinutes }, set: { model.restMinutes = $0 }),
                presets: model.restMinutePresets,
                accentColor: .green,
                range: 1...120,
                onSelect: { model.restMinutes = $0 },
                onAdd: { model.addRestPreset($0) },
                onRemove: { model.removeRestPreset($0) },
                onReset: { model.resetRestPresets() },
                alignment: .center,
                leadingContent: EmptyView()
            )
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var completionFocusAction: some View {
        VStack(spacing: 14) {
            Text("追加专注时长")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                if let minutes = selectedExtraFocusMinutes {
                    model.extendFocus(minutes: minutes)
                }
            } label: {
                Label("继续专注", systemImage: "plus.circle")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(selectedExtraFocusMinutes == nil)
            .help("按选中的时长开始额外专注")

            EditablePresetPills(
                selectedMinutes: Binding(
                    get: { selectedExtraFocusMinutes ?? 0 },
                    set: { extraFocusMinutes = $0 }
                ),
                presets: model.extraFocusMinutePresets,
                accentColor: Color.brand,
                range: 1...240,
                onSelect: { extraFocusMinutes = $0 },
                onAdd: { model.addExtraFocusPreset($0) },
                onRemove: { model.removeExtraFocusPreset($0) },
                onReset: { model.extraFocusMinutePresets = [5] },
                alignment: .center,
                leadingContent: EmptyView()
            )
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func celebrationStatPill(icon: String, title: String, value: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.primary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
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
                title: "休息时间到",
                subtitle: "还需要放松？可以继续休息，也可以开始下一轮专注。",
                pulsesIcon: true
            )

            RestDurationConfiguration(
                title: "继续休息时长",
                summary: "本轮已休息 \(DurationText.readable(model.recordedRestSeconds))"
            )
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))

            Button {
                model.continueRest(minutes: model.restMinutes)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 13, weight: .bold))
                    Text("继续休息")
                        .font(.headline)
                }
                .frame(width: 196, height: 36)
                .foregroundStyle(Color(hex: "#24432D"))
                .background(Color(hex: "#CCE8D2"), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)

            if model.areas.isEmpty {
                Text("请先创建一个领域。")
            } else {
                TimerConfigurationCard(showsRestDuration: false, showsFocusDurationInput: false)

                Button {
                    model.startNextFocus()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text("开始下一轮专注")
                            .font(.headline)
                    }
                    .frame(width: 180)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canStartFocus)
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
    var showsRestDuration = true
    var showsFocusDurationInput = true
    @State private var isAddingProject = false
    @State private var newProjectName = ""

    private var selectedArea: FocusArea? {
        model.areas.first(where: { $0.id == model.selectedAreaID })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // 1. 大类领域
            VStack(alignment: .leading, spacing: 10) {
                ConfigurationLabel(title: "大类领域", systemImage: "folder")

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

            // 2. 阶段性子项目
            if let area = selectedArea {
                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        ConfigurationLabel(title: "阶段性子项目", systemImage: "target")
                        Spacer()
                        if !isAddingProject {
                            Button {
                                isAddingProject = true
                            } label: {
                                Label("新建子项目", systemImage: "plus")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.accentColor)
                        }
                    }

                    let activeProjects = area.projects.filter { !$0.isArchived }
                    if activeProjects.isEmpty && !isAddingProject {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("“\(area.name)”下暂无阶段性子项目，请点击右上角添加（如：做实验、刷题）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        FlowLayout(spacing: 8) {
                            ForEach(activeProjects) { project in
                                let isSelected = model.selectedProjectID == project.id
                                Button {
                                    withAnimation(.snappy(duration: 0.18)) {
                                        model.selectedProjectID = project.id
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(Color(hex: project.colorHex))
                                            .frame(width: 8, height: 8)
                                        Text(project.name)
                                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        isSelected
                                            ? Color(hex: project.colorHex).opacity(0.18)
                                            : Color.primary.opacity(0.04),
                                        in: RoundedRectangle(cornerRadius: 8)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .strokeBorder(
                                                isSelected ? Color(hex: project.colorHex).opacity(0.6) : Color.clear,
                                                lineWidth: 1
                                            )
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if isAddingProject {
                        HStack(spacing: 8) {
                            TextField("输入子项目名称 (如：做实验 A、刷面经)", text: $newProjectName)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(saveNewProject)

                            Button("保存并选中", action: saveNewProject)
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(newProjectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            Button("取消") {
                                newProjectName = ""
                                isAddingProject = false
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.top, 4)
                    }
                }
            }

            Divider()

            // Focus Minutes with Presets
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    ConfigurationLabel(title: "专注时长", systemImage: "hourglass")
                    Spacer()
                    if showsFocusDurationInput {
                        DurationInput(
                            minutes: Binding(
                                get: { model.focusMinutes },
                                set: { model.focusMinutes = $0 }
                            ),
                            range: 1...240
                        )
                    }
                }

                EditablePresetPills(
                    selectedMinutes: Binding(
                        get: { model.focusMinutes },
                        set: { model.focusMinutes = $0 }
                    ),
                    presets: model.focusMinutePresets,
                    accentColor: Color.accentColor,
                    range: 1...240,
                    onSelect: { model.focusMinutes = $0 },
                    onAdd: { model.addFocusPreset($0) },
                    onRemove: { model.removeFocusPreset($0) },
                    onReset: { model.resetFocusPresets() },
                    leadingContent: EmptyView()
                )
            }

            if showsRestDuration {
                Divider()
                RestDurationConfiguration()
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

    private func saveNewProject() {
        guard let area = selectedArea else { return }
        let clean = newProjectName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if let proj = model.addProject(toAreaID: area.id, name: clean) {
            model.selectedProjectID = proj.id
        }
        newProjectName = ""
        isAddingProject = false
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

/// Rest presets with either a duration input or a summary of the completed rest.
private struct RestDurationConfiguration: View {
    @EnvironmentObject private var model: AppModel
    var title = "休息时长"
    var summary: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                ConfigurationLabel(title: title, systemImage: "cup.and.saucer")
                Spacer()
                if let summary {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    DurationInput(
                        minutes: Binding(get: { model.restMinutes }, set: { model.restMinutes = $0 }),
                        range: 1...120
                    )
                }
            }
            EditablePresetPills(
                selectedMinutes: Binding(get: { model.restMinutes }, set: { model.restMinutes = $0 }),
                presets: model.restMinutePresets,
                accentColor: .green,
                range: 1...120,
                onSelect: { model.restMinutes = $0 },
                onAdd: { model.addRestPreset($0) },
                onRemove: { model.removeRestPreset($0) },
                onReset: { model.resetRestPresets() },
                leadingContent: EmptyView()
            )
        }
    }
}

// MARK: - Editable Preset Pills
private struct EditablePresetPills<LeadingContent: View>: View {
    @Binding var selectedMinutes: Int
    let presets: [Int]
    let accentColor: Color
    let range: ClosedRange<Int>
    let onSelect: (Int) -> Void
    let onAdd: (Int) -> Void
    let onRemove: (Int) -> Void
    let onReset: () -> Void
    var alignment: HorizontalAlignment = .leading
    let leadingContent: LeadingContent

    @State private var isEditing = false
    @State private var isShowingAddPopover = false
    @State private var newMinutesInput: String = ""

    var body: some View {
        FlowLayout(spacing: 6, alignment: alignment, verticalAlignment: .center) {
            leadingContent
            ForEach(presets, id: \.self) { mins in
                let isSelected = selectedMinutes == mins
                HStack(spacing: 4) {
                    Button {
                        if !isEditing {
                            withAnimation(.snappy(duration: 0.18)) {
                                onSelect(mins)
                            }
                        }
                    } label: {
                        Text("\(mins) 分钟")
                            .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                    }
                    .buttonStyle(.plain)

                    if isEditing {
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                onRemove(mins)
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("删除此预设")
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(
                    isSelected
                        ? accentColor.opacity(0.16)
                        : Color.primary.opacity(0.04),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isSelected ? accentColor.opacity(0.5) : Color.clear,
                            lineWidth: 1
                        )
                )
                .contextMenu {
                    Button("删除该预设 (\(mins) 分钟)", role: .destructive) {
                        withAnimation { onRemove(mins) }
                    }
                    Divider()
                    Button("恢复默认预设") {
                        withAnimation { onReset() }
                    }
                }
            }

            // "+" 添加预设按钮
            Button {
                newMinutesInput = range.contains(selectedMinutes) && !presets.contains(selectedMinutes) ? "\(selectedMinutes)" : ""
                isShowingAddPopover = true
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .bold))
                    Text("预设")
                        .font(.system(size: 11))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(Color.primary.opacity(0.04), in: Capsule())
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isShowingAddPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("添加快捷预设")
                        .font(.headline)

                    HStack(spacing: 6) {
                        TextField("分钟数", text: $newMinutesInput)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 70)
                            .onSubmit(addCustomPreset)

                        Text("分钟")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Button("添加", action: addCustomPreset)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(Int(newMinutesInput) == nil || !range.contains(Int(newMinutesInput) ?? 0))
                    }

                    if range.contains(selectedMinutes) && !presets.contains(selectedMinutes) {
                        Button {
                            onAdd(selectedMinutes)
                            isShowingAddPopover = false
                        } label: {
                            Label("将当前 \(selectedMinutes) 分钟存为预设", systemImage: "arrow.turn.down.right")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(accentColor)
                    }

                    Divider()

                    HStack {
                        Button("恢复默认", role: .destructive) {
                            onReset()
                            isShowingAddPopover = false
                        }
                        .font(.caption)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)

                        Spacer()

                        Button("取消") {
                            isShowingAddPopover = false
                        }
                        .font(.caption)
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .frame(width: 220)
            }

            // "编辑" / "完成" 切换按钮
            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    isEditing.toggle()
                }
            } label: {
                Text(isEditing ? "完成" : "编辑")
                    .font(.system(size: 11))
                    .foregroundStyle(isEditing ? accentColor : Color.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4.5)
            }
            .buttonStyle(.plain)
        }
    }

    private func addCustomPreset() {
        guard let value = Int(newMinutesInput.trimmingCharacters(in: .whitespacesAndNewlines)),
              range.contains(value) else { return }
        withAnimation {
            onAdd(value)
            onSelect(value)
        }
        newMinutesInput = ""
        isShowingAddPopover = false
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
                .multilineTextAlignment(.center)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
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
        if let hex = model.activeRun?.projectColorHex ?? model.activeRun?.areaColorHex {
            return Color(hex: hex)
        }
        return Color.brand
    }

    private var isPaused: Bool {
        model.phase == .focusPaused || model.phase == .restPaused
    }

    private var caption: String {
        mode == .focus
            ? (model.isExtraFocus
                ? "原定目标已达成 · 额外专注中"
                : "已专注 \(DurationText.readable(model.currentFocusedSeconds)) · 保持心流")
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
