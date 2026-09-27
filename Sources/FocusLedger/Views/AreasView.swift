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

// MARK: - Sort Options
enum AreaSortOption: String, CaseIterable, Identifiable {
    case created = "创建顺序"
    case duration = "累计专注时长"
    case sessionCount = "专注轮次"
    case name = "名称字母"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .created: return "calendar"
        case .duration: return "hourglass"
        case .sessionCount: return "number"
        case .name: return "textformat"
        }
    }
}

// MARK: - Area Stats Data Model
private struct AreaStats: Identifiable {
    var id: UUID { area.id }
    let area: FocusArea
    let totalFocusedSeconds: TimeInterval
    let sessionCount: Int
    let lastSessionDate: Date?
    let shareOfTotal: Double
}

// MARK: - Main Areas View
struct AreasView: View {
    @EnvironmentObject private var model: AppModel

    @State private var isCreatingArea = false
    @State private var editingArea: FocusArea? = nil
    @State private var areaToDelete: FocusArea? = nil
    @State private var sortOption: AreaSortOption = .created
    @State private var searchText = ""

    // MARK: - Computed Properties
    private var allFocusedSeconds: TimeInterval {
        model.sessions.reduce(0) { $0 + $1.focusedSeconds }
    }

    private var areaStatsList: [AreaStats] {
        let totalAll = allFocusedSeconds
        return model.areas.map { area in
            let areaSessions = model.sessions.filter { $0.areaID == area.id }
            let total = areaSessions.reduce(0) { $0 + $1.focusedSeconds }
            let count = areaSessions.count
            let lastDate = areaSessions.max(by: { $0.endedAt < $1.endedAt })?.endedAt
            let share = totalAll > 0 ? (total / totalAll) : 0.0
            return AreaStats(
                area: area,
                totalFocusedSeconds: total,
                sessionCount: count,
                lastSessionDate: lastDate,
                shareOfTotal: share
            )
        }
    }

    private var filteredAndSortedStats: [AreaStats] {
        var list = areaStatsList

        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            list = list.filter { $0.area.name.localizedCaseInsensitiveContains(trimmed) }
        }

        switch sortOption {
        case .created:
            return list.sorted { $0.area.createdAt < $1.area.createdAt }
        case .duration:
            return list.sorted {
                if $0.totalFocusedSeconds != $1.totalFocusedSeconds {
                    return $0.totalFocusedSeconds > $1.totalFocusedSeconds
                }
                return $0.area.createdAt < $1.area.createdAt
            }
        case .sessionCount:
            return list.sorted {
                if $0.sessionCount != $1.sessionCount {
                    return $0.sessionCount > $1.sessionCount
                }
                return $0.area.createdAt < $1.area.createdAt
            }
        case .name:
            return list.sorted {
                $0.area.name.localizedStandardCompare($1.area.name) == .orderedAscending
            }
        }
    }

    // MARK: - Body
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                headerView

                if model.areas.isEmpty {
                    emptyStateView
                } else {
                    kpiDeck

                    if model.areas.count > 3 || !searchText.isEmpty {
                        searchBar
                    }

                    if filteredAndSortedStats.isEmpty {
                        emptySearchResultView
                    } else {
                        areasGrid
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
        }
        .navigationTitle("领域")
        .sheet(isPresented: $isCreatingArea) {
            AreaEditorSheet(mode: .create) { name, colorHex in
                model.addArea(name: name, colorHex: colorHex)
            }
        }
        .sheet(item: $editingArea) { area in
            AreaEditorSheet(mode: .edit(area)) { name, colorHex in
                model.updateArea(area, name: name, colorHex: colorHex)
            }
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
                Text("确定要删除“\(area.name)”吗？\n该领域的历史专注记录（共 \(count) 次，累计 \(durText)）仍将被安全保留在统计中。")
            }
        }
    }

    // MARK: - Header
    private var headerView: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("专注领域")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))

                Text(subtitleText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !model.areas.isEmpty {
                Menu {
                    Picker("排序方式", selection: $sortOption) {
                        ForEach(AreaSortOption.allCases) { option in
                            Label(option.rawValue, systemImage: option.systemImage)
                                .tag(option)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.arrow.down")
                        Text(sortOption.rawValue)
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                    }
                }
                .menuStyle(.borderlessButton)
            }

            Button {
                isCreatingArea = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                    Text("新建领域")
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
    }

    private var subtitleText: String {
        if model.areas.isEmpty {
            return "创建分类以清晰追踪与复盘每一分专注时光"
        }
        let dur = allFocusedSeconds > 0 ? DurationText.readable(allFocusedSeconds) : "0 分钟"
        return "共 \(model.areas.count) 个专注领域 · 历史累计专注 \(dur)"
    }

    // MARK: - KPI Deck
    private var kpiDeck: some View {
        let totalAreas = model.areas.count
        let totalSessions = model.sessions.count
        let topArea = areaStatsList.max(by: { $0.totalFocusedSeconds < $1.totalFocusedSeconds })

        return HStack(spacing: 14) {
            AreaKPICard(
                title: "领域数量",
                value: "\(totalAreas) 个",
                subtitle: "已启用分类",
                systemImage: "square.grid.2x2",
                tintColor: .brand
            )

            AreaKPICard(
                title: "历史累计专注",
                value: allFocusedSeconds > 0 ? DurationText.readable(allFocusedSeconds) : "0 分钟",
                subtitle: "全部领域汇总",
                systemImage: "hourglass",
                tintColor: .purple
            )

            AreaKPICard(
                title: "累计专注轮次",
                value: "\(totalSessions) 次",
                subtitle: "已完成记录",
                systemImage: "checkmark.circle",
                tintColor: .green
            )

            AreaKPICard(
                title: "最常专注领域",
                value: topArea?.totalFocusedSeconds ?? 0 > 0 ? (topArea?.area.name ?? "暂无") : "暂无",
                subtitle: topArea?.totalFocusedSeconds ?? 0 > 0
                    ? DurationText.readable(topArea!.totalFocusedSeconds)
                    : "尚未开始",
                systemImage: "crown",
                tintColor: (topArea?.totalFocusedSeconds ?? 0 > 0 && topArea != nil)
                    ? Color(hex: topArea!.area.colorHex)
                    : .orange
            )
        }
    }

    // MARK: - Search Bar
    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("搜索领域名称...", text: $searchText)
                .textFieldStyle(.plain)

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
    }

    // MARK: - Grid
    private var areasGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.adaptive(minimum: 280, maximum: 440), spacing: 16)
            ],
            spacing: 16
        ) {
            ForEach(filteredAndSortedStats) { stats in
                AreaCardView(
                    stats: stats,
                    onEdit: { editingArea = stats.area },
                    onDelete: { areaToDelete = stats.area }
                )
            }
        }
    }

    // MARK: - Empty State
    private var emptyStateView: some View {
        ContentUnavailableView {
            Label("还没有专注领域", systemImage: "square.grid.2x2")
        } description: {
            Text("创建专属分类（例如“算法刷题”、“深度阅读”、“论文科研”），开始记录心流时刻。")
        } actions: {
            Button("创建第一个领域") {
                isCreatingArea = true
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .frame(minHeight: 320)
        .padding(.vertical, 32)
    }

    private var emptySearchResultView: some View {
        ContentUnavailableView {
            Label("未找到匹配的领域", systemImage: "magnifyingglass")
        } description: {
            Text("没有名称包含“\(searchText)”的专注领域，尝试输入其他关键词。")
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .frame(minHeight: 200)
    }
}

// MARK: - Area KPI Card
private struct AreaKPICard: View {
    let title: String
    let value: String
    let subtitle: String
    let systemImage: String
    let tintColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tintColor)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
    }
}

// MARK: - Area Card View
private struct AreaCardView: View {
    @EnvironmentObject private var model: AppModel
    let stats: AreaStats
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var area: FocusArea { stats.area }
    private var color: Color { Color(hex: area.colorHex) }
    private var isCurrentActiveRun: Bool {
        model.data.activeRun?.areaID == area.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header: Color badge + Name + Active Run Indicator + More Menu
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.18))
                        .frame(width: 36, height: 36)
                    Circle()
                        .fill(color)
                        .frame(width: 14, height: 14)
                        .shadow(color: color.opacity(0.35), radius: 2, x: 0, y: 1)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(area.name)
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .lineLimit(1)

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
                    }

                    Text("创建于 \(RelativeDateFormatter.string(from: area.createdAt))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                Menu {
                    Button {
                        startFocus()
                    } label: {
                        Label(isCurrentActiveRun ? "查看当前计时" : "选择并开始专注", systemImage: "timer")
                    }

                    Button(action: onEdit) {
                        Label("编辑领域", systemImage: "pencil")
                    }

                    Divider()

                    Button(role: .destructive, action: onDelete) {
                        Label("删除领域", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .frame(width: 24, height: 24)
            }

            // Metrics: 3 items
            HStack(spacing: 0) {
                metricItem(
                    title: "累计专注",
                    value: stats.totalFocusedSeconds > 0 ? DurationText.readable(stats.totalFocusedSeconds) : "0 分钟"
                )

                Divider()
                    .frame(height: 22)
                    .padding(.horizontal, 6)

                metricItem(
                    title: "完成轮次",
                    value: "\(stats.sessionCount) 次"
                )

                Divider()
                    .frame(height: 22)
                    .padding(.horizontal, 6)

                metricItem(
                    title: "最近专注",
                    value: RelativeDateFormatter.string(from: stats.lastSessionDate)
                )
            }
            .padding(.vertical, 4)

            // Progress bar: Share of total
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("专注占比")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f%%", stats.shareOfTotal * 100))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.06))
                        Capsule()
                            .fill(color)
                            .frame(width: max(0, min(geo.size.width, geo.size.width * CGFloat(stats.shareOfTotal))))
                    }
                }
                .frame(height: 5)
            }

            // Quick launch button
            HStack {
                Spacer()
                Button {
                    startFocus()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isCurrentActiveRun ? "arrow.right" : "play.fill")
                            .font(.system(size: 9, weight: .bold))
                        Text(isCurrentActiveRun ? "返回计时" : "进入专注")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .tint(color)
                .controlSize(.small)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(color.opacity(0.22), lineWidth: 1)
        }
        .hoverLift()
        .contextMenu {
            Button {
                startFocus()
            } label: {
                Label("以此领域专注", systemImage: "timer")
            }
            Button(action: onEdit) {
                Label("编辑领域", systemImage: "pencil")
            }
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label("删除领域", systemImage: "trash")
            }
        }
    }

    private func metricItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func startFocus() {
        model.selectedAreaID = area.id
        model.selectedPage = .timer
    }
}

// MARK: - Area Editor Sheet
struct AreaEditorSheet: View {
    enum Mode {
        case create
        case edit(FocusArea)

        var title: String {
            switch self {
            case .create: return "新建领域"
            case .edit: return "编辑领域"
            }
        }

        var actionButtonTitle: String {
            switch self {
            case .create: return "创建"
            case .edit: return "保存"
            }
        }
    }

    let mode: Mode
    let onSave: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var selectedColorHex: String
    @State private var customColor: Color

    private struct PresetItem {
        let title: String
        let colorHex: String
    }

    private let presets: [PresetItem] = [
        PresetItem(title: "💻 编程", colorHex: "#0A84FF"),
        PresetItem(title: "📚 阅读", colorHex: "#FFB340"),
        PresetItem(title: "🔬 科研", colorHex: "#BF5AF2"),
        PresetItem(title: "✍️ 写作", colorHex: "#FF9F0A"),
        PresetItem(title: "🎯 规划", colorHex: "#30B0C7"),
        PresetItem(title: "🎨 设计", colorHex: "#FF375F"),
        PresetItem(title: "🏃 运动", colorHex: "#30D158"),
        PresetItem(title: "🌐 英语", colorHex: "#64D2FF"),
    ]

    init(mode: Mode, onSave: @escaping (String, String) -> Void) {
        self.mode = mode
        self.onSave = onSave

        switch mode {
        case .create:
            _name = State(initialValue: "")
            let initialHex = AreaPalette.colors[0]
            _selectedColorHex = State(initialValue: initialHex)
            _customColor = State(initialValue: Color(hex: initialHex))
        case .edit(let area):
            _name = State(initialValue: area.name)
            _selectedColorHex = State(initialValue: area.colorHex)
            _customColor = State(initialValue: Color(hex: area.colorHex))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Sheet Header
            HStack {
                Text(mode.title)
                    .font(.headline)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Live Preview Capsule
                    VStack(spacing: 8) {
                        Text("外观预览")
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            Circle()
                                .fill(Color(hex: selectedColorHex))
                                .frame(width: 14, height: 14)
                                .shadow(color: Color(hex: selectedColorHex).opacity(0.4), radius: 3)
                            Text(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "领域名称" : name)
                                .font(.system(.title3, design: .rounded, weight: .bold))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Color(hex: selectedColorHex).opacity(0.12), in: Capsule())
                        .overlay {
                            Capsule()
                                .strokeBorder(Color(hex: selectedColorHex).opacity(0.35), lineWidth: 1.5)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)

                    // Name Input
                    VStack(alignment: .leading, spacing: 8) {
                        Text("领域名称")
                            .font(.subheadline.weight(.medium))

                        TextField("例如：算法刷题、科研论文、系统设计", text: $name)
                            .textFieldStyle(.roundedBorder)

                        // Quick Presets
                        VStack(alignment: .leading, spacing: 6) {
                            Text("常用推荐")
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            FlowLayout(spacing: 6) {
                                ForEach(presets, id: \.title) { item in
                                    Button {
                                        name = item.title
                                        selectedColorHex = item.colorHex
                                        customColor = Color(hex: item.colorHex)
                                    } label: {
                                        Text(item.title)
                                            .font(.caption)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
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
                        .padding(.top, 4)
                    }

                    // Color Swatches
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("主题色彩")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            ColorPicker("自选色彩", selection: $customColor, supportsOpacity: false)
                                .labelsHidden()
                                .onChange(of: customColor) { _, newColor in
                                    selectedColorHex = newColor.hexString
                                }
                        }

                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(minimum: 28), spacing: 10), count: 8),
                            spacing: 10
                        ) {
                            ForEach(AreaPalette.colors, id: \.self) { hex in
                                Button {
                                    selectedColorHex = hex
                                    customColor = Color(hex: hex)
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 26, height: 26)

                                        if selectedColorHex.caseInsensitiveCompare(hex) == .orderedSame {
                                            Circle()
                                                .strokeBorder(.white, lineWidth: 2)
                                                .frame(width: 26, height: 26)
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .black))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .overlay {
                                        if selectedColorHex.caseInsensitiveCompare(hex) == .orderedSame {
                                            Circle()
                                                .strokeBorder(Color.primary.opacity(0.8), lineWidth: 2)
                                                .frame(width: 34, height: 34)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(20)
            }

            Divider()

            // Sheet Actions
            HStack {
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(mode.actionButtonTitle) {
                    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { return }
                    onSave(clean, selectedColorHex)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(.bar)
        }
        .frame(width: 440, height: 490)
    }
}

// MARK: - Legacy PalettePicker for external compatibility
struct PalettePicker: View {
    @Binding var selectedHex: String

    var body: some View {
        HStack(spacing: 5) {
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

// MARK: - Relative Date Formatter
private enum RelativeDateFormatter {
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let monthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    private static let yearMonthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func string(from date: Date?) -> String {
        guard let date else { return "暂无记录" }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "今天 \(timeFormatter.string(from: date))"
        }
        if calendar.isDateInYesterday(date) {
            return "昨天 \(timeFormatter.string(from: date))"
        }
        let now = Date()
        let diffDays = calendar.dateComponents([.day], from: date, to: now).day ?? 0
        if diffDays < 7 && diffDays > 0 {
            return "\(diffDays) 天前"
        }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return monthDayFormatter.string(from: date)
        }
        return yearMonthDayFormatter.string(from: date)
    }
}
