import FocusLedgerCore
import SwiftUI

// MARK: - Area Palette
enum AreaPalette {
    static let colors: [String] = [
        "#FF453A", // 烈焰红
        "#FF9F0A", // 暖阳橙
        "#FFB340", // 琥珀黄
        "#FFD60A", // 明亮黄
        "#30D158", // 活力绿
        "#00C7BE", // 薄荷绿
        "#30B0C7", // 碧海蓝
        "#64D2FF", // 天空蓝
        "#0A84FF", // 经典蓝
        "#0C67EA", // 品牌蓝
        "#5E5CE6", // 极光紫
        "#BF5AF2", // 梦幻紫
        "#FF375F", // 活力粉
        "#FF6482", // 珊瑚粉
        "#A2845E", // 摩卡棕
        "#8E8E93", // 沉着灰
    ]
}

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
    }

    private let presetSuggestions: [PresetSuggestion] = [
        PresetSuggestion(title: "💻 编程", colorHex: "#0A84FF"),
        PresetSuggestion(title: "📚 阅读", colorHex: "#FFB340"),
        PresetSuggestion(title: "🔬 科研", colorHex: "#BF5AF2"),
        PresetSuggestion(title: "✍️ 写作", colorHex: "#FF9F0A"),
        PresetSuggestion(title: "🎯 规划", colorHex: "#30B0C7"),
        PresetSuggestion(title: "🎨 设计", colorHex: "#FF375F"),
        PresetSuggestion(title: "🏃 运动", colorHex: "#30D158"),
    ]

    // MARK: - Scoped Sessions & Stats
    private func filterSessions(for scope: StatisticsTimeScope) -> [FocusSession] {
        let dayStartHour = model.data.dayStartHour
        let calendar = Calendar.current

        switch scope {
        case .allTime:
            return model.sessions
        case .month(let ym):
            return model.sessions.filter { session in
                let ledgerDay = FocusStatistics.ledgerDay(
                    of: session.startedAt,
                    dayStartHour: dayStartHour,
                    calendar: calendar
                )
                let comps = calendar.dateComponents([.year, .month], from: ledgerDay)
                return comps.year == ym.year && comps.month == ym.month
            }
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
    }

    private var areaStatsList: [AreaStatItem] {
        let scoped = filterSessions(for: timeScope)
        let totalScopedSeconds = scoped.reduce(0) { $0 + $1.focusedSeconds }

        let activeAreasMap = Dictionary(uniqueKeysWithValues: model.areas.map { ($0.id, $0) })
        let groupedSessions = Dictionary(grouping: scoped) { $0.areaID }

        var items: [AreaStatItem] = []

        // 1. 包含所有当前现有领域（即便当前月份下暂无记录也完整展示）
        for area in model.areas {
            let sessions = groupedSessions[area.id] ?? []
            let seconds = sessions.reduce(0) { $0 + $1.focusedSeconds }
            let count = sessions.count
            let share = totalScopedSeconds > 0 ? (seconds / totalScopedSeconds) : 0.0

            items.append(AreaStatItem(
                areaID: area.id,
                name: area.name,
                colorHex: area.colorHex,
                isCurrentArea: true,
                totalSeconds: seconds,
                count: count,
                share: share
            ))
        }

        // 2. 防范性保留：包含所有已删除但在当前时间范围内产生过专注记录的领域
        for (areaID, sessions) in groupedSessions where activeAreasMap[areaID] == nil {
            guard let sample = sessions.first else { continue }
            let seconds = sessions.reduce(0) { $0 + $1.focusedSeconds }
            guard seconds > 0 || !sessions.isEmpty else { continue }
            let count = sessions.count
            let share = totalScopedSeconds > 0 ? (seconds / totalScopedSeconds) : 0.0

            items.append(AreaStatItem(
                areaID: areaID,
                name: sample.areaName,
                colorHex: sample.areaColorHex,
                isCurrentArea: false,
                totalSeconds: seconds,
                count: count,
                share: share
            ))
        }

        // 排序规则：时长多者居前；若时长相同，现有领域优先，再按名称字母排
        return items.sorted {
            if $0.totalSeconds != $1.totalSeconds {
                return $0.totalSeconds > $1.totalSeconds
            }
            if $0.isCurrentArea != $1.isCurrentArea {
                return $0.isCurrentArea && !$1.isCurrentArea
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private var otherHistoricalMonths: [YearMonth] {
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
            VStack(alignment: .leading, spacing: 28) {
                // MARK: 1. 主板块：现有领域与新建
                currentAreasSection

                // MARK: 2. 次级板块：投入数据分析（带时间范围选择与防范性保留）
                statisticsSection
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
        }
        .navigationTitle("领域")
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
                    Text("确定要删除领域“\(area.name)”吗？\n\n【防范性保留说明】\n删除仅将其从未来的计时选择列表中移除。您过去在该领域投入的全部专注时间（共 \(count) 次，累计 \(durText)）将永久完整保留，并在下方的「投入数据概览」与「每日统计」中继续永久记录与展示。")
                } else {
                    Text("确定要删除领域“\(area.name)”吗？该领域尚未产生专注记录，删除后将直接移除。")
                }
            }
        }
    }

    // MARK: - Section 1: 现有领域 (主板块)
    private var currentAreasSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("现有领域")
                    .font(.system(.title2, design: .rounded, weight: .bold))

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
                .frame(maxWidth: .infinity, minHeight: 140)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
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
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                }
            }

            // 新建领域输入区（原有经典样式升级）
            newAreaInputCard
        }
    }

    private var newAreaInputCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("新建领域")
                .font(.headline)

            HStack(spacing: 12) {
                TextField("领域名称 (如：算法刷题、科研论文)", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addArea)

                PalettePicker(selectedHex: $selectedColor)

                Button("添加", action: addArea)
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            // 快捷推荐
            HStack(spacing: 6) {
                Text("推荐：")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                FlowLayout(spacing: 6) {
                    ForEach(presetSuggestions, id: \.title) { item in
                        Button {
                            newName = item.title
                            selectedColor = item.colorHex
                        } label: {
                            Text(item.title)
                                .font(.caption2)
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
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
    }

    private func addArea() {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        model.addArea(name: clean, colorHex: selectedColor)
        newName = ""
    }

    // MARK: - Section 2: 投入数据分析 (次级板块，精简展示 + 时间范围选择)
    private var statisticsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 标题与时间范围选择控制器
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("投入数据概览")
                        .font(.system(.title3, design: .rounded, weight: .bold))

                    Text(scopeSubtitleText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                // 时间选择控件（默认全部历史，可切换至具体月份）
                scopeControlView
            }

            if model.sessions.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "chart.bar.xaxis")
                        .foregroundStyle(.secondary)
                    Text("完成专注计时后，这里将自动展示各领域的时间与轮次统计。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                }
            } else {
                // 精简统计表格
                VStack(spacing: 0) {
                    // 表头
                    HStack(spacing: 12) {
                        Text("领域")
                            .frame(minWidth: 140, alignment: .leading)
                        Text("累计专注")
                            .frame(width: 110, alignment: .leading)
                        Text("轮次")
                            .frame(width: 60, alignment: .leading)
                        Text("占比")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.02))

                    Divider()

                    // 数据行
                    let statsList = areaStatsList
                    if statsList.isEmpty || statsList.allSatisfy({ $0.totalSeconds == 0 }) {
                        HStack {
                            Spacer()
                            Text("该时间范围内暂无专注记录")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 16)
                            Spacer()
                        }
                    } else {
                        ForEach(Array(statsList.enumerated()), id: \.element.id) { index, stats in
                            HStack(spacing: 12) {
                                // 领域名称与颜色
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(Color(hex: stats.colorHex))
                                        .frame(width: 10, height: 10)

                                    Text(stats.name)
                                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                                        .lineLimit(1)

                                    if !stats.isCurrentArea {
                                        Text("历史保留")
                                            .font(.system(size: 9, weight: .medium))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(.secondary.opacity(0.12), in: Capsule())
                                            .foregroundStyle(.secondary)
                                            .help("该领域已被删除，但以往的专注记录已被永久安全保留")
                                    }
                                }
                                .frame(minWidth: 140, alignment: .leading)

                                // 累计专注时长
                                Text(stats.totalSeconds > 0 ? DurationText.readable(stats.totalSeconds) : "0 分钟")
                                    .font(.system(.subheadline, design: .rounded))
                                    .frame(width: 110, alignment: .leading)

                                // 轮次
                                Text("\(stats.count) 次")
                                    .font(.system(.subheadline, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 60, alignment: .leading)

                                // 占比进度条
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
                                    .frame(height: 6)

                                    Text(String(format: "%.1f%%", stats.share * 100))
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 44, alignment: .trailing)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                            if index < statsList.count - 1 {
                                Divider()
                                    .padding(.leading, 16)
                            }
                        }
                    }
                }
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                }
            }
        }
    }

    // MARK: - Scope Controls
    private var scopeControlView: some View {
        HStack(spacing: 6) {
            // 当选中具体月份时，显示快捷上个月/下个月步进箭头
            if case .month(let ym) = timeScope {
                Button {
                    timeScope = .month(ym.adding(months: -1))
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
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
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(ym >= YearMonth.current)
                .opacity(ym >= YearMonth.current ? 0.35 : 1.0)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                }
                .help("下一个月")
            }

            // 范围选择菜单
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
                HStack(spacing: 5) {
                    Image(systemName: "calendar")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.brand)

                    Text(scopeMenuLabel)
                        .font(.system(size: 12, weight: .medium))

                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                }
            }
            .menuStyle(.borderlessButton)
        }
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
        let scoped = filterSessions(for: timeScope)
        let totalScoped = scoped.reduce(0) { $0 + $1.focusedSeconds }
        let count = scoped.count
        let dur = totalScoped > 0 ? DurationText.readable(totalScoped) : "0 分钟"

        switch timeScope {
        case .allTime:
            return "历史累计专注 \(dur) · 共 \(count) 轮"
        case .month(let ym):
            return "\(ym.displayString) 专注 \(dur) · 共 \(count) 轮"
        }
    }
}

// MARK: - Area Row (现有领域列表行)
private struct AreaRow: View {
    @EnvironmentObject private var model: AppModel
    let area: FocusArea
    let onDelete: () -> Void

    @State private var name: String
    @State private var colorHex: String

    init(area: FocusArea, onDelete: @escaping () -> Void) {
        self.area = area
        self.onDelete = onDelete
        _name = State(initialValue: area.name)
        _colorHex = State(initialValue: area.colorHex)
    }

    private var isCurrentActiveRun: Bool {
        model.data.activeRun?.areaID == area.id
    }

    var body: some View {
        HStack(spacing: 14) {
            // Color dot with glow
            Circle()
                .fill(Color(hex: colorHex))
                .frame(width: 14, height: 14)
                .shadow(color: Color(hex: colorHex).opacity(0.35), radius: 2)

            // Name textfield (instant inline editing)
            TextField("领域名称", text: $name)
                .textFieldStyle(.plain)
                .font(.system(.body, design: .rounded, weight: .medium))
                .onSubmit(save)
                .onChange(of: name) { _, _ in save() }

            // Active badge
            if isCurrentActiveRun {
                HStack(spacing: 4) {
                    Circle()
                        .fill(.green)
                        .frame(width: 5, height: 5)
                    Text("进行中")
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
            .help("删除领域；已有历史记录不会被删除")
        }
        .padding(.vertical, 9)
    }

    private func save() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        model.updateArea(area, name: clean, colorHex: colorHex)
    }
}

// MARK: - Palette Picker
struct PalettePicker: View {
    @Binding var selectedHex: String

    var body: some View {
        HStack(spacing: 6) {
            ForEach(AreaPalette.colors.prefix(8), id: \.self) { hex in
                Button {
                    selectedHex = hex
                } label: {
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 16, height: 16)
                        .overlay {
                            if selectedHex.caseInsensitiveCompare(hex) == .orderedSame {
                                Circle()
                                    .strokeBorder(.primary, lineWidth: 2)
                                    .padding(-3)
                            }
                        }
                }
                .buttonStyle(.plain)
                .help(hex)
            }
        }
    }
}
