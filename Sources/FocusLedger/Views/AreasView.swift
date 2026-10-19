import FocusLedgerCore
import SwiftUI

// MARK: - YearMonth Helper
struct YearMonth: Hashable, Comparable, Identifiable {
    var id: String { String(format: "%04d-%02d", year, month) }
    let year: Int
    let month: Int

    static func < (lhs: YearMonth, rhs: YearMonth) -> Bool {
        if lhs.year != rhs.year {
            return lhs.year < rhs.year
        }
        return lhs.month < rhs.month
    }

    var displayString: String {
        String(format: "%d年%02d月", year, month)
    }

    func adding(months: Int) -> YearMonth {
        let totalMonths = (year * 12 + (month - 1)) + months
        let newYear = totalMonths / 12
        let newMonth = (totalMonths % 12) + 1
        return YearMonth(year: newYear, month: newMonth)
    }

    static var current: YearMonth {
        let comps = Calendar.current.dateComponents([.year, .month], from: Date())
        return YearMonth(year: comps.year ?? 2026, month: comps.month ?? 9)
    }
}

// MARK: - Statistics Time Scope
enum StatisticsTimeScope: Hashable, Equatable {
    case allTime
    case month(YearMonth)
}

// MARK: - Main Areas View
struct AreasView: View {
    @EnvironmentObject private var model: AppModel
    @State private var newName = ""
    @State private var selectedColor = AreaPalette.colors[0]
    @State private var areaToDelete: FocusArea? = nil
    @State private var timeScope: StatisticsTimeScope = .allTime

    private struct PresetSuggestion {
        let title: String
        let colorHex: String
        let defaultProjects: [String]
    }

    private let presetSuggestions: [PresetSuggestion] = [
        PresetSuggestion(title: "🔬 科研", colorHex: "#BF5AF2", defaultProjects: ["做实验", "读论文", "写代码"]),
        PresetSuggestion(title: "💼 求职工作", colorHex: "#0A84FF", defaultProjects: ["刷面经", "算法题", "项目实操", "面试准备"]),
        PresetSuggestion(title: "📚 学习成长", colorHex: "#FFB340", defaultProjects: ["专业课程", "读书笔记", "知识复盘"]),
        PresetSuggestion(title: "💻 编程开发", colorHex: "#30B0C7", defaultProjects: ["需求开发", "架构重构", "Bug排查"]),
        PresetSuggestion(title: "✍️ 写作输出", colorHex: "#FF9F0A", defaultProjects: ["论文撰写", "技术博客", "总结整理"]),
        PresetSuggestion(title: "🎨 设计创作", colorHex: "#FF375F", defaultProjects: ["原型设计", "界面绘制"]),
        PresetSuggestion(title: "🏃 运动健身", colorHex: "#30D158", defaultProjects: ["有氧训练", "力量塑形"]),
    ]

    @State private var pendingProjects: [String] = []

    // MARK: - Scoped Sessions & Stats
    private struct ScopedCacheKey: Hashable {
        let scope: StatisticsTimeScope
        let calendar: Calendar
    }

    private func filterSessions(for scope: StatisticsTimeScope) -> [FocusSession] {
        let calendar = Calendar.current
        return model.cachedStatistics(for: ScopedCacheKey(scope: scope, calendar: calendar)) {
            switch scope {
            case .allTime:
                return model.sessions
            case .month(let ym):
                guard let day = calendar.date(from: DateComponents(year: ym.year, month: ym.month, day: 1)) else {
                    return []
                }
                return FocusStatistics.sessions(
                    inLedgerMonthContaining: day,
                    from: model.sessions,
                    dayStartHour: model.dayStartHour,
                    calendar: calendar
                )
            }
        }
    }

    private enum AggregateKind: Hashable { case areas, projects, months, subtitle }
    private struct AggregateCacheKey: Hashable {
        let kind: AggregateKind
        let scope: StatisticsTimeScope
        let calendar: Calendar
        let currentMonth: YearMonth
    }

    private func aggregateKey(_ kind: AggregateKind) -> AggregateCacheKey {
        AggregateCacheKey(kind: kind, scope: timeScope, calendar: .current, currentMonth: .current)
    }

    @AppStorage("areasChartGranularity") private var areasGranularity: ChartGranularity = .overview

    private struct ProjectStatItem: Identifiable {
        var id: String { "\(projectID?.uuidString ?? "none")-\(name)" }
        let projectID: UUID?
        let name: String
        let colorHex: String
        let seconds: TimeInterval
        let count: Int
        let share: Double
    }

    private struct DetailedProjectStatItem: Identifiable {
        var id: String { "\(areaID.uuidString)-\(projectID?.uuidString ?? "none")-\(projectName)" }
        let areaID: UUID
        let projectID: UUID?
        let projectName: String
        let areaName: String
        let areaColorHex: String
        let projectColorHex: String
        let seconds: TimeInterval
        let count: Int
        let share: Double
    }

    private var projectStatsList: [DetailedProjectStatItem] {
        model.cachedStatistics(for: aggregateKey(.projects)) { computeProjectStats() }
    }

    private func computeProjectStats() -> [DetailedProjectStatItem] {
        let scoped = filterSessions(for: timeScope)
        let totalScopedSeconds = scoped.reduce(0) { $0 + $1.focusedSeconds }

        let grouped = Dictionary(grouping: scoped) { session -> String in
            let pName = session.projectName?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let pName, !pName.isEmpty {
                return "\(session.areaID.uuidString)-\(pName)"
            } else {
                return "\(session.areaID.uuidString)-unassigned"
            }
        }

        var items: [DetailedProjectStatItem] = []
        for (_, sessions) in grouped {
            guard let sample = sessions.first else { continue }
            let seconds = sessions.reduce(0) { $0 + $1.focusedSeconds }
            guard seconds > 0 else { continue }
            let share = totalScopedSeconds > 0 ? (seconds / totalScopedSeconds) : 0.0
            let pName = sample.projectName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let color = FocusStatistics.resolveProjectColor(session: sample, areas: model.areas) ?? sample.areaColorHex

            items.append(DetailedProjectStatItem(
                areaID: sample.areaID,
                projectID: sample.projectID,
                projectName: (pName?.isEmpty == false) ? pName! : "未细分",
                areaName: sample.areaName,
                areaColorHex: sample.areaColorHex,
                projectColorHex: color,
                seconds: seconds,
                count: sessions.count,
                share: share
            ))
        }

        return items.sorted {
            if $0.seconds != $1.seconds {
                return $0.seconds > $1.seconds
            }
            return $0.count > $1.count
        }
    }

    private struct AreaStatItem: Identifiable {
        var id: String { "\(areaID.uuidString)-\(name)" }
        let areaID: UUID
        let name: String
        let colorHex: String
        let isCurrentArea: Bool
        let totalSeconds: TimeInterval
        let count: Int
        let share: Double
        let projectStats: [ProjectStatItem]
    }

    private var areaStatsList: [AreaStatItem] {
        model.cachedStatistics(for: aggregateKey(.areas)) { computeAreaStats() }
    }

    private func computeAreaStats() -> [AreaStatItem] {
        let scoped = filterSessions(for: timeScope)
        let totalScopedSeconds = scoped.reduce(0) { $0 + $1.focusedSeconds }

        let activeAreasMap = Dictionary(uniqueKeysWithValues: model.areas.map { ($0.id, $0) })
        let groupedSessions = Dictionary(grouping: scoped) { $0.areaID }

        var items: [AreaStatItem] = []

        // 仅收录在该时间范围内有实际投入时长的领域（避免 0 投入领域产生过多冗余空行）
        // 1. 现有领域有记录者
        for area in model.areas {
            let sessions = groupedSessions[area.id] ?? []
            let seconds = sessions.reduce(0) { $0 + $1.focusedSeconds }
            guard seconds > 0 else { continue }
            let count = sessions.count
            let share = totalScopedSeconds > 0 ? (seconds / totalScopedSeconds) : 0.0

            let groupedProjects = Dictionary(grouping: sessions) { $0.projectName ?? "未细分" }
            let projectStats = groupedProjects.map { projName, pSessions in
                let pSec = pSessions.reduce(0) { $0 + $1.focusedSeconds }
                let pShare = seconds > 0 ? (pSec / seconds) : 0.0
                let color = pSessions.first.flatMap { FocusStatistics.resolveProjectColor(session: $0, areas: model.areas) } ?? area.colorHex
                return ProjectStatItem(
                    projectID: pSessions.first?.projectID,
                    name: projName,
                    colorHex: color,
                    seconds: pSec,
                    count: pSessions.count,
                    share: pShare
                )
            }.sorted { $0.seconds > $1.seconds }

            items.append(AreaStatItem(
                areaID: area.id,
                name: area.name,
                colorHex: area.colorHex,
                isCurrentArea: true,
                totalSeconds: seconds,
                count: count,
                share: share,
                projectStats: projectStats
            ))
        }

        // 2. 防范性保留：已删除但在该范围内有专注记录的领域
        for (areaID, sessions) in groupedSessions where activeAreasMap[areaID] == nil {
            guard let sample = sessions.first else { continue }
            let seconds = sessions.reduce(0) { $0 + $1.focusedSeconds }
            guard seconds > 0 else { continue }
            let count = sessions.count
            let share = totalScopedSeconds > 0 ? (seconds / totalScopedSeconds) : 0.0

            let groupedProjects = Dictionary(grouping: sessions) { $0.projectName ?? "未细分" }
            let projectStats = groupedProjects.map { projName, pSessions in
                let pSec = pSessions.reduce(0) { $0 + $1.focusedSeconds }
                let pShare = seconds > 0 ? (pSec / seconds) : 0.0
                let color = pSessions.first.flatMap { FocusStatistics.resolveProjectColor(session: $0, areas: model.areas) } ?? sample.areaColorHex
                return ProjectStatItem(
                    projectID: pSessions.first?.projectID,
                    name: projName,
                    colorHex: color,
                    seconds: pSec,
                    count: pSessions.count,
                    share: pShare
                )
            }.sorted { $0.seconds > $1.seconds }

            items.append(AreaStatItem(
                areaID: areaID,
                name: sample.areaName,
                colorHex: sample.areaColorHex,
                isCurrentArea: false,
                totalSeconds: seconds,
                count: count,
                share: share,
                projectStats: projectStats
            ))
        }

        // 排序：投入时长高者居前
        return items.sorted {
            if $0.totalSeconds != $1.totalSeconds {
                return $0.totalSeconds > $1.totalSeconds
            }
            return $0.count > $1.count
        }
    }

    private var otherHistoricalMonths: [YearMonth] {
        model.cachedStatistics(for: aggregateKey(.months)) { computeHistoricalMonths() }
    }

    private func computeHistoricalMonths() -> [YearMonth] {
        let dayStartHour = model.data.dayStartHour
        let calendar = Calendar.current
        let currentYM = YearMonth.current
        let lastYM = currentYM.adding(months: -1)

        let monthsSet = Set(model.sessions.compactMap { session -> YearMonth? in
            let ledgerDay = FocusStatistics.ledgerDay(
                of: session.startedAt,
                dayStartHour: dayStartHour,
                calendar: calendar
            )
            let comps = calendar.dateComponents([.year, .month], from: ledgerDay)
            guard let y = comps.year, let m = comps.month else { return nil }
            return YearMonth(year: y, month: m)
        })

        return monthsSet
            .filter { $0 != currentYM && $0 != lastYM }
            .sorted(by: >)
    }

    // MARK: - Body
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // MARK: 1. 主板块：现有领域与新建
                currentAreasSection

                // MARK: 2. 次级板块：投入时间预览（轻量精简，靠右对齐）
                statisticsSection
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .alert(
            "删除领域",
            isPresented: Binding(
                get: { areaToDelete != nil },
                set: { if !$0 { areaToDelete = nil } }
            ),
            presenting: areaToDelete
        ) { area in
            if model.data.activeRun?.areaID == area.id {
                Button("好", role: .cancel) { areaToDelete = nil }
            } else {
                Button("取消", role: .cancel) { areaToDelete = nil }
                Button("删除领域", role: .destructive) {
                    model.deleteArea(area)
                    areaToDelete = nil
                }
            }
        } message: { area in
            if model.data.activeRun?.areaID == area.id {
                Text("当前计时正在使用“\(area.name)”，结束或取消当前计时后才能删除。")
            } else {
                let count = model.sessions.filter { $0.areaID == area.id }.count
                let seconds = model.sessions.filter { $0.areaID == area.id }.reduce(0) { $0 + $1.focusedSeconds }
                let durText = seconds > 0 ? DurationText.readable(seconds) : "0 分钟"
                if count > 0 {
                    Text("确定要删除领域“\(area.name)”吗？\n\n【防范性保留说明】\n删除仅将其从未来的计时选择列表中移除。您过去在该领域投入的全部专注时间（共 \(count) 次，累计 \(durText)）将永久完整保留，并在下方的「投入时间预览」与「每日统计」中继续永久记录与展示。")
                } else {
                    Text("确定要删除领域“\(area.name)”吗？该领域尚未产生专注记录，删除后将直接移除。")
                }
            }
        }
    }

    // MARK: - Section 1: 现有领域 (主板块)
    private var currentAreasSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("现有领域")
                    .font(.system(.title3, design: .rounded, weight: .bold))

                Text("共 \(model.areas.count) 个")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()
            }

            // 领域列表
            if model.areas.isEmpty {
                ContentUnavailableView(
                    "还没有领域",
                    systemImage: "square.grid.2x2",
                    description: Text("在下方输入名称并选择颜色，创建第一个领域。")
                )
                .frame(maxWidth: .infinity, minHeight: 120)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.areas.enumerated()), id: \.element.id) { index, area in
                        AreaRow(area: area, onDelete: { areaToDelete = area })

                        if index < model.areas.count - 1 {
                            Divider()
                                .padding(.leading, 32)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                }
            }

            // 新建领域输入区（原有经典样式）
            newAreaInputCard
        }
    }

    private var newAreaInputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("新建大类领域")
                .font(.headline)

            HStack(spacing: 10) {
                TextField("大类名称 (如：科研、求职工作、技能学习)", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addArea)

                PalettePicker(selectedHex: $selectedColor)

                Button("添加", action: addArea)
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            // 快捷推荐
            HStack(alignment: .top, spacing: 6) {
                Text("推荐：")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 3)

                FlowLayout(spacing: 6) {
                    ForEach(presetSuggestions, id: \.title) { item in
                        Button {
                            newName = item.title
                            selectedColor = item.colorHex
                            pendingProjects = item.defaultProjects
                        } label: {
                            Text(item.title)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay {
                                    Capsule()
                                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !pendingProjects.isEmpty {
                HStack(spacing: 6) {
                    Text("将自动预设阶段性子项目：")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(pendingProjects.joined(separator: "、"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
    }

    private func addArea() {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        model.addArea(name: clean, colorHex: selectedColor, initialProjects: pendingProjects)
        newName = ""
        pendingProjects = []
    }

    // MARK: - Section 2: 投入时间预览 (轻量、紧凑、下拉框严格靠右)
    private var statisticsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 头部：左侧标题与副标题，右侧控制组（大类/子项维度 + 时间范围）
            HStack(alignment: .center) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("投入时间预览")
                        .font(.system(.title3, design: .rounded, weight: .bold))

                    Text(scopeSubtitleText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Picker("", selection: $areasGranularity.animation(.snappy(duration: 0.2))) {
                    Text("大类总览").tag(ChartGranularity.overview)
                    Text("子项细分").tag(ChartGranularity.detailed)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)

                // 时间选择控制器（严格靠右，固定内容尺寸防止拉伸重叠）
                scopeControlView
                    .fixedSize()
            }

            if areasGranularity == .detailed {
                let pList = projectStatsList
                if pList.isEmpty {
                    emptyStatsPlaceholder
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(pList.enumerated()), id: \.element.id) { index, p in
                            HStack(spacing: 12) {
                                // 子项目名称与颜色
                                HStack(spacing: 7) {
                                    Circle()
                                        .fill(Color(hex: p.projectColorHex))
                                        .frame(width: 8, height: 8)

                                    Text(p.projectName)
                                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                                        .lineLimit(1)

                                    Text(p.areaName)
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(Color(hex: p.areaColorHex))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(Color(hex: p.areaColorHex).opacity(0.12), in: Capsule())
                                }
                                .frame(width: 170, alignment: .leading)

                                // 占比进度条 + 百分比
                                HStack(spacing: 8) {
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(Color.primary.opacity(0.06))
                                            Capsule()
                                                .fill(Color(hex: p.projectColorHex))
                                                .frame(width: max(0, min(geo.size.width, geo.size.width * CGFloat(p.share))))
                                        }
                                    }
                                    .frame(height: 5)

                                    Text(String(format: "%.1f%%", p.share * 100))
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 42, alignment: .trailing)
                                }

                                // 累计专注时长与轮次
                                HStack(spacing: 5) {
                                    Text(DurationText.readable(p.seconds))
                                        .font(.system(.subheadline, design: .rounded, weight: .semibold))

                                    Text("·")
                                        .foregroundStyle(.tertiary)

                                    Text("\(p.count) 次")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(minWidth: 120, alignment: .trailing)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)

                            if index < pList.count - 1 {
                                Divider()
                                    .padding(.leading, 14)
                            }
                        }
                    }
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                    }
                }
            } else {
                // 精简投入分布（仅展示有记录的领域，避免空行占据空间）
                let statsList = areaStatsList
                if statsList.isEmpty {
                    emptyStatsPlaceholder
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(statsList.enumerated()), id: \.element.id) { index, stats in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 12) {
                                    // 领域名称与颜色
                                    HStack(spacing: 7) {
                                        Circle()
                                            .fill(Color(hex: stats.colorHex))
                                            .frame(width: 8, height: 8)

                                        Text(stats.name)
                                            .font(.system(.subheadline, design: .rounded, weight: .medium))
                                            .lineLimit(1)

                                        if !stats.isCurrentArea {
                                            Text("历史保留")
                                                .font(.system(size: 9, weight: .medium))
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(.secondary.opacity(0.12), in: Capsule())
                                                .foregroundStyle(.secondary)
                                                .help("该领域已被删除，但以往的专注记录已被永久安全保留")
                                        }
                                    }
                                    .frame(width: 130, alignment: .leading)

                                    // 占比进度条 + 百分比
                                    HStack(spacing: 8) {
                                        GeometryReader { geo in
                                            ZStack(alignment: .leading) {
                                                Capsule()
                                                    .fill(Color.primary.opacity(0.06))
                                                Capsule()
                                                    .fill(Color(hex: stats.colorHex))
                                                    .frame(width: max(0, min(geo.size.width, geo.size.width * CGFloat(stats.share))))
                                            }
                                        }
                                        .frame(height: 5)

                                        Text(String(format: "%.1f%%", stats.share * 100))
                                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 42, alignment: .trailing)
                                    }

                                    // 累计专注时长与轮次
                                    HStack(spacing: 5) {
                                        Text(DurationText.readable(stats.totalSeconds))
                                            .font(.system(.subheadline, design: .rounded, weight: .semibold))

                                        Text("·")
                                            .foregroundStyle(.tertiary)

                                        Text("\(stats.count) 次")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(minWidth: 120, alignment: .trailing)
                                }

                                // 子项目投入细分预览
                                if !stats.projectStats.isEmpty {
                                    FlowLayout(spacing: 6) {
                                        ForEach(stats.projectStats) { p in
                                            HStack(spacing: 4) {
                                                Circle()
                                                    .fill(Color(hex: p.colorHex))
                                                    .frame(width: 5, height: 5)
                                                Text(p.name)
                                                    .font(.system(size: 10, weight: .medium))
                                                    .foregroundStyle(.primary.opacity(0.85))
                                                Text(DurationText.readable(p.seconds))
                                                    .font(.system(size: 9))
                                                    .foregroundStyle(.secondary)
                                                Text("(\(String(format: "%.0f%%", p.share * 100)))")
                                                    .font(.system(size: 9))
                                                    .foregroundStyle(.tertiary)
                                            }
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2.5)
                                            .background(Color(hex: p.colorHex).opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                                        }
                                    }
                                    .padding(.leading, 15)
                                    .padding(.top, 2)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)

                            if index < statsList.count - 1 {
                                Divider()
                                    .padding(.leading, 14)
                            }
                        }
                    }
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                    }
                }
            }
        }
    }

    private var emptyStatsPlaceholder: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("该时间范围内暂无专注记录")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
    }

    // MARK: - Scope Controls (靠右对齐紧凑控制组)
    private var scopeControlView: some View {
        HStack(spacing: 4) {
            // 当选中具体月份时，显示快捷上个月/下个月步进箭头
            if case .month(let ym) = timeScope {
                Button {
                    timeScope = .month(ym.adding(months: -1))
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                }
                .help("上一个月")

                Button {
                    let next = ym.adding(months: 1)
                    if next <= YearMonth.current {
                        timeScope = .month(next)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(ym >= YearMonth.current)
                .opacity(ym >= YearMonth.current ? 0.35 : 1.0)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                }
                .help("下一个月")
            }

            // 范围选择下拉框
            Menu {
                // 全部历史（默认项）
                Button {
                    timeScope = .allTime
                } label: {
                    HStack {
                        Text("全部历史 (历史到今天)")
                        if timeScope == .allTime {
                            Image(systemName: "checkmark")
                        }
                    }
                }

                Divider()

                // 本月
                Button {
                    timeScope = .month(YearMonth.current)
                } label: {
                    HStack {
                        Text("本月 (\(YearMonth.current.displayString))")
                        if case .month(let ym) = timeScope, ym == YearMonth.current {
                            Image(systemName: "checkmark")
                        }
                    }
                }

                // 上月
                let lastMonth = YearMonth.current.adding(months: -1)
                Button {
                    timeScope = .month(lastMonth)
                } label: {
                    HStack {
                        Text("上月 (\(lastMonth.displayString))")
                        if case .month(let ym) = timeScope, ym == lastMonth {
                            Image(systemName: "checkmark")
                        }
                    }
                }

                // 其他有专注记录的历史月份
                if !otherHistoricalMonths.isEmpty {
                    Divider()
                    Text("历史月份").font(.caption)
                    ForEach(otherHistoricalMonths) { ym in
                        Button {
                            timeScope = .month(ym)
                        } label: {
                            HStack {
                                Text(ym.displayString)
                                if case .month(let currentYm) = timeScope, currentYm == ym {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "calendar")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.brand)

                    Text(scopeMenuLabel)
                        .font(.system(size: 12, weight: .medium))

                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .fixedSize()
    }

    private var scopeMenuLabel: String {
        switch timeScope {
        case .allTime:
            return "全部历史 (到今天)"
        case .month(let ym):
            if ym == YearMonth.current {
                return "本月 (\(ym.displayString))"
            } else if ym == YearMonth.current.adding(months: -1) {
                return "上月 (\(ym.displayString))"
            }
            return ym.displayString
        }
    }

    private var scopeSubtitleText: String {
        model.cachedStatistics(for: aggregateKey(.subtitle)) { computeScopeSubtitle() }
    }

    private func computeScopeSubtitle() -> String {
        let scoped = filterSessions(for: timeScope)
        let totalScoped = scoped.reduce(0) { $0 + $1.focusedSeconds }
        let count = scoped.count
        let dur = totalScoped > 0 ? DurationText.readable(totalScoped) : "0 分钟"

        switch timeScope {
        case .allTime:
            return "累计专注 \(dur) · 共 \(count) 轮"
        case .month(let ym):
            return "\(ym.displayString) 专注 \(dur) · 共 \(count) 轮"
        }
    }
}

// MARK: - Area Row (现有领域与阶段性子项目)
private struct AreaRow: View {
    @EnvironmentObject private var model: AppModel
    let area: FocusArea
    let onDelete: () -> Void

    @State private var name: String
    @State private var colorHex: String
    @State private var newProjectName = ""
    @State private var newProjectColor: String
    @State private var isAddingProject = false
    @State private var showArchivedProjects = false

    init(area: FocusArea, onDelete: @escaping () -> Void) {
        self.area = area
        self.onDelete = onDelete
        _name = State(initialValue: area.name)
        _colorHex = State(initialValue: area.colorHex)
        _newProjectColor = State(initialValue: AreaPalette.defaultProjectColor(index: area.projects.count, areaColorHex: area.colorHex))
    }

    private var isCurrentActiveRun: Bool {
        model.data.activeRun?.areaID == area.id
    }

    private var activeProjects: [FocusProject] {
        area.projects.filter { !$0.isArchived }
    }

    private var archivedProjects: [FocusProject] {
        area.projects.filter { $0.isArchived }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 顶栏：大类信息与控制
            HStack(spacing: 12) {
                // Color dot with glow
                Circle()
                    .fill(Color(hex: colorHex))
                    .frame(width: 14, height: 14)
                    .shadow(color: Color(hex: colorHex).opacity(0.35), radius: 2)

                // Name textfield (instant inline editing)
                TextField("大类名称", text: $name)
                    .textFieldStyle(.plain)
                    .font(.system(.body, design: .rounded, weight: .bold))
                    .onSubmit(save)
                    .onChange(of: name) { _, _ in save() }

                // Active badge
                if isCurrentActiveRun {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(.green)
                            .frame(width: 5, height: 5)
                        Text("计时进行中")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.green.opacity(0.15), in: Capsule())
                    .foregroundStyle(.green)
                }

                Spacer()

                // Palette Picker
                PalettePicker(selectedHex: $colorHex)
                    .onChange(of: colorHex) { _, _ in save() }

                // Go to timer button
                Button {
                    model.selectedAreaID = area.id
                    model.selectedPage = .timer
                } label: {
                    Image(systemName: "timer")
                        .font(.system(size: 13))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("以此领域开始专注")

                // Trash button
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 13))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("删除大类；已有历史记录不会被删除")
            }

            // 次栏：阶段性子项目（阶段性进行的事务）
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("阶段性子项目")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Text("(\(activeProjects.count))")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)

                    Spacer()

                    if !isAddingProject {
                        Button {
                            isAddingProject = true
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "plus")
                                Text("添加子项目")
                            }
                            .font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                    }
                }

                // 进行中的子项目
                if activeProjects.isEmpty && !isAddingProject {
                    Text("暂无活跃子项目，点击右上角添加（如：做实验、读论文、刷面经）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                } else {
                    FlowLayout(spacing: 6) {
                        ForEach(activeProjects) { project in
                            ActiveProjectChip(model: model, area: area, project: project)
                        }
                    }
                }

                // 添加输入栏
                if isAddingProject {
                    HStack(spacing: 6) {
                        TextField("子项目名称 (如：实验 A、刷题)", text: $newProjectName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                            .onSubmit(addProject)

                        PalettePicker(selectedHex: $newProjectColor, size: 13, count: 6)

                        Button("保存", action: addProject)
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
                    .padding(.top, 2)
                }

                // 已归档 / 结束阶段项目（折叠展示）
                if !archivedProjects.isEmpty {
                    DisclosureGroup(
                        isExpanded: $showArchivedProjects,
                        content: {
                            FlowLayout(spacing: 6) {
                                ForEach(archivedProjects) { project in
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(Color(hex: project.colorHex))
                                            .frame(width: 6, height: 6)
                                        Text(project.name)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)

                                        Button {
                                            model.toggleProjectArchive(inAreaID: area.id, projectID: project.id)
                                        } label: {
                                            Image(systemName: "arrow.uturn.backward")
                                                .font(.system(size: 9))
                                                .foregroundStyle(Color.accentColor)
                                        }
                                        .buttonStyle(.plain)
                                        .help("重新激活为此阶段的活跃项目")
                                    }
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 5))
                                }
                            }
                            .padding(.top, 4)
                        },
                        label: {
                            Text("已结束阶段的子项目 (\(archivedProjects.count) 个)")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                    )
                    .padding(.top, 2)
                }
            }
            .padding(.leading, 26)
        }
        .padding(.vertical, 10)
    }

    private func save() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        model.updateArea(area, name: clean, colorHex: colorHex)
    }

    private func addProject() {
        let clean = newProjectName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        model.addProject(toAreaID: area.id, name: clean, colorHex: newProjectColor)
        newProjectName = ""
        isAddingProject = false
        newProjectColor = AreaPalette.defaultProjectColor(index: area.projects.count + 1, areaColorHex: area.colorHex)
    }
}

// MARK: - Palette Picker
struct PalettePicker: View {
    @Binding var selectedHex: String
    var size: CGFloat = 16
    var count: Int = 8

    var body: some View {
        HStack(spacing: size < 16 ? 4 : 6) {
            ForEach(AreaPalette.colors.prefix(count), id: \.self) { hex in
                Button {
                    selectedHex = hex
                } label: {
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: size, height: size)
                        .overlay {
                            if selectedHex.caseInsensitiveCompare(hex) == .orderedSame {
                                Circle()
                                    .strokeBorder(.primary, lineWidth: size < 16 ? 1.5 : 2)
                                    .padding(size < 16 ? -2 : -3)
                            }
                        }
                }
                .buttonStyle(.plain)
                .help(AreaPalette.colorName(for: hex))
            }
        }
    }
}

// MARK: - Active Project Chip
struct ActiveProjectChip: View {
    @ObservedObject var model: AppModel
    let area: FocusArea
    let project: FocusProject
    @State private var isShowingColorPicker: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            Button {
                isShowingColorPicker.toggle()
            } label: {
                Circle()
                    .fill(Color(hex: project.colorHex))
                    .frame(width: 7, height: 7)
            }
            .buttonStyle(.plain)
            .help("点击修改颜色")

            Text(project.name)
                .font(.system(size: 11))

            Menu {
                Button {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        isShowingColorPicker = true
                    }
                } label: {
                    Label("更改颜色", systemImage: "paintpalette")
                }

                Divider()

                Button {
                    model.toggleProjectArchive(inAreaID: area.id, projectID: project.id)
                } label: {
                    Label("阶段结束 / 归档", systemImage: "archivebox")
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color(hex: project.colorHex).opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color(hex: project.colorHex).opacity(0.35), lineWidth: 1)
        }
        .popover(isPresented: $isShowingColorPicker, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text("选择子项目颜色")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                PaletteGrid(
                    selectedHex: project.colorHex,
                    onSelect: { hex in
                        model.updateProjectColor(inAreaID: area.id, projectID: project.id, colorHex: hex)
                        isShowingColorPicker = false
                    }
                )
            }
            .padding(10)
        }
    }
}

// MARK: - Palette Grid
struct PaletteGrid: View {
    let selectedHex: String
    let onSelect: (String) -> Void
    var size: CGFloat = 16

    private let columns = Array(repeating: GridItem(.fixed(18), spacing: 6), count: 8)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(AreaPalette.colors, id: \.self) { hex in
                Button {
                    onSelect(hex)
                } label: {
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: size, height: size)
                        .overlay {
                            if selectedHex.caseInsensitiveCompare(hex) == .orderedSame {
                                Circle()
                                    .strokeBorder(.primary, lineWidth: 1.5)
                                    .padding(-2.5)
                            }
                        }
                }
                .buttonStyle(.plain)
                .help(AreaPalette.colorName(for: hex))
            }
        }
    }
}

