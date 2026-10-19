import Charts
import FocusLedgerCore
import SwiftUI

struct StatisticsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("statisticsChartGranularity") private var chartGranularity: ChartGranularity = .overview
    @State private var isSessionsExpanded = false
    @State private var sessionToDelete: FocusSession?
    @State private var isShowingDeleteAlert = false

    /// Everything the page shows, derived from one filter pass over the
    /// session history per body evaluation.
    private var dayStats: DayStats {
        let key = DayStatsCacheKey(
            day: Calendar.current.startOfDay(for: model.statisticsDate),
            granularity: chartGranularity,
            calendar: .current
        )
        return model.cachedStatistics(for: key) { computeDayStats() }
    }

    private struct DayStatsCacheKey: Hashable {
        let day: Date
        let granularity: ChartGranularity
        let calendar: Calendar
    }

    private func computeDayStats() -> DayStats {
        let daily = FocusStatistics.sessions(
            on: model.statisticsDate,
            from: model.sessions,
            dayStartHour: model.dayStartHour
        )
        let summaries = (chartGranularity == .detailed)
            ? FocusStatistics.projectWorkSummaries(fromDaySessions: daily, areas: model.areas)
            : FocusStatistics.workSummaries(fromDaySessions: daily)
        let focusSeconds = FocusStatistics.total(fromDaySessions: daily)
        let restSeconds = FocusStatistics.restTotal(fromDaySessions: daily)
        return DayStats(
            sessions: daily,
            summaries: summaries,
            detailSummaries: FocusStatistics.areaDetailSummaries(fromDaySessions: daily, areas: model.areas),
            focusSeconds: focusSeconds,
            restSeconds: restSeconds,
            workSeconds: focusSeconds + restSeconds,
            hourlyBuckets: FocusStatistics.hourlyTotals(
                fromDaySessions: daily,
                on: model.statisticsDate,
                dayStartHour: model.dayStartHour
            ),
            minuteBlocks: FocusStatistics.workMinuteBlocks(
                fromDaySessions: daily,
                on: model.statisticsDate,
                dayStartHour: model.dayStartHour,
                granularity: chartGranularity,
                areas: model.areas
            )
        )
    }

    private struct DayStats {
        let sessions: [FocusSession]
        let summaries: [WorkCategorySummary]
        let detailSummaries: [AreaDetailSummary]
        let focusSeconds: TimeInterval
        let restSeconds: TimeInterval
        let workSeconds: TimeInterval
        let hourlyBuckets: [HourBucket]
        let minuteBlocks: [WorkMinuteBlock]
    }

    private func hourlyTickDates(of buckets: [HourBucket]) -> [Date] {
        stride(from: 0, to: buckets.count, by: 3).map { buckets[$0].startsAt }
    }

    private var dayRangeText: String {
        let window = model.ledgerInterval(for: model.statisticsDate)
        let start = Self.rangeFormatter.string(from: window.start)
        let end = Self.rangeFormatter.string(from: window.end)
        return "\(start) — \(end)"
    }

    private static let rangeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private var isToday: Bool {
        let todayLedger = FocusStatistics.ledgerDay(of: Date(), dayStartHour: model.dayStartHour)
        return Calendar.current.isDate(model.statisticsDate, inSameDayAs: todayLedger)
    }

    private func goToToday() {
        withAnimation(.snappy(duration: 0.2)) {
            model.statisticsDate = FocusStatistics.ledgerDay(of: Date(), dayStartHour: model.dayStartHour)
        }
    }

    var body: some View {
        let stats = dayStats
        return ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    headerSection

                    metricsSection(stats)

                    HeatmapCardView()

                    if stats.summaries.isEmpty {
                        emptyStateView
                    } else {
                        areaShareSection(stats)
                        hourlySection(stats)
                        sessionsSection(stats)
                            .id("sessions")
                    }
                }
                .padding(32)
            }
            .onChange(of: isSessionsExpanded) { _, expanded in
                if expanded {
                    Task { @MainActor in
                        await Task.yield()
                        withAnimation(.snappy(duration: 0.25)) {
                            scrollProxy.scrollTo("sessions", anchor: .top)
                        }
                    }
                }
            }
        }
        .onAppear {
            model.statisticsDate = FocusStatistics.ledgerDay(
                of: Date(), dayStartHour: model.dayStartHour
            )
        }
        .confirmationDialog(
            "确定要删除这条专注记录吗？",
            isPresented: $isShowingDeleteAlert,
            titleVisibility: .visible,
            presenting: sessionToDelete
        ) { session in
            Button("删除记录", role: .destructive) {
                withAnimation(.snappy(duration: 0.2)) {
                    model.deleteSession(id: session.id)
                }
            }
            Button("取消", role: .cancel) {}
        } message: { session in
            let title = (session.projectName?.isEmpty == false) ? "\(session.areaName) · \(session.projectName!)" : session.areaName
            Text("将删除「\(title)」在 \(sessionTimeString(for: session)) 的专注记录，删除后无法恢复。")
        }
    }

    // MARK: - Header
    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Text("统计")
                    .font(.largeTitle.bold())
                if isToday {
                    Text("今日")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.brand.opacity(0.12), in: Capsule())
                }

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
                .keyboardShortcut("n", modifiers: .command)
                .help("手动补录一条已完成的专注记录 (⌘N)")
            }

            HStack(alignment: .center) {
                Text("统计区间：\(dayRangeText)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                HStack(spacing: 8) {
                    if !isToday {
                        Button("回到今天", action: goToToday)
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }

                    DayStepperDatePicker(date: $model.statisticsDate)

                    DayBoundaryMenu()
                }
            }
        }
    }

    // MARK: - Metric Cards Deck
    private func metricsSection(_ stats: DayStats) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                metricCards(stats)
                    .frame(minWidth: 155)
            }
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2),
                spacing: 14
            ) {
                metricCards(stats)
            }
        }
    }

    private func metricCards(_ stats: DayStats) -> some View {
        let focusEfficiency: String? = stats.workSeconds > 0
            ? "\(Int((stats.focusSeconds / stats.workSeconds * 100).rounded()))%"
            : nil

        let completedCount = stats.sessions.filter(\.completed).count
        let avgFocusMins = stats.sessions.isEmpty ? 0 : Int((stats.focusSeconds / Double(stats.sessions.count) / 60).rounded())

        return Group {
            MetricCard(
                title: "工作周期",
                value: durationText(stats.workSeconds),
                subtitle: "专注与休息总投入",
                icon: "hourglass",
                accentColor: Color.brand
            )

            MetricCard(
                title: "净专注时间",
                value: durationText(stats.focusSeconds),
                subtitle: focusEfficiency.map { "占比 \($0)" } ?? "暂无投入",
                icon: "brain.head.profile",
                accentColor: .indigo,
                badge: focusEfficiency.map { "心流率 \($0)" }
            )

            MetricCard(
                title: "有效休息",
                value: durationText(stats.restSeconds),
                subtitle: "身心调节与恢复",
                icon: "cup.and.saucer.fill",
                accentColor: .green
            )

            MetricCard(
                title: "专注轮次",
                value: "\(stats.sessions.count) 轮",
                subtitle: stats.sessions.isEmpty ? "今日暂无记录" : "均 \(avgFocusMins) 分钟/轮",
                icon: "checkmark.seal.fill",
                accentColor: .orange,
                badge: stats.sessions.isEmpty ? nil : "\(completedCount) 轮达标"
            )
        }
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        seconds == 0 ? "0 分钟" : DurationText.readable(seconds)
    }

    // MARK: - Empty State
    private var emptyStateView: some View {
        ContentUnavailableView {
            Label("这一天还没有专注记录", systemImage: "chart.bar.xaxis")
        } description: {
            Text("完成或提前结束一轮专注后，工作分析和记录会显示在这里。")
        } actions: {
            HStack(spacing: 12) {
                if isToday {
                    Button("开始今日第一轮专注") {
                        model.selectedPage = .timer
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                Button {
                    model.isShowingManualEntry = true
                } label: {
                    Label("补录专注记录", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .frame(minHeight: 280)
        .padding(.vertical, 24)
    }

    // MARK: - Area Share Section
    private func areaShareSection(_ stats: DayStats) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                Label("领域分布与占比", systemImage: "chart.pie.fill")
                    .font(.title2.bold())

                Spacer()

                Picker("", selection: $chartGranularity.animation(.snappy(duration: 0.2))) {
                    Text("大类总览").tag(ChartGranularity.overview)
                    Text("子项细分").tag(ChartGranularity.detailed)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)

                Text("共 \(stats.summaries.count) 项\(chartGranularity == .detailed ? "子项" : "大类")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 32) {
                // Donut Chart
                ZStack {
                    Chart(stats.summaries) { summary in
                        SectorMark(
                            angle: .value("工作时长", summary.seconds),
                            innerRadius: .ratio(0.64),
                            angularInset: 2.0
                        )
                        .foregroundStyle(Color(hex: summary.colorHex))
                        .cornerRadius(4)
                    }
                    .frame(width: 196, height: 196)

                    VStack(spacing: 3) {
                        Text(DurationText.readable(stats.workSeconds))
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .multilineTextAlignment(.center)
                        Text(chartGranularity == .detailed ? "细分统计" : "总周期")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                }

                // Progress Bars List
                VStack(spacing: 12) {
                    ForEach(stats.summaries) { summary in
                        let percent = sharePercent(of: summary, total: stats.workSeconds)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Color(hex: summary.colorHex))
                                    .frame(width: 8, height: 8)
                                Text(summary.name)
                                    .font(.callout.weight(.medium))
                                Spacer()
                                Text(DurationText.readable(summary.seconds))
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                Text("\(percent)%")
                                    .font(.callout.monospacedDigit().weight(.semibold))
                                    .frame(minWidth: 42, alignment: .trailing)
                            }

                            // Visual bar
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.primary.opacity(0.06))
                                        .frame(height: 5)
                                    Capsule()
                                        .fill(Color(hex: summary.colorHex))
                                        .frame(
                                            width: max(4, geo.size.width * CGFloat(percent) / 100),
                                            height: 5
                                        )
                                }
                            }
                            .frame(height: 5)

                            // Sub-projects breakdown for this category (when in overview mode)
                            if chartGranularity == .overview,
                               let detail = stats.detailSummaries.first(where: { "\($0.areaID.uuidString)-\($0.areaName)-\($0.colorHex)" == summary.id }),
                               !detail.projectSummaries.isEmpty {
                                FlowLayout(spacing: 6) {
                                    ForEach(detail.projectSummaries) { proj in
                                        HStack(spacing: 4) {
                                            Circle()
                                                .fill(Color(hex: proj.colorHex))
                                                .frame(width: 5, height: 5)
                                            Text(proj.projectName)
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(.primary.opacity(0.85))
                                            Text(DurationText.readable(proj.focusedSeconds))
                                                .font(.system(size: 9))
                                                .foregroundStyle(.secondary)
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2.5)
                                        .background(Color(hex: proj.colorHex).opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
            )
            .hoverLift()
        }
    }

    // MARK: - Hourly Section
    private func hourlySection(_ stats: DayStats) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("时间段分布", systemImage: "waveform.path.ecg")
                    .font(.title2.bold())
                Spacer()
                Text("每列代表一小时 · 还原全天专注节奏")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 12) {
                Chart {
                    ForEach(stats.hourlyBuckets) { bucket in
                        RectangleMark(
                            xStart: .value("小时开始", bucket.startsAt.addingTimeInterval(90)),
                            xEnd: .value("小时结束", bucket.startsAt.addingTimeInterval(3510)),
                            yStart: .value("分钟开始", 0),
                            yEnd: .value("分钟结束", 60)
                        )
                        .foregroundStyle(Color.primary.opacity(0.035))
                        .cornerRadius(3)
                    }
                    ForEach(stats.minuteBlocks) { block in
                        RectangleMark(
                            xStart: .value("小时开始", block.hourStart.addingTimeInterval(90)),
                            xEnd: .value("小时结束", block.hourEnd.addingTimeInterval(-90)),
                            yStart: .value("分钟开始", block.minuteStart),
                            yEnd: .value("分钟结束", block.minuteEnd)
                        )
                        .foregroundStyle(Color(hex: block.colorHex).opacity(0.82))
                        .cornerRadius(3)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: hourlyTickDates(of: stats.hourlyBuckets)) { _ in
                        AxisGridLine().foregroundStyle(Color.secondary.opacity(0.08))
                        AxisValueLabel(format: HourLabelFormatStyle())
                    }
                }
                .chartYAxisLabel("分钟")
                .chartYAxis {
                    AxisMarks(values: [0, 15, 30, 45, 60]) { _ in
                        AxisGridLine().foregroundStyle(Color.secondary.opacity(0.08))
                        AxisValueLabel()
                    }
                }
                .chartYScale(domain: 0...60)
                .chartXScale(domain: model.ledgerInterval(for: model.statisticsDate).start...model.ledgerInterval(for: model.statisticsDate).end)
                .frame(height: 230)

                // Category chips (tightly packed to the left)
                FlowLayout(spacing: 8) {
                    ForEach(stats.summaries) { summary in
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: summary.colorHex)).frame(width: 7, height: 7)
                            Text(summary.name).lineLimit(1)
                        }
                        .font(.caption)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(Color(hex: summary.colorHex).opacity(0.12), in: Capsule())
                    }
                }
            }
            .padding(22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
            )
            .hoverLift()
        }
    }

    // MARK: - Sessions Section
    private func sessionsSection(_ stats: DayStats) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    isSessionsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isSessionsExpanded ? 90 : 0))

                    Label("专注记录明细", systemImage: "list.bullet.rectangle.portrait.fill")
                        .font(.title2.bold())

                    Text("\(stats.sessions.count) 轮")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())

                    Spacer()

                    Text(isSessionsExpanded ? "收起" : "展开明细")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isSessionsExpanded ? "已展开" : "已收起")

            if isSessionsExpanded {
                VStack(spacing: 10) {
                    ForEach(stats.sessions) { session in
                        sessionCard(session)
                    }
                }
                .padding(.top, 6)
            }
        }
        .padding(22)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
        )
        .hoverLift()
    }

    private func sessionCard(_ session: FocusSession) -> some View {
        let projColor = FocusStatistics.resolveProjectColor(session: session, areas: model.areas) ?? session.areaColorHex
        return HStack(spacing: 14) {
            // Sub-project or Area color accent bar
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(hex: projColor))
                .frame(width: 4, height: 38)

            // Area name and time range
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Menu {
                        Section("更换记录归属") {
                            ForEach(model.areas) { area in
                                let activeProjects = area.projects.filter { !$0.isArchived }
                                if !activeProjects.isEmpty {
                                    Section(area.name) {
                                        ForEach(activeProjects) { project in
                                            Button {
                                                withAnimation(.snappy(duration: 0.2)) {
                                                    model.updateSessionArea(sessionID: session.id, to: area, project: project)
                                                }
                                            } label: {
                                                if area.id == session.areaID && project.id == session.projectID {
                                                    Label("\(area.name) · \(project.name)", systemImage: "checkmark")
                                                } else {
                                                    Text("\(area.name) · \(project.name)")
                                                }
                                            }
                                        }
                                    }
                                } else {
                                    Button(area.name) {
                                        withAnimation(.snappy(duration: 0.2)) {
                                            model.updateSessionArea(sessionID: session.id, to: area, project: nil)
                                        }
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(session.areaName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color(hex: session.areaColorHex))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(hex: session.areaColorHex).opacity(0.12), in: Capsule())

                            if let pName = session.projectName, !pName.isEmpty {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(Color(hex: projColor))
                                        .frame(width: 6, height: 6)
                                    Text(pName)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                }
                            }

                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("点击更改专注领域与子项目")

                    if session.completed {
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("达标")
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.12), in: Capsule())
                    } else {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                            Text("提前中断")
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.12), in: Capsule())
                    }
                }

                Text(sessionTimeString(for: session))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Durations
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "brain.head.profile")
                        .font(.caption)
                        .foregroundStyle(Color.brand)
                    Text("专注 \(DurationText.readable(session.focusedSeconds))")
                        .font(.callout.weight(.medium))
                }
                .monospacedDigit()

                HStack(spacing: 6) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(session.restedSeconds.map {
                        $0 == 0 ? "休息 0 分钟" : "休息 \(DurationText.readable($0))"
                    } ?? "休息未记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .monospacedDigit()
            }

            // More actions
            Menu {
                Menu("更换记录归属") {
                    ForEach(model.areas) { area in
                        let activeProjects = area.projects.filter { !$0.isArchived }
                        if !activeProjects.isEmpty {
                            Section(area.name) {
                                ForEach(activeProjects) { project in
                                    Button {
                                        withAnimation(.snappy(duration: 0.2)) {
                                            model.updateSessionArea(sessionID: session.id, to: area, project: project)
                                        }
                                    } label: {
                                        if area.id == session.areaID && project.id == session.projectID {
                                            Label("\(area.name) · \(project.name)", systemImage: "checkmark")
                                        } else {
                                            Text("\(area.name) · \(project.name)")
                                        }
                                    }
                                }
                            }
                        } else {
                            Button(area.name) {
                                withAnimation(.snappy(duration: 0.2)) {
                                    model.updateSessionArea(sessionID: session.id, to: area, project: nil)
                                }
                            }
                        }
                    }
                }

                Divider()

                Button(role: .destructive) {
                    sessionToDelete = session
                    isShowingDeleteAlert = true
                } label: {
                    Label("删除该记录", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help("更多操作")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
        .contextMenu {
            Menu("更改专注领域") {
                ForEach(model.areas) { area in
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            model.updateSessionArea(sessionID: session.id, to: area)
                        }
                    } label: {
                        if area.id == session.areaID {
                            Label(area.name, systemImage: "checkmark")
                        } else {
                            Text(area.name)
                        }
                    }
                }
            }

            Divider()

            Button(role: .destructive) {
                sessionToDelete = session
                isShowingDeleteAlert = true
            } label: {
                Label("删除该记录", systemImage: "trash")
            }
        }
    }

    private func sessionTimeString(for session: FocusSession) -> String {
        let sameCalendarDay = Calendar.current.isDate(
            session.startedAt,
            inSameDayAs: model.statisticsDate
        )
        let prefix = sameCalendarDay ? "" : "\(session.startedAt.formatted(date: .abbreviated, time: .omitted)) "
        let start = Self.timeFormatter.string(from: session.startedAt)
        let end = Self.timeFormatter.string(from: session.endedAt)
        return "\(prefix)\(start) — \(end)"
    }

    private func sharePercent(of summary: WorkCategorySummary, total totalSeconds: TimeInterval) -> Int {
        guard totalSeconds > 0 else { return 0 }
        return Int((summary.seconds / totalSeconds * 100).rounded())
    }
}

/// "9点"-style hour labels; `Date.FormatStyle`'s hour field drags in 上午/下午.
private struct HourLabelFormatStyle: FormatStyle {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "H点"
        return formatter
    }()

    func format(_ value: Date) -> String {
        Self.formatter.string(from: value)
    }
}

private struct MetricCard: View {
    let title: String
    let value: String
    let subtitle: String
    let icon: String
    let accentColor: Color
    var badge: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(accentColor.opacity(0.14))
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accentColor)
                }
                Spacer()
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accentColor.opacity(0.12), in: Capsule())
                        .foregroundStyle(accentColor)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .hoverLift()
    }
}

private struct DayBoundaryMenu: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Menu {
            Picker("", selection: $model.dayStartHour) {
                ForEach(0..<24, id: \.self) { hour in
                    Text(String(format: "%02d:00", hour))
                        .tag(hour)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 11))
                Text(String(format: "%02d:00 起算", model.dayStartHour))
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("日分界起算时间：跨过凌晨的专注按此分界归入前一天")
    }
}

/// A clean macOS-styled date selector with 2-digit zero-padded month/day display (YYYY/MM/DD),
/// day-by-day stepper buttons (▲/▼), and a full graphical calendar popover.
private struct DayStepperDatePicker: View {
    @Binding var date: Date
    @State private var isCalendarPresented = false

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/MM/dd"
        return f
    }()

    var body: some View {
        HStack(spacing: 0) {
            // Clickable date button that opens the calendar popover
            Button {
                isCalendarPresented.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(Self.formatter.string(from: date))
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isCalendarPresented, arrowEdge: .bottom) {
                DatePicker(
                    "选择日期",
                    selection: $date,
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(12)
                .onChange(of: date) { _, _ in
                    isCalendarPresented = false
                }
            }

            Divider()
                .frame(height: 14)

            // Stepper buttons for Day (+1 / -1 day)
            VStack(spacing: 0) {
                Button {
                    stepDay(by: 1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 7, weight: .bold))
                        .frame(width: 16, height: 11)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("后一天")

                Button {
                    stepDay(by: -1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                        .frame(width: 16, height: 11)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("前一天")
            }
            .padding(.trailing, 2)
            .foregroundStyle(.secondary)
        }
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .fixedSize()
    }

    private func stepDay(by value: Int) {
        withAnimation(.snappy(duration: 0.2)) {
            if let next = Calendar.current.date(byAdding: .day, value: value, to: date) {
                date = next
            }
        }
    }
}
